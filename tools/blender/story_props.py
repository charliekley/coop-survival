"""Builds every story prop (ending sites, side-story trails, evidence at the landmarks) into one file:
assets/models/props/story_props.glb, one object per part.

Run headless (apt: blender python3-numpy):
    blender -b -P tools/blender/story_props.py -- --out assets/models/props

Same contract as the other hard-surface props (machine_kit.py, prop.gdshader). Modelled with the front at
Blender -Y (Godot +Z), origin on the ground. Three families: Tender work (black stone, worn bronze, a thin
teal seam), what the crew built from ship parts (ivory, orange, warm lamps) and things the first
passenger left (stacked stones tied with blue thread). StoryProps in game/story/ mirrors the solid sizes.
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import hardsurface as hs  # noqa: E402
import lib  # noqa: E402
from machine_kit import (ALLOY, AMBER, BARE, BONE, COPPER, FRAME, IVORY, MATTE, METAL, ORANGE, RUBBER, STEEL,  # noqa: E402
                         VOID, Kit, face, lerp3, top)

import bmesh  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

STONE = (0.25, 0.265, 0.31)
STONE_HI = (0.39, 0.41, 0.46)
BRONZE = (0.52, 0.42, 0.31)
BRONZE_HI = (0.69, 0.56, 0.41)
SEAM = (0.30, 0.86, 0.78)
SEAM_GLOW = 0.26
WARM = (1.0, 0.74, 0.42)
WARM_GLOW = 0.42
ROCK = (0.50, 0.475, 0.46)
ROCK_HI = (0.70, 0.66, 0.61)
SOIL = (0.35, 0.27, 0.21)
SOIL_HI = (0.54, 0.43, 0.33)
THREAD = (0.33, 0.49, 0.74)
CLOTH = (0.62, 0.36, 0.20)
STRAW = (0.70, 0.57, 0.37)
SHELL = (0.80, 0.86, 0.80)
FROST = (0.80, 0.88, 0.93)
OCHRE = (0.66, 0.33, 0.18)


def stone(co, n):
    return lerp3(STONE, STONE_HI, max(0.0, n.z) * 0.55 + max(0.0, noise.noise(co * 1.3)) * 0.5)


def rock_col(co, n):
    return lerp3(ROCK, ROCK_HI, max(0.0, n.z) * 0.6 + noise.noise(co * 2.1) * 0.4)


def soil_col(co, n):
    return lerp3(SOIL, SOIL_HI, max(0.0, min(1.0, co.z * 1.4)) * 0.7 + noise.noise(co * 3.0) * 0.35)


def rock(k, center, size, col=rock_col, seed=0, sub=2, rough=0.22, flat=0.0, rot=0.0):
    """A lumpy stone: a noisy icosphere squashed to `size` (radii). `flat` presses the top and bottom."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    off = Vector((seed * 3.17, seed * 1.31, seed * 7.7))
    for v in bm.verts:
        d = v.co.normalized()
        r = 1.0 + noise.noise(d * 1.4 + off) * rough * 1.6 + noise.noise(d * 3.7 + off) * rough * 0.6
        v.co = d * r
        if flat:
            v.co.z = max(-1.0 + flat, min(1.0 - flat, v.co.z)) / (1.0 - flat)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(rot, 3, "Z"))
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    return k.add(hs.obj_from_bm(bm, "rock"), col, MATTE)


def egg(k, center, r, col=SHELL, glow=0.0, lean=(0, 0)):
    k.lathe([(0.01, 0.0), (r * 0.62, r * 0.14), (r * 0.95, r * 0.62), (r * 0.86, r * 1.2), (r * 0.46, r * 1.72), (0.01, r * 1.92)], col, verts=9,
            rm=(0.35, 0.0), m=Matrix.Translation(Vector(center)) @ Matrix.Rotation(lean[0], 4, "X") @ Matrix.Rotation(lean[1], 4, "Y"), glow=glow,
            caps=False)


def flat_shape(k, pts, col, z=0.012, rm=MATTE):
    bm = bmesh.new()
    bm.faces.new([bm.verts.new((x, y, z)) for x, y in pts])
    obj = hs.obj_from_bm(bm, "flat")
    if obj.data.polygons[0].normal.z < 0:
        obj.data.flip_normals()
    k.add(obj, col, rm, grime=False)


def disc(k, x, y, z, r, col, glow=0.0, rm=(0.08, 0.0), n=20):
    """A still surface seen from above (water, stew)."""
    k.tube((x, y, z - 0.012), (x, y, z), r, col, verts=n, rm=rm, glow=glow)


def oval(cx, cy, rx, ry, n=8, rot=0.0):
    out = []
    for i in range(n):
        a = math.tau * i / n
        x, y = math.cos(a) * rx, math.sin(a) * ry
        out.append((cx + x * math.cos(rot) - y * math.sin(rot), cy + x * math.sin(rot) + y * math.cos(rot)))
    return out


# --- the lift ------------------------------------------------------------------------------------------

def slab():
    """The black landing stone the car stands on, shouldered up through the soil."""
    k = Kit()
    k.box((0, 0, 0.02), (5.4, 5.4, 0.56), stone, bev=0.10, rm=(0.62, 0.05))
    k.box((0, 0, 0.31), (3.9, 3.9, 0.06), STONE, bev=0.03, rm=METAL)
    t = top(0, 0, 0.302)
    for s in (-1, 1):
        k.mark(t, s * 2.22, 0, 0.035, 4.1, SEAM, glow=SEAM_GLOW)
        k.mark(t, 0, s * 2.22, 4.1, 0.035, SEAM, glow=SEAM_GLOW)
        for q in (-1, 1):  # rail heads the car rides on
            k.box((s * 1.72, q * 2.32, 0.33), (0.16, 0.62, 0.08), BRONZE, bev=0.02, rm=METAL)
    rnd = random.Random(3)
    for i in range(22):  # broken ground
        a = math.tau * i / 22 + rnd.uniform(-0.1, 0.1)
        r = rnd.uniform(2.85, 3.35) / max(abs(math.cos(a)), abs(math.sin(a)), 0.78)
        s = rnd.uniform(0.14, 0.32)
        rock(k, (math.cos(a) * r, math.sin(a) * r, s * 0.1), (s * 1.3, s, s * 0.7), soil_col, seed=i, sub=1, rot=a)
    return k


