@tool
class_name CharacterVisual
extends Node3D
## Placeholder body made of primitive shapes, with simple procedural animation: a run cycle
## that lengthens into a sprint, leaning into speed and banking into turns, a pose for every
## move of the motor (dash and step back, running on a wall, climbing over a ledge, gliding,
## the somersault of a jump in the air, the dive and the landing of a slam), jump pose, landing
## squash, hit flash and recoil, bent double and crawling under a heavy weight, a fall when
## defeated, and flattened when crushed.
##
## Presentation only: it reads its parent GameCharacter and never changes it. Transforms are
## updated in _physics_process so physics interpolation keeps them smooth at any frame rate.
## It also builds in the editor (@tool) so characters are visible while editing scenes.

## Distance covered by one full run cycle (two steps), in metres: running, and sprinting.
const STRIDE_LENGTH := 1.9
const SPRINT_STRIDE_LENGTH := 3.4
## How long the somersault of a jump in the air lasts (s).
const FLIP_TIME := 0.42

@export var body_color := Color(0.20, 0.28, 0.45)
@export var accent_color := Color(0.93, 0.52, 0.16)
@export var skin_color := Color(0.86, 0.70, 0.56)
@export var dark_color := Color(0.14, 0.15, 0.19)
@export var hair_color := Color(0.17, 0.11, 0.08)

var _character: GameCharacter
var _body: Node3D
var _left_leg: Node3D
var _right_leg: Node3D
var _left_arm: Node3D
var _right_arm: Node3D
var _materials: Array[StandardMaterial3D] = []

var _walk_phase := 0.0
## The pose of the whole body, eased towards what the current move asks for: how far it
## pitches forward (rad), the height that pitch turns around (m), how far it is moved forward
## and lowered (m), and how far it banks into a turn (rad).
var _pitch := 0.0
var _pivot := 0.0
var _push := 0.0
var _drop := 0.0
var _bank := 0.0
var _last_flat := Vector3.ZERO
## Seconds left of the somersault of a jump in the air.
var _flip := 0.0
var _squash := 0.0
var _squash_velocity := 0.0
var _recoil := Vector3.ZERO
var _flash := 0.0
var _applied_flash := 0.0
var _defeat := 0.0
## How flat the body is pressed (0..1): crushed under a weight.
var _flat := 0.0


func _ready() -> void:
	_build()
	if Engine.is_editor_hint():
		return # In the editor only the static body is shown.
	_character = get_parent() as GameCharacter
	if _character != null:
		_character.jumped.connect(_on_jumped)
		_character.landed.connect(_on_landed)
		_character.damaged.connect(_on_damaged)
		_character.respawned.connect(_on_respawned)
		_character.movement_event.connect(_on_movement_event)


