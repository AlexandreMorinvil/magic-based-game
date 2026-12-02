class_name PlayerInput
extends CharacterController
## Local player controller: turns Input Map actions and the camera into a CharacterIntent.
## This is the only place where the player's character touches input devices.

## How the player starts a sprint (a player setting, see Main). Holding the dash button always
## sprints. DOUBLE_TAP: tapping a direction key twice quickly also starts a sprint, which lasts
## until the player stops moving.
enum SprintMode { HOLD, DOUBLE_TAP }

const MOVE_ACTIONS: Array[StringName] = [GameActions.MOVE_FORWARD, GameActions.MOVE_BACK, GameActions.MOVE_LEFT, GameActions.MOVE_RIGHT]

## Max length of the aim ray (m).
@export var aim_distance := 150.0
## DOUBLE_TAP: the longest time between the two presses of the same direction key (s).
@export var double_tap_window := 0.3
## DOUBLE_TAP: how long every movement key can be up before the sprint ends (s), so a quick
## change of keys (W to D) keeps it going.
@export var sprint_stop_grace := 0.15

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


func _unhandled_input(event: InputEvent) -> void:
	# Wheel notches arrive as separate events between ticks: count them all.
	if event.is_action_pressed(GameActions.MANIPULATE_PUSH):
		_adjust_steps += 1
	elif event.is_action_pressed(GameActions.MANIPULATE_PULL):
		_adjust_steps -= 1


func update_intent(intent: CharacterIntent, character: GameCharacter, delta: float) -> void:
	intent.move = Input.get_vector(GameActions.MOVE_LEFT, GameActions.MOVE_RIGHT, GameActions.MOVE_BACK, GameActions.MOVE_FORWARD)
	intent.dash_pressed = Input.is_action_just_pressed(GameActions.DASH)
	intent.sprint = _update_tapped_sprint(intent, delta) or Input.is_action_pressed(GameActions.DASH)
	intent.slam_pressed = Input.is_action_just_pressed(GameActions.SLAM)
	intent.jump_pressed = Input.is_action_just_pressed(GameActions.JUMP)
	intent.jump_held = Input.is_action_pressed(GameActions.JUMP)
	intent.switch_element_pressed = Input.is_action_just_pressed(GameActions.SWITCH_ELEMENT)
	for button_name in GameActions.INTENT_BUTTON_ACTIONS:
		var action := GameActions.INTENT_BUTTON_ACTIONS[button_name]
		var state := intent.button(button_name)
		if state != null:
			state.set_state(Input.is_action_pressed(action), Input.is_action_just_pressed(action), Input.is_action_just_released(action))
	intent.adjust = _adjust_steps
	_adjust_steps = 0
	if camera_rig != null:
		intent.view_yaw = camera_rig.yaw
		_update_aim(intent, character)


func is_sprint_latched() -> bool:
	return _sprint_latched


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
