@tool
class_name VoxelTerrain
extends Node3D
## Ground made of matter instead of a static floor: a VoxelGrid covering the whole arena
## (floor, cliffs, platform, columns...), drawn and collided as chunks that are rebuilt whenever
## the grid changes. Every change is permanent until reset().
##
## - extract() removes a region for good and returns what was removed as a TerrainPiece. The
##   hole and the piece have the same shape, and the piece weighs what was really there.
## - Matter left with no connection to the bedrock (a column cut at its base, the top of a wall
##   cut through) breaks off as a piece too and falls: piece_detached.
## - deposit() puts a piece back into the ground, e.g. a loose rock settling for good.
## - reset() restores the terrain it was built with.
##
## Arena builds it from its layout with setup(). Points below `bedrock_height` are bedrock:
## nothing removes them, and they hold up everything connected to them.

## Matter broke off because nothing held it up: the receiver turns it into a physical object.
signal piece_detached(piece: TerrainPiece)
## Matter too small to become an object crumbled to dust (presentation only).
signal crumbled(at: Vector3, volume: float)

## Chunk size, in grid cells per side. Bigger chunks mean fewer draw calls but slower rebuilds.
const CHUNK_CELLS := 24
## Pieces smaller than this (m³) crumble to dust instead of becoming objects.
const MIN_PIECE_VOLUME := 0.015
## Most points examined when checking whether matter is still held up. A connected mass bigger
## than this is considered held (like the ground itself).
const SUPPORT_SEARCH_LIMIT := 30000
## How far (m) a deposited piece sinks into the ground, so it joins it.
const DEPOSIT_SINK := 0.15
## Most time (ms) spent rebuilding chunks in one go. The chunk where the change happened is
## always rebuilt at once; others touched by it may follow over the next physics frames.
const REBUILD_BUDGET_MS := 6.0

const _UNSEEN := 0
const _SEEN := 1
const _HELD := 2
const _LOOSE := 3

var grid: VoxelGrid
## Matter below this height is bedrock.
var bedrock_height := -INF

var _original_density := PackedFloat32Array()
var _original_material := PackedByteArray()
var _chunk_count := Vector3i.ZERO
var _chunks: Dictionary = {} # Vector3i -> _Chunk
var _dirty: Dictionary[Vector3i, bool] = {}
var _modified: Dictionary[Vector3i, bool] = {}
## Per-point scratch marks for support searches (always cleared after use).
var _marks := PackedByteArray()
var _bedrock_layer := 0
var _wake_query := PhysicsShapeQueryParameters3D.new()
var _wake_box := BoxShape3D.new()


func _init() -> void:
	_wake_query.shape = _wake_box
	_wake_query.collision_mask = PhysicsLayers.OBJECTS


func _physics_process(_delta: float) -> void:
	if not _dirty.is_empty() and not Engine.is_editor_hint():
		_rebuild_dirty(REBUILD_BUDGET_MS, Vector3.INF)


## Uses `new_grid` (filled by the arena layout) as the terrain and builds every chunk.
## reset() returns to this state.
func setup(new_grid: VoxelGrid, bedrock: float) -> void:
	_clear_chunks()
	grid = new_grid
	bedrock_height = bedrock
	_bedrock_layer = ceili((bedrock - grid.origin.y) / grid.spacing)
	_original_density = grid.density.duplicate()
	_original_material = grid.material.duplicate()
	_marks = PackedByteArray()
	_marks.resize(grid.point_count())
	_marks.fill(_UNSEEN)
	var cells := grid.size - Vector3i.ONE
	_chunk_count = Vector3i(ceili(float(cells.x) / CHUNK_CELLS), ceili(float(cells.y) / CHUNK_CELLS), ceili(float(cells.z) / CHUNK_CELLS))
	_dirty.clear()
	_modified.clear()
	for y in _chunk_count.y:
		for z in _chunk_count.z:
			for x in _chunk_count.x:
				_rebuild_chunk(Vector3i(x, y, z))


