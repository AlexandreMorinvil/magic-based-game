class_name TankWater
extends RefCounted
## The water held in a rock's hollow (WaterPocket), simulated: a small height field fixed to the
## rock. Its columns stand along the rock's own "up" (its y axis, as it lay when it was made), in a
## grid over the hollow's footprint along the rock's x and z, about TARGET_CELL m apart and lined
## up with the rock's matter grid. Each column holds water from its floor (the lowest floor of the
## hollow there) up to its surface. Columns outside the hollow are walls: no water goes into them.
## A ring of them goes all round the grid.
##
## A column along a wall is partly stone: only its open share (`open`, 0..1) holds water. Its
## `depth` is the water it holds over a whole column's area (its volume over the column's area), so
## the water moves between columns as between equal ones (and never more than a column holds), and
## its surface stands at its floor + depth / open. So the water's area is the hollow's own, and it
## stands as high in the rock as it would.
##
## The water feels a pull given in the rock's space (gravity, less the rock's acceleration as the
## water feels it): the part along the rock's up holds it down on its floor and drives it from where
## its surface is higher to where it is lower; the part along the floor pushes it across. So it piles
## up on the low side when the rock is tipped, against the back wall when the rock is pulled forward,
## and sloshes back when it stops. It rests as a plane facing against the pull.
## Moving the water is shared with the wave (ShallowWater): velocities on the faces between
## columns, then the water moves, never more out of a column than it holds.
##
## Asleep, it isn't stepped and costs nothing: it falls asleep once its water has hardly moved for
## SLEEP_TIME, and its owner wakes it (wake()) when the pull it feels changes, or water comes in.
##
## The owner holds the true volume: after each step the columns are scaled back to it, so rounding
## never makes or loses water. Drawn by WaterPocket (held_water.gdshader), from textures of its
## columns uploaded after each step (upload()).

## Pull of gravity (m/s²).
const GRAVITY := 9.8
## Columns are about this wide (m), but never more than MAX_COLUMNS along either side (walls
## included): a hollow too wide for that gets wider columns.
const TARGET_CELL := 0.2
const MAX_COLUMNS := 40
## A column's ground at least this high (m) is a wall.
const WALL := 999.0
## A column whose open share is less than this is a wall. (Water pushed into a narrow column along
## a wall raises its surface more, so its waves run faster: at 0.07 they ran faster than a step
## can follow, and rocked to and fro along the walls for seconds after the rest lay still.)
const MIN_OPEN := 0.4
## Water shallower than this (m, over a whole column) doesn't move out of its column.
const DRY := 0.002
## The water slows down: by DAMPING of its speed each second (sloshing dies away over several
## seconds), by SETTLE_DAMPING once it runs no faster than SETTLE_SPEED (m/s) anywhere (the last
## small swaying stops soon, and it falls asleep), and by the floor's drag, FRICTION × speed² /
## depth. It never runs faster than MAX_SPEED (m/s).
const DAMPING := 0.6
const SETTLE_DAMPING := 2.5
const SETTLE_SPEED := 0.05
const FRICTION := 0.015
const MAX_SPEED := 6.0
## The pull along the rock's up is taken as at least this share of gravity (a rock on its side
## would otherwise hold its water with nothing, and its waves stand still).
const MIN_PULL := 0.15
## A step is cut into up to MAX_SUBSTEPS so that a wave crosses at most MAX_COURANT of a column in
## each.
const MAX_COURANT := 0.5
const MAX_SUBSTEPS := 4
## Water running slower than SLEEP_SPEED (m/s) all over for SLEEP_TIME (s) falls asleep.
const SLEEP_SPEED := 0.004
const SLEEP_TIME := 0.5
## Tipped so far that its up points less than this far above the water's level (the y of the up the
## water feels, in the rock's space), the hollow holds no water.
const MIN_UP := 0.05

