class_name RockManipulationAbility
extends Ability
## Earth ability "Rock Extraction and Manipulation".
##
## - Tear out: aim at any earth (the floor, a cliff face, a column, the inside of a hole) and
##   click. The chunk is torn out of the terrain at once, for good, leaving a hole of the same
##   shape, and bursts out of it: a dry, abrupt rise. The burst gives every chunk the same
##   energy, so a light chunk snaps out in a few hundredths of a second and a heavy one heaves
##   out with more inertia. By default it is a squared-off block: on the floor one of its sides
##   faces the caster, on a wall its sides are level. While aiming, `adjust` (mouse wheel)
##   picks its size. It is the matter that was there, so it weighs what that matter weighs:
##   open ground gives a full chunk, a thin wall or the edge of a hole less, and bedrock
##   nothing. Cutting through something's support makes it break off.
## - Manipulate: it levitates in front of you and follows your aim; `adjust` (mouse wheel)
##   pushes it away or pulls it closer. The caster's force is limited, so heavy rocks lag.
## - Accumulate and release: press the trigger to throw it at the crosshair; hold first to
##   charge a faster throw. The launch solves the arc so the rock lands where you aim; after
##   that, gravity and collisions are in charge.
## - `secondary` drops the rock. Aiming at a loose rock (even one in flight) and pressing the
##   trigger grabs it instead of tearing a new one out.

enum State { IDLE, RISING, HOLDING }

## How far above the surface it came from the chunk's lowest point is when it is out (m).
const RISE_CLEARANCE := 0.12
## How far the chunk grinds sideways against its hole as it tears free (m).
const RISE_SHAKE := 0.02
## How long the arms keep pointing at the target after a throw (s).
const FOLLOW_THROUGH_TIME := 0.3
const AIM_RAY_LENGTH := 150.0

var data: RockManipulationDefinition
var state := State.IDLE
## The rock rising or held.
var rock: Rock
## Current distance between the caster and the held rock (m).
var hold_distance := 2.8
## Width (m) of the chunk the next click tears out (changed with the mouse wheel).
var chunk_size := 0.82

var _target: Dictionary = {}
## What tearing out the targeted chunk would take: {"volume", "mass", "material"}.
var _target_estimate: Dictionary = {}
## Seed of the next chunk's shape, so the target preview shows the shape that will be pulled.
var _next_seed := 0
var _pull_point := Vector3.ZERO
var _pull_normal := Vector3.UP
var _rise_time := 0.0
var _rise_duration := 0.0
var _rise_from := Vector3.ZERO
var _rise_height := 0.0
var _rise_speed := 0.0
var _rise_exit_speed := 0.0
var _rise_axis := Vector3.RIGHT
var _rise_tilt := 0.0
var _charging := false
var _charge_time := 0.0
var _follow_through := 0.0
var _follow_through_point := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _room_query := PhysicsShapeQueryParameters3D.new()


func _init(ability_definition: AbilityDefinition, owner_magic: MagicSystem) -> void:
	super(ability_definition, owner_magic)
	data = ability_definition as RockManipulationDefinition
	hold_distance = data.hold_distance
	chunk_size = clampf(data.chunk_size, data.min_chunk_size, data.max_chunk_size)
	_rng.randomize()
	_next_seed = _rng.randi()
	_room_query.shape = SphereShape3D.new()
	_room_query.collision_mask = PhysicsLayers.CHARACTERS | PhysicsLayers.STRUCTURES | PhysicsLayers.OBJECTS


func tick(intent: CharacterIntent, delta: float) -> void:
	_follow_through = maxf(_follow_through - delta, 0.0)
	var trigger := intent.button(data.trigger_button)
	var secondary := intent.button(&"secondary")
	if trigger == null or secondary == null:
		return
	match state:
		State.IDLE:
			if intent.adjust != 0:
				chunk_size = clampf(chunk_size + intent.adjust * data.chunk_size_step, data.min_chunk_size, data.max_chunk_size)
			_update_target(intent)
			if trigger.pressed:
				_start()
		State.RISING:
			_tick_rising(secondary, delta)
		State.HOLDING:
			_tick_holding(intent, trigger, secondary, delta)


