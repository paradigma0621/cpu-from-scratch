# Setor de boot que grava no disco, para testar a cópia para a flash.
        .code16
        .arch i8086
        .intel_syntax noprefix
        xor  ax, ax
        mov  ds, ax
        cld
        mov  al, 0x11                  # bloco 12: um setor
        call grava1
        mov  ax, 0xF000                # blocos 22 e 23: 9 setores, com o texto da BIOS
        mov  es, ax
        xor  bx, bx
        mov  ax, 0x0309
        mov  cx, 0x0A01
        xor  dx, dx
        int  0x13
        xor  ax, ax                    # bloco 45: grava o que já estava lá
        mov  es, ax
        mov  bx, 0x8000
        mov  ax, 0x0201
        mov  cx, 0x1401
        xor  dx, dx
        int  0x13
        mov  ax, 0x0301
        int  0x13
        mov  si, 0x7C00 + offset gravou
        call puts
        mov  cl, 6                     # muda o bloco 12 enquanto ele é salvo
1:      push cx
        mov  al, cl
        call grava1
        mov  cx, 1500                  # com o grava1, ~3 ms
2:      loop 2b
        pop  cx
        dec  cl
        jnz  1b
        mov  si, 0x7C00 + offset fim
        call puts
3:      jmp  3b
grava1: xor  cx, cx                    # enche o buffer com AL e grava o LBA 99
        mov  es, cx
        mov  di, 0x8000
        mov  bx, di
        mov  cx, 512
        rep  stosb
        mov  ax, 0x0301
        mov  cx, 0x0501
        mov  dx, 0x0100
        int  0x13
        ret
puts:   lodsb
        or   al, al
        jz   4f
        mov  ah, 0x0E
        int  0x10
        jmp  puts
4:      ret
gravou: .asciz "GRAVOU\r\n"
fim:    .asciz "FIM DAS GRAVACOES\r\n"
        .org 510
        .word 0xAA55
