@tool
class_name Fracture
extends RefCounted
## The geometry of breaking and denting matter held in a VoxelGrid: a rock's TerrainPiece, or the
## terrain itself. What breaks, how much and where is decided by Breakage; this only shapes it.
##
## - Breaking: a piece is cut into fragments along planes, the cells of a Voronoi diagram: each
##   fragment is the matter nearer to its seed than to any other. Two seeds facing each other
##   across a plane split it in two; more seeds shatter it, into smaller pieces where they crowd.
##   Every point of the piece goes to exactly one fragment, so their masses add up to the piece's,
##   and the faces between them get a little roughness that is the same on both sides, so they
##   still fit together. A plan is made in one go (plan_split(), plan_shatter()), then each
##   fragment is built on its own (build_fragment(), then its mesh), so the work can be spread
##   over several frames.
## - Denting: press() pushes a surface in along a blow, deepest in the middle, and piles what it
##   pushed out of the way into a low rim around it: the same volume, so no matter is lost.

## Fragments are sampled on their parent's own grid (cheap: no interpolation), unless that would
## leave fewer than CELLS_ACROSS grid steps across them: then finer, down to FINEST_SHARE of it.
const CELLS_ACROSS := 3.5
const FINEST_SHARE := 0.5
## A dent's rim reaches out to this many times the dent's radius.
const RIM_REACH := 2.0
## Most a rim's height is scaled by (up or down) to hold what its dent took, where the surface
## around the dent isn't flat.
const RIM_CORRECTION := 3.0
## press_loose() doesn't grow a grid past this many points (it makes no dent instead).
const MAX_LOOSE_POINTS := 300000
## Steepest slope the roughness of a broken face may have (it must stay close to a distance).
const MAX_ROUGH_SLOPE := 0.45
## Wavelengths of the roughness (share of the piece's size) and their weights.
const WAVELENGTHS: Array[float] = [0.8, 0.45, 0.25]
const WAVE_WEIGHTS: Array[float] = [0.55, 0.3, 0.15]
## Seeds of a shatter keep at least this share of their average spacing between them.
const SEED_SEPARATION := 0.55


## How a piece is cut into fragments, ready to build them one by one.
class Plan:
	var piece: TerrainPiece
	var seeds := PackedVector3Array()
	## For each fragment, the planes between it and the other fragments, 5 floats each: the
	## normal, the offset and a sign. The fragment's matter is where
	## offset - normal · p + sign × roughness(p) > 0 for all of them.
	var planes: Array[PackedFloat32Array] = []
	## For each fragment: a box around its matter (piece frame), its share of the piece's volume
	## (m³) and mass (kg) measured on the piece's own grid, and the spacing it is sampled at.
	var boxes: Array[AABB] = []
	var volumes := PackedFloat32Array()
	var masses := PackedFloat32Array()
	var spacings := PackedFloat32Array()
	## The roughness of the faces: a few waves added together.
	var wave_vectors := PackedVector3Array()
	var wave_phases := PackedFloat32Array()
	var rough_amplitude := 0.0

	func count() -> int:
		return seeds.size()

	func roughness_at(p: Vector3) -> float:
		if rough_amplitude <= 0.0:
			return 0.0
		var total := 0.0
		for w in wave_vectors.size():
			total += WAVE_WEIGHTS[w] * sin(wave_vectors[w].dot(p) + wave_phases[w])
		return total * rough_amplitude


#region Shape

