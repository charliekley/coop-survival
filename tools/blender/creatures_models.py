"""Builds the creature models (everything but the stalker) in Blender and exports one .glb per kind.

Run headless (Blender 4.x, with python3-numpy):
    blender -b -P tools/blender/creatures_models.py -- --out assets/models/creatures [--only drifter]

Conventions (the game's loader, game/creatures/creature_model.gd, relies on them):
- Blender +Y is the creature's front (Godot -Z) and +Z is up. The model origin is the creature node's
  origin in the game: the body centre at its hover height (`params.hover`), so the ground is z = -hover.
- Every animated part is its own object with its origin on its pivot (joint) and no rotation, except
  where a builder says so (burrow maw feelers keep a yaw). Child parts are parented, so Godot gets the
  same node tree. The part names of each kind are listed at the top of its builder and in PARTS; the
  shapes in game/creatures/shapes/ look them up by name and animate their rotations.
- No textures: colour attribute "Col" = albedo (sRGB) x baked ambient occlusion, alpha = glow mask.
  Objects whose name ends in "_Clear" are drawn translucent (the drifter's gas bladder).
- Triangle budgets (target hardware is integrated graphics): BUDGETS below; the build fails above them.
Every kind now has a TRELLIS model (tools/blender/<kind>_parts.py), so these builders only run with --only.
The old spire mantis placeholder here predates tools/blender/mantis_parts.py: its parts (a rock spire body,
Rubble) no longer match MantisShape, which now draws the real rock spire itself while hidden.
"""

import math
import os
import random
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

import bpy  # noqa: E402
import bmesh  # noqa: E402
from mathutils import Vector, noise  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ROCK_SPIRE = os.path.join(ROOT, "assets", "models", "flora", "rock_spire.glb")
AO_FLOOR = 0.4
BUDGETS = {
    "drifter": 6000, "wreck_crawler": 6000, "lantern_grazer": 6000, "spire_mantis": 6000,
    "burrow_maw": 6000, "moss_leviathan": 15000,
}
CLEAR = "_Clear"


# --- colour helpers -------------------------------------------------------------------------------

def lerp3(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def smooth(e0, e1, x):
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def paint(obj, fn):
    """fn(world_co, world_normal) -> (r, g, b, glow); writes the "Col" corner attribute."""
    me = obj.data
    layer = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    me.color_attributes.active_color = layer
    mw = obj.matrix_world
    nm = mw.to_3x3()
    for poly in me.polygons:
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index]
            layer.data[li].color = fn(mw @ v.co, (nm @ v.normal).normalized())
    return obj


def solid(color, glow=0.0):
    return lambda co, n: (*color, glow)


# --- geometry -------------------------------------------------------------------------------------

def _obj_from_bm(bm, name="part"):
    for f in bm.faces:
        f.smooth = True
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def _outward(bm, faces, centers):
    """Flips `faces` if most of them point toward their centre line (centers: per face)."""
    bm.normal_update()
    score = sum((f.calc_center_median() - c).dot(f.normal) for f, c in zip(faces, centers))
    if score < 0.0:
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))


def loft(centers, rw, rh, segs=10, up=(0, 0, 1), cap0=True, tip=False, bump=0.0, bump_scale=2.0,
         color=None):
    """A tube through `centers` with an elliptical section (rw along the side axis, rh along `up`).
    tip: the last centre is a point (horns, claws, tendrils). bump: noise displacement (m)."""
    bm = bmesh.new()
    pts = [Vector(c) for c in centers]
    n = len(pts)
    rings = []
    ring_c = []
    for i, c in enumerate(pts):
        if tip and i == n - 1:
            rings.append([bm.verts.new(c)])
            ring_c.append(c)
            continue
        t = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
        u = Vector(up)
        if abs(t.dot(u)) > 0.97:
            u = Vector((0, 1, 0)) if abs(t.y) < 0.9 else Vector((1, 0, 0))
        side = t.cross(u).normalized()
        upv = side.cross(t).normalized()
        ring = []
        for k in range(segs):
            a = k / segs * math.tau
            off = side * math.cos(a) * rw[i] + upv * math.sin(a) * rh[i]
            p = c + off
            if bump:
                p += off.normalized() * bump * noise.noise(p * bump_scale)
            ring.append(bm.verts.new(p))
        rings.append(ring)
        ring_c.append(c)
    faces, fc = [], []
    for i in range(n - 1):
        a, b = rings[i], rings[i + 1]
        if len(b) == 1:
            for k in range(segs):
                faces.append(bm.faces.new((a[k], a[(k + 1) % segs], b[0])))
                fc.append(ring_c[i])
            continue
        for k in range(segs):
            faces.append(bm.faces.new((a[k], a[(k + 1) % segs], b[(k + 1) % segs], b[k])))
            fc.append((ring_c[i] + ring_c[i + 1]) * 0.5)
    if cap0:
        c0 = bm.verts.new(pts[0])
        for k in range(segs):
            bm.faces.new((rings[0][(k + 1) % segs], rings[0][k], c0))
    if not tip:
        c1 = bm.verts.new(pts[-1])
        for k in range(segs):
            bm.faces.new((rings[-1][k], rings[-1][(k + 1) % segs], c1))
    _outward(bm, faces, fc)
    obj = _obj_from_bm(bm)
    return paint(obj, color) if color else obj


def lathe(profile, segs, center=(0, 0, 0), color=None, bump=0.0, bump_scale=2.0, outward=True):
    """Revolves [(radius, z)] around the Z axis through `center`."""
    bm = bmesh.new()
    c = Vector(center)
    rings = []
    for r, z in profile:
        if r <= 1e-4:
            rings.append([bm.verts.new(c + Vector((0, 0, z)))])
            continue
        ring = []
        for k in range(segs):
            a = k / segs * math.tau
            d = Vector((math.cos(a), math.sin(a), 0))
            p = c + d * r + Vector((0, 0, z))
            if bump:
                p += d * bump * noise.noise(p * bump_scale)
            ring.append(bm.verts.new(p))
        rings.append(ring)
    faces = []
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        if len(a) == 1 and len(b) == 1:
            continue
        if len(a) == 1:
            for k in range(segs):
                faces.append(bm.faces.new((a[0], b[(k + 1) % segs], b[k])))
        elif len(b) == 1:
            for k in range(segs):
                faces.append(bm.faces.new((a[k], a[(k + 1) % segs], b[0])))
        else:
            for k in range(segs):
                faces.append(bm.faces.new((a[k], a[(k + 1) % segs], b[(k + 1) % segs], b[k])))
    # Orientation: the first ring with a radius decides (outer wall faces away from the axis).
    bm.normal_update()
    probe = next(f for f in faces if len(f.verts) >= 3)
    radial = probe.calc_center_median() - c
    radial.z = 0.0
    if (radial.dot(probe.normal) < 0.0) == outward:
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
    obj = _obj_from_bm(bm)
    return paint(obj, color) if color else obj


