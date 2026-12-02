class_name WaterWave
extends Node3D
## PROTOTYPE (branch prototype/mesh-water). A wave: a big mass of water running over the ground,
## as a height field (the depth of water over the ground in a grid of columns, as WaterField) that
## moves with it. Its grid is a window LENGTH × WIDTH cells of CELL m, lined up with the way it runs:
## when its water nears the window's front, the window moves on by a cell (and the water left at its
## back, sides and in cells it leaves behind goes to the water lying on the terrain). So it costs the
## same however far it runs, and the ground's water (WaterField) never has to carry it.
##
## Each step: the water runs downhill and away from where it is deeper (shallow water: velocities on
## the faces between cells, gravity on the difference of the surface's heights, the ground's drag),
## and moves between cells, never more than a cell holds. For DRIVE_TIME it is driven (the bender
## pushes it): its water is brought to SPEED, faster behind its crest and slower ahead of it
## (GATHER), so it heaps up into a running wave, and kept from spreading sideways. Then it runs on
## freely, slows, spreads and, after FREE_TIME, lies down into the water on the terrain.
## The ground it runs over is the top of what lies on the terrain (WaterField.top_at(): the water's
## surface, or the ground): over the pond it runs on the pond; ground higher than its water stops it
## (it heaps against it and sprays up).
##
## Drawn as a mesh of its columns' tops (liquid_mesh.gdshader with depth from the vertices): leaning
## forward where its front is steep, white there, thrown off as drops (WaterDrops) at its crest.
##
## Not in the prototype: hitting characters and rocks, breaking over (a height field can't fold:
## the lean only suggests it).

## Cell size (m) and the window's size in cells (along the way it runs, across) of a wave the bender
## sends; of water that landed and spreads (a flood: wider, coarser).
const CELL := 0.4
const LENGTH := 40
const WIDTH := 48
const FLOOD_CELL := 0.5
const FLOOD_SIZE := 44
## Depth (m) below which a cell is dry.
const DRY := 0.004
## Driven, its water is brought to SPEED (m/s) at DRIVE_RATE (1/s), GATHER (m/s per m) faster behind
## its crest and slower ahead of it, and its sideways flow is damped at SIDE_HOLD (1/s). Water never
## runs faster than MAX_SPEED.
const SPEED := 7.0
const MAX_SPEED := 12.0
const DRIVE_TIME := 2.6
const DRIVE_RATE := 2.5
const GATHER := 2.5
const SIDE_HOLD := 0.6
## Free for this long (s), it lies down into the water on the terrain.
const FREE_TIME := 3.0
## Drag of the ground on the water: speed lost per second, FRICTION × speed² / depth.
const FRICTION := 0.015
## The window moves on when water is this many cells from its front.
const FRONT_MARGIN := 7
## Drawing: how far (share of the drop to the column ahead) a steep front leans forward, at most
## MAX_LEAN cells.
const LEAN := 0.35
const MAX_LEAN := 0.6
## Drops thrown off: at most SPRAY_RATE a second from a steep front running faster than SPRAY_SPEED
## (m/s), at most WALL_SPRAY_RATE a second up off ground it runs into, SPRAY_VOLUME m³ each.
const SPRAY_RATE := 60.0
const WALL_SPRAY_RATE := 90.0
const SPRAY_SPEED := 4.0
const SPRAY_VOLUME := 0.003
const STEEP := 0.25
## A cell whose ground is at least this high is a wall (outside the water's area).
const WALL := 999.0

## Time (ms) its last physics step took, and its last redraw.
var last_step_ms := 0.0
var last_draw_ms := 0.0

