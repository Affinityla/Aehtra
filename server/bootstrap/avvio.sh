#!/usr/bin/env bash
# Il supervisore vive fuori dal disco applicativo: può ripristinarlo prima dell'inferenza.
set -euo pipefail
export SURREXI_DUALE=1
base=https://aehtra.giveme1m.it/bootstrap-duale/v1
bin=/var/lib/surrexi/gestione
mkdir -p "$bin" /workspace
for f in archivio-agent.py inferenza.sh; do
  curl -fsSL --retry 5 --connect-timeout 20 "$base/$f" -o "$bin/$f.tmp"
  test -s "$bin/$f.tmp" && mv "$bin/$f.tmp" "$bin/$f"
done
if [[ ! -x "$bin/restic-0.18.1" ]]; then
  case "$(uname -m)" in
    x86_64) arch=amd64; sha=680838f19d67151adba227e1570cdd8af12c19cf1735783ed1ba928bc41f363d ;;
    aarch64) arch=arm64; sha=87f53fddde38764095e9c058a3b31834052c37e5826d2acf34e18923c006bd45 ;;
    *) exit 1 ;;
  esac
  curl -fsSL --retry 4 "https://github.com/restic/restic/releases/download/v0.18.1/restic_0.18.1_linux_$arch.bz2" -o "$bin/restic.bz2"
  printf '%s  %s\n' "$sha" "$bin/restic.bz2" | sha256sum -c -
  python3 -c 'import bz2,sys,shutil; a,b=sys.argv[1:]; shutil.copyfileobj(bz2.open(a,"rb"),open(b,"wb"))' "$bin/restic.bz2" "$bin/restic.tmp"
  chmod 700 "$bin/restic.tmp" && mv "$bin/restic.tmp" "$bin/restic-0.18.1"
fi
export SURREXI_RESTIC="$bin/restic-0.18.1"
export HF_HOME=/workspace/cache-huggingface
exec python3 "$bin/archivio-agent.py"
