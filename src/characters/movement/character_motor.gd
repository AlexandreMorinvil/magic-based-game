class_name CharacterMotor
extends RefCounted
## Moves a GameCharacter: turns its intent into velocity every physics tick, from the values of
## its MovementDefinition. Game logic only: it reads the intent, never input devices.
##
## The moves chain into each other without pauses, and each one keeps the momentum of the last:
## - Run and sprint. The direction of travel turns towards the wished one instead of braking
##   and starting again, so a sprint carves arcs. Going faster than the wished speed (out of a
##   dash, after a fast landing) bleeds off slowly.
## - Jump (higher while the button is held, still possible just after leaving a ledge, buffered
##   just before landing) and a jump in the air, which also turns the travel where it is wished.
## - Dash: a short burst along the wished direction (a step back without one), on the ground or
##   once per stay in the air. It is a dodge for its first moments, it ends at sprint speed, so
##   holding the button carries on into a sprint, and a jump out of it keeps its speed.
## - Walls: sprinting or dashing into one runs up it. Once on it, the character stays on it:
##   up, down and sideways (faster with the dash button held), round its corners, hanging
##   still, jumping off. There the keys are read against the wall: forward is up.
## - Ledges: small ones are stepped onto without breaking stride; taller ones are pulled up
##   onto from the air, from a wall, or from the ground while sprinting.
## - Glide: holding a jump pressed in the air turns the fall into a slow descent that carries
##   forward.
## - Slam: from high enough, a dive straight down that ends in a shockwave, stronger from
##   higher: it knocks back and hurts characters and throws loose objects.
## Stamina pays for dashing, walls and gliding, and comes back on the ground.
##
## In water the character wades (slower the deeper it is) and swims where it is too deep to
## stand; while staggered, momentum dominates; pinned under a heavy weight, it can only crawl.
## All three end whatever move was in progress.

enum Mode { NORMAL, DASH, WALL, MANTLE, SLAM }

## Surfaces whose normal points up less than this are walls (can be run on); steeper than the
## character's floor angle but walkable ones are floors.
const WALL_MAX_NORMAL_Y := 0.6
## A ledge must be at least this level to stand on.
const LEDGE_MIN_NORMAL_Y := 0.7
## What can be run on and climbed: the terrain and structures (not loose objects, and not the
## invisible boundary).
const CLIMB_MASK := PhysicsLayers.WORLD | PhysicsLayers.STRUCTURES
## Heights above the feet (m) at which a wall is looked for.
const WALL_PROBE_HEIGHTS: Array[float] = [0.15, 0.6, 1.05, 1.5]
## How far in front of the body a wall is looked for (m): to get onto it, and to stay on it.
const WALL_REACH := 0.3
const WALL_HOLD_REACH := 0.7
## How far a wall the body is on may step back and still be followed (m), and how far round a
## corner its other face is looked for (m).
const WALL_FAR_REACH := 1.6
const WALL_CORNER_REACH := 0.9

var body: GameCharacter
var data: MovementDefinition
var mode := Mode.NORMAL
var stamina := 100.0

var _intent: CharacterIntent
var _radius := 0.4
var _height := 1.8

var _coyote_timer := 0.0
var _jump_buffer_timer := 0.0
var _jump_rising := false
var _air_jumps_left := 0
var _air_dash_left := false
var _was_on_floor := false
var _vertical_speed_before_move := 0.0
var _sprinting := false
var _stamina_wait := 0.0

## The jump button was pressed in the air and is still held: what opens the glide.
var _glide_press := false
var _gliding := false

var _dash_buffer := 0.0
var _dash_cooldown := 0.0
var _dash_time := 0.0
var _dash_direction := Vector3.FORWARD
var _dash_backstep := false
var _dash_scale := 1.0
var _dodge_timer := 0.0

var _wall_normal := Vector3.BACK
var _wall_cooldown := 0.0
## How much the character wishes to go up the wall it is on (-1..1).
var _wall_wish_up := 0.0
## Which way the "right" key goes along the wall while a sideways key is held (1 or -1; 0 when
## none is).
var _wall_side := 0.0

var _mantle_from := Vector3.ZERO
var _mantle_rise := 0.0
var _mantle_forward := Vector3.ZERO
var _mantle_time := 0.0
var _mantle_duration := 0.2
var _mantle_exit_speed := 0.0

var _slam_time := 0.0
var _slam_from := 0.0
var _slam_recovery := 0.0

var _ray := PhysicsRayQueryParameters3D.new()
var _room_query := PhysicsShapeQueryParameters3D.new()
var _blast_query := PhysicsShapeQueryParameters3D.new()


