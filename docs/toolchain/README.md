# Toolchain

Ferramentas usadas pelas máquinas deste repositório, com a versão que está
funcionando. Ao trocar de versão, atualize a tabela.

| Ferramenta | Versão em uso | Usada por | Instalação |
|---|---|---|---|
| Java (OpenJDK) | 11 | ferramentas do nand2tetris (`machines/hack/tools`) | `sudo apt install openjdk-11-jre` |
| OSS CAD Suite | 2026-11-12 | Hack FPGA: iverilog, verilator, yosys, nextpnr, openFPGALoader | ver abaixo |
| libsdl2 | — | Hack FPGA: `make sdl` (tela simulada) | `sudo apt install libsdl2-dev` |
| Python 3 | — | Hack FPGA: `tools/hdl2v.py`, `sim/run_tests.py` | já vem no sistema |
| Logisim Evolution | — | circuitos `.circ` | https://github.com/logisim-evolution/logisim-evolution/releases |

## OSS CAD Suite

Baixe o pacote `linux-x64` em
https://github.com/YosysHQ/oss-cad-suite-build/releases e extraia **fora** do
repositório.

O Makefile do Hack procura a suíte em
`../oss-cad-suite-linux-x64-20261112/oss-cad-suite`, relativo à raiz do
repositório. Se ela estiver em outro lugar, informe o caminho:

```sh
make -C machines/hack/fpga test OSS_CAD=/caminho/para/oss-cad-suite
```
