class_name VentConfig
extends Resource
## Thermal vent fields: a hazard zone deep in the badlands (TECH_TREE.md "Danger ladder"). Placement is a
## pure function of the world seed (VentFields); the heat damage itself lives in SurvivalConfig.

@export_group("Placement")
@export var field_count: int = 3
## Vents per field (min, max).
@export var vents_per_field: Vector2i = Vector2i(4, 7)
## Vents lie within this radius (m) of their field's centre, at least `vent_spacing` apart.
@export var field_radius: float = 11.0
@export var vent_spacing: float = 3.5
## A field centre must be at least this deep in the badlands (crisp biome weight 0..1).
@export var min_badlands_weight: float = 0.9
## Extra clearance (m) from POI clearings, landmarks and routes (is_clear_for_decor), on top of field_radius.
@export var clear_margin: float = 6.0
## Field centres stay this far (m) from every POI (crash site, pod, landmarks...).
@export var poi_clearance: float = 60.0
## ... and this far from each other.
@export var field_spacing: float = 70.0
## Vents only on fairly level ground (terrain normal Y), field centres a little stricter.
@export var min_vent_normal_y: float = 0.82
@export var min_field_normal_y: float = 0.88
@export var field_attempts: int = 400
@export var vent_attempts: int = 30
@export var seed_salt: int = 5113
## Flora, grass and rocks keep out of this radius (m) around each field centre (scorched ground).
@export var decor_clear_radius: float = 13.0

@export_group("Look")
## Charred ground (drawn by the terrain shader from VentFields.build_scorch_image): dark within this radius
## (m) of each vent; colour rgb = charred ground, alpha = darkness at a vent.
@export var scorch_radius: float = 4.5
@export var scorch_color: Color = Color(0.07, 0.05, 0.045, 0.92)
## Faint scorched tint over the whole field (alpha at the centre).
@export var field_scorch_alpha: float = 0.55
## How much the scorch edges wobble (fraction of the distance).
@export var scorch_edge_ripple: float = 0.2
## Meters per texel of the scorch image.
@export var scorch_cell: float = 1.0
## Vent mouths sink this far into the ground.
@export var scorch_lift: float = 0.2
@export var mouth_radius: Vector2 = Vector2(0.4, 1.0)
@export var mouth_height: float = 0.5
@export var mouth_color: Color = Color(0.16, 0.12, 0.1)
@export var glow_color: Color = Color(1.0, 0.45, 0.12)
@export var glow_energy: float = 2.5
@export var steam_color: Color = Color(0.95, 0.93, 0.9, 0.5)
@export var steam_amount: int = 18
@export var steam_lifetime: float = 3.2
@export var steam_height: float = 8.0
@export var steam_size: Vector2 = Vector2(1.2, 3.4)
