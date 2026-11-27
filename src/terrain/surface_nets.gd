@tool
class_name SurfaceNets
extends RefCounted
## Turns a VoxelGrid into a triangle mesh with the "surface nets" method: one vertex in every
## grid cell the surface passes through (the average of where the surface crosses the cell's
## edges), and one quad around every grid edge the surface crosses. The shape is smooth, not
## blocky, and the faces are flat-shaded to match the game's low-poly stone.
##
## Each face is coloured by the material on its solid side. UV and UV2 hold the offset that
## turns a vertex's position into the world position it had when it was built (the terrain
## shader adds them), so surface patterns (stone grain, floor markings) stay attached to matter
## that is later pulled out and moved around.

## Per row of points (along x), whether it is all solid, all empty or mixed.
const _EMPTY := 0
const _SOLID := 1
const _MIXED := 2
## Words stored per quad while collecting: its last cell, then its facing and material.
const _QUAD_WORDS := 2
const _FACINGS: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]


## Builds the surface of the cells from `cell_min` (inclusive) to `cell_max` (exclusive).
## Adjacent ranges produce matching seams. Vertex positions are grid positions minus `offset`.
## Returns arrays for ArrayMesh.add_surface_from_arrays(), or an empty Array if there is no
## surface in the range.
static func build(grid: VoxelGrid, cell_min: Vector3i, cell_max: Vector3i, offset: Vector3 = Vector3.ZERO) -> Array:
	var nx := grid.size.x
	var nz := grid.size.z
	var sy := nx * nz
	var d := grid.density
	var spacing := grid.spacing
	var origin := grid.origin
	# Quads sit on grid edges; an edge belongs to the range of the point it starts from.
	var first := cell_min.max(Vector3i.ZERO)
	var end := cell_max.min(grid.size - Vector3i.ONE)
	if first.x >= end.x or first.y >= end.y or first.z >= end.z:
		return []
	# The quads use the vertices of the cells around their edge: one more cell on the low side.
	var lo := (first - Vector3i.ONE).max(Vector3i.ZERO)
	var hi := end
	var lx := hi.x - lo.x
	var ly := hi.y - lo.y

	# Rows of points along x: whether each is uniform, the sign at both ends, and the first and
	# last x where the sign changes. The surface can only be near those changes, or wherever
	# neighbouring rows disagree, so everything else is skipped.
	var rows_z := hi.z - lo.z + 1
	var row_count := (hi.y - lo.y + 1) * rows_z
	var row_state := PackedByteArray()
	row_state.resize(row_count)
	var row_start := PackedByteArray()
	row_start.resize(row_count)
	var row_end := PackedByteArray()
	row_end.resize(row_count)
	var row_first := PackedInt32Array()
	row_first.resize(row_count)
	var row_last := PackedInt32Array()
	row_last.resize(row_count)
	for y in range(lo.y, hi.y + 1):
		for z in range(lo.z, hi.z + 1):
			var row := (y * nz + z) * nx
			var r := (y - lo.y) * rows_z + (z - lo.z)
			var previous := d[row + lo.x] > 0.0
			var first_change := -1
			var last_change := -1
			for x in range(lo.x + 1, hi.x + 1):
				var solid := d[row + x] > 0.0
				if solid != previous:
					if first_change < 0:
						first_change = x
					last_change = x
					previous = solid
			row_start[r] = 1 if d[row + lo.x] > 0.0 else 0
			row_end[r] = 1 if previous else 0
			row_first[r] = first_change
			row_last[r] = last_change
			row_state[r] = _MIXED if first_change >= 0 else (_SOLID if previous else _EMPTY)

	# Vertex pass: one vertex per cell crossed by the surface.
	var cell_vertex := PackedVector3Array()
	cell_vertex.resize(lx * ly * (hi.z - lo.z))
	var any := false
	for cy in range(lo.y, hi.y):
		var r0 := (cy - lo.y) * rows_z - lo.z
		for cz in range(lo.z, hi.z):
			var span := _span(row_state, row_start, row_end, row_first, row_last,
				r0 + cz, r0 + cz + 1, r0 + rows_z + cz, r0 + rows_z + cz + 1, lo.x, hi.x)
			if span.x >= span.y:
				continue
			var row := (cy * nz + cz) * nx
			var out_row := ((cz - lo.z) * ly + (cy - lo.y)) * lx - lo.x
			for cx in range(span.x, span.y):
				var i := row + cx
				var d0 := d[i]
				var d1 := d[i + 1]
				var d2 := d[i + sy]
				var d3 := d[i + sy + 1]
				var d4 := d[i + nx]
				var d5 := d[i + nx + 1]
				var d6 := d[i + sy + nx]
				var d7 := d[i + sy + nx + 1]
				var s0 := d0 > 0.0
				var s1 := d1 > 0.0
				var s2 := d2 > 0.0
				var s3 := d3 > 0.0
				var s4 := d4 > 0.0
				var s5 := d5 > 0.0
				var s6 := d6 > 0.0
				var s7 := d7 > 0.0
				if s0 == s1 and s0 == s2 and s0 == s3 and s0 == s4 and s0 == s5 and s0 == s6 and s0 == s7:
					continue
				# Corners: bit 0 = +x, bit 1 = +y, bit 2 = +z. Average the edge crossings.
				var px := 0.0
				var py := 0.0
				var pz := 0.0
				var n := 0
				if s0 != s1:
					px += d0 / (d0 - d1)
					n += 1
				if s2 != s3:
					px += d2 / (d2 - d3)
					py += 1.0
					n += 1
				if s4 != s5:
					px += d4 / (d4 - d5)
					pz += 1.0
					n += 1
				if s6 != s7:
					px += d6 / (d6 - d7)
					py += 1.0
					pz += 1.0
					n += 1
				if s0 != s2:
					py += d0 / (d0 - d2)
					n += 1
				if s1 != s3:
					px += 1.0
					py += d1 / (d1 - d3)
					n += 1
				if s4 != s6:
					pz += 1.0
					py += d4 / (d4 - d6)
					n += 1
				if s5 != s7:
					px += 1.0
					pz += 1.0
					py += d5 / (d5 - d7)
					n += 1
				if s0 != s4:
					pz += d0 / (d0 - d4)
					n += 1
				if s1 != s5:
					px += 1.0
					pz += d1 / (d1 - d5)
					n += 1
				if s2 != s6:
					py += 1.0
					pz += d2 / (d2 - d6)
					n += 1
				if s3 != s7:
					px += 1.0
					py += 1.0
					pz += d3 / (d3 - d7)
					n += 1
				var inv := 1.0 / float(n)
				cell_vertex[out_row + cx] = origin + Vector3(cx + px * inv, cy + py * inv, cz + pz * inv) * spacing - offset
				any = true
	if not any:
		return []

	# Quad pass: a quad around every edge whose ends are on different sides of the surface,
	# facing from the solid end towards the empty one. Collected first, then turned into
	# triangles in one go.
	var quads := PackedInt32Array()
	var materials := grid.material
	var row_step := lx
	var slab_step := lx * ly
	for y in range(first.y, end.y):
		var r0 := (y - lo.y) * rows_z - lo.z
		for z in range(first.z, end.z):
			# Edges along x lie in this row; edges along y and z join it to the next rows.
			var here := r0 + z
			var span := Vector2i(row_first[here] - 1, row_last[here]) if row_state[here] == _MIXED else Vector2i.ZERO
			span = _merge(span, _span(row_state, row_start, row_end, row_first, row_last, here, here, here + rows_z, here + rows_z, lo.x, hi.x))
			span = _merge(span, _span(row_state, row_start, row_end, row_first, row_last, here, here + 1, here, here + 1, lo.x, hi.x))
			var x_from := maxi(span.x, first.x)
			var x_to := mini(span.y + 1, end.x)
			if x_from >= x_to:
				continue
			var row := (y * nz + z) * nx
			for x in range(x_from, x_to):
				var i := row + x
				var s := d[i] > 0.0
				# Index of cell (x, y, z) in cell_vertex.
				var c := ((z - lo.z) * ly + (y - lo.y)) * lx + (x - lo.x)
				# Facing (0..5: +x, -x, +y, -y, +z, -z) in the low bits, material above.
				if y > 0 and z > 0 and s != (d[i + 1] > 0.0):
					quads.append(c)
					quads.append((0 if s else 1) | (materials[i] if s else materials[i + 1]) << 3)
				if x > 0 and z > 0 and s != (d[i + sy] > 0.0):
					quads.append(c)
					quads.append((2 if s else 3) | (materials[i] if s else materials[i + sy]) << 3)
				if x > 0 and y > 0 and s != (d[i + nx] > 0.0):
					quads.append(c)
					quads.append((4 if s else 5) | (materials[i] if s else materials[i + nx]) << 3)
	return _triangulate(quads, cell_vertex, lx, lx * ly, offset)


