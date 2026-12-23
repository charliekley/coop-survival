"""Builds the first-person held item models (tools, consumables, resources) and exports one .glb per
item id into assets/models/items/. Placeholders until real art exists, but readable ones: each model is
the same object as its 2D icon (assets/icons/items/) and uses the item's `color` from data/items/<id>.tres
as its accent, so the hotbar picture and the thing in your hand match.

Run headless (Blender 4.x):
    blender -b -P tools/blender/held_items.py -- --out assets/models/items --renders DIR [--only NAME]

Conventions (game/player/held_item_models.gd loads `res://assets/models/items/<id>.glb`):
- Metres. Blender +Y is the item's front (Godot -Z after export), +Z is up. The origin is where the hand
  grips it: the handle of tools (pointing along +Y), the middle of small things held in the palm.
- One mesh object named after the item. Ordinary PBR materials (albedo, metallic, roughness, emission
  for the glowing bits: screens, tier strips, lenses); colour attribute "Col" = baked ambient occlusion,
  which the game multiplies into the albedo.
- Cheap: every model stays under BUDGET triangles (the build fails above it).
"""

import math
import os
import random
import re
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import livery  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ITEMS_DIR = os.path.join(ROOT, "data", "items")
BUDGET = 3000
AO_DISTANCE = 0.035
AO_FLOOR = 0.45
SMOOTH_ANGLE = math.radians(50.0)

STEEL = livery.ALLOY
GUNMETAL = livery.DARK_METAL
POLYMER = livery.RUBBER
RUBBER = livery.RECESS
WHITE = livery.CERAMIC
RED = (0.85, 0.12, 0.14)
GOLD = (0.95, 0.72, 0.3)
HOLO = (0.35, 0.8, 1.0)


# --- colours & materials --------------------------------------------------------------------------

def to_linear(c):
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def item_color(item_id):
    """The item's `color` (sRGB) from its .tres, or light grey."""
    path = os.path.join(ITEMS_DIR, item_id + ".tres")
    if os.path.exists(path):
        with open(path) as f:
            m = re.search(r"^color = Color\(([^)]*)\)", f.read(), re.M)
        if m:
            return tuple(float(x) for x in m.group(1).split(",")[:3])
    return (0.8, 0.8, 0.8)


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def mat(key, srgb, rough=0.5, metal=0.0, glow=0.0):
    """A material with an sRGB albedo, cached by key (glow > 0: emits its own colour that strongly)."""
    if key in lib.MATS:
        return key
    lin = to_linear(srgb)
    m = lib.material(key, key, lin, rough=rough, metal=metal, emit=lin if glow > 0.0 else None, strength=glow)
    m.use_backface_culling = True
    return key


def standard_mats(accent):
    """The shared palette of every item: accent paint, metals, dark polymer, rubber, glow."""
    mat("accent", accent, rough=0.42, metal=0.1)
    mat("accent_dark", mix(accent, (0.0, 0.0, 0.0), 0.45), rough=0.5, metal=0.1)
    mat("steel", STEEL, rough=livery.BARE[0], metal=livery.BARE[1])
    mat("gunmetal", GUNMETAL, rough=livery.METAL[0], metal=livery.METAL[1])
    mat("polymer", POLYMER, rough=0.55)
    mat("rubber", RUBBER, rough=0.9)
    mat("glow", mix(accent, (1.0, 1.0, 1.0), 0.15), rough=0.3, glow=4.0)


# --- primitives -----------------------------------------------------------------------------------

PARTS = []


def _add(obj, mat_key):
    obj.data.materials.clear()
    obj.data.materials.append(lib.MATS[mat_key])
    PARTS.append(obj)
    return obj


def _bevel(obj, width, segments=2, angle=0.6):
    if width <= 0.0:
        return obj
    mod = obj.modifiers.new("bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = angle
    mod.use_clamp_overlap = True
    return lib._bake_modifiers(obj)


def _from_bm(bm, name="part"):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def box(center, size, m, bevel=0.003, rot=(0, 0, 0), segments=2):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=center, rotation=rot)
    obj = bpy.context.active_object
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return _add(_bevel(obj, min(bevel, 0.45 * min(size)), segments), m)


def cyl(a, b, r, m, r2=None, verts=12, bevel=0.002, cap=True, segments=1):
    """A cylinder (or truncated cone if r2) from point a to point b."""
    a, b = Vector(a), Vector(b)
    d = b - a
    r2 = r if r2 is None else r2
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r2, depth=d.length,
                                    end_fill_type="NGON" if cap else "NOTHING", location=(a + b) * 0.5,
                                    rotation=d.to_track_quat("Z", "Y").to_euler())
    obj = bpy.context.active_object
    return _add(_bevel(obj, min(bevel, 0.4 * min(r, r2 if r2 > 0 else r), 0.4 * d.length), segments), m)


def sphere(center, radii, m, segments=12, rings=7, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=1.0, location=center,
                                         rotation=rot)
    obj = bpy.context.active_object
    obj.scale = radii
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return _add(obj, m)


def torus(center, major, minor, m, rot=(0, 0, 0), seg=16, mseg=6):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=seg,
                                     minor_segments=mseg, location=center, rotation=rot)
    return _add(bpy.context.active_object, m)


def lathe(profile, m, center=(0, 0, 0), verts=16, rot=(0, 0, 0)):
    """A surface of revolution around local Z through (radius, z) points (radius 0 closes the end)."""
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        if r <= 1e-6:
            rings.append([bm.verts.new((0, 0, z))])
            continue
        rings.append([bm.verts.new((r * math.cos(i * math.tau / verts), r * math.sin(i * math.tau / verts), z))
                      for i in range(verts)])
    for ra, rb in zip(rings, rings[1:]):
        if len(ra) == 1 and len(rb) == 1:
            continue
        for i in range(verts):
            j = (i + 1) % verts
            if len(ra) == 1:
                bm.faces.new((ra[0], rb[i], rb[j]))
            elif len(rb) == 1:
                bm.faces.new((ra[i], ra[j], rb[0]))
            else:
                bm.faces.new((ra[i], ra[j], rb[j], rb[i]))
    for ring in (rings[0], rings[-1]):
        if len(ring) > 1:
            bm.faces.new(ring)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = _from_bm(bm)
    obj.matrix_world = Matrix.LocRotScale(Vector(center), _euler(rot), None)
    return _add(obj, m)


def _euler(rot):
    from mathutils import Euler
    return Euler(rot).to_quaternion()


def extrude(poly, thick, m, plane="YZ", off=0.0, bevel=0.003, segments=2, shape=None):
    """A flat profile extruded to a slab: `poly` is (u, v) points; plane "YZ" = side view (thickness along
    X), "XY" = top view (thickness along Z), "XZ" = front view (thickness along Y). `shape(co)` may move
    vertices afterwards (tapers)."""
    bm = bmesh.new()
    vs = []
    for u, v in poly:
        co = {"YZ": (off - thick * 0.5, u, v), "XY": (u, v, off - thick * 0.5), "XZ": (u, off - thick * 0.5, v)}[plane]
        vs.append(bm.verts.new(co))
    face = bm.faces.new(vs)
    res = bmesh.ops.extrude_face_region(bm, geom=[face])
    new_verts = [e for e in res["geom"] if isinstance(e, bmesh.types.BMVert)]
    axis = {"YZ": (thick, 0, 0), "XY": (0, 0, thick), "XZ": (0, thick, 0)}[plane]
    bmesh.ops.translate(bm, verts=new_verts, vec=axis)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if shape:
        for v in bm.verts:
            v.co = Vector(shape(v.co.copy()))
    obj = _from_bm(bm)
    return _add(_bevel(obj, bevel, segments), m)


