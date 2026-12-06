"""Builds the Stalker creature model in Blender and exports it for Godot.

Run headless (Blender 4.x):
    blender -b -P tools/blender/stalker.py -- --out assets/models/creatures/stalker.glb --renders DIR

Design follows docs/concept/12_creature_stalker.jpeg: dark armoured six-legged predator, glowing cyan
spines along the back, a long low head with teeth, a curled tail.

Axes: Blender +Y is the creature's front (Godot -Z after glTF export), +Z is up. The origin is the body
centre, which the game keeps `hover` (0.8 m) above the ground, so the feet sit at z = -0.8.
Separate objects so the game can animate them: Body, Tail, Jaw and Leg_<pair>_<L|R>, each with its
origin at its pivot (hip, tail root, jaw hinge). Pair 0 is the front pair.
"""

import math
import os
import sys

import bpy
from mathutils import Vector

FOOT_Z = -0.8
LEG_PAIR_Y = [0.55, 0.0, -0.5]


def args() -> dict:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = {"out": "", "renders": ""}
    for i in range(0, len(argv) - 1, 2):
        out[argv[i].lstrip("-")] = argv[i + 1]
    return out


# --- materials ------------------------------------------------------------------------------------

def material(name, color, rough=0.5, metal=0.0, emit=None, strength=0.0, coat=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1.0)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Coat Weight"].default_value = coat
    if emit:
        p.inputs["Emission Color"].default_value = (*emit, 1.0)
        p.inputs["Emission Strength"].default_value = strength
    return m


MATS = {}


def make_materials():
    MATS["skin"] = material("StalkerSkin", (0.022, 0.03, 0.038), rough=0.62, coat=0.05)
    MATS["armor"] = material("StalkerArmor", (0.045, 0.07, 0.085), rough=0.42, metal=0.1, coat=0.15)
    MATS["glow"] = material("StalkerGlow", (0.03, 0.45, 0.42), rough=0.4, emit=(0.08, 0.95, 0.8), strength=2.5)
    MATS["bone"] = material("StalkerBone", (0.62, 0.6, 0.52), rough=0.35)
    MATS["claw"] = material("StalkerClaw", (0.015, 0.015, 0.02), rough=0.2, coat=0.8)


# --- primitives -----------------------------------------------------------------------------------

def _link(obj, mat):
    bpy.context.scene.collection.objects.link(obj)
    obj.data.materials.append(MATS[mat])
    return obj


def skin_chain(points, radii, mat, subdiv=2):
    """A smooth organic tube through `points` with per-point (width, height) radii."""
    me = bpy.data.meshes.new("chain")
    me.from_pydata([Vector(p) for p in points], [(i, i + 1) for i in range(len(points) - 1)], [])
    obj = bpy.data.objects.new("chain", me)
    bpy.context.scene.collection.objects.link(obj)
    skin = obj.modifiers.new("skin", "SKIN")
    skin.use_smooth_shade = True
    for i, r in enumerate(radii):
        rr = r if isinstance(r, tuple) else (r, r)
        me.skin_vertices[0].data[i].radius = rr
    me.skin_vertices[0].data[0].use_root = True
    sub = obj.modifiers.new("sub", "SUBSURF")
    sub.levels = subdiv
    sub.render_levels = subdiv
    dg = bpy.context.evaluated_depsgraph_get()
    baked = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
    bpy.data.objects.remove(obj)
    out = bpy.data.objects.new("chain", baked)
    return _link(out, mat)


def cone(base, tip, radius, mat, verts=8):
    base, tip = Vector(base), Vector(tip)
    d = tip - base
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=radius, radius2=0.0, depth=d.length,
                                    location=(base + tip) * 0.5,
                                    rotation=d.to_track_quat("Z", "Y").to_euler())
    obj = bpy.context.active_object
    obj.data.materials.append(MATS[mat])
    bpy.ops.object.shade_smooth()
    return obj


def blob(center, scale, mat, pitch=0.0, roll=0.0, yaw=0.0):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=1.0, location=center,
                                         rotation=(pitch, roll, yaw))
    obj = bpy.context.active_object
    obj.scale = scale
    obj.data.materials.append(MATS[mat])
    bpy.ops.object.shade_smooth()
    return obj


