#!/usr/bin/env python3
"""Conversa com a bancada de teste das memórias (teste_memoria/top.v) pela USB.

Uso (a porta é achada sozinha; --porta /dev/ttyUSBx força outra):
  teste.py testa                      PSRAM inteira + leitura da flash (não grava a flash)
  teste.py le-flash ARQ [INI TAM]     copia a flash (4 MB por padrão) para um arquivo
  teste.py grava-disco IMG            APAGA e grava a imagem na área do disco, e confere
  teste.py resiste                    20 varreduras seguidas da PSRAM

A área do disco são os 2 MB de cima da flash (0x200000 a 0x3FFFFF). A de baixo
não é tocada: os primeiros 64 KB têm a demo de fábrica da placa.
"""
import argparse
import os
import select
import sys
import termios
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import placa  # noqa: E402

MB = 1 << 20
BLOCO = 65536
DISCO = 2 * MB                  # início da área do disco na flash
PEDACO = 4096


class Placa:
    def __init__(self, porta):
        self.fd = placa.abre(porta, termios.B1000000)
        time.sleep(0.2)                         # a placa descarta um comando pela metade
        termios.tcflush(self.fd, termios.TCIOFLUSH)

    def envia(self, dados):
        while dados:
            select.select([], [self.fd], [], 1)
            try:
                dados = dados[os.write(self.fd, dados):]
            except BlockingIOError:
                pass

    def recebe(self, n, prazo=1.0):
        partes, tem = [], 0
        while tem < n:
            if not select.select([self.fd], [], [], prazo)[0]:
                raise TimeoutError(f"a placa parou: chegaram {tem} de {n} bytes")
            b = os.read(self.fd, n - tem)
            partes.append(b)
            tem += len(b)
        return b"".join(partes)

    def cmd(self, letra, arg=0, tam=0, dados=b""):
        self.envia(letra.encode() + arg.to_bytes(3, "big") + tam.to_bytes(3, "big") + dados)

    def ok(self, prazo=1.0):
        r = self.recebe(1, prazo)
        if r != b"K":
            raise RuntimeError(f"resposta inesperada: {r!r}")

    def identifica(self):
        self.cmd("I")
        r = self.recebe(5, 0.4)
        if r[:2] != b"T9":
            raise RuntimeError(f"identificação inesperada: {r!r}")
        return r[2:]

    def le(self, letra, ini, tam):              # "F" = flash, "R" = PSRAM
        partes = []
        for a in range(0, tam, PEDACO):
            n = min(PEDACO, tam - a)
            self.cmd(letra, ini + a, n)
            partes.append(self.recebe(n))
        return b"".join(partes)

    def grava_ram(self, ini, dados):
        self.cmd("W", ini, len(dados), dados)
        self.ok(2 + len(dados) / 50_000)

    def copia(self, ini, tam):                  # flash -> PSRAM (1 MB + ini)
        self.cmd("C", ini, tam)
        self.ok(10)

    def varre(self, semente, bytes_=3, grava=True, le=True):
        cfg = semente | bytes_ << 16 | (not grava) << 18 | (not le) << 19
        self.cmd("M", cfg)
        self.ok(10)
        r = self.recebe(10)
        return {"erros": int.from_bytes(r[:3], "big"), "end": int.from_bytes(r[3:6], "big"),
                "lido": int.from_bytes(r[6:8], "big"), "lat": (r[8], r[9])}

    def apaga(self, ini):
        self.cmd("E", ini)
        self.ok(5)

    def pagina(self, ini, dados):
        self.cmd("P", ini, len(dados), dados)


def conecta(porta):
    """Logo após 'make prog' a primeira abertura da serial não responde; reabrir resolve."""
    for tentativa in range(4):
        p = Placa(porta)
        try:
            p.identifica()
            return p
        except TimeoutError:
            os.close(p.fd)
            time.sleep(0.5)
    sys.exit("ERRO: a placa não responde. O bitstream de teste está nela? ('make memoria')")


