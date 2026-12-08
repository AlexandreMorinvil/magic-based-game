extends SceneTree
## Automated smoke test. It loads the real main scene, drives it with simulated Input Map
## actions and mouse motion, and checks movement (running, sprinting, jumping, the dash and its
## dodge, jumps and glides in the air, the slam and its shockwave, no running up walls, climbing
## over ledges and out of pits, stamina), camera, damage, respawn,
## the arena reset, the terrain (real holes, matter that adds up, digging down to bedrock,
## pulling from walls and cliffs, collapse, rocks settling back), rock extraction (instant, a
## burst out of the hole that is slower for heavier chunks, block-shaped chunks by default
## leaving square-cornered pits, rounded lumps when chosen), turning a held rock (mouse, wheel
## roll, tap to square up, heavy rock slower), manipulation against the training
## dummy, and rock sticking out of the ground cut free and lifted whole (found where it meets
## the ground, a charge that grows with its weight, the cut raised with the wheel, the limits of
## each mastery level, heavy rock draining energy while held), rocks knocking the ground, heavy
## rocks that running into them or pressing a light rock against them hardly moves and that
## carry a character along or knock it aside instead of stopping dead against it, rocks breaking
## (a long one snapping in two where a compact one only dents, harder blows shattering, soil before
## stone, cracks adding up, a held rock leaving its biggest piece held, a boulder crushing a rock
## under it, the pieces holding all the matter), hollow rocks colliding as their walls and floor
## so things fall in (solid lumps keeping one hull, the platform cut free with pits dug in it, turned
## and overlapping, keeping every pit open and its stone solid), and denting the ground (a crater with a rim that
## keeps the ground's matter, less in stone, a blast), and the water (ponds at rest costing
## nothing, water pouring into a trench dug from the pond and out of the cistern down its channel,
## water lying in a tunnel dug under the pond and, broken into from the pond, filling it under
## pressure and rising up a shaft to the pond's level,
## rocks splashing in, sinking slowly and pushing the water aside, wading and swimming, a body of
## water taken out and landing back, held, thrown, breaking up, merging, within its parcel budget and
## hitting the dummy, water bending (Tab to switch to water and back, water drawn out of the pond or from
## around the bender, held in a control field that keeps its shape held still, loses nothing shaken fast
## (even dragged over the ground) and drips when weakened, water in the air taken hold of and thrown at the dummy), the cistern lifted
## with its water in it and pouring it out when tipped, earth
## pulled out of the pond's bed, and every drop kept).
## Prints one PASS/FAIL line per check.
##
## Run from the project folder (exit code 0 = all checks passed):
##   godot --headless --path . --script tests/smoke_test.gd
## Only some of the tests (those whose name contains one of the words; much quicker):
##   godot --headless --path . --script tests/smoke_test.gd -- --only=dash,ledges,slam
## A few tests carry on from the one before (rock manipulation from rock extraction, the water
## reset from the water at rest): name both.
## Optional screenshots (needs a real display, not --headless):
##   godot --path . --script tests/smoke_test.gd -- --shots=/some/folder

var main: Node
var player: GameCharacter
var dummy: GameCharacter
var rig: CameraRig
var hud: Hud
var magic: ElementalMagic
var rock_ability: RockManipulationAbility
var terrain: VoxelTerrain
var home := Vector3.ZERO
var failures := 0
var shots_dir := ""
## Words from --only=: when not empty, only the tests whose name contains one of them run.
var only := PackedStringArray()
## All the water in the arena as it was built (m³).
var water_volume_at_start := 0.0
## Where the digging test digs (open floor, away from everything).
const DIG_SPOT := Vector3(-4.0, 0.0, 9.0)


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			shots_dir = arg.substr(8)
		elif arg.begins_with("--only="):
			only = arg.substr(7).split(",", false)
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	main.require_mouse_capture = false
	root.add_child(main)
	_run()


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
	# Movement keys pressed twice in a row mustn't start sprints by accident (whatever the saved
	# setting): double tapping is switched on only to check it.
	(player.controller as PlayerInput).sprint_mode = PlayerInput.SprintMode.HOLD
	var tests: Array[Callable] = [
		_test_flow, _test_walk_and_run, _test_jumps, _test_mouse_look, _test_damage_and_respawn,
		_test_reset, _test_terrain, _test_camera_collision,
		_test_dash, _test_dodge, _test_air_moves, _test_slam, _test_ledges, _test_no_wall_run,
		_test_stamina,
		_test_rock_extraction, _test_rock_manipulation, _test_turn_held, _test_rise_weight, _test_rock_throw_accuracy,
		_test_rock_hits_dummy, _test_grab_drop_energy, _test_bending_on_the_move,
		_test_digging, _test_chunk_shapes, _test_pit_shape, _test_walls_and_cliffs, _test_collapse,
		_test_outcrops_found, _test_sever_column, _test_sever_cancel_and_tap, _test_sever_raised_cut,
		_test_mastery_limits, _test_settling, _test_rock_knocks, _test_heavy_rocks, _test_heavy_rocks_plow,
		_test_crushing, _test_crushing_rocks,
		_test_rock_breaking, _test_craters, _test_snapping, _test_limits_and_reset,
		_test_water_at_rest, _test_water_digging, _test_water_cistern, _test_water_flood_sleeps, _test_water_falls, _test_water_tunnel, _test_water_puddles, _test_water_surface, _test_water_push, _test_water_bodies,
		_test_wading_and_swimming, _test_water_taken, _test_liquid_body, _test_water_on_walls, _test_water_bending, _test_drawing_takes_time, _test_waves_from_ponds, _test_water_meets_water, _test_wall_of_water, _test_dummy_bending, _test_water_carried, _test_tank_water, _test_hollow_rocks, _test_dented_rock_closed, _test_dent_never_goes_through, _test_pitted_platform, _test_water_bed_extraction, _test_water_reset,
		_test_hud_and_pause,
	]
	for test in tests:
		# The first one always runs: it starts the game.
		if test == tests[0] or _is_wanted(test.get_method()):
			await test.call()
	print("DONE failures=", failures)
	quit(1 if failures > 0 else 0)


func _is_wanted(test_name: String) -> bool:
	if only.is_empty():
		return true
	for word in only:
		if test_name.contains(word):
			return true
	return false


func _test_flow() -> void:
	_check("starts paused", paused and not main.is_playing())
	await _shot("01_pause_overlay.png")
	main.resume()
	for i in 3:
		await process_frame # The pause flow updates on rendered frames.
	_check("playing after resume", not paused and main.is_playing())
	await _frames(20)
	_check("player on the floor at spawn", player.is_on_floor(), str(player.global_position))
	# (The reset checks the water against this, even when the tests that measure it first don't run.)
	water_volume_at_start = main.world.water.measure_volume()
	await _shot("02_spawn_view.png")


func _test_walk_and_run() -> void:
	var moves := player.movement
	var start := player.global_position
	Input.action_press(&"move_forward")
	await _frames(60)
	var ran := player.global_position - start
	_check("runs ~6.5 m/s towards the camera's forward", ran.z < -(moves.run_speed - 0.9) and ran.z > -(moves.run_speed + 0.1) and absf(ran.x) < 0.05, "moved %s" % ran)
	_check("body faces the movement", absf(player.facing_yaw) < 0.05, "yaw %.3f" % player.facing_yaw)
	Input.action_release(&"move_forward")
	await _frames(10)
	_check("stops within 10 frames", player.get_horizontal_speed() < 0.05, "speed %.2f" % player.get_horizontal_speed())

	# Holding the dash button: a dash, then a sprint.
	await _teleport(home, 0.0)
	Input.action_press(&"move_forward")
	Input.action_press(&"dash")
	await _frames(40)
	_check("holding the dash button sprints at ~11 m/s", absf(player.get_horizontal_speed() - moves.sprint_speed) < 0.1 and player.motor.is_sprinting(), "speed %.2f (%s)" % [player.get_horizontal_speed(), player.get_state_name()])
	await _shot("03_running.png")
	# A sprint carves its turns: the speed is kept while the direction comes round.
	Input.action_release(&"move_forward")
	Input.action_press(&"move_right")
	var slowest := INF
	for i in 20:
		await physics_frame
		slowest = minf(slowest, player.get_horizontal_speed())
	var heading := player.velocity.normalized()
	_check("a sprint carves through a turn without losing speed", slowest > moves.sprint_speed - 0.5 and heading.x > 0.97, "slowest %.2f m/s, heading %s" % [slowest, heading])
	_release_all()
	await _frames(30)
	_check("letting go, it comes to a stop", player.get_horizontal_speed() < 0.05, "speed %.2f" % player.get_horizontal_speed())

	# The double-tap setting (chosen as in the pause menu): a direction key tapped twice sprints
	# without the dash button, through a quick change of keys, until the player stops.
	var controls := player.controller as PlayerInput
	var mode_before := hud.get_sprint_mode() # Put back after, so the saved setting is kept.
	hud.choose_sprint_mode(PlayerInput.SprintMode.DOUBLE_TAP)
	await _teleport(home, 0.0)
	await _press(&"move_forward")
	await _frames(4)
	Input.action_press(&"move_forward")
	await _frames(40)
	_check("double tap: a direction tapped twice sprints", controls.sprint_mode == PlayerInput.SprintMode.DOUBLE_TAP and absf(player.get_horizontal_speed() - moves.sprint_speed) < 0.1 and player.motor.is_sprinting(), "speed %.2f (%s)" % [player.get_horizontal_speed(), player.get_state_name()])
	Input.action_release(&"move_forward")
	await _frames(2)
	Input.action_press(&"move_right")
	await _frames(30)
	_check("double tap: the sprint goes on through a quick change of keys", player.motor.is_sprinting() and player.get_horizontal_speed() > moves.sprint_speed - 0.5, "speed %.2f" % player.get_horizontal_speed())
	_release_all()
	await _frames(30)
	Input.action_press(&"move_forward")
	await _frames(40)
	_check("double tap: after stopping, moving again runs (no sprint)", not controls.is_sprint_latched() and not player.motor.is_sprinting() and absf(player.get_horizontal_speed() - moves.run_speed) < 0.1, "speed %.2f" % player.get_horizontal_speed())
	_release_all()
	await _frames(30)
	# Two taps too far apart, or of two different keys, are not a double tap.
	await _press(&"move_forward")
	await _frames(30)
	Input.action_press(&"move_forward")
	await _frames(5)
	var slow_taps := controls.is_sprint_latched()
	_release_all()
	await _frames(30)
	await _press(&"move_forward")
	await _frames(4)
	Input.action_press(&"move_left")
	await _frames(5)
	_check("double tap: taps too slow or of different keys don't sprint", not slow_taps and not controls.is_sprint_latched())
	_release_all()
	hud.choose_sprint_mode(mode_before)
	controls.sprint_mode = PlayerInput.SprintMode.HOLD
	await _frames(30)


func _test_jumps() -> void:
	await _teleport(home + Vector3(0, 0, -5), 0.0)
	var base_y := player.global_position.y
	var peak := base_y
	Input.action_press(&"jump")
	for i in 90:
		await physics_frame
		peak = maxf(peak, player.global_position.y)
	Input.action_release(&"jump")
	_check("held jump reaches ~1.5 m", absf(peak - base_y - player.movement.jump_height) < 0.12, "apex %.2f m" % (peak - base_y))
	_check("lands after the jump", player.is_on_floor())

	peak = base_y
	Input.action_press(&"jump")
	await _frames(2)
	Input.action_release(&"jump")
	for i in 60:
		await physics_frame
		peak = maxf(peak, player.global_position.y)
	_check("tapped jump is lower (0.6-1.1 m)", peak - base_y > 0.6 and peak - base_y < 1.1, "apex %.2f m" % (peak - base_y))

	# Jump buffering: a jump pressed just before landing still happens on landing (with no jump
	# left in the air: one that is left happens at once instead).
	await _frames(30)
	var air_jumps := player.movement.air_jumps
	player.movement.air_jumps = 0
	await _frames(2)
	Input.action_press(&"jump")
	await _frames(2)
	Input.action_release(&"jump")
	var pressed_at := -1
	var jumped_at := -1
	for i in 80:
		await physics_frame
		if pressed_at < 0 and player.velocity.y < 0.0 and player.global_position.y < base_y + 0.3:
			pressed_at = i
			Input.action_press(&"jump")
		elif pressed_at >= 0 and i == pressed_at + 1:
			Input.action_release(&"jump")
		if pressed_at >= 0 and i > pressed_at + 1 and player.velocity.y > 1.0 and jumped_at < 0:
			jumped_at = i
	_check("buffered jump fires on landing", pressed_at >= 0 and jumped_at > pressed_at and jumped_at - pressed_at <= 8, "pressed at %d, jumped at %d" % [pressed_at, jumped_at])
	player.movement.air_jumps = air_jumps
	await _frames(60)


func _test_mouse_look() -> void:
	await _teleport(home + Vector3(0, 0, -5), 0.0)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(-200.0, 0.0)
	motion.screen_relative = Vector2(-200.0, 0.0)
	Input.parse_input_event(motion)
	await process_frame # Input events are delivered on rendered frames.
	await process_frame
	await _frames(1)
	var expected_yaw := 200.0 * rig.base_mouse_sensitivity * rig.sensitivity_scale
	_check("moving the mouse left turns the camera left", absf(rig.yaw - expected_yaw) < 0.01, "yaw %.3f, expected %.3f" % [rig.yaw, expected_yaw])
	var start := player.global_position
	Input.action_press(&"move_forward")
	await _frames(40)
	Input.action_release(&"move_forward")
	var moved := player.global_position - start
	var expected_direction := Vector3(-sin(expected_yaw), 0.0, -cos(expected_yaw))
	_check("forward follows the camera", moved.normalized().dot(expected_direction) > 0.99, "moved %s" % moved)
	var spike := InputEventMouseMotion.new()
	spike.screen_relative = Vector2(5000.0, 0.0)
	var yaw_before := rig.yaw
	Input.parse_input_event(spike)
	await process_frame
	await process_frame
	await _frames(1)
	_check("ignores spurious mouse spikes", is_equal_approx(rig.yaw, yaw_before))


func _test_damage_and_respawn() -> void:
	await _teleport(home + Vector3(0, 0, -5), 0.0)
	var start := player.global_position
	await _tap(&"debug_self_hit")
	_check("test hit removes 10 health", is_equal_approx(player.health, 90.0), "health %.1f" % player.health)
	_check("test hit staggers", player.is_staggered())
	await _frames(8)
	await _shot("04_knockback.png")
	await _frames(80)
	var moved := player.global_position - start
	_check("knocked back 2-6 m", moved.z > 2.0 and moved.z < 6.0, "moved %s" % moved)
	_check("control returns after the stagger", not player.is_staggered() and player.is_on_floor())

	for i in 9:
		await _tap(&"debug_self_hit")
	_check("defeated at 0 health", player.is_dead and player.health <= 0.0, "health %.1f" % player.health)
	await _frames(10)
	await _shot("05_defeated.png")
	await _frames(int(player.respawn_delay * Engine.physics_ticks_per_second) + 5)
	_check("respawns with full health", not player.is_dead and is_equal_approx(player.health, player.max_health))


func _test_reset() -> void:
	await _teleport(home, 0.0)
	Input.action_press(&"move_right")
	await _frames(40)
	Input.action_release(&"move_right")
	main.world.spawn(Node3D.new())
	main.world.spawn(Node3D.new())
	player.health = 40.0
	_check("objects were created before the reset", main.world.get_spawned_count() == 2)
	await _tap(&"reset_arena")
	_check("reset removes created objects", main.world.get_spawned_count() == 0)
	_check("reset restores the player", player.global_position.distance_to(home) < 0.05 and is_equal_approx(player.health, player.max_health), str(player.global_position))


func _test_terrain() -> void:
	# The ramp rises towards -X up to the 2 m platform.
	await _teleport(Vector3(-3.0, 0.0, -15.0), PI / 2.0)
	Input.action_press(&"move_forward")
	await _frames(150)
	Input.action_release(&"move_forward")
	await _frames(10)
	_check("walks up the ramp onto the platform", player.global_position.y > 1.95 and player.is_on_floor(), str(player.global_position))
	await _shot("06_platform.png")
	# Steps of 0.6 m and 1.2 m at x = 9 and x = 12, z = -16.
	for step: Vector2 in [Vector2(9.0, 0.6), Vector2(12.0, 1.2)]:
		await _teleport(Vector3(step.x, 0.0, -13.0), 0.0)
		Input.action_press(&"move_forward")
		Input.action_press(&"jump")
		await _frames(26)
		_release_all()
		await _frames(40)
		_check("jumps onto the %.1f m step" % step.y, absf(player.global_position.y - step.y) < 0.05, str(player.global_position))


func _test_camera_collision() -> void:
	await _teleport(Vector3(0.0, 0.0, 28.5), 0.0)
	await _frames(30)
	_check("camera pulls in against the boundary cliffs", rig.get_current_distance() < rig.distance - 0.5, "distance %.2f" % rig.get_current_distance())
	await _shot("07_camera_near_wall.png")
	await _teleport(Vector3(-17.0, 0.0, -8.6), PI)
	await _frames(30)
	var camera_position := rig.camera.global_position
	_check("camera pulls in instead of entering the platform", rig.get_current_distance() < rig.distance and (camera_position.z > -10.0 or camera_position.y > 2.0), "camera at %s" % camera_position)
	await _teleport(home, 0.0)


#region Moves

## A dash is a short burst along the wished direction, or a step back when none is held. It
## costs stamina, eases back into a run, and a jump out of it keeps its speed.
func _test_dash() -> void:
	var moves := player.movement
	var motor := player.motor
	await _teleport(home, 0.0)
	Input.action_press(&"move_right")
	await _frames(20)
	var before := player.global_position
	var stamina_before := motor.stamina
	Input.action_press(&"dash")
	await _frames(2)
	var dashing := motor.mode == CharacterMotor.Mode.DASH
	Input.action_release(&"dash")
	await _frames(11)
	var burst := player.global_position.x - before.x
	var carried := player.get_horizontal_speed()
	_check("a dash is a burst of nearly 4 m in a fifth of a second", dashing and burst > 3.2 and burst < 4.4, "%.2f m in 13 frames (%s)" % [burst, player.get_state_name()])
	_check("a dash costs stamina", absf(stamina_before - motor.stamina - moves.dash_cost) < 0.01, "%.1f -> %.1f" % [stamina_before, motor.stamina])
	await _frames(30)
	_check("then the pace eases back to a run, the momentum kept a moment", carried > moves.run_speed + 2.5 and absf(player.get_horizontal_speed() - moves.run_speed) < 0.1, "%.2f m/s just after, %.2f m/s half a second later" % [carried, player.get_horizontal_speed()])
	_release_all()

	# With no direction held: a step back, still facing forward.
	await _teleport(home, 0.0)
	var at := player.global_position
	await _press(&"dash")
	var stepping := motor.is_backstep()
	await _frames(20)
	var stepped := player.global_position - at
	_check("with no direction held, the dash is a step back", stepping and stepped.z > 2.0 and stepped.z < 3.4 and absf(stepped.x) < 0.05 and absf(player.facing_yaw) < 0.05, "moved %s, yaw %.2f" % [stepped, player.facing_yaw])

	# A jump out of a dash is a long jump.
	await _teleport(home, 0.0)
	Input.action_press(&"move_left")
	await _press(&"dash")
	await _frames(3)
	Input.action_press(&"jump")
	await _frames(3)
	var leap_speed := player.get_horizontal_speed()
	var leaping := not player.is_on_floor() and motor.mode == CharacterMotor.Mode.NORMAL
	_check("a jump out of a dash keeps its speed: a long jump", leaping and leap_speed > 13.0 and leap_speed < moves.dash_jump_speed + 0.1, "%.2f m/s, %s" % [leap_speed, player.get_state_name()])
	_release_all()
	await _frames(70)


## For its first moments a dash is a dodge: hits pass through.
func _test_dodge() -> void:
	await _teleport(home, 0.0)
	var dodges: Array[Hit] = []
	var listener := func(hit: Hit) -> void:
		dodges.append(hit)
	player.dodged.connect(listener)
	Input.action_press(&"move_left")
	await _frames(10)
	await _press(&"dash")
	await _frames(3)
	var blow := Hit.create(10.0, Vector3(0.0, 280.0, 560.0), player.get_center())
	player.receive_hit(blow)
	_check("a hit in the first moments of a dash passes through: dodged", dodges.size() == 1 and is_equal_approx(player.health, player.max_health) and not player.is_staggered(), "%d dodged, health %.0f" % [dodges.size(), player.health])
	await _frames(20)
	player.receive_hit(blow)
	_check("after those moments, hits land again", dodges.size() == 1 and is_equal_approx(player.health, player.max_health - 10.0) and player.is_staggered(), "%d dodged, health %.0f" % [dodges.size(), player.health])
	player.dodged.disconnect(listener)
	_release_all()
	await _frames(60)


## A second jump in the air; holding it turns the fall into a glide; one dash in the air, level;
## and a long fall ends in a hard landing that costs nothing.
func _test_air_moves() -> void:
	var moves := player.movement
	var motor := player.motor
	await _teleport(home, 0.0)
	var watch := _watch_moves()
	var seen: Array[StringName] = watch[0]
	var base_y := player.global_position.y
	Input.action_press(&"jump")
	await _frames(20)
	Input.action_release(&"jump")
	await _frames(2)
	var first := player.global_position.y - base_y
	Input.action_press(&"jump")
	await _frames(2)
	Input.action_release(&"jump")
	var peak := first
	for i in 50:
		await physics_frame
		peak = maxf(peak, player.global_position.y - base_y)
	_check("a second jump in the air climbs higher", seen.count(&"air_jump") == 1 and first > 1.3 and peak > first + 0.3, "first jump %.2f m, second to %.2f m" % [first, peak])
	await _frames(40)

	# From the top of the east column (6 m): jump off, jump again and hold.
	await _teleport(Vector3(21.0, 6.1, 11.0), PI / 2.0)
	seen.clear()
	Input.action_press(&"move_forward")
	Input.action_press(&"jump")
	await _frames(12)
	Input.action_release(&"jump")
	await _frames(2)
	Input.action_press(&"jump")
	var frames := 0
	while not motor.is_gliding() and frames < 90:
		await physics_frame
		frames += 1
	await _frames(20)
	var gliding := motor.is_gliding()
	var from_y := player.global_position.y
	var stamina_before := motor.stamina
	await _frames(30)
	var sink := (from_y - player.global_position.y) / 0.5
	var glide_speed := player.get_horizontal_speed()
	_check("holding a jump pressed in the air turns the fall into a glide", gliding and motor.is_gliding() and absf(sink - moves.glide_fall_speed) < 0.2, "sinking %.2f m/s (%s)" % [sink, player.get_state_name()])
	_check("the glide carries forward and drains stamina", absf(glide_speed - moves.glide_speed) < 0.3 and motor.stamina < stamina_before - 5.0, "%.2f m/s, stamina %.1f -> %.1f" % [glide_speed, stamina_before, motor.stamina])
	await _shot("30_gliding.png")

	# One dash in the air, level; a second one is refused until landing.
	var level := player.global_position.y
	var along := player.global_position.x
	await _press(&"dash")
	await _frames(11)
	var air_dash := along - player.global_position.x
	var rise := absf(player.global_position.y - level)
	await _frames(20)
	await _press(&"dash")
	await _frames(3)
	_check("one dash in the air, level, and no second one before landing", air_dash > 3.0 and rise < 0.12 and seen.count(&"dash") == 1 and motor.mode == CharacterMotor.Mode.NORMAL, "%.2f m forward, %.2f m up or down, %d dashes" % [air_dash, rise, seen.count(&"dash")])
	_release_all()
	frames = 0
	while not player.is_on_floor() and frames < 240:
		await physics_frame
		frames += 1
	_check("a long fall is a hard landing that hurts nothing", seen.has(&"hard_landing") and is_equal_approx(player.health, player.max_health), "events %s, health %.0f" % [seen, player.health])
	await _frames(30)
	await _press(&"dash")
	await _frames(2)
	_check("on the ground the dash is back", seen.count(&"dash") == 2)
	player.movement_event.disconnect(watch[1])
	await _frames(40)


## From high enough, the slam dives straight down and its shockwave hurts and knocks back who
## stands near and throws loose rocks; from higher it is stronger.
func _test_slam() -> void:
	main.world.reset_arena()
	await _frames(5)
	var motor := player.motor
	# Beside the dummy, which stands in the middle.
	await _teleport(Vector3(2.4, 0.0, 0.0), PI / 2.0)
	var pebble := Rock.new()
	pebble.build(Vector3.ONE * 0.4, 3, 8.0)
	main.world.spawn(pebble, pebble.kind)
	pebble.global_position = Vector3(2.4, 0.3, 1.8)
	await _frames(40)
	var landings: Array[Dictionary] = []
	var listener := func(kind: StringName, details: Dictionary) -> void:
		if kind == &"slam_landed":
			landings.append(details)
	player.movement_event.connect(listener)

	# Too low: a small hop.
	await _press(&"jump")
	await _frames(4)
	await _press(&"slam")
	await _frames(2)
	_check("too close to the ground, there is no slam", motor.mode == CharacterMotor.Mode.NORMAL and landings.is_empty(), player.get_state_name())
	await _frames(50)

	# Two jumps up, then down.
	Input.action_press(&"jump")
	await _frames(20)
	Input.action_release(&"jump")
	await _frames(2)
	Input.action_press(&"jump")
	await _frames(18)
	Input.action_release(&"jump")
	var top := player.global_position.y
	var dummy_health := dummy.health
	await _press(&"slam")
	var hanging := motor.is_winding_up_slam()
	var frames := 1
	while motor.mode == CharacterMotor.Mode.SLAM and frames < 120:
		await physics_frame
		frames += 1
	_check("from high enough, the slam hangs a beat then dives straight down", hanging and top > 2.5 and frames <= 16 and player.is_on_floor() and landings.size() == 1, "from %.2f m, down in %d frames, %d landings" % [top, frames, landings.size()])
	await _frames(3)
	_check("its shockwave hurts and knocks back who stands near", dummy.health < dummy_health - 2.0 and dummy.is_staggered(), "dummy health %.1f -> %.1f" % [dummy_health, dummy.health])
	_check("and throws loose rocks", pebble.linear_velocity.length() > 1.0, "%.2f m/s" % pebble.linear_velocity.length())
	await _shot("31_slam.png")
	await _frames(60)

	# From the top of the column: off its edge, then down.
	await _teleport(Vector3(21.0, 6.1, 11.0), PI / 2.0)
	Input.action_press(&"move_forward")
	frames = 0
	while player.is_on_floor() and frames < 60:
		await physics_frame
		frames += 1
	await _frames(8)
	Input.action_release(&"move_forward")
	await _press(&"slam")
	frames = 0
	while (motor.mode == CharacterMotor.Mode.SLAM or not player.is_on_floor()) and frames < 120:
		await physics_frame
		frames += 1
	var low: float = landings[0].get("power", 0.0) if landings.size() > 0 else 0.0
	var high: float = landings[1].get("power", 0.0) if landings.size() > 1 else 0.0
	_check("from higher, the slam is stronger and reaches further", landings.size() == 2 and high > low + 0.2 and float(landings[1].get("radius", 0.0)) > float(landings[0].get("radius", 0.0)) + 0.5, "power %.2f then %.2f" % [low, high])
	player.movement_event.disconnect(listener)
	await _frames(40)


## Ledges: one too high to step onto stops a run, sprinting at it climbs it; a jump at a ledge too
## high to jump onto grabs it; a pit is climbed out of.
func _test_ledges() -> void:
	main.world.reset_arena()
	await _frames(5)
	var motor := player.motor
	var watch := _watch_moves()
	var seen: Array[StringName] = watch[0]
	# The 0.6 m step at x = 9 (its near face at z = -14.9).
	await _teleport(Vector3(9.0, 0.0, -13.0), 0.0)
	Input.action_press(&"move_forward")
	await _frames(50)
	_check("a ledge too high to step onto stops a run", player.global_position.y < 0.1 and player.global_position.z > -14.7 and seen.is_empty(), "at %s, %s" % [player.global_position, seen])
	Input.action_press(&"dash")
	await _until_over_ledge(40)
	_release_all()
	await _frames(30)
	_check("sprinting at it climbs onto it without a jump", seen.has(&"mantle") and absf(player.global_position.y - 0.6) < 0.05 and player.is_on_floor(), "at %s, %s" % [player.global_position, seen])

	# The 2 m platform, from the south: too high to jump onto.
	await _teleport(Vector3(-17.0, 0.0, -8.4), 0.0)
	seen.clear()
	Input.action_press(&"move_forward")
	Input.action_press(&"jump")
	await _until_over_ledge(60)
	_release_all()
	await _frames(30)
	_check("a jump at a ledge too high to jump onto grabs it and pulls up", seen.has(&"mantle") and absf(player.global_position.y - 2.0) < 0.06 and player.is_on_floor() and player.global_position.z < -10.0, "at %s, %s" % [player.global_position, seen])
	await _shot("32_on_the_platform.png")

	# A pit deeper than a jump: walking doesn't get out of it, sprinting at its wall does.
	var pit := Vector3(6.0, 0.0, 22.0)
	terrain.extract(TerrainCarve.block(pit, Vector3.UP, Vector3.BACK, 1.7, 5), 0.2)
	terrain.flush()
	await _frames(3)
	await _teleport(pit + Vector3.DOWN * 0.8, 0.0)
	await _frames(30)
	var bottom := player.global_position.y
	seen.clear()
	Input.action_press(&"move_forward")
	await _frames(40)
	var stuck := player.global_position.y < bottom + 0.1
	Input.action_press(&"dash")
	await _until_over_ledge(60)
	_release_all()
	await _frames(30)
	_check("a pit is climbed out of by sprinting at its wall", bottom < -1.2 and stuck and seen.has(&"mantle") and absf(player.global_position.y) < 0.1 and player.is_on_floor(), "pit floor %.2f m, stuck while walking %s, now at %s" % [bottom, stuck, player.global_position])
	player.movement_event.disconnect(watch[1])


## There is no wall running: sprinting into a wall too tall to climb over stops at its foot.
func _test_no_wall_run() -> void:
	main.world.reset_arena()
	await _frames(5)
	var motor := player.motor
	var watch := _watch_moves()
	var seen: Array[StringName] = watch[0]
	# Facing the east column (6 m tall, at x = 21).
	await _teleport(Vector3(16.0, 0.0, 11.0), -PI / 2.0)
	Input.action_press(&"move_forward")
	Input.action_press(&"dash")
	var highest := 0.0
	var other_mode := false
	for i in 90:
		await physics_frame
		highest = maxf(highest, player.global_position.y)
		other_mode = other_mode or motor.mode == CharacterMotor.Mode.MANTLE
	_release_all()
	await _frames(20)
	var at := player.global_position
	_check("sprinting into a tall column doesn't run up it", highest < 0.6 and not other_mode and not seen.has(&"mantle") and player.is_on_floor() and at.x > 18.5, "highest %.2f m, now at %s, %s" % [highest, at, seen])
	player.movement_event.disconnect(watch[1])
	await _teleport(home, 0.0)


## Stamina: five dashes in a row, then no more until it has come back, which it does on the ground.
func _test_stamina() -> void:
	var moves := player.movement
	var motor := player.motor
	await _teleport(home, 0.0)
	var watch := _watch_moves()
	var seen: Array[StringName] = watch[0]
	for i in 6:
		var action: StringName = &"move_right" if i % 2 == 0 else &"move_left"
		Input.action_press(action)
		await _press(&"dash")
		await _frames(26)
		Input.action_release(action)
	_check("stamina pays for five dashes in a row, then no more", seen.count(&"dash") == 5 and seen.count(&"stamina_refused") == 1 and motor.stamina < moves.dash_cost, "%d dashes, %d refused, stamina %.1f" % [seen.count(&"dash"), seen.count(&"stamina_refused"), motor.stamina])
	await process_frame
	await process_frame
	_check("the stamina bar shows what is left", absf(hud._stamina_bar.value - motor.get_stamina_share()) < 0.03 and hud._stamina_bar.value < 0.3, "bar %.2f, stamina %.2f" % [hud._stamina_bar.value, motor.get_stamina_share()])
	await _frames(int((moves.stamina_regen_delay + moves.max_stamina / moves.stamina_regen) * 60.0) + 10)
	_check("on the ground it comes back", is_equal_approx(motor.stamina, moves.max_stamina), "stamina %.1f" % motor.stamina)
	player.movement_event.disconnect(watch[1])


