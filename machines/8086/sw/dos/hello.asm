; =============================================================================
;  HELLO.ASM: o mesmo programa do hello.S, na sintaxe do ASM (a do NASM).
;  Montado pelo ASM.COM dentro do DOS, gera um HELLO.COM igual, byte a byte,
;  ao que o GNU as gera a partir do hello.S (tools/testa_asm.py confere).
;
;    A>asm hello.asm
;    A>hello um dois tres
; =============================================================================
        cpu 8086
        org 100h

PSP_TAM equ 80h                 ; tamanho da linha de comando
PSP_TXT equ 81h                 ; texto da linha de comando
SAIDA   equ 1                   ; handle da saida padrao

inicio:
        mov dx, msg_ola         ; 09h: string ate o '$'
        mov ah, 09h
        int 21h

        mov dx, msg_args
        mov ah, 09h
        int 21h
        mov cl, [PSP_TAM]       ; 40h: CX bytes de DS:DX no handle BX
        xor ch, ch
        mov dx, PSP_TXT
        mov bx, SAIDA
        mov ah, 40h
        int 21h
        mov dx, msg_fim
        mov ah, 09h
        int 21h

        mov ax, 4C00h           ; 4Ch: termina com codigo 0
        int 21h

msg_ola:  db "Ola! Este HELLO.COM foi montado no Linux e roda no 8086 de HDL.", 13, 10, "$"
msg_args: db "Linha de comando: [$"
msg_fim:  db "]", 13, 10, "$"
