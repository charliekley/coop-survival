"""Builds the vehicles (docs/design/VEHICLES.md) on top of hardsurface.py: worn ivory ceramic shells over
dark frames, orange working parts, recessed displays. Exported to assets/models/vehicles/<id>.glb.

    blender -b -P tools/blender/vehicles.py -- --out assets/models/vehicles [--renders DIR] [--only scout,scout_wreck,crawler,crawler_hulk]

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
import livery  # noqa: E402
from hardsurface import P, box, box_between, tube, ring, cable  # noqa: E402

import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402
from mathutils.geometry import tessellate_polygon  # noqa: E402

IVORY = hs.HULL
GREY = hs.HULL_GREY
DARK = hs.HULL_DARK
GUN = hs.GUNMETAL
ORANGE = hs.ORANGE
BLACK = hs.BLACK
TEAL = hs.TEAL_GLOW
AMBER = livery.AMBER
LAMP = (1.0, 0.95, 0.84)
TAIL = livery.RED
TYRE = livery.RUBBER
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
        parts.append(P(box((-0.17, -0.99, 0.985), (0.34, 0.44, 0.19), bev=0.03), paint(DARK, 0.05, 0.0), hs.PAINT_WORN))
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


# --- Mule, the crawler ----------------------------------------------------------------------------------
# Walk-in cabin: floor top at z = 1.0, inside half width 1.32, doorway at the back (-Y). Collision in
# game/vehicles/crawler.tscn follows these numbers.

MULE_WHEEL_R = 0.6
MULE_WHEEL_W = 0.5
MULE_AXLES = (2.35, 0.1, -2.15)
MULE_TRACK = 3.56
FLOOR = 1.0
REAR = -3.2
WALL_LOW = [(1.2, 0.86), (1.46, 1.08), (1.53, 1.45), (1.53, 1.92), (1.32, 1.92), (1.32, 0.99), (1.2, 0.99)]
WALL_TOP = [(1.5, 2.42), (1.42, 2.78), (1.2, 3.08), (0.98, 3.17), (0.98, 3.03), (1.14, 2.95), (1.28, 2.7), (1.32, 2.42)]
WALL_ALL = WALL_LOW[:4] + WALL_TOP[:4] + WALL_TOP[4:] + WALL_LOW[5:]


def prism(profile, y0, y1, side=1):
    """A closed XZ outline extruded from y0 to y1; side -1 mirrors it."""
    bm = bmesh.new()
    n = len(profile)
    # Cut into short lengths so that occlusion in a corner does not darken the whole wall.
    steps = max(1, round((y1 - y0) / 0.4))
    rows = [[bm.verts.new((x * side, y0 + (y1 - y0) * k / steps, z)) for x, z in profile] for k in range(steps + 1)]
    for a, b in zip(rows[:-1], rows[1:]):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    # The outlines are hollow on one side, so the ends are cut into triangles that stay inside them.
    for tri in tessellate_polygon([[Vector((x, z, 0.0)) for x, z in profile]]):
        for row in (rows[0], rows[-1]):
            bm.faces.new([row[i] for i in tri])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return hs.obj_from_bm(bm, "prism")


def grown(profile, by):
    """The outline pushed outwards on its outer side, for ribs and bands; the inner side stays inside the wall."""
    outer = profile[:8]
    return [(x + by, z + (by if z > 3.05 else 0.0)) for x, z in outer] + [(x + 0.06, z + (0.05 if z > 2.9 else 0.0)) for x, z in profile[8:]]


def screen(m, w, h, dead=False, rows=3):
    """A recessed display in the local XZ plane facing -Y."""
    parts = [P(box((0, 0.012, 0), (w + 0.05, 0.05, h + 0.05), bev=0.012, matrix=m), BLACK, hs.RUBBER),
             P(box((0, -0.012, 0), (w, 0.008, h), matrix=m), glow((0.04, 0.16, 0.17), 0.0 if dead else 0.35), hs.GLASSY)]
    for i in range(rows):
        k = (0.8, 0.45, 0.62, 0.3)[i % 4]
        parts.append(P(box((-w * 0.42 + w * 0.42 * k, -0.018, h * 0.3 - i * h * 0.6 / max(rows - 1, 1)), (w * 0.84 * k, 0.005, h * 0.09), matrix=m),
                       glow(TEAL if i != 1 else AMBER, 0.0 if dead else 0.5), hs.EMIT))
    return parts


def mule_seat(x, y, turn, dead=False):
    """A padded chair on a pedestal, cushion top at FLOOR + 0.45; turn 0 faces forward."""
    m = Matrix.Translation((x, y, FLOOR)) @ Matrix.Rotation(turn, 4, "Z")
    parts = [P(tube(m @ Vector((0, 0, 0)), m @ Vector((0, 0, 0.3)), 0.09, r2=0.07, verts=10), GUN, hs.METAL),
             P(box((0, 0, 0.02), (0.36, 0.4, 0.04), bev=0.01, matrix=m), GUN, hs.METAL),
             P(box((0, 0.02, 0.38), (0.48, 0.48, 0.14), bev=0.045, matrix=m), SEAT, hs.CLOTH),
             P(box((0, 0.05, 0.452), (0.4, 0.016, 0.012), matrix=m), ORANGE, hs.CLOTH)]
    b = m @ Matrix.Translation((0, -0.26, 0.76)) @ Matrix.Rotation(0.14, 4, "X")
    parts.append(P(box((0, 0, 0), (0.46, 0.1, 0.66), bev=0.04, matrix=b), SEAT, hs.CLOTH))
    parts.append(P(box((0, -0.05, -0.02), (0.4, 0.05, 0.56), bev=0.02, matrix=b), paint(IVORY, 0.05, 0.0), hs.PAINT_WORN))
    parts.append(P(box((0, 0.0, 0.42), (0.28, 0.09, 0.15), bev=0.035, matrix=b), SEAT, hs.CLOTH))
    for s in (-1, 1):
        parts.append(P(box((s * 0.12, 0.055, 0.0), (0.05, 0.012, 0.6), matrix=b), ORANGE, hs.CLOTH))
    return parts


def mule_body(wrecked=False):
    parts = []
    k = 0.75 if wrecked else 0.08
    shell = paint(IVORY, k, 1.5)
    inner = paint((0.66, 0.68, 0.67), k * 0.6, 0.0)
    trim = paint(ORANGE, k * 0.7, 1.2, 2.0)
    dark = paint(DARK, k * 0.7, 1.0)
    frame = hs.METAL
    lit = 0.0 if wrecked else 1.0
    # Chassis: a ladder frame with a keel tank and three axle boxes.
    parts.append(P(loft([section(-3.1, 0.6, 0.64, 0.86, 12), section(-2.9, 0.78, 0.55, 0.88, 12, 4.0), section(2.7, 0.78, 0.55, 0.88, 12, 4.0),
                         section(3.05, 0.55, 0.66, 0.86, 12)]), dark, hs.PAINT_WORN))
    for y in MULE_AXLES:
        parts.append(P(box((0, y, 0.66), (1.9, 0.34, 0.2), bev=0.04), GUN, frame))
        for s in (-1, 1):
            parts.append(P(tube((s * 0.98, y - 0.2, 0.98), (s * 1.3, y - 0.2, 0.62), 0.06, verts=9), trim))
            parts.append(P(tube((s * 0.94, y - 0.2, 1.03), (s * 1.36, y - 0.2, 0.55), 0.032, verts=7), GREY, frame))
    parts.append(P(box((0, -0.75, 0.94), (2.66, 4.9, 0.11)), dark, frame))
    # Floor: grip plates with an orange walk line.
    for i in range(9):
        parts.append(P(box((0, -2.82 + i * 0.52, FLOOR - 0.008), (1.18, 0.49, 0.02), bev=0.006), (0.3, 0.32, 0.33), frame))
        for x in (-0.36, 0, 0.36):
            parts.append(P(box((x, -2.82 + i * 0.52, FLOOR + 0.004), (0.26, 0.04, 0.008)), (0.42, 0.44, 0.45), frame))
    for s in (-1, 1):
        parts.append(P(box((s * 0.615, -0.75, FLOOR + 0.001), (0.03, 4.7, 0.012)), ORANGE, hs.PAINT))
        parts.append(P(box((s * 0.98, -0.75, FLOOR - 0.01), (0.7, 4.86, 0.02)), dark, frame))
    # Side walls: closed bays aft, a window band ahead, ribs over the joints.
    for s in (-1, 1):
        parts.append(P(prism(WALL_ALL, REAR, -0.95, s), shell))
        parts.append(P(prism(WALL_LOW, -0.95, 2.36, s), shell))
        parts.append(P(prism(WALL_TOP, -0.95, 1.7, s), shell))
        for y0, y1 in ((-1.05, -0.87), (0.62, 0.78), (1.58, 1.76), (-3.24, -3.06)):
            parts.append(P(prism(grown(WALL_ALL, 0.035), y0, y1, s), trim if y0 < -3 or (0 < y0 < 1) else dark, hs.PAINT_WORN))
        # Outside: equipment lockers, a stripe, a grab rail.
        for i, y in enumerate((-2.55, -1.75)):
            parts.append(P(box((s * 1.545, y, 1.62), (0.09, 0.66, 0.5), bev=0.025), paint(GREY, k, 1.4), hs.PAINT_WORN))
            parts.append(P(box((s * 1.595, y, 1.76), (0.02, 0.2, 0.04), bev=0.006), GUN, frame))
            parts.append(P(box((s * 1.592, y, 1.5), (0.014, 0.42, 0.05)), trim if i == 0 else GUN))
        parts.append(P(box((s * 1.51, -2.1, 2.2), (0.05, 1.7, 0.13), bev=0.01), trim))
        parts.append(P(cable([(s * 1.52, -0.75, 1.85), (s * 1.62, -0.7, 1.82), (s * 1.62, 1.35, 1.82), (s * 1.52, 1.4, 1.85)], 0.022, verts=6, steps=2), GUN, frame))
        # Inside skirting light and wall ribs.
        parts.append(P(box((s * 1.0, -0.6, 3.0), (0.07, 4.2, 0.03), bev=0.006), glow(LAMP, 0.55 * lit), hs.EMIT))
    # Roof with a raised spine.
    parts.append(P(box((0, -0.72, 3.1), (2.0, 5.0, 0.14)), shell))
    parts.append(P(box((0, -0.72, 3.025), (1.9, 4.9, 0.02)), inner, hs.PAINT_WORN))
    for y in (-2.4, -0.9, 0.65):
        parts.append(P(box((0, y, 3.0), (1.95, 0.09, 0.06), bev=0.012), GUN, frame))
    # Cab: rounded nose below, slanted screen above, brow over it.
    parts.append(P(loft([section(2.3, 1.5, 0.86, 1.82, 28, 5.0), section(2.5, 1.49, 0.86, 1.8, 28, 4.6), section(2.9, 1.36, 0.86, 1.7, 28, 4.0),
                         section(3.2, 1.12, 0.9, 1.54, 28, 3.4), section(3.36, 0.84, 0.98, 1.42, 28, 3.0)]), shell))
    parts.append(P(loft([section(2.52, 1.5, 0.85, 1.81, 28, 4.55), section(2.68, 1.45, 0.85, 1.775, 28, 4.3)], cap=False), trim))
    parts.append(P(loft([section(1.6, 1.0, 3.0, 3.2, 16, 3.4), section(2.05, 0.96, 2.98, 3.19, 16, 3.2), section(2.3, 0.86, 2.98, 3.12, 16, 3.0)]), shell))
    for s in (-1, 1):
        parts.append(P(box_between((s * 1.24, 2.74, 1.72), (s * 0.93, 2.16, 3.06), 0.1, 0.09, bev=0.02), dark, hs.PAINT_WORN))
        parts.append(P(box_between((s * 1.44, 1.7, 1.92), (s * 1.32, 2.66, 1.76), 0.07, 0.06), dark, hs.PAINT_WORN))
        parts.append(P(box_between((s * 1.34, 1.68, 2.5), (s * 0.98, 2.2, 3.05), 0.08, 0.08), dark, hs.PAINT_WORN))
    parts.append(P(box_between((0, 2.84, 1.7), (0, 2.2, 3.06), 0.045, 0.05), dark, hs.PAINT_WORN))
    # Face: four lamps, a grille, a winch and a hoop.
    for s in (-1, 1):
        for x, r in ((0.78, 0.17), (0.44, 0.115)):
            at = Vector((s * x, 3.25 if x > 0.6 else 3.34, 1.24))
            parts.append(P(tube(at - Vector((0, 0.12, 0)), at + Vector((0, 0.07, 0)), r, r2=r * 0.93, verts=18), GUN, frame))
            parts.append(P(ring(at + Vector((0, 0.075, 0)), r * 0.96, r * 0.7, 0.03, verts=18, axis=(0, 1, 0)), paint(IVORY, 0.05, 0.0)))
            parts.append(P(tube(at, at + Vector((0, 0.07, 0)), r * 0.72, verts=14), glow(LAMP, 0.75 * lit), hs.GLASSY))
        parts.append(P(box((s * 0.5, 3.2, 0.92), (0.16, 0.3, 0.14), bev=0.02), GUN, frame))
    for i in range(4):
        parts.append(P(box((0, 3.33, 1.1 + i * 0.07), (0.46, 0.09, 0.03)), BLACK, hs.RUBBER))
    parts.append(P(tube((-0.34, 3.34, 0.93), (0.34, 3.34, 0.93), 0.1, verts=12), (0.36, 0.37, 0.38), frame))
    parts.append(P(cable([(-1.2, 2.9, 0.92), (-0.95, 3.42, 0.94), (0, 3.56, 0.94), (0.95, 3.42, 0.94), (1.2, 2.9, 0.92)], 0.055, verts=8, steps=5), trim))
    # Fenders over the six wheels.
    for sx in (-1, 1):
        for i, y in enumerate(MULE_AXLES):
            if wrecked and sx > 0 and i == 0:
                continue
            parts.append(P(arc_plate(sx * MULE_TRACK * 0.5, y, MULE_WHEEL_R, 0.76, 0.52, 24, 156, 9, 0.03, 0.05), trim if i == 0 else shell))
            parts.append(P(box((sx * 1.42, y, 1.28), (0.2, 0.3, 0.08), bev=0.015), GUN, frame))
    # Rear wall around the doorway, the hatch frame, tail lights and a step.
    for s in (-1, 1):
        parts.append(P(box((s * 1.03, REAR + 0.06, 1.96), (0.76, 0.13, 1.96), bev=0.02), shell))
        parts.append(P(box((s * 0.66, REAR - 0.01, 2.0), (0.09, 0.2, 2.02), bev=0.02), trim))
        parts.append(P(box((s * 1.18, REAR - 0.02, 1.42), (0.14, 0.05, 0.32), bev=0.015), glow(TAIL, 0.4 * lit), hs.GLASSY))
        parts.append(P(box((s * 1.18, REAR - 0.02, 2.45), (0.2, 0.05, 0.1), bev=0.012), glow(LAMP, 0.4 * lit), hs.GLASSY))
        parts.append(P(tube((s * 0.6, REAR - 0.06, 0.98), (s * 0.74, REAR - 0.06, 0.98), 0.075, verts=10), GUN, frame))
    parts.append(P(box((0, REAR + 0.02, 3.0), (1.5, 0.2, 0.14), bev=0.02), trim))
    parts.append(P(box((0, REAR + 0.13, 2.94), (0.9, 0.03, 0.03)), glow(TEAL, 0.6 * lit), hs.EMIT))
    # Cockpit: dash with three displays, a yoke column and switch row.
    parts.append(P(box((0, 2.2, 1.5), (2.56, 0.3, 0.42), bev=0.05), dark, hs.PAINT_WORN))
    parts.append(P(box((0, 2.2, 1.79), (1.9, 0.22, 0.18), bev=0.05), paint(GUN, 0.05, 0.0), hs.RUBBER))
    for x, w in ((-0.56, 0.42), (0.02, 0.36), (0.6, 0.36)):
        parts += screen(Matrix.Translation((x, 2.075, 1.79)) @ Matrix.Rotation(-0.42, 4, "X"), w, 0.15, wrecked)
    for i in range(6):
        parts.append(P(box((0.26 + (i - 2.5) * 0.045 - 0.02, 2.045, 1.62), (0.026, 0.03, 0.04)), glow((AMBER, ORANGE, TEAL)[i % 3], 0.3 * lit), hs.EMIT))
    parts.append(P(box((0, 1.72, 1.16), (0.3, 0.5, 0.34), bev=0.04), dark, hs.PAINT_WORN))
    parts.append(P(tube((0, 1.6, 1.33), (0, 1.52, 1.52), 0.025, verts=8), GREY, frame))
    parts.append(P(box((0, 1.51, 1.54), (0.07, 0.07, 0.09), bev=0.02), ORANGE, hs.PAINT))
    if not wrecked:
        for x, y, t in ((-0.56, 1.3, 0.0), (0.56, 1.3, 0.0), (-0.98, -0.52, -math.pi * 0.5), (-0.98, 0.18, -math.pi * 0.5)):
            parts += mule_seat(x, y, t)
        # Bunk with a drawer, blanket, pillow, reading lamp and a net.
        parts.append(P(box((-0.97, -2.12, 1.2), (0.68, 1.94, 0.4), bev=0.02), inner, hs.PAINT_WORN))
        parts.append(P(box((-0.625, -2.12, 1.2), (0.02, 1.5, 0.22), bev=0.008), paint(GREY, 0.05, 0.0), hs.PAINT_WORN))
        parts.append(P(box((-0.61, -2.12, 1.26), (0.02, 0.3, 0.03)), ORANGE, hs.PAINT))
        parts.append(P(box((-0.97, -2.12, 1.45), (0.64, 1.88, 0.13), bev=0.045), (0.5, 0.54, 0.55), hs.CLOTH))
        parts.append(P(box((-0.97, -1.84, 1.5), (0.67, 1.26, 0.1), bev=0.04), (0.72, 0.34, 0.12), hs.CLOTH))
        parts.append(P(box((-0.97, -1.24, 1.512), (0.66, 0.16, 0.1), bev=0.04), (0.8, 0.78, 0.7), hs.CLOTH))
        parts.append(P(box((-0.97, -2.8, 1.56), (0.46, 0.3, 0.12), bev=0.05), (0.8, 0.8, 0.76), hs.CLOTH))
        parts.append(P(box((-1.1, -2.1, 2.72), (0.3, 1.7, 0.36), bev=0.03), inner, hs.PAINT_WORN))
        for i in range(3):
            parts.append(P(box((-0.945, -2.65 + i * 0.55, 2.72), (0.014, 0.46, 0.26), bev=0.005), paint(IVORY, 0.05, 0.0), hs.PAINT_WORN))
            parts.append(P(box((-0.932, -2.65 + i * 0.55, 2.64), (0.02, 0.14, 0.025)), ORANGE, hs.PAINT))
        parts.append(P(box((-1.22, -2.72, 2.3), (0.06, 0.2, 0.06), bev=0.015), glow(hs.WARM_LIGHT, 0.6), hs.EMIT))
        # Storage wall: two columns of drawers.
        parts.append(P(box((1.1, -2.2, 1.85), (0.42, 1.76, 1.7), bev=0.02), dark, hs.PAINT_WORN))
        for c in range(3):
            for r in range(4):
                if c == 1 and r == 2:
                    continue
                at = Vector((0.885, -2.78 + c * 0.58, 1.22 + r * 0.41))
                parts.append(P(box(at, (0.03, 0.54, 0.37), bev=0.012), trim if (c * 3 + r) % 7 == 1 else shell))
                parts.append(P(box(at + Vector((-0.02, 0, 0.1)), (0.025, 0.2, 0.035), bev=0.006), GUN, frame))
        parts += screen(Matrix.Translation((0.885, -2.2, 2.04)) @ Matrix.Rotation(-math.pi * 0.5, 4, "Z"), 0.4, 0.24)
        # Fabricator bench: print bed, gantry, hood.
        parts.append(P(box((1.02, -0.48, 1.36), (0.6, 1.12, 0.72), bev=0.03), shell))
        parts.append(P(box((0.74, -0.48, 1.3), (0.05, 0.9, 0.4), bev=0.015), dark, hs.PAINT_WORN))
        parts.append(P(box((0.98, -0.5, 1.735), (0.5, 0.62, 0.05), bev=0.01), BLACK, hs.RUBBER))
        parts.append(P(box((0.98, -0.5, 1.764), (0.4, 0.5, 0.01)), glow(TEAL, 0.35), hs.EMIT))
        for y in (-0.86, -0.14):
            parts.append(P(box((1.2, y, 2.05), (0.07, 0.07, 0.62)), GREY, frame))
        parts.append(P(box((1.2, -0.5, 2.36), (0.09, 0.8, 0.08), bev=0.01), trim))
        parts.append(P(tube((1.05, -0.5, 2.36), (1.05, -0.5, 2.2), 0.035, r2=0.012, verts=8), GUN, frame))
        parts.append(P(box((1.12, -0.5, 2.36), (0.16, 0.1, 0.1), bev=0.015), GUN, frame))
        parts += screen(Matrix.Translation((0.71, -0.48, 1.36)) @ Matrix.Rotation(-math.pi * 0.5, 4, "Z"), 0.5, 0.2)
        # Suit rack and an extinguisher in the gap by the right front seat.
        parts.append(P(box((1.2, 0.42, 1.75), (0.16, 0.34, 1.3), bev=0.03), dark, hs.PAINT_WORN))
        parts.append(P(tube((1.05, 0.42, 1.2), (1.05, 0.42, 1.72), 0.085, verts=12), (0.8, 0.2, 0.1), hs.PAINT))
        parts.append(P(tube((1.05, 0.42, 1.72), (1.05, 0.42, 1.8), 0.04, verts=8), GUN, frame))
    # Roof: solar deck, light bar, beacon, mast, spare case.
    for i in range(3):
        y = -2.45 + i * 1.12
        if wrecked and i == 1:
            continue
        parts.append(P(box((0, y, 3.235), (1.86, 1.04, 0.05), bev=0.012), GUN, frame))
        for gx in range(4):
            for gy in range(2):
                parts.append(P(box((-0.675 + gx * 0.45, y - 0.245 + gy * 0.49, 3.265), (0.42, 0.46, 0.012)), (0.06, 0.1, 0.22), hs.GLASSY))
    parts.append(P(box((0, 2.12, 3.25), (1.3, 0.12, 0.1), bev=0.03), GUN, frame))
    for i in range(5):
        parts.append(P(box((-0.5 + i * 0.25, 2.185, 3.25), (0.19, 0.02, 0.06), bev=0.006), glow(LAMP, 0.6 * lit), hs.GLASSY))
    parts.append(P(box((0.55, 1.3, 3.27), (0.6, 0.5, 0.22), bev=0.05), paint(GREY, k, 0.0), hs.PAINT_WORN))
    parts.append(P(tube((-0.62, 1.25, 3.18), (-0.62, 1.25, 3.3), 0.09, verts=12), GUN, frame))
    parts.append(P(tube((-0.62, 1.25, 3.3), (-0.62, 1.25, 3.42), 0.065, r2=0.05, verts=12), glow(ORANGE, 0.5 * lit), hs.EMIT))
    if not wrecked:
        parts.append(P(tube((-0.85, 0.95, 3.15), (-0.85, 0.85, 4.35), 0.014, r2=0.006, verts=5), GUN, frame))
        parts.append(P(ring((0.55, 1.3, 3.4), 0.2, 0.15, 0.03, verts=16), trim))
    return parts


def mule_glass():
    parts = []
    for s in (-1, 1):
        parts.append(P(box((s * 1.41, 0.3, 2.17), (0.02, 2.5, 0.52)), (0.5, 0.7, 0.75), hs.GLASSY))
        bm = bmesh.new()
        vs = [bm.verts.new(p) for p in ((s * 1.42, 1.74, 1.92), (s * 1.24, 2.7, 1.74), (s * 0.97, 2.18, 3.0), (s * 1.36, 1.74, 2.5))]
        bm.faces.new(vs)
        parts.append(P(hs.obj_from_bm(bm, "quarter"), (0.5, 0.7, 0.75), hs.GLASSY))
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in ((-1.22, 2.76, 1.7), (1.22, 2.76, 1.7), (0.93, 2.18, 3.04), (-0.93, 2.18, 3.04))]
    bm.faces.new(vs)
    parts.append(P(hs.obj_from_bm(bm, "front"), (0.5, 0.7, 0.75), hs.GLASSY))
    return parts


def mule_ramp():
    """The hatch: hinge at the origin, lying back along -Y when down; folded up it closes the doorway."""
    parts = [P(box((0, -0.98, -0.03), (1.2, 1.9, 0.07), bev=0.015), paint(IVORY, 0.1, 0.3)),
             P(box((0, -0.98, 0.012), (1.02, 1.8, 0.02)), (0.3, 0.32, 0.33), hs.METAL),
             P(box((0, -1.93, -0.03), (1.2, 0.07, 0.06), bev=0.015), ORANGE, hs.PAINT)]
    for i in range(9):
        parts.append(P(box((0, -0.16 - i * 0.2, 0.03), (0.94, 0.045, 0.022)), (0.45, 0.47, 0.48), hs.METAL))
    for s in (-1, 1):
        parts.append(P(box((s * 0.56, -0.98, 0.02), (0.05, 1.8, 0.05)), ORANGE, hs.PAINT))
        parts.append(P(tube((s * 0.2, -0.01, -0.02), (s * 0.55, -0.01, -0.02), 0.045, verts=8), GUN, hs.METAL))
    parts.append(P(box((0, -1.0, -0.075), (0.7, 0.5, 0.03), bev=0.01), paint(GREY, 0.1, 0.0), hs.PAINT_WORN))
    return parts


def crawler():
    return {"Body": (mule_body(), 0.4), "Glass": (mule_glass(), 0.05), "Ramp": (mule_ramp(), 0.2),
            "Wheel": (wheel(MULE_WHEEL_R, MULE_WHEEL_W, 12, 18), 0.15), "Arm": (arm(0.36), 0.1)}


def crawler_hulk():
    """A survey crawler left where it stopped: burnt, stripped, half its wheels gone."""
    parts = mule_body(True)
    for sx, i, lean in ((-1, 0, 0.35), (-1, 2, 0.0), (1, 1, -0.2)):
        m = Matrix.Translation((sx * MULE_TRACK * 0.5, MULE_AXLES[i], MULE_WHEEL_R)) @ Matrix.Rotation(lean, 4, "Z") \
            @ Matrix.Rotation(0.0 if sx > 0 else math.pi, 4, "Z")
        for p in wheel(MULE_WHEEL_R, MULE_WHEEL_W, 10, 14):
            p.data.transform(m)
            parts.append(p)
    rng = random.Random(9)
    for i in range(10):
        side = rng.choice((-1, 1))
        at = Vector((side * rng.uniform(1.9, 2.7), rng.uniform(-3.0, 3.4), 0.55))
        parts.append(P(box(at, (rng.uniform(0.2, 0.6), rng.uniform(0.2, 0.5), 0.03), rot=(rng.uniform(-.3, .3), rng.uniform(-.3, .3), rng.uniform(0, 3)), bev=0.008),
                       paint(IVORY, 0.7, 0.8)))
    parts.append(P(cable([(0.4, 0.4, 2.98), (0.45, 0.45, 2.3), (0.3, 0.2, 1.9)], 0.02, verts=5, steps=4), ORANGE, hs.RUBBER))
    # It has sunk to its axles.
    for p in parts:
        p.data.transform(Matrix.Translation((0, 0, -0.42)))
    return {"Model": (parts, 0.4)}


KINDS = {"scout": scout, "scout_wreck": scout_wreck, "crawler": crawler, "crawler_hulk": crawler_hulk}
## Preview placement of the moving parts: name -> list of matrices.
PREVIEW = {
    "scout": {
        "Bar": [Matrix.Translation((0, 0.36, 1.03))],
        "Wheel": [Matrix.Translation((sx * SCOUT_TRACK * 0.5, sy * SCOUT_BASE * 0.5, SCOUT_WHEEL_R)) @ Matrix.Rotation(0 if sx > 0 else math.pi, 4, "Z")
                  for sx in (-1, 1) for sy in (-1, 1)],
        "Arm": [Matrix.Translation((sx * 0.32, sy * SCOUT_BASE * 0.5, 0.46)) @ Matrix.Rotation(0 if sx > 0 else math.pi, 4, "Z")
                for sx in (-1, 1) for sy in (-1, 1)],
    },
    "crawler": {
        "Ramp": [Matrix.Translation((0, -3.28, 0.98)) @ Matrix.Rotation(0.52, 4, "X")],
        "Wheel": [Matrix.Translation((sx * MULE_TRACK * 0.5, y, MULE_WHEEL_R)) @ Matrix.Rotation(0 if sx > 0 else math.pi, 4, "Z")
                  for sx in (-1, 1) for y in MULE_AXLES],
        "Arm": [Matrix.Translation((sx * 1.12, y, 0.66)) @ Matrix.Rotation(0 if sx > 0 else math.pi, 4, "Z") for sx in (-1, 1) for y in MULE_AXLES],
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
    size = 1.0 if "crawler" not in name else 2.3
    for o in objs:
        if o.name == "Glass":
            o.hide_render = True
    for v, at in views.items():
        if at is None:
            if name != "scout":
                continue
            lib.camera((0, -0.1, 1.51), (0, 1.5, 0.95), lens=18)
        else:
            lib.camera(tuple(Vector(at) * size), (0, 0, 0.65 * size), lens=38)
        lib.render(os.path.join(out_dir, "%s_%s.png" % (name, v)))
    if name == "crawler":
        for v, eye, at in (("inside_front", (0.1, -2.9, 2.5), (0, 1.5, 1.7)), ("inside_back", (0.0, 1.2, 2.5), (0, -2.5, 1.6)), ("driver", (-0.56, 1.3, 2.21), (-0.5, 4, 1.75))):
            lib.light("POINT", (0, 0, 2.8), 60.0, (1.0, 0.9, 0.8))
            lib.camera(eye, at, lens=17)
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
