class_name GameCharacter
extends CharacterBody3D
## A physical fighter: health, damage, knockback, and a body that a CharacterMotor moves (run,
## sprint, dash, ledges, glide, slam: see CharacterMotor). In water it wades (slower the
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
## Emitted for every jump: from the ground, in the air, out of the water.
signal jumped
## Emitted when touching the ground after being airborne, with the downward speed (m/s).
signal landed(impact_speed: float)
## Something the motor did that presentation may want to show: &"dash", &"air_jump",
## &"mantle", &"glide_started", &"glide_ended", &"slam_started", &"slam_landed", &"hard_landing",
## &"dodged", &"stamina_refused", &"pinned".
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

@export_group("Weight")
## Weight (kg) pressing the character against the ground or a wall (see add_load()) from which
## it is pinned: pressed down a little (see PINNED_SQUASH), it can only crawl (no jumping,
## dashing, climbing or sprinting).
@export var pin_load := 200.0
## Weight (kg) from which the body gives way: it is pressed flatter and flatter, losing health as
## it goes, until it is crushed flat (and dead).
@export var hurt_load := 1000.0
## Weight (kg) that crushes the character flat in CRUSH_TIME (and a heavier one quicker).
@export var crush_load := 3000.0
## Health lost per second while giving way under hurt_load, and just under crush_load.
@export var crush_damage_rate := Vector2(33.0, 100.0)

## Force (N) used to shove loose physical objects the character walks into.
const PUSH_FORCE := 900.0
## How much wider (m) the gap the body keeps from what it touches is than the distance at which
## the physics engine starts making contacts (see _keep_out_of_contacts()).
const CONTACT_GAP_EXTRA := 0.01
## A push (see apply_push()) faster than this (m/s), or from something with more momentum than
## this (kg·m/s), staggers the character.
const PUSH_STAGGER_SPEED := 1.5
const BRACE_MOMENTUM := 300.0
## How long (s) the weight on the character takes to build up and to ease off: the blow of a
## knock lasts a step (it is a hit, see PhysicalObject), a weight lying on it stays. It is eased
## as a force (which way and how hard), so a rock touching both shoulders by turns (a crease
## between its parts on the head) presses straight down, not to each side in turn.
const LOAD_BUILD_TIME := 0.03
const LOAD_EASE_TIME := 0.12
## How far (m) behind the character, the way a weight presses it, something must be for it to be
## pressed against it (the ground under it, a wall, another rock): with nothing there it is
## only carried along.
const BRACE_REACH := 0.12
## A weight pressing more than this slant (rad) away from straight into what the character is
## pressed against doesn't pin it: it squeezes it out sideways (a rock's edge on its shoulder, a
## tilted slab), at up to SQUEEZE_SPEED (m/s) from pin_load on.
const SQUEEZE_SLANT := 0.7
const SQUEEZE_SPEED := 3.0
## Being pressed down hurts in blows this far apart (s).
const CRUSH_TICK := 0.25
## How far a weight between pin_load and hurt_load presses the body down (share of the way from
## standing to flat, at hurt_load), and how fast (share per second) it is pressed down that far or
## straightens up again once there is room.
const PINNED_SQUASH := 0.3
const SQUASH_SPEED := 1.5
## Under crush_load the body is flattened in this long (s); under n times as much, n times
## quicker (25 t: in a few steps, before a slab set on a head has time to tip off it).
const CRUSH_TIME := 0.3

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
## The surface of big water or water held in a rock (see feel_water()) round the character, how
## fast it moves (m/s, level), and the physics frame it was felt in.
var _big_water_level := -INF
var _big_water_velocity := Vector3.ZERO
var _big_water_frame := -10

