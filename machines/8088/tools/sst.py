#!/usr/bin/env python3
"""Roda a suíte SingleStepTests (8088) contra a CPU8088 em HDL.

Uso: sst.py [-n N] [-v] [-w N] [opcode ...]     (ex.: sst.py 00 01 F6.7; sem opcode: todos)
  -n N   testes por opcode (padrão: todos os baixados, uns 200)
  -v     mostra os detalhes das falhas
  -w N   memória lenta: de 0 a N estados de espera sorteados por ciclo de barramento

Os testes foram capturados de um AMD D8088 (baixe com tools/baixa_sst.py). Compara:
  - registradores, flags (só as definidas: metadata.json) e memória;
  - cada acesso da EU ao barramento, na ordem: tipo, endereço e byte. É o que
    distingue um 8088 de um 8086: uma palavra são dois acessos, o byte baixo antes;
  - os clocks de cada instrução. Isto é só medido: o microcódigo é próprio, e não
    imita o tempo do original.
Metade dos testes começa com a fila cheia, e a outra metade, com ela vazia.
Opcodes não testados: os marcados 'prefix' e os que a suíte não inclui.
"""
import concurrent.futures
import gzip
import hashlib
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
SIM = os.path.join(B, "verilator", "Vtb")
REGS = ["ax", "bx", "cx", "dx", "cs", "ss", "ds", "es", "sp", "bp", "si", "di", "ip", "flags"]
INJ = [("ax", "dut.EU_0.RegFile8086_0.RegisterW_0"), ("bx", "dut.EU_0.RegFile8086_0.RegisterW_3"),
       ("cx", "dut.EU_0.RegFile8086_0.RegisterW_1"), ("dx", "dut.EU_0.RegFile8086_0.RegisterW_2"),
       ("cs", "dut.BIU_0.SegRegs_0.Register_1"), ("ss", "dut.BIU_0.SegRegs_0.Register_2"),
       ("ds", "dut.BIU_0.SegRegs_0.Register_3"), ("es", "dut.BIU_0.SegRegs_0.Register_0"),
       ("sp", "dut.EU_0.RegFile8086_0.RegisterW_4"), ("bp", "dut.EU_0.RegFile8086_0.RegisterW_5"),
       ("si", "dut.EU_0.RegFile8086_0.RegisterW_6"), ("di", "dut.EU_0.RegFile8086_0.RegisterW_7"),
       ("pc", "dut.BIU_0.Register_0")]
FILA = "dut.BIU_0.PrefetchQueue_0"
FLAGBITS = [(0, 0), (1, 2), (2, 4), (3, 6), (4, 7), (5, 11), (6, 8), (7, 9), (8, 10)]  # Bit_k -> bit


def build():
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gera_verilog.py")], check=True,
                   stdout=subprocess.DEVNULL)
    os.makedirs(B, exist_ok=True)
    L = ["task inject(input [15:0] " + ", ".join("v_" + r for r in REGS + ["pc"]) +
         ", input [2:0] v_n, input [31:0] v_q);", "begin"]
    for r, path in INJ:
        for i in range(16):
            L.append("    %s.Bit_%d.DFF_0.out = v_%s[%d];" % (path, i, r, i))
    for k, b in FLAGBITS:
        L.append("    dut.EU_0.FlagsReg_0.Bit_%d.DFF_0.out = v_flags[%d];" % (k, b))
    # a fila: ponteiro de escrita (Bit_2, Bit_3), contador (Bit_4 a Bit_6) e os 4 bytes
    for k in range(5):
        L.append("    %s.Bit_%d.DFF_0.out = v_n[%d];" % (FILA, k + 2, (0, 1, 0, 1, 2)[k]))
    for k in range(4):
        for i in range(8):
            L.append("    %s.Register8_%d.Bit_%d.DFF_0.out = v_q[%d];" % (FILA, k, i, 8 * k + i))
    L += ["end", "endtask"]
    vh = "\n".join(L) + "\n"
    open(os.path.join(B, "sst_inject.vh"), "w").write(vh)
    deps = [l.strip() for l in open(os.path.join(GEN, "deps", "CPU8088.txt")) if l.strip()]
    fontes = deps + [os.path.join(ROOT, "sim", "tb_sst.v")]
    h = hashlib.sha256(vh.encode())
    for f in fontes:
        h.update(open(f, "rb").read())
    carimbo = os.path.join(B, "verilator", "fontes.sha256")
    if os.path.exists(SIM) and os.path.exists(carimbo) and open(carimbo).read() == h.hexdigest():
        return
    print("(Verilator: compilando a CPU, uns 15 s)", flush=True)
    r = subprocess.run([os.path.join(OSS, "verilator"), "--binary", "--timing", "-O3", "-Wno-fatal", "-Wno-lint",
                        "-Wno-style", "-Wno-UNOPTFLAT", "-Wno-MULTIDRIVEN", "-Wno-TIMESCALEMOD",
                        "-j", str(os.cpu_count() or 1), "-I" + B, '-DVECFILE="vec.txt"', "--top-module", "tb",
                        "-Mdir", os.path.dirname(SIM)] + fontes, capture_output=True, text=True, env=ENV)
    if r.returncode:
        sys.exit(r.stdout[-3000:] + r.stderr[-3000:])
    open(carimbo, "w").write(h.hexdigest())


