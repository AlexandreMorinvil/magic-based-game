class_name WaterPocket
extends MeshInstance3D
## Water held in a hollow of a rock: the stone cistern lifted out of the ground with its water in
## it, a bowl of rock that water was poured into. The water stays in the hollow while the rock is
## carried, turned and thrown. Where the hollow is tipped too far to hold it all, the extra runs
## out over the lowest point of the rim, quickly at first, as a stream: parcels of one body of water
## (LiquidBody) that fall, neck, break up and land back in the water lying on the terrain. Turned
## upside down, it empties.
##
## The water is simulated (TankWater): a small height field fixed to the rock, whose columns stand
## along the rock's own up. It feels gravity, less the rock's acceleration (FEEL of it; the plane it
## lies as when tipped far, SLOSH of it): carried steadily it lies level; tipped, it runs to the low
## side; swung or stopped hard, it sloshes from wall to wall and settles. Lying still in a still rock, it sleeps and costs nothing. In free fall
## (thrown) it floats along with the rock and nothing spills. It is drawn as its real surface
## (held_water.gdshader), with the look of the water lying on the terrain.
##
## Bodies in its water (_feel_bodies(), each step, asleep or not: a box query over the hollow): each
## takes room in the water (TankWater.add_room()), so its level rises round them, and moving they
## push up waves. Characters in it wade and swim as in the water lying on the terrain
## (GameCharacter.feel_water()), drag the water near them along (their wake), and wading, are pushed
## by its own running (WaterPush). Rocks in it float and are dragged by it (water_round(), from
## PhysicalObject). A body falling in
## fast splashes: a splash effect, a ring, and drops of its water thrown up and out (WaterDrops,
## carrying their water); coming out fast, a smaller splash.
##
## Water standing over the top of a wall pours over it (TankWater.spill(), at the rate of a weir):
## a hard swing or a sudden stop slops a wave over the side, a calm carry doesn't, and tipped, the
## water runs out over its low side until its surface is down to that side's top. Tipped further
## than TIP_ANGLE (on its side, upside down), its columns can't move as water: it lies as a plane
## (eased onto it, so there is no jump), facing against the pull the water feels (smoothed over
## SHAKE_SMOOTHING), through the lowest point of the rim (the walls' tops beside its columns: the
## plane holds what the columns would), and what is over it runs out there; back upright enough, it
## moves again from where it lies. Its volume is the same number all the way through.
##
## Water bending draws water out of it (intersect_ray(), take()) as out of the water lying on the
## terrain.
##
## Its water is never lost. A rock that settles back into the ground leaves its water in the new
## hollow of the ground (pour_into_ground()). One that breaks, crumbles or falls out of the world
## splashes it where it was. A hollow sunk under the water lying on the terrain gives its water
## to it, and lifted out again it carries water out (it scoops). World.total_water_volume()
## counts the water held in rocks (`volume`; the columns are kept to hold exactly that).
##
## How the hollow is found (attach(), and again after a dent): on the rock's matter (its
## TerrainPiece grid, as the rock lay when it was made), every empty point gets the height from
## which water could fill it (its floor: a point next to matter below is part filled). A "priority
## flood" from the grid's edges finds, for each point, the lowest level water there would have to
## rise to before it ran out of the grid. The points below that level hold water: they are the
## hollow. The empty points next to them, where the water gets out, are the rim. Partly solid
## points next to the hollow hold what of them is empty. Then the columns (_find_columns()): over
## the hollow's footprint, each column's floor is the lowest floor of the hollow there. A column of
## the hollow under matter (an overhang, a cave in the rock: water there would be held under a
## roof, which a height field can't show) is taken as wall: the water under it isn't held.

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
## parcel go at every interval, so its parcels follow each other closely enough to stay linked. So
## a strong pour over a long level edge (a tank tipped over one side) falls as a sheet, as wide as
## the edge, and a trickle as one thin stream that breaks into drops. The parcels leave the rim
## moving at the rock's speed plus STREAM_SPEED (m/s) outwards, and don't touch the rock for a
## moment (LiquidBody.SOURCE_CLEAR), so they don't land on the rim.
const STREAM_INTERVAL := 1.0 / 30.0
const STREAM_SPEED := 1.0
const MAX_LIPS := 4
const SPILL_BAND := 0.06
const LIP_GAP := 0.4
const LIP_VOLUME := 0.03
## The rock's acceleration as the water feels it: SLOSH of it (real water feels all of it, but magic
## swings a rock it holds around far more than hands would: heaved up along a curve, carried round
## as its holder strafes, at 3 to 4 m/s² for seconds, and spilling the cistern at every move felt
## wrong; a hard swing or a sudden stop still slops it over), and at most MAX_SHAKE (m/s²). How much
## spills is worked out from it smoothed over SHAKE_SMOOTHING (s), about how long water in a tank a
## few metres wide takes to slosh over to one side, so a knock doesn't send it out at once.
## The simulated water feels FEEL of the acceleration, smoothed over FEEL_SMOOTHING (s), only
## against the noise of measuring it (the water's own sloshing is the rest): less than SLOSH,
## because it also swings past where it would rest, most when it is moved back and forth about as
## fast as it sloshes (at SLOSH, carrying the cistern 1 m to the side and back in 2 s raised waves of
## 0.44 m at its walls, with 0.32 m of room; at 0.2 they reached 0.315 m; at 0.17, 0.26 m, while 1 m
## and back in 1 s, or 2 m in 0.7 s and stopped, slop some over).
const SLOSH := 0.35
const FEEL := 0.17
const FEEL_SMOOTHING := 0.06
const SHAKE_SMOOTHING := 0.3
const MAX_SHAKE := 25.0
## Tipped further than TIP_ANGLE (degrees, between the rock's up and the up the water feels), its
## water no longer moves as columns (TankWater): it lies as the plane, eased onto it, and pours out
## over the lowest point of the rim. Back within TIP_ANGLE - TIP_BACK, it moves again. (Measured on
## the cistern, the columns hold what the hollow holds, and settle, up to 80°; near 90° the pull
## along their up is nearly nothing.) While what it holds is still pouring over the walls (more than
## the plane holds), it waits for that to run out before it lies as the plane (laid at once, the
## water still to pour out would stand high over the low wall), unless tipped past TIP_HARD.
const TIP_ANGLE := 60.0
const TIP_BACK := 10.0
const TIP_HARD := 80.0
## "What the plane holds" counts TIP_SLACK more of it (and 0.01 m³), for the water that clings over
## the walls' tops (TankWater.SPILL_HEAD) and the last slow trickle.
const TIP_SLACK := 0.05
## Pulled by less than this share of gravity, the water floats with the rock (free fall): it keeps
## its surface where it was and doesn't run out.
const FREE_FALL := 0.3
## The water asleep wakes when the pull it feels (rock space) has changed by more than this (m/s²)
## since it fell asleep: the rock is turned (by about a third of a degree) or shaken.
const WAKE_PULL := 0.05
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
## Turns smaller than this (between two frames, as the dot of the two "up" directions) don't
## measure the rim again.
const STILL_TURN := 0.9999995
## A point of the rock's matter at least this solid (share of the grid's spacing, as density) over
## a column of the hollow makes it a covered column (see the class description).
const ROOF_DENSITY := 0.9
## Rings drawn at once where water falls in (the shader's `impacts`): a new one takes the place of
## the oldest. Each lasts RING_LIFE (s).
const RING_SLOTS := 4
const RING_LIFE := 1.6
## A body falling into its water faster than SPLASH_SPEED (m/s, towards the water, as the rock
## moves) splashes: a ring, the water_splash effect, and drops of its water thrown up and out
## (a couple at SPLASH_SPEED, SPLASH_DROPS at FULL_SPLASH_SPEED, SPLASH_DROP_VOLUME m³ each) at
## SPLASH_THROW of its speed, at most MAX_THROW. Coming out of it as fast, a smaller splash.
const SPLASH_SPEED := 2.0
const FULL_SPLASH_SPEED := 8.0
const SPLASH_DROPS := 10
const SPLASH_DROP_VOLUME := 0.002
const SPLASH_THROW := 0.4
## Drops are thrown no faster than this (m/s): most fall back into the water.
const MAX_THROW := 4.0
## A character moving through its water drags the water near it along (its wake): WAKE of the drag
## between them (WaterPush.drag(), as the water near it would drag the character) goes to that water.
const WAKE := 0.3
## Water running slower than this (m/s) past a character doesn't push it.
const PUSH_SPEED := 0.05
## A character moving slower than this (m/s, against the rock) in its water lying asleep isn't
## measured again: its wake would be too weak to wake the water (TankWater.SLEEP_SPEED).
const STILL_SPEED := 0.01

