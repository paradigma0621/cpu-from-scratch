# =============================================================================
#  BIOS do Computador 8086: o mínimo de um PC IBM para dar boot no DOS.
#
#  O DOS (setor de boot, IBMBIO.COM/IO.SYS) não fala com o hardware: ele chama
#  os serviços da BIOS por interrupções de software. Esta ROM implementa esses
#  serviços sobre o hardware desta máquina:
#
#    INT 10h  vídeo       -> a saída vai pela serial (COM1); o cursor só é contado
#    INT 16h  teclado     -> os bytes recebidos pela serial (IRQ4) vão para o
#                            buffer de teclado da BIOS (40:1E)
#    INT 13h  disquete    -> CHS convertido em LBA, lido/gravado pelo IDE
#                            (1F0h-1F7h); a geometria vem do BPB do setor de boot
#    INT 08h  IRQ0        -> relógio do dia (40:6C), chama INT 1Ch
#    INT 1Ah  relógio     INT 11h equipamentos   INT 12h memória (640 KB)
#    INT 19h  boot        -> lê o setor 0 para 0000:7C00 e salta para lá
#    INT 14h/15h/17h/18h  -> respostas de "não existe"
#
#  Montar e rodar (o .img é MODIFICADO pelo que o DOS gravar; use uma cópia):
#    cp misc/DOS-2.0-Boot.img misc/dos.img
#    python3 tools/roda.py sw/bios.S --disco misc/dos.img --ciclos 60000000 \
#        --inicio 3000000 --intervalo 20000 --digita '\r\rver\r'
#  No QEMU (rápido, para conferir; Ctrl+A e depois X para sair):
#    qemu-system-i386 -M isapc -bios sw/bios.bin -nographic \
#        -drive file=misc/dos.img,format=raw,if=ide
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .equ COM1,     0x3F8
        .equ IER,      COM1 + 1
        .equ LSR,      COM1 + 5
        .equ PIC_CMD,  0x20
        .equ PIC_MASK, 0x21
        .equ PIT0,     0x40
        .equ PIT_CTL,  0x43
        .equ IDE,      0x1F0           # dado (16 bits)
        .equ IDE_CNT,  IDE + 2         # quantos setores
        .equ IDE_CMD,  IDE + 7         # escrita: comando; leitura: status
        .equ BSY,      0x80
        .equ DRQ,      0x08
        .equ ERR,      0x01

        # ---- área de dados da BIOS (segmento 40h), como no PC IBM ----
        .equ BDA,      0x40
        .equ EQUIP,    0x10            # palavra de equipamentos (INT 11h)
        .equ MEMKB,    0x13            # KB de memória (INT 12h)
        .equ KBFLAGS,  0x17            # Shift/Ctrl/Alt (sempre 0 aqui)
        .equ KB_HEAD,  0x1A            # próximo a ler
        .equ KB_TAIL,  0x1C            # próximo livre
        .equ KB_BUF,   0x1E            # buffer: 16 palavras (scan, ASCII)
        .equ KB_FIM,   0x3E
        .equ DSK_ST,   0x41            # status da última operação de disco
        .equ V_MODO,   0x49
        .equ V_COLS,   0x4A
        .equ V_PAGSZ,  0x4C
        .equ V_CURSOR, 0x50            # coluna, linha da página 0
        .equ V_TIPO,   0x60            # formato do cursor
        .equ V_PAG,    0x62
        .equ V_CRT,    0x63
        .equ TICKS,    0x6C            # 32 bits: ticks desde a meia-noite
        .equ VIROU,    0x70            # passou da meia-noite
        .equ KB_INI,   0x80
        .equ KB_END,   0x82
        # geometria do disco, lida do BPB no boot (fora da área usada no PC/XT)
        .equ G_SPT,    0xE0            # setores por trilha
        .equ G_CABS,   0xE1            # cabeças
        .equ G_TOTAL,  0xE2            # total de setores

        # 1 unidade de disquete (bit 0, bits 7-6 = 0), vídeo 80x25 mono
        # (bits 5-4 = 11), RAM da placa (bits 3-2); nenhuma serial nem
        # impressora para o DOS: a COM1 é o console
        .equ EQUIP_PC, 0x003D

        .text