def join(objs, name, pivot):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    obj.data.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.context.scene.cursor.location = pivot
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    return obj


def lerp_path(points, y):
    """z and index-blend along a chain that runs in +Y, for placing things on the back."""
    for a, b in zip(points, points[1:]):
        if a[1] <= y <= b[1]:
            t = (y - a[1]) / (b[1] - a[1])
            return a[2] + (b[2] - a[2]) * t, t, a, b
    return points[-1][2], 0.0, points[-1], points[-1]


# --- the creature ---------------------------------------------------------------------------------

BODY = [(0, -0.62, 0.10), (0, -0.3, 0.2), (0, 0.05, 0.26), (0, 0.42, 0.3), (0, 0.72, 0.24),
        (0, 0.95, 0.13), (0, 1.1, 0.1)]
BODY_R = [(0.2, 0.18), (0.25, 0.23), (0.28, 0.27), (0.3, 0.3), (0.24, 0.24), (0.13, 0.13), (0.12, 0.12)]


def body_radius_at(y):
    for (a, ra), (b, rb) in zip(zip(BODY, BODY_R), zip(BODY[1:], BODY_R[1:])):
        if a[1] <= y <= b[1]:
            t = (y - a[1]) / (b[1] - a[1])
            return ra[0] + (rb[0] - ra[0]) * t, ra[1] + (rb[1] - ra[1]) * t
    return BODY_R[-1]


def build_body():
    parts = [skin_chain(BODY, BODY_R, "skin")]
    # Head: long, low, slightly drooping snout.
    head = [(0, 1.05, 0.13), (0, 1.25, 0.16), (0, 1.45, 0.12), (0, 1.66, 0.06), (0, 1.78, 0.03)]
    head_r = [(0.15, 0.14), (0.16, 0.13), (0.12, 0.1), (0.08, 0.065), (0.04, 0.035)]
    parts.append(skin_chain(head, head_r, "armor"))
    # Back plates with glowing spines, biggest over the shoulders.
    n = 10
    for i in range(n):
        y = -0.55 + i * (1.55 / (n - 1))
        z, _, a, b = lerp_path(BODY, y)
        rx, rz = body_radius_at(y)
        top = z + rz * 0.92
        pitch = -math.atan2(b[2] - a[2], b[1] - a[1]) if b != a else 0.0
        parts.append(blob((0, y, top - 0.01), (rx * 0.85, 0.14, 0.045), "armor", pitch=pitch))
        h = 0.12 + 0.24 * math.sin(math.pi * (i + 1) / (n + 1)) ** 1.5
        parts.append(cone((0, y + 0.02, top + 0.02), (0, y - 0.12, top + h), 0.045, "glow"))
        for s in (-1, 1):
            parts.append(cone((s * rx * 0.55, y, top - 0.02), (s * rx * 0.95, y - 0.1, top + h * 0.45),
                              0.025, "glow", verts=6))
    # Rib armour on the flanks, with glowing seams underneath.
    for i in range(7):
        y = -0.45 + i * 0.17
        z, _, _, _ = lerp_path(BODY, y)
        rx, rz = body_radius_at(y)
        for s in (-1, 1):
            for row, (h, tilt) in enumerate(((0.45, 0.6), (0.0, 0.15))):
                parts.append(blob((s * rx * (0.82 if row == 0 else 0.93), y, z + rz * h),
                                  (0.03, 0.1, rz * 0.32), "armor", roll=s * tilt))
            if i % 2 == 1:
                parts.append(blob((s * rx * 0.94, y + 0.08, z + rz * 0.22), (0.01, 0.03, 0.025), "glow"))
    # Head armour, crest horns, heat-pit "eyes", upper teeth.
    parts.append(blob((0, 1.3, 0.24), (0.11, 0.22, 0.045), "armor", pitch=0.12))
    for s in (-1, 1):
        parts.append(blob((s * 0.1, 1.3, 0.21), (0.05, 0.13, 0.035), "armor", pitch=0.1, yaw=s * 0.15))
    for s in (-1, 1):
        parts.append(cone((s * 0.08, 1.12, 0.22), (s * 0.14, 0.88, 0.44), 0.04, "armor"))
        parts.append(cone((s * 0.12, 1.02, 0.15), (s * 0.24, 0.84, 0.26), 0.03, "armor"))
        for k in range(3):
            parts.append(blob((s * (0.115 - k * 0.012), 1.36 + k * 0.07, 0.15 - k * 0.025),
                              (0.016, 0.016, 0.012), "glow"))
        for k in range(6):
            y = 1.28 + k * 0.08
            parts.append(cone((s * (0.085 - k * 0.008), y, 0.02 - k * 0.006),
                              (s * (0.08 - k * 0.008), y + 0.01, -0.06 - k * 0.004), 0.014, "bone", verts=6))
    return join(parts, "Body", (0, 0, 0))


