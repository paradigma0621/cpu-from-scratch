#!/usr/bin/env python3
"""Converte uma imagem de disco (.img) para carregar no Disk do Logisim.

Uso: disco_logisim.py disco.img [saida.hex]      (padrão: disco.logisim.hex)

No logisim/computador8086.circ, o Disk é uma RAM de 1M palavras de 16 bits
(2 MB), endereçada por {setor, palavra}: a palavra i do arquivo é
{byte 2i+1, byte 2i}, como no sim/prims/Disk.v. A RAM começa vazia; para pôr
a imagem nela, abra o circuito Disk (ou entre nele pelo IDE), clique com o
botão direito na RAM > Load Image e escolha o .hex gerado aqui.
Linhas só com zeros são omitidas.
"""
import os
import sys

MAX = 2 * 1024 * 1024


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    img = sys.argv[1]
    out = sys.argv[2] if len(sys.argv) == 3 else os.path.splitext(img)[0] + ".logisim.hex"
    b = open(img, "rb").read()
    if len(b) > MAX:
        sys.exit("imagem maior que 2 MB (o tamanho do Disk no Logisim): %s" % img)
    if len(b) % 2:
        b += b"\0"
    w = [b[i] | b[i + 1] << 8 for i in range(0, len(b), 2)]
    lines = ["v3.0 hex words addressed"]
    for a in range(0, len(w), 8):
        row = w[a:a + 8]
        if any(row):
            lines.append("%05x: %s" % (a, " ".join("%04x" % v for v in row)))
    open(out, "w").write("\n".join(lines) + "\n")
    print("%s: %d palavras -> %s" % (img, len(w), out))


if __name__ == "__main__":
    main()
