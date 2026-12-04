extends "res://tests/smoke_test.gd"
## Scratch (prototype/mesh-water): stages giant water drawn out of the pond (a ball, a wall, thrown,
## sent as a wave, a wave lying down), checks that no water is lost, prints costs (steps, redraws,
## worst frames, GPU with the water drawn and hidden), and takes screenshots (with --shots=).
## Scenes: --only=parcels,ball,wall,wave,lie,downcost (all by default; downcost: a wave lying down,
## timed, without shots). Run it in a window for the costs.
## Step 2 (big water pushes and is blocked): --only=sweep,nudge,rocks,slug,press,recoil (not run by
## default): a wave sweeps the dummy, a slow shallow flood only nudges it, a boulder and a small
## rock in a wave's path, a thrown ball strikes the dummy, a held ball pressed on a boulder, the
## water pushing the bender back as it throws or sends it.

var world: World
var bending: WaterBendingAbility
var stand := Vector3.ZERO
var out_dir := Vector3.ZERO
var side_camera: Camera3D
## Big water's step costs (ms) recorded every physics frame while recording.
var big_costs := []
var recording := false
## The dummy's own post, put back after each step 2 scene.
var dummy_home := Vector3.ZERO
var dummy_home_yaw := 0.0
var step2 := ["sweep", "nudge", "rocks", "slug", "press", "recoil"]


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
	await _pick_technique(WaterBendingAbility.BALL)
	_check("water bending", bending != null)
	dummy_home = dummy.spawn_position
	dummy_home_yaw = dummy.spawn_yaw
	var old_scenes := only.is_empty() or not step2.any(func(word: String) -> bool: return only.has(word))
	if old_scenes and _is_wanted("parcels"):
		await _scene_parcels()
	if old_scenes and _is_wanted("ball"):
		await _scene_ball()
	if old_scenes and _is_wanted("wall"):
		await _scene_wall()
	if old_scenes and _is_wanted("wave"):
		await _scene_wave()
	if old_scenes and _is_wanted("lie"):
		await _scene_lie()
	if old_scenes and _is_wanted("downcost"):
		await _scene_lie_cost()
	if only.has("sweep"):
		await _scene_sweep(10.0)
		await _scene_sweep(16.0)
	if only.has("nudge"):
		await _scene_nudge()
	if only.has("rocks"):
		await _scene_rocks()
	if only.has("slug"):
		await _scene_slug()
	if only.has("press"):
		await _scene_press()
	if only.has("recoil"):
		await _scene_recoil(60.0, false)
		await _scene_recoil(10.0, false)
		await _scene_recoil(60.0, true)
		bending.shell_volume = 60.0
	print("DONE failures=", failures)
	quit(1 if failures > 0 else 0)


## Draws the pond (as much as shell_volume) from its shore, facing the arena's middle afterwards.
func _draw_pond() -> LiquidShell:
	await _pick_technique(WaterBendingAbility.BALL)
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
	_check("a click draws the pond into one surface", shell != null and shell.get_volume() > minf(20.0, bending.shell_volume * 0.9), "%.1f m³" % (shell.get_volume() if shell != null else 0.0))
	_check("drawing loses nothing", absf(world.total_water_volume() - before) < 1e-3, "%.4f -> %.4f" % [before, world.total_water_volume()])
	return shell


## Today's water for comparison: 1 m³ of parcels held, from the same views.
func _scene_parcels() -> void:
	await _pick_technique(WaterBendingAbility.DROPS)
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
	await _pick_technique(WaterBendingAbility.BALL)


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
	await _pick_technique(WaterBendingAbility.WALL)
	_check("picking Wall turns it into a wall", shell.form == LiquidShell.Form.WALL)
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
	await _pick_technique(WaterBendingAbility.WALL)
	await _frames(120)
	var before := world.total_water_volume()
	await _pick_technique(WaterBendingAbility.WAVE)
	await _click()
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
	await _pick_technique(WaterBendingAbility.WALL)
	await _frames(120)
	var before := world.total_water_volume()
	await _pick_technique(WaterBendingAbility.WAVE)
	await _click()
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
	await _pick_technique(WaterBendingAbility.WALL)
	await _frames(120)
	await _pick_technique(WaterBendingAbility.WAVE)
	await _click()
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


#region Step 2: big water pushes and is blocked

