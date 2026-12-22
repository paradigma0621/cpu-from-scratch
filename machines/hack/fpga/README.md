# Hack no Tang Nano 9K — simulação

O computador Hack montado com **os seus chips** (`projects/1..5/*.hdl`), traduzidos
automaticamente para Verilog e adaptados para a BSRAM do GW1NR-9.

## Como funciona

```
projects/**/*.hdl ──tools/hdl2v.py──▶ gen/*.v ─┐
                                               ├─▶ top/hack_system.v ─▶ simulação / FPGA
             prims/*.v (escritos à mão) ───────┘
```

- **`gen/`**: um módulo por chip seu, traduzido linha a linha. Cada instância
  traz como comentário a linha do HDL que a gerou. Não edite: altere o `.hdl` e
  rode `make gen`. A pasta é regenerada sozinha e fica fora do git.
- **`prims/`**: o que não vem dos seus `.hdl`:
  - `Nand`, `DFF`: primitivos do curso;
  - `ARegister`, `DRegister`: usam o seu `Register`;
  - `ROM32K`, `Screen`, `Keyboard`: built-ins do simulador, aqui em BSRAM;
  - `RAM16K`: **substitui o seu** no FPGA (o seu teria 262 mil flip-flops).
- **`top/hack_system.v`**: liga o seu `Computer` ao clock e à fase de commit, e
  emite avisos quando o programa usa memória que não existe mais.
- **`rtl/`**: versão comportamental escrita à mão, mantida como referência (`DESIGN=ref`).

### Regras da tradução (`tools/hdl2v.py`)

1. `CHIP`/`IN`/`OUT` viram `module` com `input`/`output` e larguras.
2. Pinos internos viram `wire`; a largura vem do pino da peça que os alimenta.
3. Entradas não ligadas valem 0; `true`/`false` preenchem a largura inteira.
4. `sel[1]=x, sel[0]=y` vira a concatenação `{x, y}`.
5. Uma fatia no pino da peça (`out[0..7]=w`) ou uma saída ligada a vários nomes
   gera um fio intermediário e um `assign`.
6. **Portas implícitas.** O HDL esconde o clock (e o simulador esconde a tela
   e o teclado). Todo chip que contém um `DFF`, `Screen`, `Keyboard` ou `ROM32K`,
   direta ou indiretamente, ganha as portas `clk`, `ce`, `kbd`, `vclk`, `vaddr`
   e `vdata` de que precisa.
7. Os módulos ganham o prefixo `n2t_` (a biblioteca do Gowin já tem `ALU` e
   `DFF`). As instâncias mantêm os nomes `ALU_0`, `CPU_0`…

## Configuração de memória (B)

| Memória | Palavras | Endereços                        | BSRAM          |
|---------|----------|----------------------------------|----------------|
| ROM     | 12K      | PC 0..12287                      | até 12 blocos  |
| RAM     | 6K       | 0..6143                          | 6 blocos       |
| Screen  | 8K       | 0x4000..0x5FFF (512×256, igual)  | 8 blocos (DPB) |
| KBD     | 1        | 0x6000                           | —              |

O mapa de endereços original é mantido; os endereços 6144..16383 leem 0 e
ignoram escrita. No Jack OS, só o `Memory.jack` precisa mudar o fim do heap
(de 16383 para 6143). O tamanho fica em `rtl/hack_config.vh`.

**Temporização:** a BSRAM tem leitura síncrona, por isso cada instrução leva 2
clocks. Na fase 0 a ROM e a RAM leem; na fase 1 (`ce=1`) os seus DFFs e a RAM
gravam. Com o cristal de 27 MHz, são 13,5 milhões de instruções por segundo.

Síntese (Yosys, pior caso com ROM cheia): **25/26 BSRAM, ~600 LUTs (7%)**.
A Screen usa `(* no_rw_check *)`: com o mesmo clock na CPU e no vídeo, economiza 3 blocos.

## Uso

```sh
make test                           # 32 testes oficiais contra os seus chips (projetos 1, 2, 3, 5)
make test-ref                       # testes da versão de referência
make run HACK=prog.hack CYCLES=N    # roda no iverilog; tela em build/run/screen.pbm
         [KBD=código] [VCD=1]
make sdl HACK=prog.hack             # janela interativa (Verilator + SDL2)
         [ARGS="+scale=3 +hz=13500000"]
make synth [HACK=prog.hack]         # relatório de recursos do Yosys
make gen                            # força a retradução dos .hdl
```