## The rock whose hollow this is.
var rock: Rock
## Water it holds (m³), not counting what is running out (see held_volume()).
var volume := 0.0

## The simulated water.
var _tank: TankWater
## The rim: points where water gets out of the hollow (rock space), at the height it would get out
## there: over each column of the water beside a wall, the top of that wall (TankWater.lip_points()),
## so that the plane holds what the columns hold. (A hollow whose columns have no wall's top found
## beside them keeps the points the hollow was found with: a lid over the water at about the height
## it gets out at.) Where its water leaves each point of the rim (rock space): the wall's outer edge.
var _rim := PackedVector3Array()
var _rim_out := PackedVector3Array()
## The walls' tops round the hollow (rock space: x, the top's height, z), where water standing over
## them gets out (TankWater.set_lips()), and for each where that water leaves the wall (its outer
## edge, at that height).
var _tops := PackedVector3Array()
var _tops_out := PackedVector3Array()
## Middle of the hollow, its box (rock space), how far it reaches across (m) and half its height.
var _centroid := Vector3.ZERO
var _bounds := AABB()
var _reach := 0.5
var _half_height := 0.25
## The highest point of the rim (rock space y): the drawing's bounds reach that high.
var _rim_top := 0.0

## The "up" the rim was last measured for (rock space), the height of its lowest point along it,
## and which point that is.
var _measured_up := Vector3.ZERO
var _rim_level := INF
var _rim_index := 0
## "Up" as the water feels it, for how much spills (world space: against gravity less the rock's
## acceleration smoothed over SHAKE_SMOOTHING).
var _up := Vector3.UP
## The rock's motion, measured from where it was (magic moves some rocks without a velocity).
var _last_origin := Vector3.ZERO
var _last_velocity := Vector3.ZERO
var _moved_once := false
## The rock's acceleration as the water feels it: SLOSH of it smoothed over SHAKE_SMOOTHING (for
## spilling), FEEL of it smoothed over FEEL_SMOOTHING (for the simulated water).
var _shake := Vector3.ZERO
var _felt := Vector3.ZERO
## Water that ran out and waits to leave the lip (m³), where it runs out (rock space: points of the
## rim, or the walls' tops), how long since the last parcel left, and the body of water it runs out
## as (the pour's stream).
var _pending := 0.0
var _lips := PackedVector3Array()
var _stream_time := 0.0
var _stream: LiquidBody
## Sunk under the water lying on the terrain: its water is part of that water.
var _flooded := false
## Tipped too far for its water to move as columns (see TIP_ANGLE).
var _tipped := false
## Removed with the rest of the arena: its water is not given back.
var _discarded := false
var _shader: ShaderMaterial
## The rings: where water fell in (rock space x, z), when (on _clock, s), how hard (0..1; 0: none);
## how wide (m). The next slot to use. Its own clock (s), which stops when the game pauses.
var _impacts := PackedVector4Array()
var _impact_radii := PackedFloat32Array()
var _next_impact := 0
var _clock := 0.0
## The bodies in its water: for each (instance id), [its bottom (rock space y) last step, how deep
## it has stood in the water (m, 0 out of it), its middle (rock space), the room it took (column:
## room), the water's level round it (rock space y)]. A body that hasn't moved in water lying still
## takes the same room as before, without measuring it again.
var _bodies: Dictionary[int, Array] = {}
var _exclude: Array[RID] = []
var _world: World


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
	_impacts.resize(RING_SLOTS)
	_impacts.fill(Vector4(0.0, 0.0, -RING_LIFE * 2.0, 0.0))
	_impact_radii.resize(RING_SLOTS)
	_impact_radii.fill(0.2)


func _ready() -> void:
	# After the rock has moved this frame.
	process_physics_priority = 1


func _enter_tree() -> void:
	_world = World.of(self)
	if _world != null and not _world.water_pockets.has(self):
		_world.water_pockets.append(self)


func _exit_tree() -> void:
	if _world != null:
		_world.water_pockets.erase(self)
	# The rock broke or fell out of the world: its water splashes where it was. (Not when the game
	# closes: everything leaves the tree then.)
	if not _discarded and held_volume() > EMPTY and rock != null and rock.is_queued_for_deletion():
		_splash_out()