# =============================================================================
#  Partida (o reset salta para cá)
# =============================================================================
inicio:
        cli
        cld
        xor  ax, ax
        mov  ss, ax
        mov  sp, 0x7C00
        mov  ds, ax
        mov  es, ax

        # zera a tabela de vetores, a área da BIOS e a do DOS (0000-05FF)
        xor  di, di
        mov  cx, 0x300
        rep  stosw
        # todos os vetores apontam para um IRET...
        xor  di, di
        mov  cx, 256
1:      mov  ax, offset nada
        stosw
        mov  ax, 0xF000
        stosw
        loop 1b
        # ... menos os da tabela (número, offset; o segmento já é F000)
        mov  si, offset vetores
2:      cs lodsb
        cmp  al, 0xFF
        je   3f
        xor  ah, ah
        shl  ax, 1
        shl  ax, 1
        mov  di, ax
        cs lodsw
        stosw
        jmp  2b
3:
        # área de dados da BIOS
        mov  ax, BDA
        mov  ds, ax
        mov  word ptr [EQUIP], EQUIP_PC
        mov  word ptr [MEMKB], 640
        mov  ax, KB_BUF
        mov  [KB_HEAD], ax
        mov  [KB_TAIL], ax
        mov  [KB_INI], ax
        mov  word ptr [KB_END], KB_FIM
        mov  byte ptr [V_MODO], 7
        mov  word ptr [V_COLS], 80
        mov  word ptr [V_PAGSZ], 4096
        mov  word ptr [V_TIPO], 0x0B0C
        mov  word ptr [V_CRT], 0x3B4
        mov  byte ptr [G_SPT], 9       # 360 KB até ler o BPB
        mov  byte ptr [G_CABS], 2
        mov  word ptr [G_TOTAL], 720

        # 8259. Aqui 20h é só o EOI e 21h a máscara; o ICW1-ICW4 é para o PIC
        # completo do QEMU. A máscara vem por último e vale nos dois.
        mov  al, 0x13                  # ICW1: borda, um 8259, com ICW4
        out  PIC_CMD, al
        mov  al, 0x08                  # ICW2: IRQ0 = INT 8
        out  PIC_MASK, al
        mov  al, 0x01                  # ICW4: modo 8086
        out  PIC_MASK, al
        mov  al, 0b11101110            # libera IRQ0 (relógio) e IRQ4 (serial)
        out  PIC_MASK, al
        # 8253: recarga FFFFh. No QEMU, 18,2 ticks/s como no PC; aqui, um tick a
        # cada 65535 clocks (a porta 43h é ignorada, e 0 desligaria o contador)
        mov  al, 0x36
        out  PIT_CTL, al
        mov  al, 0xFF
        out  PIT0, al
        out  PIT0, al
        # serial: descarta um byte antigo e liga a interrupção de recepção
        mov  dx, COM1
        in   al, dx
        mov  dx, IER
        mov  al, 1
        out  dx, al
        sti

        mov  si, offset msg_ola
        call puts
        int  0x19                      # não volta

vetores:
        .byte 0x08
        .word int_08h
        .byte 0x0C
        .word int_0ch
        .byte 0x10
        .word int_10h
        .byte 0x11
        .word int_11h
        .byte 0x12
        .word int_12h
        .byte 0x13
        .word int_13h
        .byte 0x14
        .word int_14h
        .byte 0x15
        .word int_15h
        .byte 0x16
        .word int_16h
        .byte 0x17
        .word int_17h
        .byte 0x18
        .word int_18h
        .byte 0x19
        .word int_19h
        .byte 0x1A
        .word int_1ah
        .byte 0x1E                     # INT 1Eh não é rotina: aponta a tabela
        .word tab_disquete             # de parâmetros do disquete
        .byte 0xFF