def ell(center, radii, segs=12, rings=7, color=None, bump=0.0, bump_scale=2.0):
    """An ellipsoid."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=1.0)
    c = Vector(center)
    for v in bm.verts:
        p = Vector((v.co.x * radii[0], v.co.y * radii[1], v.co.z * radii[2]))
        if bump:
            p += v.co.normalized() * bump * noise.noise((c + p) * bump_scale)
        v.co = c + p
    obj = _obj_from_bm(bm)
    return paint(obj, color) if color else obj


def plate(center, size, normal, yaw=0.0, color=None):
    """A thin box lying on a surface with the given normal (scrap plates, scutes)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    n = Vector(normal).normalized()
    rot = n.to_track_quat("Z", "Y").to_matrix()
    spin = Vector((0, 0, 1)).to_track_quat("Z", "Y").to_matrix()
    from mathutils import Matrix
    yaw_m = Matrix.Rotation(yaw, 3, "Z")
    for v in bm.verts:
        v.co = Vector(center) + rot @ (yaw_m @ (spin @ v.co))
    for f in bm.faces:
        f.smooth = False
    me = bpy.data.meshes.new("plate")
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("plate", me)
    bpy.context.scene.collection.objects.link(obj)
    return paint(obj, color) if color else obj


class Surface:
    """Ray casts against an object (to place plates, fungi, cables on a body)."""

    def __init__(self, obj):
        bm = bmesh.new()
        tmp = obj.data.copy()
        tmp.transform(obj.matrix_world)
        bm.from_mesh(tmp)
        bpy.data.meshes.remove(tmp)
        self.tree = BVHTree.FromBMesh(bm)
        bm.free()

    def hit(self, origin, direction, dist=100.0):
        loc, nrm, _, _ = self.tree.ray_cast(Vector(origin), Vector(direction).normalized(), dist)
        return (loc, nrm) if loc is not None else (None, None)

    def down(self, x, y, z_from=50.0):
        return self.hit((x, y, z_from), (0, 0, -1))


def part(name, objs, pivot):
    obj = lib.join(objs, name, tuple(pivot))
    obj.location = Vector(pivot)
    return obj


def parent(child, par):
    child.parent = par
    child.matrix_parent_inverse = par.matrix_world.inverted()


def tri_count(objs):
    return sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)


def finish(parts, ao_distance):
    """AO over all parts in their rest pose (each part occludes the others), multiplied into "Col";
    one material per look (opaque / translucent)."""
    ao = lib.compute_ao(parts, ao_distance, samples=24)
    for obj in parts:
        me = obj.data
        col = me.color_attributes["Col"]
        values = ao[obj.name]
        for loop in me.loops:
            k = AO_FLOOR + (1.0 - AO_FLOOR) * values[loop.vertex_index]
            r, g, b, glow = col.data[loop.index].color
            col.data[loop.index].color = (r * k, g * k, b * k, glow)
        me.color_attributes.active_color = col
        me.materials.clear()
        me.materials.append(lib.MATS["clear" if obj.name.endswith(CLEAR) else "creature"])


# --- drifter --------------------------------------------------------------------------------------

def drifter():
    """Parts: Bell_Clear (translucent gas bladder), Core (glowing organs, eyes), Fin0/Fin1 (side
    flippers, pivot at the body), Tail (fluke), Tendril<i> (feeding tendrils under the belly) each with
    a child Tendril<i>_Tip. Hover 1.4: the ground is at z = -1.4."""
    stations = [(-0.78, 0.07, 0.06, 0.02), (-0.66, 0.24, 0.2, 0.04), (-0.44, 0.42, 0.36, 0.07),
                (-0.18, 0.52, 0.45, 0.08), (0.1, 0.54, 0.47, 0.08), (0.32, 0.49, 0.42, 0.06),
                (0.52, 0.37, 0.32, 0.02), (0.66, 0.22, 0.2, -0.03), (0.76, 0.05, 0.05, -0.05)]

    def bell_col(co, n):
        canal = pow(0.5 + 0.5 * math.sin(co.y * 17.0 + math.sin(co.x * 6.0)), 8)
        c = lerp3((0.62, 0.45, 1.0), (1.0, 0.62, 0.88), 0.5 + 0.6 * n.z)
        return (*lerp3(c, (1.0, 0.85, 0.97), canal * 0.6), 0.3 + 0.6 * canal)
    bell = loft([(0, s[0], s[3]) for s in stations], [s[1] for s in stations], [s[2] for s in stations],
                segs=22, bump=0.015, bump_scale=4.0, color=bell_col)
    bell = part("Bell" + CLEAR, [bell], (0, 0, 0))

    core = [ell((0, -0.14, 0.1), (0.25, 0.34, 0.22), 12, 7, solid((1.0, 0.5, 0.82), 0.9)),
            ell((0, 0.28, 0.06), (0.17, 0.2, 0.16), 10, 6, solid((0.7, 0.5, 1.0), 0.85)),
            loft([(0, -0.66, 0.22), (0, -0.2, 0.34), (0, 0.2, 0.33), (0, 0.6, 0.14)],
                 [0.035, 0.045, 0.045, 0.025], [0.035, 0.045, 0.045, 0.025], 6, color=solid((0.3, 0.12, 0.4), 0.2))]
    for s in (-1, 1):
        core.append(ell((s * 0.15, 0.66, 0.03), (0.05, 0.05, 0.05), 8, 5, solid((0.08, 0.03, 0.12), 0.1)))
        core.append(ell((s * 0.16, 0.695, 0.05), (0.015, 0.015, 0.015), 6, 4, solid((1.0, 0.9, 1.0), 1.0)))
    core = part("Core", core, (0, 0, 0))

    fin_col = lambda co, n: (*lerp3((0.95, 0.6, 0.9), (0.7, 0.5, 1.0), abs(co.x) - 0.4), 0.25 + abs(co.x) * 0.5)  # noqa
    fins = []
    for i, s in enumerate((-1, 1)):
        piv = (s * 0.44, 0.15, -0.08)
        f = loft([(s * 0.38, 0.15, -0.08), (s * 0.6, 0.12, -0.11), (s * 0.8, 0.05, -0.14), (s * 0.96, -0.04, -0.16)],
                 [0.14, 0.2, 0.15, 0.03], [0.035, 0.03, 0.02, 0.01], 8, color=fin_col)
        fins.append(part("Fin%d" % i, [f], piv))
    tail_col = lambda co, n: (*lerp3((1.0, 0.6, 0.88), (0.65, 0.45, 1.0), -co.y - 0.7), 0.3 + 0.7 * smooth(0.95, 1.15, -co.y))  # noqa
    tail = part("Tail", [
        loft([(0, -0.68, 0.03), (0, -0.92, 0.02), (0, -1.02, 0.02)], [0.07, 0.055, 0.045], [0.06, 0.035, 0.03], 8,
             color=tail_col),
        ell((0, -1.1, 0.02), (0.4, 0.15, 0.03), 14, 5, tail_col)], (0, -0.72, 0.03))

    tendrils = []
    count = 6
    for i in range(count):
        a = i / count * math.tau + 0.3
        piv = Vector((math.cos(a) * 0.2, math.sin(a) * 0.28 - 0.05, -0.34))
        trail = Vector((0, -0.06, 0))
        upper_pts = [piv + Vector((0, 0, -0.24 * k)) + trail * k for k in range(4)]
        upper = loft(upper_pts, [0.04, 0.034, 0.03, 0.025], [0.016] * 4, 6, up=(0, 1, 0),
                     color=lambda co, n: (*lerp3((1.0, 0.7, 0.95), (0.85, 0.6, 1.0), -co.z - 0.3), 0.4))
        tip_piv = upper_pts[-1]
        tip_pts = [tip_piv + Vector((0, 0, -0.16 * k)) + trail * 0.5 * k for k in range(4)]
        tip_obj = loft(tip_pts, [0.026, 0.02, 0.014, 0.004], [0.012] * 4, 6, up=(0, 1, 0), tip=True,
                       color=lambda co, n: (1.0, 0.75, 1.0, 0.5 + 0.5 * (0.5 + 0.5 * math.sin(co.z * 40.0))))
        up_obj = part("Tendril%d" % i, [upper], piv)
        tip_part = part("Tendril%d_Tip" % i, [tip_obj], tip_piv)
        tendrils += [up_obj, tip_part]
    parts = [bell, core, *fins, tail, *tendrils]
    finish(parts, 0.3)
    for i in range(count):
        parent(bpy.data.objects["Tendril%d_Tip" % i], bpy.data.objects["Tendril%d" % i])
    return parts


