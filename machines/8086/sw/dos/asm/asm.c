/* =============================================================================
 *  Núcleo do assembler 8086 (sintaxe do NASM, saída binária/.COM)
 *
 *  Uma linha:   [rótulo[:]] [instrução [operando[, operando]]] [; comentário]
 *               nome equ expressão
 *
 *  Passadas: o fonte é percorrido várias vezes. Cada passada calcula o
 *  endereço de cada rótulo usando os valores da passada anterior para os
 *  rótulos que ainda estão à frente. Quando nenhum endereço muda, uma última
 *  passada gera os bytes (asm_byte) e só ela relata erros. Para garantir que
 *  isso termine, o tamanho de cada instrução só pode crescer de uma passada
 *  para a outra (cresce[]): um JMP que um dia precisou ser "near" continua
 *  near, um deslocamento que precisou de 16 bits continua com 16.
 *
 *  As escolhas de codificação são as do NASM (o oráculo de tools/testa_asm.py):
 *  reg-reg com reg = origem e r/m = destino, 83h para imediato que cabe em 8
 *  bits com sinal, forma curta do acumulador (04h/05h, A0h-A3h), 90h+r no
 *  XCHG com AX, o menor deslocamento possível e JMP short quando alcança.
 *
 *  Os valores são de 16 bits; as expressões são calculadas com long.
 *  Os nomes não diferenciam maiúsculas de minúsculas.
 * ============================================================================= */
#include "asm.h"

typedef unsigned char u8;
typedef unsigned short u16;

#define MAXSIMB   400              /* símbolos */
#define NOMESZ    20               /* nome: até 19 caracteres */
#define MAXINST   4096             /* instruções de tamanho variável */
#define MAXLINHA  256
#define MAXPASS   16
#define MAXERROS  20
#define MAXCOM    0xFF00u          /* o .COM inteiro cabe no segmento */

/* ---- estado ------------------------------------------------------------------ */
static const char *fonte;
static unsigned flen;
static int passada, final, mudou, erros, lerro;
static unsigned linha;
static u16 pc, pc0, org;           /* endereço atual, do início da linha, ORG */
static unsigned nsaida;            /* bytes gerados nesta passada */
static int org_ok;                 /* ainda não gerou bytes: ORG é permitido */
static unsigned ninst, slot;       /* instrução atual (para cresce[]) */
static u8 cresce[MAXINST];
static char lb[MAXLINHA];          /* a linha atual */
static const char *p;              /* cursor na linha */
static int indef;                  /* a expressão usou um símbolo ainda indefinido */
static char global[NOMESZ];        /* último rótulo global (base dos .locais) */

#define G_DISP16  1                /* deslocamento precisa de 16 bits */
#define G_NEAR    2                /* JMP precisa ser near */
#define G_IMM16   4                /* imediato não cabe em 8 bits com sinal */
#define G_DISPNZ  8                /* deslocamento não é zero */

struct simb {
    char nome[NOMESZ];
    u16 val;
    u8 def;                        /* passada em que foi definido (0 = nunca) */
};
static struct simb simb[MAXSIMB];
static int nsimb;

void (*asm_ao_simbolo)(const char *nome, unsigned valor, int constante);
void (*asm_ao_linha)(unsigned linha, unsigned endereco);

/* ---- texto ------------------------------------------------------------------- */
static int igual(const char *a, const char *b)
{
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}
static int minusc(int c) { return (c >= 'A' && c <= 'Z') ? c + 32 : c; }
static int eh_dig(int c) { return c >= '0' && c <= '9'; }
static int eh_id0(int c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c == '.' ||
           c == '?' || c == '@';
}
static int eh_id(int c) { return eh_id0(c) || eh_dig(c); }

/* ---- mensagens --------------------------------------------------------------- */
static void msg_num(unsigned n)
{
    char b[6];
    int i = 5;
    b[5] = 0;
    do { b[--i] = (char)('0' + n % 10); n /= 10; } while (n && i > 0);
    asm_msg(b + i);
}

/* Só a última passada relata, e só o primeiro erro de cada linha. */
static void erro2(const char *m, const char *nome)
{
    if (lerro)
        return;
    lerro = 1;
    if (!final)
        return;
    erros++;
    if (erros > MAXERROS)
        return;
    asm_msg("linha ");
    msg_num(linha);
    asm_msg(": ");
    asm_msg(m);
    if (nome)
        asm_msg(nome);
    asm_msg("\r\n");
    if (erros == MAXERROS)
        asm_msg("erros demais; as outras mensagens foram omitidas\r\n");
}
static void erro(const char *m) { erro2(m, 0); }

/* ---- saída ------------------------------------------------------------------- */
static void emite(int b)
{
    if (final) {
        if (nsaida < MAXCOM)
            asm_byte(b & 0xFF);
        else if (nsaida == MAXCOM)
            erro("programa maior que um .COM (64 KB)");
    }
    nsaida++;
    pc++;
    org_ok = 0;
}
static void emite16(long v) { emite((int)(v & 0xFF)); emite((int)((v >> 8) & 0xFF)); }

static int cabe_s8(long v) { u16 w = (u16)v; return w < 0x80 || w >= 0xFF80; }
static int cabe_b(long v) { u16 w = (u16)v; return w <= 0xFF || w >= 0xFF80; }

static void imm8(long v, int ind)
{
    if (!ind && !cabe_b(v))
        erro("valor nao cabe em 8 bits");
    emite((int)(v & 0xFF));
}
static void imm16(long v, int ind)
{
    if (!ind && (v < -32768L || v > 65535L))
        erro("valor nao cabe em 16 bits");
    emite16(v);
}

/* A forma grande, se precisa agora ou se já precisou numa passada anterior. */
static int grande(int bit, int precisa)
{
    if (precisa && !(cresce[slot] & bit)) {
        cresce[slot] |= (u8)bit;
        mudou = 1;
    }
    return (cresce[slot] & bit) != 0;
}

/* ---- símbolos ---------------------------------------------------------------- */
static struct simb *acha(const char *n)
{
    int i;
    for (i = 0; i < nsimb; i++)
        if (igual(simb[i].nome, n))
            return &simb[i];
    return 0;
}

