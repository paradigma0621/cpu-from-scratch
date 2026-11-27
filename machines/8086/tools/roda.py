#!/usr/bin/env python3
"""Monta um programa e roda o Computer8086 (HDL traduzido) no iverilog.

Uso: roda.py programa.S [--ciclos N] [--digita "texto"] [--intervalo N] [--inicio N]
  --digita    texto enviado pela serial ("\\r" = Enter), um byte a cada --intervalo clocks
A saída serial do computador aparece no terminal.
"""
import argparse
import os
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
OSS = os.path.abspath(os.path.join(ROOT, "..", "..", "..", "oss-cad-suite-linux-x64-20261112", "oss-cad-suite", "bin"))
B = os.path.join(ROOT, "build", "computador")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("prog")
    ap.add_argument("--ciclos", type=int, default=70000)
    ap.add_argument("--digita", default="")
    ap.add_argument("--intervalo", type=int, default=4000)
    ap.add_argument("--inicio", type=int, default=20000)
    a = ap.parse_args()
    print("[1/3] montando %s..." % a.prog, flush=True)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "monta.py"), a.prog], check=True,
                   stdout=subprocess.DEVNULL)
    hack = os.path.abspath(os.path.splitext(a.prog)[0] + ".hack")
    print("[2/3] traduzindo o HDL para Verilog e compilando...", flush=True)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gera_verilog.py")], check=True,
                   stdout=subprocess.DEVNULL)
    os.makedirs(B, exist_ok=True)
    deps = [l.strip() for l in open(os.path.join(ROOT, "build", "gen", "deps", "Computer8086.txt"))
            if l.strip()]
    r = subprocess.run([os.path.join(OSS, "iverilog"), "-g2012", "-Wno-timescale",
                        "-Wno-implicit-dimensions", "-o", os.path.join(B, "sim.vvp"), "-s", "tb"]
                       + deps + [os.path.join(ROOT, "sim", "tb_computer.v")], capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stderr)
    rx = os.path.join(B, "rx.bin")
    open(rx, "wb").write(a.digita.encode().decode("unicode_escape").encode("latin-1"))
    print("[3/3] simulando %d clocks porta a porta (leva alguns minutos);"
          " a saída da serial aparece abaixo:\n" % a.ciclos, flush=True)
    subprocess.run([os.path.join(OSS, "vvp"), "-n", os.path.join(B, "sim.vvp"), "+rom=" + hack,
                    "+cycles=%d" % a.ciclos, "+rx=" + rx, "+rxgap=%d" % a.intervalo,
                    "+rxstart=%d" % a.inicio])


if __name__ == "__main__":
    main()