## Restores the terrain as it was built.
func reset() -> void:
	if grid == null or _modified.is_empty():
		return
	grid.density = _original_density.duplicate()
	grid.material = _original_material.duplicate()
	for key in _modified:
		_dirty[key] = true
	_modified.clear()
	flush()


#region Queries

func is_solid(at: Vector3) -> bool:
	return grid != null and grid.sample(at) > 0.0


## What the matter at a point is made of (TerrainMaterials.AIR if there is none).
func material_at(at: Vector3) -> int:
	return grid.material_at(at) if grid != null else TerrainMaterials.AIR


## Height (m) of the highest surface in the vertical line through (x, z), or -INF if there is no
## matter there.
func get_surface_height(x: float, z: float) -> float:
	if grid == null:
		return -INF
	var bounds := grid.get_bounds()
	var step := grid.spacing * 0.25
	var above := grid.sample(Vector3(x, bounds.end.y, z))
	var y := bounds.end.y - step
	while y > bounds.position.y:
		var value := grid.sample(Vector3(x, y, z))
		if value > 0.0:
			return y + step * value / (value - above)
		above = value
		y -= step
	return -INF


## Solid volume (m³) of the terrain inside a box. Used to check that matter adds up.
func measure_volume(box: AABB) -> float:
	if grid == null:
		return 0.0
	var span := grid.point_range(box)
	var first: Vector3i = span[0]
	var last: Vector3i = span[1]
	var total := 0.0
	for y in range(first.y, last.y + 1):
		for z in range(first.z, last.z + 1):
			var row := (y * grid.size.z + z) * grid.size.x
			for x in range(first.x, last.x + 1):
				total += grid.solid_fraction(grid.density[row + x])
	return total * grid.cell_volume()


## What extract(carve) would take, without changing anything: "volume" (m³), "mass" (kg) and
## "material" (the main TerrainMaterials id).
func measure(carve: TerrainCarve) -> Dictionary:
	if grid == null:
		return {"volume": 0.0, "mass": 0.0, "material": TerrainMaterials.AIR}
	return _carve(carve, false)

#endregion

#region Changing the terrain

## Removes the matter inside `carve` for good and returns it as a piece, with a shape sampled
## every `detail_spacing` metres. Returns null, changing nothing, when there is too little
## matter there. Matter that this leaves without support breaks off (piece_detached).
func extract(carve: TerrainCarve, detail_spacing: float) -> TerrainPiece:
	if grid == null:
		return null
	if float(_carve(carve, false)["volume"]) < MIN_PIECE_VOLUME:
		return null
	# The piece's shape is what was there inside the region, so sample it before carving.
	var piece := _sample_piece(carve, maxf(detail_spacing, 0.04))
	if not piece.build_mesh():
		return null
	var result := _carve(carve, true)
	piece.volume = result["volume"]
	piece.mass = result["mass"]
	piece.main_material = result["material"]
	var changed: PackedInt32Array = result["changed"]
	_mark_points(changed)
	var loose := _break_off_unsupported(changed)
	if loose.is_empty():
		_rebuild_dirty(REBUILD_BUDGET_MS, carve.center)
	else:
		flush() # The terrain must stop drawing what is about to fall as a rock.
	_wake_objects(carve.get_bounds())
	for broken in loose:
		piece_detached.emit(broken)
	return piece


