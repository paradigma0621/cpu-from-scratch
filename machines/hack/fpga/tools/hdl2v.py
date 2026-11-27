#!/usr/bin/env python3
"""hdl2v.py -- traduz os .hdl do nand2tetris para Verilog estrutural.

Uso: hdl2v.py --out <dir> <pasta-com-hdl> [<pasta-com-hdl> ...]

Gera, em <dir>:
  <Chip>.v                 um módulo Verilog por chip, instância por instância
  signatures.json          pinos, larguras e portas implícitas de cada chip
  deps/<Chip>.txt          arquivos .v necessários para simular <Chip>
  deps/Computer.fpga.txt   idem para o computador do FPGA (RAM16K -> BSRAM)

Regras de tradução (as mesmas que se faria à mão):
  1. CHIP/IN/OUT       -> module com input/output e larguras.
  2. Pinos internos    -> 'wire', com a largura deduzida do pino que os alimenta.
  3. Pinos de entrada não ligados valem 0; true/false preenchem a largura.
  4. Várias ligações no mesmo pino (sel[1]=x, sel[0]=y) -> concatenação {x, y}.
  5. Fatia no pino da peça (out[0..7]=w) ou saída ligada a vários nomes
     -> fio intermediário + assign.
  6. Portas implícitas: o HDL esconde o clock (e o simulador esconde a tela e
     o teclado). Todo chip que contém, direta ou indiretamente, uma peça que
     precisa delas ganha as portas clk/ce/kbd/vclk/vaddr/vdata.
  7. Todo módulo ganha o prefixo n2t_ (n2t_Mux, n2t_ALU...), para não colidir
     com bibliotecas de células do FPGA; as instâncias continuam Mux_0, ALU_0...
"""
import argparse
import glob
import json
import os
import re
import sys

# Portas implícitas: nome -> (direção, largura). A ordem aqui é a ordem no módulo.
HIDDEN = {
    "clk":   ("input", 1),    # clock do FPGA
    "ce":    ("input", 1),    # clock enable: registradores só mudam na fase de commit
    "kbd":   ("input", 16),   # código da tecla (Keyboard)
    "vclk":  ("input", 1),    # porta de vídeo da Screen
    "vaddr": ("input", 13),
    "vdata": ("output", 16),
}

# Chips que não vêm dos seus .hdl: primitivos do curso e chips "built-in" do
# simulador. Implementados à mão em fpga/prims/.
BUILTINS = {
    "Nand":      {"ins": [("a", 1), ("b", 1)], "outs": [("out", 1)], "hidden": []},
    "DFF":       {"ins": [("in", 1)], "outs": [("out", 1)], "hidden": ["clk", "ce"]},
    # ARegister/DRegister do curso = Register com outro nome; o wrapper usa o SEU Register.
    "ARegister": {"ins": [("in", 16), ("load", 1)], "outs": [("out", 16)], "uses": ["Register"]},
    "DRegister": {"ins": [("in", 16), ("load", 1)], "outs": [("out", 16)], "uses": ["Register"]},
    "ROM32K":    {"ins": [("address", 15)], "outs": [("out", 16)], "hidden": ["clk"]},
    "Screen":    {"ins": [("in", 16), ("load", 1), ("address", 13)], "outs": [("out", 16)],
                  "hidden": ["clk", "ce", "vclk", "vaddr", "vdata"]},
    "Keyboard":  {"ins": [], "outs": [("out", 16)], "hidden": ["kbd"]},
}

# No computador do FPGA estes chips seus são trocados por BSRAM (fpga/prims/).
FPGA_REPLACED = {
    "RAM16K": {"ins": [("in", 16), ("load", 1), ("address", 14)], "outs": [("out", 16)],
               "hidden": ["clk", "ce"]},
}

