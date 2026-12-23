"""Hard-surface helpers for the ship props (escape pod, wreckage): panelled plates, bevelled boxes,
tubes and cables, plus the per-corner attributes the game's prop shader reads.

Every exported prop mesh carries, instead of textures:
- colour attribute "Col": sRGB albedo x baked ambient occlusion, alpha = glow mask (lights, screens)
- UV map: U = roughness, V = 1 - metallic (glTF flips V, so the game reads UV.y = metallic)
- second UV map: U = weathering (how much world-space scorch / grime the shader adds; 0 indoors)
Drawn in the game with game/environment/shaders/prop.gdshader, which adds world-space grime and
scratches on top so large plates don't look flat.

Conventions as in lib.py: Blender +Z is up; -Y becomes the model's front (Godot +Z) after export.
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import livery  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector, noise  # noqa: E402

# --- palette (sRGB): livery.py under the names these scripts use --------------------------------------
HULL = livery.CERAMIC
HULL_GREY = livery.CERAMIC_SHADE
HULL_DARK = livery.DARK_PAINT
GUNMETAL = livery.DARK_METAL
ORANGE = livery.ORANGE
BLACK = livery.RECESS
SCORCH = (0.13, 0.115, 0.105)
SOOT = (0.22, 0.20, 0.18)
DUST = (0.40, 0.46, 0.44)
SOIL = (0.24, 0.21, 0.19)
PADDING = (0.62, 0.60, 0.55)
FABRIC = (0.26, 0.30, 0.34)
TEAL_GLOW = livery.SCREEN
WARM_LIGHT = livery.WARM_LIGHT
RED_GLOW = livery.RED
COPPER = livery.COPPER

# Roughness / metallic presets.
PAINT = livery.PAINT
PAINT_WORN = livery.PAINT_WORN
METAL = livery.METAL
RUBBER = livery.MATTE
CLOTH = (0.95, 0.0)
GLASSY = livery.GLASS
EMIT = livery.LIT


def lerp3(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def solid(color, glow=0.0):
    return lambda co, n: (*color, glow)


# --- objects -----------------------------------------------------------------------------------------

def obj_from_bm(bm, name="part"):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def bake(obj):
    return lib._bake_modifiers(obj)


def bevel(obj, width, segments=1, angle=40.0):
    mod = obj.modifiers.new("bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle)
    return bake(obj)


def box(center, size, rot=(0, 0, 0), bev=0.0, matrix=None):
    """Axis box of `size` at `center` rotated by Euler `rot`, optionally chamfered."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    obj = obj_from_bm(bm, "box")
    if bev > 0.0:
        obj = bevel(obj, bev)
    from mathutils import Euler
    m = Matrix.Translation(Vector(center)) @ Euler(rot).to_matrix().to_4x4()
    obj.data.transform(m)
    if matrix is not None:
        obj.data.transform(matrix)
    return obj


def box_between(a, b, width, height, up=(0, 0, 1), bev=0.0):
    """A beam from a to b with a `width` x `height` cross-section (height along `up`)."""
    a, b, up = Vector(a), Vector(b), Vector(up)
    d = b - a
    y = d.normalized()
    x = y.cross(up).normalized()
    if x.length < 1e-4:
        x = y.cross(Vector((1, 0, 0))).normalized()
    z = x.cross(y)
    obj = box((0, 0, 0), (width, d.length, height), bev=bev)
    m = Matrix((x, y, z)).transposed().to_4x4()
    m.translation = (a + b) * 0.5
    obj.data.transform(m)
    return obj


def tube(a, b, r, verts=12, r2=None, caps=True):
    """Cylinder (or cone frustum with r2) from point a to point b."""
    a, b = Vector(a), Vector(b)
    d = b - a
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=caps, cap_tris=False, segments=verts, radius1=r,
                          radius2=r if r2 is None else r2, depth=d.length)
    obj = obj_from_bm(bm, "tube")
    m = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    m.translation = (a + b) * 0.5
    obj.data.transform(m)
    return obj


def ring(center, r_out, r_in, depth, verts=24, axis=(0, 0, 1)):
    """A flat washer / collar: annulus of thickness `depth` around `axis`."""
    bm = bmesh.new()
    outer = bmesh.ops.create_circle(bm, cap_ends=False, segments=verts, radius=r_out)["verts"]
    inner = bmesh.ops.create_circle(bm, cap_ends=False, segments=verts, radius=r_in)["verts"]
    for i in range(verts):
        j = (i + 1) % verts
        bm.faces.new((outer[i], outer[j], inner[j], inner[i]))
    obj = obj_from_bm(bm, "ring")
    sol = obj.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = depth
    sol.offset = 0.0
    obj = bake(obj)
    m = Vector(axis).to_track_quat("Z", "Y").to_matrix().to_4x4()
    m.translation = Vector(center)
    obj.data.transform(m)
    return obj


