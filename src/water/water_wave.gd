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
## pushes it): its water is brought to drive_speed (SPEED) along its heading, faster behind its crest
## and slower ahead of it (GATHER), so it heaps up into a running wave, and kept from spreading
## sideways. Then it runs on freely, slows, spreads and, after FREE_TIME, lies down into the water on
## the terrain (a few blocks of cells a step, the shallowest first).
##
## Steering: while it is driven, its bender can turn it (steer()): its heading turns towards the way
## asked at TURN_RATE at most. Its window keeps the way it was made in (its cells don't turn); the
## drive pushes its water along the heading across the cells, its crest gathers across the heading,
## and the window moves on towards whichever of its edges the heading runs at.
## The ground it runs over is the top of what lies on the terrain (WaterField.top_at(): the water's
## surface, or the ground): over the pond it runs on the pond; ground higher than its water stops it
## (it heaps against it and sprays up).
##
## Drawn as a grid mesh with a vertex per cell (liquid_mesh.gdshader, height_field on): after each
## physics step its cells are uploaded as float textures (depth, ground, velocity), and the shader
## lifts each vertex to its cell's surface, leaning it forward where its front is steep, white there.
## Drops (WaterDrops) are thrown off at its crest.
##
## Bodies in its water (each step, before its water moves: _feel_bodies()):
## - A rock at least BLOCK_SIZE across takes the cells it stands in: their ground is its top there,
##   so the water heaps against it and runs round it (or over it, if it is low). The water's weight
##   against its sides pushes it.
## - Smaller rocks and characters stand in the water, which drags them along (WaterPush) and loses
##   what it gives them. Strong enough, it knocks a character off its feet and carries it off, and
##   its front strikes it (a Hit that knocks it back without hurting it).
## - Water held by a bender (a LiquidShell wall) standing in its way takes in the water that runs into
##   it (give_to(), from Liquids): none goes through it, nor under it unless it is held off the ground.
##
## Not in the prototype: breaking over (a height field can't fold: the lean only suggests it).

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
## Free for this long (s), it lies down into the water on the terrain: standing still, it gives
## LIE_DOWN_BLOCKS blocks of 3 × 3 cells a step to it, the shallowest first (all at once, the
## water on the terrain took 20 to 30 ms to take them; 12 a step cost about 0.7 ms, and a 59 m³
## flood lies down in a quarter of a second).
const FREE_TIME := 3.0
const LIE_DOWN_BLOCKS := 12
## The ground is read only round its water: this many cells beyond its wet cells (the drawing of a
## cell looks up to 5 cells away). Reading it all at once, a flood's 44 × 44 cells, took 3 to 50 ms
## (the water on the terrain reads its own ground from the terrain the first time it is asked).
const GROUND_REACH := 5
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
## A rock (or other physical object) at least BLOCK_SIZE (m) across, both ways, takes the cells
## where it stands at least BLOCK_HEIGHT (m) over their ground. Smaller ones only stand in the water.
const BLOCK_SIZE := 0.8
const BLOCK_HEIGHT := 0.1
## Water pushing a character hard enough to knock it off its feet (WaterPush.FOOTING_FORCE) strikes
## it too: the momentum of the water within HIT_REACH (m) of it, closing on it, makes a Hit that
## knocks it back without hurting it. Once each HIT_COOLDOWN (s) for the same character.
const HIT_REACH := 0.9
const HIT_COOLDOWN := 1.0
## The character who sent it isn't pushed by it for this long (s) after it starts.
const SENDER_CLEAR := 1.0
## Steered, its heading turns at most this fast (radians a second: 55 degrees).
const TURN_RATE := 0.96
## The window moves on towards an edge only when the heading runs at it by at least this much (the
## heading's share along the edge's way: 0.3 is up to about 72 degrees off it).
const HEADING_REACH := 0.3
## While its ground is being read again (see refresh_ground()), this many rows of the cells read are
## read again each step.
const REFRESH_ROWS := 2

## Who sent it: not pushed by it for SENDER_CLEAR.
var sender: GameCharacter = null
## How fast (m/s) it is driven: SPEED, unless its bender is still raising it (see
## WaterBendingAbility: it comes up to speed as it rises out of a pond).
var drive_speed := SPEED
## Time (ms) its last physics step took, and its last redraw.
var last_step_ms := 0.0
var last_draw_ms := 0.0
## Bodies (characters, rocks) its water pushed in its last step, cells rocks took, and the time
## (ms) finding and pushing them took (part of last_step_ms).
var last_bodies := 0
var last_blocked := 0
var last_bodies_ms := 0.0

## Where the centre of cell (0, 0) is (y unused), the way it runs, and across (both level).
var _origin := Vector3.ZERO
var _dir := Vector3.FORWARD
var _side := Vector3.RIGHT
## Per cell (i along, j across: j * LENGTH + i): water depth (m), the ground's top (m) its water lies
## on (a rock's top where one takes the cell), and the ground's top as read (without rocks).
var _h := PackedFloat32Array()
var _floor := PackedFloat32Array()
var _ground := PackedFloat32Array()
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
## How long (s) it is driven (none for water that landed: it just spreads), and for how long its
## sender isn't pushed by it.
var _drive_time := DRIVE_TIME
var _sender_clear := SENDER_CLEAR
## The way it is driven (level, unit; its window's way at first), the way its bender steers it to
## (ZERO: none), and the middle of its water (world space, level; found while it is driven).
var _heading := Vector3.FORWARD
var _steer_to := Vector3.ZERO
var _middle := Vector3.ZERO
## Seconds its ground under water is still being read again (refresh_ground()), and the next row.
var _refresh_left := 0.0
var _refresh_row := 0
var _water: WaterField
var _liquids: Liquids
var _discarded := false
var _spray_budget := 0.0
var _wall_budget := 0.0
## Cells this step whose steep front throws drops, and cells whose water runs into higher ground: how
## fast, and which way (world space, level, unit).
var _spray_cells := PackedInt32Array()
var _spray_speeds := PackedFloat32Array()
var _spray_dirs := PackedVector3Array()
var _wall_cells := PackedInt32Array()
var _wall_speeds := PackedFloat32Array()
var _wall_dirs := PackedVector3Array()
## Water leaving it this step for the water on the terrain.
var _out_points := PackedVector3Array()
var _out_volumes := PackedFloat32Array()
## The wet cells (corners, inclusive; empty when hi < lo; it may hold a few dry ones too), and the
## deepest water in them (m).
var _wet_lo := Vector2i.ZERO
var _wet_hi := Vector2i(-1, -1)
var _deepest := 0.0
## The wet cells and those next to them, as the last step found them (see step()).
var _near_lo := Vector2i.ZERO
var _near_hi := Vector2i(-1, -1)
## The lowest and highest ground (m) it has sampled (walls aside), for its drawing's bounds.
var _floor_low := INF
var _floor_high := -INF
## The cells whose ground has been read (corners, inclusive; none when hi < lo). The others' are
## WALL until read.
var _read_lo := Vector2i.ZERO
var _read_hi := Vector2i(-1, -1)
## Lying down: the blocks (of 3 × 3 cells, by index: row of blocks × blocks per row + block) still
## to give to the water on the terrain, the next first.
var _lying := false
var _blocks := PackedInt32Array()
var _view: MeshInstance3D
var _material: ShaderMaterial
## Its cells for the shader, one float per texel: depth (_h), ground (_floor), velocity along (_u)
## and across (_w).
var _depth_image: Image
var _floor_image: Image
var _flow_image: Image
var _across_image: Image
var _depth_texture: ImageTexture
var _floor_texture: ImageTexture
var _flow_texture: ImageTexture
var _across_texture: ImageTexture
## A physics step changed it since it was last drawn; the ground changed too (the window moved).
var _dirty := true
var _floor_dirty := true
## The cells rocks take this step, and those they took the step before (as a set).
var _blocked := PackedInt32Array()
var _blocked_before: Dictionary[int, bool] = {}
## The cells each rock (instance id) took, kept while neither it nor the window moves: [its
## transform, the window's origin, its cells (PackedInt32Array), their tops (PackedFloat32Array)].
var _rock_cells: Dictionary[int, Array] = {}
## Seconds before each character (instance id) can be struck again.
var _hit_cooldowns: Dictionary[int, float] = {}
## How hard (N) the water pushed each character (instance id) this step and the step before: its
## front strikes once the push stops growing (the front has come).
var _forces: Dictionary[int, float] = {}
var _forces_before: Dictionary[int, float] = {}
## The water round a body as _sample_water() last found it: the cells looked at (corners,
## inclusive), its mass (kg) at the body's height, its mean velocity (m/s), the highest it
## stands against the body (m) and its highest surface (m). And what _closing_momentum() needs: the middle looked round (in
## cells), how far (cells), and the body's bottom and top (m).
var _sampled_lo := Vector2i.ZERO
var _sampled_hi := Vector2i(-1, -1)
var _sampled_mass := 0.0
var _sampled_velocity := Vector3.ZERO
var _sampled_wetted := 0.0
var _sampled_surface := -INF
var _sampled_middle := Vector2.ZERO
var _sampled_reach := 0.0
var _sampled_bottom := 0.0
var _sampled_top := 0.0


