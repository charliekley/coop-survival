"""Turns the generated spacesuit mesh into the player avatar: orients and scales it, skins it to a
simple humanoid skeleton and bakes the accent/visor mask the game recolours live.

The source mesh (assets/models/player/source/suit_trellis.glb) was generated with TRELLIS from
docs/concept/26_suit_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/suit_rig.py -- --src assets/models/player/source/suit_trellis.glb \
        --out assets/models/player/suit.glb --mask assets/models/player/suit_mask.png [--renders DIR]

Output: one skinned mesh "Suit" (its TRELLIS texture as base colour) on an armature "Rig" with bones
Hips, Spine, Chest, Neck, Head, Shoulder_L/R, UpperArm_L/R, LowerArm_L/R, Hand_L/R, UpperLeg_L/R,
LowerLeg_L/R, Foot_L/R and a non-deforming Grip_R in the right palm (held items attach there).
Blender +Y = front (Godot -Z), feet on z = 0, HEIGHT tall, right side = +X. The suit keeps its A-pose
rest; game/player/astronaut_model.gd lowers the arms at runtime.

The mask PNG (same UVs as the base colour): red = orange accent bands (hue-selected, soft edged),
green = the tinted visor. AstronautModel's shader swaps the accent hue for the player's suit colour.
"""

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

HEIGHT = 1.85            # boots to helmet top, metres (player eye height 1.6 sits at the visor)
MAX_TRIS = 8000
# Joint heights as fractions of HEIGHT, read off this mesh (crotch ~0.44, shoulders ~0.73).
Z_HIPS = 0.48
Z_SPINE = 0.55
Z_CHEST = 0.62
Z_NECK = 0.75
Z_HEAD = 0.81
Z_HIP_JOINT = 0.465
Z_KNEE = 0.26
Z_ANKLE = 0.06
Z_TOE = 0.02
Z_SHOULDER = 0.735
SHOULDER_X = 0.205       # metres from the centre line to the shoulder joint
CLAVICLE_X = 0.06
LEG_MAX_X = 0.3
SPINE_Y = 0.02           # torso centre line in front/back (the backpack sits behind it)
HAND_LENGTH = 0.15       # wrist to fingertips
ELBOW_AT = 0.5           # along shoulder -> wrist
SLAB = 0.03              # half-thickness of the slices used to centre bones in the mesh
# Regions pinned to one bone after automatic weights: the backpack rides the chest, the helmet the head.
BACKPACK_Y = -0.13
BACKPACK_Z = (0.56, 0.9)
HELMET_Z = 0.835
MAX_INFLUENCES = 4
# Accent (orange) and visor (dark red-brown) colour ranges, hue 0..1.
ACCENT_HUE = (0.025, 0.115)
ACCENT_MIN_SAT = 0.38
ACCENT_MIN_VAL = 0.2
ACCENT_SOFT = 0.08       # saturation/value ramp width for soft mask edges
VISOR_HUE_MAX = 0.05
VISOR_MIN_SAT = 0.3
VISOR_MAX_VAL = 0.34
VISOR_REGION_Z = 0.8     # the visor is only looked for on faces above this (fraction of HEIGHT), in front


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
    body.name = "Suit"
    return body


def verts_np(obj):
    co = np.zeros(len(obj.data.vertices) * 3)
    obj.data.vertices.foreach_get("co", co)
    return co.reshape(-1, 3)


def texture_image(obj):
    mat = obj.data.materials[0]
    return next(n for n in mat.node_tree.nodes if n.type == "TEX_IMAGE").image


def hsv_np(rgb):
    mx, mn = rgb.max(-1), rgb.min(-1)
    span = np.maximum(mx - mn, 1e-6)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    hue = np.where(mx == r, ((g - b) / span) % 6, np.where(mx == g, (b - r) / span + 2, (r - g) / span + 4)) / 6.0
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    return hue, sat, mx


def vertex_colors(obj):
    """Mean texture colour per vertex (sampled at its loops' UVs)."""
    me = obj.data
    img = texture_image(obj)
    w, h = img.size
    px = np.array(img.pixels[:]).reshape(h, w, 4)
    uv = np.zeros(len(me.loops) * 2)
    me.uv_layers.active.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    vi = np.zeros(len(me.loops), dtype=int)
    me.loops.foreach_get("vertex_index", vi)
    xs = np.clip((uv[:, 0] * w).astype(int), 0, w - 1)
    ys = np.clip((uv[:, 1] * h).astype(int), 0, h - 1)
    out = np.zeros((len(me.vertices), 3))
    cnt = np.zeros(len(me.vertices))
    np.add.at(out, vi, px[ys, xs, :3])
    np.add.at(cnt, vi, 1)
    return out / np.maximum(cnt, 1)[:, None]


