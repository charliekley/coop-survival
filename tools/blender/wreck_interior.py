"""Builds the connected interior inside the Meridian's crash-site hull section and exports
assets/models/props/wreck_interior.glb.

Run headless (Blender 4.x):
    blender -b -P tools/blender/wreck_interior.py -- --out assets/models/props

Same attributes as pod.py (hardsurface.py, prop.gdshader). Everything below is written in the game's
frame (metres): X = towards the tear in the hull, Y up, Z along the hull from its narrow end; the origin
is on the deck. `WreckInterior` (game/environment/wreck_interior.gd) places it and mirrors the numbers in
the LAYOUT block for its interactables, lights and tests.

Plan (X across, Z down the page):

        -2.9            1.1      2.8   4.2
    1.0  +----------------+--debris--+
         |  suit stores  [hatch]     |        hatch: needs a power cell, or a drill
    3.4  +----------------+          |
         |  galley        open     airlock --> ramp (torn off)
    7.1  +----------------+          |
         |  crew quarters door       |
    11.6 +----------------+--open----+ --> ramp

Objects: "Shell" (structure), "Fittings", "Hatch" (the sealed stores hatch, closed), "Cell" (the power
cell in the emergency lamp), "DoorQuarters" / "DoorGalley" / "DoorStores" (locker doors that swing open
once searched, origin on the hinge). "Fittings" is the furniture, split from "Shell" so it can stop drawing at a
distance. The solid boxes go to game/environment/wreck_solids.gd (box shapes push a body out; a mesh cannot).
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import hardsurface as hs  # noqa: E402
import livery  # noqa: E402
from hardsurface import P, box, box_between, tube, cable, lerp3  # noqa: E402

from mathutils import Vector  # noqa: E402

# --- LAYOUT (mirrored in wreck_interior.gd) --------------------------------------------------------
X0, XD, X1 = -2.9, 1.1, 2.8          # outer wall, room / corridor divider, corridor outer wall
Z0, ZA, ZB, Z1 = 1.0, 3.4, 7.1, 11.6  # near end, stores | galley, galley | quarters, far end
CEIL = 2.45
WALL = 0.1
HATCH = (1.5, 2.6)                    # z range of the stores hatch in the divider
GALLEY_GAP = (4.2, 6.1)
QUARTERS_DOOR = (7.9, 9.0)
AIRLOCK = (4.45, 5.85)                # z range of the airlock opening in the corridor's outer wall
AIRLOCK_X = 4.2                       # its torn outer edge
DOOR_H = 2.12
RAMP_RUN = 1.5                        # ramps drop RAMP_DROP over this length, their toes in the soil
RAMP_DROP = 0.5
# ---------------------------------------------------------------------------------------------------

SOLIDS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../game/environment/wreck_solids.gd")
IVORY = livery.CERAMIC
LOWER = livery.CERAMIC_SHADE
DECK = livery.STEEL
FOAM = (0.46, 0.40, 0.31)
BLANKETS = ((0.30, 0.42, 0.50), (0.52, 0.30, 0.18), (0.36, 0.44, 0.34), (0.45, 0.42, 0.50))
random.seed(41)
parts = []
solids = []


def b(p):
    """Game (x, y, z) -> Blender."""
    return Vector((p[0], -p[2], p[1]))


def bx(x0, x1, y0, y1, z0, z1, color, rm=hs.PAINT_WORN, bev=0.0, solid=False, rot=(0, 0, 0)):
    """Box from game-space ranges; rot = game Euler (x, y, z). solid adds it to the collision."""
    c = b(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
    size = (abs(x1 - x0), abs(z1 - z0), abs(y1 - y0))
    r = (rot[0], -rot[2], rot[1])
    parts.append(P(box(c, size, rot=r, bev=bev), color, rm))
    if solid:
        solids.append(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2, abs(x1 - x0), abs(y1 - y0), abs(z1 - z0), *rot))


def block(x0, x1, y0, y1, z0, z1):
    solids.append(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2, x1 - x0, y1 - y0, z1 - z0, 0, 0, 0))


def tb(a, c, r, color, rm=hs.METAL, verts=8, r2=None):
    parts.append(P(tube(b(a), b(c), r, verts=verts, r2=r2), color, rm))


def wire(points, r, color=hs.BLACK, sag=0.0, verts=5):
    parts.append(P(cable([b(p) for p in points], r, verts=verts, sag=sag, steps=5), color, hs.RUBBER))


def glow(x0, x1, y0, y1, z0, z1, color, k=0.8):
    c = b(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
    parts.append(P(box(c, (x1 - x0, z1 - z0, y1 - y0)), lambda co, n: (*color, k), hs.EMIT))


def scuffed(base, seed=0.0, low=0.5):
    """Paint worn grey-brown towards the deck, with a few long scrapes."""
    from mathutils import noise

    def fn(co, n):
        c = lerp3(base, hs.SOOT, max(0.0, 0.35 - co.z) * low)
        m = noise.noise(Vector((co.x * 0.8 + seed, co.y * 0.8, co.z * 0.6)))
        c = lerp3(c, hs.HULL_DARK, max(0.0, m) * 0.35)
        return (*c, 0.0)
    return fn


# --- structure ---------------------------------------------------------------------------------------

def split(a, c, longest=1.05):
    n = max(1, int(math.ceil((c - a) / longest - 1e-6)))
    return [(a + (c - a) * i / n, a + (c - a) * (i + 1) / n) for i in range(n)]


def wall(axis, at, a, c, openings=(), inside=(-1, 1), outside=0):
    """A panelled wall. axis "z": runs along Z at x = `at`; axis "x": along X at z = `at`.
    openings = [(from, to, height)]. inside = the sides (-1 / 1 on the other axis) that get cabin
    panels; outside = the side that shows bare structure to the weather."""
    def put(u0, u1, y0, y1, d0, d1, *args, **kw):
        if axis == "z":
            bx(at + d0, at + d1, y0, y1, u0, u1, *args, **kw)
        else:
            bx(u0, u1, y0, y1, at + d0, at + d1, *args, **kw)

    spans = []
    u = a
    for o0, o1, h in sorted(openings):
        if o0 > u:
            spans.append((u, o0, 0.0))
        spans.append((o0, o1, h))
        u = o1
    if u < c:
        spans.append((u, c, 0.0))
    half = WALL / 2
    for s0, s1, y0 in spans:
        put(s0, s1, y0, CEIL, -half + 0.012, half - 0.012, hs.GUNMETAL, hs.PAINT_WORN, solid=True)
        for p0, p1 in split(s0, s1):
            for side in inside:
                d = sorted((side * (half - 0.012), side * half))
                if y0 < 1.0:
                    put(p0 + 0.012, p1 - 0.012, 1.02, 2.2, *d, scuffed(IVORY, p0), hs.PAINT, bev=0.006)
                    put(p0 + 0.012, p1 - 0.012, 0.14, 0.94, *d, scuffed(LOWER, p1), hs.PAINT_WORN, bev=0.006)
                    put(p0, p1, 0.955, 1.005, *sorted((side * (half - 0.012), side * (half + 0.006))), hs.ORANGE, hs.PAINT)
                put(p0 + 0.012, p1 - 0.012, max(2.23, y0 + 0.02), CEIL - 0.02, *d, scuffed(LOWER, p0 + 3), hs.PAINT_WORN)
        for side in inside:
            if y0 < 1.0:
                put(s0, s1, 0.0, 0.11, *sorted((side * (half - 0.02), side * (half + 0.02))), hs.BLACK, hs.RUBBER)
        if outside and y0 < 1.0:
            for r0, r1 in split(s0, s1, 0.75):
                d = sorted((outside * half * 0.7, outside * (half + 0.03)))
                # Skin panels where they held, quilted insulation where they tore off with the hull.
                if random.random() < 0.6:
                    seam = random.choice((0.9, 1.3, 1.6))
                    put(r0 + 0.04, r1 - 0.04, 0.05, seam - 0.015, *d, scuffed(hs.HULL_GREY if random.random() < 0.4 else IVORY, r0, 0.9), hs.PAINT_WORN, bev=0.012)
                    put(r0 + 0.04, r1 - 0.04, seam + 0.015, 2.35, *d, scuffed(IVORY, r1), hs.PAINT_WORN, bev=0.012)
                else:
                    for q in range(4):
                        put(r0 + 0.03, r1 - 0.03, 0.05 + q * 0.575, 0.6 + q * 0.575, *d, FOAM, hs.CLOTH, bev=0.025)
                put(r1 - 0.03, r1 + 0.03, 0.0, CEIL, *sorted((outside * half * 0.7, outside * (half + 0.08))), hs.HULL_DARK, hs.METAL)
    for o0, o1, h in openings:   # frames, proud of the wall on both sides, never narrowing the opening
        d = (-half - 0.035, half + 0.035)
        for e0, e1 in ((o0 - 0.1, o0), (o1, o1 + 0.1)):
            put(e0, e1, 0.0, h + 0.1, *d, hs.HULL_GREY, hs.PAINT_WORN, bev=0.012)
            put(e0 + 0.03, e1 - 0.03, 1.25, 1.55, -half - 0.042, half + 0.042, hs.ORANGE, hs.PAINT)
        put(o0 - 0.1, o1 + 0.1, h, h + 0.1, *d, hs.HULL_GREY, hs.PAINT_WORN, bev=0.012)


def deck_and_roof():
    # One slab under everything, one over it. The slab reaches into the soil so no gap shows below.
    bx(X0 - 0.05, X1 + 0.05, -0.5, -0.02, Z0 - 0.05, Z1, hs.GUNMETAL, hs.METAL)
    block(X0 - 0.05, X1 + 0.05, -0.5, 0.0, Z0 - 0.05, Z1)
    bx(X1, AIRLOCK_X, -0.5, -0.02, AIRLOCK[0] - 0.15, AIRLOCK[1] + 0.15, hs.GUNMETAL, hs.METAL)
    block(X1, AIRLOCK_X, -0.5, 0.0, AIRLOCK[0] - 0.15, AIRLOCK[1] + 0.15)
    rooms = [(X0, XD, Z0, ZA), (X0, XD, ZA, ZB), (X0, XD, ZB, Z1), (XD, X1, Z0, Z1),
             (X1, AIRLOCK_X, AIRLOCK[0] - 0.1, AIRLOCK[1] + 0.1)]
    for i, (x0, x1, z0, z1) in enumerate(rooms):
        for p0, p1 in split(x0, x1, 1.02):
            for q0, q1 in split(z0, z1, 1.25):
                tint = lerp3(DECK, hs.HULL_DARK, random.random() * 0.6)
                bx(p0 + 0.008, p1 - 0.008, -0.03, 0.0, q0 + 0.008, q1 - 0.008, tint, (0.7, 0.3))
    # Anti-slip strips and a guide line down the corridor.
    for z0, z1 in split(Z0 + 0.6, Z1 - 0.1, 0.8):
        bx(1.24, 1.30, 0.0, 0.004, z0 + 0.05, z1 - 0.05, hs.ORANGE, hs.PAINT_WORN)
        bx(1.55, 2.4, 0.0, 0.006, (z0 + z1) / 2 - 0.03, (z0 + z1) / 2 + 0.03, hs.BLACK, hs.RUBBER)
    bx(X0 - 0.05, X1 + 0.05, CEIL + 0.02, CEIL + 0.12, Z0 - 0.05, Z1, hs.HULL_DARK, hs.PAINT_WORN)
    block(X0 - 0.05, X1 + 0.05, CEIL, CEIL + 0.12, Z0 - 0.05, Z1)
    missing = {(3, 1), (3, 6), (1, 2), (2, 4)}
    for i, (x0, x1, z0, z1) in enumerate(rooms[:4]):
        k = 0
        for p0, p1 in split(x0, x1, 1.4):
            for q0, q1 in split(z0, z1, 1.3):
                k += 1
                if (i, k) in missing:    # a fallen ceiling panel: dark plenum and hanging looms
                    cx, cz = (p0 + p1) / 2, (q0 + q1) / 2
                    bx(p0 + 0.06, p1 - 0.06, CEIL + 0.0, CEIL + 0.03, q0 + 0.06, q1 - 0.06, hs.BLACK, hs.METAL)
                    wire([(cx - 0.3, CEIL, cz - 0.3), (cx - 0.1, CEIL - 0.22, cz), (cx + 0.2, CEIL, cz + 0.35)], 0.022)
                    wire([(cx, CEIL, cz + 0.2), (cx + 0.05, CEIL - 0.3, cz + 0.12), (cx + 0.02, CEIL - 0.42, cz + 0.14)], 0.014,
                         hs.ORANGE)
                    continue
                bx(p0 + 0.015, p1 - 0.015, CEIL - 0.02, CEIL + 0.02, q0 + 0.015, q1 - 0.015, scuffed((0.6, 0.61, 0.6), k), hs.PAINT)
    # Conduit and ribs on top: the tear in the hull looks down on the roof.
    for x in (-1.9, -1.72, 2.2):
        tb((x, CEIL + 0.17, Z0), (x, CEIL + 0.17, Z1 + 0.1 * (x > 0)), 0.05, hs.HULL_GREY if x < 0 else hs.COPPER)
    for z0, _ in split(Z0, Z1, 1.4):
        bx(X0 - 0.08, X1 + 0.08, CEIL + 0.1, CEIL + 0.2, z0, z0 + 0.09, hs.HULL_DARK, hs.METAL)


def shell_walls():
    wall("z", X0, Z0, Z1, inside=(1,), outside=-1)
    wall("z", X1, Z0, Z1, [(AIRLOCK[0], AIRLOCK[1], DOOR_H)], inside=(-1,), outside=1)
    wall("z", XD, Z0, Z1, [(HATCH[0], HATCH[1], DOOR_H), (GALLEY_GAP[0], GALLEY_GAP[1], DOOR_H),
                           (QUARTERS_DOOR[0], QUARTERS_DOOR[1], DOOR_H)])
    wall("x", Z0, X0, X1, inside=(1,), outside=-1)
    wall("x", ZA, X0, XD)
    wall("x", ZB, X0, XD)
    wall("x", Z1, X0, XD, inside=(-1,), outside=1)
    # The corridor's far end is simply gone: a bent collar of torn sheet round the hole.
    torn_edge([((X1 - 0.02, y, Z1), (0.0, 0.0)) for y in (0.35, 0.95, 1.55, 2.1)], "z")
    torn_edge([((x, CEIL + 0.02, Z1), (0.0, 1.0)) for x in (1.35, 1.85, 2.4)], "top")


def torn_edge(spots, kind):
    for (x, y, z), _ in spots:
        w = random.uniform(0.3, 0.55)
        ln = random.uniform(0.18, 0.42)
        lean = random.uniform(0.15, 0.6)
        col = scuffed(hs.HULL if random.random() < 0.5 else hs.HULL_GREY, x + z)
        if kind == "z":          # sticks out along +Z, curling away from the opening (+X)
            bx(x + 0.02, x + 0.05, y - w / 2, y + w / 2, z - 0.04, z + ln, col, hs.PAINT_WORN, rot=(random.uniform(-0.3, 0.3), lean, 0))
        elif kind == "top":      # curls up
            bx(x - w / 2, x + w / 2, y + 0.02, y + 0.05, z - 0.04, z + ln, col, hs.PAINT_WORN, rot=(-lean, 0, random.uniform(-0.2, 0.2)))
        elif kind == "x_top":
            bx(x - 0.04, x + ln, y + 0.02, y + 0.05, z - w / 2, z + w / 2, col, hs.PAINT_WORN, rot=(random.uniform(-0.2, 0.2), 0, lean))
        elif kind == "x_side":   # +X, curling to the side given by y sign convention in spots
            s = 1 if z > (AIRLOCK[0] + AIRLOCK[1]) / 2 else -1
            bx(x - 0.04, x + ln, y - w / 2, y + w / 2, z - 0.015, z + 0.015, col, hs.PAINT_WORN, rot=(0, -s * lean, random.uniform(-0.3, 0.3)))


def airlock():
    a, c = AIRLOCK
    for z, s in ((a - 0.1, -1), (c + 0.1, 1)):
        lo, hi = sorted((z, z + s * WALL))
        bx(X1 + 0.05, AIRLOCK_X, 0.0, 2.3, lo, hi, hs.GUNMETAL, hs.PAINT_WORN, solid=True)
        face = z - s * 0.008
        bx(X1 + 0.1, AIRLOCK_X - 0.15, 0.12, 0.95, *sorted((face, z)), scuffed(LOWER, z), hs.PAINT_WORN, bev=0.004)
        bx(X1 + 0.1, AIRLOCK_X - 0.08, 1.0, 2.2, *sorted((face, z)), scuffed(IVORY, z), hs.PAINT, bev=0.004)
        for i in range(5):       # hazard bars by the outer door track
            bx(AIRLOCK_X - 0.12, AIRLOCK_X - 0.03, 0.2 + i * 0.4, 0.4 + i * 0.4, *sorted((z - s * 0.012, z)),
               hs.ORANGE if i % 2 == 0 else hs.BLACK, hs.PAINT)
        outer = z + s * WALL
        for r in (X1 + 0.45, X1 + 1.0):
            bx(r, r + 0.07, 0.0, 2.35, *sorted((outer, outer + s * 0.07)), hs.HULL_DARK, hs.METAL)
    bx(X1, AIRLOCK_X, 2.3, 2.42, a - 0.2, c + 0.2, hs.HULL_DARK, hs.PAINT_WORN, solid=True)
    bx(X1 + 0.08, AIRLOCK_X - 0.1, 2.27, 2.3, a - 0.06, c + 0.06, scuffed(IVORY, 3.0), hs.PAINT)
    torn_edge([((AIRLOCK_X, 2.36, z), (0, 0)) for z in (4.6, 5.1, 5.65)], "x_top")
    torn_edge([((AIRLOCK_X, y, z), (0, 0)) for z in (a - 0.15, c + 0.15) for y in (0.5, 1.15, 1.85)], "x_side")
    # Inner door, jammed inside its pocket; only its edge shows. The outer one lies in the dirt.
    bx(X1 - 0.02, X1 + 0.02, 0.0, DOOR_H, c - 0.02, c + 0.0, hs.HULL_DARK, hs.METAL)
    m = (AIRLOCK_X + 1.15, -0.1, c + 1.35)
    bx(m[0] - 0.62, m[0] + 0.62, m[1] - 0.04, m[1] + 0.05, m[2] - 0.95, m[2] + 0.95, scuffed(hs.HULL, 9.0), hs.PAINT_WORN, bev=0.02,
       rot=(0.05, 0.5, 0.04))
    # Suit bench and a dead status panel.
    glow(3.2, 3.55, 1.42, 1.6, a - 0.1, a - 0.085, (0.55, 0.16, 0.10), 0.35)
    bx(3.12, 3.62, 1.3, 1.66, a - 0.1, a - 0.092, hs.BLACK, hs.GLASSY)


def ramps():
    ang = math.atan2(RAMP_DROP, RAMP_RUN)
    ln = math.hypot(RAMP_RUN, RAMP_DROP)
    # (centre x, centre z, along) -- top edges meet the deck
    for kind in ("x", "z"):
        t = 0.08
        if kind == "x":
            cx = AIRLOCK_X + RAMP_RUN / 2 - math.sin(ang) * t / 2
            cy = -RAMP_DROP / 2 - math.cos(ang) * t / 2
            cz = (AIRLOCK[0] + AIRLOCK[1]) / 2
            w = AIRLOCK[1] - AIRLOCK[0] + 0.2
            bx(cx - ln / 2, cx + ln / 2, cy - t / 2, cy + t / 2, cz - w / 2, cz + w / 2, scuffed(hs.HULL_GREY, 5.0), hs.METAL,
               solid=True, rot=(0, 0, -ang))
            for i in range(6):
                f = (i + 0.5) / 6
                bx(AIRLOCK_X + RAMP_RUN * f - 0.02, AIRLOCK_X + RAMP_RUN * f + 0.02, -RAMP_DROP * f - 0.005, -RAMP_DROP * f + 0.012,
                   cz - w / 2 + 0.08, cz + w / 2 - 0.08, hs.BLACK, hs.RUBBER, rot=(0, 0, -ang))
        else:
            cx = (XD + 0.05 + X1) / 2
            w = X1 - XD - 0.1
            cz = Z1 + RAMP_RUN / 2 - math.sin(ang) * t / 2
            cy = -RAMP_DROP / 2 - math.cos(ang) * t / 2
            bx(cx - w / 2, cx + w / 2, cy - t / 2, cy + t / 2, cz - ln / 2, cz + ln / 2, scuffed(hs.HULL_GREY, 7.0), hs.METAL,
               solid=True, rot=(ang, 0, 0))


def corridor():
    # Dead ceiling strips; one of them still holds a charge.
    for i, z in enumerate((2.2, 4.9, 7.6, 10.3)):
        bx(1.78, 2.12, CEIL - 0.05, CEIL - 0.015, z - 0.42, z + 0.42, hs.GUNMETAL, hs.METAL)
        if i == 1:
            glow(1.83, 2.07, CEIL - 0.056, CEIL - 0.045, z - 0.36, z + 0.36, hs.WARM_LIGHT, 0.55)
        else:
            bx(1.83, 2.07, CEIL - 0.056, CEIL - 0.045, z - 0.36, z + 0.36, (0.55, 0.56, 0.54), hs.GLASSY)
    # Handrail on the outer wall, bent where something heavy slid into it.
    wire([(2.68, 0.98, 6.3), (2.68, 0.98, 7.4), (2.6, 0.86, 8.1), (2.68, 0.98, 8.8), (2.68, 0.98, 11.2)], 0.022, hs.HULL_GREY, verts=7)
    for z in (6.4, 7.4, 8.9, 10.1, 11.1):
        tb((2.75, 0.98, z), (2.68, 0.98, z), 0.014, hs.GUNMETAL)
    # Collapsed near end: ceiling beams and plates down across the passage.
    block(XD + 0.05, X1 - 0.05, 0.0, CEIL, Z0 + 0.05, 1.42)
    for i in range(7):
        x = XD + 0.2 + random.random() * 1.3
        y = 0.12 + i * 0.3
        bx(x - 0.55, x + 0.35, y - 0.03, y + 0.03, 1.08, 1.4, scuffed(random.choice((IVORY, hs.HULL_GREY, hs.HULL_DARK)), i), hs.PAINT_WORN,
           rot=(random.uniform(-0.3, 0.3), random.uniform(-0.2, 0.2), random.uniform(-0.6, 0.6)))
    tb((1.25, 0.05, 1.3), (2.6, 2.3, 1.2), 0.055, hs.HULL_DARK)
    tb((2.65, 0.1, 1.34), (1.5, 2.2, 1.12), 0.045, hs.COPPER)
    # Kit bags that slid the length of the corridor and stopped against the wreckage.
    parts.append(P(hs.blob(b((2.35, 0.16, 1.62)), (0.26, 0.19, 0.16), segments=12, rings=7), (0.30, 0.34, 0.26), hs.CLOTH))
    parts.append(P(hs.blob(b((1.95, 0.11, 1.6)), (0.2, 0.15, 0.11), segments=12, rings=7), (0.44, 0.30, 0.2), hs.CLOTH))
    # Socket panel for the stores hatch (WreckInterior.SOCKET_POS is its face centre).
    x = XD + 0.05
    bx(x, x + 0.06, 1.0, 1.52, 2.86, 3.24, hs.GUNMETAL, hs.METAL, bev=0.012)
    bx(x + 0.055, x + 0.075, 1.06, 1.3, 2.93, 3.17, hs.BLACK, hs.METAL)
    tb((x + 0.03, 1.18, 3.05), (x + 0.085, 1.18, 3.05), 0.075, hs.HULL_DARK, verts=12)
    tb((x + 0.07, 1.18, 3.05), (x + 0.09, 1.18, 3.05), 0.05, hs.BLACK, verts=12)
    bx(x + 0.055, x + 0.07, 1.4, 1.46, 2.92, 3.18, hs.ORANGE, hs.PAINT)
    wire([(x + 0.03, 1.5, 3.05), (x + 0.05, 1.9, 3.0), (x + 0.04, 2.27, 2.7)], 0.016, hs.ORANGE)


# --- fittings ----------------------------------------------------------------------------------------

def stack_bunk(x0, z0, along_z, made):
    """Two berths, 0.85 x 2.0, on posts against a wall. made = (lower, upper): False = slept in and left."""
    w, ln = 0.85, 2.0
    def q(u0, u1, y0, y1, v0, v1, *args, **kw):     # u across the bunk, v along it
        if along_z:
            bx(x0 + u0, x0 + u1, y0, y1, z0 + v0, z0 + v1, *args, **kw)
        else:
            bx(x0 + v0, x0 + v1, y0, y1, z0 - u1, z0 - u0, *args, **kw)
    for u in (0.03, w - 0.05):
        for v in (0.0, ln - 0.06):
            q(u, u + 0.05, 0.0, 1.75, v, v + 0.06, hs.HULL_DARK, hs.METAL)
    for tier, y in enumerate((0.42, 1.36)):
        q(0.0, w, y - 0.1, y, 0.0, ln, hs.HULL_GREY, hs.PAINT_WORN, bev=0.012)
        q(0.04, w - 0.04, y, y + 0.11, 0.06, ln - 0.06, (0.70, 0.69, 0.64), hs.CLOTH, bev=0.03)
        col = random.choice(BLANKETS)
        if made[tier]:
            q(0.02, w - 0.02, y + 0.06, y + 0.135, 0.06, ln - 0.62, col, hs.CLOTH, bev=0.02)
            q(0.02, w - 0.02, y + 0.12, y + 0.142, ln - 0.75, ln - 0.62, (0.85, 0.84, 0.79), hs.CLOTH)
            q(0.15, w - 0.15, y + 0.1, y + 0.19, ln - 0.5, ln - 0.14, (0.86, 0.85, 0.80), hs.CLOTH, bev=0.04)
        else:                                       # thrown back, hanging over the edge
            q(0.1, w + 0.015, y + 0.08, y + 0.16, 0.1, 0.75, col, hs.CLOTH, bev=0.03, rot=(0.05, 0.25, 0.03))
            q(w - 0.03, w + 0.02, y - 0.26, y + 0.13, 0.22, 0.66, col, hs.CLOTH, bev=0.012)
            q(0.22, w - 0.1, y + 0.1, y + 0.18, ln - 0.55, ln - 0.2, (0.86, 0.85, 0.80), hs.CLOTH, bev=0.04, rot=(0, 0.5, 0))
            for v in (0.95, 1.3):                   # restraint straps, cut
                q(0.0, w * 0.55, y + 0.11, y + 0.118, v, v + 0.06, hs.ORANGE, hs.CLOTH)
                q(w + 0.0, w + 0.008, y - 0.3, y - 0.02, v, v + 0.06, hs.ORANGE, hs.CLOTH)
        q(w - 0.035, w, y, y + 0.16, ln - 0.7, ln - 0.06, hs.HULL_GREY, hs.PAINT_WORN)
    for i in range(3):                              # rungs
        q(w - 0.03, w, 0.7 + i * 0.25, 0.73 + i * 0.25, 0.06, 0.5, hs.GUNMETAL, hs.METAL)
    q(w - 0.03, w, 0.42, 1.36, 0.47, 0.51, hs.GUNMETAL, hs.METAL)
    if along_z:
        block(x0, x0 + w, 0.0, 1.55, z0, z0 + ln)
    else:
        block(x0, x0 + ln, 0.0, 1.55, z0 - w, z0)


def locker_row(x0, z_wall, count, face, searched):
    """Tall lockers with their backs to the wall at z_wall, facing `face` (+1 = +Z). Door `searched` is left
    out of the shell (it is its own object). Returns that door's hinge."""
    w, d, h = 0.5, 0.45, 1.95
    hinge = None
    block(x0, x0 + w * count, 0.0, h, *sorted((z_wall, z_wall + face * d)))
    for i in range(count):
        x = x0 + i * w
        def f(u0, u1, y0, y1, v0, v1, *args, **kw):
            bx(x + u0, x + u1, y0, y1, *sorted((z_wall + face * v0, z_wall + face * v1)), *args, **kw)
        side = scuffed(hs.HULL_GREY, i)
        f(0.0, 0.02, 0.0, h, 0, d, side)
        f(w - 0.02, w, 0.0, h, 0, d, side)
        f(0.02, w - 0.02, 0.0, h, 0, 0.03, hs.HULL_DARK)
        for y in (0.06, 0.45, 1.5, h):
            f(0.02, w - 0.02, y - 0.02, y, 0.02, d - 0.01, side)
        f(0.0, w, 0.0, 0.05, 0.0, d - 0.03, hs.BLACK, hs.METAL)
        # A coat, boots and folded things so an open one reads as someone's.
        f(0.12, w - 0.12, 0.78, 1.4, 0.1, 0.3, random.choice(BLANKETS), hs.CLOTH, bev=0.04)
        f(0.1, 0.22, 0.06, 0.24, 0.14, 0.38, hs.BLACK, hs.RUBBER, bev=0.02)
        f(0.27, 0.39, 0.06, 0.24, 0.12, 0.36, hs.BLACK, hs.RUBBER, bev=0.02)
        f(0.08, w - 0.1, 1.5, 1.62, 0.08, 0.36, (0.8, 0.78, 0.7), hs.CLOTH, bev=0.03)
        if i == searched:
            hinge = (x + 0.01, 0.0, z_wall + face * d)
            continue
        parts.extend(locker_door((x + 0.01, 0.0, z_wall + face * d), face, w, h, ajar=0.35 if i == 0 else 0.0))
    return hinge


