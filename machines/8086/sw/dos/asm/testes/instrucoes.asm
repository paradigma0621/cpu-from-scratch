; Todas as formas de instrução que o ASM aceita; o NASM é a referência.
        cpu 8086
        bits 16
        org 100h

; ---- ALU: as 8 operações em todas as formas ----
        add ax, bx
        or  cl, dh
        adc si, [bx]
        sbb [bp+di+7], al
        and dx, [1234h]
        sub [si-300], cx
        xor ch, ch
        cmp al, 'a'
        add ax, 5
        add ax, 300
        add ax, -1
        or  ax, 0FFFFh
        and al, 0Fh
        sub bl, 200
        cmp bx, 7Fh
        cmp bx, 80h
        adc word [bx], 5
        sbb byte [di], 1
        add word [bp], 1000
        xor word [1000h], -2
        cmp byte [es:bx+si+1], 'z'

; ---- MOV ----
        mov ax, bx
        mov al, ah
        mov ax, [bx+si]
        mov [bx+di], dl
        mov al, [80h]
        mov ax, [2000h]
        mov [80h], al
        mov [2000h], ax
        mov cl, [80h]
        mov [3000h], bx
        mov ax, 1234h
        mov dl, 9
        mov sp, 0FFFEh
        mov byte [bx], 0
        mov word [bp+2], 1
        mov word [5000h], 0ABCDh
        mov es, ax
        mov ds, [bx]
        mov ax, cs
        mov [di], ss
        mov al, [es:di]
        mov es:[di], al
        mov ax, [ss:bp+4]
        mov ax, [bp]
        mov ax, [bp+0]
        mov ax, [bx+0]
        mov ax, [bx+127]
        mov ax, [bx+128]
        mov ax, [bx-128]
        mov ax, [bx-129]
        mov ax, [si+bx]
        mov ax, [di+bp+2]

; ---- INC/DEC, PUSH/POP, grupo 3, deslocamentos ----
        inc ax
        dec di
        inc al
        dec byte [bx]
        inc word [si+2]
        push ax
        push es
        push cs
        push word [bx]
        pop  bx
        pop  ds
        pop  word [di]
        not ax
        neg byte [bx]
        mul cl
        imul word [si]
        div bx
        idiv byte [bp-1]
        rol ax, 1
        ror al, cl
        rcl word [bx], 1
        rcr byte [si], cl
        shl dx, 1
        sal dx, cl
        shr bh, 1
        sar word [di+4], cl

; ---- TEST, XCHG, LEA, LES/LDS ----
        test ax, bx
        test bl, [si]
        test [si], bx
        test al, 1
        test ax, 8000h
        test bl, 80h
        test word [bx], 1
        xchg ax, bx
        xchg cx, ax
        xchg ax, ax
        xchg bx, cx
        xchg al, bl
        xchg [bx], ax
        xchg dl, [si]
        lea dx, [bx+si]
        lea si, [bp+di-6]
        lea di, [msg]
        les di, [bx]
        lds si, [es:2000h]

; ---- E/S, interrupções, sem operandos ----
        in al, 60h
        in ax, dx
        out 43h, al
        out dx, ax
        int 21h
        int 3
        int3
        into
        iret
        aam
        aad
        aam 16
        nop
        hlt
        cmc
        clc
        stc
        cli
        sti
        cld
        std
        cbw
        cwd
        wait
        pushf
        popf
        sahf
        lahf
        daa
        das
        aaa
        aas
        xlatb
        movsb
        movsw
        cmpsb
        cmpsw
        stosb
        stosw
        lodsb
        lodsw
        scasb
        scasw
        rep movsb
        repe cmpsb
        repne scasb
        lock inc word [bx]
        es lodsb

; ---- desvios ----
        ret
        ret 4
        retf
        retf 2
        call proc1
        call bx
        call [bx]
        call word [2000h]
        call far [bx]
        call 0F000h:1234h
        jmp bx
        jmp [di]
        jmp far [si]
        jmp 0F000h:0E05Bh
proc1:
        jmp short proc1
        jmp near proc1
        jz proc1
        loop proc1
        jcxz proc1
        ret

msg:    db "texto", 13, 10, '$'