def visor_mask(rgb):
    hue, sat, val = hsv_np(rgb)
    return ((hue < VISOR_HUE_MAX) | (hue > 1.0 - VISOR_HUE_MAX)) & (sat > VISOR_MIN_SAT) & (val < VISOR_MAX_VAL)


def orient_and_scale(obj):
    """Visor to +Y, boots on z = 0, HEIGHT tall, centred on the legs."""
    v = verts_np(obj)
    top = v[:, 2] > np.percentile(v[:, 2], 75)
    vis = visor_mask(vertex_colors(obj)) & top
    if vis.sum() > 0 and v[vis, 1].mean() < np.median(v[:, 1]):
        obj.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
    v = verts_np(obj)
    s = HEIGHT / (v[:, 2].max() - v[:, 2].min())
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)))
    v = verts_np(obj)
    legs = v[v[:, 2] < v[:, 2].min() + HEIGHT * Z_HIP_JOINT]
    off = Vector((-(legs[:, 0].max() + legs[:, 0].min()) / 2, -float(np.median(legs[:, 1])), -v[:, 2].min()))
    obj.data.transform(Matrix.Translation(off))
    obj.data.update()


def decimate(obj):
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris > MAX_TRIS:
        mod = obj.modifiers.new("dec", "DECIMATE")
        mod.ratio = MAX_TRIS / tris
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def slab_centre(v, point, axis, fallback):
    """Centroid of the vertices within SLAB of the plane through `point` normal to `axis`, near `point`."""
    d = (v - point) @ axis
    near = v[(np.abs(d) < SLAB) & (np.linalg.norm(v - point, axis=1) < 0.16)]
    return Vector(near.mean(0)) if len(near) >= 4 else fallback


def joints(v):
    j = {}
    z = lambda f: HEIGHT * f  # noqa: E731
    for name, f in (("hips", Z_HIPS), ("spine", Z_SPINE), ("chest", Z_CHEST), ("neck", Z_NECK), ("head", Z_HEAD)):
        j[name] = Vector((0.0, SPINE_Y, z(f)))
    j["top"] = Vector((0.0, SPINE_Y, HEIGHT))
    for side, sx in (("R", 1.0), ("L", -1.0)):
        sv = v[v[:, 0] * sx > 0]
        for name, f in (("hip", Z_HIP_JOINT), ("knee", Z_KNEE), ("ankle", Z_ANKLE)):
            # Inside the shoulders only: the A-posed hands hang beside the hips.
            band = sv[(np.abs(sv[:, 2] - z(f)) < SLAB) & (np.abs(sv[:, 0]) > 0.02) & (np.abs(sv[:, 0]) < LEG_MAX_X)]
            j[name + side] = Vector((float(band[:, 0].mean()), float(np.median(band[:, 1])), z(f)))
        foot = sv[sv[:, 2] < z(Z_ANKLE)]
        j["toe" + side] = Vector((j["ankle" + side].x, float(foot[:, 1].max()) - 0.03, z(Z_TOE)))
        # Arm: from the shoulder to the farthest point out (the fingertips of the A-posed hand).
        sh = Vector((sx * SHOULDER_X, SPINE_Y, z(Z_SHOULDER)))
        tip = Vector(sv[np.argmax(np.abs(sv[:, 0]))])
        arm = (tip - sh).normalized()
        wrist = tip - arm * HAND_LENGTH
        axis = np.array(arm)
        wrist = slab_centre(v, np.array(wrist), axis, wrist)
        elbow = sh.lerp(wrist, ELBOW_AT)
        elbow = slab_centre(v, np.array(elbow), axis, elbow)
        hand = sv[np.abs(sv[:, 0]) > np.abs(tip.x) - HAND_LENGTH * 0.6]
        j["clav" + side] = Vector((sx * CLAVICLE_X, SPINE_Y, z(Z_SHOULDER)))
        j["shoulder" + side] = sh
        j["elbow" + side] = elbow
        j["wrist" + side] = wrist
        j["tip" + side] = tip
        j["palm" + side] = Vector(hand.mean(0))
    return j


