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
##   nothing. Cutting through something's support makes it break off. Keeping the trigger
##   held on plain earth tears the chunk out and winds up a throw at once: letting go throws
##   it at the crosshair, so a rock can be ripped out and flung in one motion, on the run.
## - Cut free and lift whole: aiming at something that sticks out of the ground (a column, a
##   step, a boulder, a spire), a short click still tears a chunk out of it, but holding the
##   trigger cuts the whole of it free, level with the ground, and lifts it. The heavier it is
##   for the caster, the longer the trigger must be held; while it is, `adjust` raises or lowers
##   the cut, to take only its top. Letting go early cancels it.
## - How much the caster can lift depends on their mastery (MagicSystem.mastery): rock up to the
##   effortless weight comes at once, heavier rock needs that charge (loose rock too), and rock
##   beyond the capacity can't be lifted at all.
## - Manipulate: it levitates in front of you and follows your aim; `adjust` (mouse wheel)
##   pushes it away or pulls it closer. The caster's force is limited, so heavy rocks lag, and
##   big ones are held to the side so they don't hide the crosshair. Holding heavy rock drains
##   energy; when it runs out, the rock is dropped.
## - Turn: while `turning` (the player holds the turn key), the mouse turns the held rock around
##   any axis and the wheel rolls it (CharacterIntent.turn); a quick tap squares it up. Once turned,
##   it is kept turned that way while held. The same grip turns it, so heavy rock turns slowly.
## - Accumulate and release: press the trigger to throw it at the crosshair; hold first to
##   charge a faster throw. The launch solves the arc so the rock lands where you aim; after
##   that, gravity and collisions are in charge. Heavy rock is hurled more slowly.
## - `secondary` drops the rock. Aiming at a loose rock (even one in flight) and pressing the
##   trigger grabs it instead of tearing a new one out.

enum State { IDLE, PRIMED, SEVERING, LIFTING, RISING, HOLDING }

## How far above the surface it came from the chunk's lowest point is when it is out (m).
const RISE_CLEARANCE := 0.12
## How far the chunk grinds sideways against its hole as it tears free (m).
const RISE_SHAKE := 0.02
## How long the arms keep pointing at the target after a throw (s).
const FOLLOW_THROUGH_TIME := 0.3
const AIM_RAY_LENGTH := 150.0
## Outcrops up to this many times the caster's capacity (and at least this mass, kg) are looked
## for, so the marker can tell they are too heavy; anything bigger is ignored.
const OUTCROP_SEARCH_FACTOR := 3.0
const OUTCROP_SEARCH_MIN_MASS := 8000.0
## Longest a heavy rock is heaved up before it comes to the caster (s).
const HEAVE_TIME := 1.5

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
## The caster is turning the held rock (for the hint).
var _turning := false
var _follow_through := 0.0
var _follow_through_point := Vector3.ZERO
## Trigger still down from a cut or a heavy lift: nothing new starts until it is let go.
var _await_release := false
## The trigger is still down from the click that tore the held chunk out, and for how long (s):
## held long enough, it winds up a throw.
var _tear_press := false
var _tear_press_time := 0.0
## Seconds the trigger has been held (primed, cutting free, lifting), and how long it must be.
var _press_time := 0.0
var _strain_time := 0.0
## What the trigger was pressed on (a copy of the target then).
var _primed: Dictionary = {}
## The outcrop being cut free, and the loose rock being lifted.
var _outcrop: TerrainOutcrop
var _strain_rock: Rock
## A heavy rock is heaved up where it stood before it comes to the caster.
var _heave_time := 0.0
var _heave_point := Vector3.ZERO
## Last outcrop found while aiming (reused while the aim stays on it), and the last grid point
## where none was found.
var _cached_outcrop: TerrainOutcrop
var _cached_mastery := 0
var _no_outcrop_point := -1
var _no_outcrop_version := -1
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
	if _await_release and not trigger.held:
		_await_release = false
	if _tear_press:
		if trigger.held:
			_tear_press_time += delta
		else:
			_tear_press = false
	match state:
		State.IDLE:
			if intent.adjust != 0:
				chunk_size = clampf(chunk_size + intent.adjust * data.chunk_size_step, data.min_chunk_size, data.max_chunk_size)
			_update_target(intent)
			if trigger.pressed and not _await_release:
				_start(trigger)
		State.PRIMED:
			_tick_primed(trigger, delta)
		State.SEVERING:
			_tick_severing(intent, trigger, secondary, delta)
		State.LIFTING:
			_tick_lifting(trigger, secondary, delta)
		State.RISING:
			_tick_rising(secondary, delta)
		State.HOLDING:
			_tick_holding(intent, trigger, secondary, delta)


