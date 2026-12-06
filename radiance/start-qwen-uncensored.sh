#!/usr/bin/env bash
# Start Radiance with the abliterated Qwen3.8-Flash-Next (radiance/flashnext-unc.radiance.yaml) on port 8000; stop with radiance/stop.sh.
exec "$(cd "$(dirname "$0")" && pwd)/run.sh" flashnext-unc
