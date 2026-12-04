class_name Liquids
extends Node3D
## Every body of water in the air (LiquidBody), as one node under World (World.liquids). The bodies
## are its children. Each physics frame it:
## - moves every body one step (each moves its parcels, lands those that touch something, and
##   splits into the groups still linked together);
## - merges bodies whose parcels touch;
## - keeps the parcels of all the bodies within a budget (MAX_TOTAL_PARCELS): past it, the nearest
##   two parcels of the body with the most become one, a few each frame.
## It also does what the bodies share: the queries for what is near them (anything_in(), cast()),
## and giving the water of a parcel that landed to the hollow of a rock or to the water lying on the
## terrain (deposit()), with a splash (a few a second at most).
##
## Its water is never lost: World counts it (total_volume()), and clear() discards it on a reset.

## Emitted for every parcel that lands, with the water it carried (m³).
signal landed(at: Vector3, volume: float)

## Most parcels in all the bodies together (the cost of the water in the air grows with them).
const MAX_TOTAL_PARCELS := 256
## Past this many bodies, groups that come apart stay in their body (they still move apart: only
## drawing and holding treat a body as one).
const MAX_BODIES := 40
## Over the parcel budget, at most this many pairs of parcels become one per physics frame.
const BUDGET_MERGES_PER_FRAME := 8
## Effects where parcels land: a drop's splash at most DROP_EFFECTS_PER_SECOND. A parcel of at
## least SPLASH_VOLUME (m³) landing at SPLASH_SPEED (m/s) or faster throws up a splash of spray
## instead, at most SPLASH_EFFECTS_PER_SECOND (they are big: a pour would hide in them).
const DROP_EFFECTS_PER_SECOND := 12.0
const SPLASH_EFFECTS_PER_SECOND := 3.0
const SPLASH_VOLUME := 0.2
const SPLASH_SPEED := 3.0
## Parcels landing spread their water over this many times their radius (at least one column).
const LANDING_SPREAD := 1.5
## A body of water hitting something at SPLASH_MIN_SPEED (m/s) or faster makes a splash (splash()):
## a big one from SPLAT_VOLUME (m³) of water, a drop's small splash for less.
const SPLASH_MIN_SPEED := 3.0
const SPLAT_VOLUME := 0.02
## Most bodies (characters, rocks) one shell or wave feels at once (see bodies_in()).
const MAX_BIG_CONTACTS := 16
## Most things (rocks, characters, structures) a body of water looks at near it in a step (things_in()).
const MAX_NEAR := 8
## Two masses of water meeting at WaterWave clash speeds throw up, from the water where they met, up to
## WAVE_CROWN_BODIES bodies of CROWN_VOLUME (m³) (WAVE_CROWN_PER_SPEED per m/s they met at) and twice
## as many drops.
const WAVE_CROWN_BODIES := 10
const WAVE_CROWN_PER_SPEED := 0.7
const CROWN_VOLUME := 0.08
## Clashes of water (water_clash effects) at most this many a second.
const CLASH_EFFECTS_PER_SECOND := 4.0

var _bodies: Array[LiquidBody] = []
## PROTOTYPE (prototype/mesh-water): big water drawn as meshes, stepped after the bodies: held or
## thrown shells (LiquidShell) and waves (WaterWave).
var _big: Array[Node3D] = []
## The waves among them (in the same order), for finding the waves near something without going
## through every shell (waves_near()).
var _waves: Array[WaterWave] = []
## Time (ms) the last physics step of the big water took.
var last_big_step_ms := 0.0
var _world: World
var _space: PhysicsDirectSpaceState3D
var _ray: PhysicsRayQueryParameters3D
var _box: PhysicsShapeQueryParameters3D
var _box_shape: BoxShape3D
var _bodies_query: PhysicsShapeQueryParameters3D
var _bodies_shape: BoxShape3D
var _obstacle_ray: PhysicsRayQueryParameters3D
var _drop_budget := 0.0
var _splash_budget := 0.0
var _clash_budget := 0.0
## Waves that met another and are being taken in by it (the one taken in → the one taking it in).
var _wave_links: Dictionary[WaterWave, WaterWave] = {}
## Time (ms) the last physics step of all the bodies took (for measuring their cost).
var last_step_ms := 0.0
## Water meeting water so far (for checks and the debug view): clashes of bodies, of shells, of waves,
## and water taken into a shell (from the air, drops, waves) or landed in a wave.
var clashes := 0
var taken_into_shells := 0.0
var landed_in_waves := 0.0