def build_jaw():
    pivot = (0, 1.1, 0.06)
    pts = [(0, 1.1, 0.02), (0, 1.35, -0.03), (0, 1.58, -0.02), (0, 1.7, 0.0)]
    rad = [(0.11, 0.06), (0.1, 0.055), (0.07, 0.04), (0.035, 0.025)]
    parts = [skin_chain(pts, rad, "armor")]
    for s in (-1, 1):
        for k in range(5):
            y = 1.32 + k * 0.08
            parts.append(cone((s * (0.07 - k * 0.008), y, -0.0 - k * 0.004),
                              (s * (0.066 - k * 0.008), y - 0.01, 0.07 - k * 0.004), 0.013, "bone", verts=6))
    return join(parts, "Jaw", pivot)


def build_tail():
    pivot = (0, -0.6, 0.1)
    pts = [(0, -0.42, 0.13), (0, -0.7, 0.09), (0, -1.0, 0.05), (0, -1.45, 0.04), (0, -1.85, 0.12), (0, -2.15, 0.32),
           (0, -2.25, 0.52), (0, -2.15, 0.64)]
    rad = [(0.2, 0.18), 0.16, 0.14, 0.11, 0.08, 0.06, 0.045, 0.03]
    parts = [skin_chain(pts, rad, "skin")]
    for i, (y, z, r) in enumerate([(-0.85, 0.08, 0.15), (-1.15, 0.05, 0.12), (-1.45, 0.05, 0.1),
                                   (-1.72, 0.09, 0.08)]):
        top = z + r * 0.9
        parts.append(blob((0, y, top), (r * 0.9, 0.12, 0.04), "armor"))
        parts.append(cone((0, y, top), (0, y - 0.1, top + 0.14 - i * 0.025), 0.03, "glow", verts=6))
    # Curled tip spike.
    parts.append(cone((0, -2.15, 0.64), (0, -1.98, 0.72), 0.03, "claw"))
    return join(parts, "Tail", pivot)


def build_leg(pair, side):
    """Digitigrade leg: thigh down and forward, shin back to the hock, then down to clawed toes."""
    y = LEG_PAIR_Y[pair]
    s = 1 if side == "L" else -1
    knee_fwd = (0.2, 0.12, 0.1)[pair]
    spread = (0.36, 0.44, 0.38)[pair]
    hip = (s * 0.2, y, 0.02)
    pts = [hip, (s * (spread - 0.06), y + knee_fwd * 0.5, -0.15), (s * spread, y + knee_fwd, -0.33),
           (s * (spread + 0.04), y - 0.06, -0.6), (s * (spread + 0.05), y + 0.04, FOOT_Z + 0.04)]
    rad = [0.12, 0.085, 0.052, 0.038, 0.034]
    parts = [skin_chain(pts, rad, "skin", subdiv=2)]
    knee, hock, foot = Vector(pts[2]), Vector(pts[3]), Vector(pts[4])
    parts.append(blob(tuple(knee + Vector((s * 0.015, 0.01, 0))), (0.05, 0.07, 0.05), "armor"))
    thigh_mid = (Vector(pts[0]) + Vector(pts[2])) * 0.5
    parts.append(blob(tuple(thigh_mid + Vector((s * 0.05, 0, 0.02))), (0.03, 0.08, 0.1), "armor",
                      roll=s * 0.35))
    shin_mid = (knee + hock) * 0.5
    parts.append(blob(tuple(shin_mid + Vector((s * 0.02, -0.02, 0))), (0.03, 0.04, 0.13), "armor"))
    parts.append(cone(tuple(hock), tuple(hock + Vector((0, -0.13, 0.04))), 0.025, "claw", verts=6))
    for dx in (-0.045, 0.0, 0.045):
        base = foot + Vector((dx, 0.02, 0.0))
        parts.append(cone(tuple(base), tuple(base + Vector((dx * 0.8, 0.22 if pair == 0 else 0.16, -0.06))),
                          0.022, "claw", verts=6))
    return join(parts, "Leg_%d_%s" % (pair, side), hip)


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    make_materials()
    objs = [build_body(), build_jaw(), build_tail()]
    for pair in range(3):
        for side in ("L", "R"):
            objs.append(build_leg(pair, side))
    return objs