## All the water it holds (m³), including what is running out.
func held_volume() -> float:
	return volume + _pending


## Most water (m³) the hollow holds as the rock is turned now.
func capacity() -> float:
	var up_local := _local_up()
	_measure(up_local)
	return maxf(_tank.capacity(up_local, _rim_level) - _tank.room_volume(), 0.0)


## Height (m) of the middle of the water's surface in the world, or -INF when it holds none.
func surface_height() -> float:
	if volume <= EMPTY:
		return -INF
	var middle := _tank.mean_surface()
	return (rock.global_transform * middle).y if middle != Vector3.INF else -INF


## Height (m) of the water's surface in the world over `at` (only where it is across the hollow
## counts), or -INF where it has none.
func surface_at(at: Vector3) -> float:
	if volume <= EMPTY or _tank == null:
		return -INF
	var xform := rock.global_transform
	var local := xform.affine_inverse() * at
	var height := _tank.surface_at(local.x, local.z)
	if height == -INF:
		return -INF
	return (xform * Vector3(local.x, height, local.z)).y


## The first point where the segment from `from` to `to` (world space) meets its water's surface
## from above: {"position" (world space, on the surface), "normal"}, or empty. (Coming through a
## wall into the water doesn't count.)
func intersect_ray(from: Vector3, to: Vector3) -> Dictionary:
	if volume <= EMPTY or _tank == null or _flooded or _discarded or rock == null:
		return {}
	var xform := rock.global_transform
	var to_rock := xform.affine_inverse()
	var a := to_rock * from
	var d := to_rock * to - a
	# Only the part of it in the box the water can reach.
	var box := custom_aabb
	var t0 := 0.0
	var t1 := 1.0
	for axis in 3:
		if absf(d[axis]) < 1e-9:
			if a[axis] < box.position[axis] or a[axis] > box.end[axis]:
				return {}
			continue
		var enter := (box.position[axis] - a[axis]) / d[axis]
		var leave := (box.end[axis] - a[axis]) / d[axis]
		t0 = maxf(t0, minf(enter, leave))
		t1 = minf(t1, maxf(enter, leave))
	if t0 >= t1:
		return {}
	var steps := maxi(ceili(d.length() * (t1 - t0) / (_tank.cell * 0.5)), 1)
	var before := t0
	var was_over := _over_water(a + d * t0)
	for i in range(1, steps + 1):
		var t := lerpf(t0, t1, float(i) / steps)
		var p := a + d * t
		var surface := _tank.surface_at(p.x, p.z)
		if was_over and surface > -INF and p.y <= surface:
			# Narrowed down between the last point over the water and this one.
			var low := before
			var high := t
			for k in 6:
				var middle := (low + high) * 0.5
				var q := a + d * middle
				if q.y > _tank.surface_at(q.x, q.z):
					low = middle
				else:
					high = middle
			var hit := a + d * high
			return {"position": xform * Vector3(hit.x, _tank.surface_at(hit.x, hit.z), hit.z), "normal": (xform.basis.y).normalized()}
		was_over = surface > -INF and p.y > surface
		before = t
	return {}


## Is the point (rock space) over its water (over a column of it, above the surface)?
func _over_water(p: Vector3) -> bool:
	var surface := _tank.surface_at(p.x, p.z)
	return surface > -INF and p.y > surface


## Takes up to `amount` m³ of its water from round `at` (world space, on its surface), the nearest
## giving most (water bending draws it out). The hole it leaves fills back in waves, and a ring
## spreads. Returns the volume taken.
func take(at: Vector3, amount: float) -> float:
	if amount <= 0.0 or volume <= EMPTY or _tank == null or _flooded or _discarded:
		return 0.0
	var local := rock.global_transform.affine_inverse() * at
	var taken := _tank.take_near(local.x, local.z, minf(amount, volume))
	if taken <= 0.0:
		return 0.0
	volume = maxf(volume - taken, 0.0)
	_tank.fit_to(volume)
	_add_ring(local.x, local.z, clampf(taken / 0.2, 0.3, 1.0), 0.4)
	return taken


## The water round a body of `radius` m at `at` (world space), for its buoyancy and drag
## (PhysicalObject._float()): the water's velocity (world space: the rock's, plus its own flow
## there) in x, y, z, and its surface's height round the body (world y) in w; w is -INF where it
## has none.
func water_round(at: Vector3, radius: float) -> Vector4:
	if volume <= EMPTY or _tank == null or _flooded or _discarded or rock == null:
		return Vector4(0.0, 0.0, 0.0, -INF)
	var xform := rock.global_transform
	var local := xform.affine_inverse() * at
	if not custom_aabb.grow(radius).has_point(local):
		return Vector4(0.0, 0.0, 0.0, -INF)
	var level := _tank.level_around(local.x, local.z, radius, radius)
	if level == -INF:
		return Vector4(0.0, 0.0, 0.0, -INF)
	_tank.sample(local.x, local.z, radius, local.y - radius, local.y + radius)
	var flow := _last_velocity + xform.basis * Vector3(_tank.sampled_flow.x, 0.0, _tank.sampled_flow.y)
	return Vector4(flow.x, flow.y, flow.z, (xform * Vector3(local.x, level, local.z)).y)


## Is its water asleep (not stepped: lying still)?
func is_still() -> bool:
	return _tank == null or _tank.asleep


## Time (ms) its water's last step took (0 asleep).
func last_step_ms() -> float:
	return 0.0 if _tank == null or _tank.asleep else _tank.last_step_ms


## The room for water as the rock lies now, for water `lying` m³ that lay in the hollow: if that
## is a little more than it seems to hold (see CALIBRATION), the hollow is taken to hold it.
func room_for(lying: float) -> float:
	var room := capacity()
	if lying > room and room > 0.0 and lying <= room * CALIBRATION:
		_tank.area *= lying / room
		room = lying
	return room


## Puts `amount` m³ of water in it (water it already took from somewhere), lying still.
func fill(amount: float) -> void:
	if amount <= 0.0:
		return
	volume += amount
	_flooded = false
	_tank.lay(volume, _local_up() if is_inside_tree() else Vector3.UP)
	visible = volume > EMPTY
	# Measured again on the next frame, in case it now holds too much. Its weight follows then too
	# (this may be called from a contact signal, when bodies can't be changed).
	_measured_up = Vector3.ZERO


