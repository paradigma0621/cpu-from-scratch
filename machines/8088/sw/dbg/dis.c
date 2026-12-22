/* =============================================================================
 *  Desmontador 8086
 *
 *  Lê uma instrução (prefixos, opcode, ModR/M, deslocamento, imediato) e
 *  escreve o texto no formato do ndisasm: hexa em minúsculas com 0x,
 *  operandos separados por ',' sem espaço, deslocamento com sinal
 *  ([si-0x12c]), "byte"/"word" só quando nenhum registrador dá o tamanho, o
 *  imediato de 8 bits estendido do 83h como "byte +0x5", o destino absoluto
 *  nos saltos ("jz 0x260", "jmp short 0x260"). O prefixo de segmento vai para
 *  dentro dos colchetes quando há operando de memória; os outros prefixos vêm
 *  antes, na ordem segmento, rep, lock (como o ndisasm).
 *
 *  Onde o 8086 é diferente do 386 (e o ndisasm não serve de referência), o
 *  texto mostra o que o 8086 faz:
 *    0Fh = pop cs        60h-6Fh = cópias de 70h-7Fh (Jcc)
 *    82h = 80h           C0h/C1h = ret imm/ret, C8h/C9h = retf imm/retf
 *    D6h = salc          F1h = lock          D8h-DFh = esc (coprocessador)
 *    D0h-D3h /6 = setmo  F6h/F7h /1 = test   8Ch/8Eh: só os 2 bits baixos do
 *    8Fh, C6h/C7h: o campo reg é ignorado     campo reg escolhem o segmento
 *  FEh /2-/7 e FFh /7 aparecem como "???" (com o tamanho certo).
 * ============================================================================= */
#include "dis.h"

static unsigned pos;                       /* próximo byte a ler */
static unsigned char (*le_)(unsigned);
static char ins[DIS_MAXTXT];               /* a instrução, sem os prefixos */
static char *t;
static int seg, seg_usado, sobre, string_cmp;

static const char *const R8[8] = {"al", "cl", "dl", "bl", "ah", "ch", "dh", "bh"};
static const char *const R16[8] = {"ax", "cx", "dx", "bx", "sp", "bp", "si", "di"};
static const char *const SR[4] = {"es", "cs", "ss", "ds"};
static const char *const BASE[8] = {"bx+si", "bx+di", "bp+si", "bp+di", "si", "di", "bp", "bx"};
static const char *const ALU[8] = {"add", "or", "adc", "sbb", "and", "sub", "xor", "cmp"};
static const char *const DESL[8] = {"rol", "ror", "rcl", "rcr", "shl", "shr", "setmo", "sar"};
static const char *const GRP3[8] = {"test", "test", "not", "neg", "mul", "imul", "div", "idiv"};
static const char *const JCC[16] = {"jo", "jno", "jc", "jnc", "jz", "jnz", "jna", "ja",
                                    "js", "jns", "jpe", "jpo", "jl", "jnl", "jng", "jg"};
static const char *const LOOPS[4] = {"loopne", "loope", "loop", "jcxz"};
static const char *const STR[12] = {"movsb", "movsw", "cmpsb", "cmpsw", 0, 0,
                                    "stosb", "stosw", "lodsb", "lodsw", "scasb", "scasw"};

static int byte_(void) { return le_((pos++) & 0xFFFF) & 0xFF; }
static unsigned palavra(void) { unsigned lo = (unsigned)byte_(); return lo | ((unsigned)byte_() << 8); }

static void c(int ch) { if (t < ins + DIS_MAXTXT - 1) *t++ = (char)ch; }
static void s(const char *x) { while (*x) c(*x++); }
static void hex(unsigned long v)
{
    char b[8];
    int n = 0;
    s("0x");
    do { b[n++] = "0123456789abcdef"[v & 15]; v >>= 4; } while (v);
    while (n) c(b[--n]);
}
static void sinal(long d)
{
    if (d < 0) { c('-'); hex((unsigned long)-d); }
    else { c('+'); hex((unsigned long)d); }
}

