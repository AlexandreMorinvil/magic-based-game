class_name CameraRig
extends Node3D
## Third-person orbit camera controlled by the mouse.
##
## Presentation and look input only: it never changes game state. PlayerInput reads its yaw
## (the movement frame) and its aim ray. It follows the target's *interpolated* transform in
## _process, so it stays smooth on high refresh-rate screens, and it pulls in when a wall or
## structure gets between it and the player. It steps back while the player holds something
## big (a boulder, a column), so it stays in view. It never goes under the water's surface.
## It shows speed: the view widens and the camera drops back a little in a sprint, kicks wider
## for a dash, keeps up with fast climbs and falls, and dips on a hard landing. It shakes: sharply
## when the player is hit, and with a slower, mostly vertical tremble when the ground shakes (a
## heavy rock landing nearby).

## Mouse movements bigger than this (in pixels, per event) are ignored. Browsers sometimes
## report huge spurious jumps while the pointer is locked.
const MAX_MOUSE_DELTA := 400.0

## The node to follow (the player character).
@export var target: Node3D

@export_group("Look")
## Radians of rotation per pixel of mouse movement at 1.0x sensitivity.
@export var base_mouse_sensitivity := 0.0025
## Multiplier set by the player in the pause menu.
@export_range(0.1, 4.0, 0.05) var sensitivity_scale := 1.0
@export var invert_y := false
@export_range(-89.0, 0.0) var min_pitch_degrees := -70.0
@export_range(0.0, 89.0) var max_pitch_degrees := 55.0

@export_group("Framing")
## Height above the target's feet that the camera orbits around.
@export var pivot_height := 1.6
## Over-the-shoulder offset to the right, so the crosshair isn't hidden by the character.
@export var shoulder_offset := 0.55
@export var distance := 4.2
@export var fov := 70.0
## Extra field of view at full sprinting speed, and on top of it during a dash.
@export var run_fov_boost := 8.0
@export var dash_fov_kick := 7.0
## How much further back the camera sits at full sprinting speed (m).
@export var sprint_distance := 0.5
@export var follow_sharpness := 30.0
## Vertical following is softer, so jumps don't shake the view. It tightens with vertical speed
## (by this much per m/s), so a climb or a dive doesn't leave the camera behind.
@export var vertical_follow_sharpness := 14.0
@export var vertical_speed_tightening := 0.9
## How far the view dips on a landing, per m/s of impact (m), and the most it dips.
@export var landing_dip := 0.022
@export var max_landing_dip := 0.45
## Radius of the sphere used to keep the camera out of walls.
@export var collision_radius := 0.25

## Mouse look only works while the game is being played. Set by Main.
var look_enabled := false
## While true the mouse doesn't move the view: the player is turning what they hold with it.
## Set by PlayerInput.
var look_paused := false
var yaw := 0.0
var pitch := deg_to_rad(-15.0)
var camera: Camera3D

var _pivot := Vector3.ZERO
var _current_distance := 4.2
## How much further back the camera is to keep a big held object in view (m).
var _extra_distance := 0.0
## How far the view is dipped by a landing (m), and how fast that is changing: a spring.
var _dip := 0.0
var _dip_velocity := 0.0
var _trauma := 0.0
var _shake_time := 0.0
## How much the ground is shaking under the view (0..1); it fades over about a second.
var _quake := 0.0
var _shape_query := PhysicsShapeQueryParameters3D.new()


func _ready() -> void:
	# Moved every rendered frame from interpolated data: must not be interpolated itself.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var probe := SphereShape3D.new()
	probe.radius = collision_radius
	_shape_query.shape = probe
	_shape_query.collision_mask = PhysicsLayers.CAMERA_BLOCKERS
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.fov = fov
	camera.near = 0.05
	camera.far = 900.0
	add_child(camera)
	camera.current = true
	_current_distance = distance


func _input(event: InputEvent) -> void:
	if not look_enabled or look_paused:
		return
	var motion := event as InputEventMouseMotion
	if motion == null:
		return
	var mouse_delta := motion.screen_relative
	if absf(mouse_delta.x) > MAX_MOUSE_DELTA or absf(mouse_delta.y) > MAX_MOUSE_DELTA:
		return
	var sensitivity := get_mouse_sensitivity()
	var vertical_sign := -1.0 if invert_y else 1.0
	yaw = wrapf(yaw - mouse_delta.x * sensitivity, -PI, PI)
	pitch = clampf(pitch - mouse_delta.y * sensitivity * vertical_sign, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))


