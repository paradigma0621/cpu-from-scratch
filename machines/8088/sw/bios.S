# =============================================================================
#  BIOS do Computador 8088: o mínimo de um PC IBM para dar boot no DOS.
#
#  O DOS (setor de boot, IBMBIO.COM/IO.SYS) não fala com o hardware: ele chama
#  os serviços da BIOS por interrupções de software. Esta ROM implementa esses
#  serviços sobre o hardware desta máquina:
#
#    INT 10h  vídeo       -> texto 80x25 em cores, na memória de vídeo do CGA
#                            (B800:0). O texto também sai pela serial (COM1),
#                            que é a tela das máquinas sem vídeo
#    INT 16h  teclado     -> lê o buffer da BIOS (40:1E), que enche por dois
#                            caminhos: as teclas de um teclado de PC (porta 60h,
#                            IRQ1, INT 09h) e os bytes da serial (IRQ4)
#    INT 05h  Print Screen-> manda a tela pela serial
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
        .equ TECLA,    0x60            # código da tecla (IRQ1)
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
        .equ KBFLAGS,  0x17            # Shift/Ctrl/Alt e travas (bits F_*)
        .equ KBAPERT,  0x18            # travas que estão apertadas agora
        .equ KBALT,    0x19            # número digitado com Alt no teclado numérico
        .equ KB_HEAD,  0x1A            # próximo a ler
        .equ KB_TAIL,  0x1C            # próximo livre
        .equ KB_BUF,   0x1E            # buffer: 16 palavras (scan, ASCII)
        .equ KB_FIM,   0x3E
        .equ DSK_ST,   0x41            # status da última operação de disco
        .equ V_MODO,   0x49
        .equ V_COLS,   0x4A
        .equ V_PAGSZ,  0x4C
        .equ V_INICIO, 0x4E            # começo da página ativa
        .equ V_CURSOR, 0x50            # coluna, linha de cada página
        .equ V_TIPO,   0x60            # formato do cursor
        .equ V_PAG,    0x62
        .equ V_CRT,    0x63            # porta do controlador de vídeo
        .equ V_MREG,   0x65            # cópia da porta 3D8h
        .equ BREAK,    0x71            # bit 7: Ctrl+Break
        .equ TICKS,    0x6C            # 32 bits: ticks desde a meia-noite
        .equ VIROU,    0x70            # passou da meia-noite
        .equ KB_INI,   0x80
        .equ KB_END,   0x82
        .equ KB_EXT,   0x96            # bit 4: teclado de 101 teclas; bit 1: veio E0h
        # geometria do disco, lida do BPB no boot (fora da área usada no PC/XT)
        .equ G_SPT,    0xE0            # setores por trilha
        .equ G_CABS,   0xE1            # cabeças
        .equ G_TOTAL,  0xE2            # total de setores

        .equ F_SHIFT,  0x03            # bits de KBFLAGS
        .equ F_CTRL,   0x04
        .equ F_ALT,    0x08
        .equ F_NUM,    0x20
        .equ F_CAPS,   0x40

        # vídeo CGA
        .equ VIDEO,    0xB800          # segmento: um par (caractere, cor) por posição
        .equ CRT,      0x3D4           # controlador: índice; dado em CRT + 1
        .equ CGA_MODO, 0x3D8
        .equ COR,      0x07            # cinza no preto

        # 1 unidade de disquete (bit 0, bits 7-6 = 0), vídeo 80x25 em cores
        # (bits 5-4 = 10), RAM da placa (bits 3-2); nenhuma serial nem
        # impressora para o DOS: a COM1 é o console
        .equ EQUIP_PC, 0x002D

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
        mov  byte ptr [KB_EXT], 0x10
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
        # controlador de teclado do AT, se houver (QEMU): interrupção e códigos XT
        mov  al, 0x60
        out  0x64, al
        mov  al, 0x45
        out  TECLA, al
        mov  al, 0b11101100            # libera IRQ0 (relógio), IRQ1 (teclado), IRQ4 (serial)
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
        mov  ax, 0x0003                # texto 80x25: limpa a tela
        int  0x10

        mov  si, offset msg_ola
        call puts
        int  0x19                      # não volta