func _init() -> void:
	name = "WaterWave"
	_view = MeshInstance3D.new()
	_view.top_level = true
	_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_view.visible = false
	_material = GameMaterials.liquid_mesh()
	_material.set_shader_parameter(&"height_field", true)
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
	wave._heading = wave._dir
	wave._middle = Vector3(at.x, 0.0, at.z)
	wave._origin = Vector3(at.x, 0.0, at.z) - wave._dir * (length * placement * cell) - wave._side * ((width - 1) * 0.5 * cell)
	wave._h.resize(length * width)
	wave._floor.resize(length * width)
	wave._floor.fill(WALL)
	wave._ground.resize(length * width)
	wave._ground.fill(WALL)
	wave._scale.resize(length * width)
	wave._u.resize((length + 1) * width)
	wave._w.resize(length * (width + 1))
	wave._setup_drawing()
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
	if _lying and _water != null:
		_water.add(at, volume, radius, velocity) # (It is giving its own water to it already.)
		return
	var rel := at - _origin
	var fi := rel.dot(_dir) / _cell
	var fj := rel.dot(_side) / _cell
	var r := maxf(radius / _cell, 1.0)
	var i0 := clampi(floori(fi - r), 1, _length - 2)
	var i1 := clampi(ceili(fi + r), 1, _length - 2)
	var j0 := clampi(floori(fj - r), 1, _width - 2)
	var j1 := clampi(ceili(fj + r), 1, _width - 2)
	_read_ground(Vector2i(i0, j0) - Vector2i.ONE * GROUND_REACH, Vector2i(i1, j1) + Vector2i.ONE * GROUND_REACH)
	var cells := PackedInt32Array()
	var weights := PackedFloat32Array()
	var total := 0.0
	var inverse_r2 := 1.0 / (r * r)
	var highest := at.y + 0.5
	for j in range(j0, j1 + 1):
		var dj := j - fj
		for i in range(i0, i1 + 1):
			var c := j * _length + i
			var ground := _floor[c]
			if ground >= WALL or ground > highest:
				continue
			var di := i - fi
			var d2 := (di * di + dj * dj) * inverse_r2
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
		_deepest = maxf(_deepest, before + added)
	# The cells it went into join the wet ones (no need to look through them all).
	if _wet_hi.x < _wet_lo.x:
		_wet_lo = Vector2i(i0, j0)
		_wet_hi = Vector2i(i1, j1)
	else:
		_wet_lo = _wet_lo.min(Vector2i(i0, j0))
		_wet_hi = _wet_hi.max(Vector2i(i1, j1))


## Puts the water of cell c into the water lying on the terrain (at the end of this step).
func _let_out(c: int) -> void:
	var h := _h[c]
	_h[c] = 0.0
	if h <= 0.0:
		return
	var i := c % _length
	var j := c / _length
	var at := _cell_position(i, j)
	at.y = minf(_ground[c], 500.0)
	_out_points.append(at)
	_out_volumes.append(h * _cell * _cell)


func _flush_out() -> void:
	if _out_points.is_empty():
		return
	if _water != null:
		_water.add_to_columns(_out_points, _out_volumes)
	_out_points.clear()
	_out_volumes.clear()


## It starts lying down into the water on the terrain: its blocks of 3 × 3 cells with water, the
## shallowest first (its thin edges go first, its deepest water last).
func _start_lying_down() -> void:
	_lying = true
	var blocks_across := ceili(_length / 3.0)
	var order: Array[Vector2] = [] # (Its water, block.)
	for bj in range(floori(maxi(_wet_lo.y, 0) / 3.0) * 3, _wet_hi.y + 1, 3):
		for bi in range(floori(maxi(_wet_lo.x, 0) / 3.0) * 3, _wet_hi.x + 1, 3):
			var sum := 0.0
			for j in range(bj, mini(bj + 3, _width)):
				for i in range(bi, mini(bi + 3, _length)):
					sum += _h[j * _length + i]
			if sum > 0.0:
				order.append(Vector2(sum, (bj / 3) * blocks_across + bi / 3))
	order.sort()
	_blocks.clear()
	for k in range(order.size() - 1, -1, -1):
		_blocks.append(int(order[k].y)) # (The last is given first.)