def rock(center, radii, m, rough=0.25, subdiv=1, seed=0):
    """A lumpy faceted rock: a noise-displaced icosphere."""
    from mathutils import noise
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv + 1, radius=1.0)
    off = Vector((seed * 7.3, seed * 3.1, seed * 5.7))
    for v in bm.verts:
        n = noise.noise(v.co * 1.6 + off)
        v.co *= 1.0 + rough * n
        v.co = Vector((v.co.x * radii[0], v.co.y * radii[1], v.co.z * radii[2])) + Vector(center)
    obj = _from_bm(bm)
    return _add(obj, m)


def ring_band(center, r, height, m, axis_rot=(0, 0, 0), verts=16):
    """A thin open cylindrical band (a label or strap) around local Z."""
    return lathe(((r, -height * 0.5), (r, height * 0.5)), m, center, verts, axis_rot)


def screw_ribbon(y0, y1, width, thick, turns, m, z=0.0, steps=24):
    """A twisted flat bar along +Y that tapers to a point: a twist drill bit's flutes."""
    bm = bmesh.new()
    rings = []
    for i in range(steps + 1):
        t = i / steps
        a = t * turns * math.tau
        w = width * (1.0 - max(0.0, t - 0.8) / 0.2 * 0.95)
        h = thick * (1.0 - max(0.0, t - 0.8) / 0.2 * 0.8)
        y = y0 + (y1 - y0) * t
        ca, sa = math.cos(a), math.sin(a)
        pts = [(-w, -h), (w, -h), (w, h), (-w, h)]
        rings.append([bm.verts.new((px * ca - pz * sa, y, z + px * sa + pz * ca)) for px, pz in pts])
    for ra, rb in zip(rings, rings[1:]):
        for i in range(4):
            j = (i + 1) % 4
            bm.faces.new((ra[i], ra[j], rb[j], rb[i]))
    bm.faces.new(rings[0])
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _add(_from_bm(bm), m)


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def finish(item_id):
    """Joins the parts into one object named after the item, smooths, bakes AO, checks the budget."""
    obj = lib.join(PARTS, item_id)
    PARTS.clear()
    me = obj.data
    me.use_auto_smooth = True
    me.auto_smooth_angle = SMOOTH_ANGLE
    for p in me.polygons:
        p.use_smooth = True
    wn = obj.modifiers.new("wn", "WEIGHTED_NORMAL")
    wn.keep_sharp = True
    wn.weight = 50
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier="wn")
    lib.bake_ao([obj], distance=AO_DISTANCE, samples=24, floor=AO_FLOOR)
    tris = tri_count(obj)
    print("ITEM %s triangles: %d" % (item_id, tris))
    if tris > BUDGET:
        raise RuntimeError("%s has %d triangles (budget %d)" % (item_id, tris, BUDGET))
    return obj


# --- tools ----------------------------------------------------------------------------------------

def pickaxe(accent):
    """Survival pick: composite shaft with a wrapped grip, steel head with a curved pick on one side and a
    flat hammer face on the other, bolted collar with a glowing tier strip."""
    mat("wrap", accent, rough=0.85)
    cyl((0, -0.06, 0), (0, 0.44, 0), 0.0145, "gunmetal", r2=0.013)
    cyl((0, -0.085, 0), (0, -0.06, 0), 0.019, "steel", r2=0.017, bevel=0.004)
    for i in range(10):
        y = -0.055 + i * 0.019
        tilt = 0.18 if i % 2 == 0 else -0.18
        c = Vector((0, y + 0.009, 0))
        d = Vector((0, 0.009, math.sin(tilt) * 0.009))
        cyl(c - d, c + d, 0.0178, "wrap", verts=10, bevel=0.003, cap=False)
    cyl((0, 0.135, 0), (0, 0.145, 0), 0.017, "steel", bevel=0.002)
    # Head, in the swing plane (YZ): pick toward -Z (forward once the pick is raised), hammer toward +Z.
    yc = 0.415
    box((0, yc, 0), (0.034, 0.058, 0.07), "gunmetal", bevel=0.006)

    def pick_taper(co):
        k = max(0.0, min(1.0, (-co.z - 0.04) / 0.16))
        co.x *= 1.0 - 0.75 * k
        return co
    extrude([(yc + 0.025, -0.03), (yc + 0.024, -0.09), (yc + 0.012, -0.15), (yc - 0.012, -0.2), (yc - 0.042, -0.232),
             (yc - 0.02, -0.17), (yc - 0.008, -0.11), (yc - 0.016, -0.03)], 0.026, "steel", bevel=0.003,
            shape=pick_taper)
    extrude([(yc - 0.022, 0.03), (yc + 0.024, 0.03), (yc + 0.03, 0.105), (yc - 0.026, 0.105)], 0.032, "steel",
            bevel=0.004)
    box((0, yc + 0.002, 0.108), (0.036, 0.058, 0.008), "gunmetal", bevel=0.002)
    for z in (-0.018, 0.018):
        cyl((-0.02, yc, z), (0.02, yc, z), 0.0055, "steel", verts=8, bevel=0.0015)
    for x in (-0.0175, 0.0175):
        box((x, yc - 0.012, 0.0), (0.002, 0.008, 0.05), "glow", bevel=0.0)


def mining_drill(accent):
    """Pistol-grip powered drill: painted motor housing with vents, a steel chuck and twisted bit, a
    battery pack under the grip with glowing charge bars."""
    # Grip (raked back) and trigger.
    box((0, -0.012, -0.055), (0.032, 0.042, 0.115), "rubber", bevel=0.01, rot=(-0.22, 0, 0))
    for i in range(3):
        box((0, 0.012 + i * 0.006, -0.03 - i * 0.026), (0.03, 0.01, 0.014), "rubber", bevel=0.004, rot=(-0.22, 0, 0))
    box((0, 0.03, -0.005), (0.012, 0.012, 0.03), "gunmetal", bevel=0.004, rot=(0.3, 0, 0))
    # Housing (side profile), with a darker belly and side panels.
    extrude([(-0.07, 0.0), (0.1, 0.0), (0.16, 0.012), (0.19, 0.035), (0.19, 0.085), (0.14, 0.1), (-0.04, 0.1),
             (-0.075, 0.07)], 0.078, "accent", bevel=0.012, segments=3)
    extrude([(-0.06, -0.012), (0.09, -0.012), (0.1, 0.012), (-0.06, 0.012)], 0.066, "polymer", bevel=0.006)
    for x in (-0.04, 0.04):
        box((x, 0.03, 0.055), (0.004, 0.11, 0.05), "polymer", bevel=0.002)
        for i in range(4):
            box((x * 1.03, 0.11 + i * 0.016, 0.06), (0.004, 0.006, 0.04), "gunmetal", bevel=0.0)
    box((0, 0.02, 0.102), (0.04, 0.09, 0.006), "polymer", bevel=0.002)
    box((0, -0.01, 0.106), (0.012, 0.012, 0.004), "glow", bevel=0.0)
    # Motor ring, chuck and bit.
    cyl((0, 0.185, 0.058), (0, 0.205, 0.058), 0.04, "gunmetal", verts=16, bevel=0.004)
    cyl((0, 0.205, 0.058), (0, 0.25, 0.058), 0.032, "steel", r2=0.022, verts=16, bevel=0.003)
    for k in range(3):
        a = k * math.tau / 3
        c = Vector((math.cos(a) * 0.024, 0.225, 0.058 + math.sin(a) * 0.024))
        box(tuple(c), (0.008, 0.035, 0.008), "gunmetal", bevel=0.002, rot=(0, -a, 0))
    cyl((0, 0.25, 0.058), (0, 0.42, 0.058), 0.005, "steel", r2=0.002, verts=8, bevel=0.0)
    screw_ribbon(0.25, 0.44, 0.012, 0.0025, 3.0, "steel", z=0.058)
    # Battery pack under the grip.
    box((0, -0.03, -0.125), (0.06, 0.1, 0.032), "polymer", bevel=0.008)
    box((0, -0.03, -0.108), (0.062, 0.102, 0.006), "accent_dark", bevel=0.002)
    for i in range(3):
        box((-0.031, -0.055 + i * 0.016, -0.128), (0.002, 0.011, 0.01), "glow", bevel=0.0)


