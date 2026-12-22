#!/usr/bin/env python3
"""Gera os testes (.tst + .cmp, formato do nand2tetris) dos chips em hdl/.

Os valores esperados vêm de modelos de referência em Python, escritos a
partir da especificação de cada chip (comentários nos .hdl). Os testes
rodam no simulador oficial e no iverilog: tools/testa.py.
"""
import os
import random

HDL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "hdl")
R = random.Random(8086)


# ----------------------------------------------------------------------------
# Escrita de .tst/.cmp
# ----------------------------------------------------------------------------
def fmt(width):
    return "%B1.1.1" if width == 1 else "%%X1.%d.1" % ((width + 3) // 4)


def cell(v, width):
    if width == 1:
        return " %d " % (v & 1)
    d = (width + 3) // 4
    return " %0*x " % (d, v & ((1 << width) - 1))


def head(name, width):
    w = 3 if width == 1 else (width + 3) // 4 + 2
    name = name[:w]
    left = (w - len(name)) // 2
    return " " * left + name + " " * (w - len(name) - left)


def write_test(chip, ins, outs, steps, model, title=None, show=None):
    """steps: lista de (dict de entradas, 'eval'|'clock'). model(dict) -> dict de saídas,
    chamado na ordem (pode guardar estado). show: entradas exibidas (padrão: todas);
    o simulador oficial aceita no máximo ~20 colunas."""
    cols = [c for c in ins if show is None or c[0] in show] + outs
    tst = ["// Gerado por testes/gera_testes.py", "load %s.hdl," % chip,
           "output-file %s.out," % (title or chip), "compare-to %s.cmp," % (title or chip),
           "output-list " + " ".join("%s%s" % (n, fmt(w)) for n, w in cols) + ";", ""]
    cmp_ = ["|" + "|".join(head(n, w) for n, w in cols) + "|"]
    for inp, kind in steps:
        sets = ", ".join("set %s %s" % (n, ("%%X%X" % inp[n]) if w > 1 else inp[n])
                         for n, w in ins if n in inp)
        act = "eval" if kind == "eval" else "tick, tock"
        tst.append("%s%s, output;" % (sets + ", " if sets else "", act))
        o = model(inp)
        vals = dict(inp)
        vals.update(o)
        cmp_.append("|" + "|".join(cell(vals[n], w) for n, w in cols) + "|")
    name = title or chip
    open(os.path.join(HDL, name + ".tst"), "w").write("\n".join(tst) + "\n")
    open(os.path.join(HDL, name + ".cmp"), "w").write("\n".join(cmp_) + "\n")


def r16():
    k = R.random()
    if k < 0.1:
        return R.choice([0, 0xFFFF, 0x8000, 0x7FFF, 0x00FF, 0xFF00, 0x0080, 0x007F, 1])
    return R.getrandbits(16)


# ----------------------------------------------------------------------------
# Camada 1
# ----------------------------------------------------------------------------
def t_layer1():
    write_test("Or16Way", [("in", 16)], [("out", 1)],
               [({"in": v}, "eval") for v in [0, 1, 0x8000, 0x0100, 0xFFFF] + [r16() for _ in range(10)]],
               lambda i: {"out": int(i["in"] != 0)})
    write_test("Xor16", [("a", 16), ("b", 16)], [("out", 16)],
               [({"a": r16(), "b": r16()}, "eval") for _ in range(12)],
               lambda i: {"out": i["a"] ^ i["b"]})
    write_test("Parity8", [("in", 8)], [("even", 1)],
               [({"in": v}, "eval") for v in range(256)],
               lambda i: {"even": int(bin(i["in"]).count("1") % 2 == 0)})
    steps = []
    for s in range(4):
        for _ in range(4):
            steps.append(({"a": R.randint(0, 1), "b": R.randint(0, 1), "c": R.randint(0, 1),
                           "d": R.randint(0, 1), "sel": s}, "eval"))
    write_test("Mux4Way", [("a", 1), ("b", 1), ("c", 1), ("d", 1), ("sel", 2)], [("out", 1)], steps,
               lambda i: {"out": i["abcd"[i["sel"]]]})
    ins8 = [(c, 1) for c in "abcdefgh"]
    steps = []
    for s in range(8):
        for _ in range(4):
            d = {c: R.randint(0, 1) for c in "abcdefgh"}
            d["sel"] = s
            steps.append((d, "eval"))
    write_test("Mux8Way", ins8 + [("sel", 3)], [("out", 1)], steps,
               lambda i: {"out": i["abcdefgh"[i["sel"]]]})
    vals = [r16() for _ in range(32)]
    steps = []
    for s in list(range(32)):
        d = {"in%d" % k: vals[k] for k in range(32)}
        d["sel"] = s
        steps.append((d, "eval"))
    write_test("Mux32Way16", [("in%d" % k, 16) for k in range(32)] + [("sel", 5)], [("out", 16)],
               steps, lambda i: {"out": i["in%d" % i["sel"]]}, show=["sel"])
    steps = []
    for s in range(32):
        for _ in range(2):
            d = {"in%d" % k: R.randint(0, 1) for k in range(32)}
            d["sel"] = s
            steps.append((d, "eval"))
    write_test("Mux32Way", [("in%d" % k, 1) for k in range(32)] + [("sel", 5)], [("out", 1)],
               steps, lambda i: {"out": i["in%d" % i["sel"]]}, show=["sel"] + ["in%d" % k for k in range(16)])
    steps = [({"in": v, "sel": s}, "eval") for s in range(32) for v in (0, 1)]
    for half in (0, 1):
        ks = range(16 * half, 16 * half + 16)
        write_test("DMux32Way", [("in", 1), ("sel", 5)], [("o%d" % k, 1) for k in ks], steps,
                   lambda i, ks=ks: {"o%d" % k: (i["in"] if k == i["sel"] else 0) for k in ks},
                   title="DMux32Way-%d" % half)
    steps = [({"in": v, "sel": s}, "eval") for s in range(16) for v in (0, 1)]
    write_test("DMux16Way", [("in", 1), ("sel", 4)], [("o%d" % k, 1) for k in range(16)], steps,
               lambda i: {"o%d" % k: (i["in"] if k == i["sel"] else 0) for k in range(16)})


# ----------------------------------------------------------------------------
# Camada 2
# ----------------------------------------------------------------------------
def adder(a, b, cin):
    out, k, cs = 0, cin, {}
    for i in range(16):
        ai, bi = (a >> i) & 1, (b >> i) & 1
        s = ai + bi + k
        out |= (s & 1) << i
        k = s >> 1
        cs[i] = k
    return out, cs


def t_adder():
    steps = [({"a": r16(), "b": r16(), "cin": R.randint(0, 1)}, "eval") for _ in range(60)]
    steps += [({"a": 0xFFFF, "b": 0, "cin": 1}, "eval"), ({"a": 0x7F, "b": 1, "cin": 0}, "eval"),
              ({"a": 0x0F, "b": 1, "cin": 0}, "eval"), ({"a": 0x7FFF, "b": 1, "cin": 0}, "eval")]

    def m(i):
        o, cs = adder(i["a"], i["b"], i["cin"])
        return {"out": o, "c3": cs[3], "c6": cs[6], "c7": cs[7], "c14": cs[14], "c15": cs[15]}
    write_test("Adder16C", [("a", 16), ("b", 16), ("cin", 1)],
               [("out", 16), ("c3", 1), ("c6", 1), ("c7", 1), ("c14", 1), ("c15", 1)], steps, m)


def jcc(cc, of, sf, zf, pf, cf):
    base = [of, cf, zf, cf | zf, sf, pf, sf ^ of, (sf ^ of) | zf][cc >> 1]
    return base ^ (cc & 1)


def t_small():
    steps = []
    for cc in range(16):
        for _ in range(6):
            steps.append(({"cc": cc, "of": R.randint(0, 1), "sf": R.randint(0, 1), "zf": R.randint(0, 1),
                           "pf": R.randint(0, 1), "cf": R.randint(0, 1)}, "eval"))
    write_test("JccEval", [("cc", 4), ("of", 1), ("sf", 1), ("zf", 1), ("pf", 1), ("cf", 1)],
               [("taken", 1)], steps,
               lambda i: {"taken": jcc(i["cc"], i["of"], i["sf"], i["zf"], i["pf"], i["cf"])})

    steps = [({"seg": r16(), "off": r16()}, "eval") for _ in range(40)]
    steps.append(({"seg": 0xFFFF, "off": 0xFFFF}, "eval"))

    def m(i):
        p = ((i["seg"] << 4) + i["off"]) & 0xFFFFF
        return {"lo": p & 0xFFFF, "hi": p >> 16}
    write_test("AddressAdder", [("seg", 16), ("off", 16)], [("lo", 16), ("hi", 4)], steps, m)



def shifter(a, kind, byte, cfi):
    n = 8 if byte else 16
    mask = (1 << n) - 1
    a &= mask
    msb = (a >> (n - 1)) & 1
    msb2 = (a >> (n - 2)) & 1
    if kind == 6:
        return mask, 0, 0
    fill = [msb, a & 1, cfi, cfi, 0, 0, 0, msb][kind]
    if kind & 1:
        out = (a >> 1) | (fill << (n - 1))
        cf = a & 1
        of = fill ^ msb
    else:
        out = ((a << 1) | fill) & mask
        cf = msb
        of = msb ^ msb2
    return out, cf, of


def t_shifter():
    steps = []
    for kind in range(8):
        for byte in (0, 1):
            for _ in range(10):
                steps.append(({"a": r16(), "kind": kind, "byte": byte, "cfIn": R.randint(0, 1)}, "eval"))

    def m(i):
        o, cf, of = shifter(i["a"], i["kind"], i["byte"], i["cfIn"])
        return {"out": o, "cf": cf, "of": of}
    write_test("Shifter8086", [("a", 16), ("kind", 3), ("byte", 1), ("cfIn", 1)],
               [("out", 16), ("cf", 1), ("of", 1)], steps, m)


def dadj(al, af, cf, ascii_):
    low = int((al & 0xF) > 9 or af)
    high = int(((al > 0x9F if af else al > 0x99) or cf) and not ascii_)
    return (0x60 if high else 0) | (6 if low else 0), low, high


def t_dadj():
    steps = []
    for _ in range(120):
        steps.append(({"al": R.getrandbits(8), "af": R.randint(0, 1), "cf": R.randint(0, 1),
                       "ascii": R.randint(0, 1)}, "eval"))
    for al in (0, 5, 6, 9, 0x0A, 0x99, 0x9A, 0xA0, 0xFF):
        steps.append(({"al": al, "af": 0, "cf": 0, "ascii": 0}, "eval"))

    def m(i):
        c, lo, hi = dadj(i["al"], i["af"], i["cf"], i["ascii"])
        return {"corr": c, "lowAdj": lo, "highAdj": hi}
    write_test("DecimalAdjust", [("al", 8), ("af", 1), ("cf", 1), ("ascii", 1)],
               [("corr", 8), ("lowAdj", 1), ("highAdj", 1)], steps, m)


# ---- ALU8086 ------------------------------------------------------------------
def parity(v):
    return int(bin(v & 0xFF).count("1") % 2 == 0)


def alu(a, b, c, op, byte, cfi, afi):
    n = 8 if byte else 16
    mask = (1 << n) - 1
    sub = op in (3, 5, 7, 10, 11, 21, 16, 18)
    arith = op in (0, 2, 3, 5, 7, 9, 10, 11)
    logic = op in (1, 4, 6)
    da, aa = op in (15, 16), op in (17, 18)
    shift = op >= 24
    rot = 24 <= op <= 27
    # operandos do somador
    if op == 11:
        x = 0
    elif op == 21:
        x = ((a << 1) | ((c >> (n - 1)) & 1)) & 0xFFFF
    else:
        x = a
    corr, low, high = dadj(a & 0xFF, afi, cfi, aa)
    ysel = 0
    if op in (0, 2, 3, 5, 7, 21) or (op == 20 and c & 1):
        ysel |= b
    if op == 11:
        ysel |= a
    if da or aa:
        ysel |= corr
    if op in (9, 10):
        ysel |= 1
    y = (~ysel & 0xFFFF) if sub else ysel
    cin = int(sub) ^ (cfi if op in (2, 3) else 0)
    s, cs = adder(x, y, cin)
    co = cs[n - 1]
    ci = cs[n - 2]
    ar_cf, ar_af, ar_of = int(sub) ^ co, int(sub) ^ cs[3], ci ^ co
    # resultado
    res = s
    if aa:
        res = s & 0xF
    if logic:
        res = {1: a | b, 4: a & b, 6: a ^ b}[op]
    if op == 12:
        res = ~a & 0xFFFF
    if op in (13, 22):
        res = a
    if op == 19:
        res = 0xFFFF if (a >> (n - 1)) & 1 else 0
    sh_cf = sh_of = 0
    if shift:
        res, sh_cf, sh_of = shifter(a, op - 24, byte, cfi)
    # cOut: forma do passo de multiplicação (exceto no DIVS)
    s0 = s & 1
    b7 = s0 if byte else (c >> 8) & 1
    cout = ((c >> 1) & 0x7F7F) | (s0 << 15) | (b7 << 7)
    if op == 20:
        if byte:
            res = (co << 7) | ((s >> 1) & 0x7F)
        else:
            res = (co << 15) | (s >> 1)
    if op == 21:
        q = ((a >> (n - 1)) & 1) | co
        res = s if q else x
        cout = ((c << 1) | q) & 0xFFFF
    res &= mask
    sf = (res >> (n - 1)) & 1
    zf = int(res == 0)
    pf = parity(res)
    ne = int((a & mask) != (b & mask)) if op == 22 else 0
    da_cf = high
    cf = (arith and ar_cf) or (da and da_cf) or (aa and low) or (shift and sh_cf) or ne
    of = ((arith or da or aa) and ar_of) or (shift and sh_of) or ne
    af = (arith and ar_af) or ((da or aa) and low)
    m_cf = (arith and op not in (9, 10)) or logic or da or aa or shift or op == 22
    m_of = arith or logic or da or aa or shift or op == 22
    m_szp = arith or logic or da or aa or (shift and not rot)
    return {"out": res, "cOut": cout, "of": int(bool(of)), "sf": sf, "zf": zf, "af": int(bool(af)),
            "pf": pf, "cf": int(bool(cf)), "mOF": int(bool(m_of)), "mSF": int(bool(m_szp)),
            "mZF": int(bool(m_szp)), "mAF": int(bool(m_szp)), "mPF": int(bool(m_szp)),
            "mCF": int(bool(m_cf))}


ALU_OPS = [0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 15, 16, 17, 18, 19, 20, 21, 22,
           24, 25, 26, 27, 28, 29, 30, 31]


def t_alu():
    steps = []
    for op in ALU_OPS:
        for byte in (0, 1):
            for _ in range(24):
                steps.append(({"a": r16(), "b": r16(), "c": r16(), "op": op, "byte": byte,
                               "cfIn": R.randint(0, 1), "afIn": R.randint(0, 1)}, "eval"))
    ins = [("a", 16), ("b", 16), ("c", 16), ("op", 5), ("byte", 1), ("cfIn", 1), ("afIn", 1)]
    model = lambda i: alu(i["a"], i["b"], i["c"], i["op"], i["byte"], i["cfIn"], i["afIn"])
    write_test("ALU8086", ins, [("out", 16), ("cOut", 16), ("of", 1), ("sf", 1), ("zf", 1),
                                ("af", 1), ("pf", 1), ("cf", 1)], steps, model)
    write_test("ALU8086", ins, [("mOF", 1), ("mSF", 1), ("mZF", 1), ("mAF", 1), ("mPF", 1),
                                ("mCF", 1)], steps, model, title="ALU8086-mascaras")




# ----------------------------------------------------------------------------
# Camada 3 (sequenciais): cada passo 'clock' aplica as entradas e mostra o
# estado após o clock; 'eval' só mostra as saídas combinacionais.
# ----------------------------------------------------------------------------
def t_layer3():
    # RegisterW
    st = {"v": 0}

    def m_rw(i, kind):
        if kind == "clock":
            v = st["v"]
            if i["loadLo"]:
                v = (v & 0xFF00) | (i["in"] & 0xFF)
            if i["loadHi"]:
                v = (v & 0x00FF) | (i["in"] & 0xFF00)
            st["v"] = v
        return {"out": st["v"]}
    steps = [({"in": r16(), "loadLo": R.randint(0, 1), "loadHi": R.randint(0, 1)}, "clock")
             for _ in range(30)]
    clocked_test("RegisterW", [("in", 16), ("loadLo", 1), ("loadHi", 1)], [("out", 16)], steps, m_rw)

    # RegFile8086 (escrita) e RegRead8086 (leitura)
    regs = [0] * 8
    names = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"]

    def m_rf(i, kind):
        if kind == "clock" and i["load"]:
            s_, v = i["wsel"], i["in"]
            if not i["wbyte"]:
                regs[s_] = v
            elif s_ & 4:
                regs[s_ & 3] = (regs[s_ & 3] & 0x00FF) | ((v & 0xFF) << 8)
            else:
                regs[s_ & 3] = (regs[s_ & 3] & 0xFF00) | (v & 0xFF)
        return {n: regs[k] for k, n in enumerate(names)}
    steps = []
    for k in range(8):
        steps.append(({"in": r16(), "wsel": k, "wbyte": 0, "load": 1}, "clock"))
    for _ in range(60):
        steps.append(({"in": r16(), "wsel": R.randint(0, 7), "wbyte": R.randint(0, 1),
                       "load": int(R.random() < 0.7)}, "clock"))
    clocked_test("RegFile8086", [("in", 16), ("wsel", 3), ("wbyte", 1), ("load", 1)],
                 [(n, 16) for n in names], steps, m_rf)

    def rd(i):
        v = [i[n] for n in names]
        if not i["rbyte"]:
            return v[i["rsel"]]
        w = v[i["rsel"] & 3]
        return (w >> 8) & 0xFF if i["rsel"] & 4 else w & 0xFF
    steps = []
    for _ in range(60):
        d = {n: r16() for n in names}
        d.update({"rsel": R.randint(0, 7), "rbyte": R.randint(0, 1)})
        steps.append((d, "eval"))
    write_test("RegRead8086", [(n, 16) for n in names] + [("rsel", 3), ("rbyte", 1)], [("out", 16)],
               steps, lambda i: {"out": rd(i)}, show=["rsel", "rbyte", "ax", "bx"])

    # SegRegs
    seg = [0, 0, 0, 0]

    def m_sr(i, kind):
        if kind == "clock":
            if i["reset"]:
                seg[:] = [0, 0xFFFF, 0, 0]
            elif i["load"]:
                seg[i["wsel"]] = i["in"]
        return {"es": seg[0], "cs": seg[1], "ss": seg[2], "ds": seg[3]}
    steps = [({"in": r16(), "wsel": R.randint(0, 3), "load": R.randint(0, 1),
               "reset": int(R.random() < 0.1)}, "clock") for _ in range(40)]
    clocked_test("SegRegs", [("in", 16), ("wsel", 2), ("load", 1), ("reset", 1)],
                 [("es", 16), ("cs", 16), ("ss", 16), ("ds", 16)], steps, m_sr)

    # FlagsReg
    fl = {k: 0 for k in ("cf", "pf", "af", "zf", "sf", "tf", "ifl", "df", "of")}
    bitpos = {"cf": 0, "pf": 2, "af": 4, "zf": 6, "sf": 7, "tf": 8, "ifl": 9, "df": 10, "of": 11}

    def flags16():
        v = 0xF002
        for k, b in bitpos.items():
            v |= fl[k] << b
        return v

    def m_fl(i, kind):
        if kind == "clock":
            if i["reset"]:
                for k in fl:
                    fl[k] = 0
            elif i["loadAll"]:
                for k, b in bitpos.items():
                    fl[k] = (i["bus"] >> b) & 1
            elif i["loadLow"]:
                for k in ("cf", "pf", "af", "zf", "sf"):
                    fl[k] = (i["bus"] >> bitpos[k]) & 1
            else:
                if i["aluWrite"]:
                    for k, a_, m_ in (("of", "aluOF", "mOF"), ("sf", "aluSF", "mSF"),
                                      ("zf", "aluZF", "mZF"), ("af", "aluAF", "mAF"),
                                      ("pf", "aluPF", "mPF"), ("cf", "aluCF", "mCF")):
                        if i[m_]:
                            fl[k] = i[a_]
                if i["clc"]: fl["cf"] = 0
                if i["stc"]: fl["cf"] = 1
                if i["cmc"]: fl["cf"] ^= 1
                if i["cld"]: fl["df"] = 0
                if i["std"]: fl["df"] = 1
                if i["cli"]: fl["ifl"] = 0
                if i["sti"]: fl["ifl"] = 1
                if i["clit"]: fl["ifl"] = fl["tf"] = 0
        o = dict(fl)
        o["flags"] = flags16()
        return o
    fins = [("bus", 16), ("loadAll", 1), ("loadLow", 1), ("aluWrite", 1), ("aluOF", 1), ("aluSF", 1),
            ("aluZF", 1), ("aluAF", 1), ("aluPF", 1), ("aluCF", 1), ("mOF", 1), ("mSF", 1),
            ("mZF", 1), ("mAF", 1), ("mPF", 1), ("mCF", 1), ("clc", 1), ("stc", 1), ("cmc", 1),
            ("cld", 1), ("std", 1), ("cli", 1), ("sti", 1), ("clit", 1), ("reset", 1)]
    steps = []
    for _ in range(80):
        d = {n: 0 for n, _ in fins}
        k = R.choice(["all", "low", "alu", "op", "op", "reset"] + ["alu"] * 3)
        if k == "all":
            d["loadAll"], d["bus"] = 1, r16()
        elif k == "low":
            d["loadLow"], d["bus"] = 1, r16()
        elif k == "alu":
            d["aluWrite"] = 1
            for n in ("aluOF", "aluSF", "aluZF", "aluAF", "aluPF", "aluCF",
                      "mOF", "mSF", "mZF", "mAF", "mPF", "mCF"):
                d[n] = R.randint(0, 1)
        elif k == "op":
            d[R.choice(["clc", "stc", "cmc", "cld", "std", "cli", "sti", "clit"])] = 1
        else:
            d["reset"] = int(R.random() < 0.3)
        steps.append((d, "clock"))
    clocked_test("FlagsReg", fins, [("flags", 16), ("of", 1), ("df", 1), ("ifl", 1), ("tf", 1),
                                    ("cf", 1)], steps, m_fl, show=["bus", "loadAll", "loadLow", "aluWrite"])

    # PrefetchQueue
    q = {"m": [0] * 4, "rp": 0, "wp": 0, "n": 0}

    def m_pq(i, kind):
        if kind == "clock":
            if i["flush"]:
                q["rp"] = q["wp"] = q["n"] = 0
                if i["wr"]:
                    q["m"][m_pq.wp] = i["b"]    # grava, mas a fila fica vazia
            else:
                if i["pop"]:
                    q["rp"] = (q["rp"] + 1) % 4
                    q["n"] -= 1
                if i["wr"]:
                    q["m"][q["wp"]] = i["b"]
                    q["wp"] = (q["wp"] + 1) % 4
                    q["n"] += 1
            m_pq.wp = q["wp"]
        n = q["n"]
        return {"head": q["m"][q["rp"]], "count": n, "empty": int(n == 0), "room": int(n <= 3)}
    m_pq.wp = 0
    steps, n = [], 0
    for k in range(250):
        d = {"b": R.getrandbits(8), "wr": 0, "pop": 0, "flush": 0}
        if R.random() < 0.04:
            d["flush"] = 1
            d["wr"] = R.randint(0, 1) if n < 4 else 0
            n = 0
        else:
            # ora enche, ora esvazia, para passar por todas as contagens
            cheia = 0.75 if k // 25 % 2 == 0 else 0.3
            if n > 0 and R.random() < 1 - cheia:
                d["pop"] = 1
            if n < 4 and R.random() < cheia:
                d["wr"] = 1
            n = n - d["pop"] + d["wr"]
        steps.append((d, "clock"))
    clocked_test("PrefetchQueue", [("b", 8), ("wr", 1), ("pop", 1), ("flush", 1)],
                 [("head", 8), ("count", 3), ("empty", 1), ("room", 1)], steps, m_pq)

    # LoopCounter
    lc = {"v": 0}

    def m_lc(i, kind):
        if kind == "clock":
            if i["load"]:
                lc["v"] = i["in"]
            elif i["loadW"]:
                lc["v"] = 16 if i["word"] else 8
            elif i["dec"]:
                lc["v"] = (lc["v"] - 1) & 0xFF
        return {"zero": int(lc["v"] == 0)}
    steps = [({"in": 3, "load": 1, "loadW": 0, "word": 0, "dec": 0}, "clock")]
    steps += [({"in": 0, "load": 0, "loadW": 0, "word": 0, "dec": 1}, "clock")] * 4
    steps += [({"in": 0, "load": 0, "loadW": 1, "word": 1, "dec": 0}, "clock")]
    steps += [({"in": 0, "load": 0, "loadW": 0, "word": 0, "dec": 1}, "clock")] * 17
    steps += [({"in": 0, "load": 0, "loadW": 1, "word": 0, "dec": 0}, "clock")]
    steps += [({"in": 0, "load": 0, "loadW": 0, "word": 0, "dec": 1}, "clock")] * 9
    clocked_test("LoopCounter", [("in", 8), ("load", 1), ("loadW", 1), ("word", 1), ("dec", 1)],
                 [("zero", 1)], steps, m_lc)


def clocked_test(chip, ins, outs, steps, model, show=None):
    """Como write_test, mas o modelo recebe também o tipo do passo ('clock'/'eval')."""
    kinds = [k for _, k in steps]
    pos = {"k": 0}

    def m(i):
        k = kinds[pos["k"]]
        pos["k"] += 1
        return model(i, k)
    write_test(chip, ins, outs, steps, m, show=show)


# ----------------------------------------------------------------------------
# Camada 4: ROMs (conferidas com o montador) e controle
# ----------------------------------------------------------------------------
def t_roms():
    import sys
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
    import uasm
    src = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "microcodigo", "8086.uasm")
    micros, labels, dispatch, ea, classes = uasm.assemble(src)
    words = {a: uasm.encode(m) for a, m in micros.items()}
    addrs = sorted(R.sample(range(max(words) + 1), 60)) + [0, 1, 2, 3, 1023]

    def m_u(i):
        w = words.get(i["addr"], (0, 0, 0))
        return {"u0": w[0], "u1": w[1], "u2": w[2]}
    write_test("UcodeROM", [("addr", 10)], [("u0", 16), ("u1", 16), ("u2", 16)],
               [({"addr": a}, "eval") for a in addrs], m_u)
    steps = [({"opcode": op, "reg": R.randint(0, 7)}, "eval") for op in range(256)]
    steps += [({"opcode": op, "reg": r}, "eval") for op in (0x80, 0xD0, 0xF6, 0xF7, 0xFE, 0xFF)
              for r in range(8)]
    write_test("DispatchROM", [("opcode", 8), ("reg", 3)], [("addr", 10)], steps,
               lambda i: {"addr": labels[dispatch[(i["opcode"], i["reg"])]]})
    write_test("TranslationROM", [("mod", 2), ("rm", 3)], [("addr", 10)],
               [({"mod": m, "rm": r}, "eval") for m in range(4) for r in range(8)],
               lambda i: {"addr": labels[ea["direto" if i["mod"] == 0 and i["rm"] == 6 else i["rm"]]]})
    order = [("modrm", "modrm"), ("pfxSeg", "prefixo_seg"), ("pfxRep", "prefixo_rep"),
             ("pfxLock", "prefixo_lock"), ("xReg", "xreg"), ("wBit3", "wbit3")]
    write_test("GroupDecodeROM", [("opcode", 8)], [(p_, 1) for p_, _ in order],
               [({"opcode": op}, "eval") for op in range(256)],
               lambda i: {p_: int(i["opcode"] in classes[c]) for p_, c in order})


