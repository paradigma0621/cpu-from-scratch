# Hack: como rodar

Todos os comandos partem de `machines/hack/`.

## 1. Pré-requisitos

- Java 11+ para as ferramentas do curso.
- Só para o FPGA: OSS CAD Suite, `python3` e `libsdl2-dev`.

Detalhes em [`docs/toolchain/`](../../docs/toolchain/README.md).

## 2. Testar os chips no simulador do curso

```sh
./testa_projetos.sh          # projetos 1 a 5
./testa_projetos.sh 3 5      # só os projetos 3 e 5
```

Resultado esperado: `N passaram, 0 falharam`. O `Fill.tst` é interativo e
fica de fora.

Para abrir os simuladores com interface gráfica:

```sh
bash tools/HardwareSimulator.sh
bash tools/CPUEmulator.sh
```

## 3. Simular o Hack em Verilog (FPGA)

```sh
cd fpga
make gen                                    # traduz projects/**/*.hdl -> gen/
make test                                   # .tst oficiais contra os chips traduzidos
make run HACK=../projects/5/Rect.hack       # roda um programa (VCD=1 grava formas de onda)
make sdl HACK=examples/KbdBits.hack         # janela com a tela do Hack e teclado do PC
```

## 4. Gravar no Tang Nano 9K

```sh
cd fpga
make test-board                  # simula a placa antes de gravar
make board HACK=prog.hack        # gera build/board/hack.fs
make prog  HACK=prog.hack        # grava na SRAM (perde ao desligar)
make flash HACK=prog.hack        # grava na flash (permanente)
```

O teclado chega por um terminal serial no USB da placa, a 115200 8N1. Os
LEDs mostram os 6 primeiros pixels da tela. A pinagem completa está em
[`fpga/README.md`](fpga/README.md).

## 5. Tang Nano 9K com HDMI e teclado do PC

```sh
cd hdmi_teclado
make test                        # simula da UART ao HDMI
make prog                        # gera o bitstream e grava na SRAM
make teclado                     # envia as teclas deste terminal para a placa
```

## 6. Problemas conhecidos

| Sintoma | Causa | Solução |
|---|---|---|
| `make` não acha `verilator`/`yosys` | OSS CAD Suite fora do caminho padrão | `make … OSS_CAD=/caminho/oss-cad-suite` |
| `RAM4K.tst`/`RAM16K.tst` não terminam em `make test` | grandes demais feitos de `Nand` | ficam de fora; a memória é testada pelos testes `Computer*` |