def testa_psram(p):
    ruins = 0

    def mostra(nome, r):
        nonlocal ruins
        ruins += r["erros"] != 0
        det = f"  1º erro: palavra {r['end']:06x} leu {r['lido']:04x}" if r["erros"] else ""
        print(f"{'ok   ' if not r['erros'] else 'FALHA'} PSRAM {nome}: {r['erros']} erros em 2M palavras, "
              f"leitura em {r['lat'][0]}..{r['lat'][1]} clocks{det}", flush=True)
    for s in (0x0000, 0xFFFF, 0xA55A):
        mostra(f"4 MB, semente {s:04x}", p.varre(s))
    p.varre(0x1234, bytes_=1, le=False)         # troca só os bytes baixos...
    mostra("escrita só do byte baixo", p.varre(0x1234, bytes_=1, grava=False))
    mostra("byte alto preservado", p.varre(0xA55A, bytes_=2, grava=False))
    dados = os.urandom(3001)
    p.grava_ram(0x3FF000 - 1500 + 1, dados)     # endereço e tamanho ímpares
    igual = p.le("R", 0x3FF000 - 1500 + 1, len(dados)) == dados
    ruins += not igual
    print(f"{'ok   ' if igual else 'FALHA'} PSRAM bytes avulsos pela serial")
    return ruins


def testa_flash(p):
    jedec = p.identifica()
    print(f"      flash JEDEC ID = {jedec.hex()} ({1 << jedec[2] >> 20 if 16 <= jedec[2] <= 28 else '?'} MB)")
    a, b = p.le("F", 0, 32768), p.le("F", 0, 32768)
    igual = a == b and len(set(a)) > 1
    print(f"{'ok   ' if igual else 'FALHA'} flash: duas leituras iguais")
    t = time.time()
    p.copia(0, 2 * MB)
    dt = time.time() - t
    copia = all(p.le("R", MB + o, 16384) == p.le("F", o, 16384) for o in (0, 1000003, 2 * MB - 16384))
    print(f"{'ok   ' if copia else 'FALHA'} cópia de 2 MB da flash para a PSRAM em {dt:.2f} s (amostras conferidas)")
    return (not igual) + (not copia)


def resiste(p):
    ruins = 0
    for i in range(20):
        r = p.varre((i * 0x9E37 + 0x1234) & 0xFFFF)
        ruins += r["erros"]
        print(f"\r  varredura {i + 1}/20: {ruins} erros", end="", flush=True)
    print()
    return ruins


def grava_flash(p, dados, ini):
    for a in range(0, len(dados), BLOCO):
        p.apaga(ini + a)
        bloco = dados[a:a + BLOCO]
        for o in range(0, len(bloco), 256):
            pag = bloco[o:o + 256]
            if pag.strip(b"\xff"):              # página toda FF já está pronta
                p.pagina(ini + a + o, pag)
                p.ok()
        print(f"\r  gravados {min(a + BLOCO, len(dados)) // 1024} de {len(dados) // 1024} KB", end="", flush=True)
    print("\n  conferindo...")
    return p.le("F", ini, len(dados)) == dados


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--porta")
    ap.add_argument("acao", choices=["testa", "le-flash", "grava-disco", "resiste"])
    ap.add_argument("arq", nargs="?")
    ap.add_argument("ini", nargs="?", type=lambda s: int(s, 0), default=0)
    ap.add_argument("tam", nargs="?", type=lambda s: int(s, 0), default=4 * MB)
    a = ap.parse_args()
    if a.acao in ("le-flash", "grava-disco") and not a.arq:
        ap.error("falta o arquivo")
    p = conecta(a.porta or placa.procura_porta())
    try:
        if a.acao == "testa":
            ruins = testa_psram(p) + testa_flash(p)
            print("PASSOU" if not ruins else f"FALHOU: {ruins} teste(s)")
            sys.exit(bool(ruins))
        if a.acao == "resiste":
            sys.exit(bool(resiste(p)))
        if a.acao == "le-flash":
            dados = p.le("F", a.ini, a.tam)
            open(a.arq, "wb").write(dados)
            print(f"{len(dados)} bytes da flash em {a.arq}")
        else:
            dados = open(a.arq, "rb").read()
            if not 0 < len(dados) <= 2 * MB:
                sys.exit("a imagem precisa ter no máximo 2 MB")
            ok = grava_flash(p, dados, DISCO)
            print("gravado e conferido na flash" if ok else "FALHA: a flash não ficou igual à imagem")
            p.copia(DISCO, 2 * MB)              # o mesmo que o 8088 fará ao ligar
            ram = p.le("R", MB, len(dados)) == dados
            print("cópia na PSRAM idêntica à imagem" if ram else "FALHA: a cópia na PSRAM ficou diferente")
            sys.exit(not (ok and ram))
    except (TimeoutError, RuntimeError) as e:
        sys.exit(f"ERRO: {e}")


if __name__ == "__main__":
    main()
