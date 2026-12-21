# Cinematography, Spring Physics & Tactile Audio

## 1. Macro Camera Focus (`cinema` mode)

The "photographed Mac display" look comes from treating real 2× Retina UI like a physical OLED glass panel resting flat on an architectural studio surface (`y = 0`), filmed through a cinema prime:

- **No hardware bezels:** Float the rounded UI plane `0.006` units above the matte table with overhead directional key-light falloff and a soft contact shadow.
- **Physical rig parameters:** Control every shot via focal target `(fx, fz)`, camera distance `dist`, elevation (`elevDeg`), azimuth (`azimDeg`), subtle Dutch roll (`rollDeg`), focal length (`fovDeg`), and shallow DOF (`focusRange`, `maxBlur`).
- **48-tap golden-angle disc bokeh:** Per-pixel hash-jittered golden-angle sampling (`GOLDEN = 2.39996323`) weighted by bright specular highlights eliminates stipple rings and chromatic double-vision on sharp UI type.
- **Macro RGB subpixel phosphor texture:** Fade in `uSubpixelStrength` only on close-ups (`dist < 1.6`), anti-aliased via `fwidth()`.
- **Dual-radius optical halation + 35mm grain:** Subtle 11 px + 26 px halation blooms active UI accents without lifting obsidian blacks; `~0.020` analog grain prevents 8-bit gradient banding.
- **Sunlit gallery flash (`uDaylight`):** Sweeping gobo window-light shadows over a light-mode capture creates dramatic visual contrast against dark-mode shots.

### Exact UV-to-World Coordinate Math
If the flat plane has dimensions `PLANE_W = 4.0`, `PLANE_H = 2.50`, normalized UI coordinate `(u, v)` maps to world:
```text
x = (u - 0.5) * PLANE_W
z = (v - 0.5) * PLANE_H
```
Always compute macro `(fx, fz)` from real pixel coordinates so focal targets never drift out of frame.

## 2. Screen Studio Spring Zoom (`zoom` mode)

- **Critically-damped 2nd-order spring:** Integrate with 4 sub-steps per 60 Hz frame (`f = -omega² * (x - target) - 2 * omega * v`) for zero overshoot and liquid-smooth camera tracking (`omega = 5.4..6.0` for zooms, `9.0` for return-to-wide).
- **3× Retina oversampling:** Capturing at `3×` (e.g. `3120×1920` for a `1040×640` logical window) keeps every glyph above `1:1` native pixel density even at `1.56×` zoom.
- **Velocity-coupled cursor shutter blur:** Emit 3 trailing samples only when pointer velocity exceeds `9 px/frame` at 2K, keeping slow reads crisp and brisk glides silky.
- **Click compression:** Compress pointer scale (`1.0 → 0.89`) through a fast `omega = 28` spring on `down = 1` frames.
- **Native macOS traffic lights:** When capturing headless frameless windows, place window controls at macOS's exact titlebar inset: `cy = 26.0 pt`, `x = 25, 45, 65 pt`, `diameter = 12.0 pt`, with a `0.5 pt` dark rim.
- **Radial gradient dither trap:** In CoreGraphics, always pass `startRadius: 0` with `options: [.drawsBeforeStartLocation]` on soft backdrop orbs — a non-zero `startRadius` leaves a dark pinhole dot at the center. Add 1-LSB LCG dither to prevent H.264 banding.

## 3. Pure-White Isolated Component Loops (`isolated` mode)

- **4× Native Retina (`640×360` logical → `2560×1440` physical):** Zero upscaling blur, pure `#FFFFFF` (or `#000000`) edge-to-edge canvas, zero window chrome, zero captions.
- **0.15-second hook:** Begin with the interaction ready to fire immediately (`f = 9`, `0.15 s`) so the signature motion hits before a viewer's thumb moves in a social feed.
- **True cyclical loops over crossfades:** Return to the exact frame-0 UI and cursor state via real actions (e.g. action → `⌘Z` → re-select → return to rest), then verify `max_diff = 0` (`0` differing pixels between frame `0` and the last frame).

## 4. Close-Mic Hardware Foley (`audio` mode)

- Skip loud trailer music on short UI craft clips. Quiet room tone + frame-locked close-mic MacBook hardware sounds read dramatically more authentic on X:
  - **Force Touch press / release:** 175 Hz damped body + 1850 Hz click transient (`36 ms` press, `24 ms` lighter release).
  - **Scissor keystroke / Backspace / `⌘Z`:** Low keycap resonance (`150–220 Hz`) + crisp switch transient (`1680–2240 Hz`).
  - **Taptic alignment tap:** `18 ms` tight `210 Hz` pulse locked to the exact frame a visual counter ticks or a spring settles.
- Normalize overall peak to **`-15.0 dBFS`** so clicks feel intimate and never harsh on phone speakers.
