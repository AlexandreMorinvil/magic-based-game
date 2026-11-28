@tool
class_name TerrainOutcrop
extends RefCounted
## A piece of the terrain that sticks out of it and could be cut free whole: a column, a step, a
## cover wall, a boulder half sunk in the ground, the crown of a cliff block rising above its
## neighbours. Found by VoxelTerrain.find_outcrop(), cut free by VoxelTerrain.sever().
##
## It is the matter above a level cut (the "neck", where the piece widens into the ground or
## merges with something much bigger). It describes the terrain as it was when it was found:
## once the terrain changes (`version` no longer matches), it must be looked up again.

## Grid points that make up the piece (sorted, for has_point()).
var points := PackedInt32Array()
## Every grid point above where it meets the ground (sorted): the piece when it is cut there, and
## what a higher cut takes its part from.
var whole := PackedInt32Array()
## Terrain version it was found at (VoxelTerrain.version).
var version := -1
## The grid point under the aimed spot that it was found from.
var start := -1
## Lowest grid layer of the piece: the cut lies half a spacing below it.
var cut_layer := 0
## Lowest cut layer it can have (where it meets the ground) and highest one that still leaves a
## piece worth taking: the cut can be raised between the two.
var base_layer := 0
var top_cut_layer := 0
## World height of the cut, and of the piece's highest point (m).
var cut_height := 0.0
var top_height := 0.0
## Solid volume (m³) and mass (kg) of the piece, and its main material.
var volume := 0.0
var mass := 0.0
var main_material := TerrainMaterials.STONE
## World box around the piece, and its centre of mass.
var bounds := AABB()
var center := Vector3.ZERO
## Size of the cut face's box (m, across x and z): how wide it is where it is cut.
var footprint := Vector2.ZERO
## Mesh of the piece in world coordinates, for markers (built on demand by the terrain).
var preview_mesh: ArrayMesh


func has_point(index: int) -> bool:
	var at := points.bsearch(index)
	return index >= 0 and at < points.size() and points[at] == index


## True if the grid point is part of the outcrop, whatever height it is cut at.
func whole_has_point(index: int) -> bool:
	var at := whole.bsearch(index)
	return index >= 0 and at < whole.size() and whole[at] == index


## True if `other` is the same piece of terrain cut at the same height.
func same_as(other: TerrainOutcrop) -> bool:
	return other != null and other.version == version and other.cut_layer == cut_layer and other.points.size() == points.size() \
		and (points.is_empty() or other.points[0] == points[0])
