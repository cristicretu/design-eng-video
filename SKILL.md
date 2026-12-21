---
name: design-eng-video
description: >-
  Turn any real web, macOS, or iOS app into studio-grade 60fps product shots for X
  without After Effects or cameras. Supports five modes: (1) Macro Camera Focus
  (WebGL2 48-tap bokeh DOF, rack focus, RGB subpixels, sunlit gobo light),
  (2) Spring Zoom (native Swift CoreGraphics 2K compositor with critically-damped
  Screen Studio zoom & cursor shutter blur), (3) Mobile iPhone & Touch Gestures
  (titanium iPhone hardware frame, vertical pan/zoom camera, frosted touch pucks
  for tap, swipe/drag, hold, and pinch-to-zoom), (4) Isolated Component Loop (4x
  Retina on pure white/black with verified 0-pixel cyclical seams), and (5) Hardware
  Foley (Force Touch clicks, scissor keys, glass taps, swipes, Taptic ticks). Use
  when making a launch video, mobile interaction demo, or design-engineering showcase.
---

# Design Engineering Video

Produce crisp, 60 fps, X-ready (`H.264 High`, `yuv420p`, `bt709` `tv` range, `+faststart`, `48 kHz` stereo AAC) product shots directly from your real app — zero After Effects, zero fake MacBook hardware bezels, zero stock trailer music, zero leaked personal data.

## Composable Shot Matrix (Mix Any Combination)

Every axis is configurable via `events.json` (Swift compositors) or `studio.html` (WebGL2 cinema):

| Axis | Supported Options |
| :--- | :--- |
| **Devices** (`device`) | `mac_window` (frameless + optional macOS traffic lights), `browser`, `iphone` (titanium 16 Pro w/ Dynamic Island + side buttons), `ipad` (landscape bezel), `none` (isolated component) |
| **Cursors & Touch** (`cursor_style` / `touch_style`) | `mac_arrow`, `mac_hand`, `ibeam`, `dot`, per-frame cursor switching (`[x, y, down, styleIdx]`), `touch` (`tap` ripple, `drag`/`swipe` frosted puck, `hold` radial arc, `pinch` dual pucks), `none` |
| **Backgrounds** (`backdrop`) | `white` (`#FFFFFF`), `paper` (`#F5F5F4`), `obsidian` (`#0B0C0E`), `studio_dark` (dithered ambient orbs), `studio_light`, `mesh` (editorial warm/cool gradient) |
| **Camera & Zoom** (`camera_mode`) | `fixed` (`1.0×` locked tripod), `spring_zoom` (critically-damped Screen Studio zoom), `follow_cursor` (smooth spring pointer tracking), `pan_device` (vertical/horizontal glide along an iPhone/iPad), `cinema_3d` (WebGL2 overhead macro, anamorphic track, rack focus, crane) |
| **Motion & Optics** (`motion_blur` / `camera_angle`) | `motion_blur: true/false` (180° velocity-coupled cursor & swipe trails), `camera_angle` (subtle dynamic roll/tilt or flat 0°), 48-tap golden-angle bokeh DOF, macro RGB subpixels, sweeping gobo window light, 35mm film grain |
| **Loops & Audio** | `loop_fade: 0` (`0`-pixel verified cyclical state machine) or `14..18` soft crossfade; close-mic MacBook (`Force Touch`, scissor keys, `⌘Z`) & iPhone (`glass tap`, `swipe`, `Taptic`) foley |

## Choose Your Renderer Template

Pick **one** mode per short X clip (4–14 s), or combine modes for a launch film:

