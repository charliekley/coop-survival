"""Turns the generated stalker mesh into the game model: orients and scales it, adds a glow map for the
cyan spines and builds a skeleton whose legs are found from the mesh itself.

The source mesh (assets/models/creatures/source/stalker_trellis.glb) was generated with TRELLIS from
docs/concept/17_stalker_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/stalker_rig.py -- --src assets/models/creatures/source/stalker_trellis.glb \
        --out assets/models/creatures/stalker.glb [--renders DIR]

Output: one skinned mesh "Body" (material "StalkerSkin": base colour + emission texture) on an armature
"Rig" with bones Spine0..2, Neck, Head, Tail0..N and per leg Leg<i>_Upper / Leg<i>_Lower. Legs are
numbered front to back; a leg's side is the sign of its foot's x. Blender +Y = front, feet at FOOT_Z.
"""

import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

FOOT_Z = -0.8            # matches the creature's hover height in data/creatures/stalker.tres
HEIGHT = 1.85            # feet to top of the spines, metres
FOOT_BAND = 0.07         # fraction of the height counted as "foot" when looking for legs
FOOT_CELL = 0.025        # XY grid (fraction of length) for grouping foot vertices into legs
MIN_FOOT_VERTS = 12
LEG_TRACK_STEPS = 8      # slices used to follow a leg from the foot up to the body
LEG_TRACK_RADIUS = 0.09  # fraction of the length
FOOT_MERGE = 0.12        # feet closer than this (fraction of length) are one limb (a claw beside a foot)
TAIL_BONES = 4
GLOW_HUE = (0.42, 0.58)  # cyan, as hue 0..1
GLOW_MIN_SAT = 0.35
GLOW_MIN_VAL = 0.35


def load_source(path):
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    # Unparent (the importer adds a "world" empty) keeping the transform, then apply it.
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


def orient_and_scale(obj):
    """Head to +Y, feet on FOOT_Z, centred in x/y on the torso, HEIGHT tall."""
    v = verts_np(obj)
    size = v.max(0) - v.min(0)
    # The long horizontal axis is the body; the head end is the one with more mass up high.
    m = Matrix.Identity(4)
    if size[0] > size[1]:
        m = Matrix.Rotation(math.radians(90), 4, "Z") @ m
    obj.data.transform(m)
    v = verts_np(obj)
    hi = v[v[:, 2] > np.percentile(v[:, 2], 70)]
    lo_y, hi_y = v[:, 1].min(), v[:, 1].max()
    # The tail is thin and low-mass; the head/shoulders hold the tall spines. Head = side whose high
    # vertices sit closer to it.
    if hi[:, 1].mean() < (lo_y + hi_y) / 2:
        obj.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
    v = verts_np(obj)
    s = HEIGHT / (v[:, 2].max() - v[:, 2].min())
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)))
    v = verts_np(obj)
    torso = v[v[:, 2] > np.percentile(v[:, 2], 40)]
    off = Vector((-(v[:, 0].max() + v[:, 0].min()) / 2, -float(np.median(torso[:, 1])), FOOT_Z - v[:, 2].min()))
    obj.data.transform(Matrix.Translation(off))
    obj.data.update()
    return s


