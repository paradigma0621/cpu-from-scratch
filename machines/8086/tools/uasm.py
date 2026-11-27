#!/usr/bin/env python3
"""uasm.py -- montador do microcódigo do 8086 deste projeto.

Lê microcodigo/8086.uasm e gera:
  hdl/UcodeROM.hdl         ROM de microcódigo (endereço µ -> palavra de 48 bits)
  hdl/DispatchROM.hdl      opcode + campo reg do ModR/M -> endereço µ da rotina
  hdl/TranslationROM.hdl   mod + r/m do ModR/M -> endereço µ da rotina de EA
  hdl/GroupDecodeROM.hdl   opcode -> classe (tem ModR/M? prefixo? ...)
  microcodigo/8086.lst     listagem: endereço, palavra em hexa e fonte
  microcodigo/ucode.json   tabela usada pelos simuladores/depuradores

As ROMs são geradas como redes de multiplexadores (um BDD com nós
compartilhados): cada Mux escolhe entre dois "pedaços" da tabela conforme um
bit do endereço. É o mesmo que um decodificador de endereço + plano de OR,
só que bem menor.

Formato da palavra (3 × 16 bits) -- ver docs/microcodigo.md:
  u0: [4:0] SRC  [9:5] DST  [11:10] WID  [12] F  [15:13] SEQ
  u1: [4:0] ALU  [9:5] COND [12:10] BUS  [15:13] SEG
  u2: [9:0] ALVO/CONST  [11:10] IND  [15:12] MISC
"""
import json
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

# ----------------------------------------------------------------------------
# Codificação dos campos (a mesma usada pelos decodificadores em hdl/)
# ----------------------------------------------------------------------------
REGS = ["AX", "CX", "DX", "BX", "SP", "BP", "SI", "DI"]
SEGS = ["ES", "CS", "SS", "DS"]

SRC = {"ZERO": 0, "M": 1, "N": 2, "R": 3}
SRC.update({r: 4 + i for i, r in enumerate(REGS)})
SRC.update({"SM": 12, "SN": 13})
SRC.update({s: 14 + i for i, s in enumerate(SEGS)})
SRC.update({"IP": 18, "IND": 19, "OPR": 20, "Q": 21, "SQ": 22, "TMPA": 23,
            "TMPB": 24, "TMPC": 25, "FLAGS": 26, "SIGMA": 27, "ONES": 28, "CONST": 29})

DST = {"NONE": 0, "M": 1, "N": 2, "R": 3}
DST.update({r: 4 + i for i, r in enumerate(REGS)})
DST.update({"SM": 12, "SN": 13})
DST.update({s: 14 + i for i, s in enumerate(SEGS)})
DST.update({"IP": 18, "IND": 19, "OPR": 20, "TMPA": 21, "TMPB": 22, "TMPC": 23,
            "TMPAL": 24, "TMPAH": 25, "TMPBL": 26, "TMPBH": 27, "FLAGS": 28,
            "FLAGSL": 29, "CNT": 30})

# Apelidos de 8 bits: AL = AX em modo byte, AH = (código de SP) em modo byte...
BYTE_ALIAS = {"AL": "AX", "CL": "CX", "DL": "DX", "BL": "BX",
              "AH": "SP", "CH": "BP", "DH": "SI", "BH": "DI"}

WID = {"inst": 0, "word": 1, "byte": 2}

ALU = {"ADD": 0, "OR": 1, "ADC": 2, "SBB": 3, "AND": 4, "SUB": 5, "XOR": 6, "CMP": 7,
       "XI": 8, "INC": 9, "DEC": 10, "NEG": 11, "NOT": 12, "PASS": 13, "XS": 14,
       "DAA": 15, "DAS": 16, "AAA": 17, "AAS": 18, "SEXT": 19, "MULS": 20, "DIVS": 21,
       "NEF": 22, "ROL": 24, "ROR": 25, "RCL": 26, "RCR": 27, "SHL": 28, "SHR": 29,
       "SETMO": 30, "SAR": 31}
