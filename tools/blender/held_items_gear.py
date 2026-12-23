"""Held models for suit modules, layers, seeds and the later consumables, same style and conventions as
held_items.py, which merges them in: builders(module) -> {item_id: fn(accent)}. Modules face the player
(-Y); things carried on the open palm lie face up (+Z)."""

import math

import livery

IVORY = livery.CERAMIC
CONTACT = (0.9, 0.67, 0.34)
SOIL = (0.24, 0.16, 0.11)
LEAF = (0.3, 0.56, 0.32)


def builders(h):
    from mathutils import Matrix, Vector
    import bmesh
    cyl, sphere, lathe, extrude = h.cyl, h.sphere, h.lathe, h.extrude
    mat, mix, ring_band, torus, rock = h.mat, h.mix, h.ring_band, h.torus, h.rock

    def box(center, size, m, bevel=0.003, rot=(0, 0, 0), segments=None):
        # Edges this small need one bevel segment, not two.
        return h.box(center, size, m, bevel, rot, segments or (2 if bevel >= 0.003 else 1))

    def tube(points, radius, m, sides=6):
        """A closed tube along `points`; `radius` is a number or fn(t)."""
        pts = [Vector(p) for p in points]
        bm = bmesh.new()
        rings = []
        side = None
        for i, p in enumerate(pts):
            d = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            if side is None:
                side = d.orthogonal().normalized()
            side = (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            r = radius(i / (len(pts) - 1)) if callable(radius) else radius
            rings.append([bm.verts.new(p + (side * math.cos(k * math.tau / sides) + up * math.sin(k * math.tau / sides)) * r)
                          for k in range(sides)])
        for a, b in zip(rings, rings[1:]):
            for k in range(sides):
                j = (k + 1) % sides
                bm.faces.new((a[k], a[j], b[j], b[k]))
        bm.faces.new(rings[0])
        bm.faces.new(rings[-1])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        return h._add(h._from_bm(bm), m)

    def sheet(fn, nu, nv, thick, m):
        """A closed slab over fn(u, v) -> point, u and v in 0..1, `thick` deep below it."""
        bm = bmesh.new()
        top = [[bm.verts.new(fn(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
        low = [[bm.verts.new(v.co - Vector((0, 0, thick))) for v in row] for row in top]
        for i in range(nu):
            for j in range(nv):
                bm.faces.new((top[i][j], top[i + 1][j], top[i + 1][j + 1], top[i][j + 1]))
                bm.faces.new((low[i][j], low[i][j + 1], low[i + 1][j + 1], low[i + 1][j]))
        rim = [(i, 0) for i in range(nu)] + [(nu, j) for j in range(nv)] + [(i, nv) for i in range(nu, 0, -1)] \
            + [(0, j) for j in range(nv, 0, -1)]
        for a, b in zip(rim, rim[1:] + rim[:1]):
            bm.faces.new((top[a[0]][a[1]], low[a[0]][a[1]], low[b[0]][b[1]], top[b[0]][b[1]]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        return h._add(h._from_bm(bm), m)

    def leaf(base, tip, width, m, sag=0.0, fold=0.35):
        a, b = Vector(base), Vector(tip)
        d = b - a
        across = d.cross(Vector((0, 0, 1))).normalized()

        def at(u, v):
            w = width * math.sin(math.pi * min(1.0, 0.12 + v * 0.88)) ** 0.8
            s = u * 2.0 - 1.0
            return a + d * v + across * s * w + Vector((0, 0, abs(s) * w * fold - sag * v * v))
        return sheet(at, 2, 6, 0.0016, m)

    # --- suit modules -----------------------------------------------------------------------------

    FACE = -0.0195      # front surface of the module's window
    CASE = [(-0.044, -0.04), (0.044, -0.04), (0.044, 0.036), (0.027, 0.056), (-0.036, 0.056), (-0.044, 0.048)]

    def case(accent, live=True):
        mat("contact", CONTACT, rough=0.3, metal=0.85)
        mat("window", (0.05, 0.075, 0.1), rough=0.18)
        mat("emblem", mix(accent, (1, 1, 1), 0.1) if live else mix(accent, (0, 0, 0), 0.62), rough=0.35, glow=1.5 if live else 0.0)
        extrude(CASE, 0.03, "steel", plane="XZ", bevel=0.004, segments=3)
        extrude([(x * 0.84, z * 0.84 + 0.002) for x, z in CASE], 0.004, "window", plane="XZ", off=-0.0165, bevel=0.0015)
        box((0, -0.016, -0.029), (0.0885, 0.007, 0.012), "accent", bevel=0.002)
        box((-0.016, FACE, 0.0425), (0.024, 0.0015, 0.0028), "emblem", bevel=0.0)
        for x in (-0.037, 0.037):
            cyl((x, -0.0135, -0.029), (x, -0.021, -0.029), 0.003, "gunmetal", verts=8, bevel=0.0006)
        box((0, 0.018, 0.006), (0.06, 0.008, 0.07), "polymer", bevel=0.003)
        for i in range(4):
            box((0, 0.0225, -0.018 + i * 0.016), (0.048, 0.003, 0.006), "gunmetal", bevel=0.001)
        box((0, 0, -0.044), (0.074, 0.022, 0.01), "polymer", bevel=0.002)

    def pins(bent=()):
        for i in range(4):
            x = (i - 1.5) * 0.018
            box((x, 0, -0.054), (0.009, 0.013, 0.016), "contact", bevel=0.0015, rot=(0, 0.5 if i in bent else 0.0, 0))

    def emblem(poly):
        extrude(poly, 0.002, "emblem", plane="XZ", off=FACE, bevel=0.0)

    def drive_mod(accent):
        """Torque Module: chevrons, and a planetary gear standing out of the top corner."""
        case(accent)
        pins()
        for z in (0.021, 0.004):
            emblem([(-0.022, z), (0, z - 0.015), (0.022, z), (0.022, z + 0.008), (0, z - 0.007), (-0.022, z + 0.008)])
        cyl((0.03, -0.012, 0.055), (0.03, 0.012, 0.055), 0.017, "gunmetal", verts=18, bevel=0.002)
        for i in range(9):
            a = i * math.tau / 9
            box((0.03 + math.cos(a) * 0.0185, 0, 0.055 + math.sin(a) * 0.0185), (0.007, 0.02, 0.007), "gunmetal", bevel=0.001, rot=(0, -a, 0))
        cyl((0.03, -0.016, 0.055), (0.03, 0.014, 0.055), 0.0075, "accent", verts=6, bevel=0.001)

    def lens_mod(accent):
        """Prism Module: a cut prism in a metal ring where the others have a printed emblem."""
        case(accent)
        pins()
        mat("prism", mix(accent, (1, 1, 1), 0.35), rough=0.06, glow=0.5)
        cyl((0, -0.018, 0.008), (0, -0.03, 0.008), 0.027, "steel", r2=0.024, verts=20, bevel=0.002)
        cyl((0, -0.0295, 0.008), (0, -0.031, 0.008), 0.02, "window", verts=20, bevel=0.0)
        tri = [(math.sin(k * math.tau / 3) * 0.018, 0.006 + math.cos(k * math.tau / 3) * 0.018) for k in range(3)]

        def peak(co):
            if co.y < -0.036:
                co.x *= 0.42
                co.z = 0.006 + (co.z - 0.006) * 0.42
            return co
        extrude(tri, 0.012, "prism", plane="XZ", off=-0.036, bevel=0.0, shape=peak)
        for k in range(3):
            a = k * math.tau / 3 + math.pi
            cyl((math.sin(a) * 0.0235, -0.028, 0.008 + math.cos(a) * 0.0235), (math.sin(a) * 0.0235, -0.032, 0.008 + math.cos(a) * 0.0235),
                0.0025, "accent", verts=6, bevel=0.0)

    def lung_mod(accent):
        """Gill Module: three soft gill flaps breathing over a lit slot, and an air nipple."""
        case(accent)
        pins()
        mat("gill", mix(accent, (0.2, 0.15, 0.3), 0.45), rough=0.45)
        for i in range(3):
            z = 0.026 - i * 0.0175
            box((0, FACE, z - 0.0065), (0.052, 0.0015, 0.0035), "emblem", bevel=0.0)
            sheet(lambda u, v, z=z: Vector(((u - 0.5) * 0.062 * (1.0 - 0.15 * v), -0.0185 - 0.009 * math.sin(v * math.pi * 0.6),
                                             z + 0.006 - 0.013 * v + 0.005 * math.sin(u * math.pi))), 8, 3, 0.002, "gill")
        cyl((-0.022, 0, 0.054), (-0.022, 0, 0.068), 0.0085, "gunmetal", verts=12, bevel=0.0015)
        cyl((-0.022, 0, 0.066), (-0.022, 0, 0.072), 0.0105, "accent", verts=12, bevel=0.0015)

    def reserve_mod(accent):
        """Reserve Module: a drop emblem, with two small pressure bottles strapped on its shoulders."""
        case(accent)
        pins()
        mat("ivory", IVORY, rough=0.45)
        drop = [(0, 0.034), (-0.008, 0.02), (-0.014, 0.009)] + [
            (math.cos(a) * 0.0155, 0.001 + math.sin(a) * 0.0155) for a in [math.radians(200 + k * 20) for k in range(8)]] + [(0.014, 0.009), (0.008, 0.02)]
        emblem(drop)
        for x in (-0.054, 0.054):
            lathe(((0, -0.036), (0.008, -0.034), (0.012, -0.027), (0.012, 0.03), (0.008, 0.038), (0.004, 0.041), (0.004, 0.047), (0, 0.047)),
                  "ivory", (x, 0, 0.004), 14)
            for z in (-0.012, 0.024):
                ring_band((x, 0, z), 0.0126, 0.006, "accent", verts=14)
            cyl((x, 0, 0.049), (x, 0, 0.056), 0.0055, "gunmetal", verts=8, bevel=0.001)
        tube([(-0.054, 0, 0.055), (-0.045, 0, 0.066), (0, 0, 0.069), (0.045, 0, 0.066), (0.054, 0, 0.055)], 0.0028, "polymer")

    def broken_relay(accent):
        """Damaged Relay: a dead module with a cracked window, a torn corner and its wires out."""
        mat("scorch", (0.05, 0.045, 0.045), rough=0.95)
        mat("copper", (0.8, 0.42, 0.22), rough=0.35, metal=0.8)
        mat("wire_red", (0.6, 0.13, 0.1), rough=0.6)
        mat("crack", (0.62, 0.7, 0.74), rough=0.4)
        case(accent, live=False)
        pins(bent=(2,))
        emblem([(0.006, 0.03), (-0.013, 0.008), (0, 0.008), (-0.006, -0.012), (0.015, 0.015), (0.003, 0.015), (0.011, 0.03)])
        for x0, z0, x1, z1 in ((0.03, 0.034, 0.012, 0.018), (0.012, 0.018, -0.002, 0.022), (0.012, 0.018, 0.016, -0.004),
                               (0.016, -0.004, 0.004, -0.018), (-0.002, 0.022, -0.022, 0.012), (0.016, -0.004, 0.03, -0.012)):
            d = Vector((x1 - x0, z1 - z0))
            box(((x0 + x1) / 2, FACE - 0.0002, (z0 + z1) / 2), (d.length, 0.0012, 0.0011), "crack", bevel=0.0, rot=(0, -math.atan2(d.y, d.x), 0))
        rock((0.035, -0.002, 0.044), (0.018, 0.019, 0.015), "scorch", rough=0.9, seed=4)
        for k, (m, dx, dz) in enumerate((("wire_red", 0.02, 0.03), ("copper", 0.032, 0.014), ("accent_dark", 0.004, 0.036))):
            y = -0.008 + k * 0.007
            tube([(0.033, y, 0.045), (0.038 + dx * 0.4, y - 0.004, 0.056 + dz * 0.5), (0.035 + dx, y - 0.01, 0.052 + dz)], 0.0022, m, 5)
            sphere((0.035 + dx, y - 0.01, 0.052 + dz), (0.0032, 0.0032, 0.0032), "copper", segments=6, rings=4)
        extrude([(-0.044, 0.02), (-0.03, 0.05), (-0.044, 0.05)], 0.032, "scorch", plane="XZ", bevel=0.002)

    def hush_mod(accent):
        """Blue Braid: four turns of two-ply thread, bound with a brass clip, its ends hanging out."""
        mat("clip", CONTACT, rough=0.35, metal=0.75)
        mat("pale", mix(accent, (1, 1, 1), 0.45), rough=0.85)
        mat("thread", mix(accent, (0, 0, 0), 0.12), rough=0.85)
        turns, steps = 4, 100
        for ply, m in enumerate(("thread", "pale")):
            pts = []
            for i in range(steps + 1):
                t = i / steps
                a = t * turns * math.tau
                twist = a * 5.0 + ply * math.pi
                lane = t * turns
                r = 0.037 + 0.0042 * math.sin(lane * 2.1) + 0.0032 * math.cos(twist)
                pts.append((math.cos(a) * r, math.sin(a) * r * 1.15, -0.009 + lane * 0.0055 + 0.0032 * math.sin(twist)))
            tube(pts, 0.0036, m, 5)
        box((0, -0.043, 0.002), (0.013, 0.021, 0.034), "clip", bevel=0.004)
        for x, m in ((-0.004, "thread"), (0.005, "pale")):
            tube([(x, -0.05, 0.004), (x * 2.5, -0.066, 0.006), (x * 1.5, -0.08, -0.002), (x * 4, -0.094, -0.006)], 0.0032, m, 5)
            sphere((x * 4, -0.095, -0.006), (0.0048, 0.0065, 0.0048), "clip", segments=8, rings=5)

    # --- layers -----------------------------------------------------------------------------------

    def _vest(m, lining):
        """A sleeveless layer lying over the hand. Returns the surface: fn(x, y) -> z."""
        def z_at(x, y):
            return 0.016 - 5.2 * x * x - 1.3 * (y - 0.01) ** 2 + 0.0022 * math.sin(y * 70.0 + x * 25.0)

        def at(u, v, grow=1.0, drop=0.0):
            s = u * 2.0 - 1.0
            half = 0.074 - 0.02 * max(0.0, math.sin((v - 0.5) / 0.42 * math.pi)) * (0.5 < v < 0.92)
            notch = 0.045 * max(0.0, 1.0 - abs(s) / 0.42)
            y = -0.085 + v * (0.18 - notch * v ** 3)
            x = s * half * grow
            return Vector((x, y, z_at(x, y) - drop))
        sheet(at, 12, 10, 0.007, m)
        sheet(lambda u, v: at(u, v, 1.05, 0.0085), 12, 6, 0.004, lining)
        return z_at

    def _on(z_at, x, y, size, m, lift=0.0, yaw=0.0, bevel=0.001):
        tilt = math.atan(10.4 * x)
        box((x, y, z_at(x, y) + lift), size, m, bevel=bevel, rot=(0, tilt, yaw), segments=1)

    def heat_shield_weave(accent):
        """Heat-Shield Weave: chitin scales laced over a silver mesh, round a dull-glowing heat core."""
        mat("mesh", (0.5, 0.49, 0.48), rough=0.45, metal=0.5)
        mat("scale", (0.4, 0.3, 0.23), rough=0.5, metal=0.15)
        mat("scale_hi", (0.52, 0.4, 0.3), rough=0.45, metal=0.15)
        mat("core", accent, rough=0.3, glow=1.6)
        z_at = _vest("mesh", "accent_dark")
        for row in range(6):
            y = -0.066 + row * 0.022
            for col in range(6):
                x = (col - 2.5) * 0.0225 + (0.004 if row % 2 else -0.004)
                if abs(x) > (0.062 if y < 0.0 else 0.048) or (y > 0.03 and abs(x) < 0.018) or math.hypot(x, y + 0.002) < 0.021:
                    continue
                _on(z_at, x, y, (0.02, 0.019, 0.005), "scale_hi" if (row + col) % 3 == 0 else "scale", 0.002, bevel=0.002)
        for y in (-0.078,):
            for i in range(9):
                _on(z_at, (i - 4) * 0.0165, y, (0.0175, 0.01, 0.006), "accent", 0.001)
        c = (0, -0.002, z_at(0, -0.002))
        torus(c, 0.0175, 0.0045, "gunmetal", seg=18, mseg=6)
        sphere((c[0], c[1], c[2] + 0.001), (0.0145, 0.0145, 0.009), "core", segments=14, rings=8)
        for s in (-1, 1):
            tube([(s * 0.016, 0.008, c[2] + 0.003), (s * 0.026, 0.04, z_at(0.026, 0.04) + 0.004), (s * 0.042, 0.082, z_at(0.042, 0.082) + 0.003)],
                 0.0032, "accent", 6)

    def tender_mantle(accent):
        """Tender Mantle: black layered plates over a teal lining, seams running out of an old relic."""
        mat("shell", (0.09, 0.1, 0.12), rough=0.4, metal=0.35)
        mat("plate", (0.15, 0.165, 0.19), rough=0.35, metal=0.4)
        mat("seam", accent, rough=0.3, glow=1.7)
        mat("bronze", (0.5, 0.4, 0.26), rough=0.4, metal=0.75)
        z_at = _vest("shell", "accent_dark")
        for s in (-1, 1):
            for row, (y, x0, x1) in enumerate(((-0.062, 0.012, 0.068), (-0.028, 0.02, 0.068), (0.012, 0.024, 0.064), (0.05, 0.028, 0.05))):
                def plate(u, v, y=y, x0=x0, x1=x1):
                    x = s * (x0 + (x1 - x0) * u)
                    yy = y + (v - 0.5) * 0.03 - 0.012 * u
                    return Vector((x, yy, z_at(x, yy) + 0.0045 - 0.002 * v))
                sheet(plate, 4, 2, 0.004, "plate")
            for y0, y1 in ((0.0, -0.05), (0.006, -0.014), (0.012, 0.026)):
                pts = [(s * (0.012 + 0.05 * k / 4), y0 + (y1 - y0) * k / 4, 0) for k in range(5)]
                tube([(x, y, z_at(x, y) + 0.0045) for x, y, _ in pts], lambda t: 0.0019 - 0.001 * t, "seam", 5)
        for i in range(9):
            _on(z_at, (i - 4) * 0.0165, -0.08, (0.0175, 0.007, 0.005), "bronze", 0.001)
        zc = z_at(0, 0)
        extrude([(math.cos(k * math.tau / 6) * 0.019, math.sin(k * math.tau / 6) * 0.025) for k in range(6)], 0.011, "bronze", plane="XY",
                off=zc + 0.003, bevel=0.003)
        extrude([(math.cos(k * math.tau / 6) * 0.0115, math.sin(k * math.tau / 6) * 0.017) for k in range(6)], 0.004, "shell", plane="XY",
                off=zc + 0.0085, bevel=0.001)
        box((0, 0, zc + 0.0105), (0.0032, 0.026, 0.0025), "seam", bevel=0.0)
        box((0, 0, zc + 0.0105), (0.015, 0.003, 0.0025), "seam", bevel=0.0)

    # --- seeds ------------------------------------------------------------------------------------

    def _clod(z=-0.012, r=0.03, seed=1):
        mat("soil", SOIL, rough=0.95)
        rock((0, 0, z), (r, r * 1.05, r * 0.55), "soil", rough=0.5, subdiv=1, seed=seed)

    def bulbstalk_seed(accent):
        """Bulbstalk Seed: a split blue pod with its row of green seeds showing, two fallen out."""
        mat("pod", accent, rough=0.22)
        mat("pith", mix(accent, (1, 1, 1), 0.7), rough=0.6)
        mat("seed", (0.27, 0.42, 0.2), rough=0.35)
        mat("stalk", (0.3, 0.45, 0.32), rough=0.7)
        n = 14

        def hull(u, v, k=1.0):
            a = math.radians(-205 + 230 * u)
            r = 0.026 * k * math.sin(math.pi * (0.03 + 0.94 * v)) ** 0.62
            return Vector((math.cos(a) * r, -0.045 + 0.09 * v, math.sin(a) * r * 0.9))
        bm = bmesh.new()
        outer = [[bm.verts.new(hull(i / n, j / 10)) for j in range(11)] for i in range(n + 1)]
        inner = [[bm.verts.new(hull(i / n, j / 10, 0.86)) for j in range(11)] for i in range(n + 1)]
        for i in range(n):
            for j in range(10):
                bm.faces.new((outer[i][j], outer[i + 1][j], outer[i + 1][j + 1], outer[i][j + 1]))
                bm.faces.new((inner[i][j], inner[i][j + 1], inner[i + 1][j + 1], inner[i + 1][j]))
        for i in (0, n):
            for j in range(10):
                bm.faces.new((outer[i][j], outer[i][j + 1], inner[i][j + 1], inner[i][j]))
        for j in (0, 10):
            for i in range(n):
                bm.faces.new((outer[i][j], inner[i][j], inner[i + 1][j], outer[i + 1][j]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        h._add(h._from_bm(bm), "pod")
        sphere((0, 0, -0.001), (0.0205, 0.041, 0.016), "pith", segments=14, rings=8)
        for i in range(4):
            sphere((0.002 * (-1) ** i, -0.026 + i * 0.0172, 0.013), (0.0088, 0.0098, 0.0078), "seed", segments=10, rings=6)
        tube([(0, 0.044, 0), (0.002, 0.056, 0.004), (0.008, 0.066, 0.012)], lambda t: 0.0048 - 0.0015 * t, "stalk", 7)
        for x, y in ((0.036, -0.02), (0.034, 0.012)):
            sphere((x, y, -0.015), (0.0075, 0.0095, 0.0068), "seed", segments=10, rings=6, rot=(0, 0, x * 30))

    def fiber_sprout(accent):
        """Fiber Sprout: a cutting with its root ball tied in cloth, new leaves folding open."""
        mat("cloth", (0.62, 0.55, 0.43), rough=0.95)
        mat("twine", (0.42, 0.33, 0.2), rough=0.95)
        mat("leaf", mix(accent, LEAF, 0.35), rough=0.6)
        mat("young", mix(accent, (0.8, 0.95, 0.5), 0.4), rough=0.55)
        mat("stem", mix(LEAF, (0.5, 0.45, 0.25), 0.3), rough=0.7)
        lathe(((0, -0.026), (0.018, -0.025), (0.029, -0.014), (0.03, 0.0), (0.02, 0.013), (0.0125, 0.018), (0, 0.018)), "cloth", verts=11)
        lathe(((0.0118, 0.016), (0.0125, 0.018), (0.018, 0.027), (0.0215, 0.029), (0.0195, 0.03), (0.0165, 0.0285), (0.0118, 0.021)), "cloth", verts=11)
        torus((0, 0, 0.018), 0.0135, 0.0025, "twine", seg=12, mseg=5)
        mat("soil", SOIL, rough=0.95)
        sphere((0, 0, 0.02), (0.014, 0.014, 0.006), "soil", segments=9, rings=5)
        tube([(0, 0, 0.018), (0.002, 0.001, 0.045), (-0.001, 0.003, 0.075), (0.001, 0.004, 0.1)], lambda t: 0.0042 - 0.0022 * t, "stem", 7)
        for ang, z, length, up, m in ((0.4, 0.045, 0.055, 0.028, "leaf"), (3.4, 0.055, 0.058, 0.03, "leaf"), (1.9, 0.07, 0.046, 0.032, "leaf"),
                                      (5.1, 0.078, 0.04, 0.034, "young"), (0.9, 0.096, 0.02, 0.036, "young"), (4.0, 0.096, 0.018, 0.034, "young")):
            leaf((0, 0.003, z), (math.cos(ang) * length, 0.003 + math.sin(ang) * length, z + up), 0.0095 if length > 0.03 else 0.0055, m, sag=0.012)

    def _cap(x, y, z, r, height, cap, stem, under, lean=0.0, spots=None):
        tube([(x - lean, y, z), (x - lean * 0.4, y, z + height * 0.5), (x, y, z + height)], lambda t: r * (0.34 - 0.1 * t), stem, 8)
        lathe(((r * 0.2, 0.0), (r * 0.96, -r * 0.1), (r, 0.0), (r * 0.86, r * 0.34), (r * 0.5, r * 0.6), (0, r * 0.7)), cap, (x, y, z + height), 14)
        lathe(((0, 0.002), (r * 0.94, -r * 0.09)), under, (x, y, z + height - 0.0012), 14)
        for a, k in spots or ():
            q = math.sqrt(max(0.0, 1.0 - k * k))
            sphere((x + math.cos(a) * r * k, y + math.sin(a) * r * k, z + height + r * 0.68 * q), (r * 0.17, r * 0.17, r * 0.07), "spot", segments=8, rings=4)

    def lumen_spore(accent):
        """Lumen Spore: a plug of soil with three young caps and their first lit spores."""
        mat("cap", mix(accent, (0.2, 0.55, 0.55), 0.25), rough=0.35, glow=0.35)
        mat("stem", (0.42, 0.62, 0.58), rough=0.6)
        mat("under", mix(accent, (1, 1, 1), 0.3), rough=0.5, glow=1.0)
        mat("spore", mix(accent, (1, 1, 1), 0.4), rough=0.4, glow=2.0)
        _clod(seed=2)
        _cap(-0.004, 0.006, 0.0, 0.022, 0.042, "cap", "stem", "under", 0.004)
        _cap(0.02, -0.008, -0.002, 0.012, 0.024, "cap", "stem", "under", -0.004)
        _cap(-0.022, -0.01, -0.003, 0.009, 0.016, "cap", "stem", "under", 0.003)
        for x, y, z in ((0.012, 0.022, 0.005), (0.004, -0.024, 0.002), (-0.018, 0.018, 0.003), (0.026, 0.01, 0.0), (-0.008, -0.02, 0.005)):
            sphere((x, y, z), (0.0032, 0.0032, 0.0032), "spore", segments=8, rings=5)

    def shroom_spore(accent):
        """Shroom Spore: a stubby spotted cap on moss, purple spore beads beading at its foot."""
        mat("cap", accent, rough=0.5)
        mat("stem", (0.86, 0.79, 0.68), rough=0.7)
        mat("under", (0.72, 0.6, 0.62), rough=0.8)
        mat("spot", mix(accent, (1, 1, 1), 0.6), rough=0.6)
        mat("moss", (0.26, 0.36, 0.2), rough=0.95)
        mat("spore", mix(accent, (0.25, 0.1, 0.35), 0.45), rough=0.3)
        _clod(seed=5)
        sphere((-0.006, 0.002, -0.002), (0.024, 0.026, 0.008), "moss", segments=10, rings=5)
        _cap(-0.004, 0.004, 0.0, 0.031, 0.034, "cap", "stem", "under", 0.003, ((0.4, 0.55), (1.8, 0.66), (3.1, 0.5), (4.3, 0.68), (5.4, 0.6), (2.5, 0.08)))
        _cap(0.025, -0.017, -0.004, 0.012, 0.018, "cap", "stem", "under", -0.003, ((0.9, 0.5), (3.5, 0.5)))
        for x, y in ((0.006, -0.027), (0.015, -0.03), (-0.012, -0.026), (0.03, 0.004), (-0.028, -0.008)):
            sphere((x, y, -0.001), (0.0045, 0.0045, 0.0045), "spore", segments=8, rings=5)

    def turn_to_player():
        """Held round the side, a thing shows its front-left: turn its label there."""
        for o in h.PARTS:
            o.matrix_world = Matrix.Rotation(-math.pi / 4, 4, "Z") @ o.matrix_world
            o.data.transform(o.matrix_world)
            o.matrix_world = Matrix.Identity(4)

    # --- consumables ------------------------------------------------------------------------------

    def oxygen_candle(accent):
        """Oxygen Candle: a waxy charge in a wire cage, a pull-ring igniter over a slotted burner."""
        mat("wax", accent, rough=0.6)
        mat("label", (0.3, 0.52, 0.78), rough=0.55)
        mat("ivory", IVORY, rough=0.5)
        mat("ember", (1.0, 0.62, 0.3), rough=0.4, glow=1.4)
        lathe(((0, -0.062), (0.027, -0.062), (0.03, -0.058), (0.03, 0.044), (0.026, 0.05), (0, 0.05)), "wax", verts=20)
        lathe(((0.0305, -0.066), (0.0325, -0.064), (0.0325, -0.05), (0.0305, -0.048)), "gunmetal", verts=20)
        ring_band((0, 0, -0.008), 0.0306, 0.03, "label", verts=20)
        for z in (-0.026, 0.01):
            ring_band((0, 0, z), 0.0309, 0.003, "ivory", verts=20)
        for i in range(3):                          # O2 pips on the label, facing the player
            box((-0.009 + i * 0.009, -0.0306, -0.008), (0.005, 0.002, 0.012), "ivory", bevel=0.0)
        for k in range(4):
            a = math.pi / 4 + k * math.pi / 2
            box((math.cos(a) * 0.032, math.sin(a) * 0.032, -0.004), (0.004, 0.006, 0.112), "gunmetal", bevel=0.001, rot=(0, 0, a))
        lathe(((0.031, 0.044), (0.034, 0.047), (0.034, 0.053), (0.022, 0.06), (0, 0.06)), "gunmetal", verts=20)
        cyl((0, 0, 0.058), (0, 0, 0.074), 0.015, "ember", verts=14, bevel=0.0)
        for k in range(7):
            a = k * math.tau / 7
            box((math.cos(a) * 0.0155, math.sin(a) * 0.0155, 0.067), (0.004, 0.0085, 0.017), "steel", bevel=0.001, rot=(0, 0, a))
        cyl((0, 0, 0.074), (0, 0, 0.081), 0.019, "steel", r2=0.015, verts=16, bevel=0.002)
        torus((0.018, -0.006, 0.09), 0.011, 0.0017, "accent_dark", rot=(math.pi / 2, 0, 0.4), seg=14, mseg=5)
        cyl((0, 0, 0.08), (0.009, -0.003, 0.085), 0.0025, "steel", verts=6, bevel=0.0)
        turn_to_player()

    def thermal_tonic(accent):
        """Thermal Tonic: a field flask of cloudy green, corked, with a strapped neck and a gauge strip."""
        mat("glass", (0.62, 0.72, 0.72), rough=0.08)
        mat("tonic", mix(accent, (0.1, 0.4, 0.15), 0.35), rough=0.12, glow=0.12)
        mat("bubble", mix(accent, (1, 1, 1), 0.55), rough=0.2)
        mat("cork", (0.55, 0.4, 0.26), rough=0.9)
        mat("strap", (0.34, 0.22, 0.14), rough=0.8)
        mat("ivory", IVORY, rough=0.5)
        lathe(((0, -0.05), (0.03, -0.05), (0.037, -0.045), (0.0385, -0.036), (0.031, -0.004)), "tonic", verts=20)
        lathe(((0.031, -0.004), (0.022, 0.024), (0.013, 0.04), (0.0115, 0.062), (0.0145, 0.065), (0.0145, 0.069), (0.0105, 0.07)), "glass", verts=20)
        ring_band((0, 0, -0.004), 0.0315, 0.002, "bubble", verts=20)
        cyl((0, 0, 0.064), (0, 0, 0.084), 0.0098, "cork", r2=0.0118, verts=12, bevel=0.002)
        ring_band((0, 0, 0.05), 0.0135, 0.014, "strap", verts=14)
        torus((0, 0, 0.057), 0.0135, 0.0018, "strap", seg=14, mseg=5)
        torus((0, 0, 0.043), 0.0138, 0.0018, "strap", seg=14, mseg=5)
        lathe(((0.0385, -0.052), (0.0405, -0.05), (0.041, -0.04), (0.0388, -0.037)), "gunmetal", verts=20)
        box((0, -0.0372, -0.018), (0.014, 0.003, 0.032), "ivory", bevel=0.001, rot=(-0.225, 0, 0))
        for i in range(4):
            box((0.001, -0.0416 + i * 0.0018, -0.028 + i * 0.0078), (0.009 if i % 2 else 0.006, 0.0014, 0.0018), "strap", bevel=0.0, rot=(-0.225, 0, 0))
        for a, z, r in ((-2.3, -0.026, 0.0035), (-2.6, -0.014, 0.0025), (-0.7, -0.03, 0.003), (-0.5, -0.016, 0.0022), (-0.95, -0.012, 0.0018)):
            q = 0.0365 + (z + 0.036) * -0.232
            sphere((math.cos(a) * q, math.sin(a) * q, z), (r, r, r), "bubble", segments=8, rings=5)
        turn_to_player()

    return {"drive_mod": drive_mod, "lens_mod": lens_mod, "lung_mod": lung_mod, "reserve_mod": reserve_mod, "broken_relay": broken_relay,
            "hush_mod": hush_mod, "heat_shield_weave": heat_shield_weave, "tender_mantle": tender_mantle,
            "bulbstalk_seed": bulbstalk_seed, "fiber_sprout": fiber_sprout, "lumen_spore": lumen_spore, "shroom_spore": shroom_spore,
            "oxygen_candle": oxygen_candle, "thermal_tonic": thermal_tonic}