## Waits (at most `limit` physics frames) until the player is climbing over a ledge.
func _until_over_ledge(limit: int) -> void:
	var frames := 0
	while player.motor.mode != CharacterMotor.Mode.MANTLE and frames < limit:
		await physics_frame
		frames += 1

#endregion


func _test_rock_extraction() -> void:
	await _teleport(home, 0.0)
	var ground_point := home + Vector3(0.0, 0.0, -6.0)
	await _aim_at(ground_point)
	var preview := magic.get_target_preview()
	var preview_at: Vector3 = preview.get("position", Vector3.INF)
	_check("aiming at the floor gives a valid extraction target", preview.get("kind") == &"extract" and preview.get("valid", false) and preview_at.distance_to(ground_point) < 0.6, "target %s" % preview_at)
	await _shot("09_target_marker.png")
	var energy_before := magic.energy
	var surface_before := terrain.get_surface_height(preview_at.x, preview_at.z)
	var around := AABB(preview_at - Vector3(2.0, 3.0, 2.0), Vector3(4.0, 3.5, 4.0))
	var volume_before := terrain.measure_volume(around)
	await _click()
	var torn_out_at := Engine.get_physics_frames()
	var rock := rock_ability.rock
	var surface_now := terrain.get_surface_height(preview_at.x, preview_at.z)
	_check("a click tears the chunk out at once, no holding", rock != null and rock_ability.state != RockManipulationAbility.State.IDLE and surface_now < surface_before - 0.15, "state %s, surface %.2f -> %.2f m" % [rock_ability.state, surface_before, surface_now])
	await _shot("10a_rock_bursting_out.png") # Mid-burst. How long the burst lasts: _test_rise_weight().
	while rock_ability.state == RockManipulationAbility.State.RISING and Engine.get_physics_frames() - torn_out_at < 120:
		await physics_frame
	_check("it bursts out of the ground and is held", rock != null and rock_ability.state == RockManipulationAbility.State.HOLDING and rock_ability.rock == rock and rock.holder == player)
	if rock == null:
		return
	await _frames(30)
	var surface_after := terrain.get_surface_height(preview_at.x, preview_at.z)
	_check("pulling a chunk leaves a real hole in the terrain", surface_after < surface_before - 0.15, "surface %.2f -> %.2f m" % [surface_before, surface_after])
	var removed := volume_before - terrain.measure_volume(around)
	_check("the chunk is exactly the matter removed from the ground", rock.piece != null and absf(rock.piece.volume - removed) < 0.002 and is_equal_approx(rock.mass, rock.piece.mass), "chunk %.3f m³, ground lost %.3f m³" % [rock.piece.volume if rock.piece else 0.0, removed])
	_check("a chunk of floor is soil and weighs what soil weighs", rock.piece.main_material == TerrainMaterials.SOIL and absf(rock.mass / removed - TerrainMaterials.density_of(TerrainMaterials.SOIL)) < 1.0, "%.1f kg/m³" % (rock.mass / maxf(removed, 0.0001)))
	_check("extraction costs energy", magic.energy < energy_before, "energy %.1f -> %.1f" % [energy_before, magic.energy])
	await _frames(60)
	var offset := rock.global_position - player.global_position
	_check("the held rock floats in front of the player", offset.dot(player.get_facing_direction()) > 1.5 and rock.global_position.y > 0.8, "rock at %s" % rock.global_position)
	_check("a click tears out a mid-sized block by default", rock.mass > 30.0 and rock.mass < 70.0 and rock.size > 0.6 and rock.size < 1.0, "mass %.1f kg, size %.2f m" % [rock.mass, rock.size])
	await _shot("10_holding_small_rock.png")


func _test_rock_manipulation() -> void:
	var first := rock_ability.rock
	# Moving the aim moves the rock.
	var before := first.global_position
	await _aim_at(home + Vector3(6.0, 1.0, -6.0))
	await _frames(40)
	_check("the held rock follows the aim", first.global_position.x - before.x > 1.0, "x %.2f -> %.2f" % [before.x, first.global_position.x])
	# The wheel pushes it away.
	var distance_before := first.global_position.distance_to(player.get_center())
	for i in 4:
		await _tap(&"manipulate_push")
	await _frames(50)
	var distance_after := first.global_position.distance_to(player.get_center())
	_check("the wheel pushes the rock away", distance_after > distance_before + 1.5, "%.2f m -> %.2f m" % [distance_before, distance_after])
	_check("the wheel while holding leaves the next chunk's size alone", is_equal_approx(rock_ability.chunk_size, rock_ability.data.chunk_size), "%.2f m" % rock_ability.chunk_size)
	# Drop it, then pick a bigger chunk with the wheel while aiming at the ground.
	await _tap(&"ability_secondary")
	_check("right click drops the rock", rock_ability.state == RockManipulationAbility.State.IDLE and first.holder == null)
	await _frames(30)
	magic.energy = magic.max_energy
	await _aim_at(home + Vector3(-3.0, 0.0, -6.0))
	var outline_before: Vector2 = magic.get_target_preview().get("half_size", Vector2.ZERO)
	for i in 3:
		await _tap(&"manipulate_push")
	await _frames(2)
	var outline_after: Vector2 = magic.get_target_preview().get("half_size", Vector2.ZERO)
	_check("aiming at the ground, the wheel picks a bigger chunk (and its outline grows)", is_equal_approx(rock_ability.chunk_size, rock_ability.data.max_chunk_size) and outline_after.x > outline_before.x * 1.25, "size %.2f m, outline %s -> %s" % [rock_ability.chunk_size, outline_before, outline_after])
	await _shot("11_big_chunk_target.png")
	await _click()
	await _frames(60)
	var big := rock_ability.rock
	_check("a bigger chunk is a bigger, heavier rock", big != null and big.mass > first.mass * 2.0 and big.size > first.size * 1.3, "first %.0f kg / big %.0f kg" % [first.mass, big.mass if big else 0.0])
	_check("a heavy rock slows the player down", magic.get_move_speed_multiplier() < 0.85, "speed x%.2f" % magic.get_move_speed_multiplier())
	await _shot("12_holding_big_rock.png")
	await _tap(&"ability_secondary")
	await _frames(20)


## Holding the turn key, the mouse turns the held rock instead of the view (sideways: around the
## vertical; up and down: tipped around the aim's right axis), the wheel rolls it around the aim
## instead of pushing it away; let go, the view follows the mouse again and the rock stays turned
## while carried; a tap squares it up; a heavy rock turns more slowly than a light one.
func _test_turn_held() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(0.0, 0.0, -5.0), rock_ability.data.chunk_size)
	var rock := rock_ability.rock
	_check("a rock is held to turn", rock != null and rock_ability.state == RockManipulationAbility.State.HOLDING)
	if rock == null:
		return
	var input := player.controller as PlayerInput
	_send_action(&"turn_held", true)
	await process_frame
	await process_frame
	await _frames(2)
	_check("holding the turn key with a rock held, the view stops following the mouse", rig.look_paused and magic.can_turn_held() and String(magic.get_hint()).begins_with("Move the mouse"), "paused %s, hint '%s'" % [rig.look_paused, magic.get_hint()])
	var per_pixel := rig.get_mouse_sensitivity() * input.turn_sensitivity
	var aim := rig.get_aim_direction()
	var right := aim.cross(Vector3.UP).normalized()
	# Sideways: turned around the vertical, the view stays put.
	var yaw_before := rig.yaw
	var before := rock.global_basis
	await _send_mouse(Vector2(200.0, 0.0))
	await _frames(40)
	var turn := _rotation_between(before, rock.global_basis)
	_check("moving the mouse sideways turns the rock around the vertical, not the view", is_equal_approx(rig.yaw, yaw_before) and absf(turn["angle"] - 200.0 * per_pixel) < 0.1 and absf((turn["axis"] as Vector3).dot(Vector3.UP)) > 0.95, "yaw %.3f -> %.3f, turned %.2f rad (expected %.2f) around %s" % [yaw_before, rig.yaw, turn["angle"], 200.0 * per_pixel, turn["axis"]])
	# Up and down: tipped around the aim's right axis.
	before = rock.global_basis
	await _send_mouse(Vector2(0.0, 150.0))
	await _frames(40)
	turn = _rotation_between(before, rock.global_basis)
	_check("moving the mouse up or down tips the rock towards or away from you", absf(turn["angle"] - 150.0 * per_pixel) < 0.1 and absf((turn["axis"] as Vector3).dot(right)) > 0.95, "turned %.2f rad around %s (right %s)" % [turn["angle"], turn["axis"], right])
	# The wheel rolls it around the aim.
	before = rock.global_basis
	var distance := rock_ability.hold_distance
	await _wheel(&"manipulate_push", 2)
	await _frames(40)
	turn = _rotation_between(before, rock.global_basis)
	_check("while turning, the wheel rolls the rock instead of pushing it away", is_equal_approx(rock_ability.hold_distance, distance) and absf(turn["angle"] - 2.0 * PlayerInput.ROLL_STEP) < 0.1 and absf((turn["axis"] as Vector3).dot(aim)) > 0.9, "distance %.2f -> %.2f, rolled %.2f rad around %s (aim %s)" % [distance, rock_ability.hold_distance, turn["angle"], turn["axis"], aim])
	_send_action(&"turn_held", false)
	await process_frame
	await _frames(2)
	_check("let go, the view follows the mouse again", not rig.look_paused)
	# Carried around, it keeps the orientation it was given.
	var kept := rock.global_basis
	await _aim_at(home + Vector3(4.0, 1.0, -6.0))
	await _frames(40)
	var drift: float = _rotation_between(kept, rock.global_basis)["angle"]
	_check("it stays turned while carried around", drift < 0.06, "drifted %.3f rad" % drift)
	# A tap squares it up.
	await _tap(&"turn_held")
	await _frames(40)
	var squared := true
	for column in 3:
		var axis := rock.global_basis[column].normalized()
		squared = squared and maxf(absf(axis.x), maxf(absf(axis.y), absf(axis.z))) > 0.995
	_check("a tap of the turn key squares it up", squared, str(rock.global_basis))
	await _tap(&"ability_secondary")
	_check("dropped, it no longer holds an orientation", not rock.is_orientation_held())
	# Heavy rock turns more slowly: the same grip turns it.
	var data := rock_ability.data
	var seconds: Array[float] = []
	var masses: Array[float] = [50.0, 1500.0]
	for i in masses.size():
		var held := Rock.new()
		held.build(Vector3(0.6, 0.6, 0.6) if i == 0 else Vector3(1.4, 0.7, 1.4), 4 + i, masses[i])
		main.world.spawn(held, held.kind)
		var spot := home + Vector3(-4.0 + 8.0 * i, 3.0, -9.0)
		held.global_position = spot
		held.reset_physics_interpolation()
		held.grab(player)
		var force := data.hold_force * pow(maxf(masses[i] / data.big_hold_mass, 1.0), data.big_hold_exponent)
		held.set_hold_target(spot, Vector3.ZERO, force, Vector3.ZERO)
		await _frames(10)
		held.turn_held(Basis(Vector3.UP, 1.2))
		var frames := 0
		while frames < 300 and Quaternion(held.global_basis.orthonormalized()).angle_to(Quaternion(held.get_held_orientation())) > 0.05:
			await physics_frame
			frames += 1
		seconds.append(frames / float(Engine.physics_ticks_per_second))
		held.release(Vector3.ZERO, 0.0)
		held.queue_free()
	_check("a light rock turns briskly, a heavy one more slowly", seconds[0] < 0.5 and seconds[1] > seconds[0] * 1.4 and seconds[1] < 2.0, "%.2f s for 50 kg, %.2f s for 1.5 t" % [seconds[0], seconds[1]])


## The rotation (angle in radians, world axis) that takes orientation `from` to `to`.
func _rotation_between(from: Basis, to: Basis) -> Dictionary:
	var q := Quaternion(to.orthonormalized()) * Quaternion(from.orthonormalized()).inverse()
	if q.w < 0.0:
		q = -q
	var axis := Vector3(q.x, q.y, q.z)
	return {"angle": q.get_angle(), "axis": axis.normalized() if axis.length_squared() > 1e-12 else Vector3.ZERO}


## Sends a real press or release of an action.
func _send_action(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


## Sends a real mouse movement (pixels) and waits until the game has read it.
func _send_mouse(pixels: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.relative = pixels
	motion.screen_relative = pixels
	Input.parse_input_event(motion)
	await process_frame # Input events are delivered on rendered frames.
	await process_frame
	await _frames(1)


## Light chunks snap out of their hole, heavier ones heave out with a little more inertia, and
## every chunk of today's sizes is out in a blink.
func _test_rise_weight() -> void:
	main.world.reset_arena()
	await _frames(5)
	var data := rock_ability.data
	var frames: Array[int] = []
	var masses: Array[int] = []
	var spot := home + Vector3(-2.5, 0.0, -5.0)
	for size: float in [data.min_chunk_size, data.chunk_size, data.max_chunk_size]:
		await _teleport(home, 0.0)
		magic.energy = magic.max_energy
		rock_ability.chunk_size = size
		await _aim_at(spot)
		await _click()
		var torn_out_at := Engine.get_physics_frames()
		var chunk := rock_ability.rock
		while rock_ability.state == RockManipulationAbility.State.RISING and Engine.get_physics_frames() - torn_out_at < 120:
			await physics_frame
		var held := chunk != null and rock_ability.state == RockManipulationAbility.State.HOLDING
		frames.append(Engine.get_physics_frames() - torn_out_at if held else 999)
		masses.append(roundi(chunk.mass) if chunk != null else 0)
		await _tap(&"ability_secondary")
		if chunk != null:
			chunk.queue_free()
		await _frames(5)
		spot += Vector3(2.5, 0.0, 0.0)
	var detail := "%s physics frames for %s kg" % [frames, masses]
	_check("light chunks burst out fastest, heavier ones with more inertia", frames[0] <= frames[1] and frames[1] < frames[2], detail)
	_check("every chunk of today's sizes is out in a blink (a sixth of a second at most)", frames[2] <= 10, detail)
	rock_ability.chunk_size = data.chunk_size


func _test_rock_throw_accuracy() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(2.0, 0.0, -5.0), rock_ability.data.min_chunk_size)
	var rock := rock_ability.rock
	var target := home + Vector3(6.0, 0.0, -14.0)
	await _aim_at(target)
	await _frames(30)
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	# Closest the rock's centre gets to the aimed point raised by its radius (where its centre is
	# when its surface touches the point).
	var closest := INF
	var closest_at := Vector3.ZERO
	for i in 120:
		await physics_frame
		if not is_instance_valid(rock):
			break
		var gap := rock.global_position.distance_to(target + Vector3.UP * rock.get_radius())
		if gap < closest:
			closest = gap
			closest_at = rock.global_position
	_check("a thrown rock lands where the crosshair points", closest < 0.8, "closest %.2f m at %s, aimed %s" % [closest, closest_at, target])
	if is_instance_valid(rock):
		_check("released rocks fall under gravity", rock.gravity_scale > 0.0 and rock.holder == null)


## DoD: a thrown rock damages the dummy and knocks it back; faster or heavier knocks further.
func _test_rock_hits_dummy() -> void:
	var data := rock_ability.data
	var small := await _throw_at_dummy(data.min_chunk_size, 1)
	var heavy := await _throw_at_dummy(data.max_chunk_size, 1, "13_heavy_hit.png")
	var fast := await _throw_at_dummy(data.min_chunk_size, 60)
	_check("a thrown rock damages the dummy", small["damage"] > 1.0, "damage %.1f" % small["damage"])
	_check("the dummy is knocked back", small["knockback"] > 0.05, "%.2f m" % small["knockback"])
	_check("a heavier rock does more damage", heavy["damage"] > small["damage"] * 2.0, "small %.1f, heavy %.1f" % [small["damage"], heavy["damage"]])
	_check("a heavier rock knocks the dummy further", heavy["knockback"] > small["knockback"] * 2.0, "small %.2f m, heavy %.2f m" % [small["knockback"], heavy["knockback"]])
	_check("a faster (charged) rock knocks the dummy further", fast["knockback"] > small["knockback"] * 1.2, "small %.2f m, charged %.2f m" % [small["knockback"], fast["knockback"]])
	# The dummy goes back to its post once it has settled.
	await _frames(300)
	_check("the dummy returns to its post", dummy.global_position.distance_to(dummy.spawn_position) < 0.6, str(dummy.global_position))
	# Defeat and respawn.
	main.world.reset_arena()
	await _frames(5)
	dummy.health = 3.0
	await _pull_rock(home + Vector3(2.0, 0.0, -5.0), data.chunk_size)
	await _aim_at(dummy.get_center())
	await _frames(40)
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	var defeated := false
	for i in 90:
		await physics_frame
		defeated = defeated or dummy.is_dead
	_check("the dummy is defeated at 0 health", defeated)
	# Clear the post: chunks of earth stop where they land, and the one that hit the dummy can
	# lie right where it respawns (it would be pushed aside, which isn't what this checks).
	for child in main.world.spawned.get_children():
		if child is Rock and (child as Rock).global_position.distance_to(dummy.spawn_position) < 1.5:
			child.queue_free()
	await _frames(int(dummy.respawn_delay * Engine.physics_ticks_per_second) + 10)
	_check("the dummy respawns at its post with full health", not dummy.is_dead and is_equal_approx(dummy.health, dummy.max_health) and dummy.global_position.distance_to(dummy.spawn_position) < 0.1, "dead %s, health %.0f, at %s" % [dummy.is_dead, dummy.health, dummy.global_position])
	# Running fast into a rock lying still hurts nobody: only the rock's own motion makes a hit.
	var resting := Rock.new()
	resting.build(Vector3.ONE * 0.8, 5, 60.0)
	main.world.spawn(resting, resting.kind)
	resting.global_position = dummy.spawn_position + Vector3(1.8, 0.8, 0.0)
	await _frames(90)
	var health_before := dummy.health
	dummy.velocity = (resting.global_position - dummy.get_center()).normalized() * 12.0
	resting._strike(dummy)
	dummy.velocity = Vector3.ZERO
	_check("running into a resting rock does no damage", is_equal_approx(dummy.health, health_before), "health %.1f -> %.1f, rock speed %.2f" % [health_before, dummy.health, resting.linear_velocity.length()])
	resting.queue_free()


func _test_grab_drop_energy() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(0.0, 0.0, -5.0), rock_ability.data.min_chunk_size)
	var rock := rock_ability.rock
	await _frames(40) # Let it settle at the hold point, so it drops straight down.
	await _tap(&"ability_secondary")
	await _frames(120)
	await _aim_at(rock.global_position + Vector3.UP * rock.get_radius() * 0.5)
	var preview := magic.get_target_preview()
	_check("aiming at a loose rock targets it", preview.get("kind") == &"grab" and preview.get("object") == rock)
	await _shot("14_grab_target.png")
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	await _frames(2)
	_check("clicking a loose rock grabs it", rock_ability.rock == rock and rock.holder == player)
	await _tap(&"ability_secondary")
	# Too close to pull a rock: nothing happens.
	await _frames(20)
	await _aim_at(player.global_position + player.get_facing_direction() * 0.9)
	var rocks_before: int = main.world.count_objects(&"rock")
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	await _frames(3)
	_check("an invalid target (too close) pulls nothing", rock_ability.state == RockManipulationAbility.State.IDLE and main.world.count_objects(&"rock") == rocks_before, "preview %s" % magic.get_target_preview().get("reason", ""))
	magic.energy = 20.0
	await _frames(int(4.5 * Engine.physics_ticks_per_second))
	_check("energy regenerates", is_equal_approx(magic.energy, magic.max_energy), "energy %.1f" % magic.energy)


## Bending is done on the move: holding the click tears a chunk out and throws it in one motion,
## a chunk comes out while the caster is in the air, and a light rock is carried at a full sprint,
## the body facing where it runs.
func _test_bending_on_the_move() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _teleport(home, 0.0)
	magic.energy = magic.max_energy
	await _aim_at(home + Vector3(0.0, 0.0, -6.0))
	Input.action_press(&"ability_primary")
	await _frames(30)
	var chunk := rock_ability.rock
	var winding := rock_ability.state == RockManipulationAbility.State.HOLDING and magic.get_charge() > 0.0 and chunk != null
	Input.action_release(&"ability_primary")
	await _frames(3)
	var thrown := chunk != null and chunk.holder == null and chunk.linear_velocity.length() > 8.0
	_check("holding the click tears a chunk out and winds up a throw; letting go throws it", winding and thrown and rock_ability.state == RockManipulationAbility.State.IDLE, "winding %s, thrown %s, state %s" % [winding, thrown, rock_ability.state])
	await _frames(40)

	# In the air.
	main.world.reset_arena()
	await _frames(5)
	await _teleport(home, 0.0)
	magic.energy = magic.max_energy
	await _aim_at(home + Vector3(1.5, 0.0, -6.0))
	Input.action_press(&"jump")
	await _frames(14)
	var airborne := not player.is_on_floor()
	await _click()
	_check("a chunk is torn out while the caster is in the air", airborne and rock_ability.rock != null and rock_ability.state != RockManipulationAbility.State.IDLE, "airborne %s, state %s" % [airborne, rock_ability.state])
	Input.action_release(&"jump")
	await _frames(60)

	# At a sprint, with the light rock just pulled.
	var rock := rock_ability.rock
	var aim := Vector3(rig.get_aim_direction().x, 0.0, rig.get_aim_direction().z).normalized()
	Input.action_press(&"move_right")
	Input.action_press(&"dash")
	await _frames(45)
	var speed := player.get_horizontal_speed()
	var heading := player.velocity.normalized()
	var faces_run := player.get_facing_direction().dot(heading)
	var gap := rock.global_position.distance_to(player.get_center()) if rock != null else INF
	_check("a rock is carried at a sprint, the body facing where it runs", rock != null and rock.holder == player and speed > player.movement.sprint_speed * magic.get_move_speed_multiplier() - 0.3 and speed > 8.0 and faces_run > 0.9 and gap < 7.0, "%.2f m/s, facing the run %.2f, rock %.2f m away" % [speed, faces_run, gap])
	_release_all()
	await _frames(25)
	_check("standing again, the body turns back to where it aims", player.get_facing_direction().dot(aim) > 0.9, "facing %s, aim %s" % [player.get_facing_direction(), aim])
	await _tap(&"ability_secondary")
	await _frames(10)


## Digging: pulling again where a chunk was taken goes deeper, the ground below the soil is
## heavier stone, and bedrock stops everything.
func _test_digging() -> void:
	main.world.reset_arena()
	await _frames(5)
	var depths: Array[float] = []
	var materials: Array[int] = []
	var densities: Array[float] = []
	var reasons: Array[String] = []
	var aim_spot := DIG_SPOT
	rock_ability.chunk_size = rock_ability.data.max_chunk_size
	for i in 2:
		# Stand beside the hole and look down into it. A pit has straight walls, so from here
		# only the far half of its bottom is in sight: aim there. For the second pull, step a
		# little closer: from further back the near wall hides most of the bottom of a deep pit.
		await _teleport(DIG_SPOT + Vector3(0.0, 0.0, 1.8 - 0.3 * i), 0.0)
		magic.energy = magic.max_energy
		await _aim_at(_lowest_point_near(aim_spot))
		var aimed := magic.get_target_preview()
		reasons.append("%s %s %s" % [aimed.get("kind", &""), aimed.get("reason", ""), aimed.get("position", Vector3.INF)])
		aim_spot = aimed.get("position", DIG_SPOT) + Vector3(0.0, 0.0, -0.3)
		Input.action_press(&"ability_primary")
		await _frames(1)
		Input.action_release(&"ability_primary")
		await _frames(40)
		var chunk := rock_ability.rock
		if chunk != null and chunk.piece != null:
			materials.append(TerrainMaterials.STONE if chunk.piece.grid.material.has(TerrainMaterials.STONE) else chunk.piece.main_material)
			densities.append(chunk.mass / chunk.piece.volume)
		await _tap(&"ability_secondary")
		await _frames(5)
		if chunk != null:
			chunk.queue_free() # Out of the way of the next pull.
		depths.append(_lowest_point_near(DIG_SPOT).y)
	rock_ability.chunk_size = rock_ability.data.chunk_size
	_check("pulling again in the same hole digs deeper", depths.size() == 2 and depths[0] < -0.5 and depths[1] < depths[0] - 0.5, "hole bottom %s, targets %s" % [depths, reasons])
	await _shot("15_dug_hole.png")
	_check("deeper down the chunks hold stone, which is heavier", materials.size() == 2 and materials[0] == TerrainMaterials.SOIL and materials[1] == TerrainMaterials.STONE and densities[1] > densities[0] + 3.0, "materials %s, kg/m³ %s" % [materials, densities])
	# Dig a shaft straight down to the bedrock (directly through the terrain).
	var shaft := Vector3(-6.0, 0.0, 22.0)
	for i in 8:
		var depth := terrain.get_surface_height(shaft.x, shaft.z)
		if depth <= Arena.BEDROCK_HEIGHT + 0.2:
			break
		terrain.extract(TerrainCarve.block(Vector3(shaft.x, depth, shaft.z), Vector3.UP, Vector3.BACK, 1.2, i), 0.25)
	var floor_of_shaft := terrain.get_surface_height(shaft.x, shaft.z)
	var at_bottom := Vector3(shaft.x, floor_of_shaft, shaft.z)
	_check("digging stops on the bedrock", absf(floor_of_shaft - Arena.BEDROCK_HEIGHT) < 0.35 and terrain.material_at(at_bottom + Vector3.DOWN * 0.15) == TerrainMaterials.BEDROCK, "bottom at %.2f m" % floor_of_shaft)
	var nothing := terrain.measure(TerrainCarve.block(at_bottom, Vector3.UP, Vector3.BACK, 0.8, 1))
	_check("bedrock can't be pulled out", float(nothing["volume"]) < 0.02, "%.3f m³" % nothing["volume"])


## By default a chunk comes out as a squared-off block of earth (marked by a square outline);
## the ability can be set to pull rounded lumps instead, holding about as much earth. The shape
## seed is fixed: a lump's random bulges alone can change its weight by a third.
func _test_chunk_shapes() -> void:
	var definition := rock_ability.data
	var spot := home + Vector3(0.0, 0.0, -5.0)
	var results := {}
	for shape: TerrainCarve.Shape in [TerrainCarve.Shape.BLOCK, TerrainCarve.Shape.LUMP]:
		definition.chunk_shape = shape
		main.world.reset_arena()
		await _frames(5)
		await _teleport(home, 0.0)
		rock_ability._next_seed = 7
		await _aim_at(spot)
		var outline: StringName = magic.get_target_preview().get("outline", &"")
		await _pull_rock(spot, definition.max_chunk_size)
		var chunk := rock_ability.rock
		if chunk == null or chunk.piece == null:
			results[shape] = {"outline": outline, "fill": 0.0, "mass": 0.0}
			continue
		# Facing the player straight down -z, a block's sides line up with the world axes, so it
		# fills nearly all of its bounding box; a lump fills much less of it.
		var mesh := chunk.piece.mesh
		var box := mesh.get_aabb()
		results[shape] = {"outline": outline, "fill": _mesh_volume(mesh) / (box.size.x * box.size.y * box.size.z), "mass": chunk.mass}
		await _tap(&"ability_secondary")
		await _frames(5)
	definition.chunk_shape = TerrainCarve.Shape.BLOCK
	var block: Dictionary = results.get(TerrainCarve.Shape.BLOCK, {})
	var lump: Dictionary = results.get(TerrainCarve.Shape.LUMP, {})
	_check("by default a chunk comes out as a squared-off block, marked by a square", block.get("outline") == &"square" and block.get("fill", 0.0) > 0.85, "outline %s, fills %.2f of its box" % [block.get("outline"), block.get("fill", 0.0)])
	_check("set to lumps, the chunk comes out rounded, marked by a ring", lump.get("outline") == &"circle" and lump.get("fill", 1.0) < 0.72, "outline %s, fills %.2f of its box" % [lump.get("outline"), lump.get("fill", 0.0)])
	var ratio: float = lump.get("mass", 0.0) / maxf(block.get("mass", 0.0), 0.001)
	_check("a lump holds about as much earth as a block of the same size", ratio > 0.7 and ratio < 1.4, "block %.0f kg, lump %.0f kg" % [block.get("mass", 0.0), lump.get("mass", 0.0)])
	main.world.reset_arena()
	await _frames(5)


## The hole a block leaves has the block's shape: straight walls and sharp corners, whichever
## way the block faced, not a hole with rounded, bevelled corners. Checked on what is drawn and
## collided with: rays cast down just inside each corner of the hole reach its floor, as deep
## as in its middle.
func _test_pit_shape() -> void:
	main.world.reset_arena()
	await _frames(5)
	var space: PhysicsDirectSpaceState3D = main.world.get_world_3d().direct_space_state
	var details: Array[String] = []
	var all_deep := true
	for pit: Array in [[Vector3(-4.0, 0.0, 9.0), 0.0], [Vector3(4.0, 0.0, 9.0), deg_to_rad(30.0)]]:
		var middle: Vector3 = pit[0]
		var carve := TerrainCarve.block(middle, Vector3.UP, Vector3(sin(pit[1]), 0.0, cos(pit[1])), 1.18, 3)
		terrain.extract(carve, 0.15)
		terrain.flush()
		await _frames(3)
		var floor_y := _floor_below(space, middle)
		var inset := Vector3(carve.half_extents.x - 0.12, 0.0, carve.half_extents.z - 0.12)
		var corners: Array[String] = []
		for corner: Vector3 in [Vector3(1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(-1, 0, -1)]:
			var y := _floor_below(space, middle + carve.basis * (corner * inset))
			all_deep = all_deep and floor_y < -0.7 and y < floor_y + 0.25
			corners.append("%.2f" % y)
		details.append("middle %.2f, corners %s" % [floor_y, ", ".join(corners)])
	_check("a pit keeps the block's square corners, straight or turned", all_deep, "floor (m): %s" % [" / ".join(details)])
	await _shot("19_pit_corners.png")
	main.world.reset_arena()
	await _frames(5)


## Every part of the arena is earth: chunks come out of a column's side and a cliff face too.
func _test_walls_and_cliffs() -> void:
	main.world.reset_arena()
	await _frames(5)
	# The east column stands at (21, 0, 11) with a 1.1 m radius.
	await _teleport(Vector3(16.5, 0.0, 11.0), -PI / 2.0)
	var column_side := Vector3(19.95, 1.4, 11.0)
	await _aim_at(column_side)
	var preview := magic.get_target_preview()
	var normal: Vector3 = preview.get("normal", Vector3.ZERO)
	_check("a column's side can be targeted", preview.get("kind") == &"extract" and preview.get("valid", false) and normal.x < -0.6, "preview %s, reason '%s'" % [preview.get("kind"), preview.get("reason", "")])
	var target: Vector3 = preview.get("position", column_side)
	magic.energy = magic.max_energy
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	await _frames(40)
	var chunk := rock_ability.rock
	_check("a chunk comes out of the column, leaving a hole in it", chunk != null and chunk.holder == player and chunk.piece.main_material == TerrainMaterials.CUT_STONE and not terrain.is_solid(target - normal * 0.25), "chunk %s" % [chunk])
	await _shot("16_column_chunk.png")
	await _tap(&"ability_secondary")
	# The north cliffs start about 30 m from the centre, behind the invisible boundary (west of the
	# lake, which lies along them).
	await _teleport(Vector3(-4.5, 0.0, -26.0), 0.0)
	await _aim_at(Vector3(-4.5, 1.6, -31.0))
	preview = magic.get_target_preview()
	var cliff_point: Vector3 = preview.get("position", Vector3.ZERO)
	_check("a cliff face can be targeted through the boundary", preview.get("kind") == &"extract" and preview.get("valid", false) and cliff_point.z < -29.9 and cliff_point.y > 0.8, "target %s, reason '%s'" % [cliff_point, preview.get("reason", "")])
	magic.energy = magic.max_energy
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	await _frames(40)
	chunk = rock_ability.rock
	_check("a chunk of cliff rock comes out of the cliff", chunk != null and chunk.holder == player and chunk.piece.main_material == TerrainMaterials.CLIFF, "chunk %s" % [chunk])
	await _tap(&"ability_secondary")
	await _teleport(home, 0.0)


## Cutting through a column's base: what was above has nothing holding it up and falls as one
## heavy rock, too heavy to lift.
func _test_collapse() -> void:
	main.world.reset_arena()
	await _frames(5)
	var rocks_before: int = main.world.count_objects(&"rock")
	var base := Vector3(21.0, 0.6, 11.0)
	# Rounded lumps here, so that shape keeps being tested too.
	terrain.extract(TerrainCarve.lump(base, Vector3.UP, 1.0, 3), 0.3)
	for i in 6:
		var around := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 6.0)
		terrain.extract(TerrainCarve.lump(base + around * 0.9, around, 0.95, i), 0.3)
	await _frames(2)
	var fallen: Rock = null
	for child in main.world.spawned.get_children():
		var candidate := child as Rock
		if candidate != null and (fallen == null or candidate.mass > fallen.mass):
			fallen = candidate
	_check("a column cut at its base breaks off as one rock", main.world.count_objects(&"rock") == rocks_before + 1 and fallen != null and fallen.mass > 800.0 and not terrain.is_solid(Vector3(21.0, 4.5, 11.0)), "rock %s kg" % [fallen.mass if fallen else 0.0])
	if fallen == null:
		return
	var top_before := fallen.global_position.y
	for i in 120:
		await physics_frame
	_check("the broken-off column falls", fallen.global_position.y < top_before - 0.3, "centre %.2f -> %.2f m" % [top_before, fallen.global_position.y])
	await _teleport(Vector3(14.0, 0.0, 11.0), -PI / 2.0)
	var middle := fallen.to_global((fallen.piece.mesh as Mesh).get_aabb().get_center())
	await _aim_at(middle)
	await _shot("17_fallen_column.png")
	magic.mastery = 1
	await _frames(2)
	var preview := magic.get_target_preview()
	_check("at mastery 1, it is too heavy to lift", preview.get("kind") == &"grab" and not preview.get("valid", true) and String(preview.get("reason", "")).begins_with("Too heavy"), "preview %s '%s' at %s, column middle %s" % [preview.get("kind"), preview.get("reason", ""), preview.get("position"), middle])
	magic.mastery = 2
	await _frames(2)
	preview = magic.get_target_preview()
	_check("at mastery 2 it can be lifted, by holding the button", preview.get("kind") == &"grab" and preview.get("valid", false) and rock_ability.get_lift_time(fallen.mass) > 0.5 and hud._ability_hint.text.begins_with("Hold"), "preview %s '%s', lift %.2f s, hint '%s'" % [preview.get("kind"), preview.get("reason", ""), rock_ability.get_lift_time(fallen.mass), hud._ability_hint.text])
	Input.action_press(&"ability_primary")
	await _frames(20)
	var straining := rock_ability.state == RockManipulationAbility.State.LIFTING and fallen.holder == null
	var frames := 20
	while rock_ability.state == RockManipulationAbility.State.LIFTING and frames < 400:
		await physics_frame
		frames += 1
	var expected := roundi(rock_ability.get_lift_time(fallen.mass) * Engine.physics_ticks_per_second)
	_check("lifting it takes the charge, then it is held", straining and fallen.holder == player and absi(frames - expected) <= 3, "straining %s, held after %d frames (expected %d)" % [straining, frames, expected])
	Input.action_release(&"ability_primary")
	await _frames(40)
	_check("letting go of the button after lifting doesn't throw it", rock_ability.state == RockManipulationAbility.State.HOLDING and fallen.holder == player)
	await _tap(&"ability_secondary")
	await _teleport(home, 0.0)


