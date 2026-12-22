# 8088 no Tang Nano 9K

O computador 8088 deste repositório, feito com os `.hdl`, para rodar o MS-DOS 6.22
dentro da placa. É a versão da placa do [`../../8086`](../../8086/tang9k/README.md) com
barramento de 8 bits; o que foi testado na placa física até agora foi a do 8086.
**Esta passou nas simulações (`sim`, `sim-video`, `sim-disco`) e ainda não foi gravada na placa.**

O disco na flash é o mesmo nas duas: `make prog` aqui ou lá troca só o processador.

```sh
make prog        # gera o bitstream (~2 min na primeira vez) e grava na SRAM do FPGA
make janela      # teclado do DOS numa janela; a tela é o monitor HDMI
make terminal    # ou o teclado neste terminal (Ctrl+] sai)
make flash       # deixa permanente: a placa liga direto no DOS
```

O botão S1 reinicia o DOS. Ao ligar, a placa leva ~1,5 s copiando o disco da flash antes de iniciar.

**O que o DOS grava fica na flash**, 2 segundos depois da última gravação. Só desligue
com o **LED 2 apagado**: aceso, ele ainda está salvando; piscando, a flash recusou uma
gravação. Desligar com ele aceso pode perder ou misturar as últimas alterações.

## O que roda

- `QBASIC` (leva uns 5 s para abrir) e o editor de texto do DOS 6.22, que é ele mesmo:
  `qbasic /editor arquivo.txt`.
- O `EDIT.EXE` desta imagem **não roda**: é o do Windows 95 e usa instruções do 80286
  (`push imediato`, `leave`), que o 8088 não tem. Ele trava; Ctrl+Alt+Del ou S1 voltam.
  No QEMU ele abre, porque lá o processador é mais novo.

## Etapas

- [x] 1. Memórias: PSRAM e flash externa testadas na placa
- [x] **2. Boot do MS-DOS 6.22, com o terminal do Ubuntu como tela e teclado**
- [x] 3. Gravações do DOS salvas na flash
- [x] 4. Texto 80×25 no HDMI, com teclado completo (`EDIT`, `QBASIC`)

## Como está montado

```
 seus .hdl (Computer8088Tang)          rtl/sistema.v                      rtl/psram.v
 CPU, PIC, PIT, UART, IDE  ──pedido──▶ ponte: guarda a escrita, ──▶ PSRAM: RAM do 8088
   13,5 MHz                ◀──ready──  espera a leitura              e cópia do disco
                                       BIOS em BSRAM                     54 MHz
```

- **`hdl/Computer8088Tang.hdl`**: o `Computer8088` com a memória do lado de fora.
  CPU, controladores e portas são os mesmos `.hdl` de `../hdl` e do Hack.
- **De 8 para 16 bits**: a PSRAM, a BIOS e o disco são de 16 bits. Na leitura, A0 escolhe
  a metade da palavra; na escrita, a máscara de bytes grava só a metade certa.
- **`ready`**: leituras da PSRAM levam alguns estados de espera. Escritas são
  guardadas pela ponte, e a CPU só espera se a anterior não terminou.
- **Temporizador**: conta a 1,193182 MHz, como no PC (pino `hold` do `PIT8253`).
- **Vídeo** (`rtl/video_texto.v`): texto 80×25 em 16 cores, 640×480 a 60 Hz. O que a
  CPU grava em B8000–BBFFF vai para a PSRAM e também para uma cópia em BSRAM, que o
  vídeo lê. Modos gráficos não existem.
- **Portas de vídeo e teclado** (`hdl/PortasPC.hdl`): as do CGA (3D4h, 3D8h, 3DAh) e
  a 60h.
- **Teclado** (`rtl/teclado.v`): o PC envia os códigos de apertar e soltar de um
  teclado de PC, e cada um gera a IRQ1, como `EDIT` e `QBASIC` esperam. Teclado
  americano; acentos saem como Alt + número.
- **Serial**: o texto que passa pela BIOS também sai pela USB. Print Screen (Ctrl+P no
  `make terminal`) manda a tela inteira. A BIOS espera o byte anterior sair (pino `txBusy` do `UART8250`).
- **BIOS**: a mesma `../sw/bios.S`. Na placa só existem F0000–F0FFF e FF000–FFFFF.
- **Disco** (`rtl/disco_flash.v`): o DOS usa uma cópia na PSRAM. Os blocos de 4 KB que
  ele muda são comparados com a flash e, se diferirem, apagados, regravados e
  conferidos (até 3 tentativas), com o computador rodando. Regravar o mesmo conteúdo
  não gasta a flash.
- **LEDs**: 0 carregando o disco, 1 lendo o disco, 2 salvando o disco (não desligue),
  3 enviando, 4 recebendo, 5 CPU rodando.

Ocupa 6.113 LUT4 (70%), 1.742 flip-flops e 14 de 26 BSRAM, quase o mesmo que o 8086. A
CPU chegaria a ~21 MHz; roda a 13,5.

## Mapa das memórias

| Onde | Endereços | Conteúdo |
|---|---|---|
| Flash externa (4 MB) | `000000`–`00FFFF` | demo de fábrica da Sipeed (não mexer; cópia em `backup/`) |
| | `200000`–`3FFFFF` | **imagem do disco, até 2 MB** (hoje, o DOS 6.22) |
| PSRAM (usa 4 de 8 MB) | `000000`–`0FFFFF` | RAM do 8088 |
| | `100000`–`2FFFFF` | cópia de trabalho do disco |

Os bitstreams ficam na flash **interna** do FPGA, separada desta.

## Memórias: testar e trocar o disco

```sh
make disco IMG=arquivo.img   # grava outra imagem (até 2 MB) por cima da atual e confere
make copia-disco ARQ=x.img   # traz o disco da placa para o PC, com o que o DOS gravou
make memoria memoria-testa   # testa a PSRAM inteira e a leitura da flash
make prog                    # devolve o computador à placa
make sim                     # simula o boot, sem a placa
make sim-video               # simula e confere uma tela e teclas de teste
make sim-disco               # simula gravações e a cópia para a flash, com falhas
```

## Resultados das memórias na placa (54 MHz, medidos com a versão do 8086)

- PSRAM: 0 erros em 4 MB com todos os padrões, inclusive escrita de um só byte.
- Fase do CK de 22° a 158°: 0 erros. O padrão, 90°, está no meio da janela.
- Leitura em 13 clocks (240 ns), 16 quando coincide com o refresh.
- Flash (Puya P25Q32): cópia de 2 MB para a PSRAM em 1,9 s.

## Armadilhas encontradas (yosys/nextpnr/apicula)

- `PSDA_SEL` do `rPLL` precisa ser texto literal (`"0100"`). Um vetor de bits é
  aceito sem aviso e a saída defasada fica parada.
- No `ODDR`, o dado sai 3 clocks depois do controle de alta impedância (`TX`).
- O nextpnr não analisa caminhos entre clocks diferentes (`clk` → `clk_p`).
- A 81 MHz a bancada não fecha o tempo (chega a ~75 MHz).

O controlador `rtl/psram.v` é adaptado do projeto
[psram-tang-nano-9k](https://github.com/zf3/psram-tang-nano-9k), de Feng Zhou
(Apache-2.0, ver `rtl/LICENSE-APACHE.txt`).