## The shape of the matter in a piece, in the piece's frame: its centre of mass (`center`), its
## principal axes (`axes`: x along its longest extent, z along its shortest), its half lengths
## along them (`half`, longest first) and its size (`size`, m: the cube root of its volume).
## Read from the corners of its hull (a hundred points or so, not the whole grid), once, and kept
## on the piece.
static func shape_of(piece: TerrainPiece) -> Dictionary:
	if not piece.shape_info.is_empty():
		return piece.shape_info
	var size := pow(maxf(piece.volume, 1e-6), 1.0 / 3.0)
	var points := piece.hull
	if points.size() < 4:
		piece.shape_info = {"center": piece.center, "axes": Basis.IDENTITY, "half": Vector3.ONE * size * 0.5, "size": size}
		return piece.shape_info
	var mean := Vector3.ZERO
	for p in points:
		mean += p
	mean /= float(points.size())
	var xx := 0.0
	var xy := 0.0
	var xz := 0.0
	var yy := 0.0
	var yz := 0.0
	var zz := 0.0
	for p in points:
		var q := p - mean
		xx += q.x * q.x
		xy += q.x * q.y
		xz += q.x * q.z
		yy += q.y * q.y
		yz += q.y * q.z
		zz += q.z * q.z
	var axes := _principal_axes(Basis(Vector3(xx, xy, xz), Vector3(xy, yy, yz), Vector3(xz, yz, zz)))
	# How far it reaches along each axis, from its centre of mass (the hull is around it).
	var low := Vector3.ONE * INF
	var high := -Vector3.ONE * INF
	for p in points:
		var along := Vector3(p.dot(axes.x), p.dot(axes.y), p.dot(axes.z))
		low = low.min(along)
		high = high.max(along)
	var half := ((high - low) * 0.5).max(Vector3.ONE * 0.01)
	# Longest first.
	var order := [0, 1, 2]
	order.sort_custom(func(a: int, b: int) -> bool: return half[a] > half[b])
	var sorted := Basis(axes[order[0]], axes[order[1]], axes[order[0]].cross(axes[order[1]]).normalized())
	piece.shape_info = {
		"center": piece.center,
		"axes": sorted,
		"half": Vector3(half[order[0]], half[order[1]], half[order[2]]),
		"size": size,
	}
	return piece.shape_info


## Orthonormal axes of a symmetric 3x3 matrix (its columns), x along the largest eigenvalue.
static func _principal_axes(m: Basis) -> Basis:
	var first := _dominant(m, Vector3(1.0, 0.31, 0.17).normalized(), Vector3.ZERO)
	var helper := Vector3.UP if absf(first.y) < 0.9 else Vector3.RIGHT
	var second := _dominant(m, (helper - first * helper.dot(first)).normalized(), first)
	return Basis(first, second, first.cross(second).normalized())


## Power iteration: the direction `m` stretches most, kept across `against` (if any).
static func _dominant(m: Basis, start: Vector3, against: Vector3) -> Vector3:
	var v := start
	for i in 24:
		if against != Vector3.ZERO:
			v -= against * v.dot(against)
		var next := m * v
		if next.length_squared() < 1e-24:
			break
		v = next.normalized()
	if against != Vector3.ZERO:
		v -= against * v.dot(against)
	return v.normalized() if v.length_squared() > 1e-12 else start

#endregion

#region Breaking

## The least a fragment of a piece sampled every `spacing` m may hold (m³), at least `least`: a
## smaller one couldn't be shaped even on a grid twice as fine.
static func min_fragment_volume(spacing: float, least: float) -> float:
	return maxf(least, pow(CELLS_ACROSS * FINEST_SHARE * spacing, 3.0))


## Cuts a piece in two along the plane through `point` facing `normal` (piece frame).
## `roughness` (share of its size) roughens the faces; `min_volume` (m³): if one side would hold
## less, there is no split (null).
static func plan_split(piece: TerrainPiece, point: Vector3, normal: Vector3, roughness: float, min_volume: float, rng: RandomNumberGenerator) -> Plan:
	var size := float(shape_of(piece)["size"])
	var plan := Plan.new()
	plan.piece = piece
	var n := normal.normalized()
	plan.seeds = PackedVector3Array([point + n * size, point - n * size])
	_finish(plan, roughness, size, 0.0, rng)
	if plan.count() < 2 or plan.volumes[0] < min_volume or plan.volumes[1] < min_volume:
		return null
	return plan


## Cuts a piece into about `count` fragments, smaller near `focus` (piece frame, where it was
## struck). `grain` (0..1) lines the cuts up with the piece's axes, so it breaks into blocks.
## Fragments that would hold less than `min_volume` (m³) are left out (their matter goes to their
## neighbours). Null if it would not break into at least two.
static func plan_shatter(piece: TerrainPiece, count: int, focus: Vector3, roughness: float, grain: float, min_volume: float, rng: RandomNumberGenerator) -> Plan:
	var shape := shape_of(piece)
	var size: float = shape["size"]
	count = maxi(count, 2)
	var plan := Plan.new()
	plan.piece = piece
	if grain > 0.5:
		plan.seeds = _lattice_seeds(piece, shape, count, grain, rng)
	else:
		plan.seeds = _scattered_seeds(piece, shape, count, focus, rng)
	if plan.seeds.size() < 2:
		return null
	_finish(plan, roughness, size, min_volume, rng)
	return plan if plan.count() >= 2 else null