## Rocks sticking out of the ground are found whole, cut level with the floor: the columns, the
## steps, the cover walls, the platform and the natural outcrops. Flat ground and the ring of
## cliffs are not: they are part of something far bigger.
func _test_outcrops_found() -> void:
	main.world.reset_arena()
	await _frames(5)
	var space: PhysicsDirectSpaceState3D = main.world.get_world_3d().direct_space_state
	# [name, ray from, ray towards, lightest, heaviest (kg); 0 = must find nothing]
	var cases := [
		["east column", Vector3(16.0, 1.4, 11.0), Vector3(21.0, 1.4, 11.0), 1600.0, 2600.0],
		["west cover wall", Vector3(-11.0, 0.8, 9.0), Vector3(-11.0, 0.6, 5.0), 250.0, 550.0],
		["tallest step", Vector3(18.0, 4.0, -12.0), Vector3(18.0, 2.0, -16.0), 700.0, 1300.0],
		["platform", Vector3(-8.0, 1.0, -19.0), Vector3(-12.0, 1.0, -19.0), 18000.0, 28000.0],
		["boulder", Vector3(-12.0, 1.0, 2.0), Vector3(-17.0, 0.8, 2.0), 300.0, 650.0],
		["tor", Vector3(14.0, 1.5, -4.0), Vector3(19.0, 1.2, -4.0), 2200.0, 3600.0],
		["spire", Vector3(-7.0, 2.0, -19.0), Vector3(-7.0, 2.0, -24.0), 500.0, 1100.0],
		["slab", Vector3(19.0, 1.0, 16.0), Vector3(23.0, 0.8, 20.0), 200.0, 500.0],
		["open floor", Vector3(0.0, 1.6, 9.0), Vector3(0.0, 0.0, 5.0), 0.0, 0.0],
		["cliff face", Vector3(2.0, 1.6, -25.0), Vector3(2.0, 1.6, -31.0), 0.0, 0.0],
	]
	for case: Array in cases:
		var from: Vector3 = case[1]
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + (case[2] - from).normalized() * 30.0, PhysicsLayers.WORLD))
		var found: TerrainOutcrop = null
		var started := Time.get_ticks_usec()
		if not hit.is_empty():
			found = terrain.find_outcrop(hit["position"], hit["normal"], 60000.0)
		var took := (Time.get_ticks_usec() - started) / 1000.0
		if case[4] == 0.0:
			_check("%s: nothing to take whole" % case[0], not hit.is_empty() and found == null and took < 10.0, "found %s in %.1f ms" % [found, took])
		else:
			var ok: bool = found != null and found.mass >= case[3] and found.mass <= case[4] and absf(found.cut_height - Arena.FLOOR_LEVEL) < 0.05
			_check("%s: found whole, cut level with the floor" % case[0], ok, "%.0f kg, cut at %.2f m, %.1f ms" % [found.mass if found else 0.0, found.cut_height if found else NAN, took] if found else "none (hit %s)" % [not hit.is_empty()])


## Holding the button on a column cuts the whole of it free and lifts it: after a charge that
## takes longer for heavier rock, the column is a rock weighing what it was, held by the player,
## leaving the floor flat where it stood. Holding it drains energy, and the camera steps back.
func _test_sever_column() -> void:
	main.world.reset_arena()
	await _frames(5)
	magic.mastery = 2
	await _teleport(Vector3(15.5, 0.0, 11.0), -PI / 2.0)
	await _aim_at(Vector3(19.95, 1.4, 11.0))
	var preview := magic.get_target_preview()
	var outcrop := preview.get("outcrop") as TerrainOutcrop
	_check("aiming at a column offers to lift it whole", preview.get("kind") == &"extract" and outcrop != null and preview.get("outcrop_valid", false) and hud._ability_hint.text.contains("whole"), "outcrop %s, valid %s, hint '%s'" % [outcrop, preview.get("outcrop_valid"), hud._ability_hint.text])
	await _shot("20_outcrop_target.png")
	if outcrop == null:
		return
	var estimate := outcrop.mass
	var around := AABB(Vector3(18.0, -1.0, 8.0), Vector3(6.0, 8.0, 6.0))
	var volume_before := terrain.measure_volume(around)
	var energy_before := magic.energy
	var rocks_before: int = main.world.count_objects(&"rock")
	Input.action_press(&"ability_primary")
	await _frames(30)
	var cutting := rock_ability.state == RockManipulationAbility.State.SEVERING and magic.get_charge() > 0.0 and magic.get_charge() < 1.0 and terrain.is_solid(Vector3(21.0, 3.0, 11.0))
	_check("holding the button starts cutting it free (it is still standing)", cutting, "state %s, charge %.2f" % [rock_ability.state, magic.get_charge()])
	await _shot("21_cutting_free.png")
	var frames := 30
	while rock_ability.state == RockManipulationAbility.State.SEVERING and frames < 400:
		await physics_frame
		frames += 1
	var expected := roundi(maxf(rock_ability.get_lift_time(estimate), rock_ability.data.sever_hold_time) * Engine.physics_ticks_per_second)
	var column := rock_ability.rock
	_check("after the charge (about 2 s for a 2 t column) it comes free and is held", column != null and column.holder == player and absi(frames - expected) <= 3 and frames > 90, "after %d frames (expected %d), rock %s" % [frames, expected, column])
	if column == null:
		Input.action_release(&"ability_primary")
		return
	var lost := volume_before - terrain.measure_volume(around)
	_check("the column is gone from the terrain, leaving the floor flat", not terrain.is_solid(Vector3(21.0, 3.0, 11.0)) and terrain.is_solid(Vector3(21.0, -0.3, 11.0)) and absf(terrain.get_surface_height(21.0, 11.0) - Arena.FLOOR_LEVEL) < 0.05, "surface %.3f m" % terrain.get_surface_height(21.0, 11.0))
	_check("the rock is exactly the matter cut free, and weighs what was shown", absf(column.piece.volume - lost) < 0.01 and absf(column.mass - estimate) < estimate * 0.02 and main.world.count_objects(&"rock") == rocks_before + 1, "rock %.3f m³ / %.0f kg, ground lost %.3f m³, shown %.0f kg" % [column.piece.volume, column.mass, lost, estimate])
	_check("cutting it free costs energy", magic.energy < energy_before - 20.0, "%.1f -> %.1f" % [energy_before, magic.energy])
	await _frames(60)
	var bounds := column.get_world_bounds()
	_check("still holding the button, it is heaved up and held, not thrown", rock_ability.state == RockManipulationAbility.State.HOLDING and column.holder == player and bounds.position.y > 0.15, "state %s, bottom at %.2f m" % [rock_ability.state, bounds.position.y])
	Input.action_release(&"ability_primary")
	await _frames(60)
	_check("letting go of the button doesn't throw it either", rock_ability.state == RockManipulationAbility.State.HOLDING and column.holder == player)
	var energy_held := magic.energy
	await _frames(60)
	var drain := energy_held - magic.energy
	_check("holding a heavy rock drains energy (and none comes back)", drain > 2.0 and drain < 10.0, "%.1f energy in a second" % drain)
	_check("the camera steps back to keep it in view", rig.get_current_distance() > rig.distance + 0.8, "%.2f m (normally %.2f)" % [rig.get_current_distance(), rig.distance])
	_check("carrying it slows the player right down", magic.get_move_speed_multiplier() < 0.55, "x%.2f" % magic.get_move_speed_multiplier())
	await _shot("22_holding_column.png")
	magic.energy = 0.5
	await _frames(10)
	_check("when the energy runs out, the rock slips from the grip", column.holder == null and rock_ability.state == RockManipulationAbility.State.IDLE)
	await _frames(60)
	magic.energy = magic.max_energy


## Letting go of the button before the charge is full cancels the cut: nothing changes. A short
## click on the same column still tears a chunk out of it.
func _test_sever_cancel_and_tap() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _teleport(Vector3(-15.5, 0.0, 11.0), PI / 2.0)
	await _aim_at(Vector3(-19.95, 1.4, 11.0))
	var energy_before := magic.energy
	var rocks_before: int = main.world.count_objects(&"rock")
	Input.action_press(&"ability_primary")
	await _frames(45)
	var was_cutting := rock_ability.state == RockManipulationAbility.State.SEVERING
	Input.action_release(&"ability_primary")
	await _frames(5)
	_check("letting go early cancels the cut: nothing changes", was_cutting and rock_ability.state == RockManipulationAbility.State.IDLE and terrain.is_solid(Vector3(-21.0, 3.0, 11.0)) and main.world.count_objects(&"rock") == rocks_before and is_equal_approx(magic.energy, energy_before), "was cutting %s, state %s, energy %.1f -> %.1f" % [was_cutting, rock_ability.state, energy_before, magic.energy])
	await _frames(10)
	await _click()
	await _frames(40)
	var chunk := rock_ability.rock
	_check("a click on it still tears a chunk out, leaving the column standing", chunk != null and chunk.holder == player and chunk.mass < 200.0 and terrain.is_solid(Vector3(-21.0, 4.0, 11.0)), "chunk %s kg" % [chunk.mass if chunk else 0.0])
	await _tap(&"ability_secondary")
	await _frames(10)


## While cutting free, the wheel raises the cut: only the top of the column comes away, and its
## foot stays in the ground.
func _test_sever_raised_cut() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _teleport(Vector3(-15.5, 0.0, 11.0), PI / 2.0)
	await _aim_at(Vector3(-19.95, 1.4, 11.0))
	var whole := magic.get_target_preview().get("outcrop") as TerrainOutcrop
	Input.action_press(&"ability_primary")
	var frames := 0
	while rock_ability.state != RockManipulationAbility.State.SEVERING and frames < 30:
		await physics_frame
		frames += 1
	await _wheel(&"manipulate_push", 4)
	var preview := magic.get_target_preview()
	var raised := preview.get("outcrop") as TerrainOutcrop
	_check("the wheel raises the cut while cutting free", whole != null and raised != null and preview.get("kind") == &"sever" and raised.cut_height > 1.0 and raised.mass < whole.mass * 0.85, "cut at %.2f m, %.0f of %.0f kg" % [raised.cut_height if raised else NAN, raised.mass if raised else 0.0, whole.mass if whole else 0.0])
	await _shot("23_raised_cut.png")
	frames = 0
	while rock_ability.state == RockManipulationAbility.State.SEVERING and frames < 300:
		await physics_frame
		frames += 1
	Input.action_release(&"ability_primary")
	var top := rock_ability.rock
	var cut := raised.cut_height if raised else 1.0
	var foot_stays := terrain.is_solid(Vector3(-21.0, cut - 0.4, 11.0)) and absf(terrain.get_surface_height(-21.0, 11.0) - cut) < 0.1
	_check("only the part above the cut comes away; the foot of the column stays", top != null and top.holder == player and foot_stays and not terrain.is_solid(Vector3(-21.0, 3.5, 11.0)), "rock %s, stump top at %.2f m" % [top, terrain.get_surface_height(-21.0, 11.0)])
	await _tap(&"ability_secondary")
	await _frames(10)


## What the caster can lift depends on mastery: at level 1 the tor is too heavy to lift whole; a
## higher level lifts the same rock sooner, and the test key changes the level. Nobody can cut
## free the ground they stand on.
func _test_mastery_limits() -> void:
	main.world.reset_arena()
	await _frames(5)
	magic.mastery = 1
	await _teleport(Vector3(14.0, 0.0, -4.0), -PI / 2.0)
	await _aim_at(Vector3(17.2, 1.3, -4.0))
	var preview := magic.get_target_preview()
	var tor := preview.get("outcrop") as TerrainOutcrop
	_check("at mastery 1, the tor is too heavy to lift whole", tor != null and not preview.get("outcrop_valid", true) and String(preview.get("outcrop_reason", "")).begins_with("Too heavy"), "outcrop %s, '%s'" % [tor, preview.get("outcrop_reason", "")])
	await _shot("24_too_heavy.png")
	Input.action_press(&"ability_primary")
	await _frames(40)
	Input.action_release(&"ability_primary")
	await _frames(5)
	_check("holding on it then does nothing", rock_ability.state == RockManipulationAbility.State.IDLE and terrain.is_solid(Vector3(19.0, 2.0, -4.0)) and main.world.count_objects(&"rock") == 0)
	await _tap(&"debug_mastery")
	_check("the test key raises the mastery level", magic.mastery == 2 and magic.get_status_text().contains("mastery 2"), "mastery %d, '%s'" % [magic.mastery, magic.get_status_text()])
	var times := []
	for level in [2, 3, 4]:
		magic.mastery = level
		times.append(rock_ability.get_lift_time(2000.0))
	magic.mastery = 2
	_check("a higher mastery lifts the same rock sooner, and rock today's chunks weigh at once", times[0] > times[1] and times[1] > 0.0 and times[2] == 0.0 and rock_ability.get_lift_time(170.0) == 0.0 and rock_ability.get_lift_time(800.0) < times[0], "2 t: %s s" % [times])
	magic.mastery = 4
	await _teleport(Vector3(-19.0, 2.0, -17.0), PI / 2.0)
	await _aim_at(Vector3(-15.0, 2.0, -17.0))
	preview = magic.get_target_preview()
	_check("nobody can cut free what they stand on", preview.get("outcrop") != null and not preview.get("outcrop_valid", true) and String(preview.get("outcrop_reason", "")).contains("standing on it"), "outcrop %s, '%s'" % [preview.get("outcrop"), preview.get("outcrop_reason", "")])
	magic.mastery = 2
	await _teleport(home, 0.0)


## Matter is never lost: past the rock limit, the oldest rock lying still settles back into the
## ground where it lies, adding its matter to the terrain there.
func _test_settling() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(-2.0, 0.0, -5.0), rock_ability.data.max_chunk_size)
	var chunk := rock_ability.rock
	var volume := chunk.piece.volume
	await _frames(40)
	await _tap(&"ability_secondary")
	for i in 360:
		await physics_frame
		if i > 60 and chunk.get_rest_time() > World.SETTLE_REST_TIME:
			break
	var around := AABB(chunk.global_position - Vector3(1.5, 1.5, 1.5), Vector3(3.0, 3.0, 3.0))
	var volume_before := terrain.measure_volume(around)
	var state := "rest %.2f s, speed %.2f, spin %.2f, at %s" % [chunk.get_rest_time(), chunk.linear_velocity.length(), chunk.angular_velocity.length(), chunk.global_position]
	for i in World.OBJECT_LIMITS[&"rock"]:
		var extra := Rock.new()
		extra.build(Vector3.ONE * 0.4, i, 5.0)
		extra.position = Vector3(2.0 + i * 0.9, 1.0, 24.0)
		main.world.spawn(extra, extra.kind)
	await _frames(3)
	var gained := terrain.measure_volume(around) - volume_before
	var settled := not is_instance_valid(chunk) or chunk.is_queued_for_deletion()
	_check("past the limit, the oldest resting rock settles back into the ground", settled and absf(gained - volume) < volume * 0.35, "settled %s, ground gained %.3f m³ for a %.3f m³ rock (%s)" % [settled, gained, volume, state])
	await _shot("18_settled_rock.png")


## Rocks are heavy: one landing on the ground knocks it (the ground shakes under the view, harder for
## a heavier rock), and so does one dropped onto a rock lying on the ground. Two rocks meeting in
## the air only clack: the ground doesn't shake.
func _test_rock_knocks() -> void:
	main.world.reset_arena()
	await _frames(5)
	var knocks: Array[Dictionary] = []
	var listener := func(kind: StringName, _at: Vector3, details: Dictionary) -> void:
		if kind == &"impact" and details.has("ground"):
			knocks.append(details)
	main.world.effect_requested.connect(listener)
	var spot := home + Vector3(-3.0, 0.0, 4.0)
	spot.y = terrain.get_surface_height(spot.x, spot.z)
	var light := await _drop_rock(spot, 0.8, 60.0, 3.0, knocks)
	var light_quake := rig._quake
	await _frames(90)
	var heavy := await _drop_rock(spot + Vector3(3.0, 0.0, 0.0), 1.6, 4000.0, 3.0, knocks)
	var heavy_quake := rig._quake
	_check("a rock landing knocks the ground, and the ground shakes", not light.is_empty() and light["ground"] and light_quake > 0.0, "knock %s, quake %.2f" % [light, light_quake])
	_check("a heavier rock knocks harder and shakes the ground more", not heavy.is_empty() and heavy["ground"] and heavy["strength"] > light.get("strength", 1.0) + 0.2 and heavy_quake > light_quake, "light %.2f (quake %.2f), heavy %.2f (quake %.2f)" % [light.get("strength", 0.0), light_quake, heavy.get("strength", 0.0), heavy_quake])
	await _frames(90)
	var on_rock := await _drop_rock(spot + Vector3(3.0, 0.0, 0.0), 0.6, 60.0, 4.0, knocks)
	_check("a rock dropped on a rock lying on the ground knocks the ground too", not on_rock.is_empty() and on_rock["ground"] and on_rock["stone"], "knock %s" % on_rock)
	await _frames(120)
	# Two rocks flying into each other high above the ground.
	knocks.clear()
	var calm := rig._quake == 0.0
	var pair: Array[Rock] = []
	for side in [-1.0, 1.0]:
		var rock := Rock.new()
		rock.build(Vector3.ONE * 0.8, 9, 300.0)
		main.world.spawn(rock, rock.kind)
		rock.global_position = spot + Vector3(side * 1.6, 9.0, 0.0)
		rock.gravity_scale = 0.0
		rock.linear_velocity = Vector3(-side * 6.0, 0.0, 0.0)
		pair.append(rock)
	await _frames(30)
	var air := knocks.filter(func(details: Dictionary) -> bool: return not details["ground"])
	_check("two rocks meeting in the air clack once, and the ground doesn't shake", air.size() == 1 and knocks.size() == 1 and air[0]["stone"] and calm and rig._quake == 0.0, "knocks %s, quake %.2f" % [knocks, rig._quake])
	for rock in pair:
		rock.queue_free()
	main.world.effect_requested.disconnect(listener)


func _test_heavy_rocks() -> void:
	var spot := home + Vector3(-3.0, 0.0, 4.0)
	spot.y = terrain.get_surface_height(spot.x, spot.z)
	# Running and sprinting past a heavy rock, brushing it: it doesn't budge or turn.
	for sprint in [false, true]:
		main.world.reset_arena()
		await _frames(5)
		var boulder := await _rest_rock(spot, 1.15, 3000.0)
		var start := boulder.global_transform
		await _teleport(spot + Vector3(0.0, 0.0, 3.0), 0.0)
		Input.action_press(&"move_forward")
		if sprint:
			Input.action_press(&"dash")
		await _frames(70)
		_release_all()
		await _frames(20)
		var moved := boulder.global_position.distance_to(start.origin)
		var turned := boulder.global_basis.get_rotation_quaternion().angle_to(start.basis.get_rotation_quaternion())
		_check("%s into a heavy rock doesn't move it" % ("sprinting" if sprint else "running"), moved < 0.05 and turned < 0.05, "moved %.2f m, turned %.2f rad" % [moved, turned])
		boulder.queue_free()
	# A light chunk is still pushed along.
	main.world.reset_arena()
	await _frames(5)
	var chunk := await _rest_rock(spot, 0.35, 40.0)
	var chunk_start := chunk.global_position
	await _teleport(spot + Vector3(0.0, 0.0, 2.0), 0.0)
	Input.action_press(&"move_forward")
	await _frames(60)
	_release_all()
	_check("walking into a light chunk pushes it along", chunk.global_position.distance_to(chunk_start) > 0.3, "moved %.2f m" % chunk.global_position.distance_to(chunk_start))
	chunk.queue_free()
	# A light rock held against a heavy one lying on the ground, rammed into it and pressed on.
	main.world.reset_arena()
	await _frames(5)
	await _teleport(home + Vector3(8.0, 0.0, -8.0), 0.0)
	var heavy := await _rest_rock(spot, 1.1, 1000.0)
	var heavy_start := heavy.global_position
	var held := await _rest_rock(spot + Vector3(3.0, 0.0, 0.0), 0.6, 150.0, 7)
	held.grab(player)
	for i in 120:
		var target := (spot + Vector3(3.0, 0.4, 0.0)).lerp(spot + Vector3(-4.0, 0.4, 0.0), minf(i / 40.0, 1.0))
		held.set_hold_target(target, Vector3.ZERO, rock_ability.data.hold_force, Vector3.ZERO)
		await physics_frame
	held.release(Vector3.ZERO, 0.0)
	await _frames(30)
	_check("a light rock held against a heavy one hardly moves it", heavy.global_position.distance_to(heavy_start) < 0.2, "moved %.2f m" % heavy.global_position.distance_to(heavy_start))
	held.queue_free()
	heavy.queue_free()
	# A rock flung into an equal one lying on the ground: it is knocked a little way and stays.
	var struck := await _rest_rock(spot, 0.6, 150.0)
	var struck_start := struck.global_position
	var flung := Rock.new()
	flung.build(Vector3.ONE * 0.6, 7, 150.0)
	main.world.spawn(flung, flung.kind)
	flung.global_position = Vector3(spot.x + 3.0, struck_start.y, spot.z)
	flung.gravity_scale = 0.0
	flung.linear_velocity = Vector3(-10.0, 0.0, 0.0)
	await _frames(25)
	flung.gravity_scale = flung.free_gravity_scale
	await _frames(100)
	var knocked := struck.global_position.distance_to(struck_start)
	_check("a rock knocked by an equal one moves a little and stops", knocked > 0.1 and knocked < 1.6 and struck.linear_velocity.length() < 0.2, "moved %.2f m, %.2f m/s" % [knocked, struck.linear_velocity.length()])
	struck.queue_free()
	flung.queue_free()


## A rock meets a character as an 80 kg body, not a wall: a heavy one keeps going, carries it along
## or knocks it from under itself, a light one is stopped.
func _test_heavy_rocks_plow() -> void:
	await _teleport(home + Vector3(8.0, 0.0, -8.0), 0.0)
	# Flung level into the dummy at 10 m/s: a 1 t rock hardly slows, a 40 kg chunk is stopped.
	for flung in [[1.1, 1000.0], [0.35, 40.0]]:
		var shot := await _rock_into_dummy(flung[0], flung[1], Vector3(4.0, dummy.center_height, 0.0), Vector3(-10.0, 0.0, 0.0), 40)
		var kept: float = shot["after"] / maxf(shot["before"], 0.01)
		if flung[1] > 100.0:
			_check("a heavy rock thrown at a character keeps going", shot["hurt"] and kept > 0.85, "hurt %s, kept %.0f%% of %.1f m/s" % [shot["hurt"], kept * 100.0, shot["before"]])
		else:
			_check("a light rock thrown at a character is stopped", shot["hurt"] and kept < 0.5, "hurt %s, kept %.0f%% of %.1f m/s" % [shot["hurt"], kept * 100.0, shot["before"]])
	# A 3 t rock drifting into it slowly (too slow to hurt): it is carried along, the rock goes on.
	var drift := await _rock_into_dummy(1.15, 3000.0, Vector3(2.5, dummy.center_height, 0.0), Vector3(-3.0, 0.0, 0.0), 60)
	_check("a slow heavy rock carries a character along", not drift["hurt"] and drift["dummy_moved"] > 0.6 and drift["final_speed"] > 2.0, "hurt %s, dummy moved %.2f m, rock at %.2f m/s" % [drift["hurt"], drift["dummy_moved"], drift["final_speed"]])
	# Dropped on its head: the dummy is pushed out from under it and the rock lands on the ground.
	var dropped := await _rock_into_dummy(1.1, 1000.0, Vector3(0.1, 3.5, 0.0), Vector3.ZERO, 90, true)
	_check("a heavy rock dropped on a character knocks it aside and lands", dropped["dummy_moved"] > 0.5 and dropped["rock_height"] < 1.0, "dummy moved %.2f m, rock %.2f m above the post" % [dropped["dummy_moved"], dropped["rock_height"]])


## A weight pressing a character against the ground (GameCharacter.add_load(), here fed by hand
## every step as a rock lying on it would): a light one does nothing; from pin_load the character
## is pressed down a little, only crawls (no jump, no dash) and takes no damage; from hurt_load
## its body gives way, losing height and health together, and it can still crawl away (then it
## straightens up); from crush_load it is pressed flat in a moment, and the weight then passes
## through it. A weight pressing at a slant squeezes it out sideways instead of pinning it.
func _test_crushing() -> void:
	main.world.reset_arena()
	await _frames(5)
	var spot := home + Vector3(8.0, 0.0, -8.0)
	await _teleport(spot, 0.0)
	var presser := Rock.new()
	presser.build(Vector3.ONE * 0.5, 4, 50.0)
	main.world.spawn(presser, presser.kind)
	presser.global_position = spot + Vector3(0.0, 0.5, 30.0)
	presser.freeze = true
	var on_head := func() -> Vector3: return player.global_position + Vector3.UP * 1.8
	# Light: nothing.
	for i in 30:
		await physics_frame
		player.add_load(Vector3.DOWN * 120.0, presser, on_head.call())
	_check("a light weight doesn't pin a character", not player.is_pinned() and is_equal_approx(player.health, player.max_health), "load %.0f kg" % player.get_load())
	# Pinned: crawls, can't jump or dash, isn't hurt.
	var start := player.global_position
	var fastest := 0.0
	var jumped := false
	Input.action_press(&"move_forward")
	for i in 60:
		await physics_frame
		player.add_load(Vector3.DOWN * 600.0, presser, on_head.call())
		if i == 20 or i == 40:
			Input.action_press(&"jump")
			Input.action_press(&"dash")
		elif i == 22 or i == 42:
			Input.action_release(&"jump")
			Input.action_release(&"dash")
		if i > 10:
			fastest = maxf(fastest, player.get_horizontal_speed())
			jumped = jumped or player.global_position.y > start.y + 0.15
	_release_all()
	var crawled := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	_check("a heavy weight pins a character: pressed down a little, it crawls, unhurt", player.is_pinned() and player.get_state_name() == "pinned" and fastest <= player.movement.crawl_speed + 0.05 and crawled > 0.5 and is_equal_approx(player.health, player.max_health) and player.get_height_share() < 0.97 and player.get_height_share() > 0.85, "load %.0f kg, fastest %.2f m/s, crawled %.2f m, health %.0f, height %.2f" % [player.get_load(), fastest, crawled, player.health, player.get_height_share()])
	_check("a pinned character can't jump or dash", not jumped and not player.motor.is_dodging(), "jumped %s" % jumped)
	# Hurt: loses health while it lasts, a little at a time.
	var hits: Array[Hit] = []
	var on_hit := func(hit: Hit) -> void: hits.append(hit)
	player.damaged.connect(on_hit)
	for i in 60:
		await physics_frame
		player.add_load(Vector3.DOWN * 2000.0, presser, on_head.call())
	var lost := player.max_health - player.health
	var pressed_to := player.get_height_share()
	var flat_share := 0.8 / 1.8 # The player's capsule: as short as it is wide.
	var expected := 1.0 - (1.0 - flat_share) * (lost / player.max_health)
	_check("a crushing weight presses the body down, hurting it as it goes", lost > 40.0 and lost < 90.0 and not player.is_dead and hits.size() >= 3 and hits[0].tags.has(&"crush") and pressed_to < expected + 0.08, "lost %.0f in 1 s, %d blows, height %.2f" % [lost, hits.size(), pressed_to])
	# Freed (it crawled out): the weight eases off at once, and it straightens up.
	for i in 60:
		await physics_frame
	_check("a character freed of a weight is no longer pinned and stands up again", not player.is_pinned() and player.get_height_share() > 0.99, "load %.0f kg, height %.2f" % [player.get_load(), player.get_height_share()])
	player.reset_to_spawn()
	await _frames(2)
	# Pressing at a slant (a rock's edge on the shoulder): squeezed out sideways, not pinned.
	for i in 20:
		await physics_frame
		player.add_load(Vector3(0.8, -0.6, 0.0) * 800.0, presser, on_head.call())
	_check("a weight pressing at a slant squeezes a character out", not player.is_pinned() and player.velocity.x > 1.0, "load %.0f kg, velocity %s" % [player.get_load(), player.velocity])
	player.reset_to_spawn()
	await _frames(2)
	# Crushed at once, and the weight passes through the body until it respawns.
	var deaths := [0]
	var on_died := func() -> void: deaths[0] += 1
	player.died.connect(on_died)
	var frames := 0
	while not player.is_dead and frames < 40:
		await physics_frame
		player.add_load(Vector3.DOWN * 8000.0, presser, on_head.call())
		frames += 1
	_check("an overwhelming weight presses a character flat in a moment", frames <= 25 and player.get_height_share() < flat_share + 0.01, "%d frames, height %.2f" % [frames, player.get_height_share()])
	_check("an overwhelming weight crushes a character", player.is_dead and player.is_crushed() and deaths[0] == 1 and player.get_collision_exceptions().has(presser), "dead %s, crushed %s" % [player.is_dead, player.is_crushed()])
	player.died.disconnect(on_died)
	player.damaged.disconnect(on_hit)
	player.reset_to_spawn()
	await _frames(5)
	_check("a respawned character collides again with what crushed it", not player.is_crushed() and not player.get_collision_exceptions().has(presser))
	presser.queue_free()


