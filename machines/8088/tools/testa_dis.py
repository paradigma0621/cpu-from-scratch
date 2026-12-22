#!/usr/bin/env python3
"""Testa o desmontador do debugger (sw/dbg/dis.c) contra o ndisasm.

Uso: testa_dis.py [--dos] [--bytes N] [--n N] [--semente S]

1. Bytes sorteados: cada instrução que o dis.c separa é comparada com a do
   ndisasm no mesmo endereço (tamanho e texto). As fronteiras do dis.c vão
   para o ndisasm como pontos de sincronia (-s), para os dois não se
   desencontrarem. Ficam de fora as instruções em que o 8086 é diferente do
   386 (e o ndisasm não serve de referência): 0Fh, 60h-6Fh, 82h, C0h/C1h,
   C8h/C9h, D8h-DFh, F1h, os campos reg sem uso de FEh/FFh/8Fh/C6h/C7h,
   F6h/F7h /1, D0h-D3h /6, 8Ch/8Eh com reg > 3, e o WAIT (que o ndisasm junta
   com a instrução seguinte).
2. Ida e volta: um programa sorteado (o gerador do testa_asm.py) é montado
   pelo NASM; o texto do dis.c é montado de novo pelo NASM e pelo ASM, e os
   bytes têm que ser os mesmos. O programa também é comparado com o ndisasm.
--dos  o DIS.COM (gcc-ia16) desmonta o HELLO.COM e o programa sorteado dentro
       do DOS, no QEMU, e a saída tem que ser a mesma do Linux.
"""
import argparse
import os
import random
import re
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import testa_asm as ta   # noqa: E402

DBG = os.path.join(ta.ROOT, "sw", "dbg")
B = os.path.join(ta.ROOT, "build", "dbg")
DISHOST = os.path.join(B, "dishost")
ORG = 0x100

PREFIXOS = {0x26, 0x2E, 0x36, 0x3E, 0xF0, 0xF2, 0xF3}
SO_8086 = {0x0F, 0x82, 0xC0, 0xC1, 0xC8, 0xC9, 0xF1, 0x9B} | set(range(0x60, 0x70)) | \
    set(range(0xD8, 0xE0))
STRINGS = {0xA4, 0xA5, 0xA6, 0xA7, 0xAA, 0xAB, 0xAC, 0xAD, 0xAE, 0xAF}


def comparavel(b):
    """a instrução b (bytes) tem o mesmo significado no 8086 e no 386?"""
    i = 0
    pref = []
    while i < len(b) and b[i] in PREFIXOS:
        pref.append(b[i])
        i += 1
    if len(pref) > 1 or i >= len(b):
        return False
    o = b[i]
    if o in SO_8086:
        return False
    if pref and pref[0] in (0xF2, 0xF3) and o not in STRINGS:
        return False
    if i + 1 < len(b):
        mod, reg = b[i + 1] >> 6, (b[i + 1] >> 3) & 7
        if o == 0xFE and reg >= 2: return False
        if o == 0xFF and (reg == 7 or (reg in (3, 5) and mod == 3)): return False
        if o == 0x8F and reg != 0: return False
        if o in (0xC6, 0xC7) and reg != 0: return False
        if o in (0xF6, 0xF7) and reg == 1: return False
        if o in (0xD0, 0xD1, 0xD2, 0xD3) and reg == 6: return False
        if o in (0x8C, 0x8E) and reg >= 4: return False
        if o in (0x8D, 0xC4, 0xC5) and mod == 3: return False
    return True


def compila_host():
    os.makedirs(B, exist_ok=True)
    r = ta.roda(["gcc", "-std=c99", "-O1", "-Wall", "-Wextra", "-o", DISHOST,
                 os.path.join(DBG, "dis.c"), os.path.join(DBG, "dishost.c")])
    if r.returncode:
        sys.exit(r.stderr)


def meu(arq):
    """dishost -> [(endereço, bytes, texto)]"""
    r = ta.roda([DISHOST, arq])
    if r.returncode:
        sys.exit(r.stderr)
    saida = []
    for l in r.stdout.splitlines():
        e, hx, txt = l.split(None, 2)
        saida.append((int(e, 16), bytes.fromhex(hx), txt))
    return saida