## Builds fragment `index` of a plan: its shape (sampled from the piece, cut by its planes), its
## centre and its main material. Its volume and mass are its share of the piece's as measured on
## the piece (set by the caller, who knows the totals). Its mesh is not built yet.
static func build_fragment(plan: Plan, index: int) -> TerrainPiece:
	var parent := plan.piece.grid
	var s := plan.spacings[index]
	var box := plan.boxes[index]
	var count := Vector3i((box.size / s).ceil()) + Vector3i.ONE
	var shape := VoxelGrid.new(count, box.position, s)
	var density := shape.density
	var materials := shape.material
	var band := s + plan.rough_amplitude
	# On the parent's own points, its values are read straight from it.
	var aligned := s == parent.spacing
	var base := Vector3i(((box.position - parent.origin) / s).round())
	var parent_density := parent.density
	var parent_material := parent.material
	var psize := parent.size
	var planes := _planes_near(plan.planes[index], box, band)
	var plane_count := planes.size() / 5
	var total := 0.0
	var weighted := Vector3.ZERO
	var by_material: Dictionary[int, float] = {}
	var i := 0
	for y in count.y:
		for z in count.z:
			for x in count.x:
				var p := box.position + Vector3(x, y, z) * s
				var value := -s
				var source := -1
				if aligned:
					var c := base + Vector3i(x, y, z)
					if c.x >= 0 and c.y >= 0 and c.z >= 0 and c.x < psize.x and c.y < psize.y and c.z < psize.z:
						source = (c.y * psize.z + c.z) * psize.x + c.x
						value = parent_density[source]
				else:
					value = parent.sample(p)
				if value <= -s:
					i += 1
					continue
				var rough := NAN
				for k in plane_count:
					var o := k * 5
					var b := planes[o + 3] - (planes[o] * p.x + planes[o + 1] * p.y + planes[o + 2] * p.z)
					if b < band:
						if is_nan(rough):
							rough = plan.roughness_at(p)
						b += planes[o + 4] * rough
					if b < value:
						value = b
						if value <= -s:
							break
				if value > -s:
					value = minf(value, s)
					density[i] = value
					if value > 0.0:
						var kind := parent_material[source] if source >= 0 and parent_density[source] > 0.0 else parent.material_at(p)
						materials[i] = kind
						var share := shape.solid_fraction(value)
						total += share
						weighted += p * share
						by_material[kind] = by_material.get(kind, 0.0) + share
				i += 1
	var fragment := TerrainPiece.new()
	fragment.grid = shape
	fragment.center = weighted / total if total > 0.0 else box.get_center()
	fragment.volume = plan.volumes[index]
	fragment.mass = plan.masses[index]
	var best := 0.0
	fragment.main_material = plan.piece.main_material
	for kind in by_material:
		if by_material[kind] > best:
			best = by_material[kind]
			fragment.main_material = kind
	return fragment


## The planes (5 floats each) that come within `band` of the box: the others leave all of it on
## the fragment's side.
static func _planes_near(planes: PackedFloat32Array, box: AABB, band: float) -> PackedFloat32Array:
	var near := PackedFloat32Array()
	for o in range(0, planes.size(), 5):
		var n := Vector3(planes[o], planes[o + 1], planes[o + 2])
		# The corner of the box furthest towards the plane's other side.
		var corner := box.position + Vector3(box.size.x if n.x > 0.0 else 0.0, box.size.y if n.y > 0.0 else 0.0, box.size.z if n.z > 0.0 else 0.0)
		if planes[o + 3] - n.dot(corner) < band:
			near.append_array(planes.slice(o, o + 5))
	return near


