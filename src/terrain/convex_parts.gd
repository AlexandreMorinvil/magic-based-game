@tool
class_name ConvexParts
extends RefCounted
## Splits the shape of a piece of matter into convex parts for collisions, when one convex hull
## would close over hollows that things should get into: the stone cistern (its floor and four
## walls), a bowl, the space under an arch, a platform lifted out whole with pits dug in it. A
## moving body can't collide as its real triangle mesh (the physics engine doesn't collide two
## meshes, and the terrain is one), so a rock is a convex hull, or a body made of several (the
## engine sorts a body's parts in a tree: many cost little more than a few).
##
## Almost all matter is a solid lump: it keeps its one hull, and finding that out is all it costs.
## The test works on the piece's grid, line by line along x, y and z and the diagonals between
## them (see LINES): an empty point with matter on both sides of it along a line lies inside the
## hull ("wrapped"). Connected wrapped points are a gap in the hull: a pit, the inside of a bowl, or
## the inside corner of an L-shaped rock (only a diagonal crosses that from arm to arm). A gap counts if something could get into it: wide enough every way and big
## enough, however big the rock around it (a pit in a 200 m³ platform counts like one in a small
## rock). A dent too small for anything, or a thin crack, doesn't.
##
## The gaps of a region are cut around all at once, in layers along one axis: the matter below all
## the gaps is one part, the matter above them another, and the layer between is split into
## rectangles that fill the room around the gaps' footprints. In each gap's own column, the matter
## under the gap (a pit's floor) and over it are parts, and the matter beside it (the corners of
## the footprint, when a pit is turned against the grid) is a part per convex group of it: a wedge
## in each corner. The axis chosen is the one where every gap keeps a column of its own (footprints
## that overlap share one, cut again later), then the one with the fewest parts. The gaps found in
## a region go with the pieces cut from it: a gap at a piece's edge has lost the wall beyond it
## there and wouldn't be found again, though the matter beside it would close over it. The cistern
## becomes its floor and four walls; an L its two arms (and a sliver); the platform with nine pits
## dug in it, turned every way, about 55 parts (its outline has inside corners too). Each part is tested again (a wall with a notch in it is split too), up to MAX_PARTS:
## past that, the smallest gaps are left filled.
##
## A part's hull is made of the mesh's vertices in the cells around its matter (and the corners of
## its box, where they are matter, so a block whose only open face is its top still has a
## thickness): neighbouring parts share the cells along their seam, so they overlap a little and
## leave no crack between them, and a part never reaches across the gap it borders (a pit's floor
## stops at the floor's surface).

## A gap counts when its box is at least MIN_GAP_WIDTH (m) across every way (and two grid spacings,
## so one row of points between rough faces doesn't), it holds at least MIN_GAP_VOLUME (m³), and it
## fills at least MIN_GAP_FILL of its box (a thin crack running across a rock has a big box but no
## room in it).
const MIN_GAP_WIDTH := 0.3
const MIN_GAP_VOLUME := 0.05
const MIN_GAP_FILL := 0.25
## At most this many parts (each part is a hull the engine collides). Gaps beyond what fits are
## left filled, the smallest first.
const MAX_PARTS := 64
## Matter beside a gap inside the gap's own column (the corners of a pit turned against the grid)
## makes a piece per convex group of it, at most this many (the biggest).
const BESIDE_PIECES := 6
## The ways the lines of the gap test run: along x, y and z, and along the diagonals across each
## pair of them. The diagonals see the inside corner of an L, or of a step: along each axis there
## is matter on one side of it only, but a diagonal crosses it from one arm to the other, as the
## hull does.
const LINES: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0),
	Vector3i(1, 0, 1), Vector3i(1, 0, -1), Vector3i(1, 1, 0), Vector3i(1, -1, 0), Vector3i(0, 1, 1), Vector3i(0, 1, -1),
]
## Grids with more points than this keep one hull (too slow to test in the game).
const MAX_GRID_POINTS := 120000


