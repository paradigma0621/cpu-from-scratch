# =============================================================================
#  Início dos programas em C para o DOS (.COM, gcc-ia16, modelo tiny).
#
#  O DOS já deixa CS = DS = ES = SS = PSP e SP no topo do segmento. Falta só
#  zerar o .bss (que não está no arquivo) e chamar main(); o valor que main
#  devolve vira o código de saída (ERRORLEVEL), pela INT 21h/4Ch.
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .section .text.crt0, "ax"
        .global _start
_start:
        cld
        mov  di, offset __bss_start
        mov  cx, offset __bss_end
        sub  cx, di
        xor  al, al
        rep  stosb
        call main
        mov  ah, 0x4C                  # AL = valor de main
        int  0x21
