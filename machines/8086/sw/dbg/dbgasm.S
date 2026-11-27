# =============================================================================
#  DBG: a parte em assembly
#
#  vai()        entra no programa depurado com os registradores de prog_regs
#               (IRET: com TF = 1 no FLAGS, executa uma instrução e volta pela
#               INT 1) e só "retorna" quando ele para; devolve o motivo:
#                 1 passo (INT 1)      3 INT 3 (breakpoint)
#                 4Ch/20h/27h/22h  o programa terminou    23h  Ctrl+C
#  INT 1, INT 3 guardam os registradores do programa em prog_regs e voltam
#               para o debugger (para a pilha dele, como se vai() retornasse).
#  INT 20h, 21h, 27h, 23h  enquanto o programa roda, terminar (INT 20h, 27h,
#               INT 21h/00h, 31h, 4Ch) ou Ctrl+C voltam para o debugger em vez
#               de encerrar o processo. Para o DOS, quem roda é sempre o DBG.
#  Fora disso, rotinas pequenas de acesso a outro segmento e ao DOS.
#
#  Convenção do gcc-ia16 (modelo tiny): argumentos na pilha ([bp+4], [bp+6]...
#  depois de push bp), retorno em AX. As rotinas preservam BX, SI, DI, BP, DS
#  e ES. Enquanto o programa roda, DS e SS são dele: as variáveis daqui são
#  acessadas com cs:, porque no .COM o CS é o segmento do DBG.
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        # prog_regs: AX BX CX DX SI DI BP SP DS ES SS CS IP FLAGS (a ordem do dbg.c)
        .equ R_AX, 0
        .equ R_BX, 2
        .equ R_CX, 4
        .equ R_DX, 6
        .equ R_SI, 8
        .equ R_DI, 10
        .equ R_BP, 12
        .equ R_SP, 14
        .equ R_DS, 16
        .equ R_ES, 18
        .equ R_SS, 20
        .equ R_CS, 22
        .equ R_IP, 24
        .equ R_FL, 26

        # vetores trocados, na ordem de velhos[] (offset, segmento)
        .equ V_1,  0
        .equ V_3,  4
        .equ V_20, 8
        .equ V_21, 12
        .equ V_23, 16
        .equ V_27, 20

        .section .bss
        .global prog_regs, prog_codigo
prog_regs:   .skip 28
prog_codigo: .skip 2                   # AL do INT 21h/4Ch
dbg_sp:      .skip 2                   # a pilha do debugger durante vai()
evento:      .skip 2
rodando:     .skip 2                   # 1 enquanto o programa roda
velhos:      .skip 24
velho_term:  .skip 4                   # endereço de término original do PSP do DBG

        .text
# ---- vai: roda o programa até ele parar --------------------------------------
        .global vai
vai:
        push bp
        push si
        push di
        push bx
        push ds
        push es
        pushf
        cli
        mov  cs:[dbg_sp], sp
        mov  ss, cs:[prog_regs+R_SS]
        mov  sp, cs:[prog_regs+R_SP]
        push word ptr cs:[prog_regs+R_FL]
        push word ptr cs:[prog_regs+R_CS]
        push word ptr cs:[prog_regs+R_IP]
        mov  ax, cs:[prog_regs+R_AX]
        mov  bx, cs:[prog_regs+R_BX]
        mov  cx, cs:[prog_regs+R_CX]
        mov  dx, cs:[prog_regs+R_DX]
        mov  si, cs:[prog_regs+R_SI]
        mov  di, cs:[prog_regs+R_DI]
        mov  bp, cs:[prog_regs+R_BP]
        mov  es, cs:[prog_regs+R_ES]
        mov  ds, cs:[prog_regs+R_DS]
        mov  byte ptr cs:[rodando], 1
        iret                           # entra no programa

# ---- INT 1 e INT 3: o programa parou -------------------------------------------
trap1:
        mov  byte ptr cs:[evento], 1
        jmp  entrada
trap3:
        mov  byte ptr cs:[evento], 3