/* ---- ModR/M ------------------------------------------------------------------ */
struct rm { int mod, reg, rm; long disp; };

static void le_modrm(struct rm *m)
{
    int b = byte_();
    m->mod = b >> 6;
    m->reg = (b >> 3) & 7;
    m->rm = b & 7;
    if (m->mod == 0 && m->rm == 6) m->disp = (long)palavra();
    else if (m->mod == 1) m->disp = (signed char)byte_();
    else if (m->mod == 2) m->disp = (long)(short)palavra();
    else m->disp = 0;
}

/* o operando r/m; com tam, põe byte/word antes da memória */
static void op_rm(const struct rm *m, int w, int tam)
{
    if (m->mod == 3) {
        s(w ? R16[m->rm] : R8[m->rm]);
        return;
    }
    if (tam)
        s(w ? "word " : "byte ");
    c('[');
    if (seg >= 0) {
        s(SR[seg]);
        c(':');
        seg_usado = 1;
    }
    if (m->mod == 0 && m->rm == 6)
        hex((unsigned long)m->disp);
    else {
        s(BASE[m->rm]);
        if (m->mod)
            sinal(m->disp);
    }
    c(']');
}

static void reg(int w, int r) { s(w ? R16[r] : R8[r]); }
static void virgula(void) { c(','); }
static void imm(int w) { hex(w ? palavra() : (unsigned)byte_()); }
static void moff(void)
{
    c('[');
    if (seg >= 0) { s(SR[seg]); c(':'); seg_usado = 1; }
    hex(palavra());
    c(']');
}
static void rel8(void) { long d = (signed char)byte_(); hex((pos + d) & 0xFFFF); }
static void rel16(void) { unsigned d = palavra(); hex((pos + d) & 0xFFFF); }
static void longe(void) { unsigned off = palavra(), sg = palavra(); hex(sg); c(':'); hex(off); }

/* mnemônico + espaço */
static void mn(const char *x) { s(x); c(' '); }

