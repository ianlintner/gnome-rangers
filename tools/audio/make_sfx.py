#!/usr/bin/env python3
"""Synthesise the small procedural SFX bank used by the game's SFX bus.

Stdlib only, deterministic (a fixed seed per cue), no downloaded or ripped audio.
Run from the repo root:

    python3 tools/audio/make_sfx.py

Every WAV is 22.05 kHz, 16-bit mono and short enough to be a one-shot. The output files
are committed so the game never synthesises audio at runtime. Results are original work
licensed CC-BY-4.0 like the rest of the generated assets (see assets/CREDITS.md).
"""
from __future__ import annotations

import math
import random
import struct
import wave
from collections.abc import Callable
from pathlib import Path

RATE = 22050
OUT_DIR = Path("assets/audio/sfx")

Cue = Callable[[float, float, random.Random, float], float]


def envelope(t: float, length: float, attack: float = 0.01, tail: float = 0.6) -> float:
    """Attack/decay envelope; `tail` is the exponent of the exponential decay."""
    a = min(1.0, t / attack) if attack > 0.0 else 1.0
    d = max(0.0, 1.0 - t / length) ** tail
    return a * d


def swing(t: float, length: float, rng: random.Random, white: float) -> float:
    freq = 320.0 + 2400.0 * (t / length) ** 2
    tone = math.sin(2 * math.pi * freq * t)
    body = 0.55 * white + 0.45 * tone
    return body * math.sin(math.pi * t / length) ** 1.5 * 0.7


def flesh_hit(t: float, length: float, rng: random.Random, white: float) -> float:
    f = 95.0 - 45.0 * t / length
    thud = math.sin(2 * math.pi * f * t)
    crack = white * math.exp(-t * 55.0)
    return (thud * 0.8 + crack * 0.5) * envelope(t, length, 0.002, 3.0)


def armour_hit(t: float, length: float, rng: random.Random, white: float) -> float:
    partials = sum(
        math.sin(2 * math.pi * f * t + i)
        for i, f in enumerate((430.0, 617.0, 881.0, 1301.0))
    ) / 4.0
    ring = partials * math.exp(-t * 11.0)
    transient = white * math.exp(-t * 90.0)
    return (ring * 0.8 + transient * 0.45) * envelope(t, length, 0.001, 0.9)


def arrow_loose(t: float, length: float, rng: random.Random, white: float) -> float:
    snap = white * math.exp(-t * 48.0)
    twang = math.sin(2 * math.pi * 1250.0 * t) * math.exp(-t * 24.0)
    return (snap * 0.7 + twang * 0.4) * envelope(t, length, 0.001, 1.5)


def arrow_impact(t: float, length: float, rng: random.Random, white: float) -> float:
    click = white * math.exp(-t * 120.0)
    thud = math.sin(2 * math.pi * (180.0 - 90.0 * t / length) * t)
    return (click * 0.65 + thud * 0.5) * envelope(t, length, 0.001, 2.4)


def whistle(t: float, length: float, rng: random.Random, white: float) -> float:
    p = t / length
    freq = 1150.0 + 620.0 * math.sin(math.pi * p) - 180.0 * p
    phase = 2 * math.pi * (1150.0 * t + 620.0 * length / math.pi * (1 - math.cos(math.pi * p)))
    return (0.85 * math.sin(phase) + 0.1 * white) * math.sin(math.pi * p) ** 1.2 * 0.6


def pounce(t: float, length: float, rng: random.Random, white: float) -> float:
    p = t / length
    rush = 0.6 * white + 0.4 * math.sin(2 * math.pi * (120.0 + 260.0 * p) * t)
    growl = math.sin(2 * math.pi * 82.0 * t) * 0.25
    return (rush + growl) * math.sin(math.pi * p) ** 1.4 * 0.7


def grukk_roar(t: float, length: float, rng: random.Random, white: float) -> float:
    p = t / length
    f = 78.0 - 24.0 * p
    phase = 2 * math.pi * (78.0 * t - 12.0 * t * p)
    saw = 2.0 * (phase / (2 * math.pi) % 1.0) - 1.0
    growl = math.tanh(2.2 * saw + 0.6 * white) * 0.55
    rumble = math.sin(phase * 0.5) * 0.25
    return (growl + rumble) * math.sin(math.pi * p) ** 0.7 * 0.8


def grukk_slam(t: float, length: float, rng: random.Random, white: float) -> float:
    p = t / length
    boom = math.sin(2 * math.pi * (72.0 - 38.0 * p) * t)
    rumble = white * math.exp(-t * 8.0)
    return (boom * 0.85 + rumble * 0.35) * envelope(t, length, 0.002, 1.6)