| Mode | Best For | Renderer & Resolution | Template |
| :--- | :--- | :--- | :--- |
| **`cinema`** | Launch films, macro "camera pointed at a display" shots, rack-focus pulls, sunlit glass contrast | WebGL2 Three.js (`1920×1080`, 48-tap bokeh DOF, RGB subpixels, halation) | `templates/cinema/` |
| **`zoom`** | Desktop feature walkthroughs, Screen Studio-style auto-zoom demos | Native Swift CoreGraphics (`2560×1440`, critically-damped spring zoom + cursor motion blur, ~4 s render) | `templates/zoom/` |
| **`mobile`** | iOS app flows, swipe actions, bottom sheets, pinch-to-zoom, and touch micro-interactions (Family / Benji style) | Native Swift CoreGraphics (`2560×1440`, titanium iPhone frame, spring pan/zoom camera, multi-touch tap/drag/hold/pinch pucks) | `templates/mobile/` |
| **`isolated`** | Single-component craft loops on pure `#FFFFFF` or `#000000` | Native Swift CoreGraphics (`2560×1440` at native 4× Retina, 0-pixel cyclical seam) | `templates/isolated/` |
| **`audio`** | Quiet tactile hardware audio for any mode above | Procedural Python synth (Force Touch, scissor keys, glass taps, swipes, Taptic ticks, `-15 dBFS`) | `templates/audio/` |

## Non-Negotiable Craft & Anti-Slop Rules

1. **Real UI, clean fictional data:** Always capture the real app at 2×–4× Retina against an isolated demo state. Never leak real user data, paths, or notifications, and never build generic SaaS dashboard slop (`Deployments 4`, pulsing `Live` badges, purple aurora gradients, card inception).
2. **Zero HUD clutter on video frames:** Never stamp mode labels, monospace eyebrows, keycap pills, or floating callouts over your video. Let the UI and motion speak cleanly on their own.
3. **Oversample when zooming:** Capture at `3×` Retina for `zoom` and `mobile` (`393×852` → `1179×2556`) and `4×` for `isolated` so typography stays `>= 1:1` native crisp at peak zoom.
4. **Motivated camera & gesture physics:** Every camera pan (e.g. sliding down an iPhone from top-half swipe to bottom-half sheet confirmation) and every touch puck (`tap`, `drag`, `hold`, `pinch`) must track the actual UI interaction 1:1.
5. **Hook in the first 0.5 seconds + visual QA:** Start right on the signature motion (no black fade-in on frame 0), prefer true `0`-pixel cyclical loops, and always inspect the contact sheet (`scripts/qa_sheet.py`) before handoff.

## Prerequisites (macOS)

- `ffmpeg` and `ffprobe` (`brew install ffmpeg`)
- `swiftc` (Xcode Command Line Tools) for `zoom` and `isolated`
- `python3` + `numpy` + `pillow` (or `uv run --with numpy --with pillow python3 ...`) for `audio` and `qa_sheet.py`
- Google Chrome + Node.js 20+ (`npm install three`) only if using `cinema`

## Workflow

### Step 1: Capture or Ingest Real App Frames

Bring frames from **any** app into a clean `work/frames/f-0000.png .. f-NNNN.png` sequence + `work/events.json`:

- **From any QuickTime `.mov` / `.mp4` screen recording:**
  ```sh
  ./scripts/ingest.sh recording.mov ./work
  ```
- **From a localhost web app (2× Retina dark/light):**
  ```sh
  BASE_URL=http://127.0.0.1:3000 COLOR_SCHEME=dark node templates/cinema/capture_web.mjs
  ```
- **From a native desktop app:** Export deterministic 60 fps headless frames (`2×` for `cinema`, `3×` for `zoom`, `4×` for `isolated`) and write `events.json` with exact layout-engine cursor coordinates and interaction frames (`clicks`, `releases`, `keys`, `undos`, `lands`).

Inspect at least 2 raw frames before compositing to verify crisp text, zero truncation (`...`), and zero personal data.

### Step 2: Render Your Chosen Shot Mode

#### Mode A — Macro Camera Focus (`cinema`)
Read [references/cinematography.md](./references/cinematography.md), copy `templates/cinema/{studio.html,render.mjs}` into your build folder alongside `npm i three`, wire `getCaptureUrl(t)` to your PNG sequence, and run the fast 3-second preview first:
```sh
node render.mjs --preview
```
Inspect every PNG in `preview/` for focal-plane sharpness (make sure the hero text/shader sits inside the focal depth, not cropped or blurred), then run the resilient chunked 60 fps render:
```sh
node render.mjs
```