## `count` seeds spread through the matter, crowding near `focus`: the struck side breaks into
## smaller pieces.
static func _scattered_seeds(piece: TerrainPiece, shape: Dictionary, count: int, focus: Vector3, rng: RandomNumberGenerator) -> PackedVector3Array:
	var grid := piece.grid
	var d := grid.density
	var s := grid.spacing
	var size: float = shape["size"]
	var inside := PackedVector3Array()
	var weights := PackedFloat32Array()
	var spread := 2.0 * (0.45 * size) * (0.45 * size)
	var i := 0
	var total := 0.0
	for y in grid.size.y:
		for z in grid.size.z:
			for x in grid.size.x:
				if d[i] > 0.2 * s:
					var p := grid.origin + Vector3(x, y, z) * s
					var w := 0.35 + exp(-p.distance_squared_to(focus) / spread)
					inside.append(p)
					weights.append(w)
					total += w
				i += 1
	var seeds := PackedVector3Array()
	if inside.is_empty():
		return seeds
	var separation := SEED_SEPARATION * size / pow(float(count), 1.0 / 3.0)
	var attempts := 0
	while seeds.size() < count and attempts < count * 30:
		attempts += 1
		var pick := rng.randf() * total
		var k := 0
		while k < inside.size() - 1 and pick > weights[k]:
			pick -= weights[k]
			k += 1
		var candidate := inside[k] + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * s
		var clear := true
		for seed_point in seeds:
			if seed_point.distance_to(candidate) < separation:
				clear = false
				break
		if clear:
			seeds.append(candidate)
	return seeds


## Seeds on a lattice lined up with the piece's axes (jittered less the stronger the grain): the
## cells between them are blocks.
static func _lattice_seeds(piece: TerrainPiece, shape: Dictionary, count: int, grain: float, rng: RandomNumberGenerator) -> PackedVector3Array:
	var half: Vector3 = shape["half"]
	var axes: Basis = shape["axes"]
	var center: Vector3 = shape["center"]
	# Cells per axis in proportion to the extents.
	var per := Vector3i.ONE
	while per.x * per.y * per.z < count:
		var widest := 0
		var best := 0.0
		for a in 3:
			var cell := half[a] / float(per[a])
			if cell > best:
				best = cell
				widest = a
		per[widest] += 1
	var seeds := PackedVector3Array()
	var jitter := (1.0 - grain) * 0.5
	for ix in per.x:
		for iy in per.y:
			for iz in per.z:
				var local := Vector3.ZERO
				for a in 3:
					var k := float([ix, iy, iz][a])
					var cell := 2.0 * half[a] / float(per[a])
					local[a] = -half[a] + cell * (k + 0.5 + rng.randf_range(-jitter, jitter))
				var p := center + axes * local
				if piece.grid.sample(p) > 0.0:
					seeds.append(p)
	return seeds


## Works out the planes between the seeds, measures what each fragment holds (dropping those
## holding less than `min_volume`), their boxes and spacing, and the roughness of their faces.
static func _finish(plan: Plan, roughness: float, size: float, min_volume: float, rng: RandomNumberGenerator) -> void:
	_measure(plan)
	while plan.count() > 1 and min_volume > 0.0:
		var smallest := 0
		for k in plan.count():
			if plan.volumes[k] < plan.volumes[smallest]:
				smallest = k
		if plan.volumes[smallest] >= min_volume:
			break
		plan.seeds.remove_at(smallest)
		_measure(plan)
	var amplitude := roughness * size
	var slope := 0.0
	plan.wave_vectors.clear()
	plan.wave_phases.clear()
	for w in WAVELENGTHS.size():
		var direction := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		if direction.length_squared() < 0.01:
			direction = Vector3.RIGHT
		var k := TAU / maxf(WAVELENGTHS[w] * size, 0.05)
		plan.wave_vectors.append(direction.normalized() * k)
		plan.wave_phases.append(rng.randf() * TAU)
		slope += WAVE_WEIGHTS[w] * k
	plan.rough_amplitude = minf(amplitude, MAX_ROUGH_SLOPE / maxf(slope, 0.001))
	var parent_spacing := plan.piece.grid.spacing
	plan.planes.clear()
	plan.spacings.clear()
	for i in plan.count():
		var own := PackedFloat32Array()
		for k in plan.count():
			if k == i:
				continue
			var n := (plan.seeds[k] - plan.seeds[i]).normalized()
			own.append_array([n.x, n.y, n.z, n.dot((plan.seeds[i] + plan.seeds[k]) * 0.5), 1.0 if i < k else -1.0])
		plan.planes.append(own)
		var across := pow(maxf(plan.volumes[i], 0.0), 1.0 / 3.0)
		var spacing := parent_spacing
		if across < CELLS_ACROSS * parent_spacing:
			spacing = maxf(across / CELLS_ACROSS, parent_spacing * FINEST_SHARE)
		plan.spacings.append(spacing)
		var box := plan.boxes[i].grow(plan.rough_amplitude + spacing)
		if spacing == parent_spacing:
			# On the parent's own points: read, not interpolated.
			var grid := plan.piece.grid
			var low := grid.origin + ((box.position - grid.origin) / spacing).floor() * spacing
			var high := grid.origin + ((box.end - grid.origin) / spacing).ceil() * spacing
			box = AABB(low, high - low)
		plan.boxes[i] = box


