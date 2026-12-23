"""Turns the generated lantern grazer mesh into the game model: orients, scales and decimates it, bakes a
glow map for the lantern bulb and splits the mesh into the parts GrazerShape animates, all found from
the mesh itself.

The source mesh (assets/models/creatures/source/lantern_grazer_trellis.glb) was generated with TRELLIS
from docs/concept/22_lantern_grazer_reference.jpg. Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/grazer_parts.py -- \
        --src assets/models/creatures/source/lantern_grazer_trellis.glb \
        --out assets/models/creatures/lantern_grazer.glb [--renders DIR]

Output (CreatureModel contract; Blender +Y = front, +Z up, feet at FOOT_Z = -hover): mesh nodes Body,
Head (pivot at the neck) with a child Stalk (the lure stalk and bulb, pivot where it leaves the skull),
Tail (pivot at its root) and Leg0..N (pivot at the hip), numbered front to back, left before right; a
leg's side is the sign of its x. All parts share one material "GrazerSkin" (base colour + emission
texture = glow map). Each part keeps a band of faces (OVERLAP) past its cut on both sides, so rotating
parts overlap the part they hang from instead of opening gaps.
"""

import math
import os
import sys
from collections import deque

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

FOOT_Z = -0.45           # matches params.hover in data/creatures/lantern_grazer.tres
LENGTH = 1.3             # snout to tail, metres
TARGET_TRIS = 4800       # before the overlap bands; the game budget is 6000 per creature
OVERLAP = 0.03           # metres of faces each part keeps past its cut, on both sides
HEAD_OVERLAP = 0.07      # the head swings furthest: a wider band at the neck
WELD_DIST = 1e-5         # source units: seam vertices closer than this are one vertex
# Legs: the lowest vertices are grouped into feet, then each leg is followed up to the hip cut, a
# little above the belly (the lowest points of the centre line between the feet).
FOOT_BAND = 0.03         # fraction of the height counted as "foot"
FOOT_CELL = 0.025        # XY grid (fraction of length) for grouping foot vertices
MIN_FOOT_VERTS = 12
LEG_TRACK_STEPS = 8      # slices used to follow a leg from the foot up to the cut
LEG_SEARCH = 0.07        # radius (fraction of length) searched around the leg axis while tracking
BELLY_HALF_WIDTH = 0.03  # fraction of length either side of the centre line that counts as belly
LEG_CUT_ABOVE_BELLY = 0.0  # legs are cut this far (fraction of the height) above the belly
LEG_REACH = 1.3          # leg vertices lie within this x the leg radius of its axis
HIP_RAISE = 0.35         # hip pivot this x the leg radius above the cut
# Neck: the throat, where the chin underside comes clear of the front legs and the belly.
NECK_SEARCH = 0.3        # fraction of length in front of the front hips searched for the throat
NECK_SLICE = 0.012       # profile slice width, fraction of length
NECK_CHIN_CLEAR = 0.04   # the chin is this far (fraction of the height) above the leg cut
NECK_PIVOT_HEIGHT = 0.7  # head pivot height, fraction of the neck slice from the throat up
NECK_PIVOT_BACK = 0.04   # head pivot this far (fraction of length) behind the cut
# Lure stalk: the thin part growing from the apex of the head down to the skull; the component above a
# falling level stops growing slowly once that level reaches the skull.
STALK_STEP = 0.005       # fraction of the height
BULB_REACH = 0.1         # the bulb lies within this (fraction of length) of the stalk's end
STALK_BASE_BAND = 0.03   # the stalk's base: its rear vertices this close (fraction of height) to the skull
STALK_MAX_FRAC = 0.2     # the stalk is at most this fraction of the head's vertices
# Tail: the rear part narrower than this fraction of the body's widest point.
TAIL_WIDTH = 0.35
TAIL_SLICE = 0.01        # fraction of length
# Glow: the bulb's bright, pale green-teal texels (hue 0..1; the bulb's texels sit around 0.2..0.47 and
# are brighter than the teal stalk, the cream muzzle is around 0.1).
GLOW_HUE = (0.15, 0.47)
GLOW_MIN_VAL = 0.55
GLOW_MAX_SAT = 0.4


# --- mesh setup -----------------------------------------------------------------------------------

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
    body.name = "Grazer"
    # TRELLIS splits the vertices along every UV seam: weld them (UVs live on the loops and survive), so
    # the surface is one connected mesh for decimation and for following the stalk.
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