## Moves the dummy's post (it stands there, and hops back there after a push).
func _place_dummy(at: Vector3) -> void:
	at.y = terrain.get_surface_height(at.x, at.z)
	dummy.set_spawn(at, dummy_home_yaw)
	dummy.reset_to_spawn()


func _restore_dummy() -> void:
	dummy.set_spawn(dummy_home, dummy_home_yaw)
	dummy.reset_to_spawn()


## Holds the pond as a wall facing out_dir (after _draw_pond()).
func _hold_wall() -> void:
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	await _frames(60)
	await _pick_technique(WaterBendingAbility.WALL)
	await _frames(120)


func _wave_of(shell: LiquidShell) -> WaterWave:
	var waves := world.liquids.get_big().filter(func(n: Node3D) -> bool: return n is WaterWave)
	return waves[0] if not waves.is_empty() else null


## A rock of `dimensions` (m) and `rock_mass` kg, set down at `at` (on the ground there).
func _rock_at(at: Vector3, dimensions: Vector3, seed_value: int, rock_mass: float) -> Rock:
	var rock := Rock.new()
	rock.build(dimensions, seed_value, rock_mass)
	world.spawn(rock, rock.kind)
	rock.global_position = Vector3(at.x, terrain.get_surface_height(at.x, at.z) + dimensions.y * 0.5 + 0.05, at.z)
	return rock


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The pond sent as a wave at the dummy, `distance` m ahead: it should knock it off its feet,
## strike it and carry it along (hurting it only where the water closes at 5 m/s or more).
func _scene_sweep(distance: float) -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	var post := stand + out_dir * distance
	_place_dummy(post)
	post = dummy.global_position
	await _hold_wall()
	var before := world.total_water_volume()
	var health := dummy.health
	var hits: Array[Hit] = []
	var listener := func(hit: Hit) -> void: hits.append(hit)
	dummy.damaged.connect(listener)
	await _pick_technique(WaterBendingAbility.WAVE)
	await _click()
	var wave := _wave_of(shell)
	_check("B sends a wave", wave != null)
	var camera := _make_camera(post + _side(out_dir) * 11.0 + Vector3.UP * 3.0 - out_dir * 1.0, post)
	var staggered_frames := 0
	var furthest := 0.0
	var drift := 0.0
	var costs := []
	var body_costs := []
	var fastest := 0.0
	for f in 300:
		await physics_frame
		if paused:
			main.resume()
		if dummy.is_staggered():
			staggered_frames += 1
		furthest = maxf(furthest, _flat_distance(dummy.global_position, post))
		fastest = maxf(fastest, Vector2(dummy.velocity.x, dummy.velocity.z).length())
		drift = maxf(drift, absf(world.total_water_volume() - before))
		if is_instance_valid(wave) and not wave.is_discarded():
			costs.append(wave.last_step_ms)
			if wave.last_bodies > 0:
				body_costs.append(wave.last_bodies_ms)
			if OS.get_cmdline_user_args().has("--probe") and f % 6 == 0 and f < 240:
				var feet := dummy.global_position
				wave._sample_water(feet, 1.6, feet.y, feet.y + 2.1)
				print("  f%d: water at the dummy %.2f m deep, %.2f m/s; dummy %.2f m/s, staggered %s, swimming %s, on floor %s, %.2f m from post" % [f, wave._sampled_wetted, wave._sampled_velocity.length(), Vector2(dummy.velocity.x, dummy.velocity.z).length(), dummy.is_staggered(), dummy.is_swimming(), dummy.is_on_floor(), _flat_distance(feet, post)])
		if f in [30, 45, 60, 80, 110]:
			await _shot("sweep_%.0fm_%03d.png" % [distance, f])
	camera.queue_free()
	rig.camera.current = true
	dummy.damaged.disconnect(listener)
	var damage := health - dummy.health
	print("sweep at %.0f m: %d hits (%s), damage %.1f, staggered %d frames, carried up to %.2f m, fastest %.2f m/s; wave step %.2f ms mean, %.2f worst; its bodies %.3f ms mean, %.3f worst (%d steps); water drift %.6f m³" % [distance, hits.size(), str(hits.map(func(h: Hit) -> String: return "%.1f dmg, %.0f kg·m/s" % [h.damage, h.impulse.length()])), damage, staggered_frames, furthest, fastest, _mean(costs), costs.max() if not costs.is_empty() else 0.0, _mean(body_costs), body_costs.max() if not body_costs.is_empty() else 0.0, body_costs.size(), drift])
	_check("the wave knocks the dummy off its feet", staggered_frames > 10, "%d frames" % staggered_frames)
	_check("its front strikes the dummy without hurting it", not hits.is_empty() and damage == 0.0, "%d hits, %.1f damage" % [hits.size(), damage])
	_check("the wave carries the dummy along", furthest > 2.0, "%.2f m" % furthest)
	_check("water kept every frame while the wave sweeps", drift < 1e-3, "%.6f m³" % drift)
	_restore_dummy()