## The convex parts of the matter in `grid` (each the corners of its hull, in the frame of the
## mesh: grid positions minus `offset`), made from the mesh's `vertices`. Empty when one hull
## around it all is as good: the caller uses that.
static func split(grid: VoxelGrid, vertices: PackedVector3Array, offset: Vector3) -> Array[PackedVector3Array]:
	var none: Array[PackedVector3Array] = []
	var n := grid.point_count()
	if n > MAX_GRID_POINTS or vertices.size() < 8:
		return none
	if not _might_have_gap(grid, Vector3i.ZERO, grid.size - Vector3i.ONE):
		return none # A solid lump: almost always.
	var work := _Work.new(grid)
	var all := work.tighten(Vector3i.ZERO, grid.size - Vector3i.ONE)
	if all.is_empty():
		return none
	var leaves: Array[Array] = []
	var pending: Array[Array] = [all]
	while not pending.is_empty():
		# [lo, hi], with the gaps found around it before when it was cut from a bigger region, or a
		# group of points (see _Work.groups_in()), which is final.
		var region: Array = pending.pop_back()
		if region.size() > 2 and region[2] is PackedInt32Array:
			leaves.append(region)
			continue
		# The parts this region may still become.
		var room := MAX_PARTS - leaves.size() - pending.size()
		var pieces: Array[Array] = []
		if room >= 2:
			# The quick look again first: most pieces cut off are solid.
			var gaps: Array[Array] = []
			if _might_have_gap(grid, region[0], region[1]):
				gaps = work.find_gaps(region[0], region[1])
			if region.size() > 2:
				gaps = _with_known(gaps, region[2])
			if not gaps.is_empty():
				pieces = work.cut(region[0], region[1], gaps, room)
		if pieces.size() < 2:
			leaves.append([region[0], region[1]]) # Nothing worth cutting off, or no room for it.
			continue
		pending.append_array(pieces)
	if leaves.size() < 2:
		return none
	return _hulls(grid, work.solid, leaves, vertices, offset)


## The gaps `found` in a region together with those `known` from the bigger region it was cut from
## (a gap at the region's edge may have lost the wall beyond it there, and not be found any more,
## while the matter beside it in the region would still close over it), biggest first.
static func _with_known(found: Array[Array], known: Array) -> Array[Array]:
	var gaps: Array[Array] = []
	for gap: Array in known:
		gaps.append(gap)
	for gap in found:
		var new := true
		for old: Array in known:
			if _overlap(gap, old):
				new = false
				break
		if new:
			gaps.append(gap)
	gaps.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2])
	return gaps


static func _overlap(a: Array, b: Array) -> bool:
	var a_lo: Vector3i = a[0]
	var a_hi: Vector3i = a[1]
	var b_lo: Vector3i = b[0]
	var b_hi: Vector3i = b[1]
	return a_lo.x <= b_hi.x and b_lo.x <= a_hi.x and a_lo.y <= b_hi.y and b_lo.y <= a_hi.y and a_lo.z <= b_hi.z and b_lo.z <= a_hi.z


## The quick look first: the same test as _Work.find_gaps(), in region [lo, hi] (inclusive) on
## every `stride`-th line only (a gap worth parts is at least `stride` points across every way, so
## these lines go through it, and each crosses it for at least that many points), adding up
## roughly how much is wrapped near each place: in blocks 2 `stride` across, read in windows of 2
## blocks every way (any gap of the smallest size worth parts fits in one window). False when no
## gap there could be worth parts: on a big rough rock, the dents all over it add up to as much as
## a gap, but each window holds only a few. On a fine grid it reads about each point once (a ninth
## of them along each of the nine ways), on a coarse one (a small grid) all of them nine times.
static func _might_have_gap(grid: VoxelGrid, lo: Vector3i, hi: Vector3i) -> bool:
	var spacing := grid.spacing
	var stride := maxi(ceili(maxf(MIN_GAP_WIDTH, spacing * 2.0) / spacing - 0.001), 1)
	var d := grid.density
	var nx := grid.size.x
	var sy := nx * grid.size.z
	var block := stride * 2
	var blocks := (hi - lo + Vector3i.ONE * block) / block
	var near := PackedInt32Array()
	near.resize(blocks.x * blocks.y * blocks.z)
	# Each line stands for stride² of them (along a diagonal too: its lines are as many, and as
	# long, as the points they cross). The smallest gap worth parts comes out at about its volume
	# (every gap is crossed by at least one line through each stride² of its section); a dent in
	# rough rock crossed by one line comes out at about half of it.
	var least := ceili(MIN_GAP_VOLUME * 0.75 / (grid.cell_volume() * stride * stride))
	for dir in LINES:
		var lines := _lines(grid.size, lo, hi, dir, stride)
		var any := false
		for l in range(0, lines.size(), 3):
			var base := lines[l]
			var step := lines[l + 1]
			var length := lines[l + 2]
			# One pass: each run of empty points between two of matter is wrapped. Only runs at least
			# `stride` long count: a gap worth parts is that wide, the dents of rough rock are not.
			var last := -1
			for t in length:
				if d[base + t * step] > 0.0:
					var run := t - last - 1
					if last >= 0 and run >= stride:
						# Counted in the block of the run's middle.
						var i := base + (last + t) / 2 * step
						var y := i / sy
						var z := (i - y * sy) / nx
						var x := i - y * sy - z * nx
						near[((y - lo.y) / block * blocks.z + (z - lo.z) / block) * blocks.x + (x - lo.x) / block] += run
						any = true
					last = t
		if not any:
			continue
		for by in blocks.y:
			for bz in blocks.z:
				for bx in blocks.x:
					var sum := 0
					for k in 8:
						var u := bx + (k & 1)
						var v := by + ((k >> 1) & 1)
						var w := bz + ((k >> 2) & 1)
						if u < blocks.x and v < blocks.y and w < blocks.z:
							sum += near[(v * blocks.z + w) * blocks.x + u]
					if sum >= least:
						return true
		near.fill(0)
	return false


