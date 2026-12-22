"""Draws a simple flat pictogram for every item into assets/icons/items/<id>.png.

    python3 tools/icons/item_icons.py            # all items
    python3 tools/icons/item_icons.py pickaxe    # just some

Pictures are placeholders in one style: chunky shapes, a dark outline, one highlight. Each item's
accent colour comes from its `color` in data/items/<id>.tres. Drawn at 4x and downsampled.
Replace any PNG with real art later; the item keeps its icon_path.
"""
import math
import os
import re
import sys

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ITEMS_DIR = os.path.join(ROOT, "data", "items")
OUT_DIR = os.path.join(ROOT, "assets", "icons", "items")
SIZE = 128
SS = 4                      # supersampling
C = SIZE * SS               # canvas size
OUTLINE = (14, 20, 26, 255)
LINE = 9                    # outline width on the canvas
GLOW_BLUR = 18


def item_color(item_id):
    text = open(os.path.join(ITEMS_DIR, item_id + ".tres")).read()
    m = re.search(r"^color = Color\(([^)]*)\)", text, re.M)
    if not m:
        return (200, 200, 200)
    r, g, b = [float(x) for x in m.group(1).split(",")[:3]]
    return (int(r * 255), int(g * 255), int(b * 255))


def shade(col, k):
    """k > 0 lightens toward white, k < 0 darkens toward black."""
    if k >= 0:
        return tuple(int(c + (255 - c) * k) for c in col[:3]) + (255,)
    return tuple(int(c * (1 + k)) for c in col[:3]) + (255,)


def P(*pts):
    """Points given on a 0..128 grid -> canvas coordinates."""
    return [(x * SS, y * SS) for x, y in pts]


class Pen:
    def __init__(self):
        self.img = Image.new("RGBA", (C, C), (0, 0, 0, 0))
        self.glow = Image.new("RGBA", (C, C), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)
        self.g = ImageDraw.Draw(self.glow)

    def poly(self, pts, fill, line=True):
        self.d.polygon(P(*pts), fill=fill, outline=OUTLINE if line else None, width=LINE if line else 0)

    def ellipse(self, box, fill, line=True):
        x0, y0, x1, y1 = box
        self.d.ellipse([x0 * SS, y0 * SS, x1 * SS, y1 * SS], fill=fill, outline=OUTLINE if line else None,
                       width=LINE if line else 0)

    def rect(self, box, fill, radius=3, line=True):
        x0, y0, x1, y1 = box
        self.d.rounded_rectangle([x0 * SS, y0 * SS, x1 * SS, y1 * SS], radius * SS, fill=fill,
                                 outline=OUTLINE if line else None, width=LINE if line else 0)

    def line(self, pts, fill, width=3):
        self.d.line(P(*pts), fill=fill, width=int(width * SS), joint="curve")

    def thick(self, a, b, width, fill):
        """A bar from a to b with an outline (handles, blades)."""
        ax, ay = a
        bx, by = b
        dx, dy = bx - ax, by - ay
        n = math.hypot(dx, dy) or 1.0
        ox, oy = -dy / n * width / 2, dx / n * width / 2
        self.poly([(ax + ox, ay + oy), (bx + ox, by + oy), (bx - ox, by - oy), (ax - ox, ay - oy)], fill)

    def halo(self, box, col, alpha=170):
        x0, y0, x1, y1 = box
        self.g.ellipse([x0 * SS, y0 * SS, x1 * SS, y1 * SS], fill=col[:3] + (alpha,))

    def finish(self, path):
        glow = self.glow.filter(ImageFilter.GaussianBlur(GLOW_BLUR))
        out = Image.alpha_composite(glow, self.img)
        out = out.resize((SIZE, SIZE), Image.LANCZOS)
        out.save(path)


# --- shared shapes ---------------------------------------------------------------------------------