static void define(const char *n, long v, int constante)
{
    struct simb *s = acha(n);
    if (!s) {
        if (nsimb >= MAXSIMB) {
            erro("simbolos demais");
            return;
        }
        s = &simb[nsimb++];
        {
            int i;
            for (i = 0; n[i]; i++)
                s->nome[i] = n[i];
            s->nome[i] = 0;
        }
        s->def = 0;
    }
    if (s->def == passada) {
        erro2("simbolo definido duas vezes: ", n);
        return;
    }
    if (s->def == 0 || s->val != (u16)v)
        mudou = 1;
    s->val = (u16)v;
    s->def = (u8)passada;
    if (final && asm_ao_simbolo)
        asm_ao_simbolo(s->nome, s->val, constante);
}

static long valor_simb(const char *n)
{
    struct simb *s = acha(n);
    if (!s || s->def == 0) {
        indef = 1;
        if (final)
            erro2("simbolo indefinido: ", n);
        return 0;
    }
    return s->val;
}

/* nome completo: ".x" vira "<último global>.x" */
static int nome_completo(char *dst, const char *id)
{
    int n = 0, i;
    if (id[0] == '.' && global[0])
        for (i = 0; global[i]; i++)
            dst[n++] = global[i];
    for (i = 0; id[i]; i++) {
        if (n >= NOMESZ - 1) {
            erro2("nome longo demais (maximo 19 caracteres): ", id);
            dst[0] = 0;
            return 0;
        }
        dst[n++] = id[i];
    }
    dst[n] = 0;
    return 1;
}

/* ---- léxico ------------------------------------------------------------------ */
static void pula(void) { while (*p == ' ' || *p == '\t') p++; }
static int fim(void) { pula(); return *p == 0 || *p == ';'; }

/* lê um identificador em minúsculas (até 39 caracteres; b tem 40) */
static int le_id(char *b)
{
    int n = 0;
    pula();
    if (!eh_id0(*p))
        return 0;
    while (eh_id(*p)) {
        if (n < 39)
            b[n++] = (char)minusc(*p);
        p++;
    }
    b[n] = 0;
    return n;
}

/* a próxima palavra é w (em minúsculas)? se for, consome */
static int casa(const char *w)
{
    const char *q;
    pula();
    q = p;
    while (*w && minusc(*q) == *w) { q++; w++; }
    if (*w || eh_id(*q))
        return 0;
    p = q;
    return 1;
}

enum { O_NADA, O_R8, O_R16, O_SREG, O_MEM, O_IMM, O_FAR };

static const char *const nomes_r8[8] = {"al", "cl", "dl", "bl", "ah", "ch", "dh", "bh"};
static const char *const nomes_r16[8] = {"ax", "cx", "dx", "bx", "sp", "bp", "si", "di"};
static const char *const nomes_rs[4] = {"es", "cs", "ss", "ds"};

static int acha_tab(const char *const *t, int n, const char *s)
{
    int i;
    for (i = 0; i < n; i++)
        if (igual(t[i], s))
            return i;
    return -1;
}

/* tenta ler um registrador; devolve O_R8/O_R16/O_SREG (e *num) ou 0 */
static int le_reg(int *num)
{
    char b[3];
    const char *q;
    int i;
    pula();
    q = p;
    if (!eh_id0(q[0]) || !eh_id(q[1]) || eh_id(q[2]))
        return 0;
    b[0] = (char)minusc(q[0]);
    b[1] = (char)minusc(q[1]);
    b[2] = 0;
    if ((i = acha_tab(nomes_r8, 8, b)) >= 0) { p = q + 2; *num = i; return O_R8; }
    if ((i = acha_tab(nomes_r16, 8, b)) >= 0) { p = q + 2; *num = i; return O_R16; }
    if ((i = acha_tab(nomes_rs, 4, b)) >= 0) { p = q + 2; *num = i; return O_SREG; }
    return 0;
}

/* ---- expressões -------------------------------------------------------------- */
/* números: 123, 0x1F, 1Fh, 0b101, 101b, 17q/17o (o '_' é ignorado) */
static long numero(void)
{
    char b[34];
    int n = 0, i = 0, base = 10;
    long v = 0;
    while (eh_id(*p)) {
        if (n < 33)
            b[n++] = (char)minusc(*p);
        p++;
    }
    b[n] = 0;
    if (b[n - 1] == 'h') { base = 16; n--; }
    else if (n > 2 && b[0] == '0' && b[1] == 'x') { base = 16; i = 2; }
    else if (n > 2 && b[0] == '0' && b[1] == 'b') { base = 2; i = 2; }
    else if (b[n - 1] == 'b') { base = 2; n--; }
    else if (b[n - 1] == 'q' || b[n - 1] == 'o') { base = 8; n--; }
    if (i >= n) {
        erro("numero invalido");
        return 0;
    }
    for (; i < n; i++) {
        int c = b[i], d;
        if (c == '_')
            continue;
        d = eh_dig(c) ? c - '0' : (c >= 'a' && c <= 'f') ? c - 'a' + 10 : 99;
        if (d >= base) {
            erro("numero invalido");
            return 0;
        }
        v = v * base + d;
    }
    return v;
}

static long expr(void);

static long fator(void)
{
    char id[40], nome[NOMESZ];
    int r;
    pula();
    if (*p == '-') { p++; return -fator(); }
    if (*p == '+') { p++; return fator(); }
    if (*p == '~') { p++; return ~fator(); }
    if (*p == '(') {
        long v;
        p++;
        v = expr();
        pula();
        if (*p != ')')
            erro("falta ')'");
        else
            p++;
        return v;
    }
    if (*p == '$') {
        p++;
        if (*p == '$') { p++; return org; }
        return pc0;
    }
    if (*p == '\'' || *p == '"') {         /* 'A' = 41h; 'AB' = 4241h */
        int q = *p++, k = 0;
        long v = 0;
        while (*p && *p != q) {
            if (k < 2)
                v |= (long)(u8)*p << (8 * k);
            k++;
            p++;
        }
        if (*p != q)
            erro("falta fechar as aspas");
        else
            p++;
        if (k > 2)
            erro("constante de caractere com mais de 2 bytes");
        return v;
    }
    if (eh_dig(*p))
        return numero();
    {
        const char *q = p;
        int num;
        if (le_reg(&num)) {
            p = q;
            erro("registrador fora de [ ] numa expressao");
            return 0;
        }
    }
    if (le_id(id)) {
        if (!nome_completo(nome, id))
            return 0;
        return valor_simb(nome);
    }
    r = *p;
    erro(r ? "expressao invalida" : "falta um valor");
    return 0;
}