## The cells (as an x range [x, y)) of a row of cells, or a row of edges, that the surface may
## cross, given the four rows of points around it (indices into the row arrays; they may
## repeat). Empty when all four rows are uniform and alike.
static func _span(state: PackedByteArray, start: PackedByteArray, end: PackedByteArray, first: PackedInt32Array, last: PackedInt32Array,
		a: int, b: int, c: int, e: int, lo_x: int, hi_x: int) -> Vector2i:
	var sa := state[a]
	if sa != _MIXED and sa == state[b] and sa == state[c] and sa == state[e]:
		return Vector2i.ZERO
	# Where the rows begin or end on different sides, the surface runs between them all along.
	var begin := start[a]
	var finish := end[a]
	if start[b] != begin or start[c] != begin or start[e] != begin or end[b] != finish or end[c] != finish or end[e] != finish:
		return Vector2i(lo_x, hi_x)
	var from := hi_x
	var to := lo_x
	if first[a] >= 0:
		from = mini(from, first[a] - 1)
		to = maxi(to, last[a])
	if first[b] >= 0:
		from = mini(from, first[b] - 1)
		to = maxi(to, last[b])
	if first[c] >= 0:
		from = mini(from, first[c] - 1)
		to = maxi(to, last[c])
	if first[e] >= 0:
		from = mini(from, first[e] - 1)
		to = maxi(to, last[e])
	return Vector2i(maxi(from, lo_x), mini(to, hi_x))


