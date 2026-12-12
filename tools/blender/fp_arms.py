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
- Two armatures, "ArmR" (bones *_R) and "ArmL" (bones *_L, the exact mirror in X). Each part is
  rigidly skinned to one bone. Rest pose = fist closed around a handle of radius HANDLE_R; the game
  opens or closes the fingers by turning the finger bones about the handle axis (Godot Y).
- Materials by name: "Glove", "Joint" (dark), "Pad" (dark rubber), "Accent" (the game swaps its colour).
- Cheap: both arms together stay under BUDGET triangles (the build fails above it).
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Vector  # noqa: E402

BUDGET = 3000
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
# Palm block (x from the handle side to the back of the hand, y wrist to knuckles, z bottom to top).
PALM_MIN = (0.021, -0.078, -0.043)
PALM_MAX = (0.056, 0.024, 0.046)
# Forearm axis and the sleeve stations along it (y, radius): wrist, bearing ring, cuff band, sleeve.
ARM_X = 0.039
WRIST_Y = -0.078
ELBOW_Y = -0.46
GLOVE_CUFF = ((-0.07, 0.034), (-0.1, 0.038))
JOINT_RING = (-0.1, -0.122, 0.042)
ACCENT_BAND = (-0.127, -0.152, 0.046)
SLEEVE = ((-0.122, 0.043), (-0.2, 0.045), (-0.32, 0.048), (ELBOW_Y, 0.051))

GLOVE = (0.86, 0.86, 0.83)
JOINT = (0.13, 0.135, 0.15)
PAD = (0.07, 0.07, 0.08)
ACCENT = (0.93, 0.45, 0.15)   # SuitPalette default (orange); recoloured in game

PARTS = []   # (object, bone base name)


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


def cyl(a, b, r, m, bone, r2=None, verts=8, cap=False):
    a, b = Vector(a), Vector(b)
    d = b - a
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r if r2 is None else r2, depth=d.length,
                                    end_fill_type="NGON" if cap else "NOTHING", location=(a + b) * 0.5,
                                    rotation=d.to_track_quat("Z", "Y").to_euler())
    return _part(bpy.context.active_object, m, bone)


def sphere(center, r, m, bone, segments=6, rings=4, scale=(1.0, 1.0, 1.0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=r, location=center)
    obj = bpy.context.active_object
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _part(obj, m, bone)


def box(lo, hi, m, bone, bevel=0.008):
    lo, hi = Vector(lo), Vector(hi)
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(lo + hi) * 0.5)
    obj = bpy.context.active_object
    obj.scale = hi - lo
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = obj.modifiers.new("bevel", "BEVEL")
    mod.width = bevel
    mod.segments = 2
    mod.use_clamp_overlap = True
    obj = lib._bake_modifiers(obj)
    return _part(obj, m, bone)


def tube(stations, m, bone, verts=12, flatten=0.88):
    """A lofted sleeve along -Y at ARM_X through (y, radius) stations, slightly flattened in X."""
    bm = bmesh.new()
    rings = []
    for y, r in stations:
        ring = []
        for k in range(verts):
            a = k * math.tau / verts
            ring.append(bm.verts.new((ARM_X + math.cos(a) * r * flatten, y, math.sin(a) * r)))
        rings.append(ring)
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(verts):
            bm.faces.new((r0[k], r0[(k + 1) % verts], r1[(k + 1) % verts], r1[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("tube")
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("tube", me)
    bpy.context.scene.collection.objects.link(obj)
    return _part(obj, m, bone)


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
    """Every part of the right arm, each tagged with its bone; returns bone name -> (head, tail, parent)."""
    bones = {
        "Forearm": (Vector((ARM_X, ELBOW_Y, 0.0)), Vector((ARM_X, WRIST_Y, 0.0)), None),
        "Hand": (Vector((ARM_X, WRIST_Y, 0.0)), Vector((ARM_X, PALM_MAX[1], 0.0)), "Forearm"),
    }
    # Sleeve, bearing ring, accent cuff band.
    tube(SLEEVE, "Glove", "Forearm")
    cyl((ARM_X, JOINT_RING[0], 0), (ARM_X, JOINT_RING[1], 0), JOINT_RING[2], "Joint", "Forearm", verts=12, cap=True)
    cyl((ARM_X, ACCENT_BAND[0], 0), (ARM_X, ACCENT_BAND[1], 0), ACCENT_BAND[2], "Accent", "Forearm", verts=12)
    tube(((WRIST_Y + 0.012, 0.03),) + GLOVE_CUFF, "Glove", "Hand")
    # Palm, back-of-hand knuckle pad and the thumb's ball.
    box(PALM_MIN, PALM_MAX, "Glove", "Hand", bevel=0.012)
    box((PALM_MAX[0] - 0.004, -0.004, -0.038), (PALM_MAX[0] + 0.006, 0.02, 0.042), "Pad", "Hand", bevel=0.004)
    sphere((0.03, -0.042, 0.03), 0.024, "Glove", "Hand", segments=8, rings=5, scale=(0.85, 1.25, 1.0))
    # Fingers: chords round the handle, a knuckle ball and a rounded tip.
    for name, z, ls, rs in FINGERS:
        pts = chain(KNUCKLE_ANGLE, FINGER_ORBIT, z, [x * ls for x in PHALANGES], 1.0)
        r = FINGER_R * rs
        sphere(pts[0], r * 1.05, "Glove", "Hand")
        parent = "Hand"
        for i in range(3):
            bone = "%s%d" % (name, i + 1)
            bones[bone] = (pts[i], pts[i + 1], parent)
            parent = bone
            d = (pts[i + 1] - pts[i]).normalized()
            end = pts[i + 1] + d * (r * 0.5 if i < 2 else 0.0)
            cyl(pts[i], end, r * (1.0 - 0.06 * i), "Glove", bone)
            if i == 1:
                sphere(pts[i], r * 0.98, "Pad", bone)
        sphere(pts[3], r * 0.88, "Glove", "%s3" % name)
    # Thumb wraps the other way, over the back of the handle.
    pts = chain(THUMB_ANGLE, THUMB_ORBIT, THUMB_HEIGHT, THUMB_PHALANGES, -1.0)
    parent = "Hand"
    for i in range(2):
        bone = "Thumb%d" % (i + 1)
        bones[bone] = (pts[i], pts[i + 1], parent)
        parent = bone
        cyl(pts[i], pts[i + 1], THUMB_R * (1.0 - 0.08 * i), "Glove", bone)
        sphere(pts[i], THUMB_R, "Glove", bone)
    sphere(pts[2], THUMB_R * 0.9, "Glove", "Thumb2")
    return bones


def join_arm(name, side):
    """Joins all parts into one mesh with a vertex group per bone (suffix _R / _L)."""
    objs = []
    for obj, bone in PARTS:
        g = obj.vertex_groups.new(name="%s_%s" % (bone, side))
        g.add(range(len(obj.data.vertices)), 1.0, "REPLACE")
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
    return mesh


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
                                  export_animations=False, export_yup=True, export_colors=False)
        print("EXPORTED:", a["out"])
    if a["renders"]:
        render(a["renders"], [rig_r, rig_l])


main()