def rock(p, base, flecks=None, fleck_col=None):
    pts = [(22, 84), (30, 52), (52, 34), (82, 36), (104, 56), (108, 86), (88, 102), (40, 104)]
    p.poly(pts, base)
    p.poly([(30, 52), (52, 34), (82, 36), (70, 56), (42, 62)], shade(base, 0.25), line=False)
    p.poly([(88, 102), (108, 86), (104, 56), (90, 78), (70, 96)], shade(base, -0.3), line=False)
    p.d.polygon(P(*pts), outline=OUTLINE, width=LINE)
    for (x, y, r) in flecks or []:
        p.poly([(x - r, y), (x, y - r), (x + r, y), (x, y + r)], fleck_col)


def ingot(p, col):
    p.poly([(16, 82), (40, 54), (112, 54), (100, 82)], shade(col, 0.3))
    p.poly([(16, 82), (100, 82), (100, 98), (16, 98)], col)
    p.poly([(100, 82), (112, 54), (112, 70), (100, 98)], shade(col, -0.35))
    p.line([(30, 76), (44, 60)], shade(col, 0.6), 3)


def bowl(p, soup, chunks):
    p.ellipse((18, 50, 110, 74), shade(soup, -0.2))
    p.poly([(18, 62), (110, 62), (96, 96), (32, 96)], (170, 150, 130, 255))
    p.ellipse((22, 52, 106, 72), soup, line=False)
    for (x, y, c) in chunks:
        p.ellipse((x - 6, y - 4, x + 6, y + 4), c, line=False)
    p.d.arc([18 * SS, 50 * SS, 110 * SS, 74 * SS], 0, 360, fill=OUTLINE, width=LINE)
    p.line([(36, 32), (40, 22), (36, 12)], (230, 230, 230, 180), 3)
    p.line([(64, 34), (68, 24), (64, 14)], (230, 230, 230, 180), 3)


