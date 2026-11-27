#!/usr/bin/env python3
"""Monta um programa e roda o Computer8086 (HDL traduzido) no Verilator ou no iverilog.

Uso: roda.py programa.S [--ciclos N] [--digita "texto"] [--intervalo N] [--inicio N] [--sim S]
                         [--disco arquivo.img] [--teclado]
  --digita    texto enviado pela serial ("\\r" = Enter), um byte a cada --intervalo clocks
  --teclado   depois do --digita, o teclado do terminal vai para a serial (só no
              Verilator); simula sem limite de ciclos se --ciclos não for dado;
              Ctrl+] encerra
  --disco     imagem do disco IDE (até 2 MB); o que o programa grava vai para o arquivo
  --sim       verilator (padrão, ~1000x mais rápido) ou iverilog
A saída serial do computador aparece no terminal.
"""
import argparse
import hashlib
import os
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
OSS = os.path.abspath(os.path.join(ROOT, "..", "..", "..", "oss-cad-suite-linux-x64-20261112", "oss-cad-suite", "bin"))
B = os.path.join(ROOT, "build", "computador")
TB = os.path.join(ROOT, "sim", "tb_computer.v")
TECLADO = os.path.join(ROOT, "sim", "teclado.cpp")


def compila_iverilog(fontes):
    exe = os.path.join(B, "sim.vvp")
    r = subprocess.run([os.path.join(OSS, "iverilog"), "-g2012", "-Wno-timescale",
                        "-Wno-implicit-dimensions", "-o", exe, "-s", "tb"] + fontes,
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stderr)
    return [os.path.join(OSS, "vvp"), "-n", exe]


def compila_verilator(fontes):
    """Compila para C++ só quando o conteúdo do Verilog muda (o gera_verilog.py
    reescreve os arquivos toda vez, então a data não serve)."""
    mdir = os.path.join(B, "verilator")
    exe = os.path.join(mdir, "Vtb")
    h = hashlib.sha256()
    for f in fontes:
        h.update(f.encode())
        h.update(open(f, "rb").read())
    carimbo = os.path.join(mdir, "fontes.sha256")
    if os.path.exists(exe) and os.path.exists(carimbo) and open(carimbo).read() == h.hexdigest():
        return [exe, "+verilator+quiet"]
    print("      (Verilator: compilando para C++, leva uns 15 s; só na 1a vez ou se o HDL mudar)",
          flush=True)
    env = dict(os.environ, PATH=OSS + os.pathsep + os.environ.get("PATH", ""))
    r = subprocess.run([os.path.join(OSS, "verilator"), "--binary", "--timing", "-O3",
                        "-Wno-fatal", "-Wno-lint", "-Wno-style", "-Wno-UNOPTFLAT",
                        "-Wno-TIMESCALEMOD", "-j", str(os.cpu_count() or 1),
                        "--top-module", "tb", "-Mdir", mdir] + fontes,
                       capture_output=True, text=True, env=env)
    if r.returncode:
        sys.exit(r.stdout[-4000:] + r.stderr[-4000:])
    open(carimbo, "w").write(h.hexdigest())
    return [exe, "+verilator+quiet"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("prog")
    ap.add_argument("--ciclos", type=int)
    ap.add_argument("--digita", default="")
    ap.add_argument("--intervalo", type=int, default=4000)
    ap.add_argument("--inicio", type=int, default=20000)
    ap.add_argument("--sim", choices=("verilator", "iverilog"), default="verilator")
    ap.add_argument("--disco")
    ap.add_argument("--teclado", action="store_true")
    a = ap.parse_args()
    if a.teclado and a.sim != "verilator":
        sys.exit("--teclado só funciona com o Verilator")
    if a.ciclos is None:
        a.ciclos = 0 if a.teclado else 70000
    extra = []
    if a.disco:
        if not os.path.isfile(a.disco):
            sys.exit("disco não encontrado: %s" % a.disco)
        if os.path.getsize(a.disco) > 2 * 1024 * 1024:
            sys.exit("disco maior que 2 MB (o limite do sim/prims/Disk.v): %s" % a.disco)
        extra.append("+disco=" + os.path.abspath(a.disco))
    print("[1/3] montando %s..." % a.prog, flush=True)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "monta.py"), a.prog], check=True,
                   stdout=subprocess.DEVNULL)
    rom = os.path.abspath(os.path.splitext(a.prog)[0] + ".bin")
    print("[2/3] traduzindo o HDL para Verilog e compilando (%s)..." % a.sim, flush=True)
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gera_verilog.py")], check=True,
                   stdout=subprocess.DEVNULL)
    os.makedirs(B, exist_ok=True)
    deps = [l.strip() for l in open(os.path.join(ROOT, "build", "gen", "deps", "Computer8086.txt"))
            if l.strip()]
    if a.sim == "verilator":
        cmd = compila_verilator(deps + [TB, TECLADO])
    else:
        cmd = compila_iverilog(deps + [TB])
    rx = os.path.join(B, "rx.bin")
    open(rx, "wb").write(a.digita.encode().decode("unicode_escape").encode("latin-1"))
    quanto = "%d clocks" % a.ciclos if a.ciclos else "sem limite de clocks"
    print("[3/3] simulando %s porta a porta%s;"
          " a saída da serial aparece abaixo%s:\n"
          % (quanto, " (leva alguns minutos)" if a.sim == "iverilog" else "",
             " (o teclado vai para a serial; Ctrl+] encerra)" if a.teclado else ""), flush=True)
    if a.teclado:
        extra.append("+teclado")
    subprocess.run(cmd + ["+rom=" + rom, "+cycles=%d" % a.ciclos, "+rx=" + rx,
                          "+rxgap=%d" % a.intervalo, "+rxstart=%d" % a.inicio] + extra)


if __name__ == "__main__":
    main()
