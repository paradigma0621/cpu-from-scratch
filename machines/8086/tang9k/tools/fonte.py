#!/usr/bin/env python3
"""Monta rtl/fonte8x16.hex: os 256 caracteres do PC (página 437), 8x16 pontos.

Uso: fonte.py      (só para refazer o arquivo, que já vem pronto)

Os desenhos vêm das fontes VGA16 de console do Ubuntu (pacote console-setup).
Nenhuma tem os 256; as primeiras da lista têm preferência.
"""
import gzip
import os
import sys

PASTA = "/usr/share/consolefonts"
FONTES = ["FullGreek-VGA16", "Lat15-VGA16", "Lat2-VGA16", "Uni2-VGA16", "Lat15-Fixed16", "Lat15-Terminus16",
          "Uni2-Terminus16"]
SAIDA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "rtl", "fonte8x16.hex")
# 00-1F e 7F: os desenhos do PC, que o Python não põe na cp437
BAIXOS = "\0☺☻♥♦♣♠•◘○◙♂♀♪♫☼►◄↕‼¶§▬↨↑↓→←∟↔▲▼"
# nenhuma das fontes tem estas duas (são as barras de rolagem do EDIT)
PROPRIOS = {"►": "000080c0e0f0f8fef8f0e0c080000000", "◄": "000002060e1e3efe3e1e0e0602000000"}
IGUAIS = {"ß": "β", "µ": "μ", "Ω": "Ω", "\xa0": " "}


def le_psf(caminho):
    """Fonte PSF1 com tabela Unicode -> {caractere: 16 bytes}."""
    d = gzip.open(caminho).read()
    if d[:2] != b"\x36\x04" or d[3] != 16 or not d[2] & 2:
        sys.exit(f"{caminho}: não é PSF1 8x16 com Unicode")
    n = 512 if d[2] & 1 else 256
    mapa, i, combina = {}, 0, False
    for q in range(4 + n * 16, len(d) - 1, 2):
        c = d[q] | d[q + 1] << 8
        if c == 0xFFFF:
            i, combina = i + 1, False
        elif c == 0xFFFE:
            combina = True
        elif not combina:
            mapa.setdefault(chr(c), d[4 + i * 16:20 + i * 16])
    return mapa


def main():
    fontes = [(f, le_psf(os.path.join(PASTA, f + ".psf.gz"))) for f in FONTES
              if os.path.exists(os.path.join(PASTA, f + ".psf.gz"))]
    tabela = BAIXOS + bytes(range(32, 127)).decode() + "⌂" + bytes(range(128, 256)).decode("cp437")
    linhas, de_fora, faltam = [], [], []
    for codigo, c in enumerate(tabela):
        desenho = bytes(16) if c in "\0\xa0" else bytes.fromhex(PROPRIOS.get(c, "")) or None
        for nome, mapa in fontes:
            if desenho is None:
                desenho = mapa.get(c) or mapa.get(IGUAIS.get(c))
                if desenho and nome != fontes[0][0]:
                    de_fora.append(f"{c} ({nome})")
        if desenho is None:
            faltam.append(c)
            desenho = bytes(16)
        linhas.append(desenho.hex(" "))
    if faltam:
        sys.exit("sem desenho: " + " ".join(faltam))
    with open(SAIDA, "w") as f:
        f.write("\n".join(linhas) + "\n")
    print(f"{len(linhas)} caracteres; fora da {fontes[0][0]}: {', '.join(de_fora) or 'nenhum'}")


if __name__ == "__main__":
    main()
