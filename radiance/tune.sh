#!/usr/bin/env bash
# Run Radiance's kernel tuner (rad-tune) for one model on the R9700s. The server must be stopped
# (radiance/stop.sh). Results go to $RADIANCE_MODELS/radiance-home/tune/<machine>.tune, which
# radiance/run.sh mounts and loads at startup.
#
#   radiance/tune.sh flashnext   # Qwen3.8-Flash-Next
#   radiance/tune.sh ds41        # DeepSeek-V4.1-Flash
#
# Only the compute kernels are tuned (--op gemm_nt, row_topk). The all-reduce/all-gather
# kernels are tuned peer to peer, and peer writes between a CPU root port and the chipset's
# hang; add them once both cards sit on CPU lanes and p2p works.
set -euo pipefail
IMAGE="${RADIANCE_IMAGE:-stilldeadcode/radiance:2.5.0}"
MODELS="${RADIANCE_MODELS:-$HOME/models/rad}"
HOMEDIR="${RADIANCE_TUNE_HOME:-$MODELS/radiance-home}"
case "${1:-}" in
  flashnext) M=/models/flashnext/qwen3.8-next-flash-iqr-v4.rad; ARGS=(--kv-cache-dtype i8 --tp-wire wht6 --max-ctx 200000 --max-seqs 8) ;;
  ds41)      M=/models/ds41/ds41-iq2xxs-abl075-vision.rad;      ARGS=(--tp-wire exact --max-ctx 131072 --max-seqs 4) ;;
  *) echo "usage: $0 flashnext|ds41" >&2; exit 1 ;;
esac
docker ps -q -f name=radiance-r9700 | grep -q . && { echo "stop the server first: radiance/stop.sh" >&2; exit 1; }
mkdir -p "$HOMEDIR"
for op in gemm_nt row_topk; do
  docker run --rm --network host --user "$(id -u):$(id -g)" --device /dev/kfd --device /dev/dri \
    --group-add "$(getent group render | cut -d: -f3)" --group-add "$(getent group video | cut -d: -f3)" \
    --security-opt seccomp=unconfined --ulimit memlock=-1 \
    -v "$MODELS":/models:ro -v "$HOMEDIR":/radiance-home \
    --entrypoint /opt/radiance/bin/rad-tune "$IMAGE" \
    -m "$M" --home /radiance-home:/opt/radiance/share/radiance --tp 2 "${ARGS[@]}" --op "$op" \
    2>&1 | grep -v -E "^W kernel plugin|declines this machine"
done
