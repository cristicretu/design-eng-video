# design-eng-video

An open-source Agent Skill for turning real web or desktop apps into studio-grade 60 fps product shots — without cameras, After Effects, Screen Studio, or fake device mockups.

![design-eng-video shot modes](./preview.png)

Works with **Claude Code**, **Codex**, **Cursor**, **Antigravity**, and any tool supporting the Agent Skills (`SKILL.md`) format.

## Composable Controls

Mix and match any combination in `events.json` or prompt your agent directly:

| Axis | Options |
| :--- | :--- |
| **Devices** | `iphone` (titanium 16 Pro + Dynamic Island), `ipad`, `mac_window` (exact macOS traffic lights), `browser`, `none` (isolated component) |
| **Cursors & Touch** | `mac_arrow`, `mac_hand`, `ibeam`, `dot`, per-frame cursor swaps, iOS multi-touch (`tap` ripple, `drag`/`swipe` puck, `hold` ring, `pinch` dual pucks), `none` |
| **Backgrounds** | `white` (`#FFFFFF`), `paper` (`#F5F5F4`), `obsidian`, `studio_dark` (LCG-dithered), `studio_light`, `mesh` |
| **Camera & Zoom** | `fixed` (locked `1.0×`), `spring_zoom` (critically-damped auto-zoom), `follow_cursor`, `pan_device` (vertical iPhone glide), `cinema_3d` (macro bokeh, rack focus, crane, sunlit gobo) |
| **Optics & Motion** | `motion_blur` (`true`/`false` 180° cursor & swipe trails), `camera_angle` (flat `0°` or dynamic tilt), 48-tap bokeh DOF, macro RGB subpixels, gobo shadows, 35mm grain |
| **Audio & Loops** | Force Touch clicks, scissor keys, iPhone glass taps & swipes, Taptic ticks (`-15 dBFS`); `0`-pixel verified cyclical loops or crossfade tails |

## Five Shot Modes

1. **Macro Camera Focus (`cinema`)** — Three.js WebGL2 48-tap golden-angle optical bokeh DOF, rack-focus pulls, macro RGB subpixel phosphor reveal, halation, sunlit gobo light, and 35mm grain. Makes a flat capture look filmed on a 50mm prime pointed at a real display.
2. **Spring Zoom (`zoom`)** — Native Swift CoreGraphics 2K (`2560×1440`) 60 fps compositor with critically-damped Screen Studio-style auto-zoom, velocity-coupled cursor shutter blur, spring click compression, and subpixel-aligned macOS traffic lights. Renders 300 frames in ~4 seconds.
3. **Mobile iPhone & Touch Gestures (`mobile`)** — Machined titanium iPhone 16 Pro frame (or frameless card) on a clean gallery surface, critically-damped vertical camera pan/zoom along the phone, and frosted multi-touch indicators for **tap**, **swipe/drag**, **hold**, and **pinch-to-zoom**.
4. **Isolated Component Loop (`isolated`)** — Native 4× Retina floating component on pure `#FFFFFF` or `#000000`, zero window chrome, zero captions, with automated `0`-pixel-diff cyclical seam checks.
5. **Hardware Foley (`audio`)** — Procedural close-mic MacBook & iPhone audio (Force Touch clicks/releases, scissor keystrokes, Backspace, `⌘Z`, glass taps, finger swipes, Taptic ticks) synced to exact frame timestamps at `-15 dBFS` peak.

## Install

```sh
npx skills add cristicretu/design-eng-video
```

Or clone directly into your skills folder:

```sh
git clone https://github.com/cristicretu/design-eng-video ~/.agents/skills/design-eng-video
# Claude Code:
ln -s ~/.agents/skills/design-eng-video ~/.claude/skills/design-eng-video
```

## Requirements (macOS)

- `ffmpeg` and `ffprobe` (`brew install ffmpeg`)
- `swiftc` (Xcode Command Line Tools) for `zoom` and `isolated`
- `python3` with `numpy` and `pillow` (or `uv`) for `audio` and `qa_sheet.py`
- Google Chrome + Node.js 20+ (`npm i three`) only for `cinema` mode

## Quick Start

Ask your coding agent inside any web or Mac app repo:

> Use `design-eng-video` to turn `recording.mov` into a 6-second 2K 60fps `zoom` shot with spring auto-zoom on the main interaction, subtle trackpad clicks, and a visual QA sheet.

> Use `design-eng-video` (`cinema` mode) to film our localhost app with shallow macro bokeh focus and a rack-focus pull across the main panel.

> Use `design-eng-video` (`isolated` mode) to capture our `<Component>` at 4× Retina on pure white as a lossless cyclical loop with synced Taptic audio.

Or run the pipeline directly from a QuickTime screen recording:

```sh
./scripts/ingest.sh recording.mov ./work
python3 templates/audio/compose_foley.py ./work/events.json ./work/audio.wav
swiftc -O templates/zoom/composite_zoom.swift -o ./work/composite_zoom -framework Cocoa -framework CoreGraphics
./work/composite_zoom ./work/frames ./work/events.json | ffmpeg -y \
  -f rawvideo -pix_fmt bgra -s 2560x1440 -r 60 -i pipe:0 \
  -i ./work/audio.wav \
  -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p \
  -profile:v high -level:v 5.1 \
  -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
  -c:a aac -b:a 192k -ar 48000 -ac 2 -movflags +faststart \
  ./work/demo.mp4
python3 scripts/qa_sheet.py ./work/demo.mp4 ./work/qa.png
```

## Repository Layout

```text
design-eng-video/
├── SKILL.md                             # Agent instructions, craft rules, and QA gates
├── references/
│   ├── cinematography.md                # Camera rigs, focal math, bokeh, spring curves
│   └── qa-and-encoding.md               # X-safe BT.709 encoding, GPU chunking, audio & seam gotchas
├── scripts/
│   ├── ingest.sh                        # Convert any .mov/.mp4 recording into 60fps PNGs + events.json
│   └── qa_sheet.py                      # Automated ffprobe check, 3x3 contact sheet, 0-px loop check
└── templates/
    ├── cinema/                          # WebGL2 48-tap bokeh DOF studio + chunked Chrome renderer
    ├── zoom/                            # Native Swift 2K spring-zoom + cursor blur compositor
    ├── mobile/                          # Native Swift 2K iPhone hardware + tap/drag/hold/pinch compositor
    ├── isolated/                        # Native Swift 4x pure-white/black cyclical loop compositor
    └── audio/                           # Procedural close-mic MacBook & iPhone foley synth
```

## License

MIT
