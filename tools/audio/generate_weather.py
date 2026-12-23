#!/usr/bin/env python3
"""Synthesizes the weather loops and the sounds of the horizon giant (original, numpy only).

Usage: python3 tools/audio/generate_weather.py [--only=weather_rain]
Writes mono 22.05 kHz WAVs to assets/audio/ and adds their rows to sound_library.tres. Deterministic.
Loops are seamless: circular filters, integer-cycle modulation, events wrapped over the end.
"""
import os
import sys
import numpy as np
from generate_sounds import SR, OUT, sine, filt, noise, norm, fade_edges, wind, place_wrap, chime, write_wav
from sound_table import register


def rain():
    """Light rain on leaves and moss: a soft bed plus hundreds of separate drops."""
    dur = 10.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(101)
    buf = filt(noise(n, rng), 900, 6500) * 0.1 * (0.85 + 0.15 * sine(2.0 / dur, t))
    buf += filt(noise(n, rng), 200, 900) * 0.05
    for k in range(900):
        f = rng.uniform(900, 4200)
        m = int(SR * rng.uniform(0.01, 0.035))
        tt = np.arange(m) / SR
        drop = np.sin(2 * np.pi * f * (1 + 2.0 * tt) * tt) * np.exp(-tt / rng.uniform(0.002, 0.007))
        place_wrap(buf, fade_edges(drop, 1) * rng.uniform(0.03, 0.3) ** 1.5, rng.uniform(0, dur))
    for k in range(26):
        f = rng.uniform(420, 900)
        tt = np.arange(int(SR * 0.07)) / SR
        plop = np.sin(2 * np.pi * f * (1 + 3.5 * tt) * tt) * np.exp(-tt / 0.014) * np.minimum(1, tt / 0.002)
        place_wrap(buf, plop * rng.uniform(0.05, 0.14), rng.uniform(0, dur))
    return norm(buf, 0.5)


def spores():
    """Spore fog: hushed air, a slow breathing hum and tiny popping caps."""
    dur = 12.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(102)
    breath = (0.5 + 0.5 * sine(3.0 / dur, t)) ** 2
    buf = filt(noise(n, rng), 180, 700) * (0.25 + 0.5 * breath) * 0.5
    buf += (sine(110, t) + 0.7 * sine(110.5, t, 1.0) + 0.4 * sine(165, t, 0.3)) * 0.09 * (0.5 + 0.5 * breath)
    for k in range(34):
        f = rng.uniform(260, 620)
        tt = np.arange(int(SR * 0.12)) / SR
        pop = np.sin(2 * np.pi * f * (1 + 1.6 * tt / 0.12) * tt) * np.exp(-tt / 0.02) * np.minimum(1, tt / 0.004)
        place_wrap(buf, pop * rng.uniform(0.04, 0.12), rng.uniform(0, dur))
    return norm(buf, 0.45)


def static():
    """Cold static haze: a thin hiss, dry crackle in clusters and a faint high beating tone."""
    dur = 11.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(103)
    buf = filt(noise(n, rng), 2500, 7000) * 0.2 * (0.6 + 0.4 * sine(3.0 / dur, t, 0.6))
    buf += wind(n, rng, 250, 900, dur, 2) * 0.45
    beat = (0.5 + 0.5 * sine(2.0 / dur, t)) ** 3
    buf += (sine(1244, t) + sine(1247, t, 0.8)) * 0.03 * beat
    for c in range(16):
        centre = rng.uniform(0, dur)
        for k in range(rng.integers(4, 16)):
            m = int(SR * rng.uniform(0.002, 0.007))
            click = filt(noise(m, rng), 1200, 8000) * np.exp(-np.arange(m) / (m * 0.25))
            place_wrap(buf, click * rng.uniform(0.05, 0.3), (centre + rng.normal(0, 0.14)) % dur)
    return norm(buf, 0.45)


def cave():
    """Cave air: a low resonant draught and drips with a long wet tail."""
    dur = 13.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(104)
    buf = filt(noise(n, rng), 70, 190) * 0.8 * (0.7 + 0.3 * sine(2.0 / dur, t))
    buf += (sine(82, t) + 0.6 * sine(123, t, 0.9)) * 0.05 * (0.6 + 0.4 * sine(1.0 / dur, t, 0.4))
    for k in range(8):
        f = rng.uniform(900, 1900)
        at = rng.uniform(0, dur)
        tt = np.arange(int(SR * 0.09)) / SR
        drip = np.sin(2 * np.pi * f * (1 + 0.9 * tt / 0.09) * tt) * np.exp(-tt / 0.018) * np.minimum(1, tt / 0.001)
        for echo, gain in enumerate((1.0, 0.42, 0.22, 0.12, 0.06, 0.03)):
            place_wrap(buf, drip * gain * 0.22, (at + echo * 0.19 + 0.01 * echo * echo) % dur)
    return norm(buf, 0.45)


