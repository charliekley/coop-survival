"""Builds the resource node models (ore veins, crystals, stones, harvestable plants, crash debris) and
exports one .glb per node id into assets/models/nodes/.

Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/nodes.py -- --out assets/models/nodes --renders DIR [--only NAME]

Same conventions as flora.py (the game draws both with the flora shader): variants V0, V1, ... with the
origin on the ground, colour attribute "Col" = sRGB albedo x baked AO with alpha = glow mask, UV.x = sway
weight. Nodes are authored at about 1 m (ResourceNode scales them 0.85..1.25) and must stay inside their
collision cylinder (NodeVisuals.collision_size) so the player can't walk into them.
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
from lib import blob, skin_chain  # noqa: E402
from flora import P, at, finish, gradient_z, lerp3, solid  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

VARIANT_SPACING = 30.0


def rock_body(center, size, detail_key="node_rock", big=0.18, small=0.05, subdiv=3, seed=0):
    """A displaced icosphere (flat-ish bottom sunk slightly below the ground)."""
    lib.texture(detail_key + "_big", "VORONOI", 0.55)
    lib.texture(detail_key + "_small", "CLOUDS", 0.18, noise_depth=2)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=1.0)
    me = bpy.data.meshes.new("rock")
    bm.to_mesh(me)
    bm.free()
    me.transform(Matrix.Diagonal((*size, 1.0)))
    obj = bpy.data.objects.new("rock", me)
    bpy.context.scene.collection.objects.link(obj)
    # Offset each variant in texture space so they don't share the same lumps.
    obj.location = Vector(center) + Vector((0, 0, 0))
    lib.displace(obj, detail_key + "_big", big)
    lib.displace(obj, detail_key + "_small", small)
    obj = lib._bake_modifiers(obj)
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def vein_mask(co, scale=2.6, width=0.16):
    """1 on thin wandering veins through the rock (ridged noise), 0 elsewhere."""
    n = noise.noise(Vector((co.x * scale, co.y * scale, co.z * scale * 1.4)))
    return max(0.0, 1.0 - abs(n) / width)


def prism(base, direction, length, radius, verts=6):
    d = Vector(direction).normalized()
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=length,
                                        location=Vector(base) + d * length * 0.5,
                                        rotation=d.to_track_quat("Z", "Y").to_euler())
    body = bpy.context.active_object
    tip = lib.cone(tuple(Vector(base) + d * length), tuple(Vector(base) + d * (length + radius * 2.0)), radius,
                   "node", verts=verts)
    return body, tip


# --- ore ------------------------------------------------------------------------------------------

def _ore(o, i, ore_col, ore_glow, crystal):
    """Dark slate outcrop with veins of `ore_col` and chunks/crystals of the ore breaking out."""
    sizes = ((0.8, 0.7, 0.55), (0.75, 0.62, 0.62), (0.85, 0.6, 0.5))
    rock = rock_body(at(o, 0, 0, 0.32), sizes[i], "ore", big=0.16, small=0.04)
    host = (0.24, 0.23, 0.27)

    def paint_rock(co, n):
        v = vein_mask(co - Vector(o) + Vector((i * 3.1, 0, 0)))
        c = lerp3(host, (0.33, 0.31, 0.35), max(0.0, n.z) * 0.6)
        c = lerp3(c, ore_col, v)
        return (*c, ore_glow * v)
    parts = [P(rock, paint_rock)]
    random.seed(500 + i + int(ore_glow * 100))
    for k in range(5 + i):
        a = random.random() * math.tau
        r = 0.25 + random.random() * 0.35
        tilt = 0.35 + random.random() * 0.6
        d = Vector((math.cos(a) * math.sin(tilt), math.sin(a) * math.sin(tilt), math.cos(tilt)))
        base = Vector(at(o, math.cos(a) * r * 0.8, math.sin(a) * r * 0.7, 0.35 + random.random() * 0.2))
        if crystal:
            length = 0.22 + random.random() * 0.3
            body, tip = prism(base, d, length, 0.05 + length * 0.12)
            parts.append(P(body, solid(ore_col, ore_glow)))
            parts.append(P(tip, solid(lerp3(ore_col, (1, 1, 1), 0.35), ore_glow)))
        else:
            sz = 0.12 + random.random() * 0.12
            lib.texture("nugget", "VORONOI", 0.08)
            parts.append(P(blob(tuple(base + d * 0.08), (sz * 1.3, sz, sz * 0.9), None, yaw=a, segments=6, rings=4,
                                detail=[("nugget", 0.03)]),
                           lambda co, n: (*lerp3(ore_col, lerp3(ore_col, (1, 0.9, 0.8), 0.4), max(0.0, n.z)),
                                          ore_glow)))
    return parts


def iron_vein(o, i):
    return _ore(o, i, (0.78, 0.36, 0.2), 0.12, False)


def copper_vein(o, i):
    return _ore(o, i, (0.25, 0.85, 0.62), 0.35, True)


def glow_crystal_node(o, i):
    """Violet glow crystals erupting from dark cave rock."""
    parts = [P(rock_body(at(o, 0, 0, 0.12), (0.6, 0.55, 0.28), "cave", big=0.1, small=0.03),
               lambda co, n: (*lerp3((0.17, 0.15, 0.22), (0.28, 0.25, 0.34), max(0.0, n.z)), 0.0))]
    random.seed(600 + i)
    for k in range(6 + 2 * i):
        a = random.random() * math.tau
        tilt = 0.1 + random.random() * 0.55
        d = Vector((math.cos(a) * math.sin(tilt), math.sin(a) * math.sin(tilt), math.cos(tilt)))
        length = 0.4 + random.random() * (0.9 if k else 1.3)
        base = Vector(at(o, math.cos(a) * 0.18, math.sin(a) * 0.18, 0.1))
        body, tip = prism(base, d, length, 0.06 + length * 0.07)
        hue = lerp3((0.55, 0.35, 1.0), (0.85, 0.55, 1.0), random.random())
        parts.append(P(body, gradient_z(lerp3(hue, (0.2, 0.1, 0.35), 0.5), hue, o.z, o.z + length, 0.85)))
        parts.append(P(tip, solid(lerp3(hue, (1, 1, 1), 0.45), 1.0)))
    return parts


# --- stones ---------------------------------------------------------------------------------------

def _stone_paint(base):
    def fn(co, n):
        c = lerp3(base, (base[0] * 1.25, base[1] * 1.25, base[2] * 1.25), max(0.0, n.z))
        speck = noise.noise(co * 9.0)
        c = lerp3(c, (0.36, 0.34, 0.38), max(0.0, speck) * 0.6)
        return (*c, 0.0)
    return fn


def loose_stones(o, i):
    """A small pile of fist-to-head sized stones."""
    random.seed(700 + i)
    parts = []
    for k in range(4 + i):
        a = random.random() * math.tau
        d = random.random() * 0.4
        s = 0.18 + random.random() * 0.16
        c = at(o, math.cos(a) * d, math.sin(a) * d, s * 0.45)
        parts.append(P(rock_body(c, (s * 1.3, s, s * 0.8), "stone", big=s * 0.25, small=s * 0.08, subdiv=2),
                       _stone_paint((0.5, 0.47, 0.46))))
    return parts


def rock(o, i):
    """Layered, weathered outcrop with a mossy, faintly glowing top."""
    sizes = ((1.0, 0.85, 0.7), (0.9, 0.8, 0.85), (1.1, 0.75, 0.6))
    body = rock_body(at(o, 0, 0, sizes[i][2] * 0.5), sizes[i], "outcrop", big=0.22, small=0.06)

    def fn(co, n):
        band = 0.5 + 0.5 * math.sin((co.z - o.z) * 14.0 + noise.noise(co * 1.5) * 2.0)
        c = lerp3((0.4, 0.38, 0.42), (0.55, 0.52, 0.53), band)
        if n.z > 0.6:
            m = min(1.0, (n.z - 0.6) * 3.0)
            c = lerp3(c, (0.18, 0.45, 0.42), m)
            return (*c, 0.15 * m)
        return (*c, 0.0)
    parts = [P(body, fn)]
    random.seed(800 + i)
    for k in range(2):
        a = random.random() * math.tau
        s = 0.25 + random.random() * 0.15
        c = at(o, math.cos(a) * 0.85, math.sin(a) * 0.75, s * 0.35)
        parts.append(P(rock_body(c, (s * 1.2, s, s * 0.7), "outcrop", big=0.06, small=0.02, subdiv=2), fn))
    return parts


# --- plants ---------------------------------------------------------------------------------------

def fiber_plant(o, i):
    """A tuft of long, ribbed fibrous blades (teal-green with pale tips), tied at the base."""
    random.seed(900 + i)
    parts = []
    blades = 9 + 2 * i
    for k in range(blades):
        a = k * math.tau / blades + random.uniform(-0.25, 0.25)
        h = 0.8 + random.random() * 0.55
        out = 0.15 + random.random() * 0.25
        d = Vector((math.cos(a), math.sin(a), 0))
        pts = [at(o, 0, 0, -0.02), tuple(Vector(at(o, 0, 0, h * 0.5)) + d * out * 0.5),
               tuple(Vector(at(o, 0, 0, h)) + d * out * 1.6)]
        blade = skin_chain(pts, [(0.07, 0.018), (0.055, 0.014), (0.012, 0.006)], None, subdiv=1)
        blade.rotation_euler = (0, 0, 0)
        parts.append(P(blade, gradient_z((0.12, 0.38, 0.28), (0.62, 0.92, 0.6), o.z, o.z + h)))
    parts.append(P(blob(at(o, 0, 0, 0.05), (0.16, 0.16, 0.09), None, segments=10, rings=5),
                   solid((0.32, 0.26, 0.2))))
    return parts


def water_bulb_plant(o, i):
    """Fleshy stalk holding a swollen, water-filled bulb that glows softly from within."""
    random.seed(1000 + i)
    h = (0.55, 0.7)[i]
    lean = Vector((0.06, 0.04, 0))
    parts = [P(skin_chain([at(o, 0, 0, -0.02), tuple(Vector(at(o, 0, 0, h * 0.5)) + lean),
                           tuple(Vector(at(o, 0, 0, h)) + lean * 1.5)], [0.07, 0.05, 0.06], None, subdiv=1),
               gradient_z((0.18, 0.36, 0.3), (0.3, 0.55, 0.5), o.z, o.z + h))]
    top = Vector(at(o, 0, 0, h + 0.22)) + lean * 1.5
    lib.texture("bulb", "CLOUDS", 0.15)

    def bulb_col(co, n):
        rel = (co - top)
        rib = 0.5 + 0.5 * math.cos(math.atan2(rel.y, rel.x) * 6.0)
        c = lerp3((0.2, 0.45, 0.85), (0.55, 0.85, 1.0), max(0.0, n.z) * 0.6 + rib * 0.25)
        return (*c, 0.35 + 0.25 * rib)
    parts.append(P(blob(tuple(top), (0.24, 0.24, 0.28), None, segments=16, rings=10, detail=[("bulb", 0.02)]),
                   bulb_col))
    parts.append(P(blob(tuple(top + Vector((0, 0, 0.27))), (0.06, 0.06, 0.05), None, segments=8, rings=4),
                   solid((0.75, 0.95, 1.0), 0.9)))
    for k in range(3):
        a = k * math.tau / 3 + i
        d = Vector((math.cos(a), math.sin(a), 0))
        leaf = skin_chain([at(o, 0, 0, 0.02), tuple(Vector(at(o, 0, 0, 0.18)) + d * 0.2),
                           tuple(Vector(at(o, 0, 0, 0.12)) + d * 0.42)],
                          [(0.08, 0.015), (0.09, 0.015), (0.02, 0.01)], None, subdiv=1)
        parts.append(P(leaf, solid((0.2, 0.48, 0.38))))
    return parts


def resin_pod(o, i):
    """Bent stalk with an amber, sap-swollen pod (resin oozes and glows a little)."""
    random.seed(1100 + i)
    h = (0.5, 0.65)[i]
    bend = Vector((0.12, -0.05, 0))
    parts = [P(skin_chain([at(o, 0, 0, -0.02), tuple(Vector(at(o, 0, 0, h * 0.6)) + bend * 0.4),
                           tuple(Vector(at(o, 0, 0, h)) + bend)], [0.06, 0.045, 0.04], None, subdiv=1),
               gradient_z((0.28, 0.24, 0.14), (0.42, 0.4, 0.2), o.z, o.z + h))]
    top = Vector(at(o, 0, 0, h + 0.16)) + bend
    lib.texture("pod", "VORONOI", 0.06)

    def pod_col(co, n):
        k = max(0.0, n.z)
        c = lerp3((0.75, 0.32, 0.05), (1.0, 0.72, 0.25), k)
        return (*c, 0.3 + 0.3 * k)
    parts.append(P(blob(tuple(top), (0.2, 0.2, 0.26), None, pitch=0.25, segments=14, rings=8,
                        detail=[("pod", 0.035)]), pod_col))
    for k in range(4):
        a = k * math.tau / 4 + 0.4 * i
        d = Vector((math.cos(a), math.sin(a), 0))
        leaf = skin_chain([at(o, 0, 0, 0.02), tuple(Vector(at(o, 0, 0, 0.15)) + d * 0.18),
                           tuple(Vector(at(o, 0, 0, 0.3)) + d * 0.32)],
                          [(0.05, 0.012), (0.06, 0.012), (0.01, 0.008)], None, subdiv=1)
        parts.append(P(leaf, solid((0.36, 0.4, 0.16))))
    # Sap drips hanging under the pod.
    for k in range(2):
        a = random.random() * math.tau
        c = top + Vector((math.cos(a) * 0.12, math.sin(a) * 0.12, -0.2))
        parts.append(P(blob(tuple(c), (0.035, 0.035, 0.06), None, segments=8, rings=4),
                       solid((1.0, 0.65, 0.15), 0.6)))
    return parts


def mender_frond(o, i):
    """Pale, curling medicinal fronds with glowing veins around a luminous heart."""
    random.seed(1200 + i)
    parts = []
    fronds = 5 + i
    for k in range(fronds):
        a = k * math.tau / fronds + random.uniform(-0.2, 0.2)
        h = 0.75 + random.random() * 0.45
        d = Vector((math.cos(a), math.sin(a), 0))
        pts = [at(o, 0, 0, 0.0), tuple(Vector(at(o, 0, 0, h * 0.55)) + d * 0.18),
               tuple(Vector(at(o, 0, 0, h)) + d * 0.42), tuple(Vector(at(o, 0, 0, h * 0.86)) + d * 0.6)]
        frond = skin_chain(pts, [(0.03, 0.01), (0.13, 0.012), (0.1, 0.01), (0.02, 0.006)], None, subdiv=1)

        def col(co, n, d=d):
            side = abs((co - Vector(o)).cross(d).z)
            vein = max(0.0, 1.0 - side / 0.012)
            c = lerp3((0.62, 0.8, 0.62), (0.9, 0.98, 0.86), (co.z - o.z) / 1.1)
            c = lerp3(c, (0.6, 1.0, 0.8), vein)
            return (*c, 0.2 + 0.7 * vein)
        parts.append(P(frond, col))
    parts.append(P(blob(at(o, 0, 0, 0.1), (0.11, 0.11, 0.12), None, segments=10, rings=6),
                   solid((0.7, 1.0, 0.82), 1.0)))
    return parts


# --- crash debris ---------------------------------------------------------------------------------

def crash_debris(o, i):
    """Torn hull plating, a snapped strut and a crushed tank, half sunk into the ground."""
    random.seed(1300 + i)
    parts = []
    hull = (0.62, 0.65, 0.7)
    stripe = (0.95, 0.45, 0.12)
    for k in range(2):
        sx, sy = (1.4, 0.9) if k == 0 else (0.8, 0.6)
        bpy.ops.mesh.primitive_grid_add(x_subdivisions=8, y_subdivisions=6, size=1.0,
                                        location=at(o, (k - 0.5) * 0.4, (0.5 - k) * 0.3, 0.25 + 0.15 * k))
        plate = bpy.context.active_object
        plate.scale = (sx, sy, 1)
        plate.rotation_euler = (random.uniform(-0.6, 0.6), random.uniform(0.5, 1.0) * (1 if k else -1),
                                random.random() * math.tau)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        lib.texture("dent", "CLOUDS", 0.25)
        lib.displace(plate, "dent", 0.12)
        sol = plate.modifiers.new("solid", "SOLIDIFY")
        sol.thickness = 0.04
        plate = lib._bake_modifiers(plate)

        def plate_col(co, n, k=k):
            rel = co - Vector(o)
            band = abs(math.sin(rel.x * 3.0 + rel.y * 1.0 + k)) < 0.18
            panel = abs(math.sin(rel.x * 7.0)) < 0.06 or abs(math.sin(rel.y * 7.0)) < 0.06
            c = stripe if band else hull
            if panel:
                c = lerp3(c, (0.2, 0.2, 0.24), 0.6)
            scorch = max(0.0, noise.noise(rel * 2.5))
            c = lerp3(c, (0.12, 0.1, 0.1), scorch * 0.8)
            return (*c, 0.0)
        parts.append(P(plate, plate_col))
    # Snapped strut.
    a = random.random() * math.tau
    d = Vector((math.cos(a), math.sin(a), 0.6)).normalized()
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.06, depth=1.1, location=Vector(at(o, 0.1, -0.1, 0.25)) + d * 0.2,
                                        rotation=d.to_track_quat("Z", "Y").to_euler())
    parts.append(P(bpy.context.active_object, solid((0.3, 0.3, 0.33))))
    # Crushed tank with a glowing status light.
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=0.2, depth=0.6, location=at(o, -0.45, 0.35, 0.18),
                                        rotation=(math.pi * 0.5, 0, a))
    tank = bpy.context.active_object
    tank.scale = (1.0, 0.75, 1.0)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    parts.append(P(tank, lambda co, n: (*lerp3((0.75, 0.78, 0.82), (0.35, 0.36, 0.4), max(0.0, -n.z)), 0.0)))
    parts.append(P(blob(at(o, -0.45, 0.35, 0.36), (0.04, 0.04, 0.03), None, segments=8, rings=4),
                   solid((0.3, 1.0, 0.8), 1.0)))
    return parts


KINDS = {
    # node id: (builder, variants, sway, ao distance, face budget per variant: quads, so ~2x triangles)
    "iron_vein": (iron_vein, 3, False, 0.5, 1800),
    "copper_vein": (copper_vein, 3, False, 0.5, 1800),
    "glow_crystal_node": (glow_crystal_node, 2, False, 0.4, 1200),
    "loose_stones": (loose_stones, 3, False, 0.25, 900),
    "rock": (rock, 3, False, 0.8, 1600),
    "fiber_plant": (fiber_plant, 2, True, 0.3, 1100),
    "water_bulb_plant": (water_bulb_plant, 2, True, 0.25, 1200),
    "resin_pod": (resin_pod, 2, True, 0.25, 1200),
    "mender_frond": (mender_frond, 2, True, 0.3, 1100),
    "crash_debris": (crash_debris, 3, False, 0.6, 1400),
}


def build_kind(name):
    lib.reset()
    lib.material("flora", "Flora", (1, 1, 1), rough=0.6)
    lib.material("node", "Node", (1, 1, 1), rough=0.6)
    builder, count, sway, ao, budget = KINDS[name]
    objs = []
    for v in range(count):
        origin = Vector((v * VARIANT_SPACING, 0, 0))
        random.seed(sum(map(ord, name)) * 10 + v)
        parts = builder(origin, v)
        obj = lib.join(parts, "V%d" % v, tuple(origin))
        finish(obj, sway=sway, ao_distance=ao, budget=budget)
        objs.append(obj)
    for obj in objs:
        obj.location = (0, 0, 0)
    return objs


def render_preview(name, objs, out_dir):
    for v, obj in enumerate(objs):
        obj.location = (v * 2.6 - (len(objs) - 1) * 1.3, 0, 0)
    m = lib.MATS["flora"]
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    nt.links.new(col.outputs["Color"], p.inputs["Base Color"])
    nt.links.new(col.outputs["Color"], p.inputs["Emission Color"])
    nt.links.new(col.outputs["Alpha"], p.inputs["Emission Strength"])
    lib.setup_render(900, 420, samples=48)
    lib.world((0.35, 0.3, 0.38), 0.9)
    lib.light("SUN", (6, -8, 12), 3.0, (1.0, 0.85, 0.75))
    lib.camera((0, -len(objs) * 2.6, 1.6), (0, 0, 0.45), lens=45)
    lib.render(os.path.join(out_dir, "node_%s.png" % name))


def main():
    a = lib.args()
    only = a.get("only", "")
    for name in KINDS:
        if only and name != only:
            continue
        objs = build_kind(name)
        print("NODE %s faces: %d" % (name, lib.face_count(objs)))
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            render_preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
