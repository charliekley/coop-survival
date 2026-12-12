class_name GroundWearConfig
extends Resource
## Tunables of emergent worn trails (GroundWear; data: `ground_wear_config.tres`).
##
## Wear is 0..1 per cell and saturates: each meter walked adds `wear_per_meter x (1 - wear)`, so a pass
## over a cell adds roughly 1-2 x wear_per_meter (less off the cell centre). With the defaults (and the terrain
## shader's `wear_visible` = 0.03..0.6) a first barely perceptible darkening shows after ~90 passes over
## the same spot, a faint trail after ~250 and an established path after ~1000-1500 (wear ~0.8).

## Side of one wear cell (m). 2 m on a 640 m world = 320 x 320 cells (100 KB of levels).
@export var cell_size: float = 2.0
## Wear added per meter walked over a fresh cell (before saturation).
@export var wear_per_meter: float = 0.001
## Multiplier while sprinting (horizontal speed at least `sprint_speed`).
@export var sprint_mult: float = 1.6
@export var sprint_speed: float = 7.0
## Moving slower than this (m/s) leaves no wear (standing, shuffling at a bench).
@export var min_speed: float = 0.8
## Faster than this (m/s) is a teleport, respawn or fall: ignored.
@export var max_speed: float = 14.0
## Feet within this height (m) of the terrain count as walking on the ground (not on a floor or jumping).
@export var ground_tolerance: float = 0.6
## Seconds between position samples of every player (server).
@export var sample_interval_s: float = 0.25
## Seconds between sparse updates of changed cells to clients (server).
@export var broadcast_interval_s: float = 4.0
## Most cells sent in one update; the rest wait for the next one.
@export var max_cells_per_update: int = 4096
## Wear lost per real hour on every worn cell (trails nobody uses slowly grow back).
@export var decay_per_hour: float = 0.01
## Seconds between decay passes (server).
@export var decay_interval_s: float = 60.0
## Seconds between uploads of the wear texture to the GPU (clients with visuals).
@export var gpu_upload_interval_s: float = 1.0