## Gives up to `count` of its blocks to the water on the terrain, pushing it on the way they run.
## With none left, it lets out what is left (thin water outside the blocks) and goes.
func _lie_down_some(count: int) -> void:
	var blocks_across := ceili(_length / 3.0)
	while count > 0 and not _blocks.is_empty():
		count -= 1
		var block := _blocks[_blocks.size() - 1]
		_blocks.resize(_blocks.size() - 1)
		var bi := (block % blocks_across) * 3
		var bj := (block / blocks_across) * 3
		var volume := 0.0
		var at := Vector3.ZERO
		var velocity := Vector3.ZERO
		for j in range(bj, mini(bj + 3, _width)):
			for i in range(bi, mini(bi + 3, _length)):
				var c := j * _length + i
				var h := _h[c]
				if h <= 0.0 or _ground[c] >= WALL:
					continue
				var v := h * _cell * _cell
				volume += v
				var p := _cell_position(i, j)
				p.y = _ground[c]
				at += p * v
				velocity += (_dir * (_u[j * (_length + 1) + i] + _u[j * (_length + 1) + i + 1]) + _side * (_w[c] + _w[c + _length])) * 0.5 * v
				_h[c] = 0.0
		if volume > 0.0 and _water != null:
			_water.add(at / volume, volume, _cell * 1.6, velocity / volume)
		elif volume > 0.0:
			for j in range(bj, mini(bj + 3, _width)):
				for i in range(bi, mini(bi + 3, _length)):
					_let_out(j * _length + i)
	if not _blocks.is_empty():
		return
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
	if _lying:
		# It stands still while it lies down.
		_lie_down_some(LIE_DOWN_BLOCKS)
		_dirty = true
		last_step_ms = (Time.get_ticks_usec() - started) / 1000.0
		return
	var bodies_started := Time.get_ticks_usec()
	_feel_bodies(dt)
	last_bodies_ms = (Time.get_ticks_usec() - bodies_started) / 1000.0
	var length := _length
	var row_faces := _length + 1
	var driven := _age < _drive_time
	if driven:
		_turn(dt)
	if _refresh_left > 0.0:
		_refresh_left -= dt
		_refresh_some_ground()
	# The heading in the window's axes: the drive brings the faces along it (hx: along the window's
	# way) to the drive's speed at DRIVE_RATE, and holds those across it at SIDE_HOLD; a face part
	# along and part across, in between.
	var hx := _heading.dot(_dir)
	var hz := _heading.dot(_side)
	var speed := drive_speed
	var drive := minf((DRIVE_RATE * hx * hx + SIDE_HOLD * hz * hz) * dt, 1.0)
	var hold_side := exp(-(DRIVE_RATE * hz * hz + SIDE_HOLD * hx * hx) * dt) if driven else 1.0
	var gdt := WaterField.GRAVITY * dt / _cell
	var friction := FRICTION * dt
	# The crest: the middle of its water along the heading (in cells).
	var crest := 0.0
	if driven:
		var sum := 0.0
		var weighted := 0.0
		var sum_i := 0.0
		var sum_j := 0.0
		for j in range(_wet_lo.y, _wet_hi.y + 1):
			var row := j * length
			var along_j := j * hz
			var row_sum := 0.0
			for i in range(_wet_lo.x, _wet_hi.x + 1):
				var h := _h[row + i]
				row_sum += h
				weighted += h * (i * hx + along_j)
				sum_i += h * i
			sum += row_sum
			sum_j += row_sum * j
		crest = weighted / sum if sum > 0.0 else 0.0
		if sum > 0.0:
			_middle = _cell_position(0, 0) + _dir * (sum_i / sum * _cell) + _side * (sum_j / sum * _cell)
	_spray_cells.clear()
	_spray_speeds.clear()
	_spray_dirs.clear()
	_wall_cells.clear()
	_wall_speeds.clear()
	_wall_dirs.clear()
	# The cells looked at: water moves at most a cell a step, so only the wet cells and those next to
	# them can change; and those the last step looked at, so a face it left moving between cells
	# that have since dried is stopped (as it would be if every cell were looked at).
	var near_lo := Vector2i(maxi(_wet_lo.x - 1, 0), maxi(_wet_lo.y - 1, 0))
	var near_hi := Vector2i(mini(_wet_hi.x + 1, length - 1), mini(_wet_hi.y + 1, _width - 1))
	var lo := near_lo
	var hi := near_hi
	if _near_hi.x >= _near_lo.x:
		if near_hi.x >= near_lo.x:
			lo = near_lo.min(_near_lo)
			hi = near_hi.max(_near_hi)
		else:
			lo = _near_lo
			hi = _near_hi
	_near_lo = near_lo
	_near_hi = near_hi
	# Along the way it runs.
	for j in range(lo.y, hi.y + 1):
		var row := j * length
		var faces := j * row_faces
		for i in range(maxi(lo.x, 0) + 1, hi.x + 1):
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
				u += (clampf(speed + GATHER * (crest - (i * hx + j * hz)) * _cell, 0.0, MAX_SPEED) * hx - u) * drive
			if hb <= DRY and _floor[b] >= ea and u > 0.0:
				if u > SPRAY_SPEED:
					_wall_cells.append(a)
					_wall_speeds.append(u)
					_wall_dirs.append(_dir)
				u = 0.0
			elif ha <= DRY and _floor[a] >= eb and u < 0.0:
				if u < -SPRAY_SPEED:
					_wall_cells.append(b)
					_wall_speeds.append(-u)
					_wall_dirs.append(-_dir)
				u = 0.0
			u /= 1.0 + friction * absf(u) / maxf(ha if u > 0.0 else hb, 0.05)
			u = clampf(u, -MAX_SPEED, MAX_SPEED)
			_u[f] = u
			if u > SPRAY_SPEED and ea - eb > STEEP and ha > 0.3:
				_spray_cells.append(a)
				_spray_speeds.append(u)
				_spray_dirs.append(_dir)
			elif u < -SPRAY_SPEED and eb - ea > STEEP and hb > 0.3:
				_spray_cells.append(b)
				_spray_speeds.append(-u)
				_spray_dirs.append(-_dir)
	# Across.
	for j in range(maxi(lo.y, 0) + 1, hi.y + 1):
		var row := j * length
		for i in range(lo.x, hi.x + 1):
			var b := row + i
			var a := b - length
			var ha := _h[a]
			var hb := _h[b]
			if ha <= DRY and hb <= DRY:
				_w[b] = 0.0
				continue
			var ea := _floor[a] + ha
			var eb := _floor[b] + hb
			var w := _w[b] - gdt * (eb - ea)
			if driven:
				var wanted := clampf(speed + GATHER * (crest - (i * hx + j * hz)) * _cell, 0.0, MAX_SPEED) * hz
				w = wanted + (w - wanted) * hold_side
			if hb <= DRY and _floor[b] >= ea and w > 0.0:
				if w > SPRAY_SPEED:
					_wall_cells.append(a)
					_wall_speeds.append(w)
					_wall_dirs.append(_side)
				w = 0.0
			elif ha <= DRY and _floor[a] >= eb and w < 0.0:
				if w < -SPRAY_SPEED:
					_wall_cells.append(b)
					_wall_speeds.append(-w)
					_wall_dirs.append(-_side)
				w = 0.0
			w /= 1.0 + friction * absf(w) / maxf(ha if w > 0.0 else hb, 0.05)
			w = clampf(w, -MAX_SPEED, MAX_SPEED)
			_w[b] = w
			if w > SPRAY_SPEED and ea - eb > STEEP and ha > 0.3:
				_spray_cells.append(a)
				_spray_speeds.append(w)
				_spray_dirs.append(_side)
			elif w < -SPRAY_SPEED and eb - ea > STEEP and hb > 0.3:
				_spray_cells.append(b)
				_spray_speeds.append(-w)
				_spray_dirs.append(-_side)
	# What each cell can give (never more than it holds), then the water moves.
	var k := dt / _cell
	ShallowWater.limit_outflow(_h, _u, _w, _scale, length, lo, hi, k, DRY)
	ShallowWater.transfer(_h, _u, _w, _scale, length, lo, hi, k)
	# Water at the window's edges stays behind, on the terrain (the window moves on before its water
	# reaches the edges it runs at).
	for j in _width:
		if _h[j * length] > 0.0:
			_let_out(j * length)
		if _h[j * length + length - 1] > 0.0:
			_let_out(j * length + length - 1)
	for i in length:
		if _h[i] > 0.0:
			_let_out(i)
		var top := (_width - 1) * length + i
		if _h[top] > 0.0:
			_let_out(top)
	# The window moves on when the water nears an edge the heading runs at (at most two cells each
	# way a step).
	var moved := Vector2i.ZERO
	for s in 2:
		var by := Vector2i.ZERO
		if hx > HEADING_REACH and _near_edge(1, 0):
			by.x = 1
		elif hx < -HEADING_REACH and _near_edge(-1, 0):
			by.x = -1
		if hz > HEADING_REACH and _near_edge(0, 1):
			by.y = 1
		elif hz < -HEADING_REACH and _near_edge(0, -1):
			by.y = -1
		if by == Vector2i.ZERO:
			break
		if by.x != 0:
			_shift_window(by.x, 0)
		if by.y != 0:
			_shift_window(0, by.y)
		moved += by
	# All its water is among the cells looked at (moved with the window).
	_measure((lo - moved).max(Vector2i.ZERO), hi - moved)
	_read_ground(_wet_lo - Vector2i.ONE * GROUND_REACH, _wet_hi + Vector2i.ONE * GROUND_REACH)
	_throw_spray(dt)
	_flush_out()
	if not driven and (_age > _drive_time + FREE_TIME or _wet_hi.x < _wet_lo.x):
		_start_lying_down()
		_lie_down_some(0)
	_dirty = true
	last_step_ms = (Time.get_ticks_usec() - started) / 1000.0


## Has the water come within FRONT_MARGIN cells of the window's edge that way ((1, 0): its front,
## (-1, 0): its back, (0, 1) and (0, -1): its sides)?
func _near_edge(di: int, dj: int) -> bool:
	if _wet_hi.x < _wet_lo.x:
		return false
	var i0 := maxi(_wet_lo.x, 0)
	var i1 := mini(_wet_hi.x, _length - 1)
	var j0 := maxi(_wet_lo.y, 0)
	var j1 := mini(_wet_hi.y, _width - 1)
	if di > 0:
		i0 = maxi(i0, _length - FRONT_MARGIN)
	elif di < 0:
		i1 = mini(i1, FRONT_MARGIN - 1)
	elif dj > 0:
		j0 = maxi(j0, _width - FRONT_MARGIN)
	else:
		j1 = mini(j1, FRONT_MARGIN - 1)
	for j in range(j0, j1 + 1):
		var row := j * _length
		for i in range(i0, i1 + 1):
			if _h[row + i] > 0.01:
				return true
	return false


## Moves the window on by a cell, along its way (`di` 1 or -1) or across (`dj` 1 or -1; one of them
## 0): the water in the edge it leaves lies down where it is, and the cells at the edge it comes to
## are new (dry, their ground unread).
func _shift_window(di: int, dj: int) -> void:
	var length := _length
	var width := _width
	var row_faces := length + 1
	if di > 0:
		for j in width:
			_let_out(j * length)
	elif di < 0:
		for j in width:
			_let_out(j * length + length - 1)
	elif dj > 0:
		for i in length:
			_let_out(i)
	else:
		for i in length:
			_let_out((width - 1) * length + i)
	# The cells lie row after row, so moving them a cell along is moving each array by one (and
	# across, by a row): a copy made by the engine, not by a loop here. Moved along, each row's end
	# took the next (or last) row's: cleared after.
	var by := di + dj * length
	_h = _slid(_h, by, 0.0)
	_floor = _slid(_floor, by, WALL)
	_ground = _slid(_ground, by, WALL)
	_u = _slid(_u, di + dj * row_faces, 0.0)
	_w = _slid(_w, by, 0.0)
	if di != 0:
		var i := length - 1 if di > 0 else 0
		for j in width:
			var c := j * length + i
			_h[c] = 0.0
			_floor[c] = WALL
			_ground[c] = WALL
			_u[j * row_faces + (length if di > 0 else 0)] = 0.0
		for j in width + 1:
			_w[j * length + i] = 0.0
	_origin += _dir * (di * _cell) + _side * (dj * _cell)
	# The cells rocks take moved with the rest (those that left the window went).
	var shifted := PackedInt32Array()
	for c in _blocked:
		var i := c % length
		var j := c / length
		if i - di >= 0 and i - di < length and j - dj >= 0 and j - dj < width:
			shifted.append(c - by)
	_blocked = shifted
	_rock_cells.clear()
	# The cells read moved too; the new edge is unread.
	var d := Vector2i(di, dj)
	var last := Vector2i(length - 1, width - 1)
	if _read_hi.x >= _read_lo.x and _read_hi.y >= _read_lo.y:
		var low := Vector2i(1 if di < 0 else 0, 1 if dj < 0 else 0)
		var high := last - Vector2i(1 if di > 0 else 0, 1 if dj > 0 else 0)
		_read_lo = (_read_lo - d).max(low)
		_read_hi = (_read_hi - d).min(high)
	_floor_dirty = true
	_wet_lo = (_wet_lo - d).max(Vector2i.ZERO)
	_wet_hi = (_wet_hi - d).min(last)
	_near_lo = (_near_lo - d).max(Vector2i.ZERO)
	_near_hi = (_near_hi - d).min(last)


