# ASM: um assembler 8086 que roda no DOS 2.0

`ASM.COM` monta um fonte na sintaxe do NASM e gera um `.COM`. Roda dentro do
DOS 2.0, no Computador 8086 (e no QEMU), e só usa funções do DOS 2.0.

```
A>asm hello.asm
HELLO.COM: 132 bytes
A>hello
```

`asm fonte.asm [saida.com] [/m]`: sem o segundo nome, a saída tem o nome do
fonte com extensão `.COM`. Com `/m`, grava também o mapa para o debugger
(`.MAP`, gerado por `sw/dbg/mapa.c`; ver `sw/dbg/LEIAME.md`). As mensagens vão para a saída padrão
(`asm x.asm > erros.txt` funciona). O ERRORLEVEL é 0 se montou, 1 se o fonte
tem erros e 2 se não conseguiu ler ou gravar. Com erro, o `.COM` não é gravado.

## Como está feito

| Arquivo | O quê |
|---|---|
| `sw/dos/asm/asm.c` | o núcleo: léxico, expressões, símbolos, passadas e codificação; não depende de plataforma |
| `sw/dos/asm/dos.c` | o `main` do DOS: linha de comando no PSP, arquivos pela INT 21h, saída em blocos de 512 bytes |
| `sw/dos/asm/host.c` | o mesmo núcleo no Linux (`build/asm/asmhost`), para testar |
| `sw/dbg/mapa.c` | o gerador do `.MAP` (fica com o debugger); liga-se a dois ganchos opcionais do núcleo, `asm_ao_simbolo` e `asm_ao_linha` |
| `sw/dos/c/crt0.S` | início dos `.COM` em C: zera o `.bss`, chama `main`, sai com o valor dela |
| `sw/dos/asm/testes/` | fontes de teste (o NASM é a referência) |
| `tools/testa_asm.py` | os testes (abaixo) |

O núcleo é C compilado com o gcc-ia16 (`-march=i8086`, modelo tiny, sem
biblioteca C): o `.COM` tem ~14 KB de código, e código, dados, fonte (até
24 KB) e pilha cabem no segmento de 64 KB. O mesmo `asm.c` compila no Linux
com o gcc, e é assim que ele é comparado com o NASM em milhares de instruções
por segundo.

**Passadas.** O fonte é percorrido várias vezes. Cada passada calcula os
endereços usando, para os rótulos que ainda estão à frente, os valores da
passada anterior; quando nada muda, a última passada gera os bytes. O tamanho
de uma instrução só pode crescer de uma passada para outra (um `JMP` que já
precisou ser near continua near), o que garante que as passadas terminam. É o
mesmo resultado do NASM, que também escolhe o menor salto que alcança.

**Codificação.** As escolhas onde há mais de uma forma válida são as do NASM:
entre registradores, `reg` = origem e `r/m` = destino (`xor ch, ch` = `30 ED`);
imediato que cabe em 8 bits com sinal usa `83h` (`add ax, 5` = `83 C0 05`); a
forma curta do acumulador (`04`/`05`, `A0`–`A3`, `A8`/`A9`) quando ela é a
menor; `90h`+r no `XCHG` com AX; o menor deslocamento (`[bp]` vira
`[bp+0]`, porque mod 00 com r/m 110 é endereço direto). O caminho inverso, a
CPU decodificando o ModR/M, está em `docs/microcodigo.md`.

## A sintaxe

```nasm
        cpu 8086                ; aceito e ignorado (assim o NASM monta o mesmo fonte)
        org 100h                ; o padrão já é 100h (.COM)

TAM     equ 16                  ; constante
inicio:                         ; rótulo
        mov dx, msg             ; o rótulo é o endereço (imediato)
        mov al, [80h]           ; [ ] é memória
        mov ax, [bx+si+TAM-2]   ; base + índice + deslocamento
        mov byte [di], 0        ; byte/word quando o tamanho não sai dos operandos
        mov al, [es:di]         ; prefixo de segmento (ou es:[di])
.volta: dec cx                  ; rótulo local: vira inicio.volta
        jnz .volta
        jmp short fim           ; short/near/far, se quiser forçar
msg:    db "texto", 13, 10, "$"
tabela: dw 1, 2, fim, $ - inicio
        times 4 db 0
fim:    ret
```

