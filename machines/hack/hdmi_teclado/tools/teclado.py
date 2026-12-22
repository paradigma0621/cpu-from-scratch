#!/usr/bin/env python3
"""Envia as teclas digitadas neste terminal para o Tang Nano 9K, pela porta USB-C.

Uso: teclado.py [/dev/ttyUSBx]      (sem argumento, procura a placa)

Sai com Ctrl-C. A placa devolve cada byte (eco), e o "ok" confirma que chegou.
"""
import glob
import os
import select
import sys
import termios
import time
import tty

NOMES = {
    b"\r": "Enter -> tela preta", b"\n": "Enter -> tela preta",
    b"\x7f": "Backspace -> inverte", b"\x08": "Backspace -> inverte",
    b"\x1b": "Esc -> tela branca", b" ": "Espaço -> tela branca",
    b"\x1b[A": "seta cima", b"\x1b[B": "seta baixo",
    b"\x1b[C": "seta direita", b"\x1b[D": "seta esquerda",
    b"\x1bOP": "F1 -> xadrez", b"\x1bOQ": "F2 -> faixas horizontais",
    b"\x1bOR": "F3 -> faixas verticais", b"\x1bOS": "F4 -> moldura",
}


def le(caminho):
    try:
        with open(caminho) as f:
            return f.read().strip()
    except OSError:
        return ""


def procura_porta():
    """O conversor da placa (0403:6010) tem 2 interfaces: a 00 é o JTAG, a 01 é a UART."""
    for tty_dir in sorted(glob.glob("/sys/class/tty/ttyUSB*")):
        interface = os.path.dirname(os.path.realpath(tty_dir + "/device"))
        usb = os.path.dirname(interface)
        if (le(usb + "/idVendor"), le(usb + "/idProduct")) == ("0403", "6010") \
                and le(interface + "/bInterfaceNumber") == "01":
            return "/dev/" + os.path.basename(tty_dir)
    sys.exit("Não achei a placa. Confira o cabo USB-C (precisa ser de dados) e rode 'lsusb':\n"
             "deve aparecer 0403:6010. Se a porta for outra, passe-a como argumento.")


def abre_serial(porta):
    try:
        fd = os.open(porta, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    except OSError as e:
        sys.exit(f"Não consegui abrir {porta}: {e.strerror}. "
                 "(Permissão: seu usuário precisa estar no grupo dialout.)")
    a = termios.tcgetattr(fd)
    a[0] = a[1] = a[3] = 0                                      # sem tradução nem eco
    a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL         # 8N1
    a[4] = a[5] = termios.B115200
    a[6][termios.VMIN] = a[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, a)
    termios.tcflush(fd, termios.TCIOFLUSH)
    return fd


def separa(dados):
    """Divide os bytes lidos do terminal em teclas (as sequências ESC ficam inteiras)."""
    teclas = []
    while dados:
        n = 1
        if dados[:2] == b"\x1bO":
            n = 3
        elif dados[:2] == b"\x1b[":
            n = 2
            while n < len(dados) and not 0x40 <= dados[n] <= 0x7E:
                n += 1
            n += 1
        teclas.append(dados[:n])
        dados = dados[n:]
    return teclas


def espera_eco(fd, esperado, prazo=0.3):
    recebido, fim = b"", time.monotonic() + prazo
    while len(recebido) < len(esperado):
        resta = fim - time.monotonic()
        if resta <= 0 or not select.select([fd], [], [], resta)[0]:
            return False
        recebido += os.read(fd, 64)
    return recebido == esperado


def main():
    porta = sys.argv[1] if len(sys.argv) > 1 else procura_porta()
    fd = abre_serial(porta)
    print(f"Conectado em {porta}. Digite; Ctrl-C sai.")
    terminal = sys.stdin.fileno()
    antes = termios.tcgetattr(terminal)
    try:
        tty.setcbreak(terminal)
        while True:
            dados = os.read(terminal, 64)
            if not dados:
                break
            for tecla in separa(dados):
                if len(tecla) == 1 and tecla[0] >= 0x80:
                    continue                                    # acentos: fora do teclado Hack
                os.write(fd, tecla)
                nome = NOMES.get(tecla) or (tecla.decode() if tecla.isascii() and tecla.decode().isprintable()
                                            else repr(tecla))
                eco = "ok" if espera_eco(fd, tecla) else "SEM RESPOSTA da placa (o bitstream está gravado?)"
                print(f"  {nome:28} {eco}", flush=True)
    except KeyboardInterrupt:
        pass
    except OSError as e:
        print(f"Perdi a conexão com {porta}: {e.strerror}")
    finally:
        termios.tcsetattr(terminal, termios.TCSADRAIN, antes)
        os.close(fd)


if __name__ == "__main__":
    main()