func _physics_process(delta: float) -> void:
	if _character == null or _character.motor == null:
		return
	var motor := _character.motor
	var moves := _character.movement
	var mode := motor.mode
	var speed := _character.get_horizontal_speed()
	var on_floor := _character.is_on_floor()
	var moving := on_floor and mode == CharacterMotor.Mode.NORMAL and speed > 0.3
	var run_amount := clampf(inverse_lerp(moves.run_speed, maxf(moves.sprint_speed, moves.run_speed + 0.1), speed), 0.0, 1.0)

	# Run cycle: the phase advances with the distance travelled, so feet don't slide.
	var swing := 0.0
	var cycle_speed := 0.0
	var stride_length := lerpf(STRIDE_LENGTH, SPRINT_STRIDE_LENGTH, run_amount)
	if moving:
		cycle_speed = speed
		swing = lerpf(0.5, 0.95, run_amount) * clampf(speed / maxf(moves.run_speed, 0.1), 0.0, 1.0)
	elif mode == CharacterMotor.Mode.WALL:
		cycle_speed = _character.velocity.length()
		swing = 0.85 * clampf(cycle_speed / 3.0, 0.0, 1.0)
		stride_length = 2.2
	_walk_phase = fmod(_walk_phase + cycle_speed * delta * TAU / stride_length, TAU)
	var stride := sin(_walk_phase) * swing

	var left_leg := stride
	var right_leg := -stride
	var left_arm := -stride * 0.9
	var right_arm := stride * 0.9
	var arm_spread := 0.1
	var pitch := (0.06 + run_amount * 0.3) if moving else 0.0
	var pivot := 0.0
	var push := 0.0
	var drop := 0.0
	match mode:
		CharacterMotor.Mode.DASH:
			if motor.is_backstep():
				pitch = -0.3
				left_leg = 0.55
				right_leg = -0.2
				left_arm = 0.8
				right_arm = 0.8
			else:
				# Thrown forward, arms swept back.
				pitch = 0.62
				left_leg = 0.95
				right_leg = -0.8
				left_arm = -1.15
				right_arm = -1.15
				arm_spread = 0.35
		CharacterMotor.Mode.WALL:
			# Leaning back off the wall, feet on it, hands reaching up it.
			pitch = -0.75
			push = 0.26
			left_arm = 1.3 - stride
			right_arm = 1.3 + stride
		CharacterMotor.Mode.MANTLE:
			var over := motor.get_mantle_progress()
			pitch = 0.35
			left_arm = lerpf(2.9, 0.5, over)
			right_arm = lerpf(2.9, 0.5, over)
			left_leg = 1.1 * (1.0 - over)
			right_leg = 0.3 * (1.0 - over)
		CharacterMotor.Mode.SLAM:
			if motor.is_winding_up_slam():
				# Curled up at the top, one beat before the dive.
				pitch = 0.25
				pivot = 1.0
				left_leg = 1.3
				right_leg = 1.1
				left_arm = 2.7
				right_arm = 2.7
				arm_spread = 0.45
			else:
				pitch = 0.15
				left_leg = -0.15
				right_leg = 0.55
				left_arm = -0.6
				right_arm = 2.9
				arm_spread = 0.2
		_:
			if motor.is_recovering():
				# Down on one fist where the slam landed.
				pitch = 0.5
				drop = 0.3
				left_leg = 0.95
				right_leg = -0.95
				left_arm = 1.0
				right_arm = -0.5
			elif not on_floor and motor.is_gliding():
				# Laid out on the air, arms wide.
				pitch = 0.95
				pivot = 1.0
				left_leg = -0.2
				right_leg = -0.38
				left_arm = 0.0
				right_arm = 0.0
				arm_spread = 1.4
			elif not on_floor:
				left_leg = 0.55
				right_leg = -0.3
				left_arm = 0.4
				right_arm = 0.4
				arm_spread = 0.45
				if _character.velocity.y < -14.0:
					left_arm = 2.4 # A long fall: arms thrown up.
					right_arm = 2.4
	if _character.is_staggered():
		left_arm = 1.3
		right_arm = 1.1
		arm_spread = 0.8
	if _character.is_pinned():
		# Pressed down under the weight (see the body's scale below), knees bent, arms braced
		# up against it, crawling out.
		pitch = 0.2
		left_leg = 1.0 + stride * 0.5
		right_leg = 1.0 - stride * 0.5
		left_arm = 2.7
		right_arm = 2.7
		arm_spread = 0.5

	var limb_blend := 1.0 - exp(-18.0 * delta)
	_left_leg.rotation.x = lerpf(_left_leg.rotation.x, left_leg, limb_blend)
	_right_leg.rotation.x = lerpf(_right_leg.rotation.x, right_leg, limb_blend)
	_left_arm.rotation.x = lerpf(_left_arm.rotation.x, left_arm, limb_blend)
	_right_arm.rotation.x = lerpf(_right_arm.rotation.x, right_arm, limb_blend)
	_left_arm.rotation.z = lerpf(_left_arm.rotation.z, -arm_spread, limb_blend)
	_right_arm.rotation.z = lerpf(_right_arm.rotation.z, arm_spread, limb_blend)

	# Banking: the body rolls into a turn, more the faster it runs.
	var flat := Vector3(_character.velocity.x, 0.0, _character.velocity.z)
	var bank := 0.0
	if moving and flat.length_squared() > 1.0 and _last_flat.length_squared() > 1.0:
		bank = clampf(_last_flat.signed_angle_to(flat, Vector3.UP) / delta * speed * 0.0035, -0.3, 0.3)
	_last_flat = flat

	# Body: the pose of the move, squash and stretch, recoil from hits, fall over when defeated.
	var pose_blend := 1.0 - exp(-16.0 * delta)
	_pitch = lerpf(_pitch, pitch, pose_blend)
	_pivot = lerpf(_pivot, pivot, pose_blend)
	_push = lerpf(_push, push, pose_blend)
	_drop = lerpf(_drop, drop, pose_blend)
	_bank = lerpf(_bank, bank, 1.0 - exp(-8.0 * delta))
	_squash_velocity += (-_squash * 320.0 - _squash_velocity * 18.0) * delta
	_squash += _squash_velocity * delta
	_recoil = _recoil.lerp(Vector3.ZERO, 1.0 - exp(-6.0 * delta))
	var crushed := _character.is_crushed()
	var defeat_target := 1.0 if _character.is_dead and not crushed else 0.0
	_defeat = move_toward(_defeat, defeat_target, delta * 3.0)
	_flat = move_toward(_flat, 1.0 if crushed else 0.0, delta * 12.0)

	# The somersault of a jump in the air: one full turn forward, around the middle of the body.
	var turn_height := _pivot
	var lean := -_pitch
	if _flip > 0.0:
		_flip = maxf(_flip - delta, 0.0)
		lean -= TAU * smoothstep(0.0, 1.0, 1.0 - _flip / FLIP_TIME)
		turn_height = 1.0
	_body.rotation = Vector3(lean + _recoil.x - _defeat * 1.45, _character.facing_yaw, _recoil.z + _bank)
	# Turning around a point above the feet: move the body so that point stays where it is.
	var offset := Vector3(0.0, turn_height * (1.0 - cos(lean)), -turn_height * sin(lean))
	offset += Vector3(0.0, absf(sin(_walk_phase)) * 0.06 * swing - _drop, -_push)
	_body.position = Basis(Vector3.UP, _character.facing_yaw) * offset
	var squash := clampf(_squash, -0.35, 0.35)
	# As tall as the body a weight presses down (see GameCharacter), and flatter still once crushed.
	var tall := _character.get_height_share() * (1.0 - _flat * 0.7)
	var wide := 1.0 + (1.0 - tall) * 0.5
	_body.scale = Vector3((1.0 - squash * 0.5) * wide, (1.0 + squash) * tall, (1.0 - squash * 0.5) * wide)
	_reach_for_focus(1.0 - exp(-22.0 * delta))

	_flash = maxf(_flash - delta * 4.0, 0.0)
	if not is_equal_approx(_flash, _applied_flash):
		_applied_flash = _flash
		for material in _materials:
			material.emission = Color(1.0, 0.25, 0.15) * _flash


