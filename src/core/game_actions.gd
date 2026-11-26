class_name GameActions
extends RefCounted
## Names of every Input Map action the game uses.
##
## The keys themselves live in Project Settings > Input Map (project.godot), so they can be
## remapped there. The help panel reads the current bindings, so it stays correct after remapping.

const MOVE_FORWARD := &"move_forward"
const MOVE_BACK := &"move_back"
const MOVE_LEFT := &"move_left"
const MOVE_RIGHT := &"move_right"
const RUN := &"run"
const JUMP := &"jump"
const RESET_ARENA := &"reset_arena"
const TOGGLE_HELP := &"toggle_help"
const TOGGLE_DEBUG := &"toggle_debug"
const PAUSE := &"pause"
const DEBUG_SELF_HIT := &"debug_self_hit"

## Rows of the controls panel: [description, keys]. `keys` is either an Array of actions
## (their current bindings are shown) or a literal String for things that aren't actions.
const CONTROL_ROWS := [
	["Move", [MOVE_FORWARD, MOVE_LEFT, MOVE_BACK, MOVE_RIGHT]],
	["Run (hold)", [RUN]],
	["Jump (hold for a higher jump)", [JUMP]],
	["Look and aim", "Mouse"],
	["Reset the arena", [RESET_ARENA]],
	["Show or hide controls", [TOGGLE_HELP]],
	["Debug info (FPS, speed)", [TOGGLE_DEBUG]],
	["Test: hit yourself (knockback)", [DEBUG_SELF_HIT]],
	["Pause and free the mouse", [PAUSE]],
]


## Text for the first key bound to each action, e.g. "W A S D".
static func keys_text(actions: Array) -> String:
	var parts := PackedStringArray()
	for action: StringName in actions:
		parts.append(first_key_name(action))
	return " ".join(parts)


static func first_key_name(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "?"
	var events := InputMap.action_get_events(action)
	if events.is_empty():
		return "unbound"
	return event_name(events[0])


## Human-readable name of an input event. Physical keys are shown with the label of the
## user's keyboard layout where the platform supports it (e.g. "Z" for W on AZERTY).
static func event_name(event: InputEvent) -> String:
	var key_event := event as InputEventKey
	if key_event != null:
		var keycode := key_event.keycode
		if key_event.physical_keycode != KEY_NONE:
			keycode = key_event.physical_keycode
			if _can_map_physical_keys():
				keycode = DisplayServer.keyboard_get_keycode_from_physical(key_event.physical_keycode)
		return OS.get_keycode_string(keycode)
	var mouse_event := event as InputEventMouseButton
	if mouse_event != null:
		match mouse_event.button_index:
			MOUSE_BUTTON_LEFT:
				return "Left Mouse"
			MOUSE_BUTTON_RIGHT:
				return "Right Mouse"
			MOUSE_BUTTON_MIDDLE:
				return "Middle Mouse"
			MOUSE_BUTTON_WHEEL_UP:
				return "Wheel Up"
			MOUSE_BUTTON_WHEEL_DOWN:
				return "Wheel Down"
	return event.as_text()


static func _can_map_physical_keys() -> bool:
	return OS.has_feature("pc") and DisplayServer.get_name() != "headless"
