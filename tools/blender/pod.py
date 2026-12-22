"""Builds the survivors' escape pod (the first home) and its fixtures, exported as .glb.

Run headless (Blender 4.x):
    blender -b -P tools/blender/pod.py -- --out assets/models/props --renders DIR

Writes:
- escape_pod.glb: objects "Pod" (shell, interior and exterior detail, one mesh), "Glass" (window panes,
  drawn translucent by the game) and "Collision" (low-poly walls, floor, roof, ramp and furniture
  blocks; the game builds a trimesh from it and never draws it).
- pod_debris.glb: loose crash debris the game scatters round the pod, one object each, origin on the
  ground: "ShieldChunk" (a broken-off slab of heat shield), "ChuteLid" (the jettisoned parachute bay
  cover), "Panel" (a torn hull panel), "WorkLight" (a portable lamp knocked onto the dirt), "FusedGlass"
  (a puddle of glassy fused sand) and "Clods" (thrown soil and stones).
- lost_pod.glb: the "lost_pod" landmark (game/environment/landmark_builder.gd), a second pod from the same
  ship, long abandoned: same objects as escape_pod.glb, the door gone, the cabin empty, moss-grown.
- pod_locker.glb, pod_workbench.glb, pod_bunk.glb: the functional fixtures. They are build pieces the
  host places inside the pod (BuildConfig.pod_fixtures), so they replicate and save like any other
  piece; each exports one object with its origin on the floor at its centre and its front at -Y.

Look: a ten-sided lander that has just crash-landed: clean ivory spacecraft paint with crisp panel
lines, an orange band and original agency-style markings (an emblem, a roll-pattern checker on the
crown, hazard chevrons), and the crash on top of that: a charred black heat shield with a chunk broken
off, scorch streaks running back from it, dents, a torn and a crumpled panel, a cracked porthole, a
bent beacon mast and a snapped whip antenna, a dangling cable, the parachute bay popped open with its
risers draped over the side toward the torn drogue chute on the ground (the game lays the chute out),
soil heaped against the side it dug in on and the hatch door slumped crookedly onto the dirt.
Inside: plated floor, padded wall liner, a ceiling of light panels (one torn down, its cables
sparking), a red emergency lamp over the hatch, two crash seats, a med/O2 station, a wall console
with a cracked screen, a supply shelf, a cargo net and supplies slid to the low side.

The pod is modelled upright; the game rolls it TILT_DEG onto its -X side (Blender and Godot +X) about
the hatch axis, pivoting on the floor centre (GameEnvironment.get_pod_transform), and digs the crater
and skid furrow into the terrain (GameEnvironment._pod_crater). crater() below mirrors that terrain
offset (flat crash pad, no noise) so soil heaps and the slumped ramp meet the ground: keep
CRATER_* / TILT_DEG in step with game/environment/environment_config.gd `pod_tilt_deg`, `pod_crater_*`,
`pod_furrow_*` and `pod_bow_berm`.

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
from machine_kit import (  # noqa: E402
    ALLOY, AMBER, BARE, BONE, FRAME, GLASS, MATTE, METAL, ORANGE, STEEL, VOID, Kit, face, top)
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

TILT_DEG = 9.0               # roll onto the -X side (config pod_tilt_deg)
CRATER_DEPTH = 0.35          # pod_crater_depth
CRATER_R = (3.0, 5.5)        # pod_crater_radius
FURROW_LEN = 24.0            # pod_furrow_length / _depth / _width / _taper / _berm
FURROW_DEPTH = 0.55
FURROW_W = 3.2
FURROW_TAPER = 0.6
FURROW_START = (1.5, 4.5)    # pod_furrow_start
FURROW_BERM = (0.45, 2.4)
BOW_BERM = (0.8, 7.0, 2.5)   # pod_bow_berm
# Model frame -> level "ground frame" (origin on the ground at the pod centre, axes as in the model).
TILT = (Matrix.Translation((0, 0, FLOOR_Z)) @ Matrix.Rotation(math.radians(TILT_DEG), 4, Vector((0, -1, 0)))
        @ Matrix.Translation((0, 0, -FLOOR_Z)))
TILT_INV = TILT.inverted()


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def _bump(v, centre, half):
    q = max(0.0, min(1.0, 1.0 - ((v - centre) / half) ** 2))
    return q * q


def crater(s, t):
    """GameEnvironment._pod_crater without the noise: s along +X (the furrow), t toward the hatch."""
    r = math.hypot(s, t)
    out = 0.0
    if s > 0.0:
        k = s / FURROW_LEN
        along = (1.0 - smoothstep(0.3, 1.0, k)) * smoothstep(FURROW_START[0], FURROW_START[1], s)
        width = FURROW_W * (1.0 + (FURROW_TAPER - 1.0) * min(k, 1.0))
        at = abs(t)
        out -= FURROW_DEPTH * along * (1.0 - smoothstep(width * 0.35, width, at))
        out += FURROW_BERM[0] * along * _bump(at, width + FURROW_BERM[1] * 0.5, FURROW_BERM[1])
    front = 1.0 - smoothstep(-0.95, -0.1, s / max(r, 0.001))
    out += BOW_BERM[0] * front * _bump(r, BOW_BERM[1], BOW_BERM[2])
    bed = -CRATER_DEPTH + s * math.tan(math.radians(TILT_DEG))
    w = 1.0 - smoothstep(CRATER_R[0], CRATER_R[1], r)
    return out + (bed - out) * w


def ground_z(x, y):
    """Ground height at ground-frame x, y (Blender axes; the hatch is -Y), relative to the pod origin."""
    return crater(x, -y) - crater(0.0, 0.0)


def tilt_back(obj):
    """Moves a part modelled in the level ground frame into the (upright) model frame."""
    obj.data.transform(TILT_INV)
    return obj


def to_godot(p):
    """Blender model point -> Godot pod-model frame (for PodLights / PoiBuilder constants)."""
    return (round(p[0], 3), round(p[2], 3), round(-p[1], 3))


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


# Warm ivory, not neutral white: neutral pale grey under the violet sky light read as bare aluminium.
IVORY = (0.92, 0.89, 0.81)
IVORY_SHADE = (0.87, 0.84, 0.77)   # panel-to-panel variation stays subtle (a strong one reads as metal plates)
HULL_PAINT = (0.72, 0.0)      # spacecraft paint: dielectric, rough satin (0.5 mirrored the sky like metal)
SHIELD_BLACK = (0.07, 0.07, 0.075)
SHIELD_CHAR = (0.17, 0.16, 0.16)
# Dents (face, u, z, radius, depth) and the crumpled panel (face, u, z, radius) of the outer walls.
DENTS = ((1, 0.3, 1.25, 0.45, 0.07), (9, 0.55, 2.05, 0.35, 0.05))
CRUMPLE = (8, 0.45, 0.75, 0.7)
TORN_FACE = 2                 # its lower right panel is torn open
TORN_CELL = (1, 1)
TORN_Z = (0.9, 1.75)
SHIELD_BREAK = {(3, 2), (4, 2), (4, 1), (5, 2), (3, 1)}   # heat-shield cells broken off (segment, row)
CHUTE_SIDE = Vector((math.cos(math.radians(31.0)), math.sin(math.radians(31.0)), 0.0))        # risers go over this side to the chute


def streaks(co, seed=0.0):
    """0..1 scorch: re-entry streaks rising from the heat shield and swept back along the skid (+X),
    ragged and localised so most of the white stays clean."""
    a = math.atan2(co.y, co.x)
    z = co.z - Z0
    # Streak lanes: noise across the lane coordinate, slanted back toward +X as they rise.
    lane = a * 5.0 + z * 0.55 * (1.0 if co.y < 0 else -1.0) * max(0.0, co.x / R)
    lanes = max(0.0, noise.noise(Vector((lane, seed * 0.3, 0.5))) - 0.1)   # few, narrow lanes
    reach = 0.35 + 1.4 * max(0.0, noise.noise(Vector((a * 2.3, 1.7, seed))) + 0.2)
    rise = max(0.0, 1.0 - z / reach)
    base = max(0.0, 1.0 - z / 0.38)
    lead = 0.55 + 0.45 * max(0.0, -co.x / R)
    return min(1.0, base * base * 0.85 + lanes * 2.2 * rise * lead)


def hull_paint(seed=0.0):
    """Clean ivory spacecraft paint, the orange band, and localised scorch streaks from the shield."""
    def fn(co, n):
        ctr = hs.CTX["center"]
        tint = noise.noise(Vector((ctr.x * 1.7, ctr.y * 1.7, ctr.z * 1.3)) + Vector((seed, 0, 0)))
        c = lerp3(IVORY, IVORY_SHADE, max(0.0, tint) * 0.6)
        if BAND_Z[0] <= ctr.z <= BAND_Z[1] and abs(n.z) < 0.7:
            c = hs.ORANGE
        burn = streaks(co, seed)
        c = lerp3(c, hs.SOOT, min(1.0, burn * 1.4) * 0.35)
        c = lerp3(c, hs.SCORCH, max(0.0, burn - 0.35) * 1.4)
        if n.z > 0.6:
            c = lerp3(c, hs.DUST, 0.18)
        return (*c, 0.0)
    return fn


def refine(obj, centre, radius, passes=2):
    """Subdivides the edges near `centre` (so a dent there has vertices to bend), leaving the rest."""
    centre = Vector(centre)
    for _ in range(passes):
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        edges = [e for e in bm.edges if min((v.co - centre).length for v in e.verts) < radius * 1.2]
        if edges:
            bmesh.ops.subdivide_edges(bm, edges=edges, cuts=1, use_grid_fill=True)
        bm.to_mesh(obj.data)
        bm.free()
    return obj


def dent(obj, centre, normal, radius, depth, rough=0.0):
    """Pushes the mesh in along -normal round `centre` (smooth falloff; `rough` adds crumple creases)."""
    centre, normal = Vector(centre), Vector(normal).normalized()
    for v in obj.data.vertices:
        d = v.co - centre
        dl = (d - normal * d.dot(normal)).length
        if dl < radius:
            k = (1.0 - (dl / radius) ** 2) ** 2
            crease = 1.0 + rough * noise.noise(v.co * 7.0) if rough > 0.0 else 1.0
            v.co -= normal * depth * k * crease
    return obj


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
            holes = {TORN_CELL} if k == TORN_FACE else set()
        plate = plate_grid(lambda u, v, k=k: wall_point(k, u, v, AP), us, vs, holes, inset=0.022, depth=0.012,
                           thickness=WALL_T)
        dents = [d for d in DENTS if d[0] == k]
        for _, u, z, rad, depth in dents:
            refine(plate, wall_point(k, u, z, AP), rad, passes=2)
            dent(plate, wall_point(k, u, z, AP), radial(k), rad, depth)
        if k == CRUMPLE[0]:
            _, u, z, rad = CRUMPLE
            refine(plate, wall_point(k, u, z, AP), rad, passes=2)
            dent(plate, wall_point(k, u, z, AP), radial(k), rad, 0.16, rough=0.9)
            dent(plate, wall_point(k, u + 0.25, z + 0.35, AP), radial(k), rad * 0.6, 0.08, rough=1.2)
        parts.append(P(plate, hull_paint(k * 0.37), HULL_PAINT))
    parts += torn_panel()
    parts += markings()
    return parts


def torn_panel():
    """The torn-open panel: a curled flap peeled off the hole, dark frame and wiring behind it."""
    parts = []
    k = TORN_FACE
    r0, t0 = radial(k), tangent(k)
    w = face_width(AP) * 0.5
    z0, z1 = TORN_Z
    # Backing: the pod's structure between the skin and the liner (dark, with a rib and a pipe).
    centre = wall_point(k, 0.75, (z0 + z1) * 0.5, AP - 0.12)
    rot = (0, 0, ang(k) + math.pi * 0.5)
    parts.append(P(box(centre, (w, 0.04, z1 - z0), rot=rot), hs.BLACK, hs.METAL))
    parts.append(P(box(wall_point(k, 0.72, (z0 + z1) * 0.5, AP - 0.07), (0.06, 0.1, z1 - z0), rot=rot), hs.GUNMETAL,
                   hs.METAL))
    parts.append(P(tube(wall_point(k, 0.52, 1.1, AP - 0.06), wall_point(k, 0.98, 1.45, AP - 0.06), 0.03, verts=8),
                   hs.COPPER, hs.METAL))
    # Flap hinged on the hole's left edge, swung out and curled, its free edge ragged.
    random.seed(21)
    rag = [random.uniform(-0.12, 0.04) for _ in range(5)]

    def flap(u, v):
        z = z0 + (z1 - z0) * v
        a = math.radians(30.0) + u * u * math.radians(70.0) + v * math.radians(12.0)
        span = w * u * (1.0 + (rag[int(v * 4.0 + 0.5)] if u >= 0.999 else 0.0))
        return wall_point(k, 0.5, z, AP) + (t0 * math.cos(a) + r0 * math.sin(a)) * span
    sheet = plate_grid(flap, [0.0, 0.25, 0.5, 0.75, 1.0], [0.0, 0.25, 0.5, 0.75, 1.0], inset=0.0, thickness=0.03,
                       panel_inset=False)
    parts.append(P(sheet, hull_paint(7.0), hs.PAINT_WORN))
    # Cut wires poking out, and one cable hanging out of the hole to the dirt.
    for i, col in enumerate((hs.ORANGE, hs.BLACK, (0.2, 0.45, 0.5))):
        a = wall_point(k, 0.6 + i * 0.1, z0 + 0.25 + i * 0.15, AP - 0.08)
        parts.append(P(cable([a, a + r0 * 0.18 + Vector((0, 0, 0.05)), a + r0 * 0.3 - Vector((0, 0, 0.12))], 0.012,
                             verts=5, steps=4), col, hs.RUBBER))
    top = wall_point(k, 0.8, z0 + 0.08, AP + 0.02)
    g = TILT @ (top + r0 * 0.7)
    end = TILT_INV @ Vector((g.x, g.y, ground_z(g.x, g.y) + 0.03))
    g2 = TILT @ (top + r0 * 1.2 + t0 * 0.4)
    end2 = TILT_INV @ Vector((g2.x, g2.y, ground_z(g2.x, g2.y) + 0.03))
    parts.append(P(cable([top, top + r0 * 0.3 - Vector((0, 0, 0.35)), end, end2], 0.022, verts=6, steps=6),
                   hs.BLACK, hs.RUBBER))
    print("POD torn panel spark (blender):", to_godot(wall_point(k, 0.75, z0 + 0.3, AP)))
    return parts


def decal(k, u, z, size, color, rm=HULL_PAINT, rot_y=0.0, lift=0.004):
    """A thin painted marking on outer wall face k (`size` = width, height), proud of the skin."""
    m = frame(k, AP + lift, z)
    t = face_width(AP) * (u - 0.5)
    m = m @ Matrix.Translation((-t, 0, 0)) @ Matrix.Rotation(rot_y, 4, "Y")
    return P(hs.place(box((0, 0, 0), (size[0], 0.006, size[1])), m), color, rm)


def markings():
    """Original agency-style markings: an emblem roundel, a black ID stripe, hazard chevrons by the hatch."""
    parts = []
    # Emblem on face 1: an orange roundel with a black arrowhead (made of three slanted bars).
    m = frame(1, AP + 0.004, 1.95) @ Matrix.Translation((0.12, 0, 0)) @ Matrix.Rotation(-math.pi * 0.5, 4, "X")
    disc = tube((0, 0, -0.003), (0, 0, 0.003), 0.26, verts=24)
    parts.append(P(hs.place(disc, m), hs.ORANGE, hs.PAINT))
    ring_o = hs.ring((0, 0, 0.004), 0.3, 0.265, 0.006, verts=24)
    parts.append(P(hs.place(ring_o, m), hs.BLACK, hs.PAINT))
    for rot, off in ((0.5, (-0.06, 0.0)), (-0.5, (0.06, 0.0))):
        bar = box((off[0], off[1], 0.006), (0.07, 0.3, 0.006), rot=(0, 0, rot))
        parts.append(P(hs.place(bar, m), IVORY, hs.PAINT))
    # Black ID stripe with tick marks down face 9.
    parts.append(decal(9, 0.3, 1.55, (0.09, 1.6), hs.BLACK))
    for i in range(5):
        parts.append(decal(9, 0.36, 0.95 + i * 0.3, (0.07, 0.03), hs.BLACK))
    # Hazard chevrons either side of the hatch, low down.
    for side, k in ((-1, 9), (1, 1)):
        for i in range(3):
            parts.append(decal(k, 0.5 - side * 0.32, 0.55 + i * 0.16, (0.28, 0.05), hs.ORANGE, rot_y=side * 0.6))
    return parts


def roof():
    parts = []
    for k in range(N):
        def corner(u, v, k=k):
            return wall_point(k, u, Z1 + (Z2 - Z1) * v, AP + (AP2 - AP) * v)
        plate = plate_grid(corner, [0.0, 0.5, 1.0], [0.0, 0.55, 1.0], inset=0.022, depth=0.012, thickness=WALL_T)
        parts.append(P(plate, hull_paint(5 + k * 0.21), HULL_PAINT))
    # Crown: collar and a squat drum with a black-and-white roll-pattern checker; the parachute bay's
    # lid has been blown off (it lies in the dirt) and the risers spill out of the open bay.
    parts.append(P(hs.ring((0, 0, Z2 + 0.03), R2 + 0.02, 1.15, 0.12, verts=N * 2), hs.GUNMETAL, hs.METAL))
    drum = plate_grid(lambda u, v: Vector((1.15 * math.cos(u * math.tau), 1.15 * math.sin(u * math.tau),
                                           Z2 + (CROWN_Z - Z2) * v)),
                      [i / 8 for i in range(9)], [0.0, 0.5, 1.0], inset=0.008, depth=0.004, thickness=0.06,
                      offset=1.0)

    def checker(co, n):
        ctr = hs.CTX["center"]
        a = (math.atan2(ctr.y, ctr.x) / math.tau) % 1.0
        upper = ctr.z > (Z2 + CROWN_Z) * 0.5
        dark = (int(a * 8.0) % 2 == 0) != upper
        c = hs.BLACK if dark and abs(n.z) < 0.6 else IVORY
        return (*lerp3(c, hs.SOOT, streaks(co) * 0.3), 0.0)
    parts.append(P(drum, checker, hs.PAINT))
    parts.append(P(hs.ring((0, 0, CROWN_Z + 0.02), 1.22, 0.55, 0.06, verts=20), hs.HULL_DARK, hs.METAL))
    parts.append(P(tube((0, 0, CROWN_Z - 0.2), (0, 0, CROWN_Z + 0.01), 0.55, verts=20), hs.BLACK, hs.METAL))
    # Riser bundle: out of the bay, over the crown edge on the chute side, down the wall and off the hull.
    side = CHUTE_SIDE
    perp = Vector((-side.y, side.x, 0.0))
    anchor = side * (R + 0.35) + Vector((0, 0, 0.75))
    for i in range(3):
        o = perp * (i - 1) * 0.07
        pts = [Vector((0, 0, CROWN_Z + 0.08)) + o * 0.5, side * 0.9 + o + Vector((0, 0, CROWN_Z + 0.12)),
               side * (R2 + 0.15) + o + Vector((0, 0, Z2 + 0.06)), side * (AP + 0.12) + o + Vector((0, 0, Z1 + 0.05)),
               side * (AP + 0.16) + o + Vector((0, 0, 1.7)), anchor + o * 0.3]
        parts.append(P(cable(pts, 0.022, verts=4, steps=3), hs.ORANGE if i != 1 else IVORY, hs.CLOTH))
    print("POD chute riser anchor (blender):", to_godot(anchor))
    # Torn riser stubs on the other side.
    for i in range(2):
        a = math.pi + 0.5 + i * 0.9
        d = Vector((math.cos(a), math.sin(a), 0))
        p0 = d * 0.6 + Vector((0, 0, CROWN_Z + 0.06))
        parts.append(P(cable([p0, d * 1.1 + Vector((0, 0, CROWN_Z + 0.04)), d * 1.4 + Vector((0, 0, Z2 - 0.02))],
                             0.02, verts=5, steps=4), hs.ORANGE, hs.CLOTH))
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
    # The rib at the crumpled corner is bent in with the panel.
    _, u, z, rad = CRUMPLE
    corner_p = wall_point(CRUMPLE[0], 1.0, z, AP)
    refine(ribs, corner_p, rad, passes=2)
    dent(ribs, corner_p, radial(CRUMPLE[0]), rad * 0.8, 0.1)
    P(ribs, hull_paint(2.2), HULL_PAINT)
    riv = hs.rivets(riv_pts, lambda p: Vector((p.x, p.y, 0)), r=0.02)
    P(riv, hs.weathered(hs.HULL_GREY, scorch=0.3, seed=1.0), hs.METAL)
    return [ribs, riv]


def heat_shield():
    """Charred black ablative shield; a chunk on the furrow side has broken off (it lies in the furrow),
    showing the dark structure and splintered slivers at the break."""
    parts = []
    segs = N * 2
    a0 = -math.pi * 0.5 + HALF

    def corner(u, v):
        a = a0 + u * math.tau
        r = 2.55 + (2.92 - 2.55) * v
        z = -0.4 + (Z0 + 0.06 + 0.4) * v
        return Vector((r * math.cos(a), r * math.sin(a), z))
    us = [i / segs for i in range(segs + 1)]
    shield = plate_grid(corner, us, [0.0, 0.35, 0.7, 1.0], holes=SHIELD_BREAK, inset=0.03, depth=0.02, thickness=0.12)

    def charred(co, n):
        c = lerp3(SHIELD_BLACK, SHIELD_CHAR, max(0.0, noise.noise(co * 2.2)) * 1.4)
        c = lerp3(c, (0.3, 0.2, 0.15), max(0.0, noise.noise(co * 5.0 + Vector((2, 0, 0))) - 0.4) * 1.2)
        return (*c, 0.0)
    parts.append(P(shield, charred, (0.9, 0.05)))
    lip = hs.ring((0, 0, Z0 + 0.02), 2.98, 2.55, 0.1, verts=segs)
    parts.append(P(lip, hs.weathered(hs.GUNMETAL, scorch=0.7, seed=2.0), hs.METAL))
    # Exposed structure behind the break and splintered slivers along its edge.
    a_mid = a0 + 4.5 / segs * math.tau
    d = Vector((math.cos(a_mid), math.sin(a_mid), 0))
    parts.append(P(box(d * 2.5 + Vector((0, 0, -0.05)), (0.08, 1.7, 0.5), rot=(0, 0, a_mid)), hs.GUNMETAL, hs.METAL))
    random.seed(5)
    for i in range(7):
        a = a_mid + random.uniform(-0.3, 0.3)
        dd = Vector((math.cos(a), math.sin(a), 0))
        z = random.uniform(-0.2, 0.1)
        p = dd * random.uniform(2.6, 2.85) + Vector((0, 0, z))
        sliver = box(p, (0.05, random.uniform(0.15, 0.3), random.uniform(0.04, 0.08)),
                     rot=(random.uniform(-0.6, 0.6), random.uniform(-0.4, 0.4), a + random.uniform(-0.8, 0.8)))
        parts.append(P(sliver, charred, (0.9, 0.05)))
    print("POD shield break smoke (blender):", to_godot(d * 2.95 + Vector((0, 0, 0.1))))
    return parts


def soil_heaps():
    """Soil the pod bulldozed and heaped against its leading (-X, low) side as it dug in, plus clods
    thrown onto the shield lip. Modelled level in the ground frame, sitting on the crater."""
    random.seed(11)
    parts = []
    for i in range(9):
        a = math.pi + random.uniform(-1.05, 1.05)
        r = random.uniform(2.85, 3.3)
        s = random.uniform(0.6, 1.0) * (1.0 - 0.35 * abs(a - math.pi))
        x, y = math.cos(a) * r, math.sin(a) * r
        # Broken slabs of ploughed earth, not smooth mounds: a big fractured chunk with a smaller one
        # tipped against it (own RNG, so heap_collision's layout from the shared sequence still matches).
        rng = random.Random(100 + i)
        gz = ground_z(x, y)
        big = chunk((x, y, gz - s * 0.15), (s * 1.3, s * 0.9, s * 0.8), yaw=a + math.pi * 0.5, cuts=6, flat=0.35,
                    jitter=0.1, subdiv=2, rng=rng)
        parts.append(tilt_back(hs.applied(P(big, clod_paint(CLOD_DIRT, i * 5.1), (0.95, 0.0)))))
        side = rng.uniform(-1.0, 1.0)
        ox, oy = math.cos(a + math.pi * 0.5) * side * s, math.sin(a + math.pi * 0.5) * side * s
        small = chunk((x + ox - math.cos(a) * s * 0.5, y + oy - math.sin(a) * s * 0.5, gz - s * 0.05),
                      (s * 0.6, s * 0.5, s * 0.45), yaw=rng.uniform(0, 6.3), cuts=5, rng=rng)
        parts.append(tilt_back(hs.applied(P(small, clod_paint(CLOD_DIRT, 9.0 + i * 2.3), (0.95, 0.0)))))
    # Stones in the heap.
    for i in range(6):
        a = math.pi + random.uniform(-0.9, 0.9)
        r = random.uniform(3.0, 3.9)
        x, y = math.cos(a) * r, math.sin(a) * r
        sz = random.uniform(0.12, 0.25)
        st = chunk((x, y, ground_z(x, y)), (sz, sz * 0.8, sz * 0.6), yaw=random.uniform(0, 6), cuts=7)
        parts.append(tilt_back(hs.applied(P(st, clod_paint(CLOD_STONE, i), (0.85, 0.0)))))
    # Broken clods thrown up onto and round the heaps (after the stones: the heap layout above, which
    # heap_collision mirrors, keeps its random sequence).
    for i in range(14):
        a = math.pi + random.uniform(-1.2, 1.2)
        r = random.uniform(2.9, 4.4)
        x, y = math.cos(a) * r, math.sin(a) * r
        sz = random.uniform(0.07, 0.2)
        cl = chunk((x, y, ground_z(x, y) + (0.25 if r < 3.5 else 0.0)), (sz * 1.3, sz, sz * 0.6), yaw=random.uniform(0, 6))
        parts.append(tilt_back(hs.applied(P(cl, clod_paint(CLOD_DIRT, 40.0 + i), (0.95, 0.0)))))
    return parts


def heap_collision():
    """Coarse collision lumps for the soil heaps (same seed and layout as soil_heaps)."""
    random.seed(11)
    parts = []
    for i in range(9):
        a = math.pi + random.uniform(-1.05, 1.05)
        r = random.uniform(2.85, 3.3)
        s = random.uniform(0.6, 1.0) * (1.0 - 0.35 * abs(a - math.pi))
        x, y = math.cos(a) * r, math.sin(a) * r
        c = Vector((x, y, ground_z(x, y) + s * 0.1))
        lump = lib.blob(tuple(c), (s * 1.2, s * 0.75, s * 0.65), None, yaw=a + math.pi * 0.5, segments=6, rings=3)
        parts.append(tilt_back(hs.applied(lump)))
    return parts


def ramp_patch():
    """The hatch door, hinged at the sill and slumped onto the dirt with a kink and a twist: returns
    (corner(u, v) in the model frame, ground-frame end points). u across (-1..1 -> 0..1), v from the sill."""
    r0, t0 = radial(0), tangent(0)
    hinge_l = TILT @ (r0 * (AP + 0.02) - t0 * HATCH_HALF + Vector((0, 0, FLOOR_Z)))
    hinge_r = TILT @ (r0 * (AP + 0.02) + t0 * HATCH_HALF + Vector((0, 0, FLOOR_Z)))
    ends = []
    for h, skew in ((hinge_l, 0.18), (hinge_r, -0.05)):
        e = h + Vector((0, -RAMP_LEN * 0.97, 0)) + Vector((skew, 0, 0))
        e.z = ground_z(e.x, e.y) + 0.04
        ends.append(e)

    def corner(u, v):
        a = hinge_l.lerp(hinge_r, u)
        b = ends[0].lerp(ends[1], u)
        p = a.lerp(b, v)
        # Kinked: the first third stays nearly level, then it folds down to the dirt; the right side
        # buckled up a little where the strut broke.
        p.z += math.sin(min(1.0, v / 0.85) * math.pi) * 0.09 + u * v * (1.0 - v) * 0.12
        return TILT_INV @ p
    return corner


def hatch(door=True):
    """Doorway frame with hazard stripes (one jamb bent in), the hatch door slumped crookedly onto the
    dirt as a ramp, one strut snapped and dangling. door=False: the frame only (the door is gone)."""
    parts = []
    r0, t0 = radial(0), tangent(0)
    out = AP + 0.03
    blocks = []
    n_side = 9
    for side in (-1, 1):
        for i in range(n_side):
            z0 = FLOOR_Z + (HATCH_TOP - FLOOR_Z) * i / n_side
            z1 = FLOOR_Z + (HATCH_TOP - FLOOR_Z) * (i + 1) / n_side
            bend = (i / n_side) ** 2 * 0.07 if side > 0 else 0.0
            c = r0 * (out + bend) + t0 * side * (HATCH_HALF + 0.07 - bend * 0.4) + Vector((0, 0, (z0 + z1) * 0.5))
            b = box(c, (0.13, 0.07, z1 - z0), rot=(0, 0, ang(0) + math.pi * 0.5 + bend * 2.0))
            blocks.append(P(b, hs.ORANGE if i % 2 == 0 else hs.BLACK, hs.PAINT_WORN))
    n_top = 7
    for i in range(n_top):
        u = -HATCH_HALF - 0.13 + (2 * HATCH_HALF + 0.26) * (i + 0.5) / n_top
        lift = max(0.0, u) * 0.06
        c = r0 * (out + lift) + t0 * u + Vector((0, 0, HATCH_TOP + 0.065))
        b = box(c, ((2 * HATCH_HALF + 0.26) / n_top, 0.07, 0.13), rot=(0, 0, ang(0) + math.pi * 0.5))
        blocks.append(P(b, hs.BLACK if i % 2 == 0 else hs.ORANGE, hs.PAINT_WORN))
    parts.extend(blocks)
    depth = AP - LINER
    mid = AP - depth * 0.5
    for side in (-1, 1):
        c = r0 * mid + t0 * side * (HATCH_HALF + 0.01) + Vector((0, 0, (FLOOR_Z + HATCH_TOP) * 0.5))
        parts.append(P(box(c, (0.03, depth + 0.02, HATCH_TOP - FLOOR_Z), rot=(0, 0, ang(0) + math.pi * 0.5)),
                       hs.GUNMETAL, hs.METAL))
    c = r0 * mid + Vector((0, 0, HATCH_TOP - 0.01))
    parts.append(P(box(c, (2 * HATCH_HALF + 0.04, depth + 0.02, 0.03), rot=(0, 0, ang(0) + math.pi * 0.5)),
                   hs.GUNMETAL, hs.METAL))
    c = r0 * (AP - depth * 0.5 + 0.02) + Vector((0, 0, FLOOR_Z - 0.01))
    parts.append(P(box(c, (2 * HATCH_HALF, depth + 0.1, 0.04), rot=(0, 0, ang(0) + math.pi * 0.5), bev=0.008),
                   hs.HULL_DARK, hs.METAL))
    # Grab handles beside the doorway.
    for side in (-1, 1):
        base = r0 * (AP + 0.02) + t0 * side * (HATCH_HALF + 0.32)
        pts = [base + Vector((0, 0, 1.1)), base + r0 * 0.1 + Vector((0, 0, 1.15)), base + r0 * 0.1 + Vector((0, 0, 1.85)),
               base + Vector((0, 0, 1.9))]
        parts.append(P(cable(pts, 0.018, verts=6, steps=4), hs.ORANGE, hs.PAINT_WORN))
    if not door:
        return parts
    # The slumped door.
    corner = ramp_patch()
    us = [0.0, 0.25, 0.5, 0.75, 1.0]
    vs = [0.0, 0.15, 0.33, 0.5, 0.66, 0.83, 1.0]
    slab = plate_grid(corner, us, vs, inset=0.0, thickness=0.09, offset=1.0, panel_inset=False)
    door = hs.weathered(IVORY, scorch=0.25, seed=3.0)

    def door_paint(co, n):
        c = door(co, n)
        return (*lerp3(c[:3], hs.SOIL, max(0.0, 0.25 - co.z) * 1.6), 0.0)
    parts.append(P(slab, door_paint, hs.PAINT_WORN))

    def frame_at(u, v, lift):
        p = corner(u, v)
        du = (corner(min(1.0, u + 0.02), v) - corner(max(0.0, u - 0.02), v)).normalized()
        dv = (corner(u, min(1.0, v + 0.02)) - corner(u, max(0.0, v - 0.02))).normalized()
        nz = du.cross(dv).normalized()
        if nz.z < 0:
            nz = -nz
        m = Matrix((du, nz.cross(du), nz)).transposed().to_4x4()
        m.translation = p + nz * lift
        return m
    for i in range(7):
        v = (0.18 + i * 0.27) / RAMP_LEN
        tr = box((0, 0, 0), (2 * HATCH_HALF - 0.3, 0.06, 0.025), bev=0.006)
        parts.append(P(hs.place(tr, frame_at(0.5, v, 0.012)), hs.GUNMETAL, hs.RUBBER))
    for su in (0.06, 0.94):
        for i in range(8):
            v = (i + 0.5) / 8
            b = box((0, 0, 0), (0.1, RAMP_LEN / 8, 0.02))
            parts.append(P(hs.place(b, frame_at(su, v, 0.01)), hs.ORANGE if i % 2 == 0 else hs.BLACK, hs.PAINT_WORN))
    # Hinge barrels; the left strut holds, the right one snapped and hangs from the wall.
    for side, u in ((-1, 0.1), (1, 0.9)):
        a = corner(u, 0.0) - Vector((0, 0, 0.03))
        parts.append(P(tube(a - t0 * 0.12, a + t0 * 0.12, 0.06, verts=10), hs.GUNMETAL, hs.METAL))
    p_wall = r0 * (AP + 0.06) - t0 * (HATCH_HALF + 0.2) + Vector((0, 0, FLOOR_Z + 0.75))
    p_ramp = corner(0.02, 0.45) + Vector((0, 0, 0.02))
    parts.append(P(tube(p_wall, p_wall.lerp(p_ramp, 0.55), 0.035, verts=8), hs.GUNMETAL, hs.METAL))
    parts.append(P(tube(p_wall.lerp(p_ramp, 0.5), p_ramp, 0.022, verts=8), (0.75, 0.75, 0.72), (0.2, 0.95)))
    p_wall = r0 * (AP + 0.06) + t0 * (HATCH_HALF + 0.2) + Vector((0, 0, FLOOR_Z + 0.75))
    snap = p_wall + r0 * 0.12 + Vector((0, 0, -0.6))
    parts.append(P(tube(p_wall, snap, 0.035, verts=8), hs.GUNMETAL, hs.METAL))
    rod_a = corner(0.97, 0.5) + Vector((0, 0, 0.03))
    parts.append(P(tube(rod_a, rod_a + t0 * 0.15 - r0 * 0.45, 0.022, verts=8), (0.75, 0.75, 0.72), (0.2, 0.95)))
    return parts


CRACKED_WINDOW = 3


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
        depth = AP - LINER
        mid = AP - depth * 0.5
        for side in (-1, 1):
            c = r0 * mid + t0 * side * (WIN_HALF + 0.01) + Vector((0, 0, zc))
            parts.append(P(box(c, (0.02, depth, 2 * hz), rot=rot), hs.HULL_DARK, hs.METAL))
            c = r0 * mid + Vector((0, 0, zc + side * (hz + 0.01)))
            parts.append(P(box(c, (2 * WIN_HALF + 0.04, depth, 0.02), rot=rot), hs.HULL_DARK, hs.METAL))
        glass.append(box(r0 * (AP - 0.05) + Vector((0, 0, zc)), (2 * WIN_HALF, 0.02, 2 * hz), rot=rot))
        if k == CRACKED_WINDOW:
            # A star of cracks from an impact point, on the outside of the pane.
            random.seed(9)
            hit = Vector((0.12, zc + 0.1))
            for i in range(9):
                a = i * math.tau / 9 + random.uniform(-0.25, 0.25)
                ln = random.uniform(0.12, 0.42)
                p0 = Vector((hit.x, hit.y))
                for seg in range(2):
                    d = Vector((math.cos(a), math.sin(a))) * ln * 0.5
                    p1 = p0 + d
                    p1.x = max(-WIN_HALF + 0.01, min(WIN_HALF - 0.01, p1.x))
                    p1.y = max(WIN_Z[0] + 0.01, min(WIN_Z[1] - 0.01, p1.y))
                    a0 = r0 * (AP - 0.038) + t0 * p0.x + Vector((0, 0, p0.y))
                    a1 = r0 * (AP - 0.038) + t0 * p1.x + Vector((0, 0, p1.y))
                    if (a1 - a0).length > 0.01:
                        parts.append(P(box_between(a0, a1, 0.006, 0.004, up=r0), (0.86, 0.9, 0.9), hs.GLASSY))
                    p0 = p1
                    a += random.uniform(-0.4, 0.4)
            ring_m = Matrix.Translation(r0 * (AP - 0.038) + t0 * hit.x + Vector((0, 0, hit.y)))
            parts.append(P(hs.place(hs.ring((0, 0, 0), 0.05, 0.03, 0.004, verts=10, axis=r0), ring_m), (0.86, 0.9, 0.9),
                           hs.GLASSY))
    return parts, glass


def greebles():
    parts = []
    # RCS thruster blocks on four roof faces.
    for k in (2, 4, 6, 8):
        r0, t0 = radial(k), tangent(k)
        v = 0.42
        p = wall_point(k, 0.5, Z1 + (Z2 - Z1) * v, AP + (AP2 - AP) * v)
        nrm = (r0 * (Z2 - Z1) + Vector((0, 0, AP - AP2))).normalized()
        housing = box((0, 0, 0), (0.42, 0.26, 0.2), bev=0.02)
        m = Matrix((t0, nrm.cross(t0), nrm)).transposed().to_4x4()
        m.translation = p + nrm * 0.09
        parts.append(P(hs.place(housing, m), hs.weathered(IVORY, scorch=0.15, seed=k), hs.PAINT_WORN))
        for side in (-1, 1):
            a = m @ Vector((side * 0.12, 0, 0.02))
            b = a + t0 * side * 0.16 - Vector((0, 0, 0.03))
            parts.append(P(tube(a, b, 0.035, verts=10, r2=0.06, caps=False), hs.GUNMETAL, hs.METAL))
        down = m @ Vector((0, 0, -0.02))
        parts.append(P(tube(down, down + r0 * 0.12 - Vector((0, 0, 0.12)), 0.03, verts=10, r2=0.055, caps=False),
                       hs.SOOT, hs.METAL))
    # Louvred vents low on four wall faces.
    for k in (4, 6):
        r0, t0 = radial(k), tangent(k)
        rot = (0, 0, ang(k) + math.pi * 0.5)
        c = r0 * (AP + 0.01) + Vector((0, 0, 0.62))
        parts.append(P(box(c, (0.7, 0.05, 0.34), rot=rot, bev=0.01), hs.GUNMETAL, hs.METAL))
        for i in range(5):
            cs = r0 * (AP + 0.04) + Vector((0, 0, 0.5 + i * 0.06))
            parts.append(P(box(cs, (0.62, 0.035, 0.022), rot=(0.5, 0, ang(k) + math.pi * 0.5)), hs.BLACK, hs.METAL))
    # Conduit running round the hull just under the band, broken by the hatch; torn loose at the
    # crumpled corner, where its end hangs down.
    pts = []
    for i in range(1, 2 * N):
        a = ang(0) + i * math.pi / N
        rr = (AP + 0.07) / math.cos(HALF) if i % 2 == 1 else AP + 0.07
        pts.append(Vector((math.cos(a) * rr, math.sin(a) * rr, 2.45)))
    cut = 2 * CRUMPLE[0] - 1
    parts.append(P(cable(pts[:cut], 0.035, verts=6, steps=2), hs.HULL_DARK, hs.METAL))
    parts.append(P(cable(pts[cut + 2:], 0.035, verts=6, steps=2), hs.HULL_DARK, hs.METAL))
    hang = pts[cut - 1]
    parts.append(P(cable([hang, hang + radial(CRUMPLE[0]) * 0.2 - Vector((0, 0, 0.5)),
                          hang + radial(CRUMPLE[0]) * 0.35 + tangent(CRUMPLE[0]) * 0.3 - Vector((0, 0, 1.1))],
                         0.035, verts=6, steps=5), hs.HULL_DARK, hs.METAL))
    # Beacon mast bent over in the crash: a stub, a kink, the top half leaning out over the roof edge.
    mast_base = Vector((0.55, 0.35, CROWN_Z))
    kink = mast_base + Vector((0.02, 0.0, 0.55))
    lean = Vector((0.55, 0.62, 0.55)).normalized()
    mast_top = kink + lean * 1.05
    parts.append(P(tube(mast_base, kink, 0.04, verts=8), hs.HULL_DARK, hs.METAL))
    parts.append(P(lib.blob(tuple(kink), (0.05, 0.05, 0.06), None, segments=8, rings=4), hs.HULL_DARK, hs.METAL))
    parts.append(P(tube(kink, mast_top, 0.038, verts=8), hs.HULL_DARK, hs.METAL))
    parts.append(P(tube(mast_base, mast_base + Vector((0, 0, 0.25)), 0.09, verts=10), hs.GUNMETAL, hs.METAL))
    beacon = mast_top + lean * 0.08
    parts.append(P(lib.blob(tuple(beacon), (0.09, 0.09, 0.12), None, segments=10, rings=6),
                   (lambda co, n: (*hs.RED_GLOW, 1.0)), hs.EMIT))
    parts.append(P(tube(mast_top - lean * 0.02, mast_top + lean * 0.01, 0.07, verts=10), hs.GUNMETAL, hs.METAL))
    print("POD beacon (blender):", to_godot(beacon))
    # Its cable pulled out of the mast and dangling over the edge.
    parts.append(P(cable([kink + Vector((0.03, 0, 0)), kink + Vector((0.3, 0.2, -0.3)), kink + Vector((0.5, 0.45, -0.95))],
                         0.012, verts=5, steps=6), hs.BLACK, hs.RUBBER))
    # Whip antenna snapped off: a jagged stub, the broken length lying across the roof.
    whip = Vector((-0.5, 0.45, CROWN_Z))
    parts.append(P(tube(whip, whip + Vector((0.01, 0.02, 0.28)), 0.012, verts=5), hs.BLACK, hs.METAL))
    lie = Vector((-1.25, 0.95, Z2 + 0.06))
    parts.append(P(tube(lie, lie + Vector((-0.55, 0.45, -0.38)), 0.012, verts=5), hs.BLACK, hs.METAL))
    # Dish knocked askew on its stalk.
    dish_c = Vector((-0.42, -0.55, CROWN_Z + 0.3))
    parts.append(P(tube(Vector((-0.35, -0.55, CROWN_Z)), dish_c, 0.03, verts=6), hs.HULL_DARK, hs.METAL))
    dish = hs.applied(lib.shell(tuple(dish_c + Vector((0, 0, -0.08))), (0.32, 0.32, 0.12), None, pitch=math.pi,
                                thickness=0.015, cut=0.0))
    dish.data.transform(Matrix.Translation(-dish_c))
    dish.data.transform(Matrix.Rotation(math.radians(-95), 4, "X") @ Matrix.Rotation(math.radians(30), 4, "Z"))
    dish.data.transform(Matrix.Translation(dish_c))
    dent(dish, dish_c + Vector((0.1, -0.2, 0.0)), Vector((0, -1, 0)), 0.15, 0.05)
    parts.append(P(dish, IVORY, hs.PAINT))
    return parts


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


TORN_SECTOR = 7               # its outer ceiling panel (with a light) has torn down and hangs


def ceiling():
    parts = []
    a_mid = 0.55 + (LINER + 0.02 - 0.55) * 0.5
    for k in range(N):
        def corner(u, v, k=k):
            return wall_point(k, u, CEIL_Z, 0.55 + (LINER + 0.02 - 0.55) * v)
        holes = {(0, 1)} if k == TORN_SECTOR else set()
        plate = plate_grid(corner, [0.0, 1.0], [0.0, 0.5, 1.0], holes=holes, inset=0.03, depth=0.01, thickness=0.06)
        parts.append(P(plate, (0.55, 0.56, 0.56), hs.PAINT))
        if k % 2 == 1 and k != TORN_SECTOR:
            c = radial(k) * 1.45 + Vector((0, 0, CEIL_Z - 0.03))
            frame_b = box(c, (0.36, 0.9, 0.05), rot=(0, 0, ang(k) + math.pi * 0.5), bev=0.01)
            parts.append(P(frame_b, hs.GUNMETAL, hs.METAL))
            lamp = box(c - Vector((0, 0, 0.02)), (0.28, 0.8, 0.03), rot=(0, 0, ang(k) + math.pi * 0.5))
            parts.append(P(lamp, lambda co, n: (*hs.WARM_LIGHT, 1.0 if n.z < -0.5 else 0.3), hs.EMIT))
    # The torn sector: dark ducting above the gap, the panel hanging from its inner edge (twisted, its
    # light dead) and cut cables dangling out, one of them sparking.
    k = TORN_SECTOR
    r0 = radial(k)
    parts.append(P(plate_grid(lambda u, v: wall_point(k, u, CEIL_Z + 0.22, a_mid + (LINER - a_mid) * v), [0.0, 0.5, 1.0],
                              [0.0, 1.0], inset=0.02, depth=0.01, thickness=0.03), (0.1, 0.1, 0.11), hs.METAL))
    for u in (0.02, 0.98):
        a = wall_point(k, u, CEIL_Z + 0.22, a_mid)
        b = wall_point(k, u, CEIL_Z + 0.22, LINER)
        parts.append(P(box_between(a - Vector((0, 0, 0.11)), b - Vector((0, 0, 0.11)), 0.03, 0.22), hs.GUNMETAL, hs.METAL))

    def hang(u, v):
        d = (LINER + 0.02 - a_mid) * v
        a = math.radians(38.0 + 34.0 * u)
        return wall_point(k, u, CEIL_Z, a_mid) + r0 * d * math.cos(a) - Vector((0, 0, d * math.sin(a)))
    panel = plate_grid(hang, [0.0, 0.5, 1.0], [0.0, 0.5, 1.0], inset=0.03, depth=0.01, thickness=0.06)
    parts.append(P(panel, (0.5, 0.51, 0.51), hs.PAINT))
    du = (hang(1.0, 0.4) - hang(0.0, 0.4)).normalized()
    dv = (hang(0.5, 0.6) - hang(0.5, 0.2)).normalized()
    nz = du.cross(dv).normalized()
    m = Matrix((du, dv, nz)).transposed().to_4x4()
    m.translation = hang(0.5, 0.45) + nz * 0.03
    parts.append(P(hs.place(box((0, 0, 0), (0.85, 0.36, 0.05), bev=0.01), m), hs.GUNMETAL, hs.METAL))
    parts.append(P(hs.place(box((0, 0, 0.02), (0.78, 0.28, 0.03)), m), (0.32, 0.3, 0.27), hs.GLASSY))
    random.seed(17)
    spark = None
    for i, col in enumerate((hs.ORANGE, hs.BLACK, (0.2, 0.45, 0.5), hs.BLACK)):
        a = wall_point(k, 0.2 + i * 0.2, CEIL_Z + 0.05, a_mid + 0.25 + 0.1 * (i % 2))
        drop = random.uniform(0.55, 1.0)
        b = a + r0 * random.uniform(-0.1, 0.15) - Vector((0, 0, drop))
        parts.append(P(cable([a, a.lerp(b, 0.5) + r0 * 0.08, b], 0.014, verts=5, steps=5), col, hs.RUBBER))
        if i == 0:
            spark = b
            parts.append(P(lib.blob(tuple(b), (0.02, 0.02, 0.02), None, segments=6, rings=4),
                           (lambda co, n: (1.0, 0.75, 0.4, 1.0)), hs.EMIT))
    print("POD cabin spark (blender):", to_godot(spark))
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
    # Red emergency lamp over the hatch (inside).
    m = frame(0, LINER - 0.02, (HATCH_TOP + CEIL_Z) * 0.5)
    parts.append(P(hs.place(box((0, -0.05, 0), (0.42, 0.1, 0.16), bev=0.02), m), hs.GUNMETAL, hs.METAL))
    parts.append(P(hs.place(box((0, -0.105, 0), (0.34, 0.02, 0.1), bev=0.01), m), (lambda co, n: (*hs.RED_GLOW, 1.0)),
                   hs.EMIT))
    print("POD emergency lamp (blender):", to_godot(m @ Vector((0, -0.3, 0))))
    return parts


def clutter():
    """Supplies that slid down to the low (-X) side of the cabin when the pod rolled over."""
    parts = []
    random.seed(23)
    f = FLOOR_Z

    def spot(a_deg, r):
        a = math.radians(a_deg)
        return Vector((math.cos(a) * r, math.sin(a) * r, f))
    # Ration crates (one tipped on its side, one burst open).
    for a_deg, r, size, col, tip in ((172, 1.85, (0.3, 0.24, 0.22), hs.ORANGE, 0.0),
                                     (190, 1.65, (0.26, 0.2, 0.2), (0.85, 0.85, 0.8), math.pi * 0.5),
                                     (150, 2.0, (0.24, 0.22, 0.18), (0.35, 0.45, 0.4), 0.0)):
        p = spot(a_deg, r)
        h = size[2] if tip == 0.0 else size[1]
        parts.append(P(box(p + Vector((0, 0, h * 0.5)), size, rot=(tip, 0, random.uniform(0, 3)), bev=0.012), col,
                       hs.PAINT_WORN))
    # Spilled ration packs round the burst crate.
    for i in range(6):
        p = spot(150 + random.uniform(-12, 12), 1.75 + random.uniform(-0.25, 0.2))
        parts.append(P(box(p + Vector((0, 0, 0.02)), (0.12, 0.08, 0.03), rot=(0, 0, random.uniform(0, 3)), bev=0.006),
                       (0.8, 0.78, 0.7) if i % 2 else hs.ORANGE, hs.CLOTH))
    # An O2 bottle and the extinguisher, rolled against the wall.
    p = spot(200, 2.05)
    d = Vector((math.cos(math.radians(110)), math.sin(math.radians(110)), 0))
    parts.append(P(tube(p + Vector((0, 0, 0.11)), p + Vector((0, 0, 0.11)) + d * 0.8, 0.11, verts=12), (0.9, 0.9, 0.88),
                   hs.PAINT))
    parts.append(P(tube(p + Vector((0, 0, 0.11)) + d * 0.8, p + Vector((0, 0, 0.11)) + d * 0.92, 0.06, verts=10), hs.ORANGE,
                   hs.PAINT))
    p = spot(165, 1.35)
    d = Vector((math.cos(math.radians(40)), math.sin(math.radians(40)), 0))
    parts.append(P(tube(p + Vector((0, 0, 0.07)), p + Vector((0, 0, 0.07)) + d * 0.45, 0.07, verts=12), (0.85, 0.15, 0.1),
                   hs.PAINT))
    # A kit bag and data slates scattered on the floor.
    p = spot(182, 2.0)
    parts.append(P(hs.blob(p + Vector((0, 0, 0.1)), (0.3, 0.17, 0.12), yaw=0.6, segments=10, rings=6), (0.3, 0.38, 0.36),
                   hs.CLOTH))
    for i in range(3):
        p = spot(random.uniform(140, 215), random.uniform(1.1, 1.9))
        rz = random.uniform(0, 3)
        parts.append(P(box(p + Vector((0, 0, 0.008)), (0.16, 0.22, 0.012), rot=(0, 0, rz)), hs.GUNMETAL, hs.METAL))
        parts.append(P(box(p + Vector((0, 0, 0.015)), (0.12, 0.17, 0.004), rot=(0, 0, rz)),
                       (lambda co, n: (*lerp3((0.03, 0.06, 0.07), hs.TEAL_GLOW, 0.4), 0.35 if i == 0 else 0.0)), hs.GLASSY))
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
        if side > 0:
            sm = sm @ Matrix.Rotation(0.12, 4, "Y")   # knocked crooked on its mount
        housing = hs.place(box((0, 0, 0), (0.58, 0.08, 0.4), bev=0.02), sm)
        parts.append(P(housing, hs.GUNMETAL, hs.METAL))
        screen = hs.place(box((0, -0.045, 0), (0.5, 0.01, 0.32)), sm)
        if side < 0:
            parts.append(P(screen, (lambda co, n: (*lerp3((0.03, 0.08, 0.08), hs.TEAL_GLOW, 0.75), 1.0)), hs.GLASSY))
            for j in range(4):
                bar = hs.place(box((-0.12 + 0.04 * j, -0.052, -0.08 + j * 0.05), (0.2 - 0.03 * j, 0.004, 0.02)), sm)
                parts.append(P(bar, (lambda co, n: (0.9, 1.0, 0.95, 1.0)), hs.EMIT))
            continue
        # The other screen is smashed: mostly dead, a glitched strip still lit, cracks from a blow.
        parts.append(P(screen, (lambda co, n: (0.03, 0.04, 0.05, 0.0)), hs.GLASSY))
        bar = hs.place(box((0.05, -0.052, 0.09), (0.36, 0.004, 0.025)), sm)
        parts.append(P(bar, (lambda co, n: (*lerp3((0.03, 0.06, 0.07), (0.5, 0.85, 1.0), 0.8), 0.8)), hs.EMIT))
        random.seed(13)
        hit = Vector((-0.08, -0.03))
        for i in range(8):
            a = i * math.tau / 8 + random.uniform(-0.3, 0.3)
            p0 = hit.copy()
            for seg in range(2):
                p1 = p0 + Vector((math.cos(a), math.sin(a))) * random.uniform(0.06, 0.13)
                p1.x = max(-0.24, min(0.24, p1.x))
                p1.y = max(-0.15, min(0.15, p1.y))
                if (p1 - p0).length > 0.01:
                    a0 = sm @ Vector((p0.x, -0.053, p0.y))
                    a1 = sm @ Vector((p1.x, -0.053, p1.y))
                    parts.append(P(box_between(a0, a1, 0.004, 0.003, up=sm.to_3x3() @ Vector((0, -1, 0))),
                                   (0.7, 0.75, 0.78), hs.GLASSY))
                p0 = p1
                a += random.uniform(-0.5, 0.5)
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

def collision(door=True):
    """Low-poly collision: outer and inner wall prisms with the doorway, floor, ceiling, roof, ramp,
    heat-shield skirt and blocks for the built-in furniture (the fixtures carry their own).
    door=False (the lost pod): the shell only, no ramp, soil heaps or furniture blocks."""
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
    if not door:
        return hs.plain([hs.obj_from_bm(bm, "collision_shell")], "Collision")
    # The slumped door (its top surface, following the kink, and skirts down into the dirt).
    corner = ramp_patch()
    vs = (0.0, 0.25, 0.5, 0.75, 1.0)
    lift = Vector((0, 0, 0.0))
    down = Vector((0, 0, -0.3))
    for i in range(len(vs) - 1):
        a0, a1 = corner(0.0, vs[i]) + lift, corner(1.0, vs[i]) + lift
        b0, b1 = corner(0.0, vs[i + 1]) + lift, corner(1.0, vs[i + 1]) + lift
        quad(a0, a1, b1, b0)
        quad(a0, b0, b0 + down, a0 + down)
        quad(a1, b1, b1 + down, a1 + down)
    e0, e1 = corner(0.0, 1.0) + lift, corner(1.0, 1.0) + lift
    quad(e0, e1, e1 + down, e0 + down)
    obj = hs.obj_from_bm(bm, "collision_shell")
    parts = [obj] + heap_collision()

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
    """Tall double locker (0.86 x 0.5 x 2.05): framed doors with louvres, long pulls, hinges, a keypad and
    a stencilled number each."""
    k = Kit()
    w, d, h = 0.86, 0.5, 2.05
    k.box((0, 0, h * 0.5 + 0.02), (w - 0.02, d - 0.03, h - 0.06), FRAME, rm=METAL)
    k.box((0, 0, 0.05), (w + 0.02, d + 0.02, 0.10), FRAME, bev=0.010, rm=METAL)
    k.hazard(face(0, d * 0.5 + 0.01, 0.05), 0, 0, 0.60, 0.055, 7)
    k.box((0, 0, h + 0.015), (w + 0.03, d + 0.03, 0.065), STEEL, bev=0.014, rm=METAL)
    for s in (-1, 1):
        m = face(90 * s, w * 0.5 - 0.01, h * 0.5)
        k.panels(m, d - 0.06, h - 0.22, 1, [1, 1.3, 1], BONE, t=0.012, bev=0.007)
        k.box((s * (w * 0.5 - 0.025), -d * 0.5 + 0.02, h * 0.5 + 0.02), (0.05, 0.05, h - 0.10), STEEL, bev=0.010, rm=METAL)
    f = face(0, d * 0.5 - 0.015, h * 0.5 + 0.02)
    for s in (-1, 1):
        u = s * 0.192
        k.plate(f, u, 0, 0.365, 1.84, 0.028, IVORY, bev=0.010)
        g = f @ Matrix.Translation((u, 0, 0.027))
        k.plate(g, 0, -0.40, 0.29, 0.86, 0.007, BONE, bev=0.005)
        k.vent(g, 0, 0.56, 0.24, 0.26, 6)
        k.plate(g, -s * 0.0, 0.80, 0.20, 0.085, 0.008, ORANGE, bev=0.004)
        for i in range(2 if s > 0 else 1):  # locker number as tally bars
            k.mark(g, -0.02 + i * 0.04 if s > 0 else 0, 0.80, 0.016, 0.055, VOID, out=0.009)
        k.handle(g, -s * 0.135, 0.09, 0.34, ALLOY, out=0.045, vertical=True)
        k.mark(g, 0, -0.78, 0.29, 0.045, ORANGE, out=0.0085)
        k.bolts(g @ Matrix.Translation((0, -0.40, 0.006)), 0.29, 0.86, r=0.009, inset=0.022)
        for v in (-0.72, 0.0, 0.72):
            k.tube((s * 0.394, v - 0.05, 0.030), (s * 0.394, v + 0.05, 0.030), 0.014, ALLOY, verts=8, rm=METAL, m=f)
    p = f @ Matrix.Translation((0.265, 0.12, 0.027))
    k.plate(p, 0, 0, 0.10, 0.17, 0.016, FRAME, bev=0.006, rm=METAL)
    k.mark(p, 0, 0.050, 0.070, 0.034, hs.TEAL_GLOW, glow=0.4, out=0.017)
    for i in range(9):
        k.mark(p, -0.024 + (i % 3) * 0.024, -0.052 + (i // 3) * 0.024, 0.016, 0.016, IVORY if i else ORANGE, out=0.017)
    return k.finish("Locker", ao_distance=0.25)


def workbench():
    """Pod fabricator: a work counter with a printer bay, drawers, tool rail and two screens. The damaged
    right-hand display and the hazard strip on top are drawn by InstrumentPanel.damaged_display, so the
    screen backs and the header stay where they are."""
    k = Kit()
    w, d = 1.35, 0.62
    k.box((0, 0.02, 0.05), (w - 0.06, d - 0.10, 0.10), FRAME, rm=METAL)
    for s in (-1, 1):
        k.box((s * (w * 0.5 - 0.025), 0.02, 0.48), (0.05, d - 0.04, 0.80), IVORY, bev=0.010)
        m = face(90 * s, w * 0.5, 0.48, at=(0, 0.02))
        k.vent(m, 0, 0.10, 0.34, 0.26, 5)
        k.mark(m, 0, -0.26, 0.40, 0.035, ORANGE)
    k.box((0, 0.27, 0.48), (w - 0.08, 0.05, 0.80), FRAME, rm=METAL)
    k.box((0.055, 0.02, 0.48), (0.06, d - 0.08, 0.80), STEEL, rm=METAL)
    k.box((0, 0.0, 0.895), (w + 0.04, d, 0.070), STEEL, bev=0.014, rm=METAL)
    k.box((0, 0.0, 0.856), (w - 0.02, d - 0.03, 0.018), ORANGE)
    k.mark(top(0, -0.01, 0.931), 0, -0.02, 1.22, 0.42, FRAME, out=0.001, rm=GLASS)
    for i in range(21):
        k.mark(top(-0.60 + i * 0.06, -0.255, 0.931), 0, 0, 0.004, 0.030 if i % 5 else 0.05, IVORY, out=0.002)
    # Printer bay: open cabinet with a lit bed, corner rails and the head on its bar.
    k.box((-0.30, 0.0, 0.13), (0.62, 0.50, 0.07), STEEL, bev=0.008, rm=METAL)
    k.mark(top(-0.30, -0.02, 0.166), 0, 0, 0.46, 0.36, hs.TEAL_GLOW, glow=0.30, out=0.001)
    for i in range(5):
        k.mark(top(-0.30 - 0.18 + i * 0.09, -0.02, 0.1665), 0, 0, 0.006, 0.36, FRAME, out=0.002)
    for s in (-1, 1):
        k.tube((-0.30 + s * 0.27, -0.20, 0.16), (-0.30 + s * 0.27, -0.20, 0.85), 0.014, ALLOY, verts=8, rm=BARE)
    k.box((-0.30, -0.18, 0.60), (0.60, 0.045, 0.05), STEEL, bev=0.006, rm=METAL)
    k.box((-0.26, -0.19, 0.58), (0.15, 0.13, 0.13), ORANGE, bev=0.012)
    k.tube((-0.26, -0.19, 0.515), (-0.26, -0.19, 0.45), 0.034, FRAME, verts=8, r2=0.012, rm=METAL)
    k.box((-0.30, 0.24, 0.50), (0.56, 0.012, 0.60), VOID, rm=MATTE)
    k.box((-0.30, -0.255, 0.815), (0.60, 0.03, 0.05), IVORY, bev=0.006)
    k.mark(face(0, 0.27, 0.815), -0.30, 0, 0.44, 0.012, hs.TEAL_GLOW, glow=0.35)
    # Drawers on the right.
    f = face(0, 0.27, 0.0)
    for i in range(3):
        v = 0.245 + i * 0.235
        k.box((0.36, 0.02, v), (0.55, 0.56, 0.20), FRAME, rm=METAL)
        k.plate(f, 0.36, v, 0.56, 0.215, 0.028, IVORY, bev=0.008)
        k.handle(f @ Matrix.Translation((0, 0, 0.027)), 0.36, v + 0.035, 0.24, FRAME, out=0.030, t=0.016)
        k.mark(f, 0.135, v - 0.03, 0.050, 0.075, ORANGE, out=0.029)
        k.mark(f, 0.52, v - 0.055, 0.14, 0.030, BONE, out=0.029)
    # Back panel: frame, two screens (positions shared with InstrumentPanel), tool rail with tools.
    k.box((0, d * 0.5 - 0.05, 1.45), (w, 0.08, 1.05), FRAME, bev=0.014, rm=METAL)
    b = face(0, -(d * 0.5 - 0.09), 0.0)
    for s in (-1, 1):
        k.plate(b, s * (w * 0.5 - 0.022), 1.45, 0.044, 1.04, 0.030, IVORY, bev=0.008)
        k.plate(b, s * 0.32, 1.55, 0.56, 0.38, 0.030, STEEL, bev=0.008, rm=METAL)
        k.bolts(b @ Matrix.Translation((s * 0.32, 1.55, 0.029)), 0.56, 0.38, r=0.007, inset=0.014)
    k.mark(b, 0.32, 1.55, 0.50, 0.32, VOID, out=0.031, rm=GLASS)
    k.screen(b @ Matrix.Translation((0, 0, 0.028)), -0.32, 1.55, 0.46, 0.28, "graph", hs.TEAL_GLOW, AMBER, depth=0.016)
    k.vent(b, 0, 1.815, 0.90, 0.075, 3)
    k.mark(b, 0, 1.29, 1.20, 0.014, ORANGE)
    k.tube((-0.60, 0.17, 1.215), (0.60, 0.17, 1.215), 0.012, ALLOY, verts=8, rm=BARE)
    for x in (-0.58, 0.0, 0.58):
        k.box((x, 0.195, 1.215), (0.03, 0.06, 0.04), STEEL, rm=METAL)
    for i, x in enumerate((-0.48, -0.36, -0.22, 0.16, 0.30, 0.45)):
        l = 0.13 + 0.025 * (i % 3)
        k.box((x, 0.155, 1.20 - l * 0.5), (0.030, 0.026, l), ORANGE if i % 2 == 0 else FRAME, bev=0.005)
        k.box((x, 0.155, 1.20 - l - 0.035), (0.050 if i % 3 == 0 else 0.018, 0.014, 0.075), ALLOY, rm=BARE)
    k.box((0, d * 0.5 - 0.10, 1.95), (w, 0.10, 0.07), STEEL, bev=0.008, rm=METAL)
    k.hose([(0.60, 0.20, 0.94), (0.63, 0.14, 1.12), (0.62, 0.20, 1.34)], 0.014, steps=4)
    return k.finish("Workbench", ao_distance=0.25)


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


# --- crash debris (pod_debris.glb) ----------------------------------------------------------------------

def debris_shield_chunk():
    """A curved slab of charred heat shield, snapped off with jagged ends, half dug into the dirt."""
    random.seed(31)

    def corner(u, v):
        a = (u - 0.5) * 0.55 + (random.uniform(-0.04, 0.04) if u in (0.0, 1.0) else 0.0)
        r = 2.7 + 0.35 * v
        return Vector((math.sin(a) * r, r - math.cos(a) * r - 0.1, 0.12 + 0.28 * v - 0.25 * (u - 0.5) ** 2))
    slab = plate_grid(corner, [0.0, 0.25, 0.5, 0.75, 1.0], [0.0, 0.5, 1.0], inset=0.03, depth=0.02, thickness=0.12)

    def charred(co, n):
        c = lerp3(SHIELD_BLACK, SHIELD_CHAR, max(0.0, noise.noise(co * 2.2)) * 1.4)
        return (*lerp3(c, (0.3, 0.2, 0.15), max(0.0, noise.noise(co * 5.0) - 0.4) * 1.2), 0.0)
    parts = [P(slab, charred, (0.9, 0.05))]
    parts.append(P(box((0.0, 0.15, 0.06), (1.2, 0.08, 0.12), rot=(0.3, 0, 0)), hs.GUNMETAL, hs.METAL))
    return hs.finish(parts, "ShieldChunk", ao_distance=0.3)


def debris_chute_lid():
    """The parachute bay cover, blown off: an ivory disc with an orange rim, scorched and bent."""
    lid = tube((0, 0, 0.0), (0, 0, 0.07), 0.62, verts=20)
    refine(lid, (0.3, 0.0, 0.07), 0.4, passes=2)
    dent(lid, (0.4, 0.0, 0.07), (0, 0, 1), 0.4, 0.08)
    parts = [P(lid, hull_paint(3.3), hs.PAINT)]
    parts.append(P(hs.ring((0, 0, 0.075), 0.62, 0.5, 0.012, verts=20), hs.ORANGE, hs.PAINT))
    for i in range(4):
        a = i * math.tau / 4
        d = Vector((math.cos(a), math.sin(a), 0))
        parts.append(P(box(d * 0.32 + Vector((0, 0, 0.085)), (0.12, 0.05, 0.03), rot=(0, 0, a), bev=0.008), hs.GUNMETAL,
                       hs.METAL))
    m = Matrix.Rotation(math.radians(14), 4, "X") @ Matrix.Translation((0, 0, 0.02))
    for o in parts:
        o.data.transform(m)
    return hs.finish(parts, "ChuteLid", ao_distance=0.3)


def debris_panel():
    """A torn hull panel, buckled, ivory outside with a scorched edge and dark ribbing underneath."""
    random.seed(41)
    rag = [random.uniform(-0.1, 0.05) for _ in range(5)]

    def corner(u, v):
        x = (u - 0.5) * 1.1 + (rag[int(v * 4 + 0.5)] if u >= 0.999 else 0.0)
        y = (v - 0.5) * 0.75
        return Vector((x, y, 0.06 + 0.18 * math.sin(u * math.pi) * (0.6 + 0.4 * v) - 0.08 * v * u))
    sheet = plate_grid(corner, [0.0, 0.25, 0.5, 0.75, 1.0], [0.0, 0.25, 0.5, 0.75, 1.0], inset=0.0, thickness=0.03,
                       offset=1.0, panel_inset=False)
    parts = [P(sheet, hull_paint(6.6), hs.PAINT_WORN)]
    parts.append(P(box((0.0, 0.0, 0.05), (1.0, 0.05, 0.06)), hs.GUNMETAL, hs.METAL))
    parts.append(decal_flat((0.2, -0.15, 0.25), (0.3, 0.06), hs.ORANGE))
    return hs.finish(parts, "Panel", ao_distance=0.3)


def decal_flat(c, size, color):
    return P(box(c, (size[0], size[1], 0.006)), color, hs.PAINT)


def debris_work_light():
    """A portable flood lamp from the pod's kit, knocked over onto its side on the dirt, still lit; its
    lens faces -Y (the game aims a spot light along it). Origin on the ground under the lamp."""
    parts = []
    m = Matrix.Translation((0, 0, 0.17)) @ Matrix.Rotation(math.radians(-18), 4, "X") @ Matrix.Rotation(0.25, 4, "Z")
    parts.append(P(hs.place(box((0, 0, 0), (0.42, 0.24, 0.3), bev=0.03), m), hs.weathered(hs.ORANGE, scorch=0.25, seed=2.0),
                   hs.PAINT_WORN))
    parts.append(P(hs.place(box((0, -0.125, 0), (0.34, 0.02, 0.22)), m), (lambda co, n: (*hs.WARM_LIGHT, 1.0)), hs.EMIT))
    parts.append(P(hs.place(tube((0, 0.0, 0.18), (0, 0.0, 0.24), 0.03, verts=8), m), hs.GUNMETAL, hs.METAL))
    # Tripod legs splayed on the ground, one bent.
    for i, a in enumerate((0.4, 2.3, 4.1)):
        d = Vector((math.cos(a), math.sin(a), 0))
        end = d * 0.55 + Vector((0, 0, 0.02 + (0.12 if i == 2 else 0.0)))
        parts.append(P(tube(Vector((0.0, 0.1, 0.08)), end, 0.015, verts=6), hs.GUNMETAL, hs.METAL))
    parts.append(P(cable([(0.0, 0.14, 0.2), (0.1, 0.5, 0.03), (0.6, 0.9, 0.02), (1.2, 1.1, 0.02)], 0.012, verts=5, steps=5),
                   hs.BLACK, hs.RUBBER))
    print("WORKLIGHT lens (blender):", to_godot(m @ Vector((0, -0.14, 0))), "aim", to_godot(m.to_3x3() @ Vector((0, -1, 0))))
    return hs.finish(parts, "WorkLight", ao_distance=0.2)


def debris_fused_glass():
    """A glassy puddle of sand fused by the heat of the landing: flat, black-green, very glossy."""
    random.seed(51)
    parts = []
    for i in range(5):
        c = (random.uniform(-0.6, 0.6), random.uniform(-0.4, 0.4), 0.0)
        s = random.uniform(0.25, 0.55)
        b = hs.blob(c, (s, s * random.uniform(0.6, 1.0), 0.035), yaw=random.uniform(0, 3), segments=12, rings=4)
        parts.append(P(b, lambda co, n: (*lerp3((0.02, 0.04, 0.04), (0.08, 0.16, 0.14), max(0.0, noise.noise(co * 4.0))), 0.0),
                       (0.06, 0.3)))
    return hs.finish(parts, "FusedGlass", ao_distance=0.1)


CLOD_DIRT = ((0.38, 0.30, 0.23), (0.30, 0.23, 0.18), (0.46, 0.37, 0.28), (0.25, 0.20, 0.17))
CLOD_STONE = ((0.36, 0.37, 0.39), (0.30, 0.30, 0.32), (0.44, 0.43, 0.42))
CLOD_SMOOTH_DEG = 22.0     # facets sharper than this stay hard edges (broken, not rounded)


def chunk(center, size, yaw=0.0, cuts=6, flat=0.55, jitter=0.06, subdiv=1, rng=random):
    """A broken clod: a coarse sphere cut by random planes (fractured faces), flattened and squashed
    onto the ground, its vertices nudged so no face is perfectly planar. `size` = (x, y, z) half sizes."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    for _ in range(cuts):
        n = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.6, 1.0))).normalized()
        d = rng.uniform(0.45, 0.8)
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        bmesh.ops.bisect_plane(bm, geom=geom, plane_co=n * d, plane_no=n, clear_outer=True)
        edges = [e for e in bm.edges if e.is_boundary]
        if edges:
            bmesh.ops.holes_fill(bm, edges=edges)
    # Flat underside, a little below the ground, so it sits on (and slightly in) the dirt.
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, -flat), plane_no=(0, 0, -1), clear_outer=True)
    edges = [e for e in bm.edges if e.is_boundary]
    if edges:
        bmesh.ops.holes_fill(bm, edges=edges)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    for v in bm.verts:
        v.co += Vector((noise.noise(v.co * 3.1 + Vector(center)) * jitter, noise.noise(v.co * 2.7 + Vector((5, 1, 2))) * jitter,
                        noise.noise(v.co * 3.3 + Vector((1, 7, 3))) * jitter))
        v.co.z += flat * 0.85
    rot = Matrix.Rotation(yaw, 4, "Z")
    sc = Matrix.Diagonal((size[0], size[1], size[2], 1.0))
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(center)) @ rot @ sc, verts=bm.verts)
    return hs.obj_from_bm(bm, "clod")


