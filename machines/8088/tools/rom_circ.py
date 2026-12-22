#!/usr/bin/env python3
"""Regera as ROMs de microcódigo do logisim/computador8086.circ a partir do HDL.

Uso: rom_circ.py [--verifica] [arquivo.circ]

As quatro ROMs (UcodeROM, DispatchROM, TranslationROM, GroupDecodeROM) são
redes de Mux/And geradas por tools/uasm.py em hdl/*.hdl. Depois de mudar o
microcódigo, rode uasm.py e este script: ele refaz o miolo de cada
<circuit name="...ROM"> (uma célula por parte do HDL, ligada por túneis com
os nomes dos fios) e mantém o resto do .circ como está: os pinos, o título, a
aparência do bloco (<appear>) e todos os outros circuitos.

--verifica  depois de regerar, roda cada ROM no Logisim (logisim-evolution
            --tty table) e compara a tabela-verdade inteira com o HDL avaliado
            em Python.
"""
import math
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
HDL = os.path.join(ROOT, "hdl")
CIRC = os.path.join(ROOT, "logisim", "computador8086.circ")
ROMS = ["UcodeROM", "DispatchROM", "TranslationROM", "GroupDecodeROM"]
# o logisim-evolution do snap só lê arquivos dentro da pasta dele
SNAPDIR = os.path.expanduser("~/snap/logisim-evolution/common/rom_circ")

PITCH_X, PITCH_Y = 200, 100
FONT = '<a name="labelfont" val="SansSerif plain 12"/>'


# ----------------------------------------------------------------------------
# HDL
# ----------------------------------------------------------------------------
def le_hdl(chip):
    s = re.sub(r"//[^\n]*|/\*.*?\*/", "", open(os.path.join(HDL, chip + ".hdl")).read(), flags=re.S)

    def decl(kind):
        m = re.search(r"\b%s\b(.*?);" % kind, s, re.S)
        out = []
        for d in m.group(1).split(","):
            mm = re.match(r"\s*(\w+)(?:\[(\d+)\])?\s*$", d)
            out.append((mm.group(1), int(mm.group(2) or 1)))
        return out

    parts = []
    for tipo, args in re.findall(r"\b(Mux|And)\s*\((.*?)\)\s*;", s.split("PARTS:")[1], re.S):
        con = [tuple(x.strip() for x in a.split("=")) for a in args.split(",")]
        parts.append((tipo, con))
    return decl("IN"), decl("OUT"), parts


def sinal(v):
    """Nome do túnel (ou constante) de uma ligação do HDL: x[3] -> x_3."""
    if v in ("true", "false"):
        return v
    m = re.match(r"^(\w+)\[(\d+)\]$", v)
    if m:
        return "%s_%s" % m.groups()
    if not re.match(r"^\w+$", v):
        raise SystemExit("ligação não suportada: %s" % v)
    return v


def avalia(ins, outs, parts, entrada):
    """Avalia a rede (as partes vêm em ordem topológica, como o uasm gera)."""
    val = {"true": 1, "false": 0}
    for nome, w in ins:
        for i in range(w):
            val["%s_%d" % (nome, i) if w > 1 else nome] = (entrada[nome] >> i) & 1
    for tipo, con in parts:
        g = {}
        for pin, v in con:
            if pin != "out":
                g[pin] = val[sinal(v)]
        r = (g["b"] if g["sel"] else g["a"]) if tipo == "Mux" else (g["a"] & g["b"])
        for pin, v in con:
            if pin == "out":
                val[sinal(v)] = r
    res = {}
    for nome, w in outs:
        res[nome] = sum(val["%s_%d" % (nome, i) if w > 1 else nome] << i for i in range(w))
    return res


# ----------------------------------------------------------------------------
# Logisim
# ----------------------------------------------------------------------------
def tunel(x, y, face, nome, w=1):
    larg = '<a name="width" val="%d"/>' % w if w > 1 else ""
    return ('<comp lib="0" loc="(%d,%d)" name="Tunnel"><a name="facing" val="%s"/>'
            '<a name="label" val="%s"/>%s%s</comp>' % (x, y, face, nome, FONT, larg))