## Shares the piece's matter out between the seeds (each point to the nearest), measuring each
## share's volume, mass and box on the piece's own grid.
static func _measure(plan: Plan) -> void:
	var grid := plan.piece.grid
	var d := grid.density
	var m := grid.material
	var s := grid.spacing
	var cell := grid.cell_volume()
	var n := plan.count()
	plan.volumes.resize(n)
	plan.volumes.fill(0.0)
	plan.masses.resize(n)
	plan.masses.fill(0.0)
	var low: Array[Vector3] = []
	var high: Array[Vector3] = []
	for k in n:
		low.append(Vector3.ONE * INF)
		high.append(-Vector3.ONE * INF)
	var seeds := plan.seeds
	var i := 0
	for y in grid.size.y:
		for z in grid.size.z:
			for x in grid.size.x:
				var value := d[i]
				if value > -s:
					var p := grid.origin + Vector3(x, y, z) * s
					var owner := 0
					var nearest := INF
					for k in n:
						var dist := seeds[k].distance_squared_to(p)
						if dist < nearest:
							nearest = dist
							owner = k
					var share := grid.solid_fraction(value) * cell
					plan.volumes[owner] += share
					plan.masses[owner] += share * TerrainMaterials.density_of(m[i])
					low[owner] = low[owner].min(p)
					high[owner] = high[owner].max(p)
				i += 1
	plan.boxes.clear()
	for k in n:
		plan.boxes.append(AABB(low[k], high[k] - low[k]) if low[k].x <= high[k].x else AABB(seeds[k], Vector3.ZERO))

#endregion

#region Denting

