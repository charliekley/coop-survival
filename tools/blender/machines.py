"""Builds the base-building machine models (docs/design/TECH_TREE.md "Machines by tier") on top of
hardsurface.py, in the same look as the escape pod and its fixtures: ivory spacecraft paint, gunmetal
frames, orange accents, glowing screens and vents. Exported to assets/models/power/<id>.glb.

Run headless (Blender 4.x):
    blender -b -P tools/blender/machines.py -- --out assets/models/power [--renders DIR] [--only id,id]

Each .glb has an object "Model" (the static body, origin on the ground at the machine's centre, front
at -Y = Godot +Z) plus the moving parts the scene animates (game/power/machine_fx.gd), each with its
origin at its pivot: bioreactor "Stirrer", chem_lab "Centrifuge", wind_turbine "Rotor", geothermal_tap
"Turbine", assembler "Arm", transfer_link "Ring", auto_sorter "Drum". The pivots must match the part
node positions in assets/models/power/<id>.tscn (Godot (x, y, z) = Blender (x, -z, y)).
"""

import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import lib  # noqa: E402
import hardsurface as hs  # noqa: E402
from hardsurface import P, box, tube, ring, cable  # noqa: E402

from mathutils import Matrix, Vector  # noqa: E402

IVORY = hs.HULL
GREY = hs.HULL_GREY
DARK = hs.HULL_DARK
GUN = hs.GUNMETAL
ORANGE = hs.ORANGE
TEAL = hs.TEAL_GLOW
AMBER = (1.0, 0.62, 0.22)
HOT = (1.0, 0.42, 0.12)
GREEN = (0.55, 0.95, 0.3)
GLASS_TINT = (0.45, 0.62, 0.66)
BIO = (0.45, 0.85, 0.25)
CHEM = (0.35, 0.75, 1.0)


def glow(c):
    return hs.solid(c, 1.0)


def paint(base, scorch=0.12):
    return hs.weathered(base, scorch=scorch, dust_height=0.5)


