"""Builds the Petrel recon drone (docs/design/DRONE.md) with the hull kit and helpers of vehicles.py: worn ivory
shell, dark frame, orange marks, a recessed readout and one big eye. Exported to assets/models/drone/<id>.glb.

    blender -b -P tools/blender/drone.py -- [--out assets/models/drone] [--renders DIR] [--only petrel,drone_wreck]

Faces +Y here (Godot -Z), origin under the skids. "Body" and "Fan" are separate: game/drone/drone_visual.gd places
a fan in each duct (FANS there = FANS here). The held model is `recon_drone` in held_items_variants.py.
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import vehicles as v  # noqa: E402
import lib  # noqa: E402
import hardsurface as hs  # noqa: E402
from hardsurface import P, box, box_between, tube, ring  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

DUCT_R = 0.128
Z = 0.135
## Duct centres (x, y); the back pair sits a little closer in.
FANS = [(-0.225, 0.13), (0.225, 0.13), (-0.2, -0.16), (0.2, -0.16)]


def duct(x, y, broken=False):
    parts = []
    shell = v.paint(v.IVORY, 0.7 if broken else 0.06, 0.0, x)
    parts.append(P(ring((x, y, Z), DUCT_R, DUCT_R - 0.02, 0.05, verts=22), shell, hs.PAINT_WORN))
    parts.append(P(ring((x, y, Z + 0.027), DUCT_R - 0.002, DUCT_R - 0.018, 0.01, verts=22), v.GUN, hs.METAL))
    # Orange quarter on the outer side: which way it is turned reads from far off.
    a0 = math.atan2(y, x)
    for i in range(3):
        a = a0 + (i - 1) * 0.32
        c = Vector((x + math.cos(a) * (DUCT_R + 0.001), y + math.sin(a) * (DUCT_R + 0.001), Z))
        parts.append(P(box(c, (0.008, 0.036, 0.024), rot=(0, 0, a), bev=0.002), v.ORANGE, hs.PAINT))
    # Motor on three spokes.
    parts.append(P(tube((x, y, Z - 0.022), (x, y, Z + 0.002), 0.024, verts=10), v.GUN, hs.METAL))
    for i in range(3):
        a = a0 + math.tau * i / 3
        parts.append(P(box_between((x, y, Z - 0.016), (x + math.cos(a) * (DUCT_R - 0.012), y + math.sin(a) * (DUCT_R - 0.012), Z - 0.016), 0.01, 0.008), v.GUN, hs.METAL))
    return parts


def body(broken=False):
    parts = []
    shell = v.paint(v.IVORY, 0.65 if broken else 0.05, 0.0)
    dark = v.paint(v.DARK, 0.5 if broken else 0.05, 0.0)
    lit = 0.0 if broken else 1.0
    # Fuselage: a flat pebble, blunt at the nose and drawn out at the tail.
    rows = [(0.255, 0.05, 0.10, 0.165), (0.235, 0.075, 0.085, 0.185), (0.16, 0.092, 0.075, 0.2), (0.02, 0.09, 0.075, 0.2),
            (-0.12, 0.074, 0.085, 0.19), (-0.24, 0.05, 0.1, 0.17), (-0.31, 0.03, 0.115, 0.155)]
    parts.append(P(v.loft([v.section(y, h, lo, hi, n=16) for y, h, lo, hi in rows]), shell, hs.PAINT_WORN))
    parts.append(P(box((0, -0.02, 0.079), (0.12, 0.3, 0.03), bev=0.01), dark, hs.PAINT_WORN))
    # Top hatch over the battery, its lip and the charge lights.
    parts.append(P(box((0, -0.045, 0.197), (0.1, 0.16, 0.014), bev=0.005), v.paint(v.GREY, 0.1, 0.0), hs.PAINT_WORN))
    parts.append(P(box((0, 0.062, 0.2), (0.07, 0.036, 0.012), bev=0.004), v.BLACK, hs.GLASSY))
    for i in range(4):
        parts.append(P(box((-0.024 + i * 0.016, 0.062, 0.2068), (0.01, 0.018, 0.002)), v.glow(v.TEAL, 0.8 * lit), hs.EMIT))
    parts.append(P(box((0, -0.045, 0.205), (0.03, 0.12, 0.004)), v.ORANGE, hs.PAINT))
    # Eye: a ball in a dark cradle under the nose, lamps either side.
    parts.append(P(box((0, 0.235, 0.1), (0.1, 0.07, 0.07), bev=0.018), dark, hs.PAINT_WORN))
    parts.append(P(tube((0, 0.245, 0.104), (0, 0.292, 0.1), 0.036, r2=0.032, verts=16), v.GUN, hs.METAL))
    parts.append(P(tube((0, 0.29, 0.1), (0, 0.297, 0.1), 0.026, r2=0.02, verts=16), (0.05, 0.16, 0.2), hs.GLASSY))
    parts.append(P(tube((0, 0.296, 0.1), (0, 0.2995, 0.1), 0.009, verts=10), v.glow(v.TEAL, 0.5 * lit), hs.EMIT))
    for s in (-1, 1):
        parts.append(P(box((s * 0.05, 0.268, 0.124), (0.026, 0.014, 0.016), bev=0.004), v.glow(v.LAMP, 0.7 * lit), hs.GLASSY))
    # Booms to the ducts, and the skids.
    for i, (x, y) in enumerate(FANS):
        s = 1 if x > 0 else -1
        lift = Matrix.Identity(4)
        if broken and i == 1:
            continue
        parts.append(P(box_between((s * 0.06, y * 0.9, 0.14), (x - s * (DUCT_R - 0.006), y, Z), 0.05, 0.03, bev=0.008), dark, hs.PAINT_WORN))
        for p in duct(x, y, broken):
            p.data.transform(lift)
            parts.append(p)
    for s in (-1, 1):
        for y in (0.11, -0.12):
            parts.append(P(tube((s * 0.055, y, 0.085), (s * 0.1, y, 0.012), 0.008, verts=6), v.GUN, hs.METAL))
        if broken and s > 0:
            continue
        parts.append(P(tube((s * 0.1, 0.17, 0.018), (s * 0.1, 0.13, 0.009), 0.009, verts=6), v.BLACK, hs.RUBBER))
        parts.append(P(tube((s * 0.1, 0.135, 0.009), (s * 0.1, -0.17, 0.009), 0.009, verts=6), v.BLACK, hs.RUBBER))
    # Tail fin with the aerial.
    parts.append(P(box((0, -0.285, 0.19), (0.012, 0.07, 0.07), rot=(0.35, 0, 0), bev=0.004), v.ORANGE, hs.PAINT))
    parts.append(P(tube((0, -0.31, 0.21), (0, -0.36, 0.3), 0.004, r2=0.002, verts=5), v.GUN, hs.METAL))
    parts.append(P(box((0, -0.314, 0.14), (0.03, 0.012, 0.014), bev=0.003), v.glow(v.TAIL, 0.7 * lit), hs.EMIT))
    return parts


def fan():
    parts = [P(tube((0, 0, -0.006), (0, 0, 0.016), 0.02, r2=0.012, verts=10), v.IVORY, hs.PAINT)]
    for i in range(3):
        m = Matrix.Rotation(math.tau * i / 3, 4, "Z") @ Matrix.Translation((0.058, 0, 0.003)) @ Matrix.Rotation(0.38, 4, "X")
        parts.append(P(box((0, 0, 0), (0.086, 0.026, 0.004), matrix=m), v.BLACK, hs.RUBBER))
    return parts


def petrel():
    return {"Body": (body(), 0.12), "Fan": (fan(), 0.03)}


def drone_wreck():
    """A survey drone of the ship's own set, nose down in the sand with one duct torn away. Drawn larger than
    the Petrel: the survey team flew the heavy pattern."""
    parts = body(True)
    for p in parts:
        p.data.transform(Matrix.Translation((0, 0, 0.12)) @ Matrix.Rotation(-0.42, 4, "X") @ Matrix.Rotation(0.3, 4, "Y") @ Matrix.Scale(1.9, 4))
    loose = duct(0, 0, True)
    for p in loose:
        p.data.transform(Matrix.Translation((0.78, 0.35, 0.12)) @ Matrix.Rotation(0.5, 4, "Y") @ Matrix.Scale(1.9, 4) @ Matrix.Translation((0, 0, -Z)))
    parts += loose
    for i, (x, y, r) in enumerate(((0.45, 0.62, 0.4), (-0.6, 0.3, 2.0), (-0.3, -0.75, 1.1))):
        parts.append(P(box((x, y, 0.012), (0.2, 0.13, 0.018), rot=(0.1, -0.12, r), bev=0.004), v.paint(v.IVORY, 0.7, 0.3, i), hs.PAINT_WORN))
    return {"Model": (parts, 0.2)}


v.KINDS.clear()
v.KINDS.update({"petrel": petrel, "drone_wreck": drone_wreck})
v.PREVIEW.clear()
v.PREVIEW["petrel"] = {"Fan": [Matrix.Translation((x, y, Z)) for x, y in FANS]}


def preview(name, objs, out_dir):
    import bpy
    hs.preview_material()
    lib.setup_render(960, 640, samples=20)
    lib.world((0.42, 0.45, 0.5), 0.8)
    lib.light("SUN", (8, 10, 12), 3.0, (1.0, 0.9, 0.8))
    for o in list(objs):
        for m in v.PREVIEW.get(name, {}).get(o.name, []):
            c = o.copy()
            c.matrix_world = m
            bpy.context.scene.collection.objects.link(c)
        o.hide_render = o.name in v.PREVIEW.get(name, {})
    size = 1.0 if name == "petrel" else 2.2
    for view, at in {"front": (0.75, 0.95, 0.6), "rear": (-0.8, -0.9, 0.55)}.items():
        lib.camera(tuple(Vector(at) * size), (0, 0, 0.12 * size), lens=45)
        lib.render(os.path.join(out_dir, "%s_%s.png" % (name, view)))


v.preview = preview
if __name__ == "__main__":
    if "--out" not in sys.argv:
        sys.argv += ([] if "--" in sys.argv else ["--"]) + ["--out", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "drone")]
    v.main()
