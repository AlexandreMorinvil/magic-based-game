class_name RockManipulationAbility
extends Ability
## Earth ability "Rock Extraction and Manipulation".
##
## - Gather: hold the trigger and a rock rises out of the ground at the target. The longer you
##   pull, the bigger and heavier it gets (as far as energy allows). Release: it breaks free,
##   flies to you and leaves a hollow in the ground.
## - Manipulate: it levitates in front of you and follows your aim; `adjust` (mouse wheel)
##   pushes it away or pulls it closer. The caster's force is limited, so heavy rocks lag.
## - Accumulate and release: press the trigger to throw it at the crosshair; hold first to
##   charge a faster throw. The launch solves the arc so the rock lands where you aim; after
##   that, gravity and collisions are in charge.
## - `secondary` drops the rock or cancels a pull. Aiming at a loose rock (even one in flight)
##   and pressing the trigger grabs it instead of pulling a new one.

enum State { IDLE, PULLING, HOLDING }

## Even a quick tap takes this long to bring a rock out of the ground (s).
const MIN_EMERGE_TIME := 0.22
## How long the arms keep pointing at the target after a throw (s).
const FOLLOW_THROUGH_TIME := 0.3
const AIM_RAY_LENGTH := 150.0

var data: RockManipulationDefinition
var state := State.IDLE
## The rock being pulled or held.
var rock: Rock
## Current distance between the caster and the held rock (m).
var hold_distance := 2.8

var _target: Dictionary = {}
var _pull_point := Vector3.ZERO
var _pull_normal := Vector3.UP
var _pull_time := 0.0
var _pull_amount := 0.0
var _release_requested := false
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
	var room := SphereShape3D.new()
	room.radius = data.max_rock_size * 0.4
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
		State.HOLDING:
			_tick_holding(intent, trigger, secondary, delta)


func cancel() -> void:
	if is_instance_valid(rock):
		if state == State.PULLING:
			rock.dissolve()
		elif state == State.HOLDING and rock.holder == caster:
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
		State.PULLING:
			return 0.55
		State.HOLDING:
			if not is_instance_valid(rock):
				return 1.0
			var heaviness := clampf(inverse_lerp(data.min_rock_mass, data.max_rock_mass, rock.mass), 0.0, 1.0)
			return lerpf(1.0, 0.7, heaviness) * (0.85 if _charging else 1.0)
	return 1.0


func get_hint() -> String:
	match state:
		State.PULLING:
			return "Keep holding {primary} for a bigger rock · release to lift it · {secondary} cancels"
		State.HOLDING:
			if _charging:
				return "Release {primary} to throw"
			return "{primary} throw (hold to charge) · {secondary} drop · {adjust} push / pull"
	match _target.get("kind", &""):
		&"grab":
			return "{primary} grab this rock"
		&"extract":
			if _target.get("valid", false):
				return "Hold {primary} to pull a rock out of the ground"
			return String(_target.get("reason", ""))
	return "Aim at the ground to pull a rock"


func get_target_preview() -> Dictionary:
	match state:
		State.IDLE:
			return _target
		State.PULLING:
			return {"kind": &"pulling", "position": _pull_point, "normal": _pull_normal, "radius": _radius_for(_pull_amount), "valid": true}
		State.HOLDING:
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
		return _pull_point + Vector3.UP * 0.5
	if state == State.HOLDING and is_instance_valid(rock):
		return rock.global_position
	if _follow_through > 0.0:
		return _follow_through_point
	return null

#endregion

#region Pulling a rock out of the ground

func _start() -> void:
	var kind: StringName = _target.get("kind", &"")
	if kind == &"grab":
		var candidate: Variant = _target.get("object")
		if is_instance_valid(candidate):
			var loose := candidate as Rock
			if loose != null and loose.can_be_grabbed_by(caster) and magic.pay(data.grab_cost):
				_take(loose)
				world.emit_effect(&"rock_grabbed", loose.global_position, {"radius": loose.get_radius()})
				return
	elif kind == &"extract" and _target.get("valid", false) and magic.can_pay(data.min_cost):
		_begin_pull(_target["position"], _target.get("normal", Vector3.UP))
		return
	world.emit_effect(&"ability_failed", caster.get_center(), {"reason": _target.get("reason", "")})


func _begin_pull(point: Vector3, normal: Vector3) -> void:
	state = State.PULLING
	_pull_point = point
	_pull_normal = normal
	_pull_time = 0.0
	_pull_amount = 0.0
	_release_requested = false
	var full := data.max_rock_size
	var dimensions := Vector3(full * _rng.randf_range(0.85, 1.15), full * _rng.randf_range(0.7, 1.0), full * _rng.randf_range(0.85, 1.15))
	rock = Rock.new()
	rock.build(dimensions, _rng.randi())
	world.spawn(rock, rock.kind)
	rock.begin_emerging()
	_update_emerging()
	rock.reset_physics_interpolation()
	world.emit_effect(&"rock_pull_started", point, {"id": rock.get_instance_id()})


