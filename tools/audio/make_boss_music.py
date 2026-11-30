#!/usr/bin/env python3
"""Synthesise Grukk's loopable boss theme (a dark D-Phrygian war groove).

Stdlib only, deterministic (fixed seed), no downloads and no paid generation.
Run from the repo root:

    python3 tools/audio/make_boss_music.py [out.wav]

The output is a 60 s, 22.05 kHz, 16-bit mono WAV with a seamless equal-power
crossfade over the loop seam. The committed file is original work licensed
CC-BY-4.0 alongside the other generated audio (see assets/CREDITS.md). Godot
imports it with loop mode "forward" through its committed .import sidecar.
"""
from __future__ import annotations

import math
import random
import struct
import sys
import wave
from pathlib import Path

RATE = 22050
SECONDS = 60
BPM = 100.0
BEAT = 60.0 / BPM  # 0.6 s; a bar is 2.4 s, so the loop is exactly 25 bars.
BAR = BEAT * 4.0
SEAM = int(RATE * 0.4)  # 400 ms equal-power fold across the loop point
SEED = 604
OUT = Path("assets/audio/boss_loop.wav")

# D Phrygian (the flat second gives the theme its orcish, uneasy colour).
D1, D2, EB2, F2, A2, BB2 = 36.7081, 73.4162, 77.7817, 87.3071, 110.0, 116.5409
D3, F3, A3, C4, D4, EB4, F4 = 146.8324, 174.6141, 220.0, 261.6256, 293.6648, 311.1270, 349.2282

# Beat offset, length in beats, pitch. One entry per bar of a four-bar motif.
MOTIF: tuple[tuple[tuple[float, float, float], ...], ...] = (
    ((0.0, 1.0, D4), (1.0, 0.5, EB4), (1.5, 0.5, D4), (2.0, 1.5, F4)),
    ((0.0, 1.0, D4), (1.0, 0.5, C4), (1.5, 0.5, D4), (2.0, 1.5, A3)),
    ((0.0, 0.5, BB2 * 4), (0.5, 0.5, A3), (1.0, 1.0, F3), (2.0, 1.5, A3)),
    ((0.0, 1.0, EB4), (1.0, 0.5, D4), (1.5, 0.5, C4), (2.0, 1.5, D4)),
)
BASS = (D2, D2, F2, D2, A2, D2, EB2, D2)


def _tone(t: float, freq: float, voice: str) -> float:
    """A small, fixed harmonic stack: cheap, deterministic and loop-stable."""
    phase = 2.0 * math.pi * freq * t
    if voice == "bass":
        return (math.sin(phase) + 0.45 * math.sin(2 * phase) + 0.22 * math.sin(3 * phase)) / 1.67
    detuned = 2.0 * math.pi * freq * 1.006 * t
    a = sum(math.sin(k * phase) / k for k in (1, 2, 3, 4))
    b = sum(math.sin(k * detuned) / k for k in (1, 2, 3))
    return (a + b) / 3.43  # two slightly detuned saws: the lead/answer voice


def add_note(out: list[float], start_s: float, dur_s: float, freq: float, amp: float) -> None:
    start = int(start_s * RATE)
    count = int(dur_s * RATE)
    release = 0.09 if amp >= 0.14 else 0.05
    for i in range(count):
        n = start + i
        if n >= len(out):
            break
        t = i / RATE
        env = min(1.0, t / 0.012) * min(1.0, max(0.0, dur_s - t) / release)
        out[n] += amp * env * _tone(t, freq, "bass" if freq < 200.0 else "lead")


def add_kick(out: list[float], start_s: float, amp: float) -> None:
    start = int(start_s * RATE)
    for i in range(int(0.22 * RATE)):
        n = start + i
        if n >= len(out):
            break
        t = i / RATE
        phase = 2.0 * math.pi * (92.0 * t - 128.0 * t * t)
        out[n] += amp * math.sin(phase) * math.exp(-t * 17.0)


def add_clank(out: list[float], start_s: float, amp: float, rng: random.Random) -> None:
    """The iron-on-iron backbeat that gives the fight its metre."""
    start = int(start_s * RATE)
    for i in range(int(0.16 * RATE)):
        n = start + i
        if n >= len(out):
            break
        t = i / RATE
        ring = sum(
            math.sin(2.0 * math.pi * f * t + p)
            for f, p in ((430.0, 0.0), (617.0, 0.7), (881.0, 1.4), (1301.0, 2.1))
        ) / 4.0
        out[n] += amp * (
            ring * math.exp(-t * 13.0) * 0.7 + rng.uniform(-1.0, 1.0) * math.exp(-t * 45.0) * 0.3
        )


def synthesise(seed: int = SEED) -> list[float]:
    rng = random.Random(seed)
    total = RATE * SECONDS + SEAM  # the extra tail is folded into the head below
    out = [0.0] * total
    for n in range(total):
        t = n / RATE
        swell = 0.5 + 0.5 * math.sin(2.0 * math.pi * t / (BAR * 4.0))
        out[n] += 0.20 * math.sin(2.0 * math.pi * D1 * t) * (0.85 + 0.15 * math.sin(t * 2.0))
        out[n] += 0.07 * (math.sin(2.0 * math.pi * D3 * t) + 0.6 * math.sin(2.0 * math.pi * A3 * t)) * swell

    bars = int(math.ceil(total / BAR))
    for bar in range(bars):
        b = bar * BAR
        for k, freq in enumerate(BASS):
            add_note(out, b + k * BEAT / 2.0, BEAT * 0.45, freq, 0.20 if k % 2 == 0 else 0.14)
        add_kick(out, b, 0.55)
        add_kick(out, b + 2.0 * BEAT, 0.50)
        if bar % 4 == 3:
            add_kick(out, b + 3.5 * BEAT, 0.32)
        add_clank(out, b + BEAT, 0.24, rng)
        add_clank(out, b + 3.0 * BEAT, 0.24, rng)
        for beat, length, freq in MOTIF[bar % len(MOTIF)]:
            add_note(out, b + beat * BEAT, length * BEAT, freq, 0.16)
        if bar >= 8:  # second half adds a high answering horn
            add_note(out, b + 0.5 * BEAT, BEAT * 0.4, D4 * 2.0, 0.045)

    body = out[: RATE * SECONDS]
    tail = out[RATE * SECONDS :]
    for i in range(SEAM):
        k = i / SEAM
        body[i] = body[i] * math.sin(k * math.pi / 2.0) + tail[i] * math.cos(k * math.pi / 2.0)
    peak = max(abs(s) for s in body) or 1.0
    return [max(-1.0, min(1.0, s / peak * 0.82)) for s in body]


def main() -> int:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else OUT
    out.parent.mkdir(parents=True, exist_ok=True)
    samples = synthesise()
    with wave.open(str(out), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(RATE)
        handle.writeframes(b"".join(struct.pack("<h", int(s * 32767)) for s in samples))
    print(f"wrote {out} ({out.stat().st_size // 1024} KiB, {len(samples) / RATE:.1f} s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
