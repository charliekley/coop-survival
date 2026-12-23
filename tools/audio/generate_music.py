#!/usr/bin/env python3
"""Synthesizes Landfall's adaptive score (original, numpy only) as layered OGG loops plus stingers.

Usage: python3 tools/audio/generate_music.py [--only=day,night] [--check]     (needs numpy and ffmpeg)
Writes assets/audio/music/*.ogg. --check decodes the files again and prints levels, seams and spectra.

Every loop is exactly 41 s (one beat of the planet's heartbeat): 10 bars of 4/4 at 4.1 s a bar, in the
same key and over the same chords, so MusicDirector can stack and swap any of them on a bar line.
Everything is written into a ring: notes wrap over the end and the reverb is a circular convolution, so
a loop has no seam to hide. Layers are mixed low on purpose (peak <= LAYER_PEAK): four at once still fit.
"""
import os
import subprocess
import sys
import tempfile
import wave
import numpy as np

SR = 32000
BARS = 10
BAR = 4.1
BEAT = BAR / 4
LOOP = int(round(SR * BAR * BARS))
LAYER_PEAK = 0.32
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "music")
QUALITY = "2"

# D natural minor. One chord per bar (MIDI notes); the bass moves slowly, the top stays open.
CHORDS = [
    (38, 57, 60, 64, 69), (38, 57, 62, 64, 69),      # Dm9
    (41, 57, 60, 64, 67), (41, 55, 60, 64, 69),      # Fmaj9
    (34, 57, 60, 62, 65), (34, 57, 62, 65, 72),      # Bbmaj9
    (43, 58, 62, 65, 69), (43, 57, 62, 65, 70),      # Gm9
    (45, 55, 60, 62, 67),                            # A7sus
    (38, 57, 62, 64, 69),                            # Dsus2
]
PENTA = [62, 65, 67, 69, 72, 74, 77, 79, 81]


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


def ring(buf, snd, at, pan=0.0, gain=1.0):
    """Adds mono `snd` at `at` seconds into the stereo ring, equal-power panned, wrapping over the end."""
    i = int(round(at * SR)) % len(buf)
    idx = (np.arange(len(snd)) + i) % len(buf)
    a = (pan + 1) * np.pi / 4
    np.add.at(buf[:, 0], idx, snd * gain * np.cos(a))
    np.add.at(buf[:, 1], idx, snd * gain * np.sin(a))


def spectrum_shape(buf, lo=0.0, hi=0.0, order=4):
    """Circular band-pass on a stereo ring."""
    f = np.fft.rfftfreq(len(buf), 1.0 / SR)
    mask = np.ones_like(f)
    if lo:
        mask /= 1.0 + (lo / np.maximum(f, 1e-3)) ** order
    if hi:
        mask /= 1.0 + (f / hi) ** order
    return np.fft.irfft(np.fft.rfft(buf, axis=0) * mask[:, None], len(buf), axis=0)


def reverb(buf, seconds, wet, seed, damp=2600.0):
    """Circular convolution with decaying stereo noise: a large soft hall with no seam."""
    rng = np.random.default_rng(seed)
    n = min(len(buf), int(SR * seconds * 1.6))
    t = np.arange(n) / SR
    ir = np.zeros((len(buf), 2))
    ir[:n] = rng.standard_normal((n, 2)) * (np.exp(-t * 6.9 / seconds) * np.minimum(1, t / 0.03))[:, None]
    ir = spectrum_shape(ir, 90, damp, 2)
    ir /= np.sqrt(np.sum(ir ** 2, axis=0))
    out = np.fft.irfft(np.fft.rfft(buf, axis=0) * np.fft.rfft(ir, axis=0), len(buf), axis=0)
    return buf + out * wet


def swell(n, attack, release):
    t = np.arange(n) / SR
    dur = n / SR
    a = np.clip(t / attack, 0, 1)
    r = np.clip((dur - t) / release, 0, 1)
    return (np.sin(a * np.pi / 2) ** 2) * (np.sin(r * np.pi / 2) ** 2)


