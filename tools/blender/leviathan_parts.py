"""Turns the generated moss leviathan mesh into the game model: orients and scales it, cuts it into the
parts LeviathanShape animates and bakes a glow map from its texture.

The source mesh (assets/models/creatures/source/moss_leviathan_trellis.glb) was generated with TRELLIS
from docs/concept/25_moss_leviathan_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/leviathan_parts.py -- --src assets/models/creatures/source/moss_leviathan_trellis.glb \
        --out assets/models/creatures/moss_leviathan.glb [--renders DIR] [--debug 1]

Output objects (see game/creatures/shapes/leviathan_shape.gd): Body (hide, shell, moss, mushrooms) with
a child Head (pivot at the neck) whose children are Tendril<i> (pivot at their root); Leg0..3 (pivot at
the hip; Leg0/Leg1 front right/left, Leg2/Leg3 hind right/left) each with a child Leg<i>_Lower (pivot
at the knee). Faces near a cut are kept on both sides so a rotated part doesn't open a gap.
Blender +Y = front, +Z = up; origin = body centre, feet at z = -HOVER.
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

MAX_TRIS = 12000          # whole model before the cut overlap (game budget: 15000)
LENGTH = 13.5             # rump to tendril tips, metres (the size of the scripted placeholder)
HOVER = 7.0               # data/creatures/moss_leviathan.tres params.hover: feet at z = -HOVER
# Region cuts in the oriented source mesh (head +Y, up +Z, unit length), before scaling.
HEAD_Y = 0.29             # in front of this (and inside HEAD_X): the head
HEAD_X = 0.2
HEAD_TOP = 0.58           # and below this height (the mushrooms leaning over it stay on the back)
TENDRIL_H = 0.26          # below this (height above the feet), in front of TENDRIL_Y: the head's tendrils
TENDRIL_Y = 0.31
TENDRILS = 7
KMEANS_STEPS = 12
# Legs: a vertical column around each foot, cut at the hip and the knee.
FEET = [(0.2, 0.195), (-0.2, 0.195), (0.175, -0.375), (-0.175, -0.375)]   # (x, y) of Leg0..3
LEG_R = (0.1, 0.1)        # column half-size in x and y
HIP_H = 0.23              # heights above the feet
KNEE_H = 0.09
DARK_VAL = 0.06           # faces whose texture is darker than this are image-to-3D debris
OVERLAP = 0.03            # faces this close to a cut belong to both parts
HEAD_OVERLAP = 0.05       # the neck cut is wide and the head nods: a deeper band there
# Glow map: the violet mushrooms and the cyan veins glow; the rest stays dark.
FUNGUS_HUE = (0.66, 0.9)
FUNGUS_MIN_SAT = 0.25
FUNGUS_MIN_VAL = 0.3
VEIN_HUE = (0.46, 0.58)
VEIN_MIN_SAT = 0.4
VEIN_MIN_VAL = 0.55
VEIN_GLOW = 0.7
# Render pose (radians, Blender axes), the largest angles LeviathanShape uses.
POSE_SWING = 0.22
POSE_KNEE = -0.45
POSE_NOD = -0.16
POSE_TURN = 0.1
POSE_TENDRIL = 0.2


def load_source(path):
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in list(bpy.context.scene.objects):
        if o != body:
            bpy.data.objects.remove(o)
    return body


def verts_np(obj):
    co = np.zeros(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    return co.reshape(-1, 3)


def orient(obj):
    """Head to +Y (the generated mesh faces -Y), unit length, feet at z = 0, centred in x."""
    obj.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
    v = verts_np(obj)
    s = 1.0 / (v[:, 1].max() - v[:, 1].min())
    off = Vector((-(v[:, 0].max() + v[:, 0].min()) / 2, -(v[:, 1].max() + v[:, 1].min()) / 2, -v[:, 2].min()))
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)) @ Matrix.Translation(off))
    obj.data.update()


def place(obj):
    """To metres: LENGTH long, feet at -HOVER, the body (without the head) centred on the origin."""
    v = verts_np(obj)
    off = Vector((0, -(v[:, 1].min() + HEAD_Y) / 2, 0))
    obj.data.transform(Matrix.Translation((0, 0, -HOVER)) @ Matrix.Diagonal((LENGTH, LENGTH, LENGTH, 1))
                       @ Matrix.Translation(off))
    obj.data.update()
    return off


def classify(obj):
    """Part name per face (the overlap band gives some faces a second part), in unit coordinates."""
    me = obj.data
    cen = np.array([p.center[:] for p in me.polygons])
    x, y, z = cen[:, 0], cen[:, 1], cen[:, 2]
    n = len(z)
    parts = {}
    pivots = {}

    def add(name, mask):
        parts[name] = set(np.nonzero(mask)[0].tolist())

    head = (y > HEAD_Y) & (np.abs(x) < HEAD_X) & (z < HEAD_TOP)
    near_head = (y > HEAD_Y - HEAD_OVERLAP) & (np.abs(x) < HEAD_X) & (z < HEAD_TOP)
    cols = []
    legs = np.zeros(n, bool)
    for i, (fx, fy) in enumerate(FEET):
        col = (np.abs(x - fx) < LEG_R[0]) & (np.abs(y - fy) < LEG_R[1]) & ~head
        near = (np.abs(x - fx) < LEG_R[0] + OVERLAP) & (np.abs(y - fy) < LEG_R[1] + OVERLAP) & ~head
        cols.append((col, near))
        legs |= col & (z < HIP_H)
        top = col & (np.abs(z - HIP_H) < OVERLAP)
        kn = col & (np.abs(z - KNEE_H) < OVERLAP)
        pivots["Leg%d" % i] = Vector((float(x[top].mean()), float(y[top].mean()), HIP_H))
        pivots["Leg%d_Lower" % i] = Vector((float(x[kn].mean()), float(y[kn].mean()), KNEE_H))
    body = ~head & ~legs
    add("Body", body)
    for i, (col, near) in enumerate(cols):
        upper = col & (z < HIP_H) & (z >= KNEE_H)
        add("Leg%d" % i, upper | (near & body & (z < HIP_H + OVERLAP) & (z >= KNEE_H)))
        add("Leg%d_Lower" % i, col & (z < KNEE_H + OVERLAP))
    # Head: the faces in front of the neck; the tendrils hanging from it are their own parts.
    tendril = head & (z < TENDRIL_H) & (y > TENDRIL_Y)
    head_core = head & ~tendril
    add("Head", head_core | (near_head & body))
    region = np.nonzero(tendril)[0]
    strands = strand_groups(region, cen)
    for i, idx in enumerate(strands):
        zs = z[idx]
        top = float(zs.max())
        hi = idx[zs > top - 0.02]
        # Keep a band of the jaw above the strand so its root stays covered when it swings.
        root = head_core & (np.abs(x - x[hi].mean()) < 0.02) & (np.abs(y - y[hi].mean()) < 0.02) \
            & (z < top + OVERLAP) & (z > top - OVERLAP)
        add("Tendril%d" % i, np.isin(np.arange(n), idx) | root)
        pivots["Tendril%d" % i] = Vector((float(x[hi].mean()), float(y[hi].mean()), top))
    hd = np.nonzero(head_core & (np.abs(y - HEAD_Y) < OVERLAP))[0]
    pivots["Head"] = Vector((0.0, HEAD_Y, float(z[hd].mean())))
    for k in sorted(parts):
        print("LEVIATHAN part %-12s faces %5d" % (k, len(parts[k])))
    return parts, pivots


def strand_groups(faces, cen):
    """The tendril faces in TENDRILS clusters across the mouth (k-means on the horizontal position:
    the generated tendrils aren't separate pieces of mesh), left to right, so neighbouring indices are
    neighbours and their phases step across the mouth."""
    if len(faces) < TENDRILS:
        return []
    p = cen[faces][:, :2]
    seeds = np.quantile(p[:, 0], (np.arange(TENDRILS) + 0.5) / TENDRILS)
    c = np.stack([seeds, np.full(TENDRILS, np.median(p[:, 1]))], 1)
    for _ in range(KMEANS_STEPS):
        label = np.argmin(((p[:, None, :] - c[None]) ** 2).sum(2), 1)
        c = np.array([p[label == k].mean(0) if np.any(label == k) else c[k] for k in range(TENDRILS)])
    groups = [faces[label == k] for k in np.argsort(c[:, 0])]
    print("LEVIATHAN tendril faces:", [len(g) for g in groups])
    return [g for g in groups if len(g)]


def drop_dark_faces(obj):
    """Deletes the near-black shards image-to-3D leaves around thin parts (dark texture, any shape)."""
    me = obj.data
    img = next(n for n in me.materials[0].node_tree.nodes if n.type == "TEX_IMAGE").image
    w, h = img.size
    px = np.array(img.pixels[:]).reshape(h, w, 4)
    uv = np.zeros(len(me.loops) * 2)
    me.uv_layers.active.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    dark = []
    for poly in me.polygons:
        c = uv[list(poly.loop_indices)].mean(0)
        col = px[min(int(c[1] * h), h - 1), min(int(c[0] * w), w - 1), :3]
        if col.max() < DARK_VAL:
            dark.append(bm.faces[poly.index])
    bmesh.ops.delete(bm, geom=dark, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(me)
    bm.free()
    print("LEVIATHAN dropped dark faces: %d" % len(dark))


def decimate(obj, max_tris):
    obj.data.calc_loop_triangles()
    tris = len(obj.data.loop_triangles)
    if tris > max_tris:
        mod = obj.modifiers.new("Decimate", "DECIMATE")
        mod.ratio = max_tris / tris
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.calc_loop_triangles()
    print("LEVIATHAN triangles: %d (was %d)" % (len(obj.data.loop_triangles), tris))


def split(src, parts, pivots):
    objs = {}
    for name, faces in parts.items():
        if not faces:
            continue
        me = src.data.copy()
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in faces], context="FACES")
        bm.to_mesh(me)
        bm.free()
        piv = pivots[name]
        me.transform(Matrix.Translation(-piv))
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        o.location = piv
        objs[name] = o
    for name, o in objs.items():
        parent = None
        if name.endswith("_Lower"):
            parent = name[:-len("_Lower")]
        elif name == "Head":
            parent = "Body"
        elif name.startswith("Tendril"):
            parent = "Head"
        if parent:
            o.parent = objs[parent]
            o.location = pivots[name] - pivots[parent]
    bpy.data.objects.remove(src)
    return objs


def make_glow_map(mat):
    """Emission texture: the mushrooms at full colour, the veins a little less, the rest black."""
    mat.name = "LeviathanSkin"
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    w, h = tex.image.size
    px = np.array(tex.image.pixels[:]).reshape(h, w, 4)
    rgb = px[:, :, :3]
    mx, mn = rgb.max(2), rgb.min(2)
    span = np.maximum(mx - mn, 1e-6)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    hue = np.where(mx == r, ((g - b) / span) % 6, np.where(mx == g, (b - r) / span + 2, (r - g) / span + 4)) / 6
    fungus = (hue > FUNGUS_HUE[0]) & (hue < FUNGUS_HUE[1]) & (sat > FUNGUS_MIN_SAT) & (mx > FUNGUS_MIN_VAL)
    vein = (hue > VEIN_HUE[0]) & (hue < VEIN_HUE[1]) & (sat > VEIN_MIN_SAT) & (mx > VEIN_MIN_VAL)
    mask = np.where(fungus, np.clip((sat - FUNGUS_MIN_SAT) / (1 - FUNGUS_MIN_SAT), 0, 1) ** 0.5, 0.0)
    mask = np.maximum(mask, np.where(vein, VEIN_GLOW * np.clip((sat - VEIN_MIN_SAT) / (1 - VEIN_MIN_SAT), 0, 1) ** 0.5, 0.0))
    out = np.ones_like(px)
    out[:, :, :3] = rgb * mask[:, :, None]
    img = bpy.data.images.new("LeviathanGlow", w, h)
    img.pixels = out.ravel().tolist()
    img.pack()
    et = nt.nodes.new("ShaderNodeTexImage")
    et.image = img
    nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    print("LEVIATHAN fungus texels: %d, vein texels: %d" % (int(fungus.sum()), int(vein.sum())))
    return img


def main():
    a = lib.args()
    src = a.get("src", "assets/models/creatures/source/moss_leviathan_trellis.glb")
    lib.reset()
    body = load_source(src)
    orient(body)
    drop_dark_faces(body)
    decimate(body, MAX_TRIS)
    make_glow_map(body.data.materials[0])
    parts, pivots = classify(body)
    off = place(body)
    xf = Matrix.Translation((0, 0, -HOVER)) @ Matrix.Diagonal((LENGTH, LENGTH, LENGTH, 1)) @ Matrix.Translation(off)
    pivots = {k: xf @ v for k, v in pivots.items()}
    pivots["Body"] = Vector((0, 0, 0))   # the body centre is the creature's origin (the shape bobs it)
    objs = split(body, parts, pivots)
    for o in objs.values():
        o.data.polygons.foreach_set("use_smooth", [True] * len(o.data.polygons))
    if a["out"]:
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_yup=True,
                                  export_animations=False)
    if a["renders"]:
        render(a["renders"], objs, a.get("debug", "") == "1")


def debug_colours(objs):
    """Each part in a flat colour (checks the cuts)."""
    rng = np.random.default_rng(3)
    for name, o in objs.items():
        m = bpy.data.materials.new("dbg_" + name)
        m.use_nodes = True
        c = rng.uniform(0.15, 1.0, 3)
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*c, 1.0)
        o.data.materials.clear()
        o.data.materials.append(m)


def render(out_dir, objs, debug):
    os.makedirs(out_dir, exist_ok=True)
    if debug:
        debug_colours(objs)
    lib.setup_render(1200, 700, samples=24)
    lib.world((0.4, 0.42, 0.48), 0.8)
    lib.light("SUN", (12, 10, 20), 3.0, (1.0, 0.92, 0.85))
    bpy.ops.mesh.primitive_plane_add(size=40, location=(0, 0, -HOVER))
    tag = "_debug" if debug else ""
    views = {"side": (24, 6, -2), "front": (6, 26, -1), "low": (14, 12, -6.5)}
    for view, loc in views.items():
        for c in [o for o in bpy.context.scene.objects if o.type == "CAMERA"]:
            bpy.data.objects.remove(c)
        lib.camera(loc, (0, 0, -3), lens=35)
        lib.render(os.path.join(out_dir, "leviathan_rest_%s%s.png" % (view, tag)))
    # Posed as far as LeviathanShape goes: one diagonal pair swinging forward with bent knees, the other
    # back, the head nodding down and turned, the tendrils swung.
    for name, o in objs.items():
        if name.startswith("Leg") and not name.endswith("_Lower"):
            i = int(name[3:])
            o.rotation_euler = (POSE_SWING if i in (0, 3) else -POSE_SWING, 0, 0)
        elif name.endswith("_Lower"):
            i = int(name[3:4])
            o.rotation_euler = (POSE_KNEE if i in (0, 3) else 0.0, 0, 0)
        elif name == "Head":
            o.rotation_euler = (POSE_NOD, 0, POSE_TURN)
        elif name.startswith("Tendril"):
            o.rotation_euler = (POSE_TENDRIL, POSE_TENDRIL, 0)
    for view, loc in views.items():
        for c in [o for o in bpy.context.scene.objects if o.type == "CAMERA"]:
            bpy.data.objects.remove(c)
        lib.camera(loc, (0, 0, -3), lens=35)
        lib.render(os.path.join(out_dir, "leviathan_posed_%s%s.png" % (view, tag)))


main()