func setup(character: GameCharacter, definition: MovementDefinition) -> void:
	body = character
	data = definition
	_intent = body.intent
	for child in body.get_children():
		var collision := child as CollisionShape3D
		var capsule := collision.shape as CapsuleShape3D if collision != null else null
		if capsule != null:
			_radius = capsule.radius
			_height = capsule.height
	# Room to stand somewhere: a little smaller than the body, held just off the ground.
	var room := CapsuleShape3D.new()
	room.radius = maxf(_radius - 0.1, 0.1)
	room.height = maxf(_height - 0.3, room.radius * 2.0)
	_room_query.shape = room
	_room_query.collision_mask = CLIMB_MASK | PhysicsLayers.BOUNDARY
	_room_query.exclude = [body.get_rid()]
	_blast_query.shape = SphereShape3D.new()
	_blast_query.collision_mask = PhysicsLayers.CHARACTERS | PhysicsLayers.OBJECTS
	_blast_query.exclude = [body.get_rid()]
	_ray.exclude = [body.get_rid()]
	body.wall_min_slide_angle = 0.0
	reset()


## Back to standing still with full stamina (spawn, respawn, arena reset).
func reset() -> void:
	mode = Mode.NORMAL
	_set_climbing(false)
	stamina = data.max_stamina
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_jump_rising = false
	_air_jumps_left = data.air_jumps
	_air_dash_left = true
	_was_on_floor = false
	_sprinting = false
	_stamina_wait = 0.0
	_glide_press = false
	_gliding = false
	_dash_buffer = 0.0
	_dash_cooldown = 0.0
	_dodge_timer = 0.0
	_wall_cooldown = 0.0
	_slam_recovery = 0.0


## Advances the character by one physics tick: reads its intent, moves it.
func tick(delta: float) -> void:
	_intent = body.intent
	_update_timers(delta)
	if mode != Mode.NORMAL and not _can_act():
		_enter_normal() # Staggered or in deep water: whatever move was in progress ends.
	if body.is_staggered():
		# A knockback is not a jump: it isn't cut short, and can't be jumped out of in the air.
		_jump_rising = false
		if body.velocity.y > 0.0:
			_coyote_timer = 0.0
	_tick_mode(delta)
	_vertical_speed_before_move = body.velocity.y
	body.move_and_slide()
	_after_move()


## Ends whatever move is in progress (the character was defeated).
func interrupt() -> void:
	_enter_normal()
	_sprinting = false


#region Queries

func is_sprinting() -> bool:
	return _sprinting


func is_gliding() -> bool:
	return _gliding


## True while a dash is a dodge: hits pass through the character.
func is_dodging() -> bool:
	return _dodge_timer > 0.0


## True while the last dash is a step back (the body keeps facing forward).
func is_backstep() -> bool:
	return mode == Mode.DASH and _dash_backstep


## True during the pause in the air before a slam's dive.
func is_winding_up_slam() -> bool:
	return mode == Mode.SLAM and _slam_time < data.slam_windup


## True just after a slam's impact, while the character barely moves.
func is_recovering() -> bool:
	return _slam_recovery > 0.0


## The normal of the wall the character is on (WALL mode).
func get_wall_normal() -> Vector3:
	return _wall_normal


## How far through climbing over a ledge the character is (0..1, MANTLE mode).
func get_mantle_progress() -> float:
	return clampf(_mantle_time / _mantle_duration, 0.0, 1.0)


## How far through its dash the character is (0..1, DASH mode).
func get_dash_progress() -> float:
	return clampf(_dash_time / data.dash_time, 0.0, 1.0)


func get_stamina_share() -> float:
	return clampf(stamina / maxf(data.max_stamina, 0.001), 0.0, 1.0)


## Where the move in progress turns the body, whatever it aims at (a horizontal direction), or
## zero when the move leaves that to the character.
func get_facing_override() -> Vector3:
	match mode:
		Mode.WALL:
			return -Vector3(_wall_normal.x, 0.0, _wall_normal.z)
		Mode.MANTLE:
			return _mantle_forward
		Mode.DASH:
			return -_dash_direction if _dash_backstep else _dash_direction
	if _sprinting:
		return body.get_wish_direction()
	return Vector3.ZERO


## Short description of the movement state (debug display).
func get_state_name() -> String:
	match mode:
		Mode.DASH:
			return "stepping back" if _dash_backstep else "dashing"
		Mode.WALL:
			return "on a wall"
		Mode.MANTLE:
			return "climbing over"
		Mode.SLAM:
			return "slamming"
	if body.is_staggered():
		return "staggered"
	if body.is_pinned():
		return "pinned"
	if body.is_swimming():
		return "swimming"
	if not body.is_on_floor():
		return "gliding" if _gliding else "airborne"
	if body.get_submersion() > 0.2:
		return "wading"
	var speed := _flat_speed()
	if speed < 0.2:
		return "idle"
	return "sprinting" if speed > data.run_speed + 1.0 else "running"

#endregion

#region Every tick

