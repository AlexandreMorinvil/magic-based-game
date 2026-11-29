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
## Shape of the region of earth taken: BLOCK, a squared-off block cut out of the surface, or
## LUMP, a rounded, irregular lump scooped out of it.
@export var chunk_shape: TerrainCarve.Shape = TerrainCarve.Shape.BLOCK
## Width (m) of the region a click tears out (a lump of the same size holds about as much earth
## as the block). The chunk is the matter that region really holds: open ground gives a full
## chunk, a thin wall or the edge of a hole gives less, bedrock nothing.
@export var chunk_size := 0.82
## While aiming at earth, the mouse wheel changes the size by `chunk_size_step`, between the
## smallest and the biggest chunk (m).
@export var min_chunk_size := 0.46
@export var max_chunk_size := 1.18
@export var chunk_size_step := 0.12
## Below this much matter (m³) there is nothing worth pulling.
@export var min_chunk_volume := 0.03
## Detail of a chunk's shape: its size divided by this gives the sampling step.
@export var chunk_detail := 8.0
## Energy cost of pulling a chunk: a base cost plus a cost per kilogram of matter.
@export var pull_base_cost := 6.0
@export var pull_cost_per_kg := 0.13
## Energy cost of grabbing a loose rock.
@export var grab_cost := 4.0

@export_group("Lifting heavy rock")
## Heaviest rock (kg) the caster can lift at each mastery level (level 1 first). It is what can
## be grabbed, and what can be cut free of the ground and lifted whole.
@export var lift_capacity := PackedFloat32Array([600.0, 2500.0, 10000.0, 30000.0])
## Rock up to this heavy (kg), or this share of the capacity if that is more, is lifted at once:
## no charge, no strain, and holding it costs nothing.
@export var effortless_mass := 300.0
@export var effortless_share := 0.12
## Heavier rock needs the button held before it comes up: from `min_lift_time` just above the
## effortless weight to `max_lift_time` at the capacity (s). `lift_time_curve` shapes how it
## grows in between (1 = evenly).
@export var min_lift_time := 0.4
@export var max_lift_time := 2.4
@export var lift_time_curve := 0.9
## Holding the button at least this long (s) cuts a piece of rock free of the ground instead of
## tearing a chunk out of it (a shorter click does that). It is also the shortest a cut takes.
@export var sever_hold_time := 0.25
## Energy cost of lifting rock heavier than the effortless weight: `lift_cost` times its weight
## over the capacity, on top of `grab_cost`. Cutting it free of the ground adds `sever_cost`.
@export var lift_cost := 46.0
@export var sever_cost := 8.0
## Energy drained per second while holding rock heavier than the effortless weight, at the
## capacity (less for lighter rock; `hold_drain_curve` shapes how much less). Energy doesn't come
## back meanwhile, and the rock is dropped when it runs out.
@export var hold_drain := 7.0
@export var hold_drain_curve := 1.3
## How high (m) a heavy rock is first heaved up where it stood, before it comes to the caster.
@export var heave_height := 0.7

@export_group("Rising")
## Energy (J) of the burst that tears a chunk free: it shoots out of its hole at
## sqrt(2 x energy / mass), so light chunks snap out and heavy ones heave out with more inertia.
## Every chunk the ability pulls today (10 to 170 kg) is out in under 0.15 s, the small ones in
## a few hundredths; boulders of a tonne or more would take most of a second.
@export var rise_energy := 16000.0
## Limits of that speed (m/s): even the lightest chunk can't leave faster, even the heaviest
## not slower.
@export var max_rise_speed := 24.0
@export var min_rise_speed := 3.0
## Share of its rise speed the chunk keeps as it clears the hole. The caster's grip takes over
## from there, and catches a light chunk at once while a heavy one carries on a little.
@export var rise_carry := 0.35
## Most the chunk tilts (degrees) as it tears free, in a random direction.
@export var rise_tilt := 7.0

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
## Beyond this mass (kg) the force grows with the rock's mass to the power `big_hold_exponent`,
## so a boulder still moves, only more slowly and with more inertia than a chunk.
@export var big_hold_mass := 450.0
@export var big_hold_exponent := 0.75
## A light and a heavy rock (kg): carrying a heavy one slows the caster down.
@export var light_rock_mass := 10.0
@export var heavy_rock_mass := 140.0
## Speed factor when carrying rock as heavy as the caster can lift (on top of the above).
@export var full_load_speed := 0.6
## Speed factor while straining to cut a rock free or to lift a heavy one.
@export var strain_speed := 0.35

@export_group("Throwing")
## Energy (J) given to a thrown rock: heavier rocks fly slower but carry more momentum.
@export var throw_energy := 18000.0
@export var min_throw_speed := 14.0
@export var max_throw_speed := 38.0
## Rock heavier than `big_hold_mass` is hurled more slowly: the lowest speed drops with its mass,
## down to `min_heavy_throw_speed` (m/s).
@export var min_heavy_throw_speed := 6.0
## Seconds of holding the button to reach a full charge.
@export var charge_time := 0.9
## Keeping the button held this long (s) after the click that tears a chunk out winds up a throw
## as soon as the chunk is held: letting go throws it. 0 turns this off.
@export var quick_throw_hold := 0.3
## Launch speed multiplier at full charge.
@export var charge_speed_multiplier := 1.4
## Extra energy cost of a fully charged throw.
@export var full_charge_cost := 10.0


func create_ability(magic: MagicSystem) -> Ability:
	return RockManipulationAbility.new(self, magic)


## Heaviest rock (kg) a caster of this mastery level (1 and up) can lift.
func capacity_at(mastery: int) -> float:
	if lift_capacity.is_empty():
		return 450.0
	return lift_capacity[clampi(mastery - 1, 0, lift_capacity.size() - 1)]


## Rock up to this mass (kg) is lifted at once and held for free at this mastery level.
func effortless_at(mastery: int) -> float:
	return maxf(effortless_mass, effortless_share * capacity_at(mastery))


## Seconds of holding the button before rock of `mass` kg comes up at this mastery level (0 for
## effortless rock).
func lift_time_at(mass: float, mastery: int) -> float:
	var easy := effortless_at(mastery)
	if mass <= easy:
		return 0.0
	var strain := clampf((mass - easy) / maxf(capacity_at(mastery) - easy, 1.0), 0.0, 1.0)
	return lerpf(min_lift_time, max_lift_time, pow(strain, lift_time_curve))


## How much of what the caster can lift `mass` is (0 for effortless rock, 1 at the capacity).
func load_at(mass: float, mastery: int) -> float:
	if mass <= effortless_at(mastery):
		return 0.0
	return clampf(mass / capacity_at(mastery), 0.0, 1.0)
