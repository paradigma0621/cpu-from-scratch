# 8088-Minix1: como rodar

Todos os comandos partem de `machines/8088-Minix1/`. Os pré-requisitos são os do
[`../8088`](../8088/RUNBOOK.md): Python 3, Java, OSS CAD Suite, GNU binutils e um
compilador C++ (para o Verilator).

## 1. Baixar os disquetes

```sh
python3 tools/baixa_minix.py
```

São os oito disquetes de 360 KB do MINIX 1.1, guardados pelo
[PCjs](https://www.pcjs.org/software/pcx86/sys/unix/minix/1.1/). Vão para
`third_party/minix1.1/`, fora do git.

## 2. Usar o MINIX

```sh
python3 tools/minix.py
```

O terminal precisa de 80 colunas e 26 linhas. Na primeira vez o Verilator compila a máquina.

1. Aparece o menu de boot. **Troque o disquete antes de continuar**: F6 (Root).
2. Aperte `=`. O MINIX copia o disquete Root para um disco em memória.
3. Quando ele pedir o disquete `/usr`: F7, Enter.
4. A data: mês, dia, ano, hora, minuto e segundo, dois dígitos cada (`122987120000`). O
   ano vai até 99, sempre de 1900.
5. Entre como `root`, senha `Geheim`; ou `ast`, senha `Wachtwoord`.

| Tecla | O que faz |
|---|---|
| F5 a F8 | põe o disquete 1 a 4 na unidade A |
| Alt+1 a Alt+4 | o mesmo, se o terminal não usar essas teclas para mudar de aba (o Ptyxis e o GNOME Terminal usam) |
| Ctrl+] | desliga a máquina |

O disquete 4 já está na unidade B: `/etc/mount /dev/fd1 /user`.

Antes de trocar um disquete montado ou de desligar: `sync`, e `/etc/umount /dev/fd0`.

O que você grava fica nas cópias em `build/discos/`; os originais não mudam. Para recomeçar
do zero, `--novos`. Para ter as fontes à mão, `--discos 1,2,3,5` (o último vai para a
unidade B). `python3 tools/minix.py --help` mostra o resto.

## 3. Testar

```sh
python3 testes/gera_testes.py      # refaz os .tst/.cmp (só se mudar um modelo)
python3 tools/testa.py             # chips no Java e no iverilog; peças rápidas = portas
```

O simulador em Java anota a última pasta aberta em `machines/hack/tools/bin/Hardware
Simulator.dat`, que está no git. Depois dos testes, desfaça com `git checkout`.

O sistema inteiro, com roteiros que digitam e conferem a resposta:

```sh
python3 tools/minix.py --roteiro roteiros/basico.txt     # arquivos, pipes, gravação
python3 tools/minix.py --roteiro roteiros/compila.txt    # compila e roda um programa em C
python3 tools/minix.py --roteiro roteiros/testes.txt     # a bateria de testes do MINIX
python3 tools/minix.py --roteiro roteiros/fsck.txt       # confere o disquete Root
```

Até o login são uns 200 milhões de clocks, cerca de um minuto e meio. O `basico` leva uns
3 minutos, o `compila` uns 7 e o `testes`, uns 23: o simulador faz uns 2,3 milhões de
clocks por segundo.

Cada roteiro usa cópias novas dos disquetes, numa pasta só dele: dá para rodar os quatro ao
mesmo tempo, mas não o mesmo roteiro duas vezes. A linguagem dos roteiros está no começo de
[`sim/console.cpp`](sim/console.cpp).

`--portas` simula Nand por Nand, sem as peças rápidas: sete vezes mais devagar.
