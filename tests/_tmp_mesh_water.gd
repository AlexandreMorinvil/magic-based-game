extends "res://tests/smoke_test.gd"
## Scratch (prototype/mesh-water): stages giant water drawn out of the pond (a ball, a wall, thrown,
## sent as a wave), checks that no water is lost, prints costs, and takes screenshots (with --shots=).
## Scenes: --only=ball,wall,wave (all by default).

var world: World
var bending: WaterBendingAbility
var stand := Vector3.ZERO
var out_dir := Vector3.ZERO
var side_camera: Camera3D


func _run() -> void:
	await _frames(3)
	player = main.player
	dummy = main.world.get_node("Characters/TrainingDummy")
	rig = main.camera_rig
	hud = main.hud
	magic = player.magic as ElementalMagic
	rock_ability = magic.abilities[0] as RockManipulationAbility
	terrain = main.world.terrain
	home = player.spawn_position
	(player.controller as PlayerInput).sprint_mode = PlayerInput.SprintMode.HOLD
	await _test_flow()
	world = main.world
	water_volume_at_start = world.total_water_volume()
	await _tap(&"switch_element")
	await _frames(2)
	bending = magic.abilities[0] as WaterBendingAbility
	WaterBendingAbility.giant = true
	_check("water bending, giant", bending != null)
	if _is_wanted("parcels"):
		await _scene_parcels()
	if _is_wanted("ball"):
		await _scene_ball()
	if _is_wanted("wall"):
		await _scene_wall()
	if _is_wanted("wave"):
		await _scene_wave()
	print("DONE failures=", failures)
	quit(1 if failures > 0 else 0)


## Draws the pond (as much as giant_volume) from its shore, facing the arena's middle afterwards.
func _draw_pond() -> LiquidShell:
	world.reset_arena()
	await _frames(5)
	magic.mastery = 4
	magic.energy = magic.max_energy
	var middle := Vector2(Arena.POND_CENTER.x, Arena.POND_CENTER.y)
	var to_arena := (Vector2.ZERO - middle).normalized()
	var shore := _shore_along(to_arena) + to_arena * 2.0
	stand = Vector3(shore.x, 0.0, shore.y)
	out_dir = Vector3(to_arena.x, 0.0, to_arena.y)
	await _teleport(stand, atan2(out_dir.x, out_dir.z))
	await _aim_at(Vector3(middle.x, Arena.POND_LEVEL, middle.y))
	var before := world.total_water_volume()
	await _click()
	var shell := bending.shell
	_check("a click draws the pond into one surface", shell != null and shell.get_volume() > 20.0, "%.1f m³" % (shell.get_volume() if shell != null else 0.0))
	_check("drawing loses nothing", absf(world.total_water_volume() - before) < 1e-3, "%.4f -> %.4f" % [before, world.total_water_volume()])
	return shell


## Today's water for comparison: 1 m³ of parcels held, from the same views.
func _scene_parcels() -> void:
	WaterBendingAbility.giant = false
	world.reset_arena()
	await _frames(5)
	magic.mastery = 4
	magic.energy = magic.max_energy
	var middle := Vector2(Arena.POND_CENTER.x, Arena.POND_CENTER.y)
	var to_arena := (Vector2.ZERO - middle).normalized()
	var shore := _shore_along(to_arena) + to_arena * 2.0
	stand = Vector3(shore.x, 0.0, shore.y)
	out_dir = Vector3(to_arena.x, 0.0, to_arena.y)
	await _teleport(stand, atan2(out_dir.x, out_dir.z))
	bending.draw_volume = 1.0
	await _aim_at(Vector3(middle.x, Arena.POND_LEVEL, middle.y))
	await _click()
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	await _frames(90)
	await _shot("parcels_01_held.png")
	if bending.body != null:
		var focus := bending.body.get_center()
		var camera := _make_camera(focus + _side(out_dir) * 4.0 + Vector3.UP * 1.0 - out_dir * 1.0, focus)
		await _shot("parcels_02_held_close.png")
		camera.queue_free()
		rig.camera.current = true
	await _aim_at(player.get_center() + out_dir * 10.0 + Vector3.DOWN * 1.2)
	await _click()
	await _watch("parcels_03_thrown", stand + out_dir * 6.0, 8.0, [6, 14, 24])
	WaterBendingAbility.giant = true


func _scene_ball() -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	for i in 35:
		await physics_frame
	await _side_shot("ball_00_rising.png", shell, 12.0)
	# Turn to face the arena: the water comes round in front.
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	var costs := []
	for i in 150:
		await physics_frame
		if i >= 60:
			costs.append(world.liquids.last_big_step_ms)
	print("held ball: %.1f m³, %d points, step %.2f ms (mean of %d), center %s" % [shell.get_volume(), shell.get_point_count(), _mean(costs), costs.size(), shell.get_center()])
	await _shot("ball_01_held.png")
	await _side_shot("ball_02_held_side.png", shell, 13.0)
	# Thrown at the ground ahead.
	var before := world.total_water_volume()
	await _aim_at(player.get_center() + out_dir * 14.0 + Vector3.DOWN * 1.2)
	await _click()
	_check("thrown", shell.holder == null)
	await _watch("ball_03_thrown", shell.get_center() + out_dir * 7.0, 15.0, [8, 22, 32, 42, 60, 90])
	await _frames(240)
	var after := world.total_water_volume()
	_check("the thrown ball lands, losing nothing", not is_instance_valid(shell) or shell.is_discarded(), "")
	_check("water kept after the ball's landing", absf(after - before) < 0.01, "%.4f -> %.4f (%.4f in drops, %.4f in bodies)" % [before, after, world.drops.total_volume(), world.liquids.total_volume()])


