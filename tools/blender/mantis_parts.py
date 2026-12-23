"""Turns the generated spire mantis mesh into the game model: orients and scales it, drops the near-black
debris, decimates it, bakes a glow map for the red eye slits and cuts it into the rigid parts
game/creatures/shapes/mantis_shape.gd animates.

The source mesh (assets/models/creatures/source/spire_mantis_trellis.glb) was generated with TRELLIS
from docs/concept/23_spire_mantis_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/mantis_parts.py -- --src assets/models/creatures/source/spire_mantis_trellis.glb \
        --out assets/models/creatures/spire_mantis.glb [--renders DIR] [--debug 1]

Output (CreatureModel contract; Blender +Y = front, +Z up, origin = body centre, feet on z = -HOVER), one
textured material "MantisShell" (base colour + emission texture = glow map) shared by every part:
- Body: thorax and the dorsal plate. Children (all located from their pivot, relative to Body):
  - Head (pivot at the neck), Abdomen (pivot at the waist: the rock-plated rear),
  - Arm0/Arm1 (pivot at the shoulder; side from x) each with a child Arm<i>_Blade (pivot at the elbow:
    the serrated scythe forearm),
  - Leg0..3 (pivot at the hip; Leg0/Leg1 front, Leg2/Leg3 hind, left before right), each with a child
    Leg<i>_Lower (pivot at the knee) holding an empty Leg<i>_Foot (the foot's contact point, for the
    shape's leg IK).
The region cuts were measured on the oriented, unit-height source (front views, side views, slices).
Every cut keeps a band of faces on both sides (OVERLAP) so a rotated part never opens a gap.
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

HEIGHT = 3.2              # feet to the top of the dorsal plate: data/creatures/spire_mantis.tres collider_h
HOVER = 1.6               # params.hover: feet at z = -HOVER
HEAD_YAW = math.pi        # the TRELLIS mesh faces Blender -Y; turn it to face +Y
WELD_DIST = 1e-5          # the importer splits vertices along UV seams; weld them back
TARGET_TRIS = 4700        # after decimation; the overlap bands add a few hundred (game budget: 6000)
DARK_VAL = 0.06           # faces whose texture is darker than this are image-to-3D debris
# Region cuts on the oriented source (unit height: feet z = 0, top z = 1; x, y centred on the bbox,
# scaled by the same factor).
ARM_X = (0.13, 0.32)      # |x| band of the scythe arms (inside: head and chest; outside: legs)
ARM_Y = 0.19              # in front of this: the arms (behind it they merge into the shoulders)
ARM_Z = (0.2, 0.69)       # height band of the arms
HEAD_X = 0.16             # |x| half width of the head
HEAD_Y = 0.2              # in front of this and above HEAD_Z: the head
HEAD_Z = 0.62
WAIST_Y = -0.16           # behind this: the abdomen
LEG_X = 0.23              # |x| beyond this (outside the arms): the legs; the hip cut plane
LEG_CELL = 0.04           # voxel size for grouping leg faces into limbs
MIN_LEG_FRAC = 0.02       # of all faces: smaller groups beyond the hip plane stay on the body
LEG_ATTACH = 0.08         # a small piece this close to a leg is part of it (decimation gaps)
FOOT_BAND = 0.04          # above a limb's lowest point: its foot
KNEE_RADIUS = 0.06        # faces this close to the bend apex give the knee
ELBOW_RADIUS = 0.05       # faces this close to the arm's bend apex give the elbow
SHOULDER_BAND = 0.04      # arm faces this close behind ARM_Y give the shoulder
OVERLAP = 0.04            # unit lengths of faces kept on both sides of every cut
JOINT_REACH = 0.25        # only faces this close to a pivot are tested for the overlap band
# Glow: the eye slits are the saturated red texels on the head.
EYE_HUE = (0.93, 0.04)    # red, wrapping round 0
EYE_MIN_SAT = 0.35
EYE_MIN_VAL = 0.18
# Render pose (radians, Blender axes; Blender +X rotation pitches +Y up like Godot's -Z forward).
POSE_ARM = 0.9
POSE_BLADE = -0.5
POSE_LEG = 0.25
POSE_KNEE = -0.3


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
    body.name = "Mantis"
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=WELD_DIST)
    bm.to_mesh(body.data)
    bm.free()
    return body


def verts_np(obj):
    co = np.zeros(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    return co.reshape(-1, 3)


def face_centres(obj):
    co = np.zeros(len(obj.data.polygons) * 3)
    obj.data.polygons.foreach_get("center", co)
    return co.reshape(-1, 3)


def orient(obj):
    """Head to +Y, unit height, feet on z = 0, centred in x and y."""
    obj.data.transform(Matrix.Rotation(HEAD_YAW, 4, "Z"))
    v = verts_np(obj)
    s = 1.0 / (v[:, 2].max() - v[:, 2].min())
    off = Vector((-(v[:, 0].max() + v[:, 0].min()) / 2, -(v[:, 1].max() + v[:, 1].min()) / 2, -v[:, 2].min()))
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)) @ Matrix.Translation(off))
    obj.data.update()


def to_metres():
    """Unit height -> metres, feet on z = -HOVER."""
    return Matrix.Translation((0, 0, -HOVER)) @ Matrix.Diagonal((HEIGHT, HEIGHT, HEIGHT, 1))


def texture_pixels(obj):
    img = next(n for n in obj.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE").image
    w, h = img.size
    return np.array(img.pixels[:]).reshape(h, w, 4), w, h


def drop_dark_faces(obj):
    """Deletes the near-black shards image-to-3D leaves around thin parts (dark texture, any shape)."""
    me = obj.data
    px, w, h = texture_pixels(obj)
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
    print("MANTIS dropped dark faces: %d" % len(dark))


def decimate(obj):
    obj.data.calc_loop_triangles()
    tris = len(obj.data.loop_triangles)
    if tris > TARGET_TRIS:
        mod = obj.modifiers.new("Decimate", "DECIMATE")
        mod.ratio = TARGET_TRIS / tris
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    print("MANTIS triangles: %d (was %d)" % (len(obj.data.polygons), tris))


def voxel_groups(points, cell):
    """Groups point indices whose voxels touch (26-neighbourhood). Returns [index array]."""
    keys = {}
    for i, k in enumerate(map(tuple, np.floor(points / cell).astype(int))):
        keys.setdefault(k, []).append(i)
    seen, groups = set(), []
    for k in keys:
        if k in seen:
            continue
        stack, members = [k], []
        seen.add(k)
        while stack:
            c = stack.pop()
            members += keys[c]
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    for dz in (-1, 0, 1):
                        n = (c[0] + dx, c[1] + dy, c[2] + dz)
                        if n in keys and n not in seen:
                            seen.add(n)
                            stack.append(n)
        groups.append(np.array(members))
    return groups


def bend_split(fc, idx, a, joint, b):
    """Splits faces `idx` of a limb a -> joint -> b at the joint's bisector plane: (before, after), each
    with an OVERLAP band past the cut."""
    p = fc[idx]
    u = (joint - a) / np.linalg.norm(joint - a)
    w = (b - joint) / np.linalg.norm(b - joint)
    n = (u + w) / np.linalg.norm(u + w)
    d = (p - joint) @ n
    return idx[d < OVERLAP], idx[d > -OVERLAP]


def find_arms(fc):
    """The two scythe arms: faces in the arm band in front of ARM_Y. Per arm: faces, side, shoulder
    (the arm's root at ARM_Y), elbow (the bend: furthest from the shoulder-tip line) and tip (the scythe's point, furthest forward)."""
    ax = np.abs(fc[:, 0])
    band = (ax > ARM_X[0]) & (ax < ARM_X[1]) & (fc[:, 1] > ARM_Y) & (fc[:, 2] > ARM_Z[0]) & (fc[:, 2] < ARM_Z[1])
    arms = []
    for side in (-1.0, 1.0):
        idx = np.where(band & (np.sign(fc[:, 0]) == side))[0]
        groups = sorted(voxel_groups(fc[idx], LEG_CELL), key=len, reverse=True)
        idx = idx[groups[0]]
        p = fc[idx]
        root = p[p[:, 1] < ARM_Y + SHOULDER_BAND]
        shoulder = root.mean(0)
        shoulder[1] = ARM_Y
        tip = p[np.argmax(p[:, 1])]
        axis = (tip - shoulder) / np.linalg.norm(tip - shoulder)
        rel = p - shoulder
        apex = p[np.argmax(np.linalg.norm(rel - np.outer(rel @ axis, axis), axis=1))]
        elbow = p[np.linalg.norm(p - apex, axis=1) < ELBOW_RADIUS].mean(0)
        arms.append({"faces": idx, "side": side, "shoulder": shoulder, "elbow": elbow, "tip": tip})
    return arms


def find_legs(fc, taken):
    """Legs: the big groups of faces beyond the hip planes |x| = LEG_X. Per leg: faces, side, hip (on the
    cut plane), knee (the bend: the point furthest from the hip-foot line, averaged round) and foot.
    Returned front pair first, left before right."""
    out = np.where((np.abs(fc[:, 0]) > LEG_X) & ~taken)[0]
    groups = voxel_groups(fc[out], LEG_CELL)
    big = [out[g] for g in groups if len(g) >= MIN_LEG_FRAC * len(fc)]
    for g in groups:
        if len(g) >= MIN_LEG_FRAC * len(fc) or not big:
            continue
        c = fc[out[g]].mean(0)
        dist = [np.linalg.norm(fc[b] - c, axis=1).min() for b in big]
        j = int(np.argmin(dist))
        if dist[j] < LEG_ATTACH:
            big[j] = np.concatenate([big[j], out[g]])
    legs = []
    for idx in big:
        p = fc[idx]
        side = float(np.sign(p[:, 0].mean()))
        foot = p[p[:, 2] < p[:, 2].min() + FOOT_BAND].mean(0)
        foot[2] = p[:, 2].min()
        root = p[np.abs(p[:, 0]) < LEG_X + LEG_CELL]
        hip = root.mean(0)
        hip[0] = side * LEG_X
        axis = (foot - hip) / np.linalg.norm(foot - hip)
        rel = p - hip
        off = rel - np.outer(rel @ axis, axis)
        apex = p[np.argmax(np.linalg.norm(off, axis=1))]
        knee = p[np.linalg.norm(p - apex, axis=1) < KNEE_RADIUS].mean(0)
        legs.append({"faces": idx, "side": side, "hip": hip, "knee": knee, "foot": foot})
    legs.sort(key=lambda leg: -leg["hip"][1])
    rows = [legs[k:k + 2] for k in range(0, len(legs), 2)]
    return [leg for row in rows for leg in sorted(row, key=lambda leg: leg["side"])]


def band_faces(fc, child, parent, pivot):
    """Faces of `parent` (index array) within OVERLAP of any face of `child`, near the pivot."""
    near_c = child[np.linalg.norm(fc[child] - pivot, axis=1) < JOINT_REACH]
    near_p = parent[np.linalg.norm(fc[parent] - pivot, axis=1) < JOINT_REACH]
    if len(near_c) == 0 or len(near_p) == 0:
        return np.zeros(0, dtype=int)
    a, b = fc[near_p], fc[near_c]
    d2 = (a * a).sum(1)[:, None] + (b * b).sum(1)[None, :] - 2.0 * a @ b.T
    return near_p[np.sqrt(np.maximum(d2.min(1), 0.0)) < OVERLAP]


def classify(fc):
    """Faces per part (with the overlap bands), pivots and parents, in unit coordinates."""
    n = len(fc)
    owner = np.full(n, "Body", dtype=object)
    arms = find_arms(fc)
    taken = np.zeros(n, dtype=bool)
    for arm in arms:
        taken[arm["faces"]] = True
    ax = np.abs(fc[:, 0])
    head = (ax < HEAD_X) & (fc[:, 1] > HEAD_Y) & (fc[:, 2] > HEAD_Z) & ~taken
    taken |= head
    legs = find_legs(fc, taken)
    pivots = {"Body": np.zeros(3)}
    parents = {}
    parts = {}
    split = {}
    for i, arm in enumerate(arms):
        upper, blade = bend_split(fc, arm["faces"], arm["shoulder"], arm["elbow"], arm["tip"])
        owner[arm["faces"]] = "Arm%d" % i
        owner[np.setdiff1d(blade, upper)] = "Arm%d_Blade" % i
        pivots["Arm%d" % i], pivots["Arm%d_Blade" % i] = arm["shoulder"], arm["elbow"]
        parents["Arm%d" % i], parents["Arm%d_Blade" % i] = "Body", "Arm%d" % i
        split["Arm%d" % i], split["Arm%d_Blade" % i] = upper, blade
    for i, leg in enumerate(legs):
        upper, lower = bend_split(fc, leg["faces"], leg["hip"], leg["knee"], leg["foot"])
        owner[leg["faces"]] = "Leg%d" % i
        owner[np.setdiff1d(lower, upper)] = "Leg%d_Lower" % i
        pivots["Leg%d" % i], pivots["Leg%d_Lower" % i] = leg["hip"], leg["knee"]
        parents["Leg%d" % i], parents["Leg%d_Lower" % i] = "Body", "Leg%d" % i
        split["Leg%d" % i], split["Leg%d_Lower" % i] = upper, lower
        print("  Leg%d side %+d hip %s knee %s foot %s faces %d/%d" % (
            i, leg["side"], tuple(np.round(leg["hip"], 3)), tuple(np.round(leg["knee"], 3)),
            tuple(np.round(leg["foot"], 3)), len(upper), len(lower)))
    owner[head] = "Head"
    hd = fc[head & (fc[:, 1] < HEAD_Y + OVERLAP)]
    pivots["Head"] = np.array([0.0, HEAD_Y, float(hd[:, 2].mean()) if len(hd) else HEAD_Z])
    parents["Head"] = "Body"
    abdomen = (owner == "Body") & (fc[:, 1] < WAIST_Y)
    owner[abdomen] = "Abdomen"
    wd = fc[abdomen & (fc[:, 1] > WAIST_Y - OVERLAP)]
    pivots["Abdomen"] = np.array([0.0, WAIST_Y, float(wd[:, 2].mean())])
    parents["Abdomen"] = "Body"
    for name in pivots:
        parts[name] = split[name] if name in split else np.where(owner == name)[0]
    # Overlap bands between a part and the one it hangs from (the limb splits already have theirs).
    for child, par in parents.items():
        if child in split and par in split:
            continue
        piv = pivots[child]
        extra_c = band_faces(fc, parts[child], parts[par], piv)
        extra_p = band_faces(fc, parts[par], parts[child], piv)
        parts[child] = np.union1d(parts[child], extra_c)
        parts[par] = np.union1d(parts[par], extra_p)
    for i, leg in enumerate(legs):
        pivots["Leg%d_Foot" % i] = leg["foot"]
        parents["Leg%d_Foot" % i] = "Leg%d_Lower" % i
    for k in sorted(parts):
        print("MANTIS part %-12s faces %5d pivot %s" % (k, len(parts[k]), tuple(np.round(pivots[k], 3))))
    print("MANTIS arms: %d legs: %d" % (len(arms), len(legs)))
    return parts, pivots, parents, np.where(head)[0]


# --- glow -----------------------------------------------------------------------------------------

def hsv(rgb):
    mx, mn = rgb.max(-1), rgb.min(-1)
    span = np.maximum(mx - mn, 1e-6)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    hue = np.zeros_like(mx)
    hue = np.where(mx == r, ((g - b) / span) % 6, hue)
    hue = np.where(mx == g, (b - r) / span + 2, hue)
    hue = np.where(mx == b, (r - g) / span + 4, hue)
    return hue / 6.0, sat, mx


def raster_uv(obj, faces, size):
    """Mask of the texels covered by `faces` in UV space."""
    w, h = size
    mask = np.zeros((h, w), dtype=bool)
    me = obj.data
    uvs = me.uv_layers.active.data
    for f in faces:
        poly = me.polygons[int(f)]
        pts = np.array([uvs[li].uv[:] for li in poly.loop_indices]) * (w, h)
        for k in range(1, len(pts) - 1):
            a, b, c = pts[0], pts[k], pts[k + 1]
            x0, y0 = np.floor(np.minimum(np.minimum(a, b), c)).astype(int) - 1
            x1, y1 = np.ceil(np.maximum(np.maximum(a, b), c)).astype(int) + 1
            x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, w - 1), min(y1, h - 1)
            if x1 < x0 or y1 < y0:
                continue
            gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
            den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
            if abs(den) < 1e-12:
                continue
            l1 = ((b[1] - c[1]) * (gx - c[0]) + (c[0] - b[0]) * (gy - c[1])) / den
            l2 = ((c[1] - a[1]) * (gx - c[0]) + (a[0] - c[0]) * (gy - c[1])) / den
            inside = (l1 >= -0.05) & (l2 >= -0.05) & (1 - l1 - l2 >= -0.05)
            mask[y0:y1 + 1, x0:x1 + 1] |= inside
    return mask


def make_glow_map(obj, head_faces):
    """Emission texture: the base colour on the head's red eye-slit texels, black elsewhere."""
    mat = obj.data.materials[0]
    mat.name = "MantisShell"
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    tex.image.name = "MantisShell"
    px, w, h = texture_pixels(obj)
    rgb = px[:, :, :3]
    hue, sat, val = hsv(rgb)
    red = ((hue > EYE_HUE[0]) | (hue < EYE_HUE[1])) & (sat > EYE_MIN_SAT) & (val > EYE_MIN_VAL)
    sel = red & raster_uv(obj, head_faces, (w, h))
    mask = sel * np.clip((sat - EYE_MIN_SAT) / (1 - EYE_MIN_SAT), 0, 1) ** 0.5
    out = np.zeros_like(px)
    out[:, :, :3] = rgb * mask[:, :, None]
    out[:, :, 3] = 1.0
    img = bpy.data.images.new("MantisGlow", w, h)
    img.pixels = out.ravel().tolist()
    img.pack()
    et = nt.nodes.new("ShaderNodeTexImage")
    et.image = img
    nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    print("MANTIS eye glow texels: %d (red anywhere: %d)" % (int(sel.sum()), int(red.sum())))


