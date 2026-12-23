"""Pictograms for the side-grade gear and the expedition kit, in the style of item_icons.py, which merges
these in: drawings(module) -> {item_id: fn}. Shapes follow tools/blender/held_items_variants.py."""
import math

IVORY = (222, 217, 203, 255)
DARK = (52, 57, 66, 255)
STEEL = (170, 176, 186, 255)
SAFETY = (235, 112, 40, 255)


def drawings(m):
    shade = m.shade

    def light_pick(p, c):
        p.thick((30, 108), (74, 44), 8, DARK)
        p.thick((30, 108), (50, 79), 10, c)
        p.poly([(74, 26), (98, 40), (112, 66), (112, 84), (98, 62), (82, 50), (66, 44)], STEEL)
        p.poly([(74, 26), (66, 44), (46, 36), (52, 24)], c)
        p.ellipse((66, 30, 82, 46), IVORY)

    def heavy_pick(p, c):
        p.thick((26, 112), (74, 46), 13, DARK)
        p.poly([(40, 26), (62, 10), (82, 40), (60, 55)], STEEL)
        p.poly([(60, 14), (84, 4), (112, 48), (88, 60)], DARK)
        p.poly([(56, 14), (68, 8), (94, 54), (82, 62)], c)
        p.poly([(92, 44), (108, 34), (122, 78), (112, 88)], STEEL)

    def harvest_sickle(p, c):
        p.thick((26, 112), (50, 84), 14, DARK)
        p.ellipse((18, 104, 34, 120), c)
        outer, inner = [], []
        for i in range(15):
            a = math.radians(140 + i * 15.5)
            w = 17 * (1 - i / 14.0)
            outer.append((70 + math.cos(a) * 44, 54 + math.sin(a) * 44))
            inner.append((70 + math.cos(a) * (44 - w), 54 + math.sin(a) * (44 - w)))
        p.poly(outer + inner[::-1], (205, 214, 212, 255))
        p.rect((40, 72, 58, 88), IVORY, radius=3)

    def wide_scanner(p, c):
        p.halo((2, 0, 126, 62), c, 110)
        p.rect((52, 86, 76, 120), DARK, radius=4)
        p.poly([(38, 96), (90, 96), (94, 66), (120, 42), (106, 24), (64, 14), (22, 24), (8, 42), (34, 66)], IVORY)
        for i in range(5):
            a = (i - 2) * 0.42
            x, y = 64 + math.sin(a) * 54, 70 - math.cos(a) * 50
            p.ellipse((x - 7, y - 7, x + 7, y + 7), c)
        p.rect((42, 58, 86, 88), (12, 40, 46, 255), radius=4)
        for i in range(5):
            hgt = 14 - abs(i - 2) * 3
            p.rect((47 + i * 7, 73 - hgt * 0.7, 51 + i * 7, 73 + hgt * 0.7), c, radius=1, line=False)

    def long_scanner(p, c):
        p.poly([(36, 88), (52, 82), (62, 112), (46, 118)], DARK)
        p.thick((20, 90), (60, 66), 26, IVORY)
        p.thick((58, 67), (92, 47), 15, DARK)
        p.poly([(88, 40), (104, 20), (120, 48), (96, 56)], IVORY)
        p.line([(103, 21), (120, 48)], c, 7)
        p.thick((28, 66), (52, 52), 9, DARK)
        p.halo((92, 6, 126, 60), c, 120)
        p.line([(26, 88), (52, 72)], c, 4)

    def rebreather_tank(p, c):
        p.d.arc(m.P((40, 6), (92, 56)), 150, 395, fill=m.OUTLINE, width=int(13 * m.SS))
        p.d.arc(m.P((43, 9), (89, 53)), 150, 395, fill=DARK, width=int(8 * m.SS))
        p.rect((34, 40, 94, 112), IVORY, radius=22)
        p.rect((34, 68, 94, 82), c, radius=1)
        p.rect((28, 98, 100, 116), DARK, radius=5)
        p.ellipse((54, 50, 74, 70), (12, 40, 46, 255))
        p.line([(64, 60), (70, 55)], shade(c, 0.4), 3)

    def twin_tank(p, c):
        p.rect((8, 34, 120, 42), DARK, radius=2)
        for x in (18, 68):
            p.rect((x + 14, 8, x + 28, 22), STEEL, radius=2)
            p.rect((x, 18, x + 42, 118), IVORY, radius=16)
            p.rect((x, 44, x + 42, 54), c, radius=1)
            p.rect((x, 84, x + 42, 96), DARK, radius=1, line=False)
        p.rect((52, 62, 76, 100), DARK, radius=4)
        for i in range(3):
            p.rect((57, 68 + i * 9, 71, 73 + i * 9), shade(c, 0.4), radius=1, line=False)

    def scute_harness(p, c):
        p.line([(34, 12), (22, 116)], DARK, 11)
        p.line([(94, 12), (106, 116)], DARK, 11)
        for i in range(4):
            y = 92 - i * 24
            w = 38 - abs(i - 1.5) * 3
            p.poly([(64 - w, y - 8), (64, y - 16), (64 + w, y - 8), (64 + w * 0.88, y + 16), (64, y + 26), (64 - w * 0.88, y + 16)],
                   shade(c, 0.12 * (i - 1)))
            p.line([(64, y - 8), (64, y + 18)], shade(c, -0.4), 2.5)
        p.rect((52, 106, 76, 122), IVORY, radius=3)

    def _kit(p, body, lit):
        p.line([(46, 38), (46, 20), (82, 20), (82, 38)], DARK, 8)
        p.rect((18, 36, 110, 104), body, radius=6)
        p.rect((8, 32, 28, 108), SAFETY, radius=7)
        p.rect((100, 32, 120, 108), SAFETY, radius=7)
        for y in (46, 94):
            p.line([(30, y), (98, y)], STEEL, 4)
        p.rect((40, 56, 88, 84), DARK, radius=4)
        for i in range(4):
            p.rect((45 + i * 10, 61, 52 + i * 10, 79), (150, 232, 214, 255) if i < lit else (84, 90, 98, 255), radius=1, line=False)

    def expedition_kit(p, c):
        _kit(p, IVORY, 4)

    def expedition_kit_spent(p, c):
        _kit(p, (150, 147, 138, 255), 1)

    def recon_drone(p, c):
        p.halo((44, 74, 84, 116), c, 130)
        p.thick((30, 40), (98, 40), 9, DARK)
        p.thick((34, 84), (94, 84), 9, DARK)
        for x, y in ((26, 40), (102, 40), (30, 86), (98, 86)):
            p.ellipse((x - 21, y - 21, x + 21, y + 21), IVORY)
            p.ellipse((x - 14, y - 14, x + 14, y + 14), DARK, line=False)
            p.line([(x - 11, y - 6), (x + 11, y + 6)], STEEL, 4)
            p.ellipse((x - 4, y - 4, x + 4, y + 4), SAFETY, line=False)
        p.poly([(56, 10), (72, 10), (82, 38), (82, 88), (74, 104), (54, 104), (46, 88), (46, 38)], IVORY)
        p.rect((55, 34, 73, 66), SAFETY, radius=3)
        p.ellipse((51, 80, 77, 106), DARK)
        p.ellipse((58, 87, 70, 99), c, line=False)

    return {k: v for k, v in locals().items() if callable(v) and not k.startswith("_") and k not in ("shade",)}