- **Números**: `123`, `0x1F`, `1Fh` (começando com dígito), `0b101`, `101b`,
  `17q`; caracteres `'A'` e `'AB'` (= 4241h).
- **Expressões**: `+ - * / % | ^ & << >> ~`, parênteses; `$` = início da
  linha, `$$` = o `org`. Valores de 16 bits.
- **Nomes**: até 19 caracteres, sem diferença entre maiúsculas e minúsculas;
  rótulo com ou sem `:` (sem `:`, só antes de uma instrução ou diretiva).
- **Diretivas**: `org`, `equ`, `db`, `dw`, `times`, `resb`, `resw`, `align`;
  `cpu` e `bits` são ignoradas.
- **Instruções**: todo o 8086. ALU (`add or adc sbb and sub xor cmp`), `mov`
  (inclusive registradores de segmento), `inc dec push pop`,
  `not neg mul imul div idiv`, `rol ror rcl rcr shl sal shr sar` (por 1 ou
  CL), `test xchg lea les lds in out int`, os `jcc`, `loop/loope/loopne/jcxz`,
  `jmp/call` (direto, indireto, `far [mem]`, `seg:off`), `ret/retf [n]`, as
  de string (`movsb`... `scasw`) com `rep/repe/repne`, `lock`, e as sem
  operandos (`cli`, `cbw`, `aam`, `xlatb`, `int3`...).
- O que o 8086 não tem é recusado com uma mensagem: `push 5`, `shl ax, 3`,
  `Jcc` além de ±127 bytes, `pop cs`, `mov cs, ax`.

**Limites**: fonte de até 24 KB, 400 símbolos, 4096 instruções de tamanho
variável, linhas de até 255 caracteres, `.COM` de até 65280 bytes. Não há
`%include`, macros, `section`, `.EXE` nem `.OBJ`.

## Testes

```sh
python3 tools/testa_asm.py           # Linux: contra o NASM (segundos)
python3 tools/testa_asm.py --dos     # + dentro do DOS 2.0, no QEMU (~30 s)
python3 tools/testa_asm.py --sim     # + o hello.asm no 8086 de HDL (minutos)
```

1. No Linux, compila o `asm.c` com o gcc e confere byte a byte, contra o NASM,
   os fontes de `sw/dos/asm/testes/` e um programa de 3000 instruções
   sorteadas (todas as formas aceitas, com saltos para a frente e para trás;
   `--semente` muda o sorteio). O `sw/dos/hello.asm` tem que sair igual ao
   `HELLO.COM` que o GNU as gera do `hello.S`.
2. `--dos` monta o `ASM.COM` com o gcc-ia16, põe numa cópia da imagem
   (`build/asm/teste.img`, sem o BASICA e os demos para caber), dá boot no
   QEMU com a `sw/bios.bin`, digita `asm` para cada fonte, traz os `.COM` de
   volta e compara. É o mesmo C, mas com `int` de 16 bits, então pega o que
   só quebra no 8086.
3. `--sim` faz o mesmo com o `hello.asm` no `tools/roda.py`.

## Usar no seu disco

```sh
python3 tools/com.py sw/dos/asm/asm.c sw/dos/asm/dos.c sw/dbg/mapa.c --saida build/asm/ASM.COM \
    --disco misc/dos.img
mcopy -o -i misc/dos.img sw/dos/hello.asm ::HELLO.ASM
python3 tools/roda.py sw/bios.S --disco misc/dos.img --teclado --intervalo 20000
```

O DOS espera CR LF no fim das linhas; o ASM aceita os dois (`\n` ou `\r\n`),
mas o `TYPE` e o `EDLIN` mostram melhor com CR LF (`unix2dos`).