def tone(f, n, partials, rng, vibrato=0.0, rate=4.5):
    """Additive tone; `partials` = amplitude of harmonic 1, 2, 3..."""
    t = np.arange(n) / SR
    wob = vibrato * np.sin(2 * np.pi * rate * t + rng.uniform(0, 6.28)) if vibrato else 0.0
    ph = 2 * np.pi * np.cumsum(f * (1 + wob) * np.ones(n)) / SR
    out = np.zeros(n)
    for k, a in enumerate(partials, 1):
        if a and f * k < SR * 0.42:
            out += a * np.sin(k * ph + rng.uniform(0, 6.28))
    return out


def pad(buf, chords, partials, rng, shift=0, bass=0.8, detune=0.0025, overlap=1.7, gain=0.1):
    for b, chord in enumerate(chords):
        n = int(SR * (BAR + overlap * 2))
        env = swell(n, overlap * 1.4, overlap * 1.6)
        for v, note in enumerate(chord):
            g = bass if v == 0 else 1.0 / (1 + 0.15 * v)
            for side in (-1, 1):
                f = hz(note + shift) * (1 + side * detune * rng.uniform(0.6, 1.2))
                ring(buf, tone(f, n, partials, rng) * env, b * BAR - overlap, side * (0.25 + 0.12 * v), g * gain)


def pluck(f, dur, bright, rng, inharmonic=0.0):
    """Mallet / kalimba: a few partials, the high ones dying fast."""
    n = int(SR * dur)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for k, a, d in ((1, 1.0, 0.5), (2, 0.18 * bright, 0.25), (3, 0.3 * bright, 0.12), (5.4 + inharmonic, 0.22 * bright, 0.05)):
        if f * k < SR * 0.42:
            out += a * np.sin(2 * np.pi * f * k * t + rng.uniform(0, 0.5)) * np.exp(-t / (d * dur))
    return out * np.minimum(1, t / 0.004) * np.clip((dur - t) / 0.1, 0, 1)


def string(f, dur, rng, damp=0.996):
    """Karplus-Strong string, tuned by linear interpolation (vectorised one period at a time)."""
    n = int(SR * dur)
    period = SR / f
    p = int(period)
    line = np.convolve(rng.uniform(-1, 1, p + 8), np.ones(5) / 5, "same")[:p]
    line -= line.mean()
    out = np.zeros(n + p)
    out[:p] = line
    for i in range(p, n, p):
        prev = out[i - p:i]
        out[i:i + p] = damp * 0.5 * (prev + np.roll(prev, 1))
    t = np.arange(n) / SR
    return out[:n] * np.exp(-t / (dur * 0.45)) * np.clip((dur - t) / 0.2, 0, 1)


def blank():
    return np.zeros((LOOP, 2))


# ---- layers --------------------------------------------------------------------------------------------

def day():
    """Open, warm pad with a slow answering line on top: walking weather."""
    rng = np.random.default_rng(1)
    buf = blank()
    pad(buf, CHORDS, (1, 0.5, 0.28, 0.14, 0.07, 0.04), rng)
    for bar, beat, note, length in ((0, 2, 76, 5.0), (2, 1, 79, 4.5), (3, 2, 76, 5.5), (5, 1, 77, 4.5), (6, 2, 74, 6.0), (8, 1, 72, 4.0), (9, 0, 74, 5.0)):
        n = int(SR * length)
        ring(buf, tone(hz(note), n, (1, 0.12, 0.05), rng, 0.0025) * swell(n, 1.6, 2.4), bar * BAR + beat * BEAT, rng.uniform(-0.4, 0.4), 0.07)
    return reverb(spectrum_shape(buf, 45, 2200), 4.5, 0.55, 11)


