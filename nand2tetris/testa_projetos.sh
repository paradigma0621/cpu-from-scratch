#!/usr/bin/env bash
# Roda todos os testes (.tst) dos projetos de hardware do nand2tetris.
#
# Uso:
#   ./testa_projetos.sh          # testa os projetos 1 a 5
#   ./testa_projetos.sh 3 5      # testa só os projetos 3 e 5
#
# Projetos 1, 2, 3 e 5 usam o Hardware Simulator; o projeto 4 usa o CPU Emulator.

ROOT="$(cd "$(dirname "$0")" && pwd)"
TOOLS="$ROOT/tools"
PROJECTS="$ROOT/projects"

projetos=("$@")
[ ${#projetos[@]} -eq 0 ] && projetos=(1 2 3 4 5)

# Testes interativos (sem comparação automática) que devem ser ignorados
ignorar=("Fill.tst")

verde=$'\e[32m'; vermelho=$'\e[31m'; amarelo=$'\e[33m'; reset=$'\e[0m'
passou=0; falhou=0; falhas=()

for p in "${projetos[@]}"; do
    if [ "$p" = 4 ]; then simulador="$TOOLS/CPUEmulator.sh"
    else simulador="$TOOLS/HardwareSimulator.sh"; fi

    for dir in "$PROJECTS/$p" "$PROJECTS/$p"[_-]*; do
        [ -d "$dir" ] || continue
        echo "${amarelo}== ${dir#$PROJECTS/}${reset}"

        while IFS= read -r -d '' tst; do
            nome="$(basename "$tst")"
            [[ " ${ignorar[*]} " == *" $nome "* ]] && continue

            saida="$(bash "$simulador" "$tst" 2>&1)"
            rel="${tst#$PROJECTS/}"
            if grep -q "Comparison ended successfully" <<< "$saida"; then
                echo "  ${verde}OK${reset}    $rel"
                ((passou++))
            else
                echo "  ${vermelho}FALHA${reset} $rel"
                echo "        $(tail -n 1 <<< "$saida")"
                ((falhou++)); falhas+=("$rel")
            fi
        done < <(find "$dir" -name '*.tst' -print0 | sort -z)
    done
done

echo
echo "Resultado: ${verde}${passou} passaram${reset}, ${vermelho}${falhou} falharam${reset}"
for f in "${falhas[@]}"; do echo "  - $f"; done
[ "$falhou" -eq 0 ]