def t_control():
    # BusArbiter
    def m_ba(i):
        idle = not (i["t1"] or i["t2"] or i["t3"] or i["t4"])
        free = idle or i["t4"]
        eu2 = i["t4"] and i["needSecond"]
        euNew = i["euReq"] and (idle or (i["t4"] and not i["curEU"]))
        sEU = eu2 or euNew
        sPF = free and i["pfWant"] and not sEU
        return {"start": int(sEU or sPF), "startEU": int(sEU), "eu2": int(eu2)}
    steps = []
    for st in (None, "t1", "t2", "t3", "t4"):
        for k in range(16):
            d = {"t1": 0, "t2": 0, "t3": 0, "t4": 0, "curEU": k & 1, "euReq": (k >> 1) & 1,
                 "pfWant": (k >> 2) & 1, "needSecond": (k >> 3) & 1}
            if st:
                d[st] = 1
            steps.append((d, "eval"))
    write_test("BusArbiter", [(n, 1) for n in ("t1", "t2", "t3", "t4", "curEU", "euReq", "pfWant",
                                               "needSecond")],
               [("start", 1), ("startEU", 1), ("eu2", 1)], steps, m_ba)

    # MicroNext
    def m_mn(i):
        seq, c = i["seq"], i["cond"]
        jump = (seq == 1 and c) or (seq == 2 and not c) or seq == 3
        nxt = i["sr"] if seq == 4 else (i["target"] if jump else (i["upc"] + 1) & 0x3FF)
        rni = i["step"] and ((seq == 5 and c) or (seq == 6 and not c))
        return {"next": nxt, "call": int(i["step"] and seq == 3), "rni": int(bool(rni))}
    steps = [({"seq": R.randint(0, 6), "cond": R.randint(0, 1), "target": R.getrandbits(10),
               "step": R.randint(0, 1), "upc": R.getrandbits(10), "sr": R.getrandbits(10)}, "eval")
             for _ in range(80)]
    write_test("MicroNext", [("seq", 3), ("cond", 1), ("target", 10), ("step", 1), ("upc", 10),
                             ("sr", 10)], [("next", 10), ("call", 1), ("rni", 1)], steps, m_mn)