def night():
    """Low, dark and nearly still; two far notes that never quite resolve."""
    rng = np.random.default_rng(2)
    buf = blank()
    low = [(c[0], c[1] - 12, c[2] - 12 if c[2] < 62 else c[2] - 12) for c in CHORDS]
    pad(buf, low, (1, 0.6, 0.3, 0.12, 0.05), rng, 0, 1.0, 0.0035, 2.0, 0.13)
    for bar, beat, note in ((1, 2, 81), (1, 3.5, 76), (6, 1, 79), (6, 2.5, 74)):
        n = int(SR * 5.5)
        ring(buf, tone(hz(note), n, (1, 0.05), rng, 0.004, 3.1) * swell(n, 1.2, 3.5), bar * BAR + beat * BEAT, 0.5 if note > 77 else -0.5, 0.05)
    t = np.arange(LOOP) / SR
    air = spectrum_shape(np.random.default_rng(3).standard_normal((LOOP, 2)), 220, 700) * 0.05
    buf += air * (0.5 + 0.5 * np.sin(2 * np.pi * 4 * t / (BAR * BARS)))[:, None] ** 2
    return reverb(spectrum_shape(buf, 38, 1100), 6.5, 0.7, 12, 1500)


def home():
    """Shelter: soft electric keys, one broken chord a bar, close and dry."""
    rng = np.random.default_rng(4)
    buf = blank()
    for b, chord in enumerate(CHORDS):
        order = (0, 2, 1, 3, 4) if b % 2 == 0 else (0, 1, 3, 2, 4)
        for k, v in enumerate(order):
            n = int(SR * 3.6)
            t = np.arange(n) / SR
            f = hz(chord[v] + (12 if v == 0 else 0))
            fm = np.sin(2 * np.pi * f * t + 0.9 * np.exp(-t / 0.35) * np.sin(2 * np.pi * f * 2 * t))
            snd = fm * np.exp(-t / 1.5) * np.minimum(1, t / 0.012) * np.clip((3.6 - t) / 0.3, 0, 1)
            late = rng.uniform(-0.02, 0.03)
            ring(buf, snd, b * BAR + k * BEAT * 0.75 + late, (v - 2) * 0.18, 0.16 * rng.uniform(0.75, 1.0))
    pad(buf, CHORDS, (1, 0.3, 0.08), rng, 0, 0.9, 0.002, 1.5, 0.035)
    return reverb(spectrum_shape(buf, 55, 1900), 2.0, 0.35, 13, 1800)


def meadow():
    """Wooden mallets skipping over the bar lines, with a lot of air between them."""
    rng = np.random.default_rng(5)
    buf = blank()
    phrase = ((0, 0, 4), (0, 1.5, 5), (0, 3, 3), (1, 1, 6), (2, 0.5, 4), (2, 2, 7), (2, 2.5, 6), (3, 2, 4), (4, 1, 2), (4, 2.5, 4),
              (5, 0, 5), (5, 3, 7), (6, 0.5, 3), (6, 2, 5), (7, 1.5, 1), (8, 0, 2), (8, 1.5, 4), (8, 3, 6), (9, 2, 5))
    for bar, beat, step in phrase:
        f = hz(PENTA[step])
        ring(buf, pluck(f, 2.4, 0.9, rng), bar * BAR + beat * BEAT, rng.uniform(-0.6, 0.6), rng.uniform(0.5, 0.9))
        ring(buf, pluck(f, 1.8, 0.4, rng), bar * BAR + (beat + 1.5) * BEAT, rng.uniform(-0.8, 0.8), 0.18)
    return reverb(spectrum_shape(buf, 120, 5200), 3.0, 0.45, 14, 3200)