func _update_timers(delta: float) -> void:
	var on_floor := body.is_on_floor()
	if on_floor:
		_coyote_timer = data.coyote_time
		_air_jumps_left = data.air_jumps
		_air_dash_left = true
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
	_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)
	if _intent.jump_pressed:
		_jump_buffer_timer = data.jump_buffer_time
	_dash_buffer = maxf(_dash_buffer - delta, 0.0)
	# On a wall or over a ledge the dash button means "keep climbing fast", not "dash next".
	if _intent.dash_pressed and mode != Mode.WALL and mode != Mode.MANTLE:
		_dash_buffer = data.dash_buffer_time
	_dash_cooldown = maxf(_dash_cooldown - delta, 0.0)
	_dodge_timer = maxf(_dodge_timer - delta, 0.0)
	_wall_cooldown = maxf(_wall_cooldown - delta, 0.0)
	_slam_recovery = maxf(_slam_recovery - delta, 0.0)
	# Only a jump pressed in the air opens the glide: holding the jump that left the ground
	# just jumps higher.
	if on_floor or not _intent.jump_held:
		_glide_press = false
	elif _intent.jump_pressed and _coyote_timer <= 0.0:
		_glide_press = true
	if _stamina_wait > 0.0:
		_stamina_wait -= delta
	elif (on_floor and mode == Mode.NORMAL) or body.is_swimming():
		stamina = minf(stamina + data.stamina_regen * delta, data.max_stamina)


func _tick_mode(delta: float) -> void:
	match mode:
		Mode.NORMAL:
			_tick_normal(delta)
		Mode.DASH:
			_tick_dash(delta)
		Mode.WALL:
			_tick_wall(delta)
		Mode.MANTLE:
			_tick_mantle(delta)
		Mode.SLAM:
			_tick_slam(delta)


func _after_move() -> void:
	var on_floor := body.is_on_floor()
	if on_floor and not _was_on_floor:
		var impact := maxf(-_vertical_speed_before_move, 0.0)
		body.landed.emit(impact)
		if mode != Mode.SLAM and impact > data.hard_landing_speed:
			body.announce(&"hard_landing", {"speed": impact})
	_was_on_floor = on_floor
	match mode:
		Mode.MANTLE:
			if _mantle_time >= _mantle_duration:
				_finish_mantle()
		Mode.SLAM:
			if on_floor and _slam_time >= data.slam_windup:
				_land_slam()
			elif _slam_time > 4.0:
				_enter_normal()
		Mode.WALL:
			if _wall_wish_up < 0.0 and _is_ground_under(0.12):
				_enter_normal() # Came down the wall to the ground.


## Able to start or keep up a move: not defeated, staggered, pinned or swimming.
func _can_act() -> bool:
	return not body.is_dead and not body.is_staggered() and not body.is_pinned() and not body.is_swimming()


func _enter_normal() -> void:
	if _gliding:
		body.announce(&"glide_ended")
	mode = Mode.NORMAL
	_set_climbing(false)
	_gliding = false
	_jump_rising = false


## On a wall or over a ledge the body moves freely: its own rules for floors and walls are made
## for walking, and stop it dead where a wall bends (it then no longer knows a floor from a
## wall: see _is_ground_under()).
func _set_climbing(climbing: bool) -> void:
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING if climbing else CharacterBody3D.MOTION_MODE_GROUNDED


## True if there is ground to stand on within `reach` under the feet.
func _is_ground_under(reach: float) -> bool:
	_ray.collision_mask = CLIMB_MASK | PhysicsLayers.OBJECTS
	_ray.from = body.global_position + Vector3.UP * 0.3
	_ray.to = body.global_position + Vector3.DOWN * reach
	var hit := body.get_world_3d().direct_space_state.intersect_ray(_ray)
	return not hit.is_empty() and (hit["normal"] as Vector3).y >= cos(body.floor_max_angle)


## Spends stamina. Returns false (spending nothing, and saying so) if there isn't enough.
func _spend(cost: float) -> bool:
	if stamina < cost:
		body.announce(&"stamina_refused")
		return false
	if cost > 0.0:
		stamina -= cost
		_stamina_wait = data.stamina_regen_delay
	return true


## Drains stamina over time. Returns false once it has run out.
func _drain(amount: float) -> bool:
	stamina = maxf(stamina - amount, 0.0)
	_stamina_wait = data.stamina_regen_delay
	return stamina > 0.0


## Speed factor from what the character carries or strains at (its magic) and other effects.
func _speed_scale() -> float:
	var scale := body.speed_multiplier
	if body.magic != null:
		scale *= body.magic.get_move_speed_multiplier()
	return scale


## Speed factor from wading: slower the deeper the water.
func _wading_scale() -> float:
	var submersion := body.get_submersion()
	if submersion <= 0.05:
		return 1.0
	return lerpf(1.0, body.wading_speed_share, clampf(submersion / body.swim_depth, 0.0, 1.0))


func _flat_velocity() -> Vector3:
	return Vector3(body.velocity.x, 0.0, body.velocity.z)


func _flat_speed() -> float:
	return Vector2(body.velocity.x, body.velocity.z).length()


func _set_flat_velocity(flat: Vector3) -> void:
	body.velocity.x = flat.x
	body.velocity.z = flat.z

#endregion

#region Running, jumping, gliding

