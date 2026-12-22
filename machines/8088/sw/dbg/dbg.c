/* =============================================================================
 *  DBG.COM: depurador para os .COM do ASM, no DOS 2.0.
 *
 *    A>dbg programa.com [argumentos]
 *
 *  Carrega o programa num segmento próprio (com um PSP feito pela INT 21h/26h
 *  e os argumentos na linha de comando dele), lê o programa.MAP do ASM
 *  (rótulos e linhas) e o fonte que o mapa indica, e mostra a linha do fonte a
 *  cada parada. Números em hexa, como no DEBUG; #n é a linha n do fonte.
 *
 *    t [n]          n passos (INT 1). Em INT n, passa por cima.
 *    p              um passo, passando por cima de CALL, INT, LOOP e REP
 *    g [end]        roda até um breakpoint, até end ou até o fim
 *    b [end]        põe um breakpoint (INT 3) em end; sem nada, lista
 *    bc [n]         tira o breakpoint n (sem n, todos)
 *    u [end] [n]    desmonta n instruções (8)       d [end] [n]   mostra memória
 *    r [reg valor]  mostra ou muda um registrador   l [args]      carrega de novo
 *    q              sai                              ?             ajuda
 *  end: número, rótulo, registrador, #linha, somas (inicio+3) e seg:off.
 *
 *  As trocas de contexto e os ganchos de interrupção estão em dbgasm.S; o
 *  desmontador é o dis.c. Ver LEIAME.md.
 * ============================================================================= */
#include "dis.h"

/* ---- dbgasm.S ----------------------------------------------------------------- */
enum { AX, BX, CX, DX, SI, DI, BP, SP, DS, ES, SS, CS, IP, FL, NREGS };
extern unsigned prog_regs[NREGS];
extern unsigned prog_codigo;
unsigned vai(void);
void instala(void);
void desinstala(void);
unsigned lb(unsigned seg, unsigned off);
unsigned lw(unsigned seg, unsigned off);
void eb(unsigned seg, unsigned off, unsigned v);
void ew(unsigned seg, unsigned off, unsigned v);
unsigned meu_seg(void);
unsigned indexa(unsigned seg, unsigned ini, unsigned fim, unsigned idx, unsigned max);
int dos_le_far(int h, unsigned seg, unsigned off, unsigned n);
void dos_dta(unsigned seg, unsigned off);
int dos_redim(unsigned seg, unsigned paragrafos);
void fim_term(void);

#define TF 0x0100

/* bloco de informações (fonte e tabelas), num segmento próprio */
#define TXT_MAX  0x8000u               /* o fonte: 0000h-7FFFh */
#define IDX      0x8000u               /* início de cada linha: 8000h-9FFFh */
#define IDX_MAX  4096u
#define LTAB     0xA000u               /* (endereço, linha) do .MAP: A000h-DFFFh */
#define LTAB_MAX 4096u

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

/* ---- DOS (segmento do DBG) ------------------------------------------------------ */
struct regs { unsigned ax, bx, cx, dx; };

static int int21(struct regs *r)                          /* 1 se CF = 1 */
{
    unsigned ax = r->ax, bx = r->bx, cx = r->cx, dx = r->dx, cf;
    __asm__ volatile ("int $0x21\n\tsbb %%si, %%si"
                      : "+a"(ax), "+b"(bx), "+c"(cx), "+d"(dx), "=S"(cf)
                      :
                      : "cc", "memory");
    r->ax = ax; r->bx = bx; r->cx = cx; r->dx = dx;
    return cf != 0;
}

static int dos(unsigned ax, unsigned bx, unsigned cx, unsigned dx, unsigned *res)
{
    struct regs r;
    int cf;
    r.ax = ax; r.bx = bx; r.cx = cx; r.dx = dx;
    cf = int21(&r);
    if (res) *res = r.ax;
    return cf ? -1 : 0;
}