static long termo(void)
{
    long v = fator(), d;
    for (;;) {
        pula();
        if (*p == '*') { p++; v *= fator(); }
        else if (*p == '/' || *p == '%') {
            int op = *p++;
            if (op == '/' && *p == '/') p++;       /* // (com sinal): igual aqui */
            d = fator();
            if (d == 0) {
                if (!indef)
                    erro("divisao por zero");
                v = 0;
            } else
                v = op == '%' ? v % d : v / d;
        } else
            return v;
    }
}

static long soma(void)
{
    long v = termo();
    for (;;) {
        pula();
        if (*p == '+') { p++; v += termo(); }
        else if (*p == '-') { p++; v -= termo(); }
        else return v;
    }
}

static long deslocamento(void)
{
    long v = soma();
    for (;;) {
        pula();
        if (p[0] == '<' && p[1] == '<') { p += 2; v = (long)(u16)(v << soma()); }
        else if (p[0] == '>' && p[1] == '>') { p += 2; v = (long)((u16)v >> soma()); }
        else return v;
    }
}

static long e_e(void)
{
    long v = deslocamento();
    while (pula(), *p == '&') { p++; v &= deslocamento(); }
    return v;
}
static long e_xou(void)
{
    long v = e_e();
    while (pula(), *p == '^') { p++; v ^= e_e(); }
    return v;
}
static long expr(void)
{
    long v = e_xou();
    while (pula(), *p == '|') { p++; v |= e_xou(); }
    return v;
}

/* ---- operandos --------------------------------------------------------------- */
struct op {
    u8 tipo;
    u8 reg;                        /* registrador */
    u8 tam;                        /* byte/word: 0 = não dito, 1, 2 */
    u8 seg;                        /* prefixo de segmento (26h...3Eh) ou 0 */
    u8 rm;                         /* memória: campo r/m */
    u8 direto;                     /* memória: só o endereço, sem registradores */
    u8 indef;                      /* o valor usa um símbolo indefinido */
    u8 dist;                       /* saltos: 0 auto, 1 short, 2 near, 3 far */
    long val;                      /* imediato, deslocamento ou offset do far */
    long sval;                     /* far: segmento */
};

static void le_mem(struct op *o)
{
    int bx = 0, bp = 0, si = 0, di = 0, sinal = 1, num, t;
    long d = 0;
    const char *q;
    o->tipo = O_MEM;
    pula();
    q = p;                                  /* [es:...] */
    if (le_reg(&num) == O_SREG && (pula(), *p == ':')) {
        p++;
        o->seg = (u8)(0x26 + 8 * num);
    } else
        p = q;
    pula();
    if (*p == '-') { sinal = -1; p++; }
    else if (*p == '+') p++;
    for (;;) {
        pula();
        q = p;
        t = le_reg(&num);
        if (t == O_R16 && (num == 3 || num == 5 || num == 6 || num == 7)) {
            int *f = num == 3 ? &bx : num == 5 ? &bp : num == 6 ? &si : &di;
            if (sinal < 0 || *f) {
                erro("registrador repetido ou com sinal negativo no endereco");
                return;
            }
            *f = 1;
        } else if (t) {
            erro("so bx, bp, si e di podem formar um endereco");
            return;
        } else {
            p = q;
            d += sinal * termo();
        }
        pula();
        if (*p == '+') { sinal = 1; p++; }
        else if (*p == '-') { sinal = -1; p++; }
        else break;
    }
    pula();
    if (*p != ']') {
        erro("falta ']'");
        return;
    }
    p++;
    if ((bx && bp) || (si && di)) {
        erro("combinacao de registradores invalida no endereco");
        return;
    }
    if (!bx && !bp && !si && !di) { o->direto = 1; o->rm = 6; }
    else if (bx && si) o->rm = 0;
    else if (bx && di) o->rm = 1;
    else if (bp && si) o->rm = 2;
    else if (bp && di) o->rm = 3;
    else if (si) o->rm = 4;
    else if (di) o->rm = 5;
    else if (bp) o->rm = 6;
    else o->rm = 7;
    o->val = d;
}

static void le_op(struct op *o)
{
    int t, num;
    const char *q;
    o->tipo = O_NADA; o->reg = 0; o->tam = 0; o->seg = 0; o->rm = 0;
    o->direto = 0; o->indef = 0; o->dist = 0; o->val = 0; o->sval = 0;
    indef = 0;
    for (;;) {
        if (casa("byte")) { o->tam = 1; casa("ptr"); }
        else if (casa("word")) { o->tam = 2; casa("ptr"); }
        else if (casa("short")) o->dist = 1;
        else if (casa("near")) o->dist = 2;
        else if (casa("far")) o->dist = 3;
        else break;
    }
    pula();
    if (*p == '[') {
        p++;
        le_mem(o);
        o->indef = (u8)indef;
        return;
    }
    q = p;
    t = le_reg(&num);
    if (t) {
        if (t == O_SREG && (pula(), *p == ':')) {       /* es:[...] */
            p++;
            pula();
            if (*p != '[') {
                erro("esperava '[' depois do prefixo de segmento");
                return;
            }
            p++;
            le_mem(o);
            o->seg = (u8)(0x26 + 8 * num);
            o->indef = (u8)indef;
            return;
        }
        o->tipo = (u8)t;
        o->reg = (u8)num;
        return;
    }
    p = q;
    if (fim() || *p == ',') {
        erro("falta um operando");
        return;
    }
    o->tipo = O_IMM;
    o->val = expr();
    pula();
    if (*p == ':') {                                    /* seg:off */
        p++;
        o->sval = o->val;
        o->val = expr();
        o->tipo = O_FAR;
    }
    o->indef = (u8)indef;
}

