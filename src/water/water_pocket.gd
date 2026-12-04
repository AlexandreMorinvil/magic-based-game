class_name WaterPocket
extends MeshInstance3D
## Water held in a hollow of a rock: the stone cistern lifted out of the ground with its water in
## it, a bowl of rock that water was poured into. The water stays in the hollow while the rock is
## carried, turned and thrown. Where the hollow is tipped too far to hold it all, the extra runs
## out over the lowest point of the rim, quickly at first, as a stream: parcels of one body of water
## (LiquidBody) that fall, neck, break up and land back in the water lying on the terrain. Turned
## upside down, it empties.
##
## The water's surface faces against the pull the water feels: gravity, less the rock's own
## acceleration. Carried steadily, the surface stays level. Swung or stopped hard, it tilts and
## may slop over the rim. In free fall (thrown) the water floats along with the rock and nothing
## spills.
##
## Its water is never lost. A rock that settles back into the ground leaves its water in the new
## hollow of the ground (pour_into_ground()). One that breaks, crumbles or falls out of the world
## splashes it where it was. A hollow sunk under the water lying on the terrain gives its water
## to it, and lifted out again it carries water out (it scoops). World.total_water_volume()
## counts the water held in rocks.
##
## How the hollow is found (attach(), and again after a dent): on the rock's matter (its
## TerrainPiece grid, as the rock lay when it was made), every empty point gets the height from
## which water could fill it (its floor: a point next to matter below is part filled). A "priority
## flood" from the grid's edges finds, for each point, the lowest level water there would have to
## rise to before it ran out of the grid. The points below that level hold water: they are the
## hollow. The empty points next to them, where the water gets out, are the rim. Partly solid
## points next to the hollow hold what of them is empty.
##
## Each physics frame while it holds water and moves, it measures the hollow as it is turned:
## the lowest point of the rim is how high water can stand, and the hollow's points below that
## are how much it holds. The points are sorted by height, so the level for a volume is found by
## halving the interval with a binary search instead of adding up every point each time.
## A rock lying still costs nothing.

## Pull of gravity on the water (m/s²).
const GRAVITY := 9.8
## How fast the extra water runs out: two thirds of it within POUR_TIME (s), and at least
## MIN_POUR_RATE (m³/s) while any is left over. (Over a rim as wide as the cistern's, water pours at
## a few cubic metres a second: tipped well over, the full cistern empties in about two seconds.)
const POUR_TIME := 0.7
const MIN_POUR_RATE := 0.2
## Water running out leaves the rim as parcels of the pour's body of water (LiquidBody) every
## STREAM_INTERVAL (s): one from each of up to MAX_LIPS points along the lowest part of the rim (all
## within SPILL_BAND (m) of the lowest, at least LIP_GAP (m) apart, the lowest first), each carrying
## at least LIP_VOLUME (m³) (a trickle runs over fewer of them, or one). Each point in use lets a
## parcel go at every interval, so its parcels follow each other closely enough to stay linked. So a strong pour over a long level
## edge (a tank tipped over one side) falls as a sheet, as wide as the edge, and a trickle as one
## thin stream that breaks into drops. The parcels leave the rim moving at the rock's speed plus
## STREAM_SPEED (m/s) outwards, and don't touch the rock for a moment (LiquidBody.SOURCE_CLEAR), so
## they don't land on the rim.
const STREAM_INTERVAL := 1.0 / 30.0
const STREAM_SPEED := 1.0
const MAX_LIPS := 4
const SPILL_BAND := 0.06
const LIP_GAP := 0.4
const LIP_VOLUME := 0.03
## The rock's acceleration as the water feels it: SLOSH of it (real water feels all of it, but magic
## swings a rock it holds around far more than hands would: heaved up along a curve, carried round
## as its holder strafes, at 3 to 4 m/s² for seconds, and spilling the cistern at every move felt
## wrong; a hard swing or a sudden stop still slops it over), smoothed over SHAKE_SMOOTHING (s),
## about how long water in a tank a few metres wide takes to slosh over to one side, so a knock
## doesn't send it out at once; and at most MAX_SHAKE (m/s²).
const SLOSH := 0.35
const SHAKE_SMOOTHING := 0.3
const MAX_SHAKE := 25.0
## Pulled by less than this share of gravity, the water floats with the rock (free fall): it keeps
## its surface where it was and doesn't run out.
const FREE_FALL := 0.3
## Less water than this (m³) counts as none. Hollows that hold less than MIN_CAPACITY (m³) are not
## worth keeping.
const EMPTY := 0.0005
const MIN_CAPACITY := 0.02
## Rocks whose grid has more points than this, or hollows of more points, are not measured: too
## slow for the game.
const MAX_GRID_POINTS := 60000
const MAX_CELLS := 8000
## Measured on a grid, a hollow can seem to hold a little less than the water that really lay in
## it (the rim falls between points). Up to this much more, the hollow is taken to hold it all.
const CALIBRATION := 1.15
## The mesh that draws the water is the hollow, this much (m) in from the matter around it: just in
## front of the rock's inner surface, so that surface never hides it.
const MESH_INSET := 0.03
## Turns smaller than this (between two frames, as the dot of the two "up" directions) don't
## measure the hollow again.
const STILL_TURN := 0.9999995
## The waves drawn sloshing in the hollow (only drawn: how much spills is still worked out from the
## surface's tilt). Along each of the hollow's two axes across, its two lowest modes swing like
## damped springs at their own rates (a tank 2.8 m across, 1 m deep, swings side to side about every
## 2 s): pushed by the part of the rock's acceleration (as the water feels it, SLOSH) that the
## surface's slow tilt doesn't follow yet, so starting, stopping and knocks set it rocking. Each
## loses SLOSH_DAMPING of what it needs to stop at once per swing (about 6 s to settle). The highest
## a wave lifts the water at a wall is WAVE_MAX (m), and no more than WAVE_ROOM of the room up to
## the rim. Below WAVE_REST (m, and m/s) it is still and nothing is updated. Water falling in sends
## out a ring and lifts the middle by up to SPLASH_WAVE (m) for 0.1 m³.
const SLOSH_DAMPING := 0.06
const WAVE_MAX := 0.3
const WAVE_ROOM := 0.85
const WAVE_REST := 0.002
const SPLASH_WAVE := 0.06
const RING_LIFE := 1.6

