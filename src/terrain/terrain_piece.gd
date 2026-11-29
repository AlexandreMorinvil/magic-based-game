@tool
class_name TerrainPiece
extends RefCounted
## Matter taken out of the terrain, pulled out by magic or broken off once nothing held it up.
## It holds the matter's shape (a small VoxelGrid placed where the matter was in the world),
## how much matter it is, and the mesh and collision hull a Rock is built from. A piece can be
## put back into the ground later (VoxelTerrain.deposit()), so matter is never lost. It can also
## be dented, or broken into smaller pieces (Fracture), which keep its matter between them.

## The piece's shape, at the place in the world the matter came from.
var grid: VoxelGrid
## Its centre of mass in the world when it was taken. The mesh and hull are relative to it.
var center := Vector3.ZERO
## Solid volume (m³) and mass (kg) the terrain lost.
var volume := 0.0
var mass := 0.0
## The material most of it is made of.
var main_material := TerrainMaterials.STONE
var mesh: ArrayMesh
## Corners of the convex hull around it all (its outline: used for its shape, and to collide with
## when `parts` is empty).
var hull := PackedVector3Array()
## When one hull would close over a hollow (the cistern), the corners of each of the convex parts
## it collides as instead (see ConvexParts). Empty for a solid lump: almost all matter.
var parts: Array[PackedVector3Array] = []
## Size of the mesh's bounding box (m).
var dimensions := Vector3.ZERO
## Its shape as Fracture.shape_of() measured it (empty until then, and after it changes).
var shape_info: Dictionary = {}

var _mechanics: MatterMechanics


## Builds the mesh and convex collision hull from the grid, and the convex parts if one hull isn't
## enough. False if the grid holds no surface.
func build_mesh() -> bool:
	var arrays := SurfaceNets.build(grid, Vector3i.ZERO, grid.size - Vector3i.ONE, center)
	if arrays.is_empty():
		return false
	mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	dimensions = mesh.get_aabb().size
	# A plain convex hull: asking for a simplified one is far slower.
	var shape := mesh.create_convex_shape(true, false) as ConvexPolygonShape3D
	if shape == null:
		return false
	hull = shape.points
	parts = ConvexParts.split(grid, arrays[Mesh.ARRAY_VERTEX], center)
	return hull.size() >= 4


## The shapes it collides as: its convex parts, or its one hull.
func collision_shapes() -> Array[ConvexPolygonShape3D]:
	var shapes: Array[ConvexPolygonShape3D] = []
	if parts.is_empty():
		var whole := ConvexPolygonShape3D.new()
		whole.points = hull
		shapes.append(whole)
		return shapes
	for corners in parts:
		var part := ConvexPolygonShape3D.new()
		part.points = corners
		shapes.append(part)
	return shapes


## The piece's grid bounds, relative to its centre.
func get_local_bounds() -> AABB:
	var bounds := grid.get_bounds()
	bounds.position -= center
	return bounds


## How the piece stands up to blows (the average of its materials).
func get_mechanics() -> MatterMechanics:
	if _mechanics == null:
		_mechanics = MatterMechanics.of_grid(grid)
	return _mechanics


## Call after changing the grid (a dent): what was measured on it is measured again when needed.
func grid_changed() -> void:
	shape_info = {}
	_mechanics = null


## A piece of `material_id` shaped by `shape` (called with a position, it returns the signed
## distance to the surface, m, positive inside), sampled every `spacing` m inside `bounds`, with
## its centre at `origin_center` (its mesh and hull are built around it). Its mass is what its
## volume of that material weighs, or `piece_mass` (kg) if given. Null if it holds no matter.
## Used for stones that don't come from the terrain, and by the tests.
static func from_shape(shape: Callable, bounds: AABB, spacing: float, material_id: int, piece_mass: float = -1.0, origin_center: Variant = null) -> TerrainPiece:
	var box := bounds.grow(spacing)
	var count := Vector3i((box.size / spacing).ceil()) + Vector3i.ONE
	var shaped := VoxelGrid.new(count, box.position, spacing)
	var total := 0.0
	var weighted := Vector3.ZERO
	var i := 0
	for y in count.y:
		for z in count.z:
			for x in count.x:
				var p := box.position + Vector3(x, y, z) * spacing
				var value := clampf(float(shape.call(p)), -spacing, spacing)
				shaped.density[i] = value
				if value > 0.0:
					shaped.material[i] = material_id
				var share := shaped.solid_fraction(value)
				total += share
				weighted += p * share
				i += 1
	if total <= 0.0:
		return null
	var piece := TerrainPiece.new()
	piece.grid = shaped
	piece.center = origin_center if origin_center is Vector3 else weighted / total
	piece.volume = total * shaped.cell_volume()
	piece.mass = piece_mass if piece_mass > 0.0 else piece.volume * TerrainMaterials.density_of(material_id)
	piece.main_material = material_id
	if not piece.build_mesh():
		return null
	return piece
