/* Núcleo do assembler 8086 (sintaxe do NASM), independente da plataforma.
 * O mesmo código compila para o DOS (gcc-ia16, dos.c) e para o Linux (gcc,
 * host.c), onde é testado contra o NASM (tools/testa_asm.py). */
#ifndef ASM_H
#define ASM_H

/* Monta o fonte (len bytes; um Ctrl+Z, 1Ah, também encerra). Os bytes do
 * programa saem por asm_byte, só depois que os endereços se estabilizam, na
 * última passada. Devolve o número de erros; em *tam, os bytes gerados. */
int asm_monta(const char *fonte, unsigned len, unsigned *tam);

/* Fornecidas pela plataforma */
void asm_msg(const char *s);   /* escreve uma mensagem (sem quebra de linha) */
void asm_byte(int b);          /* um byte do programa montado */

/* Ganchos opcionais, chamados só na última passada (nulos se ninguém instalar).
 * O gerador do .MAP (sw/dbg/mapa.c) usa os dois. */
extern void (*asm_ao_simbolo)(const char *nome, unsigned valor, int constante);
extern void (*asm_ao_linha)(unsigned linha, unsigned endereco);   /* a linha gerou bytes */

#endif