## The rock whose hollow this is.
var rock: Rock
## Water it holds (m³).
var volume := 0.0

## The hollow, in the rock's space: per point, where its water would start (its floor) and how
## tall a part of it water can fill (m); the area of a point (m²).
var _floors := PackedVector3Array()
var _thickness := PackedFloat32Array()
var _area := 0.0
## The rim: points where water gets out of the hollow, at the height it would get out there.
var _rim := PackedVector3Array()
## Middle of the hollow, its box (rock space), how far it reaches across (m) and half its height.
var _centroid := Vector3.ZERO
var _bounds := AABB()
var _reach := 0.5
var _half_height := 0.25

## The hollow measured as the rock is turned now: its points' floors and tops along "up", sorted,
## with their running sums; the height of the lowest point of the rim, and which one it is.
var _sorted_floors := PackedFloat32Array()
var _sorted_tops := PackedFloat32Array()
var _floor_sums := PackedFloat64Array()
var _top_sums := PackedFloat64Array()
var _rim_level := 0.0
var _rim_index := 0
var _measured_up := Vector3.ZERO
## Height of the water's surface along "up" (rock space), and "up" itself (world space: against
## the pull the water feels).
var _level := 0.0
var _up := Vector3.UP
## The rock's motion, measured from where it was (magic moves some rocks without a velocity).
var _last_origin := Vector3.ZERO
var _last_velocity := Vector3.ZERO
var _moved_once := false
var _shake := Vector3.ZERO
## Water that ran out and waits to leave the lip (m³), from which rim point, how long since the
## last parcel left, and the body of water it runs out as (the pour's stream).
var _pending := 0.0
var _lips := PackedInt32Array()
var _stream_time := 0.0
var _stream: LiquidBody
## Sunk under the water lying on the terrain: its water is part of that water.
var _flooded := false
## Removed with the rest of the arena: its water is not given back.
var _discarded := false
var _shader: ShaderMaterial
## The sloshing waves (see SLOSH_DAMPING): how high each mode lifts the water at the walls (m, the
## lowest along u and v, then the next) and how fast that changes (m/s); the axes across (rock
## space) and half the hollow's width along each; whether they are still (nothing to draw). The
## ring from where water last fell in: u, v (m), age (s), strength.
var _wave := Vector4.ZERO
var _wave_speed := Vector4.ZERO
var _axis_u := Vector3.RIGHT
var _axis_v := Vector3.BACK
var _half_size := Vector2.ONE
var _waves_still := true
var _ring := Vector4(0.0, 0.0, RING_LIFE, 0.0)


