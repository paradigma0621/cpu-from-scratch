# Intel 8086

Um computador completo com um **8086** construído com a HDL do nand2tetris, a
partir das **minhas** portas dos projetos 1–3 do Hack (Nand → Not → ... →
Register), em [`../hack/projects`](../hack/projects).

A CPU reproduz a estrutura interna do 8086: BIU com fila de pré-busca de 6 bytes
e EU **microprogramada**, com loader, Group Decode ROM, Translation ROM, ROM de
microcódigo, tmpA/tmpB/tmpC, sub-rotina de um nível e a operação X que serve as
oito operações da ALU. O computador tem RAM, ROM, temporizador, controlador de
interrupções, porta serial e disco IDE.

![hierarquia](docs/hierarquia.png)

## Status

- [x] Chips das camadas 1–5 (lógica → computador), cada um com `.tst`/`.cmp`
- [x] Todos os chips carregam e rodam no simulador oficial (HardwareSimulator)
- [x] Microcódigo: 490 microinstruções, montado por `tools/uasm.py`
- [x] Conjunto de instruções do 8086 completo, incluindo as não documentadas
- [x] Conferido contra ~120 mil testes da suíte SingleStepTests (estados
      capturados de um Intel 80C86A real)
- [x] HDL traduzido para Verilog e simulado no iverilog (reaproveita o
      `hdl2v.py` do Hack)
- [x] Computador inteiro roda um monitor com serial, temporizador e interrupções
- [x] Disco IDE: lê e grava uma imagem `.img`; a mesma ROM roda no QEMU
- [x] BIOS mínima (`sw/bios.S`): dá boot no MS-DOS 2.11 (Compaq) pelo disco IDE
- [x] Assembler 8086 que roda dentro do DOS (`sw/dos/asm`), igual ao NASM byte a byte
- [x] Depurador no DOS (`sw/dbg`): passo a passo, breakpoints, linhas do fonte e rótulos do `.MAP`
- [x] Circuito no Logisim Evolution, com o disco IDE
- [ ] FPGA (Tang Nano 9K): memória na PSRAM e ROM de microcódigo na BSRAM

## Arquitetura

- **CPU8086 = BIU + EU.** A BIU tem os segmentos, o PC de pré-busca, o somador
  de endereços (segmento·16 + offset) e a fila de 6 bytes. A EU é controlada
  por microcódigo de 48 bits por palavra.
- **Barramento**: ciclos T1–T4 com Tw, pinos do modo mínimo, mas com `ad` (saída)
  e `dataIn` (entrada) separados, porque a HDL não tem pinos bidirecionais.
- **Computador**: AddressLatch, Memory8086 (RAM + ROM de 64 KB em F000:0000),
  IODecoder, PIC 8259, PIT 8253, UART 8250 e um disco IDE (subconjunto do ATA,
  com a imagem do disco num arquivo).

Detalhes em [`docs/arquitetura.md`](docs/arquitetura.md) e
[`docs/microcodigo.md`](docs/microcodigo.md).

## Como está construída

| Pasta | Conteúdo |
|---|---|
| `hdl/` | os chips (`.hdl`) e seus testes (`.tst`/`.cmp`), como nos projetos do curso |
| `microcodigo/` | `8086.uasm` (o microcódigo), `8086.lst` (listagem montada) e `ucode.json` |
| `sw/` | programas para a ROM (`monitor.S`, `ola.S`, `olamundo.c`, `disco.S`, `bios.S`); `sw/c/` tem o `crt0`, o script de linker e o `hw.h` dos programas em C; `sw/dos/` tem programas `.COM` para o DOS (`hello.S`) e `sw/dos/asm/`, um assembler 8086 que roda no DOS; `sw/dbg/` é o depurador `DBG.COM` (com o teste do passo a passo, o gerador do `.MAP` e o desmontador) |
| `tools/` | scripts Python (tabela abaixo) |
| `testes/` | `gera_testes.py` (modelos de referência que geram os `.tst`/`.cmp`) e `sst/` (amostra da SingleStepTests) |
| `sim/` | bancos de teste Verilog e primitivos (RAM16K, ROM32K, Nand, DFF) |
| `logisim/` | `computador8086.circ`, o computador no Logisim Evolution |
| `docs/` | `arquitetura.md`, `microcodigo.md`, `asm.md` (o assembler do DOS), diagrama de hierarquia (`.dot`/`.png`/`.svg`) |
| `build/` | saídas geradas (Verilog, simulações, logs); fora do git |

