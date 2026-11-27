#!/usr/bin/env python3
"""Monta um programa 8086 (.S, GNU as; ou .c, gcc-ia16) como .COM do DOS e, se pedido,
copia para a imagem.

Uso: com.py fonte.S|fonte.c [mais fontes...] [--saida PROG.COM] [--disco imagem.img]

Um .COM é a imagem crua do programa: o DOS o carrega em PSP:0100h, com
CS = DS = ES = SS = PSP, e salta para 0100h. Por isso o código é ligado a partir
de 0100h; .text, .rodata e .data ficam juntos, nessa ordem, e o .bss vem logo
depois (não ocupa o arquivo). Os rótulos __bss_start e __bss_end marcam o .bss.

  .S  sozinho: GNU as do sistema. Deve começar com '.code16' e
      '.arch i8086,nojumps' (o montador recusa instruções que este 8086 não tem).
  .c  gcc-ia16 (-march=i8086, modelo tiny, sem biblioteca C), junto com
      sw/dos/c/crt0.S, que zera o .bss, chama main() e sai com o valor dela.
      Vários fontes (.c e .S) são ligados juntos.

  --saida   nome do .COM (padrão: o do 1o fonte, em maiúsculas, ao lado dele)
  --disco   copia o .COM para a raiz da imagem (mtools), substituindo o antigo
"""
import argparse
import os
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
IA16 = os.path.abspath(os.path.join(ROOT, "..", "..", "..", "gcc-ia16", "usr", "bin"))
CRT0 = os.path.join(ROOT, "sw", "dos", "c", "crt0.S")
CFLAGS = ["-march=i8086", "-mcmodel=tiny", "-Os", "-ffreestanding",
          "-fno-asynchronous-unwind-tables", "-Wall", "-Wextra"]

LD_SCRIPT = """
OUTPUT_FORMAT("elf32-i386")
SECTIONS {
    . = 0x100;
    .com : { KEEP(*(.text.crt0)) *(.text .text.*) *(.rodata .rodata.*) *(.data .data.*) }
    __bss_start = .;
    .bss (NOLOAD) : { *(.bss .bss.*) *(COMMON) }
    __bss_end = .;
    /DISCARD/ : { *(.note*) *(.comment) *(.eh_frame*) }
}
"""
MAX_COM = 0xFF00 - 0x100   # o segmento tem 64 KB; o PSP e a pilha ocupam o resto
PILHA = 0x1000             # o que o programa em C precisa deixar livre para a pilha


def monta(fontes, out):
    com_c = any(f.endswith(".c") for f in fontes)
    with tempfile.TemporaryDirectory() as td:
        elf = os.path.join(td, "p.elf")
        ld = os.path.join(td, "com.ld")
        open(ld, "w").write(LD_SCRIPT)
        if com_c:
            gcc = os.path.join(IA16, "ia16-elf-gcc")
            if not os.path.exists(gcc):
                sys.exit("gcc-ia16 não encontrado em %s (ver RUNBOOK.md)" % IA16)
            r = subprocess.run([gcc] + CFLAGS + ["-nostdlib", "-Wl,--no-warn-rwx-segments", "-T", ld, "-o", elf, CRT0] +
                               fontes + ["-lgcc"])
            if r.returncode:
                sys.exit(r.returncode)
            objcopy = os.path.join(IA16, "ia16-elf-objcopy")
            nm = os.path.join(IA16, "ia16-elf-nm")
        else:
            objs = []
            for i, f in enumerate(fontes):
                objs.append(os.path.join(td, "p%d.o" % i))
                subprocess.run(["as", "--32", "-o", objs[-1], f], check=True)
            subprocess.run(["ld", "-m", "elf_i386", "--no-warn-rwx-segments", "-T", ld,
                            "-e", "0x100", "-o", elf] + objs, check=True)
            objcopy, nm = "objcopy", "nm"
        subprocess.run([objcopy, "-O", "binary", "-j", ".com", elf, out], check=True)
        simbolos = subprocess.run([nm, elf], capture_output=True, text=True, check=True).stdout
    sym = {l.split()[2]: int(l.split()[0], 16) for l in simbolos.splitlines()
           if len(l.split()) == 3}
    tam = os.path.getsize(out)
    if tam > MAX_COM:
        sys.exit("%s: %d bytes, maior que o máximo de um .COM (%d)" % (out, tam, MAX_COM))
    fim = sym.get("__bss_end", 0)
    bss = fim - sym.get("__bss_start", 0)
    if com_c and fim > 0x10000 - PILHA:
        sys.exit("%s: código + dados + .bss terminam em %04Xh; sobram menos de %d bytes "
                 "para a pilha" % (out, fim, PILHA))
    print("%s: %d bytes%s -> %s" % (" ".join(fontes), tam,
                                     ", .bss de %d (até %04Xh)" % (bss, fim) if bss else "", out))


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
    ap.add_argument("fontes", nargs="+")
    ap.add_argument("--saida")
    ap.add_argument("--disco")
    a = ap.parse_args()
    primeiro = a.fontes[0]
    out = a.saida or os.path.join(os.path.dirname(primeiro),
                                  os.path.splitext(os.path.basename(primeiro))[0].upper() + ".COM")
    if a.disco and not os.path.isfile(a.disco):
        sys.exit("imagem não encontrada: %s" % a.disco)
    monta(a.fontes, out)
    if a.disco:
        copia(out, a.disco)


if __name__ == "__main__":
    main()
