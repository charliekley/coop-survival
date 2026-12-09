#!/usr/bin/env python3
"""Generates Landfall's placeholder sound effects and ambient loops (original, synthesized).

Usage: python3 tools/audio/generate_sounds.py        (needs numpy)
Writes mono 22.05 kHz 16-bit WAVs to assets/audio/ and the sound table assets/audio/sound_library.tres.
Deterministic: every sound uses a fixed RNG seed, so re-running produces identical files.
"""
import os
import sys
import wave
import numpy as np

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio")


def t_axis(dur):
    return np.arange(int(SR * dur)) / SR


def env_ad(n, attack, decay_tau):
    t = np.arange(n) / SR
    a = np.minimum(1.0, t / max(attack, 1e-4))
    return a * np.exp(-t / decay_tau)


def noise(n, rng):
    return rng.standard_normal(n)


def filt(x, lo, hi):
    """Circular FFT band-pass (lo/hi in Hz; 0 / None = open)."""
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    mask = np.ones_like(f)
    if lo:
        mask *= 1.0 / (1.0 + (lo / np.maximum(f, 1e-3)) ** 4)
    if hi:
        mask *= 1.0 / (1.0 + (f / hi) ** 4)
    return np.fft.irfft(spec * mask, len(x))


def norm(x, peak=0.8):
    m = np.max(np.abs(x))
    return x * (peak / m) if m > 0 else x


def sine(f, t, phase=0.0):
    return np.sin(2 * np.pi * f * t + phase)


def fade_edges(x, ms=4):
    k = int(SR * ms / 1000)
    x = x.copy()
    x[:k] *= np.linspace(0, 1, k)
    x[-k:] *= np.linspace(1, 0, k)
    return x


def place(buf, snd, at):
    i = int(at * SR)
    j = min(len(buf), i + len(snd))
    buf[i:j] += snd[: j - i]


# ---- one-shots -----------------------------------------------------------------------------------

def footstep_ground():
    rng = np.random.default_rng(1)
    n = int(SR * 0.2)
    t = np.arange(n) / SR
    thump = sine(70 * np.exp(-t * 8) + 40, t) * np.exp(-t / 0.04)
    crunch = filt(noise(n, rng), 300, 2500) * np.exp(-t / 0.03) * 0.8
    return norm(thump + crunch)


def gather_plant():
    rng = np.random.default_rng(2)
    n = int(SR * 0.4)
    t = np.arange(n) / SR
    rustle = filt(noise(n, rng), 1500, 7000)
    amp = (np.sin(np.pi * t / 0.4) ** 2) * (0.6 + 0.4 * np.sin(2 * np.pi * 22 * t))
    snap = filt(noise(n, rng), 800, 4000) * np.exp(-np.abs(t - 0.18) / 0.01) * 0.6
    return norm(rustle * amp + snap)


def gather_rock():
    rng = np.random.default_rng(3)
    buf = np.zeros(int(SR * 0.5))
    for at, f in ((0.0, 160), (0.11, 190), (0.24, 140)):
        n = int(SR * 0.16)
        t = np.arange(n) / SR
        hit = filt(noise(n, rng), 500, 5000) * np.exp(-t / 0.012) + sine(f, t) * np.exp(-t / 0.05) * 0.8
        place(buf, hit, at)
    return norm(buf)


def gather_metal():
    rng = np.random.default_rng(4)
    n = int(SR * 0.7)
    t = np.arange(n) / SR
    ring = sum(sine(f, t) * a * np.exp(-t / d) for f, a, d in
               ((520, 1.0, 0.25), (1310, 0.6, 0.16), (2290, 0.35, 0.1), (3470, 0.2, 0.06)))
    click = filt(noise(n, rng), 2000, 9000) * np.exp(-t / 0.006)
    return norm(ring + click * 0.8)


def item_pickup():
    buf = np.zeros(int(SR * 0.25))
    for at, f in ((0.0, 660), (0.07, 990)):
        t = t_axis(0.15)
        place(buf, sine(f, t) * env_ad(len(t), 0.004, 0.05), at)
    return norm(fade_edges(buf), 0.6)