def locker_door(hinge, face, w, h, ajar=0.0):
    """Door leaf hanging from `hinge` along +X; returned as painted parts."""
    out = []
    saved = parts[:]
    del parts[:]
    x, _, z = hinge
    bx(x, x + w - 0.02, 0.05, h - 0.02, *sorted((z, z + face * 0.025)), scuffed(IVORY, x), hs.PAINT, bev=0.006)
    for i in range(5):
        bx(x + 0.1, x + w - 0.12, h - 0.35 + i * 0.045, h - 0.332 + i * 0.045, *sorted((z + face * 0.024, z + face * 0.03)), hs.BLACK, hs.METAL)
    bx(x + w - 0.09, x + w - 0.06, 0.95, 1.15, *sorted((z + face * 0.02, z + face * 0.055)), hs.GUNMETAL, hs.METAL, bev=0.006)
    bx(x + 0.08, x + 0.26, 1.42, 1.5, *sorted((z + face * 0.024, z + face * 0.03)), hs.ORANGE, hs.PAINT)
    out = parts[:]
    del parts[:]
    parts.extend(saved)
    if ajar:
        from mathutils import Matrix
        p = b(hinge)
        m = Matrix.Translation(p) @ Matrix.Rotation(-face * ajar, 4, "Z") @ Matrix.Translation(-p)
        for o in out:
            o.data.transform(m)
    return out