## Gives `target` a pocket for the hollow in its matter, or null when it has none worth keeping.
## A rock that has one keeps it.
static func attach(target: Rock) -> WaterPocket:
	if target == null:
		return null
	if target.water_pocket != null:
		return target.water_pocket
	if target.has_no_hollow():
		return null
	var piece := target.get_piece()
	var hollow := _find_hollow(piece) if piece != null else {}
	if hollow.is_empty():
		target.mark_no_hollow()
		return null
	var pocket := WaterPocket.new()
	pocket.name = "WaterPocket"
	pocket.rock = target
	pocket._use(hollow)
	target.water_pocket = pocket
	target.add_child(pocket)
	return pocket


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false
	_shader = GameMaterials.held_water()
	material_override = _shader


func _ready() -> void:
	# After the rock has moved this frame.
	process_physics_priority = 1


func _exit_tree() -> void:
	# The rock broke or fell out of the world: its water splashes where it was. (Not when the game
	# closes: everything leaves the tree then.)
	if not _discarded and held_volume() > EMPTY and rock != null and rock.is_queued_for_deletion():
		_splash_out()


## All the water it holds (m³), including what is running out.
func held_volume() -> float:
	return volume + _pending


## Most water (m³) the hollow holds as the rock is turned now.
func capacity() -> float:
	_measure(_local_up())
	return _capacity_at(_rim_level)


## Height (m) of the water's surface in the world, or -INF when it holds none.
func surface_height() -> float:
	if volume <= EMPTY:
		return -INF
	return _level + _up.dot(rock.global_position)


## The room for water as the rock lies now, for water `lying` m³ that lay in the hollow: if that
## is a little more than it seems to hold (see CALIBRATION), the hollow is taken to hold it.
func room_for(lying: float) -> float:
	var room := capacity()
	if lying > room and room > 0.0 and lying <= room * CALIBRATION:
		_area *= lying / room
		_measured_up = Vector3.ZERO
		room = lying
	return room


## Puts `amount` m³ of water in it (water it already took from somewhere).
func fill(amount: float) -> void:
	if amount <= 0.0:
		return
	volume += amount
	_flooded = false
	if is_inside_tree():
		_measured_up = Vector3.ZERO
		_measure(_local_up())
		_level = _level_for(minf(volume, _capacity_at(_rim_level)))
		_update_surface()
	# Measured again on the next frame, in case it now holds too much. Its weight follows then too
	# (this may be called from a contact signal, when bodies can't be changed).
	_measured_up = Vector3.ZERO


## Water (`amount` m³ in a mass of water of `radius` m at `at`) falling into the hollow: takes what
## fits. Returns the volume taken (m³).
func catch_water(at: Vector3, amount: float, radius: float) -> float:
	if amount <= 0.0 or not can_catch(at, radius):
		return 0.0
	var taken := minf(amount, capacity() - held_volume())
	fill(taken)
	if taken > 0.0:
		# A ring where it falls in, and the water heaves.
		var local := rock.global_transform.affine_inverse() * at - _centroid
		var strength := clampf(taken / 0.1, 0.0, 1.0)
		_ring = Vector4(local.dot(_axis_u), local.dot(_axis_v), 0.0, maxf(strength, 0.3))
		var omega := _mode_rates()
		_wave_speed.z -= SPLASH_WAVE * strength * omega.z
		_wave_speed.w -= SPLASH_WAVE * strength * omega.w
		_waves_still = false
	return taken


## Would water (of `radius` m) touching the rock at `at` fall into the hollow (see catch_water())?
func can_catch(at: Vector3, radius: float) -> bool:
	if _discarded or _flooded or not is_inside_tree():
		return false
	# It must come down over the hollow's opening, not hit the rock's side. (A hollow big enough
	# collides as convex parts, so water falls in down to its floor; a small one is closed over by
	# the rock's one hull, so water falling in touches it about at the rim.)
	var local := rock.global_transform.affine_inverse() * at
	var spacing := _grid_spacing()
	var low := _bounds.position - Vector3(spacing, 0.0, spacing)
	var high := _bounds.end + Vector3(spacing, radius + spacing, spacing)
	if local.x < low.x or local.z < low.z or local.y < low.y or local.x > high.x or local.y > high.y or local.z > high.z:
		return false
	return capacity() - held_volume() > EMPTY


