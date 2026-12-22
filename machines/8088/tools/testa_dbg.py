#!/usr/bin/env python3
"""Testa o depurador (sw/dbg/DBG.COM) numa sessão no DOS 2.0.

Uso: testa_dbg.py [--sim]

Monta o DBG.COM (gcc-ia16), o CONTA.COM e o CONTA.MAP (sw/dbg/testes/conta.asm,
pelo ASM) e põe numa cópia da imagem (build/dbg/teste.img). No QEMU, digita
uma sessão de comandos e confere a resposta de cada um: passo a passo (t),
passar por cima de LOOP e de INT 21h (p, t), breakpoints por rótulo e por
linha (b, bc, g), registradores (r), desmontar (u), memória (d), recarregar
(l), o fim do programa e os argumentos do programa (com o HELLO.COM, sem
.MAP). Depois de sair do DBG, roda o CONTA direto: se os vetores de interrupção
não tivessem sido restaurados, o DOS travaria.
--sim  também uma sessão curta (passo, breakpoint, fim) no 8086 de HDL
       (tools/roda.py; leva uns 10 minutos).
"""
import argparse
import os
import shutil
import subprocess
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import testa_asm as ta   # noqa: E402

DBG = os.path.join(ta.ROOT, "sw", "dbg")
B = os.path.join(ta.ROOT, "build", "dbg")

# (comando, textos que têm que aparecer na resposta)
SESSAO = [
    ("dbg conta.com", ["conta.com: 41 bytes, 5 simbolos, fonte CONTA.ASM (26 linhas)",
                       "IP=0100", "inicio:", "7|", "mov cx, 3", "B90300", "mov cx,0x3"]),
    ("t", ["CX=0003", "IP=0103", "xor ax,ax"]),
    ("t 3", ["AX=0003", "SP=FFFC", "IP=011D", "22|", "ret"]),
    ("t", ["SP=FFFE", "IP=0108", "loop 0x105  ; inicio.laco"]),
    ("p", ["AX=0006", "CX=0000", "IP=010A", "add al,0x30"]),
    ("t 4", ["AX=0936", "DX=011E", "IP=0114", "int 0x21"]),
    ("t", ["soma = 6", "IP=0116", "mov ax,0x4c00"]),        # t em INT: passa por cima
    ("u inicio 3", ["inicio.laco:", "call 0x11b  ; soma"]),
    ("d digito 4", ["36 0D 0A 24", "6..$"]),
    ("r bx 1234", ["BX=1234"]),
    ("g", ["o programa terminou (codigo 00)"]),
    ("t", ["erro: o programa terminou"]),
    ("l", ["IP=0100", "BX=0000"]),
    ("b soma", ["breakpoint 0 em"]),
    ("b #12", ["breakpoint 1 em"]),
    ("b", ["011B  soma", "010A"]),
    ("g", ["breakpoint 0", "CX=0003", "AX=0000", "IP=011B", "soma:"]),
    ("g", ["breakpoint 0", "CX=0002", "AX=0003", "IP=011B"]),
    ("bc 0", []),
    ("g", ["breakpoint 1", "AX=0006", "IP=010A"]),
    ("bc", []),
    ("g", ["soma = 6", "o programa terminou (codigo 00)"]),
    ("q", []),
    ("dbg hello.com um dois", ["(sem hello.MAP", "IP=0100"]),
    ("g", ["Linha de comando: [ um dois]", "o programa terminou (codigo 00)"]),
    ("q", []),
    ("conta", ["soma = 6"]),                                    # o DOS continua bem
]