## The lines through region [lo, hi] (inclusive) of a grid of `size` along `dir` (one of LINES),
## every `every`-th of them across each way, as [first point's index, step between points, points]
## triples. Along an axis, the lines are a lattice across the two other ways; along a diagonal in
## the plane of axes a and b, they are numbered across the plane (k = a - b, or a + b) and along
## the third axis.
static func _lines(size: Vector3i, lo: Vector3i, hi: Vector3i, dir: Vector3i, every: int) -> PackedInt32Array:
	var strides := Vector3i(1, size.x * size.z, size.x)
	var step := dir.x * strides.x + dir.y * strides.y + dir.z * strides.z
	var moving: Array[int] = []
	var across: Array[int] = []
	for i in 3:
		if dir[i] != 0:
			moving.append(i)
		else:
			across.append(i)
	var out := PackedInt32Array()
	var a := moving[0] # dir[a] is always 1.
	var na := hi[a] - lo[a] + 1
	if moving.size() == 1:
		var b := across[0]
		var c := across[1]
		for u in range(lo[b], hi[b] + 1, every):
			for v in range(lo[c], hi[c] + 1, every):
				var start := lo
				start[b] = u
				start[c] = v
				out.append_array([start.x * strides.x + start.y * strides.y + start.z * strides.z, step, na])
		return out
	var b := moving[1]
	var c := across[0]
	var nb := hi[b] - lo[b] + 1
	var rising := dir[b] > 0
	var k0 := -(nb - 1) if rising else 0
	var k1 := na if rising else na + nb - 1
	for v in range(lo[c], hi[c] + 1, every):
		for k in range(k0, k1, every):
			var a0 := maxi(0, k) if rising else maxi(0, k - (nb - 1))
			var b0 := a0 - k if rising else k - a0
			var length := mini(na - a0, nb - b0) if rising else mini(na - a0, b0 + 1)
			var start := lo
			start[a] += a0
			start[b] += b0
			start[c] = v
			out.append_array([start.x * strides.x + start.y * strides.y + start.z * strides.z, step, length])
	return out


## The hull of each part (see the class description). Parts with too few points for a hull are
## left out; with fewer than two parts left, none.
static func _hulls(grid: VoxelGrid, solid: PackedByteArray, leaves: Array[Array], vertices: PackedVector3Array, offset: Vector3) -> Array[PackedVector3Array]:
	var nx := grid.size.x
	var nz := grid.size.z
	var sy := nx * nz
	# Plain arrays (shared, unlike packed arrays held in an array, which would be copied).
	var points: Array[Array] = []
	# Which part each point of matter belongs to (1 + its index; the parts' boxes don't overlap).
	var owner := PackedByteArray()
	owner.resize(grid.point_count())
	for k in leaves.size():
		if leaves[k].size() > 2: # A group of points.
			for i: int in leaves[k][2]:
				owner[i] = k + 1
			points.append([])
			continue
		var lo: Vector3i = leaves[k][0]
		var hi: Vector3i = leaves[k][1]
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var row := (y * nz + z) * nx
				for x in range(lo.x, hi.x + 1):
					if solid[row + x] == 1:
						owner[row + x] = k + 1
		var corners: Array = []
		for c in 8:
			var at := Vector3i(hi.x if c & 1 else lo.x, hi.y if c & 2 else lo.y, hi.z if c & 4 else lo.z)
			if solid[(at.y * nz + at.z) * nx + at.x] == 1:
				corners.append(grid.point_position(at.x, at.y, at.z) - offset)
		points.append(corners)
	# Each cell has one vertex, repeated in every triangle around it: each is looked at once.
	var seen := PackedByteArray()
	seen.resize(grid.point_count())
	var seen_by := PackedInt32Array()
	seen_by.resize(leaves.size())
	var cell_corners := PackedInt32Array([0, 1, sy, sy + 1, nx, nx + 1, sy + nx, sy + nx + 1])
	var to_grid := offset - grid.origin
	var inverse := 1.0 / grid.spacing
	var top := grid.size - Vector3i(2, 2, 2)
	for v in vertices:
		var g := (v + to_grid) * inverse
		var cx := clampi(floori(g.x), 0, top.x)
		var cy := clampi(floori(g.y), 0, top.y)
		var cz := clampi(floori(g.z), 0, top.z)
		var c := (cy * nz + cz) * nx + cx
		if seen[c] == 1:
			continue
		seen[c] = 1
		seen_by.fill(-1)
		for k in 8:
			var o := owner[c + cell_corners[k]] - 1
			if o >= 0 and seen_by[o] != c:
				seen_by[o] = c # Once per part.
				points[o].append(v)
	var hulls: Array[PackedVector3Array] = []
	for part in points:
		if part.size() < 4:
			continue
		var hull := _hull_of(PackedVector3Array(part))
		if hull.size() >= 4:
			hulls.append(hull)
	if hulls.size() < 2:
		hulls.clear()
	return hulls