func cancel() -> void:
	match state:
		State.SEVERING, State.LIFTING:
			_end_strain(false)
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
	_await_release = false


## Heaviest rock (kg) the caster can lift, at their current mastery.
func get_capacity() -> float:
	return data.capacity_at(magic.mastery)


## Seconds of holding the trigger before rock of `mass` kg comes up (0: at once).
func get_lift_time(mass: float) -> float:
	return data.lift_time_at(mass, magic.mastery)


#region Queries (HUD, target marker, body animation)

func is_active() -> bool:
	return state != State.IDLE


func is_holding() -> bool:
	return state == State.HOLDING and is_instance_valid(rock) and rock.holder == caster


func wants_aim_stance() -> bool:
	return state != State.IDLE or _follow_through > 0.0


func get_move_speed_multiplier() -> float:
	match state:
		State.SEVERING, State.LIFTING:
			return data.strain_speed
		State.HOLDING:
			# Only the weight slows the caster: tearing a chunk out or charging a throw is done
			# on the run.
			if not is_instance_valid(rock):
				return 1.0
			var heaviness := clampf(inverse_lerp(data.light_rock_mass, data.heavy_rock_mass, rock.mass), 0.0, 1.0)
			var burden := smoothstep(0.1, 1.0, rock.mass / get_capacity())
			return lerpf(1.0, 0.7, heaviness) * lerpf(1.0, data.full_load_speed, burden)
	return 1.0


func get_hint() -> String:
	match state:
		State.SEVERING:
			if _outcrop == null:
				return ""
			return "Keep holding: cutting %s free · {adjust} cut higher / lower · let go to stop" % _format_mass(_outcrop.mass)
		State.LIFTING:
			var weight := _strain_rock.mass if is_instance_valid(_strain_rock) else 0.0
			return "Keep holding: lifting %s · let go to stop" % _format_mass(weight)
		State.RISING:
			return ""
		State.HOLDING:
			if _charging:
				return "Release {primary} to throw"
			if _turning:
				return "Move the mouse to turn it · {adjust} roll it · let go of {turn} to look around (tap it to square the rock up)"
			var hint := "{primary} throw (hold to charge) · {secondary} drop · {adjust} push / pull · hold {turn} turn it"
			if is_instance_valid(rock) and data.load_at(rock.mass, magic.mastery) > 0.0:
				hint += " · holding it drains energy"
			return hint
	match _target.get("kind", &""):
		&"grab":
			if not _target.get("valid", false):
				return String(_target.get("reason", ""))
			var mass: float = _target.get("mass", 0.0)
			if get_lift_time(mass) > 0.0:
				return "Hold {primary} to lift this rock (%s)" % _format_mass(mass)
			return "{primary} grab this rock (%s)" % _format_mass(mass)
		&"extract":
			var parts := PackedStringArray()
			if _target.get("valid", false):
				var tear := "{primary} tear out %s · {adjust} size" % _describe(_target_estimate)
				if data.quick_throw_hold > 0.0 and _target.get("outcrop") == null:
					tear += " · hold to throw it at once"
				parts.append(tear)
			else:
				parts.append(String(_target.get("reason", "")))
			var outcrop: TerrainOutcrop = _target.get("outcrop")
			if outcrop != null:
				if _target.get("outcrop_valid", false):
					parts.append("hold {primary} to lift it whole (%s)" % _format_mass(outcrop.mass))
				else:
					parts.append(String(_target.get("outcrop_reason", "")))
			return " · ".join(parts)
	return "Aim at the ground, a cliff or a column to tear a chunk out"


