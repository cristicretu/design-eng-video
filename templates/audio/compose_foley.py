#!/usr/bin/env python3
"""
Procedural close-mic MacBook hardware foley for design-eng-video clips.
Reads interaction frame timestamps from events.json and synthesizes a clean
48 kHz stereo WAV normalized to -15.0 dBFS peak (zero stock music).

Supported event arrays in events.json:
  - clicks:   Force Touch trackpad press
  - releases: Force Touch trackpad release
  - keys:     Backspace / Return / primary keycap press
  - undos:    Lighter scissor-switch chord (e.g. Cmd+Z)
  - taps:     iPhone glass finger tap (mobile mode)
  - swipes:   Soft finger-on-glass slide transient (mobile mode)
  - lands:    Crisp single Taptic alignment tap (counter tick / spring settle)

Usage:
  python3 templates/audio/compose_foley.py ./work/events.json ./work/audio.wav [--peak-db -15.0]
"""
import argparse
import json
import math
import os
import wave
import numpy as np

SR = 48000
FPS = 60.0


def soft_lp(x: np.ndarray, cutoff_hz: float) -> np.ndarray:
    rc = 1.0 / (2.0 * math.pi * cutoff_hz)
    dt = 1.0 / SR
    a = dt / (rc + dt)
    out = np.empty_like(x)
    y = 0.0
    for i in range(len(x)):
        y += a * (x[i] - y)
        out[i] = y
    return out