def scanner(accent):
    """Handheld scanner: dark body with a tilted screen facing the holder (glowing waveform), a lens
    emitter in front, a stub antenna and accent side stripes."""
    mat("shell", livery.DARK_PAINT, rough=livery.PAINT[0], metal=livery.PAINT[1])
    mat("screen", mix(accent, (0, 0, 0), 0.75), rough=0.2, glow=1.0)
    box((0, -0.005, -0.05), (0.034, 0.042, 0.1), "rubber", bevel=0.01, rot=(-0.18, 0, 0))
    for i in range(3):
        box((0, 0.018, -0.03 - i * 0.022), (0.03, 0.008, 0.012), "rubber", bevel=0.003, rot=(-0.18, 0, 0))
    extrude([(-0.06, 0.0), (0.15, 0.0), (0.175, 0.02), (0.175, 0.055), (0.14, 0.075), (0.03, 0.085),
             (-0.06, 0.065)], 0.1, "shell", bevel=0.01, segments=3)
    for x in (-0.051, 0.051):
        box((x, 0.06, 0.035), (0.003, 0.16, 0.008), "accent", bevel=0.001)
    # Screen on the sloping back of the top.
    slope = math.atan2(0.02, 0.09)
    sc = Vector((0, -0.015, 0.0755))
    box(tuple(sc), (0.084, 0.088, 0.006), "polymer", bevel=0.003, rot=(slope, 0, 0))
    box(tuple(sc + Vector((0, 0, 0.003))), (0.072, 0.074, 0.003), "screen", bevel=0.0, rot=(slope, 0, 0))
    wave = [(-0.03, 0.0), (-0.015, 0.0), (-0.008, 0.018), (0.0, -0.022), (0.008, 0.012), (0.015, 0.0), (0.03, 0.0)]
    rot = Matrix.Rotation(slope, 3, "X")
    for (x0, y0), (x1, y1) in zip(wave, wave[1:]):
        a = Vector((x0, y0, 0.0))
        b = Vector((x1, y1, 0.0))
        mid = sc + rot @ ((a + b) * 0.5 + Vector((0, 0, 0.005)))
        d = b - a
        seg_rot = (rot @ Matrix.Rotation(math.atan2(d.y, d.x), 3, "Z")).to_euler()
        box(tuple(mid), (d.length + 0.003, 0.0028, 0.002), "glow", bevel=0.0, rot=tuple(seg_rot))
    # Emitter: steel ring + glowing lens.
    cyl((0, 0.165, 0.037), (0, 0.19, 0.037), 0.03, "gunmetal", verts=16, bevel=0.004)
    cyl((0, 0.185, 0.037), (0, 0.196, 0.037), 0.024, "steel", verts=16, bevel=0.002)
    cyl((0, 0.19, 0.037), (0, 0.199, 0.037), 0.018, "glow", verts=16, bevel=0.002)
    # Antenna.
    cyl((0.03, 0.12, 0.07), (0.03, 0.1, 0.14), 0.0035, "steel", verts=8, bevel=0.0)
    cyl((0.03, 0.12, 0.065), (0.03, 0.118, 0.082), 0.007, "gunmetal", verts=10, bevel=0.002)
    sphere((0.03, 0.1, 0.143), (0.006, 0.006, 0.006), "glow", segments=8, rings=5)


