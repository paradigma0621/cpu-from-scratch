#!/usr/bin/env python3
"""Converte programa/fonte.txt em assembly Hack que copia os desenhos para a RAM.

Uso: fonte2asm.py fonte.txt > fonte.asm

A ROM do Hack só pode ser lida como instrução; por isso cada palavra da tabela
vira "@valor / D=A / @endereço / M=D".
"""
import sys

BASE, PRIMEIRA, ULTIMA = 1024, 32, 133


def le_fonte(caminho):
    """Devolve {código da tecla: [8 linhas de 8 caracteres '#' ou '.']}."""
    fonte, atual = {}, None
    for num, linha in enumerate(open(caminho, encoding="utf-8"), 1):
        linha = linha.rstrip()
        if not linha or linha.startswith(";"):
            continue
        if linha.startswith("="):
            atual = int(linha.split()[1])
            if not PRIMEIRA <= atual <= ULTIMA or atual in fonte:
                sys.exit(f"{caminho}:{num}: código {atual} repetido ou fora de {PRIMEIRA}..{ULTIMA}")
            fonte[atual] = []
        elif atual is None or len(linha) != 8 or set(linha) - set("#."):
            sys.exit(f"{caminho}:{num}: esperava 8 caracteres '#' ou '.'")
        else:
            fonte[atual].append(linha)
    for codigo, linhas in fonte.items():
        if len(linhas) != 8:
            sys.exit(f"{caminho}: o desenho da tecla {codigo} tem {len(linhas)} linhas, e não 8")
    return fonte


def main():
    fonte = le_fonte(sys.argv[1])
    print("(CARREGA_FONTE)")
    for codigo in range(PRIMEIRA, ULTIMA + 1):
        linhas = fonte.get(codigo, ["." * 8] * 8)
        for i in range(4):
            bits = linhas[2 * i] + linhas[2 * i + 1]
            valor = sum(1 << b for b, c in enumerate(bits) if c == "#")
            if valor < 0x8000:
                print(f"    @{valor}\n    D=A")
            else:                       # @ só aceita 15 bits: carrega o complemento
                print(f"    @{valor ^ 0xFFFF}\n    D=!A")
            print(f"    @{BASE + 4 * (codigo - PRIMEIRA) + i}\n    M=D")
    print("    @FONTE_OK\n    0;JMP")


if __name__ == "__main__":
    main()