# --- wreck crawler --------------------------------------------------------------------------------

CHITIN = (0.34, 0.16, 0.1)
CHITIN_PALE = (0.55, 0.38, 0.28)
METAL = (0.46, 0.49, 0.54)
RUST = (0.62, 0.3, 0.12)
HEAT = (1.0, 0.48, 0.12)


def chitin(co, n):
    m = 0.5 + 0.5 * noise.noise(co * 6.0)
    c = lerp3(CHITIN_PALE, CHITIN, 0.5 + 0.6 * n.z)
    return (*lerp3(c, (0.22, 0.1, 0.07), m * 0.5), 0.0)


def scrap(co, n):
    rust = smooth(0.1, 0.5, noise.noise(co * 9.0))
    return (*lerp3(METAL, RUST, rust), 0.0)


def wreck_crawler():
    """Parts: Body (carapace with fused scrap plates, cables and heat vents), Claw0/Claw1 (pivot at the
    shoulder) each with a child Claw<i>_Pincer (the moving finger), Leg0..5 (pivot at the hip) each with
    a child Leg<i>_Lower (pivot at the knee). Hover 0.4: the ground is at z = -0.4."""
    ground = -0.4
    st = [(-0.66, 0.2, 0.12, 0.02), (-0.52, 0.52, 0.3, 0.07), (-0.25, 0.68, 0.38, 0.1), (0.05, 0.7, 0.38, 0.1),
          (0.3, 0.63, 0.34, 0.08), (0.48, 0.45, 0.24, 0.04), (0.6, 0.15, 0.09, 0.0)]

    def shell_col(co, n):
        c = chitin(co, n)
        crack = smooth(0.42, 0.55, abs(noise.noise(co * 4.0 + Vector((3, 1, 0)))))
        heat = smooth(0.25, -0.35, co.y) * smooth(0.0, 0.25, co.z) * (1.0 - crack)
        return (*lerp3(c[:3], HEAT, heat), heat)
    body = loft([(0, s[0], s[3]) for s in st], [s[1] for s in st], [s[2] for s in st], 24, bump=0.03,
                bump_scale=5.0, color=shell_col)
    surf = Surface(body)
    pieces = [body]
    random.seed(7)
    for x, y, sx, sy, yaw in [(0.25, 0.15, 0.32, 0.22, 0.4), (-0.3, 0.0, 0.3, 0.26, -0.3), (0.05, -0.2, 0.36, 0.2, 0.1),
                              (-0.15, 0.3, 0.22, 0.18, 0.8), (0.38, -0.25, 0.2, 0.24, -0.6), (-0.42, -0.3, 0.18, 0.2, 0.3)]:
        loc, nrm = surf.down(x, y)
        if loc is not None:
            pieces.append(plate(loc - nrm * 0.005, (sx * 0.85, sy * 0.85, 0.035), nrm, yaw, scrap))
            for b in range(2):
                bolt = loc + nrm * 0.03 + Vector((sx * 0.35 * (1 if b else -1), 0, 0))
                pieces.append(ell(bolt, (0.018, 0.018, 0.012), 6, 3, solid((0.25, 0.25, 0.27))))
    # Cables over the shell, some biting into it.
    for y0, sag, col in [(0.12, 0.05, (0.07, 0.07, 0.08)), (-0.08, 0.07, (0.1, 0.08, 0.06)), (-0.32, 0.04, (0.08, 0.08, 0.1))]:
        pts = []
        for k in range(9):
            x = -0.62 + 1.24 * k / 8
            loc, nrm = surf.down(x, y0 + 0.05 * math.sin(k))
            if loc is not None:
                pts.append(loc + nrm * (0.025 + sag * math.sin(math.pi * k / 8) * 0.3))
        if len(pts) > 2:
            pieces.append(loft(pts, [0.022] * len(pts), [0.022] * len(pts), 6, color=solid(col)))
    # Heat vents: metal collars with a glowing core, on the hot rear.
    for x, y in [(0.2, -0.38), (-0.18, -0.42), (0.0, -0.5)]:
        loc, nrm = surf.down(x, y)
        if loc is None:
            continue
        rot = nrm.to_track_quat("Z", "Y").to_matrix()
        prof = [(0.0, 0.08), (0.065, 0.09), (0.085, 0.13), (0.11, 0.13), (0.115, -0.05)]
        vent = lathe(prof, 12, (0, 0, 0), color=lambda co, n: (*(HEAT if co.length < 0.07 else METAL),
                                                                 1.0 if co.length < 0.07 else 0.0))
        vent.data.transform(rot.to_4x4())
        vent.location = loc
        pieces.append(vent)
    # Eye stalks with teal beads (the planet's nerve colour) and mandibles.
    for s in (-1, 1):
        pieces.append(loft([(s * 0.12, 0.47, 0.15), (s * 0.15, 0.55, 0.32), (s * 0.17, 0.58, 0.4)],
                           [0.03, 0.024, 0.02], [0.03, 0.024, 0.02], 6, color=chitin))
        pieces.append(ell((s * 0.17, 0.59, 0.42), (0.045, 0.045, 0.045), 8, 5, solid((0.35, 1.0, 0.85), 1.0)))
        pieces.append(loft([(s * 0.08, 0.5, -0.05), (s * 0.06, 0.62, -0.1), (s * 0.02, 0.68, -0.14)],
                           [0.03, 0.022, 0.01], [0.03, 0.022, 0.01], 5, tip=True, color=solid(CHITIN_PALE)))
    body = part("Body", pieces, (0, 0, 0))

    claws = []
    for i, s in enumerate((-1, 1)):
        sh = Vector((s * 0.45, 0.45, -0.02))
        arm = [loft([sh, sh + Vector((s * 0.18, 0.16, 0.06)), sh + Vector((s * 0.22, 0.38, 0.08))],
                    [0.085, 0.08, 0.07], [0.075, 0.07, 0.06], 8, color=chitin)]
        palm_c = sh + Vector((s * 0.24, 0.56, 0.08))
        arm.append(ell(palm_c, (0.12, 0.19, 0.09), 12, 7, chitin, bump=0.01))
        arm.append(plate(palm_c + Vector((0, 0, 0.085)), (0.14, 0.18, 0.025), (s * 0.3, 0, 1), 0.2, scrap))
        arm.append(loft([palm_c + Vector((s * 0.04, 0.16, -0.03)), palm_c + Vector((s * 0.03, 0.3, -0.04)),
                         palm_c + Vector((-s * 0.02, 0.4, -0.03))], [0.05, 0.035, 0.005], [0.04, 0.03, 0.005],
                        6, tip=True, color=solid(CHITIN_PALE)))
        claw = part("Claw%d" % i, arm, sh)
        jaw = palm_c + Vector((-s * 0.06, 0.14, 0.04))
        finger = loft([jaw, jaw + Vector((-s * 0.01, 0.14, 0.02)), jaw + Vector((s * 0.03, 0.26, -0.01))],
                      [0.045, 0.032, 0.005], [0.035, 0.028, 0.005], 6, tip=True, color=solid((0.42, 0.24, 0.16)))
        pincer = part("Claw%d_Pincer" % i, [finger], jaw)
        claws.append((claw, pincer))

    legs = []
    idx = 0
    for s in (-1, 1):
        for k, y in enumerate((0.2, -0.08, -0.36)):
            hip = Vector((s * 0.55, y, -0.04))
            spread = (0.12, 0.0, -0.14)[k]
            knee = Vector((s * 0.82, y + spread, 0.1))
            foot = Vector((s * 0.95, y + spread * 1.5, ground))
            up_obj = loft([hip, (hip + knee) * 0.5 + Vector((0, 0, 0.04)), knee], [0.09, 0.085, 0.07],
                          [0.085, 0.075, 0.065], 8, color=chitin)
            pieces_l = [up_obj]
            if k == 1:  # a scrap sleeve welded onto one leg on each side
                pieces_l.append(loft([hip * 0.3 + knee * 0.7 + Vector((0, 0, 0.02)), knee * 0.95 + hip * 0.05],
                                     [0.1, 0.095], [0.095, 0.09], 8, color=scrap))
            low = loft([knee, knee + (foot - knee) * 0.45 + Vector((s * 0.04, 0, 0.03)), foot],
                       [0.07, 0.055, 0.01], [0.065, 0.05, 0.01], 8, tip=True,
                       color=lambda co, n: (*lerp3(CHITIN, CHITIN_PALE, smooth(0.0, -0.35, co.z)), 0.0))
            upper = part("Leg%d" % idx, pieces_l, hip)
            lower = part("Leg%d_Lower" % idx, [low], knee)
            legs.append((upper, lower))
            idx += 1
    parts = [body] + [p for c in claws for p in c] + [p for l in legs for p in l]
    finish(parts, 0.35)
    for claw, pincer in claws:
        parent(pincer, claw)
        parent(claw, body)
    for upper, lower in legs:
        parent(lower, upper)
    return parts