func get_target_preview() -> Dictionary:
	match state:
		State.IDLE:
			return _target
		State.PRIMED:
			return _primed
		State.SEVERING:
			if _outcrop == null:
				return {}
			return {"kind": &"sever", "outcrop": _outcrop, "position": _outcrop.center, "valid": true, "charge": _strain_progress()}
		State.LIFTING:
			if not is_instance_valid(_strain_rock):
				return {}
			return {"kind": &"grab", "object": _strain_rock, "position": _strain_rock.global_position, "valid": true, "charge": _strain_progress()}
		State.RISING, State.HOLDING:
			return {"kind": &"held", "object": rock, "valid": true}
	return {}


func get_charge() -> float:
	match state:
		State.SEVERING, State.LIFTING:
			return _strain_progress()
		State.HOLDING:
			if _charging:
				return _charge_amount()
	return -1.0


func get_focus_point() -> Variant:
	if state == State.SEVERING and _outcrop != null:
		return _outcrop.center
	if state == State.LIFTING and is_instance_valid(_strain_rock):
		return _strain_rock.global_position
	if (state == State.RISING or state == State.HOLDING) and is_instance_valid(rock):
		return rock.global_position
	if _follow_through > 0.0:
		return _follow_through_point
	return null


func get_held_object() -> PhysicalObject:
	if (state == State.RISING or state == State.HOLDING) and is_instance_valid(rock):
		return rock
	return null


func can_turn_held() -> bool:
	return state == State.HOLDING and is_instance_valid(rock) and rock.holder == caster


func get_status_text() -> String:
	return "lifts up to %s" % _format_mass(get_capacity())

#endregion

#region Starting: tear out, cut free or grab

## The trigger went down while aiming.
func _start(trigger: IntentButton) -> void:
	var kind: StringName = _target.get("kind", &"")
	if kind == &"grab" and _target.get("valid", false):
		var candidate: Variant = _target.get("object")
		if is_instance_valid(candidate):
			var loose := candidate as Rock
			if loose != null and loose.can_be_grabbed_by(caster):
				var lift_time := get_lift_time(loose.mass)
				if lift_time > 0.0:
					_begin_lifting(loose, lift_time)
					return
				if magic.pay(data.grab_cost):
					_take(loose)
					world.emit_effect(&"rock_grabbed", loose.global_position, {"radius": loose.get_radius()})
					return
	elif kind == &"extract":
		if _target.get("outcrop") != null:
			# A click tears a chunk out, holding cuts the whole of it free: wait and see.
			_primed = _target.duplicate()
			_press_time = 0.0
			state = State.PRIMED
			if not trigger.held:
				_tick_primed(trigger, 0.0) # Pressed and let go within the same tick.
			return
		if _target.get("valid", false) and _tear_out(_target["position"], _target.get("normal", Vector3.UP)):
			return
	world.emit_effect(&"ability_failed", caster.get_center(), {"reason": _target.get("reason", "")})


## Trigger down on something that sticks out: let go quickly to tear a chunk out of it, keep
## holding to cut the whole of it free.
func _tick_primed(trigger: IntentButton, delta: float) -> void:
	_press_time += delta
	if not trigger.held:
		state = State.IDLE
		if _primed.get("valid", false) and _tear_out(_primed["position"], _primed.get("normal", Vector3.UP)):
			return
		world.emit_effect(&"ability_failed", caster.get_center(), {"reason": _primed.get("reason", "")})
		return
	if _press_time < data.sever_hold_time:
		return
	var outcrop := _current_outcrop(_primed.get("outcrop"), _primed)
	var reason := _outcrop_problem(outcrop) if outcrop != null else "Nothing to lift here any more"
	if reason != "":
		state = State.IDLE
		_await_release = true
		world.emit_effect(&"ability_failed", caster.get_center(), {"reason": reason})
		return
	_outcrop = outcrop
	_strain_time = maxf(data.sever_hold_time, get_lift_time(outcrop.mass))
	state = State.SEVERING
	_begin_strain(&"sever", outcrop.center, outcrop.mass, outcrop)


