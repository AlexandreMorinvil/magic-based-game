extends "res://tests/smoke_test.gd"
## Scratch (prototype/mesh-water): stages giant water drawn out of the pond (a ball, a wall, thrown,
## sent as a wave, a wave lying down), checks that no water is lost, prints costs (steps, redraws,
## worst frames, GPU with the water drawn and hidden), and takes screenshots (with --shots=).
## Scenes: --only=parcels,ball,wall,wave,lie,downcost (all by default; downcost: a wave lying down,
## timed, without shots). Run it in a window for the costs.

var world: World
var bending: WaterBendingAbility
var stand := Vector3.ZERO
var out_dir := Vector3.ZERO
var side_camera: Camera3D
## Big water's step costs (ms) recorded every physics frame while recording.
var big_costs := []
var recording := false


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
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	world = main.world
	physics_frame.connect(func() -> void:
		if recording:
			big_costs.append(world.liquids.last_big_step_ms))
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
	if _is_wanted("lie"):
		await _scene_lie()
	if _is_wanted("downcost"):
		await _scene_lie_cost()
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
	var gpus := []
	var draws := []
	for i in 150:
		await physics_frame
		if i >= 60:
			costs.append(world.liquids.last_big_step_ms)
			gpus.append(_gpu_ms())
			draws.append(shell.last_draw_ms)
	print("held ball: %.1f m³, %d points, step %.2f ms (mean of %d), draw %.2f ms, gpu frame %.2f ms, center %s" % [shell.get_volume(), shell.get_point_count(), _mean(costs), costs.size(), _mean(draws), _mean(gpus), shell.get_center()])
	await _shot("ball_01_held.png")
	await _side_shot("ball_02_held_side.png", shell, 13.0)
	# The GPU, close up: the ball filling the screen.
	var focus := shell.get_center()
	var close := _make_camera(focus + _side(out_dir) * 3.6 + Vector3.UP * 0.4, focus)
	await _frames(10)
	await _shot("ball_02b_close.png")
	var gpu: Vector2 = await _gpu_ab(shell._view, 96)
	print("gpu, ball filling the screen: %.3f ms drawn, %.3f ms hidden: %.3f ms" % [gpu.x, gpu.y, gpu.x - gpu.y])
	close.queue_free()
	rig.camera.current = true
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	await _frames(30)
	# Thrown at the ground ahead.
	var before := world.total_water_volume()
	await _aim_at(player.get_center() + out_dir * 14.0 + Vector3.DOWN * 1.2)
	big_costs.clear()
	recording = true
	await _click()
	_check("thrown", shell.holder == null)
	await _watch("ball_03_thrown", shell.get_center() + out_dir * 7.0, 15.0, [8, 22, 32, 42, 60, 90])
	print("thrown ball and its flood, first %d frames: big step mean %.2f ms, worst %.2f ms" % [big_costs.size(), _mean(big_costs), big_costs.max() if not big_costs.is_empty() else 0.0])
	await _frames(240)
	recording = false
	var worst_frames := big_costs.filter(func(ms: float) -> bool: return ms > 3.0)
	print("thrown ball, until its flood lay down (%d frames): big step mean %.2f ms, worst %.2f ms, %d frames over 3 ms: %s" % [big_costs.size(), _mean(big_costs), big_costs.max(), worst_frames.size(), str(worst_frames.map(func(ms: float) -> String: return "%.1f" % ms))])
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
	var frames := [10, 30, 50, 70, 95, 130, 170, 220, 245, 260, 275, 300, 330]
	big_costs.clear()
	recording = true
	var costs := []
	var draws := []
	var heights := []
	var gpus := []
	var frame := 0
	for target: int in frames:
		while frame < target:
			await physics_frame
			frame += 1
			if is_instance_valid(wave) and not wave.is_discarded():
				costs.append(wave.last_step_ms)
				draws.append(wave.last_draw_ms)
				gpus.append(_gpu_ms())
				heights.append(wave.get_height())
		var label := "wave_%03d" % target
		side_camera.current = true
		await _shot(label + "_side.png")
		behind.current = true
		await _shot(label + "_behind.png")
		if target == 50 and is_instance_valid(wave):
			side_camera.current = true
			var gpu: Vector2 = await _gpu_ab(wave._view, 96)
			print("gpu, the wave from the side: %.3f ms drawn, %.3f ms hidden: %.3f ms (frames after this one are later than named)" % [gpu.x, gpu.y, gpu.x - gpu.y])
		if is_instance_valid(wave) and not wave.is_discarded():
			print("frame %d: wave %.1f m³, %.2f m high at most, middle %s; shell %.1f m³" % [target, wave.get_volume(), wave.get_height(), wave.get_center(), shell.get_volume() if is_instance_valid(shell) else 0.0])
	recording = false
	print("wave step %.2f ms, draw %.2f ms (means), gpu frame %.2f ms, highest %.2f m" % [_mean(costs), _mean(draws), _mean(gpus), heights.max() if not heights.is_empty() else 0.0])
	var over := big_costs.filter(func(ms: float) -> bool: return ms > 3.0)
	print("wave scene, all big water: step mean %.2f ms, worst %.2f ms over %d frames, %d over 3 ms: %s" % [_mean(big_costs), big_costs.max() if not big_costs.is_empty() else 0.0, big_costs.size(), over.size(), str(over.map(func(ms: float) -> String: return "%.1f" % ms))])
	side_camera.queue_free()
	behind.queue_free()
	rig.camera.current = true
	await _frames(200)
	var after := world.total_water_volume()
	_check("the wave lies down into the water on the terrain", not is_instance_valid(wave) or wave.is_discarded())
	_check("water kept after the wave", absf(after - before) < 0.01, "%.4f -> %.4f" % [before, after])


