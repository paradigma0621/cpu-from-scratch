#!/usr/bin/env python3
"""Desenha a hierarquia de chips do computador (docs/hierarquia.svg/.png),
lida diretamente dos .hdl. Os chips básicos do nand2tetris (Not, And, Mux16,
Register...) ficam de fora para o desenho caber."""
import collections
import glob
import os
import re
import subprocess

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
CAMADA_COR = {"1": "#eeeeee", "2": "#fde9d9", "3": "#e2efda", "4": "#ddebf7", "5": "#e4dfec"}
ROMS = {"UcodeROM", "DispatchROM", "TranslationROM", "GroupDecodeROM"}


def main():
    chips = {}
    for f in glob.glob(os.path.join(ROOT, "hdl", "*.hdl")):
        txt = open(f, encoding="utf-8").read()
        m = re.search(r"camada (\d)", txt)
        camada = m.group(1) if m else ("4" if os.path.basename(f)[:-4] in ROMS else "1")
        body = re.sub(r"//[^\n]*|/\*.*?\*/", " ", txt, flags=re.S)
        body = body.split("PARTS:", 1)[1] if "PARTS:" in body else ""
        parts = collections.Counter(re.findall(r"(\w+)\s*\(", body))
        chips[os.path.basename(f)[:-4]] = (camada, parts)
    mostrar = {c for c, (cam, _) in chips.items() if cam != "1"}
    L = ['digraph h {', '  graph [rankdir=LR, fontname="DejaVu Sans", bgcolor=white, nodesep=0.15, ranksep=0.6,',
         '         label=<<b>Computador 8086 em HDL: hierarquia dos chips</b><br/>'
         '<font point-size="11">gerado de hdl/*.hdl por tools/diagrama.py; '
         'cores = camadas (2 aritmética, 3 memória, 4 CPU, 5 computador); '
         'portas básicas do nand2tetris omitidas</font>>, labelloc=t, fontsize=20];',
         '  node [shape=box, style="rounded,filled", fontname="DejaVu Sans", fontsize=11];',
         '  edge [color="#666666", arrowsize=0.6];']
    alcancados, fila = set(), ["Computer8086"]
    while fila:
        c = fila.pop()
        if c in alcancados or c not in chips:
            continue
        alcancados.add(c)
        fila += [p for p in chips[c][1] if p in mostrar]
    for c in sorted(alcancados):
        cam = chips[c][0]
        L.append('  %s [fillcolor="%s"];' % (c, CAMADA_COR.get(cam, "#ffffff")))
        for p, n in sorted(chips[c][1].items()):
            if p in alcancados:
                L.append('  %s -> %s%s;' % (c, p, ' [label="x%d", fontsize=9]' % n if n > 1 else ""))
    L.append("}")
    dot = os.path.join(ROOT, "docs", "hierarquia.dot")
    open(dot, "w").write("\n".join(L) + "\n")
    for fmt in ("svg", "png"):
        subprocess.run(["dot", "-T" + fmt, "-Gdpi=130", dot, "-o",
                        os.path.join(ROOT, "docs", "hierarquia." + fmt)], check=True)
    print("docs/hierarquia.svg/.png: %d chips" % len(alcancados))


if __name__ == "__main__":
    main()
