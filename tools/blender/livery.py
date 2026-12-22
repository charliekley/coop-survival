"""The one palette of Landfall's hard surfaces: what people built (human) and what was here before them
(alien). Every Blender script takes its colours and surface values from here (hardsurface.py and
machine_kit.py re-export them under their older names); `game/environment/livery.gd` holds the same
numbers for meshes built in GDScript, and tests/unit/environment/test_livery.gd compares the two.
Rules, reasons and do / don't: docs/design/ART_LANGUAGE.md.

Colours are sRGB albedo. Surfaces are (roughness, metallic).
"""

# --- human ------------------------------------------------------------------------------------------
CERAMIC = (0.90, 0.875, 0.80)        # worn warm ivory: hulls, panels, casings
CERAMIC_SHADE = (0.72, 0.71, 0.665)  # the second panel tone: lower panels, wear, liners
DARK_METAL = (0.27, 0.29, 0.32)   # frames, plinths, bezels (neutral: a blue one reads as paint)
DARK_PAINT = (0.38, 0.395, 0.42)     # structure behind torn or missing panels
STEEL = (0.46, 0.495, 0.525)         # louvres, posts, brackets
ALLOY = (0.63, 0.655, 0.675)         # bare worn metal: bolts, rails, latches
RECESS = (0.055, 0.07, 0.085)        # panel gaps, vents, dead display glass
RUBBER = (0.095, 0.105, 0.115)       # cables, hoses, tyres, feet
COPPER = (0.72, 0.42, 0.25)
FREIGHT = (0.90, 0.51, 0.22)         # whole crates and containers: the same orange, long outdoors
# Safety marks only. The green share is what keeps it orange under the violet sky light: at 0.42 it went red.
ORANGE = (1.0, 0.50, 0.14)
SCREEN = (0.24, 0.95, 0.78)          # display marks, always on RECESS glass set into a bezel
AMBER = (1.0, 0.66, 0.24)            # second display colour, working lamps
RED = (0.95, 0.24, 0.16)             # alarms and tail lamps, never paint
WARM_LIGHT = (1.0, 0.86, 0.66)       # room and work lamps

PAINT = (0.5, 0.08)
PAINT_WORN = (0.6, 0.1)
# Never above 0.4 metallic: there is little but dark sky to mirror, so real metal turns black in shade.
METAL = (0.45, 0.15)
BARE = (0.36, 0.4)
MATTE = (0.85, 0.0)
GLASS = (0.14, 0.05)
LIT = (0.4, 0.0)

# Glow mask (vertex alpha): readable at night, never neon.
SCREEN_GLOW = 0.34
LAMP_GLOW = 0.5
FIRE_GLOW = 0.62
# World-space grime. Above 0.12 the shader lifts pale paint in shade, which shows at night (pod hull only).
WEATHER = 0.1

# --- alien ------------------------------------------------------------------------------------------
STONE = (0.175, 0.185, 0.235)        # blue-black stone, no panels, no bolts
STONE_HI = (0.33, 0.345, 0.41)       # where it looks up or the grain runs pale
BRONZE = (0.52, 0.42, 0.31)          # bands, rails, hinges
BRONZE_HI = (0.69, 0.56, 0.41)
SEAM = (0.30, 0.86, 0.78)            # hairlines flush in the stone, never a panel or a lamp

STONE_SURFACE = (0.62, 0.05)
BRONZE_SURFACE = METAL
SEAM_GLOW = 0.26
