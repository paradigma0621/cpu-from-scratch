# =============================================================================
#  BIOS do 8088-Minix1
# =============================================================================
# Só o que o MINIX 1.1 pede antes de assumir a máquina. Depois do "=" no menu, o
# núcleo troca os vetores e conversa direto com os chips; a BIOS não é mais chamada.
#    INT 10h  vídeo      AH = 00 (limpa), 02 (cursor), 03, 0E (texto), 0F
#    INT 11h  equipamentos: duas unidades de disquete, vídeo CGA
#    INT 12h  memória: 640 KB
#    INT 13h  disquete   AH = 00 (reinicia), 01, 02 (lê), 03 (grava), pelo 765 e o DMA
#    INT 16h  teclado    AH = 00 (espera uma tecla), 01 (há tecla?)
#    INT 19h  boot: setor 1 da unidade 0 para 0000:7C00
# O setor de boot do MINIX 1.1 não termina em 55 AA: a BIOS do PC original não conferia
# essa assinatura, e esta também não.
        .code16
        .arch i8086
        .intel_syntax noprefix
        .text

        .equ PIC_CMD,  0x20
        .equ PIC_MASK, 0x21
        .equ PIT0,     0x40
        .equ TECLA,    0x60
        .equ PORTA_B,  0x61
        .equ DMA_END,  0x04
        .equ DMA_CONT, 0x05
        .equ DMA_MASC, 0x0A
        .equ DMA_MODO, 0x0B
        .equ DMA_ZERA, 0x0C
        .equ DMA_PAG,  0x81
        .equ FD_MOTOR, 0x3F2
        .equ FD_EST,   0x3F4
        .equ FD_DADO,  0x3F5
        .equ CRT,      0x3D4
        .equ VIDEO,    0xB800

        .equ BDA,      0x40            # área de dados, nos endereços do PC
        .equ EQUIP,    0x10
        .equ MEMKB,    0x13
        .equ KBFLAGS,  0x17            # bits 1..0: Shift; bit 2: Ctrl
        .equ KB_HEAD,  0x1A
        .equ KB_TAIL,  0x1C
        .equ KB_BUF,   0x1E
        .equ KB_FIM,   0x3E
        .equ FD_INT,   0x3E            # bit 7: a controladora interrompeu
        .equ FD_ST,    0x41            # status da última operação
        .equ FD_RES,   0x42            # os 7 bytes do resultado
        .equ V_CURSOR, 0x50            # coluna, linha
        .equ TICKS,    0x6C

inicio:
        cli
        cld
        xor  ax, ax
        mov  ss, ax
        mov  sp, 0x7C00
        mov  es, ax
        xor  di, di
        mov  cx, 256
1:      mov  ax, offset nada
        stosw
        mov  ax, 0xF000
        stosw
        loop 1b
        mov  cx, 256                   # zera a área de dados (400h-5FFh)
        xor  ax, ax
        rep  stosw
        mov  si, offset vetores
2:      cs lodsb
        cmp  al, 0xFF
        je   3f
        mov  bl, al
        xor  bh, bh
        shl  bx, 1
        shl  bx, 1
        cs lodsw
        mov  es:[bx], ax
        jmp  2b
3:      mov  ax, BDA
        mov  ds, ax
        mov  word ptr [EQUIP], 0x0061  # 2 disquetes, vídeo 80x25 em cores
        mov  word ptr [MEMKB], 640
        mov  word ptr [KB_HEAD], KB_BUF
        mov  word ptr [KB_TAIL], KB_BUF

        mov  al, 0b10111100            # libera relógio, teclado e disquete
        out  PIC_MASK, al
        mov  al, 0xFF                  # 0 desligaria este 8253
        out  PIT0, al
        out  PIT0, al
        sti
        mov  ax, 0x0002
        int  0x10
        mov  si, offset msg_ola
        call puts
        int  0x19

vetores:
        .byte 0x08
        .word int_08h
        .byte 0x09
        .word int_09h
        .byte 0x0E
        .word int_0eh
        .byte 0x10
        .word int_10h
        .byte 0x11
        .word int_11h
        .byte 0x12
        .word int_12h
        .byte 0x13
        .word int_13h
        .byte 0x16
        .word int_16h
        .byte 0x19
        .word int_19h
        .byte 0x1E                     # tabela do disquete; o boot do MINIX põe a dele
        .word tab_disquete
        .byte 0x41                     # tabela do disco rígido: não há nenhum
        .word tab_rigido
        .byte 0xFF

