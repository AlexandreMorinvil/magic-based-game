class_name PlayerInput
extends CharacterController
## Local player controller: turns Input Map actions and the camera into a CharacterIntent.
## This is the only place where the player's character touches input devices.

## How the player starts a sprint (a player setting, see Main). Holding the dash button always
## sprints. DOUBLE_TAP: tapping a direction key twice quickly also starts a sprint, which lasts
## until the player stops moving.
enum SprintMode { HOLD, DOUBLE_TAP }

const MOVE_ACTIONS: Array[StringName] = [GameActions.MOVE_FORWARD, GameActions.MOVE_BACK, GameActions.MOVE_LEFT, GameActions.MOVE_RIGHT]
## How far one wheel notch rolls a held object (radians: 15°).
const ROLL_STEP := PI / 12.0
## A press of the turn button let go within this time (s), without the mouse or wheel turning
## anything, is a tap: it squares the held object up.
const TURN_TAP_TIME := 0.3
## Mouse movement (pixels) during a press of the turn button after which it is no longer a tap.
const TURN_TAP_SLOP := 6.0

## Max length of the aim ray (m).
@export var aim_distance := 150.0
## DOUBLE_TAP: the longest time between the two presses of the same direction key (s).
@export var double_tap_window := 0.3
## DOUBLE_TAP: how long every movement key can be up before the sprint ends (s), so a quick
## change of keys (W to D) keeps it going.
@export var sprint_stop_grace := 0.15
## Holding the turn button, the mouse turns a held object this many times faster than the same
## movement turns the view (the look sensitivity setting applies to both).
@export var turn_sensitivity := 1.5

## Provides the movement frame (camera yaw) and the aim ray. Set by Main.
var camera_rig: CameraRig
var sprint_mode := SprintMode.DOUBLE_TAP

var _ray_query := PhysicsRayQueryParameters3D.new()
var _adjust_steps := 0
## DOUBLE_TAP: a sprint started by a double tap is going on, and how long no direction has been
## held; the last direction key pressed and how long ago.
var _sprint_latched := false
var _still_time := 0.0
var _last_tap_action := &""
var _since_last_tap := INF
## The turn button is held while the character holds something it can turn: the mouse and wheel
## turn that instead of the view and the hold distance. What they asked for since the last tick
## (mouse pixels, wheel notches).
var _turning := false
var _turn_pixels := Vector2.ZERO
var _roll_steps := 0
## When the turn button went down (ms), and whether anything was turned since: if not, letting
## it go quickly is a tap, which squares the held object up on the next tick.
var _turn_down_at := -1
var _turn_moved := 0.0
var _square_up := false
var _character: GameCharacter


func _input(event: InputEvent) -> void:
	# Handled here, before the camera sees the mouse (see CameraRig.look_paused).
	if event.is_action_pressed(GameActions.TURN_HELD):
		_turn_down_at = Time.get_ticks_msec()
		_turn_moved = 0.0
		_set_turning(_can_turn())
	elif event.is_action_released(GameActions.TURN_HELD):
		if _turning and _turn_down_at >= 0 and _turn_moved < TURN_TAP_SLOP and Time.get_ticks_msec() - _turn_down_at <= TURN_TAP_TIME * 1000.0:
			_square_up = true
		_turn_down_at = -1
		_set_turning(false)
	elif _turning:
		var motion := event as InputEventMouseMotion
		if motion != null and absf(motion.screen_relative.x) <= CameraRig.MAX_MOUSE_DELTA and absf(motion.screen_relative.y) <= CameraRig.MAX_MOUSE_DELTA:
			_turn_pixels += motion.screen_relative
			_turn_moved += motion.screen_relative.length()


func _unhandled_input(event: InputEvent) -> void:
	# Wheel notches arrive as separate events between ticks: count them all. While turning, the
	# wheel rolls the held object instead.
	if event.is_action_pressed(GameActions.MANIPULATE_PUSH):
		if _turning:
			_roll_steps += 1
			_turn_moved += TURN_TAP_SLOP
		else:
			_adjust_steps += 1
	elif event.is_action_pressed(GameActions.MANIPULATE_PULL):
		if _turning:
			_roll_steps -= 1
			_turn_moved += TURN_TAP_SLOP
		else:
			_adjust_steps -= 1


