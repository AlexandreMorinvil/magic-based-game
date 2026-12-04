class_name PhysicalObject
extends RigidBody3D
## A dynamic object that magic can create, move and throw: rocks (including matter broken off
## the terrain) now; ice and more later. It is shared by every magic system:
## - Manipulation: a holder gives it a target point and the object pushes itself towards it
##   with a limited force, so heavier objects respond more slowly. The holder can also turn it
##   (turn_held()): the same grip turns it, so heavier objects turn more slowly too. Anyone can
##   grab a free object, which is also how a thrown object can be caught.
## - Impacts: when it strikes something that can take a Hit (characters now, structures later),
##   it deals damage and knockback computed from its momentum (mass x closing speed). What it
##   does when it hits anything else is up to the kind of object (a rock knocks, see Rock).
## - Emerging: magic can raise it out of a surface before it becomes a free physical body.
## - Lifetime: free objects resting for `rest_lifetime` dissolve (rocks never do); World also
##   caps their number.
## - Water: in the water a free object is pushed up by what it displaces (buoyancy: it sinks more
##   slowly, as rock is heavier than water) and slowed down (drag). That is the water lying on the
##   terrain, or the water held in a rock's hollow (WaterPocket): there the drag is relative to that
##   water, which moves with its rock and sloshes.

signal impacted(target: Node, hit: Hit)

## How strongly a held object closes the gap to its target (1/s), the fastest it travels
## there (m/s), and how quickly its velocity reacts (1/s).
const HOLD_STIFFNESS := 7.0
const HOLD_MAX_SPEED := 16.0
const HOLD_RESPONSE := 10.0
## Turning a held object to the orientation its holder gives it: how strongly it closes the gap
## (1/s), the fastest it turns (rad/s) and how quickly its spin reacts (1/s). The grip that turns
## it comes from the same force as the hold: TURN_GRIP x (the hold's acceleration / its radius)
## is the most its spin can change (rad/s²), so a heavy rock turns slowly, as it moves slowly.
const TURN_STIFFNESS := 10.0
const TURN_MAX_SPEED := 9.0
const TURN_RESPONSE := 20.0
const TURN_GRIP := 2.5
## Furthest the orientation it is given may run ahead of the one it has (rad): a heavy rock lags
## behind the mouse, and turning the mouse on doesn't wind up turns it would keep making after.
const TURN_MAX_LEAD := 1.6
## Seconds before this object can hurt the same target again.
const HIT_COOLDOWN := 0.5
const DISSOLVE_TIME := 0.8
## Objects falling below this height are removed.
const FALL_LIMIT := -25.0
## How quickly water slows an object in it (1/s), plus this much more per m/s of speed, and how
## quickly it stops its spin (1/s).
const WATER_DRAG := 2.0
const WATER_SPEED_DRAG := 0.8
const WATER_SPIN_DRAG := 2.5
## Physics steps of velocity history kept to measure impacts. Contacts are reported a step
## after the collision response, so the velocity just before the impact is a step or two old.
const VELOCITY_HISTORY := 4

## What it is made of (see Surface).
@export var material_kind: StringName = Surface.EARTH
## Category used for World's object limits (&"rock", &"fragment"...).
@export var kind: StringName = &"object"
## Gravity multiplier while free. Above 1 gives snappier arcs than real gravity.
@export var free_gravity_scale := 1.4

@export_group("Impact")
## Closing speed (m/s) below which an impact hurts nobody.
@export var min_impact_speed := 4.0
## Damage per unit of momentum (kg·m/s) at impact.
@export var damage_per_momentum := 0.018
@export var max_damage := 60.0
## Share of the impact momentum passed on to the target as knockback.
@export var knockback_transfer := 0.6
## Largest knockback (kg·m/s) one impact can give, so a falling column shoves rather than
## launches whoever it lands on.
@export var max_knockback := 2600.0
## Upward push added to a knockback, relative to its horizontal part.
@export var knockback_lift := 0.3

@export_group("Lifetime")
## Seconds a free object may rest before it dissolves (INF: never).
@export var rest_lifetime := 45.0