# --- lantern grazer -------------------------------------------------------------------------------

GRAZER_BACK = (0.36, 0.58, 0.52)
GRAZER_BELLY = (0.9, 0.86, 0.7)
GRAZER_LEG = (0.34, 0.47, 0.44)
BULB = (1.0, 0.82, 0.38)


def lantern_grazer():
    """Parts: Body, Head (pivot at the neck) with a child Stalk (the lure stalk and bulb, pivot at its
    base), Leg0..5 (pivot at the hip). Hover 0.45: the ground is at z = -0.45."""
    ground = -0.45

    def hide(co, n):
        stripe = pow(0.5 + 0.5 * math.sin(co.y * 26.0), 6) * smooth(0.0, 0.6, n.z)
        c = lerp3(GRAZER_BELLY, GRAZER_BACK, smooth(-0.35, 0.3, n.z))
        c = lerp3(c, (0.2, 0.34, 0.32), stripe * 0.7)
        spot = smooth(0.35, 0.5, noise.noise(co * 14.0)) * smooth(0.5, 0.1, abs(n.z)) * (1.0 if abs(co.x) > 0.15 else 0.0)
        return (*lerp3(c, BULB, spot), spot * 0.35)
    st = [(-0.38, 0.04, 0.04, 0.03), (-0.32, 0.17, 0.16, 0.04), (-0.17, 0.26, 0.23, 0.05), (0.02, 0.27, 0.24, 0.05),
          (0.18, 0.22, 0.2, 0.06), (0.28, 0.12, 0.12, 0.08)]
    pieces = [loft([(0, s[0], s[3]) for s in st], [s[1] for s in st], [s[2] for s in st], 16, bump=0.012,
                   bump_scale=8.0, color=hide)]
    pieces.append(loft([(0, -0.34, 0.1), (0, -0.44, 0.2), (0, -0.48, 0.3)], [0.05, 0.035, 0.005],
                       [0.05, 0.035, 0.005], 6, tip=True,
                       color=lambda co, n: (*lerp3(GRAZER_BACK, GRAZER_BELLY, co.z * 3.0), 0.0)))
    body = part("Body", pieces, (0, 0, 0))

    neck = Vector((0, 0.28, 0.1))
    head = [ell((0, 0.4, 0.13), (0.15, 0.16, 0.13), 14, 8, hide),
            ell((0, 0.53, 0.08), (0.085, 0.08, 0.065), 10, 6, solid(GRAZER_BELLY))]
    for s in (-1, 1):
        head.append(ell((s * 0.1, 0.49, 0.17), (0.048, 0.042, 0.05), 10, 6, solid((0.03, 0.03, 0.05))))
        head.append(ell((s * 0.112, 0.522, 0.19), (0.012, 0.012, 0.012), 6, 4, solid((1.0, 1.0, 0.95), 0.6)))
        ear = ell((s * 0.17, 0.33, 0.24), (0.035, 0.07, 0.11), 8, 5,
                  lambda co, n: (*lerp3(GRAZER_BACK, (0.95, 0.7, 0.6), smooth(0.2, 0.32, co.z)), 0.0))
        ear.rotation_euler = (0.0, s * 0.6, 0.0)
        bpy.context.view_layer.update()
        head.append(ear)
    head = part("Head", head, neck)

    base = Vector((0, 0.38, 0.24))
    stalk_pts = [base, base + Vector((0, 0.03, 0.13)), base + Vector((0, 0.13, 0.2)), base + Vector((0, 0.25, 0.17)),
                 base + Vector((0, 0.3, 0.1))]
    stalk = [loft(stalk_pts, [0.022, 0.018, 0.015, 0.013, 0.012], [0.022, 0.018, 0.015, 0.013, 0.012], 6,
                  color=solid((0.42, 0.52, 0.42)))]
    bulb_c = stalk_pts[-1] + Vector((0, 0.01, -0.06))

    def bulb_col(co, n):
        vein = pow(abs(math.sin(math.atan2(co.y - bulb_c.y, co.x) * 3.0)), 12)
        return (*lerp3(BULB, (0.85, 0.45, 0.15), vein * 0.6), 1.0 - 0.4 * vein)
    stalk.append(ell(bulb_c, (0.075, 0.075, 0.09), 12, 8, bulb_col))
    for s in (-1, 1):
        stalk.append(loft([bulb_c + Vector((0, 0, 0.07)), bulb_c + Vector((s * 0.06, 0, 0.12)),
                           bulb_c + Vector((s * 0.1, -0.02, 0.1))], [0.02, 0.012, 0.002], [0.006] * 3, 5, tip=True,
                          color=solid((0.38, 0.6, 0.4))))
    stalk = part("Stalk", stalk, base)

    legs = []
    idx = 0
    for s in (-1, 1):
        for y in (0.15, -0.02, -0.19):
            hip = Vector((s * 0.17, y, -0.1))
            knee = Vector((s * 0.26, y + 0.02, -0.2))
            foot = Vector((s * 0.25, y + 0.04, ground + 0.02))
            leg = [loft([hip, knee, foot], [0.05, 0.034, 0.024], [0.05, 0.034, 0.024], 7, color=solid(GRAZER_LEG)),
                   ell(foot + Vector((0, 0.015, 0)), (0.03, 0.04, 0.018), 6, 4, solid((0.55, 0.6, 0.5)))]
            legs.append(part("Leg%d" % idx, leg, hip))
            idx += 1
    parts = [body, head, stalk, *legs]
    finish(parts, 0.15)
    parent(stalk, head)
    return parts


