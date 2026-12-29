# Microcódigo

O microcódigo fica em `microcodigo/8086.uasm` e é montado por `tools/uasm.py`.
São **496 microinstruções** (o 8086 original tem 512 palavras de 21 bits). Este
microcódigo foi escrito do zero, mas segue a mesma organização do 8086 real: um
barramento interno com fonte → destino, ALU com tmpA/tmpB/tmpC, loader, Group
Decode ROM, Translation ROM e sub-rotinas de um nível.

```sh
python3 tools/uasm.py      # gera hdl/UcodeROM.hdl, DispatchROM, TranslationROM,
                           # GroupDecodeROM, microcodigo/8086.lst e ucode.json
```

As quatro ROMs são geradas como **redes de multiplexadores** (um diagrama de
decisão binária com nós compartilhados). Cada `Mux` escolhe entre duas metades
da tabela conforme um bit do endereço; as folhas são `true`/`false`. É uma ROM
de verdade (endereço → palavra fixa), só que construída com as portas do curso.

## A microinstrução (48 bits = u0, u1, u2)

| Palavra | Bits | Campo | Significado |
|---|---|---|---|
| u0 | 4..0 | SRC | fonte do barramento interno |
| u0 | 9..5 | DST | destino |
| u0 | 11..10 | WID | largura: 0 = bit W da instrução, 1 = palavra, 2 = byte |
| u0 | 12 | F | grava as flags afetadas pela operação da ALU |
| u0 | 15..13 | SEQ | sequenciamento (abaixo) |
| u1 | 4..0 | ALU | operação da ALU |
| u1 | 9..5 | COND | condição testada por SEQ |
| u1 | 12..10 | BUS | ciclo de barramento pedido à BIU |
| u1 | 15..13 | SEG | segmento do ciclo |
| u2 | 9..0 | ALVO / CONST | endereço de desvio, ou constante (fonte CONST) |
| u2 | 11..10 | IND | IND += largura / −= largura / conforme DF |
| u2 | 15..12 | MISC | operação diversa |

Numa microinstrução acontecem, **no mesmo clock**: a transferência
SRC → DST, a operação da ALU (o resultado é a fonte `SIGMA`), a gravação das
flags e o sequenciamento. Ela **espera** (não avança) enquanto o ciclo de
barramento pedido não termina, ou enquanto lê a fila vazia. Por isso
`rd DD, OPR -> AX` lê a memória e já copia o dado lido para AX.

### Fontes e destinos

| Código | Fonte | Destino |
|---|---|---|
| 0 | ZERO | (nenhum) |
| 1 / 2 / 3 | M, N, R | M, N, R |
| 4–11 | AX CX DX BX SP BP SI DI | idem |
| 12 / 13 | SM, SN | SM, SN |
| 14–17 | ES CS SS DS | ES CS SS DS |
| 18 | IP (PC − bytes na fila) | IP (desvio: esvazia a fila) |
| 19 / 20 | IND, OPR | IND, OPR |
| 21 / 22 | Q, SQ (byte da fila / com sinal) | TMPA, TMPB |
| 23 / 24 / 25 | TMPA, TMPB, TMPC | TMPC, TMPAL, TMPAH |
| 26 / 27 | FLAGS, SIGMA | TMPBL, TMPBH |
| 28 / 29 | ONES (FFFFh), CONST | FLAGS, FLAGSL (só SF ZF AF PF CF) |
| 30 | | CNT (contador de laço) |

- **M**: registrador do campo `reg` do ModR/M. **N**: registrador dos bits 2..0
  do opcode (INC r, PUSH r, MOV r,imm...). **R**: o operando `r/m`, que é
  registrador se mod=11, senão é o OPR (o dado lido/gravado na memória).
- **SM/SN**: segmento do campo `reg` (MOV sreg) ou dos bits 4..3 do opcode
  (PUSH/POP sreg).
- Em modo byte, os registradores seguem a numeração do 8086 (AL CL DL BL AH CH
  DH BH). Por isso o montador aceita `AL`, `AH`... como apelidos.
- `TMPAL/TMPAH/TMPBL/TMPBH` gravam um byte (o byte baixo do barramento). Servem
  para montar imediatos de 16 bits a partir da fila.

### ALU

| Código | Operação | | Código | Operação |
|---|---|---|---|---|
| 0–7 | ADD OR ADC SBB AND SUB XOR CMP | | 19 | SEXT (preenche com o sinal) |
| 8 | **XI**: a operação vem de X (0–7) | | 20 / 21 | MULS / DIVS (um passo) |
| 9–13 | INC DEC NEG NOT PASS | | 22 | NEF (CF = OF = a ≠ b) |
| 14 | **XS**: deslocamento vem de X (24–31) | | 24–31 | ROL ROR RCL RCR SHL SHR SETMO SAR |
| 15–18 | DAA DAS AAA AAS | | | |

