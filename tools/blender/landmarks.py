"""Builds the world's landmark models (ancient alien structures, a fossil, crystal geysers, a pool rim)
and exports one .glb per landmark into assets/models/landmarks/.

Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/landmarks.py -- --out assets/models/landmarks --renders DIR [--only NAME]

Same conventions as flora.py (drawn with the flora shader): colour attribute "Col" = sRGB albedo x baked
AO with alpha = glow mask, UV.x = 0 (rigid). Each landmark exports ONE object "V0" with its origin on the
ground at the landmark centre; the game also builds its collision from that mesh (trimesh), so keep the
silhouette honest. The ancient structures share one look: matte black stone, sharp facets and thin teal
seams of light (enigmatic, no readable writing).
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import livery  # noqa: E402
from lib import blob, skin_chain  # noqa: E402
from flora import P, finish, lerp3, solid  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

BLACK = livery.STONE
BLACK_HI = livery.STONE_HI
SEAM = livery.SEAM
BONE = (0.82, 0.74, 0.58)
BONE_DARK = (0.5, 0.42, 0.3)


def box(center, size, rot=(0, 0, 0), bevel=0.0):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=center, rotation=rot)
    obj = bpy.context.active_object
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    if bevel > 0.0:
        mod = obj.modifiers.new("bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 1
        obj = lib._bake_modifiers(obj)
    return obj


def black_stone(co, n):
    """Matte black stone, faces that look up catch a little more light; faint mineral sheen."""
    c = lerp3(BLACK, BLACK_HI, max(0.0, n.z) * 0.5 + max(0.0, noise.noise(co * 0.7)) * 0.5)
    return (*c, 0.0)


def seam_strip(a, b, width, depth, normal):
    """A thin glowing seam from a to b standing `depth` proud of a surface with `normal`."""
    a, b, normal = Vector(a), Vector(b), Vector(normal).normalized()
    d = b - a
    side = d.cross(normal).normalized()
    mid = (a + b) * 0.5 + normal * depth * 0.5
    rot = Matrix((side, d.normalized(), normal)).transposed().to_euler()
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=mid, rotation=rot)
    obj = bpy.context.active_object
    obj.scale = (width, d.length, depth)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return P(obj, solid(SEAM, 1.0))


# --- ancient structures -----------------------------------------------------------------------------

def monolith(o):
    """A colossal slab, leaning slightly, wider at the base, split by a vertical channel of light. A ring
    of broken shards lies around it as if something tore loose."""
    parts = []
    h, w, t = 22.0, 5.0, 1.8
    lean = 0.06
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        k = v.co.z + 0.5  # 0 bottom .. 1 top
        taper = 1.0 - 0.28 * k
        v.co.x *= w * taper
        v.co.y *= t * (1.0 - 0.2 * k)
        v.co.z = -2.0 + k * (h + 2.0)
        v.co.x += lean * v.co.z
    me = bpy.data.meshes.new("slab")
    bm.to_mesh(me)
    bm.free()
    slab = bpy.data.objects.new("slab", me)
    bpy.context.scene.collection.objects.link(slab)
    slab.location = o
    bev = slab.modifiers.new("bevel", "BEVEL")
    bev.width = 0.12
    bev.segments = 2
    sub = slab.modifiers.new("sub", "SUBSURF")
    sub.levels = 2
    sub.subdivision_type = "SIMPLE"
    slab = lib._bake_modifiers(slab)
    parts.append(P(slab, black_stone))
    # Vertical channel of light on both broad faces, branching near the top.
    for side in (1, -1):
        def fy(z):
            return side * (0.5 * t * (1.0 - 0.2 * (z + 2.0) / (h + 2.0)) + 0.01)
        for zs, ze, xo in ((0.2, 16.0, 0.0), (16.0, 19.5, 0.9), (16.0, 18.5, -0.8), (5.0, 7.5, 1.2)):
            a = Vector(o) + Vector((xo + lean * zs, fy(zs), zs))
            b = Vector(o) + Vector((xo * 1.4 + lean * ze, fy(ze), ze))
            parts.append(seam_strip(a, b, 0.14, 0.05, (0, side, 0)))
        for z in (3.0, 9.5, 14.0):
            a = Vector(o) + Vector((-w * 0.32 + lean * z, fy(z), z))
            b = Vector(o) + Vector((w * 0.32 + lean * z, fy(z), z))
            parts.append(seam_strip(a, b, 0.07, 0.04, (0, side, 0)))
    # Broken shards around the base.
    random.seed(1)
    for k in range(9):
        a = k * math.tau / 9 + random.uniform(-0.2, 0.2)
        r = 6.0 + random.random() * 3.5
        s = 0.5 + random.random() * 1.0
        c = Vector(o) + Vector((math.cos(a) * r, math.sin(a) * r, s * 0.4))
        shard = box(tuple(c), (s * 0.8, s * 0.6, s * 2.2), rot=(random.uniform(-1.1, 1.1), random.uniform(-0.9, 0.9), a), bevel=0.04)
        parts.append(P(shard, black_stone))
        if k % 3 == 0:
            parts.append(seam_strip(c + Vector((0, 0, s * 0.3)), c + Vector((0, 0, s * 0.9)), 0.05, 0.6 * s, (1, 0, 0)))
    return parts


def ruin_ring(o):
    """Ring of shattered black pillars around a sunken dais; two pillars still carry a lintel. A circle of
    light runs around the dais like a groove filled with liquid light."""
    parts = []
    random.seed(2)
    radius = 13.0
    count = 10
    standing = (0, 1, 4, 7)
    for k in range(count):
        a = k * math.tau / count
        c = Vector(o) + Vector((math.cos(a) * radius, math.sin(a) * radius, 0))
        hgt = 9.0 if k in (0, 1) else (6.0 + random.random() * 3.0 if k in standing else 1.2 + random.random() * 2.5)
        pillar = box(tuple(c + Vector((0, 0, hgt * 0.5 - 0.6))), (1.5, 1.5, hgt + 1.2),
                     rot=(random.uniform(-0.05, 0.05), random.uniform(-0.05, 0.05), a + math.pi * 0.25), bevel=0.08)
        parts.append(P(pillar, black_stone))
        inward = -Vector((math.cos(a), math.sin(a), 0))
        face = c + inward * 0.76
        parts.append(seam_strip(face + Vector((0, 0, 0.3)), face + Vector((0, 0, hgt * 0.85)), 0.08, 0.04, inward))
        if k not in standing:
            # Toppled upper half lying outside the ring.
            fall = c - inward * (2.5 + random.random() * 2.0) + Vector((0, 0, 0.5))
            parts.append(P(box(tuple(fall), (1.4, 1.4, 4.0 + random.random() * 2.0),
                               rot=(math.pi * 0.5 + random.uniform(-0.2, 0.2), 0, a + random.uniform(-0.4, 0.4)), bevel=0.08),
                           black_stone))
    # Lintel over the two tall pillars.
    a0, a1 = 0.0, math.tau / count
    p0 = Vector(o) + Vector((math.cos(a0) * radius, math.sin(a0) * radius, 9.0))
    p1 = Vector(o) + Vector((math.cos(a1) * radius, math.sin(a1) * radius, 9.0))
    mid = (p0 + p1) * 0.5
    d = p1 - p0
    parts.append(P(box(tuple(mid + Vector((0, 0, 0.5))), (d.length + 1.8, 1.6, 1.0),
                       rot=(0, 0, math.atan2(d.y, d.x)), bevel=0.08), black_stone))
    # Dais: two stepped octagons and a ring of light.
    for step, (r, z) in enumerate(((6.5, 0.25), (4.5, 0.55))):
        bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=r, depth=0.6, location=Vector(o) + Vector((0, 0, z - 0.3)))
        parts.append(P(bpy.context.active_object, black_stone))
    segs = 24
    for k in range(segs):
        a = k * math.tau / segs
        b = (k + 1) * math.tau / segs
        pa = Vector(o) + Vector((math.cos(a) * 5.5, math.sin(a) * 5.5, 0.27))
        pb = Vector(o) + Vector((math.cos(b) * 5.5, math.sin(b) * 5.5, 0.27))
        parts.append(seam_strip(pa, pb, 0.18, 0.03, (0, 0, 1)))
    # A small floating-looking keystone over the dais centre (held up by a thin dark spike).
    parts.append(P(box(tuple(Vector(o) + Vector((0, 0, 1.4))), (0.18, 0.18, 1.8)), black_stone))
    parts.append(P(box(tuple(Vector(o) + Vector((0, 0, 2.6))), (0.9, 0.9, 0.9), rot=(0.62, 0.62, 0.0), bevel=0.05),
                   black_stone))
    parts.append(P(blob(tuple(Vector(o) + Vector((0, 0, 2.6))), (0.3, 0.3, 0.3), None, segments=8, rings=4),
                   solid(SEAM, 1.0)))
    return parts


# --- nature -----------------------------------------------------------------------------------------

def fossil(o):
    """Ribcage of a titanic creature: a half-buried spine arching out of the badlands with ribs rising
    like pillars, and the ridge of a skull at one end."""
    parts = []
    random.seed(3)
    lib.texture("bone", "CLOUDS", 0.6, noise_depth=2)
    length = 34.0
    spine_pts, spine_r = [], []
    for k in range(9):
        t = k / 8
        x = -length * 0.5 + length * t
        z = -0.5 + 0.6 * math.sin(math.pi * t)
        spine_pts.append(tuple(Vector(o) + Vector((x, 0.0, z))))
        spine_r.append(0.9 + 0.3 * math.sin(math.pi * t))

    def bone_col(co, n):
        c = lerp3(BONE_DARK, BONE, 0.6 + 0.4 * n.z + noise.noise(co * 0.8) * 0.3)
        return (*c, 0.0)
    parts.append(P(skin_chain(spine_pts, spine_r, None, subdiv=2, detail=[("bone", 0.12)]), bone_col))
    # Vertebra knobs.
    for k in range(1, 16):
        t = k / 16
        x = -length * 0.5 + length * t
        z = -0.5 + 0.6 * math.sin(math.pi * t)
        parts.append(P(blob(tuple(Vector(o) + Vector((x, 0, z + 0.7))), (0.45, 0.35, 0.6), None, segments=8, rings=5),
                       bone_col))
    # Ribs: the beast lies on its back, so the ribs rise from the buried spine in pairs and arch inward
    # overhead like the vault of a cathedral.
    for k in range(11):
        t = 0.1 + 0.8 * k / 10
        x = -length * 0.5 + length * t
        rise = 0.55 + 0.45 * math.sin(math.pi * t)
        height = 11.0 * rise
        span = 5.5 * rise + 1.5
        for side in (1, -1):
            if random.random() < 0.12:
                continue  # some ribs broke off
            pts = []
            for j in range(7):
                u = j / 6
                y = side * (0.6 + span * math.sin(u * math.pi * 0.9))
                z = -0.8 + height * math.sin(u * math.pi * 0.5) ** 0.9
                pts.append(tuple(Vector(o) + Vector((x + 0.6 * u * u, y, z))))
            if random.random() < 0.25:
                pts = pts[:4 + random.randint(0, 1)]  # snapped rib
            rads = [0.55 - 0.32 * j / 6 for j in range(len(pts))]
            parts.append(P(skin_chain(pts, rads, None, subdiv=1, detail=[("bone", 0.06)]), bone_col))
    # Skull ridge at the front end, half sunk.
    head = Vector(o) + Vector((-length * 0.5 - 3.5, 0, 0.6))
    parts.append(P(blob(tuple(head), (4.0, 2.4, 2.0), None, segments=14, rings=8, detail=[("bone", 0.25)]), bone_col))
    for side in (1, -1):
        parts.append(P(lib.spike(tuple(head + Vector((-1.5, side * 1.5, 1.2))), tuple(head + Vector((-5.0, side * 3.0, 4.0))),
                                 0.55, None, bend=(0, side * 0.8, 0.5)), bone_col))
        parts.append(P(blob(tuple(head + Vector((-1.2, side * 1.6, 0.9))), (0.55, 0.45, 0.4), None, segments=8, rings=5),
                       solid((0.12, 0.09, 0.07))))
    return parts


def crystal_geyser(o):
    """A crusted vent cone in the crystal barrens, rimmed with tall glow crystals (the game adds the
    vapour plume and a light)."""
    parts = []
    random.seed(4)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=False, segments=24, radius1=4.0, radius2=1.1, depth=2.2)
    me = bpy.data.meshes.new("vent")
    bm.to_mesh(me)
    bm.free()
    vent = bpy.data.objects.new("vent", me)
    bpy.context.scene.collection.objects.link(vent)
    vent.location = Vector(o) + Vector((0, 0, 0.9))
    sol = vent.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = 0.5
    sub = vent.modifiers.new("sub", "SUBSURF")
    sub.levels = 2
    lib.texture("crust", "VORONOI", 0.5)
    lib.displace(vent, "crust", 0.25)
    vent = lib._bake_modifiers(vent)
    for p in vent.data.polygons:
        p.use_smooth = True

    def crust(co, n):
        rel = co - Vector(o)
        k = min(1.0, max(0.0, (rel.z - 0.6) / 1.6))
        c = lerp3((0.62, 0.6, 0.7), (0.85, 0.83, 0.92), k)
        rim = max(0.0, 1.0 - abs(rel.xy.length - 1.2) / 0.5) * k
        c = lerp3(c, (0.45, 0.9, 1.0), rim * 0.6)
        return (*c, rim * 0.8)
    parts.append(P(vent, crust))
    # Glowing throat.
    parts.append(P(blob(tuple(Vector(o) + Vector((0, 0, 1.4))), (0.9, 0.9, 0.3), None, segments=12, rings=4),
                   solid((0.5, 0.95, 1.0), 1.0)))
    for k in range(14):
        a = random.random() * math.tau
        r = 2.0 + random.random() * 3.0
        base = Vector(o) + Vector((math.cos(a) * r, math.sin(a) * r, 0.2))
        tilt = 0.2 + random.random() * 0.5
        d = Vector((math.cos(a) * math.sin(tilt), math.sin(a) * math.sin(tilt), math.cos(tilt)))
        length = 1.0 + random.random() * (3.5 if k < 5 else 1.8)
        rad = 0.18 + length * 0.07
        bpy.ops.mesh.primitive_cylinder_add(vertices=6, radius=rad, depth=length, location=base + d * length * 0.5,
                                            rotation=d.to_track_quat("Z", "Y").to_euler())
        hue = (0.45, 0.85, 1.0) if k % 3 else (0.65, 0.5, 1.0)
        parts.append(P(bpy.context.active_object, solid(hue, 0.75)))
        parts.append(P(lib.cone(tuple(base + d * length), tuple(base + d * (length + rad * 2.4)), rad, "flora", verts=6),
                       solid(lerp3(hue, (1, 1, 1), 0.4), 1.0)))
    return parts


def pool_rim(o):
    """Ring of mossy stones and glowing reeds for the grove's luminous pool (the game draws the water)."""
    parts = []
    random.seed(5)
    lib.texture("rim", "CLOUDS", 0.4, noise_depth=2)
    for k in range(16):
        a = k * math.tau / 16 + random.uniform(-0.12, 0.12)
        r = 7.6 + random.uniform(-0.4, 0.6)
        s = 0.6 + random.random() * 0.8
        c = Vector(o) + Vector((math.cos(a) * r, math.sin(a) * r, s * 0.15))
        stone = blob(tuple(c), (s * 1.4, s, s * 0.6), None, yaw=a, segments=10, rings=6, detail=[("rim", 0.15)])

        def moss(co, n):
            c2 = lerp3((0.3, 0.26, 0.36), (0.25, 0.5, 0.48), max(0.0, n.z - 0.3) * 1.6)
            return (*c2, 0.25 * max(0.0, n.z - 0.6))
        parts.append(P(stone, moss))
    for k in range(26):
        a = random.random() * math.tau
        r = 6.3 + random.random() * 2.4
        base = Vector(o) + Vector((math.cos(a) * r, math.sin(a) * r, -0.1))
        h = 0.8 + random.random() * 1.4
        tip = base + Vector((random.uniform(-0.2, 0.2), random.uniform(-0.2, 0.2), h))
        parts.append(P(skin_chain([tuple(base), tuple((base + tip) * 0.5), tuple(tip)], [0.05, 0.04, 0.02], None,
                                  subdiv=1), lambda co, n: (*lerp3((0.2, 0.35, 0.4), (0.5, 0.4, 0.8), (co.z - o.z) / 2.0), 0.1)))
        parts.append(P(blob(tuple(tip), (0.07, 0.07, 0.16), None, segments=8, rings=4), solid((0.9, 0.5, 1.0), 1.0)))
    return parts


