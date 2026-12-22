"""Builds the vehicles (docs/design/VEHICLES.md) on top of hardsurface.py: worn ivory ceramic shells over
dark frames, orange working parts, recessed displays. Exported to assets/models/vehicles/<id>.glb.

    blender -b -P tools/blender/vehicles.py -- --out assets/models/vehicles [--renders DIR] [--only scout,scout_wreck]

Vehicles face +Y here (Godot -Z), origin on the ground between the wheels. Moving parts are separate objects
with their origin at the pivot; game/vehicles/*_visual.gd places them, so positions here only matter for the
preview render (see PREVIEW). Godot (x, y, z) = Blender (x, -z, y).
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import hardsurface as hs  # noqa: E402
from hardsurface import P, box, box_between, tube, ring, cable  # noqa: E402

import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

IVORY = hs.HULL
GREY = hs.HULL_GREY
DARK = hs.HULL_DARK
GUN = hs.GUNMETAL
ORANGE = hs.ORANGE
BLACK = hs.BLACK
TEAL = hs.TEAL_GLOW
AMBER = (1.0, 0.62, 0.22)
LAMP = (1.0, 0.95, 0.84)
TAIL = (1.0, 0.2, 0.1)
TYRE = (0.085, 0.09, 0.1)
SEAT = (0.16, 0.18, 0.2)


def glow(c, k=1.0):
    return hs.solid(c, k)


def paint(base, scorch=0.1, dust=0.55, seed=0.0):
    return hs.weathered(base, scorch=scorch, dust_height=dust, seed=seed)


def section(y, half, lo, hi, n=20, power=3.0, flat=0.0):
    """A rounded-box cross-section in the XZ plane at `y`; `flat` keeps the underside square."""
    pts = []
    cz, hz = (lo + hi) * 0.5, (hi - lo) * 0.5
    for i in range(n):
        a = math.tau * (i + 0.5) / n
        c, s = math.cos(a), math.sin(a)
        e = 2.0 / power
        x = math.copysign(abs(c) ** e, c) * half
        z = math.copysign(abs(s) ** (e if s > 0 or flat <= 0 else e * (1.0 - flat)), s) * hz
        pts.append(Vector((x, y, cz + z)))
    return pts


def loft(rings, cap=True):
    """Skin over a list of equal-length point rings."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for a, b in zip(vs[:-1], vs[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if cap:
        bm.faces.new(list(reversed(vs[0])))
        bm.faces.new(vs[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return hs.obj_from_bm(bm, "loft")


def revolve_x(profile, segments):
    """Closed (x, r) profile turned around the X axis."""
    bm = bmesh.new()
    rows = []
    for i in range(segments):
        a = math.tau * i / segments
        rows.append([bm.verts.new((x, math.cos(a) * r, math.sin(a) * r)) for x, r in profile])
    m = len(profile)
    for i in range(segments):
        a, b = rows[i], rows[(i + 1) % segments]
        for k in range(m):
            q = (k + 1) % m
            bm.faces.new((a[k], a[q], b[q], b[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return hs.obj_from_bm(bm, "revolve")


def arc_plate(cx, cy, cz, r, width, a0, a1, steps, thick, lip=0.0):
    """A fender: a strip bent around the X axis through (cx, cy, cz), from angle a0 to a1 (0 = +Y, up = 90)."""
    bm = bmesh.new()
    loops = []
    for i in range(steps + 1):
        a = math.radians(a0 + (a1 - a0) * i / steps)
        d = Vector((0, math.cos(a), math.sin(a)))
        c = Vector((cx, cy, cz))
        h = width * 0.5
        loops.append([bm.verts.new(c + Vector((x, 0, 0)) + d * rr) for x, rr in
                      ((-h, r - lip), (-h + 0.02, r + thick), (h - 0.02, r + thick), (h, r - lip), (h - 0.025, r - lip), (h - 0.03, r), (-h + 0.03, r), (-h + 0.025, r - lip))])
    n = len(loops[0])
    for a, b in zip(loops[:-1], loops[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    bm.faces.new(loops[0])
    bm.faces.new(loops[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return hs.obj_from_bm(bm, "fender")


def wheel(radius, width, lugs, segments=22):
    """A chunky tyre on a dished hub, axis X, outer side +X."""
    w = width * 0.5
    r = radius
    parts = [P(revolve_x([(-w * 0.55, r * 0.62), (-w, r * 0.74), (-w * 0.96, r * 0.9), (-w * 0.62, r * 0.965), (w * 0.62, r * 0.965),
                          (w * 0.96, r * 0.9), (w, r * 0.74), (w * 0.55, r * 0.62)], segments), TYRE, hs.RUBBER)]
    for i in range(lugs):
        for side in (-1, 1):
            a = math.tau * (i + (0.5 if side > 0 else 0.0)) / lugs
            m = Matrix.Rotation(a, 4, "X") @ Matrix.Translation((side * w * 0.46, 0, r * 0.965)) @ Matrix.Rotation(side * 0.32, 4, "Z")
            parts.append(P(box((0, 0, 0), (w * 0.86, r * 0.13, r * 0.075), matrix=m), (0.12, 0.125, 0.135), hs.RUBBER))
    parts.append(P(revolve_x([(-w * 0.5, r * 0.3), (-w * 0.5, r * 0.64), (w * 0.62, r * 0.64), (w * 0.62, r * 0.56), (w * 0.2, r * 0.46), (w * 0.2, r * 0.3)], 18), GUN, hs.METAL))
    parts.append(P(tube((w * 0.1, 0, 0), (w * 0.52, 0, 0), r * 0.42, r2=r * 0.3, verts=18), paint(IVORY, 0.05, 0.0), hs.PAINT_WORN))
    parts.append(P(ring((w * 0.6, 0, 0), r * 0.63, r * 0.575, w * 0.1, verts=18, axis=(1, 0, 0)), ORANGE, hs.PAINT))
    parts.append(P(tube((w * 0.5, 0, 0), (w * 0.68, 0, 0), r * 0.13, verts=8), GUN, hs.METAL))
    for i in range(5):
        a = math.tau * i / 5
        d = Vector((0, math.cos(a), math.sin(a)))
        parts.append(P(box_between(Vector((w * 0.34, 0, 0)) + d * r * 0.3, Vector((w * 0.5, 0, 0)) + d * r * 0.58, r * 0.11, w * 0.2, up=(1, 0, 0)), GREY, hs.METAL))
    return parts


# --- Pika, the scout ----------------------------------------------------------------------------------

SCOUT_WHEEL_R = 0.42
SCOUT_WHEEL_W = 0.32
SCOUT_BASE = 1.8
SCOUT_TRACK = 1.42


def scout_body(wrecked=False):
    parts = []
    shell = paint(IVORY, 0.1 if not wrecked else 0.7, 0.75)
    trim = paint(ORANGE, 0.05 if not wrecked else 0.5, 0.6, 2.0)
    frame = hs.METAL
    # Keel: a dark tub that carries everything, with side steps.
    parts.append(P(loft([section(-1.12, 0.34, 0.44, 0.6, 16), section(-0.95, 0.42, 0.36, 0.62, 16), section(0.75, 0.42, 0.34, 0.6, 16),
                         section(1.1, 0.3, 0.42, 0.6, 16)]), paint(DARK, 0.1), hs.PAINT_WORN))
    for s in (-1, 1):
        parts.append(P(box((s * 0.5, 0.08, 0.43), (0.24, 0.86, 0.06), bev=0.02), paint(GUN, 0.05), frame))
        for i in range(6):
            parts.append(P(box((s * 0.52, -0.22 + i * 0.13, 0.468), (0.16, 0.035, 0.018)), GREY, frame))
        parts.append(P(box_between((s * 0.62, -0.42, 0.44), (s * 0.62, 0.55, 0.44), 0.04, 0.05), trim, hs.PAINT))
    # Nose shell in two pieces with a dark joint between them.
    front = [section(0.98, 0.5, 0.42, 0.93, 24, 2.9), section(1.12, 0.47, 0.43, 0.87, 24, 2.7), section(1.27, 0.38, 0.47, 0.77, 24, 2.5),
             section(1.36, 0.26, 0.52, 0.69, 24, 2.3), section(1.39, 0.14, 0.56, 0.65, 24, 2.1)]
    cowl = [section(0.5, 0.5, 0.5, 1.0, 24, 3.4), section(0.56, 0.535, 0.46, 1.055, 24, 3.3), section(0.75, 0.535, 0.43, 1.02, 24, 3.1),
            section(0.955, 0.505, 0.42, 0.94, 24, 2.9)]
    if wrecked:
        front = front[:3]
    parts.append(P(loft(front), shell))
    parts.append(P(loft(cowl), shell))
    parts.append(P(loft([section(0.94, 0.48, 0.44, 0.91, 24, 2.9), section(1.0, 0.475, 0.44, 0.9, 24, 2.9)]), GUN, frame))
    # Orange chevron over the nose, a hair proud of the shell.
    parts.append(P(loft([section(0.835, 0.53, 0.44, 1.003, 24, 3.05), section(0.895, 0.522, 0.44, 0.975, 24, 3.0)], cap=False), trim))
    # Eyes: two deep lamps in dark sockets, and a slit grille.
    for s in (-1, 1):
        at = Vector((s * 0.25, 1.325, 0.69))
        parts.append(P(tube(at - Vector((0, 0.09, 0)), at + Vector((0, 0.045, 0)), 0.098, r2=0.09, verts=18), GUN, frame))
        parts.append(P(ring(at + Vector((0, 0.05, 0)), 0.094, 0.066, 0.022, verts=18, axis=(0, 1, 0)), paint(IVORY, 0.05, 0.0)))
        parts.append(P(tube(at, at + Vector((0, 0.046, 0)), 0.068, verts=14), glow(LAMP, 0.0 if wrecked else 0.75), hs.GLASSY))
    for i in range(4):
        parts.append(P(box((0, 1.315 - i * 0.004, 0.5 + i * 0.032), (0.3 - i * 0.02, 0.08, 0.014)), BLACK, hs.RUBBER))
    # Bumper hoop.
    parts.append(P(cable([(-0.4, 1.12, 0.43), (-0.3, 1.4, 0.45), (0, 1.47, 0.45), (0.3, 1.4, 0.45), (0.4, 1.12, 0.43)], 0.03, verts=8, steps=4), GUN, frame))
    # Dash: a hooded console with a recessed screen that faces the rider.
    parts.append(P(box((0, 0.53, 1.045), (0.5, 0.17, 0.13), rot=(-0.55, 0, 0), bev=0.035), paint(DARK, 0.02, 0.0), hs.PAINT_WORN))
    dash = Matrix.Translation((0, 0.462, 1.072)) @ Matrix.Rotation(-0.62, 4, "X")
    parts.append(P(box((0, 0, 0), (0.36, 0.03, 0.125), bev=0.01, matrix=dash), BLACK, hs.RUBBER))
    parts.append(P(box((-0.055, -0.014, 0), (0.2, 0.012, 0.09), matrix=dash), glow((0.05, 0.2, 0.2), 0.35), hs.GLASSY))
    parts.append(P(box((-0.055, -0.021, -0.024), (0.15, 0.006, 0.014), matrix=dash), glow(TEAL, 0.0 if wrecked else 0.7), hs.EMIT))
    for i in range(3):
        parts.append(P(box((-0.105 + i * 0.05, -0.021, 0.018), (0.032, 0.006, 0.022), matrix=dash), glow(TEAL, 0.0 if wrecked else 0.45), hs.EMIT))
    for i, c in enumerate((AMBER, ORANGE)):
        parts.append(P(tube(dash @ Vector((0.105, -0.004, 0.025 - i * 0.05)), dash @ Vector((0.105, -0.032, 0.025 - i * 0.05)), 0.016, verts=10), glow(c, 0.25), hs.EMIT))
    # Low windscreen lip with an orange edge.
    parts.append(P(cable([(-0.44, 0.63, 1.0), (-0.36, 0.72, 1.13), (0, 0.76, 1.17), (0.36, 0.72, 1.13), (0.44, 0.63, 1.0)], 0.018, verts=6, steps=5), trim))
    # Saddle: padded seat and backrest on a pedestal.
    parts.append(P(loft([section(-0.42, 0.17, 0.56, 0.7, 16), section(-0.36, 0.23, 0.56, 0.75, 16, 3.4), section(0.02, 0.22, 0.56, 0.74, 16, 3.4),
                         section(0.26, 0.15, 0.56, 0.72, 16, 3.0), section(0.34, 0.09, 0.58, 0.69, 16)]), SEAT, hs.CLOTH))
    for y in (-0.2, 0.0, 0.16):
        parts.append(P(box((0, y, 0.742 - abs(y) * 0.02), (0.36, 0.014, 0.012)), ORANGE if y == 0.0 else BLACK, hs.CLOTH))
    back = Matrix.Translation((0, -0.47, 0.93)) @ Matrix.Rotation(0.2, 4, "X")
    parts.append(P(box((0, 0, 0), (0.42, 0.09, 0.42), bev=0.04, matrix=back), SEAT, hs.CLOTH))
    parts.append(P(box((0, -0.055, 0), (0.36, 0.05, 0.34), bev=0.02, matrix=back), shell))
    for s in (-1, 1):
        parts.append(P(box((s * 0.1, 0.045, 0), (0.012, 0.012, 0.36), matrix=back), BLACK, hs.CLOTH))
    # Roll hoop behind the rider, braced to the deck.
    if not wrecked:
        parts.append(P(cable([(-0.38, -0.66, 0.6), (-0.37, -0.66, 1.12), (-0.24, -0.68, 1.42), (0, -0.69, 1.49), (0.24, -0.68, 1.42), (0.37, -0.66, 1.12), (0.38, -0.66, 0.6)],
                               0.034, verts=8, steps=4), paint(GREY, 0.05, 0.0), frame))
        parts.append(P(box((0, -0.69, 1.49), (0.3, 0.075, 0.05), bev=0.015), trim))
        parts.append(P(box((0, -0.655, 1.49), (0.2, 0.012, 0.022)), glow(LAMP, 0.35), hs.EMIT))
    else:
        parts.append(P(cable([(-0.38, -0.66, 0.6), (-0.4, -0.6, 1.0), (-0.3, -0.3, 1.2)], 0.034, verts=8, steps=4), GUN, frame))
    for s in (-1, 1):
        if not wrecked or s < 0:
            parts.append(P(tube((s * 0.345, -0.67, 1.02), (s * 0.3, -1.1, 0.76), 0.022, verts=8), GUN, frame))
    # Rear deck: battery bay with the cell in a window, and the rack.
    parts.append(P(loft([section(-1.27, 0.33, 0.5, 0.72, 20, 3.2), section(-1.22, 0.42, 0.46, 0.78, 20, 3.4), section(-0.62, 0.45, 0.46, 0.8, 20, 3.6),
                         section(-0.57, 0.42, 0.48, 0.77, 20, 3.4)]), shell))
    parts.append(P(box((0, -1.262, 0.615), (0.34, 0.03, 0.13), bev=0.012), GUN, frame))
    parts.append(P(tube((-0.12, -1.265, 0.615), (0.12, -1.265, 0.615), 0.042, verts=12), glow(TEAL, 0.0 if wrecked else 0.4), hs.GLASSY))
    for x in (-0.135, 0.135):
        parts.append(P(tube((x - 0.02, -1.265, 0.615), (x + 0.02, -1.265, 0.615), 0.05, verts=12), trim))
    for s in (-1, 1):
        parts.append(P(box((s * 0.29, -1.262, 0.65), (0.1, 0.03, 0.045), bev=0.01), glow(TAIL, 0.0 if wrecked else 0.45), hs.GLASSY))
        parts.append(P(box((s * 0.452, -0.9, 0.63), (0.012, 0.36, 0.05)), trim))
    for x in (-0.36, 0.36):
        parts.append(P(box_between((x, -1.24, 0.87), (x, -0.72, 0.87), 0.035, 0.035), GUN, frame))
        for y in (-1.2, -0.76):
            parts.append(P(box((x, y, 0.82), (0.03, 0.03, 0.09)), GUN, frame))
    for i in range(5):
        parts.append(P(box((0, -1.24 + i * 0.13, 0.875), (0.74, 0.03, 0.02)), GUN, frame))
    if not wrecked:
        # Two strapped cases ride on the rack.
        parts.append(P(box((-0.17, -0.99, 0.985), (0.34, 0.44, 0.19), bev=0.03), paint((0.34, 0.4, 0.4), 0.05, 0.0), hs.PAINT_WORN))
        parts.append(P(box((0.19, -0.99, 0.955), (0.3, 0.4, 0.13), bev=0.025), trim))
        parts.append(P(box((0.19, -0.99, 1.026), (0.2, 0.28, 0.012), bev=0.004), DARK, hs.PAINT_WORN))
        for y in (-1.12, -0.86):
            parts.append(P(box((-0.17, y, 0.986), (0.352, 0.035, 0.2)), BLACK, hs.CLOTH))
        parts.append(P(tube((0.33, -1.14, 0.8), (0.33, -1.2, 1.95), 0.008, r2=0.004, verts=5), GUN, frame))
        parts.append(P(box((0.33, -1.2, 1.95), (0.03, 0.03, 0.05), bev=0.008), glow(ORANGE, 0.5), hs.EMIT))
    # Fenders, one per wheel, on stub brackets.
    for sx in (-1, 1):
        for sy in (-1, 1):
            if wrecked and sx > 0 and sy > 0:
                continue
            x, y = sx * SCOUT_TRACK * 0.5, sy * SCOUT_BASE * 0.5
            a0, a1 = (28, 158) if sy > 0 else (22, 152)
            parts.append(P(arc_plate(x, y, SCOUT_WHEEL_R, 0.53, 0.33, a0, a1, 9, 0.022, 0.035), trim if sy > 0 else shell))
            parts.append(P(box_between((sx * 0.38, y, 0.66), (x - sx * 0.1, y, 0.945), 0.07, 0.04), GUN, frame))
            # Shock absorber from the shell to the axle.
            parts.append(P(tube((sx * 0.42, y + 0.1, 0.78), (sx * 0.54, y + 0.1, 0.47), 0.032, verts=8), trim))
            parts.append(P(tube((sx * 0.42, y + 0.1, 0.8), (sx * 0.56, y + 0.1, 0.42), 0.017, verts=6), GREY, frame))
    # Hoses from the bay to the front motors.
    for s in (-1, 1):
        parts.append(P(cable([(s * 0.3, -0.6, 0.66), (s * 0.4, -0.3, 0.55), (s * 0.4, 0.3, 0.52), (s * 0.34, 0.6, 0.6)], 0.016, verts=6, steps=4), BLACK, hs.RUBBER))
    if wrecked:
        rng = random.Random(4)
        for i in range(7):
            at = Vector((rng.uniform(-1.4, 1.4), rng.uniform(-1.5, 1.6), 0.03))
            parts.append(P(box(at, (rng.uniform(0.12, 0.34), rng.uniform(0.1, 0.25), 0.025), rot=(rng.uniform(-.3, .3), rng.uniform(-.3, .3), rng.uniform(0, 3)), bev=0.006), shell))
        parts.append(P(cable([(0.3, 0.9, 0.7), (0.6, 1.2, 0.5), (0.8, 1.3, 0.06)], 0.014, verts=5, steps=4), ORANGE, hs.RUBBER))
    return parts


def scout_bar():
    """Handlebar around its pivot on the steering column."""
    parts = [P(tube((0, 0.05, -0.16), (0, 0, 0.0), 0.026, verts=8), GUN, hs.METAL),
             P(box((0, 0, 0), (0.12, 0.06, 0.05), bev=0.015), ORANGE, hs.PAINT)]
    for s in (-1, 1):
        parts.append(P(cable([(s * 0.04, 0, 0.0), (s * 0.18, 0.02, 0.04), (s * 0.31, -0.06, 0.035)], 0.016, verts=7, steps=4), GREY, hs.METAL))
        parts.append(P(tube((s * 0.28, -0.045, 0.037), (s * 0.4, -0.115, 0.03), 0.024, verts=9), BLACK, hs.RUBBER))
        parts.append(P(box((s * 0.27, -0.03, 0.062), (0.05, 0.04, 0.03), bev=0.008), glow(AMBER if s > 0 else TEAL, 0.25), hs.EMIT))
    return parts


def arm(length):
    """Suspension arm: pivot at the origin, wheel end at +X."""
    parts = []
    for y in (-0.13, 0.13):
        parts.append(P(box_between((0, y, 0), (length, y * 0.35, 0), 0.05, 0.045), GUN, hs.METAL))
    parts.append(P(tube((0, -0.17, 0), (0, 0.17, 0), 0.036, verts=8), GREY, hs.METAL))
    parts.append(P(tube((length - 0.03, 0, 0), (length + 0.1, 0, 0), 0.075, verts=12), GUN, hs.METAL))
    parts.append(P(ring((length + 0.02, 0, 0), 0.085, 0.07, 0.03, verts=12, axis=(1, 0, 0)), ORANGE, hs.PAINT))
    return parts


def scout():
    return {"Body": (scout_body(), 0.35), "Bar": (scout_bar(), 0.12), "Wheel": (wheel(SCOUT_WHEEL_R, SCOUT_WHEEL_W, 11, 18), 0.12),
            "Arm": (arm(0.3), 0.1)}


def scout_wreck():
    """The runabout beside the lost aft section: nose crushed, one wheel gone, tipped on its side by the scene."""
    parts = scout_body(True)
    for sx, sy, lean in ((-1, 1, 0.3), (-1, -1, 0.0), (1, -1, -0.4)):
        m = Matrix.Translation((sx * SCOUT_TRACK * 0.5, sy * SCOUT_BASE * 0.5, SCOUT_WHEEL_R)) @ Matrix.Rotation(lean, 4, "Z") \
            @ Matrix.Rotation(0.0 if sx > 0 else math.pi, 4, "Z")
        for p in wheel(SCOUT_WHEEL_R, SCOUT_WHEEL_W, 14, 16):
            p.data.transform(m)
            parts.append(p)
    lay = Matrix.Translation((1.5, 0.9, 0.17)) @ Matrix.Rotation(math.pi * 0.5 + 0.12, 4, "Y")
    for p in wheel(SCOUT_WHEEL_R, SCOUT_WHEEL_W, 14, 16):
        p.data.transform(lay)
        parts.append(p)
    return {"Model": (parts, 0.35)}


KINDS = {"scout": scout, "scout_wreck": scout_wreck}
## Preview placement of the moving parts: name -> list of matrices.
PREVIEW = {
    "scout": {
        "Bar": [Matrix.Translation((0, 0.36, 1.03))],
        "Wheel": [Matrix.Translation((sx * SCOUT_TRACK * 0.5, sy * SCOUT_BASE * 0.5, SCOUT_WHEEL_R)) @ Matrix.Rotation(0 if sx > 0 else math.pi, 4, "Z")
                  for sx in (-1, 1) for sy in (-1, 1)],
        "Arm": [Matrix.Translation((sx * 0.32, sy * SCOUT_BASE * 0.5, 0.46)) @ Matrix.Rotation(0 if sx > 0 else math.pi, 4, "Z")
                for sx in (-1, 1) for sy in (-1, 1)],
    },
}


def build(name):
    lib.reset()
    hs.setup_materials()
    hs.CTX["weather"] = 0.35 if not name.endswith("wreck") else 0.9
    objs = []
    for part, (pieces, ao) in KINDS[name]().items():
        # Occlusion is baked per part, away from the others.
        objs.append(hs.finish(pieces, part, ao_distance=ao))
        objs[-1].hide_render = False
    return objs


def preview(name, objs, out_dir):
    import bpy
    hs.preview_material()
    lib.setup_render(960, 640, samples=20)
    lib.world((0.42, 0.45, 0.5), 0.8)
    lib.light("SUN", (8, 10, 12), 3.0, (1.0, 0.9, 0.8))
    spots = PREVIEW.get(name, {})
    for o in list(objs):
        if o.name not in spots:
            continue
        for m in spots[o.name]:
            c = o.copy()
            c.matrix_world = m
            bpy.context.scene.collection.objects.link(c)
        o.hide_render = True
    views = {"front": (3.0, 3.6, 2.0), "rear": (-2.9, -3.6, 2.2), "side": (4.8, 0.1, 1.2), "eye": None}
    size = 1.0 if "crawler" not in name else 3.0
    for v, at in views.items():
        if at is None:
            if name != "scout":
                continue
            lib.camera((0, -0.1, 1.51), (0, 1.5, 0.95), lens=18)
        else:
            lib.camera(tuple(Vector(at) * size), (0, 0, 0.65 * size), lens=38)
        lib.render(os.path.join(out_dir, "%s_%s.png" % (name, v)))


def main():
    a = lib.args()
    only = [x for x in a.get("only", "").split(",") if x]
    out = a["out"] or os.path.join(os.path.dirname(__file__), "..", "..", "assets", "models", "vehicles")
    os.makedirs(out, exist_ok=True)
    for name in KINDS:
        if only and name not in only:
            continue
        objs = build(name)
        print("VEHICLE %s: %s" % (name, {o.name: hs.tri_count([o]) for o in objs}))
        lib.export_glb(os.path.join(out, name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
