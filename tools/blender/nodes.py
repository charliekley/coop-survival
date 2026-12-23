"""Builds the resource node models (ore veins, crystals, stones, harvestable plants, crash debris) and
exports one .glb per node id into assets/models/nodes/.

Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/nodes.py -- --out assets/models/nodes --renders DIR [--only NAME]

Same conventions as flora.py (the game draws both with the flora shader): variants V0, V1, ... with the
origin on the ground, colour attribute "Col" = sRGB albedo x baked AO with alpha = glow mask, UV.x = sway
weight. Nodes are authored at about 1 m (ResourceNode scales them 0.85..1.25) and must stay inside their
collision cylinder (NodeVisuals.collision_size) so the player can't walk into them.
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
from lib import blob, skin_chain  # noqa: E402
import harvest_plants as hp  # noqa: E402
from flora import P, at, finish, gradient_z, lerp3, solid  # noqa: E402
from organic import UP, Geo, curve, mix, polar, ramp  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

VARIANT_SPACING = 30.0


def host(stone, ore=(0, 0, 0), glow=0.0, dust=None, wall=None):
    """Colour function for Geo.rock: weathered stone, chipped pale edges, dark foot, seams of `ore`."""
    def fn(co, n, kind):
        if kind == "seam":
            k = 0.5 + 0.5 * noise.noise(co * 5.0)
            return (*mix(tuple(c * 0.72 for c in ore), ore, k), glow * (0.6 + 0.4 * k))
        if kind == "wall":
            return (*(wall or tuple(c * 0.55 for c in stone)), glow * 0.25)
        c = mix(tuple(x * 0.7 for x in stone), stone, 0.5 + 0.5 * n.z + 0.35 * noise.noise(co * 2.3))
        if dust and n.z > 0.45:
            c = mix(c, dust, (n.z - 0.45) * 1.3)
        if kind == "edge":
            c = tuple(min(1.0, x * (1.14 + 0.3 * noise.noise(co * 6.0)) + 0.01) for x in c)
        return (*mix(tuple(x * 0.55 for x in c), c, 0.35 + co.z * 3.0), 0.0)
    return fn


def rubble(g, n, r0, r1, col, size=(0.06, 0.13)):
    """Broken bits round the foot of an outcrop."""
    for _ in range(n):
        a, s = g.u(0, 6.28), g.u(*size)
        g.rock(polar(a, g.u(r0, r1), s * 0.25), (s * g.u(0.9, 1.4), s, s * g.u(0.6, 0.9)), col, points=9, bevel=0.0, flat_base=False)


def iron_vein(o, i):
    """Blocky ironstone split by a thick rusty seam that stands proud of the rock, nodules breaking off."""
    g = Geo(o, 500 + i)
    ore = (0.52, 0.24, 0.13)
    col = host((0.2, 0.18, 0.19), ore, 0.06)
    no = Vector(((0.35, 0.2, 0.9), (-0.55, 0.15, 0.8), (0.75, -0.3, 0.6))[i]).normalized()
    seams = [(Vector((0, 0, 0.36)), no, 0.07, 0.014), (Vector((0, 0, 0.36)) + no * 0.24, no, 0.026, 0.008)]
    g.rock((0, 0, 0.28), ((0.66, 0.56, 0.5), (0.58, 0.54, 0.58), (0.7, 0.5, 0.46))[i], col, points=20, bevel=0.03, seams=seams, sub=0.23, warp=0.075)
    a = 0.7 + i * 2.2
    g.rock(polar(a, 0.46, 0.14), (0.36, 0.3, 0.27), col, points=14, bevel=0.025, seams=[(polar(a, 0.46, 0.18), no, 0.045, 0.012)], sub=0.22, warp=0.06)
    g.rock(polar(a + 2.5, 0.5, 0.08), (0.27, 0.24, 0.2), col, points=12, bevel=0.02, sub=0.25)
    side = no.cross(Vector((0.2, 1, 0))).normalized()
    b = no.cross(side)
    for k in range(9 + i):  # botryoidal nodules along the seam
        t = k * 0.7 + g.u(-0.2, 0.2)
        d = (side * math.cos(t) + b * math.sin(t))
        if d.z < -0.35:
            continue
        s = g.u(0.05, 0.1)
        g.rock(Vector((0, 0, 0.33)) + Vector((d.x * 0.56, d.y * 0.48, d.z * 0.42)), (s * 1.2, s, s), lambda co, n, kind, c=mix(ore, (0.64, 0.36, 0.2), g.u(0, 1)): (*mix(tuple(x * 0.6 for x in c), c, 0.6 + 0.4 * n.z), 0.05),
               points=12, bevel=0.0, blocky=0.1, flat_base=False)
    rubble(g, 5, 0.6, 0.8, host((0.24, 0.17, 0.15)))
    return [g.build()]


def copper_vein(o, i):
    """Dark rock with copper-green sheets in its cracks, blooming into rounded malachite and short crystals."""
    g = Geo(o, 520 + i)
    ore = (0.16, 0.46, 0.36)
    col = host((0.17, 0.18, 0.2), ore, 0.12, wall=(0.3, 0.2, 0.14))
    c = Vector((0, 0, 0.3))
    n1 = Vector(((0.9, 0.25, 0.3), (0.5, 0.8, 0.2), (-0.7, 0.6, 0.35))[i]).normalized()
    n2 = Vector(((-0.2, 0.75, 0.55), (0.9, -0.2, 0.45), (0.5, 0.75, 0.3))[i]).normalized()
    size = ((0.66, 0.58, 0.5), (0.6, 0.56, 0.56), (0.7, 0.54, 0.46))[i]
    g.rock(c, size, col, points=20, bevel=0.03, seams=[(c, n1, 0.055, -0.025), (c + n2 * 0.12, n2, 0.03, -0.015)], sub=0.26, warp=0.07)
    a = 2.2 + i * 1.9
    g.rock(polar(a, 0.5, 0.1), (0.32, 0.28, 0.24), col, points=13, bevel=0.022, seams=[(polar(a, 0.5, 0.12), n1, 0.035, 0.015)], sub=0.25)
    up = (UP - n1 * n1.z).normalized()
    side = n1.cross(up)
    for k in range(11 + i):  # malachite buttons following the crack over the top
        t = -1.25 + 2.5 * k / 11 + g.u(-0.06, 0.06)
        d = up * math.cos(t) + side * math.sin(t)
        p = c + Vector((d.x * size[0], d.y * size[1], d.z * size[2])) * 0.86 + n1 * g.u(-0.04, 0.04)
        s = g.u(0.045, 0.095)
        g.lathe(p, d, [(s, -s * 0.6), (s * 0.95, s * 0.2), (s * 0.55, s * 0.72), (0, s * 0.85)][:: 3 if Geo.far else 1], 5 if Geo.far else 7,
                lambda k_, a_: (*ramp([(0.08, 0.26, 0.21), (0.14, 0.44, 0.34), (0.3, 0.6, 0.46)], k_), 0.12))
        if k % 3 == 1:
            g.crystal(p, d + polar(g.u(0, 6.28), 0.35), g.u(0.14, 0.25), g.u(0.028, 0.045), (0.08, 0.26, 0.24), (0.14, 0.46, 0.42), (0.5, 0.74, 0.64), glow=0.25)
    rubble(g, 5, 0.6, 0.8, host((0.17, 0.2, 0.2)))
    return [g.build()]


def titanium_seam(o, i):
    """Upended plates of canyon rock with bright metal sheets sandwiched between them."""
    g = Geo(o, 540 + i)
    ore = (0.5, 0.58, 0.68)
    col = host((0.21, 0.17, 0.17), ore, 0.05, wall=(0.3, 0.32, 0.36))
    yaw = i * 1.1
    no = Vector((math.cos(yaw) * 0.95, math.sin(yaw) * 0.95, (0.28, -0.22, 0.34)[i])).normalized()
    c = Vector((0, 0, 0.52))
    size = ((0.52, 0.6, 0.72), (0.56, 0.54, 0.66), (0.48, 0.62, 0.78))[i]
    g.rock(c, size, col, points=22, bevel=0.028, blocky=0.7, sub=0.27, warp=0.07,
           seams=[(c - no * 0.2, no, 0.035, 0.014), (c + no * 0.02, no, 0.06, 0.022), (c + no * 0.25, no, 0.028, 0.01)])
    for k in range(2):
        p = polar(yaw + 1.2 + k * 2.9, 0.46, 0.2)
        g.rock(p, (0.24, 0.3, 0.32 - 0.08 * k), col, points=14, bevel=0.022, blocky=0.7, sub=0.3, seams=[(p, no, 0.03, 0.02)])
    side = no.cross(UP).normalized()
    for k in range(6):  # sheets of bare metal sheared off along the seam
        q = c + no * (0.02 + g.u(-0.03, 0.03)) + side * g.u(-0.34, 0.34) + Vector((0, 0, g.u(0.4, 0.62) - 0.1))
        g.crystal(q, UP + side * g.u(-0.5, 0.5) + no * g.u(-0.1, 0.1), g.u(0.16, 0.3), g.u(0.04, 0.07), (0.3, 0.33, 0.38), (0.5, 0.57, 0.66), (0.72, 0.78, 0.84), glow=0.04, sides=4, squash=0.3)
    rubble(g, 5, 0.55, 0.76, col)
    return [g.build()]


def magmatite_vein(o, i):
    """Black glass-skinned basalt, its plates forced apart by the molten seams between them."""
    g = Geo(o, 560 + i)
    hot = (0.86, 0.34, 0.08)
    col = host((0.085, 0.075, 0.08), hot, 0.9, wall=(0.4, 0.12, 0.05))
    c = Vector((0, 0, 0.2))
    size = ((0.68, 0.6, 0.44), (0.62, 0.62, 0.52), (0.72, 0.56, 0.4))[i]
    ns = [Vector((math.cos(i + k * 1.15) * 1.0, math.sin(i + k * 1.15), g.u(-0.5, 0.5))).normalized() for k in range(3)]
    g.rock(c, size, col, points=22, bevel=0.035, sub=0.26, blocky=0.45, warp=0.08,
           seams=[(c + ns[k] * g.u(-0.14, 0.14), ns[k], (0.032, 0.022, 0.016)[k], -(0.035, 0.026, 0.02)[k]) for k in range(3)])
    for k in range(3):
        a = 0.9 + k * 2.1 + i
        p = polar(a, 0.52, 0.08)
        g.rock(p, (g.u(0.2, 0.28), 0.2, 0.17), col, points=12, bevel=0.022, sub=0.25, seams=[(p, polar(a + 0.6, 1, 0.2), 0.014, -0.014)] if k < 2 else ())
    rubble(g, 5, 0.6, 0.78, host((0.09, 0.08, 0.085)))
    return [g.build()]


def _spray(g, count, col, glow, length, spread, tilt_max, rad, base_z, tip):
    """Crystals fanning from a common root, the tallest in the middle."""
    root = mix(col, (0.1, 0.1, 0.14), 0.55)
    for k in range(count):
        a = k * 2.4 + g.u(-0.35, 0.35)
        f = math.sqrt(k / count)
        t = 0.05 + tilt_max * f * g.u(0.7, 1.15)
        d = Vector((math.cos(a) * math.sin(t), math.sin(a) * math.sin(t), math.cos(t)))
        ln = (length[0] + (length[1] - length[0]) * (1 - f) ** 1.4) * g.u(0.8, 1.12)
        g.crystal(polar(a, spread * f, base_z), d, ln, rad + ln * 0.055, root, mix(col, tip, g.u(0.0, 0.3)), tip, glow=glow)


def quartz_outcrop(o, i):
    """Grey outcrop cracked open on fans of clear, milky-footed quartz."""
    g = Geo(o, 1400 + i)
    col = host((0.27, 0.26, 0.28), (0.6, 0.64, 0.68), 0.02, dust=(0.36, 0.35, 0.36))
    size = ((0.66, 0.56, 0.34), (0.58, 0.6, 0.38), (0.7, 0.52, 0.32))[i]
    g.rock((0, 0, 0.14), size, col, points=18, bevel=0.03, sub=0.26, warp=0.06, seams=[((0, 0, 0.16), (0.5, 0.3 + i, 0.4), 0.035, 0.012)])
    a = 1.0 + 2 * i
    g.rock(polar(a, 0.48, 0.08), (0.28, 0.24, 0.2), col, points=12, bevel=0.022)
    _spray(g, 11 + i, (0.56, 0.62, 0.68), 0.1, (0.22, 0.72), 0.3, 0.8, 0.03, 0.26, (0.86, 0.89, 0.92))
    for k in range(5):
        b = a + g.u(-0.4, 0.4)
        g.crystal(polar(b, 0.4 + 0.03 * k, 0.18), polar(b + g.u(-1, 1), 0.7, 1), g.u(0.14, 0.27), g.u(0.025, 0.04), (0.34, 0.36, 0.4), (0.58, 0.64, 0.7), (0.86, 0.89, 0.92), glow=0.1)
    rubble(g, 4, 0.55, 0.74, col)
    return [g.build()]


def glow_crystal_node(o, i):
    """Violet-blue cave crystals: a tall cluster on dark rock, the light held in their upper halves."""
    g = Geo(o, 600 + i)
    col = host((0.15, 0.14, 0.19))
    g.rock((0, 0, 0.08), (0.56, 0.5, 0.26), col, points=18, bevel=0.03, sub=0.26, warp=0.06)
    g.rock(polar(2.0 + i, 0.4, 0.06), (0.26, 0.24, 0.2), col, points=12, bevel=0.022)
    _spray(g, 12 + 3 * i, (0.4, 0.33, 0.66), 0.7, (0.24, 1.35), 0.3, 0.72, 0.028, 0.12, (0.74, 0.72, 0.88))
    for k in range(7):
        a = g.u(0, 6.28)
        g.crystal(polar(a, g.u(0.34, 0.5), 0.05), polar(a + g.u(-0.6, 0.6), 0.8, 1), g.u(0.1, 0.22), g.u(0.022, 0.036), (0.14, 0.12, 0.24), (0.36, 0.34, 0.62), (0.68, 0.68, 0.86), glow=0.5)
    rubble(g, 5, 0.48, 0.64, col)
    return [g.build()]


def umbral_vein(o, i):
    """Light-swallowing black rock; deep violet blades push out along its splits."""
    g = Geo(o, 2000 + i)
    ore = (0.26, 0.17, 0.44)
    col = host((0.075, 0.07, 0.1), ore, 0.3)
    c = Vector((0, 0, 0.26))
    size = ((0.66, 0.58, 0.48), (0.62, 0.62, 0.52), (0.7, 0.56, 0.44))[i]
    no = Vector((math.cos(i * 1.7), math.sin(i * 1.7), 0.25)).normalized()
    g.rock(c, size, col, points=20, bevel=0.032, sub=0.28, blocky=0.7, warp=0.07, seams=[(c, no, 0.05, -0.02), (c + no * 0.2, no, 0.02, -0.01)])
    a = 1.4 + i * 2.1
    g.rock(polar(a, 0.5, 0.1), (0.3, 0.26, 0.24), col, points=12, bevel=0.025)
    side = no.cross(UP).normalized()
    up = side.cross(no)
    up = up if up.z > 0 else -up
    for k in range(13 + i):
        t = -1.3 + 2.6 * k / (12 + i) + g.u(-0.05, 0.05)
        d = up * math.cos(t) + side * math.sin(t)
        p = c + Vector((d.x * size[0], d.y * size[1], d.z * size[2])) * 0.72 + no * g.u(-0.05, 0.05)
        ln = g.u(0.2, 0.36) + 0.26 * math.cos(t) * g.u(0.4, 1)
        g.crystal(p, d + no * g.u(-0.5, 0.5) + side * g.u(-0.2, 0.2), ln, 0.022 + ln * 0.09, (0.07, 0.05, 0.12), (0.27, 0.18, 0.46), (0.56, 0.46, 0.72), glow=0.5, squash=0.55)
    rubble(g, 5, 0.6, 0.78, col)
    return [g.build()]


def sulfur_crust(o, i):
    """A vent-side crust: cracked brown plates bearded with yellow sulfur needles and double-pointed crystals."""
    g = Geo(o, 1700 + i)
    yellow, pale = (0.68, 0.56, 0.13), (0.86, 0.79, 0.4)
    col = host((0.27, 0.21, 0.14), yellow, 0.03, dust=(0.62, 0.52, 0.17))
    for k in range(7):  # plates
        a = k * 2.4 + i
        d = 0.0 if k == 0 else 0.28 + 0.05 * k
        s = 0.34 if k == 0 else g.u(0.17, 0.27)
        g.rock(polar(a, d, 0.03), (s * 1.2, s, 0.17 - 0.012 * k), col, points=13, bevel=0.02, blocky=0.8, tilt=Matrix.Rotation(g.u(-0.2, 0.2), 3, "X"))
    for k in range(20 + 3 * i):
        a = k * 2.4 + g.u(-0.3, 0.3)
        f = math.sqrt(k / 22)
        ln = g.u(0.09, 0.17) * (1.5 - f * 0.8)
        d = polar(a, 0.15 + f * 0.9, 1)
        g.crystal(polar(a, f * 0.5, 0.12 - f * 0.06), d, ln, g.u(0.022, 0.04), (0.44, 0.33, 0.1), mix(yellow, pale, g.u(0, 0.5)), pale, glow=0.03, sides=4 if k % 3 else 6, squash=0.7)
    for k in range(9):  # powdery blooms
        a = g.u(0, 6.28)
        g.dome(polar(a, g.u(0.1, 0.55), 0.06), polar(a, 0.4, 1), g.u(0.05, 0.1), g.u(0.03, 0.055), 7, (0.76, 0.67, 0.24, 0.0), rim=(0.4, 0.31, 0.12))
    return [g.build()]


def lithium_salt_crust(o, i):
    """Salt pan pushed up into tilted, layered plates, pink lath crystals standing in the gaps."""
    g = Geo(o, 1900 + i)
    white, pink = (0.68, 0.6, 0.63), (0.68, 0.46, 0.54)

    def plate_col(co, n, kind):
        layer = 0.5 + 0.5 * math.sin(co.z * 70)
        c = mix(mix((0.44, 0.33, 0.38), (0.6, 0.48, 0.53), layer), (0.76, 0.7, 0.72), max(0.0, n.z) ** 2)
        return (*(mix(c, (0.84, 0.8, 0.81), 0.6) if kind == "edge" else c), 0.0)
    for k in range(6 + i):  # broken plates, some heaved up, some lying flat
        a = k * 2.4 + g.u(-0.5, 0.5)
        r = g.u(0.2, 0.5)
        s = g.u(0.15, 0.3) * (1.15 - r * 0.6)
        heave = g.u(0.05, 0.75) if k % 3 else g.u(-0.1, 0.1)
        tilt = Matrix.Rotation(a + g.u(-0.9, 0.9), 3, "Z") @ Matrix.Rotation(-heave, 3, "Y") @ Matrix.Rotation(g.u(-0.2, 0.2), 3, "X")
        for m in range(2 if k % 2 else 1):  # two leaves of salt, slipped over each other
            g.rock(polar(a, r + 0.05 * m, 0.03 + s * heave * 0.5 + 0.055 * m), (s * (1 - 0.25 * m), s * g.u(0.6, 1.1), 0.036), plate_col, points=11, bevel=0.01,
                   blocky=0.6, tilt=tilt, flat_base=False, warp=0.05)
    g.rock((0, 0, 0.0), (0.44, 0.36, 0.13), plate_col, points=16, bevel=0.02, sub=0.25, warp=0.06)
    for k in range(15 + 3 * i):
        a = k * 2.4 + g.u(-0.3, 0.3)
        f = math.sqrt((k % 9) / 9)
        ln = g.u(0.12, 0.27) * (1.5 - 0.8 * f)
        site = polar(0.8 + i, 0.14) if k < 9 else polar(3.6 + i, 0.26)
        g.crystal(site + polar(a, 0.17 * f, 0.07), polar(a + g.u(-0.4, 0.4), 0.2 + 0.8 * f, 1), ln, g.u(0.032, 0.055), (0.46, 0.33, 0.39), mix(pink, white, g.u(0, 0.7)), (0.88, 0.8, 0.83), glow=0.06, sides=6, squash=0.4)
    for k in range(8):
        a = g.u(0, 6.28)
        g.dome(polar(a, g.u(0.42, 0.66), -0.01), UP, g.u(0.05, 0.09), 0.03, 7, (0.74, 0.67, 0.7, 0.0), rim=(0.5, 0.42, 0.46))
    return [g.build()]


# --- stones ---------------------------------------------------------------------------------------

def _moss(stone, amount=1.0):
    base = host(stone)

    def fn(co, n, kind):
        r, gr, b, _ = base(co, n, kind)
        band = 0.5 + 0.5 * math.sin(co.z * 24 + noise.noise(co * 1.7) * 2.5)
        c = mix((r, gr, b), tuple(x * 0.78 for x in (r, gr, b)), band * 0.6)
        m = amount * max(0.0, min(1.0, (n.z - 0.45) * 2.2 + noise.noise(co * 3.1) * 0.8))
        return (*mix(c, (0.2, 0.34, 0.29), m * 0.8), 0.1 * m)
    return fn


def loose_stones(o, i):
    """A spill of broken stones, one split clean through."""
    g = Geo(o, 700 + i)
    for k in range(7 + i):
        a = k * 2.4 + i
        s = 0.24 * (1 - 0.075 * k) * g.u(0.85, 1.1)
        tone = g.u(0.85, 1.12)
        g.rock(polar(a, 0.17 * math.sqrt(k), s * 0.42), (s * g.u(1.0, 1.35), s, s * g.u(0.6, 0.85)), _moss((0.46 * tone, 0.43 * tone, 0.41 * tone), 0.35 if k < 3 else 0.0),
               points=15 if k < 4 else 11, bevel=s * 0.09, blocky=g.u(0.35, 0.75), sub=0.2 if k < 3 else 0.0, warp=0.05)
    rubble(g, 6, 0.35, 0.58, host((0.38, 0.35, 0.34)), size=(0.035, 0.065))
    return [g.build()]


def rock(o, i):
    """Jointed outcrop: blocks that broke along their bedding and slid, moss on the ledges."""
    g = Geo(o, 800 + i)
    col = _moss((0.46, 0.43, 0.43))
    main = ((0.72, 0.6, 0.5), (0.62, 0.58, 0.62), (0.78, 0.55, 0.44))[i]
    g.rock((0, 0, main[2] * 0.55), main, col, points=22, bevel=0.045, blocky=0.8, sub=0.24, warp=0.09, tilt=Matrix.Rotation(0.12 * (1 - i), 3, "Y"))
    for k in range(3 + i % 2):
        a = 0.8 + i + k * 1.9
        s = g.u(0.28, 0.42)
        g.rock(polar(a, 0.62, s * 0.4), (s * 1.15, s * 0.9, s * g.u(0.7, 1.0)), col, points=16, bevel=0.03, blocky=0.75, sub=0.26, warp=0.07, tilt=Matrix.Rotation(g.u(-0.35, 0.35), 3, "X"))
    rubble(g, 6, 0.7, 0.98, host((0.36, 0.33, 0.33)), size=(0.05, 0.12))
    return [g.build()]


def tender_relic_node(o, i):
    """A broken shard of Tender work driven into the rubble: faceted black stone, lit channels recessed in
    its faces, a snapped second piece leaning on it."""
    g = Geo(o, 2100 + i)
    col = host((0.075, 0.08, 0.095), (0.3, 0.62, 0.56), 0.85, wall=(0.12, 0.22, 0.22))
    tilt = Matrix.Rotation((0.3, -0.26)[i], 3, "X") @ Matrix.Rotation(0.14, 3, "Y") @ Matrix.Rotation(i * 1.3, 3, "Z")

    def shard(center, w, d, h, t, bands, cut):
        bm = bmesh.new()
        ring = [(-1, -0.45), (-0.45, -1), (0.45, -1), (1, -0.45), (1, 0.45), (0.45, 1), (-0.45, 1), (-1, 0.45)]
        prof = [(0.8, 0.0), (1.0, 0.3), (0.94, 0.72), (0.66, 1.0)]
        rows = []
        for q, (r, z) in enumerate(prof):
            rows.append([bm.verts.new((x * w * r, y * d * r, (z - 0.35) * h + (x * cut * w if q == 3 else 0.0))) for x, y in ring])
        for q in range(3):
            for k in range(8):
                bm.faces.new((rows[q][k], rows[q][(k + 1) % 8], rows[q + 1][(k + 1) % 8], rows[q + 1][k]))
        bm.faces.new(rows[-1])
        for f in bm.faces:
            f.material_index = 0
        res = bmesh.ops.bevel(bm, geom=bm.edges[:], offset=0.008, offset_type="OFFSET", segments=1, profile=0.5, affect="EDGES", clamp_overlap=True, material=-1)
        for f in res["faces"]:
            f.material_index = 1
        for co, no, half in bands:
            no = Vector(no).normalized()
            for sg in (-1, 1):
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=Vector(co) + no * half * sg, plane_no=no)
            hit = [f for f in bm.faces if abs((f.calc_center_median() - Vector(co)).dot(no)) < half * 0.98]
            for f in hit:
                f.material_index = 2
            if hit:
                for f in bmesh.ops.inset_region(bm, faces=hit, thickness=half * 0.3, depth=-0.012, use_even_offset=False)["faces"]:
                    f.material_index = 3
        bm.normal_update()
        kinds = ("face", "edge", "seam", "wall")
        for f in bm.faces:
            if f.calc_area() > 1e-7:
                n = t @ f.normal
                g.flat([center + t @ v.co for v in f.verts], [col(center + t @ v.co, n, kinds[min(f.material_index, 3)]) for v in f.verts])
        bm.free()
    shard(Vector((0, 0, 0.27)), 0.17, 0.11, 0.86, tilt, [((0, 0, 0.06), (0, 0, 1), 0.011), ((0, 0, 0.2), (0.5, 0, 1), 0.011), ((0, 0, 0.33), (0.5, 0, 1), 0.007), ((0.02, 0, 0), (1, 0, 0.12), 0.009)], 0.45)
    a = 0.6 + i * 2.4
    lean = Matrix.Rotation(a, 3, "Z") @ Matrix.Rotation(-0.95, 3, "Y")
    shard(polar(a, 0.27, 0.12), 0.1, 0.075, 0.4, lean, [((0, 0, 0.05), (0.4, 0, 1), 0.009)], -0.5)
    dirt = _moss((0.3, 0.28, 0.29), 0.5)
    for k in range(6):
        b = k * 1.05 + g.u(-0.3, 0.3)
        s = g.u(0.11, 0.2)
        g.rock(polar(b, g.u(0.26, 0.4), s * 0.3), (s * 1.25, s, s * 0.75), dirt, points=13, bevel=0.012, warp=0.04)
    rubble(g, 6, 0.4, 0.6, host((0.1, 0.1, 0.12)), size=(0.03, 0.06))
    return [g.build()]


# --- plants ---------------------------------------------------------------------------------------

def fiber_plant(o, i):
    """Tuft of folded strap blades round a husk of old fibre, threads peeling off, two plumed tassels."""
    g = Geo(o, 900 + i)
    hp.fibre(g, (1.15, 1.35)[i], 17 + 4 * i, tassels=2 + i, w=0.052)
    return [g.build()]


def water_bulb_plant(o, i):
    """Ribbed stalk carrying a lobed water bladder in a calyx, side bladders budding below it."""
    g = Geo(o, 1000 + i)
    hp.water_bulb(g, (0.52, 0.68)[i], (0.235, 0.255)[i], 8 + i, 3 + i, sides=20)
    return [g.build()]


def resin_pod(o, i):
    """Bowed woody stalk; its husk has split into four rinds round a swollen core of amber sap that
    beads and drips. Waxy, notched leaves at the foot."""
    g = Geo(o, 1100 + i)
    h = (0.52, 0.66)[i]
    a0 = 0.6 + i * 2
    pts = curve([(0, 0, -0.03), polar(a0 + 3.14, 0.05, h * 0.45), polar(a0, 0.07, h * 0.9), polar(a0, 0.14, h)], 6)
    g.tube(pts, [0.075, 0.055, 0.045, 0.04, 0.04, 0.045, 0.06], 8, lambda t, a: (*mix((0.34, 0.27, 0.22), (0.52, 0.47, 0.32), t), 0.0), lines=8, tip=False)
    ax = Vector((math.cos(a0) * 0.35, math.sin(a0) * 0.35, 1)).normalized()
    c = pts[-1]
    r = (0.18, 0.2)[i]
    g.lathe(c, ax, [(0.3 * r, 0.0), (0.86 * r, 0.4 * r), (1.0 * r, 1.0 * r), (0.8 * r, 1.65 * r), (0.4 * r, 2.15 * r), (0.0, 2.35 * r)], 14,
            lambda k, a: (*ramp([(0.5, 0.26, 0.12), (0.7, 0.38, 0.14), (0.8, 0.5, 0.2), (0.86, 0.64, 0.34)], k), 0.22 + 0.24 * k),
            lobe=lambda k, a: (1 + 0.06 * math.sin(a * 5 + k * 7) + 0.03 * math.sin(a * 9), 0.0))
    s = ax.cross(Vector((0, 1, 0.1))).normalized()
    b = ax.cross(s)
    for k in range(4):  # rinds
        a = k * math.tau / 4 + 0.3
        q = s * math.cos(a) + b * math.sin(a)
        curl = g.u(1.35, 1.75)
        g.leaf(curve([c - ax * r * 0.12, c + q * r * 0.98 + ax * r * 0.25, c + q * r * 1.2 + ax * r * 1.1, c + q * r * curl + ax * r * g.u(1.7, 2.1)], 5),
               lambda t: r * 0.66 * math.sin(0.45 + t * 2.6), ax.cross(q),
               lambda t, x: (*mix(ramp([(0.4, 0.34, 0.24), (0.52, 0.5, 0.32), (0.56, 0.42, 0.28)], t), (0.7, 0.62, 0.42), 0.4 * (1 - abs(x))), 0.0),
               fold=-0.4, cross=2, veins=7, slant=0.6)
    for k in range(9):  # sap beads: some hang on a thread
        a = g.u(0, 6.28)
        z = g.u(0.5, 1.7)
        q = s * math.cos(a) + b * math.sin(a)
        g.dome(c + q * r * 0.95 * math.sin(z * 1.25) ** 0.5 + ax * r * z, q + ax * 0.2, r * g.u(0.09, 0.17), r * 0.13, 6, (0.9, 0.66, 0.34, 0.5), rim=(0.72, 0.4, 0.16))
    for k in range(3):
        a = a0 + k * 2.1
        p = c + polar(a, r * 0.8, 0.1 * r)
        ln = g.u(0.08, 0.2)
        g.lathe(p, (0, 0, -1), [(0.02, -0.05), (0.008, ln * 0.4), (0.009, ln * 0.7), (0.024, ln), (0, ln + 0.028)], 6, lambda k, a: (0.84, 0.54, 0.22, 0.4))
    for k in range(7):
        a = k * 2.4 + i
        hp.leafy(g, polar(a, 0.04, -0.01), a, g.u(0.28, 0.44), g.u(0.14, 0.3), 0.075, [(0.36, 0.4, 0.27), (0.5, 0.56, 0.34), (0.64, 0.62, 0.4)], (0.68, 0.66, 0.42), segs=5)
    return [g.build()]


def mender_frond(o, i):
    """Medicinal fern: arching pinnate fronds with fiddlehead tips unrolling round a pale luminous heart."""
    g = Geo(o, 1200 + i)
    n = 7 + i
    for k in range(n):
        a = k * 2.4 + g.u(-0.2, 0.2)
        young = k < 2
        ln = g.u(0.85, 1.1) * (0.8 if young else 1.0)
        out = ln * (0.22 if young else g.u(0.5, 0.68))
        b = polar(a, 0.05)
        top = b + polar(a, out, ln * (0.86 if young else 0.7))
        r = 0.06
        curl = [top + polar(a, r * 1.4, -r * 0.6), top + polar(a, r * 0.9, -r * 1.9), top + polar(a, -r * 0.2, -r * 1.5), top + polar(a, r * 0.35, -r * 0.7)]
        pts = curve([b, b + polar(a, out * 0.2, ln * 0.45), b + polar(a, out * 0.65, ln * (0.85 if young else 0.74)), top], 9) + (curl if young else curl[:2])
        m = len(pts) - 1
        g.tube(pts, [0.02 * (1 - 0.75 * q / m) for q in range(m + 1)], 4, lambda t, a: (*mix((0.4, 0.46, 0.38), (0.72, 0.8, 0.66), t), 0.12 + 0.2 * t), tip=False)
        side = polar(a + 1.57)
        for q in range(2, 10):  # leaflets in pairs, longest low on the frond
            t = q / 10
            w = (0.2 if not young else 0.1) * math.sin(0.5 + t * 2.4) * ln
            p = pts[q]
            d = (pts[q + 1] - pts[q - 1]).normalized()
            for sg in (-1, 1):
                e = p + side * sg * w + d * w * 0.45 - Vector((0, 0, w * 0.22))
                g.leaf([p, p.lerp(e, 0.5) + Vector((0, 0, w * 0.12)), e], lambda u, w=w: 0.2 * w if u else 0.08 * w, d,
                       lambda u, x: (*mix(ramp([(0.5, 0.62, 0.52), (0.62, 0.74, 0.62), (0.82, 0.86, 0.74)], u), (0.74, 0.86, 0.74), 0.4 * (1 - abs(x))),
                                     0.1 + 0.32 * (1 - abs(x)) * (1 - u)), fold=0.3)
    for k in range(5):  # heart: clasping scales round a bead
        a = k * math.tau / 5
        g.leaf([polar(a, 0.05, -0.02), polar(a, 0.1, 0.08), polar(a, 0.05, 0.17)], lambda t: 0.055, polar(a + 1.57), lambda t, x: (*mix((0.42, 0.5, 0.42), (0.7, 0.76, 0.64), t), 0.05), fold=-0.3)
    g.dome((0, 0, 0.03), UP, 0.065, 0.12, 8, (0.74, 0.9, 0.78, 0.8), rim=(0.5, 0.7, 0.58, 0.4))
    return [g.build()]


# --- crash debris ---------------------------------------------------------------------------------

def crash_debris(o, i):
    """Torn hull plating, a snapped strut and a crushed tank, half sunk into the ground."""
    random.seed(1300 + i)
    parts = []
    hull = (0.62, 0.65, 0.7)
    stripe = (0.95, 0.45, 0.12)
    for k in range(2):
        sx, sy = (1.4, 0.9) if k == 0 else (0.8, 0.6)
        bpy.ops.mesh.primitive_grid_add(x_subdivisions=8, y_subdivisions=6, size=1.0,
                                        location=at(o, (k - 0.5) * 0.4, (0.5 - k) * 0.3, 0.25 + 0.15 * k))
        plate = bpy.context.active_object
        plate.scale = (sx, sy, 1)
        plate.rotation_euler = (random.uniform(-0.6, 0.6), random.uniform(0.5, 1.0) * (1 if k else -1),
                                random.random() * math.tau)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        lib.texture("dent", "CLOUDS", 0.25)
        lib.displace(plate, "dent", 0.12)
        sol = plate.modifiers.new("solid", "SOLIDIFY")
        sol.thickness = 0.04
        plate = lib._bake_modifiers(plate)

        def plate_col(co, n, k=k):
            rel = co - Vector(o)
            band = abs(math.sin(rel.x * 3.0 + rel.y * 1.0 + k)) < 0.18
            panel = abs(math.sin(rel.x * 7.0)) < 0.06 or abs(math.sin(rel.y * 7.0)) < 0.06
            c = stripe if band else hull
            if panel:
                c = lerp3(c, (0.2, 0.2, 0.24), 0.6)
            scorch = max(0.0, noise.noise(rel * 2.5))
            c = lerp3(c, (0.12, 0.1, 0.1), scorch * 0.8)
            return (*c, 0.0)
        parts.append(P(plate, plate_col))
    # Snapped strut.
    a = random.random() * math.tau
    d = Vector((math.cos(a), math.sin(a), 0.6)).normalized()
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.06, depth=1.1, location=Vector(at(o, 0.1, -0.1, 0.25)) + d * 0.2,
                                        rotation=d.to_track_quat("Z", "Y").to_euler())
    parts.append(P(bpy.context.active_object, solid((0.3, 0.3, 0.33))))
    # Crushed tank with a glowing status light.
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=0.2, depth=0.6, location=at(o, -0.45, 0.35, 0.18),
                                        rotation=(math.pi * 0.5, 0, a))
    tank = bpy.context.active_object
    tank.scale = (1.0, 0.75, 1.0)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    parts.append(P(tank, lambda co, n: (*lerp3((0.75, 0.78, 0.82), (0.35, 0.36, 0.4), max(0.0, -n.z)), 0.0)))
    parts.append(P(blob(at(o, -0.45, 0.35, 0.36), (0.04, 0.04, 0.03), None, segments=8, rings=4),
                   solid((0.3, 1.0, 0.8), 1.0)))
    return parts


def spore_shroom(o, i):
    """Violet mushrooms with pleated caps, a torn collar and papery spore sacs hung from the gills."""
    g = Geo(o, 1500 + i)
    for (x, y, h, cap) in ((0.0, 0.0, 1.25, 0.48), (0.42, 0.2, 0.8, 0.33), (-0.3, 0.38, 0.52, 0.22))[: 2 + (i % 2)]:
        hp.spore_shroom(g, Vector((x, y, 0)), h * (1.0, 1.08)[i], cap, polar(g.u(0, 6.28), g.u(0.05, 0.12)), sacs=7 if cap > 0.4 else (5 if cap > 0.3 else 3),
                        sides=22 if cap > 0.4 else 16, warts=8 if cap > 0.4 else 4)
    for k in range(3):  # pins pushing up
        a = 3.6 + k * 0.7
        hp.capped(g, polar(a, 0.3 + 0.08 * k), 0.1 + 0.04 * k, 0.05, polar(a, 0.02), [(0, 0.8), (0.7, 0.6), (0.95, 0.1), (0.4, -0.05)],
                  [hp.SHROOM_CAP[q] for q in (1, 2, 3, 4)], [0.0] * 4, hp.SHROOM_STEM, sides=8, gills=1, stem_r=0.5, stem_segs=2, stem_sides=5)
    return [g.build()]


def lumen_cap_patch(o, i):
    """A troop of bell caps on a hummock of moss and rotted wood; the light sits in the pleats and gills."""
    g = Geo(o, 1600 + i)
    n = 9 + 2 * i
    for k in range(n):
        a = k * 2.4 + g.u(-0.3, 0.3)
        d = 0.42 * math.sqrt((k + 0.3) / n)
        h = 0.4 * (1 - 0.6 * k / n) * g.u(0.8, 1.15)
        hp.lumen_cap(g, polar(a, d, 0.05 * (1 - d)), h, 0.055 + h * 0.21, polar(a, h * 0.18), sides=11 if k < 5 else 9, open_=1.0 if k < n - 3 else 0.2)
    g.lathe((0, 0, -0.06), UP, [(0.54, 0.0), (0.44, 0.08), (0.25, 0.115), (0.0, 0.125)], 16, lambda k, a: (*mix((0.28, 0.25, 0.23), (0.38, 0.43, 0.33), k + 0.3 * math.sin(a * 5)), 0.0),
            lobe=lambda k, a: (1 + 0.16 * math.sin(a * 3 + i) + 0.09 * math.sin(a * 7), 0.0))
    for k in range(22):  # moss tufts
        a, d = g.u(0, 6.28), g.u(0.15, 0.42)
        g.leaf([polar(a, d, 0.0), polar(a, d + 0.03, 0.09), polar(a + 0.2, d + 0.08, g.u(0.07, 0.12))], lambda t: 0.022, polar(a + 1.57),
               lambda t, x: (*mix((0.34, 0.41, 0.32), (0.56, 0.64, 0.46), t), 0.0), fold=0.2)
    return [g.build()]


KINDS = {
    # node id: (builder, variants, sway, ao distance, face budget per variant, or 0 = hand-placed triangles, no decimation)
    "iron_vein": (iron_vein, 3, False, 0.5, 0),
    "copper_vein": (copper_vein, 3, False, 0.5, 0),
    "glow_crystal_node": (glow_crystal_node, 2, False, 0.4, 0),
    "loose_stones": (loose_stones, 3, False, 0.25, 0),
    "rock": (rock, 3, False, 0.8, 0),
    "fiber_plant": (fiber_plant, 2, True, 0.3, 0),
    "water_bulb_plant": (water_bulb_plant, 2, True, 0.25, 0),
    "resin_pod": (resin_pod, 2, True, 0.25, 0),
    "mender_frond": (mender_frond, 2, True, 0.3, 0),
    "crash_debris": (crash_debris, 3, False, 0.6, 1400),
    "quartz_outcrop": (quartz_outcrop, 3, False, 0.4, 0),
    "spore_shroom": (spore_shroom, 2, True, 0.4, 0),
    "lumen_cap_patch": (lumen_cap_patch, 2, False, 0.2, 0),
    "sulfur_crust": (sulfur_crust, 3, False, 0.3, 0),
    "titanium_seam": (titanium_seam, 3, False, 0.5, 0),
    "magmatite_vein": (magmatite_vein, 3, False, 0.4, 0),
    "lithium_salt_crust": (lithium_salt_crust, 3, False, 0.2, 0),
    "umbral_vein": (umbral_vein, 3, False, 0.4, 0),
    "tender_relic_node": (tender_relic_node, 2, False, 0.3, 0),
}


# Stones also export a simple far mesh per variant, F0, F1, ... (NodeVisuals swaps it in by distance; their
# hard edges leave the importer's automatic LODs almost nothing to collapse).
FAR = ("iron_vein", "copper_vein", "glow_crystal_node", "loose_stones", "rock", "quartz_outcrop", "sulfur_crust", "titanium_seam",
       "magmatite_vein", "lithium_salt_crust", "umbral_vein", "tender_relic_node")


def build_kind(name):
    lib.reset()
    lib.material("flora", "Flora", (1, 1, 1), rough=0.6)
    lib.material("node", "Node", (1, 1, 1), rough=0.6)
    builder, count, sway, ao, budget = KINDS[name]
    objs = []
    for v in range(count * (2 if name in FAR else 1)):
        far = v >= count
        origin = Vector((v * VARIANT_SPACING, 0, 0))
        random.seed(sum(map(ord, name)) * 10 + v)
        Geo.far = far
        parts = builder(origin, v % count)
        Geo.far = False
        obj = lib.join(parts, ("F%d" if far else "V%d") % (v % count), tuple(origin))
        finish(obj, sway=sway, ao_distance=ao, budget=budget, ground=budget == 0, ao_floor=0.5 if budget == 0 else 0.35)
        objs.append(obj)
    for obj in objs:
        obj.location = (0, 0, 0)
    return objs


def render_preview(name, objs, out_dir):
    for v, obj in enumerate(objs):
        obj.location = (v * 2.6 - (len(objs) - 1) * 1.3, 0, 0)
    m = lib.MATS["flora"]
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    nt.links.new(col.outputs["Color"], p.inputs["Base Color"])
    nt.links.new(col.outputs["Color"], p.inputs["Emission Color"])
    nt.links.new(col.outputs["Alpha"], p.inputs["Emission Strength"])
    lib.setup_render(900, 420, samples=48)
    lib.world((0.35, 0.3, 0.38), 0.9)
    lib.light("SUN", (6, -8, 12), 3.0, (1.0, 0.85, 0.75))
    lib.camera((0, -len(objs) * 2.6, 1.6), (0, 0, 0.45), lens=45)
    lib.render(os.path.join(out_dir, "node_%s.png" % name))


def main():
    a = lib.args()
    only = a.get("only", "")
    for name in KINDS:
        if only and name not in only.split(","):
            continue
        objs = build_kind(name)
        print("NODE %s faces: %d" % (name, lib.face_count(objs)))
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            render_preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