# XI (8) e XS (14) são resolvidos na EU: XI -> 00xxx (X), XS -> 11xxx (24+X).

SEQ = {"next": 0, "jmp": 1, "jmpn": 2, "call": 3, "ret": 4, "rni": 5, "rnin": 6}

COND = {"TRUE": 0, "MOD3": 1, "MOD1": 2, "MOD2": 3, "JCC": 4, "CF": 5, "ZF": 6,
        "OF": 7, "AF": 8, "CXZ": 9, "CNTZ": 10, "W": 11, "REP": 12, "REPSTOP": 13,
        "OPB0": 14, "OPB1": 15, "XCMP": 16, "INTPEND": 17, "ANEG": 18, "BNEG": 19,
        "CNEG": 20, "SGN1": 21, "SGN2": 22}

BUS = {"none": 0, "rd": 1, "wr": 2, "in": 3, "out": 4, "inta": 5, "rdrm": 6, "wrrm": 7}
SEG = {"DD": 0, "ES": 1, "CS": 2, "SS": 3, "DS": 4, "ZERO": 5}
INDU = {"none": 0, "ind+": 1, "ind-": 2, "indd": 3}
MISC = {"none": 0, "clc": 1, "stc": 2, "cmc": 3, "cld": 4, "std": 5, "cli": 6, "sti": 7,
        "clit": 8, "hlt": 9, "cntw": 10, "cntdec": 11, "tgl12": 12, "clrsgn": 13,
        "tgl1": 14, "tgl2": 15}

FIXED_IRQ = {"irq_intr": 1, "irq_nmi": 2, "irq_trap": 3}
UADDR_BITS = 10


class AsmError(Exception):
    pass


# ----------------------------------------------------------------------------
# Leitura do fonte
# ----------------------------------------------------------------------------
def parse_ops(spec, where):
    """'00-03 08 F6/4' -> lista de (opcode, reg|None)."""
    out = []
    for tok in spec.split():
        reg = None
        if "/" in tok:
            tok, r = tok.split("/")
            reg = None if r == "*" else int(r)
        if "-" in tok:
            a, b = tok.split("-")
            rng = range(int(a, 16), int(b, 16) + 1)
        else:
            rng = [int(tok, 16)]
        for op in rng:
            out.append((op, reg))
    if not out:
        raise AsmError("%s: lista de opcodes vazia" % where)
    return out


class Micro:
    def __init__(self, where, src_line):
        self.where = where
        self.src_line = src_line
        self.f = dict(SRC=0, DST=0, WID=0, F=0, SEQ=0, ALU=0, COND=0, BUS=0, SEG=0,
                      ARG=0, IND=0, MISC=0)
        self.target = None      # rótulo de desvio
        self.const = None
        self.set = set()        # campos definidos explicitamente

    def put(self, field, val):
        if field in self.set and self.f[field] != val:
            raise AsmError("%s: campo %s definido duas vezes" % (self.where, field))
        self.set.add(field)
        self.f[field] = val