## Where the centre of cell (0, 0) is (y unused), the way it runs, and across (both level).
var _origin := Vector3.ZERO
var _dir := Vector3.FORWARD
var _side := Vector3.RIGHT
## Per cell (i along, j across: j * LENGTH + i): water depth (m) and the ground's top (m).
var _h := PackedFloat32Array()
var _floor := PackedFloat32Array()
## Velocities (m/s) on the faces: _u along (face i of row j between cells i - 1 and i: j * (LENGTH
## + 1) + i), _w across (face j of column i between cells j - 1 and j: j * LENGTH + i).
var _u := PackedFloat32Array()
var _w := PackedFloat32Array()
## Share of each cell's outflow it can give this step.
var _scale := PackedFloat32Array()
var _cell := CELL
var _length := LENGTH
var _width := WIDTH
var _age := 0.0
## How long (s) it is driven (none for water that landed: it just spreads).
var _drive_time := DRIVE_TIME
var _water: WaterField
var _liquids: Liquids
var _discarded := false
var _spray_budget := 0.0
var _wall_budget := 0.0
var _spray_cells := PackedInt32Array()
var _wall_cells := PackedInt32Array()
var _wall_speeds := PackedFloat32Array()
## Water leaving it this step for the water on the terrain.
var _out_points := PackedVector3Array()
var _out_volumes := PackedFloat32Array()
## The wet cells (corners, inclusive; empty when hi < lo).
var _wet_lo := Vector2i.ZERO
var _wet_hi := Vector2i(-1, -1)
var _view: MeshInstance3D
var _mesh: ArrayMesh
var _material: ShaderMaterial
var _indices: Dictionary[Vector2i, PackedInt32Array] = {}
## A physics step changed it since it was last drawn.
var _dirty := true


func _init() -> void:
	name = "WaterWave"
	_mesh = ArrayMesh.new()
	_view = MeshInstance3D.new()
	_view.top_level = true
	_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_view.mesh = _mesh
	_material = GameMaterials.liquid_mesh()
	_material.set_shader_parameter(&"depth_from_vertex", true)
	_view.material_override = _material
	add_child(_view)


func _enter_tree() -> void:
	_liquids = get_parent() as Liquids


## A wave, empty yet, running along `direction` (made level), its window placed so that `at` is
## `placement` of the way along it. Driven, the bender pushes it for DRIVE_TIME; not driven, it is
## water that landed, spreading as it will. Give it water with add_water(), and add it with
## Liquids.add_big().
static func create(water: WaterField, at: Vector3, direction: Vector3, placement := 0.35, driven := true) -> WaterWave:
	var wave := WaterWave.new()
	wave._water = water
	wave._drive_time = DRIVE_TIME if driven else 0.0
	if not driven:
		wave._cell = FLOOD_CELL
		wave._length = FLOOD_SIZE
		wave._width = FLOOD_SIZE
	var length := wave._length
	var width := wave._width
	var cell := wave._cell
	var flat := Vector3(direction.x, 0.0, direction.z)
	wave._dir = flat.normalized() if flat.length_squared() > 1e-6 else Vector3.FORWARD
	wave._side = Vector3(-wave._dir.z, 0.0, wave._dir.x)
	wave._origin = Vector3(at.x, 0.0, at.z) - wave._dir * (length * placement * cell) - wave._side * ((width - 1) * 0.5 * cell)
	wave._h.resize(length * width)
	wave._floor.resize(length * width)
	wave._scale.resize(length * width)
	wave._u.resize((length + 1) * width)
	wave._w.resize(length * (width + 1))
	for j in width:
		for i in length:
			wave._floor[j * length + i] = wave._sample_floor(i, j)
	return wave

#region Reading it

func get_volume() -> float:
	if _discarded:
		return 0.0
	var sum := 0.0
	for h in _h:
		sum += h
	return sum * _cell * _cell


func is_discarded() -> bool:
	return _discarded


## The highest its water stands above the ground (m).
func get_height() -> float:
	var top := 0.0
	for h in _h:
		top = maxf(top, h)
	return top


## Where the middle of its water is.
func get_center() -> Vector3:
	var sum := 0.0
	var at := Vector3.ZERO
	for j in _width:
		for i in _length:
			var h := _h[j * _length + i]
			if h > DRY:
				sum += h
				at += _cell_position(i, j) * h
	return at / sum if sum > 0.0 else _origin