def build_tool(accent):
    """Builder gun: painted body, a glass canister of glowing build matter on top, a three-prong
    hologram emitter at the front projecting a small wireframe block."""
    mat("holo", HOLO, rough=0.3, glow=4.0)
    box((0, -0.01, -0.055), (0.034, 0.044, 0.115), "rubber", bevel=0.01, rot=(-0.2, 0, 0))
    for i in range(3):
        box((0, 0.014 + i * 0.006, -0.03 - i * 0.025), (0.032, 0.01, 0.013), "rubber", bevel=0.004, rot=(-0.2, 0, 0))
    box((0, 0.032, -0.008), (0.012, 0.012, 0.028), "gunmetal", bevel=0.004, rot=(0.3, 0, 0))
    extrude([(-0.08, 0.0), (0.12, 0.0), (0.17, 0.02), (0.17, 0.06), (0.12, 0.075), (-0.06, 0.075),
             (-0.085, 0.045)], 0.07, "accent", bevel=0.012, segments=3)
    extrude([(-0.07, -0.01), (0.1, -0.01), (0.11, 0.012), (-0.07, 0.012)], 0.06, "polymer", bevel=0.005)
    for x in (-0.036, 0.036):
        box((x, 0.04, 0.035), (0.004, 0.12, 0.03), "polymer", bevel=0.002)
        box((x * 1.04, 0.04, 0.035), (0.002, 0.08, 0.004), "glow", bevel=0.0)
    # Canister on top: glowing core in a steel cage.
    cz = 0.1
    cyl((0, -0.035, cz), (0, 0.09, cz), 0.018, "holo", verts=12, bevel=0.0)
    for y in (-0.04, 0.025, 0.09):
        cyl((0, y - 0.008, cz), (0, y + 0.008, cz), 0.023, "gunmetal", verts=14, bevel=0.003)
    for k in range(4):
        a = k * math.tau / 4 + math.pi * 0.25
        cyl((math.cos(a) * 0.02, -0.035, cz + math.sin(a) * 0.02), (math.cos(a) * 0.02, 0.085, cz + math.sin(a) * 0.02),
            0.0025, "steel", verts=6, bevel=0.0)
    box((0, 0.025, 0.08), (0.02, 0.08, 0.012), "gunmetal", bevel=0.003)
    # Emitter: barrel and three prongs.
    cyl((0, 0.165, 0.04), (0, 0.2, 0.04), 0.026, "gunmetal", r2=0.02, verts=14, bevel=0.003)
    cyl((0, 0.2, 0.04), (0, 0.206, 0.04), 0.014, "holo", verts=12, bevel=0.0)
    for k in range(3):
        a = k * math.tau / 3 + math.pi * 0.5
        base = Vector((math.cos(a) * 0.02, 0.195, 0.04 + math.sin(a) * 0.02))
        tip = Vector((math.cos(a) * 0.027, 0.245, 0.04 + math.sin(a) * 0.027))
        cyl(tuple(base), tuple(tip), 0.004, "steel", r2=0.0025, verts=6, bevel=0.0)
        sphere(tuple(tip), (0.004, 0.004, 0.004), "holo", segments=6, rings=4)
    # Hologram block (wireframe edges) in front of the prongs.
    hc = Vector((0, 0.29, 0.045))
    h = 0.024
    rot = Matrix.Rotation(0.5, 3, "Z") @ Matrix.Rotation(0.35, 3, "X")
    corners = [Vector((sx * h, sy * h, sz * h)) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    for i, a in enumerate(corners):
        for j, b in enumerate(corners):
            if j > i and (a - b).length < 2.01 * h:
                cyl(tuple(hc + rot @ a), tuple(hc + rot @ b), 0.0017, "holo", verts=4, bevel=0.0)


def survival_knife(accent):
    """Survival knife: steel clip-point blade with a serrated spine and a dark fuller, a steel guard,
    a grooved rubber grip and a pommel."""
    mat("blade", accent, rough=0.25, metal=0.8)
    mat("fuller", mix(accent, (0, 0, 0), 0.55), rough=0.35, metal=0.7)
    # Grip with finger grooves along the bottom.
    grip = [(-0.075, 0.012), (0.055, 0.014), (0.055, -0.016), (0.035, -0.019), (0.022, -0.013), (0.008, -0.019),
            (-0.006, -0.013), (-0.02, -0.019), (-0.034, -0.013), (-0.05, -0.018), (-0.075, -0.016)]
    extrude(grip, 0.026, "rubber", bevel=0.006, segments=2)
    for y in (-0.03, 0.02):
        cyl((-0.0135, y, 0.0), (0.0135, y, 0.0), 0.004, "steel", verts=8, bevel=0.001)
    box((0, -0.082, -0.002), (0.028, 0.016, 0.034), "steel", bevel=0.005)
    box((0, 0.062, -0.003), (0.02, 0.012, 0.062), "gunmetal", bevel=0.004)
    # Blade: spine at the top with a run of serrations, clip point, sharpened bottom edge.
    pts = [(0.065, 0.012)]
    for i in range(7):
        y = 0.085 + i * 0.012
        pts += [(y, 0.012), (y + 0.006, 0.019)]
    pts += [(0.175, 0.012), (0.23, 0.01), (0.3, 0.0), (0.27, -0.012), (0.2, -0.02), (0.1, -0.021), (0.065, -0.018)]

    def edge_taper(co):
        if co.z < -0.006:
            co.x *= 0.25 + 0.75 * max(0.0, (co.z + 0.021) / 0.015)
        if co.y > 0.24:
            co.x *= max(0.2, 1.0 - (co.y - 0.24) / 0.07)
        return co
    extrude(pts, 0.006, "blade", bevel=0.0012, segments=1, shape=edge_taper)
    for x in (-0.0031, 0.0031):
        box((x, 0.15, 0.002), (0.0008, 0.12, 0.006), "fuller", bevel=0.0)


# --- equipment & consumables ----------------------------------------------------------------------

def o2_canister(accent):
    """Small oxygen bottle: painted body, a dark label band with a glowing gauge strip, steel valve."""
    lathe([(0.0, -0.06), (0.026, -0.06), (0.03, -0.055), (0.03, 0.04), (0.022, 0.058), (0.011, 0.065), (0.0, 0.065)],
          "accent", (0, 0.04, 0), verts=16)
    ring_band((0, 0.04, -0.012), 0.0305, 0.04, "polymer")
    box((0, 0.04 - 0.031, -0.012), (0.012, 0.002, 0.03), "glow", bevel=0.0)
    cyl((0, 0.04, 0.062), (0, 0.04, 0.08), 0.01, "steel", verts=10, bevel=0.002)
    cyl((0, 0.04, 0.078), (0, 0.04, 0.088), 0.014, "gunmetal", verts=10, bevel=0.003)
    cyl((0, 0.04, 0.072), (0.02, 0.04, 0.072), 0.004, "steel", verts=6, bevel=0.0)


def _tank(cx, r, h, body):
    lathe([(0.0, -h * 0.5), (r * 0.8, -h * 0.5), (r, -h * 0.5 + r * 0.25), (r, h * 0.5 - r * 0.6),
           (r * 0.7, h * 0.5 - r * 0.1), (r * 0.3, h * 0.5), (0.0, h * 0.5)], body, (cx, 0.05, 0), verts=18)
    cyl((cx, 0.05, h * 0.5 - 0.004), (cx, 0.05, h * 0.5 + 0.016), r * 0.3, "steel", verts=10, bevel=0.002)


def o2_tank(accent):
    """Suit oxygen tank: a big white tank with an accent band, a pressure gauge and a valve."""
    _tank(0.0, 0.05, 0.2, "accent")
    ring_band((0, 0.05, -0.05), 0.0505, 0.018, "accent_dark", verts=18)
    mat("band", (0.25, 0.45, 0.85), rough=0.4)
    ring_band((0, 0.05, -0.05), 0.0508, 0.01, "band", verts=18)
    cyl((0, 0.05 - 0.046, 0.03), (0, 0.05 - 0.054, 0.03), 0.022, "gunmetal", verts=14, bevel=0.003)
    cyl((0, 0.05 - 0.053, 0.03), (0, 0.05 - 0.056, 0.03), 0.017, "polymer", verts=14, bevel=0.0)
    box((0.005, 0.05 - 0.057, 0.034), (0.012, 0.002, 0.003), "glow", bevel=0.0, rot=(0, 0.6, 0))
    cyl((0, 0.05, 0.11), (0.03, 0.05, 0.11), 0.005, "steel", verts=6, bevel=0.0)


def hicap_o2_tank(accent):
    """High-capacity tank: two painted bottles strapped together with a shared manifold."""
    for cx in (-0.032, 0.032):
        _tank(cx, 0.03, 0.19, "accent")
    for z in (-0.04, 0.04):
        box((0, 0.05, z), (0.13, 0.064, 0.014), "polymer", bevel=0.004)
    box((0, 0.05, 0.108), (0.08, 0.016, 0.012), "gunmetal", bevel=0.003)
    box((0, 0.05 - 0.033, 0.0), (0.03, 0.003, 0.03), "polymer", bevel=0.001)
    box((0, 0.05 - 0.035, 0.0), (0.02, 0.002, 0.004), "glow", bevel=0.0)


def thruster_pack(accent):
    """Compact thruster pack: an armoured shell with a glowing window, two nozzles with blue flames."""
    mat("shell", livery.DARK_PAINT, rough=livery.PAINT[0], metal=livery.PAINT[1])
    box((0, 0.05, 0.02), (0.13, 0.06, 0.14), "shell", bevel=0.015, segments=3)
    box((0, 0.05 - 0.031, 0.045), (0.08, 0.006, 0.04), "polymer", bevel=0.004)
    box((0, 0.05 - 0.034, 0.045), (0.066, 0.002, 0.028), "glow", bevel=0.0)
    for x in (-0.035, 0.035):
        box((x, 0.05, -0.05), (0.028, 0.04, 0.03), "gunmetal", bevel=0.005)
        cyl((x, 0.05, -0.065), (x, 0.05, -0.085), 0.013, "steel", r2=0.017, verts=12, bevel=0.002)
        cyl((x, 0.05, -0.084), (x, 0.05, -0.088), 0.012, "glow", verts=12, bevel=0.0)
    for x in (-0.068, 0.068):
        box((x, 0.05, 0.02), (0.006, 0.04, 0.1), "accent_dark", bevel=0.002)


def medkit(accent):
    """First-aid case: white shell, a red cross on the front, dark latches and a handle."""
    mat("case", WHITE, rough=0.45)
    mat("cross", accent, rough=0.5)
    box((0, 0.04, 0), (0.15, 0.06, 0.1), "case", bevel=0.01, segments=3)
    box((0, 0.04, 0.0), (0.152, 0.062, 0.008), "polymer", bevel=0.002)
    box((0, 0.04 - 0.031, -0.004), (0.016, 0.004, 0.05), "cross", bevel=0.001)
    box((0, 0.04 - 0.031, -0.004), (0.05, 0.004, 0.016), "cross", bevel=0.001)
    for x in (-0.05, 0.05):
        box((x, 0.04, 0.055), (0.01, 0.014, 0.012), "polymer", bevel=0.003)
    box((0, 0.04, 0.067), (0.11, 0.012, 0.008), "polymer", bevel=0.003)


def water_pouch(accent):
    """Soft drinking pouch: a squashed tapered bag with a spout and cap."""
    obj = sphere((0, 0.04, -0.01), (0.055, 0.025, 0.07), "accent", segments=14, rings=8)
    for v in obj.data.vertices:
        k = (v.co.z + 0.08) / 0.14
        v.co.x *= 1.15 - 0.4 * max(0.0, k - 0.4)
        v.co.z = max(v.co.z, -0.06)
    mat("liquid_hi", mix(accent, (1, 1, 1), 0.5), rough=0.2)
    sphere((-0.02, 0.04 - 0.022, 0.01), (0.012, 0.005, 0.03), "liquid_hi", segments=8, rings=5, rot=(0, 0.3, 0))
    cyl((0, 0.04, 0.05), (0, 0.04, 0.07), 0.012, "polymer", verts=10, bevel=0.002)
    cyl((0, 0.04, 0.07), (0, 0.04, 0.082), 0.014, "accent_dark", verts=10, bevel=0.003)


def filtered_water(accent):
    """Water bottle: a clear-ish body with blue water, a dark cap and a white label band."""
    mat("bottle", mix(accent, (1, 1, 1), 0.55), rough=0.15)
    mat("water", accent, rough=0.1)
    lathe([(0.0, -0.07), (0.028, -0.07), (0.03, -0.065), (0.03, 0.03), (0.022, 0.05), (0.012, 0.058),
           (0.012, 0.066), (0.0, 0.066)], "bottle", (0, 0.04, 0), verts=16)
    ring_band((0, 0.04, -0.025), 0.0306, 0.07, "water")
    ring_band((0, 0.04, 0.0), 0.0312, 0.022, "polymer")
    cyl((0, 0.04, 0.064), (0, 0.04, 0.08), 0.0135, "accent_dark", verts=12, bevel=0.003)


def water_bulb(accent):
    """Harvested water bulb: a glossy translucent-looking sphere with a green stem and leaf."""
    mat("bulb", accent, rough=0.12)
    mat("stem", (0.3, 0.6, 0.3), rough=0.6)
    sphere((0, 0.04, 0), (0.045, 0.045, 0.042), "bulb", segments=16, rings=9)
    mat("bulb_hi", mix(accent, (1, 1, 1), 0.6), rough=0.1)
    sphere((-0.018, 0.04 - 0.03, 0.018), (0.01, 0.006, 0.01), "bulb_hi", segments=8, rings=5)
    cyl((0, 0.04, 0.04), (0.004, 0.04, 0.065), 0.005, "stem", r2=0.003, verts=8, bevel=0.0)
    sphere((0.008, 0.04, 0.068), (0.012, 0.006, 0.005), "stem", segments=8, rings=4)


def tomato(accent):
    """A tomato from the crew's own seed: glossy, slightly squashed, a green star on top."""
    mat("skin", accent, rough=0.18)
    mat("stem", (0.3, 0.55, 0.26), rough=0.6)
    sphere((0, 0.04, 0), (0.044, 0.044, 0.037), "skin", segments=16, rings=9)
    for k in range(5):
        a = k * math.tau / 5
        sphere((math.cos(a) * 0.015, 0.04 + math.sin(a) * 0.015, 0.0355), (0.014, 0.005, 0.003), "stem", segments=6, rings=3, rot=(0, 0, a))
    cyl((0, 0.04, 0.034), (0.003, 0.04, 0.05), 0.003, "stem", verts=6, bevel=0.0)


def tomato_seed(accent):
    """A twist of hull insulation folded into a seed packet, a red dot for a label."""
    mat("packet", (0.86, 0.82, 0.72), rough=0.8)
    mat("dot", accent, rough=0.6)
    box((0, 0.04, 0), (0.062, 0.088, 0.012), "packet", bevel=0.004, segments=2)
    box((0, 0.078, 0.004), (0.064, 0.016, 0.01), "accent_dark", bevel=0.002)
    cyl((0, 0.032, 0.005), (0, 0.032, 0.0075), 0.017, "dot", verts=14, bevel=0.0)


def ration_bar(accent):
    """Wrapped ration bar: a foil wrapper with crimped ends and a white label with a red stripe."""
    mat("wrapper", accent, rough=0.35, metal=0.3)
    mat("label", WHITE, rough=0.6)
    mat("stripe", RED, rough=0.5)
    box((0, 0.04, 0), (0.12, 0.05, 0.022), "wrapper", bevel=0.006, segments=3)
    for x in (-0.066, 0.066):
        box((x, 0.04, 0), (0.014, 0.046, 0.006), "accent_dark", bevel=0.002)
    box((0, 0.04, 0.0105), (0.05, 0.052, 0.003), "label", bevel=0.001)
    box((0, 0.04, 0.0125), (0.014, 0.053, 0.003), "stripe", bevel=0.0)


def bio_paste(accent):
    """Tub of nutrient paste: a tapered painted cup with a white label and a dark lid."""
    lathe([(0.0, -0.045), (0.03, -0.045), (0.04, 0.04), (0.0, 0.04)], "accent", (0, 0.04, 0), verts=16)
    mat("label", WHITE, rough=0.6)
    ring_band((0, 0.04, 0.0), 0.0357, 0.03, "label")
    lathe([(0.0, 0.038), (0.043, 0.038), (0.043, 0.05), (0.0, 0.052)], "polymer", (0, 0.04, 0), verts=16)


def _bowl(accent, bits):
    mat("bowl", (0.55, 0.47, 0.38), rough=0.7)
    mat("soup", accent, rough=0.25)
    lathe([(0.0, -0.03), (0.028, -0.03), (0.03, -0.027), (0.046, -0.015), (0.056, 0.002), (0.06, 0.02),
           (0.056, 0.023), (0.051, 0.006), (0.0, 0.006)], "bowl", (0, 0.04, 0), verts=18)
    lathe([(0.0, 0.016), (0.054, 0.016), (0.0, 0.0165)], "soup", (0, 0.04, 0), verts=18)
    random.seed(len(bits))
    for color, count, size in bits:
        mat("bit_%s" % (color,), color, rough=0.5)
        for _ in range(count):
            a = random.uniform(0, math.tau)
            r = random.uniform(0.0, 0.035)
            sphere((math.cos(a) * r, 0.04 + math.sin(a) * r, 0.017), (size, size, size * 0.6), "bit_%s" % (color,),
                   segments=7, rings=4)


def frond_broth(accent):
    """Bowl of green broth with floating frond pieces."""
    _bowl(accent, [((0.25, 0.55, 0.25), 5, 0.008)])


def hearty_stew(accent):
    """Bowl of thick stew with chunks."""
    _bowl(accent, [((0.5, 0.3, 0.18), 5, 0.011), ((0.35, 0.55, 0.25), 3, 0.007)])


def _meat(accent, cooked):
    mat("meat", accent, rough=0.6 if not cooked else 0.4)
    mat("fat", mix(accent, (1, 1, 1), 0.55), rough=0.5)
    mat("bone", (0.9, 0.88, 0.8), rough=0.6)
    obj = sphere((0, 0.04, 0), (0.05, 0.035, 0.03), "meat", segments=14, rings=8)
    for v in obj.data.vertices:
        v.co.x += 0.004 * math.sin(v.co.y * 90.0)
    if cooked:
        for i in range(3):
            box((-0.02 + i * 0.02, 0.04, 0.028), (0.006, 0.05, 0.004), "accent_dark", bevel=0.0, rot=(0, 0, 0.6))
    else:
        box((0.0, 0.04, 0.027), (0.05, 0.006, 0.003), "fat", bevel=0.0, rot=(0, 0, 0.5))
    cyl((0.035, 0.065, 0), (0.075, 0.1, 0.0), 0.006, "bone", verts=8, bevel=0.0)
    sphere((0.078, 0.103, 0.0), (0.01, 0.01, 0.01), "bone", segments=8, rings=5)


def drifter_meat(accent):
    """Raw drifter steak with a streak of fat and a bone."""
    _meat(accent, False)


def drifter_roast(accent):
    """Roasted drifter drumstick with grill marks."""
    _meat(accent, True)


# --- resources ------------------------------------------------------------------------------------

def stone(accent):
    """A fist-sized lumpy stone."""
    mat("stone", accent, rough=0.85)
    rock((0, 0.04, 0), (0.05, 0.045, 0.038), "stone", rough=0.28, seed=1)


def _ore(accent, seed):
    mat("host", (0.3, 0.29, 0.32), rough=0.85)
    mat("ore", accent, rough=0.35, metal=0.5)
    rock((0, 0.04, 0), (0.05, 0.045, 0.04), "host", rough=0.25, seed=seed)
    random.seed(seed)
    for _ in range(6):
        d = Vector((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-0.6, 1))).normalized()
        c = Vector((0, 0.04, 0)) + Vector((d.x * 0.045, d.y * 0.04, d.z * 0.036))
        s = random.uniform(0.008, 0.013)
        box(tuple(c), (s, s, s), "ore", bevel=0.0, rot=(random.uniform(0, 3), random.uniform(0, 3), random.uniform(0, 3)))