## Width (m) of a column, columns along x and along z, and where the middle of column (0, 0) is
## (rock space x, z).
var cell := TARGET_CELL
var length := 1
var width := 1
var origin := Vector2.ZERO
## Area (m²) a column stands for: a column's width squared, times a calibration (see
## WaterPocket.room_for()).
var area := TARGET_CELL * TARGET_CELL
## Per column (j * length + i): the water it holds (m, over a whole column), the height of its floor
## (rock space y; WALL for walls), its open share and one over it (0 for walls), and how much of its
## outflow it can give this step. Velocities on the faces (m/s, see ShallowWater).
var depth := PackedFloat32Array()
var floors := PackedFloat32Array()
var open := PackedFloat32Array()
var _inverse_open := PackedFloat32Array()
## Height of each column's surface (rock space y; WALL for walls), worked out at the start of each
## move.
var _surface := PackedFloat32Array()
var u := PackedFloat32Array()
var w := PackedFloat32Array()
var _scale := PackedFloat32Array()
## The columns that can hold water, and each one's floor point (rock space: x, floor, z).
var fluid := PackedInt32Array()
var _points := PackedVector3Array()
## Not being stepped (see SLEEP_TIME), and the pull it felt when it fell asleep (rock space).
var asleep := true
var slept_pull := Vector3.ZERO
## Changed since it was last uploaded.
var dirty := true
## Time (ms) its last step took.
var last_step_ms := 0.0

var _quiet_time := 0.0
var _deepest := 0.0
## The fastest the water ran in the last step (m/s).
var _fastest := INF
## The floor points' heights along an "up" (see _sort_for()), sorted, and the running sums of the
## columns' open shares and of their open shares × heights, in that order.
var _sorted_up := Vector3.ZERO
var _sorted := PackedFloat32Array()
var _open_sums := PackedFloat64Array()
var _sums := PackedFloat64Array()
var _up_y := 1.0
## Its columns as textures, for the shader: depth, floor, open share, flows along x and along z.
var _depth_image: Image
var _u_image: Image
var _w_image: Image
var depth_texture: ImageTexture
var floor_texture: ImageTexture
var open_texture: ImageTexture
var u_texture: ImageTexture
var w_texture: ImageTexture


## Its grid from the columns WaterPocket found in a hollow (see WaterPocket._find_columns()).
static func from_columns(columns: Dictionary) -> TankWater:
	var tank := TankWater.new()
	tank.cell = columns["cell"]
	tank.length = columns["length"]
	tank.width = columns["width"]
	tank.origin = columns["origin"]
	tank.floors = columns["floors"]
	tank.open = columns["open"]
	tank.area = tank.cell * tank.cell
	var count := tank.length * tank.width
	tank.depth.resize(count)
	tank._scale.resize(count)
	tank._inverse_open.resize(count)
	tank._surface.resize(count)
	tank._surface.fill(WALL)
	tank.u.resize((tank.length + 1) * tank.width)
	tank.w.resize(tank.length * (tank.width + 1))
	for c in count:
		if tank.floors[c] < WALL and tank.open[c] >= MIN_OPEN:
			tank.fluid.append(c)
			tank._points.append(Vector3(tank.origin.x + (c % tank.length) * tank.cell, tank.floors[c], tank.origin.y + (c / tank.length) * tank.cell))
			tank._inverse_open[c] = 1.0 / tank.open[c]
		else:
			tank.floors[c] = WALL
			tank.open[c] = 0.0
	tank._depth_image = Image.create_from_data(tank.length, tank.width, false, Image.FORMAT_RF, tank.depth.to_byte_array())
	tank._u_image = Image.create_from_data(tank.length + 1, tank.width, false, Image.FORMAT_RF, tank.u.to_byte_array())
	tank._w_image = Image.create_from_data(tank.length, tank.width + 1, false, Image.FORMAT_RF, tank.w.to_byte_array())
	tank.depth_texture = ImageTexture.create_from_image(tank._depth_image)
	tank.floor_texture = ImageTexture.create_from_image(Image.create_from_data(tank.length, tank.width, false, Image.FORMAT_RF, tank.floors.to_byte_array()))
	tank.open_texture = ImageTexture.create_from_image(Image.create_from_data(tank.length, tank.width, false, Image.FORMAT_RF, tank.open.to_byte_array()))
	tank.u_texture = ImageTexture.create_from_image(tank._u_image)
	tank.w_texture = ImageTexture.create_from_image(tank._w_image)
	return tank