func _init() -> void:
	name = "Liquids"
	# After rocks' hollows (WaterPocket) have fed their pours this frame.
	process_physics_priority = 2
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collision_mask = PhysicsLayers.CHARACTERS | PhysicsLayers.STRUCTURES | PhysicsLayers.OBJECTS
	_ray.hit_from_inside = false
	_box_shape = BoxShape3D.new()
	_box = PhysicsShapeQueryParameters3D.new()
	_box.shape = _box_shape
	_box.collision_mask = _ray.collision_mask
	_bodies_shape = BoxShape3D.new()
	_bodies_query = PhysicsShapeQueryParameters3D.new()
	_bodies_query.shape = _bodies_shape
	_bodies_query.collision_mask = PhysicsLayers.CHARACTERS | PhysicsLayers.OBJECTS
	_obstacle_ray = PhysicsRayQueryParameters3D.new()
	_obstacle_ray.collision_mask = PhysicsLayers.STRUCTURES | PhysicsLayers.OBJECTS
	_obstacle_ray.hit_from_inside = false


func _enter_tree() -> void:
	_world = World.of(self)


func get_world() -> World:
	return _world


## A new body of `water_volume` m³ of water (water already taken from somewhere) round `center`.
func spawn(water_volume: float, center: Vector3, velocity := Vector3.ZERO) -> LiquidBody:
	var body := LiquidBody.create(water_volume, center, velocity)
	add(body)
	return body


## Adds a body made elsewhere (LiquidBody.create(), a group that came apart).
func add(body: LiquidBody) -> void:
	_bodies.append(body)
	add_child(body)


## PROTOTYPE: adds a shell (LiquidShell) or a wave (WaterWave).
func add_big(node: Node3D) -> void:
	_big.append(node)
	if node is WaterWave:
		_waves.append(node as WaterWave)
	add_child(node)


## PROTOTYPE: the shells and waves now.
func get_big() -> Array[Node3D]:
	_prune_big()
	return _big.duplicate()


func _prune_big() -> void:
	for k in range(_big.size() - 1, -1, -1):
		var node := _big[k]
		if not is_instance_valid(node) or node.is_queued_for_deletion() or node.call(&"is_discarded"):
			_big.remove_at(k)
	for k in range(_waves.size() - 1, -1, -1):
		var wave := _waves[k]
		if not is_instance_valid(wave) or wave.is_queued_for_deletion() or wave.is_discarded():
			_waves.remove_at(k)


## The bodies in the air now.
func get_bodies() -> Array[LiquidBody]:
	_prune()
	return _bodies.duplicate()


func body_count() -> int:
	_prune()
	return _bodies.size()


func parcel_count() -> int:
	var sum := 0
	for body in _bodies:
		sum += body.get_parcel_count()
	return sum


## Water in all the bodies (m³).
func total_volume() -> float:
	var sum := 0.0
	for body in _bodies:
		if not body.is_discarded():
			sum += body.get_volume()
	for node in _big:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			sum += node.call(&"get_volume")
	return sum


func has_room_for_body() -> bool:
	return _bodies.size() < MAX_BODIES