## Real rocks: the platform's weight (25 t) set gently on the dummy crushes it at once and comes to
## rest flat on the ground (not riding on the dummy, not sinking through the ground), and the
## dummy respawns standing on it; a light chunk lying on it does nothing; a big rock held by magic
## and pressed down on it hurts it.
func _test_crushing_rocks() -> void:
	await _teleport(home + Vector3(8.0, 0.0, -8.0), 0.0)
	main.world.reset_arena()
	dummy.reset_to_spawn()
	await _frames(20)
	var post := dummy.global_position
	var slab := Rock.new()
	slab.build(Vector3(4.0, 0.8, 4.0), 4, 25000.0)
	main.world.spawn(slab, slab.kind)
	slab.global_position = post + Vector3.UP * 2.65
	slab.reset_physics_interpolation()
	var crushed_at := -1
	for i in 60:
		await physics_frame
		if crushed_at < 0 and dummy.is_crushed():
			crushed_at = i
	_check("a slab of many tons set on a character crushes it in a moment", crushed_at >= 0 and crushed_at < 45, "crushed after %d frames" % crushed_at)
	await _frames(int(dummy.respawn_delay * Engine.physics_ticks_per_second))
	var slab_height := slab.global_position.y - post.y
	var tilt := slab.global_basis.get_rotation_quaternion().angle_to(Quaternion.IDENTITY)
	_check("the slab comes down through it and rests flat on the ground", slab_height > 0.2 and slab_height < 0.8 and tilt < 0.15 and slab.linear_velocity.length() < 0.3 and Vector2(slab.global_position.x - post.x, slab.global_position.z - post.z).length() < 0.6, "%.2f m above the post, tilted %.2f rad, %.2f m/s" % [slab_height, tilt, slab.linear_velocity.length()])
	await _frames(20)
	_check("the dummy respawns standing on the slab", not dummy.is_dead and dummy.global_position.y > slab.global_position.y and dummy.is_on_floor() and slab.global_position.y - post.y > 0.2, "dummy %.2f m, slab %.2f m above the post" % [dummy.global_position.y - post.y, slab.global_position.y - post.y])
	slab.queue_free()
	# The platform cut free (23 t, 16 m long), set down off-centre: one end lands on the ground,
	# the other on the dummy. The dummy does not hold it up while its health runs out: it is
	# pressed down flat, and the platform comes down with it to the ground.
	main.world.reset_arena()
	dummy.reset_to_spawn()
	await _frames(10)
	var space: PhysicsDirectSpaceState3D = main.world.get_world_3d().direct_space_state
	var from := Vector3(-8.0, 1.0, -19.0)
	var found: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.LEFT * 30.0, PhysicsLayers.WORLD))
	var outcrop := terrain.find_outcrop(found["position"], found["normal"], 60000.0) if not found.is_empty() else null
	if outcrop == null:
		_check("the platform can be cut free to set it on the dummy", false)
	else:
		var platform := Rock.new()
		platform.build_from_piece(terrain.sever(outcrop))
		platform.position = platform.piece.center
		main.world.spawn(platform, platform.kind)
		await _frames(3)
		var bounds := platform.get_world_bounds()
		var thick := bounds.size.y
		platform.global_position += Vector3(post.x - bounds.get_center().x + bounds.size.x * 0.3, post.y + 2.25 - bounds.position.y, post.z - bounds.get_center().z)
		platform.linear_velocity = Vector3.ZERO
		platform.reset_physics_interpolation()
		var first_hurt := -1
		var died_at := -1
		for i in 90:
			await physics_frame
			if first_hurt < 0 and dummy.health < dummy.max_health:
				first_hurt = i
			if died_at < 0 and dummy.is_dead:
				died_at = i
		var over: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(post + Vector3.UP * 6.0, post, PhysicsLayers.OBJECTS))
		var underside: float = (over["position"].y - thick - post.y) if not over.is_empty() else INF
		_check("set off-centre on the dummy, the platform presses it flat (not held up while it dies)", died_at >= 0 and died_at - first_hurt < 40 and dummy.is_crushed(), "hurt at frame %d, dead at %d" % [first_hurt, died_at])
		_check("and comes down to the ground over it", underside < 0.4, "underside %.2f m above the post" % underside)
		platform.queue_free()
	# A light chunk lying on its head.
	main.world.reset_arena()
	dummy.reset_to_spawn()
	await _frames(20)
	var chunk := Rock.new()
	chunk.build(Vector3(0.6, 0.5, 0.6), 4, 100.0)
	main.world.spawn(chunk, chunk.kind)
	chunk.global_position = post + Vector3.UP * 2.5
	var pinned := false
	for i in 120:
		await physics_frame
		pinned = pinned or dummy.is_pinned()
	_check("a light chunk lying on a character doesn't pin or hurt it", not pinned and is_equal_approx(dummy.health, dummy.max_health), "health %.0f" % dummy.health)
	chunk.queue_free()
	# A slab set off-centre on its head tips off it as it would off any post: the character never
	# flings it about (it used to set rocks lying on it spinning, and they broke when they landed).
	main.world.reset_arena()
	dummy.reset_to_spawn()
	await _frames(20)
	var broke := [0]
	var on_effect := func(kind: StringName, _at: Vector3, _details: Dictionary) -> void:
		if kind == &"rock_broke":
			broke[0] += 1
	main.world.effect_requested.connect(on_effect)
	var tipping := Rock.new()
	tipping.build(Vector3(3.0, 0.4, 3.0), 4, 1500.0)
	main.world.spawn(tipping, tipping.kind)
	tipping.global_position = post + Vector3(1.1, 2.35, 0.0)
	tipping.reset_physics_interpolation()
	var top_spin := 0.0
	for i in 150:
		await physics_frame
		top_spin = maxf(top_spin, tipping.angular_velocity.length())
	main.world.effect_requested.disconnect(on_effect)
	_check("a rock tipping off a character isn't set spinning by it, and doesn't break", top_spin < 6.0 and broke[0] == 0, "top spin %.1f rad/s, %d breaks" % [top_spin, broke[0]])
	tipping.queue_free()
	# A 1.5 t rock held by magic and pressed down on it: the hold's push and the rock's weight.
	main.world.reset_arena()
	dummy.reset_to_spawn()
	await _frames(20)
	var held := Rock.new()
	held.build(Vector3(1.4, 0.7, 1.4), 4, 1500.0)
	main.world.spawn(held, held.kind)
	held.global_position = post + Vector3.UP * 3.2
	held.reset_physics_interpolation()
	held.grab(player)
	var data := rock_ability.data
	var force := data.hold_force * pow(1500.0 / data.big_hold_mass, data.big_hold_exponent)
	for i in 150:
		held.set_hold_target(post + Vector3.UP * lerpf(3.2, 0.5, minf(i / 60.0, 1.0)), Vector3.ZERO, force, Vector3.ZERO)
		await physics_frame
	_check("pressing a held rock down on a character hurts it", dummy.health < dummy.max_health - 30.0, "health %.0f" % dummy.health)
	held.release(Vector3.ZERO, 0.0)
	held.queue_free()
	dummy.reset_to_spawn()
	await _frames(5)


## Sends a procedural rock (`size` m, `rock_mass` kg) from `offset` next to the dummy's post with
## `velocity`, weightless unless `falls`, and watches it for `frames`. Returns its speed just before
## it hurt the dummy and 3 frames later, whether it hurt it, how far the dummy was moved,
## the rock's last speed and its height above the post.
func _rock_into_dummy(size: float, rock_mass: float, offset: Vector3, velocity: Vector3, frames: int, falls := false) -> Dictionary:
	main.world.reset_arena()
	dummy.reset_to_spawn()
	await _frames(20)
	var post := dummy.global_position
	var rock := Rock.new()
	rock.build(Vector3.ONE * size, 4, rock_mass)
	main.world.spawn(rock, rock.kind)
	rock.global_position = post + offset
	rock.linear_velocity = velocity
	if not falls:
		rock.gravity_scale = 0.0
	var result := {"before": 0.0, "after": 0.0, "hurt": false}
	var touched := -1
	for i in frames:
		await physics_frame
		var hurt := dummy.health < dummy.max_health
		if touched < 0 and hurt:
			touched = i
		if touched < 0:
			result["before"] = rock.linear_velocity.length()
		elif i == touched + 3:
			result["after"] = rock.linear_velocity.length()
		result["hurt"] = result["hurt"] or hurt
	result["dummy_moved"] = Vector2(dummy.global_position.x - post.x, dummy.global_position.z - post.z).length()
	result["final_speed"] = rock.linear_velocity.length()
	result["rock_height"] = rock.global_position.y - post.y
	rock.queue_free()
	dummy.reset_to_spawn()
	return result


## Spawns a procedural rock of `size` m and `rock_mass` kg on the ground at `spot` and waits until
## it lies still.
func _rest_rock(spot: Vector3, size: float, rock_mass: float, seed_value: int = 4) -> Rock:
	var rock := Rock.new()
	rock.build(Vector3.ONE * size, seed_value, rock_mass)
	main.world.spawn(rock, rock.kind)
	rock.global_position = spot + Vector3.UP * (size * 0.5 + 0.05)
	for i in 120:
		await physics_frame
		if rock.sleeping:
			break
	return rock


## Drops a procedural rock of `size` m and `rock_mass` kg from `height` m above `spot` and returns
## its first knock (empty if none) once it has landed.
func _drop_rock(spot: Vector3, size: float, rock_mass: float, height: float, knocks: Array[Dictionary]) -> Dictionary:
	knocks.clear()
	var rock := Rock.new()
	rock.build(Vector3.ONE * size, 4, rock_mass)
	main.world.spawn(rock, rock.kind)
	rock.global_position = spot + Vector3.UP * (height + size)
	for i in 90:
		await physics_frame
		if not knocks.is_empty():
			await _frames(2)
			break
	return knocks[0] if not knocks.is_empty() else {}


## Rocks break and dent under blows (Breakage). The same blow for their weight snaps a long rock in
## two across its length and only dents a compact one; a harder one shatters it into pieces that
## hold all its matter; soil breaks under a blow stone stands; cracks from earlier blows add up; a
## rock held when it breaks leaves its biggest piece held; a boulder dropped on a rock lying on the
## ground crushes it; and the work is spread over frames.
func _test_rock_breaking() -> void:
	var breakage: Breakage = main.world.breakage
	main.world.reset_arena()
	await _frames(5)
	var spot := home + Vector3(1.5, 1.8, -6.0)
	var bar := _block_rock(Vector3(1.2, 0.22, 0.22), TerrainMaterials.STONE, spot)
	var block := _block_rock(Vector3(0.42, 0.4, 0.4), TerrainMaterials.STONE, spot + Vector3(0.0, 0.0, -3.0))
	await _frames(2)
	var bar_mass := bar.mass
	var bar_at := bar.global_position
	# Per kilogram: well below what breaks the block, far more than a long rock takes across.
	var blow := 0.6 * breakage.strength_of(block)
	var bar_outcome := breakage.strike(bar, Impact.create(blow * bar.mass, bar_at + Vector3.UP * 0.22, Vector3.DOWN))
	var block_outcome := breakage.strike(block, Impact.create(blow * block.mass, block.global_position + Vector3.UP * 0.4, Vector3.DOWN))
	await _until_broken(breakage)
	var halves := _pieces_near(bar_at, 2.0)
	var halves_mass := 0.0
	for half in halves:
		halves_mass += half.mass
	var apart := absf(halves[0].global_position.x - halves[1].global_position.x) if halves.size() == 2 else 0.0
	_check("a long rock struck across its length snaps in two", bar_outcome == Breakage.Outcome.SPLIT and halves.size() == 2 and absf(halves_mass - bar_mass) < bar_mass * 0.001 and apart > 0.8, "outcome %d, %d pieces of %.2f kg (was %.2f kg), %.2f m apart along it" % [bar_outcome, halves.size(), halves_mass, bar_mass, apart])
	var block_whole := is_instance_valid(block) and not block.is_queued_for_deletion()
	_check("a compact rock of the same stone struck alike only dents and cracks", block_outcome == Breakage.Outcome.DENT and block_whole and block.wear > 0.0, "outcome %d, whole %s" % [block_outcome, block_whole])
	await _shot("19_rock_split.png")
	# A much harder blow shatters the block.
	var block_mass := block.mass
	var block_at := block.global_position
	breakage.longest_step_ms = 0.0
	var shatter := breakage.strike(block, Impact.create(2.5 * breakage.strength_of(block) * block.mass, block_at + Vector3.UP * 0.4, Vector3.DOWN))
	var frames := await _until_broken(breakage)
	var shards := _pieces_near(block_at, 1.5)
	var shards_mass := 0.0
	for shard in shards:
		shards_mass += shard.mass
	_check("a much harder blow shatters it into pieces that hold all its matter", shatter == Breakage.Outcome.SHATTER and shards.size() >= 4 and absf(shards_mass - block_mass) < block_mass * 0.001, "outcome %d, %d pieces of %.2f kg (was %.2f kg)" % [shatter, shards.size(), shards_mass, block_mass])
	_check("breaking is spread over frames, never one long one", frames <= 30 and breakage.longest_step_ms < 20.0, "%d frames, longest step %.1f ms" % [frames, breakage.longest_step_ms])
	await _frames(3)
	await _shot("20_rock_shattered.png")
	if shots_dir != "":
		await _frames(60)
		await _shot("20b_pieces_landed.png")
	var shard := shards[0] if not shards.is_empty() else null
	_check("its pieces are rocks that can be grabbed and settle into the ground", shard != null and shard.can_be_grabbed_by(player) and shard.piece != null and shard.kind == &"fragment")

	# Soil breaks under a blow that stone stands, and cracks add up.
	main.world.reset_arena()
	await _frames(5)
	var clod := _block_rock(Vector3(0.4, 0.4, 0.4), TerrainMaterials.SOIL, spot)
	var stone := _block_rock(Vector3(0.4, 0.4, 0.4), TerrainMaterials.STONE, spot + Vector3(0.0, 0.0, -3.0))
	await _frames(2)
	var per_kg := 130.0
	var soil_outcome := breakage.strike(clod, Impact.create(per_kg * clod.mass, clod.global_position + Vector3.UP * 0.4, Vector3.DOWN))
	var stone_outcome := breakage.strike(stone, Impact.create(per_kg * stone.mass, stone.global_position + Vector3.UP * 0.4, Vector3.DOWN))
	_check("soil breaks under a blow stone stands", soil_outcome >= Breakage.Outcome.SPLIT and stone_outcome < Breakage.Outcome.SPLIT, "soil %d, stone %d" % [soil_outcome, stone_outcome])
	var hits := 1
	while is_instance_valid(stone) and not stone.is_breaking() and hits < 6:
		await _until_broken(breakage)
		breakage.strike(stone, Impact.create(per_kg * stone.mass, stone.global_position + Vector3.UP * 0.4, Vector3.DOWN))
		hits += 1
	_check("blows that each leave a rock whole break it in the end", hits <= 4 and is_instance_valid(stone) and stone.is_breaking(), "broke on blow %d" % hits)
	await _until_broken(breakage)

	# A rock held when it breaks: the caster holds its biggest piece.
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(2.0, 0.0, -5.0), rock_ability.data.max_chunk_size)
	var held := rock_ability.rock
	held.flaw = 1.0
	breakage.strike(held, Impact.create(1.6 * breakage.strength_of(held) * held.mass, held.global_position + Vector3.UP * 0.3, Vector3.DOWN))
	await _until_broken(breakage)
	await _frames(3)
	var kept := rock_ability.rock
	var biggest := 0.0
	for piece in _pieces_near(held.global_position if is_instance_valid(held) else kept.global_position, 3.0):
		biggest = maxf(biggest, piece.mass)
	_check("a rock held when it breaks leaves its biggest piece held", is_instance_valid(kept) and kept != held and kept.kind == &"fragment" and kept.holder == player and rock_ability.state == RockManipulationAbility.State.HOLDING and is_equal_approx(kept.mass, biggest), "held %s, kind %s, state %d" % [kept, kept.kind if is_instance_valid(kept) else &"", rock_ability.state])
	await _press(&"ability_secondary")

	# Smashing one rock on another for real: a boulder dropped on a clod lying on the ground.
	main.world.reset_arena()
	await _frames(5)
	var broke: Array[Dictionary] = []
	var listener := func(kind: StringName, _at: Vector3, details: Dictionary) -> void:
		if kind == &"rock_broke":
			broke.append(details)
	main.world.effect_requested.connect(listener)
	var ground := home + Vector3(-3.0, 0.0, 4.0)
	ground.y = terrain.get_surface_height(ground.x, ground.z)
	var lying := _block_rock(Vector3(0.4, 0.35, 0.4), TerrainMaterials.SOIL, ground + Vector3.UP * 0.4, true)
	for i in 60:
		await physics_frame
		if lying.sleeping:
			break
	var lying_mass := lying.mass
	var boulder := Rock.new()
	boulder.build(Vector3.ONE * 1.5, 4, 3000.0)
	main.world.spawn(boulder, boulder.kind)
	boulder.global_position = lying.global_position + Vector3.UP * 3.5
	await _frames(90)
	var crushed := broke.filter(func(details: Dictionary) -> bool: return absf(float(details["mass"]) - lying_mass) < 0.5)
	_check("a boulder dropped on a rock lying on the ground crushes it", not crushed.is_empty() and crushed[0]["mode"] == &"shatter", "breaks %s" % [broke])
	main.world.effect_requested.disconnect(listener)


## A heavy rock landing on soil leaves a crater with a rim, and the ground keeps all its matter;
## landing on stone, the same rock leaves a far smaller dent. A blast breaks the rocks around it
## and craters the ground under it.
func _test_craters() -> void:
	var breakage: Breakage = main.world.breakage
	main.world.reset_arena()
	await _frames(5)
	var spot := home + Vector3(4.0, 0.0, 2.0)
	spot.y = terrain.get_surface_height(spot.x, spot.z)
	var box := AABB(spot - Vector3(3.0, 2.0, 3.0), Vector3(6.0, 4.0, 6.0))
	var before := terrain.measure_volume(box)
	var soil_dent := await _drop_heavy(spot)
	var after := terrain.measure_volume(box)
	_check("a heavy rock landing on soil leaves a crater with a rim", soil_dent["depth"] > 0.15 and soil_dent["rim"] > 0.01, "crater %.2f m deep, rim %.3f m high" % [soil_dent["depth"], soil_dent["rim"]])
	_check("the crater keeps the ground's matter (pushed into its rim)", absf(after - before) < 0.01, "ground in the box %.4f m³ -> %.4f m³" % [before, after])
	if shots_dir != "":
		await _teleport(spot + Vector3(-2.5, 0.0, 3.5), 0.0)
		await _aim_at(spot + Vector3(1.5, 0.0, -1.0))
		await _frames(60)
		await _shot("21_crater.png")
	var platform := Vector3(-17.0, 0.0, -15.0)
	platform.y = terrain.get_surface_height(platform.x, platform.z)
	var stone_dent := await _drop_heavy(platform)
	_check("on stone the same rock leaves a far smaller dent", stone_dent["depth"] < soil_dent["depth"] * 0.5, "soil %.2f m, stone %.2f m" % [soil_dent["depth"], stone_dent["depth"]])
	# A blast among two rocks lying on soil.
	main.world.reset_arena()
	await _frames(5)
	var center := spot + Vector3.UP * 0.6
	var near: Array[Rock] = [
		_block_rock(Vector3(0.4, 0.4, 0.4), TerrainMaterials.SOIL, center + Vector3(1.1, 0.0, 0.0)),
		_block_rock(Vector3(0.4, 0.4, 0.4), TerrainMaterials.STONE, center + Vector3(-0.9, 0.0, 0.6)),
	]
	await _frames(2)
	breakage.blast(center, 800000.0, 5.0)
	await _until_broken(breakage)
	# Untyped: the rocks that broke are freed.
	var still_whole := near.filter(func(rock: Variant) -> bool: return is_instance_valid(rock) and not (rock as Node).is_queued_for_deletion())
	var blasted := spot.y - terrain.get_surface_height(spot.x, spot.z)
	_check("a blast breaks the rocks around it and craters the ground", still_whole.is_empty() and blasted > 0.08, "%d rocks left whole, ground %.2f m lower" % [still_whole.size(), blasted])


## What stands out of the ground snaps under a hard enough blow, where it was struck: a column
## struck from the side halfway up loses its top, which falls as a rock pushed by the blow, while a
## weaker blow leaves it standing.
func _test_snapping() -> void:
	var breakage: Breakage = main.world.breakage
	main.world.reset_arena()
	await _frames(5)
	var column := Vector3(21.0, 0.0, 11.0)
	var side := Vector3(column.x - 0.95, 3.0, column.z)
	var weak := breakage.strike_ground(Impact.create(20000.0, side, Vector3.RIGHT))
	await _until_broken(breakage)
	_check("a weak blow leaves a column standing", weak < Breakage.Outcome.SPLIT and terrain.is_solid(column + Vector3.UP * 5.0), "outcome %d" % weak)
	var rocks_before: int = main.world.count_objects(&"rock")
	var strong := breakage.strike_ground(Impact.create(150000.0, side, Vector3.RIGHT))
	await _until_broken(breakage)
	await _frames(10)
	var top: Rock = null
	for child in main.world.spawned.get_children():
		if child is Rock and (child as Rock).mass > 300.0:
			top = child
	var standing := terrain.is_solid(column + Vector3.UP * 1.5)
	_check("a hard blow from the side snaps a column where it was struck", strong >= Breakage.Outcome.SPLIT and not terrain.is_solid(column + Vector3.UP * 5.0) and standing and top != null and main.world.count_objects(&"rock") == rocks_before + 1, "outcome %d, base standing %s, top %s" % [strong, standing, "%.0f kg" % top.mass if top != null else "none"])
	_check("the part it snapped off is pushed by the blow", top != null and top.linear_velocity.x > 0.3, "velocity %s" % (top.linear_velocity if top != null else Vector3.ZERO))
	if shots_dir != "":
		await _teleport(column + Vector3(-6.0, 0.0, 6.0), -PI * 0.25)
		await _aim_at(column + Vector3.UP * 2.0)
		await _frames(40)
		await _shot("22_column_snapped.png")


## Drops a 4 t stone from 3 m onto `spot` (on the ground), takes it away once it has landed and
## returns the dent it left: how deep under where the ground was ("depth") and the highest the
## ground stands around it ("rim"), both in metres.
func _drop_heavy(spot: Vector3) -> Dictionary:
	var heavy := Rock.new()
	heavy.build(Vector3.ONE * 1.6, 4, 4000.0)
	heavy.flaw = 1.0
	main.world.spawn(heavy, heavy.kind)
	heavy.global_position = spot + Vector3.UP * 4.6
	await _frames(90)
	var landed := heavy.global_position
	heavy.queue_free()
	await _until_broken(main.world.breakage)
	await _frames(3)
	var rim := -INF
	for k in 16:
		var around := Vector2.from_angle(TAU * k / 16.0) * 1.5
		rim = maxf(rim, terrain.get_surface_height(landed.x + around.x, landed.z + around.y) - spot.y)
	return {"depth": spot.y - terrain.get_surface_height(landed.x, landed.z), "rim": rim}


## A stone of `material` shaped like a box of half size `half` (m) centred on `at`, made as real
## matter (a TerrainPiece sampled every 0.1 m), with no hidden flaws; weightless unless `falls`.
func _block_rock(half: Vector3, material: int, at: Vector3, falls := false) -> Rock:
	var shape := func(p: Vector3) -> float:
		var q := (p - at).abs() - half
		return -(Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0))
	var piece := TerrainPiece.from_shape(shape, AABB(at - half, half * 2.0), 0.1, material)
	var rock := Rock.new()
	rock.build_from_piece(piece)
	rock.position = piece.center
	rock.flaw = 1.0
	main.world.spawn(rock, rock.kind)
	if not falls:
		rock.gravity_scale = 0.0
	rock.reset_physics_interpolation()
	return rock


## Waits until Breakage has done all its queued work (at most 60 frames); returns the frames waited.
## The stone cistern cut free whole with its water (World.lift_water_with()), as earth magic cuts
## it: a rock where it stood, or null if it couldn't be cut free.
func _cut_cistern_free() -> Rock:
	var half := Arena.CISTERN_HALF
	var wall_top := Vector3(Arena.CISTERN_CENTER.x - half + Arena.CISTERN_WALL * 0.5, Arena.CISTERN_TOP, Arena.CISTERN_CENTER.y)
	var outcrop := terrain.find_outcrop(wall_top, Vector3.UP)
	var piece := terrain.sever(outcrop) if outcrop != null else null
	if piece == null:
		return null
	var tank := Rock.new()
	tank.build_from_piece(piece)
	tank.position = piece.center
	main.world.spawn(tank, tank.kind)
	tank.reset_physics_interpolation()
	main.world.lift_water_with(tank)
	return tank


## Waits until the water held in `pocket` is asleep, at most `limit` physics frames. Returns how
## many it waited.
func _until_still(pocket: WaterPocket, limit: int) -> int:
	var waited := 0
	while not pocket.is_still() and waited < limit:
		await physics_frame
		waited += 1
	return waited


func _until_broken(breakage: Breakage) -> int:
	var waited := 0
	while breakage.is_busy() and waited < 60:
		await physics_frame
		waited += 1
	return waited


## The fresh pieces of broken rock within `reach` m of `at`.
func _pieces_near(at: Vector3, reach: float) -> Array[Rock]:
	var found: Array[Rock] = []
	for child in main.world.spawned.get_children():
		var rock := child as Rock
		if rock != null and rock.kind == &"fragment" and not rock.is_queued_for_deletion() and rock.global_position.distance_to(at) < reach:
			found.append(rock)
	return found


func _test_limits_and_reset() -> void:
	for i in 26:
		var extra := Rock.new()
		extra.build(Vector3.ONE * 0.5, i)
		main.world.spawn(extra, extra.kind)
		extra.global_position = Vector3(-4.0 + i * 0.8, 3.0, 27.0)
	await _frames(5)
	_check("the number of rocks stays within its limit", main.world.count_objects(&"rock") <= World.OBJECT_LIMITS[&"rock"], "%d rocks" % main.world.count_objects(&"rock"))
	dummy.health = 30.0
	await _tap(&"reset_arena")
	await _frames(3)
	_check("reset removes the rocks", main.world.count_objects(&"rock") == 0 and main.world.get_spawned_count() == 0)
	_check("reset restores the terrain (holes filled, the column standing again)", absf(terrain.get_surface_height(DIG_SPOT.x, DIG_SPOT.z)) < 0.02 and terrain.is_solid(Vector3(21.0, 5.0, 11.0)) and terrain.is_solid(Vector3(21.0, 0.6, 11.0)), "surface at the dig spot %.2f m" % terrain.get_surface_height(DIG_SPOT.x, DIG_SPOT.z))
	_check("reset restores the dummy", is_equal_approx(dummy.health, dummy.max_health) and dummy.global_position.distance_to(dummy.spawn_position) < 0.1)


