# Hack no Tang Nano 9K: teclado do PC → imagem no HDMI

Cada tecla digitada no Ubuntu vai pelo cabo USB-C até a placa e muda a imagem no
monitor. Quem desenha é um programa em assembly Hack, rodando no **seu**
computador: os `.hdl` de `../projects`, traduzidos por `../fpga`.

```
Ubuntu: tools/teclado.py ──USB-C (UART 115200)──▶ uart_keyboard ──▶ KBD (0x6000)
                                                                       │
                                     programa/teclas.asm no SEU Computer (Nand, DFF…)
                                                                       │
monitor ◀──HDMI── OSER10 ◀── tmds_encoder ◀── hdmi_video ◀──────── SCREEN (0x4000)
```

## Teclas

| Tecla | Imagem |
|---|---|
| letras, números, símbolos, setas | o desenho da tecla, com 256×256 pixels |
| Enter / Esc | tela preta / tela branca |
| Backspace | inverte a imagem atual |
| F1 / F2 / F3 | xadrez / faixas horizontais / faixas verticais |
| F4 | moldura (também é a tela inicial) |

A imagem fica depois que a tecla é solta. Letras com acento são ignoradas: não
existem no teclado do Hack. Alguns terminais capturam F1 (ajuda) antes do programa.

## Uso

Ligue a placa ao PC (cabo USB-C **de dados**) e ao monitor (HDMI). Depois:

```sh
make test       # simula da UART ao HDMI e confere 18 imagens (não precisa da placa)
make prog       # gera o bitstream e grava na SRAM (some ao desligar)
make teclado    # digite neste terminal; Ctrl-C sai
make flash      # quando estiver bom: grava na flash (permanente)
```

O `teclado.py` mostra `ok` quando a placa devolve o byte recebido.

## O que é seu e o que é novo

| Parte | Origem |
|---|---|
| CPU, ALU, PC, Memory, registradores, muxes, portas | seus `.hdl` (projetos 1, 2, 3 e 5) |
| ROM, RAM, Screen em BSRAM; teclado UART | `../fpga/prims` e `../fpga/board` |
| `programa/teclas.asm` | novo: o programa que escolhe e desenha as imagens |
| `programa/fonte.txt` | novo: os desenhos 8×8 em texto, fáceis de editar |
| `rtl/hdmi_video.v`, `rtl/tmds_encoder.v` | novo: varredura 640×480 e codificação TMDS |
| `board/tang9k_hdmi_top.v` | novo: PLL, serializadores e pinos |

O controlador de vídeo é Verilog comum, não feito com os seus chips.

Para mudar as imagens, edite `programa/teclas.asm` ou `programa/fonte.txt` e rode
`make prog`. Para rodar outro programa Hack no HDMI: `make prog HACK=outro.hack`
(limites: 12K de ROM e 6K de RAM, ver [`../fpga/README.md`](../fpga/README.md)).

## Detalhes

- **Vídeo:** 640×480 a 60 Hz (sinal DVI, sem áudio). A tela 512×256 fica no
  centro, com borda azul. As cores são parâmetros de `rtl/hdmi_video.v`.
- **Clocks:** 27 MHz → PLL 126 MHz → ÷5 = 25,2 MHz para o vídeo **e** o
  computador: 12,6 milhões de instruções/s (cada uma leva 2 clocks).
- **Recursos:** 875 LUT4 (10%), 272 FFs, 25/26 BSRAM; ~29 MHz de máximo.
- **LEDs:** os 6 bits baixos do código da última tecla. **S1:** reset.
- **Teclado:** o terminal não avisa quando a tecla é solta; cada uma fica
  "pressionada" por 100 ms. Segurar Backspace pode inverter mais de uma vez.

## Se não funcionar

| Sintoma | O que ver |
|---|---|
| `lsusb` não mostra `0403:6010` | cabo só de carga, ou placa sem energia |
| `openFPGALoader` sem permissão | regra udev em [`../fpga/README.md`](../fpga/README.md) |
| `teclado.py` diz SEM RESPOSTA | bitstream não gravado, ou porta errada: `make teclado PORTA=/dev/ttyUSB0` |
| tecla `ok`, LEDs mudam, monitor sem sinal | cabo HDMI, entrada do monitor, ou monitor que não aceita 640×480 |
| tecla `ok`, mas os LEDs não mudam | aperte S1 (reset) |