def prepara():
    os.makedirs(B, exist_ok=True)
    ta.compila_host()
    dbg = os.path.join(B, "DBG.COM")
    ta.roda([sys.executable, os.path.join(ta.ROOT, "tools", "com.py"), os.path.join(DBG, "dbg.c"),
             os.path.join(DBG, "dbgasm.S"), os.path.join(DBG, "dis.c"), "--saida", dbg], check=True)
    d = os.path.join(B, "sessao")
    os.makedirs(d, exist_ok=True)
    fonte = open(os.path.join(DBG, "testes", "conta.asm"), "rb").read().replace(b"\r\n", b"\n")
    open(os.path.join(d, "CONTA.ASM"), "wb").write(fonte.replace(b"\n", b"\r\n"))
    r = ta.roda([ta.HOST, "CONTA.ASM", "CONTA.COM", "CONTA.MAP"], cwd=d)  # o mapa cita CONTA.ASM
    if r.returncode:
        sys.exit(r.stderr)
    hello = os.path.join(d, "HELLO.COM")
    ta.roda([sys.executable, os.path.join(ta.ROOT, "tools", "com.py"), ta.HELLO_S,
             "--saida", hello], check=True)
    img = os.path.join(B, "teste.img")
    shutil.copyfile(ta.BASE_IMG, img)
    for f in ("BASICA.EXE", "DEMO1.BAS", "DEMO2.BAS", "DEMO3.BAS", "DEMO4.BAS", "USA.DAT",
              "TEST.EXE"):
        ta.roda(["mdel", "-i", img, "::" + f])
    for f in (dbg, os.path.join(d, "CONTA.COM"), os.path.join(d, "CONTA.MAP"),
              os.path.join(d, "CONTA.ASM"), hello):
        ta.roda(["mcopy", "-o", "-i", img, f, "::" + os.path.basename(f)], check=True)
    return img


def sessao_qemu(img):
    p = subprocess.Popen(["qemu-system-i386", "-M", "isapc", "-bios",
                          os.path.join(ta.ROOT, "sw", "bios.bin"), "-display", "none",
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

    def espera(fim, ini, limite=60):
        t0 = time.time()
        while saida.find(fim, ini) < 0:
            if time.time() - t0 > limite:
                p.kill()
                sys.exit("sem resposta; saída até aqui:\n" + saida.decode("latin-1"))
            time.sleep(0.05)
        return saida.find(fim, ini) + len(fim)

    def digita(s):
        for ch in s:
            p.stdin.write(ch.encode("latin-1"))
            p.stdin.flush()
            time.sleep(0.02)

    pos = espera(b"Enter new date", 0)
    digita("\r")
    pos = espera(b"Enter new time", pos)
    digita("\r")
    pos = espera(b"A>", pos)
    falhas = 0
    no_dbg = False
    for cmd, esperado in SESSAO:
        ini = len(saida)
        digita(cmd + "\r")
        if cmd.startswith("dbg"):
            no_dbg = True
        if cmd == "q":
            no_dbg = False
        fim = espera(b"\r\n-" if no_dbg else b"A>", ini + len(cmd))
        resp = saida[ini:fim].decode("latin-1").replace("\r", "")
        faltam = [e for e in esperado if e not in resp]
        if faltam:
            falhas += 1
            print("FALHOU  %-22s faltou %s\n    %s" % (cmd, faltam, resp.replace("\n", "\n    ")))
        else:
            print("ok      %s" % cmd)
    p.terminate()
    p.wait()
    return falhas


def sessao_sim(img):
    print("simulação porta a porta: dbg conta.com, t, b soma, g, g, bc, g (uns 10 minutos)...")
    r = ta.roda([sys.executable, os.path.join(ta.ROOT, "tools", "roda.py"),
                 os.path.join(ta.ROOT, "sw", "bios.S"), "--disco", img, "--ciclos", "200000000",
                 "--inicio", "3000000", "--intervalo", "1000000",
                 "--digita", r"\r\rdbg conta.com\rt\rb soma\rg\rg\rbc\rg\rq\r"])
    out = r.stdout.replace("\r", "")
    esperado = ["conta.com: 41 bytes", "IP=0103", "breakpoint 0", "CX=0003", "CX=0002",
                "soma = 6", "o programa terminou (codigo 00)"]
    pos, faltam = 0, []
    for e in esperado:
        k = out.find(e, pos)
        if k < 0:
            faltam.append(e)
        else:
            pos = k
    if faltam:
        print("FALHOU  simulação: faltou %s\n    %s" % (faltam, "\n    ".join(out.splitlines()[-30:])))
        return 1
    print("ok      simulação: a sessão rodou no 8086 de HDL")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--sim", action="store_true")
    a = ap.parse_args()
    img = prepara()
    falhas = sessao_qemu(img)
    if a.sim:
        img = prepara()
        falhas += sessao_sim(img)
    print("\n%s" % ("tudo certo" if not falhas else "%d falha(s)" % falhas))
    sys.exit(1 if falhas else 0)


if __name__ == "__main__":
    main()