## A slow, shallow flood running past the dummy: it should only nudge it.
func _scene_nudge() -> void:
	world.reset_arena()
	await _frames(5)
	var flow := Vector3(1.0, 0.0, 0.0)
	var post := dummy_home
	var start := post - flow * 1.2
	start.y = terrain.get_surface_height(start.x, start.z)
	var before := world.total_water_volume()
	var taken := world.water.take(Vector3(Arena.POND_CENTER.x, Arena.POND_LEVEL, Arena.POND_CENTER.y), 4.0, 2.5)
	var flood := WaterWave.create(world.water, start, flow, 0.5, false)
	world.liquids.add_big(flood)
	flood.add_water(start, taken, 2.5, flow * 1.5)
	var health := dummy.health
	var staggered := false
	var furthest := 0.0
	var drift := 0.0
	var deepest := 0.0
	var pushed := 0
	var camera := _make_camera(post + Vector3(0.0, 4.0, 7.0), post)
	for f in 150:
		await physics_frame
		if paused:
			main.resume()
		staggered = staggered or dummy.is_staggered()
		furthest = maxf(furthest, _flat_distance(dummy.global_position, post))
		drift = maxf(drift, absf(world.total_water_volume() - before))
		if is_instance_valid(flood) and not flood.is_discarded():
			deepest = maxf(deepest, flood.get_height())
			pushed += flood.last_bodies
		if f == 20:
			await _shot("nudge_020.png")
	camera.queue_free()
	rig.camera.current = true
	print("nudge: %.2f m³ of flood, %.2f m deep at most, pushed the dummy on %d steps, moved it %.3f m, staggered %s, damage %.1f, water drift %.6f m³" % [taken, deepest, pushed, furthest, staggered, health - dummy.health, drift])
	_check("a slow shallow flood reaches the dummy", pushed > 0, "%d steps" % pushed)
	_check("it only nudges the dummy: no stagger, no damage, hardly moved", not staggered and dummy.health >= health and furthest < 0.5, "staggered %s, %.3f m" % [staggered, furthest])
	_check("water kept every frame in the flood", drift < 1e-3, "%.6f m³" % drift)


## A seated boulder and a small loose rock in a wave's path: the boulder should barely move (the
## water heaps against it and runs round it), the small rock should be carried off.
func _scene_rocks() -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	var side := _side(out_dir)
	_place_dummy(dummy_home + Vector3(0.0, 0.0, -8.0)) # (Out of the way.)
	var boulder := _rock_at(stand + out_dir * 10.0 + side * 1.6, Vector3.ONE * 1.5, 4, 3000.0)
	var pebble := _rock_at(stand + out_dir * 9.0 - side * 2.2, Vector3.ONE * 0.4, 3, 8.0)
	var chunk := _rock_at(stand + out_dir * 12.0 - side * 0.4, Vector3.ONE * 0.8, 5, 60.0)
	await _hold_wall()
	print("rocks before: boulder seated %s, pebble seated %s, chunk seated %s" % [boulder.is_seated(), pebble.is_seated(), chunk.is_seated()])
	var b0 := boulder.global_position
	var p0 := pebble.global_position
	var c0 := chunk.global_position
	var before := world.total_water_volume()
	await _pick_technique(WaterBendingAbility.WAVE)
	await _click()
	var wave := _wave_of(shell)
	var focus := b0
	var camera := _make_camera(focus + side * 9.0 + Vector3.UP * 5.0 - out_dir * 4.0, focus + out_dir * 1.0)
	var drift := 0.0
	var blocked := 0
	var costs := []
	var body_costs := []
	for f in 300:
		await physics_frame
		if paused:
			main.resume()
		drift = maxf(drift, absf(world.total_water_volume() - before))
		if is_instance_valid(wave) and not wave.is_discarded():
			blocked = maxi(blocked, wave.last_blocked)
			costs.append(wave.last_step_ms)
			if wave.last_bodies > 0 or wave.last_blocked > 0:
				body_costs.append(wave.last_bodies_ms)
		if f in [35, 50, 70, 100]:
			await _shot("rocks_%03d.png" % f)
	camera.queue_free()
	rig.camera.current = true
	var boulder_moved := _flat_distance(boulder.global_position, b0)
	var pebble_moved := _flat_distance(pebble.global_position, p0)
	var chunk_moved := _flat_distance(chunk.global_position, c0)
	print("rocks: boulder (3 t) moved %.3f m, chunk (60 kg) %.2f m, pebble (8 kg) %.2f m; up to %d cells taken; wave step %.2f ms mean, %.2f worst; its bodies %.3f ms mean, %.3f worst (%d steps); water drift %.6f m³" % [boulder_moved, chunk_moved, pebble_moved, blocked, _mean(costs), costs.max() if not costs.is_empty() else 0.0, _mean(body_costs), body_costs.max() if not body_costs.is_empty() else 0.0, body_costs.size(), drift])
	_check("the boulder takes cells of the wave (it heaps and runs round)", blocked > 0, "%d cells" % blocked)
	_check("a seated boulder barely moves", boulder_moved < 0.3, "%.3f m" % boulder_moved)
	_check("a small loose rock is carried off", pebble_moved > 1.5, "%.2f m" % pebble_moved)
	_check("water kept every frame round the rocks", drift < 1e-3, "%.6f m³" % drift)
	_restore_dummy()