## Water (`amount` m³ in a mass of water of `radius` m at `at`, moving at `velocity`) falling into
## the hollow: takes what fits, which goes in with its velocity. Returns the volume taken (m³).
func catch_water(at: Vector3, amount: float, radius: float, velocity := Vector3.ZERO) -> float:
	if amount <= 0.0 or not can_catch(at, radius):
		return 0.0
	var taken := minf(amount, capacity() - held_volume())
	if taken <= 0.0:
		return 0.0
	# It goes in where it falls, heaped up there: the water runs out from there in waves, and a
	# ring spreads.
	var xform := rock.global_transform
	var local := xform.affine_inverse() * at
	var moving := xform.basis.transposed() * (velocity - _last_velocity) if velocity != Vector3.ZERO else Vector3.ZERO
	volume += taken
	_flooded = false
	_tank.add_at(local.x, local.z, taken, radius, Vector2(moving.x, moving.z))
	_tank.fit_to(volume)
	visible = true
	_measured_up = Vector3.ZERO
	_add_ring(local.x, local.z, clampf(taken / 0.1, 0.3, 1.0), maxf(radius, 0.1))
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
## in the hollow it leaves there, each column's water in the column of the water lying on the
## terrain under where it is. Call after the ground has taken the rock's matter.
func pour_into_ground() -> void:
	var water := _field()
	if water == null or held_volume() <= 0.0:
		return
	var xform := rock.global_transform
	var points := PackedVector3Array()
	var amounts := PackedFloat32Array()
	var given := 0.0
	for c in _tank.fluid:
		var depth := _tank.depth[c]
		if depth <= 0.0:
			continue
		var x := _tank.origin.x + (c % _tank.length) * _tank.cell
		var z := _tank.origin.y + (c / _tank.length) * _tank.cell
		points.append(xform * Vector3(x, _tank.floors[c] + depth / _tank.open[c] * 0.5, z))
		amounts.append(depth * _tank.area)
		given += depth * _tank.area
	var rest := held_volume() - given
	if points.is_empty():
		points.append(xform * _centroid)
		amounts.append(0.0)
	amounts[0] += rest # Rounding, and water that was running out.
	water.add_to_columns(points, amounts)
	volume = 0.0
	_pending = 0.0
	_tank.lay(0.0, Vector3.UP)
	visible = false


## Forgets its water without giving it back (the arena is being reset: the water is put back
## where it was by the water lying on the terrain).
func discard() -> void:
	_discarded = true
	volume = 0.0
	_pending = 0.0


## The rock's matter changed (a dent): measures the hollow again, its water laid still in the new
## one. With no hollow left, its water splashes out and the pocket goes.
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
	_tank.lay(volume, _local_up() if is_inside_tree() else Vector3.UP)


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
	_felt = _felt.lerp((acceleration * FEEL).limit_length(MAX_SHAKE), 1.0 - exp(-delta / FEEL_SMOOTHING))
	_clock += delta
	if rock.is_dissolving():
		# Crumbling away into the ground: the water stays where it is.
		if held_volume() > EMPTY:
			_splash_out()
		return
	_check_flooding(xform)
	if volume <= EMPTY:
		_pending += volume
		if volume > 0.0:
			_tank.lay(0.0, Vector3.UP)
		volume = 0.0
		visible = false
		_forget_bodies()
		if _pending > 0.0:
			_pour(xform, velocity)
		_update_mass()
		return
	var pull := Vector3.DOWN * GRAVITY - _shake
	var floating := pull.length() < FREE_FALL * GRAVITY
	if not floating:
		_up = -pull.normalized()
	var to_local := xform.basis.transposed()
	var up_local := to_local * _up
	if not floating:
		if not _tipped and up_local.y < cos(deg_to_rad(TIP_ANGLE)):
			_measure(up_local)
			var holds := _tank.capacity(up_local, _rim_level) - _tank.room_volume()
			_tipped = up_local.y < cos(deg_to_rad(TIP_HARD)) or volume <= holds * (1.0 + TIP_SLACK) + 0.01
		elif _tipped and up_local.y > cos(deg_to_rad(TIP_ANGLE - TIP_BACK)):
			# Upright enough again: its water moves again from where it lies.
			_tipped = false
			_tank.wake()
	if _tipped and not floating and up_local.dot(_measured_up) < STILL_TURN:
		_measure(up_local)
		var room := maxf(_tank.capacity(up_local, _rim_level) - _tank.room_volume(), 0.0)
		if volume > room + 1e-6:
			# What is over the lowest point of the rim runs out there.
			var extra := volume - room
			var out := minf(extra, maxf(extra * (1.0 - exp(-delta / POUR_TIME)), MIN_POUR_RATE * delta))
			volume -= out
			_pending += out
			_lips = _lip_points(up_local)
			var lip := _lips[0]
			_tank.take_near(lip.x, lip.z, out)
			_tank.fit_to(volume)
			_measured_up = Vector3.ZERO # Keep pouring next frame, even if it doesn't turn.
	# Bodies in it take room, wade, swim and splash.
	_feel_bodies(xform, delta, floating)
	# The water moves, feeling gravity less the rock's acceleration (in free fall it floats: it keeps
	# its shape and stays where it is in the rock). Tipped too far, it lies as the plane.
	if _tipped and not floating:
		_tank.relax(volume, up_local, delta)
	elif not floating:
		var pull_felt := to_local * (Vector3.DOWN * GRAVITY - _felt)
		if _tank.asleep and pull_felt.distance_to(_tank.slept_pull) > WAKE_PULL:
			_tank.wake()
		if not _tank.asleep:
			_tank.step(delta, pull_felt, volume)
			# What stands over the walls' tops pours over them.
			var out := _tank.spill(delta, maxf(-pull_felt.y, TankWater.MIN_PULL * GRAVITY))
			if out > 0.0:
				volume -= out
				_pending += out
				_lips = _spill_lips()
	visible = volume > EMPTY
	_stream_time += delta
	if _pending > 0.0 and _stream_time >= STREAM_INTERVAL:
		_pour(xform, velocity)
	_update_mass()


func _process(_delta: float) -> void:
	if _tank != null and visible:
		_tank.upload()
		_shader.set_shader_parameter(&"impact_clock", _clock)

#region Measuring the hollow