## The corners of the convex hull of `points` (the engine's hull builder, through a mesh).
static func _hull_of(points: PackedVector3Array) -> PackedVector3Array:
	var faces := points.duplicate()
	while faces.size() % 3 != 0:
		faces.append(points[0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shape := mesh.create_convex_shape(true, false) as ConvexPolygonShape3D
	return shape.points if shape != null else PackedVector3Array()


## Rectangles [b0, b1, c0, c1] (inclusive) filling [b0, b1] x [c0, c1] around `feet` (rectangles that
## don't overlap): strips along b cut at every footprint's edges, each split along c around the
## footprints crossing it, and strips' rectangles merged where they line up. Done along b and along
## c: whichever gives fewer.
static func _rectangles(b0: int, b1: int, c0: int, c1: int, feet: Array[PackedInt32Array]) -> Array[PackedInt32Array]:
	var along_b := _strips(b0, b1, c0, c1, feet, false)
	var along_c := _strips(b0, b1, c0, c1, feet, true)
	return along_b if along_b.size() <= along_c.size() else along_c


static func _strips(b0: int, b1: int, c0: int, c1: int, feet: Array[PackedInt32Array], swap: bool) -> Array[PackedInt32Array]:
	# Swapped, b and c trade places (and trade back in the rectangles returned).
	var lo_b := c0 if swap else b0
	var hi_b := c1 if swap else b1
	var lo_c := b0 if swap else c0
	var hi_c := b1 if swap else c1
	var own: Array[PackedInt32Array] = []
	for f in feet:
		own.append(PackedInt32Array([f[2], f[3], f[0], f[1]]) if swap else f)
	var cuts := PackedInt32Array([lo_b, hi_b + 1])
	for f in own:
		cuts.append(clampi(f[0], lo_b, hi_b + 1))
		cuts.append(clampi(f[1] + 1, lo_b, hi_b + 1))
	cuts.sort()
	var rects: Array[PackedInt32Array] = []
	for i in cuts.size() - 1:
		var s0 := cuts[i]
		var s1 := cuts[i + 1] - 1
		if s1 < s0:
			continue
		var blocked: Array[Vector2i] = []
		for f in own:
			if f[0] <= s0 and f[1] >= s1:
				blocked.append(Vector2i(f[2], f[3]))
		blocked.sort()
		var free: Array[Vector2i] = []
		var at := lo_c
		for span in blocked:
			if span.x > at:
				free.append(Vector2i(at, span.x - 1))
			at = maxi(at, span.y + 1)
		if at <= hi_c:
			free.append(Vector2i(at, hi_c))
		for span in free:
			var merged := false
			for k in rects.size():
				var r := rects[k]
				if r[1] == s0 - 1 and r[2] == span.x and r[3] == span.y:
					r[1] = s1
					rects[k] = r # Packed arrays are copied out of an array: put it back.
					merged = true
					break
			if not merged:
				rects.append(PackedInt32Array([s0, s1, span.x, span.y]))
	if swap:
		for k in rects.size():
			var r := rects[k]
			rects[k] = PackedInt32Array([r[2], r[3], r[0], r[1]])
	return rects


## Finding gaps and cutting around them, with buffers kept across the regions of one split.
class _Work:
	var grid: VoxelGrid
	## Per point: 1 for matter.
	var solid := PackedByteArray()
	## Per point: the pass in which it was last found wrapped, and last joined to a gap.
	var wrapped := PackedInt32Array()
	var joined := PackedInt32Array()
	var pass_id := 0
	var queue := PackedInt32Array()
	## Points of matter in the box from the grid's corner to each point (one more along each axis):
	## how much matter any box holds, in 8 reads.
	var sums := PackedInt32Array()
	## beside_groups() of each box asked about.
	var _beside: Dictionary = {}

	func _init(source: VoxelGrid) -> void:
		grid = source
		var n := grid.point_count()
		var d := grid.density
		solid.resize(n)
		for i in n:
			if d[i] > 0.0:
				solid[i] = 1
		wrapped.resize(n)
		joined.resize(n)
		var nx := grid.size.x
		var ny := grid.size.y
		var nz := grid.size.z
		var sx := nx + 1
		var layer := sx * (nz + 1)
		sums.resize(layer * (ny + 1))
		for y in ny:
			for z in nz:
				var row := (y * nz + z) * nx
				var line := 0
				var here := ((y + 1) * (nz + 1) + z + 1) * sx + 1
				for x in nx:
					line += solid[row + x]
					var k := here + x
					sums[k] = line + sums[k - layer] + sums[k - sx] - sums[k - layer - sx]

	## Points of matter in the box [lo, hi] (inclusive).
	func matter_in(lo: Vector3i, hi: Vector3i) -> int:
		if hi.x < lo.x or hi.y < lo.y or hi.z < lo.z:
			return 0
		var sx := grid.size.x + 1
		var layer := sx * (grid.size.z + 1)
		var x0 := lo.x
		var x1 := hi.x + 1
		var y0 := lo.y * layer
		var y1 := (hi.y + 1) * layer
		var z0 := lo.z * sx
		var z1 := (hi.z + 1) * sx
		return sums[y1 + z1 + x1] - sums[y0 + z1 + x1] - sums[y1 + z0 + x1] - sums[y1 + z1 + x0] \
			+ sums[y0 + z0 + x1] + sums[y0 + z1 + x0] + sums[y1 + z0 + x0] - sums[y0 + z0 + x0]

	## The smallest box of points inside [lo, hi] (inclusive) holding all the matter there, as
	## [lo, hi]; empty when there is none.
	func tighten(lo: Vector3i, hi: Vector3i) -> Array:
		if matter_in(lo, hi) == 0:
			return []
		var low := lo
		var high := hi
		for axis in 3:
			while low[axis] < high[axis]:
				var slab_hi := high
				slab_hi[axis] = low[axis]
				if matter_in(low, slab_hi) > 0:
					break
				low[axis] += 1
			while high[axis] > low[axis]:
				var slab_lo := low
				slab_lo[axis] = high[axis]
				if matter_in(slab_lo, high) > 0:
					break
				high[axis] -= 1
		return [low, high]

	## The gaps worth parts in region [lo, hi], biggest first, as [lo, hi, points]; at most
	## MAX_PARTS of them.
	func find_gaps(lo: Vector3i, hi: Vector3i) -> Array[Array]:
		pass_id += 1
		var found: Array[Array] = []
		var least := maxi(ceili(MIN_GAP_VOLUME / grid.cell_volume()), 1)
		var box := hi - lo + Vector3i.ONE
		if box.x * box.y * box.z - matter_in(lo, hi) < least:
			return found # Too little room left in the box for a gap worth parts (a solid slab).
		var nx := grid.size.x
		var nz := grid.size.z
		var sy := nx * nz
		var any := false
		for dir in LINES:
			var lines := ConvexParts._lines(grid.size, lo, hi, dir, 1)
			for l in range(0, lines.size(), 3):
				var base := lines[l]
				var step := lines[l + 1]
				var length := lines[l + 2]
				# One pass: the empty points between two of matter are wrapped.
				var last := -1
				for t in length:
					if solid[base + t * step] == 1:
						if t > last + 1 and last >= 0:
							for m in range(last + 1, t):
								wrapped[base + m * step] = pass_id
							any = true
						last = t
		if not any:
			return found
		var narrowest := maxf(MIN_GAP_WIDTH, grid.spacing * 2.0)
		var steps := PackedInt32Array([1, -1, nx, -nx, sy, -sy])
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var row := (y * nz + z) * nx
				for x in range(lo.x, hi.x + 1):
					var start := row + x
					if wrapped[start] != pass_id or joined[start] == pass_id:
						continue
					# A new gap: everything wrapped and connected to this point.
					joined[start] = pass_id
					queue.resize(0)
					queue.append(start)
					var low := Vector3i(x, y, z)
					var high := low
					var read := 0
					while read < queue.size():
						var i := queue[read]
						read += 1
						var py := i / sy
						var rest := i - py * sy
						var pz := rest / nx
						var px := rest - pz * nx
						low = Vector3i(mini(low.x, px), mini(low.y, py), mini(low.z, pz))
						high = Vector3i(maxi(high.x, px), maxi(high.y, py), maxi(high.z, pz))
						for k in 6:
							if (k == 0 and px == hi.x) or (k == 1 and px == lo.x) or (k == 2 and pz == hi.z) or (k == 3 and pz == lo.z) or (k == 4 and py == hi.y) or (k == 5 and py == lo.y):
								continue
							var j := i + steps[k]
							if wrapped[j] == pass_id and joined[j] != pass_id:
								joined[j] = pass_id
								queue.append(j)
					var count := queue.size()
					if count < least:
						continue
					var extent := high - low + Vector3i.ONE
					if minf(extent.x, minf(extent.y, extent.z)) * grid.spacing < narrowest:
						continue
					if count < MIN_GAP_FILL * extent.x * extent.y * extent.z:
						continue
					found.append([low, high, count])
		found.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2])
		if found.size() > MAX_PARTS:
			found.resize(MAX_PARTS)
		return found

	## Region [lo, hi] cut around its `gaps` into at most `room` pieces, each [lo, hi] tightened round
	## its matter. The biggest gaps first: if cutting around all of them makes too many pieces, the
	## smallest are left out. Empty when even the biggest alone makes too many.
	func cut(lo: Vector3i, hi: Vector3i, gaps: Array[Array], room: int) -> Array[Array]:
		var pieces: Array[Array] = []
		var use := mini(gaps.size(), room)
		while use > 0:
			# Of the layers that fit in `room`: those in which each gap keeps a column of its own first
			# (a column holding several gaps is cut again later, but a gap at its end has lost the
			# wall beyond it and isn't found any more), then the fewest pieces.
			var best: Array[Array] = []
			var best_merged := 0
			for axis: int in [1, 0, 2]:
				var boxes: Array[Array] = []
				var merged := _layers(lo, hi, gaps, use, axis, boxes)
				var count := _count(boxes)
				if count > room:
					continue
				if best.is_empty() or merged < best_merged or (merged == best_merged and count < _count(best)):
					best = boxes
					best_merged = merged
			if not best.is_empty():
				for box in best:
					if box.size() > 2:
						# Matter beside a gap in its own column: a piece per convex group of it.
						for group: PackedInt32Array in box[2]:
							pieces.append([box[0], box[1], group])
						continue
					var tight := tighten(box[0], box[1])
					if tight.is_empty():
						continue
					# The gaps it holds part of (a column holding several) go with it.
					var known: Array = []
					for k in use:
						if ConvexParts._overlap(gaps[k], tight):
							var g_lo: Vector3i = gaps[k][0]
							var g_hi: Vector3i = gaps[k][1]
							known.append([g_lo.max(tight[0]), g_hi.min(tight[1]), gaps[k][2]])
					if not known.is_empty():
						tight.append(known)
					pieces.append(tight)
				return pieces
			use -= 1
		return pieces

	## Fills `boxes` with the boxes holding matter when region [lo, hi] is cut in layers along
	## `axis` around its first `use` gaps (see the class description). Returns how many columns hold
	## more than one gap (their footprints overlap).
	##
	## A gap's own column is cut at the gap's ends: the matter under it (a pit's floor) and over it
	## are boxes. Matter beside it inside its footprint (the corners of a pit turned against the
	## grid: a wedge in each corner of the footprint, kept apart by the pit where it touches the
	## footprint's sides) is [lo, hi, groups]: a piece for each convex group of it, so the hull of none
	## of them reaches across the gap.
	func _layers(lo: Vector3i, hi: Vector3i, gaps: Array[Array], use: int, axis: int, boxes: Array[Array]) -> int:
		var b := 0 if axis != 0 else 2
		var c := 2 if axis == 1 else 1
		var low := hi[axis]
		var high := lo[axis]
		# Footprints [b0, b1, c0, c1, from, to, gaps] (from and to: their gaps' range along `axis`).
		var feet: Array[PackedInt32Array] = []
		for k in use:
			var g_lo: Vector3i = gaps[k][0]
			var g_hi: Vector3i = gaps[k][1]
			low = mini(low, g_lo[axis])
			high = maxi(high, g_hi[axis])
			feet.append(PackedInt32Array([g_lo[b], g_hi[b], g_lo[c], g_hi[c], g_lo[axis], g_hi[axis], 1]))
		feet = _merged(feet)
		if low > lo[axis]:
			var below := hi
			below[axis] = low - 1
			_keep(boxes, lo, below)
		if high < hi[axis]:
			var above := lo
			above[axis] = high + 1
			_keep(boxes, above, hi)
		for r in ConvexParts._rectangles(lo[b], hi[b], lo[c], hi[c], feet):
			_keep(boxes, _corner(axis, b, c, low, r[0], r[2]), _corner(axis, b, c, high, r[1], r[3]))
		var merged := 0
		for f in feet:
			if f[6] > 1:
				merged += 1
				_keep(boxes, _corner(axis, b, c, low, f[0], f[2]), _corner(axis, b, c, high, f[1], f[3]))
				continue
			if f[4] > low:
				_keep(boxes, _corner(axis, b, c, low, f[0], f[2]), _corner(axis, b, c, f[4] - 1, f[1], f[3]))
			if f[5] < high:
				_keep(boxes, _corner(axis, b, c, f[5] + 1, f[0], f[2]), _corner(axis, b, c, high, f[1], f[3]))
			var beside_lo := _corner(axis, b, c, f[4], f[0], f[2])
			var beside_hi := _corner(axis, b, c, f[5], f[1], f[3])
			if matter_in(beside_lo, beside_hi) > 0:
				var groups := beside_groups(beside_lo, beside_hi)
				if not groups.is_empty():
					boxes.append([beside_lo, beside_hi, groups])
		return merged

	## Pieces `boxes` will make (a box of matter beside a gap makes one per group of it).
	static func _count(boxes: Array[Array]) -> int:
		var count := 0
		for box in boxes:
			count += (box[2] as Array).size() if box.size() > 2 else 1
		return count

	## The matter in box [lo, hi] beside a gap, as convex groups of points, the biggest
	## BESIDE_PIECES of them. Kept, as the same box comes up again for each way of cutting.
	func beside_groups(lo: Vector3i, hi: Vector3i) -> Array[PackedInt32Array]:
		var key := [lo, hi]
		if _beside.has(key):
			return _beside[key]
		var groups: Array[PackedInt32Array] = []
		for group in groups_in(lo, hi, BESIDE_PIECES):
			groups.append_array(convex_groups(group))
		groups.sort_custom(func(p: PackedInt32Array, q: PackedInt32Array) -> bool: return p.size() > q.size())
		if groups.size() > BESIDE_PIECES:
			groups.resize(BESIDE_PIECES)
		_beside[key] = groups
		return groups

	## `group` (point indices) cut until each piece is convex along the grid's lines (each line
	## through it crosses it once): the stone in the notch where two pits overlap joins the wedges
	## beside them, and its hull would close over the pits. Halved through the middle of its longest
	## side, each half split into its connected groups, again while needed (a few times at most).
	func convex_groups(group: PackedInt32Array) -> Array[PackedInt32Array]:
		var done: Array[PackedInt32Array] = []
		var todo: Array[PackedInt32Array] = [group]
		var rounds := 0
		while not todo.is_empty():
			var points: PackedInt32Array = todo.pop_back()
			var box := _bounds_of(points)
			if points.size() < 4 or rounds >= 12 or _crossed_once(points, box[0], box[1]):
				done.append(points)
				continue
			rounds += 1
			var lo: Vector3i = box[0]
			var hi: Vector3i = box[1]
			var extent := hi - lo
			var axis := 0 if extent.x >= extent.y and extent.x >= extent.z else (1 if extent.y >= extent.z else 2)
			var middle := (lo[axis] + hi[axis]) / 2
			var halves: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
			for i in points:
				halves[0 if grid.coords(i)[axis] <= middle else 1].append(i)
			for half in halves:
				if not half.is_empty():
					todo.append_array(_connected(half))
		return done

	## Box [lo, hi] around `points`.
	func _bounds_of(points: PackedInt32Array) -> Array:
		var lo := grid.coords(points[0])
		var hi := lo
		for i in points:
			var at := grid.coords(i)
			lo = lo.min(at)
			hi = hi.max(at)
		return [lo, hi]

	## True if every line along x, y and z through box [lo, hi] crosses `points` at most once.
	func _crossed_once(points: PackedInt32Array, lo: Vector3i, hi: Vector3i) -> bool:
		pass_id += 1
		for i in points:
			joined[i] = pass_id
		var nx := grid.size.x
		var sy := nx * grid.size.z
		for axis in 3:
			var step := 1 if axis == 0 else (sy if axis == 1 else nx)
			var b := 1 if axis == 0 else 0
			var c := 2 if axis != 2 else 1
			for u in range(lo[b], hi[b] + 1):
				for v in range(lo[c], hi[c] + 1):
					var start := Vector3i.ZERO
					start[axis] = lo[axis]
					start[b] = u
					start[c] = v
					var i := grid.index(start.x, start.y, start.z)
					var runs := 0
					var inside := false
					for t in range(lo[axis], hi[axis] + 1):
						var member := joined[i] == pass_id
						if member and not inside:
							runs += 1
							if runs > 1:
								return false
						inside = member
						i += step
		return true

	## `points` as their groups of connected points (6 ways).
	func _connected(points: PackedInt32Array) -> Array[PackedInt32Array]:
		pass_id += 1
		var member := pass_id
		for i in points:
			joined[i] = member
		pass_id += 1
		var visited := pass_id
		var nx := grid.size.x
		var sy := nx * grid.size.z
		var steps := PackedInt32Array([1, -1, nx, -nx, sy, -sy])
		var n := grid.point_count()
		var groups: Array[PackedInt32Array] = []
		for start in points:
			if joined[start] != member:
				continue # Visited already.
			joined[start] = visited
			var group := PackedInt32Array([start])
			var read := 0
			while read < group.size():
				var i := group[read]
				read += 1
				for k in 6:
					var j := i + steps[k]
					# Neighbours along x must stay in the same row (and the others in the grid).
					if j < 0 or j >= n or (k < 2 and j / nx != i / nx):
						continue
					if joined[j] == member:
						joined[j] = visited
						group.append(j)
			groups.append(group)
		return groups

	## The matter in box [lo, hi] as its groups of connected points (each a list of point indices),
	## the biggest `most` of them; single points are left out.
	func groups_in(lo: Vector3i, hi: Vector3i, most: int) -> Array[PackedInt32Array]:
		pass_id += 1
		var groups: Array[PackedInt32Array] = []
		var nx := grid.size.x
		var nz := grid.size.z
		var sy := nx * nz
		var steps := PackedInt32Array([1, -1, nx, -nx, sy, -sy])
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var row := (y * nz + z) * nx
				for x in range(lo.x, hi.x + 1):
					var start := row + x
					if solid[start] == 0 or joined[start] == pass_id:
						continue
					joined[start] = pass_id
					var group := PackedInt32Array([start])
					var read := 0
					while read < group.size():
						var i := group[read]
						read += 1
						var py := i / sy
						var rest := i - py * sy
						var pz := rest / nx
						var px := rest - pz * nx
						for k in 6:
							if (k == 0 and px == hi.x) or (k == 1 and px == lo.x) or (k == 2 and pz == hi.z) or (k == 3 and pz == lo.z) or (k == 4 and py == hi.y) or (k == 5 and py == lo.y):
								continue
							var j := i + steps[k]
							if solid[j] == 1 and joined[j] != pass_id:
								joined[j] = pass_id
								group.append(j)
					if group.size() > 1:
						groups.append(group)
		groups.sort_custom(func(p: PackedInt32Array, q: PackedInt32Array) -> bool: return p.size() > q.size())
		if groups.size() > most:
			groups.resize(most)
		return groups

	## The point at `along` on `axis`, `at_b` and `at_c` on the two other ways.
	static func _corner(axis: int, b: int, c: int, along: int, at_b: int, at_c: int) -> Vector3i:
		var corner := Vector3i.ZERO
		corner[axis] = along
		corner[b] = at_b
		corner[c] = at_c
		return corner

	func _keep(boxes: Array[Array], lo: Vector3i, hi: Vector3i) -> void:
		if matter_in(lo, hi) > 0:
			boxes.append([lo, hi])

	## Footprints that overlap joined into one (their box, and the count of gaps in it), until none
	## overlap.
	static func _merged(feet: Array[PackedInt32Array]) -> Array[PackedInt32Array]:
		var joined_any := true
		while joined_any:
			joined_any = false
			for i in feet.size():
				for j in range(i + 1, feet.size()):
					var p := feet[i]
					var q := feet[j]
					if p[0] <= q[1] and q[0] <= p[1] and p[2] <= q[3] and q[2] <= p[3]:
						feet[i] = PackedInt32Array([mini(p[0], q[0]), maxi(p[1], q[1]), mini(p[2], q[2]), maxi(p[3], q[3]), mini(p[4], q[4]), maxi(p[5], q[5]), p[6] + q[6]])
						feet.remove_at(j)
						joined_any = true
						break
				if joined_any:
					break
		return feet