def grove():
    """Glass voices leaning on each other in thirds, swaying slightly out of tune."""
    rng = np.random.default_rng(6)
    buf = blank()
    for bar, beat, a, b in ((0, 1, 69, 72), (1, 3, 67, 70), (3, 0, 72, 76), (4, 2, 69, 74), (5, 3.5, 65, 69), (7, 0, 70, 74), (8, 2, 67, 72), (9, 2.5, 64, 69)):
        n = int(SR * 5.2)
        for note, pan in ((a, -0.45), (b, 0.45)):
            for det in (0.0, 0.006):
                snd = tone(hz(note) * (1 + det), n, (1, 0.02, 0.22, 0, 0.08), rng, 0.006, 2.3)
                ring(buf, snd * swell(n, 0.7, 3.4), bar * BAR + beat * BEAT + (0.12 if note == b else 0), pan, 0.16)
    for k in range(18):
        f = hz(rng.choice([81, 84, 86, 88, 91]))
        ring(buf, pluck(f, 1.2, 0.3, rng, 0.7), rng.integers(0, 80) * BEAT * 0.5, rng.uniform(-0.9, 0.9), 0.07)
    return reverb(spectrum_shape(buf, 160, 4200), 4.0, 0.6, 15, 2800)


def badlands():
    """Dry strings over an open fifth, plucked late and left to buzz."""
    rng = np.random.default_rng(7)
    buf = blank()
    for bar, beat, note, g in ((0, 0, 38, 1), (0, 2.5, 45, .7), (1, 1.5, 50, .6), (2, 0, 41, 1), (2, 3, 48, .6), (3, 1.5, 53, .5), (4, 0, 34, 1), (4, 2.5, 46, .6),
                               (5, 2, 53, .5), (6, 0, 43, 1), (6, 2.5, 50, .7), (7, 1.5, 55, .5), (8, 0, 45, 1), (8, 2, 52, .6), (9, 0, 38, 1), (9, 1.5, 45, .6), (9, 3, 50, .5)):
        ring(buf, string(hz(note), 4.2, rng), bar * BAR + beat * BEAT, rng.uniform(-0.5, 0.5), g)
    n = int(SR * 10.25)
    for k in range(4):
        ring(buf, (tone(hz(50), n, (0.4, 0.25, 0.3, 0.12, 0.1, 0.06), rng, 0.002, 0.7) + 0.6 * tone(hz(57), n, (0.4, 0.2, 0.2, 0.1), rng, 0.002, 0.5))
             * swell(n, 4.5, 5.0), k * 10.25, (-0.4, 0.4)[k % 2], 0.07)
    return reverb(spectrum_shape(buf, 55, 2600), 1.8, 0.3, 16, 2000)


def barrens():
    """Bowed crystal: single high notes that swell out of nothing and hang in the cold."""
    rng = np.random.default_rng(8)
    buf = blank()
    for bar, beat, note, length in ((0, 0, 74, 7), (1, 2, 81, 6), (3, 0, 76, 7), (4, 3, 84, 5.5), (5, 3, 79, 7), (7, 1, 81, 6.5), (8, 2, 88, 5), (9, 0, 76, 6)):
        n = int(SR * length)
        snd = tone(hz(note), n, (1, 0.0, 0.1), rng, 0.0018, 5.2) + 0.3 * tone(hz(note) * 2.756, n, (1,), rng) * swell(n, 0.2, length * 0.8)
        ring(buf, snd * swell(n, length * 0.45, length * 0.5), bar * BAR + beat * BEAT, rng.uniform(-0.7, 0.7), 0.16)
    return reverb(spectrum_shape(buf, 250, 5000), 7.0, 0.9, 17, 3800)


