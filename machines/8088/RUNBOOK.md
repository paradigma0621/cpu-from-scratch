# Intel 8088: como rodar

Todos os comandos partem de `machines/8088/`.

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

Os testes foram capturados de um 8088 real. A amostra (~20 MB) fica em `testes/sst/`,
fora do git. Baixe-a uma vez (~25 s):

```sh
python3 tools/baixa_sst.py           # ~200 testes por opcode
```

Depois rode:

```sh
python3 tools/sst.py                 # tudo: 84 mil testes (~15 s, mais ~15 s de compilação na 1ª vez)
python3 tools/sst.py -w 2            # idem, com 2 estados de espera por acesso
python3 tools/sst.py -v F6.7 27      # só alguns opcodes, com detalhes das falhas
```

Além de registradores, flags e memória, ele confere cada acesso da EU ao barramento
(tipo, endereço, byte e ordem). No fim, mostra os clocks gastos aqui e no chip real;
essa parte é só uma medida, não um teste.

## 4. Rodar o computador com um programa

```sh
python3 tools/roda.py sw/monitor.S --digita 'ola, 8088!\r'
```

O monitor imprime uma mensagem pela serial, ecoa em maiúsculas o que se digita
(interrupção IRQ4 → 8259 → INT 0Ch) e, no Enter, mostra quantas interrupções do
temporizador (IRQ0) já ocorreram:

```
Computador 8088 em HDL (nand2tetris)
> OLA, 8088!
ticks = 001A
>
```

Outras opções do `roda.py`: `--ciclos N`, `--intervalo N` (clocks entre bytes
digitados), `--inicio N`, `--sim iverilog|verilator`, `--disco arquivo.img` e
`--teclado`.

### Com o teclado

`--teclado` liga o teclado do terminal à serial: cada tecla vira um byte que
chega à UART (e à IRQ4), como o `--digita`, mas na hora em que é digitada.
O terminal fica em modo cru (sem eco: o que aparece é o eco do programa),
o Enter chega como CR (13) e o Ctrl+C vai para a máquina. **Ctrl+]** encerra a
simulação. Sem `--ciclos`, ela roda sem limite.

```sh
python3 tools/roda.py sw/monitor.S --teclado
```

O `tb_computer.v` consulta o teclado a cada 1000 clocks por uma função em C
(`sim/teclado.cpp`, via DPI-C) e entrega no máximo um byte a cada `--intervalo`
clocks, porque a UART só guarda um byte; o resto espera no buffer do terminal.
Só funciona no Verilator. Se a entrada vier de um pipe, os bytes são lidos do
mesmo jeito.

### Com disco

`--disco` liga uma imagem (até 2 MB) ao disco IDE. **O arquivo é modificado**:
o que o programa grava vai direto para ele. O `sw/disco.S` lê o setor 0 e
incrementa um contador no último setor de um disquete de 360 KB:

```sh
mformat -C -f 360 -i teste.img ::                     # disquete FAT12 vazio
python3 tools/roda.py sw/disco.S --disco teste.img --ciclos 300000
```

```
Teste do disco IDE
setor 0: EB 3C 90 4D 54 4F 4F 34 30 34 38 00 02 02 01 00
assinatura: 55 AA
execucoes gravadas no disco: 1
```

A mesma ROM e a mesma imagem rodam no QEMU, que serve de referência (o contador
continua de onde parou):

```sh
qemu-system-i386 -M isapc -bios sw/disco.bin -nographic \
    -drive file=teste.img,format=raw,if=ide          # Ctrl+A e depois X para sair
```

### Dar boot no DOS

O `sw/bios.S` é uma BIOS mínima de PC IBM sobre este hardware: vídeo (INT 10h)
e teclado (INT 16h) pela serial, disquete A: (INT 13h) sobre o disco IDE,
relógio (INT 08h/1Ah) e boot (INT 19h). Com ela, uma imagem de disquete de DOS
2.x dá boot. A geometria (setores por trilha, cabeças, total) vem do BPB do
setor de boot; sem BPB, vale 360 KB.

Para usar o DOS digitando, use `--teclado`. O boot leva ~3,6 milhões de clocks
(uns 10 segundos no Verilator) até pedir a data:

```sh
  cp misc/DOS-2.0-Boot.img misc/dos.img
  python3 tools/roda.py sw/bios.S --disco misc/dos.img --teclado --intervalo 20000
```

Sem `--teclado`, o `--digita` manda os bytes a partir do clock `--inicio`. O
que chega antes de o DOS pedir fica no buffer de teclado da BIOS (até 15
teclas). Os dois `\r` respondem à data e à hora pedidas no boot.
O que passar de 15 teclas enquanto o DOS está ocupado (carregando um programa
do disco, por exemplo) se perde: para sequências longas, aumente o
`--intervalo` (250000 dá folga até para abrir o `DEBUG`).

```sh
cp misc/DOS-2.0-Boot.img misc/dos.img                           # o DOS grava no disco
python3 tools/roda.py sw/bios.S --disco misc/dos.img --ciclos 60000000 \
    --inicio 3000000 --intervalo 20000 --digita '\r\rdir\r'
```