def mask_for(meta, op):
    m = meta["opcodes"].get(op.split(".")[0], {})
    if "." in op and "reg" in m:
        m = m["reg"].get(op.split(".")[1], {})
    return m.get("flags-mask", 0xFFFF), m.get("status", "normal")


def acessos(cycles):
    """Os acessos da EU nos ciclos da suíte: [(tipo, endereço, byte ou None)]."""
    r = []
    atual = None
    for pinos, bus, _, _, _, _, dado, estado, t, _, _ in cycles:
        if pinos & 1:                           # ALE: começa um ciclo
            atual = [estado, bus, None]
            if estado in ("MEMR", "MEMW", "IOR", "IOW"):
                r.append(atual)
        elif t in ("T3", "Tw") and atual:
            atual[2] = dado
    return r


def compara_acessos(quer, tem, fmask):
    for k, q in enumerate(quer):
        if k >= len(tem):
            return "faltou o acesso %s %05x" % (q[0], q[1])
        g = tem[k]
        m = fmask.get(q[1], 0xFF) if q[0] == "MEMW" else 0xFF    # flags indefinidas na pilha
        if q[0] != g[0] or q[1] != g[1] or q[2] is not None and q[2] & m != g[2] & m:
            return "acesso %d: %s %05x=%02x (esperado %s %05x=%s)" % (
                (k,) + g + (q[0], q[1], "--" if q[2] is None else "%02x" % q[2]))
    if len(tem) > len(quer):
        return "acesso a mais: %s %05x=%02x" % tem[len(quer)]


def run_op(op, ntests, meta, espera=0):
    tests = json.load(gzip.open(os.path.join(SST, op + ".json.gz")))[:ntests]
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
        L.append("%d" % len(ini["queue"]) + "".join(" %x" % b for b in ini["queue"]))
        L.append("%d" % len(ini["ram"]))
        L += ["%x %x" % (a, v) for a, v in ini["ram"]]
        L.append("%d" % len(fram))
        L.append(" ".join("%x" % a for a in fram))
        exp[k] = (t, fregs, fram)
    open(os.path.join(d, "vec.txt"), "w").write("\n".join(L) + "\n")
    r = subprocess.run([SIM, "+verilator+quiet", "+espera=%d" % espera], cwd=d, capture_output=True,
                       text=True, env=ENV)
    out = r.stdout.split("\n")
    fails, cur, writes, mem, bus, clocks = [], None, [], {}, [], []
    passed = 0
    for line in out:
        p = line.split()
        if not p:
            continue
        if p[0] == "B":
            bus.append((p[1], int(p[2], 16), int(p[3], 16)))
            if p[1] == "MEMW":
                writes.append(bus[-1][1])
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
            e = compara_acessos(acessos(t["cycles"]), bus, fmask)
            if e:
                diffs.append(e)
            clocks.append((cyc, len(t["cycles"]), len(t["initial"]["queue"])))
            if cyc >= 40000:
                diffs.append("não terminou")
            if diffs:
                fails.append((t, diffs))
            else:
                passed += 1
            cur, writes, bus = None, [], []
    return op, status, passed, len(tests), fails, clocks, r.stderr[-500:]


def main():
    args = sys.argv[1:]
    n, verbose, espera = None, False, 0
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
    if not os.path.exists(os.path.join(SST, "metadata.json")):
        sys.exit("falta a suíte: rode tools/baixa_sst.py")
    meta = json.load(open(os.path.join(SST, "metadata.json")))
    ops = args or sorted(f[:-8] for f in os.listdir(SST) if f.endswith(".json.gz"))
    build()
    tot_ok = tot = 0
    bad, tempo = [], []
    with concurrent.futures.ProcessPoolExecutor() as ex:
        for op, status, ok, cnt, fails, clocks, err in ex.map(run_op, ops, [n] * len(ops), [meta] * len(ops), [espera] * len(ops)):
            tot_ok += ok
            tot += cnt
            tempo += clocks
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
    nosso, real = sum(c[0] for c in tempo), sum(c[1] for c in tempo)
    if real and not espera:
        print("Clocks: %d aqui, %d no 8088 real (%+.1f%%); iguais em %d testes"
              % (nosso, real, 100.0 * (nosso - real) / real, sum(c[0] == c[1] for c in tempo)))


if __name__ == "__main__":
    main()