# Tabela de parâmetros do disquete (INT 1Eh). O setor de boot do DOS 2.0 copia
# esta tabela e ajusta alguns campos; os tempos não são usados aqui.
tab_disquete:
        .byte 0xDF, 0x02, 0x25, 0x02, 0x09, 0x2A, 0xFF, 0x50, 0xF6, 0x0F, 0x02

nada:
        iret

# =============================================================================
#  INT 19h: boot. Lê o setor 0 (LBA 0) para 0000:7C00 e salta para lá com DL = 0
# =============================================================================
int_19h:
        sti
        xor  ax, ax
        mov  es, ax
        mov  ax, BDA
        mov  ds, ax
        mov  di, 0x7C00
        xor  ax, ax                    # LBA 0
        mov  cx, 0x2001                # CH = 20h (ler), CL = 1 setor
        call ide_cmd
        call ide_drq
        jc   b_erro
        mov  dx, IDE
        mov  cx, 256
1:      in   ax, dx
        stosw
        loop 1b
        cmp  word ptr es:[0x7DFE], 0xAA55
        jne  b_semboot
        call geometria
        mov  si, offset msg_boot
        call puts
        xor  dx, dx                    # DL = unidade 0 (A:)
        .byte 0xEA                     # jmp far 0000:7C00
        .word 0x7C00, 0x0000
b_erro:
        mov  si, offset msg_erro
        jmp  1f
b_semboot:
        mov  si, offset msg_semboot
1:      call puts
para:   cli
        hlt
        jmp  para

# geometria: lê do BPB em 0000:7C00 os setores por trilha, as cabeças e o
# total de setores. Se o BPB não parecer válido, fica o padrão (360 KB).
# Entra com DS = BDA e ES = 0.
geometria:
        cmp  word ptr es:[0x7C0B], 512 # bytes por setor
        jne  9f
        mov  ax, es:[0x7C18]           # setores por trilha
        or   ah, ah
        jnz  9f
        or   al, al
        jz   9f
        cmp  al, 63
        ja   9f
        mov  bx, es:[0x7C1A]           # cabeças
        or   bh, bh
        jnz  9f
        or   bl, bl
        jz   9f
        mov  cx, es:[0x7C13]           # total de setores (16 bits)
        jcxz 9f
        mov  [G_SPT], al
        mov  [G_CABS], bl
        mov  [G_TOTAL], cx
9:      ret

# =============================================================================
#  INT 13h: disquete A: sobre o disco IDE
#    AH=00 reset  01 status  02 ler  03 gravar  04 verificar  05 formatar
#    08 parâmetros. Só a unidade 0; as outras respondem "sem resposta" (80h).
#    Saída: AH = status (0 = ok) e CF = 1 se houve erro; AL = setores.
# =============================================================================
int_13h:
        sti
        push bp
        mov  bp, sp                    # [bp+6] = FLAGS salvos pelo INT
        push ds
        push si
        mov  si, BDA
        mov  ds, si
        or   dl, dl
        jnz  d_semdrive
        cmp  ah, 8
        ja   d_invalida
        push bx
        mov  bl, ah
        xor  bh, bh
        shl  bx, 1
        mov  si, cs:[tab13 + bx]
        pop  bx
        jmp  si
tab13:  .word d_ok, d_status, d_rw, d_rw, d_verifica, d_ok, d_invalida, d_invalida
        .word d_param
d_invalida:
        mov  ah, 0x01                  # função inválida
        jmp  d_fim
d_semdrive:
        mov  ah, 0x80                  # sem resposta
        jmp  d_fim
d_status:
        mov  al, [DSK_ST]
d_ok:
        xor  ah, ah
d_fim:                                 # AH = status
        mov  [DSK_ST], ah
        pop  si
        pop  ds
        and  byte ptr [bp+6], 0xFE     # CF = 0 ...
        or   ah, ah
        jz   1f
        or   byte ptr [bp+6], 1        # ... ou 1 se houve erro
