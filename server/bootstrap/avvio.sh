#!/usr/bin/env bash
# Avvio delle due chat senza registrazione prematura né riaddestramento.
set -euo pipefail
export SURREXI_DUALE=1
base=https://aehtra.giveme1m.it/bootstrap-duale/v1
mkdir -p /workspace/aehtra/script
cd /workspace/aehtra/script
for f in aehtra_server.py aehtra_adattatore.py surrexi2_proxy_vision.py surrexi2_avvio.sh qwen4-files.tsv voce_avvia.sh aehtra_voce.py; do
  curl -fsSL --retry 5 --connect-timeout 20 "$base/$f" -o "$f.tmp"
  test -s "$f.tmp"
  mv "$f.tmp" "$f"
done
python3 -c 'import torch, fastapi, uvicorn, transformers, accelerate, bitsandbytes, peft, sentencepiece, PIL' 2>/dev/null ||
  python3 -m pip install fastapi uvicorn transformers accelerate bitsandbytes peft sentencepiece pillow
python3 aehtra_adattatore.py scarica
ADATTATORE=/workspace/aehtra/adattatori/affinity ADATTATORE_C=affinity python3 aehtra_adattatore.py scarica
if [[ ${AEHTRA_VOCE:-1} == 1 ]]; then bash voce_avvia.sh >>/workspace/aehtra/voce.log 2>&1 & fi
bash surrexi2_avvio.sh >>/workspace/aehtra/surrexi2.log 2>&1 &
exec python3 -m uvicorn aehtra_server:app --host 0.0.0.0 --port 8000
