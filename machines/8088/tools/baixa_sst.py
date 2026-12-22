#!/usr/bin/env python3
"""Baixa uma amostra da suíte SingleStepTests/8088 (v2), capturada de um 8088 real.

Para cada opcode, baixa só o início do .json.gz (HTTP Range) e extrai os
primeiros testes completos. Resultado: testes/sst/<op>.json.gz (lista de testes)
e testes/sst/metadata.json. A pasta não vai para o git.

Uso: baixa_sst.py [bytes_por_arquivo]   (padrão 60000 ≈ 200 testes; ~20 MB ao todo)
"""
import gzip, json, os, sys, urllib.request, zlib, concurrent.futures

BASE = "https://raw.githubusercontent.com/SingleStepTests/8088/main/v2/"
API = "https://api.github.com/repos/SingleStepTests/8088/contents/v2"
DEST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "testes", "sst")
NBYTES = int(sys.argv[1]) if len(sys.argv) > 1 else 60000
UA = {"User-Agent": "sst-fetch/1.0"}


def get(url, rng=None):
    h = dict(UA)
    if rng:
        h["Range"] = "bytes=0-%d" % (rng - 1)
    with urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=60) as r:
        return r.read()


def parse_prefix(text):
    """Extrai os objetos completos de um array JSON truncado."""
    dec = json.JSONDecoder()
    i = text.index("[") + 1
    out = []
    while True:
        while i < len(text) and text[i] in " \r\n\t,":
            i += 1
        if i >= len(text) or text[i] == "]":
            break
        try:
            obj, j = dec.raw_decode(text, i)
        except json.JSONDecodeError:
            break
        out.append(obj)
        i = j
    return out


def fetch(name):
    op = name[:-len(".json.gz")]
    dst = os.path.join(DEST, op + ".json.gz")
    if os.path.exists(dst):
        return op, -1
    raw = get(BASE + name, NBYTES)
    d = zlib.decompressobj(16 + zlib.MAX_WBITS)
    text = d.decompress(raw).decode("utf-8", "replace")
    tests = parse_prefix(text)
    with gzip.open(dst + ".novo", "wt") as fh:
        json.dump(tests, fh)
    os.replace(dst + ".novo", dst)
    return op, len(tests)


def main():
    os.makedirs(DEST, exist_ok=True)
    meta = os.path.join(DEST, "metadata.json")
    if not os.path.exists(meta):
        open(meta, "wb").write(get(BASE + "metadata.json"))
    names = [e["name"] for e in json.loads(get(API)) if e["name"].endswith(".json.gz")]
    with concurrent.futures.ThreadPoolExecutor(8) as ex:
        for op, n in ex.map(fetch, names):
            print(op, "já existia" if n < 0 else "%d testes" % n, flush=True)


if __name__ == "__main__":
    main()