VERILOG_KEYWORDS = set("""
always and assign automatic begin buf bufif0 bufif1 case casex casez cell cmos config
deassign default defparam design disable edge else end endcase endconfig endfunction
endgenerate endmodule endprimitive endspecify endtable endtask event for force forever
fork function generate genvar highz0 highz1 if ifnone incdir include initial inout input
instance integer join large liblist library localparam macromodule medium module nand
negedge nmos nor noshowcancelled not notif0 notif1 or output parameter pmos posedge
primitive pull0 pull1 pulldown pullup pulsestyle_onevent pulsestyle_ondetect rcmos real
realtime reg release repeat rnmos rpmos rtran rtranif0 rtranif1 scalared showcancelled
signed small specify specparam strong0 strong1 supply0 supply1 table task time tran
tranif0 tranif1 tri tri0 tri1 triand trior trireg unsigned use uwire vectored wait wand
weak0 weak1 while wire wor xnor xor bit byte int logic shortint longint string do final
unique priority return break continue const import export type typedef enum struct union
""".split())


# Prefixo dos nomes de módulo no Verilog: evita colisão com bibliotecas de
# células (a do Gowin no Yosys já tem módulos chamados ALU e DFF).
PREFIX = "n2t_"


class HdlError(Exception):
    pass


def vname(n):
    return n + "_" if n in VERILOG_KEYWORDS else n


# ---------------------------------------------------------------------------
# Leitura do HDL
# ---------------------------------------------------------------------------
REF_RE = re.compile(r"^([A-Za-z_]\w*)(?:\[\s*(\d+)\s*(?:\.\.\s*(\d+)\s*)?\])?$")


def parse_ref(text, where):
    m = REF_RE.match(text.strip())
    if not m:
        raise HdlError("%s: referência inválida '%s'" % (where, text.strip()))
    name, a, b = m.group(1), m.group(2), m.group(3)
    if a is None:
        return (name, None)
    lo, hi = int(a), int(b) if b is not None else int(a)
    return (name, (lo, hi))


def parse_pins(text):
    pins = []
    for p in text.split(","):
        p = p.strip()
        if not p:
            continue
        m = re.match(r"^(\w+)\s*(?:\[\s*(\d+)\s*\])?$", p)
        if not m:
            raise HdlError("declaração de pino inválida: '%s'" % p)
        pins.append((m.group(1), int(m.group(2)) if m.group(2) else 1))
    return pins


def parse_hdl(path):
    raw = open(path, encoding="utf-8").read()
    text = re.sub(r"/\*.*?\*/", " ", raw, flags=re.S)
    text = re.sub(r"//[^\n]*", " ", text)
    m = re.search(r"\bCHIP\s+(\w+)\s*\{(.*)\}", text, re.S)
    if not m:
        raise HdlError("%s: não encontrei 'CHIP Nome { ... }'" % path)
    name, body = m.group(1), m.group(2)
    if "PARTS:" not in body:
        raise HdlError("%s: chip sem PARTS:" % path)
    header, parts_txt = body.split("PARTS:", 1)
    mi = re.search(r"\bIN\b(.*?);", header, re.S)
    mo = re.search(r"\bOUT\b(.*?);", header, re.S)
    ins = parse_pins(mi.group(1)) if mi else []
    outs = parse_pins(mo.group(1)) if mo else []

    parts = []
    for pm in re.finditer(r"(\w+)\s*\((.*?)\)\s*;", parts_txt, re.S):
        chip, args = pm.group(1), pm.group(2)
        src = "%s(%s);" % (chip, re.sub(r"\s+", " ", args).strip())
        where = "%s: %s" % (os.path.basename(path), src)
        conns = []
        for a in args.split(","):
            if not a.strip():
                continue
            if "=" not in a:
                raise HdlError("%s: ligação sem '='" % where)
            lhs, rhs = a.split("=", 1)
            lhs = parse_ref(lhs, where)
            rhs_s = rhs.strip()
            rhs = ("const", rhs_s) if rhs_s in ("true", "false") else parse_ref(rhs_s, where)
            conns.append((lhs, rhs))
        parts.append({"chip": chip, "conns": conns, "src": src, "where": where})
    return {"name": name, "ins": ins, "outs": outs, "parts": parts, "path": path}


