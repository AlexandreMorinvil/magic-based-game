class_name ShallowWater
extends RefCounted
## The parts shared by water simulated as a small height field of its own (a wave running over the
## ground, WaterWave; the water held in a rock, TankWater): the depth of water per cell of a grid,
## velocities on the faces between cells. Each step, the owner first changes the velocities (each
## its own way: gravity on the surface's slope, drag, a bender's drive), then limit_outflow() and
## transfer() move the water between cells, never more out of a cell than it holds.
##
## Cells are stored row after row: cell (i, j) is j * length + i. The faces along a row (u) are
## j * (length + 1) + i, between cells i - 1 and i; the faces across (w) are j * length + i,
## between cells j - 1 and j of column i.

## The grid meshes height fields are drawn with, one per size (length, width): a vertex per cell,
## at (i, 0, j) in cells.
static var _grids: Dictionary[Vector2i, ArrayMesh] = {}


## For each cell from `lo` to `hi` (corners, inclusive), the share of its outflow it can give this
## step (`scale`): all of it, unless that is more than it holds. `k` is the step's length over the
## cell size (s/m); cells no deeper than `dry` (m) give all theirs.
static func limit_outflow(h: PackedFloat32Array, u: PackedFloat32Array, w: PackedFloat32Array, scale: PackedFloat32Array, length: int, lo: Vector2i, hi: Vector2i, k: float, dry: float) -> void:
	var row_faces := length + 1
	for j in range(lo.y, hi.y + 1):
		var row := j * length
		var faces := j * row_faces
		for i in range(lo.x, hi.x + 1):
			var c := row + i
			var depth := h[c]
			if depth <= dry:
				scale[c] = 1.0
				continue
			var out := (maxf(u[faces + i + 1], 0.0) - minf(u[faces + i], 0.0) + maxf(w[c + length], 0.0) - minf(w[c], 0.0)) * depth * k
			scale[c] = depth / out if out > depth else 1.0


## Moves the water between the cells from `lo` to `hi` across the faces between them (upwind: each
## face carries the water of the cell it runs out of, at the share limit_outflow() found).
static func transfer(h: PackedFloat32Array, u: PackedFloat32Array, w: PackedFloat32Array, scale: PackedFloat32Array, length: int, lo: Vector2i, hi: Vector2i, k: float) -> void:
	var row_faces := length + 1
	var old := h.duplicate()
	for j in range(lo.y, hi.y + 1):
		var row := j * length
		var faces := j * row_faces
		for i in range(maxi(lo.x, 0) + 1, hi.x + 1):
			var flow := u[faces + i]
			if flow == 0.0:
				continue
			var a := row + i - 1
			var moved := flow * k * (old[a] * scale[a] if flow > 0.0 else old[a + 1] * scale[a + 1])
			h[a] -= moved
			h[a + 1] += moved
	for j in range(maxi(lo.y, 0) + 1, hi.y + 1):
		var row := j * length
		for i in range(lo.x, hi.x + 1):
			var b := row + i
			var flow := w[b]
			if flow == 0.0:
				continue
			var a := b - length
			var moved := flow * k * (old[a] * scale[a] if flow > 0.0 else old[b] * scale[b])
			h[a] -= moved
			h[b] += moved


## The grid mesh for a height field `length` × `width` cells: a vertex per cell at (i, 0, j),
## triangles clockwise seen from above (Godot's front faces). Its shader moves the vertices.
static func grid_mesh(length: int, width: int) -> ArrayMesh:
	var key := Vector2i(length, width)
	if _grids.has(key):
		return _grids[key]
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	vertices.resize(length * width)
	normals.resize(length * width)
	normals.fill(Vector3.UP)
	for j in width:
		for i in length:
			vertices[j * length + i] = Vector3(i, 0.0, j)
	var indices := PackedInt32Array()
	for j in width - 1:
		for i in length - 1:
			var a := j * length + i
			indices.append_array([a, a + 1, a + length, a + 1, a + length + 1, a + length])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_grids[key] = mesh
	return mesh
