"""Turns the generated burrow maw mesh into the game model: orients and scales it, drops floating
debris islands, decimates it, finds the feelers, skins it to a bone chain and bakes a glow map for the
throat and the feeler tips.

The source mesh (assets/models/creatures/source/burrow_maw_trellis.glb) was generated with TRELLIS
from docs/concept/24_burrow_maw_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/maw_parts.py -- --src assets/models/creatures/source/burrow_maw_trellis.glb \
        --out assets/models/creatures/burrow_maw.glb [--renders DIR]

Output (Blender +Y = front, +Z up, ground at z = 0 since the maw's hover is 0; origin under the
middle of the body's base, which sits BURY under the ground):
- Body: one skinned mesh (material "MawSkin": base colour + emission texture = the glow map) on the
  armature "Rig" with bones Seg0..Seg<N-1> (the body from the base up the S-curve; each a child of
  the previous; the last is the head), Mouth (child of the head, from the centre of the mouth opening
  out of it, +Y) and Feeler<i> (root -> tip; children of Mouth when rooted on the lips, else of the
  head). Feelers are numbered round the mouth, clockwise from the top seen from the front.
  The body is thick, so it is skinned (smooth weights) rather than cut into rigid parts: rigid cuts
  open gaps at any visible bend. game/creatures/shapes/maw_shape.gd drives the bones.
- Mound: a low sand ring round the burrow (vertex colours, drawn with the creature shader).
The joint positions (SPINE, MOUTH) were measured on the oriented mesh's centre-line section.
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

HEIGHT = 3.8             # base bottom to the top of the arch, metres
BURY = 0.45              # the base sits this far under the ground (the flare blends into the sand)
MERGE_DIST = 1e-5        # the importer splits vertices along UV seams; weld them back
DEBRIS_VERTS = 200       # islands with fewer vertices are floating debris
MAX_TRIS = 5500           # the body (BUDGET less the sand mound; integrated graphics)
BASE_BAND = 0.08         # fraction of the height counted as the base when centring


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
    body.name = "Body"
    return body


def verts_np(obj):
    co = np.zeros(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    return co.reshape(-1, 3)


def clean(obj):
    """Welds the seams and deletes the small floating islands."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=MERGE_DIST)
    seen, drop = set(), []
    for v in bm.verts:
        if v in seen:
            continue
        stack, island = [v], []
        seen.add(v)
        while stack:
            x = stack.pop()
            island.append(x)
            for e in x.link_edges:
                y = e.other_vert(x)
                if y not in seen:
                    seen.add(y)
                    stack.append(y)
        if len(island) < DEBRIS_VERTS:
            drop += island
    print("MAW debris verts dropped: %d" % len(drop))
    bmesh.ops.delete(bm, geom=drop, context="VERTS")
    bm.to_mesh(obj.data)
    bm.free()


def orient_and_scale(obj):
    """Mouth to +Y, HEIGHT tall, base bottom at -BURY, base centred on the origin.
    The head end is the one with nothing under it (the head hangs out over the ground)."""
    v = verts_np(obj)
    size = v.max(0) - v.min(0)
    if size[0] > size[1]:
        obj.data.transform(Matrix.Rotation(math.radians(90), 4, "Z"))
        v = verts_np(obj)
    y0, y1 = v[:, 1].min(), v[:, 1].max()
    span = y1 - y0
    lo_front = v[v[:, 1] > y1 - span * 0.15][:, 2].min()
    lo_back = v[v[:, 1] < y0 + span * 0.15][:, 2].min()
    if lo_back > lo_front:
        obj.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
    v = verts_np(obj)
    s = HEIGHT / (v[:, 2].max() - v[:, 2].min())
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)))
    v = verts_np(obj)
    z0 = v[:, 2].min()
    base = v[v[:, 2] < z0 + HEIGHT * BASE_BAND]
    off = Vector((-(base[:, 0].max() + base[:, 0].min()) / 2, -(base[:, 1].max() + base[:, 1].min()) / 2,
                  -BURY - z0))
    obj.data.transform(Matrix.Translation(off))
    obj.data.update()


def decimate(obj):
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    mod = obj.modifiers.new("dec", "DECIMATE")
    mod.ratio = min(1.0, MAX_TRIS / tris)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)
    print("MAW tris: %d -> %d" % (tris, sum(len(p.vertices) - 2 for p in obj.data.polygons)))


