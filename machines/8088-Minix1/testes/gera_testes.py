#!/usr/bin/env python3
"""Gera os testes (.tst + .cmp) dos chips novos: FDC765, DMA8237 e PortasPC.

Como no 8088, os valores esperados vêm de modelos em Python escritos a partir dos
comentários dos .hdl, não do circuito. Rodam com tools/testa.py.
"""
import importlib.util
import os
import random

AQUI = os.path.dirname(os.path.abspath(__file__))
_s = importlib.util.spec_from_file_location(
    "gera8088", os.path.join(AQUI, "..", "..", "8088", "testes", "gera_testes.py"))
g = importlib.util.module_from_spec(_s)
_s.loader.exec_module(g)
g.HDL = os.path.join(AQUI, "..", "hdl")
R = random.Random(765)


def vizinhas(porta):
    """As 16 portas que diferem dela em um bit só: a decodificação não pode confundi-las."""
    return [porta ^ 1 << k for k in range(16)]


def grava(chip, ins, outs, passos, modelo, show=None):
    """O modelo devolve as saídas depois do clock, com as mesmas entradas."""
    g.write_test(chip, ins, outs, [(p, "clock") for p in passos], lambda i: modelo(i, "clock"), show=show)


# ----------------------------------------------------------------------------
class DMA:
    def __init__(s):
        s.e = s.c = s.pag = 0
        s.segundo = s.para_mem = s.antes = 0
        s.masc = 0

    def saidas(s, i):
        vai = int(i["dreq"] and not s.masc and not s.antes)
        return {"dack": vai, "tc": int(vai and s.c == 0), "paraMem": s.para_mem, "addr": s.e, "pagina": s.pag}

    def __call__(s, i, _):
        o = s.saidas(i)
        p, d, seg = i["port"], i["data"], s.segundo
        if o["dack"]:
            s.e, s.c = s.e + 1 & 0xFFFF, s.c - 1 & 0xFFFF
            if o["tc"]:
                s.masc = 1
        if i["wr"]:
            if p < 8:
                s.segundo ^= 1
            if p == 4:
                s.e = s.e & 0xFF | d << 8 if seg else s.e & 0xFF00 | d
            if p == 5:
                s.c = s.c & 0xFF | d << 8 if seg else s.c & 0xFF00 | d
            if p == 0x0A and d & 3 == 2:
                s.masc = d >> 2 & 1
            if p == 0x0B and d & 3 == 2:
                s.para_mem = d >> 2 & 1
            if p == 0x0C:
                s.segundo = 0
            if p == 0x81:
                s.pag = d & 15
        if i["reset"]:
            s.segundo, s.masc = 0, 1
        s.antes = o["dack"]
        return s.saidas(i)


