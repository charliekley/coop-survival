"""Builds the Stalker creature model in Blender and exports it for Godot.

Run headless (Blender 4.x, with python3-numpy for the glTF exporter):
    blender -b -P tools/blender/stalker.py -- --out assets/models/creatures/stalker.glb --renders DIR

Design follows docs/concept/12_creature_stalker.jpeg: dark armoured six-legged predator, overlapping
carapace plates with curved glowing cyan spines, a long low head full of teeth, a curled tail.

The origin is the body centre, which the game keeps `hover` (0.8 m) above the ground, so the feet sit
at z = -0.8. Separate objects so the game can animate them: Body, Tail, Jaw and Leg_<pair>_<L|R>, each
with its origin at its pivot (hip, tail root, jaw hinge). Pair 0 is the front pair.
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
from lib import blob, shell, skin_chain, spike  # noqa: E402
from mathutils import Vector  # noqa: E402

FOOT_Z = -0.8
LEG_PAIR_Y = [0.55, 0.0, -0.5]

BODY = [(0, -0.62, 0.10), (0, -0.3, 0.2), (0, 0.05, 0.26), (0, 0.42, 0.3), (0, 0.72, 0.24),
        (0, 0.95, 0.13), (0, 1.1, 0.1)]
BODY_R = [(0.2, 0.18), (0.25, 0.23), (0.28, 0.27), (0.3, 0.3), (0.24, 0.24), (0.13, 0.13), (0.12, 0.12)]
SKIN_DETAIL = [("scales", 0.016), ("wrinkle", 0.01)]
FINE_DETAIL = [("fine_scales", 0.005)]


def make_materials():
    lib.material("skin", "StalkerSkin", (0.028, 0.038, 0.048), rough=0.58, coat=0.1)
    lib.material("armor", "StalkerArmor", (0.05, 0.075, 0.09), rough=0.38, metal=0.1, coat=0.35)
    lib.material("glow", "StalkerGlow", (0.02, 0.22, 0.22), rough=0.3, emit=(0.05, 0.85, 0.72), strength=1.6, coat=0.6)
    lib.material("bone", "StalkerBone", (0.6, 0.57, 0.48), rough=0.35)
    lib.material("claw", "StalkerClaw", (0.015, 0.015, 0.02), rough=0.22, coat=0.8)
    lib.material("gum", "StalkerGum", (0.14, 0.025, 0.035), rough=0.3, coat=0.6)
    lib.texture("scales", "VORONOI", 0.035)
    lib.texture("fine_scales", "VORONOI", 0.015)
    lib.texture("wrinkle", "CLOUDS", 0.06, noise_depth=3)


def lerp_path(points, y):
    for a, b in zip(points, points[1:]):
        if a[1] <= y <= b[1]:
            t = (y - a[1]) / (b[1] - a[1])
            return a[2] + (b[2] - a[2]) * t, a, b
    return points[-1][2], points[-1], points[-1]


def body_radius_at(y):
    for (a, ra), (b, rb) in zip(zip(BODY, BODY_R), zip(BODY[1:], BODY_R[1:])):
        if a[1] <= y <= b[1]:
            t = (y - a[1]) / (b[1] - a[1])
            return ra[0] + (rb[0] - ra[0]) * t, ra[1] + (rb[1] - ra[1]) * t
    return BODY_R[-1]


def build_body():
    parts = [skin_chain(BODY, BODY_R, "skin", subdiv=3, detail=SKIN_DETAIL)]
    # Head: long, low skull; slightly drooping snout.
    head = [(0, 1.05, 0.13), (0, 1.25, 0.16), (0, 1.45, 0.12), (0, 1.66, 0.06), (0, 1.78, 0.03)]
    head_r = [(0.15, 0.14), (0.16, 0.13), (0.12, 0.1), (0.08, 0.065), (0.04, 0.035)]
    parts.append(skin_chain(head, head_r, "skin", subdiv=3, detail=FINE_DETAIL))
    # Overlapping carapace plates down the spine, each with a curved glowing spine.
    n = 11
    for i in range(n):
        y = -0.55 + i * (1.55 / (n - 1))
        z, a, b = lerp_path(BODY, y)
        rx, rz = body_radius_at(y)
        top = z + rz * 0.78
        slope = math.atan2(b[2] - a[2], b[1] - a[1]) if b != a else 0.0
        parts.append(shell((0, y, top), (rx * 0.95, 0.17, 0.13), "armor", pitch=-slope + 0.18,
                           thickness=0.018, cut=0.05))
        h = 0.1 + 0.26 * math.sin(math.pi * (i + 1) / (n + 1)) ** 1.5
        crest = top + 0.12
        parts.append(spike((0, y + 0.03, crest - 0.02), (0, y - 0.13, crest + h), 0.042, "glow",
                           bend=(0, 0.035, 0.02)))
        for s in (-1, 1):
            parts.append(spike((s * rx * 0.5, y, crest - 0.05), (s * rx * 0.95, y - 0.1, crest + h * 0.4),
                               0.022, "glow", bend=(0, 0.02, 0.01), segments=3))
    # Flank scutes in two rows, with glowing seams between them.
    for i in range(8):
        y = -0.48 + i * 0.16
        z, _, _ = lerp_path(BODY, y)
        rx, rz = body_radius_at(y)
        for s in (-1, 1):
            for row, (h, tilt) in enumerate(((0.38, 0.55), (-0.05, 0.1))):
                parts.append(shell((s * rx * (0.78 if row == 0 else 0.9), y, z + rz * h),
                                   (rz * 0.3, 0.1, 0.05), "armor",
                                   roll=s * (math.pi * 0.5 - tilt), thickness=0.01, cut=0.1))
            if i % 2 == 1:
                parts.append(blob((s * rx * 0.95, y + 0.08, z + rz * 0.18), (0.01, 0.028, 0.022), "glow"))
    # Skull plates, brow ridges, cheek plates, crest horns.
    parts.append(shell((0, 1.3, 0.2), (0.12, 0.24, 0.07), "armor", pitch=0.12, thickness=0.014))
    for s in (-1, 1):
        parts.append(shell((s * 0.095, 1.3, 0.19), (0.06, 0.14, 0.045), "armor", pitch=0.1, yaw=s * 0.15,
                           roll=s * 0.35, thickness=0.01))
        parts.append(shell((s * 0.13, 1.18, 0.09), (0.05, 0.11, 0.05), "armor", roll=s * 1.2,
                           thickness=0.01, cut=0.1))
        parts.append(spike((s * 0.08, 1.12, 0.2), (s * 0.15, 0.86, 0.44), 0.042, "armor",
                           bend=(s * 0.02, 0.03, -0.04)))
        parts.append(spike((s * 0.12, 1.02, 0.14), (s * 0.26, 0.82, 0.25), 0.03, "armor",
                           bend=(0, 0.02, -0.03)))
        # Heat pits (the "eyes") and nostrils.
        for k in range(3):
            parts.append(blob((s * (0.112 - k * 0.012), 1.36 + k * 0.07, 0.148 - k * 0.025),
                              (0.016, 0.016, 0.012), "glow"))
        parts.append(blob((s * 0.03, 1.77, 0.055), (0.012, 0.02, 0.008), "gum"))
        # Upper gum and teeth, curving back.
        parts.append(blob((s * 0.07, 1.48, 0.0), (0.022, 0.22, 0.025), "gum", pitch=0.2))
        for k in range(8):
            y = 1.26 + k * 0.065
            x = s * (0.088 - k * 0.0075)
            zt = 0.015 - k * 0.006
            parts.append(spike((x, y, zt), (x * 0.95, y - 0.012, zt - 0.075 + k * 0.003), 0.013, "bone",
                               bend=(0, -0.008, 0), segments=3))
    return lib.join(parts, "Body", (0, 0, 0))


def build_jaw():
    pivot = (0, 1.1, 0.06)
    pts = [(0, 1.1, 0.02), (0, 1.35, -0.03), (0, 1.58, -0.02), (0, 1.7, 0.0)]
    rad = [(0.11, 0.06), (0.1, 0.055), (0.07, 0.04), (0.035, 0.025)]
    parts = [skin_chain(pts, rad, "skin", subdiv=3, detail=FINE_DETAIL)]
    parts.append(blob((0, 1.42, 0.015), (0.06, 0.25, 0.02), "gum"))
    for s in (-1, 1):
        parts.append(shell((s * 0.07, 1.3, -0.04), (0.05, 0.16, 0.04), "armor", roll=s * 1.9,
                           thickness=0.008, cut=0.1))
        for k in range(7):
            y = 1.3 + k * 0.06
            x = s * (0.07 - k * 0.007)
            zt = 0.0 - k * 0.004
            parts.append(spike((x, y, zt), (x * 0.95, y - 0.012, zt + 0.07 - k * 0.003), 0.012, "bone",
                               bend=(0, -0.008, 0), segments=3))
    return lib.join(parts, "Jaw", pivot)


def build_tail():
    pivot = (0, -0.6, 0.1)
    pts = [(0, -0.42, 0.13), (0, -0.7, 0.09), (0, -1.0, 0.05), (0, -1.45, 0.04), (0, -1.85, 0.12),
           (0, -2.15, 0.32), (0, -2.25, 0.52), (0, -2.15, 0.64)]
    rad = [(0.2, 0.18), 0.16, 0.14, 0.11, 0.08, 0.06, 0.045, 0.03]
    parts = [skin_chain(pts, rad, "skin", subdiv=3, detail=SKIN_DETAIL)]
    for i, (y, z, r) in enumerate([(-0.78, 0.09, 0.16), (-1.02, 0.06, 0.14), (-1.26, 0.05, 0.12),
                                   (-1.5, 0.05, 0.1), (-1.74, 0.09, 0.08)]):
        top = z + r * 0.72
        parts.append(shell((0, y, top), (r * 0.95, 0.13, 0.08), "armor", pitch=0.15, thickness=0.012,
                           cut=0.05))
        parts.append(spike((0, y, top + 0.06), (0, y - 0.11, top + 0.2 - i * 0.025), 0.028, "glow",
                           bend=(0, 0.02, 0.01), segments=3))
    parts.append(spike((0, -2.15, 0.64), (0, -1.96, 0.74), 0.032, "claw", bend=(0, 0, 0.03)))
    return lib.join(parts, "Tail", pivot)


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
    parts = [skin_chain(pts, rad, "skin", subdiv=2, detail=FINE_DETAIL)]
    knee, hock, foot = Vector(pts[2]), Vector(pts[3]), Vector(pts[4])
    thigh_mid = (Vector(pts[0]) + knee) * 0.5
    parts.append(shell(tuple(thigh_mid + Vector((s * 0.06, 0, 0.02))), (0.09, 0.11, 0.05), "armor",
                       roll=s * 1.25, thickness=0.01, cut=0.05))
    parts.append(shell(tuple(knee + Vector((s * 0.02, 0.025, 0.01))), (0.05, 0.06, 0.04), "armor",
                       pitch=-0.9, thickness=0.008))
    shin_mid = (knee + hock) * 0.5
    parts.append(shell(tuple(shin_mid + Vector((s * 0.015, 0.03, 0))), (0.035, 0.15, 0.03), "armor",
                       pitch=-1.35, thickness=0.008, cut=0.1))
    parts.append(spike(tuple(hock), tuple(hock + Vector((0, -0.14, 0.05))), 0.024, "claw",
                       bend=(0, 0, -0.02), segments=3))
    for dx in (-0.045, 0.0, 0.045):
        base = foot + Vector((dx, 0.02, 0.0))
        reach = 0.22 if pair == 0 else 0.16
        parts.append(spike(tuple(base), tuple(base + Vector((dx * 0.8, reach, -0.07))), 0.022, "claw",
                           bend=(0, 0, 0.04), segments=4))
    return lib.join(parts, "Leg_%d_%s" % (pair, side), hip)


def build():
    lib.reset()
    make_materials()
    objs = [build_body(), build_jaw(), build_tail()]
    for pair in range(3):
        for side in ("L", "R"):
            objs.append(build_leg(pair, side))
    return objs


def render_previews(out_dir):
    import bpy
    os.makedirs(out_dir, exist_ok=True)
    lib.use_vertex_ao_in_renders()
    lib.setup_render(900, 640)
    lib.world((0.18, 0.18, 0.19), 1.0)
    lights = [lib.light("SUN", (3, 2, 5), 2.5), lib.light("SUN", (-4, -3, 2), 0.8, (0.8, 0.9, 1.0))]
    views = {
        "side": ((7, 0.2, 0.1), (0, -0.2, 0.0), 5.2),
        "front": ((0, 7, 0.1), (0, 0, 0.0), 3.2),
        "top": ((0, -0.2, 7), (0, -0.2, 0), 5.2),
        "three_quarter": ((4.2, 4.2, 2.2), (0, -0.1, 0.0), None),
        "head": ((1.6, 2.6, 0.6), (0, 1.3, 0.1), None),
    }
    for name, (loc, target, ortho) in views.items():
        cam = lib.camera(loc, target, ortho=ortho, lens=55)
        if name == "top":
            cam.rotation_euler = (0, 0, 0)
        lib.render(os.path.join(out_dir, "stalker_%s.png" % name))
        bpy.data.objects.remove(cam)
    for obj in lights:
        bpy.data.objects.remove(obj)
    lib.world((0.006, 0.01, 0.02), 1.0)
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, FOOT_Z))
    ground = bpy.context.active_object
    ground.data.materials.append(lib.material("ground", "Ground", (0.02, 0.05, 0.05), rough=0.9))
    lib.light("SUN", (-3, 4, 5), 0.6, (0.6, 0.7, 1.0))
    lib.light("AREA", (-2.5, -2.5, 1.5), 120, (0.2, 1.0, 0.9), target=(0, 0, 0.3), size=2.0)
    lib.light("AREA", (3, 3, 2), 60, (0.7, 0.8, 1.0), target=(0, 0.5, 0.2), size=3.0)
    lib.camera((3.2, 3.6, 0.2), (0, 0.2, 0.15), lens=40)
    bpy.context.scene.render.resolution_x = 1280
    bpy.context.scene.render.resolution_y = 720
    lib.render(os.path.join(out_dir, "stalker_night.png"))


def main():
    a = lib.args()
    objs = build()
    lib.bake_ao(objs, distance=0.3)
    print("STALKER faces:", lib.face_count(objs))
    if a["out"]:
        lib.export_glb(a["out"])
    if a["renders"]:
        render_previews(a["renders"])


main()
