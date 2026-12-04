class_name WaterDrops
extends MultiMeshInstance3D
## Drops of water in the air: the lone small parcels a body of water (LiquidBody) breaks into. Each drop carries its water and falls until it lands: into
## the water lying on the terrain (a tiny ripple), on the ground (a little more puddle), into a
## hollow of a rock (not back into the one it ran out of), or comes into a shell of water
## (LiquidShell: a held wall takes in the spray of what strikes it). Its water is never lost: World
## counts the water in drops (total_water_volume()), and a reset discards them with the rest.
##
## Drops are points, not physical bodies, so hundreds cost little: each physics frame a drop
## falls, and one ray from where it was to where it is finds what it hit. They are drawn all at
## once (one MultiMesh), each stretched along its motion, so a fast drop reads as a streak.
## World makes one (World.drops); a body of water lets drops go into it with emit().

## Most drops in the air at once: past it, emit() refuses (the water stays where it was).
const MAX_DROPS := 160
## Gravity on a drop, as on a free object (PhysicalObject.free_gravity_scale), and how quickly the
## air slows it (1/s).
const GRAVITY_SCALE := 1.4
const AIR_DRAG := 0.15
## For this long (s) after it leaves its source (a body of water, a rock), a drop goes through it;
## a shell of water (LiquidShell) it was thrown out of, for LiquidShell.OUT_CLEAR.
const SOURCE_CLEAR := 0.15
## Drawn as long as its size plus the way it travels in STREAK_TIME (s): at most MAX_STREAK times
## as long as wide.
const STREAK_TIME := 0.006
const MAX_STREAK := 3.0
## Drops landing make at most this many small splash effects a second.
const SPLASH_EFFECTS_PER_SECOND := 10.0

var _positions := PackedVector3Array()
var _previous := PackedVector3Array()
var _velocities := PackedVector3Array()
var _volumes := PackedFloat64Array()
var _radii := PackedFloat32Array()
var _ages := PackedFloat32Array()
## What each drop left (it doesn't land on it at once): the rock whose hollow it ran out of, if it
## did (it never falls back into that hollow).
var _sources: Array[RID] = []
## The shell of water each drop was thrown out of (instance id, 0 for none).
var _shells := PackedInt64Array()
var _world: World
var _ray: PhysicsRayQueryParameters3D
var _excluding := RID()
var _splash_budget := 0.0
## Time (ms) its last physics step took (for measuring its cost).
var last_step_ms := 0.0


func _init() -> void:
	name = "WaterDrops"
	top_level = true
	# Drawn from the positions between physics steps it works out itself.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = sphere
	multimesh.instance_count = MAX_DROPS
	multimesh.visible_instance_count = 0
	material_override = GameMaterials.water_drops()
	# Drops can be anywhere in the arena: never culled as a whole.
	custom_aabb = AABB(Vector3(-1000.0, -200.0, -1000.0), Vector3(2000.0, 600.0, 2000.0))
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.CHARACTERS | PhysicsLayers.STRUCTURES | PhysicsLayers.OBJECTS
	_ray.hit_from_inside = false


func _enter_tree() -> void:
	_world = World.of(self)


## Lets a drop of `drop_volume` m³ go at `at` with `velocity`. `source` (what it
## leaves) doesn't catch it straight away, nor does `shell` (the shell of water it is thrown out of).
## Returns false when there are too many drops already: then the water stays where it was.
func emit(at: Vector3, velocity: Vector3, drop_volume: float, source: PhysicsBody3D = null, shell: LiquidShell = null) -> bool:
	if _positions.size() >= MAX_DROPS or drop_volume <= 0.0:
		return false
	_positions.append(at)
	_previous.append(at)
	_velocities.append(velocity)
	_volumes.append(drop_volume)
	_radii.append(pow(3.0 * drop_volume / (4.0 * PI), 1.0 / 3.0))
	_ages.append(0.0)
	_sources.append(source.get_rid() if source != null else RID())
	_shells.append(shell.get_instance_id() if shell != null else 0)
	return true


