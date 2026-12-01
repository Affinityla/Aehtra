#!/bin/bash
# Addestramento a pezzi (1/12/2026): un file alla volta, ognuno provato e salvato sul server.
# Uso: bash lotto_pezzi.sh [aethra_01 aethra_02 ...]   (senza nomi: tutti i file tranne prova)
PRIV=/workspace/dati_privati; D=/workspace/aehtra/lotto
P=${*:-$(ls $PRIV/*.jsonl | xargs -n1 basename | sed 's/\.jsonl$//' | grep -v '^prova$' | sort)}
mkdir -p $D; rm -f $D/esito_prima.json
for x in $P; do PEZZO=$x bash /workspace/aehtra/script/lotto.sh || { echo "fermo al pezzo $x" >> /workspace/lotto_stato.txt; exit 1; }; done