def clod_paint(palette, seed):
    """Per-face earth colours: each fracture face picks a shade (crumbly, varied), up faces dusted
    lighter, low faces damp and dark, fine speckle noise on top."""
    def fn(co, n):
        c = hs.CTX["center"]
        k = noise.noise(c * 9.0 + Vector((seed, seed * 0.7, 0.0))) * 0.5 + 0.5
        col = palette[min(len(palette) - 1, int(k * len(palette)))]
        col = lerp3(col, (0.52, 0.45, 0.36), max(0.0, n.z - 0.3) * 0.45)
        col = lerp3(col, (0.16, 0.13, 0.11), max(0.0, -n.z) * 0.6)
        speck = noise.noise(co * 31.0) * 0.5 + 0.5
        f = 0.82 + 0.3 * speck
        return (col[0] * f, col[1] * f, col[2] * f, 0.0)
    return fn


def debris_clods():
    """Thrown soil clods and stones (a small cluster): broken, flat-ish chunks of earth with fractured
    faces, a few grey stones, and crumbs round them."""
    random.seed(61)
    parts = []
    for i in range(7):
        c = (random.uniform(-0.75, 0.75), random.uniform(-0.55, 0.55), 0.0)
        s = random.uniform(0.1, 0.24)
        stone = i % 3 == 0
        size = (s * random.uniform(1.0, 1.5), s * random.uniform(0.8, 1.2), s * random.uniform(0.45, 0.7))
        b = chunk(c, size, yaw=random.uniform(0, 6.3), cuts=7 if stone else 5, subdiv=2)
        parts.append(P(b, clod_paint(CLOD_STONE if stone else CLOD_DIRT, i * 3.7), (0.8 if stone else 0.95, 0.0)))
    for i in range(12):
        c = (random.uniform(-0.95, 0.95), random.uniform(-0.7, 0.7), 0.0)
        s = random.uniform(0.025, 0.06)
        b = chunk(c, (s * 1.2, s, s * 0.6), yaw=random.uniform(0, 6.3), cuts=3)
        parts.append(P(b, clod_paint(CLOD_DIRT, 20.0 + i), (0.95, 0.0)))
    return hs.finish(parts, "Clods", ao_distance=0.2, smooth_angle=CLOD_SMOOTH_DEG)