## Finds the lowest point of the rim along `up_local` (rock space). Nothing to do if it hasn't
## turned since.
func _measure(up_local: Vector3) -> void:
	if up_local.dot(_measured_up) >= STILL_TURN and _rim_level < INF:
		return
	_measured_up = up_local
	_rim_level = INF
	for k in _rim.size():
		var height := up_local.dot(_rim[k])
		if height < _rim_level:
			_rim_level = height
			_rim_index = k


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
	# Its middle, box and reach, and the rim.
	var rim := PackedVector3Array()
	var center := piece.center
	var low := Vector3.INF
	var high := -Vector3.INF
	var weighted := Vector3.ZERO
	var held := 0.0
	var rim_level := INF
	var rim_top := -INF
	for i in n:
		var y := i / layer
		var rest := i - y * layer
		var z := rest / nx
		var x := rest - z * nx
		var height := grid.origin.y + y * s
		var at := grid.origin + Vector3(x, y, z) * s - center
		if kinds[i] != 0:
			var tall := height + s * 0.5 - floors[i]
			low = low.min(at - Vector3.ONE * s * 0.5)
			high = high.max(at + Vector3.ONE * s * 0.5)
			var share := tall * s * s
			weighted += (at + Vector3.UP * (floors[i] - height + tall * 0.5)) * share
			held += share
			continue
		if floors[i] == INF:
			continue
		var touching := false
		for k in 6:
			if (k == 0 and x == 0) or (k == 1 and x == nx - 1) or (k == 2 and z == 0) or (k == 3 and z == nz - 1) or (k == 4 and y == 0) or (k == 5 and y == ny - 1):
				continue
			if kinds[i + steps[k]] == 1:
				touching = true
				break
		if touching:
			rim.append(at + Vector3.UP * (floors[i] - height))
			rim_level = minf(rim_level, floors[i])
			rim_top = maxf(rim_top, floors[i])
	if rim.is_empty() or held <= 0.0:
		return {}
	var columns := _find_columns(grid, kinds, floors, center)
	if columns.is_empty():
		return {}
	# What it holds as it lies: each column up to the lowest point of the rim.
	var capacity := 0.0
	var column_floors: PackedFloat32Array = columns["floors"]
	var column_open: PackedFloat32Array = columns["open"]
	var cell: float = columns["cell"]
	for c in column_floors.size():
		if column_floors[c] < TankWater.WALL:
			capacity += maxf(rim_level - center.y - column_floors[c], 0.0) * column_open[c] * cell * cell
	if capacity < MIN_CAPACITY:
		return {}
	var middle := weighted / held
	var reach := 0.0
	for corner in [Vector2(low.x, low.z), Vector2(low.x, high.z), Vector2(high.x, low.z), Vector2(high.x, high.z)]:
		reach = maxf(reach, (corner - Vector2(middle.x, middle.z)).length())
	return {
		"columns": columns,
		"rim": rim,
		"walls": _find_tops(grid, kinds, floors, center),
		"rim_top": rim_top - center.y,
		"centroid": middle,
		"bounds": AABB(low, high - low),
		"reach": reach,
		"half_height": (high.y - low.y) * 0.5,
	}


## The tops of the walls round a hollow: for each of the grid's columns beside a column of the
## hollow (along x or z) that has none itself, the floor of its first empty point above the floor of
## the hollow beside it (where water rising there gets out over it). Returns {"tops": those points
## (rock space: x, the top's height, z), "outs": for each, where water that got out over it leaves
## the wall (rock space): its outer edge, as far out as the wall's top goes on at about that height
## (water pours over a thick wall's top and falls off its far side)}. `kinds` marks the grid's
## points in the hollow (non-zero), `floors` the points' floors (world y, as the grid lies; INF for
## solid ones), `center` the rock's origin in the grid's space.
static func _find_tops(grid: VoxelGrid, kinds: PackedByteArray, floors: PackedFloat32Array, center: Vector3) -> Dictionary:
	var s := grid.spacing
	var nx := grid.size.x
	var nz := grid.size.z
	var layer := nx * nz
	var bottoms := PackedFloat32Array()
	bottoms.resize(layer)
	bottoms.fill(INF)
	for i in kinds.size():
		if kinds[i] != 0:
			var g := i % layer
			bottoms[g] = minf(bottoms[g], floors[i])
	var tops := PackedVector3Array()
	var outs := PackedVector3Array()
	var sides: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	for z in nz:
		for x in nx:
			var g := z * nx + x
			if bottoms[g] < INF:
				continue
			# The hollow beside it (the lowest), and the way out, away from it.
			var beside := INF
			var out := Vector2i.ZERO
			for side in sides:
				var n := Vector2i(x, z) + side
				if n.x >= 0 and n.y >= 0 and n.x < nx and n.y < nz and bottoms[n.y * nx + n.x] < beside:
					beside = bottoms[n.y * nx + n.x]
					out = -side
			if beside == INF:
				continue
			var top := _top_of(grid, floors, g, beside)
			if top == INF:
				continue
			tops.append(grid.origin + Vector3(x * s, top - grid.origin.y, z * s) - center)
			var edge := Vector2i(x, z)
			for k in 4:
				var next := edge + out
				if next.x < 0 or next.y < 0 or next.x >= nx or next.y >= nz or bottoms[next.y * nx + next.x] < INF:
					break
				if _top_of(grid, floors, next.y * nx + next.x, beside) < top - s * 0.5:
					break
				edge = next
			var leaves := Vector2(edge) + Vector2(out) * 0.5
			outs.append(grid.origin + Vector3(leaves.x * s, top - grid.origin.y, leaves.y * s) - center)
	return {"tops": tops, "outs": outs}


## Height (world y, as the grid lies) of the floor of the first empty point of the grid's column `g`
## above the height `above`, or INF if there is none.
static func _top_of(grid: VoxelGrid, floors: PackedFloat32Array, g: int, above: float) -> float:
	var layer := grid.size.x * grid.size.z
	for y in grid.size.y:
		var i := y * layer + g
		if grid.origin.y + (y + 0.5) * grid.spacing > above and floors[i] < INF:
			return floors[i]
	return INF


