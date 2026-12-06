#!/usr/bin/env bash
# Serve one Radiance config on both R9700s.
#
#   radiance/run.sh flashnext        # Qwen3.8-Flash-Next IQR-V4
#   radiance/run.sh flashnext-unc    # the same model, abliterated (refusals removed)
#   radiance/run.sh ds41             # DeepSeek-V4.1-Flash
#   radiance/run.sh stop
# (radiance/start-qwen.sh, start-qwen-uncensored.sh, start-deepseek.sh and stop.sh wrap these.)
#
# Needs `iommu=pt` on the kernel command line (otherwise the IOMMU blocks the cards'
# peer-to-peer writes: "DMAR: [DMA Write NO_PASID] ... fault reason 0x71").
# Env: RADIANCE_MODELS (default ~/models/rad), RADIANCE_IMAGE, RADIANCE_TUNE_HOME, and
# RADIANCE_SRC (an optional radiance checkout; its data/ is mounted at /radiance-data if present).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
NAME=radiance-r9700
IMAGE="${RADIANCE_IMAGE:-stilldeadcode/radiance:2.5.0}"
MODELS="${RADIANCE_MODELS:-$HOME/models/rad}"
SRC="${RADIANCE_SRC:-$HOME/development/radiance}"
KEYFILE="$HOME/.config/radiance/api-key"
# Kernel tune cache written by radiance/tune.sh (tune/<machine>.tune); searched before the image's own home.
TUNEHOME="${RADIANCE_TUNE_HOME:-$MODELS/radiance-home}"

case "${1:-}" in
  stop) docker rm -f "$NAME" >/dev/null 2>&1 && echo stopped; exit 0 ;;
  flashnext|flashnext-unc|ds41) CFG="$HERE/$1.radiance.yaml" ;;
  *) echo "usage: $0 flashnext|flashnext-unc|ds41|stop" >&2; exit 1 ;;
esac

grep -qw 'iommu=pt' /proc/cmdline || echo "warning: iommu=pt is not on the kernel command line" >&2

if [ ! -s "$KEYFILE" ]; then
  mkdir -p "$(dirname "$KEYFILE")"; umask 077; openssl rand -hex 32 > "$KEYFILE"
fi

mkdir -p "$TUNEHOME"
EXTRA=()
[ -d "$SRC/data" ] && EXTRA+=(-v "$SRC/data":/radiance-data:ro)

docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" --init --network host \
  --user "$(id -u):$(id -g)" \
  --device /dev/kfd --device /dev/dri \
  --group-add "$(getent group render | cut -d: -f3)" --group-add "$(getent group video | cut -d: -f3)" \
  --security-opt seccomp=unconfined --ulimit memlock=-1 \
  -e RADIANCE_API_KEY="$(cat "$KEYFILE")" \
  -v "$MODELS":/models:ro "${EXTRA[@]}" \
  -v "$TUNEHOME":/radiance-home:ro -e RADIANCE_HOME=/radiance-home:/opt/radiance/share/radiance \
  -v "$CFG":/etc/radiance/radiance.yaml:ro \
  "$IMAGE" --config /etc/radiance/radiance.yaml
echo "started $NAME with $(basename "$CFG"); follow: docker logs -f $NAME"
echo "API key: $KEYFILE"