def build_rig(j):
    arm = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones

    def bone(name, head, tail, parent=None, connect=False, deform=True):
        b = eb.new(name)
        b.head, b.tail = head, tail
        b.roll = 0.0
        b.use_deform = deform
        if parent is not None:
            b.parent = eb[parent]
            b.use_connect = connect
        return b

    bone("Hips", j["hips"], j["spine"])
    bone("Spine", j["spine"], j["chest"], "Hips", True)
    bone("Chest", j["chest"], j["neck"], "Spine", True)
    bone("Neck", j["neck"], j["head"], "Chest", True)
    bone("Head", j["head"], j["top"], "Neck", True)
    for s in ("L", "R"):
        bone("Shoulder_" + s, j["clav" + s], j["shoulder" + s], "Chest")
        bone("UpperArm_" + s, j["shoulder" + s], j["elbow" + s], "Shoulder_" + s, True)
        bone("LowerArm_" + s, j["elbow" + s], j["wrist" + s], "UpperArm_" + s, True)
        bone("Hand_" + s, j["wrist" + s], j["tip" + s], "LowerArm_" + s, True)
        bone("UpperLeg_" + s, j["hip" + s], j["knee" + s], "Hips")
        bone("LowerLeg_" + s, j["knee" + s], j["ankle" + s], "UpperLeg_" + s, True)
        bone("Foot_" + s, j["ankle" + s], j["toe" + s], "LowerLeg_" + s, True)
    hand_dir = (j["tipR"] - j["wristR"]).normalized()
    bone("Grip_R", j["palmR"], j["palmR"] + hand_dir * 0.05, "Hand_R", deform=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def skin(body, rig):
    """Automatic (bone heat) weights, then: pin backpack and helmet, fill any vertex heat missed with
    its nearest bone, keep the strongest MAX_INFLUENCES and normalise."""
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    v = verts_np(body)
    bones = [b for b in rig.data.bones if b.use_deform]
    names = [b.name for b in bones]
    for n in names:
        if n not in body.vertex_groups:
            body.vertex_groups.new(name=n)
    gidx = {body.vertex_groups[n].index: n for n in names}
    w = np.zeros((len(v), len(names)))
    col = {n: i for i, n in enumerate(names)}
    for vert in body.data.vertices:
        for g in vert.groups:
            if g.group in gidx:
                w[vert.index, col[gidx[g.group]]] = g.weight
    pin = np.zeros(len(v), dtype=int) - 1
    backpack = (v[:, 1] < BACKPACK_Y) & (v[:, 2] > HEIGHT * BACKPACK_Z[0]) & (v[:, 2] < HEIGHT * BACKPACK_Z[1]) \
        & (np.abs(v[:, 0]) < SHOULDER_X)
    pin[backpack] = col["Chest"]
    pin[v[:, 2] > HEIGHT * HELMET_Z] = col["Head"]
    for i in np.where(pin >= 0)[0]:
        w[i] = 0.0
        w[i, pin[i]] = 1.0
    empty = w.sum(1) < 1e-4
    if empty.any():
        segs = [(np.array(b.head_local), np.array(b.tail_local)) for b in bones]
        d = np.stack([seg_dist(v[empty], a, t) for a, t in segs], 1)
        w[np.where(empty)[0], d.argmin(1)] = 1.0
    print("SUIT unweighted verts filled: %d, pinned: %d" % (int(empty.sum()), int((pin >= 0).sum())))
    order = np.argsort(-w, axis=1)
    w[np.arange(len(v))[:, None], order[:, MAX_INFLUENCES:]] = 0.0
    w /= np.maximum(w.sum(1, keepdims=True), 1e-9)
    for n in names:
        body.vertex_groups[n].remove(range(len(v)))
    for i in range(len(v)):
        for c in np.nonzero(w[i] > 0.005)[0]:
            body.vertex_groups[names[c]].add([i], float(w[i, c]), "REPLACE")


def seg_dist(p, a, b):
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-9), 0.0, 1.0)
    return np.linalg.norm(p - (a + np.outer(t, ab)), axis=1)


def helmet_front_texels(body, w, h):
    """Texels covered by the faces of the front of the helmet (where the visor can be)."""
    me = body.data
    uv = me.uv_layers.active.data
    region = np.zeros((h, w), dtype=bool)
    for poly in me.polygons:
        if poly.center.z < HEIGHT * VISOR_REGION_Z or poly.center.y < 0.0:
            continue
        pts = np.array([uv[li].uv[:] for li in poly.loop_indices]) * (w, h)
        for k in range(1, len(pts) - 1):
            tri = np.array([pts[0], pts[k], pts[k + 1]])
            x0, y0 = np.floor(tri.min(0)).astype(int) - 1
            x1, y1 = np.ceil(tri.max(0)).astype(int) + 1
            xs, ys = np.meshgrid(np.arange(max(x0, 0), min(x1, w)), np.arange(max(y0, 0), min(y1, h)))
            p = np.stack([xs + 0.5, ys + 0.5], -1)
            a, b, c = tri
            d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
            if abs(d) < 1e-9:
                continue
            l1 = ((b[1] - c[1]) * (p[..., 0] - c[0]) + (c[0] - b[0]) * (p[..., 1] - c[1])) / d
            l2 = ((c[1] - a[1]) * (p[..., 0] - c[0]) + (a[0] - c[0]) * (p[..., 1] - c[1])) / d
            inside = (l1 >= -0.02) & (l2 >= -0.02) & (1 - l1 - l2 >= -0.02)
            region[ys[inside], xs[inside]] = True
    return region


