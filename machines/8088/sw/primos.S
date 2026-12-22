# =============================================================================
#  Primos: lista pela serial (COM1, 3F8h) os números primos até LIMITE,
#  testando divisores de 2 até a raiz quadrada (DIV), e no fim mostra
#  quantos encontrou. Depois para com HLT.
#
#  Montar e rodar:  python3 tools/roda.py sw/primos.S --ciclos 400000
#  Exercita: MUL, DIV, CMP/Jcc, LOOP, CALL/RET, PUSH/POP, LODSB com prefixo CS.
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .equ COM1,   0x3F8
        .equ LSR,    COM1 + 5
        .equ LIMITE, 100

        .text
inicio:
        cli
        xor  ax, ax
        mov  ds, ax
        mov  ss, ax
        mov  sp, 0x7C00
        cld

        mov  si, offset msg_titulo
        call puts

        xor  bp, bp                    # BP = quantos primos
        mov  bx, 2                     # BX = candidato
candidato:
        mov  cx, 2                     # CX = divisor
divisor:
        mov  ax, cx
        mul  cx                        # DX:AX = CX * CX
        cmp  ax, bx
        ja   eh_primo                  # CX² > BX: nenhum divisor achado
        mov  ax, bx
        xor  dx, dx
        div  cx                        # DX = BX mod CX
        or   dx, dx
        jz   proximo                   # divisível: não é primo
        inc  cx
        jmp  divisor
eh_primo:
        mov  ax, bx
        call putdec
        mov  al, ' '
        call putc
        inc  bp
proximo:
        inc  bx
        cmp  bx, LIMITE
        jbe  candidato

        mov  si, offset msg_total
        call puts
        mov  ax, bp
        call putdec
        mov  si, offset msg_fim
        call puts
parado:
        hlt
        jmp  parado

# ---- rotinas da serial -------------------------------------------------------
# putc: envia AL
putc:
        push dx
        push ax
        mov  dx, LSR
1:      in   al, dx
        test al, 0x20                  # THRE: transmissor livre?
        jz   1b
        pop  ax
        mov  dx, COM1
        out  dx, al
        pop  dx
        ret

# puts: envia a string CS:SI terminada em 0
puts:
        push ax
1:      cs lodsb
        or   al, al
        jz   2f
        call putc
        jmp  1b
2:      pop  ax
        ret

# putdec: envia AX em decimal, sem zeros à esquerda
putdec:
        push ax
        push cx
        push dx
        push bx
        mov  bx, 10
        xor  cx, cx                    # CX = quantos dígitos na pilha
1:      xor  dx, dx
        div  bx                        # AX = AX / 10, DX = resto
        push dx
        inc  cx
        or   ax, ax
        jnz  1b
2:      pop  ax
        add  al, '0'
        call putc
        loop 2b
        pop  bx
        pop  dx
        pop  cx
        pop  ax
        ret

msg_titulo: .asciz "Primos ate 100:\r\n"
msg_total:  .asciz "\r\nTotal: "
msg_fim:    .asciz " primos.\r\n"