# --- spire mantis ---------------------------------------------------------------------------------

STONE_LO = (0.55, 0.3, 0.16)
STONE_HI = (0.85, 0.6, 0.38)
BONE = (0.88, 0.84, 0.74)


def strata(co, n):
    """The badlands rock spire's banded sandstone (tools/blender/flora.py rock_spire), scaled for the mantis."""
    band = 0.5 + 0.5 * math.sin(co.z * 2.6 / 0.58 + math.sin(co.x * 0.7 / 0.38) * 0.6)
    return (*lerp3(STONE_LO, STONE_HI, band), 0.0)


def limb_col(co, n):
    """Stone on the outside, pale bone where it faces down/inward (shows when it unfolds)."""
    c = strata(co, n)[:3]
    return (*lerp3(c, BONE, smooth(0.1, -0.6, n.y + n.z * 0.5)), 0.0)


def spire_mantis():
    """Parts: Body (the folded body: the badlands rock spire, pivot on the ground), with children
    Head (pivot at the spire top), Arm0/Arm1 (shoulders; the upper arm hangs straight down at rest)
    each with a child Arm<i>_Blade (elbow pivot; the scythe points straight up at rest, like
    MantisShape's procedural blades), Leg0..3 (hips); and Rubble (loose rocks, not animated).
    Hover 1.6: the ground is at z = -1.6."""
    ground = -1.6
    bpy.ops.import_scene.gltf(filepath=ROCK_SPIRE)
    imported = list(bpy.context.selected_objects)
    spire = bpy.data.objects.get("V2")
    for o in imported:
        if o is not spire:
            bpy.data.objects.remove(o, do_unlink=True)
    spire.parent = None
    bpy.context.view_layer.objects.active = spire
    spire.select_set(True)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    attr = spire.data.color_attributes[0]
    attr.name = "Col"
    if attr.data_type != "FLOAT_COLOR" or attr.domain != "CORNER":
        bpy.ops.geometry.color_attribute_convert(domain="CORNER", data_type="FLOAT_COLOR")
    spire.data.materials.clear()
    from flora import decimate
    decimate(spire, 2400)
    from mathutils import Matrix
    spire.data.transform(Matrix.Diagonal((0.38, 0.38, 0.58, 1.0)))
    spire.data.transform(Matrix.Translation((0, 0, ground)))
    spire.data.update()
    surf = Surface(spire)
    top_z = max(v.co.z for v in spire.data.vertices)
    top_xy = Vector((0, 0))
    n_top = 0
    for v in spire.data.vertices:
        if v.co.z > top_z - 0.15:
            top_xy += v.co.xy
            n_top += 1
    top_xy /= max(1, n_top)
    body = part("Body", [spire], (0, 0, ground))

    neck = Vector((top_xy.x, top_xy.y, top_z - 0.08))
    head = [ell(neck + Vector((0, 0.1, 0.08)), (0.21, 0.16, 0.14), 12, 7, limb_col, bump=0.012),
            loft([neck + Vector((0, 0.2, 0.05)), neck + Vector((0, 0.32, -0.04)), neck + Vector((0, 0.36, -0.12))],
                 [0.075, 0.05, 0.005], [0.06, 0.04, 0.005], 6, tip=True, color=limb_col)]
    for s in (-1, 1):
        # Dull stone-red while it hides; MantisShape lights them up as it unfolds.
        head.append(ell(neck + Vector((s * 0.16, 0.16, 0.13)), (0.065, 0.065, 0.07), 8, 5, solid((0.66, 0.3, 0.2), 1.0)))
        head.append(loft([neck + Vector((s * 0.05, 0.12, 0.15)), neck + Vector((s * 0.12, 0.05, 0.4)),
                          neck + Vector((s * 0.2, -0.12, 0.55))], [0.012, 0.008, 0.002], [0.012, 0.008, 0.002],
                         4, tip=True, color=solid(STONE_LO)))
    head = part("Head", head, neck)

    arms = []
    upper_len = 0.95
    blade_len = 1.0
    for i, s in enumerate((-1, 1)):
        sh_z = top_z - 0.4
        loc, _ = surf.hit((s * 0.16, 3.0, sh_z), (0, -1, 0))
        front = loc.y if loc is not None else 0.2
        sh = Vector((s * 0.18, front + 0.07, sh_z))
        upper = loft([sh, sh + Vector((0, 0.02, -upper_len * 0.5)), sh + Vector((0, 0.0, -upper_len))],
                     [0.085, 0.075, 0.06], [0.08, 0.07, 0.06], 8, bump=0.01, color=limb_col)
        for k in range(3):  # spines along the upper arm
            p = sh + Vector((0, 0.06, -upper_len * (0.3 + 0.25 * k)))
            upper = lib.join([upper, loft([p, p + Vector((0, 0.08, 0.04))], [0.02, 0.001], [0.02, 0.001], 4, tip=True,
                                          color=solid(BONE))], "arm", tuple(sh))
        elbow = sh + Vector((0, 0, -upper_len))
        pts, rw = [], []
        for k in range(7):
            t = k / 6
            pts.append(elbow + Vector((0, 0.03 + 0.1 * math.sin(math.pi * t * 0.9) + 0.12 * t * t, blade_len * t)))
            rw.append(0.11 * (1.0 - t) ** 0.7 + 0.006)

        def blade_col(co, n, _e=elbow):
            # Stone where it lies against the spire, a pale bone cutting edge.
            edge = smooth(0.4, 0.9, n.y)
            return (*lerp3(strata(co, n)[:3], BONE, edge), 0.0)
        blade = [loft(pts, [0.022] * 7, rw, 6, up=(0, 1, 0), tip=False, color=blade_col)]
        for k in range(1, 6):
            p = pts[k] + Vector((0, rw[k] * 0.9, 0))
            blade.append(loft([p, p + Vector((0, 0.05, -0.04))], [0.008, 0.001], [0.008, 0.001], 4, tip=True,
                              color=solid((0.24, 0.16, 0.14))))
        arm = part("Arm%d" % i, [upper], sh)
        bl = part("Arm%d_Blade" % i, blade, elbow)
        arms.append((arm, bl))

    legs = []
    for i, (x, y) in enumerate([(0.25, 0.25), (-0.25, 0.25), (0.25, -0.25), (-0.25, -0.25)]):
        hip = Vector((x, y, ground + 0.5))
        sx = 1 if x > 0 else -1
        leg = loft([hip + Vector((0, 0, 0.5)), hip + Vector((sx * 0.06, 0, 0.1)), hip + Vector((sx * 0.1, 0, -0.35)),
                    hip + Vector((sx * 0.06, 0, -0.78))], [0.065, 0.058, 0.045, 0.015], [0.065, 0.058, 0.045, 0.015],
                   6, color=limb_col)
        legs.append(part("Leg%d" % i, [leg], hip))

    rubble = []
    for k in range(4):
        a = k * 2.1 + 0.4
        r = 0.6 + 0.12 * k
        c = Vector((math.cos(a) * r, math.sin(a) * r, ground + 0.05))
        size = 0.18 + 0.05 * k
        rubble.append(ell(c, (size, size * 0.8, size * 0.6), 7, 5, strata, bump=size * 0.3, bump_scale=6.0))
    rubble = part("Rubble", rubble, (0, 0, ground))
    parts = [body, head, *[p for a in arms for p in a], *legs, rubble]
    finish(parts, 0.4)
    parent(head, body)
    for arm, bl in arms:
        parent(bl, arm)
        parent(arm, body)
    for leg in legs:
        parent(leg, body)
    return parts


