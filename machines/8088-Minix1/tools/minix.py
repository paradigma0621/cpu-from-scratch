#!/usr/bin/env python3
"""Liga o 8088-Minix1 no Verilator, com o MINIX 1.1 nos disquetes.

Uso: minix.py [--roteiro arquivo] [--discos a,b,c,d] [--novos] [--ciclos N] [--lento] [--portas]
  sem --roteiro  a tela aparece no terminal (use uma janela de 80x26 ou maior);
                 F5 a F8 (ou Alt+1 a Alt+4) troca o disquete da unidade 0,
                 Ctrl+] sai
  --roteiro      digita e confere sozinho (ver roteiros/ e sim/console.cpp)
  --discos       quais disquetes ficam à mão (padrão: 1,2,3,4; os 5 a 8 são as fontes).
                 Também aceita o caminho de uma imagem de 360 KB
  --novos        recomeça das imagens originais, perdendo o que foi gravado
  --copia PASTA  onde ficam as cópias de trabalho (padrão: build/discos). Com --roteiro e
                 sem --copia, as cópias são sempre novas, em build/roteiro-<nome>
  --lento        temporizador no ritmo do PC real; sem isso, o relógio anda 4x mais depressa
                 que a CPU, e as esperas do MINIX (motor, sleep) custam menos simulação
  --portas       simula tudo Nand por Nand, inclusive a memória (bem mais devagar)

O MINIX grava nos disquetes, então ele usa cópias; os originais, em
third_party/minix1.1/ (tools/baixa_minix.py), não mudam.
"""
import argparse
import glob
import hashlib
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
BASE = os.path.abspath(os.path.join(ROOT, "..", "8088"))
ORIG = os.path.abspath(os.path.join(ROOT, "..", "..", "third_party", "minix1.1"))
OSS = os.path.abspath(os.path.join(ROOT, "..", "..", "..", "oss-cad-suite-linux-x64-20261112",
                                   "oss-cad-suite", "bin"))
B = os.path.join(ROOT, "build")


def compila(portas=False):
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gera_verilog.py")],
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit(r.stdout + r.stderr)
    fontes = open(os.path.join(B, "gen", "deps", "ComputerMinix.txt")).read().split()
    if not portas:                     # troca as peças que o rapido.v tem
        rapido = os.path.join(ROOT, "sim", "rapido.v")
        tem = set(re.findall(r"^module n2t_(\w+)", open(rapido).read(), re.M))
        fontes = [f for f in fontes if os.path.basename(f)[:-2] not in tem] + [rapido]
    fontes += [os.path.join(ROOT, "sim", f) for f in ("tb_minix.v", "console.cpp")]
    h = hashlib.sha256()
    for f in fontes:
        h.update(f.encode() + open(f, "rb").read())
    mdir = os.path.join(B, "verilator-portas" if portas else "verilator")
    exe, carimbo = os.path.join(mdir, "Vtb"), os.path.join(mdir, "fontes.sha256")
    if os.path.exists(exe) and os.path.exists(carimbo) and open(carimbo).read() == h.hexdigest():
        return exe
    print("Verilator: compilando (só na 1a vez ou se algo mudar)...", flush=True)
    env = dict(os.environ, PATH=OSS + os.pathsep + os.environ.get("PATH", ""))
    r = subprocess.run([os.path.join(OSS, "verilator"), "--cc", "--exe", "--build", "-O3", "-Wno-fatal",
                        "-Wno-lint", "-Wno-style", "-Wno-UNOPTFLAT", "-Wno-TIMESCALEMOD",
                        "--x-assign", "fast", "--x-initial", "fast", "--noassert",
                        "-CFLAGS", "-O3 -march=native", "-j", str(os.cpu_count() or 1), "--top-module", "tb",
                        "-Mdir", mdir] + fontes, capture_output=True, text=True, env=env)
    if r.returncode:
        sys.exit(r.stdout[-4000:] + r.stderr[-4000:])
    open(carimbo, "w").write(h.hexdigest())
    return exe


def monta_bios():
    rom = os.path.join(B, "bios.bin")
    subprocess.run([sys.executable, os.path.join(BASE, "tools", "monta.py"),
                    os.path.join(ROOT, "sw", "bios.S"), rom], check=True, stdout=subprocess.DEVNULL)
    return rom


def disquete(nome, pasta, novos):
    if nome.isdigit():
        achou = glob.glob(os.path.join(ORIG, "MINIX11-360K-DISK%s-*.img" % nome))
        if not achou:
            sys.exit("falta o disquete %s: rode python3 tools/baixa_minix.py" % nome)
        orig = achou[0]
        copia = os.path.join(pasta, os.path.basename(orig))
        if novos or not os.path.exists(copia):
            os.makedirs(pasta, exist_ok=True)
            shutil.copyfile(orig, copia)
        return copia
    if not os.path.isfile(nome):
        sys.exit("não achei a imagem %s" % nome)
    return os.path.abspath(nome)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--roteiro")
    ap.add_argument("--discos", default="1,2,3,4")
    ap.add_argument("--novos", action="store_true")
    ap.add_argument("--copia")
    ap.add_argument("--ciclos", type=int, default=0)
    ap.add_argument("--lento", action="store_true")
    ap.add_argument("--portas", action="store_true")
    a = ap.parse_args()
    if not a.copia:
        a.copia = os.path.join(B, "discos")
        if a.roteiro:
            a.copia = os.path.join(B, "roteiro-" + os.path.splitext(os.path.basename(a.roteiro))[0])
            a.novos = True
    discos = [disquete(d, a.copia, a.novos) for d in a.discos.split(",")][:4]
    exe, rom = compila(a.portas), monta_bios()
    cmd = [exe, "+verilator+quiet", "+rom=" + rom, "+ciclos=%d" % a.ciclos]
    cmd += ["+disco%d=%s" % (i, d) for i, d in enumerate(discos)]
    if a.lento:
        cmd.append("+lento")
    if a.roteiro:
        cmd.append("+roteiro=" + os.path.abspath(a.roteiro))
        r = subprocess.Popen(cmd, stdout=subprocess.PIPE)
        ok = False
        l, saiu = b"", 0               # a linha atual, que pode vir em pedaços, e quanto dela já saiu
        while pedaco := os.read(r.stdout.fileno(), 65536):
            for parte in pedaco.splitlines(keepends=True):
                l += parte
                ok = ok or l.startswith(b"(roteiro completo")
                if l != b"-" and not l.startswith(b"- "):      # "- " é recado do Verilator
                    sys.stdout.buffer.write(l[saiu:])
                    sys.stdout.buffer.flush()
                    saiu = len(l)
                if l.endswith(b"\n"):
                    l, saiu = b"", 0
        r.wait()
        sys.exit(0 if ok else 1)
    subprocess.run(cmd)


if __name__ == "__main__":
    main()