tab_disquete:
        .byte 0xDF, 0x02, 0x25, 0x02, 0x09, 0x2A, 0xFF, 0x50, 0xF6, 0x0F, 0x02
tab_rigido:
        .fill 64, 1, 0

nada:   iret

# =============================================================================
#  INT 08h: relógio     INT 0Eh: disquete
# =============================================================================
int_08h:
        push ds
        push ax
        mov  ax, BDA
        mov  ds, ax
        add  word ptr [TICKS], 1
        adc  word ptr [TICKS + 2], 0
eoi:    mov  al, 0x20
        out  PIC_CMD, al
        pop  ax
        pop  ds
        iret

int_0eh:
        push ds
        push ax
        mov  ax, BDA
        mov  ds, ax
        or   byte ptr [FD_INT], 0x80
        jmp  eoi

int_11h:
        push ds
        mov  ax, BDA
        mov  ds, ax
        mov  ax, [EQUIP]
        pop  ds
        iret

int_12h:
        mov  ax, 640
        iret

# =============================================================================
#  INT 19h: boot
# =============================================================================
int_19h:
        sti
        xor  ax, ax
        mov  es, ax
        int  0x13
        mov  ax, 0x0201
        mov  bx, 0x7C00
        mov  cx, 0x0001
        xor  dx, dx
        int  0x13
        jc   1f
        cmp  word ptr es:[0x7C00], 0
        je   1f
        .byte 0xEA                     # jmp far 0000:7C00
        .word 0x7C00, 0x0000
1:      mov  si, offset msg_erro
        call puts
        xor  ax, ax
        int  0x16
        jmp  int_19h

# =============================================================================
#  INT 13h: disquete
#    AL = setores, CH = cilindro, CL = setor (1..), DH = cabeça, DL = unidade,
#    ES:BX = memória. Volta com CF = 1 e o motivo em AH se falhar.
# =============================================================================
int_13h:
        sti
        push ds
        push es
        push si
        push di
        push bp
        push dx
        push cx
        push bx
        push ax
        mov  bp, sp                    # [bp] = AL, AH de entrada
        mov  si, BDA
        mov  ds, si
        cmp  ah, 1
        jb   d_reinicia
        je   d_status
        cmp  ah, 3
        jbe  d_rw
        mov  ah, 0x01                  # função inválida
        jmp  d_fim

d_status:
        mov  ah, [FD_ST]
        jmp  d_fim

d_reinicia:
        and  byte ptr [FD_INT], 0x7F
        mov  dx, FD_MOTOR
        mov  al, 0x08
        out  dx, al
        mov  al, 0x0C
        out  dx, al
        call fd_espera
        call fd_oque
        xor  ah, ah
        jmp  d_fim

d_rw:
        # endereço físico = DL:DI
        push cx
        mov  ax, es
        mov  cl, 4
        rol  ax, cl
        mov  dl, al
        and  dl, 0x0F
        and  al, 0xF0
        add  ax, bx
        adc  dl, 0
        mov  di, ax
        pop  cx
        # DMA: 46h = disco -> memória, 4Ah = memória -> disco
        mov  al, 0x46
        cmp  byte ptr [bp + 1], 2
        je   1f
        mov  al, 0x4A
1:      out  DMA_ZERA, al
        out  DMA_MODO, al
        mov  ax, di
        out  DMA_END, al
        mov  al, ah
        out  DMA_END, al
        mov  al, dl
        out  DMA_PAG, al
        mov  ah, [bp]                  # setores * 512 - 1
        shl  ah, 1
        xor  al, al
        dec  ax
        out  DMA_CONT, al
        mov  al, ah
        out  DMA_CONT, al
        mov  al, 2
        out  DMA_MASC, al
        # motor ligado e braço no cilindro
        mov  bl, [bp + 6]              # DL
        and  bl, 1
        mov  bh, [bp + 7]              # DH
        and  bh, 1
        mov  al, 0x1C
        or   al, bl
        or   bl, bl
        jz   2f
        mov  al, 0x2D
2:      mov  dx, FD_MOTOR
        out  dx, al
        and  byte ptr [FD_INT], 0x7F
        mov  al, 0x0F
        call fd_poe
        mov  al, bh
        shl  al, 1
        shl  al, 1
        or   al, bl
        mov  bl, al                    # BL = cabeça/unidade
        call fd_poe
        mov  al, ch
        call fd_poe
        call fd_espera
        call fd_oque
        # ler ou gravar
        and  byte ptr [FD_INT], 0x7F
        mov  al, 0xE6
        cmp  byte ptr [bp + 1], 2
        je   3f
        mov  al, 0xC5