# ---------------------------------------------------------------------------
# Assinaturas e portas implícitas
# ---------------------------------------------------------------------------
def build_sigs(chips, fpga):
    sigs = {}

    def get(name, stack=()):
        if name in sigs:
            return sigs[name]
        if name in stack:
            raise HdlError("chip recursivo: %s" % " -> ".join(stack + (name,)))
        if fpga and name in FPGA_REPLACED:
            s = dict(FPGA_REPLACED[name], kind="prim")
        elif name in chips:
            c = chips[name]
            hid = set()
            for p in c["parts"]:
                hid.update(get(p["chip"], stack + (name,))["hidden"])
            s = {"ins": c["ins"], "outs": c["outs"], "kind": "user",
                 "hidden": [h for h in HIDDEN if h in hid]}
        elif name in BUILTINS:
            b = BUILTINS[name]
            hid = set(b.get("hidden", []))
            for u in b.get("uses", []):
                hid.update(get(u, stack + (name,))["hidden"])
            s = {"ins": b["ins"], "outs": b["outs"], "kind": "prim",
                 "hidden": [h for h in HIDDEN if h in hid]}
        else:
            raise HdlError("chip desconhecido: %s (usado em %s)" % (name, " -> ".join(stack)))
        sigs[name] = s
        return s

    for n in list(chips) + list(BUILTINS):
        get(n)
    return sigs


def deps_of(top, chips, sigs, fpga):
    seen, order = set(), []

    def visit(n):
        if n in seen:
            return
        seen.add(n)
        if sigs[n]["kind"] == "user":
            for p in chips[n]["parts"]:
                visit(p["chip"])
        else:
            for u in BUILTINS.get(n, {}).get("uses", []):
                visit(u)
        order.append(n)

    visit(top)
    return order


