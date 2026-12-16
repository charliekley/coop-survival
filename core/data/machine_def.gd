class_name MachineDef
extends ContentDef
## Behaviour data for a machine (generator, extractor, smelter, storage, fabricator...).

## Behaviour id implemented in code: "generator_solar", "generator_biomass", "extractor",
## "processor", "storage", "fabricator", "oxygenator".
@export var behaviour: String = ""
## Recipe station id this machine processes (for processors/fabricators), matching RecipeDef.station.
@export var station: String = ""
## Positive = produces power, negative = consumes (watts, abstract units).
@export var power: float = 0.0
## Range in meters for automatic power links to other machines/poles.
@export var link_range: float = 8.0
@export var input_slots: int = 0
@export var output_slots: int = 0
## Seconds per produced unit for extractors / time multiplier for processors.
@export var work_time: float = 5.0
## Fixed item produced by extractors (empty = mine the nearest ore node) / burned by biomass generators.
@export var item_id: String = ""
## Free-form extra parameters.
@export var params: Dictionary = {}
