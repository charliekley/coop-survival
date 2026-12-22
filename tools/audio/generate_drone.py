#!/usr/bin/env python3
"""Sounds of the recon drone: a soft fan loop, launch and landing sweeps, and two short tones for a new tag and a
fading link. Noise and sine waves only.

    python3 tools/audio/generate_drone.py        # writes assets/audio/drone/*.wav and their table rows
"""
import os

import numpy as np

import generate_vehicles as gv
import sound_table

gv.OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "drone")
gv.rng = np.random.default_rng(43)


def fans():
    """Mostly moving air; the blade tone is low and its four voices drift apart so that it never whines."""
    t = gv.t_of(4.0)
    x = gv.band(t.size, 160, 900) * 0.8 + gv.band(t.size, 1000, 2400) * 0.12
    for f, a, w in ((118, 0.2, 0.25), (121, 0.18, 0.5), (124.5, 0.16, 0.75), (236, 0.08, 0.5)):
        x += a * np.sin(2 * np.pi * f * t + 0.8 * np.sin(2 * np.pi * w * t))
    return x


def tone(notes, each=0.09, gap=0.05):
    t = gv.t_of(len(notes) * (each + gap) + 0.12)
    x = np.zeros_like(t)
    for i, f in enumerate(notes):
        s = t - i * (each + gap)
        on = s >= 0
        x[on] += (np.sin(2 * np.pi * f * s[on]) + 0.2 * np.sin(4 * np.pi * f * s[on])) * np.clip(s[on] / 0.008, 0, 1) * np.exp(-s[on] / each)
    return x


def main():
    gv.save("fans", fans(), 0.7)
    gv.save("launch", gv.sweep(70, 210, 0.8, 0.04, 0.4))
    gv.save("land", gv.sweep(190, 60, 0.7, 0.02, 0.5))
    gv.save("tag", tone((660, 880)), 0.6)
    gv.save("warn", tone((520, 415)), 0.6)
    base = "res://assets/audio/drone/"
    sound_table.register("drone_fans", base + "fans.wav", "SFX", -17.0, True, 0.0, 32.0, 4.0)
    sound_table.register("drone_launch", base + "launch.wav", "SFX", -14.0, False, 0.03, 30.0, 5.0)
    sound_table.register("drone_land", base + "land.wav", "SFX", -14.0, False, 0.03, 30.0, 5.0)
    sound_table.register("drone_tag", base + "tag.wav", "UI", -20.0, False, 0.0, 0.0, 0.0)
    sound_table.register("drone_warn", base + "warn.wav", "UI", -14.0, False, 0.0, 0.0, 0.0)


if __name__ == "__main__":
    main()
