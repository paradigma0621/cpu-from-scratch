# Intel 8086: como rodar

Todos os comandos partem de `machines/8086/`.

## 1. Pré-requisitos

- Python 3.
- Java 11+ para o simulador do curso, que fica em
  [`../hack/tools`](../hack/tools).
- OSS CAD Suite (iverilog e Verilator), a mesma do Hack no FPGA.
- GNU binutils (`as`, `ld`, `objcopy`) com suporte a i386, para montar
  programas.
- gcc-ia16, só para programas em C. Fica fora do repositório, em
  `../../../gcc-ia16/`, ao lado do OSS CAD Suite (ver abaixo).
- Graphviz (`dot`), só para redesenhar o diagrama de hierarquia.

Os scripts também usam dois arquivos do Hack: os `.hdl` dos projetos 1–3
(`../hack/projects`) e o tradutor `../hack/fpga/tools/hdl2v.py`.

Detalhes de instalação em [`docs/toolchain/`](../../docs/toolchain/README.md).

### Instalar o gcc-ia16 (sem sudo)

Os pacotes vêm da PPA [tkchia/build-ia16](https://launchpad.net/~tkchia/+archive/ubuntu/build-ia16).
Não há build para o Ubuntu 25.10, então use os de 24.04 (`noble`), extraídos
numa pasta. Os binários do binutils vêm com o caminho das bibliotecas fixo em
`/usr/...`, por isso o `patchelf` troca esse caminho por um relativo.

```sh
cd ../../..                                  # pasta do oss-cad-suite
U=https://ppa.launchpadcontent.net/tkchia/build-ia16/ubuntu
curl -s $U/dists/noble/main/binary-amd64/Packages.gz | gunzip > Packages
mkdir -p gcc-ia16-debs gcc-ia16
for p in binutils-ia16-elf gcc-ia16-elf libnewlib-ia16-elf; do
  f=$(awk -v p=$p '$1=="Package:"{c=$2} c==p&&$1=="Filename:"{print $2;exit}' Packages)
  curl -sSfL -o gcc-ia16-debs/${f##*/} $U/$f
  dpkg-deb -x gcc-ia16-debs/${f##*/} gcc-ia16
done
D=gcc-ia16/usr
r='$ORIGIN/../x86_64-linux-gnu/ia16-elf/lib:$ORIGIN/../../x86_64-linux-gnu/ia16-elf/lib'
for f in $D/bin/* $D/ia16-elf/bin/*; do
  readelf -d $f 2>/dev/null | grep -q RUNPATH && patchelf --set-rpath "$r" $f
done
gcc-ia16/usr/bin/ia16-elf-gcc --version      # ia16-elf-gcc (GCC) 6.3.0
```

## 2. Testar os chips

```sh
python3 tools/testa.py               # simulador oficial + iverilog
python3 tools/testa.py --java        # só o simulador oficial
python3 tools/testa.py --verilog     # só o iverilog
python3 tools/testa.py ALU8086 PIC   # só os chips cujo nome bate com o filtro
```

Resultado esperado: os 73 testes passam nos dois simuladores.

Na interface gráfica: abra qualquer `hdl/*.hdl` no HardwareSimulator
(`bash ../hack/tools/HardwareSimulator.sh`) e rode o `.tst` correspondente.
O teste do computador inteiro é `hdl/ComputerOla.tst`: ele escreve `sw/ola.bin` na
ROM com comandos `set ROM32K[i]`, calcula 6×7 com `MUL` e confere o resultado enviado pela serial.

## 3. Conferir a CPU contra a SingleStepTests

A amostra da suíte fica em `testes/sst/`. Se a pasta estiver vazia, baixe-a:

```sh
python3 tools/baixa_sst.py           # ~400 testes por opcode
```

Depois rode:

```sh
python3 tools/sst.py -n 50           # 50 testes por opcode (~2 min)
python3 tools/sst.py -v F6.7 27      # só alguns opcodes, com detalhes das falhas
```

O log completo da última rodada grande fica em `build/sst_completo.log`.

## 4. Rodar o computador com um programa

```sh
python3 tools/roda.py sw/monitor.S --digita 'ola, 8086!\r'
```

O monitor imprime uma mensagem pela serial, ecoa em maiúsculas o que se digita
(interrupção IRQ4 → 8259 → INT 0Ch) e, no Enter, mostra quantas interrupções do
temporizador (IRQ0) já ocorreram:

```
Computador 8086 em HDL (nand2tetris)
> OLA, 8086!
ticks = 001A
>
```

Outras opções do `roda.py`: `--ciclos N`, `--intervalo N` (clocks entre bytes
digitados), `--inicio N` e `--sim iverilog|verilator`.

Por padrão o `roda.py` usa o Verilator, que compila o circuito (ainda porta a
porta) para C++: ~250 mil clocks/s, contra ~225 clocks/s do iverilog
(`sw/primos.S --ciclos 400000` cai de ~30 min para ~1,5 s). A compilação
(~15 s) fica em cache em `build/computador/verilator/` e só é refeita quando o
Verilog gerado muda.

## 5. Escrever um programa

### Em assembly

Use `.code16` e `.arch i8086` (GNU as, sintaxe Intel ou AT&T). O programa fica
na ROM em F000:0000; o vetor de reset em F000:FFF0 é preenchido
automaticamente. Veja `sw/monitor.S`.

```sh
python3 tools/monta.py sw/meu.S      # gera sw/meu.bin (imagem crua de 64 KB da ROM)
```

### Em C

O `monta.py` compila arquivos `.c` com o gcc-ia16 (`-march=i8086`, modelo
`small`), junto com o `sw/c/crt0.S` e o `sw/c/rom.ld`. O `roda.py` aceita `.c`
do mesmo jeito. Veja `sw/olamundo.c`.

```sh
python3 tools/roda.py sw/olamundo.c  # Olá, mundo! ... 8! = 40320
```

| Onde | O quê |
|---|---|
| ROM, CS = F000h | `.text`, com o `crt0` primeiro |
| RAM, DS = ES = SS = 1000h (10000h–1FFFFh) | `.rodata`/`.data` em DS:0000 (copiados da ROM pelo `crt0`), depois `.bss` (zerada); pilha a partir de DS:FFFE |

Não há biblioteca C: nada de `printf` ou `malloc`. A E/S é por portas, com
`inb`/`outb` de `sw/c/hw.h`. Se `main` voltar, a CPU para em `HLT`.

O `.bin` é o único formato da ROM. O Verilog (`roda.py`) lê o arquivo direto. Para
o simulador oficial, que só carrega o ROM32K a partir de `.hack`, o
`tools/rom_tst.py` converte o `.bin` em comandos `set ROM32K[i]` dentro do `.tst`,
entre as linhas `// ROM: inicio` e `// ROM: fim`:

```sh
python3 tools/rom_tst.py sw/ola.bin hdl/ComputerOla.tst
```

## 6. Mudar o microcódigo

```sh
$EDITOR microcodigo/8086.uasm
python3 tools/uasm.py                # regera as 4 ROMs em hdl/ e o 8086.lst
python3 testes/gera_testes.py        # atualiza os .cmp do UcodeROM e do DispatchROM
python3 tools/sst.py                 # confere que nada quebrou
python3 tools/rom_circ.py --verifica # leva as ROMs novas para o logisim/computador8086.circ
```

O `rom_circ.py` refaz só os quatro subcircuitos de ROM do `.circ` (uma célula por
parte do HDL, ligada por túneis) e mantém o resto do arquivo como está. Com
`--verifica`, roda cada ROM no Logisim (`logisim-evolution --tty table`) e compara
a tabela-verdade inteira com o HDL. A cópia que o Logisim lê fica em
`~/snap/logisim-evolution/common/`, porque o snap não lê arquivos fora dessa pasta.

## 7. Outras tarefas

```sh
python3 tools/gera_verilog.py        # só traduz o HDL para build/gen/
python3 tools/diagrama.py            # redesenha docs/hierarquia.png/.svg
```

## 8. Problemas conhecidos

| Sintoma | Causa | Solução |
|---|---|---|
| `sst.py` não encontra testes | `testes/sst/` vazio | `python3 tools/baixa_sst.py` |