#### Mode B — Spring Zoom (`zoom`)
Edit `work/events.json` (see `templates/zoom/events.example.json`) with your `zoom_keyframes` (`[startFrame, scale, focusX, focusY, omega]`) and cursor `frames` (`[x, y, down]`), compile the native Swift compositor once (~1 s), and pipe raw BGRA straight into `ffmpeg`:
```sh
python3 templates/audio/compose_foley.py ./work/events.json ./work/audio.wav
swiftc -O templates/zoom/composite_zoom.swift -o ./work/composite_zoom -framework Cocoa -framework CoreGraphics
./work/composite_zoom ./work/frames ./work/events.json | ffmpeg -y \
  -f rawvideo -pix_fmt bgra -s 2560x1440 -r 60 -i pipe:0 \
  -i ./work/audio.wav \
  -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p \
  -profile:v high -level:v 5.1 \
  -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
  -c:a aac -b:a 192k -ar 48000 -ac 2 \
  -movflags +faststart \
  ./work/out-zoom.mp4
```

#### Mode C — Mobile iPhone & Multi-Touch Gestures (`mobile`)
Capture your mobile UI at `3×` Retina (`393×852` logical → `1179×2556` physical) and describe your camera pan (`cam_keyframes`) and touch path (`touches` with `kind`: `"tap"`, `"drag"`, `"hold"`, or `"pinch"` with `x2`/`y2`) in `events.json` (see `templates/mobile/events.example.json`):
```sh
python3 templates/audio/compose_foley.py ./work/events.json ./work/audio.wav
swiftc -O templates/mobile/composite_mobile.swift -o ./work/composite_mobile -framework Cocoa -framework CoreGraphics
./work/composite_mobile ./work/frames ./work/events.json | ffmpeg -y \
  -f rawvideo -pix_fmt bgra -s 2560x1440 -r 60 -i pipe:0 \
  -i ./work/audio.wav \
  -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p \
  -profile:v high -level:v 5.1 \
  -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
  -c:a aac -b:a 192k -ar 48000 -ac 2 \
  -movflags +faststart \
  ./work/out-mobile.mp4
```

#### Mode D — Isolated Component Loop (`isolated`)
Render your isolated component at native `4×` Retina (`640×360` logical → `2560×1440` physical) on pure `#FFFFFF` or `#000000` with zero chrome, then composite with exact cursor press physics:
```sh
python3 templates/audio/compose_foley.py ./work/events.json ./work/audio.wav
swiftc -O templates/isolated/composite_isolated.swift -o ./work/composite_isolated -framework Cocoa -framework CoreGraphics
./work/composite_isolated ./work/frames ./work/events.json --loop-fade 0 | ffmpeg -y \
  -f rawvideo -pix_fmt bgra -s 2560x1440 -r 60 -i pipe:0 \
  -i ./work/audio.wav \
  -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p \
  -profile:v high -level:v 5.1 \
  -color_primaries bt709 -color_trc bt709 -colorspace bt709 \
  -c:a aac -b:a 192k -ar 48000 -ac 2 \
  -movflags +faststart \
  ./work/out-isolated.mp4
```

### Step 3: Mandatory Visual & Stream QA

Run the automated QA checker on every final MP4 (see [references/qa-and-encoding.md](./references/qa-and-encoding.md)):
```sh
python3 scripts/qa_sheet.py ./work/out.mp4 ./work/qa_sheet.png --check-loop ./work/frames
```
Verify:
1. `ffprobe` reports `h264`, `yuv420p`, `bt709`, `60/1` fps, `48000 Hz` stereo AAC.
2. Every panel of `qa_sheet.png` is visually crisp — zero clipping, zero black frames, zero truncated hover text, aligned traffic lights (`cy = 26 pt`, `x = 25/45/65 pt`).
3. For cyclical loops, `max_diff=0` (`0` differing pixels between frame `0` and the last frame).
4. Reveal in Finder: `open -R ./work/out.mp4`.
