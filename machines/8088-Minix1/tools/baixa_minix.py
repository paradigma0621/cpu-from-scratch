#!/usr/bin/env python3
"""Baixa os 8 disquetes do MINIX 1.1 (360 KB) para third_party/minix1.1/.

Uso: baixa_minix.py [pasta]

Vêm do PCjs, que os guarda em JSON (trilha, cabeça, setor, palavras de 32 bits). Cada um
vira uma imagem crua de 368.640 bytes, conferida com o MD5 que o próprio arquivo traz.
"""
import hashlib
import json
import os
import sys
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
URL = "https://diskettes.pcjs.org/pcx86/sys/unix/minix/1.1/"
NOMES = ["MINIX11-360K-DISK" + n for n in
         ("1-BOOT", "2-ROOT", "3-USR", "4-USER", "5-SRC1", "6-SRC2", "7-SRC3", "8-SRC4")]


def imagem(j):
    """Setor mais curto que 512 bytes: a última palavra se repete até o fim."""
    img = bytearray(40 * 2 * 9 * 512)
    for trilha in j["diskData"]:
        for cabeca in trilha:
            for s in cabeca:
                pal = [x & 0xFFFFFFFF for x in s["d"]]
                pal += [pal[-1] if pal else 0] * (128 - len(pal))
                p = ((s["c"] * 2 + s["h"]) * 9 + s["s"] - 1) * 512
                img[p:p + 512] = b"".join(x.to_bytes(4, "little") for x in pal)
    return bytes(img)


def main():
    pasta = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "third_party", "minix1.1")
    os.makedirs(pasta, exist_ok=True)
    for n in NOMES:
        arq = os.path.join(pasta, n + ".img")
        if os.path.exists(arq):
            print("já existe  " + arq)
            continue
        ped = urllib.request.Request(URL + n + ".json", headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(ped, timeout=60) as r:
            j = json.load(r)
        img = imagem(j)
        if hashlib.md5(img).hexdigest() != j["imageInfo"]["hash"]:
            sys.exit("%s: o MD5 não confere" % n)
        open(arq, "wb").write(img)
        print("ok         " + arq)


if __name__ == "__main__":
    main()