def orient_and_scale(obj):
    """Long axis to Y, head (the end holding the lure stalk, the highest point) to +Y, LENGTH long,
    feet on FOOT_Z, centred between the feet."""
    v = verts_np(obj)
    size = v.max(0) - v.min(0)
    if size[0] > size[1]:
        obj.data.transform(Matrix.Rotation(math.radians(90), 4, "Z"))
    v = verts_np(obj)
    top = v[v[:, 2] > np.percentile(v[:, 2], 99.5)]
    if top[:, 1].mean() < (v[:, 1].min() + v[:, 1].max()) / 2:
        obj.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
    v = verts_np(obj)
    s = LENGTH / (v[:, 1].max() - v[:, 1].min())
    obj.data.transform(Matrix.Diagonal((s, s, s, 1)))
    v = verts_np(obj)
    feet = v[v[:, 2] < v[:, 2].min() + (v[:, 2].max() - v[:, 2].min()) * FOOT_BAND]
    off = Vector((-(v[:, 0].max() + v[:, 0].min()) / 2, -(feet[:, 1].max() + feet[:, 1].min()) / 2,
                  FOOT_Z - v[:, 2].min()))
    obj.data.transform(Matrix.Translation(off))
    obj.data.update()


def decimate(obj, target):
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris <= target:
        return
    mod = obj.modifiers.new("Decimate", "DECIMATE")
    mod.ratio = target / tris
    mod.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def adjacency(obj):
    n = len(obj.data.vertices)
    adj = [[] for _ in range(n)]
    for e in obj.data.edges:
        a, b = e.vertices
        adj[a].append(b)
        adj[b].append(a)
    return adj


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


def is_glow(hue, sat, val):
    return (hue > GLOW_HUE[0]) & (hue < GLOW_HUE[1]) & (val > GLOW_MIN_VAL) & (sat < GLOW_MAX_SAT)