static int le_ops(struct op *o)
{
    if (fim())
        return 0;
    le_op(&o[0]);
    pula();
    if (*p != ',')
        return 1;
    p++;
    le_op(&o[1]);
    pula();
    if (*p == ',')
        erro("operandos demais");
    return 2;
}

static int eh_reg(const struct op *o) { return o->tipo == O_R8 || o->tipo == O_R16; }
static int eh_rm(const struct op *o) { return eh_reg(o) || o->tipo == O_MEM; }
static int tw(const struct op *o)
{
    if (o->tipo == O_R8) return 1;
    if (o->tipo == O_R16 || o->tipo == O_SREG) return 2;
    if (o->tipo == O_MEM) return o->tam;
    return 0;
}
static int largura1(const struct op *a)
{
    int x = tw(a);
    if (!x)
        erro("tamanho indefinido: use byte ou word");
    return x;
}
static int largura2(const struct op *a, const struct op *b)
{
    int x = tw(a), y = tw(b);
    if (x && y && x != y) {
        erro("operandos de tamanhos diferentes");
        return x;
    }
    if (!x)
        x = y;
    if (!x)
        erro("tamanho indefinido: use byte ou word");
    return x;
}

static void prefixo(const struct op *o)
{
    if (o->tipo == O_MEM && o->seg)
        emite(o->seg);
}

/* ModR/M (e deslocamento) com o campo reg dado e o operando r/m o */
static void modrm(int reg, const struct op *o)
{
    if (eh_reg(o)) {
        emite(0xC0 | (reg << 3) | o->reg);
        return;
    }
    if (o->direto) {                                    /* mod 00, r/m 110 */
        emite(0x06 | (reg << 3));
        imm16(o->val, o->indef);
        return;
    }
    {
        int big = grande(G_DISP16, !o->indef && !cabe_s8(o->val));
        int nz = grande(G_DISPNZ, !o->indef && (u16)o->val != 0);
        if (!big && !nz && !o->indef && o->rm != 6)    /* [bp] não tem mod 00 */
            emite((reg << 3) | o->rm);
        else if (!big) {
            emite(0x40 | (reg << 3) | o->rm);
            emite((int)(o->val & 0xFF));
        } else {
            emite(0x80 | (reg << 3) | o->rm);
            emite16(o->val);
        }
    }
}

/* deslocamento relativo, em 16 bits com sinal */
static long rel(long alvo, u16 prox) { return (long)(short)(u16)((u16)alvo - prox); }

/* ---- instruções -------------------------------------------------------------- */
enum {
    K_SIMPLES, K_DUPLO, K_PREFIXO, K_ALU, K_MOV, K_INCDEC, K_PUSH, K_POP, K_GRP3, K_DESL,
    K_JCC, K_LOOP, K_JMP, K_CALL, K_RET, K_INT, K_TEST, K_XCHG, K_LEA, K_LXS, K_IN, K_OUT,
    /* diretivas */
    K_DB, K_DW, K_ORG, K_TIMES, K_RESB, K_RESW, K_ALIGN, K_IGNORA, K_EQU
};

struct mn {
    const char *nome;
    u8 k, a, b;
};