## Puts a piece back into the ground where its object now lies (`xform`: the object's
## transform). It sinks in a little so it joins the ground. Returns false, changing nothing,
## if the result would not be held up (it lies on another object, not on the ground).
func deposit(piece: TerrainPiece, xform: Transform3D) -> bool:
	if grid == null or piece == null or piece.grid == null:
		return false
	var spacing := grid.spacing
	var world_bounds := (xform * piece.get_local_bounds()).grow(spacing)
	world_bounds.position.y -= DEPOSIT_SINK
	var span := grid.point_range(world_bounds)
	var first: Vector3i = span[0]
	var last: Vector3i = span[1]
	var to_piece := xform.affine_inverse()
	var d := grid.density
	var m := grid.material
	var changed := PackedInt32Array()
	var previous := PackedFloat32Array()
	var previous_material := PackedByteArray()
	for y in range(first.y, last.y + 1):
		for z in range(first.z, last.z + 1):
			var row := (y * grid.size.z + z) * grid.size.x
			for x in range(first.x, last.x + 1):
				var i := row + x
				var at := grid.origin + Vector3(x, y, z) * spacing + Vector3.UP * DEPOSIT_SINK
				var source := to_piece * at + piece.center
				var value := clampf(piece.grid.sample(source), -spacing, spacing)
				if value <= d[i]:
					continue
				changed.append(i)
				previous.append(d[i])
				previous_material.append(m[i])
				d[i] = value
				if value > 0.0:
					var source_material := piece.grid.material_at(source)
					m[i] = source_material if source_material != TerrainMaterials.AIR else piece.main_material
	if changed.is_empty():
		return false
	if not _is_held(changed):
		for k in changed.size():
			d[changed[k]] = previous[k]
			m[changed[k]] = previous_material[k]
		return false
	_mark_points(changed)
	_rebuild_dirty(REBUILD_BUDGET_MS, world_bounds.get_center())
	_wake_objects(world_bounds)
	return true


## Rebuilds every chunk changed since the last rebuild, now.
func flush() -> void:
	for key in _dirty.keys():
		_rebuild_chunk(key)
	_dirty.clear()


## Rebuilds changed chunks, nearest to `focus` first (any order if it is not finite), until
## `budget_ms` has been spent. At least one chunk is rebuilt.
func _rebuild_dirty(budget_ms: float, focus: Vector3) -> void:
	var keys := _dirty.keys()
	if focus.is_finite():
		keys.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
			return _chunk_center(a).distance_squared_to(focus) < _chunk_center(b).distance_squared_to(focus))
	var start := Time.get_ticks_usec()
	for key: Vector3i in keys:
		_rebuild_chunk(key)
		_dirty.erase(key)
		if Time.get_ticks_usec() - start > budget_ms * 1000.0:
			break


func _chunk_center(key: Vector3i) -> Vector3:
	return grid.origin + (Vector3(key) + Vector3.ONE * 0.5) * CHUNK_CELLS * grid.spacing

#endregion

#region Carving and pieces

## Subtracts the region from the terrain (when `apply`) or only measures what that would remove.
func _carve(carve: TerrainCarve, apply: bool) -> Dictionary:
	# Points up to one spacing outside the region change too (the surface lies between points),
	# so they must be visited, or the cut is shallower than the region and the chunk lighter.
	var span := grid.point_range(carve.get_bounds().grow(grid.spacing))
	var first: Vector3i = span[0]
	var last: Vector3i = span[1]
	var d := grid.density
	var m := grid.material
	var spacing := grid.spacing
	var cell := grid.cell_volume()
	var volume := 0.0
	var mass := 0.0
	var by_material: Dictionary[int, float] = {}
	var changed := PackedInt32Array()
	for y in range(first.y, last.y + 1):
		for z in range(first.z, last.z + 1):
			var row := (y * grid.size.z + z) * grid.size.x
			for x in range(first.x, last.x + 1):
				var i := row + x
				var old := d[i]
				if old <= -spacing * 0.999:
					continue # Empty air: nothing to take.
				var cut := maxf(-_cut_density(carve, grid.origin + Vector3(x, y, z) * spacing), -spacing)
				if cut >= old:
					continue
				var lost := (grid.solid_fraction(old) - grid.solid_fraction(cut)) * cell
				var kind := m[i]
				volume += lost
				mass += lost * TerrainMaterials.density_of(kind)
				by_material[kind] = by_material.get(kind, 0.0) + lost
				if apply:
					d[i] = cut
					changed.append(i)
	var main := TerrainMaterials.AIR
	var best := 0.0
	for kind in by_material:
		if by_material[kind] > best and kind != TerrainMaterials.AIR:
			best = by_material[kind]
			main = kind
	return {"volume": volume, "mass": mass, "material": main, "changed": changed}


