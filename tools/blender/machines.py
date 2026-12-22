"""Builds the later-tier machine models (docs/design/TECH_TREE.md "Machines by tier") with the detail kit in
machine_kit.py, in the same look as the everyday machines in base_machines.py. Exported to
assets/models/power/<id>.glb.

Run headless (Blender 4.x), then `godot --headless --path . --import`:
    blender -b -P tools/blender/machines.py -- [--only id,id]

Each .glb has an object "Model" (the static body, origin on the ground at the machine's centre, front
at -Y = Godot +Z) plus the moving parts the scene animates (game/power/machine_fx.gd), each with its
origin at its pivot: bioreactor "Stirrer" (and "Glass"), chem_lab "Centrifuge", arc_furnace "Gate",
wind_turbine "Rotor", geothermal_tap "Turbine", assembler "Arm", transfer_link "Ring", auto_sorter
"Drum". The pivots must match the part node positions in assets/models/power/<id>.tscn (Godot (x, y, z)
= Blender (x, -z, y)).
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import base_machines  # noqa: E402
import hardsurface as hs  # noqa: E402
from machine_kit import *  # noqa: E402,F403
from machine_kit import Kit, face, top, lerp3  # noqa: E402

import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

F = (FRAME, METAL, 0.0)
S = (STEEL, METAL, 0.0)
O = (ORANGE, PAINT, 0.0)
V = (VOID, MATTE, 0.0)
CULTURE = (0.34, 0.62, 0.22)
CHEM = (0.35, 0.75, 1.0)


def polar(deg, r, z=0.0):
    a = math.radians(deg)
    return (math.cos(a) * r, math.sin(a) * r, z)


# --- processors --------------------------------------------------------------------------------------

def bioreactor():
    k = Kit()
    k.base(1.58, 1.58, 0.11, 0.05)
    k.lathe([(0.70, 0.15), (0.72, 0.18), (0.72, 0.34), (0.68, 0.36), (0.68, 0.42), (0.62, 0.45), (0.57, 0.45)], IVORY, verts=24,
            bands={0: F, 2: O, 3: O, 4: F, 5: F, 90: V})
    # Culture: an opaque green column under a foam line; the glass wall is its own part.
    k.lathe([(0.565, 0.45), (0.565, 1.02), (0.54, 1.04), (0.30, 1.06), (0.0, 1.05)], CULTURE, verts=24, rm=GLASS, glow=0.16, caps=False,
            bands={1: (lerp3(CULTURE, IVORY, 0.45), MATTE, 0.10), 2: (lerp3(CULTURE, IVORY, 0.25), MATTE, 0.10)})
    for i in range(26):  # rising bubbles
        a = i * 137.5
        k.mark(face(a, 0.568, 0.50 + (i * 0.37 % 1.0) * 0.48), 0, 0, 0.026 + 0.012 * (i % 3), 0.026 + 0.012 * (i % 3), lerp3(CULTURE, IVORY, 0.6),
               glow=0.2, roll=45, out=0.003)
    for z in (0.47, 1.10, 1.73):
        k.lathe([(0.60, z - 0.04), (0.665, z - 0.035), (0.665, z + 0.035), (0.60, z + 0.04)], ORANGE if z == 1.10 else STEEL, verts=24, caps=False,
                rm=PAINT if z == 1.10 else METAL)
    for i in range(6):
        x, y, _ = polar(60 * i + 30, 0.655)
        k.box((x, y, 1.10), (0.055, 0.075, 1.30), FRAME, bev=0.010, rm=METAL, rot=(0, 0, 60 * i + 30))
        for z in (0.47, 1.10, 1.73):
            k.bolt(face(60 * i + 120, 0.682, z), 0, 0, 0.018)
    k.lathe([(0.60, 1.76), (0.70, 1.77), (0.70, 1.84), (0.64, 1.86), (0.52, 1.99), (0.30, 2.06), (0.20, 2.07), (0.20, 2.14), (0.13, 2.16)], IVORY, verts=24,
            bands={0: F, 1: F, 2: F, 5: S, 6: O, 7: S})
    for i in range(12):
        k.bolt(top(*polar(30 * i, 0.67, 1.845)), 0, 0, 0.018, 0.014)
    k.tube((0, 0, 2.14), (0, 0, 2.24), 0.10, FRAME, verts=12, rm=METAL)  # stirrer motor
    for i in range(6):
        k.box(polar(60 * i, 0.10, 2.19), (0.03, 0.012, 0.07), ALLOY, rm=METAL, rot=(0, 0, 60 * i))
    # Feed hopper on the shoulder, overflow and drain plumbing.
    k.box((0.37, 0.27, 2.02), (0.26, 0.26, 0.20), IVORY, bev=0.012, taper=(1.35, 1.35), rot=(0, 0, 36))
    k.box((0.37, 0.27, 2.135), (0.37, 0.37, 0.03), ORANGE, bev=0.008, rot=(0, 0, 36))
    k.hose([(-0.34, 0.38, 1.98), (-0.56, 0.56, 1.94), (-0.62, 0.60, 1.40), (-0.60, 0.58, 0.36), (-0.42, 0.44, 0.26)], 0.040, COPPER, verts=8, steps=3, rm=METAL)
    k.hose([(0.62, -0.28, 0.28), (0.78, -0.40, 0.30), (0.74, -0.52, 0.16)], 0.045, verts=8, steps=4)
    k.tube((0.70, -0.34, 0.33), (0.70, -0.34, 0.40), 0.014, ALLOY, verts=6, rm=METAL)
    k.ring((0.70, -0.34, 0.41), 0.055, 0.040, 0.014, ORANGE, verts=10)
    # Control pod on the front.
    f = face(0, 0.66, 0.60)
    k.box((0, 0, 0.05), (0.44, 0.34, 0.12), IVORY, bev=0.014, m=f)
    p = f @ Matrix.Translation((0, 0, 0.109))
    k.screen(p, -0.055, 0.02, 0.24, 0.20, "graph", GREEN, AMBER)
    k.gauge(p, 0.14, 0.07, 0.045)
    k.lamp_socket(p, 0.14, -0.045, 0.036)
    k.mark(p, 0, -0.135, 0.38, 0.022, ORANGE)
    st = Kit()
    st.tube((0, 0, 0.10), (0, 0, 1.18), 0.035, ALLOY, verts=8, rm=METAL)
    for j in range(3):
        for i in range(2):
            m = Matrix.Rotation(math.radians(180 * i + 60 * j), 4, "Z")
            st.box((0.24, 0, 0.26 + j * 0.20), (0.44, 0.022, 0.09), ORANGE if j == 1 else STEEL, rm=METAL, rot=(28, 0, 0), m=m)
        st.tube((0, 0, 0.22 + j * 0.20), (0, 0, 0.30 + j * 0.20), 0.055, FRAME, verts=8, rm=METAL)
    g = Kit()
    g.lathe([(0.60, 0.48), (0.60, 1.74)], (1, 1, 1), verts=24, caps=False)
    return k, {"Stirrer": (st, (0, 0, 0.9)), "Glass": (g, (0, 0, 0))}


def chem_lab():
    k = Kit()
    k.base(1.80, 1.00, 0.11, 0.05)
    k.box((0, 0, 0.60), (1.68, 0.86, 0.88), FRAME, rm=METAL)
    f = face(0, 0.43, 0.58)
    # Front: reagent drawers left, screen and dosing panel centre, vented door right.
    for i in range(2):
        for j in range(4):
            u, v = -0.68 + i * 0.27, -0.29 + j * 0.195
            k.plate(f, u, v, 0.255, 0.180, 0.020, IVORY if (i + j) % 3 else BONE, bev=0.007)
            k.mark(f, u, v + 0.045, 0.12, 0.026, FRAME, out=0.0215)
            k.mark(f, u, v - 0.03, 0.08, 0.04, (CHEM, AMBER, GREEN, ORANGE)[(i * 3 + j) % 4], out=0.0215)
    k.panels(f @ Matrix.Translation((0.03, 0, 0)), 0.58, 0.78, 1, [1, 1.3], STEEL, t=0.018, bev=0.008)
    p = f @ Matrix.Translation((0, 0, 0.017))
    k.screen(p, 0.03, 0.17, 0.42, 0.24, "graph", CHEM)
    k.gauge(p, -0.12, -0.13, 0.055)
    k.gauge(p, 0.03, -0.13, 0.055)
    k.lamp_socket(p, 0.17, -0.13, 0.036)
    k.buttons(p, 0.03, -0.27, [AMBER, GREEN, HOT, IVORY], pitch=0.09, s=0.045)
    k.panels(f @ Matrix.Translation((0.58, 0, 0)), 0.48, 0.78, 1, 1, IVORY, t=0.020, bev=0.008)
    k.vent(f @ Matrix.Translation((0, 0, 0.019)), 0.58, 0.12, 0.34, 0.34, 7)
    k.handle(f @ Matrix.Translation((0, 0, 0.019)), 0.40, -0.18, 0.18, ALLOY, vertical=True)
    k.mark(f, 0.60, -0.29, 0.30, 0.05, ORANGE, out=0.0215)
    for side in (90, -90):
        m = face(side, 0.84, 0.58)
        k.panels(m, 0.80, 0.78, 1, [1, 1.4], IVORY, t=0.014)
        k.mark(m, 0, 0.02, 0.6, 0.03, ORANGE, out=0.0155)
    k.box((0, 0, 1.065), (1.80, 0.98, 0.055), STEEL, bev=0.014, rm=METAL)
    k.box((0, -0.02, 1.095), (1.70, 0.86, 0.012), FRAME, rm=GLASS)
    # Fume hood: an open cabinet with glassware inside, light bar and extractor.
    x0, w, d = -0.46, 0.80, 0.58
    k.box((x0, 0.42, 1.44), (w, 0.03, 0.70), BONE)
    for s in (-1, 1):
        k.box((x0 + s * (w / 2 - 0.025), 0.15, 1.44), (0.05, d, 0.70), IVORY, bev=0.010)
    k.box((x0, 0.15, 1.80), (w + 0.05, d + 0.05, 0.10), IVORY, bev=0.018)
    k.mark(face(0, 0.166, 1.80, at=(x0, 0)), 0, 0, 0.62, 0.034, ORANGE)
    k.mark(top(x0, 0.0, 1.10) @ Matrix.Rotation(0, 4, "X"), 0, 0.15, 0.68, 0.50, VOID, out=0.004)
    k.box((x0, -0.08, 1.735), (0.66, 0.05, 0.022), CHEM, glow=LAMP)
    k.box((x0, 0.30, 1.40), (0.70, 0.20, 0.018), ALLOY, rm=METAL)
    for i, c in enumerate((CHEM, AMBER, GREEN)):  # flasks on the floor of the hood
        x = x0 - 0.22 + i * 0.22
        k.lathe([(0.075, 1.105), (0.085, 1.13), (0.055, 1.19), (0.024, 1.23), (0.024, 1.285), (0.032, 1.29)], lerp3(c, IVORY, 0.15), verts=10, at=(x, 0.06),
                rm=GLASS, glow=0.22, bands={2: ((0.72, 0.80, 0.82), GLASS, 0.0), 3: ((0.72, 0.80, 0.82), GLASS, 0.0), 4: (ORANGE, PAINT, 0.0)})
    for i in range(7):  # test tubes on the shelf
        c = (GREEN, CHEM, AMBER, RED)[i % 4]
        k.tube((x0 - 0.27 + i * 0.09, 0.30, 1.41), (x0 - 0.27 + i * 0.09, 0.30, 1.47 + 0.012 * (i % 3)), 0.020, c, verts=6, rm=GLASS, glow=0.18)
        k.tube((x0 - 0.27 + i * 0.09, 0.30, 1.47 + 0.012 * (i % 3)), (x0 - 0.27 + i * 0.09, 0.30, 1.54), 0.021, (0.74, 0.82, 0.84), verts=6, rm=GLASS)
    k.lathe([(0.15, 1.84), (0.15, 1.90), (0.10, 1.92), (0.10, 2.06), (0.13, 2.07), (0.13, 2.10), (0.08, 2.10)], STEEL, verts=12, rm=METAL, at=(x0, 0.24),
            bands={1: O, 5: V, 90: V})
    # Centrifuge well on the right (the rotor is the moving part), pipette stand behind.
    k.lathe([(0.34, 1.095), (0.34, 1.15), (0.30, 1.17), (0.285, 1.17), (0.285, 1.105)], IVORY, verts=20, at=(0.55, -0.05), caps=False,
            bands={1: O, 2: F, 3: F})
    k.mark(top(0.55, -0.05, 1.102), 0, 0, 0.44, 0.44, VOID, out=0.002)
    k.box((0.55, 0.36, 1.30), (0.46, 0.10, 0.40), IVORY, bev=0.014)
    b = face(0, -0.31, 1.32, at=(0.55, 0))
    k.screen(b, 0, 0.03, 0.34, 0.20, "rows", CHEM)
    k.mark(b, 0, -0.145, 0.36, 0.022, ORANGE)
    for x in (0.34, 0.58):  # gas bottles strapped at the back
        k.bottle(x, 0.575, 0.18, 0.74, 0.095, BONE if x < 0.5 else ORANGE, CHEM)
    k.box((0.46, 0.66, 0.62), (0.46, 0.03, 0.05), FRAME, rm=METAL)
    c = Kit()
    c.lathe([(0.25, 0.0), (0.26, 0.03), (0.22, 0.075), (0.07, 0.09), (0.07, 0.13), (0.03, 0.14)], ALLOY, verts=16, rm=METAL, bands={3: O, 4: O})
    for i in range(6):
        a = 60 * i
        m = Matrix.Translation(polar(a, 0.155, 0.07)) @ Matrix.Rotation(math.radians(a), 4, "Z") @ Matrix.Rotation(math.radians(24), 4, "Y")
        c.tube((0, 0, 0), (0, 0, 0.09), 0.036, FRAME, verts=8, rm=METAL, m=m)
        c.tube((0, 0, 0.09), (0, 0, 0.115), 0.028, CHEM if i % 2 else AMBER, verts=8, glow=0.25, m=m)
    return k, {"Centrifuge": (c, (0.55, -0.05, 1.12))}


def arc_furnace():
    k = Kit()
    k.base(1.98, 1.98, 0.14, 0.05)
    # Vessel: banded shell with cooling ribs, slag skirt, domed roof.
    k.lathe([(0.84, 0.19), (0.88, 0.22), (0.88, 0.34), (0.83, 0.37), (0.83, 0.92), (0.88, 0.94), (0.88, 1.04), (0.82, 1.06), (0.82, 1.18), (0.87, 1.20), (0.87, 1.28),
             (0.74, 1.38), (0.52, 1.47), (0.30, 1.50)], STEEL, verts=24, rm=METAL,
            bands={0: F, 1: F, 2: F, 4: O, 5: O, 6: O, 7: F, 8: F, 9: F, 10: (IVORY, PAINT, 0.0), 11: (IVORY, PAINT, 0.0), 12: F, 90: F})
    for i in range(24):
        a = 15 * i + 7.5
        if 40 < a % 360 < 320:  # leave the mouth free
            m = face(a, 0.83, 0.645)
            k.plate(m, 0, 0, 0.055, 0.50, 0.035, IVORY if i % 4 == 0 else STEEL, rm=METAL, bev=0.0)
    for i in range(12):
        k.bolt(face(30 * i + 15, 0.87, 1.24), 0, 0, 0.022, 0.014)
    # Mouth: heavy jambs, glowing throat, pouring lip; the gate slides up between the jambs.
    m = face(0, 0.80, 0.0)
    k.box((0, 0.64, 0.045), (0.98, 0.62, 0.12), FRAME, bev=0.012, rm=METAL, m=m)
    k.mark(m, 0, 0.62, 0.78, 0.42, HOT, glow=FIRE, out=0.107)
    for i in range(3):
        k.mark(m, -0.2 + i * 0.2, 0.52, 0.12, 0.18, AMBER, glow=FIRE, out=0.109, roll=20 - 20 * i)
    for s in (-1, 1):
        k.box((s * 0.52, 0.80, 0.12), (0.12, 1.18, 0.22), STEEL, bev=0.014, rm=METAL, m=m)
        k.box((s * 0.455, 0.80, 0.18), (0.022, 1.12, 0.04), ALLOY, rm=BARE, m=m)
        for v in (0.32, 0.62, 0.92, 1.22):
            k.bolt(m @ Matrix.Translation((0, 0, 0.229)), s * 0.52, v, 0.018)
    k.box((0, 1.41, 0.13), (1.18, 0.10, 0.20), IVORY, bev=0.014, m=m)
    k.hazard(m @ Matrix.Translation((0, 0, 0.23)), 0, 1.41, 0.80, 0.055, 9)
    k.lamp_socket(m @ Matrix.Translation((0, 0, 0.229)), 0.50, 1.41, 0.034)
    k.box((0, 0.33, 0.17), (0.86, 0.09, 0.24), STEEL, bev=0.012, rm=METAL, m=m)
    k.box((0, 0.30, 0.255), (0.34, 0.05, 0.13), FRAME, bev=0.010, rm=METAL, m=m, rot=(24, 0, 0))
    # Three graphite electrodes in clamps, held by arms on the rear mast.
    k.box((0, 0.80, 1.55), (0.20, 0.16, 1.80), IVORY, bev=0.016)
    k.box((0, 0.80, 0.70), (0.34, 0.26, 0.22), ORANGE, bev=0.014)
    for i in range(3):
        x, y, _ = polar(120 * i + 90, 0.27)
        k.lathe([(0.13, 1.47), (0.13, 1.54), (0.10, 1.55)], ORANGE, verts=12, at=(x, y))
        k.lathe([(0.101, 1.552), (0.101, 1.575)], HOT, verts=12, at=(x, y), glow=LAMP, caps=False)
        k.lathe([(0.072, 1.55), (0.072, 2.30), (0.055, 2.33), (0.055, 2.42), (0.03, 2.45)], (0.30, 0.31, 0.34), verts=10, at=(x, y), rm=METAL)
        z = 2.02 + 0.11 * i
        k.box((x, y, z), (0.21, 0.21, 0.09), COPPER, bev=0.014, rm=METAL)
        k.bar((x, y + 0.08, z), (x * 0.25, 0.80, z), 0.075, 0.075, STEEL, rm=METAL, bev=0.008)
    k.box((0, 0.80, 2.42), (0.26, 0.22, 0.06), FRAME, bev=0.010, rm=METAL)
    # Transformer on the right rear corner with finned radiator and bus cables.
    k.box((0.74, 0.70, 0.56), (0.44, 0.50, 0.74), IVORY, bev=0.018)
    r = face(90, 0.96, 0.56, at=(0, 0.70))
    for i in range(6):
        k.plate(r, -0.19 + i * 0.076, 0.03, 0.030, 0.54, 0.030, STEEL, rm=METAL)
    t = face(0, -0.45, 0.56, at=(0.74, 0))
    k.screen(t, 0, 0.18, 0.26, 0.15, "bars", AMBER, HOT)
    k.gauge(t, 0, -0.03, 0.055)
    k.mark(t, 0, -0.16, 0.18, 0.16, AMBER)
    k.mark(t, 0.012, -0.135, 0.028, 0.075, VOID, out=0.004, shear=0.035)
    k.mark(t, -0.012, -0.185, 0.028, 0.075, VOID, out=0.004, shear=0.035)
    for i in range(3):
        x = 0.60 + i * 0.14
        k.lathe([(0.030, 0.93), (0.055, 0.95), (0.030, 0.98), (0.050, 1.0), (0.020, 1.04)], BONE, verts=8, at=(x, 0.70))
        k.hose([(x, 0.70, 1.03), (x * 0.9, 0.86, 1.40), (0.22, 0.92, 1.80 + 0.1 * i), (0.06, 0.88, 2.02 + 0.11 * i)], 0.030, steps=3, clamps=False)
    g = Kit()
    g.box((0, 0, 0), (0.88, 0.055, 0.44), FRAME, bev=0.012, rm=METAL)
    f = face(0, 0.026, 0)
    for i in range(3):
        g.plate(f, 0, -0.14 + i * 0.14, 0.82, 0.115, 0.026, STEEL if i else ORANGE, bev=0.008, rm=METAL)
        for s in (-1, 1):
            g.bolt(f @ Matrix.Translation((0, 0, 0.025)), s * 0.36, -0.14 + i * 0.14, 0.016)
    g.box((0, 0.07, 0.03), (0.28, 0.075, 0.025), FRAME, bev=0.008, rm=METAL, m=f)
    g.mark(f, 0, 0.07, 0.21, 0.030, HOT, glow=SCREEN, out=0.044)
    return k, {"Gate": (g, (0, -0.975, 0.62))}


# --- power -------------------------------------------------------------------------------------------

def wind_turbine():
    k = Kit()
    k.base(1.10, 1.10, 0.11, 0.05)
    for i in range(4):  # gusseted foot
        k.box(polar(45 + 90 * i, 0.28, 0.33), (0.26, 0.035, 0.34), STEEL, rm=METAL, rot=(0, 0, 45 + 90 * i))
    k.lathe([(0.32, 0.15), (0.32, 0.20), (0.21, 0.22), (0.20, 0.55), (0.185, 1.55), (0.21, 1.56), (0.21, 1.66), (0.18, 1.67), (0.155, 3.15), (0.18, 3.16),
             (0.18, 3.26), (0.15, 3.27), (0.125, 4.75), (0.15, 4.76), (0.15, 4.86), (0.12, 4.87), (0.105, 5.30), (0.17, 5.33), (0.17, 5.40)], IVORY, verts=14,
            bands={0: F, 1: F, 4: O, 5: O, 6: O, 8: F, 9: F, 10: F, 12: O, 13: O, 14: O, 16: F, 17: F})
    # Ladder up the back.
    for s in (-1, 1):
        k.bar((s * 0.10, 0.27, 0.40), (s * 0.10, 0.17, 5.20), 0.018, 0.026, STEEL, rm=METAL)
    for i in range(18):
        t = (i + 0.5) / 18
        k.box((0, 0.27 - 0.10 * t, 0.40 + 4.8 * t), (0.20, 0.014, 0.016), ALLOY, rm=METAL)
    # Inverter cabinet on the front.
    k.box((0, -0.28, 0.62), (0.44, 0.26, 0.66), IVORY, bev=0.018)
    f = face(0, 0.41, 0.62)
    k.screen(f, 0, 0.17, 0.26, 0.15, "dial", MINT)
    k.lamp_socket(f, 0.13, 0.02, 0.034)
    k.buttons(f, -0.05, 0.02, [ORANGE, IVORY], pitch=0.07, s=0.038, glow=0.0)
    k.vent(f, 0, -0.16, 0.30, 0.18, 4)
    k.mark(f, 0, 0.29, 0.36, 0.022, ORANGE)
    k.hose([(0.20, -0.22, 0.40), (0.33, -0.16, 0.36), (0.36, 0.05, 0.18)], 0.026, steps=4)
    # Nacelle: faired pod with cooling slots, spine stripe, tail vane and anemometer.
    n = Matrix.Translation((0, 0.06, 5.60)) @ Matrix.Rotation(math.pi / 2, 4, "X")
    k.lathe([(0.15, 0.62), (0.21, 0.56), (0.245, 0.35), (0.245, -0.10), (0.20, -0.42), (0.10, -0.56)][::-1], IVORY, verts=14, m=n, bands={0: S, 4: F, 90: F})
    k.box((0, 0.02, 5.845), (0.10, 0.66, 0.025), ORANGE, bev=0.006)
    k.box((0, 0.0, 5.42), (0.28, 0.34, 0.08), FRAME, bev=0.012, rm=METAL)
    for s in (-1, 1):
        for i in range(4):
            k.box((s * 0.236, 0.02 + i * 0.075, 5.62), (0.014, 0.036, 0.16), VOID, rm=MATTE)
    k.box((0, 0.66, 5.80), (0.028, 0.34, 0.46), ORANGE, bev=0.010, taper=(1.0, 0.62))
    k.box((0, 0.66, 5.60), (0.036, 0.36, 0.06), FRAME, bev=0.008, rm=METAL)
    k.tube((0, 0.28, 5.85), (0, 0.28, 6.08), 0.014, ALLOY, verts=6, rm=METAL)
    for i in range(3):
        x, y, _ = polar(120 * i, 0.075)
        k.tube((x, y + 0.28, 6.055), (x, y + 0.28, 6.095), 0.026, IVORY, verts=6, r2=0.012)
        k.bar((0, 0.28, 6.075), (x, y + 0.28, 6.075), 0.008, 0.008, ALLOY, rm=METAL)
    k.tube((0, -0.12, 5.85), (0, -0.12, 5.91), 0.032, RED, verts=8, r2=0.022, glow=LAMP)
    # Rotor: spinner and three twisted, tapered blades with orange tips.
    r = Kit()
    axis = Matrix.Rotation(math.pi / 2, 4, "X")
    r.lathe([(0.19, -0.13), (0.20, -0.06), (0.185, 0.08), (0.12, 0.20), (0.0, 0.27)], ORANGE, verts=14, m=axis, bands={0: F}, caps=True)
    prof = [(-0.5, 0.0), (-0.22, 0.5), (0.20, 0.36), (0.5, 0.0), (0.20, -0.22), (-0.22, -0.36)]
    stations = [(0.14, 0.13, 0.075, 40), (0.24, 0.25, 0.060, 32), (0.45, 0.235, 0.045, 22), (0.75, 0.185, 0.032, 14), (0.98, 0.145, 0.024, 9), (1.16, 0.085, 0.014, 6)]
    for b in range(3):
        bm = bmesh.new()
        rot = Matrix.Rotation(math.radians(120 * b + 90), 4, "Y")
        rings = []
        for z, chord, thick, twist in stations:
            tw = Matrix.Rotation(math.radians(twist), 4, "Z")
            rings.append([bm.verts.new(rot @ (tw @ Vector((x * chord, y * thick, 0)) + Vector((0, 0, z)))) for x, y in prof])
        for a, c in zip(rings, rings[1:]):
            for i in range(6):
                j = (i + 1) % 6
                bm.faces.new((a[i], a[j], c[j], c[i]))
        bm.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        r.add(hs.obj_from_bm(bm, "blade"), IVORY)
        for li, loop in enumerate(r.parts[-1].data.loops):  # painted tip
            if r.parts[-1].data.vertices[loop.vertex_index].co.length > 0.97:
                r.parts[-1].data.color_attributes["Col"].data[li].color = (*ORANGE, 0.0)
    return k, {"Rotor": (r, (0, -0.62, 5.6))}


def geothermal_tap():
    k = Kit()
    k.lathe([(1.08, 0.0), (1.08, 0.08), (1.02, 0.11), (0.98, 0.20), (0.62, 0.26), (0.56, 0.30)], FRAME, verts=24, rm=METAL, bands={2: O, 3: S, 4: S})
    for i in range(12):
        k.tube(polar(30 * i, 0.90, 0.20), polar(30 * i, 0.90, 0.255), 0.038, ALLOY, verts=6, rm=METAL)
    # Heat exchanger: finned column with a glowing core band, insulated upper drum.
    k.lathe([(0.54, 0.28), (0.54, 0.38), (0.44, 0.40), (0.44, 0.78), (0.42, 0.79), (0.42, 0.95), (0.44, 0.96), (0.44, 1.30), (0.56, 1.33), (0.56, 1.43), (0.50, 1.45),
             (0.50, 1.66), (0.64, 1.76), (0.66, 1.80), (0.66, 1.88)], IVORY, verts=20,
            bands={0: O, 1: F, 2: S, 3: F, 4: (HOT, LIT, FIRE), 5: F, 6: S, 7: F, 8: O, 9: F, 12: F, 13: F, 90: V})
    for i in range(16):
        a = 22.5 * i
        for z in (0.59, 1.13):
            k.box(polar(a, 0.48, z), (0.10, 0.022, 0.32), ALLOY if i % 2 else STEEL, rm=METAL, rot=(0, 0, a))
        if i % 2 == 0:
            k.box(polar(a + 11, 0.45, 0.87), (0.05, 0.030, 0.20), FRAME, rm=METAL, rot=(0, 0, a + 11))
    # Turbine cage on top: open shroud on struts so the wheel shows.
    k.ring((0, 0, 2.21), 0.68, 0.60, 0.07, IVORY, verts=24)
    k.lathe([(0.685, 2.195), (0.685, 2.225)], ORANGE, verts=24, caps=False)
    k.ring((0, 0, 1.92), 0.68, 0.58, 0.08, STEEL, verts=24, rm=METAL)
    for i in range(8):
        k.box(polar(45 * i, 0.64, 2.07), (0.05, 0.055, 0.24), FRAME, rm=METAL, rot=(0, 0, 45 * i))
    k.mark(top(0, 0, 1.885), 0, 0, 0.8, 0.8, VOID, out=0.0)
    # Four steam risers with flanges; two carry hand wheels.
    for i in range(4):
        a = 45 + 90 * i
        k.hose([polar(a, 0.40, 1.55), polar(a, 0.76, 1.50), polar(a, 0.86, 1.25), polar(a, 0.86, 0.75), polar(a, 0.86, 0.20)], 0.070, COPPER, verts=8, steps=2,
               rm=METAL, clamps=False)
        for z in (0.30, 0.72, 1.18):
            k.ring(polar(a, 0.86, z), 0.105, 0.060, 0.045, FRAME if z != 0.72 else ORANGE, verts=12, rm=METAL)
        if i % 2 == 0:
            m = face(a + 90, 0.93, 0.95)
            k.tube((0, 0, 0), (0, 0, 0.10), 0.018, ALLOY, verts=6, rm=METAL, m=m)
            w = m @ Matrix.Translation((0, 0, 0.10))
            k.lathe([(0.085, -0.010), (0.105, -0.010), (0.105, 0.010), (0.085, 0.010), (0.085, -0.010)], RED, verts=12, caps=False, m=w)
            k.box((0, 0, 0), (0.19, 0.018, 0.012), RED, m=w)
            k.box((0, 0, 0), (0.018, 0.19, 0.012), RED, m=w)
    # Instrument cabinet at the front.
    k.box((0.0, -0.80, 0.52), (0.46, 0.30, 0.58), IVORY, bev=0.018)
    f = face(0, 0.95, 0.52)
    k.screen(f, 0, 0.14, 0.30, 0.17, "graph", AMBER, HOT)
    k.gauge(f, -0.11, -0.06, 0.052)
    k.gauge(f, 0.01, -0.06, 0.052)
    k.lamp_socket(f, 0.13, -0.06, 0.036)
    k.hazard(f, 0, -0.20, 0.36, 0.055, 5)
    k.hose([(0.14, -0.66, 0.78), (0.15, -0.62, 0.98), (0.12, -0.42, 1.08)], 0.028, steps=4)
    t = Kit()
    t.lathe([(0.15, -0.10), (0.16, -0.04), (0.15, 0.04), (0.08, 0.09), (0.0, 0.10)], ORANGE, verts=14, bands={0: F})
    for i in range(12):
        m = Matrix.Rotation(math.radians(30 * i), 4, "Z")
        t.box((0.345, 0, -0.01), (0.42, 0.13, 0.014), ALLOY if i % 2 else BONE, rm=METAL, rot=(34, 0, 0), m=m)
    t.ring((0, 0, -0.01), 0.575, 0.555, 0.05, STEEL, verts=20, rm=METAL)
    return k, {"Turbine": (t, (0, 0, 2.10))}


def power_cell_charger():
    k = Kit()
    k.base(1.00, 0.80, 0.10, 0.05)
    k.box((0, 0.03, 0.72), (0.88, 0.60, 1.14), FRAME, bev=0.012, rm=METAL)
    for s in (-1, 1):
        m = face(90 * s, 0.44, 0.72, at=(0, 0.03))
        k.panels(m, 0.56, 1.06, 1, [1, 2], IVORY, t=0.020, bev=0.009)
        k.vent(m @ Matrix.Translation((0, 0, 0.019)), 0, 0.16, 0.36, 0.34, 6)
        k.mark(m, 0, -0.36, 0.40, 0.030, ORANGE, out=0.0215)
    # Front frame around four cell bays; every bay has its own cell, clamp and charge ticks.
    f = face(0, 0.27, 0.0)
    k.plate(f, 0, 0.285, 0.92, 0.21, 0.10, IVORY, bev=0.014)
    k.plate(f, 0, 1.17, 0.92, 0.26, 0.10, IVORY, bev=0.014)
    for i in range(5):
        k.plate(f, -0.43 + i * 0.215, 0.715, 0.060, 0.66, 0.10, IVORY if i in (0, 4) else STEEL, bev=0.010)
    k.mark(f, 0, 0.715, 0.84, 0.66, VOID, out=0.002)
    for i in range(4):
        x = -0.3225 + i * 0.215
        k.box((x, -0.30, 0.42), (0.145, 0.10, 0.055), ORANGE, bev=0.008)
        k.lathe([(0.048, 0.445), (0.058, 0.46), (0.058, 0.54), (0.050, 0.545), (0.050, 0.86), (0.058, 0.865), (0.058, 0.92), (0.030, 0.94), (0.030, 0.97)], IVORY, verts=12,
                at=(x, -0.31), bands={0: F, 1: F, 2: F, 3: (MINT, LIT, 0.36), 4: F, 5: F, 6: F, 7: (COPPER, METAL, 0.0)})
        for j in range(2):  # cage strips over the lit cell
            k.box((x, -0.3625, 0.64 + j * 0.12), (0.085, 0.012, 0.022), FRAME, rm=METAL)
        k.box((x, -0.30, 1.00), (0.11, 0.09, 0.055), STEEL, bev=0.008, rm=METAL)
    p = f @ Matrix.Translation((0, 0, 0.099))
    k.screen(p, -0.10, 1.175, 0.50, 0.14, "bars", MINT)
    k.lamp_socket(p, 0.30, 1.21, 0.036)
    k.buttons(p, 0.30, 1.125, [ORANGE, IVORY], pitch=0.06, s=0.036, glow=0.0)
    k.hazard(p, 0, 0.27, 0.62, 0.070, 8)
    # Lid with a carry handle and terminals, bus bars down the back.
    k.box((0, 0.0, 1.325), (0.94, 0.72, 0.060), STEEL, bev=0.016, rm=METAL)
    for i in range(5):
        k.box((0, -0.12 + i * 0.085, 1.362), (0.44, 0.036, 0.026), FRAME, rm=METAL)
    for s in (-1, 1):
        k.tube((s * 0.34, 0.12, 1.35), (s * 0.34, 0.12, 1.39), 0.055, ORANGE if s > 0 else FRAME, verts=10)
        k.tube((s * 0.34, 0.12, 1.39), (s * 0.34, 0.12, 1.42), 0.028, COPPER, verts=8, rm=METAL)
        k.hose([(s * 0.34, 0.12, 1.41), (s * 0.34, 0.32, 1.44), (s * 0.30, 0.42, 1.20), (s * 0.28, 0.38, 0.30)], 0.024, steps=4, clamps=False)
    return k, {}


# --- automation --------------------------------------------------------------------------------------

def assembler():
    k = Kit()
    k.base(2.00, 1.60, 0.11, 0.05)
    # Rear cabinet and deck.
    k.box((0, 0.24, 0.42), (1.84, 1.00, 0.52), FRAME, rm=METAL)
    k.panels(face(180, 0.74, 0.42), 1.8, 0.48, 4, 1, IVORY, t=0.016)
    for s in (-1, 1):
        m = face(90 * s, 0.92, 0.42, at=(0, 0.24))
        k.panels(m, 0.96, 0.48, 2, 1, IVORY, t=0.018, bev=0.008)
        k.vent(m @ Matrix.Translation((0, 0, 0.017)), -0.24 * s, 0, 0.32, 0.28, 5)
    k.box((0, 0.24, 0.705), (1.92, 1.06, 0.06), STEEL, bev=0.014, rm=METAL)
    # Conveyor across the front with rollers, side rails and work pieces.
    k.box((0, -0.52, 0.40), (1.84, 0.36, 0.40), FRAME, rm=METAL)
    f = face(0, 0.70, 0.40)
    k.panels(f, 1.80, 0.36, [1.3, 1, 1, 1.3], 1, IVORY, t=0.020, bev=0.008)
    p = f @ Matrix.Translation((0, 0, 0.019))
    k.screen(p, -0.64, 0.0, 0.32, 0.18, "rows", AMBER, MINT)
    k.lamp_socket(p, -0.27, 0.04, 0.034)
    k.buttons(p, -0.20, -0.06, [ORANGE, MINT, IVORY], pitch=0.07, s=0.040)
    k.vent(p, 0.20, 0, 0.28, 0.20, 5)
    k.hazard(p, 0.64, -0.08, 0.40, 0.06, 6)
    k.mark(p, 0.64, 0.05, 0.30, 0.08, FRAME)
    k.mark(p, 0.56, 0.05, 0.08, 0.04, ORANGE, out=0.004)
    k.box((0, -0.52, 0.645), (1.86, 0.30, 0.05), RUBBER, rm=MATTE)
    for i in range(18):
        k.mark(top(-0.86 + i * 0.101, -0.52, 0.6705), 0, 0, 0.012, 0.28, STEEL, out=0.001)
    for s in (-1, 1):
        k.box((0, -0.52 + s * 0.165, 0.665), (1.90, 0.035, 0.075), ORANGE, bev=0.008)
        k.tube((s * 0.93, -0.67, 0.640), (s * 0.93, -0.37, 0.640), 0.045, ALLOY, verts=10, rm=BARE)
    for x, c in ((-0.62, STEEL), (-0.28, ALLOY)):
        k.box((x, -0.52, 0.715), (0.19, 0.17, 0.09), c, bev=0.012, rm=METAL)
        k.tube((x, -0.52, 0.755), (x, -0.52, 0.785), 0.045, ORANGE if c is STEEL else COPPER, verts=10)
    k.box((0.27, -0.52, 0.690), (0.22, 0.20, 0.035), FRAME, bev=0.008, rm=METAL)  # placing fixture under the arm
    for a in range(4):
        k.box((0.27 + (0.09 if a % 2 else -0.09), -0.52 + (0.08 if a > 1 else -0.08), 0.718), (0.03, 0.03, 0.03), ORANGE)
    # Arm pedestal, parts bins on the right, component reels on the left.
    k.lathe([(0.25, 0.73), (0.25, 0.77), (0.19, 0.80), (0.17, 0.92), (0.20, 0.93), (0.20, 0.97)], IVORY, verts=16, at=(0, 0.10), bands={0: F, 1: F, 3: F, 4: O})
    for j, c in enumerate((COPPER, ALLOY)):
        y = 0.10 + j * 0.30
        k.box((0.70, y, 0.765), (0.30, 0.26, 0.07), FRAME, bev=0.010, rm=METAL)
        k.mark(top(0.70, y, 0.801), 0, 0, 0.25, 0.21, VOID, out=0.001)
        for i in range(6):
            k.box((0.62 + (i % 3) * 0.08, y - 0.05 + (i // 3) * 0.10, 0.815), (0.052, 0.06, 0.035), c, rot=(0, 0, 13 * i), rm=METAL)
    for j in range(3):
        y = 0.22 + j * 0.17
        k.tube((-0.78, y - 0.05, 0.90), (-0.78, y + 0.05, 0.90), 0.13, (ORANGE, COPPER, BONE)[j], verts=12, rm=MATTE)
        for s in (-1, 1):
            k.tube((-0.78, y + s * 0.05, 0.90), (-0.78, y + s * 0.062, 0.90), 0.155, STEEL, verts=12, rm=METAL)
    k.bar((-0.78, 0.12, 0.90), (-0.78, 0.68, 0.90), 0.05, 0.05, FRAME, rm=METAL)
    # Gantry frame at the back: tool rail, light bar, hanging nut-runner.
    for s in (-1, 1):
        k.box((s * 0.88, 0.62, 1.26), (0.11, 0.12, 1.06), STEEL, bev=0.014, rm=METAL)
        k.box((s * 0.88, 0.62, 0.80), (0.15, 0.16, 0.12), ORANGE, bev=0.012)
        k.bar((s * 0.86, 0.60, 1.52), (s * 0.60, 0.60, 1.78), 0.05, 0.05, STEEL, rm=METAL)
    k.box((0, 0.62, 1.82), (1.92, 0.17, 0.13), IVORY, bev=0.016)
    k.mark(face(0, -0.534, 1.82), 0, 0, 1.30, 0.030, ORANGE)
    k.box((0, 0.56, 1.742), (1.40, 0.05, 0.024), AMBER, glow=SCREEN)
    k.box((0, 0.66, 1.30), (1.60, 0.030, 0.26), FRAME, rm=METAL)
    b = face(0, -0.645, 1.30)
    for i in range(7):
        u = -0.66 + i * 0.22
        k.plate(b, u, 0.0, 0.035, 0.19 - 0.02 * (i % 3), 0.030, ORANGE if i % 2 else ALLOY, bev=0.006)
        k.plate(b, u, -0.08, 0.07, 0.045, 0.030, STEEL, rm=METAL)
    k.hose([(0.10, 0.22, 0.90), (0.26, 0.42, 1.10), (0.20, 0.56, 1.60), (0.10, 0.58, 1.76)], 0.026, steps=4)
    a = Kit()
    a.tube((0, 0, -0.04), (0, 0, 0.12), 0.15, FRAME, verts=14, rm=METAL)
    a.box((0, 0, 0.24), (0.17, 0.21, 0.32), ORANGE, bev=0.018)
    a.tube((0, -0.13, 0.36), (0, 0.13, 0.36), 0.095, STEEL, verts=12, rm=METAL)
    a.bar((0.0, 0, 0.36), (0.40, 0, 0.60), 0.12, 0.13, IVORY, bev=0.016)
    a.bar((0.08, -0.075, 0.30), (0.34, -0.075, 0.52), 0.022, 0.030, ALLOY, rm=BARE)
    a.tube((0.40, -0.10, 0.60), (0.40, 0.10, 0.60), 0.075, STEEL, verts=12, rm=METAL)
    a.bar((0.40, 0, 0.60), (0.66, 0, 0.36), 0.09, 0.10, ORANGE, bev=0.012)
    a.tube((0.68, 0, 0.40), (0.68, 0, 0.20), 0.052, FRAME, verts=10, rm=METAL)
    a.lathe([(0.054, 0.27), (0.054, 0.30)], AMBER, verts=10, at=(0.68, 0), glow=LAMP, caps=False)
    a.box((0.68, 0, 0.185), (0.15, 0.09, 0.035), STEEL, bev=0.006, rm=METAL)
    for s in (-1, 1):
        a.box((0.68 + s * 0.055, 0, 0.125), (0.022, 0.055, 0.10), ALLOY, rm=METAL, bev=0.004)
    a.hose([(0.0, 0.10, 0.34), (0.16, 0.14, 0.58), (0.38, 0.12, 0.70), (0.60, 0.07, 0.48)], 0.018, steps=4, clamps=False)
    return k, {"Arm": (a, (0, 0.10, 1.0))}


def transfer_link():
    k = Kit()
    k.lathe([(0.28, 0.0), (0.28, 0.05), (0.24, 0.08), (0.15, 0.11), (0.13, 0.16)], FRAME, verts=12, rm=METAL, bands={2: O})
    for i in range(4):
        k.bolt(top(*polar(45 + 90 * i, 0.245, 0.055)), 0, 0, 0.020, 0.018)
        k.box(polar(90 * i, 0.135, 0.20), (0.10, 0.026, 0.16), STEEL, rm=METAL, rot=(0, 0, 90 * i))
    k.lathe([(0.085, 0.14), (0.080, 0.66), (0.10, 0.67), (0.10, 0.73), (0.075, 0.74), (0.070, 0.80)], IVORY, verts=12, bands={1: O, 2: O, 3: O, 4: F})
    # Field coil column inside the ring, antenna crown on top.
    k.lathe([(0.115, 0.79), (0.115, 0.82), (0.070, 0.83), (0.070, 0.97), (0.115, 0.98), (0.115, 1.01), (0.060, 1.05), (0.045, 1.09)], FRAME, verts=12, rm=METAL,
            bands={3: (MINT, LIT, 0.42), 1: S, 5: S, 6: S})
    for i in range(3):
        k.box(polar(120 * i + 30, 0.092, 0.90), (0.022, 0.022, 0.15), ALLOY, rm=METAL, rot=(0, 0, 120 * i + 30))
        k.bar(polar(120 * i + 30, 0.10, 0.99), polar(120 * i + 30, 0.155, 1.10), 0.016, 0.016, ORANGE)
    # Intake and outlet couplings with arrows, control strip.
    for s, c in ((-1, MINT), (1, AMBER)):
        m = face(90 * s, 0.075, 0.42)
        k.box((0, 0, 0.05), (0.13, 0.20, 0.10), STEEL, bev=0.012, rm=METAL, m=m)
        k.tube((0, 0, 0.09), (0, 0, 0.135), 0.052, FRAME, verts=10, rm=METAL, m=m)
        k.tube((0, 0, 0.13), (0, 0, 0.138), 0.034, c, verts=10, glow=SCREEN, m=m)
        k.hose([(s * 0.12, 0, 0.33), (s * 0.155, 0.03, 0.24), (s * 0.17, 0.09, 0.09)], 0.017, steps=4, clamps=False)
    f = face(0, 0.076, 0.44)
    k.box((0, 0, 0.022), (0.105, 0.24, 0.05), STEEL, bev=0.010, rm=METAL, m=f)
    p = f @ Matrix.Translation((0, 0, 0.0465))
    k.screen(p, 0, 0.045, 0.050, 0.075, "bars", MINT, depth=0.010)
    k.lamp_socket(p, 0, -0.065, 0.022)
    r = Kit()
    r.lathe([(0.205, -0.022), (0.262, -0.022), (0.275, 0.0), (0.262, 0.022), (0.205, 0.022), (0.205, -0.022)], STEEL, verts=20, caps=False, rm=METAL, bands={4: F})
    for i in range(3):
        a = 120 * i
        r.box(polar(a, 0.243, 0), (0.095, 0.10, 0.075), IVORY, bev=0.012, rot=(0, 0, a))
        r.mark(face(a + 90, 0.291, 0), 0, 0, 0.055, 0.030, MINT, glow=LAMP)
        r.mark(face(a + 150, 0.270, 0), 0, 0, 0.09, 0.014, ORANGE, out=0.006)
    return k, {"Ring": (r, (0, 0, 0.9))}


def auto_sorter():
    k = Kit()
    k.base(1.40, 1.20, 0.11, 0.05)
    k.box((0, 0.10, 0.47), (1.24, 0.88, 0.62), FRAME, rm=METAL)
    for s in (-1, 1):
        m = face(90 * s, 0.62, 0.47, at=(0, 0.10))
        k.panels(m, 0.84, 0.56, 2, 1, IVORY, t=0.018, bev=0.008)
        k.vent(m @ Matrix.Translation((0, 0, 0.017)), 0.20 * s, 0, 0.28, 0.30, 5)
    k.panels(face(180, 0.54, 0.47), 1.2, 0.56, 3, 1, IVORY, t=0.014)
    # Three colour-coded outlets: framed ports with sloping chutes into catch trays.
    f = face(0, 0.34, 0.47)
    k.plate(f, 0, 0, 1.22, 0.60, 0.030, STEEL, bev=0.010, rm=METAL)
    for i, c in enumerate((MINT, AMBER, GREEN)):
        x = -0.40 + i * 0.40
        g = f @ Matrix.Translation((x, 0, 0.029))
        k.plate(g, 0, 0.02, 0.33, 0.34, 0.040, IVORY, bev=0.010)
        k.mark(g, 0, 0.0, 0.24, 0.23, VOID, out=0.041)
        k.mark(g, 0, 0.155, 0.22, 0.026, c, glow=LAMP, out=0.041)
        k.box((x, -0.45, 0.385), (0.23, 0.17, 0.018), ALLOY, rm=BARE, rot=(38, 0, 0))
        for s in (-1, 1):
            k.box((x + s * 0.12, -0.45, 0.40), (0.012, 0.17, 0.06), STEEL, rm=METAL, rot=(38, 0, 0))
        k.box((x, -0.51, 0.215), (0.30, 0.16, 0.10), FRAME, bev=0.010, rm=METAL)
        k.mark(top(x, -0.51, 0.266), 0, 0, 0.25, 0.11, VOID, out=0.001)
        k.mark(face(0, 0.59, 0.215, at=(x, 0)), 0, 0, 0.18, 0.030, c, out=0.002)
        k.box((x + 0.03, -0.505, 0.275), (0.07, 0.06, 0.05), (COPPER, ALLOY, STEEL)[i], rot=(10, 20, 25 * i), rm=METAL)
    k.box((0, 0.10, 0.80), (1.30, 0.94, 0.050), STEEL, bev=0.012, rm=METAL)
    k.lamp_socket(f @ Matrix.Translation((0, 0, 0.029)), 0.20, 0.245, 0.028)
    k.screen(f @ Matrix.Translation((0, 0, 0.029)), -0.20, 0.243, 0.10, 0.035, "bars", MINT, depth=0.012)
    # Trommel cradle: bearing blocks with drive motor on the right.
    for s in (-1, 1):
        k.box((s * 0.57, 0, 0.97), (0.10, 0.34, 0.32), IVORY, bev=0.014)
        k.tube((s * 0.50, 0, 1.05), (s * 0.645, 0, 1.05), 0.115, ORANGE, verts=14)
        k.tube((s * 0.645, 0, 1.05), (s * 0.665, 0, 1.05), 0.06, FRAME, verts=10, rm=METAL)
        for z in (0.87, 1.05):
            for y in (-0.13, 0.13):
                k.bolt(face(90 * s, 0.62, z), y, 0, 0.016)
    k.tube((0.60, 0.28, 0.93), (0.36, 0.28, 0.93), 0.085, STEEL, verts=12, rm=METAL)
    k.box((0.62, 0.18, 1.0), (0.030, 0.30, 0.16), FRAME, bev=0.008, rm=METAL, rot=(-30, 0, 0))
    k.box((0, 0, 0.840), (0.90, 0.40, 0.030), VOID, rm=MATTE)
    # Hopper on struts above the drum.
    for sx in (-1, 1):
        for sy in (-1, 1):
            k.bar((sx * 0.50, sy * 0.26, 0.82), (sx * 0.27, sy * 0.24, 1.57), 0.035, 0.035, STEEL, rm=METAL)
    k.box((0, 0, 1.36), (0.38, 0.28, 0.08), FRAME, bev=0.008, rm=METAL)
    k.lathe([(0.23, 1.39), (0.52, 1.68), (0.55, 1.68), (0.55, 1.74), (0.50, 1.74), (0.24, 1.46)], IVORY, verts=4, turn=45, bands={1: O, 2: O, 3: O, 4: S, 90: V})
    for i in range(4):
        k.mark(face(90 * i, 0.265, 1.53, 45), 0, 0, 0.20, 0.03, ORANGE, out=0.004)
    for i in range(6):
        k.box((-0.17 + (i % 3) * 0.15, -0.08 + (i // 3) * 0.17, 1.60 + 0.01 * i), (0.13, 0.12, 0.10), (COPPER, ALLOY, BONE, STEEL)[i % 4], rot=(20 * i, 14 * i, 31 * i),
              rm=MATTE)
    d = Kit()
    ax = Matrix.Rotation(math.pi / 2, 4, "Y")
    d.lathe([(0.155, -0.47), (0.155, 0.47)], FRAME, verts=12, m=ax, rm=METAL)
    for z in (-0.46, -0.155, 0.155, 0.46):
        d.lathe([(0.155, z - 0.025), (0.23, z - 0.025), (0.23, z + 0.025), (0.155, z + 0.025)], ORANGE if abs(z) > 0.3 else STEEL, verts=14, m=ax, caps=False, rm=METAL)
    for i in range(10):
        x, y, _ = polar(36 * i, 0.212)
        d.box((0, x, y), (0.90, 0.030, 0.022), ALLOY, rm=METAL, rot=(36 * i + 90, 0, 0))
    return k, {"Drum": (d, (0, 0, 1.05))}


KINDS = {
    "bioreactor": bioreactor, "chem_lab": chem_lab, "arc_furnace": arc_furnace, "wind_turbine": wind_turbine,
    "geothermal_tap": geothermal_tap, "power_cell_charger": power_cell_charger, "assembler": assembler,
    "transfer_link": transfer_link, "auto_sorter": auto_sorter,
}


if __name__ == "__main__":
    base_machines.main(KINDS)
