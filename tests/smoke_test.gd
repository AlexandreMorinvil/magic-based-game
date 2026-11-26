extends SceneTree
## Automated smoke test of the game foundation. It loads the real main scene, drives it with
## simulated Input Map actions and mouse motion, and checks movement numbers, jumping,
## camera, damage, respawn and the arena reset. Prints one PASS/FAIL line per check.
##
## Run from the project folder (exit code 0 = all checks passed):
##   godot --headless --path . --script tests/smoke_test.gd
## Optional screenshots (needs a real display, not --headless):
##   godot --path . --script tests/smoke_test.gd -- --shots=/some/folder

var main: Node
var player: GameCharacter
var rig: CameraRig
var hud: Hud
var home := Vector3.ZERO
var failures := 0
var shots_dir := ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			shots_dir = arg.substr(8)
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	main.require_mouse_capture = false
	root.add_child(main)
	_run()


func _run() -> void:
	await _frames(3)
	player = main.player
	rig = main.camera_rig
	hud = main.hud
	home = player.spawn_position
	await _test_flow()
	await _test_walk_and_run()
	await _test_jumps()
	await _test_mouse_look()
	await _test_damage_and_respawn()
	await _test_reset()
	await _test_terrain()
	await _test_camera_collision()
	await _test_hud_and_pause()
	print("DONE failures=", failures)
	quit(1 if failures > 0 else 0)


func _test_flow() -> void:
	_check("starts paused", paused and not main.is_playing())
	await _shot("01_pause_overlay.png")
	main.resume()
	await _frames(5)
	_check("playing after resume", not paused and main.is_playing())
	await _frames(20)
	_check("player on the floor at spawn", player.is_on_floor(), str(player.global_position))
	await _shot("02_spawn_view.png")


func _test_walk_and_run() -> void:
	var start := player.global_position
	Input.action_press(&"move_forward")
	await _frames(60)
	var walked := player.global_position - start
	_check("walks ~5.5 m/s towards the camera's forward", walked.z < -4.8 and walked.z > -5.6 and absf(walked.x) < 0.05, "moved %s" % walked)
	_check("body faces the movement", absf(player.facing_yaw) < 0.05, "yaw %.3f" % player.facing_yaw)
	Input.action_release(&"move_forward")
	await _frames(10)
	_check("stops within 10 frames", player.get_horizontal_speed() < 0.05, "speed %.2f" % player.get_horizontal_speed())

	await _teleport(home, 0.0)
	Input.action_press(&"move_forward")
	Input.action_press(&"run")
	await _frames(30)
	_check("runs at ~9 m/s", absf(player.get_horizontal_speed() - player.run_speed) < 0.1, "speed %.2f" % player.get_horizontal_speed())
	await _shot("03_running.png")
	_release_all()
	await _frames(20)


func _test_jumps() -> void:
	await _teleport(home + Vector3(0, 0, -5), 0.0)
	var base_y := player.global_position.y
	var peak := base_y
	Input.action_press(&"jump")
	for i in 90:
		await physics_frame
		peak = maxf(peak, player.global_position.y)
	Input.action_release(&"jump")
	_check("held jump reaches ~1.5 m", absf(peak - base_y - player.jump_height) < 0.12, "apex %.2f m" % (peak - base_y))
	_check("lands after the jump", player.is_on_floor())

	peak = base_y
	Input.action_press(&"jump")
	await _frames(2)
	Input.action_release(&"jump")
	for i in 60:
		await physics_frame
		peak = maxf(peak, player.global_position.y)
	_check("tapped jump is lower (0.6-1.1 m)", peak - base_y > 0.6 and peak - base_y < 1.1, "apex %.2f m" % (peak - base_y))

	# Jump buffering: a jump pressed just before landing still happens on landing.
	await _frames(30)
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
	await _frames(60)


func _test_mouse_look() -> void:
	await _teleport(home + Vector3(0, 0, -5), 0.0)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(-200.0, 0.0)
	motion.screen_relative = Vector2(-200.0, 0.0)
	Input.parse_input_event(motion)
	await _frames(3)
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
	await _frames(3)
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
		await _frames(6)
		Input.action_press(&"jump")
		await _frames(30)
		_release_all()
		await _frames(30)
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


func _test_hud_and_pause() -> void:
	var help_before := hud.is_help_visible()
	await _tap(&"toggle_help")
	await _tap(&"toggle_debug")
	await _frames(5)
	_check("help panel toggles", hud.is_help_visible() != help_before)
	_check("debug info toggles", hud.is_debug_visible())
	await _shot("08_help_and_debug.png")
	await _tap(&"pause")
	_check("Esc pauses the game", paused and not main.is_playing())


#region Helpers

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


func _release_all() -> void:
	for action in [&"move_forward", &"move_back", &"move_left", &"move_right", &"run", &"jump"]:
		Input.action_release(action)


## Moves the player (and its spawn point) and puts the camera behind it.
func _teleport(at: Vector3, look_yaw: float) -> void:
	player.set_spawn(at, look_yaw)
	player.reset_to_spawn()
	rig.snap_behind_target(look_yaw)
	await _frames(10)
	player.set_spawn(home, 0.0)


func _shot(file_name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(shots_dir.path_join(file_name))

#endregion