1:      pop  bp
        iret
d_verifica:
        call chs_lba
        jc   d_naoachou
        jmp  d_ok
d_naoachou:
        mov  ax, 0x0400                # setor não encontrado, 0 setores
        jmp  d_fim

d_rw:
        call chs_lba                   # SI = LBA
        jc   d_naoachou
        push ax
        push bx
        push cx
        push dx
        push di
        push es
        mov  di, bx                    # ES:BX normalizado em ES:DI (DI < 16),
        mov  cl, 4                     # para o buffer não dar a volta no
        shr  bx, cl                    # segmento
        mov  cx, es
        add  cx, bx
        mov  es, cx
        and  di, 0x0F
        mov  bx, ax                    # BL = setores, BH = função
        mov  ch, 0x20                  # READ SECTORS
        cmp  bh, 3
        jne  1f
        mov  ch, 0x30                  # WRITE SECTORS
1:      mov  cl, bl
        mov  ax, si
        call ide_cmd
        cmp  bh, 3
        je   d_grava
d_le:   call ide_drq
        jc   d_erro
        mov  dx, IDE
        mov  cx, 256
2:      in   ax, dx
        stosw
        loop 2b
        dec  bl
        jnz  d_le
        jmp  d_feito
d_grava:
        push ds
        mov  ax, es
        mov  ds, ax
        mov  si, di
3:      call ide_drq
        jc   4f
        mov  dx, IDE
        mov  cx, 256
5:      lodsw
        out  dx, ax
        loop 5b
        dec  bl
        jnz  3b
        call ide_espera                # o QEMU fica BSY enquanto grava
        test al, ERR
        jnz  4f
        pop  ds
d_feito:
        pop  es
        pop  di
        pop  dx
        pop  cx
        pop  bx
        pop  ax                        # AL = setores pedidos = transferidos
        jmp  d_ok
4:      pop  ds
d_erro:
        pop  es
        pop  di
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        mov  ax, 0x2000                # falha da controladora, 0 setores
        jmp  d_fim

d_param:
        mov  al, [G_SPT]
        mul  byte ptr [G_CABS]         # AX = setores por cilindro
        mov  cx, ax
        mov  ax, [G_TOTAL]
        xor  dx, dx
        div  cx
        dec  ax                        # último cilindro
        mov  ch, al
        and  ah, 3                     # bits 9-8 do cilindro -> bits 7-6 de CL
        ror  ah, 1
        ror  ah, 1
        mov  cl, ah
        or   cl, [G_SPT]
        mov  dh, [G_CABS]
        dec  dh                        # última cabeça
        mov  dl, 1                     # uma unidade
        mov  bx, 4                     # tipo: 1,44 MB ...
        cmp  byte ptr [G_SPT], 15
        jne  1f
        mov  bl, 2                     # ... 1,2 MB
1:      cmp  byte ptr [G_SPT], 9
        jne  2f
        mov  bl, 1                     # ... 360 KB
        cmp  word ptr [G_TOTAL], 720
        jbe  2f
        mov  bl, 3                     # ... 720 KB
2:      push cs
        pop  es
        mov  di, offset tab_disquete
        xor  ax, ax
        jmp  d_fim

