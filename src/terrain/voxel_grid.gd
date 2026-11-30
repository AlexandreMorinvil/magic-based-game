@tool
class_name VoxelGrid
extends RefCounted
## A regular 3D grid of points. Each point holds how solid it is (`density`) and what it is
## made of (`material`, a TerrainMaterials id).
##
## Density is the signed distance (m) from the point to the nearest surface: positive inside
## matter, negative in the air. The surface is where it crosses zero, so it can lie anywhere
## between two points instead of on block boundaries. The terrain clamps it to plus or minus
## one spacing; only values near the surface matter.
##
## Each point stands for the cube of space around it (one spacing wide). solid_fraction()
## turns its density into how much of that cube is filled, which is how volumes and masses are
## measured, so that what is taken out of the ground and what is left always add up.
##
## Points are stored with x varying fastest, then z, then y.

## What sample() returns outside the grid.
const OUTSIDE := -1.0e6

var size := Vector3i.ONE
## Position of point (0, 0, 0).
var origin := Vector3.ZERO
## Distance between neighbouring points (m).
var spacing := 0.5
var density := PackedFloat32Array()
var material := PackedByteArray()


func _init(point_count: Vector3i = Vector3i.ONE, grid_origin: Vector3 = Vector3.ZERO, grid_spacing: float = 0.5) -> void:
	size = point_count
	origin = grid_origin
	spacing = grid_spacing
	var count := size.x * size.y * size.z
	density.resize(count)
	density.fill(-grid_spacing)
	material.resize(count)
	material.fill(TerrainMaterials.AIR)


func point_count() -> int:
	return size.x * size.y * size.z


func index(x: int, y: int, z: int) -> int:
	return (y * size.z + z) * size.x + x


## Grid coordinates of a point index.
func coords(i: int) -> Vector3i:
	var layer := size.x * size.z
	var y := i / layer
	var rest := i - y * layer
	var z := rest / size.x
	return Vector3i(rest - z * size.x, y, z)


func point_position(x: int, y: int, z: int) -> Vector3:
	return origin + Vector3(x, y, z) * spacing


func position_of(i: int) -> Vector3:
	var c := coords(i)
	return origin + Vector3(c) * spacing


## Volume (m³) each point stands for.
func cell_volume() -> float:
	return spacing * spacing * spacing


## Share (0..1) of a point's cube that is filled, for a density value.
func solid_fraction(value: float) -> float:
	return clampf(value / spacing * 0.5 + 0.5, 0.0, 1.0)


## World bounds of the grid.
func get_bounds() -> AABB:
	return AABB(origin, Vector3(size - Vector3i.ONE) * spacing)


## The points inside `box`, as [first, last] grid coordinates (both inclusive, clamped to the
## grid). `last` is below `first` on some axis when the box misses the grid.
func point_range(box: AABB) -> Array[Vector3i]:
	var first := Vector3i(((box.position - origin) / spacing).ceil())
	var last := Vector3i(((box.end - origin) / spacing).floor())
	return [first.max(Vector3i.ZERO), last.min(size - Vector3i.ONE)]


## Density at any position, interpolated between the 8 surrounding points. Outside the grid
## it is OUTSIDE: empty, and emptier than any stored value (callers clamp it to their range).
func sample(at: Vector3) -> float:
	var g := (at - origin) / spacing
	var x0 := floori(g.x)
	var y0 := floori(g.y)
	var z0 := floori(g.z)
	if x0 < 0 or y0 < 0 or z0 < 0 or x0 >= size.x - 1 or y0 >= size.y - 1 or z0 >= size.z - 1:
		return OUTSIDE
	var fx := g.x - x0
	var fy := g.y - y0
	var fz := g.z - z0
	var sy := size.x * size.z
	var i := (y0 * size.z + z0) * size.x + x0
	var c00 := lerpf(density[i], density[i + 1], fx)
	var c01 := lerpf(density[i + size.x], density[i + size.x + 1], fx)
	var c10 := lerpf(density[i + sy], density[i + sy + 1], fx)
	var c11 := lerpf(density[i + sy + size.x], density[i + sy + size.x + 1], fx)
	return lerpf(lerpf(c00, c01, fz), lerpf(c10, c11, fz), fy)


