# =============================================================================
#  Passo a passo (flag TF, INT 1): o mecanismo que um debugger usa.
#
#  Programa de ROM (sem DOS). Para cada bloco de teste, faz o que o comando T
#  de um debugger faz: entra no bloco com um IRET que liga o TF; a CPU executa
#  uma instrução e gera a INT 1; a rotina da INT 1 anota o IP e volta com IRET
#  (o TF continua ligado no FLAGS salvo), até o IP chegar ao fim do bloco,
#  quando ela desliga o TF no FLAGS salvo.
#
#  Confere (ok/FALHOU):
#    A  instruções em sequência: um passo depois de cada uma
#    B  JMP, Jcc tomado e não tomado, CALL, RET, LOOP: o passo cai no destino
#       e, dentro da INT 1, TF = 0 e IF = 0, com TF = 1 no FLAGS salvo
#  Só mostra (o 8086 e o 386+ do QEMU podem diferir):
#    C  INT n no meio dos passos
#    D  MOV/POP de registrador de segmento (o 8086 adia as interrupções depois
#       de carregar qualquer segmento; do 386 em diante, só o SS)
#    E  REP MOVSB
#
#    python3 tools/roda.py sw/dbg/passo.S --ciclos 2000000
#    qemu-system-i386 -M isapc -bios sw/dbg/passo.bin -nographic
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .equ COM1,    0x3F8
        .equ LSR,     COM1 + 5
        .equ TF,      0x0100

        # variáveis na RAM (DS = 0)
        .equ N,       0x500            # passos anotados
        .equ FIM,     0x502            # IP em que os passos param
        .equ ERR_DEN, 0x504            # INT 1 que começou com TF ou IF ligados
        .equ ERR_SAL, 0x506            # FLAGS salvo sem TF (nos blocos A e B)
        .equ CONT81,  0x508            # vezes que a INT 81h rodou
        .equ FALHAS,  0x50A
        .equ TAB,     0x510            # os IPs anotados
        .equ MAXP,    48

        .text
inicio:
        cli
        cld
        xor  ax, ax
        mov  ss, ax
        mov  sp, 0x7C00
        mov  ds, ax
        mov  es, ax
        mov  word ptr [1*4], offset int1
        mov  word ptr [1*4+2], 0xF000
        mov  word ptr [0x81*4], offset int81
        mov  word ptr [0x81*4+2], 0xF000
        mov  word ptr [ERR_DEN], 0
        mov  word ptr [ERR_SAL], 0
        mov  word ptr [CONT81], 0
        mov  word ptr [FALHAS], 0

        mov  si, offset msg_titulo
        call puts

        mov  si, offset msg_a
        call puts
        mov  si, offset blocoA
        mov  di, offset fimA
        call passo
        mov  si, offset espA
        call confere

        mov  si, offset msg_b
        call puts
        mov  si, offset blocoB
        mov  di, offset fimB
        call passo
        mov  si, offset espB
        call confere

        mov  si, offset msg_salvo      # FLAGS salvo com TF = 1 (A e B)
        call puts
        cmp  word ptr [ERR_SAL], 0
        jne  1f
        mov  si, offset msg_okn
        call puts
        jmp  2f
1:      inc  word ptr [FALHAS]
        mov  si, offset msg_falhou
        call puts
2:
        mov  si, offset msg_c
        call puts
        mov  si, offset blocoC
        mov  di, offset fimC
        call passo
        call mostra
        mov  si, offset msg_c81
        call puts
        mov  ax, [CONT81]
        call putdec
        mov  si, offset msg_vezes
        call puts

        mov  si, offset msg_d
        call puts
        mov  si, offset blocoD
        mov  di, offset fimD
        call passo
        call mostra
        mov  si, offset esp8086D
        call igual
        jne  3f
        mov  si, offset msg_d8086
        jmp  5f
3:      mov  si, offset esp386D
        call igual
        jne  4f
        mov  si, offset msg_d386
        jmp  5f
4:      mov  si, offset msg_doutro
5:      call puts

        mov  si, offset msg_e
        call puts
        mov  si, offset blocoE
        mov  di, offset fimE
        call passo
        call mostra
        mov  si, offset msg_crlf
        call puts

        mov  si, offset msg_dentro     # TF = 0 e IF = 0 dentro da INT 1 (todos)
        call puts
        cmp  word ptr [ERR_DEN], 0
        jne  6f
        mov  si, offset msg_okn
        call puts
        jmp  7f
6:      inc  word ptr [FALHAS]
        mov  si, offset msg_falhou
        call puts
7:
        mov  si, offset msg_res
        call puts
        mov  ax, [FALHAS]
        or   ax, ax
        jnz  8f
        mov  si, offset msg_certo
        call puts
        jmp  parado
