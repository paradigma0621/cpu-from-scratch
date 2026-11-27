#!/usr/bin/env python3
"""Roda os testes .tst dos chips em hdl/.

Uso: testa.py [--java] [--verilog] [filtro ...]
  --java      no simulador oficial do nand2tetris (HardwareSimulator)
  --verilog   traduzido para Verilog (hdl2v) e simulado no iverilog
  (sem opção: os dois)
"""
import concurrent.futures
import glob
import os
import re
import subprocess
import sys
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
N2T = os.path.abspath(os.path.join(ROOT, "..", "nand2tetris"))
FPGA = os.path.join(N2T, "fpga")
HDL = os.path.join(ROOT, "hdl")
GEN = os.path.join(ROOT, "build", "gen")
BUILD = os.path.join(ROOT, "build", "testes")
SIMJ = os.path.join(N2T, "tools", "HardwareSimulator.sh")
OSS = os.path.abspath(os.path.join(ROOT, "..", "..", "oss-cad-suite-linux-x64-20261112", "oss-cad-suite", "bin"))
ENV = dict(os.environ, PATH=OSS + os.pathsep + os.environ["PATH"])
IVERILOG = [os.path.join(OSS, "iverilog"), "-g2012", "-Wall", "-Wno-timescale", "-Wno-portbind",
            "-Wno-implicit-dimensions", "-I", os.path.join(FPGA, "sim")]


def run_java(tst):
    t0 = time.time()
    r = subprocess.run(["bash", SIMJ, tst], capture_output=True, text=True)
    out = (r.stdout + r.stderr).strip()
    return "Comparison ended successfully" in out or out.endswith("End of script") and \
        "Comparison failure" not in out, time.time() - t0, out


def deps(chip):
    with open(os.path.join(GEN, "deps", chip + ".txt")) as fh:
        return [l.strip() for l in fh if l.strip()]


def run_verilog(tst):
    t0 = time.time()
    name = os.path.basename(tst)[:-4]
    d = os.path.join(BUILD, name)
    os.makedirs(d, exist_ok=True)
    chip = re.search(r"load\s+(\w+)\.hdl", open(tst).read()).group(1)
    tb = os.path.join(d, "tb.v")
    r = subprocess.run([sys.executable, os.path.join(FPGA, "sim", "tst2v.py"), "chip", tst, tb,
                        "--sig", os.path.join(GEN, "signatures.json")], capture_output=True, text=True)
    if r.returncode:
        return False, time.time() - t0, r.stderr
    c = subprocess.run(IVERILOG + ["-o", os.path.join(d, "sim.vvp")] + deps(chip) + [tb],
                       capture_output=True, text=True, env=ENV)
    if c.returncode:
        return False, time.time() - t0, "compilação:\n" + c.stderr[-3000:]
    s = subprocess.run([os.path.join(OSS, "vvp"), "-n", "sim.vvp", "+name=" + name], cwd=d,
                       capture_output=True, text=True, env=ENV)
    out = s.stdout
    return "PASSOU" in out and "FALHOU" not in out, time.time() - t0, out


def main():
    args = sys.argv[1:]
    java = "--java" in args
    veri = "--verilog" in args
    if not java and not veri:
        java = veri = True
    filt = [a for a in args if not a.startswith("--")]
    tsts = sorted(glob.glob(os.path.join(HDL, "*.tst")))
    if filt:
        tsts = [t for t in tsts if any(f.lower() == os.path.basename(t)[:-4].lower() or
                                       f.lower() in os.path.basename(t).lower() for f in filt)]
    if veri:
        subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gera_verilog.py")], check=True)
    # "ROM32K load" é do simulador oficial; no iverilog o computador roda com tools/roda.py
    SO_JAVA = {"ComputerOla"}
    jobs = []
    for t in tsts:
        if java:
            jobs.append(("java", t))
        if veri and os.path.basename(t)[:-4] not in SO_JAVA:
            jobs.append(("verilog", t))
    fails = []
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as ex:
        futs = {ex.submit(run_java if k == "java" else run_verilog, t): (k, t) for k, t in jobs}
        for f in concurrent.futures.as_completed(futs):
            k, t = futs[f]
            ok, dt, out = f.result()
            print("%s  %-8s %-22s %6.1fs" % ("PASSOU" if ok else "FALHOU", k,
                                            os.path.basename(t)[:-4], dt), flush=True)
            if not ok:
                fails.append((k, t, out))
    for k, t, out in fails:
        print("\n===== %s (%s) =====\n%s" % (os.path.basename(t), k, "\n".join(out.splitlines()[-25:])))
    print("\n%d de %d testes passaram." % (len(jobs) - len(fails), len(jobs)))
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