func _tick_normal(delta: float) -> void:
	if _can_act():
		if _try_start_dash():
			_tick_dash(delta)
			return
		if _try_start_slam():
			_tick_slam(delta)
			return
		if _try_climb(body.get_wish_direction()):
			_tick_mode(delta)
			return
	_update_glide(delta)
	_apply_gravity(delta)
	_apply_horizontal(delta)
	_try_jump()


func _update_glide(delta: float) -> void:
	var wants := data.can_glide and _glide_press and _intent.jump_held and _can_act() \
			and not body.is_on_floor() and body.velocity.y <= 0.0
	if wants and not _gliding:
		wants = stamina > data.glide_start_cost and _spend(data.glide_start_cost)
		if wants:
			body.announce(&"glide_started")
	if wants and not _drain(data.glide_drain * delta):
		wants = false
		_glide_press = false
		body.announce(&"stamina_refused")
	if _gliding and not wants:
		body.announce(&"glide_ended")
	_gliding = wants


func _apply_gravity(delta: float) -> void:
	if body.is_swimming():
		# Floats with the head out: drawn towards its floating depth, gently.
		var wanted := clampf((body.get_water_level() - body.float_depth - body.global_position.y) * 4.0, -3.0, 2.0)
		body.velocity.y = move_toward(body.velocity.y, wanted, 22.0 * delta)
		_jump_rising = false
		return
	var submersion := body.get_submersion()
	if submersion > 0.0 and body.velocity.y < 0.0:
		body.velocity.y *= exp(-3.0 * minf(submersion, 1.0) * delta) # The water brakes a fall.
	if body.is_on_floor() and body.velocity.y <= 0.0:
		_jump_rising = false
		return
	if _gliding:
		body.velocity.y = move_toward(body.velocity.y, -data.glide_fall_speed, data.glide_brake * delta)
		return
	var g := data.gravity
	if body.velocity.y < 0.0:
		g *= data.fall_gravity_multiplier
		_jump_rising = false
	elif _jump_rising and not _intent.jump_held:
		g *= data.jump_cut_gravity_multiplier
	body.velocity.y = maxf(body.velocity.y - g * delta, -data.max_fall_speed)


## Moves the horizontal velocity towards the wished one, in a way that depends on the
## situation: immediate on the ground, carving when fast, keeping momentum in the air and after
## a knockback.
func _apply_horizontal(delta: float) -> void:
	var wish := body.get_wish_direction()
	var amount := wish.length()
	var direction := wish / amount if amount > 0.001 else Vector3.ZERO
	var on_floor := body.is_on_floor()
	var staggered := body.is_staggered()
	var swimming := body.is_swimming()
	var scale := _speed_scale()
	var pinned := body.is_pinned()
	_sprinting = on_floor and _intent.sprint and amount > 0.1 and not staggered and not swimming and not pinned and _slam_recovery <= 0.0
	var top := (data.sprint_speed if _sprinting else data.run_speed) * scale * _wading_scale()
	if swimming:
		top = body.swim_speed * scale
	elif pinned:
		top = minf(top, data.crawl_speed)
	if _slam_recovery > 0.0:
		top *= 0.25
	var flat := _flat_velocity()
	var speed := flat.length()
	if staggered:
		var rate := body.knockback_friction if on_floor else data.air_acceleration * body.stagger_air_control
		flat = flat.move_toward(wish * top, rate * delta)
	elif swimming:
		flat = flat.move_toward(wish * top, data.ground_acceleration * 0.3 * delta)
	elif on_floor:
		if amount <= 0.001:
			flat = flat.move_toward(Vector3.ZERO, data.ground_braking * delta)
		else:
			var fast := clampf(inverse_lerp(data.run_speed, data.sprint_speed, speed), 0.0, 1.0)
			var turn_rate := lerpf(data.run_turn_rate, data.sprint_turn_rate, fast)
			flat = _steer(flat, direction, top * amount, data.ground_acceleration, data.overspeed_friction, turn_rate, data.ground_braking, delta)
	elif _gliding:
		if amount <= 0.001:
			flat = flat.move_toward(Vector3.ZERO, data.glide_slowdown * delta)
		else:
			flat = _steer(flat, direction, data.glide_speed * scale, data.glide_acceleration, data.glide_slowdown, data.glide_turn_rate, data.glide_acceleration, delta)
	elif amount <= 0.001:
		flat = flat.move_toward(Vector3.ZERO, data.air_drag * delta)
	else:
		# Steering in the air never slows you below your current speed.
		flat = _steer(flat, direction, maxf(top * amount, speed), data.air_acceleration, 0.0, data.air_turn_rate, data.air_acceleration, delta)
	_set_flat_velocity(flat)