def t_dma():
    ins = [("port", 16), ("wr", 1), ("data", 8), ("dreq", 1), ("reset", 1)]
    base = dict(port=0, wr=0, data=0, dreq=0, reset=0)
    P = [dict(base, reset=1)]

    def w(p, d, **k):
        P.append(dict(base, port=p, wr=1, data=d, **k))
    for modo, end, pag, n in ((0x46, 0xFFFC, 3, 6), (0x4A, 0x1234, 9, 1), (0x46, 0x00FE, 0, 5)):
        w(0x0C, 0x55)
        w(0x0B, modo)
        w(0x04, end & 255)
        w(0x04, end >> 8)
        w(0x81, pag)
        w(0x05, n - 1 & 255)
        w(0x05, n - 1 >> 8)
        P += [dict(base, dreq=1)] * 2                       # ainda bloqueado
        w(0x0A, 2, dreq=1)
        P += [dict(base, dreq=int(R.random() < .8)) for _ in range(3 * n + 6)]
    # não podem mexer no canal 2: outro canal, portas vizinhas, ff no meio do caminho
    w(0x0A, 1), w(0x0B, 0x47), w(0x91, 5), w(0x104, 7), w(0x0E, 0), w(0x82, 7)
    P += [dict(base, dreq=1)] * 3
    w(0x04, 0xAA), w(0x0C, 0), w(0x04, 0xBB), w(0x04, 0xCC)
    P.append(base)
    # endereço e contagem intercalados, uma porta vizinha de cada, e só então a transferência
    w(0x0C, 0), w(0x0B, 0x46), w(0x81, 6)
    w(0x05, 0x03), w(0x05, 0x00), w(0x04, 0x20), w(0x04, 0x51)
    for porta in (0x04, 0x05, 0x0A, 0x0B, 0x0C, 0x81):
        for v in vizinhas(porta):
            if v > 0x0F and v != 0x81:
                w(v, 0x4A if porta == 0x0B else 0x02 if porta == 0x0A else 0xE9)
    w(0x04, 0x77), w(0x0A, 2)                               # sobra o byte alto por escrever
    P += [dict(base, dreq=1, data=0xFF)] * 12
    w(0x0A, 0), w(0x0A, 3), w(0x0A, 1), w(0x0B, 0x48), w(0x0B, 0x4B)      # canais 0, 3 e 1
    P += [dict(base, dreq=1)] * 3
    w(0x0C, 0), w(0x05, 0x02), w(0x05, 0x01), w(0x0A, 2)    # 259 bytes: a contagem usa o byte alto
    P += [dict(base, dreq=1)] * 524
    grava("DMA8237", ins, [("dack", 1), ("tc", 1), ("paraMem", 1), ("addr", 16), ("pagina", 4)], P, DMA())


