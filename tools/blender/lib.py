"""Shared helpers for the Landfall Blender model scripts (Blender 4.x, run headless).

Conventions used by every script:
- Blender +Y is an object's front (Godot -Z after glTF export) and +Z is up.
- Parts are built from small primitives, then joined per exported object.
- `bake_ao` writes ambient occlusion into a colour attribute ("Col") that the game multiplies into the
  albedo, which gives the crevices between plates, petals and rocks their depth.
"""

import math
import os
import sys

import bpy
import bmesh
from mathutils import Euler, Matrix, Vector

MATS = {}
TEXTURES = {}


def args() -> dict:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = {"out": "", "renders": ""}
    for i in range(0, len(argv) - 1, 2):
        out[argv[i].lstrip("-")] = argv[i + 1]
    return out


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()
    TEXTURES.clear()


# --- materials ------------------------------------------------------------------------------------

def material(key, name, color, rough=0.5, metal=0.0, emit=None, strength=0.0, coat=0.0, alpha=1.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1.0)
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Alpha"].default_value = alpha
    if alpha < 1.0:
        m.blend_method = "BLEND"
    if emit:
        p.inputs["Emission Color"].default_value = (*emit, 1.0)
        p.inputs["Emission Strength"].default_value = strength
    MATS[key] = m
    return m


def texture(key, kind, scale, **props):
    """A procedural texture for Displace modifiers ("VORONOI", "CLOUDS", "MUSGRAVE", ...)."""
    if key in TEXTURES:
        return TEXTURES[key]
    t = bpy.data.textures.new(key, kind)
    t.noise_scale = scale
    for k, v in props.items():
        setattr(t, k, v)
    TEXTURES[key] = t
    return t


# --- primitives -----------------------------------------------------------------------------------

def _link(obj, mat):
    if obj.name not in bpy.context.scene.collection.objects:
        bpy.context.scene.collection.objects.link(obj)
    if mat:
        obj.data.materials.append(MATS[mat])
    return obj


def _bake_modifiers(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    baked = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
    xf = obj.matrix_world.copy()
    bpy.data.objects.remove(obj)
    out = bpy.data.objects.new("part", baked)
    out.matrix_world = xf
    bpy.context.scene.collection.objects.link(out)
    return out


def displace(obj, tex_key, strength, mid=0.5):
    d = obj.modifiers.new("disp_" + tex_key, "DISPLACE")
    d.texture = TEXTURES[tex_key]
    d.texture_coords = "GLOBAL"
    d.strength = strength
    d.mid_level = mid
    return d


def skin_chain(points, radii, mat, subdiv=2, detail=(), branches=()):
    """A smooth organic tube through `points` with per-point (width, height) radii.
    `detail`: [(texture key, strength)] displacements applied after subdivision.
    `branches`: extra [(from index, points, radii)] chains that grow out of the main one."""
    verts = [Vector(p) for p in points]
    edges = [(i, i + 1) for i in range(len(points) - 1)]
    all_radii = list(radii)
    for start, pts, rads in branches:
        prev = start
        for p, r in zip(pts, rads):
            verts.append(Vector(p))
            all_radii.append(r)
            edges.append((prev, len(verts) - 1))
            prev = len(verts) - 1
    me = bpy.data.meshes.new("chain")
    me.from_pydata(verts, edges, [])
    obj = bpy.data.objects.new("chain", me)
    bpy.context.scene.collection.objects.link(obj)
    skin = obj.modifiers.new("skin", "SKIN")
    skin.use_smooth_shade = True
    for i, r in enumerate(all_radii):
        me.skin_vertices[0].data[i].radius = r if isinstance(r, tuple) else (r, r)
    me.skin_vertices[0].data[0].use_root = True
    sub = obj.modifiers.new("sub", "SUBSURF")
    sub.levels = subdiv
    sub.render_levels = subdiv
    for key, strength in detail:
        displace(obj, key, strength)
    return _link(_bake_modifiers(obj), mat)


def spike(base, tip, radius, mat, bend=(0, 0, 0), segments=4, subdiv=1):
    """A curved, tapering spike/horn/claw: a skin chain bowed by `bend` at its middle."""
    base, tip, bend = Vector(base), Vector(tip), Vector(bend)
    pts, rad = [], []
    for i in range(segments + 1):
        t = i / segments
        p = base.lerp(tip, t) + bend * math.sin(math.pi * t)
        pts.append(tuple(p))
        rad.append(max(radius * (1.0 - t) ** 1.2, radius * 0.06))
    return skin_chain(pts, rad, mat, subdiv=subdiv)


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


def blob(center, scale, mat, pitch=0.0, roll=0.0, yaw=0.0, segments=16, rings=8, detail=()):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=1.0, location=center,
                                         rotation=(pitch, roll, yaw))
    obj = bpy.context.active_object
    obj.scale = scale
    bpy.ops.object.shade_smooth()
    if detail:
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        for key, strength in detail:
            displace(obj, key, strength)
        obj = _bake_modifiers(obj)
    if mat:
        obj.data.materials.append(MATS[mat])
    return obj


