#!/usr/bin/env python3
"""Gera em build/ o que a síntese e a simulação da placa precisam:

  gen/*.v           os .hdl (projetos do Hack, ../hdl e hdl/) traduzidos para Verilog
  gen/fontes.txt    os arquivos .v do Computer8086Tang
  bios.hex          a BIOS (../sw/bios.bin), dobrada em 8 KB para a BSRAM

Só reescreve o que mudou, e só então atualiza build/gerado, para o make não
refazer a síntese à toa.
"""
import contextlib
import os
import shutil
import subprocess
import sys

AQUI = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
ROOT = os.path.dirname(AQUI)
sys.path.insert(0, os.path.join(ROOT, "tools"))
import gera_verilog as gv  # noqa: E402

BUILD = os.path.join(AQUI, "build")
hdl2v = gv.hdl2v
# Portas implícitas do disco: sobem do Disk até o topo, como clk e ce.
hdl2v.HIDDEN.update({"dkSector": ("output", 16), "dkWord": ("output", 8), "dkIn": ("output", 16),
                     "dkLoad": ("output", 1), "dkOut": ("input", 16)})
hdl2v.BUILTINS["Disk"]["hidden"] = ["dkSector", "dkWord", "dkIn", "dkLoad", "dkOut"]


mudou = False


def escreve(caminho, dados):
    global mudou
    if not os.path.exists(caminho) or open(caminho, "rb").read() != dados:
        os.makedirs(os.path.dirname(caminho), exist_ok=True)
        open(caminho, "wb").write(dados)
        mudou = True


def hdl():
    erros = gv.lint(os.path.join(AQUI, "hdl"))
    if erros:
        sys.exit("lint: ERRO:\n  " + "\n  ".join(erros))
    novo, gen = os.path.join(BUILD, "gen.novo"), os.path.join(BUILD, "gen")
    shutil.rmtree(novo, ignore_errors=True)
    sys.argv = ["hdl2v", "--out", novo, "--prims", gv.PRIMS] + gv.DIRS + [os.path.join(AQUI, "hdl")]
    try:
        with contextlib.redirect_stdout(None):
            hdl2v.main()
    except hdl2v.HdlError as e:
        sys.exit("hdl2v: ERRO: %s" % e)
    fontes = []
    for f in open(os.path.join(novo, "deps", "Computer8086Tang.txt")).read().split():
        nome = os.path.basename(f)
        if nome == "Disk.v":
            fontes.append(os.path.join(AQUI, "prims", nome))
        elif os.path.dirname(f) == novo:
            escreve(os.path.join(gen, nome), open(f, "rb").read())
            fontes.append(os.path.join(gen, nome))
        else:
            fontes.append(f)
    escreve(os.path.join(gen, "fontes.txt"), ("\n".join(fontes) + "\n").encode())
    shutil.rmtree(novo)


def bios():
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "monta.py"),
                    os.path.join(ROOT, "sw", "bios.S")], check=True, stdout=subprocess.DEVNULL)
    b = open(os.path.join(ROOT, "sw", "bios.bin"), "rb").read()
    # A BSRAM guarda 8 KB: os 4 KB do começo (F0000h) e os 4 KB do fim (até FFFFFh).
    if len(b) != 65536 or any(b[0x1000:0xF000]):
        sys.exit("a BIOS não cabe: só F0000-F0FFF e FF000-FFFFF existem na placa")
    c = b[:0x1000] + b[0xF000:]
    escreve(os.path.join(BUILD, "bios.hex"),
            "".join("%02x%02x\n" % (c[i + 1], c[i]) for i in range(0, len(c), 2)).encode())


if __name__ == "__main__":
    hdl()
    bios()
    carimbo = os.path.join(BUILD, "gerado")
    if mudou or not os.path.exists(carimbo):
        open(carimbo, "w").close()