## A wave lying down, without shots: how long it takes, and the cost of its steps, of the water on
## the terrain's ticks and of whole frames meanwhile.
func _scene_lie_cost() -> void:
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
	if waves.is_empty():
		return
	var wave: WaterWave = waves[0]
	var waited := 0
	while is_instance_valid(wave) and not wave._lying and waited < 900:
		await physics_frame
		waited += 1
	_check("the wave starts lying down", is_instance_valid(wave) and wave._lying, "after %d frames" % waited)
	var steps := []
	var ticks := []
	var frame_ms := []
	var last := Time.get_ticks_usec()
	var lying := 0
	while is_instance_valid(wave) and not wave.is_discarded() and lying < 600:
		await physics_frame
		var now := Time.get_ticks_usec()
		frame_ms.append((now - last) / 1000.0)
		last = now
		lying += 1
		ticks.append(world.water.tick_ms)
		if is_instance_valid(wave):
			steps.append(wave.last_step_ms)
	# The water on the terrain after: its tiles woken by the landing, until they settle.
	var after_ticks := []
	var most_awake := 0
	var busy_until := 0
	var resumed := 0
	for i in 900:
		await physics_frame
		if paused:
			main.resume() # (The window lost focus: this measures the water, not the pause.)
			resumed += 1
		if i < 60:
			after_ticks.append(world.water.tick_ms)
		most_awake = maxi(most_awake, world.water.awake_tile_count())
		if world.water.tick_ms > 1.0:
			busy_until = i
		if i % 120 == 0:
			print("  +%.0f s after: field tick %.2f ms, %d tiles awake, average %.2f ms, paused %s" % [i / 60.0, world.water.tick_ms, world.water.awake_tile_count(), world.water.average_ms, paused])
	print("the water on the terrain after: up to %d tiles awake, ticks over 1 ms until %.1f s after (resumed %d times)" % [most_awake, busy_until / 60.0, resumed])
	print("lying down: %d frames (%.2f s); wave step mean %.2f ms, worst %.2f ms; field tick mean %.2f ms, worst %.2f ms; frames worst %.1f ms; field tick the second after: mean %.2f ms, worst %.2f ms" % [lying, lying / 60.0, _mean(steps), steps.max(), _mean(ticks), ticks.max(), frame_ms.max(), _mean(after_ticks), after_ticks.max()])
	await _frames(120)
	_check("water kept while lying down", absf(world.total_water_volume() - before) < 0.01, "%.4f -> %.4f" % [before, world.total_water_volume()])


## A wave lying down into the water on the terrain: shots as it starts, and while it goes.
func _scene_lie() -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	await _frames(60)
	await _press(&"debug_water_form")
	await _frames(120)
	await _press(&"debug_water_wave")
	var waves := world.liquids.get_big().filter(func(n: Node3D) -> bool: return n is WaterWave)
	if waves.is_empty():
		return
	var wave: WaterWave = waves[0]
	var waited := 0
	while is_instance_valid(wave) and not wave._lying and waited < 900:
		await physics_frame
		waited += 1
	_check("the wave starts lying down", is_instance_valid(wave) and wave._lying, "after %d frames" % waited)
	var focus := wave.get_center()
	var from_side := _make_camera(focus + _side(out_dir) * 13.0 + Vector3.UP * 6.0 - out_dir * 3.0, focus)
	var before_shot := _make_camera(focus - out_dir * 10.0 + Vector3.UP * 7.0, focus)
	var shot := 0
	for after: int in [0, 6, 14, 24, 36, 50]:
		while shot < after:
			await physics_frame
			shot += 1
		from_side.current = true
		await _shot("lie_%02d_side.png" % after)
		before_shot.current = true
		await _shot("lie_%02d_behind.png" % after)
		print("lying +%d: wave %s" % [after, ("%.1f m³" % wave.get_volume()) if is_instance_valid(wave) and not wave.is_discarded() else "gone"])
	from_side.queue_free()
	before_shot.queue_free()
	rig.camera.current = true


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


## GPU time (ms) of frames with `view` drawn and with it hidden, taking turns every 8 frames over
## `count` frames (the first 3 of each 8 are not counted: the GPU's time comes a frame or two late).
func _gpu_ab(view: VisualInstance3D, count: int) -> Vector2:
	var shown := []
	var hidden := []
	var layers := view.layers
	for f in count:
		var block := (f / 8) % 2
		view.layers = layers if block == 0 else 0
		await process_frame
		if f % 8 >= 3:
			(shown if block == 0 else hidden).append(_gpu_ms())
	view.layers = layers
	return Vector2(_mean(shown), _mean(hidden))


## The GPU's time (ms) for the last frame drawn.
func _gpu_ms() -> float:
	return RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())


static func _mean(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var sum := 0.0
	for v: float in values:
		sum += v
	return sum / values.size()