func _test_hud_and_pause() -> void:
	var help_before := hud.is_help_visible()
	await _tap(&"toggle_help")
	await _tap(&"toggle_debug")
	await _frames(5)
	_check("help panel toggles", hud.is_help_visible() != help_before)
	_check("debug info toggles", hud.is_debug_visible())
	_check("the debug info shows the water and what it costs", hud._debug_label.text.contains("Water:"), hud._debug_label.text.get_slice("Water", 1).get_slice("
", 0))
	await _shot("08_help_and_debug.png")
	await _tap(&"pause")
	_check("Esc pauses the game", paused and not main.is_playing())


#region Water

## The pond, the cistern and the rock pool hold water at their levels, and water at rest costs
## nothing: no tile of it is simulated.
func _test_water_at_rest() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	water_volume_at_start = water.measure_volume()
	var pond := water.level_at(_pond_point(0.0))
	var tank := water.level_at(_cistern_point())
	var pool := water.level_at(Vector3(Arena.POOL_CENTER.x, 0.0, Arena.POOL_CENTER.y))
	_check("the pond, the cistern and the rock pool hold water at their levels", absf(pond - Arena.POND_LEVEL) < 0.005 and absf(tank - Arena.CISTERN_LEVEL) < 0.005 and absf(pool - Arena.POOL_LEVEL) < 0.005 and water.depth_at(_pond_point(0.0)) > 1.4, "pond %.3f, cistern %.3f, pool %.3f m" % [pond, tank, pool])
	var channel := _channel_at(0.4)
	_check("the channel from the cistern to the pond starts dry", water.depth_at(channel) == 0.0 and terrain.get_surface_height(channel.x, channel.z) < -0.2, "depth %.3f m" % water.depth_at(channel))
	_check("still water costs nothing: no tile of it is simulated", water.awake_tile_count() == 0, "%d tiles" % water.awake_tile_count())
	var axis := Vector2.RIGHT.rotated(Arena.POND_YAW)
	await _teleport(_pond_point(9.0), atan2(axis.x, axis.y))
	await _shot("25_pond.png")


## Digging a trench out from the pond's shore, the water pours into it and the pond goes down by
## as much: not a drop is lost or made.
func _test_water_digging() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var total := water.measure_volume()
	var axis := Vector2.RIGHT.rotated(Arena.POND_YAW)
	var shore := _shore_along(axis)
	var far := Vector3.ZERO
	for k in 3:
		var spot := shore + axis * (-0.2 + 0.8 * k)
		var top := terrain.get_surface_height(spot.x, spot.y)
		terrain.extract(TerrainCarve.block(Vector3(spot.x, top, spot.y), Vector3.UP, Vector3(axis.x, 0.0, axis.y), 1.0, k), 0.25)
		far = Vector3(spot.x, 0.0, spot.y)
	var dry_before := water.depth_at(far)
	await _frames(240)
	var filled := water.depth_at(far)
	_check("dig a trench from the pond's shore: the water pours into it", dry_before == 0.0 and filled > 0.3, "far end %.3f -> %.3f m deep" % [dry_before, filled])
	_check("the pond goes down by as much: no water is lost or made", water.level_at(_pond_point(0.0)) < Arena.POND_LEVEL - 0.005 and absf(water.measure_volume() - total) < 1e-6, "pond level %.3f m, volume %.6f -> %.6f m³" % [water.level_at(_pond_point(0.0)), total, water.measure_volume()])
	await _teleport(Vector3(far.x + axis.x * 3.0, 0.0, far.z + axis.y * 3.0), atan2(axis.x, axis.y))
	await _shot("26_trench_from_the_pond.png")


## Pulling the plug out of the cistern's wall (a hole half-way up, the top of the wall still over
## it), the water pours out through the hole, down the channel and into the pond.
func _test_water_cistern() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var total := water.measure_volume()
	var pond_box := AABB(Vector3(Arena.POND_CENTER.x - 6.5, -3.0, Arena.POND_CENTER.y - 4.5), Vector3(13.0, 6.0, 9.5))
	var pond_volume := water.volume_in(pond_box)
	var face := Vector3(Arena.CISTERN_CENTER.x, 0.55, Arena.CISTERN_CENTER.y + Arena.CISTERN_HALF)
	terrain.extract(TerrainCarve.block(face, Vector3.BACK, Vector3.BACK, 0.82, 1), 0.25)
	var bridged := terrain.is_solid(Vector3(face.x, Arena.CISTERN_TOP - 0.15, face.z - Arena.CISTERN_WALL * 0.5))
	var cost := _StepCost.new()
	for i in 480:
		await physics_frame
		cost.add(water)
		if i == 50:
			await _teleport(Vector3(-26.0, 0.0, 17.4), deg_to_rad(10.0))
			await _shot("28_cistern_pouring.png")
	var tank := water.level_at(_cistern_point())
	_check("the plug pulled out (a hole under the top of the wall), the cistern pours out", bridged and tank < 0.7, "top of the wall over the hole %s, cistern level %.3f m" % [bridged, tank])
	var arrived := water.volume_in(pond_box) - pond_volume
	_check("the water runs down the channel into the pond", arrived > 0.8, "%.2f m³ arrived" % arrived)
	_check("all the water is still there", absf(water.measure_volume() - total) < 1e-6, "%.6f -> %.6f m³" % [total, water.measure_volume()])
	_check("a flood costs little: under 6 ms per frame on average", cost.average() < 6.0, cost.describe())


## After the plug is pulled out, the cistern drains down to its hole and the trickle out of it runs
## on into the pond, then every tile of the water falls asleep: a flood ends up costing nothing.
## The water alone is fast-forwarded (minutes of it in seconds).
func _test_water_flood_sleeps() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var total := water.measure_volume()
	var face := Vector3(Arena.CISTERN_CENTER.x, 0.55, Arena.CISTERN_CENTER.y + Arena.CISTERN_HALF)
	terrain.extract(TerrainCarve.block(face, Vector3.BACK, Vector3.BACK, 0.82, 1), 0.25)
	await _frames(240) # The torn-out chunk lands.
	water.set_physics_process(false)
	var tick := 240
	var tank := water.level_at(_cistern_point())
	var mark := tank
	var drained_at := 0.0 # When the cistern last went down by more than 0.2 mm in 10 s.
	var asleep_at := -1.0 # Since when no tile has been awake.
	var most_tiles := 0
	while tick < 60 * 420:
		for n in 60:
			tick += 1
			water._physics_process(1.0 / 60.0)
			most_tiles = maxi(most_tiles, water.awake_tile_count())
		tank = water.level_at(_cistern_point())
		if tick % 600 == 0:
			if mark - tank > 0.0002:
				drained_at = tick / 60.0
			mark = tank
		if water.awake_tile_count() > 0:
			asleep_at = -1.0
		elif asleep_at < 0.0:
			asleep_at = tick / 60.0
		if asleep_at >= 0.0 and tick / 60.0 - asleep_at >= 30.0:
			break
		await process_frame
	water.set_physics_process(true)
	var detail := "up to %d tiles awake; the cistern drained down to %.3f m until %.0f s, all asleep from %.0f s" % [most_tiles, tank, drained_at, asleep_at]
	_check("the cistern drains down to its hole: the trickle out of it isn't stopped early", tank < 0.28, detail)
	_check("once the cistern stops draining, every tile of the flood falls asleep within a minute and a half, and stays asleep", asleep_at >= 0.0 and asleep_at - drained_at < 90.0, detail)
	_check("all the water is still there after the flood", absf(water.measure_volume() - total) < 1e-6, "%.6f -> %.6f m³" % [total, water.measure_volume()])


## Water pours off a ledge at the weir rate (WaterField.FALL_HEIGHT): with the plug pulled out, the
## water in the hole keeps its depth right up to the edge above the ditch, half a metre down, instead
## of being sucked down into a steep slope, and the flow over the edge depends only on that depth.
## The water alone is fast-forwarded.
func _test_water_falls() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var total := water.measure_volume()
	var face := Vector3(Arena.CISTERN_CENTER.x, 0.55, Arena.CISTERN_CENTER.y + Arena.CISTERN_HALF)
	terrain.extract(TerrainCarve.block(face, Vector3.BACK, Vector3.BACK, 0.82, 1), 0.25)
	await _frames(2)
	# The edge: along the middle of the hole, the link from the hole (an enclosed space in the wall)
	# out to the ditch beyond, whose sill stands more than FALL_HEIGHT over the ditch's floor.
	var lip := -1
	for l in water.link_a.size():
		var hole := water.link_a[l]
		var ditch := water.link_b[l]
		if water.link_axis[l] == 2 and hole >= water.size.x * water.size.y and ditch < water.size.x * water.size.y and water.link_low[l] - water.ground[ditch] > WaterField.FALL_HEIGHT and absf(water.cell_position(hole).x - Arena.CISTERN_CENTER.x) < water.cell_size * 0.6:
			lip = l
	_check("the hole in the cistern's wall ends at a ledge over the ditch", lip >= 0, "")
	if lip < 0:
		return
	var hole := water.link_a[lip]
	var ditch := water.link_b[lip]
	var sill := water.link_low[lip]
	water.set_physics_process(false)
	var deep := 0.0
	var steps := 0
	while steps < 60 * 8:
		deep = minf(water.ground[hole] + water.depth[hole], water.ceiling[hole]) - sill
		water.step(1.0 / 60.0) # One step of the field, as when it runs fast.
		steps += 1
		if steps % 60 == 0:
			await process_frame
	water.set_physics_process(true)
	var below := water.ground[ditch] + water.depth[ditch]
	var expected := water.fall_rate(deep) # From the depth the step started with.
	var detail := "after 8 s: %.3f m deep over the sill (at %.3f m, water below at %.3f m), %.4f m³/s over it (weir rate %.4f)" % [deep, sill, below, water.link_flow[lip], expected]
	_check("the water in the hole stays deep right up to the edge, and falls off it", deep > 0.08 and below < sill, detail)
	_check("it pours over the edge at the weir rate", absf(water.link_flow[lip] - expected) < 0.01 * expected, detail)
	_check("all the water is still there", absf(water.measure_volume() - total) < 1e-6, "%.6f -> %.6f m³" % [total, water.measure_volume()])


## Water at several heights in one place. A tunnel dug under the pond (2 m tall, its roof half a
## metre under the deepest of the pond's bed, out east beyond the bank, with a shaft up to the floor
## at its end) is an enclosed space under the pond's water: it stays dry, nothing in it is in the
## pond, and water poured into it lies in it, level, with the pond still over it. Breaking through the
## pond's bed into it, the pond drains in, the tunnel fills, and the water rises up the shaft to the
## pond's level (the full tunnel is under pressure). Not a drop is lost or made, and the water comes
## to rest. The water alone is fast-forwarded.
func _test_water_tunnel() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var water: WaterField = world.water
	var surface: WaterSurface = world.arena.get_node("WaterSurface")
	var total := water.measure_volume()
	var z := Arena.POND_CENTER.y
	const FLOOR := -4.4
	const ROOF := -2.4
	_dig_box(Vector3(-14.5, (FLOOR + ROOF) * 0.5, z), Vector3(5.5, (ROOF - FLOOR) * 0.5, 0.6))
	_dig_box(Vector3(-9.6, (FLOOR + 1.0) * 0.5, z), Vector3(0.6, (1.0 - FLOOR) * 0.5, 0.6))
	# (Digging lowers the bed over the tunnel by a few millimetres: the pond evens out.)
	water.set_physics_process(false)
	await _fast_forward(water, 10.0)
	var under := Vector3(-16.0, FLOOR + 0.5, z) # In the tunnel, under the pond.
	var far := Vector3(-11.0, FLOOR + 0.5, z) # In the tunnel, beyond the pond's bank.
	var pond := Vector3(-16.0, 0.0, z)
	var shaft := Vector3(-9.6, 0.0, z)
	var spaces := water.enclosed_cells(water.cell_of(under))
	var pond_level := water.level_at(pond)
	_check("a tunnel dug under the pond is an enclosed space under the pond's water, and stays dry", spaces.size() == 1 and water.depth_at(pond) > 1.0 and water.level_at(under) == -INF and absf(pond_level - Arena.POND_LEVEL) < 0.003 and absf(water.measure_volume() - total) < 1e-6, "%d spaces under the pond, pond %.3f m deep at %.4f m, tunnel %s" % [spaces.size(), water.depth_at(pond), pond_level, water.level_at(under)])
	_check("nothing in the tunnel is in the pond's water", water.level_around(under, 0.6) == -INF and not water.is_underwater(under + Vector3.UP * 1.3), "around %s, under the roof %s" % [water.level_around(under, 0.6), water.level_at(under + Vector3.UP * 1.3)])
	# Water poured into the tunnel lies in it, under the pond.
	water.add(Vector3(-14.0, FLOOR + 0.02, z), 2.0, 0.5)
	await _fast_forward(water, 20.0)
	var in_tunnel := water.level_at(under)
	var level_off := absf(water.level_at(far) - in_tunnel)
	var detail := "tunnel water at %.3f m (%.3f m beyond the bank), pond at %.4f m, volume %.6f -> %.6f m³" % [in_tunnel, water.level_at(far), water.level_at(pond), total, water.measure_volume()]
	_check("water poured into the tunnel lies in it, level, under the pond", in_tunnel > FLOOR + 0.08 and in_tunnel < FLOOR + 0.3 and level_off < 0.01, detail)
	_check("the pond over it stays as it was, and no water is lost or made", absf(water.level_at(pond) - pond_level) < 0.0005 and absf(water.measure_volume() - total - 2.0) < 1e-6, detail)
	var deck := surface.deck_surface(1) if water.deck_count() > 1 else null
	var t := (water.cell_of(under) / water.size.x - 1) / WaterField.TILE * water.tiles.x + (water.cell_of(under) % water.size.x - 1) / WaterField.TILE
	_check("the tunnel's water is drawn by a surface of its own, under the pond's", deck != null and deck._wet[t] == 1 and surface._wet[t] == 1, "%d decks" % water.deck_count())
	water.set_physics_process(true)
	await _shot_from("33_water_in_a_tunnel.png", Vector3(-9.4, FLOOR + 1.6, z + 0.3), Vector3(-16.0, FLOOR + 0.2, z))
	# Through the pond's bed into the tunnel.
	water.set_physics_process(false)
	_dig_box(Vector3(-17.0, ROOF - 0.1, z), Vector3(0.6, 0.6, 0.6))
	var cost := _StepCost.new()
	var settled := await _fast_forward(water, 150.0, cost)
	var head := water.head_of(water.cell_at(under))
	detail = "tunnel head %.3f m (roof %.2f), pond at %.3f m, shaft at %.3f m, asleep after %.0f s, volume %.6f -> %.6f m³" % [head, ROOF, water.level_at(pond), water.level_at(shaft), settled, total + 2.0, water.measure_volume()]
	_check("broken into from the pond, the tunnel fills up, under pressure", water.level_at(under) >= ROOF - 0.05 and head > ROOF + 0.5, detail)
	_check("the water rises up the shaft at its far end to the pond's level", water.level_at(pond) < Arena.POND_LEVEL - 0.1 and absf(water.level_at(shaft) - water.level_at(pond)) < 0.03, detail)
	_check("all the water is still there, and it comes to rest", absf(water.measure_volume() - total - 2.0) < 1e-6 and settled > 0.0, detail)
	_check("flooding the tunnel costs little: under 6 ms per frame on average", cost.average() < 6.0, cost.describe())
	water.set_physics_process(true)
	await _shot_from("34_shaft_filled_to_the_pond_level.png", Vector3(-6.8, 2.2, z + 1.5), Vector3(-10.0, -0.8, z))


## Runs the water alone (its physics processing must be off) for up to `seconds` of game time, a
## second of it per rendered frame, adding the steps to `cost` if given. Returns when it fell
## asleep (s), or -1 if it never did.
func _fast_forward(water: WaterField, seconds: float, cost: _StepCost = null) -> float:
	var tick := 0
	while tick < roundi(seconds * 60.0):
		for n in 60:
			tick += 1
			water._physics_process(1.0 / 60.0)
			if cost != null:
				cost.add(water)
		if water.awake_tile_count() == 0:
			return tick / 60.0
		await process_frame
	return -1.0


## Water poured onto flat dry ground stops as a puddle about a centimetre deep; as much again poured
## in the middle pushes its edge out, so that it covers about twice the ground, rather than heaping
## up. Each time it comes to rest within seconds, its tiles sleep, and it doesn't creep on after.
func _test_water_puddles() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var total := water.measure_volume()
	var at := Vector3(-24.0, 0.0, -24.0) # Flat, dry ground in the north-west corner.
	var cells := water._columns_within(at, 6.0)
	var low := INF
	var high := -INF
	var dry := true
	for c in water._columns_within(at, 4.0):
		low = minf(low, water.ground[c])
		high = maxf(high, water.ground[c])
		dry = dry and water.depth[c] == 0.0
	_check("the puddle's ground is flat and dry", high - low < 0.005 and dry, "ground from %.3f to %.3f m" % [low, high])
	var areas: Array[float] = []
	var depths: Array[float] = []
	var rest_times: Array[float] = []
	for pour in 2:
		water.add(at + Vector3.UP * 0.05, 0.15, 0.25 * Liquids.LANDING_SPREAD)
		var rested := -1.0
		for i in 60 * 20:
			await physics_frame
			if i > 30 and water.awake_tile_count() == 0:
				rested = i / 60.0
				break
		var wet := 0
		var volume := 0.0
		for c in cells:
			if water.depth[c] > WaterField.WET:
				wet += 1
				volume += water.depth[c] * water._area
		areas.append(wet * water._area)
		depths.append(volume / maxf(wet * water._area, 1e-6))
		rest_times.append(rested)
	await _frames(180)
	var wet_after := 0
	for c in cells:
		if water.depth[c] > WaterField.WET:
			wet_after += 1
	var detail := "wet %.1f then %.1f m², %.1f then %.1f mm deep on average, at rest after %.1f and %.1f s" % [areas[0], areas[1], depths[0] * 1000.0, depths[1] * 1000.0, rest_times[0], rest_times[1]]
	_check("spilt water stops as a puddle about a centimetre deep, and its tiles sleep within seconds", rest_times[0] > 0.0 and rest_times[0] < 12.0 and depths[0] > 0.006 and depths[0] < 0.018, detail)
	_check("as much again poured into it pushes its edge out: about twice the area, about as deep", rest_times[1] > 0.0 and rest_times[1] < 12.0 and areas[1] > areas[0] * 1.7 and areas[1] < areas[0] * 2.4 and depths[1] < depths[0] * 1.3, detail)
	_check("at rest, the puddle doesn't creep on", wet_after * water._area == areas[1] and water.awake_tile_count() == 0, "%.1f -> %.1f m²" % [areas[1], wet_after * water._area])
	_check("no water is lost or made in the puddle", absf(water.measure_volume() - total - 0.3) < 1e-6, "%.6f -> %.6f m³" % [total, water.measure_volume()])


## The surface draws what the field holds: each redrawn tile's layer has its columns' floor, depth
## and flows. Water landing in the pond rings, on dry ground it doesn't, and once the water sleeps
## nothing is left to copy between the two drawings.
func _test_water_surface() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var water: WaterField = world.water
	var surface: WaterSurface = world.arena.get_node("WaterSurface")
	var spot := _pond_point(1.0)
	var rings_before := _rings_near(surface, spot)
	# Compares each redrawn tile's layer with the field, just after the surface has drawn it.
	var worst := [0.0, 0]
	var compare := func(tile_list: PackedInt32Array) -> void:
		for t in tile_list:
			var texels: PackedFloat32Array = surface._layers[t].to_float32_array()
			var rect := water.tile_columns(t)
			for z in range(rect.position.y, rect.end.y):
				for x in range(rect.position.x, rect.end.x):
					var c := z * water.size.x + x
					var k := ((z - rect.position.y) * WaterSurface.LAYER + x - rect.position.x) * 4
					var off := maxf(absf(texels[k] - (water.ground[c] + water.obstacle[c])), absf(texels[k + 1] - water.depth[c]))
					off = maxf(off, maxf(absf(texels[k + 2] - water.flow_x[c]), absf(texels[k + 3] - water.flow_z[c])))
					worst[0] = maxf(worst[0], off)
			worst[1] += 1
	water.stepped.connect(compare)
	world.liquids.spawn(water.take(_pond_point(-4.0), 0.8, 0.05), spot + Vector3.UP * 1.5)
	var rang := false
	for i in 90:
		await physics_frame
		if _rings_near(surface, spot) > rings_before:
			rang = true
			break
	_check("water landing in the pond makes rings where it lands", rang)
	await _frames(30)
	water.stepped.disconnect(compare)
	_check("each redrawn tile's layer holds its columns' floor, depth and flows", worst[1] > 0 and worst[0] < 1e-4, "%d tiles compared, off by %.6f at most" % [worst[1], worst[0]])
	var dry := Vector3(-24.0, 0.0, -24.0)
	var dry_rings := _rings_near(surface, dry)
	surface.add_ring(dry, 1.0, 0.2)
	_check("landing on dry ground makes no ring", _rings_near(surface, dry) == dry_rings and water.depth_at(dry) == 0.0)
	var slept := false
	for i in 60 * 20:
		await physics_frame
		# (And its ground all read: each tile read in the background is redrawn.)
		if water.awake_tile_count() == 0 and water.unread_tile_count() == 0:
			slept = true
			break
	await _frames(WaterField.DRAW_TICKS + 2)
	_check("once the water sleeps, the previous drawing has caught up with the latest", slept and surface._owed[0].is_empty() and surface._owed[1].is_empty(), "%d and %d tiles still to copy" % [surface._owed[0].size(), surface._owed[1].size()])


## Water landing in the pond pushes it the way it was moving: a slug thrown along the pond sets the
## pond's water running that way, one dropped straight down doesn't push it sideways, no water is
## lost or made, and the pond calms down and sleeps again.
func _test_water_push() -> void:
	var world: World = main.world
	var water: WaterField = world.water
	var axis_2d := Vector2.RIGHT.rotated(Arena.POND_YAW)
	var axis := Vector3(axis_2d.x, 0.0, axis_2d.y)
	var across := Vector3(-axis.z, 0.0, axis.x)
	# The pond's columns (its whole momentum is the sum of their flows).
	var pond := water._columns_within(_pond_point(0.0), Arena.POND_RADII.x + 1.0)
	var landed_at := [Vector3.INF]
	var listener := func(at: Vector3, _volume: float) -> void:
		if landed_at[0] == Vector3.INF:
			landed_at[0] = at
	world.liquids.landed.connect(listener)
	var pushes := {}
	var worst := 0.0
	var slept := false
	var calm_time := 0.0
	for thrown in [true, false]:
		world.reset_arena()
		await _frames(5)
		if thrown:
			await _teleport(_pond_point(8.5), atan2(axis.x, axis.z))
		var before := world.total_water_volume()
		landed_at[0] = Vector3.INF
		# Taken from the rock pool, far away, so its waves don't reach the pond.
		var slug := water.take(Vector3(24.5, 0.0, -10.5), 0.8, 0.08)
		# Both land in the middle of the pond, where its bowl is even all round (on its sloping sides,
		# water heaped up runs more towards the deep side).
		var spot := _pond_point(-1.4 if thrown else 0.0) + Vector3.UP * (Arena.POND_LEVEL + 0.8)
		world.liquids.spawn(slug, spot, axis * 5.0 + Vector3.DOWN if thrown else Vector3.DOWN)
		# The pond's momentum along and across the throw (as flows, m³/s), at its strongest in the
		# first half second after the water lands (before waves come back off the shore).
		var along := 0.0
		var sideways := 0.0
		var after := -1
		for i in 90:
			await physics_frame
			worst = maxf(worst, absf(world.total_water_volume() - before))
			if landed_at[0] == Vector3.INF:
				continue
			after += 1
			if after > 30:
				continue
			var sum := Vector2.ZERO
			for c in pond:
				var flow := Vector3(water.flow_x[c], 0.0, water.flow_z[c])
				sum += Vector2(flow.dot(axis), flow.dot(across))
			if absf(sum.x) > absf(along):
				along = sum.x
			sideways = maxf(sideways, absf(sum.y))
			if thrown and after == 8:
				await _shot("water_push_thrown.png")
		pushes[thrown] = [along, sideways, landed_at[0] != Vector3.INF, _pond_offset(landed_at[0])]
		if thrown:
			for i in 60 * 30:
				await physics_frame
				if water.awake_tile_count() == 0:
					slept = true
					calm_time = (i + 90) / 60.0
					break
			worst = maxf(worst, absf(world.total_water_volume() - before))
	world.liquids.landed.disconnect(listener)
	var expected := WaterField.LANDING_PUSH * 0.08 * 5.0 / water.cell_size
	var throw: Array = pushes[true]
	var drop: Array = pushes[false]
	_check("a slug thrown along the pond sets its water running the way it was thrown", throw[2] and throw[0] > expected * 0.4 and throw[1] < throw[0] * 0.3, "along %.3f m³/s (pushed %.3f), across %.3f, landed %.2f m from the middle" % [throw[0], expected, throw[1], throw[3]])
	_check("one dropped straight down doesn't push the pond sideways", drop[2] and absf(drop[0]) < throw[0] * 0.1 and drop[1] < throw[0] * 0.1, "along %.3f, across %.3f m³/s, landed %.2f m from the middle" % [drop[0], drop[1], drop[3]])
	_check("no water is lost or made by the push", worst < 1e-5, "off by %.7f m³ at most" % worst)
	_check("the pond calms down again and sleeps", slept, "asleep %.1f s after the throw" % calm_time if slept else "still awake after 30 s")


## How far (m) `at` is from the middle of the pond, across the ground.
func _pond_offset(at: Vector3) -> float:
	return Vector2(at.x, at.z).distance_to(Arena.POND_CENTER)


## Rings still spreading within a metre of `at`.
func _rings_near(surface: WaterSurface, at: Vector3) -> int:
	var count := 0
	for impact in surface._impacts:
		if impact.w > 0.0 and surface._clock - impact.z < WaterSurface.RING_LIFE and Vector2(impact.x, impact.y).distance_to(Vector2(at.x, at.z)) < 1.0:
			count += 1
	return count


## A rock thrown into the pond splashes, sinks slowly (the water holds it up and slows it down),
## takes room in the water once it lies on the bottom, and the pond calms down again.
func _test_water_bodies() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var splashes: Array[Dictionary] = []
	var listener := func(kind: StringName, _at: Vector3, details: Dictionary) -> void:
		if kind == &"water_splash":
			splashes.append(details)
	main.world.effect_requested.connect(listener)
	var axis := Vector2.RIGHT.rotated(Arena.POND_YAW)
	await _teleport(_pond_point(8.5), atan2(axis.x, axis.y))
	var rock := Rock.new()
	rock.build(Vector3.ONE * 0.8, 5, 60.0)
	main.world.spawn(rock, rock.kind)
	rock.global_position = _pond_point(0.0) + Vector3.UP * 3.0
	rock.linear_velocity = Vector3.DOWN * 4.0
	var most_tiles := 0
	var entry_speed := 0.0
	var deep_speed := 0.0
	var splash_frame := -100
	var cost := _StepCost.new()
	for i in 150:
		await physics_frame
		most_tiles = maxi(most_tiles, water.awake_tile_count())
		cost.add(water)
		if entry_speed == 0.0 and rock.global_position.y - rock.get_radius() < Arena.POND_LEVEL:
			entry_speed = rock.linear_velocity.length()
		if rock.global_position.y < Arena.POND_LEVEL - 0.6:
			deep_speed = maxf(deep_speed, rock.linear_velocity.length())
		if splashes.size() == 1 and splash_frame < 0:
			splash_frame = i
		if i == splash_frame + 3:
			await _shot("27_rock_splash.png")
	_check("a rock falling into the pond splashes and makes waves", splashes.size() >= 1 and most_tiles >= 2, "%d splashes, %d tiles moving" % [splashes.size(), most_tiles])
	_check("under the water it sinks slowly: held up and slowed down", deep_speed > 0.2 and deep_speed < entry_speed * 0.6, "hit the water at %.2f m/s, %.2f m/s once under" % [entry_speed, deep_speed])
	var displaced := water.displaced_volume()
	_check("lying on the bottom, it takes as much room in the water as it fills", displaced > rock.get_volume() * 0.6 and displaced < rock.get_volume() * 1.6, "%.3f m³ displaced, rock %.3f m³" % [displaced, rock.get_volume()])
	var calm_after := -1.0
	for i in 1200:
		await physics_frame
		cost.add(water)
		if water.awake_tile_count() == 0:
			calm_after = i / 60.0
			break
	_check("then the pond calms down and costs nothing again", calm_after >= 0.0 and calm_after < 15.0, "calm after %.1f s" % calm_after)
	_check("a disturbed pond costs little: under 4 ms per frame on average", cost.average() < 4.0, cost.describe())
	main.world.effect_requested.disconnect(listener)


## In the shallows the player wades, slower the deeper it gets; in the deep middle of the pond they
## swim with their head out, and the camera stays above the water.
func _test_wading_and_swimming() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var axis := Vector2.RIGHT.rotated(Arena.POND_YAW)
	var shore := _shore_along(axis)
	var spot := shore
	while water.depth_at(Vector3(spot.x, 0.0, spot.y)) < 0.45 and spot.distance_to(Arena.POND_CENTER) > 0.5:
		spot -= axis * 0.1
	var bed := water.level_at(Vector3(spot.x, 0.0, spot.y)) - water.depth_at(Vector3(spot.x, 0.0, spot.y))
	await _teleport(Vector3(spot.x, bed + 0.05, spot.y), atan2(axis.x, axis.y))
	Input.action_press(&"move_forward")
	await _frames(20)
	var speed := player.get_horizontal_speed()
	var submerged := player.get_submersion()
	Input.action_release(&"move_forward")
	_check("in water to the knees and deeper, the player wades, more slowly", speed > 1.0 and speed < player.movement.run_speed * 0.85 and submerged > 0.3, "%.2f m/s in %.2f m of water (%s)" % [speed, submerged, player.get_state_name()])
	var middle := _pond_point(0.0)
	await _teleport(Vector3(middle.x, Arena.POND_LEVEL, middle.z), 0.0)
	await _frames(60)
	var surface := water.level_at(player.global_position)
	var head := player.global_position.y + 1.6
	var bottom := terrain.get_surface_height(player.global_position.x, player.global_position.z)
	var floating := player.global_position.y > bottom + 0.1
	_check("in the deep middle the player swims, head out of the water", player.is_swimming() and head > surface + 0.15 and floating, "head %.2f m, surface %.2f m, %s" % [head, surface, player.get_state_name()])
	_check("the camera stays above the water", rig.camera.global_position.y > surface + 0.1, "camera at %.2f m" % rig.camera.global_position.y)
	await _shot("29_swimming.png")
	await _teleport(home, 0.0)


## Water taken out of the pond is a body of water carrying it (LiquidBody); it lands where it falls
## and leaves a puddle there, and all the water is still accounted for at every moment.
func _test_water_taken() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var before: float = main.world.total_water_volume()
	var taken := water.take(_pond_point(0.0), 0.8, 0.3)
	var land := Vector3(-8.0, 0.0, 21.0)
	var body: LiquidBody = main.world.liquids.spawn(taken, land + Vector3.UP * 2.5)
	var carried := absf(main.world.total_water_volume() - before) < 1e-6
	_check("water taken out of the pond becomes a body of water carrying it", absf(taken - 0.3) < 0.005 and carried and absf(body.get_mass() - taken * WaterField.DENSITY) < 1e-6 and body.get_parcel_count() >= LiquidBody.MIN_PARCELS, "took %.3f m³, %.1f kg, %d parcels" % [taken, body.get_mass(), body.get_parcel_count()])
	await _frames(90)
	var gone: bool = main.world.liquids.body_count() == 0
	_check("let fall, it lands where it falls and leaves a puddle", gone and water.depth_at(land) > 0.004, "landed %s, puddle %.4f m" % [gone, water.depth_at(land)])
	_check("no water is lost or made on the way", absf(main.world.total_water_volume() - before) < 1e-6 and absf(water.measure_volume() - before) < 1e-6, "%.6f -> %.6f m³" % [before, water.measure_volume()])


## Loose water is a cloud of parcels held together like a liquid (LiquidBody). Flung, it draws out and
## breaks up before it lands; two bodies flying
## into each other merge; past the parcel budget, nearest parcels join; thrown at the dummy, it hits
## it. Every parcel gives its water back where it lands, not a drop is lost or made at any moment,
## and the arena's reset puts it all back.
func _test_liquid_body() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var water: WaterField = world.water
	var before := world.total_water_volume()
	var worst := 0.0
	var landings := [0]
	var listener := func(_at: Vector3, _volume: float) -> void:
		landings[0] += 1
	world.liquids.landed.connect(listener)
	# Flung.
	var spot := Vector3(-6.0, 2.5, 12.0)
	await _teleport(Vector3(-3.0, 0.0, 18.0), 0.0)
	var body := world.liquids.spawn(water.take(_pond_point(0.0), 0.8, 0.3), spot, Vector3(10.0, 5.0, 0.0))
	# (Thrown water is a shell (LiquidShell) now: a loose body flung flies as it is, and draws out
	# only as it falls and lands.)
	for i in 150:
		await physics_frame
		worst = maxf(worst, absf(world.total_water_volume() - before))
		if i == 12:
			await _shot("32_liquid_thrown.png")
	_check("every parcel lands and gives its water back", world.liquids.body_count() == 0 and world.drops.count() == 0 and landings[0] > 5 and worst < 1e-5 and absf(water.measure_volume() - before) < 1e-5, "%d landings, %.7f m³ off at worst, %.6f -> %.6f m³" % [landings[0], worst, before, water.measure_volume()])
	# Two bodies flying into each other.
	landings[0] = 0
	world.liquids.spawn(water.take(_pond_point(0.0), 0.8, 0.1), Vector3(-8.0, 3.5, 12.0), Vector3(5.0, 2.0, 0.0))
	world.liquids.spawn(water.take(_pond_point(0.0), 0.8, 0.1), Vector3(-4.0, 3.5, 12.0), Vector3(-5.0, 2.0, 0.0))
	var merged := false
	for i in 40:
		await physics_frame
		worst = maxf(worst, absf(world.total_water_volume() - before))
		merged = merged or (world.liquids.body_count() == 1 and landings[0] == 0)
	_check("two bodies flying into each other merge", merged, "%d bodies, %d landings" % [world.liquids.body_count(), landings[0]])
	await _frames(90)
	# More water in the air than the parcel budget: thrown high, ten bodies of 32 parcels.
	var made := 0
	for k in 10:
		var high := Vector3(-14.0 + (k % 5) * 3.0, 6.0 + (k / 5) * 3.0, 10.0)
		made += world.liquids.spawn(water.take(_pond_point(-3.0 + k * 0.6), 1.0, 0.4), high, Vector3(0.0, 7.0, 0.0)).get_parcel_count()
	var most := 0
	var cost := 0.0
	var costed := 0
	for i in 60:
		await physics_frame
		worst = maxf(worst, absf(world.total_water_volume() - before))
		if i >= 15:
			most = maxi(most, world.liquids.parcel_count())
		if i >= 15 and i < 50 and world.liquids.parcel_count() > Liquids.MAX_TOTAL_PARCELS * 0.8:
			cost += world.liquids.last_step_ms
			costed += 1
	var average := cost / maxi(costed, 1)
	_check("past the parcel budget, the nearest parcels join", made > Liquids.MAX_TOTAL_PARCELS and most <= Liquids.MAX_TOTAL_PARCELS and worst < 1e-5, "%d parcels made, %d at most after, %.7f m³ off at worst" % [made, most, worst])
	_check("a full budget of water in the air costs little (about 0.5 to 0.65 ms in a window)", costed > 10 and average < 1.5, "%.2f ms per physics frame over %d frames" % [average, costed])
	await _shot("34_liquid_budget.png")
	await _frames(150)
	# Thrown at the dummy.
	await _frames(1)
	var health := dummy.health
	var target := dummy.get_center()
	var from := target + Vector3(-4.0, 0.6, 0.0)
	world.liquids.spawn(water.take(_pond_point(0.0), 0.8, 0.3), from, Vector3(14.0, 1.5, 0.0))
	await _frames(60)
	_check("thrown at the dummy, it hits it", dummy.health < health - 0.5, "health %.1f -> %.1f" % [health, dummy.health])
	await _frames(90)
	_check("then all the water is back on the ground", world.liquids.body_count() == 0 and world.drops.count() == 0 and worst < 1e-5 and absf(water.measure_volume() - before) < 1e-5, "%.6f -> %.6f m³" % [before, water.measure_volume()])
	# The arena's reset with water in the air.
	world.liquids.spawn(water.take(_pond_point(0.0), 0.8, 0.3), Vector3(-6.0, 6.0, 12.0), Vector3(0.0, 4.0, 0.0))
	await _frames(10)
	world.reset_arena()
	await _frames(3)
	_check("the reset puts back the water that was in the air", world.liquids.body_count() == 0 and absf(world.total_water_volume() - before) < 1e-5 and absf(water.measure_volume() - before) < 1e-5, "%.6f -> %.6f m³" % [before, world.total_water_volume()])
	world.liquids.landed.disconnect(listener)
	await _teleport(home, 0.0)


## Water thrown at a wall (the north cliff) doesn't land where it hits: it splats against the wall,
## throwing spray (drops) and one splash for the lot, clings, and runs down it, landing at the foot
## of the wall a moment later. A drop hitting a wall runs down it too. Not a drop is lost or made.
func _test_water_on_walls() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var water: WaterField = world.water
	await _teleport(Vector3(-1.0, 0.0, -21.0), 0.0)
	var before := world.total_water_volume()
	var worst := 0.0
	var landings: Array[Vector3] = []
	var listener := func(at: Vector3, _volume: float) -> void:
		landings.append(at)
	world.liquids.landed.connect(listener)
	var splats: Array[Dictionary] = []
	var effects := func(kind: StringName, _at: Vector3, details: Dictionary) -> void:
		if kind == &"water_splat" or kind == &"water_splash":
			splats.append(details)
	world.effect_requested.connect(effects)
	var thrown := water.take(_pond_point(0.0), 0.8, 0.3)
	var body := world.liquids.spawn(thrown, Vector3(2.0, 2.6, -25.5), Vector3(0.0, 1.0, -13.0))
	var spray := 0
	var touched_at := -1
	var touching_most := 0
	var impact := 0.0
	for i in 240:
		await physics_frame
		worst = maxf(worst, absf(world.total_water_volume() - before))
		var touching := 0
		for piece in world.liquids.get_bodies():
			for k in piece.get_parcel_count():
				if piece._normal[k] != Vector3.ZERO:
					touching += 1
					if touched_at < 0:
						touched_at = i
						impact = piece.get_parcel_position(k).y
		touching_most = maxi(touching_most, touching)
		spray = maxi(spray, world.drops.count())
		if i == 14:
			await _shot("35_water_on_wall.png")
	var first_landing := landings[0] if not landings.is_empty() else Vector3.INF
	var highest := -INF
	for at in landings:
		highest = maxf(highest, at.y)
	_check("thrown at a wall, the water splats against it instead of landing there", touched_at >= 0 and touching_most >= 8, "first touched at frame %d, %d parcels touching at most" % [touched_at, touching_most])
	_check("it runs down the wall and lands at its foot", not landings.is_empty() and highest < impact - 1.0 and first_landing.z < -27.5, "hit at %.2f m, landings up to %.2f m high, first at %s" % [impact, highest, first_landing])
	_check("all of it has landed 4 s later", not is_instance_valid(body) or body.get_parcel_count() == 0, "%d parcels left" % world.liquids.parcel_count())
	var splat_volume: float = splats[0].get("volume", 0.0) if not splats.is_empty() else 0.0
	_check("hitting the wall hard, it throws spray: drops flung off the wall", spray >= 20, "%d drops in the air at most" % spray)
	_check("all of it hitting the wall makes one splash, not one per parcel", not splats.is_empty() and splats[0].get("normal", Vector3.UP).z > 0.5 and absf(splat_volume - thrown) < 0.03, "%d splashes, the first of %.3f m³ (%.3f m³ thrown), normal %s" % [splats.size(), splat_volume, thrown, splats[0].get("normal") if not splats.is_empty() else null])
	_check("the water thrown at the wall is all back on the ground", world.liquids.body_count() == 0 and world.drops.count() == 0 and worst < 1e-5 and absf(water.measure_volume() - before) < 1e-5, "%.7f m³ off at worst" % worst)
	# A drop hitting the wall becomes water touching it, which runs down to the ground.
	var bodies := world.liquids.body_count()
	world.drops.emit(Vector3(2.0, 2.5, -28.5), Vector3(0.0, 0.0, -8.0), water.take(_pond_point(0.0), 0.8, 0.005))
	var ran := false
	for i in 30:
		await physics_frame
		ran = ran or world.liquids.body_count() > bodies
	await _frames(120)
	_check("a drop hitting a wall runs down it", ran and world.liquids.body_count() == 0 and world.drops.count() == 0 and absf(world.total_water_volume() - before) < 1e-5, "became water touching the wall: %s" % ran)
	world.liquids.landed.disconnect(listener)
	world.effect_requested.disconnect(effects)
	await _teleport(home, 0.0)


## Water bending (WaterBendingAbility): all bent water is one surface (LiquidShell). Tab switches the
## player's element to water and back, and the abilities, the HUD and the hotbar follow. Aiming at the
## pond and clicking draws a small throw out of it as a ball the bender holds along the aim (42
## points; 12 once thrown): held still, it keeps its shape; turned slowly, it loses nothing; swung
## faster than the control can follow, it slips and lags behind but loses nothing; a big ball carried
## at a run, turning, loses nothing either.
## Loose water in the air is gathered into a ball when taken hold of, a free ball is taken hold of
## as it is, and thrown at the dummy it hits it. Standing in water, the bender draws it from round
## them. Not a drop is lost or made at any moment, and in the end it is all back on the ground.
func _test_water_bending() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var water: WaterField = world.water
	var before := world.total_water_volume()
	var worst := [0.0]
	var watch := func() -> void:
		worst[0] = maxf(worst[0], absf(world.total_water_volume() - before))
	var axis := Vector2.RIGHT.rotated(Arena.POND_YAW)
	var stand := _shore_along(axis) + axis * 2.0
	await _teleport(Vector3(stand.x, 0.0, stand.y), 0.0)
	# Switching to water.
	var earth_label := hud.get_ability_texts()
	var earth_hotbar := hud.get_hotbar_texts()
	await _tap(&"switch_element")
	await _frames(2)
	var bending := magic.abilities[0] as WaterBendingAbility
	var labels := hud.get_ability_texts()
	_check("Tab switches to water: the abilities and the HUD change", bending != null and magic.get_display_name() == "Water" and labels.size() == 1 and labels[0].begins_with("Water") and earth_label.size() == 1 and earth_label[0].begins_with("Earth") and hud._switch_label != null and hud._switch_label.text.ends_with("Earth"), "%s, HUD %s (was %s)" % [magic.get_display_name(), labels, earth_label])
	if bending == null:
		return
	# The hotbar: earth's is empty, water's lists its techniques, Ball picked first; a number key
	# picks another.
	var water_hotbar := hud.get_hotbar_texts()
	await _press(GameActions.HOTBAR_SLOTS[1])
	var wall_hotbar := hud.get_hotbar_texts()
	var wall_picked := bending.get_technique() == WaterBendingAbility.WALL
	await _pick_technique(WaterBendingAbility.BALL)
	_check("the hotbar: earth's empty, water's techniques, a number key picks one", "".join(earth_hotbar) == "" and earth_hotbar.size() >= 3 and water_hotbar.slice(0, 3) == PackedStringArray(["*Ball", "Wall", "Wave"]) and wall_hotbar.slice(0, 2) == PackedStringArray(["Ball", "*Wall"]) and wall_picked and bending.get_technique() == WaterBendingAbility.BALL, "earth %s, water %s, after 2: %s" % [earth_hotbar, water_hotbar, wall_hotbar])
	magic.mastery = 2
	magic.energy = magic.max_energy
	bending.draw_volume = 0.3
	# Drawing water out of the pond.
	var source := _pond_point(3.0)
	source.y = Arena.POND_LEVEL
	await _aim_at(source)
	var preview := magic.get_target_preview()
	var aimed: Vector3 = preview.get("position", Vector3.INF)
	_check("aiming at the pond, water bending targets its surface", preview.get("kind") == &"water" and preview.get("valid", false) and absf(aimed.y - Arena.POND_LEVEL) < 0.05, "%s '%s' at %s" % [preview.get("kind"), preview.get("reason", ""), aimed])
	await _shot("35_water_aim.png")
	var energy_before := magic.energy
	await _click()
	var energy_after := magic.energy # (Paid once, at the start: it comes back while the water comes up.)
	await _until_drawn(bending, watch)
	var shell := bending.shell
	var drawn := shell.get_volume() if shell != null else 0.0
	watch.call()
	_check("a click draws a small throw out of the pond into a ball the bender holds, the water carried over", shell != null and shell.holder == player and absf(drawn - 0.3) < 0.005 and energy_after < energy_before and worst[0] < 1e-5 and shell.get_point_count() == 42, "%.3f m³ drawn (0.30 wanted), %d points, energy %.1f -> %.1f" % [drawn, shell.get_point_count() if shell != null else 0, energy_before, energy_after])
	if shell == null:
		return
	var packed := shell.get_bounds().size.length()
	for i in 12:
		await physics_frame
		watch.call()
	await _shot("36_water_rising.png")
	await _frames(40)
	var risen := shell.get_center()
	_check("it rises out of the surface and comes to the bender", risen.y > Arena.POND_LEVEL + 0.8 and risen.distance_to(player.get_center()) < bending.hold_distance + 2.5, "at %s, %.2f m from the player" % [risen, risen.distance_to(player.get_center())])
	# Held still.
	var widest := 0.0
	var off := 0.0
	for i in 90:
		await physics_frame
		watch.call()
		widest = maxf(widest, shell.get_bounds().size.length())
		if i >= 30: # Settled from its rise: where it is held.
			off = maxf(off, shell.get_center().distance_to(bending._aimed_point(player.intent, shell.get_volume())))
	var held_after_still := _held_volume(bending, shell)
	_check("held still, the ball keeps its shape and loses nothing", absf(held_after_still - drawn) < 1e-6 and world.liquids.body_count() == 0 and world.drops.count() == 0 and widest < packed * 1.3 and off < 0.2, "%.4f of %.4f m³, %.2f m across at most (%.2f drawn), %.2f m off where it is held" % [held_after_still, drawn, widest, packed, off])
	await _shot("37_water_held.png")
	# Turned slowly, then swung fast.
	var yaw := rig.yaw
	for i in 60:
		rig.yaw = yaw + 1.2 * (i + 1) / 60.0
		await process_frame
		await physics_frame
		watch.call()
	var slow_kept := _held_volume(bending, shell)
	_check("turned slowly, it follows and loses nothing", absf(slow_kept - drawn) < 1e-6 and world.liquids.body_count() == 0, "%.4f of %.4f m³ still held" % [slow_kept, drawn])
	var swing_from := rig.yaw
	var lag := 0.0
	var stray := 0
	for i in 120:
		rig.yaw = swing_from + 0.9 * sin(TAU * 3.0 * (i + 1) / 60.0)
		await process_frame
		await physics_frame
		watch.call()
		if is_instance_valid(shell):
			lag = maxf(lag, shell.get_center().distance_to(bending._aimed_point(player.intent, shell.get_volume())))
		stray = maxi(stray, world.liquids.body_count() + world.drops.count())
		if i == 30:
			await _shot("38_water_swung.png")
	var fast_kept := _held_volume(bending, shell)
	_check("swung faster than the control can follow, it lags behind but loses nothing", lag > 0.5 and stray == 0 and absf(fast_kept - drawn) < 1e-6 and worst[0] < 1e-5, "%.4f of %.4f m³ still held, %.2f m behind at most, %d stray bits" % [fast_kept, drawn, lag, stray])
	if bending.shell != null:
		await _press(&"ability_secondary")
	await _frames(150)
	_check("let go, all of it lands back", world.liquids.body_count() == 0 and world.liquids.get_big().is_empty() and world.drops.count() == 0 and worst[0] < 1e-5, "%d bodies, %d shells, %.7f m³ off at worst" % [world.liquids.body_count(), world.liquids.get_big().size(), worst[0]])
	# A big ball carried at a sprint, turning.
	bending.draw_volume = 8.0
	await _aim_at(source)
	await _click()
	await _until_drawn(bending, watch)
	var big := bending.shell
	var big_drawn := big.get_volume() if big != null else 0.0
	await _frames(90)
	rig.yaw += PI # (Away from the pond.)
	var run_from := rig.yaw
	stray = 0
	Input.action_press(&"move_forward")
	Input.action_press(&"dash")
	for i in 150:
		rig.yaw = run_from + 0.8 * sin(TAU * (i + 1) / 75.0)
		await process_frame
		await physics_frame
		watch.call()
		stray = maxi(stray, world.liquids.body_count() + world.drops.count())
	Input.action_release(&"move_forward")
	Input.action_release(&"dash")
	var big_kept := _held_volume(bending, big)
	_check("a big ball carried at a sprint, turning, loses nothing", big_drawn > 7.9 and stray == 0 and absf(big_kept - big_drawn) < 1e-6, "%.4f of %.4f m³ still held, %d stray bits" % [big_kept, big_drawn, stray])
	if bending.shell != null:
		await _press(&"ability_secondary")
	await _frames(240)
	bending.draw_volume = 0.3
	# Loose water in the air taken hold of (gathered into a ball), and thrown at the dummy.
	await _teleport(dummy.global_position + Vector3(-6.0, 0.0, 0.0), -PI * 0.5)
	var floating_at := player.global_position + Vector3(3.0, 1.8, 0.0)
	await _aim_at(floating_at)
	var loose := world.liquids.spawn(water.take(_pond_point(0.0), 0.8, 0.25), floating_at)
	await _click()
	var gathered := bending.shell
	_check("aiming at loose water in the air, a click gathers it into a ball and takes hold of it", gathered != null and gathered.holder == player and absf(gathered.get_volume() - 0.25) < 0.005 and (not is_instance_valid(loose) or loose.is_discarded()), "holding %s (%.3f m³)" % [gathered, gathered.get_volume() if gathered != null else 0.0])
	await _frames(40)
	var health := dummy.health
	await _aim_at(dummy.get_center())
	await _frames(10)
	var thrown := bending.shell != null
	await _click()
	var flying_points := gathered.get_point_count() if is_instance_valid(gathered) else 0
	var hit := false
	for i in 90:
		await physics_frame
		watch.call()
		hit = hit or dummy.health < health - 0.5
		if i == 8:
			await _shot("40_water_thrown.png")
	_check("thrown at the dummy (as 12 points), it hits it", thrown and hit and flying_points == 12, "held %s, %d points in flight, health %.1f -> %.1f" % [thrown, flying_points, health, dummy.health])
	await _frames(120)
	_check("then all the water is back on the ground", world.liquids.body_count() == 0 and world.liquids.get_big().is_empty() and world.drops.count() == 0 and worst[0] < 1e-5 and absf(water.measure_volume() - before) < 1e-5, "%.6f -> %.6f m³, %.7f m³ off at worst" % [before, water.measure_volume(), worst[0]])
	# A free ball in the air taken hold of as it is.
	var free := LiquidShell.create(water.take(_pond_point(0.0), 0.8, 0.4), floating_at, Vector3.UP * 3.0)
	world.liquids.add_big(free)
	await _frames(2)
	await _aim_at(free.get_center())
	await _click()
	_check("aiming at a free ball in the air, a click takes hold of it", bending.shell == free and free.holder == player and free.get_point_count() == 42, "holding %s, %d points" % [bending.shell, free.get_point_count()])
	if bending.shell != null:
		await _press(&"ability_secondary")
	await _frames(120)
	# Standing in the water, drawing it from around.
	var spot := _shore_along(axis)
	while water.depth_at(Vector3(spot.x, 0.0, spot.y)) < 0.45 and spot.distance_to(Arena.POND_CENTER) > 0.5:
		spot -= axis * 0.1
	var bed := water.level_at(Vector3(spot.x, 0.0, spot.y)) - water.depth_at(Vector3(spot.x, 0.0, spot.y))
	await _teleport(Vector3(spot.x, bed + 0.05, spot.y), atan2(-axis.x, -axis.y))
	rig.pitch = 0.6 # Looking up, away from the water.
	await process_frame
	await _frames(3)
	preview = magic.get_target_preview()
	await _click()
	_check("standing in the water, the bender draws it from around them", preview.get("valid", false) and bending.shell != null, "'%s', holding %s; at %s, %.2f m of water there" % [preview.get("reason", ""), bending.shell != null, player.global_position, water.depth_at(player.global_position)])
	await _frames(30)
	# Back to earth: the water is let go, and the earth's abilities are as they were.
	await _tap(&"switch_element")
	await _frames(2)
	labels = hud.get_ability_texts()
	_check("Tab switches back to earth: the same rock ability, the held water let go", magic.abilities[0] == rock_ability and magic.get_display_name() == "Earth" and labels.size() == 1 and labels[0].begins_with("Earth") and bending.shell == null and bending.state == WaterBendingAbility.State.IDLE, "%s, HUD %s" % [magic.get_display_name(), labels])
	await _press(GameActions.HOTBAR_SLOTS[0]) # (Earth has no techniques: nothing to pick.)
	_check("back on earth the hotbar is empty, and water keeps the technique it had", "".join(hud.get_hotbar_texts()) == "" and magic.get_technique() == &"" and bending.get_technique() == WaterBendingAbility.BALL, "%s, water's: %s" % [hud.get_hotbar_texts(), bending.get_technique()])
	await _frames(150)
	_check("not a drop lost or made through it all", world.liquids.body_count() == 0 and world.liquids.get_big().is_empty() and absf(world.total_water_volume() - before) < 1e-5, "%.6f -> %.6f m³" % [before, world.total_water_volume()])
	rig.pitch = 0.0
	await _teleport(home, 0.0)


## Drawing takes time (out of the lake, north): a big draw comes up over a few seconds, growing over
## the surface while the lake drops there, and then rises to the bender; letting go part way keeps
## what has come up (it falls back in) and leaves the rest in the lake; a hit part way ends the draw,
## the bender holding what has come up. The water is exact every frame, and the reset puts the lake
## back.
func _test_drawing_takes_time() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var water: WaterField = world.water
	var before := world.total_water_volume()
	var worst := 0.0
	await _tap(&"switch_element")
	await _frames(2)
	var bending := magic.abilities[0] as WaterBendingAbility
	if bending == null:
		return
	await _pick_technique(WaterBendingAbility.BALL)
	magic.mastery = 4
	magic.energy = magic.max_energy
	bending.draw_volume = 40.0
	var source := Vector3(10.5, Arena.LAKE_LEVEL, -24.0)
	await _teleport(Vector3(10.5, 0.0, -17.5), 0.0)
	await _aim_at(source)
	var preview := magic.get_target_preview()
	_check("aiming at the lake, water bending targets it", preview.get("kind") == &"water" and preview.get("valid", false), "%s '%s'" % [preview.get("kind"), preview.get("reason", "")])
	var level_before := water.level_around(source, 1.0)
	await _click()
	var shell := bending.shell
	var frames := 0
	var part_way := 0.0
	var level_part_way := 0.0
	var growing := true
	var last := 0.0
	while bending.is_drawing() and frames < 600:
		await physics_frame
		frames += 1
		worst = maxf(worst, absf(world.total_water_volume() - before))
		var now := _held_volume(bending, shell)
		growing = growing and now >= last - 1e-9
		last = now
		if frames == 60:
			part_way = now
			level_part_way = water.level_around(source, 1.0)
	var took := frames / float(Engine.physics_ticks_per_second)
	var drawn := _held_volume(bending, shell)
	_check("a big draw comes up over a few seconds, growing, as the lake drops under it", shell != null and absf(drawn - 40.0) < 1e-3 and growing and part_way > 1.0 and part_way < 30.0 and level_part_way < level_before - 0.1 and absf(took - bending.get_draw_time(40.0)) < 0.3 and worst < 1e-5, "%.3f m³ in %.2f s (%.2f s planned), %.1f m³ after 1 s, the lake there %.2f -> %.2f m, %.7f m³ off at worst" % [drawn, took, bending.get_draw_time(40.0), part_way, level_before, level_part_way, worst])
	await _frames(90)
	_check("then it rises to the bender", is_instance_valid(shell) and bending.is_holding() and shell.get_center().distance_to(player.get_center()) < 12.0, "%.1f m from the bender" % (shell.get_center().distance_to(player.get_center()) if is_instance_valid(shell) else INF))
	await _tap(&"ability_secondary")
	await _wait_for_water_to_settle(world, 6.0)
	# Let go part way.
	magic.energy = magic.max_energy
	await _aim_at(source)
	await _click()
	shell = bending.shell
	await _frames(40)
	var up := _held_volume(bending, shell)
	await _tap(&"ability_secondary")
	var kept := shell.get_volume() if is_instance_valid(shell) else 0.0
	await _frames(5)
	_check("let go part way, it keeps what has come up and leaves the rest", up > 0.5 and up < 30.0 and bending.state == WaterBendingAbility.State.IDLE and absf(kept - up) < 0.5 and absf(world.total_water_volume() - before) < 1e-5, "%.2f m³ up when let go, %.2f m³ falling" % [up, kept])
	await _wait_for_water_to_settle(world, 6.0)
	# A hit part way.
	magic.energy = magic.max_energy
	await _aim_at(source)
	await _click()
	shell = bending.shell
	await _frames(40)
	player.receive_hit(Hit.create(5.0, Vector3.ZERO, player.get_center()))
	await _frames(2)
	var at_hit := _held_volume(bending, shell)
	await _frames(30)
	_check("hit part way, the draw ends and the bender holds what has come up", is_instance_valid(shell) and not bending.is_drawing() and bending.shell == shell and at_hit > 0.5 and at_hit < 30.0 and absf(_held_volume(bending, shell) - at_hit) < 1e-6, "%.2f m³ held after the hit, %.2f m³ now" % [at_hit, _held_volume(bending, shell)])
	await _tap(&"ability_secondary")
	await _frames(60)
	_check("not a drop lost or made through it all", absf(world.total_water_volume() - before) < 1e-5, "%.6f -> %.6f m³" % [before, world.total_water_volume()])
	world.reset_arena()
	await _frames(5)
	_check("the reset puts the lake back", absf(water.measure_volume() - water_volume_at_start) < 1e-4 and absf(water.level_around(source, 1.0) - Arena.LAKE_LEVEL) < 0.02, "%.4f m³ (%.4f at the start), the lake at %.3f m" % [water.measure_volume(), water_volume_at_start, water.level_around(source, 1.0)])
	magic.mastery = 2
	player.health = player.max_health
	await _tap(&"switch_element")
	await _teleport(home, 0.0)


## Waves out of ponds (handover 11 step 5): with Wave picked, a click on the pond raises a wave out
## of it (taken from the pond over a short time, the pond dropping); while it is driven it turns
## towards the bender's aim (no faster than WaterWave.TURN_RATE); aimed at as it runs, it is water to
## draw from. Water another bender holds can be pulled away from them (a tug of war): the stronger
## control wins it, and letting go loses it. The water is exact every frame.
func _test_waves_from_ponds() -> void:
	var world: World = main.world
	world.reset_arena()
	await _frames(5)
	var before := world.total_water_volume()
	var worst := [0.0]
	var watch := func() -> void: worst[0] = maxf(worst[0], absf(world.total_water_volume() - before))
	physics_frame.connect(watch)
	await _tap(&"switch_element")
	await _frames(2)
	var bending := magic.abilities[0] as WaterBendingAbility
	if bending == null:
		physics_frame.disconnect(watch)
		return
	magic.mastery = 2
	magic.energy = magic.max_energy
	await _pick_technique(WaterBendingAbility.WAVE)
	bending.draw_volume = 20.0
	var source := Vector3(-18.5, Arena.POND_LEVEL, 21.5)
	await _teleport(Vector3(-25.0, 0.0, 27.0), -PI * 0.25)
	await _aim_at(source)
	var level_before := world.water.level_around(source, 1.0)
	await _click()
	var wave := bending._steered
	var raising := bending.is_raising() and is_instance_valid(wave)
	var frames := 0
	while bending.is_raising() and frames < 200:
		await physics_frame
		frames += 1
	var risen := wave.get_volume() if is_instance_valid(wave) else 0.0
	_check("Wave picked, a click on the pond raises a wave out of it over a short time, the pond dropping", raising and absf(frames / float(Engine.physics_ticks_per_second) - bending.get_raise_time(20.0)) < 0.2 and risen > 18.0 and world.water.level_around(source, 1.0) < level_before - 0.1, "%.1f m³ risen in %.2f s (%.2f s planned), the pond %.2f -> %.2f m" % [risen, frames / float(Engine.physics_ticks_per_second), bending.get_raise_time(20.0), level_before, world.water.level_around(source, 1.0)])
	# Steered: aimed well to the right of the way it runs, it turns that way.
	var heading := wave.get_heading() if is_instance_valid(wave) else Vector3.ZERO
	var right := heading.cross(Vector3.UP)
	await _aim_at(wave.get_middle() + heading * 6.0 + right * 12.0)
	await _frames(40)
	var turned := rad_to_deg(heading.signed_angle_to(wave.get_heading(), Vector3.DOWN)) if is_instance_valid(wave) else 0.0
	_check("steered, the wave turns towards the aim, no faster than its turn rate", bending.is_steering() and turned > 15.0 and turned < rad_to_deg(WaterWave.TURN_RATE) * 1.5, "turned %.0f degrees to the right" % turned)
	# Drawn out of as it runs.
	await _pick_technique(WaterBendingAbility.BALL)
	bending.draw_volume = 3.0
	var middle := wave.get_middle() if is_instance_valid(wave) else Vector3.ZERO
	var held: LiquidShell = null
	if is_instance_valid(wave) and not wave.is_lying():
		# (Near it: it has run out of reach.)
		var behind := middle - wave.get_heading() * 7.0
		await _teleport(Vector3(behind.x, 0.0, behind.z), atan2(-wave.get_heading().x, -wave.get_heading().z))
		middle = wave.get_middle()
		await _aim_at(Vector3(middle.x, wave.surface_at(middle) if wave.surface_at(middle) > -INF else 0.0, middle.z))
		await _click()
		held = bending.shell
		_check("a running wave is water to draw from", bending.is_drawing() and bending._draw_wave == wave, "drawing %s, from the wave %s" % [bending.is_drawing(), bending._draw_wave == wave])
		await _until_drawn(bending)
	await _frames(90)
	_check("drawn out of the wave, it is held", is_instance_valid(held) and bending.is_holding() and held.get_volume() > 1.0, "%.2f m³ held" % (held.get_volume() if is_instance_valid(held) else 0.0))
	if not is_instance_valid(held):
		physics_frame.disconnect(watch)
		return
	# A tug of war over the water held: the dummy pulls at it, weakly, then strongly.
	held.begin_tug(dummy)
	for k in 90:
		held.pull(dummy, dummy.get_center() + Vector3.UP, Vector3.ZERO, 0.2)
		await physics_frame
	_check("pulled at weakly, the bender keeps their water", is_instance_valid(held) and held.holder == player and held.contender == null and bending.is_holding(), "holder %s, tug %.2f" % [held.holder.name if is_instance_valid(held) and held.holder != null else "none", held.tug if is_instance_valid(held) else 0.0])
	held.begin_tug(dummy)
	var share_seen := 0.0
	for k in 240:
		if held.contender != dummy:
			break
		held.pull(dummy, dummy.get_center() + Vector3.UP, Vector3.ZERO, 5.0)
		share_seen = maxf(share_seen, held.get_tug_share())
		await physics_frame
	await _frames(2)
	_check("pulled at strongly, the water is pulled away to the other bender", held.holder == dummy and bending.state == WaterBendingAbility.State.IDLE and share_seen > 0.5, "holder %s, most won %.2f" % [held.holder.name if held.holder != null else "none", share_seen])
	held.release(Vector3.ZERO)
	await _wait_for_water_to_settle(world, 8.0)
	physics_frame.disconnect(watch)
	_check("not a drop lost or made through the waves and the tug", worst[0] < 1e-4 and absf(world.total_water_volume() - before) < 1e-5, "%.6f m³ off at worst, %.6f -> %.6f m³" % [worst[0], before, world.total_water_volume()])
	world.reset_arena()
	await _frames(5)
	player.health = player.max_health
	await _pick_technique(WaterBendingAbility.BALL)
	await _tap(&"switch_element")
	await _teleport(home, 0.0)


## Waits (physics frames) until the water `bending` draws has all come up (at most about 7 s), calling
## `each` every frame if given.
func _until_drawn(bending: WaterBendingAbility, each := Callable()) -> void:
	var frames := 0
	while bending.is_drawing() and frames < 400:
		await physics_frame
		frames += 1
		if each.is_valid():
			each.call()


## Water (m³) in `shell` while `bending` still holds it, 0 once it doesn't (let go, landed, gone).
func _held_volume(bending: WaterBendingAbility, shell: LiquidShell) -> float:
	return shell.get_volume() if is_instance_valid(shell) and bending.shell == shell else 0.0


## Water meeting water doesn't pass through: two bodies of loose water thrown at each other knock
## together and splash; two small throws knock together and become one; two masses of big water knock together and the smaller drains into the bigger; a body
## thrown into held giant water goes into it; two waves running at each other meet and one takes
## the other's water in; a body coming down into a wave lands in it. Not a drop is lost or made.
func _test_water_meets_water() -> void:
	var world: World = main.world
	var liquids := world.liquids
	var clashes := [0]
	var count_clash := func(kind: StringName, _at: Vector3, _details: Dictionary) -> void:
		if kind == &"water_clash":
			clashes[0] += 1
	world.effect_requested.connect(count_clash)
	var middle := Vector3(0.0, 3.0, 7.0)
	# Two bodies.
	world.reset_arena()
	await _frames(5)
	var a := liquids.spawn(0.3, middle + Vector3(-3.0, 0.0, 0.0), Vector3(9.0, 1.0, 0.0))
	var b := liquids.spawn(0.3, middle + Vector3(3.0, 0.0, 0.0), Vector3(-9.0, 1.0, 0.0))
	var total := world.total_water_volume()
	var furthest := Vector2(-INF, INF)
	for i in 30:
		await physics_frame
		if is_instance_valid(a) and not a.is_discarded():
			furthest.x = maxf(furthest.x, a.get_center().x)
		if is_instance_valid(b) and not b.is_discarded():
			furthest.y = minf(furthest.y, b.get_center().x)
	_check("bodies of water thrown at each other knock together and splash, not through each other", furthest.x < 1.2 and furthest.y > -1.2 and clashes[0] > 0, "they reached x %.2f and %.2f, %d splashes" % [furthest.x, furthest.y, clashes[0]])
	await _wait_for_water_to_settle(world, 6.0)
	_check("bodies meeting lose and make no water", absf(world.total_water_volume() - total) < 1e-4, "%.5f -> %.5f m³" % [total, world.total_water_volume()])
	# Two small throws (shells of 12 points).
	world.reset_arena()
	await _frames(5)
	clashes[0] = 0
	var left_ball := LiquidShell.create(0.3, middle + Vector3(-3.0, 0.0, 0.0), Vector3(9.0, 1.0, 0.0))
	var right_ball := LiquidShell.create(0.3, middle + Vector3(3.0, 0.0, 0.0), Vector3(-9.0, 1.0, 0.0))
	liquids.add_big(left_ball)
	liquids.add_big(right_ball)
	total = world.total_water_volume()
	var balls_crossed := false
	var small_points := left_ball.get_point_count() + right_ball.get_point_count()
	for i in 30:
		await physics_frame
		if is_instance_valid(left_ball) and is_instance_valid(right_ball) and not left_ball.is_discarded() and not right_ball.is_discarded() and left_ball.merge_into == null and right_ball.merge_into == null:
			balls_crossed = balls_crossed or left_ball.get_center().x > right_ball.get_center().x
	var one_left := liquids.get_big().size()
	for i in 30: # (Then the one taken in drains into the other over LiquidShell.MERGE_TIME.)
		if one_left <= 1:
			break
		await physics_frame
		one_left = liquids.get_big().size()
	_check("two small throws meeting knock together, splash, and become one", not balls_crossed and clashes[0] > 0 and one_left <= 1 and small_points == 24, "crossed %s, %d splashes, %d left, %d points" % [balls_crossed, clashes[0], one_left, small_points])
	await _wait_for_water_to_settle(world, 6.0)
	_check("small throws meeting lose and make no water", absf(world.total_water_volume() - total) < 1e-4, "%.5f -> %.5f m³" % [total, world.total_water_volume()])
	# Two masses of giant water.
	world.reset_arena()
	await _frames(5)
	clashes[0] = 0
	var big := LiquidShell.create(3.0, middle + Vector3(-4.0, 0.5, 0.0), Vector3(8.0, 2.0, 0.0))
	var small := LiquidShell.create(2.0, middle + Vector3(4.0, 0.5, 0.0), Vector3(-8.0, 2.0, 0.0))
	liquids.add_big(big)
	liquids.add_big(small)
	total = world.total_water_volume()
	var crossed := false
	for i in 45:
		await physics_frame
		if is_instance_valid(big) and is_instance_valid(small) and not big.is_discarded() and not small.is_discarded() and small.merge_into == null:
			crossed = crossed or big.get_center().x > small.get_center().x
	_check("giant water thrown at giant water knocks together, splashes, and the smaller drains into the bigger", not crossed and clashes[0] > 0 and (not is_instance_valid(small) or small.is_discarded()), "crossed %s, %d splashes" % [crossed, clashes[0]])
	await _wait_for_water_to_settle(world, 8.0)
	_check("giant water meeting loses and makes no water", absf(world.total_water_volume() - total) < 1e-4, "%.5f -> %.5f m³" % [total, world.total_water_volume()])
	# A body thrown into held giant water.
	world.reset_arena()
	await _frames(5)
	var held := LiquidShell.create(3.0, middle)
	liquids.add_big(held)
	held.grab(dummy) # (Held where it is: nobody moves it.)
	await _frames(20)
	var taken := liquids.taken_into_shells
	var thrown := liquids.spawn(0.25, middle + Vector3(-5.0, 0.3, 0.0), Vector3(14.0, 0.5, 0.0))
	var came_out := false
	for i in 40:
		await physics_frame
		# (A parcel grazing its edge may go past: what counts is the water.)
		came_out = came_out or (is_instance_valid(thrown) and not thrown.is_discarded() and thrown.get_volume() > 0.05 and thrown.get_center().x > middle.x + 1.6)
	_check("a body thrown into held giant water goes into it, not through it", liquids.taken_into_shells - taken > 0.15 and not came_out, "%.3f m³ taken in" % (liquids.taken_into_shells - taken))
	held.release(Vector3.ZERO)
	# Two waves running at each other, then a body coming down into one.
	world.reset_arena()
	await _frames(5)
	clashes[0] = 0
	var waves: Array[WaterWave] = []
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		var at := Vector3(side * 8.0, 0.0, 7.0)
		var ground := world.water.top_at(at)
		var direction := Vector3(-side, 0.0, 0.0)
		var wave := WaterWave.create(world.water, Vector3(at.x, ground, at.z), direction)
		liquids.add_big(wave)
		var feeding := LiquidShell.create(8.0 if k == 0 else 5.0, Vector3(at.x, ground + 2.0, at.z))
		liquids.add_big(feeding)
		feeding.feed_wave = wave
		feeding.release(direction * WaterWave.SPEED + Vector3.DOWN * 4.0)
		waves.append(wave)
	var meetings := liquids.clashes
	await _frames(40)
	var landed := liquids.landed_in_waves
	var along := waves[0].get_velocity()
	liquids.spawn(0.3, waves[0].get_center() + Vector3(0.0, 3.0, 0.0), Vector3(along.x, -3.0, along.z))
	total = world.total_water_volume()
	await _frames(160)
	var left := minf(waves[0].get_volume() if is_instance_valid(waves[0]) else 0.0, waves[1].get_volume() if is_instance_valid(waves[1]) else 0.0)
	_check("a body coming down into a wave lands in it", liquids.landed_in_waves - landed > 0.15, "%.3f m³" % (liquids.landed_in_waves - landed))
	_check("waves running at each other meet: one takes the other's water in, and water is thrown up", liquids.clashes > meetings and left < 0.5 and clashes[0] > 0, "%.2f m³ left in the smaller, %d splashes" % [left, clashes[0]])
	await _wait_for_water_to_settle(world, 12.0)
	_check("waves meeting lose and make no water", absf(world.total_water_volume() - total) < 1e-4, "%.5f -> %.5f m³" % [total, world.total_water_volume()])
	world.effect_requested.disconnect(count_clash)
	world.reset_arena()
	await _frames(5)


## A wall of giant water held by the player (through its water bending) stands on the ground in front
## of it and takes in the water attacks that come at it: small throws as the dummy throws them (none
## gets behind it, not even drops), big water thrown off its middle (stopped at its face, it drains
## into it) and a wave running at it (taken in, none of it behind the wall). It is a shield: a thrown
## chunk stops in it and sinks to its foot, a boulder goes through slowed, a chunk at 45 degrees is
## turned aside along its face. Aiming up lifts the wall off the ground, and a wave then runs under it.
## Not a drop is lost or made.
func _test_wall_of_water() -> void:
	var world: World = main.world
	var liquids := world.liquids
	world.reset_arena()
	await _frames(5)
	await _teleport(home, 0.0)
	var dummy_spawn := dummy.spawn_position
	var dummy_yaw := dummy.spawn_yaw
	dummy.set_spawn(Vector3(12.0, 0.0, -12.0), 0.0) # (Out of the way.)
	dummy.reset_to_spawn()
	await _tap(&"switch_element")
	await _frames(2)
	var bending := magic.abilities[0] as WaterBendingAbility
	if bending == null:
		_check("a wall of water: switched to water", false)
		return
	await _pick_technique(WaterBendingAbility.WALL) # (Ball, the default, would reshape it.)
	await _aim_at(home + Vector3(0.0, 1.2, -25.0))
	var volume := 20.0
	var half := LiquidShell.form_half_size(LiquidShell.Form.WALL, volume)
	var flat := Vector3(0.0, 0.0, -1.0)
	var start := home + flat * (half.z + WaterBendingAbility.SHELL_GAP) + Vector3.UP * (half.y + 0.5)
	var wall := LiquidShell.create(volume, start)
	liquids.add_big(wall)
	wall.grab(player)
	wall.form = LiquidShell.Form.WALL
	# (As if drawn out of the pond and risen.)
	bending.shell = wall
	bending.state = WaterBendingAbility.State.HOLDING
	bending._rise_time = 100.0
	bending._last_center = start
	bending._await_release = true
	await _frames(120)
	var center := wall.get_center()
	var ground := world.water.top_at(center)
	var lowest := INF
	for p in wall._pos:
		lowest = minf(lowest, p.y)
	_check("a wall of water held stands on the ground", lowest - ground < 0.15 and wall.chord_at(center).x <= ground, "lowest point %.3f m over the ground, its bottom %.3f m" % [lowest - ground, wall.chord_at(center).x - ground])
	var front := center.z - half.z
	var back := center.z + half.z + 0.15
	var total := world.total_water_volume()
	# Small throws, as the dummy throws them (balls of 0.35 m³): at the player's feet + 0.9 m from 12 m
	# off, a little off each time, now and then charged.
	var wall_before := wall.get_volume()
	var behind := 0.0
	var thrown := 0.0
	var hits := [0]
	var count_hit := func(_hit: Hit) -> void: hits[0] += 1
	player.damaged.connect(count_hit)
	for n in 6:
		var target := player.global_position + Vector3(randf_range(-0.8, 0.8), 0.9, 0.0)
		var from := Vector3(randf_range(-1.5, 1.5), 1.8, front - 12.0)
		var ball := LiquidShell.create(0.35, from, Ballistics.launch_velocity(from, target, 16.0 if n % 2 == 0 else 24.0, LiquidBody.gravity()))
		liquids.add_big(ball)
		thrown += 0.35
		for i in 75:
			await physics_frame
			var now := 0.0
			for node in liquids.get_big():
				var flying := node as LiquidShell
				if flying != null and flying != wall and flying.get_center().z > back:
					now += flying.get_volume()
			for b in liquids.get_bodies():
				for k in b.get_parcel_count():
					if b.get_parcel_position(k).z > back:
						now += b._vol[k]
			for k in world.drops.count():
				if world.drops._positions[k].z > back:
					now += world.drops._volumes[k]
			behind = maxf(behind, now)
	player.damaged.disconnect(count_hit)
	total += thrown
	_check("water thrown at a wall of water goes into it: none gets behind it, not even drops", behind < 0.005 and hits[0] == 0 and wall.get_volume() - wall_before > thrown * 0.5, "%.2f of %.2f m³ taken in, %.4f m³ behind it at most, %d hits" % [wall.get_volume() - wall_before, thrown, behind, hits[0]])
	# Rocks thrown at it: a light one only splashes; a heavy fast one makes it shed water (a share
	# of the blow's energy) as drops and bodies thrown back out of its face.
	for setting: Array in [[Vector3.ONE * 0.4, 20.0, 15.0], [Vector3.ONE * 0.8, 600.0, 20.0]]:
		var rock := Rock.new()
		rock.build(setting[0], 7, setting[1])
		world.spawn(rock, rock.kind)
		var hit_at := center + Vector3(0.4 * half.x, 0.0, 0.0)
		rock.global_position = Vector3(hit_at.x, hit_at.y, front - 5.0)
		rock.reset_physics_interpolation()
		rock.linear_velocity = Vector3(0.0, 0.0, setting[2])
		var wall_had := wall.get_volume()
		var bodies_had := liquids.body_count()
		var least := wall_had
		var most_bodies := 0
		for i in 30:
			await physics_frame
			least = minf(least, wall.get_volume())
			most_bodies = maxi(most_bodies, liquids.body_count() - bodies_had)
		var energy := 0.5 * float(setting[1]) * float(setting[2]) * float(setting[2])
		var expected := maxf((energy - LiquidShell.IMPACT_SHED_ENERGY) / 1000.0 * LiquidShell.IMPACT_SHED_PER_KJ, 0.0)
		var lost := wall_had - least
		if expected <= 0.0:
			_check("a light rock thrown at a wall of water only splashes it: it sheds nothing", lost < 0.05 and most_bodies == 0, "%.0f J, %.3f m³ thrown off, %d bodies" % [energy, lost, most_bodies])
		else:
			_check("a heavy rock thrown hard at a wall of water makes it shed water, as much as the blow was hard", lost > expected * 0.8 and lost < expected * 1.3 and most_bodies >= 5, "%.0f kJ, %.3f m³ thrown off (%.3f expected), %d bodies" % [energy / 1000.0, lost, expected, most_bodies])
		await _shot("53_wall_struck_%d.png" % int(setting[1]))
		rock.queue_free()
		await _frames(60)
	# The wall is a shield. A thrown chunk stops in it and sinks out of it to its foot; a boulder goes
	# through it, slowed; a chunk coming in at 45 degrees is turned aside along its face.
	var chunk := await _rock_at_wall(world, wall, half, 0.8, 50.0, 27.0, 0.0)
	var foot: Vector3 = chunk["landed"]
	_check("a chunk thrown at a wall of water held stops in it and sinks out of it to its foot", chunk["side"] == "" and foot.is_finite() and foot.z > front - 0.4 and foot.z < back + 0.4, "came out its %s at %.1f m/s; landed %.2f m past its face (back at %.2f)" % [chunk["side"], (chunk["after"] as Vector3).length(), foot.z - front, back - front] if chunk["side"] != "" else "landed %.2f m past its face (back at %.2f)" % [foot.z - front, back - front])
	var boulder := await _rock_at_wall(world, wall, half, 2.4, 3000.0, 7.9, 0.0)
	var kept := (boulder["after"] as Vector3).length() / maxf((boulder["before"] as Vector3).length(), 0.01)
	_check("a boulder thrown at a wall of water goes through it, slowed", boulder["side"] == "back" and kept > 0.3 and kept < 0.9, "out its %s, %.0f%% of its speed kept" % [boulder["side"], kept * 100.0])
	var turned := await _rock_at_wall(world, wall, half, 0.8, 50.0, 27.0, 45.0)
	var into: Vector3 = turned["before"]
	var out: Vector3 = turned["after"]
	_check("a chunk thrown at a wall of water at 45 degrees is turned aside along its face", out.z < into.z * 0.25 and out.x > into.x * 0.3, "across it %.1f -> %.1f m/s, along it %.1f -> %.1f m/s (%s)" % [into.z, out.z, into.x, out.x, turned["side"] if turned["side"] != "" else "stopped across it, sank"])
	_check("rocks striking a wall of water lose and make no water", absf(world.total_water_volume() - total) < 1e-4, "%.5f -> %.5f m³" % [total, world.total_water_volume()])
	# Giant water thrown at it, away from its middle.
	var aim := center + Vector3(-0.6 * half.x, -0.4 * half.y, 0.0)
	var from_big := Vector3(aim.x, aim.y + 0.5, front - 10.0)
	var big := LiquidShell.create(5.0, from_big)
	liquids.add_big(big)
	big.release(Ballistics.launch_velocity(from_big, aim, 19.5, LiquidBody.gravity()))
	total += 5.0
	var deepest := -INF
	var past := 0
	for i in 100:
		await physics_frame
		if not is_instance_valid(big) or big.is_discarded():
			continue
		deepest = maxf(deepest, big.get_center().z)
		for p in big._pos:
			if p.z > back:
				past += 1
	_check("giant water thrown at a wall of water off its middle stops at its face and drains into it", deepest < front and past == 0 and (not is_instance_valid(big) or big.is_discarded()), "its middle got to %.2f m from the face (into it if > 0), %d points behind it" % [deepest - front, past])
	# A wave running at it.
	var before := wall.get_volume()
	# (Behind its middle: what runs round or under its rounded ends spreads in behind it a little.)
	var wave_behind := await _wave_at_wall(world, front, back, center.x, half.x * 0.6)
	total += 5.0
	_check("a wave running at a wall of water goes into it, none of it behind the wall", wave_behind < 0.1 and wall.get_volume() - before > 3.0, "the wall took %.2f of 5 m³, %.3f m³ behind it at most" % [wall.get_volume() - before, wave_behind])
	# Lifted.
	await _aim_at(home + Vector3(0.0, 9.0, -12.0))
	await _frames(90)
	lowest = INF
	for p in wall._pos:
		lowest = minf(lowest, p.y)
	before = wall.get_volume()
	wave_behind = await _wave_at_wall(world, front, back, center.x, half.x * 0.6)
	total += 5.0
	_check("aiming up lifts the wall of water off the ground, and a wave runs under it", lowest - ground > 0.5 and wave_behind > 1.0, "lowest point %.2f m over the ground, %.2f m³ of the wave behind it, the wall took %.2f m³" % [lowest - ground, wave_behind, wall.get_volume() - before])
	await _aim_at(home + Vector3(0.0, 1.2, -25.0))
	for i in 60:
		if liquids.body_count() == 0 and world.drops.count() == 0 and liquids.get_big().size() <= 1:
			break
		await _frames(10)
	_check("a wall of water taking in what comes at it loses and makes no water", absf(world.total_water_volume() - total) < 1e-4, "%.5f -> %.5f m³" % [total, world.total_water_volume()])
	await _pick_technique(WaterBendingAbility.BALL)
	await _tap(&"switch_element")
	await _frames(2)
	dummy.set_spawn(dummy_spawn, dummy_yaw)
	world.reset_arena()
	await _frames(5)


## A rock (a cube of `size` m, `mass` kg) thrown at `speed` m/s at the wall held (`half`: its half size)
## at `angle` degrees to its face (towards +x), at its middle's height, 0.6 of its half width off its
## middle. Weightless while it crosses, so only the water acts on it; once out, or stopped across the
## face, it falls. Returns its velocity as it reached the face ("before"), and as it came out ("after";
## its velocity when it stopped across the face otherwise), the side it came out of ("back", "front",
## "end"; "" if it stopped in it), and where it lay on the ground ("landed", INF if it didn't).
func _rock_at_wall(world: World, wall: LiquidShell, half: Vector3, size: float, mass: float, speed: float, angle: float) -> Dictionary:
	var center := wall.get_center()
	var front := center.z - half.z
	var back := center.z + half.z
	var rock := Rock.new()
	rock.build(Vector3.ONE * size, 7, mass)
	world.spawn(rock, rock.kind)
	var way := Vector3(sin(deg_to_rad(angle)), 0.0, cos(deg_to_rad(angle)))
	var target := Vector3(center.x + 0.6 * half.x, center.y, front)
	rock.global_position = target - way * (6.0 + size)
	rock.reset_physics_interpolation()
	rock.gravity_scale = 0.0
	rock.linear_velocity = way * speed
	var r := size * 0.5
	var found := {"before": Vector3.ZERO, "after": Vector3.ZERO, "side": "", "landed": Vector3.INF}
	var reached := false
	var falling := false
	for i in 240:
		await physics_frame
		var p := rock.global_position
		var v := rock.linear_velocity
		if not reached:
			if p.z + r >= front - 0.05:
				reached = true
				found["before"] = v
			continue
		if not falling:
			var side := ""
			if p.z - r > back + 0.2:
				side = "back"
			elif p.z + r < front - 0.3:
				side = "front"
			elif absf(p.x - center.x) > half.x + r + 0.2:
				side = "end"
			if side != "" or absf(v.z) < 0.5:
				found["side"] = side
				found["after"] = v
				falling = true
				rock.gravity_scale = 1.0
				if side != "":
					break
			continue
		if p.y - r < world.water.top_at(p) + 0.2:
			found["landed"] = p
			break
	rock.queue_free()
	await _frames(30)
	return found


## A wave of 5 m³ sent at a wall from 10 m in front of its face (`front`, its back `back`, along +z);
## followed for 4 s. Returns the most of its water at once behind the wall within `reach` m of `x`.
func _wave_at_wall(world: World, front: float, back: float, x: float, reach: float) -> float:
	var at := Vector3(x, 0.0, front - 10.0)
	var ground := world.water.top_at(at)
	var direction := Vector3(0.0, 0.0, 1.0)
	var wave := WaterWave.create(world.water, Vector3(at.x, ground, at.z), direction)
	world.liquids.add_big(wave)
	var feeding := LiquidShell.create(5.0, Vector3(at.x, ground + 2.0, at.z))
	world.liquids.add_big(feeding)
	feeding.feed_wave = wave
	feeding.release(direction * WaterWave.SPEED + Vector3.DOWN * 4.0)
	var most := 0.0
	for i in 240:
		await physics_frame
		if not is_instance_valid(wave) or wave.is_discarded() or wave.is_lying():
			continue
		var behind := 0.0
		for j in wave._width:
			for k in wave._length:
				var h: float = wave._h[j * wave._length + k]
				var cell := wave._cell_position(k, j)
				if h > WaterWave.DRY and cell.z > back and absf(cell.x - x) < reach:
					behind += h * wave._cell * wave._cell
		most = maxf(most, behind)
	return most


## Waits until no water is in the air or held as giant water or a wave (or `seconds` pass).
func _wait_for_water_to_settle(world: World, seconds: float) -> void:
	var waited := 0.0
	while waited < seconds and (world.liquids.body_count() > 0 or not world.liquids.get_big().is_empty() or world.drops.count() > 0):
		await _frames(10)
		waited += 10.0 / 60.0


## The training dummy set to bend (from the pause menu) wakes its magic and throws at the player
## standing still: earth from where it stands, water from the edge of the pond (it moves there), and
## its throws hit. Set to stand still, it goes back to its post and its magic sleeps again. Not a drop
## is lost.
func _test_dummy_bending() -> void:
	var world: World = main.world
	world.reset_arena()
	await _frames(5)
	await _teleport(home, 0.0)
	var dummy_magic := dummy.magic as ElementalMagic
	var post := dummy.spawn_position
	var total := world.total_water_volume()
	var hits := [0]
	var count_hit := func(_hit: Hit) -> void: hits[0] += 1
	player.damaged.connect(count_hit)
	var thrown := [0]
	var count_throw := func(kind: StringName, _at: Vector3, _details: Dictionary) -> void:
		if kind == &"rock_thrown" or kind == &"water_thrown":
			thrown[0] += 1
	world.effect_requested.connect(count_throw)
	_check("the dummy's magic sleeps until it is set to bend", dummy_magic != null and dummy_magic.dormant)
	# (Large water is thrown as a ball or sent as a wave, which never hurts: only throws are counted.)
	for setting: Array in [[TrainingDummyController.Attacks.EARTH, "earth", TrainingDummyController.Sizes.SMALL], [TrainingDummyController.Attacks.WATER, "water", TrainingDummyController.Sizes.SMALL], [TrainingDummyController.Attacks.WATER, "large water", TrainingDummyController.Sizes.LARGE]]:
		hits[0] = 0
		thrown[0] = 0
		hud.choose_dummy_attacks(setting[0], setting[2])
		await _frames(5)
		var at := dummy.global_position
		# (Long enough for a second attack if something knocks it about during the first.)
		for i in 480:
			await physics_frame
			if player.is_dead:
				player.reset_to_spawn()
			if i == 200:
				await _shot("50_dummy_throws_%s.png" % setting[1].replace(" ", "_"))
		var large: bool = setting[2] == TrainingDummyController.Sizes.LARGE
		_check("the dummy set to throw %s throws it at the player%s" % [setting[1], "" if large else " and hits"], thrown[0] >= 1 and (large or hits[0] >= 1), "%d thrown, %d hits in 8 s (standing at %s)" % [thrown[0], hits[0], at])
	_check("for water the dummy stands by the pond", dummy.global_position.distance_to(Vector3(Arena.POND_CENTER.x, 0.0, Arena.POND_CENTER.y)) < 12.0, "at %s" % dummy.global_position)
	hud.choose_dummy_attacks(TrainingDummyController.Attacks.OFF, TrainingDummyController.Sizes.SMALL)
	await _frames(5)
	_check("set to stand still, the dummy goes back to its post and its magic sleeps", dummy.global_position.distance_to(post) < 0.3 and dummy_magic.dormant, "at %s" % dummy.global_position)
	player.damaged.disconnect(count_hit)
	world.effect_requested.disconnect(count_throw)
	await _wait_for_water_to_settle(world, 8.0)
	_check("the dummy's attacks lose and make no water", absf(world.total_water_volume() - total) < 1e-4, "%.5f -> %.5f m³" % [total, world.total_water_volume()])
	world.reset_arena()
	await _frames(5)


## The stone cistern cut free takes its water with it. Lifted level, the water stays in it; tipped
## past its rim, it pours out over the lowest point of the rim; upside down, it empties. Water
## poured into it stays there, and put back into the ground it leaves its water in the hollow.
## Not a drop is lost.
func _test_water_carried() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var water: WaterField = world.water
	var total := world.total_water_volume()
	var half := Arena.CISTERN_HALF
	var tank_box := AABB(Vector3(Arena.CISTERN_CENTER.x - half, -1.0, Arena.CISTERN_CENTER.y - half), Vector3(half * 2.0, 4.0, half * 2.0))
	var in_tank := water.volume_in(tank_box)
	var wall_top := Vector3(Arena.CISTERN_CENTER.x - half + Arena.CISTERN_WALL * 0.5, Arena.CISTERN_TOP, Arena.CISTERN_CENTER.y)
	var outcrop := terrain.find_outcrop(wall_top, Vector3.UP)
	_check("the cistern can be cut free whole", outcrop != null and outcrop.cut_height < Arena.CISTERN_FLOOR, "outcrop %s" % outcrop)
	if outcrop == null:
		return
	var piece := terrain.sever(outcrop)
	var tank := Rock.new()
	tank.build_from_piece(piece)
	tank.position = piece.center
	world.spawn(tank, tank.kind)
	tank.reset_physics_interpolation()
	var started := Time.get_ticks_usec()
	world.lift_water_with(tank)
	var lift_ms := (Time.get_ticks_usec() - started) / 1000.0
	var held := tank.get_held_water()
	_check("cut free, the cistern takes its water with it", tank.water_pocket != null and held > in_tank * 0.97 and absf(world.total_water_volume() - total) < 1e-4, "holds %.3f of the %.3f m³ in it, found in %.1f ms" % [held, in_tank, lift_ms])
	if tank.water_pocket == null:
		return
	var matter := tank.get_matter_mass()
	# Raised 3 m as magic raises it, then carried level.
	tank.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	tank.freeze = true
	var start := tank.global_transform
	for i in 90:
		tank.global_position = start.origin + Vector3.UP * 3.0 * smoothstep(0.0, 1.0, float(i + 1) / 90.0)
		await physics_frame
	await _frames(30)
	var surface := tank.water_pocket.surface_height()
	var left := water.depth_at(_cistern_point())
	_check("lifted, the water goes up in it and none is left behind or spilt", absf(tank.get_held_water() - held) < 1e-4 and world.liquids.parcel_count() == 0 and absf(surface - (Arena.CISTERN_LEVEL + 3.0)) < 0.12 and left < 0.02, "holds %.3f m³, surface at %.2f m, %.3f m left on the ground" % [tank.get_held_water(), surface, left])
	_check("the water it holds adds to its weight", absf(tank.mass - (matter + held * WaterField.DENSITY)) < 1.0, "%.0f kg of stone, %.0f kg in all" % [matter, tank.mass])
	# Carried 1 m to the side and back, then stopped: the water sloshes from wall to wall, and
	# none spills.
	var lifted := tank.global_position
	for i in 120:
		tank.global_position = lifted + Vector3.RIGHT * sin(PI * smoothstep(0.0, 1.0, float(i + 1) / 120.0))
		await physics_frame
	var highest_wave := 0.0
	var swings := 0
	var last_sign := 0.0
	var inside := half - Arena.CISTERN_WALL - 0.2
	var east := Vector3(Arena.CISTERN_CENTER.x + inside, 0.0, Arena.CISTERN_CENTER.y)
	var west := Vector3(Arena.CISTERN_CENTER.x - inside, 0.0, Arena.CISTERN_CENTER.y)
	for i in 150:
		await physics_frame
		# Half the difference between the water's height at its east and west walls.
		var height := (tank.water_pocket.surface_at(east) - tank.water_pocket.surface_at(west)) * 0.5
		highest_wave = maxf(highest_wave, absf(height))
		if absf(height) > 0.01 and signf(height) != last_sign:
			swings += 1
			last_sign = signf(height)
	_check("carried and stopped, the water sloshes from wall to wall, and none spills", highest_wave > 0.03 and swings >= 2 and absf(tank.get_held_water() - held) < 1e-4, "waves up to %.3f m at the walls, %d swings, holds %.3f m³" % [highest_wave, swings, tank.get_held_water()])
	await _teleport(Vector3(Arena.CISTERN_CENTER.x + 6.0, 0.0, Arena.CISTERN_CENTER.y + 5.0), atan2(-6.0, -5.0) + PI)
	await _shot("29_cistern_lifted.png")
	# Tipped a little (less than it takes for the water to reach the rim), then further.
	var middle := start.origin + Vector3.UP * 3.0
	for i in 30:
		tank.global_transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(6.0) * float(i + 1) / 30.0), middle)
		await physics_frame
	await _frames(20)
	_check("tipped a little, it still holds all its water", absf(tank.get_held_water() - held) < 1e-4 and world.liquids.parcel_count() == 0, "holds %.3f m³" % tank.get_held_water())
	var parcels := 0
	var landed := PackedFloat32Array()
	var listener := func(_at: Vector3, volume: float) -> void:
		landed.append(volume)
	world.liquids.landed.connect(listener)
	for i in 40:
		tank.global_transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(6.0 + 29.0 * float(i + 1) / 40.0)), middle)
		await physics_frame
		parcels = maxi(parcels, world.liquids.parcel_count())
		if i == 30:
			await _shot("30_cistern_pour_starts.png")
	# (It pours as the water reaches the low side and slops over it, at the rate of a weir: give it
	# a moment.)
	for i in 40:
		await physics_frame
		parcels = maxi(parcels, world.liquids.parcel_count())
	var pour := Vector3.INF
	for body in world.liquids.get_bodies():
		if body.poured_from == tank and body.get_parcel_count() > 0:
			pour = body.get_parcel_position(0)
			break
	await _shot("30_cistern_pour_falls.png")
	var tipped := tank.get_held_water()
	# Turned about the z axis by a positive angle, its -x side goes down: it pours out there.
	_check("tipped past its rim, the water pours out over its low side", tipped < held * 0.8 and tipped > held * 0.2 and parcels > 0 and pour.x < middle.x - 1.0, "holds %.3f of %.3f m³, %d parcels in the air at most, pouring from %s" % [tipped, held, parcels, pour])
	await _frames(60)
	world.liquids.landed.disconnect(listener)
	var poured := held - tank.get_held_water() # (Over the same time as the landings.)
	var largest := 0.0
	for volume in landed:
		largest = maxf(largest, volume)
	_check("the pour lands as a continuous series of small splashes", landed.size() >= 30 and largest < poured * 0.05, "%d landings, the largest %.3f m³ of %.3f m³ poured" % [landed.size(), largest, poured])
	_check("no water is lost pouring out", absf(world.total_water_volume() - total) < 1e-4, "%.6f -> %.6f m³" % [total, world.total_water_volume()])
	for i in 30:
		tank.global_transform = Transform3D(Basis(Vector3.BACK, deg_to_rad(35.0 + 145.0 * float(i + 1) / 30.0)), middle)
		await physics_frame
	await _frames(180)
	_check("upside down, it empties", tank.get_held_water() < 0.01 and not tank.water_pocket.visible, "holds %.4f m³" % tank.get_held_water())
	# Upright again, water poured into it stays there.
	for i in 30:
		tank.global_transform = Transform3D(Basis(Vector3.BACK, PI * (1.0 - float(i + 1) / 30.0)), middle)
		await physics_frame
	await _frames(60)
	world.liquids.spawn(water.take(_pond_point(0.0), 0.8, 0.4), middle + Vector3.UP * 2.5)
	await _frames(60)
	_check("water poured into it stays there", absf(tank.get_held_water() - 0.4) < 1e-4, "holds %.4f m³" % tank.get_held_water())
	_check("still no water lost", absf(world.total_water_volume() - total) < 1e-4, "%.6f -> %.6f m³" % [total, world.total_water_volume()])
	# Put back where it stood and settled into the ground, it leaves its water in the hollow there.
	for i in 60:
		tank.global_transform = Transform3D(Basis.IDENTITY, middle.lerp(start.origin, float(i + 1) / 60.0))
		await physics_frame
	await _frames(10)
	var settled := world.settle_rock(tank)
	await _frames(120)
	var kept := water.volume_in(tank_box)
	_check("settled back into the ground, its water stays in the hollow it leaves", settled and kept > 0.38 and absf(world.total_water_volume() - total) < 1e-4, "settled %s, %.3f m³ in the cistern, total %.6f -> %.6f m³" % [settled, kept, total, world.total_water_volume()])