## Removes every body without giving its water back (the arena's reset puts all the water back).
func clear() -> void:
	for body in _bodies:
		if is_instance_valid(body):
			body.discard()
	_bodies.clear()
	for node in _big:
		if is_instance_valid(node):
			node.call(&"discard")
	_big.clear()
	_waves.clear()
	_wave_links.clear()


func _physics_process(delta: float) -> void:
	_drop_budget = minf(_drop_budget + DROP_EFFECTS_PER_SECOND * delta, 3.0)
	_splash_budget = minf(_splash_budget + SPLASH_EFFECTS_PER_SECOND * delta, 1.0)
	_clash_budget = minf(_clash_budget + CLASH_EFFECTS_PER_SECOND * delta, 2.0)
	_space = get_world_3d().direct_space_state
	_step_big(delta)
	_meet_big()
	if _bodies.is_empty():
		last_step_ms = 0.0
		return
	var started := Time.get_ticks_usec()
	# Groups that come apart this step are added as new bodies: they move from the next step.
	var stepping := _bodies.duplicate()
	for body: LiquidBody in stepping:
		if is_instance_valid(body) and not body.is_discarded():
			body.step(delta)
	_prune()
	_bodies_into_shells(delta)
	_merge_touching()
	_keep_budget()
	last_step_ms = (Time.get_ticks_usec() - started) / 1000.0


## PROTOTYPE: steps the shells and waves (before the bodies: a shell's crown is a body).
func _step_big(delta: float) -> void:
	if _big.is_empty():
		last_big_step_ms = 0.0
		return
	var started := Time.get_ticks_usec()
	for node in _big.duplicate():
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.call(&"step", delta)
	_prune_big()
	last_big_step_ms = (Time.get_ticks_usec() - started) / 1000.0


#region Shared by the bodies

## The characters and rocks (and other physical objects) in a box of `size` m placed by `place`
## (its middle and axes), apart from `exclude`: each once, at most MAX_BIG_CONTACTS of them. Big
## water pushes them (WaterPush) and rocks block it.
func bodies_in(place: Transform3D, size: Vector3, exclude: Array[RID]) -> Array[CollisionObject3D]:
	var found: Array[CollisionObject3D] = []
	if _space == null:
		return found
	_bodies_shape.size = size
	_bodies_query.transform = place
	_bodies_query.exclude = exclude
	for result in _space.intersect_shape(_bodies_query, MAX_BIG_CONTACTS):
		var body := result["collider"] as CollisionObject3D
		if body != null and not found.has(body):
			found.append(body)
	return found


## What blocks big water on the way from `from` to `to` (rocks, other physical objects,
## structures; not characters, nor the terrain): intersect_ray()'s result.
func cast_obstacle(from: Vector3, to: Vector3) -> Dictionary:
	if _space == null:
		return {}
	_obstacle_ray.from = from
	_obstacle_ray.to = to
	return _space.intersect_ray(_obstacle_ray)


## What a body can land on or hit (rocks, characters, structures) in `box`, apart from `exclude`: at
## most MAX_NEAR of them. When there is anything, its parcels look further, with a ray each (cast()),
## and the rocks among them that move push its parcels out of their way.
func things_in(box: AABB, exclude: Array[RID]) -> Array[Object]:
	var found: Array[Object] = []
	if _space == null:
		return found
	_box_shape.size = box.size
	_box.transform = Transform3D(Basis.IDENTITY, box.get_center())
	_box.exclude = exclude
	for result in _space.intersect_shape(_box, MAX_NEAR):
		var thing: Object = result["collider"]
		if thing != null and not found.has(thing):
			found.append(thing)
	return found


## The waves (WaterWave) whose water may be in `box`: free water coming down into one lands in it.
func waves_near(box: AABB) -> Array[WaterWave]:
	var found: Array[WaterWave] = []
	for wave in _waves:
		if not is_instance_valid(wave) or wave.is_discarded() or wave.is_lying():
			continue
		if wave.get_wet_bounds().intersects(box):
			found.append(wave)
	return found