## How far inside the region a point is (m), leaving bedrock out of it.
func _cut_density(carve: TerrainCarve, at: Vector3) -> float:
	return minf(carve.density(at), at.y - bedrock_height)


## The detailed shape of what the region holds: the terrain's matter, cut to the region.
func _sample_piece(carve: TerrainCarve, detail: float) -> TerrainPiece:
	var bounds := carve.get_bounds().grow(detail)
	var count := Vector3i((bounds.size / detail).ceil()) + Vector3i.ONE
	var shape := VoxelGrid.new(count, bounds.position, detail)
	var shape_density := shape.density
	var shape_material := shape.material
	var limit := grid.spacing
	var weighted := Vector3.ZERO
	var total := 0.0
	for y in count.y:
		for z in count.z:
			for x in count.x:
				var at := bounds.position + Vector3(x, y, z) * detail
				var value := clampf(minf(grid.sample(at), _cut_density(carve, at)), -limit, limit)
				var i := shape.index(x, y, z)
				shape_density[i] = value
				if value > 0.0:
					# Deep inside, the nearest grid point is solid; near the surface, look around.
					shape_material[i] = grid.material_at(at) if value < limit * 0.99 else grid.material[_nearest_point(at)]
					var share := shape.solid_fraction(value)
					weighted += at * share
					total += share
	var piece := TerrainPiece.new()
	piece.grid = shape
	piece.center = weighted / total if total > 0.0 else carve.center
	return piece


func _nearest_point(at: Vector3) -> int:
	var g := ((at - grid.origin) / grid.spacing).round()
	return grid.index(clampi(int(g.x), 0, grid.size.x - 1), clampi(int(g.y), 0, grid.size.y - 1), clampi(int(g.z), 0, grid.size.z - 1))


## Looks for matter next to the changed points that is no longer connected to anything held
## up, removes it from the terrain and returns it as pieces.
func _break_off_unsupported(changed: PackedInt32Array) -> Array[TerrainPiece]:
	var pieces: Array[TerrainPiece] = []
	var d := grid.density
	var nx := grid.size.x
	var nz := grid.size.z
	var layer := nx * nz
	var seeds := PackedInt32Array()
	for i in changed:
		if d[i] > 0.0:
			seeds.append(i)
		for n: int in [i - 1, i + 1, i - nx, i + nx, i - layer, i + layer]:
			if n >= 0 and n < d.size() and d[n] > 0.0:
				seeds.append(n)
	var touched := PackedInt32Array()
	for seed_index in seeds:
		if _marks[seed_index] != _UNSEEN or d[seed_index] <= 0.0:
			continue
		var group := PackedInt32Array()
		var held := _search_support(seed_index, group)
		var mark := _HELD if held else _LOOSE
		for i in group:
			_marks[i] = mark
		touched.append_array(group)
		if not held:
			var piece := _detach(group)
			if piece != null:
				pieces.append(piece)
	for i in touched:
		_marks[i] = _UNSEEN
	return pieces


## True if any solid point among `points` is connected to held-up matter.
func _is_held(points: PackedInt32Array) -> bool:
	var d := grid.density
	for i in points:
		if d[i] > 0.0:
			var group := PackedInt32Array()
			var held := _search_support(i, group)
			for k in group:
				_marks[k] = _UNSEEN
			return held
	return false


