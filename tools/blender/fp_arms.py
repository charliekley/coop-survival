"""Builds the first-person viewmodel arms: a gloved right hand + forearm and its mirror, the left one,
matching the player's spacesuit (off-white glove and sleeve, dark wrist bearing ring, an accent band at
the cuff that the game recolours with the player's suit colour). Exports assets/models/player/fp_arms.glb.

Run headless (Blender 4.x):
    blender -b -P tools/blender/fp_arms.py -- --out assets/models/player/fp_arms.glb [--renders DIR]

Conventions (game/player/viewmodel.gd loads it):
- Metres. Built in the HAND frame: the origin is the centre of the handle the fist closes around and
  the handle runs along +Z (Godot +Y). The palm sits on the +X side of it (back of the hand facing +X),
  the knuckles toward +Y (Godot -Z, the front) and the forearm runs back along -Y (Godot +Z, toward the
  camera). So a tool attaches at the skeleton origin with no extra transform.
- Two armatures, "ArmR" (bones *_R) and "ArmL" (bones *_L, the exact mirror in X). Fingers are one
  smooth tube each, blended across the joints; the ribbed wrist boot is blended between the Hand and
  Forearm bones so it flexes like a bellows; hard plates follow one bone. Rest pose = fist closed around a handle of radius HANDLE_R; the game
  opens or closes the fingers by turning the finger bones about the handle axis (Godot Y).
- Materials by name: "Glove" (fabric), "Joint" (dark metal), "Pad" (dark rubber), "Accent" (the game
  swaps its colour). Vertex colours hold baked contact shading.
- Cheap: both arms together stay under BUDGET triangles (the build fails above it).
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

BUDGET = 7200
HANDLE_R = 0.02
# Finger centre lines sit on this circle round the handle axis (handle + glove finger radius + slack).
FINGER_ORBIT = 0.034
THUMB_ORBIT = 0.037
FINGER_R = 0.0105
THUMB_R = 0.012
# Knuckle angle round the axis (from +X toward +Y) and the three phalanx lengths of a middle finger.
KNUCKLE_ANGLE = math.radians(30.0)
PHALANGES = (0.038, 0.026, 0.021)
# name, height along the handle, length scale, radius scale
FINGERS = (("Index", 0.030, 0.97, 1.0), ("Middle", 0.0095, 1.0, 1.0), ("Ring", -0.011, 0.95, 0.97),
           ("Pinky", -0.030, 0.8, 0.88))
THUMB_HEIGHT = 0.044
THUMB_ANGLE = math.radians(-35.0)
THUMB_PHALANGES = (0.036, 0.03)
# Palm stations: y, centre x, half thickness (x), half width (z), centre z.
PALM = ((-0.074, 0.039, 0.021, 0.027, 0.0), (-0.062, 0.039, 0.021, 0.031, 0.0), (-0.044, 0.039, 0.0195, 0.038, 0.001),
        (-0.022, 0.0385, 0.018, 0.0425, 0.001), (0.0, 0.038, 0.0165, 0.043, 0.0), (0.014, 0.037, 0.0145, 0.041, 0.0),
        (0.023, 0.035, 0.0105, 0.037, 0.0), (0.027, 0.033, 0.004, 0.030, 0.0))
# Forearm axis; the wrist boot runs between the glove ring and the sleeve ring and bends about WRIST_Y.
ARM_X = 0.039
WRIST_Y = -0.098
ELBOW_Y = -0.54
GLOVE_RING = (-0.066, -0.075, 0.0335)
BOOT = (-0.073, -0.127)
BOOT_RIBS = 5
BOOT_R = (0.0305, 0.0355)
SLEEVE_RING = (-0.125, -0.137, 0.040)
ACCENT_BAND = (-0.146, -0.166, 0.0445)
# Sleeve stations (y, radius): soft folds near the cuff that die out toward the elbow.
SLEEVE = ((-0.134, 0.038), (-0.140, 0.0415), (-0.170, 0.0425), (-0.180, 0.0455), (-0.192, 0.0435), (-0.206, 0.0468),
          (-0.222, 0.0445), (-0.242, 0.0478), (-0.270, 0.0462), (-0.310, 0.049), (-0.38, 0.0495), (ELBOW_Y, 0.051))

GLOVE = (0.86, 0.86, 0.83)
JOINT = (0.13, 0.135, 0.15)
PAD = (0.07, 0.07, 0.08)
ACCENT = (0.93, 0.45, 0.15)   # SuitPalette default (orange); recoloured in game

AO_RAYS = 96
AO_REACH = 0.03
AO_STRENGTH = 0.75

PARTS = []   # (object, bone base name, or one {bone: weight} per vertex)


def to_linear(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def make_materials():
    for key, col, rough, metal in (("Glove", GLOVE, 0.72, 0.0), ("Joint", JOINT, 0.4, 0.5),
                                   ("Pad", PAD, 0.85, 0.0), ("Accent", ACCENT, 0.6, 0.0)):
        m = lib.material(key, key, to_linear(col), rough=rough, metal=metal)
        m.use_backface_culling = True


def _part(obj, mat_key, bone):
    obj.data.materials.clear()
    obj.data.materials.append(lib.MATS[mat_key])
    for p in obj.data.polygons:
        p.use_smooth = True
    PARTS.append((obj, bone))
    return obj


def loft(rings, m, weights, cap_start=False, cap_end=False):
    """A tube through `rings` (lists of points); `weights` holds one {bone: weight} per ring."""
    bm = bmesh.new()
    layer = bm.verts.layers.int.new("ring")
    rows = []
    for r, ring in enumerate(rings):
        row = []
        for p in ring:
            v = bm.verts.new(p)
            v[layer] = r
            row.append(v)
        rows.append(row)
    n = len(rings[0])
    for a, b in zip(rows, rows[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    if cap_start:
        bm.faces.new(rows[0])
    if cap_end:
        bm.faces.new(rows[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.verts.ensure_lookup_table()
    ring_of = [v[layer] for v in bm.verts]
    me = bpy.data.meshes.new("loft")
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("loft", me)
    bpy.context.scene.collection.objects.link(obj)
    _part(obj, m, [weights[r] for r in ring_of])
    return obj


def ring_y(y, cx, rx, rz, cz=0.0, verts=16, power=2.0):
    """A superellipse ring across the arm axis (power 2 = ellipse, higher = boxier)."""
    out = []
    for k in range(verts):
        a = k * math.tau / verts
        c, s = math.cos(a), math.sin(a)
        e = 2.0 / power
        out.append(Vector((cx + math.copysign(abs(c) ** e, c) * rx, y, cz + math.copysign(abs(s) ** e, s) * rz)))
    return out


def bearing(y0, y1, r, m, bone, verts=18, lip=0.0025):
    """A closed metal ring with chamfered edges."""
    ys = ((y0, r - 0.007), (y0, r - lip), (y0 - lip, r), (y1 + lip, r), (y1, r - lip), (y1, r - 0.007))
    return loft([ring_y(y, ARM_X, q * 0.94, q, verts=verts) for y, q in ys], m, [{bone: 1.0}] * len(ys))


def box(center, axes, size, m, bone, bevel=0.003, segments=2):
    """A bevelled plate with its own axes (columns: thickness, length, width)."""
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    obj = bpy.context.active_object
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = obj.modifiers.new("bevel", "BEVEL")
    mod.width = bevel
    mod.segments = segments
    mod.use_clamp_overlap = True
    obj = lib._bake_modifiers(obj)
    x, y, z = (Vector(a).normalized() for a in axes)
    obj.data.transform(Matrix(((x.x, y.x, z.x, center[0]), (x.y, y.y, z.y, center[1]), (x.z, y.z, z.z, center[2]), (0, 0, 0, 1))))
    return _part(obj, m, bone)


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3.0 - 2.0 * t)


def digit(points, radii, bone_names, m, sides=8):
    """One finger: a tube along the joint points, rounded where it bends, with a crease at each joint and
    a full tip. bone_names[i] moves the piece between points[i] and points[i + 1]."""
    rings, weights = [], []
    up = Vector((0.0, 0.0, 1.0))
    count = len(points) - 1
    for i in range(count):
        a, b = points[i], points[i + 1]
        steps = (0.0, 0.16, 0.42, 0.84) if i else (0.0, 0.45, 0.84)
        for t in steps:
            p = a.lerp(b, t)
            here = (b - a).normalized()
            w = {bone_names[i]: 1.0}
            d = here
            if i and t < 0.3:
                before = (a - points[i - 1]).normalized()
                k = 0.5 + 0.5 * smooth(t / 0.3)
                d = before.lerp(here, k).normalized()
                w = {bone_names[i - 1]: 1.0 - k, bone_names[i]: k}
            if i < count - 1 and t > 0.7:
                after = (points[i + 2] - b).normalized()
                k = 0.5 * smooth((t - 0.7) / 0.3)
                d = here.lerp(after, k).normalized()
                w = {bone_names[i]: 1.0 - k, bone_names[i + 1]: k}
            r = radii[i] + (radii[i + 1] - radii[i]) * t
            r *= 0.93 if (i and t == 0.0) else (1.05 if 0.3 < t < 0.5 else 1.0)
            rings.append((p, d, r))
            weights.append(w)
    end = (points[-1] - points[-2]).normalized()
    for along, share in ((0.0, 1.0), (0.55, 0.82), (0.92, 0.38)):
        rings.append((points[-1] + end * radii[-1] * along, end, radii[-1] * share))
        weights.append({bone_names[-1]: 1.0})
    out = []
    for p, d, r in rings:
        side = d.cross(up).normalized()
        out.append([p + (side * math.cos(k * math.tau / sides) + up * math.sin(k * math.tau / sides)) * r for k in range(sides)])
    return loft(out, m, weights, cap_end=True)


def orbit(angle, radius, z):
    return Vector((math.cos(angle) * radius, math.sin(angle) * radius, z))


def chain(start_angle, radius, z, lengths, sign):
    """Joint points of a phalanx chain whose segments are chords of the circle round the handle."""
    pts = [orbit(start_angle, radius, z)]
    a = start_angle
    for length in lengths:
        a += sign * 2.0 * math.asin(min(0.99, length / (2.0 * radius)))
        pts.append(orbit(a, radius, z))
    return pts


def build_parts():
    """Every part of the right arm, each tagged with its bones; returns bone name -> (head, tail, parent)."""
    bones = {
        "Forearm": (Vector((ARM_X, ELBOW_Y, 0.0)), Vector((ARM_X, WRIST_Y, 0.0)), None),
        "Hand": (Vector((ARM_X, WRIST_Y, 0.0)), Vector((ARM_X, 0.024, 0.0)), "Forearm"),
    }
    # Sleeve, sleeve ring and the accent cuff band.
    loft([ring_y(y, ARM_X, r * 0.9, r, verts=14) for y, r in SLEEVE], "Glove", [{"Forearm": 1.0}] * len(SLEEVE))
    bearing(SLEEVE_RING[0], SLEEVE_RING[1], SLEEVE_RING[2], "Joint", "Forearm")
    bearing(ACCENT_BAND[0], ACCENT_BAND[1], ACCENT_BAND[2], "Accent", "Forearm")
    # Ribbed wrist boot: the bend spreads over its whole length.
    rings, weights = [], []
    steps = BOOT_RIBS * 3
    for i in range(steps + 1):
        t = i / steps
        y = BOOT[0] + (BOOT[1] - BOOT[0]) * t
        r = (BOOT_R[0] if i % 3 == 0 else BOOT_R[1]) + 0.002 * t
        rings.append(ring_y(y, ARM_X, r * 0.94, r, verts=16))
        k = smooth(t)
        weights.append({"Hand": 1.0 - k, "Forearm": k})
    loft(rings, "Pad", weights)
    bearing(GLOVE_RING[0], GLOVE_RING[1], GLOVE_RING[2], "Joint", "Hand")
    # Palm, armoured back of the hand and the knuckle guard.
    loft([ring_y(y, cx, rx, rz, cz, verts=18, power=2.9) for y, cx, rx, rz, cz in PALM], "Glove",
         [{"Hand": 1.0}] * len(PALM), cap_end=True)
    box((0.0565, -0.028, 0.001), ((1, 0.07, 0), (-0.07, 1, 0), (0, 0, 1)), (0.007, 0.042, 0.054), "Glove", "Hand", 0.0032)
    box((0.0600, -0.030, 0.001), ((1, 0.07, 0), (-0.07, 1, 0), (0, 0, 1)), (0.004, 0.022, 0.026), "Joint", "Hand", 0.0015, 1)
    box((0.0535, 0.006, 0.0), ((1, 0.25, 0), (-0.25, 1, 0), (0, 0, 1)), (0.009, 0.017, 0.082), "Pad", "Hand", 0.004)
    # Fingers: rooted inside the palm, chords round the handle, guards on the outside of the first two bones.
    for name, z, ls, rs in FINGERS:
        pts = chain(KNUCKLE_ANGLE, FINGER_ORBIT, z, [x * ls for x in PHALANGES], 1.0)
        r = FINGER_R * rs
        names = []
        parent = "Hand"
        for i in range(3):
            bone = "%s%d" % (name, i + 1)
            bones[bone] = (pts[i], pts[i + 1], parent)
            parent = bone
            names.append(bone)
        root = pts[0] + Vector((0.004, -0.016, 0.0))
        digit([root] + pts, [r * 1.02, r * 1.08, r, r * 0.95, r * 0.88], ["Hand"] + names, "Glove")
        for i in range(2):
            mid = (pts[i] + pts[i + 1]) * 0.5
            along = (pts[i + 1] - pts[i]).normalized()
            out = Vector((along.y, -along.x, 0.0))
            if out.dot(mid) < 0.0:
                out = -out
            box(mid + out * r * 0.96, (out, along, (0, 0, 1)), (0.005, (pts[i + 1] - pts[i]).length * 0.56, r * 1.35),
                "Pad", names[i], 0.0018, 1)
    # Thumb wraps the other way, over the back of the handle, out of the ball of the hand.
    pts = chain(THUMB_ANGLE, THUMB_ORBIT, THUMB_HEIGHT, THUMB_PHALANGES, -1.0)
    names = []
    parent = "Hand"
    for i in range(2):
        bone = "Thumb%d" % (i + 1)
        bones[bone] = (pts[i], pts[i + 1], parent)
        parent = bone
        names.append(bone)
    digit([Vector((0.043, -0.044, 0.014)), pts[0], pts[1], pts[2]], [0.016, THUMB_R * 1.25, THUMB_R * 1.02, THUMB_R * 0.9],
          ["Hand"] + names, "Glove", sides=10)
    return bones


def join_arm(name, side):
    """Joins all parts into one mesh with a vertex group per bone (suffix _R / _L)."""
    objs = []
    for obj, bone in PARTS:
        per_vertex = [{bone: 1.0}] * len(obj.data.vertices) if isinstance(bone, str) else bone
        for i, w in enumerate(per_vertex):
            for b, share in w.items():
                if share > 0.001:
                    key = "%s_%s" % (b, side)
                    g = obj.vertex_groups.get(key) or obj.vertex_groups.new(name=key)
                    g.add([i], share, "REPLACE")
        objs.append(obj)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    mesh = bpy.context.active_object
    mesh.name = name + "Mesh"
    mesh.data.name = name + "Mesh"
    PARTS.clear()
    contact_shading(mesh)
    return mesh


def contact_shading(obj):
    """Vertex colours: how enclosed each point is, from short rays over its hemisphere (white = open)."""
    me = obj.data
    tree = BVHTree.FromPolygons([v.co for v in me.vertices], [p.vertices for p in me.polygons])
    dirs = []
    for i in range(AO_RAYS):
        z = 1.0 - 2.0 * (i + 0.5) / AO_RAYS
        a = i * math.pi * (3.0 - math.sqrt(5.0))
        q = math.sqrt(1.0 - z * z)
        dirs.append(Vector((math.cos(a) * q, math.sin(a) * q, z)))
    layer = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    for v in me.vertices:
        total, blocked = 0.0, 0.0
        for d in dirs:
            c = d.dot(v.normal)
            if c <= 0.05:
                continue
            total += c
            hit = tree.ray_cast(v.co + v.normal * 0.0008, d, AO_REACH)
            if hit[0] is not None:
                blocked += c * (1.0 - hit[3] / AO_REACH)
        shade = 1.0 - AO_STRENGTH * blocked / max(total, 0.001)
        layer.data[v.index].color = (shade, shade, shade, 1.0)
    me.color_attributes.active_color = layer


def mirror_mesh(src, name):
    """A copy of the right arm mesh mirrored in X (faces flipped so they still face out), groups _R -> _L."""
    obj = src.copy()
    obj.data = src.data.copy()
    obj.name = name + "Mesh"
    obj.data.name = name + "Mesh"
    bpy.context.scene.collection.objects.link(obj)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for v in bm.verts:
        v.co.x = -v.co.x
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    for g in obj.vertex_groups:
        g.name = g.name[:-2] + "_L"
    return obj


def make_armature(name, side, bones, mirror):
    arm = bpy.data.armatures.new(name)
    rig = bpy.data.objects.new(name, arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    sx = -1.0 if mirror else 1.0
    for bone, (head, tail, _parent) in bones.items():
        b = arm.edit_bones.new("%s_%s" % (bone, side))
        b.head = (head.x * sx, head.y, head.z)
        b.tail = (tail.x * sx, tail.y, tail.z)
        b.roll = 0.0
    for bone, (_head, _tail, parent) in bones.items():
        if parent is not None:
            arm.edit_bones["%s_%s" % (bone, side)].parent = arm.edit_bones["%s_%s" % (parent, side)]
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig


def bind(mesh, rig):
    mesh.parent = rig
    mod = mesh.modifiers.new("Armature", "ARMATURE")
    mod.object = rig


def tri_count(objs):
    return sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)


def render(out_dir, rigs):
    """Preview: both fists closed round a reference handle, seen from the front-right and from above."""
    os.makedirs(out_dir, exist_ok=True)
    rigs[1].location.x = -0.16
    lib.material("ref", "ref", (0.3, 0.2, 0.12), rough=0.8)
    for x in (0.0, -0.16):
        bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=HANDLE_R, depth=0.24, location=(x, 0, 0))
        bpy.context.active_object.data.materials.append(lib.MATS["ref"])
    lib.setup_render(900, 600, samples=32)
    lib.world((0.35, 0.38, 0.42), 1.0)
    lib.light("SUN", (0.4, -0.6, 1.0), 3.0)
    for view, loc in (("front", (0.25, 0.45, 0.22)), ("top", (0.02, 0.0, 0.6)), ("back", (0.3, -0.5, 0.25))):
        lib.camera(loc, (-0.06, -0.05, 0.0), lens=40)
        lib.render(os.path.join(out_dir, "fp_arms_%s.png" % view))


def main():
    a = lib.args()
    lib.reset()
    make_materials()
    bones = build_parts()
    right = join_arm("ArmR", "R")
    left = mirror_mesh(right, "ArmL")
    rig_r = make_armature("ArmR", "R", bones, False)
    rig_l = make_armature("ArmL", "L", bones, True)
    bind(right, rig_r)
    bind(left, rig_l)
    tris = tri_count([right, left])
    print("FP ARMS tris %d (budget %d)" % (tris, BUDGET))
    if tris > BUDGET:
        raise SystemExit("fp_arms over the triangle budget")
    if a["out"]:
        os.makedirs(os.path.dirname(os.path.abspath(a["out"])), exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_skins=True,
                                  export_animations=False, export_yup=True)
        print("EXPORTED:", a["out"])
    if a["renders"]:
        render(a["renders"], [rig_r, rig_l])


main()
