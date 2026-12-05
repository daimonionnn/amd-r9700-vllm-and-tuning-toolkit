#!/usr/bin/env bash
# Stop the Radiance server started by radiance/run.sh (same as `radiance/run.sh stop`).
exec "$(cd "$(dirname "$0")" && pwd)/run.sh" stop
