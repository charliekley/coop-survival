"""Detail kit for the base machines (machines.py, base_machines.py): one palette and a set of small
hard-surface parts (seamed panels, louvred vents, bolts, latches, hoses, gauges, recessed displays) that
are placed on the faces of a body, so every machine reads as made by the same hands.

A Kit collects painted parts. Bodies are placed in model space (Blender: +Z up, -Y = the front = Godot
+Z). Details are placed on a *face*: a matrix whose local x runs right (seen from outside), y up and z
out of the surface; `face()` makes one for a box side or for a spot on a drum.

Output follows the hardsurface.py contract (vertex colour + glow mask, roughness / metallic in the UVs)
and is drawn with game/environment/shaders/prop.gdshader. Paint keeps metallic low on purpose: high
metallic turns black under the game's sky. Chamfer faces are painted a little lighter, which reads as
worn, light-catching edges.
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import hardsurface as hs  # noqa: E402

import bmesh  # noqa: E402
from mathutils import Euler, Matrix, Vector  # noqa: E402

# --- palette (sRGB), shared with StationGeometry -----------------------------------------------------
IVORY = (0.83, 0.86, 0.83)
BONE = (0.70, 0.73, 0.71)
STEEL = (0.43, 0.52, 0.575)
ALLOY = (0.60, 0.66, 0.70)
FRAME = (0.17, 0.25, 0.32)
VOID = (0.045, 0.07, 0.095)
ORANGE = (1.0, 0.55, 0.17)
RUBBER = (0.075, 0.09, 0.105)
COPPER = (0.72, 0.42, 0.25)
SOIL = (0.19, 0.135, 0.10)
MINT = (0.24, 0.95, 0.78)
LENS = (0.40, 0.80, 0.98)
AMBER = (1.0, 0.66, 0.24)
HOT = (1.0, 0.42, 0.12)
GREEN = (0.50, 0.90, 0.32)
RED = (0.95, 0.24, 0.16)

# (roughness, metallic)
PAINT = (0.5, 0.08)
METAL = (0.45, 0.15)
BARE = (0.36, 0.4)
MATTE = (0.85, 0.0)
GLASS = (0.14, 0.05)
LIT = (0.4, 0.0)

SCREEN = 0.34     # glow mask of display marks: readable at night, never neon
LAMP = 0.5
FIRE = 0.62
WEATHER = 0.1     # below the shader's exterior-paint band, so ivory does not self-light at night
EDGE_LIFT = 0.22
AO_FLOOR = 0.42


def lerp3(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def face(yaw=0.0, dist=0.0, z=0.0, tilt=0.0, at=(0.0, 0.0)):
    """A surface facing `yaw` degrees around the vertical (0 = front, 90 = right, 180 = back), `dist`
    from the axis `at`, origin at height z. `tilt` degrees leans the surface back so it faces upwards
    (90 = a top face whose local y points away from the viewer)."""
    a = math.radians(yaw)
    t = math.radians(tilt)
    u = Vector((math.cos(a), math.sin(a), 0))
    n0 = Vector((math.sin(a), -math.cos(a), 0))
    up = Vector((0, 0, 1))
    n = n0 * math.cos(t) + up * math.sin(t)
    v = u.cross(n) * -1.0
    m = Matrix((u, v, n)).transposed().to_4x4()
    m.translation = Vector((at[0], at[1], z)) + n0 * dist
    return m


def top(x=0.0, y=0.0, z=0.0, yaw=0.0):
    """An upward face at (x, y, z); local y points to the back of the machine."""
    return face(yaw, 0.0, z, 90.0, (x, y))


class Kit:
    def __init__(self):
        self.parts = []
        self.weather = WEATHER  # how much world-space scorch and grime the shader adds
        self.at = None  # optional matrix applied to everything added (moves whole sub-assemblies)

    # -- raw ------------------------------------------------------------------------------------------
    def add(self, obj, col, rm=PAINT, glow=0.0, grime=True):
        me = obj.data
        if self.at is not None:
            me.transform(self.at)
        layer = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        uv = me.uv_layers.new(name="UVMap")
        uv2 = me.uv_layers.new(name="UVWeather")
        for poly in me.polygons:
            edge = poly.material_index == 1 and glow == 0.0
            for li in poly.loop_indices:
                co = me.vertices[me.loops[li].vertex_index].co
                c = col(co, poly.normal) if callable(col) else col
                if edge:
                    c = lerp3(c, (0.95, 0.96, 0.94), EDGE_LIFT)
                elif grime and glow == 0.0:
                    low = max(0.0, 1.0 - co.z / 0.5)
                    c = lerp3(c, (0.20, 0.18, 0.16), 0.22 * low * low)
                layer.data[li].color = (*c, glow)
                uv.data[li].uv = (rm[0], 1.0 - rm[1])
                uv2.data[li].uv = (self.weather, 1.0)
            poly.material_index = 0
        self.parts.append(obj)
        return obj

    # -- bodies ---------------------------------------------------------------------------------------
    def box(self, center, size, col, bev=0.0, rm=PAINT, rot=(0, 0, 0), m=None, taper=None, glow=0.0, open_back=False):
        """Box; `bev` chamfers all edges; `taper` (sx, sy) scales the top face; `open_back` drops the face
        at local -z (details sitting on a surface)."""
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1.0)
        if taper is not None:
            for v in bm.verts:
                if v.co.z > 0:
                    v.co.x *= taper[0]
                    v.co.y *= taper[1]
        bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
        if open_back:
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.z < -0.9], context="FACES")
        if bev > 0.0:
            edges = [e for e in bm.edges if not e.is_boundary]
            before = set(bm.faces)
            res = bmesh.ops.bevel(bm, geom=edges, offset=min(bev, min(size) * 0.45), segments=1, affect="EDGES",
                                  profile=0.5)
            del before
            for f in res["faces"]:
                f.material_index = 1
        obj = hs.obj_from_bm(bm, "box")
        obj.data.materials.clear()
        mat = Matrix.Translation(Vector(center)) @ Euler([math.radians(r) for r in rot]).to_matrix().to_4x4()
        if m is not None:
            mat = m @ mat
        obj.data.transform(mat)
        return self.add(obj, col, rm, glow)

    def tube(self, a, b, r, col, verts=12, r2=None, rm=PAINT, caps=True, glow=0.0, m=None, turn=0.0):
        obj = hs.tube((0, 0, 0), (0, 0, (Vector(b) - Vector(a)).length), r, verts=verts, r2=r2, caps=caps)
        if turn:
            obj.data.transform(Matrix.Rotation(math.radians(turn), 4, "Z"))
        d = Vector(b) - Vector(a)
        mat = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
        if abs(d.x) < 1e-6 and abs(d.y) < 1e-6 and d.z > 0:
            mat = Matrix.Identity(4)
        mat.translation = Vector(a)
        if m is not None:
            mat = m @ mat
        obj.data.transform(mat)
        return self.add(obj, col, rm, glow)

    def lathe(self, profile, col, verts=20, rm=PAINT, at=(0, 0), m=None, glow=0.0, caps=True, turn=0.0, bands=None):
        """Surface of revolution through (radius, z) points, bottom to top. `bands` = {segment index:
        (colour, rm, glow)} recolours single bands."""
        bm = bmesh.new()
        rings = []
        for r, z in profile:
            rings.append([bm.verts.new((math.cos(math.tau * i / verts + math.radians(turn)) * r + at[0],
                                        math.sin(math.tau * i / verts + math.radians(turn)) * r + at[1], z))
                          for i in range(verts)])
        band_of = {}
        for j in range(len(rings) - 1):
            for i in range(verts):
                k = (i + 1) % verts
                f = bm.faces.new((rings[j][i], rings[j][k], rings[j + 1][k], rings[j + 1][i]))
                band_of[f] = j
        if caps:
            if profile[0][0] > 1e-4:
                bm.faces.new(list(reversed(rings[0])))
            if profile[-1][0] > 1e-4:
                bm.faces.new(rings[-1])
        for f in bm.faces:
            f.material_index = 2 + band_of.get(f, 90)
        obj = hs.obj_from_bm(bm, "lathe")
        if m is not None:
            obj.data.transform(m)
        if not bands:
            for p in obj.data.polygons:
                p.material_index = 0
            return self.add(obj, col, rm, glow)
        idx = [p.material_index - 2 for p in obj.data.polygons]
        self.add(obj, col, rm, glow)
        me = obj.data
        for p, j in zip(me.polygons, idx):
            if j in bands:
                c, r_m, g = bands[j]
                for li in p.loop_indices:
                    me.color_attributes["Col"].data[li].color = (*c, g)
                    me.uv_layers["UVMap"].data[li].uv = (r_m[0], 1.0 - r_m[1])
        return obj

    def ring(self, center, r_out, r_in, depth, col, verts=16, rm=PAINT, axis=(0, 0, 1), glow=0.0):
        """A collar of square section (no inner faces are dropped, so it can be seen through)."""
        prof = [(r_in, -depth / 2), (r_out, -depth / 2), (r_out, depth / 2), (r_in, depth / 2), (r_in, -depth / 2)]
        m = Vector(axis).to_track_quat("Z", "Y").to_matrix().to_4x4() if tuple(axis) != (0, 0, 1) else Matrix.Identity(4)
        m.translation = Vector(center)
        return self.lathe(prof, col, verts, rm, m=m, glow=glow, caps=False)

    def bar(self, a, b, w, h, col, rm=PAINT, bev=0.0, m=None):
        obj = hs.box_between(a, b, w, h, bev=0.0)
        if bev:
            obj = hs.bevel(obj, bev)
        if m is not None:
            obj.data.transform(m)
        return self.add(obj, col, rm)

    def sweep(self, points, r, col, verts=6, steps=5, rm=MATTE):
        """Tube through `points` (Catmull-Rom) whose cross-section is carried along without twisting, so
        bends through the vertical stay round."""
        pts = [Vector(p) for p in points]
        path = []
        for i in range(len(pts) - 1):
            p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
            for s in range(steps):
                t = s / steps
                path.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                                   + (3 * p1 - p0 - 3 * p2 + p3) * t * t * t))
        path.append(pts[-1])
        bm = bmesh.new()
        side, prev = None, None
        for i, p in enumerate(path):
            d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            if side is None:
                side = d.orthogonal()
            side = (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            ring = [bm.verts.new(p + (side * math.cos(math.tau * k / verts) + up * math.sin(math.tau * k / verts)) * r)
                    for k in range(verts)]
            if prev:
                for k in range(verts):
                    q = (k + 1) % verts
                    bm.faces.new((prev[k], prev[q], ring[q], ring[k]))
            prev = ring
        return self.add(hs.obj_from_bm(bm, "sweep"), col, rm)

    def hose(self, points, r, col=RUBBER, verts=6, steps=5, rm=MATTE, clamps=True):
        self.sweep(points, r, col, verts, steps, rm)
        if clamps:
            for a, b in ((points[0], points[1]), (points[-1], points[-2])):
                a = Vector(a)
                d = (Vector(b) - a).normalized()
                self.tube(a - d * r * 0.4, a + d * r * 1.3, r * 1.45, ALLOY, verts=8, rm=METAL)

    # -- details on a face (u right, v up, out) ---------------------------------------------------------
    def plate(self, m, u, v, w, h, t, col, bev=0.0, rm=PAINT, roll=0.0, glow=0.0, lift=0.0):
        """A slab sitting on the face, standing `t` out."""
        return self.box((u, v, lift + t * 0.5 - 0.001), (w, h, t), col, bev=bev, rm=rm, rot=(0, 0, roll), m=m,
                        glow=glow, open_back=True)

    def mark(self, m, u, v, w, h, col, glow=0.0, out=0.002, roll=0.0, rm=PAINT, shear=0.0):
        """A flat painted / lit mark (2 triangles)."""
        bm = bmesh.new()
        q = [(-w / 2 - shear / 2, -h / 2), (w / 2 - shear / 2, -h / 2), (w / 2 + shear / 2, h / 2), (-w / 2 + shear / 2, h / 2)]
        bm.faces.new([bm.verts.new((x, y, 0)) for x, y in q])
        obj = hs.obj_from_bm(bm, "mark")
        obj.data.transform(m @ Matrix.Translation((u, v, out)) @ Matrix.Rotation(math.radians(roll), 4, "Z"))
        return self.add(obj, col, LIT if glow else rm, glow)

    def bolt(self, m, u, v, r=0.014, h=0.010, col=ALLOY):
        self.tube((u, v, -0.001), (u, v, h), r, col, verts=6, r2=r * 0.72, rm=METAL, caps=True, m=m)

    def bolts(self, m, w, h, r=0.013, inset=0.035, col=ALLOY):
        """One bolt in each corner of a w x h plate."""
        for su in (-1, 1):
            for sv in (-1, 1):
                self.bolt(m, su * (w / 2 - inset), sv * (h / 2 - inset), r, 0.008, col)

    def panels(self, m, w, h, cols, rows, col, t=0.014, gap=0.012, bev=0.006, bolts=False, skip=()):
        """Seamed panelling: separate plates with the dark body showing in the gaps. `cols` / `rows` are
        counts or lists of relative sizes; the face origin is the centre."""
        cs = [1.0] * cols if isinstance(cols, int) else cols
        rs = [1.0] * rows if isinstance(rows, int) else rows
        y = -h / 2
        for j, rh in enumerate(rs):
            ph = h * rh / sum(rs)
            x = -w / 2
            for i, cw in enumerate(cs):
                pw = w * cw / sum(cs)
                if (i, j) not in skip:
                    c = col[(i + j) % len(col)] if isinstance(col, list) else col
                    self.plate(m, x + pw / 2, y + ph / 2, pw - gap, ph - gap, t, c, bev=bev)
                    if bolts:
                        self.bolts(m @ Matrix.Translation((x + pw / 2, y + ph / 2, t)), pw - gap, ph - gap, r=0.010,
                                   inset=0.03)
                x += pw
            y += ph

    def vent(self, m, u, v, w, h, n, col=STEEL, frame=FRAME, vertical=False):
        """Dark recess with slanted louvres."""
        self.plate(m, u, v, w + 0.03, h + 0.03, 0.012, frame, bev=0.005, rm=METAL)
        self.mark(m, u, v, w, h, VOID, out=0.013)
        if vertical:
            m = m @ Matrix.Translation((u, v, 0)) @ Matrix.Rotation(math.pi / 2, 4, "Z")
            u, v, w, h = 0, 0, h, w
        p = h / n
        for i in range(n):
            self.box((u, v - h / 2 + p * (i + 0.5), 0.020), (w * 0.96, p * 0.62, 0.007), col, rm=METAL, rot=(-28, 0, 0), m=m,
                     open_back=True)

    def screen(self, m, u, v, w, h, kind="rows", col=MINT, accent=AMBER, frame=FRAME, depth=0.026, glow=SCREEN):
        """Recessed display: a raised bezel around a dark sheet with lit marks on it."""
        b = 0.022
        for su in (-1, 1):
            self.plate(m, u + su * (w / 2 + b / 2), v, b, h + 2 * b, depth, frame, bev=0.004, rm=METAL)
        for sv in (-1, 1):
            self.plate(m, u, v + sv * (h / 2 + b / 2), w, b, depth, frame, rm=METAL)
        self.mark(m, u, v, w, h, VOID, out=0.006, rm=GLASS)
        s = m @ Matrix.Translation((u - w / 2, v - h / 2, 0.008))

        def bit(x, y, bw, bh, c):
            self.mark(s, x * w, y * h, bw * w, bh * h, c, glow=glow, out=0.0)
        dim = lerp3(VOID, col, 0.45)
        if kind == "rows":
            n = max(2, int(h / 0.035))
            for i in range(n):
                y = (i + 0.7) / (n + 0.4)
                ln = (0.62, 0.40, 0.70, 0.33, 0.55)[i % 5]
                bit(0.10, y, 0.06, 0.36 / n, accent if i % 3 == 1 else col)
                bit(0.22 + ln / 2, y, ln, 0.30 / n, col if i % 2 else dim)
        elif kind == "graph":
            hs_ = (0.25, 0.42, 0.60, 0.72, 0.64, 0.48, 0.55, 0.38)
            for i, b_ in enumerate(hs_):
                bit(0.12 + i * 0.108, 0.12 + b_ * 0.45, 0.070, b_ * 0.9, col if i != 3 else accent)
            bit(0.5, 0.92, 0.84, 0.05, dim)
        elif kind == "bars":
            for i, b_ in enumerate((0.8, 0.55, 0.9)):
                y = 0.24 + i * 0.27
                bit(0.5, y, 0.86, 0.13, lerp3(VOID, col, 0.2))
                bit(0.07 + 0.86 * b_ / 2, y, 0.86 * b_, 0.13, accent if i == 1 else col)
        elif kind == "dial":
            for i in range(9):
                a = math.pi * (0.08 + 0.105 * i)
                x, y = -math.cos(a), math.sin(a)
                self.mark(s, w / 2 + x * h * 0.40, h * 0.22 + y * h * 0.52, h * 0.10, h * 0.045, col if i < 6 else accent,
                          glow=glow, out=0.0, roll=math.degrees(math.atan2(y, x)))
            self.mark(s, w / 2 + h * 0.12, h * 0.42, h * 0.36, h * 0.035, IVORY, glow=glow, out=0.001, roll=55)
        elif kind == "block":
            bit(0.5, 0.5, 0.92, 0.86, col)

    def lamp_socket(self, m, u=0.0, v=0.0, r=0.045):
        """Collar for the scene's StatusLight sphere, which sits at the face point itself."""
        self.tube((u, v, -0.002), (u, v, 0.016), r * 1.55, FRAME, verts=10, r2=r * 1.35, rm=METAL, m=m)

    def handle(self, m, u, v, w, col=FRAME, out=0.05, t=0.022, vertical=False):
        mm = m @ Matrix.Translation((u, v, 0)) @ (Matrix.Rotation(math.pi / 2, 4, "Z") if vertical else Matrix.Identity(4))
        for s in (-1, 1):
            self.box((s * (w / 2 - t / 2), 0, out / 2), (t, t, out), col, rm=METAL, m=mm, open_back=True)
        self.box((0, 0, out), (w, t * 1.25, t), col, bev=0.005, rm=METAL, m=mm)

    def latch(self, m, u, v, col=ORANGE, s=1.0):
        """Over-centre latch: keeper above the seam (v), lever below it."""
        self.plate(m, u, v + 0.045 * s, 0.10 * s, 0.05 * s, 0.028 * s, FRAME, bev=0.005, rm=METAL)
        self.plate(m, u, v - 0.055 * s, 0.085 * s, 0.125 * s, 0.022 * s, ALLOY, bev=0.005, rm=METAL)
        self.plate(m, u, v - 0.070 * s, 0.055 * s, 0.075 * s, 0.040 * s, col, bev=0.006)
        self.tube((u - 0.05 * s, v + 0.012 * s, 0.026 * s), (u + 0.05 * s, v + 0.012 * s, 0.026 * s), 0.010 * s, ALLOY, verts=6,
                  rm=METAL, m=m)

    def hazard(self, m, u, v, w, h, n=None, out=0.003):
        """Orange chevron strip on dark."""
        n = n or max(3, int(w / (h * 1.5)))
        self.mark(m, u, v, w, h, VOID, out=out)
        p = w / n
        for i in range(n):
            self.mark(m, u - w / 2 + p * (i + 0.5), v, p * 0.46, h * 0.84, ORANGE, out=out + 0.002, shear=p * 0.36)

    def gauge(self, m, u, v, r=0.05, col=IVORY):
        self.tube((u, v, 0), (u, v, 0.024), r, FRAME, verts=12, rm=METAL, m=m)
        self.tube((u, v, 0.02), (u, v, 0.026), r * 0.8, col, verts=12, m=m)
        self.mark(m, u + r * 0.12, v + r * 0.16, r * 0.62, r * 0.12, RED, out=0.028, roll=52)
        for i in range(5):
            a = math.radians(-30 + 60 * i)
            self.mark(m, u + math.cos(a) * r * 0.6, v + math.sin(a) * r * 0.6, r * 0.2, r * 0.07, VOID, out=0.0275,
                      roll=math.degrees(a))

    def buttons(self, m, u, v, cols, pitch=0.055, s=0.032, glow=SCREEN):
        for i, c in enumerate(cols):
            self.plate(m, u + (i - (len(cols) - 1) / 2) * pitch, v, s, s, 0.012, c, bev=0.004, glow=glow if c not in
                       (STEEL, ALLOY, IVORY, FRAME, RUBBER) else 0.0)

    def feet(self, w, d, h=0.09, s=0.17, col=FRAME, bev=0.012):
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - s / 2), sy * (d / 2 - s / 2), h / 2), (s, s, h), col, bev=bev, rm=METAL,
                         taper=(0.8, 0.8))

    def base(self, w, d, h=0.12, foot=0.05, col=FRAME, trim=True):
        """Plinth on low feet with bolt-down lugs; returns the height of its top."""
        for sx in (-1, 1):
            for sy in (-1, 1):
                self.box((sx * (w / 2 - 0.10), sy * (d / 2 - 0.10), foot / 2 + 0.005), (0.17, 0.17, foot + 0.01), RUBBER, rm=MATTE)
                if trim:
                    c = (sx * (w / 2 - 0.055), sy * (d / 2 - 0.055), foot + h * 0.5)
                    self.box(c, (0.13, 0.13, h + 0.022), BONE, bev=0.014)
                    self.bolt(top(c[0], c[1], foot + h + 0.011), 0, 0, 0.022, 0.012)
        self.box((0, 0, foot + h / 2), (w - 0.02, d - 0.02, h), col, bev=0.016, rm=METAL)
        return foot + h

    def bottle(self, x, y, z, h, r, col, band=MINT, verts=10):
        """Strapped gas bottle with a valve."""
        self.lathe([(r * 0.86, z), (r, z + r * 0.25), (r, z + h - r * 1.1), (r * 0.62, z + h - r * 0.35), (r * 0.3, z + h)], col,
                   verts=verts, at=(x, y))
        self.lathe([(r * 1.015, z + h * 0.60), (r * 1.015, z + h * 0.68)], band, verts=verts, at=(x, y), caps=False)
        self.tube((x, y, z + h), (x, y, z + h + 0.05), r * 0.24, COPPER, verts=6, rm=METAL)
        self.box((x, y, z + h + 0.055), (r * 1.1, 0.02, 0.02), FRAME, rm=METAL)

    def finish(self, name, ao_distance=0.30, pivot=(0, 0, 0), smooth=32.0):
        """Joins the parts and bakes ambient occlusion into the colours. The occlusion is applied as light
        (the shader decodes the colours as sRGB), softer than hs.finish: these shapes are full of small
        steps and would go black."""
        import lib
        obj = lib.join(self.parts, name, pivot)
        me = obj.data
        ao = lib.compute_ao([obj], ao_distance, 20)[obj.name]
        col = me.color_attributes["Col"]
        for loop in me.loops:
            r, g, b, glow = col.data[loop.index].color
            k = 1.0 if glow > 0.0 else (AO_FLOOR + (1.0 - AO_FLOOR) * ao[loop.vertex_index]) ** (1.0 / 2.2)
            col.data[loop.index].color = (r * k, g * k, b * k, glow)
        me.color_attributes.active_color = col
        for p in me.polygons:
            p.use_smooth = True
        if hasattr(me, "use_auto_smooth"):
            me.use_auto_smooth = True
            me.auto_smooth_angle = math.radians(smooth)
        me.materials.clear()
        me.materials.append(lib.MATS["prop"])
        return obj
