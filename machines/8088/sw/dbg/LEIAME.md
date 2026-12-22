# Debugger: o passo a passo do 8086

Esta pasta é o começo de um debugger para o Computador 8086 (e para o ASM, em
`sw/dos/asm`). A primeira peça é `passo.S`: o mecanismo que um debugger usa,
testado na CPU de HDL.

```sh
python3 tools/roda.py sw/dbg/passo.S --ciclos 3000000          # o 8086 de HDL
qemu-system-i386 -M isapc -bios sw/dbg/passo.bin -nographic    # referência (386+)
```

## Como o passo a passo funciona

Com o bit TF (8) do FLAGS ligado, a CPU executa uma instrução e gera a
`INT 1`. O `passo.S` faz o que o comando `T` de um debugger faz: entra no bloco
com um `IRET` cujo FLAGS tem TF = 1; a rotina da INT 1 anota o IP salvo na
pilha (o da próxima instrução) e volta com `IRET`, e o TF salvo continua
ligado; no fim do bloco, ela desliga o TF no FLAGS salvo e o programa segue
normalmente. A interrupção zera TF e IF, então a própria rotina da INT 1 não é
executada passo a passo.

## Resultado

| Bloco | 8086 de HDL | QEMU (386+) |
|---|---|---|
| A: instruções em sequência | ok: `a1 a2 a3 a4 a5 fimA` | ok |
| B: `JMP`, `Jcc`, `CALL`, `RET`, `LOOP` | ok: 13 passos, cada um no destino | ok |
| FLAGS salvo com TF = 1; TF = IF = 0 dentro da INT 1 | ok | ok |
| C: `INT 81h` no meio | `c1 fimC` | `c1 fimC` |
| D: `MOV ES`, `MOV SS`, `POP ES` | `d1 d3 d5 d6 fimD` | `d1 d2 d3 d5 d6 d7 fimD` |
| E: `REP MOVSB` com CX = 3 | `e1 e2 e3 e4 fimE` | `e1 e2 e3 e3 e3 e3 e4 fimE` |

**C, `INT n`:** igual nos dois. A `INT 81h` zera o TF, então a rotina dela roda
inteira sem passos; o `IRET` dela devolve TF = 1, mas o passo só acontece
depois da instrução seguinte (`c2`), porque o TF é visto no começo de cada
instrução. Um debugger que executa `T` em cima de um `INT` vê o programa pular
uma instrução: o comando `P` (pôr um breakpoint logo depois do `INT`) resolve.

**D, segmentos:** aqui os dois diferem, como esperado. O 8086 adia as
interrupções (inclusive o passo) por uma instrução depois de carregar
**qualquer** registrador de segmento; do 386 em diante, só depois do SS. O 8086
de HDL faz como o 8086 (o loader não verifica interrupções logo depois de
carregar um segmento ou de um STI). Para o debugger: um `T` em cima de
`MOV ES, AX` executa também a instrução seguinte.

**E, `REP MOVSB`:** no microcódigo, as repetições de uma instrução de string
param para atender uma interrupção pendente (`INTPEND` = NMI ou INTR com IF,
`hdl/EU.hdl`), mas o TF não entra nessa condição; então o passo vem só no fim
do `REP` inteiro. O QEMU para a cada repetição. Não tenho certeza de qual dos
dois é o comportamento do 8086 real: daria para tirar a dúvida com um chip de
verdade ou com um emulador exato no nível do microcódigo (o MartyPC, por
exemplo). Para o debugger, nos dois casos o `T` termina depois do `REP`.

## O mapa (`.MAP`)

`mapa.c` gera o arquivo que diz ao debugger onde está cada rótulo e cada linha
do fonte. Ele fica aqui, separado do assembler: o núcleo do ASM
(`sw/dos/asm/asm.c`) só tem dois ganchos opcionais, chamados na última
passada (`asm_ao_simbolo` quando define um símbolo e `asm_ao_linha` quando uma
linha gera bytes), e o `mapa.c` se liga a eles. O `ASM.COM` grava o mapa com
`/m`:

```
A>asm hello.asm /m
HELLO.COM: 132 bytes
HELLO.MAP: mapa para o debugger
```

```
; mapa gerado pelo ASM a partir de HELLO.ASM
; E valor constante | S endereco rotulo | L endereco linha-do-fonte
E 0080 psp_tam
S 0100 inicio
L 0100 17
L 0103 18
...
S 012A msg_ola
L 012A 37
```

Uma informação por linha, na ordem do fonte: `E` (constante do `equ`, com o
valor), `S` (rótulo, com o endereço no segmento do `.COM`; os locais com o
nome completo, `inicio.volta`) e `L` (a linha do fonte que começa naquele
endereço; só as que geram bytes). Hexa de 4 dígitos, linha em decimal, nomes
em minúsculas.