def quarters():
    stack_bunk(X0 + 0.07, ZB + 0.2, True, (False, True))
    stack_bunk(X0 + 1.0, Z1 - 0.07, False, (False, False))
    hinge = locker_row(-1.55, ZB + 0.05, 3, 1, 1)
    # Emergency lamp on the divider: a bracket round the power cell (its own object, "Cell").
    x = XD - 0.05
    bx(x - 0.05, x, 1.42, 1.86, 9.78, 10.02, hs.GUNMETAL, hs.METAL, bev=0.012)
    for y in (1.45, 1.8):
        bx(x - 0.14, x - 0.04, y, y + 0.03, 9.82, 9.98, hs.HULL_DARK, hs.METAL)
    bx(x - 0.055, x - 0.048, 1.88, 1.95, 9.8, 10.0, hs.ORANGE, hs.PAINT)
    # A fold-down shelf with somebody's evening on it: cards, a mug, a small carved boat.
    bx(x - 0.42, x, 0.72, 0.755, 10.35, 11.15, hs.HULL_GREY, hs.PAINT_WORN, bev=0.008)
    block(x - 0.42, x, 0.68, 0.76, 10.35, 11.15)
    for i, (dx, dz, r) in enumerate(((0.12, 0.2, 0.2), (0.2, 0.27, 0.9), (0.27, 0.18, -0.4), (0.14, 0.36, 1.3), (0.3, 0.38, 0.1))):
        bx(x - dx - 0.03, x - dx + 0.03, 0.755 + i * 0.001, 0.758 + i * 0.001, 10.35 + dz - 0.045, 10.35 + dz + 0.045,
           (0.86, 0.84, 0.78) if i % 2 else (0.62, 0.25, 0.18), hs.PAINT, rot=(0, r, 0))
    tb((x - 0.12, 0.755, 10.92), (x - 0.12, 0.85, 10.92), 0.04, (0.78, 0.76, 0.7), hs.PAINT, 10)
    bx(x - 0.33, x - 0.25, 0.757, 0.79, 10.78, 10.98, (0.45, 0.32, 0.2), hs.CLOTH, bev=0.012)
    bx(x - 0.292, x - 0.288, 0.79, 0.9, 10.82, 10.93, (0.8, 0.78, 0.7), hs.CLOTH)
    # Pinned over the lower bunk: photographs and a child's drawing of a ship with too many windows.
    for i, (y, z, w, h, col) in enumerate(((1.02, 7.75, 0.16, 0.12, (0.32, 0.45, 0.52)), (1.06, 8.0, 0.12, 0.16, (0.62, 0.5, 0.36)),
                                            (1.0, 8.24, 0.24, 0.18, (0.86, 0.84, 0.76)))):
        bx(X0 + 0.05, X0 + 0.062, y - h / 2, y + h / 2, z - w / 2, z + w / 2, (0.88, 0.87, 0.82), hs.PAINT, rot=(0.06 * (i - 1), 0, 0))
        if i < 2:
            bx(X0 + 0.06, X0 + 0.066, y - h / 2 + 0.015, y + h / 2 - 0.025, z - w / 2 + 0.012, z + w / 2 - 0.012, col, hs.PAINT, rot=(0.06 * (i - 1), 0, 0))
    bx(X0 + 0.06, X0 + 0.066, 0.97, 1.01, 8.16, 8.31, (0.75, 0.3, 0.2), hs.PAINT)
    for k in range(5):
        bx(X0 + 0.064, X0 + 0.069, 0.985, 0.997, 8.172 + k * 0.028, 8.186 + k * 0.028, (0.2, 0.35, 0.55), hs.PAINT)
    # Boots set side by side by the bunk; one pair only.
    for dz in (0.0, 0.15):
        bx(-1.92, -1.66, 0.0, 0.1, 8.62 + dz, 8.72 + dz, hs.BLACK, hs.RUBBER, bev=0.02)
        bx(-1.92, -1.8, 0.08, 0.27, 8.62 + dz, 8.72 + dz, (0.2, 0.19, 0.18), hs.CLOTH, bev=0.02)
    # A ball that rolled to the lowest corner.
    parts.append(P(hs.blob(b((0.86, 0.11, 7.36)), (0.11, 0.11, 0.11), segments=12, rings=8), (0.75, 0.42, 0.2), hs.CLOTH))
    return hinge


