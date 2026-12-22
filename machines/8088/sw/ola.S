# Teste mínimo do Computer8086 no simulador oficial: calcula 6 x 7 com MUL
# e envia o resultado (42 = '*') pela serial; depois para (HLT).
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix
        .text
        mov  al, 6
        mov  bl, 7
        mul  bl                 # AX = 42
        mov  dx, 0x3F8
        out  dx, al             # envia '*'
        hlt
