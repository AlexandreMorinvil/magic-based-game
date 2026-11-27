class_name TargetMarker
extends Node3D
## Shows where the local player's magic would act: a ring on the ground (warm when valid, red
## when not) sized to the rock being pulled, and a rim highlight on the loose rock that would
## be grabbed or the rock being held. Presentation only.

const VALID_COLOR := Color(1.0, 0.72, 0.3, 0.9)
const INVALID_COLOR := Color(0.95, 0.25, 0.2, 0.85)

## The character whose targeting is shown. Set by Main.
var player: GameCharacter

var _ring: MeshInstance3D
var _ring_material: StandardMaterial3D
var _highlighted: PhysicalObject
var _time := 0.0


func _ready() -> void:
	# Moved every rendered frame: must not be physics-interpolated.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var torus := TorusMesh.new()
	torus.inner_radius = 0.8
	torus.outer_radius = 1.0
	torus.rings = 40
	torus.ring_segments = 4
	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.material_override = _ring_material
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func _process(delta: float) -> void:
	_time += delta
	var preview: Dictionary = {}
	if player != null and player.magic != null and not player.is_dead:
		preview = player.magic.get_target_preview()
	_update_highlight(preview)
	var kind: StringName = preview.get("kind", &"")
	if not preview.has("position") or kind == &"grab" or kind == &"held":
		_ring.visible = false
		return
	var radius: float = preview.get("radius", 0.3) + 0.35
	radius *= 1.0 + 0.06 * sin(_time * 8.0)
	var normal: Vector3 = preview.get("normal", Vector3.UP)
	var tilt := Basis(Quaternion(Vector3.UP, normal.normalized()))
	var at: Vector3 = preview["position"]
	_ring.global_transform = Transform3D(tilt * Basis.from_scale(Vector3(radius, 0.04, radius)), at + normal * 0.04)
	_ring_material.albedo_color = VALID_COLOR if preview.get("valid", false) else INVALID_COLOR
	_ring.visible = true


func _update_highlight(preview: Dictionary) -> void:
	var target: PhysicalObject = null
	var candidate: Variant = preview.get("object")
	if is_instance_valid(candidate):
		target = candidate as PhysicalObject
	if target != _highlighted:
		if is_instance_valid(_highlighted):
			_highlighted.set_highlight(&"")
		_highlighted = target
	if _highlighted != null:
		_highlighted.set_highlight(&"held" if preview.get("kind") == &"held" else &"target")