8:      call putdec
        mov  si, offset msg_nfalhas
        call puts
parado:
        hlt
        jmp  parado

# ---- o "debugger" -----------------------------------------------------------
# passo: executa o bloco CS:SI passo a passo, até o IP chegar a DI.
# O bloco termina num RET, que volta para quem chamou passo.
passo:
        mov  word ptr [N], 0
        mov  [FIM], di
        pushf
        pop  ax
        or   ax, TF
        push ax                        # FLAGS com TF = 1
        push cs
        push si
        iret                           # entra no bloco

# INT 1: anota o IP do próximo passo; no fim do bloco, desliga o TF salvo
int1:
        push bp
        mov  bp, sp                    # [bp+2] = IP, [bp+4] = CS, [bp+6] = FLAGS
        push ax
        push bx
        push ds
        pushf
        pop  ax
        xor  bx, bx
        mov  ds, bx
        test ax, 0x0300                # aqui dentro TF e IF têm que ser 0
        jz   1f
        inc  word ptr [ERR_DEN]
1:      test word ptr [bp+6], TF       # e o FLAGS salvo tem que ter TF
        jnz  2f
        inc  word ptr [ERR_SAL]
2:      mov  bx, [N]
        cmp  bx, MAXP
        jae  3f
        shl  bx, 1
        mov  ax, [bp+2]
        mov  [TAB+bx], ax
        inc  word ptr [N]
3:      mov  ax, [bp+2]
        cmp  ax, [FIM]
        je   4f
        cmp  word ptr [N], MAXP
        jb   5f
4:      and  word ptr [bp+6], ~TF      # o IRET volta sem TF: acabou
5:      pop  ds
        pop  bx
        pop  ax
        pop  bp
        iret

int81:
        inc  word ptr [CONT81]
i81b:   iret

# ---- os blocos ---------------------------------------------------------------
blocoA:
        mov  ax, 1
a1:     add  ax, ax
a2:     nop
a3:     xchg ax, bx
a4:     mov  [0x5F0], bx
a5:     inc  word ptr [0x5F0]
fimA:   ret

blocoB:
        xor  ax, ax
b1:     mov  cx, 2
b2:     call subB
b3:     loop b2                        # 1a vez volta, 2a vez segue
b4:     jmp  b6
b5:     nop                            # nunca executa
b6:     cmp  ax, 2
b7:     jne  b5                        # não tomado
fimB:   ret
subB:   inc  ax
s1:     ret

blocoC:
        nop
c1:     int  0x81
c2:     nop
fimC:   ret

blocoD:
        xor  ax, ax
d1:     mov  es, ax
d2:     nop
d3:     mov  ss, ax
d4:     nop
d5:     push es
d6:     pop  es
d7:     nop
fimD:   ret

blocoE:
        mov  cx, 3
e1:     mov  si, 0x700
e2:     mov  di, 0x600
e3:     rep  movsb
e4:     nop
fimE:   ret

# os passos esperados (FFFFh no fim)
espA:     .word a1, a2, a3, a4, a5, fimA, 0xFFFF
espB:     .word b1, b2, subB, s1, b3, b2, subB, s1, b3, b4, b6, b7, fimB, 0xFFFF
esp8086D: .word d1, d3, d5, d6, fimD, 0xFFFF            # qualquer segmento adia
esp386D:  .word d1, d2, d3, d5, d6, d7, fimD, 0xFFFF    # só o SS adia

# nomes dos rótulos, para mostrar os passos
        .macro NOME rot
        .word \rot
        .asciz "\rot"
        .endm
nomes:
        NOME blocoA
        NOME a1
        NOME a2
        NOME a3
        NOME a4
        NOME a5
        NOME fimA
        NOME blocoB
        NOME b1
        NOME b2
        NOME b3
        NOME b4
        NOME b5
        NOME b6
        NOME b7
        NOME fimB
        NOME subB
        NOME s1
        NOME blocoC
        NOME c1
        NOME c2
        NOME fimC
        NOME int81
        NOME i81b
        NOME blocoD
        NOME d1
        NOME d2
        NOME d3
        NOME d4
        NOME d5
        NOME d6
        NOME d7
        NOME fimD
        NOME blocoE
        NOME e1
        NOME e2
        NOME e3
        NOME e4
        NOME fimE
        .word 0xFFFF

# ---- comparar e mostrar --------------------------------------------------------
# igual: ZF = 1 se os passos anotados são a lista CS:SI
igual:
        push si
        push bx
        push cx
        push ax
        xor  bx, bx
        mov  cx, [N]
1:      mov  ax, cs:[si]
        cmp  ax, 0xFFFF
        je   2f
        jcxz 3f                        # a lista tem mais passos
        cmp  ax, [TAB+bx]
        jne  4f
        add  si, 2
        add  bx, 2
        dec  cx
        jmp  1b