def galley():
    # Counter along the outer wall, cupboards above it.
    z0, z1 = 3.6, 6.5
    bx(X0 + 0.05, X0 + 0.6, 0.0, 0.86, z0, z1, scuffed(LOWER, 2.0), hs.PAINT_WORN)
    bx(X0 + 0.05, X0 + 0.66, 0.86, 0.92, z0 - 0.02, z1 + 0.02, hs.HULL_GREY, hs.METAL, bev=0.01)
    block(X0 + 0.05, X0 + 0.66, 0.0, 0.92, z0 - 0.02, z1 + 0.02)
    for a, c in split(z0, z1, 0.6):
        bx(X0 + 0.6, X0 + 0.615, 0.1, 0.8, a + 0.015, c - 0.015, scuffed(IVORY, a), hs.PAINT, bev=0.005)
        bx(X0 + 0.615, X0 + 0.64, 0.68, 0.7, a + 0.12, c - 0.12, hs.GUNMETAL, hs.METAL)
    bx(X0 + 0.14, X0 + 0.52, 0.9, 0.925, 5.55, 6.1, hs.BLACK, hs.METAL)                     # sink
    wire([(X0 + 0.14, 0.92, 5.82), (X0 + 0.14, 1.2, 5.82), (X0 + 0.32, 1.18, 5.82), (X0 + 0.32, 1.1, 5.82)], 0.014, hs.HULL_GREY)
    bx(X0 + 0.1, X0 + 0.55, 0.92, 1.3, 3.75, 4.35, hs.HULL_DARK, hs.METAL, bev=0.02)        # oven
    bx(X0 + 0.55, X0 + 0.56, 0.98, 1.24, 3.8, 4.14, hs.BLACK, hs.GLASSY)
    glow(X0 + 0.55, X0 + 0.562, 1.1, 1.14, 4.2, 4.28, (0.9, 0.5, 0.15), 0.4)
    hinge = None
    for i, (a, c) in enumerate(split(z0, z1, 0.75)):
        bx(X0 + 0.05, X0 + 0.07, 1.5, 2.1, a, c, hs.HULL_DARK)
        for y in (1.5, 1.8, 2.1):
            bx(X0 + 0.05, X0 + 0.38, y - 0.02, y, a, c, hs.HULL_GREY)
        for z in (a, c - 0.02):
            bx(X0 + 0.05, X0 + 0.38, 1.5, 2.1, z, z + 0.02, hs.HULL_GREY)
        for k in range(3):                                                                  # stores left on the shelves
            z = a + 0.14 + k * 0.17
            tb((X0 + 0.2, 1.5, z), (X0 + 0.2, 1.5 + 0.14 + 0.04 * (k % 2), z), 0.05, random.choice((hs.ORANGE, (0.7, 0.7, 0.66), (0.3, 0.42, 0.4))), hs.PAINT, 9)
        if i == 2:
            hinge = (X0 + 0.38, 1.49, a + 0.01)
            continue
        parts.extend(cupboard_door((X0 + 0.38, 1.49, a + 0.01), c - a - 0.02))
    block(X0 + 0.05, X0 + 0.4, 1.48, 2.1, z0, z1)
    # Table bolted to the deck, four stools.
    bx(-1.15, -0.35, 0.7, 0.75, 4.55, 5.85, hs.HULL_GREY, hs.PAINT, bev=0.02)
    bx(-0.82, -0.68, 0.0, 0.7, 4.75, 4.89, hs.HULL_DARK, hs.METAL)
    bx(-0.82, -0.68, 0.0, 0.7, 5.51, 5.65, hs.HULL_DARK, hs.METAL)
    block(-1.15, -0.35, 0.0, 0.75, 4.55, 5.85)
    # The meal is on the ceiling. Trays, mugs and one long stain, all thrown the same way.
    for i, (x, z, r) in enumerate(((-0.95, 4.5, 0.3), (-0.45, 5.0, 1.1), (-0.8, 5.7, 0.7))):
        bx(x - 0.17, x + 0.17, CEIL - 0.045, CEIL - 0.02, z - 0.12, z + 0.12, (0.72, 0.73, 0.70), hs.METAL, rot=(0.04, r, 0.05))
    for x, z in ((-0.62, 4.62), (-0.98, 5.22), (-0.3, 5.6)):
        tb((x, CEIL - 0.03, z), (x + 0.02, CEIL - 0.12, z + 0.02), 0.042, (0.78, 0.76, 0.7), hs.PAINT, 10)
    for x, z, w, d in ((-0.7, 4.9, 0.5, 0.34), (-0.55, 5.35, 0.8, 0.5), (-0.3, 5.75, 0.42, 0.3), (0.1, 5.95, 0.3, 0.16)):
        parts.append(P(tube(b((x, CEIL - 0.019, z)), b((x, CEIL - 0.024, z)), 0.5, verts=14), (0.30, 0.17, 0.09), (0.35, 0.0)))
        o = parts[-1]
        c = b((x, 0, z))
        for v in o.data.vertices:
            v.co.x = c.x + (v.co.x - c.x) * w
            v.co.y = c.y + (v.co.y - c.y) * d
    # Water recycler panel by the opening and a towel nobody took down.
    bx(0.35, 0.85, 1.2, 1.75, ZA + 0.05, ZA + 0.12, hs.GUNMETAL, hs.METAL, bev=0.012)
    glow(0.42, 0.62, 1.5, 1.66, ZA + 0.118, ZA + 0.124, (0.18, 0.6, 0.52), 0.35)
    bx(-0.35, -0.02, 0.75, 1.35, ZB - 0.085, ZB - 0.055, (0.55, 0.62, 0.6), hs.CLOTH, bev=0.008)
    return hinge


