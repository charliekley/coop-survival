"""The Cradleback: the giant seen on the horizon (backlog 69). Original design, one mesh, about 8k triangles, drawn two-sided.

    blender -b -P tools/blender/cradleback.py -- --out assets/models/creatures/cradleback.glb [--renders /tmp/x]

What it is: a walking vault. A long arched spine carries an open cage of ribs you can see the sky through,
and every rib holds a row of empty cups the size of an escape pod. Black slabs like the monoliths stand
along the crest. Six stilt legs, a tail that feels the ground behind it, and a bell of a head that hangs
low as if listening to the soil. It reads as architecture until it moves.

Metres before HorizonGiantConfig.scale (236 m tall, 392 m long), +Y front, +Z up. The walk lives in cradleback.gdshader, driven
by the vertex colour: R = leg (1..6) / 8, G = 0 at the hip .. 1 at the foot (KNEE_G at the knee),
B = glow seam, A = sway (tail, neck, strands). HIPS / KNEES are repeated in the shader.
"""

import math
import os
import random
import sys

import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402

KNEE_G = 0.4
# side x, hip, knee, foot for the right-hand legs (front, middle, rear); mirrored for the left.
LEGS = [
    ((13, 52, 166), (45, 84, 158), (54, 62, 0)),
    ((15, 0, 176), (52, 10, 176), (60, -2, 0)),
    ((13, -54, 160), (45, -88, 152), (54, -70, 0)),
]
SPINE = [(-168, 84), (-140, 104), (-108, 132), (-72, 158), (-34, 178), (6, 186), (44, 178), (76, 163), (104, 154), (130, 140), (149, 113), (158, 84)]
SPINE_R = [(1.6, 1.6), (4.0, 3.8), (7.6, 7.0), (12.5, 10.0), (16.0, 11.5), (17.5, 12.5), (16.5, 12.5), (13.5, 11.5), (10.0, 9.5), (7.6, 7.6), (6.0, 6.0), (5.2, 5.2)]
KEEL = [(-82, 138), (-52, 120), (-10, 113), (32, 118), (66, 140)]
KEEL_R = [3.0, 6.6, 8.0, 7.0, 3.4]


class Builder:
    def __init__(self):
        self.verts, self.faces, self.cols, self.flat = [], [], [], []

    def add(self, verts, faces, cols, flat=False):
        base = len(self.verts)
        self.verts += [tuple(v) for v in verts]
        self.cols += cols
        for f in faces:
            self.faces.append(tuple(i + base for i in f))
            self.flat.append(flat)

    def tube(self, pts, radii, sides, col, caps=(True, True), up=Vector((0, 0, 1))):
        """Sweeps an ellipse (r or (r_side, r_up)) along pts; col(t, angle) -> RGBA."""
        pts = [Vector(p) for p in pts]
        verts, faces, cols = [], [], []
        n = len(pts)
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
            side = d.cross(up)
            side = side.normalized() if side.length > 1e-3 else Vector((1, 0, 0))
            top = side.cross(d).normalized()
            r = radii[i]
            rs, ru = r if isinstance(r, tuple) else (r, r)
            for k in range(sides):
                a = math.tau * k / sides
                verts.append(p + side * math.cos(a) * rs + top * math.sin(a) * ru)
                cols.append(col(i / (n - 1), a))
        for i in range(n - 1):
            for k in range(sides):
                a, b = i * sides + k, i * sides + (k + 1) % sides
                faces.append((a, a + sides, b + sides, b))
        if caps[0]:
            faces.append(tuple(range(sides)))
        if caps[1]:
            faces.append(tuple(reversed([(n - 1) * sides + k for k in range(sides)])))
        self.add(verts, faces, cols)