## The smallest x range covering two ranges [x, y); an empty range (x >= y) adds nothing.
static func _merge(one: Vector2i, other: Vector2i) -> Vector2i:
	if one.x >= one.y:
		return other
	if other.x >= other.y:
		return one
	return Vector2i(mini(one.x, other.x), maxi(one.y, other.y))


## Turns the collected quads into flat-shaded triangles. Each quad joins the four cells around
## its edge, the last one being `c`; `row_step` and `slab_step` step one cell down in y and z.
static func _triangulate(quads: PackedInt32Array, cell_vertex: PackedVector3Array, row_step: int, slab_step: int, offset: Vector3) -> Array:
	var quad_count := quads.size() / _QUAD_WORDS
	if quad_count == 0:
		return []
	var palette := TerrainMaterials.linear_palette()
	var vertices := PackedVector3Array()
	vertices.resize(quad_count * 6)
	var normals := PackedVector3Array()
	normals.resize(quad_count * 6)
	var colors := PackedColorArray()
	colors.resize(quad_count * 6)
	var o := 0
	for q in quad_count:
		var k := q * _QUAD_WORDS
		var last := quads[k]
		var info := quads[k + 1]
		var facing := info & 7
		# The cells around the edge, as a loop: x edges turn in y-z, y edges in z-x, z edges in x-y.
		var first_step := row_step if facing < 2 else 1
		var second_step := row_step if facing >= 4 else slab_step
		var a := cell_vertex[last - first_step - second_step]
		var b := cell_vertex[last - second_step]
		var c := cell_vertex[last]
		var e := cell_vertex[last - first_step]
		var toward := _FACINGS[facing]
		# Godot's front faces are clockwise: for a triangle (p, q, r) the front normal is
		# (r - p) x (q - p). Reverse the loop if the quad as a whole faces the wrong way.
		var n1 := (c - a).cross(b - a)
		var n2 := (e - a).cross(c - a)
		if (n1 + n2).dot(toward) < 0.0:
			var swap := b
			b = e
			e = swap
			n1 = (c - a).cross(b - a)
			n2 = (e - a).cross(c - a)
		# A quad on a rough surface isn't flat: if cutting it along a-c folds one triangle
		# inwards, cut it along b-e instead (the triangles become e-a-b and e-b-c).
		if n1.dot(toward) < 0.0 or n2.dot(toward) < 0.0:
			var m1 := (b - e).cross(a - e)
			var m2 := (c - e).cross(b - e)
			if minf(m1.dot(toward), m2.dot(toward)) > minf(n1.dot(toward), n2.dot(toward)):
				var old_a := a
				a = e
				e = c
				c = b
				b = old_a
				n1 = m1
				n2 = m2
		# Whatever still faces inwards is turned round, so the surface never has holes.
		var flip1 := n1.dot(toward) < 0.0
		var flip2 := n2.dot(toward) < 0.0
		n1 = n1.normalized() * (-1.0 if flip1 else 1.0) if n1.length_squared() > 1e-12 else toward
		n2 = n2.normalized() * (-1.0 if flip2 else 1.0) if n2.length_squared() > 1e-12 else toward
		var base := palette[info >> 3]
		var hash_value := ((last * 6 + facing) * 2654435761) & 0xFFFF
		var shade1 := 0.95 + 0.1 * float(hash_value & 0xFF) / 255.0
		var shade2 := 0.95 + 0.1 * float(hash_value >> 8) / 255.0
		var c1 := Color(base.r * shade1, base.g * shade1, base.b * shade1)
		var c2 := Color(base.r * shade2, base.g * shade2, base.b * shade2)
		vertices[o] = a
		vertices[o + 1] = c if flip1 else b
		vertices[o + 2] = b if flip1 else c
		vertices[o + 3] = a
		vertices[o + 4] = e if flip2 else c
		vertices[o + 5] = c if flip2 else e
		normals[o] = n1
		normals[o + 1] = n1
		normals[o + 2] = n1
		normals[o + 3] = n2
		normals[o + 4] = n2
		normals[o + 5] = n2
		colors[o] = c1
		colors[o + 1] = c1
		colors[o + 2] = c1
		colors[o + 3] = c2
		colors[o + 4] = c2
		colors[o + 5] = c2
		o += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	# Without an offset (the terrain itself) the UVs would all be zero, which is also what the
	# shader reads when they are missing: leave them out and save the memory.
	if offset != Vector3.ZERO:
		var uv := PackedVector2Array()
		uv.resize(o)
		uv.fill(Vector2(offset.x, offset.z))
		var uv2 := PackedVector2Array()
		uv2.resize(o)
		uv2.fill(Vector2(offset.y, 0.0))
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
	return arrays
