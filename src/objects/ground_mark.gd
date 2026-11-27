class_name GroundMark
extends Node3D
## The scar left where a rock was pulled out of the ground: a dark, irregular hollow with a rim
## of broken earth. Visual only. It stays until the arena is reset (World keeps the newest ones).

const KIND := &"mark"
const SEGMENTS := 14
const HOLE_COLOR := Color(0.17, 0.13, 0.10)
const WALL_COLOR := Color(0.33, 0.26, 0.20)
const LIP_COLOR := Color(0.55, 0.46, 0.36)

var _radius := 0.5
var _normal := Vector3.UP
var _seed := 0


## Call before adding it to the tree.
func setup(radius: float, surface_normal: Vector3, seed_value: int) -> void:
	_radius = radius
	_normal = surface_normal.normalized()
	_seed = seed_value


func _ready() -> void:
	if not _normal.is_equal_approx(Vector3.UP):
		basis = Basis(Quaternion(Vector3.UP, _normal))
	var instance := MeshInstance3D.new()
	instance.mesh = _build_mesh()
	instance.material_override = GameMaterials.ground_mark()
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


func _build_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	var lip_height := clampf(_radius / 0.5, 0.6, 1.6)
	var inner: Array[Vector3] = []
	var crest: Array[Vector3] = []
	var outer: Array[Vector3] = []
	for i in SEGMENTS:
		var angle := TAU * float(i) / float(SEGMENTS)
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var reach := _radius * rng.randf_range(0.8, 1.1)
		inner.append(direction * reach * 0.75 + Vector3.UP * 0.02)
		crest.append(direction * reach * rng.randf_range(1.0, 1.12) + Vector3.UP * rng.randf_range(0.05, 0.1) * lip_height)
		outer.append(direction * reach * rng.randf_range(1.35, 1.55) + Vector3.UP * 0.012)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bottom := Vector3.UP * 0.015
	for i in SEGMENTS:
		var j := (i + 1) % SEGMENTS
		_add_triangle(tool, bottom, inner[i], inner[j], HOLE_COLOR)
		_add_triangle(tool, inner[i], crest[i], crest[j], WALL_COLOR)
		_add_triangle(tool, inner[i], crest[j], inner[j], WALL_COLOR)
		_add_triangle(tool, crest[i], outer[i], outer[j], LIP_COLOR)
		_add_triangle(tool, crest[i], outer[j], crest[j], LIP_COLOR)
	return tool.commit()


## Adds a flat-shaded triangle facing upwards (Godot front faces are clockwise).
func _add_triangle(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (c - a).cross(b - a)
	if normal.y < 0.0:
		var swap := b
		b = c
		c = swap
		normal = -normal
	tool.set_color(color)
	tool.set_normal(normal.normalized())
	tool.add_vertex(a)
	tool.add_vertex(b)
	tool.add_vertex(c)