## Two masses of water met at `at`, along `axis`, closing at `speed` (m/s), the smaller of them
## `water_volume` m³: a water_clash effect (spray thrown out across the axis, a burst, a slap of
## water), at most CLASH_EFFECTS_PER_SECOND. (The water thrown up is simulated by whoever met.)
func clash(at: Vector3, axis: Vector3, water_volume: float, speed: float) -> void:
	clashes += 1
	if _world == null or speed < SPLASH_MIN_SPEED or _clash_budget < 1.0:
		return
	_clash_budget -= 1.0
	_world.emit_effect(&"water_clash", at, {"volume": water_volume, "speed": speed, "mass": water_volume * WaterField.DENSITY,
		"radius": 0.62 * pow(maxf(water_volume, 0.0), 1.0 / 3.0), "normal": axis})


## What a parcel moving from `from` to `to` hits (apart from `exclude`): intersect_ray()'s result.
func cast(from: Vector3, to: Vector3, exclude: Array[RID]) -> Dictionary:
	if _space == null:
		return {}
	_ray.from = from
	_ray.to = to
	_ray.exclude = exclude
	return _space.intersect_ray(_ray)


## Would water (of `radius` m) touching `rock` at `at` fall into its hollow?
func catches(rock: Rock, at: Vector3, radius: float) -> bool:
	var pocket := WaterPocket.attach(rock)
	return pocket != null and pocket.can_catch(at, radius)


## A body of water hit something: `water_volume` m³ of it, at `speed` (m/s, its mean), around `at`,
## on a surface facing `normal` (`in_water`: mostly into the water lying on the terrain). One splash
## for the lot (see LiquidBody.IMPACT_WINDOW): a splash of the water (water_splash) when it fell
## into water, a splat thrown off the surface it hit (water_splat) otherwise; a drop's small splash
## when it was little water. Slower than SPLASH_MIN_SPEED, nothing.
func splash(at: Vector3, normal: Vector3, water_volume: float, speed: float, in_water: bool) -> void:
	if _world == null or speed < SPLASH_MIN_SPEED:
		return
	if water_volume < SPLAT_VOLUME:
		if _drop_budget >= 1.0:
			_drop_budget -= 1.0
			_world.emit_effect(&"water_drop", at, {"volume": water_volume, "speed": speed})
		return
	if _splash_budget < 1.0:
		return
	_splash_budget -= 1.0
	var details := {"volume": water_volume, "speed": speed, "mass": water_volume * WaterField.DENSITY, "radius": 0.62 * pow(water_volume, 1.0 / 3.0), "normal": normal}
	if in_water:
		details["water_landed"] = true
		_world.emit_effect(&"water_splash", at, details)
	else:
		_world.emit_effect(&"water_splat", at, details)


## A drop (WaterDrops) that hit a wall or a rock's side: it becomes a body of one parcel touching it,
## which runs down it as the water of a body does. Returns null when there are too many bodies (the
## drop lands as before).
func add_touching(at: Vector3, velocity: Vector3, water_volume: float) -> LiquidBody:
	if not has_room_for_body():
		return null
	var body := LiquidBody.single(water_volume, at, velocity)
	add(body)
	return body