```
BIOS do Computador 8088 (nand2tetris): 640 KB, disco IDE como A:
Iniciando pelo disco...
Current date is Sun  0-00-1980
Enter new date: 
Current time is  0:00:01.47
Enter new time: 


The COMPAQ Personal Computer MS-DOS
Version 2.11

(C) Copyright COMPAQ Computer Corp. 1982, 83, 84
(C) Copyright Microsoft 1981, 82, 83

A>dir

 Volume in drive A is COMPAQ DOS 
 Directory of  A:\

COMMAND  COM    18272   5-30-84  12:00p
ANSI     SYS     1593   5-30-84  12:00p
FORMAT   COM     6496   5-30-84  12:00p
CHKDSK   COM     6468   5-30-84  12:00p
SYS      COM     1600   5-30-84  12:00p
DISKCOPY COM     2122   5-30-84  12:00p
DISKCOMP COM     1850   5-30-84  12:00p
COMP     COM     2259   5-30-84  12:00p
...
```

São ~3 minutos para 60 milhões de clocks. No QEMU, a mesma ROM e a mesma imagem
dão boot em 1 segundo, com a serial no terminal:

```sh
qemu-system-i386 -M isapc -bios sw/bios.bin -nographic \
    -drive file=misc/dos.img,format=raw,if=ide       # Ctrl+A e depois X para sair
```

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

### Para o DOS (`.COM`)

Um programa que roda **dentro do DOS** não vai para a ROM: é um `.COM`, que o
DOS carrega em `PSP:0100h` com CS = DS = ES = SS = PSP. O `tools/com.py` monta
o `.S` ligado em 0100h (`.text`, `.rodata` e `.data` juntos; `.bss` depois,
fora do arquivo) e, com `--disco`, copia o `.COM` para a raiz da imagem pelo
mtools. Veja `sw/dos/hello.S`, que usa INT 21h/09h, 40h e 4Ch e lê a linha de
comando do PSP.

```sh
python3 tools/com.py sw/dos/hello.S --disco misc/dos.img
python3 tools/roda.py sw/bios.S --disco misc/dos.img --teclado --intervalo 20000
```

```
A>hello um dois tres
Ola! Este HELLO.COM foi montado no Linux e roda no 8088 de HDL.
Linha de comando: [ um dois tres]
```

A imagem do DOS 2.0 tem só ~6 KB livres; para programas maiores, apague o que
não usa da cópia (`mdel -i misc/dos.img ::BASICA.EXE`, por exemplo). Para
conferir rápido, rode no QEMU antes (`qemu-system-i386 -M isapc -bios
sw/bios.bin -nographic -drive file=misc/dos.img,format=raw,if=ide`).

Programas em C também viram `.COM`: o `com.py` compila `.c` com o gcc-ia16
(modelo tiny, sem biblioteca C), junto com o `sw/dos/c/crt0.S`, e confere que
sobra espaço para a pilha no segmento.

### O assembler dentro do DOS

`sw/dos/asm/` é um assembler 8086 (sintaxe do NASM) que roda no DOS 2.0 e gera
`.COM`. Detalhes, sintaxe e limites em [`docs/asm.md`](docs/asm.md).

```sh
python3 tools/com.py sw/dos/asm/asm.c sw/dos/asm/dos.c sw/dbg/mapa.c --saida build/asm/ASM.COM \
    --disco misc/dos.img
mcopy -o -i misc/dos.img sw/dos/hello.asm ::HELLO.ASM
python3 tools/roda.py sw/bios.S --disco misc/dos.img --teclado --intervalo 20000
```

```
A>asm hello.asm
HELLO.COM: 132 bytes
```

Os testes comparam a saída com a do NASM, no Linux, no DOS do QEMU e no 8088
de HDL:

```sh
python3 tools/testa_asm.py           # Linux (segundos)
python3 tools/testa_asm.py --dos     # + dentro do DOS 2.0, no QEMU
python3 tools/testa_asm.py --sim     # + o hello.asm na simulação porta a porta
```

## 6. Mudar o microcódigo

```sh
$EDITOR microcodigo/8086.uasm
python3 tools/uasm.py                # regera as 4 ROMs em hdl/ e o 8086.lst
python3 testes/gera_testes.py        # atualiza os .cmp do UcodeROM e do DispatchROM
python3 tools/sst.py                 # confere que nada quebrou
python3 tools/rom_circ.py --verifica # leva as ROMs novas para o logisim/computador8088.circ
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
python3 tools/hdl_circ.py Disk IDE   # (re)gera esses circuitos no logisim/computador8088.circ
python3 tools/disco_logisim.py teste.img  # imagem de disco -> teste.logisim.hex
```

O `hdl_circ.py` traduz um `.hdl` para um `<circuit>` do `.circ`, no mesmo estilo
dos outros: uma célula por parte (os chips do curso viram componentes nativos do
Logisim, os deste projeto viram subcircuitos), túneis com os nomes dos fios e
splitters para as faixas de bits. Se o circuito já existe, é substituído; a
aparência do bloco é refeita, então confira as ligações de quem o usa.

No Logisim, o `Disk` é uma RAM de 2 MB que começa vazia. Para pôr uma imagem
nela: `disco_logisim.py`, depois botão direito na RAM do circuito `Disk` >
Load Image > o `.logisim.hex`. O que o programa grava fica só na RAM (salve com
Save Image, se quiser).

## 8. Problemas conhecidos

| Sintoma | Causa | Solução |
|---|---|---|
| `sst.py` não encontra testes | `testes/sst/` vazio | `python3 tools/baixa_sst.py` |
