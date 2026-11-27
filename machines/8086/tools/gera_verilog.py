#!/usr/bin/env python3
"""Traduz os .hdl do computador 8086 para Verilog (build/gen/) usando o
tradutor do projeto Hack (../hack/fpga/tools/hdl2v.py), sem modificá-lo.

Os chips básicos (Not, And, Mux16, Add16, Register...) são os SEUS, dos
projetos 1, 2 e 3 do nand2tetris. RAM16K e ROM32K são primitivos (sim/prims/).
"""
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
N2T = os.path.abspath(os.path.join(ROOT, "..", "hack"))
sys.path.insert(0, os.path.join(N2T, "fpga", "tools"))
import hdl2v  # noqa: E402

DIRS = [os.path.join(N2T, "projects", d) for d in ("1", "2", "3/a")] + [os.path.join(ROOT, "hdl")]
GEN = os.path.join(ROOT, "build", "gen")
PRIMS = os.path.join(ROOT, "sim", "prims")

hdl2v.BUILTINS["RAM16K"] = {"ins": [("in", 16), ("load", 1), ("address", 14)],
                            "outs": [("out", 16)], "hidden": ["clk", "ce"]}
# O disco é primitivo no Verilog (sim/prims/Disk.v lê e grava o arquivo da imagem).
# O hdl/Disk.hdl é só a versão de mentira (um RAM16K) para o simulador oficial,
# então fica de fora da tradução.
hdl2v.BUILTINS["Disk"] = {"ins": [("sector", 16), ("word", 8), ("in", 16), ("load", 1)],
                          "outs": [("out", 16)], "hidden": ["clk", "ce"]}
SO_JAVA = {"Disk.hdl"}
_glob = hdl2v.glob.glob
hdl2v.glob = type(hdl2v.glob)("glob")
hdl2v.glob.glob = lambda p: [f for f in _glob(p) if os.path.basename(f) not in SO_JAVA]

def lint(dirpath):
    """Regras do HDL do nand2tetris que o hdl2v não verifica mas o simulador
    oficial exige: pino interno não pode ser indexado; pinos de no máx. 16 bits."""
    import glob
    import re
    erros = []
    for f in sorted(glob.glob(os.path.join(dirpath, "*.hdl"))):
        c = hdl2v.parse_hdl(f)
        decl = {n for n, _ in c["ins"] + c["outs"]}
        for n, w in c["ins"] + c["outs"]:
            if w > 16:
                erros.append("%s: pino %s com %d bits (máx. 16)" % (os.path.basename(f), n, w))
        for p in c["parts"]:
            for (lname, lsl), rhs in p["conns"]:
                if rhs[0] != "const" and rhs[1] is not None and rhs[0] not in decl:
                    erros.append("%s: %s -- pino interno indexado: %s" % (
                        os.path.basename(f), p["src"][:60], rhs[0]))
    return erros


if __name__ == "__main__":
    erros = lint(os.path.join(ROOT, "hdl"))
    if erros:
        sys.exit("lint: ERRO:\n  " + "\n  ".join(erros))
    sys.argv = ["hdl2v", "--out", GEN, "--prims", PRIMS] + DIRS
    try:
        hdl2v.main()
    except hdl2v.HdlError as e:
        sys.exit("hdl2v: ERRO: %s" % e)
