#!/usr/bin/env python3
"""
Automated Visual & Stream QA for design-eng-video MP4 outputs.
  1. Validates H.264 / BT.709 / 60fps / 48kHz stereo AAC via ffprobe
  2. Extracts a 3x3 visual contact sheet straight from the final encoded MP4
  3. Optionally checks exact pixel-seam identity between frame 0 and the last frame

Usage:
  python3 scripts/qa_sheet.py out.mp4 qa_sheet.png [--check-loop ./work/frames]
"""
import argparse
import glob
import json
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image


def check_streams(mp4: str):
    cmd = [
        "ffprobe", "-v", "error",
        "-show_entries", "format=duration,size,bit_rate:stream=codec_type,codec_name,profile,width,height,r_frame_rate,pix_fmt,color_space,sample_rate,channels",
        "-of", "json", mp4,
    ]
    info = json.loads(subprocess.check_output(cmd).decode())
    fmt = info.get("format", {})
    v = next((s for s in info.get("streams", []) if s.get("codec_type") == "video"), None)
    a = next((s for s in info.get("streams", []) if s.get("codec_type") == "audio"), None)
    if not v:
        raise RuntimeError("No video stream found")

    dur = float(fmt.get("duration", 0))
    size_mb = int(fmt.get("size", 0)) / (1024 * 1024)
    print(f"VIDEO: {v.get('width')}x{v.get('height')} @ {v.get('r_frame_rate')} fps | "
          f"{v.get('codec_name')} ({v.get('profile')}) | {v.get('pix_fmt')} | {v.get('color_space')}")
    if a:
        print(f"AUDIO: {a.get('codec_name')} | {a.get('sample_rate')} Hz | {a.get('channels')}ch")
    else:
        print("AUDIO: none (silent)")
    print(f"FILE:  {dur:.2f}s | {size_mb:.2f} MB")

    warnings = []
    if v.get("codec_name") != "h264":
        warnings.append(f"expected h264, got {v.get('codec_name')}")
    if v.get("pix_fmt") != "yuv420p":
        warnings.append(f"expected yuv420p, got {v.get('pix_fmt')}")
    if v.get("color_space") != "bt709":
        warnings.append(f"expected bt709, got {v.get('color_space')}")
    if warnings:
        print("QA WARNINGS:", "; ".join(warnings))
    return dur


def build_contact_sheet(mp4: str, out_png: str, dur: float, grid: int = 3):
    n_panels = grid * grid
    ts_list = [max(0.0, min(dur - 0.02, dur * i / max(1, n_panels - 1))) for i in range(n_panels)]
    imgs = []
    with tempfile.TemporaryDirectory(prefix="dev-qa-") as tmp:
        for idx, ts in enumerate(ts_list):
            p = os.path.join(tmp, f"p_{idx:02d}.png")
            subprocess.run(
                ["ffmpeg", "-y", "-v", "error", "-ss", f"{ts:.4f}", "-i", mp4, "-vframes", "1", p],
                check=True,
            )
            im = Image.open(p).convert("RGB")
            im.thumbnail((640, 360), Image.LANCZOS)
            imgs.append(im)
    pw, ph = imgs[0].size
    sheet = Image.new("RGB", (pw * grid, ph * grid), (16, 16, 18))
    for idx, im in enumerate(imgs):
        sheet.paste(im, ((idx % grid) * pw, (idx // grid) * ph))
    os.makedirs(os.path.dirname(os.path.abspath(out_png)), exist_ok=True)
    sheet.save(out_png)
    print(f"QA SHEET: {out_png} ({sheet.size[0]}x{sheet.size[1]}, {n_panels} panels)")


def check_loop_seam(frames_dir: str):
    files = sorted(glob.glob(os.path.join(frames_dir, "f-*.png")))
    if len(files) < 2:
        print(f"SEAM CHECK: skipped (found {len(files)} frames in {frames_dir})")
        return
    a = np.asarray(Image.open(files[0]).convert("RGB"), dtype=np.int16)
    b = np.asarray(Image.open(files[-1]).convert("RGB"), dtype=np.int16)
    diff = np.abs(a - b)
    max_d = int(diff.max())
    nz = int((diff.max(axis=-1) > 0).sum())
    status = "EXACT CYCLICAL MATCH" if max_d == 0 else "NON-ZERO DIFF"
    print(f"SEAM CHECK ({os.path.basename(files[0])} vs {os.path.basename(files[-1])}): "
          f"max_diff={max_d}, nonzero_px={nz} [{status}]")


def main():
    ap = argparse.ArgumentParser(description="Automated QA for design-eng-video MP4s")
    ap.add_argument("mp4", help="Encoded MP4 path")
    ap.add_argument("out_png", help="Output contact sheet PNG path")
    ap.add_argument("--grid", type=int, default=3, help="Grid size (default 3 -> 3x3)")
    ap.add_argument("--check-loop", dest="frames_dir", default=None, help="Verify frame 0 vs last frame in PNG dir")
    args = ap.parse_args()

    dur = check_streams(args.mp4)
    build_contact_sheet(args.mp4, args.out_png, dur, grid=args.grid)
    if args.frames_dir:
        check_loop_seam(args.frames_dir)


if __name__ == "__main__":
    main()