# chs_lba: AL = setores, CH = cilindro (bits 7-0), CL = setor (bits 5-0) e
# bits 9-8 do cilindro (bits 7-6), DH = cabeça. Devolve SI = LBA e CF = 0, ou
# CF = 1 se o pedido sai do disco. DS = BDA.
chs_lba:
        push ax
        push bx
        push cx
        push dx
        mov  bl, al                    # BL = setores
        mov  bh, dh                    # BH = cabeça
        or   bl, bl
        jz   9f
        cmp  bl, 0x80                  # até 127 setores (cabe no segmento)
        jae  9f
        mov  al, cl
        and  al, 0x3F                  # setor, de 1 a G_SPT
        jz   9f
        cmp  al, [G_SPT]
        ja   9f
        cmp  bh, [G_CABS]
        jae  9f
        dec  al
        xor  ah, ah
        mov  si, ax                    # SI = setor - 1
        mov  al, cl
        and  al, 0xC0
        xor  ah, ah
        shl  ax, 1
        shl  ax, 1                     # AH = bits 9-8 do cilindro
        mov  al, ch                    # AX = cilindro
        mov  cl, [G_CABS]
        xor  ch, ch
        mul  cx
        mov  cl, bh
        add  ax, cx                    # cilindro * cabeças + cabeça
        mov  cl, [G_SPT]
        mul  cx
        or   dx, dx
        jnz  9f
        add  si, ax                    # + setor - 1
        jc   9f
        mov  ax, si
        mov  cl, bl
        add  ax, cx                    # o último setor pedido ainda cabe?
        jc   9f
        cmp  ax, [G_TOTAL]
        ja   9f
        clc
        jmp  8f
9:      stc
8:      pop  dx
        pop  cx
        pop  bx
        pop  ax
        ret

# ---- IDE (as mesmas portas no QEMU -M isapc) ---------------------------------
# ide_cmd: envia o comando CH para CL setores a partir do LBA AX
ide_cmd:
        push ax
        call ide_espera
        mov  dx, IDE_CNT
        mov  al, cl
        out  dx, al
        pop  ax
        inc  dx
        out  dx, al                    # 1F3h: LBA 0-7
        inc  dx
        mov  al, ah
        out  dx, al                    # 1F4h: LBA 8-15
        inc  dx
        xor  al, al
        out  dx, al                    # 1F5h: LBA 16-23
        inc  dx
        mov  al, 0xE0
        out  dx, al                    # 1F6h: modo LBA, drive 0
        inc  dx
        mov  al, ch
        out  dx, al                    # 1F7h: comando
        ret

# ide_espera: até BSY = 0. Devolve AL = status e DX = IDE_CMD.
ide_espera:
        mov  dx, IDE_CMD
1:      in   al, dx
        test al, BSY
        jnz  1b
        ret

# ide_drq: espera o disco pedir dados (DRQ); CF = 1 se ele acusou erro
ide_drq:
        call ide_espera
        test al, ERR
        jnz  1f
        test al, DRQ
        jz   ide_drq
        clc
        ret
1:      stc
        ret

# =============================================================================
#  INT 10h: vídeo, pela serial. Só o teletipo (AH=0Eh) escreve de fato; o resto
#  guarda ou devolve o estado na área da BIOS para o DOS e os programas não
#  estranharem.
# =============================================================================
int_10h:
        sti
        push ds
        push bx
        mov  bx, BDA
        mov  ds, bx
        cmp  ah, 0x0F
        ja   v_fim
        mov  bl, ah                    # BX já está salvo: serve de índice
        xor  bh, bh
        shl  bx, 1
        jmp  word ptr cs:[tab10 + bx]
v_fim:  pop  bx
        pop  ds
        iret
tab10:  .word v_setmodo, v_tipo, v_setcur, v_getcur     # 00-03
        .word v_fim, v_fim, v_rola, v_rola              # 04-07
        .word v_le, v_escreve, v_escreve, v_fim         # 08-0B
        .word v_fim, v_fim, v_tty, v_modo               # 0C-0F

v_tty:                                 # AL = caractere
        call putc
        mov  bx, [V_CURSOR]            # BL = coluna, BH = linha
        cmp  al, 13
        je   1f
        cmp  al, 10
        je   2f
        cmp  al, 8
        je   3f
        cmp  al, 7
        je   4f
        inc  bl
        cmp  bl, 80
        jb   4f
1:      xor  bl, bl                    # CR (ou fim da linha)
        cmp  al, 13
        je   4f