def bake_mask(body, path):
    """R = accent, G = visor, from the base colour's hue (soft edges), saved next to the model."""
    src = texture_image(body)
    w, h = src.size
    px = np.array(src.pixels[:]).reshape(h, w, 4)
    hue, sat, val = hsv_np(px[:, :, :3])
    helmet = helmet_front_texels(body, w, h)
    visor_px = visor_mask(px[:, :, :3]) & helmet
    in_hue = (hue > ACCENT_HUE[0]) & (hue < ACCENT_HUE[1]) & ~visor_px
    accent = in_hue * np.clip((sat - ACCENT_MIN_SAT) / ACCENT_SOFT + 0.5, 0, 1) \
        * np.clip((val - ACCENT_MIN_VAL) / ACCENT_SOFT + 0.5, 0, 1)
    accent = blur3(accent)
    visor = blur3(visor_px.astype(float))
    out = np.zeros_like(px)
    out[:, :, 0] = accent
    out[:, :, 1] = visor
    out[:, :, 3] = 1.0
    img = bpy.data.images.new("SuitMask", w, h)
    img.colorspace_settings.name = "Non-Color"
    img.pixels = out.ravel().tolist()
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    img.filepath_raw = os.path.abspath(path)
    img.file_format = "PNG"
    img.save()
    print("SUIT accent texels: %d, visor texels: %d" % (int((accent > 0.5).sum()), int((visor > 0.5).sum())))


def blur3(a):
    p = np.pad(a, 1, mode="edge")
    return sum(p[1 + dy:p.shape[0] - 1 + dy, 1 + dx:p.shape[1] - 1 + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1)) / 9.0


def fix_material(body):
    mat = body.data.materials[0]
    mat.name = "SuitSkin"
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for key in ("Metallic", "Roughness"):
        for link in list(bsdf.inputs[key].links):
            mat.node_tree.links.remove(link)
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.7


def main():
    a = lib.args()
    src = a.get("src", "assets/models/player/source/suit_trellis.glb")
    lib.reset()
    body = load_source(src)
    orient_and_scale(body)
    tris = decimate(body)
    v = verts_np(body)
    print("SUIT tris %d, size %s" % (tris, tuple(round(float(x), 3) for x in v.max(0) - v.min(0))))
    j = joints(v)
    for k in sorted(j):
        print("  %-10s %s" % (k, tuple(round(x, 3) for x in j[k])))
    fix_material(body)
    rig = build_rig(j)
    skin(body, rig)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.shade_smooth()
    if a.get("mask"):
        bake_mask(body, a["mask"])
    if a["out"]:
        os.makedirs(os.path.dirname(os.path.abspath(a["out"])), exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_skins=True,
                                  export_animations=False, export_yup=True)
    if a["renders"]:
        render(a["renders"], rig)


def pose(rig, rotations):
    for pb in rig.pose.bones:
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0, 0, 0)
    for name, rot in rotations.items():
        rig.pose.bones[name].rotation_euler = rot
    bpy.context.view_layer.update()


def render(out_dir, rig):
    os.makedirs(out_dir, exist_ok=True)
    lib.setup_render(900, 900, samples=32)
    lib.world((0.45, 0.47, 0.52), 0.9)
    lib.light("SUN", (4, 6, 9), 3.0, (1.0, 0.95, 0.9))
    bpy.ops.mesh.primitive_plane_add(size=20, location=(0, 0, 0))
    cam = lib.camera((2.2, 4.2, 1.3), (0, 0, 0.92), lens=45)
    lib.render(os.path.join(out_dir, "suit_rest.png"))
    # Arms lowered and swinging, one leg forward with the knee bent, head turned: checks the weights.
    pose(rig, {
        "UpperArm_R": (0.9, 0, 0.5), "UpperArm_L": (-0.4, 0, -0.5), "LowerArm_R": (0.3, 0, 0),
        "UpperLeg_R": (0.5, 0, 0), "LowerLeg_R": (-0.6, 0, 0), "UpperLeg_L": (-0.4, 0, 0),
        "Head": (0.3, 0, 0.3), "Chest": (0.1, 0, 0),
    })
    lib.render(os.path.join(out_dir, "suit_posed.png"))
    cam.location = (3.6, -0.6, 1.2)
    cam.rotation_euler = (Vector((0, 0, 0.92)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    lib.render(os.path.join(out_dir, "suit_posed_side.png"))


main()
