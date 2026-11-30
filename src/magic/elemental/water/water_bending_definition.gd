class_name WaterBendingDefinition
extends AbilityDefinition
## Tuning of the water ability "Water Bending".
## The values in use live in data/magic/water/water_bending.tres (edit it in the Inspector).

@export_group("Drawing water")
## How far from the caster water can be drawn out of a pond or a puddle (m).
@export var draw_range := 12.0
## Water (m³) a click draws out; while aiming at water, `adjust` (mouse wheel) changes it by
## `draw_volume_step`, from `min_draw_volume` to what the caster can hold.
@export var draw_volume := 0.25
@export var min_draw_volume := 0.06
@export var draw_volume_step := 0.05
## Radius (m) of the water's surface it is taken from (more in the middle).
@export var draw_radius := 1.0
## Standing in water at least this deep (m), the caster draws it from around them when not
## aiming at water.
@export var wade_depth := 0.2
## How long (s) the water takes to rise out of the surface to the caster, and how high it first
## rises above the surface (m) on the way.
@export var rise_time := 0.6
@export var rise_height := 1.0
## How far away water already in the air can be taken hold of (m).
@export var grab_range := 16.0
## Energy cost of drawing water: a base cost plus a cost per m³; and of taking hold of water in
## the air.
@export var draw_cost := 4.0
@export var draw_cost_per_m3 := 16.0
@export var grab_cost := 3.0

@export_group("Control")
## Most water (m³) the caster can hold at each mastery level (level 1 first).
@export var capacity := PackedFloat32Array([0.2, 0.35, 0.6, 1.0])
## Strength of the caster's control at each mastery level (1 = the grip in `control_grip`).
@export var control_strength := PackedFloat32Array([0.7, 0.85, 1.0, 1.2])
## Most acceleration (m/s²) the control field gives the water at its middle, at a strength of 1.
## It must beat gravity (about 13.7 m/s² on water) to hold water up: what it can't hold sags and
## drips. It falls off with the square of the share of the way left to `control_radius` (m) from
## the water's middle: water further out is let go of. (Held still, 0.25 m³ is held whole down to
## a grip of about 30, sags and drips at about 24, and falls at about 20.)
@export var control_grip := 90.0
@export var control_radius := 1.2
## Furthest (m) the form goes ahead of the water's middle towards where the water should be: the
## water is drawn after it as fast as the control can draw it, and what is held least (furthest
## out) trails behind, and is shed when it is moved too fast.
@export var control_lead := 0.6
## How strongly the water's middle is brought to the form (1/s²), how quickly the water's velocity
## comes to the form's (1/s), and how strongly stray water is gathered to the form (1/s²), at a
## strength of 1 (stiffer for a stronger bender).
@export var control_stiffness := 60.0
@export var control_damping := 12.0
@export var control_shaping := 10.0
## Share of the strength left when holding as much water as the caster can.
@export var full_load_strength := 0.8
## Below this much energy the control weakens, down to `weakest_strength` of it at none.
@export var weak_energy := 30.0
@export var weakest_strength := 0.15
## Moved much faster than it can follow, the water slips from the control: past `slip_speed`
## (m/s) between where the water is asked to go and how it moves, the strength drops, down to
## `slipping_strength` of it at three times that. What is held least (its edge) flies off.
@export var slip_speed := 8.0
@export var slipping_strength := 0.3
## Energy drained per second per m³ held. Energy doesn't come back meanwhile, and the water
## slips away when it runs out.
@export var hold_drain := 10.0

@export_group("Holding")
## Default distance between the caster and the held water (m), its limits, and the change per
## mouse-wheel notch (m).
@export var hold_distance := 2.6
@export var min_hold_distance := 1.4
@export var max_hold_distance := 6.0
@export var hold_distance_step := 0.5
## Speed factor when holding as much water as the caster can.
@export var full_load_speed := 0.85

@export_group("Throwing")
## Launch speed of thrown water (m/s), and its multiplier at a full charge.
@export var throw_speed := 16.0
@export var charge_speed_multiplier := 1.5
## Seconds of holding the button to reach a full charge, and its extra energy cost.
@export var charge_time := 0.7
@export var full_charge_cost := 6.0


func create_ability(magic: MagicSystem) -> Ability:
	return WaterBendingAbility.new(self, magic)


## Most water (m³) a caster of this mastery level can hold.
func capacity_at(mastery: int) -> float:
	if capacity.is_empty():
		return 0.3
	return capacity[clampi(mastery - 1, 0, capacity.size() - 1)]


## Strength of the control of a caster of this mastery level.
func strength_at(mastery: int) -> float:
	if control_strength.is_empty():
		return 1.0
	return control_strength[clampi(mastery - 1, 0, control_strength.size() - 1)]