## The rock is settling back into the ground (World.settle_rock()), as it lies now: its water stays
## in the hollow it leaves there, each part of it in the column of the water lying on the terrain
## under where it is. Call after the ground has taken the rock's matter.
func pour_into_ground() -> void:
	var water := _field()
	if water == null or held_volume() <= 0.0:
		return
	var xform := rock.global_transform
	var up_local := _local_up()
	_measure(up_local)
	var level := _level_for(minf(volume, _capacity_at(_rim_level)))
	var points := PackedVector3Array()
	var amounts := PackedFloat32Array()
	var given := 0.0
	for k in _floors.size():
		var filled := clampf(level - up_local.dot(_floors[k]), 0.0, _thickness[k]) * _area
		if filled > 0.0:
			points.append(xform * (_floors[k] + up_local * _thickness[k] * 0.5))
			amounts.append(filled)
			given += filled
	var rest := held_volume() - given
	if points.is_empty():
		points.append(xform * _centroid)
		amounts.append(0.0)
	amounts[0] += rest # Rounding, and water that was running out.
	water.add_to_columns(points, amounts)
	volume = 0.0
	_pending = 0.0
	visible = false


## Forgets its water without giving it back (the arena is being reset: the water is put back
## where it was by the water lying on the terrain).
func discard() -> void:
	_discarded = true
	volume = 0.0
	_pending = 0.0


## The rock's matter changed (a dent): measures the hollow again. With no hollow left, its water
## splashes out and the pocket goes.
func rebuild() -> void:
	var piece := rock.get_piece() if rock != null else null
	var hollow := _find_hollow(piece) if piece != null else {}
	if hollow.is_empty():
		_splash_out()
		rock.set_held_water_mass(0.0)
		rock.water_pocket = null
		_discarded = true
		queue_free()
		return
	_use(hollow)
	_measured_up = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if rock == null or _discarded or not rock.is_inside_tree():
		return
	var xform := rock.global_transform
	var velocity := (xform.origin - _last_origin) / delta if _moved_once else Vector3.ZERO
	var acceleration := (velocity - _last_velocity) / delta if _moved_once else Vector3.ZERO
	_moved_once = true
	_last_origin = xform.origin
	_last_velocity = velocity
	_shake = _shake.lerp((acceleration * SLOSH).limit_length(MAX_SHAKE), 1.0 - exp(-delta / SHAKE_SMOOTHING))
	if rock.is_dissolving():
		# Crumbling away into the ground: the water stays where it is.
		if held_volume() > EMPTY:
			_splash_out()
		return
	_check_flooding(xform)
	if volume <= EMPTY:
		_pending += volume
		volume = 0.0
		visible = false
		if _pending > 0.0:
			_pour(xform, velocity)
		_update_mass()
		return
	var pull := Vector3.DOWN * GRAVITY - _shake
	var floating := pull.length() < FREE_FALL * GRAVITY
	if not floating:
		_up = -pull.normalized()
	var up_local := xform.basis.transposed() * _up
	if up_local.dot(_measured_up) < STILL_TURN:
		_measure(up_local)
		var room := _capacity_at(_rim_level)
		if not floating and volume > room + 1e-6:
			var extra := volume - room
			var out := minf(extra, maxf(extra * (1.0 - exp(-delta / POUR_TIME)), MIN_POUR_RATE * delta))
			volume -= out
			_pending += out
			_lips = _lip_points(up_local)
			_measured_up = Vector3.ZERO # Keep pouring next frame, even if it doesn't turn.
		_level = _level_for(minf(volume, room))
		_update_surface()
	_slosh(xform, acceleration, pull, floating, delta)
	_stream_time += delta
	if _pending > 0.0 and _stream_time >= STREAM_INTERVAL:
		_pour(xform, velocity)
	_update_mass()

#region Measuring the hollow

## Sorts the hollow's points by height along `up_local` (rock space) and finds the lowest point of
## its rim. Nothing to do if it hasn't turned since.
func _measure(up_local: Vector3) -> void:
	if up_local.dot(_measured_up) >= STILL_TURN and not _sorted_floors.is_empty():
		return
	_measured_up = up_local
	var count := _floors.size()
	_sorted_floors.resize(count)
	_sorted_tops.resize(count)
	for k in count:
		var bottom := up_local.dot(_floors[k])
		_sorted_floors[k] = bottom
		_sorted_tops[k] = bottom + _thickness[k]
	_sorted_floors.sort()
	_sorted_tops.sort()
	_floor_sums.resize(count + 1)
	_top_sums.resize(count + 1)
	_floor_sums[0] = 0.0
	_top_sums[0] = 0.0
	for k in count:
		_floor_sums[k + 1] = _floor_sums[k] + _sorted_floors[k]
		_top_sums[k + 1] = _top_sums[k] + _sorted_tops[k]
	_rim_level = INF
	for k in _rim.size():
		var height := up_local.dot(_rim[k])
		if height < _rim_level:
			_rim_level = height
			_rim_index = k