## A parcel carrying `water_volume` m³ (of `radius` m, moving at `speed` m/s) landed at `at`: into
## `wave`'s water if it came down into a wave, or into the hollow of `rock` as much as fits (if it
## landed on one), the rest into the water lying on the terrain there, pushing that water the way the
## parcel was moving (`velocity`, m/s: see WaterField.add()).
func deposit(at: Vector3, water_volume: float, radius: float, speed: float, rock: Rock = null, velocity := Vector3.ZERO, wave: WaterWave = null) -> void:
	var amount := water_volume
	if wave != null and is_instance_valid(wave) and not wave.is_discarded():
		wave.add_water(at, amount, maxf(radius * LANDING_SPREAD, WaterWave.CELL), velocity)
		landed_in_waves += amount
		amount = 0.0
	if rock != null:
		var pocket := WaterPocket.attach(rock)
		if pocket != null:
			amount -= pocket.catch_water(at, amount, radius, velocity)
	var water := _world.water if _world != null else null
	if amount > 0.0 and water != null:
		water.add(at, amount, maxf(radius * LANDING_SPREAD, water.cell_size), velocity)
	landed.emit(at, water_volume)
	if _world == null:
		return
	if water_volume >= SPLASH_VOLUME and speed >= SPLASH_SPEED and _splash_budget >= 1.0:
		_splash_budget -= 1.0
		_world.emit_effect(&"water_splash", at, {"volume": water_volume, "speed": speed, "radius": radius, "mass": water_volume * WaterField.DENSITY, "water_landed": true})
	elif _drop_budget >= 1.0:
		_drop_budget -= 1.0
		_world.emit_effect(&"water_drop", at, {"volume": water_volume, "speed": speed})

#endregion

#region Water meeting water

## Big water meeting big water, after it moved:
## - Shells that touch knock together (LiquidShell.meet()); then the one held, or else the bigger,
##   takes the other in (it drains into it, pressed against it if it is held). Held by two different
##   benders, they press against each other instead, each keeping its own.
## - A wave's water running into a shell held goes into it (WaterWave.give_to()): a bender's wall takes
##   a wave in, all of it if the wall stands on the ground, what runs higher than its bottom if not.
## - Waves whose water touches become one water: the one pushing harder against the other takes the
##   other's water in as it comes into its window (WaterWave.take_from()), the other stops being
##   driven, and so does the winner unless it pushed at least twice as hard. Water is thrown up where
##   they met, more the harder.
func _meet_big() -> void:
	if not _wave_links.is_empty():
		for taken: WaterWave in _wave_links.keys():
			var taker: WaterWave = _wave_links[taken]
			if not is_instance_valid(taken) or taken.is_discarded() or taken.is_lying() or not is_instance_valid(taker) or taker.is_discarded() or taker.is_lying():
				_wave_links.erase(taken)
				continue
			taker.take_from(taken)
	if _big.size() < 2:
		return
	var shells: Array[LiquidShell] = []
	var waves: Array[WaterWave] = []
	for node in _big:
		if not is_instance_valid(node) or node.is_queued_for_deletion() or node.call(&"is_discarded"):
			continue
		if node is LiquidShell:
			shells.append(node as LiquidShell)
		elif node is WaterWave and not (node as WaterWave).is_lying():
			waves.append(node as WaterWave)
	# (Only pairs whose boxes meet, or one merging into the other, can do anything: see _meet_shells().
	# A step moves the boxes, meeting doesn't.)
	var boxes: Array[AABB] = []
	for shell in shells:
		boxes.append(shell.get_bounds())
	for a in shells.size():
		var first := shells[a]
		var box := boxes[a]
		for b in range(a + 1, shells.size()):
			var second := shells[b]
			if box.intersects(boxes[b]) or first.merge_into == second or second.merge_into == first:
				_meet_shells(first, second)
	# A wave running into water held (a bender's wall) goes into it (WaterWave.give_to()).
	for shell in shells:
		if shell.holder == null or shell.merge_into != null or shell.is_discarded():
			continue
		var box := shell.get_bounds()
		for wave in waves:
			if wave.get_wet_bounds().intersects(box):
				taken_into_shells += wave.give_to(shell)
	for a in waves.size():
		for b in range(a + 1, waves.size()):
			_meet_waves(waves[a], waves[b])


