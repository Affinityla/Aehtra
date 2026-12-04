#!/usr/bin/env bash
# Da eseguire una volta su una nuova VM Thunder Ubuntu con GPU, prima dello snapshot.
set -euo pipefail
if ((EUID != 0)); then echo 'Esegui con sudo bash prepara-template.sh.' >&2; exit 1; fi
if [[ -e /var/lib/surrexi/runtime.json ]]; then
  echo 'Questa VM contiene già credenziali di inferenza. Prepara lo snapshot da una VM pulita.' >&2
  exit 1
fi
command -v systemctl >/dev/null
command -v nvidia-smi >/dev/null
nvidia-smi -L
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  ca-certificates curl python3-cryptography python3-venv build-essential cmake git
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
base=https://raw.githubusercontent.com/Cindrime/surrexi/325b36deb807e649027b0ca6bec338f0fbacd445/server/bootstrap
src=$(cd "$(dirname "$0")" && pwd)
cd "$work"
for file in thunder-init.py surrexi-thunder.service; do
  if [[ -f "$src/$file" ]]; then cp "$src/$file" "$file"; else curl -fsSL --retry 4 "$base/$file" -o "$file"; fi
done
sha256sum -c <<'HASH'
65cbbe67b01dce01672e683b2460050b69455ffa690d57ce7804d06d92458210  thunder-init.py
5e05d11934c1e032c43c7b01041361007e903f9b7ce57f51be07dcb75eb35cad  surrexi-thunder.service
HASH
/usr/bin/python3 -c 'from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey'
install -Dm644 thunder-init.py /opt/surrexi/thunder-init.py
install -Dm644 surrexi-thunder.service /etc/systemd/system/surrexi-thunder.service
systemctl daemon-reload
systemctl enable surrexi-thunder.service
systemctl is-enabled surrexi-thunder.service
echo 'Template predisposto. Ora crea lo snapshot privato surrexi-duale-v1 dalla console Thunder e attendi READY.'
