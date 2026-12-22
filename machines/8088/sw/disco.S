# =============================================================================
#  Disco: teste da controladora IDE (portas 1F0h-1F7h).
#   1. Lê o setor 0 e mostra os 16 primeiros bytes e a assinatura (bytes
#      510-511; um setor de boot tem 55 AA).
#   2. Lê o setor CONT, soma 1 ao contador guardado na 1a palavra, grava o
#      setor de volta e relê para conferir. Como a gravação vai para o arquivo
#      da imagem, o número cresce a cada execução. CONT = 719 é o último setor
#      de um disquete de 360 KB: num disquete recém-formatado ele está livre, e
#      o DOS não o enxerga enquanto nenhum arquivo o usar.
#
#  Uma imagem de teste:  mformat -C -f 360 -i teste.img ::
#  Montar e rodar (o arquivo .img é MODIFICADO: o setor CONT é regravado):
#    python3 tools/roda.py sw/disco.S --disco teste.img --ciclos 300000
#  No QEMU, a mesma ROM (o IDE do PC ISA fica nas mesmas portas):
#    qemu-system-i386 -M isapc -bios sw/disco.bin -nographic \
#        -drive file=teste.img,format=raw,if=ide
#  Exercita: IN AX,DX / OUT DX,AX (E/S de 16 bits), STOSW/LODSW, LOOP.
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .equ COM1,    0x3F8
        .equ LSR,     COM1 + 5
        .equ IDE,     0x1F0            # dado (16 bits)
        .equ IDE_CNT, IDE + 2          # quantos setores
        .equ IDE_LBA, IDE + 3          # LBA bits 0-7 (+1: 8-15, +2: 16-23)
        .equ IDE_DRV, IDE + 6          # drive/cabeça
        .equ IDE_CMD, IDE + 7          # escrita: comando; leitura: status
        .equ BSY,     0x80
        .equ DRQ,     0x08
        .equ BUF,     0x1000           # segmento do buffer (10000h)
        .equ CONT,    719              # setor do contador

        .text
inicio:
        cli
        xor  ax, ax
        mov  ds, ax
        mov  ss, ax
        mov  sp, 0x7C00
        mov  ax, BUF
        mov  es, ax
        cld

        mov  si, offset msg_titulo
        call puts

        # ---- 1. setor 0 ----
        xor  ax, ax
        call le_setor
        mov  si, offset msg_setor0
        call puts
        xor  bx, bx
        mov  cx, 16
1:      mov  al, es:[bx]
        call puthex8
        mov  al, ' '
        call putc
        inc  bx
        loop 1b
        mov  si, offset msg_assin
        call puts
        mov  al, es:[510]
        call puthex8
        mov  al, ' '
        call putc
        mov  al, es:[511]
        call puthex8

        # ---- 2. contador no setor CONT ----
        mov  ax, CONT
        call le_setor
        inc  word ptr es:[0]
        mov  ax, CONT
        call grava_setor
        mov  word ptr es:[0], 0        # apaga o buffer para provar a releitura
        mov  ax, CONT
        call le_setor
        mov  si, offset msg_cont
        call puts
        mov  ax, es:[0]
        call putdec
        mov  si, offset msg_fim
        call puts
parado:
        hlt
        jmp  parado

# ---- disco -------------------------------------------------------------------
# comando: envia o comando BL para 1 setor no LBA AX e espera o DRQ
comando:
        push ax
        call espera
        mov  dx, IDE_CNT
        mov  al, 1
        out  dx, al
        pop  ax
        mov  dx, IDE_LBA
        out  dx, al                    # LBA 0-7
        inc  dx
        mov  al, ah
        out  dx, al                    # LBA 8-15
        inc  dx
        xor  al, al
        out  dx, al                    # LBA 16-23
        mov  dx, IDE_DRV
        mov  al, 0xE0                  # modo LBA, drive 0
        out  dx, al
        mov  dx, IDE_CMD
        mov  al, bl
        out  dx, al
        call espera
1:      in   al, dx
        test al, DRQ
        jz   1b
        ret

# espera: até o disco não estar ocupado (BSY = 0); deixa DX = IDE_CMD
espera:
        mov  dx, IDE_CMD
1:      in   al, dx
        test al, BSY
        jnz  1b
        ret

# le_setor: lê o setor AX (LBA) para ES:0000
le_setor:
        push bx
        push cx
        push di
        mov  bl, 0x20                  # READ SECTORS
        call comando
        mov  dx, IDE
        xor  di, di
        mov  cx, 256
1:      in   ax, dx
        stosw
        loop 1b
        pop  di
        pop  cx
        pop  bx
        ret

# grava_setor: grava ES:0000 no setor AX (LBA)
grava_setor:
        push bx
        push cx
        push si
        push ds
        mov  bl, 0x30                  # WRITE SECTORS
        call comando
        mov  dx, IDE
        push es
        pop  ds
        xor  si, si
        mov  cx, 256
1:      lodsw
        out  dx, ax
        loop 1b
        call espera                    # o QEMU fica BSY enquanto grava
        pop  ds
        pop  si
        pop  cx
        pop  bx
        ret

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

# puthex8: envia AL em hexadecimal (2 dígitos)
puthex8:
        push ax
        push cx
        mov  ah, al
        mov  cl, 4
        shr  al, cl
        call 1f
        mov  al, ah
        and  al, 0x0F
        call 1f
        pop  cx
        pop  ax
        ret
1:      add  al, '0'
        cmp  al, '9'
        jbe  2f
        add  al, 'A' - '9' - 1
2:      jmp  putc

# putdec: envia AX em decimal, sem zeros à esquerda
putdec:
        push ax
        push cx
        push dx
        push bx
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
        pop  bx
        pop  dx
        pop  cx
        pop  ax
        ret

msg_titulo: .asciz "Teste do disco IDE\r\n"
msg_setor0: .asciz "setor 0: "
msg_assin:  .asciz "\r\nassinatura: "
msg_cont:   .asciz "\r\nexecucoes gravadas no disco: "
msg_fim:    .asciz "\r\n"