## Pushes the surface of `grid` at `at` in along `into` (unit, into the matter): a round dent of
## `radius` (m), `depth` (m) deep in the middle and shallower towards its edge, following the
## surface whatever way it faces. What it pushes away piles up in a rim around it, up to
## RIM_REACH times the radius, until the rim holds as much as the dent took (as far as there is
## ground under it to pile on). Matter below `floor_height` (bedrock) is never moved.
## Nothing more than `max_along` (m) past `at` along `into` is changed: given the far side of the
## struck wall (matter_under()), the dent and its rim stay in that wall, and leave alone the
## surfaces beyond it that face the same way (the inner face of a hollow's far wall).
## Returns "removed" and "added" (m³) and the grid points it changed ("changed").
static func press(grid: VoxelGrid, at: Vector3, into: Vector3, radius: float, depth: float, floor_height: float = -INF, max_along: float = INF) -> Dictionary:
	var result := {"removed": 0.0, "added": 0.0, "changed": PackedInt32Array()}
	if radius <= 0.0 or depth <= 0.0:
		return result
	var u := into.normalized()
	var s := grid.spacing
	var reach := radius * RIM_REACH + s
	var span := grid.point_range(AABB(at - Vector3.ONE * reach, Vector3.ONE * reach * 2.0))
	var first: Vector3i = span[0]
	var last: Vector3i = span[1]
	var d := grid.density
	var m := grid.material
	var rim_width := radius * (RIM_REACH - 1.0)
	var rim := _rim_height(radius, depth)
	var dent_points := PackedInt32Array()
	var dent_values := PackedFloat32Array()
	var rim_points := PackedInt32Array()
	var rim_lateral := PackedFloat32Array()
	var removed := 0.0
	for y in range(first.y, last.y + 1):
		for z in range(first.z, last.z + 1):
			var row := (y * grid.size.z + z) * grid.size.x
			for x in range(first.x, last.x + 1):
				var i := row + x
				var old := d[i]
				var p := grid.origin + Vector3(x, y, z) * s
				var v := p - at
				var along := v.dot(u)
				if along > max_along:
					continue
				var lateral := (v - u * along).length()
				if lateral < radius:
					if old <= -s * 0.999 or p.y < floor_height:
						continue
					var h := depth * (1.0 - (lateral / radius) * (lateral / radius))
					var value := maxf(minf(old, grid.sample(p - u * h)), -s)
					if value < old - 1e-5:
						dent_points.append(i)
						dent_values.append(value)
						removed += grid.solid_fraction(old) - grid.solid_fraction(value)
				elif lateral < radius * RIM_REACH and old < s * 0.999:
					rim_points.append(i)
					rim_lateral.append(lateral)
	# The rim, raised by as much as the dent took (measured, and corrected once if the ground
	# under it isn't flat).
	var rim_values := PackedFloat32Array()
	var rim_materials := PackedByteArray()
	var added := _raise_rim(grid, rim_points, rim_lateral, at, u, radius, rim_width, rim, rim_values, rim_materials)
	if added > 0.0 and removed > 0.0 and absf(added - removed) > removed * 0.1:
		added = _raise_rim(grid, rim_points, rim_lateral, at, u, radius, rim_width, rim * clampf(removed / added, 1.0 / RIM_CORRECTION, RIM_CORRECTION), rim_values, rim_materials)
	var changed := PackedInt32Array()
	for k in dent_points.size():
		d[dent_points[k]] = dent_values[k]
		changed.append(dent_points[k])
	for k in rim_points.size():
		if rim_values[k] > d[rim_points[k]] + 1e-5:
			if d[rim_points[k]] <= 0.0:
				m[rim_points[k]] = rim_materials[k]
			d[rim_points[k]] = rim_values[k]
			changed.append(rim_points[k])
	var cell := grid.cell_volume()
	result["removed"] = removed * cell
	result["added"] = added * cell
	result["changed"] = changed
	return result


## press() on a loose piece's grid (a rock's). Such a grid holds only one point of air around its
## matter, and where matter reaches a grid's outermost points its surface is left open (the mesh
## can be seen through there). So the grid is first grown with air wherever the rim could reach
## that far, and the layers it added but didn't use are dropped afterwards. "changed" holds
## indices in the grid as it is after. Makes no dent (empty result) if the grid would have to grow
## past MAX_LOOSE_POINTS.
static func press_loose(grid: VoxelGrid, at: Vector3, into: Vector3, radius: float, depth: float, max_along: float = INF) -> Dictionary:
	var nothing := {"removed": 0.0, "added": 0.0, "changed": PackedInt32Array()}
	if radius <= 0.0 or depth <= 0.0:
		return nothing
	var u := into.normalized()
	var s := grid.spacing
	var reach := radius * RIM_REACH + s
	# The rim raises a point with the matter up to `lift` along `into` from it, so new matter can
	# only appear within the grid's bounds swept back that far, and within the press's reach.
	var lift := _rim_height(radius, depth) * RIM_CORRECTION
	var bounds := grid.get_bounds()
	var swept := bounds.merge(AABB(bounds.position - u * lift, bounds.size))
	var cube := AABB(at - Vector3.ONE * reach, Vector3.ONE * reach * 2.0)
	if not swept.intersects(cube):
		return nothing
	var region := swept.intersection(cube)
	# Every point that may turn solid keeps at least one point of air beyond it.
	var first := Vector3i(((region.position - grid.origin) / s).ceil())
	var last := Vector3i(((region.end - grid.origin) / s).floor())
	var low := (Vector3i.ONE - first).max(Vector3i.ZERO)
	var high := (last - (grid.size - Vector3i(2, 2, 2))).max(Vector3i.ZERO)
	var grown := grid.size + low + high
	if grown.x * grown.y * grown.z > MAX_LOOSE_POINTS:
		return nothing
	grid.expand(low, high)
	var result := press(grid, at, into, radius, depth, -INF, max_along)
	# Drop the added layers the rim didn't reach, keeping one layer of air beyond the matter.
	var keep_first := Vector3i.ZERO
	var keep_last := grid.size - Vector3i.ONE
	for axis in 3:
		var drop := 0
		while drop < low[axis] and not grid.layer_has_matter(axis, drop + 1):
			drop += 1
		keep_first[axis] = drop
		drop = 0
		while drop < high[axis] and not grid.layer_has_matter(axis, grid.size[axis] - 2 - drop):
			drop += 1
		keep_last[axis] = grid.size[axis] - 1 - drop
	if keep_first != Vector3i.ZERO or keep_last != grid.size - Vector3i.ONE:
		var before := grid.size
		grid.crop(keep_first, keep_last)
		var changed: PackedInt32Array = result["changed"]
		var moved := PackedInt32Array()
		var layer := before.x * before.z
		for i in changed:
			var y := i / layer
			var z := (i - y * layer) / before.x
			var c := Vector3i(i - y * layer - z * before.x, y, z) - keep_first
			if c.x >= 0 and c.y >= 0 and c.z >= 0 and c.x < grid.size.x and c.y < grid.size.y and c.z < grid.size.z:
				moved.append(grid.index(c.x, c.y, c.z))
		result["changed"] = moved
	return result


