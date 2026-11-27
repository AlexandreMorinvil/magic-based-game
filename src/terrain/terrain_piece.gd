@tool
class_name TerrainPiece
extends RefCounted
## Matter taken out of the terrain, pulled out by magic or broken off once nothing held it up.
## It holds the matter's shape (a small VoxelGrid placed where the matter was in the world),
## how much matter it is, and the mesh and collision hull a Rock is built from. A piece can be
## put back into the ground later (VoxelTerrain.deposit()), so matter is never lost.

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
var hull := PackedVector3Array()
## Size of the mesh's bounding box (m).
var dimensions := Vector3.ZERO


## Builds the mesh and convex collision hull from the grid. False if the grid holds no surface.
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
	return hull.size() >= 4


## The piece's grid bounds, relative to its centre.
func get_local_bounds() -> AABB:
	var bounds := grid.get_bounds()
	bounds.position -= center
	return bounds