# ----------------------------------------------------------------------------
# Camada 5: computador
# ----------------------------------------------------------------------------
def t_computer():
    st = {"a": 0, "h": 0}

    def m_al(i, kind):
        if kind == "clock" and i["ale"]:
            st.update(a=i["ad"], h=i["ahi"])
        return {"addr": i["a"] << 8 | st["a"], "addrHi": st["h"]}      # A15..8 passam direto
    steps = [({"ad": R.getrandbits(8), "a": R.getrandbits(8), "ahi": R.getrandbits(4),
               "ale": R.randint(0, 1)}, "clock") for _ in range(30)]
    clocked_test("AddressLatch", [("ad", 8), ("a", 8), ("ahi", 4), ("ale", 1)],
                 [("addr", 16), ("addrHi", 4)], steps, m_al)

    ports = [0x20, 0x21, 0x22, 0x1F, 0x40, 0x43, 0x44, 0x3F, 0x3F8, 0x3FD, 0x3FF, 0x3F7, 0x400,
             0x420, 0x2021, 0xFFFF, 0] + [R.getrandbits(16) for _ in range(20)]
    ports += [0x1F0, 0x1F3, 0x1F7, 0x1EF, 0x1F8, 0x3F0, 0x5F0, 0x1E0, 0x9F0]
    write_test("IODecoder", [("port", 16)], [("pic", 1), ("pit", 1), ("uart", 1), ("ide", 1)],
               [({"port": p_}, "eval") for p_ in ports],
               lambda i: {"pic": int(i["port"] in (0x20, 0x21)),
                          "pit": int(0x40 <= i["port"] <= 0x43),
                          "uart": int(0x3F8 <= i["port"] <= 0x3FF),
                          "ide": int(0x1F0 <= i["port"] <= 0x1F7)})

    # UART8250
    u = {"tx": 0, "txs": 0, "rbr": 0, "dr": 0, "ier": 0}

    def m_uart(i, kind):
        s0 = i["sel"] and i["a"] == 0
        s1 = i["sel"] and i["a"] == 1
        if kind == "clock":
            rst = i["reset"]
            if s0 and i["wr"]:
                u["tx"] = i["data"]
            u["txs"] = int(bool(s0 and i["wr"]) and not rst)
            if i["rxStrobe"]:
                newrbr = i["rxData"]
            else:
                newrbr = u["rbr"]
            u["dr"] = int(bool(i["rxStrobe"] or (u["dr"] and not (s0 and i["rd"]))) and not rst)
            u["rbr"] = newrbr
            if (s1 and i["wr"]) or rst:
                u["ier"] = (i["data"] & 1) and not rst
        s0 = i["sel"] and i["a"] == 0
        s1 = i["sel"] and i["a"] == 1
        s5 = i["sel"] and i["a"] == 5
        d = u["rbr"] if s0 else 0
        d = int(u["ier"]) if s1 else d
        d = (u["dr"] | (0 if i["txBusy"] else 0x60)) if s5 else d
        return {"dataOut": d, "txData": u["tx"], "txStrobe": u["txs"], "irq": int(u["dr"] and u["ier"])}
    steps = [({"sel": 0, "a": 0, "wr": 0, "rd": 0, "data": 0, "rxData": 0, "rxStrobe": 0, "txBusy": 0, "reset": 1}, "clock")]
    for k in range(60):
        steps.append(({"sel": R.randint(0, 1), "a": R.choice([0, 0, 1, 5, 3]), "wr": int(R.random() < 0.3),
                       "rd": int(R.random() < 0.3), "data": R.getrandbits(8), "rxData": R.getrandbits(8),
                       "rxStrobe": int(R.random() < 0.2), "txBusy": int(k % 3 == 0), "reset": 0}, R.choice(["clock", "clock", "eval"])))
    clocked_test("UART8250", [("sel", 1), ("a", 3), ("wr", 1), ("rd", 1), ("data", 8), ("rxData", 8),
                              ("rxStrobe", 1), ("txBusy", 1), ("reset", 1)],
                 [("dataOut", 8), ("txData", 8), ("txStrobe", 1), ("irq", 1)], steps, m_uart)

    # PIT8253
    t = {"hi": 0, "lo": 0, "rel": 0, "cnt": 0, "out": 0}

    def m_pit(i, kind):
        if kind == "clock":
            rst = i["reset"]
            wr40 = i["sel"] and i["wr"] and i["a"] == 0
            wrLo = wr40 and not t["hi"]
            wrHi = wr40 and t["hi"]
            enabled = t["rel"] != 0
            fire = t["cnt"] <= 1 and enabled and not i["hold"]
            newrel = 0 if rst else (((i["data"] << 8) | t["lo"]) if wrHi else t["rel"])
            if rst:
                cnt = 0
            elif wrHi:
                cnt = newrel
            elif fire:
                cnt = t["rel"]
            elif i["hold"]:
                cnt = t["cnt"]
            else:
                cnt = (t["cnt"] - 1) & 0xFFFF
            t["out"] = int(fire and not rst)
            t["hi"] = 0 if rst else t["hi"] ^ int(bool(wr40))
            if wrLo:
                t["lo"] = i["data"]
            t["rel"], t["cnt"] = newrel, cnt
        return {"out0": t["out"]}
    steps = [({"sel": 0, "a": 0, "wr": 0, "data": 0, "reset": 1}, "clock"),
             ({"sel": 1, "a": 0, "wr": 1, "data": 5, "reset": 0}, "clock"),
             ({"sel": 1, "a": 0, "wr": 1, "data": 0, "reset": 0}, "clock")]
    steps += [({"sel": 0, "a": 0, "wr": 0, "data": 0, "reset": 0}, "clock")] * 14
    steps += [({"sel": 1, "a": 3, "wr": 1, "data": 0x36, "reset": 0}, "clock"),
              ({"sel": 1, "a": 0, "wr": 1, "data": 3, "reset": 0}, "clock"),
              ({"sel": 1, "a": 0, "wr": 1, "data": 0, "reset": 0}, "clock")]
    steps += [({"sel": 0, "a": 0, "wr": 0, "data": 0, "reset": 0}, "clock")] * 10
    # hold: conta 1 clock em cada 3; escrever a recarga funciona mesmo parado
    steps += [({"sel": 0, "a": 0, "wr": 0, "data": 0, "hold": int(k % 3 != 0), "reset": 0}, "clock")
              for k in range(24)]
    steps += [({"sel": 1, "a": 0, "wr": 1, "data": 2, "hold": 1, "reset": 0}, "clock"),
              ({"sel": 1, "a": 0, "wr": 1, "data": 0, "hold": 1, "reset": 0}, "clock")]
    steps += [({"sel": 0, "a": 0, "wr": 0, "data": 0, "hold": int(k % 4 != 0), "reset": 0}, "clock")
              for k in range(20)]
    steps = [(dict({"hold": 0}, **i), k) for i, k in steps]
    clocked_test("PIT8253", [("sel", 1), ("a", 2), ("wr", 1), ("data", 8), ("hold", 1), ("reset", 1)],
                 [("out0", 1)], steps, m_pit)

    # PIC8259
    pc = {"prev": 0, "irr": 0, "isr": 0, "imr": 0xFF}

    def low(v):
        for k in range(8):
            if v >> k & 1:
                return 1 << k
        return 0

    def m_pic(i, kind):
        if kind == "clock":
            rst = i["reset"]
            rise = i["irq"] & ~pc["prev"] & 0xFF
            req = pc["irr"] & ~pc["imr"] & 0xFF
            intr = req != 0 and pc["isr"] == 0
            ackb = low(req) if (i["inta"] and intr) else 0
            eoi = i["sel"] and i["wr"] and not i["a0"]
            pc["irr"] = 0 if rst else (pc["irr"] | rise) & ~ackb & 0xFF
            pc["isr"] = 0 if (eoi or rst) else pc["isr"] | ackb
            if rst:
                pc["imr"] = 0xFF
            elif i["sel"] and i["wr"] and i["a0"]:
                pc["imr"] = i["data"]
            pc["prev"] = i["irq"]
        req = pc["irr"] & ~pc["imr"] & 0xFF
        n = [k for k in range(8) if pc["isr"] >> k & 1]
        return {"intr": int(req != 0 and pc["isr"] == 0), "vector": 8 + (n[0] if n else 0),
                "dataOut": pc["imr"] if i["sel"] and i["a0"] else 0}
    z = {"irq": 0, "sel": 0, "a0": 0, "wr": 0, "data": 0, "inta": 0, "reset": 0}

    def st_(**kw):
        d = dict(z)
        d.update(kw)
        return (d, "clock")
    steps = [st_(reset=1), st_(sel=1, a0=1, wr=1, data=0b11101110), st_(a0=1),
             st_(irq=0x10), st_(irq=0x11), st_(irq=0x11), st_(inta=1, irq=0x11), st_(inta=1),
             st_(), st_(sel=1, wr=1), st_(), st_(inta=1), st_(inta=1), st_(), st_(sel=1, wr=1),
             st_(irq=0x01), st_(irq=0x00), st_(irq=0x01), st_(inta=1), st_(sel=1, wr=1), st_()]
    clocked_test("PIC8259", [("irq", 8), ("sel", 1), ("a0", 1), ("wr", 1), ("data", 8), ("inta", 1),
                             ("reset", 1)], [("intr", 1), ("vector", 8), ("dataOut", 8)], steps, m_pic)


