// This file is part of www.nand2tetris.org
// and the book "The Elements of Computing Systems"
// by Nisan and Schocken, MIT Press.
// File name: projects/4/Fill.asm

// Runs an infinite loop that listens to the keyboard input. 
// When a key is pressed (any key), the program blackens the screen,
// i.e. writes "black" in every pixel. When no key is pressed, 
// the screen should be cleared.

    //@numrows
    //M=256
    //@columns
    //M=512

(INICIO)
    @KBD
    D=M
    @PINTAR_TELA_DE_PRETO
    D;JNE
    @PINTAR_TELA_DE_BRANCO
    D;JEQ
    @INICIO
    0;JMP

(FIM)
    @FIM
    0;JMP

(PINTAR_TELA_DE_PRETO)
    @SCREEN
    D=A
    //@currentpos
   // M=1
   // (PINTA_1_CHAR)
     //   @currentpos
       //    M=1
        
    @INICIO
    0;JMP

(PINTAR_TELA_DE_BRANCO)
    @SCREEN
    D=A
    
    @currentpos
    M=D
        

    (PINTA)

        @currentpos
        D=M

        A=D+1
        D=A
        @atual
        M=D

        @atual
        D=M
        @currentpos
        M=D

        @32767
        D=A
        @atual
        A=M
        M=D
       
        @currentpos
        D=M
        @24575  // fim da memória da tela
        D=A-D
        @FIM
        D;JLT

//        @counter //**************
  //      D=M
        @PINTA
        D;JGE
        

    
    @INICIO
    0;JMP