## The character currently controlling the object, or null when it is free.
var holder: GameCharacter = null
## Once it has broken apart: the biggest of its pieces, which its holder now holds instead.
var successor: PhysicalObject = null
## Node holding the visuals; it is scaled when the object emerges or dissolves.
var visual_root: Node3D

static var _physics_material: PhysicsMaterial

var _hold_target := Vector3.ZERO
var _hold_velocity := Vector3.ZERO
var _hold_force := 0.0
## The force (N) the hold drove it with in the last step (zero while free).
var _hold_push := Vector3.ZERO
var _hold_spin := Vector3.ZERO
## Once its holder has turned it: the orientation the hold keeps it in (world space), instead of
## letting it settle into `_hold_spin`.
var _hold_orientation := Basis.IDENTITY
var _orientation_held := false
var _velocity_history := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _history_index := 0
var _hit_cooldowns: Dictionary[int, float] = {}
## Knockback (kg·m/s) its hits gave each target (instance id) during their cooldown: what a push
## from it (see Rock) has already given that target.
var _hit_knockbacks: Dictionary[int, float] = {}
var _ignored_body: PhysicsBody3D = null
var _ignore_time := 0.0
var _rest_time := 0.0
var _emerging := false
var _dissolve_time := -1.0
var _dissolve_from := Vector3.ZERO
var _dissolve_scale := Vector3.ONE
var _highlight := &""
var _world: World
## A blow meant to move it (shove()) was given since the last physics step.
var _shoved := false


func _init() -> void:
	collision_layer = PhysicsLayers.OBJECTS
	collision_mask = PhysicsLayers.OBJECT_MASK
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	angular_damp = 0.6
	physics_material_override = _shared_physics_material()


func _enter_tree() -> void:
	_world = World.of(self)


func _exit_tree() -> void:
	_stop_ignoring()


func _ready() -> void:
	gravity_scale = free_gravity_scale
	body_entered.connect(_on_body_entered)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	# Remember recent velocities (before this step's collisions) to measure impacts.
	_history_index = (_history_index + 1) % VELOCITY_HISTORY
	_velocity_history[_history_index] = state.linear_velocity
	_shoved = false
	_hold_push = Vector3.ZERO
	if holder == null:
		_float(state)
		return
	var to_target := _hold_target - state.transform.origin
	var desired := _hold_velocity + (to_target * HOLD_STIFFNESS).limit_length(HOLD_MAX_SPEED)
	var max_acceleration := _hold_force / maxf(mass, 0.1)
	var acceleration := ((desired - state.linear_velocity) * HOLD_RESPONSE).limit_length(max_acceleration)
	state.linear_velocity += acceleration * state.step
	_hold_push = acceleration * mass
	if _orientation_held:
		_turn_to_orientation(state, max_acceleration)
	else:
		state.angular_velocity = state.angular_velocity.lerp(_hold_spin, 1.0 - exp(-3.0 * state.step))


## Spins it towards `_hold_orientation`, no faster than the grip allows and slowing down in time
## to stop there.
func _turn_to_orientation(state: PhysicsDirectBodyState3D, max_acceleration: float) -> void:
	var error := Quaternion(_hold_orientation) * Quaternion(state.transform.basis.orthonormalized()).inverse()
	if error.w < 0.0:
		error = -error # The short way round.
	var max_spin_change := TURN_GRIP * max_acceleration / maxf(get_radius(), 0.25)
	var desired := Vector3.ZERO
	var axis := Vector3(error.x, error.y, error.z)
	if axis.length_squared() > 1e-10:
		var angle := error.get_angle()
		var speed := minf(minf(angle * TURN_STIFFNESS, 0.9 * sqrt(2.0 * max_spin_change * angle)), TURN_MAX_SPEED)
		desired = axis.normalized() * speed
	var change := ((desired - state.angular_velocity) * TURN_RESPONSE).limit_length(max_spin_change)
	state.angular_velocity += change * state.step


