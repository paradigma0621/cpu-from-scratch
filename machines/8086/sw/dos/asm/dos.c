/* =============================================================================
 *  ASM.COM: o assembler rodando no DOS 2.0.
 *
 *    A>asm fonte.asm [saida.com] [/m]
 *
 *  Lê o fonte inteiro para a memória, monta (asm.c) e grava o .COM. Sem o
 *  segundo nome, a saída é o nome do fonte com extensão .COM. Com /m, grava
 *  também o mapa para o debugger (nome da saída com .MAP; o formato está em
 *  sw/dbg/mapa.c, que gera o arquivo). As mensagens vão
 *  para a saída padrão (handle 1), então "asm x.asm > erros.txt" funciona.
 *  O código de saída (ERRORLEVEL) é 0 se montou, 1 se houve erro e 2 se não
 *  conseguiu ler ou gravar os arquivos.
 *
 *  Só usa funções do DOS 2.0: 3Ch criar, 3Dh abrir, 3Eh fechar, 3Fh ler,
 *  40h gravar, 41h apagar.
 * ============================================================================= */
#include "asm.h"
#include "../../dbg/mapa.h"

#define MAXFONTE 24576u            /* bytes do fonte (o .COM é um segmento só) */

static char fonte[MAXFONTE];
static unsigned char buf[512];     /* saída, gravada em blocos */
static unsigned nbuf;
static int hsaida = -1, falhou;
static char mbuf[256];            /* o .MAP, também em blocos */
static unsigned nmbuf;
static int hmapa = -1;

/* o gcc pode gerar chamadas a estas duas mesmo sem biblioteca C */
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

/* ---- INT 21h ------------------------------------------------------------------ */
struct regs { unsigned ax, bx, cx, dx; };

/* chama o DOS; devolve 1 se ele sinalizou erro (CF = 1) */
static int int21(struct regs *r)
{
    unsigned ax = r->ax, bx = r->bx, cx = r->cx, dx = r->dx, cf;
    __asm__ volatile ("int $0x21\n\tsbb %%si, %%si"
                      : "+a"(ax), "+b"(bx), "+c"(cx), "+d"(dx), "=S"(cf)
                      :
                      : "cc", "memory");
    r->ax = ax; r->bx = bx; r->cx = cx; r->dx = dx;
    return cf != 0;
}

static int dos_grava(int h, const void *b, unsigned n)   /* 40h */
{
    struct regs r;
    r.ax = 0x4000; r.bx = (unsigned)h; r.cx = n; r.dx = (unsigned)b;
    if (int21(&r) || r.ax != n)
        return -1;
    return 0;
}

static int dos_abre(const char *nome)                    /* 3Dh, só leitura */
{
    struct regs r;
    r.ax = 0x3D00; r.bx = 0; r.cx = 0; r.dx = (unsigned)nome;
    return int21(&r) ? -1 : (int)r.ax;
}

static int dos_cria(const char *nome)                    /* 3Ch, atributo normal */
{
    struct regs r;
    r.ax = 0x3C00; r.bx = 0; r.cx = 0; r.dx = (unsigned)nome;
    return int21(&r) ? -1 : (int)r.ax;
}

static int dos_le(int h, void *b, unsigned n)            /* 3Fh */
{
    struct regs r;
    r.ax = 0x3F00; r.bx = (unsigned)h; r.cx = n; r.dx = (unsigned)b;
    return int21(&r) ? -1 : (int)r.ax;
}

static void dos_fecha(int h)                             /* 3Eh */
{
    struct regs r;
    r.ax = 0x3E00; r.bx = (unsigned)h; r.cx = 0; r.dx = 0;
    int21(&r);
}

static void dos_apaga(const char *nome)                  /* 41h */
{
    struct regs r;
    r.ax = 0x4100; r.bx = 0; r.cx = 0; r.dx = (unsigned)nome;
    int21(&r);
}

/* ---- ganchos do núcleo ---------------------------------------------------------- */
static unsigned tam_str(const char *s) { unsigned n = 0; while (s[n]) n++; return n; }

void asm_msg(const char *s) { dos_grava(1, s, tam_str(s)); }

static void descarrega(void)
{
    if (nbuf && hsaida >= 0 && dos_grava(hsaida, buf, nbuf))
        falhou = 1;
    nbuf = 0;
}

void asm_byte(int b)
{
    buf[nbuf++] = (unsigned char)b;
    if (nbuf == sizeof buf)
        descarrega();
}

static void descarrega_mapa(void)
{
    if (nmbuf && hmapa >= 0 && dos_grava(hmapa, mbuf, nmbuf))
        falhou = 1;
    nmbuf = 0;
}

static void escreve_mapa(const char *s)
{
    while (*s) {
        mbuf[nmbuf++] = *s++;
        if (nmbuf == sizeof mbuf)
            descarrega_mapa();
    }
}

static void msg_num(unsigned n)
{
    char b[6];
    int i = 5;
    b[5] = 0;
    do { b[--i] = (char)('0' + n % 10); n /= 10; } while (n && i > 0);
    asm_msg(b + i);
}

