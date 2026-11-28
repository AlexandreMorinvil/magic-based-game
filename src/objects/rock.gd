class_name Rock
extends PhysicalObject
## A rock. Most rocks are matter taken from the terrain, pulled out by earth magic or broken off
## when nothing held them up any more. They keep the exact shape, material and mass of what was
## taken (a TerrainPiece) and can settle back into the ground for good. Others are procedural
## stones. Any ability that moves earth can grab a rock, and it hurts what it hits according to
## its momentum.

## Masses (kg) at the two ends of the range earth magic works with: a small chunk, and about the
## heaviest piece of the arena it can lift whole (the platform).
const LIGHT_MASS := 20.0
const HEAVY_MASS := 25000.0

## Average size (m) of its bounding box.
var size := 1.0
## The matter it is made of, when it comes from the terrain (null for procedural stones).
var piece: TerrainPiece

var _mesh_instance: MeshInstance3D
var _collision: CollisionShape3D


func _init() -> void:
	super()
	kind = &"rock"
	material_kind = Surface.EARTH
	# Some chunks of earth (lumps, pieces that broke off) have a rounded underside: damp their
	# spin so they settle instead of rocking for seconds after landing.
	angular_damp = 1.8
	# Rocks are part of the battlefield: they never vanish on their own. When there are too
	# many, World puts the oldest resting one back into the ground.
	rest_lifetime = INF


## Builds the rock from matter taken out of the terrain. Placed at piece.center with no
## rotation, it sits exactly where that matter was. Call before adding it to the tree.
func build_from_piece(source: TerrainPiece) -> void:
	piece = source
	_add_visual(source.mesh, GameMaterials.terrain())
	var shape := ConvexPolygonShape3D.new()
	shape.points = source.hull
	_add_collision(shape)
	mass = maxf(source.mass, 0.5)
	size = (source.dimensions.x + source.dimensions.y + source.dimensions.z) / 3.0


## Builds a procedural stone of the given dimensions (m) and mass (kg, or the engine default).
## Call before adding it to the tree.
func build(dimensions: Vector3, seed_value: int, rock_mass: float = -1.0) -> void:
	var mesh := RockMesh.build(dimensions, seed_value, 0.13)
	_add_visual(mesh, GameMaterials.rock())
	_add_collision(mesh.create_convex_shape(true, false))
	size = (dimensions.x + dimensions.y + dimensions.z) / 3.0
	if rock_mass > 0.0:
		mass = rock_mass


func get_radius() -> float:
	return size * 0.5


func get_volume() -> float:
	return piece.volume if piece != null else super()


## How heavy rock of `mass` kg is on the scale earth magic works with, from 0 (a small chunk) to
## 1 (the heaviest piece it can lift), growing with the logarithm of the mass. Sounds, shakes and
## dust scale with it, so a tonne sounds clearly heavier than 100 kg, and 20 t heavier still.
static func heft_of(mass: float) -> float:
	return clampf(log(maxf(mass, LIGHT_MASS) / LIGHT_MASS) / log(HEAVY_MASS / LIGHT_MASS), 0.0, 1.0)


## Box around the rock in the world, as it is turned now.
func get_world_bounds() -> AABB:
	if _mesh_instance == null or _mesh_instance.mesh == null:
		return AABB(global_position - Vector3.ONE * get_radius(), Vector3.ONE * size)
	return global_transform * _mesh_instance.mesh.get_aabb()


## True if it is terrain matter lying free, which could settle back into the ground.
func can_settle() -> bool:
	return piece != null and holder == null and not is_emerging() and not is_dissolving()


func _add_visual(mesh: Mesh, material: Material) -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = mesh
	_mesh_instance.material_override = material
	add_child(_mesh_instance)
	visual_root = _mesh_instance


func _add_collision(shape: Shape3D) -> void:
	_collision = CollisionShape3D.new()
	_collision.shape = shape
	add_child(_collision)
