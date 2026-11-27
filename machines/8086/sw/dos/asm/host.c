/* O mesmo assembler (asm.c) compilado para o Linux, para testar contra o NASM.
 *   asmhost fonte.asm saida.com     (código de saída 1 se houve erro) */
#include <stdio.h>
#include <stdlib.h>
#include "asm.h"

static FILE *out;

void asm_msg(const char *s)
{
    for (; *s; s++)
        if (*s != '\r')
            fputc(*s, stderr);
}

void asm_byte(int b) { fputc(b, out); }

int main(int argc, char **argv)
{
    static char fonte[65536];
    FILE *f;
    size_t n;
    unsigned tam;
    int erros;
    if (argc != 3) {
        fprintf(stderr, "uso: %s fonte.asm saida.com\n", argv[0]);
        return 2;
    }
    if (!(f = fopen(argv[1], "rb"))) { perror(argv[1]); return 2; }
    n = fread(fonte, 1, sizeof fonte, f);
    fclose(f);
    if (!(out = fopen(argv[2], "wb"))) { perror(argv[2]); return 2; }
    erros = asm_monta(fonte, (unsigned)n, &tam);
    fclose(out);
    if (erros) {
        remove(argv[2]);
        return 1;
    }
    return 0;
}
