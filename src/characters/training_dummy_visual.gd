@tool
class_name TrainingDummyVisual
extends Node3D
## Placeholder training dummy: a straw-stuffed figure on a post and a heavy base, with a painted
## target on its chest. It wobbles when hit, hops when it returns to its post, sags under a heavy
## weight, collapses when defeated (squashed flat when crushed) and pops back up when it respawns. Presentation only: it reads its parent
## GameCharacter and never changes it.

@export var burlap_color := Color(0.74, 0.62, 0.42)
@export var wood_color := Color(0.42, 0.29, 0.18)
@export var stone_color := Color(0.42, 0.40, 0.38)
@export var target_color := Color(0.80, 0.16, 0.12)
@export var straw_color := Color(0.90, 0.78, 0.36)

var _character: GameCharacter
var _body: Node3D
var _materials: Array[StandardMaterial3D] = []
var _tilt := Vector2.ZERO
var _tilt_velocity := Vector2.ZERO
var _hop_phase := 0.0
var _flash := 0.0
var _applied_flash := 0.0
var _defeat := 0.0
## How flat it is pressed (0..1): crushed under a weight.
var _flat := 0.0
var _pop := 0.0
var _pop_velocity := 0.0


func _ready() -> void:
	_build()
	if Engine.is_editor_hint():
		return
	_character = get_parent() as GameCharacter
	if _character != null:
		_character.damaged.connect(_on_damaged)
		_character.respawned.connect(_on_respawned)


func _physics_process(delta: float) -> void:
	if _character == null:
		return
	# Wobble: a lightly damped spring on the body's tilt.
	_tilt_velocity += (-_tilt * 110.0 - _tilt_velocity * 4.5) * delta
	_tilt += _tilt_velocity * delta
	# Hop while moving back to its post.
	var speed := _character.get_horizontal_speed()
	var hop := 0.0
	if _character.is_on_floor() and speed > 0.3 and not _character.is_staggered():
		_hop_phase = fmod(_hop_phase + delta * 9.0, TAU)
		hop = absf(sin(_hop_phase)) * 0.14
	# Collapse when defeated, pop back up when respawned.
	var crushed := _character.is_crushed()
	_defeat = move_toward(_defeat, 1.0 if _character.is_dead and not crushed else 0.0, delta * 3.0)
	_flat = move_toward(_flat, 1.0 if crushed else 0.0, delta * 12.0)
	_pop_velocity += (-_pop * 260.0 - _pop_velocity * 14.0) * delta
	_pop += _pop_velocity * delta

	_body.rotation = Vector3(clampf(_tilt.x, -0.9, 0.9) - _defeat * 1.35, _character.facing_yaw, clampf(_tilt.y, -0.9, 0.9))
	_body.position = Vector3(0.0, hop - _defeat * 0.25, 0.0)
	var size := maxf(1.0 + _pop, 0.05)
	# As tall as the body a weight presses down (see GameCharacter), and flatter still once crushed.
	var tall := _character.get_height_share() * (1.0 - _flat * 0.7)
	var spread := 1.0 + (1.0 - tall) * 0.6
	_body.scale = Vector3(spread, tall, spread) * size

	_flash = maxf(_flash - delta * 4.0, 0.0)
	if not is_equal_approx(_flash, _applied_flash):
		_applied_flash = _flash
		for material in _materials:
			material.emission = Color(1.0, 0.3, 0.2) * _flash


func _on_damaged(hit: Hit) -> void:
	_flash = 1.0
	# Push the top of the body away from the hit; stronger hits wobble more.
	var local_push := Basis(Vector3.UP, _character.facing_yaw).inverse() * hit.impulse
	var strength := clampf(hit.impulse.length() / _character.mass * 0.35, 0.4, 3.5)
	var direction := Vector2(local_push.z, -local_push.x).normalized()
	_tilt_velocity += direction * strength


func _on_respawned() -> void:
	_tilt = Vector2.ZERO
	_tilt_velocity = Vector2.ZERO
	_flash = 0.0
	_defeat = 0.0
	_flat = 0.0
	_pop = -0.7
	_pop_velocity = 0.0


func _build() -> void:
	var burlap := _material(burlap_color)
	var wood := _material(wood_color)
	var stone := _material(stone_color)
	var paint := _material(target_color)
	var white := _material(Color(0.92, 0.88, 0.8))
	var straw := _material(straw_color)

	# The heavy base stays put; everything else wobbles on top of it.
	var base := CylinderMesh.new()
	base.top_radius = 0.42
	base.bottom_radius = 0.5
	base.height = 0.24
	base.radial_segments = 12
	_add_part(self, base, stone, Vector3(0.0, 0.12, 0.0))

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	var post := CylinderMesh.new()
	post.top_radius = 0.06
	post.bottom_radius = 0.07
	post.height = 0.75
	post.radial_segments = 8
	_add_part(_body, post, wood, Vector3(0.0, 0.6, 0.0))

	var sack := CapsuleMesh.new()
	sack.radius = 0.33
	sack.height = 1.0
	sack.radial_segments = 12
	sack.rings = 3
	_add_part(_body, sack, burlap, Vector3(0.0, 1.32, 0.0))

	# Painted target on the chest (rings facing -Z, the front).
	var rings := [[0.25, paint], [0.17, white], [0.09, paint]]
	for i in rings.size():
		var disc := CylinderMesh.new()
		disc.top_radius = rings[i][0]
		disc.bottom_radius = rings[i][0]
		disc.height = 0.02
		disc.radial_segments = 16
		var ring := _add_part(_body, disc, rings[i][1], Vector3(0.0, 1.33, -0.345 - 0.006 * i))
		ring.rotation.x = PI / 2.0

	var head := SphereMesh.new()
	head.radius = 0.2
	head.height = 0.4
	head.radial_segments = 12
	head.rings = 6
	_add_part(_body, head, burlap, Vector3(0.0, 1.98, 0.0))
	for side in [-1.0, 1.0]:
		var eye := SphereMesh.new()
		eye.radius = 0.03
		eye.height = 0.06
		eye.radial_segments = 6
		eye.rings = 3
		_add_part(_body, eye, wood, Vector3(0.07 * side, 2.02, -0.18))

	var bar := BoxMesh.new()
	bar.size = Vector3(1.25, 0.09, 0.09)
	_add_part(_body, bar, wood, Vector3(0.0, 1.62, 0.0))
	for side in [-1.0, 1.0]:
		var tuft := CylinderMesh.new()
		tuft.top_radius = 0.09
		tuft.bottom_radius = 0.04
		tuft.height = 0.2
		tuft.radial_segments = 6
		var part := _add_part(_body, tuft, straw, Vector3(0.68 * side, 1.62, 0.0))
		part.rotation.z = -PI / 2.0 * side


func _add_part(parent: Node3D, mesh: Mesh, material: Material, offset: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = offset
	parent.add_child(part)
	return part


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	# Emission stays enabled (black) so a hit flash never triggers a shader recompile.
	material.emission_enabled = true
	material.emission = Color.BLACK
	_materials.append(material)
	return material
