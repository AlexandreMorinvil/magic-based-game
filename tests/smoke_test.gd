extends SceneTree
## Automated smoke test. It loads the real main scene, drives it with simulated Input Map
## actions and mouse motion, and checks movement numbers, jumping, camera, damage, respawn,
## the arena reset, and rock extraction / manipulation against the training dummy.
## Prints one PASS/FAIL line per check.
##
## Run from the project folder (exit code 0 = all checks passed):
##   godot --headless --path . --script tests/smoke_test.gd
## Optional screenshots (needs a real display, not --headless):
##   godot --path . --script tests/smoke_test.gd -- --shots=/some/folder

var main: Node
var player: GameCharacter
var dummy: GameCharacter
var rig: CameraRig
var hud: Hud
var magic: ElementalMagic
var rock_ability: RockManipulationAbility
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
	dummy = main.world.get_node("Characters/TrainingDummy")
	rig = main.camera_rig
	hud = main.hud
	magic = player.magic as ElementalMagic
	rock_ability = magic.abilities[0] as RockManipulationAbility
	home = player.spawn_position
	await _test_flow()
	await _test_walk_and_run()
	await _test_jumps()
	await _test_mouse_look()
	await _test_damage_and_respawn()
	await _test_reset()
	await _test_terrain()
	await _test_camera_collision()
	await _test_rock_extraction()
	await _test_rock_manipulation()
	await _test_rock_throw_accuracy()
	await _test_rock_hits_dummy()
	await _test_grab_drop_energy()
	await _test_limits_and_reset()
	await _test_hud_and_pause()
	print("DONE failures=", failures)
	quit(1 if failures > 0 else 0)


func _test_flow() -> void:
	_check("starts paused", paused and not main.is_playing())
	await _shot("01_pause_overlay.png")
	main.resume()
	for i in 3:
		await process_frame # The pause flow updates on rendered frames.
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


func _test_rock_extraction() -> void:
	await _teleport(home, 0.0)
	var ground_point := home + Vector3(0.0, 0.0, -6.0)
	await _aim_at(ground_point)
	var preview := magic.get_target_preview()
	var preview_at: Vector3 = preview.get("position", Vector3.INF)
	_check("aiming at the floor gives a valid extraction target", preview.get("kind") == &"extract" and preview.get("valid", false) and preview_at.distance_to(ground_point) < 0.6, "target %s" % preview_at)
	await _shot("09_target_marker.png")
	var energy_before := magic.energy
	var marks_before: int = main.world.count_objects(&"mark")
	Input.action_press(&"ability_primary")
	await _frames(1)
	Input.action_release(&"ability_primary")
	await _frames(1)
	_check("a click starts pulling a rock out", rock_ability.state == RockManipulationAbility.State.PULLING and main.world.count_objects(&"rock") == 1)
	await _frames(30)
	_check("the rock breaks free and is held", rock_ability.state == RockManipulationAbility.State.HOLDING and rock_ability.rock != null and rock_ability.rock.holder == player)
	_check("extraction leaves a mark on the ground", main.world.count_objects(&"mark") == marks_before + 1)
	_check("extraction costs energy", magic.energy < energy_before, "energy %.1f -> %.1f" % [energy_before, magic.energy])
	await _frames(60)
	var rock := rock_ability.rock
	var offset := rock.global_position - player.global_position
	_check("the held rock floats in front of the player", offset.dot(player.get_facing_direction()) > 1.5 and rock.global_position.y > 0.8, "rock at %s" % rock.global_position)
	_check("a quick pull gives a small, light rock", rock.mass < 20.0 and rock.size < 0.7, "mass %.1f kg, size %.2f m" % [rock.mass, rock.size])
	await _shot("10_holding_small_rock.png")