def ui_confirm(t: float, length: float, rng: random.Random, white: float) -> float:
    f = 660.0 if t < length / 2 else 990.0
    return math.sin(2 * math.pi * f * t) * envelope(t, length, 0.004, 1.2) * 0.45


def ui_back(t: float, length: float, rng: random.Random, white: float) -> float:
    f = 700.0 - 260.0 * t / length
    return math.sin(2 * math.pi * f * t) * envelope(t, length, 0.004, 1.2) * 0.45


def mount_settle(t: float, length: float, rng: random.Random, white: float) -> float:
    """Leather saddle creak-and-thump followed by two small buckle clinks."""
    thump = math.sin(2 * math.pi * (110.0 - 40.0 * t / length) * t) * math.exp(-t * 18.0)
    leather = white * math.exp(-t * 26.0) * 0.35
    creak = math.sin(2 * math.pi * (210.0 + 90.0 * math.sin(t * 40.0)) * t) * math.exp(-t * 9.0) * 0.12
    clink = 0.0
    for start, freq in ((0.11, 2150.0), (0.17, 2870.0)):
        if t >= start:
            dt = t - start
            clink += math.sin(2 * math.pi * freq * dt) * math.exp(-dt * 46.0) * 0.28
    return (thump * 0.75 + leather + creak + clink) * envelope(t, length, 0.002, 1.2)


def checkpoint_chime(t: float, length: float, rng: random.Random, white: float) -> float:
    """Soft ascending three-note chime (C5, E5, G5) with gentle bell partials."""
    out = 0.0
    for start, freq in ((0.0, 523.25), (0.14, 659.25), (0.28, 783.99)):
        if t >= start:
            dt = t - start
            note = math.sin(2 * math.pi * freq * dt) + 0.3 * math.sin(2 * math.pi * freq * 2.0 * dt)
            out += note * min(1.0, dt / 0.008) * math.exp(-dt * 5.5) * 0.4
    return out * envelope(t, length, 0.001, 0.8)


def flask_sip(t: float, length: float, rng: random.Random, white: float) -> float:
    """Cork pop, then three rising liquid gulps."""
    pop = white * math.exp(-t * 90.0) * 0.5
    out = pop
    for start, freq in ((0.07, 260.0), (0.21, 320.0), (0.35, 390.0)):
        if t >= start:
            dt = t - start
            phase = 2 * math.pi * (freq * dt + 900.0 * dt * dt)
            out += math.sin(phase) * min(1.0, dt / 0.01) * math.exp(-dt * 24.0) * 0.8
            out += white * math.exp(-dt * 40.0) * 0.1
    return out * envelope(t, length, 0.002, 0.8)


CUES: dict[str, tuple[float, int, Cue]] = {
    "swing": (0.28, 11, swing),
    "flesh_hit": (0.22, 12, flesh_hit),
    "armour_hit": (0.32, 13, armour_hit),
    "arrow_loose": (0.18, 14, arrow_loose),
    "arrow_impact": (0.22, 15, arrow_impact),
    "whistle": (0.42, 16, whistle),
    "pounce": (0.45, 17, pounce),
    "grukk_roar": (0.85, 18, grukk_roar),
    "grukk_slam": (0.70, 19, grukk_slam),
    "ui_confirm": (0.16, 20, ui_confirm),
    "ui_back": (0.16, 21, ui_back),
    "mount_settle": (0.34, 22, mount_settle),
    "checkpoint_chime": (0.90, 23, checkpoint_chime),
    "flask_sip": (0.55, 24, flask_sip),
}


def render(length: float, seed: int, synthesiser: Cue) -> list[float]:
    rng = random.Random(seed)
    count = int(RATE * length)
    low = 0.0
    out: list[float] = []
    for i in range(count):
        t = i / RATE
        white = rng.uniform(-1.0, 1.0)
        low += 0.35 * (white - low)  # gentle band-limiting for noise components
        sample = synthesiser(t, length, rng, low * 0.6 + white * 0.4)
        out.append(sample)
    peak = max((abs(s) for s in out), default=0.0) or 1.0
    return [max(-1.0, min(1.0, s / peak * 0.85)) for s in out]


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for name, (length, seed, synthesiser) in CUES.items():
        samples = render(length, seed, synthesiser)
        path = OUT_DIR / f"{name}.wav"
        with wave.open(str(path), "wb") as handle:
            handle.setnchannels(1)
            handle.setsampwidth(2)
            handle.setframerate(RATE)
            handle.writeframes(b"".join(struct.pack("<h", int(s * 32767)) for s in samples))
        print(f"wrote {path} ({len(samples) / RATE:.2f}s, {path.stat().st_size // 1024} KiB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