def find_legs(v):
    """Groups the lowest vertices into feet, then follows each leg up to the body.
    Returns [(hip, knee, foot)] front to back."""
    z0, z1 = v[:, 2].min(), v[:, 2].max()
    length = v[:, 1].max() - v[:, 1].min()
    low = v[v[:, 2] < z0 + (z1 - z0) * FOOT_BAND]
    cell = FOOT_CELL * length
    keys = {}
    for i, p in enumerate(low):
        keys.setdefault((int(p[0] // cell), int(p[1] // cell)), []).append(i)
    seen, clusters = set(), []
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
                    n = (c[0] + dx, c[1] + dy)
                    if n in keys and n not in seen:
                        seen.add(n)
                        stack.append(n)
        if len(members) >= MIN_FOOT_VERTS:
            clusters.append(low[members])
    belly = float(np.percentile(v[:, 2], 45))
    radius = LEG_TRACK_RADIUS * length
    legs = []
    for c in clusters:
        foot = c.mean(0)
        foot[2] = z0 + 0.02
        cur = foot.copy()
        track = [foot.copy()]
        for step in range(1, LEG_TRACK_STEPS + 1):
            z = z0 + (belly - z0) * step / LEG_TRACK_STEPS
            band = v[np.abs(v[:, 2] - z) < (belly - z0) / LEG_TRACK_STEPS * 0.6]
            near = band[np.hypot(band[:, 0] - cur[0], band[:, 1] - cur[1]) < radius]
            if len(near) < 4:
                break
            cur = near.mean(0)
            cur[2] = z
            track.append(cur.copy())
        legs.append([Vector(track[-1]), Vector(track[len(track) // 2]), Vector(foot), len(c)])
    # A raised claw right beside a foot is the same limb, so merge them.
    merged = []
    for leg in sorted(legs, key=lambda leg: -leg[3]):
        same = next((m for m in merged if (m[2] - leg[2]).length < FOOT_MERGE * length), None)
        if same is None:
            merged.append(leg)
        else:
            k = leg[3] / (leg[3] + same[3])
            same[1] = same[1].lerp(leg[1], k)
            same[2] = same[2].lerp(leg[2], k)
            same[3] += leg[3]
    legs = [(m[0], m[1], m[2]) for m in merged]
    legs.sort(key=lambda leg: -leg[2].y)
    return legs, belly


def centre_line(v, y_from, y_to, count, z_min):
    """Centroids of the vertices above z_min in `count` slices from y_from to y_to."""
    pts = []
    for i in range(count + 1):
        y = y_from + (y_to - y_from) * i / count
        half = abs(y_to - y_from) / count * 0.6
        sl = v[(np.abs(v[:, 1] - y) < half) & (v[:, 2] > z_min)]
        if len(sl) == 0:
            pts.append(Vector((0, y, pts[-1].z if pts else 0)))
        else:
            pts.append(Vector((0.0, y, float(sl[:, 2].mean()))))
    return pts


def build_rig(body, legs, belly):
    v = verts_np(body)
    y_min, y_max = v[:, 1].min(), v[:, 1].max()
    leg_ys = [leg[0].y for leg in legs]
    shoulder = max(leg_ys) if legs else y_max * 0.4
    hips = min(leg_ys) if legs else y_min * 0.4
    tail_base = hips - (shoulder - hips) * 0.2
    spine = centre_line(v, tail_base, shoulder, 3, belly)
    neck = centre_line(v, shoulder, y_max, 2, belly)
    tail = centre_line(v, tail_base, y_min, TAIL_BONES, FOOT_Z + 0.2)

    arm = bpy.data.armatures.new("Rig")
    rig = bpy.data.objects.new("Rig", arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones

    def bone(name, head, tail_pt, parent=None, connect=False):
        b = eb.new(name)
        b.head, b.tail = head, tail_pt
        b.roll = 0.0
        if parent is not None:
            b.parent = eb[parent]
            b.use_connect = connect
        return name

    names = {"spine": [], "tail": [], "legs": []}
    prev = None
    for i in range(3):
        prev = bone("Spine%d" % i, spine[i], spine[i + 1], prev, prev is not None)
        names["spine"].append(prev)
    bone("Neck", neck[0], neck[1], prev, True)
    bone("Head", neck[1], neck[2], "Neck", True)
    prev = "Spine0"
    for i in range(TAIL_BONES):
        prev = bone("Tail%d" % i, tail[i], tail[i + 1], prev, i > 0)
        names["tail"].append(prev)
    for i, (hip, knee, foot) in enumerate(legs):
        # Attach each leg to the spine bone nearest its hip.
        parent = min(names["spine"], key=lambda n: (eb[n].head - hip).length)
        up = bone("Leg%d_Upper" % i, hip, knee, parent)
        lo = bone("Leg%d_Lower" % i, knee, foot, up, True)
        names["legs"].append((up, lo))
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig, names


def seg_dist(p, a, b):
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-9), 0.0, 1.0)
    return np.linalg.norm(p - (a + np.outer(t, ab)), axis=1)


def skin(body, rig, names, legs, belly):
    """Inverse-distance weights. Leg bones only reach vertices below their hip (plus a blend band) and
    near that leg, so neighbouring legs and the belly don't drag along."""
    v = verts_np(body)
    bones = rig.data.bones
    all_names = [b.name for b in bones]
    d = np.zeros((len(v), len(all_names)))
    blend = (belly - FOOT_Z) * 0.18
    for j, n in enumerate(all_names):
        b = bones[n]
        a, t = np.array(b.head_local), np.array(b.tail_local)
        d[:, j] = seg_dist(v, a, t)
        if n.startswith("Leg"):
            hip = np.array(bones[n.split("_")[0] + "_Upper"].head_local)
            above = v[:, 2] - hip[2]
            d[:, j] += np.clip(above, 0.0, None) * 3.0  # fades out above the hip
            d[above > blend, j] = np.inf
        else:
            # The body bones don't reach down the legs.
            d[(v[:, 2] < belly - blend) & np.isfinite(d[:, j]), j] *= 4.0
    w = 1.0 / np.maximum(d, 1e-4) ** 4
    w[~np.isfinite(d)] = 0.0
    top = np.argsort(-w, axis=1)[:, :3]
    for n in all_names:
        body.vertex_groups.new(name=n)
    for i in range(len(v)):
        ws = w[i, top[i]]
        total = ws.sum()
        if total <= 0:
            continue
        for j, wt in zip(top[i], ws / total):
            if wt > 0.01:
                body.vertex_groups[all_names[j]].add([i], float(wt), "REPLACE")
    mod = body.modifiers.new("Rig", "ARMATURE")
    mod.object = rig
    body.parent = rig


def make_glow_map(body):
    """Emission texture: the base colour where it is cyan, black elsewhere."""
    mat = body.data.materials[0]
    mat.name = "StalkerSkin"
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    src = tex.image
    w, h = src.size
    px = np.array(src.pixels[:]).reshape(h, w, 4)
    rgb = px[:, :, :3]
    mx, mn = rgb.max(2), rgb.min(2)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    hue = np.zeros_like(mx)
    span = np.maximum(mx - mn, 1e-6)
    hue = np.where(mx == r, ((g - b) / span) % 6, hue)
    hue = np.where(mx == g, (b - r) / span + 2, hue)
    hue = np.where(mx == b, (r - g) / span + 4, hue)
    hue = hue / 6.0
    mask = ((hue > GLOW_HUE[0]) & (hue < GLOW_HUE[1]) & (sat > GLOW_MIN_SAT) & (mx > GLOW_MIN_VAL)).astype(float)
    mask *= np.clip((mx - GLOW_MIN_VAL) / (1 - GLOW_MIN_VAL), 0, 1) ** 0.5
    out = np.zeros_like(px)
    out[:, :, :3] = rgb * mask[:, :, None]
    out[:, :, 3] = 1.0
    img = bpy.data.images.new("StalkerGlow", w, h)
    img.pixels = out.ravel().tolist()
    img.pack()
    et = nt.nodes.new("ShaderNodeTexImage")
    et.image = img
    nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    print("STALKER glow texels: %d" % int((mask > 0).sum()))


def main():
    a = lib.args()
    src = a.get("src", "assets/models/creatures/source/stalker_trellis.glb")
    lib.reset()
    body = load_source(src)
    orient_and_scale(body)
    v = verts_np(body)
    legs, belly = find_legs(v)
    print("STALKER legs: %d" % len(legs))
    for i, (hip, knee, foot) in enumerate(legs):
        print("  leg %d hip %s foot %s" % (i, tuple(round(x, 2) for x in hip), tuple(round(x, 2) for x in foot)))
    rig, names = build_rig(body, legs, belly)
    skin(body, rig, names, legs, belly)
    make_glow_map(body)
    bpy.ops.object.shade_smooth()
    if a["out"]:
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_skins=True,
                                  export_animations=False, export_yup=True)
    if a["renders"]:
        render(a["renders"], rig, names)


def render(out_dir, rig, names):
    os.makedirs(out_dir, exist_ok=True)
    lib.setup_render(1200, 700, samples=48)
    lib.world((0.4, 0.42, 0.48), 0.8)
    lib.light("SUN", (5, 8, 10), 3.0, (1.0, 0.92, 0.85))
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, FOOT_Z))
    lib.camera((4.2, 3.6, 1.2), (0, 0, -0.1), lens=40)
    lib.render(os.path.join(out_dir, "stalker_rest.png"))
    # Posed: swing alternate legs and curl the tail, to check the weights.
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    for i, (up, lo) in enumerate(names["legs"]):
        pb = rig.pose.bones[up]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0.35 if i % 2 else -0.35, 0, 0)
        rig.pose.bones[lo].rotation_mode = "XYZ"
        rig.pose.bones[lo].rotation_euler = (0.4 if i % 2 else 0.0, 0, 0)
    for n in names["tail"]:
        rig.pose.bones[n].rotation_mode = "XYZ"
        rig.pose.bones[n].rotation_euler = (0, 0, 0.15)
    rig.pose.bones["Head"].rotation_mode = "XYZ"
    rig.pose.bones["Head"].rotation_euler = (-0.4, 0, 0)
    bpy.ops.object.mode_set(mode="OBJECT")
    lib.render(os.path.join(out_dir, "stalker_posed.png"))


main()