static const struct mn tab[] = {
    {"add", K_ALU, 0, 0}, {"or", K_ALU, 1, 0}, {"adc", K_ALU, 2, 0}, {"sbb", K_ALU, 3, 0},
    {"and", K_ALU, 4, 0}, {"sub", K_ALU, 5, 0}, {"xor", K_ALU, 6, 0}, {"cmp", K_ALU, 7, 0},
    {"mov", K_MOV, 0, 0},
    {"inc", K_INCDEC, 0, 0}, {"dec", K_INCDEC, 1, 0},
    {"push", K_PUSH, 0, 0}, {"pop", K_POP, 0, 0},
    {"not", K_GRP3, 2, 0}, {"neg", K_GRP3, 3, 0}, {"mul", K_GRP3, 4, 0},
    {"imul", K_GRP3, 5, 0}, {"div", K_GRP3, 6, 0}, {"idiv", K_GRP3, 7, 0},
    {"rol", K_DESL, 0, 0}, {"ror", K_DESL, 1, 0}, {"rcl", K_DESL, 2, 0}, {"rcr", K_DESL, 3, 0},
    {"shl", K_DESL, 4, 0}, {"sal", K_DESL, 4, 0}, {"shr", K_DESL, 5, 0}, {"sar", K_DESL, 7, 0},
    {"jo", K_JCC, 0x70, 0}, {"jno", K_JCC, 0x71, 0}, {"jb", K_JCC, 0x72, 0},
    {"jc", K_JCC, 0x72, 0}, {"jnae", K_JCC, 0x72, 0}, {"jae", K_JCC, 0x73, 0},
    {"jnb", K_JCC, 0x73, 0}, {"jnc", K_JCC, 0x73, 0}, {"je", K_JCC, 0x74, 0},
    {"jz", K_JCC, 0x74, 0}, {"jne", K_JCC, 0x75, 0}, {"jnz", K_JCC, 0x75, 0},
    {"jbe", K_JCC, 0x76, 0}, {"jna", K_JCC, 0x76, 0}, {"ja", K_JCC, 0x77, 0},
    {"jnbe", K_JCC, 0x77, 0}, {"js", K_JCC, 0x78, 0}, {"jns", K_JCC, 0x79, 0},
    {"jp", K_JCC, 0x7A, 0}, {"jpe", K_JCC, 0x7A, 0}, {"jnp", K_JCC, 0x7B, 0},
    {"jpo", K_JCC, 0x7B, 0}, {"jl", K_JCC, 0x7C, 0}, {"jnge", K_JCC, 0x7C, 0},
    {"jge", K_JCC, 0x7D, 0}, {"jnl", K_JCC, 0x7D, 0}, {"jle", K_JCC, 0x7E, 0},
    {"jng", K_JCC, 0x7E, 0}, {"jg", K_JCC, 0x7F, 0}, {"jnle", K_JCC, 0x7F, 0},
    {"loopne", K_LOOP, 0xE0, 0}, {"loopnz", K_LOOP, 0xE0, 0}, {"loope", K_LOOP, 0xE1, 0},
    {"loopz", K_LOOP, 0xE1, 0}, {"loop", K_LOOP, 0xE2, 0}, {"jcxz", K_LOOP, 0xE3, 0},
    {"jmp", K_JMP, 0, 0}, {"call", K_CALL, 0, 0},
    {"ret", K_RET, 0xC3, 0}, {"retn", K_RET, 0xC3, 0}, {"retf", K_RET, 0xCB, 0},
    {"int", K_INT, 0, 0}, {"test", K_TEST, 0, 0}, {"xchg", K_XCHG, 0, 0},
    {"lea", K_LEA, 0x8D, 0}, {"les", K_LXS, 0xC4, 0}, {"lds", K_LXS, 0xC5, 0},
    {"in", K_IN, 0, 0}, {"out", K_OUT, 0, 0},
    {"nop", K_SIMPLES, 0x90, 0}, {"hlt", K_SIMPLES, 0xF4, 0}, {"cmc", K_SIMPLES, 0xF5, 0},
    {"clc", K_SIMPLES, 0xF8, 0}, {"stc", K_SIMPLES, 0xF9, 0}, {"cli", K_SIMPLES, 0xFA, 0},
    {"sti", K_SIMPLES, 0xFB, 0}, {"cld", K_SIMPLES, 0xFC, 0}, {"std", K_SIMPLES, 0xFD, 0},
    {"cbw", K_SIMPLES, 0x98, 0}, {"cwd", K_SIMPLES, 0x99, 0}, {"wait", K_SIMPLES, 0x9B, 0},
    {"fwait", K_SIMPLES, 0x9B, 0}, {"pushf", K_SIMPLES, 0x9C, 0}, {"popf", K_SIMPLES, 0x9D, 0},
    {"sahf", K_SIMPLES, 0x9E, 0}, {"lahf", K_SIMPLES, 0x9F, 0}, {"into", K_SIMPLES, 0xCE, 0},
    {"iret", K_SIMPLES, 0xCF, 0}, {"int3", K_SIMPLES, 0xCC, 0}, {"daa", K_SIMPLES, 0x27, 0},
    {"das", K_SIMPLES, 0x2F, 0}, {"aaa", K_SIMPLES, 0x37, 0}, {"aas", K_SIMPLES, 0x3F, 0},
    {"xlat", K_SIMPLES, 0xD7, 0}, {"xlatb", K_SIMPLES, 0xD7, 0},
    {"movsb", K_SIMPLES, 0xA4, 0}, {"movsw", K_SIMPLES, 0xA5, 0},
    {"cmpsb", K_SIMPLES, 0xA6, 0}, {"cmpsw", K_SIMPLES, 0xA7, 0},
    {"stosb", K_SIMPLES, 0xAA, 0}, {"stosw", K_SIMPLES, 0xAB, 0},
    {"lodsb", K_SIMPLES, 0xAC, 0}, {"lodsw", K_SIMPLES, 0xAD, 0},
    {"scasb", K_SIMPLES, 0xAE, 0}, {"scasw", K_SIMPLES, 0xAF, 0},
    {"aam", K_DUPLO, 0xD4, 0x0A}, {"aad", K_DUPLO, 0xD5, 0x0A},
    {"rep", K_PREFIXO, 0xF3, 0}, {"repe", K_PREFIXO, 0xF3, 0}, {"repz", K_PREFIXO, 0xF3, 0},
    {"repne", K_PREFIXO, 0xF2, 0}, {"repnz", K_PREFIXO, 0xF2, 0},
    {"lock", K_PREFIXO, 0xF0, 0},
    {"es", K_PREFIXO, 0x26, 0}, {"cs", K_PREFIXO, 0x2E, 0},
    {"ss", K_PREFIXO, 0x36, 0}, {"ds", K_PREFIXO, 0x3E, 0},
    {"db", K_DB, 0, 0}, {"dw", K_DW, 0, 0}, {"org", K_ORG, 0, 0}, {"times", K_TIMES, 0, 0},
    {"resb", K_RESB, 0, 0}, {"resw", K_RESW, 0, 0}, {"align", K_ALIGN, 0, 0},
    {"cpu", K_IGNORA, 0, 0}, {"bits", K_IGNORA, 0, 0}, {"equ", K_EQU, 0, 0},
    {0, 0, 0, 0}
};

static const struct mn *acha_mn(const char *s)
{
    const struct mn *m;
    for (m = tab; m->nome; m++)
        if (igual(m->nome, s))
            return m;
    return 0;
}

static void comando(void);

static void salto_curto(int opcode, const struct op *o)
{
    long r;
    if (o->tipo != O_IMM || o->dist >= 2) {
        erro("este salto so aceita um rotulo proximo (-128 a +127 bytes)");
        return;
    }
    r = rel(o->val, (u16)(pc + 2));
    if (!o->indef && (r < -128 || r > 127))
        erro("salto longe demais: Jcc/LOOP do 8086 alcancam so -128 a +127 bytes");
    emite(opcode);
    emite((int)(r & 0xFF));
}