/* ---- a instrução --------------------------------------------------------------- */
static void opcode(int o)
{
    struct rm m;
    int w = o & 1;

    if (o < 0x40 && (o & 7) < 6) {                     /* ALU nas 6 formas */
        mn(ALU[o >> 3]);
        switch (o & 7) {
        case 0: case 1: le_modrm(&m); op_rm(&m, w, 0); virgula(); reg(w, m.reg); break;
        case 2: case 3: le_modrm(&m); reg(w, m.reg); virgula(); op_rm(&m, w, 0); break;
        default: s(w ? "ax" : "al"); virgula(); imm(w); break;
        }
        return;
    }
    if (o >= 0x40 && o < 0x60) {
        static const char *const n[4] = {"inc", "dec", "push", "pop"};
        mn(n[(o >> 3) & 3]);
        s(R16[o & 7]);
        return;
    }
    if ((o >= 0x60 && o < 0x80)) {                     /* 60h-6Fh: cópias no 8086 */
        mn(JCC[o & 15]);
        rel8();
        return;
    }
    if (o >= 0x91 && o <= 0x97) { s("xchg ax,"); s(R16[o & 7]); return; }
    if (o >= 0xB0 && o <= 0xB7) { mn("mov"); s(R8[o & 7]); virgula(); imm(0); return; }
    if (o >= 0xB8 && o <= 0xBF) { mn("mov"); s(R16[o & 7]); virgula(); imm(1); return; }
    if (o >= 0xD8 && o <= 0xDF) {                      /* ESC: o 8087 lê a memória */
        le_modrm(&m);
        mn("esc");
        hex((unsigned)(((o & 7) << 3) | m.reg));
        virgula();
        op_rm(&m, 1, 0);
        return;
    }

    switch (o) {
    case 0x06: case 0x0E: case 0x16: case 0x1E: mn("push"); s(SR[o >> 3]); return;
    case 0x07: case 0x0F: case 0x17: case 0x1F: mn("pop"); s(SR[o >> 3]); return;
    case 0x27: s("daa"); return;
    case 0x2F: s("das"); return;
    case 0x37: s("aaa"); return;
    case 0x3F: s("aas"); return;
    case 0x80: case 0x81: case 0x82:
        le_modrm(&m);
        mn(ALU[m.reg]);
        op_rm(&m, o == 0x81, 1);
        virgula();
        imm(o == 0x81);
        return;
    case 0x83: {
        int v;
        le_modrm(&m);
        mn(ALU[m.reg]);
        op_rm(&m, 1, 1);
        s(",byte ");
        v = (signed char)byte_();
        sinal(v);
        return;
    }
    case 0x84: case 0x85: case 0x86: case 0x87:
        le_modrm(&m);
        mn(o < 0x86 ? "test" : "xchg");
        op_rm(&m, w, 0);
        virgula();
        reg(w, m.reg);
        return;
    case 0x88: case 0x89:
        le_modrm(&m); mn("mov"); op_rm(&m, w, 0); virgula(); reg(w, m.reg); return;
    case 0x8A: case 0x8B:
        le_modrm(&m); mn("mov"); reg(w, m.reg); virgula(); op_rm(&m, w, 0); return;
    case 0x8C:
        le_modrm(&m); mn("mov"); op_rm(&m, 1, 0); virgula(); s(SR[m.reg & 3]); return;
    case 0x8D: case 0xC4: case 0xC5:
        le_modrm(&m);
        mn(o == 0x8D ? "lea" : o == 0xC4 ? "les" : "lds");
        s(R16[m.reg]);
        virgula();
        op_rm(&m, 1, 0);
        return;
    case 0x8E:
        le_modrm(&m); mn("mov"); s(SR[m.reg & 3]); virgula(); op_rm(&m, 1, 0); return;
    case 0x8F:
        le_modrm(&m); mn("pop"); op_rm(&m, 1, 1); return;
    case 0x90: s("nop"); return;
    case 0x98: s("cbw"); return;
    case 0x99: s("cwd"); return;
    case 0x9A: mn("call"); longe(); sobre = 1; return;
    case 0x9B: s("wait"); return;
    case 0x9C: s("pushf"); return;
    case 0x9D: s("popf"); return;
    case 0x9E: s("sahf"); return;
    case 0x9F: s("lahf"); return;
    case 0xA0: case 0xA1: mn("mov"); reg(w, 0); virgula(); moff(); return;
    case 0xA2: case 0xA3: mn("mov"); moff(); virgula(); reg(w, 0); return;
    case 0xA4: case 0xA5: case 0xA6: case 0xA7:
    case 0xAA: case 0xAB: case 0xAC: case 0xAD: case 0xAE: case 0xAF:
        s(STR[o - 0xA4]);
        string_cmp = o == 0xA6 || o == 0xA7 || o == 0xAE || o == 0xAF;
        return;
    case 0xA8: case 0xA9: mn("test"); reg(w, 0); virgula(); imm(w); return;
    case 0xC0: case 0xC2: mn("ret"); hex(palavra()); return;
    case 0xC1: case 0xC3: s("ret"); return;
    case 0xC6: case 0xC7:
        le_modrm(&m); mn("mov"); op_rm(&m, w, 1); virgula(); imm(w); return;
    case 0xC8: case 0xCA: mn("retf"); hex(palavra()); return;
    case 0xC9: case 0xCB: s("retf"); return;
    case 0xCC: s("int3"); sobre = 1; return;
    case 0xCD: mn("int"); imm(0); sobre = 1; return;
    case 0xCE: s("into"); sobre = 1; return;
    case 0xCF: s("iret"); return;
    case 0xD0: case 0xD1: case 0xD2: case 0xD3:
        le_modrm(&m);
        mn(DESL[m.reg]);
        op_rm(&m, w, 1);
        s(o < 0xD2 ? ",1" : ",cl");
        return;
    case 0xD4: case 0xD5: {
        int b = byte_();
        s(o == 0xD4 ? "aam" : "aad");
        if (b != 0x0A) { c(' '); hex((unsigned)b); }
        return;
    }
    case 0xD6: s("salc"); return;
    case 0xD7: s("xlatb"); return;
    case 0xE0: case 0xE1: case 0xE2: case 0xE3:
        mn(LOOPS[o & 3]);
        rel8();
        sobre = o != 0xE3;
        return;
    case 0xE4: case 0xE5: mn("in"); reg(w, 0); virgula(); imm(0); return;
    case 0xE6: case 0xE7: mn("out"); imm(0); virgula(); reg(w, 0); return;
    case 0xE8: mn("call"); rel16(); sobre = 1; return;
    case 0xE9: mn("jmp"); rel16(); return;
    case 0xEA: mn("jmp"); longe(); return;
    case 0xEB: s("jmp short "); rel8(); return;
    case 0xEC: case 0xED: mn("in"); reg(w, 0); s(",dx"); return;
    case 0xEE: case 0xEF: s("out dx,"); reg(w, 0); return;
    case 0xF4: s("hlt"); return;
    case 0xF5: s("cmc"); return;
    case 0xF6: case 0xF7:
        le_modrm(&m);
        mn(GRP3[m.reg]);
        op_rm(&m, w, 1);
        if (m.reg < 2) { virgula(); imm(w); }
        return;
    case 0xF8: s("clc"); return;
    case 0xF9: s("stc"); return;
    case 0xFA: s("cli"); return;
    case 0xFB: s("sti"); return;
    case 0xFC: s("cld"); return;
    case 0xFD: s("std"); return;
    case 0xFE: case 0xFF: {
        static const char *const n[8] = {"inc", "dec", "call", "call far", "jmp", "jmp far",
                                         "push", 0};
        le_modrm(&m);
        if ((o == 0xFE && m.reg >= 2) || m.reg == 7) {
            s("???");
            return;
        }
        mn(n[m.reg]);
        /* inc/dec/push dizem o tamanho; call/jmp não */
        op_rm(&m, w, m.reg < 2 || m.reg == 6);
        sobre = m.reg == 2 || m.reg == 3;
        return;
    }
    }
    s("???");                                          /* não chega aqui */
}