def tension():
    """Something is hunting: a doubled heartbeat on D, a low semitone rub that leans in every five bars."""
    rng = np.random.default_rng(9)
    buf = blank()
    n = int(SR * 0.5)
    t = np.arange(n) / SR
    ph = 2 * np.pi * np.cumsum(58 + 40 * np.exp(-t * 26)) / SR
    hit = (np.sin(ph) + 0.55 * np.sin(2 * ph) + 0.35 * np.sin(3 * ph)) * np.exp(-t / 0.13) * np.minimum(1, t / 0.004) * np.clip((0.5 - t) / 0.05, 0, 1)
    for beat in range(BARS * 4):
        lift = 0.75 + 0.25 * ((beat % 20) / 19.0)
        ring(buf, hit, beat * BEAT, 0.0, 0.95 * lift)
        ring(buf, hit, beat * BEAT + BEAT * 0.27, 0.0, 0.55 * lift)
        if beat % 4 == 3:
            ring(buf, hit, beat * BEAT + BEAT * 0.5, 0.15, 0.35 * lift)
    for start in (0, 5):
        n = int(SR * BAR * 5)
        tt = np.arange(n) / SR
        rise = (tt / (BAR * 5)) ** 1.6 * np.clip((BAR * 5 - tt) / 0.8, 0, 1)
        trem = 0.65 + 0.35 * np.sin(2 * np.pi * tt * 6 / BEAT * 0.5)
        for note, pan in ((38, -0.3), (39, 0.35), (45, 0.0), (51, -0.5), (50, 0.5)):
            ring(buf, tone(hz(note), n, (1, 0.7, 0.5, 0.35, 0.2, 0.12), rng, 0.003, 5.5) * rise * trem, start * BAR, pan, 0.085)
    return reverb(spectrum_shape(buf, 40, 1500), 1.6, 0.25, 18, 1400)


def awe():
    """The giant on the horizon: slow open fifths, enormous and unhurried."""
    rng = np.random.default_rng(10)
    buf = blank()
    for bar, notes in ((0, (38, 45, 50)), (2.5, (41, 48, 57)), (5, (34, 46, 53)), (7.5, (43, 50, 57))):
        n = int(SR * BAR * 3.4)
        for k, note in enumerate(notes):
            for side in (-1, 1):
                f = hz(note) * (1 + side * 0.003)
                ring(buf, tone(f, n, (1, 0.8, 0.55, 0.3, 0.2, 0.1, 0.06), rng, 0.002, 0.9) * swell(n, BAR * 1.3, BAR * 1.8), bar * BAR, side * 0.5, 0.1 / (1 + 0.2 * k))
    return reverb(spectrum_shape(buf, 36, 1300), 7.0, 0.8, 19, 1400)


# ---- stingers (one-shots, all on D / A / E / G so they sit on any bar) ---------------------------------------

def sting(dur):
    return np.zeros((int(SR * dur), 2))


def finish(buf, seconds, wet, seed, damp=3000.0):
    """Linear (not wrapped) reverb plus a clean end."""
    n = len(buf)
    out = reverb(np.vstack([buf, np.zeros_like(buf)]), seconds, wet, seed, damp)[:n]
    t = np.arange(n) / SR
    return out * np.clip((n / SR - t) / 0.8, 0, 1)[:, None] * np.minimum(1, t / 0.004)[:, None]


def sting_scan():
    rng = np.random.default_rng(20)
    buf = sting(4.0)
    for k, note in enumerate((74, 81, 88)):
        ring(buf, pluck(hz(note), 2.0, 0.6, rng), 0.02 + k * 0.17, (-0.3, 0.0, 0.3)[k], 0.7)
    return finish(buf, 2.4, 0.5, 21)


def sting_place():
    """A landmark or relic: the pad opens, bells climb through it."""
    rng = np.random.default_rng(22)
    buf = sting(9.0)
    n = int(SR * 6.5)
    for k, note in enumerate((38, 50, 57, 64, 69)):
        for side in (-1, 1):
            ring(buf, tone(hz(note) * (1 + side * 0.002), n, (1, 0.5, 0.25, 0.12, 0.06), rng) * swell(n, 1.1, 4.5), 0.0, side * 0.5, 0.16)
    for k, note in enumerate((69, 74, 76, 81, 86, 88)):
        ring(buf, pluck(hz(note), 2.8, 0.5, rng), 0.5 + k * BEAT * 0.5, -0.6 + 0.24 * k, 0.42)
    return finish(buf, 4.5, 0.6, 23)


