@tool
class_name CharacterVisual
extends Node3D
## Placeholder body made of primitive shapes, with simple procedural animation: walk cycle,
## lean, jump pose, landing squash, hit flash and recoil, and a fall when defeated.
##
## Presentation only: it reads its parent GameCharacter and never changes it. Transforms are
## updated in _physics_process so physics interpolation keeps them smooth at any frame rate.
## It also builds in the editor (@tool) so characters are visible while editing scenes.

## Distance covered by one full walk cycle (two steps), in metres.
const STRIDE_LENGTH := 1.7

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
var _lean := 0.0
var _squash := 0.0
var _squash_velocity := 0.0
var _recoil := Vector3.ZERO
var _flash := 0.0
var _applied_flash := 0.0
var _defeat := 0.0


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


func _physics_process(delta: float) -> void:
	if _character == null:
		return
	var speed := _character.get_horizontal_speed()
	var on_floor := _character.is_on_floor()
	var moving := on_floor and speed > 0.3
	var run_amount := clampf(inverse_lerp(_character.walk_speed, _character.run_speed, speed), 0.0, 1.0)

	# Walk cycle: the phase advances with the distance travelled, so feet don't slide.
	var swing := 0.0
	if moving:
		_walk_phase = fmod(_walk_phase + speed * delta * TAU / STRIDE_LENGTH, TAU)
		swing = lerpf(0.45, 0.8, run_amount) * clampf(speed / _character.walk_speed, 0.0, 1.0)
	var stride := sin(_walk_phase) * swing

	var left_leg := stride
	var right_leg := -stride
	var left_arm := -stride * 0.9
	var right_arm := stride * 0.9
	var arm_spread := 0.1
	if not on_floor:
		left_leg = 0.55
		right_leg = -0.3
		left_arm = 0.4
		right_arm = 0.4
		arm_spread = 0.45
	if _character.is_staggered():
		left_arm = 1.3
		right_arm = 1.1
		arm_spread = 0.8

	var limb_blend := 1.0 - exp(-18.0 * delta)
	_left_leg.rotation.x = lerpf(_left_leg.rotation.x, left_leg, limb_blend)
	_right_leg.rotation.x = lerpf(_right_leg.rotation.x, right_leg, limb_blend)
	_left_arm.rotation.x = lerpf(_left_arm.rotation.x, left_arm, limb_blend)
	_right_arm.rotation.x = lerpf(_right_arm.rotation.x, right_arm, limb_blend)
	_left_arm.rotation.z = lerpf(_left_arm.rotation.z, -arm_spread, limb_blend)
	_right_arm.rotation.z = lerpf(_right_arm.rotation.z, arm_spread, limb_blend)

	# Body: lean into runs, squash and stretch, recoil from hits, fall over when defeated.
	var lean_target := run_amount * 0.2 if moving else 0.0
	_lean = lerpf(_lean, lean_target, 1.0 - exp(-10.0 * delta))
	_squash_velocity += (-_squash * 320.0 - _squash_velocity * 18.0) * delta
	_squash += _squash_velocity * delta
	_recoil = _recoil.lerp(Vector3.ZERO, 1.0 - exp(-6.0 * delta))
	var defeat_target := 1.0 if _character.is_dead else 0.0
	_defeat = move_toward(_defeat, defeat_target, delta * 3.0)

	_body.rotation = Vector3(-_lean + _recoil.x - _defeat * 1.45, _character.facing_yaw, _recoil.z)
	_body.position.y = absf(sin(_walk_phase)) * 0.06 * swing
	var squash := clampf(_squash, -0.35, 0.35)
	_body.scale = Vector3(1.0 - squash * 0.5, 1.0 + squash, 1.0 - squash * 0.5)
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


func _on_respawned() -> void:
	_squash = 0.0
	_squash_velocity = 0.0
	_recoil = Vector3.ZERO
	_flash = 0.0
	_defeat = 0.0
	_lean = 0.0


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