def smooth(pts, per):
    """Catmull-Rom through pts, `per` steps a span."""
    pts = [Vector(p) for p in pts]
    out = []
    for i in range(len(pts) - 1):
        a, b, c, d = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
        for k in range(per):
            t = k / per
            out.append(0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    out.append(pts[-1])
    return out


def sway_at(y):
    """Tail and neck swing, the vault does not."""
    if y < -72:
        return min(1.0, (-72 - y) / 96) * 0.9
    if y > 84:
        return min(1.0, (y - 84) / 74) * 0.7
    return 0.0


def spine_point(y):
    for a, b in zip(SPINE, SPINE[1:]):
        if a[0] <= y <= b[0]:
            t = (y - a[0]) / (b[0] - a[0])
            t = t * t * (3 - 2 * t) * 0.3 + t * 0.7
            return a[1] + (b[1] - a[1]) * t
    return SPINE[-1][1]


def cup(b, at, out, up, r, h):
    """An empty cradle: six petals round a hollow, a faint seam of light in the floor."""
    out, up = Vector(out).normalized(), Vector(up).normalized()
    side = out.cross(up).normalized()
    fwd = up.cross(side).normalized()
    verts, cols, faces = [], [], []
    for ring, (rr, hh, glow) in enumerate(((0.45, 0.0, 0.0), (1.0, 0.55, 0.0), (0.92, 1.0, 0.0), (0.55, 0.42, 0.35))):
        for k in range(6):
            a = math.tau * k / 6
            lift = hh * h + (0.2 * h * (k % 2) if ring == 2 else 0)
            verts.append(Vector(at) + side * math.cos(a) * rr * r + fwd * math.sin(a) * rr * r + up * lift)
            cols.append((0, 0, glow, 0))
    for ring in range(3):
        for k in range(6):
            a, c = ring * 6 + k, ring * 6 + (k + 1) % 6
            faces.append((a, c, c + 6, a + 6))
    faces.append(tuple(reversed(range(18, 24))))
    faces.append(tuple(reversed(range(6))))
    b.add(verts, faces, cols, True)


def slab(b, y, height, width, lean, rng):
    """A black monolith shard standing on the crest, teal seam up its face."""
    z = spine_point(y) + 5
    top = Vector((rng.uniform(-2, 2), y - lean, z + height))
    base = Vector((0, y, z))
    hw, hd = width * 0.5, width * 0.2
    verts, cols = [], []
    for p, k in ((base, 1.0), (top, 0.62)):
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            verts.append(p + Vector((sx * hd * k, sy * hw * k, (sy * height * 0.12) if p is top else 0)))
            cols.append((0, 0, 0, 0))
    faces = [(0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 6, 7)]
    b.add(verts, faces, cols, True)
    for sx in (-1, 1):
        q = []
        for t in (0.12, 0.86):
            c = base.lerp(top, t) + Vector((sx * hd * (1.06 - 0.38 * t), 0, 0))
            q += [c + Vector((0, -hw * 0.09, 0)), c + Vector((0, hw * 0.09, 0))]
        b.add(q, [(0, 1, 3, 2) if sx > 0 else (0, 2, 3, 1)], [(0, 0, 1, 0)] * 4, True)


def leg(b, index, hip, knee, foot):
    code = (index + 1) / 8.0
    hip, knee, foot = Vector(hip), Vector(knee), Vector(foot)
    ankle = foot.lerp(knee, 0.1)
    bow = Vector((0, 5 if knee.y > hip.y else -5, 0))
    path = [hip, hip.lerp(knee, 0.33) + Vector((0, 0, 7)), hip.lerp(knee, 0.7) + Vector((0, 0, 6)), knee,
            knee.lerp(ankle, 0.08) + bow * 0.5, knee.lerp(ankle, 0.3) + bow, knee.lerp(ankle, 0.62) + bow * 0.6, ankle, foot.lerp(ankle, 0.35), foot]
    radii = [13.5, 11.5, 8.6, 10.2, 8.8, 6.2, 4.6, 3.8, 5.6, 9.5]
    g = [0.0, 0.14, 0.28, KNEE_G, 0.45, 0.58, 0.77, 0.94, 0.97, 1.0]
    b.tube(path, radii, 7, lambda t, a: (code, g[int(round(t * 9))], 0, 0))
    # Seam of light down the outside of the shin.
    out = 1 if hip.x > 0 else -1
    q, cols = [], []
    for i in (4, 5, 6, 7):
        q += [path[i] + Vector((out * radii[i] * 1.02, w * radii[i] * 0.14, 0)) for w in (-1, 1)]
        cols += [(code, g[i], 0.8, 0)] * 2
    b.add(q, [(k, k + 2, k + 3, k + 1) if out < 0 else (k, k + 1, k + 3, k + 2) for k in (0, 2, 4)], cols)
    # Three root-like toes.
    for a in (-0.9, 0.0, 0.9):
        d = Vector((math.sin(a) * 0.9, math.cos(a), 0))
        b.tube([foot + Vector((0, 0, 4)), foot + d * 9 + Vector((0, 0, 2.6)), foot + d * 17], [5.2, 3.8, 0.8], 5, lambda t, _a: (code, 1.0, 0, 0))
    # A spur at the knee breaks the joint's outline.
    way = 1 if knee.y >= hip.y else -1
    b.tube([knee, knee + Vector((out * 3, way * 9, 7)), knee + Vector((out * 4, way * 15, 18))], [8.0, 4.8, 0.6], 5, lambda t, _a: (code, KNEE_G, 0, 0))


def strand(b, at, length, width, rng, sway):
    """Moss and torn membrane hanging from the vault."""
    at = Vector(at)
    a = rng.uniform(0, math.pi)
    d = Vector((math.cos(a), math.sin(a), 0)) * width
    drift = Vector((rng.uniform(-3, 3), rng.uniform(-5, 1), 0))
    verts = [at - d, at + d, at + drift * 0.5 - d * 0.7 + Vector((0, 0, -length * 0.5)), at + drift * 0.5 + d * 0.7 + Vector((0, 0, -length * 0.5)),
             at + drift + Vector((0, 0, -length))]
    b.add(verts, [(0, 1, 3, 2), (2, 3, 4)], [(0, 0, 0, sway), (0, 0, 0, sway), (0, 0, 0, sway + 0.2), (0, 0, 0, sway + 0.2), (0, 0, 0.1, sway + 0.45)])


def head(b):
    """A bell with a split rim, hung from the end of the neck, listening to the ground."""
    top = Vector((0, 158, 84))
    tilt = Vector((0, 0.42, -1)).normalized()
    side = Vector((1, 0, 0))
    fwd = tilt.cross(side).normalized()
    rings = ((5.4, 0), (11.0, 5), (18.0, 13), (22.0, 25), (19.0, 30), (11.0, 16))
    sides = 14
    verts, cols, faces = [], [], []
    for i, (r, h) in enumerate(rings):
        for k in range(sides):
            a = math.tau * k / sides
            split = 1.0 + (0.24 if k % 2 else -0.1) * (1 if i in (3, 4) else 0)
            verts.append(top + tilt * (h * split) + side * math.cos(a) * r * 1.35 + fwd * math.sin(a) * r)
            cols.append((0, 0, 0.55 if i == 5 else 0.0, 0.7))
    for i in range(len(rings) - 1):
        for k in range(sides):
            p, q = i * sides + k, i * sides + (k + 1) % sides
            faces.append((p, p + sides, q + sides, q))
    faces.append(tuple((len(rings) - 1) * sides + k for k in range(sides)))
    b.add(verts, faces, cols)
    # Two swept horns carry the bell's line back along the neck.
    for sx in (-1, 1):
        b.tube(smooth([top + Vector((sx * 6, 2, -6)), top + Vector((sx * 17, -6, 9)), top + Vector((sx * 23, -22, 30)), top + Vector((sx * 19, -34, 52))], 3),
               [6.0 - 0.58 * i for i in range(10)], 6, lambda t, _a: (0, 0, 0, 0.7))
    for k in range(7):
        a = math.tau * k / 7
        at = top + tilt * 17 + side * math.cos(a) * 9 + fwd * math.sin(a) * 6
        end = at + Vector((math.cos(a) * 3, 4, -34 - 9 * (k % 3)))
        b.tube([at, at.lerp(end, 0.5) + Vector((0, 3, 0)), end], [2.2, 1.6, 0.5], 4, lambda t, _a: (0, 0, 0.25 * t, 0.7 + 0.3 * t))


def build():
    rng = random.Random(69)
    b = Builder()
    curve = smooth([(0, y, z) for y, z in SPINE], 3)
    radii = []
    for i in range(len(curve)):
        t = i / 3.0
        j = min(int(t), len(SPINE_R) - 2)
        f = t - j
        radii.append(tuple(SPINE_R[j][k] * (1 - f) + SPINE_R[j + 1][k] * f for k in (0, 1)))
    ys = [p.y for p in curve]
    b.tube(curve, radii, 10, lambda t, a: (0, 0, 0, sway_at(ys[int(round(t * (len(ys) - 1)))])))
    keel = smooth([(0, y, z) for y, z in KEEL], 3)
    kr = [KEEL_R[min(i // 3, 3)] * (1 - (i % 3) / 3) + KEEL_R[min(i // 3 + 1, 4)] * ((i % 3) / 3) for i in range(len(keel))]
    b.tube(keel, kr, 7, lambda t, a: (0, 0, 0, 0))
    # The vault: ribs from the spine out and back in to the keel, cups along each.
    count = 9
    previous = {}
    for i in range(count):
        t = i / (count - 1)
        y = -66 + 124 * t
        top = spine_point(y) - 3
        yk = max(-80, min(64, y * 0.93))
        low = next(a[1] + (c[1] - a[1]) * ((yk - a[0]) / (c[0] - a[0])) for a, c in zip(KEEL, KEEL[1:]) if a[0] <= yk <= c[0])
        wide = 19 + 17 * math.sin(math.pi * (0.12 + 0.76 * t))
        for sx in (-1, 1):
            rib = smooth([(sx * 5, y, top), (sx * wide * 0.8, y - 2, top - (top - low) * 0.14), (sx * wide, y - 4, top - (top - low) * 0.5),
                          (sx * wide * 0.66, y - 3, top - (top - low) * 0.84), (0, yk, low)], 3)
            b.tube(rib, [4.6, 4.5, 4.3, 4.1, 3.9, 3.7, 3.6, 3.5, 3.4, 3.2, 3.1, 3.0, 2.9], 5, lambda t_, _a: (0, 0, 0, 0), (False, False))
            # The upper vault is closed by hide; below it the ribs stand open like the arches of a viaduct.
            if sx in previous:
                web, n = [], 5
                for k in range(n + 1):
                    sag = Vector((0, 0, (k / n) ** 2 * 9))
                    web += [previous[sx][k], (previous[sx][k] + rib[k]) / 2 + sag, rib[k]]
                faces = [(k * 3 + j, k * 3 + j + 1, k * 3 + j + 4, k * 3 + j + 3) for k in range(n) for j in (0, 1)]
                b.add(web, faces, [(0, 0, 0, 0)] * len(web))
            previous[sx] = rib
            for k, size in ((2, 6.4), (5, 7.0), (8, 6.2)):
                p = rib[k]
                out = Vector((sx, 0, 0.35 - 0.1 * k)).normalized()
                cup(b, p + out * 1.5, (0, 1, 0), (out + Vector((0, 0, 0.9))).normalized(), size, size * 1.35)
            if i % 2 == 0:
                strand(b, rib[7], rng.uniform(16, 34), 1.6, rng, 0.15)
        strand(b, (rng.uniform(-3, 3), yk, low - 2), rng.uniform(18, 44), 2.0, rng, 0.15)
    for y, h, w, lean in ((-86, 17, 14, 7), (-60, 28, 18, 9), (-30, 38, 21, 9), (2, 25, 16, 6), (30, 44, 22, 8), (62, 22, 15, 4)):
        slab(b, y, h, w, lean, rng)
    head(b)
    # Tail ends in a split vane.
    for sx in (-1, 1):
        b.tube([(0, -160, 89), (sx * 7, -178, 86), (sx * 15, -202, 96)], [(1.4, 3.0), (1.0, 5.5), (0.3, 0.6)], 5, lambda t, _a: (0, 0, 0, 0.9 + 0.1 * t))
    for i, (hip, knee, foot) in enumerate(LEGS):
        leg(b, i * 2, hip, knee, foot)
        leg(b, i * 2 + 1, *[(-p[0], p[1], p[2]) for p in (hip, knee, foot)])
    return b


def main():
    a = lib.args()
    lib.reset()
    b = build()
    mesh = bpy.data.meshes.new("Cradleback")
    mesh.from_pydata(b.verts, [], b.faces)
    mesh.update()
    col = mesh.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    for i, c in enumerate(b.cols):
        col.data[i].color = tuple(min(1.0, max(0.0, v)) for v in c)
    for poly, flat in zip(mesh.polygons, b.flat):
        poly.use_smooth = not flat
    mesh.color_attributes.active_color = col
    obj = bpy.data.objects.new("Cradleback", mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(lib.material("hide", "Hide", (0.1, 0.1, 0.12), 0.95))
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    mesh.calc_loop_triangles()
    zs = [v[2] for v in b.verts]
    yy = [v[1] for v in b.verts]
    print("cradleback: %d tris, %d verts, height %.0f m, length %.0f m" % (len(mesh.loop_triangles), len(mesh.vertices), max(zs) - min(zs), max(yy) - min(yy)))
    if a["out"]:
        bpy.ops.export_scene.gltf(filepath=os.path.abspath(a["out"]), export_format="GLB", use_selection=True, export_yup=True,
                                  export_colors=True, export_normals=True, export_texcoords=False, export_animations=False)


if __name__ == "__main__":
    main()