## The pond held as a ball and thrown at the dummy 12 m ahead: it should strike it as a slug.
func _scene_slug() -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	var post := stand + out_dir * 12.0
	_place_dummy(post)
	post = dummy.global_position
	await _aim_at(dummy.get_center())
	await _frames(90)
	var before := world.total_water_volume()
	var health := dummy.health
	var hits: Array[Hit] = []
	var listener := func(hit: Hit) -> void: hits.append(hit)
	dummy.damaged.connect(listener)
	await _aim_at(dummy.get_center())
	await _click()
	var camera := _make_camera(post + _side(out_dir) * 11.0 + Vector3.UP * 3.0 - out_dir * 3.0, post - out_dir * 2.0)
	var furthest := 0.0
	var drift := 0.0
	var staggered := false
	for f in 200:
		await physics_frame
		if paused:
			main.resume()
		staggered = staggered or dummy.is_staggered()
		furthest = maxf(furthest, _flat_distance(dummy.global_position, post))
		drift = maxf(drift, absf(world.total_water_volume() - before))
		if f in [15, 25, 35, 55]:
			await _shot("slug_%03d.png" % f)
	camera.queue_free()
	rig.camera.current = true
	dummy.damaged.disconnect(listener)
	var damage := health - dummy.health
	print("slug: %d hits (%s), damage %.1f, carried up to %.2f m; water drift %.6f m³" % [hits.size(), str(hits.map(func(h: Hit) -> String: return "%.1f dmg, %.0f kg·m/s" % [h.damage, h.impulse.length()])), damage, furthest, drift])
	_check("a thrown ball strikes the dummy as a slug", not hits.is_empty() and damage > 0.0 and staggered, "%d hits, %.1f damage" % [hits.size(), damage])
	_check("water kept every frame of the throw", drift < 1e-3, "%.6f m³" % drift)
	_restore_dummy()


