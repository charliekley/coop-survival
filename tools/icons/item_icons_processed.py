"""Pictograms for the processed base-building materials (docs/design/TECH_TREE.md), in the style of
item_icons.py, which merges these in: drawings(module) -> {item_id: fn(pen, color)}."""


def drawings(m):
    shade, ingot, OUTLINE, LINE, SS, P = m.shade, m.ingot, m.OUTLINE, m.LINE, m.SS, m.P

    def glass(p, c):
        p.poly([(24, 92), (42, 30), (104, 36), (88, 98)], c[:3] + (170,))
        p.poly([(30, 86), (44, 38), (58, 39), (44, 88)], (255, 255, 255, 150), line=False)
        p.line([(70, 46), (82, 50)], (255, 255, 255, 220), 3)

    def silicon(p, c):
        p.ellipse((22, 22, 106, 106), shade(c, -0.1))
        p.ellipse((30, 30, 98, 98), c, line=False)
        for x in range(40, 92, 12):
            p.line([(x, 34), (x, 94)], shade(c, 0.35), 2)
            p.line([(34, x), (94, x)], shade(c, 0.35), 2)

    def titanium_ingot(p, c):
        ingot(p, c)
        p.line([(48, 90), (90, 90)], shade(c, -0.4), 2)

    def titanium_plate(p, c):
        p.poly([(14, 68), (60, 36), (116, 54), (70, 90)], shade(c, 0.3))
        p.poly([(14, 68), (70, 90), (70, 102), (14, 80)], shade(c, -0.15))
        p.poly([(70, 90), (116, 54), (116, 66), (70, 102)], shade(c, -0.35))
        p.line([(40, 58), (86, 74)], shade(c, 0.6), 2)
        p.line([(52, 50), (98, 66)], shade(c, 0.6), 2)

    def biofuel(p, c):
        p.rect((34, 30, 94, 110), c, radius=8)
        p.rect((50, 16, 78, 30), (90, 95, 105, 255), radius=3)
        p.rect((42, 56, 86, 86), (235, 235, 225, 255), radius=3)
        p.poly([(64, 60), (76, 74), (64, 82), (52, 74)], shade(c, -0.3))

    def fertilizer(p, c):
        p.poly([(26, 110), (34, 40), (94, 40), (102, 110)], (205, 190, 150, 255))
        p.poly([(34, 40), (44, 24), (84, 24), (94, 40)], shade(c, 0.2))
        for x, y in [(50, 30), (64, 26), (76, 32)]:
            p.ellipse((x - 5, y - 4, x + 5, y + 4), shade(c, -0.2), line=False)
        p.line([(52, 86), (64, 64), (76, 86)], (80, 150, 70, 255), 5)

    def polymer(p, c):
        p.poly([(18, 80), (52, 40), (110, 50), (80, 96)], c)
        p.poly([(18, 80), (80, 96), (80, 106), (18, 90)], shade(c, -0.3))
        p.line([(34, 74), (60, 48)], shade(c, 0.6), 3)
        p.d.arc([70 * SS, 60 * SS, 120 * SS, 110 * SS], 180, 270, fill=OUTLINE, width=LINE)

    def battery_acid(p, c):
        p.halo((30, 50, 98, 116), c, 80)
        p.poly([(54, 16), (74, 16), (74, 46), (102, 104), (26, 104), (54, 46)], (220, 230, 235, 200))
        p.poly([(44, 70), (84, 70), (98, 100), (30, 100)], c, line=False)
        p.d.polygon(P((54, 16), (74, 16), (74, 46), (102, 104), (26, 104), (54, 46)), outline=OUTLINE, width=LINE)
        p.rect((50, 10, 78, 20), (90, 95, 105, 255), radius=2)

    def composite_plate(p, c):
        hexes = [(40, 50), (72, 50), (56, 76), (88, 76), (24, 76), (40, 102), (72, 102)]
        for i, (x, y) in enumerate(hexes):
            pts = [(x - 15, y), (x - 8, y - 13), (x + 8, y - 13), (x + 15, y), (x + 8, y + 13), (x - 8, y + 13)]
            p.poly(pts, shade(c, 0.15 - 0.08 * (i % 3)))

    def battery_cell(p, c):
        p.rect((36, 28, 92, 112), c, radius=8)
        p.rect((54, 16, 74, 28), (200, 200, 200, 255), radius=2)
        p.rect((36, 84, 92, 112), shade(c, -0.35), radius=8)
        p.poly([(68, 40), (52, 66), (64, 66), (58, 80), (76, 56), (64, 56)], (250, 240, 120, 255))

    def _cell(p, c, glow_on):
        if glow_on:
            p.halo((20, 16, 108, 116), c, 140)
        p.rect((38, 20, 90, 112), (70, 76, 88, 255), radius=10)
        p.rect((46, 30, 82, 102), c if glow_on else shade(c, -0.4), radius=6)
        p.rect((54, 10, 74, 22), (160, 165, 175, 255), radius=2)
        for y in (48, 66, 84):
            p.line([(50, y), (78, y)], shade(c, 0.5) if glow_on else shade(c, -0.6), 3)

    def power_cell(p, c):
        _cell(p, c, True)

    def power_cell_empty(p, c):
        _cell(p, c, False)

    def heat_core(p, c):
        p.halo((12, 12, 116, 116), c, 170)
        p.ellipse((30, 30, 98, 98), c)
        p.ellipse((44, 44, 84, 84), shade(c, 0.5), line=False)
        for a in range(0, 360, 60):
            import math
            x, y = 64 + math.cos(math.radians(a)) * 40, 64 + math.sin(math.radians(a)) * 40
            p.rect((x - 6, y - 6, x + 6, y + 6), (70, 70, 76, 255), radius=2)

    def umbral_alloy(p, c):
        p.halo((20, 40, 108, 100), (150, 110, 220, 255), 90)
        ingot(p, c)
        p.line([(30, 90), (96, 90)], (170, 130, 255, 255), 3)

    return {k: v for k, v in locals().items() if callable(v) and not k.startswith("_") and k not in ("shade", "ingot", "P")}