vetores:
        .byte 0x05
        .word int_05h
        .byte 0x08
        .word int_08h
        .byte 0x09
        .word int_09h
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
#  INT 10h: vídeo. Escreve na memória de vídeo e repete o texto na serial (as
#  posições do cursor não vão para a serial; limpar a tela vai). Só há modos de
#  texto de 80 colunas; pedir um modo gráfico não muda nada.
#  Na entrada, os registradores vão para a pilha: S_AX... é onde devolver valores.
# =============================================================================
        .equ S_AX, 0
        .equ S_BX, 2
        .equ S_CX, 4
        .equ S_DX, 6
int_10h:
        sti
        cld
        push ds
        push es
        push bp
        push si
        push di
        push dx
        push cx
        push bx
        push ax
        mov  bp, sp
        mov  si, BDA
        mov  ds, si
        mov  si, VIDEO
        mov  es, si
        cmp  ah, 0x0F
        ja   v_fim
        push ax
        mov  al, ah
        cbw
        shl  ax, 1
        mov  si, ax
        pop  ax
        jmp  word ptr cs:[tab10 + si]
v_fim:  pop  ax
        pop  bx
        pop  cx
        pop  dx
        pop  di
        pop  si
        pop  bp
        pop  es
        pop  ds
        iret
tab10:  .word v_setmodo, v_tipo, v_setcur, v_getcur     # 00-03
        .word v_fim, v_pagina, v_sobe, v_desce          # 04-07
        .word v_le, v_escreve, v_escreve, v_fim         # 08-0B
        .word v_fim, v_fim, v_tty, v_modo               # 0C-0F

v_setmodo:                             # AL = modo (bit 7: não limpar)
        mov  ah, al
        and  al, 0x7F
        cmp  al, 7
        je   1f
        cmp  al, 3
        ja   v_fim
        cmp  al, 2
        je   2f
1:      mov  al, 3                     # 40 colunas e mono viram 80 em cores
2:      mov  [V_MODO], al
        mov  word ptr [V_COLS], 80
        mov  word ptr [V_PAGSZ], 4096
        mov  word ptr [V_CRT], CRT
        push ds
        pop  es
        xor  ax, ax
        mov  di, V_CURSOR
        mov  cx, 8
        rep  stosw
        test byte ptr [bp + S_AX], 0x80
        jnz  3f
        mov  ax, VIDEO
        mov  es, ax
        xor  di, di
        mov  ax, COR << 8 | 0x20
        mov  cx, 0x2000
        rep  stosw
3:      mov  al, 0x29                  # 80 colunas, vídeo ligado, bit 7 = piscar
        mov  [V_MREG], al
        mov  dx, CGA_MODO
        out  dx, al
        mov  cx, 0x0607
        call crt_tipo
        xor  al, al
        jmp  1f
v_pagina:                              # AL = página que aparece
        and  al, 3
1:      mov  [V_PAG], al
        mov  bh, al
        xor  bl, bl                    # BX = página * 256
        mov  cl, 3
        shl  bx, cl                    # * 2048 posições
        mov  al, 12
        call crt_par
        shl  bx, 1
        mov  [V_INICIO], bx
        call crt_cursor
        jmp  v_fim
v_tipo:                                # CX = primeira e última linha do cursor
        call crt_tipo
        jmp  v_fim
v_setcur:                              # DX = linha, coluna; BH = página
        call v_pag
        mov  [V_CURSOR + si], dx
        call crt_cursor
        jmp  v_fim
v_getcur:
        call v_pag
        mov  ax, [V_CURSOR + si]
        mov  [bp + S_DX], ax
        mov  ax, [V_TIPO]
        mov  [bp + S_CX], ax
        jmp  v_fim
v_modo:                                # AL = modo, AH = colunas, BH = página
        mov  al, [V_MODO]
        mov  ah, 80
        mov  [bp + S_AX], ax
        mov  al, [V_PAG]
        mov  [bp + S_BX + 1], al
        jmp  v_fim
v_le:                                  # caractere e cor no cursor da página BH
        call v_pag
        call v_ender
        mov  ax, es:[di]
        mov  [bp + S_AX], ax
        jmp  v_fim