def craft_done():
    buf = np.zeros(int(SR * 0.9))
    for at, f in ((0.0, 523.25), (0.11, 659.25), (0.22, 783.99), (0.36, 1046.5)):
        t = t_axis(0.5)
        tone = (sine(f, t) + 0.3 * sine(2 * f, t)) * env_ad(len(t), 0.005, 0.12)
        place(buf, tone, at)
    return norm(fade_edges(buf), 0.65)


def build_place():
    rng = np.random.default_rng(5)
    n = int(SR * 0.3)
    t = np.arange(n) / SR
    thunk = sine(110 * np.exp(-t * 10) + 55, t) * np.exp(-t / 0.07)
    click = filt(noise(n, rng), 1500, 6000) * np.exp(-t / 0.01)
    return norm(thunk + click * 0.6)


def build_remove():
    rng = np.random.default_rng(6)
    n = int(SR * 0.4)
    t = np.arange(n) / SR
    sweep = filt(noise(n, rng), 400, 3000) * np.exp(-t / 0.12) * np.minimum(1, t / 0.02)
    thud = sine(90 * np.exp(-t * 6) + 45, t) * np.exp(-t / 0.08) * 0.7
    return norm(sweep + thud)


def scan_loop():
    dur = 1.6
    t = t_axis(dur)
    # integer number of cycles for every component => seamless loop
    lfo = 0.5 + 0.5 * sine(1.0 / dur * 3, t)
    tone = sine(880, t) * 0.5 + sine(1320, t, 1.0) * 0.3
    tone *= (0.5 + 0.5 * lfo)
    wob = sine(2 * 440 + 40 * sine(1.0 / dur * 4, t), t) * 0.2
    return norm(tone + wob, 0.45)


def scan_done():
    buf = np.zeros(int(SR * 1.0))
    for at, f in ((0.0, 659.25), (0.1, 880), (0.2, 1318.5)):
        t = t_axis(0.7)
        tone = (sine(f, t) + 0.4 * sine(f * 2.01, t)) * env_ad(len(t), 0.004, 0.2)
        place(buf, tone, at)
    return norm(fade_edges(buf), 0.6)


def ui_click():
    rng = np.random.default_rng(7)
    n = int(SR * 0.06)
    t = np.arange(n) / SR
    return norm(fade_edges((sine(1800, t) * 0.6 + filt(noise(n, rng), 2000, 8000) * 0.4) * np.exp(-t / 0.012), 1), 0.5)


def creature_grazer():
    n = int(SR * 0.7)
    t = np.arange(n) / SR
    f = 260 + 90 * np.sin(np.pi * t / 0.7) + 25 * sine(14, t)
    ph = 2 * np.pi * np.cumsum(f) / SR
    tone = np.sin(ph) + 0.4 * np.sin(2 * ph) + 0.2 * np.sin(3 * ph)
    return norm(fade_edges(tone * np.sin(np.pi * t / 0.7) ** 1.5), 0.6)


def creature_predator_growl():
    rng = np.random.default_rng(8)
    n = int(SR * 1.1)
    t = np.arange(n) / SR
    f = 62 + 12 * sine(5, t) - 8 * t
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = (2 * ((ph / (2 * np.pi)) % 1.0) - 1.0)
    voice = filt(saw, 40, 700)
    grit = filt(noise(n, rng), 100, 900) * (0.5 + 0.5 * sine(27, t))
    amp = np.sin(np.pi * np.minimum(1, t / 1.1)) ** 0.7
    return norm(fade_edges((voice * 1.2 + grit * 0.8) * amp), 0.8)


def creature_hit():
    rng = np.random.default_rng(9)
    n = int(SR * 0.28)
    t = np.arange(n) / SR
    smack = filt(noise(n, rng), 300, 4000) * np.exp(-t / 0.03)
    thud = sine(100 * np.exp(-t * 9) + 50, t) * np.exp(-t / 0.08)
    return norm(smack + thud)