entrada:
        mov  cs:[prog_regs+R_AX], ax
        mov  cs:[prog_regs+R_BX], bx
        mov  cs:[prog_regs+R_CX], cx
        mov  cs:[prog_regs+R_DX], dx
        mov  cs:[prog_regs+R_SI], si
        mov  cs:[prog_regs+R_DI], di
        mov  cs:[prog_regs+R_BP], bp
        mov  cs:[prog_regs+R_DS], ds
        mov  cs:[prog_regs+R_ES], es
        pop  word ptr cs:[prog_regs+R_IP]  # o que a interrupção empilhou
        pop  word ptr cs:[prog_regs+R_CS]
        pop  word ptr cs:[prog_regs+R_FL]
        mov  cs:[prog_regs+R_SS], ss
        mov  cs:[prog_regs+R_SP], sp
volta:                                 # de volta à pilha do debugger
        mov  ax, cs
        mov  ss, ax
        mov  sp, cs:[dbg_sp]
        mov  byte ptr cs:[rodando], 0
        popf
        pop  es
        pop  ds
        pop  bx
        pop  di
        pop  si
        pop  bp
        mov  ax, cs:[evento]
        ret

# ---- ganchos: o programa terminou ou recebeu Ctrl+C ------------------------------
int21:
        cmp  byte ptr cs:[rodando], 0
        je   1f
        cmp  ah, 0x4C
        je   2f
        cmp  ah, 0x31
        je   2f
        or   ah, ah
        je   3f
1:      jmp  dword ptr cs:[velhos+V_21]
2:      mov  cs:[prog_codigo], al
        mov  byte ptr cs:[evento], 0x4C
        jmp  volta
3:      mov  byte ptr cs:[prog_codigo], 0
        mov  byte ptr cs:[evento], 0x20
        jmp  volta

int20:
        cmp  byte ptr cs:[rodando], 0
        je   1f
        mov  byte ptr cs:[prog_codigo], 0
        mov  byte ptr cs:[evento], 0x20
        jmp  volta
1:      jmp  dword ptr cs:[velhos+V_20]

int27:
        cmp  byte ptr cs:[rodando], 0
        je   1f
        mov  byte ptr cs:[prog_codigo], 0
        mov  byte ptr cs:[evento], 0x27
        jmp  volta
1:      jmp  dword ptr cs:[velhos+V_27]

int23:                                 # Ctrl+C
        cmp  byte ptr cs:[rodando], 0
        jne  1f
        iret                           # no prompt do DBG: ignora (o DOS repete a leitura)
1:      mov  byte ptr cs:[evento], 0x23
        jmp  volta

        .global fim_term               # término pelo DOS (não deve acontecer)
fim_term:
        mov  byte ptr cs:[evento], 0x22
        jmp  volta

# o DBG terminou por fora (ex.: "Abort" num erro crítico): desfaz os ganchos
limpa:
        cli
        call desinstala
        jmp  dword ptr cs:[velho_term]

# ---- instalar e desfazer os ganchos ------------------------------------------------
        .macro TROCA num, rotina, slot
        mov  ax, es:[\num*4]
        mov  cs:[velhos+\slot], ax
        mov  ax, es:[\num*4+2]
        mov  cs:[velhos+\slot+2], ax
        mov  word ptr es:[\num*4], offset \rotina
        mov  es:[\num*4+2], cs
        .endm
        .macro VOLTA num, slot
        mov  ax, cs:[velhos+\slot]
        mov  es:[\num*4], ax
        mov  ax, cs:[velhos+\slot+2]
        mov  es:[\num*4+2], ax
        .endm

        .global instala
instala:
        push es
        xor  ax, ax
        mov  es, ax
        pushf
        cli
        TROCA 0x01, trap1, V_1
        TROCA 0x03, trap3, V_3
        TROCA 0x20, int20, V_20
        TROCA 0x21, int21, V_21
        TROCA 0x23, int23, V_23
        TROCA 0x27, int27, V_27
        popf
        mov  ax, cs:[0x0A]             # o PSP do DBG (CS = PSP num .COM)
        mov  cs:[velho_term], ax
        mov  ax, cs:[0x0C]
        mov  cs:[velho_term+2], ax
        mov  word ptr cs:[0x0A], offset limpa
        mov  cs:[0x0C], cs
        pop  es
        ret

        .global desinstala