def skid(w, d, h=0.12):
    """Base plate on four feet."""
    parts = [P(box((0, 0, h * 0.5 + 0.04), (w, d, h), bev=0.02), paint(GREY), hs.METAL)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(P(box((sx * (w * 0.5 - 0.08), sy * (d * 0.5 - 0.08), 0.03), (0.16, 0.16, 0.06), bev=0.01),
                           GUN, hs.METAL))
    return parts


def screen(center, w, h, col, normal_y=-1):
    """A framed glowing screen facing -Y (front)."""
    c = Vector(center)
    return [P(box(c, (w + 0.06, 0.04, h + 0.06), bev=0.008), GUN, hs.METAL),
            P(box(c + Vector((0, 0.025 * normal_y, 0)), (w, 0.012, h)), glow(col), hs.EMIT)]


def bolts_ring(center, r, n, z, col=GUN):
    out = []
    for i in range(n):
        a = math.tau * i / n
        p = Vector(center) + Vector((math.cos(a) * r, math.sin(a) * r, z))
        out.append(P(tube(p, p + Vector((0, 0, 0.025)), 0.022, verts=6), col, hs.METAL))
    return out


# --- T2 processors ----------------------------------------------------------------------------------

def bioreactor():
    parts = skid(1.6, 1.6)
    parts.append(P(tube((0, 0, 0.16), (0, 0, 0.45), 0.72, verts=24), paint(IVORY), hs.PAINT))
    parts.append(P(tube((0, 0, 0.45), (0, 0, 1.75), 0.62, verts=24), glow(BIO), hs.GLASSY))  # bubbling vat seen through glass
    for z in (0.45, 1.1, 1.75):
        parts.append(P(ring((0, 0, z), 0.68, 0.6, 0.08, verts=24), paint(ORANGE if z == 1.1 else GREY), hs.METAL))
    for i in range(6):
        a = math.tau * i / 6 + 0.26
        x, y = math.cos(a) * 0.66, math.sin(a) * 0.66
        parts.append(P(box((x, y, 1.1), (0.07, 0.07, 1.3), rot=(0, 0, a)), GUN, hs.METAL))
    parts.append(P(tube((0, 0, 1.75), (0, 0, 2.0), 0.68, r2=0.45, verts=24), paint(IVORY), hs.PAINT))
    parts.append(P(tube((0, 0, 2.0), (0, 0, 2.12), 0.18, verts=12), GUN, hs.METAL))
    parts += bolts_ring((0, 0, 0), 0.62, 10, 1.98)
    # Feed hopper and outlet pipe.
    parts.append(P(box((0.62, 0.35, 1.9), (0.4, 0.4, 0.3), rot=(0, 0, 0.4), bev=0.02), paint(GREY), hs.METAL))
    parts.append(P(cable([(0.7, -0.2, 0.3), (0.95, -0.5, 0.35), (0.95, -0.75, 0.15)], 0.06, verts=8), DARK, hs.RUBBER))
    parts += screen((-0.45, -0.62, 0.32), 0.3, 0.16, BIO)
    stirrer = [P(tube((0, 0, -0.55), (0, 0, 0.95), 0.04, verts=8), GUN, hs.METAL)]
    for i in range(3):
        a = math.tau * i / 3
        stirrer.append(P(box((math.cos(a) * 0.22, math.sin(a) * 0.22, -0.3 + i * 0.3), (0.4, 0.05, 0.14), rot=(0.4, 0, a)),
                         GREY, hs.METAL))
    return parts, {"Stirrer": (stirrer, (0, 0, 0.9))}


def chem_lab():
    parts = skid(1.8, 1.0)
    parts.append(P(box((0, 0, 0.6), (1.7, 0.9, 0.85), bev=0.03), paint(IVORY), hs.PAINT))
    parts.append(P(box((0, -0.46, 0.6), (1.6, 0.02, 0.06)), ORANGE, hs.PAINT))
    parts.append(P(box((0, 0, 1.06), (1.75, 0.95, 0.06), bev=0.01), GUN, hs.METAL))  # bench top
    # Fume hood on the left with glowing flasks behind glass.
    parts.append(P(box((-0.45, 0.15, 1.45), (0.75, 0.6, 0.72), bev=0.02), paint(GREY), hs.PAINT))
    parts.append(P(box((-0.45, -0.16, 1.42), (0.62, 0.02, 0.5)), (0.12, 0.16, 0.18), hs.GLASSY))
    for i, c in enumerate((CHEM, AMBER, GREEN)):
        x = -0.65 + i * 0.2
        parts.append(P(tube((x, 0.05, 1.1), (x, 0.05, 1.25 + 0.06 * i), 0.055, r2=0.02, verts=10), glow(c), hs.EMIT))
    parts.append(P(tube((-0.45, 0.3, 1.8), (-0.45, 0.3, 2.1), 0.1, verts=10), GUN, hs.METAL))
    # Centrifuge housing on the right.
    parts.append(P(tube((0.55, 0.05, 1.09), (0.55, 0.05, 1.12), 0.3, verts=20), GUN, hs.METAL))
    parts += screen((0.1, -0.47, 0.75), 0.4, 0.22, CHEM)
    for i in range(3):
        parts.append(P(box((0.45 + i * 0.12, -0.47, 0.42), (0.07, 0.03, 0.07)), glow((AMBER, GREEN, HOT)[i]), hs.EMIT))
    # Gas bottles strapped at the back.
    for x in (0.35, 0.6):
        parts.append(P(tube((x, 0.6, 0.16), (x, 0.6, 1.0), 0.1, verts=12), paint(ORANGE), hs.PAINT))
    centrifuge = [P(tube((0, 0, 0), (0, 0, 0.12), 0.26, verts=20), paint(GREY), hs.METAL)]
    for i in range(4):
        a = math.tau * i / 4
        centrifuge.append(P(tube((math.cos(a) * 0.16, math.sin(a) * 0.16, 0.1), (math.cos(a) * 0.16, math.sin(a) * 0.16, 0.2), 0.045,
                                 verts=8), glow(CHEM), hs.EMIT))
    return parts, {"Centrifuge": (centrifuge, (0.55, 0.05, 1.12))}


def arc_furnace():
    parts = skid(2.0, 2.0, h=0.16)
    parts.append(P(tube((0, 0, 0.2), (0, 0, 1.25), 0.9, r2=0.82, verts=12), paint(DARK, 0.4), hs.METAL))
    parts += bolts_ring((0, 0, 0), 0.86, 12, 1.22, ORANGE)
    parts.append(P(tube((0, 0, 1.25), (0, 0, 1.5), 0.85, r2=0.55, verts=12), paint(GREY, 0.3), hs.METAL))
    # Three electrodes through the roof, glowing tips at the joints.
    for i in range(3):
        a = math.tau * i / 3 + 0.5
        x, y = math.cos(a) * 0.28, math.sin(a) * 0.28
        parts.append(P(tube((x, y, 1.4), (x, y, 2.45), 0.08, verts=10), (0.25, 0.25, 0.27), hs.METAL))
        parts.append(P(ring((x, y, 1.52), 0.13, 0.08, 0.06, verts=10), glow(HOT), hs.EMIT))
    parts.append(P(box((0, 0.0, 2.35), (0.9, 0.18, 0.14), bev=0.02), ORANGE, hs.PAINT))
    # Pouring spout and glowing furnace mouth at the front.
    parts.append(P(box((0, -0.86, 0.75), (0.5, 0.2, 0.36), bev=0.02), GUN, hs.METAL))
    parts.append(P(box((0, -0.97, 0.75), (0.36, 0.02, 0.22)), glow(HOT), hs.EMIT))
    parts.append(P(box((0, -1.05, 0.5), (0.3, 0.3, 0.05), rot=(0.5, 0, 0)), GUN, hs.METAL))
    # Transformer box and thick cables.
    parts.append(P(box((0.75, 0.75, 0.55), (0.45, 0.45, 0.75), bev=0.02), paint(IVORY), hs.PAINT))
    parts.append(P(box((0.75, 0.52, 0.75), (0.3, 0.02, 0.15)), glow(AMBER), hs.EMIT))
    for k in range(2):
        parts.append(P(cable([(0.7, 0.6 - k * 0.1, 0.9), (0.45, 0.3, 1.9), (0.1, 0.1 + k * 0.1, 2.3)], 0.04, verts=6, steps=6),
                       hs.BLACK, hs.RUBBER))
    return parts, {}


# --- power -------------------------------------------------------------------------------------------

def wind_turbine():
    parts = skid(1.1, 1.1)
    parts.append(P(tube((0, 0, 0.15), (0, 0, 5.4), 0.2, r2=0.11, verts=12), paint(IVORY), hs.PAINT))
    for z in (1.5, 3.0, 4.4):
        parts.append(P(ring((0, 0, z), 0.2 - z * 0.018, 0.1, 0.06, verts=12), GUN, hs.METAL))
    parts.append(P(box((0, 0, 0.45), (0.4, 0.3, 0.5), bev=0.02), paint(GREY), hs.PAINT))
    parts.append(P(box((0, -0.16, 0.5), (0.2, 0.02, 0.12)), glow(TEAL), hs.EMIT))
    parts.append(P(box((0, 0.05, 5.6), (0.32, 1.05, 0.36), bev=0.06), paint(IVORY), hs.PAINT))  # nacelle
    parts.append(P(box((0, 0.05, 5.79), (0.2, 0.7, 0.04)), ORANGE, hs.PAINT))
    parts.append(P(box((0, 0.55, 5.62), (0.04, 0.4, 0.5), bev=0.01), paint(GREY), hs.PAINT))  # tail fin
    parts.append(P(tube((0, 0.0, 5.82), (0, 0.0, 6.0), 0.015, verts=6), GUN, hs.METAL))
    parts.append(P(tube((0, 0.0, 6.0), (0, 0.0, 6.04), 0.035, verts=8), glow(HOT), hs.EMIT))  # beacon
    rotor = [P(tube((0, 0.12, 0), (0, -0.25, 0), 0.16, r2=0.02, verts=12), paint(ORANGE), hs.PAINT)]
    for i in range(3):
        a = math.tau * i / 3
        tip = Vector((math.cos(a), 0, math.sin(a)))
        side = Vector((-math.sin(a), 0, math.cos(a)))
        blade = box((0, 0, 0), (0.05, 0.04, 1.0), bev=0.01)
        m = Matrix((side, Vector((0, 1, 0)), tip)).transposed().to_4x4()
        m = Matrix.Translation(tip * 0.62) @ m @ Matrix.Scale(1.0, 4)
        blade.data.transform(Matrix.Scale(1.0, 4))
        for v in blade.data.vertices:
            v.co.x *= 2.4 - (v.co.z + 0.5) * 1.6  # wide root, narrow tip
        blade.data.transform(m)
        blade.data.transform(Matrix.Rotation(0.18, 4, tip))
        rotor.append(P(blade, paint(IVORY, 0.05), hs.PAINT))
    return parts, {"Rotor": (rotor, (0, -0.62, 5.6))}


def geothermal_tap():
    parts = []
    parts.append(P(tube((0, 0, 0.0), (0, 0, 0.25), 1.1, r2=1.0, verts=16), paint(GUN, 0.5), hs.METAL))
    parts += bolts_ring((0, 0, 0), 0.95, 12, 0.24, ORANGE)
    parts.append(P(tube((0, 0, 0.25), (0, 0, 1.6), 0.55, verts=16), paint(IVORY, 0.3), hs.PAINT))
    parts.append(P(ring((0, 0, 0.9), 0.6, 0.5, 0.18, verts=16), glow(HOT), hs.EMIT))
    parts.append(P(tube((0, 0, 1.6), (0, 0, 1.95), 0.7, r2=0.6, verts=16), paint(GREY, 0.3), hs.METAL))
    parts.append(P(ring((0, 0, 2.0), 0.62, 0.52, 0.12, verts=16), GUN, hs.METAL))  # turbine shroud
    # Steam pipes down into the ground and a heat exchanger box.
    for i in range(4):
        a = math.tau * i / 4 + 0.785
        x, y = math.cos(a), math.sin(a)
        parts.append(P(cable([(x * 0.5, y * 0.5, 1.4), (x * 0.95, y * 0.95, 1.2), (x * 1.0, y * 1.0, 0.05)], 0.07, verts=8,
                             steps=5), paint(ORANGE, 0.3), hs.METAL))
    parts.append(P(box((0.85, -0.85, 0.55), (0.5, 0.4, 0.6), bev=0.02), paint(IVORY), hs.PAINT))
    parts += screen((0.85, -1.06, 0.62), 0.3, 0.2, AMBER)
    turbine = [P(tube((0, 0, -0.06), (0, 0, 0.08), 0.12, verts=12), GUN, hs.METAL)]
    for i in range(8):
        a = math.tau * i / 8
        turbine.append(P(box((math.cos(a) * 0.3, math.sin(a) * 0.3, 0), (0.42, 0.06, 0.03), rot=(0.5, 0, a)), GREY, hs.METAL))
    return parts, {"Turbine": (turbine, (0, 0, 2.15))}


def power_cell_charger():
    parts = skid(1.0, 0.8)
    parts.append(P(box((0, 0, 0.7), (0.95, 0.7, 1.15), bev=0.04), paint(IVORY), hs.PAINT))
    parts.append(P(box((0, -0.36, 1.18), (0.85, 0.02, 0.08)), ORANGE, hs.PAINT))
    # Four cell bays with glowing cells.
    for i in range(4):
        x = -0.3 + i * 0.2
        parts.append(P(box((x, -0.3, 0.72), (0.15, 0.14, 0.5), bev=0.01), GUN, hs.METAL))
        parts.append(P(tube((x, -0.38, 0.55), (x, -0.38, 0.85), 0.045, verts=10), glow(CHEM), hs.EMIT))
    parts += screen((0, -0.36, 1.05), 0.5, 0.12, TEAL)
    parts.append(P(box((0, 0.1, 1.33), (0.6, 0.35, 0.08), bev=0.02), GUN, hs.METAL))
    for x in (-0.25, 0.25):
        parts.append(P(tube((x, 0.3, 0.3), (x, 0.3, 1.25), 0.03, verts=6), hs.COPPER, (0.35, 0.95)))
    return parts, {}


# --- automation --------------------------------------------------------------------------------------

def assembler():
    parts = skid(2.0, 1.6)
    parts.append(P(box((0, 0.25, 0.42), (1.9, 1.0, 0.55), bev=0.03), paint(IVORY), hs.PAINT))
    parts.append(P(box((0, -0.45, 0.5), (1.4, 0.45, 0.06), bev=0.01), GUN, hs.METAL))  # work tray
    parts.append(P(box((0, -0.45, 0.55), (1.2, 0.35, 0.02)), glow(AMBER), hs.EMIT))
    for x in (-0.9, 0.9):  # gantry posts
        parts.append(P(box((x, 0.55, 1.1), (0.14, 0.14, 1.4), bev=0.02), paint(ORANGE), hs.PAINT))
    parts.append(P(box((0, 0.55, 1.8), (1.95, 0.18, 0.16), bev=0.02), paint(ORANGE), hs.PAINT))
    parts.append(P(tube((0, -0.1, 0.7), (0, -0.1, 0.95), 0.18, verts=14), GUN, hs.METAL))  # arm base
    parts += screen((-0.6, -0.27, 0.55), 0.3, 0.14, AMBER)
    for x in (0.55, 0.75):
        parts.append(P(box((x, 0.7, 0.85), (0.18, 0.18, 0.18), bev=0.02), paint(GREY), hs.PAINT))  # hoppers
    arm = [P(tube((0, 0, -0.05), (0, 0, 0.35), 0.08, verts=10), paint(GREY), hs.METAL)]
    arm.append(P(box((0.25, 0, 0.42), (0.6, 0.1, 0.1), rot=(0, -0.3, 0), bev=0.02), paint(ORANGE), hs.PAINT))
    arm.append(P(box((0.6, 0, 0.32), (0.08, 0.08, 0.35), rot=(0, 0.4, 0), bev=0.01), GUN, hs.METAL))
    arm.append(P(tube((0.68, 0, 0.16), (0.68, 0, 0.1), 0.05, verts=8), glow(AMBER), hs.EMIT))
    return parts, {"Arm": (arm, (0, 0.1, 1.0))}


def transfer_link():
    parts = [P(tube((0, 0, 0), (0, 0, 0.1), 0.28, verts=12), GUN, hs.METAL)]
    parts.append(P(tube((0, 0, 0.1), (0, 0, 0.75), 0.09, verts=10), paint(IVORY), hs.PAINT))
    parts.append(P(tube((0, 0, 0.75), (0, 0, 1.05), 0.14, r2=0.06, verts=10), paint(GREY), hs.METAL))
    parts.append(P(tube((0, 0, 1.05), (0, 0, 1.12), 0.05, verts=8), glow(TEAL), hs.EMIT))
    for a in (0.0, math.pi):
        parts.append(P(box((math.cos(a) * 0.14, math.sin(a) * 0.14, 0.35), (0.06, 0.06, 0.4)), ORANGE, hs.PAINT))
    ring_part = [P(ring((0, 0, 0), 0.26, 0.2, 0.05, verts=16), GUN, hs.METAL)]
    for i in range(3):
        a = math.tau * i / 3
        ring_part.append(P(box((math.cos(a) * 0.23, math.sin(a) * 0.23, 0), (0.07, 0.07, 0.07)), glow(TEAL), hs.EMIT))
    return parts, {"Ring": (ring_part, (0, 0, 0.9))}


def auto_sorter():
    parts = skid(1.4, 1.2)
    parts.append(P(box((0, 0, 0.45), (1.3, 1.1, 0.6), bev=0.03), paint(IVORY), hs.PAINT))
    parts.append(P(box((0, 0, 1.45), (0.5, 0.5, 0.3), bev=0.02), paint(GREY), hs.PAINT))  # input hopper
    parts.append(P(tube((0, 0, 1.6), (0, 0, 1.75), 0.34, r2=0.4, verts=4), GUN, hs.METAL))
    for x in (-0.55, 0.55):
        parts.append(P(box((x, 0, 1.05), (0.1, 0.5, 0.25), bev=0.01), paint(ORANGE), hs.PAINT))  # drum bearings
    # Three output chutes, each with a light.
    for i, c in enumerate((TEAL, AMBER, GREEN)):
        a = -0.6 + i * 0.6
        parts.append(P(box((math.sin(a) * 0.6, -math.cos(a) * 0.6, 0.35), (0.25, 0.25, 0.2), rot=(0.4, 0, a), bev=0.01), GUN,
                       hs.METAL))
        parts.append(P(box((math.sin(a) * 0.56, -math.cos(a) * 0.56, 0.58), (0.12, 0.02, 0.05), rot=(0, 0, a)), glow(c), hs.EMIT))
    drum = [P(tube((-0.48, 0, 0), (0.48, 0, 0), 0.22, verts=12), paint(GREY), hs.METAL)]
    for i in range(6):
        a = math.tau * i / 6
        drum.append(P(box((0, math.cos(a) * 0.22, math.sin(a) * 0.22), (0.9, 0.05, 0.05)), ORANGE, hs.PAINT))
    return parts, {"Drum": (drum, (0, 0, 1.05))}


KINDS = {
    "bioreactor": bioreactor, "chem_lab": chem_lab, "arc_furnace": arc_furnace, "wind_turbine": wind_turbine,
    "geothermal_tap": geothermal_tap, "power_cell_charger": power_cell_charger, "assembler": assembler,
    "transfer_link": transfer_link, "auto_sorter": auto_sorter,
}


def build(name):
    lib.reset()
    hs.setup_materials()
    hs.CTX["weather"] = 0.4
    parts, moving = KINDS[name]()
    objs = [hs.finish(parts, "Model", ao_distance=0.35)]
    for part_name, (pparts, pivot) in moving.items():
        # Parts are modelled around their pivot; move them into place, then put the origin back there.
        for p in pparts:
            p.data.transform(Matrix.Translation(Vector(pivot)))
        o = hs.finish(pparts, part_name, ao_distance=0.15, pivot=pivot)
        objs.append(o)
    return objs


def render_preview(name, objs, out_dir):
    hs.preview_material()
    lib.setup_render(800, 640, samples=24)
    lib.world((0.42, 0.45, 0.5), 0.8)
    lib.light("SUN", (8, -10, 12), 3.0, (1.0, 0.9, 0.8))
    import bpy
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    c = (lo + hi) * 0.5
    span = (hi - lo).length
    lib.camera(tuple(c + Vector((span * 0.7, -span * 0.9, span * 0.45))), tuple(c), lens=40)
    lib.render(os.path.join(out_dir, name + ".png"))


def main():
    a = lib.args()
    only = [x for x in a.get("only", "").split(",") if x]
    out = a["out"] or os.path.join(os.path.dirname(__file__), "..", "..", "assets", "models", "power")
    for name in KINDS:
        if only and name not in only:
            continue
        objs = build(name)
        print("MACHINE %s tris: %d" % (name, hs.tri_count(objs)))
        lib.export_glb(os.path.join(out, name + ".glb"))
        if a["renders"]:
            os.makedirs(a["renders"], exist_ok=True)
            render_preview(name, objs, a["renders"])


if __name__ == "__main__":
    main()