def t_ide():
    """IDE: grava 2 setores (5 e 6) palavra a palavra, lê o setor 6 inteiro de
    volta (confere a virada de setor e o fim do DRQ) e mexe nos registradores.
    Setores abaixo de 64: no simulador oficial o Disk é um RAM16K de 64 setores.
    Gerador aleatório próprio, para não mudar os valores dos outros testes."""
    Ri = random.Random(1990)
    d = {"count": 0, "lba0": 0, "lba1": 0, "lba2": 0, "drive": 0, "prev": 0,
         "word": 0, "sector": 0, "left": 0, "drq": 0, "alto": 0, "baixoW": 0, "disk": {}}

    def m(i, kind):
        s = [int(i["sel"] and i["a"] == k) for k in range(8)]
        if kind == "clock":
            c = i["data"]
            dado = s[0] or (s[1] and d["alto"])
            go = s[7] and i["wr"] and (c & 0b11001110) == 0 and c & 0x20
            acc = int(bool(dado and (i["rd"] or i["wr"])))
            fim = d["prev"] and not acc and d["drq"]
            step = fim and d["alto"]
            sec_end = step and d["word"] == 255
            left_dec = (d["left"] - 1) & 0xFF
            done = sec_end and left_dec == 0
            if dado and i["wr"]:
                if not d["alto"]:
                    d["baixoW"] = c
                elif d["drq"]:
                    d["disk"][(d["sector"], d["word"])] = c << 8 | d["baixoW"]
            d["alto"] = int(bool(d["alto"] ^ bool(fim) and not go and not i["reset"]))
            word = 0 if go else (d["word"] + 1) & 0xFF if step else d["word"]
            sector = (d["lba1"] << 8 | d["lba0"]) if go else \
                (d["sector"] + 1) & 0xFFFF if sec_end else d["sector"]
            left = d["count"] if go else left_dec if sec_end else d["left"]
            d["drq"] = int(bool(go or (d["drq"] and not done)) and not i["reset"])
            d["word"], d["sector"], d["left"], d["prev"] = word, sector, left, acc
            for k, n in ((2, "count"), (3, "lba0"), (4, "lba1"), (5, "lba2"), (6, "drive")):
                if s[k] and i["wr"]:
                    d[n] = c
        if not i["sel"]:
            return {"dataOut": 0}
        a = i["a"]
        if a == 0 or a == 1:
            w = d["disk"].get((d["sector"], d["word"]), 0)
            v = w >> 8 if d["alto"] else w & 0xFF if a == 0 else 0
        elif a == 7:
            v = 0x50 | d["drq"] << 3
        else:
            v = d[{2: "count", 3: "lba0", 4: "lba1", 5: "lba2", 6: "drive"}[a]]
        return {"dataOut": v}

    z = {"sel": 0, "a": 0, "wr": 0, "rd": 0, "data": 0, "reset": 0}

    def st_(kind="clock", **kw):
        x = dict(z)
        x.update(kw)
        return (x, kind)

    def reg(a, v):
        return st_(sel=1, a=a, wr=1, data=v)

    steps = [st_(reset=1), st_(sel=1, a=7)]
    # gravar: 2 setores a partir do LBA 5 (comando 30h)
    steps += [reg(2, 2), reg(3, 5), reg(4, 0), reg(5, 0), reg(6, 0xE0), reg(7, 0x30), st_(sel=1, a=7)]
    for n in range(512):
        steps.append(st_(sel=1, a=0, wr=1, data=Ri.getrandbits(8)))
        steps.append(st_() if n % 64 else st_(sel=1, a=7))   # de vez em quando lê o status
        # o byte alto, em 1F1h (OUT DX,AX) ou de novo em 1F0h (dois OUT DX,AL)
        steps.append(st_(sel=1, a=int(n % 5 != 0), wr=1, data=Ri.getrandbits(8)))
        steps.append(st_())
    steps.append(st_(sel=1, a=7))                              # DRQ desligado
    # ler: 1 setor no LBA 6 (comando 21h); lê o status e registradores no meio
    steps += [reg(2, 1), reg(3, 6), reg(7, 0x21)]
    for n in range(256):
        steps.append(st_(sel=1, a=0, rd=1))
        steps.append(st_())
        steps.append(st_(sel=1, a=int(n % 7 != 0), rd=1))
        if n % 50 == 7:
            steps.append(st_("eval", sel=1, a=0, rd=1))        # leitura sem clock
            steps.append(st_(sel=1, a=Ri.choice([2, 3, 4, 7])))
        steps.append(st_())
    steps.append(st_(sel=1, a=7))
    # comando desconhecido (ECh) não liga o DRQ; acesso ao dado sem DRQ não avança
    steps += [reg(7, 0xEC), st_(sel=1, a=7), st_(sel=1, a=0, rd=1), st_(), st_(sel=1, a=0)]
    # 1F1h sem byte pendente é o registrador de erro: 0, e não avança
    steps += [reg(3, 5), reg(7, 0x20), st_(sel=1, a=1, rd=1), st_()]
    # ler de novo o LBA 5: 3 bytes, um comando novo, mais 3, depois reset no meio do comando
    for _ in range(2):
        steps += [reg(3, 5), reg(7, 0x20)]
        for _ in range(3):
            steps += [st_(sel=1, a=0, rd=1), st_(sel=1, a=0, rd=1), st_()]
    steps += [st_(sel=1, a=0), st_(reset=1), st_(sel=1, a=7)]
    # registradores com valores aleatórios
    for _ in range(20):
        steps.append(st_(Ri.choice(["clock", "eval"]), sel=Ri.randint(0, 1), a=Ri.randint(1, 7),
                         wr=int(Ri.random() < 0.5), data=Ri.getrandbits(8) & 0x4E))
    clocked_test("IDE", [("sel", 1), ("a", 3), ("wr", 1), ("rd", 1), ("data", 8), ("reset", 1)],
                 [("dataOut", 8)], steps, m)


if __name__ == "__main__":
    t_roms()
    t_control()
    t_computer()
    t_layer1()
    t_adder()
    t_small()
    t_shifter()
    t_dadj()
    t_alu()
    t_layer3()
    t_ide()
    print("testes gerados em hdl/")
