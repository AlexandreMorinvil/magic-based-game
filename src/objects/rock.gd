class_name Rock
extends PhysicalObject
## A rock: a procedural low-poly stone whose mass depends on its size. Earth magic pulls rocks
## out of the ground; any ability that moves earth can grab one, and it hurts what it hits
## according to its momentum.

## Average diameter (m) at the current size.
var size := 1.0

var _mesh_instance: MeshInstance3D
var _collision: CollisionShape3D
var _hull := PackedVector3Array()
var _full_size := 1.0


func _init() -> void:
	super()
	kind = &"rock"
	material_kind = Surface.EARTH
	# Rocks are part of the battlefield: they stay a while (World also caps their number).
	rest_lifetime = 90.0


## Builds the mesh and collision for the rock's biggest dimensions (m). Call before adding it
## to the tree; set_size_factor() then scales it down.
func build(dimensions: Vector3, seed_value: int) -> void:
	_full_size = (dimensions.x + dimensions.y + dimensions.z) / 3.0
	var mesh := RockMesh.build(dimensions, seed_value, 0.13)
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = mesh
	_mesh_instance.material_override = GameMaterials.rock()
	add_child(_mesh_instance)
	visual_root = _mesh_instance
	_hull = mesh.create_convex_shape(true, false).points
	_collision = CollisionShape3D.new()
	add_child(_collision)
	set_size_factor(1.0)


## Scales the rock. The body itself is never scaled; its collision shape is rebuilt instead.
func set_size_factor(factor: float) -> void:
	_mesh_instance.scale = Vector3.ONE * factor
	var points := PackedVector3Array()
	points.resize(_hull.size())
	for i in _hull.size():
		points[i] = _hull[i] * factor
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	_collision.shape = shape
	size = _full_size * factor


func get_radius() -> float:
	return size * 0.5


## While emerging only the visual grows; the collision shape is built once, at the end.
func update_emerging(center: Vector3, size_factor: float) -> void:
	global_position = center
	_mesh_instance.scale = Vector3.ONE * size_factor


func finish_emerging(size_factor: float, rock_mass: float) -> void:
	set_size_factor(size_factor)
	mass = rock_mass
	end_emerging()