def parse_item(m, item):
    w = m.where
    t = item.strip()
    if not t:
        return
    if "->" in t:
        s, d = [x.strip() for x in t.split("->")]
        if s.startswith("#"):
            m.put("SRC", SRC["CONST"])
            m.const = int(s[1:], 0)
        else:
            su = s.upper()
            if su in BYTE_ALIAS:
                m.put("WID", WID["byte"])
                su = BYTE_ALIAS[su]
            if su not in SRC or su == "CONST":
                raise AsmError("%s: fonte desconhecida '%s'" % (w, s))
            m.put("SRC", SRC[su])
        du = d.upper()
        if du in BYTE_ALIAS:
            m.put("WID", WID["byte"])
            du = BYTE_ALIAS[du]
        if du not in DST:
            raise AsmError("%s: destino desconhecido '%s'" % (w, d))
        m.put("DST", DST[du])
        return
    words = t.split()
    k = words[0].lower()
    if k == "alu":
        op = words[1].upper()
        if op not in ALU:
            raise AsmError("%s: operação de ALU desconhecida '%s'" % (w, op))
        m.put("ALU", ALU[op])
        m.set.add("ALUSET")
    elif k == "f" and len(words) == 1:
        m.put("F", 1)
    elif k in ("byte", "word"):
        m.put("WID", WID[k])
    elif k in ("rd", "wr"):
        seg = words[1].upper() if len(words) > 1 else "DD"
        if seg not in SEG:
            raise AsmError("%s: segmento desconhecido '%s'" % (w, seg))
        m.put("BUS", BUS[k])
        m.put("SEG", SEG[seg])
    elif k in ("in", "out", "inta", "rdrm", "wrrm"):
        m.put("BUS", BUS[k])
    elif k in INDU and k != "none":
        m.put("IND", INDU[k])
    elif k in MISC and k != "none":
        m.put("MISC", MISC[k])
    elif k in ("jmp", "rni", "call", "ret"):
        if k == "ret":
            m.put("SEQ", SEQ["ret"])
            return
        if k == "call":
            m.put("SEQ", SEQ["call"])
            m.target = words[1]
            return
        rest = words[1:]
        if k == "jmp":
            if not rest:
                raise AsmError("%s: jmp sem rótulo" % w)
            m.target = rest[0]
            rest = rest[1:]
        cond, neg = "TRUE", False
        if rest:
            if rest[0] not in ("if", "ifn") or len(rest) != 2:
                raise AsmError("%s: condição inválida '%s'" % (w, " ".join(rest)))
            neg = rest[0] == "ifn"
            cond = rest[1].upper()
            if cond not in COND:
                raise AsmError("%s: condição desconhecida '%s'" % (w, rest[1]))
        if k == "jmp":
            m.put("SEQ", SEQ["jmpn" if neg else "jmp"])
        else:
            m.put("SEQ", SEQ["rnin" if neg else "rni"])
        m.put("COND", COND[cond])
    else:
        raise AsmError("%s: item desconhecido '%s'" % (w, t))


def assemble(path):
    lines = open(path, encoding="utf-8").read().split("\n")
    micros = {}            # endereço -> Micro
    labels = {}
    dispatch = {}          # (op, reg) -> rótulo
    ea = {}                # rm (0..7) ou 'direto' -> rótulo
    classes = {k: set() for k in ("modrm", "prefixo_seg", "prefixo_rep",
                                  "prefixo_lock", "xreg", "wbit3")}
    pc = 0
    for n, raw in enumerate(lines, 1):
        where = "%s:%d" % (os.path.basename(path), n)
        line = raw.split(";", 1)[0].strip()
        if not line:
            continue
        if line.startswith("."):
            d = line.split(None, 1)
            name, arg = d[0], d[1] if len(d) > 1 else ""
            if name == ".org":
                pc = int(arg, 0)
            elif name == ".dispatch":
                parts = arg.split()
                label = parts[-1]
                for op, reg in parse_ops(" ".join(parts[:-1]), where):
                    regs = range(8) if reg is None else [reg]
                    for r in regs:
                        if (op, r) in dispatch and dispatch[(op, r)] != label:
                            raise AsmError("%s: opcode %02X/%d já despachado para %s"
                                           % (where, op, r, dispatch[(op, r)]))
                        dispatch[(op, r)] = label
            elif name == ".ea":
                key, label = arg.split()
                ea["direto" if key == "direto" else int(key)] = label
            elif name[1:] in classes:
                for op, _ in parse_ops(arg, where):
                    classes[name[1:]].add(op)
            else:
                raise AsmError("%s: diretiva desconhecida %s" % (where, name))
            continue
        mm = re.match(r"^([A-Za-z_]\w*)\s*:\s*(.*)$", line)
        if mm:
            label, line = mm.group(1), mm.group(2)
            if label in labels:
                raise AsmError("%s: rótulo repetido %s" % (where, label))
            labels[label] = pc
            if label in FIXED_IRQ and FIXED_IRQ[label] != pc:
                raise AsmError("%s: %s deve ficar no endereço %d" % (where, label, FIXED_IRQ[label]))
            if not line.strip():
                continue
        if pc in micros:
            raise AsmError("%s: endereço µ %d ocupado duas vezes" % (where, pc))
        m = Micro(where, raw.split(";", 1)[0].strip())
        for item in split_items(line):
            parse_item(m, item)
        micros[pc] = m
        pc += 1

    # Resolve rótulos e valida regras de hardware
    for a, m in micros.items():
        f = m.f
        if m.target is not None:
            if m.target not in labels:
                raise AsmError("%s: rótulo indefinido '%s'" % (m.where, m.target))
            if m.const is not None:
                raise AsmError("%s: constante e desvio usam o mesmo campo" % m.where)
            f["ARG"] = labels[m.target]
        elif m.const is not None:
            if not 0 <= m.const < (1 << UADDR_BITS):
                raise AsmError("%s: constante fora de 0..1023" % m.where)
            f["ARG"] = m.const
        validate(m)
    for k, v in FIXED_IRQ.items():
        if k not in labels:
            raise AsmError("falta a rotina fixa %s" % k)
    for (op, r), lab in dispatch.items():
        if lab not in labels:
            raise AsmError("dispatch %02X/%d: rótulo indefinido %s" % (op, r, lab))
    for k in list(range(8)) + ["direto"]:
        if k not in ea:
            raise AsmError("falta a entrada .ea %s" % k)
        if ea[k] not in labels:
            raise AsmError(".ea %s: rótulo indefinido %s" % (k, ea[k]))
    return micros, labels, dispatch, ea, classes


