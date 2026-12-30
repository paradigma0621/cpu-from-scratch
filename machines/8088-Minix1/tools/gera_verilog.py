#!/usr/bin/env python3
"""Traduz para Verilog (build/gen/) o ComputerMinix: os .hdl daqui, os de ../8088/hdl e os
dos projetos 1 a 3 do Hack. Reaproveita o gera_verilog.py do 8088.

build/prims/ junta os primitivos de ../8088/sim/prims com o Disk.v daqui (os disquetes).
"""
import importlib.util
import os
import shutil
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
BASE = os.path.abspath(os.path.join(ROOT, "..", "8088"))
GEN = os.path.join(ROOT, "build", "gen")
PRIMS = os.path.join(ROOT, "build", "prims")

_s = importlib.util.spec_from_file_location("gera8088", os.path.join(BASE, "tools", "gera_verilog.py"))
gv = importlib.util.module_from_spec(_s)
_s.loader.exec_module(gv)


def gera():
    erros = gv.lint(os.path.join(ROOT, "hdl"))
    if erros:
        sys.exit("lint: ERRO:\n  " + "\n  ".join(erros))
    os.makedirs(PRIMS, exist_ok=True)
    for d in (os.path.join(BASE, "sim", "prims"), os.path.join(ROOT, "sim", "prims")):
        for f in os.listdir(d):
            shutil.copyfile(os.path.join(d, f), os.path.join(PRIMS, f))
    argv = sys.argv
    sys.argv = ["hdl2v", "--out", GEN, "--prims", PRIMS] + gv.DIRS + [os.path.join(ROOT, "hdl")]
    try:
        gv.hdl2v.main()
    except gv.hdl2v.HdlError as e:
        sys.exit("hdl2v: ERRO: %s" % e)
    sys.argv = argv


if __name__ == "__main__":
    gera()