2:      or   cx, cx                    # acabaram juntas?
        jmp  4f
3:      cmp  ax, 0xFFFF                # ZF = 0
4:      pop  ax
        pop  cx
        pop  bx
        pop  si
        ret

# confere: ok, ou FALHOU com o esperado e o obtido
confere:
        call igual
        jne  1f
        push si
        mov  si, offset msg_ok
        call puts
        mov  ax, [N]
        call putdec
        mov  si, offset msg_passos
        call puts
        pop  si
        ret
1:      inc  word ptr [FALHAS]
        push si
        mov  si, offset msg_falhou
        call puts
        mov  si, offset msg_esperado
        call puts
        pop  si
2:      mov  ax, cs:[si]               # a lista esperada
        cmp  ax, 0xFFFF
        je   3f
        call nome
        add  si, 2
        jmp  2b
3:      mov  si, offset msg_obtido
        call puts
        call mostra
        mov  si, offset msg_crlf
        call puts
        ret

# mostra: os passos anotados, pelo nome
mostra:
        push si
        push bx
        push cx
        xor  bx, bx
        mov  cx, [N]
        jcxz 2f
1:      mov  ax, [TAB+bx]
        call nome
        add  bx, 2
        loop 1b
2:      pop  cx
        pop  bx
        pop  si
        ret

# nome: o rótulo do endereço AX (ou o endereço em hexa) e um espaço
nome:
        push si
        push bx
        push dx
        mov  dx, ax
        mov  si, offset nomes
1:      mov  bx, cs:[si]
        cmp  bx, 0xFFFF
        je   4f
        add  si, 2
        cmp  bx, dx
        je   3f
2:      cs lodsb                       # pula o nome
        or   al, al
        jnz  2b
        jmp  1b
3:      call puts
        jmp  5f
4:      mov  ax, dx
        call puthex16
5:      mov  al, ' '
        call putc
        pop  dx
        pop  bx
        pop  si
        ret

# ---- serial --------------------------------------------------------------------
putc:
        push dx
        push ax
        mov  dx, LSR
1:      in   al, dx
        test al, 0x20
        jz   1b
        pop  ax
        mov  dx, COM1
        out  dx, al
        pop  dx
        ret

puts:                                  # CS:SI, termina em 0
        push ax
        push si
1:      cs lodsb
        or   al, al
        jz   2f
        call putc
        jmp  1b
2:      pop  si
        pop  ax
        ret

puthex16:                              # AX em hexa
        push ax
        push cx
        mov  cx, 4
1:      push cx
        mov  cl, 4
        rol  ax, cl
        pop  cx
        push ax
        and  al, 0x0F
        add  al, '0'
        cmp  al, '9'
        jbe  2f
        add  al, 'A' - '0' - 10
2:      call putc
        pop  ax
        loop 1b
        pop  cx
        pop  ax
        ret

putdec:                                # AX em decimal
        push ax
        push bx
        push cx
        push dx
        mov  bx, 10
        xor  cx, cx
1:      xor  dx, dx
        div  bx
        push dx
        inc  cx
        or   ax, ax
        jnz  1b
2:      pop  ax
        add  al, '0'
        call putc
        loop 2b
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        ret

msg_titulo:   .asciz "Passo a passo (TF, INT 1)\r\n"
msg_a:        .asciz "A sequencia ....... "
msg_b:        .asciz "B desvios ......... "
msg_salvo:    .asciz "  FLAGS salvo com TF=1 ... "
msg_c:        .asciz "C INT 81h ......... "
msg_c81:      .asciz "(a INT 81h rodou "
msg_d:        .asciz "D segmentos ....... "
msg_d8086:    .asciz "\r\n  como o 8086: carregar ES ou SS adia o passo seguinte\r\n"
msg_d386:     .asciz "\r\n  como o 386+: so carregar o SS adia o passo seguinte\r\n"
msg_doutro:   .asciz "\r\n  diferente do 8086 e do 386+\r\n"
msg_e:        .asciz "E REP MOVSB ....... "
msg_dentro:   .asciz "TF=0 e IF=0 dentro da INT 1 ... "
msg_ok:       .asciz "ok ("
msg_okn:      .asciz "ok\r\n"
msg_passos:   .asciz " passos)\r\n"
msg_falhou:   .asciz "FALHOU\r\n"
msg_esperado: .asciz "  esperado: "
msg_obtido:   .asciz "\r\n  obtido:   "
msg_crlf:     .asciz "\r\n"
msg_vezes:    .asciz " vez(es))\r\n"
msg_res:      .asciz "resultado: "
msg_certo:    .asciz "tudo certo\r\n"
msg_nfalhas:  .asciz " falha(s)\r\n"