func discard() -> void:
	_discarded = true
	queue_free()

#endregion

#region Water in and out

## `volume` m³ of water arrives at `at`, spread over `radius` m, moving at `velocity`: into the
## cells there (or the water on the terrain, if that is outside its window).
func add_water(at: Vector3, volume: float, radius: float, velocity: Vector3) -> void:
	if volume <= 0.0:
		return
	var rel := at - _origin
	var fi := rel.dot(_dir) / _cell
	var fj := rel.dot(_side) / _cell
	var r := maxf(radius / _cell, 1.0)
	var i0 := clampi(floori(fi - r), 1, _length - 2)
	var i1 := clampi(ceili(fi + r), 1, _length - 2)
	var j0 := clampi(floori(fj - r), 1, _width - 2)
	var j1 := clampi(ceili(fj + r), 1, _width - 2)
	var cells := PackedInt32Array()
	var weights := PackedFloat32Array()
	var total := 0.0
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var c := j * _length + i
			if _floor[c] >= WALL or _floor[c] > at.y + 0.5:
				continue
			var d2 := (Vector2(i, j) - Vector2(fi, fj)).length_squared() / (r * r)
			if d2 > 1.0:
				continue
			var weight := 1.0 - minf(d2, 0.9)
			cells.append(c)
			weights.append(weight)
			total += weight
	if total <= 0.0:
		if _water != null:
			_water.add(at, volume, radius, velocity)
		return
	var along := velocity.dot(_dir)
	var across := velocity.dot(_side)
	var area := _cell * _cell
	var row_faces := _length + 1
	for k in cells.size():
		var c := cells[k]
		var i := c % _length
		var j := c / _length
		var added := volume * weights[k] / total / area
		var before := _h[c]
		_h[c] = before + added
		var share := added / (before + added)
		var f := j * row_faces + i
		_u[f] = lerpf(_u[f], along, share)
		_u[f + 1] = lerpf(_u[f + 1], along, share)
		_w[c] = lerpf(_w[c], across, share)
		_w[c + _length] = lerpf(_w[c + _length], across, share)
	_measure()


## Puts the water of cell c into the water lying on the terrain (at the end of this step).
func _let_out(c: int) -> void:
	var h := _h[c]
	_h[c] = 0.0
	if h <= 0.0:
		return
	var i := c % _length
	var j := c / _length
	var at := _cell_position(i, j)
	at.y = minf(_floor[c], 500.0)
	_out_points.append(at)
	_out_volumes.append(h * _cell * _cell)


func _flush_out() -> void:
	if _out_points.is_empty():
		return
	if _water != null:
		_water.add_to_columns(_out_points, _out_volumes)
	_out_points.clear()
	_out_volumes.clear()


## All of it lies down into the water on the terrain, pushing it on the way it runs (in blocks of
## 3 × 3 cells).
func _lie_down() -> void:
	if _water != null:
		for bj in range(0, _width, 3):
			for bi in range(0, _length, 3):
				var volume := 0.0
				var at := Vector3.ZERO
				var velocity := Vector3.ZERO
				for j in range(bj, mini(bj + 3, _width)):
					for i in range(bi, mini(bi + 3, _length)):
						var c := j * _length + i
						var h := _h[c]
						if h <= 0.0 or _floor[c] >= WALL:
							continue
						var v := h * _cell * _cell
						volume += v
						var p := _cell_position(i, j)
						p.y = _floor[c]
						at += p * v
						velocity += (_dir * (_u[j * (_length + 1) + i] + _u[j * (_length + 1) + i + 1]) + _side * (_w[c] + _w[c + _length])) * 0.5 * v
						_h[c] = 0.0
				if volume > 0.0:
					_water.add(at / volume, volume, _cell * 1.6, velocity / volume)
	for c in _h.size():
		if _h[c] > 0.0:
			_let_out(c)
	_flush_out()
	discard()