def ndisasm(arq, fronteiras):
    """ndisasm com sincronia nas fronteiras dadas -> {endereço: (bytes, texto)}"""
    cmd = ["ndisasm", "-b", "16", "-o", hex(ORG)]
    for e in fronteiras:
        cmd += ["-s", hex(e)]
    r = ta.roda(cmd + [arq])
    if r.returncode:
        sys.exit(r.stderr)
    d, ult = {}, None
    for l in r.stdout.splitlines():
        m = re.match(r"\s+-([0-9A-F]+)\s*$", l)            # continuação dos bytes
        if m and ult is not None:
            hx, txt = d[ult]
            d[ult] = (hx + bytes.fromhex(m.group(1)), txt)
            continue
        m = re.match(r"([0-9A-F]{8})\s+([0-9A-F]+)\s+(.*)$", l)
        if m:
            ult = int(m.group(1), 16)
            d[ult] = (bytes.fromhex(m.group(2)), m.group(3).strip())
    return d


def contra_ndisasm(nome, arq):
    mine = meu(arq)
    ref = ndisasm(arq, [e for e, _, _ in mine])
    fim = ORG + os.path.getsize(arq)
    ok = pulei = 0
    erros = []
    for e, hx, txt in mine:
        if e + len(hx) > fim:           # a última, cortada pelo fim do arquivo
            continue
        if not comparavel(hx):
            pulei += 1
            continue
        if e not in ref:
            erros.append("%04X %s  %s: o ndisasm não tem instrução aqui" % (e, hx.hex(), txt))
        elif ref[e] != (hx, txt):
            erros.append("%04X  dis: %-12s %-28s ndisasm: %-12s %s"
                         % (e, hx.hex(), txt, ref[e][0].hex(), ref[e][1]))
        else:
            ok += 1
    if erros:
        print("FALHOU  %s (%d iguais, %d diferentes)\n    %s"
              % (nome, ok, len(erros), "\n    ".join(erros[:12])))
        return 1
    print("ok      %s: %d instruções iguais ao ndisasm (%d só do 8086, fora da comparação)"
          % (nome, ok, pulei))
    return 0


def ida_e_volta(nome, com):
    mine = meu(com)
    fonte = os.path.join(B, nome + ".rt.asm")
    open(fonte, "w").write("cpu 8086\norg 100h\n" + "".join("        %s\n" % t for _, _, t in mine))
    orig = open(com, "rb").read()
    falhas = 0
    # O NASM trata um destino numérico ("jnc 0x117") como endereço fora da seção
    # e, com cpu 8086, troca o Jcc por Jcc invertido + JMP. Para ele, o destino
    # vai relativo ao início da seção ($$ = 100h); o ASM aceita os dois.
    salto = re.compile(r"^(j\w+|loop\w*|call)( short)? 0x([0-9a-f]+)$")
    nasm_fonte = os.path.join(B, nome + ".rt.nasm.asm")
    with open(nasm_fonte, "w") as f:
        f.write("cpu 8086\norg 100h\n")
        for _, _, t in mine:
            m = salto.match(t)
            if m:
                t = "%s%s $$+0x%x" % (m.group(1), m.group(2) or "", int(m.group(3), 16) - ORG)
            f.write("        %s\n" % t)
    for quem in ("NASM", "ASM"):
        out = os.path.join(B, "%s.rt.%s.com" % (nome, quem.lower()))
        if quem == "NASM":
            r = ta.roda(["nasm", "-f", "bin", "-o", out, nasm_fonte])
        else:
            r = ta.roda([ta.HOST, fonte, out])
        if r.returncode:
            print("FALHOU  ida e volta pelo %s: recusou o texto do dis.c\n    %s"
                  % (quem, r.stderr.strip()[:600]))
            falhas += 1
        elif open(out, "rb").read() != orig:
            a, b = orig, open(out, "rb").read()
            i = next((k for k in range(min(len(a), len(b))) if a[k] != b[k]), min(len(a), len(b)))
            linha = next((t for e, hx, t in mine if e <= i + ORG < e + len(hx)), "?")
            print("FALHOU  ida e volta pelo %s: difere no endereço %04Xh (%s)"
                  % (quem, i + ORG, linha))
            falhas += 1
        else:
            print("ok      ida e volta pelo %s: %d instruções, %d bytes iguais"
                  % (quem, len(mine), len(orig)))
    return falhas