## The columns of the simulated water (TankWater) over a hollow: `kinds` marks the grid's points in
## the hollow (non-zero), `floors` their floors (world y, as the grid lies), `center` the rock's
## origin in the grid's space. A column (about TankWater.TARGET_CELL wide) is in the hollow if the
## points' columns under it have points of the hollow and no roof (see ROOF_DENSITY): its floor is
## their lowest floor, its open share how much of it is not stone (each of them counts for the share
## of it it covers). A ring of walls goes round them. Returns the cell size, the columns along x and z, where the middle of
## column (0, 0) is (rock space x, z), and each column's floor (rock space y; TankWater.WALL for
## walls) and open share; empty if no column holds water.
static func _find_columns(grid: VoxelGrid, kinds: PackedByteArray, floors: PackedFloat32Array, center: Vector3) -> Dictionary:
	var s := grid.spacing
	var nx := grid.size.x
	var ny := grid.size.y
	var nz := grid.size.z
	var layer := nx * nz
	var d := grid.density
	var roof := s * ROOF_DENSITY
	# Each of the grid's columns: the lowest floor of the hollow in it (INF if none, or covered), and
	# its open share: the room its points of the hollow have, over the column's height from that
	# floor to the top of its highest one (a column along a wall is partly stone).
	var lowest := PackedFloat32Array()
	lowest.resize(layer)
	lowest.fill(INF)
	var openness := PackedFloat32Array()
	openness.resize(layer)
	var lo := Vector2i(nx, nz)
	var hi := Vector2i(-1, -1)
	for z in nz:
		for x in nx:
			var column := z * nx + x
			var bottom := INF
			var top := -INF
			var room := 0.0
			var covered := false
			for y in ny:
				var i := y * layer + column
				if kinds[i] != 0:
					if bottom == INF:
						bottom = floors[i]
					top = grid.origin.y + y * s + s * 0.5
					room += top - floors[i]
				elif bottom < INF and d[i] >= roof:
					covered = true
					break
			if bottom < INF and not covered:
				lowest[column] = bottom - center.y
				openness[column] = clampf(room / maxf(top - bottom, 1e-4), 0.0, 1.0)
				lo = lo.min(Vector2i(x, z))
				hi = hi.max(Vector2i(x, z))
	if hi.x < lo.x:
		return {}
	# The columns: TARGET_CELL wide (wider if that would make more than MAX_COLUMNS along a side,
	# walls included), centred over the hollow, with one ring of walls round them. In units of the
	# grid's columns (the middle of grid column g at g), column i of the water runs from
	# start + i × step to start + (i + 1) × step.
	var span := Vector2(hi.x - lo.x + 1, hi.y - lo.y + 1)
	var cell := maxf(TankWater.TARGET_CELL, maxf(span.x, span.y) * s / (TankWater.MAX_COLUMNS - 2))
	var step := cell / s
	var length := ceili(span.x / step - 1e-4) + 2
	var width := ceili(span.y / step - 1e-4) + 2
	var start := Vector2(lo.x - 0.5, lo.y - 0.5) - (Vector2(length - 2, width - 2) * step - span) * 0.5 - Vector2.ONE * step
	var column_floors := PackedFloat32Array()
	column_floors.resize(length * width)
	column_floors.fill(TankWater.WALL)
	var column_open := PackedFloat32Array()
	column_open.resize(length * width)
	var any := false
	for j in range(1, width - 1):
		var z0 := start.y + j * step
		var z1 := z0 + step
		for i in range(1, length - 1):
			var x0 := start.x + i * step
			var x1 := x0 + step
			# Each grid column under it counts for the share of it it covers: its open share, and its
			# floor if it covers some of it.
			var best := INF
			var share := 0.0
			for gz in range(maxi(floori(z0 + 0.5), 0), mini(ceili(z1 - 0.5), nz - 1) + 1):
				var over_z := minf(z1, gz + 0.5) - maxf(z0, gz - 0.5)
				if over_z <= 0.0:
					continue
				for gx in range(maxi(floori(x0 + 0.5), 0), mini(ceili(x1 - 0.5), nx - 1) + 1):
					var over := (minf(x1, gx + 0.5) - maxf(x0, gx - 0.5)) * over_z
					var g := gz * nx + gx
					if over <= 0.0 or lowest[g] == INF:
						continue
					share += over * openness[g]
					if over > step * step * 0.05:
						best = minf(best, lowest[g])
			share /= step * step
			if best < INF and share >= TankWater.MIN_OPEN:
				column_floors[j * length + i] = best
				column_open[j * length + i] = share
				any = true
	if not any:
		return {}
	var first := grid.origin + Vector3((start.x + 0.5 * step) * s, 0.0, (start.y + 0.5 * step) * s) - center
	return {
		"cell": cell,
		"length": length,
		"width": width,
		"origin": Vector2(first.x, first.z),
		"floors": column_floors,
		"open": column_open,
	}


func _use(hollow: Dictionary) -> void:
	_rim = hollow["rim"]
	_tops = hollow["walls"]["tops"]
	_tops_out = hollow["walls"]["outs"]
	_rim_top = hollow["rim_top"]
	_centroid = hollow["centroid"]
	_bounds = hollow["bounds"]
	_reach = hollow["reach"]
	_half_height = hollow["half_height"]
	var area_factor := _tank.area / (_tank.cell * _tank.cell) if _tank != null else 1.0
	_tank = TankWater.from_columns(hollow["columns"])
	_tank.area *= area_factor # (A calibration is kept through a dent.)
	_tank.set_lips(_tops)
	_rim_out = _rim
	var lips := _tank.lip_points()
	if not lips.is_empty():
		_rim = lips
		_rim_out = PackedVector3Array()
		for k in _tank.lip_tops():
			_rim_out.append(_tops_out[k])
	mesh =ShallowWater.grid_mesh(_tank.length, _tank.width)
	custom_aabb = _tank.get_bounds(_rim_top)
	_shader.set_shader_parameter(&"tank_depth", _tank.depth_texture)
	_shader.set_shader_parameter(&"tank_floor", _tank.floor_texture)
	_shader.set_shader_parameter(&"tank_open", _tank.open_texture)
	_shader.set_shader_parameter(&"tank_flow_x", _tank.u_texture)
	_shader.set_shader_parameter(&"tank_flow_z", _tank.w_texture)
	_shader.set_shader_parameter(&"tank_cells", Vector2i(_tank.length, _tank.width))
	_shader.set_shader_parameter(&"tank_cell", _tank.cell)
	_shader.set_shader_parameter(&"tank_origin", _tank.origin)
	_shader.set_shader_parameter(&"impacts", _impacts)
	_shader.set_shader_parameter(&"impact_radii", _impact_radii)
	_measured_up = Vector3.ZERO
	_rim_level = INF

#endregion

#region Bodies in its water

