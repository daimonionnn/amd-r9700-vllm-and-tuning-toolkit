#!/usr/bin/env bash
# Start Radiance with DeepSeek-V4.1-Flash IQ2_XXS vision (radiance/ds41.radiance.yaml) on port 8000; stop with radiance/stop.sh.
exec "$(cd "$(dirname "$0")" && pwd)/run.sh" ds41