## Volume (m³) of water in the hollow with its surface at `level` (along the measured "up"): each
## point holds the part of it between its floor and its top that is under the level.
func _capacity_at(level: float) -> float:
	if _sorted_floors.is_empty() or level <= _sorted_floors[0]:
		return 0.0
	var below := _sorted_floors.bsearch(level)
	var topped := _sorted_tops.bsearch(level)
	var filled := (below * level - _floor_sums[below]) - (topped * level - _top_sums[topped])
	return maxf(filled, 0.0) * _area


## Level (along the measured "up") at which the hollow holds `amount` m³ (at most up to its rim).
func _level_for(amount: float) -> float:
	if _sorted_floors.is_empty():
		return 0.0
	var low := _sorted_floors[0]
	var high := _rim_level
	if amount <= 0.0:
		return low
	for i in 40:
		var middle := (low + high) * 0.5
		if _capacity_at(middle) < amount:
			low = middle
		else:
			high = middle
		if high - low < 0.0005:
			break
	return (low + high) * 0.5


## Finds the hollow of a piece of matter (see the class description). Empty when it holds too
## little water to keep, or is too big to measure.
static func _find_hollow(piece: TerrainPiece) -> Dictionary:
	var grid := piece.grid
	if grid == null or grid.point_count() > MAX_GRID_POINTS:
		return {}
	var n := grid.point_count()
	var s := grid.spacing
	var nx := grid.size.x
	var ny := grid.size.y
	var nz := grid.size.z
	var layer := nx * nz
	var d := grid.density
	# The height from which water could fill each point (INF for solid points).
	var floors := PackedFloat32Array()
	floors.resize(n)
	for i in n:
		var value := d[i]
		if value > 0.0:
			floors[i] = INF
		else:
			floors[i] = grid.origin.y + (i / layer) * s - s * 0.5 + grid.solid_fraction(value) * s
	# Priority flood from the grid's faces: the lowest level water in each point would have to rise
	# to before it ran out. Levels are sorted into buckets (s / 16 m), each a linked list.
	var bucket_size := s / 16.0
	var base := grid.origin.y - s
	var bucket_count := 16 * (ny + 2) + 1
	var heads := PackedInt32Array()
	heads.resize(bucket_count)
	heads.fill(-1)
	var entry_point := PackedInt32Array()
	var entry_next := PackedInt32Array()
	var spill := PackedFloat32Array()
	spill.resize(n)
	spill.fill(INF)
	for y in ny:
		for z in nz:
			for x in nx:
				if x != 0 and y != 0 and z != 0 and x != nx - 1 and y != ny - 1 and z != nz - 1:
					continue
				var i := (y * nz + z) * nx + x
				if floors[i] == INF:
					continue
				spill[i] = floors[i]
				var b := clampi(int((floors[i] - base) / bucket_size), 0, bucket_count - 1)
				entry_point.append(i)
				entry_next.append(heads[b])
				heads[b] = entry_point.size() - 1
	var done := PackedByteArray()
	done.resize(n)
	var steps := PackedInt32Array([-1, 1, -nx, nx, -layer, layer])
	for b in bucket_count:
		while heads[b] >= 0:
			var e := heads[b]
			heads[b] = entry_next[e]
			var i := entry_point[e]
			if done[i] == 1:
				continue
			done[i] = 1
			var level := spill[i]
			var y := i / layer
			var rest := i - y * layer
			var z := rest / nx
			var x := rest - z * nx
			for k in 6:
				if (k == 0 and x == 0) or (k == 1 and x == nx - 1) or (k == 2 and z == 0) or (k == 3 and z == nz - 1) or (k == 4 and y == 0) or (k == 5 and y == ny - 1):
					continue
				var j := i + steps[k]
				if done[j] == 1 or floors[j] == INF:
					continue
				var reached := maxf(level, floors[j])
				if reached < spill[j]:
					spill[j] = reached
					var to := clampi(int((reached - base) / bucket_size), b, bucket_count - 1)
					entry_point.append(j)
					entry_next.append(heads[to])
					heads[to] = entry_point.size() - 1
	# The hollow: empty points below the level water would run out at (1), and partly solid points
	# next to them, below their level (2).
	var kinds := PackedByteArray()
	kinds.resize(n)
	var count := 0
	for i in n:
		if floors[i] < INF and spill[i] < INF and spill[i] - floors[i] > s * 0.02:
			kinds[i] = 1
			count += 1
	if count == 0 or count > MAX_CELLS:
		return {}
	for i in n:
		if d[i] <= 0.0 or d[i] >= s:
			continue
		var y := i / layer
		var rest := i - y * layer
		var z := rest / nx
		var x := rest - z * nx
		var best := -INF
		for k in 6:
			if (k == 0 and x == 0) or (k == 1 and x == nx - 1) or (k == 2 and z == 0) or (k == 3 and z == nz - 1) or (k == 4 and y == 0) or (k == 5 and y == ny - 1):
				continue
			var j := i + steps[k]
			if kinds[j] == 1:
				best = maxf(best, spill[j])
		var bottom := grid.origin.y + y * s - s * 0.5 + grid.solid_fraction(d[i]) * s
		if best > bottom + s * 0.02:
			kinds[i] = 2
			floors[i] = bottom
			spill[i] = best
	# Its points, the rim and the mesh that draws the water (the hollow, a little way in from the
	# matter around it).
	var cells := PackedVector3Array()
	var thickness := PackedFloat32Array()
	var rim := PackedVector3Array()
	var shape := VoxelGrid.new(grid.size, grid.origin, s)
	var shape_density := shape.density
	var center := piece.center
	var low := Vector3.INF
	var high := -Vector3.INF
	var weighted := Vector3.ZERO
	var held := 0.0
	var rim_level := INF
	for i in n:
		var y := i / layer
		var rest := i - y * layer
		var z := rest / nx
		var x := rest - z * nx
		var height := grid.origin.y + y * s
		var at := grid.origin + Vector3(x, y, z) * s - center
		if kinds[i] != 0:
			var bottom := at + Vector3.UP * (floors[i] - height)
			var tall := height + s * 0.5 - floors[i]
			cells.append(bottom)
			thickness.append(tall)
			low = low.min(at - Vector3.ONE * s * 0.5)
			high = high.max(at + Vector3.ONE * s * 0.5)
			var share := tall * s * s
			weighted += (bottom + Vector3.UP * tall * 0.5) * share
			held += share
			shape_density[i] = clampf(-d[i] - MESH_INSET, -s, s)
			continue
		var touching := false
		for k in 6:
			if (k == 0 and x == 0) or (k == 1 and x == nx - 1) or (k == 2 and z == 0) or (k == 3 and z == nz - 1) or (k == 4 and y == 0) or (k == 5 and y == ny - 1):
				continue
			if kinds[i + steps[k]] == 1:
				touching = true
				break
		if not touching:
			continue
		if floors[i] < INF:
			rim.append(at + Vector3.UP * (floors[i] - height))
			rim_level = minf(rim_level, floors[i])
		else:
			shape_density[i] = clampf(-d[i] - MESH_INSET, -s, s) # The matter's surface, moved in.
	if rim.is_empty() or held <= 0.0:
		return {}
	# What it holds as it lies: each point up to the lowest point of the rim.
	var capacity := 0.0
	for k in cells.size():
		capacity += clampf(rim_level - center.y - cells[k].y, 0.0, thickness[k]) * s * s
	if capacity < MIN_CAPACITY:
		return {}
	var arrays := SurfaceNets.build(shape, Vector3i.ZERO, shape.size - Vector3i.ONE, center)
	if arrays.is_empty():
		return {}
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var middle := weighted / held
	var reach := 0.0
	for k in cells.size():
		reach = maxf(reach, Vector2(cells[k].x - middle.x, cells[k].z - middle.z).length())
	return {
		"cells": cells,
		"thickness": thickness,
		"area": s * s,
		"rim": rim,
		"mesh": mesh,
		"centroid": middle,
		"bounds": AABB(low, high - low),
		"reach": reach + s,
		"half_height": (high.y - low.y) * 0.5,
	}