def player_hurt():
    rng = np.random.default_rng(10)
    n = int(SR * 0.35)
    t = np.arange(n) / SR
    f = 210 - 90 * t / 0.35
    ph = 2 * np.pi * np.cumsum(f) / SR
    saw = 2 * ((ph / (2 * np.pi)) % 1.0) - 1.0
    voice = filt(saw, 120, 1400) * np.exp(-t / 0.18)
    breath = filt(noise(n, rng), 600, 3500) * np.exp(-t / 0.08) * 0.5
    return norm(fade_edges(voice + breath), 0.7)


def low_oxygen_beep():
    buf = np.zeros(int(SR * 0.6))
    for at in (0.0, 0.28):
        t = t_axis(0.16)
        tone = (sine(880, t) + 0.25 * sine(1760, t)) * np.minimum(1, t / 0.005) * np.minimum(1, (0.16 - t) / 0.01)
        place(buf, tone, at)
    return norm(buf, 0.55)


def machine_hum():
    dur = 2.0
    t = t_axis(dur)
    hum = sine(100, t) + 0.5 * sine(200, t, 0.5) + 0.25 * sine(300, t, 1.0) + 0.1 * sine(50, t)
    hum *= 1.0 + 0.1 * sine(1.0 / dur * 4, t)
    rng = np.random.default_rng(11)
    hum += filt(noise(len(t), rng), 200, 1200) * 0.12
    return norm(hum, 0.5)


def thruster_loop():
    dur = 1.0
    t = t_axis(dur)
    rng = np.random.default_rng(21)
    roar = filt(noise(len(t), rng), 150, 2400)
    # integer cycles so the loop is seamless
    roar *= 0.8 + 0.2 * sine(1.0 / dur * 6, t)
    rumble = sine(70, t) * 0.35 + sine(140, t, 0.3) * 0.15
    return norm(fade_edges(roar + rumble, 2), 0.55)


def door():
    rng = np.random.default_rng(12)
    n = int(SR * 0.7)
    t = np.arange(n) / SR
    servo = sine(260 + 220 * np.minimum(1, t / 0.4), t) * 0.3 * np.minimum(1, t / 0.05) * (t < 0.45)
    air = filt(noise(n, rng), 800, 5000) * 0.35 * np.minimum(1, t / 0.05) * (t < 0.45)
    t2 = np.clip(t - 0.45, 0, None)
    clunk = (sine(95, t2) * np.exp(-t2 / 0.06) + filt(noise(n, rng), 300, 3000) * np.exp(-t2 / 0.015)) * (t >= 0.45)
    return norm(servo + air + clunk)


# ---- ambient loops (circular filtering + integer-cycle modulation => seamless) ---------------------

def wind(n, rng, lo, hi, dur, gust_cycles):
    t = np.arange(n) / SR
    w = filt(noise(n, rng), lo, hi)
    gust = 0.6 + 0.4 * sine(gust_cycles / dur, t) * sine(1.0 / dur, t, 0.7)
    return w * gust