#endregion

#region Simulation

## One physics step (Liquids steps it).
func step(dt: float) -> void:
	if _discarded or dt <= 0.0:
		return
	var started := Time.get_ticks_usec()
	_age += dt
	var length := _length
	var row_faces := _length + 1
	var driven := _age < _drive_time
	var drive := minf(DRIVE_RATE * dt, 1.0)
	var hold_side := exp(-SIDE_HOLD * dt) if driven else 1.0
	var gdt := WaterField.GRAVITY * dt / _cell
	var friction := FRICTION * dt
	# The crest: the middle of its water along the way it runs (in cells).
	var crest := 0.0
	if driven:
		var sum := 0.0
		var weighted := 0.0
		for j in range(_wet_lo.y, _wet_hi.y + 1):
			var row := j * length
			for i in range(_wet_lo.x, _wet_hi.x + 1):
				var h := _h[row + i]
				sum += h
				weighted += h * i
		crest = weighted / sum if sum > 0.0 else 0.0
	_spray_cells.clear()
	_wall_cells.clear()
	_wall_speeds.clear()
	# Along the way it runs.
	for j in _width:
		var row := j * length
		var faces := j * row_faces
		for i in range(1, length):
			var a := row + i - 1
			var b := a + 1
			var ha := _h[a]
			var hb := _h[b]
			var f := faces + i
			if ha <= DRY and hb <= DRY:
				_u[f] = 0.0
				continue
			var ea := _floor[a] + ha
			var eb := _floor[b] + hb
			var u := _u[f] - gdt * (eb - ea)
			if driven:
				u += (clampf(SPEED + GATHER * (crest - i) * _cell, 0.0, MAX_SPEED) - u) * drive
			if hb <= DRY and _floor[b] >= ea and u > 0.0:
				if u > SPRAY_SPEED:
					_wall_cells.append(a)
					_wall_speeds.append(u)
				u = 0.0
			elif ha <= DRY and _floor[a] >= eb and u < 0.0:
				u = 0.0
			u /= 1.0 + friction * absf(u) / maxf(ha if u > 0.0 else hb, 0.05)
			u = clampf(u, -MAX_SPEED, MAX_SPEED)
			_u[f] = u
			if u > SPRAY_SPEED and ea - eb > STEEP and ha > 0.3:
				_spray_cells.append(a)
	# Across.
	for j in range(1, _width):
		var row := j * length
		for i in length:
			var b := row + i
			var a := b - length
			var ha := _h[a]
			var hb := _h[b]
			if ha <= DRY and hb <= DRY:
				_w[b] = 0.0
				continue
			var ea := _floor[a] + ha
			var eb := _floor[b] + hb
			var w := (_w[b] - gdt * (eb - ea)) * hold_side
			if hb <= DRY and _floor[b] >= ea and w > 0.0:
				w = 0.0
			elif ha <= DRY and _floor[a] >= eb and w < 0.0:
				w = 0.0
			w /= 1.0 + friction * absf(w) / maxf(ha if w > 0.0 else hb, 0.05)
			_w[b] = clampf(w, -MAX_SPEED, MAX_SPEED)
	# What each cell can give: never more than it holds.
	var k := dt / _cell
	for j in _width:
		var row := j * length
		var faces := j * row_faces
		for i in length:
			var c := row + i
			var h := _h[c]
			if h <= DRY:
				_scale[c] = 1.0
				continue
			var out := (maxf(_u[faces + i + 1], 0.0) - minf(_u[faces + i], 0.0) + maxf(_w[c + length], 0.0) - minf(_w[c], 0.0)) * h * k
			_scale[c] = h / out if out > h else 1.0
	var old := _h.duplicate()
	for j in _width:
		var row := j * length
		var faces := j * row_faces
		for i in range(1, length):
			var u := _u[faces + i]
			if u == 0.0:
				continue
			var a := row + i - 1
			var moved := u * k * (old[a] * _scale[a] if u > 0.0 else old[a + 1] * _scale[a + 1])
			_h[a] -= moved
			_h[a + 1] += moved
	for j in range(1, _width):
		var row := j * length
		for i in length:
			var b := row + i
			var w := _w[b]
			if w == 0.0:
				continue
			var a := b - length
			var moved := w * k * (old[a] * _scale[a] if w > 0.0 else old[b] * _scale[b])
			_h[a] -= moved
			_h[b] += moved
	# Water at the window's back and sides stays behind, on the terrain.
	for j in _width:
		if _h[j * length] > 0.0:
			_let_out(j * length)
	for i in length:
		if _h[i] > 0.0:
			_let_out(i)
		var top := (_width - 1) * length + i
		if _h[top] > 0.0:
			_let_out(top)
	# The window moves on when the water nears its front.
	for s in 2:
		if not _near_front():
			break
		_move_on()
	_measure()
	_throw_spray(dt)
	_flush_out()
	if not driven and (_age > _drive_time + FREE_TIME or _wet_hi.x < _wet_lo.x):
		_lie_down()
	_dirty = true
	last_step_ms = (Time.get_ticks_usec() - started) / 1000.0


