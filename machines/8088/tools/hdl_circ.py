#!/usr/bin/env python3
"""Gera circuitos do logisim/computador8088.circ a partir dos .hdl.

Uso: hdl_circ.py [--circ arquivo.circ] Chip [Chip ...]

Cada chip vira um <circuit> no mesmo estilo do resto do arquivo: uma célula
por parte do HDL, na ordem do HDL, ligada por túneis com os nomes dos fios.
Os chips do curso viram componentes nativos do Logisim (Mux16 -> Multiplexer
de 16 bits, Bit -> Register de 1 bit, DFF -> D Flip-Flop...); os chips deste
projeto viram subcircuitos. Pinos com faixas de bits (x[0..7]=y) passam por
splitters numa coluna à direita. Os registradores mudam na borda de descida
de um Clock próprio do circuito, como nos outros circuitos do arquivo.

Se o circuito já existe no .circ, é substituído; senão é acrescentado no fim.
A aparência do bloco (<appear>) é gerada: entradas à esquerda e saídas à
direita, de 20 em 20, como nos outros blocos.

O Disk não vem do hdl/Disk.hdl (que só serve ao simulador oficial): no Logisim
ele é uma RAM de 2 MB (1M palavras), endereçada por {setor[0..11], palavra}.
A RAM começa vazia; para pôr uma imagem de disco nela, use o menu da RAM
(botão direito > Load Image) com o arquivo de tools/disco_logisim.py.
"""
import argparse
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
N2T = os.path.abspath(os.path.join(ROOT, "..", "hack"))
sys.path.insert(0, os.path.join(N2T, "fpga", "tools"))
import hdl2v  # noqa: E402

HDL_DIRS = [os.path.join(ROOT, "hdl")] + [os.path.join(N2T, "projects", d) for d in ("1", "2", "3/a")]
CIRC = os.path.join(ROOT, "logisim", "computador8088.circ")
IND = "  "
FONT = '<a name="labelfont" val="SansSerif plain 12"/>'

# ----------------------------------------------------------------------------
# Células nativas: XML do componente e posição de cada pino em relação ao loc.
# Lado: L = entrada (túnel à esquerda), R = saída (túnel à direita),
#       B = seletor embaixo (túnel apontando para cima).
# Extras: constantes fixas ligadas a pinos que o HDL não tem (clear, carry...).
# ----------------------------------------------------------------------------
def gate(name, w):
    a = '<a name="width" val="16"/>' if w == 16 else ""
    return '<comp lib="1" loc="(%%d,%%d)" name="%s">%s</comp>' % (name, a)


def two_in(name, w):
    return {"xml": gate(name, w), "pins": {"a": (-50, -20, "L", w), "b": (-50, 20, "L", w),
                                          "out": (0, 0, "R", w)}}


