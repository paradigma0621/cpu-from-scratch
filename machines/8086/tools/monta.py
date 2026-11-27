#!/usr/bin/env python3
"""Monta (.S) ou compila (.c) um programa 8086 e gera a ROM.

Uso: monta.py programa.S|programa.c [saida.bin]

O programa ocupa a ROM de 64 KB em F000:0000 (endereços físicos F0000-FFFFF).
Se o programa não definir o vetor de reset, monta.py coloca em F000:FFF0 um
"jmp far F000:0000".

  .S  GNU as do sistema; deve começar com '.code16' (e de preferência
      '.arch i8086', que faz o montador recusar instruções que o 8086 não tem).
  .c  gcc-ia16 (-march=i8086, modelo small) com sw/c/crt0.S e sw/c/rom.ld:
      código na ROM, dados e pilha na RAM (segmento 1000h). Ver sw/c/.

Saída: <programa>.bin, a imagem crua de 64 KB da ROM (byte i = endereço
físico F0000 + i). É o único formato da ROM: o Verilog (sim/prims/ROM32K.v) lê
o .bin direto e, para o simulador oficial, tools/rom_tst.py converte o .bin em
comandos "set ROM32K[i]" do .tst.
"""
import os
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
IA16 = os.path.abspath(os.path.join(ROOT, "..", "..", "..", "gcc-ia16", "usr", "bin"))
CRT = os.path.join(ROOT, "sw", "c")
CFLAGS = ["-march=i8086", "-mcmodel=small", "-Os", "-ffreestanding", "-fno-asynchronous-unwind-tables",
          "-Wall", "-Wextra", "-I", os.path.join(ROOT, "sw")]


def monta_asm(src, td):
    obj = os.path.join(td, "p.o")
    elf = os.path.join(td, "p.elf")
    binf = os.path.join(td, "p.bin")
    subprocess.run(["as", "--32", "-o", obj, src], check=True)
    subprocess.run(["ld", "-m", "elf_i386", "-Ttext=0", "-e", "0", "-o", elf, obj], check=True)
    subprocess.run(["objcopy", "-O", "binary", "-j", ".text", elf, binf], check=True)
    return open(binf, "rb").read()


def compila_c(src, td):
    gcc = os.path.join(IA16, "ia16-elf-gcc")
    if not os.path.exists(gcc):
        sys.exit("gcc-ia16 não encontrado em %s (ver RUNBOOK.md)" % IA16)
    elf = os.path.join(td, "p.elf")
    binf = os.path.join(td, "p.bin")
    r = subprocess.run([gcc] + CFLAGS + ["-nostdlib", "-T", os.path.join(CRT, "rom.ld"),
                       "-Wl,--no-check-sections", "-o", elf, os.path.join(CRT, "crt0.S"), src, "-lgcc"])
    if r.returncode:
        sys.exit(r.returncode)
    subprocess.run([os.path.join(IA16, "ia16-elf-objcopy"), "-O", "binary", elf, binf], check=True)
    nm = subprocess.run([os.path.join(IA16, "ia16-elf-nm"), elf], capture_output=True, text=True,
                        check=True).stdout
    sym = {l.split()[2]: int(l.split()[0], 16) for l in nm.splitlines() if len(l.split()) == 3}
    print("  dados na RAM: %d bytes de .rodata/.data, %d de .bss" %
          (sym["__data_end"] - sym["__data_start"], sym["__bss_end"] - sym["__bss_start"]))
    return open(binf, "rb").read()


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = sys.argv[1]
    base = os.path.splitext(src)[0]
    out = sys.argv[2] if len(sys.argv) > 2 else base + ".bin"
    with tempfile.TemporaryDirectory() as td:
        code = (compila_c if src.endswith(".c") else monta_asm)(src, td)
    if len(code) > 0x10000:
        sys.exit("programa maior que 64 KB")
    rom = bytearray(code) + bytearray(0x10000 - len(code))
    if len(code) <= 0xFFF0:
        rom[0xFFF0:0xFFF5] = bytes([0xEA, 0x00, 0x00, 0x00, 0xF0])   # jmp far F000:0000
    open(out, "wb").write(rom)
    print("%s: %d bytes na ROM -> %s" % (src, len(code), out))


if __name__ == "__main__":
    main()
