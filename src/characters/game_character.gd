class_name GameCharacter
extends CharacterBody3D
## A physical fighter: movement physics, health, damage and knockback. In water it wades (slower
## the deeper it is) and, where it is too deep to stand, swims with its head out.
##
## Game logic only. It never reads input devices: a CharacterController child fills `intent`
## at the start of every physics tick (local player, training dummy, or a network peer later).
## Presentation (body mesh, animation, camera, HUD) only reads this node's state and signals.
##
## The origin is at the feet. The body itself never rotates; `facing_yaw` says where it faces.

signal health_changed(current: float, maximum: float)
signal damaged(hit: Hit)
signal died
signal respawned
signal jumped
## Emitted when touching the ground after being airborne, with the downward speed (m/s).
signal landed(impact_speed: float)

@export_group("Movement")
## Default movement speed (m/s).
@export var walk_speed := 5.5
## Speed while holding Run (m/s).
@export var run_speed := 9.0
## How quickly the target speed is reached on the ground (m/s²).
@export var ground_acceleration := 60.0
## Deceleration on the ground when stopping or reversing (m/s²).
@export var ground_braking := 80.0
## Steering acceleration while airborne (m/s²).
@export var air_acceleration := 22.0
## Horizontal slowdown in the air when there is no movement input (m/s²).
@export var air_drag := 2.0
## How quickly the body turns towards its movement or aim direction.
@export var turn_speed := 14.0

@export_group("Jump")
## Apex height of a full jump (m).
@export var jump_height := 1.5
@export var gravity := 24.0
## Extra gravity while falling, for snappier jumps.
@export var fall_gravity_multiplier := 1.6
## Extra gravity while still rising after Jump was released (short hop).
@export var jump_cut_gravity_multiplier := 2.5
@export var max_fall_speed := 45.0
## A jump still works this long after walking off a ledge (s).
@export var coyote_time := 0.12
## A jump pressed this long before landing happens on landing (s).
@export var jump_buffer_time := 0.12

@export_group("Physical")
## Height of the middle of the body above the feet (m): where hits and aim are centred.
@export var center_height := 0.9
## Turns impulses (kg·m/s) into velocity changes: heavier characters are pushed less.
@export var mass := 80.0
## Deceleration while sliding on the ground after a knockback (m/s²).
@export var knockback_friction := 14.0
## Fraction of normal air control kept while staggered.
@export_range(0.0, 1.0) var stagger_air_control := 0.15
## Stagger duration per m/s of knockback (s).
@export var stagger_per_speed := 0.06
@export var max_stagger := 1.0

@export_group("Water")
## Depth of water at the feet (m) from which the character swims instead of walking on the bottom.
@export var swim_depth := 1.35
## While swimming, the feet float this far below the surface (m): the head stays out.
@export var float_depth := 1.3
## Swimming speed (m/s).
@export var swim_speed := 2.6
## Share of the normal speed left when wading in water up to swim_depth (more in shallower water).
@export_range(0.1, 1.0) var wading_speed_share := 0.5

@export_group("Health")
@export var max_health := 100.0
@export var respawn_delay := 2.0
## Falling below this height counts as leaving the arena.
@export var kill_height := -30.0

## Force (N) used to shove loose physical objects the character walks into.
const PUSH_FORCE := 900.0

var controller: CharacterController
## The character's magic (a MagicSystem child), or null.
var magic: MagicSystem
## The World this character lives in (set by World).
var world: World
var intent := CharacterIntent.new()
var health := 100.0
var is_dead := false
## Direction the body faces, in radians. 0 faces -Z.
var facing_yaw := 0.0
## Abilities can slow the character down (e.g. while carrying something heavy).
var speed_multiplier := 1.0
var spawn_position := Vector3.ZERO
var spawn_yaw := 0.0

var _coyote_timer := 0.0
var _jump_buffer_timer := 0.0
var _jump_rising := false
var _stagger_timer := 0.0
var _respawn_timer := 0.0
var _was_on_floor := false
var _vertical_speed_before_move := 0.0
## Height of the water surface at the character (m), or -INF out of the water.
var _water_level := -INF
var _swimming := false


func _ready() -> void:
	collision_layer = PhysicsLayers.CHARACTERS
	collision_mask = PhysicsLayers.CHARACTER_MASK
	# Only the arena and structures (e.g. a rising pillar) carry the character like a moving
	# platform. A flying rock must never count as one: leaving a "platform" adds its velocity.
	platform_floor_layers = PhysicsLayers.WORLD | PhysicsLayers.STRUCTURES
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	floor_constant_speed = true
	health = max_health
	# The spawn point is wherever the character was placed in the scene (rotate the node
	# around Y to choose where it faces). The body itself never rotates; facing_yaw does.
	set_spawn(global_position, global_rotation.y)
	rotation = Vector3.ZERO
	facing_yaw = spawn_yaw
	for child in get_children():
		if child is CharacterController and controller == null:
			controller = child
		elif child is MagicSystem and magic == null:
			magic = child