func _near_front() -> bool:
	for j in range(maxi(_wet_lo.y, 0), mini(_wet_hi.y, _width - 1) + 1):
		var row := j * _length
		for i in range(_length - FRONT_MARGIN, _length):
			if _h[row + i] > 0.01:
				return true
	return false


## Moves the window on by a cell: its back column's water lies down where it is.
func _move_on() -> void:
	var length := _length
	var row_faces := _length + 1
	for j in _width:
		_let_out(j * length)
	for j in _width:
		var row := j * length
		for i in length - 1:
			_h[row + i] = _h[row + i + 1]
			_floor[row + i] = _floor[row + i + 1]
		_h[row + length - 1] = 0.0
		var faces := j * row_faces
		for i in length:
			_u[faces + i] = _u[faces + i + 1]
		_u[faces + length] = 0.0
	for j in _width + 1:
		var row := j * length
		for i in length - 1:
			_w[row + i] = _w[row + i + 1]
		_w[row + length - 1] = 0.0
	_origin += _dir * _cell
	for j in _width:
		_floor[j * length + length - 1] = _sample_floor(length - 1, j)
	_wet_lo.x = maxi(_wet_lo.x - 1, 0)
	_wet_hi.x -= 1


func _measure() -> void:
	var lo := Vector2i(_length, _width)
	var hi := Vector2i(-1, -1)
	for j in _width:
		var row := j * _length
		for i in _length:
			var h := _h[row + i]
			if h < 0.0:
				_h[row + i] = 0.0
			elif h > DRY:
				lo = Vector2i(mini(lo.x, i), mini(lo.y, j))
				hi = Vector2i(maxi(hi.x, i), maxi(hi.y, j))
	_wet_lo = lo
	_wet_hi = hi