# ----------------------------------------------------------------------------
class FDC:
    ESPERA = 4096

    def __init__(s, disco):
        s.d = disco                       # 64 setores (o Disk do simulador oficial)
        s.motor = 0
        s.lig_p = 0
        s.zera()
        s.uni = s.cil = s.c = s.h = s.r = s.eot = s.st0 = s.st1 = s.cmd = s.baixo = 0
        s.um = 0

    def zera(s):
        s.fase, s.n, s.espera, s.pend, s.ct = "cmd", 0, 0, 0, 0
        s.lendo = 0

    def lba(s, i):
        q = i["discoB"] if s.uni & 1 else i["discoA"]
        return (q << 10 | ((s.c & 0x7F) * 2 + (s.h & 1)) * 9 + s.r - 1 & 0x3FF) & 63

    def resultado(s):
        if s.cmd & 31 in (5, 6):
            return [s.st0, s.st1, 0, s.c, s.h, s.r, 2]
        return [s.st0] if s.um else [s.st0, s.cil]

    def saidas(s, i):
        o = dict(dataOut=0, dreq=int(s.fase == "exec" and not s.espera), discoByte=0,
                 irq=int(s.pend and s.motor >> 3 & 1))
        if i["port"] == 0x3F4:
            o["dataOut"] = (s.fase != "exec") << 7 | (s.fase == "resp") << 6 | \
                (s.fase != "cmd" or s.n > 0) << 4
        if i["port"] == 0x3F5 and s.fase == "resp":
            o["dataOut"] = s.resultado()[s.n]
        o["discoByte"] = s.d[s.lba(i)][s.ct & 511]
        return o

    def fim_dados(s, erro, st1):
        s.st0 = 0x40 * erro | (s.h & 1) << 2 | s.uni & 3
        s.st1, s.fase, s.n, s.pend = st1, "resp", 0, 1

    def __call__(s, i, _):
        p, d = i["port"], i["data"]
        ligada = s.motor >> 2 & 1
        acorda = ligada and not s.lig_p
        s.lig_p = ligada
        arma = False
        zerado = i["reset"] or not ligada
        if s.espera:
            s.ct += 1
            if s.ct == s.ESPERA + 1:
                s.espera, s.ct = 0, 0
                if s.fase != "exec":
                    s.pend = 1
                elif s.c >= 40 or s.h > 1 or not 1 <= s.r <= 9:
                    s.fim_dados(1, 4)
        elif s.fase == "exec" and i["dack"]:
            lba, k = s.lba(i), s.ct & 511
            if s.cmd & 31 == 5:
                if k & 1:
                    s.d[lba][k - 1], s.d[lba][k] = s.baixo, i["memByte"]
                else:
                    s.baixo = i["memByte"]
            s.ct += 1
            if k == 511 or i["tc"]:
                s.ct = 0
                ultimo = s.r == s.eot and (s.h & 1 or not s.cmd >> 7)
                h = s.h
                if i["tc"]:
                    s.fim_dados(0, 0)
                elif ultimo:
                    s.fim_dados(1, 0x80)
                if s.r == s.eot:
                    s.r = 1
                    s.c += bool(ultimo)
                    s.h = (h & 1) ^ (s.cmd >> 7)
                else:
                    s.r += 1
        lendo = int(p == 0x3F5 and i["rd"] and s.fase == "resp")
        if s.lendo and not lendo and s.fase == "resp":      # acabou de ler um byte
            if s.cmd & 31 in (5, 6):
                s.pend = 0
            s.n += 1
            if s.n == len(s.resultado()):
                s.fase, s.n = "cmd", 0
        s.lendo = lendo
        if i["wr"] and p == 0x3F5 and s.fase == "cmd":
            if s.n == 0:
                s.cmd = d
            op = s.cmd & 31
            if s.n == 1:
                s.uni = d & 7
            if op in (5, 6) or s.n == 2:
                if s.n == 2: s.c = d
                if s.n == 3: s.h = d
                if s.n == 4: s.r = d
                if s.n == 6: s.eot = d
            tam = {5: 9, 6: 9, 0x0F: 3, 3: 3, 7: 2}.get(op, 1)
            s.n += 1
            if s.n == tam:
                s.n = 0
                if op in (5, 6):
                    s.fase, arma = "exec", True
                elif op in (7, 0x0F):
                    s.cil = d if op == 0x0F else 0
                    s.st0, arma = 0x20 | (s.uni if op == 0x0F else d) & 3, True
                elif op != 3:
                    s.um = int(not (op == 8 and s.pend))
                    if s.um:
                        s.st0 = 0x80
                    if op == 8:
                        s.pend = 0
                    s.fase = "resp"
        if acorda:
            s.st0, arma = 0xC0, True
        if arma:
            s.espera, s.ct = 1, 0
        if zerado:
            s.zera()
        if i["wr"] and p == 0x3F2:
            s.motor = d
        if i["reset"]:
            s.motor = 0
        return s.saidas(i)


