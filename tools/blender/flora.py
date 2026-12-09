"""Builds the world's flora and rock models in Blender and exports one .glb per kind.

Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/flora.py -- --out assets/models/flora --renders DIR [--only NAME]

Every kind exports variants as objects V0, V1, ... with their origin on the ground. Instead of
textures each mesh carries what the game's flora shader reads:
- colour attribute "Col": albedo (sRGB values) x baked ambient occlusion, alpha = glow mask
- UV.x: sway weight (0 at the base, 1 at the top; 0 for rigid things like rocks)
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
from lib import blob, shell, skin_chain, spike  # noqa: E402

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


def finish(obj, sway=True, ao_distance=0.6, ao_floor=0.35, budget=0):
    """After joining a variant: decimate to the face budget, bake AO into "Col", set UV.x sway
    weight, single material."""
    decimate(obj, budget)
    me = obj.data
    ao = lib.compute_ao([obj], ao_distance)[obj.name]
    col = me.color_attributes["Col"]
    for loop in me.loops:
        k = ao_floor + (1.0 - ao_floor) * ao[loop.vertex_index]
        r, g, b, glow = col.data[loop.index].color
        col.data[loop.index].color = (r * k, g * k, b * k, glow)
    me.color_attributes.active_color = col
    zs = [v.co.z for v in me.vertices]
    z0, z1 = min(zs), max(zs)
    uv = me.uv_layers.new(name="UVMap")
    for loop in me.loops:
        z = me.vertices[loop.vertex_index].co.z
        uv.data[loop.index].uv = (((z - z0) / max(z1 - z0, 1e-3)) if sway else 0.0, 0.0)
    me.materials.clear()
    me.materials.append(lib.MATS["flora"])
    obj.select_set(False)
    return obj


def variant(name, index, builder, sway=True, ao_distance=0.6, budget=0):
    """Builds one variant at its own spot, joins it into V<index> with the origin on the ground."""
    origin = Vector((index * VARIANT_SPACING, 0, 0))
    random.seed(sum(map(ord, name)) * 10 + index)
    parts = builder(origin, index)
    obj = lib.join(parts, "V%d" % index, tuple(origin))
    finish(obj, sway=sway, ao_distance=ao_distance, budget=budget)
    return obj


def at(origin, x, y, z):
    return (origin.x + x, origin.y + y, origin.z + z)


def P(part, fn):
    return paint(part, fn)


# --- kinds ----------------------------------------------------------------------------------------

def giant_mushroom(o, i):
    """Tall violet mushroom tree from the concept art: flared roots, ribbed stem, wide cap with gills
    and glowing spots."""
    h = (9.0, 12.0, 7.5)[i]
    cap_r = (4.2, 5.2, 3.4)[i]
    lean = Vector(((0.6, -0.9, 0.3)[i], (0.3, 0.4, -0.5)[i], 0))
    stem_pts, stem_r = [], []
    for k in range(7):
        t = k / 6
        p = Vector((0, 0, h * t)) + lean * math.sin(math.pi * t * 0.8)
        stem_pts.append(tuple(Vector(at(o, 0, 0, 0)) + p))
        stem_r.append(0.75 * (1 - t) ** 2 + 0.32 + 0.12 * t)
    roots = []
    for r in range(5):
        a = r * math.tau / 5 + i
        d = Vector((math.cos(a), math.sin(a), 0))
        roots.append((0, [tuple(Vector(at(o, 0, 0, 0.6)) + d * 0.9 + Vector((0, 0, -0.35))),
                          tuple(Vector(at(o, 0, 0, 0)) + d * 1.7 + Vector((0, 0, -0.35)))], [0.35, 0.18]))
    lib.texture("bark", "CLOUDS", 0.35, noise_depth=2)
    lib.texture("ribs", "VORONOI", 0.25)
    stem_col = gradient_z((0.55, 0.45, 0.7), (0.92, 0.86, 0.96), o.z, o.z + h)
    parts = [P(skin_chain(stem_pts, stem_r, None, subdiv=2, detail=[("bark", 0.08), ("ribs", 0.05)],
                          branches=roots), stem_col)]
    top = Vector(stem_pts[-1])
    def cap_col(co, n):
        rel = co - top
        streak = 0.5 + 0.5 * math.sin(math.atan2(rel.y, rel.x) * 23.0)
        dist = rel.xy.length / cap_r
        c = lerp3((0.62, 0.2, 0.72), (1.0, 0.45, 0.85), (rel.z + 0.6) / (cap_r * 0.5))
        c = lerp3(c, (1.0, 0.7, 0.95), streak * 0.25 * dist)
        if n.z < -0.2:  # underside: pale, bluish
            c = lerp3(c, (0.75, 0.7, 1.0), 0.6)
        return (*c, min(1.0, 0.7 * max(0.0, dist - 0.8) / 0.2 + 0.22))
    lib.texture("cap", "CLOUDS", 1.2, noise_depth=1)
    cap = shell(tuple(top + Vector((0, 0, -0.35))), (cap_r, cap_r * 0.95, cap_r * 0.5), None,
                thickness=0.22, cut=-0.3)
    lib.displace(cap, "cap", 0.35)
    parts.append(P(lib._bake_modifiers(cap), cap_col))
    # Gills: thin radial fins under the cap, softly glowing.
    n_gills = 40
    for g in range(n_gills):
        a = g * math.tau / n_gills
        mid = (0.45 + cap_r * 0.92) * 0.5
        c = top + Vector((math.cos(a) * mid, math.sin(a) * mid, -0.45))
        parts.append(P(blob(tuple(c), ((cap_r * 0.92 - 0.45) * 0.5, 0.025, 0.22), None, yaw=a, segments=8,
                            rings=4), solid((0.95, 0.65, 0.85), 0.45)))
    # Glowing spots on the cap.
    for s in range(26 + i * 6):
        a = random.random() * math.tau
        rr = cap_r * math.sqrt(random.random()) * 0.85
        zz = cap_r * 0.42 * math.sqrt(max(0.0, 1 - (rr / cap_r) ** 2))
        c = top + Vector((math.cos(a) * rr, math.sin(a) * rr, zz - 0.3))
        sz = 0.16 + random.random() * 0.26
        parts.append(P(blob(tuple(c + Vector((0, 0, 0.12))), (sz, sz, sz * 0.4), None, segments=8, rings=4),
                       solid((0.45, 1.0, 0.92), 1.0)))
    # Glow rings on the stem.
    for k in range(3):
        t = 0.25 + 0.2 * k
        c = Vector(at(o, 0, 0, 0)) + Vector((0, 0, h * t)) + lean * math.sin(math.pi * t * 0.8)
        rad = 0.75 * (1 - t) ** 2 + 0.32 + 0.12 * t
        parts.append(P(blob(tuple(c), (rad * 1.06, rad * 1.06, 0.05), None, segments=16, rings=4),
                       solid((0.5, 1.0, 0.9), 0.9)))
    return [p for p in parts]


def coral_tree(o, i):
    """Branching coral (pink-orange) with glowing tips."""
    random.seed(100 + i)
    lib.texture("coral", "VORONOI", 0.12)
    chains = []

    def grow(base, direction, length, radius, depth):
        pts, rad = [base], [radius]
        p = Vector(base)
        d = direction.normalized()
        for k in range(3):
            d = (d + Vector((random.uniform(-0.3, 0.3), random.uniform(-0.3, 0.3), 0.25))).normalized()
            p = p + d * (length / 3)
            pts.append(tuple(p))
            rad.append(max(radius * (1 - (k + 1) * 0.2), 0.035))
        chains.append((pts, rad))
        if depth > 0:
            for b in range(3):
                a = random.random() * math.tau
                nd = Vector((math.cos(a) * 1.1, math.sin(a) * 1.1, 0.7 + random.random() * 0.6))
                grow(pts[(1 + b) % 3 + 1], nd, length * 0.75, rad[-1] * 1.15, depth - 1)
    h0 = (1.3, 1.7)[i]
    grow(at(o, 0, 0, -0.1), Vector((0, 0, 1)), h0, 0.3, 3)
    col = lambda co, n: (*lerp3((0.75, 0.25, 0.3), (1.0, 0.6, 0.45), (co.z - o.z) / (h0 * 2.2)), 0.0)  # noqa
    parts = [P(skin_chain(pts, rad, None, subdiv=1, detail=[("coral", 0.02)]), col) for pts, rad in chains]
    for pts, rad in chains[-27:]:
        parts.append(P(blob(pts[-1], (rad[-1] * 1.8,) * 3, None, segments=10, rings=6),
                       solid((1.0, 0.55, 0.85), 1.0)))
    return parts


def tube_cluster(o, i):
    """A colony of hollow tubes with glowing mouths (they hum with the planet's heartbeat)."""
    random.seed(200 + i)
    parts = []
    n = (6, 9)[i]
    for k in range(n):
        a = random.random() * math.tau
        r = random.random() * 0.6
        h = 0.8 + random.random() * 1.6
        base = Vector(at(o, math.cos(a) * r, math.sin(a) * r, -0.05))
        tilt = Vector((math.cos(a), math.sin(a), 0)) * (0.15 + r * 0.4)
        pts = [tuple(base), tuple(base + Vector((0, 0, h * 0.5)) + tilt * 0.4), tuple(base + Vector((0, 0, h)) + tilt)]
        rad = [0.16, 0.13, 0.15]
        parts.append(P(skin_chain(pts, rad, None, subdiv=2),
                       gradient_z((0.1, 0.35, 0.4), (0.3, 0.75, 0.7), o.z, o.z + h)))
        top = Vector(pts[-1])
        parts.append(P(blob(tuple(top + Vector((0, 0, 0.05))), (0.13, 0.13, 0.05), None, segments=12, rings=4),
                       solid((0.3, 1.0, 0.85), 1.0)))
    return parts


def glow_shrub(o, i):
    """Low bush of curling stalks ending in glowing bulbs."""
    random.seed(300 + i)
    parts = []
    for k in range((7, 10)[i]):
        a = random.random() * math.tau
        h = 0.5 + random.random() * 0.8
        d = Vector((math.cos(a), math.sin(a), 0))
        pts = [at(o, 0, 0, -0.05), tuple(Vector(at(o, 0, 0, h * 0.5)) + d * 0.25),
               tuple(Vector(at(o, 0, 0, h)) + d * 0.45)]
        parts.append(P(skin_chain(pts, [0.05, 0.035, 0.03], None, subdiv=1),
                       gradient_z((0.15, 0.3, 0.2), (0.35, 0.55, 0.35), o.z, o.z + h)))
        sz = 0.08 + random.random() * 0.08
        parts.append(P(blob(pts[-1], (sz, sz, sz * 1.3), None, segments=10, rings=6),
                       solid((0.95, 0.85, 0.35) if k % 3 else (0.4, 1.0, 0.9), 1.0)))
    for k in range(5):
        a = k * math.tau / 5 + i
        c = Vector(at(o, math.cos(a) * 0.3, math.sin(a) * 0.3, 0.1))
        parts.append(P(blob(tuple(c), (0.35, 0.12, 0.06), None, yaw=a, pitch=0.4, segments=8, rings=4),
                       solid((0.2, 0.42, 0.28))))
    return parts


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


def crystal_cluster(o, i):
    """Hexagonal glow crystals bursting out of pale rock (crystal barrens)."""
    random.seed(400 + i)
    parts = []
    for k in range((7, 11)[i]):
        a = random.random() * math.tau
        tilt = 0.2 + random.random() * 0.6
        d = Vector((math.cos(a) * math.sin(tilt), math.sin(a) * math.sin(tilt), math.cos(tilt)))
        length = 0.6 + random.random() * (1.4 if k else 2.2)
        rad = 0.1 + length * 0.08
        base = Vector(at(o, math.cos(a) * 0.2, math.sin(a) * 0.2, 0.0))
        bpy.ops.mesh.primitive_cylinder_add(vertices=6, radius=rad, depth=length, location=base + d * length * 0.5,
                                            rotation=d.to_track_quat("Z", "Y").to_euler())
        prism = bpy.context.active_object
        parts.append(P(prism, solid((0.55, 0.4, 0.95) if k % 2 else (0.35, 0.85, 1.0), 0.75)))
        parts.append(P(lib.cone(tuple(base + d * length), tuple(base + d * (length + rad * 2.2)), rad, "flora", verts=6),
                       solid((0.8, 0.7, 1.0), 1.0)))
    parts.append(P(blob(at(o, 0, 0, 0.05), (0.8, 0.7, 0.3), None, segments=12, rings=6),
                   solid((0.6, 0.58, 0.66))))
    return parts


KINDS = {
    # name: (builder, variants, sway, ao distance, face budget per variant; it is drawn hundreds of times)
    "giant_mushroom": (giant_mushroom, 3, True, 0.9, 5000),
    "coral_tree": (coral_tree, 2, True, 0.6, 3500),
    "tube_cluster": (tube_cluster, 2, True, 0.5, 2500),
    "glow_shrub": (glow_shrub, 2, True, 0.3, 1400),
    "rock_spire": (rock_spire, 3, False, 2.5, 3500),
    "boulder": (boulder, 3, False, 1.2, 2000),
    "crystal_cluster": (crystal_cluster, 2, False, 0.5, 900),
}


def build_kind(name):
    lib.reset()
    lib.material("flora", "Flora", (1, 1, 1), rough=0.6)
    builder, count, sway, ao, budget = KINDS[name]
    objs = [variant(name, v, builder, sway=sway, ao_distance=ao, budget=budget) for v in range(count)]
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
        if only and name != only:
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