## What pressed on the character during the last physics step (see add_load()): the summed
## weight (kg, the way it pressed), the points weighted by it, and who pressed.
var _load_in := Vector3.ZERO
var _load_points := Vector3.ZERO
var _pressers: Array[PhysicsBody3D] = []
## The weight pressing on it (kg, the way it presses), eased (see LOAD_BUILD_TIME), and the
## share of it pressing it against something.
var _press := Vector3.ZERO
var _load := 0.0
var _crush_damage := 0.0
var _crush_wait := 0.0
var _crushed := false
## What pressed on it lately, and for how much longer it counts (s): the body gives way faster
## than a weight falls, so what crushes it may not be touching it at that very moment.
## Keyed by instance id: a rock may be freed meanwhile.
var _recent_pressers: Dictionary[int, float] = {}
## What crushed it: it passes through them until it respawns, and then until it is clear of them
## (`_releasing`, checked from `_release_wait` physics steps on): to the physics engine a
## teleported character is still where it was during the next step, and would shove a rock it
## was inside of down through the ground.
var _crushed_by: Array[PhysicsBody3D] = []
var _releasing: Array = [] # Untyped: what is in it may be freed meanwhile.
var _release_wait := 0
var _body_shape: CollisionShape3D
## The body is a capsule standing on the feet. A weight presses it shorter (`_squash`, 0 standing
## to 1 flat, as short as a capsule goes: its width), so what lies on it comes down with it.
var _capsule: CapsuleShape3D
var _stand_height := 1.8
var _flat_height := 0.8
var _shape_base := 0.0
var _squash := 0.0
var _room_query: PhysicsShapeQueryParameters3D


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
		if child is CollisionShape3D and _body_shape == null:
			_body_shape = child as CollisionShape3D
			if _body_shape.shape is CapsuleShape3D:
				# Its own copy: pressing this body down mustn't press down others of its kind.
				_capsule = _body_shape.shape.duplicate()
				_body_shape.shape = _capsule
				_stand_height = _capsule.height
				_flat_height = _capsule.radius * 2.0
				_shape_base = _body_shape.position.y - _stand_height * 0.5
		if child is CharacterController and controller == null:
			controller = child
		elif child is MagicSystem and magic == null:
			magic = child
	if movement == null:
		movement = MovementDefinition.new()
	motor = CharacterMotor.new()
	motor.setup(self, movement)


func _physics_process(delta: float) -> void:
	_release_crushers()
	if is_dead:
		_process_dead(delta)
		return
	intent.clear()
	if controller != null:
		controller.update_intent(intent, self, delta)
	_update_water()
	_stagger_timer = maxf(_stagger_timer - delta, 0.0)
	_update_load(delta)
	if is_dead:
		return # Crushed.
	motor.tick(delta)
	_push_physical_objects(delta)
	# Magic acts after moving, so whatever it holds follows the character's new position.
	if magic != null and not magic.dormant:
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
	# A dodge lets a blow through, not a weight lying on the character.
	if motor.is_dodging() and not hit.tags.has(&"crush"):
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
## progress (a dash, a climb, a glide) ends.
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


## Something heavy presses on the character during this physics step (a rock lying on it, or
## pressed onto it by magic: see Rock). `weight` is the force it presses with, as a weight in kg
## along the way it presses (a rock lying on the head presses down with its mass), `at` where.
## Called every step the press lasts. Pressed against the ground or a wall, the character is
## pinned (pin_load), hurt (hurt_load) or crushed (crush_load); pressed at a slant it is squeezed
## out sideways; pressed against nothing, it is only carried along.
func add_load(weight: Vector3, presser: PhysicsBody3D, at: Vector3) -> void:
	if is_dead:
		return
	_load_in += weight
	_load_points += at * weight.length()
	if not _pressers.has(presser):
		_pressers.append(presser)


## The weight (kg) pressing the character against something (eased over a moment).
func get_load() -> float:
	return _load


## True while a weight pins the character: it can only crawl (see pin_load).
func is_pinned() -> bool:
	return _load >= pin_load and not is_dead


## How close the weight on it is to crushing it (0..1), for presentation.
func get_load_share() -> float:
	return clampf(_load / maxf(crush_load, 1.0), 0.0, 1.0)


## The body's height now, as a share of its standing height: less while a weight presses it down.
func get_height_share() -> float:
	return lerpf(1.0, _flat_height / maxf(_stand_height, 0.01), _squash)


## Water other than the water lying on the terrain stands round the character this physics step:
## big water (a wave, a shell), or the water held in a rock (WaterPocket, which calls this every
## step the character stands in it, even while its water lies asleep). Its surface is at `level`
## (m), moving at `velocity` (m/s): the character wades or swims in it as in the water lying on the
## terrain, and swimming, it drifts with it (see get_current()). Felt by several at once, the highest
## counts.
func feel_water(level: float, velocity: Vector3) -> void:
	var frame := Engine.get_physics_frames()
	if _big_water_frame != frame or level > _big_water_level:
		_big_water_frame = frame
		_big_water_level = level
		_big_water_velocity = Vector3(velocity.x, 0.0, velocity.z)


## How fast (m/s, level) the water the character is in moves: big water's (see feel_water()); the
## water lying on the terrain counts as still.
func get_current() -> Vector3:
	return _big_water_velocity if Engine.get_physics_frames() - _big_water_frame <= 1 else Vector3.ZERO


## Radius (m) of the body (its capsule).
func get_body_radius() -> float:
	return _capsule.radius if _capsule != null else 0.4


## Height (m) of the body now, from its feet: less while a weight presses it down.
func get_body_height() -> float:
	return _stand_height * get_height_share()


