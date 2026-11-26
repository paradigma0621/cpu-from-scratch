// This file is part of www.nand2tetris.org
// and the book "The Elements of Computing Systems"
// by Nisan and Schocken, MIT Press.
// File name: projects/4/Mult.asm

// Multiplies R0 and R1 and stores the result in R2.
// (R0, R1, R2 refer to RAM[0], RAM[1], and RAM[2], respectively.)
// The algorithm is based on repetitive addition.


//******************  Descomentar essas linhas abaixo - elas só estão comentadas para passar no teste automático do HDL **********************
//@181
//D=A
//@R0
//M=D

//******************  Descomentar essas linhas abaixo - elas só estão comentadas para passar no teste automático do HDL **********************
//@181
//D=A
//@R1
//M=D

@R2
M=0

(OBTEMVALORMAIOR)
@R0
D=M
@maior   // parte da hipótese que @R0 é o valor maior
M=D
@R1
D=M
@menor   // parte da hipótese que @R0 é o valor maior, logo @R1 é o menor
M=D

@R0
D=M
@R1
D=D-M
@JAHENCONTROUOMAIOR
D;JGE

@R1
D=M
@maior   // verificamos que @R1 é o maior
M=D
@R0
D=M
@menor   // verificamos que @R0 é o menor
M=D

(JAHENCONTROUOMAIOR)
// Até agora a RAM[16] guarda o maior
// Até agora a RAM[17] guarda o menor
    @ANDdoValor      // RAM 19
    M=1

    @maior      // RAM 16
    D=M
    @resultadoFinalIntermediario   //   RAM 20  
    M=0
    @resultadoDobroDoMultiplicando   // RAM 21
    M=D

(LOOP)
    @ANDdoValor            // RAM 19
    D=M
    @menor
    D=D&M
    @INCREMENTA_MULTIPLICADOR_E_REINICIA
    D;JEQ 
    @ANDdoValor           // RAM 19
    D=M
    @menor      // RAM 17
    D=M-D
    M=D
    @resultadoDobroDoMultiplicando   // RAM 21
    D=M
    @resultadoFinalIntermediario   //   RAM 20  
    M=D+M
    @resultadoDobroDoMultiplicando   // RAM 21
    D=M
    M=D+M
    D=M
    @ANDdoValor           // RAM 19
    D=M
    D=D+M
    M=D
    @menor
    D=M
    @FIM_COM_RESULTADO
    D;JEQ

    @LOOP
    0;JMP

(INCREMENTA_MULTIPLICADOR_E_REINICIA)
    @resultadoDobroDoMultiplicando  // RAM 21
    D=M
    M=D+M
    D=M
    @ANDdoValor
    D=M
    D=D+M
    M=D
    @menor
    D=M
    @FIM_COM_RESULTADO
    D;JEQ
    @LOOP
    0;JMP

(FIM_COM_RESULTADO)
    @resultadoFinalIntermediario   //   RAM 20  
    D=M
    @R2
    M=D
(FIM_FINAL)
    @FIM_FINAL
    0;JMP