Acrescente `DESIGN=ref` a `run`, `sdl` ou `synth` para usar a versão de referência.
Demo: `make sdl HACK=examples/KbdBits.hack` mostra os bits da tecla pressionada.

Testes fora de `make test`:
- `Memory.tst`: espera teclas e supõe leitura instantânea. A sua `Memory` é
  testada pelos testes `Computer*`.
- `RAM4K.tst`, `RAM16K.tst`: grandes demais para simular feitos de `Nand`. O
  iverilog passou de 8 GB e 16 minutos só compilando a `RAM4K`.

Velocidade: o iverilog faz ~100 mil instruções/s. O Verilator faz ~1,9 milhão/s
com o seu HDL e ~3,2 milhões/s com a referência.

Dependências: `python3`, OSS CAD Suite (o Makefile põe `$(OSS_CAD)/bin` no PATH;
padrão `../../../../oss-cad-suite-linux-x64-20261112/oss-cad-suite`) e `libsdl2-dev`.

## Placa Tang Nano 9K (`board/`)

| Pino | Sinal | Função |
|---|---|---|
| 52 | `clk27` | cristal de 27 MHz → 13,5 M instruções/s |
| 4 | `btn_s1_n` | botão S1 = reset (também há reset automático ao ligar) |
| 18 | `uart_rx` | teclado: um terminal no PC, 115200 8N1, pelo USB da placa |
| 10, 11, 13–16 | `led_n[5:0]` | os 6 primeiros pixels da tela (bits 0..5 de SCREEN[0]) |

Ainda não há vídeo: a porta de vídeo varre a tela como o futuro controlador
HDMI fará, e os LEDs capturam a palavra 0. Com o `KbdBits` (programa padrão
da placa), os LEDs mostram os bits da tecla digitada no terminal.

O teclado (`board/uart_keyboard.v`) converte os bytes do terminal em códigos
Hack. Setas, Home/End, PgUp/PgDn, Ins/Del e F1–F4 chegam como sequências ESC.
Como o terminal não avisa quando a tecla é solta, cada tecla fica
"pressionada" por 100 ms.

```sh
make test-board                     # simula a placa: bytes na UART -> kbd -> KbdBits -> LEDs
make board [HACK=prog.hack]         # yosys -> nextpnr (27 MHz) -> gowin_pack: build/board/hack.fs
make prog  [HACK=prog.hack]         # grava na SRAM do FPGA (some ao desligar)
make flash [HACK=prog.hack]         # grava na flash da placa (permanente)
screen /dev/ttyUSB1 115200          # terminal para digitar (sair: Ctrl-A, depois k)
```

O programa vai **dentro do bitstream**: trocar o `.hack` exige `make board` de novo
(cerca de 1 minuto). O `make board` tenta as sementes do place & route até uma
passar em 27 MHz; se nenhuma passar, ele não gera o bitstream.

Tempo e recursos (seu HDL, `LUTONLY=1`): **28–30 MHz** (alvo 27), 723 LUTs (8%),
207 FFs, 25/26 BSRAM. Para comparar:

| Variante | Fmax |
|---|---|
| seu HDL, `LUTONLY=1` (padrão) | 27,9–30,2 MHz |
| seu HDL, `LUTONLY=0` | 26,1–30,2 MHz (às vezes reprova) |
| seu HDL, `KEEP="Nand"` (uma LUT por Nand) | ~4,9 MHz |
| referência (`DESIGN=ref`) | ~33,9 MHz |

Se o `openFPGALoader` der erro de permissão, crie
`/etc/udev/rules.d/99-openfpgaloader.rules` com
`ATTRS{idVendor}=="0403", ATTRS{idProduct}=="6010", MODE="0664", GROUP="plugdev"`
e reconecte a placa.

## Falta para o FPGA

- Vídeo HDMI: feito no projeto [`../hdmi_teclado`](../hdmi_teclado/README.md), que usa este computador.
- (Opcional) carregar o `.hack` pela UART, sem gerar outro bitstream.