## The water held in a rock is simulated (WaterPocket, TankWater). In the cistern cut free and lying
## still, it falls asleep (it costs nothing). Someone standing in it wades, and its level rises
## round them; a rock dropped in raises it too and makes waves; water bending draws water out of
## it; a hard swing slops some over the side, and once the rock stops, its water falls asleep
## again. Broken, the rock splashes its water out, and the reset puts it all back. Not a drop is
## lost or made through any of it.
func _test_tank_water() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var total := world.total_water_volume()
	var tank := _cut_cistern_free()
	if tank == null or tank.water_pocket == null:
		_check("the cistern can be cut free with its water", false)
		return
	tank.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	tank.freeze = true
	var pocket := tank.water_pocket
	var c := Vector3(Arena.CISTERN_CENTER.x, 0.0, Arena.CISTERN_CENTER.y)
	# Points inside its walls, about 0.9 m in from them (the first away from where bodies go).
	var inside := Arena.CISTERN_HALF - Arena.CISTERN_WALL - 0.5
	var probes: Array[Vector3] = [c + Vector3(-inside, 0.0, -inside), c + Vector3(inside, 0.0, -inside), c + Vector3(-inside, 0.0, inside), c + Vector3(inside, 0.0, inside)]
	var lost := 0.0
	var waited := await _until_still(pocket, 600)
	_check("lying still, the water in a rock falls asleep", pocket.is_still(), "asleep after %d frames" % waited)
	# Someone standing in it.
	var level := pocket.surface_at(probes[0])
	await _teleport(Vector3(c.x + 0.6, Arena.CISTERN_FLOOR + 0.3, c.z + 0.9), 0.0)
	waited = await _until_still(pocket, 600)
	var risen := pocket.surface_at(probes[0]) - level
	_check("someone standing in it wades, and the level rises round them, the water asleep", player.get_submersion() > 0.5 and not player.is_swimming() and risen > 0.01 and pocket.is_still(), "in it %.2f m deep, the level up %.3f m, asleep %s (%d frames)" % [player.get_submersion(), risen, pocket.is_still(), waited])
	await _teleport(home, 0.0)
	await _until_still(pocket, 600)
	lost = maxf(lost, absf(world.total_water_volume() - total))
	# A rock dropped in.
	level = pocket.surface_at(probes[0])
	var stone := Rock.new()
	stone.build(Vector3(0.8, 1.4, 0.8), 3, 700.0)
	stone.position = c + Vector3(0.4, 3.5, 0.3)
	world.spawn(stone, stone.kind)
	stone.reset_physics_interpolation()
	var waves := 0.0
	for i in 120:
		await physics_frame
		var low := INF
		var high := -INF
		for p in probes:
			low = minf(low, pocket.surface_at(p))
			high = maxf(high, pocket.surface_at(p))
		waves = maxf(waves, high - low)
	waited = await _until_still(pocket, 900)
	risen = pocket.surface_at(probes[0]) - level
	_check("a rock dropped in makes waves, and raises the level", waves > 0.04 and risen > 0.015 and pocket.is_still(), "waves %.3f m high between its corners, the level up %.3f m, asleep %d frames later" % [waves, risen, waited])
	stone.queue_free()
	await _until_still(pocket, 600)
	lost = maxf(lost, absf(world.total_water_volume() - total))
	# Water bending draws water out of it.
	var middle := tank.global_transform * pocket._centroid
	await _teleport(Vector3(middle.x + 1.75, Arena.CISTERN_TOP + 0.05, middle.z), PI * 0.5)
	await _tap(&"switch_element")
	await _frames(2)
	await _pick_technique(WaterBendingAbility.BALL)
	var bending := magic.abilities[0] as WaterBendingAbility
	if bending != null:
		magic.energy = magic.max_energy
		var held := pocket.held_volume()
		bending.draw_volume = 0.5
		await _aim_at(Vector3(middle.x - 0.3, pocket.surface_height(), middle.z))
		var preview := magic.get_target_preview()
		await _click()
		await _until_drawn(bending)
		var drawn := bending.shell.get_volume() if bending.shell != null else 0.0
		_check("aiming at the water in a rock, water bending draws it out of it", preview.get("kind") == &"water" and preview.get("valid", false) and drawn > 0.1 and absf(held - pocket.held_volume() - drawn) < 1e-4 and absf(world.total_water_volume() - total) < 1e-4, "preview %s '%s', %.3f m³ drawn, the rock %.3f -> %.3f m³, the world's water off by %.6f m³" % [preview.get("kind"), preview.get("reason", ""), drawn, held, pocket.held_volume(), world.total_water_volume() - total])
	await _tap(&"switch_element") # (Back to earth: the water held is let go, into the rock.)
	await _frames(2)
	await _teleport(home, 0.0)
	await _frames(60)
	lost = maxf(lost, absf(world.total_water_volume() - total))
	# Lifted, then swung hard (2 m in 2/3 s) and stopped: a wave slops over the side.
	var start := tank.global_position
	for i in 90:
		tank.global_position = start + Vector3.UP * 3.0 * smoothstep(0.0, 1.0, float(i + 1) / 90.0)
		await physics_frame
	await _frames(30)
	var lifted := tank.global_position
	var before := pocket.held_volume()
	for i in 40:
		tank.global_position = lifted + Vector3.RIGHT * 2.0 * smoothstep(0.0, 1.0, float(i + 1) / 40.0)
		await physics_frame
		lost = maxf(lost, absf(world.total_water_volume() - total))
	for i in 120:
		await physics_frame
		lost = maxf(lost, absf(world.total_water_volume() - total))
	var spilt := before - pocket.held_volume()
	waited = await _until_still(pocket, 900)
	_check("swung hard and stopped, a wave slops over the side, then its water falls asleep", spilt > 0.01 and spilt < before * 0.5 and pocket.is_still(), "spilt %.3f of %.3f m³, asleep %d frames later" % [spilt, before, waited])
	# Broken, the rock splashes what it holds out where it was.
	var breakage: Breakage = world.breakage
	var outcome := breakage.strike(tank, Impact.create(2.5 * breakage.strength_of(tank) * tank.mass, tank.global_position + Vector3.UP * 0.5, Vector3.DOWN))
	await _until_broken(breakage)
	await _frames(5)
	lost = maxf(lost, absf(world.total_water_volume() - total))
	_check("broken, the rock splashes its water out", outcome >= Breakage.Outcome.SPLIT and not is_instance_valid(tank), "outcome %d" % outcome)
	_check("not a drop lost or made with water in a rock: wading, a rock in it, bending, spilling, breaking", lost < 1e-4, "%.6f m³ off at worst" % lost)
	main.world.reset_arena()
	await _frames(5)
	_check("the reset puts it all back", absf(world.total_water_volume() - total) < 1e-4 and world.water_pockets.is_empty(), "%.6f -> %.6f m³, %d rocks holding water" % [total, world.total_water_volume(), world.water_pockets.size()])