v_escreve:                             # AL, CX vezes, sem mover o cursor
        call v_pag                     # (AH = 9: com a cor BL)
        call v_ender
        jcxz 9f
        cmp  al, 0x20
        jb   1f
        call putc
1:      cmp  ah, 9
        mov  ah, bl
        jne  2f
        rep  stosw
        jmp  v_fim
2:      stosb
        inc  di
        loop 2b
9:      jmp  v_fim

v_tty:                                 # AL = caractere, na página ativa
        call putc
        mov  bh, [V_PAG]
        call v_pag
        mov  dx, [V_CURSOR + si]       # DL = coluna, DH = linha
        cmp  al, 13
        je   1f
        cmp  al, 10
        je   2f
        cmp  al, 8
        je   3f
        cmp  al, 7
        je   5f
        call v_ender
        stosb
        inc  dl
        cmp  dl, 80
        jb   4f
        xor  dl, dl                    # fim da linha: desce
        jmp  2f
1:      xor  dl, dl                    # CR
        jmp  4f
2:      inc  dh                        # LF
        cmp  dh, 25
        jb   4f
        mov  dh, 24                    # última linha: rola, com a cor do cursor
        mov  [V_CURSOR + si], dx
        call v_ender
        mov  bh, es:[di + 1]
        push si
        push dx
        mov  al, 1
        xor  cx, cx
        mov  dx, 24 << 8 | 79
        call rola_cima
        pop  dx
        pop  si
        jmp  4f
3:      or   dl, dl                    # BS
        jz   4f
        dec  dl
4:      mov  [V_CURSOR + si], dx
        call crt_cursor
5:      jmp  v_fim

v_sobe:                                # AL linhas (0 = todas), cor BH, janela
        or   al, al                    # CX (canto de cima) a DX (de baixo)
        jnz  1f
        or   cx, cx
        jnz  1f
        cmp  dl, 79
        jb   1f
        cmp  dh, 24
        jb   1f
        mov  si, offset msg_limpa      # a tela toda: ESC [2J ESC [H no terminal
        call puts
1:      call rola_cima
        jmp  v_fim
v_desce:
        call rola_baixo
        jmp  v_fim

# rola_cima / rola_baixo: AL, BH, CX, DX como na INT 10h, na página ativa.
# Destroem todos os registradores, menos DS, ES e BP.
rola_cima:
        mov  si, 160                   # próxima linha: a de baixo
        jmp  1f
rola_baixo:
        mov  si, -160
1:      cmp  dl, 79
        jbe  2f
        mov  dl, 79
2:      cmp  dh, 24
        jbe  3f
        mov  dh, 24
3:      sub  dl, cl
        jb   9f
        sub  dh, ch                    # DH = linhas - 1
        jb   9f
        push ax
        mov  al, ch                    # DI = primeira linha a preencher
        or   si, si
        jns  4f
        add  al, dh                    # rolando para baixo, começa pela última
4:      mov  ah, 80
        mul  ah
        add  al, cl
        adc  ah, 0
        shl  ax, 1
        add  ax, [V_INICIO]
        mov  di, ax
        pop  ax
        inc  dh
        xor  ch, ch
        mov  cl, dl
        inc  cx                        # CX = colunas
        mov  bl, dh
        or   al, al
        jz   7f
        cmp  al, dh
        jae  7f
        sub  bl, al                    # BL = linhas a mover, AL = a limpar
        push ax
        push bx
        xor  ah, ah                    # BX = distância entre origem e destino
        xchg ax, si
        push ax
        imul si
        mov  bx, ax
        pop  si
        pop  ax                        # AL = linhas a mover (era BX)
        push ax
5:      push ax
        push cx
        push si
        push di
        lea  si, [bx + di]
        push ds
        push es
        pop  ds
        rep  movsw
        pop  ds
        pop  di
        pop  si
        pop  cx
        pop  ax
        add  di, si
        dec  al
        jnz  5b
        pop  bx
        pop  ax
        mov  bl, al
7:      mov  ah, bh                    # limpa BL linhas
        mov  al, 0x20
8:      push cx
        push di
        rep  stosw
        pop  di
        pop  cx
        add  di, si
        dec  bl
        jnz  8b
9:      ret

