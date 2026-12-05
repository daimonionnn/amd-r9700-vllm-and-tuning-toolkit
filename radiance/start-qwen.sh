#!/usr/bin/env bash
# Start Radiance with Qwen3.8-Flash-Next IQR-V4 (radiance/flashnext.radiance.yaml) on port 8000; stop with radiance/stop.sh.
exec "$(cd "$(dirname "$0")" && pwd)/run.sh" flashnext
