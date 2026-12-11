"""Builds the survivors' escape pod (the first home) and its fixtures, exported as .glb.

Run headless (Blender 4.x):
    blender -b -P tools/blender/pod.py -- --out assets/models/props --renders DIR

Writes:
- escape_pod.glb: objects "Pod" (shell, interior and exterior detail, one mesh), "Glass" (window panes,
  drawn translucent by the game) and "Collision" (low-poly walls, floor, roof, ramp and furniture
  blocks; the game builds a trimesh from it and never draws it).
- pod_locker.glb, pod_workbench.glb, pod_bunk.glb: the functional fixtures. They are build pieces the
  host places inside the pod (BuildConfig.pod_fixtures), so they replicate and save like any other
  piece; each exports one object with its origin on the floor at its centre and its front at -Y.

Look: a ten-sided lander on a charred ablative heat shield, half sunk in a berm of thrown-up soil.
Off-white panelled hull with chamfered corner ribs and rivets, an orange band, hazard-striped hatch
frame, the hatch folded down as a ramp, RCS thruster blocks with soot streaks, louvred vents, two
portholes, a floodlight over the hatch and a beacon mast on the crown. Inside: plated floor, padded
wall liner, a ceiling of light panels, two crash seats by the hatch, a med/O2 station, a wall console,
a supply shelf, a cargo net and cable runs.

The game relies on these numbers (keep game/environment/environment_config.tres `pod_*` and
PoiBuilder's POD_* constants in step): floor at FLOOR_Z, liner (inner wall) apothem LINER, outer
apothem AP, hatch on face 0 facing -Y (Godot +Z), face k centred at -90 + 36k degrees (Godot yaw 36k).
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

N = 10                       # sides
HALF = math.pi / N
R = 2.75                     # outer circumradius of the walls
AP = R * math.cos(HALF)      # outer apothem (2.615)
WALL_T = 0.1                 # shell thickness
LINER = 2.42                 # apothem of the padded inner wall (the interior is ~4.8 m across)
LINER_T = 0.05
Z0 = 0.15                    # wall bottom (on the heat shield)
FLOOR_Z = 0.45               # floor top, above the ground at the pod origin
Z1 = 3.0                     # wall top
Z2 = 3.8                     # roof slope top
R2 = 1.75                    # roof top circumradius
AP2 = R2 * math.cos(HALF)
CEIL_Z = 2.95                # interior ceiling
CROWN_Z = 4.05
HATCH_HALF = 0.62            # half width of the doorway
HATCH_TOP = 2.55
RAMP_LEN = 2.05
WIN_HALF = 0.34
WIN_Z = (1.62, 2.28)
WINDOW_FACES = (3, 7)
BAND_Z = (2.62, 2.84)        # orange band round the top of the walls


def ang(k):
    return -math.pi * 0.5 + k * math.tau / N


def radial(k):
    a = ang(k)
    return Vector((math.cos(a), math.sin(a), 0.0))


def tangent(k):
    a = ang(k)
    return Vector((-math.sin(a), math.cos(a), 0.0))


def wall_point(k, u, z, apothem):
    rr = apothem / math.cos(HALF)
    a0, a1 = ang(k) - HALF, ang(k) + HALF
    p0 = Vector((rr * math.cos(a0), rr * math.sin(a0), z))
    p1 = Vector((rr * math.cos(a1), rr * math.sin(a1), z))
    return p0.lerp(p1, u)


def face_width(apothem):
    return 2.0 * apothem * math.tan(HALF)


def frame(k, dist, z=0.0):
    """Local frame on face k: origin `dist` from the centre, +Y toward the wall, -Y into the room."""
    r, t = radial(k), tangent(k)
    m = Matrix((-t, r, Vector((0, 0, 1)))).transposed().to_4x4()
    m.translation = r * dist + Vector((0, 0, z))
    return m


def cuts_for(apothem, half):
    w = face_width(apothem)
    return [0.0, 0.5 - half / w, 0.5 + half / w, 1.0]


def hull_paint(seed=0.0):
    """Off-white panels with tint variation, the orange band, scorch rising from the base and soot."""
    base = hs.weathered(hs.HULL, scorch=0.0, dust_height=0.01, seed=seed)

    def fn(co, n):
        c = base(co, n)[:3]
        ctr = hs.CTX["center"]
        tint = noise.noise(Vector((ctr.x * 1.7, ctr.y * 1.7, ctr.z * 1.3)) + Vector((seed, 0, 0)))
        c = lerp3(c, hs.HULL_GREY, max(0.0, tint) * 0.8)
        if BAND_Z[0] <= ctr.z <= BAND_Z[1] and abs(n.z) < 0.7:
            c = hs.ORANGE
        # Scorch climbs from the heat shield, heavier on the side that took the impact (+Y back).
        h = max(0.0, 1.0 - (co.z - Z0) / 1.9)
        side = 0.6 + 0.4 * max(0.0, co.y / R)
        burn = h * h * side + max(0.0, noise.noise(co * 1.4 + Vector((3.1, seed, 0)))) * 0.45 * h
        c = lerp3(c, hs.SCORCH, min(1.0, burn))
        streak = max(0.0, noise.noise(Vector((co.x * 6.0, co.y * 6.0, co.z * 0.6))))
        c = lerp3(c, hs.SOOT, streak * 0.55 * min(1.0, h + 0.45))
        blot = max(0.0, noise.noise(co * 0.9 + Vector((seed * 0.1, 4.0, 1.0))) - 0.15)
        c = lerp3(c, hs.SCORCH, min(0.7, blot * 1.6))
        if n.z > 0.6:
            c = lerp3(c, hs.DUST, 0.35)
        return (*c, 0.0)
    return fn


# --- exterior ----------------------------------------------------------------------------------------

def outer_walls():
    parts = []
    for k in range(N):
        if k == 0:
            us = cuts_for(AP, HATCH_HALF)
            vs = [Z0, FLOOR_Z, 1.5, HATCH_TOP, BAND_Z[0], BAND_Z[1], Z1]
            holes = {(1, 1), (1, 2)}
        elif k in WINDOW_FACES:
            us = cuts_for(AP, WIN_HALF)
            vs = [Z0, 0.9, WIN_Z[0], WIN_Z[1], BAND_Z[0], BAND_Z[1], Z1]
            holes = {(1, 2)}
        else:
            us = [0.0, 0.5, 1.0]
            vs = [Z0, 0.9, 1.75, BAND_Z[0], BAND_Z[1], Z1]
            holes = set()
        plate = plate_grid(lambda u, v, k=k: wall_point(k, u, v, AP), us, vs, holes, inset=0.022, depth=0.012,
                           thickness=WALL_T)
        parts.append(P(plate, hull_paint(k * 0.37), hs.PAINT))
    return parts


def roof():
    parts = []
    for k in range(N):
        def corner(u, v, k=k):
            return wall_point(k, u, Z1 + (Z2 - Z1) * v, AP + (AP2 - AP) * v)
        plate = plate_grid(corner, [0.0, 0.5, 1.0], [0.0, 0.55, 1.0], inset=0.022, depth=0.012, thickness=WALL_T)
        parts.append(P(plate, hull_paint(5 + k * 0.21), hs.PAINT))
    # Crown: collar, a squat drum and the parachute hatch on top.
    parts.append(P(hs.ring((0, 0, Z2 + 0.03), R2 + 0.02, 1.15, 0.12, verts=N * 2), hs.GUNMETAL, hs.METAL))
    drum = tube((0, 0, Z2), (0, 0, CROWN_Z), 1.15, verts=20)
    parts.append(P(drum, hull_paint(9.0), hs.PAINT))
    parts.append(P(hs.ring((0, 0, CROWN_Z + 0.02), 1.0, 0.55, 0.06, verts=20), hs.HULL_DARK, hs.METAL))
    lid = tube((0, 0, CROWN_Z), (0, 0, CROWN_Z + 0.1), 0.56, verts=20)
    parts.append(P(lid, hs.weathered(hs.HULL_GREY, scorch=0.25, seed=4.0), hs.PAINT_WORN))
    # Parachute riser stubs: torn straps hanging over the crown edge.
    for i in range(4):
        a = i * math.tau / 4 + 0.4
        d = Vector((math.cos(a), math.sin(a), 0))
        p0 = d * 0.75 + Vector((0, 0, CROWN_Z + 0.12))
        parts.append(P(cable([p0, d * 1.25 + Vector((0, 0, CROWN_Z + 0.05)), d * 1.7 + Vector((0, 0, Z2 - 0.25))], 0.025,
                             verts=5, steps=5), hs.ORANGE, hs.CLOTH))
    return parts


def corner_ribs():
    parts = []
    riv_pts = []
    for k in range(N):
        a = ang(k) + HALF
        d = Vector((math.cos(a), math.sin(a), 0))
        base = d * (R + 0.015)
        rib = box_between(base + Vector((0, 0, Z0 + 0.02)), base + Vector((0, 0, Z1)), 0.15, 0.08, up=d, bev=0.012)
        parts.append(rib)
        top = d * (R2 + 0.03) + Vector((0, 0, Z2))
        parts.append(box_between(base + Vector((0, 0, Z1)), top, 0.15, 0.08, up=(d * (Z2 - Z1) + Vector((0, 0, R - R2))).normalized(),
                                 bev=0.012))
        for i in range(9):
            riv_pts.append(d * (R + 0.052) + Vector((0, 0, Z0 + 0.25 + i * 0.32)))
    ribs = hs.join_parts(parts)
    P(ribs, hull_paint(2.2), hs.PAINT_WORN)
    riv = hs.rivets(riv_pts, lambda p: Vector((p.x, p.y, 0)), r=0.02)
    P(riv, hs.weathered(hs.HULL_DARK, scorch=0.4, seed=1.0), hs.METAL)
    return [ribs, riv]


def heat_shield():
    parts = []
    segs = N * 2

    def corner(u, v):
        a = -math.pi * 0.5 + HALF + u * math.tau
        r = 2.55 + (2.92 - 2.55) * v
        z = -0.4 + (Z0 + 0.06 + 0.4) * v
        return Vector((r * math.cos(a), r * math.sin(a), z))
    us = [i / segs for i in range(segs + 1)]
    shield = plate_grid(corner, us, [0.0, 0.35, 0.7, 1.0], inset=0.03, depth=0.02, thickness=0.12)

    def charred(co, n):
        c = lerp3((0.13, 0.1, 0.09), (0.32, 0.2, 0.13), max(0.0, noise.noise(co * 2.2)) * 1.4)
        c = lerp3(c, (0.55, 0.27, 0.12), max(0.0, noise.noise(co * 5.0 + Vector((2, 0, 0))) - 0.35) * 1.5)
        return (*c, 0.0)
    parts.append(P(shield, charred, (0.9, 0.1)))
    lip = hs.ring((0, 0, Z0 + 0.02), 2.98, 2.55, 0.1, verts=segs)
    parts.append(P(lip, hs.weathered(hs.GUNMETAL, scorch=0.7, seed=2.0), hs.METAL))
    return parts


def berm():
    """Soil thrown up round the back and sides when the pod ploughed in."""
    random.seed(11)
    lib.texture("berm", "CLOUDS", 0.5, noise_depth=2)
    parts = []
    for i in range(11):
        a = math.pi * 0.5 + random.uniform(-2.1, 2.1)
        if abs(math.atan2(math.sin(a + math.pi * 0.5), math.cos(a + math.pi * 0.5))) < 0.9:
            continue  # keep the hatch side clear
        r = random.uniform(2.95, 3.5)
        s = random.uniform(0.55, 1.0)
        c = Vector((math.cos(a) * r, math.sin(a) * r, -0.05))
        lump = lib.blob(tuple(c), (s * 1.4, s * 0.95, s * 0.62), None, yaw=a + math.pi * 0.5, segments=12, rings=6,
                        detail=[("berm", 0.18)])

        def soil(co, n):
            c2 = lerp3(hs.SOIL, (0.2, 0.47, 0.45), min(1.0, max(0.0, n.z) * 1.1 + noise.noise(co * 2.0) * 0.2))
            return (*c2, 0.0)
        parts.append(P(lump, soil, (0.95, 0.0)))
    return parts


def hatch():
    """Doorway frame with hazard stripes, and the hatch folded down as a ramp onto the ground."""
    parts = []
    r0, t0 = radial(0), tangent(0)
    out = AP + 0.03
    # Jambs and header: alternating orange / black blocks.
    blocks = []
    n_side = 9
    for side in (-1, 1):
        for i in range(n_side):
            z0 = FLOOR_Z + (HATCH_TOP - FLOOR_Z) * i / n_side
            z1 = FLOOR_Z + (HATCH_TOP - FLOOR_Z) * (i + 1) / n_side
            c = r0 * out + t0 * side * (HATCH_HALF + 0.07) + Vector((0, 0, (z0 + z1) * 0.5))
            b = box(c, (0.13, 0.07, z1 - z0), rot=(0, 0, ang(0) + math.pi * 0.5))
            blocks.append(P(b, hs.ORANGE if i % 2 == 0 else hs.BLACK, hs.PAINT_WORN))
    n_top = 7
    for i in range(n_top):
        u = -HATCH_HALF - 0.13 + (2 * HATCH_HALF + 0.26) * (i + 0.5) / n_top
        c = r0 * out + t0 * u + Vector((0, 0, HATCH_TOP + 0.065))
        b = box(c, ((2 * HATCH_HALF + 0.26) / n_top, 0.07, 0.13), rot=(0, 0, ang(0) + math.pi * 0.5))
        blocks.append(P(b, hs.BLACK if i % 2 == 0 else hs.ORANGE, hs.PAINT_WORN))
    parts.extend(blocks)
    # Doorway reveal (lining between the shell and the inner liner).
    depth = AP - LINER
    mid = AP - depth * 0.5
    for side in (-1, 1):
        c = r0 * mid + t0 * side * (HATCH_HALF + 0.01) + Vector((0, 0, (FLOOR_Z + HATCH_TOP) * 0.5))
        parts.append(P(box(c, (0.03, depth + 0.02, HATCH_TOP - FLOOR_Z), rot=(0, 0, ang(0) + math.pi * 0.5)),
                       hs.GUNMETAL, hs.METAL))
    c = r0 * mid + Vector((0, 0, HATCH_TOP - 0.01))
    parts.append(P(box(c, (2 * HATCH_HALF + 0.04, depth + 0.02, 0.03), rot=(0, 0, ang(0) + math.pi * 0.5)),
                   hs.GUNMETAL, hs.METAL))
    # Threshold plate.
    c = r0 * (AP - depth * 0.5 + 0.02) + Vector((0, 0, FLOOR_Z - 0.01))
    parts.append(P(box(c, (2 * HATCH_HALF, depth + 0.1, 0.04), rot=(0, 0, ang(0) + math.pi * 0.5), bev=0.008),
                   hs.HULL_DARK, hs.METAL))
    # Ramp (the hatch door, hinged at the sill, resting on the ground).
    drop = FLOOR_Z - 0.02
    pitch = math.asin(drop / RAMP_LEN)
    hinge = r0 * (AP + 0.02) + Vector((0, 0, FLOOR_Z))
    along = (r0 * math.cos(pitch) - Vector((0, 0, math.sin(pitch)))).normalized()
    up = (-t0).cross(along).normalized()
    m = Matrix((-t0, along, up)).transposed().to_4x4()
    m.translation = hinge

    def L(x, y, z):
        return m @ Vector((x, y, z))

    def ramp_corner(u, v):
        return L(-HATCH_HALF + 2 * HATCH_HALF * u, RAMP_LEN * v, 0.0)
    slab = plate_grid(ramp_corner, [0.0, 0.5, 1.0], [0.0, 0.33, 0.66, 1.0], inset=0.02, depth=0.006, thickness=0.09)
    parts.append(P(slab, hs.weathered(hs.HULL_GREY, scorch=0.35, seed=3.0), hs.PAINT_WORN))
    # Treads and hazard edges.
    for i in range(7):
        y = 0.18 + i * 0.27
        tr = box((0, 0, 0), (2 * HATCH_HALF - 0.3, 0.06, 0.025), bev=0.006)
        parts.append(P(hs.place(tr, m @ Matrix.Translation((0, y, 0.012))), hs.GUNMETAL, hs.RUBBER))
    for side in (-1, 1):
        for i in range(8):
            y = RAMP_LEN * (i + 0.5) / 8
            b = box((0, 0, 0), (0.1, RAMP_LEN / 8, 0.02))
            parts.append(P(hs.place(b, m @ Matrix.Translation((side * (HATCH_HALF - 0.06), y, 0.01))),
                           hs.ORANGE if i % 2 == 0 else hs.BLACK, hs.PAINT_WORN))
    # Hinge barrels and the two door struts.
    for side in (-1, 1):
        parts.append(P(tube(L(side * (HATCH_HALF - 0.25), 0, -0.03), L(side * (HATCH_HALF - 0.02), 0, -0.03), 0.06, verts=10),
                       hs.GUNMETAL, hs.METAL))
        p_wall = r0 * (AP + 0.06) + t0 * side * (HATCH_HALF + 0.2) + Vector((0, 0, FLOOR_Z + 0.75))
        p_ramp = L(-side * (HATCH_HALF + 0.05), 0.9, 0.02)
        parts.append(P(tube(p_wall, p_wall.lerp(p_ramp, 0.55), 0.035, verts=8), hs.GUNMETAL, hs.METAL))
        parts.append(P(tube(p_wall.lerp(p_ramp, 0.5), p_ramp, 0.022, verts=8), (0.75, 0.75, 0.72), (0.2, 0.95)))
    # Grab handles beside the doorway.
    for side in (-1, 1):
        base = r0 * (AP + 0.02) + t0 * side * (HATCH_HALF + 0.32)
        pts = [base + Vector((0, 0, 1.1)), base + r0 * 0.1 + Vector((0, 0, 1.15)), base + r0 * 0.1 + Vector((0, 0, 1.85)),
               base + Vector((0, 0, 1.9))]
        parts.append(P(cable(pts, 0.018, verts=6, steps=4), hs.ORANGE, hs.PAINT_WORN))
    return parts


def portholes():
    parts, glass = [], []
    for k in WINDOW_FACES:
        r0, t0 = radial(k), tangent(k)
        zc = (WIN_Z[0] + WIN_Z[1]) * 0.5
        hz = (WIN_Z[1] - WIN_Z[0]) * 0.5
        rot = (0, 0, ang(k) + math.pi * 0.5)
        for side in (-1, 1):
            c = r0 * (AP + 0.03) + t0 * side * (WIN_HALF + 0.05) + Vector((0, 0, zc))
            parts.append(P(box(c, (0.1, 0.06, 2 * hz + 0.2), rot=rot, bev=0.012), hs.GUNMETAL, hs.METAL))
            c = r0 * (AP + 0.03) + Vector((0, 0, zc + side * (hz + 0.05)))
            parts.append(P(box(c, (2 * WIN_HALF, 0.06, 0.1), rot=rot, bev=0.012), hs.GUNMETAL, hs.METAL))
        # Reveal between shell and liner, and the pane.
        depth = AP - LINER
        mid = AP - depth * 0.5
        for side in (-1, 1):
            c = r0 * mid + t0 * side * (WIN_HALF + 0.01) + Vector((0, 0, zc))
            parts.append(P(box(c, (0.02, depth, 2 * hz), rot=rot), hs.HULL_DARK, hs.METAL))
            c = r0 * mid + Vector((0, 0, zc + side * (hz + 0.01)))
            parts.append(P(box(c, (2 * WIN_HALF + 0.04, depth, 0.02), rot=rot), hs.HULL_DARK, hs.METAL))
        glass.append(box(r0 * (AP - 0.05) + Vector((0, 0, zc)), (2 * WIN_HALF, 0.02, 2 * hz), rot=rot))
    return parts, glass


def greebles():
    parts = []
    soot_sources = []
    # RCS thruster blocks on four roof faces.
    for k in (2, 4, 6, 8):
        r0, t0 = radial(k), tangent(k)
        v = 0.42
        p = wall_point(k, 0.5, Z1 + (Z2 - Z1) * v, AP + (AP2 - AP) * v)
        nrm = (r0 * (Z2 - Z1) + Vector((0, 0, AP - AP2))).normalized()
        housing = box((0, 0, 0), (0.42, 0.26, 0.2), bev=0.02)
        m = Matrix((t0, nrm.cross(t0), nrm)).transposed().to_4x4()
        m.translation = p + nrm * 0.09
        parts.append(P(hs.place(housing, m), hs.weathered(hs.HULL_GREY, scorch=0.5, seed=k), hs.PAINT_WORN))
        for side in (-1, 1):
            a = m @ Vector((side * 0.12, 0, 0.02))
            b = a + t0 * side * 0.16 - Vector((0, 0, 0.03))
            parts.append(P(tube(a, b, 0.035, verts=10, r2=0.06, caps=False), hs.GUNMETAL, hs.METAL))
        down = m @ Vector((0, 0, -0.02))
        parts.append(P(tube(down, down + r0 * 0.12 - Vector((0, 0, 0.12)), 0.03, verts=10, r2=0.055, caps=False),
                       hs.SOOT, hs.METAL))
        soot_sources.append(p)
    # Louvred vents low on four wall faces.
    for k in (2, 4, 6, 8):
        r0, t0 = radial(k), tangent(k)
        rot = (0, 0, ang(k) + math.pi * 0.5)
        c = r0 * (AP + 0.01) + Vector((0, 0, 0.62))
        parts.append(P(box(c, (0.7, 0.05, 0.34), rot=rot, bev=0.01), hs.GUNMETAL, hs.METAL))
        for i in range(5):
            cs = r0 * (AP + 0.04) + Vector((0, 0, 0.5 + i * 0.06))
            parts.append(P(box(cs, (0.62, 0.035, 0.022), rot=(0.5, 0, ang(k) + math.pi * 0.5)), hs.BLACK, hs.METAL))
    # Conduit running round the hull just under the band, broken by the hatch.
    pts = []
    for i in range(1, 2 * N):
        a = ang(0) + i * math.pi / N
        rr = (AP + 0.07) / math.cos(HALF) if i % 2 == 1 else AP + 0.07
        pts.append(Vector((math.cos(a) * rr, math.sin(a) * rr, 2.45)))
    parts.append(P(cable(pts, 0.035, verts=6, steps=2), hs.HULL_DARK, hs.METAL))
    # Floodlight over the hatch, aimed out and down at the ramp.
    r0, t0 = radial(0), tangent(0)
    v = 0.25
    p = wall_point(0, 0.5, Z1 + (Z2 - Z1) * v, AP + (AP2 - AP) * v)
    m = Matrix((t0, -r0, Vector((0, 0, 1)))).transposed().to_4x4() @ Matrix.Rotation(math.radians(35), 4, "X")
    m.translation = p + r0 * 0.12
    parts.append(P(hs.place(box((0, 0, 0), (0.5, 0.2, 0.22), bev=0.03), m), hs.GUNMETAL, hs.METAL))
    lens = hs.place(box((0, 0, 0), (0.42, 0.04, 0.15)), m @ Matrix.Translation((0, -0.1, 0)))
    parts.append(P(lens, (lambda co, n: (*hs.WARM_LIGHT, 1.0)), hs.EMIT))
    print("POD floodlight (blender):", tuple(round(x, 3) for x in (m @ Vector((0, -0.12, 0)))))
    # Beacon mast with a dish and a whip antenna on the crown.
    mast_base = Vector((0.55, 0.35, CROWN_Z))
    mast_top = mast_base + Vector((0, 0, 1.55))
    parts.append(P(tube(mast_base, mast_top, 0.04, verts=8), hs.HULL_DARK, hs.METAL))
    parts.append(P(tube(mast_base, mast_base + Vector((0, 0, 0.25)), 0.09, verts=10), hs.GUNMETAL, hs.METAL))
    parts.append(P(lib.blob(tuple(mast_top + Vector((0, 0, 0.08))), (0.09, 0.09, 0.12), None, segments=10, rings=6),
                   (lambda co, n: (*hs.RED_GLOW, 1.0)), hs.EMIT))
    parts.append(P(tube(mast_top - Vector((0, 0, 0.02)), mast_top + Vector((0, 0, 0.01)), 0.07, verts=10), hs.GUNMETAL, hs.METAL))
    print("POD beacon (blender):", tuple(round(x, 3) for x in (mast_top + Vector((0, 0, 0.08)))))
    whip = Vector((-0.5, 0.45, CROWN_Z))
    parts.append(P(tube(whip, whip + Vector((0.05, 0.1, 1.2)), 0.012, verts=5), hs.BLACK, hs.METAL))
    dish_c = Vector((-0.35, -0.55, CROWN_Z + 0.35))
    parts.append(P(tube(Vector((-0.35, -0.55, CROWN_Z)), dish_c, 0.03, verts=6), hs.HULL_DARK, hs.METAL))
    dish = hs.applied(lib.shell(tuple(dish_c + Vector((0, 0, -0.08))), (0.32, 0.32, 0.12), None, pitch=math.pi,
                                thickness=0.015, cut=0.0))
    dish.data.transform(Matrix.Translation(-dish_c))
    dish.data.transform(Matrix.Rotation(math.radians(-50), 4, "X"))
    dish.data.transform(Matrix.Translation(dish_c))
    parts.append(P(dish, hs.HULL, hs.PAINT))
    return parts, soot_sources


# --- interior ----------------------------------------------------------------------------------------

def floor():
    parts = []
    rings = [0.6, 1.55, AP - WALL_T + 0.02]
    for k in range(N):
        for i in range(2):
            def corner(u, v, k=k, i=i):
                ap = rings[i] + (rings[i + 1] - rings[i]) * u
                return wall_point(k, v, FLOOR_Z, ap)
            plate = plate_grid(corner, [0.0, 1.0], [0.0, 1.0], inset=0.025, depth=0.006, thickness=FLOOR_Z - Z0)
            P(plate, hs.weathered((0.36, 0.38, 0.4), scorch=0.15, dust_height=0.01, seed=k + i), (0.55, 0.7))
            parts.append(plate)
    bm = bmesh.new()
    bmesh.ops.create_circle(bm, cap_ends=True, segments=N, radius=rings[0] / math.cos(HALF))
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(HALF, 3, "Z"))
    bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, FLOOR_Z))
    bm.normal_update()
    for f in bm.faces:
        if f.normal.z < 0:
            f.normal_flip()
    bmesh.ops.inset_individual(bm, faces=list(bm.faces), thickness=0.08, depth=-0.01)
    centre = hs.obj_from_bm(bm, "centre")
    sol = centre.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = FLOOR_Z - Z0
    centre = hs.bake(centre)
    parts.append(P(centre, (0.3, 0.32, 0.34), (0.5, 0.75)))
    # Hatch ring on the centre plate (a service hatch) and anti-slip strips toward the door.
    parts.append(P(hs.ring((0, 0, FLOOR_Z + 0.005), 0.42, 0.36, 0.012, verts=N * 2), hs.ORANGE, hs.PAINT_WORN))
    r0, t0 = radial(0), tangent(0)
    for i in range(4):
        c = r0 * (0.9 + i * 0.32) + Vector((0, 0, FLOOR_Z + 0.006))
        parts.append(P(box(c, (0.9, 0.08, 0.012), rot=(0, 0, ang(0) + math.pi * 0.5)), hs.GUNMETAL, hs.RUBBER))
    return parts


def liner():
    parts = []
    for k in range(N):
        if k == 0:
            us = cuts_for(LINER, HATCH_HALF)
            vs = [FLOOR_Z, HATCH_TOP, CEIL_Z]
            holes = {(1, 0)}
        elif k in WINDOW_FACES:
            us = cuts_for(LINER, WIN_HALF)
            vs = [FLOOR_Z, 0.95, WIN_Z[0], WIN_Z[1], CEIL_Z]
            holes = {(1, 2)}
        else:
            us = [0.0, 0.5, 1.0]
            vs = [FLOOR_Z, 0.95, 1.65, 2.3, CEIL_Z]
            holes = set()
        plate = plate_grid(lambda u, v, k=k: wall_point(k, 1.0 - u, v, LINER), us, vs, holes, inset=0.035, depth=0.018,
                           thickness=LINER_T)

        def pad(co, n, k=k):
            c = lerp3(hs.PADDING, (0.5, 0.49, 0.46), max(0.0, noise.noise(co * 2.5)) * 0.8)
            if co.z < 0.95:
                c = lerp3(c, hs.HULL_DARK, 0.55)
            return (*c, 0.0)
        parts.append(P(plate, pad, hs.CLOTH))
    # Dark ribs at the liner corners, a kick plate and the top trim.
    for k in range(N):
        a = ang(k) + HALF
        d = Vector((math.cos(a), math.sin(a), 0))
        base = d * (LINER / math.cos(HALF) - 0.03)
        parts.append(P(box_between(base + Vector((0, 0, FLOOR_Z)), base + Vector((0, 0, CEIL_Z)), 0.08, 0.1, up=d, bev=0.01),
                       hs.GUNMETAL, hs.METAL))
    return parts


def ceiling():
    parts = []
    for k in range(N):
        def corner(u, v, k=k):
            return wall_point(k, u, CEIL_Z, 0.55 + (LINER + 0.02 - 0.55) * v)
        plate = plate_grid(corner, [0.0, 1.0], [0.0, 0.5, 1.0], inset=0.03, depth=0.01, thickness=0.06)
        parts.append(P(plate, (0.55, 0.56, 0.56), hs.PAINT))
        # Light panel on every other sector.
        if k % 2 == 1:
            c = radial(k) * 1.45 + Vector((0, 0, CEIL_Z - 0.03))
            frame_b = box(c, (0.36, 0.9, 0.05), rot=(0, 0, ang(k) + math.pi * 0.5), bev=0.01)
            parts.append(P(frame_b, hs.GUNMETAL, hs.METAL))
            lamp = box(c - Vector((0, 0, 0.02)), (0.28, 0.8, 0.03), rot=(0, 0, ang(k) + math.pi * 0.5))
            parts.append(P(lamp, lambda co, n: (*hs.WARM_LIGHT, 1.0 if n.z < -0.5 else 0.3), hs.EMIT))
    centre = tube((0, 0, CEIL_Z + 0.02), (0, 0, CEIL_Z - 0.12), 0.56, verts=20)
    parts.append(P(centre, hs.GUNMETAL, hs.METAL))
    glow = hs.ring((0, 0, CEIL_Z - 0.13), 0.5, 0.3, 0.02, verts=20)
    parts.append(P(glow, lambda co, n: (*hs.WARM_LIGHT, 1.0), hs.EMIT))
    print("POD interior light (blender):", (0.0, 0.0, round(CEIL_Z - 0.3, 3)))
    # Cable runs along the top of the liner, plus one loose loop hanging from the ceiling.
    for j, (col, z, r) in enumerate(((hs.ORANGE, 2.86, 0.025), (hs.BLACK, 2.8, 0.03), ((0.2, 0.45, 0.5), 2.74, 0.02))):
        pts = []
        for i in range(2, 2 * N - 1):
            a = ang(0) + i * math.pi / N
            rr = (LINER - 0.07 - j * 0.02) / (math.cos(HALF) if i % 2 == 1 else 1.0)
            pts.append(Vector((math.cos(a) * rr, math.sin(a) * rr, z)))
        parts.append(P(cable(pts, r, verts=5, steps=2), col, hs.RUBBER))
    a0, a1 = radial(4) * 1.2 + Vector((0, 0, CEIL_Z - 0.05)), radial(5) * 1.0 + Vector((0, 0, CEIL_Z - 0.05))
    parts.append(P(cable([a0, a1], 0.02, sag=0.45, steps=8), hs.BLACK, hs.RUBBER))
    return parts


def crash_seat(m):
    """Bolted crash seat facing the room (local -Y), back to the wall."""
    parts = []
    w = 0.62
    parts.append(P(box((0, 0.05, 0.22), (0.3, 0.35, 0.44), bev=0.02), hs.GUNMETAL, hs.METAL))
    parts.append(P(box((0, -0.05, 0.48), (w, 0.6, 0.12), bev=0.03), hs.FABRIC, hs.CLOTH))
    parts.append(P(box((0, 0.24, 1.05), (w, 0.14, 1.05), rot=(-0.12, 0, 0), bev=0.03), hs.FABRIC, hs.CLOTH))
    parts.append(P(box((0, 0.31, 1.65), (0.36, 0.16, 0.26), rot=(-0.12, 0, 0), bev=0.04), hs.FABRIC, hs.CLOTH))
    for side in (-1, 1):
        parts.append(P(box((side * (w * 0.5 + 0.03), 0.1, 0.95), (0.06, 0.32, 1.1), rot=(-0.12, 0, 0), bev=0.015),
                       hs.HULL_GREY, hs.PAINT_WORN))
        parts.append(P(box((side * (w * 0.5 + 0.05), -0.12, 0.72), (0.08, 0.42, 0.05), bev=0.01), hs.GUNMETAL, hs.METAL))
    # Four-point harness straps, buckle hanging loose.
    for side in (-1, 1):
        parts.append(P(cable([(side * 0.18, 0.18, 1.5), (side * 0.15, 0.1, 1.1), (side * 0.12, -0.08, 0.62)], 0.022,
                             verts=4, steps=4), hs.ORANGE, hs.CLOTH))
    parts.append(P(box((0, -0.1, 0.6), (0.12, 0.04, 0.1), bev=0.01), (0.7, 0.7, 0.68), hs.METAL))
    for p in parts:
        p.data.transform(m)
    return parts


def wall_console(m):
    """Desk with a slanted control deck and two screens."""
    parts = []
    parts.append(P(box((0, 0.0, 0.42), (1.25, 0.4, 0.84), bev=0.02), hs.HULL_GREY, hs.PAINT_WORN))
    parts.append(P(box((0, -0.03, 0.88), (1.3, 0.5, 0.06), rot=(0.18, 0, 0), bev=0.015), hs.GUNMETAL, hs.METAL))
    random.seed(7)
    for i in range(14):
        x = -0.5 + (i % 7) * 0.16
        y = -0.15 + (i // 7) * 0.15
        lit = random.random() < 0.45
        col = (hs.TEAL_GLOW if random.random() < 0.6 else (1.0, 0.6, 0.15)) if lit else (0.3, 0.3, 0.32)
        parts.append(P(box((x, y, 0.93 - y * 0.18), (0.07, 0.05, 0.03), rot=(0.18, 0, 0)),
                       (lambda co, n, c=col, g=lit: (*c, 0.8 if g else 0.0)), hs.EMIT if lit else hs.RUBBER))
    for side, tilt in ((-1, 0.12), (1, -0.12)):
        sm = Matrix.Translation((side * 0.33, 0.12, 1.45)) @ Matrix.Rotation(tilt, 4, "Z")
        housing = hs.place(box((0, 0, 0), (0.58, 0.08, 0.4), bev=0.02), sm)
        parts.append(P(housing, hs.GUNMETAL, hs.METAL))
        screen = hs.place(box((0, -0.045, 0), (0.5, 0.01, 0.32)), sm)
        glow = hs.TEAL_GLOW if side < 0 else (0.5, 0.85, 1.0)
        parts.append(P(screen, (lambda co, n, g=glow: (*lerp3((0.03, 0.08, 0.08), g, 0.75), 1.0)), hs.GLASSY))
        # Scan lines / readout bars.
        for j in range(4):
            bar = hs.place(box((-0.12 + 0.04 * j, -0.052, -0.08 + j * 0.05), (0.2 - 0.03 * j, 0.004, 0.02)), sm)
            parts.append(P(bar, (lambda co, n: (0.9, 1.0, 0.95, 1.0)), hs.EMIT))
    parts.append(P(box((0, 0.16, 1.85), (1.2, 0.08, 0.1), bev=0.01), hs.ORANGE, hs.PAINT_WORN))
    for p in parts:
        p.data.transform(m)
    return parts


def med_station(m):
    """Wall cabinet with a teal cross, an O2 bottle rack and a coiled hose with a mask."""
    parts = []
    parts.append(P(box((0, 0.1, 1.55), (0.72, 0.2, 0.82), bev=0.025), (0.88, 0.88, 0.85), hs.PAINT))
    parts.append(P(box((0, -0.005, 1.55), (0.6, 0.02, 0.7), bev=0.01), (0.78, 0.8, 0.8), hs.PAINT))
    for size in ((0.26, 0.012, 0.07), (0.07, 0.012, 0.26)):
        parts.append(P(box((0, -0.02, 1.62), size), (lambda co, n: (*hs.TEAL_GLOW, 0.9)), hs.EMIT))
    parts.append(P(box((0.22, -0.03, 1.3), (0.1, 0.03, 0.04), bev=0.008), hs.GUNMETAL, hs.METAL))
    # O2 rack.
    parts.append(P(box((0, 0.12, 0.5), (0.7, 0.16, 0.08), bev=0.01), hs.GUNMETAL, hs.METAL))
    parts.append(P(box((0, 0.12, 0.95), (0.7, 0.16, 0.06), bev=0.01), hs.GUNMETAL, hs.METAL))
    for x in (-0.18, 0.18):
        parts.append(P(tube((x, 0.05, 0.12), (x, 0.05, 0.95), 0.11, verts=12), (0.9, 0.9, 0.88), hs.PAINT))
        parts.append(P(tube((x, 0.05, 0.95), (x, 0.05, 1.05), 0.06, verts=10), hs.ORANGE, hs.PAINT))
        parts.append(P(tube((x, 0.05, 1.05), (x, 0.05, 1.1), 0.03, verts=8), hs.GUNMETAL, hs.METAL))
    hose = [(0.18, 0.05, 1.1), (0.3, -0.05, 1.2), (0.35, -0.1, 0.95), (0.3, -0.12, 0.8), (0.42, -0.08, 0.75)]
    parts.append(P(cable(hose, 0.018, verts=6, steps=5), (0.15, 0.4, 0.45), hs.RUBBER))
    parts.append(P(hs.blob((0.44, -0.1, 0.72), (0.07, 0.05, 0.08), segments=10, rings=6), (0.85, 0.86, 0.82),
                   hs.GLASSY))
    for p in parts:
        p.data.transform(m)
    return parts


def supply_shelf(m):
    """Open shelf of ration crates, an extinguisher and a strapped kit bag."""
    parts = []
    for z in (0.35, 1.05, 1.7):
        parts.append(P(box((0, 0.04, z), (0.95, 0.34, 0.04), bev=0.008), hs.GUNMETAL, hs.METAL))
    for x in (-0.46, 0.46):
        parts.append(P(box((x, 0.04, 1.0), (0.04, 0.34, 1.95)), hs.HULL_DARK, hs.METAL))
    random.seed(3)
    for z in (0.37, 1.07):
        x = -0.36
        while x < 0.3:
            w = random.uniform(0.18, 0.3)
            h = random.uniform(0.2, 0.34)
            col = random.choice((hs.ORANGE, (0.85, 0.85, 0.8), (0.35, 0.45, 0.4)))
            parts.append(P(box((x + w * 0.5, 0.06, z + h * 0.5 + 0.02), (w - 0.02, 0.26, h), bev=0.012), col, hs.PAINT_WORN))
            x += w
    parts.append(P(tube((0.2, -0.02, 1.72), (0.2, -0.02, 2.15), 0.07, verts=12), (0.85, 0.15, 0.1), hs.PAINT))
    parts.append(P(tube((0.2, -0.02, 2.15), (0.2, -0.02, 2.22), 0.03, verts=8), hs.GUNMETAL, hs.METAL))
    parts.append(P(hs.blob((-0.18, 0.06, 1.88), (0.26, 0.14, 0.16), segments=12, rings=6), (0.3, 0.38, 0.36),
                   hs.CLOTH))
    parts.append(P(box((0, -0.12, 1.4), (0.96, 0.02, 0.05)), hs.ORANGE, hs.CLOTH))
    for p in parts:
        p.data.transform(m)
    return parts


def cargo_net(m):
    """Webbing net over two duffel bags under the window."""
    parts = []
    parts.append(P(hs.blob((-0.25, 0.02, 0.7), (0.32, 0.16, 0.2), yaw=0.1, segments=12, rings=6),
                   (0.35, 0.42, 0.28), hs.CLOTH))
    parts.append(P(hs.blob((0.25, 0.04, 0.68), (0.3, 0.15, 0.18), yaw=-0.2, segments=12, rings=6),
                   (0.55, 0.32, 0.18), hs.CLOTH))
    for i in range(5):
        x = -0.55 + i * 0.275
        parts.append(P(cable([(x, 0.12, 1.05), (x, -0.16, 0.75), (x, 0.12, 0.48)], 0.012, verts=4, steps=4), hs.BLACK,
                       hs.CLOTH))
    for z in (0.6, 0.82, 1.0):
        parts.append(P(cable([(-0.6, 0.1, z), (0.0, -0.17, z), (0.6, 0.1, z)], 0.012, verts=4, steps=6), hs.BLACK,
                       hs.CLOTH))
    for x in (-0.6, 0.6):
        for z in (0.48, 1.05):
            parts.append(P(box((x, 0.13, z), (0.06, 0.04, 0.06), bev=0.008), hs.ORANGE, hs.METAL))
    for p in parts:
        p.data.transform(m)
    return parts


# --- collision ----------------------------------------------------------------------------------------

def collision():
    """Low-poly collision: outer and inner wall prisms with the doorway, floor, ceiling, roof, ramp,
    heat-shield skirt and blocks for the built-in furniture (the fixtures carry their own)."""
    bm = bmesh.new()

    def quad(a, b, c, d):
        bm.faces.new([bm.verts.new(p) for p in (a, b, c, d)])

    def wall(k, apothem, z0, z1, u0=0.0, u1=1.0):
        quad(wall_point(k, u0, z0, apothem), wall_point(k, u1, z0, apothem), wall_point(k, u1, z1, apothem),
             wall_point(k, u0, z1, apothem))

    for apothem, z0, z1 in ((AP, -0.3, Z1), (LINER, FLOOR_Z, CEIL_Z)):
        cut = cuts_for(apothem, HATCH_HALF)
        for k in range(N):
            if k == 0:
                wall(k, apothem, z0, z1, 0.0, cut[1])
                wall(k, apothem, z0, z1, cut[2], 1.0)
                wall(k, apothem, HATCH_TOP, z1, cut[1], cut[2])
                if z0 < FLOOR_Z:
                    wall(k, apothem, z0, FLOOR_Z, cut[1], cut[2])
            else:
                wall(k, apothem, z0, z1)
    # Doorway jambs and header between the two walls.
    for u_i in (1, 2):
        a = wall_point(0, cuts_for(AP, HATCH_HALF)[u_i], FLOOR_Z, AP)
        b = wall_point(0, cuts_for(LINER, HATCH_HALF)[u_i], FLOOR_Z, LINER)
        quad(a, b, b + Vector((0, 0, HATCH_TOP - FLOOR_Z)), a + Vector((0, 0, HATCH_TOP - FLOOR_Z)))
    for k in range(N):
        # Floor (out to the outer wall, so the doorway sill is solid), ceiling, roof slope and top.
        quad(Vector((0, 0, FLOOR_Z)), Vector((0, 0, FLOOR_Z)), wall_point(k, 0.0, FLOOR_Z, AP), wall_point(k, 1.0, FLOOR_Z, AP))
        quad(Vector((0, 0, CEIL_Z)), Vector((0, 0, CEIL_Z)), wall_point(k, 0.0, CEIL_Z, LINER), wall_point(k, 1.0, CEIL_Z, LINER))
        quad(wall_point(k, 0.0, Z1, AP), wall_point(k, 1.0, Z1, AP), wall_point(k, 1.0, Z2, AP2), wall_point(k, 0.0, Z2, AP2))
        quad(Vector((0, 0, CROWN_Z + 0.1)), Vector((0, 0, CROWN_Z + 0.1)), wall_point(k, 0.0, Z2, AP2),
             wall_point(k, 1.0, Z2, AP2))
        # Heat-shield skirt: a low step round the base.
        if k != 0:
            quad(wall_point(k, 0.0, -0.3, 2.85), wall_point(k, 1.0, -0.3, 2.85), wall_point(k, 1.0, Z0 + 0.1, 2.85),
                 wall_point(k, 0.0, Z0 + 0.1, 2.85))
            quad(wall_point(k, 0.0, Z0 + 0.1, 2.85), wall_point(k, 1.0, Z0 + 0.1, 2.85), wall_point(k, 1.0, Z0 + 0.1, AP),
                 wall_point(k, 0.0, Z0 + 0.1, AP))
    # Ramp slab (top face and a closed underside).
    r0, t0 = radial(0), tangent(0)
    drop = FLOOR_Z - 0.02
    pitch = math.asin(drop / RAMP_LEN)
    along = (r0 * math.cos(pitch) - Vector((0, 0, math.sin(pitch)))).normalized()
    hinge = r0 * AP + Vector((0, 0, FLOOR_Z))
    end = hinge + along * RAMP_LEN
    w = t0 * HATCH_HALF
    quad(hinge - w, hinge + w, end + w, end - w)
    under = Vector((0, 0, -0.3))
    quad(hinge - w + under, end - w + under, end + w + under, hinge + w + under)
    quad(end - w, end + w, end + w + under, end - w + under)
    obj = hs.obj_from_bm(bm, "collision_shell")
    parts = [obj]

    # Furniture blocks.
    def block(k, dist, size, z=FLOOR_Z):
        b = box((0, 0, size[2] * 0.5), size)
        b.data.transform(frame(k, dist, z))
        parts.append(b)
    block(1, LINER - 0.36, (0.7, 0.62, 1.5))
    block(9, LINER - 0.36, (0.7, 0.62, 1.5))
    block(4, LINER - 0.22, (1.3, 0.45, 0.95))
    block(8, LINER - 0.2, (0.98, 0.36, 2.2))
    block(7, LINER - 0.18, (1.2, 0.36, 1.0))
    block(2, LINER - 0.12, (0.72, 0.24, 1.1))
    return hs.plain(parts, "Collision")


# --- fixtures -------------------------------------------------------------------------------------------

def locker():
    """Tall double locker (0.86 x 0.5 x 2.05), vented doors, latch handles, number plates."""
    parts = []
    w, d, h = 0.86, 0.5, 2.05
    parts.append(P(box((0, 0, h * 0.5), (w, d, h), bev=0.025), hs.weathered(hs.HULL_GREY, scorch=0.1, seed=6.0),
                   hs.PAINT_WORN))
    parts.append(P(box((0, 0, 0.05), (w + 0.02, d + 0.02, 0.1), bev=0.01), hs.GUNMETAL, hs.METAL))
    for side in (-1, 1):
        x = side * w * 0.25
        door = box((x, -d * 0.5 - 0.005, h * 0.52), (w * 0.47, 0.03, h * 0.86), bev=0.012)
        parts.append(P(door, hs.weathered((0.86, 0.86, 0.83), scorch=0.08, seed=side), hs.PAINT))
        for i in range(6):
            parts.append(P(box((x, -d * 0.5 - 0.022, 1.55 + i * 0.045), (w * 0.3, 0.01, 0.018)), hs.BLACK, hs.METAL))
        parts.append(P(box((x - side * w * 0.17, -d * 0.5 - 0.04, 1.05), (0.03, 0.04, 0.26), bev=0.008), hs.GUNMETAL,
                       hs.METAL))
        parts.append(P(box((x, -d * 0.5 - 0.022, 1.86), (0.14, 0.008, 0.07)), hs.ORANGE, hs.PAINT))
        parts.append(P(box((x, -d * 0.5 - 0.022, 0.4), (w * 0.4, 0.008, 0.05)), hs.ORANGE, hs.PAINT))
    parts.append(P(box((0, -d * 0.5 - 0.01, h * 0.52), (0.012, 0.03, h * 0.86)), hs.BLACK, hs.METAL))
    parts.append(P(box((0, 0, h + 0.02), (w + 0.03, d + 0.03, 0.05), bev=0.01), hs.GUNMETAL, hs.METAL))
    parts.append(P(hs.blob((0.3, -d * 0.5 - 0.07, 1.4), (0.025, 0.025, 0.025), segments=8, rings=4),
                   (lambda co, n: (*hs.TEAL_GLOW, 1.0)), hs.EMIT))
    return hs.finish(parts, "Locker", ao_distance=0.25)


def workbench():
    """Pod fabricator: a work counter with a printer bay, tool rail, two screens and a status strip."""
    parts = []
    w, d = 1.35, 0.62
    parts.append(P(box((0, 0.02, 0.43), (w, d - 0.04, 0.86), bev=0.02), hs.weathered(hs.HULL_GREY, scorch=0.1, seed=8.0),
                   hs.PAINT_WORN))
    parts.append(P(box((0, 0, 0.9), (w + 0.04, d, 0.06), bev=0.015), hs.GUNMETAL, (0.5, 0.6)))
    # Printer bay: recessed dark box with an emitter head and a glowing bed.
    parts.append(P(box((-0.3, -0.05, 0.45), (0.55, 0.5, 0.6), bev=0.01), hs.BLACK, hs.METAL))
    parts.append(P(box((-0.3, -0.07, 0.2), (0.45, 0.4, 0.02)), (lambda co, n: (*hs.TEAL_GLOW, 0.8)), hs.EMIT))
    parts.append(P(tube((-0.3, -0.07, 0.72), (-0.3, -0.07, 0.6), 0.04, verts=8, r2=0.015), hs.ORANGE, hs.METAL))
    for i in range(3):
        parts.append(P(box((0.35, -d * 0.5 + 0.01, 0.25 + i * 0.22), (0.5, 0.02, 0.18), bev=0.01),
                       (0.8, 0.8, 0.77), hs.PAINT))
        parts.append(P(box((0.35, -d * 0.5 - 0.005, 0.31 + i * 0.22), (0.12, 0.02, 0.025)), hs.GUNMETAL, hs.METAL))
    # Back panel with screens and a tool rail.
    parts.append(P(box((0, d * 0.5 - 0.05, 1.45), (w, 0.08, 1.05), bev=0.02), hs.HULL_DARK, hs.PAINT_WORN))
    for x, glow in ((-0.32, hs.TEAL_GLOW), (0.32, (1.0, 0.72, 0.3))):
        parts.append(P(box((x, d * 0.5 - 0.1, 1.55), (0.56, 0.04, 0.38), bev=0.01), hs.GUNMETAL, hs.METAL))
        parts.append(P(box((x, d * 0.5 - 0.125, 1.55), (0.5, 0.01, 0.32)),
                       (lambda co, n, g=glow: (*lerp3((0.03, 0.06, 0.07), g, 0.7), 1.0)), hs.GLASSY))
        for j in range(3):
            parts.append(P(box((x - 0.1 + j * 0.05, d * 0.5 - 0.132, 1.48 + j * 0.06), (0.22, 0.004, 0.018)),
                           (lambda co, n: (0.95, 1.0, 0.95, 1.0)), hs.EMIT))
    parts.append(P(tube((-0.6, d * 0.5 - 0.14, 1.12), (0.6, d * 0.5 - 0.14, 1.12), 0.015, verts=6), hs.GUNMETAL, hs.METAL))
    for i, x in enumerate((-0.45, -0.3, 0.2, 0.42)):
        parts.append(P(box((x, d * 0.5 - 0.16, 1.03), (0.04, 0.03, 0.18 + 0.03 * i), bev=0.006),
                       hs.ORANGE if i % 2 else (0.7, 0.7, 0.72), hs.METAL))
    parts.append(P(box((0, d * 0.5 - 0.1, 1.95), (w, 0.1, 0.04)), (lambda co, n: (*hs.TEAL_GLOW, 0.9)), hs.EMIT))
    return hs.finish(parts, "Workbench", ao_distance=0.25)


def bunk():
    """Wall-mounted bunk, 0.9 x 2.0, long axis along Y (Godot Z), the wall on its -X side,
    mattress top at 0.45 (matches CotPiece.SIZE)."""
    parts = []
    w, length, top = 0.9, 2.0, 0.45
    parts.append(P(box((0, 0, top - 0.12), (w, length, 0.07), bev=0.015), hs.GUNMETAL, hs.METAL))
    for side in (-1, 1):
        parts.append(P(box((0, side * (length * 0.5 - 0.02), top - 0.02), (w, 0.05, 0.22), bev=0.01), hs.HULL_GREY,
                       hs.PAINT_WORN))
        parts.append(P(box((w * 0.5 - 0.03, 0, top - 0.08), (0.05, length, 0.12), bev=0.01), hs.HULL_GREY, hs.PAINT_WORN))
    parts.append(P(box((-0.01, 0, top - 0.04), (w - 0.1, length - 0.12, 0.13), bev=0.04), (0.3, 0.42, 0.5), hs.CLOTH))
    parts.append(P(hs.blob((-0.02, length * 0.5 - 0.3, top + 0.06), (0.3, 0.16, 0.07), segments=12, rings=6),
                   (0.86, 0.86, 0.82), hs.CLOTH))
    parts.append(P(box((0.0, -0.25, top + 0.035), (w - 0.12, 0.9, 0.04), bev=0.02), (0.5, 0.28, 0.16), hs.CLOTH))
    for y in (-0.55, 0.45):
        parts.append(P(box((0, y, top + 0.02), (w - 0.05, 0.06, 0.05)), hs.ORANGE, hs.CLOTH))
    # Wall brackets and chains (wall on -X, ~0.3 m behind the frame).
    for y in (-0.75, 0.75):
        parts.append(P(box((-w * 0.5 - 0.15, y, top - 0.2), (0.36, 0.06, 0.1), bev=0.01), hs.GUNMETAL, hs.METAL))
        parts.append(P(box((-w * 0.5 - 0.31, y, top + 0.0), (0.04, 0.12, 0.6), bev=0.01), hs.GUNMETAL, hs.METAL))
        parts.append(P(cable([(w * 0.5 - 0.05, y, top - 0.05), (-w * 0.5 - 0.3, y, top + 1.05)], 0.012, verts=4, sag=0.02),
                       (0.55, 0.56, 0.58), hs.METAL))
    # Folding legs on the room side.
    for y in (-0.85, 0.85):
        parts.append(P(tube((w * 0.5 - 0.06, y, 0.0), (w * 0.5 - 0.06, y, top - 0.15), 0.025, verts=8), hs.GUNMETAL, hs.METAL))
    return hs.finish(parts, "Bunk", ao_distance=0.25)


# --- build / export ---------------------------------------------------------------------------------------

def build_pod():
    lib.reset()
    hs.setup_materials()
    ext = []
    glass = []

    def windows():
        parts, panes = portholes()
        glass.extend(panes)
        return parts
    # (label, builder, weathering: exterior surfaces get the shader's scorch and grime, the inside little)
    groups = (
        ("walls", outer_walls, 1.0), ("roof", roof, 1.0), ("ribs", corner_ribs, 1.0), ("shield", heat_shield, 1.0),
        ("berm", berm, 0.25), ("hatch", hatch, 1.0), ("windows", windows, 1.0), ("greebles", lambda: greebles()[0], 1.0),
        ("floor", floor, 0.35), ("liner", liner, 0.08), ("ceiling", ceiling, 0.05),
        ("seats", lambda: crash_seat(frame(1, LINER - 0.36, FLOOR_Z)) + crash_seat(frame(9, LINER - 0.36, FLOOR_Z)), 0.12),
        ("med", lambda: med_station(frame(2, LINER - 0.12, FLOOR_Z)), 0.1),
        ("console", lambda: wall_console(frame(4, LINER - 0.22, FLOOR_Z)), 0.1),
        ("shelf", lambda: supply_shelf(frame(8, LINER - 0.2, FLOOR_Z)), 0.1),
        ("net", lambda: cargo_net(frame(7, LINER - 0.18, FLOOR_Z)), 0.1),
    )
    for label, builder, weather in groups:
        hs.CTX["weather"] = weather
        group = builder()
        print("POD part %s tris: %d" % (label, hs.tri_count(group)))
        ext += group
    pod = hs.finish(ext, "Pod", ao_distance=0.5, samples=24)
    glass_obj = hs.plain(glass, "Glass")
    col = collision()
    return [pod, glass_obj, col]


def render_preview(objs, out_dir, name, cam, target, lens=35, interior_light=False, sun=3.0):
    hs.preview_material()
    lib.setup_render(1000, 620, samples=40)
    lib.world((0.42, 0.45, 0.5), 0.8)
    lib.light("SUN", (8, -10, 12), sun, (1.0, 0.9, 0.8))
    if interior_light:
        lib.light("POINT", (0, 0, 2.5), 120.0, (1.0, 0.9, 0.75))
    for o in objs:
        if o.name in ("Collision",):
            o.hide_render = True
        if o.name == "Glass":
            o.hide_render = True
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, 0.0))
    ground = bpy.context.active_object
    gm = lib.material("ground", "Ground", (0.12, 0.3, 0.3), rough=0.9)
    ground.data.materials.append(gm)
    lib.camera(cam, target, lens=lens)
    lib.render(os.path.join(out_dir, name))
    bpy.data.objects.remove(ground)


def main():
    a = lib.args()
    out = a["out"]
    renders = a["renders"]
    only = a.get("only", "")
    if not only or only == "pod":
        objs = build_pod()
        print("POD tris: pod=%d glass=%d collision=%d" % (hs.tri_count([objs[0]]), hs.tri_count([objs[1]]),
                                                       hs.tri_count([objs[2]])))
        if out:
            lib.export_glb(os.path.join(out, "escape_pod.glb"))
        if renders:
            os.makedirs(renders, exist_ok=True)
            render_preview(objs, renders, "pod_ext.png", (6.5, -8.5, 3.6), (0, 0, 1.6))
            render_preview(objs, renders, "pod_int.png", (0.0, -3.6, 1.95), (0, 1.5, 1.2), lens=16, interior_light=True,
                           sun=1.0)
    for name, fn in (("pod_locker", locker), ("pod_workbench", workbench), ("pod_bunk", bunk)):
        if only and only != name:
            continue
        lib.reset()
        hs.setup_materials()
        hs.CTX["weather"] = 0.15
        obj = fn()
        print("FIXTURE %s tris: %d" % (name, hs.tri_count([obj])))
        if out:
            lib.export_glb(os.path.join(out, name + ".glb"))
        if renders:
            render_preview([obj], renders, name + ".png", (1.8, -2.6, 1.7), (0, 0, 0.9), lens=40)


if __name__ == "__main__":
    main()
