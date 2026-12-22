# Setor de boot que testa o vídeo e o teclado: os 256 caracteres, as 256 cores e
# um OUT de 16 bits ao controlador de vídeo; depois escreve cada tecla recebida.
        .code16
        .arch i8086
        .intel_syntax noprefix
        .org 0x7C00 - 0x7C00
        xor  ax, ax
        mov  ds, ax
        mov  ax, 0x0003
        int  0x10
        mov  ax, 0xB800
        mov  es, ax
        cld
        xor  bl, bl
        mov  bh, 2                     # linhas 2 a 9: 32 caracteres, 32 cores
1:      mov  al, 160
        mul  bh
        mov  di, ax
        mov  cx, 32
2:      mov  al, bl
        mov  ah, 0x1F
        mov  es:[di], ax
        mov  al, 'A'
        mov  ah, bl
        mov  es:[di + 80], ax
        inc  bl
        inc  di
        inc  di
        loop 2b
        inc  bh
        or   bl, bl
        jnz  1b
        mov  byte ptr es:[25 * 160 - 1], 0x4E    # byte ímpar sozinho: só a cor
        mov  ah, 2                     # cursor na linha 12
        xor  bh, bh
        mov  dx, 12 << 8
        int  0x10
        mov  dx, 0x3D4                 # cursor cheio, com OUT de palavra
        mov  ax, 0x000A
        out  dx, ax
        mov  ax, 0x070B
        out  dx, ax
        mov  dx, 0x3DA                 # espera de "neve": trava se o bit 0 parar
3:      in   al, dx
        test al, 1
        jnz  3b
4:      in   al, dx
        test al, 1
        jz   4b
        mov  si, 0x7C00 + offset pronto
5:      lodsb
        or   al, al
        jz   6f
        mov  ah, 0x0E
        int  0x10
        jmp  5b
6:      mov  ah, 0x10                  # tecla: escreve código e caractere
        int  0x16
        push ax
        mov  al, ah
        call hex
        pop  ax
        call hex
        mov  al, ' '
        call letra
        jmp  6b
hex:    push ax
        mov  cl, 4
        shr  al, cl
        call 7f
        pop  ax
7:      and  al, 15
        add  al, 0x90
        daa
        adc  al, 0x40
        daa
letra:  mov  ah, 0x0E
        int  0x10
        ret
pronto: .asciz "PRONTO\r\n"
        .org 510
        .word 0xAA55