3:      call fd_poe
        mov  al, bl
        call fd_poe
        mov  al, ch
        call fd_poe
        mov  al, bh
        call fd_poe
        mov  al, cl
        call fd_poe
        mov  al, 2
        call fd_poe
        mov  al, 9
        call fd_poe
        mov  al, 0x2A
        call fd_poe
        mov  al, 0xFF
        call fd_poe
        call fd_espera
        mov  di, FD_RES
        mov  cx, 7
4:      call fd_tira
        mov  [di], al
        inc  di
        loop 4b
        xor  ah, ah
        test byte ptr [FD_RES], 0xC0
        jz   d_fim
        mov  ah, 0x04                  # setor não encontrado
        test byte ptr [FD_RES + 1], 0x04
        jnz  d_fim
        mov  ah, 0x20                  # a controladora falhou
d_fim:                                 # AH = motivo; 0 = certo
        mov  [FD_ST], ah
        mov  [bp + 1], ah
        cmp  ah, 1                     # CF = 1 se AH = 0...
        cmc                            # ... e é o contrário que se quer
        pop  ax
        pop  bx
        pop  cx
        pop  dx
        pop  bp
        pop  di
        pop  si
        pop  es
        pop  ds
        retf 2

# fd_poe: escreve AL na controladora quando ela aceitar. Preserva tudo.
fd_poe:
        push dx
        push cx
        push ax
        mov  dx, FD_EST
        xor  cx, cx
1:      in   al, dx
        and  al, 0xC0
        cmp  al, 0x80
        loopne 1b
        pop  ax
        inc  dx
        out  dx, al
        pop  cx
        pop  dx
        ret

# fd_tira: lê um byte do resultado em AL.
fd_tira:
        push dx
        push cx
        mov  dx, FD_EST
        xor  cx, cx
1:      in   al, dx
        and  al, 0xC0
        cmp  al, 0xC0
        loopne 1b
        inc  dx
        in   al, dx
        pop  cx
        pop  dx
        ret

# fd_oque: comando 08h; descarta ST0 e o cilindro.
fd_oque:
        mov  al, 0x08
        call fd_poe
        call fd_tira
        jmp  fd_tira

# fd_espera: até a interrupção (ou desiste, depois de um bom tempo).
fd_espera:
        push cx
        xor  cx, cx
1:      test byte ptr [FD_INT], 0x80
        loopz 1b
        pop  cx
        ret

# =============================================================================
#  INT 10h: vídeo, texto 80x25 em B800
# =============================================================================
int_10h:
        push ds
        push es
        push si
        push di
        push dx
        push cx
        push bx
        push ax
        cld
        mov  si, BDA
        mov  ds, si
        mov  si, VIDEO
        mov  es, si
        or   ah, ah
        jz   v_limpa
        cmp  ah, 0x02
        je   v_poe
        cmp  ah, 0x0E
        je   v_texto
        cmp  ah, 0x03
        je   v_onde
        cmp  ah, 0x0F
        jne  v_fim
        pop  ax
        mov  ax, 0x5003                # 80 colunas, modo 3
        pop  bx
        xor  bh, bh
        jmp  v_fim2
v_onde: pop  ax
        pop  bx
        pop  cx
        mov  cx, 0x0607
        pop  dx
        mov  dx, [V_CURSOR]
        jmp  v_fim4
v_limpa:
        xor  di, di
        mov  ax, 0x0720
        mov  cx, 80 * 25
        rep  stosw
        mov  al, 12                    # começo da tela = 0
        xor  bx, bx
        call crt_par
        xor  dx, dx
v_poe:  mov  [V_CURSOR], dx
        call v_ender
        mov  bx, di
        shr  bx, 1
        mov  al, 14
        call crt_par
v_fim:  pop  ax
        pop  bx
v_fim2: pop  cx
        pop  dx
v_fim4: pop  di
        pop  si
        pop  es
        pop  ds
        iret

v_texto:
        mov  dx, [V_CURSOR]
        cmp  al, 13
        je   1f
        cmp  al, 10
        je   2f
        cmp  al, 8
        je   3f
        cmp  al, 7
        je   v_fim
        call v_ender
        mov  ah, 0x07
        stosw
        inc  dl
        cmp  dl, 80
        jb   v_poe
        xor  dl, dl
2:      inc  dh
        cmp  dh, 25
        jb   v_poe
        dec  dh                        # sobe a tela uma linha
        push ds
        push es
        pop  ds
        xor  di, di
        mov  si, 160
        mov  cx, 80 * 24
        rep  movsw
        mov  ax, 0x0720
        mov  cx, 80
        rep  stosw
        pop  ds
        jmp  v_poe