func _process(delta: float) -> void:
	if target == null:
		return
	var goal := target.get_global_transform_interpolated().origin + Vector3.UP * pivot_height
	var character := target as GameCharacter
	var vertical_speed := absf(character.velocity.y) if character != null else 0.0
	var horizontal_blend := 1.0 - exp(-follow_sharpness * delta)
	var vertical_blend := 1.0 - exp(-(vertical_follow_sharpness + vertical_speed * vertical_speed_tightening) * delta)
	_pivot = Vector3(
		lerpf(_pivot.x, goal.x, horizontal_blend),
		lerpf(_pivot.y, goal.y, vertical_blend),
		lerpf(_pivot.z, goal.z, horizontal_blend))

	var view_basis := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var shoulder := _pivot + view_basis.x * shoulder_offset
	shoulder = _pivot.lerp(shoulder, _clear_fraction(_pivot, shoulder))
	_extra_distance = lerpf(_extra_distance, _held_object_room() + sprint_distance * _speed_amount(), 1.0 - exp(-2.5 * delta))
	_dip_velocity += (-_dip * 140.0 - _dip_velocity * 16.0) * delta
	_dip += _dip_velocity * delta
	var reach := distance + _extra_distance
	var wanted := shoulder + view_basis.z * reach
	var allowed := reach * _clear_fraction(shoulder, wanted)
	if allowed < _current_distance:
		_current_distance = allowed # Snap in at once so walls are never seen through.
	else:
		_current_distance = lerpf(_current_distance, allowed, 1.0 - exp(-6.0 * delta))

	var shake := Vector3.ZERO
	if _trauma > 0.0:
		_shake_time += delta
		var strength := _trauma * _trauma * 0.3
		shake = view_basis * Vector3(sin(_shake_time * 41.0), sin(_shake_time * 53.0 + 1.3), 0.0) * strength
		_trauma = maxf(_trauma - delta * 1.8, 0.0)
	if _quake > 0.0:
		_shake_time += delta * 0.5
		var strength := _quake * _quake * 0.14
		shake += view_basis * Vector3(0.35 * sin(_shake_time * 37.0 + 2.1), sin(_shake_time * 47.0) * sin(_shake_time * 13.0 + 0.7), 0.0) * strength
		_quake = maxf(_quake - delta * (0.9 + _quake), 0.0)

	var spot := shoulder + view_basis.z * _current_distance + shake + Vector3.DOWN * _dip
	spot.y = maxf(spot.y, _water_level_at(spot) + 0.25)
	global_transform = Transform3D(view_basis, spot)
	var wanted_fov := _target_fov()
	# Widens fast (the kick of a dash) and settles back more slowly.
	camera.fov = lerpf(camera.fov, wanted_fov, 1.0 - exp(-(14.0 if wanted_fov > camera.fov else 5.0) * delta))


## Radians of view rotation per pixel of mouse movement, with the player's sensitivity setting.
func get_mouse_sensitivity() -> float:
	return base_mouse_sensitivity * sensitivity_scale


## Start of the aim ray (the camera position).
func get_aim_origin() -> Vector3:
	return camera.global_position


## Direction of the aim ray (through the centre of the screen).
func get_aim_direction() -> Vector3:
	return -camera.global_basis.z


## Current distance from the shoulder point to the camera (shorter when a wall is close).
func get_current_distance() -> float:
	return _current_distance


## Shakes the camera. Trauma adds up, is capped at 1 and fades over about half a second.
func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


## Shakes the ground under the view (a heavy rock landing nearby, `amount` 0..1): a short jolt
## down and a tremble that adds up, is capped at 1 and fades over about a second.
func add_quake(amount: float) -> void:
	_quake = clampf(_quake + amount, 0.0, 1.0)
	_dip_velocity -= amount * 0.9


## Dips the view as for a landing at `impact_speed` (m/s); it springs back.
func add_landing(impact_speed: float) -> void:
	_dip_velocity -= clampf(impact_speed * landing_dip, 0.0, max_landing_dip) * 12.0


## Keeps the camera shaking at least this much (call it every frame for a lasting tremble).
func sustain_trauma(level: float) -> void:
	_trauma = clampf(maxf(_trauma, level), 0.0, 1.0)


## Instantly places the camera behind the target, looking in direction `look_yaw`.
func snap_behind_target(look_yaw: float) -> void:
	yaw = look_yaw
	pitch = deg_to_rad(-15.0)
	_trauma = 0.0
	_quake = 0.0
	if target != null:
		_pivot = target.global_position + Vector3.UP * pivot_height
	_current_distance = distance
	_extra_distance = 0.0
	_dip = 0.0
	_dip_velocity = 0.0


## How far (0..1) a sphere can travel from `from` to `to` before touching a camera blocker.
func _clear_fraction(from: Vector3, to: Vector3) -> float:
	_shape_query.transform = Transform3D(Basis.IDENTITY, from)
	_shape_query.motion = to - from
	var result := get_world_3d().direct_space_state.cast_motion(_shape_query)
	return result[0] if result.size() > 0 else 1.0


## Extra distance (m) to step back so a big object the target is holding stays in view.
func _held_object_room() -> float:
	var character := target as GameCharacter
	if character == null or character.magic == null:
		return 0.0
	var held := character.magic.get_held_object()
	if held == null:
		return 0.0
	return clampf((held.get_radius() - 0.7) * 1.2, 0.0, 5.0)


## Height of the water surface under the camera (the water lying on the terrain, or held in a
## rock), or -INF where there is none.
func _water_level_at(spot: Vector3) -> float:
	var character := target as GameCharacter
	if character == null or character.world == null:
		return -INF
	return character.world.water_level_near(spot, 0.3)


func _target_fov() -> float:
	var character := target as GameCharacter
	if character == null:
		return fov
	var kick := dash_fov_kick if character.motor != null and character.motor.mode == CharacterMotor.Mode.DASH else 0.0
	return fov + run_fov_boost * _speed_amount() + kick


## How fast the target moves, from 0 at its running speed to 1 at its sprinting speed (speed up a
## ledge or down a dive counts too).
func _speed_amount() -> float:
	var character := target as GameCharacter
	if character == null or character.movement == null:
		return 0.0
	var moves := character.movement
	return clampf(inverse_lerp(moves.run_speed, maxf(moves.sprint_speed, moves.run_speed + 0.1), character.velocity.length()), 0.0, 1.0)