def car():
    """The lift car: Tender bronze and stone, built for someone a head taller. Open at the front."""
    k = Kit()
    w, h, z0 = 3.3, 3.15, 0.34
    k.box((0, 0, z0 + 0.07), (w, w, 0.14), BRONZE, bev=0.03, rm=METAL)
    k.panels(top(0, 0, z0 + 0.14), w - 0.3, w - 0.3, 4, 4, [STEEL, FRAME], t=0.012, gap=0.03)
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (w / 2 - 0.13), sy * (w / 2 - 0.13)
            k.box((x, y, z0 + h / 2), (0.22, 0.22, h), stone, bev=0.045, rm=(0.55, 0.1))
            k.box((x, y, z0 + 0.95), (0.27, 0.27, 0.10), BRONZE_HI, bev=0.02, rm=METAL)
            k.box((x, y, z0 + h - 0.2), (0.30, 0.30, 0.22), BRONZE, bev=0.03, rm=METAL)
    for yaw in (90, 180, 270):  # three closed sides: a solid dado, a rail and open bars above
        f = face(yaw, w / 2 - 0.13, z0)
        k.plate(f, 0, 0.62, w - 0.46, 0.98, 0.07, BRONZE, bev=0.02, rm=METAL)
        k.panels(f @ Matrix.Translation((0, 0.62, 0.07)), w - 0.66, 0.78, 3, 1, BRONZE_HI, t=0.02, gap=0.05)
        inner = face(yaw + 180, -(w / 2 - 0.13) + 0.002, z0)
        k.plate(inner, 0, 0.62, w - 0.46, 0.98, 0.03, lerp3(BRONZE, FRAME, 0.4), rm=METAL)
        for i in range(7):
            u = -(w / 2 - 0.42) + i * (w - 0.84) / 6
            k.box((u, 1.98, 0.0), (0.045, 1.72, 0.045), BRONZE, rm=METAL, m=f)
        k.box((0, 1.16, 0.02), (w - 0.42, 0.09, 0.11), BRONZE_HI, bev=0.02, rm=METAL, m=f)
        k.box((0, 1.75, 0.0), (w - 0.42, 0.06, 0.07), BRONZE, rm=METAL, m=f)
    # Roof: a stepped cap with the pulley yoke.
    k.box((0, 0, z0 + h + 0.06), (w + 0.16, w + 0.16, 0.16), stone, bev=0.05, rm=(0.55, 0.08))
    k.box((0, 0, z0 + h + 0.24), (w - 0.6, w - 0.6, 0.22), stone, bev=0.06, rm=(0.55, 0.08), taper=(0.82, 0.82))
    for s in (-1, 1):
        k.box((s * 0.34, 0, z0 + h + 0.62), (0.12, 0.5, 0.62), BRONZE, bev=0.03, rm=METAL)
    k.tube((-0.26, 0, z0 + h + 0.74), (0.26, 0, z0 + h + 0.74), 0.36, BRONZE_HI, verts=16, rm=METAL)
    k.tube((-0.42, 0, z0 + h + 0.74), (0.42, 0, z0 + h + 0.74), 0.09, ALLOY, verts=8, rm=BARE)
    for yaw in (0, 90, 180, 270):
        k.mark(face(yaw, w / 2 + 0.08, z0 + h + 0.06), 0, 0, w - 0.4, 0.028, SEAM, glow=SEAM_GLOW)
    # Lamp the crew hung inside.
    k.tube((0, 0, z0 + h - 0.02), (0, 0, z0 + h - 0.42), 0.012, RUBBER, verts=5)
    k.lathe([(0.03, z0 + h - 0.42), (0.13, z0 + h - 0.52), (0.13, z0 + h - 0.60)], IVORY, verts=10, caps=False)
    k.lathe([(0.01, z0 + h - 0.66), (0.075, z0 + h - 0.62), (0.075, z0 + h - 0.54)], WARM, verts=8, glow=WARM_GLOW, caps=False)
    # Hand plate at the back wall: six long fingers.
    f = face(0, -(w / 2 - 0.17), z0 + 1.48)
    k.plate(f, 0, 0, 0.62, 0.62, 0.04, stone, bev=0.02)
    k.plate(f, 0, -0.10, 0.17, 0.18, 0.046, BRONZE_HI)
    for i in range(6):
        a = math.radians(-50 + i * 20)
        k.plate(f, math.sin(a) * 0.19, -0.06 + math.cos(a) * 0.19, 0.030, 0.20, 0.046, SEAM if i < 5 else BRONZE_HI, roll=-math.degrees(a),
                glow=SEAM_GLOW * 0.8 if i < 5 else 0.0)
    return k


def lever():
    """Brake lever, pivot at the origin."""
    k = Kit()
    k.box((0, 0, 0.5), (0.05, 0.035, 1.0), BRONZE_HI, bev=0.01, rm=METAL)
    k.box((0, 0, 1.02), (0.30, 0.055, 0.055), STONE_HI, bev=0.015)
    k.tube((0, -0.05, 0), (0, 0.05, 0), 0.10, BRONZE, verts=10, rm=METAL)
    return k


def spanner():
    """The good spanner, wedged where the brake shoe should close."""
    k = Kit()
    k.box((0, 0, 0), (0.44, 0.055, 0.024), ALLOY, bev=0.008, rm=BARE)
    for s in (-1, 1):
        k.box((s * 0.24, 0.035, 0), (0.10, 0.045, 0.03), ALLOY, bev=0.006, rm=BARE, rot=(0, 0, s * 25))
        k.box((s * 0.24, -0.035, 0), (0.10, 0.045, 0.03), ALLOY, bev=0.006, rm=BARE, rot=(0, 0, -s * 25))
    k.box((0.02, 0, 0), (0.16, 0.062, 0.031), ORANGE, bev=0.008)
    return k


def shutter():
    """Closes the car's open side: slats with lamplight between them, patched with ship panels."""
    k = Kit()
    f = face(0, 1.55, 0.48)
    for i in range(11):
        k.box((0, 0.12 + i * 0.252, 0.02), (2.62, 0.185, 0.045), (ALLOY, STEEL, lerp3(STEEL, BONE, 0.35))[(i * 7) % 3], bev=0.008, rm=METAL, rot=(-11, 0, 0), m=f)
    k.mark(f, 0, 1.45, 2.56, 2.72, lerp3(VOID, WARM, 0.8), glow=0.44, out=-0.022)
    k.plate(f, -0.62, 0.92, 0.94, 0.72, 0.075, IVORY, bev=0.02)
    k.bolts(f @ Matrix.Translation((-0.62, 0.92, 0.075)), 0.94, 0.72)
    k.plate(f, 0.72, 1.98, 0.74, 0.46, 0.07, BONE, bev=0.02)
    k.plate(f, 0.55, 1.02, 0.26, 0.26, 0.085, STONE_HI, bev=0.03)   # where knuckles have polished it
    k.tube((0.55, 1.02, 0.08), (0.55, 1.02, 0.105), 0.075, BRONZE_HI, verts=12, rm=BARE, m=f)
    return k