## A rock collides as one convex hull, unless that hull would close over a hollow worth getting
## into: then as convex parts (ConvexParts). Solid lumps, even rough ones, keep their one hull; a
## bowl and the stone cistern are split, and a stone dropped into the cistern lands on its floor,
## and someone can stand in it.
func _test_hollow_rocks() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var split_lumps := 0
	var test_ms := 0.0
	var mesh_ms := 0.0
	for k in 8:
		var r := 0.3 + 0.2 * k
		var started := Time.get_ticks_usec()
		var lump := TerrainPiece.from_shape(func(p: Vector3) -> float:
			return r - p.length() + 0.06 * sin(p.x * 9.0) * cos(p.z * 7.0), AABB(-Vector3.ONE * r, Vector3.ONE * r * 2.0), 0.1, TerrainMaterials.STONE)
		mesh_ms += (Time.get_ticks_usec() - started) / 1000.0
		started = Time.get_ticks_usec()
		ConvexParts.split(lump.grid, lump.mesh.get_faces(), lump.center)
		test_ms += (Time.get_ticks_usec() - started) / 1000.0
		if not lump.parts.is_empty():
			split_lumps += 1
	_check("solid lumps keep their one hull, and finding that out costs little next to building them", split_lumps == 0 and test_ms < mesh_ms * 0.15, "%d of 8 split, %.1f ms to test, %.1f ms to build" % [split_lumps, test_ms, mesh_ms])
	var bowl := TerrainPiece.from_shape(func(p: Vector3) -> float:
		return minf(0.8 - p.length(), p.length() - 0.55) if p.y < 0.2 else 0.2 - p.y, AABB(Vector3(-0.9, -0.9, -0.9), Vector3(1.8, 1.2, 1.8)), 0.1, TerrainMaterials.STONE)
	_check("a bowl collides as several convex parts", bowl != null and bowl.parts.size() >= 3 and bowl.parts.size() <= ConvexParts.MAX_PARTS, "%d parts" % (bowl.parts.size() if bowl else 0))
	# L-shaped rocks: along the grid's lines the inside corner has matter on one side only, but the
	# hull fills it. Seen from above, from the side (a step), turned, and a block with a corner cut out.
	var box_at := func(p: Vector3, c: Vector3, h: Vector3) -> float:
		var q := h - (p - c).abs()
		return minf(q.x, minf(q.y, q.z))
	var ell := func(p: Vector3) -> float:
		return maxf(box_at.call(p, Vector3(0, 0, -0.6), Vector3(1, 0.5, 0.4)), box_at.call(p, Vector3(-0.6, 0, 0), Vector3(0.4, 0.5, 1)))
	var turned := Basis(Vector3.UP, deg_to_rad(30.0))
	var shapes_l := [
		["L", ell, Vector3(0.3, 0.0, 0.3)],
		["step", func(p: Vector3) -> float: return ell.call(Vector3(p.x, p.z, p.y)), Vector3(0.3, 0.3, 0.0)],
		["turned L", func(p: Vector3) -> float: return ell.call(turned.inverse() * p), turned * Vector3(0.3, 0.0, 0.3)],
		["block without a corner", func(p: Vector3) -> float:
			return minf(box_at.call(p, Vector3.ZERO, Vector3.ONE * 0.8), -box_at.call(p, Vector3.ONE * 0.4, Vector3.ONE * 0.4)), Vector3.ONE * 0.2],
	]
	var filled := PackedStringArray()
	var l_space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	for shape_l: Array in shapes_l:
		var l_piece := TerrainPiece.from_shape(shape_l[1], AABB(-Vector3.ONE * 1.1, Vector3.ONE * 2.2), 0.1, TerrainMaterials.STONE)
		var l_rock := Rock.new()
		l_rock.build_from_piece(l_piece)
		l_rock.freeze = true
		l_rock.position = Vector3(30.0, 20.0, 30.0) + l_piece.center
		world.spawn(l_rock, l_rock.kind)
		await _frames(2)
		var l_query := PhysicsPointQueryParameters3D.new()
		l_query.collision_mask = PhysicsLayers.OBJECTS
		l_query.position = Vector3(30.0, 20.0, 30.0) + shape_l[2]
		if l_piece.parts.size() < 2 or not l_space.intersect_point(l_query, 1).is_empty():
			filled.append("%s (%d parts)" % [shape_l[0], l_piece.parts.size()])
		l_rock.queue_free()
	_check("an L-shaped rock's inside corner is open in its collision shapes", filled.is_empty(), "filled: %s" % [filled])
	var half := Arena.CISTERN_HALF
	var wall_top := Vector3(Arena.CISTERN_CENTER.x - half + Arena.CISTERN_WALL * 0.5, Arena.CISTERN_TOP, Arena.CISTERN_CENTER.y)
	var outcrop := terrain.find_outcrop(wall_top, Vector3.UP)
	var piece := terrain.sever(outcrop) if outcrop != null else null
	if piece == null:
		_check("the cistern can be cut free", false)
		return
	var tank := Rock.new()
	tank.build_from_piece(piece)
	tank.position = piece.center
	world.spawn(tank, tank.kind)
	tank.reset_physics_interpolation()
	world.lift_water_with(tank)
	var shapes := 0
	for child in tank.get_children():
		if child is CollisionShape3D:
			shapes += 1
	_check("the cistern cut free collides as its floor and four walls", piece.parts.size() == 5 and shapes == 5, "%d parts, %d shapes" % [piece.parts.size(), shapes])
	await _frames(20)
	var stone := Rock.new()
	stone.build(Vector3(0.5, 0.4, 0.5), 3, 150.0) # (A stone's weight: lighter than water, it would float.)
	stone.position = Vector3(Arena.CISTERN_CENTER.x, 4.0, Arena.CISTERN_CENTER.y)
	world.spawn(stone, stone.kind)
	stone.reset_physics_interpolation()
	await _frames(120)
	var at := stone.global_position
	var off_center := Vector2(at.x - Arena.CISTERN_CENTER.x, at.z - Arena.CISTERN_CENTER.y).length()
	_check("a stone dropped into it lands on its floor, inside the walls", at.y < Arena.CISTERN_FLOOR + 0.5 and off_center < half - Arena.CISTERN_WALL, "at %s" % at)
	await _teleport(Vector3(Arena.CISTERN_CENTER.x + 0.8, Arena.CISTERN_FLOOR + 0.3, Arena.CISTERN_CENTER.y + 0.8), 0.0)
	await _frames(40)
	_check("someone can stand in it", player.is_on_floor() and player.global_position.y < Arena.CISTERN_FLOOR + 0.2, "at %s" % player.global_position)
	await _teleport(home, 0.0)