func _use(hollow: Dictionary) -> void:
	_floors = hollow["cells"]
	_thickness = hollow["thickness"]
	_area = hollow["area"]
	_rim = hollow["rim"]
	_centroid = hollow["centroid"]
	_bounds = hollow["bounds"]
	_reach = hollow["reach"]
	_half_height = hollow["half_height"]
	mesh = hollow["mesh"]
	_sorted_floors.clear()
	_measured_up = Vector3.ZERO

#endregion

#region Water going in and out

## Water that ran out leaves the rim: a parcel from each of the first few lip points, fed into the
## pour's body of water (a new body when the stream broke off the rim).
func _pour(xform: Transform3D, velocity: Vector3) -> void:
	var world := World.of(rock)
	if world == null or world.liquids == null:
		return
	var amount := _pending
	_pending = 0.0
	_stream_time = 0.0
	if _lips.is_empty():
		_lips = PackedInt32Array([_rim_index])
	if not is_instance_valid(_stream) or not _stream.can_feed():
		_stream = LiquidBody.new()
		_stream.poured_from = rock
		world.liquids.add(_stream)
	var count := clampi(floori(amount / LIP_VOLUME), 1, _lips.size())
	var share := amount / count
	var radius := LiquidBody.radius_of(share)
	for k in count:
		var lip := _rim[clampi(_lips[k], 0, _rim.size() - 1)]
		var at := xform * lip
		var outward := xform.basis * (lip - _centroid)
		outward -= _up * outward.dot(_up)
		if outward.length_squared() < 1e-6:
			outward = xform.basis.x
			outward -= _up * outward.dot(_up)
		outward = outward.normalized() if outward.length_squared() > 1e-6 else Vector3.ZERO
		var leaving := velocity + rock.angular_velocity.cross(at - xform.origin) + outward * STREAM_SPEED
		_stream.feed(at + outward * radius * 0.8 - _up * radius * 0.5, leaving, share)


