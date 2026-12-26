#!/usr/bin/env python3
"""Synthesise Skarn's loopable boss theme (a driving E-Aeolian hunt with horn calls).

Stdlib only, deterministic (fixed seed), no downloads and no paid generation.
Run from the repo root:

    python3 tools/audio/make_skarn_music.py [out.wav]

The output is a 60 s, 22.05 kHz, 16-bit mono WAV with a seamless equal-power
crossfade over the loop seam, licensed CC-BY-4.0 (see assets/CREDITS.md). Godot
imports it with loop mode "forward" through its committed .import sidecar.
"""

from __future__ import annotations

import math
import random
import struct
import sys
import wave
from pathlib import Path

from make_boss_music import add_clank, add_kick, add_note

RATE = 22050
SECONDS = 60
BPM = 120.0
BEAT = 60.0 / BPM  # a bar is 2 s, so the loop is exactly 30 bars
BAR = BEAT * 4.0
SEAM = int(RATE * 0.4)
SEED = 605
OUT = Path("assets/audio/skarn_loop.wav")

E1, E2, G2, A2, B2, D3 = 41.2034, 82.4069, 97.9989, 110.0, 123.4708, 146.8324
B3, D4, E4, FS4, G4, A4, B4 = 246.9417, 293.6648, 329.6276, 369.9944, 391.9954, 440.0, 493.8833

# Galloping ostinato, one pitch per eighth.
BASS = (E2, E2, B2, E2, G2, E2, A2, B2)
# Horn call and answer: (beat, length in beats, pitch), one tuple per bar.
CALL: tuple[tuple[tuple[float, float, float], ...], ...] = (
    ((0.0, 0.5, B3), (0.5, 1.5, E4)),
    ((2.0, 0.5, G4), (2.5, 0.5, FS4), (3.0, 1.0, E4)),
    ((0.0, 0.5, E4), (0.5, 1.5, B4)),
    ((1.0, 0.5, A4), (1.5, 0.5, G4), (2.0, 0.5, FS4), (2.5, 1.5, D4)),
)


def synthesise(seed: int = SEED) -> list[float]:
    rng = random.Random(seed)
    total = RATE * SECONDS + SEAM
    out = [0.0] * total
    for n in range(total):
        t = n / RATE
        swell = 0.5 + 0.5 * math.sin(2.0 * math.pi * t / (BAR * 5.0))
        out[n] += 0.14 * math.sin(2.0 * math.pi * E1 * t)
        out[n] += 0.05 * math.sin(2.0 * math.pi * D3 * t) * swell

    for bar in range(int(math.ceil(total / BAR))):
        b = bar * BAR
        for k, freq in enumerate(BASS):
            add_note(out, b + k * BEAT / 2.0, BEAT * 0.3, freq, 0.19 if k % 3 == 0 else 0.13)
        for beat in (0.0, 1.5, 2.0):
            add_kick(out, b + beat * BEAT, 0.46)
        add_clank(out, b + BEAT, 0.14, rng)
        add_clank(out, b + 3.0 * BEAT, 0.18, rng)
        if bar % 4 == 3:
            add_clank(out, b + 3.5 * BEAT, 0.12, rng)
        for beat, length, freq in CALL[bar % len(CALL)]:
            add_note(out, b + beat * BEAT, length * BEAT, freq, 0.17)
        if bar >= 16:  # the second half adds a distant echo of the call
            for beat, length, freq in CALL[(bar + 3) % len(CALL)]:
                add_note(out, b + (beat + 0.25) * BEAT, length * BEAT * 0.6, freq * 2.0, 0.035)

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
