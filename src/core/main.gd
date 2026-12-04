extends Node
## Application flow: wires the world, player, camera and HUD together, handles mouse
## capture and pausing, and the global keys (reset, help, debug).
##
## The game only runs while the mouse is captured. Browsers only allow capturing the mouse
## after a click and release it themselves on Esc, so the flow is driven by the actual
## capture state rather than by key presses alone.

const SETTINGS_PATH := "user://settings.cfg"

enum Flow { PAUSED, CAPTURING, PLAYING }

## When false the game runs without capturing the mouse (for automated tests).
@export var require_mouse_capture := true

var player: GameCharacter

## The player's controller, when it is driven by local input.
var _player_input: PlayerInput
var _flow := Flow.PAUSED
var _capture_timeout := 0.0
## The player straining to cut free or lift a heavy rock: how heavy it is (0..1), for how long
## (s, 0 when not straining) and how long it has been.
var _strain_heft := 0.0
var _strain_duration := 0.0
var _strain_elapsed := 0.0

@onready var world: World = $World
@onready var camera_rig: CameraRig = $CameraRig
@onready var hud: Hud = $Hud
@onready var effects: Vfx = $Effects
@onready var sounds: Sfx = $Sounds
@onready var target_marker: TargetMarker = $TargetMarker


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	camera_rig.process_mode = Node.PROCESS_MODE_PAUSABLE
	effects.process_mode = Node.PROCESS_MODE_PAUSABLE
	sounds.process_mode = Node.PROCESS_MODE_PAUSABLE
	target_marker.process_mode = Node.PROCESS_MODE_PAUSABLE
	player = world.player
	_player_input = player.controller as PlayerInput
	if _player_input != null:
		_player_input.camera_rig = camera_rig
	for child in world.characters.get_children():
		var character := child as GameCharacter
		if character != null and character.controller is TrainingDummyController:
			(character.controller as TrainingDummyController).target = player
	camera_rig.target = player
	camera_rig.snap_behind_target(player.spawn_yaw)
	effects.setup(world)
	sounds.setup(world)
	target_marker.player = player
	world.effect_requested.connect(_on_world_effect)
	hud.setup(world, player)
	hud.resume_requested.connect(resume)
	hud.settings_changed.connect(_on_settings_changed)
	hud.sprint_mode_changed.connect(_on_sprint_mode_changed)
	hud.dummy_attacks_changed.connect(_on_dummy_attacks_changed)
	player.damaged.connect(_on_player_damaged)
	player.landed.connect(_on_player_landed)
	world.reset_performed.connect(_on_world_reset)
	_load_settings()
	_pause()


func _process(delta: float) -> void:
	match _flow:
		Flow.CAPTURING:
			if _is_mouse_captured():
				_play()
			else:
				_capture_timeout -= delta
				if _capture_timeout <= 0.0:
					_pause() # The browser refused the pointer lock: wait for another click.
		Flow.PLAYING:
			if not _is_mouse_captured():
				_pause() # Mouse released: Esc in a browser, window lost focus, etc.
			elif _strain_duration > 0.0:
				_strain_elapsed += delta
				var progress := clampf(_strain_elapsed / _strain_duration, 0.0, 1.0)
				camera_rig.sustain_trauma((0.12 + 0.3 * _strain_heft) * (0.35 + 0.65 * progress))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(GameActions.PAUSE):
		if _flow == Flow.PLAYING:
			_pause()
	elif event.is_action_pressed(GameActions.RESET_ARENA):
		world.reset_arena()
	elif event.is_action_pressed(GameActions.TOGGLE_HELP):
		hud.toggle_help()
	elif event.is_action_pressed(GameActions.TOGGLE_DEBUG):
		hud.toggle_debug()
	elif event.is_action_pressed(GameActions.DEBUG_SELF_HIT):
		if _flow == Flow.PLAYING:
			_debug_hit_player()
	elif event.is_action_pressed(GameActions.DEBUG_MASTERY):
		_debug_next_mastery()
	elif event.is_action_pressed(GameActions.DEBUG_GIANT_WATER):
		# PROTOTYPE (prototype/mesh-water).
		WaterBendingAbility.giant = not WaterBendingAbility.giant
		hud.show_message("Giant water (prototype): %s" % ("on: draw a whole pond (Tab to water)" if WaterBendingAbility.giant else "off"), 2.5)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _flow == Flow.PLAYING:
		_pause()


## Starts (or resumes) playing. Called when the pause overlay is clicked.
func resume() -> void:
	if _flow != Flow.PAUSED:
		return
	_save_settings()
	if require_mouse_capture:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_flow = Flow.CAPTURING
	_capture_timeout = 1.5


func is_playing() -> bool:
	return _flow == Flow.PLAYING


func _play() -> void:
	_flow = Flow.PLAYING
	get_tree().paused = false
	camera_rig.look_enabled = true
	hud.set_paused(false)


func _pause() -> void:
	_flow = Flow.PAUSED
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	camera_rig.look_enabled = false
	hud.set_paused(true)


func _is_mouse_captured() -> bool:
	return not require_mouse_capture or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## Testing aid (K by default): a hit from the front, 10 damage, pushed back and up.
func _debug_hit_player() -> void:
	var forward := player.get_facing_direction()
	var impulse := (-forward * 7.0 + Vector3.UP * 3.5) * player.mass
	var impact_point := player.global_position + forward * 0.5 + Vector3.UP * 1.2
	player.receive_hit(Hit.create(10.0, impulse, impact_point))


## Testing aid (M by default): the player's next mastery level (back to 1 after the highest).
func _debug_next_mastery() -> void:
	if player.magic == null:
		return
	var magic := player.magic
	magic.mastery = magic.mastery % MagicSystem.MAX_MASTERY + 1
	hud.show_message(magic.get_status_text(), 2.0)


