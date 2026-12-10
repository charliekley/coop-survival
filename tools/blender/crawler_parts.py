"""Turns the generated wreck crawler mesh into the game model: orients and scales it, decimates it for
integrated graphics, bakes a glow map for the orange heat vents and splits the faces into the parts
that game/creatures/shapes/crawler_shape.gd animates. The legs are found from the mesh itself.

The source mesh (assets/models/creatures/source/wreck_crawler_trellis.glb) was generated with TRELLIS
from docs/concept/21_wreck_crawler_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/crawler_parts.py -- \
        --src assets/models/creatures/source/wreck_crawler_trellis.glb \
        --out assets/models/creatures/wreck_crawler.glb [--renders DIR]

Output (Blender +Y = front, +Z = up, feet on z = -HOVER, origin = body centre), one textured material
"CrawlerShell" (base colour + emission texture) shared by every part:
- Body: carapace, head, vents, the short limbs tucked under the belly.
- Claw0/Claw1 (children of Body, pivot where the palp leaves the head): the small front palps.
- Leg0..N (pivot at the hip, on the body's side) each with a child Leg<i>_Lower (pivot at the knee),
  numbered front to back, left before right in a pair; a leg's side is the sign of its x.
Every cut keeps a band of faces on both sides (OVERLAP) so a rotating part never opens a gap.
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

HOVER = 0.4               # params.hover in data/creatures/wreck_crawler.tres: feet at z = -HOVER
HEAD_YAW = math.pi        # the TRELLIS mesh faces Blender -Y; turn it to face +Y
TARGET_TRIS = 4700        # after decimation; the overlap bands add a few hundred (game budget: 6000)
BODY_CORE = 0.12          # fraction of the width either side of the centre line that is all body
LEG_X = 0.215             # fraction of the width from the centre line: the hip cut plane
LEG_CELL = 0.035          # metres: voxel size for grouping leg faces into limbs
LEG_ATTACH = 0.1          # metres: a small piece this close to a leg is part of it (decimation gaps)
LEG_PAIR_DY = 0.15        # metres: hips closer than this along y are a left/right pair
MIN_LEG_FRAC = 0.02       # of all faces; smaller groups beyond the hip plane stay on the body (spikes, cables)
FOOT_BAND = 0.04          # metres above a limb's lowest point counted as its foot
KNEE_RADIUS = 0.07        # metres: faces this close to the bend apex give the knee (leg axis)
OVERLAP = 0.03            # metres of faces kept on both sides of every cut
PALP_Y = 0.25             # fraction of the length from the centre: in front of it, beside the head, the palps
PALP_X = 0.065            # fraction of the width: the head's half width (inside it: body)
PALP_ATTACH = 0.05        # metres: pieces of a palp this close to it belong to it (the curled tips)
PALP_TOP = 0.0            # metres: palps hang below the body centre
HIP_BAND = 0.12           # metres around the hip: body faces the leg also takes along
GLOW_HUE = (0.02, 0.13)   # orange to amber, as hue 0..1
GLOW_MIN_SAT = 0.55
GLOW_MIN_VAL = 0.45
PART_COLOURS = [(0.85, 0.2, 0.2), (0.2, 0.75, 0.25), (0.25, 0.4, 0.9), (0.9, 0.8, 0.2), (0.8, 0.3, 0.85),
                (0.2, 0.8, 0.85), (0.95, 0.55, 0.2), (0.6, 0.6, 0.6), (0.45, 0.25, 0.1), (0.1, 0.35, 0.2),
                (1.0, 0.75, 0.8), (0.15, 0.15, 0.5)]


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


def face_centres(obj):
    co = np.zeros(len(obj.data.polygons) * 3)
    obj.data.polygons.foreach_get("center", co)
    return co.reshape(-1, 3)


def orient_and_scale(obj):
    """Head to +Y; scaled so the body centre (the middle of the carapace's height on the centre line)
    sits HOVER above the feet; feet on z = -HOVER, centred in x and y."""
    obj.data.transform(Matrix.Rotation(HEAD_YAW, 4, "Z"))
    v = verts_np(obj)
    width = v[:, 0].max() - v[:, 0].min()
    core = v[np.abs(v[:, 0] - np.median(v[:, 0])) < width * BODY_CORE]
    z0 = v[:, 2].min()
    centre_z = (core[:, 2].min() + core[:, 2].max()) / 2
    s = HOVER / (centre_z - z0)
    off = Vector((-(v[:, 0].max() + v[:, 0].min()) / 2, -(v[:, 1].max() + v[:, 1].min()) / 2, -centre_z))
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)) @ Matrix.Translation(off))
    obj.data.update()
    return s


def decimate(obj):
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris <= TARGET_TRIS:
        return
    mod = obj.modifiers.new("decimate", "DECIMATE")
    mod.ratio = TARGET_TRIS / tris
    mod.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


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


def find_legs(fc, width):
    """Legs are the big groups of faces beyond the hip planes x = +-hip_x. Per leg: the face indices,
    hip (on the cut plane), knee (the bend: the point furthest from the hip-foot line, moved onto the
    leg's axis) and foot. Returned front to back (by hip), left before right."""
    hip_x = LEG_X * width
    out = np.where(np.abs(fc[:, 0]) > hip_x)[0]
    legs = []
    groups = voxel_groups(fc[out], LEG_CELL)
    big = [out[g] for g in groups if len(g) >= MIN_LEG_FRAC * len(fc)]
    # Pieces cut off by decimation gaps join the nearest leg; the rest (spikes, cables) stays on the body.
    for g in groups:
        if len(g) >= MIN_LEG_FRAC * len(fc) or not big:
            continue
        c = fc[out[g]].mean(0)
        dist = [np.linalg.norm(fc[b] - c, axis=1).min() for b in big]
        j = int(np.argmin(dist))
        if dist[j] < LEG_ATTACH:
            big[j] = np.concatenate([big[j], out[g]])
    for idx in big:
        p = fc[idx]
        side = float(np.sign(p[:, 0].mean()))
        foot = p[p[:, 2] < p[:, 2].min() + FOOT_BAND].mean(0)
        root = p[np.abs(p[:, 0]) < hip_x + LEG_CELL]
        hip = root.mean(0) if len(root) else p[np.argmin(np.abs(p[:, 0]))]
        hip[0] = side * hip_x
        axis = (foot - hip) / np.linalg.norm(foot - hip)
        rel = p - hip
        off = rel - np.outer(rel @ axis, axis)
        apex = p[np.argmax(np.linalg.norm(off, axis=1))]
        knee = p[np.linalg.norm(p - apex, axis=1) < KNEE_RADIUS].mean(0)
        legs.append({"faces": idx, "side": side, "hip": hip, "knee": knee, "foot": foot})
    # Pairs front to back: sort by hip y, then left before right within a pair.
    legs.sort(key=lambda leg: -leg["hip"][1])
    for k in range(0, len(legs) - 1, 2):
        if abs(legs[k]["hip"][1] - legs[k + 1]["hip"][1]) < LEG_PAIR_DY and legs[k]["side"] > legs[k + 1]["side"]:
            legs[k], legs[k + 1] = legs[k + 1], legs[k]
    return legs


def find_palps(fc, width, length, taken):
    """The two small front limbs beside and under the head: faces in front of PALP_Y, outside the
    head's half width and below PALP_TOP. Returns [{"faces", "side", "pivot"}] left then right; the pivot
    is the palp's rear (root) end."""
    mask = (fc[:, 1] > PALP_Y * length) & (np.abs(fc[:, 0]) > PALP_X * width) & (fc[:, 2] < PALP_TOP)
    mask[taken] = False
    palps = []
    for side in (-1.0, 1.0):
        idx = np.where(mask & (np.sign(fc[:, 0]) == side))[0]
        if len(idx) == 0:
            continue
        groups = sorted(voxel_groups(fc[idx], LEG_CELL), key=len, reverse=True)
        main = idx[groups[0]]
        for g in groups[1:]:
            if np.linalg.norm(fc[main] - fc[idx[g]].mean(0), axis=1).min() < PALP_ATTACH:
                main = np.concatenate([main, idx[g]])
        idx = main
        p = fc[idx]
        pivot = p[p[:, 1] < p[:, 1].min() + FOOT_BAND].mean(0)
        palps.append({"faces": idx, "side": side, "pivot": pivot})
    return palps


def split_legs(fc, legs):
    """Per leg: (upper faces, lower faces), each with an OVERLAP band past its cut."""
    out = []
    for leg in legs:
        p = fc[leg["faces"]]
        hip, knee, foot = leg["hip"], leg["knee"], leg["foot"]
        a = (knee - hip) / np.linalg.norm(knee - hip)
        b = (foot - knee) / np.linalg.norm(foot - knee)
        n = (a + b) / np.linalg.norm(a + b)
        d = (p - knee) @ n
        upper = leg["faces"][d < OVERLAP]
        lower = leg["faces"][d > -OVERLAP]
        out.append((upper, lower))
    return out


def body_overlap(fc, legs, width):
    """Leg faces just past the hip plane that the body keeps too (hides the hip seam)."""
    hip_x = LEG_X * width
    keep = []
    for leg in legs:
        idx = leg["faces"]
        keep.append(idx[np.abs(fc[idx, 0]) < hip_x + OVERLAP])
    return np.concatenate(keep) if keep else np.zeros(0, dtype=int)


def hip_band(fc, legs, width):
    """Body faces just inside each hip plane, near the hip, that the leg takes along too."""
    hip_x = LEG_X * width
    out = []
    for leg in legs:
        m = ((np.sign(fc[:, 0]) == leg["side"]) & (np.abs(fc[:, 0]) > hip_x - OVERLAP)
             & (np.abs(fc[:, 0]) <= hip_x) & (np.linalg.norm(fc - leg["hip"], axis=1) < HIP_BAND))
        out.append(np.where(m)[0])
    return out


def make_part(src, name, faces, pivot, parent=None):
    """A copy of `src` holding only `faces`, origin at `pivot` (world), parented without rotation."""
    me = src.data.copy()
    me.name = name
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    keep = np.zeros(len(bm.faces), dtype=bool)
    keep[faces] = True
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not keep[f.index]], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(me)
    bm.free()
    me.transform(Matrix.Translation(-Vector(pivot)))
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = Vector(pivot) - (parent.location if parent is not None else Vector())
    obj.parent = parent
    return obj


def make_glow_map(obj):
    """Emission texture: the base colour where it is orange/amber and bright, black elsewhere."""
    mat = obj.data.materials[0]
    mat.name = "CrawlerShell"
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    tex.image.name = "CrawlerShell"
    src = tex.image
    w, h = src.size
    px = np.array(src.pixels[:]).reshape(h, w, 4)
    rgb = px[:, :, :3]
    mx, mn = rgb.max(2), rgb.min(2)
    span = np.maximum(mx - mn, 1e-6)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    hue = np.zeros_like(mx)
    hue = np.where(mx == r, ((g - b) / span) % 6, hue)
    hue = np.where(mx == g, (b - r) / span + 2, hue)
    hue = np.where(mx == b, (r - g) / span + 4, hue)
    hue = hue / 6.0
    mask = ((hue > GLOW_HUE[0]) & (hue < GLOW_HUE[1]) & (sat > GLOW_MIN_SAT) & (mx > GLOW_MIN_VAL)).astype(float)
    mask *= np.clip((mx - GLOW_MIN_VAL) / (1 - GLOW_MIN_VAL), 0, 1) ** 0.5
    out = np.zeros_like(px)
    out[:, :, :3] = rgb * mask[:, :, None]
    out[:, :, 3] = 1.0
    img = bpy.data.images.new("CrawlerGlow", w, h)
    img.pixels = out.ravel().tolist()
    img.pack()
    et = nt.nodes.new("ShaderNodeTexImage")
    et.image = img
    nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    print("CRAWLER glow texels: %d" % int((mask > 0).sum()))


def build(src_path):
    lib.reset()
    src = load_source(src_path)
    orient_and_scale(src)
    decimate(src)
    make_glow_map(src)
    for p in src.data.polygons:
        p.use_smooth = True
    v = verts_np(src)
    width = v[:, 0].max() - v[:, 0].min()
    length = v[:, 1].max() - v[:, 1].min()
    fc = face_centres(src)
    legs = find_legs(fc, width)
    taken = np.concatenate([leg["faces"] for leg in legs]) if legs else np.zeros(0, dtype=int)
    palps = find_palps(fc, width, length, taken)
    owned = np.zeros(len(fc), dtype=bool)
    owned[taken] = True
    for palp in palps:
        owned[palp["faces"]] = True
    body_faces = np.concatenate([np.where(~owned)[0], body_overlap(fc, legs, width)])
    body = make_part(src, "Body", np.unique(body_faces), (0.0, 0.0, 0.0))
    parts = {"Body": body, "legs": [], "claws": []}
    for i, palp in enumerate(palps):
        parts["claws"].append(make_part(src, "Claw%d" % i, palp["faces"], palp["pivot"], body))
    bands = hip_band(fc, legs, width)
    for i, (leg, (upper, lower)) in enumerate(zip(legs, split_legs(fc, legs))):
        up = make_part(src, "Leg%d" % i, np.unique(np.concatenate([upper, bands[i]])), leg["hip"])
        lo = make_part(src, "Leg%d_Lower" % i, lower, leg["knee"], up)
        parts["legs"].append((up, lo))
        print("  leg %d side %+d hip %s knee %s foot %s faces %d/%d" % (
            i, leg["side"], tuple(np.round(leg["hip"], 2)), tuple(np.round(leg["knee"], 2)),
            tuple(np.round(leg["foot"], 2)), len(upper), len(lower)))
    bpy.data.objects.remove(src)
    objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    tris = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    print("CRAWLER legs: %d palps: %d triangles: %d size %s" % (len(legs), len(palps), tris,
                                                               tuple(round(float(x), 2) for x in v.max(0) - v.min(0))))
    return parts


def main():
    a = lib.args()
    parts = build(a.get("src", "assets/models/creatures/source/wreck_crawler_trellis.glb"))
    if a["out"]:
        bpy.ops.object.select_all(action="DESELECT")
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_yup=True,
                                  export_animations=False)
        print("EXPORTED:", a["out"])
    if a["renders"]:
        render(a["renders"], parts)


