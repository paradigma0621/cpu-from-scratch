# =============================================================================
#  Monitor de demonstração do Computador 8086 (ROM em F000:0000).
#  Montado com:  python3 tools/monta.py sw/monitor.S
#
#  - imprime uma mensagem pela serial (COM1, porta 3F8h);
#  - programa o temporizador (8253, IRQ0) e a serial (IRQ4) no 8259;
#  - instala as rotinas de interrupção na tabela de vetores (INT 8 e INT 0Ch);
#  - dorme com HLT; a cada tecla, ecoa em MAIÚSCULAS; no Enter mostra quantos
#    "ticks" do temporizador já passaram.
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .equ COM1,     0x3F8
        .equ LSR,      COM1 + 5
        .equ IER,      COM1 + 1
        .equ PIC_CMD,  0x20
        .equ PIC_MASK, 0x21
        .equ PIT0,     0x40
        .equ TICKS,    0x0500          # variável na RAM (0000:0500)

        .text
inicio:
        cli
        xor  ax, ax
        mov  ds, ax
        mov  es, ax
        mov  ss, ax
        mov  sp, 0x7C00
        cld
        mov  word ptr [TICKS], 0

        # tabela de vetores: INT 8 (IRQ0) e INT 0Ch (IRQ4), segmento F000
        mov  word ptr [8*4],    offset irq_timer
        mov  word ptr [8*4+2],  0xF000
        mov  word ptr [0xC*4],  offset irq_serial
        mov  word ptr [0xC*4+2], 0xF000

        mov  si, offset msg_ola
        call puts

        # temporizador: recarga 2000 clocks
        mov  al, 0x36
        out  0x43, al
        mov  al, 0xD0                  # 2000 = 07D0h
        out  PIT0, al
        mov  al, 0x07
        out  PIT0, al
        # serial: interrupção ao receber
        mov  dx, IER
        mov  al, 1
        out  dx, al
        # 8259: libera IRQ0 e IRQ4
        mov  al, 0b11101110
        out  PIC_MASK, al
        sti
ocioso:
        hlt
        jmp  ocioso

# ---- IRQ0: conta ticks -------------------------------------------------------
irq_timer:
        push ax
        push ds
        xor  ax, ax
        mov  ds, ax
        inc  word ptr [TICKS]
        mov  al, 0x20                  # EOI
        out  PIC_CMD, al
        pop  ds
        pop  ax
        iret

# ---- IRQ4: tecla recebida ----------------------------------------------------
irq_serial:
        push ax
        push dx
        push si
        push ds
        xor  ax, ax
        mov  ds, ax
        mov  dx, COM1
        in   al, dx                    # lê o byte (zera "dado pronto")
        cmp  al, 13
        je   enter
        cmp  al, 'a'
        jb   eco
        cmp  al, 'z'
        ja   eco
        sub  al, 'a' - 'A'
eco:    call putc
        jmp  fim_serial
enter:
        mov  si, offset msg_ticks
        call puts
        mov  ax, [TICKS]
        call puthex
        mov  si, offset msg_prompt
        call puts
fim_serial:
        mov  al, 0x20                  # EOI
        out  PIC_CMD, al
        pop  ds
        pop  si
        pop  dx
        pop  ax
        iret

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

# puthex: envia AX em hexadecimal (4 dígitos)
puthex:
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
        ret

msg_ola:    .asciz "Computador 8086 em HDL (nand2tetris)\r\n> "
msg_ticks:  .asciz "\r\nticks = "
msg_prompt: .asciz "\r\n> "