```sh
python3 tools/testa_mapa.py          # contra o NASM (mapa e listagem), no Linux
python3 tools/testa_mapa.py --dos    # + "asm ... /m" dentro do DOS, no QEMU
```

O teste confere os símbolos contra o mapa do NASM (`[map symbols]`, posto numa
cópia do fonte) e os endereços das linhas contra a listagem do NASM (`-l`),
nos fontes de `sw/dos/asm/testes/`, no `hello.asm` e num programa sorteado de
3000 instruções. Com `--dos`, também confere que o `.MAP` feito dentro do DOS
é igual ao do Linux.

## O desmontador

`dis.c` lê uma instrução (prefixos, opcode, ModR/M, deslocamento, imediato) e
devolve o texto e o tamanho. Não depende do assembler nem de plataforma: os
bytes vêm de uma função `le(endereço)`, que no debugger vai ler a memória do
programa. Também diz se a instrução é das que o comando `P` deve "passar por
cima" (`CALL`, `INT`, `LOOP`, `REP`).

```c
char txt[DIS_MAXTXT];
int tipo, n = dis_instr(0x100, le, txt, &tipo);   /* txt = "mov dx,0x12a", n = 3 */
```

O texto é o do `ndisasm` (`mov cl,[0x80]`, `add ax,byte +0x5`,
`jmp short 0x105`, `mov al,[es:di]`), que o NASM e o ASM montam de novo. Onde
o 8086 é diferente do 386, mostra o que o 8086 faz: `0Fh` = `pop cs`,
`60h`–`6Fh` = cópias dos `Jcc`, `82h` = `80h`, `C0h`/`C1h`/`C8h`/`C9h` =
cópias dos `RET`/`RETF`, `F1h` = `lock`, `D8h`–`DFh` = `esc` (coprocessador),
`D0h`–`D3h` /6 = `setmo`, `F6h`/`F7h` /1 = `test`.

`DIS.COM` (`disdos.c`) é o desmontador sozinho, no DOS (programas de até
32000 bytes); `dishost.c` é o mesmo no Linux:

```
A>dis hello.com
0100  BA2A01  mov dx,0x12a
0103  B409  mov ah,0x9
0105  CD21  int 0x21
...
```

```sh
python3 tools/com.py sw/dbg/dis.c sw/dbg/disdos.c --saida build/dbg/DIS.COM --disco misc/dos.img
python3 tools/testa_dis.py           # contra o ndisasm e ida e volta, no Linux
python3 tools/testa_dis.py --dos     # + o DIS.COM dentro do DOS, no QEMU
```

O teste:

1. **Bytes sorteados contra o `ndisasm`**: as fronteiras de instrução do
   `dis.c` vão para o `ndisasm` como pontos de sincronia (`-s`), e cada
   instrução é comparada (tamanho e texto). Ficam de fora só as que o 8086 e o
   386 interpretam diferente (umas 16% dos bytes sorteados).
2. **Ida e volta**: um programa sorteado de 3000 instruções, montado pelo NASM,
   é desmontado, e o texto é montado de novo pelo NASM e pelo ASM: os bytes têm
   que ser os mesmos.
3. **`--dos`**: o `DIS.COM` desmonta o `HELLO.COM` e um programa sorteado
   dentro do DOS, e a listagem tem que ser igual à do Linux.

## O depurador (`DBG.COM`)

```
A>dbg conta.com
DBG: depurador 8086 para o DOS 2.0 (? = ajuda)
conta.com: 41 bytes, 5 simbolos, fonte CONTA.ASM (26 linhas)
AX=0000 BX=0000 CX=0000 DX=0000 SP=FFFE BP=0000 SI=0000 DI=0000
DS=1601 ES=1601 SS=1601 CS=1601 IP=0100  NV UP EI PL NZ NA PO NC
inicio:
     7|         mov cx, 3
1601:0100 B90300       mov cx,0x3
-b soma
breakpoint 0 em 1601:011B
-g
breakpoint 0
AX=0000 BX=0000 CX=0003 DX=0000 SP=FFFC BP=0000 SI=0000 DI=0000
DS=1601 ES=1601 SS=1601 CS=1601 IP=011B  NV UP EI PL ZR NA PE NC
soma:
    21|         add ax, cx
1601:011B 01C8         add ax,cx
```

`dbg programa.com [argumentos]` carrega o programa, o `programa.MAP` (de
`asm programa.asm /m`) e o fonte que o mapa cita. A cada parada mostra os
registradores, o rótulo, a linha do fonte e a instrução, com o nome do rótulo
quando ela cita um endereço (`call 0x11b  ; soma`). Sem o `.MAP`, funciona sem
rótulos e sem fonte. Números em hexa, como no DEBUG.