## Turns the direction of travel towards `direction` at `turn_rate` (rad/s) and brings the
## speed to `target_speed`: up at `acceleration`, down at `slowdown` (m/s²). From a standstill,
## or when the wish is to turn back, it pushes straight towards the wished velocity instead
## (at `acceleration`, or `braking` when turning back).
static func _steer(flat: Vector3, direction: Vector3, target_speed: float, acceleration: float, slowdown: float, turn_rate: float, braking: float, delta: float) -> Vector3:
	var speed := flat.length()
	if speed < 1.0:
		return flat.move_toward(direction * target_speed, acceleration * delta)
	if flat.dot(direction) < -0.2 * speed:
		return flat.move_toward(direction * target_speed, braking * delta)
	var heading := flat / speed
	var angle := heading.signed_angle_to(direction, Vector3.UP)
	heading = heading.rotated(Vector3.UP, clampf(angle, -turn_rate * delta, turn_rate * delta))
	if speed < target_speed:
		speed = minf(speed + acceleration * delta, target_speed)
	else:
		speed = maxf(speed - slowdown * delta, target_speed)
	return heading * speed


func _try_jump() -> void:
	if body.is_staggered() or body.is_pinned() or _jump_buffer_timer <= 0.0:
		return
	if body.is_swimming():
		# A kick up out of the water, enough to climb onto a low bank.
		body.velocity.y = data.get_jump_velocity() * 0.8
		_jump_buffer_timer = 0.0
		body.stop_swimming()
		body.jumped.emit()
		return
	if _coyote_timer > 0.0:
		if _slam_recovery > 0.0:
			return
		body.velocity.y = data.get_jump_velocity()
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		_jump_rising = true
		body.jumped.emit()
		return
	if _air_jumps_left <= 0 or body.is_on_floor():
		return
	# A jump in the air: it also turns the travel where it is wished.
	_air_jumps_left -= 1
	_jump_buffer_timer = 0.0
	_jump_rising = true
	if _gliding:
		body.announce(&"glide_ended")
	_gliding = false
	body.velocity.y = data.get_air_jump_velocity()
	var wish := body.get_wish_direction()
	if wish.length_squared() > 0.01:
		_set_flat_velocity(wish.normalized() * maxf(_flat_speed(), data.run_speed * _speed_scale()))
	body.jumped.emit()
	body.announce(&"air_jump")

#endregion

#region Dash

func _try_start_dash() -> bool:
	if not data.can_dash or _dash_buffer <= 0.0 or _dash_cooldown > 0.0:
		return false
	var airborne := not body.is_on_floor() and _coyote_timer <= 0.0
	if airborne and not _air_dash_left:
		return false
	_dash_buffer = 0.0
	if not _spend(data.dash_cost):
		return false
	var wish := body.get_wish_direction()
	_dash_backstep = wish.length_squared() < 0.01
	_dash_direction = -body.get_facing_direction() if _dash_backstep else wish.normalized()
	_dash_scale = maxf(_speed_scale(), 0.4) * _wading_scale() * (data.backstep_share if _dash_backstep else 1.0)
	_dash_time = 0.0
	_dash_cooldown = data.dash_cooldown
	_dodge_timer = data.dodge_window
	_slam_recovery = 0.0
	if airborne:
		_air_dash_left = false
	if _gliding:
		body.announce(&"glide_ended")
	_gliding = false
	_jump_rising = false
	mode = Mode.DASH
	body.announce(&"dash", {"direction": _dash_direction, "airborne": airborne, "backstep": _dash_backstep})
	return true


func _tick_dash(delta: float) -> void:
	_dash_time += delta
	# A jump out of a dash keeps most of its speed: the long jump.
	if _jump_buffer_timer > 0.0 and (_coyote_timer > 0.0 or _air_jumps_left > 0):
		_set_flat_velocity(_dash_direction * minf(_flat_speed(), data.dash_jump_speed * _dash_scale))
		_enter_normal()
		_try_jump()
		return
	if _try_start_slam():
		_tick_slam(delta)
		return
	if not _dash_backstep and _try_climb(_dash_direction):
		_tick_mode(delta)
		return
	if _dash_time >= data.dash_time:
		_enter_normal()
		_tick_normal(delta)
		return
	# Full speed for the first half, easing down to the exit speed.
	var t := _dash_time / data.dash_time
	var speed := lerpf(data.dash_speed, data.dash_exit_speed, smoothstep(0.5, 1.0, t)) * _dash_scale
	body.velocity = _dash_direction * speed # Level: no gravity for the length of a dash.

#endregion

#region Walls and ledges

## Looks for something to climb in `wish`'s direction: a ledge to step or pull up onto, or a
## wall to run on. Starts the move and returns true if there is one.
func _try_climb(wish: Vector3) -> bool:
	if not (data.can_mantle or data.can_wall_run) or wish.length_squared() < 0.09 or _jump_buffer_timer > 0.0:
		return false
	var on_floor := body.is_on_floor()
	if on_floor and not body.is_on_wall():
		return false # On the ground, only what the body actually bumped into.
	var direction := wish.normalized()
	var wall := _find_wall(direction, WALL_REACH)
	if wall.is_empty():
		return false
	var into: Vector3 = -(wall["flat_normal"] as Vector3)
	if direction.dot(into) < 0.5:
		return false
	var sprint := _intent.sprint
	if data.can_mantle and (on_floor or body.velocity.y <= data.mantle_max_rise_speed):
		var reach := data.mantle_reach if (sprint or not on_floor) else data.step_height
		var ledge := _find_ledge(into, wall["distance"], reach)
		if not ledge.is_empty():
			_start_mantle(ledge)
			return true
	if data.can_wall_run and sprint and _wall_cooldown <= 0.0 and stamina >= data.wall_min_stamina:
		_start_wall(wall["normal"])
		return true
	return false