def bench():
    """The crew's workbench: a hull panel across two crates, an intake bin left, a finished bin right."""
    k = Kit()
    for s in (-1, 1):
        k.box((s * 0.78, 0, 0.36), (0.62, 0.66, 0.70), BONE, bev=0.03)
        k.panels(face(0, 0.33, 0.36, at=(s * 0.78, 0)), 0.56, 0.62, 1, 2, IVORY, t=0.018)
        k.latch(face(0, 0.35, 0.40, at=(s * 0.78, 0)), 0, 0, s=0.9)
    k.box((0, 0, 0.75), (2.36, 0.86, 0.075), IVORY, bev=0.02)
    for s in (-1, 1):
        x = s * 0.82
        for sx in (-1, 1):
            k.box((x + sx * 0.28, 0, 0.87), (0.03, 0.62, 0.17), FRAME, rm=METAL)
            k.box((x, sx * 0.30, 0.87), (0.56, 0.03, 0.17), FRAME, rm=METAL)
        k.mark(top(x, 0, 0.79), 0, 0, 0.54, 0.56, VOID)
        k.plate(face(0, 0.315, 0.87, at=(x, 0)), 0, 0, 0.22, 0.05, 0.012, ORANGE if s < 0 else STEEL)
    # Hand rollers and a vice in the middle.
    for z, c in ((0.90, STEEL), (1.03, ALLOY)):
        k.tube((-0.26, 0.05, z), (0.26, 0.05, z), 0.062, c, verts=12, rm=BARE)
    for s in (-1, 1):
        k.box((s * 0.29, 0.05, 0.94), (0.05, 0.18, 0.34), FRAME, bev=0.012, rm=METAL)
    k.tube((0.31, 0.05, 1.03), (0.40, 0.05, 1.03), 0.02, ALLOY, verts=6, rm=METAL)
    k.box((0.40, 0.05, 1.12), (0.025, 0.035, 0.20), ALLOY, rm=METAL)
    k.tube((0.40, 0.05, 1.21), (0.50, 0.05, 1.21), 0.02, ORANGE, verts=6)
    k.box((-0.1, -0.30, 0.83), (0.18, 0.12, 0.09), FRAME, bev=0.015, rm=METAL)
    k.tube((-0.1, -0.44, 0.84), (-0.1, -0.34, 0.84), 0.016, ALLOY, verts=6, rm=BARE)
    k.box((0.22, -0.30, 0.80), (0.30, 0.035, 0.02), ALLOY, rot=(0, 0, 18), rm=BARE)
    return k


def larder():
    """Two shelves for the crew's meals, under a scrap awning."""
    k = Kit()
    for s in (-1, 1):
        k.box((s * 0.66, 0.16, 0.72), (0.06, 0.06, 1.44), ALLOY, rm=METAL)
        k.box((s * 0.66, -0.16, 0.62), (0.06, 0.06, 1.24), ALLOY, rm=METAL)
    for z in (0.52, 0.96):
        k.box((0, 0, z), (1.42, 0.46, 0.045), IVORY, bev=0.012)
        k.box((0, -0.235, z + 0.02), (1.42, 0.02, 0.075), ORANGE if z > 0.7 else BONE)
    k.box((0, -0.03, 1.40), (1.62, 0.66, 0.03), CLOTH, rot=(16, 0, 0), rm=MATTE)
    k.box((0, 0, 0.16), (1.20, 0.38, 0.28), BONE, bev=0.03)
    return k


def bowl():
    k = Kit()
    k.lathe([(0.05, 0.0), (0.095, 0.035), (0.115, 0.085), (0.105, 0.085)], IVORY, verts=12, caps=False)
    disc(k, 0, 0, 0.076, 0.103, (0.78, 0.50, 0.26), rm=MATTE, n=12)
    k.tube((0.05, 0.02, 0.08), (0.13, 0.05, 0.16), 0.008, ALLOY, verts=4, rm=BARE)
    return k


def tray():
    """An egg tray on a tripod, lined with an orange jacket, a warm lamp bent over it."""
    k = Kit()
    for i in range(3):
        a = math.tau * i / 3 + 0.5
        k.bar((math.cos(a) * 0.12, math.sin(a) * 0.12, 0.62), (math.cos(a) * 0.40, math.sin(a) * 0.40, 0.0), 0.035, 0.035, ALLOY, rm=METAL)
    k.box((0, 0, 0.64), (0.96, 0.62, 0.05), IVORY, bev=0.015)
    for s in (-1, 1):
        k.box((s * 0.47, 0, 0.72), (0.03, 0.62, 0.13), BONE, bev=0.01)
        k.box((0, s * 0.30, 0.72), (0.96, 0.03, 0.13), BONE, bev=0.01)
    rock(k, (0, 0, 0.70), (0.44, 0.27, 0.065), lambda c, n: lerp3(CLOTH, ORANGE, 0.25 + noise.noise(c * 9) * 0.5), seed=5, sub=2, rough=0.3)
    for s in (-1, 1):  # sleeves folded over the edge
        k.box((s * 0.25, -0.33, 0.70), (0.13, 0.05, 0.22), lerp3(CLOTH, ORANGE, 0.3), bev=0.02, rm=MATTE)
        k.box((s * 0.25, -0.335, 0.60), (0.135, 0.052, 0.03), IVORY)
    k.sweep([(0.40, 0.28, 0.66), (0.44, 0.34, 1.05), (0.28, 0.20, 1.34), (0.08, 0.04, 1.30)], 0.014, FRAME, rm=METAL)
    k.lathe([(0.03, 1.30), (0.12, 1.22), (0.13, 1.18)], IVORY, verts=10, at=(0.06, 0.03), caps=False)
    k.lathe([(0.01, 1.17), (0.09, 1.19)], WARM, verts=8, at=(0.06, 0.03), glow=WARM_GLOW, caps=False)
    k.lathe([(0.045, 0.02), (0.05, 0.16), (0.02, 0.21)], (0.45, 0.66, 0.72), verts=8, m=Matrix.Translation((0.40, 0.20, 0.665)))
    return k


EGGS = ((-0.26, 0.05), (-0.09, 0.10), (0.09, 0.06), (0.26, 0.09), (-0.18, -0.10), (0.01, -0.09), (0.20, -0.09))


def eggs():
    k = Kit()
    for i, (x, y) in enumerate(EGGS):
        egg(k, (x, y, 0.735), 0.066, SHELL, glow=0.10, lean=(0.2 * math.sin(i * 2), 0.25 * math.cos(i * 3)))
    return k


def shells():
    """The same clutch after hatching: open cups."""
    k = Kit()
    for i, (x, y) in enumerate(EGGS):
        m = Matrix.Translation((x, y, 0.735)) @ Matrix.Rotation(0.5 * math.sin(i * 2.3), 4, "X") @ Matrix.Rotation(0.6 * math.cos(i * 1.7), 4, "Y")
        k.lathe([(0.01, 0.0), (0.042, 0.01), (0.064, 0.045), (0.058, 0.078), (0.05, 0.05), (0.01, 0.012)], SHELL, verts=8, m=m, caps=False)
    return k


def mast():
    """A tall lamp made from an antenna: seen from a long way off."""
    k = Kit()
    k.lathe([(0.26, 0.0), (0.22, 0.10), (0.08, 0.16)], FRAME, verts=10, rm=METAL)
    k.tube((0, 0, 0.1), (0, 0, 6.2), 0.055, ALLOY, verts=8, r2=0.032, rm=METAL)
    for z in (1.5, 3.2, 4.9):
        k.lathe([(0.075, z), (0.075, z + 0.09)], ORANGE, verts=8, caps=True)
    for i in range(3):
        a = math.tau * i / 3
        k.tube((0, 0, 4.9), (math.cos(a) * 1.9, math.sin(a) * 1.9, 0.02), 0.008, RUBBER, verts=4)
    k.box((0, 0, 6.22), (0.34, 0.34, 0.05), IVORY, bev=0.015)
    k.lathe([(0.10, 6.25), (0.13, 6.32), (0.13, 6.50), (0.08, 6.58)], WARM, verts=10, glow=0.75)
    k.box((0, 0, 6.61), (0.30, 0.30, 0.04), IVORY, bev=0.012)
    return k