static void alu(const struct mn *m, struct op *a, struct op *b)
{
    int base = m->a * 8, w;
    if (eh_reg(b) && eh_rm(a)) {                          /* r/m, reg */
        w = largura2(a, b);
        prefixo(a);
        emite(base | (w == 2));
        modrm(b->reg, a);
    } else if (eh_reg(a) && b->tipo == O_MEM) {           /* reg, mem */
        w = largura2(a, b);
        prefixo(b);
        emite(base | 2 | (w == 2));
        modrm(a->reg, b);
    } else if (eh_rm(a) && b->tipo == O_IMM) {            /* r/m, imediato */
        w = largura1(a);
        prefixo(a);
        if (w == 2) {
            if (!grande(G_IMM16, !b->indef && !cabe_s8(b->val))) {
                emite(0x83);
                modrm(m->a, a);
                emite((int)(b->val & 0xFF));
            } else if (a->tipo == O_R16 && a->reg == 0) {
                emite(base | 5);
                imm16(b->val, b->indef);
            } else {
                emite(0x81);
                modrm(m->a, a);
                imm16(b->val, b->indef);
            }
        } else if (a->tipo == O_R8 && a->reg == 0) {
            emite(base | 4);
            imm8(b->val, b->indef);
        } else {
            emite(0x80);
            modrm(m->a, a);
            imm8(b->val, b->indef);
        }
    } else
        erro("combinacao de operandos invalida");
}

static void mov(struct op *a, struct op *b)
{
    int w;
    if (a->tipo == O_SREG) {
        if (a->reg == 1) { erro("mov cs, ... nao e permitido"); return; }
        if (!(b->tipo == O_R16 || (b->tipo == O_MEM && b->tam != 1))) {
            erro("um registrador de segmento so recebe um registrador de 16 bits ou memoria");
            return;
        }
        prefixo(b);
        emite(0x8E);
        modrm(a->reg, b);
    } else if (b->tipo == O_SREG) {
        if (!(a->tipo == O_R16 || (a->tipo == O_MEM && a->tam != 1))) {
            erro("um registrador de segmento so vai para um registrador de 16 bits ou memoria");
            return;
        }
        prefixo(a);
        emite(0x8C);
        modrm(b->reg, a);
    } else if (eh_reg(b) && eh_rm(a)) {
        w = largura2(a, b);
        prefixo(a);
        if (a->tipo == O_MEM && a->direto && b->reg == 0) {   /* mov [x], al/ax */
            emite(0xA2 | (w == 2));
            imm16(a->val, a->indef);
        } else {
            emite(0x88 | (w == 2));
            modrm(b->reg, a);
        }
    } else if (eh_reg(a) && b->tipo == O_MEM) {
        w = largura2(a, b);
        prefixo(b);
        if (b->direto && a->reg == 0) {                       /* mov al/ax, [x] */
            emite(0xA0 | (w == 2));
            imm16(b->val, b->indef);
        } else {
            emite(0x8A | (w == 2));
            modrm(a->reg, b);
        }
    } else if (b->tipo == O_IMM) {
        if (a->tipo == O_R8) {
            emite(0xB0 + a->reg);
            imm8(b->val, b->indef);
        } else if (a->tipo == O_R16) {
            emite(0xB8 + a->reg);
            imm16(b->val, b->indef);
        } else if (a->tipo == O_MEM) {
            w = largura1(a);
            prefixo(a);
            emite(0xC6 | (w == 2));
            modrm(0, a);
            if (w == 2)
                imm16(b->val, b->indef);
            else
                imm8(b->val, b->indef);
        } else
            erro("combinacao de operandos invalida");
    } else
        erro("combinacao de operandos invalida");
}

static void jmp_call(int eh_call, struct op *o)
{
    if (o->tipo == O_FAR) {                               /* seg:off */
        emite(eh_call ? 0x9A : 0xEA);
        imm16(o->val, o->indef);
        imm16(o->sval, o->indef);
    } else if (eh_rm(o)) {                                /* indireto */
        if (o->tipo == O_R8 || (o->tipo == O_MEM && o->tam == 1)) {
            erro("salto indireto precisa de 16 bits");
            return;
        }
        if (o->dist == 3 && o->tipo != O_MEM) {
            erro("salto far indireto precisa de memoria");
            return;
        }
        prefixo(o);
        emite(0xFF);
        modrm(o->dist == 3 ? (eh_call ? 3 : 5) : (eh_call ? 2 : 4), o);
    } else if (o->tipo == O_IMM) {
        if (o->dist == 3) {
            erro("para salto far direto use segmento:offset");
            return;
        }
        if (eh_call) {
            if (o->dist == 1) { erro("call short nao existe"); return; }
            long r16 = rel(o->val, (u16)(pc + 3));      /* antes de emitir */
            emite(0xE8);
            emite16(r16);
            return;
        }
        {
            long r8 = rel(o->val, (u16)(pc + 2));
            int curto;
            if (o->dist == 1)
                curto = 1;
            else if (o->dist == 2)
                curto = 0;
            else
                curto = !grande(G_NEAR, !o->indef && (r8 < -128 || r8 > 127));
            if (curto) {
                if (!o->indef && (r8 < -128 || r8 > 127))
                    erro("jmp short longe demais");
                emite(0xEB);
                emite((int)(r8 & 0xFF));
            } else {
                emite(0xE9);
                emite16(rel(o->val, (u16)(pc + 2)));     /* pc já avançou 1 */
            }
        }
    } else
        erro("operando invalido para salto");
}

/* DB / DW: lista de expressões e strings */
static void dados(int palavra)
{
    do {
        pula();
        if (*p == '"' || *p == '\'') {
            const char *q = p, *s0, *s1, *r;
            int qc = *p++;
            s0 = p;
            while (*p && *p != qc)
                p++;
            if (!*p) {
                erro("falta fechar as aspas");
                return;
            }
            s1 = p++;
            if (fim() || *p == ',') {                     /* é uma string */
                for (r = s0; r < s1; r++)
                    emite((u8)*r);
                if (palavra && ((s1 - s0) & 1))
                    emite(0);                             /* completa a palavra */
                pula();
                continue;
            }
            p = q;                                        /* é expressão: 'a'+1 */
        }
        {
            long v;
            indef = 0;
            v = expr();
            if (palavra)
                imm16(v, indef);
            else
                imm8(v, indef);
        }
        pula();
    } while (*p == ',' && (p++, 1));
}

static long valor_conhecido(const char *oque)
{
    long v;
    indef = 0;
    v = expr();
    if (indef) {
        erro2(oque, " precisa de um valor ja conhecido");
        return 0;
    }
    return v;
}