## The bodies in its water this step (see the class description): the room they take, what the
## characters feel, their wakes and splashes. In free fall none: the water floats with the rock.
func _feel_bodies(xform: Transform3D, delta: float, floating: bool) -> void:
	var liquids := _world.liquids if _world != null else null
	if floating or liquids == null or volume <= EMPTY:
		_forget_bodies()
		return
	if _exclude.is_empty() or _exclude[0] != rock.get_rid():
		_exclude = [rock.get_rid()]
	var box := custom_aabb
	var found := liquids.bodies_in(Transform3D(xform.basis, xform * box.get_center()), box.size, _exclude)
	if found.is_empty() and _bodies.is_empty() and not _tank.has_room():
		return
	var taken: Dictionary[int, float] = {}
	var present: Dictionary[int, bool] = {}
	var to_rock := xform.affine_inverse()
	_tank.set_rest(volume, xform.basis.transposed() * _up)
	for body in found:
		var character := body as GameCharacter
		if character != null:
			if not character.is_dead:
				_feel_character(character, xform, to_rock, delta, taken, present)
			continue
		var object := body as PhysicalObject
		if object != null and not object.is_dissolving() and not object.is_queued_for_deletion():
			var bounds := WaterPush.bounds_of(object)
			# (Its box in the world, about right in a rock lying upright enough.)
			_in_water(object, to_rock * bounds.get_center(), bounds.size * 0.5, false, object.get_volume(), object.mass, object.linear_velocity, to_rock.basis, delta, taken, present)
	for id: int in _bodies.keys():
		if not present.has(id):
			_bodies.erase(id)
	_tank.set_room(taken, delta)


## What `character` does in the water and the water to it: it takes room (an upright cylinder as
## at the water lying on the terrain: WaterField.CHARACTER_RADIUS), wades or swims in it, drifting
## with it, and drags the water near it along. Wading, the water running past pushes it (WaterPush:
## hard enough, it knocks it off its feet), and loses what it gives. Only the water's own running
## counts, as far as it runs faster than the character the same way: walking through still water
## pushes nothing (the legs take that: the character wades slower), walking against a current
## pushes no harder than the current alone.
func _feel_character(character: GameCharacter, xform: Transform3D, to_rock: Transform3D, delta: float, taken: Dictionary[int, float], present: Dictionary[int, bool]) -> void:
	var feet := to_rock * character.global_position
	var height := character.get_body_height()
	var r := WaterField.CHARACTER_RADIUS
	var level := _in_water(character, feet + Vector3.UP * height * 0.5, Vector3(r, height * 0.5, r), true, PI * r * r * height, character.mass, character.velocity, to_rock.basis, delta, taken, present)
	if level == -INF:
		return
	if _tank.asleep and (character.velocity - _last_velocity).length_squared() < STILL_SPEED * STILL_SPEED:
		# Standing still in water lying still: it has no flow to feel, and makes no wake.
		character.feel_water((xform * Vector3(feet.x, level, feet.z)).y, _last_velocity)
		return
	var radius := character.get_body_radius()
	_tank.sample(feet.x, feet.z, radius + _tank.cell, feet.y, feet.y + height)
	var flow := Vector3(_tank.sampled_flow.x, 0.0, _tank.sampled_flow.y)
	character.feel_water((xform * Vector3(feet.x, level, feet.z)).y, _last_velocity + xform.basis * flow)
	if _tank.sampled_mass <= 0.0:
		return
	var water_mass := _tank.sampled_mass
	var area := 2.0 * radius * _tank.sampled_wetted
	var moving := to_rock.basis * (character.velocity - _last_velocity)
	var change := WaterPush.drag(moving, flow, area, water_mass, delta) * WAKE
	var speed := Vector2(flow.x, flow.z).length()
	if speed > PUSH_SPEED and not character.is_swimming():
		# (Swimming, it drifts with the water instead: GameCharacter.get_current().)
		var along := flow / speed
		var closing := clampf((flow - moving).dot(along), 0.0, speed)
		var given := WaterPush.drag(along * closing, Vector3.ZERO, area, character.mass, delta) * character.mass
		if given != Vector3.ZERO:
			var impulse := xform.basis * given
			WaterPush.push_character(character, impulse, impulse.length() / delta)
			change -= given / water_mass
	if change.length_squared() > 1e-6:
		_tank.push_near(feet.x, feet.z, radius + _tank.cell, Vector2(change.x, change.z))


## A body (`body`, of `body_volume` m³ and `mass` kg, moving at `velocity`) filling an ellipsoid
## (an upright cylinder if `upright`) round `center` with half sizes `half` (rock space; `to_rock`
## turns directions into rock space): if it stands in the water, it takes room in it (added to
## `taken`); falling in or coming out fast, it splashes. Returns the water's level round it (rock
## space y), or -INF when it isn't in the water.
func _in_water(body: PhysicsBody3D, center: Vector3, half: Vector3, upright: bool, body_volume: float, mass: float, velocity: Vector3, to_rock: Basis, delta: float, taken: Dictionary[int, float], present: Dictionary[int, bool]) -> float:
	var id := body.get_instance_id()
	present[id] = true
	var state: Array = _bodies.get(id, [])
	var bottom := center.y - half.y
	if not state.is_empty() and _tank.asleep and center.distance_squared_to(state[2]) < 1e-6:
		# Still, in water lying still: the same room as before.
		var kept: Dictionary[int, float] = state[3]
		for c: int in kept:
			taken[c] = taken.get(c, 0.0) + kept[c]
		return state[4] if float(state[1]) > 0.0 else -INF
	# How fast it moves towards the water (along the rock's up, as the rock moves).
	var speed := (bottom - float(state[0])) / delta if not state.is_empty() else (to_rock * (velocity - _last_velocity)).y
	var deepest: float = state[1] if not state.is_empty() else 0.0
	var level := _tank.level_around(center.x, center.z, half.x, half.z)
	var submerged := level - bottom if level > -INF else 0.0
	var mine: Dictionary[int, float] = {}
	if submerged > 0.0:
		if deepest <= 0.0 and speed < -SPLASH_SPEED:
			_splash_in(Vector3(center.x, level, center.z), -speed, mass, maxf(half.x, half.z), body_volume, body)
		deepest = maxf(deepest, submerged)
		var resting := _tank.rest_height(center.x, center.z) - bottom
		_tank.add_room(mine, center, half, upright, body_volume * clampf(resting / maxf(half.y * 2.0, 0.01), 0.0, 1.0))
		for c: int in mine:
			taken[c] = taken.get(c, 0.0) + mine[c]
	else:
		if deepest > 0.05 and speed > SPLASH_SPEED and _world != null:
			var at := rock.global_transform * Vector3(center.x, bottom, center.z)
			_world.emit_effect(&"water_splash", at, {"speed": speed, "mass": mass, "radius": maxf(half.x, half.z), "volume": body_volume, "rising": true})
		deepest = 0.0
	_bodies[id] = [bottom, deepest, center, mine, level]
	return level if submerged > 0.0 else -INF