## Drops off a steep front and up off ground it runs into.
func _throw_spray(dt: float) -> void:
	var world := _liquids.get_world() if _liquids != null else null
	var drops: WaterDrops = world.drops if world != null else null
	if drops == null:
		return
	_spray_budget = minf(_spray_budget + SPRAY_RATE * dt, 6.0)
	_wall_budget = minf(_wall_budget + WALL_SPRAY_RATE * dt, 8.0)
	var area := _cell * _cell
	while _spray_budget >= 1.0 and not _spray_cells.is_empty():
		_spray_budget -= 1.0
		var c := _spray_cells[randi() % _spray_cells.size()]
		if _h[c] * area < SPRAY_VOLUME * 2.0:
			continue
		var at := _cell_position(c % _length, c / _length)
		at.y = _floor[c] + _h[c]
		var u := _u[(c / _length) * (_length + 1) + c % _length + 1]
		var velocity := _dir * u * randf_range(0.75, 1.05) + Vector3.UP * randf_range(1.5, 4.0) + _side * randf_range(-1.2, 1.2)
		if drops.emit(at + _dir * _cell * 0.5, velocity, SPRAY_VOLUME):
			_h[c] -= SPRAY_VOLUME / area
	if _wall_cells.is_empty():
		return
	var strongest := 0
	for n in _wall_cells.size():
		if _wall_speeds[n] > _wall_speeds[strongest]:
			strongest = n
	if _liquids != null:
		var c := _wall_cells[strongest]
		var at := _cell_position(c % _length, c / _length)
		at.y = _floor[c] + _h[c] * 0.5
		_liquids.splash(at, -_dir, minf(_h[c] * area * 8.0, 1.0), _wall_speeds[strongest], false)
	while _wall_budget >= 1.0:
		_wall_budget -= 1.0
		var n := randi() % _wall_cells.size()
		var c := _wall_cells[n]
		if _h[c] * area < SPRAY_VOLUME * 2.0:
			continue
		var u := _wall_speeds[n]
		var at := _cell_position(c % _length, c / _length)
		at.y = _floor[c] + _h[c] * randf()
		var velocity := Vector3.UP * u * randf_range(0.6, 1.15) - _dir * u * randf_range(0.0, 0.3) + _side * randf_range(-1.5, 1.5)
		if drops.emit(at, velocity, SPRAY_VOLUME):
			_h[c] -= SPRAY_VOLUME / area


func _cell_position(i: int, j: int) -> Vector3:
	return _origin + _dir * (i * _cell) + _side * (j * _cell)


func _sample_floor(i: int, j: int) -> float:
	if _water == null:
		return 0.0
	var top := _water.top_at(_cell_position(i, j))
	return WALL if top >= WALL else top

#endregion

#region Drawing

