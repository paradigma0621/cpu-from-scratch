#!/usr/bin/env python3
"""Monta um programa 8086 (sintaxe GNU as / AT&T ou Intel) e gera a ROM.

Uso: monta.py programa.S [saida.hack]

O programa ocupa a ROM de 64 KB em F000:0000 (endereços físicos F0000-FFFFF)
e deve começar com '.code16' (e de preferência '.arch i8086', que faz o
montador recusar instruções que o 8086 não tem). Se o programa não definir o
vetor de reset, monta.py coloca em F000:FFF0 um "jmp far F000:0000".

Saídas: <programa>.bin (imagem de 64 KB) e <programa>.hack (32768 palavras
de 16 bits em binário, o formato do ROM32K do nand2tetris: palavra i =
byte 2i + 256 * byte 2i+1).
"""
import os
import subprocess
import sys
import tempfile


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = sys.argv[1]
    base = os.path.splitext(src)[0]
    out = sys.argv[2] if len(sys.argv) > 2 else base + ".hack"
    with tempfile.TemporaryDirectory() as td:
        obj = os.path.join(td, "p.o")
        elf = os.path.join(td, "p.elf")
        binf = os.path.join(td, "p.bin")
        subprocess.run(["as", "--32", "-o", obj, src], check=True)
        subprocess.run(["ld", "-m", "elf_i386", "-Ttext=0", "-e", "0", "-o", elf, obj], check=True)
        subprocess.run(["objcopy", "-O", "binary", "-j", ".text", elf, binf], check=True)
        code = open(binf, "rb").read()
    if len(code) > 0x10000:
        sys.exit("programa maior que 64 KB")
    rom = bytearray(code) + bytearray(0x10000 - len(code))
    if len(code) <= 0xFFF0:
        rom[0xFFF0:0xFFF5] = bytes([0xEA, 0x00, 0x00, 0x00, 0xF0])   # jmp far F000:0000
    open(base + ".bin", "wb").write(rom)
    with open(out, "w") as fh:
        for i in range(0, 0x10000, 2):
            fh.write("{:016b}\n".format(rom[i] | rom[i + 1] << 8))
    print("%s: %d bytes de código -> %s" % (src, len(code), out))


if __name__ == "__main__":
    main()