## `values` moved `by` places towards its start (back towards its end when `by` < 0): what falls off
## one end goes, and the other end is filled with `fill`.
static func _slid(values: PackedFloat32Array, by: int, fill: float) -> PackedFloat32Array:
	var n := values.size()
	var moved: PackedFloat32Array
	var filler := PackedFloat32Array()
	filler.resize(absi(by))
	filler.fill(fill)
	if by > 0:
		moved = values.slice(by)
		moved.append_array(filler)
	else:
		moved = filler
		moved.append_array(values.slice(0, n + by))
	return moved


## Reads REFRESH_ROWS more rows of the cells read again (see refresh_ground()): where the ground's top
## changed (the pond under it dropped), its water lies on the new one (cells a rock takes keep the
## rock's top until it goes).
func _refresh_some_ground() -> void:
	if _read_hi.x < _read_lo.x or _read_hi.y < _read_lo.y:
		return
	for k in REFRESH_ROWS:
		if _refresh_row < _read_lo.y or _refresh_row > _read_hi.y:
			_refresh_row = _read_lo.y
		var row := _refresh_row * _length
		for i in range(_read_lo.x, _read_hi.x + 1):
			var c := row + i
			var top := _sample_floor(i, _refresh_row)
			if top == _ground[c]:
				continue
			if _floor[c] == _ground[c]:
				_floor[c] = top
			_ground[c] = top
			_floor_dirty = true
		_refresh_row += 1


## Turns its heading towards the way its bender steers it, TURN_RATE at most.
func _turn(dt: float) -> void:
	if _steer_to == Vector3.ZERO:
		return
	var angle := _heading.signed_angle_to(_steer_to, Vector3.UP)
	var most := TURN_RATE * dt
	_heading = _heading.rotated(Vector3.UP, clampf(angle, -most, most)).normalized()


## Finds the wet cells (and the deepest water) among the cells from `from` to `to` (corners,
## inclusive), where all its water must be; clears the tiny negative depths left by rounding.
func _measure(from: Vector2i, to: Vector2i) -> void:
	var lo_i := _length
	var lo_j := _width
	var hi_i := -1
	var hi_j := -1
	var deepest := 0.0
	for j in range(maxi(from.y, 0), mini(to.y, _width - 1) + 1):
		var row := j * _length
		var wet_row := false
		for i in range(maxi(from.x, 0), mini(to.x, _length - 1) + 1):
			var h := _h[row + i]
			if h < 0.0:
				_h[row + i] = 0.0
			elif h > DRY:
				wet_row = true
				lo_i = mini(lo_i, i)
				hi_i = maxi(hi_i, i)
				deepest = maxf(deepest, h)
		if wet_row:
			lo_j = mini(lo_j, j)
			hi_j = j
	_wet_lo = Vector2i(lo_i, lo_j)
	_wet_hi = Vector2i(hi_i, hi_j)
	_deepest = deepest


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
		var n := randi() % _spray_cells.size()
		var c := _spray_cells[n]
		if _h[c] * area < SPRAY_VOLUME * 2.0:
			continue
		var at := _cell_position(c % _length, c / _length)
		at.y = _floor[c] + _h[c]
		var way := _spray_dirs[n]
		var across := Vector3(-way.z, 0.0, way.x)
		var velocity := way * _spray_speeds[n] * randf_range(0.75, 1.05) + Vector3.UP * randf_range(1.5, 4.0) + across * randf_range(-1.2, 1.2)
		if drops.emit(at + way * _cell * 0.5, velocity, SPRAY_VOLUME):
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
		_liquids.splash(at, -_wall_dirs[strongest], minf(_h[c] * area * 8.0, 1.0), _wall_speeds[strongest], false)
	while _wall_budget >= 1.0:
		_wall_budget -= 1.0
		var n := randi() % _wall_cells.size()
		var c := _wall_cells[n]
		if _h[c] * area < SPRAY_VOLUME * 2.0:
			continue
		var u := _wall_speeds[n]
		var way := _wall_dirs[n]
		var at := _cell_position(c % _length, c / _length)
		at.y = _floor[c] + _h[c] * randf()
		var velocity := Vector3.UP * u * randf_range(0.6, 1.15) - way * u * randf_range(0.0, 0.3) + Vector3(-way.z, 0.0, way.x) * randf_range(-1.5, 1.5)
		if drops.emit(at, velocity, SPRAY_VOLUME):
			_h[c] -= SPRAY_VOLUME / area


func _cell_position(i: int, j: int) -> Vector3:
	return _origin + _dir * (i * _cell) + _side * (j * _cell)


## Reads the ground of the cells from `from` to `to` (corners, inclusive) that haven't been read yet.
## The cells read stay a rectangle: it grows to take these in.
func _read_ground(from: Vector2i, to: Vector2i) -> void:
	from = from.max(Vector2i.ZERO)
	to = to.min(Vector2i(_length - 1, _width - 1))
	if to.x < from.x or to.y < from.y:
		return
	var old_lo := _read_lo
	var old_hi := _read_hi
	var none := old_hi.x < old_lo.x or old_hi.y < old_lo.y
	var lo := from if none else from.min(old_lo)
	var hi := to if none else to.max(old_hi)
	if not none and lo == old_lo and hi == old_hi:
		return
	for j in range(lo.y, hi.y + 1):
		var row := j * _length
		var known := not none and j >= old_lo.y and j <= old_hi.y
		for i in range(lo.x, hi.x + 1):
			if known and i >= old_lo.x and i <= old_hi.x:
				continue
			var top := _sample_floor(i, j)
			_floor[row + i] = top
			_ground[row + i] = top
	_read_lo = lo
	_read_hi = hi
	_floor_dirty = true


func _sample_floor(i: int, j: int) -> float:
	if _water == null:
		return 0.0
	var top := _water.top_at(_cell_position(i, j))
	if top >= WALL:
		return WALL
	_floor_low = minf(_floor_low, top)
	_floor_high = maxf(_floor_high, top)
	return top

#endregion

#region Meeting other water

## The height (m) of its water's surface over `at` (only its level position counts), or -INF where it
## has none: a dry cell, outside its window, or while it lies down (its water is going to the water on
## the terrain then). Water coming down into it lands in it (add_water()).
func surface_at(at: Vector3) -> float:
	if _discarded or _lying:
		return -INF
	var rel := Vector3(at.x - _origin.x, 0.0, at.z - _origin.z)
	var i := roundi(rel.dot(_dir) / _cell)
	var j := roundi(rel.dot(_side) / _cell)
	if i < 0 or j < 0 or i >= _length or j >= _width:
		return -INF
	var c := j * _length + i
	var h := _h[c]
	return _floor[c] + h if h > DRY else -INF


## The box (world space) round its wet cells, from the lowest ground it has read to the top of its
## deepest water; empty when it has no water or lies down.
func get_wet_bounds() -> AABB:
	if _discarded or _lying or _wet_hi.x < _wet_lo.x:
		return AABB()
	var low := _floor_low if _floor_low < INF else 0.0
	var high := (_floor_high if _floor_high > -INF else low) + _deepest
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for corner: Vector2 in [Vector2(_wet_lo.x - 0.5, _wet_lo.y - 0.5), Vector2(_wet_hi.x + 0.5, _wet_lo.y - 0.5), Vector2(_wet_lo.x - 0.5, _wet_hi.y + 0.5), Vector2(_wet_hi.x + 0.5, _wet_hi.y + 0.5)]:
		var at := _origin + _dir * (corner.x * _cell) + _side * (corner.y * _cell)
		lo = lo.min(Vector2(at.x, at.z))
		hi = hi.max(Vector2(at.x, at.z))
	return AABB(Vector3(lo.x, low, lo.y), Vector3(hi.x - lo.x, maxf(high - low, 0.01), hi.y - lo.y))