def find_legs(v):
    """Feet from the lowest vertices, each followed up to where it merges into the belly.
    Returns [{foot, axis: [(z, centre xy)], cut, radius, hip}] front to back, left before right."""
    z0, z1 = v[:, 2].min(), v[:, 2].max()
    height, length = z1 - z0, v[:, 1].max() - v[:, 1].min()
    low = v[v[:, 2] < z0 + height * FOOT_BAND]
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
    feet_y = [float(c[:, 1].mean()) for c in clusters]
    mid = v[(np.abs(v[:, 0]) < length * BELLY_HALF_WIDTH) & (v[:, 1] > min(feet_y)) & (v[:, 1] < max(feet_y))]
    belly = float(np.percentile(mid[:, 2], 2))
    cut = belly + LEG_CUT_ABOVE_BELLY * height
    legs = []
    search = LEG_SEARCH * length
    for c in clusters:
        cur = c[:, :2].mean(0)
        axis, radii = [], []
        for step in range(1, LEG_TRACK_STEPS + 1):
            z = z0 + (cut - z0) * step / LEG_TRACK_STEPS
            band = v[np.abs(v[:, 2] - z) < (cut - z0) / LEG_TRACK_STEPS * 0.6]
            near = band[np.hypot(band[:, 0] - cur[0], band[:, 1] - cur[1]) < search]
            if len(near) >= 4:
                cur = near[:, :2].mean(0)
                radii.append(float(np.percentile(np.hypot(near[:, 0] - cur[0], near[:, 1] - cur[1]), 90)))
            axis.append((float(z), cur.copy()))
        if len(radii) < LEG_TRACK_STEPS // 2:
            print("GRAZER skipped a foot cluster at %s (%d verts)" % (tuple(c.mean(0).round(2)), len(c)))
            continue
        # The leg's own radius, above the toes (the lower third of the track is the foot).
        r = float(np.median(radii[len(radii) // 3:]))
        axis.insert(0, (float(z0) - 1.0, axis[0][1]))
        legs.append({"foot": c.mean(0), "axis": axis, "cut": cut, "radius": r,
                     "hip": Vector((float(cur[0]), float(cur[1]), cut + HIP_RAISE * r))})
    # Front to back by pairs (feet within a third of a pair spacing are one pair), then left to right.
    legs.sort(key=lambda leg: -leg["foot"][1])
    rows = []
    for leg in legs:
        if rows and abs(rows[-1][0]["foot"][1] - leg["foot"][1]) < 0.08 * length:
            rows[-1].append(leg)
        else:
            rows.append([leg])
    return [leg for row in rows for leg in sorted(row, key=lambda leg: leg["foot"][0])]


def leg_mask(v, leg):
    zs = np.array([a[0] for a in leg["axis"]])
    cx = np.interp(v[:, 2], zs, [a[1][0] for a in leg["axis"]])
    cy = np.interp(v[:, 2], zs, [a[1][1] for a in leg["axis"]])
    d = np.hypot(v[:, 0] - cx, v[:, 1] - cy)
    return (v[:, 2] <= leg["cut"]) & (d < LEG_REACH * leg["radius"]), d


def find_neck(v, legs):
    """The throat: the first slice in front of the front hips whose underside (the chin) is clear of
    the front legs and the belly. Returns its y and the pivot height: high in the neck, so a grazing dip
    tucks the throat into the chest instead of opening the nape."""
    length = v[:, 1].max() - v[:, 1].min()
    front = max(leg["hip"].y for leg in legs)
    clear = legs[0]["cut"] + NECK_CHIN_CLEAR * (v[:, 2].max() - v[:, 2].min())
    for y in np.arange(front, front + NECK_SEARCH * length, NECK_SLICE * length):
        s = v[np.abs(v[:, 1] - y) < NECK_SLICE * length]
        if len(s) and s[:, 2].min() > clear:
            return float(y), float(s[:, 2].min() + (s[:, 2].max() - s[:, 2].min()) * NECK_PIVOT_HEIGHT)
    raise RuntimeError("no neck found in front of the front legs")


def bfs(start, allowed, adj):
    seen = np.zeros(len(adj), dtype=bool)
    q = deque(i for i in start if allowed[i])
    for i in q:
        seen[i] = True
    while q:
        i = q.popleft()
        for j in adj[i]:
            if not seen[j] and allowed[j]:
                seen[j] = True
                q.append(j)
    return seen


def find_stalk(v, head, adj):
    """The lure: grown from the apex of the head over a falling level until it would swallow the skull,
    then extended down over the bulb. Returns the stalk mask, the skull level and the stalk's base (its
    rear end at the skull)."""
    height = v[:, 2].max() - v[:, 2].min()
    idx = np.nonzero(head)[0]
    apex = int(idx[np.argmax(v[idx, 2])])
    level = v[apex, 2]
    comp = np.zeros(len(v), dtype=bool)
    comp[apex] = True
    limit = STALK_MAX_FRAC * len(idx)
    while level > v[:, 2].min():
        level -= STALK_STEP * height
        grown = bfs([apex], head & (v[:, 2] > level), adj)
        if grown.sum() > limit:
            break
        comp = grown
    # The bulb hangs from the stalk's front (descending) end, clear of the face: grow over the surface
    # near that end (only the stalk connects it to the skull, so the growth can't spill onto the head).
    ci = np.nonzero(comp)[0]
    front = ci[v[ci, 1] > np.median(v[ci, 1])]
    tip = v[front[np.argmin(v[front, 2])]]
    near_tip = np.linalg.norm(v - tip, axis=1) < BULB_REACH * (v[:, 1].max() - v[:, 1].min())
    stalk = bfs(ci, head & (comp | near_tip), adj)
    print("GRAZER stalk: %d vertices above the skull, %d with the bulb, of %d head" % (
        int(comp.sum()), int(stalk.sum()), len(idx)))
    skull = level + STALK_STEP * height
    rear = ci[(v[ci, 1] < np.median(v[ci, 1])) & (v[ci, 2] < skull + STALK_BASE_BAND * height)]
    base = v[rear].mean(0) if len(rear) else v[ci].mean(0)
    return stalk, skull, Vector(base)


def find_tail(v):
    length = v[:, 1].max() - v[:, 1].min()
    widths = []
    ys = np.arange(v[:, 1].min(), v[:, 1].min() + length * 0.5, length * TAIL_SLICE)
    for y in ys:
        s = v[np.abs(v[:, 1] - y) < length * TAIL_SLICE]
        widths.append(np.ptp(s[:, 0]) if len(s) else 0.0)
    widest = np.ptp(v[:, 0])
    for y, w in zip(ys, widths):
        if w > TAIL_WIDTH * widest:
            s = v[np.abs(v[:, 1] - y) < length * TAIL_SLICE]
            return float(y), float(s[:, 2].mean())
    return float(ys[0]), 0.0


# --- glow -----------------------------------------------------------------------------------------

def raster_uv(obj, faces, size):
    """Mask of the texels covered by `faces` in UV space."""
    w, h = size
    mask = np.zeros((h, w), dtype=bool)
    me = obj.data
    uvs = me.uv_layers.active.data
    for f in faces:
        poly = me.polygons[f]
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


def make_glow_map(obj, bulb_faces):
    """Emission texture: the base colour on the bulb's bright yellow-green texels, black elsewhere."""
    mat = obj.data.materials[0]
    mat.name = "GrazerSkin"
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = next(n for n in nt.nodes if n.type == "TEX_IMAGE")
    w, h = tex.image.size
    px = np.array(tex.image.pixels[:]).reshape(h, w, 4)
    rgb = px[:, :, :3]
    hue, sat, val = hsv(rgb)
    region = raster_uv(obj, bulb_faces, (w, h))
    sel = region & is_glow(hue, sat, val)
    if region.any():
        print("GRAZER bulb texels: %d, hue %.2f..%.2f sat %.2f val %.2f" % (
            int(region.sum()), *np.percentile(hue[region], (10, 90)), float(np.median(sat[region])),
            float(np.median(val[region]))))
    mask = sel * np.clip((val - GLOW_MIN_VAL) / (1 - GLOW_MIN_VAL), 0, 1) ** 0.5
    out = np.zeros_like(px)
    out[:, :, :3] = rgb * mask[:, :, None]
    out[:, :, 3] = 1.0
    img = bpy.data.images.new("GrazerGlow", w, h)
    img.pixels = out.ravel().tolist()
    img.pack()
    tex.image.name = "GrazerSkin"
    et = nt.nodes.new("ShaderNodeTexImage")
    et.image = img
    nt.links.new(et.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    print("GRAZER glow texels: %d" % int((mask > 0).sum()))


# --- split ----------------------------------------------------------------------------------------

def label_parts(obj, legs, neck):
    """Per-vertex part labels, the part pivots and each part's parent. Legs and neck come from the
    full-resolution mesh (decimation thins out the feet)."""
    v = verts_np(obj)
    adj = adjacency(obj)
    length = v[:, 1].max() - v[:, 1].min()
    labels = np.full(len(v), "Body", dtype=object)
    best = np.full(len(v), np.inf)
    for i, leg in enumerate(legs):
        m, d = leg_mask(v, leg)
        take = m & (d < best)
        labels[take] = "Leg%d" % i
        best[take] = d[take]
    pivots = {"Body": Vector((0, 0, 0))}
    parents = {}
    for i, leg in enumerate(legs):
        pivots["Leg%d" % i] = leg["hip"]
        parents["Leg%d" % i] = "Body"
    neck_y, neck_z = neck
    head = (v[:, 1] > neck_y) & (labels == "Body")
    labels[head] = "Head"
    pivots["Head"] = Vector((0, neck_y - NECK_PIVOT_BACK * length, neck_z))
    parents["Head"] = "Body"
    stalk, skull, base = find_stalk(v, head, adj)
    labels[stalk] = "Stalk"
    parents["Stalk"] = "Head"
    pivots["Stalk"] = base
    tail_y, tail_z = find_tail(v)
    tail = (v[:, 1] < tail_y) & (labels == "Body")
    labels[tail] = "Tail"
    pivots["Tail"] = Vector((0, tail_y, tail_z))
    parents["Tail"] = "Body"
    print("GRAZER legs: %d, neck y %.2f, skull top z %.2f, tail y %.2f" % (len(legs), neck_y, skull, tail_y))
    for i, leg in enumerate(legs):
        print("  Leg%d hip %s cut z %.2f radius %.3f" % (i, tuple(round(x, 2) for x in leg["hip"]), leg["cut"],
                                                          leg["radius"]))
    return labels, pivots, parents


def nearest(v, src, dst):
    """For every vertex in `src`: the distance to the nearest vertex in `dst` (inf elsewhere)."""
    out = np.full(len(v), np.inf)
    if src.any() and dst.any():
        a, b = v[src], v[dst]
        d2 = (a * a).sum(1)[:, None] + (b * b).sum(1)[None, :] - 2.0 * a @ b.T
        out[src] = np.sqrt(np.maximum(d2.min(1), 0.0))
    return out


def split(obj, labels, pivots, parents):
    """One object per part: its faces plus an OVERLAP band past each cut on both sides, so a rotated
    part slides over the part it hangs from instead of opening a gap. Origin on the pivot."""
    me = obj.data
    v = verts_np(obj)
    face_verts = [list(p.vertices) for p in me.polygons]
    parts = {name: set() for name in pivots}
    for f, vs in enumerate(face_verts):
        for name in set(labels[i] for i in vs):
            parts[name].add(f)
    for child, par in parents.items():
        band = HEAD_OVERLAP if child == "Head" else OVERLAP
        in_c, in_p = labels == child, labels == par
        out_c = nearest(v, in_p, in_c)   # parent vertices: distance to the child
        in_c_d = nearest(v, in_c, in_p)  # child vertices: distance to the parent
        for f, vs in enumerate(face_verts):
            if all(in_p[i] and out_c[i] < band for i in vs):
                parts[child].add(f)
            if all(in_c[i] and in_c_d[i] < band for i in vs):
                parts[par].add(f)
    objs = {}
    for name, keep in parts.items():
        dup = obj.copy()
        dup.data = obj.data.copy()
        dup.name = name
        dup.data.name = name
        bpy.context.scene.collection.objects.link(dup)
        bm = bmesh.new()
        bm.from_mesh(dup.data)
        bm.faces.ensure_lookup_table()
        keep_set = set(keep)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep_set], context="FACES")
        bm.to_mesh(dup.data)
        bm.free()
        p = pivots[name]
        dup.data.transform(Matrix.Translation(-p))
        dup.location = p
        objs[name] = dup
    bpy.data.objects.remove(obj)
    # Child locations straight from the pivots (relative to the parent), not via matrix_world.
    objs["Stalk"].parent = objs["Head"]
    objs["Stalk"].location = pivots["Stalk"] - pivots["Head"]
    return objs


def tri_count(objs):
    return sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)


def main():
    a = lib.args()
    src = a.get("src", "assets/models/creatures/source/lantern_grazer_trellis.glb")
    lib.reset()
    obj = load_source(src)
    orient_and_scale(obj)
    dense = verts_np(obj)
    legs = find_legs(dense)
    neck = find_neck(dense, legs)
    decimate(obj, TARGET_TRIS)
    labels, pivots, parents = label_parts(obj, legs, neck)
    bulb = [p.index for p in obj.data.polygons if all(labels[i] == "Stalk" for i in p.vertices)]
    make_glow_map(obj, bulb)
    objs = split(obj, labels, pivots, parents)
    for o in objs.values():
        bpy.context.view_layer.objects.active = o
        o.select_set(True)
        bpy.ops.object.shade_smooth()
        o.select_set(False)
    print("GRAZER triangles: %d parts: %s" % (tri_count(objs.values()), ", ".join(sorted(objs))))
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
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, FOOT_Z))
    lib.camera((2.4, 2.2, 0.6), (0, 0.05, -0.15), lens=40)
    lib.render(os.path.join(out_dir, "grazer_rest.png"))
    lib.camera((2.6, -0.2, -0.1), (0, 0.0, -0.15), lens=40)
    lib.render(os.path.join(out_dir, "grazer_side.png"))
    # Posed: alternate legs swing, head dips, stalk and tail sway (checks the cuts for gaps).
    for o in objs.values():
        o.rotation_mode = "XYZ"
    for name, o in objs.items():
        if name.startswith("Leg"):
            i = int(name[3:])
            o.rotation_euler = (0.45 if (i // 2 + i % 2) % 2 else -0.45, 0, 0)
    objs["Head"].rotation_euler = (-0.35, 0, 0)
    objs["Stalk"].rotation_euler = (0.3, 0.15, 0)
    objs["Tail"].rotation_euler = (0, 0, 0.4)
    lib.camera((2.4, 2.2, 0.6), (0, 0.05, -0.15), lens=40)
    lib.render(os.path.join(out_dir, "grazer_posed.png"))
    lib.camera((2.6, -0.2, -0.1), (0, 0.0, -0.15), lens=40)
    lib.render(os.path.join(out_dir, "grazer_posed_side.png"))
    lib.camera((-1.6, -2.2, 0.2), (0, 0.0, -0.2), lens=40)
    lib.render(os.path.join(out_dir, "grazer_posed_back.png"))


main()