## While the character's magic manipulates something (a rock being pulled, held or just
## thrown), both arms reach towards it.
func _reach_for_focus(blend: float) -> void:
	if _character.magic == null or _character.is_dead:
		return
	var focus: Variant = _character.magic.get_focus_point()
	if focus == null:
		return
	var focus_point: Vector3 = focus
	var local_focus := _body.global_transform.affine_inverse() * focus_point
	for arm: Node3D in [_left_arm, _right_arm]:
		var direction := (local_focus - arm.position).normalized()
		# An arm hangs along -Y; these angles turn it to point along `direction`.
		arm.rotation.x = lerp_angle(arm.rotation.x, atan2(-direction.z, -direction.y), blend)
		arm.rotation.z = lerp_angle(arm.rotation.z, asin(clampf(direction.x, -1.0, 1.0)), blend)


func _on_jumped() -> void:
	_squash_velocity += 2.2


func _on_landed(impact_speed: float) -> void:
	_squash_velocity -= clampf(impact_speed * 0.3, 0.0, 4.0)


func _on_damaged(hit: Hit) -> void:
	_flash = 1.0
	var strength := clampf(hit.impulse.length() / _character.mass * 0.06, 0.0, 0.5)
	var local_push := Basis(Vector3.UP, _character.facing_yaw).inverse() * hit.impulse.normalized()
	# Tilt the top of the body away from the hit.
	_recoil = Vector3(local_push.z, 0.0, -local_push.x) * strength


func _on_movement_event(kind: StringName, _details: Dictionary) -> void:
	match kind:
		&"air_jump":
			_flip = FLIP_TIME
		&"dash":
			_squash_velocity += 1.8
		&"wall_jump", &"mantle":
			_squash_velocity += 1.2