KINDS = {
    # name: (builder, ao distance, face budget; 0 = none: decimation would eat the thin light seams)
    "monolith": (monolith, 2.0, 0),
    "ruin_ring": (ruin_ring, 2.5, 0),
    "fossil": (fossil, 2.5, 0),
    "crystal_geyser": (crystal_geyser, 1.2, 0),
    "pool_rim": (pool_rim, 0.8, 0),
}


def build_kind(name):
    lib.reset()
    lib.material("flora", "Flora", (1, 1, 1), rough=0.6)
    builder, ao, budget = KINDS[name]
    origin = Vector((0, 0, 0))
    parts = builder(origin)
    obj = lib.join(parts, "V0", tuple(origin))
    finish(obj, sway=False, ao_distance=ao, budget=budget)
    return [obj]


def render_preview(name, objs, out_dir):
    m = lib.MATS["flora"]
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    nt.links.new(col.outputs["Color"], p.inputs["Base Color"])
    nt.links.new(col.outputs["Color"], p.inputs["Emission Color"])
    nt.links.new(col.outputs["Alpha"], p.inputs["Emission Strength"])
    lib.setup_render(900, 560, samples=48)
    lib.world((0.35, 0.3, 0.38), 0.9)
    lib.light("SUN", (6, -8, 12), 3.0, (1.0, 0.85, 0.75))
    pts = [obj.matrix_world @ v.co for obj in objs for v in obj.data.vertices]
    span = max(max(abs(q.x) for q in pts), max(abs(q.y) for q in pts), max(q.z for q in pts))
    lib.camera((span * 1.2, -span * 2.2, span * 1.0), (0, 0, span * 0.25), lens=40)
    lib.render(os.path.join(out_dir, "landmark_%s.png" % name))


def main():
    a = lib.args()
    only = a.get("only", "")
    for name in KINDS:
        if only and name != only:
            continue
        objs = build_kind(name)
        print("LANDMARK %s faces: %d" % (name, lib.face_count(objs)))
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            render_preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