#region Reading it

## Water in its columns (m³), as they hold it now (the owner's volume, give or take rounding).
func get_volume() -> float:
	var sum := 0.0
	for c in fluid:
		sum += depth[c]
	return sum * area


## Height (rock space y) of its water's surface over the point (rock space x, z), or -INF where it
## has none.
func surface_at(x: float, z: float) -> float:
	var i := roundi((x - origin.x) / cell)
	var j := roundi((z - origin.y) / cell)
	if i < 0 or j < 0 or i >= length or j >= width:
		return -INF
	var c := j * length + i
	return floors[c] + depth[c] * _inverse_open[c] if depth[c] > DRY else -INF


## The middle of its water's surface (rock space; each wet column counts as much as its open
## area), or Vector3.INF if it has none.
func mean_surface() -> Vector3:
	var sum := Vector3.ZERO
	var weight := 0.0
	for k in fluid.size():
		var c := fluid[k]
		if depth[c] > DRY:
			var p := _points[k]
			sum += Vector3(p.x, p.y + depth[c] * _inverse_open[c], p.z) * open[c]
			weight += open[c]
	return sum / weight if weight > 0.0 else Vector3.INF


## The box (rock space) its drawing can reach: its columns, from the lowest floor to `top` (the
## highest the water can stand), and a little more.
func get_bounds(top: float) -> AABB:
	var low := INF
	for p in _points:
		low = minf(low, p.y)
	var corner := Vector3(origin.x - cell, low - 0.5, origin.y - cell)
	return AABB(corner, Vector3((length + 1) * cell, maxf(top - low, 0.0) + 1.0, (width + 1) * cell))

#endregion

#region Water in and out

## Lays `volume` m³ of water still in it, its surface a plane facing `up` (rock space): the level
## that holds that much.
func lay(volume: float, up: Vector3) -> void:
	depth.fill(0.0)
	u.fill(0.0)
	w.fill(0.0)
	dirty = true
	if volume <= 0.0 or fluid.is_empty():
		return
	_sort_for(up)
	var level := _level_for(volume)
	var up_y := maxf(_up_y, MIN_UP)
	for k in fluid.size():
		var c := fluid[k]
		depth[c] = maxf((level - up.dot(_points[k])) / up_y, 0.0) * open[c]
	fit_to(volume)
	wake() # (Falls asleep again once it finds it lies still.)


## Most water (m³) it holds with its surface a plane facing `up` (rock space) at `level` (along it).
func capacity(up: Vector3, level: float) -> float:
	_sort_for(up)
	if _up_y <= 0.0:
		return 0.0
	var n := _sorted.bsearch(level)
	return maxf(_open_sums[n] * level - _sums[n], 0.0) * area / _up_y


## `volume` m³ of water comes in, spread over `radius` m round the point (rock space x, z).
func add_at(x: float, z: float, volume: float, radius: float) -> void:
	if volume <= 0.0 or fluid.is_empty():
		return
	var r := maxf(radius, cell * 1.5)
	var weights := PackedFloat32Array()
	weights.resize(fluid.size())
	var total := 0.0
	for k in fluid.size():
		var p := _points[k]
		var d2 := ((p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)) / (r * r)
		if d2 < 1.0:
			weights[k] = (1.0 - d2) * open[fluid[k]]
			total += weights[k]
	if total <= 0.0:
		# It came in over no column (at the edge): the nearest takes it.
		var nearest := 0
		var best := INF
		for k in fluid.size():
			var d := Vector2(_points[k].x - x, _points[k].z - z).length_squared()
			if d < best:
				best = d
				nearest = k
		weights[nearest] = 1.0
		total = 1.0
	for k in fluid.size():
		if weights[k] > 0.0:
			depth[fluid[k]] += volume * weights[k] / total / area
	wake()