def split_items(line):
    return [x for x in (s.strip() for s in line.split(",")) if x]


def validate(m):
    f, w = m.f, m.where
    src = {v: k for k, v in SRC.items()}[f["SRC"]]
    dst = {v: k for k, v in DST.items()}[f["DST"]]
    if f["BUS"] and src in ("Q", "SQ"):
        raise AsmError("%s: leitura da fila e ciclo de barramento na mesma microinstrução" % w)
    if f["BUS"] and dst == "IND":
        raise AsmError("%s: o ciclo de barramento usa o IND; não o altere junto" % w)
    if f["IND"] and dst == "IND":
        raise AsmError("%s: IND alterado duas vezes" % w)
    if f["F"] and dst in ("FLAGS", "FLAGSL"):
        raise AsmError("%s: flags alteradas duas vezes" % w)
    if f["F"] and 1 <= f["MISC"] <= 8:
        raise AsmError("%s: flags alteradas duas vezes (F e %s)" % (w, f["MISC"]))
    if f["F"] and "ALUSET" not in m.set:
        raise AsmError("%s: F sem operação de ALU" % w)
    if f["SEQ"] in (SEQ["jmp"], SEQ["jmpn"], SEQ["call"]) and m.target is None:
        raise AsmError("%s: desvio sem alvo" % w)


def encode(m):
    f = m.f
    u0 = f["SRC"] | f["DST"] << 5 | f["WID"] << 10 | f["F"] << 12 | f["SEQ"] << 13
    u1 = f["ALU"] | f["COND"] << 5 | f["BUS"] << 10 | f["SEG"] << 13
    u2 = f["ARG"] | f["IND"] << 10 | f["MISC"] << 12
    return u0, u1, u2


# ----------------------------------------------------------------------------
# Geração de ROM como rede de multiplexadores (BDD compartilhado)
# ----------------------------------------------------------------------------
class RomBuilder:
    def __init__(self, var_names):
        self.vars = var_names        # do mais significativo ao menos: ["addr[9]", ...]
        self.nodes = []              # (var_idx, lo, hi)
        self.unique = {}
        self.memo = {}

    def mk(self, level, lo, hi):
        if lo == hi:
            return lo
        key = (level, lo, hi)
        if key not in self.unique:
            self.unique[key] = "n%d" % len(self.nodes)
            self.nodes.append(key)
        return self.unique[key]

    def build(self, vec, level=0):
        """vec: tupla de 0/1 de tamanho 2^(nvars-level)."""
        if all(v == 0 for v in vec):
            return "false"
        if all(v == 1 for v in vec):
            return "true"
        key = (level, vec)
        if key in self.memo:
            return self.memo[key]
        h = len(vec) // 2
        lo = self.build(vec[:h], level + 1)
        hi = self.build(vec[h:], level + 1)
        r = self.mk(level, lo, hi)
        self.memo[key] = r
        return r