def synth_force_press(rng: np.random.Generator, amp: float = 0.52) -> np.ndarray:
    n = int(0.036 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    body = np.sin(2 * math.pi * 175.0 * t * np.exp(-t * 28.0)) * np.exp(-t * 140.0)
    click = np.sin(2 * math.pi * 1850.0 * t) * np.exp(-t * 480.0) * 0.45
    noise = soft_lp(rng.standard_normal(n), 3200.0) * np.exp(-t * 360.0) * 0.25
    env = np.minimum(1.0, t / 0.0005)
    return (body * 0.72 + click + noise) * env * amp


def synth_force_release(rng: np.random.Generator, amp: float = 0.28) -> np.ndarray:
    n = int(0.024 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    body = np.sin(2 * math.pi * 260.0 * t) * np.exp(-t * 210.0) * 0.42
    click = np.sin(2 * math.pi * 2750.0 * t) * np.exp(-t * 620.0) * 0.52
    noise = soft_lp(rng.standard_normal(n), 4200.0) * np.exp(-t * 520.0) * 0.20
    env = np.minimum(1.0, t / 0.0004)
    return (body + click + noise) * env * amp


def synth_key(rng: np.random.Generator, amp: float = 0.54) -> np.ndarray:
    n = int(0.044 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    body = np.sin(2 * math.pi * 150.0 * t) * np.exp(-t * 130.0) * 0.68
    cap = np.sin(2 * math.pi * 1680.0 * t) * np.exp(-t * 520.0) * 0.36
    noise = soft_lp(rng.standard_normal(n), 3400.0) * np.exp(-t * 400.0) * 0.28
    env = np.minimum(1.0, t / 0.00045)
    return (body + cap + noise) * env * amp


def synth_undo_key(rng: np.random.Generator, amp: float = 0.38) -> np.ndarray:
    n = int(0.030 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    body = np.sin(2 * math.pi * 220.0 * t) * np.exp(-t * 170.0) * 0.56
    cap = np.sin(2 * math.pi * 2240.0 * t) * np.exp(-t * 590.0) * 0.42
    noise = soft_lp(rng.standard_normal(n), 3900.0) * np.exp(-t * 480.0) * 0.24
    env = np.minimum(1.0, t / 0.0004)
    return (body + cap + noise) * env * amp


def synth_glass_tap(rng: np.random.Generator, amp: float = 0.44) -> np.ndarray:
    """Short intimate fingertip tap on iPhone glass."""
    n = int(0.022 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    body = np.sin(2 * math.pi * 240.0 * t * np.exp(-t * 35.0)) * np.exp(-t * 220.0) * 0.65
    glass = np.sin(2 * math.pi * 2400.0 * t) * np.exp(-t * 540.0) * 0.32
    noise = soft_lp(rng.standard_normal(n), 3600.0) * np.exp(-t * 480.0) * 0.18
    env = np.minimum(1.0, t / 0.00035)
    return (body + glass + noise) * env * amp


def synth_glass_swipe(rng: np.random.Generator, amp: float = 0.18) -> np.ndarray:
    """Whisper-soft fingertip glide across OLED glass."""
    n = int(0.110 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    env = np.sin(math.pi * (t / 0.110)) ** 1.4
    brush = soft_lp(rng.standard_normal(n), 2200.0) - soft_lp(rng.standard_normal(n), 600.0)
    return brush * env * amp


def synth_taptic_land(amp: float = 0.30) -> np.ndarray:
    n = int(0.018 * SR)
    t = np.arange(n, dtype=np.float64) / SR
    sig = (
        np.sin(2 * math.pi * 210.0 * t) * np.exp(-t * 260.0) * 0.72
        + np.sin(2 * math.pi * 1120.0 * t) * np.exp(-t * 620.0) * 0.28
    )
    env = np.minimum(1.0, t / 0.0003)
    return sig * env * amp


def add_stereo(buf: np.ndarray, mono: np.ndarray, frame: int, pan: float = 0.0):
    idx = int(round((frame / FPS) * SR))
    if idx < 0 or idx >= buf.shape[0]:
        return
    end = min(buf.shape[0], idx + len(mono))
    m = mono[: end - idx]
    l_gain = math.cos((pan + 1.0) * math.pi * 0.25)
    r_gain = math.sin((pan + 1.0) * math.pi * 0.25)
    buf[idx:end, 0] += m * l_gain
    buf[idx:end, 1] += m * r_gain


def main():
    ap = argparse.ArgumentParser(description="Synthesize close-mic MacBook hardware foley WAV")
    ap.add_argument("events_json")
    ap.add_argument("out_wav")
    ap.add_argument("--peak-db", type=float, default=-15.0)
    args = ap.parse_args()

    d = json.load(open(args.events_json))
    total = int(d["total"])
    n_samples = int(round((total / FPS) * SR))
    rng = np.random.default_rng(20261221)

    raw_l = soft_lp(rng.standard_normal(n_samples), 400.0)
    raw_r = soft_lp(rng.standard_normal(n_samples), 400.0)
    buf = np.stack([raw_l, raw_r], axis=1) * 0.0010

    for f in d.get("clicks", []):
        add_stereo(buf, synth_force_press(rng), int(f), 0.0)
    for f in d.get("releases", []):
        add_stereo(buf, synth_force_release(rng), int(f), 0.0)
    for f in d.get("keys", []):
        add_stereo(buf, synth_key(rng), int(f), 0.0)
    for f in d.get("undos", []):
        add_stereo(buf, synth_undo_key(rng), int(f), 0.0)
    for f in d.get("taps", []):
        add_stereo(buf, synth_glass_tap(rng), int(f), 0.0)
    for f in d.get("swipes", []):
        add_stereo(buf, synth_glass_swipe(rng), int(f), 0.0)
    for f in d.get("lands", []):
        add_stereo(buf, synth_taptic_land(), int(f), 0.0)

    fade = min(int(0.012 * SR), max(1, n_samples // 4))
    ramp = np.linspace(0.0, 1.0, fade)[:, None]
    buf[:fade] *= ramp
    buf[-fade:] *= ramp[::-1]

    peak = float(np.max(np.abs(buf)))
    target_peak = 10.0 ** (args.peak_db / 20.0)
    if peak > 1e-9:
        buf *= target_peak / peak

    pcm = np.clip(buf * 32767.0, -32768.0, 32767.0).astype(np.int16)
    os.makedirs(os.path.dirname(os.path.abspath(args.out_wav)), exist_ok=True)
    with wave.open(args.out_wav, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())
    print(f"Wrote {args.out_wav}: {total} frames ({total/FPS:.3f}s), peak={args.peak_db:.1f} dBFS")


if __name__ == "__main__":
    main()
