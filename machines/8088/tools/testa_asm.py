#!/usr/bin/env python3
"""Testa o assembler do DOS (sw/dos/asm) contra o NASM e o GNU as.

Uso: testa_asm.py [--dos] [--sim] [--n N] [--semente S]

Sem opções, no Linux (segundos): compila o núcleo (asm.c) com o gcc e confere,
byte a byte, contra o NASM:
  - os fontes de sw/dos/asm/testes/;
  - um programa com N instruções sorteadas (todas as formas aceitas);
  - e o sw/dos/hello.asm contra o HELLO.COM que o GNU as gera do hello.S.

--dos  também dentro do DOS 2.0, no QEMU: monta o ASM.COM com o gcc-ia16, põe
       numa cópia da imagem (build/asm/teste.img, feita de
       misc/DOS-2.0-Boot.img), dá boot com sw/bios.bin, roda "asm" em cada
       fonte e traz os .COM de volta para comparar. É o mesmo código em C, mas
       com int de 16 bits: pega erros que só aparecem no 8086.
--sim  o mesmo do --dos, só com o hello.asm, na simulação porta a porta
       (tools/roda.py; leva alguns minutos).
"""
import argparse
import os
import random
import re
import shutil
import subprocess
import sys
import threading
import time

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
ASM = os.path.join(ROOT, "sw", "dos", "asm")
MAPA_C = os.path.join(ROOT, "sw", "dbg", "mapa.c")   # o gerador do .MAP (o ASM usa)
B = os.path.join(ROOT, "build", "asm")
HOST = os.path.join(B, "asmhost")
BASE_IMG = os.path.join(ROOT, "misc", "DOS-2.0-Boot.img")
TESTES = sorted(os.path.join(ASM, "testes", f) for f in os.listdir(os.path.join(ASM, "testes"))
                if f.endswith(".asm"))
HELLO_ASM = os.path.join(ROOT, "sw", "dos", "hello.asm")
HELLO_S = os.path.join(ROOT, "sw", "dos", "hello.S")