def iron_ore(accent):
    """Dark rock studded with rusty iron nodules."""
    _ore(accent, 3)


def copper_ore(accent):
    """Dark rock studded with teal copper crystals."""
    _ore(accent, 5)


def scrap_metal(accent):
    """A couple of bent, riveted hull plates."""
    mat("plate", accent, rough=0.45, metal=0.6)

    def bend(co):
        co.z += 0.18 * co.x * co.x
        return co
    extrude([(-0.06, -0.035), (0.045, -0.04), (0.06, 0.01), (0.03, 0.04), (-0.05, 0.035)], 0.005, "plate",
            plane="XY", bevel=0.0015, shape=bend)
    p2 = extrude([(-0.04, -0.02), (0.04, -0.025), (0.035, 0.03), (-0.045, 0.025)], 0.005, "gunmetal", plane="XY",
                 bevel=0.0015)
    p2.matrix_world = Matrix.LocRotScale(Vector((0.015, 0.05, 0.012)), _euler((0.25, -0.2, 0.5)), None)
    for x, y in ((-0.045, -0.025), (-0.045, 0.022), (0.04, -0.028), (0.035, 0.025)):
        cyl((x, y, 0.18 * x * x + 0.002), (x, y, 0.18 * x * x + 0.0045), 0.004, "steel", verts=8, bevel=0.0)