## True while defeated by a weight (until it respawns).
func is_crushed() -> bool:
	return _crushed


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
	_clear_load()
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
	# Big water is stepped after the characters: what it felt last frame is where it is now.
	if Engine.get_physics_frames() - _big_water_frame <= 1:
		_water_level = maxf(_water_level, _big_water_level)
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


## The body turns to where the move in progress takes it (a dash, a ledge, a sprint), or else to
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
		_step_onto_what_lies_on_spawn()


#region Weight

## Turns what pressed on the character in the last step into the weight it bears: only what
## presses it against something counts. Pins, hurts or crushes it, or squeezes it out.
func _update_load(delta: float) -> void:
	var pressing := _load_in
	var points := _load_points
	var pressers := _pressers
	_load_in = Vector3.ZERO
	_load_points = Vector3.ZERO
	_pressers = []
	for id in _recent_pressers.keys():
		_recent_pressers[id] -= delta
		if _recent_pressers[id] <= 0.0:
			_recent_pressers.erase(id)
	for presser in pressers:
		if is_instance_valid(presser):
			_recent_pressers[presser.get_instance_id()] = 0.5
	if is_dead:
		pressing = Vector3.ZERO
	var ease := LOAD_BUILD_TIME if pressing.length_squared() > _press.length_squared() else LOAD_EASE_TIME
	_press = _press.lerp(pressing, 1.0 - exp(-delta / ease))
	if _press.length_squared() < 1.0:
		_press = Vector3.ZERO
	var bearing := 0.0
	if _press != Vector3.ZERO:
		var direction := _press.normalized()
		var against := KinematicCollision3D.new()
		if test_move(global_transform, direction * BRACE_REACH, against):
			var normal := against.get_normal()
			if direction.angle_to(-normal) > SQUEEZE_SLANT:
				var out := _press - normal * _press.dot(normal)
				_squeeze_out(out.normalized(), _press.length())
			else:
				bearing = maxf(_press.dot(-normal), 0.0)
	var was_pinned := is_pinned()
	_load = bearing
	if is_pinned() and not was_pinned:
		announce(&"pinned", {"load": _load})
	if is_dead:
		return
	var at := points / maxf(pressing.length(), 0.001) if pressing.length_squared() > 1.0 else get_center()
	_press_down(delta)
	_crush_wait -= delta
	var lethal := _crush_damage >= health - 0.001
	if _crush_damage <= 0.0 or (_crush_wait > 0.0 and not lethal):
		return
	var hit := Hit.create(_crush_damage, Vector3.ZERO, at, pressers[0] if not pressers.is_empty() else null)
	hit.tags.append(&"crush")
	_crushed = lethal # Known before `died` goes out.
	_crush_damage = 0.0
	_crush_wait = CRUSH_TICK
	receive_hit(hit)
	if is_dead:
		var crushers: Array[PhysicsBody3D] = []
		for id in _recent_pressers:
			var presser := instance_from_id(id) as PhysicsBody3D
			if presser != null:
				crushers.append(presser)
		_fall_under(crushers, at)


## The body gives way under the weight. Pinned, it is pressed down a little and holds there. From
## hurt_load it collapses, losing health as it goes: what height it has left goes with the health
## it has left, so it is flat when its health runs out, and what lies on it comes down with it all
## the way (it does not hold a weight up at its full height until it dies). Freed, it straightens
## up again as far as there is room.
func _press_down(delta: float) -> void:
	if _load >= hurt_load:
		var rate := max_health / CRUSH_TIME * _load / maxf(crush_load, 1.0)
		if _load < crush_load:
			rate = lerpf(crush_damage_rate.x, crush_damage_rate.y, (_load - hurt_load) / maxf(crush_load - hurt_load, 1.0))
		var left := health - _crush_damage
		var damage := minf(rate * delta, left)
		_squash += (1.0 - _squash) * damage / maxf(left, 0.001)
		_crush_damage += damage
	else:
		var target := PINNED_SQUASH * clampf((_load - pin_load) / maxf(hurt_load - pin_load, 1.0), 0.0, 1.0)
		var step := SQUASH_SPEED * delta
		if target > _squash:
			_squash = minf(_squash + step, target)
		elif target < _squash:
			var straighter := maxf(_squash - step, target)
			if _has_room(straighter):
				_squash = straighter
	_fit_body()


## Sets the body's height from how far it is pressed down: shorter from the top, feet in place.
func _fit_body() -> void:
	if _capsule == null:
		return
	var height := lerpf(_stand_height, _flat_height, _squash)
	if absf(_capsule.height - height) < 0.001:
		return
	_capsule.height = height
	_body_shape.position.y = _shape_base + height * 0.5


