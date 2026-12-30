#!/usr/bin/env python3
"""Testa o 8088-Minix1.

Uso: testa.py [--java] [--verilog] [--mesmo] [filtro ...]
  --java      os .tst dos chips novos no simulador oficial do nand2tetris
  --verilog   os mesmos, traduzidos para Verilog e simulados no iverilog
  --mesmo     liga a máquina com e sem as peças de sim/rapido.v e compara, clock a
              clock, o que chega ao vídeo e aos disquetes
  (sem opção: os três)
Os .tst vêm de testes/gera_testes.py. Os testes da CPU e do resto ficam em ../8088.
"""
import concurrent.futures
import glob
import importlib.util
import os
import shutil
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
BASE = os.path.abspath(os.path.join(ROOT, "..", "8088"))
B = os.path.join(ROOT, "build")


def importa(nome, arq):
    s = importlib.util.spec_from_file_location(nome, arq)
    m = importlib.util.module_from_spec(s)
    s.loader.exec_module(m)
    return m


t88 = importa("testa8088", os.path.join(BASE, "tools", "testa.py"))
t88.GEN = os.path.join(B, "gen")
t88.BUILD = os.path.join(B, "testes")


def junta():
    """O simulador em Java só acha chips na pasta do teste: junta os daqui e os do 8088."""
    d = os.path.join(B, "java")
    os.makedirs(d, exist_ok=True)
    for f in glob.glob(os.path.join(BASE, "hdl", "*.hdl")) + glob.glob(os.path.join(ROOT, "hdl", "*")):
        shutil.copyfile(f, os.path.join(d, os.path.basename(f)))
    return d


def mesmo():
    minix = importa("minix", os.path.join(ROOT, "tools", "minix.py"))
    exes = [minix.compila(portas=False), minix.compila(portas=True)]
    rom = minix.monta_bios()
    roteiro = os.path.join(B, "mesmo.txt")
    open(roteiro, "w").write("espera Hit key as follows\nespera #\ndisquete A 1\ntecla f\nespera nunca\n")

    def roda(k):
        pasta = os.path.join(B, "mesmo%d" % k)
        d = [minix.disquete(n, pasta, True) for n in "12"]
        log = os.path.join(pasta, "traco.txt")
        subprocess.run([exes[k], "+verilator+quiet", "+rom=" + rom, "+disco0=" + d[0], "+disco1=" + d[1],
                        "+roteiro=" + roteiro, "+ciclos=4000000", "+traco=" + log],
                       stdout=subprocess.DEVNULL)
        return open(log).read(), [open(x, "rb").read() for x in d]
    with concurrent.futures.ThreadPoolExecutor(2) as ex:
        a, b = ex.map(roda, (0, 1))
    n = a[0].count("\n")
    ok = a == b and n > 1000
    print("%s  rápido = portas: %d gravações no vídeo, nos mesmos clocks" % ("PASSOU" if ok else "FALHOU", n))
    return ok


def main():
    args = sys.argv[1:]
    quais = [a for a in ("--java", "--verilog", "--mesmo") if a in args] or ["--java", "--verilog", "--mesmo"]
    filt = [a.lower() for a in args if not a.startswith("--")]
    nomes = [os.path.basename(t) for t in sorted(glob.glob(os.path.join(ROOT, "hdl", "*.tst")))]
    nomes = [n for n in nomes if not filt or any(f in n.lower() for f in filt)]
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gera_verilog.py")], check=True)
    jobs = []
    if "--java" in quais:
        d = junta()
        jobs += [("java", t88.run_java, os.path.join(d, n)) for n in nomes]
    if "--verilog" in quais:
        jobs += [("verilog", t88.run_verilog, os.path.join(ROOT, "hdl", n)) for n in nomes]
    ruins = 0
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as ex:
        futs = {ex.submit(f, t): (k, t) for k, f, t in jobs}
        for f in concurrent.futures.as_completed(futs):
            k, t = futs[f]
            ok, dt, out = f.result()
            print("%s  %-8s %-12s %6.1fs" % ("PASSOU" if ok else "FALHOU", k, os.path.basename(t)[:-4], dt),
                  flush=True)
            if not ok:
                ruins += 1
                print("\n".join(out.splitlines()[-25:]))
    total = len(jobs)
    if "--mesmo" in quais:
        total += 1
        ruins += not mesmo()
    print("\n%d de %d testes passaram." % (total - ruins, total))
    sys.exit(1 if ruins else 0)


if __name__ == "__main__":
    main()