# --- preview renders ------------------------------------------------------------------------------

def setup_render(w, h):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 128
    sc.cycles.use_denoising = False  # the apt build of Blender has no OpenImageDenoise
    sc.render.resolution_x = w
    sc.render.resolution_y = h
    sc.view_settings.view_transform = "AgX"
    if sc.world is None:
        sc.world = bpy.data.worlds.new("World")
    sc.world.use_nodes = True


def world(color, strength):
    bg = bpy.context.scene.world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (*color, 1.0)
    bg.inputs["Strength"].default_value = strength


def camera(loc, target, ortho=None, lens=50):
    cam_data = bpy.data.cameras.new("cam")
    if ortho:
        cam_data.type = "ORTHO"
        cam_data.ortho_scale = ortho
    else:
        cam_data.lens = lens
    cam = bpy.data.objects.new("cam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = cam
    return cam


def light(kind, loc, energy, color=(1, 1, 1), target=(0, 0, 0), size=1.0):
    data = bpy.data.lights.new(kind, kind)
    data.energy = energy
    data.color = color
    if kind == "AREA":
        data.size = size
    obj = bpy.data.objects.new(kind, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    return obj


def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def render_previews(out_dir):
    os.makedirs(out_dir, exist_ok=True)
    setup_render(900, 640)
    # Turnaround: flat studio light on grey.
    world((0.18, 0.18, 0.19), 1.0)
    lights = [light("SUN", (3, 2, 5), 2.5), light("SUN", (-4, -3, 2), 0.8, (0.8, 0.9, 1.0))]
    views = {
        "side": ((7, 0.2, 0.1), (0, -0.2, 0.0), 5.2),
        "front": ((0, 7, 0.1), (0, 0, 0.0), 3.2),
        "top": ((0, -0.2, 7), (0, -0.2, 0), 5.2),
        "three_quarter": ((4.2, 4.2, 2.2), (0, -0.1, 0.0), None),
    }
    for name, (loc, target, ortho) in views.items():
        cam = camera(loc, target, ortho=ortho, lens=55)
        if name == "top":
            cam.rotation_euler = (0, 0, 0)
        render(os.path.join(out_dir, "stalker_%s.png" % name))
        bpy.data.objects.remove(cam)
    for l in lights:
        bpy.data.objects.remove(l)
    # Night mood shot: moonlight, cyan rim, dark ground.
    world((0.006, 0.01, 0.02), 1.0)
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, FOOT_Z))
    ground = bpy.context.active_object
    ground.data.materials.append(material("Ground", (0.02, 0.05, 0.05), rough=0.9))
    light("SUN", (-3, 4, 5), 0.6, (0.6, 0.7, 1.0))
    light("AREA", (-2.5, -2.5, 1.5), 120, (0.2, 1.0, 0.9), target=(0, 0, 0.3), size=2.0)
    light("AREA", (3, 3, 2), 60, (0.7, 0.8, 1.0), target=(0, 0.5, 0.2), size=3.0)
    camera((3.2, 3.6, 0.2), (0, 0.2, 0.15), lens=40)
    bpy.context.scene.render.resolution_x = 1280
    bpy.context.scene.render.resolution_y = 720
    render(os.path.join(out_dir, "stalker_night.png"))


def main():
    a = args()
    objs = build()
    tris = sum(len(o.data.polygons) for o in objs)
    print("STALKER faces:", tris)
    if a["out"]:
        os.makedirs(os.path.dirname(os.path.abspath(a["out"])), exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=a["out"], export_format="GLB", export_apply=True,
                                  export_yup=True)
        print("STALKER exported:", a["out"])
    if a["renders"]:
        render_previews(a["renders"])


main()