# --- regions --------------------------------------------------------------------------------------
# Measured on the oriented mesh (centre-line section and side renders), metres, (y, z) at x = 0.
SPINE = [(-0.1, -0.45), (-0.55, 0.8), (-0.65, 1.7), (-0.1, 2.35)]   # joints Seg0..Seg3 (the head)
MOUTH = (1.2, 2.2)        # centre of the mouth opening; it looks along +Y
MOUTH_R = 0.75            # inside this (around the mouth axis), behind the lips: the teeth, never feelers
LIP_DEPTH = 0.25          # the lips reach this far in front of the mouth centre
HEAD_R = 1.0              # feelers stand further than this off the head's axis (neck -> mouth)...
FEELER_MIN_Y = 0.6        # ... and sit in front of this (the thin skin under the chin is no feeler)
FEELER_THICK = 0.14       # faces this thin (shape diameter) near the mouth belong to feelers
FEELER_ZONE = 1.6         # ... within this distance of the mouth centre
FEELER_JOIN = 0.2         # thin pieces closer than this are one feeler
MIN_PIECE = 6             # faces; smaller thin bits are spike tips or shards and stay on the head
MIN_FEELER = 12
MOUTH_Y = 0.9             # the lips and teeth (bone Mouth): in front of this...
LIP_R = 1.05              # ... within this of the mouth axis
MOUTH_BONE = 0.4          # length of the Mouth bone (it points out of the mouth)
# Skin weights.
SEG_BLEND = 0.3           # metres past the nearest segment over which the next one's weight falls off
LIP_BLEND = 0.2           # the lips blend onto Mouth over this
ROOT_BLEND = 0.25         # fraction of a feeler's length over which it blends into the head
MIN_WEIGHT = 0.01
# Glow map.
THROAT_T = (0.05, 0.92)   # the throat: inside the mouth radius, this far along neck -> mouth centre
TIP_GLOW = (0.65, 0.95)   # feeler tips: from this fraction of the length
GLOW_COLOR = (1.0, 0.42, 0.16)
SKIN_ROUGHNESS = 0.7
GLOW_HUE = (0.93, 0.1)    # warm texels (hue wraps: red is > LO or < HI) glow fully...
GLOW_MIN_SAT = 0.25
GLOW_FLOOR = 0.35         # ... the rest of the glowing region at this fraction
UV_PAD = 0.02             # barycentric slack when rasterising (no dark seams at triangle edges)
# Sand mound (radius, height) profile, outside in; it dips into the burrow in the middle.
MOUND_PROFILE = [(2.2, -0.12), (1.85, 0.04), (1.5, 0.2), (1.25, 0.2), (1.02, 0.02), (0.9, -0.3)]
MOUND_SEGS = 28
MOUND_BUMP = 0.06
MOUND_AO = 0.4
SAND_DARK = (0.48, 0.38, 0.28)
BUDGET = 6000             # whole model (tests/unit/creatures/test_creature_models.gd)


def face_data(obj):
    me = obj.data
    cen = np.zeros(len(me.polygons) * 3)
    me.polygons.foreach_get("center", cen)
    nor = np.zeros(len(me.polygons) * 3)
    me.polygons.foreach_get("normal", nor)
    return cen.reshape(-1, 3), nor.reshape(-1, 3)


def thickness(obj, cen, nor):
    """Shape diameter per face: distance to the surface behind it, straight inwards."""
    from mathutils.bvhtree import BVHTree
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    tree = BVHTree.FromBMesh(bm)
    out = np.full(len(cen), 10.0)
    for i in range(len(cen)):
        d = Vector((-nor[i]).tolist())
        hit = tree.ray_cast(Vector(cen[i].tolist()) + d * 1e-3, d, 10.0)
        if hit[0] is not None:
            out[i] = hit[3]
    bm.free()
    return out


def face_groups(me, faces):
    """Connected pieces (sharing a vertex) of the given faces, largest first."""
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
    return sorted((np.array(g) for g in groups.values()), key=len, reverse=True)


def seg_dist(p, a, b):
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-9), 0.0, 1.0)
    return np.linalg.norm(p - (a + np.outer(t, ab)), axis=1)


