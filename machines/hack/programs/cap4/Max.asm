@323  // x
D=A
@x
M=D
D=M
@234  // y
D=A
@y
M=D      // D=M //comeca valendo max=y
@max
M=D
@x
D=M
@y
D=D-M
@diff
M=D
@PULA
D;JLT // if D < 0 jump
@x
D=M
@max
M=D
(PULA)
@max
D=M
@R0  // memória de valor 0 vai guarda o máximo entre x e y
M=D
(END)
@END
0;JMP 