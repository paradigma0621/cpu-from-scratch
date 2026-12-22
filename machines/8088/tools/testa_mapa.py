#!/usr/bin/env python3
"""Testa o .MAP que o ASM gera para o debugger (sw/dbg/mapa.c) contra o NASM.

Uso: testa_mapa.py [--dos] [--n N] [--semente S]

Para cada fonte de sw/dos/asm/testes/, o sw/dos/hello.asm e um programa
sorteado (o mesmo gerador do tools/testa_asm.py):
  - os símbolos (S = rótulo, E = constante) têm que ser os do mapa do NASM
    ([map symbols], posto numa cópia do fonte): os rótulos da seção .text e as
    constantes de "No Section";
  - os endereços das linhas (L) têm que ser os da listagem do NASM (-l): cada
    linha que gera bytes, no endereço em que começa.
--dos  também monta hello.asm e saltos.asm com "asm ... /m" dentro do DOS, no
       QEMU, e confere que o .MAP é igual ao do Linux.
"""
import argparse
import os
import random
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import testa_asm as ta   # noqa: E402  (reaproveita a compilação, o sorteio e o QEMU)

B = os.path.join(ta.ROOT, "build", "dbg")
ORG = 0x100


def le_mapa(arq):
    """.MAP do ASM -> (rótulos, constantes, linhas)"""
    rot, const, linhas = {}, {}, []
    for l in open(arq, encoding="latin-1"):
        l = l.strip()
        if not l or l.startswith(";"):
            continue
        tipo, valor, resto = l.split(" ", 2)
        if tipo == "S":
            rot[resto] = int(valor, 16)
        elif tipo == "E":
            const[resto] = int(valor, 16)
        elif tipo == "L":
            linhas.append((int(resto), int(valor, 16)))
        else:
            raise ValueError("linha estranha no .MAP: %r" % l)
    return rot, const, linhas


def nasm_mapa(src):
    """mapa e listagem do NASM -> (rótulos, constantes, linhas)"""
    nome = os.path.splitext(os.path.basename(src))[0]
    copia = os.path.join(B, nome + ".nasm.asm")
    mapa = os.path.join(B, nome + ".nasm.map")
    lst = os.path.join(B, nome + ".nasm.lst")
    open(copia, "w", encoding="latin-1").write(
        "[map symbols %s]\n" % mapa + open(src, encoding="latin-1").read())
    r = ta.roda(["nasm", "-f", "bin", "-w-zeroing", "-o", os.path.join(B, nome + ".nasm.com"),
                 "-l", lst, copia])
    if r.returncode:
        sys.exit("o NASM recusou %s:\n%s" % (src, r.stderr))
    rot, const, secao = {}, {}, None
    for l in open(mapa, encoding="latin-1"):
        if l.startswith("---- No Section"):
            secao = "const"
        elif l.startswith("---- Section"):
            secao = "rot"
        else:
            m = re.match(r"\s*([0-9A-F]+)\s+(?:([0-9A-F]+)\s+)?(\S+)\s*$", l)
            if m and secao and m.group(3) != "Name":
                (const if secao == "const" else rot)[m.group(3).lower()] = int(m.group(1), 16) & 0xFFFF
    linhas, vistas = [], set()
    for l in open(lst, encoding="latin-1"):
        m = re.match(r"\s*(\d+)\s+([0-9A-F]{8})\s+\S", l)
        if m:
            n = int(m.group(1)) - 1                  # a linha do [map] não conta
            if n not in vistas:
                vistas.add(n)
                linhas.append((n, int(m.group(2), 16) + ORG))
    return rot, const, linhas


def compara(nome, meu, ref):
    erros = []
    for tipo, a, b in (("rótulos", meu[0], ref[0]), ("constantes", meu[1], ref[1])):
        for k in sorted(set(a) | set(b)):
            if a.get(k) != b.get(k):
                erros.append("%s %s: ASM=%s NASM=%s" % (tipo, k, fmt(a.get(k)), fmt(b.get(k))))
    la, lb = dict(meu[2]), dict(ref[2])
    for n in sorted(set(la) | set(lb)):
        if la.get(n) != lb.get(n):
            erros.append("linha %d: ASM=%s NASM=%s" % (n, fmt(la.get(n)), fmt(lb.get(n))))
    if erros:
        print("FALHOU  %s\n    %s" % (nome, "\n    ".join(erros[:10])))
        return 1
    print("ok      %s (%d rótulos, %d constantes, %d linhas)"
          % (nome, len(meu[0]), len(meu[1]), len(meu[2])))
    return 0


def fmt(v):
    return "-" if v is None else "%04Xh" % v


def testes_host(n, semente):
    ta.compila_host()
    os.makedirs(B, exist_ok=True)
    sorteado = os.path.join(B, "sorteio.asm")
    open(sorteado, "w").write(ta.sorteia(random.Random(semente), n))
    falhas = 0
    for src in ta.TESTES + [ta.HELLO_ASM, sorteado]:
        nome = os.path.splitext(os.path.basename(src))[0]
        mapa = os.path.join(B, nome + ".map")
        r = ta.roda([ta.HOST, src, os.path.join(B, nome + ".com"), mapa])
        rot = os.path.relpath(src, ta.ROOT)
        if r.returncode:
            print("FALHOU  %s: o ASM recusou\n    %s" % (rot, r.stderr.strip()))
            falhas += 1
            continue
        falhas += compara(rot, le_mapa(mapa), nasm_mapa(src))
    return falhas


def testes_dos():
    fontes = [ta.HELLO_ASM, os.path.join(ta.ASM, "testes", "saltos.asm")]
    img = ta.prepara_imagem(fontes)
    print("DOS no QEMU: asm ... /m")
    ta.dos_qemu(img, ["asm %s /m" % ta.nome83(f)[0] for f in fontes])
    falhas = 0
    for src in fontes:
        base = ta.nome83(src)[1][:-4]
        dos = os.path.join(B, "dos." + base + ".MAP")
        if os.path.exists(dos):
            os.remove(dos)
        ta.roda(["mcopy", "-n", "-i", img, "::%s.MAP" % base, dos])
        linux = os.path.join(B, os.path.splitext(os.path.basename(src))[0] + ".map")
        rot = "DOS: %s.MAP" % base
        if not os.path.exists(dos):
            print("FALHOU  %s: o DOS não gerou o mapa" % rot)
            falhas += 1
            continue
        # a 1a linha tem o nome do fonte, que é diferente nos dois
        a = open(dos, "rb").read().split(b"\r\n", 1)[1]
        b = open(linux, "rb").read().split(b"\r\n", 1)[1]
        if a != b:
            print("FALHOU  %s: diferente do gerado no Linux" % rot)
            falhas += 1
        else:
            print("ok      %s (igual ao do Linux, %d bytes)" % (rot, os.path.getsize(dos)))
    return falhas


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dos", action="store_true")
    ap.add_argument("--n", type=int, default=3000)
    ap.add_argument("--semente", type=int, default=8086)
    a = ap.parse_args()
    falhas = testes_host(a.n, a.semente)
    if a.dos:
        falhas += testes_dos()
    print("\n%s" % ("tudo certo" if not falhas else "%d falha(s)" % falhas))
    sys.exit(1 if falhas else 0)


if __name__ == "__main__":
    main()
