"""The plants the player harvests, wild (nodes.py) and in a growbed (crops.py). Each function adds one plant
to an organic.Geo, so the crop and its wild counterpart share leaves, colours and fruit. Sizes in metres."""

import math

from mathutils import Vector

from organic import UP, curve, mix, polar, ramp, smooth

STALK = (0.3, 0.42, 0.34)


def leafy(g, base, a, ln, up, w, stops, rib, segs=4, fold=0.32, veins=6, droop=0.4, twist=0.0):
    """One broad arching leaf from `base` towards angle a."""
    g.leaf(curve([base, base + polar(a, ln * 0.4, up), base + polar(a, ln * 0.8, up * 0.95), base + polar(a, ln, up * droop)], segs),
           lambda t: w * math.sin(0.22 + t * 2.75) ** 0.85, polar(a + 1.57),
           lambda t, s: (*mix(ramp(stops, t), rib, 0.5 * (1 - abs(s))), 0.0), fold=fold, veins=veins, twist=twist)


# --- water bulb -----------------------------------------------------------------------------------

BULB_LEAF = [(0.2, 0.34, 0.32), (0.28, 0.5, 0.44), (0.44, 0.62, 0.52)]


def bladder(g, at, axis, r, sides=14, ripe=1.0):
    """The water bladder: lobed, dark at the calyx, light gathering where the water stands."""
    ax = Vector(axis).normalized()
    lobes = sides // 2
    low, mid, top = (0.25, 0.4, 0.52), (0.38, 0.57, 0.68), (0.72, 0.84, 0.84)
    green = (0.36, 0.54, 0.44)
    prof = [(0.2, -0.02), (0.72, 0.16), (1.0, 0.68), (0.94, 1.18), (0.6, 1.66), (0.2, 1.86), (0.0, 1.8)]
    g.lathe(at, ax, [(x * r, z * r) for x, z in prof], sides,
            lambda k, a: (*mix(green, mix(ramp([low, mid, mix(mid, top, 0.45), top], k), low, 0.28 * max(0.0, -math.cos(a * lobes))), ripe),
                          ripe * (0.16 + 0.34 * smooth(0.0, 0.35, k) * (1 - smooth(0.45, 0.9, k)))),
            lobe=lambda k, a: (1 + 0.07 * math.cos(a * lobes) * math.sin(k * 3.14), 0.0), lines=lobes)
    for k in range(4):  # calyx
        a = k * math.tau / 4 + 0.4
        s = ax.cross(Vector((0.3, 1, 0))).normalized()
        q = s * math.cos(a) + ax.cross(s) * math.sin(a)
        g.leaf([at - ax * r * 0.1, at + q * r * 0.78 + ax * r * 0.08, at + q * r * 1.12 + ax * r * 0.62, at + q * r * 1.32 + ax * r * 1.02],
               lambda t: r * 0.42 * (math.sin(0.5 + t * 2.4) if t else 0.4), ax.cross(q),
               lambda t, s: (*mix(ramp(BULB_LEAF, t), (0.7, 0.76, 0.62), 0.35 * (1 - abs(s))), 0.0), fold=-0.3)


def water_bulb(g, h, r, leaves, side_bulbs, sides=14, leaf_len=0.42):
    lean = polar(g.u(0, 6.28), 0.08)
    pts = curve([(0, 0, -0.03), lean * 0.9 + Vector((0, 0, h * 0.5)), lean * 0.6 + Vector((0, 0, h))], 4)
    g.tube(pts, [r * f for f in (0.36, 0.25, 0.22, 0.24, 0.3)], 7, lambda t, a: (*mix((0.28, 0.36, 0.34), (0.42, 0.56, 0.48), t), 0.0), lines=7, tip=False)
    bladder(g, pts[-1], (lean.x, lean.y, 0.8), r, sides)
    for k in range(side_bulbs):
        a = k * 2.5 + g.u(-0.4, 0.4)
        p = pts[1 + k % 2]
        e = p + polar(a, g.u(0.16, 0.2), g.u(0.06, 0.14))
        g.tube([p, p.lerp(e, 0.6) - Vector((0, 0, 0.03)), e], [0.02, 0.016, 0.018], 4, lambda t, a: (*STALK, 0.0), tip=False)
        bladder(g, e, (math.cos(a) * 0.4, math.sin(a) * 0.4, 1), r * g.u(0.34, 0.46), 8, 0.8)
    for k in range(leaves):
        a = k * 2.4 + 0.5
        leafy(g, polar(a, 0.03, -0.01), a, leaf_len * g.u(0.75, 1.05), leaf_len * g.u(0.35, 0.65), leaf_len * 0.24, BULB_LEAF, (0.66, 0.76, 0.62))


