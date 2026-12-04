class_name WaterBendingDefinition
extends AbilityDefinition
## Tuning of the water ability "Water Bending".
## The values in use live in data/magic/water/water_bending.tres (edit it in the Inspector).

@export_group("Drawing water")
## How far from the caster water can be drawn out of a pond or a puddle (m).
@export var draw_range := 12.0
## Water (m³) a click draws out at first (the mouse wheel changes it: see WaterBendingAbility).
@export var draw_volume := 0.5
## Radius (m) of the water's surface a small draw (WaterBendingAbility.DRAW_RADIUS_VOLUME) is taken
## from (more in the middle; more water is taken from wider).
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
## Energy cost of drawing water, and of taking hold of water in the air (whatever the water, for
## now: prices per m³ come with handover 11 step 3).
@export var draw_cost := 4.0
@export var grab_cost := 3.0

@export_group("Control")
## Most water (m³) the caster can hold at each mastery level (level 1 first): steeply more, as rock
## lifting.
@export var capacity := PackedFloat32Array([20.0, 45.0, 80.0, 150.0])
## Strength of the caster's control at each mastery level (1 = the grip in `control_grip`).
@export var control_strength := PackedFloat32Array([0.7, 0.85, 1.0, 1.2])
## A ball held along the aim (small water, see WaterBendingAbility.AIMED_HOLD_VOLUME): the most
## acceleration (m/s²) the control field gives its water, at a strength of 1 (it must beat gravity,
## about 13.7 m/s² on water, to hold it up: LiquidShell.grip).
@export var control_grip := 90.0
## Furthest (m) its form goes ahead of the water's middle towards where the water should be: the
## water is drawn after it as fast as the control can draw it.
@export var control_lead := 0.6
## How strongly the water's middle is brought to the form (1/s²), and how quickly its velocity comes
## to the form's (1/s), at a strength of 1 (stiffer for a stronger bender).
@export var control_stiffness := 60.0
@export var control_damping := 12.0
## Share of the strength left when holding as much water as the caster can.
@export var full_load_strength := 0.8
## Below this much energy the control weakens, down to `weakest_strength` of it at none.
@export var weak_energy := 30.0
@export var weakest_strength := 0.15
## Moved much faster than it can follow, the water slips from the control: past `slip_speed`
## (m/s) between where the water is asked to go and how it moves, the strength drops, down to
## `slipping_strength` of it at three times that, and the water lags behind (none is lost).
@export var slip_speed := 8.0
@export var slipping_strength := 0.3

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