def mux(sel, w):
    a = '<a name="select" val="%d"/>' % sel + ('<a name="width" val="16"/>' if w == 16 else "")
    xml = '<comp lib="2" loc="(%%d,%%d)" name="Multiplexer">%s</comp>' % a
    n = 1 << sel
    x = -30 if sel == 1 else -40
    top = -10 if sel == 1 else -(n // 2) * 10
    pins = {k: (x, top + 10 * i if sel > 1 else (-10 if i == 0 else 10), "L", w)
            for i, k in enumerate("abcdefgh"[:n])}
    pins["sel"] = (-20, 20 if sel == 1 else 10 * (n // 2), "B", sel)
    pins["out"] = (0, 0, "R", w)
    return {"xml": xml, "pins": pins}


def dmux(sel):
    xml = '<comp lib="2" loc="(%%d,%%d)" name="Demultiplexer"><a name="select" val="%d"/></comp>' % sel
    n = 1 << sel
    pins = {"in": (0, 0, "L", 1), "sel": (20, 10 * (n // 2) if sel > 1 else 20, "B", sel)}
    for i, k in enumerate("abcdefgh"[:n]):
        pins[k] = (40 if sel > 1 else 30, (-(n // 2) * 10 + 10 * i) if sel > 1 else (-10 if i == 0 else 10),
                   "R", 1)
    return {"xml": xml, "pins": pins}


def register(w):
    xml = ('<comp lib="4" loc="(%%d,%%d)" name="Register"><a name="width" val="%d"/>'
           '<a name="trigger" val="falling"/><a name="label" val=""/></comp>' % w)
    return {"xml": xml, "pins": {"in": (0, 30, "L", w), "load": (0, 50, "L", 1),
                                 "clk": (0, 70, "L", 1), "out": (60, 30, "R", w)},
            "consts": [(30, 90, "north", 1, 0)]}


CELLS = {
    "Not": {"xml": gate("NOT Gate", 1), "pins": {"in": (-30, 0, "L", 1), "out": (0, 0, "R", 1)}},
    "Not16": {"xml": gate("NOT Gate", 16), "pins": {"in": (-30, 0, "L", 16), "out": (0, 0, "R", 16)}},
    "And": two_in("AND Gate", 1), "Or": two_in("OR Gate", 1), "Xor": two_in("XOR Gate", 1),
    "And16": two_in("AND Gate", 16), "Or16": two_in("OR Gate", 16),
    "Mux": mux(1, 1), "Mux16": mux(1, 16), "Mux4Way16": mux(2, 16), "Mux8Way16": mux(3, 16),
    "DMux": dmux(1), "DMux4Way": dmux(2), "DMux8Way": dmux(3),
    "DFF": {"xml": '<comp lib="4" loc="(%d,%d)" name="D Flip-Flop"><a name="trigger" val="falling"/>'
                   '<a name="appearance" val="logisim_evolution"/></comp>',
            "pins": {"in": (-10, 10, "L", 1), "clk": (-10, 50, "L", 1), "out": (50, 10, "R", 1)}},
    "Bit": register(1), "Register": register(16),
    "Add16": {"xml": '<comp lib="3" loc="(%d,%d)" name="Adder"><a name="width" val="16"/></comp>',
              "pins": {"a": (-40, -10, "L", 16), "b": (-40, 10, "L", 16), "out": (0, 0, "R", 16)},
              "consts": [(-20, -20, "south", 1, 0)]},
    # só no Disk do Logisim: RAM de 1M palavras (lê sem clock, grava na descida)
    "DiskRAM": {"xml": '<comp lib="4" loc="(%d,%d)" name="RAM"><a name="addrWidth" val="20"/>'
                       '<a name="dataWidth" val="16"/><a name="asyncread" val="true"/>'
                       '<a name="trigger" val="falling"/><a name="label" val="Disk"/>'
                       '<a name="labelvisible" val="true"/><a name="appearance" val="logisim_evolution"/></comp>',
                "pins": {"address": (0, 10, "L", 20), "load": (0, 50, "L", 1), "clk": (0, 70, "L", 1),
                         "in": (0, 90, "L", 16), "out": (240, 90, "R", 16)},
                "consts": [(0, 60, "east", 1, 1)]},
}
CLOCKED = {"DFF", "Bit", "Register", "DiskRAM"}

# O Disk do Logisim, escrito como HDL (o hdl/Disk.hdl é a versão do simulador oficial)
DISK = {"name": "Disk", "path": "hdl/Disk.hdl (no Logisim: RAM de 2 MB)",
        "ins": [("sector", 16), ("word", 8), ("in", 16), ("load", 1)], "outs": [("out", 16)],
        "parts": [{"chip": "DiskRAM", "conns": [
            (("address", (0, 7)), ("word", None)), (("address", (8, 19)), ("sector", (0, 11))),
            (("load", None), ("load", None)), (("in", None), ("in", None)), (("out", None), ("out", None))]}]}


# ----------------------------------------------------------------------------
# XML
# ----------------------------------------------------------------------------
def tunnel(x, y, facing, label, w):
    wa = '<a name="width" val="%d"/>' % w if w > 1 else ""
    return '<comp lib="0" loc="(%d,%d)" name="Tunnel"><a name="facing" val="%s"/><a name="label" val="%s"/>%s%s</comp>' \
        % (x, y, facing, label, FONT, wa)


def const(x, y, facing, w, v):
    wa = '<a name="width" val="%d"/>' % w if w > 1 else ""
    return '<comp lib="0" loc="(%d,%d)" name="Constant"><a name="facing" val="%s"/><a name="value" val="0x%x"/>%s</comp>' \
        % (x, y, facing, v, wa)


def wire(x1, y1, x2, y2):
    return '<wire from="(%d,%d)" to="(%d,%d)"/>' % (x1, y1, x2, y2)


def splitter(x, y, incoming, groups):
    """groups: lista de grupos; bits[i] = índice do grupo do bit i ou None."""
    bits = ["none"] * incoming
    for g, (lo, hi) in enumerate(groups):
        for b in range(lo, hi + 1):
            bits[b] = str(g)
    a = '<a name="facing" val="east"/><a name="appear" val="right"/><a name="fanout" val="%d"/>' \
        '<a name="incoming" val="%d"/>' % (len(groups), incoming)
    if len(groups) > 1:
        a += '<a name="spacing" val="2"/>'
    a += "".join('<a name="bit%d" val="%s"/>' % (i, v) for i, v in enumerate(bits))
    return '<comp lib="0" loc="(%d,%d)" name="Splitter">%s</comp>' % (x, y, a)


# ----------------------------------------------------------------------------
# Subcircuitos: pinos a partir do <appear> no .circ
# ----------------------------------------------------------------------------
def subcircuit_cell(circ, name):
    m = re.search(r'<circuit name="%s">(.*?)</circuit>' % re.escape(name), circ, re.S)
    if not m:
        return None
    body = m.group(1)
    pins = {}
    for pm in re.finditer(r'<comp lib="0" loc="\((\d+),(\d+)\)" name="Pin">(.*?)</comp>', body, re.S):
        lab = re.search(r'<a name="label" val="([^"]*)"/>', pm.group(3)).group(1)
        w = re.search(r'<a name="width" val="(\d+)"/>', pm.group(3))
        out = 'name="output" val="true"' in pm.group(3)
        pins["%s,%s" % (pm.group(1), pm.group(2))] = (lab, int(w.group(1)) if w else 1, out)
    ax, ay = map(int, re.search(r'<circ-anchor facing="east" x="(\d+)" y="(\d+)"/>', body).groups())
    cell = {"pins": {}, "sub": name}
    for cp in re.finditer(r'<circ-port dir="(\w+)" pin="([\d,]+)" x="(\d+)" y="(\d+)"/>', body):
        lab, w, out = pins[cp.group(2)]
        cell["pins"][lab] = (int(cp.group(3)) - ax, int(cp.group(4)) - ay, "R" if out else "L", w)
    return cell


def appear(name, ins, outs, pinpos):
    n = max(len(ins), len(outs), 1)
    lab = lambda p: p[0] + ("[%d]" % p[1] if p[1] > 1 else "")
    chars = 6 * (max([len(lab(p)) for p in ins] + [0]) + max([len(lab(p)) for p in outs] + [0])) + 8 * len(name)
    w = max(170, 10 * (chars // 10 + 3))
    h = 20 * n + 20
    L = ['<appear>',
         '  <rect fill="#ffffff" height="%d" stroke="#000000" stroke-width="2" width="%d" x="50" y="50"/>' % (h, w),
         '  <text dominant-baseline="central" fill="#000000" font-family="SansSerif" font-size="13" '
         'font-weight="bold" text-anchor="middle" x="%d" y="%d">%s</text>' % (50 + w // 2, 50 + h // 2, name)]
    for i, p in enumerate(ins):
        L.append('  <text dominant-baseline="central" fill="#404040" font-family="SansSerif" font-size="10" '
                 'text-anchor="start" x="54" y="%d">%s</text>' % (70 + 20 * i, lab(p)))
        L.append('  <circ-port dir="in" pin="%d,%d" x="50" y="%d"/>' % (pinpos[p[0]] + (70 + 20 * i,)))
    for i, p in enumerate(outs):
        L.append('  <text dominant-baseline="central" fill="#404040" font-family="SansSerif" font-size="10" '
                 'text-anchor="end" x="%d" y="%d">%s</text>' % (46 + w, 70 + 20 * i, lab(p)))
        L.append('  <circ-port dir="out" pin="%d,%d" x="%d" y="%d"/>' % (pinpos[p[0]] + (50 + w, 70 + 20 * i)))
    L.append('  <circ-anchor facing="east" x="50" y="50"/>')
    L.append('</appear>')
    return L


# ----------------------------------------------------------------------------
# Geração
# ----------------------------------------------------------------------------
def sobrepoe(faixas):
    """Algum bit aparece em mais de uma faixa (out[4..5]=x, out[4]=y)?"""
    bits = [b for lo, hi in faixas for b in range(lo, hi + 1)]
    return len(bits) != len(set(bits))


def gen_circuit(chip, circ):
    name = chip["name"]
    widths = {n: w for n, w in chip["ins"] + chip["outs"]}
    cells = []
    counters = {}
    for p in chip["parts"]:
        c = CELLS.get(p["chip"]) or subcircuit_cell(circ, p["chip"])
        if c is None:
            sys.exit("%s: não sei desenhar a parte %s (nem é nativa nem existe no .circ)" % (name, p["chip"]))
        k = counters.get(p["chip"], 0)
        counters[p["chip"]] = k + 1
        cells.append((p, c, k))
    # larguras dos fios internos: vêm do pino que os alimenta
    for p, c, _ in cells:
        for (pin, lsl), rhs in p["conns"]:
            if c["pins"][pin][2] == "R" and rhs[0] != "const":
                w = (lsl[1] - lsl[0] + 1) if lsl else c["pins"][pin][3]
                widths.setdefault(rhs[0], w)

    body, splits = [], []          # splits: (tipo, rótulo, largura, grupos)
    made_slices = set()

    def net_of(rhs, w, facing, x, y):
        """Desenha, em (x, y), o túnel/constante que liga ao fio rhs (largura w)."""
        nm, sl = rhs
        if nm == "const":
            return [const(x, y, facing, w, ((1 << w) - 1) if sl == "true" else 0)]
        if sl is None:
            return [tunnel(x, y, facing, nm, w)]
        lab = "%s_%d" % (nm, sl[0]) if sl[0] == sl[1] else "%s_%dto%d" % (nm, sl[0], sl[1])
        if lab not in made_slices:
            made_slices.add(lab)
            splits.append(("slice", nm, widths[nm], [(sl[0], sl[1])], [lab]))
        return [tunnel(x, y, facing, lab, w)]

    col_x, y, col_bottom = 400, 100, 1500
    max_x = 0
    for p, c, k in cells:
        pins = c["pins"]
        dys = [d[1] for d in pins.values()] + [cc[1] for cc in c.get("consts", [])]
        dxs = [d[0] for d in pins.values()]
        top, bot = min(dys + [0]), max(dys + [0])
        if y - top + bot > col_bottom:
            col_x += 500
            y = 100
        x0, y0 = col_x, y - top + 10
        y = y0 + bot + 50
        max_x = max(max_x, x0 + max(dxs + [0]) + 100)
        if "sub" in c:
            body.append('<comp loc="(%d,%d)" name="%s"><a name="label" val="%s_%d"/>'
                        '<a name="labelfont" val="SansSerif plain 11"/></comp>' % (x0, y0, c["sub"], c["sub"], k))
        else:
            body.append(c["xml"] % (x0, y0))
        conns = {}
        for (pin, lsl), rhs in p["conns"]:
            conns.setdefault(pin, []).append((lsl, rhs))
        lastL = lastR = None     # túneis a 10 px um do outro alternam o comprimento (20/70)
        for pin, (dx, dy, side, w) in sorted(pins.items(), key=lambda kv: (kv[1][1], kv[1][0])):
            px, py = x0 + dx, y0 + dy
            if pin == "clk" and p["chip"] in CLOCKED:
                lst = [(None, ("clk", None))]
            else:
                lst = conns.get(pin)
            if not lst:
                if side == "L" or side == "B":       # entrada não ligada = 0
                    lst = [(None, ("const", "false"))]
                else:
                    continue
            if len(lst) == 1 and lst[0][0] is None:
                rhs = lst[0][1]
            elif side == "R" and (any(l is None for l, _ in lst) or sobrepoe([l for l, _ in lst])):
                # o mesmo bit de saída com vários nomes: um fio próprio e, na coluna dos
                # splitters, uma ligação para cada nome (inteiro ou faixa de bits)
                lab = "%s_%d_%s" % (p["chip"], k, pin)
                for l, r in lst:
                    if l is None:
                        splits.append(("alias", lab, w, [None], [r]))
                    else:
                        splits.append(("split", lab, w, [l], [r]))
                rhs = (lab, None)
            elif any(l is None for l, _ in lst):
                sys.exit("%s: %s.%s ligado a vários nomes inteiros; não suportado" % (name, p["chip"], pin))
            else:                                    # faixas de bits: splitter
                lab = "%s_%d_%s" % (p["chip"], k, pin)
                groups = [l for l, _ in lst]
                splits.append(("join" if side != "R" else "split", lab, w, groups, [r for _, r in lst]))
                rhs = (lab, None)
            if side == "L":
                ln = 70 if lastL and lastL[0] == 20 and py - lastL[1] <= 10 else 20
                lastL = (ln, py)
                body.append(wire(px, py, px - ln, py))
                body += net_of(rhs, w, "east", px - ln, py)
            elif side == "R":
                ln = 70 if lastR and lastR[0] == 20 and py - lastR[1] <= 10 else 20
                lastR = (ln, py)
                body.append(wire(px, py, px + ln, py))
                body += net_of(rhs, w, "west", px + ln, py)
            else:
                body.append(wire(px, py, px, py + 20))
                body += net_of(rhs, w, "north", px, py + 20)
        for dx, dy, facing, w, v in c.get("consts", []):
            px, py = x0 + dx, y0 + dy
            if facing == "north":
                body += [wire(px, py, px, py + 20), const(px, py + 20, facing, w, v)]
            elif facing == "south":
                body += [wire(px, py, px, py - 20), const(px, py - 20, facing, w, v)]
            else:
                body += [wire(px, py, px - 40, py), const(px - 40, py, facing, w, v)]

    # coluna dos splitters
    sx, sy = max(max_x, col_x + 500), 100
    i = 0
    while i < len(splits):
        kind, lab, w, groups, rhss = splits[i]
        i += 1
        if kind == "slice":
            body += [tunnel(sx, sy, "east", lab, w), splitter(sx, sy, w, groups),
                     wire(sx + 20, sy + 10, sx + 40, sy + 10)]
            body += net_of((rhss[0], None), groups[0][1] - groups[0][0] + 1, "west", sx + 40, sy + 10)
            sy += 50
            continue
        if kind == "alias":
            body += [tunnel(sx, sy, "east", lab, w), wire(sx, sy, sx + 40, sy)]
            body += net_of(rhss[0], w, "west", sx + 40, sy)
            sy += 30
            continue
        # join: completa os bits sem ligação com 0; split: deixa de fora
        g = sorted(zip(groups, rhss), key=lambda t: t[0][0])
        if kind == "join":
            full, b = [], 0
            for (lo, hi), r in g:
                if lo > b:
                    full.append(((b, lo - 1), ("const", "false")))
                full.append(((lo, hi), r))
                b = hi + 1
            if b < w:
                full.append(((b, w - 1), ("const", "false")))
            g = full
        body += [tunnel(sx, sy, "east", lab, w), splitter(sx, sy, w, [t[0] for t in g])]
        for n, ((lo, hi), r) in enumerate(g):
            yy = sy + 10 + 20 * n if len(g) > 1 else sy + 10
            body.append(wire(sx + 20, yy, sx + 40, yy))
            body += net_of(r, hi - lo + 1, "west", sx + 40, yy)
        sy += 20 * len(g) + 40

    # pinos do chip
    pinpos = {}
    ox = sx + 300
    for i, (n, w) in enumerate(chip["ins"]):
        x, y = 160, 100 + 60 * i
        pinpos[n] = (x, y)
        wa = '<a name="width" val="%d"/>' % w if w > 1 else ""
        body += ['<comp lib="0" loc="(%d,%d)" name="Pin"><a name="label" val="%s"/><a name="appearance" val="classic"/>%s</comp>'
                 % (x, y, n, wa), wire(x, y, x + 20, y), tunnel(x + 20, y, "west", n, w)]
    for i, (n, w) in enumerate(chip["outs"]):
        x, y = ox, 100 + 60 * i
        pinpos[n] = (x, y)
        wa = '<a name="width" val="%d"/>' % w if w > 1 else ""
        body += ['<comp lib="0" loc="(%d,%d)" name="Pin"><a name="label" val="%s"/><a name="appearance" val="classic"/>%s'
                 '<a name="output" val="true"/><a name="facing" val="west"/></comp>' % (x, y, n, wa),
                 wire(x - 20, y, x, y), tunnel(x - 20, y, "east", n, w)]
    if any(p["chip"] in CLOCKED for p in chip["parts"]):
        y = 100 + 60 * len(chip["ins"]) + 40
        body += ['<comp lib="0" loc="(120,%d)" name="Clock"></comp>' % y, wire(120, y, 180, y),
                 tunnel(180, y, "west", "clk", 1)]
    body.append('<comp lib="8" loc="(160,40)" name="Text"><a name="text" val="%s  (%s)"/>'
                '<a name="font" val="SansSerif bold 16"/><a name="halign" val="left"/></comp>'
                % (name, chip.get("path", "hdl/%s.hdl" % name)))

    head = ['<circuit name="%s">' % name, '  <a name="appearance" val="custom"/>',
            '  <a name="circuit" val="%s"/>' % name, '  <a name="circuitnamedboxfixedsize" val="true"/>',
            '  <a name="simulationFrequency" val="1.0"/>']
    lines = head + ["  " + b for b in body] + ["  " + a for a in appear(name, chip["ins"], chip["outs"], pinpos)]
    return "\n".join(IND + l for l in lines) + "\n" + IND + "</circuit>"


def load_chip(name):
    if name == "Disk":
        return DISK
    for d in HDL_DIRS:
        f = os.path.join(d, name + ".hdl")
        if os.path.exists(f):
            c = hdl2v.parse_hdl(f)
            c["path"] = "hdl/%s.hdl" % name
            return c
    sys.exit("chip não encontrado: %s" % name)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--circ", default=CIRC)
    ap.add_argument("chips", nargs="+")
    a = ap.parse_args()
    circ = open(a.circ).read()
    # gera na ordem pedida: um chip pode usar o que foi gerado antes (IDE usa Disk)
    for name in a.chips:
        xml = gen_circuit(load_chip(name), circ)
        m = re.search(r'\n[ \t]*<circuit name="%s">.*?</circuit>' % re.escape(name), circ, re.S)
        if m:
            circ = circ[:m.start()] + "\n" + xml + circ[m.end():]
            print("%s: substituído" % name)
        else:
            k = circ.rindex("</project>")
            circ = circ[:k] + xml + "\n" + circ[k:]
            print("%s: acrescentado" % name)
    open(a.circ, "w").write(circ)


if __name__ == "__main__":
    main()