## Walks through the solid matter connected to `start` (each point it visits goes into `group`,
## marked as seen) until it finds something held up: bedrock, the edge of the grid, matter
## already known to be held, or so much matter that it must be. Searches downwards first.
func _search_support(start: int, group: PackedInt32Array) -> bool:
	var d := grid.density
	var marks := _marks
	var nx := grid.size.x
	var nz := grid.size.z
	var top := grid.size.y - 1
	var layer := nx * nz
	var lowest := maxi(_bedrock_layer, 1)
	var stack := PackedInt32Array([start])
	marks[start] = _SEEN
	group.append(start)
	var neighbours := PackedInt32Array()
	neighbours.resize(6)
	while not stack.is_empty():
		var i := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var y := i / layer
		var rest := i - y * layer
		var z := rest / nx
		var x := rest - z * nx
		if y < lowest or x == 0 or z == 0 or x == nx - 1 or z == nz - 1:
			return true
		if group.size() > SUPPORT_SEARCH_LIMIT:
			return true
		# The point below is pushed last, so it is visited next.
		neighbours[0] = i + layer if y < top else -1
		neighbours[1] = i - 1
		neighbours[2] = i + 1
		neighbours[3] = i - nx
		neighbours[4] = i + nx
		neighbours[5] = i - layer
		for n in neighbours:
			if n < 0 or d[n] <= 0.0:
				continue
			var mark := marks[n]
			if mark == _HELD:
				return true
			if mark == _UNSEEN:
				marks[n] = _SEEN
				group.append(n)
				stack.append(n)
	return false


## Removes a group of points (marked _LOOSE) from the terrain and makes it a piece, or lets it
## crumble if it is too small.
func _detach(group: PackedInt32Array) -> TerrainPiece:
	var d := grid.density
	var m := grid.material
	var spacing := grid.spacing
	var first := grid.size
	var last := Vector3i(-1, -1, -1)
	for i in group:
		var c := grid.coords(i)
		first = first.min(c)
		last = last.max(c)
	# One point of margin all round, so the piece's surface is closed.
	var corner := first - Vector3i.ONE
	var count := last - first + Vector3i(3, 3, 3)
	var shape := VoxelGrid.new(count, grid.point_position(corner.x, corner.y, corner.z), spacing)
	var shape_density := shape.density
	var shape_material := shape.material
	for y in count.y:
		for z in count.z:
			for x in count.x:
				var source := grid.index(corner.x + x, corner.y + y, corner.z + z)
				var i := shape.index(x, y, z)
				if _marks[source] == _LOOSE:
					shape_density[i] = d[source]
					shape_material[i] = m[source]
				elif d[source] <= 0.0:
					shape_density[i] = d[source] # Keeps the surface where it was.
	var cell := grid.cell_volume()
	var volume := 0.0
	var mass := 0.0
	var weighted := Vector3.ZERO
	var by_material: Dictionary[int, float] = {}
	for i in group:
		var share := grid.solid_fraction(d[i]) * cell
		volume += share
		mass += share * TerrainMaterials.density_of(m[i])
		weighted += grid.position_of(i) * share
		by_material[m[i]] = by_material.get(m[i], 0.0) + share
		d[i] = -spacing
	# Empty points next to the removed matter still count part of it: clear them.
	for y in range(first.y - 1, last.y + 2):
		for z in range(first.z - 1, last.z + 2):
			for x in range(first.x - 1, last.x + 2):
				var i := grid.index(x, y, z)
				if d[i] <= 0.0 and d[i] > -spacing and not _has_solid_neighbour(x, y, z):
					var share := grid.solid_fraction(d[i]) * cell
					volume += share
					mass += share * TerrainMaterials.density_of(TerrainMaterials.STONE)
					d[i] = -spacing
	_mark_region(first - Vector3i.ONE, last + Vector3i.ONE)
	var center := weighted / volume if volume > 0.0 else shape.get_bounds().get_center()
	var piece := TerrainPiece.new()
	piece.grid = shape
	piece.center = center
	piece.volume = volume
	piece.mass = mass
	var best := 0.0
	for kind in by_material:
		if by_material[kind] > best:
			best = by_material[kind]
			piece.main_material = kind
	if volume < MIN_PIECE_VOLUME or not piece.build_mesh():
		crumbled.emit(center, volume)
		return null
	return piece