def build_debris():
    lib.reset()
    hs.setup_materials()
    hs.CTX["weather"] = 0.5
    objs = [fn() for fn in (debris_shield_chunk, debris_chute_lid, debris_panel, debris_work_light, debris_fused_glass,
                            debris_clods)]
    for o in objs:
        print("DEBRIS %s tris: %d" % (o.name, hs.tri_count([o])))
    return objs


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
        ("walls", outer_walls, 0.3), ("roof", roof, 0.3), ("ribs", corner_ribs, 0.35), ("shield", heat_shield, 0.8),
        ("soil", soil_heaps, 0.25), ("hatch", hatch, 0.35), ("windows", windows, 0.3), ("greebles", greebles, 0.3),
        ("floor", floor, 0.35), ("liner", liner, 0.08), ("ceiling", ceiling, 0.05), ("clutter", clutter, 0.1),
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


# --- lost pod -------------------------------------------------------------------------------------------

MOSS = (0.13, 0.3, 0.25)       # alien moss creeping over the hull (teal-green, like the grove floor)
LICHEN = (0.42, 0.47, 0.3)     # pale crusts on the paint
STAIN = (0.3, 0.24, 0.19)      # rust and mud runs
ABANDON_WEATHER = 0.5          # the game shader's grime and soot (the old scorch has mostly weathered off)