/* ---- linha de comando ----------------------------------------------------------- */
/* copia a próxima palavra de *s para d (até 63 caracteres) */
static void palavra(const char **s, char *d)
{
    int n = 0;
    while (**s == ' ' || **s == '\t') (*s)++;
    while (**s && **s != ' ' && **s != '\t' && **s != '\r') {
        if (n < 63) d[n++] = **s;
        (*s)++;
    }
    d[n] = 0;
}

/* troca (ou põe) a extensão de nome por ext (3 letras) */
static void nome_ext(const char *nome, const char *ext, char *d)
{
    int i, ponto = -1;
    for (i = 0; nome[i] && i < 59; i++) {
        d[i] = nome[i];
        if (nome[i] == '.') ponto = i;
        if (nome[i] == '\\' || nome[i] == ':') ponto = -1;
    }
    if (ponto >= 0) i = ponto;
    d[i++] = '.'; d[i++] = ext[0]; d[i++] = ext[1]; d[i++] = ext[2]; d[i] = 0;
}

static int mesmo_nome(const char *a, const char *b)
{
    for (;; a++, b++) {
        int x = (*a >= 'a' && *a <= 'z') ? *a - 32 : *a;
        int y = (*b >= 'a' && *b <= 'z') ? *b - 32 : *b;
        if (x != y) return 0;
        if (!x) return 1;
    }
}

int main(void)
{
    /* a linha de comando fica no PSP (DS:0080h = tamanho, 0081h = texto) */
    char cmd[128], entrada[64], saida[64], mapa[64], w[64];
    const unsigned char *psp = (const unsigned char *)0x80;
    const char *s = cmd;
    unsigned i, n, tam;
    int h, erros, lidos, com_mapa = 0;

    n = psp[0];
    for (i = 0; i < n && i < sizeof cmd - 1; i++)
        cmd[i] = (char)psp[1 + i];
    cmd[i] = 0;
    entrada[0] = saida[0] = 0;
    for (;;) {                                    /* nomes e a opção /m */
        palavra(&s, w);
        if (!w[0])
            break;
        if ((w[0] == '/' || w[0] == '-') && (w[1] == 'm' || w[1] == 'M') && !w[2])
            com_mapa = 1;
        else if (!entrada[0])
            for (i = 0; (entrada[i] = w[i]) != 0; i++) ;
        else if (!saida[0])
            for (i = 0; (saida[i] = w[i]) != 0; i++) ;
        else {
            asm_msg("parametros demais\r\n");
            return 2;
        }
    }
    if (!entrada[0]) {
        asm_msg("ASM: assembler 8086 (sintaxe NASM) para .COM\r\n"
                "uso: ASM fonte.asm [saida.com] [/m]\r\n"
                "     /m  grava tambem o mapa (.MAP) para o debugger\r\n");
        return 2;
    }
    if (!saida[0])
        nome_ext(entrada, "COM", saida);
    nome_ext(saida, "MAP", mapa);
    if (mesmo_nome(entrada, saida)) {
        asm_msg("a saida teria o mesmo nome do fonte\r\n");
        return 2;
    }

    h = dos_abre(entrada);
    if (h < 0) {
        asm_msg("nao consegui abrir ");
        asm_msg(entrada);
        asm_msg("\r\n");
        return 2;
    }
    lidos = dos_le(h, fonte, MAXFONTE);
    if (lidos == (int)MAXFONTE) {                 /* sobrou algo? */
        char c;
        if (dos_le(h, &c, 1) > 0) {
            dos_fecha(h);
            asm_msg("fonte grande demais (maximo 24576 bytes)\r\n");
            return 2;
        }
    }
    dos_fecha(h);
    if (lidos < 0) {
        asm_msg("erro ao ler o fonte\r\n");
        return 2;
    }

    hsaida = dos_cria(saida);
    if (hsaida < 0) {
        asm_msg("nao consegui criar ");
        asm_msg(saida);
        asm_msg("\r\n");
        return 2;
    }
    if (com_mapa) {
        hmapa = dos_cria(mapa);
        if (hmapa < 0) {
            dos_fecha(hsaida);
            dos_apaga(saida);
            asm_msg("nao consegui criar ");
            asm_msg(mapa);
            asm_msg("\r\n");
            return 2;
        }
        mapa_liga(escreve_mapa, entrada);
    }
    erros = asm_monta(fonte, (unsigned)lidos, &tam);
    descarrega();
    dos_fecha(hsaida);
    if (com_mapa) {
        descarrega_mapa();
        dos_fecha(hmapa);
    }
    if (erros || falhou) {
        dos_apaga(saida);
        if (com_mapa)
            dos_apaga(mapa);
        if (falhou) {
            asm_msg("erro ao gravar (disco cheio?)\r\n");
            return 2;
        }
        msg_num((unsigned)erros);
        asm_msg(erros == 1 ? " erro\r\n" : " erros\r\n");
        return 1;
    }
    asm_msg(saida);
    asm_msg(": ");
    msg_num(tam);
    asm_msg(" bytes\r\n");
    if (com_mapa) {
        asm_msg(mapa);
        asm_msg(": mapa para o debugger\r\n");
    }
    return 0;
}