# v_pag: SI = 2 * página BH (índice em V_CURSOR)
v_pag:
        push ax
        mov  al, bh
        and  ax, 3
        shl  ax, 1
        mov  si, ax
        pop  ax
        ret
# v_ender: DI = endereço, na memória de vídeo, do cursor da página SI/2
v_ender:
        push ax
        push cx
        mov  al, [V_CURSOR + 1 + si]
        mov  ah, 160
        mul  ah
        mov  di, ax
        mov  al, [V_CURSOR + si]
        xor  ah, ah
        shl  ax, 1
        add  di, ax
        mov  ax, si                    # página * 4096 = SI * 2048
        mov  cl, 11
        shl  ax, cl
        add  di, ax
        pop  cx
        pop  ax
        ret
# crt_cursor: leva o cursor da página ativa ao controlador de vídeo
crt_cursor:
        push ax
        push bx
        push si
        push di
        mov  bh, [V_PAG]
        call v_pag
        call v_ender
        mov  bx, di
        shr  bx, 1
        mov  al, 14
        call crt_par
        pop  di
        pop  si
        pop  bx
        pop  ax
        ret
crt_tipo:                              # CX = formato do cursor
        mov  [V_TIPO], cx
        mov  bx, cx
        mov  al, 10
# crt_par: registradores AL e AL + 1 do controlador = BH, BL
crt_par:
        push dx
        mov  dx, CRT
        out  dx, al
        inc  dx
        xchg al, bh
        out  dx, al
        xchg al, bh
        inc  al
        dec  dx
        out  dx, al
        inc  dx
        mov  al, bl
        out  dx, al
        pop  dx
        ret

# =============================================================================
#  INT 05h: Print Screen. Manda as 25 linhas da página ativa pela serial.
# =============================================================================
int_05h:
        sti
        cld
        push ax
        push bx
        push cx
        push dx
        push si
        push ds
        mov  ax, BDA
        mov  ds, ax
        mov  si, [V_INICIO]
        mov  ax, VIDEO
        mov  ds, ax
        mov  dl, 25
1:      mov  al, 13
        call putc
        mov  al, 10
        call putc
        mov  cx, 80                    # não manda os espaços do fim da linha
        mov  bx, 158
2:      cmp  byte ptr [bx + si], 0x20
        ja   3f
        dec  bx
        dec  bx
        loop 2b
        jmp  5f
3:      push si
4:      lodsw
        cmp  al, 0x20                  # desenhos que o terminal não mostra
        jae  6f
        mov  al, 0x20
6:      call putc
        loop 4b
        pop  si
5:      add  si, 160
        dec  dl
        jnz  1b
        mov  al, 13
        call putc
        mov  al, 10
        call putc
        pop  ds
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        iret

# =============================================================================
#  INT 16h: teclado. Lê do buffer que a INT 09h e o IRQ4 enchem.
#    AH=00 espera uma tecla (AX)  01 ZF = 0 se há tecla (AX, sem tirar)
#    02 estado de Shift, Ctrl, Alt e travas   05 põe a tecla CX no buffer
#    10h, 11h, 12h: iguais, com as teclas do teclado de 101 teclas
# =============================================================================
int_16h:
        sti
        push bx
        push cx
        push dx
        push ds
        mov  bx, BDA
        mov  ds, bx
        mov  dx, cx
        mov  ch, ah                    # bit 4 de CH: função estendida
        and  ah, 0xEF
        jz   k_le
        dec  ah
        jz   k_ve
        dec  ah
        jz   k_flags
        cmp  ah, 3
        jne  k_fim
        mov  ax, dx
        cli
        call kb_poe
k_fim:  pop  ds
        pop  dx
        pop  cx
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
1:      call k_tira
        jc   k_le
        sti
        jmp  k_fim
k_ve:
        cli
        mov  bx, [KB_HEAD]
        cmp  bx, [KB_TAIL]             # ZF = 1: vazio
        je   1f
        mov  dx, bx
        call k_tira
        jc   k_ve                      # tecla que esta função não conhece
        mov  [KB_HEAD], dx             # não tira do buffer
        or   dx, dx                    # ZF = 0
1:      sti
        pop  ds
        pop  dx
        pop  cx
        pop  bx
        retf 2                         # devolve o ZF (descarta os FLAGS salvos)