def t_fdc():
    ins = [("port", 16), ("wr", 1), ("rd", 1), ("data", 8), ("dack", 1), ("tc", 1), ("memByte", 8),
           ("discoA", 2), ("discoB", 2), ("reset", 1)]
    base = dict(port=0, wr=0, rd=0, data=0, dack=0, tc=0, memByte=0, discoA=0, discoB=0, reset=0)
    disco = [bytearray(512) for _ in range(64)]
    P = [dict(base, reset=1), dict(base, port=0x3F4)]

    def w(d, p=0x3F5):
        P.append(dict(base, port=p, wr=1, data=d))
        P.append(dict(base, port=0x3F4, rd=1))

    def le(n):
        for _ in range(n):
            P.extend([dict(base, port=0x3F5, rd=1)] * 2 + [dict(base, port=0x3F4, rd=1)])

    def espera():
        P.extend([dict(base, port=0x3F4)] * (FDC.ESPERA + 2))

    def dados(n, tc=True):
        for k in range(n):
            P.append(dict(base, dack=1, tc=int(tc and k == n - 1), memByte=R.getrandbits(8)))
            if R.random() < .1:
                P.append(base)

    def rw(op, uni, c, h, r, eot=9):
        for b in (op, uni, c, h, r, 2, eot, 0x2A, 0xFF):
            w(b)
        espera()
    w(0x0C, 0x3F2)                                            # sai do reinício
    espera()
    w(0x08), le(2)
    w(0x08), le(1)                                            # nada de novo: 80h
    w(0x03), w(0xDF), w(0x02)
    w(0x07), w(0x01), espera(), w(0x08), le(2)
    w(0x0F), w(0x04), w(0x02), espera(), w(0x08), le(2)
    w(0x1F), le(1)                                            # comando inválido
    rw(0xC5, 0, 0, 0, 9), dados(1024), le(7)                  # troca de cabeça no meio
    rw(0xE6, 0, 0, 0, 9), dados(1024), le(7)
    rw(0xE6, 4, 0, 1, 9), dados(512), le(7)                   # próximo: outro cilindro
    rw(0xE6, 4, 0, 1, 9), dados(512, tc=False), le(7)         # acabou antes do DMA
    rw(0x46, 1, 0, 0, 1), dados(512), le(7)
    for c, h, r in ((40, 0, 1), (0, 0, 10), (0, 0, 0), (0, 2, 1), (64, 0, 1)):
        rw(0xE6, 0, c, h, r), le(7)                           # setores que não existem
    for c in (8, 32, 39):                                     # e os que existem, até o último
        rw(0xE6, 0, c, 0, 2), dados(512), le(7)
    w(0x08), le(1), w(0x08, 0x3F2), w(0x0C, 0x3F2), espera(), w(0x08), le(2)
    w(0x08, 0x3F2), w(0x08, 0x3F2)
    w(0x04, 0x3F2), espera()                                  # interrupção bloqueada
    w(0x0C, 0x3F2), w(0x08), le(2)
    for desliga in (dict(port=0x3F2, wr=1, data=0x08), dict(reset=1)):   # no meio de um comando
        w(0x0F), w(0x01)
        P.append(dict(base, **desliga)), P.extend([dict(base, port=0x3F4)] * 3)
        w(0x0C, 0x3F2), espera(), w(0x08), le(2)
    for porta in (0x3F2, 0x3F5):                              # portas vizinhas: nada acontece
        for v in vizinhas(porta):
            if v not in (0x3F2, 0x3F4, 0x3F5):
                w(0x00 if porta == 0x3F2 else 0x08, v)
    w(0x08)                                                   # e, com resultado à espera, leituras
    for v in vizinhas(0x3F5) + vizinhas(0x3F4):
        if v not in (0x3F4, 0x3F5):
            P.append(dict(base, port=v, rd=1))
    le(1)
    modelo = FDC(disco)

    def m(i, k):
        o = modelo(i, k)
        return o
    # as esperas longas só valem uma linha no .cmp a cada 512 clocks
    g.R.seed(1)
    linhas(P, ins, [("dataOut", 8), ("dreq", 1), ("discoByte", 8), ("irq", 1)], m)


def linhas(passos, ins, outs, modelo):
    """Como g.write_test, mas repetições longas viram 'repeat n { tick, tock; }'."""
    show = ["port", "wr", "rd", "data", "dack", "tc", "memByte"]
    cols = [c for c in ins if c[0] in show] + outs
    tst = ["// Gerado por testes/gera_testes.py", "load FDC765.hdl,", "output-file FDC765.out,",
           "compare-to FDC765.cmp,", "output-list " + " ".join("%s%s" % (n, g.fmt(w)) for n, w in cols) + ";", ""]
    cmp_ = ["|" + "|".join(g.head(n, w) for n, w in cols) + "|"]
    k = 0
    while k < len(passos):
        p, n = passos[k], 1
        while k + n < len(passos) and passos[k + n] == p:
            n += 1
        sets = ", ".join("set %s %s" % (a, ("%%X%X" % p[a]) if w > 1 else p[a]) for a, w in ins)
        if n > 20:
            tst += ["%s;" % sets, "repeat %d { tick, tock; }" % (n - 3)]
            for _ in range(n - 3):
                modelo(p, "clock")
            n, k = 3, k + n - 3
        for _ in range(n):
            o = dict(p, **modelo(p, "clock"))
            tst.append("%s, tick, tock, output;" % sets)
            cmp_.append("|" + "|".join(g.cell(o[a], w) for a, w in cols) + "|")
        k += n
    open(os.path.join(g.HDL, "FDC765.tst"), "w").write("\n".join(tst) + "\n")
    open(os.path.join(g.HDL, "FDC765.cmp"), "w").write("\n".join(cmp_) + "\n")


