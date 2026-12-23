#!/usr/bin/env python3
"""Motor, start/stop, knock and switch sounds of the vehicles, made from noise and sine waves only.

    python3 tools/audio/generate_vehicles.py        # writes assets/audio/vehicles/*.wav and their table rows
"""
import os
import wave

import numpy as np

import sound_table

RATE = 32000
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "vehicles")
rng = np.random.default_rng(45)


def t_of(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def band(n, lo, hi):
    """Noise between two frequencies, periodic over its length so loops have no seam."""
    f = np.fft.rfftfreq(n, 1.0 / RATE)
    spec = rng.normal(size=f.size) + 1j * rng.normal(size=f.size)
    spec *= np.exp(-np.maximum(0, lo - f) / (lo * 0.25 + 1)) * np.exp(-np.maximum(0, f - hi) / (hi * 0.25 + 1))
    x = np.fft.irfft(spec, n)
    return x / np.max(np.abs(x))


def save(name, x, peak=0.8):
    x = x / np.max(np.abs(x)) * peak
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def scout_run():
    t = t_of(2.0)
    wob = 0.6 * np.sin(2 * np.pi * 1.5 * t) + 0.3 * np.sin(2 * np.pi * 4.0 * t)
    x = np.zeros_like(t)
    for f, a in ((82, 0.55), (164, 0.4), (246, 0.2), (328, 0.16), (574, 0.1), (902, 0.05)):
        x += a * np.sin(2 * np.pi * f * t + wob * (f / 164.0) * 0.5)
    x *= 1.0 + 0.12 * np.sin(2 * np.pi * 11 * t)
    return x + band(t.size, 90, 420) * 0.5 + band(t.size, 700, 1900) * 0.12


def crawler_run():
    t = t_of(3.0)
    x = np.zeros_like(t)
    for f, a in ((34, 0.7), (68, 0.55), (102, 0.3), (137, 0.2), (205, 0.1)):
        x += a * np.sin(2 * np.pi * f * t + 0.4 * np.sin(2 * np.pi * 2 * t))
    x += band(t.size, 40, 220) * 0.9
    link = band(int(RATE * 0.09), 500, 2100) * np.exp(-np.arange(int(RATE * 0.09)) / (RATE * 0.014))
    for i in range(15):
        at = int(i * 0.2 * RATE)
        x[at:at + link.size] += link[:max(0, x.size - at)] * (0.35 if i % 2 else 0.22)
    return x


def sweep(f0, f1, seconds, fade_in, fade_out):
    t = t_of(seconds)
    f = f0 + (f1 - f0) * (t / seconds) ** 0.7
    phase = 2 * np.pi * np.cumsum(f) / RATE
    x = 0.6 * np.sin(phase) + 0.3 * np.sin(2 * phase) + 0.12 * np.sin(5 * phase) + band(t.size, 150, 900) * 0.18
    return x * np.clip(t / fade_in, 0, 1) * np.clip((seconds - t) / fade_out, 0, 1) ** 1.5


def hit():
    t = t_of(0.7)
    x = band(t.size, 60, 380) * np.exp(-t / 0.07) * 1.2
    for f, a, d in ((143, 0.9, 0.13), (391, 0.4, 0.1), (617, 0.22, 0.16), (1033, 0.12, 0.09)):
        x += a * np.sin(2 * np.pi * f * t) * np.exp(-t / d)
    return x


def switch():
    t = t_of(0.12)
    x = band(t.size, 1200, 4200) * np.exp(-t / 0.006)
    at = int(0.045 * RATE)
    x[at:] += 0.6 * (band(t.size, 900, 3000) * np.exp(-t / 0.008))[:-at]
    return x


def main():
    start = sweep(60, 150, 0.9, 0.03, 0.35)
    start[: int(RATE * 0.12)] += switch() * 0.5
    for name, x in {"scout_run": scout_run(), "crawler_run": crawler_run(), "start": start,
                    "stop": sweep(130, 45, 1.0, 0.02, 0.8), "hit": hit(), "switch": switch()}.items():
        save(name, x)
    base = "res://assets/audio/vehicles/"
    sound_table.register("vehicle_scout_run", base + "scout_run.wav", "SFX", -9.0, True, 0.0, 60.0, 7.0)
    sound_table.register("vehicle_crawler_run", base + "crawler_run.wav", "SFX", -5.0, True, 0.0, 90.0, 10.0)
    sound_table.register("vehicle_start", base + "start.wav", "SFX", -9.0, False, 0.03, 40.0, 7.0)
    sound_table.register("vehicle_stop", base + "stop.wav", "SFX", -10.0, False, 0.03, 40.0, 7.0)
    sound_table.register("vehicle_hit", base + "hit.wav", "SFX", -3.0, False, 0.12, 50.0, 8.0)
    sound_table.register("vehicle_switch", base + "switch.wav", "SFX", -12.0, False, 0.05, 20.0, 5.0)


if __name__ == "__main__":
    main()
