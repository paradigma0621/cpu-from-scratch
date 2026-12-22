/* O mesmo assembler (asm.c) compilado para o Linux, para testar contra o NASM.
 *   asmhost fonte.asm saida.com [saida.map]   (código de saída 1 se houve erro)
 * Com o terceiro nome, grava também o mapa do debugger (sw/dbg/mapa.c). */
#include <stdio.h>
#include <stdlib.h>
#include "asm.h"
#include "../../dbg/mapa.h"

static FILE *out, *mapa;

void asm_msg(const char *s)
{
    for (; *s; s++)
        if (*s != '\r')
            fputc(*s, stderr);
}

void asm_byte(int b) { fputc(b, out); }

static void escreve_mapa(const char *s) { fputs(s, mapa); }

int main(int argc, char **argv)
{
    static char fonte[1 << 20];
    FILE *f;
    size_t n;
    unsigned tam;
    int erros;
    if (argc != 3 && argc != 4) {
        fprintf(stderr, "uso: %s fonte.asm saida.com [saida.map]\n", argv[0]);
        return 2;
    }
    if (!(f = fopen(argv[1], "rb"))) { perror(argv[1]); return 2; }
    n = fread(fonte, 1, sizeof fonte, f);
    if (n == sizeof fonte && fgetc(f) != EOF) {
        fclose(f);
        fprintf(stderr, "%s: fonte maior que %u bytes\n", argv[1], (unsigned)sizeof fonte);
        return 2;
    }
    fclose(f);
    if (!(out = fopen(argv[2], "wb"))) { perror(argv[2]); return 2; }
    if (argc == 4) {
        if (!(mapa = fopen(argv[3], "wb"))) { perror(argv[3]); return 2; }
        mapa_liga(escreve_mapa, argv[1]);
    }
    erros = asm_monta(fonte, (unsigned)n, &tam);
    fclose(out);
    if (mapa)
        fclose(mapa);
    if (erros) {
        remove(argv[2]);
        if (mapa)
            remove(argv[3]);
        return 1;
    }
    return 0;
}