2:      cmp  bh, 24                    # LF
        jae  4f
        inc  bh
        jmp  4f
3:      or   bl, bl                    # BS
        jz   4f
        dec  bl
4:      mov  [V_CURSOR], bx
        jmp  v_fim
v_modo:                                # AL = modo, AH = colunas, BH = página
        mov  al, [V_MODO]
        mov  ah, 80
        pop  bx
        mov  bh, [V_PAG]
        pop  ds
        iret
v_getcur:                              # DX = posição, CX = formato do cursor
        mov  dx, [V_CURSOR]
        mov  cx, [V_TIPO]
        jmp  v_fim
v_setcur:
        mov  [V_CURSOR], dx
        jmp  v_fim
v_setmodo:
        and  al, 0x7F
        mov  [V_MODO], al
        mov  word ptr [V_CURSOR], 0
        jmp  v_fim
v_tipo:
        mov  [V_TIPO], cx
        jmp  v_fim
v_rola:                                # AL = 0 na tela toda: limpar a tela
        or   al, al
        jnz  9f
        or   cx, cx
        jnz  9f
        cmp  dl, 79
        jb   9f
        cmp  dh, 24
        jb   9f
        push si
        mov  si, offset msg_limpa      # ESC [2J ESC [H no terminal
        call puts
        pop  si
        mov  word ptr [V_CURSOR], 0
9:      jmp  v_fim
v_le:                                  # caractere e atributo no cursor
        mov  ax, 0x0720                # (não há memória de vídeo: espaço)
        jmp  v_fim
v_escreve:                             # caractere sem mover o cursor
        cmp  al, 0x20
        jb   9f
        call putc
9:      jmp  v_fim

# =============================================================================
#  INT 16h: teclado. Lê do buffer que o IRQ4 enche.
#    AH=00 espera uma tecla (AX)  01 ZF = 0 se há tecla (AX, sem tirar)
#    02 estado do Shift (sempre 0)
# =============================================================================
int_16h:
        sti
        push bx
        push ds
        mov  bx, BDA
        mov  ds, bx
        cmp  ah, 0
        je   k_le
        cmp  ah, 0x10
        je   k_le
        cmp  ah, 1
        je   k_ve
        cmp  ah, 0x11
        je   k_ve
        cmp  ah, 2
        je   k_flags
        cmp  ah, 0x12
        je   k_flags
k_fim:  pop  ds
        pop  bx
        iret
k_flags:
        mov  al, [KBFLAGS]
        jmp  k_fim
k_le:
        cli
        mov  bx, [KB_HEAD]
        cmp  bx, [KB_TAIL]
        jne  1f
        sti                            # STI;HLT: a interrupção só é aceita
        hlt                            # depois do HLT, então não se perde
        jmp  k_le
1:      mov  ax, [bx]
        add  bx, 2
        cmp  bx, KB_FIM
        jb   2f
        mov  bx, KB_BUF
2:      mov  [KB_HEAD], bx
        sti
        jmp  k_fim
k_ve:
        cli
        mov  bx, [KB_HEAD]
        cmp  bx, [KB_TAIL]             # ZF = 1: vazio
        mov  ax, [bx]
        sti
        pop  ds
        pop  bx
        retf 2                         # devolve o ZF (descarta os FLAGS salvos)

# INT 0Ch (IRQ4): um byte chegou pela serial -> buffer do teclado
int_0ch:
        push ax
        push bx
        push dx
        push ds
        mov  dx, COM1
        in   al, dx                    # lê o byte (zera "dado pronto")
        cmp  al, 0x7F
        jne  1f
        mov  al, 8                     # o DEL do terminal vira Backspace
1:      xor  ah, ah                    # sem scan code
        mov  bx, BDA
        mov  ds, bx
        mov  bx, [KB_TAIL]
        mov  dx, bx
        add  dx, 2
        cmp  dx, KB_FIM
        jb   2f
        mov  dx, KB_BUF
