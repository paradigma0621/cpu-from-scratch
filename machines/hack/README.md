# Hack (nand2tetris)

O computador de 16 bits do curso *nand2tetris* (Nisan & Schocken), montado a
partir de portas `Nand`. Ele roda no simulador do curso e, traduzido para
Verilog, também no FPGA Tang Nano 9K.

## Status

- [x] Projetos 1–3: portas lógicas, ALU e memória
- [x] Projeto 4: programas em linguagem de máquina
- [x] Projeto 5: CPU e Computer
- [x] HDL do curso traduzido para Verilog e simulado (iverilog / Verilator + SDL)
- [x] Bitstream para o Tang Nano 9K (teclado pela UART, LEDs)
- [x] Vídeo HDMI e teclado do PC no Tang Nano 9K, testados na placa
- [ ] Projetos 6–12: assembler, VM, compilador, SO

## Como está construída

| Pasta | Conteúdo |
|---|---|
| `projects/` | projetos do curso: os `.hdl` são meus; os `.tst` e `.cmp` são do curso |
| `tools/` | ferramentas oficiais do nand2tetris (HardwareSimulator, CPUEmulator…) |
| `testa_projetos.sh` | roda todos os `.tst` dos projetos 1–5 |
| `fpga/` | tradução para Verilog, simulação e placa Tang Nano 9K (ver [`fpga/README.md`](fpga/README.md)) |
| `hdmi_teclado/` | Tang Nano 9K com HDMI: cada tecla do PC muda a imagem (ver [`hdmi_teclado/README.md`](hdmi_teclado/README.md)) |
| `logisim/` | o Hack desenhado no Logisim Evolution |
| `programs/` | meus programas em assembly Hack |
| `notes/` | notas de estudo |

O [8086](../8086) reaproveita os `.hdl` dos projetos 1–3, o simulador em
`tools/` e o tradutor `fpga/tools/hdl2v.py`. Mudar esses caminhos quebra os
scripts de lá.

## Para executar

Ver [`RUNBOOK.md`](RUNBOOK.md).

## Referências

- *The Elements of Computing Systems*, 2ª ed., caps. 1–5
- https://www.nand2tetris.org