def shell(center, scale, mat, pitch=0.0, roll=0.0, yaw=0.0, thickness=0.012, cut=0.0):
    """A curved armour plate: the top of a sphere (above `cut`, -1..1), thickened, bevelled by
    subdivision. Good for overlapping carapace plates and caps."""
    me = bpy.data.meshes.new("shell")
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=10, radius=1.0)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < cut - 1e-4], context="VERTS")
    bm.to_mesh(me)
    bm.free()
    me.transform(Euler((pitch, roll, yaw)).to_matrix().to_4x4() @ Matrix.Diagonal((*scale, 1.0)))
    obj = bpy.data.objects.new("shell", me)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = center
    sol = obj.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = thickness
    sol.offset = -1.0
    sub = obj.modifiers.new("sub", "SUBSURF")
    sub.levels = 1
    obj = _bake_modifiers(obj)
    for p in obj.data.polygons:
        p.use_smooth = True
    return _link(obj, mat)


def join(objs, name, pivot=(0, 0, 0)):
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
    obj.select_set(False)
    return obj


# --- vertex colours -------------------------------------------------------------------------------

def color_layer(obj, name="Col"):
    me = obj.data
    layer = me.color_attributes.get(name) or me.color_attributes.new(name, "FLOAT_COLOR", "POINT")
    me.color_attributes.active_color = layer
    return layer


def _hemisphere(n):
    """n fixed, evenly spread unit directions on the +Z hemisphere (cosine weighted)."""
    out = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        r = math.sqrt((i + 0.5) / n)
        a = i * golden
        out.append(Vector((r * math.cos(a), r * math.sin(a), math.sqrt(max(0.0, 1.0 - r * r)))))
    return out


def compute_ao(objs, distance=0.3, samples=32):
    """Ambient occlusion per vertex (1 = open sky, 0 = buried), by ray casting against every object in
    `objs` in world space. (Blender's own AO bake to vertex colours returns zeros in the apt build.)
    Returns {object name: [ao per vertex]}."""
    from mathutils.bvhtree import BVHTree
    bm = bmesh.new()
    for obj in objs:
        tmp = obj.data.copy()
        tmp.transform(obj.matrix_world)
        bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
    tree = BVHTree.FromBMesh(bm)
    bm.free()
    dirs = _hemisphere(samples)
    result = {}
    for obj in objs:
        mw = obj.matrix_world
        nm = mw.to_3x3()
        values = []
        for v in obj.data.vertices:
            n = (nm @ v.normal).normalized()
            rot = n.to_track_quat("Z", "Y")
            origin = mw @ v.co + n * 0.002
            hits = 0
            for d in dirs:
                loc, _, _, _ = tree.ray_cast(origin, rot @ d, distance)
                if loc is not None:
                    hits += 1
            values.append(1.0 - hits / samples)
        result[obj.name] = values
    return result


def bake_ao(objs, distance=0.25, samples=32, floor=0.3):
    """Writes ambient occlusion (every object in `objs` occluding) into each object's "Col"
    attribute, remapped to floor..1 so crevices darken without going black."""
    ao = compute_ao(objs, distance, samples)
    for obj in objs:
        me = obj.data
        layer = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        me.color_attributes.active_color = layer
        values = ao[obj.name]
        for loop in me.loops:
            v = floor + (1.0 - floor) * values[loop.vertex_index]
            layer.data[loop.index].color = (v, v, v, 1.0)


def export_glb(path):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
                              export_colors=True)
    print("EXPORTED:", path)


def face_count(objs):
    return sum(len(o.data.polygons) for o in objs)


# --- preview renders ------------------------------------------------------------------------------

def setup_render(w, h, samples=128):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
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


def use_vertex_ao_in_renders():
    """Multiplies each material's base colour by the baked "Col" attribute, so Blender previews
    match what the game does with the vertex colours."""
    for m in MATS.values():
        nt = m.node_tree
        p = nt.nodes["Principled BSDF"]
        base = p.inputs["Base Color"]
        if base.is_linked:
            continue
        col = nt.nodes.new("ShaderNodeVertexColor")
        col.layer_name = "Col"
        mix = nt.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = 1.0
        mix.inputs[6].default_value = base.default_value
        nt.links.new(col.outputs["Color"], mix.inputs[7])
        nt.links.new(mix.outputs[2], base)