func _scene_wall() -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	await _frames(60)
	await _press(&"debug_water_form")
	_check("V turns it into a wall", shell.form == LiquidShell.Form.WALL)
	var costs := []
	for i in 30:
		await physics_frame
	await _side_shot("wall_00_forming.png", shell, 15.0)
	for i in 120:
		await physics_frame
		if i >= 40:
			costs.append(world.liquids.last_big_step_ms)
	print("held wall: %.1f m³, step %.2f ms, bounds %s" % [shell.get_volume(), _mean(costs), shell.get_bounds().size])
	await _shot("wall_01_held.png")
	await _side_shot("wall_02_held_side.png", shell, 15.0)
	await _front_shot("wall_03_held_front.png", shell)
	# Thrown, low, along the ground ahead: it slams down as a wave of a kind.
	var before := world.total_water_volume()
	await _aim_at(player.get_center() + out_dir * 16.0 + Vector3.DOWN * 0.8)
	await _click()
	await _watch("wall_04_thrown", shell.get_center() + out_dir * 7.0, 18.0, [8, 20, 30, 40, 55, 80, 120])
	await _frames(240)
	var after := world.total_water_volume()
	_check("water kept after the wall's landing", absf(after - before) < 0.01, "%.4f -> %.4f" % [before, after])


func _scene_wave() -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	await _frames(60)
	await _press(&"debug_water_form")
	await _frames(120)
	var before := world.total_water_volume()
	await _press(&"debug_water_wave")
	var waves := world.liquids.get_big().filter(func(n: Node3D) -> bool: return n is WaterWave)
	_check("B sends it down as a wave", waves.size() == 1 and shell.feed_wave != null)
	if waves.is_empty():
		return
	var wave: WaterWave = waves[0]
	var focus := stand + out_dir * 9.0
	side_camera = _make_camera(focus + _side(out_dir) * 16.0 + Vector3.UP * 5.0 - out_dir * 2.0, focus + out_dir * 3.0)
	var behind := _make_camera(stand - out_dir * 6.0 + Vector3.UP * 6.0, stand + out_dir * 12.0)
	var frames := [10, 30, 50, 70, 95, 130, 170, 220, 300]
	var costs := []
	var draws := []
	var heights := []
	var frame := 0
	for target: int in frames:
		while frame < target:
			await physics_frame
			frame += 1
			if is_instance_valid(wave) and not wave.is_discarded():
				costs.append(wave.last_step_ms)
				draws.append(wave.last_draw_ms)
				heights.append(wave.get_height())
		var label := "wave_%03d" % target
		side_camera.current = true
		await _shot(label + "_side.png")
		behind.current = true
		await _shot(label + "_behind.png")
		if is_instance_valid(wave) and not wave.is_discarded():
			print("frame %d: wave %.1f m³, %.2f m high at most, middle %s; shell %.1f m³" % [target, wave.get_volume(), wave.get_height(), wave.get_center(), shell.get_volume() if is_instance_valid(shell) else 0.0])
	print("wave step %.2f ms, draw %.2f ms (means), highest %.2f m" % [_mean(costs), _mean(draws), heights.max() if not heights.is_empty() else 0.0])
	side_camera.queue_free()
	behind.queue_free()
	rig.camera.current = true
	await _frames(200)
	var after := world.total_water_volume()
	_check("the wave lies down into the water on the terrain", not is_instance_valid(wave) or wave.is_discarded())
	_check("water kept after the wave", absf(after - before) < 0.01, "%.4f -> %.4f" % [before, after])


## Screenshots at `frames` (physics frames from now) from a camera to the side of `focus`.
func _watch(label: String, focus: Vector3, distance: float, frames: Array) -> void:
	side_camera = _make_camera(focus + _side(out_dir) * distance + Vector3.UP * 4.0, focus)
	var frame := 0
	for target: int in frames:
		while frame < target:
			await physics_frame
			frame += 1
		await _shot("%s_%03d.png" % [label, target])
	side_camera.queue_free()
	rig.camera.current = true


func _side_shot(file_name: String, shell: LiquidShell, distance: float) -> void:
	var focus := shell.get_center()
	var camera := _make_camera(focus + _side(out_dir) * distance + Vector3.UP * 2.5 - out_dir * 2.0, focus)
	await _shot(file_name)
	camera.queue_free()
	rig.camera.current = true


func _front_shot(file_name: String, shell: LiquidShell) -> void:
	var focus := shell.get_center()
	var camera := _make_camera(focus + out_dir * 12.0 + _side(out_dir) * 4.0 + Vector3.UP * 1.5, (focus + player.get_center()) * 0.5)
	await _shot(file_name)
	camera.queue_free()
	rig.camera.current = true


func _make_camera(from: Vector3, to: Vector3) -> Camera3D:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.look_at_from_position(from, to)
	camera.current = true
	return camera


static func _side(direction: Vector3) -> Vector3:
	return Vector3(-direction.z, 0.0, direction.x)


static func _mean(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var sum := 0.0
	for v: float in values:
		sum += v
	return sum / values.size()
