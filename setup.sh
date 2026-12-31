#!/usr/bin/env bash
# Installs the webcam tracker (Python 3.12 + MediaPipe) inside this folder only.
set -euo pipefail
for tool in uv curl; do command -v "$tool" >/dev/null || { echo "Butuh $tool. Pasang dulu, lalu ulangi."; exit 1; }; done
cd "$(dirname "$0")/tracker"
[ -x .venv/bin/python ] || uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python mediapipe==1.5.0
mkdir -p models
base=https://storage.googleapis.com/mediapipe-models
for m in face_landmarker/face_landmarker hand_landmarker/hand_landmarker pose_landmarker/pose_landmarker_full; do
	f="models/${m#*/}.task"
	[ -s "$f" ] || { curl -fL -o "$f.part" "$base/$m/float16/1/${m#*/}.task"; mv "$f.part" "$f"; }
done
echo "Siap. Jalankan: ./azila.sh"