func cancel() -> void:
	match state:
		State.RISING:
			if is_instance_valid(rock):
				rock.end_emerging()
				rock.release(Vector3.ZERO, 0.0)
		State.HOLDING:
			if is_instance_valid(rock) and rock.holder == caster:
				rock.release(rock.linear_velocity, 0.0)
	_clear_state()
	_target = {}
	_follow_through = 0.0


#region Queries (HUD, target marker, body animation)

func is_active() -> bool:
	return state != State.IDLE


func wants_aim_stance() -> bool:
	return state != State.IDLE or _follow_through > 0.0


func get_move_speed_multiplier() -> float:
	match state:
		State.RISING:
			return 0.7
		State.HOLDING:
			if not is_instance_valid(rock):
				return 1.0
			var heaviness := clampf(inverse_lerp(data.light_rock_mass, data.heavy_rock_mass, rock.mass), 0.0, 1.0)
			return lerpf(1.0, 0.7, heaviness) * (0.85 if _charging else 1.0)
	return 1.0


func get_hint() -> String:
	match state:
		State.RISING:
			return ""
		State.HOLDING:
			if _charging:
				return "Release {primary} to throw"
			return "{primary} throw (hold to charge) · {secondary} drop · {adjust} push / pull"
	match _target.get("kind", &""):
		&"grab":
			if _target.get("valid", false):
				return "{primary} grab this rock (%d kg)" % roundi(_target.get("mass", 0.0))
			return String(_target.get("reason", ""))
		&"extract":
			if _target.get("valid", false):
				return "{primary} tear out %s · {adjust} size" % _describe(_target_estimate)
			return String(_target.get("reason", ""))
	return "Aim at the ground, a cliff or a column to tear a chunk out"


func get_target_preview() -> Dictionary:
	match state:
		State.IDLE:
			return _target
		State.RISING, State.HOLDING:
			return {"kind": &"held", "object": rock, "valid": true}
	return {}


func get_charge() -> float:
	if state == State.HOLDING and _charging:
		return _charge_amount()
	return -1.0


func get_focus_point() -> Variant:
	if (state == State.RISING or state == State.HOLDING) and is_instance_valid(rock):
		return rock.global_position
	if _follow_through > 0.0:
		return _follow_through_point
	return null

#endregion

#region Tearing a chunk out of the terrain

func _start() -> void:
	var kind: StringName = _target.get("kind", &"")
	if kind == &"grab" and _target.get("valid", false):
		var candidate: Variant = _target.get("object")
		if is_instance_valid(candidate):
			var loose := candidate as Rock
			if loose != null and loose.can_be_grabbed_by(caster) and magic.pay(data.grab_cost):
				_take(loose)
				world.emit_effect(&"rock_grabbed", loose.global_position, {"radius": loose.get_radius()})
				return
	elif kind == &"extract" and _target.get("valid", false):
		if _tear_out(_target["position"], _target.get("normal", Vector3.UP)):
			return
	world.emit_effect(&"ability_failed", caster.get_center(), {"reason": _target.get("reason", "")})


## Takes the targeted chunk out of the terrain and sends it bursting out of its hole. False if
## nothing came out.
func _tear_out(point: Vector3, normal: Vector3) -> bool:
	var carve := _carve_at(point, normal, _facing_for(point, normal), chunk_size, _next_seed)
	var estimate := world.terrain.measure(carve)
	var cost := _cost_for(estimate)
	if float(estimate["volume"]) < data.min_chunk_volume or not magic.can_pay(cost):
		return false
	var piece := world.terrain.extract(carve, chunk_size / data.chunk_detail)
	if piece == null:
		return false
	magic.pay(cost)
	_next_seed = _rng.randi()
	_pull_point = point
	_pull_normal = normal.normalized()
	rock = Rock.new()
	rock.build_from_piece(piece)
	rock.position = piece.center
	world.spawn(rock, rock.kind)
	rock.begin_emerging()
	rock.reset_physics_interpolation()
	_begin_rise(piece)
	state = State.RISING
	world.emit_effect(&"rock_extracted", point, {
		"normal": _pull_normal,
		"radius": carve.get_surface_radius(),
		"mass": piece.mass,
		"material": piece.main_material,
	})
	return true