## Holding the trigger on an outcrop until it comes free. `adjust` moves the cut.
func _tick_severing(intent: CharacterIntent, trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if not trigger.held or secondary.pressed:
		_end_strain(false)
		_await_release = trigger.held
		_clear_state()
		return
	_press_time += delta
	var outcrop := _current_outcrop(_outcrop, _primed)
	if outcrop == null or _outcrop_problem(outcrop) != "":
		_fail_strain(_outcrop_problem(outcrop) if outcrop != null else "It's gone")
		return
	if intent.adjust != 0:
		var recut := world.terrain.recut_outcrop(outcrop, outcrop.cut_layer + intent.adjust)
		if recut != null and recut != outcrop and _outcrop_problem(recut) == "":
			outcrop = recut
			world.emit_effect(&"strain_changed", outcrop.center, _strain_details(&"sever", outcrop.mass, outcrop))
	if outcrop != _outcrop:
		_outcrop = outcrop
		_strain_time = maxf(data.sever_hold_time, get_lift_time(outcrop.mass))
	if _press_time >= _strain_time:
		_sever()


## The charge is full: the outcrop is cut free of the ground and comes up.
func _sever() -> void:
	var effort := data.load_at(_outcrop.mass, magic.mastery)
	var cost := data.grab_cost + data.sever_cost + data.lift_cost * effort
	if not magic.can_pay(cost):
		_fail_strain("Not enough energy")
		return
	var outcrop := _outcrop
	var piece := world.terrain.sever(outcrop)
	if piece == null:
		_fail_strain("It won't come free")
		return
	magic.pay(cost)
	var freed := Rock.new()
	freed.build_from_piece(piece)
	freed.position = piece.center
	world.spawn(freed, freed.kind)
	freed.reset_physics_interpolation()
	world.lift_water_with(freed) # A stone tank comes up with its water.
	_end_strain(true)
	var cut_center := Vector3(outcrop.center.x, outcrop.cut_height, outcrop.center.z)
	world.emit_effect(&"rock_severed", cut_center, {
		"normal": Vector3.UP,
		"radius": maxf(outcrop.footprint.x, outcrop.footprint.y) * 0.5,
		"footprint": outcrop.footprint,
		"mass": piece.mass,
		"material": piece.main_material,
	})
	_take(freed)
	_await_release = true
	_heave(freed, true)


func _begin_lifting(loose: Rock, lift_time: float) -> void:
	_strain_rock = loose
	_strain_time = lift_time
	_press_time = 0.0
	state = State.LIFTING
	_begin_strain(&"lift", loose.global_position, loose.mass, null)


## Holding the trigger on a heavy loose rock until it comes up.
func _tick_lifting(trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if not trigger.held or secondary.pressed:
		_end_strain(false)
		_await_release = trigger.held
		_clear_state()
		return
	_press_time += delta
	var loose := _strain_rock
	if not is_instance_valid(loose) or not loose.can_be_grabbed_by(caster) or loose.global_position.distance_to(caster.get_center()) > data.grab_range + 2.0:
		_fail_strain("It's out of reach")
		return
	if _press_time < _strain_time:
		return
	var cost := data.grab_cost + data.lift_cost * data.load_at(loose.mass, magic.mastery)
	if not magic.pay(cost):
		_fail_strain("Not enough energy")
		return
	_end_strain(true)
	_take(loose)
	world.emit_effect(&"rock_grabbed", loose.global_position, {"radius": loose.get_radius(), "mass": loose.mass})
	_await_release = true
	_heave(loose)


func _begin_strain(kind: StringName, at: Vector3, mass: float, outcrop: TerrainOutcrop) -> void:
	world.emit_effect(&"strain_started", at, _strain_details(kind, mass, outcrop))


func _strain_details(kind: StringName, mass: float, outcrop: TerrainOutcrop) -> Dictionary:
	var details := {"source": caster.get_instance_id(), "kind": kind, "mass": mass, "duration": _strain_time}
	if outcrop != null:
		details["cut"] = Vector3(outcrop.center.x, outcrop.cut_height, outcrop.center.z)
		details["footprint"] = outcrop.footprint
	elif is_instance_valid(_strain_rock):
		var bounds := _strain_rock.get_world_bounds()
		var middle := bounds.get_center()
		details["cut"] = Vector3(middle.x, bounds.position.y, middle.z) # Where it rests.
		details["footprint"] = Vector2(bounds.size.x, bounds.size.z)
	return details


func _end_strain(completed: bool) -> void:
	var at := caster.get_center()
	if _outcrop != null:
		at = _outcrop.center
	elif is_instance_valid(_strain_rock):
		at = _strain_rock.global_position
	world.emit_effect(&"strain_ended", at, {"source": caster.get_instance_id(), "completed": completed})


func _fail_strain(reason: String) -> void:
	_end_strain(false)
	world.emit_effect(&"ability_failed", caster.get_center(), {"reason": reason})
	_clear_state()
	_await_release = true


func _strain_progress() -> float:
	return clampf(_press_time / _strain_time, 0.0, 1.0) if _strain_time > 0.0 else 1.0

#endregion

#region Tearing a chunk out of the terrain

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
	world.lift_water_with(rock)
	_begin_rise(piece)
	state = State.RISING
	_tear_press = true
	_tear_press_time = 0.0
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
	_heave_time = 0.0


## A heavy rock first heaves up where it stands, then comes to the caster.
func _heave(heavy: Rock, always := false) -> void:
	if not always and heavy.mass <= data.effortless_at(magic.mastery):
		return
	_heave_time = HEAVE_TIME
	_heave_point = heavy.global_position + Vector3.UP * (data.heave_height + 0.1 * heavy.size)


func _tick_holding(intent: CharacterIntent, trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	# The held rock broke (smashed into something): its biggest piece is held instead.
	while is_instance_valid(rock) and is_instance_valid(rock.successor) and rock.successor.holder == caster:
		rock.set_highlight(&"")
		rock = rock.successor as Rock
	if not is_instance_valid(rock) or rock.holder != caster:
		_clear_state() # Removed, or taken by someone else.
		return
	if secondary.pressed:
		rock.release(rock.linear_velocity, 0.25)
		world.emit_effect(&"rock_dropped", rock.global_position, {})
		_clear_state()
		return
	# Heavy rock is an effort to hold: it drains energy, and is dropped when there is none left.
	var effort := data.load_at(rock.mass, magic.mastery)
	if effort > 0.0 and not magic.pay(data.hold_drain * pow(effort, data.hold_drain_curve) * delta):
		rock.release(rock.linear_velocity, 0.25)
		world.emit_effect(&"rock_dropped", rock.global_position, {})
		world.emit_effect(&"ability_failed", caster.get_center(), {"reason": "Out of energy: it slips from your grip"})
		_clear_state()
		return
	if intent.adjust != 0:
		hold_distance = clampf(hold_distance + intent.adjust * data.hold_distance_step, data.min_hold_distance, data.max_hold_distance)
	_turning = intent.turning
	if intent.turn != Vector3.ZERO:
		rock.turn_held(_turn_rotation(intent))
	if intent.square_up_pressed:
		rock.square_up_held()
	if trigger.pressed and not _charging and not _await_release:
		_charging = true
		_charge_time = 0.0
	elif _tear_press and not _charging and data.quick_throw_hold > 0.0 and _tear_press_time >= data.quick_throw_hold:
		# Still holding the click that tore it out: wind up the throw.
		_tear_press = false
		_charging = true
		_charge_time = 0.0
	if _charging:
		_charge_time += delta
		if not trigger.held:
			_throw(intent)
			return
	var target := _hold_point(intent)
	var target_velocity := caster.velocity
	if _heave_time > 0.0:
		_heave_time -= delta
		target = _heave_point
		target_velocity = Vector3.ZERO
		if rock.global_position.distance_to(_heave_point) < 0.15:
			_heave_time = 0.0
	rock.set_hold_target(target, target_velocity, _hold_force(), _hold_spin())


## Where the held rock should float: along the aim, `hold_distance` beyond the caster, a little
## above the line of sight so it doesn't hide the target. Big rock is held further out, high
## enough to clear the ground and off to the side. Charging pulls it back and makes it tremble.
func _hold_point(intent: CharacterIntent) -> Vector3:
	var direction := intent.aim_direction
	var origin := intent.aim_origin
	var radius := rock.get_radius()
	var bounds := rock.get_world_bounds()
	var below := rock.global_position.y - bounds.position.y
	var across := maxf(bounds.size.x, bounds.size.z) * 0.5
	var bigness := clampf((maxf(across, below) - 0.7) / 1.5, 0.0, 1.0)
	var charge := _charge_amount()
	var chest := caster.get_center() + Vector3.UP * 0.3
	var distance := maxf((chest - origin).dot(direction), 0.0) + maxf(hold_distance, across + 1.2) - 0.8 * charge
	var point := origin + direction * distance
	var view_up := Vector3.UP - direction * direction.y
	if view_up.length_squared() > 0.001:
		point += view_up.normalized() * (0.3 + minf(radius, 0.6))
	var right := direction.cross(Vector3.UP)
	if bigness > 0.0 and right.length_squared() > 0.001:
		point -= right.normalized() * (across + 0.5) * bigness # To the left, clear of the crosshair.
	if charge > 0.0:
		point += Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)) * 0.035 * charge
	# Its lowest point clears the ground under the caster: well clear for big rock, so it is seen
	# to float rather than stand.
	point.y = maxf(point.y, caster.global_position.y + maxf(below, radius) + 0.25 + 0.45 * bigness)
	return point


## Force (N) the caster's grip has on the held rock: the same for every chunk up to
## `big_hold_mass`, so heavier chunks lag more; growing more slowly than the mass beyond it.
func _hold_force() -> float:
	return data.hold_force * pow(maxf(rock.mass / data.big_hold_mass, 1.0), data.big_hold_exponent)


## The world-space rotation asked for by `intent.turn`: tipped around the aim's horizontal right
## axis, turned around the vertical, rolled around the aim.
func _turn_rotation(intent: CharacterIntent) -> Basis:
	var aim := intent.aim_direction.normalized()
	var right := aim.cross(Vector3.UP)
	if right.length_squared() < 0.0001:
		right = Basis(Vector3.UP, intent.view_yaw) * Vector3.RIGHT # Aiming straight up or down.
	right = right.normalized()
	return Basis(Vector3.UP, intent.turn.y) * Basis(right, intent.turn.x) * Basis(aim, intent.turn.z)


## Small chunks turn slowly as they float; heavy rock stays as it was.
func _hold_spin() -> Vector3:
	var easy := data.effortless_at(magic.mastery)
	var steadiness := clampf(inverse_lerp(easy, easy * 2.0, rock.mass), 0.0, 1.0)
	return Vector3(0.4, 0.9, 0.25) * (0.6 + 5.0 * _charge_amount()) * (1.0 - steadiness)


func _throw(intent: CharacterIntent) -> void:
	var charge := _charge_amount()
	if not magic.pay(data.full_charge_cost * charge):
		charge = 0.0
	# Same launch energy for every rock: heavy rocks fly slower but carry more momentum.
	var slowest := data.min_throw_speed
	if rock.mass > data.big_hold_mass:
		slowest = maxf(data.min_throw_speed * pow(data.big_hold_mass / rock.mass, 0.3), data.min_heavy_throw_speed)
	var speed := clampf(sqrt(2.0 * data.throw_energy / rock.mass), slowest, data.max_throw_speed)
	speed *= lerpf(1.0, data.charge_speed_multiplier, charge)
	var from := rock.global_position
	var target := _throw_target(intent)
	if (target - from).dot(intent.aim_direction) < 2.0:
		target = from + intent.aim_direction * 20.0 # Never throw backwards at something very close.
	rock.release(Ballistics.launch_velocity(from, target, speed, rock.get_free_gravity()), 0.35)
	_follow_through = FOLLOW_THROUGH_TIME
	_follow_through_point = target
	world.emit_effect(&"rock_thrown", from, {"speed": speed, "charge": charge, "radius": rock.get_radius(), "mass": rock.mass})
	_clear_state()


## Where the thrown rock's centre should pass: what the crosshair is on (ignoring the caster
## and the held rock, which can sit in the line of sight), backed off by the rock's radius
## along the surface so the rock's surface, not its centre, meets the aimed point. Thrown at a
## loose rock, it goes for that rock's middle, a little high, so the two meet squarely instead of
## the throw grazing the ground in front of a rock lying on it. For an exact aim
## (CharacterIntent.aim_exact) the aim point itself.
func _throw_target(intent: CharacterIntent) -> Vector3:
	if intent.aim_exact:
		return intent.aim_point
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
	var struck := hit["collider"] as PhysicalObject
	if struck != null and struck.holder == null:
		return struck.global_position + Vector3.UP * rock.get_radius() * 0.5
	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	return point + normal * rock.get_radius()

#endregion

#region Targeting

## Finds what pressing the trigger would do: grab the loose rock under the crosshair, or tear a
## chunk out of the terrain under the crosshair (any surface: floor, walls, cliffs), or out of
## the ground along the aim when the crosshair is on something else or too far. On something
## that sticks out of the ground, it also finds the whole of it, which holding the trigger cuts
## free.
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
			if loose.mass > get_capacity():
				reason = "Too heavy to lift (%s, you can lift %s)" % [_format_mass(loose.mass), _format_mass(get_capacity())]
			elif not magic.can_pay(_grab_cost_for(loose.mass)):
				reason = "Not enough energy"
			_target = {"kind": &"grab", "object": loose, "position": loose.global_position, "radius": loose.get_radius(),
				"mass": loose.mass, "valid": reason == "", "reason": reason}
			return
	var terrain := world.terrain
	if terrain == null:
		_target = {}
		return
	var ground := {}
	var aimed_directly := false
	if not hit.is_empty():
		var hit_position: Vector3 = hit["position"]
		if Surface.is_extractable(hit["collider"]) and hit_position.distance_to(caster.get_center()) <= data.extract_range:
			ground = {"position": hit_position, "normal": hit["normal"]}
			aimed_directly = true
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
	if aimed_directly and material != TerrainMaterials.BEDROCK:
		var outcrop := _outcrop_at(point, normal)
		if outcrop != null:
			var problem := _outcrop_problem(outcrop)
			_target["outcrop"] = outcrop
			_target["outcrop_valid"] = problem == ""
			_target["outcrop_reason"] = problem


## The outcrop at an aimed point, reusing the last one found while the aim stays on it.
func _outcrop_at(point: Vector3, normal: Vector3) -> TerrainOutcrop:
	var terrain := world.terrain
	var under := terrain.point_under(point, normal)
	if under < 0:
		return null
	var mastery := magic.mastery
	if _cached_outcrop != null and _cached_outcrop.version == terrain.version and _cached_mastery == mastery and _cached_outcrop.whole_has_point(under):
		return _cached_outcrop
	if under == _no_outcrop_point and _no_outcrop_version == terrain.version and _cached_mastery == mastery:
		return null
	var search := maxf(get_capacity() * OUTCROP_SEARCH_FACTOR, OUTCROP_SEARCH_MIN_MASS)
	var found := terrain.find_outcrop(point, normal, search)
	_cached_mastery = mastery
	if found == null:
		_no_outcrop_point = under
		_no_outcrop_version = terrain.version
		return null
	_cached_outcrop = found
	return found


## The outcrop as it is now: `outcrop` itself, or, if the terrain changed since, found again
## where it was aimed at (`aim`: the target it was found from) and cut at the same height. Null
## if it is no longer there.
func _current_outcrop(outcrop: TerrainOutcrop, aim: Dictionary) -> TerrainOutcrop:
	if outcrop == null:
		return null
	var terrain := world.terrain
	if outcrop.version == terrain.version:
		return outcrop
	var found := terrain.find_outcrop(aim.get("position", outcrop.center), aim.get("normal", Vector3.UP), maxf(get_capacity() * OUTCROP_SEARCH_FACTOR, OUTCROP_SEARCH_MIN_MASS))
	if found == null:
		return null
	if outcrop.cut_layer != found.cut_layer:
		found = terrain.recut_outcrop(found, outcrop.cut_layer)
	return found


## Why the outcrop can't be cut free and lifted now, or "" if it can.
func _outcrop_problem(outcrop: TerrainOutcrop) -> String:
	if outcrop.mass > get_capacity():
		return "Too heavy to lift whole (%s, you can lift %s)" % [_format_mass(outcrop.mass), _format_mass(get_capacity())]
	if _stands_on(outcrop):
		return "You're standing on it"
	var cost := data.grab_cost + data.sever_cost + data.lift_cost * data.load_at(outcrop.mass, magic.mastery)
	if not magic.can_pay(cost):
		return "Not enough energy to lift it whole"
	return ""


## True if the caster stands on the outcrop (cutting it free would lift them with it).
func _stands_on(outcrop: TerrainOutcrop) -> bool:
	if not caster.is_on_floor():
		return false
	var feet := caster.global_position
	if not outcrop.bounds.grow(0.5).has_point(feet):
		return false
	var terrain := world.terrain
	for offset: Vector3 in [Vector3.ZERO, Vector3(0.3, 0.0, 0.0), Vector3(-0.3, 0.0, 0.0), Vector3(0.0, 0.0, 0.3), Vector3(0.0, 0.0, -0.3)]:
		if outcrop.has_point(terrain.point_under(feet + offset + Vector3.UP * 0.05, Vector3.UP)):
			return true
	return false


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
	_turning = false
	_press_time = 0.0
	_strain_time = 0.0
	_primed = {}
	_outcrop = null
	_strain_rock = null
	_heave_time = 0.0
	_tear_press = false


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


func _grab_cost_for(mass: float) -> float:
	return data.grab_cost + data.lift_cost * data.load_at(mass, magic.mastery)


## "45 kg of soil", for the hint.
func _describe(estimate: Dictionary) -> String:
	if estimate.is_empty():
		return "..."
	return "%s of %s" % [_format_mass(estimate.get("mass", 0.0)), TerrainMaterials.name_of(estimate.get("material", TerrainMaterials.SOIL))]


## "45 kg", "2.1 t", "23 t".
static func _format_mass(kg: float) -> String:
	if kg < 999.5:
		return "%d kg" % roundi(kg)
	if kg < 9950.0:
		return "%.1f t" % (kg / 1000.0)
	return "%d t" % roundi(kg / 1000.0)


func _charge_amount() -> float:
	return clampf(_charge_time / data.charge_time, 0.0, 1.0) if _charging else 0.0


func _flat_distance(point: Vector3) -> float:
	var feet := caster.global_position
	return Vector2(point.x - feet.x, point.z - feet.z).length()
