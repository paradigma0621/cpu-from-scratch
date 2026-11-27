; Diretivas e expressões.
        cpu 8086
        bits 16
        org 100h

TAM     equ 16
DOBRO   equ TAM * 2
MASCARA equ (1 << 4) | 3
NEGATIVO equ -5

        mov ax, TAM + DOBRO - 1
        mov bx, MASCARA & 0Fh
        mov cx, (TAM + 2) * 3 / 2
        mov dx, 100 % 7
        mov si, ~0
        mov di, 0FF00h >> 4
        mov al, 'A' + 1
        mov ax, 'AB'
        mov bl, NEGATIVO
        mov ax, 1010b
        mov ax, 0b1100
        mov ax, 17q
        mov ax, 0x1F
        mov ax, 0ABCDh
        mov ax, $
        mov ax, $ - $$
        mov ax, fim - inicio

inicio: db 1, 2, 3, -1, 255, 'x', "dois", 0
        db 'aspas "dentro"', "e 'outras'"
        dw 1, -1, 0FFFFh, inicio, 'ab', 'abc'
        times 5 db 0AAh
        times 3 dw 1234h
        times 2 mov ax, bx
        resb 4
        resw 2
        align 16
        db 1
        align 4
fim:    db $ - inicio
        times 512 - ($ - $$) db 0
