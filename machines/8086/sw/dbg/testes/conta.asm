; CONTA.ASM: soma 3 + 2 + 1 numa sub-rotina e mostra o resultado.
; Feito para testar o DBG: um laço, um CALL, um INT 21h e dados.
        cpu 8086
        org 100h

inicio:
        mov cx, 3
        xor ax, ax
.laco:
        call soma               ; AX = AX + CX
        loop .laco
        add al, '0'             ; 6 -> '6'
        mov [digito], al
        mov dx, msg
        mov ah, 09h
        int 21h
        mov ax, 4C00h
        int 21h

soma:
        add ax, cx
        ret

msg:    db "soma = "
digito: db "?", 13, 10, "$"