## Takes `volume` m³ of water out of the columns nearest the point (rock space x, z), the nearest
## giving most: those within a few columns, further if they don't hold enough. Returns what it took.
func take_near(x: float, z: float, volume: float) -> float:
	if volume <= 0.0 or fluid.is_empty():
		return 0.0
	var reach := cell * 3.0
	for attempt in 6:
		var weights := PackedFloat32Array()
		weights.resize(fluid.size())
		var held := 0.0
		for k in fluid.size():
			var d := Vector2(_points[k].x - x, _points[k].z - z).length()
			if d < reach:
				weights[k] = depth[fluid[k]] * (1.0 - d / reach)
				held += weights[k]
		if held * area >= volume * 1.5 or attempt == 5:
			if held <= 0.0:
				return 0.0
			var share := minf(volume / (held * area), 1.0)
			var taken := 0.0
			for k in fluid.size():
				if weights[k] > 0.0:
					var c := fluid[k]
					var out := minf(weights[k] * share, depth[c])
					depth[c] -= out
					taken += out
			wake()
			return taken * area
		reach *= 2.0
	return 0.0


## Scales its columns so they hold `volume` m³ exactly (rounding in the steps, water taken or added
## elsewhere); clears depths below zero.
func fit_to(volume: float) -> void:
	var sum := 0.0
	var deepest := 0.0
	for c in fluid:
		var d := depth[c]
		if d < 0.0:
			depth[c] = 0.0
		else:
			sum += d
			deepest = maxf(deepest, d * _inverse_open[c])
	_deepest = deepest
	var wanted := volume / area
	if sum <= 0.0:
		if wanted > 0.0 and not fluid.is_empty():
			add_at(_points[0].x, _points[0].z, volume, cell)
		return
	var factor := wanted / sum
	if absf(factor - 1.0) > 1e-6:
		for c in fluid:
			depth[c] *= factor
		_deepest *= factor
	dirty = true

#endregion

#region Stepping

## Wakes it: it steps again.
func wake() -> void:
	asleep = false
	_quiet_time = 0.0
	_fastest = INF
	dirty = true


## One physics step of `dt` s, the water feeling `pull` (m/s², rock space). Then its columns are
## scaled back to `volume` m³ (see fit_to()). Falls asleep once it has hardly moved for SLEEP_TIME.
func step(dt: float, pull: Vector3, volume: float) -> void:
	if asleep or dt <= 0.0:
		return
	var started := Time.get_ticks_usec()
	var g_n := maxf(-pull.y, MIN_PULL * GRAVITY)
	var substeps := clampi(ceili(sqrt(g_n * _deepest) * dt / cell / MAX_COURANT), 1, MAX_SUBSTEPS)
	var part := dt / substeps
	var fastest := 0.0
	for s in substeps:
		fastest = maxf(fastest, _move(part, pull.x, pull.z, g_n))
	fit_to(volume)
	_fastest = fastest
	if fastest < SLEEP_SPEED:
		_quiet_time += dt
		if _quiet_time >= SLEEP_TIME:
			asleep = true
			slept_pull = pull
			u.fill(0.0)
			w.fill(0.0)
	else:
		_quiet_time = 0.0
	dirty = true
	last_step_ms = (Time.get_ticks_usec() - started) / 1000.0