func _process(_delta: float) -> void:
	if _discarded or _wet_hi.x < _wet_lo.x:
		_view.visible = false
		return
	_view.visible = true
	if not _dirty:
		return # (It moves on physics steps: no new mesh between them.)
	_dirty = false
	var started := Time.get_ticks_usec()
	# The wet cells and two around (the blur below reaches one beyond the water, and the ring past
	# that is drawn dry, under the ground).
	var i0 := maxi(_wet_lo.x - 2, 0)
	var i1 := mini(_wet_hi.x + 2, _length - 1)
	var j0 := maxi(_wet_lo.y - 2, 0)
	var j1 := mini(_wet_hi.y + 2, _width - 1)
	var ni := i1 - i0 + 1
	var nj := j1 - j0 + 1
	if ni < 2 or nj < 2:
		_view.visible = false
		return
	var count := ni * nj
	# The depth drawn: each cell's blurred with its neighbours' (3 × 3), so that the edge of the
	# water is a ramp over a cell, not a cliff following the cells' steps.
	var drawn := PackedFloat32Array()
	drawn.resize(count)
	for j in nj:
		var y := j0 + j
		for i in ni:
			var x := i0 + i
			var sum := 0.0
			for dy in range(-1, 2):
				var yy := y + dy
				if yy < 0 or yy >= _width:
					continue
				var row := yy * _length
				for dx in range(-1, 2):
					var xx := x + dx
					if xx < 0 or xx >= _length:
						continue
					sum += _h[row + xx] * (4.0 if dx == 0 and dy == 0 else 2.0 if dx == 0 or dy == 0 else 1.0)
			drawn[j * ni + i] = sum / 16.0
	# The tops: the water's surface, or, dry, just under the ground (under the water next to it
	# where the ground is higher: a wall it lies against).
	var tops := PackedFloat32Array()
	tops.resize(count)
	for j in nj:
		for i in ni:
			var c := (j0 + j) * _length + i0 + i
			var h := drawn[j * ni + i]
			if h > DRY:
				tops[j * ni + i] = _floor[c] + h
				continue
			var near := -INF
			for o: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var x := i0 + i + o.x
				var y := j0 + j + o.y
				if x < 0 or y < 0 or x >= _length or y >= _width:
					continue
				var other := y * _length + x
				if _h[other] > DRY:
					near = maxf(near, _floor[other] + _h[other])
			var ground := _floor[c]
			tops[j * ni + i] = (minf(ground, near) if near > -INF else minf(ground, 500.0)) - 0.05
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	positions.resize(count)
	normals.resize(count)
	colors.resize(count)
	# A steep front running fast leans forward and is white: worked out per point, then blurred with
	# its neighbours (as the depth), so a front leans and foams as one, not point by point.
	var leans := PackedFloat32Array()
	var foams := PackedFloat32Array()
	leans.resize(count)
	foams.resize(count)
	for j in nj:
		for i in ni:
			var k := j * ni + i
			if drawn[k] <= 0.1 or i >= ni - 1 or drawn[k + 1] <= 0.05:
				continue
			var drop := tops[k] - tops[k + 1]
			var u := _u[(j0 + j) * (_length + 1) + i0 + i + 1]
			if drop > 0.15 and u > 0.0:
				leans[k] = minf(LEAN * drop, MAX_LEAN * _cell) * clampf(u / SPEED, 0.0, 1.0)
				foams[k] = clampf((drop - 0.2) / 0.6, 0.0, 1.0) * clampf(u / 5.0, 0.0, 1.0)
	var low := INF
	var high := -INF
	for j in nj:
		for i in ni:
			var k := j * ni + i
			var top := tops[k]
			var h := drawn[k]
			var along := tops[k + 1] - tops[k - 1] if i > 0 and i < ni - 1 else (tops[k + 1] - top) * 2.0 if i < ni - 1 else (top - tops[k - 1]) * 2.0
			var across := tops[k + ni] - tops[k - ni] if j > 0 and j < nj - 1 else (tops[k + ni] - top) * 2.0 if j < nj - 1 else (top - tops[k - ni]) * 2.0
			var normal := (Vector3.UP * (2.0 * _cell) - _dir * along - _side * across).normalized()
			var lean := 0.0
			var foam := 0.0
			if h > DRY:
				var weight := 0.0
				for dj in range(-1, 2):
					var y := j + dj
					if y < 0 or y >= nj:
						continue
					for di in range(-1, 2):
						var x := i + di
						if x < 0 or x >= ni:
							continue
						var w := 4.0 if di == 0 and dj == 0 else 2.0 if di == 0 or dj == 0 else 1.0
						lean += leans[y * ni + x] * w
						foam += foams[y * ni + x] * w
						weight += w
				lean /= weight
				foam /= weight
			var at := _cell_position(i0 + i, j0 + j) + _dir * lean
			at.y = top
			positions[k] = at
			normals[k] = normal
			colors[k] = Color(h, foam, 0.0, clampf(h / 0.05, 0.0, 1.0))
			low = minf(low, top)
			high = maxf(high, top)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = _grid_indices(ni, nj)
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var corner_a := _cell_position(i0, j0)
	var corner_b := _cell_position(i1, j1)
	var box := AABB(corner_a.min(corner_b), Vector3.ZERO).expand(corner_a.max(corner_b))
	box.position.y = low - 0.5
	box.size.y = high - low + 1.0
	_view.custom_aabb = box.grow(_cell * 2.0)
	last_draw_ms = (Time.get_ticks_usec() - started) / 1000.0


## Triangles of a grid of ni × nj points (clockwise seen from above: Godot's front faces).
func _grid_indices(ni: int, nj: int) -> PackedInt32Array:
	var key := Vector2i(ni, nj)
	if _indices.has(key):
		return _indices[key]
	var indices := PackedInt32Array()
	for j in nj - 1:
		for i in ni - 1:
			var a := j * ni + i
			indices.append_array([a, a + 1, a + ni, a + 1, a + ni + 1, a + ni])
	_indices[key] = indices
	return indices

#endregion