## A bender gathers the drops within `radius` (m) of `at`, as much water as `most` (m³) at most: they
## leave the air. Returns their water (m³).
func take_within(at: Vector3, radius: float, most: float) -> float:
	var taken := 0.0
	var k := 0
	while k < _positions.size():
		if _positions[k].distance_squared_to(at) <= radius * radius and taken + _volumes[k] <= most:
			taken += _volumes[k]
			_remove(k)
			continue
		k += 1
	return taken


## How many drops are in the air.
func count() -> int:
	return _positions.size()


## Water in the drops in the air (m³).
func total_volume() -> float:
	var sum := 0.0
	for v in _volumes:
		sum += v
	return sum


## Removes every drop without giving its water back (the arena's reset puts all the water back).
func clear() -> void:
	_positions.clear()
	_previous.clear()
	_velocities.clear()
	_volumes.clear()
	_radii.clear()
	_ages.clear()
	_sources.clear()
	_shells.clear()
	multimesh.visible_instance_count = 0


func _physics_process(delta: float) -> void:
	_splash_budget = minf(_splash_budget + SPLASH_EFFECTS_PER_SECOND * delta, 3.0)
	if _positions.is_empty():
		last_step_ms = 0.0
		return
	var started := Time.get_ticks_usec()
	var water := _world.water if _world != null else null
	var space := get_world_3d().direct_space_state
	var gravity := Vector3.DOWN * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * GRAVITY_SCALE
	var drag := exp(-AIR_DRAG * delta)
	var shells := _shells_now()
	var into_shells: Dictionary[LiquidShell, Array] = {}
	var k := 0
	while k < _positions.size():
		var from := _positions[k]
		var velocity := (_velocities[k] + gravity * delta) * drag
		var to := from + velocity * delta
		_velocities[k] = velocity
		_previous[k] = from
		_ages[k] += delta
		if not shells.is_empty() and _into_shell(k, from, to, shells, into_shells):
			_remove(k)
			continue
		var source := _sources[k] if _ages[k] < SOURCE_CLEAR else RID()
		if source != _excluding:
			_excluding = source
			_ray.exclude = [source] if source.is_valid() else []
		_ray.from = from
		_ray.to = to
		var hit := space.intersect_ray(_ray)
		if not hit.is_empty():
			_land(k, hit["position"], hit["collider"], hit["normal"])
		elif water != null and water.level_at(to) > to.y:
			_land(k, to, null)
		elif to.y < PhysicalObject.FALL_LIMIT:
			_land(k, to, null)
		else:
			_positions[k] = to
			k += 1
			continue
		_remove(k)
	for shell in into_shells:
		var lot: Array = into_shells[shell]
		var amount: float = lot[0]
		shell.take_in(lot[1] / amount, amount, lot[2] / amount, false)
		if _world != null and _world.liquids != null:
			_world.liquids.taken_into_shells += amount
	last_step_ms = (Time.get_ticks_usec() - started) / 1000.0


## The shells of water (LiquidShell) drops can come into now, each with the box round it.
func _shells_now() -> Array:
	var found := []
	var liquids := _world.liquids if _world != null else null
	if liquids == null:
		return found
	for node in liquids.get_big():
		var shell := node as LiquidShell
		if shell != null and not shell.is_discarded() and shell.merge_into == null:
			found.append([shell, shell.get_bounds().grow(0.05)])
	return found


