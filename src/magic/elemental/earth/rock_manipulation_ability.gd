class_name RockManipulationAbility
extends Ability
## Earth ability "Rock Extraction and Manipulation".
##
## - Gather: aim at any earth (the floor, a cliff face, a column, the inside of a hole) and hold
##   the trigger. The earth there is gripped, and the longer you hold, the bigger the chunk
##   (as far as energy allows). Release: the chunk is torn out of the terrain for good, leaving
##   a hole of the same shape, and rises to you. By default it is a squared-off block: on the
##   floor one of its sides faces the caster, on a wall its sides are level. It is the matter
##   that was there, so it weighs what that matter weighs: open ground gives a full chunk, a
##   thin wall or the edge of a hole less, and bedrock nothing. Cutting through something's
##   support makes it break off.
## - Manipulate: it levitates in front of you and follows your aim; `adjust` (mouse wheel)
##   pushes it away or pulls it closer. The caster's force is limited, so heavy rocks lag.
## - Accumulate and release: press the trigger to throw it at the crosshair; hold first to
##   charge a faster throw. The launch solves the arc so the rock lands where you aim; after
##   that, gravity and collisions are in charge.
## - `secondary` drops the rock or cancels a pull. Aiming at a loose rock (even one in flight)
##   and pressing the trigger grabs it instead of pulling a new one.

enum State { IDLE, PULLING, LIFTING, HOLDING }

## Even a quick click grips the earth this long before tearing the chunk out (s).
const MIN_PULL_TIME := 0.1
## Time a torn-out chunk takes to rise out of its hole (s).
const LIFT_TIME := 0.24
## How long the arms keep pointing at the target after a throw (s).
const FOLLOW_THROUGH_TIME := 0.3
const AIM_RAY_LENGTH := 150.0

var data: RockManipulationDefinition
var state := State.IDLE
## The rock being lifted or held.
var rock: Rock
## Current distance between the caster and the held rock (m).
var hold_distance := 2.8

var _target: Dictionary = {}
var _pull_point := Vector3.ZERO
var _pull_normal := Vector3.UP
var _pull_facing := Vector3.FORWARD
var _pull_time := 0.0
var _pull_amount := 0.0
var _pull_seed := 0
## Seed of the next chunk's shape, so the target preview shows the shape that will be pulled.
var _next_seed := 0
var _pull_id := 0
## What the current pull would take: {"volume", "mass", "material"}.
var _pull_estimate: Dictionary = {}
var _release_requested := false
var _lift_time := 0.0
var _lift_from := Vector3.ZERO
var _lift_to := Vector3.ZERO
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
	_rng.randomize()
	_next_seed = _rng.randi()
	var room := SphereShape3D.new()
	room.radius = data.max_chunk_size * 0.5
	_room_query.shape = room
	_room_query.collision_mask = PhysicsLayers.CHARACTERS | PhysicsLayers.STRUCTURES | PhysicsLayers.OBJECTS


func tick(intent: CharacterIntent, delta: float) -> void:
	_follow_through = maxf(_follow_through - delta, 0.0)
	var trigger := intent.button(data.trigger_button)
	var secondary := intent.button(&"secondary")
	if trigger == null or secondary == null:
		return
	match state:
		State.IDLE:
			_update_target(intent)
			if trigger.pressed:
				_start()
		State.PULLING:
			_tick_pulling(trigger, secondary, delta)
		State.LIFTING:
			_tick_lifting(secondary, delta)
		State.HOLDING:
			_tick_holding(intent, trigger, secondary, delta)


func cancel() -> void:
	match state:
		State.PULLING:
			world.emit_effect(&"rock_pull_cancelled", _pull_point, {"id": _pull_id})
		State.LIFTING:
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
		State.PULLING, State.LIFTING:
			return 0.55
		State.HOLDING:
			if not is_instance_valid(rock):
				return 1.0
			var heaviness := clampf(inverse_lerp(data.light_rock_mass, data.heavy_rock_mass, rock.mass), 0.0, 1.0)
			return lerpf(1.0, 0.7, heaviness) * (0.85 if _charging else 1.0)
	return 1.0


