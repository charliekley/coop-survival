"""Low-poly plant and rock toolkit for flora.py, nodes.py and crops.py.

Every surface is written vertex by vertex, so triangles go where the silhouette needs them and the
colour of every vertex is chosen on purpose (no subdivision, no decimation afterwards). A `Geo` collects
the surfaces of one variant and `build()` turns them into one object carrying:
- "Col"   corner colour: sRGB albedo, alpha = glow mask (flora.finish multiplies the baked AO in)
- "Lines" UV layer: v = line phase. The flora shader darkens a thin groove at every half-integer of it
          (gills, ribs, leaf veins, growth rings), so fine detail costs no triangles. 0 = no lines.
"""

import math
import random

import bpy
import bmesh
from mathutils import Vector, noise

UP = Vector((0, 0, 1))


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[k] + (b[k] - a[k]) * t for k in range(3))


def ramp(stops, t):
    """Colour at t (0..1) of evenly spaced stops."""
    t = max(0.0, min(1.0, t)) * (len(stops) - 1)
    k = min(int(t), len(stops) - 2)
    return mix(stops[k], stops[k + 1], t - k)


def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def polar(a, r=1.0, z=0.0):
    return Vector((math.cos(a) * r, math.sin(a) * r, z))


def curve(ctrl, n):
    """n + 1 points along a Catmull-Rom spline through the control points."""
    p = [Vector(c) for c in ctrl]
    p = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    out = []
    spans = len(p) - 3
    for i in range(n + 1):
        x = i / n * spans
        k = min(int(x), spans - 1)
        t = x - k
        a, b, c, d = p[k:k + 4]
        out.append(0.5 * ((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return out


def frames(pts):
    """Parallel-transported (tangent, side, normal) at every point."""
    out = []
    side = None
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        if side is None:
            side = t.cross(Vector((0.0, 1.0, 0.0)) if abs(t.y) < 0.9 else Vector((1.0, 0.0, 0.0)))
        side = (side - t * side.dot(t)).normalized()
        out.append((t, side, t.cross(side)))
    return out


# The game draws "Col" as sRGB under a filmic tonemap; palettes here are picked by eye on a flat swatch,
# so lift them to land where they were picked.
LIFT = 0.74


class Geo:
    # True while nodes.py builds the simple far mesh of a stone: same random numbers, so the same outline and
    # seams, but no chipped edges, no inset seams and nothing small.
    far = False
    FAR_MIN_SIZE = 0.13

    def __init__(self, origin, seed):
        self.o = Vector(origin)
        self.rnd = random.Random(seed)
        self.verts, self.cols, self.phase, self.faces = [], [], [], []

    def u(self, a, b):
        return self.rnd.uniform(a, b)

    # --- core -------------------------------------------------------------------------------------

    def vert(self, co, col, phase=0.0):
        self.verts.append(Vector(co) + self.o)
        self.cols.append(col if len(col) == 4 else (*col, 0.0))
        self.phase.append(phase)
        return len(self.verts) - 1

    def grid(self, rows, cols, phases=None, wrap=False, ref=None):
        """Quads between rows of points (a row of one point is a pole). `ref`: a point (or one per row)
        the surface must face away from."""
        ids = []
        for i, row in enumerate(rows):
            ids.append([self.vert(p, cols[i][j], phases[i][j] if phases else 0.0) for j, p in enumerate(row)])
        quads = []
        for i in range(len(rows) - 1):
            a, b = ids[i], ids[i + 1]
            n = max(len(a), len(b))
            for j in range(n if wrap else n - 1):
                k = (j + 1) % n
                q = [a[j % len(a)], a[k % len(a)], b[k % len(b)], b[j % len(b)]]
                q = [x for m, x in enumerate(q) if x not in q[:m]]
                if len(q) >= 3:
                    quads.append((i, q))
        if ref is not None:
            score = 0.0
            for i, q in quads:
                r = Vector(ref[i] if isinstance(ref, list) else ref) + self.o
                p = [self.verts[x] for x in q]
                n = (p[1] - p[0]).cross(p[2] - p[0]) if len(p) == 3 else (p[2] - p[0]).cross(p[3] - p[1])
                score += n.dot(sum(p, Vector()) / len(p) - r)
            if score < 0:
                quads = [(i, q[::-1]) for i, q in quads]
        self.faces += [q for _, q in quads]

    def flat(self, pts, col):
        """One flat-shaded polygon (own vertices). `col`: one colour or one per point."""
        many = isinstance(col, list)
        self.faces.append([self.vert(p, col[k] if many else col) for k, p in enumerate(pts)])

    # --- plant parts ------------------------------------------------------------------------------

    def tube(self, pts, rad, sides, col, lines=0, rings=0, tip=True, lobe=None, twist=0.0):
        """Tapered tube. rad: per point; col(t, a) -> rgba; `lines` grooves along it or `rings` round
        it; lobe(t, a) scales the radius; `tip` closes the end in a point."""
        fr = frames(pts)
        rows, cs, ph, ref = [], [], [], []
        n = len(pts) - 1
        seam = 1 if lines else 0
        for i, p in enumerate(pts):
            t = i / n
            _, s, b = fr[i]
            row, c, f = [], [], []
            closed = tip and i == n
            for j in range(1 if closed else sides + seam):
                a = j * math.tau / sides + twist * t
                r = 0.0 if closed else rad[i] * (lobe(t, a) if lobe else 1.0)
                row.append(p + (s * math.cos(a) + b * math.sin(a)) * r)
                c.append(col(t, a))
                f.append(j / sides * lines + t * 0.5 if lines else t * rings)
            rows.append(row)
            cs.append(c)
            ph.append(f)
            ref.append(p)
        self.grid(rows, cs, ph, wrap=not seam, ref=ref)

    def leaf(self, pts, width, side, col, fold=0.25, veins=0.0, slant=1.2, cross=1, twist=0.0, ruffle=0.0, end=True):
        """A leaf sheet along `pts`: width(t) half width, `side` its sideways direction, `fold` how far the
        edges rise (V section), `cross` strips per half, `veins` side veins; col(t, s) with s -1..1."""
        side = Vector(side).normalized()
        rows, cs, ph = [], [], []
        n = len(pts) - 1
        for i, p in enumerate(pts):
            t = i / n
            tan = (pts[min(i + 1, n)] - pts[max(i - 1, 0)]).normalized()
            s = (side - tan * side.dot(tan)).normalized()
            nor = s.cross(tan)
            if twist:
                w = twist * t
                s, nor = s * math.cos(w) + nor * math.sin(w), nor * math.cos(w) - s * math.sin(w)
            if end and i == n:
                rows.append([p])
                cs.append([col(1.0, 0.0)])
                ph.append([veins])
                continue
            row, c, f = [], [], []
            for k in range(-cross, cross + 1):
                x = k / cross
                wob = ruffle * math.sin(i * 2.3 + k * 1.7) * abs(x)
                row.append(p + s * (width(t) * x) + nor * (width(t) * (fold * abs(x) + wob)))
                c.append(col(t, x))
                f.append(t * veins - abs(x) * slant if veins else 0.0)
            rows.append(row)
            cs.append(c)
            ph.append(f)
        mid = pts[len(pts) // 2]
        tan = (pts[-1] - pts[0]).normalized()
        self.grid(rows, cs, ph, ref=mid - (side - tan * side.dot(tan)).normalized().cross(tan) * 5.0)

    def lathe(self, center, axis, profile, sides, col, lobe=None, lines=0, phase0=0.0, ref=None, yaw=0.0):
        """Surface of revolution: profile [(radius, height)] along `axis`. lobe(k, a) -> (radius factor,
        height offset); col(k, a) with k = 0..1 along the profile."""
        ax = Vector(axis).normalized()
        s = ax.cross(Vector((0.0, 1.0, 0.0)) if abs(ax.y) < 0.9 else Vector((1.0, 0.0, 0.0))).normalized()
        b = ax.cross(s)
        c0 = Vector(center)
        rows, cs, ph = [], [], []
        n = len(profile) - 1
        seam = 1 if lines else 0
        for i, (r, h) in enumerate(profile):
            k = i / n
            row, c, f = [], [], []
            for j in range(1 if r <= 1e-5 else sides + seam):
                a = j * math.tau / sides + yaw
                m, dz = lobe(k, a) if lobe else (1.0, 0.0)
                row.append(c0 + (s * math.cos(a) + b * math.sin(a)) * (r * m) + ax * (h + dz))
                c.append(col(k, a))
                f.append(j / sides * lines + phase0 if lines else 0.0)
            rows.append(row)
            cs.append(c)
            ph.append(f)
        hs = [h for _, h in profile]
        if ref is None:
            ref = c0 + ax * (0.5 * (min(hs) + max(hs)))
        self.grid(rows, cs, ph, wrap=not seam, ref=ref)

    def dome(self, center, axis, r, h, sides, col, rim=None):
        """A small raised bump (wart, polyp, droplet)."""
        if Geo.far:
            return
        self.lathe(center, axis, [(r, 0.0), (r * 0.75, h * 0.7), (0.0, h)], sides,
                   lambda k, a: mix4(rim or col, col, k * 1.6), ref=Vector(center) - Vector(axis).normalized() * r)

    # --- rock parts -------------------------------------------------------------------------------

    def rock(self, center, size, col, points=16, bevel=0.03, seams=(), tilt=None, sub=0.0, blocky=0.6, flat_base=True, warp=0.0):
        """A broken stone: the convex hull of random points, edges chipped by a bevel. `seams`:
        [(point, normal, half width, depth)] bands cut through it and pushed out (+) or in (-).
        col(co, normal, kind) with kind "face", "edge" (worn bevel), "seam" or "wall" (seam side)."""
        if Geo.far:
            bevel, sub = 0.0, 0.0
        bm = bmesh.new()
        c, size = Vector(center), Vector(size)
        for k in range(points):
            z = 1 - 2 * (k + 0.5) / points
            a = k * 2.39996 + self.u(-0.5, 0.5)
            d = Vector((math.cos(a) * math.sqrt(1 - z * z), math.sin(a) * math.sqrt(1 - z * z), z))
            big = max(abs(d.x), abs(d.y), abs(d.z))
            d *= (1 - blocky) + blocky * 0.8 / big
            d *= self.u(0.86, 1.08)
            bm.verts.new(Vector((d.x * size.x, d.y * size.y, d.z * size.z)))
        hull = bmesh.ops.convex_hull(bm, input=bm.verts[:])
        dead = [e for e in hull["geom_interior"] + hull["geom_unused"] if isinstance(e, bmesh.types.BMVert)]
        bmesh.ops.delete(bm, geom=list(set(dead)), context="VERTS")
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(14), verts=bm.verts[:], edges=bm.edges[:])
        if tilt is not None:
            bmesh.ops.rotate(bm, verts=bm.verts[:], cent=(0, 0, 0), matrix=tilt)
        bmesh.ops.translate(bm, verts=bm.verts[:], vec=c)
        if flat_base:  # nobody sees the buried half: cut it off just below the ground
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, -0.06),
                                   plane_no=(0, 0, -1), clear_outer=True)
        for f in bm.faces:
            f.material_index = 0
        if bevel > 0:
            edges = [e for e in bm.edges if len(e.link_faces) == 2]
            res = bmesh.ops.bevel(bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=1, profile=0.5,
                                  affect="EDGES", clamp_overlap=True, material=-1)
            for f in res["faces"]:
                f.material_index = 1
        for co, no, half, depth in seams:
            no = Vector(no).normalized()
            for sgn in (-1, 1):
                bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:],
                                       plane_co=Vector(co) + no * half * sgn, plane_no=no)
            band = [f for f in bm.faces if abs((f.calc_center_median() - Vector(co)).dot(no)) < half * 0.98]
            for f in band:
                f.material_index = 2
            if band and depth and not Geo.far:
                res = bmesh.ops.inset_region(bm, faces=band, thickness=half * 0.35, depth=depth, use_even_offset=False)
                for f in res["faces"]:
                    f.material_index = 3
        if sub > 0:
            bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if f.calc_area() > sub * sub])
            for _ in range(2):
                long = [e for e in bm.edges if e.calc_length() > sub]
                if not long:
                    break
                bmesh.ops.subdivide_edges(bm, edges=long, cuts=1)
                bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
        if warp > 0:  # bends flat cuts and straight seams into natural ones
            for v in bm.verts:
                v.co += noise.noise_vector(v.co * 3.7 + self.o * 0.37) * warp
        if Geo.far and max(size) < Geo.FAR_MIN_SIZE:
            bm.free()
            return
        if Geo.far:
            bmesh.ops.triangulate(bm, faces=bm.faces[:])
        kinds = ("face", "edge", "seam", "wall")
        bm.normal_update()
        for f in bm.faces:
            if f.calc_area() < 1e-7:
                continue
            self.flat([v.co for v in f.verts], [col(v.co, f.normal, kinds[min(f.material_index, 3)]) for v in f.verts])
        bm.free()

    def crystal(self, base, direction, length, r, root, body, tip, glow=0.0, sides=6, squash=0.8):
        """An irregular faceted crystal: uneven prism, each facet its own shade, off-centre point."""
        d = Vector(direction).normalized()
        s = d.cross(Vector((0.0, 1.0, 0.0)) if abs(d.y) < 0.9 else Vector((1.0, 0.0, 0.0))).normalized()
        b = d.cross(s)
        base = Vector(base)
        yaw = self.u(0, math.tau)
        ang = [yaw + (k + self.u(-0.22, 0.22)) * math.tau / sides for k in range(sides)]
        ring = [(s * math.cos(a) + b * math.sin(a) * squash) * r for a in ang]
        shoulder = [self.u(0.74, 0.92) for _ in range(sides)]
        point = base + d * length + ring[0] * self.u(-0.1, 0.45)
        for k in range(sides):
            n = (k + 1) % sides
            shade = self.u(0.72, 1.12)
            tone = lambda c, g: (*(min(1.0, x * shade) for x in c), g)  # noqa: E731
            p0, p1 = base + ring[k] * 0.86, base + ring[n] * 0.86
            q0, q1 = base + ring[k] + d * length * shoulder[k], base + ring[n] + d * length * shoulder[n]
            m0, m1 = p0.lerp(q0, 0.45) + ring[k] * 0.06, p1.lerp(q1, 0.45) + ring[n] * 0.06
            if Geo.far:
                if length > Geo.FAR_MIN_SIZE:
                    self.flat([p0, p1, q1, q0], [tone(root, 0.0)] * 2 + [tone(mix(body, tip, 0.6), glow)] * 2)
                    self.flat([q0, q1, point], [(*mix(body, tip, 0.7), glow)] * 2 + [(*tip, glow)])
                continue
            self.flat([p0, p1, m1, m0], [tone(root, 0.0)] * 2 + [tone(body, glow * 0.6)] * 2)
            self.flat([m0, m1, q1, q0], [tone(body, glow * 0.6)] * 2 + [tone(mix(body, tip, 0.6), glow)] * 2)
            lift = 1.12 if k % 2 else 0.94
            self.flat([q0, q1, point], [(*(min(1.0, x * lift) for x in mix(body, tip, 0.7)), glow)] * 2 + [(*tip, glow)])

    # --- output -----------------------------------------------------------------------------------

    def build(self):
        me = bpy.data.meshes.new("geo")
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        me.validate()
        col = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
        uv = me.uv_layers.new(name="Lines")
        for loop in me.loops:
            r, g, b, a = (max(0.0, min(1.0, x)) for x in self.cols[loop.vertex_index])
            col.data[loop.index].color = (r ** LIFT, g ** LIFT, b ** LIFT, a)
            uv.data[loop.index].uv = (0.0, self.phase[loop.vertex_index])
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        obj = bpy.data.objects.new("geo", me)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def mix4(a, b, t):
    t = max(0.0, min(1.0, t))
    a, b = (*a, 0.0)[:4], (*b, 0.0)[:4]
    return tuple(a[k] + (b[k] - a[k]) * t for k in range(4))
