#!/usr/bin/env python3
"""Teclado do 8088 da placa, numa janela: envia cada tecla ao apertar e ao soltar.

Uso: janela.py [/dev/ttyUSBx]

Enquanto a janela tem o foco, tudo o que se digita vai para o DOS da placa, com
Alt sozinho, Shift+setas, Ctrl+Alt+Del (botão) etc. As teclas valem pela posição
num teclado americano; letras acentuadas saem com Alt + número. O sistema guarda
algumas combinações para si (Alt+Tab, Alt+F4, Super): há botões para as que o DOS usa.
"""
import os
import queue
import sys
import termios
import threading
import time
import tkinter as tk

import placa
import teclas

ESPECIAIS = {"Return": (0x1C,), "KP_Enter": (0xE0, 0x1C), "BackSpace": (0x0E,), "Tab": (0x0F,),
             "ISO_Left_Tab": (0x0F,), "Escape": (0x01,), "space": (0x39,), "Shift_L": (0x2A,), "Shift_R": (0x36,),
             "Control_L": (0x1D,), "Control_R": (0xE0, 0x1D), "Alt_L": (0x38,), "Meta_L": (0x38,),
             "Caps_Lock": (0x3A,), "Num_Lock": (0x45,), "Scroll_Lock": (0x46,),
             "Up": "up", "Down": "down", "Left": "left", "Right": "right", "Home": "home", "End": "end",
             "Prior": "pgup", "Next": "pgdn", "Insert": "ins", "Delete": "del", "Print": "print",
             "KP_Divide": (0xE0, 0x35), "KP_Multiply": (0x37,), "KP_Subtract": (0x4A,), "KP_Add": (0x4E,),
             **{f"F{i}": f"f{i}" for i in range(1, 13)}}
for _n, (_a, _b) in enumerate([("0", "Insert"), ("1", "End"), ("2", "Down"), ("3", "Next"), ("4", "Left"),
                               ("5", "Begin"), ("6", "Right"), ("7", "Home"), ("8", "Up"), ("9", "Prior")]):
    ESPECIAIS["KP_" + _a] = ESPECIAIS["KP_" + _b] = (teclas._NUMERICO[str(_n)],)
ESPECIAIS["KP_Decimal"] = ESPECIAIS["KP_Delete"] = (0x53,)
MODIFICADORES = {"Shift_L", "Shift_R", "Control_L", "Control_R", "Alt_L", "Meta_L"}


class Janela:
    def __init__(self, fd):
        self.fd, self.fila, self.baixas, self.soltar = fd, queue.Queue(), {}, {}
        self.raiz = r = tk.Tk()
        r.title("Teclado do 8088")
        r.geometry("560x170")
        tk.Label(r, text="Com esta janela em foco, o teclado vai para o DOS da placa.",
                 font=("Sans", 12)).pack(pady=10)
        self.estado = tk.Label(r, text="", font=("Monospace", 11))
        self.estado.pack()
        linha = tk.Frame(r)
        linha.pack(pady=12)
        for nome, cod in [("Ctrl+Alt+Del", teclas.toque((0x53,), teclas.CTRL, teclas.ALT)),
                          ("Alt", teclas.toque((teclas.ALT,))),
                          ("Alt+F4", teclas.toque((0x3E,), teclas.ALT)),
                          ("Ctrl+Break", teclas.toque((0x46,), teclas.CTRL)),
                          ("Print Screen", teclas.toque(teclas.NOMES["print"]))]:
            tk.Button(linha, text=nome, takefocus=0, command=lambda c=cod: self.fila.put(c)).pack(side="left", padx=3)
        r.bind("<KeyPress>", self.aperta)
        r.bind("<KeyRelease>", self.solta)
        r.bind("<FocusOut>", lambda e: self.solta_tudo() if e.widget is r else None)
        threading.Thread(target=self.transmite, daemon=True).start()
        threading.Thread(target=self.recebe, daemon=True).start()

    def codigo(self, e):
        """Códigos da tecla; o caractere só serve para achar a tecla no teclado americano."""
        if e.keysym in ESPECIAIS:
            c = ESPECIAIS[e.keysym]
            return teclas.NOMES[c] if isinstance(c, str) else c
        for c in (e.char, chr(e.keysym_num) if e.keysym_num < 256 else ""):
            if c in teclas.CARACTERES:
                return (teclas.CARACTERES[c][0],)
        return None

    def aperta(self, e):
        espera = self.soltar.pop(e.keycode, None)       # o X11 repete soltando e apertando
        if espera:
            self.raiz.after_cancel(espera)
        c = self.codigo(e)
        shift = any(x in ((0x2A,), (0x36,)) for x in self.baixas.values())
        if e.keysym not in ESPECIAIS and e.char in teclas.CARACTERES and not e.char.isalpha() \
                and e.char.isprintable() and teclas.CARACTERES[e.char][1] != shift:
            # o caractere está noutra posição do teclado americano (ex.: ~ e ^ no ABNT2)
            cod, com = teclas.CARACTERES[e.char]
            self.fila.put(teclas.toque((cod,), teclas.SHIFT) if com
                          else (0xAA, 0xB6, *teclas.toque((cod,)), teclas.SHIFT))
        elif c:
            self.baixas[e.keycode] = c
            self.fila.put(c)
        elif e.char and (t := teclas.texto(e.char)):    # acentos
            self.fila.put(t)
        else:
            return "break"
        self.estado["text"] = e.keysym
        return "break"

    def solta(self, e):
        if e.keycode in self.baixas and e.keycode not in self.soltar:
            if e.keysym in MODIFICADORES:
                self.fila.put(teclas.solta(self.baixas.pop(e.keycode)))
            else:
                self.soltar[e.keycode] = self.raiz.after(8, self.solta_mesmo, e.keycode)
        return "break"

    def solta_mesmo(self, tecla):
        self.soltar.pop(tecla, None)
        if tecla in self.baixas:
            self.fila.put(teclas.solta(self.baixas.pop(tecla)))

    def solta_tudo(self):
        for c in self.baixas.values():
            self.fila.put(teclas.solta(c))
        self.baixas.clear()

    def transmite(self):
        while True:
            for c in self.fila.get():
                try:
                    os.write(self.fd, teclas.bytes_de((c,)))
                except OSError:
                    print("Perdi a conexão com a placa.", file=sys.stderr)
                    os._exit(1)
                time.sleep(0.004)

    def recebe(self):
        """O texto que o DOS escreve sai no terminal que abriu a janela."""
        while True:
            try:
                d = os.read(self.fd, 4096)
            except BlockingIOError:
                d = b""
            except OSError:
                return
            if d:
                sys.stdout.write(d.decode("cp437"))
                sys.stdout.flush()
            else:
                time.sleep(0.02)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
        sys.exit(__doc__)
    fd = placa.abre(sys.argv[1] if len(sys.argv) > 1 else placa.procura_porta(), termios.B115200)
    Janela(fd).raiz.mainloop()