func _physics_process(delta: float) -> void:
	if not _hit_cooldowns.is_empty():
		for target_id in _hit_cooldowns.keys():
			_hit_cooldowns[target_id] -= delta
			if _hit_cooldowns[target_id] <= 0.0:
				_hit_cooldowns.erase(target_id)
	if _ignored_body != null and _ignore_time < INF:
		_ignore_time -= delta
		if _ignore_time <= 0.0:
			_stop_ignoring()
	if is_dissolving():
		_advance_dissolve(delta)
		return
	if global_position.y < FALL_LIMIT:
		queue_free()
		return
	if holder != null or _emerging or linear_velocity.length_squared() > 0.04:
		_rest_time = 0.0
	else:
		_rest_time += delta
		if _rest_time > rest_lifetime:
			dissolve()


#region Manipulation

func can_be_grabbed_by(character: GameCharacter) -> bool:
	return not _emerging and not is_dissolving() and (holder == null or holder == character)


## Takes control of the object: it stops falling and ignores collisions with its holder.
func grab(character: GameCharacter) -> void:
	holder = character
	gravity_scale = 0.0
	sleeping = false
	_hold_target = global_position
	_hold_velocity = Vector3.ZERO
	_orientation_held = false
	_ignore(character, INF)


## While held: where the object should go, how fast that point moves, the force available
## (N) and the spin to settle into.
func set_hold_target(target: Vector3, target_velocity: Vector3, max_force: float, spin: Vector3) -> void:
	_hold_target = target
	_hold_velocity = target_velocity
	_hold_force = max_force
	_hold_spin = spin


## While held: turns the orientation the hold keeps it in by `rotation` (world space). The first
## turn starts from the orientation it has; from then on the hold keeps it turned that way (until
## it is let go) and no longer lets it spin. The orientation never runs more than TURN_MAX_LEAD
## ahead of the one it has.
func turn_held(rotation: Basis) -> void:
	var current := global_basis.orthonormalized()
	if not _orientation_held:
		_hold_orientation = current
		_orientation_held = true
	_hold_orientation = (rotation * _hold_orientation).orthonormalized()
	var have := Quaternion(current)
	var want := Quaternion(_hold_orientation)
	var lead := have.angle_to(want)
	if lead > TURN_MAX_LEAD:
		_hold_orientation = Basis(have.slerp(want, TURN_MAX_LEAD / lead))
	sleeping = false


## While held: squares it up, to the nearest orientation at right angles to the one it had when it
## was made (for a chunk of terrain: as it lay in the ground, or turned by quarter turns).
func square_up_held() -> void:
	var from := _hold_orientation if _orientation_held else global_basis.orthonormalized()
	var x := _nearest_axis(from.x, Vector3.ZERO)
	var y := _nearest_axis(from.y, x)
	_hold_orientation = Basis(x, y, x.cross(y))
	_orientation_held = true
	sleeping = false


## True once its holder has turned it: the hold keeps the orientation it was given.
func is_orientation_held() -> bool:
	return _orientation_held


## The orientation the hold turns it to (only meaningful while is_orientation_held()).
func get_held_orientation() -> Basis:
	return _hold_orientation


