"""Held models for the side-grade gear (docs/ARCHITECTURE.md, "Side-grades") and the expedition kit, same
style and conventions as held_items.py, which merges them in: builders(module) -> {item_id: fn(accent)}.
Each reads as a different silhouette from the tool it stands in for, not a repaint of it."""

import math

import livery

IVORY = livery.CERAMIC
SAFETY = livery.ORANGE


def builders(h):
    box, cyl, lathe, extrude, mat, mix, ring_band = h.box, h.cyl, h.lathe, h.extrude, h.mat, h.mix, h.ring_band
    torus = h.torus

    def _shaft(y0, y1, r, wraps, wrap_mat):
        cyl((0, y0, 0), (0, y1, 0), r, "gunmetal", r2=r * 0.92)
        cyl((0, y0 - 0.022, 0), (0, y0, 0), r * 1.3, "steel", r2=r * 1.15, bevel=0.003)
        for i in range(wraps):
            y = y0 + 0.012 + i * 0.021
            cyl((0, y, -0.0015), (0, y + 0.018, 0.0015), r * 1.24, wrap_mat, verts=10, bevel=0.003, cap=False)

    def light_pick(accent):
        """Chipper pick: a short skeleton handle and one slim curved beak, no hammer face."""
        mat("wrap", accent, rough=0.85)
        mat("ivory", IVORY, rough=0.5)
        _shaft(-0.055, 0.3, 0.0115, 6, "wrap")
        yc = 0.285
        box((0, yc, 0.0), (0.024, 0.04, 0.046), "ivory", bevel=0.006)

        def beak(co):
            k = max(0.0, min(1.0, (-co.z - 0.02) / 0.16))
            co.x *= 1.0 - 0.7 * k
            return co
        extrude([(yc + 0.014, -0.018), (yc + 0.018, -0.07), (yc + 0.006, -0.125), (yc - 0.03, -0.178),
                 (yc - 0.016, -0.12), (yc - 0.002, -0.07), (yc - 0.012, -0.018)], 0.016, "steel", bevel=0.002, shape=beak)
        # A bent-back tail for balance, with a hole through it.
        extrude([(yc - 0.012, 0.018), (yc + 0.013, 0.018), (yc + 0.004, 0.066), (yc - 0.012, 0.07)], 0.012, "accent", bevel=0.002)
        cyl((-0.014, yc, 0.0), (0.014, yc, 0.0), 0.006, "steel", verts=8, bevel=0.001)
        for x in (-0.0125, 0.0125):
            box((x, yc - 0.013, 0.0), (0.0015, 0.004, 0.026), "glow", bevel=0.0)

    def heavy_pick(accent):
        """Breaker maul: a long thick haft, a block head with a wedge one side and a ribbed face the other."""
        mat("wrap", (0.2, 0.19, 0.18), rough=0.9)
        mat("ivory", IVORY, rough=0.5)
        _shaft(-0.07, 0.44, 0.0175, 10, "wrap")
        yc = 0.42
        box((0, yc, 0), (0.06, 0.088, 0.1), "gunmetal", bevel=0.008)
        for z in (-0.046, 0.046):
            box((0, yc, z), (0.066, 0.094, 0.014), "accent", bevel=0.004)
        box((0, yc + 0.047, 0), (0.04, 0.008, 0.06), "ivory", bevel=0.003)

        def wedge(co):
            k = max(0.0, min(1.0, (-co.z - 0.05) / 0.13))
            co.x *= 1.0 - 0.72 * k
            return co
        extrude([(yc + 0.036, -0.05), (yc + 0.03, -0.12), (yc - 0.004, -0.19), (yc - 0.02, -0.19), (yc - 0.03, -0.12),
                 (yc - 0.036, -0.05)], 0.052, "steel", bevel=0.004, shape=wedge)
        box((0, yc, 0.08), (0.056, 0.082, 0.056), "steel", bevel=0.006)
        for i in range(3):
            box((0, yc - 0.024 + i * 0.024, 0.11), (0.05, 0.013, 0.01), "gunmetal", bevel=0.002)
        for x in (-0.031, 0.031):
            for y in (-0.024, 0.024):
                cyl((x * 0.94, yc + y, 0), (x * 1.1, yc + y, 0), 0.007, "steel", verts=8, bevel=0.001)
            box((x, yc, 0.0), (0.0025, 0.022, 0.008), "glow", bevel=0.0)

    def harvest_sickle(accent):
        """Harvest sickle: a hooked blade sweeping forward from a rubber grip, with a catch comb behind it."""
        mat("blade", (0.72, 0.76, 0.74), rough=0.25, metal=0.8)
        mat("ivory", IVORY, rough=0.5)
        extrude([(-0.075, 0.013), (0.055, 0.014), (0.055, -0.016), (0.03, -0.019), (0.008, -0.013), (-0.016, -0.019),
                 (-0.045, -0.013), (-0.075, -0.018)], 0.026, "rubber", bevel=0.006)
        box((0, -0.08, -0.002), (0.028, 0.014, 0.034), "accent", bevel=0.005)
        box((0, 0.064, -0.001), (0.024, 0.024, 0.04), "ivory", bevel=0.005)
        box((0, 0.082, -0.001), (0.018, 0.012, 0.03), "gunmetal", bevel=0.003)
        # Hook: outer arc and inner arc in the swing plane, opening downwards.
        cy, cz, steps = 0.19, -0.07, 11
        outer, inner = [], []
        for i in range(steps + 1):
            t = i / steps
            a = math.radians(140 - 175 * t)
            w = 0.026 * (1.0 - t) ** 0.7
            outer.append((cy + math.cos(a) * 0.118, cz + math.sin(a) * 0.118))
            inner.append((cy + math.cos(a) * (0.118 - w), cz + math.sin(a) * (0.118 - w)))
        extrude(outer + inner[-2::-1], 0.0055, "blade", bevel=0.001, segments=1)
        extrude([(0.08, 0.012), (0.1, 0.012), (0.112, -0.0), (0.105, -0.012), (0.08, -0.012)], 0.012, "gunmetal", bevel=0.002)
        for i in range(4):
            a = math.radians(118 - i * 22)
            c = (cy + math.cos(a) * 0.123, cz + math.sin(a) * 0.123)
            box((0, c[0], c[1]), (0.009, 0.007, 0.014), "accent", bevel=0.001, rot=(a - math.pi / 2, 0, 0))

    def _scan_grip():
        mat("ivory", IVORY, rough=0.5)
        box((0, -0.005, -0.05), (0.034, 0.042, 0.1), "rubber", bevel=0.01, rot=(-0.18, 0, 0))
        for i in range(3):
            box((0, 0.018, -0.03 - i * 0.022), (0.03, 0.008, 0.012), "rubber", bevel=0.003, rot=(-0.18, 0, 0))

    def wide_scanner(accent):
        """Wide-band scanner: a flat fan of five receivers, wider than it is long, over a wide strip screen."""
        mat("screen", mix(accent, (0, 0, 0), 0.78), rough=0.2, glow=0.8)
        _scan_grip()
        extrude([(-0.055, -0.05), (0.055, -0.05), (0.06, 0.03), (0.125, 0.09), (0.115, 0.13), (0.0, 0.155),
                 (-0.115, 0.13), (-0.125, 0.09), (-0.06, 0.03)], 0.05, "ivory", plane="XY", off=0.03, bevel=0.008, segments=3)
        extrude([(-0.045, -0.04), (0.045, -0.04), (0.05, 0.03), (0.105, 0.09), (0.0, 0.13), (-0.105, 0.09), (-0.05, 0.03)],
                0.02, "polymer", plane="XY", off=0.0, bevel=0.004)
        box((0, -0.005, 0.058), (0.094, 0.066, 0.008), "polymer", bevel=0.003)
        box((0, -0.005, 0.0625), (0.082, 0.054, 0.003), "screen", bevel=0.0)
        for i in range(5):          # a bar per receiver
            box((-0.03 + i * 0.015, -0.016 + (2 - abs(i - 2)) * 0.004, 0.0645), (0.006, 0.02 + (2 - abs(i - 2)) * 0.008, 0.002),
                "glow", bevel=0.0)
        for i in range(5):
            a = (i - 2) * 0.42
            d = (math.sin(a), math.cos(a))
            p = (math.sin(a) * 0.128, 0.018 + math.cos(a) * 0.122)
            cyl((p[0], p[1], 0.03), (p[0] + d[0] * 0.02, p[1] + d[1] * 0.02, 0.03), 0.017, "gunmetal", verts=10, bevel=0.002)
            cyl((p[0] + d[0] * 0.018, p[1] + d[1] * 0.018, 0.03), (p[0] + d[0] * 0.023, p[1] + d[1] * 0.023, 0.03), 0.011,
                "glow", verts=10, bevel=0.0)
        for x in (-0.05, 0.05):
            box((x, 0.062, 0.056), (0.03, 0.006, 0.003), "accent", bevel=0.0, rot=(0, 0, 0.72 if x > 0 else -0.72))

    def long_scanner(accent):
        """Longsight scanner: a long shrouded barrel with a big front lens and a shoulder-high eyepiece."""
        mat("screen", mix(accent, (0, 0, 0), 0.75), rough=0.2, glow=0.8)
        _scan_grip()
        extrude([(-0.07, 0.004), (0.09, 0.004), (0.11, 0.02), (0.11, 0.06), (0.06, 0.072), (-0.055, 0.072), (-0.075, 0.05)],
                0.066, "ivory", bevel=0.009, segments=3)
        for x in (-0.0335, 0.0335):
            box((x, 0.02, 0.038), (0.003, 0.11, 0.012), "accent", bevel=0.001)
        cyl((0, 0.1, 0.042), (0, 0.27, 0.042), 0.024, "gunmetal", verts=16, bevel=0.002)
        for i in range(4):
            cyl((0, 0.135 + i * 0.03, 0.042), (0, 0.147 + i * 0.03, 0.042), 0.0275, "polymer", verts=16, bevel=0.002)
        cyl((0, 0.262, 0.042), (0, 0.32, 0.042), 0.028, "ivory", r2=0.038, verts=16, bevel=0.003)
        cyl((0, 0.318, 0.042), (0, 0.332, 0.042), 0.04, "accent", verts=16, bevel=0.003)
        cyl((0, 0.33, 0.042), (0, 0.334, 0.042), 0.03, "glow", verts=16, bevel=0.0)
        # Narrow screen on the back, and a sighting rail on top.
        box((0, -0.078, 0.04), (0.046, 0.008, 0.04), "polymer", bevel=0.003, rot=(-0.25, 0, 0))
        box((0, -0.083, 0.041), (0.036, 0.003, 0.03), "screen", bevel=0.0, rot=(-0.25, 0, 0))
        torus((0, -0.085, 0.041), 0.009, 0.0012, "glow", rot=(math.pi / 2 - 0.25, 0, 0), seg=12, mseg=4)
        box((0, 0.02, 0.078), (0.016, 0.1, 0.01), "gunmetal", bevel=0.002)
        cyl((0, -0.035, 0.092), (0, 0.055, 0.092), 0.0125, "gunmetal", verts=12, bevel=0.002)
        cyl((0, 0.053, 0.092), (0, 0.058, 0.092), 0.009, "glow", verts=10, bevel=0.0)
        # Folded bipod legs under the barrel.
        for x in (-0.014, 0.014):
            cyl((x, 0.245, 0.016), (x * 1.3, 0.12, 0.008), 0.0042, "steel", verts=6, bevel=0.0)

    def rebreather_tank(accent):
        """Rebreather flask: one stubby bottle in a recycler collar, with a looped breathing hose."""
        mat("ivory", IVORY, rough=0.5)
        h._tank(0.0, 0.044, 0.125, "ivory")
        ring_band((0, 0.05, -0.012), 0.0448, 0.026, "accent", verts=18)
        cyl((0, 0.05, -0.066), (0, 0.05, -0.05), 0.05, "gunmetal", verts=18, bevel=0.004)
        for i in range(6):
            a = i * math.tau / 6
            box((math.cos(a) * 0.049, 0.05 + math.sin(a) * 0.049, -0.03), (0.007, 0.007, 0.05), "polymer", bevel=0.001, rot=(0, 0, a))
        torus((0.012, 0.05, 0.085), 0.034, 0.0075, "rubber", rot=(math.pi / 2, 0, 0), seg=18, mseg=6)
        cyl((-0.026, 0.05, 0.074), (-0.026, 0.05, 0.096), 0.011, "steel", verts=10, bevel=0.002)
        cyl((0, 0.007, 0.02), (0, -0.002, 0.02), 0.013, "gunmetal", verts=12, bevel=0.002)
        cyl((0, 0.0, 0.02), (0, -0.004, 0.02), 0.009, "glow", verts=12, bevel=0.0)

    def twin_tank(accent):
        """Twin-bottle rig: two long bottles in a welded frame with a carry bar, clearly heavy."""
        mat("ivory", IVORY, rough=0.5)
        for cx in (-0.045, 0.045):
            h._tank(cx, 0.041, 0.25, "ivory")
            ring_band((cx, 0.05, 0.05), 0.0418, 0.02, "accent", verts=18)
            ring_band((cx, 0.05, -0.062), 0.0418, 0.034, "polymer", verts=18)
        for z in (-0.09, 0.005, 0.08):
            box((0, 0.05, z), (0.18, 0.02, 0.012), "gunmetal", bevel=0.003)
        for x in (-0.089, 0.089):
            box((x, 0.05, 0.0), (0.009, 0.026, 0.23), "gunmetal", bevel=0.003)
        cyl((-0.089, 0.05, 0.125), (0.089, 0.05, 0.125), 0.008, "rubber", verts=10, bevel=0.002)
        for x in (-0.089, 0.089):
            cyl((x, 0.05, 0.1), (x, 0.05, 0.128), 0.007, "gunmetal", verts=8, bevel=0.0)
        box((0, 0.012, 0.03), (0.034, 0.014, 0.05), "polymer", bevel=0.003)
        for i in range(3):
            box((0, 0.0045, 0.017 + i * 0.013), (0.022, 0.002, 0.007), "glow", bevel=0.0)

    def scute_harness(accent):
        """Scute harness: a rolled strap frame with four overlapping shell plates and an ivory buckle."""
        mat("shell", accent, rough=0.42)
        mat("ivory", IVORY, rough=0.5)
        box((0, 0.062, 0), (0.105, 0.012, 0.19), "polymer", bevel=0.005)
        for x in (-0.052, 0.052):
            box((x, 0.05, 0.0), (0.014, 0.034, 0.215), "rubber", bevel=0.005)
        for i in range(4):          # each plate laps the one below
            z = -0.072 + i * 0.047
            w = 0.052 - abs(i - 1.6) * 0.004
            extrude([(-w, z - 0.03), (0.0, z - 0.042), (w, z - 0.03), (w * 0.94, z + 0.022), (0.0, z + 0.032), (-w * 0.94, z + 0.022)],
                    0.011, "shell", plane="XZ", off=0.044 - i * 0.004, bevel=0.0035)
            box((0, 0.037 - i * 0.004, z - 0.004), (0.006, 0.006, 0.042), "accent_dark", bevel=0.002)
        box((0, 0.034, -0.112), (0.044, 0.014, 0.024), "ivory", bevel=0.004)
        box((0, 0.026, -0.112), (0.02, 0.003, 0.004), "glow", bevel=0.0)
        torus((0, 0.055, 0.115), 0.022, 0.005, "rubber", rot=(math.pi / 2, 0, 0), seg=14, mseg=5)

    def _kit(accent, charged):
        """Expedition kit: a cylindrical ivory case with orange end caps, folded struts and a carry handle."""
        mat("ivory", IVORY if charged else (0.62, 0.61, 0.58), rough=0.5)
        mat("safety", SAFETY, rough=0.5)
        cyl((-0.1, 0.045, 0), (0.1, 0.045, 0), 0.056, "ivory", verts=18, bevel=0.004)
        for x in (-1, 1):
            cyl((x * 0.098, 0.045, 0), (x * 0.118, 0.045, 0), 0.06, "safety", verts=18, bevel=0.005)
            cyl((x * 0.117, 0.045, 0), (x * 0.123, 0.045, 0), 0.03, "gunmetal", verts=12, bevel=0.002)
            cyl((x * 0.045, 0.045, 0), (x * 0.057, 0.045, 0), 0.0585, "gunmetal", verts=18, bevel=0.002)
        for i in range(4):          # folded shelter ribs strapped along the case
            a = math.radians(30 + i * 100)
            y, z = 0.045 + math.cos(a) * 0.059, math.sin(a) * 0.059
            cyl((-0.092, y, z), (0.092, y, z), 0.0055, "steel", verts=6, bevel=0.0)
        for x in (-0.05, 0.05):
            box((x, 0.045, 0.066), (0.012, 0.014, 0.03), "gunmetal", bevel=0.002)
        cyl((-0.056, 0.045, 0.084), (0.056, 0.045, 0.084), 0.009, "rubber", verts=10, bevel=0.002)
        box((0, -0.011, 0.004), (0.06, 0.008, 0.036), "polymer", bevel=0.003)
        for i in range(4):
            box((-0.021 + i * 0.014, -0.0155, 0.004), (0.009, 0.002, 0.022), "glow" if charged or i == 0 else "gunmetal", bevel=0.0)

    def expedition_kit(accent):
        """The packed field shelter, all four charge bars lit."""
        _kit(accent, True)

    def expedition_kit_spent(accent):
        """The same case after a deployment: dulled, one bar left."""
        _kit(accent, False)

    def recon_drone(accent):
        """The Petrel, held by the belly like a bird about to be let go. Follows tools/blender/drone.py at 0.6."""
        mat("ivory", IVORY, rough=0.5)
        mat("safety", SAFETY, rough=0.5)
        mat("eye", (0.3, 0.95, 0.85), rough=0.2, glow=3.0)
        box((0, 0.06, 0.055), (0.1, 0.28, 0.066), "ivory", bevel=0.024, segments=2)
        box((0, 0.05, 0.022), (0.07, 0.17, 0.02), "polymer", bevel=0.006)
        cyl((0, 0.05, -0.05), (0, 0.05, 0.02), 0.016, "rubber", verts=12, bevel=0.004)
        box((0, 0.03, 0.09), (0.056, 0.1, 0.006), "gunmetal", bevel=0.002)
        box((0, -0.03, 0.09), (0.05, 0.022, 0.006), "polymer", bevel=0.001)
        for i in range(4):
            box((-0.0165 + i * 0.011, -0.03, 0.0935), (0.007, 0.012, 0.0015), "eye", bevel=0.0)
        cyl((0, 0.19, 0.045), (0, 0.222, 0.045), 0.024, "gunmetal", verts=14, bevel=0.003)
        cyl((0, 0.221, 0.045), (0, 0.226, 0.045), 0.014, "eye", verts=12, bevel=0.0)
        box((0, -0.095, 0.1), (0.008, 0.045, 0.045), "safety", bevel=0.003)
        for x, y in ((-0.135, 0.135), (0.135, 0.135), (-0.12, -0.035), (0.12, -0.035)):
            s = 1 if x > 0 else -1
            torus((x, y, 0.055), 0.07, 0.009, "ivory", seg=16, mseg=5)
            cyl((x, y, 0.042), (x, y, 0.062), 0.013, "gunmetal", verts=10, bevel=0.002)
            box((x, y, 0.06), (0.126, 0.014, 0.003), "polymer", bevel=0.0, rot=(0, 0, 0.6 * s))
            box((x - s * 0.05, y, 0.046), (0.085, 0.018, 0.012), "gunmetal", bevel=0.002)
            box((x + s * 0.078, y, 0.055), (0.005, 0.04, 0.013), "safety", bevel=0.001)
        # The grip is the origin; a bit smaller than life, or it hides the ground ahead.
        from mathutils import Matrix
        for o in h.PARTS:
            o.data.transform(o.matrix_world)
            o.matrix_world = Matrix.Identity(4)
            o.data.transform(Matrix.Scale(0.78, 4) @ Matrix.Translation((0, -0.05, 0.02)))

    return {"recon_drone": recon_drone, "light_pick": light_pick, "heavy_pick": heavy_pick, "harvest_sickle": harvest_sickle,
            "wide_scanner": wide_scanner, "long_scanner": long_scanner, "rebreather_tank": rebreather_tank,
            "twin_tank": twin_tank, "scute_harness": scute_harness, "expedition_kit": expedition_kit,
            "expedition_kit_spent": expedition_kit_spent}