## True if the body pressed down by `squash` has room to stand (nothing in the way above it).
func _has_room(squash: float) -> bool:
	if _capsule == null or not is_inside_tree():
		return true
	var height := lerpf(_stand_height, _flat_height, squash)
	if height <= _capsule.height:
		return true
	if _room_query == null:
		_room_query = PhysicsShapeQueryParameters3D.new()
		_room_query.shape = CapsuleShape3D.new()
		_room_query.collision_mask = PhysicsLayers.OBJECTS | PhysicsLayers.WORLD | PhysicsLayers.STRUCTURES
		_room_query.exclude = [get_rid()]
	var room := _room_query.shape as CapsuleShape3D
	room.radius = maxf(_capsule.radius - 0.05, 0.05)
	room.height = maxf(height - 0.1, room.radius * 2.0)
	_room_query.transform = Transform3D(Basis(), global_position + Vector3.UP * (_shape_base + 0.1 + room.height * 0.5))
	return get_world_3d().direct_space_state.intersect_shape(_room_query, 1).is_empty()


## Pressed at a slant against something: slips out from under the weight the way it slants.
func _squeeze_out(out: Vector3, weight: float) -> void:
	var speed := SQUEEZE_SPEED * clampf(weight / maxf(pin_load, 1.0), 0.0, 1.0)
	var gain := speed - velocity.dot(out)
	if gain > 0.0:
		velocity += out * gain


## Crushed: what pressed on it comes down through the body (it no longer holds it up) and comes
## to rest on the ground, until the character respawns.
func _fall_under(pressers: Array[PhysicsBody3D], at: Vector3) -> void:
	_crushed = true
	velocity = Vector3.ZERO # Pinned where it was crushed, not sliding away.
	for presser in pressers:
		_releasing.erase(presser)
		if is_instance_valid(presser) and not _crushed_by.has(presser):
			add_collision_exception_with(presser)
			presser.add_collision_exception_with(self)
			var rigid := presser as RigidBody3D
			if rigid != null:
				rigid.sleeping = false
			_crushed_by.append(presser)
	if world != null:
		world.emit_effect(&"character_crushed", global_position, {"source": get_instance_id(), "at": at, "load": _load})


## Respawned or reset: nothing presses on it any more, and what crushed it will collide with it
## again once it is clear of it (see _release_crushers()).
func _clear_load() -> void:
	_load_in = Vector3.ZERO
	_load_points = Vector3.ZERO
	_pressers.clear()
	_recent_pressers.clear()
	_press = Vector3.ZERO
	_load = 0.0
	_crush_damage = 0.0
	_crush_wait = 0.0
	_crushed = false
	_squash = 0.0
	_fit_body()
	_releasing.append_array(_crushed_by)
	_crushed_by.clear()
	_release_wait = 2


## Collides again with what crushed it, once its body is clear of it.
func _release_crushers() -> void:
	if _releasing.is_empty():
		return
	if _release_wait > 0:
		_release_wait -= 1
		return
	var still: Array = []
	for presser: Variant in _releasing:
		if not is_instance_valid(presser):
			continue
		var body := presser as PhysicsBody3D
		if _overlaps(body):
			still.append(body)
		else:
			remove_collision_exception_with(body)
			body.remove_collision_exception_with(self)
	_releasing = still


## True if the body overlaps `other`.
func _overlaps(other: PhysicsBody3D) -> bool:
	if _body_shape == null or not is_inside_tree():
		return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _body_shape.shape
	query.transform = global_transform * _body_shape.transform
	query.collision_mask = other.collision_layer
	query.exclude = [get_rid()]
	for found in get_world_3d().direct_space_state.intersect_shape(query, 16):
		if found["collider"] == other:
			return true
	return false


## Back at its spawn point after a defeat: if something lies there (the rock that crushed it), it
## stands on top of it instead of inside it.
func _step_onto_what_lies_on_spawn() -> void:
	if _body_shape == null or not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = _body_shape.shape
	room.transform = Transform3D(Basis(), spawn_position + Vector3.UP * 0.05) * _body_shape.transform
	room.collision_mask = PhysicsLayers.OBJECTS
	room.exclude = [get_rid()]
	if space.intersect_shape(room, 1).is_empty():
		return
	var ray := PhysicsRayQueryParameters3D.create(spawn_position + Vector3.UP * 30.0, spawn_position, PhysicsLayers.OBJECTS | PhysicsLayers.WORLD | PhysicsLayers.STRUCTURES, [get_rid()])
	var found := space.intersect_ray(ray)
	if found.is_empty():
		return
	global_position = (found["position"] as Vector3) + Vector3.UP * 0.05
	reset_physics_interpolation()

#endregion
