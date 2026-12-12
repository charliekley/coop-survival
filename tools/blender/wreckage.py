"""Builds the Meridian's crash-site wreckage and exports one .glb per kind into assets/models/props/.

Run headless (Blender 4.x):
    blender -b -P tools/blender/wreckage.py -- --out assets/models/props --renders DIR [--only NAME]

Same attributes as pod.py (see hardsurface.py; drawn with game/environment/shaders/prop.gdshader).
Kinds (PoiBuilder places them):
- wreck_hull: a torn mid-fuselage section, 14 m. Its axis runs along -Y from the origin (Godot +Z),
  the origin on the axis at the narrow end; the skin covers the underside and the left, the big tear
  opens up and to the right (+X +Z) with ribs and stringers sticking out of it. Object "Collision" =
  the skin as a single surface.
- wreck_nacelle: a burnt-out engine nacelle, 6 m, axis along -Y from the intake at the origin, the fan
  half gone, exhaust petals heat-blued, a torn pylon on top. "Collision" = a ten-sided drum.
- wreck_fin: a broken wing / tail fin, 7 m span along +Z from the torn root at the origin.
  "Collision" = its low-poly hull.
- wreck_crate: cargo crates, V0 intact, V1 burst open (origin on the ground, centre).
- wreck_plate: torn hull plates V0..V3 (visual only).
- wreck_cables: cable bundles V0, V1 lying on the ground (visual only).
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import hardsurface as hs  # noqa: E402
from hardsurface import P, box, box_between, tube, cable, plate_grid, lerp3  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

VARIANT_SPACING = 30.0


def hull_colour(origin=(0, 0, 0), seed=0.0, scorch=0.55, stripe=None, inner_axis=None):
    """Off-white plating tinted per panel, scorched in blooms; faces looking at `inner_axis` (a function
    co -> point on the axis) are the dark inner side of the skin. stripe(co) -> True paints orange."""
    o = Vector(origin)

    def fn(co, n):
        ctr = hs.CTX["center"]
        rel = co - o
        c = lerp3(hs.HULL, hs.HULL_GREY, max(0.0, noise.noise(ctr * 0.9 + Vector((seed, 1.0, 2.0)))) * 1.2)
        if stripe is not None and stripe(ctr):
            c = hs.ORANGE
        if inner_axis is not None:
            to_axis = inner_axis(co) - co
            if to_axis.length > 1e-4 and n.dot(to_axis.normalized()) > 0.3:
                c = lerp3(hs.HULL_GREY, hs.HULL_DARK, 0.45)
        burn = noise.noise(rel * 0.55 + Vector((seed * 3.0, 0, 0))) * 0.7 + noise.noise(rel * 2.1) * 0.3
        c = lerp3(c, hs.SCORCH, max(0.0, min(1.0, (burn + 0.15) * 1.8)) * scorch)
        streak = max(0.0, noise.noise(Vector((co.x * 5.0, co.y * 5.0, co.z * 0.5))))
        c = lerp3(c, hs.SOOT, streak * 0.4 * scorch)
        return (*c, 0.0)
    return fn


# --- hull section ------------------------------------------------------------------------------------

HULL_R = 4.2
HULL_L = 14.0
HULL_ROWS = 11
HULL_COLS = 22
HULL_ARC = (math.radians(110.0), math.radians(340.0))


def hull_radius(s):
    t = s / HULL_L
    return HULL_R * (0.86 + 0.14 * math.sin(min(1.0, t * 1.6) * math.pi * 0.5) - 0.05 * t * t)


def hull_point(phi, s, inset=0.0):
    r = hull_radius(s) - inset
    return Vector((r * math.cos(phi), -s, r * math.sin(phi)))


def hull_section(o):
    random.seed(21)
    us = [i / HULL_COLS for i in range(HULL_COLS + 1)]
    vs = [HULL_L * j / HULL_ROWS for j in range(HULL_ROWS + 1)]
    holes = set()
    edge_lo, edge_hi = [], []
    for j in range(HULL_ROWS):
        lo = random.randint(0, 3)
        hi = HULL_COLS - random.randint(1, 4)
        if j in (0, HULL_ROWS - 1):
            lo += random.randint(1, 4)
            hi -= random.randint(1, 4)
        edge_lo.append(lo)
        edge_hi.append(hi)
        for i in range(HULL_COLS):
            if i < lo or i >= hi:
                holes.add((i, j))
    # Torn ends: bites out of the first and last rows, and a few punctures.
    for j in (0, HULL_ROWS - 1):
        for i in range(HULL_COLS):
            if random.random() < 0.35:
                holes.add((i, j))
    for _ in range(5):
        holes.add((random.randint(4, HULL_COLS - 5), random.randint(2, HULL_ROWS - 3)))

    def corner(u, v):
        return hull_point(HULL_ARC[0] + (HULL_ARC[1] - HULL_ARC[0]) * u, v)

    def stripe(ctr):
        phi = math.atan2(ctr.z, ctr.x) % math.tau
        return math.radians(196) < phi < math.radians(212)

    def axis_at(co):
        return Vector((0.0, co.y, 0.0))
    skin = plate_grid(corner, us, vs, holes, inset=0.04, depth=0.02, thickness=0.14)
    base = hull_colour(seed=1.0, scorch=0.5, stripe=stripe, inner_axis=axis_at)

    def skin_col(co, n):
        c = base(co, n)[:3]
        # Burnt around the tear: distance in angle from the nearest torn edge.
        phi = math.atan2(co.z, co.x) % math.tau
        u = (phi - HULL_ARC[0]) / (HULL_ARC[1] - HULL_ARC[0])
        j = min(HULL_ROWS - 1, max(0, int(-co.y / HULL_L * HULL_ROWS)))
        d = min(abs(u - edge_lo[j] / HULL_COLS), abs(u - edge_hi[j] / HULL_COLS)) * (HULL_ARC[1] - HULL_ARC[0]) * HULL_R
        end = min(-co.y, HULL_L + co.y)
        burn = max(0.0, 1.0 - min(d, end * 1.5) / 1.6)
        c = lerp3(c, hs.SCORCH, burn * 0.85)
        return (*c, 0.0)
    parts = [P(skin, skin_col, hs.PAINT_WORN)]
    # Ribs: frames every row, longer than the skin where it tore, some snapped short.
    ribs = []
    for j in range(HULL_ROWS + 1):
        s = vs[j]
        a0 = HULL_ARC[0] - random.uniform(0.0, 0.35)
        a1 = HULL_ARC[1] + random.uniform(0.0, 0.5)
        if random.random() < 0.3:
            a1 -= random.uniform(0.6, 1.2)
        segs = 16
        prev = hull_point(a0, s, 0.2)
        for k in range(1, segs + 1):
            phi = a0 + (a1 - a0) * k / segs
            cur = hull_point(phi, s, 0.2)
            radial = Vector((math.cos(phi), 0.0, math.sin(phi)))
            ribs.append(box_between(prev, cur, 0.12, 0.26, up=radial))
            prev = cur
    rib_obj = hs.join_parts(ribs)
    parts.append(P(rib_obj, hull_colour(seed=2.0, scorch=0.6, inner_axis=None), hs.METAL))
    # Stringers between the ribs, a few snapped.
    strs = []
    for k, phi_deg in enumerate((135, 165, 195, 228, 262, 296, 325)):
        phi = math.radians(phi_deg)
        s0 = random.uniform(0.0, 1.0)
        s1 = HULL_L - random.uniform(0.0, 1.5) - (random.uniform(2.0, 5.0) if k % 3 == 0 else 0.0)
        strs.append(box_between(hull_point(phi, s0, 0.3), hull_point(phi, s1, 0.3), 0.1, 0.14,
                                up=Vector((math.cos(phi), 0, math.sin(phi)))))
    parts.append(P(hs.join_parts(strs), (0.3, 0.31, 0.33), hs.METAL))
    # Torn deck beams across the lower hull and cables hanging out of the tear.
    for j in range(1, HULL_ROWS, 2):
        s = vs[j] + 0.6
        a = hull_point(math.radians(200), s, 0.3)
        b = hull_point(math.radians(330), s, 0.3)
        parts.append(P(box_between(a, a.lerp(b, random.uniform(0.5, 1.0)), 0.14, 0.18), hs.GUNMETAL, hs.METAL))
    for k in range(9):
        s = random.uniform(1.0, HULL_L - 1.0)
        a = hull_point(HULL_ARC[1] + random.uniform(0.0, 0.3), s, 0.25)
        b = a + Vector((random.uniform(-0.4, 0.4), random.uniform(-0.8, 0.8), -random.uniform(1.0, 2.8)))
        col = random.choice((hs.ORANGE, hs.BLACK, (0.2, 0.45, 0.5), (0.7, 0.7, 0.68)))
        parts.append(P(cable([a, (a + b) * 0.5 + Vector((0.3, 0, 0)), b], random.uniform(0.025, 0.05), verts=6, steps=5),
                       col, hs.RUBBER))
    # Burnt insulation clumps stuck to the inside.
    for k in range(7):
        phi = math.radians(random.uniform(150, 320))
        s = random.uniform(1.0, HULL_L - 1.0)
        c = hull_point(phi, s, 0.45)
        parts.append(P(hs.blob(c, (0.3, 0.45, 0.16), yaw=phi, segments=10, rings=5),
                       lambda co, n: (*lerp3((0.36, 0.33, 0.27), hs.SOOT, max(0.0, noise.noise(co * 3.0)) + 0.5), 0.0), hs.CLOTH))
    # Collision: the skin as one surface.
    col = plate_grid(corner, us, vs, holes, inset=0.0, thickness=0.0, panel_inset=False)
    col.name = "hull_collision"
    return parts, col


# --- engine nacelle ---------------------------------------------------------------------------------

NAC_L = 6.0


def nac_radius(s):
    t = s / NAC_L
    return 1.35 + 0.35 * math.sin(min(1.0, t * 2.2) * math.pi * 0.5) - 0.6 * max(0.0, t - 0.7) ** 1.5


def nacelle(o):
    random.seed(31)
    segs = 20
    us = [i / segs for i in range(segs + 1)]
    vs = [0.15, 0.9, 1.8, 2.7, 3.6, 4.5, 5.3]
    holes = {(random.randint(0, segs - 1), random.randint(1, 4)) for _ in range(6)}
    for i in range(6, 11):
        holes.add((i, 0))  # the intake lip torn away on one side

    def corner(u, v):
        a = u * math.tau
        r = nac_radius(v)
        return Vector((r * math.cos(a), -v, r * math.sin(a)))
    shell = plate_grid(corner, us, vs, holes, inset=0.03, depth=0.015, thickness=0.1)

    def burnt(co, n):
        c = hull_colour(seed=5.0, scorch=0.85)(co, n)[:3]
        heat = max(0.0, (-co.y - 3.8) / 2.0)
        c = lerp3(c, (0.22, 0.2, 0.3), heat * 0.6)
        return (*c, 0.0)
    parts = [P(shell, burnt, hs.METAL)]
    # Intake lip ring and the inner core.
    parts.append(P(hs.ring((0, -0.12, 0), nac_radius(0.15) + 0.06, nac_radius(0.15) - 0.18, 0.22, verts=segs, axis=(0, 1, 0)),
                   hs.weathered(hs.HULL_DARK, scorch=0.7, seed=3.0), hs.METAL))
    parts.append(P(tube((0, -0.6, 0), (0, -5.6, 0), 0.75, verts=16), (0.12, 0.11, 0.12), hs.METAL))
    # Fan: hub and blades, half of them gone.
    parts.append(P(tube((0, -0.2, 0), (0, -0.75, 0), 0.32, verts=14, r2=0.42), hs.GUNMETAL, hs.METAL))
    parts.append(P(tube((0, 0.15, 0), (0, -0.2, 0), 0.05, verts=12, r2=0.32), hs.GUNMETAL, hs.METAL))
    for k in range(16):
        if k in (2, 3, 4, 9, 10, 13):
            continue
        a = k * math.tau / 16
        d = Vector((math.cos(a), 0, math.sin(a)))
        length = 1.0 if k % 5 else random.uniform(0.4, 0.7)
        blade = box((0, 0, 0), (0.24, 0.04, length), bev=0.0)
        m = Matrix((d.cross(Vector((0, 1, 0))), Vector((0, 1, 0)), d)).transposed().to_4x4() @ Matrix.Rotation(0.5, 4, "Z")
        m.translation = Vector((0, -0.45, 0)) + d * (0.38 + length * 0.5)
        parts.append(P(hs.place(blade, m), (0.38, 0.36, 0.35), hs.METAL))
    # Exhaust petals, heat-blued.
    for k in range(12):
        a = k * math.tau / 12
        d = Vector((math.cos(a), 0, math.sin(a)))
        p0 = Vector((0, -5.3, 0)) + d * (nac_radius(5.3) - 0.08)
        p1 = Vector((0, -6.1, 0)) + d * (nac_radius(5.3) - 0.35 + (0.1 if k % 4 == 0 else 0.0))
        parts.append(P(box_between(p0, p1, 0.4, 0.05, up=d),
                       lambda co, n: (*lerp3((0.32, 0.24, 0.2), (0.25, 0.25, 0.45), max(0.0, -co.y - 5.4) * 1.5), 0.0),
                       (0.4, 0.9)))
    parts.append(P(tube((0, -5.0, 0), (0, -5.5, 0), 0.5, verts=12, r2=0.15), (0.1, 0.09, 0.09), hs.METAL))
    # Torn pylon on top with cables.
    top = nac_radius(2.5)
    pylon = box((0, -2.6, top + 0.45), (0.5, 3.2, 1.0), bev=0.03)
    parts.append(P(pylon, hull_colour(seed=7.0, scorch=0.7), hs.PAINT_WORN))
    for k in range(5):
        x = random.uniform(-0.2, 0.2)
        y = random.uniform(-3.8, -1.4)
        parts.append(P(box((x, y, top + 1.05), (random.uniform(0.15, 0.3), random.uniform(0.2, 0.5), random.uniform(0.2, 0.5)),
                           rot=(random.uniform(-0.6, 0.6), random.uniform(-0.6, 0.6), 0)), hs.SCORCH, hs.METAL))
    for k in range(4):
        a = Vector((random.uniform(-0.15, 0.15), random.uniform(-3.5, -1.7), top + 0.95))
        b = a + Vector((random.uniform(-1.4, 1.4), random.uniform(-0.6, 0.6), random.uniform(-0.2, 0.8)))
        parts.append(P(cable([a, b], 0.03, sag=0.4, steps=6), random.choice((hs.BLACK, hs.ORANGE)), hs.RUBBER))
    col = tube((0, 0, 0), (0, -NAC_L, 0), 1.6, verts=10)
    col.name = "nacelle_collision"
    return parts, col


# --- fin ----------------------------------------------------------------------------------------------

FIN_SPAN = 7.0


def fin(o):
    random.seed(41)
    stations = 12
    rings = []
    bm = bmesh.new()
    for k in range(stations + 1):
        t = k / stations
        z = FIN_SPAN * t
        chord = 2.6 - 1.4 * t
        thick = 0.34 - 0.2 * t
        sweep = -1.4 * t
        pts = []
        n_pts = 16
        for i in range(n_pts):
            a = i * math.tau / n_pts
            x = math.sin(a) * thick * 0.5 * (1.0 - 0.6 * max(0.0, math.cos(a)) ** 2)
            y = sweep + chord * 0.5 * math.cos(a) - chord * 0.1
            jag = 0.0
            if k == 0:
                jag = random.uniform(-0.25, 0.25)
            pts.append(bm.verts.new((x, y, z + jag)))
        rings.append(pts)
    for k in range(stations):
        for i in range(len(rings[k])):
            j = (i + 1) % len(rings[k])
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bm.faces.new(list(reversed(rings[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    skin = hs.obj_from_bm(bm, "fin")
    bmesh_obj = skin

    def fin_col(co, n):
        c = hull_colour(seed=8.0, scorch=0.45)(co, n)[:3]
        if co.z > FIN_SPAN - 1.0:
            c = hs.ORANGE if int((co.z - FIN_SPAN) * 4) % 2 == 0 else hs.HULL
        if co.z < 1.0:
            c = lerp3(c, hs.SCORCH, (1.0 - co.z) * 0.9)
        return (*c, 0.0)
    parts = [P(bmesh_obj, fin_col, hs.PAINT_WORN)]
    # Panel seams and rivet lines on both faces.
    for side in (-1, 1):
        for k in range(1, stations):
            t = k / stations
            z = FIN_SPAN * t
            chord = 2.6 - 1.4 * t
            sweep = -1.4 * t
            x = side * (0.34 - 0.2 * t) * 0.5
            parts.append(P(box_between((x, sweep + chord * 0.38, z), (x, sweep - chord * 0.55, z), 0.03, 0.02,
                                       up=(side, 0, 0)), hs.HULL_DARK, hs.METAL))
    # Spars torn out of the root.
    for y in (0.5, -0.6):
        parts.append(P(box_between((0, y, -0.6), (0.05, y - 0.1, 0.9), 0.12, 0.18), (0.3, 0.3, 0.33), hs.METAL))
        parts.append(P(box_between((0, y, -0.3), (0.3, y + 0.2, -0.9), 0.1, 0.12), hs.SCORCH, hs.METAL))
    # Navigation light at the tip (dead) and a hazard-striped root band.
    parts.append(P(hs.blob((0, -1.4 - 0.65, FIN_SPAN + 0.05), (0.1, 0.18, 0.1), segments=8, rings=4), (0.5, 0.15, 0.1),
                   hs.GLASSY))
    col = skin.copy()
    col.data = skin.data.copy()
    bpy.context.scene.collection.objects.link(col)
    col.name = "fin_collision"
    return parts, col


# --- crates, plates, cables ---------------------------------------------------------------------------

def crate(o, i):
    random.seed(51 + i)
    parts = []
    w, d, h = 1.6, 1.05, 1.0
    if i == 0:
        parts.append(P(box(o + Vector((0, 0, h * 0.5)), (w, d, h), bev=0.03), hull_colour(seed=i, scorch=0.25,
                       stripe=lambda c: True), hs.PAINT_WORN))
    else:
        # Burst crate: floor and three walls, one side bent open, contents spilled.
        parts.append(P(box(o + Vector((0, 0, 0.05)), (w, d, 0.1), bev=0.01), hs.ORANGE, hs.PAINT_WORN))
        for side in (-1, 1):
            parts.append(P(box(o + Vector((side * (w * 0.5 - 0.03), 0, h * 0.5)), (0.06, d, h), bev=0.01),
                           hull_colour(seed=i + side, scorch=0.4, stripe=lambda c: True), hs.PAINT_WORN))
        parts.append(P(box(o + Vector((0, d * 0.5 - 0.03, h * 0.5)), (w, 0.06, h), bev=0.01),
                       hull_colour(seed=3, scorch=0.4, stripe=lambda c: True), hs.PAINT_WORN))
        door = box((0, 0, 0), (w * 0.95, 0.05, h * 0.9), bev=0.01)
        m = Matrix.Translation(o + Vector((0, -d * 0.5 - 0.35, 0.08))) @ Matrix.Rotation(-1.35, 4, "X") @ \
            Matrix.Translation((0, 0, h * 0.45))
        parts.append(P(hs.place(door, m), hull_colour(seed=9, scorch=0.5, stripe=lambda c: True), hs.PAINT_WORN))
        for k in range(5):
            c = o + Vector((random.uniform(-0.6, 0.6), random.uniform(-1.4, 0.3), 0.12))
            if k % 2:
                parts.append(P(tube(c, c + Vector((random.uniform(-0.4, 0.4), random.uniform(-0.4, 0.4), 0.02)), 0.12, verts=10),
                               (0.85, 0.85, 0.82), hs.PAINT))
            else:
                parts.append(P(box(c, (0.35, 0.25, 0.22), rot=(0, 0, random.uniform(0, 3)), bev=0.01),
                               random.choice(((0.35, 0.45, 0.4), (0.8, 0.78, 0.7))), hs.PAINT_WORN))
    # Corner posts, ribs, latches, stencil.
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(P(box(o + Vector((sx * (w * 0.5 - 0.02), sy * (d * 0.5 - 0.02), h * 0.5)), (0.08, 0.08, h + 0.02),
                               bev=0.01), hs.GUNMETAL, hs.METAL))
    for k in range(1, 4):
        x = -w * 0.5 + w * k / 4
        parts.append(P(box(o + Vector((x, d * 0.5 + 0.01, h * 0.5)), (0.05, 0.03, h * 0.9)), hs.HULL_DARK, hs.METAL))
        if i == 0:
            parts.append(P(box(o + Vector((x, -d * 0.5 - 0.01, h * 0.5)), (0.05, 0.03, h * 0.9)), hs.HULL_DARK, hs.METAL))
    if i == 0:
        parts.append(P(box(o + Vector((0.35, -d * 0.5 - 0.025, h * 0.62)), (0.5, 0.01, 0.22)), (0.9, 0.9, 0.86), hs.PAINT))
        for k in range(4):
            parts.append(P(box(o + Vector((0.18 + k * 0.11, -d * 0.5 - 0.032, h * 0.62)), (0.06, 0.01, 0.14)), hs.BLACK,
                           hs.PAINT))
        parts.append(P(box(o + Vector((-0.45, -d * 0.5 - 0.03, h * 0.5)), (0.1, 0.05, 0.16), bev=0.01), hs.GUNMETAL, hs.METAL))
    return parts


def plate(o, i):
    random.seed(61 + i)
    sx = (2.6, 1.8, 3.2, 1.4)[i]
    sy = (1.6, 1.3, 2.0, 1.0)[i]
    bend = (0.25, -0.15, 0.35, 0.1)[i]
    cols = 5
    rows = 3

    def corner(u, v):
        x = (u - 0.5) * sx
        y = (v - 0.5) * sy
        z = 0.12 + bend * (1.0 - (2.0 * u - 1.0) ** 2) + 0.1 * math.sin(v * 3.0 + i)
        return o + Vector((x, y, z))
    holes = {(random.randint(0, cols - 1), rows - 1) for _ in range(2)}
    pl = plate_grid(corner, [k / cols for k in range(cols + 1)], [k / rows for k in range(rows + 1)], holes,
                    inset=0.03, depth=0.01, thickness=0.05)
    stripe_v = random.random() < 0.5
    parts = [P(pl, hull_colour(origin=o, seed=i, scorch=0.55,
                               stripe=(lambda c: abs(c.y - o.y) < sy * 0.12) if stripe_v else None), hs.PAINT_WORN)]
    pts = [corner(k / 8, 0.04) + Vector((0, 0, 0.03)) for k in range(1, 8)]
    riv = hs.rivets(pts, lambda p: Vector((0, 0, 1)), r=0.025)
    parts.append(P(riv, hs.HULL_DARK, hs.METAL))
    return parts


def cables(o, i):
    random.seed(71 + i)
    parts = []
    n = (4, 3)[i]
    for k in range(n):
        pts = []
        y = (k - n * 0.5) * 0.09
        for s in range(6):
            x = -2.0 + s * 0.8
            pts.append(o + Vector((x, y + math.sin(s * 1.3 + k + i) * 0.35, 0.06 + 0.04 * k + (0.25 if s == 3 else 0.0))))
        col = (hs.BLACK, hs.ORANGE, (0.2, 0.45, 0.5), (0.7, 0.7, 0.68))[k % 4]
        parts.append(P(cable(pts, 0.035 + 0.01 * (k % 2), verts=6, steps=4), col, hs.RUBBER))
        end = pts[-1]
        for w in range(3):
            parts.append(P(cable([end, end + Vector((0.25, random.uniform(-0.15, 0.15), random.uniform(0.0, 0.2)))], 0.008,
                                 verts=4, sag=-0.05, steps=3), hs.COPPER, (0.35, 0.95)))
    parts.append(P(box(o + Vector((-2.15, 0, 0.12)), (0.3, 0.45, 0.24), bev=0.02), hs.GUNMETAL, hs.METAL))
    parts.append(P(box(o + Vector((-2.32, 0, 0.12)), (0.06, 0.38, 0.18)), hs.ORANGE, hs.PAINT))
    return parts


# --- build / export -----------------------------------------------------------------------------------

def single(builder, name, ao):
    lib.reset()
    hs.setup_materials()
    hs.CTX["weather"] = 1.0
    parts, col = builder(Vector((0, 0, 0)))
    obj = hs.finish(parts, "Model", ao_distance=ao)
    col_obj = hs.plain([col], "Collision")
    return [obj, col_obj]


def variants(builder, count, ao):
    lib.reset()
    hs.setup_materials()
    hs.CTX["weather"] = 1.0
    out = []
    for i in range(count):
        o = Vector((i * VARIANT_SPACING, 0, 0))
        obj = hs.finish(builder(o, i), "V%d" % i, ao_distance=ao, pivot=tuple(o))
        obj.location = (0, 0, 0)
        out.append(obj)
    return out


KINDS = {
    "wreck_hull": lambda: single(hull_section, "wreck_hull", 1.2),
    "wreck_nacelle": lambda: single(nacelle, "wreck_nacelle", 0.8),
    "wreck_fin": lambda: single(fin, "wreck_fin", 0.6),
    "wreck_crate": lambda: variants(crate, 2, 0.4),
    "wreck_plate": lambda: variants(plate, 4, 0.3),
    "wreck_cables": lambda: variants(cables, 2, 0.2),
}


def render_preview(name, objs, out_dir):
    hs.preview_material()
    lib.setup_render(1000, 620, samples=32)
    lib.world((0.42, 0.45, 0.5), 0.8)
    lib.light("SUN", (8, -10, 12), 3.0, (1.0, 0.9, 0.8))
    vis = [o for o in objs if o.name != "Collision"]
    for o in objs:
        if o.name == "Collision":
            o.hide_render = True
    for k, o in enumerate(vis):
        o.location = (k * 5.0 - (len(vis) - 1) * 2.5, 0, 0)
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ v.co for o in vis for v in o.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    c = (lo + hi) * 0.5
    span = (hi - lo).length
    bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, lo.z + (hi.z - lo.z) * 0.12))
    ground = bpy.context.active_object
    ground.data.materials.append(lib.material("ground", "Ground", (0.12, 0.3, 0.3), rough=0.9))
    lib.camera(tuple(c + Vector((span * 0.6, -span * 0.25, span * 0.5))), tuple(c), lens=35)
    lib.render(os.path.join(out_dir, name + ".png"))


def main():
    a = lib.args()
    only = a.get("only", "")
    for name, build in KINDS.items():
        if only and name != only:
            continue
        objs = build()
        print("WRECK %s tris: %d" % (name, hs.tri_count([o for o in objs if o.name != "Collision"])))
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            render_preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
