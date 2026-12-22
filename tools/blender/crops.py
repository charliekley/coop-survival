"""Builds the growbed crops: assets/models/crops/<seed item>.glb with one mesh per growth stage, S0 (sown) to
S3 (ripe), sharing shapes and colours with the wild plants (harvest_plants.py). At most ~600 triangles ripe.

Run headless:
    blender -b -P tools/blender/crops.py -- --out assets/models/crops [--only bulbstalk_seed,fiber_sprout]

Modelled at their real size in the bed (ripe 0.4-0.7 m tall, within 0.3 m of the plot centre), origin on the
soil. Vertex data as in flora.py. GrowbedMachine draws them with the wild plant's material.
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import harvest_plants as hp  # noqa: E402
from flora import finish  # noqa: E402
from organic import Geo, mix, polar  # noqa: E402

from mathutils import Vector  # noqa: E402

STAGES = 4
SPACING = 10.0


def mound(g, shoot):
    """Raked soil with the first tip showing."""
    g.lathe((0, 0, -0.03), (0, 0, 1), [(0.15, 0.0), (0.1, 0.05), (0.0, 0.065)], 9, lambda k, a: (*mix((0.3, 0.22, 0.17), (0.44, 0.34, 0.27), k), 0.0),
            lobe=lambda k, a: (1 + 0.14 * math.sin(a * 3 + 1), 0.012 * math.sin(a * 5) * (1 - k)))
    for k in range(5):
        a = k * 2.4
        g.dome(polar(a, g.u(0.08, 0.17), -0.01), (0, 0, 1), g.u(0.014, 0.026), 0.02, 4, (0.44, 0.34, 0.27, 0.0), rim=(0.3, 0.22, 0.17))
    g.dome((0.01, 0, 0.02), (0.2, 0, 1), 0.022, 0.07, 5, (*shoot, 0.0))


def bulbstalk(g, s):
    if s == 0:
        mound(g, (0.5, 0.66, 0.54))
    elif s == 1:
        for k in range(4):
            hp.leafy(g, polar(k * 1.57, 0.01, -0.01), k * 1.57 + 0.3, 0.13 if k % 2 else 0.17, 0.12, 0.048, hp.BULB_LEAF, (0.66, 0.76, 0.62), segs=3)
        g.tube([Vector((0, 0, 0)), Vector((0.005, 0, 0.09)), Vector((0.025, 0, 0.17))], [0.014, 0.011, 0.009], 5, lambda t, a: (*hp.STALK, 0.0))
    elif s == 2:
        for k in range(5):
            hp.leafy(g, polar(k * 2.4, 0.02, -0.01), k * 2.4, 0.2 * g.u(0.8, 1.1), 0.13, 0.05, hp.BULB_LEAF, (0.66, 0.76, 0.62))
        g.tube([Vector((0, 0, -0.02)), Vector((0.02, 0, 0.13)), Vector((0.01, 0.01, 0.24))], [0.026, 0.019, 0.02], 6, lambda t, a: (*hp.STALK, 0.0), tip=False)
        hp.bladder(g, Vector((0.01, 0.01, 0.24)), (0.1, 0, 1), 0.058, 8, 0.25)
    else:
        hp.water_bulb(g, 0.36, 0.125, 5, 2, sides=12, leaf_len=0.27)


def fibre(g, s):
    if s == 0:
        mound(g, (0.56, 0.66, 0.42))
    elif s == 1:
        hp.fibre(g, 0.24, 6, tassels=0, segs=3, husk=False, w=0.022)
    elif s == 2:
        hp.fibre(g, 0.38, 9, tassels=0, segs=4, w=0.026, spread=0.8)
    else:
        hp.fibre(g, 0.62, 13, tassels=2, segs=5, w=0.034, spread=0.62)


def lumen(g, s):
    if s == 0:
        mound(g, (0.6, 0.76, 0.68))
        return
    spots = ((0.0, 0.0, 1.0), (0.13, 0.4, 0.78), (0.14, 2.3, 0.62), (0.12, 4.3, 0.85), (0.2, 3.3, 0.42), (0.2, 5.5, 0.5))
    n, h, r, op = ((3, 0.1, 0.034, 0.0), (4, 0.2, 0.058, 0.2), (5, 0.3, 0.105, 1.0))[s - 1]
    for d, a, k in spots[:n]:
        hp.lumen_cap(g, polar(a, d * (0.55 + 0.17 * s)), h * k * g.u(0.92, 1.08), r * (0.45 + 0.55 * k), polar(a + g.u(-0.5, 0.5), 0.12 * h),
                     sides=(6, 7, 9)[s - 1] if k > 0.6 else 6, open_=op)


def shroom(g, s):
    if s == 0:
        mound(g, (0.72, 0.62, 0.74))
    elif s == 1:
        for d, a, k in ((0.0, 0, 1.0), (0.1, 1.0, 0.7), (0.095, 3.6, 0.55)):
            hp.capped(g, polar(a, d), 0.075 * k, 0.062 * k, polar(a, 0.008), [(0.0, 0.8), (0.7, 0.6), (0.95, 0.1), (0.4, -0.05)],
                      [hp.SHROOM_CAP[k_] for k_ in (1, 2, 3, 4)], [0.0] * 4, hp.SHROOM_STEM, sides=7, gills=1, stem_r=0.5, stem_segs=2, stem_sides=5)
    elif s == 2:  # button, veil still closed
        for d, a, k in ((0.0, 0, 1.0), (0.14, 2.2, 0.55)):
            hp.capped(g, polar(a, d), 0.19 * k, 0.1 * k, polar(a + 1, 0.015), [(0.0, 0.72), (0.5, 0.64), (0.88, 0.34), (0.98, -0.02), (0.7, -0.2), (0.24, -0.26)],
                      [hp.SHROOM_CAP[k_] for k_ in (0, 1, 2, 3, 4, 4)], [0, 0, 0, 0, 0.05, 0.05], hp.SHROOM_STEM, sides=10, gills=2, stem_r=0.34, warts=3 if k == 1.0 else 0)
    else:
        hp.spore_shroom(g, Vector((-0.03, 0, 0)), 0.4, 0.2, polar(0.6, 0.03), sacs=4, sides=14, warts=4)
        hp.spore_shroom(g, polar(2.4, 0.19), 0.19, 0.09, polar(2.4, 0.03), sacs=0, sides=8, warts=0)


TOMATO_LEAF = [(0.16, 0.3, 0.16), (0.26, 0.46, 0.22), (0.42, 0.6, 0.32)]
VINE = (0.4, 0.55, 0.3)


def fruit(g, at, r, ripe):
    """A ribbed tomato hanging from its calyx."""
    red, green = (0.78, 0.16, 0.1), (0.5, 0.64, 0.3)
    g.lathe(at, (0, 0, -1), [(0.0, 0.1 * r), (0.55 * r, 0.0), (r, 0.72 * r), (0.72 * r, 1.42 * r), (0.0, 1.62 * r)], 8,
            lambda k, a: (*mix(green, mix(red, (0.92, 0.42, 0.24), 0.3 * k), ripe), 0.0), lobe=lambda k, a: (1 + 0.06 * math.cos(a * 4) * (1 - k), 0.0))
    for k in range(4):
        a = k * math.tau / 4
        g.leaf([at, at + polar(a, r * 0.6, 0.12 * r), at + polar(a, r * 0.95, -0.25 * r)], lambda t: r * 0.18 * (1 - t), polar(a + 1.57),
               lambda t, s: (*TOMATO_LEAF[1], 0.0))


def tomato(g, s):
    """The crew's own plant from home, tied to a stake cut from antenna wire."""
    if s == 0:
        mound(g, (0.46, 0.64, 0.32))
        return
    h, leaves = ((0.16, 5), (0.36, 8), (0.52, 10))[s - 1]
    if s > 1:
        g.tube([Vector((-0.02, 0.02, -0.02)), Vector((-0.02, 0.02, h + 0.1))], [0.008, 0.008], 4, lambda t, a: (0.62, 0.64, 0.66, 0.0), tip=False)
    vine = [Vector((0.018 * math.sin(k * 1.7), 0.018 * math.cos(k * 2.1), h * k / 4 - 0.01)) for k in range(5)]
    g.tube(vine, [0.014, 0.012, 0.011, 0.009, 0.005], 5, lambda t, a: (*VINE, 0.0))
    for k in range(leaves):
        t = (k + 0.7) / leaves
        hp.leafy(g, vine[0].lerp(vine[4], t), k * 2.4, (0.1 + 0.1 * s / 3) * (1.15 - 0.45 * t), 0.05, 0.03 + 0.008 * s, TOMATO_LEAF, (0.6, 0.72, 0.42), segs=3, droop=-0.3)
    spots = ((0.6, 0.38, 0.09), (2.7, 0.5, 0.1), (4.6, 0.3, 0.1), (1.7, 0.72, 0.08), (3.8, 0.8, 0.07))
    for k, (a, t, d) in enumerate(spots[:{1: 0, 2: 2, 3: 5}[s]]):
        fruit(g, vine[0].lerp(vine[4], t) + polar(a, d), 0.03 if s == 2 else 0.05 - 0.004 * k, 0.0 if s == 2 else 1.0)


KINDS = {"tomato_seed": tomato, "bulbstalk_seed": bulbstalk, "fiber_sprout": fibre, "lumen_spore": lumen, "shroom_spore": shroom}


def main():
    a = lib.args()
    only = a.get("only", "")
    for name, build in KINDS.items():
        if only and name not in only.split(","):
            continue
        lib.reset()
        lib.material("flora", "Flora", (1, 1, 1), rough=0.6)
        objs = []
        for s in range(STAGES):
            origin = Vector((s * SPACING, 0, 0))
            g = Geo(origin, sum(map(ord, name)) * 10 + s)
            build(g, s)
            obj = lib.join([g.build()], "S%d" % s, tuple(origin))
            finish(obj, ao_distance=0.15, ground=True, ao_floor=0.66)
            objs.append(obj)
        for obj in objs:
            obj.location = (0, 0, 0)
        print("CROP %s faces: %d" % (name, lib.face_count(objs)))
        if a["out"]:
            lib.export_glb(os.path.join(a["out"], name + ".glb"))


if __name__ == "__main__":
    main()
