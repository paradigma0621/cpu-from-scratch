#!/usr/bin/env python3
"""Teclado do 8086 da placa, neste terminal: a tela do DOS está no HDMI.

Uso: terminal.py [/dev/ttyUSBx]          Ctrl+] sai
     terminal.py --digita "dir\\r" [--ate TEXTO] [--segundos N]
                 para testes: digita, mostra a resposta e sai (código 1 se TEXTO
                 não aparecer)

Setas, F1-F12, Shift, Ctrl e Alt+letra funcionam; Ctrl+P envia o Print Screen,
que traz a tela inteira para cá. O texto que o DOS escreve também aparece aqui, mas
programas de tela cheia (EDIT, QBASIC) só se veem no HDMI. Alt sozinho e outras
combinações: use tools/janela.py.
"""
import argparse
import codecs
import os
import select
import sys
import termios
import time
import tty

import placa
import teclas

RITMO = 0.004       # s por código: a placa entrega um a cada 3 ms


def envia(fd, codigos):
    for c in codigos:
        os.write(fd, teclas.bytes_de((c,)))
        time.sleep(RITMO)


def digita(fd, texto):
    """Envia as teclas; se for texto colado, devagar: o buffer do DOS só guarda 15."""
    lista = teclas.do_terminal(texto)
    for t in lista:
        envia(fd, t)
        if len(lista) > 1:
            time.sleep(0.3 if t == teclas.texto("\r") else 0.03)


def interativo(fd):
    ent = sys.stdin.fileno()
    antes = termios.tcgetattr(ent)
    utf8 = codecs.getincrementaldecoder("utf-8")("ignore")
    print("Conectado; a tela do DOS está no HDMI. Ctrl+P traz a tela para cá; Ctrl+] sai.", flush=True)
    try:
        tty.setraw(ent)
        while True:
            for f in select.select([ent, fd], [], [])[0]:
                dados = os.read(f, 4096)
                if f == fd:
                    sys.stdout.write(dados.decode("cp437"))
                    sys.stdout.flush()
                    continue
                if not dados or b"\x1d" in dados:
                    return
                for i, parte in enumerate(utf8.decode(dados).split("\x10")):    # Ctrl+P
                    if i:
                        envia(fd, teclas.toque(teclas.NOMES["print"]))
                    digita(fd, parte)
    finally:
        termios.tcsetattr(ent, termios.TCSADRAIN, antes)
        print("\r\nFim.")


def automatico(fd, texto, ate, segundos):
    fim, visto = time.monotonic() + segundos, b""

    def ouve(quieto, alvo=None):
        """Lê até 'alvo' aparecer ou, sem alvo, até 'quieto' s de silêncio."""
        nonlocal visto
        ini = len(visto)
        while time.monotonic() < fim:
            if not select.select([fd], [], [], quieto)[0]:
                if alvo is None:
                    return
                continue
            d = os.read(fd, 4096)
            visto += d
            sys.stdout.write(d.decode("cp437"))
            sys.stdout.flush()
            if alvo is not None and alvo in visto[ini:]:
                return

    envia(fd, teclas.texto("\r"))
    ouve(0.2, b">")
    if b">" not in visto:
        sys.exit("\nERRO: o DOS não respondeu com o prompt")
    ouve(0.5)
    ini = len(visto)
    digita(fd, texto.encode("latin-1", "backslashreplace").decode("unicode_escape"))
    alvo = ate.encode("cp437") if ate else None
    ouve(1.5, alvo)
    if alvo:
        ouve(0.7)
    print()
    if alvo and alvo not in visto[ini:]:
        sys.exit(f"ERRO: '{ate}' não apareceu")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("porta", nargs="?")
    ap.add_argument("--digita")
    ap.add_argument("--ate")
    ap.add_argument("--segundos", type=float, default=30)
    a = ap.parse_args()
    fd = placa.abre(a.porta or placa.procura_porta(), termios.B115200)
    try:
        if a.digita is None:
            interativo(fd)
        else:
            automatico(fd, a.digita, a.ate, a.segundos)
    except OSError as e:
        sys.exit(f"\nPerdi a conexão com a placa: {e.strerror}")


if __name__ == "__main__":
    main()