1:      xor  dl, dl
        jmp  v_poe
3:      or   dl, dl
        jz   v_fim
        dec  dl
        jmp  v_poe

# v_ender: DI = endereço da linha DH, coluna DL. Estraga BX.
v_ender:
        push ax
        mov  al, 80
        mul  dh
        xor  bh, bh
        mov  bl, dl
        add  ax, bx
        shl  ax, 1
        mov  di, ax
        pop  ax
        ret

# crt_par: registradores AL e AL+1 do 6845 = BX. Estraga AX e DX.
crt_par:
        mov  dx, CRT
        mov  ah, bh
        out  dx, al
        inc  dx
        xchg al, ah
        out  dx, al
        dec  dx
        mov  al, ah
        inc  al
        out  dx, al
        inc  dx
        mov  al, bl
        out  dx, al
        ret

puts:   cs lodsb                       # CS:SI, até o zero
        or   al, al
        jz   1f
        mov  ah, 0x0E
        int  0x10
        jmp  puts
1:      ret

# =============================================================================
#  INT 16h: teclado     INT 09h: chegou um código
# =============================================================================
int_16h:
        sti
        push ds
        push bx
        mov  bx, BDA
        mov  ds, bx
        cmp  ah, 1
        je   2f
        ja   3f
1:      cli
        mov  bx, [KB_HEAD]
        cmp  bx, [KB_TAIL]
        jne  4f
        sti
        hlt
        jmp  1b
4:      mov  ax, [bx]
        call kb_anda
        mov  [KB_HEAD], bx
        jmp  3f
2:      cli                            # ZF = 1: nada
        mov  bx, [KB_HEAD]
        cmp  bx, [KB_TAIL]
        mov  ax, [bx]
        sti
        pop  bx
        pop  ds
        retf 2
3:      pop  bx
        pop  ds
        iret

kb_anda:
        inc  bx
        inc  bx
        cmp  bx, KB_FIM
        jne  1f
        mov  bx, KB_BUF
1:      ret

int_09h:
        push ds
        push ax
        push bx
        mov  bx, BDA
        mov  ds, bx
        in   al, TECLA
        mov  ah, al
        in   al, PORTA_B               # avisa o teclado que a tecla foi lida
        or   al, 0x80
        out  PORTA_B, al
        and  al, 0x7F
        out  PORTA_B, al
        mov  al, ah
        and  al, 0x7F
        mov  bl, 0x02
        cmp  al, 0x2A                  # Shift
        je   1f
        cmp  al, 0x36
        je   1f
        mov  bl, 0x04
        cmp  al, 0x1D                  # Ctrl
        je   1f
        or   ah, ah
        js   9f                        # as outras, ao soltar: nada
        cmp  al, 0x3A
        jae  9f
        xor  bh, bh
        mov  bl, al
        test byte ptr [KBFLAGS], 0x02
        jz   2f
        add  bx, 0x3A
2:      mov  al, cs:[teclas + bx]
        or   al, al
        jz   9f
        test byte ptr [KBFLAGS], 0x04
        jz   3f
        and  al, 0x1F
3:      mov  bx, [KB_TAIL]
        mov  [bx], ax
        call kb_anda
        cmp  bx, [KB_HEAD]             # cheio: perde a tecla
        je   9f
        mov  [KB_TAIL], bx
        jmp  9f
1:      or   ah, ah
        js   4f
        or   [KBFLAGS], bl
        jmp  9f
4:      not  bl
        and  [KBFLAGS], bl
9:      pop  bx
        jmp  eoi

teclas: .ascii "\0\0331234567890-=\010\tqwertyuiop[]\r\0asdfghjkl;'`\0\\zxcvbnm,./\0*\0 "
        .ascii "\0\033!@#$%^&*()_+\010\tQWERTYUIOP{}\r\0ASDFGHJKL:\"~\0|ZXCVBNM<>?\0*\0 "

msg_ola:
        .asciz "8088-Minix1: 640 KB, disquetes pelo 765 e DMA\r\n"
msg_erro:
        .asciz "Sem sistema no disquete A. Troque-o e aperte uma tecla.\r\n"

        . = 0xFFF0
        .byte 0xEA                     # reset: jmp far F000:0000
        .word 0x0000, 0xF000
        .ascii "29/12/26"
        .byte 0, 0xFF, 0               # FFFFE = FFh: "IBM PC". O MINIX procura FCh (AT)