# ---------------------------------------------------------------------------
# Geração de Verilog
# ---------------------------------------------------------------------------
def fmt_const(bits):
    """bits: lista msb->lsb de '0'/'1'."""
    w = len(bits)
    if all(b == "0" for b in bits):
        return "%d'h%s" % (w, "0" * ((w + 3) // 4)) if w > 1 else "1'b0"
    if all(b == "1" for b in bits) and w % 4 == 0 and w > 1:
        return "%d'h%s" % (w, "F" * (w // 4))
    return "%d'b%s" % (w, "".join(bits))


def gen_module(chip, sigs):
    name = chip["name"]
    sig = sigs[name]
    declared = {}
    for n, w in chip["ins"] + chip["outs"]:
        declared[n] = w
    in_names = {n for n, _ in chip["ins"]}
    out_names = {n for n, _ in chip["outs"]}

    def where(p):
        return p["where"]

    # Passo 1: larguras dos pinos internos (deduzidas de quem os alimenta).
    internal = {}
    for p in chip["parts"]:
        psig = sigs[p["chip"]]
        pouts = dict(psig["outs"])
        pins = dict(psig["ins"] + psig["outs"])
        for (lname, lsl), rhs in p["conns"]:
            if lname not in pins:
                raise HdlError("%s: o chip %s não tem o pino '%s'" % (where(p), p["chip"], lname))
            if lname in pouts and rhs[0] != "const":
                rname, rsl = rhs
                w = (lsl[1] - lsl[0] + 1) if lsl else pouts[lname]
                if rname not in declared:
                    if rsl is not None:
                        raise HdlError("%s: pino interno '%s' não pode ter índice" % (where(p), rname))
                    if rname in internal and internal[rname] != w:
                        raise HdlError("%s: '%s' com larguras diferentes (%d e %d)"
                                       % (where(p), rname, internal[rname], w))
                    internal[rname] = w

    def width(n):
        return declared[n] if n in declared else internal[n]

    def ref_expr(n, sl):
        vn = vname(n)
        if sl is None:
            return vn
        lo, hi = sl
        if width(n) == 1 and lo == hi == 0:
            return vn
        return "%s[%d]" % (vn, lo) if lo == hi else "%s[%d:%d]" % (vn, hi, lo)

    lines = []
    assigns = []
    temps = []
    counters = {}

    for p in chip["parts"]:
        pc = p["chip"]
        psig = sigs[pc]
        k = counters.get(pc, 0)
        counters[pc] = k + 1
        inst = "%s_%d" % (pc, k)
        conns = []
        for h in psig["hidden"]:
            conns.append(".%s(%s)" % (h, h))

        by_pin = {}
        for (lname, lsl), rhs in p["conns"]:
            by_pin.setdefault(lname, []).append((lsl, rhs))

        # Entradas da peça
        for pin, W in psig["ins"]:
            bits = ["0"] * W          # índice = número do bit; padrão: 0
            for lsl, rhs in by_pin.get(pin, []):
                lo, hi = lsl if lsl else (0, W - 1)
                if hi >= W:
                    raise HdlError("%s: %s[%d] fora da largura %d" % (where(p), pin, hi, W))
                n = hi - lo + 1
                if rhs[0] == "const":
                    for i in range(n):
                        bits[lo + i] = "1" if rhs[1] == "true" else "0"
                    continue
                rname, rsl = rhs
                if rname not in declared and rname not in internal:
                    raise HdlError("%s: pino '%s' não é entrada nem é alimentado por nenhuma peça"
                                   % (where(p), rname))
                if rname in out_names and rname not in internal:
                    raise HdlError("%s: saída '%s' usada como entrada" % (where(p), rname))
                rlo, rhi = rsl if rsl else (0, width(rname) - 1)
                if rhi - rlo + 1 != n:
                    raise HdlError("%s: larguras diferentes em %s=%s (%d e %d)"
                                   % (where(p), pin, rname, n, rhi - rlo + 1))
                for i in range(n):
                    bits[lo + i] = (rname, rlo + i)
            # Agrupa bits (msb -> lsb) em fatias contíguas.
            groups = []
            for b in reversed(range(W)):
                v = bits[b]
                if groups:
                    g = groups[-1]
                    if isinstance(v, str) and g[0] == "c":
                        g[1].append(v)
                        continue
                    if not isinstance(v, str) and g[0] == "s" and g[1] == v[0] and g[3] == v[1] + 1:
                        g[3] = v[1]
                        continue
                groups.append(["c", [v]] if isinstance(v, str) else ["s", v[0], v[1], v[1]])
            parts_e = []
            for g in groups:
                if g[0] == "c":
                    parts_e.append(fmt_const(g[1]))
                else:
                    _, n, hi, lo = g
                    full = (lo == 0 and hi == width(n) - 1)
                    parts_e.append(vname(n) if full else ref_expr(n, (lo, hi)))
            expr = parts_e[0] if len(parts_e) == 1 else "{" + ", ".join(parts_e) + "}"
            conns.append(".%s(%s)" % (vname(pin), expr))

        # Saídas da peça
        for pin, W in psig["outs"]:
            cs = by_pin.get(pin, [])
            if not cs:
                conns.append(".%s()" % vname(pin))
                continue
            direct = None
            if len(cs) == 1 and cs[0][0] is None:
                direct = cs[0]
            else:
                for c in cs:
                    if c[0] is None and c[1][1] is None:
                        direct = c
                        break
            rest = [c for c in cs if c is not direct]
            if direct is not None:
                rname, rsl = direct[1]
                conns.append(".%s(%s)" % (vname(pin), ref_expr(rname, rsl)))
                src = rname
            else:
                src = "%s_%s" % (inst, pin)
                temps.append("    wire %s%s;" % ("[%d:0] " % (W - 1) if W > 1 else "", src))
                conns.append(".%s(%s)" % (vname(pin), src))
            for lsl, (rname, rsl) in rest:
                if lsl is None:
                    s = vname(src)
                elif W == 1:
                    s = vname(src)
                else:
                    lo, hi = lsl
                    s = "%s[%d]" % (vname(src), lo) if lo == hi else "%s[%d:%d]" % (vname(src), hi, lo)
                assigns.append("    assign %s = %s;" % (ref_expr(rname, rsl), s))

        lines.append("    // %s" % p["src"])
        lines.append("    %s%s %s (%s);" % (PREFIX, pc, inst, ", ".join(conns)))

    # Cabeçalho do módulo
    ports = []
    for h in sig["hidden"]:
        d, w = HIDDEN[h]
        ports.append((d, w, h))
    for n, w in chip["ins"]:
        ports.append(("input", w, vname(n)))
    for n, w in chip["outs"]:
        ports.append(("output", w, vname(n)))

    rel = os.path.relpath(chip["path"], OUT_DIR)
    out = ["// Gerado por tools/hdl2v.py a partir de %s" % rel,
           "// Não edite: altere o .hdl e rode 'make gen'.",
           "module %s%s (" % (PREFIX, name)]
    for i, (d, w, n) in enumerate(ports):
        rng = "[%d:0] " % (w - 1) if w > 1 else ""
        out.append("    %-6s wire %-7s%s%s" % (d, rng, n, "," if i < len(ports) - 1 else ""))
    out.append(");")
    if internal:
        for n in sorted(internal, key=lambda x: (internal[x], x)):
            w = internal[n]
            out.append("    wire %s%s;" % ("[%d:0] " % (w - 1) if w > 1 else "", vname(n)))
    out += temps
    out.append("")
    out += lines
    if assigns:
        out.append("")
        out += assigns
    out.append("endmodule")
    return "\n".join(out) + "\n"


OUT_DIR = "."


def main():
    global OUT_DIR
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--prims", default="prims")
    ap.add_argument("dirs", nargs="+")
    a = ap.parse_args()
    OUT_DIR = a.out

    chips = {}
    for d in a.dirs:
        for f in sorted(glob.glob(os.path.join(d, "*.hdl"))):
            c = parse_hdl(f)
            if c["name"] in chips:
                raise HdlError("chip %s definido duas vezes (%s e %s)"
                               % (c["name"], chips[c["name"]]["path"], f))
            if c["name"] in BUILTINS:
                raise HdlError("%s: %s é primitivo e não deve ser redefinido" % (f, c["name"]))
            chips[c["name"]] = c

    sigs = build_sigs(chips, fpga=False)
    sigs_fpga = build_sigs(chips, fpga=True)
    for n in chips:
        if n in sigs_fpga and sigs[n]["hidden"] != sigs_fpga[n]["hidden"]:
            raise HdlError("portas implícitas de %s mudam no modo FPGA" % n)

    os.makedirs(os.path.join(a.out, "deps"), exist_ok=True)
    for n, c in chips.items():
        with open(os.path.join(a.out, n + ".v"), "w") as fh:
            fh.write(gen_module(c, sigs))

    def path_of(n, s):
        return os.path.join(a.prims if s[n]["kind"] == "prim" else a.out, n + ".v")

    for n in chips:
        with open(os.path.join(a.out, "deps", n + ".txt"), "w") as fh:
            fh.write("\n".join(path_of(d, sigs) for d in deps_of(n, chips, sigs, False)) + "\n")
    if "Computer" in chips:
        with open(os.path.join(a.out, "deps", "Computer.fpga.txt"), "w") as fh:
            fh.write("\n".join(path_of(d, sigs_fpga)
                               for d in deps_of("Computer", chips, sigs_fpga, True)) + "\n")

    with open(os.path.join(a.out, "signatures.json"), "w") as fh:
        json.dump(sigs, fh, indent=1)
    print("hdl2v: %d chips traduzidos para %s/" % (len(chips), a.out))


if __name__ == "__main__":
    try:
        main()
    except HdlError as e:
        sys.exit("hdl2v: ERRO: %s" % e)