def roda(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def compila_host():
    os.makedirs(B, exist_ok=True)
    r = roda(["gcc", "-std=c99", "-O1", "-Wall", "-Wextra", "-o", HOST,
              os.path.join(ASM, "asm.c"), os.path.join(ASM, "host.c"), MAPA_C])
    if r.returncode:
        sys.exit(r.stderr)


def nasm(src, out):
    lst = out + ".lst"
    r = roda(["nasm", "-f", "bin", "-w-zeroing", "-o", out, "-l", lst, src])
    if r.returncode:
        sys.exit("o NASM recusou %s:\n%s" % (src, r.stderr))
    return lst


def onde_difere(ref, meu, lst):
    a, b = open(ref, "rb").read(), open(meu, "rb").read()
    i = next((k for k in range(min(len(a), len(b))) if a[k] != b[k]), min(len(a), len(b)))
    linha = "?"
    for l in open(lst, errors="replace"):
        m = re.match(r"\s*\d+\s+([0-9A-F]{8})\s+[0-9A-F]", l)
        if m and int(m.group(1), 16) <= i:
            linha = l.rstrip()
    return ("offset %d (endereço %04Xh), tamanhos NASM=%d ASM=%d\n"
            "    NASM: %s\n    ASM:  %s\n    linha: %s"
            % (i, i + 0x100, len(a), len(b), a[i:i + 8].hex(" "), b[i:i + 8].hex(" "), linha))


# ---- programa sorteado -----------------------------------------------------------
R8 = ["al", "cl", "dl", "bl", "ah", "ch", "dh", "bh"]
R16 = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"]
SREG = ["es", "cs", "ss", "ds"]
BASES = [["bx"], ["bp"], ["si"], ["di"], ["bx", "si"], ["bx", "di"], ["bp", "si"],
         ["bp", "di"], []]


def sorteia(rnd, n):
    def disp():
        return rnd.choice([0, 1, -1, 5, 127, 128, -128, -129, 300, -300, 0x7FFF, 0x1234])

    def mem(tam=None):
        regs = rnd.choice(BASES)
        rnd.shuffle(regs)
        partes = list(regs)
        if not regs:
            partes.append("%d" % rnd.randrange(0, 0x10000))
        else:
            d = disp()
            if d or rnd.random() < 0.3:
                partes.append(str(d))
        txt = "+".join(partes).replace("+-", "-")
        if rnd.random() < 0.2:
            txt = rnd.choice(SREG) + ":" + txt
        return (tam + " " if tam else "") + "[" + txt + "]"

    def i8():
        return str(rnd.choice([0, 1, 5, 127, 128, 255, -1, -128, rnd.randrange(256)]))

    def i16():
        return str(rnd.choice([0, 1, 5, 127, 128, 255, 256, -1, -128, -129, 0x7FFF, 0xFFFF,
                               rnd.randrange(0x10000)]))

    alu = ["add", "or", "adc", "sbb", "and", "sub", "xor", "cmp"]
    grp3 = ["not", "neg", "mul", "imul", "div", "idiv"]
    desl = ["rol", "ror", "rcl", "rcr", "shl", "sal", "shr", "sar"]
    jcc = ["jo", "jno", "jb", "jae", "je", "jne", "jbe", "ja", "js", "jns", "jp", "jnp",
           "jl", "jge", "jle", "jg", "jc", "jnc", "jz", "jnz", "loop", "loope", "loopne", "jcxz"]
    simples = ["nop", "cbw", "cwd", "clc", "stc", "cmc", "cld", "std", "cli", "sti", "pushf",
               "popf", "sahf", "lahf", "daa", "das", "aaa", "aas", "xlatb", "movsb", "movsw",
               "cmpsb", "stosw", "lodsb", "scasw", "aam", "aad", "into", "int3", "rep movsb"]

    def r(lista):
        return rnd.choice(lista)

    formas = [
        lambda: "%s %s, %s" % (r(alu), r(R16), r(R16)),
        lambda: "%s %s, %s" % (r(alu), r(R8), r(R8)),
        lambda: "%s %s, %s" % (r(alu), r(R16), mem()),
        lambda: "%s %s, %s" % (r(alu), mem(), r(R8)),
        lambda: "%s %s, %s" % (r(alu), r(R16), i16()),
        lambda: "%s %s, %s" % (r(alu), r(R8), i8()),
        lambda: "%s %s, %s" % (r(alu), mem("word"), i16()),
        lambda: "%s %s, %s" % (r(alu), mem("byte"), i8()),
        lambda: "mov %s, %s" % (r(R16), r(R16)),
        lambda: "mov %s, %s" % (r(R8), mem()),
        lambda: "mov %s, %s" % (mem(), r(R16)),
        lambda: "mov %s, %s" % (r(R16), i16()),
        lambda: "mov %s, %s" % (r(R8), i8()),
        lambda: "mov %s, %s" % (mem("word"), i16()),
        lambda: "mov %s, %s" % (mem("byte"), i8()),
        lambda: "mov %s, %s" % (r(["es", "ss", "ds"]), r(R16)),
        lambda: "mov %s, %s" % (r(["es", "ss", "ds"]), mem()),
        lambda: "mov %s, %s" % (r(R16), r(SREG)),
        lambda: "mov %s, %s" % (mem(), r(SREG)),
        lambda: "%s %s" % (r(["inc", "dec"]), r(R16 + R8)),
        lambda: "%s %s" % (r(["inc", "dec"]), mem(r(["byte", "word"]))),
        lambda: "%s %s" % (r(["push", "pop"]), r(R16)),
        lambda: "push %s" % r(SREG),
        lambda: "pop %s" % r(["es", "ss", "ds"]),
        lambda: "%s %s" % (r(["push", "pop"]), mem("word")),
        lambda: "%s %s" % (r(grp3), r(R16 + R8)),
        lambda: "%s %s" % (r(grp3), mem(r(["byte", "word"]))),
        lambda: "%s %s, %s" % (r(desl), r(R16 + R8), r(["1", "cl"])),
        lambda: "%s %s, %s" % (r(desl), mem(r(["byte", "word"])), r(["1", "cl"])),
        lambda: "test %s, %s" % (r(R16), r(R16)),
        lambda: "test %s, %s" % (r(R8), mem()),
        lambda: "test %s, %s" % (mem(), r(R16)),
        lambda: "test %s, %s" % (r(R16), i16()),
        lambda: "test %s, %s" % (r(R8), i8()),
        lambda: "test %s, %s" % (mem("word"), i16()),
        lambda: "xchg %s, %s" % (r(R16), r(R16)),
        lambda: "xchg %s, %s" % (r(R8), r(R8)),
        lambda: "xchg %s, %s" % (mem(), r(R16)),
        lambda: "xchg %s, %s" % (r(R8), mem()),
        lambda: "%s %s, %s" % (r(["lea", "les", "lds"]), r(R16), mem()),
        lambda: "in %s, %s" % (r(["al", "ax"]), r([i8().lstrip("-"), "dx"])),
        lambda: "out %s, %s" % (r([str(rnd.randrange(256)), "dx"]), r(["al", "ax"])),
        lambda: "int %d" % rnd.randrange(256),
        lambda: "%s %d" % (r(["ret", "retf"]), rnd.randrange(0x10000)),
        lambda: r(["ret", "retf", "iret"]),
        lambda: r(simples),
        lambda: "%s %s" % (r(["jmp", "call"]), r(R16)),
        lambda: "%s %s" % (r(["jmp", "call"]), mem("word")),
        lambda: "%s far %s" % (r(["jmp", "call"]), mem()),
        lambda: "%s %d:%d" % (r(["jmp", "call"]), rnd.randrange(0x10000), rnd.randrange(0x10000)),
    ]
    linhas = ["        cpu 8086", "        org 100h"]
    rotulos = n // 12 + 2
    for k in range(rotulos):
        linhas.append("L%d:" % k)
        if rnd.random() < 0.05:                  # empurra os rótulos: JMPs viram near
            linhas.append("        times %d nop" % rnd.randrange(100, 300))
        for _ in range(rnd.randrange(1, 12)):
            linhas.append("        " + rnd.choice(formas)())
        linhas.append("        %s L%d" % (rnd.choice(jcc), k + 1))       # sempre perto
        if rnd.random() < 0.3:
            linhas.append("        %s L%d" % (rnd.choice(["jmp", "call"]), rnd.randrange(rotulos)))
    linhas.append("L%d:" % rotulos)
    linhas.append("        ret")
    return "\n".join(linhas) + "\n"


# ---- testes no Linux -------------------------------------------------------------
def confere_host(src, ref=None):
    nome = os.path.splitext(os.path.basename(src))[0]
    meu = os.path.join(B, nome + ".asm.com")
    r = roda([HOST, src, meu])
    if r.returncode:
        return "o ASM recusou:\n" + r.stderr.strip()
    if ref is None:
        ref = os.path.join(B, nome + ".nasm.com")
        lst = nasm(src, ref)
    else:
        lst = None
    if open(ref, "rb").read() != open(meu, "rb").read():
        return onde_difere(ref, meu, lst) if lst else "diferente de %s" % ref
    return None


def testes_host(n, semente):
    compila_host()
    falhas = 0
    casos = [(t, None) for t in TESTES]
    sorteado = os.path.join(B, "sorteio.asm")
    open(sorteado, "w").write(sorteia(random.Random(semente), n))
    casos.append((sorteado, None))
    hello_com = os.path.join(B, "HELLO.gnu.com")
    roda([sys.executable, os.path.join(ROOT, "tools", "com.py"), HELLO_S, "--saida", hello_com],
         check=True)
    casos.append((HELLO_ASM, hello_com))
    for src, ref in casos:
        e = confere_host(src, ref)
        rot = os.path.relpath(src, ROOT) + (" (contra o GNU as)" if ref else "")
        if e:
            falhas += 1
            print("FALHOU  %s\n    %s" % (rot, e.replace("\n", "\n    ")))
        else:
            print("ok      %s (%d bytes)" % (rot, os.path.getsize(
                os.path.join(B, os.path.splitext(os.path.basename(src))[0] + ".asm.com"))))
    return falhas


# ---- testes dentro do DOS ----------------------------------------------------------
def nome83(src):
    base = os.path.splitext(os.path.basename(src))[0].upper()[:8]
    return base + ".ASM", base + ".COM"


def prepara_imagem(fontes):
    img = os.path.join(B, "teste.img")
    shutil.copyfile(BASE_IMG, img)
    for f in ("BASICA.EXE", "DEMO1.BAS", "DEMO2.BAS", "DEMO3.BAS", "DEMO4.BAS", "USA.DAT",
              "TEST.EXE"):
        roda(["mdel", "-i", img, "::" + f])
    asm_com = os.path.join(B, "ASM.COM")
    roda([sys.executable, os.path.join(ROOT, "tools", "com.py"), os.path.join(ASM, "asm.c"),
          os.path.join(ASM, "dos.c"), MAPA_C, "--saida", asm_com, "--disco", img], check=True)
    for src in fontes:
        dados = open(src, "rb").read().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
        tmp = os.path.join(B, nome83(src)[0])
        open(tmp, "wb").write(dados)
        r = roda(["mcopy", "-o", "-i", img, tmp, "::" + nome83(src)[0]])
        if r.returncode:
            sys.exit("mcopy: " + r.stderr)
    return img


def dos_qemu(img, comandos):
    """Dá boot no QEMU e digita os comandos, esperando o prompt entre eles."""
    p = subprocess.Popen(["qemu-system-i386", "-M", "isapc", "-bios",
                          os.path.join(ROOT, "sw", "bios.bin"), "-display", "none",
                          "-serial", "stdio", "-drive", "file=%s,format=raw,if=ide" % img],
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    saida = bytearray()

    def le():
        while True:
            c = p.stdout.read(1)
            if not c:
                return
            saida.extend(c)

    threading.Thread(target=le, daemon=True).start()

    def espera(texto, n, limite=60):
        t0 = time.time()
        while saida.count(texto) < n:
            if time.time() - t0 > limite:
                p.kill()
                sys.exit("o DOS não respondeu; saída até aqui:\n" + saida.decode("latin-1"))
            time.sleep(0.05)

    def digita(s):
        for ch in s:
            p.stdin.write(ch.encode("latin-1"))
            p.stdin.flush()
            time.sleep(0.02)

    espera(b"Enter new date", 1)
    digita("\r")
    espera(b"Enter new time", 1)
    digita("\r")
    espera(b"A>", 1)
    for i, c in enumerate(comandos):
        digita(c + "\r")
        espera(b"A>", i + 2, limite=120)
    p.terminate()
    p.wait()
    return saida.decode("latin-1")


def testes_dos(n, semente):
    sorteado = os.path.join(B, "sorteio.asm")
    open(sorteado, "w").write(sorteia(random.Random(semente + 1), n))   # cabe nos 24 KB
    fontes = [HELLO_ASM] + TESTES + [sorteado]
    img = prepara_imagem(fontes)
    print("DOS no QEMU: montando %d fontes com o ASM.COM..." % len(fontes))
    log = dos_qemu(img, ["asm " + nome83(f)[0] for f in fontes])
    print("    " + "\n    ".join(l for l in log.replace("\r", "").splitlines()
                                 if l.startswith(("A>asm", "linha", "  ")) or "bytes" in l
                                 or "erro" in l))
    falhas = 0
    hello_com = os.path.join(B, "HELLO.gnu.com")
    for src in fontes:
        com = nome83(src)[1]
        dos = os.path.join(B, "dos." + com)
        if os.path.exists(dos):
            os.remove(dos)
        roda(["mcopy", "-n", "-i", img, "::" + com, dos])
        if src == HELLO_ASM:
            ref, lst = hello_com, None
        else:
            ref = os.path.join(B, os.path.splitext(os.path.basename(src))[0] + ".nasm.com")
            lst = nasm(src, ref)
        rot = "DOS: " + os.path.relpath(src, ROOT)
        if not os.path.exists(dos):
            falhas += 1
            print("FALHOU  %s: o DOS não gerou %s" % (rot, com))
        elif open(ref, "rb").read() != open(dos, "rb").read():
            falhas += 1
            print("FALHOU  %s\n    %s" % (rot, (onde_difere(ref, dos, lst) if lst else
                                               "diferente da referência").replace("\n", "\n    ")))
        else:
            print("ok      %s (%d bytes)" % (rot, os.path.getsize(dos)))
    return falhas


def teste_sim():
    img = prepara_imagem([HELLO_ASM])
    print("simulação porta a porta: asm hello.asm (alguns minutos)...")
    r = roda([sys.executable, os.path.join(ROOT, "tools", "roda.py"),
              os.path.join(ROOT, "sw", "bios.S"), "--disco", img, "--ciclos", "90000000",
              "--inicio", "3000000", "--intervalo", "250000", "--digita", r"\r\rasm hello.asm\r"])
    print("    " + "\n    ".join(r.stdout.replace("\r", "").splitlines()[-4:]))
    dos = os.path.join(B, "sim.HELLO.COM")
    if os.path.exists(dos):
        os.remove(dos)
    roda(["mcopy", "-n", "-i", img, "::HELLO.COM", dos])
    ok = os.path.exists(dos) and open(dos, "rb").read() == open(
        os.path.join(B, "HELLO.gnu.com"), "rb").read()
    print(("ok      " if ok else "FALHOU  ") + "simulação: HELLO.COM montado no 8086 de HDL")
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--dos", action="store_true")
    ap.add_argument("--sim", action="store_true")
    ap.add_argument("--n", type=int, default=3000, help="instruções sorteadas (Linux)")
    ap.add_argument("--semente", type=int, default=8086)
    a = ap.parse_args()
    falhas = testes_host(a.n, a.semente)
    if a.dos:
        falhas += testes_dos(min(a.n, 700), a.semente)
    if a.sim:
        falhas += teste_sim()
    print("\n%s" % ("tudo certo" if not falhas else "%d falha(s)" % falhas))
    sys.exit(1 if falhas else 0)


if __name__ == "__main__":
    main()
