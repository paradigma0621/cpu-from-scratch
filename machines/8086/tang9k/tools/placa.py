"""Acha e abre a porta serial do Tang Nano 9K."""
import glob
import os
import sys
import termios


def _le(caminho):
    try:
        with open(caminho) as f:
            return f.read().strip()
    except OSError:
        return ""


def procura_porta():
    """A UART é a interface 01 do conversor 0403:6010 da placa (a 00 é o JTAG)."""
    for t in sorted(glob.glob("/sys/class/tty/ttyUSB*")):
        interface = os.path.dirname(os.path.realpath(t + "/device"))
        usb = os.path.dirname(interface)
        if (_le(usb + "/idVendor"), _le(usb + "/idProduct")) == ("0403", "6010") \
                and _le(interface + "/bInterfaceNumber") == "01":
            return "/dev/" + os.path.basename(t)
    sys.exit("Não achei a placa (USB 0403:6010). O cabo é de dados?")


def abre(porta, velocidade):
    """Abre a porta em 8N1, sem tradução de bytes e sem bloquear."""
    try:
        fd = os.open(porta, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    except OSError as e:
        sys.exit(f"Não consegui abrir {porta}: {e.strerror}")
    a = termios.tcgetattr(fd)
    a[0] = a[1] = a[3] = 0
    a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
    a[4] = a[5] = velocidade
    a[6][termios.VMIN] = a[6][termios.VTIME] = 0
    termios.tcsetattr(fd, termios.TCSANOW, a)
    return fd