func get_hint() -> String:
	match state:
		State.PULLING:
			return "Hold {primary} for a bigger chunk (%s) · release to tear it out · {secondary} cancels" % _describe(_pull_estimate)
		State.LIFTING:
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
				return "Hold {primary} to tear a chunk of %s out" % TerrainMaterials.name_of(_target.get("material", TerrainMaterials.SOIL))
			return String(_target.get("reason", ""))
	return "Aim at the ground, a cliff or a column to pull a chunk out"


func get_target_preview() -> Dictionary:
	match state:
		State.IDLE:
			return _target
		State.PULLING:
			var preview := {"kind": &"pulling", "position": _pull_point, "normal": _pull_normal, "valid": true}
			preview.merge(_carve_for(_pull_amount, _pull_seed).get_opening())
			return preview
		State.LIFTING, State.HOLDING:
			return {"kind": &"held", "object": rock, "valid": true}
	return {}


func get_charge() -> float:
	if state == State.PULLING:
		return _pull_amount
	if state == State.HOLDING and _charging:
		return _charge_amount()
	return -1.0


func get_focus_point() -> Variant:
	if state == State.PULLING:
		return _pull_point + _pull_normal * 0.5
	if (state == State.LIFTING or state == State.HOLDING) and is_instance_valid(rock):
		return rock.global_position
	if _follow_through > 0.0:
		return _follow_through_point
	return null

#endregion

#region Pulling a chunk out of the terrain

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
		_begin_pull(_target["position"], _target.get("normal", Vector3.UP))
		return
	world.emit_effect(&"ability_failed", caster.get_center(), {"reason": _target.get("reason", "")})


func _begin_pull(point: Vector3, normal: Vector3) -> void:
	state = State.PULLING
	_pull_point = point
	_pull_normal = normal
	_pull_facing = _facing_for(point, normal)
	_pull_time = 0.0
	_pull_amount = 0.0
	_pull_seed = _next_seed
	_next_seed = _rng.randi()
	_pull_id = _rng.randi()
	_pull_estimate = _measure(0.0)
	_release_requested = false
	world.emit_effect(&"rock_pull_started", point, {"id": _pull_id})