# --- split ----------------------------------------------------------------------------------------

def split(src, parts, pivots, parents):
    """One object per part, origin on its pivot; children located from the pivots (relative to the
    parent's pivot), not via matrix_world. Leg<i>_Foot are empties."""
    objs = {}
    for name, faces in parts.items():
        keep = set(int(f) for f in faces)
        me = src.data.copy()
        me.name = name
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bm.to_mesh(me)
        bm.free()
        me.transform(Matrix.Translation(-pivots[name]))
        o = bpy.data.objects.new(name, me)
        bpy.context.scene.collection.objects.link(o)
        o.location = pivots[name]
        objs[name] = o
    for name in pivots:
        if name not in objs:
            e = bpy.data.objects.new(name, None)
            e.empty_display_size = 0.1
            bpy.context.scene.collection.objects.link(e)
            objs[name] = e
    for name, par in parents.items():
        objs[name].parent = objs[par]
        objs[name].location = pivots[name] - pivots[par]
    objs["Body"].location = pivots["Body"]
    bpy.data.objects.remove(src)
    return objs


def main():
    a = lib.args()
    src = a.get("src", "assets/models/creatures/source/spire_mantis_trellis.glb")
    lib.reset()
    obj = load_source(src)
    orient(obj)
    drop_dark_faces(obj)
    decimate(obj)
    for p in obj.data.polygons:
        p.use_smooth = True
    fc = face_centres(obj)
    parts, pivots, parents, head = classify(fc)
    make_glow_map(obj, head)
    xf = to_metres()
    obj.data.transform(xf)
    pivots = {k: xf @ Vector(tuple(float(c) for c in v)) for k, v in pivots.items()}
    pivots["Body"] = Vector((0, 0, 0))
    objs = split(obj, parts, pivots, parents)
    meshes = [o for o in objs.values() if o.type == "MESH"]
    tris = sum(len(p.vertices) - 2 for o in meshes for p in o.data.polygons)
    print("MANTIS triangles with overlap: %d parts: %s" % (tris, ", ".join(sorted(objs))))
    if a["out"]:
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_yup=True,
                                  export_animations=False)
        print("EXPORTED:", a["out"])
    if a["renders"]:
        render(a["renders"], objs, a.get("debug", "") == "1")