def glow_crystal(accent):
    """A cluster of glowing violet crystal prisms on a little rock base."""
    mat("crystal", accent, rough=0.15, glow=1.5)
    mat("host", (0.3, 0.29, 0.32), rough=0.85)
    rock((0, 0.04, -0.03), (0.04, 0.035, 0.018), "host", rough=0.2, seed=2)
    for (x, y, h, r, lean) in ((0, 0.04, 0.09, 0.016, 0.0), (-0.022, 0.035, 0.06, 0.011, -0.35),
                               (0.022, 0.045, 0.065, 0.012, 0.3), (0.004, 0.022, 0.05, 0.009, 0.25)):
        base = Vector((x, y, -0.025))
        d = Vector((math.sin(lean), -0.15 * lean, math.cos(lean))).normalized()
        cyl(tuple(base), tuple(base + d * h), r, "crystal", verts=6, bevel=0.0)
        lib.cone(tuple(base + d * h), tuple(base + d * (h + r * 1.6)), r, "crystal", verts=6)
        PARTS.append(bpy.context.active_object)


def plant_fiber(accent):
    """A bundle of long fibrous blades tied with a band."""
    mat("fiber", accent, rough=0.7)
    mat("tie", (0.55, 0.45, 0.3), rough=0.8)
    random.seed(4)
    for i in range(9):
        a = i * math.tau / 9
        bx, by = math.cos(a) * 0.01, math.sin(a) * 0.01
        top = Vector((bx * 3.0 + random.uniform(-0.01, 0.01), 0.04 + by * 3.0, 0.09 + random.uniform(-0.015, 0.01)))
        extrude([(-0.004, 0.0), (0.004, 0.0), (0.0015, 1.0), (-0.0015, 1.0)], 0.002, "fiber", plane="XZ",
                bevel=0.0, shape=lambda co, b=Vector((bx, 0.04 + by, -0.07)), t=top:
                (b + (t - b) * co.z + Vector((co.x, co.y, 0.0)) * (1.0 if co.z < 0.5 else 1.4))[:])
    ring_band((0, 0.04, -0.015), 0.016, 0.012, "tie", verts=12)


def resin(accent):
    """A glossy amber drop of resin."""
    mat("resin", accent, rough=0.1, glow=0.3)
    obj = sphere((0, 0.04, 0), (0.035, 0.035, 0.035), "resin", segments=14, rings=9)
    for v in obj.data.vertices:
        if v.co.z > 0.0:
            k = v.co.z / 0.035
            v.co.x *= 1.0 - 0.85 * k
            v.co.y = 0.04 + (v.co.y - 0.04) * (1.0 - 0.85 * k)
            v.co.z *= 1.6
    mat("resin_hi", mix(accent, (1, 1, 1), 0.6), rough=0.1)
    sphere((-0.012, 0.04 - 0.028, 0.0), (0.006, 0.004, 0.01), "resin_hi", segments=8, rings=5)


def alien_alloy(accent):
    """A hexagonal ingot of alien alloy with a glowing inlay."""
    mat("alloy", accent, rough=0.25, metal=0.6)
    w, h = 0.05, 0.028
    hexagon = [(-w, 0.0), (-w * 0.6, h), (w * 0.6, h), (w, 0.0), (w * 0.6, -h), (-w * 0.6, -h)]
    extrude(hexagon, 0.022, "alloy", plane="XY", off=0.0, bevel=0.004)
    box((0, 0.0, 0.0115), (0.06, 0.003, 0.002), "glow", bevel=0.0)
    box((0, 0.0, 0.0115), (0.003, 0.03, 0.002), "glow", bevel=0.0)


def _prisms(m, specs, base_z=-0.025):
    """Hexagonal crystal prisms with pointed tips: (x, y, height, radius, lean) each."""
    for (x, y, h, r, lean) in specs:
        base = Vector((x, y, base_z))
        d = Vector((math.sin(lean), -0.15 * lean, math.cos(lean))).normalized()
        cyl(tuple(base), tuple(base + d * h), r, m, verts=6, bevel=0.0)
        lib.cone(tuple(base + d * h), tuple(base + d * (h + r * 1.6)), r, m, verts=6)
        PARTS.append(bpy.context.active_object)


def quartz(accent):
    """A cluster of clear, pale quartz prisms on a grey rock base."""
    mat("quartz", accent, rough=0.08, metal=0.1)
    mat("host", (0.42, 0.41, 0.44), rough=0.85)
    rock((0, 0.04, -0.03), (0.042, 0.036, 0.018), "host", rough=0.2, seed=6)
    _prisms("quartz", ((0, 0.04, 0.08, 0.014, 0.05), (-0.02, 0.03, 0.055, 0.01, -0.4), (0.02, 0.05, 0.06, 0.011, 0.35),
                       (0.008, 0.02, 0.045, 0.008, 0.3), (-0.012, 0.055, 0.04, 0.008, -0.2)))


def spore_sac(accent):
    """A papery, spotted spore sac with a short torn stalk."""
    mat("sac", accent, rough=0.7)
    mat("spots", mix(accent, (0, 0, 0), 0.4), rough=0.8)
    obj = sphere((0, 0.04, 0), (0.038, 0.036, 0.034), "sac", segments=14, rings=9)
    for v in obj.data.vertices:
        v.co.z += 0.003 * math.sin(v.co.x * 160.0) * math.cos(v.co.y * 140.0)
    random.seed(8)
    for _ in range(7):
        d = Vector((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-0.3, 1))).normalized()
        c = Vector((0, 0.04, 0)) + Vector((d.x * 0.037, d.y * 0.035, d.z * 0.033))
        sphere(tuple(c), (0.006, 0.006, 0.003), "spots", segments=8, rings=4,
               rot=tuple(d.to_track_quat("Z", "Y").to_euler()))
    cyl((0, 0.04, 0.03), (0.004, 0.042, 0.048), 0.007, "spots", r2=0.004, verts=8, bevel=0.0)