## A rock's grid holds little air around its matter, so a dent's rim used to reach the grid's edge,
## where the mesh was left open (the dented spot could be seen through). Dented anywhere, the
## cistern cut free keeps a closed surface, its rims keep the matter the dents took (unless the dent
## goes through a wall), and denting costs little next to rebuilding the mesh.
func _test_dented_rock_closed() -> void:
	var c := Vector3(Arena.CISTERN_CENTER.x, 0.0, Arena.CISTERN_CENTER.y)
	var half := Arena.CISTERN_HALF
	var top := Arena.CISTERN_TOP
	var dents := [
		["outer wall", c + Vector3(-half, 0.6, 0.0), Vector3.RIGHT, 0.6, 0.25],
		["outer wall, deep", c + Vector3(-half, 0.6, 0.0), Vector3.RIGHT, 0.9, 0.9],
		["wall top", c + Vector3(-half + 0.35, top, 0.0), Vector3.DOWN, 0.5, 0.4],
		["wall top, wide", c + Vector3(-half + 0.35, top, 0.0), Vector3.DOWN, 1.2, 0.6],
		["inner wall", c + Vector3(-half + Arena.CISTERN_WALL, 0.8, 0.0), Vector3.LEFT, 0.6, 0.3],
		["inner floor", c + Vector3(0.0, Arena.CISTERN_FLOOR, 0.0), Vector3.DOWN, 0.8, 0.3],
		["underside", c + Vector3(0.5, -0.6, 0.3), Vector3.UP, 0.8, 0.3],
		["outer corner", c + Vector3(-half, 0.6, -half), Vector3(1.0, 0.0, 1.0).normalized(), 0.7, 0.4],
	]
	var problems := PackedStringArray()
	var lost := PackedStringArray()
	var press_ms := 0.0
	var mesh_ms := 0.0
	var piece: TerrainPiece = null
	for k in dents.size():
		var dent: Array = dents[k]
		if piece == null or k % 2 == 0:
			main.world.reset_arena()
			await _frames(3)
			var outcrop := terrain.find_outcrop(Vector3(c.x - half + Arena.CISTERN_WALL * 0.5, top, c.z), Vector3.UP)
			piece = terrain.sever(outcrop) if outcrop != null else null
			if piece == null:
				_check("the cistern can be cut free to dent it", false)
				return
		var started := Time.get_ticks_usec()
		var result := Fracture.press_loose(piece.grid, dent[1], dent[2], dent[3], dent[4])
		press_ms += (Time.get_ticks_usec() - started) / 1000.0
		piece.grid_changed()
		started = Time.get_ticks_usec()
		piece.build_mesh()
		mesh_ms += (Time.get_ticks_usec() - started) / 1000.0
		var open := _open_edges(piece.mesh)
		var border := _solid_border_points(piece.grid)
		if open > 0 or border > 0 or (result["changed"] as PackedInt32Array).is_empty():
			problems.append("%s: %d open edges, %d solid edge points" % [dent[0], open, border])
		if k != 1 and float(result["added"]) < float(result["removed"]) * 0.8:
			lost.append("%s: %.2f of %.2f m³" % [dent[0], result["added"], result["removed"]])
	_check("a dented rock's surface stays closed wherever it is dented", problems.is_empty(), "; ".join(problems))
	_check("a dent's rim holds what it took", lost.is_empty(), "; ".join(lost))
	_check("denting a rock (room made for it included) costs little next to rebuilding its mesh", press_ms < mesh_ms * 0.5, "%.1f ms to press %d dents, %.1f ms to mesh them" % [press_ms, dents.size(), mesh_ms])
	var size_before := piece.grid.size
	Fracture.press_loose(piece.grid, c + Vector3(0.5, -0.6, -0.3), Vector3.UP, 0.4, 0.1)
	_check("a dent that doesn't reach the grid's edge leaves the grid as it was", piece.grid.size == size_before, "%s -> %s" % [size_before, piece.grid.size])
	main.world.reset_arena()
	await _frames(3)


## A dent never goes through a wall. A wide one, kept to the wall it struck, leaves the far wall of
## the cistern alone (unkept, it ate into it). Struck again and again in the same spot, the
## cistern's wall keeps at least Breakage.WALL_SKIN of it under each dent, the blow that would go
## too deep cracks it or breaks it, and before long it breaks.
func _test_dent_never_goes_through() -> void:
	var world: World = main.world
	var c := Vector3(Arena.CISTERN_CENTER.x, 0.0, Arena.CISTERN_CENTER.y)
	var half := Arena.CISTERN_HALF
	var struck := Vector3(c.x - half, 0.6, c.z)
	var far_change: Array[float] = []
	for kept in [true, false]:
		world.reset_arena()
		await _frames(3)
		var piece := terrain.sever(terrain.find_outcrop(Vector3(c.x - half + Arena.CISTERN_WALL * 0.5, Arena.CISTERN_TOP, c.z), Vector3.UP))
		if piece == null:
			_check("the cistern can be cut free to dent it", false)
			return
		var before := _far_wall_matter(piece.grid)
		var under := Fracture.matter_under(piece.grid, struck, Vector3.RIGHT, 4.0)
		var limit: float = under.x + under.y + piece.grid.spacing if kept else INF
		Fracture.press_loose(piece.grid, struck, Vector3.RIGHT, 1.8, 0.25, limit)
		far_change.append(absf(_far_wall_matter(piece.grid) - before))
	_check("a wide dent kept to the wall it struck leaves the far wall alone (unkept, it eats into it)", far_change[0] < 0.01 and far_change[1] > 0.05, "far wall changed by %.3f kept, %.3f unkept (cells)" % far_change)

	world.reset_arena()
	await _frames(3)
	var piece := terrain.sever(terrain.find_outcrop(Vector3(c.x - half + Arena.CISTERN_WALL * 0.5, Arena.CISTERN_TOP, c.z), Vector3.UP))
	var tank := Rock.new()
	tank.build_from_piece(piece)
	tank.position = piece.center
	world.spawn(tank, tank.kind)
	tank.reset_physics_interpolation()
	await _frames(20)
	var skin := Breakage.WALL_SKIN * piece.grid.spacing
	var thinnest := INF
	var outcomes := PackedStringArray()
	var broke := false
	for k in 6:
		var at := tank.global_transform * (struck - piece.center)
		var energy := 0.6 * tank.mass * world.breakage.strength_of(tank)
		var outcome := world.breakage.strike(tank, Impact.create(energy, at, (tank.global_basis * Vector3.RIGHT).normalized(), 0.3))
		outcomes.append(Breakage.Outcome.keys()[outcome])
		await _frames(10)
		if outcome >= Breakage.Outcome.SPLIT or not is_instance_valid(tank) or tank.is_breaking():
			broke = true
			break
		var left := Fracture.matter_under(tank.piece.grid, struck, Vector3.RIGHT, 4.0)
		thinnest = minf(thinnest, left.y)
	_check("struck again and again, a wall keeps its skin under each dent and then breaks", broke and thinnest >= skin - 0.05, "%s; thinnest wall left %.2f m (skin %.2f m)" % [", ".join(outcomes), thinnest, skin])
	world.reset_arena()
	await _frames(3)


## Matter (in cells) in the inner side of the cistern's east wall, the one across from its west wall.
func _far_wall_matter(grid: VoxelGrid) -> float:
	var inner := Arena.CISTERN_CENTER.x + Arena.CISTERN_HALF - Arena.CISTERN_WALL
	var total := 0.0
	for i in grid.point_count():
		var x := grid.position_of(i).x
		if x > inner - 0.5 and x < inner + 0.3 and grid.density[i] > 0.0:
			total += grid.solid_fraction(grid.density[i])
	return total


## Edges of a mesh used by only one triangle (holes in its surface), with its flat-shaded corners
## welded.
func _open_edges(mesh: ArrayMesh) -> int:
	var faces := mesh.get_faces()
	var ids := {}
	var uses := {}
	var corner: Array[int] = [0, 0, 0]
	for t in faces.size() / 3:
		for k in 3:
			var key := Vector3i((faces[t * 3 + k] * 1000.0).round())
			if not ids.has(key):
				ids[key] = ids.size()
			corner[k] = ids[key]
		for k in 3:
			var edge := Vector2i(mini(corner[k], corner[(k + 1) % 3]), maxi(corner[k], corner[(k + 1) % 3]))
			uses[edge] = int(uses.get(edge, 0)) + 1
	var open := 0
	for edge in uses:
		if uses[edge] == 1:
			open += 1
	return open


## Solid points on the outermost layers of a grid.
func _solid_border_points(grid: VoxelGrid) -> int:
	var count := 0
	var last := grid.size - Vector3i.ONE
	for i in grid.point_count():
		var p := grid.coords(i)
		if (p.x == 0 or p.y == 0 or p.z == 0 or p.x == last.x or p.y == last.y or p.z == last.z) and grid.density[i] > 0.0:
			count += 1
	return count


## The platform lifted out whole after pits were dug in its top (turned every way, two of them
## overlapping) collides with every pit open and the stone between them solid, however big the
## platform is next to the pits: stones dropped onto the pits fall into them.
func _test_pitted_platform() -> void:
	main.world.reset_arena()
	await _frames(5)
	var world: World = main.world
	var pits: Array[Vector2] = []
	for row in 3:
		for column in 3:
			pits.append(Vector2(-20.0 + 3.0 * column, -18.0 + 3.0 * row))
	pits.append(Vector2(-14.6, -14.4)) # Overlapping the pit at (-14, -15).
	for k in pits.size():
		var facing := Vector3.FORWARD.rotated(Vector3.UP, 0.37 * k)
		terrain.extract(TerrainCarve.block(Vector3(pits[k].x, 2.0, pits[k].y), Vector3.UP, facing, 1.0 + 0.05 * (k % 4), k), 0.3)
	terrain.flush()
	await _frames(3)
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var from := Vector3(-8.0, 1.0, -19.0)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.LEFT * 30.0, PhysicsLayers.WORLD))
	var outcrop := terrain.find_outcrop(hit["position"], hit["normal"], 60000.0) if not hit.is_empty() else null
	if outcrop == null:
		_check("the pitted platform can be cut free", false)
		return
	var started := Time.get_ticks_usec()
	var piece := terrain.sever(outcrop)
	var sever_ms := (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	ConvexParts.split(piece.grid, piece.mesh.get_faces(), piece.center)
	var split_ms := (Time.get_ticks_usec() - started) / 1000.0
	_check("cut free, the pitted platform collides as many convex parts, found in a fraction of the cut's time", piece.parts.size() >= 12 and piece.parts.size() <= ConvexParts.MAX_PARTS and split_ms < sever_ms * 0.4, "%d parts (%.0f kg), %.1f ms to split, %.1f ms to cut free" % [piece.parts.size(), piece.mass, split_ms, sever_ms])
	var slab := Rock.new()
	slab.build_from_piece(piece)
	slab.position = piece.center
	world.spawn(slab, slab.kind)
	slab.reset_physics_interpolation()
	await _frames(3)
	var query := PhysicsPointQueryParameters3D.new()
	query.collision_mask = PhysicsLayers.OBJECTS
	var covered: Array[int] = []
	for k in pits.size():
		query.position = Vector3(pits[k].x, 1.5, pits[k].y)
		if not space.intersect_point(query, 1).is_empty():
			covered.append(k)
	_check("every pit is open in its collision shapes", covered.is_empty(), "covered: %s" % [covered])
	var holes: Array[Vector3] = []
	for row in 2:
		for column in 2:
			# Midway between four pits, and in from the platform's edges: solid stone.
			holes.append(Vector3(-18.5 + 3.0 * column, 1.2, -16.5 + 3.0 * row))
	holes.append(Vector3(-17.0, 0.4, -15.0)) # Under the middle pit.
	holes.append(Vector3(-21.5, 1.5, -15.0)) # Near the west edge.
	var missing: Array[Vector3] = []
	for at in holes:
		query.position = at
		if space.intersect_point(query, 1).is_empty():
			missing.append(at)
	_check("the stone between and under the pits stays solid", missing.is_empty(), "no collision at %s" % [missing])
	var stones: Array[Rock] = []
	for k in [0, 4, 8, 9]:
		var stone := Rock.new()
		stone.build(Vector3(0.4, 0.35, 0.4), k)
		stone.position = Vector3(pits[k].x, 3.5, pits[k].y)
		world.spawn(stone, &"fragment")
		stones.append(stone)
	await _frames(120)
	var fell := 0
	for stone in stones:
		if stone.global_position.y < 1.75:
			fell += 1
	_check("stones dropped onto the pits fall into them", fell == stones.size(), "%d of %d" % [fell, stones.size()])
	main.world.reset_arena()
	await _frames(5)


## Earth magic aims through the water at the pond's bed; a chunk pulled out of it bursts out of the
## water with a splash, and the water fills the hole.
func _test_water_bed_extraction() -> void:
	main.world.reset_arena()
	await _frames(5)
	var water: WaterField = main.world.water
	var total := water.measure_volume()
	var splashes: Array[Dictionary] = []
	var listener := func(kind: StringName, _at: Vector3, details: Dictionary) -> void:
		if kind == &"water_splash":
			splashes.append(details)
	main.world.effect_requested.connect(listener)
	var axis := Vector2.RIGHT.rotated(Arena.POND_YAW)
	var shore := _shore_along(axis)
	var stand := shore + axis * 2.5
	await _teleport(Vector3(stand.x, 0.0, stand.y), atan2(axis.x, axis.y))
	magic.energy = magic.max_energy
	var aim := shore - axis * 1.6
	var under := Vector3(aim.x, 0.0, aim.y)
	var surface := water.level_at(under)
	var depth_before := water.depth_at(under)
	under.y = surface - depth_before
	await _aim_at(under)
	var preview := magic.get_target_preview()
	var at: Vector3 = preview.get("position", Vector3.INF)
	_check("aiming at the pond, earth magic targets its bed under the water", preview.get("kind") == &"extract" and preview.get("valid", false) and at.y < surface - 0.15, "preview %s '%s' at %s, surface %.2f" % [preview.get("kind"), preview.get("reason", ""), at, surface])
	await _click()
	await _frames(60)
	var chunk := rock_ability.rock
	var rising := false
	for details in splashes:
		rising = rising or details.get("rising", false)
	_check("a chunk pulled out of the bed bursts out of the water with a splash", chunk != null and chunk.holder == player and rising, "chunk %s, splashes %s" % [chunk, splashes])
	await _frames(60)
	var hole := Vector3(at.x, 0.0, at.z)
	_check("the water fills the hole; none is lost", water.depth_at(hole) > depth_before + 0.2 and absf(water.measure_volume() - total) < 1e-6, "depth %.2f -> %.2f m, volume %.6f -> %.6f m³" % [depth_before, water.depth_at(hole), total, water.measure_volume()])
	await _tap(&"ability_secondary")
	main.world.effect_requested.disconnect(listener)


## After all that, the reset puts every drop back where it was.
func _test_water_reset() -> void:
	var water: WaterField = main.world.water
	var face := Vector3(Arena.CISTERN_CENTER.x, 0.55, Arena.CISTERN_CENTER.y + Arena.CISTERN_HALF)
	terrain.extract(TerrainCarve.block(face, Vector3.BACK, Vector3.BACK, 0.82, 2), 0.25)
	await _frames(120)
	var drained := water.level_at(_cistern_point())
	await _tap(&"reset_arena")
	await _frames(3)
	var tank := water.level_at(_cistern_point())
	_check("reset puts the water back where it was", drained < 1.1 and absf(tank - Arena.CISTERN_LEVEL) < 0.005 and absf(water.measure_volume() - water_volume_at_start) < 1e-6 and water.awake_tile_count() == 0, "cistern %.3f -> %.3f m, volume %.6f m³ (start %.6f)" % [drained, tank, water.measure_volume(), water_volume_at_start])


## Time the water simulation takes per physics frame while it is moving. Headless runs in the
## background can be several times slower than the game in a window, and vary a lot from run to run:
## the limits only catch the water becoming several times more expensive.
class _StepCost:
	var total := 0.0
	var frames := 0
	var worst := 0.0

	func add(water: WaterField) -> void:
		if water.awake_tile_count() > 0 or water.tick_ms > 0.0:
			total += water.tick_ms
			frames += 1
			worst = maxf(worst, water.tick_ms)

	func average() -> float:
		return total / maxi(frames, 1)

	func describe() -> String:
		return "%.2f ms per frame on average, worst %.2f ms, over %d frames" % [average(), worst, frames]


## A point on the pond's long axis, `along` metres from its centre (on the floor's level).
func _pond_point(along: float) -> Vector3:
	var p := Arena.POND_CENTER + Vector2(along, 0.0).rotated(Arena.POND_YAW)
	return Vector3(p.x, 0.0, p.y)


## Digs out the box of terrain around `center`, `half` its size (m), as earth magic would.
func _dig_box(center: Vector3, half: Vector3) -> void:
	var carve := TerrainCarve.new()
	carve.shape = TerrainCarve.Shape.BLOCK
	carve.center = center
	carve.half_extents = half
	carve.radius = minf(half.x, half.z)
	terrain.extract(carve, 0.5)


func _cistern_point() -> Vector3:
	return Vector3(Arena.CISTERN_CENTER.x, 0.0, Arena.CISTERN_CENTER.y)


## A point on the channel's middle line, `t` (0..1) of the way from the cistern to the pond.
func _channel_at(t: float) -> Vector3:
	var points := Arena.CHANNEL_POINTS
	var p := points[0].lerp(points[1], t).lerp(points[1].lerp(points[2], t), t)
	return Vector3(p.x, 0.0, p.y)


## Where the pond's water ends, going out from its centre along `axis` (x, z).
func _shore_along(axis: Vector2) -> Vector2:
	var water: WaterField = main.world.water
	var p := Arena.POND_CENTER
	while water.depth_at(Vector3(p.x, 0.0, p.y)) > 0.0 and p.distance_to(Arena.POND_CENTER) < 12.0:
		p += axis * 0.05
	return p

#endregion

#region Helpers

## The lowest point of the terrain's surface within 0.8 m of `spot` (the bottom of a hole).
## Among points at about the same height, the one nearest to `spot`.
func _lowest_point_near(spot: Vector3) -> Vector3:
	var points: Array[Vector3] = []
	var lowest := INF
	for i in 9:
		for j in 9:
			var x := spot.x + (i - 4) * 0.2
			var z := spot.z + (j - 4) * 0.2
			var point := Vector3(x, terrain.get_surface_height(x, z), z)
			points.append(point)
			lowest = minf(lowest, point.y)
	var best := Vector3(spot.x, INF, spot.z)
	for point in points:
		var flat := Vector2(point.x - spot.x, point.z - spot.z).length()
		if point.y < lowest + 0.02 and (best.y == INF or flat < Vector2(best.x - spot.x, best.z - spot.z).length()):
			best = point
	return best


## Volume (m³) enclosed by a closed mesh.
## Height of the first terrain surface straight below `at`, from 2 m above it (0 if none).
func _floor_below(space: PhysicsDirectSpaceState3D, at: Vector3) -> float:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 3.0, PhysicsLayers.WORLD)
	var hit := space.intersect_ray(ray)
	return hit["position"].y if not hit.is_empty() else 0.0


func _mesh_volume(mesh: Mesh) -> float:
	var faces := mesh.get_faces()
	var total := 0.0
	for i in range(0, faces.size(), 3):
		total += faces[i].dot(faces[i + 1].cross(faces[i + 2]))
	return absf(total) / 6.0


## Turns the camera so the crosshair points at `point`.
func _aim_at(point: Vector3) -> void:
	for i in 8:
		var direction := (point - rig.camera.global_position).normalized()
		rig.yaw = atan2(-direction.x, -direction.z)
		rig.pitch = asin(clampf(direction.y, -1.0, 1.0))
		await process_frame # The camera moves on rendered frames.
		await physics_frame
	# The game reads the aim on physics frames: let it see where the camera ended up, so the
	# target preview read next is what a click now would act on.
	await process_frame
	await _frames(2)


## Tears a chunk `size` (m) wide out at `point` with a click, and waits until it is held.
func _pull_rock(point: Vector3, size: float) -> void:
	await _teleport(home, 0.0)
	magic.energy = magic.max_energy
	rock_ability.chunk_size = size
	await _aim_at(point)
	await _click()
	await _frames(40)
	rock_ability.chunk_size = rock_ability.data.chunk_size


## Pulls a chunk `size` (m) wide, throws it at the dummy (holding the throw for
## `charge_frames`) and measures the damage and how far the dummy was pushed.
func _throw_at_dummy(size: float, charge_frames: int, shot_name := "") -> Dictionary:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(2.5, 0.0, -5.0), size)
	await _aim_at(dummy.get_center())
	await _frames(45)
	var start := dummy.global_position
	Input.action_press(&"ability_primary")
	await _frames(charge_frames)
	Input.action_release(&"ability_primary")
	var knockback := 0.0
	var shot_taken := false
	for i in 110:
		await physics_frame
		var moved := dummy.global_position - start
		knockback = maxf(knockback, Vector2(moved.x, moved.z).length())
		if shot_name != "" and not shot_taken and dummy.health < dummy.max_health:
			shot_taken = true
			await _frames(4)
			await _shot(shot_name)
	return {"damage": dummy.max_health - dummy.health, "knockback": knockback}


## Picks the technique `id` of the element in hand with its hotbar key, as a player would (nothing
## when the element has no such technique).
func _pick_technique(id: StringName) -> void:
	var techniques := magic.element.techniques
	for slot in techniques.size():
		if techniques[slot] != null and techniques[slot].id == id:
			await _press(GameActions.HOTBAR_SLOTS[slot])
			return


## Clicks the ability button (pressed for one physics frame). When it returns, the game has
## handled the press: a press made here is read on the next physics step, which runs after this
## coroutine resumes.
func _click() -> void:
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	await _frames(1)


## Taps an action (pressed for one physics frame). When it returns, the game has handled the
## press (see _click()).
func _press(action: StringName) -> void:
	Input.action_press(action)
	await _frames(1)
	Input.action_release(action)
	await _frames(1)


## Collects the names of the player's movement events while it is connected: returns the list
## (filled as they happen) and the listener to disconnect afterwards.
func _watch_moves() -> Array:
	var seen: Array[StringName] = []
	var listener := func(kind: StringName, _details: Dictionary) -> void:
		seen.append(kind)
	player.movement_event.connect(listener)
	return [seen, listener]


func _check(label: String, ok: bool, detail: String = "") -> void:
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + label + ("  [" + detail + "]" if detail != "" else ""))


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


## Sends a real input event (press, then release), like a key tap.
func _tap(action: StringName) -> void:
	var down := InputEventAction.new()
	down.action = action
	down.pressed = true
	Input.parse_input_event(down)
	await process_frame # Input events are flushed on rendered frames.
	await process_frame
	await _frames(1)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await process_frame
	await _frames(1)


## Turns the mouse wheel by `notches` at once (all read on the same physics tick).
func _wheel(action: StringName, notches: int) -> void:
	for i in notches:
		var down := InputEventAction.new()
		down.action = action
		down.pressed = true
		Input.parse_input_event(down)
		var up := InputEventAction.new()
		up.action = action
		up.pressed = false
		Input.parse_input_event(up)
	await process_frame # Input events are flushed on rendered frames.
	await process_frame
	await _frames(2)


func _release_all() -> void:
	for action in [&"move_forward", &"move_back", &"move_left", &"move_right", &"dash", &"jump", &"slam", &"ability_primary"]:
		Input.action_release(action)


## Moves the player (and its spawn point) and puts the camera behind it.
func _teleport(at: Vector3, look_yaw: float) -> void:
	player.set_spawn(at, look_yaw)
	player.reset_to_spawn()
	rig.snap_behind_target(look_yaw)
	await _frames(10)
	player.set_spawn(home, 0.0)


## A screenshot taken from `from`, looking at `to`, by a camera of its own (for views the camera
## behind the player can't take: inside a tunnel, down a shaft).
func _shot_from(file_name: String, from: Vector3, to: Vector3) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.look_at_from_position(from, to)
	camera.current = true
	await _frames(20)
	await _shot(file_name)
	camera.queue_free()
	rig.camera.current = true


func _shot(file_name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(shots_dir.path_join(file_name))

#endregion
