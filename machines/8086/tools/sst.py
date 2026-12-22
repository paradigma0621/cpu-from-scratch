#!/usr/bin/env python3
"""Roda a suíte SingleStepTests (8086) contra a CPU8086 em HDL.

Uso: sst.py [-n N] [-v] [-w N] [opcode ...]     (ex.: sst.py 00 01 F6.7; sem opcode: todos)
  -n N   testes por opcode (padrão 50)
  -v     mostra os detalhes das falhas
  -w N   memória lenta: de 0 a N estados de espera sorteados por ciclo de barramento

Compara registradores, flags (só as definidas: metadata.json) e memória.
Opcodes não testados: os marcados 'prefix' e os que a suíte não inclui.
"""
import concurrent.futures
import json
import os
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
N2T = os.path.abspath(os.path.join(ROOT, "..", "hack"))
SST = os.path.join(ROOT, "testes", "sst")
B = os.path.join(ROOT, "build", "sst")
GEN = os.path.join(ROOT, "build", "gen")
OSS = os.path.abspath(os.path.join(ROOT, "..", "..", "..", "oss-cad-suite-linux-x64-20261112", "oss-cad-suite", "bin"))
ENV = dict(os.environ, PATH=OSS + os.pathsep + os.environ["PATH"])
IVERILOG = os.path.join(OSS, "iverilog")
VVP = os.path.join(OSS, "vvp")
REGS = ["ax", "bx", "cx", "dx", "cs", "ss", "ds", "es", "sp", "bp", "si", "di", "ip", "flags"]
INJ = [("ax", "dut.EU_0.RegFile8086_0.RegisterW_0"), ("bx", "dut.EU_0.RegFile8086_0.RegisterW_3"),
       ("cx", "dut.EU_0.RegFile8086_0.RegisterW_1"), ("dx", "dut.EU_0.RegFile8086_0.RegisterW_2"),
       ("cs", "dut.BIU_0.SegRegs_0.Register_1"), ("ss", "dut.BIU_0.SegRegs_0.Register_2"),
       ("ds", "dut.BIU_0.SegRegs_0.Register_3"), ("es", "dut.BIU_0.SegRegs_0.Register_0"),
       ("sp", "dut.EU_0.RegFile8086_0.RegisterW_4"), ("bp", "dut.EU_0.RegFile8086_0.RegisterW_5"),
       ("si", "dut.EU_0.RegFile8086_0.RegisterW_6"), ("di", "dut.EU_0.RegFile8086_0.RegisterW_7"),
       ("ip", "dut.BIU_0.Register_0")]
FLAGBITS = [(0, 0), (1, 2), (2, 4), (3, 6), (4, 7), (5, 11), (6, 8), (7, 9), (8, 10)]  # Bit_k -> bit


def build():
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gera_verilog.py")], check=True,
                   stdout=subprocess.DEVNULL)
    os.makedirs(B, exist_ok=True)
    L = ["task inject(input [15:0] " + ", ".join("v_" + r for r in REGS) + ");", "begin"]
    for r, path in INJ:
        for i in range(16):
            L.append("    %s.Bit_%d.DFF_0.out = v_%s[%d];" % (path, i, r, i))
    for k, b in FLAGBITS:
        L.append("    dut.EU_0.FlagsReg_0.Bit_%d.DFF_0.out = v_flags[%d];" % (k, b))
    L += ["end", "endtask"]
    open(os.path.join(B, "sst_inject.vh"), "w").write("\n".join(L) + "\n")
    deps = [l.strip() for l in open(os.path.join(GEN, "deps", "CPU8086.txt")) if l.strip()]
    r = subprocess.run([IVERILOG, "-g2012", "-Wno-timescale", "-Wno-implicit-dimensions",
                        "-I", B, '-DVECFILE="vec.txt"', "-o", os.path.join(B, "sim.vvp"), "-s", "tb"]
                       + deps + [os.path.join(ROOT, "sim", "tb_sst.v")],
                       capture_output=True, text=True, env=ENV)
    if r.returncode:
        sys.exit(r.stderr)


def mask_for(meta, op):
    m = meta["opcodes"].get(op.split(".")[0], {})
    if "." in op and "reg" in m:
        m = m["reg"].get(op.split(".")[1], {})
    return m.get("flags-mask", 0xFFFF), m.get("status", "normal")