def lumen_cap(accent):
    """A small glowing mushroom: pale stem, a domed cap with a glowing underside."""
    mat("cap", accent, rough=0.4, glow=1.2)
    mat("stem", (0.85, 0.86, 0.78), rough=0.6)
    lathe(((0.0, 0.0), (0.009, 0.0), (0.008, 0.03), (0.0105, 0.05), (0.0, 0.05)), "stem", center=(0, 0.04, -0.03),
          verts=10)
    lathe(((0.0, 0.0), (0.038, 0.0), (0.036, 0.008), (0.028, 0.02), (0.014, 0.028), (0.0, 0.03)), "cap",
          center=(0, 0.04, 0.015), verts=16)
    lathe(((0.036, 0.0), (0.0, 0.004)), "glow", center=(0, 0.04, 0.0145), verts=16)


def sulfur(accent):
    """A crust of bright yellow sulfur crystals on a brown rock."""
    mat("host", (0.42, 0.34, 0.22), rough=0.85)
    mat("sulfur", accent, rough=0.35)
    rock((0, 0.04, -0.012), (0.048, 0.04, 0.024), "host", rough=0.25, seed=9)
    random.seed(9)
    for _ in range(9):
        x, y = random.uniform(-0.03, 0.03), 0.04 + random.uniform(-0.025, 0.025)
        s = random.uniform(0.007, 0.013)
        box((x, y, 0.008 + random.uniform(0, 0.006)), (s, s, s), "sulfur", bevel=0.0,
            rot=(random.uniform(0, 3), random.uniform(0, 3), random.uniform(0, 3)))


def titanium_ore(accent):
    """Dark rock cut by a bright silver-blue metallic seam."""
    mat("host", (0.28, 0.27, 0.3), rough=0.85)
    mat("ti", accent, rough=0.22, metal=0.9)
    rock((0, 0.04, 0), (0.05, 0.044, 0.04), "host", rough=0.22, seed=11)
    box((0, 0.04, 0.0), (0.098, 0.088, 0.008), "ti", bevel=0.002, rot=(0.5, 0.3, 0.0))


def magmatite(accent):
    """Black glassy volcanic rock with glowing orange cracks."""
    mat("basalt", (0.07, 0.06, 0.065), rough=0.3)
    mat("magma", accent, rough=0.4, glow=3.0)
    rock((0, 0.04, 0), (0.036, 0.033, 0.03), "magma", rough=0.15, seed=12)
    random.seed(12)
    for k in range(7):
        a = k * math.tau / 7
        d = Vector((math.cos(a), math.sin(a), random.uniform(-0.5, 0.9))).normalized()
        c = Vector((0, 0.04, 0)) + Vector((d.x * 0.018, d.y * 0.016, d.z * 0.014))
        rock(tuple(c), (0.026, 0.024, 0.022), "basalt", rough=0.25, seed=random.randint(0, 99))


def lithium_salt(accent):
    """A cluster of pale pink salt cubes."""
    mat("salt", accent, rough=0.3)
    random.seed(13)
    for i in range(7):
        x, y = random.uniform(-0.03, 0.03), 0.04 + random.uniform(-0.025, 0.025)
        s = random.uniform(0.014, 0.026) * (1.4 if i == 0 else 1.0)
        box((x, y, s * 0.4 - 0.01), (s, s, s), "salt", bevel=0.0015,
            rot=(random.uniform(-0.4, 0.4), random.uniform(-0.4, 0.4), random.uniform(0, 3)))


def umbral_ore(accent):
    """Near-black rock with deep violet crystals that barely glow."""
    mat("host", (0.08, 0.075, 0.1), rough=0.6)
    mat("umbral", accent, rough=0.15, metal=0.3, glow=0.6)
    rock((0, 0.04, 0), (0.05, 0.045, 0.04), "host", rough=0.25, seed=14)
    random.seed(14)
    for _ in range(5):
        d = Vector((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-0.2, 1))).normalized()
        base = Vector((0, 0.04, 0)) + Vector((d.x * 0.035, d.y * 0.03, d.z * 0.03))
        cyl(tuple(base), tuple(base + d * 0.02), 0.008, "umbral", verts=6, bevel=0.0)
        lib.cone(tuple(base + d * 0.02), tuple(base + d * 0.034), 0.008, "umbral", verts=6)
        PARTS.append(bpy.context.active_object)


def chitin_shard(accent):
    """A curved, ridged plate of creature shell."""
    mat("chitin", accent, rough=0.35, metal=0.05)

    def curl(co):
        co.z += 0.25 * co.x * co.x + 0.12 * co.y * co.y
        return co
    extrude([(-0.055, -0.03), (0.0, -0.045), (0.06, -0.02), (0.05, 0.03), (-0.01, 0.045), (-0.06, 0.02)], 0.008,
            "chitin", plane="XY", bevel=0.0015, shape=curl)
    for x in (-0.03, 0.0, 0.03):
        box((x, 0.0, 0.25 * x * x + 0.003), (0.004, 0.07, 0.003), "accent_dark", bevel=0.0)


def stalker_gland(accent):
    """A soft glowing gland with a stub of vessel."""
    mat("gland", accent, rough=0.25, glow=0.8)
    mat("vessel", (0.55, 0.3, 0.35), rough=0.5)
    obj = sphere((0, 0.04, 0), (0.034, 0.03, 0.028), "gland", segments=14, rings=9)
    for v in obj.data.vertices:
        v.co.x *= 1.0 + 0.15 * math.sin(v.co.y * 80.0)
    cyl((0, 0.07, 0.0), (0.004, 0.09, 0.008), 0.007, "vessel", r2=0.005, verts=8, bevel=0.0)


def tender_relic(accent):
    """A palm-sized black stone shard with glowing teal seams."""
    mat("blackstone", (0.08, 0.085, 0.1), rough=0.3, metal=0.2)
    w, h = 0.03, 0.05
    shard = [(0.0, -h), (w, -h * 0.4), (w * 0.8, h * 0.6), (0.0, h), (-w * 0.8, h * 0.6), (-w, -h * 0.4)]
    extrude([(x, y + 0.04) for x, y in shard], 0.018, "blackstone", plane="XY", bevel=0.003)
    box((0.0, 0.035, 0.0095), (0.003, 0.07, 0.002), "glow", bevel=0.0)
    box((0.009, 0.05, 0.0095), (0.02, 0.003, 0.002), "glow", bevel=0.0, rot=(0, 0, 0.6))
    box((-0.008, 0.025, 0.0095), (0.016, 0.003, 0.002), "glow", bevel=0.0, rot=(0, 0, -0.5))