def giant_step():
    """A footfall kilometres of rock away: a slow sub swell, then loose stones settling."""
    dur = 4.2
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(105)
    f = 34 + 26 * np.exp(-t * 2.4)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = (np.sin(ph) + 0.8 * np.sin(2 * ph) + 0.5 * np.sin(3 * ph)) * np.exp(-t / 0.75) * np.minimum(1, t / 0.05)
    rumble = filt(noise(n, rng), 30, 170) * np.exp(-t / 1.4) * np.minimum(1, t / 0.12)
    buf = body + rumble * 1.3
    for k in range(18):
        m = int(SR * 0.05)
        tick = filt(noise(m, rng), 500, 2400) * np.exp(-np.arange(m) / (m * 0.2))
        at = int(SR * (0.7 + rng.exponential(0.6)))
        if at + m < n:
            buf[at:at + m] += tick * rng.uniform(0.02, 0.07)
    return norm(fade_edges(buf, 30), 0.85)


def giant_call():
    """The giant's call: hollow vaults sounding one after another, two notes a fifth apart that sag and
    beat, with a long canyon tail. No roar: closer to a ship's hull singing than to an animal."""
    dur = 11.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(106)
    buf = np.zeros(n)
    for at, base, length, amp in ((0.0, 73.4, 4.6, 1.0), (1.9, 110.0, 4.4, 0.75), (4.3, 65.4, 4.2, 0.8)):
        m = int(SR * length)
        tt = np.arange(m) / SR
        bend = 1.0 - 0.045 * (tt / length) ** 2 + 0.05 * np.exp(-tt * 3.0) * -1.0
        env = np.sin(np.pi * np.minimum(1.0, tt / length) ** 0.6) ** 1.3
        for h, a in ((1, 1.0), (2, 0.75), (3, 0.42), (4, 0.3), (5, 0.12), (6, 0.1)):
            for detune in (-0.0022, 0.0031):
                ph = 2 * np.pi * np.cumsum(base * h * (1 + detune) * bend) / SR
                i = int(at * SR)
                j = min(n, i + m)
                buf[i:j] += (np.sin(ph + rng.uniform(0, 6.28)) * env * a * amp * np.exp(-tt * 0.12 * h))[:j - i]
        breath = filt(noise(m, rng), 120, 520) * env * 0.5 * amp
        i = int(at * SR)
        j = min(n, i + m)
        buf[i:j] += breath[:j - i]
    tail = np.zeros(n)
    for delay, g in ((0.31, 0.4), (0.67, 0.3), (1.13, 0.22), (1.74, 0.15)):
        k = int(delay * SR)
        tail[k:] += buf[:n - k] * g
    buf = filt(buf + filt(tail, 0, 420), 40, 1500)
    buf *= np.minimum(1.0, (dur - t) / 2.0)
    return norm(fade_edges(buf, 30), 0.8)


# id -> (generator, bus, volume_db, loop, pitch_variation, max_distance, unit_size)
ROWS = {
    "weather_rain": (rain, "Ambient", -9.0, True, 0.0, 40.0, 8.0),
    "weather_spores": (spores, "Ambient", -9.0, True, 0.0, 40.0, 8.0),
    "weather_static": (static, "Ambient", -11.0, True, 0.0, 40.0, 8.0),
    "weather_cave": (cave, "Ambient", -9.0, True, 0.0, 40.0, 8.0),
    "giant_step": (giant_step, "Ambient", -3.0, False, 0.06, 2000.0, 160.0),
    "giant_call": (giant_call, "Ambient", -3.0, False, 0.02, 2000.0, 200.0),
}


def main():
    only = [a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--only=")]
    for sid, (make, bus, vol, loop, pitch, dist, unit) in ROWS.items():
        if only and sid not in only:
            continue
        x = make()
        write_wav(os.path.join(OUT, sid + ".wav"), x)
        register(sid, "res://assets/audio/%s.wav" % sid, bus, vol, loop, pitch, dist, unit)
        seam = abs(x[0] - x[-1]) / max(1e-9, np.max(np.abs(np.diff(x))))
        print("%-16s %5.1fs %4d KB peak %.2f rms %.1f dB%s" % (sid, len(x) / SR, len(x) * 2 // 1024, np.max(np.abs(x)),
              20 * np.log10(np.sqrt(np.mean(x * x))), "  seam step %.2f of largest step" % seam if loop else ""))


if __name__ == "__main__":
    main()