func _tick_pulling(trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if secondary.pressed:
		world.emit_effect(&"rock_pull_cancelled", _pull_point, {"id": _pull_id})
		_clear_state()
		return
	_pull_time += delta
	if not trigger.held:
		_release_requested = true
	if not _release_requested and _pull_amount < 1.0:
		# Pulling longer grips more earth, as far as the energy allows.
		var next_amount := minf(_pull_amount + delta / data.pull_time, 1.0)
		var estimate := _measure(next_amount)
		if magic.can_pay(_cost_for(estimate)):
			_pull_amount = next_amount
			_pull_estimate = estimate
	if _release_requested and _pull_time >= MIN_PULL_TIME:
		_tear_out()


## Takes the gripped chunk out of the terrain and starts lifting it out of its hole.
func _tear_out() -> void:
	var carve := _carve_for(_pull_amount, _pull_seed)
	var estimate := world.terrain.measure(carve)
	var cost := _cost_for(estimate)
	var piece: TerrainPiece = null
	if float(estimate["volume"]) >= data.min_chunk_volume and magic.can_pay(cost):
		piece = world.terrain.extract(carve, _size_for(_pull_amount) / data.chunk_detail)
	if piece == null:
		# The earth changed under the grip (or energy ran out): nothing comes out.
		world.emit_effect(&"rock_pull_cancelled", _pull_point, {"id": _pull_id})
		world.emit_effect(&"ability_failed", caster.get_center(), {"reason": "Not enough earth here"})
		_clear_state()
		return
	magic.pay(cost)
	rock = Rock.new()
	rock.build_from_piece(piece)
	rock.position = piece.center
	world.spawn(rock, rock.kind)
	rock.begin_emerging()
	rock.reset_physics_interpolation()
	_lift_from = piece.center
	_lift_to = piece.center + _pull_normal * _lift_height(piece)
	_lift_time = 0.0
	state = State.LIFTING
	world.emit_effect(&"rock_extracted", _pull_point, {
		"id": _pull_id,
		"radius": carve.get_surface_radius(),
		"mass": piece.mass,
		"material": piece.main_material,
	})


## Raises the chunk out of its hole, shaking a little as it tears free, then takes hold of it.
func _tick_lifting(secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(rock) or rock.is_dissolving():
		_clear_state()
		return
	_lift_time += delta
	var t := clampf(_lift_time / LIFT_TIME, 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - t, 3.0)
	var shake := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * 0.03 * (1.0 - t)
	rock.global_position = _lift_from.lerp(_lift_to, eased) + shake
	if secondary.pressed:
		rock.end_emerging()
		rock.release(Vector3.ZERO, 0.25)
		world.emit_effect(&"rock_dropped", rock.global_position, {})
		_clear_state()
		return
	if t >= 1.0:
		rock.end_emerging()
		_take(rock)
		rock.linear_velocity = _pull_normal * 4.0


## How far the chunk must rise along the surface normal for its lowest point to clear the
## surface it came from.
func _lift_height(piece: TerrainPiece) -> float:
	var deepest := 0.0
	for point in piece.hull:
		deepest = minf(deepest, point.dot(_pull_normal))
	var surface := (_pull_point - piece.center).dot(_pull_normal)
	return maxf(surface - deepest, 0.0) + 0.12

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

## Finds what pressing the trigger would do: grab the loose rock under the crosshair, or pull a
## chunk out of the terrain under the crosshair (any surface: floor, walls, cliffs), or out of
## the ground along the aim when the crosshair is on something else or too far.
func _update_target(intent: CharacterIntent) -> void:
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
	var carve := _carve_at(point, normal, _facing_for(point, normal), data.min_chunk_size, _next_seed)
	var estimate := {}
	var reason := ""
	if _too_close(point):
		reason = "Too close"
	elif material == TerrainMaterials.BEDROCK:
		reason = "Bedrock is too hard to pull"
	elif not _has_room(point, normal):
		reason = "No room here"
	else:
		estimate = terrain.measure(carve)
		if float(estimate["volume"]) < data.min_chunk_volume:
			reason = "Not enough earth here"
		elif not magic.can_pay(_cost_for(estimate)):
			reason = "Not enough energy"
	_target = {
		"kind": &"extract",
		"position": point,
		"normal": normal,
		"material": estimate.get("material", material),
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
	var radius := (_room_query.shape as SphereShape3D).radius
	_room_query.transform = Transform3D(Basis.IDENTITY, point + normal * (radius + 0.05))
	return caster.get_world_3d().direct_space_state.intersect_shape(_room_query, 1).is_empty()

#endregion

func _clear_state() -> void:
	state = State.IDLE
	rock = null
	_charging = false
	_charge_time = 0.0
	_release_requested = false
	_pull_estimate = {}


## The region the current pull grips at `amount` (0..1).
func _carve_for(amount: float, seed_value: int) -> TerrainCarve:
	return _carve_at(_pull_point, _pull_normal, _pull_facing, _size_for(amount), seed_value)


func _carve_at(point: Vector3, normal: Vector3, facing: Vector3, size: float, seed_value: int) -> TerrainCarve:
	return TerrainCarve.shaped(data.chunk_shape, point, normal, facing, size, seed_value)


## Width (m) of the region gripped at `amount` (0..1).
func _size_for(amount: float) -> float:
	return lerpf(data.min_chunk_size, data.max_chunk_size, amount)


## Which way a block's sides line up: on the floor (or a ceiling) one side faces the caster, on
## a wall or a slope they are level.
func _facing_for(point: Vector3, normal: Vector3) -> Vector3:
	if absf(normal.y) > 0.7:
		return caster.global_position - point
	return Vector3.UP


## What the current pull would take at `amount` (0..1).
func _measure(amount: float) -> Dictionary:
	return world.terrain.measure(_carve_for(amount, _pull_seed))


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