def find_feelers(obj, cen, nor):
    """Feelers: thin pieces (shape diameter under FEELER_THICK) around the mouth, outside the lips,
    standing off the head (beyond HEAD_R from its axis, or in front of the lips). Pieces closer than
    FEELER_JOIN are one feeler. Returns [(face indices, root)] around the mouth."""
    me = obj.data
    th = thickness(obj, cen, nor)
    mouth = np.array([0.0, *MOUTH])
    neck = np.array([0.0, *SPINE[-1]])
    axis = (mouth - neck) / np.linalg.norm(mouth - neck)
    rel = cen - neck
    perp = np.linalg.norm(rel - np.outer(rel @ axis, axis), axis=1)
    lips = (perp < MOUTH_R) & (cen[:, 1] > neck[1]) & (cen[:, 1] < MOUTH[0] + LIP_DEPTH)
    out = (perp > HEAD_R) | (cen[:, 1] > MOUTH[0] + LIP_DEPTH)
    near = np.linalg.norm(cen - mouth, axis=1) < FEELER_ZONE
    thin = np.nonzero((th < FEELER_THICK) & near & ~lips & out)[0]
    pieces = [p for p in face_groups(me, thin) if len(p) >= MIN_PIECE and cen[p, 1].mean() > FEELER_MIN_Y]
    # Join pieces of one feeler.
    merged = []
    for p in pieces:
        for m in merged:
            dd = np.linalg.norm(cen[p][:, None, :] - cen[m[0]][None, :, :], axis=2).min()
            if dd < FEELER_JOIN:
                m[0] = np.concatenate([m[0], p])
                break
        else:
            merged.append([p])
    co = verts_np(obj)
    feelers = []
    for (p,) in merged:
        if len(p) < MIN_FEELER:
            continue
        mine = set()
        for f in p:
            mine.update(me.polygons[int(f)].vertices)
        pset = set(p.tolist())
        # The root: where the feeler meets the rest of the mesh (else its point nearest the head).
        shared = {v for poly in me.polygons if poly.index not in pset for v in poly.vertices if v in mine}
        if shared:
            root = co[list(shared)].mean(0)
        else:
            k = max(1, len(p) // 6)
            root = cen[p[np.argsort(perp[p])[:k]]].mean(0)
        verts = np.array(sorted(mine))
        tip = co[verts[np.argmax(np.linalg.norm(co[verts] - root, axis=1))]]
        feelers.append({"faces": p, "verts": verts, "root": root, "tip": tip})
    # Number them around the mouth (seen from the front, clockwise from the top).
    feelers.sort(key=lambda f: math.atan2(f["root"][0], f["root"][2] - MOUTH[1]) % math.tau)
    return feelers


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mouth_frame(co):
    """Per point: distance off the mouth axis (neck -> mouth centre), the fraction along it and the
    radial offset vector."""
    mouth = np.array([0.0, *MOUTH])
    neck = np.array([0.0, *SPINE[-1]])
    axis = mouth - neck
    length = np.linalg.norm(axis)
    axis = axis / length
    rel = co - neck
    along = rel @ axis
    radial = rel - np.outer(along, axis)
    return np.linalg.norm(radial, axis=1), along / length, radial


# --- rig ------------------------------------------------------------------------------------------

def build_rig(feelers):
    """Bones Seg0..Seg<N-1> along the centre line (the last is the head), Mouth (at the mouth centre,
    pointing out of it) and Feeler<i> (root -> tip)."""
    arm = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones
    joints = [Vector((0.0, y, z)) for y, z in SPINE] + [Vector((0.0, *MOUTH))]

    def bone(name, head, tail, parent=None, connect=False):
        b = eb.new(name)
        b.head, b.tail = head, tail
        b.roll = 0.0
        if parent is not None:
            b.parent = eb[parent]
            b.use_connect = connect
        return name

    segs = []
    for i in range(len(SPINE)):
        segs.append(bone("Seg%d" % i, joints[i], joints[i + 1], segs[-1] if segs else None, bool(segs)))
    bone("Mouth", joints[-1], joints[-1] + Vector((0.0, MOUTH_BONE, 0.0)), segs[-1])
    for i, f in enumerate(feelers):
        f["name"] = "Feeler%d" % i
        f["parent"] = "Mouth" if on_lips(f["root"]) else segs[-1]
        bone(f["name"], Vector(f["root"].tolist()), Vector(f["tip"].tolist()), f["parent"])
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig, segs


def on_lips(p):
    return p[1] > MOUTH_Y and math.hypot(p[0], p[2] - MOUTH[1]) < LIP_R


def skin(body, rig, segs, feelers):
    """Body: smooth weights over the segments (falling off over SEG_BLEND past the nearest one),
    the lips blend onto Mouth; feelers are rigid on their bone, blending into the head at the root."""
    co = verts_np(body)
    n = len(co)
    joints = [np.array([0.0, y, z]) for y, z in SPINE] + [np.array([0.0, *MOUTH])]
    d = np.stack([seg_dist(co, joints[i], joints[i + 1]) for i in range(len(segs))], axis=1)
    w_seg = np.exp(-(d - d.min(1, keepdims=True)) / SEG_BLEND)
    w_seg /= w_seg.sum(1, keepdims=True)
    rad = np.hypot(co[:, 0], co[:, 2] - MOUTH[1])
    w_mouth = smoothstep(MOUTH_Y - LIP_BLEND, MOUTH_Y + LIP_BLEND * 0.5, co[:, 1]) * \
        (1.0 - smoothstep(LIP_R - LIP_BLEND, LIP_R + LIP_BLEND, rad))
    weights = {name: w_seg[:, i] * (1.0 - w_mouth) for i, name in enumerate(segs)}
    weights["Mouth"] = w_mouth
    for f in feelers:
        v = f["verts"]
        length = max(np.linalg.norm(f["tip"] - f["root"]), 1e-6)
        k = smoothstep(0.0, ROOT_BLEND, np.linalg.norm(co[v] - f["root"], axis=1) / length)
        w = np.zeros(n)
        w[v] = k
        for name in weights:
            weights[name][v] *= 1.0 - k
        weights[f["name"]] = w
    for name, w in weights.items():
        g = body.vertex_groups.new(name=name)
        for i in np.nonzero(w > MIN_WEIGHT)[0]:
            g.add([int(i)], float(w[i]), "REPLACE")
    mod = body.modifiers.new("Rig", "ARMATURE")
    mod.object = rig
    body.parent = rig


# --- glow map -------------------------------------------------------------------------------------

def glow_per_vertex(body, feelers):
    """0..1 per vertex: the throat (inside the mouth, brighter deeper in) and the feeler tips."""
    co = verts_np(body)
    nor = np.zeros(len(co) * 3)
    body.data.vertices.foreach_get("normal", nor)
    nor = nor.reshape(-1, 3)
    perp, t, radial = mouth_frame(co)
    inward = (nor * radial).sum(1) < 0.0
    throat = (perp < MOUTH_R) & (t > THROAT_T[0]) & (t < THROAT_T[1]) & inward
    g = np.where(throat, smoothstep(THROAT_T[1], THROAT_T[0] + 0.3, t) * 0.7 + 0.3, 0.0)
    for f in feelers:
        v = f["verts"]
        length = max(np.linalg.norm(f["tip"] - f["root"]), 1e-6)
        frac = np.linalg.norm(co[v] - f["root"], axis=1) / length
        g[v] = np.maximum(g[v], smoothstep(TIP_GLOW[0], TIP_GLOW[1], frac))
    return g


def hue_weight(rgb):
    """1 for the warm red-orange of the throat and feeler tips, 0 for dull or pale texels."""
    mx, mn = rgb.max(-1), rgb.min(-1)
    span = np.maximum(mx - mn, 1e-6)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    hue = np.where(mx == r, ((g - b) / span) % 6, np.where(mx == g, (b - r) / span + 2, (r - g) / span + 4)) / 6
    warm = (hue > GLOW_HUE[0]) | (hue < GLOW_HUE[1])
    return np.where(warm, smoothstep(GLOW_MIN_SAT, 1.0, sat), 0.0)


def make_glow_map(body, feelers):
    """Emission texture: GLOW_COLOR where the throat and feeler tips are, scaled by how warm the
    base colour is there (GLOW_FLOOR at least), black elsewhere."""
    me = body.data
    mat = me.materials[0]
    mat.name = "MawSkin"
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    # The generated material is fully metallic (glTF default), which renders the hide near black.
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = SKIN_ROUGHNESS
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    w, h = tex.image.size
    px = np.array(tex.image.pixels[:]).reshape(h, w, 4)
    g = glow_per_vertex(body, feelers)
    uv = np.zeros(len(me.loops) * 2)
    me.uv_layers.active.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2) * np.array([w, h])
    mask = np.zeros((h, w))
    me.calc_loop_triangles()
    for tri in me.loop_triangles:
        gv = g[list(tri.vertices)]
        if gv.max() <= 0.0:
            continue
        p = uv[list(tri.loops)]
        x0, y0 = np.floor(p.min(0)).astype(int) - 1
        x1, y1 = np.ceil(p.max(0)).astype(int) + 1
        x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, w - 1), min(y1, h - 1)
        if x1 < x0 or y1 < y0:
            continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        a, b, c = p
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-9:
            continue
        l0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / den
        l1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / den
        l2 = 1.0 - l0 - l1
        inside = (l0 >= -UV_PAD) & (l1 >= -UV_PAD) & (l2 >= -UV_PAD)
        val = np.clip(l0 * gv[0] + l1 * gv[1] + l2 * gv[2], 0.0, 1.0) * inside
        sub = mask[y0:y1 + 1, x0:x1 + 1]
        np.maximum(sub, val, out=sub)
    mask *= GLOW_FLOOR + (1.0 - GLOW_FLOOR) * hue_weight(px[:, :, :3])
    out = np.ones_like(px)
    out[:, :, :3] = mask[:, :, None] * np.array(GLOW_COLOR)
    img = bpy.data.images.new("MawGlow", w, h)
    img.pixels = out.ravel().tolist()
    img.pack()
    et = nt.nodes.new("ShaderNodeTexImage")
    et.image = img
    nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    print("MAW glow texels: %d" % int((mask > 0.05).sum()))