## The wall in front of the body along `direction`, within `reach` of its surface: its normal
## (the average of what the probes hit), that normal laid flat, and its distance from the
## body's axis. Empty if there is none. With `offset`, the probes start that far from the body
## (to look round a corner).
func _find_wall(direction: Vector3, reach: float, offset := Vector3.ZERO) -> Dictionary:
	var space := body.get_world_3d().direct_space_state
	var feet := body.global_position + offset
	var normal_sum := Vector3.ZERO
	var nearest := INF
	_ray.collision_mask = CLIMB_MASK
	for height in WALL_PROBE_HEIGHTS:
		_ray.from = feet + Vector3.UP * height
		_ray.to = _ray.from + direction * (_radius + reach)
		var hit := space.intersect_ray(_ray)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit["normal"]
		if absf(normal.y) > WALL_MAX_NORMAL_Y:
			continue
		normal_sum += normal
		nearest = minf(nearest, _ray.from.distance_to(hit["position"]))
	var flat := Vector3(normal_sum.x, 0.0, normal_sum.z)
	if nearest == INF or flat.length_squared() < 0.0001:
		return {}
	return {"normal": normal_sum.normalized(), "flat_normal": flat.normalized(), "distance": nearest}


## The top of the wall `wall_distance` in front of the body (towards `into`), if it is within
## `reach` above the feet, level enough to stand on and has room for the body: where to stand
## ("top") and how high it is ("height"). Empty otherwise.
func _find_ledge(into: Vector3, wall_distance: float, reach: float) -> Dictionary:
	var space := body.get_world_3d().direct_space_state
	# The body keeps a small gap from the ground (GameCharacter._keep_out_of_contacts()): measure
	# from the ground it stands on.
	var feet := body.global_position + Vector3.DOWN * body.safe_margin
	var above := feet + Vector3.UP * (reach + 0.15)
	_ray.collision_mask = CLIMB_MASK | PhysicsLayers.BOUNDARY
	# Nothing over the head on the way up...
	if above.y > feet.y + _height:
		_ray.from = feet + Vector3.UP * (_height - 0.2)
		_ray.to = above + Vector3.UP * (_height - reach)
		if not space.intersect_ray(_ray).is_empty():
			return {}
	# ...and the wall has ended by then.
	var over := above + into * (wall_distance + 0.3)
	_ray.from = above
	_ray.to = over
	if not space.intersect_ray(_ray).is_empty():
		return {}
	_ray.collision_mask = CLIMB_MASK
	_ray.from = over
	_ray.to = over + Vector3.DOWN * reach
	var hit := space.intersect_ray(_ray)
	if hit.is_empty() or (hit["normal"] as Vector3).y < LEDGE_MIN_NORMAL_Y:
		return {}
	var top: Vector3 = hit["position"]
	var height := top.y - feet.y
	if height < 0.12:
		return {}
	_room_query.transform = Transform3D(Basis.IDENTITY, top + Vector3.UP * (_height * 0.5 + 0.08))
	if not space.intersect_shape(_room_query, 1).is_empty():
		return {}
	return {"top": top, "height": height}


func _start_mantle(ledge: Dictionary) -> void:
	var top: Vector3 = ledge["top"]
	var from := body.global_position
	if _gliding:
		body.announce(&"glide_ended")
	_gliding = false
	_jump_rising = false
	mode = Mode.MANTLE
	_set_climbing(true)
	_dash_buffer = 0.0
	_mantle_from = from
	_mantle_rise = float(ledge["height"]) + 0.06
	_mantle_forward = Vector3(top.x - from.x, 0.0, top.z - from.z)
	_mantle_time = 0.0
	_mantle_duration = data.mantle_base_time + data.mantle_time_per_metre * float(ledge["height"])
	_mantle_exit_speed = clampf(_flat_speed(), 2.5, data.sprint_speed)
	_air_jumps_left = data.air_jumps
	_air_dash_left = true
	body.announce(&"mantle", {"height": ledge["height"]})


## Up to the level of the ledge, then forward onto it. The body is moved by its velocity, so
## whatever is in the way still stops it.
func _tick_mantle(delta: float) -> void:
	_mantle_time += delta
	var p := clampf(_mantle_time / _mantle_duration, 0.0, 1.0)
	var up := minf(p / 0.6, 1.0)
	up = 1.0 - (1.0 - up) * (1.0 - up)
	var forward := smoothstep(0.5, 1.0, p)
	var target := _mantle_from + Vector3.UP * _mantle_rise * up + _mantle_forward * forward
	body.velocity = ((target - body.global_position) / delta).limit_length(30.0)