# k_tira: AX = tecla em [BX], e anda o buffer. Nas funções antigas (CH bit 4 = 0)
# troca os códigos do teclado de 101 teclas; CF = 1 se a tecla não existe nelas.
k_tira:
        mov  ax, [bx]
        inc  bx
        inc  bx
        cmp  bx, KB_FIM
        jb   1f
        mov  bx, KB_BUF
1:      mov  [KB_HEAD], bx
        test ch, 0x10
        jnz  3f
        cmp  ah, 0xE0                  # Enter e / do teclado numérico
        jne  2f
        mov  ah, 0x1C
        cmp  al, 0x2F
        jne  3f
        mov  ah, 0x35
        jmp  3f
2:      cmp  ah, 0x85                  # F11, F12 e outras
        jae  4f
        cmp  al, 0xE0                  # setas cinzas
        jne  3f
        or   ah, ah
        jz   3f
        xor  al, al
3:      clc
        ret
4:      stc
        ret

# kb_poe: põe AX no buffer (se houver lugar). DS = BDA. Destrói BX e DX.
kb_poe:
        mov  bx, [KB_TAIL]
        mov  dx, bx
        inc  dx
        inc  dx
        cmp  dx, KB_FIM
        jb   1f
        mov  dx, KB_BUF
1:      cmp  dx, [KB_HEAD]
        je   2f                        # cheio: descarta (CF = 0, ZF = 1)
        mov  [bx], ax
        mov  [KB_TAIL], dx
2:      ret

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
        call kb_poe
        mov  al, 0x20                  # EOI
        out  PIC_CMD, al
        pop  ds
        pop  dx
        pop  bx
        pop  ax
        iret

# =============================================================================
#  INT 09h (IRQ1): uma tecla de PC foi apertada ou solta. A porta 60h dá o
#  código dela (bit 7 = 1: solta); E0h antes marca as teclas do bloco cinza.
#  AH = código, AL = caractere vão para o buffer. Teclado americano; os outros
#  caracteres saem com Alt + número no teclado numérico.
# =============================================================================
int_09h:
        push ax
        push bx
        push cx
        push dx
        push si
        push ds
        cld
        mov  bx, BDA
        mov  ds, bx
        in   al, TECLA
        cmp  al, 0xE0
        jb   1f
        ja   t_sai                     # E1h (Pause) e respostas: ignora
        or   byte ptr [KB_EXT], 2
        jmp  t_sai
1:      mov  ch, [KB_EXT]
        and  byte ptr [KB_EXT], 0xFD
        and  ch, 2                     # CH = 2: tecla do bloco cinza
        mov  ah, al
        and  ah, 0x7F
        # ---- Shift, Ctrl, Alt e travas: (código, bit) ----
        mov  si, offset tab_mod
2:      cmp  ah, cs:[si]
        je   3f
        inc  si
        inc  si
        cmp  si, offset tab_mod_fim
        jb   2b
        or   al, al                    # tecla comum
        js   t_sai
        jmp  t_comum
3:      mov  bl, cs:[si + 1]
        cmp  bl, F_CTRL
        jae  4f
        or   ch, ch                    # Shift com E0h é enfeite do teclado
        jnz  t_sai
4:      cmp  bl, F_ALT
        ja   t_trava
        or   al, al
        js   5f
        or   [KBFLAGS], bl
        jmp  t_sai
5:      not  bl
        and  [KBFLAGS], bl
        cmp  ah, 0x38                  # soltou o Alt: há um número digitado?
        jne  t_sai
        xor  ax, ax
        xchg al, [KBALT]
        or   al, al
        jz   t_sai
        call kb_poe
t_sai:  mov  al, 0x20                  # EOI
        out  PIC_CMD, al
t_fim:  pop  ds
        pop  si
        pop  dx
        pop  cx
        pop  bx
        pop  ax
        iret

t_trava:                               # Caps, Num, Scroll, Insert
        or   al, al
        js   2f
        test byte ptr [KBFLAGS], F_CTRL
        jz   1f
        cmp  ah, 0x46                  # Ctrl+Break
        je   t_break