# ----------------------------------------------------------------------------
def t_portas():
    st = dict(b=0, idx=0, regs=[0] * 16, pisca=0, troca=0, lendo=0)

    def saidas(i):
        p, o = i["port"], 0
        if p == 0x60: o = i["scan"]
        if p == 0x61: o = st["b"]
        if p == 0x3DA: o = i["foraDaTela"] << 3 | st["troca"]
        if p == 0x3D5 and st["idx"] in (14, 15): o = st["regs"][st["idx"]]
        r = st["regs"]
        return dict(dataOut=o, lido=int(p == 0x60 and i["rd"]), cursor=r[14] << 8 | r[15],
                    inicio=r[12] << 8 | r[13], forma=r[10] << 8 | r[11], pisca=st["pisca"])

    def m(i, _):
        p, d = i["port"], i["data"]
        if i["wr"]:
            if p == 0x61: st["b"] = d
            if p == 0x3D4: st["idx"] = d & 15
            if p == 0x3D5 and st["idx"] >= 8: st["regs"][st["idx"]] = d
            if p == 0x3D8: st["pisca"] = d >> 5 & 1
        le = int(p == 0x3DA and i["rd"])
        st["troca"] ^= int(le and not st["lendo"])
        st["lendo"] = le
        return saidas(i)
    ins = [("port", 16), ("wr", 1), ("rd", 1), ("data", 8), ("scan", 8), ("foraDaTela", 1)]
    base = dict(port=0, wr=0, rd=0, data=0, scan=0, foraDaTela=0)
    P = [dict(base, port=0x3D4, wr=1, data=k) if j == 0 else dict(base, port=0x3D5, wr=1, data=R.getrandbits(8))
         for k in range(10, 16) for j in (0, 1)]
    P += [dict(base, port=0x61, wr=1, data=0), dict(base, port=0x3D8, wr=1, data=0), base]
    portas = [0x60, 0x61, 0x3D4, 0x3D5, 0x3D8, 0x3DA, 0x62, 0x160, 0x3F2, 0x21, 0x7DA, 0x3B4, 0x20]
    for _ in range(200):
        a = R.random()
        P.append(dict(port=R.choice(portas), wr=int(a < .4), rd=int(a > .6), data=R.getrandbits(8),
                      scan=R.getrandbits(8), foraDaTela=R.randint(0, 1)))
    for porta in (0x60, 0x61, 0x3D4, 0x3D5, 0x3D8, 0x3DA):
        for v in vizinhas(porta):
            P.append(dict(base, port=v, wr=1, data=R.getrandbits(8), scan=0x5A))
            P.append(dict(base, port=v, rd=1, scan=0xA5, foraDaTela=1))
            P += [dict(base, port=q, scan=0x3C) for q in (0x61, 0x3D5)]
    for k in range(16):                                       # só 14 e 15 podem ser lidos
        P += [dict(base, port=0x3D4, wr=1, data=k), dict(base, port=0x3D5, rd=1)]
    # o que o .hdl não promete antes da primeira escrita fica fora da comparação
    grava("PortasPC", ins, [("dataOut", 8), ("lido", 1), ("cursor", 16), ("inicio", 16), ("forma", 16),
                            ("pisca", 1)], P, m)


if __name__ == "__main__":
    t_dma()
    t_fdc()
    t_portas()
    print("testes gerados em hdl/")