func _finish_mantle() -> void:
	_enter_normal()
	var forward := _mantle_forward.normalized()
	# Keeps going at the pace it arrived with, if that is still wished.
	var keep := _mantle_exit_speed if body.get_wish_direction().dot(forward) > 0.3 else 0.0
	body.velocity = forward * keep


func _start_wall(normal: Vector3) -> void:
	if _gliding:
		body.announce(&"glide_ended")
	_gliding = false
	_jump_rising = false
	mode = Mode.WALL
	_set_climbing(true)
	_dash_buffer = 0.0
	_wall_normal = normal
	_wall_wish_up = 1.0
	_wall_side = 0.0
	_air_jumps_left = data.air_jumps
	_air_dash_left = true
	_spend(data.wall_start_cost)
	body.announce(&"wall_run_started", {"normal": normal})


## On a wall the keys are read against the wall, not the camera: forward is up, back is down,
## left and right go along it, whichever way it bends. Corners are followed: an inside one (a
## wall met sideways) by turning onto that wall, an outside one by going round it.
func _tick_wall(delta: float) -> void:
	if _jump_buffer_timer > 0.0:
		_wall_jump()
		return
	var flat_normal := Vector3(_wall_normal.x, 0.0, _wall_normal.z).normalized()
	var into := -flat_normal
	if _intent.slam_pressed:
		_leave_wall(flat_normal * 1.5)
		return
	var move := _intent.move.limit_length(1.0)
	_wall_wish_up = _past_deadzone(move.y, 0.3)
	# Which way "right" is, is settled when the key goes down and kept while it is held: going
	# round a column must not turn back half-way because the view now looks at it from behind.
	var side_key := _past_deadzone(move.x, 0.3)
	if side_key == 0.0:
		_wall_side = 0.0
	elif _wall_side == 0.0:
		_wall_side = _wall_side_sign(into)
	var wish_side := side_key * _wall_side
	var travel := Vector3.UP.cross(flat_normal) * signf(wish_side) # Zero when not going sideways.

	var wall := _find_wall(into, WALL_HOLD_REACH)
	if wall.is_empty():
		# The wall steps back: carry on towards it.
		wall = _find_wall(into, WALL_FAR_REACH)
	if wall.is_empty() and wish_side != 0.0:
		# The wall turns a corner away from the body: its other face is round that corner.
		wall = _find_wall(-travel, WALL_CORNER_REACH, into * (_radius + 0.45))
	if wall.is_empty():
		if _wall_wish_up > 0.0:
			# It ended with nothing to stand on (a spire's tip, a broken edge): hop over it.
			_leave_wall(into * 3.0 + Vector3.UP * data.wall_top_hop)
		else:
			_leave_wall(body.velocity * 0.5)
		return
	# The wall as the probes see it ahead and as the body touches it: a bump met sideways turns
	# the travel around it instead of stopping it.
	var seen: Vector3 = wall["normal"]
	if body.is_on_wall():
		var touched := body.get_wall_normal()
		if absf(touched.y) < WALL_MAX_NORMAL_Y and touched.dot(seen) > 0.2:
			seen = (seen + touched).normalized()
	if wish_side != 0.0:
		# A wall in the way of going sideways (an inside corner): turn onto it.
		var blocking := _find_wall(travel, 0.12)
		if not blocking.is_empty() and (blocking["flat_normal"] as Vector3).dot(travel) < -0.5:
			seen = blocking["normal"]
	var blended := _wall_normal.lerp(seen, 0.4)
	if blended.length_squared() > 0.01:
		_wall_normal = blended.normalized()
	flat_normal = Vector3(_wall_normal.x, 0.0, _wall_normal.z).normalized()
	into = -flat_normal
	var right := Vector3.UP.cross(flat_normal) # To the right when facing the wall.

	if data.can_mantle and _wall_wish_up > 0.3:
		var ledge := _find_ledge(into, wall["distance"], data.mantle_reach)
		if not ledge.is_empty():
			_start_mantle(ledge)
			_tick_mantle(delta)
			return
	var fast := _intent.sprint
	var drain := data.wall_hang_drain
	if _wall_wish_up != 0.0 or wish_side != 0.0:
		drain = data.wall_run_drain if fast else data.wall_climb_drain
	if not _drain(drain * delta):
		body.announce(&"stamina_refused")
		_leave_wall(flat_normal)
		return
	var speed := (data.wall_run_speed if fast else data.wall_climb_speed) * maxf(_speed_scale(), 0.4)
	var normal := _wall_normal
	var up := (Vector3.UP - normal * Vector3.UP.dot(normal)).normalized()
	var climb := _wall_wish_up * speed if _wall_wish_up > 0.0 else _wall_wish_up * data.wall_descend_speed
	var target := up * climb + right * absf(wish_side) * signf(wish_side) * speed * data.wall_side_share
	# Pulled in when the wall curves or steps away, kept against it while moving, and left
	# alone while hanging (pushing on a leaning or bumpy wall would make the body creep).
	var gap: float = wall["distance"] - _radius
	if gap > 0.15:
		target += into * 3.0
	elif _wall_wish_up != 0.0 or wish_side != 0.0:
		target += into * 0.6
	body.velocity = body.velocity.move_toward(target, data.wall_acceleration * delta)


