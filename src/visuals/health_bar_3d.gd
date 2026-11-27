class_name HealthBar3D
extends MeshInstance3D
## A health bar floating above its parent GameCharacter, always facing the camera.
## Presentation only.

const SHADER := preload("res://assets/shaders/health_bar.gdshader")

@export var bar_size := Vector2(1.0, 0.13)
## Height above the character's feet (m).
@export var height := 2.5

var _character: GameCharacter
var _material: ShaderMaterial
var _trail := 1.0


func _ready() -> void:
	_character = get_parent() as GameCharacter
	var quad := QuadMesh.new()
	quad.size = bar_size
	mesh = quad
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	position = Vector3.UP * height


func _process(delta: float) -> void:
	if _character == null:
		return
	var ratio := clampf(_character.health / maxf(_character.max_health, 1.0), 0.0, 1.0)
	# The light "trail" shrinks slowly towards the real value, showing the damage just taken.
	_trail = ratio if ratio > _trail else move_toward(_trail, ratio, delta * 0.8)
	_material.set_shader_parameter(&"ratio", ratio)
	_material.set_shader_parameter(&"trail", _trail)
	visible = not _character.is_dead
