/* O desmontador (dis.c) no Linux, para testar contra o ndisasm.
 *   dishost arquivo.com      (origem 100h)
 * Uma linha por instrução: endereço, bytes e o texto. */
#include <stdio.h>
#include "dis.h"

static unsigned char mem[65536];

static unsigned char le(unsigned e) { return mem[e & 0xFFFF]; }

int main(int argc, char **argv)
{
    FILE *f;
    unsigned n, e, fim, i;
    char txt[DIS_MAXTXT];
    if (argc != 2) {
        fprintf(stderr, "uso: %s arquivo.com\n", argv[0]);
        return 2;
    }
    if (!(f = fopen(argv[1], "rb"))) { perror(argv[1]); return 2; }
    n = (unsigned)fread(mem + 0x100, 1, 0xFF00, f);
    fclose(f);
    fim = 0x100 + n;
    for (e = 0x100; e < fim; ) {
        int tam = dis_instr(e, le, txt, 0);
        printf("%04X  ", e);
        for (i = 0; i < (unsigned)tam; i++)
            printf("%02X", mem[(e + i) & 0xFFFF]);
        printf("  %s\n", txt);
        e += (unsigned)tam;
    }
    return 0;
}