func _has_solid_neighbour(x: int, y: int, z: int) -> bool:
	var d := grid.density
	var i := grid.index(x, y, z)
	var nx := grid.size.x
	var layer := nx * grid.size.z
	return (x > 0 and d[i - 1] > 0.0) or (x < grid.size.x - 1 and d[i + 1] > 0.0) \
		or (z > 0 and d[i - nx] > 0.0) or (z < grid.size.z - 1 and d[i + nx] > 0.0) \
		or (y > 0 and d[i - layer] > 0.0) or (y < grid.size.y - 1 and d[i + layer] > 0.0)

#endregion

#region Chunks

func _mark_points(points: PackedInt32Array) -> void:
	if points.is_empty():
		return
	var first := grid.size
	var last := Vector3i(-1, -1, -1)
	for i in points:
		var c := grid.coords(i)
		first = first.min(c)
		last = last.max(c)
	_mark_region(first, last)


## Flags the chunks whose surface depends on points from `first` to `last` (inclusive). A point
## is a corner of the cells on both sides of it, and a chunk also uses the cells just below its
## own range.
func _mark_region(first: Vector3i, last: Vector3i) -> void:
	var low := (first - Vector3i.ONE).max(Vector3i.ZERO) / CHUNK_CELLS
	var high := ((last + Vector3i.ONE) / CHUNK_CELLS).min(_chunk_count - Vector3i.ONE)
	for y in range(low.y, high.y + 1):
		for z in range(low.z, high.z + 1):
			for x in range(low.x, high.x + 1):
				var key := Vector3i(x, y, z)
				_dirty[key] = true
				_modified[key] = true


func _rebuild_chunk(key: Vector3i) -> void:
	var cell_min := key * CHUNK_CELLS
	var arrays := SurfaceNets.build(grid, cell_min, cell_min + Vector3i.ONE * CHUNK_CELLS)
	var chunk: _Chunk = _chunks.get(key)
	if arrays.is_empty():
		if chunk != null:
			chunk.mesh_instance.queue_free()
			chunk.body.queue_free()
			_chunks.erase(key)
		return
	if chunk == null:
		chunk = _create_chunk(key)
		_chunks[key] = chunk
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	chunk.mesh_instance.mesh = mesh
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(arrays[Mesh.ARRAY_VERTEX])
	chunk.collision.shape = shape


func _create_chunk(key: Vector3i) -> _Chunk:
	var chunk := _Chunk.new()
	var suffix := "%d_%d_%d" % [key.x, key.y, key.z]
	chunk.mesh_instance = MeshInstance3D.new()
	chunk.mesh_instance.name = "Mesh_" + suffix
	chunk.mesh_instance.material_override = GameMaterials.terrain()
	add_child(chunk.mesh_instance)
	chunk.body = StaticBody3D.new()
	chunk.body.name = "Body_" + suffix
	chunk.body.collision_layer = PhysicsLayers.WORLD
	chunk.body.collision_mask = 0
	Surface.tag(chunk.body, Surface.EARTH, true)
	chunk.collision = CollisionShape3D.new()
	chunk.body.add_child(chunk.collision)
	add_child(chunk.body)
	return chunk


func _clear_chunks() -> void:
	for key in _chunks:
		var chunk: _Chunk = _chunks[key]
		chunk.mesh_instance.queue_free()
		chunk.body.queue_free()
	_chunks.clear()


## Wakes the sleeping objects in a box: the ground under them may have changed.
func _wake_objects(box: AABB) -> void:
	if not is_inside_tree() or Engine.is_editor_hint():
		return
	_wake_box.size = box.size + Vector3.ONE * 0.6
	_wake_query.transform = Transform3D(Basis.IDENTITY, box.get_center())
	for hit in get_world_3d().direct_space_state.intersect_shape(_wake_query, 64):
		var body := hit["collider"] as RigidBody3D
		if body != null and not body.freeze:
			body.sleeping = false


class _Chunk:
	var mesh_instance: MeshInstance3D
	var body: StaticBody3D
	var collision: CollisionShape3D

#endregion
