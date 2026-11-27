@tool
class_name SurfaceNets
extends RefCounted
## Turns a VoxelGrid into a triangle mesh with the "surface nets" method: one vertex in every
## grid cell the surface passes through, and one quad around every grid edge the surface
## crosses. The faces are flat-shaded to match the game's low-poly stone.
##
## A cell's vertex is where the surface's faces meet inside it ("dual contouring"): each place
## the surface crosses one of the cell's edges gives a point and the way the surface faces
## there (from the density, a signed distance), and the vertex is the point closest to all
## those planes. Edges and corners (the rim of a hole, the corner of a wall) stay sharp instead
## of being cut off by a cell. Where the planes nearly agree (a gentle curve, rough rock) the
## vertex stays at the average of the crossings, so smooth surfaces stay smooth.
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
## The corner each of a cell's 12 edges starts from (bit 0 = +x, bit 1 = +y, bit 2 = +z): four
## edges along x, then four along y, then four along z.
const _EDGE_STARTS: Array[int] = [0, 2, 4, 6, 0, 1, 4, 5, 0, 1, 2, 3]
## Below this (m per m of the cell) the density is linear in a cell: the surface is flat there.
const _FLAT := 0.01
## How strongly a vertex is held at the average of its crossings, against the planes pulling it
## towards an edge or corner. Planes meeting at a clear angle win; nearly parallel ones (a
## gentle curve, rough rock) do not, so noise in their directions never moves the vertex far.
const _DAMPING := 0.02
## Two estimates of the surface's slope (density change per spacing) closer than this agree.
const _AGREE := 0.1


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
	var size := grid.size
	var strides := Vector3i(1, sy, nx)
	# Index offsets of a cell's 8 corners from its corner (0, 0, 0) (bit 0 = +x, 1 = +y, 2 = +z).
	var corners := PackedInt32Array([0, 1, sy, sy + 1, nx, nx + 1, sy + nx, sy + nx + 1])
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
				var local := Vector3(px * inv, py * inv, pz * inv)
				# Where the density is linear in the cell (flat floors, walls, ramps), the surface
				# is a plane and the average of its crossings already lies on it. Elsewhere an
				# edge or a corner may run through the cell.
				if absf(d0 - d1 - d2 + d3) + absf(d4 - d5 - d6 + d7) + absf(d0 - d1 - d4 + d5) + absf(d0 - d2 - d4 + d6) > _FLAT * spacing:
					local = _sharpen(d, i, Vector3i(cx, cy, cz), size, strides, corners, spacing, local)
				cell_vertex[out_row + cx] = origin + (Vector3(cx, cy, cz) + local) * spacing - offset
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