func _on_player_damaged(hit: Hit) -> void:
	camera_rig.add_trauma(clampf(hit.damage / 25.0, 0.15, 0.6))


## The view dips a little on every landing, more on a hard one.
func _on_player_landed(impact_speed: float) -> void:
	if impact_speed > 5.0:
		camera_rig.add_landing(impact_speed)


## Heavy hits close to the player shake the camera a little. A rock knocking the ground shakes the
## ground under the view, harder and further for heavier, faster rocks; rocks meeting in the air
## don't (they only clack). A chunk torn out of the ground
## nearby gives it a short, sharp jolt (stronger for heavier chunks), and so does a rock cut free.
## While the player strains to cut free or lift a heavy rock, the view trembles more and more.
## A slam shakes it (harder from higher), and so does a hard landing, a little. A rock breaking
## nearby jolts it (more for heavier rock), and a big crater shakes the ground a little more.
func _on_world_effect(kind: StringName, at: Vector3, details: Dictionary) -> void:
	var distance := at.distance_to(player.global_position)
	match kind:
		&"impact" when details.has("ground"):
			var strength: float = details.get("strength", 0.0)
			var reach := lerpf(8.0, 45.0, strength)
			if details["ground"] and strength > 0.12 and distance < reach:
				camera_rig.add_quake(lerpf(0.1, 0.75, (strength - 0.12) / 0.88) * (1.0 - distance / reach))
		&"impact":
			var momentum: float = details.get("momentum", 0.0)
			if momentum > 400.0 and distance < 14.0:
				camera_rig.add_trauma(clampf(momentum / 6000.0, 0.0, 0.35) * (1.0 - distance / 14.0))
		&"rock_broke":
			var heft := Rock.heft_of(details.get("mass", 0.0))
			var reach := lerpf(10.0, 35.0, heft)
			if distance < reach:
				camera_rig.add_trauma(lerpf(0.12, 0.55, heft) * (1.0 - distance / reach))
		&"ground_dented":
			var size := clampf(float(details.get("radius", 0.0)) / 2.0, 0.0, 1.0)
			var reach := lerpf(8.0, 35.0, size)
			if size > 0.25 and distance < reach:
				camera_rig.add_quake(lerpf(0.05, 0.4, size) * (1.0 - distance / reach))
		&"character_crushed":
			if details.get("source") == player.get_instance_id():
				camera_rig.add_trauma(0.7)
			elif distance < 16.0:
				camera_rig.add_trauma(0.35 * (1.0 - distance / 16.0))
		&"slam_landed":
			if distance < 20.0:
				camera_rig.add_trauma(lerpf(0.3, 0.85, details.get("power", 0.3)) * (1.0 - distance / 20.0))
		&"hard_landing":
			if details.get("source") == player.get_instance_id():
				camera_rig.add_trauma(clampf(float(details.get("speed", 0.0)) / 90.0, 0.1, 0.3))
		&"rock_extracted", &"rock_severed":
			if distance < 30.0:
				camera_rig.add_trauma(lerpf(0.35, 0.8, Rock.heft_of(details.get("mass", 0.0))) * (1.0 - distance / 30.0))
		&"strain_started", &"strain_changed":
			if details.get("source") == player.get_instance_id():
				_strain_heft = Rock.heft_of(details.get("mass", 0.0))
				_strain_duration = maxf(float(details.get("duration", 1.0)), 0.05)
				if kind == &"strain_started":
					_strain_elapsed = 0.0
		&"strain_ended":
			if details.get("source") == player.get_instance_id():
				_strain_duration = 0.0


func _on_world_reset() -> void:
	_strain_duration = 0.0
	camera_rig.snap_behind_target(player.spawn_yaw)
	hud.show_message("Arena reset", 1.2)


func _on_settings_changed(sensitivity: float, invert_y: bool) -> void:
	camera_rig.sensitivity_scale = sensitivity
	camera_rig.invert_y = invert_y


func _on_sprint_mode_changed(mode: int) -> void:
	if _player_input != null:
		_player_input.sprint_mode = mode as PlayerInput.SprintMode


## The training dummies attack with what was chosen in the pause overlay (see
## TrainingDummyController.set_attacks()).
func _on_dummy_attacks_changed(attacks: int, sizes: int) -> void:
	for child in world.characters.get_children():
		var character := child as GameCharacter
		if character != null and character.controller is TrainingDummyController:
			var note := (character.controller as TrainingDummyController).set_attacks(attacks as TrainingDummyController.Attacks, sizes as TrainingDummyController.Sizes)
			hud.show_message(note, 3.0)


func _load_settings() -> void:
	var config := ConfigFile.new()
	var sprint_mode := PlayerInput.SprintMode.DOUBLE_TAP
	if config.load(SETTINGS_PATH) == OK:
		camera_rig.sensitivity_scale = clampf(float(config.get_value("controls", "mouse_sensitivity", 1.0)), 0.1, 4.0)
		camera_rig.invert_y = bool(config.get_value("controls", "invert_y", false))
		if not bool(config.get_value("controls", "sprint_double_tap", true)):
			sprint_mode = PlayerInput.SprintMode.HOLD
	hud.show_settings(camera_rig.sensitivity_scale, camera_rig.invert_y)
	hud.show_sprint_mode(sprint_mode)
	_on_sprint_mode_changed(sprint_mode)


func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("controls", "mouse_sensitivity", camera_rig.sensitivity_scale)
	config.set_value("controls", "invert_y", camera_rig.invert_y)
	config.set_value("controls", "sprint_double_tap", hud.get_sprint_mode() == PlayerInput.SprintMode.DOUBLE_TAP)
	config.save(SETTINGS_PATH)
