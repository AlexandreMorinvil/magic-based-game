class_name RockManipulationDefinition
extends AbilityDefinition
## Tuning of the earth ability "Rock Extraction and Manipulation".
## The values in use live in data/magic/earth/rock_manipulation.tres (edit it in the Inspector).

@export_group("Targeting")
## How far from the caster a chunk can be pulled out of the terrain (m).
@export var extract_range := 14.0
## Closest distance to the caster's feet a chunk can be pulled from the ground (m).
@export var min_extract_distance := 1.6
## How far away a loose rock can be grabbed (m).
@export var grab_range := 24.0

@export_group("Pulling")
## Seconds of pulling to go from the smallest to the biggest chunk.
@export var pull_time := 1.0
## Radius (m) of the region of earth taken by the quickest pull and by a full pull. The chunk
## is the matter that region really holds: open ground gives a full chunk, a thin wall or the
## edge of a hole gives less, bedrock nothing.
@export var min_chunk_radius := 0.34
@export var max_chunk_radius := 0.82
## Below this much matter (m³) there is nothing worth pulling.
@export var min_chunk_volume := 0.03
## Detail of a chunk's shape: its radius divided by this gives the sampling step.
@export var chunk_detail := 5.0
## Energy cost of pulling a chunk: a base cost plus a cost per kilogram of matter.
@export var pull_base_cost := 6.0
@export var pull_cost_per_kg := 0.13
## Energy cost of grabbing a loose rock.
@export var grab_cost := 4.0
## Heaviest rock the caster can grab and lift (kg).
@export var max_grab_mass := 450.0

@export_group("Holding")
## Default distance between the caster and the held rock (m).
@export var hold_distance := 2.8
@export var min_hold_distance := 1.6
@export var max_hold_distance := 9.0
## Distance change per mouse-wheel notch (m).
@export var hold_distance_step := 0.6
## Force (N) the caster can exert on the rock. It is divided by the rock's mass, so heavy
## rocks follow the aim more slowly.
@export var hold_force := 2600.0
## A light and a heavy rock (kg): carrying a heavy one slows the caster down.
@export var light_rock_mass := 10.0
@export var heavy_rock_mass := 140.0

@export_group("Throwing")
## Energy (J) given to a thrown rock: heavier rocks fly slower but carry more momentum.
@export var throw_energy := 18000.0
@export var min_throw_speed := 14.0
@export var max_throw_speed := 38.0
## Seconds of holding the button to reach a full charge.
@export var charge_time := 0.9
## Launch speed multiplier at full charge.
@export var charge_speed_multiplier := 1.4
## Extra energy cost of a fully charged throw.
@export var full_charge_cost := 10.0


func create_ability(magic: MagicSystem) -> Ability:
	return RockManipulationAbility.new(self, magic)