## The points of the rim the water runs out over, as the rock is turned now (`up_local`): the
## lowest, then (among those within SPILL_BAND of it) each time the one furthest from those chosen,
## up to MAX_LIPS, all at least LIP_GAP apart.
func _lip_points(up_local: Vector3) -> PackedInt32Array:
	var low := PackedInt32Array()
	for k in _rim.size():
		if up_local.dot(_rim[k]) < _rim_level + SPILL_BAND:
			low.append(k)
	var chosen := PackedInt32Array([_rim_index])
	while chosen.size() < MAX_LIPS:
		var best := -1
		var best_gap := LIP_GAP
		for k in low:
			var gap := INF
			for c in chosen:
				gap = minf(gap, _rim[k].distance_to(_rim[c]))
			if gap > best_gap:
				best_gap = gap
				best = k
		if best < 0:
			break
		chosen.append(best)
	return chosen


## Sunk under the water lying on the terrain, the hollow's water joins it. Coming out of it again,
## the hollow carries out what it holds.
func _check_flooding(xform: Transform3D) -> void:
	var water := _field()
	if water == null:
		return
	var middle := xform * _centroid
	var surface := water.level_at(middle)
	if not _flooded:
		if surface > middle.y + _half_height:
			_flooded = true
			if held_volume() > 0.0:
				water.add(middle, held_volume(), maxf(_reach, 0.5))
			volume = 0.0
			_pending = 0.0
			visible = false
	elif surface < middle.y - _half_height:
		_flooded = false
		var up_local := xform.basis.transposed() * _up
		_measure(up_local)
		var scooped := water.take(middle, maxf(_reach, 0.5), _capacity_at(_rim_level))
		fill(scooped)


## Splashes all its water out where the hollow is (into the water lying on the terrain).
func _splash_out() -> void:
	var amount := held_volume()
	volume = 0.0
	_pending = 0.0
	visible = false
	var water := _field()
	if water == null or amount <= 0.0 or rock == null:
		return
	var middle := rock.global_transform * _centroid
	water.add(middle, amount, maxf(_reach, 0.5))
	var world := World.of(rock)
	if world != null:
		world.emit_effect(&"water_splash", middle, {"volume": amount, "speed": 2.0, "radius": _reach, "mass": amount * WaterField.DENSITY, "water_landed": true})


func _update_surface() -> void:
	visible = volume > EMPTY
	var up_local := _measured_up if _measured_up != Vector3.ZERO else _local_up()
	_update_axes(up_local)
	_shader.set_shader_parameter(&"plane_normal", up_local)
	_shader.set_shader_parameter(&"plane_offset", _level)
	_shader.set_shader_parameter(&"axis_u", _axis_u)
	_shader.set_shader_parameter(&"axis_v", _axis_v)
	_shader.set_shader_parameter(&"slosh_center", _centroid)
	_shader.set_shader_parameter(&"half_size", _half_size)