def chirp(f0, f1, dur, rng):
    t = t_axis(dur)
    f = np.linspace(f0, f1, len(t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.sin(np.pi * t / dur) ** 2


def ambient_day():
    dur = 12.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(20)
    buf = wind(n, rng, 150, 1800, dur, 3) * 0.9
    buf += wind(n, rng, 1500, 4500, dur, 5) * 0.12
    # soft airy pad: slowly beating sines
    buf += (sine(220, t) + sine(220.5, t) + 0.5 * sine(330, t)) * 0.03 * (0.6 + 0.4 * sine(2.0 / dur, t))
    for at, f0, f1 in ((1.3, 2400, 3100), (1.5, 2600, 3300), (5.2, 1800, 2400), (8.4, 3000, 2500), (8.62, 3200, 2700), (10.1, 2200, 2900)):
        place(buf, chirp(f0, f1, 0.12, rng) * 0.1, at)
    return norm(buf, 0.5)


def ambient_night():
    dur = 12.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(21)
    buf = wind(n, rng, 60, 700, dur, 2) * 0.8
    drone = sine(55, t) + sine(55.5, t) * 0.8 + 0.4 * sine(82.5, t, 0.4)
    buf += drone * 0.1 * (0.7 + 0.3 * sine(1.0 / dur, t))
    # insect-like pulsed trills (gate = integer cycles)
    gate = (sine(14, t) > 0.2).astype(float)
    trill = sine(3400, t) * gate * (0.5 + 0.5 * sine(3.0 / dur, t)) ** 3
    buf += trill * 0.025
    gate2 = (sine(9, t, 1.0) > 0.4).astype(float)
    buf += sine(2700, t) * gate2 * (0.5 + 0.5 * sine(2.0 / dur, t, 2.0)) ** 4 * 0.02
    for at, f0, f1 in ((3.0, 420, 300), (9.0, 380, 270)):
        place(buf, chirp(f0, f1, 0.9, rng) * 0.06 * np.hanning(int(SR * 0.9)), at)
    return norm(buf, 0.45)


def storm_wind():
    dur = 8.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(31)
    buf = wind(n, rng, 80, 900, dur, 3) * 1.0
    buf += wind(n, rng, 600, 3500, dur, 5) * 0.45
    # sand hiss, gated by slow gusts
    hiss = filt(noise(n, rng), 3000, 9000) * (0.5 + 0.5 * sine(4.0 / dur, t, 1.3)) ** 2
    buf += hiss * 0.18
    return norm(buf, 0.6)


def place_wrap(buf, snd, at):
    """Adds snd at `at` seconds, wrapping the tail to the start (for seamless loops)."""
    i = int(at * SR) % len(buf)
    for k in range(0, len(snd), len(buf)):
        part = snd[k:k + len(buf)]
        idx = (np.arange(len(part)) + i) % len(buf)
        np.add.at(buf, idx, part)


def chime(f, dur, rng):
    """Bell-like crystal tone: inharmonic partials with long decays."""
    t = t_axis(dur)
    tone = sum(sine(f * r, t, rng.uniform(0, 6.28)) * a * np.exp(-t / (d * dur))
               for r, a, d in ((1.0, 1.0, 0.45), (2.76, 0.45, 0.25), (5.4, 0.2, 0.12), (8.93, 0.08, 0.06)))
    return tone * np.minimum(1, t / 0.004)


# ---- the planet's heartbeat and the landmarks -------------------------------------------------------

def heartbeat_thump():
    """A deep 'lub-dub' gravimetric pulse. Harmonics up to ~150 Hz so laptop speakers still carry it."""
    rng = np.random.default_rng(41)
    dur = 3.6
    n = int(SR * dur)
    t = np.arange(n) / SR
    buf = np.zeros(n)
    for at, amp, f0 in ((0.0, 1.0, 58.0), (0.38, 0.6, 50.0)):
        tt = np.clip(t - at, 0, None)
        f = 30.0 + (f0 - 30.0) * np.exp(-tt * 5.0)
        ph = 2 * np.pi * np.cumsum(f) / SR
        body = (np.sin(ph) + 0.9 * np.sin(2 * ph) + 0.7 * np.sin(3 * ph) + 0.45 * np.sin(4 * ph)) * np.exp(-tt / 0.45)
        buf += body * amp * (t >= at) * np.minimum(1, tt / 0.012)
    rumble = filt(noise(n, rng), 25, 260) * np.exp(-t / 1.1) * np.minimum(1, t / 0.08)
    buf += rumble * 0.5
    return norm(fade_edges(buf, 20), 0.85)


def landmark_hum():
    """Faint resonant hum of the black-stone monoliths (integer cycles in 6 s: seamless)."""
    dur = 6.0
    t = t_axis(dur)
    drone = sine(73.5, t) + 0.7 * sine(110.0, t, 0.4) + 0.5 * sine(110.5, t, 1.1) + 0.35 * sine(147.0, t, 2.0)
    drone *= 0.8 + 0.2 * sine(1.0 / dur, t)
    shimmer = (sine(880.0, t) + 0.6 * sine(1320.5, t, 0.7)) * (0.5 + 0.5 * sine(2.0 / dur, t, 1.3)) ** 3 * 0.06
    return norm(drone + shimmer, 0.5)


# ---- biome ambience loops (seamless: circular filters, integer-cycle modulation, wrapped events) ---------

def ambient_meadow():
    """Gentle breeze over the moss, a soft high rustle."""
    dur = 12.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(50)
    buf = wind(n, rng, 180, 1400, dur, 2) * 0.8
    buf += wind(n, rng, 2000, 6000, dur, 3) * 0.08
    for at in (2.1, 6.7, 9.9):
        place_wrap(buf, filt(noise(int(SR * 0.9), rng), 1500, 5000) * np.hanning(int(SR * 0.9)) * 0.1, at)
    return norm(buf, 0.4)


def ambient_grove():
    """Soft spore/insect hum: a pulsing low drone, fizzing spores and wet little pops."""
    dur = 12.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(51)
    hum = (sine(176.0, t) + 0.6 * sine(176.5, t, 0.5) + 0.3 * sine(264.0, t, 1.0)) * (0.6 + 0.4 * sine(1.5, t)) * 0.12
    fizz = filt(noise(n, rng), 3500, 7000) * (0.5 + 0.5 * sine(3.0 / dur, t, 0.8)) ** 2 * 0.15
    buf = hum + fizz + wind(n, rng, 100, 600, dur, 2) * 0.25
    for k in range(14):
        f = rng.uniform(500, 950)
        tt = t_axis(0.08)
        place_wrap(buf, sine(f * (1 + 0.6 * tt / 0.08), tt) * np.exp(-tt / 0.02) * np.minimum(1, tt / 0.003) * 0.12, rng.uniform(0, dur))
    return norm(buf, 0.4)


def ambient_badlands():
    """Dry wind through the rust canyons: gusts, a hollow whistle and blown grit."""
    dur = 12.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(52)
    buf = wind(n, rng, 70, 1100, dur, 3) * 1.0
    whistle = filt(noise(n, rng), 650, 820) * (0.5 + 0.5 * sine(2.0 / dur, t, 0.3)) ** 3 * 1.6
    grit = filt(noise(n, rng), 2500, 8000) * (0.5 + 0.5 * sine(3.0 / dur, t, 1.9)) ** 2 * 0.12
    return norm(buf + whistle + grit, 0.5)


def ambient_barrens():
    """Crystal resonance: sparse chimes over a glassy, slowly beating drone."""
    dur = 14.0
    n = int(SR * dur)
    t = np.arange(n) / SR
    rng = np.random.default_rng(53)
    buf = wind(n, rng, 300, 2500, dur, 2) * 0.18
    buf += (sine(587.0, t) + sine(587.5, t, 1.0) + 0.5 * sine(880.0, t, 2.0)) * 0.025 * (0.6 + 0.4 * sine(1.0 / dur, t))
    notes = (523.25, 587.33, 698.46, 783.99, 880.0, 1046.5)
    for k in range(9):
        place_wrap(buf, chime(rng.choice(notes), 3.5, rng) * rng.uniform(0.08, 0.16), rng.uniform(0, dur))
    return norm(buf, 0.4)


# id -> (generator, bus, volume_db, pitch_variation, loop, max_distance)
SOUNDS = {
    "footstep_ground": (footstep_ground, "SFX", -6.0, 0.12, False, 25.0),
    "gather_plant": (gather_plant, "SFX", -3.0, 0.08, False, 35.0),
    "gather_rock": (gather_rock, "SFX", -2.0, 0.08, False, 40.0),
    "gather_metal": (gather_metal, "SFX", -4.0, 0.06, False, 40.0),
    "item_pickup": (item_pickup, "SFX", -6.0, 0.03, False, 20.0),
    "craft_done": (craft_done, "SFX", -5.0, 0.0, False, 30.0),
    "build_place": (build_place, "SFX", -2.0, 0.06, False, 45.0),
    "build_remove": (build_remove, "SFX", -2.0, 0.06, False, 45.0),
    "scan_loop": (scan_loop, "SFX", -10.0, 0.0, True, 25.0),
    "scan_done": (scan_done, "SFX", -5.0, 0.0, False, 30.0),
    "ui_click": (ui_click, "SFX", -8.0, 0.03, False, 20.0),
    "creature_grazer": (creature_grazer, "SFX", -3.0, 0.15, False, 60.0),
    "creature_predator_growl": (creature_predator_growl, "SFX", 0.0, 0.1, False, 80.0),
    "creature_hit": (creature_hit, "SFX", -2.0, 0.1, False, 40.0),
    "player_hurt": (player_hurt, "SFX", -2.0, 0.06, False, 30.0),
    "low_oxygen_beep": (low_oxygen_beep, "SFX", -6.0, 0.0, False, 20.0),
    "machine_hum": (machine_hum, "SFX", -12.0, 0.0, True, 30.0),
    "door": (door, "SFX", -3.0, 0.05, False, 35.0),
    "ambient_day": (ambient_day, "Ambient", -6.0, 0.0, True, 0.0),
    "ambient_night": (ambient_night, "Ambient", -6.0, 0.0, True, 0.0),
    "thruster_loop": (thruster_loop, "SFX", -8.0, 0.0, True, 35.0),
    "storm_wind": (storm_wind, "Ambient", -4.0, 0.0, True, 0.0),
    "heartbeat_thump": (heartbeat_thump, "Ambient", -6.0, 0.0, False, 0.0),
    "landmark_hum": (landmark_hum, "Ambient", -8.0, 0.0, True, 32.0),
    "ambient_meadow": (ambient_meadow, "Ambient", -12.0, 0.0, True, 0.0),
    "ambient_grove": (ambient_grove, "Ambient", -12.0, 0.0, True, 0.0),
    "ambient_badlands": (ambient_badlands, "Ambient", -10.0, 0.0, True, 0.0),
    "ambient_barrens": (ambient_barrens, "Ambient", -12.0, 0.0, True, 0.0),
}


def write_wav(path, x):
    pcm = np.clip(x, -1, 1)
    pcm = (pcm * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def write_library():
    lines = ['[gd_resource type="Resource" script_class="SoundLibrary" load_steps=%d format=3]' % (len(SOUNDS) * 2 + 3), ""]
    lines.append('[ext_resource type="Script" path="res://game/environment/audio/sound_library.gd" id="lib"]')
    lines.append('[ext_resource type="Script" path="res://game/environment/audio/sound_def.gd" id="def"]')
    for i, sid in enumerate(SOUNDS):
        lines.append('[ext_resource type="AudioStream" path="res://assets/audio/%s.wav" id="w%d"]' % (sid, i))
    lines.append("")
    for i, (sid, (_, bus, vol, pv, loop, dist)) in enumerate(SOUNDS.items()):
        lines += ['[sub_resource type="Resource" id="s%d"]' % i, 'script = ExtResource("def")',
                  'id = "%s"' % sid, 'stream = ExtResource("w%d")' % i, 'bus = &"%s"' % bus,
                  "volume_db = %s" % vol, "pitch_variation = %s" % pv,
                  "loop = %s" % ("true" if loop else "false"), "max_distance = %s" % (dist if dist else 40.0), ""]
    refs = ", ".join('SubResource("s%d")' % i for i in range(len(SOUNDS)))
    lines += ["[resource]", 'script = ExtResource("lib")', "sounds = Array[ExtResource(\"def\")]([%s])" % refs, ""]
    with open(os.path.join(OUT, "sound_library.tres"), "w") as f:
        f.write("\n".join(lines))


def main():
    os.makedirs(OUT, exist_ok=True)
    only = [a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--only=")]
    for sid, row in SOUNDS.items():
        if only and sid not in only:
            continue
        x = row[0]()
        write_wav(os.path.join(OUT, sid + ".wav"), x)
        print("%-26s %6.2fs %5d KB" % (sid, len(x) / SR, len(x) * 2 // 1024))
    write_library()


if __name__ == "__main__":
    main()