# --- burrow maw -----------------------------------------------------------------------------------

SAND = (0.62, 0.5, 0.37)
MAW_HIDE = (0.36, 0.24, 0.22)
GUMS = (0.62, 0.16, 0.2)
TOOTH = (0.93, 0.88, 0.74)
NERVE = (0.4, 1.0, 0.85)


def burrow_maw():
    """Parts: Mound (the sand ring over its burrow), Feeler0..8 (pivot at the base; each keeps a yaw
    so its local +X points away from the centre), Tube (the body, pivot at the mouth's rim centre, the
    rest hangs below) with a child Teeth (rings of teeth, pivot at the rim centre). Hover 0: the
    ground is at z = 0."""
    def sand(co, n):
        m = 0.5 + 0.5 * noise.noise(co * 3.0)
        a = math.atan2(co.y, co.x)
        crack = pow(abs(math.sin(a * 4.5 + noise.noise(co * 2.0) * 2.0)), 40) * smooth(1.4, 0.9, co.xy.length)
        c = lerp3(SAND, (0.48, 0.38, 0.28), m)
        return (*lerp3(c, (0.2, 0.3, 0.28), crack), crack * 0.5)
    mound = [lathe([(1.75, -0.1), (1.45, 0.02), (1.2, 0.16), (1.05, 0.16), (0.9, 0.05), (0.6, -0.08), (0.0, -0.12)],
                   28, color=sand, bump=0.05, bump_scale=2.5)]
    for k in range(5):
        a = k * 1.3 + 0.2
        c = Vector((math.cos(a) * 1.5, math.sin(a) * 1.5, 0.0))
        mound_r = 0.08 + 0.04 * (k % 3)
        pebble = ell(c, (mound_r, mound_r * 0.8, mound_r * 0.6), 6, 4, solid((0.5, 0.42, 0.33)), bump=0.02)
        mound.append(pebble)
    mound = part("Mound", mound, (0, 0, 0))

    feelers = []
    count = 9
    for i in range(count):
        a = i / count * math.tau + 0.2
        length = 0.6 + 0.12 * math.sin(i * 2.3)
        pts = [Vector((0.012 * k * k, 0, length * k / 5)) for k in range(6)]
        f = loft(pts, [0.035 * (1 - k / 6) + 0.006 for k in range(6)], [0.035 * (1 - k / 6) + 0.006 for k in range(6)],
                 6, up=(1, 0, 0),
                 color=lambda co, n, L=length: (*lerp3((0.85, 0.62, 0.55), (0.55, 0.3, 0.3),
                                                       pow(0.5 + 0.5 * math.sin(co.z * 40.0), 4)),
                                                smooth(L * 0.75, L, co.z) * 0.9))
        tipb = ell(pts[-1], (0.022, 0.022, 0.03), 6, 4, solid((0.8, 1.0, 0.92), 1.0))
        obj = part("Feeler%d" % i, [f, tipb], (0, 0, 0))
        obj.location = (math.cos(a) * 1.08, math.sin(a) * 1.08, 0.12)
        obj.rotation_euler = (0, 0, a)
        feelers.append(obj)

    prof = []
    for k in range(17):
        z = -3.0 + k * 0.18
        ridge = pow(0.5 + 0.5 * math.cos(z * math.tau / 0.7), 4)
        prof.append((0.98 + 0.07 * ridge, z))
    lip = [(1.04, -0.05), (1.07, 0.04), (1.0, 0.13), (0.9, 0.16), (0.8, 0.1)]
    inner = [(0.76, -0.05), (0.7, -0.3), (0.58, -0.6), (0.42, -0.92), (0.22, -1.18), (0.0, -1.3)]
    full = prof + lip + inner
    rim_i = len(prof)

    def tube_col(co, n):
        r = co.xy.length
        if co.z < -0.08 and r > 0.95 and n.z < 0.9:   # outer hide with paler ridges
            ridge = pow(0.5 + 0.5 * math.cos(co.z * math.tau / 0.7), 4)
            return (*lerp3(MAW_HIDE, (0.58, 0.42, 0.34), ridge), 0.0)
        if r > 0.79 and co.z > -0.08:
            return (*GUMS, 0.15)
        deep = smooth(-0.3, -1.2, co.z)
        fold = pow(0.5 + 0.5 * math.sin(math.atan2(co.y, co.x) * 14.0), 3)
        return (*lerp3(lerp3((0.42, 0.07, 0.1), (0.25, 0.03, 0.05), fold), (1.0, 0.38, 0.2), deep), deep * 0.9)
    tube = lathe(full, 26, color=tube_col, bump=0.02, bump_scale=3.0)
    assert rim_i > 0
    tube = part("Tube", [tube], (0, 0, 0))

    teeth = []
    for row, (n_t, r0, z0, r1, z1, rad) in enumerate([(18, 0.84, 0.1, 0.6, 0.36, 0.085), (14, 0.68, -0.2, 0.44, 0.02, 0.07),
                                                     (10, 0.52, -0.55, 0.3, -0.36, 0.055)]):
        for k in range(n_t):
            a = (k + 0.5 * row) / n_t * math.tau
            d = Vector((math.cos(a), math.sin(a), 0))
            b = d * r0 + Vector((0, 0, z0))
            t = d * r1 + Vector((0, 0, z1))
            mid = (b + t) * 0.5 + Vector((0, 0, 0.04)) + d * 0.02
            teeth.append(loft([b, mid, t], [rad, rad * 0.55, 0.0], [rad, rad * 0.55, 0.0], 5, tip=True,
                              color=lambda co, n, _b=b: (*lerp3((0.7, 0.55, 0.45), TOOTH, smooth(0.0, 0.12, (co - _b).length)), 0.0)))
    teeth = part("Teeth", teeth, (0, 0, 0))
    parts = [mound, *feelers, tube, teeth]
    finish(parts, 0.4)
    parent(teeth, tube)
    return parts


