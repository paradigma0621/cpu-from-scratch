; Saltos e rótulos à frente: o tamanho de cada JMP depende de onde o rótulo
; vai cair, que depende do tamanho dos JMPs anteriores (várias passadas).
        cpu 8086
        org 100h

inicio:
        jmp fim                 ; longe: near
        jmp perto               ; perto: short
        jz perto
perto:
        mov cx, 10
.volta:
        dec cx
        jnz .volta              ; rótulo local para trás
        jmp .depois             ; rótulo local para frente
        nop
.depois:
        call sub1
        jmp meio

        times 100 nop
meio:
        jmp inicio              ; para trás, mais de 128 bytes: near
        jmp meio2               ; vira near só porque o bloco abaixo cresce
        times 120 nop
        jmp fim2                ; este é o que empurra meio2 para longe
        jmp fim2
meio2:
        ret

sub1:
        mov ax, [bx+campo]      ; deslocamento com rótulo à frente
        mov ax, [bx+zero]       ; equ à frente que vale 0: sem deslocamento
        mov dx, tabela          ; endereço à frente
        add ax, pequeno         ; imediato à frente (83h)
        add ax, grandao         ; imediato à frente (05h)
        ret

        times 200 db 0
fim:
        nop
fim2:
        int 20h

campo   equ 6
zero    equ campo - 6
pequeno equ 10
grandao equ 1000
tabela: dw 1, 2, 3, fim, $