desinstala:
        push es
        xor  ax, ax
        mov  es, ax
        cmp  word ptr cs:[velhos+V_21+2], 0
        je   1f                        # nunca instalou
        pushf
        cli
        VOLTA 0x01, V_1
        VOLTA 0x03, V_3
        VOLTA 0x20, V_20
        VOLTA 0x21, V_21
        VOLTA 0x23, V_23
        VOLTA 0x27, V_27
        popf
        mov  ax, cs:[velho_term]
        mov  cs:[0x0A], ax
        mov  ax, cs:[velho_term+2]
        mov  cs:[0x0C], ax
1:      pop  es
        ret

# ---- memória de outro segmento -----------------------------------------------------
        .global lb, lw, eb, ew
lb:                                    # unsigned lb(seg, off): byte
        push bp
        mov  bp, sp
        push es
        push bx
        mov  es, [bp+4]
        mov  bx, [bp+6]
        mov  al, es:[bx]
        xor  ah, ah
        pop  bx
        pop  es
        pop  bp
        ret
lw:                                    # unsigned lw(seg, off): palavra
        push bp
        mov  bp, sp
        push es
        push bx
        mov  es, [bp+4]
        mov  bx, [bp+6]
        mov  ax, es:[bx]
        pop  bx
        pop  es
        pop  bp
        ret
eb:                                    # eb(seg, off, v): grava o byte
        push bp
        mov  bp, sp
        push es
        push bx
        mov  es, [bp+4]
        mov  bx, [bp+6]
        mov  al, [bp+8]
        mov  es:[bx], al
        pop  bx
        pop  es
        pop  bp
        ret
ew:                                    # ew(seg, off, v): grava a palavra
        push bp
        mov  bp, sp
        push es
        push bx
        mov  es, [bp+4]
        mov  bx, [bp+6]
        mov  ax, [bp+8]
        mov  es:[bx], ax
        pop  bx
        pop  es
        pop  bp
        ret

        .global meu_seg
meu_seg:
        mov  ax, cs
        ret

# indexa(seg, ini, fim, idx, max): anota em seg:idx o início de cada linha do
# texto seg:[ini, fim) (no máximo max linhas); devolve quantas linhas
        .global indexa
indexa:
        push bp
        mov  bp, sp
        push ds
        push es
        push si
        push di
        push bx
        push cx
        mov  ds, [bp+4]
        mov  es, [bp+4]
        mov  si, [bp+6]
        mov  di, [bp+10]
        mov  cx, [bp+12]
        xor  bx, bx
        cld
        jcxz 3f
        mov  ax, si                    # a 1a linha começa no início
        stosw
        inc  bx
        dec  cx
1:      cmp  si, [bp+8]
        jae  3f
        lodsb
        cmp  al, 10
        jne  1b
        jcxz 3f
        mov  ax, si
        stosw
        inc  bx
        dec  cx
        jmp  1b
3:      mov  ax, bx
        pop  cx
        pop  bx
        pop  di
        pop  si
        pop  es
        pop  ds
        pop  bp
        ret

# ---- DOS com outro segmento --------------------------------------------------------
        .global dos_le_far             # dos_le_far(h, seg, off, n): bytes lidos ou -1
dos_le_far:
        push bp
        mov  bp, sp
        push ds
        push bx
        push cx
        push dx
        mov  bx, [bp+4]
        mov  dx, [bp+8]
        mov  cx, [bp+10]
        mov  ds, [bp+6]
        mov  ah, 0x3F
        int  0x21
        jnc  1f
        mov  ax, -1
1:      pop  dx
        pop  cx
        pop  bx
        pop  ds
        pop  bp
        ret

        .global dos_dta                # dos_dta(seg, off): INT 21h/1Ah
dos_dta:
        push bp
        mov  bp, sp
        push ds
        push dx
        mov  dx, [bp+6]
        mov  ds, [bp+4]
        mov  ah, 0x1A
        int  0x21
        pop  dx
        pop  ds
        pop  bp
        ret

        .global dos_redim              # dos_redim(seg, paragrafos): 0 ou -1 (4Ah)
dos_redim:
        push bp
        mov  bp, sp
        push es
        push bx
        mov  es, [bp+4]
        mov  bx, [bp+6]
        mov  ah, 0x4A
        int  0x21
        mov  ax, 0
        jnc  1f
        mov  ax, -1
1:      pop  bx
        pop  es
        pop  bp
        ret
