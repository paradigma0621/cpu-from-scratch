// Mostra uma imagem diferente na tela para cada tecla pressionada.
//
//   letras, números, símbolos e setas -> o desenho da tecla, com 256x256 pixels
//   Enter -> tela preta          F1 -> xadrez
//   Esc   -> tela branca         F2 -> faixas horizontais
//   Backspace -> inverte         F3 -> faixas verticais
//                                F4 -> moldura (também é a tela inicial)
//
// A imagem fica na tela depois que a tecla é solta.
//
// Este arquivo é juntado com o fonte.asm (gerado de fonte.txt), que copia os
// desenhos para a RAM a partir do endereço 1024: 4 palavras por tecla, 2 linhas
// de 8 pixels em cada palavra (linha par nos bits 0..7, ímpar nos bits 8..15).

    @CARREGA_FONTE
    0;JMP
(FONTE_OK)
    @ultima
    M=0
    @MOLDURA
    0;JMP

// ---- Laço principal: espera uma tecla diferente da última -----------------
(LACO)
    @KBD
    D=M
    @tecla
    M=D
    @ultima
    D=D-M
    @LACO
    D;JEQ
    @tecla
    D=M
    @ultima
    M=D
    @LACO
    D;JEQ               // só soltou a tecla

    @127
    D=D-A
    @ESPECIAL
    D;JGE
    @95                 // D = tecla - 127  ->  tecla - 32
    D=D+A
    @LACO
    D;JLT
    @LETRA
    0;JMP

(ESPECIAL)              // aqui D = tecla - 127
    D=D-1
    @LACO
    D;JLT
    @PRETO              // 128 Enter
    D;JEQ
    D=D-1
    @INVERTE            // 129 Backspace
    D;JEQ
    @4
    D=D-A
    @SETA               // 130..133 setas
    D;JLE
    @7
    D=D-A
    @BRANCO             // 140 Esc
    D;JEQ
    D=D-1
    @XADREZ             // 141 F1
    D;JEQ
    D=D-1
    @HORIZONTAIS        // 142 F2
    D;JEQ
    D=D-1
    @VERTICAIS          // 143 F3
    D;JEQ
    D=D-1
    @MOLDURA            // 144 F4
    D;JEQ
    @LACO               // outras teclas não mudam a imagem
    0;JMP

// ---- Padrões: escolhem os parâmetros de PREENCHE ----------------------------
(PRETO)
    @par
    M=-1
    @impar
    M=-1
    @troca
    M=0
    @PREENCHE_E_VOLTA
    0;JMP
(BRANCO)
    @par
    M=0
    @impar
    M=0
    @troca
    M=0
    @PREENCHE_E_VOLTA
    0;JMP
(XADREZ)
    @par
    M=-1
    @impar
    M=0
    @troca
    M=1
    @PREENCHE_E_VOLTA
    0;JMP
(HORIZONTAIS)
    @par
    M=-1
    @impar
    M=-1
    @troca
    M=1
    @PREENCHE_E_VOLTA
    0;JMP
(VERTICAIS)
    @par
    M=-1
    @impar
    M=0
    @troca
    M=0
(PREENCHE_E_VOLTA)
    @LACO
    D=A
    @volta
    M=D

// ---- PREENCHE: pinta a tela em colunas de 32 pixels, alternando os valores
// 'par' e 'impar'. Com troca=1, os dois são invertidos a cada 32 linhas.
// Retorna para o endereço guardado em 'volta'.
(PREENCHE)
    @SCREEN
    D=A
    @dst
    M=D
    @8                  // 8 faixas de 32 linhas
    D=A
    @faixas
    M=D
(P_FAIXA)
    @256                // 32 linhas x 8 grupos de 4 palavras
    D=A
    @n
    M=D