def stools():
    for x in (-1.45, -0.06):
        for z in (4.85, 5.55):
            tb((x, 0.0, z), (x, 0.42, z), 0.04, hs.HULL_DARK)
            tb((x, 0.42, z), (x, 0.47, z), 0.16, (0.40, 0.17, 0.09) if (x, z) == (-0.06, 5.55) else (0.3, 0.33, 0.35), hs.CLOTH, 12)
            block(x - 0.13, x + 0.13, 0.0, 0.47, z - 0.13, z + 0.13)


def cupboard_door(hinge, w):
    saved = parts[:]
    del parts[:]
    x, y, z = hinge
    bx(x, x + 0.02, y, y + 0.6, z, z + w, scuffed(IVORY, z), hs.PAINT, bev=0.005)
    bx(x + 0.018, x + 0.04, y + 0.05, y + 0.07, z + w - 0.25, z + w - 0.08, hs.GUNMETAL, hs.METAL)
    out = parts[:]
    del parts[:]
    parts.extend(saved)
    return out


def stores():
    """Suit stores: twenty-four numbered hooks, two breathing sets still hanging."""
    z = Z0 + 0.05
    for row, y in enumerate((1.92, 1.02)):
        bx(X0 + 0.1, XD - 0.3, y - 0.03, y + 0.03, z, z + 0.05, hs.HULL_DARK, hs.METAL)
        for i in range(12):
            x = X0 + 0.28 + i * 0.29
            tb((x, y, z + 0.04), (x, y - 0.01, z + 0.15), 0.012, hs.HULL_GREY, verts=6)
            bx(x - 0.05, x + 0.05, y + 0.05, y + 0.12, z, z + 0.012, hs.ORANGE, hs.PAINT)
            if (row, i) in ((0, 7), (1, 2)):                      # the two nobody came for
                tb((x, y - 0.12, z + 0.16), (x, y - 0.62, z + 0.16), 0.085, (0.82, 0.81, 0.76), hs.PAINT, 12)
                tb((x, y - 0.06, z + 0.16), (x, y - 0.12, z + 0.16), 0.04, hs.GUNMETAL, hs.METAL, 8)
                bx(x - 0.09, x + 0.09, y - 0.3, y - 0.25, z + 0.07, z + 0.255, hs.ORANGE, hs.PAINT)
                wire([(x + 0.03, y - 0.08, z + 0.16), (x + 0.15, y - 0.3, z + 0.2), (x + 0.05, y - 0.6, z + 0.26)], 0.016)
                parts.append(P(hs.blob(b((x + 0.03, y - 0.68, z + 0.26)), (0.07, 0.05, 0.08), segments=10, rings=6), hs.BLACK, hs.RUBBER))
    # Heavy cabinet with the good things in it.
    x0, x1, zb = -2.1, -0.7, ZA - 0.05
    hinge = (x0 + 0.02, 0.42, zb - 0.5)
    bx(x0, x1, 0.0, 0.4, zb - 0.5, zb, scuffed(hs.HULL_DARK, 1.0), hs.METAL, bev=0.015)
    bx(x0, x1, 1.32, 1.4, zb - 0.5, zb, hs.HULL_DARK, hs.METAL, bev=0.012)
    bx(x0, x1, 0.4, 1.32, zb - 0.04, zb, hs.HULL_DARK, hs.METAL)
    for x in (x0, x1 - 0.04):
        bx(x, x + 0.04, 0.4, 1.32, zb - 0.5, zb, hs.HULL_DARK, hs.METAL)
    bx(x0, x1, 0.84, 0.87, zb - 0.46, zb, hs.HULL_GREY, hs.METAL)
    for i, (x, y, w, h, col) in enumerate(((-1.8, 0.42, 0.34, 0.24, (0.84, 0.84, 0.8)), (-1.25, 0.42, 0.42, 0.3, hs.ORANGE),
                                           (-1.75, 0.88, 0.3, 0.2, (0.3, 0.42, 0.45)), (-1.15, 0.88, 0.3, 0.26, (0.84, 0.84, 0.8)))):
        bx(x - w / 2, x + w / 2, y, y + h, zb - 0.36, zb - 0.08, col, hs.PAINT, bev=0.015)
    block(x0, x1, 0.0, 1.4, zb - 0.5, zb)
    # A clipboard on the wall by the hatch and a stripe of tally marks.
    bx(XD - 0.07, XD - 0.05, 1.2, 1.55, 2.85, 3.1, (0.36, 0.26, 0.18), hs.PAINT)
    bx(XD - 0.075, XD - 0.068, 1.22, 1.5, 2.87, 3.08, (0.88, 0.87, 0.82), hs.PAINT)
    for i in range(7):
        bx(XD - 0.079, XD - 0.074, 1.25 + i * 0.033, 1.258 + i * 0.033, 2.89, 3.06 - 0.03 * (i % 3), (0.15, 0.17, 0.2), hs.PAINT)
    glow(-0.2, 0.25, CEIL - 0.05, CEIL - 0.03, 2.05, 2.35, (0.75, 0.9, 1.0), 0.25)
    return hinge