| Script | O que faz |
|---|---|
| `tools/uasm.py` | monta o microcódigo e gera as 4 ROMs em HDL |
| `tools/gera_verilog.py` | HDL → Verilog em `build/gen/`, usando `../hack/fpga/tools/hdl2v.py` |
| `tools/testa.py` | roda os `.tst` no simulador oficial e no iverilog |
| `tools/sst.py` | roda a suíte SingleStepTests contra a CPU |
| `tools/baixa_sst.py` | baixa a amostra da SingleStepTests para `testes/sst/` |
| `tools/monta.py` | monta (`.S`, GNU as) ou compila (`.c`, gcc-ia16) um programa 8086 e gera a imagem da ROM `.bin` |
| `tools/hdl_circ.py` | gera circuitos do `.circ` a partir dos `.hdl` (usado no `IDE` e no `Disk`) |
| `tools/disco_logisim.py` | imagem de disco `.img` → `.logisim.hex`, para carregar no `Disk` do Logisim |
| `tools/rom_circ.py` | leva as ROMs de microcódigo do HDL para o `logisim/computador8086.circ` (`--verifica` confere no Logisim) |
| `tools/rom_tst.py` | converte um `.bin` em comandos `set ROM32K[i]` dentro de um `.tst` |
| `tools/roda.py` | roda o computador inteiro com um programa (Verilator; `--sim iverilog` opcional; `--teclado` liga o teclado do terminal) |
| `tools/com.py` | monta (`.S`) ou compila (`.c`, gcc-ia16) um programa para o DOS (`.COM`, origem 100h) e copia para a imagem do disco |
| `tools/testa_asm.py` | testa o assembler do DOS contra o NASM, no Linux, no DOS do QEMU (`--dos`) e no 8086 de HDL (`--sim`) |
| `tools/testa_mapa.py` | testa o `.MAP` do debugger (`sw/dbg/mapa.c`) contra o mapa e a listagem do NASM (`--dos`: também dentro do DOS) |
| `tools/testa_dis.py` | testa o desmontador do debugger (`sw/dbg/dis.c`) contra o `ndisasm`, com ida e volta pelo NASM e pelo ASM (`--dos`: o `DIS.COM` dentro do DOS) |
| `tools/testa_dbg.py` | testa o depurador (`DBG.COM`) numa sessão digitada no DOS do QEMU (`--sim`: também no 8086 de HDL) |
| `tools/diagrama.py` | desenha `docs/hierarquia.png` a partir dos `.hdl` |

## Decisões de projeto

- **Só portas do curso.** Os chips básicos são os meus, dos projetos 1–3 do
  Hack; RAM16K, ROM32K e DFF são os built-ins do simulador.
- **ROMs como redes de Mux.** As quatro ROMs (microcódigo, dispatch,
  translation, group decode) são geradas como diagramas de decisão binária com
  nós compartilhados, para continuarem sendo HDL do curso.
- **Microcódigo escrito do zero**, mas com a organização do 8086 real
  (fonte → destino, tmpA/tmpB/tmpC, loader, sub-rotinas de um nível).
- **Barramentos separados** em vez de pinos bidirecionais (limitação da HDL).

## Limitações

- O comportamento de cada instrução é o do 8086, mas não a contagem de clocks.
- Não modelados: HOLD/HLDA, TEST/WAIT, LOCK, modo máximo.
- PIC, PIT e UART são versões simplificadas dos chips do PC.
- **FPGA**: o HDL traduz para Verilog pelo mesmo `hdl2v.py` do Hack, mas ainda
  não foi levado à Tang Nano 9K. Falta pôr a memória na PSRAM (1 MB não cabe na
  BSRAM) e trocar a ROM de microcódigo por BSRAM, como foi feito com o RAM16K
  no Hack.

## Para executar

Ver [`RUNBOOK.md`](RUNBOOK.md).

## Referências

- SingleStepTests/8086: https://github.com/SingleStepTests/8086
- Diagrama de blocos do 8086 (Wikimedia)
- *The Elements of Computing Systems*, 2ª ed., caps. 1–3
- *Operating Systems: Three Easy Pieces*
- PDFs ficam em `third_party/`, fora do git
