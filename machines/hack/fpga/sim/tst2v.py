#!/usr/bin/env python3
"""Converte um script de teste do nand2tetris (.tst + .cmp) em Verilog.

Uso:
  tst2v.py chip     <arquivo.tst> <tb.v> --sig gen/signatures.json
        gera um testbench completo para o chip carregado no .tst (os SEUS
        chips traduzidos em gen/); funciona para os projetos 1, 2, 3 e 5.
  tst2v.py computer <arquivo.tst> <test.vh>
        corpo para sim/tb_computer.v (ComputerAdd/Max/Rect).
  tst2v.py alu|cpu  <arquivo.tst> <test.vh>
        corpo para sim/tb_alu.v / sim/tb_cpu.v (versão de referência, rtl/).

Cada comando 'output' do .tst vira chamadas chk(...) que comparam o sinal do
Verilog com a linha correspondente do .cmp (campos com '*' são ignorados).
"""
import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from hdl2v import vname  # noqa: E402

RAM_RE = re.compile(r"^RAM(?:16K)?\[(\d+)\]$")

# Alvos com mapeamento fixo pino -> expressão Verilog.
FIXED = {
    "alu": {
        "set": {p: p for p in ["x", "y", "zx", "nx", "zy", "ny", "f", "no"]},
        "out": {p: p for p in ["x", "y", "zx", "nx", "zy", "ny", "f", "no", "out", "zr", "ng"]},
    },
    "cpu": {
        "set": {"inM": "inM", "instruction": "instruction", "reset": "reset"},
        "out": {"inM": "inM", "instruction": "instruction", "reset": "reset",
                "outM": "outM", "writeM": "writeM", "addressM": "addressM",
                "pc": "pc", "DRegister": "d_view(0)"},
    },
    "computer": {
        "set": {"reset": "reset"},
        "out": {"reset": "reset", "ARegister": "`A_REG", "DRegister": "`D_REG", "PC": "`PC_REG"},
    },
}


def tokenize(text):
    """Separa o .tst em comandos (listas de palavras) e chaves de repeat/while."""
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    toks, cur, i = [], [], 0
    while i < len(text):
        ch = text[i]
        if text.startswith("//", i):
            while i < len(text) and text[i] != "\n":
                i += 1
            continue
        if ch == '"':
            j = text.index('"', i + 1)
            cur.append(text[i:j + 1])
            i = j + 1
            continue
        if ch in ",;":
            if cur:
                toks.append(cur)
            cur = []
        elif ch in "{}":
            if cur:
                toks.append(cur)
            cur = []
            toks.append([ch])
        elif not ch.isspace():
            j = i
            while j < len(text) and not text[j].isspace() and text[j] not in ',;{}"':
                j += 1
            cur.append(text[i:j])
            i = j
            continue
        i += 1
    if cur:
        toks.append(cur)
    return toks


def expand(toks):
    """Desenrola os blocos 'repeat N { ... }'."""
    out, i = [], 0
    while i < len(toks):
        t = toks[i]
        if t[0] == "repeat":
            n = int(t[1]) if len(t) > 1 else 1
            assert toks[i + 1] == ["{"], "esperava '{' depois de repeat"
            depth, j = 1, i + 2
            while depth:
                if toks[j] == ["{"]:
                    depth += 1
                elif toks[j] == ["}"]:
                    depth -= 1
                j += 1
            out.extend(expand(toks[i + 2:j - 1]) * n)
            i = j
        elif t[0] == "while":
            sys.exit("comando 'while' não suportado (teste interativo)")
        else:
            out.append(t)
            i += 1
    return out


def parse_value(s):
    s = s.strip()
    if s.startswith("%B"):
        return int(s[2:], 2)
    if s.startswith("%X"):
        return int(s[2:], 16)
    if s.startswith("%D"):
        s = s[2:]
    return int(s) & 0xFFFF


def parse_output_list(words):
    cols = []
    for w in words:
        name, kind = (w.split("%", 1)[0], w.split("%", 1)[1][0]) if "%" in w else (w, "B")
        name = name.replace("[]", "")
        m = re.match(r"^(\w+)\[0\]$", name)
        if m and not name.startswith("RAM"):
            name = m.group(1)
        cols.append((name, kind))
    return cols


def parse_field(text, kind):
    t = text.strip()
    if not t or "*" in t or kind == "S":
        return None
    if kind == "B":
        return int(t, 2)
    if kind == "X":
        return int(t, 16)
    return int(t) & 0xFFFF


def body_statements(cmds, cmp_rows, cols, set_expr, out_expr, tst_dir):
    v, row = [], 0
    for c in cmds:
        op = c[0]
        if op in ("load", "output-file", "compare-to", "output-list", "echo", "clear-echo"):
            continue
        if op == "ROM32K" and c[1] == "load":
            v.append('load_rom("%s");' % os.path.join(tst_dir, c[2]))
        elif op == "set":
            v.append(set_expr(c[1], parse_value(c[2])))
        elif op == "eval":
            v.append("#1;")
        elif op == "tick":
            v.append("do_tick;")
        elif op == "tock":
            v.append("do_tock;")
        elif op == "output":
            line = cmp_rows[row]
            fields = line.strip().strip("|").split("|")
            assert len(fields) == len(cols), "colunas não batem na linha: " + line
            for (name, kind), f in zip(cols, fields):
                exp = parse_field(f, kind)
                if exp is None or name == "time":
                    continue
                v.append('chk(%d, "%s", {16\'d0, %s}, %d);' % (row + 1, name, out_expr(name), exp))
            v.append('row_done(%d, "%s");' % (row + 1, line.replace("\\", "")))
            row += 1
        else:
            sys.exit("comando de teste não suportado: %s" % " ".join(c))
    if row != len(cmp_rows):
        sys.exit("o .tst gera %d saídas mas o .cmp tem %d linhas" % (row, len(cmp_rows)))
    return v