## Its water's momentum (kg·m/s, level).
func get_momentum() -> Vector3:
	var momentum := Vector3.ZERO
	if _discarded or _wet_hi.x < _wet_lo.x:
		return momentum
	for j in range(_wet_lo.y, _wet_hi.y + 1):
		for i in range(_wet_lo.x, _wet_hi.x + 1):
			var h := _h[j * _length + i]
			if h > DRY:
				momentum += _cell_velocity(i, j) * h
	return momentum * (_cell * _cell * WaterField.DENSITY)


## Its water's mean velocity (m/s, level).
func get_velocity() -> Vector3:
	var mass := get_volume() * WaterField.DENSITY
	return get_momentum() / mass if mass > 0.0 else Vector3.ZERO


## Is its bender still pushing it along (see DRIVE_TIME)?
func is_driven() -> bool:
	return _age < _drive_time and not _lying and not _discarded


## Its bender stops pushing it (it met other water head on and lost: see Liquids): from now on it
## runs on freely.
func stop_driving() -> void:
	_drive_time = minf(_drive_time, _age)


## It is driven `seconds` longer, and its sender is left alone that much longer too (a wave its bender
## is still raising out of a pond: its drive starts once it has risen).
func extend_drive(seconds: float) -> void:
	_drive_time += seconds
	_sender_clear += seconds


## Its bender turns it towards `direction` (made level; ZERO: it runs on as it is heading): its heading
## turns that way at TURN_RATE at most, while it is driven.
func steer(direction: Vector3) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	_steer_to = flat.normalized() if flat.length_squared() > 1e-6 else Vector3.ZERO


## The way it is driven (level, unit).
func get_heading() -> Vector3:
	return _heading


## The middle of its water (level; the height is 0), as of its last driven step (cheap: no loop).
func get_middle() -> Vector3:
	return _middle


## Its ground where it has water is read again over the next `seconds` (REFRESH_ROWS rows of the
## cells read a step): water taken out of the pond it runs on lowers the pond, and so the ground its
## water lies on.
func refresh_ground(seconds: float) -> void:
	_refresh_left = maxf(_refresh_left, seconds)


## The velocity (m/s, level) of its water over `at` (only its level position counts); ZERO outside its
## window or where it is dry.
func velocity_at(at: Vector3) -> Vector3:
	var cell := _cell_at(at)
	if cell.x < 0 or _h[cell.y * _length + cell.x] <= DRY:
		return Vector3.ZERO
	return _cell_velocity(cell.x, cell.y)


## Its water (m³) within `radius` m of `at` (only its level position counts).
func volume_near(at: Vector3, radius: float) -> float:
	if _discarded or _lying:
		return 0.0
	var rel := Vector3(at.x - _origin.x, 0.0, at.z - _origin.z)
	var fi := rel.dot(_dir) / _cell
	var fj := rel.dot(_side) / _cell
	var r := maxf(radius / _cell, 1.0)
	var sum := 0.0
	for j in range(clampi(floori(fj - r), 0, _width - 1), clampi(ceili(fj + r), 0, _width - 1) + 1):
		for i in range(clampi(floori(fi - r), 0, _length - 1), clampi(ceili(fi + r), 0, _length - 1) + 1):
			if (i - fi) * (i - fi) + (j - fj) * (j - fj) <= r * r:
				sum += maxf(_h[j * _length + i], 0.0)
	return sum * _cell * _cell


## Where the segment from `from` to `to` first goes into its water from above (world space), or
## Vector3.INF: looked for in steps of a third of a cell, inside the box round its wet cells only.
func intersect_ray(from: Vector3, to: Vector3) -> Vector3:
	var box := get_wet_bounds()
	if box.size == Vector3.ZERO:
		return Vector3.INF
	var length := from.distance_to(to)
	if length < 1e-3 or not box.grow(0.1).intersects_segment(from, to):
		return Vector3.INF
	var steps := ceili(length / (_cell / 3.0))
	var was_above := true
	for k in range(0, steps + 1):
		var p := from.lerp(to, float(k) / steps)
		if not box.grow(0.1).has_point(p):
			was_above = true
			continue
		var top := surface_at(p)
		var above := top == -INF or p.y > top
		if was_above and not above:
			return Vector3(p.x, top, p.z)
		was_above = above
	return Vector3.INF


## The cell (i, j) under `at` (only its level position counts), or (-1, -1) outside its window.
func _cell_at(at: Vector3) -> Vector2i:
	var rel := Vector3(at.x - _origin.x, 0.0, at.z - _origin.z)
	var i := roundi(rel.dot(_dir) / _cell)
	var j := roundi(rel.dot(_side) / _cell)
	if i < 0 or j < 0 or i >= _length or j >= _width:
		return Vector2i(-1, -1)
	return Vector2i(i, j)


## Is it lying down into the water on the terrain (standing still, giving its water away)?
func is_lying() -> bool:
	return _lying


## The velocity (m/s, level) of the water in cell (i, j): the mean of its faces'.
func _cell_velocity(i: int, j: int) -> Vector3:
	var f := j * (_length + 1) + i
	var c := j * _length + i
	return (_dir * (_u[f] + _u[f + 1]) + _side * (_w[c] + _w[c + _length])) * 0.5


## Does any of `other`'s water touch its own (stand in a cell of its window that has water, or next to
## one)? Returns where (world space, at the water's surface), or Vector3.INF if none does. Only the
## other's cells inside its own wet box are looked at.
func touch_point(other: WaterWave) -> Vector3:
	if other == self or _lying or other._lying or _wet_hi.x < _wet_lo.x or other._wet_hi.x < other._wet_lo.x:
		return Vector3.INF
	var mine := get_wet_bounds().grow(_cell)
	var sum := Vector3.ZERO
	var weight := 0.0
	for j in range(other._wet_lo.y, other._wet_hi.y + 1):
		for i in range(other._wet_lo.x, other._wet_hi.x + 1):
			var c := j * other._length + i
			var h := other._h[c]
			if h <= DRY:
				continue
			var at := other._cell_position(i, j)
			if at.x < mine.position.x or at.x > mine.end.x or at.z < mine.position.z or at.z > mine.end.z:
				continue
			var rel := at - _origin
			var ti := roundi(rel.dot(_dir) / _cell)
			var tj := roundi(rel.dot(_side) / _cell)
			if ti < 1 or tj < 1 or ti >= _length - 1 or tj >= _width - 1:
				continue
			var t := tj * _length + ti
			if _h[t] > DRY or _h[t - 1] > DRY or _h[t + 1] > DRY or _h[t - _length] > DRY or _h[t + _length] > DRY:
				at.y = other._floor[c] + h
				sum += at * h
				weight += h
	return sum / weight if weight > 0.0 else Vector3.INF


## Takes in the water of `other` (another wave it has met: see Liquids) that lies over the inside of
## its window: each cell's water goes into the cell under its middle, with its velocity, so two waves
## meeting run on as one water, whose flows run into each other and heap up where they meet. Water
## over a wall, or over ground higher than that water, stays in `other`. Returns the water moved (m³).
func take_from(other: WaterWave) -> float:
	if other == self or _lying or _discarded or other._wet_hi.x < other._wet_lo.x:
		return 0.0
	# Its ground under the other's water is read first (no water goes into a cell not read yet).
	var under := _cells_under(other.get_wet_bounds())
	if under[1].x < under[0].x or under[1].y < under[0].y:
		return 0.0
	_read_ground(under[0] - Vector2i.ONE * GROUND_REACH, under[1] + Vector2i.ONE * GROUND_REACH)
	var area_from := other._cell * other._cell
	var area := _cell * _cell
	var row_faces := _length + 1
	var moved := 0.0
	var lo := Vector2i(_length, _width)
	var hi := Vector2i(-1, -1)
	for j in range(other._wet_lo.y, other._wet_hi.y + 1):
		for i in range(other._wet_lo.x, other._wet_hi.x + 1):
			var c := j * other._length + i
			var h := other._h[c]
			if h <= 0.0:
				continue
			var at := other._cell_position(i, j)
			var rel := at - _origin
			var ti := roundi(rel.dot(_dir) / _cell)
			var tj := roundi(rel.dot(_side) / _cell)
			if ti < 1 or tj < 1 or ti >= _length - 1 or tj >= _width - 1:
				continue
			var t := tj * _length + ti
			if _floor[t] >= WALL or _floor[t] > other._floor[c] + h:
				continue
			var volume := h * area_from
			var before := _h[t]
			var added := volume / area
			_h[t] = before + added
			other._h[c] = 0.0
			moved += volume
			var velocity := other._cell_velocity(i, j)
			var share := added / (before + added)
			var along := velocity.dot(_dir)
			var across := velocity.dot(_side)
			var f := tj * row_faces + ti
			_u[f] = lerpf(_u[f], along, share)
			_u[f + 1] = lerpf(_u[f + 1], along, share)
			_w[t] = lerpf(_w[t], across, share)
			_w[t + _length] = lerpf(_w[t + _length], across, share)
			_deepest = maxf(_deepest, before + added)
			lo = lo.min(Vector2i(ti, tj))
			hi = hi.max(Vector2i(ti, tj))
	if moved > 0.0:
		if _wet_hi.x < _wet_lo.x:
			_wet_lo = lo
			_wet_hi = hi
		else:
			_wet_lo = _wet_lo.min(lo)
			_wet_hi = _wet_hi.max(hi)
		_dirty = true
	return moved