2:      cmp  dx, [KB_HEAD]
        je   3f                        # buffer cheio: descarta
        mov  [bx], ax
        mov  [KB_TAIL], dx
3:      mov  al, 0x20                  # EOI
        out  PIC_CMD, al
        pop  ds
        pop  dx
        pop  bx
        pop  ax
        iret

# =============================================================================
#  Relógio
# =============================================================================
# INT 08h (IRQ0): conta os ticks do dia e chama INT 1Ch, como no PC
int_08h:
        push ax
        push ds
        mov  ax, BDA
        mov  ds, ax
        inc  word ptr [TICKS]
        jnz  1f
        inc  word ptr [TICKS+2]
1:      cmp  word ptr [TICKS+2], 0x18  # 1800B0h ticks = 24 h
        jne  2f
        cmp  word ptr [TICKS], 0xB0
        jne  2f
        mov  word ptr [TICKS], 0
        mov  word ptr [TICKS+2], 0
        mov  byte ptr [VIROU], 1
2:      int  0x1C
        mov  al, 0x20                  # EOI
        out  PIC_CMD, al
        pop  ds
        pop  ax
        iret

# INT 1Ah: AH=00 lê os ticks (CX:DX, AL = virou o dia)  AH=01 acerta (CX:DX)
int_1ah:
        sti
        push ds
        push bx
        mov  bx, BDA
        mov  ds, bx
        pop  bx
        cmp  ah, 0
        je   1f
        cmp  ah, 1
        je   2f
        pop  ds                        # funções do AT (relógio CMOS): não há
        stc
        retf 2
1:      cli
        mov  cx, [TICKS+2]
        mov  dx, [TICKS]
        mov  al, [VIROU]
        mov  byte ptr [VIROU], 0
        jmp  3f
2:      cli
        mov  [TICKS], dx
        mov  [TICKS+2], cx
        mov  byte ptr [VIROU], 0
3:      sti
        pop  ds
        iret

# =============================================================================
#  Serviços pequenos
# =============================================================================
int_11h:                               # AX = equipamentos
        push ds
        mov  ax, BDA
        mov  ds, ax
        mov  ax, [EQUIP]
        pop  ds
        iret

int_12h:                               # AX = KB de memória
        push ds
        mov  ax, BDA
        mov  ds, ax
        mov  ax, [MEMKB]
        pop  ds
        iret

int_14h:                               # serial da BIOS: não há (a COM1 é o
        mov  ah, 0x80                  # console); "tempo esgotado"
        iret

int_15h:                               # cassete / serviços do AT: não há
        mov  ah, 0x86
        stc
        retf 2

int_17h:                               # impressora: não há; "tempo esgotado"
        mov  ah, 0x01
        iret

int_18h:                               # no PC, o BASIC da ROM
        mov  si, offset msg_basic
        call puts
        jmp  para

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
        push si
1:      cs lodsb
        or   al, al
        jz   2f
        call putc
        jmp  1b
2:      pop  si
        pop  ax
        ret

msg_ola:     .asciz "BIOS do Computador 8086 (nand2tetris): 640 KB, disco IDE como A:\r\n"
msg_boot:    .asciz "Iniciando pelo disco...\r\n"
msg_erro:    .asciz "Erro ao ler o setor de boot\r\n"
msg_semboot: .asciz "O disco nao tem setor de boot (falta 55 AA no fim do setor 0)\r\n"
msg_basic:   .asciz "\r\nSem BASIC na ROM (INT 18h)\r\n"
msg_limpa:   .asciz "\033[2J\033[H"

# =============================================================================
#  Fim da ROM, nos endereços fixos do PC IBM
# =============================================================================
        .org 0xFFF0                    # FFFF0: vetor de reset
        .byte 0xEA                     # jmp far F000:inicio
        .word inicio, 0xF000
        .ascii "11/27/26"              # FFFF5: data da BIOS
        .byte 0
        .byte 0xFF                     # FFFFE: modelo (FFh = PC)
        .byte 0
