class_name PlayerInput
extends CharacterController
## Local player controller: turns Input Map actions and the camera into a CharacterIntent.
## This is the only place where the player's character touches input devices.

## Max length of the aim ray (m).
@export var aim_distance := 150.0

## Provides the movement frame (camera yaw) and the aim ray. Set by Main.
var camera_rig: CameraRig

var _ray_query := PhysicsRayQueryParameters3D.new()
var _adjust_steps := 0


func _unhandled_input(event: InputEvent) -> void:
	# Wheel notches arrive as separate events between ticks: count them all.
	if event.is_action_pressed(GameActions.MANIPULATE_PUSH):
		_adjust_steps += 1
	elif event.is_action_pressed(GameActions.MANIPULATE_PULL):
		_adjust_steps -= 1


func update_intent(intent: CharacterIntent, character: GameCharacter, _delta: float) -> void:
	intent.move = Input.get_vector(GameActions.MOVE_LEFT, GameActions.MOVE_RIGHT, GameActions.MOVE_BACK, GameActions.MOVE_FORWARD)
	intent.dash_pressed = Input.is_action_just_pressed(GameActions.DASH)
	intent.sprint = Input.is_action_pressed(GameActions.DASH)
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