static int abre(const char *nome) { unsigned h; return dos(0x3D00, 0, 0, (unsigned)nome, &h) ? -1 : (int)h; }
static void fecha(int h) { dos(0x3E00, (unsigned)h, 0, 0, 0); }
static int le(int h, void *b, unsigned n) { unsigned r; return dos(0x3F00, (unsigned)h, n, (unsigned)b, &r) ? -1 : (int)r; }

/* ---- saída (uma chamada ao DOS por linha) ----------------------------------------- */
static char ob[200];
static unsigned nob;

static void descarrega(void)
{
    if (nob)
        dos(0x4000, 1, nob, (unsigned)ob, 0);
    nob = 0;
}
static void sc(int c)
{
    ob[nob++] = (char)c;
    if (c == '\n' || nob == sizeof ob)
        descarrega();
}
static void ss(const char *s) { while (*s) sc(*s++); }
static void nl(void) { ss("\r\n"); }
static void h2(unsigned v) { sc("0123456789ABCDEF"[(v >> 4) & 15]); sc("0123456789ABCDEF"[v & 15]); }
static void h4(unsigned v) { h2(v >> 8); h2(v); }
static void dec(unsigned v)
{
    char t[6];
    int n = 0;
    do { t[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (n) sc(t[--n]);
}
static void erro(const char *m) { ss("erro: "); ss(m); nl(); }

/* ---- estado ------------------------------------------------------------------------ */
static unsigned psp, filho, info;          /* segmentos */
static char nome_prog[64], nome_fonte[64], args[128];
static int terminou = 1;
static unsigned tam_prog, nlin_fonte, nlin_mapa;

struct simb { char nome[20]; unsigned val; unsigned char constante; };
#define MAXSIMB 256
static struct simb simb[MAXSIMB];
static int nsimb;

struct bp { unsigned seg, off; unsigned char orig, usado; };
#define MAXBP 8
static struct bp bps[MAXBP + 1];           /* o último é o temporário (p, g end) */

static unsigned u_seg, u_off, d_seg, d_off;

/* ---- texto ----------------------------------------------------------------------- */
static int minusc(int c) { return (c >= 'A' && c <= 'Z') ? c + 32 : c; }
static int eh_id0(int c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '.' ||
           c == '?' || c == '@';
}
static int eh_dig(int c) { return c >= '0' && c <= '9'; }
static int eh_hex(int c) { c = minusc(c); return eh_dig(c) || (c >= 'a' && c <= 'f'); }
static int igual(const char *a, const char *b)
{
    while (*a && minusc(*a) == minusc(*b)) { a++; b++; }
    return !*a && !*b;
}
static void copia(char *d, const char *s, int max)
{
    while (*s && --max > 0) *d++ = *s++;
    *d = 0;
}

/* troca a extensão (ou põe) */
static void com_ext(char *d, const char *nome, const char *ext)
{
    int i, ponto = -1;
    for (i = 0; nome[i] && i < 58; i++) {
        d[i] = nome[i];
        if (nome[i] == '.') ponto = i;
        if (nome[i] == '\\' || nome[i] == ':') ponto = -1;
    }
    if (ponto >= 0) i = ponto;
    d[i++] = '.';
    while (*ext) d[i++] = *ext++;
    d[i] = 0;
}

/* ---- símbolos e linhas ------------------------------------------------------------- */
static const char *rotulo_em(unsigned v)
{
    int i;
    for (i = 0; i < nsimb; i++)
        if (!simb[i].constante && simb[i].val == v)
            return simb[i].nome;
    return 0;
}

static int acha_simb(const char *n, unsigned *v)
{
    int i;
    for (i = 0; i < nsimb; i++)
        if (igual(simb[i].nome, n)) {
            *v = simb[i].val;
            return 1;
        }
    return 0;
}

/* linha do fonte que começa exatamente em end (0 se nenhuma); a tabela do .MAP
 * está em ordem de endereço */
static unsigned linha_em(unsigned end)
{
    unsigned a = 0, b = nlin_mapa;
    if (!info) return 0;
    while (a < b) {
        unsigned m = (a + b) / 2, e = lw(info, LTAB + 4 * m);
        if (e == end) {
            while (m > 0 && lw(info, LTAB + 4 * (m - 1)) == end) m--;
            return lw(info, LTAB + 4 * m + 2);
        }
        if (e < end) a = m + 1; else b = m;
    }
    return 0;
}

/* endereço da 1a linha com código a partir da linha n */
static int end_da_linha(unsigned n, unsigned *end)
{
    unsigned i, melhor = 0xFFFF;
    int achou = 0;
    for (i = 0; i < nlin_mapa; i++) {
        unsigned l = lw(info, LTAB + 4 * i + 2);
        if (l >= n && l < melhor) {
            melhor = l;
            *end = lw(info, LTAB + 4 * i);
            achou = 1;
        }
    }
    return achou;
}

static void mostra_fonte(unsigned n)
{
    unsigned o, k;
    if (!info || n == 0 || n > nlin_fonte) return;
    o = lw(info, IDX + 2 * (n - 1));
    ss("  ");
    if (n < 1000) sc(' ');
    if (n < 100) sc(' ');
    if (n < 10) sc(' ');
    dec(n);
    ss("| ");
    for (k = 0; k < 70 && o + k < TXT_MAX; k++) {
        int c = (int)lb(info, o + k);
        if (c == '\r' || c == '\n' || c == 0x1A) break;
        sc(c == '\t' ? ' ' : c);
    }
    nl();
}

/* ---- carregar ------------------------------------------------------------------------ */
static unsigned hexval(const char *s, int n)
{
    unsigned v = 0;
    while (n-- > 0 && eh_hex(*s)) {
        int c = minusc(*s++);
        v = v * 16 + (unsigned)(eh_dig(c) ? c - '0' : c - 'a' + 10);
    }
    return v;
}

static void linha_mapa(const char *l)
{
    static const char ref[] = "a partir de ";
    if (l[0] == ';') {                                    /* o nome do fonte */
        const char *q;
        for (q = l; *q; q++) {
            const char *a = q, *b = ref;
            while (*b && *a == *b) { a++; b++; }
            if (!*b) { copia(nome_fonte, a, sizeof nome_fonte); return; }
        }
        return;
    }
    if ((l[0] == 'S' || l[0] == 'E') && l[1] == ' ' && l[6] == ' ' && nsimb < MAXSIMB) {
        simb[nsimb].val = hexval(l + 2, 4);
        simb[nsimb].constante = l[0] == 'E';
        copia(simb[nsimb].nome, l + 7, sizeof simb[nsimb].nome);
        nsimb++;
    } else if (l[0] == 'L' && l[1] == ' ' && l[6] == ' ' && info && nlin_mapa < LTAB_MAX) {
        unsigned n = 0;
        const char *q = l + 7;
        while (eh_dig(*q)) n = n * 10 + (unsigned)(*q++ - '0');
        ew(info, LTAB + 4 * nlin_mapa, hexval(l + 2, 4));
        ew(info, LTAB + 4 * nlin_mapa + 2, n);
        nlin_mapa++;
    }
}

static void le_mapa(void)
{
    char nome[64], buf[128], l[90];
    int h, n, i, k = 0;
    nsimb = 0;
    nlin_mapa = 0;
    nome_fonte[0] = 0;
    com_ext(nome, nome_prog, "MAP");
    if ((h = abre(nome)) < 0) {
        ss("(sem ");
        ss(nome);
        ss(": sem rotulos nem fonte)");
        nl();
        return;
    }
    while ((n = le(h, buf, sizeof buf)) > 0)
        for (i = 0; i < n; i++) {
            if (buf[i] == '\n' || buf[i] == '\r') {
                l[k] = 0;
                if (k) linha_mapa(l);
                k = 0;
            } else if (k < (int)sizeof l - 1)
                l[k++] = buf[i];
        }
    l[k] = 0;
    if (k) linha_mapa(l);
    fecha(h);
}

static void le_fonte(void)
{
    char nome[64];
    int h, n;
    nlin_fonte = 0;
    if (!info) return;
    if (!nome_fonte[0] || (h = abre(nome_fonte)) < 0) {   /* ou programa.ASM */
        com_ext(nome, nome_prog, "ASM");
        if ((h = abre(nome)) < 0) return;
        copia(nome_fonte, nome, sizeof nome_fonte);
    }
    n = dos_le_far(h, info, 0, TXT_MAX);
    fecha(h);
    if (n > 0)
        nlin_fonte = indexa(info, 0, (unsigned)n, IDX, IDX_MAX);
}

static int carrega(void)
{
    int h, n, i;
    unsigned k;
    terminou = 1;
    dos_redim(filho, 0x1000);                             /* se o programa encolheu */
    dos(0x2600, 0, 0, filho, 0);                          /* PSP novo (cópia do nosso) */
    ew(filho, 0x02, filho + 0x1000);                      /* fim da memória dele */
    ew(filho, 0x0A, (unsigned)fim_term);                  /* endereço de término */
    ew(filho, 0x0C, psp);
    ew(filho, 0x16, psp);                                 /* "pai" */
    for (i = 0; args[i] && i < 126; i++)                  /* linha de comando */
        eb(filho, 0x81 + (unsigned)i, (unsigned char)args[i]);
    eb(filho, 0x80, (unsigned)i);
    eb(filho, 0x81 + (unsigned)i, '\r');
    if ((h = abre(nome_prog)) < 0) {
        erro("nao consegui abrir o programa");
        return 0;
    }
    n = dos_le_far(h, filho, 0x100, 0xFE00);
    fecha(h);
    if (n < 0) {
        erro("nao consegui ler o programa");
        return 0;
    }
    tam_prog = (unsigned)n;
    ew(filho, 0xFFFE, 0);                                 /* um RET volta para PSP:0 */
    for (k = 0; k < NREGS; k++) prog_regs[k] = 0;
    prog_regs[DS] = prog_regs[ES] = prog_regs[SS] = prog_regs[CS] = filho;
    prog_regs[IP] = 0x100;
    prog_regs[SP] = 0xFFFE;
    prog_regs[FL] = 0x0202;                               /* IF = 1 */
    u_seg = d_seg = filho;
    u_off = 0x100;
    d_off = 0x100;
    terminou = 0;
    return 1;
}

/* ---- mostrar --------------------------------------------------------------------------- */
static unsigned dis_seg;
static unsigned char le_dis(unsigned e) { return (unsigned char)lb(dis_seg, e); }

/* desmonta seg:off, com rótulo, linha do fonte e o nome do endereço citado */
static unsigned mostra_instr(unsigned seg, unsigned off)
{
    char txt[DIS_MAXTXT];
    const char *r, *q;
    unsigned n, k, col;
    int tipo;
    if (seg == filho) {
        if ((r = rotulo_em(off)) != 0) { ss(r); sc(':'); nl(); }
        if ((n = linha_em(off)) != 0) mostra_fonte(n);
    }
    dis_seg = seg;
    n = (unsigned)dis_instr(off, le_dis, txt, &tipo);
    h4(seg); sc(':'); h4(off); sc(' ');
    for (k = 0; k < n && k < 6; k++) h2(lb(seg, off + k));
    for (col = 2 * k; col < 13; col++) sc(' ');
    ss(txt);
    for (q = txt; *q; q++)                                /* 0x... é um rótulo? */
        if (q[0] == '0' && q[1] == 'x' && seg == filho) {
            unsigned v = 0;
            for (q += 2; eh_hex(*q); q++)
                v = v * 16 + (unsigned)(eh_dig(*q) ? *q - '0' : minusc(*q) - 'a' + 10);
            if ((r = rotulo_em(v)) != 0) { ss("  ; "); ss(r); }
            break;
        }
    nl();
    return n;
}

static void mostra_regs(void)
{
    static const char *const nome[] = {"AX", "BX", "CX", "DX", "SP", "BP", "SI", "DI"};
    static const int ord[] = {AX, BX, CX, DX, SP, BP, SI, DI};
    static const char *const sn[] = {"DS", "ES", "SS", "CS", "IP"};
    static const int sord[] = {DS, ES, SS, CS, IP};
    unsigned f = prog_regs[FL];
    int i;
    for (i = 0; i < 8; i++) { ss(nome[i]); sc('='); h4(prog_regs[ord[i]]); sc(' '); }
    nl();
    for (i = 0; i < 5; i++) { ss(sn[i]); sc('='); h4(prog_regs[sord[i]]); sc(' '); }
    sc(' ');
    ss(f & 0x800 ? "OV " : "NV ");
    ss(f & 0x400 ? "DN " : "UP ");
    ss(f & 0x200 ? "EI " : "DI ");
    ss(f & 0x080 ? "NG " : "PL ");
    ss(f & 0x040 ? "ZR " : "NZ ");
    ss(f & 0x010 ? "AC " : "NA ");
    ss(f & 0x004 ? "PE " : "PO ");
    ss(f & 0x001 ? "CY" : "NC");
    nl();
    mostra_instr(prog_regs[CS], prog_regs[IP]);
    u_seg = prog_regs[CS];
    u_off = prog_regs[IP];
}

/* ---- rodar ------------------------------------------------------------------------------ */
static unsigned roda(void)
{
    unsigned ev;
    descarrega();
    dos_dta(filho, 0x80);                                 /* o DTA do programa */
    ev = vai();
    dos_dta(psp, 0x80);
    return ev;
}

/* o programa terminou? diz por quê */
static int fim(unsigned ev)
{
    if (ev == 0x4C) { ss("o programa terminou (codigo "); h2(prog_codigo); ss(")"); }
    else if (ev == 0x20 || ev == 0x22) ss("o programa terminou");
    else if (ev == 0x27) ss("o programa terminou residente (INT 27h)");
    else if (ev == 0x23) ss("o programa foi interrompido (Ctrl+C)");
    else return 0;
    ss("; l carrega de novo");
    nl();
    terminou = 1;
    return 1;
}

static int pode(void)
{
    if (terminou) { erro("o programa terminou; l carrega de novo"); return 0; }
    return 1;
}

/* um passo pela INT 1; devolve 1 se parou depois da instrução */
static int passo_tf(void)
{
    char txt[DIS_MAXTXT];
    unsigned ev;
    int eh_pushf;
    dis_seg = prog_regs[CS];
    dis_instr(prog_regs[IP], le_dis, txt, 0);
    eh_pushf = igual(txt, "pushf");
    prog_regs[FL] |= TF;
    ev = roda();
    prog_regs[FL] &= ~TF;
    if (ev == 1) {
        if (eh_pushf)                                     /* não deixa o TF na pilha */
            ew(prog_regs[SS], prog_regs[SP], lw(prog_regs[SS], prog_regs[SP]) & ~TF);
        return 1;
    }
    if (ev == 3) {                                        /* INT 3 do próprio programa */
        ss("int3 no programa");
        nl();
        return 1;
    }
    fim(ev);
    return 0;
}

static int bp_em(unsigned seg, unsigned off)
{
    int i;
    for (i = 0; i <= MAXBP; i++)
        if (bps[i].usado && bps[i].seg == seg && bps[i].off == off)
            return i + 1;
    return 0;
}

/* roda até um breakpoint (ou o temporário, se usado) */
static void corre(void)
{
    unsigned ev;
    int i, n;
    if (bp_em(prog_regs[CS], prog_regs[IP]) && !passo_tf())   /* sai de cima dele */
        return;
    for (i = 0; i <= MAXBP; i++)
        if (bps[i].usado) {
            bps[i].orig = (unsigned char)lb(bps[i].seg, bps[i].off);
            eb(bps[i].seg, bps[i].off, 0xCC);
        }
    ev = roda();
    for (i = MAXBP; i >= 0; i--)                          /* ao contrário: repetidos */
        if (bps[i].usado)
            eb(bps[i].seg, bps[i].off, bps[i].orig);
    /* o temporário só sai depois de ver se a parada foi nele */
    n = ev == 3 ? bp_em(prog_regs[CS], prog_regs[IP] - 1) : 0;
    bps[MAXBP].usado = 0;
    if (fim(ev))
        return;
    if (n) {
        prog_regs[IP]--;
        if (n <= MAXBP) { ss("breakpoint "); dec((unsigned)n - 1); nl(); }
    } else if (ev == 3) {
        ss("int3 no programa");
        nl();
    } else if (ev == 1) {
        ss("passo inesperado (o programa ligou o TF)");
        nl();
    }
    mostra_regs();
}

/* passa por cima da instrução atual: breakpoint temporário logo depois */
static void por_cima(unsigned tam)
{
    bps[MAXBP].seg = prog_regs[CS];
    bps[MAXBP].off = prog_regs[IP] + tam;
    bps[MAXBP].usado = 1;
    corre();
}

/* ---- comandos -------------------------------------------------------------------------- */
static const char *p;                                     /* cursor no comando */
static void pula(void) { while (*p == ' ' || *p == '\t' || *p == ',') p++; }
static int acabou(void) { pula(); return !*p; }

static const char *const NREG[NREGS] = {"ax", "bx", "cx", "dx", "si", "di", "bp", "sp",
                                        "ds", "es", "ss", "cs", "ip", "fl"};

static int reg_nome(const char *n)
{
    int i;
    for (i = 0; i < NREGS; i++)
        if (igual(NREG[i], n)) return i;
    return -1;
}

static int termo(unsigned *v)
{
    char id[40];
    int k = 0, r;
    pula();
    if (*p == '#') {                                      /* #linha (decimal) */
        unsigned n = 0;
        for (p++; eh_dig(*p); p++) n = n * 10 + (unsigned)(*p - '0');
        if (!end_da_linha(n, v)) { erro("essa linha nao tem codigo"); return 0; }
        return 1;
    }
    if (eh_dig(*p)) {                                     /* hexa */
        unsigned x = 0;
        while (eh_hex(*p)) { int c = minusc(*p++); x = x * 16 + (unsigned)(eh_dig(c) ? c - '0' : c - 'a' + 10); }
        if (minusc(*p) == 'h') p++;
        *v = x;
        return 1;
    }
    if (!eh_id0(*p)) { erro("esperava um numero, rotulo ou registrador"); return 0; }
    while ((eh_id0(*p) || eh_dig(*p)) && k < 39) id[k++] = (char)minusc(*p++);
    id[k] = 0;
    if ((r = reg_nome(id)) >= 0) { *v = prog_regs[r]; return 1; }
    if (acha_simb(id, v)) return 1;
    ss("erro: nao conheco ");
    ss(id);
    nl();
    return 0;
}

static int valor(unsigned *v)
{
    unsigned t;
    if (!termo(v)) return 0;
    for (;;) {
        pula();
        if (*p == '+') { p++; if (!termo(&t)) return 0; *v += t; }
        else if (*p == '-') { p++; if (!termo(&t)) return 0; *v -= t; }
        else return 1;
    }
}

static int endereco(unsigned *seg, unsigned *off, unsigned padrao)
{
    unsigned a;
    if (!valor(&a)) return 0;
    if (*p == ':') {
        p++;
        *seg = a;
        return valor(off);
    }
    *seg = padrao;
    *off = a;
    return 1;
}

static void ajuda(void)
{
    ss("t [n]  passo(s)          p  passo por cima de CALL/INT/LOOP/REP\r\n"
       "g [end] roda             b [end]  breakpoint (sem end: lista)  bc [n]  tira\r\n"
       "u [end] [n] desmonta     d [end] [n]  memoria     r [reg valor]  registradores\r\n"
       "l [args] carrega de novo q  sai\r\n"
       "end: hexa, rotulo, registrador, #linha, a+b, seg:off\r\n");
}

static void cmd_d(void)
{
    unsigned n = 0x40, i, j;
    if (!acabou() && !endereco(&d_seg, &d_off, prog_regs[DS])) return;
    if (!acabou() && !valor(&n)) return;
    for (i = 0; i < n; i += 16) {
        h4(d_seg); sc(':'); h4(d_off + i); ss("  ");
        for (j = 0; j < 16; j++) { h2(lb(d_seg, d_off + i + j)); sc(j == 7 ? '-' : ' '); }
        sc(' ');
        for (j = 0; j < 16; j++) {
            unsigned c = lb(d_seg, d_off + i + j);
            sc(c >= 0x20 && c < 0x7F ? (int)c : '.');
        }
        nl();
    }
    d_off += n;
}

static void cmd_u(void)
{
    unsigned n = 8, i;
    if (!acabou() && !endereco(&u_seg, &u_off, prog_regs[CS])) return;
    if (!acabou() && !valor(&n)) return;
    for (i = 0; i < n; i++)
        u_off += mostra_instr(u_seg, u_off);
}

static void cmd_r(void)
{
    char id[4];
    int k = 0, r;
    unsigned v;
    if (acabou()) { mostra_regs(); return; }
    while (eh_id0(*p) && k < 3) id[k++] = (char)minusc(*p++);
    id[k] = 0;
    if ((r = reg_nome(id)) < 0) { erro("registrador desconhecido"); return; }
    if (!valor(&v)) return;
    prog_regs[r] = v;
    mostra_regs();
}

static void cmd_b(void)
{
    int i;
    unsigned seg, off;
    if (acabou()) {
        for (i = 0; i < MAXBP; i++)
            if (bps[i].usado) {
                const char *r = bps[i].seg == filho ? rotulo_em(bps[i].off) : 0;
                dec((unsigned)i); ss("  "); h4(bps[i].seg); sc(':'); h4(bps[i].off);
                if (r) { ss("  "); ss(r); }
                nl();
            }
        return;
    }
    if (!endereco(&seg, &off, prog_regs[CS])) return;
    for (i = 0; i < MAXBP && bps[i].usado; i++) ;
    if (i == MAXBP) { erro("breakpoints demais (8)"); return; }
    bps[i].seg = seg;
    bps[i].off = off;
    bps[i].usado = 1;
    ss("breakpoint "); dec((unsigned)i); ss(" em "); h4(seg); sc(':'); h4(off); nl();
}

static void cmd_bc(void)
{
    unsigned n;
    int i;
    if (acabou()) {
        for (i = 0; i < MAXBP; i++) bps[i].usado = 0;
        return;
    }
    if (!valor(&n)) return;
    if (n < MAXBP) bps[n].usado = 0;
}

static void cmd_t(void)
{
    unsigned n = 1;
    if (!acabou() && !valor(&n)) return;
    if (!pode()) return;
    while (n--) {
        char txt[DIS_MAXTXT];
        int tipo;
        unsigned tam;
        dis_seg = prog_regs[CS];
        tam = (unsigned)dis_instr(prog_regs[IP], le_dis, txt, &tipo);
        if (txt[0] == 'i' && txt[1] == 'n' && txt[2] == 't') {   /* int, int3, into */
            por_cima(tam);
            return;
        }
        if (!passo_tf()) return;
        if (n == 0 || terminou) mostra_regs();
    }
}

static void cmd_p(void)
{
    char txt[DIS_MAXTXT];
    int tipo;
    unsigned tam;
    if (!pode()) return;
    dis_seg = prog_regs[CS];
    tam = (unsigned)dis_instr(prog_regs[IP], le_dis, txt, &tipo);
    if (tipo & DIS_SOBRE)
        por_cima(tam);
    else if (passo_tf())
        mostra_regs();
}

static void cmd_g(void)
{
    unsigned seg, off;
    if (!acabou()) {
        if (!endereco(&seg, &off, prog_regs[CS])) return;
        bps[MAXBP].seg = seg;
        bps[MAXBP].off = off;
        bps[MAXBP].usado = 1;
    }
    if (!pode()) { bps[MAXBP].usado = 0; return; }
    corre();
}

static void apresenta(void)
{
    ss(nome_prog); ss(": "); dec(tam_prog); ss(" bytes, "); dec((unsigned)nsimb);
    ss(" simbolos");
    if (nlin_fonte) { ss(", fonte "); ss(nome_fonte); ss(" ("); dec(nlin_fonte); ss(" linhas)"); }
    nl();
    mostra_regs();
}

static void cmd_l(void)
{
    if (!acabou()) {
        int i;
        args[0] = ' ';
        for (i = 1; *p && i < 126; i++) args[i] = *p++;
        args[i] = 0;
    }
    if (carrega()) apresenta();
}

int main(void)
{
    const unsigned char *t = (const unsigned char *)0x80;
    unsigned char lin[130];
    char cmd[130];
    unsigned i, n, k;

    psp = meu_seg();
    /* linha de comando: nome do programa e o resto (argumentos dele) */
    n = t[0];
    for (i = 0; i < n && t[1 + i] == ' '; i++) ;
    for (k = 0; i < n && t[1 + i] != ' ' && t[1 + i] != '\r' && k < 59; i++)
        nome_prog[k++] = (char)t[1 + i];
    nome_prog[k] = 0;
    for (k = 0; i < n && t[1 + i] != '\r' && k < 126; i++)
        args[k++] = (char)t[1 + i];
    args[k] = 0;
    ss("DBG: depurador 8086 para o DOS 2.0 (? = ajuda)\r\n");
    if (!nome_prog[0]) {
        ss("uso: DBG programa.com [argumentos]\r\n");
        return 2;
    }
    for (i = 0; nome_prog[i] && nome_prog[i] != '.'; i++) ;
    if (!nome_prog[i]) com_ext(nome_prog, nome_prog, "COM");

    /* memória: o DBG fica com 64 KB; o programa e as informações, 64 KB cada */
    if (dos_redim(psp, 0x1000) < 0 || dos(0x4800, 0x1000, 0, 0, &filho) < 0) {
        erro("memoria insuficiente");
        return 2;
    }
    if (dos(0x4800, 0x1000, 0, 0, &info) < 0)
        info = 0;                                         /* segue sem o fonte */
    if (!carrega())
        return 2;
    le_mapa();
    le_fonte();
    instala();
    apresenta();

    for (;;) {
        ss("-");
        descarrega();
        lin[0] = 128;
        lin[1] = 0;
        dos(0x0A00, 0, 0, (unsigned)lin, 0);              /* lê a linha (com edição) */
        nl();
        for (i = 0; i < lin[1]; i++) cmd[i] = (char)lin[2 + i];
        cmd[i] = 0;
        p = cmd;
        pula();
        if (!*p) continue;
        {
            int c = minusc(*p++), c2 = minusc(*p);
            if (c == 'b' && c2 == 'c') { p++; cmd_bc(); }
            else if (c == 'q') break;
            else if (c == 't') cmd_t();
            else if (c == 'p') cmd_p();
            else if (c == 'g') cmd_g();
            else if (c == 'b') cmd_b();
            else if (c == 'u') cmd_u();
            else if (c == 'd') cmd_d();
            else if (c == 'r') cmd_r();
            else if (c == 'l') cmd_l();
            else if (c == '?' || c == 'h') ajuda();
            else erro("comando desconhecido (? = ajuda)");
        }
    }
    desinstala();
    descarrega();
    return 0;
}
