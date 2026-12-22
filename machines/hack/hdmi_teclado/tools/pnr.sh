#!/bin/sh
# Place & route com várias sementes, até 4 ao mesmo tempo. Usa a primeira em que
# o clock de pixel (25,2 MHz) passa; se nenhuma passar, falha sem gerar nada.
# Uso: SEEDS=... DEVICE=... FAMILY=... pnr.sh <pasta de build> <arquivo.cst>
B=$1; CST=$2
rm -f "$B"/pnr.json "$B"/pnr_*.json "$B"/pnr_*.log "$B"/pnr_*.rc

roda() {
    nextpnr-himbaechel --json "$B/synth.json" --write "$B/pnr_$1.json" \
        --device "$DEVICE" --vopt family="$FAMILY" --vopt cst="$CST" \
        --freq 25.2 --seed "$1" > "$B/pnr_$1.log" 2>&1
    echo $? > "$B/pnr_$1.rc"
}

set -- $SEEDS
while [ $# -gt 0 ]; do
    lote=""
    while [ $# -gt 0 ] && [ "$(echo $lote | wc -w)" -lt 4 ]; do
        lote="$lote $1"; roda "$1" & shift
    done
    wait
    for s in $lote; do
        echo "   semente $s: $(grep 'Max frequency' "$B/pnr_$s.log" | tail -1 | sed "s/.*Max/Max/")"
        if ! grep -q 'Max frequency' "$B/pnr_$s.log"; then tail -20 "$B/pnr_$s.log"; exit 1; fi
    done
    for s in $lote; do
        if [ "$(cat "$B/pnr_$s.rc")" = 0 ]; then
            mv "$B/pnr_$s.json" "$B/pnr.json"
            cp "$B/pnr_$s.log" "$B/nextpnr.log"
            rm -f "$B"/pnr_*.json
            echo "   usando a semente $s"
            grep -E '^Info:\s+(LUT4|DFF|ALU|BSRAM|IOB|rPLL|OSER10|CLKDIV):' "$B/nextpnr.log" | sed 's/Info: */   /'
            exit 0
        fi
    done
done
echo "Nenhuma semente atingiu 25,2 MHz: bitstream NAO gerado."
exit 1
