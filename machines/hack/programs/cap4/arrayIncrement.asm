// Proposta de exercício do slide 117 do "lecture 4.pdf"
@123  // endereço à partir de onde começa o array[5]
D=A-1
@arr     //endereço onde fica o inicio do ponteiro, vai valer ..... addr = @16
M=D
@4    // i <=(4+1)
D=A
@loopcounter        // addr = @18
M=D
@i    // addr = @17
M=0
(INICIOINCREMENTACAO)
@i
D=M
@FIM
D;JLT   // if (D<0) jump FIM
    @i
    D=M
    M=D+1
    @loopcounter
    D=M
    M=D-1
    //Parte que acessa o index do array e o incrementa
    @i
    D=M
    @arr
   // A=M       // grava nos endereços de array à partir de @arr
    //A=D+A      // daria pra fazer A=D+M?
    A=D+M      // daria pra fazer A=D+M? R: SIM

    //D=M
    //D=D+1
    D=M+1       // Dá pra encurar as 2 linhas acima e fazer assim
    
    M=D
    @loopcounter
    D=M
    @INICIOINCREMENTACAO
    D;JGE
@FIM
(FIM)
    0;JMP