## Takes up to `volume` m³ of its water from the cells within `radius` m of `at` (at most half of
## what each holds), for the water thrown up where it met other water. Returns what it took (m³).
func take_near(at: Vector3, volume: float, radius: float) -> float:
	if volume <= 0.0 or _lying or _discarded:
		return 0.0
	var rel := Vector3(at.x - _origin.x, 0.0, at.z - _origin.z)
	var fi := rel.dot(_dir) / _cell
	var fj := rel.dot(_side) / _cell
	var r := maxf(radius / _cell, 1.0)
	var i0 := clampi(floori(fi - r), 0, _length - 1)
	var i1 := clampi(ceili(fi + r), 0, _length - 1)
	var j0 := clampi(floori(fj - r), 0, _width - 1)
	var j1 := clampi(ceili(fj + r), 0, _width - 1)
	var available := 0.0
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			if (i - fi) * (i - fi) + (j - fj) * (j - fj) <= r * r:
				available += maxf(_h[j * _length + i], 0.0) * 0.5
	available *= _cell * _cell
	if available <= 0.0:
		return 0.0
	var share := minf(volume / available, 1.0) * 0.5
	var taken := 0.0
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			if (i - fi) * (i - fi) + (j - fj) * (j - fj) > r * r:
				continue
			var c := j * _length + i
			var h := _h[c]
			if h <= 0.0:
				continue
			_h[c] = h - h * share
			taken += h - _h[c] # (What was really taken, as stored.)
	_dirty = true
	return taken * _cell * _cell


## Its water running into `shell` (water held by a bender: see Liquids) goes into it: in each of its
## cells under the shell, the water higher than the shell's bottom there (LiquidShell.chord_at()), all
## of it where the shell stands on the ground, with its momentum (LiquidShell.take_in(): one lot a
## step), splashing where it comes in fast. Water lower than a shell held off the ground runs on under
## it. Returns the water that went (m³).
func give_to(shell: LiquidShell) -> float:
	if _lying or _discarded or shell == null or shell.is_discarded() or _wet_hi.x < _wet_lo.x:
		return 0.0
	var under := _cells_under(shell.get_bounds())
	var lo := under[0].max(_wet_lo)
	var hi := under[1].min(_wet_hi)
	if hi.x < lo.x or hi.y < lo.y:
		return 0.0
	var area := _cell * _cell
	var amount := 0.0
	var at_sum := Vector3.ZERO
	var momentum := Vector3.ZERO
	for j in range(lo.y, hi.y + 1):
		for i in range(lo.x, hi.x + 1):
			var c := j * _length + i
			var h := _h[c]
			if h <= DRY:
				continue
			var at := _cell_position(i, j)
			var chord := shell.chord_at(at)
			var bottom := maxf(chord.x, _floor[c])
			var top := _floor[c] + h
			if chord.y < chord.x or chord.y <= _floor[c] or bottom >= top:
				continue
			_h[c] = 0.0 if bottom <= _floor[c] else maxf(bottom - _floor[c], 0.0)
			var volume := (h - _h[c]) * area # (What really went, as stored.)
			amount += volume
			at.y = (bottom + top) * 0.5
			at_sum += at * volume
			momentum += _cell_velocity(i, j) * volume
	if amount <= 0.0:
		return 0.0
	_dirty = true
	var at := at_sum / amount
	var speed := shell.take_in(at, amount, momentum / amount)
	if _liquids != null and speed >= LiquidShell.SPLASH_IN_SPEED:
		_liquids.clash(at, -shell.normal_at(at), amount, speed)
	return amount

#endregion

#region Bodies in its water

## The bodies in its water this step, before its water moves: rocks big enough take the cells they
## stand in (their tops become those cells' ground), and the water pushes every body in it, losing
## what it gives (WaterPush).
func _feel_bodies(dt: float) -> void:
	# The cells rocks took last step get their ground back (they are found again below).
	_blocked_before.clear()
	for c in _blocked:
		_blocked_before[c] = true
		_floor[c] = _ground[c]
	if not _blocked.is_empty():
		_floor_dirty = true
	_blocked.clear()
	_forces_before = _forces
	_forces = {}
	for id: int in _hit_cooldowns.keys():
		_hit_cooldowns[id] -= dt
		if _hit_cooldowns[id] <= 0.0:
			_hit_cooldowns.erase(id)
	last_bodies = 0
	last_blocked = 0
	if _liquids == null or _wet_hi.x < _wet_lo.x:
		_rock_cells.clear()
		return
	# The bodies round its water: in a box lined up with its window, over its wet cells and a few
	# beyond (its water moves a cell a step at most).
	var lo := (_wet_lo - Vector2i.ONE * 3).max(Vector2i.ZERO)
	var hi := (_wet_hi + Vector2i.ONE * 3).min(Vector2i(_length - 1, _width - 1))
	var low := _floor_low if _floor_low < INF else 0.0
	var high := (_floor_high if _floor_high > -INF else 0.0) + _deepest
	var middle := _origin + _dir * ((lo.x + hi.x) * 0.5 * _cell) + _side * ((lo.y + hi.y) * 0.5 * _cell)
	middle.y = (low + high) * 0.5
	var size := Vector3((hi.x - lo.x + 1) * _cell, high - low + 2.0, (hi.y - lo.y + 1) * _cell)
	var exclude: Array[RID] = []
	if sender != null and is_instance_valid(sender) and _age < _sender_clear:
		exclude.append(sender.get_rid())
	var objects: Array[PhysicalObject] = []
	var characters: Array[GameCharacter] = []
	for body in _liquids.bodies_in(Transform3D(Basis(_dir, Vector3.UP, _side), middle), size, exclude):
		if body is GameCharacter:
			characters.append(body as GameCharacter)
		elif body is PhysicalObject:
			objects.append(body as PhysicalObject)
	# The rocks first: the cells they take (the water in them moved out), then what the water does to
	# each.
	var kept: Dictionary[int, Array] = {}
	var taken: Array[PackedInt32Array] = []
	for object in objects:
		taken.append(_take_cells(object, kept))
	_rock_cells = kept
	last_blocked = _blocked.size()
	_displace_from_blocked()
	for k in objects.size():
		_push_object(objects[k], taken[k], dt)
	for character in characters:
		_push_character(character, dt)


## The cells `object` takes, if it is at least BLOCK_SIZE across and reaches down into the water: a
## ray down each cell under its box finds its top there, which becomes the cell's ground. Found again
## only when it or the window moved, or more ground was read (what was found goes into `kept`).
## Returns the cells.
func _take_cells(object: PhysicalObject, kept: Dictionary[int, Array]) -> PackedInt32Array:
	var bounds := WaterPush.bounds_of(object)
	if bounds.size.x < BLOCK_SIZE or bounds.size.z < BLOCK_SIZE or bounds.position.y > _floor_high + _deepest:
		return PackedInt32Array()
	var id := object.get_instance_id()
	var place := object.global_transform
	var known: Array = _rock_cells.get(id, [])
	var cells: PackedInt32Array
	var tops: PackedFloat32Array
	if not known.is_empty() and known[0] == place and known[1] == _origin and known[4] == _read_lo and known[5] == _read_hi:
		cells = known[2]
		tops = known[3]
	else:
		cells = PackedInt32Array()
		tops = PackedFloat32Array()
		var under := _cells_under(bounds)
		for j in range(under[0].y, under[1].y + 1):
			for i in range(under[0].x, under[1].x + 1):
				var c := j * _length + i
				var ground := _ground[c]
				if ground >= WALL:
					continue
				var at := _cell_position(i, j)
				if at.x < bounds.position.x or at.x > bounds.end.x or at.z < bounds.position.z or at.z > bounds.end.z:
					continue
				var hit := _liquids.cast_obstacle(Vector3(at.x, bounds.end.y + 0.1, at.z), Vector3(at.x, ground - 0.05, at.z))
				if hit.is_empty():
					continue
				var top: float = (hit["position"] as Vector3).y
				if top >= ground + BLOCK_HEIGHT:
					cells.append(c)
					tops.append(top)
	kept[id] = [place, _origin, cells, tops, _read_lo, _read_hi]
	for k in cells.size():
		var c := cells[k]
		if tops[k] > _floor[c]:
			if _floor[c] == _ground[c]:
				_blocked.append(c) # (Not taken by another rock already this step.)
			_floor[c] = tops[k]
			_floor_high = maxf(_floor_high, tops[k])
			_floor_dirty = true
	return cells