# --- fibre plant ----------------------------------------------------------------------------------

def fibre(g, h, blades, spread=1.0, tassels=2, segs=5, husk=True, w=0.05):
    """Ribbed strap blades round a husk of old fibre; threads fray off their edges; plumed tassels."""
    stops = [(0.36, 0.38, 0.28), (0.28, 0.47, 0.32), (0.4, 0.6, 0.38), (0.72, 0.74, 0.5)]
    for k in range(blades):
        a = k * 2.4 + g.u(-0.25, 0.25)
        inner = k < blades * 0.45
        ln = h * (g.u(0.85, 1.05) if inner else g.u(0.55, 0.85))
        out = ln * (g.u(0.12, 0.3) if inner else g.u(0.5, 0.8)) * spread
        b = polar(a, 0.035)
        end = b + polar(a, out, ln * (0.97 if inner else 0.62))
        pts = curve([b, b + polar(a, out * 0.14, ln * 0.4), b + polar(a, out * 0.55, ln * (0.82 if inner else 0.74)), end], segs)
        g.leaf(pts, lambda t: w * (0.75 + t * 0.9) * (1 - t) ** 0.55, polar(a + 1.57),
               lambda t, s: (*mix(ramp(stops, t), (0.74, 0.78, 0.56), 0.35 * (1 - abs(s))), 0.0), fold=0.5, twist=g.u(-0.6, 0.6))
        if k % 2 == 0 and segs > 3:  # a thread peeling off
            p, q = pts[segs // 2], pts[segs - 1]
            d = polar(a + 1.57, 0.07 * g.rnd.choice((-1, 1)))
            g.tube([p, p.lerp(q, 0.5) + d, q + d * 1.6 - Vector((0, 0, 0.1 * h))], [0.006, 0.005, 0.004], 3, lambda t, a: (0.76, 0.72, 0.52, 0.0))
    if husk:
        for k in range(7):
            a = k * math.tau / 7 + g.u(-0.2, 0.2)
            b = polar(a, 0.07, -0.03)
            g.leaf([b, b + polar(a, 0.03, 0.12 * h + 0.03), b + polar(a, g.u(0.06, 0.15), g.u(0.14, 0.24) * h + 0.03)], lambda t: 0.05 * (1 - t * 0.6), polar(a + 1.57),
                   lambda t, s: (*mix((0.4, 0.3, 0.22), (0.66, 0.54, 0.38), t), 0.0), fold=-0.4)
    for k in range(tassels):
        a = 1.1 + k * 2.9
        top = polar(a, h * 0.16, h * g.u(1.08, 1.22))
        g.tube(curve([(0, 0, 0), polar(a, h * 0.03, h * 0.6), top], 3), [0.016, 0.013, 0.01, 0.008], 4, lambda t, a: (0.46, 0.52, 0.34, 0.0), tip=False)
        for m in range(7):
            b = m * math.tau / 7
            g.leaf([top - Vector((0, 0, 0.02)), top + polar(b, 0.035 * h, 0.07 * h), top + polar(b, 0.05 * h, 0.14 * h), top + polar(b, 0.1 * h, 0.19 * h)],
                   lambda t: 0.02 * h, polar(b + 1.57), lambda t, s: (*mix((0.66, 0.54, 0.4), (0.86, 0.78, 0.6), t), 0.0), fold=0.0)


# --- mushrooms ------------------------------------------------------------------------------------

def capped(g, base, h, r, lean, profile, cap_cols, cap_glow, stem_cols, sides=12, gills=3, stem_r=0.24, warts=0, stem_sides=7, wob=0.05, stem_segs=4):
    """Stem + lathed cap; profile runs from the crown over the rim to the gill centre."""
    top = base + lean + Vector((0, 0, h))
    pts = curve([base + Vector((0, 0, -0.03)), base + lean * 0.25 + Vector((0, 0, h * 0.5)), top], stem_segs)
    n = stem_segs
    g.tube(pts, [r * stem_r * (1 + 0.55 * (1 - k / n) ** 2) for k in range(n + 1)], stem_sides,
           lambda t, a: (*ramp(stem_cols, t), 0.0), lines=stem_sides, tip=False)
    ax = Vector((lean.x, lean.y, h * 0.6)).normalized()
    m = len(profile) - 1
    f = g.u(0, 6)
    g.lathe(top, ax, [(x * r, z * r) for x, z in profile], sides, lambda k, a: (*cap_cols[round(k * m)], cap_glow[round(k * m)]), lines=sides * gills,
            lobe=lambda k, a: (1 + wob * math.sin(a * 3 + f) * math.sin(k * 3.14), r * wob * 0.7 * math.sin(a * 4 + f) * math.sin(k * 3.14)), ref=top + ax * profile[-1][1] * r * 1.05)
    s = ax.cross(Vector((0.2, 1, 0.1))).normalized()
    b = ax.cross(s)
    for k in range(warts):
        a, u = k * 2.4 + f, 0.25 + 0.5 * ((k * 0.618) % 1.0)
        q = s * math.cos(a) + b * math.sin(a)
        x = profile[0][1]
        z = x * math.sqrt(max(0.0, 1 - (u * 0.95) ** 2))
        g.dome(top + q * r * u + ax * r * (z - 0.02), (ax + q * u * 0.7), r * g.u(0.07, 0.12), r * 0.06, 5, (0.84, 0.74, 0.84, 0.2), rim=(0.5, 0.34, 0.54))
    return top, ax


SHROOM_CAP = [(0.32, 0.19, 0.38), (0.42, 0.25, 0.5), (0.52, 0.34, 0.6), (0.68, 0.52, 0.72), (0.74, 0.6, 0.72), (0.58, 0.44, 0.6), (0.42, 0.3, 0.46)]
SHROOM_STEM = [(0.44, 0.37, 0.46), (0.64, 0.57, 0.65), (0.72, 0.65, 0.72)]


def sac(g, p, r):
    """Papery spore sac on a thread, freckled, a little light through the skin."""
    g.tube([p + Vector((0, 0, 0.04)), p + Vector((0, 0, -r * 0.5))], [r * 0.12, r * 0.16], 3, lambda t, a: (0.56, 0.42, 0.56, 0.0), tip=False)
    g.lathe(p, (0, 0, -1), [(0, r * 0.3), (r * 0.7, r * 0.75), (r, r * 1.7), (r * 0.6, r * 2.6), (0, r * 3.0)], 7,
            lambda k, a: (*ramp([(0.5, 0.36, 0.52), (0.68, 0.5, 0.62), (0.8, 0.64, 0.62), (0.6, 0.42, 0.52)], k), 0.3 * smooth(0.2, 0.7, k)), lines=7)


def spore_shroom(g, base, h, r, lean, sacs=5, sides=16, warts=5):
    prof = [(0.0, 0.42), (0.45, 0.36), (0.82, 0.16), (1.0, -0.1), (0.94, -0.14), (0.55, 0.02), (0.18, 0.04)]
    top, ax = capped(g, base, h, r, lean, prof, SHROOM_CAP, [0, 0, 0, 0.08, 0.2, 0.22, 0.1], SHROOM_STEM, sides=sides, gills=3, stem_r=0.165, warts=warts, stem_sides=8)
    f = g.u(0, 6)
    if r > 0.2:  # veil collar
        tear = [g.u(0.5, 1.4) for _ in range(10)]
        c = top - ax * h * 0.22
        g.grid([[c + polar(j * math.tau / 10, r * x, r * z * (tear[j] if q else 1)) for j in range(10)] for q, (x, z) in enumerate(((0.2, 0.1), (0.42, -0.16)))],
               [[(0.7, 0.6, 0.7, 0.0)] * 10, [(0.8, 0.7, 0.76, 0.08)] * 10], wrap=True, ref=c - UP)
    for k in range(sacs):
        a = f + k * math.tau / max(sacs, 1) + g.u(-0.2, 0.2)
        sac(g, top + polar(a, r * g.u(0.55, 0.78), -r * 0.02), r * g.u(0.13, 0.18))


LUMEN_CAP = [(0.24, 0.42, 0.4), (0.3, 0.54, 0.5), (0.36, 0.64, 0.58), (0.56, 0.78, 0.7), (0.6, 0.82, 0.74), (0.5, 0.74, 0.66), (0.34, 0.56, 0.5)]


def lumen_cap(g, base, h, r, lean, sides=10, open_=1.0):
    """Bell-shaped cap: dark crown, light gathering towards the pleated rim and under it."""
    k = open_
    prof = [(0.0, 0.95), (0.5, 0.78), (0.8, 0.36), (0.72 + 0.4 * k, -0.08), (0.66 + 0.36 * k, -0.06), (0.5, 0.18), (0.16, 0.3)]
    capped(g, base, h, r, lean, prof, LUMEN_CAP, [0.12, 0.2, 0.38, 0.75, 0.9, 0.8, 0.5], [(0.44, 0.44, 0.38), (0.68, 0.7, 0.6), (0.66, 0.76, 0.66)],
           sides=sides, gills=1, stem_r=0.2, stem_sides=5, wob=0.06, stem_segs=3)