def _ingot(accent):
    mat("ingot", accent, rough=0.3, metal=0.8)
    bm = bmesh.new()
    bot = [bm.verts.new((x * 0.055, y * 0.028, -0.014)) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    top = [bm.verts.new((x * 0.045, y * 0.02, 0.014)) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    bm.faces.new(bot)
    bm.faces.new(top)
    for i in range(4):
        j = (i + 1) % 4
        bm.faces.new((bot[i], bot[j], top[j], top[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = _from_bm(bm)
    obj.location = (0, 0.04, 0)
    _add(_bevel(obj, 0.003, 2), "ingot")


def iron_ingot(accent):
    """A cast iron ingot."""
    _ingot(accent)


def copper_ingot(accent):
    """A cast copper ingot."""
    _ingot(accent)


def metal_plate(accent):
    """A machined plate with bolts in the corners."""
    mat("plate", accent, rough=0.35, metal=0.7)
    box((0, 0.04, 0), (0.11, 0.08, 0.008), "plate", bevel=0.003)
    for x in (-0.045, 0.045):
        for y in (0.01, 0.07):
            cyl((x, y, 0.003), (x, y, 0.0065), 0.004, "gunmetal", verts=6, bevel=0.0)


def copper_wire(accent):
    """A spool of copper wire with dark flanges and a loose end."""
    mat("copper", accent, rough=0.3, metal=0.85)
    c = (0, 0.04, 0)
    for y in (-0.03, 0.03):
        cyl((0, 0.04 + y - 0.003, 0), (0, 0.04 + y + 0.003, 0), 0.04, "polymer", verts=16, bevel=0.0015)
    cyl((0, 0.04 - 0.028, 0), (0, 0.04 + 0.028, 0), 0.03, "copper", verts=16, bevel=0.0)
    for i in range(6):
        y = 0.04 - 0.024 + i * 0.0096
        torus((0, y, 0), 0.03, 0.0035, "copper", rot=(math.pi * 0.5, 0, 0), seg=16, mseg=5)
    cyl((0, 0.04 - 0.033, 0), (0, 0.04 + 0.033, 0), 0.008, "steel", verts=10, bevel=0.0)
    cyl((0.028, 0.04, 0.01), (0.06, 0.03, 0.04), 0.0025, "copper", verts=6, bevel=0.0)
    del c


def rope(accent):
    """A coil of rope with a loose end."""
    mat("rope", accent, rough=0.85)
    for i in range(4):
        torus((0, 0.04, -0.012 + i * 0.008), 0.042 - i * 0.003, 0.005, "rope", seg=20, mseg=6)
    cyl((0.04, 0.04, 0.0), (0.07, 0.0, -0.01), 0.005, "rope", verts=6, bevel=0.0)


def circuit_board(accent):
    """A green circuit board with a chip, gold traces, a few components and a status LED."""
    mat("pcb", accent, rough=0.5)
    mat("gold", GOLD, rough=0.3, metal=0.9)
    box((0, 0.04, 0), (0.1, 0.075, 0.004), "pcb", bevel=0.001)
    box((0, 0.04, 0.0035), (0.03, 0.03, 0.004), "polymer", bevel=0.001)
    for i in range(5):
        for side in (-1, 1):
            box((-0.012 + i * 0.006, 0.04 + side * 0.0175, 0.0025), (0.002, 0.006, 0.001), "steel", bevel=0.0)
    for x0, y0, x1, y1 in ((-0.045, 0.01, -0.02, 0.03), (-0.02, 0.03, -0.015, 0.03), (0.02, 0.05, 0.045, 0.07),
                           (0.02, 0.03, 0.045, 0.015), (-0.045, 0.07, -0.015, 0.05)):
        d = Vector((x1 - x0, y1 - y0))
        box(((x0 + x1) * 0.5, (y0 + y1) * 0.5, 0.0023), (d.length, 0.0018, 0.0006), "gold", bevel=0.0,
            rot=(0, 0, math.atan2(d.y, d.x)))
    for x, y in ((0.035, 0.065), (0.04, 0.02), (-0.035, 0.015)):
        cyl((x, y, 0.002), (x, y, 0.012), 0.004, "gunmetal", verts=8, bevel=0.0)
    box((-0.036, 0.068, 0.004), (0.006, 0.004, 0.004), "glow", bevel=0.0)


BUILDERS = {
    "pickaxe": pickaxe, "mining_drill": mining_drill, "scanner": scanner, "build_tool": build_tool,
    "survival_knife": survival_knife,
    "o2_canister": o2_canister, "o2_tank": o2_tank, "hicap_o2_tank": hicap_o2_tank, "thruster_pack": thruster_pack,
    "medkit": medkit, "water_pouch": water_pouch, "filtered_water": filtered_water, "water_bulb": water_bulb,
    "tomato": tomato, "tomato_seed": tomato_seed,
    "ration_bar": ration_bar, "bio_paste": bio_paste, "frond_broth": frond_broth, "hearty_stew": hearty_stew,
    "drifter_meat": drifter_meat, "drifter_roast": drifter_roast,
    "stone": stone, "iron_ore": iron_ore, "copper_ore": copper_ore, "scrap_metal": scrap_metal,
    "glow_crystal": glow_crystal, "plant_fiber": plant_fiber, "resin": resin, "alien_alloy": alien_alloy,
    "iron_ingot": iron_ingot, "copper_ingot": copper_ingot, "metal_plate": metal_plate,
    "copper_wire": copper_wire, "rope": rope, "circuit_board": circuit_board,
    "quartz": quartz, "spore_sac": spore_sac, "lumen_cap": lumen_cap, "sulfur": sulfur, "titanium_ore": titanium_ore,
    "magmatite": magmatite, "lithium_salt": lithium_salt, "umbral_ore": umbral_ore, "chitin_shard": chitin_shard,
    "stalker_gland": stalker_gland, "tender_relic": tender_relic,
}

import held_items_processed  # noqa: E402
BUILDERS.update(held_items_processed.builders(sys.modules[__name__]))
import held_items_variants  # noqa: E402
BUILDERS.update(held_items_variants.builders(sys.modules[__name__]))
import held_items_gear  # noqa: E402
BUILDERS.update(held_items_gear.builders(sys.modules[__name__]))


def build(item_id):
    lib.reset()
    PARTS.clear()
    accent = item_color(item_id)
    standard_mats(accent)
    BUILDERS[item_id](accent)
    return finish(item_id)


# --- preview --------------------------------------------------------------------------------------

def render_lineup(paths, out_png, cell=200):
    """Imports every exported model and renders them in a labelled grid (tools first, larger)."""
    lib.reset()
    cols = min(9, len(paths))
    spacing = 0.22
    objs = []
    for i, path in enumerate(paths):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=path)
        new = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
        for o in new:
            r, c = divmod(i, cols)
            o.rotation_mode = "XYZ"
            o.rotation_euler = (0.35, 0, -1.25)
            bpy.context.view_layer.update()
            corners = [o.matrix_world @ Vector(b) for b in o.bound_box]
            lo = Vector([min(v[k] for v in corners) for k in range(3)])
            hi = Vector([max(v[k] for v in corners) for k in range(3)])
            fit = min(1.0, spacing * 0.85 / max(hi.x - lo.x, hi.z - lo.z))
            o.scale = (fit, fit, fit)
            o.location = Vector(((c - (cols - 1) * 0.5) * spacing, 0, -r * spacing)) - (lo + hi) * 0.5 * fit
            objs.append(o)
    for m in bpy.data.materials:
        if not m.use_nodes:
            continue
        nt = m.node_tree
        p = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if p is None or p.inputs["Base Color"].is_linked:
            continue
        col = nt.nodes.new("ShaderNodeVertexColor")
        col.layer_name = "Col"
        mx = nt.nodes.new("ShaderNodeMix")
        mx.data_type = "RGBA"
        mx.blend_type = "MULTIPLY"
        mx.inputs["Factor"].default_value = 1.0
        mx.inputs[6].default_value = p.inputs["Base Color"].default_value
        nt.links.new(col.outputs["Color"], mx.inputs[7])
        nt.links.new(mx.outputs[2], p.inputs["Base Color"])
    rows = (len(paths) + cols - 1) // cols
    lib.setup_render(cell * cols, cell * rows + cell // 5, samples=48)
    lib.world((0.42, 0.42, 0.48), 0.8)
    lib.light("SUN", (2, -3, 4), 3.5, (1.0, 0.93, 0.85))
    lib.light("AREA", (-1.5, -2, 1), 40.0, (0.7, 0.8, 1.0), size=2.0)
    lib.camera((0, -4, -(rows - 1) * spacing * 0.5), (0, 0, -(rows - 1) * spacing * 0.5), ortho=cols * spacing)
    lib.render(out_png)


def main():
    a = lib.args()
    only = a.get("only", "")
    out = a["out"] or os.path.join(ROOT, "assets", "models", "items")
    paths = []
    for item_id in BUILDERS:
        if only and item_id not in only.split(","):
            continue
        build(item_id)
        path = os.path.join(out, item_id + ".glb")
        lib.export_glb(path)
        paths.append(path)
    if a["renders"]:
        os.makedirs(a["renders"], exist_ok=True)
        render_lineup(paths, os.path.join(a["renders"], "held_items_lineup.png"), int(a.get("cell", "200")))


if __name__ == "__main__":
    main()
