/* =============================================================================
 *  DIS.COM: o desmontador (dis.c) no DOS 2.0.
 *
 *    A>dis hello.com
 *    0100  BA2A01  mov dx,0x12a
 *    ...
 *
 *  Lê o .COM (até 32000 bytes) e escreve uma linha por instrução na saída padrão
 *  (então "dis x.com > x.lst" funciona): endereço, bytes e o texto, como o
 *  dishost.c no Linux.
 * ============================================================================= */
#include "dis.h"

#define MAXCOM 32000u             /* o gcc-ia16 não aceita vetor maior que 32767 */

static unsigned char prog[MAXCOM];
static unsigned tam_prog;

void *memset(void *d, int c, unsigned n)
{
    unsigned char *q = d;
    while (n--) *q++ = (unsigned char)c;
    return d;
}
void *memcpy(void *d, const void *s, unsigned n)
{
    unsigned char *q = d;
    const unsigned char *r = s;
    while (n--) *q++ = *r++;
    return d;
}

struct regs { unsigned ax, bx, cx, dx; };

static int int21(struct regs *r)                         /* 1 se CF = 1 */
{
    unsigned ax = r->ax, bx = r->bx, cx = r->cx, dx = r->dx, cf;
    __asm__ volatile ("int $0x21\n\tsbb %%si, %%si"
                      : "+a"(ax), "+b"(bx), "+c"(cx), "+d"(dx), "=S"(cf)
                      :
                      : "cc", "memory");
    r->ax = ax; r->bx = bx; r->cx = cx; r->dx = dx;
    return cf != 0;
}

static unsigned tam_str(const char *s) { unsigned n = 0; while (s[n]) n++; return n; }

static void escreve(const char *s)                       /* 40h, saída padrão */
{
    struct regs r;
    r.ax = 0x4000; r.bx = 1; r.cx = tam_str(s); r.dx = (unsigned)s;
    int21(&r);
}

/* o programa fica num buffer, mas os endereços são os do .COM (100h em diante) */
static unsigned char le(unsigned e)
{
    unsigned i = (e - 0x100) & 0xFFFF;
    return i < tam_prog ? prog[i] : 0;
}

static char *hex2(char *q, unsigned v)
{
    *q++ = "0123456789ABCDEF"[(v >> 4) & 15];
    *q++ = "0123456789ABCDEF"[v & 15];
    return q;
}

int main(void)
{
    const unsigned char *psp = (const unsigned char *)0x80;
    char nome[64], linha[100], txt[DIS_MAXTXT], *q;
    unsigned i, n, e;
    struct regs r;
    int h;

    n = psp[0];
    for (i = 0; i < n && (psp[1 + i] == ' ' || psp[1 + i] == '\t'); i++) ;
    for (q = nome; i < n && psp[1 + i] != ' ' && psp[1 + i] != '\r' && q < nome + 63; i++)
        *q++ = (char)psp[1 + i];
    *q = 0;
    if (!nome[0]) {
        escreve("DIS: desmontador 8086\r\nuso: DIS programa.com\r\n");
        return 2;
    }
    r.ax = 0x3D00; r.bx = 0; r.cx = 0; r.dx = (unsigned)nome;      /* abrir */
    if (int21(&r)) {
        escreve("nao consegui abrir ");
        escreve(nome);
        escreve("\r\n");
        return 2;
    }
    h = (int)r.ax;
    r.ax = 0x3F00; r.bx = (unsigned)h; r.cx = MAXCOM; r.dx = (unsigned)prog;
    if (int21(&r)) {
        escreve("erro ao ler\r\n");
        return 2;
    }
    tam_prog = r.ax;
    r.ax = 0x3E00; r.bx = (unsigned)h;
    int21(&r);

    for (e = 0x100; e - 0x100 < tam_prog; ) {
        int tam = dis_instr(e, le, txt, 0), k;
        q = linha;
        q = hex2(q, e >> 8);
        q = hex2(q, e);
        *q++ = ' ';
        *q++ = ' ';
        for (k = 0; k < tam; k++)
            q = hex2(q, le(e + (unsigned)k));
        *q++ = ' ';
        *q++ = ' ';
        for (k = 0; txt[k]; k++)
            *q++ = txt[k];
        *q++ = '\r';
        *q++ = '\n';
        *q = 0;
        escreve(linha);
        e += (unsigned)tam;
    }
    return 0;
}
