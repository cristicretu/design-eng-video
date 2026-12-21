# Rendering Gotchas & QA Gates

Every rule here comes from production bugs caught while shipping 60 fps product videos for X.

## 1. WebGL2 & Headless Chrome Gotchas (`cinema` mode)

- **Inverted textures (`ImageBitmap`):** Always pass `{ imageOrientation: 'flipY' }` to `createImageBitmap(blob, { imageOrientation: 'flipY' })` when loading PNGs into `THREE.Texture`.
- **LRU texture eviction:** Keep permanent textures (background windows, logos) outside any rolling frame-sequence cache, or they get `.close()`'d mid-render and turn black.
- **Chrome GPU compositor stalls:** Never render >400 frames in one headless Chrome process and never run >2 concurrent WebGL2 Chrome instances on one Mac GPU. Recycle Chrome every **240 frames** (`CONCURRENCY = 2`, 12 s per-frame CDP timeout, atomic `.part.mp4` rename for resume).
- **Avoid `Page.captureScreenshot` at 1440p+:** For `2560×1440` UI compositing, use the native Swift CoreGraphics compositors (`templates/zoom/` and `templates/isolated/`) — they pipe raw BGRA straight to `ffmpeg` at 60–80 fps with zero browser memory bloat.

## 2. Encoding for X / Twitter

X re-encodes uploads aggressively. Feed it clean BT.709 `tv`-range `yuv420p` H.264 High so blacks don't wash out and playback starts instantly:

```sh
-c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p \
-profile:v high -level:v 5.1 \
-color_primaries bt709 -color_trc bt709 -colorspace bt709 \
-c:a aac -b:a 192k -ar 48000 -ac 2 \
-movflags +faststart
```

If piping full-range JPEG frames from Chrome (`cinema` mode), convert range explicitly:
```text
-vf "scale=in_range=full:out_range=tv,format=yuv420p" -color_range tv
```

## 3. Audio Bit-Depth Trap

When layering SFX onto an existing WAV with `scipy.io.wavfile.read`, always inspect `raw.dtype`:
- `int16` → divide by `32768.0`
- `int32` (24-bit WAVs load as `int32` in `scipy`!) → divide by `2147483648.0`
- `float32` / `float64` → use directly

Always print peak dBFS before muxing (`-15 dBFS` for quiet hardware foley; `-1.0 dBFS` ceiling for music scores).

## 4. Mandatory Visual & Stream QA (`scripts/qa_sheet.py`)

Run before shipping any clip:

```sh
python3 scripts/qa_sheet.py ./work/out.mp4 ./work/qa_sheet.png --check-loop ./work/frames
```

Verify every item:
- `ffprobe` confirms target resolution (`2560×1440` or `1920×1080`), `60/1` fps, `h264`, `yuv420p`, `bt709`, `48000 Hz` stereo AAC.
- Contact sheet shows zero black frames, zero clipped edges, zero truncated hover titles (`...`), zero gradient pinhole dots, and crisp text at peak zoom.
- For cyclical loops: `max_diff=0, nonzero_px=0` between frame `0` and the final frame.
- **X posting note:** Attach the native MP4 directly in the main post; put GitHub / product URLs in the **first reply** to avoid outbound-link reach throttling.