## Two shells (see _meet_big()): when they touch, they knock together, then press against each other
## (held by two benders) or one starts draining into the other. Draining into water held, it presses
## against it as it goes, so it splats on its surface rather than going through it.
func _meet_shells(first: LiquidShell, second: LiquidShell) -> void:
	if first.is_discarded() or second.is_discarded():
		return
	if first.merge_into == second or second.merge_into == first:
		var draining := first if first.merge_into == second else second
		var into := second if draining == first else first
		if into.holder != null and draining.get_bounds().intersects(into.get_bounds()):
			draining.push_against(into)
		return
	if not first.get_bounds().intersects(second.get_bounds()) or not first.touches(second):
		return
	first.meet(second)
	if first.holder != null and second.holder != null and first.holder != second.holder:
		first.push_against(second)
		second.push_against(first)
		return
	if first.merge_into != null or second.merge_into != null:
		return # (One of them is already draining into a third.)
	var first_takes := first.holder != null if (first.holder != null) != (second.holder != null) else first.get_volume() >= second.get_volume()
	var taker := first if first_takes else second
	var taken := second if first_takes else first
	taken.merge_with(taker)
	if taker.holder != null:
		taken.push_against(taker)


## Two waves (see _meet_big()): when their water first touches, the one pushing harder starts taking
## the other's water in (_wave_links), drives are stopped, and water is thrown up where they met.
func _meet_waves(first: WaterWave, second: WaterWave) -> void:
	if _wave_links.get(first) == second or _wave_links.get(second) == first:
		return
	if _wave_links.has(first) or _wave_links.has(second):
		return # (Already being taken in by a third.)
	if not first.get_wet_bounds().intersects(second.get_wet_bounds()):
		return
	var at := first.touch_point(second)
	if not at.is_finite():
		return
	var axis := second.get_center() - first.get_center()
	axis.y = 0.0
	axis = axis.normalized() if axis.length_squared() > 1e-6 else Vector3.FORWARD
	var first_momentum := first.get_momentum()
	var second_momentum := second.get_momentum()
	var first_push := maxf(first_momentum.dot(axis), 0.0)
	var second_push := maxf(-second_momentum.dot(axis), 0.0)
	var first_mass := first.get_volume() * WaterField.DENSITY
	var second_mass := second.get_volume() * WaterField.DENSITY
	var closing := 0.0
	if first_mass > 0.0 and second_mass > 0.0:
		closing = (first_momentum / first_mass - second_momentum / second_mass).dot(axis)
	var taker := first if first_push >= second_push else second
	var taken := second if taker == first else first
	taken.stop_driving()
	if minf(first_push, second_push) * 2.0 > maxf(first_push, second_push):
		taker.stop_driving() # (Neither pushed twice as hard: both lose their drive.)
	_wave_links[taken] = taker
	taker.take_from(taken)
	clashes += 1
	if closing >= LiquidBody.CLASH_SPEED:
		_wave_burst(taker, at, axis, closing, minf(first.get_volume(), second.get_volume()))


## Water thrown up where two waves met at `at` (along `axis`, at `speed` m/s): bodies of water and
## drops, taken out of `wave`'s water there, flung up and out across the line they met along.
func _wave_burst(wave: WaterWave, at: Vector3, axis: Vector3, speed: float, size: float) -> void:
	var side := Vector3(-axis.z, 0.0, axis.x)
	var bodies := mini(int(speed * WAVE_CROWN_PER_SPEED * clampf(size / 6.0, 0.4, 1.5)), WAVE_CROWN_BODIES)
	var drops := _world.drops if _world != null else null
	var wanted := bodies * CROWN_VOLUME + bodies * 2 * WaterWave.SPRAY_VOLUME
	var water := wave.take_near(at, wanted, 1.6)
	var per_body := CROWN_VOLUME * water / wanted if wanted > 0.0 else 0.0
	var per_drop := WaterWave.SPRAY_VOLUME * water / wanted if wanted > 0.0 else 0.0
	var left := water
	for k in bodies:
		if per_body <= 0.0 or not has_room_for_body():
			break
		var across := side * randf_range(-1.0, 1.0) + axis * randf_range(-0.3, 0.3)
		spawn(per_body, at + across * 0.6 + Vector3.UP * 0.4, across * speed * randf_range(0.3, 0.6) + Vector3.UP * speed * randf_range(0.5, 0.9))
		left -= per_body
	if drops != null:
		for k in bodies * 2:
			if per_drop <= 0.0:
				break
			var across := side * randf_range(-1.0, 1.0) + axis * randf_range(-0.4, 0.4)
			if drops.emit(at + across * 0.5 + Vector3.UP * 0.3, across * speed * randf_range(0.3, 0.8) + Vector3.UP * speed * randf_range(0.6, 1.1), per_drop):
				left -= per_drop
	if left > 1e-9:
		wave.add_water(at, left, 1.0, Vector3.ZERO) # (What found no room goes back.)
	clash(at + Vector3.UP * 0.3, axis, size, speed)