def cable(points, r, verts=6, sag=0.0, steps=10):
    """A smooth hanging cable through `points` (Catmull-Rom), drooping by `sag` between ends."""
    pts = [Vector(p) for p in points]
    if len(pts) == 2:
        mid = (pts[0] + pts[1]) * 0.5 - Vector((0, 0, sag))
        pts = [pts[0], mid, pts[1]]
    path = []
    for i in range(len(pts) - 1):
        p0 = pts[max(i - 1, 0)]
        p1, p2 = pts[i], pts[i + 1]
        p3 = pts[min(i + 2, len(pts) - 1)]
        for s in range(steps):
            t = s / steps
            t2, t3 = t * t, t * t * t
            path.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                               + (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    path.append(pts[-1])
    bm = bmesh.new()
    rings = []
    prev_side = None
    for i, p in enumerate(path):
        d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        side = d.cross(Vector((0, 0, 1)))
        if side.length < 1e-3:
            side = d.cross(Vector((1, 0, 0)))
        side.normalize()
        if prev_side is not None and side.dot(prev_side) < 0:
            side = -side
        prev_side = side
        up = side.cross(d)
        ring_v = []
        for k in range(verts):
            a = k * math.tau / verts
            ring_v.append(bm.verts.new(p + (side * math.cos(a) + up * math.sin(a)) * r))
        rings.append(ring_v)
    for i in range(len(rings) - 1):
        for k in range(verts):
            k2 = (k + 1) % verts
            bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
    return obj_from_bm(bm, "cable")


def plate_grid(corner, us, vs, holes=(), inset=0.02, depth=0.008, thickness=0.06, offset=-1.0,
               panel_inset=True):
    """A thick panelled plate over a parametric surface: corner(u, v) -> world point for u in `us`,
    v in `vs` (cuts, ascending). Cells (i, j) in `holes` are left open. Each cell is inset to cut the
    panel seams, then the sheet is solidified (`offset` -1 = thickness goes against the normal, which
    is du x dv)."""
    bm = bmesh.new()
    grid = [[bm.verts.new(corner(u, v)) for u in us] for v in vs]
    faces = []
    for j in range(len(vs) - 1):
        for i in range(len(us) - 1):
            if (i, j) in holes:
                continue
            faces.append(bm.faces.new((grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])))
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    if panel_inset and inset > 0.0:
        bmesh.ops.inset_individual(bm, faces=faces, thickness=inset, depth=-depth, use_even_offset=True)
    obj = obj_from_bm(bm, "plate")
    if thickness > 0.0:
        sol = obj.modifiers.new("solid", "SOLIDIFY")
        sol.thickness = thickness
        sol.offset = offset
        obj = bake(obj)
    return obj


def rivets(points, normal_fn, r=0.018, h=0.012, verts=6):
    """Small domed rivet heads at `points`, standing along normal_fn(point)."""
    out = []
    for p in points:
        p = Vector(p)
        n = Vector(normal_fn(p)).normalized()
        out.append(tube(p - n * 0.004, p + n * h, r, verts=verts, r2=0.0, caps=False))
    return join_parts(out) if out else None


def join_parts(objs, name="part"):
    objs = [o for o in objs if o is not None]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    obj = bpy.context.active_object
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    obj.select_set(False)
    obj.name = name
    return obj


def place(obj, matrix):
    obj.data.transform(matrix)
    return obj


# --- attributes ------------------------------------------------------------------------------------

# The polygon being painted: paint functions may read CTX["center"] (world) to colour whole panels.
# CTX["weather"] (0..1) is written to the second UV map's U: how much exterior scorch and grime the
# game's shader adds on top (1 = outer hull, low = sheltered interior).
CTX = {"center": Vector(), "weather": 1.0}


def applied(obj):
    """Bakes the object transform into its mesh (so later mesh transforms compose correctly)."""
    obj.data.transform(obj.matrix_world)
    obj.matrix_world = Matrix.Identity(4)
    return obj


def blob(center, scale, yaw=0.0, segments=12, rings=6, detail=()):
    return applied(lib.blob(tuple(center), scale, None, yaw=yaw, segments=segments, rings=rings, detail=detail))


def paint(obj, fn, rm=PAINT):
    """fn(world_co, world_normal) -> (r, g, b, glow) into "Col"; rm = (roughness, metallic) into UVs."""
    me = obj.data
    layer = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    uv = me.uv_layers.get("UVMap") or me.uv_layers.new(name="UVMap")
    uv2 = me.uv_layers.get("UVWeather") or me.uv_layers.new(name="UVWeather")
    weather = CTX["weather"]
    mw = obj.matrix_world
    nm = mw.to_3x3()
    rough, metal = rm
    for poly in me.polygons:
        pn = (nm @ poly.normal).normalized()
        CTX["center"] = mw @ poly.center
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index]
            r, g, b, a = fn(mw @ v.co, pn)
            layer.data[li].color = (r, g, b, a)
            uv.data[li].uv = (rough, 1.0 - metal)
            uv2.data[li].uv = (weather, 1.0)
    return obj