def tally():
    """A hull panel with twenty-two strokes scored in it, one set of fives at a time."""
    k = Kit()
    for s in (-1, 1):
        k.box((s * 0.52, 0.05, 0.62), (0.05, 0.05, 1.24), ALLOY, rm=METAL)
    k.box((0, 0, 0.94), (1.30, 0.05, 0.66), IVORY, bev=0.015, rot=(-6, 0, 0))
    f = face(0, 0.028, 0.94, tilt=6)
    n = 0
    for row in range(2):
        for grp in range(3):
            for i in range(5):
                if n >= 22:
                    break
                u, v = -0.42 + grp * 0.40, 0.14 - row * 0.28
                if i < 4:
                    k.mark(f, u - 0.10 + i * 0.055, v, 0.020, 0.17, VOID, roll=(-4, 3, -2, 5)[i])
                else:
                    k.mark(f, u - 0.018, v, 0.018, 0.27, VOID, roll=62, out=0.003)
                n += 1
    return k


def boots():
    """Twenty-two pairs of boots, lined up by someone who counts."""
    k = Kit()
    rnd = random.Random(8)
    for i in range(22):
        x, y = (i % 11 - 5) * 0.27, (i // 11) * 0.42
        c = lerp3((0.30, 0.31, 0.33), BONE, rnd.random() * 0.55)
        for s in (-1, 1):
            r = rnd.uniform(-7, 7)
            m = Matrix.Translation((x + s * 0.055, y, 0)) @ Matrix.Rotation(math.radians(r), 4, "Z")
            k.box((0, -0.03, 0.045), (0.088, 0.25, 0.09), c, m=m, taper=(0.86, 0.9), open_back=True)
            k.box((0, 0.045, 0.17), (0.084, 0.105, 0.20), c, m=m, taper=(1.05, 1.1), open_back=True)
            k.box((0, 0.04, 0.262), (0.092, 0.118, 0.024), ORANGE if i % 3 == 0 else FRAME, m=m, open_back=True)
    return k


# --- the overflow pipe ---------------------------------------------------------------------------------

def pipe():
    """The nursery's overflow: a bronze throat out of the ground, bent over a stone basin."""
    k = Kit()
    k.sweep([(0, 1.35, -0.6), (0, 1.35, 0.9), (0, 1.12, 1.92), (0, 0.42, 2.26), (0, -0.12, 1.86), (0, -0.2, 1.50)], 0.40, lambda c, n: lerp3(
        BRONZE, BRONZE_HI, max(0.0, noise.noise(c * 2.2)) + max(0.0, n.z) * 0.3), verts=16, steps=4, rm=METAL)
    for z in (0.12, 0.72):
        k.ring((0, 1.35, z), 0.50, 0.38, 0.12, stone, verts=16)
    k.ring((0, -0.2, 1.50), 0.50, 0.33, 0.14, stone, verts=16)
    k.lathe([(0.34, 1.50), (0.01, 1.62)], VOID, verts=14, at=(0, -0.2), caps=False)
    k.lathe([(1.42, -0.2), (1.38, 0.34), (1.24, 0.46), (1.08, 0.44), (1.02, 0.14), (0.01, 0.10)], stone, verts=22, at=(0, -0.2), caps=False)
    disc(k, 0, -0.2, 0.345, 1.075, (0.24, 0.50, 0.52), glow=0.10, n=22)
    for i in range(6):
        a = math.tau * i / 6 + 0.26
        k.plate(face(math.degrees(a), 1.40, 0.16, at=(0, -0.2)), 0, 0, 0.06, 0.30, 0.02, SEAM, glow=SEAM_GLOW)
    rnd = random.Random(11)
    for i in range(16):
        a = math.tau * i / 16 + rnd.uniform(-0.15, 0.15)
        s = rnd.uniform(0.16, 0.34)
        rock(k, (math.cos(a) * 1.75, 0.35 + math.sin(a) * 2.05, 0.0), (s * 1.2, s, s * 0.7), seed=i + 40, sub=1, rot=a)
    # The return hatch, right of the basin: a drawer in a black pillar with a hook above it.
    k.box((1.95, -0.25, 0.62), (0.62, 0.52, 1.24), stone, bev=0.06, rm=(0.6, 0.05), taper=(0.86, 0.86))
    f = face(0, 0.505, 0.86, at=(1.95, 0.0))
    k.plate(f, 0, -0.06, 0.42, 0.30, 0.035, BRONZE, bev=0.015, rm=METAL)
    k.mark(f, 0, -0.06, 0.32, 0.20, VOID, out=0.037)
    k.handle(f, 0, -0.17, 0.22, BRONZE_HI)
    k.mark(f, 0, 0.20, 0.34, 0.022, SEAM, glow=SEAM_GLOW, out=0.004)
    k.sweep([(1.95, -0.10, 1.20), (1.95, -0.10, 1.78), (1.95, -0.34, 1.98), (1.95, -0.60, 1.86)], 0.026, BRONZE_HI, rm=METAL)
    k.tube((1.95, -0.60, 1.86), (1.95, -0.60, 1.68), 0.006, THREAD, verts=4)
    return k


def basket():
    """What comes up the pipe: a woven tray of jars and seedlings, on the basin's lip."""
    k = Kit()
    k.lathe([(0.30, 0.0), (0.38, 0.14), (0.35, 0.14), (0.28, 0.03), (0.01, 0.03)], lambda c, n: lerp3(STRAW, (0.4, 0.28, 0.16), 0.5 + 0.5 * math.sin(math.atan2(c.y, c.x) * 22)),
            verts=18, rm=MATTE, caps=False)
    for i, c in enumerate(((0.62, 0.80, 0.62), (0.86, 0.60, 0.38), (0.55, 0.74, 0.80))):
        a = i * 2.1 + 0.4
        x, y = math.cos(a) * 0.17, math.sin(a) * 0.17
        k.lathe([(0.075, 0.03), (0.08, 0.06), (0.08, 0.17), (0.06, 0.20)], c, verts=10, at=(x, y), rm=(0.18, 0.0))
        k.lathe([(0.064, 0.20), (0.064, 0.235)], ORANGE if i == 1 else IVORY, verts=10, at=(x, y))
    for i in range(4):
        a = i * 1.57
        k.box((math.cos(a) * 0.035, math.sin(a) * 0.035, 0.20), (0.075, 0.03, 0.006), (0.36, 0.62, 0.30), rot=(0, -25, math.degrees(a)), rm=MATTE)
    k.tube((0, 0, 0.03), (0, 0, 0.21), 0.007, (0.40, 0.58, 0.28), verts=5)
    return k


# --- the second car's stations ---------------------------------------------------------------------------

def tank():
    """Counterweight column: a stone standpipe with a slot; the float (part `Float`) shows the water."""
    k = Kit()
    k.lathe([(0.46, 0.0), (0.44, 0.16), (0.34, 0.22), (0.34, 2.42), (0.42, 2.50), (0.42, 2.66), (0.20, 2.74)], stone, verts=16)
    for s in (-1, 1):
        k.box((s * 0.115, -0.335, 1.32), (0.05, 0.06, 1.96), BRONZE_HI, bev=0.012, rm=METAL)
    k.box((0, -0.325, 1.32), (0.19, 0.02, 1.94), VOID, rm=(0.2, 0.0))
    for i in range(7):
        k.box((0.165, -0.33, 0.46 + i * 0.285), (0.07 if i % 3 else 0.12, 0.03, 0.018), IVORY)
    k.sweep([(0, 0.30, 2.2), (0, 0.72, 1.9), (0, 0.78, 0.4), (0, 0.78, -0.4)], 0.10, BRONZE, verts=10, rm=METAL)
    k.ring((0, 0, 1.0), 0.375, 0.33, 0.07, BRONZE, verts=16, rm=METAL)
    k.ring((0, 0, 1.75), 0.375, 0.33, 0.07, BRONZE, verts=16, rm=METAL)
    return k


def float_():
    k = Kit()
    k.box((0, 0, 0), (0.165, 0.05, 0.10), SEAM, bev=0.015, glow=0.30)
    k.box((0, -0.01, -0.0), (0.21, 0.04, 0.03), BRONZE_HI, rm=METAL)
    return k


# --- the first passenger -----------------------------------------------------------------------------

def pod_door():
    """The lost pod's hatch, flat on the ground: a dent hammered out from inside, one hammered in beside it."""
    k = Kit()
    bm = bmesh.new()
    nx, ny = 14, 20
    w, h = 1.16, 1.92

    def dent(x, y):
        return 0.10 * math.exp(-((x - 0.16) ** 2 + (y - 0.10) ** 2) / 0.018) - 0.10 * math.exp(-((x + 0.18) ** 2 + (y - 0.10) ** 2) / 0.018)
    for sgn in (1, -1):
        g = [[bm.verts.new((x, y, 0.13 * sgn * 0.5 + 0.10 * (1 - (2 * x / w) ** 2) + dent(x, y)))
              for x in [w * (i / nx - 0.5) for i in range(nx + 1)]] for y in [h * (j / ny - 0.5) for j in range(ny + 1)]]
        for j in range(ny):
            for i in range(nx):
                q = (g[j][i], g[j][i + 1], g[j + 1][i + 1], g[j + 1][i])
                bm.faces.new(q if sgn > 0 else tuple(reversed(q)))
        if sgn > 0:
            up = g
    for j in range(ny):
        for i, rev in ((0, False), (nx, True)):
            a, b, c, d = up[j][i], up[j + 1][i], g[j + 1][i], g[j][i]
            bm.faces.new((a, b, c, d) if not rev else (d, c, b, a))
    for i in range(nx):
        for j, rev in ((0, True), (ny, False)):
            a, b, c, d = up[j][i], up[j][i + 1], g[j][i + 1], g[j][i]
            bm.faces.new((a, b, c, d) if not rev else (d, c, b, a))

    def paint(co, n):
        ring = min(abs(math.hypot(co.x - 0.16, co.y - 0.10) - 0.13), abs(math.hypot(co.x + 0.18, co.y - 0.10) - 0.13))
        c = lerp3((0.66, 0.68, 0.62), (0.40, 0.44, 0.36), 0.5 + noise.noise(co * 2.4))
        return lerp3(c, (0.30, 0.31, 0.32), 0.75 if ring < 0.035 else 0.0)
    k.add(hs.obj_from_bm(bm, "door"), paint, (0.62, 0.06))
    t = top(0, 0, 0.17)
    k.box((0, 0.80, 0.16), (0.52, 0.05, 0.05), ORANGE, bev=0.012)
    for s in (-1, 1):
        k.box((s * 0.57, -0.55, 0.06), (0.10, 0.20, 0.10), FRAME, bev=0.015, rm=METAL)
    k.hazard(t, 0, -0.80, 0.70, 0.06)
    return k


def tail_seat():
    """A pod seat cut for a tail, the strap buckle sideways. Low, wide, worn."""
    k = Kit()
    pad = (0.30, 0.34, 0.33)
    for s in (-1, 1):
        k.box((s * 0.19, 0, 0.34), (0.26, 0.52, 0.11), pad, bev=0.035, rm=MATTE)
        k.box((s * 0.21, 0.27, 0.66), (0.22, 0.11, 0.56), pad, bev=0.035, rm=MATTE, rot=(-10, 0, 0))
        k.box((s * 0.30, 0.02, 0.15), (0.06, 0.50, 0.28), ALLOY, bev=0.012, rm=METAL)
    k.box((0, -0.18, 0.30), (0.56, 0.08, 0.05), ALLOY, bev=0.01, rm=METAL)
    k.box((0, 0.36, 0.86), (0.60, 0.05, 0.08), ALLOY, bev=0.012, rm=METAL)
    k.box((-0.10, -0.03, 0.41), (0.36, 0.06, 0.015), CLOTH, rot=(0, 0, 14), rm=MATTE)
    k.box((0.10, 0.02, 0.418), (0.09, 0.10, 0.03), ORANGE, bev=0.01, rot=(0, 0, 14))
    return k


def cairn():
    """Two stones stood on a third and tied with a turn of blue thread: knock, knock."""
    k = Kit()
    rock(k, (0, 0, 0.10), (0.36, 0.31, 0.16), seed=1, flat=0.12)
    rock(k, (0.03, 0.01, 0.36), (0.215, 0.20, 0.15), seed=2, flat=0.15)
    rock(k, (-0.01, -0.01, 0.60), (0.155, 0.145, 0.125), seed=3, flat=0.12)
    for z, r, t in ((0.49, 0.185, 10), (0.475, 0.19, -7), (0.505, 0.178, 3)):
        m = Matrix.Translation((0.01, 0, z)) @ Matrix.Rotation(math.radians(t), 4, "X")
        k.lathe([(r, -0.011), (r + 0.012, 0.0), (r, 0.011)], THREAD, verts=14, m=m, rm=MATTE, caps=False)
    k.box((0.10, -0.17, 0.42), (0.012, 0.012, 0.17), THREAD, rot=(18, 10, 0), rm=MATTE)
    return k


def hide_shell():
    """A dry-stone room for two, 3.4 x 2.8 inside, open to a slab door in front. Low walls, one tall corner."""
    k = Kit()
    rnd = random.Random(21)
    n = 0
    runs = [((-2.0, 1.65), (2.0, 1.65), 7), ((-2.0, 1.65), (-2.0, -1.45), 6), ((2.0, 1.65), (2.0, -1.45), 6),
            ((-2.0, -1.55), (-0.95, -1.55), 3), ((2.0, -1.55), (0.95, -1.55), 3)]
    for a, b, cnt in runs:
        a, b = Vector(a), Vector(b)
        yaw = math.atan2(b.y - a.y, b.x - a.x)
        for row in range(4):
            for i in range(cnt):
                t = (i + (0.5 if row % 2 else 0.25)) / cnt
                p = a.lerp(b, min(1.0, t))
                ln = (b - a).length / cnt * rnd.uniform(0.54, 0.66)
                rock(k, (p.x + rnd.uniform(-0.05, 0.05), p.y + rnd.uniform(-0.05, 0.05), 0.24 + row * 0.53), (ln, 0.34, 0.325), seed=n, sub=1, rough=0.16,
                     flat=0.2, rot=yaw + rnd.uniform(-0.1, 0.1))
                n += 1
    # Packed earth behind the stones, up to the roof: no daylight between them.
    for x, y, sx, sy in ((0, 1.65, 4.1, 0.2), (-2.0, 0.05, 0.2, 3.3), (2.0, 0.05, 0.2, 3.3), (-1.5, -1.55, 1.1, 0.2), (1.5, -1.55, 1.1, 0.2)):
        k.box((x, y, 1.19), (sx, sy, 2.40), SOIL_HI, rm=MATTE)
    # Lintel and three roof slabs, turfed over.
    k.box((0, -1.55, 2.22), (2.5, 0.62, 0.26), rock_col, bev=0.07, rm=MATTE, rot=(0, 1.5, 0))
    for i, (x, r) in enumerate(((-1.42, 3), (0.02, -2), (1.46, 4))):
        k.box((x, 0.06, 2.44 + (i % 2) * 0.07), (1.56, 4.0, 0.22), rock_col, bev=0.07, rm=MATTE, rot=(2.5, r, r * 0.6))
    for i in range(9):
        rock(k, (rnd.uniform(-1.9, 1.9), rnd.uniform(-1.4, 1.8), 2.56), (rnd.uniform(0.4, 0.8), rnd.uniform(0.35, 0.7), 0.13),
             lambda c, nn: lerp3((0.20, 0.33, 0.27), (0.34, 0.47, 0.34), 0.5 + noise.noise(c * 3)), seed=i + 90, sub=1)
    k.box((0, 0.05, 0.02), (4.0, 3.1, 0.08), SOIL_HI, rm=MATTE)
    return k


def hide_door():
    """The door slab, pivot at its foot. Two dents at the same height, one from each side."""
    k = Kit()

    def col(co, n):
        c = rock_col(co, n)
        d = min(math.hypot(co.x - 0.22, co.z - 1.12), math.hypot(co.x + 0.22, co.z - 1.12))
        return lerp3((0.80, 0.76, 0.70), c, min(1.0, max(0.0, (d - 0.07) / 0.09)))
    k.box((0, 0, 1.02), (1.72, 0.20, 2.06), col, bev=0.07, rm=MATTE)
    f = face(0, 0.10, 1.12)
    for s in (-1, 1):
        k.tube((s * 0.22, 0, 0.001), (s * 0.22, 0, 0.012), 0.10, (0.84, 0.80, 0.74), verts=12, r2=0.085, m=f, rm=MATTE)
        k.tube((s * 0.22, 0, 0.010), (s * 0.22, 0, 0.014), 0.060, (0.36, 0.33, 0.32), verts=10, r2=0.05, m=f, rm=MATTE)
    k.sweep([(-0.8, -0.11, 1.60), (-0.3, -0.125, 1.56), (0.3, -0.125, 1.57), (0.8, -0.11, 1.62)], 0.012, THREAD, verts=4)
    return k


def hide_inside():
    """Two seats, two bowls, two sizes of blanket, hands on the wall."""
    k = Kit()
    # Low seat with a notch for a tail, beside one far too tall.
    for x, h, w in ((-0.95, 0.36, 0.62), (0.75, 0.86, 0.70)):
        k.box((x, 0.85, h - 0.06), (w, 0.58, 0.12), (0.46, 0.36, 0.27), bev=0.03, rm=MATTE)
        for sx in (-1, 1):
            for sy in (-1, 1):
                k.box((x + sx * (w / 2 - 0.07), 0.85 + sy * 0.21, (h - 0.12) / 2 + 0.04), (0.075, 0.075, h - 0.10), (0.36, 0.28, 0.21), rm=MATTE)
        for s in (-1, 1):
            k.box((x + s * (w / 2 - 0.12), 1.14, h + 0.28), (0.15 if x < 0 else 0.20, 0.06, 0.62 if x > 0 else 0.44), (0.46, 0.36, 0.27), bev=0.02, rm=MATTE)
    k.box((-0.1, 0.75, 0.30), (0.62, 0.50, 0.07), (0.50, 0.40, 0.30), bev=0.03, rm=MATTE)
    k.box((-0.1, 0.75, 0.15), (0.20, 0.20, 0.26), rock_col, bev=0.03, rm=MATTE)
    for x, r in ((-0.26, 0.085), (0.06, 0.13)):
        k.lathe([(r * 0.4, 0.335), (r * 0.9, 0.37), (r, 0.42), (r * 0.9, 0.42), (r * 0.5, 0.36), (0.01, 0.35)], BRONZE_HI, verts=12, at=(x, 0.72), caps=False,
                rm=METAL)
    # Bedding: a small nest against a long one.
    rock(k, (-1.15, -0.35, 0.10), (0.46, 0.40, 0.10), lambda c, n: lerp3(STRAW, THREAD, 0.5 + noise.noise(c * 6)), seed=71, rough=0.3)
    rock(k, (1.05, -0.35, 0.12), (0.52, 0.98, 0.12), lambda c, n: lerp3(STRAW, (0.36, 0.27, 0.22), 0.5 + noise.noise(c * 5)), seed=72, rough=0.25)
    # Wall paint: six long fingers next to three short toes, twice, higher each time.
    wall = face(0, -1.30, 0.0)
    for j, (u, v) in enumerate(((-0.55, 1.05), (0.10, 1.32))):
        k.mark(wall, u, v, 0.15, 0.15, OCHRE)
        for i in range(6):
            a = math.radians(-46 + i * 18.4)
            k.mark(wall, u + math.sin(a) * 0.185, v + 0.03 + math.cos(a) * 0.185, 0.028, 0.19, OCHRE, roll=-math.degrees(a))
        k.mark(wall, u + 0.36, v - 0.22 + 0.10 * j, 0.10, 0.09, THREAD)
        for i in range(3):
            a = math.radians(-36 + i * 36)
            k.mark(wall, u + 0.36 + math.sin(a) * 0.10, v - 0.18 + 0.10 * j + math.cos(a) * 0.10, 0.036, 0.09, THREAD, roll=-math.degrees(a))
    k.plate(wall, 0, 0.95, 2.6, 1.15, 0.02, (0.52, 0.47, 0.42), rm=MATTE, lift=-0.03)
    # A lamp of glass and spores still faintly alive.
    k.lathe([(0.07, 0.34), (0.09, 0.38), (0.09, 0.50), (0.05, 0.54)], (0.95, 0.80, 0.50), verts=10, at=(-0.10, 0.93), glow=0.38)
    return k


def keepsake():
    """A lidded stone box by the door, a turn of blue thread round it."""
    k = Kit()
    k.box((0, 0, 0.13), (0.52, 0.36, 0.26), stone, bev=0.03, rm=(0.6, 0.05))
    k.box((0, 0, 0.29), (0.56, 0.40, 0.07), BRONZE, bev=0.02, rm=METAL)
    for x in (-0.13, 0.13):
        k.box((x, 0, 0.165), (0.022, 0.415, 0.335), THREAD, rm=MATTE)
    return k


# --- Reyes's trenches --------------------------------------------------------------------------------------

def trench():
    """Six metres of dug earth: two spoil banks with the bared channel between them, a spade left standing."""
    k = Kit()
    rnd = random.Random(33)
    for s in (-1, 1):
        for i in range(13):
            y = -2.9 + i * 0.48
            r = rnd.uniform(0.30, 0.46)
            rock(k, (s * (0.80 + rnd.uniform(-0.08, 0.16)), y, 0.0), (r * 1.15, r * 1.25, r * 0.82), soil_col, seed=i + (50 if s > 0 else 0), sub=1, rough=0.3,
                 rot=rnd.uniform(0, 3))
    k.box((0, 0, 0.015), (1.1, 6.2, 0.05), (0.155, 0.115, 0.09), rm=MATTE)
    k.tube((1.15, 1.6, 0.1), (1.28, 1.72, 1.05), 0.022, (0.55, 0.42, 0.28), verts=6)
    k.box((1.14, 1.59, 0.12), (0.20, 0.03, 0.26), ALLOY, rot=(-6, 7, 40), rm=BARE)
    k.box((1.29, 1.73, 1.06), (0.14, 0.03, 0.03), ORANGE, rot=(0, 0, 40))
    return k


def rail(cold):
    k = Kit()

    def col(co, n):
        base = lerp3(BRONZE, BRONZE_HI, max(0.0, n.z))
        if cold:
            return lerp3(base, FROST, min(1.0, max(0.0, 0.45 + n.z * 0.5 + noise.noise(co * 5) * 0.7)))
        return lerp3(base, (0.20, 0.12, 0.09), max(0.0, noise.noise(co * 4) * 1.3))
    for i in range(4):
        y = -2.25 + i * 1.5
        k.box((0, y, 0.13), (0.34, 1.46, 0.18), col, bev=0.05, rm=(0.3, 0.15))
        if i < 3:
            if cold:
                for j in range(5):
                    a = j * 1.3
                    k.tube((math.cos(a) * 0.17, y + 0.75 + math.sin(a) * 0.12, 0.10), (math.cos(a) * 0.26, y + 0.75 + math.sin(a) * 0.2, 0.22 + 0.03 * j), 0.028, FROST,
                           verts=5, r2=0.004, rm=(0.2, 0.0))
            else:
                k.box((0, y + 0.75, 0.13), (0.30, 0.045, 0.15), (1.0, 0.46, 0.20), glow=0.34)
    return k


def flag():
    """Survey flag on a wire."""
    k = Kit()
    k.tube((0, 0, 0), (0.02, 0, 0.82), 0.008, ALLOY, verts=5, rm=METAL)
    bm = bmesh.new()
    pts = [(0.02, 0.0, 0.80), (0.13, 0.025, 0.79), (0.25, -0.015, 0.75), (0.25, -0.01, 0.62), (0.13, 0.03, 0.64), (0.018, 0.0, 0.63)]
    v = [bm.verts.new(p) for p in pts]
    w = [bm.verts.new((p[0], p[1] + 0.004, p[2])) for p in pts]
    for q in ((0, 1, 4, 5), (1, 2, 3, 4)):
        bm.faces.new([v[i] for i in reversed(q)])
        bm.faces.new([w[i] for i in q])
    k.add(hs.obj_from_bm(bm, "cloth"), (0.93, 0.94, 0.90), MATTE)
    return k


def case():
    """Reyes's survey case, set on the junction of the two rails."""
    k = Kit()
    k.box((0, 0, 0.06), (1.7, 1.1, 0.24), stone, bev=0.06, rm=(0.6, 0.05))
    k.box((0, 0, 0.37), (0.92, 0.52, 0.38), IVORY, bev=0.05)
    k.box((0, 0, 0.37), (0.95, 0.55, 0.06), FRAME, bev=0.01, rm=METAL)
    for s in (-1, 1):
        k.box((s * 0.40, 0, 0.37), (0.07, 0.545, 0.40), BONE, bev=0.015)
        k.latch(face(0, 0.275, 0.44, at=(s * 0.22, 0)), 0, 0, s=0.7)
    k.hazard(face(0, 0.265, 0.26), 0, 0, 0.60, 0.05)
    # Under the lid: a dark tray with a rolled chart and a tin.
    k.box((0, 0, 0.563), (0.80, 0.40, 0.010), (0.07, 0.07, 0.08), rm=MATTE)
    k.tube((-0.30, 0.04, 0.60), (0.10, -0.06, 0.60), 0.036, (0.80, 0.74, 0.60), verts=10, rm=MATTE)
    k.box((0.25, 0.02, 0.60), (0.20, 0.22, 0.07), ORANGE, bev=0.012)
    return k


def case_lid():
    """Pivot on the back edge."""
    k = Kit()
    k.box((0, -0.26, 0.06), (0.94, 0.54, 0.13), IVORY, bev=0.045)
    k.handle(top(0, -0.26, 0.125), 0, 0, 0.26, FRAME)
    k.mark(top(0.28, -0.26, 0.127), 0, 0, 0.16, 0.10, ORANGE)
    return k


def clamp():
    """One jaw of the rail clamp, pivot at the base beside the case; mirrored for the other side."""
    k = Kit()
    k.tube((0, -0.16, 0), (0, 0.16, 0), 0.09, BRONZE, verts=10, rm=METAL)
    k.box((-0.02, 0, 0.26), (0.10, 0.24, 0.52), BRONZE, bev=0.03, rm=METAL)
    k.box((-0.18, 0, 0.54), (0.42, 0.24, 0.11), BRONZE_HI, bev=0.03, rm=METAL)
    k.box((-0.34, 0, 0.46), (0.09, 0.20, 0.10), stone, bev=0.02)
    k.mark(face(90, 0.032, 0.28), 0, 0, 0.03, 0.34, (1.0, 0.46, 0.20), glow=0.30)
    return k


# --- evidence at the landmarks ----------------------------------------------------------------------------

def split():
    """The warm split in the grove: two leaning rocks over a black gap, tape and bedding on the lee side."""
    k = Kit()
    rock(k, (-0.85, 0.1, 0.45), (0.80, 1.25, 1.10), seed=7, rough=0.2)
    rock(k, (0.90, 0.0, 0.35), (0.85, 1.10, 0.95), seed=9, rough=0.2)
    rock(k, (0.1, 1.15, 0.2), (0.9, 0.55, 0.62), seed=12, rough=0.25)
    k.box((0.02, -0.05, 0.05), (0.62, 1.7, 0.14), (0.02, 0.025, 0.03), rm=MATTE)
    k.tube((0.42, -0.95, 0.0), (0.46, -0.98, 1.15), 0.012, ALLOY, verts=5, rm=METAL)
    return k


def tape():
    """A streamer of survey tape, pivot at the pole; the vent keeps it flying."""
    k = Kit()
    bm = bmesh.new()
    prev = None
    for i in range(9):
        t = i / 8
        x, z = 0.95 * t, 0.10 * math.sin(t * 7) * t + 0.42 * t
        cur = (bm.verts.new((x, 0.05 * math.sin(t * 9), z + 0.028)), bm.verts.new((x, 0.05 * math.sin(t * 9 + 0.6), z - 0.028)))
        if prev:
            bm.faces.new((prev[0], prev[1], cur[1], cur[0]))
        prev = cur
    a = hs.obj_from_bm(bm, "tape")
    k.add(a, ORANGE, MATTE)
    dup = bmesh.new()
    dup.from_mesh(a.data)
    bmesh.ops.reverse_faces(dup, faces=dup.faces)
    k.add(hs.obj_from_bm(dup, "tape"), ORANGE, MATTE)
    return k


def scale_post():
    """Balance post of the ring: black stone, a bronze fork on top (pivot 1.12 m up)."""
    k = Kit()
    k.box((0, 0, 0.52), (0.36, 0.36, 1.08), stone, bev=0.05, rm=(0.6, 0.05), taper=(0.62, 0.62))
    for s in (-1, 1):
        k.box((0, s * 0.10, 1.10), (0.10, 0.035, 0.22), BRONZE, bev=0.01, rm=METAL)
    k.tube((0, -0.14, 1.12), (0, 0.14, 1.12), 0.032, BRONZE_HI, verts=8, rm=BARE)
    k.mark(face(0, 0.165, 0.55, tilt=8), 0, 0, 0.022, 0.62, SEAM, glow=SEAM_GLOW)
    return k


def scale_beam():
    """The beam: a cup of water at one end, a stone at the other. Pivot at the middle."""
    k = Kit()
    k.box((0, 0, 0), (1.72, 0.085, 0.07), BRONZE, bev=0.02, rm=METAL)
    k.box((0, 0, 0.0), (0.18, 0.13, 0.12), BRONZE_HI, bev=0.03, rm=METAL)
    k.lathe([(0.06, 0.02), (0.20, 0.06), (0.245, 0.17), (0.215, 0.17), (0.17, 0.09)], stone, verts=14, at=(-0.84, 0), caps=False)
    disc(k, -0.84, 0, 0.145, 0.212, (0.26, 0.54, 0.56), glow=0.12, n=14)
    rock(k, (0.84, 0, 0.19), (0.19, 0.19, 0.17), stone, seed=17, rough=0.1)
    k.lathe([(0.195, 0.17), (0.20, 0.19), (0.195, 0.21)], SEAM, verts=14, at=(0.84, 0), glow=SEAM_GLOW, caps=False)
    return k


def stud():
    """A finger of black stone in the turf with one lit line along it (it points along Godot -Z)."""
    k = Kit()
    k.box((0, 0, 0.03), (0.34, 0.62, 0.20), stone, bev=0.05, rm=(0.6, 0.05), taper=(0.8, 0.86))
    k.mark(top(0, 0, 0.131), 0, 0.02, 0.05, 0.40, SEAM, glow=SEAM_GLOW)
    for s in (-1, 1):
        k.mark(top(0, 0, 0.132), s * 0.055, 0.17, 0.04, 0.15, SEAM, glow=SEAM_GLOW, roll=s * 42)
    return k


def rib_scratch():
    """Bedding pressed into the giant ribs: straw, a few shed scutes, small blunt claw marks on a bone chip."""
    k = Kit()
    rnd = random.Random(5)
    rock(k, (0, 0, 0.05), (0.78, 0.70, 0.10), lambda c, n: lerp3((0.78, 0.70, 0.48), (0.40, 0.33, 0.24), 0.45 + noise.noise(c * 8)), seed=61, rough=0.35)
    for i in range(26):
        a = rnd.uniform(0, math.tau)
        r = rnd.uniform(0.45, 0.80)
        k.box((math.cos(a) * r, math.sin(a) * r, 0.10), (0.34, 0.022, 0.012), lerp3((0.70, 0.60, 0.38), (0.92, 0.84, 0.60), rnd.random()), rot=(0, rnd.uniform(-18, 18),
              math.degrees(a) + 90 + rnd.uniform(-25, 25)), rm=MATTE)
    return k


def drowned():
    """Pale eggs washed up in a line, some broken. Nothing in them glows."""
    k = Kit()
    rnd = random.Random(14)
    dull = (0.82, 0.82, 0.74)
    for i in range(17):
        x = -1.5 + i * 0.19 + rnd.uniform(-0.05, 0.05)
        y = 0.22 * math.sin(i * 0.8) + rnd.uniform(-0.12, 0.12)
        if i % 4 == 1:
            m = Matrix.Translation((x, y, 0.0)) @ Matrix.Rotation(rnd.uniform(-0.8, 0.8), 4, "X")
            k.lathe([(0.01, 0.0), (0.06, 0.012), (0.085, 0.06), (0.076, 0.10), (0.06, 0.06), (0.01, 0.018)], dull, verts=8, m=m, caps=False)
        else:
            egg(k, (x, y, 0.035), 0.078, lerp3(dull, (0.55, 0.55, 0.50), rnd.random() * 0.5), lean=(1.35 + rnd.uniform(-0.3, 0.3), rnd.uniform(-1.5, 1.5)))
    for i in range(12):
        k.box((-1.5 + i * 0.27, 0.20 + rnd.uniform(-0.3, 0.2), 0.02), (rnd.uniform(0.2, 0.5), 0.03, 0.014), (0.24, 0.27, 0.20), rot=(0, 0, rnd.uniform(-40, 40)), rm=MATTE)
    return k


def print_boot():
    k = Kit()
    dark = (0.10, 0.085, 0.075)
    flat_shape(k, oval(0, 0.075, 0.052, 0.085), dark)
    flat_shape(k, oval(0, -0.095, 0.042, 0.050), dark)
    return k


def print_paw():
    """Three toes and the line of a tail."""
    k = Kit()
    dark = (0.10, 0.085, 0.075)
    flat_shape(k, oval(0, -0.02, 0.055, 0.06), dark)
    for s in (-1, 0, 1):
        flat_shape(k, oval(s * 0.062, 0.095 - abs(s) * 0.018, 0.022, 0.052, rot=-s * 0.35), dark)
    return k


def print_six():
    """One stride of a lantern grazer: six small pricks, three a side."""
    k = Kit()
    for s in (-1, 1):
        for i in range(3):
            flat_shape(k, oval(s * (0.13 + 0.02 * (i == 1)), (i - 1) * 0.15 + 0.03 * s, 0.028, 0.042, n=6), (0.10, 0.085, 0.075))
    return k


def print_drag():
    k = Kit()
    flat_shape(k, [(-0.03, -0.42), (0.03, -0.42), (0.042, 0.0), (0.02, 0.42), (-0.015, 0.42), (-0.03, 0.0)], (0.12, 0.10, 0.09))
    return k


PARTS = {
    "Slab": slab, "Car": car, "Lever": lever, "Spanner": spanner, "Shutter": shutter, "Bench": bench, "Larder": larder, "Bowl": bowl,
    "Tray": tray, "Eggs": eggs, "Shells": shells, "Mast": mast, "Tally": tally, "Boots": boots,
    "Pipe": pipe, "Basket": basket, "Tank": tank, "Float": float_,
    "PodDoor": pod_door, "TailSeat": tail_seat, "Cairn": cairn, "HideShell": hide_shell, "HideDoor": hide_door, "HideInside": hide_inside,
    "Keepsake": keepsake,
    "Trench": trench, "RailHot": lambda: rail(False), "RailCold": lambda: rail(True), "Flag": flag, "Case": case, "CaseLid": case_lid, "Clamp": clamp,
    "Split": split, "Tape": tape, "ScalePost": scale_post, "ScaleBeam": scale_beam, "Stud": stud, "Bedding": rib_scratch, "Drowned": drowned,
    "PrintBoot": print_boot, "PrintPaw": print_paw, "PrintSix": print_six, "PrintDrag": print_drag,
}


def main():
    a = lib.args()
    lib.reset()
    hs.setup_materials()
    objs = []
    for name, fn in PARTS.items():
        k = fn()
        obj = k.finish(name, ao_distance=0.4 if name in ("Car", "HideShell", "Slab", "Pipe") else 0.2)
        objs.append(obj)
        print("STORY %-12s %5d tris" % (name, hs.tri_count([obj])))
    print("STORY total %d" % hs.tri_count(objs))
    if a["out"]:
        lib.export_glb(os.path.join(a["out"], "story_props.glb"))


if __name__ == "__main__":
    main()