int dis_instr(unsigned end, unsigned char (*le)(unsigned e), char *txt, int *tipo)
{
    int rep = 0, lock = 0, n = 0, o;
    char *q = txt;
    const char *r;

    le_ = le;
    pos = end;
    seg = -1;
    seg_usado = sobre = string_cmp = 0;
    for (;;) {                                         /* prefixos */
        o = le((pos) & 0xFFFF);
        if (o == 0x26 || o == 0x2E || o == 0x36 || o == 0x3E) seg = (o >> 3) & 3;
        else if (o == 0xF0 || o == 0xF1) lock = 1;
        else if (o == 0xF2 || o == 0xF3) rep = o;
        else break;
        pos++;
        if (++n == 15) break;                          /* só prefixos: para aqui */
    }
    t = ins;
    if (n == 15)
        s("???");
    else
        opcode(byte_());
    *t = 0;

    /* prefixos que não entraram nos colchetes, na ordem do ndisasm */
#define PUT(x) for (r = (x); *r && q < txt + DIS_MAXTXT - 1; ) *q++ = *r++
    if (seg >= 0 && !seg_usado) { PUT(SR[seg]); PUT(" "); }
    if (rep) {
        PUT(rep == 0xF2 ? "repne " : string_cmp ? "repe " : "rep ");
        if (ins[0] && (ins[0] != '?'))
            sobre = 1;                                 /* REP: passa por cima */
    }
    if (lock) PUT("lock ");
    PUT(ins);
#undef PUT
    *q = 0;
    if (tipo)
        *tipo = sobre ? DIS_SOBRE : 0;
    return (int)((pos - end) & 0xFFFF);
}
