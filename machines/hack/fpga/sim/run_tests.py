#!/usr/bin/env python3
"""Roda os .tst oficiais dos projetos 1, 2, 3 e 5 contra os SEUS chips
traduzidos (gen/), em paralelo, e mostra um resumo.

Uso: run_tests.py [filtro ...]     (ex.: run_tests.py ALU CPU Computer)
"""
import concurrent.futures
import glob
import os
import re
import subprocess
import sys
import time

FPGA = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECTS = os.path.join(FPGA, "..", "projects")
TEST_DIRS = ["1", "2", "3/a", "3/b", "5"]
BUILD = os.path.join(FPGA, "build", "tests")

SKIP = {
    "Memory.tst": "espera teclas (while) e supõe leitura instantânea; "
                  "a sua Memory é testada pelos testes Computer*",
    "RAM4K.tst":  "65 mil DFFs de Nand: o iverilog passou de 8 GB e 16 min só compilando",
    "RAM16K.tst": "262 mil DFFs de Nand: grande demais para simular; no FPGA vira BSRAM",
}

IVERILOG = ["iverilog", "-g2012", "-Wall", "-Wno-timescale", "-Wno-portbind",
            "-I", os.path.join(FPGA, "sim"), "-I", os.path.join(FPGA, "rtl")]


def deps(name):
    with open(os.path.join(FPGA, "gen", "deps", name)) as fh:
        return [os.path.join(FPGA, l.strip()) for l in fh if l.strip()]


def run_one(tst):
    name = os.path.basename(tst)[:-4]
    d = os.path.join(BUILD, name)
    os.makedirs(d, exist_ok=True)
    chip = re.search(r"load\s+(\w+)\.hdl", open(tst).read()).group(1)
    t0 = time.time()
    py = [sys.executable, os.path.join(FPGA, "sim", "tst2v.py")]

    if chip == "Computer":
        subprocess.run(py + ["computer", tst, os.path.join(d, "test.vh")], check=True)
        srcs = deps("Computer.fpga.txt") + [os.path.join(FPGA, "top", "hack_system.v"),
                                            os.path.join(FPGA, "sim", "tb_computer.v")]
        defs = ["-DDESIGN_USER"]
    else:
        tb = os.path.join(d, "tb.v")
        subprocess.run(py + ["chip", tst, tb, "--sig", os.path.join(FPGA, "gen", "signatures.json")],
                       check=True)
        srcs = deps(chip + ".txt") + [tb]
        defs = []

    comp = subprocess.run(IVERILOG + defs + ["-I", d, "-o", os.path.join(d, "sim.vvp")] + srcs,
                          capture_output=True, text=True)
    if comp.returncode != 0:
        return name, False, time.time() - t0, "erro de compilação:\n" + comp.stderr
    sim = subprocess.run(["vvp", "-n", "sim.vvp", "+name=" + name], cwd=d,
                         capture_output=True, text=True)
    out = "\n".join(l for l in sim.stdout.splitlines()
                    if "finish called" not in l and "Not enough words" not in l)
    open(os.path.join(d, "log.txt"), "w").write(out + "\n")
    ok = "PASSOU" in out and "FALHOU" not in out
    return name, ok, time.time() - t0, out


def main():
    filters = sys.argv[1:]
    tsts = []
    for td in TEST_DIRS:
        for t in sorted(glob.glob(os.path.join(PROJECTS, td, "*.tst"))):
            base = os.path.basename(t)
            if filters and not any(f.lower() in base.lower() for f in filters):
                continue
            if base in SKIP:
                print("PULADO  %-16s %s" % (base[:-4], SKIP[base]))
                continue
            tsts.append(t)

    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=os.cpu_count()) as ex:
        futs = {ex.submit(run_one, t): t for t in tsts}
        for f in concurrent.futures.as_completed(futs):
            name, ok, dt, out = f.result()
            results[futs[f]] = (name, ok, dt, out)
            print("%s  %-16s %6.1fs" % ("PASSOU" if ok else "FALHOU", name, dt), flush=True)

    failed = [r for r in results.values() if not r[1]]
    for name, _, _, out in failed:
        print("\n===== %s =====\n%s" % (name, "\n".join(out.splitlines()[:30])))
    print("\n%d de %d testes passaram." % (len(results) - len(failed), len(results)))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