| Comando | O quê |
|---|---|
| `t [n]` | n passos (INT 1). Em `INT n`, passa por cima (entrar no DOS não ajuda) |
| `p` | um passo, passando por cima de `CALL`, `INT`, `LOOP` e `REP` (breakpoint temporário depois da instrução) |
| `g [end]` | roda até um breakpoint, até `end` ou até o fim do programa |
| `b [end]`, `bc [n]` | põe um breakpoint (até 8) ou lista; tira um ou todos |
| `u [end] [n]` | desmonta n instruções (8), com rótulos e linhas do fonte |
| `d [end] [n]` | mostra n bytes de memória (40h), em hexa e ASCII |
| `r [reg valor]` | mostra ou muda um registrador (`ax`... `di`, `sp`, `bp`, segmentos, `ip`, `fl`) |
| `l [args]` | carrega o programa de novo (com outros argumentos, se der) |
| `q`, `?` | sai; ajuda |

`end` pode ser hexa (`11b`), rótulo (`soma`, `inicio.laco`), registrador
(`si`), linha do fonte (`#12`), soma (`msg+3`) e `seg:off`. O segmento padrão
é o DS no `d` e o CS nos outros.

### Como funciona

| Arquivo | O quê |
|---|---|
| `dbg.c` | carregar, ler o `.MAP` e o fonte, os comandos e a tela |
| `dbgasm.S` | a troca de contexto (`vai`), as rotinas da INT 1/INT 3 e os ganchos da INT 20h/21h/23h/27h |
| `dis.c` | o desmontador |

- **Memória.** O DBG encolhe para 64 KB (INT 21h/4Ah) e pede dois blocos de
  64 KB (48h): um para o programa, outro para o fonte (até 32 KB), o início de
  cada linha e a tabela endereço → linha do `.MAP`. O programa ganha um PSP
  (INT 21h/26h, uma cópia do PSP do DBG) com os argumentos em 80h, e roda com
  CS = DS = ES = SS = o segmento dele, IP = 100h, SP = FFFEh, como o DOS faria.
- **Rodar e parar.** `vai()` guarda a pilha do DBG, carrega os registradores
  do programa e entra nele com `IRET`. Para um passo, o FLAGS vai com TF = 1;
  para um breakpoint, o byte do endereço vira `CC` (INT 3) enquanto o programa
  roda. Quando a INT 1 ou a INT 3 acontece, a rotina dela guarda os
  registradores do programa (o IP, o CS e o FLAGS estão na pilha dele) e volta
  para a pilha do DBG, como se `vai()` retornasse. Depois de uma INT 3, o IP
  recua 1 byte e o byte original volta.
- **O fim do programa.** Para o DOS, quem roda é sempre o DBG: os ganchos da
  INT 20h, 27h e 21h (funções 00h, 31h e 4Ch) desviam o término do programa de
  volta para o DBG, em vez de encerrar o processo. Assim o DBG não precisa das
  funções não documentadas do DOS 2.0 para trocar de processo (50h/51h). O
  Ctrl+C (INT 23h) com o programa rodando também volta para o DBG; no prompt
  do DBG, é ignorado. O DTA vai para o PSP do programa enquanto ele roda.
- **Detalhes do 8086.** `t` em cima de `PUSHF` tira o TF que ficaria na pilha
  (senão um `POPF` depois religaria o passo a passo). Um `t` em `MOV ES`/`POP
  ES` executa também a instrução seguinte, porque o 8086 adia o passo depois de
  carregar um segmento (ver o `passo.S` acima). Os ganchos e o endereço de
  término do PSP do DBG são desfeitos no `q`, e também se o DOS encerrar o DBG
  por fora (um "Abort" num erro crítico).

```sh
python3 tools/com.py sw/dbg/dbg.c sw/dbg/dbgasm.S sw/dbg/dis.c --saida build/dbg/DBG.COM \
    --disco misc/dos.img
python3 tools/testa_dbg.py           # uma sessão de 27 comandos no DOS do QEMU
python3 tools/testa_dbg.py --sim     # + uma sessão curta no 8086 de HDL (~10 min)
```

O teste monta o `sw/dbg/testes/conta.asm` (um laço, um `CALL`, um `INT 21h` e
dados), digita a sessão e confere a resposta de cada comando. No fim, sai do
DBG e roda o `CONTA` direto, para conferir que o DOS ficou bem.

## Próximos passos

1. ~~O ASM gerar um `.MAP`~~ (feito: `mapa.c`).
2. ~~Um desmontador, testado contra o `ndisasm`~~ (feito: `dis.c`).
3. ~~O `DBG.COM`~~ (feito).
4. Ideias: mostrar o valor das constantes (`E` do mapa) nos operandos;
   `e end valores` para escrever na memória; breakpoint condicional
   (`b soma cx=1`); ler o fonte maior que 32 KB.