## 1 when "right" on the keys is to the right of someone facing the wall (the view looks at the
## wall, as it nearly always does), -1 when the view looks back from the wall.
func _wall_side_sign(into: Vector3) -> float:
	var view_forward := Basis(Vector3.UP, _intent.view_yaw) * Vector3.FORWARD
	return -1.0 if view_forward.dot(into) < -0.25 else 1.0


## `value` (-1..1) with everything within `deadzone` of zero taken as zero, and the rest
## stretched to still reach 1.
static func _past_deadzone(value: float, deadzone: float) -> float:
	if absf(value) <= deadzone:
		return 0.0
	return signf(value) * (absf(value) - deadzone) / (1.0 - deadzone)


func _wall_jump() -> void:
	var flat_normal := Vector3(_wall_normal.x, 0.0, _wall_normal.z).normalized()
	var right := Vector3.UP.cross(flat_normal)
	var side := _past_deadzone(_intent.move.limit_length(1.0).x, 0.3) * (_wall_side if _wall_side != 0.0 else _wall_side_sign(-flat_normal))
	var away := (flat_normal + right * side * 0.7).normalized()
	_leave_wall(away * data.wall_jump_push + Vector3.UP * data.get_jump_velocity())
	_jump_buffer_timer = 0.0
	_coyote_timer = 0.0
	_jump_rising = true
	body.jumped.emit()
	body.announce(&"wall_jump", {"normal": flat_normal})


func _leave_wall(velocity: Vector3) -> void:
	_enter_normal()
	_wall_cooldown = data.wall_cooldown
	body.velocity = velocity

#endregion

#region Slam

func _try_start_slam() -> bool:
	if not data.can_slam or not _intent.slam_pressed or body.is_on_floor() or _coyote_timer > 0.0:
		return false
	# High enough above something to land on.
	_ray.collision_mask = CLIMB_MASK | PhysicsLayers.OBJECTS
	_ray.from = body.global_position + Vector3.UP * 0.2
	_ray.to = body.global_position + Vector3.DOWN * data.slam_min_height
	if not body.get_world_3d().direct_space_state.intersect_ray(_ray).is_empty():
		return false
	if _gliding:
		body.announce(&"glide_ended")
	_gliding = false
	_jump_rising = false
	mode = Mode.SLAM
	_slam_time = 0.0
	_slam_from = body.global_position.y
	body.announce(&"slam_started")
	return true


func _tick_slam(delta: float) -> void:
	_slam_time += delta
	if _slam_time < data.slam_windup:
		# A beat hanging in the air before the dive.
		body.velocity = body.velocity.move_toward(Vector3.UP * 1.5, 120.0 * delta)
		_slam_from = maxf(_slam_from, body.global_position.y)
		return
	var steer := body.get_wish_direction() * data.slam_steer_speed
	body.velocity = Vector3(steer.x, -data.slam_speed, steer.z)


func _land_slam() -> void:
	var fall := maxf(_slam_from - body.global_position.y, 0.0)
	_enter_normal()
	body.velocity = Vector3.ZERO
	_slam_recovery = data.slam_recovery
	var power := clampf(fall / data.slam_full_height, 0.15, 1.0)
	var radius := data.slam_radius + data.slam_radius_gain * power
	_shockwave(power, radius)
	body.announce(&"slam_landed", {"fall": fall, "power": power, "radius": radius})


## Pushes away everything within `radius` of the feet, less the further it is: characters are
## hurt and knocked back, loose objects are thrown.
func _shockwave(power: float, radius: float) -> void:
	var origin := body.global_position
	(_blast_query.shape as SphereShape3D).radius = radius
	_blast_query.transform = Transform3D(Basis.IDENTITY, origin + Vector3.UP * 0.3)
	for found in body.get_world_3d().direct_space_state.intersect_shape(_blast_query, 24):
		var target: Object = found["collider"]
		var character := target as GameCharacter
		var object := target as PhysicalObject
		if character == null and object == null:
			continue
		var center := character.get_center() if character != null else object.global_position
		var offset := center - origin
		var flat := Vector3(offset.x, 0.0, offset.z)
		var falloff := clampf(1.0 - flat.length() / radius, 0.2, 1.0)
		var push := flat.normalized() if flat.length_squared() > 0.01 else body.get_facing_direction()
		push = (push + Vector3.UP * 0.7).normalized()
		if character != null:
			var damage := (data.slam_damage + data.slam_damage_gain * power) * falloff
			var impulse := push * (data.slam_knockback + data.slam_knockback_gain * power) * falloff
			var hit := Hit.create(damage, impulse, center, body)
			hit.tags.append(&"slam")
			character.receive_hit(hit)
		elif object.holder == null and not object.freeze:
			var speed := (data.slam_object_speed + data.slam_object_speed_gain * power) * falloff
			object.shove(push * minf(object.mass * speed, data.slam_object_impulse * power))

#endregion