X é o campo `reg` do ModR/M nos grupos 80–83 e D0–D3, e os bits 5..3 do opcode
nos demais. Assim, **uma única rotina** executa ADD, OR, ADC... (as oito
operações) em todos os formatos: é o mesmo truque do 8086 real.

### Sequenciamento (SEQ) e condições (COND)

| SEQ | | COND | |
|---|---|---|---|
| 0 | próxima | 0 TRUE, 1 MOD3, 2 MOD1, 3 MOD2 | modo do ModR/M |
| 1 / 2 | desvia se / se não COND | 4 JCC | condição do Jcc (bits 3..0 do opcode) |
| 3 | chama (SR ← uPC+1) | 5–8 CF ZF OF AF | flags |
| 4 | retorna (uPC ← SR) | 9 CXZ, 10 CNTZ | CX = 0, contador = 0 |
| 5 / 6 | `rni` se / se não COND | 11 W, 12 REP, 13 REPSTOP | largura, prefixo REP, fim do REPE/REPNE |
| | | 14 OPB0, 15 OPB1, 16 XCMP | bits do opcode, X = CMP |
| | | 17 INTPEND | interrupção pendente (REP) |
| | | 18–20 ANEG BNEG CNEG | sinal de tmpA/B/C |
| | | 21 / 22 SGN1, SGN2 | sinais guardados (IMUL/IDIV) |

`rni` (run next instruction) encerra a instrução: o loader assume, verifica
interrupções e busca o próximo opcode.

### Barramento, segmento, IND e MISC

- **BUS**: `rd`, `wr` (memória em SEG:IND, dado em OPR), `in`, `out` (porta
  IND), `inta`, `rdrm` / `wrrm` (só fazem o ciclo se o operando r/m está na
  memória).
- **SEG**: `DD` = o padrão (prefixo de segmento; senão SS se o EA usa BP;
  senão DS), `ES`, `CS`, `SS`, `DS`, `ZERO` (tabela de vetores).
- **IND**: `ind+`, `ind-`, `indd` (DF=0 soma, DF=1 subtrai). A largura é 1 ou 2.
- **MISC**: `clc stc cmc cld std cli sti`, `clit` (IF=TF=0), `hlt`, `cntw`
  (contador = 8 ou 16), `cntdec`, `clrsgn tgl1 tgl2 tgl12` (sinais do IMUL/IDIV).

## Exemplo: ADD/OR/.../CMP r/m, reg

```
.dispatch 00-03 08-0B 10-13 18-1B 20-23 28-2B 30-33 38-3B  alu_rm
alu_rm:     rdrm, jmp alu_reg_rm if OPB1          ; bit d=1: destino é o reg
            R -> TMPA
            M -> TMPB, jmp alu_rm_cmp if XCMP
            alu XI, F, SIGMA -> R
            wrrm, rni
alu_rm_cmp: alu XI, F, rni
```

Antes desta rotina, o loader já buscou o opcode e o ModR/M. Se o operando está
na memória, ele também passou pela rotina de EA (escolhida pela Translation
ROM), que deixou o endereço em IND e consumiu o deslocamento da fila. Então:
`rdrm` lê a memória (ou não faz nada, se mod=11); a ALU faz a operação X; o
resultado volta para R; `wrrm` grava na memória.

## Pontos do 8086 real reproduzidos

Conferidos com a suíte SingleStepTests (estado capturado de um 80C86A):

- palavra em endereço ímpar = dois ciclos de byte; a fila tem 6 bytes;
- a interrupção lê o vetor antes de empilhar FLAGS, CS e IP;
- deslocamento por CL com CL = 0 ainda grava o operando na memória;
- `PUSH SP` empilha o valor já decrementado;
- erro de divisão empilha o endereço da instrução **seguinte**; o IDIV recusa o
  quociente −2^(n−1);
- um prefixo REP antes do IDIV inverte o sinal do quociente;
- DAA/DAS: com AF=1 o limite do dígito alto é 9Fh (o manual diz 99h), e o DAS
  não põe em CF o "empresta-um" do dígito baixo;
- AAA/AAS somam/subtraem 1 só em AH (não em AX), SALC (D6), SETMO (D0–D3 /6),
  os apelidos 60–6F, C0/C1, C8/C9, 82, F1 e POP CS (0F).
