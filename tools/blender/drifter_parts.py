"""Turns the generated drifter mesh into the game model: orients and scales it, cuts it into the parts
DrifterShape animates and bakes a glow map from its texture.

The source mesh (assets/models/creatures/source/drifter_trellis.glb) was generated with TRELLIS from
docs/concept/20_drifter_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/drifter_parts.py -- --src assets/models/creatures/source/drifter_trellis.glb \
        --out assets/models/creatures/drifter.glb [--renders DIR]

Output objects (see game/creatures/shapes/drifter_shape.gd): Bell_Clear (body), Core (empty), Fin0/Fin1
(pivot at the shoulder; side from x), Tail (pivot at the tail root), Tendril<i> (pivot where the bunch
leaves the belly) each with a child Tendril<i>_Tip. Faces near a cut are kept on both sides so a rotated
part doesn't open a gap. Blender +Y = front, origin = body centre.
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

MAX_TRIS = 4800           # whole model, before the cut overlap (game budget: 6000, integrated graphics)
LENGTH = 2.0              # nose to tail fluke, metres
# Region cuts, as fractions of the length, in the oriented mesh (head +Y, up +Z, centred on the body).
TAIL_Y = -0.2             # behind this: the tail
FIN_X = 0.23              # further out than this (and above FIN_Z): the side flippers
FIN_Z = -0.08
FIN_Y = (-0.12, 0.2)
TENDRIL_Z = -0.13         # below this, outside the belly core: the feeding tendrils
BELLY_X = 0.07            # tendrils hang from beside the belly, not from its centre line
TIP_FRAC = 0.5            # tendril tips: the lower part of each bunch
MIN_STRAND = 40          # faces; smaller tendril pieces join a neighbour
MAX_STRANDS = 14
DARK_VAL = 0.45           # faces whose texture is darker than this are image-to-3D debris
OVERLAP = 0.02            # faces this close to a cut belong to both parts
# Glow map: the red/pink veins glow; the rest of the body keeps a faint jelly glow.
VEIN_HUE_LO = 0.88        # hue wraps: red-magenta is > LO or < HI
VEIN_HUE_HI = 0.04
VEIN_MIN_SAT = 0.4
VEIN_MIN_VAL = 0.35
BODY_GLOW = 0.12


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


def orient_and_scale(obj):
    """Head to +Y (the generated mesh faces -Y), LENGTH long, centred on the body."""
    obj.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
    v = verts_np(obj)
    s = LENGTH / (v[:, 1].max() - v[:, 1].min())
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)))
    v = verts_np(obj)
    core = v[np.abs(v[:, 0]) < BELLY_X * LENGTH]
    off = Vector((-(v[:, 0].max() + v[:, 0].min()) / 2, -(v[:, 1].max() + v[:, 1].min()) / 2,
                  -(core[:, 2].max() + core[:, 2].min()) / 2))
    obj.data.transform(Matrix.Translation(off))
    obj.data.update()


def classify(obj):
    """Part name per face (with the overlap band giving some faces a second part)."""
    L = LENGTH
    me = obj.data
    cen = np.array([p.center[:] for p in me.polygons]) / L
    x, y, z = cen[:, 0], cen[:, 1], cen[:, 2]
    fin = (np.abs(x) > FIN_X) & (z > FIN_Z) & (y > FIN_Y[0]) & (y < FIN_Y[1])
    tail = (y < TAIL_Y) & ~fin
    tendril = (z < TENDRIL_Z) & (np.abs(x) > BELLY_X) & ~fin & ~tail
    near_fin = (np.abs(x) > FIN_X - OVERLAP) & (z > FIN_Z - OVERLAP) & (y > FIN_Y[0]) & (y < FIN_Y[1])
    near_tail = y < TAIL_Y + OVERLAP
    near_tendril = (z < TENDRIL_Z + OVERLAP) & (np.abs(x) > BELLY_X - OVERLAP) & ~fin & ~tail
    parts = {}

    def add(name, mask):
        parts[name] = set(np.nonzero(mask)[0].tolist())

    body = ~fin & ~tail & ~tendril
    add("Bell_Clear", body)
    add("Fin0", (fin | (near_fin & body)) & (x < 0))
    add("Fin1", (fin | (near_fin & body)) & (x > 0))
    add("Tail", tail | (near_tail & body))
    # Tendrils: each strand (a connected piece of the tendril region) is its own part, so it swings
    # about its own root; strands too small to matter join their nearest neighbour.
    pivots = {}
    region = np.nonzero(tendril | (near_tendril & body))[0]
    strands = strand_groups(me, region, cen)
    for i, idx in enumerate(strands):
        zs = z[idx]
        top, bottom = float(zs.max()), float(zs.min())
        cut = top - (top - bottom) * TIP_FRAC
        add("Tendril%d" % i, np.isin(np.arange(len(z)), idx[zs >= cut]))
        add("Tendril%d_Tip" % i, np.isin(np.arange(len(z)), idx[zs < cut + OVERLAP]))
        hi = idx[zs > top - (top - bottom) * 0.15]
        pivots["Tendril%d" % i] = Vector((float(x[hi].mean()), float(y[hi].mean()), top)) * L
        lo = idx[np.abs(zs - cut) < (top - bottom) * 0.15]
        lo = lo if len(lo) else idx
        pivots["Tendril%d_Tip" % i] = Vector((float(x[lo].mean()), float(y[lo].mean()), cut)) * L
    for i, side in enumerate((-1, 1)):
        f = np.nonzero(fin & (np.sign(x) == side))[0]
        pivots["Fin%d" % i] = Vector((side * FIN_X, float(y[f].mean()), float(z[f].mean()))) * L
    t = np.nonzero(tail)[0]
    pivots["Tail"] = Vector((0.0, TAIL_Y, float(z[t][y[t] > TAIL_Y - 0.05].mean()))) * L
    pivots["Bell_Clear"] = Vector((0, 0, 0))
    for k, v in parts.items():
        print("DRIFTER part %-14s faces %5d" % (k, len(v)))
    return parts, pivots


def strand_groups(me, faces, cen):
    """Connected pieces of the given faces (sharing a vertex), largest first; pieces under
    MIN_STRAND faces are merged into the nearest kept piece."""
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for f in faces:
        vs = me.polygons[int(f)].vertices
        for v in vs[1:]:
            ra, rb = find(vs[0]), find(v)
            if ra != rb:
                parent[ra] = rb
    groups = {}
    for f in faces:
        groups.setdefault(find(me.polygons[int(f)].vertices[0]), []).append(int(f))
    pieces = sorted((np.array(g) for g in groups.values()), key=len, reverse=True)
    kept = [p for p in pieces if len(p) >= MIN_STRAND][:MAX_STRANDS]
    if not kept:
        return []
    for p in pieces:
        if len(p) >= MIN_STRAND and any(p is k for k in kept):
            continue
        c = cen[p].mean(0)
        j = int(np.argmin([np.linalg.norm(cen[k].mean(0) - c) for k in kept]))
        kept[j] = np.concatenate([kept[j], p])
    return kept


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
    print("DRIFTER dropped dark faces: %d" % len(dark))


def decimate(obj, max_tris):
    obj.data.calc_loop_triangles()
    tris = len(obj.data.loop_triangles)
    if tris > max_tris:
        mod = obj.modifiers.new("Decimate", "DECIMATE")
        mod.ratio = max_tris / tris
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.calc_loop_triangles()
    print("DRIFTER triangles: %d (was %d)" % (len(obj.data.loop_triangles), tris))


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
        if name.endswith("_Tip"):
            parent = objs[name[:-len("_Tip")]]
            o.parent = parent
            o.location = pivots[name] - pivots[name[:-len("_Tip")]]
    core = bpy.data.objects.new("Core", None)
    bpy.context.scene.collection.objects.link(core)
    bpy.data.objects.remove(src)
    return objs


def make_glow_map(mat):
    """Emission texture: the veins at full colour, the rest of the body faintly."""
    mat.name = "DrifterSkin"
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
    vein = ((hue > VEIN_HUE_LO) | (hue < VEIN_HUE_HI)) & (sat > VEIN_MIN_SAT) & (mx > VEIN_MIN_VAL)
    mask = np.where(vein, np.clip((sat - VEIN_MIN_SAT) / (1 - VEIN_MIN_SAT), 0, 1) ** 0.5, 0.0)
    mask = np.maximum(mask, BODY_GLOW)
    out = np.ones_like(px)
    out[:, :, :3] = rgb * mask[:, :, None]
    img = bpy.data.images.new("DrifterGlow", w, h)
    img.pixels = out.ravel().tolist()
    img.pack()
    et = nt.nodes.new("ShaderNodeTexImage")
    et.image = img
    nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    print("DRIFTER vein texels: %d" % int(vein.sum()))


def main():
    a = lib.args()
    src = a.get("src", "assets/models/creatures/source/drifter_trellis.glb")
    lib.reset()
    body = load_source(src)
    orient_and_scale(body)
    drop_dark_faces(body)
    decimate(body, MAX_TRIS)
    make_glow_map(body.data.materials[0])
    parts, pivots = classify(body)
    objs = split(body, parts, pivots)
    for o in objs.values():
        o.data.polygons.foreach_set("use_smooth", [True] * len(o.data.polygons))
    if a["out"]:
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_yup=True,
                                  export_animations=False)
    if a["renders"]:
        render(a["renders"], objs)


def render(out_dir, objs):
    os.makedirs(out_dir, exist_ok=True)
    lib.setup_render(1200, 700, samples=32)
    lib.world((0.4, 0.42, 0.48), 0.8)
    lib.light("SUN", (5, 8, 10), 3.0, (1.0, 0.92, 0.85))
    lib.camera((3.4, 3.0, 1.0), (0, 0, -0.1), lens=40)
    lib.render(os.path.join(out_dir, "drifter_rest.png"))
    # Posed: flap the fins, swing the tail and trail the tendrils, to check the cuts.
    for name, o in objs.items():
        if name.startswith("Fin"):
            o.rotation_euler = (0, -math.copysign(0.45, o.location.x), 0)
        elif name == "Tail":
            o.rotation_euler = (0.4, 0, 0)
        elif name.startswith("Tendril") and not name.endswith("_Tip"):
            o.rotation_euler = (0.6, 0, 0.3)
        elif name.endswith("_Tip"):
            o.rotation_euler = (0.5, 0, -0.3)
    lib.render(os.path.join(out_dir, "drifter_posed.png"))


main()