def run_op(op, ntests, meta, espera=0):
    tests = json.load(open(os.path.join(SST, op + ".json")))[:ntests]
    mask, status = mask_for(meta, op)
    d = os.path.join(B, "run", op)
    os.makedirs(d, exist_ok=True)
    L, exp = [], {}
    for k, t in enumerate(tests):
        ini, fin = t["initial"], t["final"]
        regs = [ini["regs"][r] for r in REGS]
        fregs = [fin["regs"].get(r, ini["regs"][r]) for r in REGS]
        fram = {}
        for a, v in ini["ram"]:
            fram[a] = v
        for a, v in fin["ram"]:
            fram[a] = v
        L.append("T %d" % k)
        L.append(" ".join("%x" % v for v in regs))
        L.append("%d" % len(ini["ram"]))
        L += ["%x %x" % (a, v) for a, v in ini["ram"]]
        L.append("%d" % len(fram))
        L.append(" ".join("%x" % a for a in fram))
        exp[k] = (t, fregs, fram)
    open(os.path.join(d, "vec.txt"), "w").write("\n".join(L) + "\n")
    r = subprocess.run([VVP, "-n", os.path.join(B, "sim.vvp"), "+espera=%d" % espera], cwd=d, capture_output=True,
                       text=True, env=ENV)
    out = r.stdout.split("\n")
    fails, cur, writes, mem = [], None, [], {}
    passed = 0
    for line in out:
        p = line.split()
        if not p:
            continue
        if p[0] == "W":
            writes.append(int(p[1], 16))
        elif p[0] == "R":
            cur = (int(p[1]), [int(x, 16) for x in p[2:16]], int(p[16]))
            mem = {}
        elif p[0] == "M":
            mem[int(p[1], 16)] = int(p[2], 16)
        elif p[0] == "E" and cur:
            k, got, cyc = cur
            t, fregs, fram = exp[k]
            diffs = []
            for i, rn in enumerate(REGS):
                g, e = got[i], fregs[i]
                if rn == "flags":
                    g, e = g & mask, e & mask
                if g != e:
                    diffs.append("%s=%04x (esperado %04x)" % (rn, g, e))
            # Erro de divisão (INT 0): as flags indefinidas também vão para a pilha;
            # a palavra de flags empilhada é comparada com a mesma máscara.
            fmask = {}
            if fregs[12] == 0x400 and fregs[4] == 0 and mask != 0xFFFF:
                fa = (fregs[5] << 4) + ((fregs[8] + 4) & 0xFFFF)
                fmask = {fa & 0xFFFFF: mask & 0xFF, (fa + 1) & 0xFFFFF: mask >> 8}
            for a, v in fram.items():
                m = fmask.get(a, 0xFF)
                if (mem.get(a, -1) & m) != (v & m) or a not in mem:
                    diffs.append("[%05x]=%02x (esperado %02x)" % (a, mem.get(a, -1), v))
            for a in writes:
                if a not in fram:
                    diffs.append("escrita indevida em %05x" % a)
            if cyc >= 40000:
                diffs.append("não terminou")
            if diffs:
                fails.append((t, diffs))
            else:
                passed += 1
            cur, writes = None, []
    return op, status, passed, len(tests), fails, r.stderr[-500:]


def main():
    args = sys.argv[1:]
    n, verbose, espera = 50, False, 0
    if "-w" in args:
        i = args.index("-w")
        espera = int(args[i + 1])
        del args[i:i + 2]
    if "-n" in args:
        i = args.index("-n")
        n = int(args[i + 1])
        del args[i:i + 2]
    if "-v" in args:
        verbose = True
        args.remove("-v")
    meta = json.load(open(os.path.join(SST, "metadata.json")))
    ops = args or sorted(f[:-5] for f in os.listdir(SST) if f != "metadata.json")
    build()
    tot_ok = tot = 0
    bad = []
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as ex:
        for op, status, ok, cnt, fails, err in ex.map(lambda o: run_op(o, n, meta, espera), ops):
            tot_ok += ok
            tot += cnt
            mark = "ok   " if ok == cnt else "FALHA"
            if ok != cnt or len(ops) <= 40:
                print("%s %-6s %4d/%-4d %s" % (mark, op, ok, cnt, "" if status == "normal" else status),
                      flush=True)
            if fails:
                bad.append(op)
                for t, diffs in fails[:3 if verbose else 1]:
                    print("      %-34s %s" % (t["name"][:34], "; ".join(diffs[:4])))
            if err.strip() and ok != cnt:
                print("      stderr:", err.strip()[:300])
    print("\nTotal: %d de %d testes passaram (%d opcodes; com falha: %s)"
          % (tot_ok, tot, len(ops), " ".join(bad) if bad else "nenhum"))


if __name__ == "__main__":
    main()