## The matter of `grid` under `at` along `into` (unit, into the matter): where its surface is (m
## along `into` from `at`, looked for within two grid steps of it) and how thick it is from there
## before the first air (m), looked for up to `limit`. Returns Vector2(surface, thickness); the
## thickness is -1 if there is no matter there, and `limit` if it is at least that thick.
static func matter_under(grid: VoxelGrid, at: Vector3, into: Vector3, limit: float) -> Vector2:
	var u := into.normalized()
	var s := grid.spacing
	var step := s * 0.5
	var t := -2.0 * s
	var before := clampf(grid.sample(at + u * t), -s, s)
	var entry := t if before > 0.0 else NAN
	while is_nan(entry) and t < 2.0 * s:
		var next := clampf(grid.sample(at + u * (t + step)), -s, s)
		if next > 0.0:
			# Next to the grid's edge (or far from the surface) a sample says only "empty": the
			# surface is then put where the solid one says it is (densities are distances).
			entry = t + step * before / (before - next) if before > -s * 0.999 else maxf(t + step - next, t)
		before = next
		t += step
	if is_nan(entry):
		return Vector2(0.0, -1.0)
	var inside := maxf(clampf(grid.sample(at + u * entry), -s, s), 1e-4)
	t = entry
	while t - entry < limit:
		var next := clampf(grid.sample(at + u * (t + step)), -s, s)
		if next <= 0.0:
			var exit := t + step * inside / (inside - next) if next > -s * 0.999 else t + minf(inside, step)
			return Vector2(entry, minf(exit - entry, limit))
		inside = next
		t += step
	return Vector2(entry, limit)


## The height (m) at its crest of the rim around a dent of `radius` and `depth`, for it to hold
## what the dent takes from a flat surface (a sine profile across the ring).
static func _rim_height(radius: float, depth: float) -> float:
	var width := radius * (RIM_REACH - 1.0)
	return PI * radius * radius * depth / (2.0 * (4.0 * radius * width + 2.0 * width * width))


## Works out the rim (raised `height` m at its crest) at the given points without changing the
## grid: their new densities and materials. Returns how much it adds (in cells).
static func _raise_rim(grid: VoxelGrid, points: PackedInt32Array, laterals: PackedFloat32Array, at: Vector3, u: Vector3, radius: float, width: float, height: float, values: PackedFloat32Array, materials: PackedByteArray) -> float:
	var d := grid.density
	var s := grid.spacing
	values.resize(points.size())
	materials.resize(points.size())
	var added := 0.0
	for k in points.size():
		var i := points[k]
		var old := d[i]
		values[k] = old
		materials[k] = grid.material[i]
		var g := height * sin(PI * clampf((laterals[k] - radius) / width, 0.0, 1.0))
		if g <= 0.0:
			continue
		var p := grid.position_of(i)
		var from := p + u * g
		var value := minf(grid.sample(from), s)
		if value > old + 1e-5:
			values[k] = value
			if old <= 0.0:
				var kind := grid.material_at(from)
				materials[k] = kind if kind != TerrainMaterials.AIR else grid.material[i]
			added += grid.solid_fraction(value) - grid.solid_fraction(old)
	return added

#endregion