def tank(p, body, x0, x1, top=24, bottom=108):
    p.rect((x0, top + 8, x1, bottom), body, radius=(x1 - x0) // 2 - 2)
    p.rect((x0 + 4, top + 14, x0 + 12, bottom - 10), shade(body, 0.45), radius=3, line=False)
    mid = (x0 + x1) / 2
    p.rect((mid - 7, top - 4, mid + 7, top + 10), (120, 125, 135, 255), radius=2)
    p.rect((mid - 12, top - 8, mid + 12, top - 2), (90, 95, 105, 255), radius=2)


# --- items ----------------------------------------------------------------------------------------

def stone(p, c):
    rock(p, (150, 145, 140, 255))


def iron_ore(p, c):
    rock(p, (95, 88, 86, 255), [(48, 66, 9), (76, 54, 7), (80, 82, 10), (58, 90, 6)], shade(c, 0.1))


def copper_ore(p, c):
    rock(p, (92, 84, 80, 255), [(50, 62, 8), (78, 58, 7), (72, 86, 10), (44, 88, 6)], shade(c, 0.2))


def scrap_metal(p, c):
    p.poly([(14, 70), (70, 44), (92, 66), (34, 96)], shade(c, -0.15))
    p.poly([(44, 44), (108, 34), (114, 76), (58, 84)], c)
    p.poly([(44, 44), (108, 34), (110, 46), (48, 56)], shade(c, 0.35), line=False)
    for x, y in [(56, 60), (98, 52), (100, 68), (62, 76)]:
        p.ellipse((x - 3, y - 3, x + 3, y + 3), shade(c, -0.4), line=False)
    p.line([(76, 40), (84, 52), (78, 62)], OUTLINE, 2)


def plant_fiber(p, c):
    for i, x in enumerate(range(34, 98, 8)):
        top = 14 + (i % 3) * 6
        p.line([(64 + (x - 64) * 0.2, 112), (x, top)], shade(c, -0.25 + 0.1 * (i % 3)), 6)
    p.rect((44, 70, 84, 82), (200, 170, 110, 255), radius=3)


def resin(p, c):
    p.halo((30, 30, 98, 110), c, 90)
    p.poly([(64, 12), (96, 66), (92, 92), (64, 112), (36, 92), (32, 66)], c)
    p.ellipse((32, 50, 96, 112), c, line=False)
    p.d.arc([32 * SS, 50 * SS, 96 * SS, 112 * SS], 10, 170, fill=OUTLINE, width=LINE)
    p.line([(64, 12), (96, 66)], OUTLINE, LINE / SS)
    p.line([(64, 12), (32, 66)], OUTLINE, LINE / SS)
    p.ellipse((46, 64, 58, 82), shade(c, 0.6), line=False)


def glow_crystal(p, c):
    p.halo((14, 14, 114, 114), c, 150)
    p.poly([(34, 108), (28, 60), (40, 40), (50, 62), (48, 108)], shade(c, -0.2))
    p.poly([(80, 108), (78, 54), (92, 34), (102, 58), (96, 108)], shade(c, -0.1))
    p.poly([(50, 110), (46, 44), (64, 10), (82, 44), (78, 110)], c)
    p.poly([(64, 10), (82, 44), (78, 110), (66, 110), (64, 40)], shade(c, 0.35), line=False)
    p.d.polygon(P((50, 110), (46, 44), (64, 10), (82, 44), (78, 110)), outline=OUTLINE, width=LINE)


def water_bulb(p, c):
    p.line([(64, 20), (64, 40)], (80, 140, 90, 255), 6)
    p.ellipse((26, 36, 102, 112), c[:3] + (220,))
    p.ellipse((38, 46, 58, 66), (255, 255, 255, 200), line=False)
    p.d.arc([32 * SS, 60 * SS, 96 * SS, 106 * SS], 20, 160, fill=shade(c, 0.5), width=3 * SS)
    p.ellipse((54, 12, 74, 26), (90, 160, 100, 255))


def quartz(p, c):
    p.halo((24, 20, 104, 108), c, 70)
    for pts, k in (([(26, 108), (24, 64), (36, 46), (48, 66), (46, 108)], -0.25),
                   ([(84, 108), (82, 58), (96, 40), (106, 62), (102, 108)], -0.15),
                   ([(46, 110), (44, 46), (62, 14), (80, 46), (78, 110)], 0.0)):
        p.poly(pts, shade(c, k)[:3] + (235,))
    p.poly([(62, 14), (80, 46), (78, 110), (66, 110), (62, 44)], (255, 255, 255, 110), line=False)
    p.d.polygon(P((46, 110), (44, 46), (62, 14), (80, 46), (78, 110)), outline=OUTLINE, width=LINE)
    p.line([(52, 52), (56, 96)], (255, 255, 255, 200), 3)


def spore_sac(p, c):
    p.ellipse((24, 26, 104, 108), c)
    p.ellipse((34, 34, 70, 64), shade(c, 0.35), line=False)
    for x, y, r in ((50, 80, 5), (72, 66, 4), (84, 88, 6), (62, 94, 3), (78, 44, 3)):
        p.ellipse((x - r, y - r, x + r, y + r), shade(c, -0.35), line=False)
    p.d.ellipse([24 * SS, 26 * SS, 104 * SS, 108 * SS], outline=OUTLINE, width=LINE)
    p.poly([(56, 28), (64, 12), (72, 28)], shade(c, -0.2))
    for x, y in ((40, 18), (90, 22), (100, 40)):
        p.ellipse((x - 3, y - 3, x + 3, y + 3), shade(c, 0.5)[:3] + (200,), line=False)


def lumen_cap(p, c):
    p.halo((10, 8, 118, 92), c, 150)
    p.rect((54, 56, 74, 112), (225, 225, 205, 255), radius=6)
    p.poly([(14, 62), (30, 30), (64, 16), (98, 30), (114, 62), (64, 70)], c)
    p.poly([(30, 30), (64, 16), (98, 30), (80, 36), (48, 36)], shade(c, 0.45), line=False)
    for x in (34, 50, 64, 78, 94):
        p.line([(x, 62), (64 + (x - 64) * 0.4, 70)], shade(c, -0.35), 2)
    p.d.polygon(P((14, 62), (30, 30), (64, 16), (98, 30), (114, 62), (64, 70)), outline=OUTLINE, width=LINE)
    for x, y in ((44, 40), (76, 34), (88, 48)):
        p.ellipse((x - 4, y - 4, x + 4, y + 4), shade(c, 0.7), line=False)


def sulfur(p, c):
    rock(p, (120, 104, 70, 255))
    for x0, y0, s in ((40, 60, 18), (66, 50, 22), (78, 78, 18), (50, 84, 14)):
        p.poly([(x0, y0 - s), (x0 + s * 0.8, y0), (x0, y0 + s * 0.7), (x0 - s * 0.8, y0)], c)
        p.poly([(x0, y0 - s), (x0 + s * 0.8, y0), (x0, y0)], shade(c, 0.45), line=False)


def titanium_ore(p, c):
    rock(p, (70, 66, 72, 255))
    p.line([(30, 70), (52, 60), (66, 66), (90, 50), (104, 58)], shade(c, -0.1), 9)
    p.line([(30, 70), (52, 60), (66, 66), (90, 50), (104, 58)], shade(c, 0.45), 3)
    for x, y, r in ((56, 84, 9), (80, 82, 7), (44, 46, 6)):
        p.poly([(x - r, y), (x, y - r), (x + r, y), (x, y + r)], c)


def magmatite(p, c):
    p.halo((20, 24, 108, 108), c, 120)
    rock(p, (34, 28, 30, 255))
    p.line([(36, 64), (54, 70), (64, 56), (82, 66), (96, 58)], c, 6)
    p.line([(54, 70), (58, 92)], c, 4)
    p.line([(82, 66), (78, 88)], c, 4)
    p.line([(36, 64), (54, 70), (64, 56), (82, 66), (96, 58)], shade(c, 0.6), 2)


def lithium_salt(p, c):
    for x0, y0, w, h in ((22, 70, 34, 34), (52, 52, 36, 52), (82, 66, 28, 38), (40, 40, 22, 26)):
        p.poly([(x0, y0 + h * 0.3), (x0 + w * 0.5, y0), (x0 + w, y0 + h * 0.3), (x0 + w, y0 + h),
                (x0, y0 + h)], c)
        p.poly([(x0, y0 + h * 0.3), (x0 + w * 0.5, y0), (x0 + w, y0 + h * 0.3), (x0 + w * 0.5, y0 + h * 0.45)],
               shade(c, 0.5), line=False)


def umbral_ore(p, c):
    p.halo((18, 18, 110, 110), shade(c, -0.3), 160)
    rock(p, (24, 22, 30, 255), [(48, 64, 10), (78, 56, 8), (74, 86, 11), (50, 90, 6)], c)
    for x, y in ((48, 64), (78, 56), (74, 86)):
        p.ellipse((x - 2, y - 2, x + 2, y + 2), shade(c, 0.6), line=False)


def chitin_shard(p, c):
    p.poly([(18, 92), (34, 40), (70, 16), (108, 30), (88, 70), (52, 104)], c)
    p.poly([(34, 40), (70, 16), (108, 30), (80, 36), (50, 52)], shade(c, 0.35), line=False)
    for t in (0.35, 0.6, 0.85):
        p.line([(18 + (70 - 18) * t, 92 + (16 - 92) * t), (52 + (108 - 52) * t, 104 + (30 - 104) * t)],
               shade(c, -0.35), 3)
    p.d.polygon(P((18, 92), (34, 40), (70, 16), (108, 30), (88, 70), (52, 104)), outline=OUTLINE, width=LINE)


def stalker_gland(p, c):
    p.halo((20, 24, 108, 108), c, 120)
    p.ellipse((22, 36, 106, 104), shade(c, -0.25))
    p.ellipse((34, 46, 94, 94), c, line=False)
    p.ellipse((46, 54, 70, 72), shade(c, 0.55), line=False)
    p.line([(64, 36), (60, 20), (68, 10)], (170, 90, 110, 255), 6)
    p.line([(40, 88), (56, 76), (76, 82)], shade(c, -0.45), 3)


def tender_relic(p, c):
    p.halo((14, 14, 114, 114), c, 120)
    pts = [(64, 10), (104, 40), (96, 100), (64, 118), (32, 100), (24, 40)]
    p.poly(pts, (30, 34, 40, 255))
    p.poly([(64, 10), (104, 40), (64, 50), (24, 40)], (52, 58, 66, 255), line=False)
    p.d.polygon(P(*pts), outline=OUTLINE, width=LINE)
    p.line([(64, 24), (64, 62), (44, 82), (46, 100)], c, 4)
    p.line([(64, 62), (86, 80), (84, 96)], c, 4)
    p.ellipse((58, 56, 70, 68), shade(c, 0.5), line=False)


def iron_ingot(p, c):
    ingot(p, c)


def copper_ingot(p, c):
    ingot(p, c)


def copper_wire(p, c):
    p.rect((26, 22, 102, 34), (120, 100, 80, 255), radius=3)
    p.rect((26, 94, 102, 106), (120, 100, 80, 255), radius=3)
    p.rect((34, 34, 94, 94), c, radius=2)
    for y in range(40, 92, 8):
        p.line([(34, y), (94, y + 4)], shade(c, -0.35), 2.2)
    p.line([(94, 60), (112, 70), (116, 90)], c, 5)


def metal_plate(p, c):
    p.poly([(16, 70), (60, 38), (114, 56), (70, 92)], shade(c, 0.25))
    p.poly([(16, 70), (70, 92), (70, 102), (16, 80)], shade(c, -0.2))
    p.poly([(70, 92), (114, 56), (114, 66), (70, 102)], shade(c, -0.4))
    for x, y in [(34, 66), (60, 48), (92, 60), (66, 80)]:
        p.ellipse((x - 3, y - 2, x + 3, y + 2), shade(c, -0.45), line=False)


def circuit_board(p, c):
    p.rect((16, 24, 112, 104), (40, 120, 70, 255), radius=6)
    gold = (230, 190, 90, 255)
    for pts in [[(22, 40), (46, 40), (54, 52)], [(22, 88), (40, 88), (48, 76)], [(106, 36), (86, 36), (80, 50)],
                [(106, 92), (88, 92), (80, 78)], [(64, 98), (64, 82)]]:
        p.line(pts, gold, 3)
    p.rect((46, 48, 82, 80), (30, 34, 40, 255), radius=3)
    p.ellipse((58, 58, 70, 70), shade(c, 0.3), line=False)
    for x in range(50, 82, 8):
        p.line([(x, 44), (x, 48)], (200, 200, 200, 255), 2)
        p.line([(x, 80), (x, 84)], (200, 200, 200, 255), 2)


def rope(p, c):
    for i, r in enumerate([44, 34, 24, 14]):
        p.ellipse((64 - r, 64 - r * 0.8, 64 + r, 64 + r * 0.8), shade(c, 0.15 - 0.1 * i))
    p.line([(100, 72), (112, 94), (104, 110)], c, 7)
    p.line([(100, 72), (112, 94), (104, 110)], shade(c, -0.3), 2)


def alien_alloy(p, c):
    p.halo((20, 30, 108, 106), c, 120)
    hexagon = [(20, 76), (34, 54), (94, 54), (108, 76), (94, 98), (34, 98)]
    p.poly(hexagon, c)
    p.poly([(20, 76), (34, 54), (94, 54), (108, 76)], shade(c, 0.35), line=False)
    p.d.polygon(P(*hexagon), outline=OUTLINE, width=LINE)
    p.line([(40, 76), (88, 76)], shade(c, 0.7), 3)
    p.line([(64, 62), (64, 90)], shade(c, 0.7), 2)


def pickaxe(p, c):
    p.thick((34, 112), (82, 32), 10, (140, 100, 60, 255))
    p.poly([(20, 44), (52, 20), (82, 24), (112, 42), (112, 52), (86, 38), (60, 34), (30, 52)], (150, 155, 165, 255))
    p.poly([(52, 20), (82, 24), (86, 38), (60, 34)], shade(c, 0.1))


def survival_knife(p, c):
    p.thick((24, 104), (54, 74), 16, (60, 55, 50, 255))
    p.rect((48, 62, 66, 80), (120, 120, 130, 255), radius=2)
    p.poly([(60, 64), (98, 28), (110, 22), (104, 36), (68, 76)], (215, 220, 228, 255))
    p.line([(64, 70), (102, 32)], (255, 255, 255, 255), 2)


def mining_drill(p, c):
    p.rect((14, 46, 74, 86), c, radius=10)
    p.rect((26, 82, 48, 112), shade(c, -0.35), radius=4)
    p.poly([(74, 52), (116, 66), (74, 80)], (170, 175, 185, 255))
    for x in (84, 96, 106):
        p.line([(x, 60 + (x - 74) * 0.3), (x - 4, 72 - (x - 74) * 0.0)], (90, 95, 105, 255), 2)
    p.rect((24, 54, 60, 64), shade(c, 0.4), radius=3, line=False)


def scanner(p, c):
    p.rect((24, 22, 104, 94), (60, 70, 80, 255), radius=10)
    p.rect((32, 30, 96, 78), (12, 40, 46, 255), radius=5)
    p.line([(36, 56), (48, 56), (54, 40), (62, 70), (70, 48), (76, 56), (92, 56)], c, 3)
    p.rect((50, 92, 78, 116), (45, 52, 60, 255), radius=4)
    p.halo((30, 28, 98, 80), c, 60)


def build_tool(p, c):
    p.halo((52, 6, 120, 70), (120, 220, 255), 120)
    s = (120, 220, 255, 200)
    p.line([(68, 30), (88, 18), (110, 30), (90, 42), (68, 30)], s, 3)
    p.line([(68, 30), (68, 52), (90, 64), (110, 52), (110, 30)], s, 3)
    p.line([(90, 42), (90, 64)], s, 3)
    p.rect((14, 66, 80, 92), c, radius=8)
    p.rect((26, 88, 46, 116), shade(c, -0.4), radius=4)
    p.poly([(80, 70), (96, 64), (96, 94), (80, 88)], (120, 125, 135, 255))
    p.rect((24, 72, 62, 78), shade(c, 0.45), radius=2, line=False)


def bio_paste(p, c):
    p.poly([(30, 30), (98, 30), (88, 96), (40, 96)], c)
    p.rect((26, 18, 102, 32), shade(c, -0.3), radius=3)
    p.rect((52, 96, 76, 112), (230, 230, 230, 255), radius=3)
    p.rect((44, 46, 84, 70), (240, 240, 230, 255), radius=3)
    p.line([(50, 58), (78, 58)], shade(c, -0.4), 3)


def drifter_meat(p, c):
    p.ellipse((14, 30, 104, 100), c)
    p.ellipse((26, 42, 70, 78), shade(c, 0.35), line=False)
    p.line([(34, 70), (80, 50)], shade(c, 0.6), 3)
    p.line([(40, 86), (88, 64)], shade(c, 0.6), 3)
    p.thick((94, 72), (118, 92), 8, (240, 235, 220, 255))
    p.ellipse((108, 84, 124, 100), (240, 235, 220, 255))


def drifter_roast(p, c):
    p.thick((70, 74), (108, 108), 10, (240, 235, 220, 255))
    p.ellipse((100, 98, 120, 118), (240, 235, 220, 255))
    p.ellipse((12, 14, 88, 86), c)
    p.ellipse((22, 22, 56, 50), shade(c, 0.3), line=False)
    for x, y in [(40, 60), (60, 44), (66, 66)]:
        p.line([(x - 6, y - 4), (x + 6, y + 4)], shade(c, -0.4), 3)


def filtered_water(p, c):
    p.rect((52, 10, 76, 24), (60, 120, 200, 255), radius=3)
    p.poly([(50, 24), (78, 24), (88, 40), (88, 112), (40, 112), (40, 40)], (220, 235, 245, 200))
    p.poly([(42, 58), (86, 58), (86, 110), (42, 110)], c[:3] + (230,), line=False)
    p.d.polygon(P((50, 24), (78, 24), (88, 40), (88, 112), (40, 112), (40, 40)), outline=OUTLINE, width=LINE)
    p.line([(48, 46), (48, 100)], (255, 255, 255, 200), 3)


def water_pouch(p, c):
    p.rect((56, 8, 72, 24), (230, 230, 230, 255), radius=3)
    p.poly([(44, 24), (84, 24), (104, 60), (100, 108), (28, 108), (24, 60)], c)
    p.poly([(34, 58), (60, 30), (56, 90), (34, 96)], shade(c, 0.35), line=False)
    p.d.polygon(P((44, 24), (84, 24), (104, 60), (100, 108), (28, 108), (24, 60)), outline=OUTLINE, width=LINE)


def frond_broth(p, c):
    bowl(p, c, [(48, 62, (60, 140, 70, 255)), (74, 60, (80, 160, 80, 255)), (62, 66, (50, 120, 60, 255))])


def hearty_stew(p, c):
    bowl(p, c, [(46, 62, (150, 90, 60, 255)), (70, 58, (200, 120, 70, 255)), (84, 64, (120, 160, 70, 255)),
                (58, 66, (180, 100, 60, 255))])


def ration_bar(p, c):
    p.poly([(14, 74), (90, 36), (114, 54), (38, 94)], c)
    p.poly([(14, 74), (38, 94), (38, 104), (14, 84)], shade(c, -0.3))
    p.poly([(38, 94), (114, 54), (114, 64), (38, 104)], shade(c, -0.45))
    p.poly([(40, 62), (64, 50), (88, 68), (64, 80)], (240, 240, 230, 255), line=False)
    p.line([(52, 64), (72, 54)], (200, 60, 60, 255), 3)


def medkit(p, c):
    p.rect((40, 20, 88, 34), (80, 80, 90, 255), radius=4)
    p.rect((14, 32, 114, 108), (235, 235, 238, 255), radius=10)
    p.rect((54, 44, 74, 96), c, radius=2, line=False)
    p.rect((38, 60, 90, 80), c, radius=2, line=False)
    p.rect((14, 32, 114, 44), (210, 210, 215, 255), radius=10, line=False)
    p.d.rounded_rectangle([14 * SS, 32 * SS, 114 * SS, 108 * SS], 10 * SS, outline=OUTLINE, width=LINE)


def o2_canister(p, c):
    tank(p, c, 42, 86, top=30, bottom=108)
    p.rect((44, 60, 84, 82), (40, 60, 80, 255), radius=2, line=False)
    w = (255, 255, 255, 255)
    p.d.ellipse([49 * SS, 64 * SS, 61 * SS, 78 * SS], outline=w, width=int(2.5 * SS))  # "O"
    p.line([(65, 67), (68, 64), (72, 64), (75, 67), (65, 78), (76, 78)], w, 2.5)  # "2"


def o2_tank(p, c):
    tank(p, c, 34, 94)
    p.ellipse((52, 56, 76, 80), (40, 50, 60, 255))
    p.line([(64, 68), (70, 60)], (120, 230, 255, 255), 2)
    p.rect((34, 88, 94, 96), (90, 140, 200, 255), radius=1, line=False)


def hicap_o2_tank(p, c):
    tank(p, c, 14, 62)
    tank(p, shade(c, -0.15), 66, 114)
    p.rect((14, 70, 114, 80), (70, 70, 80, 255), radius=2)


def thruster_pack(p, c):
    p.halo((22, 92, 106, 126), (120, 220, 255), 170)
    p.poly([(36, 100), (46, 100), (41, 124)], (140, 230, 255, 255), line=False)
    p.poly([(82, 100), (92, 100), (87, 124)], (140, 230, 255, 255), line=False)
    p.rect((24, 18, 104, 92), (70, 80, 92, 255), radius=14)
    p.rect((32, 70, 50, 102), (120, 125, 135, 255), radius=3)
    p.rect((78, 70, 96, 102), (120, 125, 135, 255), radius=3)
    p.rect((40, 28, 88, 58), c, radius=6)
    p.rect((46, 34, 82, 40), shade(c, 0.5), radius=2, line=False)


def _seed_pile(p, c):
    for (x, y) in [(40, 96), (62, 104), (84, 94), (52, 82), (74, 84)]:
        p.ellipse((x - 9, y - 7, x + 9, y + 7), shade(c, -0.2))
        p.ellipse((x - 5, y - 5, x - 1, y - 2), shade(c, 0.5), line=False)


def bulbstalk_seed(p, c):
    p.ellipse((44, 26, 84, 78), c[:3] + (230,))
    p.ellipse((52, 34, 62, 46), (255, 255, 255, 200), line=False)
    _seed_pile(p, (110, 160, 90, 255))


def fiber_sprout(p, c):
    p.line([(64, 92), (64, 40)], shade(c, -0.3), 6)
    p.poly([(64, 56), (36, 36), (50, 62)], c)
    p.poly([(64, 50), (92, 30), (78, 58)], shade(c, 0.15))
    p.ellipse((38, 88, 90, 110), (110, 80, 55, 255))


def tomato(p, c):
    p.ellipse((22, 36, 106, 112), c)
    p.ellipse((34, 48, 56, 66), shade(c, 0.5), line=False)
    p.poly([(64, 44), (38, 34), (54, 32), (52, 16), (64, 28), (78, 16), (76, 32), (92, 36)], (90, 160, 90, 255))


def tomato_seed(p, c):
    p.rect((34, 22, 94, 88), (226, 216, 190, 255), radius=5)
    p.rect((34, 22, 94, 34), (150, 140, 118, 255), radius=3)
    p.ellipse((50, 44, 78, 72), c)
    p.poly([(64, 50), (55, 43), (64, 45), (73, 43)], (90, 160, 90, 255), line=False)
    for (x, y) in [(40, 104), (62, 108), (84, 102)]:
        p.ellipse((x - 7, y - 5, x + 7, y + 5), (222, 196, 140, 255))


def lumen_spore(p, c):
    p.halo((20, 20, 108, 108), c, 120)
    p.ellipse((34, 30, 94, 70), c)
    p.rect((56, 64, 72, 96), shade(c, -0.3), radius=3)
    for (x, y) in [(30, 90), (98, 86), (64, 106)]:
        p.ellipse((x - 5, y - 5, x + 5, y + 5), shade(c, 0.5), line=False)


def shroom_spore(p, c):
    p.ellipse((30, 28, 98, 72), c)
    p.rect((54, 62, 74, 98), (225, 215, 195, 255), radius=3)
    for (x, y) in [(46, 46), (66, 40), (82, 52)]:
        p.ellipse((x - 5, y - 4, x + 5, y + 4), shade(c, 0.5), line=False)
    for (x, y) in [(34, 100), (96, 96)]:
        p.ellipse((x - 5, y - 5, x + 5, y + 5), shade(c, -0.2))


def _merge_processed():
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import item_icons_processed
    globals().update(item_icons_processed.drawings(sys.modules[__name__]))
    import item_icons_gear
    globals().update(item_icons_gear.drawings(sys.modules[__name__]))
    import item_icons_variants
    globals().update(item_icons_variants.drawings(sys.modules[__name__]))


def main():
    _merge_processed()
    os.makedirs(OUT_DIR, exist_ok=True)
    wanted = sys.argv[1:]
    ids = sorted(f[:-5] for f in os.listdir(ITEMS_DIR) if f.endswith(".tres"))
    missing = []
    for item_id in ids:
        if wanted and item_id not in wanted:
            continue
        fn = globals().get(item_id)
        if fn is None:
            missing.append(item_id)
            continue
        p = Pen()
        fn(p, item_color(item_id))
        p.finish(os.path.join(OUT_DIR, item_id + ".png"))
    print("drew %d icons" % (len(wanted) if wanted else len(ids) - len(missing)))
    if missing:
        print("no drawing for: " + ", ".join(missing))


if __name__ == "__main__":
    main()