static void executa(const struct mn *m)
{
    struct op o[2];
    int n, w;

    if (m->k < K_DB && m->k != K_SIMPLES && m->k != K_DUPLO && m->k != K_PREFIXO) {
        if (ninst >= MAXINST) {
            erro("instrucoes demais");
            slot = MAXINST - 1;
        } else
            slot = ninst++;
    }

    switch (m->k) {
    case K_SIMPLES:
        if (!fim())
            erro("esta instrucao nao tem operandos");
        emite(m->a);
        return;
    case K_DUPLO:                                         /* aam, aad [base] */
        n = le_ops(o);
        emite(m->a);
        if (n == 0)
            emite(m->b);
        else if (n == 1 && o[0].tipo == O_IMM)
            imm8(o[0].val, o[0].indef);
        else
            erro("operando invalido");
        return;
    case K_PREFIXO:
        emite(m->a);
        comando();
        return;
    case K_DB:
        dados(0);
        return;
    case K_DW:
        dados(1);
        return;
    case K_ORG: {
        long v = valor_conhecido("org");
        if (!org_ok)
            erro("org tem que vir antes de qualquer byte gerado");
        else
            org = pc = pc0 = (u16)v;
        return;
    }
    case K_TIMES: {
        long v = valor_conhecido("times"), i;
        const char *resto;
        if (v < 0) {
            erro("times negativo");
            return;
        }
        resto = p;
        for (i = 0; i < v && !lerro; i++) {
            p = resto;
            comando();
        }
        if (v == 0) {                                     /* consome a linha */
            while (*p) p++;
        }
        return;
    }
    case K_RESB:
    case K_RESW: {
        long v = valor_conhecido(m->k == K_RESB ? "resb" : "resw"), i;
        if (m->k == K_RESW)
            v *= 2;
        for (i = 0; i < v; i++)
            emite(0);
        return;
    }
    case K_ALIGN: {
        long v = valor_conhecido("align");
        if (v <= 0 || (v & (v - 1))) {
            erro("align precisa de uma potencia de 2");
            return;
        }
        while (pc & (u16)(v - 1))
            emite(0x90);
        return;
    }
    case K_IGNORA:                                        /* cpu, bits */
        while (*p) p++;
        return;
    case K_EQU:
        erro("equ precisa de um nome antes");
        return;
    }

    n = le_ops(o);
    if (lerro)
        return;
    switch (m->k) {
    case K_ALU:
        if (n != 2) break;
        alu(m, &o[0], &o[1]);
        return;
    case K_MOV:
        if (n != 2) break;
        mov(&o[0], &o[1]);
        return;
    case K_INCDEC:
        if (n != 1) break;
        if (o[0].tipo == O_R16) {
            emite(0x40 + 8 * m->a + o[0].reg);
            return;
        }
        if (!eh_rm(&o[0])) break;
        w = largura1(&o[0]);
        prefixo(&o[0]);
        emite(0xFE | (w == 2));
        modrm(m->a, &o[0]);
        return;
    case K_PUSH:
    case K_POP:
        if (n != 1) break;
        if (o[0].tipo == O_R16)
            emite((m->k == K_PUSH ? 0x50 : 0x58) + o[0].reg);
        else if (o[0].tipo == O_SREG) {
            if (m->k == K_POP && o[0].reg == 1) {
                erro("pop cs nao e permitido");
                return;
            }
            emite((m->k == K_PUSH ? 0x06 : 0x07) + 8 * o[0].reg);
        } else if (o[0].tipo == O_MEM && o[0].tam != 1) {
            prefixo(&o[0]);
            emite(m->k == K_PUSH ? 0xFF : 0x8F);
            modrm(m->k == K_PUSH ? 6 : 0, &o[0]);
        } else if (o[0].tipo == O_IMM)
            erro("push de imediato nao existe no 8086 (so a partir do 186)");
        else
            break;
        return;
    case K_GRP3:
        if (n != 1 || !eh_rm(&o[0])) break;
        w = largura1(&o[0]);
        prefixo(&o[0]);
        emite(0xF6 | (w == 2));
        modrm(m->a, &o[0]);
        return;
    case K_DESL:
        if (n != 2 || !eh_rm(&o[0])) break;
        w = largura1(&o[0]);
        if (o[1].tipo == O_IMM && !o[1].indef && o[1].val == 1) {
            prefixo(&o[0]);
            emite(0xD0 | (w == 2));
        } else if (o[1].tipo == O_R8 && o[1].reg == 1) {
            prefixo(&o[0]);
            emite(0xD2 | (w == 2));
        } else {
            erro("o 8086 so desloca por 1 ou por CL");
            return;
        }
        modrm(m->a, &o[0]);
        return;
    case K_JCC:
    case K_LOOP:
        if (n != 1) break;
        salto_curto(m->a, &o[0]);
        return;
    case K_JMP:
    case K_CALL:
        if (n != 1) break;
        jmp_call(m->k == K_CALL, &o[0]);
        return;
    case K_RET:
        if (n == 0) {
            emite(m->a);
            return;
        }
        if (n != 1 || o[0].tipo != O_IMM) break;
        emite(m->a - 1);
        imm16(o[0].val, o[0].indef);
        return;
    case K_INT:
        if (n != 1 || o[0].tipo != O_IMM) break;
        emite(0xCD);
        imm8(o[0].val, o[0].indef);
        return;
    case K_TEST:
        if (n != 2) break;
        if (eh_reg(&o[1]) && eh_rm(&o[0])) {
            w = largura2(&o[0], &o[1]);
            prefixo(&o[0]);
            emite(0x84 | (w == 2));
            modrm(o[1].reg, &o[0]);
        } else if (eh_reg(&o[0]) && o[1].tipo == O_MEM) {
            w = largura2(&o[0], &o[1]);
            prefixo(&o[1]);
            emite(0x84 | (w == 2));
            modrm(o[0].reg, &o[1]);
        } else if (eh_rm(&o[0]) && o[1].tipo == O_IMM) {
            w = largura1(&o[0]);
            if (eh_reg(&o[0]) && o[0].reg == 0)
                emite(0xA8 | (w == 2));
            else {
                prefixo(&o[0]);
                emite(0xF6 | (w == 2));
                modrm(0, &o[0]);
            }
            if (w == 2)
                imm16(o[1].val, o[1].indef);
            else
                imm8(o[1].val, o[1].indef);
        } else
            break;
        return;
    case K_XCHG:
        if (n != 2) break;
        if (o[0].tipo == O_R16 && o[1].tipo == O_R16 && (o[0].reg == 0 || o[1].reg == 0))
            emite(0x90 + (o[0].reg == 0 ? o[1].reg : o[0].reg));
        else if (eh_reg(&o[1]) && eh_rm(&o[0])) {
            w = largura2(&o[0], &o[1]);
            prefixo(&o[0]);
            emite(0x86 | (w == 2));
            modrm(o[1].reg, &o[0]);
        } else if (eh_reg(&o[0]) && o[1].tipo == O_MEM) {
            w = largura2(&o[0], &o[1]);
            prefixo(&o[1]);
            emite(0x86 | (w == 2));
            modrm(o[0].reg, &o[1]);
        } else
            break;
        return;
    case K_LEA:
    case K_LXS:
        if (n != 2 || o[0].tipo != O_R16 || o[1].tipo != O_MEM) break;
        prefixo(&o[1]);                 /* no LEA não muda nada, mas o NASM emite */
        emite(m->a);
        modrm(o[0].reg, &o[1]);
        return;
    case K_IN:
        if (n != 2 || !eh_reg(&o[0]) || o[0].reg != 0) break;
        w = tw(&o[0]);
        if (o[1].tipo == O_IMM) {
            emite(0xE4 | (w == 2));
            imm8(o[1].val, o[1].indef);
        } else if (o[1].tipo == O_R16 && o[1].reg == 2)
            emite(0xEC | (w == 2));
        else
            break;
        return;
    case K_OUT:
        if (n != 2 || !eh_reg(&o[1]) || o[1].reg != 0) break;
        w = tw(&o[1]);
        if (o[0].tipo == O_IMM) {
            emite(0xE6 | (w == 2));
            imm8(o[0].val, o[0].indef);
        } else if (o[0].tipo == O_R16 && o[0].reg == 2)
            emite(0xEE | (w == 2));
        else
            break;
        return;
    }
    erro2("operandos invalidos para ", m->nome);
}

