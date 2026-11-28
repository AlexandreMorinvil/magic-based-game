class_name TargetMarker
extends Node3D
## Shows where the local player's magic would act: an outline on the ground (warm when valid,
## red when not) sized to the rock being pulled, square for a block and round for a lump, and a
## rim highlight on the loose rock that would be grabbed or the rock being held.
## On a rock sticking out of the ground that can be taken whole (an outcrop), its edges are
## outlined faintly while aiming; while it is being cut free, they light up fully, with a bright
## line where it will be cut and a glow climbing from there to its top as the charge fills.
## Presentation only.

const VALID_COLOR := Color(1.0, 0.72, 0.3, 0.9)
const INVALID_COLOR := Color(0.95, 0.25, 0.2, 0.85)
## Gap (m) between a block's edge and its square outline.
const SQUARE_MARGIN := 0.12
const OUTCROP_GLOW_SHADER := preload("res://assets/shaders/outcrop_glow.gdshader")
const OUTCROP_OUTLINE_SHADER := preload("res://assets/shaders/outcrop_outline.gdshader")

## The character whose targeting is shown. Set by Main.
var player: GameCharacter

var _ring: MeshInstance3D
var _square: Node3D
var _bars: Array[MeshInstance3D] = []
var _material: StandardMaterial3D
var _highlighted: PhysicalObject
var _time := 0.0
var _outcrop_view: MeshInstance3D
var _outcrop_glow: ShaderMaterial
var _outcrop_line: ShaderMaterial
var _shown_outcrop: TerrainOutcrop


func _ready() -> void:
	# Moved every rendered frame: must not be physics-interpolated.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var torus := TorusMesh.new()
	torus.inner_radius = 0.8
	torus.outer_radius = 1.0
	torus.rings = 40
	torus.ring_segments = 4
	_ring = _add_outline_part(torus, self)
	_square = Node3D.new()
	_square.visible = false
	add_child(_square)
	var bar := BoxMesh.new()
	for i in 4:
		_bars.append(_add_outline_part(bar, _square))
		_bars[i].visible = true
	_outcrop_line = ShaderMaterial.new()
	_outcrop_line.shader = OUTCROP_OUTLINE_SHADER
	_outcrop_glow = ShaderMaterial.new()
	_outcrop_glow.shader = OUTCROP_GLOW_SHADER
	_outcrop_glow.next_pass = _outcrop_line
	_outcrop_view = MeshInstance3D.new()
	_outcrop_view.material_override = _outcrop_glow
	_outcrop_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_outcrop_view.visible = false
	add_child(_outcrop_view)


func _process(delta: float) -> void:
	_time += delta
	var preview: Dictionary = {}
	if player != null and player.magic != null and not player.is_dead:
		preview = player.magic.get_target_preview()
	_update_highlight(preview)
	_update_outcrop(preview)
	var kind: StringName = preview.get("kind", &"")
	if not preview.has("position") or kind == &"grab" or kind == &"held" or kind == &"sever":
		_ring.visible = false
		_square.visible = false
		return
	var pulse := 1.0 + 0.06 * sin(_time * 8.0)
	var normal: Vector3 = preview.get("normal", Vector3.UP)
	normal = normal.normalized()
	var at: Vector3 = preview["position"]
	_material.albedo_color = VALID_COLOR if preview.get("valid", false) else INVALID_COLOR
	var square: bool = preview.get("outline", &"circle") == &"square"
	_ring.visible = not square
	_square.visible = square
	if square:
		_place_square(preview, at, normal, pulse)
	else:
		var radius: float = (preview.get("radius", 0.3) + 0.35) * pulse
		var tilt := Basis(Quaternion(Vector3.UP, normal))
		_ring.global_transform = Transform3D(tilt * Basis.from_scale(Vector3(radius, 0.04, radius)), at + normal * 0.04)


## Four bars around the block's opening, lined up with its sides.
func _place_square(preview: Dictionary, at: Vector3, normal: Vector3, pulse: float) -> void:
	var radius: float = preview.get("radius", 0.3)
	var half: Vector2 = preview.get("half_size", Vector2.ONE * radius)
	var width := 0.06 + 0.1 * radius
	half = (half + Vector2.ONE * (SQUARE_MARGIN + width * 0.5)) * pulse
	var frame: Basis = preview.get("basis", Basis(Quaternion(Vector3.UP, normal)))
	_square.global_transform = Transform3D(frame.orthonormalized(), at + normal * 0.04)
	var across := Vector3(half.x * 2.0 + width, 0.03, width)
	var along := Vector3(width, 0.03, half.y * 2.0 + width)
	_bars[0].transform = Transform3D(Basis.from_scale(across), Vector3(0.0, 0.0, half.y))
	_bars[1].transform = Transform3D(Basis.from_scale(across), Vector3(0.0, 0.0, -half.y))
	_bars[2].transform = Transform3D(Basis.from_scale(along), Vector3(half.x, 0.0, 0.0))
	_bars[3].transform = Transform3D(Basis.from_scale(along), Vector3(-half.x, 0.0, 0.0))


func _add_outline_part(mesh: Mesh, parent: Node3D) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = _material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.visible = false
	parent.add_child(part)
	return part


## Outlines the outcrop in the preview, if any: faintly while it is only aimed at (the chunk a
## click would tear out is what the square shows), fully while it is being cut free.
func _update_outcrop(preview: Dictionary) -> void:
	var outcrop := preview.get("outcrop") as TerrainOutcrop
	var terrain := player.world.terrain if player != null and player.world != null else null
	if outcrop == null or terrain == null:
		_outcrop_view.visible = false
		_shown_outcrop = null
		return
	if outcrop != _shown_outcrop:
		_shown_outcrop = outcrop
		_outcrop_view.mesh = terrain.outcrop_mesh(outcrop)
		for material: ShaderMaterial in [_outcrop_glow, _outcrop_line]:
			material.set_shader_parameter(&"center", outcrop.center)
		_outcrop_glow.set_shader_parameter(&"cut_height", outcrop.cut_height)
		_outcrop_glow.set_shader_parameter(&"top_height", outcrop.top_height)
	if _outcrop_view.mesh == null:
		_outcrop_view.visible = false
		return
	_outcrop_view.visible = true
	_outcrop_view.global_transform = Transform3D.IDENTITY
	var cutting: bool = preview.get("kind") == &"sever"
	var valid: bool = preview.get("valid", false) if cutting else preview.get("outcrop_valid", false)
	var color := VALID_COLOR if valid else INVALID_COLOR
	var charge: float = preview.get("charge", 0.0) if cutting else -1.0
	var pulse := 0.85 + 0.15 * sin(_time * 6.0)
	_outcrop_line.set_shader_parameter(&"line_color", Color(color, (0.95 if cutting else 0.55) * pulse))
	_outcrop_glow.set_shader_parameter(&"glow_color", Color(color.r, color.g, color.b))
	_outcrop_glow.set_shader_parameter(&"strength", 0.75 if cutting else 0.2)
	_outcrop_glow.set_shader_parameter(&"charge", charge)
	var tremble := 0.004 + 0.014 * charge if cutting else 0.0
	_outcrop_glow.set_shader_parameter(&"tremble", tremble)
	_outcrop_line.set_shader_parameter(&"tremble", tremble)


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