func _on_respawned() -> void:
	_squash = 0.0
	_squash_velocity = 0.0
	_recoil = Vector3.ZERO
	_flash = 0.0
	_defeat = 0.0
	_flat = 0.0
	_pitch = 0.0
	_pivot = 0.0
	_push = 0.0
	_drop = 0.0
	_bank = 0.0
	_flip = 0.0


func _build() -> void:
	var cloth := _make_material(body_color)
	var accent := _make_material(accent_color)
	var skin := _make_material(skin_color)
	var dark := _make_material(dark_color)

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	_left_leg = _add_limb(Vector3(-0.13, 0.9, 0.0), 0.1, 0.9, dark)
	_right_leg = _add_limb(Vector3(0.13, 0.9, 0.0), 0.1, 0.9, dark)
	for leg in [_left_leg, _right_leg]:
		var foot := BoxMesh.new()
		foot.size = Vector3(0.15, 0.09, 0.26)
		_add_part(leg, foot, accent, Vector3(0.0, -0.86, -0.05))

	var torso := CapsuleMesh.new()
	torso.radius = 0.24
	torso.height = 0.8
	torso.radial_segments = 12
	torso.rings = 3
	_add_part(_body, torso, cloth, Vector3(0.0, 1.2, 0.0))

	var belt := CylinderMesh.new()
	belt.top_radius = 0.255
	belt.bottom_radius = 0.255
	belt.height = 0.1
	belt.radial_segments = 12
	_add_part(_body, belt, accent, Vector3(0.0, 0.93, 0.0))

	var scarf := TorusMesh.new()
	scarf.inner_radius = 0.1
	scarf.outer_radius = 0.2
	scarf.rings = 12
	scarf.ring_segments = 6
	_add_part(_body, scarf, accent, Vector3(0.0, 1.52, 0.0))

	var head := SphereMesh.new()
	head.radius = 0.17
	head.height = 0.34
	head.radial_segments = 12
	head.rings = 6
	_add_part(_body, head, skin, Vector3(0.0, 1.66, 0.0))

	# Hair: a dome tilted backwards, covering the top and back of the head.
	var hair_mesh := SphereMesh.new()
	hair_mesh.radius = 0.185
	hair_mesh.height = 0.185
	hair_mesh.is_hemisphere = true
	hair_mesh.radial_segments = 12
	hair_mesh.rings = 4
	var hair := MeshInstance3D.new()
	hair.mesh = hair_mesh
	hair.material_override = _make_material(hair_color)
	hair.position = Vector3(0.0, 1.67, 0.01)
	hair.rotation.x = 0.55
	_body.add_child(hair)

	# Eye band: shows which way the character faces.
	var eyes := BoxMesh.new()
	eyes.size = Vector3(0.2, 0.05, 0.06)
	_add_part(_body, eyes, dark, Vector3(0.0, 1.69, -0.145))

	_left_arm = _add_limb(Vector3(-0.33, 1.47, 0.0), 0.07, 0.62, cloth)
	_right_arm = _add_limb(Vector3(0.33, 1.47, 0.0), 0.07, 0.62, cloth)
	for arm in [_left_arm, _right_arm]:
		var hand := SphereMesh.new()
		hand.radius = 0.075
		hand.height = 0.15
		hand.radial_segments = 8
		hand.rings = 4
		_add_part(arm, hand, skin, Vector3(0.0, -0.64, 0.0))


## A pivot at `pivot_position` with a capsule hanging down from it.
func _add_limb(pivot_position: Vector3, radius: float, length: float, material: Material) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pivot_position
	_body.add_child(pivot)
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = length
	capsule.radial_segments = 8
	capsule.rings = 2
	_add_part(pivot, capsule, material, Vector3(0.0, -length * 0.5, 0.0))
	return pivot


func _add_part(parent: Node3D, mesh: Mesh, material: Material, offset: Vector3) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = offset
	parent.add_child(part)


func _make_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	# Emission stays enabled (black) so a hit flash never triggers a shader recompile.
	material.emission_enabled = true
	material.emission = Color.BLACK
	_materials.append(material)
	return material