## Sets up the burst out of the hole. The caster gives every chunk the same energy, so it
## leaves at sqrt(2 E / m): light chunks snap out, heavy ones heave out. It is fastest at once
## (the tear) and slows down as it comes out, still moving when it clears the hole, where the
## caster's grip takes over.
func _begin_rise(piece: TerrainPiece) -> void:
	_rise_from = piece.center
	_rise_height = _rise_distance(piece)
	_rise_speed = clampf(sqrt(2.0 * data.rise_energy / rock.mass), data.min_rise_speed, data.max_rise_speed)
	_rise_exit_speed = _rise_speed * data.rise_carry
	_rise_duration = 2.0 * _rise_height / (_rise_speed + _rise_exit_speed)
	_rise_time = 0.0
	# It doesn't come out straight: it tilts a little as one side tears free before the other.
	var side := Vector3.UP if absf(_pull_normal.y) < 0.9 else Vector3.RIGHT
	_rise_axis = _pull_normal.cross(side).normalized().rotated(_pull_normal, _rng.randf() * TAU)
	_rise_tilt = deg_to_rad(data.rise_tilt) * _rng.randf_range(0.4, 1.0)


## Moves the chunk along its burst: decelerating evenly from the tear speed to the exit speed,
## tilting and grinding against the hole on the way. Then the caster takes hold of it.
func _tick_rising(secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(rock) or rock.is_dissolving():
		_clear_state()
		return
	_rise_time = minf(_rise_time + delta, _rise_duration)
	var slowing := (_rise_speed - _rise_exit_speed) / _rise_duration
	var travel := _rise_speed * _rise_time - 0.5 * slowing * _rise_time * _rise_time
	var progress := clampf(travel / _rise_height, 0.0, 1.0)
	var across := _pull_normal.cross(_rise_axis)
	var grind := (_rise_axis * _rng.randf_range(-1.0, 1.0) + across * _rng.randf_range(-1.0, 1.0)) * RISE_SHAKE * (1.0 - progress)
	rock.global_transform = Transform3D(Basis(_rise_axis, _rise_tilt * progress), _rise_from + _pull_normal * travel + grind)
	if secondary.pressed:
		rock.end_emerging()
		rock.release(_pull_normal * (_rise_speed - slowing * _rise_time), 0.25)
		world.emit_effect(&"rock_dropped", rock.global_position, {})
		_clear_state()
		return
	if _rise_time >= _rise_duration:
		rock.end_emerging()
		_take(rock)
		# It keeps its momentum: the grip catches a light chunk at once, a heavy one carries on.
		rock.linear_velocity = _pull_normal * _rise_exit_speed
		rock.angular_velocity = _rise_axis * (2.0 * _rise_tilt * _rise_exit_speed / _rise_height)


## How far the chunk must rise along the surface normal for its lowest point to clear the
## surface it came from.
func _rise_distance(piece: TerrainPiece) -> float:
	var deepest := 0.0
	for point in piece.hull:
		deepest = minf(deepest, point.dot(_pull_normal))
	var surface := (_pull_point - piece.center).dot(_pull_normal)
	return maxf(surface - deepest, 0.0) + RISE_CLEARANCE

#endregion

#region Holding and throwing

func _take(target_rock: Rock) -> void:
	rock = target_rock
	rock.grab(caster)
	state = State.HOLDING
	hold_distance = data.hold_distance
	_charging = false
	_charge_time = 0.0


func _tick_holding(intent: CharacterIntent, trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(rock) or rock.holder != caster:
		_clear_state() # Removed, or taken by someone else.
		return
	if secondary.pressed:
		rock.release(rock.linear_velocity, 0.25)
		world.emit_effect(&"rock_dropped", rock.global_position, {})
		_clear_state()
		return
	if intent.adjust != 0:
		hold_distance = clampf(hold_distance + intent.adjust * data.hold_distance_step, data.min_hold_distance, data.max_hold_distance)
	if trigger.pressed and not _charging:
		_charging = true
		_charge_time = 0.0
	if _charging:
		_charge_time += delta
		if not trigger.held:
			_throw(intent)
			return
	rock.set_hold_target(_hold_point(intent), caster.velocity, data.hold_force, _hold_spin())


## Where the held rock should float: along the aim, `hold_distance` beyond the caster, a little
## above the line of sight so it doesn't hide the target. Charging pulls it back and makes it
## tremble.
func _hold_point(intent: CharacterIntent) -> Vector3:
	var direction := intent.aim_direction
	var origin := intent.aim_origin
	var radius := rock.get_radius()
	var charge := _charge_amount()
	var chest := caster.get_center() + Vector3.UP * 0.3
	var distance := maxf((chest - origin).dot(direction), 0.0) + hold_distance - 0.8 * charge
	var point := origin + direction * distance
	var view_up := Vector3.UP - direction * direction.y
	if view_up.length_squared() > 0.001:
		point += view_up.normalized() * (0.3 + radius)
	if charge > 0.0:
		point += Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * 0.035 * charge
	point.y = maxf(point.y, caster.global_position.y + radius + 0.25)
	return point


func _hold_spin() -> Vector3:
	return Vector3(0.4, 0.9, 0.25) * (0.6 + 5.0 * _charge_amount())


func _throw(intent: CharacterIntent) -> void:
	var charge := _charge_amount()
	if not magic.pay(data.full_charge_cost * charge):
		charge = 0.0
	# Same launch energy for every rock: heavy rocks fly slower but carry more momentum.
	var speed := clampf(sqrt(2.0 * data.throw_energy / rock.mass), data.min_throw_speed, data.max_throw_speed)
	speed *= lerpf(1.0, data.charge_speed_multiplier, charge)
	var from := rock.global_position
	var target := _throw_target(intent)
	if (target - from).dot(intent.aim_direction) < 2.0:
		target = from + intent.aim_direction * 20.0 # Never throw backwards at something very close.
	rock.release(Ballistics.launch_velocity(from, target, speed, rock.get_free_gravity()), 0.35)
	_follow_through = FOLLOW_THROUGH_TIME
	_follow_through_point = target
	world.emit_effect(&"rock_thrown", from, {"speed": speed, "charge": charge, "radius": rock.get_radius()})
	_clear_state()


## Where the thrown rock's centre should pass: what the crosshair is on (ignoring the caster
## and the held rock, which can sit in the line of sight), backed off by the rock's radius
## along the surface so the rock's surface, not its centre, meets the aimed point.
func _throw_target(intent: CharacterIntent) -> Vector3:
	var origin := intent.aim_origin
	var direction := intent.aim_direction
	var skip := maxf((caster.get_center() - origin).dot(direction), 0.0)
	_ray.from = origin + direction * skip
	_ray.to = origin + direction * AIM_RAY_LENGTH
	_ray.collision_mask = PhysicsLayers.AIM_TARGETS
	_ray.exclude = [caster.get_rid(), rock.get_rid()]
	var hit := caster.get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty():
		return _ray.to
	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	return point + normal * rock.get_radius()

#endregion

#region Targeting

## Finds what pressing the trigger would do: grab the loose rock under the crosshair, or tear a
## chunk out of the terrain under the crosshair (any surface: floor, walls, cliffs), or out of
## the ground along the aim when the crosshair is on something else or too far.
func _update_target(intent: CharacterIntent) -> void:
	_target_estimate = {}
	var origin := intent.aim_origin
	var direction := intent.aim_direction
	var skip := maxf((caster.get_center() - origin).dot(direction), 0.0)
	_ray.from = origin + direction * skip
	_ray.to = origin + direction * AIM_RAY_LENGTH
	_ray.collision_mask = PhysicsLayers.AIM_TARGETS
	_ray.exclude = [caster.get_rid()]
	var hit := caster.get_world_3d().direct_space_state.intersect_ray(_ray)
	if not hit.is_empty():
		var loose := hit["collider"] as Rock
		if loose != null and loose.can_be_grabbed_by(caster) and loose.global_position.distance_to(caster.get_center()) <= data.grab_range:
			var reason := ""
			if loose.mass > data.max_grab_mass:
				reason = "Too heavy to lift (%d kg)" % roundi(loose.mass)
			elif not magic.can_pay(data.grab_cost):
				reason = "Not enough energy"
			_target = {"kind": &"grab", "object": loose, "position": loose.global_position, "radius": loose.get_radius(),
				"mass": loose.mass, "valid": reason == "", "reason": reason}
			return
	var terrain := world.terrain
	if terrain == null:
		_target = {}
		return
	var ground := {}
	if not hit.is_empty():
		var hit_position: Vector3 = hit["position"]
		if Surface.is_extractable(hit["collider"]) and hit_position.distance_to(caster.get_center()) <= data.extract_range:
			ground = {"position": hit_position, "normal": hit["normal"]}
	if ground.is_empty():
		ground = _ground_along_aim(direction, hit)
	if ground.is_empty():
		_target = {}
		return
	var point: Vector3 = ground["position"]
	var normal: Vector3 = ground["normal"]
	var material := terrain.material_at(point - normal * 0.1)
	var carve := _carve_at(point, normal, _facing_for(point, normal), chunk_size, _next_seed)
	var reason := ""
	if _too_close(point):
		reason = "Too close"
	elif material == TerrainMaterials.BEDROCK:
		reason = "Bedrock is too hard to pull"
	elif not _has_room(point, normal):
		reason = "No room here"
	else:
		_target_estimate = terrain.measure(carve)
		if float(_target_estimate["volume"]) < data.min_chunk_volume:
			reason = "Not enough earth here"
		elif not magic.can_pay(_cost_for(_target_estimate)):
			reason = "Not enough energy"
	_target = {
		"kind": &"extract",
		"position": point,
		"normal": normal,
		"material": _target_estimate.get("material", material),
		"valid": reason == "",
		"reason": reason,
	}
	_target.merge(carve.get_opening())


## Ground straight ahead along the aim: just before what the crosshair is on, or at the maximum
## range. Empty if there is none.
func _ground_along_aim(direction: Vector3, hit: Dictionary) -> Dictionary:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return {}
	var reach := data.extract_range
	if not hit.is_empty():
		reach = clampf(_flat_distance(hit["position"]) - 0.8, 0.0, data.extract_range)
	var probe := caster.global_position + flat.normalized() * reach
	_ray.from = probe + Vector3.UP * 3.0
	_ray.to = probe + Vector3.DOWN * 6.0
	_ray.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.STRUCTURES
	var down := caster.get_world_3d().direct_space_state.intersect_ray(_ray)
	if down.is_empty() or not Surface.is_extractable(down["collider"]):
		return {}
	var normal: Vector3 = down["normal"]
	if normal.y <= 0.7:
		return {}
	return {"position": down["position"], "normal": normal}


## True when the point is under the caster's feet (pulling it would dig away their footing).
func _too_close(point: Vector3) -> bool:
	var feet := caster.global_position
	return _flat_distance(point) < data.min_extract_distance and point.y > feet.y - 1.5 and point.y < feet.y + 2.0


## True if nothing (character, structure, object) stands where the chunk would come out.
func _has_room(point: Vector3, normal: Vector3) -> bool:
	var room := _room_query.shape as SphereShape3D
	room.radius = chunk_size * 0.5
	_room_query.transform = Transform3D(Basis.IDENTITY, point + normal * (room.radius + 0.05))
	return caster.get_world_3d().direct_space_state.intersect_shape(_room_query, 1).is_empty()

#endregion

func _clear_state() -> void:
	state = State.IDLE
	rock = null
	_charging = false
	_charge_time = 0.0


func _carve_at(point: Vector3, normal: Vector3, facing: Vector3, size: float, seed_value: int) -> TerrainCarve:
	return TerrainCarve.shaped(data.chunk_shape, point, normal, facing, size, seed_value)


## Which way a block's sides line up: on the floor (or a ceiling) one side faces the caster, on
## a wall or a slope they are level.
func _facing_for(point: Vector3, normal: Vector3) -> Vector3:
	if absf(normal.y) > 0.7:
		return caster.global_position - point
	return Vector3.UP


func _cost_for(estimate: Dictionary) -> float:
	return data.pull_base_cost + data.pull_cost_per_kg * float(estimate.get("mass", 0.0))


## "45 kg of soil", for the hint.
func _describe(estimate: Dictionary) -> String:
	if estimate.is_empty():
		return "..."
	return "%d kg of %s" % [roundi(estimate.get("mass", 0.0)), TerrainMaterials.name_of(estimate.get("material", TerrainMaterials.SOIL))]


func _charge_amount() -> float:
	return clampf(_charge_time / data.charge_time, 0.0, 1.0) if _charging else 0.0


func _flat_distance(point: Vector3) -> float:
	var feet := caster.global_position
	return Vector2(point.x - feet.x, point.z - feet.z).length()
