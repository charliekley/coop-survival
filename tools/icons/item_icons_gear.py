"""Pictograms for the badlands/barrens gear and chemistry (heat-shield weave, Tender mantle, thermal tonic,
oxygen candle), in the style of item_icons.py, which merges these in: drawings(module) -> {item_id: fn}."""
import math


def drawings(m):
    shade, OUTLINE, LINE, SS = m.shade, m.OUTLINE, m.LINE, m.SS

    def _vest(p, body, trim):
        """A suit layer: a sleeveless shell seen from the front."""
        pts = [(34, 22), (52, 22), (64, 34), (76, 22), (94, 22), (108, 44), (100, 108), (28, 108), (20, 44)]
        p.poly(pts, body)
        p.poly([(52, 22), (64, 34), (76, 22), (72, 46), (56, 46)], shade(body, -0.35), line=False)
        p.poly([(28, 108), (100, 108), (98, 96), (30, 96)], trim, line=False)
        p.d.polygon(m.P(*pts), outline=OUTLINE, width=LINE)

    def heat_shield_weave(p, c):
        _vest(p, (150, 145, 140, 255), shade(c, -0.1))
        for y in range(54, 96, 12):
            p.line([(30, y), (98, y)], shade(c, -0.25), 2)
        for x in range(36, 96, 14):
            p.line([(x, 50), (x + 4, 94)], (110, 105, 100, 255), 2)
        p.halo((48, 52, 80, 84), c, 200)
        p.ellipse((52, 56, 76, 80), c)
        p.ellipse((58, 62, 66, 70), shade(c, 0.6), line=False)

    def tender_mantle(p, c):
        p.halo((16, 16, 112, 112), c, 90)
        _vest(p, (40, 44, 52, 255), shade(c, -0.2))
        p.line([(30, 60), (52, 70), (64, 58), (76, 70), (98, 60)], c, 3)
        p.line([(32, 84), (64, 76), (96, 84)], c, 3)
        p.poly([(56, 40), (64, 30), (72, 40), (64, 52)], (25, 28, 34, 255))
        p.line([(64, 34), (64, 48)], shade(c, 0.4), 2.5)

    def thermal_tonic(p, c):
        p.rect((54, 14, 74, 30), (120, 110, 95, 255), radius=3)
        p.poly([(56, 30), (72, 30), (72, 44), (96, 76), (90, 110), (38, 110), (32, 76), (56, 44)],
               (210, 225, 230, 140))
        p.poly([(36, 78), (92, 78), (88, 106), (40, 106)], c[:3] + (230,), line=False)
        p.halo((38, 70, 90, 110), c, 140)
        for (x, y) in [(50, 92), (66, 86), (78, 96)]:
            p.ellipse((x - 4, y - 4, x + 4, y + 4), shade(c, 0.6), line=False)
        p.d.polygon(m.P((56, 30), (72, 30), (72, 44), (96, 76), (90, 110), (38, 110), (32, 76), (56, 44)),
                    outline=OUTLINE, width=LINE)

    def oxygen_candle(p, c):
        p.rect((40, 34, 88, 108), c, radius=6)
        p.rect((44, 40, 52, 100), shade(c, 0.5), radius=2, line=False)
        p.rect((40, 64, 88, 74), (90, 140, 200, 255), radius=1, line=False)
        p.rect((56, 20, 72, 36), (120, 125, 135, 255), radius=2)
        p.halo((44, 0, 84, 30), (255, 200, 120), 170)
        for a in (0.0, 1.0, 2.0):
            x = 64 + math.sin(a * 2.1) * 8
            p.ellipse((x - 4, 6 + a * 4, x + 4, 14 + a * 4), (255, 235, 200, 220), line=False)

    def _bottle(p, band, full):
        """The shared gas bottle: ivory steel, a coloured band, a caged valve."""
        ivory = (212, 220, 214, 255)
        if full:
            p.halo((26, 40, 102, 112), band, 90)
        p.rect((38, 30, 90, 114), ivory, radius=16)
        p.rect((44, 44, 51, 102), (244, 248, 244, 255), radius=3, line=False)
        p.rect((38, 58, 90, 88), band, radius=1)
        p.rect((58, 18, 70, 32), (120, 125, 135, 255), radius=2)
        p.rect((46, 10, 82, 20), (255, 116, 41, 255) if full else (90, 95, 105, 255), radius=3)
        p.rect((78, 94, 84, 106), band if full else (60, 70, 80, 255), radius=2, line=False)

    def gas_canister(p, c):
        _bottle(p, (69, 96, 117, 255), False)
        p.line([(54, 73), (74, 73)], (212, 220, 214, 255), 4)

    def argon_canister(p, c):
        _bottle(p, c, True)
        p.ellipse((56, 65, 72, 81), (240, 250, 255, 255), line=False)
        p.ellipse((60, 69, 68, 77), c, line=False)

    def methane_canister(p, c):
        _bottle(p, c, True)
        for (x, y, r) in [(56, 77, 5), (66, 69, 6), (75, 78, 4)]:
            p.ellipse((x - r, y - r, x + r, y + r), (236, 255, 226, 255), line=False)

    def vapor_canister(p, c):
        _bottle(p, c, True)
        for x in (54, 64, 74):
            p.line([(x, 83), (x + 4, 76), (x - 2, 70), (x + 2, 63)], (255, 240, 214, 255), 3)

    return {k: v for k, v in locals().items() if callable(v) and not k.startswith("_")
            and k not in ("shade",)}