# --- moss leviathan -------------------------------------------------------------------------------

LEV_HIDE = (0.34, 0.36, 0.33)
LEV_BELLY = (0.5, 0.49, 0.46)
MOSS = (0.24, 0.42, 0.2)
MOSS_TIP = (0.45, 0.55, 0.25)
FUNGUS = (0.78, 0.36, 1.0)
FUNGUS_STEM = (0.78, 0.72, 0.84)


def lev_hide(co, n):
    wr = pow(abs(noise.noise(co * Vector((0.9, 0.5, 1.6)))), 0.5)
    c = lerp3(LEV_BELLY, LEV_HIDE, smooth(-0.6, 0.2, n.z))
    c = lerp3(c, (0.17, 0.18, 0.18), 1.0 - wr)
    moss = smooth(0.25, 0.6, n.z + 0.15 * noise.noise(co * 0.8))
    return (*lerp3(c, lerp3(MOSS, MOSS_TIP, 0.5 + 0.5 * noise.noise(co * 2.0)), moss), 0.0)


def moss_leviathan():
    """Parts: Body (hide, mossy back, the fungus forest, hanging moss) with a child Head (pivot at
    the neck) which has children Tendril0..5 (pivot at their top); Leg0..3 (pivot at the hip; front
    legs first). Hover 7: the ground is at z = -7."""
    ground = -7.0
    st = [(-6.3, 0.4, 0.3, 0.6), (-5.6, 1.9, 1.4, 0.4), (-4.6, 2.9, 2.0, 0.2), (-3.2, 3.5, 2.3, 0.1),
          (-1.6, 3.7, 2.4, 0.05), (0.0, 3.75, 2.45, 0.0), (1.6, 3.65, 2.4, 0.0), (3.0, 3.4, 2.25, -0.05),
          (4.2, 2.95, 2.0, -0.15), (5.1, 2.3, 1.6, -0.3), (5.7, 1.5, 1.15, -0.5), (6.0, 0.7, 0.6, -0.7)]
    body = loft([(0, s[0], s[3]) for s in st], [s[1] for s in st], [s[2] for s in st], 40, bump=0.18,
                bump_scale=0.7)
    # Mossy back: the upper hide bulges in lumps.
    for v in body.data.vertices:
        if v.normal.z > 0.35:
            v.co += v.normal * 0.35 * (0.5 + 0.5 * noise.noise(v.co * 1.3)) * smooth(0.35, 0.8, v.normal.z)
    body.data.update()
    paint(body, lev_hide)
    surf = Surface(body)
    pieces = [body]
    random.seed(11)

    def back_point(u, v):
        loc, nrm = surf.down(u * 3.1, v * 5.2)
        return loc, nrm
    for k in range(14):  # moss clumps
        loc, nrm = back_point(random.uniform(-0.9, 0.9), random.uniform(-0.9, 0.9))
        if loc is None or nrm.z < 0.3:
            continue
        sz = random.uniform(0.5, 1.0)
        pieces.append(ell(loc, (sz, sz * 1.2, sz * 0.45), 10, 5,
                          lambda co, n: (*lerp3(MOSS, MOSS_TIP, 0.5 + 0.6 * noise.noise(co * 3.0)), 0.0),
                          bump=0.15, bump_scale=2.0))
    placed = 0
    tries = 0
    while placed < 30 and tries < 200:
        tries += 1
        loc, nrm = back_point(random.uniform(-0.85, 0.85), random.uniform(-0.85, 0.8))
        if loc is None or nrm.z < 0.45:
            continue
        h = random.uniform(0.6, 2.4)
        cap_r = random.uniform(0.35, 1.0) * (0.6 + 0.25 * h)
        lean = Vector((random.uniform(-0.25, 0.25), random.uniform(-0.25, 0.25), 1.0))
        top = loc + lean.normalized() * h
        pieces.append(loft([loc - Vector((0, 0, 0.2)), (loc + top) * 0.5 + Vector((0.05, 0, 0)), top],
                           [0.12 + 0.03 * h, 0.09 + 0.02 * h, 0.08 + 0.02 * h],
                           [0.12 + 0.03 * h, 0.09 + 0.02 * h, 0.08 + 0.02 * h], 6, color=solid(FUNGUS_STEM, 0.15)))

        def cap_col(co, n, _t=top, _r=cap_r):
            if n.z < -0.2:
                return (0.85, 0.7, 1.0, 0.55)
            spot = smooth(0.3, 0.45, noise.noise((co - _t) * (6.0 / _r)))
            edge = smooth(_r * 0.6, _r, (co - _t).xy.length)
            c = lerp3(FUNGUS, (0.55, 0.2, 0.75), 1.0 - edge)
            return (*lerp3(c, (0.9, 0.75, 1.0), spot), 0.6 + 0.4 * max(spot, edge))
        prof = [(0.0, -0.1), (cap_r * 0.7, -0.16), (cap_r, -0.05), (cap_r * 0.85, cap_r * 0.25),
                (cap_r * 0.45, cap_r * 0.42), (0.0, cap_r * 0.47)]
        pieces.append(lathe(prof, 10, top, color=cap_col))
        placed += 1
    for k in range(12):  # hanging moss strands along the flanks
        side = 1 if k % 2 else -1
        y = -4.0 + k * 0.7
        loc, nrm = surf.hit((side * 10.0, y, -0.2), (-side, 0, 0))
        if loc is None:
            continue
        length = random.uniform(1.0, 2.2)
        pts = [loc + Vector((side * 0.05, 0, -length * t / 3 * (1 if t else 0))) for t in range(4)]
        pts[0] = loc + nrm * 0.05
        pieces.append(loft(pts, [0.09, 0.07, 0.05, 0.0], [0.03, 0.03, 0.02, 0.0], 4, up=(1, 0, 0), tip=True,
                           color=lambda co, n: (*lerp3(MOSS, (0.32, 0.36, 0.3), 0.6), 0.0)))
    body = part("Body", pieces, (0, 0, 0))

    neck = Vector((0, 5.4, -0.8))
    hst = [(5.0, 1.3, 1.0, -0.6), (5.8, 1.35, 1.05, -0.85), (6.6, 1.25, 0.95, -1.1), (7.3, 1.0, 0.72, -1.35),
           (7.8, 0.55, 0.4, -1.55)]
    head = [loft([(0, s[0], s[3]) for s in hst], [s[1] for s in hst], [s[2] for s in hst], 18, bump=0.06,
                 bump_scale=1.5, color=lev_hide)]
    for s in (-1, 1):
        head.append(ell((s * 0.95, 6.75, -0.85), (0.16, 0.16, 0.13), 8, 5, solid((0.9, 0.7, 1.0), 1.0)))
        head.append(loft([(s * 0.75, 7.35, -1.75), (s * 0.82, 7.6, -2.2), (s * 0.7, 7.75, -2.5)], [0.13, 0.08, 0.0],
                         [0.13, 0.08, 0.0], 6, tip=True, color=solid((0.8, 0.76, 0.66))))
    head.append(ell((0, 6.0, -0.15), (0.9, 0.8, 0.3), 10, 5,
                    lambda co, n: (*lerp3(MOSS, MOSS_TIP, 0.5 + 0.5 * noise.noise(co * 3.0)), 0.0), bump=0.08))
    head = part("Head", head, neck)
    tendrils = []
    for i in range(6):
        a = (i / 5 - 0.5) * 1.6
        top = Vector((math.sin(a) * 0.85, 7.0 + math.cos(a) * 0.35, -1.7))
        pts = [top + Vector((0, 0.04 * k, -0.42 * k)) for k in range(5)]
        t_obj = loft(pts, [0.09, 0.08, 0.06, 0.04, 0.0], [0.09, 0.08, 0.06, 0.04, 0.0], 6, up=(0, 1, 0), tip=True,
                     color=lambda co, n, _z=top.z: (*lerp3((0.35, 0.45, 0.3), (0.75, 0.45, 0.95), smooth(-0.8, -1.7, co.z - _z)),
                                                    smooth(-1.0, -1.7, co.z - _z) * 0.8))
        tendrils.append(part("Tendril%d" % i, [t_obj], top))

    legs = []
    for i, (x, y) in enumerate([(2.4, 3.4), (-2.4, 3.4), (2.4, -3.4), (-2.4, -3.4)]):
        hip = Vector((x, y, -1.3))
        knee_y = 0.25 if y > 0 else -0.25
        zs = [0.6, -0.4, -1.6, -2.7, -3.8, -4.7, -5.4, -5.6]
        rs = [1.0, 0.88, 0.74, 0.7, 0.78, 0.62, 0.66, 0.74]
        pts = [hip + Vector((0, knee_y * math.sin(math.pi * k / 7), zs[k])) for k in range(8)]
        leg = [loft(pts, rs, rs, 16, bump=0.08, bump_scale=1.2, color=lev_hide)]
        foot_c = Vector((x, y + knee_y * 0.2, ground))
        leg.append(lathe([(1.05, 0.0), (1.12, 0.25), (0.95, 0.65), (0.8, 0.8)], 16, foot_c,
                         color=lambda co, n: (*lerp3((0.2, 0.2, 0.2), LEV_HIDE, smooth(-7.0, -6.3, co.z)), 0.0)))
        for t in range(4):
            a = (t - 1.5) * 0.5 + (math.pi / 2 if y > 0 else -math.pi / 2)
            d = Vector((math.cos(a), math.sin(a), 0))
            leg.append(ell(foot_c + d * 1.0 + Vector((0, 0, 0.12)), (0.28, 0.28, 0.18), 6, 4,
                           solid((0.72, 0.68, 0.6))))
        legs.append(part("Leg%d" % i, leg, hip))
    parts = [body, head, *tendrils, *legs]
    finish(parts, 1.5)
    for t in tendrils:
        parent(t, head)
    parent(head, body)
    return parts