func _tick_pulling(trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(rock) or rock.is_dissolving():
		_clear_state()
		return
	if secondary.pressed:
		world.emit_effect(&"rock_pull_cancelled", _pull_point, {"id": rock.get_instance_id()})
		rock.dissolve()
		_clear_state()
		return
	_pull_time += delta
	if not trigger.held:
		_release_requested = true
	if not _release_requested:
		# Pulling longer brings more earth out, as far as the energy allows.
		var next_amount := minf(_pull_amount + delta / data.pull_time, 1.0)
		if magic.can_pay(_cost_for(next_amount)):
			_pull_amount = next_amount
	_update_emerging()
	if _release_requested and _pull_time >= MIN_EMERGE_TIME:
		_finish_pull()


## Raises the rock with the pull and shakes it a little, as if torn out of the ground.
func _update_emerging() -> void:
	var radius := _radius_for(_pull_amount)
	var rise := smoothstep(0.0, MIN_EMERGE_TIME, _pull_time)
	var shake := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * 0.03 * (1.0 - 0.5 * rise)
	var center := _pull_point + _pull_normal * radius * lerpf(-0.9, 0.3, rise) + shake
	rock.update_emerging(center, _size_for(_pull_amount) / data.max_rock_size)


func _finish_pull() -> void:
	var amount := _pull_amount
	magic.pay(_cost_for(amount))
	var radius := _radius_for(amount)
	var extracted := rock
	extracted.finish_emerging(_size_for(amount) / data.max_rock_size, _mass_for(amount))
	_take(extracted)
	extracted.linear_velocity = _pull_normal * 5.0
	var mark := GroundMark.new()
	mark.setup(radius * 1.05, _pull_normal, _rng.randi())
	world.spawn(mark, GroundMark.KIND)
	mark.global_position = _pull_point
	world.emit_effect(&"rock_extracted", _pull_point, {"id": extracted.get_instance_id(), "radius": radius})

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

## Finds what pressing the trigger would do: grab the loose rock under the crosshair, or pull
## a rock out of extractable ground (under the crosshair, or along the aim when the crosshair
## is on something else or too far).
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
			_target = {"kind": &"grab", "object": loose, "position": loose.global_position, "radius": loose.get_radius(), "valid": true}
			return
	var ground := {}
	if not hit.is_empty():
		var hit_position: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		if Surface.is_extractable(hit["collider"]) and hit_normal.y > 0.7 and _flat_distance(hit_position) <= data.extract_range:
			ground = {"position": hit_position, "normal": hit_normal}
	if ground.is_empty():
		ground = _ground_along_aim(direction, hit)
	if ground.is_empty():
		_target = {}
		return
	var point: Vector3 = ground["position"]
	var reason := ""
	if _flat_distance(point) < data.min_extract_distance:
		reason = "Too close"
	elif not _has_room(point):
		reason = "No room here"
	elif not magic.can_pay(data.min_cost):
		reason = "Not enough energy"
	_target = {
		"kind": &"extract",
		"position": point,
		"normal": ground["normal"],
		"radius": data.min_rock_size * 0.5,
		"valid": reason == "",
		"reason": reason,
	}


## Extractable ground straight ahead along the aim: just before what the crosshair is on, or
## at the maximum range. Empty if there is none.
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


## True if nothing (character, structure, object) stands where the rock would come out.
func _has_room(point: Vector3) -> bool:
	var radius := (_room_query.shape as SphereShape3D).radius
	_room_query.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * (radius + 0.05))
	return caster.get_world_3d().direct_space_state.intersect_shape(_room_query, 1).is_empty()

#endregion

func _clear_state() -> void:
	state = State.IDLE
	rock = null
	_charging = false
	_charge_time = 0.0
	_release_requested = false


func _size_for(amount: float) -> float:
	return lerpf(data.min_rock_size, data.max_rock_size, amount)


func _radius_for(amount: float) -> float:
	return _size_for(amount) * 0.5


func _mass_for(amount: float) -> float:
	return lerpf(data.min_rock_mass, data.max_rock_mass, pow(amount, data.mass_curve))


func _cost_for(amount: float) -> float:
	return lerpf(data.min_cost, data.max_cost, amount)


func _charge_amount() -> float:
	return clampf(_charge_time / data.charge_time, 0.0, 1.0) if _charging else 0.0


func _flat_distance(point: Vector3) -> float:
	var feet := caster.global_position
	return Vector2(point.x - feet.x, point.z - feet.z).length()