func _physics_process(delta: float) -> void:
	if is_dead:
		_process_dead(delta)
		return
	intent.clear()
	if controller != null:
		controller.update_intent(intent, self, delta)
	_update_water()
	_update_timers(delta)
	_apply_gravity(delta)
	_apply_horizontal_movement(delta)
	_try_jump()
	_vertical_speed_before_move = velocity.y
	move_and_slide()
	_push_physical_objects(delta)
	_after_move()
	# Magic acts after moving, so whatever it holds follows the character's new position.
	if magic != null:
		magic.tick(intent, delta)
	_update_facing(delta)
	if global_position.y < kill_height:
		reset_to_spawn()


#region Public API

## Applies damage and knockback. Anything that hurts a character goes through here.
func receive_hit(hit: Hit) -> void:
	if is_dead:
		return
	health = maxf(health - hit.damage, 0.0)
	if hit.impulse != Vector3.ZERO:
		apply_knockback(hit.impulse)
	damaged.emit(hit)
	health_changed.emit(health, max_health)
	if health <= 0.0:
		_die()


## Changes velocity by impulse / mass (kg·m/s) and staggers the character for a moment,
## during which momentum dominates and the controller only nudges it.
func apply_knockback(impulse: Vector3) -> void:
	var velocity_change := impulse / maxf(mass, 0.001)
	velocity += velocity_change
	_jump_rising = false
	if velocity_change.y > 0.0:
		_coyote_timer = 0.0
	var stagger := clampf(velocity_change.length() * stagger_per_speed, 0.1, max_stagger)
	_stagger_timer = maxf(_stagger_timer, stagger)


## Sets where reset_to_spawn() puts the character.
func set_spawn(spawn_at: Vector3, yaw: float) -> void:
	spawn_position = spawn_at
	spawn_yaw = yaw


## Puts the character back at its spawn point with full health, full magic resources and
## no momentum. Whatever its magic was doing is cancelled.
func reset_to_spawn() -> void:
	if magic != null:
		magic.cancel_all(true)
	global_position = spawn_position
	velocity = Vector3.ZERO
	facing_yaw = spawn_yaw
	health = max_health
	is_dead = false
	speed_multiplier = 1.0
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_jump_rising = false
	_stagger_timer = 0.0
	_respawn_timer = 0.0
	_was_on_floor = false
	_water_level = -INF
	_swimming = false
	reset_physics_interpolation()
	health_changed.emit(health, max_health)
	respawned.emit()


## The world-space direction the controller wants to move in (length <= 1).
func get_wish_direction() -> Vector3:
	var move_input := intent.move.limit_length(1.0)
	if move_input == Vector2.ZERO:
		return Vector3.ZERO
	return Basis(Vector3.UP, intent.view_yaw) * Vector3(move_input.x, 0.0, -move_input.y)


func get_facing_direction() -> Vector3:
	return Vector3(-sin(facing_yaw), 0.0, -cos(facing_yaw))


## Middle of the body (the origin is at the feet). Used to aim at and hit characters.
func get_center() -> Vector3:
	return global_position + Vector3.UP * center_height


func get_horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func get_jump_velocity() -> float:
	return sqrt(2.0 * gravity * jump_height)


func is_staggered() -> bool:
	return _stagger_timer > 0.0


## How deep the feet are in water (m), 0 out of it.
func get_submersion() -> float:
	return maxf(_water_level - global_position.y, 0.0)


func is_swimming() -> bool:
	return _swimming


## Short description of the current movement state (debug display).
func get_state_name() -> String:
	if is_dead:
		return "defeated"
	if is_staggered():
		return "staggered"
	if _swimming:
		return "swimming"
	if not is_on_floor():
		return "airborne"
	if get_submersion() > 0.2:
		return "wading"
	var speed := get_horizontal_speed()
	if speed < 0.2:
		return "idle"
	return "running" if speed > walk_speed + 0.5 else "walking"

#endregion


func _update_timers(delta: float) -> void:
	if is_on_floor():
		_coyote_timer = coyote_time
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
	_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)
	if intent.jump_pressed:
		_jump_buffer_timer = jump_buffer_time
	_stagger_timer = maxf(_stagger_timer - delta, 0.0)


func _update_water() -> void:
	var water := world.water if world != null else null
	_water_level = water.level_around(global_position, 0.6) if water != null else -INF
	var submersion := get_submersion()
	_swimming = submersion > (swim_depth - 0.25 if _swimming else swim_depth)


