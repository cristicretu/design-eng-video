#!/usr/bin/env bash
# Convert any QuickTime .mov / .mp4 screen recording into a crisp 60fps PNG sequence
# + starter events.json ready for design-eng-video (cinema, zoom, or isolated mode).
#
# Usage:
#   ./scripts/ingest.sh recording.mov ./work [fps] [logical_scale]
# Example:
#   ./scripts/ingest.sh demo.mov ./work 60 2

set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "Usage: $0 <input.mov|input.mp4> <out_dir> [fps=60] [scale=2]" >&2
  exit 2
fi

INPUT="$1"
OUT_DIR="${2%/}"
FPS="${3:-60}"
SCALE="${4:-2}"

mkdir -p "$OUT_DIR/frames"
rm -f "$OUT_DIR"/frames/f-*.png

ffmpeg -y -loglevel error -i "$INPUT" \
  -vf "fps=${FPS}" -start_number 0 \
  "$OUT_DIR/frames/f-%04d.png"

COUNT=$(ls -1 "$OUT_DIR"/frames/f-*.png | wc -l | tr -d ' ')
if [ "$COUNT" -eq 0 ]; then
  echo "Error: no frames extracted from $INPUT" >&2
  exit 1
fi

DIMS=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$OUT_DIR/frames/f-0000.png")
PX_W="${DIMS%x*}"
PX_H="${DIMS#*x}"

python3 - "$OUT_DIR/events.json" "$PX_W" "$PX_H" "$SCALE" "$COUNT" <<'PY'
import json, sys
out_path, px_w, px_h, scale, count = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), float(sys.argv[4]), int(sys.argv[5])
w, h = round(px_w / scale, 1), round(px_h / scale, 1)
data = {
    "w": w,
    "h": h,
    "total": count,
    "backdrop": "dark",
    "traffic_lights": False,
    "draw_cursor": False,
    "loop_fade": 0,
    "zoom_keyframes": [
        {"frame": 0, "scale": 1.0, "fx": 1280.0, "fy": 720.0, "omega": 6.0},
        {"frame": min(30, max(0, count - 1)), "scale": 1.48, "fx": 1280.0, "fy": 760.0, "omega": 5.6},
        {"frame": max(0, count - 45), "scale": 1.0, "fx": 1280.0, "fy": 720.0, "omega": 8.5}
    ],
    "clicks": [],
    "releases": [],
    "keys": [],
    "undos": [],
    "lands": [],
    "frames": [[round(w * 0.5, 1), round(h * 0.5, 1), 0] for _ in range(count)]
}
with open(out_path, "w") as f:
    json.dump(data, f, indent=2)
print(f"Ingested {count} frames ({px_w}x{px_h} px -> {w}x{h} logical) into {out_path}")
PY
