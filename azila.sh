#!/usr/bin/env bash
# Runs Azila with the camera debug window. For streaming: ./azila.sh --no-debug
# Other options: --camera=1
set -euo pipefail
project="$(cd "$(dirname "$0")" && pwd)"
[ -s "$project/tracker/models/pose_landmarker_full.task" ] && [ -x "$project/tracker/.venv/bin/python" ] || "$project/setup.sh"
debug=(--debug)
args=()
for a in "$@"; do
	if [ "$a" = "--no-debug" ]; then debug=(); else args+=("$a"); fi
done
exec godot --path "$project" -- "${debug[@]}" "${args[@]}"
