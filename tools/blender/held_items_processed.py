"""Held models for the processed base-building materials (docs/design/TECH_TREE.md), same style and
conventions as held_items.py, which merges them in: builders(module) -> {item_id: fn(accent)}."""

import math


def builders(h):
    box, cyl, sphere, lathe, extrude, mat, mix, ring_band = h.box, h.cyl, h.sphere, h.lathe, h.extrude, h.mat, h.mix, h.ring_band

    def glass(accent):
        """A pane of glass with a bright edge."""
        mat("glass", accent, rough=0.08)
        box((0, 0.04, 0), (0.1, 0.08, 0.006), "glass", bevel=0.002)
        box((-0.03, 0.02, 0.0035), (0.008, 0.05, 0.001), "glow", bevel=0.0)

    def silicon(accent):
        """A silicon wafer: a thin disc with a grid of dies."""
        mat("wafer", accent, rough=0.2, metal=0.6)
        cyl((0, 0.04, -0.002), (0, 0.04, 0.002), 0.05, "wafer", verts=24, bevel=0.0)
        for i in range(-2, 3):
            box((i * 0.016, 0.04, 0.0025), (0.002, 0.08, 0.0008), "steel", bevel=0.0)
            box((0, 0.04 + i * 0.016, 0.0025), (0.08, 0.002, 0.0008), "steel", bevel=0.0)

    def _bar(accent, glow_line=False):
        mat("ingot", accent, rough=0.28, metal=0.85)
        box((0, 0.04, 0), (0.11, 0.05, 0.026), "ingot", bevel=0.006, segments=2)
        if glow_line:
            box((0, 0.04 - 0.026, 0.0), (0.09, 0.002, 0.004), "glow", bevel=0.0)

    def titanium_ingot(accent):
        """A bright machined titanium bar."""
        _bar(accent)

    def umbral_alloy(accent):
        """A dark alloy bar with a violet seam."""
        _bar(accent, True)

    def titanium_plate(accent):
        """A brushed titanium plate with countersunk corners."""
        mat("plate", accent, rough=0.25, metal=0.85)
        box((0, 0.04, 0), (0.12, 0.085, 0.006), "plate", bevel=0.002)
        for x in (-0.05, 0.05):
            for y in (0.006, 0.074):
                cyl((x, y, 0.002), (x, y, 0.0045), 0.004, "gunmetal", verts=8, bevel=0.0)

    def composite_plate(accent):
        """Hexagon chitin tiles bonded on a dark backing."""
        mat("tile", accent, rough=0.45)
        box((0, 0.04, -0.003), (0.11, 0.09, 0.004), "polymer", bevel=0.001)
        for i, (x, y) in enumerate(((-0.03, 0.02), (0.0, 0.02), (0.03, 0.02), (-0.015, 0.045), (0.015, 0.045), (-0.03, 0.07),
                                    (0.0, 0.07), (0.03, 0.07))):
            hexagon = [(x + math.cos(a) * 0.014, y + math.sin(a) * 0.014) for a in [k * math.pi / 3 for k in range(6)]]
            extrude(hexagon, 0.005, "tile", plane="XY", off=0.0015, bevel=0.001)

    def polymer(accent):
        """A folded sheet of tough plastic."""
        mat("poly", accent, rough=0.35)
        box((0, 0.04, 0), (0.1, 0.08, 0.004), "poly", bevel=0.0015)
        box((0.045, 0.04, 0.012), (0.01, 0.08, 0.024), "poly", bevel=0.003)

    def _canister(accent, label):
        lathe([(0.0, -0.05), (0.03, -0.05), (0.032, 0.035), (0.016, 0.05), (0.0, 0.05)], "accent", (0, 0.04, 0), verts=16)
        mat("label", label, rough=0.6)
        ring_band((0, 0.04, -0.005), 0.0325, 0.04, "label")
        cyl((0, 0.04, 0.05), (0, 0.04, 0.062), 0.012, "gunmetal", verts=10, bevel=0.002)

    def biofuel(accent):
        """A green fuel canister with a white label."""
        _canister(accent, h.WHITE)

    def fertilizer(accent):
        """A tied sack of spore compost."""
        mat("sack", (0.8, 0.74, 0.58), rough=0.9)
        sphere((0, 0.04, -0.005), (0.045, 0.04, 0.05), "sack", segments=12, rings=8)
        cyl((0, 0.04, 0.04), (0, 0.04, 0.06), 0.012, "sack", r2=0.02, verts=10, bevel=0.0)
        ring_band((0, 0.04, 0.042), 0.013, 0.006, "accent")

    def battery_acid(accent):
        """A conical lab flask of yellow electrolyte."""
        mat("flask", (0.85, 0.9, 0.92), rough=0.1)
        mat("acid", accent, rough=0.2, glow=0.6)
        lathe([(0.0, -0.045), (0.04, -0.045), (0.012, 0.025), (0.012, 0.05), (0.0, 0.05)], "flask", (0, 0.04, 0), verts=16)
        lathe([(0.0, -0.043), (0.038, -0.043), (0.024, -0.01), (0.0, -0.01)], "acid", (0, 0.04, 0.001), verts=16)
        cyl((0, 0.04, 0.05), (0, 0.04, 0.058), 0.014, "gunmetal", verts=10, bevel=0.0)

    def battery_cell(accent):
        """A rechargeable cell: painted body, dark base, steel terminal."""
        cyl((0, 0.04, -0.045), (0, 0.04, 0.035), 0.022, "accent", verts=16, bevel=0.002)
        cyl((0, 0.04, -0.05), (0, 0.04, -0.03), 0.0225, "accent_dark", verts=16, bevel=0.002)
        cyl((0, 0.04, 0.035), (0, 0.04, 0.045), 0.008, "steel", verts=10, bevel=0.001)
        box((0, 0.04 - 0.022, 0.0), (0.008, 0.002, 0.03), "glow", bevel=0.0)

    def _power_cell(accent, charged):
        box((0, 0.04, 0), (0.05, 0.05, 0.1), "gunmetal", bevel=0.006, segments=2)
        mat("core", accent, rough=0.3, glow=4.0 if charged else 0.0)
        for side in (-1, 1):
            box((0, 0.04 + side * 0.0255, 0.0), (0.032, 0.004, 0.075), "core", bevel=0.0)
        cyl((0, 0.04, 0.05), (0, 0.04, 0.062), 0.012, "steel", verts=10, bevel=0.002)

    def power_cell(accent):
        """A charged power cell: glowing core windows in an armoured case."""
        _power_cell(accent, True)

    def power_cell_empty(accent):
        """A depleted power cell: the same case, core windows dark."""
        _power_cell(accent, False)

    def heat_core(accent):
        """A glowing magmatite sphere caged in steel bands."""
        mat("hot", accent, rough=0.4, glow=5.0)
        sphere((0, 0.04, 0), (0.035, 0.035, 0.035), "hot", segments=14, rings=8)
        for rot in ((0, 0, 0), (math.pi / 2, 0, 0), (0, math.pi / 2, 0)):
            h.torus((0, 0.04, 0), 0.037, 0.004, "gunmetal", rot=rot, seg=18, mseg=5)

    def _gas_bottle(accent, full):
        """Gas bottle: ivory steel body, a wide coloured band, a caged valve and an orange handle."""
        mat("ivory", (0.81, 0.86, 0.83), rough=0.45)
        mat("band", accent if full else (0.27, 0.38, 0.46), rough=0.4)
        mat("signal", (1.0, 0.45, 0.16), rough=0.5)
        lathe([(0.0, -0.07), (0.03, -0.07), (0.036, -0.062), (0.036, 0.045), (0.028, 0.062), (0.013, 0.07), (0.0, 0.07)],
              "ivory", (0, 0.04, 0), verts=18)
        ring_band((0, 0.04, -0.01), 0.0366, 0.05, "band", verts=18)
        for z in (-0.04, 0.02):
            ring_band((0, 0.04, z), 0.0375, 0.006, "gunmetal", verts=18)
        cyl((0, 0.04, 0.066), (0, 0.04, 0.088), 0.01, "steel", verts=10, bevel=0.002)
        box((0, 0.04, 0.092), (0.05, 0.012, 0.009), "signal", bevel=0.003)
        if full:
            box((0, 0.04 - 0.0375, -0.01), (0.01, 0.002, 0.034), "glow", bevel=0.0)

    def gas_canister(accent):
        _gas_bottle(accent, False)

    def argon_canister(accent):
        _gas_bottle(accent, True)

    def methane_canister(accent):
        _gas_bottle(accent, True)

    def vapor_canister(accent):
        _gas_bottle(accent, True)

    out = dict(gas_canister=gas_canister, argon_canister=argon_canister, methane_canister=methane_canister,
               vapor_canister=vapor_canister,
               glass=glass, silicon=silicon, titanium_ingot=titanium_ingot, umbral_alloy=umbral_alloy,
               titanium_plate=titanium_plate, composite_plate=composite_plate, polymer=polymer, biofuel=biofuel,
               fertilizer=fertilizer, battery_acid=battery_acid, battery_cell=battery_cell, power_cell=power_cell,
               power_cell_empty=power_cell_empty, heat_core=heat_core)
    del mix
    return out