func _apply_gravity(delta: float) -> void:
	if _swimming:
		# Floats with the head out: drawn towards its floating depth, gently.
		var wanted := clampf((_water_level - float_depth - global_position.y) * 4.0, -3.0, 2.0)
		velocity.y = move_toward(velocity.y, wanted, 22.0 * delta)
		_jump_rising = false
		return
	var submersion := get_submersion()
	if submersion > 0.0 and velocity.y < 0.0:
		velocity.y *= exp(-3.0 * minf(submersion, 1.0) * delta) # The water brakes a fall.
	if is_on_floor() and velocity.y <= 0.0:
		_jump_rising = false
		return
	var g := gravity
	if velocity.y < 0.0:
		g *= fall_gravity_multiplier
		_jump_rising = false
	elif _jump_rising and not intent.jump_held:
		g *= jump_cut_gravity_multiplier
	velocity.y = maxf(velocity.y - g * delta, -max_fall_speed)


## Moves the horizontal velocity towards the wished velocity at a rate that depends on the
## situation, so knockbacks and jumps keep their momentum but walking feels immediate.
func _apply_horizontal_movement(delta: float) -> void:
	var wish := get_wish_direction()
	var magic_multiplier := magic.get_move_speed_multiplier() if magic != null else 1.0
	var top_speed := (run_speed if intent.run else walk_speed) * speed_multiplier * magic_multiplier
	if _swimming:
		top_speed = swim_speed * speed_multiplier * magic_multiplier
	elif get_submersion() > 0.05:
		top_speed *= lerpf(1.0, wading_speed_share, clampf(get_submersion() / swim_depth, 0.0, 1.0))
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var target := wish * top_speed
	var rate: float
	if _swimming and not is_staggered():
		rate = ground_acceleration * 0.3
	elif is_staggered():
		rate = knockback_friction if is_on_floor() else air_acceleration * stagger_air_control
	elif is_on_floor():
		var stopping_or_reversing := wish == Vector3.ZERO or horizontal.dot(target) < 0.0
		rate = ground_braking if stopping_or_reversing else ground_acceleration
	elif wish == Vector3.ZERO:
		rate = air_drag
	else:
		# Steering in the air never slows you below your current speed.
		target = wish * maxf(top_speed, horizontal.length())
		rate = air_acceleration
	horizontal = horizontal.move_toward(target, rate * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _try_jump() -> void:
	if _swimming and _jump_buffer_timer > 0.0 and not is_staggered():
		# A kick up out of the water, enough to climb onto a low bank.
		velocity.y = get_jump_velocity() * 0.8
		_jump_buffer_timer = 0.0
		_swimming = false
		jumped.emit()
		return
	if _jump_buffer_timer <= 0.0 or _coyote_timer <= 0.0 or is_staggered():
		return
	velocity.y = get_jump_velocity()
	_jump_buffer_timer = 0.0
	_coyote_timer = 0.0
	_jump_rising = true
	jumped.emit()


func _after_move() -> void:
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor:
		landed.emit(maxf(-_vertical_speed_before_move, 0.0))
	_was_on_floor = on_floor


## Shoves loose physical objects the character walks into: light rocks roll away, heavy ones
## barely budge (the same force accelerates them less).
func _push_physical_objects(delta: float) -> void:
	for i in get_slide_collision_count():
		var collision := get_slide_collision(i)
		var body := collision.get_collider() as PhysicalObject
		if body == null or body.holder != null or body.freeze:
			continue
		var push := -collision.get_normal()
		push.y = 0.0
		if push.length_squared() < 0.01:
			continue # Standing on it, not pushing it.
		body.apply_central_impulse(push.normalized() * PUSH_FORCE * delta)


func _update_facing(delta: float) -> void:
	var desired := Vector3.ZERO
	if intent.face_aim or (magic != null and magic.wants_aim_stance()):
		desired = Vector3(intent.aim_direction.x, 0.0, intent.aim_direction.z)
	elif not is_staggered():
		desired = get_wish_direction()
	if desired.length_squared() < 0.0001:
		return
	var target_yaw := atan2(-desired.x, -desired.z)
	facing_yaw = wrapf(lerp_angle(facing_yaw, target_yaw, 1.0 - exp(-turn_speed * delta)), -PI, PI)


func _die() -> void:
	is_dead = true
	_respawn_timer = respawn_delay
	if magic != null:
		magic.cancel_all(false)
	died.emit()


## While defeated the body keeps falling and sliding, without control, until it respawns.
func _process_dead(delta: float) -> void:
	if not is_on_floor():
		velocity.y = maxf(velocity.y - gravity * fall_gravity_multiplier * delta, -max_fall_speed)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, knockback_friction * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	move_and_slide()
	_respawn_timer -= delta
	if _respawn_timer <= 0.0 or global_position.y < kill_height:
		reset_to_spawn()