def sting_story():
    """A log or a truth: a low bell, the call answered a fifth up, one note that does not belong."""
    rng = np.random.default_rng(24)
    buf = sting(9.0)
    for at, note, g in ((0.0, 50, 1.0), (0.0, 57, 0.6), (1.03, 69, 0.55), (2.05, 76, 0.5), (3.6, 75, 0.32)):
        ring(buf, pluck(hz(note), 4.5, 0.7, rng, 0.9), at + 0.01, rng.uniform(-0.4, 0.4), g)
    n = int(SR * 6.0)
    for note, pan in ((38, 0.0), (45, -0.4), (52, 0.4)):
        ring(buf, tone(hz(note), n, (1, 0.5, 0.3, 0.12), rng, 0.002, 0.8) * swell(n, 1.8, 3.6), 0.2, pan, 0.2)
    return finish(buf, 5.0, 0.6, 25, 2200)


LAYERS = {"day": (day, -21.5), "night": (night, -21.5), "home": (home, -22.5), "meadow": (meadow, -25.0), "grove": (grove, -24.0),
          "badlands": (badlands, -23.5), "barrens": (barrens, -24.5), "tension": (tension, -21.0), "awe": (awe, -20.0)}
STINGERS = {"sting_scan": (sting_scan, 0.4), "sting_place": (sting_place, 0.5), "sting_story": (sting_story, 0.5)}


def rms_db(x):
    return 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9)


def level(buf, target_db):
    """To the target RMS; rare peaks over LAYER_PEAK are rounded off smoothly (no hard clipping)."""
    buf = buf - buf.mean(axis=0)
    buf = buf * 10 ** ((target_db - rms_db(buf)) / 20)
    knee = LAYER_PEAK * 0.7
    a = np.abs(buf)
    over = a > knee
    room = LAYER_PEAK * 0.97 - knee
    buf[over] = np.sign(buf[over]) * (knee + room * np.tanh((a[over] - knee) / room))
    return buf


def save(name, buf):
    os.makedirs(OUT, exist_ok=True)
    pcm = (np.clip(buf, -1, 1) * 32767).astype("<i2")
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "a.wav")
        with wave.open(path, "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", path, "-c:a", "libvorbis", "-q:a", QUALITY, "-map_metadata", "-1",
                        "-fflags", "+bitexact", "-flags:a", "+bitexact", "-serial_offset", "7", os.path.join(OUT, name + ".ogg")], check=True)


def decode(name):
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", os.path.join(OUT, name + ".ogg"), "-f", "f32le", "-"], check=True, capture_output=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, 2)


def check(name, loop):
    x = decode(name)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    p = np.abs(np.fft.rfft(x.mean(axis=1))) ** 2
    bands = [p[(f >= a) & (f < b)].sum() for a, b in ((20, 120), (120, 500), (500, 2000), (2000, 16000))]
    share = " / ".join("%2.0f%%" % (100 * b / sum(bands)) for b in bands)
    line = "%-12s %6.3f s %4d KB  peak %5.1f dBFS  rms %5.1f dB  <120/500/2k/16k Hz %s" % (
        name, len(x) / SR, os.path.getsize(os.path.join(OUT, name + ".ogg")) // 1024, 20 * np.log10(np.abs(x).max()), rms_db(x), share)
    if loop:
        step = np.abs(np.diff(x, axis=0))
        seam = np.abs(x[0] - x[-1]).max()
        edge = [rms_db(x[-SR // 4:]), rms_db(x[:SR // 4])]
        line += "  samples off %d, seam step %.4f (99.9%% of steps below %.4f), level across seam %.1f -> %.1f dB" % (
            len(x) - LOOP, seam, np.quantile(step, 0.999), edge[0], edge[1])
    print(line)


def main():
    only = [n for a in sys.argv[1:] if a.startswith("--only=") for n in a.split("=", 1)[1].split(",")]
    for name, (make, target) in LAYERS.items():
        if "--check" not in sys.argv and (not only or name in only):
            save(name, level(make(), target))
        check(name, True)
    for name, (make, peak) in STINGERS.items():
        if "--check" not in sys.argv and (not only or name in only):
            buf = make()
            save(name, buf * peak / np.abs(buf).max())
        check(name, False)


if __name__ == "__main__":
    main()