## The cells (first and last corners, inside the window) whose middles may lie over the level box of
## `bounds`.
func _cells_under(bounds: AABB) -> Array[Vector2i]:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for corner: Vector3 in [bounds.position, Vector3(bounds.end.x, 0.0, bounds.position.z), Vector3(bounds.position.x, 0.0, bounds.end.z), bounds.end]:
		var rel := Vector3(corner.x - _origin.x, 0.0, corner.z - _origin.z)
		var at := Vector2(rel.dot(_dir), rel.dot(_side)) / _cell
		lo = lo.min(at)
		hi = hi.max(at)
	return [Vector2i(maxi(ceili(lo.x), 0), maxi(ceili(lo.y), 0)), Vector2i(mini(floori(hi.x), _length - 1), mini(floori(hi.y), _width - 1))]


## Water lying in a cell a rock has just come into, the rock rising above it, goes to the cells
## round it that no rock takes (it would be lying on the rock's top otherwise). Lower rocks lift
## the water in their cells (it then runs off them).
func _displace_from_blocked() -> void:
	for c in _blocked:
		var h := _h[c]
		if h <= 0.0 or _blocked_before.has(c) or _floor[c] < _ground[c] + h:
			continue
		var i := c % _length
		var j := c / _length
		var free := PackedInt32Array()
		if i > 0 and _floor[c - 1] == _ground[c - 1] and _ground[c - 1] < WALL:
			free.append(c - 1)
		if i < _length - 1 and _floor[c + 1] == _ground[c + 1] and _ground[c + 1] < WALL:
			free.append(c + 1)
		if j > 0 and _floor[c - _length] == _ground[c - _length] and _ground[c - _length] < WALL:
			free.append(c - _length)
		if j < _width - 1 and _floor[c + _length] == _ground[c + _length] and _ground[c + _length] < WALL:
			free.append(c + _length)
		if free.is_empty():
			continue
		var share := h / free.size()
		for n in free:
			_h[n] += share
		_h[c] = 0.0
		_wet_lo = _wet_lo.min(Vector2i(maxi(i - 1, 0), maxi(j - 1, 0)))
		_wet_hi = _wet_hi.max(Vector2i(mini(i + 1, _length - 1), mini(j + 1, _width - 1)))


## What the water does to `object` (a rock) this step:
## - the weight of the water standing against the sides of the cells it takes (`cells`): half
##   DENSITY × g × the depth against it² × a cell's width, on each side;
## - the drag of the water running over it (or round it, for a rock that takes no cells);
## - the lift of the water it displaces.
## The drag is taken out of the water. (Where the water stops against a rock, it loses its momentum
## in the step itself: its weight against the rock is what pushes it.)
func _push_object(object: PhysicalObject, cells: PackedInt32Array, dt: float) -> void:
	var bounds := WaterPush.bounds_of(object)
	var force := Vector3.ZERO
	var against := 0.0
	if not cells.is_empty():
		var length := _length
		for c in cells:
			var i := c % length
			var j := c / length
			var top := _floor[c]
			var e := _depth_against(c - 1, top) if i > 0 else 0.0
			force += _dir * (e * e)
			against = maxf(against, e)
			e = _depth_against(c + 1, top) if i < length - 1 else 0.0
			force -= _dir * (e * e)
			against = maxf(against, e)
			e = _depth_against(c - length, top) if j > 0 else 0.0
			force += _side * (e * e)
			against = maxf(against, e)
			e = _depth_against(c + length, top) if j < _width - 1 else 0.0
			force -= _side * (e * e)
			against = maxf(against, e)
		force *= 0.5 * WaterField.DENSITY * WaterField.GRAVITY * _cell
		_sample_cells(cells, bounds.position.y, bounds.end.y)
	else:
		_sample_water(bounds.get_center(), maxf(bounds.size.x, bounds.size.z) * 0.5 / _cell + 0.5, bounds.position.y, bounds.end.y)
	var drag := Vector3.ZERO
	if _sampled_mass > 0.0:
		var width := (bounds.size.x + bounds.size.z) * 0.5
		drag = WaterPush.drag(_sampled_velocity, object.linear_velocity, width * _sampled_wetted, object.mass, dt) * object.mass
	var wetted := maxf(_sampled_wetted, against)
	if wetted <= 0.0:
		return
	var push := force * dt + drag + WaterPush.lift(object, wetted / maxf(bounds.size.y, 0.01), dt)
	if WaterPush.push_object(object, push):
		last_bodies += 1
		if drag != Vector3.ZERO:
			_take_momentum(drag)


## How deep (m) the water of cell `n` stands against the side of a rock rising to `top` (none if a
## rock takes `n` too).
func _depth_against(n: int, top: float) -> float:
	if _floor[n] != _ground[n] or _h[n] <= DRY:
		return 0.0
	return clampf(top - _floor[n], 0.0, _h[n])


## What the water does to `character` this step: it stands in it (wading or swimming: see
## GameCharacter.feel_water()), and the water drags it along, knocking it off its feet if it
## pushes hard enough (WaterPush). Then, once the push stops growing (the front has come), the front
## strikes it (once each HIT_COOLDOWN). What the character gets, the water loses.
func _push_character(character: GameCharacter, dt: float) -> void:
	if character.is_dead:
		return
	var feet := character.global_position
	var radius := character.get_body_radius()
	var top := feet.y + character.get_body_height()
	_sample_water(feet, radius / _cell + 0.5, feet.y, top)
	if _sampled_mass <= 0.0:
		return
	character.feel_water(_sampled_surface, _sampled_velocity)
	var change := WaterPush.drag(_sampled_velocity, character.velocity, 2.0 * radius * _sampled_wetted, character.mass, dt)
	var impulse := change * character.mass
	var force := impulse.length() / dt
	var given := impulse
	var id := character.get_instance_id()
	var rising := force > float(_forces_before.get(id, 0.0))
	_forces[id] = force
	if force > WaterPush.FOOTING_FORCE and not rising and not _hit_cooldowns.has(id):
		var flow := _sampled_velocity - character.velocity
		flow.y = 0.0
		_sample_water(feet, HIT_REACH / _cell, feet.y, top)
		var closing := _closing_momentum(character.velocity, flow.normalized())
		given += WaterPush.strike(character, closing, flow, false, character.get_center(), self, _liquids.get_world())
		_hit_cooldowns[id] = HIT_COOLDOWN
	WaterPush.push_character(character, impulse, force)
	given.y = 0.0
	_take_momentum(given)
	last_bodies += 1


## Looks at the water round a body standing at `center` (only its level position counts), within
## `reach` cells of it, between the heights `bottom` and `top` (m): its mass at the body's height,
## its mean velocity, the highest it stands against the body (the _sampled_* variables).
func _sample_water(center: Vector3, reach: float, bottom: float, top: float) -> void:
	var rel := Vector3(center.x - _origin.x, 0.0, center.z - _origin.z)
	var fi := rel.dot(_dir) / _cell
	var fj := rel.dot(_side) / _cell
	_sampled_middle = Vector2(fi, fj)
	_sampled_reach = reach
	_sampled_bottom = bottom
	_sampled_top = top
	_sampled_lo = Vector2i(maxi(floori(fi - reach), 0), maxi(floori(fj - reach), 0))
	_sampled_hi = Vector2i(mini(ceili(fi + reach), _length - 1), mini(ceili(fj + reach), _width - 1))
	var depth := 0.0
	var momentum := Vector3.ZERO
	var wetted := 0.0
	var surface := -INF
	var row_faces := _length + 1
	var reach2 := reach * reach
	for j in range(_sampled_lo.y, _sampled_hi.y + 1):
		var dj := j - fj
		for i in range(_sampled_lo.x, _sampled_hi.x + 1):
			var di := i - fi
			if di * di + dj * dj > reach2:
				continue
			var c := j * _length + i
			var h := _h[c]
			if h <= DRY:
				continue
			var e := minf(_floor[c] + h, top) - maxf(_floor[c], bottom)
			if e <= 0.0:
				continue
			depth += e
			momentum += (_dir * (_u[j * row_faces + i] + _u[j * row_faces + i + 1]) + _side * (_w[c] + _w[c + _length])) * (0.5 * e)
			wetted = maxf(wetted, e)
			surface = maxf(surface, _floor[c] + h)
	_sampled_mass = depth * _cell * _cell * WaterField.DENSITY
	_sampled_velocity = momentum / depth if depth > 0.0 else Vector3.ZERO
	_sampled_wetted = wetted
	_sampled_surface = surface


