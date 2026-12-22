#!/usr/bin/env python3
"""Roda sim_hdmi com várias teclas e compara cada quadro com a imagem esperada.

Uso: testa.py <sim_hdmi> <programa.hack> <pasta de saída>
"""
import os
import subprocess
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, "..", "tools"))
from fonte2asm import le_fonte  # noqa: E402

PAPEL, TINTA, BORDA = b"\xf0\xf0\xf0", b"\x00\x00\x00", b"\x10\x30\x60"
FONTE = le_fonte(os.path.join(AQUI, "..", "programa", "fonte.txt"))


def letra(codigo):
    des = FONTE[codigo]
    return lambda x, y: 128 <= x < 384 and des[y // 32][(x - 128) // 32] == "#"


def moldura(x, y):
    return x < 16 or x >= 496 or y < 16 or y >= 240


def inverso(f):
    return lambda x, y: not f(x, y)


def xadrez(x, y):
    return (x // 32 + y // 32) % 2 == 0


# Cada grupo é uma simulação independente (a placa liga do zero); rodam em paralelo.
# Dentro de um grupo a ordem importa: "invertido" inverte a imagem anterior.
# (nome, bytes que o terminal envia, imagem esperada: f(x, y) -> preto?)
GRUPOS = [[
    ("inicio", b"", moldura),
    ("A", b"A", letra(ord("A"))),
    ("invertido", b"\x7f", inverso(letra(ord("A")))),
    ("g", b"g", letra(ord("g"))),
], [
    ("7", b"7", letra(ord("7"))),
    ("til", b"~", letra(ord("~"))),
    ("seta_cima", b"\x1b[A", letra(131)),
    ("seta_esquerda", b"\x1b[D", letra(130)),
], [
    ("seta_direita", b"\x1b[C", letra(132)),
    ("seta_baixo", b"\x1b[B", letra(133)),
    ("enter", b"\r", lambda x, y: True),
    ("esc", b"\x1b", lambda x, y: False),
    ("F1", b"\x1bOP", xadrez),
], [
    ("F2", b"\x1bOQ", lambda x, y: y // 32 % 2 == 0),
    ("F3", b"\x1bOR", lambda x, y: x // 32 % 2 == 0),
    ("home_ignorado", b"\x1b[H", lambda x, y: x // 32 % 2 == 0),
    ("F4", b"\x1bOS", moldura),
    ("espaco", b" ", lambda x, y: False),
]]
CASOS = [caso for grupo in GRUPOS for caso in grupo]


def esperado(preto):
    linhas = []
    for y in range(480):
        if not 112 <= y < 368:
            linhas.append(BORDA * 640)
            continue
        meio = b"".join(TINTA if preto(x, y - 112) else PAPEL for x in range(512))
        linhas.append(BORDA * 64 + meio + BORDA * 64)
    return b"P6\n640 480\n255\n" + b"".join(linhas)


def main():
    sim, rom, saida = sys.argv[1:]
    os.makedirs(saida, exist_ok=True)
    for nome, _, _ in CASOS:            # não comparar com quadros de uma execução antiga
        if os.path.exists(f"{saida}/{nome}.ppm"):
            os.remove(f"{saida}/{nome}.ppm")
    cmd = [sim, "+rom=" + os.path.abspath(rom), saida]
    procs = [subprocess.Popen(cmd + [f"{n}={b.hex()}" for n, b, _ in g]) for g in GRUPOS]
    falhas = any([p.wait() != 0 for p in procs])
    for nome, _, preto in CASOS:
        arq = f"{saida}/{nome}.ppm"
        ok = os.path.exists(arq) and open(arq, "rb").read() == esperado(preto)
        print(f"{'ok    ' if ok else 'FALHA '} {nome}")
        falhas |= not ok
    print("FALHOU" if falhas else "PASSOU", " UART -> Computer -> HDMI")
    sys.exit(falhas)


if __name__ == "__main__":
    main()