func update_intent(intent: CharacterIntent, character: GameCharacter, delta: float) -> void:
	intent.move = Input.get_vector(GameActions.MOVE_LEFT, GameActions.MOVE_RIGHT, GameActions.MOVE_BACK, GameActions.MOVE_FORWARD)
	intent.dash_pressed = Input.is_action_just_pressed(GameActions.DASH)
	intent.sprint = _update_tapped_sprint(intent, delta) or Input.is_action_pressed(GameActions.DASH)
	intent.slam_pressed = Input.is_action_just_pressed(GameActions.SLAM)
	intent.jump_pressed = Input.is_action_just_pressed(GameActions.JUMP)
	intent.jump_held = Input.is_action_pressed(GameActions.JUMP)
	intent.switch_element_pressed = Input.is_action_just_pressed(GameActions.SWITCH_ELEMENT)
	for slot in GameActions.HOTBAR_SLOTS.size():
		if Input.is_action_just_pressed(GameActions.HOTBAR_SLOTS[slot]):
			intent.technique_slot = slot
	for button_name in GameActions.INTENT_BUTTON_ACTIONS:
		var action := GameActions.INTENT_BUTTON_ACTIONS[button_name]
		var state := intent.button(button_name)
		if state != null:
			state.set_state(Input.is_action_pressed(action), Input.is_action_just_pressed(action), Input.is_action_just_released(action))
	intent.adjust = _adjust_steps
	_adjust_steps = 0
	_character = character
	_update_turn(intent)
	if camera_rig != null:
		intent.view_yaw = camera_rig.yaw
		_update_aim(intent, character)


func is_sprint_latched() -> bool:
	return _sprint_latched


## Turning stops when there is nothing left to turn (thrown, dropped) or the button was let go
## unseen (while paused), and starts if something is taken with the button already held. Passes
## what the mouse and wheel asked for since the last tick on to the intent.
func _update_turn(intent: CharacterIntent) -> void:
	var held := Input.is_action_pressed(GameActions.TURN_HELD)
	if _turning != (held and _can_turn()):
		_set_turning(not _turning)
	intent.turning = _turning
	if _turn_pixels != Vector2.ZERO or _roll_steps != 0: # Gathered only while turning.
		var sensitivity := turn_sensitivity * (camera_rig.get_mouse_sensitivity() if camera_rig != null else 0.0025)
		intent.turn = Vector3(_turn_pixels.y * sensitivity, _turn_pixels.x * sensitivity, _roll_steps * ROLL_STEP)
	intent.square_up_pressed = _square_up
	_turn_pixels = Vector2.ZERO
	_roll_steps = 0
	_square_up = false


func _can_turn() -> bool:
	return _character != null and _character.magic != null and _character.magic.can_turn_held()


func _set_turning(turning: bool) -> void:
	if turning and not _turning:
		_turn_pixels = Vector2.ZERO
		_roll_steps = 0
	_turning = turning
	if camera_rig != null:
		camera_rig.look_paused = turning


## DOUBLE_TAP: the same direction key pressed twice within `double_tap_window` starts a sprint;
## it ends once no direction has been held for `sprint_stop_grace`, or on a step back (a dash
## with no direction). Reads intent.move and intent.dash_pressed, so call it after they are set.
func _update_tapped_sprint(intent: CharacterIntent, delta: float) -> bool:
	if sprint_mode != SprintMode.DOUBLE_TAP:
		_sprint_latched = false
		return false
	_since_last_tap += delta
	for action in MOVE_ACTIONS:
		if Input.is_action_just_pressed(action):
			if action == _last_tap_action and _since_last_tap <= double_tap_window:
				_sprint_latched = true
				_last_tap_action = &"" # A third press doesn't count as another double tap.
			else:
				_last_tap_action = action
			_since_last_tap = 0.0
	var moving := intent.move.length() > 0.1
	if intent.dash_pressed and not moving:
		_sprint_latched = false
	if moving:
		_still_time = 0.0
	else:
		_still_time += delta
		if _still_time > sprint_stop_grace:
			_sprint_latched = false
	return _sprint_latched


## Casts a ray from the camera through the crosshair to find what the player points at.
func _update_aim(intent: CharacterIntent, character: GameCharacter) -> void:
	var ray_origin := camera_rig.get_aim_origin()
	var ray_direction := camera_rig.get_aim_direction()
	# Start level with the character, so things between the camera and the character
	# (like a rock behind the player) can't be aimed at by accident.
	var chest := character.global_position + Vector3.UP * 1.2
	var skip := maxf((chest - ray_origin).dot(ray_direction), 0.0)
	_ray_query.from = ray_origin + ray_direction * skip
	_ray_query.to = ray_origin + ray_direction * aim_distance
	_ray_query.collision_mask = PhysicsLayers.AIM_TARGETS
	_ray_query.exclude = [character.get_rid()]
	var result := character.get_world_3d().direct_space_state.intersect_ray(_ray_query)
	intent.aim_origin = ray_origin
	intent.aim_direction = ray_direction
	intent.aim_has_hit = not result.is_empty()
	if intent.aim_has_hit:
		intent.aim_point = result["position"]
		intent.aim_normal = result["normal"]
	else:
		intent.aim_point = _ray_query.to
		intent.aim_normal = Vector3.UP
