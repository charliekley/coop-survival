class_name Livery
extends RefCounted
## The one palette of hard surfaces for meshes built in GDScript: what people built (human) and what was
## here before them (alien). Same numbers as tools/blender/livery.py (test_livery.gd compares them); rules
## and do / don't in docs/design/ART_LANGUAGE.md. Colours are sRGB albedo.

# --- human -----------------------------------------------------------------------------------------
const CERAMIC := Color(0.90, 0.875, 0.80)
const CERAMIC_SHADE := Color(0.72, 0.71, 0.665)
const DARK_METAL := Color(0.27, 0.29, 0.32)
const DARK_PAINT := Color(0.38, 0.395, 0.42)
const STEEL := Color(0.46, 0.495, 0.525)
const ALLOY := Color(0.63, 0.655, 0.675)
const RECESS := Color(0.055, 0.07, 0.085)
const RUBBER := Color(0.095, 0.105, 0.115)
const COPPER := Color(0.72, 0.42, 0.25)
const FREIGHT := Color(0.90, 0.51, 0.22)
## Safety marks only. The green share keeps it orange under the violet sky light (0.42 went red).
const ORANGE := Color(1.0, 0.50, 0.14)
## Display marks, always on RECESS glass.
const SCREEN := Color(0.24, 0.95, 0.78)
const AMBER := Color(1.0, 0.66, 0.24)
const RED := Color(0.95, 0.24, 0.16)
const WARM_LIGHT := Color(1.0, 0.86, 0.66)

## Glow mask (vertex alpha) of display marks: readable at night, never neon.
const SCREEN_GLOW := 0.34
## World-space grime (UV2.x). Above 0.12 prop.gdshader lifts pale paint in shade, which shows at night.
const WEATHER := 0.1
## (roughness, metallic), as prop.gdshader reads them from UV.
const PAINT := Vector2(0.5, 0.08)
const METAL := Vector2(0.45, 0.15)
const GLASS := Vector2(0.14, 0.05)

# --- alien -----------------------------------------------------------------------------------------
const STONE := Color(0.175, 0.185, 0.235)
const STONE_HI := Color(0.33, 0.345, 0.41)
const BRONZE := Color(0.52, 0.42, 0.31)
const BRONZE_HI := Color(0.69, 0.56, 0.41)
const SEAM := Color(0.30, 0.86, 0.78)
const SEAM_GLOW := 0.26
