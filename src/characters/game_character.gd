class_name GameCharacter
extends CharacterBody3D
## A physical fighter: health, damage, knockback, and a body that a CharacterMotor moves (run,
## sprint, dash, walls, ledges, glide, slam: see CharacterMotor). In water it wades (slower the
## deeper it is) and, where it is too deep to stand, swims with its head out.
##
## Game logic only. It never reads input devices: a CharacterController child fills `intent`
## at the start of every physics tick (local player, training dummy, or a network peer later).
## Presentation (body mesh, animation, camera, HUD) only reads this node's state and signals.
##
## The origin is at the feet. The body itself never rotates; `facing_yaw` says where it faces.

signal health_changed(current: float, maximum: float)
signal damaged(hit: Hit)
## A hit passed through the character because it was dodging (the start of a dash).
signal dodged(hit: Hit)
signal died
signal respawned
## Emitted for every jump: from the ground, in the air, off a wall, out of the water.
signal jumped
## Emitted when touching the ground after being airborne, with the downward speed (m/s).
signal landed(impact_speed: float)
## Something the motor did that presentation may want to show: &"dash", &"air_jump",
## &"wall_run_started", &"wall_jump", &"mantle", &"glide_started", &"glide_ended",
## &"slam_started", &"slam_landed", &"hard_landing", &"dodged", &"stamina_refused".
## The same events go out on the World's effect channel, tagged with who moved ("source").
signal movement_event(kind: StringName, details: Dictionary)

@export_group("Movement")
## Every speed, height, time and cost of how this character moves, and which moves it has.
## Left empty, the character gets the defaults of MovementDefinition.
@export var movement: MovementDefinition
## How quickly the body turns towards its movement or aim direction.
@export var turn_speed := 18.0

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
## How much wider (m) the gap the body keeps from what it touches is than the distance at which
## the physics engine starts making contacts (see _keep_out_of_contacts()).
const CONTACT_GAP_EXTRA := 0.01
## A push (see apply_push()) faster than this (m/s), or from something with more momentum than
## this (kg·m/s), staggers the character.
const PUSH_STAGGER_SPEED := 1.5
const BRACE_MOMENTUM := 300.0

var controller: CharacterController
## Moves the body: built in _ready() from `movement`.
var motor: CharacterMotor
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

var _stagger_timer := 0.0
var _respawn_timer := 0.0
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
	_keep_out_of_contacts()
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
	if movement == null:
		movement = MovementDefinition.new()
	motor = CharacterMotor.new()
	motor.setup(self, movement)


func _physics_process(delta: float) -> void:
	if is_dead:
		_process_dead(delta)
		return
	intent.clear()
	if controller != null:
		controller.update_intent(intent, self, delta)
	_update_water()
	_stagger_timer = maxf(_stagger_timer - delta, 0.0)
	motor.tick(delta)
	_push_physical_objects(delta)
	# Magic acts after moving, so whatever it holds follows the character's new position.
	if magic != null:
		magic.tick(intent, delta)
	_update_facing(delta)
	if global_position.y < kill_height:
		reset_to_spawn()


#region Public API

## Applies damage and knockback. Anything that hurts a character goes through here. While the
## character dodges (the first moments of a dash), the hit passes through it instead.
func receive_hit(hit: Hit) -> void:
	if is_dead:
		return
	if motor.is_dodging():
		dodged.emit(hit)
		announce(&"dodged", {"at": hit.position})
		return
	health = maxf(health - hit.damage, 0.0)
	if hit.impulse != Vector3.ZERO:
		apply_knockback(hit.impulse)
	damaged.emit(hit)
	health_changed.emit(health, max_health)
	if health <= 0.0:
		_die()


## Changes velocity by impulse / mass (kg·m/s) and staggers the character for a moment,
## during which momentum dominates and the controller only nudges it. Whatever move was in
## progress (a dash, a wall run, a glide) ends.
func apply_knockback(impulse: Vector3) -> void:
	var velocity_change := impulse / maxf(mass, 0.001)
	velocity += velocity_change
	var stagger := clampf(velocity_change.length() * stagger_per_speed, 0.1, max_stagger)
	_stagger_timer = maxf(_stagger_timer, stagger)


## Something heavy moving into the body carries it along (a rock rolling or flying into it, see
## Rock): its velocity changes by `velocity_change`. A hard push staggers it like a knockback, and
## so does one from something with more momentum (kg·m/s) than it can stand against (a boulder
## rolling into it, however slowly, knocks it off its feet). A gentle one is only a shove.
func apply_push(velocity_change: Vector3, pusher_momentum: float) -> void:
	velocity += velocity_change
	var speed := velocity_change.length()
	if speed > PUSH_STAGGER_SPEED or pusher_momentum > BRACE_MOMENTUM:
		_stagger_timer = maxf(_stagger_timer, clampf(speed * stagger_per_speed, 0.1, max_stagger))