def cabinet_door(hinge):
    saved = parts[:]
    del parts[:]
    x, y, z = hinge
    w = 1.36
    bx(x, x + w, y - 0.01, y + 0.89, z - 0.035, z, scuffed(IVORY, 4.0), hs.PAINT, bev=0.008)
    bx(x + 0.06, x + w - 0.06, y + 0.4, y + 0.47, z - 0.042, z - 0.03, hs.ORANGE, hs.PAINT)
    bx(x + w - 0.13, x + w - 0.08, y + 0.32, y + 0.56, z - 0.075, z - 0.03, hs.GUNMETAL, hs.METAL, bev=0.008)
    out = parts[:]
    del parts[:]
    parts.extend(saved)
    return out


def hatch_leaf():
    """The stores hatch, closed, in the divider. Slides along +Z into the wall when it opens, so nothing on it
    may stand proud of the wall (half of WALL)."""
    saved = parts[:]
    del parts[:]
    a, c = HATCH
    bx(XD - 0.03, XD + 0.03, 0.01, DOOR_H, a + 0.005, c - 0.005, scuffed(hs.HULL_GREY, 6.0), hs.PAINT_WORN, bev=0.01)
    for s in (-1, 1):
        x = XD + s * 0.03
        for y0, y1 in ((0.12, 0.9), (1.02, 2.0)):
            bx(*sorted((x, x + s * 0.01)), y0, y1, a + 0.1, c - 0.1, scuffed(IVORY, y0), hs.PAINT, bev=0.004)
        bx(*sorted((x, x + s * 0.013)), 0.93, 0.99, a + 0.08, c - 0.08, hs.ORANGE, hs.PAINT)
        bx(*sorted((x, x + s * 0.017)), 1.1, 1.5, c - 0.28, c - 0.22, hs.GUNMETAL, hs.METAL)
        bx(*sorted((x, x + s * 0.014)), 1.5, 1.8, a + 0.3, a + 0.8, hs.BLACK, hs.GLASSY)
    out = parts[:]
    del parts[:]
    parts.extend(saved)
    return out