## Water in the air that came into a shell's water this step goes into it (LiquidBody.give_to(): its
## whole move is looked at, so the box round the shell is grown by the way it went), and splashes where
## it came in fast.
func _bodies_into_shells(delta: float) -> void:
	var any := false
	for node in _big:
		var shell := node as LiquidShell
		if shell == null or not is_instance_valid(shell) or shell.is_discarded() or shell.merge_into != null:
			continue
		var box := shell.get_bounds()
		for body in _bodies:
			if body.get_parcel_count() == 0:
				continue
			if not box.grow(body.get_velocity().length() * delta * 1.5 + 0.1).intersects(body.get_bounds()):
				continue
			var center := body.get_center()
			var given := body.give_to(shell)
			if given.x <= 0.0:
				continue
			any = true
			taken_into_shells += given.x
			var speed := given.y / given.x
			if speed >= LiquidShell.SPLASH_IN_SPEED:
				clash(center, -shell.normal_at(center), given.x, speed)
	if any:
		_prune()

#endregion

#region Merging and the budget

## Bodies whose parcels touch knock together (LiquidBody.collide(): fast ones splash) and become one:
## the one a pour feeds, or else the bigger one, takes in the other.
func _merge_touching() -> void:
	var merged := false
	for a in _bodies.size():
		var first := _bodies[a]
		if first.get_parcel_count() == 0:
			continue
		for b in range(a + 1, _bodies.size()):
			var second := _bodies[b]
			if second.get_parcel_count() == 0 or not first.get_bounds().intersects(second.get_bounds()):
				continue
			if not first.touches(second):
				continue
			first.collide(second)
			if _takes_in(second, first):
				second.absorb(first)
				merged = true
				break # `first` is empty now.
			first.absorb(second)
			merged = true
	if merged:
		_prune()


## Does `a` take in `b` when they merge (rather than the other way round)?
static func _takes_in(a: LiquidBody, b: LiquidBody) -> bool:
	if a.is_fed() != b.is_fed():
		return a.is_fed()
	return a.get_volume() >= b.get_volume()


## Over the parcel budget: the body with the most parcels makes its nearest two one, a few times.
func _keep_budget() -> void:
	var total := parcel_count()
	var merges := 0
	while total > MAX_TOTAL_PARCELS and merges < BUDGET_MERGES_PER_FRAME:
		var most: LiquidBody = null
		for body in _bodies:
			if most == null or body.get_parcel_count() > most.get_parcel_count():
				most = body
		if most == null or not most.merge_nearest():
			return
		total -= 1
		merges += 1


## Forgets bodies that are empty (all landed, merged into another) or discarded.
func _prune() -> void:
	for k in range(_bodies.size() - 1, -1, -1):
		var body := _bodies[k]
		if not is_instance_valid(body) or body.is_discarded() or body.get_parcel_count() == 0:
			_bodies.remove_at(k)
			if is_instance_valid(body) and not body.is_queued_for_deletion():
				body.queue_free()

#endregion
