#!/usr/bin/env python3
"""Monta um programa 8086 (.S, GNU as) como .COM do DOS e, se pedido, copia para a imagem.

Uso: com.py programa.S [--saida PROG.COM] [--disco imagem.img]

Um .COM é a imagem crua do programa: o DOS o carrega em PSP:0100h, com
CS = DS = ES = SS = PSP, e salta para 0100h. Por isso o código é ligado a partir
de 0100h; .text, .rodata e .data ficam juntos, nessa ordem, e o .bss vem logo
depois (não ocupa o arquivo; o programa deve zerá-lo se precisar). Os rótulos
__bss_start e __bss_end marcam o .bss.

O fonte deve começar com '.code16' e '.arch i8086,nojumps' (o montador recusa
instruções que este 8086 não tem).

  --saida   nome do .COM (padrão: o do fonte, em maiúsculas, ao lado dele)
  --disco   copia o .COM para a raiz da imagem (mtools), substituindo o antigo
"""
import argparse
import os
import subprocess
import sys
import tempfile

LD_SCRIPT = """
OUTPUT_FORMAT("elf32-i386")
SECTIONS {
    . = 0x100;
    .com : { *(.text .text.*) *(.rodata .rodata.*) *(.data .data.*) }
    __bss_start = .;
    .bss (NOLOAD) : { *(.bss .bss.*) *(COMMON) }
    __bss_end = .;
    /DISCARD/ : { *(.note*) *(.comment) *(.eh_frame) }
}
"""
MAX_COM = 0xFF00 - 0x100   # o segmento tem 64 KB; o PSP e a pilha ocupam o resto


def monta(src, out):
    with tempfile.TemporaryDirectory() as td:
        obj = os.path.join(td, "p.o")
        elf = os.path.join(td, "p.elf")
        ld = os.path.join(td, "com.ld")
        open(ld, "w").write(LD_SCRIPT)
        subprocess.run(["as", "--32", "-o", obj, src], check=True)
        subprocess.run(["ld", "-m", "elf_i386", "--no-warn-rwx-segments", "-T", ld, "-e", "0x100",
                        "-o", elf, obj],
                       check=True)
        subprocess.run(["objcopy", "-O", "binary", "-j", ".com", elf, out], check=True)
        nm = subprocess.run(["nm", elf], capture_output=True, text=True, check=True).stdout
    sym = {l.split()[2]: int(l.split()[0], 16) for l in nm.splitlines() if len(l.split()) == 3}
    tam = os.path.getsize(out)
    if tam > MAX_COM:
        sys.exit("%s: %d bytes, maior que o máximo de um .COM (%d)" % (out, tam, MAX_COM))
    bss = sym.get("__bss_end", 0) - sym.get("__bss_start", 0)
    print("%s: %d bytes%s -> %s" % (src, tam, ", .bss de %d" % bss if bss else "", out))


def copia(out, disco):
    nome = os.path.basename(out).upper()
    base, ext = os.path.splitext(nome)
    if len(base) > 8 or len(ext) > 4:
        sys.exit("nome %s não cabe no 8.3 do DOS" % nome)
    r = subprocess.run(["mcopy", "-o", "-i", disco, out, "::" + nome],
                       capture_output=True, text=True)
    if r.returncode:
        sys.exit("mcopy falhou: %s" % (r.stderr.strip() or r.stdout.strip()))
    livre = subprocess.run(["mdir", "-i", disco, "::"], capture_output=True, text=True).stdout
    livre = [l.strip() for l in livre.splitlines() if "bytes free" in l]
    print("copiado para %s como %s%s" % (disco, nome, " (%s)" % livre[0] if livre else ""))


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("prog")
    ap.add_argument("--saida")
    ap.add_argument("--disco")
    a = ap.parse_args()
    out = a.saida or os.path.join(os.path.dirname(a.prog),
                                  os.path.splitext(os.path.basename(a.prog))[0].upper() + ".COM")
    if a.disco and not os.path.isfile(a.disco):
        sys.exit("imagem não encontrada: %s" % a.disco)
    monta(a.prog, out)
    if a.disco:
        copia(out, a.disco)


if __name__ == "__main__":
    main()