## The pond held as a ball pushed onto a boulder: the water should stay out of it (and push it).
func _scene_press() -> void:
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	_place_dummy(dummy_home + Vector3(0.0, 0.0, -8.0)) # (Out of the way.)
	var boulder := _rock_at(stand + out_dir * 7.0, Vector3.ONE * 1.5, 4, 3000.0)
	await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 0.5)
	await _frames(60)
	var b0 := boulder.global_position
	var before := world.total_water_volume()
	bending._shell_distance = 2.5 # (As the mouse wheel would: pushed further out, onto the boulder.)
	var inside_most := 0
	var touching_most := 0
	var drift := 0.0
	var costs := []
	var body_costs := []
	var recoil_most := 0.0
	var p0 := player.global_position
	var player_moved := 0.0
	var query := PhysicsPointQueryParameters3D.new()
	query.collision_mask = PhysicsLayers.OBJECTS
	var space := world.get_world_3d().direct_space_state
	for f in 180:
		await physics_frame
		if paused:
			main.resume()
		drift = maxf(drift, absf(world.total_water_volume() - before))
		costs.append(shell.last_step_ms)
		body_costs.append(shell.last_bodies_ms)
		recoil_most = maxf(recoil_most, shell.last_recoil.length())
		player_moved = maxf(player_moved, _flat_distance(player.global_position, p0))
		# Points inside the boulder's real shape (not just its box).
		var inside := 0
		for i in shell.get_point_count():
			query.position = shell._pos[i]
			if not space.intersect_point(query, 1).is_empty():
				inside += 1
		if f > 60:
			inside_most = maxi(inside_most, inside)
			touching_most = maxi(touching_most, shell.last_bodies)
	var focus := boulder.global_position
	await _shot_from("press_side.png", focus + _side(out_dir) * 9.0 + Vector3.UP * 2.0, focus)
	var moved := _flat_distance(boulder.global_position, b0)
	print("press: the bender pushed back up to %.3f m/s a step, moved %.3f m; " % [recoil_most, player_moved])
	print("press: up to %d points inside the boulder, bodies pushed %d, boulder moved %.3f m, shell step %.2f ms mean (%.2f worst), its bodies %.3f ms mean (%.3f worst), water drift %.6f m³" % [inside_most, touching_most, moved, _mean(costs), costs.max(), _mean(body_costs), body_costs.max(), drift])
	_check("a held ball pressed on a boulder touches it", touching_most > 0, "%d" % touching_most)
	_check("a held ball pressed on a boulder stays out of it", inside_most == 0, "%d points" % inside_most)
	_check("water kept every frame while pressing", drift < 1e-3, "%.6f m³" % drift)
	_restore_dummy()


## The pond (as much as `volume` m³) drawn, held in front of the bender, then thrown ahead (or sent
## off as a wave if `as_wave`): its water should push the bender back, braced and capped
## (WaterPush.recoil()), the more the more water.
func _scene_recoil(volume: float, as_wave: bool) -> void:
	bending.shell_volume = volume
	var shell: LiquidShell = await _draw_pond()
	if shell == null:
		return
	_place_dummy(dummy_home + Vector3(0.0, 0.0, -8.0)) # (Out of the way.)
	if as_wave:
		await _hold_wall()
	else:
		await _aim_at(player.get_center() + out_dir * 30.0 + Vector3.UP * 3.0)
		await _frames(90)
	var drawn := shell.get_volume()
	var p0 := player.global_position
	var before := world.total_water_volume()
	if as_wave:
		await _pick_technique(WaterBendingAbility.WAVE)
		await _click()
	else:
		await _click()
	var recoil := shell.last_recoil
	var back_speed := 0.0
	var back_most := 0.0
	var staggered := 0
	var drift := 0.0
	for f in 60:
		await physics_frame
		if paused:
			main.resume()
		back_speed = maxf(back_speed, -player.velocity.dot(out_dir))
		back_most = maxf(back_most, (p0 - player.global_position).dot(out_dir))
		if player.is_staggered():
			staggered += 1
		drift = maxf(drift, absf(world.total_water_volume() - before))
	var label := "wave" if as_wave else "throw"
	var expected := minf(drawn * WaterField.DENSITY * (WaterWave.SPEED if as_wave else WaterBendingAbility.SHELL_THROW_SPEED) / (player.mass + WaterPush.BRACE_MASS), WaterPush.MAX_RECOIL)
	print("recoil, %s of %.1f m³: pushed back %.2f m/s (about %.2f expected), fastest back %.2f m/s, skidded back %.2f m, staggered %d frames, water drift %.6f m³" % [label, drawn, -recoil.dot(out_dir), expected, back_speed, back_most, staggered, drift])
	_check("a %s of %.0f m³ pushes the bender back" % [label, drawn], -recoil.dot(out_dir) > 0.5 * expected, "%.2f m/s" % -recoil.dot(out_dir))
	if expected > GameCharacter.PUSH_STAGGER_SPEED:
		_check("hard enough to skid it back, staggered", back_most > 0.2 and staggered > 0, "%.2f m, %d frames" % [back_most, staggered])
	else:
		_check("gently enough for its legs to take it", staggered == 0 and back_most < 0.1, "%.2f m, %d frames" % [back_most, staggered])
	_check("its push back is capped at %.1f m/s" % WaterPush.MAX_RECOIL, recoil.length() <= WaterPush.MAX_RECOIL + 1e-4, "%.2f m/s" % recoil.length())
	_check("water kept every frame of the %s" % label, drift < 1e-3, "%.6f m³" % drift)
	_restore_dummy()

#endregion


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