def chip_testbench(chip, sig, stmts, tst_name):
    """Testbench completo para um chip traduzido."""
    hidden = sig["hidden"]
    L = ["`timescale 1ns/1ps",
         "// Gerado por sim/tst2v.py a partir de %s -- não editar." % tst_name,
         "module tb;"]
    if "clk" in hidden:
        L.append("    reg clk = 0;")
    if "ce" in hidden:
        L.append("    reg ce = 1;")
    if "kbd" in hidden:
        L.append("    reg [15:0] kbd = 0;")
    if "vaddr" in hidden:
        L.append("    reg [12:0] vaddr = 0;")
    if "vdata" in hidden:
        L.append("    wire [15:0] vdata;")
    for n, w in sig["ins"]:
        L.append("    reg  %s s_%s = 0;" % ("[%d:0]" % (w - 1) if w > 1 else "     ", n))
    for n, w in sig["outs"]:
        L.append("    wire %s s_%s;" % ("[%d:0]" % (w - 1) if w > 1 else "     ", n))
    conns = []
    for h in hidden:
        conns.append(".%s(%s)" % (h, "clk" if h == "vclk" else h))
    for n, _ in sig["ins"] + sig["outs"]:
        conns.append(".%s(s_%s)" % (vname(n), n))
    L.append("    n2t_%s dut (%s);" % (chip, ", ".join(conns)))
    L += [
        "",
        '    `include "tb_common.vh"',
        "",
        "    // Após o tick, o simulador do curso mostra em ARegister[]/DRegister[] o",
        "    // valor interno já calculado (o próximo); após o tock, o atual.",
        "    reg ticked = 0;",
        "    task do_tick; begin ticked = 1; #1; end endtask",
        "    task do_tock; begin ticked = 0; %s#1; %s#1; end endtask"
        % (("clk = 1; ", "clk = 0; ") if "clk" in hidden else ("", "")),
        "    function [15:0] reg_view(input [15:0] cur, input [15:0] nxt, input load);",
        "        reg_view = (ticked && load) ? nxt : cur;",
        "    endfunction",
        "",
        "    initial begin",
        "        #1;  // deixa os 'initial' do circuito rodarem antes do teste",
    ]
    L += ["        " + s for s in stmts]
    L += ['        report("%s");' % tst_name, "        $finish;", "    end", "endmodule", ""]
    return "\n".join(L)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("target", choices=["chip", "computer", "alu", "cpu"])
    ap.add_argument("tst")
    ap.add_argument("out")
    ap.add_argument("--sig")
    a = ap.parse_args()

    tst_dir = os.path.dirname(os.path.abspath(a.tst))
    cmds = expand(tokenize(open(a.tst).read()))
    cmp_rows = cols = chip = None
    for c in cmds:
        if c[0] == "compare-to":
            lines = [l.rstrip("\n") for l in open(os.path.join(tst_dir, c[1])) if l.strip()]
            cmp_rows = lines[1:]
        elif c[0] == "output-list":
            cols = parse_output_list(c[1:])
        elif c[0] == "load" and c[1].endswith(".hdl"):
            chip = c[1][:-4]
    assert cmp_rows is not None and cols is not None

    if a.target == "chip":
        sigs = json.load(open(a.sig))
        sig = sigs[chip]
        widths = dict(sig["ins"] + sig["outs"])

        def set_expr(name, val):
            if name not in dict(sig["ins"]):
                sys.exit("set em pino desconhecido: %s" % name)
            w = widths[name]
            return "s_%s = %d'd%d;" % (name, w, val & ((1 << w) - 1))

        def out_expr(name):
            if name in widths:
                return "s_" + name
            if name in ("ARegister", "DRegister"):
                p = "dut.%s_0" % name
                return "reg_view(%s.out, %s.in, %s.load)" % (p, p, p)
            sys.exit("sem mapeamento para a coluna '%s'" % name)

        stmts = body_statements(cmds, cmp_rows, cols, set_expr, out_expr, tst_dir)
        open(a.out, "w").write(chip_testbench(chip, sig, stmts, os.path.basename(a.tst)))
        return

    cfg = FIXED[a.target]

    def set_expr(name, val):
        m = RAM_RE.match(name)
        if m and a.target == "computer":
            return "set_ram(%s, 16'd%d);" % (m.group(1), val)
        return "%s = %d;" % (cfg["set"][name], val)

    def out_expr(name):
        m = RAM_RE.match(name)
        if m and a.target == "computer":
            return "ram_word(%s)" % m.group(1)
        if name not in cfg["out"]:
            sys.exit("sem mapeamento para a coluna '%s'" % name)
        return cfg["out"][name]

    stmts = body_statements(cmds, cmp_rows, cols, set_expr, out_expr, tst_dir)
    with open(a.out, "w") as fh:
        fh.write("// Gerado por tst2v.py a partir de %s -- não editar.\n" % os.path.basename(a.tst))
        fh.write("\n".join(stmts) + "\n")


if __name__ == "__main__":
    main()
