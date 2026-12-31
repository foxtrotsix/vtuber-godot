#!/usr/bin/env bash
# Rebuilds avatar/ from source/azila.glb. Only needed after changing the model or tools/*.py.
set -euo pipefail
cd "$(dirname "$0")/.."
for tool in blender uv; do command -v "$tool" >/dev/null || { echo "Butuh $tool."; exit 1; }; done
version=$(blender -b --factory-startup --python-expr 'import sys; print("PY", "%d.%d" % sys.version_info[:2])' 2>/dev/null | sed -n 's/^PY //p')
lib="$PWD/tools/.pylib"
[ -d "$lib/scipy" ] || uv pip install --python-version "$version" --only-binary :all: --target "$lib" numpy scipy pillow cattrs
work="$PWD/source/work"; out="$PWD/avatar"; mkdir -p "$work"
log="$work/build.log"; : > "$log"
step() {
	echo "- $1"
	PYTHONPATH="$lib" blender -b --factory-startup --python-use-system-env --python-exit-code 1 -P "tools/$1" -- "${@:2}" >> "$log" 2>&1 \
		|| { tail -20 "$log"; exit 1; }
}
step 01_prepare.py "$PWD/source/azila.glb" "$work"
echo "- 02_layers.py"
uv run --no-project --python "$version" python tools/02_layers.py "$work" "$out" "$lib"
step 03_face_mesh.py "$work" "$out"
step 04_rig.py "$work" "$out"
godot --headless --path . --import >> "$log" 2>&1
echo "Selesai. Log: source/work/build.log"
