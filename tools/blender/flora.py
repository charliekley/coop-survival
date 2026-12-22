"""Builds the world's flora and rock models in Blender and exports one .glb per kind.

Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/flora.py -- --out assets/models/flora --renders DIR [--only NAME]

Every kind exports variants as objects V0, V1, ... with their origin on the ground. Instead of
textures each mesh carries what the game's flora shader reads:
- colour attribute "Col": albedo (sRGB values) x baked ambient occlusion, alpha = glow mask
- UV.x: sway weight (0 at the base, 1 at the top; 0 for rigid things like rocks)
- UV.y: line phase: the shader darkens a groove at every half-integer (gills, ribs, veins; see organic.py)
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
from lib import skin_chain  # noqa: E402
from organic import UP, Geo, curve, mix, polar, ramp, smooth  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

VARIANT_SPACING = 60.0  # variants are built side by side so they don't shade each other's AO


# --- painting -------------------------------------------------------------------------------------

def lerp3(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def paint(obj, fn):
    """fn(world_co, world_normal) -> (r, g, b, glow). Writes the "Col" corner attribute."""
    me = obj.data
    layer = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    mw = obj.matrix_world
    nm = mw.to_3x3()
    for poly in me.polygons:
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index]
            r, g, b, a = fn(mw @ v.co, (nm @ v.normal).normalized())
            layer.data[li].color = (r, g, b, a)
    return obj


def solid(color, glow=0.0):
    return lambda co, n: (*color, glow)


def gradient_z(c0, c1, z0, z1, glow=0.0):
    return lambda co, n: (*lerp3(c0, c1, (co.z - z0) / max(z1 - z0, 1e-3)), glow)


def decimate(obj, budget):
    """Collapse-decimates obj down to about `budget` faces (colour attributes are interpolated)."""
    faces = len(obj.data.polygons)
    if budget <= 0 or faces <= budget:
        return
    mod = obj.modifiers.new("Decimate", "DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = budget / faces
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def finish(obj, sway=True, ao_distance=0.6, ao_floor=0.35, budget=0, ground=False):
    """After joining a variant: decimate to the face budget, bake AO into "Col", set UV.x sway
    weight and UV.y line phase (organic.Geo, else 0), single material. `ground`: the ground plane
    occludes too (darker undersides)."""
    decimate(obj, budget)
    me = obj.data
    occluders = [obj]
    if ground:
        r, at_ = 12.0, obj.matrix_world.translation
        plane = bpy.data.meshes.new("ground")
        plane.from_pydata([(-r, -r, 0), (r, -r, 0), (r, r, 0), (-r, r, 0)], [], [(0, 1, 2, 3)])
        floor = bpy.data.objects.new("ground", plane)
        bpy.context.scene.collection.objects.link(floor)
        floor.matrix_world.translation = at_ + Vector((0, 0, -0.02))
        occluders.append(floor)
    ao = lib.compute_ao(occluders, ao_distance)[obj.name]
    if ground:
        bpy.data.objects.remove(floor)
    col = me.color_attributes["Col"]
    for loop in me.loops:
        k = ao_floor + (1.0 - ao_floor) * ao[loop.vertex_index]
        r, g, b, glow = col.data[loop.index].color
        col.data[loop.index].color = (r * k, g * k, b * k, glow)
    me.color_attributes.active_color = col
    zs = [v.co.z for v in me.vertices]
    z0, z1 = min(zs), max(zs)
    lines = me.uv_layers.get("Lines")
    phase = [d.uv[1] for d in lines.data] if lines else None
    if lines:
        me.uv_layers.remove(lines)
    uv = me.uv_layers.new(name="UVMap")
    for loop in me.loops:
        z = me.vertices[loop.vertex_index].co.z
        uv.data[loop.index].uv = (((z - z0) / max(z1 - z0, 1e-3)) if sway else 0.0, phase[loop.index] if phase else 0.0)
    me.materials.clear()
    me.materials.append(lib.MATS["flora"])
    obj.select_set(False)
    return obj


def variant(name, index, builder, sway=True, ao_distance=0.6, budget=0, ground=False):
    """Builds one variant at its own spot, joins it into V<index> with the origin on the ground."""
    origin = Vector((index * VARIANT_SPACING, 0, 0))
    random.seed(sum(map(ord, name)) * 10 + index)
    parts = builder(origin, index)
    obj = lib.join(parts, "V%d" % index, tuple(origin))
    finish(obj, sway=sway, ao_distance=ao_distance, budget=budget, ground=ground,
           ao_floor=0.5 if ground else 0.35)
    return obj


def at(origin, x, y, z):
    return (origin.x + x, origin.y + y, origin.z + z)


def P(part, fn):
    return paint(part, fn)


# --- kinds ----------------------------------------------------------------------------------------

def giant_mushroom(o, i):
    """Mushroom tree of the grove: buttressed fibrous stem, torn ring, a thin drooping cap with deep gills
    and rim threads that end in beads. 0 = wide parasol, 1 = tall with an umbo, 2 = bell."""
    g = Geo(o, 7100 + i)
    h = (9.0, 12.0, 7.5)[i]
    cap_r = (4.2, 5.2, 3.4)[i]
    lean = ((0.7, 0.3), (-1.0, 0.45), (0.35, -0.6))[i]
    stem = curve([(0, 0, -0.35), (lean[0] * 0.5, lean[1] * 0.5, h * 0.33), (lean[0], lean[1], h * 0.68),
                  (lean[0] * 0.7, lean[1] * 0.7, h - 0.1)], 9)
    top = stem[-1]
    rad = [0.34 + 0.4 * (1 - k / 9) ** 1.5 + 0.42 * (1 - k / 9) ** 7 + 0.16 * smooth(0.8, 1.0, k / 9) for k in range(10)]

    def stem_col(t, a):
        c = ramp([(0.28, 0.21, 0.32), (0.43, 0.35, 0.47), (0.54, 0.46, 0.57), (0.6, 0.52, 0.62)], t * 1.2)
        return (*mix(c, (0.42, 0.33, 0.5), 0.35 * max(0.0, math.sin(a * 5 + t * 4))), 0.0)
    g.tube(stem, rad, 12, stem_col, lines=18, tip=False,
           lobe=lambda t, a: 1.0 + (0.34 * (1 - t) ** 5 + 0.04) * math.cos(a * 5 + i))
    for r in range(5):  # roots gripping the ground
        a = (r + g.u(-0.25, 0.25)) * math.tau / 5 - i / 5
        ln = g.u(1.5, 2.3)
        side = polar(a + 1.57, g.u(-0.4, 0.4))
        g.tube(curve([polar(a, 0.7, 0.5), polar(a, 1.15, 0.14) + side * 0.4, polar(a, ln, -0.18) + side], 4),
               [0.3, 0.24, 0.16, 0.1, 0.03], 5, lambda t, a: (*mix((0.4, 0.31, 0.44), (0.25, 0.18, 0.27), t), 0.0))
    # Torn ring below the cap.
    cols = 18
    zr = 0.8
    ctr = stem[7]
    tear = [g.u(0.55, 1.15) for _ in range(cols)]
    rows, cs = [], []
    for k, (r, z) in enumerate(((0.36, 0.12), (0.8, -0.05), (1.02, -0.5))):
        rows.append([ctr + polar(j * math.tau / cols, r * (1 + 0.05 * math.sin(j * 2.1)), z * (tear[j] if k == 2 else 1.0)) for j in range(cols)])
        cs.append([(*ramp([(0.72, 0.66, 0.74), (0.6, 0.48, 0.62), (0.84, 0.7, 0.74)], k / 2), 0.25 if k == 2 else 0.0)] * cols)
    g.grid(rows, cs, wrap=True, ref=ctr + Vector((0, 0, -1.5)))
    # Cap.
    n = 32
    rise = (0.36, 0.3, 0.7)[i] * cap_r
    droop = (0.1, 0.05, 0.16)[i] * cap_r
    p1, p2 = g.u(0, 6), g.u(0, 6)

    def cap_at(u, a):
        wob = 0.035 * math.sin(a * 5 + p1) + 0.03 * math.sin(a * 3 + p2)
        r = cap_r * math.sin(min(u, 1.0) * 1.57) ** 0.9 * (1 + wob * u * u)
        z = rise * math.cos(u * 1.57) ** (0.75 if i != 2 else 0.6) - droop * u ** 6
        z += cap_r * (0.045 * math.sin(a * 3 + p1 + 1) + 0.03 * math.sin(a * 7 + p2)) * u ** 4
        if i == 1:
            z += cap_r * 0.09 * math.exp(-(u / 0.16) ** 2)
        return top + polar(a, r, z - 0.05)
    us = (0.0, 0.13, 0.3, 0.5, 0.7, 0.86, 0.96, 1.0)

    def cap_col(u, a):
        c = ramp([(0.32, 0.17, 0.34), (0.42, 0.21, 0.43), (0.54, 0.29, 0.51), (0.64, 0.4, 0.57), (0.8, 0.62, 0.69)], u)
        c = mix(c, (0.36, 0.14, 0.4), 0.4 * max(0.0, math.sin(a * 7 + p1)) * u * (1.1 - u) * 3)
        return (*c, 0.06 + 0.24 * smooth(0.82, 1.0, u))
    rows = [[cap_at(u, j * math.tau / n) for j in range(1 if u == 0 else n + 1)] for u in us]
    cs = [[cap_col(u, j * math.tau / n) for j in range(1 if u == 0 else n + 1)] for u in us]
    ph = [[j / n * 64 for j in range(1 if u == 0 else n + 1)] for u in us]
    g.grid(rows, cs, ph, ref=top + Vector((0, 0, -cap_r)))
    # Gills: vaulted underside, one groove per gill.
    rows, cs, ph = [], [], []
    for k, u in enumerate((1.0, 0.93, 0.6, 0.3, 0.1)):
        row = []
        for j in range(n + 1):
            p = cap_at(u, j * math.tau / n)
            row.append(p - Vector((0, 0, (0.0, 0.16, 0.42, 0.7, 0.75)[k] * rise * (0.9 if i != 2 else 0.6))))
        rows.append(row)
        c = ramp([(0.84, 0.62, 0.7), (0.72, 0.5, 0.62), (0.6, 0.42, 0.6), (0.5, 0.34, 0.54)], k / 4)
        cs.append([(*c, (0.3, 0.34, 0.3, 0.2, 0.1)[k])] * (n + 1))
        ph.append([j * 3.0 for j in range(n + 1)])
    g.grid(rows, cs, ph, ref=top + Vector((0, 0, cap_r * 2)))
    # Warts left over from the veil, thicker towards the middle.
    for k in range(13 + i):
        u, a = 0.16 + 0.62 * g.rnd.random() ** 0.8, k * 2.4 + g.u(-0.3, 0.3)
        p, q, s = cap_at(u, a), cap_at(u + 0.03, a), cap_at(u, a + 0.05)
        nor = (q - p).cross(s - p).normalized()
        nor = nor if nor.z > 0 else -nor
        sz = cap_r * g.u(0.035, 0.075) * (1.15 - u * 0.5)
        g.dome(p - nor * sz * 0.12, nor, sz, sz * 0.5, 6, (0.8, 0.72, 0.74, 0.28), rim=(0.5, 0.3, 0.46, 0.05))
    # Rim threads.
    for k in range(11):
        a = k * math.tau / 11 + g.u(-0.2, 0.2)
        p = cap_at(0.985, a)
        ln = cap_r * g.u(0.12, 0.42)
        d = polar(a + 1.57, g.u(-0.15, 0.15))
        g.tube([p, p + Vector((0, 0, -ln * 0.5)) + d, p + Vector((0, 0, -ln))], [0.035, 0.022, 0.022], 3,
               lambda t, a: (*mix((0.72, 0.5, 0.62), (0.7, 0.62, 0.66), t), 0.1), tip=False)
        g.lathe(p + Vector((0, 0, -ln)), (0, 0, -1), [(0, -0.05), (0.075, 0.05), (0, 0.2)], 5,
                lambda k, a: (0.62, 0.84, 0.78, 0.7))
    # Young ones at the foot.
    for k in range(2):
        a, r = g.u(0, 6.28), g.u(1.1, 1.6)
        b, s = polar(a, r), g.u(0.5, 0.95)
        t = b + polar(a, 0.18 * s, s)
        g.tube(curve([b + Vector((0, 0, -0.1)), b + Vector((0, 0, s * 0.5)), t], 3), [0.12 * s, 0.09 * s, 0.07 * s, 0.08 * s], 6,
               lambda t, a: (*mix((0.42, 0.34, 0.44), (0.74, 0.68, 0.74), t), 0.0), tip=False)
        g.lathe(t, polar(a, 0.2, 1.0), [(0, 0.34 * s), (0.2 * s, 0.27 * s), (0.36 * s, 0.05 * s), (0.36 * s, -0.08 * s), (0.08 * s, 0.03 * s)],
                9, lambda k, a: (*ramp([(0.36, 0.14, 0.34), (0.58, 0.26, 0.5), (0.82, 0.6, 0.68), (0.6, 0.42, 0.58)], k), 0.12),
                lines=18, ref=t)
    return [g.build()]


def bulb_tree(o, i):
    """Lantern tree: ribbed, root-flared trunk, sepals cupping a lobed translucent bulb, seed lanterns on
    arching stalks and long strap leaves hanging under the crown."""
    g = Geo(o, 7200 + i)
    h = (4.7, 6.2, 5.3)[i]
    r = (1.0, 1.2, 1.1)[i]
    tall = (1.05, 1.3, 0.9)[i]
    bend = ((0.35, 0.1), (-0.3, 0.35), (0.1, -0.45))[i]
    trunk = curve([(0, 0, -0.25), (bend[0], bend[1], h * 0.4), (-bend[0] * 0.3, bend[1] * 0.3, h * 0.75),
                   (bend[0] * 0.2, bend[1] * 0.2, h)], 8)
    top = trunk[-1]
    rad = [0.15 + 0.17 * (1 - k / 8) + 0.16 * (1 - k / 8) ** 6 + 0.1 * smooth(0.86, 1.0, k / 8) for k in range(9)]
    g.tube(trunk, rad, 9, lambda t, a: (*mix(ramp([(0.3, 0.22, 0.29), (0.42, 0.32, 0.4), (0.52, 0.42, 0.47)], t),
                                             (0.55, 0.46, 0.46), 0.3 * max(0.0, math.sin(t * 40))), 0.0),
           rings=13, tip=False, lobe=lambda t, a: 1.0 + (0.42 * (1 - t) ** 7 + 0.05) * math.cos(a * 4 + i))
    # Bulb: a lobed gourd, light pooling in its base.
    lobes = (7, 6, 8)[i]
    prof = [(0.12, 0.02), (0.62, 0.14), (0.95, 0.52), (1.0, 0.95), (0.82, 1.4), (0.46, 1.74), (0.16, 1.88), (0.0, 2.1)]
    prof = [(x * r, z * r * tall) for x, z in prof]
    g.lathe(top, (bend[0] * 0.15, bend[1] * 0.15, 1), prof, lobes * 2,
            lambda k, a: (*ramp([(0.3, 0.55, 0.55), (0.3, 0.47, 0.56), (0.4, 0.38, 0.58), (0.55, 0.34, 0.56), (0.68, 0.42, 0.56), (0.42, 0.24, 0.34)], k),
                          0.62 * (1 - smooth(0.05, 0.75, k)) + 0.06),
            lobe=lambda k, a: (1.0 + 0.085 * math.cos(a * lobes) * math.sin(k * 3.1), 0.0), lines=lobes, phase0=0.0)
    for s in range(6):  # sepals
        a = s * math.tau / 6 + g.u(-0.15, 0.15)
        out = r * 1.08
        pts = curve([top + polar(a, 0.12, -0.12), top + polar(a, out * 0.75, 0.05 * r), top + polar(a, out * 1.14, 0.62 * r * tall),
                     top + polar(a, out * g.u(1.2, 1.5), g.u(0.8, 1.1) * r * tall)], 4)
        g.leaf(pts, lambda t: r * 0.36 * math.sin(0.35 + t * 2.6) ** 0.8, polar(a + 1.57),
               lambda t, s: (*mix(ramp([(0.3, 0.38, 0.35), (0.4, 0.51, 0.43), (0.64, 0.48, 0.5)], t), (0.6, 0.62, 0.46), 0.25 * (1 - abs(s))), 0.0),
               fold=-0.35, veins=5)
    for s in range(6):  # strap leaves
        a = s * math.tau / 6 + 0.5 + g.u(-0.25, 0.25)
        ln = r * g.u(1.1, 1.75)
        pts = curve([top + polar(a, 0.1, -0.15), top + polar(a, ln * 0.62, 0.12), top + polar(a, ln, -0.45 * ln),
                     top + polar(a, ln * 1.05, -1.0 * ln)], 5)
        g.leaf(pts, lambda t: 0.15 * r * (1 - t * 0.75) * smooth(-0.15, 0.2, t), polar(a + 1.57),
               lambda t, s: (*mix(ramp([(0.26, 0.37, 0.33), (0.38, 0.52, 0.44), (0.58, 0.58, 0.44)], t), (0.62, 0.66, 0.5), 0.3 * (1 - abs(s))), 0.0),
               fold=0.3, twist=g.u(-0.7, 0.7))
    for s in range(4 + i % 2):  # seed lanterns
        a = s * math.tau / (4 + i % 2) + g.u(-0.3, 0.3)
        ln, dr = r * g.u(1.05, 1.5), g.u(0.6, 1.5)
        base = trunk[7] + Vector((0, 0, g.u(-0.35, 0.1)))
        end = base + polar(a, ln, -dr)
        g.tube(curve([base, base + polar(a, ln * 0.6, 0.3), base + polar(a, ln * 0.98, -dr * 0.35), end], 4),
               [0.055, 0.04, 0.032, 0.026, 0.03], 4, lambda t, a: (0.38, 0.32, 0.3, 0.0), tip=False)
        sz = r * g.u(0.2, 0.29)
        g.lathe(end, (0, 0, -1), [(0.0, -0.1 * sz), (0.55 * sz, 0.12 * sz), (0.95 * sz, 0.85 * sz), (0.62 * sz, 1.7 * sz), (0, 2.3 * sz)], 8,
                lambda k, a: (*ramp([(0.34, 0.26, 0.26), (0.6, 0.34, 0.28), (0.78, 0.48, 0.3), (0.84, 0.62, 0.38)], k), 0.1 + 0.55 * smooth(0.2, 0.7, k)),
                lobe=lambda k, a: (1 + 0.1 * math.cos(a * 4), 0.0), lines=4)
    return [g.build()]


def coral_tree(o, i):
    """Antler coral: chalky branches that fork and flatten, each ending in a cup of open polyps."""
    g = Geo(o, 7300 + i)
    h0 = (1.15, 1.5)[i]
    height = h0 * 3.1
    deep, mid, pale = (0.36, 0.18, 0.2), (0.6, 0.33, 0.3), (0.82, 0.63, 0.54)

    def grow(p, d, length, r0, depth):
        steps = 3 if depth else 2
        pts, rad = [p], [r0]
        for k in range(steps):
            d = (d + Vector((g.u(-0.32, 0.32), g.u(-0.32, 0.32), 0.24))).normalized()
            p = p + d * (length / steps)
            pts.append(p)
            rad.append(max(r0 * (1 - (k + 1) / steps * 0.42), 0.03))
        z0, z1 = pts[0].z, pts[-1].z
        g.tube(pts, rad, (4, 5, 6, 8)[depth],
               lambda t, a: (*mix(ramp([deep, mid, mid, pale], (z0 + (z1 - z0) * t) / height), deep, 0.22 * max(0.0, math.sin(a * 2 + t * 9))), 0.0),
               rings=5 if depth > 1 else 0, tip=False)
        if depth == 0:  # polyp cup
            r = rad[-1]
            s = g.u(1.8, 2.7)
            g.lathe(pts[-1] - d * r * 0.4, d, [(r, 0.0), (r * s * 0.9, r * 2.4), (r * s * 1.25, r * 3.6), (r * s * 0.7, r * 3.0), (0, r * 1.4)], 6,
                    lambda k, a: (*ramp([pale, (0.9, 0.68, 0.6), (0.92, 0.76, 0.7), (0.74, 0.42, 0.5), (0.5, 0.24, 0.36)], k), (0.0, 0.15, 0.4, 0.6, 0.6)[int(k * 4)]),
                    lobe=lambda k, a: (1.0, 0.0), ref=pts[-1] - d * r * 3)
            return
        turn = g.u(0, 6.28)
        for b in range(3):
            a = turn + b * 2.1 + g.u(-0.45, 0.45)
            at_ = pts[-1] if b == 0 else pts[-1 - (b % 2)].lerp(pts[-1], g.u(0.2, 0.9))
            nd = (d * 0.55 + polar(a, g.u(0.65, 1.0), g.u(0.35, 0.8))).normalized()
            grow(at_, nd, length * g.u(0.62, 0.86), rad[-1] * 0.88, depth - 1)
    grow(Vector((0, 0, -0.12)), UP, h0, 0.24 + 0.05 * i, 3)
    g.lathe((0, 0, -0.1), UP, [(0.62, 0.0), (0.45, 0.14), (0.27, 0.34), (0.2, 0.6)], 10, lambda k, a: (*mix((0.26, 0.12, 0.14), deep, k), 0.0),
            lobe=lambda k, a: (1 + 0.24 * (1 - k) * math.cos(a * 5 + i), 0.0))
    return [g.build()]


def tube_cluster(o, i):
    """A colony of hollow, banded pipes with flared lips; a dim light sits deep in each throat."""
    g = Geo(o, 7400 + i)
    n = (7, 9)[i]
    for k in range(n):
        a = k * 2.4 + g.u(-0.3, 0.3)
        r = 0.16 + 0.17 * math.sqrt(k) if k else 0.0
        h = (2.3 - 0.21 * k) * g.u(0.85, 1.1)
        w = g.u(0.115, 0.165) * (1.12 - k * 0.03)
        base = polar(a, r, -0.08)
        lean = polar(a, 0.12 + r * 0.55)
        pts = curve([base, base + Vector((0, 0, h * 0.5)) + lean * 0.25, base + Vector((0, 0, h)) + lean], 6)
        tan = (pts[-1] - pts[-2]).normalized()
        hue = g.u(-0.05, 0.05)
        low, mid, lip = (0.16, 0.2, 0.22), (0.2 + hue, 0.42, 0.42), (0.6 + hue, 0.64, 0.52)
        rad = [w * (1.25, 0.95, 0.9, 1.05, 0.92, 1.0, 1.12)[m] for m in range(7)]
        g.tube(pts, rad, 8, lambda t, a: (*ramp([low, mix(low, mid, 0.6), mid, mid, mix(mid, lip, 0.6)], t), 0.0),
               rings=round(h * 7), tip=False)
        g.lathe(pts[-1], tan, [(w * 1.12, 0.0), (w * 1.45, w * 0.7), (w * 1.3, w * 0.85), (w * 0.85, w * 0.1), (w * 0.55, -w * 2.2), (0, -w * 2.6)], 9,
                lambda k, a: (*ramp([mix(mid, lip, 0.6), lip, (0.72, 0.72, 0.58), (0.24, 0.36, 0.36), (0.2, 0.5, 0.46), (0.3, 0.66, 0.58)], k),
                              (0, 0.05, 0.2, 0.25, 0.7, 0.9)[round(k * 5)]),
                lobe=lambda k, a: (1 + 0.05 * math.cos(a * 3 + hue * 60), 0.02 * math.sin(a * 2)), ref=pts[-1] - tan)
    for k in range(6):  # bud tubes and a crusty foot
        a, r = g.u(0, 6.28), g.u(0.4, 0.75)
        g.dome(polar(a, r, -0.04), polar(a, 0.3, 1), g.u(0.07, 0.12), g.u(0.12, 0.26), 6, (0.36, 0.5, 0.46, 0.15), rim=(0.16, 0.2, 0.2))
    g.lathe((0, 0, -0.12), UP, [(0.85, 0.0), (0.6, 0.16), (0.0, 0.24)], 10, lambda k, a: (0.2, 0.2, 0.2, 0.0), lobe=lambda k, a: (1 + 0.14 * math.sin(a * 3 + i), 0.0))
    return [g.build()]


def glow_shrub(o, i):
    """Lantern bush: a rosette of ribbed leaves and arching stalks, each hung with a papery husk that is
    split open over a glowing berry."""
    g = Geo(o, 7500 + i)
    n = (6, 8)[i]
    for k in range(n):
        a = k * math.tau / n + g.u(-0.3, 0.3)
        h, out = g.u(0.6, 1.2) * (1.0, 1.1)[i], g.u(0.35, 0.62)
        pts = curve([(0, 0, -0.05), polar(a, out * 0.35, h * 0.62), polar(a, out * 0.8, h), polar(a, out * 1.1, h * 0.86)], 4)
        g.tube(pts, [0.045, 0.034, 0.028, 0.022, 0.018], 4, lambda t, a: (*mix((0.34, 0.4, 0.33), (0.58, 0.62, 0.44), t), 0.0), tip=False)
        warm = k % 3
        s = g.u(0.085, 0.13)
        husk = (0.78, 0.68, 0.42) if warm else (0.5, 0.72, 0.62)
        berry = (0.85, 0.66, 0.34) if warm else (0.5, 0.8, 0.72)
        e = pts[-1]
        g.lathe(e, (0, 0, -1), [(0, 0.1 * s), (s * 0.85, 0.75 * s), (s * 0.7, 1.7 * s), (0, 2.2 * s)], 6, lambda k, a: (*berry, 0.75))
        for m in range(4):
            b = m * math.tau / 4 + a
            g.leaf([e, e + polar(b, s * 1.15, -0.55 * s), e + polar(b, s * 1.2, -1.5 * s), e + polar(b, s * g.u(1.1, 1.5), -2.15 * s)],
                   lambda t: s * 0.85 * math.sin(0.4 + t * 2.7), polar(b + 1.57), lambda t, s_: (*mix(husk, (0.8, 0.72, 0.52), t * 0.7), 0.1), fold=-0.3)
    for k in range(9 + 2 * i):  # leaves
        a = k * 2.4
        ln = g.u(0.42, 0.72) * (1.0 if k > 3 else 0.7)
        up = g.u(0.16, 0.36) if k > 3 else 0.5
        g.leaf(curve([polar(a, 0.03, 0.0), polar(a, ln * 0.45, up), polar(a, ln, up * 0.45)], 4),
               lambda t: 0.105 * math.sin(0.25 + t * 2.75) ** 0.9, polar(a + 1.57),
               lambda t, s: (*mix(ramp([(0.27, 0.45, 0.4), (0.38, 0.62, 0.52), (0.6, 0.74, 0.52)], t), (0.68, 0.78, 0.58), 0.45 * (1 - abs(s))), 0.0),
               fold=0.32, veins=6)
    return [g.build()]


def ribbon_grass(o, i):
    """Broad ribbon blades: folded along a pale midrib, arching over, tips dried to straw."""
    g = Geo(o, 7600 + i)
    for k in range(7):
        a = k * 2.4 + g.u(-0.3, 0.3)
        h = g.u(0.6, 1.15) * (1.0 if k < 4 else 0.7)
        out = h * g.u(0.25, 0.75)
        b = polar(a, 0.05)
        g.leaf(curve([b, b + polar(a, out * 0.16, h * 0.42), b + polar(a, out * 0.5, h * 0.8), b + polar(a, out, h * (0.98 if k < 3 else 0.82))], 4),
               lambda t: 0.07 * (1 - t) ** 0.6 * (0.5 + t * 1.7), polar(a + 1.57),
               lambda t, s: (*mix(ramp([(0.18, 0.32, 0.29), (0.24, 0.47, 0.42), (0.38, 0.6, 0.5), (0.62, 0.65, 0.48)], t), (0.5, 0.66, 0.52), 0.3 * (1 - abs(s))),
                             0.22 * t * t), fold=0.45, twist=g.u(-0.5, 0.5))
    return [g.build()]


def mushroom(o, i):
    """Knee-high grove mushroom: 0 = flared chanterelle funnel, 1 = domed cap with a ragged skirt."""
    g = Geo(o, 7700 + i)
    h = (0.75, 1.15)[i]
    lean = polar(1.0 + i * 2, 0.12)
    stem = curve([(0, 0, -0.06), lean * 0.2 + Vector((0, 0, h * 0.5)), lean + Vector((0, 0, h))], 4)
    pale, dusk = (0.74, 0.66, 0.57), (0.46, 0.37, 0.36)
    g.tube(stem, [0.15, 0.1, 0.085, 0.085, 0.1], 7, lambda t, a: (*mix(dusk, pale, t), 0.0), lines=7, tip=False)
    top = stem[-1]
    if i == 0:
        prof = [(0.1, 0.0), (0.26, 0.1), (0.52, 0.24), (0.6, 0.22), (0.48, 0.3), (0.2, 0.18), (0.0, 0.08)]
        cols = [(0.7, 0.56, 0.44), (0.7, 0.44, 0.34), (0.76, 0.46, 0.34), (0.84, 0.6, 0.42), (0.62, 0.3, 0.28), (0.44, 0.18, 0.24), (0.3, 0.12, 0.2)]
        glow = [0.1, 0.4, 0.4, 0.3, 0.0, 0.0, 0.0]
    else:
        prof = [(0.09, 0.08), (0.42, 0.1), (0.62, -0.04), (0.64, 0.02), (0.52, 0.24), (0.28, 0.4), (0.0, 0.44)]
        cols = [(0.5, 0.36, 0.42), (0.66, 0.48, 0.48), (0.8, 0.6, 0.52), (0.62, 0.36, 0.42), (0.48, 0.24, 0.36), (0.38, 0.18, 0.31), (0.3, 0.14, 0.27)]
        glow = [0.3, 0.45, 0.35, 0.1, 0.0, 0.0, 0.0]
    m = len(prof) - 1
    g.lathe(top, (lean.x, lean.y, 1.2), prof, 14, lambda k, a: (*cols[round(k * m)], glow[round(k * m)]), lines=42,
            lobe=lambda k, a: (1 + 0.07 * math.sin(a * 3 + i) * math.sin(k * 3.14), 0.045 * math.sin(a * 4 + 1) * math.sin(k * 3.14)),
            ref=top + Vector((0, 0, 0.16)))
    if i == 1:
        tear = [g.u(0.6, 1.3) for _ in range(9)]
        c = stem[3]
        g.grid([[c + polar(j * math.tau / 9, r, z * (tear[j] if q else 1)) for j in range(9)] for q, (r, z) in enumerate(((0.09, 0.04), (0.21, -0.12)))],
               [[(*pale, 0.0)] * 9, [(0.82, 0.7, 0.6, 0.1)] * 9], wrap=True, ref=c + Vector((0, 0, -1)))
        for k in range(5):
            a = k * 2.4
            g.dome(top + lean * 0.2 + polar(a, 0.32, 0.33), polar(a, 0.5, 1), 0.055, 0.035, 5, (0.8, 0.7, 0.64, 0.1), rim=(0.56, 0.34, 0.42))
    b, s = polar(3.5 + i, 0.2), 0.34  # a button beside it
    g.tube([b + Vector((0, 0, -0.04)), b + Vector((0.02, 0, s * 0.7))], [0.06, 0.04], 5, lambda t, a: (*mix(dusk, pale, t), 0.0), tip=False)
    g.lathe(b + Vector((0.02, 0, s * 0.62)), UP, [(0.03, 0.03), (0.13, 0.0), (0.1, 0.1), (0, 0.15)], 7, lambda k, a: (*ramp([cols[1], cols[2], cols[4]], k), 0.2 * (1 - k)))
    return [g.build()]


def coral_fan(o, i):
    """Sea-fan bush: ruffled, cupped fronds with radiating ribs, overlapping like shelves."""
    g = Geo(o, 7800 + i)
    for f in range(5):
        a = f * math.tau / 5 + g.u(-0.3, 0.3)
        r = (1.0, 0.72, 0.9, 0.62, 0.8)[f]
        spread = g.u(0.8, 1.05)
        root = polar(a, 0.05, -0.04)
        rows, cs, ph = [], [], []
        n = 8
        for q, u in enumerate((0.12, 0.45, 0.8, 1.0)):
            row, c, p = [], [], []
            for j in range(n + 1):
                b = (j / n - 0.5) * 2
                edge = 1 - 0.1 * b * b - 0.2 * b ** 6 + 0.05 * math.sin(j * 2.6 + f)
                w = b * spread * (0.35 + 0.65 * u)
                up = math.cos(w) * r * u * edge
                wide = math.sin(w) * r * u * edge
                cup = 0.12 + 0.42 * u * u * r + 0.1 * b * b * u + 0.07 * u ** 3 * math.sin(j * 1.9 + f * 2)
                row.append(root + polar(a, cup) + polar(a + 1.57, wide) + Vector((0, 0, up)))
                c.append((*mix(ramp([(0.32, 0.18, 0.32), (0.48, 0.26, 0.42), (0.64, 0.38, 0.5), (0.82, 0.62, 0.62)], u), (0.3, 0.15, 0.3), 0.3 * (j % 2) * (1 - u)),
                          0.04 + 0.3 * u ** 4))
                p.append(j * 2.0)
            rows.append(row)
            cs.append(c)
            ph.append(p)
        g.grid(rows, cs, ph, ref=root + polar(a, 3.0, 0.6))
    g.lathe((0, 0, -0.08), UP, [(0.2, 0.0), (0.14, 0.12), (0.05, 0.3)], 6, lambda k, a: (0.2, 0.11, 0.2, 0.0))
    return [g.build()]


def glow_stalk(o, i):
    """Wisp lily: a thin arching stem with paired leaflets and one nodding bell of split petals."""
    g = Geo(o, 7900 + i)
    pts = curve([(0, 0, -0.05), (0.03, 0, 0.6), (0.14, 0.02, 1.15), (0.36, 0.05, 1.28), (0.48, 0.07, 1.14)], 6)
    g.tube(pts, [0.028, 0.024, 0.021, 0.018, 0.015, 0.013, 0.013], 3, lambda t, a: (*mix((0.12, 0.2, 0.2), (0.32, 0.46, 0.44), t), 0.0), tip=False)
    for k in range(5):
        p, a = pts[1 + k // 2].lerp(pts[2 + k // 2], 0.5 * (k % 2)), k * 2.6
        ln = 0.3 - k * 0.03
        g.leaf([p, p + polar(a, ln * 0.55, ln * 0.4), p + polar(a, ln, ln * 0.25)], lambda t: 0.055 * (1.0 if t else 0.5), polar(a + 1.57),
               lambda t, s: (*mix((0.16, 0.32, 0.3), (0.42, 0.56, 0.46), t + 0.3 * (1 - abs(s))), 0.0), fold=0.4)
    e = pts[-1]
    d = (pts[-1] - pts[-2]).normalized()
    g.lathe(e - d * 0.02, d, [(0.0, 0.0), (0.085, 0.07), (0.06, 0.2), (0, 0.27)], 5, lambda k, a: (0.52, 0.8, 0.8, 0.85))
    s1 = d.cross(UP).normalized()
    s2 = d.cross(s1)
    for k in range(5):
        a = k * math.tau / 5
        q = s1 * math.cos(a) + s2 * math.sin(a)
        g.leaf([e, e + q * 0.12 + d * 0.09, e + q * 0.115 + d * 0.24, e + q * 0.21 + d * 0.33], lambda t: 0.075 * (1 - t * 0.5) * (1.0 if t else 0.35),
               d.cross(q), lambda t, s: (*ramp([(0.22, 0.4, 0.42), (0.4, 0.62, 0.64), (0.66, 0.78, 0.74)], t), 0.25 * t), fold=-0.25)
    return [g.build()]


def crystal_cluster(o, i):
    """Barrens crystals: stout smoky prisms in fans out of a cracked, crusted rock, with shards around."""
    g = Geo(o, 8000 + i)
    stone = (0.42, 0.39, 0.44)

    def rock_col(co, n, kind):
        c = mix(stone, (0.6, 0.57, 0.6), max(0.0, n.z) * 0.7)
        c = mix(c, (0.72, 0.68, 0.72), 0.5) if kind == "edge" else c
        return (*mix((0.26, 0.24, 0.29), c, 0.3 + co.z * 2.2), 0.0)
    g.rock((0.05, 0.02, 0.1), (0.72, 0.58, 0.32), rock_col, points=16, bevel=0.035)
    g.rock((-0.45, 0.35, 0.02), (0.36, 0.3, 0.22), rock_col, points=11, bevel=0.025)
    for k in range((9, 13)[i]):
        a = k * 2.4 + g.u(-0.35, 0.35)
        big = k == 0
        t = 0.08 if big else 0.22 + 0.16 * math.sqrt(k)
        d = Vector((math.cos(a) * math.sin(t), math.sin(a) * math.sin(t), math.cos(t)))
        length = (2.7, 2.2)[i] if big else g.u(0.55, 1.75) * (1.15 - 0.05 * k)
        body = mix((0.42, 0.36, 0.66), (0.36, 0.56, 0.7), g.rnd.random())
        g.crystal(polar(a, 0.06 + 0.05 * math.sqrt(k), 0.05), d, length, 0.075 + length * 0.075, (0.2, 0.18, 0.3), body, (0.76, 0.78, 0.88), glow=0.5)
    for k in range(5 + i):
        a, r = g.u(0, 6.28), g.u(0.6, 1.05)
        g.crystal(polar(a, r, -0.02), polar(a + g.u(-1, 1), g.u(0.6, 2.0), 1.0), g.u(0.14, 0.34), g.u(0.04, 0.075), (0.28, 0.26, 0.38), (0.46, 0.5, 0.7),
                  (0.74, 0.76, 0.86), glow=0.3, sides=4)
    return [g.build()]


def rock_spire(o, i):
    """Tall banded sandstone spire for the badlands."""
    lib.texture("spire_big", "VORONOI", 1.1)
    lib.texture("spire_small", "CLOUDS", 0.35, noise_depth=2)
    h = (7.0, 11.0, 5.0)[i]
    bend = Vector(((0.5, -0.8, 0.2)[i], (0.2, 0.5, -0.6)[i], 0))
    pts, rad = [], []
    for k in range(6):
        t = k / 5
        pts.append(tuple(Vector(at(o, 0, 0, -0.5 + (h + 0.5) * t)) + bend * t * t))
        rad.append((1.6, 2.0, 1.3)[i] * (1 - t * 0.7) * (1.0 + 0.25 * math.sin(t * 9 + i)))
    spire = skin_chain(pts, rad, None, subdiv=3, detail=[("spire_big", 0.35), ("spire_small", 0.12)])

    def strata(co, n):
        band = 0.5 + 0.5 * math.sin(co.z * 2.6 + math.sin(co.x * 0.7) * 0.6)
        base = lerp3((0.55, 0.3, 0.16), (0.85, 0.6, 0.38), band)
        if n.z > 0.75:
            base = lerp3(base, (0.7, 0.5, 0.3), 0.5)
        return (*base, 0.0)
    return [P(spire, strata)]


def boulder(o, i):
    """Weathered boulder with a mossy top (pale stone; tinted by biome in the shader? no: neutral)."""
    lib.texture("boulder_big", "VORONOI", 0.9)
    lib.texture("boulder_small", "CLOUDS", 0.25, noise_depth=2)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=4, radius=1.0)
    me = bpy.data.meshes.new("boulder")
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("boulder", me)
    bpy.context.scene.collection.objects.link(obj)
    sx, sy, sz = ((1.3, 1.0, 0.75), (1.0, 0.9, 0.9), (1.5, 1.1, 0.6))[i]
    me.transform(__import__("mathutils").Matrix.Diagonal((sx, sy, sz, 1.0)))
    obj.location = at(o, 0, 0, sz * 0.55)
    lib.displace(obj, "boulder_big", 0.28)
    lib.displace(obj, "boulder_small", 0.08)
    obj = lib._bake_modifiers(obj)
    for p in obj.data.polygons:
        p.use_smooth = True

    def stone(co, n):
        base = (0.55, 0.52, 0.5)
        if n.z > 0.55:
            base = lerp3(base, (0.2, 0.45, 0.4), min(1.0, (n.z - 0.55) * 3.0))
        return (*base, 0.12 if n.z > 0.8 else 0.0)
    return [P(obj, stone)]


KINDS = {
    # name: (builder, variants, sway, ao distance, face budget per variant or 0). They are drawn hundreds of
    # times. The variant count is part of the world: changing it re-rolls which plant stands where.
    "giant_mushroom": (giant_mushroom, 3, True, 1.6, 0),
    "bulb_tree": (bulb_tree, 3, True, 0.9, 0),
    "coral_tree": (coral_tree, 2, True, 0.5, 0),
    "tube_cluster": (tube_cluster, 2, True, 0.5, 0),
    "glow_shrub": (glow_shrub, 2, True, 0.35, 0),
    "ribbon_grass": (ribbon_grass, 1, True, 0.3, 0),
    "mushroom": (mushroom, 2, False, 0.45, 0),
    "coral_fan": (coral_fan, 1, True, 0.5, 0),
    "glow_stalk": (glow_stalk, 1, True, 0.2, 0),
    "rock_spire": (rock_spire, 3, False, 2.5, 3500),
    "boulder": (boulder, 3, False, 1.2, 2000),
    "crystal_cluster": (crystal_cluster, 2, False, 0.5, 0),
}


def build_kind(name):
    lib.reset()
    lib.material("flora", "Flora", (1, 1, 1), rough=0.6)
    builder, count, sway, ao, budget = KINDS[name]
    objs = [variant(name, v, builder, sway=sway, ao_distance=ao, budget=budget, ground=budget == 0) for v in range(count)]
    for v, obj in enumerate(objs):
        obj.location = (0, 0, 0)
    return objs


def render_preview(name, objs, out_dir):
    for v, obj in enumerate(objs):
        obj.location = (v * 14.0 - (len(objs) - 1) * 7.0, 0, 0)
    m = lib.MATS["flora"]
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    nt.links.new(col.outputs["Color"], p.inputs["Base Color"])
    nt.links.new(col.outputs["Color"], p.inputs["Emission Color"])
    nt.links.new(col.outputs["Alpha"], p.inputs["Emission Strength"])
    lib.setup_render(1100, 620, samples=64)
    lib.world((0.35, 0.3, 0.38), 0.9)
    lib.light("SUN", (6, -8, 12), 3.0, (1.0, 0.85, 0.75))
    zmax = max(max((obj.matrix_world @ v.co).z for v in obj.data.vertices) for obj in objs)
    span = max(len(objs) * 14.0, zmax * 1.6)
    lib.camera((0, -span * 1.25, zmax * 0.75), (0, 0, zmax * 0.45), lens=50)
    lib.render(os.path.join(out_dir, "flora_%s.png" % name))


def main():
    a = lib.args()
    only = a.get("only", "")
    for name in KINDS:
        if only and name not in only.split(","):
            continue
        objs = build_kind(name)
        print("FLORA %s faces: %d" % (name, lib.face_count(objs)))
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            render_preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