def rom_hdl(name, doc, in_pins, out_pins, table):
    """in_pins: [(nome, largura)] (o primeiro é o mais significativo).
    out_pins: [(nome, largura)]. table: dict índice -> lista de valores (um por pino)."""
    var_names = []
    for pn, w in in_pins:
        for b in reversed(range(w)):
            var_names.append("%s[%d]" % (pn, b) if w > 1 else pn)
    nv = len(var_names)
    rb = RomBuilder(var_names)
    roots = []
    for oi, (pn, w) in enumerate(out_pins):
        for b in range(w):
            vec = tuple((table.get(i, [0] * len(out_pins))[oi] >> b) & 1 for i in range(1 << nv))
            roots.append(("%s[%d]" % (pn, b) if w > 1 else pn, rb.build(vec)))
    outs_of = {}
    consts = []
    for pin, node in roots:
        if node in ("true", "false"):
            consts.append((pin, node))
        else:
            outs_of.setdefault(node, []).append(pin)
    L = ["// Gerado por tools/uasm.py -- NÃO EDITE (altere microcodigo/8086.uasm).", "/**"]
    L += [" * " + l for l in doc.split("\n")]
    L += [" *", " * Implementação: rede de %d multiplexadores (um diagrama de decisão" % len(rb.nodes),
          " * binária com nós compartilhados). Cada Mux escolhe entre duas metades da",
          " * tabela conforme um bit da entrada; as folhas são as constantes false/true.",
          " */", "CHIP %s {" % name]
    L.append("    IN  " + ", ".join("%s[%d]" % (p, w) if w > 1 else p for p, w in in_pins) + ";")
    L.append("    OUT " + ", ".join("%s[%d]" % (p, w) if w > 1 else p for p, w in out_pins) + ";")
    L.append("")
    L.append("    PARTS:")
    for i, (level, lo, hi) in enumerate(rb.nodes):
        nid = "n%d" % i
        outs = ", ".join("out=%s" % o for o in [nid] + outs_of.get(nid, []))
        L.append("    Mux(a=%s, b=%s, sel=%s, %s);" % (lo, hi, var_names[level], outs))
    for pin, c in consts:
        L.append("    And(a=%s, b=%s, out=%s);" % (c, c, pin))
    L.append("}")
    return "\n".join(L) + "\n", len(rb.nodes)


