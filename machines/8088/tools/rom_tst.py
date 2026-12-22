#!/usr/bin/env python3
"""Converte a imagem da ROM (.bin de tools/monta.py) em comandos de .tst.

Uso: rom_tst.py programa.bin [arquivo.tst]

O simulador oficial só sabe carregar o ROM32K a partir de um arquivo .hack
("ROM32K load"). Para não depender desse formato, a ROM é escrita palavra a
palavra com "set ROM32K[i] %Xhhhh," (só as palavras diferentes de zero; a
palavra i é byte 2i + 256 * byte 2i+1 da imagem).

Sem arquivo.tst, imprime os comandos. Com arquivo.tst, troca o que estiver
entre as linhas "// ROM: inicio" e "// ROM: fim" desse arquivo.
"""
import re
import sys

INICIO = "// ROM: inicio"
FIM = "// ROM: fim"


def comandos(binf):
    rom = open(binf, "rb").read()
    if len(rom) % 2:
        rom += b"\0"
    linhas = []
    for i in range(0, len(rom), 2):
        w = rom[i] | rom[i + 1] << 8
        if w:
            linhas.append("set ROM32K[%d] %%X%04X," % (i // 2, w))
    return linhas


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    linhas = comandos(sys.argv[1])
    if len(sys.argv) < 3:
        print("\n".join(linhas))
        return
    tst = sys.argv[2]
    s = open(tst).read()
    bloco = "%s (tools/rom_tst.py %s)\n%s\n%s" % (INICIO, sys.argv[1], "\n".join(linhas), FIM)
    novo, n = re.subn(re.escape(INICIO) + r".*?" + re.escape(FIM), lambda m: bloco, s, flags=re.S)
    if n != 1:
        sys.exit("%s: faltam as linhas '%s' e '%s'" % (tst, INICIO, FIM))
    open(tst, "w").write(novo)
    print("%s: %d palavras da ROM" % (tst, len(linhas)))


if __name__ == "__main__":
    main()