def P(obj, fn, rm=PAINT):
    if callable(fn):
        return paint(obj, fn, rm)
    return paint(obj, solid(fn), rm)


def weathered(base, origin=(0, 0, 0), scorch=0.5, dust_height=0.7, freq=1.3, soot=None, seed=0.0):
    """Paint function: `base` colour with scorch blotches (noise), soot near the bottom and dust
    settled on up-facing surfaces and low down. soot(co) -> 0..1 adds streaks (e.g. under vents)."""
    o = Vector(origin)
    off = Vector((seed * 13.1, seed * 7.7, seed * 3.3))

    def fn(co, n):
        rel = co - o
        c = base
        burn = noise.noise(rel * freq + off) * 0.5 + noise.noise(rel * freq * 3.1 + off) * 0.25
        burn = max(0.0, min(1.0, (burn + 0.1) * 2.0)) * scorch
        c = lerp3(c, SCORCH, burn)
        low = max(0.0, 1.0 - rel.z / max(dust_height, 1e-3))
        c = lerp3(c, SOOT, low * 0.55 * scorch)
        if n.z > 0.5:
            c = lerp3(c, DUST, (n.z - 0.5) * 0.5 * (0.6 + 0.4 * noise.noise(rel * 4.0 + off)))
        if soot is not None:
            c = lerp3(c, SOOT, soot(co))
        return (*c, 0.0)
    return fn


# --- finishing ---------------------------------------------------------------------------------------

def finish(objs, name, ao_distance=0.45, ao_floor=0.3, samples=24, pivot=(0, 0, 0), smooth_angle=35.0):
    """Joins painted parts into one object, multiplies baked AO into "Col", sets hard-surface
    normals (auto smooth) and the single material. The occlusion is applied as light (the shader decodes
    the colours as sRGB): applied to the sRGB value it squared itself and turned shaded hulls black."""
    obj = lib.join([o for o in objs if o is not None], name, pivot)
    me = obj.data
    ao = lib.compute_ao([obj], ao_distance, samples)[obj.name]
    col = me.color_attributes["Col"]
    for loop in me.loops:
        k = (ao_floor + (1.0 - ao_floor) * ao[loop.vertex_index]) ** (1.0 / 2.2)
        r, g, b, glow = col.data[loop.index].color
        if glow > 0.0:
            k = max(k, 0.85)
        col.data[loop.index].color = (r * k, g * k, b * k, glow)
    me.color_attributes.active_color = col
    for p in me.polygons:
        p.use_smooth = True
    if hasattr(me, "use_auto_smooth"):
        me.use_auto_smooth = True
        me.auto_smooth_angle = math.radians(smooth_angle)
    me.materials.clear()
    me.materials.append(lib.MATS["prop"])
    return obj


def plain(objs, name, pivot=(0, 0, 0)):
    """Joins helper geometry (collision, glass) without attributes."""
    obj = lib.join([o for o in objs if o is not None], name, pivot)
    obj.data.materials.clear()
    obj.data.materials.append(lib.MATS["prop"])
    return obj


def tri_count(objs):
    return sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)


def setup_materials():
    lib.material("prop", "Prop", (1, 1, 1), rough=0.5)


def preview_material():
    """Cycles preview: base colour and emission from "Col", roughness / metallic from the UVs."""
    m = lib.MATS["prop"]
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeVertexColor")
    col.layer_name = "Col"
    gamma = nt.nodes.new("ShaderNodeGamma")
    gamma.inputs["Gamma"].default_value = 2.2
    nt.links.new(col.outputs["Color"], gamma.inputs["Color"])
    nt.links.new(gamma.outputs["Color"], p.inputs["Base Color"])
    nt.links.new(gamma.outputs["Color"], p.inputs["Emission Color"])
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    mul.inputs[1].default_value = 6.0
    nt.links.new(col.outputs["Alpha"], mul.inputs[0])
    nt.links.new(mul.outputs[0], p.inputs["Emission Strength"])
    uv = nt.nodes.new("ShaderNodeUVMap")
    uv.uv_map = "UVMap"
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(uv.outputs["UV"], sep.inputs[0])
    inv = nt.nodes.new("ShaderNodeMath")
    inv.operation = "SUBTRACT"
    inv.inputs[0].default_value = 1.0
    nt.links.new(sep.outputs["Y"], inv.inputs[1])
    nt.links.new(sep.outputs["X"], p.inputs["Roughness"])
    nt.links.new(inv.outputs[0], p.inputs["Metallic"])