def fio(x1, y1, x2, y2):
    return '<wire from="(%d,%d)" to="(%d,%d)"/>' % (x1, y1, x2, y2)


def fonte(x, y, s):
    """Entrada de uma porta em (x, y), alimentada por constante ou túnel 20 px à esquerda."""
    L = [fio(x, y, x - 20, y)]
    if s in ("true", "false"):
        L.append('<comp lib="0" loc="(%d,%d)" name="Constant"><a name="facing" val="east"/>'
                 '<a name="value" val="0x%d"/></comp>' % (x - 20, y, s == "true"))
    else:
        L.append(tunel(x - 20, y, "east", s))
    return L


def splitter(x, y, w):
    bits = "".join('<a name="bit%d" val="%d"/>' % (i, i) for i in range(w))
    return ('<comp lib="0" loc="(%d,%d)" name="Splitter"><a name="facing" val="east"/>'
            '<a name="appear" val="right"/><a name="fanout" val="%d"/><a name="incoming" val="%d"/>'
            '<a name="spacing" val="2"/>%s</comp>' % (x, y, w, w, bits))


def gera_corpo(ins, outs, parts, pinos):
    """pinos: {nome: (x, y, linha_xml)} dos pinos atuais. Devolve (linhas, pinos_novos)."""
    esq = max(x for n, (x, y, _) in pinos.items() if n in dict(ins))
    x0, y0 = esq + 240, 120
    linhas_grade = max(28, int(math.ceil(math.sqrt(len(parts) / 2.0))))
    L, alias = [], []
    for k, (tipo, con) in enumerate(parts):
        X = x0 + (k // linhas_grade) * PITCH_X
        Y = y0 + (k % linhas_grade) * PITCH_Y
        c = {}
        saidas = []
        for pin, v in con:
            if pin == "out":
                saidas.append(sinal(v))
            else:
                c[pin] = sinal(v)
        if tipo == "Mux":
            L.append('<comp lib="2" loc="(%d,%d)" name="Multiplexer"><a name="select" val="1"/></comp>'
                     % (X, Y))
            L += fonte(X - 30, Y - 10, c["a"]) + fonte(X - 30, Y + 10, c["b"])
            L += [fio(X - 20, Y + 20, X - 20, Y + 40), tunel(X - 20, Y + 40, "north", c["sel"])]
        else:
            L.append('<comp lib="1" loc="(%d,%d)" name="AND Gate"></comp>' % (X, Y))
            L += fonte(X - 50, Y - 20, c["a"]) + fonte(X - 50, Y + 20, c["b"])
        L += [fio(X, Y, X + 20, Y), tunel(X + 20, Y, "west", saidas[0])]
        alias += [(saidas[0], s) for s in saidas[1:]]
    direita = x0 + ((len(parts) - 1) // linhas_grade) * PITCH_X
    SX, y = direita + 380, 100
    for de, para in alias:                       # um fio com dois nomes
        L += [tunel(SX, y, "east", de), fio(SX, y, SX + 40, y), tunel(SX + 40, y, "west", para)]
        y += 50
    for nome, w in ins + outs:                   # barramento <-> bits
        if w == 1:
            continue
        L += [tunel(SX, y, "east", nome, w), splitter(SX, y, w)]
        for i in range(w):
            yy = y + 10 + 20 * i
            L += [fio(SX + 20, yy, SX + 40, yy), tunel(SX + 40, yy, "west", "%s_%d" % (nome, i))]
        y += 20 * w + 40
    # pinos: mesma posição, salvo os de saída que a grade nova alcançou
    novos = {}
    for nome, w in ins:
        x, yp, xml = pinos[nome]
        novos[nome] = (x, yp, xml)
        L += [xml, fio(x, yp, x + 20, yp), tunel(x + 20, yp, "west", nome, w)]
    xs = max(min(pinos[n][0] for n, _ in outs), SX + 300)
    for nome, w in outs:
        x, yp, xml = pinos[nome]
        if x < xs:
            xml = xml.replace('loc="(%d,%d)"' % (x, yp), 'loc="(%d,%d)"' % (xs, yp))
            x = xs
        novos[nome] = (x, yp, xml)
        L += [xml, fio(x - 20, yp, x, yp), tunel(x - 20, yp, "east", nome, w)]
    return L, novos


def regera(circ):
    s = open(circ, encoding="utf-8").read()
    for chip in ROMS:
        ins, outs, parts = le_hdl(chip)
        m = re.search(r'(<circuit name="%s">\n)(.*?)(\n  </circuit>)' % chip, s, re.S)
        if not m:
            raise SystemExit("%s: circuito %s não encontrado" % (circ, chip))
        corpo = m.group(2)
        ap = re.search(r"\n *<appear>.*?</appear>", corpo, re.S)
        resto = corpo[:ap.start()] + corpo[ap.end():]
        cab = [l for l in resto.split("\n") if l.strip().startswith("<a ")]
        textos = [l.strip() for l in resto.split("\n") if 'name="Text"' in l]
        pinos = {}
        for l in resto.split("\n"):
            if 'name="Pin"' in l:
                pm = re.search(r'loc="\((\d+),(\d+)\)".*?name="label" val="(\w+)"', l)
                pinos[pm.group(3)] = (int(pm.group(1)), int(pm.group(2)), l.strip())
        faltam = {n for n, _ in ins + outs} - set(pinos)
        if faltam:
            raise SystemExit("%s: faltam os pinos %s no .circ" % (chip, sorted(faltam)))
        L, novos = gera_corpo(ins, outs, parts, pinos)
        appear = ap.group(0)
        for nome, (x, y, _) in novos.items():
            ox, oy, _ = pinos[nome]
            appear = appear.replace('pin="%d,%d"' % (ox, oy), 'pin="%d,%d"' % (x, y))
        novo = "\n".join(cab + ["    " + l for l in L + textos]) + appear
        s = s[:m.start(2)] + novo + s[m.end(2):]
        print("  %-15s %4d partes" % (chip, len(parts)))
    open(circ, "w", encoding="utf-8").write(s)


def verifica(circ):
    os.makedirs(SNAPDIR, exist_ok=True)
    copia = os.path.join(SNAPDIR, "c.circ")
    shutil.copy(circ, copia)
    ok = True
    for chip in ROMS:
        ins, outs, parts = le_hdl(chip)
        r = subprocess.run(["logisim-evolution", "--tty", "table", "--toplevel-circuit", chip, copia],
                           capture_output=True, text=True, cwd=SNAPDIR)
        linhas = [l.split() for l in r.stdout.splitlines() if l.strip()]
        if not linhas:
            print("  %-15s ERRO: o Logisim não gerou a tabela\n%s" % (chip, r.stderr[-2000:]))
            ok = False
            continue
        cab = linhas[0]
        larg = dict(ins + outs)
        n, erros = 0, 0
        for lin in linhas[1:]:
            v = {}
            for nome, tok in zip(cab, lin):
                v[nome] = int(tok, 16) if tok.startswith("0x") else int(tok, 2)
            esp = avalia(ins, outs, parts, v)
            if any(esp[o] != v[o] for o, _ in outs):
                erros += 1
            n += 1
        total = 1 << sum(w for _, w in ins)
        bom = erros == 0 and n == total
        ok &= bom
        print("  %-15s %s: %d de %d entradas iguais ao HDL" % (chip, "ok" if bom else "FALHA", n - erros, total))
    shutil.rmtree(SNAPDIR, ignore_errors=True)
    return ok


def main():
    args = [a for a in sys.argv[1:] if a != "--verifica"]
    circ = os.path.abspath(args[0]) if args else CIRC
    print("regerando as ROMs de %s:" % os.path.relpath(circ, ROOT))
    regera(circ)
    if "--verifica" in sys.argv:
        print("conferindo no Logisim (tabela-verdade inteira):")
        if not verifica(circ):
            sys.exit(1)


if __name__ == "__main__":
    main()
