"""Builds the world's rock formation models in Blender and exports one .glb per kind.

Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/rocks.py -- --out assets/models/rocks --renders DIR [--only NAME]

Same conventions as flora.py (whose helpers this reuses): every kind exports its variants as objects
V0, V1, ... with the origin on the ground, colour attribute "Col" = albedo x baked AO (alpha = glow,
always 0 here), UV.x = 0 (rigid). Colours are a neutral stone: the game's rock shader tints every
instance by the biome it stands in and adds height strata, so one model serves every biome.
Rocks are beveled blocks subdivided and displaced by Voronoi + cloud noise (chipped, layered faces).
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import flora  # noqa: E402
from flora import P, at, lerp3  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

STONE_LIGHT = (0.74, 0.72, 0.7)
STONE_MID = (0.56, 0.54, 0.54)
STONE_DARK = (0.36, 0.34, 0.36)
DUST = (0.78, 0.74, 0.68)


def textures():
    lib.texture("rk_big", "VORONOI", 1.2)
    lib.texture("rk_mid", "VORONOI", 0.45)
    lib.texture("rk_small", "CLOUDS", 0.22, noise_depth=2)


def block(center, size, rot=(0.0, 0.0, 0.0), bevel=0.18, levels=2, detail=(("rk_big", 0.14), ("rk_mid", 0.08), ("rk_small", 0.03)),
          chips=5):
    """A chipped stone block: box with `chips` corners sliced off (flat facets), beveled,
    simple-subdivided and displaced."""
    me = bpy.data.meshes.new("block")
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    for _ in range(chips):
        corner = Vector((random.choice((-1, 1)) * size[0], random.choice((-1, 1)) * size[1], random.choice((-1, 1)) * size[2])) * 0.5
        normal = (corner.normalized() + Vector((random.uniform(-0.3, 0.3), random.uniform(-0.3, 0.3), random.uniform(-0.3, 0.3)))).normalized()
        cut = corner * random.uniform(0.55, 0.8)
        geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
        res = bmesh.ops.bisect_plane(bm, geom=geom, plane_co=cut, plane_no=normal, clear_outer=True)
        edges = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
        if edges:
            bmesh.ops.edgeloop_fill(bm, edges=edges)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("block", me)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = center
    obj.rotation_euler = rot
    bev = obj.modifiers.new("bevel", "BEVEL")
    bev.width = min(bevel, min(size) * 0.3)
    bev.segments = 1
    sub = obj.modifiers.new("sub", "SUBSURF")
    sub.subdivision_type = "SIMPLE"
    sub.levels = levels
    for key, strength in detail:
        lib.displace(obj, key, strength)
    obj = lib._bake_modifiers(obj)
    for p in obj.data.polygons:
        p.use_smooth = False
    return obj


def strata(period, phase, ground_dark=0.6):
    """Layered stone: bands along z, dusty tops, darker where it meets the ground."""
    def fn(co, n):
        band = 0.5 + 0.5 * math.sin(co.z * (math.tau / period) + phase + math.sin(co.x * 0.9 + co.y * 0.6) * 0.8)
        c = lerp3(STONE_DARK, STONE_LIGHT, band * 0.8 + 0.1)
        if n.z > 0.6:
            c = lerp3(c, DUST, min(1.0, (n.z - 0.6) * 2.5))
        if co.z < 0.6:
            c = lerp3(c, tuple(v * ground_dark for v in c), (0.6 - max(co.z, 0.0)) / 0.6)
        return (*c, 0.0)
    return fn


# --- kinds ----------------------------------------------------------------------------------------

def cliff_chunk(o, i):
    """Stacked, slightly offset strata slabs: dressing for steep terrain faces (about 5 x 3 x 6 m)."""
    textures()
    parts = []
    layers = (4, 3, 5)[i]
    z = -1.2
    w, d = (5.0, 5.6, 4.4)[i], (3.0, 3.4, 2.6)[i]
    for k in range(layers):
        h = random.uniform(1.2, 2.0)
        off = Vector((random.uniform(-0.5, 0.5), random.uniform(-0.35, 0.35), 0))
        size = (w * random.uniform(0.75, 1.05) * (1.0 - k * 0.06), d * random.uniform(0.8, 1.0), h)
        rot = (random.uniform(-0.05, 0.05), random.uniform(-0.05, 0.05), random.uniform(-0.12, 0.12))
        parts.append(block(at(o, off.x, off.y, z + h * 0.5), size, rot, bevel=0.3))
        z += h * 0.92
    fn = strata(1.6, i * 1.3)
    return [P(p, fn) for p in parts]


def outcrop(o, i):
    """A cluster of tilted angular rocks breaking through the ground (about 3 m tall)."""
    textures()
    parts = []
    count = (4, 6, 5)[i]
    for k in range(count):
        a = k * math.tau / count + random.uniform(-0.4, 0.4)
        r = 0.0 if k == 0 else random.uniform(0.9, 1.8)
        h = (3.4 if k == 0 else random.uniform(1.2, 2.6)) * (1.0, 1.2, 0.9)[i]
        wd = random.uniform(0.9, 1.6)
        tilt = random.uniform(0.15, 0.45)
        rot = (math.sin(a) * tilt, -math.cos(a) * tilt, random.uniform(0, math.tau))
        parts.append(block(at(o, math.cos(a) * r, math.sin(a) * r, h * 0.35), (wd, wd * random.uniform(0.6, 1.0), h), rot, bevel=0.2))
    fn = strata(1.1, i * 0.7)
    return [P(p, fn) for p in parts]


def standing_slab(o, i):
    """A tall, thin weathered slab standing on end (about 4.5 m), sometimes with a fallen chip."""
    textures()
    h = (4.6, 5.4, 3.8)[i]
    lean = (0.08, -0.12, 0.05)[i]
    parts = [block(at(o, 0, 0, h * 0.5 - 0.6), (1.6, 0.5, h), (lean, 0.04 * i, 0.0), bevel=0.12,
                   detail=(("rk_big", 0.1), ("rk_mid", 0.06), ("rk_small", 0.03)))]
    if i != 1:
        parts.append(block(at(o, 1.2, 0.6, 0.2), (0.9, 0.4, 0.6), (0.3, 0.2, 0.7), bevel=0.1))
    fn = strata(0.9, i * 2.1)
    return [P(p, fn) for p in parts]


def rock_arch(o, i):
    """A natural stone arch (span about 9 m, 7 m tall) with chunky legs; walk-through."""
    textures()
    span = (4.6, 5.4)[i]
    rise = (6.8, 7.6)[i]
    pts, rad = [], []
    steps = 10
    for k in range(steps + 1):
        t = k / steps
        a = math.pi * t
        x = -math.cos(a) * span
        z = math.sin(a) * rise - 1.0
        y = math.sin(t * math.pi * 2.0) * 0.3
        pts.append(at(o, x, y, z))
        leg = abs(t - 0.5) * 2.0
        rad.append((0.75 + 0.9 * leg ** 2, 1.5 + 0.6 * leg ** 2))
    arch = lib.skin_chain(pts, rad, None, subdiv=2, detail=[("rk_big", 0.6), ("rk_mid", 0.2), ("rk_small", 0.05)])
    for p in arch.data.polygons:
        p.use_smooth = False
    parts = [arch]
    for side in (-1, 1):
        parts.append(block(at(o, side * (span + 0.8), 0.6, 0.3), (1.6, 1.4, 1.2), (0.2, 0.1, 0.5), bevel=0.2))
    fn = strata(1.4, i * 0.9)
    return [P(p, fn) for p in parts]


def scree(o, i):
    """Loose talus: small angular stones spread over about 3 m (cliff bases). No collision in game."""
    textures()
    parts = []
    count = (12, 16, 10)[i]
    for k in range(count):
        a = random.uniform(0, math.tau)
        r = random.uniform(0.0, 1.0) ** 0.7 * 2.6
        s = 0.55 * (1.0 - r / 3.2) + random.uniform(0.05, 0.2)
        size = (s * random.uniform(0.8, 1.4), s * random.uniform(0.7, 1.2), s * random.uniform(0.5, 0.9))
        rot = (random.uniform(-0.5, 0.5), random.uniform(-0.5, 0.5), random.uniform(0, math.tau))
        parts.append(block(at(o, math.cos(a) * r, math.sin(a) * r * 0.7, size[2] * 0.25), size, rot, bevel=0.05, levels=2,
                           detail=(("rk_mid", 0.06), ("rk_small", 0.03))))
    fn = strata(0.7, i)
    return [P(p, fn) for p in parts]


KINDS = {
    # name: (builder, variants, ao distance, face budget per variant)
    "cliff_chunk": (cliff_chunk, 3, 1.6, 1500),
    "outcrop": (outcrop, 3, 1.0, 1200),
    "standing_slab": (standing_slab, 3, 0.8, 600),
    "rock_arch": (rock_arch, 2, 2.0, 2200),
    "scree": (scree, 3, 0.4, 800),
}


def build_kind(name):
    lib.reset()
    lib.material("flora", "Flora", (1, 1, 1), rough=0.6)
    builder, count, ao, budget = KINDS[name]
    objs = [flora.variant(name, v, builder, sway=False, ao_distance=ao, budget=budget) for v in range(count)]
    for obj in objs:
        obj.location = (0, 0, 0)
    return objs


def main():
    a = lib.args()
    only = a.get("only", "")
    for name in KINDS:
        if only and name != only:
            continue
        objs = build_kind(name)
        print("ROCKS %s faces: %d" % (name, lib.face_count(objs)))
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            flora.render_preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