def abandon(parts, seed=0.0):
    """Long-abandoned look over painted parts: faded, stained paint, moss on up-facing surfaces and
    climbing the lower hull, lichen crusts, every light dead (glow 0) and at least ABANDON_WEATHER shader weathering."""
    off = Vector((seed * 5.3, seed * 2.9, seed * 8.1))
    for obj in parts:
        me = obj.data
        col = me.color_attributes.get("Col")
        uv2 = me.uv_layers.get("UVWeather")
        if col is None:
            continue
        mw = obj.matrix_world
        nm = mw.to_3x3()
        for poly in me.polygons:
            n = (nm @ poly.normal).normalized()
            for li in poly.loop_indices:
                co = mw @ me.vertices[me.loops[li].vertex_index].co
                r, g, b, _glow = col.data[li].color
                c = (r, g, b)
                lum = r * 0.3 + g * 0.55 + b * 0.15
                c = lerp3(c, (lum * 0.9, lum * 0.88, lum * 0.8), 0.4)
                c = (c[0] * 0.92, c[1] * 0.92, c[2] * 0.92)
                runs = max(0.0, noise.noise(Vector((co.x * 3.0, co.y * 3.0, co.z * 0.3)) + off))
                c = lerp3(c, STAIN, min(1.0, runs * 1.4) * (1.0 - abs(n.z)) * 0.45)
                patch = noise.noise(co * 0.9 + off) * 0.6 + noise.noise(co * 3.7 + off) * 0.3
                up = max(0.0, n.z - 0.15) * 1.5
                low = max(0.0, 1.0 - co.z / 1.6)
                moss = max(0.0, min(1.0, (patch + 0.3) * 2.5)) * min(1.0, up * 1.3 + low)
                c = lerp3(c, MOSS, min(0.95, moss))
                crust = max(0.0, noise.noise(co * 6.0 + off * 2.0) - 0.25) * 2.5
                c = lerp3(c, LICHEN, min(0.6, crust) * (1.0 - moss))
                col.data[li].color = (*c, 0.0)
                if uv2 is not None:
                    uv2.data[li].uv = (max(uv2.data[li].uv[0], ABANDON_WEATHER), 1.0)
    return parts