func _test_rock_manipulation() -> void:
	var small := rock_ability.rock
	# Moving the aim moves the rock.
	var before := small.global_position
	await _aim_at(home + Vector3(6.0, 1.0, -6.0))
	await _frames(40)
	_check("the held rock follows the aim", small.global_position.x - before.x > 1.0, "x %.2f -> %.2f" % [before.x, small.global_position.x])
	# The wheel pushes it away.
	var distance_before := small.global_position.distance_to(player.get_center())
	for i in 4:
		await _tap(&"manipulate_push")
	await _frames(50)
	var distance_after := small.global_position.distance_to(player.get_center())
	_check("the wheel pushes the rock away", distance_after > distance_before + 1.5, "%.2f m -> %.2f m" % [distance_before, distance_after])
	# Drop it, then pull a big one: holding longer gives a bigger, heavier rock.
	await _tap(&"ability_secondary")
	_check("right click drops the rock", rock_ability.state == RockManipulationAbility.State.IDLE and small.holder == null)
	await _frames(30)
	magic.energy = magic.max_energy
	await _aim_at(home + Vector3(-3.0, 0.0, -6.0))
	Input.action_press(&"ability_primary")
	await _frames(40)
	await _shot("11_pulling_big_rock.png")
	await _frames(35)
	Input.action_release(&"ability_primary")
	await _frames(60)
	var big := rock_ability.rock
	_check("pulling longer gives a bigger, heavier rock", big != null and big.mass > small.mass * 5.0 and big.size > small.size * 1.8, "small %.0f kg / big %.0f kg" % [small.mass, big.mass if big else 0.0])
	_check("a heavy rock slows the player down", magic.get_move_speed_multiplier() < 0.85, "speed x%.2f" % magic.get_move_speed_multiplier())
	await _shot("12_holding_big_rock.png")
	await _tap(&"ability_secondary")
	await _frames(20)


func _test_rock_throw_accuracy() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(2.0, 0.0, -5.0), 1)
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
	var small := await _throw_at_dummy(1, 1)
	var heavy := await _throw_at_dummy(75, 1, "13_heavy_hit.png")
	var fast := await _throw_at_dummy(1, 60)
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
	await _pull_rock(home + Vector3(2.0, 0.0, -5.0), 30)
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
	await _frames(int(dummy.respawn_delay * Engine.physics_ticks_per_second) + 10)
	_check("the dummy respawns at its post with full health", not dummy.is_dead and is_equal_approx(dummy.health, dummy.max_health) and dummy.global_position.distance_to(dummy.spawn_position) < 0.1)


func _test_grab_drop_energy() -> void:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(0.0, 0.0, -5.0), 1)
	var rock := rock_ability.rock
	await _tap(&"ability_secondary")
	await _frames(90)
	await _aim_at(rock.global_position)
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


func _test_limits_and_reset() -> void:
	for i in 26:
		var extra := Rock.new()
		extra.build(Vector3.ONE * 0.5, i)
		main.world.spawn(extra, extra.kind)
		extra.global_position = Vector3(-20.0 + i * 0.8, 3.0, 20.0)
	await _frames(5)
	_check("the number of rocks stays within its limit", main.world.count_objects(&"rock") <= World.OBJECT_LIMITS[&"rock"], "%d rocks" % main.world.count_objects(&"rock"))
	dummy.health = 30.0
	await _tap(&"reset_arena")
	await _frames(3)
	_check("reset removes rocks and marks", main.world.count_objects(&"rock") == 0 and main.world.count_objects(&"mark") == 0 and main.world.get_spawned_count() == 0)
	_check("reset restores the dummy", is_equal_approx(dummy.health, dummy.max_health) and dummy.global_position.distance_to(dummy.spawn_position) < 0.1)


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

## Turns the camera so the crosshair points at `point`.
func _aim_at(point: Vector3) -> void:
	for i in 5:
		var direction := (point - rig.camera.global_position).normalized()
		rig.yaw = atan2(-direction.x, -direction.z)
		rig.pitch = asin(clampf(direction.y, -1.0, 1.0))
		await process_frame # The camera moves on rendered frames.
		await physics_frame


## Pulls a rock out at `point`, holding the button for `pull_frames` physics frames, and waits
## until it is held.
func _pull_rock(point: Vector3, pull_frames: int) -> void:
	await _teleport(home, 0.0)
	magic.energy = magic.max_energy
	await _aim_at(point)
	Input.action_press(&"ability_primary")
	await _frames(pull_frames)
	Input.action_release(&"ability_primary")
	await _frames(40)


## Pulls a rock, throws it at the dummy (holding the throw for `charge_frames`) and measures
## the damage and how far the dummy was pushed.
func _throw_at_dummy(pull_frames: int, charge_frames: int, shot_name := "") -> Dictionary:
	main.world.reset_arena()
	await _frames(5)
	await _pull_rock(home + Vector3(2.5, 0.0, -5.0), pull_frames)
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