1:      cmp  ah, 0x52                  # Insert também é uma tecla comum
        je   t_comum
        test [KBAPERT], bl             # repetição: já trocou
        jnz  t_sai
        or   [KBAPERT], bl
        xor  [KBFLAGS], bl
        jmp  t_sai
2:      not  bl
        and  [KBAPERT], bl
        jmp  t_sai
t_break:
        mov  byte ptr [BREAK], 0x80
        mov  ax, KB_BUF
        mov  [KB_HEAD], ax
        mov  [KB_TAIL], ax
        int  0x1B
        xor  ax, ax
        jmp  t_poe
t_print:
        mov  al, 0x20
        out  PIC_CMD, al
        int  0x05
        jmp  t_fim
t_reset:
        mov  al, 0x20
        out  PIC_CMD, al
        .byte 0xEA                     # jmp far FFFF:0000
        .word 0x0000, 0xFFFF

t_comum:                               # AH = código, CH = cinza
        mov  cl, [KBFLAGS]
        mov  bl, ah
        xor  bh, bh
        xor  al, al
        test cl, F_ALT
        jz   88f
        jmp  t_alt
88:
        test cl, F_CTRL
        jz   88f
        jmp  t_ctrl
88:
        # ---- normal ou com Shift ----
        cmp  ah, 0x39
        ja   3f
        cmp  ah, 0x37                  # *: cinza ou com Shift é o Print Screen
        jne  1f
        or   ch, ch
        jnz  t_print
        test cl, F_SHIFT
        jnz  t_print
1:      or   ch, ch
        jz   88f
        jmp  t_cinza
88:
        mov  si, offset tab_normal
        test cl, F_SHIFT
        jz   2f
        mov  si, offset tab_shift
2:      mov  al, cs:[bx + si]
        test cl, F_CAPS
        jnz  88f
        jmp  t_poe
88:
        mov  dl, al
        or   dl, 0x20
        cmp  dl, 'a'
        jb   t_poe
        cmp  dl, 'z'
        ja   t_poe
        xor  al, 0x20
        jmp  t_poe
3:      cmp  ah, 0x47
        jb   5f
        cmp  ah, 0x53
        ja   6f
        or   ch, ch                    # teclado numérico
        jnz  t_seta
        mov  al, cs:[tab_num - 0x47 + bx]
        cmp  al, '-'
        je   t_poe
        cmp  al, '+'
        je   t_poe
        mov  dl, cl                    # número: Num Lock ou Shift, não os dois
        and  dl, F_SHIFT
        jz   4f
        mov  dl, F_NUM
4:      xor  dl, cl
        test dl, F_NUM
        jnz  t_poe
        xor  al, al
        jmp  t_poe
t_seta: mov  al, 0xE0
        jmp  t_poe
5:      test cl, F_SHIFT               # F1 a F10
        jz   t_poe
        add  ah, 0x54 - 0x3B
        jmp  t_poe
6:      cmp  ah, 0x56                  # tecla ao lado do Shift esquerdo
        jne  7f
        mov  al, 0x5C
        test cl, F_SHIFT
        jz   t_poe
        mov  al, '|'
        jmp  t_poe
7:      mov  dl, 0x85 - 0x57           # F11 e F12
        test cl, F_SHIFT
        jz   t_f11
        mov  dl, 0x87 - 0x57
t_f11:  cmp  ah, 0x57
        jb   t_nada
        cmp  ah, 0x58
        ja   t_nada
        add  ah, dl
        jmp  t_poe
t_cinza:                               # Enter e / do teclado numérico
        mov  al, 13
        cmp  ah, 0x1C
        je   1f
        mov  al, '/'
        cmp  ah, 0x35
        jne  t_nada
1:      mov  ah, 0xE0
t_poe:  or   ax, ax
        jnz  1f
        cmp  byte ptr [BREAK], 0x80    # 0000 só vale para o Ctrl+Break
        jne  t_nada
1:      call kb_poe
t_nada: jmp  t_sai

t_alt:
        cmp  ah, 0x53                  # Ctrl+Alt+Del
        jne  1f
        test cl, F_CTRL
        jz   88f
        jmp  t_reset