## A body fell into the water at `at` (rock space, on the surface) at `speed` (m/s): a splash
## effect, a ring, and drops of the water thrown up and out (they don't touch `source`, the body,
## for a moment).
func _splash_in(at: Vector3, speed: float, mass: float, radius: float, body_volume: float, source: PhysicsBody3D) -> void:
	_add_ring(at.x, at.z, clampf(speed / FULL_SPLASH_SPEED, 0.3, 1.0), maxf(radius, 0.2))
	if _world == null:
		return
	var xform := rock.global_transform
	_world.emit_effect(&"water_splash", xform * at, {"speed": speed, "mass": mass, "radius": radius, "volume": body_volume})
	if _world.drops == null:
		return
	var share := clampf((speed - SPLASH_SPEED) / (FULL_SPLASH_SPEED - SPLASH_SPEED), 0.0, 1.0)
	var count := 2 + roundi(share * (SPLASH_DROPS - 2))
	var thrown := _tank.take_near(at.x, at.z, count * SPLASH_DROP_VOLUME)
	if thrown <= 0.0:
		return
	volume -= thrown
	var each := thrown / count
	for k in count:
		var angle := TAU * (k + randf() * 0.6) / count
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var from := xform * (at + out * radius * 0.9 + Vector3.UP * 0.05)
		var throw := xform.basis * (out * randf_range(0.3, 0.6) + Vector3.UP * randf_range(0.8, 1.0)) * minf(speed * SPLASH_THROW, MAX_THROW)
		if not _world.drops.emit(from, _last_velocity + throw, each, source):
			# Too many drops in the air: the rest stays in the water.
			var left := each * (count - k)
			volume += left
			_tank.add_at(at.x, at.z, left, radius)
			break
	_tank.fit_to(volume)


## No bodies in its water any more: they take no room.
func _forget_bodies() -> void:
	_bodies.clear()
	if _tank != null and _tank.has_room():
		_tank.set_room({}, 0.0)


## A ring spreads from where something fell in (rock space x, z), `strength` (0..1) strong, `radius`
## m wide.
func _add_ring(x: float, z: float, strength: float, radius: float) -> void:
	_impacts[_next_impact] = Vector4(x, z, _clock, strength)
	_impact_radii[_next_impact] = radius
	_next_impact = (_next_impact + 1) % RING_SLOTS
	_shader.set_shader_parameter(&"impacts", _impacts)
	_shader.set_shader_parameter(&"impact_radii", _impact_radii)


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
		_lips = PackedVector3Array([_rim_out[_rim_index]])
	if not is_instance_valid(_stream) or not _stream.can_feed():
		_stream = LiquidBody.new()
		_stream.poured_from = rock
		world.liquids.add(_stream)
	var count := clampi(floori(amount / LIP_VOLUME), 1, _lips.size())
	var share := amount / count
	var radius := LiquidBody.radius_of(share)
	for k in count:
		var lip := _lips[k]
		var at := xform * lip
		var outward := xform.basis * (lip - _centroid)
		outward -= _up * outward.dot(_up)
		if outward.length_squared() < 1e-6:
			outward = xform.basis.x
			outward -= _up * outward.dot(_up)
		outward = outward.normalized() if outward.length_squared() > 1e-6 else Vector3.ZERO
		var leaving := velocity + rock.angular_velocity.cross(at - xform.origin) + outward * STREAM_SPEED
		_stream.feed(at + outward * radius * 0.8 - _up * radius * 0.5, leaving, share)


## Where the water runs out (rock space: where it leaves the wall, see _rim_out) as the rock is
## turned now (`up_local`): over the lowest point of the rim, then (among those within SPILL_BAND of
## it) each time the one furthest from those chosen, up to MAX_LIPS, all at least LIP_GAP apart.
func _lip_points(up_local: Vector3) -> PackedVector3Array:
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
	var points := PackedVector3Array()
	for k in chosen:
		points.append(_rim_out[k])
	return points


## Where the water that poured over the walls' tops this step (TankWater.spill()) leaves them
## (rock space, their outer edges): where it poured most, then each time the next most among those
## at least LIP_GAP from those chosen, up to MAX_LIPS.
func _spill_lips() -> PackedVector3Array:
	var tops := _tank.spilled_rims
	var amounts := _tank.spilled_amounts.duplicate()
	var chosen := PackedVector3Array()
	while chosen.size() < MAX_LIPS:
		var best := -1
		for k in amounts.size():
			if amounts[k] > 0.0 and (best < 0 or amounts[k] > amounts[best]):
				best = k
		if best < 0:
			break
		amounts[best] = 0.0
		var lip := _tops_out[tops[best]]
		var apart := true
		for c in chosen:
			if c.distance_to(lip) < LIP_GAP:
				apart = false
				break
		if apart:
			chosen.append(lip)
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
			_tank.lay(0.0, Vector3.UP)
			visible = false
	elif surface < middle.y - _half_height:
		_flooded = false
		var up_local := xform.basis.transposed() * _up
		_measure(up_local)
		var scooped := water.take(middle, maxf(_reach, 0.5), _tank.capacity(up_local, _rim_level))
		fill(scooped)


## Splashes all its water out where the hollow is (into the water lying on the terrain).
func _splash_out() -> void:
	var amount := held_volume()
	volume = 0.0
	_pending = 0.0
	visible = false
	if _tank != null:
		_tank.lay(0.0, Vector3.UP)
	var water := _field()
	if water == null or amount <= 0.0 or rock == null:
		return
	var middle := rock.global_transform * _centroid
	water.add(middle, amount, maxf(_reach, 0.5))
	var world := World.of(rock)
	if world != null:
		world.emit_effect(&"water_splash", middle, {"volume": amount, "speed": 2.0, "radius": _reach, "mass": amount * WaterField.DENSITY, "water_landed": true})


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
