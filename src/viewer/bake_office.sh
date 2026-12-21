#!/usr/bin/env bash
# Rebuild or check the computer artwork only. No image libraries are needed at runtime.
set -euo pipefail
source_dir=$(cd "$(dirname "$0")" && pwd)
script="$source_dir/../../tools/standalone/art/hud.py"
if command -v uv >/dev/null; then
    exec uv run --script "$script" --only office "$@"
fi
exec python3 "$script" --only office "$@"