## Swings the sloshing waves on (see SLOSH_DAMPING) and hands them to the drawing.
func _slosh(xform: Transform3D, acceleration: Vector3, pull: Vector3, floating: bool, delta: float) -> void:
	# What the surface's slow tilt doesn't show yet of the acceleration the water feels.
	var felt := (acceleration * SLOSH).limit_length(MAX_SHAKE) - _shake
	var push := xform.basis.transposed() * felt
	var moving := floating or felt.length() > 0.05
	if _waves_still and not moving and _ring.z >= RING_LIFE:
		return
	_ring.z = minf(_ring.z + delta, RING_LIFE)
	var omega := _mode_rates()
	var gravity := maxf(pull.length(), 0.1)
	# Pushed one way, the water piles up against the far wall: about 0.81 of the tilt that would
	# hold it still against that push (how much of the tilt the lowest mode is).
	var target := Vector4.ZERO
	if not floating:
		target.x = -push.dot(_axis_u) / gravity * _half_size.x * 0.81
		target.y = -push.dot(_axis_v) / gravity * _half_size.y * 0.81
	var room := maxf(_rim_level - _level, 0.0) * WAVE_ROOM
	var highest := minf(WAVE_MAX, maxf(room, 0.03))
	var still := true
	for k in 4:
		var w: float = omega[k]
		if floating:
			w *= 0.2 # Weightless, the water hardly swings back.
		var speed: float = _wave_speed[k]
		speed += (-w * w * (_wave[k] - target[k]) - 2.0 * SLOSH_DAMPING * w * speed) * delta
		var height: float = _wave[k] + speed * delta
		if absf(height) > highest:
			height = signf(height) * highest
			speed *= 0.5
		_wave[k] = height
		_wave_speed[k] = speed
		if absf(height) > WAVE_REST or absf(speed) > WAVE_REST:
			still = false
	if still and not moving:
		_wave = Vector4.ZERO
		_wave_speed = Vector4.ZERO
	_waves_still = still and not moving
	var shaking := Vector2(_wave.x, _wave.y).length() / maxf(highest, 0.05)
	_shader.set_shader_parameter(&"slosh", _wave)
	_shader.set_shader_parameter(&"agitation", clampf(shaking * 1.5, 0.0, 1.0))
	_shader.set_shader_parameter(&"ring", _ring)


## How fast (rad/s) each sloshing mode swings, for the water as deep as it is now: a standing wave
## as long as the hollow is wide (twice, then once, its half width): ω² = g k tanh(k depth).
func _mode_rates() -> Vector4:
	var depth := maxf(_level - (_sorted_floors[0] if not _sorted_floors.is_empty() else _level - 0.5), 0.05)
	var rates := Vector4.ZERO
	for k in 4:
		var half: float = _half_size[k % 2]
		var number := PI / (2.0 * half) * (1.0 if k < 2 else 2.0)
		rates[k] = sqrt(GRAVITY * number * tanh(number * depth))
	return rates


## The hollow's two axes across, along the surface as the rock is turned now, and its half width
## along each.
func _update_axes(up_local: Vector3) -> void:
	var u := Vector3.RIGHT - up_local * up_local.x
	if u.length_squared() < 0.04:
		u = Vector3.BACK - up_local * up_local.z
	u = u.normalized()
	var v := up_local.cross(u).normalized()
	_axis_u = u
	_axis_v = v
	var half := Vector2(0.05, 0.05)
	for corner in 8:
		var p := _bounds.get_endpoint(corner) - _centroid
		half.x = maxf(half.x, absf(p.dot(u)))
		half.y = maxf(half.y, absf(p.dot(v)))
	_half_size = half


func _update_mass() -> void:
	if rock == null:
		return
	var water_mass := held_volume() * WaterField.DENSITY
	var wanted := rock.get_matter_mass() + water_mass
	if absf(rock.mass - wanted) > 0.5 or (water_mass <= 0.0 and rock.mass != wanted):
		rock.set_held_water_mass(water_mass)


func _local_up() -> Vector3:
	return rock.global_transform.basis.transposed() * _up


func _field() -> WaterField:
	var world := World.of(rock) if rock != null else null
	return world.water if world != null and is_instance_valid(world.arena) else null


func _grid_spacing() -> float:
	var piece := rock.piece if rock != null else null
	return piece.grid.spacing if piece != null and piece.grid != null else 0.33

#endregion