# --- build ----------------------------------------------------------------------------------------

TRELLIS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models", "creatures", "source")

KINDS = {
    "drifter": drifter, "wreck_crawler": wreck_crawler, "lantern_grazer": lantern_grazer,
    "spire_mantis": spire_mantis, "burrow_maw": burrow_maw, "moss_leviathan": moss_leviathan,
}


def build(name):
    lib.reset()
    lib.material("creature", "Creature", (1, 1, 1), rough=0.6)
    lib.material("clear", "CreatureClear", (1, 1, 1), rough=0.3, alpha=0.5)
    parts = KINDS[name]()
    tris = tri_count(parts)
    print("CREATURE %s triangles: %d (budget %d) parts: %s" % (name, tris, BUDGETS[name],
                                                                 ", ".join(sorted(p.name for p in parts))))
    if tris > BUDGETS[name]:
        raise RuntimeError("%s is over its triangle budget" % name)
    return parts


def main():
    a = lib.args()
    only = a.get("only", "")
    for name in KINDS:
        if only and name != only:
            continue
        # Kinds with a generated (TRELLIS) model are built by their own *_parts.py script; only
        # rebuild their placeholder when asked for by name.
        if not only and os.path.exists(os.path.join(TRELLIS_DIR, name + "_trellis.glb")):
            print("CREATURE %s skipped: it has a TRELLIS model (use --only %s to rebuild the placeholder)" % (name, name))
            continue
        build(name)
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))


if __name__ == "__main__":
    main()