## Moves the water for `dt` s: velocities from the surface's slope (`g_n`, the pull along the rock's
## up) and the pull across (`ax`, `az`), then the water. Returns the fastest velocity (m/s).
func _move(dt: float, ax: float, az: float, g_n: float) -> float:
	var row_faces := length + 1
	var gdt := g_n * dt / cell
	var push_x := ax * dt
	var push_z := az * dt
	var damp := exp(-(SETTLE_DAMPING if _fastest < SETTLE_SPEED else DAMPING) * dt)
	var friction := FRICTION * dt
	var fastest := 0.0
	for c in fluid:
		_surface[c] = floors[c] + depth[c] * _inverse_open[c]
	# Along x: the face between columns i - 1 and i of each row. (The ring of walls is never wet.)
	for j in range(1, width - 1):
		var row := j * length
		var faces := j * row_faces
		for i in range(1, length):
			var a := row + i - 1
			var b := a + 1
			var ha := depth[a]
			var hb := depth[b]
			var f := faces + i
			if ha <= DRY and hb <= DRY:
				u[f] = 0.0
				continue
			var ea := _surface[a]
			var eb := _surface[b]
			# A dry column with its floor above the water beside it takes none, and gives none.
			if (hb <= DRY and floors[b] >= ea) or (ha <= DRY and floors[a] >= eb):
				u[f] = 0.0
				continue
			var v := (u[f] + push_x - gdt * (eb - ea)) * damp
			v /= 1.0 + friction * absf(v) / maxf(ha if v > 0.0 else hb, 0.05)
			v = clampf(v, -MAX_SPEED, MAX_SPEED)
			u[f] = v
			fastest = maxf(fastest, absf(v))
	# Along z: the face between rows j - 1 and j of each column.
	for j in range(1, width):
		var row := j * length
		for i in range(1, length - 1):
			var b := row + i
			var a := b - length
			var ha := depth[a]
			var hb := depth[b]
			if ha <= DRY and hb <= DRY:
				w[b] = 0.0
				continue
			var ea := _surface[a]
			var eb := _surface[b]
			if (hb <= DRY and floors[b] >= ea) or (ha <= DRY and floors[a] >= eb):
				w[b] = 0.0
				continue
			var v := (w[b] + push_z - gdt * (eb - ea)) * damp
			v /= 1.0 + friction * absf(v) / maxf(ha if v > 0.0 else hb, 0.05)
			v = clampf(v, -MAX_SPEED, MAX_SPEED)
			w[b] = v
			fastest = maxf(fastest, absf(v))
	var k := dt / cell
	var lo := Vector2i(1, 1)
	var hi := Vector2i(length - 2, width - 2)
	ShallowWater.limit_outflow(depth, u, w, _scale, length, lo, hi, k, DRY)
	ShallowWater.transfer(depth, u, w, _scale, length, lo, hi, k)
	return fastest

#endregion

#region Levels

## Sorts the floor points by height along `up` (rock space), with the running sums. Nothing to do if
## `up` hasn't changed.
func _sort_for(up: Vector3) -> void:
	if up == _sorted_up and _sorted.size() == _points.size():
		return
	_sorted_up = up
	_up_y = up.y if up.y > MIN_UP else 0.0
	var count := _points.size()
	var pairs: Array[Vector2] = []
	pairs.resize(count)
	for k in count:
		pairs[k] = Vector2(up.dot(_points[k]), open[fluid[k]])
	pairs.sort()
	_sorted.resize(count)
	_open_sums.resize(count + 1)
	_sums.resize(count + 1)
	_open_sums[0] = 0.0
	_sums[0] = 0.0
	for k in count:
		var pair := pairs[k]
		_sorted[k] = pair.x
		_open_sums[k + 1] = _open_sums[k] + pair.y
		_sums[k + 1] = _sums[k] + pair.x * pair.y


## The level (along the sorted up) at which its columns hold `volume` m³.
func _level_for(volume: float) -> float:
	var count := _sorted.size()
	if count == 0:
		return 0.0
	var up_y := maxf(_up_y, MIN_UP)
	var wanted := volume * up_y / area # Σ open × (level - floor) over the columns under the level.
	for n in range(1, count + 1):
		var level := (wanted + _sums[n]) / _open_sums[n]
		if n == count or level <= _sorted[n]:
			return level
	return _sorted[count - 1]

#endregion

#region Drawing

## Uploads its columns to its textures if they changed (plain copies, no loop over them here).
func upload() -> void:
	if not dirty:
		return
	dirty = false
	_depth_image.set_data(length, width, false, Image.FORMAT_RF, depth.to_byte_array())
	depth_texture.update(_depth_image)
	_u_image.set_data(length + 1, width, false, Image.FORMAT_RF, u.to_byte_array())
	u_texture.update(_u_image)
	_w_image.set_data(length, width + 1, false, Image.FORMAT_RF, w.to_byte_array())
	w_texture.update(_w_image)

#endregion