def cell_object():
    """The power cell in the emergency lamp's bracket."""
    saved = parts[:]
    del parts[:]
    x = XD - 0.05 - 0.095
    tb((x, 1.48, 9.9), (x, 1.8, 9.9), 0.05, hs.GUNMETAL, hs.METAL, 12)
    c = b((x, 1.64, 9.9))
    parts.append(P(tube(c - Vector((0, 0, 0.11)), c + Vector((0, 0, 0.11)), 0.054, verts=12), lambda co, n: (*hs.WARM_LIGHT, 0.85), hs.EMIT))
    out = parts[:]
    del parts[:]
    parts.extend(saved)
    return out


def named(objs, name, pivot=(0, 0, 0)):
    obj = hs.finish(objs, name, ao_distance=0.25, pivot=tuple(b(pivot)))
    print("INTERIOR %s tris: %d  pivot (game): %s" % (name, hs.tri_count([obj]), tuple(round(v, 3) for v in pivot)))
    return obj


def main():
    a = lib.args()
    lib.reset()
    hs.setup_materials()
    hs.CTX["weather"] = 0.12
    deck_and_roof()
    shell_walls()
    airlock()
    ramps()
    corridor()
    shell = parts[:]
    del parts[:]
    h_quarters = quarters()
    h_galley = galley()
    stools()
    h_stores = stores()
    doors = [(locker_door(h_quarters, 1, 0.5, 1.95), "DoorQuarters", h_quarters),
             (cupboard_door(h_galley, 0.725 - 0.02), "DoorGalley", h_galley),
             (cabinet_door(h_stores), "DoorStores", h_stores)]
    leaf, cell = hatch_leaf(), cell_object()
    out = [named(shell, "Shell"), named(parts, "Fittings")]
    for objs, name, pivot in doors:
        out.append(named(objs, name, pivot))
    out.append(named(leaf, "Hatch"))
    out.append(named(cell, "Cell"))
    if a["out"]:
        lib.export_glb(os.path.join(a["out"], "wreck_interior.glb"))
        rows = ",\n".join("\t[" + ", ".join("%.4g" % v for v in row) + "]" for row in solids)
        with open(SOLIDS, "w") as f:
            f.write("extends RefCounted\n## Generated by tools/blender/wreck_interior.py: solid boxes of the wreck interior.\n"
                    "## [centre x, y, z, size x, y, z, rotation x, y, z (radians)]\n"
                    "const BOXES: Array[Array] = [\n%s,\n]\n" % rows)


if __name__ == "__main__":
    main()