# --- sand mound -----------------------------------------------------------------------------------

def mound():
    """Mound: a low sand ring round the burrow, open in the middle so the feelers and the body come
    up through it. Vertex coloured (drawn with the creature shader)."""
    import creatures_models as cm
    from mathutils import noise
    lib.material("creature", "Creature", (1, 1, 1), rough=0.6)

    def sand(co, _n):
        m = 0.5 + 0.5 * noise.noise(co * 3.0)
        return (*cm.lerp3(cm.SAND, SAND_DARK, m), 0.0)
    ring_obj = cm.lathe(MOUND_PROFILE, MOUND_SEGS, color=sand, bump=MOUND_BUMP, bump_scale=2.5)
    obj = cm.part("Mound", [ring_obj], (0, 0, 0))
    cm.finish([obj], MOUND_AO)
    return obj


# --- main -----------------------------------------------------------------------------------------

def main():
    a = lib.args()
    src = a.get("src", "assets/models/creatures/source/burrow_maw_trellis.glb")
    lib.reset()
    body = load_source(src)
    clean(body)
    orient_and_scale(body)
    decimate(body)
    cen, nor = face_data(body)
    feelers = find_feelers(body, cen, nor)
    print("MAW feelers: %d" % len(feelers))
    rig, segs = build_rig(feelers)
    skin(body, rig, segs, feelers)
    make_glow_map(body, feelers)
    body.data.polygons.foreach_set("use_smooth", [True] * len(body.data.polygons))
    mnd = mound()
    tris = sum(len(p.vertices) - 2 for o in (body, mnd) for p in o.data.polygons)
    print("MAW triangles: %d (budget %d)" % (tris, BUDGET))
    if tris > BUDGET:
        raise RuntimeError("burrow maw is over its triangle budget")
    if a["out"]:
        os.makedirs(os.path.dirname(os.path.abspath(a["out"])), exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_skins=True,
                                  export_animations=False, export_yup=True, export_colors=True)
    if a["renders"]:
        render(a["renders"], rig, segs, feelers)


def render(out_dir, rig, segs, feelers):
    os.makedirs(out_dir, exist_ok=True)
    lib.setup_render(1200, 800, samples=32)
    lib.world((0.4, 0.42, 0.48), 0.8)
    lib.light("SUN", (5, 8, 10), 3.0, (1.0, 0.92, 0.85))
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, 0))
    lib.camera((7.5, 8.0, 3.2), (0, 0.3, 1.5), lens=40)
    lib.render(os.path.join(out_dir, "maw_rest.png"))
    # Posed: lunge the body forward, gape and splay the feelers, to check the weights.
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    for name in segs[1:]:
        pb = rig.pose.bones[name]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (-0.18, 0, 0.06)
    rig.pose.bones["Mouth"].scale = (1.15, 1.15, 1.15)
    for f in feelers:
        pb = rig.pose.bones[f["name"]]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0.4, 0, 0.3)
    bpy.ops.object.mode_set(mode="OBJECT")
    lib.render(os.path.join(out_dir, "maw_posed.png"))


main()