## Does drop k, moving from `from` to `to`, come into one of `shells` (see _shells_now())? Then its
## water is added to what that shell takes in this step (`into`: the shell → [water (m³), water ×
## where it came in, water × velocity]), and it is gone; so does one already in a shell (a parcel
## that came into it as it broke off its body). Not into the shell it was thrown out of, for
## LiquidShell.OUT_CLEAR.
func _into_shell(k: int, from: Vector3, to: Vector3, shells: Array, into: Dictionary[LiquidShell, Array]) -> bool:
	var way := AABB(from, Vector3.ZERO).expand(to)
	for entry: Array in shells:
		var shell: LiquidShell = entry[0]
		if not (entry[1] as AABB).intersects(way):
			continue
		if _shells[k] == shell.get_instance_id() and _ages[k] < LiquidShell.OUT_CLEAR:
			continue
		var t := shell.entry(from, to)
		if t < 0.0:
			continue
		var amount := _volumes[k]
		var lot: Array = into.get(shell, [0.0, Vector3.ZERO, Vector3.ZERO])
		lot[0] += amount
		lot[1] += from.lerp(to, t) * amount
		lot[2] += _velocities[k] * amount
		into[shell] = lot
		return true
	return false


func _process(_delta: float) -> void:
	var shown := _positions.size()
	multimesh.visible_instance_count = shown
	if shown == 0:
		return
	var fraction := Engine.get_physics_interpolation_fraction()
	for k in shown:
		var velocity := _velocities[k]
		var speed := velocity.length()
		var radius := _radii[k]
		var along := velocity / speed if speed > 0.01 else Vector3.DOWN
		var across := along.cross(Vector3.RIGHT if absf(along.x) < 0.9 else Vector3.FORWARD).normalized()
		var third := along.cross(across)
		var streak := minf(1.0 + speed * STREAK_TIME / (2.0 * radius), MAX_STREAK)
		var basis := Basis(across * radius, along * radius * streak, third * radius)
		multimesh.set_instance_transform(k, Transform3D(basis, _previous[k].lerp(_positions[k], fraction)))


## Drop k landed at `at` on `collider` (null: the water lying on the terrain, or nothing), whose
## surface faces `normal` there. On a floor it lands; on a wall, a rock's side or a character it
## becomes water touching it (a body of one parcel, Liquids.add_touching()), which runs down it.
func _land(k: int, at: Vector3, collider: Object, normal := Vector3.UP) -> void:
	var amount := _volumes[k]
	var rock := collider as Rock
	var liquids := _world.liquids if _world != null else null
	if normal.y < LiquidBody.FLOOR_NORMAL and liquids != null and not (rock != null and rock.get_rid() != _sources[k] and liquids.catches(rock, at, _radii[k])):
		var velocity := _velocities[k]
		velocity -= normal * minf(velocity.dot(normal), 0.0)
		if liquids.add_touching(at + normal * _radii[k] * LiquidBody.LAND_REACH, velocity, amount) != null:
			_splash(at, k)
			return
	if rock != null and rock.get_rid() != _sources[k]:
		# (Water that ran out of a rock's hollow doesn't fall back into it.)
		var pocket := WaterPocket.attach(rock)
		if pocket != null:
			amount -= pocket.catch_water(at, amount, _radii[k], _velocities[k])
	var water := _world.water if _world != null else null
	if amount > 0.0 and water != null:
		water.add(at, amount, water.cell_size, _velocities[k])
	_splash(at, k)


## Drop k's small splash where it landed, within the budget.
func _splash(at: Vector3, k: int) -> void:
	if _splash_budget >= 1.0 and _world != null:
		_splash_budget -= 1.0
		_world.emit_effect(&"water_drop", at, {"volume": _volumes[k], "speed": _velocities[k].length()})


## Removes drop k (the last drop takes its place).
func _remove(k: int) -> void:
	var last := _positions.size() - 1
	if k != last:
		_positions[k] = _positions[last]
		_previous[k] = _previous[last]
		_velocities[k] = _velocities[last]
		_volumes[k] = _volumes[last]
		_radii[k] = _radii[last]
		_ages[k] = _ages[last]
		_sources[k] = _sources[last]
		_shells[k] = _shells[last]
	_positions.resize(last)
	_previous.resize(last)
	_velocities.resize(last)
	_volumes.resize(last)
	_radii.resize(last)
	_ages.resize(last)
	_sources.resize(last)
	_shells.resize(last)