def build_lost_pod():
    """A second pod from the Meridian, down long before the survivors': the same shell with the hatch
    door gone (the doorway gapes open), its cabin stripped to the bare liner and two empty crash seats
    (no ceiling lights, console, lockers or supplies), every light dead, paint faded under moss and
    lichen. No soil heaps: the game sinks it into the ground and the terrain buries it."""
    lib.reset()
    hs.setup_materials()
    ext = []
    glass = []

    def windows():
        parts, panes = portholes()
        glass.extend(panes)
        return parts
    groups = (
        ("walls", outer_walls), ("roof", roof), ("ribs", corner_ribs), ("shield", heat_shield),
        ("hatch", lambda: hatch(door=False)), ("windows", windows), ("greebles", greebles),
        ("floor", floor), ("liner", liner),
        ("seats", lambda: crash_seat(frame(1, LINER - 0.36, FLOOR_Z)) + crash_seat(frame(9, LINER - 0.36, FLOOR_Z))),
    )
    for label, builder in groups:
        hs.CTX["weather"] = 0.3
        group = abandon(builder(), seed=len(label))
        print("LOST POD part %s tris: %d" % (label, hs.tri_count(group)))
        ext += group
    pod = hs.finish(ext, "Pod", ao_distance=0.5, samples=24)
    glass_obj = hs.plain(glass, "Glass")
    col = collision(door=False)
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
            for o in objs:
                o.matrix_world = TILT
            render_preview(objs, renders, "pod_ext.png", (6.5, -8.5, 3.6), (0, 0, 1.6))
            render_preview(objs, renders, "pod_ext_b.png", (8.5, 6.0, 4.0), (0, 0, 1.4))
            render_preview(objs, renders, "pod_int.png", (0.0, -3.6, 1.95), (0, 1.5, 1.2), lens=16, interior_light=True,
                           sun=1.0)
    if not only or only == "lost_pod":
        objs = build_lost_pod()
        print("LOST POD tris: pod=%d collision=%d" % (hs.tri_count([objs[0]]), hs.tri_count([objs[2]])))
        if out:
            lib.export_glb(os.path.join(out, "lost_pod.glb"))
        if renders:
            os.makedirs(renders, exist_ok=True)
            render_preview(objs, renders, "lost_pod_ext.png", (6.5, -8.5, 3.6), (0, 0, 1.6))
            render_preview(objs, renders, "lost_pod_int.png", (0.0, -3.6, 1.95), (0, 1.5, 1.2), lens=16,
                           interior_light=True, sun=1.0)
    if not only or only == "pod_debris":
        objs = build_debris()
        if out:
            lib.export_glb(os.path.join(out, "pod_debris.glb"))
        if renders:
            for i, o in enumerate(objs):
                o.location = ((i % 3) * 2.2 - 2.2, (i // 3) * 2.2, 0)
            render_preview(objs, renders, "pod_debris.png", (0.0, -6.5, 4.0), (0, 1.0, 0.2), lens=35)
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