def programa_sorteado(n, semente):
    src = os.path.join(B, "dis_sorteio.asm")
    open(src, "w").write(ta.sorteia(random.Random(semente), n))
    com = os.path.join(B, "dis_sorteio.com")
    r = ta.roda(["nasm", "-f", "bin", "-o", com, src])
    if r.returncode:
        sys.exit(r.stderr)
    return com


def testes_host(nbytes, n, semente):
    compila_host()
    ta.compila_host()
    falhas = 0
    rnd = random.Random(semente)
    bru = os.path.join(B, "dis_bytes.bin")
    open(bru, "wb").write(bytes(rnd.randrange(256) for _ in range(nbytes)))
    falhas += contra_ndisasm("%d bytes sorteados" % nbytes, bru)
    com = programa_sorteado(n, semente)
    falhas += contra_ndisasm("programa sorteado (%d instruções)" % n, com)
    falhas += ida_e_volta("dis_sorteio", com)
    return falhas


def testes_dos(n, semente):
    img = os.path.join(B, "dis.img")
    shutil.copyfile(ta.BASE_IMG, img)
    for f in ("BASICA.EXE", "DEMO1.BAS", "DEMO2.BAS", "DEMO3.BAS", "DEMO4.BAS", "USA.DAT",
              "TEST.EXE"):
        ta.roda(["mdel", "-i", img, "::" + f])
    dis_com = os.path.join(B, "DIS.COM")
    ta.roda([sys.executable, os.path.join(ta.ROOT, "tools", "com.py"),
             os.path.join(DBG, "dis.c"), os.path.join(DBG, "disdos.c"),
             "--saida", dis_com, "--disco", img], check=True)
    hello = os.path.join(B, "HELLO.gnu.com")
    ta.roda([sys.executable, os.path.join(ta.ROOT, "tools", "com.py"), ta.HELLO_S,
             "--saida", hello], check=True)
    progs = {"HELLO.COM": hello, "SORTEIO.COM": programa_sorteado(min(n, 400), semente + 7)}
    for nome, arq in progs.items():
        ta.roda(["mcopy", "-o", "-i", img, arq, "::" + nome], check=True)
    print("DOS no QEMU: dis ... > ....LST")
    ta.dos_qemu(img, ["dis %s > %s" % (nome, nome[:-4] + ".LST") for nome in progs])
    falhas = 0
    for nome, arq in progs.items():
        lst = os.path.join(B, "dos." + nome[:-4] + ".LST")
        if os.path.exists(lst):
            os.remove(lst)
        ta.roda(["mcopy", "-n", "-i", img, "::" + nome[:-4] + ".LST", lst])
        if not os.path.exists(lst):
            print("FALHOU  DOS: %s: o DOS não gerou a listagem" % nome)
            falhas += 1
            continue
        dos = open(lst, "rb").read().decode("latin-1").replace("\r\n", "\n")
        linux = ta.roda([DISHOST, arq]).stdout
        if dos != linux:
            a, b = dos.splitlines(), linux.splitlines()
            k = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
            print("FALHOU  DOS: %s difere na linha %d\n    DOS:   %s\n    Linux: %s"
                  % (nome, k + 1, a[k] if k < len(a) else "-", b[k] if k < len(b) else "-"))
            falhas += 1
        else:
            print("ok      DOS: dis %s (%d linhas, iguais às do Linux)"
                  % (nome, len(linux.splitlines())))
    return falhas


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dos", action="store_true")
    ap.add_argument("--bytes", type=int, default=30000)
    ap.add_argument("--n", type=int, default=3000)
    ap.add_argument("--semente", type=int, default=8086)
    a = ap.parse_args()
    falhas = testes_host(a.bytes, a.n, a.semente)
    if a.dos:
        falhas += testes_dos(a.n, a.semente)
    print("\n%s" % ("tudo certo" if not falhas else "%d falha(s)" % falhas))
    sys.exit(1 if falhas else 0)


if __name__ == "__main__":
    main()