/* instrução (ou diretiva) a partir do cursor */
static void comando(void)
{
    char id[40];
    const struct mn *m;
    if (fim())
        return;
    if (!le_id(id)) {
        erro("esperava uma instrucao");
        return;
    }
    m = acha_mn(id);
    if (!m) {
        erro2("instrucao desconhecida: ", id);
        return;
    }
    executa(m);
    if (!lerro && !fim())
        erro("texto sobrando no fim da linha");
}

static void linha_fonte(void)
{
    char id[40], nome[NOMESZ];
    const char *q;
    p = lb;
    lerro = 0;
    pc0 = pc;
    if (fim())
        return;
    q = p;
    if (le_id(id)) {
        int dois_pontos;
        pula();
        dois_pontos = *p == ':';
        if (dois_pontos)
            p++;
        else if (!acha_mn(id) && !fim()) {
            /* sem ':', só é rótulo se vier uma instrução ou diretiva depois
             * ("msg db ...", "X equ 5"); senão é uma instrução errada */
            char id2[40];
            const char *r = p;
            int ok = le_id(id2) && acha_mn(id2);
            p = r;
            if (!ok) {
                erro2("instrucao desconhecida: ", id);
                return;
            }
        }
        if (dois_pontos || !acha_mn(id)) {                /* é um rótulo */
            if (!nome_completo(nome, id))
                return;
            if (casa("equ")) {
                long v;
                indef = 0;
                v = expr();
                if (!fim())
                    erro("texto sobrando no fim da linha");
                if (indef && final)
                    return;                               /* o erro já saiu */
                define(nome, v, 1);
                return;
            }
            if (id[0] != '.') {
                int i;
                for (i = 0; nome[i]; i++)
                    global[i] = nome[i];
                global[i] = 0;
            }
            define(nome, pc0, 0);
        } else
            p = q;                                        /* é instrução: volta */
    }
    comando();
}

static void roda_passada(void)
{
    unsigned i = 0;
    pc = org = pc0 = 0x100;
    org_ok = 1;
    nsaida = 0;
    ninst = 0;
    linha = 0;
    global[0] = 0;
    while (i < flen && fonte[i] != 0x1A) {
        unsigned n = 0;
        int longa = 0;
        linha++;
        while (i < flen && fonte[i] != '\n' && fonte[i] != 0x1A) {
            if (fonte[i] != '\r') {
                if (n < MAXLINHA - 1)
                    lb[n++] = fonte[i];
                else
                    longa = 1;
            }
            i++;
        }
        lb[n] = 0;
        {
            unsigned antes = nsaida;
            u16 ini = pc;
            linha_fonte();
            if (final && asm_ao_linha && nsaida != antes)
                asm_ao_linha(linha, ini);
        }
        if (longa) {
            lerro = 0;
            erro("linha longa demais (maximo 255 caracteres)");
        }
        if (i < flen && fonte[i] == '\n')
            i++;
    }
}

int asm_monta(const char *f, unsigned len, unsigned *tam)
{
    unsigned i;
    fonte = f;
    flen = len;
    erros = 0;
    nsimb = 0;
    for (i = 0; i < MAXINST; i++)
        cresce[i] = 0;
    final = 0;
    for (passada = 1;; passada++) {
        mudou = 0;
        roda_passada();
        if (!mudou)
            break;
        if (passada >= MAXPASS) {
            asm_msg("os enderecos nao se estabilizam; simplifique os saltos\r\n");
            *tam = 0;
            return 1;
        }
    }
    passada++;
    final = 1;
    mudou = 0;
    roda_passada();
    if (mudou && !erros) {
        asm_msg("erro interno: a ultima passada mudou enderecos\r\n");
        erros++;
    }
    *tam = nsaida > MAXCOM ? MAXCOM : nsaida;
    return erros;
}