(P_GRUPO)
    @par
    D=M
    @dst
    M=M+1
    A=M-1
    M=D
    @dst
    M=M+1
    A=M-1
    M=D
    @impar
    D=M
    @dst
    M=M+1
    A=M-1
    M=D
    @dst
    M=M+1
    A=M-1
    M=D
    @n
    MD=M-1
    @P_GRUPO
    D;JGT
    @troca
    D=M
    @P_SEM_TROCA
    D;JEQ
    @par
    M=!M
    @impar
    M=!M
(P_SEM_TROCA)
    @faixas
    MD=M-1
    @P_FAIXA
    D;JGT
    @volta
    A=M
    0;JMP

// ---- INVERTE: troca preto por branco na tela inteira ------------------------
(INVERTE)
    @SCREEN
    D=A
    @dst
    M=D
(I_PALAVRA)
    @dst
    M=M+1
    A=M-1
    M=!M
    @dst
    D=M
    @24576              // fim da tela
    D=D-A
    @I_PALAVRA
    D;JLT
    @LACO
    0;JMP

// ---- MOLDURA: tela preta com o miolo branco (margem de 16 pixels) -----------
(MOLDURA)
    @par
    M=-1
    @impar
    M=-1
    @troca
    M=0
    @M_MIOLO
    D=A
    @volta
    M=D
    @PREENCHE
    0;JMP
(M_MIOLO)
    @16897              // SCREEN + 16 linhas x 32 + 1 palavra
    D=A
    @dst
    M=D
    @224
    D=A
    @linhas
    M=D
(M_LINHA)
    @30
    D=A
    @n
    M=D
(M_PALAVRA)
    @dst
    M=M+1
    A=M-1
    M=0
    @n
    MD=M-1
    @M_PALAVRA
    D;JGT
    @2
    D=A
    @dst
    M=D+M
    @linhas
    MD=M-1
    @M_LINHA
    D;JGT
    @LACO
    0;JMP

// ---- LETRA: desenha a tecla ampliada 32 vezes ---------------------------------
(SETA)                  // aqui D = tecla - 133
    @101                // -> tecla - 32
    D=D+A
(LETRA)                 // aqui D = tecla - 32
    @glifo
    M=D
    D=D+M
    M=D
    D=D+M               // D = 4 * (tecla - 32)
    @1024
    D=D+A
    @glifo
    M=D

    @par                // limpa a tela
    M=0
    @impar
    M=0
    @troca
    M=0
    @L_DESENHA
    D=A
    @volta
    M=D
    @PREENCHE
    0;JMP

(L_DESENHA)
    @16392              // SCREEN + 8 palavras: centraliza os 256 pixels
    D=A
    @dst
    M=D
    @4
    D=A
    @palavras
    M=D
(L_PALAVRA)
    @glifo
    M=M+1
    A=M-1
    D=M
    @desenho
    M=D
    @mascara
    M=1
(L_LINHA)
    @8
    D=A
    @colunas
    M=D
(L_COLUNA)              // cor = -1 se o bit da máscara está ligado, senão 0
    @desenho
    D=M
    @mascara
    D=D&M
    @L_COR
    D;JEQ
    D=-1
(L_COR)
    @cor
    M=D
    @32
    D=A
    @n
    M=D
(L_BLOCO)               // quadrado de 32x32 pixels
    @cor
    D=M
    @dst
    A=M
    M=D
    A=A+1
    M=D
    @32
    D=A
    @dst
    M=D+M
    @n
    MD=M-1
    @L_BLOCO
    D;JGT
    @1022               // volta 32 linhas e avança 2 palavras
    D=A
    @dst
    M=M-D
    @mascara            // próximo bit (depois do bit 15, a máscara vira 0)
    D=M
    M=D+M
    @colunas
    MD=M-1
    @L_COLUNA
    D;JGT
    @1008               // próxima linha do desenho: 32 linhas abaixo, 16 palavras atrás
    D=A
    @dst
    M=D+M
    @mascara
    D=M
    @L_LINHA
    D;JNE
    @palavras
    MD=M-1
    @L_PALAVRA
    D;JGT
    @LACO
    0;JMP

