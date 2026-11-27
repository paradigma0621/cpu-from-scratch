# =============================================================================
#  Início dos programas em C (gcc-ia16, modelo "small").
#
#  O código fica na ROM (CS = F000h). Dados e pilha ficam na RAM, no segmento
#  DSEG (DS = ES = SS): .rodata/.data são copiados da ROM para DS:0000, a .bss
#  é zerada e a pilha começa no topo do segmento. Depois chama main(); se main
#  voltar, a CPU para em HLT.
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .equ DSEG, 0x1000              # dados em 10000h-1FFFFh

        .section .text.crt0, "ax"
        .global _start
_start:
        cli
        cld
        mov  ax, DSEG
        mov  es, ax
        mov  ss, ax
        xor  sp, sp                    # o 1o push grava em DSEG:FFFE

        # .rodata + .data: ROM (CS:__data_load) -> RAM (ES:__data_start)
        push cs
        pop  ds
        mov  si, offset __data_load
        mov  di, offset __data_start
        mov  cx, offset __data_end
        sub  cx, di
        shr  cx, 1
        rep  movsw

        mov  ds, ax                    # a partir daqui DS = ES = SS = DSEG

        # .bss = 0
        mov  di, offset __bss_start
        mov  cx, offset __bss_end
        sub  cx, di
        shr  cx, 1
        xor  ax, ax
        rep  stosw

        call main
1:      hlt
        jmp  1b