## Sets where reset_to_spawn() puts the character.
func set_spawn(spawn_at: Vector3, yaw: float) -> void:
	spawn_position = spawn_at
	spawn_yaw = yaw


## Puts the character back at its spawn point with full health, full stamina, full magic
## resources and no momentum. Whatever it or its magic was doing is cancelled.
func reset_to_spawn() -> void:
	if magic != null:
		magic.cancel_all(true)
	global_position = spawn_position
	velocity = Vector3.ZERO
	facing_yaw = spawn_yaw
	health = max_health
	is_dead = false
	speed_multiplier = 1.0
	_stagger_timer = 0.0
	_respawn_timer = 0.0
	motor.reset()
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
	return movement.get_jump_velocity()


func is_staggered() -> bool:
	return _stagger_timer > 0.0


## How deep the feet are in water (m), 0 out of it.
func get_submersion() -> float:
	return maxf(_water_level - global_position.y, 0.0)


## Height of the water surface at the character (m), or -INF out of the water.
func get_water_level() -> float:
	return _water_level


func is_swimming() -> bool:
	return _swimming


## Out of the water at once (a kick up from swimming), whatever its depth.
func stop_swimming() -> void:
	_swimming = false


## Short description of the current movement state (debug display).
func get_state_name() -> String:
	return "defeated" if is_dead else motor.get_state_name()


## Tells presentation about something the motor did: on this character (movement_event) and on
## the World's effect channel, at the character's feet, tagged with who it is ("source").
func announce(kind: StringName, details: Dictionary = {}) -> void:
	movement_event.emit(kind, details)
	if world != null:
		var tagged := details.duplicate()
		tagged["source"] = get_instance_id()
		world.emit_effect(kind, global_position, tagged)

#endregion


func _update_water() -> void:
	var water := world.water if world != null else null
	_water_level = water.level_around(global_position, 0.6) if water != null else -INF
	var submersion := get_submersion()
	_swimming = submersion > (swim_depth - 0.25 if _swimming else swim_depth)


## To the physics engine a moving character is an unstoppable, infinitely heavy body: touching a
## rock, it would shove it, or spin it by rubbing along it, whatever its weight (a 3 t rock rolled
## away from a character walking past it). So the body keeps a gap from everything it touches just
## wider than the distance at which the engine makes contacts, and never takes part in the rigid
## bodies' collisions. It still stops against them (move_and_slide), they still hit it (a moving
## rock makes the contact, and carries the body along: see Rock), and it moves them only with the force a person has
## (_push_physical_objects). The visual is lowered by the gap, so the feet stay on the ground.
func _keep_out_of_contacts() -> void:
	var reach := float(ProjectSettings.get_setting("physics/jolt_physics_3d/simulation/speculative_contact_distance", 0.02))
	var gap := maxf(reach, 0.0) + CONTACT_GAP_EXTRA
	var visual := get_node_or_null(^"Visual") as Node3D
	if visual != null:
		visual.position.y -= gap - safe_margin
	safe_margin = gap


## Shoves loose physical objects the character walks into: light rocks slide away, heavy ones
## don't budge (the same force accelerates them less, and they grip the ground more).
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


## The body turns to where the move in progress takes it (a dash, a wall, a sprint), or else to
## where it aims (combat stance), or else to where it walks.
func _update_facing(delta: float) -> void:
	var staggered := is_staggered()
	var desired := Vector3.ZERO if staggered else motor.get_facing_override()
	if desired.length_squared() < 0.0001:
		if intent.face_aim or (magic != null and magic.wants_aim_stance()):
			desired = Vector3(intent.aim_direction.x, 0.0, intent.aim_direction.z)
		elif not staggered:
			desired = get_wish_direction()
	if desired.length_squared() < 0.0001:
		return
	var target_yaw := atan2(-desired.x, -desired.z)
	facing_yaw = wrapf(lerp_angle(facing_yaw, target_yaw, 1.0 - exp(-turn_speed * delta)), -PI, PI)


func _die() -> void:
	is_dead = true
	_respawn_timer = respawn_delay
	motor.interrupt()
	if magic != null:
		magic.cancel_all(false)
	died.emit()


## While defeated the body keeps falling and sliding, without control, until it respawns.
func _process_dead(delta: float) -> void:
	if not is_on_floor():
		velocity.y = maxf(velocity.y - movement.gravity * movement.fall_gravity_multiplier * delta, -movement.max_fall_speed)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, knockback_friction * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	move_and_slide()
	_respawn_timer -= delta
	if _respawn_timer <= 0.0 or global_position.y < kill_height:
		reset_to_spawn()