88:
1:      cmp  ah, 0x47
        jb   3f
        cmp  ah, 0x53
        ja   4f
        add  ah, 0x97 - 0x47           # setas cinzas
        or   ch, ch
        jnz  t_poe
        mov  al, cs:[tab_num - 0x47 + bx]
        sub  al, '0'                   # Alt + número: soma o algarismo
        jb   t_nada
        cmp  al, 9
        ja   t_nada
        mov  dl, al
        mov  al, 10
        mul  byte ptr [KBALT]
        add  al, dl
        mov  [KBALT], al
        jmp  t_nada
3:      cmp  ah, 0x3B
        jae  5f
        cmp  ah, 0x39                  # espaço
        je   6f
        cmp  ah, 0x0F                  # Tab
        jne  2f
        mov  ah, 0xA5
2:      cmp  ah, 0x02
        jb   t_poe
        cmp  ah, 0x0D
        ja   t_poe
        add  ah, 0x78 - 0x02           # 1 a =
        jmp  t_poe
5:      add  ah, 0x68 - 0x3B           # F1 a F10
        jmp  t_poe
6:      mov  al, 0x20
        jmp  t_poe
4:      mov  dl, 0x8B - 0x57
        jmp  t_f11

t_ctrl:
        cmp  ah, 0x47
        jb   1f
        cmp  ah, 0x53
        ja   5f
        mov  ah, cs:[tab_num_ctrl - 0x47 + bx]
        or   ch, ch
        jnz  88f
        jmp  t_poe
88:
        jmp  t_seta
1:      cmp  ah, 0x3B
        jb   2f
        add  ah, 0x5E - 0x3B           # F1 a F10
        jmp  t_poe
2:      mov  si, offset tab_ctrl       # exceções: (código da tecla, AH, AL)
3:      cmp  ah, cs:[si]
        je   4f
        add  si, 3
        cmp  si, offset tab_ctrl_fim
        jb   3b
        mov  al, cs:[tab_normal + bx]  # letras: Ctrl+A = 1 ... Ctrl+Z = 26
        cmp  al, 'a'
        jae  88f
        jmp  t_nada
88:
        cmp  al, 'z'
        jbe  88f
        jmp  t_nada
88:
        and  al, 0x1F
        jmp  t_poe
4:      mov  ax, cs:[si + 1]
        jmp  t_poe
5:      mov  dl, 0x89 - 0x57
        jmp  t_f11

tab_mod:                               # código da tecla, bit em KBFLAGS
        .byte 0x36, 0x01, 0x2A, 0x02, 0x1D, F_CTRL, 0x38, F_ALT
        .byte 0x46, 0x10, 0x45, F_NUM, 0x3A, F_CAPS, 0x52, 0x80
tab_mod_fim:
tab_normal:                            # códigos 00 a 39h
        .ascii "\0\0331234567890-=\b\tqwertyuiop[]\r\0asdfghjkl;'`\0\\zxcvbnm,./\0*\0 "
tab_shift:
        .ascii "\0\033!@#$%^&*()_+\b\0QWERTYUIOP{}\r\0ASDFGHJKL:\"~\0|ZXCVBNM<>?\0*\0 "
tab_num:                               # códigos 47h a 53h
        .ascii "789-456+1230."
tab_num_ctrl:
        .byte 0x77, 0x8D, 0x84, 0x8E, 0x73, 0x8F, 0x74, 0x90, 0x75, 0x91, 0x76, 0x92, 0x93
tab_ctrl:                              # tecla, caractere, código
        .byte 0x01, 0x1B, 0x01,  0x03, 0x00, 0x03,  0x07, 0x1E, 0x07   # Esc 2 6
        .byte 0x0C, 0x1F, 0x0C,  0x0E, 0x7F, 0x0E,  0x0F, 0x00, 0x94   # - BS Tab
        .byte 0x1A, 0x1B, 0x1A,  0x1B, 0x1D, 0x1B,  0x2B, 0x1C, 0x2B   # [ ] \
        .byte 0x1C, 0x0A, 0x1C,  0x37, 0x00, 0x72,  0x39, 0x20, 0x39   # Enter * espaço
tab_ctrl_fim:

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

msg_ola:     .asciz "BIOS do Computador 8088 (nand2tetris): 640 KB, disco IDE como A:\r\n"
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
