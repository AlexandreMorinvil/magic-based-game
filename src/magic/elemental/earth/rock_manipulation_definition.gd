class_name RockManipulationDefinition
extends AbilityDefinition
## Tuning of the earth ability "Rock Extraction and Manipulation".
## The values in use live in data/magic/earth/rock_manipulation.tres (edit it in the Inspector).

@export_group("Targeting")
## How far away (horizontally) a rock can be pulled out of the ground (m).
@export var extract_range := 14.0
## Closest distance to the caster a rock can be pulled out (m).
@export var min_extract_distance := 1.6
## How far away a loose rock can be grabbed (m).
@export var grab_range := 24.0

@export_group("Pulling")
## Seconds of pulling to go from the smallest to the biggest rock.
@export var pull_time := 1.0
## Average diameter of the smallest and biggest rocks (m).
@export var min_rock_size := 0.5
@export var max_rock_size := 1.4
## Mass of the smallest and biggest rocks (kg).
@export var min_rock_mass := 10.0
@export var max_rock_mass := 140.0
## Shapes how mass grows with size (higher: mass rises mostly near the biggest sizes).
@export var mass_curve := 1.6
## Energy cost of the smallest and biggest rocks, and of grabbing a loose rock.
@export var min_cost := 8.0
@export var max_cost := 24.0
@export var grab_cost := 4.0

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