def debug_colours(objs):
    """Each part in a flat colour (checks the cuts)."""
    rng = np.random.default_rng(5)
    for name, o in objs.items():
        if o.type != "MESH":
            continue
        m = bpy.data.materials.new("dbg_" + name)
        m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*rng.uniform(0.1, 1.0, 3), 1.0)
        o.data.materials.clear()
        o.data.materials.append(m)


def pose(objs, amount):
    """Scythes raised and blades opened, a diagonal leg pair swung with bent knees, head turned."""
    for name, o in objs.items():
        o.rotation_mode = "XYZ"
        if name.startswith("Arm") and not name.endswith("_Blade"):
            o.rotation_euler = (POSE_ARM * amount, 0, 0)
        elif name.endswith("_Blade"):
            o.rotation_euler = (POSE_BLADE * amount, 0, 0)
        elif name.startswith("Leg") and name[3:].isdigit():
            i = int(name[3:])
            o.rotation_euler = ((POSE_LEG if i in (0, 3) else -POSE_LEG) * amount, 0, 0)
        elif name.endswith("_Lower"):
            o.rotation_euler = (0, POSE_KNEE * amount * (1 if int(name[3]) % 2 else -1), 0)
        elif name == "Head":
            o.rotation_euler = (0, 0, 0.3 * amount)
        elif name == "Abdomen":
            o.rotation_euler = (0.12 * amount, 0, 0)


def render(out_dir, objs, debug):
    os.makedirs(out_dir, exist_ok=True)
    if debug:
        debug_colours(objs)
    lib.setup_render(1000, 700, samples=16)
    lib.world((0.4, 0.42, 0.48), 0.8)
    lib.light("SUN", (5, 6, 10), 3.0, (1.0, 0.92, 0.85))
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, -HOVER))
    tag = "_debug" if debug else ""
    views = {"front": (3.5, 7.5, 1.2), "side": (8.0, 0.5, 0.3), "back": (-4.0, -7.0, 2.5)}
    for state in ("rest", "posed"):
        pose(objs, 1.0 if state == "posed" else 0.0)
        for view, loc in views.items():
            for c in [o for o in bpy.context.scene.objects if o.type == "CAMERA"]:
                bpy.data.objects.remove(c)
            lib.camera(loc, (0, 0, -0.3), lens=40)
            lib.render(os.path.join(out_dir, "mantis_%s_%s%s.png" % (state, view, tag)))


main()