## Material at any position: that of the most solid of the 8 surrounding points, or AIR when
## none of them is solid.
func material_at(at: Vector3) -> int:
	var g := (at - origin) / spacing
	var x0 := floori(g.x)
	var y0 := floori(g.y)
	var z0 := floori(g.z)
	var best := 0.0
	var found := TerrainMaterials.AIR
	for dy in 2:
		for dz in 2:
			for dx in 2:
				var x := x0 + dx
				var y := y0 + dy
				var z := z0 + dz
				if x < 0 or y < 0 or z < 0 or x >= size.x or y >= size.y or z >= size.z:
					continue
				var i := (y * size.z + z) * size.x + x
				if density[i] > best:
					best = density[i]
					found = material[i]
	return found


## Grows the grid by `low` points before its first one and `high` points after its last one on
## each axis. The new points are empty (air); the old ones keep their positions.
func expand(low: Vector3i, high: Vector3i) -> void:
	low = low.max(Vector3i.ZERO)
	high = high.max(Vector3i.ZERO)
	if low == Vector3i.ZERO and high == Vector3i.ZERO:
		return
	var grown := size + low + high
	var air_row := PackedFloat32Array()
	air_row.resize(grown.x)
	air_row.fill(-spacing)
	var air_kinds := PackedByteArray()
	air_kinds.resize(grown.x)
	air_kinds.fill(TerrainMaterials.AIR)
	var before := air_row.slice(0, low.x)
	var after := air_row.slice(0, high.x)
	var before_kinds := air_kinds.slice(0, low.x)
	var after_kinds := air_kinds.slice(0, high.x)
	var new_density := PackedFloat32Array()
	var new_material := PackedByteArray()
	for y in grown.y:
		for z in grown.z:
			var oy := y - low.y
			var oz := z - low.z
			if oy < 0 or oz < 0 or oy >= size.y or oz >= size.z:
				new_density.append_array(air_row)
				new_material.append_array(air_kinds)
				continue
			var row := (oy * size.z + oz) * size.x
			new_density.append_array(before)
			new_density.append_array(density.slice(row, row + size.x))
			new_density.append_array(after)
			new_material.append_array(before_kinds)
			new_material.append_array(material.slice(row, row + size.x))
			new_material.append_array(after_kinds)
	density = new_density
	material = new_material
	origin -= Vector3(low) * spacing
	size = grown


## Keeps only the points from `first` to `last` (grid coordinates, both inclusive).
func crop(first: Vector3i, last: Vector3i) -> void:
	first = first.max(Vector3i.ZERO)
	last = last.min(size - Vector3i.ONE)
	if first == Vector3i.ZERO and last == size - Vector3i.ONE:
		return
	var kept := last - first + Vector3i.ONE
	var new_density := PackedFloat32Array()
	var new_material := PackedByteArray()
	for y in range(first.y, last.y + 1):
		for z in range(first.z, last.z + 1):
			var row := (y * size.z + z) * size.x
			new_density.append_array(density.slice(row + first.x, row + last.x + 1))
			new_material.append_array(material.slice(row + first.x, row + last.x + 1))
	density = new_density
	material = new_material
	origin += Vector3(first) * spacing
	size = kept


## True if any point of the layer `at` across `axis` (0 = x, 1 = y, 2 = z) is solid.
func layer_has_matter(axis: int, at: int) -> bool:
	if at < 0 or at >= size[axis]:
		return false
	var lo := Vector3i.ZERO
	var hi := size - Vector3i.ONE
	lo[axis] = at
	hi[axis] = at
	for y in range(lo.y, hi.y + 1):
		for z in range(lo.z, hi.z + 1):
			var row := (y * size.z + z) * size.x
			for x in range(lo.x, hi.x + 1):
				if density[row + x] > 0.0:
					return true
	return false


## Adds a shape (union): every point inside `bounds` takes the shape's density where it is more
## solid than what is already there, and then also its material. `shape` is called with a world
## position and returns the signed distance (m), positive inside.
func stamp(bounds: AABB, shape: Callable, material_id: int) -> void:
	var span := point_range(bounds)
	var first: Vector3i = span[0]
	var last: Vector3i = span[1]
	for y in range(first.y, last.y + 1):
		for z in range(first.z, last.z + 1):
			var row := (y * size.z + z) * size.x
			for x in range(first.x, last.x + 1):
				var value := clampf(float(shape.call(origin + Vector3(x, y, z) * spacing)), -spacing, spacing)
				if value > density[row + x]:
					density[row + x] = value
					material[row + x] = material_id
