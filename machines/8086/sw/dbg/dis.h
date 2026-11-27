/* Desmontador 8086 (sem dependência de plataforma). O texto segue o formato
 * do ndisasm nas instruções documentadas (e é aceito pelo NASM e pelo ASM);
 * nas que só o 8086 tem, mostra o que o 8086 faz. */
#ifndef DIS_H
#define DIS_H

#define DIS_MAXTXT 64          /* tamanho do texto, com o 0 do fim */
#define DIS_SOBRE  1           /* CALL, INT, LOOP, REP: o "passar por cima" do debugger */

/* Desmonta a instrução (com os prefixos) que começa em end. le(e) devolve o
 * byte do endereço e (16 bits; o debugger lê da memória do programa).
 * Escreve o texto em txt e devolve quantos bytes a instrução ocupa.
 * Em *tipo (se não for nulo), DIS_SOBRE ou 0. */
int dis_instr(unsigned end, unsigned char (*le)(unsigned e), char *txt, int *tipo);

#endif
