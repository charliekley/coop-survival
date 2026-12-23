"""Builds the everyday base machines and small base props (storage, fabrication, power, farming, lights) with
the detail kit in machine_kit.py. Exported to assets/models/power/<id>.glb (beacon, glow_lamp and o2_tether to
assets/models/building). The later-tier machines are in machines.py.

Run headless (Blender 4.x), then `godot --headless --path . --import`:
    blender -b -P tools/blender/base_machines.py -- [--only id,id]

Each .glb has an object "Model" (the static body, origin on the ground at the machine's centre, front at
-Y = Godot +Z) plus the parts the game moves, scales or recolours, each with its origin at its pivot:
smelter "Gate", auto_extractor "Drill", oxygenator "Fan", battery "Charge" (scaled up from its lower end),
beacon "Lens", glow_lamp "Crystal", o2_tether "Tip", grow_light "Lamp". The scenes and scripts place those
parts at PIVOTS (Godot (x, y, z) = Blender (x, -z, y)).
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import livery  # noqa: E402
import hardsurface as hs  # noqa: E402
from machine_kit import *  # noqa: E402,F403
from machine_kit import Kit, face, top, lerp3  # noqa: E402

import bmesh  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

CRATE = livery.FREIGHT
CELL = (0.05, 0.13, 0.27)
CELL_LIGHT = (0.08, 0.21, 0.38)


# --- storage and fabrication -------------------------------------------------------------------------

def storage_crate():
    k = Kit()
    w, d = 1.40, 0.98
    for y in (-0.34, 0.34):  # skids
        k.box((0, y, 0.045), (1.34, 0.15, 0.09), FRAME, bev=0.012, rm=METAL)
    k.box((0, 0, 0.455), (w - 0.06, d - 0.06, 0.74), FRAME, rm=METAL)
    front, back = face(0, d / 2 - 0.03, 0.455), face(180, d / 2 - 0.03, 0.455)
    k.panels(front, 1.14, 0.66, [1, 1.25, 1], 1, CRATE, t=0.018, bev=0.008)
    k.panels(back, 1.14, 0.66, [1, 1], 1, CRATE, t=0.018, bev=0.008)
    for side in (90, -90):
        m = face(side, w / 2 - 0.03, 0.455)
        k.panels(m, 0.72, 0.66, 1, 1, CRATE, t=0.016, bev=0.008)
        k.plate(m, 0, 0.13, 0.34, 0.16, 0.018, VOID, rm=MATTE, lift=0.004)
        k.handle(m, 0, 0.15, 0.27, ALLOY, out=0.045)
    for sx in (-1, 1):  # corner posts and castings
        for sy in (-1, 1):
            x, y = sx * (w / 2 - 0.045), sy * (d / 2 - 0.045)
            k.box((x, y, 0.45), (0.10, 0.10, 0.74), STEEL, bev=0.012, rm=METAL)
            k.box((x, y, 0.135), (0.125, 0.125, 0.10), IVORY, bev=0.014)
    # Label plate with a small contents strip, stencil and hazard sill.
    k.plate(front, 0, 0.03, 0.34, 0.24, 0.008, IVORY, bev=0.004, lift=0.018)
    k.screen(front @ Matrix.Translation((0, 0.075, 0.024)), 0, 0, 0.24, 0.07, "bars", MINT, depth=0.012)
    for i in range(7):
        k.mark(front, -0.115 + i * 0.022, -0.035, 0.008 if i % 3 else 0.014, 0.05, VOID, out=0.027)
    k.mark(front, 0.085, -0.035, 0.085, 0.05, ORANGE, out=0.027)
    k.hazard(front, 0, -0.255, 0.38, 0.05, 6, out=0.019)
    for sx in (-1, 1):
        for sv in (-0.22, 0.02):
            k.bolt(front @ Matrix.Translation((0, 0, 0.018)), sx * 0.53, sv)
    # Lid: overhanging tray with raised ribs, latched at the front and hinged at the back.
    k.box((0, 0, 0.862), (1.50, 1.08, 0.075), IVORY, bev=0.018)
    k.box((0, 0, 0.92), (1.36, 0.94, 0.05), BONE, bev=0.016)
    for x in (-0.44, -0.22, 0.22, 0.44):
        k.box((x, 0, 0.957), (0.085, 0.84, 0.035), IVORY, bev=0.012)
    k.box((0, 0, 0.955), (0.25, 0.60, 0.028), STEEL, bev=0.010, rm=METAL)
    k.hazard(top(0, 0, 0.969), 0, 0, 0.20, 0.10, 3, out=0.002)
    lid = face(0, 0.54, 0.835)
    for x in (-0.40, 0.40):
        k.latch(lid, x, -0.02, ORANGE, 1.05)
        k.tube((x - 0.11, 0.535, 0.845), (x + 0.11, 0.535, 0.845), 0.026, FRAME, verts=8, rm=METAL)
    k.lamp_socket(face(0, 0.54, 0.862), 0.0, 0.0, 0.03)
    return k, {}


def fabricator():
    k = Kit()
    w, d = 1.80, 1.30
    z = k.base(w, d, 0.11, 0.05)
    k.box((0, 0, 0.505), (1.64, 1.14, 0.70), FRAME, rm=METAL)
    f = face(0, 0.57, 0.51)
    # Left: material drawers. Right: vent and control display.
    k.panels(f @ Matrix.Translation((-0.42, 0, 0)), 0.76, 0.66, 1, 3, IVORY, t=0.022, bev=0.008)
    for j in range(3):
        v = -0.22 + j * 0.22
        k.plate(f, -0.42, v + 0.045, 0.42, 0.035, 0.012, FRAME, lift=0.02, rm=METAL)
        k.mark(f, -0.72, v, 0.045, 0.11, ORANGE, out=0.0235)
        k.mark(f, -0.10, v - 0.05, 0.05, 0.02, MINT, glow=SCREEN, out=0.0235)
    k.panels(f @ Matrix.Translation((0.40, 0, 0)), 0.84, 0.66, 1, 1, STEEL, t=0.016, bev=0.008)
    f2 = f @ Matrix.Translation((0, 0, 0.015))
    k.screen(f2, 0.29, 0.14, 0.42, 0.22, "rows", MINT)
    k.vent(f2, 0.40, -0.17, 0.60, 0.20, 5)
    k.buttons(f2, 0.69, 0.17, [ORANGE], s=0.045)
    k.lamp_socket(f2, 0.69, 0.08, 0.036)
    for side in (90, -90):
        m = face(side, 0.82, 0.51)
        k.panels(m, 1.02, 0.66, 2, [1, 1.6], IVORY, t=0.016, bev=0.007)
        k.vent(m @ Matrix.Translation((0, 0, 0.015)), 0.25, 0.10, 0.34, 0.24, 5)
    k.panels(face(180, 0.57, 0.51), 1.5, 0.66, 3, 1, STEEL, t=0.014)
    # Counter with an orange nosing and the recessed print bed (the hologram stands at z 1.03).
    k.box((0, 0, 0.872), (1.76, 1.26, 0.035), ORANGE, rm=PAINT)
    k.box((0, 0, 0.925), (1.80, 1.30, 0.075), IVORY, bev=0.018)
    k.box((0, 0, 0.972), (1.16, 0.90, 0.03), FRAME, bev=0.010, rm=METAL)
    bed = top(0, 0, 0.987)
    k.mark(bed, 0, 0, 1.02, 0.76, VOID, out=0.001, rm=GLASS)
    for i in range(9):
        k.mark(bed, -0.48 + i * 0.12, 0, 0.005, 0.74, STEEL if i % 4 else ALLOY, out=0.002)
    for i in range(7):
        k.mark(bed, 0, -0.36 + i * 0.12, 1.0, 0.005, STEEL if i % 3 else ALLOY, out=0.0025)
    for a in range(4):
        m = bed @ Matrix.Rotation(math.pi / 2 * a, 4, "Z")
        k.mark(m, 0, 0.27, 0.16, 0.014, MINT, glow=SCREEN, out=0.004)
    # Open print frame: four posts, a top ring and the cross gantry with the head above the bed.
    for sx in (-1, 1):
        for sy in (-1, 1):
            k.box((sx * 0.76, sy * 0.52, 1.36), (0.085, 0.085, 0.80), STEEL, bev=0.012, rm=METAL)
            k.box((sx * 0.76, sy * 0.52, 1.00), (0.13, 0.13, 0.08), ORANGE, bev=0.012)
        k.box((sx * 0.76, 0, 1.79), (0.11, 1.16, 0.10), IVORY, bev=0.014)
        k.box((sx * 0.695, 0, 1.70), (0.030, 0.96, 0.04), ALLOY, rm=BARE)
        k.box((sx * 0.70, 0.06, 1.655), (0.10, 0.22, 0.10), FRAME, bev=0.012, rm=METAL)
        k.mark(face(90 * sx, 0.816, 1.79), 0, 0, 0.5, 0.03, ORANGE)
    for sy in (-1, 1):
        k.box((0, sy * 0.52, 1.79), (1.42, 0.10, 0.10), IVORY, bev=0.014)
    k.mark(face(0, 0.571, 1.79), 0, 0, 0.70, 0.022, MINT, glow=SCREEN)
    for y in (0.0, 0.12):
        k.tube((-0.66, y, 1.655), (0.66, y, 1.655), 0.020, ALLOY, verts=8, rm=BARE)
    k.box((0, 0.055, 1.655), (0.27, 0.28, 0.17), IVORY, bev=0.018)
    k.plate(face(0, 0.085, 1.655), 0, 0, 0.17, 0.09, 0.012, FRAME, bev=0.004, rm=METAL)
    k.mark(face(0, 0.098, 1.655), 0, 0, 0.12, 0.028, AMBER, glow=SCREEN)
    k.box((0, 0.03, 1.555), (0.17, 0.17, 0.05), ORANGE, bev=0.010)
    k.tube((0, 0.03, 1.535), (0, 0.03, 1.475), 0.052, FRAME, verts=10, r2=0.018, rm=METAL)
    k.tube((0, 0.03, 1.477), (0, 0.03, 1.462), 0.015, MINT, verts=6, glow=LAMP)
    k.hose([(0.10, 0.18, 1.70), (0.30, 0.36, 1.92), (0.55, 0.48, 1.84)], 0.022, steps=4)
    # Two feedstock spools on the left flank.
    for i, c in enumerate((ORANGE, BONE)):
        y = -0.20 + i * 0.36
        k.tube((-0.825, y, 0.64), (-0.90, y, 0.64), 0.12, c, verts=12, rm=MATTE)
        k.tube((-0.898, y, 0.64), (-0.915, y, 0.64), 0.15, FRAME, verts=12, rm=METAL)
        k.tube((-0.913, y, 0.64), (-0.925, y, 0.64), 0.045, ALLOY, verts=8, rm=METAL)
    return k, {}


def smelter():
    k = Kit()
    z = k.base(1.46, 1.46, 0.12, 0.05)
    k.box((0, 0.04, 0.60), (1.20, 1.16, 0.88), FRAME, rm=METAL)
    for side in (90, -90):
        m = face(side, 0.60, 0.60, at=(0, 0.04))
        k.panels(m, 1.12, 0.84, 2, [1.3, 1], CRATE, t=0.022, bev=0.009, bolts=True)
    k.vent(face(90, 0.62, 0.42, at=(0, 0.04)), 0.28, 0, 0.36, 0.22, 5)
    k.vent(face(-90, 0.62, 0.42, at=(0, 0.04)), -0.28, 0, 0.36, 0.22, 5)
    k.panels(face(180, 0.62, 0.60), 1.12, 0.84, 2, 1, STEEL, t=0.016)
    # Hearth: firebrick jambs around a deep mouth, with the slot the gate slides in.
    m = face(0, 0.54, 0.0)
    k.mark(m, 0, 0.52, 0.72, 0.46, HOT, glow=FIRE, out=0.012)
    for i in range(4):  # grate bars against the glow
        k.plate(m, -0.24 + i * 0.16, 0.50, 0.035, 0.44, 0.05, VOID, rm=MATTE)
    k.box((0, -0.60, 0.245), (0.94, 0.26, 0.13), STEEL, bev=0.012, rm=METAL)
    k.hazard(face(0, 0.73, 0.245), 0, 0, 0.86, 0.07, 8)
    for sx in (-1, 1):
        k.box((sx * 0.47, -0.615, 0.70), (0.13, 0.17, 1.02), STEEL, bev=0.014, rm=METAL)
        k.box((sx * 0.405, -0.655, 0.70), (0.022, 0.035, 0.98), ALLOY, rm=BARE)
        for zz in (0.36, 0.62, 0.88, 1.10):
            k.bolt(face(0, 0.70, zz, at=(sx * 0.47, 0)), 0, 0, 0.018)
        k.box((sx * 0.565, -0.57, 0.40), (0.10, 0.08, 0.34), CRATE, bev=0.010)
    k.box((0, -0.615, 1.235), (1.08, 0.19, 0.11), IVORY, bev=0.016)
    k.mark(face(0, 0.7105, 1.235), 0.13, 0, 0.46, 0.022, HOT, glow=SCREEN)
    k.lamp_socket(face(0, 0.711, 1.235), -0.36, 0, 0.04)
    # Stepped furnace crown and the flue.
    k.lathe([(0.66, 1.03), (0.66, 1.10), (0.60, 1.12), (0.60, 1.22), (0.63, 1.23), (0.63, 1.28), (0.53, 1.32), (0.50, 1.42),
             (0.54, 1.43), (0.54, 1.47), (0.40, 1.52), (0.32, 1.58)], IVORY, verts=16, at=(0, 0.04), turn=11.25,
            bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 4: (FRAME, METAL, 0.0), 5: (FRAME, METAL, 0.0),
                   8: (FRAME, METAL, 0.0), 9: (FRAME, METAL, 0.0), 11: (STEEL, METAL, 0.0)})
    for i in range(8):
        k.bolt(face(22.5 + 45 * i, 0.60, 1.17, at=(0, 0.04)), 0, 0, 0.018, 0.012)
    k.lathe([(0.19, 1.50), (0.17, 1.62), (0.17, 1.74), (0.20, 1.75), (0.20, 1.79), (0.16, 1.80), (0.16, 2.02), (0.20, 2.03), (0.20, 2.10),
             (0.15, 2.10), (0.14, 1.96)], STEEL, verts=12, rm=METAL, at=(0.10, 0.10),
            bands={3: (ORANGE, PAINT, 0.0), 2: (ORANGE, PAINT, 0.0), 9: (VOID, MATTE, 0.0)}, caps=False)
    for i in range(3):  # rain cap
        a = math.tau * i / 3
        k.box((0.10 + math.cos(a) * 0.16, 0.10 + math.sin(a) * 0.16, 2.13), (0.02, 0.02, 0.08), FRAME, rm=METAL)
    k.lathe([(0.24, 2.16), (0.04, 2.21)], FRAME, verts=12, rm=METAL, at=(0.10, 0.10))
    # Blast pipe from the blower on the right rear up to the crown.
    k.tube((0.62, 0.42, 0.62), (0.72, 0.42, 0.62), 0.17, STEEL, verts=12, rm=METAL)
    k.gauge(face(90, 0.72, 0.62, at=(0, 0.42)), 0, 0, 0.07)
    k.hose([(0.67, 0.42, 0.76), (0.68, 0.42, 1.05), (0.60, 0.33, 1.28), (0.44, 0.24, 1.36)], 0.055, COPPER, verts=8, steps=4, rm=METAL)
    gate = Kit()
    m = Matrix.Identity(4)
    gate.box((0, 0, 0), (0.79, 0.07, 0.46), FRAME, bev=0.012, rm=METAL)
    f = face(0, 0.034, 0)
    for i in range(4):
        gate.plate(f, 0, -0.165 + i * 0.11, 0.72, 0.085, 0.022, STEEL if i else ORANGE, bev=0.007, rm=METAL)
    gate.plate(f, 0, 0.05, 0.24, 0.14, 0.032, FRAME, bev=0.008, rm=METAL)
    gate.mark(f, 0, 0.05, 0.17, 0.07, HOT, glow=SCREEN, out=0.034)
    gate.handle(f, 0, -0.165, 0.40, ALLOY, out=0.06)
    return k, {"Gate": (gate, (0, -0.665, 0.535))}


def field_cooker():
    k = Kit()
    k.feet(1.16, 0.86, 0.08, 0.14)
    k.box((0, 0.0, 0.42), (1.14, 0.82, 0.70), FRAME, rm=METAL)
    f = face(0, 0.41, 0.42)
    # Oven door with a window, handle bar; warming drawer; knobs.
    k.panels(f @ Matrix.Translation((-0.18, -0.05, 0)), 0.74, 0.56, 1, [1, 3], IVORY, t=0.024, bev=0.008)
    k.plate(f, -0.18, 0.01, 0.46, 0.24, 0.010, FRAME, bev=0.005, lift=0.022, rm=METAL)
    k.mark(f, -0.18, 0.01, 0.40, 0.18, lerp3(VOID, HOT, 0.75), glow=0.30, out=0.034, rm=GLASS)
    for i in range(3):
        k.mark(f, -0.18, -0.04 + i * 0.05, 0.40, 0.008, VOID, out=0.036)
    k.handle(f, -0.18, 0.165, 0.54, ALLOY, out=0.075)
    k.plate(f, -0.18, -0.255, 0.30, 0.030, 0.012, FRAME, lift=0.022, rm=METAL)
    k.panels(f @ Matrix.Translation((0.375, -0.05, 0)), 0.36, 0.56, 1, 1, STEEL, t=0.016, bev=0.008)
    k.screen(f @ Matrix.Translation((0, 0, 0.015)), 0.375, 0.115, 0.22, 0.12, "dial", AMBER, HOT)
    k.vent(f @ Matrix.Translation((0, 0, 0.015)), 0.375, -0.20, 0.24, 0.16, 4)
    k.lamp_socket(f @ Matrix.Translation((0, 0, 0.015)), 0.375, -0.035, 0.036)
    k.plate(f, 0, 0.292, 1.12, 0.085, 0.022, ORANGE, bev=0.007)
    for i in range(4):
        k.tube((-0.42 + i * 0.20, 0.292, 0.02), (-0.42 + i * 0.20, 0.292, 0.055), 0.028, FRAME, verts=8, rm=METAL, m=f)
        k.mark(f, -0.42 + i * 0.20, 0.300, 0.007, 0.03, IVORY, out=0.057)
    for side in (90, -90):
        m = face(side, 0.57, 0.42)
        k.panels(m, 0.76, 0.62, 1, [1, 1.4], IVORY, t=0.014, bev=0.007)
        k.vent(m @ Matrix.Translation((0, 0, 0.013)), 0, 0.13, 0.44, 0.18, 4)
    # Hob: two pan rings under a wire trivet, one hot, one with the pot on it.
    k.box((0, 0, 0.795), (1.20, 0.88, 0.055), STEEL, bev=0.014, rm=METAL)
    k.box((0, -0.02, 0.826), (1.06, 0.66, 0.014), VOID, bev=0.004, rm=GLASS)
    for x in (-0.27, 0.27):
        for r, g in ((0.205, HOT), (0.13, AMBER)):
            k.lathe([(r - 0.022, 0.834), (r - 0.012, 0.842), (r, 0.834)], g, verts=16, at=(x, -0.02), glow=0.42, caps=False)
        for i in range(4):
            a = math.pi / 4 + i * math.pi / 2
            k.bar((x + math.cos(a) * 0.09, -0.02 + math.sin(a) * 0.09, 0.856), (x + math.cos(a) * 0.25, -0.02 + math.sin(a) * 0.25, 0.856),
                  0.018, 0.016, FRAME, rm=METAL)
    k.lathe([(0.17, 0.866), (0.205, 0.885), (0.215, 1.05), (0.235, 1.055), (0.235, 1.07), (0.20, 1.075), (0.09, 1.105), (0.03, 1.108)],
            ALLOY, verts=18, rm=BARE, at=(-0.27, -0.02), bands={3: (FRAME, METAL, 0.0), 4: (FRAME, METAL, 0.0)})
    k.tube((-0.27, -0.02, 1.105), (-0.27, -0.02, 1.135), 0.028, ORANGE, verts=8)
    for s in (-1, 1):
        k.box((-0.27 + s * 0.25, -0.02, 1.0), (0.075, 0.10, 0.022), FRAME, bev=0.006, rm=METAL)
    # Splash back with a ladle rail and spice tins.
    k.box((0, 0.40, 0.99), (1.16, 0.055, 0.34), IVORY, bev=0.012)
    b = face(0, -0.372, 0.99)
    k.mark(b, 0, 0.13, 1.06, 0.022, ORANGE)
    k.tube((-0.05, 0.335, 1.07), (0.52, 0.335, 1.07), 0.010, ALLOY, verts=6, rm=BARE)
    for i, (x, l) in enumerate(((0.05, 0.13), (0.17, 0.11), (0.28, 0.15))):
        k.box((x, 0.33, 1.06 - l / 2), (0.014, 0.010, l), ALLOY, rm=BARE)
        k.tube((x, 0.33, 1.06 - l), (x, 0.315, 1.04 - l), 0.032, ALLOY, verts=8, rm=BARE)
    for i, c in enumerate((ORANGE, GREEN, BONE)):
        k.tube((0.36 + i * 0.075, 0.33, 0.83), (0.36 + i * 0.075, 0.33, 0.91), 0.030, lerp3(c, FRAME, 0.25), verts=8)
        k.tube((0.36 + i * 0.075, 0.33, 0.91), (0.36 + i * 0.075, 0.33, 0.93), 0.032, FRAME, verts=8, rm=METAL)
    return k, {}


# --- power -------------------------------------------------------------------------------------------

def solar_panel():
    k = Kit()
    # Ballasted foot with three outriggers, slewing collar and the mast.
    for i in range(3):
        a = math.radians(90 + 120 * i)
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.10, s * 0.10, 0.10), (c * 0.46, s * 0.46, 0.06), 0.13, 0.08, STEEL, rm=METAL, bev=0.012)
        k.tube((c * 0.46, s * 0.46, 0), (c * 0.46, s * 0.46, 0.07), 0.095, FRAME, verts=10, r2=0.075, rm=METAL)
        k.bolt(top(c * 0.46, s * 0.46, 0.07), 0, 0, 0.026, 0.014)
    k.lathe([(0.24, 0.02), (0.22, 0.14), (0.13, 0.19), (0.13, 0.27), (0.10, 0.28), (0.075, 0.36), (0.070, 0.98), (0.11, 0.99),
             (0.11, 1.09)], IVORY, verts=12, bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 2: (ORANGE, PAINT, 0.0),
                                                    6: (FRAME, METAL, 0.0), 7: (FRAME, METAL, 0.0)})
    k.box((0, -0.10, 0.50), (0.20, 0.10, 0.28), IVORY, bev=0.012)
    b = face(0, 0.15, 0.50)
    k.screen(b, 0, 0.05, 0.11, 0.07, "bars", MINT, depth=0.014)
    k.lamp_socket(b, 0, -0.075, 0.032)
    k.hose([(0.06, -0.08, 0.38), (0.14, -0.10, 0.24), (0.20, -0.18, 0.05)], 0.018, steps=4)
    # Tilted array: rows of cells in an aluminium frame, ribbed underneath.
    p = face(180, 0.0, 1.25, 65)
    k.box((0, 0, -0.012), (2.00, 1.30, 0.030), FRAME, m=p, rm=METAL)
    for su in (-1, 1):
        k.box((su * 0.985, 0, 0.004), (0.045, 1.32, 0.072), IVORY, bev=0.010, m=p)
        k.box((0, su * 0.635, 0.004), (1.94, 0.045, 0.072), IVORY, bev=0.010, m=p)
        for sv in (-1, 1):
            k.box((su * 0.975, sv * 0.625, 0.004), (0.095, 0.095, 0.084), ORANGE, bev=0.012, m=p)
    k.box((0, 0, 0.004), (0.035, 1.24, 0.05), IVORY, m=p)
    cw, ch = 0.92 / 5, 1.20 / 6
    for half in (-1, 1):
        for i in range(5):
            for j in range(6):
                u = half * 0.485 + (i - 2) * cw
                v = (j - 2.5) * ch
                c = lerp3(CELL, CELL_LIGHT, 0.5 + 0.5 * math.sin(i * 2.3 + j * 1.7 + half))
                k.mark(p, u, v, cw - 0.010, ch - 0.010, c, out=0.012, rm=(0.16, 0.25))
                k.mark(p, u, v, cw * 0.05, ch - 0.010, ALLOY, out=0.0135, rm=METAL)
        for j in range(6):
            k.mark(p, half * 0.485, (j - 2.5) * ch, 0.91, 0.005, lerp3(CELL_LIGHT, ALLOY, 0.6), out=0.0145, rm=METAL)
    for v in (-0.36, 0.36):  # purlins, torque tube, ribs
        k.box((0, v, -0.055), (1.86, 0.06, 0.055), ALLOY, m=p, rm=METAL)
    for u in (-0.72, -0.30, 0.30, 0.72):
        k.box((u, 0, -0.045), (0.05, 1.18, 0.035), STEEL, m=p, rm=METAL)
    k.tube((-0.62, 0, -0.115), (0.62, 0, -0.115), 0.052, STEEL, verts=10, rm=METAL, m=p)
    for u in (-0.17, 0.17):
        k.box((u, 0, -0.11), (0.06, 0.17, 0.16), ORANGE, bev=0.010, m=p)
    k.box((0.50, 0.17, -0.10), (0.24, 0.16, 0.07), FRAME, bev=0.010, m=p, rm=METAL)
    k.hose([tuple(p @ Vector((0.50, 0.08, -0.12))), (-0.30, -0.12, 0.98), (-0.09, -0.10, 0.64)], 0.016, steps=4)
    # Tilt actuator from the mast to the lower purlin.
    a, e = Vector((0, -0.07, 0.72)), p @ Vector((0, 0.34, -0.07))
    k.tube(a, a.lerp(e, 0.62), 0.034, FRAME, verts=8, rm=METAL)
    k.tube(a.lerp(e, 0.55), e, 0.018, ALLOY, verts=8, rm=BARE)
    return k, {}


def battery():
    k = Kit()
    z = k.base(1.30, 0.90, 0.11, 0.05)
    charge = Kit()
    for i, x in enumerate((-0.405, 0.0, 0.405)):
        k.box((x, 0.01, 0.66), (0.37, 0.72, 0.98), FRAME, rm=METAL, bev=0.012)
        f = face(0, 0.35, 0.66, at=(x, 0))
        # Shell: ivory front frame around the charge window, with a grip and a serial strip.
        for su in (-1, 1):
            k.plate(f, su * 0.115, 0.03, 0.125, 0.84, 0.035, IVORY, bev=0.010)
        k.plate(f, 0, -0.375, 0.355, 0.14, 0.035, IVORY, bev=0.010)
        k.plate(f, 0, 0.405, 0.355, 0.11, 0.040, ORANGE, bev=0.010)
        k.mark(f, 0, 0.03, 0.105, 0.70, VOID, out=0.004, rm=GLASS)
        for j in range(5):
            k.mark(f, 0.036, -0.24 + j * 0.135, 0.022, 0.007, IVORY, out=0.006)
        k.mark(f, 0, -0.375, 0.20, 0.030, STEEL, out=0.0355)
        charge.mark(face(0, 0.352, 0, at=(x, 0)), -0.012, 0.30, 0.055, 0.60, MINT, glow=0.36, out=0.006)
        # Top: terminals and a cooling cap.
        k.box((x, 0.06, 1.165), (0.30, 0.46, 0.04), STEEL, bev=0.010, rm=METAL)
        for j in range(4):
            k.box((x, -0.06 + j * 0.085, 1.19), (0.26, 0.030, 0.022), FRAME, rm=METAL)
        k.tube((x - 0.09, -0.25, 1.145), (x - 0.09, -0.25, 1.185), 0.036, COPPER, verts=8, rm=METAL)
        k.tube((x + 0.09, -0.25, 1.145), (x + 0.09, -0.25, 1.185), 0.036, ALLOY, verts=8, rm=METAL)
        k.vent(face(180, 0.37, 0.66, at=(x, 0)), 0, 0, 0.26, 0.60, 7)
    for i in (-1, 1):  # series links between the cells
        k.box((i * 0.2025, -0.25, 1.183), (0.27, 0.050, 0.018), COPPER, bev=0.005, rm=METAL)
    for side in (90, -90):
        m = face(side, 0.59, 0.66, at=(0, 0.01))
        k.panels(m, 0.66, 0.90, 1, 1, IVORY, t=0.014, bev=0.008)
        for j in range(6):
            k.plate(m, 0, -0.30 + j * 0.10, 0.52, 0.035, 0.034, STEEL, lift=0.012, rm=METAL)
        k.mark(m, 0, 0.36, 0.50, 0.035, ORANGE, out=0.016)
    k.box((0, 0.03, 0.50), (1.215, 0.70, 0.05), STEEL, rm=METAL)  # tie band behind the shells
    f = face(0, 0.44, 0.105)
    k.hazard(f, -0.18, 0, 0.60, 0.06, 7)
    k.lamp_socket(f, 0.44, 0, 0.034)
    k.hose([(0.49, -0.25, 1.17), (0.62, -0.32, 1.10), (0.655, -0.36, 0.70), (0.60, -0.40, 0.13)], 0.024, steps=4)
    # Pivot at the bottom of the bars: the game scales it by the charge.
    return k, {"Charge": (charge, (0, 0, 0.38))}


def biomass_generator():
    k = Kit()
    z = k.base(1.46, 1.40, 0.11, 0.05)
    # Horizontal-seamed firebox drum on the left, alternator block on the right.
    c = (-0.16, 0.0)
    k.lathe([(0.54, 0.15), (0.54, 0.24), (0.50, 0.26), (0.50, 0.54), (0.525, 0.55), (0.525, 0.60), (0.50, 0.61), (0.50, 0.88), (0.54, 0.90),
             (0.54, 0.98), (0.40, 1.12), (0.30, 1.16)], CRATE, verts=20, at=c,
            bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 3: (FRAME, METAL, 0.0), 4: (FRAME, METAL, 0.0),
                   5: (FRAME, METAL, 0.0), 7: (FRAME, METAL, 0.0), 8: (FRAME, METAL, 0.0), 9: (IVORY, PAINT, 0.0), 10: (IVORY, PAINT, 0.0),
                   90: (STEEL, METAL, 0.0)})
    for i in range(10):
        k.bolt(face(18 + 36 * i, 0.54, 0.94, at=c), 0, 0, 0.018, 0.012)
    f = face(0, 0.47, 0.56, at=c)
    # Fire door: heavy frame, grate over the embers, hinges and a spin handle.
    k.box((0, 0, 0.03), (0.50, 0.40, 0.10), FRAME, bev=0.014, rm=METAL, m=f)
    k.mark(f, 0, 0.03, 0.36, 0.22, HOT, glow=FIRE, out=0.082)
    for i in range(5):
        k.box((-0.144 + i * 0.072, 0.03, 0.088), (0.018, 0.24, 0.022), VOID, rm=MATTE, m=f)
    k.plate(f, 0, -0.145, 0.42, 0.055, 0.02, ORANGE, bev=0.006, lift=0.079)
    for v in (-0.10, 0.12):
        k.tube((-0.265, v - 0.035, 0.06), (-0.265, v + 0.035, 0.06), 0.026, ALLOY, verts=8, rm=METAL, m=f)
    k.handle(f @ Matrix.Translation((0, 0, 0.08)), 0.215, 0.02, 0.18, ALLOY, out=0.05, vertical=True)
    # Fuel hopper with a hinged lid on the crown.
    k.box((c[0], 0.02, 1.25), (0.42, 0.42, 0.24), IVORY, bev=0.014, taper=(1.28, 1.28))
    k.box((c[0], 0.02, 1.385), (0.60, 0.60, 0.040), FRAME, bev=0.010, rm=METAL)
    k.box((c[0], 0.02, 1.415), (0.50, 0.50, 0.026), ORANGE, bev=0.008)
    k.handle(top(c[0], -0.12, 1.425), 0, 0, 0.22, ALLOY, out=0.04)
    # Exhaust stack from the back.
    k.hose([(c[0] + 0.30, 0.34, 0.86), (0.40, 0.46, 1.02), (0.42, 0.46, 1.30)], 0.075, STEEL, verts=10, steps=4, rm=METAL, clamps=False)
    k.lathe([(0.095, 1.28), (0.095, 1.36), (0.075, 1.37), (0.075, 1.60), (0.10, 1.61), (0.10, 1.66), (0.06, 1.66)], STEEL, verts=10, rm=METAL,
            at=(0.42, 0.46), bands={0: (ORANGE, PAINT, 0.0), 5: (VOID, MATTE, 0.0), 90: (VOID, MATTE, 0.0)})
    k.box((0.42, 0.46, 1.715), (0.24, 0.24, 0.018), FRAME, rm=METAL, rot=(0, 14, 0))
    k.box((0.49, 0.46, 1.685), (0.018, 0.05, 0.07), FRAME, rm=METAL)
    # Alternator: finned block with a coupling, panel and power lead.
    k.box((0.50, -0.02, 0.48), (0.38, 0.74, 0.62), IVORY, bev=0.018)
    for i in range(6):
        k.box((0.50, -0.30 + i * 0.112, 0.81), (0.30, 0.045, 0.055), STEEL, rm=METAL, bev=0.006)
    r = face(90, 0.69, 0.48, at=(0, -0.02))
    k.vent(r, 0, 0.04, 0.50, 0.34, 6)
    k.mark(r, 0, -0.22, 0.56, 0.035, ORANGE)
    a = face(0, 0.39, 0.48, at=(0.50, 0))
    k.screen(a, 0, 0.13, 0.22, 0.14, "dial", MINT)
    k.gauge(a, -0.09, -0.09, 0.055)
    k.lamp_socket(a, 0.09, -0.09, 0.040)
    k.mark(a, 0, -0.22, 0.26, 0.035, ORANGE)
    k.hose([(0.60, 0.33, 0.40), (0.62, 0.50, 0.34), (0.50, 0.62, 0.18)], 0.028, steps=4)
    return k, {}


def power_pole():
    k = Kit()
    k.lathe([(0.27, 0.0), (0.27, 0.05), (0.22, 0.08), (0.13, 0.12), (0.12, 0.22)], FRAME, verts=12, rm=METAL)
    for i in range(4):
        a = math.radians(45 + 90 * i)
        k.bolt(top(math.cos(a) * 0.225, math.sin(a) * 0.225, 0.06), 0, 0, 0.022, 0.022)
        k.box((math.cos(a) * 0.12, math.sin(a) * 0.12, 0.17), (0.12, 0.020, 0.16), STEEL, rm=METAL, rot=(0, 0, 45 + 90 * i))
    k.lathe([(0.085, 0.16), (0.075, 1.02), (0.095, 1.03), (0.095, 1.09), (0.072, 1.10), (0.066, 1.52), (0.10, 1.535), (0.10, 1.665), (0.064, 1.68),
             (0.056, 2.46)], IVORY, verts=8, turn=22.5,
            bands={1: (ORANGE, PAINT, 0.0), 2: (ORANGE, PAINT, 0.0), 3: (ORANGE, PAINT, 0.0), 5: (FRAME, METAL, 0.0), 6: (FRAME, METAL, 0.0),
                   7: (FRAME, METAL, 0.0)})
    # Collar at 1.6 m: the power links meet the pole here.
    for i in range(4):
        k.mark(face(90 * i, 0.0935, 1.60), 0, 0, 0.045, 0.07, MINT, glow=SCREEN, out=0.002)
    k.lamp_socket(face(0, 0.070, 1.40), 0, 0, 0.030)
    k.box((0, -0.095, 0.62), (0.15, 0.06, 0.24), STEEL, bev=0.010, rm=METAL)
    k.mark(face(0, 0.125, 0.62), 0, 0.03, 0.085, 0.10, AMBER)
    k.mark(face(0, 0.126, 0.62), 0, 0.03, 0.022, 0.07, VOID, shear=0.025)
    # Crossarm with ribbed insulators, and braces.
    k.box((0, 0, 2.30), (0.84, 0.075, 0.085), ORANGE, bev=0.012)
    k.box((0, 0, 2.30), (0.17, 0.15, 0.13), FRAME, bev=0.012, rm=METAL)
    for s in (-1, 1):
        k.bar((s * 0.06, 0, 2.05), (s * 0.27, 0, 2.27), 0.028, 0.028, STEEL, rm=METAL)
        k.lathe([(0.030, 2.34), (0.062, 2.36), (0.062, 2.375), (0.034, 2.39), (0.055, 2.41), (0.055, 2.425), (0.030, 2.44), (0.044, 2.46), (0.044, 2.475),
                 (0.016, 2.50)], BONE, verts=8, at=(s * 0.35, 0))
        k.hose([(s * 0.35, 0, 2.49), (s * 0.24, 0, 2.56), (s * 0.05, 0, 2.44)], 0.010, verts=5, steps=4, clamps=False)
    k.lathe([(0.075, 2.44), (0.085, 2.47), (0.085, 2.50), (0.062, 2.51), (0.062, 2.63), (0.085, 2.64), (0.085, 2.67), (0.03, 2.72)], FRAME, verts=10,
            rm=METAL, bands={3: (MINT, LIT, LAMP)})
    return k, {}


# --- farming -----------------------------------------------------------------------------------------

def _growbed(s, plots, cols):
    """A planter: outer size s + 0.2, soil at 0.54 m, wall top at 0.64 m."""
    k = Kit()
    o = s + 0.2
    k.feet(o - 0.04, o - 0.04, 0.09, 0.20)
    k.box((0, 0, 0.285), (o - 0.05, o - 0.05, 0.43), FRAME, rm=METAL)
    for yaw in (0, 90, 180, 270):
        m = face(yaw, o / 2 - 0.025, 0.30)
        w = o - 0.24
        k.panels(m, w, 0.38, cols, 1, IVORY, t=0.022, bev=0.009)
        k.plate(m, 0, -0.165, w, 0.045, 0.030, ORANGE, bev=0.006)
        u = m @ Matrix.Translation((0, 0, 0))
        # Rim: a rolled tray edge.
        k.box((0, 0.285, -0.028), (o - 0.12, 0.11, 0.105), STEEL, bev=0.016, rm=METAL, m=u)
    for sx in (-1, 1):
        for sy in (-1, 1):
            c = (sx * (o / 2 - 0.065), sy * (o / 2 - 0.065))
            k.box((*c, 0.33), (0.145, 0.145, 0.56), BONE, bev=0.018)
            k.box((*c, 0.625), (0.115, 0.115, 0.045), ORANGE, bev=0.012)
    # Soil: furrowed, clumpy, mounded at each plot.
    n = 9 * (2 if plots > 1 else 1) + 1
    bm = bmesh.new()
    spots = [(0, 0)] if plots == 1 else [(sx * 0.55, sy * 0.55) for sx in (-1, 1) for sy in (-1, 1)]
    half = s / 2 - 0.02
    grid = []
    for j in range(n):
        row = []
        for i in range(n):
            x, y = -half + 2 * half * i / (n - 1), -half + 2 * half * j / (n - 1)
            z = 0.530 + 0.016 * math.sin(x * 21.0) + 0.020 * noise.noise(Vector((x * 5, y * 5, s)))
            r = min(math.hypot(x - px, y - py) for px, py in spots)
            z += 0.022 * math.exp(-(r / 0.16) ** 2)
            row.append(bm.verts.new((x, y, z)))
        grid.append(row)
    for j in range(n - 1):
        for i in range(n - 1):
            bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]))
    k.add(hs.obj_from_bm(bm, "soil"), lambda co, nn: lerp3((0.27, 0.19, 0.14), (0.47, 0.35, 0.25), 0.5 + 0.5 * noise.noise(co * 9.0) +
                                                           (co.z - 0.53) * 9.0), MATTE)
    for i in range(6 if plots == 1 else 12):  # pebbles
        a = i * 2.4
        x, y = math.cos(a) * half * (0.45 + 0.08 * (i % 6)), math.sin(a) * half * (0.45 + 0.08 * (i % 6))
        k.tube((x, y, 0.53), (x, y, 0.556), 0.034, (0.50, 0.47, 0.44), verts=5, r2=0.022, rm=MATTE)
    # Drip irrigation: feed pipe along the back and a dripper leaning over each plot.
    k.tube((-half + 0.05, half - 0.05, 0.635), (half - 0.05, half - 0.05, 0.635), 0.020, STEEL, verts=6, rm=METAL)
    for x in sorted(set(p[0] for p in spots)):
        k.tube((x + 0.20, half - 0.05, 0.635), (x + 0.20, -half + 0.20, 0.625), 0.013, RUBBER, verts=5, rm=MATTE)
        for px, py in spots:
            if px == x:
                k.tube((x + 0.20, py, 0.628), (x + 0.10, py, 0.60), 0.012, ORANGE, verts=5, r2=0.007)
    # Sight glass on the front; the game scales the water column inside it (0.40 m tall, foot at 0.12).
    f = face(0, o / 2, 0.0, at=(GAUGE_X[plots > 1], 0))
    k.plate(f, 0, 0.30, 0.20, 0.42, 0.022, FRAME, bev=0.008, rm=METAL)
    k.mark(f, 0, 0.32, 0.10, 0.34, VOID, out=0.023, rm=GLASS)
    for i in range(5):
        k.mark(f, 0.078, 0.16 + 0.08 * i, 0.028 if i % 2 == 0 else 0.018, 0.007, IVORY, out=0.024)
    for v in (0.125, 0.505):
        k.box((0, v, 0.030), (0.105, 0.030, 0.045), ALLOY, bev=0.006, rm=METAL, m=f)
    return k, {}


GAUGE_X = {False: 0.30, True: 0.55}


def growbed_large():
    return _growbed(2.2, 4, 4)


def hydro_bed():
    return _growbed(1.2, 1, 2)


def _collector(filtered):
    k = Kit()
    k.lathe([(0.60, 0.0), (0.60, 0.05), (0.56, 0.08), (0.52, 0.09), (0.47, 0.14), (0.47, 0.20), (0.405, 0.21), (0.405, 0.14)], IVORY, verts=20,
            bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 3: (IVORY, PAINT, 0.0), 4: (ORANGE, PAINT, 0.0), 5: (STEEL, METAL, 0.0),
                   6: (VOID, MATTE, 0.0), 90: (VOID, MATTE, 0.0)})
    for i in range(8):
        k.bolt(top(math.cos(i * math.pi / 4 + 0.39) * 0.565, math.sin(i * math.pi / 4 + 0.39) * 0.565, 0.06), 0, 0, 0.020, 0.022)
    # Cage posts, belly band and the top collar.
    for i in range(4):
        a = math.radians(45 + 90 * i)
        x, y = math.cos(a) * 0.435, math.sin(a) * 0.435
        k.box((x, y, 0.66), (0.055, 0.045, 1.02), STEEL, bev=0.010, rm=METAL, rot=(0, 0, 45 + 90 * i))
        k.box((x * 1.03, y * 1.03, 0.60), (0.06, 0.075, 0.09), ORANGE, bev=0.010, rot=(0, 0, 45 + 90 * i))
    k.ring((0, 0, 0.60), 0.425, 0.405, 0.035, FRAME, verts=20, rm=METAL)
    k.lathe([(0.40, 1.10), (0.47, 1.12), (0.47, 1.20), (0.40, 1.24), (0.20, 1.25)], IVORY, verts=20,
            bands={0: (FRAME, METAL, 0.0), 3: (FRAME, METAL, 0.0), 90: (VOID, MATTE, 0.0)})
    # Dew funnel: open bowl, ribbed outside, condenser rings and a debris screen inside.
    k.lathe([(0.15, 1.24), (0.19, 1.27), (0.52, 1.40), (0.82, 1.565), (0.86, 1.57), (0.87, 1.60), (0.83, 1.61), (0.80, 1.60), (0.50, 1.44), (0.16, 1.32)],
            BONE, verts=24, bands={0: (FRAME, METAL, 0.0), 3: (ORANGE, PAINT, 0.0), 4: (ORANGE, PAINT, 0.0), 5: (ORANGE, PAINT, 0.0),
                                   7: (STEEL, GLASS, 0.0), 8: (STEEL, GLASS, 0.0), 90: (VOID, MATTE, 0.0)})
    for i in range(12):
        a = math.tau * i / 12
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.20, s * 0.20, 1.265), (c * 0.80, s * 0.80, 1.545), 0.022, 0.035, STEEL, rm=METAL)
        if i % 2 == 0:
            k.bar((c * 0.16, s * 0.16, 1.475), (c * 0.80, s * 0.80, 1.60), 0.014, 0.012, ALLOY, rm=BARE)
    for r, z in ((0.30, 1.502), (0.48, 1.538), (0.66, 1.573)):
        k.lathe([(r - 0.010, z), (r, z + 0.014), (r + 0.010, z)], LENS if r < 0.4 else ALLOY, verts=20, rm=BARE, caps=False)
    k.lathe([(0.17, 1.46), (0.17, 1.49), (0.06, 1.53)], ORANGE, verts=10)
    # Tap, drip shelf and level scale on the front.
    f = face(0, 0.46, 0.0)
    k.box((0, 0.27, 0.0), (0.13, 0.16, 0.10), FRAME, bev=0.012, rm=METAL, m=f)
    k.tube((0, 0.27, 0.04), (0, 0.27, 0.13), 0.026, ALLOY, verts=8, rm=BARE, m=f)
    k.tube((0, 0.275, 0.12), (0, 0.205, 0.13), 0.021, ALLOY, verts=8, rm=BARE, m=f)
    k.box((0, 0.325, 0.09), (0.12, 0.020, 0.030), ORANGE, bev=0.005, m=f)
    k.tube((0, 0.29, 0.09), (0, 0.32, 0.09), 0.010, ALLOY, verts=6, rm=BARE, m=f)
    k.box((0, 0.115, 0.10), (0.24, 0.022, 0.18), STEEL, bev=0.006, rm=METAL, m=f)
    for i in range(4):
        k.mark(top(0, -0.51 - i * 0.032, 0.126), 0, 0, 0.18, 0.012, VOID, out=0.001)
    g = face(0, 0.405, 0.0)
    k.plate(g, 0.13, 0.72, 0.042, 0.62, 0.012, IVORY, rm=PAINT)
    for i in range(7):
        k.mark(g, 0.13, 0.46 + i * 0.087, 0.030 if i % 3 == 0 else 0.018, 0.008, ORANGE if i % 3 == 0 else VOID, out=0.013)
    if filtered:
        # Filter cartridge clamped to the right side, plumbed top and bottom.
        x = 0.62
        k.box((0.50, 0, 0.36), (0.12, 0.13, 0.06), STEEL, bev=0.008, rm=METAL)
        k.box((0.50, 0, 0.82), (0.12, 0.13, 0.06), STEEL, bev=0.008, rm=METAL)
        k.lathe([(0.09, 0.20), (0.125, 0.23), (0.125, 0.32), (0.108, 0.33), (0.108, 0.86), (0.125, 0.87), (0.125, 0.96), (0.07, 1.00)], IVORY, verts=14,
                at=(x, 0), bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 2: (FRAME, METAL, 0.0), 4: (FRAME, METAL, 0.0), 5: (ORANGE, PAINT, 0.0),
                                  6: (ORANGE, PAINT, 0.0)})
        for i in range(5):
            k.lathe([(0.111, 0.40 + i * 0.09), (0.111, 0.44 + i * 0.09)], MINT if i % 2 == 0 else STEEL, verts=14, at=(x, 0), caps=False,
                    glow=0.24 if i % 2 == 0 else 0.0)
        k.hose([(x, 0, 0.99), (x, 0, 1.08), (0.54, 0, 1.17), (0.45, 0, 1.17)], 0.028, verts=8, steps=4)
        k.hose([(x, 0, 0.21), (0.60, -0.10, 0.13), (0.48, -0.20, 0.16)], 0.024, verts=8, steps=4)
        k.gauge(face(45, 0.105, 0.60, at=(x, 0)), 0, 0, 0.05)
    # Sight glass (own object: drawn with the shared glass material).
    glass = Kit()
    glass.lathe([(0.395, 0.17), (0.395, 1.12)], (1, 1, 1), verts=20, caps=False)
    return k, {"Glass": (glass, (0, 0, 0))}


def water_condenser():
    return _collector(False)


def filtered_collector():
    return _collector(True)


def grow_light():
    k = Kit()
    k.lathe([(0.21, 0.0), (0.21, 0.05), (0.17, 0.08), (0.07, 0.11), (0.055, 0.20)], FRAME, verts=12, rm=METAL)
    k.lathe([(0.040, 0.14), (0.040, 0.98), (0.056, 0.99), (0.056, 1.07), (0.032, 1.08), (0.030, 1.72)], IVORY, verts=10,
            bands={1: (ORANGE, PAINT, 0.0), 2: (ORANGE, PAINT, 0.0), 3: (ORANGE, PAINT, 0.0), 4: (ALLOY, BARE, 0.0)})
    k.box((0, 0, 1.03), (0.05, 0.16, 0.035), FRAME, rm=METAL, bev=0.006)
    k.box((0, -0.065, 0.60), (0.13, 0.085, 0.20), STEEL, bev=0.012, rm=METAL)
    f = face(0, 0.1075, 0.60)
    k.screen(f, 0, 0.035, 0.07, 0.05, "bars", MINT, depth=0.010)
    k.buttons(f, 0, -0.055, [ORANGE, IVORY], pitch=0.045, s=0.024, glow=0.0)
    k.hose([(0, -0.10, 0.50), (0.08, -0.12, 0.30), (0.15, -0.14, 0.05)], 0.013, steps=4, clamps=False)
    k.hose([(0, -0.08, 0.70), (0.05, -0.06, 1.20), (0.06, -0.03, 1.66), (0.26, -0.02, 1.80)], 0.011, steps=4, clamps=False)
    # Articulated arm and the finned lamp head; the lit face is the "Lamp" part.
    k.tube((0, -0.05, 1.72), (0, 0.05, 1.72), 0.052, ORANGE, verts=10)
    k.bar((0, 0, 1.72), (0.50, 0, 1.86), 0.040, 0.055, STEEL, rm=METAL, bev=0.008)
    k.tube((0.50, -0.05, 1.86), (0.50, 0.05, 1.86), 0.046, ORANGE, verts=10)
    k.box((0.56, 0, 1.825), (0.10, 0.10, 0.10), FRAME, bev=0.010, rm=METAL)
    h = Matrix.Translation((0.58, 0, 1.735)) @ Matrix.Rotation(math.radians(8), 4, "Y")
    k.box((0, 0, 0.0), (0.62, 0.44, 0.065), IVORY, bev=0.016, m=h)
    for i in range(7):
        k.box((-0.24 + i * 0.08, 0, 0.055), (0.018, 0.34, 0.055), STEEL, rm=METAL, m=h)
    for s in (-1, 1):
        k.box((0, s * 0.212, -0.045), (0.60, 0.018, 0.055), FRAME, rm=METAL, m=h)
        k.box((s * 0.302, 0, -0.045), (0.018, 0.42, 0.055), FRAME, rm=METAL, m=h)
    lamp = Kit()
    lamp.at = Matrix.Rotation(math.radians(8), 4, "Y")
    lamp.box((0, 0, 0), (0.58, 0.40, 0.012), (1, 1, 1))
    for i in range(5):
        for j in range(3):
            lamp.box((-0.22 + i * 0.11, -0.12 + j * 0.12, -0.010), (0.065, 0.065, 0.014), (1, 1, 1))
    return k, {"Lamp": (lamp, (0.575, 0, 1.70))}


# --- life support, lights, signals ---------------------------------------------------------------------

def oxygenator():
    k = Kit()
    k.lathe([(0.62, 0.0), (0.62, 0.06), (0.57, 0.10), (0.57, 0.22), (0.50, 0.27)], FRAME, verts=20, rm=METAL,
            bands={2: (ORANGE, PAINT, 0.0)})
    for i in range(8):
        k.box((math.cos(i * math.pi / 4) * 0.57, math.sin(i * math.pi / 4) * 0.57, 0.12), (0.09, 0.11, 0.16), IVORY, bev=0.014, rot=(0, 0, i * 45))
    k.lathe([(0.44, 0.26), (0.44, 0.40), (0.47, 0.42), (0.47, 0.47), (0.44, 0.48), (0.44, 1.30), (0.48, 1.32), (0.48, 1.38), (0.45, 1.39), (0.45, 1.46),
             (0.52, 1.50), (0.58, 1.60), (0.58, 1.92), (0.60, 1.93), (0.60, 1.98), (0.53, 1.98), (0.51, 1.90), (0.50, 1.66), (0.12, 1.64)], IVORY, verts=20,
            bands={0: (STEEL, METAL, 0.0), 1: (ORANGE, PAINT, 0.0), 2: (ORANGE, PAINT, 0.0), 3: (ORANGE, PAINT, 0.0), 5: (ORANGE, PAINT, 0.0),
                   6: (ORANGE, PAINT, 0.0), 7: (FRAME, METAL, 0.0), 8: (MINT, LIT, 0.36), 9: (FRAME, METAL, 0.0), 12: (ORANGE, PAINT, 0.0),
                   13: (ORANGE, PAINT, 0.0), 14: (FRAME, METAL, 0.0), 15: (VOID, MATTE, 0.0), 16: (VOID, MATTE, 0.0), 17: (VOID, MATTE, 0.0),
                   90: (FRAME, METAL, 0.0)})
    # Intake grille over the fan.
    for r in (0.22, 0.38):
        k.ring((0, 0, 1.955), r + 0.010, r - 0.010, 0.018, ALLOY, verts=16, rm=METAL)
    for i in range(4):
        k.box((0, 0, 1.955), (1.04, 0.022, 0.020), ALLOY, rm=METAL, rot=(0, 0, 45 * i + 22.5))
    k.tube((0, 0, 1.94), (0, 0, 1.985), 0.085, ORANGE, verts=10)
    for i in range(12):  # side intake louvres
        k.box((math.cos(math.tau * i / 12) * 0.584, math.sin(math.tau * i / 12) * 0.584, 1.75), (0.014, 0.15, 0.20), FRAME, rm=METAL,
              rot=(0, 0, 30 * i + 14))
    # Front service panel: display, gauge, status lamp.
    f = face(0, 0.43, 0.88)
    k.box((0, 0, 0.02), (0.42, 0.66, 0.08), STEEL, bev=0.016, rm=METAL, m=f)
    p = f @ Matrix.Translation((0, 0, 0.0585))
    k.screen(p, 0, 0.16, 0.28, 0.20, "graph", MINT)
    k.gauge(p, -0.085, -0.085, 0.065)
    k.gauge(p, 0.085, -0.085, 0.065)
    k.lamp_socket(p, 0, -0.235, 0.040)
    k.buttons(p, 0.13, -0.235, [ORANGE], s=0.045)
    # Oxygen bottles strapped to the flanks and the scrubber tubes at the back.
    for s in (-1, 1):
        for a in (0.24, -0.30):
            x, y = math.cos(a) * 0.54 * s, math.sin(a) * 0.54
            k.bottle(x, y, 0.27, 0.72, 0.105, BONE, MINT)
        k.hose([(s * 0.55, -0.02, 1.06), (s * 0.60, 0.02, 1.22), (s * 0.48, 0.0, 1.36)], 0.022, steps=4)
        k.bar((s * 0.655, -0.24, 0.62), (s * 0.655, 0.20, 0.62), 0.016, 0.05, ORANGE)
    for a in (55, 90, 125):
        x, y = math.cos(math.radians(a)) * 0.50, math.sin(math.radians(a)) * 0.50
        k.tube((x, y, 0.28), (x, y, 1.30), 0.060, COPPER if a == 90 else STEEL, verts=8, rm=METAL)
    fan = Kit()
    fan.tube((0, 0, -0.06), (0, 0, 0.05), 0.10, ORANGE, verts=10, r2=0.07)
    for i in range(5):
        a = math.tau * i / 5
        m = Matrix.Rotation(a, 4, "Z")
        fan.box((0.28, 0, 0), (0.40, 0.17, 0.016), ALLOY, rm=METAL, rot=(24, 0, 0), m=m, bev=0.005)
    return k, {"Fan": (fan, (0, 0, 1.84))}


def o2_tether():
    k = Kit()
    for i in range(3):
        a = math.radians(90 + 120 * i)
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.03, s * 0.03, 0.20), (c * 0.17, s * 0.17, 0.035), 0.030, 0.034, STEEL, rm=METAL)
        k.tube((c * 0.175, s * 0.175, 0), (c * 0.175, s * 0.175, 0.045), 0.050, FRAME, verts=8, r2=0.034, rm=METAL)
    k.lathe([(0.030, 0.0), (0.050, 0.14), (0.062, 0.15), (0.062, 0.24), (0.042, 0.26), (0.038, 0.86), (0.052, 0.87), (0.052, 0.92), (0.036, 0.93),
             (0.032, 1.34), (0.058, 1.37), (0.070, 1.42), (0.070, 1.48), (0.045, 1.50)], IVORY, verts=10,
            bands={0: (ALLOY, BARE, 0.0), 1: (FRAME, METAL, 0.0), 2: (FRAME, METAL, 0.0), 3: (FRAME, METAL, 0.0), 5: (ORANGE, PAINT, 0.0),
                   6: (ORANGE, PAINT, 0.0), 7: (ORANGE, PAINT, 0.0), 9: (FRAME, METAL, 0.0), 10: (FRAME, METAL, 0.0), 11: (ORANGE, PAINT, 0.0),
                   12: (FRAME, METAL, 0.0), 90: (FRAME, METAL, 0.0)})
    # Regulator with a gauge, a small bottle and the breather hose up to the head.
    k.box((0, -0.055, 0.66), (0.10, 0.07, 0.13), STEEL, bev=0.010, rm=METAL)
    k.gauge(face(0, 0.09, 0.67), 0, 0, 0.036)
    k.bottle(0.0, 0.085, 0.36, 0.34, 0.045, BONE, ORANGE, verts=8)
    k.ring((0, 0.03, 0.50), 0.096, 0.088, 0.022, FRAME, verts=8, rm=METAL)
    k.hose([(0.04, -0.06, 0.70), (0.11, -0.03, 0.86), (0.10, 0.0, 1.20), (0.055, 0.0, 1.40)], 0.012, steps=4, clamps=False)
    for i in range(3):  # guard prongs round the lamp
        a = math.radians(30 + 120 * i)
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.062, s * 0.062, 1.47), (c * 0.108, s * 0.108, 1.58), 0.014, 0.014, ALLOY, rm=METAL)
        k.bar((c * 0.108, s * 0.108, 1.575), (c * 0.075, s * 0.075, 1.70), 0.014, 0.014, ALLOY, rm=METAL)
    tip = Kit()
    tip.lathe([(0.030, -0.095), (0.074, -0.060), (0.086, -0.010), (0.080, 0.040), (0.050, 0.080), (0.012, 0.096)], (1, 1, 1), verts=10)
    return k, {"Tip": (tip, (0, 0, 1.60))}


def beacon():
    k = Kit()
    for i in range(3):
        a = math.radians(90 + 120 * i)
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.03, s * 0.03, 0.46), (c * 0.24, s * 0.24, 0.04), 0.030, 0.036, STEEL, rm=METAL)
        k.bar((c * 0.03, s * 0.03, 0.16), (c * 0.17, s * 0.17, 0.16), 0.020, 0.020, FRAME, rm=METAL)
        k.tube((c * 0.25, s * 0.25, 0), (c * 0.25, s * 0.25, 0.04), 0.060, FRAME, verts=8, r2=0.045, rm=METAL)
    k.lathe([(0.035, 0.08), (0.055, 0.12), (0.055, 0.50), (0.070, 0.51), (0.070, 0.56), (0.050, 0.57), (0.045, 1.30), (0.062, 1.31), (0.062, 1.37),
             (0.044, 1.38), (0.040, 1.84), (0.090, 1.88), (0.090, 1.93), (0.050, 1.94)], IVORY, verts=10,
            bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 2: (ORANGE, PAINT, 0.0), 3: (ORANGE, PAINT, 0.0), 4: (ORANGE, PAINT, 0.0),
                   6: (ORANGE, PAINT, 0.0), 7: (ORANGE, PAINT, 0.0), 8: (ORANGE, PAINT, 0.0), 10: (FRAME, METAL, 0.0), 11: (FRAME, METAL, 0.0),
                   12: (FRAME, METAL, 0.0)})
    # Battery pack with a label, and a pair of small solar leaves.
    k.box((0, -0.075, 0.78), (0.15, 0.09, 0.24), STEEL, bev=0.012, rm=METAL)
    f = face(0, 0.12, 0.78)
    k.mark(f, 0, 0.06, 0.10, 0.035, ORANGE)
    k.vent(f, 0, -0.045, 0.09, 0.08, 3)
    k.hose([(0.05, -0.08, 0.90), (0.09, -0.06, 1.15), (0.055, -0.01, 1.60)], 0.010, steps=4, clamps=False)
    for s in (-1, 1):
        m = Matrix.Translation((s * 0.17, 0, 1.52)) @ Matrix.Rotation(math.radians(s * -28), 4, "Y")
        k.box((0, 0, 0), (0.24, 0.20, 0.018), ALLOY, rm=METAL, m=m)
        for i in range(2):
            for j in range(2):
                k.mark(m, -0.055 + i * 0.11, -0.045 + j * 0.09, 0.10, 0.08, CELL_LIGHT, out=0.0105, rm=(0.16, 0.25))
        k.box((s * 0.05, 0, 1.47), (0.06, 0.05, 0.05), FRAME, rm=METAL)
    # Lantern cage; the lens inside takes the builder's suit colour.
    for i in range(4):
        a = math.radians(45 + 90 * i)
        k.box((math.cos(a) * 0.082, math.sin(a) * 0.082, 2.03), (0.016, 0.016, 0.22), ALLOY, rm=METAL)
    k.lathe([(0.092, 2.12), (0.092, 2.15), (0.050, 2.19), (0.050, 2.20)], FRAME, verts=10, rm=METAL)
    lens = Kit()
    lens.lathe([(0.045, -0.095), (0.066, -0.080), (0.054, -0.055), (0.066, -0.030), (0.054, 0.0), (0.066, 0.030), (0.054, 0.055), (0.066, 0.080),
                (0.045, 0.095)], (1, 1, 1), verts=10)
    return k, {"Lens": (lens, (0, 0, 2.03))}


def glow_lamp():
    k = Kit()
    k.lathe([(0.17, 0.0), (0.17, 0.04), (0.13, 0.07), (0.065, 0.10), (0.055, 0.22), (0.045, 0.24), (0.040, 0.72), (0.055, 0.73), (0.055, 0.80),
             (0.038, 0.81), (0.034, 1.14), (0.075, 1.20), (0.105, 1.25), (0.105, 1.29), (0.060, 1.30)], IVORY, verts=10,
            bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 2: (FRAME, METAL, 0.0), 3: (FRAME, METAL, 0.0), 4: (FRAME, METAL, 0.0),
                   6: (ORANGE, PAINT, 0.0), 7: (ORANGE, PAINT, 0.0), 8: (ORANGE, PAINT, 0.0), 10: (FRAME, METAL, 0.0), 11: (FRAME, METAL, 0.0),
                   12: (ORANGE, PAINT, 0.0), 13: (FRAME, METAL, 0.0), 90: (FRAME, METAL, 0.0)})
    for i in range(4):
        k.bolt(top(math.cos(i * math.pi / 2 + 0.78) * 0.145, math.sin(i * math.pi / 2 + 0.78) * 0.145, 0.045), 0, 0, 0.016, 0.020)
    for i in range(3):  # claw holding the crystal
        a = math.radians(90 + 120 * i)
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.085, s * 0.085, 1.27), (c * 0.150, s * 0.150, 1.40), 0.022, 0.020, STEEL, rm=METAL)
        k.bar((c * 0.150, s * 0.150, 1.39), (c * 0.125, s * 0.125, 1.52), 0.020, 0.018, STEEL, rm=METAL)
        k.box((c * 0.122, s * 0.122, 1.525), (0.030, 0.026, 0.030), ORANGE, rot=(0, 0, 90 + 120 * i))
    k.box((0, -0.060, 0.50), (0.075, 0.045, 0.13), STEEL, bev=0.008, rm=METAL)
    k.mark(face(0, 0.0825, 0.50), 0, 0.02, 0.040, 0.040, ORANGE)
    # A main crystal with two side shoots.
    c = Kit()

    def shard(base, tilt, yaw, r, h):
        m = Matrix.Translation(base) @ Matrix.Rotation(math.radians(yaw), 4, "Z") @ Matrix.Rotation(math.radians(tilt), 4, "Y")
        c.lathe([(r * 0.55, 0), (r, h * 0.30), (r * 0.86, h * 0.72), (0.004, h)], (1, 1, 1), verts=6, m=m)
    shard((0, 0, -0.20), 4, 20, 0.075, 0.44)
    shard((0.030, 0.01, -0.19), 24, -30, 0.045, 0.26)
    shard((-0.020, 0.02, -0.19), 26, 150, 0.040, 0.22)
    return k, {"Crystal": (c, (0, 0, 1.50))}


def signal_array():
    k = Kit()
    # Equipment base: octagonal skirt with service doors, levelling jacks.
    k.lathe([(0.92, 0.05), (0.92, 0.12), (0.84, 0.14), (0.78, 0.40), (0.62, 0.46), (0.40, 0.48)], IVORY, verts=8, turn=22.5,
            bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 3: (STEEL, METAL, 0.0), 4: (STEEL, METAL, 0.0), 90: (STEEL, METAL, 0.0)})
    for i in range(4):
        a = math.radians(45 + 90 * i)
        x, y = math.cos(a), math.sin(a)
        k.tube((x * 0.88, y * 0.88, 0), (x * 0.88, y * 0.88, 0.05), 0.12, RUBBER, verts=10, rm=MATTE)
        k.tube((x * 0.88, y * 0.88, 0.04), (x * 0.88, y * 0.88, 0.20), 0.055, ORANGE, verts=8)
    for i in range(8):
        f = face(45 * i, 0.745, 0.27, 13)
        if i == 0:
            k.plate(f, 0, 0, 0.56, 0.22, 0.020, FRAME, bev=0.008, rm=METAL)
            p = f @ Matrix.Translation((0, 0, 0.019))
            k.screen(p, -0.10, 0.01, 0.28, 0.13, "graph", MINT)
            k.lamp_socket(p, 0.19, 0.03, 0.036)
        elif i in (2, 6):
            k.vent(f, 0, 0, 0.42, 0.18, 4)
        else:
            k.plate(f, 0, 0, 0.50, 0.20, 0.014, BONE, bev=0.007)
            k.mark(f, 0, -0.055, 0.40, 0.022, ORANGE, out=0.015)
    # Lattice mast: three chords, rungs and braces around a cable riser.
    n = 5
    z0, z1 = 0.46, 2.62
    pts = lambda i, z: (math.cos(math.radians(30 + 120 * i)) * (0.30 - 0.15 * (z - z0) / (z1 - z0)),  # noqa: E731
                        math.sin(math.radians(30 + 120 * i)) * (0.30 - 0.15 * (z - z0) / (z1 - z0)), z)
    for i in range(3):
        k.bar(pts(i, z0), pts(i, z1), 0.050, 0.050, IVORY)
        k.box((pts(i, z0)[0], pts(i, z0)[1], 0.50), (0.12, 0.12, 0.06), FRAME, bev=0.010, rm=METAL)
        for j in range(n):
            za, zb = z0 + (z1 - z0) * j / n, z0 + (z1 - z0) * (j + 1) / n
            k.bar(pts(i, za), pts((i + 1) % 3, zb), 0.024, 0.024, STEEL, rm=METAL)
            if j:
                k.bar(pts(i, za), pts((i + 1) % 3, za), 0.026, 0.026, ORANGE if j == 3 else STEEL, rm=METAL)
    k.tube((0, 0, 0.46), (0, 0, 2.62), 0.055, RUBBER, verts=8, rm=MATTE)
    k.lathe([(0.20, 2.58), (0.23, 2.61), (0.23, 2.70), (0.15, 2.72), (0.13, 2.86)], FRAME, verts=12, rm=METAL, bands={1: (ORANGE, PAINT, 0.0)})
    # Dish on a yoke, leaning 30 degrees to the front.
    m = face(0, 0.10, 3.0, 60)
    prof = []
    for i in range(6):
        r = 0.16 + (1.08 - 0.16) * i / 5
        prof.append((r, -0.20 + 0.40 * (r / 1.08) ** 2))
    back = [(r, z - 0.030) for r, z in prof]
    k.lathe(back + [(1.11, 0.185), (1.11, 0.215)] + list(reversed(prof)), IVORY, verts=24, m=m, caps=False,
            bands={5: (ORANGE, PAINT, 0.0), 6: (ORANGE, PAINT, 0.0), 7: (ORANGE, PAINT, 0.0), 9: (BONE, PAINT, 0.0), 11: (BONE, PAINT, 0.0)})
    k.lathe([(0.17, -0.27), (0.20, -0.24), (0.20, -0.18), (0.10, -0.15)], STEEL, verts=12, rm=METAL, m=m)
    for i in range(8):
        a = math.tau * i / 8
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.18, s * 0.18, -0.25), (c * 0.72, s * 0.72, -0.075), 0.026, 0.045, STEEL, rm=METAL, m=m)
        k.bar((c * 0.72, s * 0.72, -0.075), (c * 1.08, s * 1.08, 0.165), 0.024, 0.040, STEEL, rm=METAL, m=m)
    for i in range(3):  # feed tripod
        a = math.tau * i / 3 + math.pi / 2
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.80, s * 0.80, 0.02), (c * 0.07, s * 0.07, 0.72), 0.024, 0.024, ALLOY, rm=METAL, m=m)
    k.lathe([(0.05, 0.60), (0.11, 0.66), (0.11, 0.80), (0.06, 0.84)], FRAME, verts=10, rm=METAL, m=m, bands={0: (MINT, LIT, LAMP), 2: (ORANGE, PAINT, 0.0)})
    k.tube((0, 0, 0.84), (0, 0, 0.93), 0.05, MINT, verts=8, r2=0.03, glow=LAMP, m=m)
    for s in (-1, 1):
        k.bar((s * 0.17, 0, 2.70), (s * 0.17, 0.02, 2.98), 0.06, 0.13, STEEL, rm=METAL)
    k.tube((-0.25, 0.02, 2.92), (0.25, 0.02, 2.92), 0.055, ORANGE, verts=10)
    k.hose([(0.0, 0.10, 2.60), (0.0, 0.32, 2.78), (0.0, 0.16, 2.96)], 0.026, steps=4)
    return k, {}


def auto_extractor():
    k = Kit()
    # Tripod: braced legs on spiked pads.
    for i in range(3):
        a = math.radians(-30 + 120 * i)
        c, s = math.cos(a), math.sin(a)
        k.bar((c * 0.34, s * 0.34, 1.12), (c * 0.62, s * 0.62, 0.10), 0.11, 0.09, IVORY, bev=0.014)
        k.bar((c * 0.40, s * 0.40, 1.02), (c * 0.55, s * 0.55, 0.46), 0.125, 0.105, ORANGE, bev=0.012)
        k.tube((c * 0.62, s * 0.62, 0.0), (c * 0.62, s * 0.62, 0.07), 0.13, FRAME, verts=10, r2=0.09, rm=METAL)
        k.bolt(top(c * 0.62, s * 0.62, 0.07), 0.06, 0, 0.018)
        # Down-feed cylinder beside each leg.
        k.tube((c * 0.27, s * 0.27, 0.92), (c * 0.27, s * 0.27, 0.58), 0.038, STEEL, verts=8, rm=METAL)
        k.tube((c * 0.27, s * 0.27, 0.60), (c * 0.27, s * 0.27, 0.34), 0.020, ALLOY, verts=6, rm=BARE)
    k.ring((0, 0, 0.34), 0.31, 0.20, 0.05, FRAME, verts=16, rm=METAL)
    # Gearbox, service band, motor.
    k.lathe([(0.24, 0.84), (0.42, 0.88), (0.46, 0.92), (0.46, 0.98), (0.43, 0.99), (0.43, 1.18), (0.46, 1.19), (0.46, 1.25), (0.40, 1.30), (0.26, 1.33), (0.26, 1.37),
             (0.21, 1.38), (0.21, 1.58), (0.24, 1.59), (0.24, 1.63), (0.12, 1.66)], CRATE, verts=16,
            bands={0: (FRAME, METAL, 0.0), 1: (FRAME, METAL, 0.0), 2: (FRAME, METAL, 0.0), 3: (FRAME, METAL, 0.0), 5: (FRAME, METAL, 0.0),
                   6: (FRAME, METAL, 0.0), 7: (IVORY, PAINT, 0.0), 8: (IVORY, PAINT, 0.0), 9: (ORANGE, PAINT, 0.0), 10: (FRAME, METAL, 0.0),
                   11: (STEEL, METAL, 0.0), 12: (FRAME, METAL, 0.0), 13: (FRAME, METAL, 0.0), 14: (STEEL, METAL, 0.0), 90: (FRAME, METAL, 0.0)})
    for i in range(12):
        k.box((math.cos(math.tau * i / 12) * 0.215, math.sin(math.tau * i / 12) * 0.215, 1.48), (0.040, 0.016, 0.17), ALLOY, rm=METAL, rot=(0, 0, 30 * i))
    for i in range(8):
        k.bolt(face(22.5 + 45 * i, 0.46, 0.95), 0, 0, 0.018, 0.012)
    # Front control box with the ore readout; output chute with a tray on the right.
    f = face(0, 0.42, 1.08)
    k.box((0, 0, 0.05), (0.34, 0.26, 0.12), IVORY, bev=0.014, m=f)
    p = f @ Matrix.Translation((0, 0, 0.109))
    k.screen(p, -0.045, 0.01, 0.18, 0.14, "rows", AMBER, MINT)
    k.lamp_socket(p, 0.115, 0.05, 0.034)
    k.buttons(p, 0.115, -0.04, [ORANGE], s=0.036)
    c = face(90, 0.38, 0.98)
    k.box((0, 0, 0.08), (0.26, 0.22, 0.20), STEEL, bev=0.012, rm=METAL, m=c)
    k.bar((0.50, 0, 0.93), (0.70, 0, 0.70), 0.22, 0.10, STEEL, rm=METAL, bev=0.010)
    k.box((0.70, 0, 0.60), (0.24, 0.30, 0.16), FRAME, rm=METAL, bev=0.012)
    k.mark(top(0.70, 0, 0.680), 0, 0, 0.18, 0.24, VOID, out=0.002)
    for i, (dx, dy) in enumerate(((-0.04, -0.05), (0.03, 0.05), (0.0, 0.0))):
        k.box((0.70 + dx, dy, 0.69), (0.07, 0.06, 0.055), lerp3(COPPER, (0.4, 0.38, 0.4), 0.45), rot=(20 * i, 30, 40 * i), rm=MATTE)
    k.hose([(-0.40, 0.14, 1.10), (-0.52, 0.18, 1.30), (-0.34, 0.12, 1.50), (-0.20, 0.06, 1.50)], 0.026, steps=4)
    k.handle(top(0, 0, 1.655), 0, 0, 0.20, ORANGE, out=0.045)
    # Auger.
    d = Kit()
    d.tube((0, 0, -0.42), (0, 0, 0.36), 0.055, ALLOY, verts=8, rm=BARE)
    d.tube((0, 0, -0.52), (0, 0, -0.40), 0.008, ALLOY, verts=8, r2=0.10, rm=BARE)
    d.tube((0, 0, 0.26), (0, 0, 0.38), 0.13, FRAME, verts=10, rm=METAL)
    steps, turns = 40, 3.5
    bm = bmesh.new()
    prev = None
    for i in range(steps + 1):
        t = i / steps
        a = math.tau * turns * t
        z = -0.42 + 0.66 * t
        r = 0.10 + 0.085 * min(1.0, t * 3.0)
        c_, s_ = math.cos(a), math.sin(a)
        cur = [bm.verts.new(v) for v in ((c_ * 0.05, s_ * 0.05, z + 0.022), (c_ * r, s_ * r, z + 0.010), (c_ * r, s_ * r, z - 0.010),
                                         (c_ * 0.05, s_ * 0.05, z - 0.022))]
        if prev:
            for q in range(3):
                bm.faces.new((prev[q], prev[q + 1], cur[q + 1], cur[q]))
        prev = cur
    d.add(hs.obj_from_bm(bm, "flight"), lambda co, nn: ORANGE if abs(math.hypot(co.x, co.y)) > 0.09 and abs(nn.z) < 0.5 else STEEL, METAL)
    return k, {"Drill": (d, (0, 0, 0.52))}


KINDS = {
    "storage_crate": storage_crate, "fabricator": fabricator, "smelter": smelter, "field_cooker": field_cooker,
    "solar_panel": solar_panel, "battery": battery, "biomass_generator": biomass_generator, "power_pole": power_pole,
    "growbed_large": growbed_large, "hydro_bed": hydro_bed, "water_condenser": water_condenser,
    "filtered_collector": filtered_collector, "grow_light": grow_light, "oxygenator": oxygenator, "o2_tether": o2_tether,
    "beacon": beacon, "glow_lamp": glow_lamp, "signal_array": signal_array, "auto_extractor": auto_extractor,
}
BUILDING = ("beacon", "glow_lamp", "o2_tether")


def build(name, kinds):
    lib.reset()
    hs.setup_materials()
    k, moving = kinds[name]()
    objs = [k.finish("Model")]
    for part, (pk, pivot) in moving.items():
        for p in pk.parts:  # parts are modelled around their pivot
            p.data.transform(Matrix.Translation(Vector(pivot)))
        objs.append(pk.finish(part, ao_distance=0.12, pivot=pivot))
    return objs


def main(kinds=None, building=BUILDING):
    kinds = kinds or KINDS
    a = lib.args()
    only = [x for x in a.get("only", "").split(",") if x]
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models")
    for name in kinds:
        if only and name not in only:
            continue
        objs = build(name, kinds)
        print("MACHINE %s tris: %d %s" % (name, hs.tri_count(objs), {o.name: hs.tri_count([o]) for o in objs}))
        lib.export_glb(os.path.join(root, "building" if name in building else "power", name + ".glb"))


if __name__ == "__main__":
    main()
