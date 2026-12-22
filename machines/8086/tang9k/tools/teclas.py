"""Traduz teclas em códigos do teclado do PC/XT e estes em bytes para a placa.

Cada código (0-255; com o bit 7 = tecla solta) vai pela serial em dois bytes,
1000hhhh e 1001llll, que a placa separa do texto comum.
"""
SHIFT, CTRL, ALT = 0x2A, 0x1D, 0x38

_FILAS = [(0x02, "1234567890-=", "!@#$%^&*()_+"), (0x10, "qwertyuiop[]", "QWERTYUIOP{}"),
          (0x1E, "asdfghjkl;'`", "ASDFGHJKL:\"~"), (0x2B, "\\zxcvbnm,./", "|ZXCVBNM<>?")]
CARACTERES = {" ": (0x39, False), "\r": (0x1C, False), "\n": (0x1C, False), "\t": (0x0F, False),
              "\x1b": (0x01, False), "\x7f": (0x0E, False), "\x08": (0x0E, False)}
for _ini, _normal, _shift in _FILAS:
    for _i, _c in enumerate(_normal):
        CARACTERES[_c] = (_ini + _i, False)
    for _i, _c in enumerate(_shift):
        CARACTERES[_c] = (_ini + _i, True)

# teclas com nome -> códigos de "apertar" (E0 = bloco cinza)
NOMES = {"up": (0xE0, 0x48), "down": (0xE0, 0x50), "left": (0xE0, 0x4B), "right": (0xE0, 0x4D),
         "home": (0xE0, 0x47), "end": (0xE0, 0x4F), "pgup": (0xE0, 0x49), "pgdn": (0xE0, 0x51),
         "ins": (0xE0, 0x52), "del": (0xE0, 0x53), "print": (0xE0, 0x37), "alt": (ALT,),
         "f11": (0x57,), "f12": (0x58,), **{f"f{i}": (0x3A + i,) for i in range(1, 11)}}
_NUMERICO = {"0": 0x52, "1": 0x4F, "2": 0x50, "3": 0x51, "4": 0x4B, "5": 0x4C, "6": 0x4D,
             "7": 0x47, "8": 0x48, "9": 0x49}


def bytes_de(codigos):
    """Códigos de tecla -> bytes para a serial."""
    return bytes(b for c in codigos for b in (0x80 | c >> 4, 0x90 | c & 15))


def solta(codigos):
    """Os códigos de soltar a tecla que 'codigos' aperta."""
    return tuple(c if c == 0xE0 else c | 0x80 for c in codigos)


def toque(codigos, *mods):
    """Aperta e solta uma tecla com os modificadores."""
    return (*mods, *codigos, *solta(codigos), *(m | 0x80 for m in reversed(mods)))


def texto(c, *mods):
    """Os códigos que digitam o caractere 'c' (None se não houver como)."""
    if c in CARACTERES:
        cod, com_shift = CARACTERES[c]
        return toque((cod,), *([SHIFT] if com_shift and SHIFT not in mods else []), *mods)
    if len(c) == 1 and 1 <= ord(c) <= 26:                       # Ctrl+letra
        return toque((CARACTERES[chr(ord(c) + 96)][0],), CTRL)
    try:
        n = c.encode("cp437")[0]                                # acentos: Alt + número
    except (UnicodeEncodeError, IndexError):
        return None
    r = [ALT]
    for d in str(n):
        r += [_NUMERICO[d], _NUMERICO[d] | 0x80]
    return (*r, ALT | 0x80)


# ---- o que um terminal (xterm, GNOME Terminal, VS Code) envia --------------------------
_LETRA = {"A": "up", "B": "down", "C": "right", "D": "left", "H": "home", "F": "end",
          "P": "f1", "Q": "f2", "R": "f3", "S": "f4"}
_NUMERO = {1: "home", 2: "ins", 3: "del", 4: "end", 5: "pgup", 6: "pgdn", 15: "f5", 17: "f6", 18: "f7",
           19: "f8", 20: "f9", 21: "f10", 23: "f11", 24: "f12"}


def _mods(n):
    n -= 1
    return tuple(m for bit, m in ((1, SHIFT), (4, CTRL), (2, ALT)) if n & bit)


def do_terminal(s):
    """Texto lido do terminal -> lista de sequências de códigos, uma por tecla.

    's' deve vir de uma leitura só: um Esc sozinho é a tecla Esc; seguido de
    outra coisa, é uma tecla especial ou Alt.
    """
    r, i = [], 0
    while i < len(s):
        c = s[i]
        if c != "\x1b" or i + 1 == len(s):
            t = texto(c)
            i += 1
        elif s[i + 1] in "[O" and i + 2 < len(s):
            j = i + 2
            while j < len(s) and s[j] in "0123456789;":
                j += 1
            fim = s[j:j + 1]
            p = [int(x or 1) for x in s[i + 2:j].split(";")]
            nome = _NUMERO.get(p[0]) if fim == "~" else _LETRA.get(fim)
            mods = _mods(p[1]) if len(p) > 1 else ()
            t = toque(NOMES[nome], *mods) if nome else toque((0x0F,), SHIFT) if fim == "Z" else None
            i = j + 1
        else:
            t = texto(s[i + 1], ALT) if s[i + 1] in CARACTERES else None
            i += 2
        if t:
            r.append(t)
    return r