## As _sample_water(), for the water over `cells` (those a rock takes).
func _sample_cells(cells: PackedInt32Array, bottom: float, top: float) -> void:
	_sampled_lo = Vector2i(_length, _width)
	_sampled_hi = Vector2i(-1, -1)
	var depth := 0.0
	var momentum := Vector3.ZERO
	var wetted := 0.0
	var surface := -INF
	var row_faces := _length + 1
	for c in cells:
		var i := c % _length
		var j := c / _length
		_sampled_lo = _sampled_lo.min(Vector2i(i, j))
		_sampled_hi = _sampled_hi.max(Vector2i(i, j))
		var h := _h[c]
		if h <= DRY:
			continue
		var e := minf(_floor[c] + h, top) - maxf(_floor[c], bottom)
		if e <= 0.0:
			continue
		depth += e
		momentum += (_dir * (_u[j * row_faces + i] + _u[j * row_faces + i + 1]) + _side * (_w[c] + _w[c + _length])) * (0.5 * e)
		wetted = maxf(wetted, e)
		surface = maxf(surface, _floor[c] + h)
	_sampled_mass = depth * _cell * _cell * WaterField.DENSITY
	_sampled_velocity = momentum / depth if depth > 0.0 else Vector3.ZERO
	_sampled_wetted = wetted
	_sampled_surface = surface


## Of the water _sample_water() last looked at: the momentum (kg·m/s) of the part closing on a body
## moving at `body_velocity` along `direction` (unit, level).
func _closing_momentum(body_velocity: Vector3, direction: Vector3) -> float:
	var momentum := 0.0
	var row_faces := _length + 1
	var reach2 := _sampled_reach * _sampled_reach
	for j in range(_sampled_lo.y, _sampled_hi.y + 1):
		var dj := j - _sampled_middle.y
		for i in range(_sampled_lo.x, _sampled_hi.x + 1):
			var di := i - _sampled_middle.x
			if di * di + dj * dj > reach2:
				continue
			var c := j * _length + i
			var h := _h[c]
			if h <= DRY:
				continue
			var e := minf(_floor[c] + h, _sampled_top) - maxf(_floor[c], _sampled_bottom)
			if e <= 0.0:
				continue
			var velocity := (_dir * (_u[j * row_faces + i] + _u[j * row_faces + i + 1]) + _side * (_w[c] + _w[c + _length])) * 0.5
			var closing := (velocity - body_velocity).dot(direction)
			if closing <= 0.0:
				continue
			momentum += e * closing
	return momentum * _cell * _cell * WaterField.DENSITY


## Takes `impulse` (kg·m/s, level) out of the water in the cells last looked at (_sample_water(),
## _sample_cells()): all of it changes velocity by the same amount. Only faces beside water change
## (a face between dry cells must stay still).
func _take_momentum(impulse: Vector3) -> void:
	var lo := _sampled_lo
	var hi := _sampled_hi
	if hi.x < lo.x or hi.y < lo.y:
		return
	var depth := 0.0
	for j in range(lo.y, hi.y + 1):
		for i in range(lo.x, hi.x + 1):
			depth += _h[j * _length + i]
	var mass := depth * _cell * _cell * WaterField.DENSITY
	if mass <= 1e-3:
		return
	var along := -impulse.dot(_dir) / mass
	var across := -impulse.dot(_side) / mass
	var row_faces := _length + 1
	if absf(along) > 1e-6:
		for j in range(lo.y, hi.y + 1):
			var row := j * _length
			for i in range(lo.x, hi.x + 2):
				if (i > 0 and _h[row + i - 1] > DRY) or (i < _length and _h[row + i] > DRY):
					var f := j * row_faces + i
					_u[f] = clampf(_u[f] + along, -MAX_SPEED, MAX_SPEED)
	if absf(across) > 1e-6:
		for j in range(lo.y, hi.y + 2):
			for i in range(lo.x, hi.x + 1):
				var f := j * _length + i
				if (j > 0 and _h[f - _length] > DRY) or (j < _width and _h[f] > DRY):
					_w[f] = clampf(_w[f] + across, -MAX_SPEED, MAX_SPEED)


#endregion

#region Drawing

## Its drawing, once its window's size is known: the grid mesh and the textures its cells go into.
func _setup_drawing() -> void:
	_view.mesh = ShallowWater.grid_mesh(_length, _width)
	_depth_image = Image.create_from_data(_length, _width, false, Image.FORMAT_RF, _h.to_byte_array())
	_floor_image = Image.create_from_data(_length, _width, false, Image.FORMAT_RF, _floor.to_byte_array())
	_flow_image = Image.create_from_data(_length + 1, _width, false, Image.FORMAT_RF, _u.to_byte_array())
	_across_image = Image.create_from_data(_length, _width + 1, false, Image.FORMAT_RF, _w.to_byte_array())
	_depth_texture = ImageTexture.create_from_image(_depth_image)
	_floor_texture = ImageTexture.create_from_image(_floor_image)
	_flow_texture = ImageTexture.create_from_image(_flow_image)
	_across_texture = ImageTexture.create_from_image(_across_image)
	_floor_dirty = false
	_material.set_shader_parameter(&"wave_depth", _depth_texture)
	_material.set_shader_parameter(&"wave_floor", _floor_texture)
	_material.set_shader_parameter(&"wave_flow", _flow_texture)
	_material.set_shader_parameter(&"wave_flow_across", _across_texture)
	_material.set_shader_parameter(&"wave_cells", Vector2i(_length, _width))
	_material.set_shader_parameter(&"wave_cell", _cell)
	_material.set_shader_parameter(&"wave_speed", SPEED)
	_material.set_shader_parameter(&"wave_lean", LEAN)
	_material.set_shader_parameter(&"wave_max_lean", MAX_LEAN)


## After a physics step: its cells go to the shader (plain copies, no loop over them here), and the
## mesh is placed at its window.
func _process(_delta: float) -> void:
	if _discarded or _wet_hi.x < _wet_lo.x or _depth_image == null:
		_view.visible = false
		return
	if not _dirty:
		return # (It moves on physics steps: nothing new to draw between them.)
	_dirty = false
	var started := Time.get_ticks_usec()
	# The wet cells and two around (the blur reaches one beyond the water, and the ring past that is
	# drawn dry, under the ground).
	var i0 := maxi(_wet_lo.x - 2, 0)
	var i1 := mini(_wet_hi.x + 2, _length - 1)
	var j0 := maxi(_wet_lo.y - 2, 0)
	var j1 := mini(_wet_hi.y + 2, _width - 1)
	if i1 - i0 < 1 or j1 - j0 < 1:
		_view.visible = false
		return
	_view.visible = true
	_depth_image.set_data(_length, _width, false, Image.FORMAT_RF, _h.to_byte_array())
	_depth_texture.update(_depth_image)
	_flow_image.set_data(_length + 1, _width, false, Image.FORMAT_RF, _u.to_byte_array())
	_flow_texture.update(_flow_image)
	_across_image.set_data(_length, _width + 1, false, Image.FORMAT_RF, _w.to_byte_array())
	_across_texture.update(_across_image)
	if _floor_dirty:
		_floor_dirty = false
		_floor_image.set_data(_length, _width, false, Image.FORMAT_RF, _floor.to_byte_array())
		_floor_texture.update(_floor_image)
	_material.set_shader_parameter(&"wave_box", Vector4i(i0, j0, i1, j1))
	_view.global_transform = Transform3D(Basis(_dir, Vector3.UP, _side), Vector3(_origin.x, 0.0, _origin.z))
	# Its bounds in the mesh's space (x along, z across, in m): the cells drawn, a front leaning
	# forward, the swell.
	var low := _floor_low if _floor_low < INF else 0.0
	var high := _floor_high if _floor_high > -INF else 0.0
	_view.custom_aabb = AABB(Vector3(i0 * _cell, low, j0 * _cell), Vector3((i1 - i0) * _cell, high - low + _deepest, (j1 - j0) * _cell)).grow(_cell + 0.5)
	last_draw_ms = (Time.get_ticks_usec() - started) / 1000.0

#endregion