def pose(parts, amount):
    """Alternate legs swing and lift (like the game's gait), palps raise."""
    for i, (up, lo) in enumerate(parts["legs"]):
        side = 1.0 if up.location.x > 0 else -1.0
        sign = 1.0 if i % 2 else -1.0
        # Blender: yaw about Z swings the leg forward/back, roll about Y lifts it.
        up.rotation_euler = (0.0, -side * max(0.0, sign) * 0.4 * amount, sign * 0.35 * amount * side)
        lo.rotation_euler = (0.0, side * max(0.0, sign) * 0.3 * amount, 0.0)
    for c in parts["claws"]:
        c.rotation_euler = (0.6 * amount, 0.0, 0.0)


def colour_parts(parts):
    objs = [parts["Body"], *parts["claws"]] + [o for pair in parts["legs"] for o in pair]
    for k, o in enumerate(objs):
        m = bpy.data.materials.new("debug%d" % k)
        m.use_nodes = True
        m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*PART_COLOURS[k % len(PART_COLOURS)], 1)
        o.data.materials.clear()
        o.data.materials.append(m)


def render(out_dir, parts):
    os.makedirs(out_dir, exist_ok=True)
    lib.setup_render(1200, 700, samples=16)
    lib.world((0.4, 0.42, 0.48), 0.8)
    lib.light("SUN", (5, -4, 10), 3.0, (1.0, 0.92, 0.85))
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, -HOVER))
    for name, loc in (("front", (2.2, 2.6, 1.0)), ("side", (3.2, 0.0, 0.4)), ("back", (-2.0, -2.6, 1.4))):
        lib.camera(loc, (0, 0, -0.15), lens=40)
        lib.render(os.path.join(out_dir, "crawler_rest_%s.png" % name))
    pose(parts, 1.0)
    for name, loc in (("front", (2.2, 2.6, 1.0)), ("side", (3.2, 0.0, 0.4))):
        lib.camera(loc, (0, 0, -0.15), lens=40)
        lib.render(os.path.join(out_dir, "crawler_posed_%s.png" % name))
    pose(parts, 0.0)
    colour_parts(parts)
    lib.camera((0, 0, 4), (0, 0, 0), ortho=3.2).rotation_euler = (0, 0, 0)
    lib.render(os.path.join(out_dir, "crawler_parts_top.png"))
    lib.camera((2.2, 2.6, 1.0), (0, 0, -0.15), lens=40)
    lib.render(os.path.join(out_dir, "crawler_parts_front.png"))


main()
