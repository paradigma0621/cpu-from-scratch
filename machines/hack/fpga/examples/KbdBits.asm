// Demo do simulador: mostra o código da tecla pressionada (KBD) como os
// 16 bits de uma barra no canto superior esquerdo (64 linhas de altura).
// Bit 0 = pixel mais à esquerda. Ex.: 'A' = 65 = 0000000001000001.
(LOOP)
    @KBD
    D=M
    @code
    M=D
    @SCREEN
    D=A
    @ptr
    M=D
    @64
    D=A
    @n
    M=D
(ROW)
    @code
    D=M
    @ptr
    A=M
    M=D
    @32
    D=A
    @ptr
    M=D+M
    @n
    MD=M-1
    @ROW
    D;JGT
    @LOOP
    0;JMP