## The world axis (signed) closest to `direction`, leaving out the one along `taken`.
static func _nearest_axis(direction: Vector3, taken: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var best_dot := -1.0
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		if absf(axis.dot(taken)) > 0.5:
			continue
		var along := direction.dot(axis)
		if absf(along) > best_dot:
			best_dot = absf(along)
			best = axis if along >= 0.0 else -axis
	return best


## Gives it a blow (kg·m/s) meant to move it, such as a slam's shockwave. Unlike a character
## leaning on it (see Rock), nothing holds it back.
func shove(impulse: Vector3) -> void:
	sleeping = false
	apply_central_impulse(impulse)
	_shoved = true


## Lets go with the given velocity. The former holder is ignored for `ignore_holder_for`
## seconds, so a throw doesn't hit the thrower.
func release(launch_velocity: Vector3, ignore_holder_for: float) -> void:
	var former := holder
	holder = null
	_orientation_held = false
	gravity_scale = free_gravity_scale
	linear_velocity = launch_velocity
	sleeping = false
	if former != null:
		_ignore(former, maxf(ignore_holder_for, 0.0))

#endregion

#region Emerging and dissolving

## Starts rising out of a surface: frozen and without collisions until end_emerging().
func begin_emerging() -> void:
	_emerging = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	_set_collisions_enabled(false)


## Becomes a normal physical body.
func end_emerging() -> void:
	_emerging = false
	_set_collisions_enabled(true)
	freeze = false
	sleeping = false


## Sinks into the ground and disappears.
func dissolve() -> void:
	if is_dissolving():
		return
	holder = null
	_stop_ignoring()
	_dissolve_time = 0.0
	_dissolve_from = global_position
	_dissolve_scale = visual_root.scale if visual_root != null else Vector3.ONE
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	_set_collisions_enabled(false)
	if _world != null:
		_world.emit_effect(&"object_dissolved", global_position, {"radius": get_radius()})


func is_emerging() -> bool:
	return _emerging


func is_dissolving() -> bool:
	return _dissolve_time >= 0.0


## Seconds it has been lying still (0 while it moves or is held).
func get_rest_time() -> float:
	return _rest_time

#endregion

## Approximate radius (m). Subclasses with a real size override it.
func get_radius() -> float:
	return 0.5


## Approximate volume of matter (m³): what it displaces in water. Subclasses with a real shape
## override it.
func get_volume() -> float:
	var r := get_radius()
	return 4.0 / 3.0 * PI * r * r * r * 0.6


## Gravity (m/s²) pulling on the object while it is free.
func get_free_gravity() -> float:
	return float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * free_gravity_scale


## Presentation hook: outlines the object (&"target" when aimed at, &"held" while held, or
## &"" for none).
func set_highlight(mode: StringName) -> void:
	if mode == _highlight or visual_root == null:
		return
	_highlight = mode
	var overlay: Material = GameMaterials.highlight(mode) if mode != &"" else null
	var meshes: Array[Node] = visual_root.find_children("*", "MeshInstance3D", true, false)
	meshes.append(visual_root)
	for node in meshes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance != null:
			mesh_instance.material_overlay = overlay


## In the water: pushed up by the water it displaces and slowed down (relative to the water).
func _float(state: PhysicsDirectBodyState3D) -> void:
	if _world == null:
		return
	var at := state.transform.origin
	var r := get_radius()
	var water := _world.water
	var level := water.level_around(at, r + 0.35) if water != null else -INF
	# The water held in a rock's hollow it is in (not its own).
	var flow := Vector3.ZERO
	for pocket in _world.water_pockets:
		if pocket.rock == self:
			continue
		var held := pocket.water_round(at, r)
		if held.w > level:
			level = held.w
			flow = Vector3(held.x, held.y, held.z)
	if level <= at.y - r:
		return
	if (state.linear_velocity - flow).length_squared() < 0.01 and state.angular_velocity.length_squared() < 0.01 and state.get_contact_count() > 0:
		return # Lying still on the bottom: touching its velocity would keep it from ever resting.
	var share := clampf((level - (at.y - r)) / (2.0 * r), 0.0, 1.0)
	var lift := WaterField.DENSITY * get_volume() * share * get_free_gravity() / maxf(mass, 0.1)
	state.linear_velocity += Vector3.UP * lift * state.step
	var relative := state.linear_velocity - flow
	var drag := (WATER_DRAG + WATER_SPEED_DRAG * relative.length()) * share
	state.linear_velocity = flow + relative * exp(-drag * state.step)
	state.angular_velocity *= exp(-WATER_SPIN_DRAG * share * state.step)


func _on_body_entered(body: Node) -> void:
	if is_dissolving() or _emerging or body == holder:
		return
	if body.has_method(&"receive_hit"):
		if not _hit_cooldowns.has(body.get_instance_id()):
			_strike(body)


## Its recent velocity (from the last few steps) moving fastest along `axis`, either way: its
## velocity just before an impact along that axis.
func get_recent_velocity_along(axis: Vector3) -> Vector3:
	var best := _velocity_history[0]
	for velocity in _velocity_history:
		if absf(velocity.dot(axis)) > absf(best.dot(axis)):
			best = velocity
	return best


## Its fastest speed (m/s) over the last few steps.
func get_recent_speed() -> float:
	return _fastest_recent_velocity().length()


## Hits something that can take a Hit, with damage and knockback from the impact momentum.
func _strike(body: Node) -> void:
	var target_velocity := Vector3.ZERO
	var moving_body := body as CharacterBody3D
	if moving_body != null:
		target_velocity = moving_body.velocity
	var center: Vector3 = body.call(&"get_center") if body.has_method(&"get_center") else (body as Node3D).global_position
	var toward := center - global_position
	if toward.length_squared() < 0.0001:
		toward = _fastest_recent_velocity()
	var own_velocity := _impact_velocity(toward.normalized())
	var relative := own_velocity - target_velocity
	# Only the object's own motion makes it a hit: running into a resting rock hurts nobody.
	# Once it is a hit, the closing speed sets its strength: fleeing softens it, charging into
	# it makes it worse.
	var closing_speed := relative.dot(toward.normalized())
	if own_velocity.dot(toward.normalized()) < min_impact_speed or closing_speed < min_impact_speed:
		return
	var momentum := mass * closing_speed
	var impulse := relative.normalized() * minf(momentum * knockback_transfer, max_knockback)
	impulse.y = maxf(impulse.y, 0.0) + Vector2(impulse.x, impulse.z).length() * knockback_lift
	var contact := global_position + toward.normalized() * minf(get_radius(), toward.length())
	var hit := Hit.create(minf(momentum * damage_per_momentum, max_damage), impulse, contact, self)
	hit.tags.append(material_kind)
	_hit_cooldowns[body.get_instance_id()] = HIT_COOLDOWN
	_hit_knockbacks[body.get_instance_id()] = _hit_knockbacks.get(body.get_instance_id(), 0.0) + impulse.length()
	body.call(&"receive_hit", hit)
	impacted.emit(body, hit)
	if _world != null:
		_world.emit_effect(&"impact", contact, {"momentum": momentum, "radius": get_radius(), "material": material_kind, "hit": true})


## The recent velocity that was moving fastest towards `direction` (the pre-impact velocity).
func _impact_velocity(direction: Vector3) -> Vector3:
	var best := _velocity_history[0]
	for velocity in _velocity_history:
		if velocity.dot(direction) > best.dot(direction):
			best = velocity
	return best


func _fastest_recent_velocity() -> Vector3:
	var best := Vector3.ZERO
	for velocity in _velocity_history:
		if velocity.length_squared() > best.length_squared():
			best = velocity
	return best


func _advance_dissolve(delta: float) -> void:
	_dissolve_time += delta
	var t := clampf(_dissolve_time / DISSOLVE_TIME, 0.0, 1.0)
	global_position = _dissolve_from + Vector3.DOWN * get_radius() * 1.2 * t
	if visual_root != null:
		visual_root.scale = _dissolve_scale * maxf(1.0 - t, 0.001)
	if t >= 1.0:
		queue_free()


## Doesn't touch `body` for `duration` seconds (water running out of a rock's hollow doesn't
## splash on its rim).
func pass_through(body: PhysicsBody3D, duration: float) -> void:
	_ignore(body, duration)


func _ignore(body: PhysicsBody3D, duration: float) -> void:
	if _ignored_body != body:
		_stop_ignoring()
		add_collision_exception_with(body)
		body.add_collision_exception_with(self)
		_ignored_body = body
	_ignore_time = duration


func _stop_ignoring() -> void:
	if _ignored_body != null and is_instance_valid(_ignored_body):
		remove_collision_exception_with(_ignored_body)
		_ignored_body.remove_collision_exception_with(self)
	_ignored_body = null


func _set_collisions_enabled(enabled: bool) -> void:
	for child in get_children():
		var shape := child as CollisionShape3D
		if shape != null:
			shape.disabled = not enabled


static func _shared_physics_material() -> PhysicsMaterial:
	if _physics_material == null:
		_physics_material = PhysicsMaterial.new()
		_physics_material.friction = 0.9
		_physics_material.rough = true
		_physics_material.bounce = 0.12
	return _physics_material