# ----------------------------------------------------------------------------
def main():
    src = os.path.join(ROOT, "microcodigo", "8086.uasm")
    micros, labels, dispatch, ea, classes = assemble(src)
    words = {a: encode(m) for a, m in micros.items()}
    size = max(words) + 1
    if size > (1 << UADDR_BITS):
        raise AsmError("microcódigo excede %d palavras" % (1 << UADDR_BITS))

    hdl_dir = os.path.join(ROOT, "hdl")
    stats = []

    text, n = rom_hdl(
        "UcodeROM",
        "ROM de microcódigo: %d microinstruções de 48 bits (u0, u1, u2).\n"
        "Formato dos campos: ver docs/microcodigo.md." % len(micros),
        [("addr", UADDR_BITS)], [("u0", 16), ("u1", 16), ("u2", 16)],
        {a: list(w) for a, w in words.items()})
    open(os.path.join(hdl_dir, "UcodeROM.hdl"), "w").write(text)
    stats.append(("UcodeROM", n))

    dtab = {}
    for (op, r), lab in dispatch.items():
        dtab[(op << 3) | r] = [labels[lab]]
    text, n = rom_hdl(
        "DispatchROM",
        "Dispatch ROM: (opcode, campo reg do ModR/M) -> endereço µ da rotina\n"
        "que executa a instrução. O campo reg só importa nos opcodes de grupo\n"
        "(F6, F7, FE, FF); nos demais a tabela repete o mesmo valor.",
        [("opcode", 8), ("reg", 3)], [("addr", UADDR_BITS)], dtab)
    open(os.path.join(hdl_dir, "DispatchROM.hdl"), "w").write(text)
    stats.append(("DispatchROM", n))

    ttab = {}
    for mod in range(4):
        for rm in range(8):
            key = "direto" if (mod == 0 and rm == 6) else rm
            ttab[(mod << 3) | rm] = [labels[ea[key]]]
    text, n = rom_hdl(
        "TranslationROM",
        "Translation ROM: (mod, r/m) do ModR/M -> endereço µ da rotina que calcula\n"
        "o endereço efetivo (EA). mod=00 r/m=110 é o endereçamento direto [disp16].",
        [("mod", 2), ("rm", 3)], [("addr", UADDR_BITS)], ttab)
    open(os.path.join(hdl_dir, "TranslationROM.hdl"), "w").write(text)
    stats.append(("TranslationROM", n))

    order = ["modrm", "prefixo_seg", "prefixo_rep", "prefixo_lock", "xreg", "wbit3"]
    gtab = {op: [1 if op in classes[c] else 0 for c in order] for op in range(256)}
    text, n = rom_hdl(
        "GroupDecodeROM",
        "Group Decode ROM: classifica o opcode.\n"
        "  modrm     a instrução tem byte ModR/M\n"
        "  pfxSeg    prefixo de segmento (26 2E 36 3E)\n"
        "  pfxRep    prefixo REP/REPNE (F2 F3)\n"
        "  pfxLock   prefixo LOCK (F0 F1)\n"
        "  xReg      a operação da ALU (X) vem do campo reg do ModR/M\n"
        "            (senão vem dos bits 5..3 do opcode)\n"
        "  wBit3     o bit de largura W é o bit 3 do opcode (MOV reg,imm)\n"
        "            (senão é o bit 0)",
        [("opcode", 8)],
        [("modrm", 1), ("pfxSeg", 1), ("pfxRep", 1), ("pfxLock", 1), ("xReg", 1), ("wBit3", 1)],
        gtab)
    open(os.path.join(hdl_dir, "GroupDecodeROM.hdl"), "w").write(text)
    stats.append(("GroupDecodeROM", n))

    # Listagem
    inv = {}
    for k, v in labels.items():
        inv.setdefault(v, []).append(k)
    L = ["; Listagem gerada por tools/uasm.py a partir de microcodigo/8086.uasm",
         "; end  u0   u1   u2    fonte"]
    for a in range(size):
        for lab in inv.get(a, []):
            L.append("%s:" % lab)
        if a in micros:
            u0, u1, u2 = words[a]
            L.append("%03X  %04X %04X %04X  %s" % (a, u0, u1, u2, micros[a].src_line))
    open(os.path.join(ROOT, "microcodigo", "8086.lst"), "w").write("\n".join(L) + "\n")

    json.dump({"words": {str(a): list(w) for a, w in words.items()},
               "labels": labels,
               "dispatch": {"%02X/%d" % k: v for k, v in sorted(dispatch.items())},
               "fields": {"SRC": SRC, "DST": DST, "ALU": ALU, "SEQ": SEQ, "COND": COND,
                          "BUS": BUS, "SEG": SEG, "IND": INDU, "MISC": MISC, "WID": WID}},
              open(os.path.join(ROOT, "microcodigo", "ucode.json"), "w"), indent=1)

    print("uasm: %d microinstruções (endereços 0..%d)" % (len(micros), size - 1))
    for name, n in stats:
        print("  %-15s %5d multiplexadores" % (name, n))


if __name__ == "__main__":
    try:
        main()
    except AsmError as e:
        sys.exit("uasm: ERRO: %s" % e)