## The vertex of the cell whose corner (0, 0, 0) is point `i` (at grid coordinates `cell`),
## in the cell's own units (0..1 per axis): the point closest to the planes of the surface
## where it crosses the cell's edges, held towards `mass` (the average of those crossings)
## along directions the planes don't pin down. `strides` steps one point along x, y and z;
## `corners` holds the index offsets of the cell's 8 corners.
static func _sharpen(d: PackedFloat32Array, i: int, cell: Vector3i, size: Vector3i, strides: Vector3i, corners: PackedInt32Array, spacing: float, mass: Vector3) -> Vector3:
	# Sums of n nᵀ (symmetric: six values) and of n (n · p) over the crossings.
	var xx := 0.0
	var xy := 0.0
	var xz := 0.0
	var yy := 0.0
	var yz := 0.0
	var zz := 0.0
	var pull := Vector3.ZERO
	var count := 0
	for e in 12:
		var start := _EDGE_STARTS[e]
		var axis := e >> 2
		var a := i + corners[start]
		var b := i + corners[start | (1 << axis)]
		var da := d[a]
		var db := d[b]
		if (da > 0.0) == (db > 0.0):
			continue
		var corner := Vector3i(start & 1, (start >> 1) & 1, start >> 2)
		var t := da / (da - db)
		# Which way the surface faces there: the density's slope, along the edge and across it.
		var along := (db - da) / spacing
		var side1 := (axis + 1) % 3
		var side2 := (axis + 2) % 3
		# Near an edge or a corner of the surface, a point can be nearer another face and hold
		# its distance to that one. Across the edge, that makes the estimate on that face's side
		# off, steeper more often than not: the gentler one is kept. Along the edge, if one end
		# does, the change along it is too small and the crossing is in the wrong place (next
		# to the rim of a hole, the ground just below it is nearer the wall than the ground
		# surface). The slope of a signed distance is 1 long, so the change along the edge
		# should be `expected`; when it is clearly less and one end's distance hardly grows
		# one point further along the edge, unlike the other's, that end is measuring another
		# face and the other end's distance alone places the crossing.
		var slope := Vector2(_slope_across(d, a, b, t, corner[side1], cell[side1], size[side1], strides[side1], spacing),
			_slope_across(d, a, b, t, corner[side2], cell[side2], size[side2], strides[side2], spacing))
		var expected := sqrt(maxf(1.0 - slope.length_squared(), 0.0))
		if absf(along) < expected * 0.9:
			var step := strides[axis]
			var solid_a := 1.0 if da > 0.0 else -1.0
			var blind_a := cell[axis] > 0 and _growth(d, a, a - step, solid_a, spacing) < 0.4 * expected
			var blind_b := cell[axis] + 2 < size[axis] and _growth(d, b, b + step, -solid_a, spacing) < 0.4 * expected
			if blind_a != blind_b:
				t = clampf(1.0 - absf(db) / (expected * spacing) if blind_a else absf(da) / (expected * spacing), 0.0, 1.0)
				slope = Vector2(_slope_across(d, a, b, t, corner[side1], cell[side1], size[side1], strides[side1], spacing),
					_slope_across(d, a, b, t, corner[side2], cell[side2], size[side2], strides[side2], spacing))
				along = signf(db - da) * sqrt(maxf(1.0 - slope.length_squared(), 0.0))
		var point := Vector3(corner)
		point[axis] = t
		var gradient := Vector3.ZERO
		gradient[axis] = along
		gradient[side1] = slope.x
		gradient[side2] = slope.y
		if gradient.length_squared() < 1e-8:
			continue
		var n := gradient.normalized()
		xx += n.x * n.x
		xy += n.x * n.y
		xz += n.x * n.z
		yy += n.y * n.y
		yz += n.y * n.z
		zz += n.z * n.z
		pull += n * n.dot(point)
		count += 1
	if count == 0:
		return mass
	# Solve (Σ n nᵀ + damping) (mass + offset) = Σ n (n · p) + damping · mass for the offset.
	var damping := _DAMPING * count
	var m00 := xx + damping
	var m11 := yy + damping
	var m22 := zz + damping
	var r := pull - Vector3(xx * mass.x + xy * mass.y + xz * mass.z, xy * mass.x + yy * mass.y + yz * mass.z, xz * mass.x + yz * mass.y + zz * mass.z)
	var c00 := m11 * m22 - yz * yz
	var c01 := xz * yz - xy * m22
	var c02 := xy * yz - xz * m11
	var c11 := m00 * m22 - xz * xz
	var c12 := xy * xz - m00 * yz
	var c22 := m00 * m11 - xy * xy
	var det := m00 * c00 + xy * c01 + xz * c02
	if det < 1e-12:
		return mass
	var offset := Vector3(c00 * r.x + c01 * r.y + c02 * r.z, c01 * r.x + c11 * r.y + c12 * r.z, c02 * r.x + c12 * r.y + c22 * r.z) / det
	return (mass + offset).clamp(Vector3.ZERO, Vector3.ONE)


## How fast (per spacing) the distance grows from point `end` (an end of an edge) to the next
## point `beyond`, further along the edge, away from its crossing. `outside` is 1 if `end` is
## solid, -1 if empty. INF when a value may have been clamped: then it can't be seen.
static func _growth(d: PackedFloat32Array, end: int, beyond: int, outside: float, spacing: float) -> float:
	var here := d[end]
	var there := d[beyond]
	var limit := spacing * 0.999
	if absf(here) >= limit or absf(there) >= limit:
		return INF
	return (there - here) * outside / spacing


## The density's slope (change per spacing) across an edge, along one of the other two axes,
## at the crossing that lies `t` of the way from point `a` to point `b`. It is estimated one
## spacing away on each side (the density is zero at the crossing): looking into the cell and
## out of it. When they disagree, a nearby face is likely skewing one of them, more often
## steeper, and the gentler one is kept. Values of a spacing or more may have been clamped by
## the terrain: an estimate using them isn't trusted. `bit` is the side of the cell the edge
## lies on along that axis, `cell_coord` the cell's grid coordinate on it, `count` how many
## points the grid has on it and `step` one point along it.
static func _slope_across(d: PackedFloat32Array, a: int, b: int, t: float, bit: int, cell_coord: int, count: int, step: int, spacing: float) -> float:
	var inward := 1 - 2 * bit
	var offset := inward * step
	var limit := spacing * 0.999
	var in_a := d[a + offset]
	var in_b := d[b + offset]
	var inner := float(inward) * lerpf(in_a, in_b, t) / spacing
	var beyond := cell_coord + bit - inward
	if beyond < 0 or beyond >= count:
		return inner
	var out_a := d[a - offset]
	var out_b := d[b - offset]
	var outer := -float(inward) * lerpf(out_a, out_b, t) / spacing
	var inner_trusted := absf(in_a) < limit and absf(in_b) < limit
	var outer_trusted := absf(out_a) < limit and absf(out_b) < limit
	if inner_trusted != outer_trusted:
		return inner if inner_trusted else outer
	if not inner_trusted or absf(inner - outer) < _AGREE:
		return (inner + outer) * 0.5
	return inner if absf(inner) < absf(outer) else outer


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
