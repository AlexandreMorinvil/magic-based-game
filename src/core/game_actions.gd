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
const DASH := &"dash"
const JUMP := &"jump"
const SLAM := &"slam"
const RESET_ARENA := &"reset_arena"
const TOGGLE_HELP := &"toggle_help"
const TOGGLE_DEBUG := &"toggle_debug"
const PAUSE := &"pause"
const DEBUG_SELF_HIT := &"debug_self_hit"
const DEBUG_MASTERY := &"debug_mastery"
const ABILITY_PRIMARY := &"ability_primary"
const ABILITY_SECONDARY := &"ability_secondary"
const MANIPULATE_PUSH := &"manipulate_push"
const MANIPULATE_PULL := &"manipulate_pull"
const SWITCH_ELEMENT := &"switch_element"
## Held: the mouse turns the held object instead of the view, and the wheel rolls it.
const TURN_HELD := &"turn_held"
## PROTOTYPE (prototype/mesh-water): giant water on and off; held giant water: ball or wall; send it
## as a wave.
const DEBUG_GIANT_WATER := &"debug_giant_water"
const DEBUG_WATER_FORM := &"debug_water_form"
const DEBUG_WATER_WAVE := &"debug_water_wave"

## Which Input Map action drives each logical intent button (see CharacterIntent).
## Magic systems only know the logical names; this is the only place they meet real keys.
const INTENT_BUTTON_ACTIONS: Dictionary[StringName, StringName] = {
	&"primary": ABILITY_PRIMARY,
	&"secondary": ABILITY_SECONDARY,
	&"form": DEBUG_WATER_FORM,
	&"wave": DEBUG_WATER_WAVE,
}

## Rows of the controls panel: [description, keys]. `keys` is either an Array of actions
## (their current bindings are shown) or a literal String for things that aren't actions.
const CONTROL_ROWS := [
	["Move", [MOVE_FORWARD, MOVE_LEFT, MOVE_BACK, MOVE_RIGHT]],
	["Dash and dodge (no direction: step back) · hold to sprint", [DASH]],
	["Sprint: double-tap a direction, until you stop (can be turned off in the pause menu)", [MOVE_FORWARD, MOVE_LEFT, MOVE_BACK, MOVE_RIGHT]],
	["Climb over a ledge: sprint or dash into it", [DASH]],
	["Jump (hold for a higher jump) · again in the air", [JUMP]],
	["Glide: hold a jump pressed in the air", [JUMP]],
	["Slam down from the air", [SLAM]],
	["Look and aim", "Mouse"],
	["Switch element: earth / water", [SWITCH_ELEMENT]],
	["Rock: click to tear a chunk of earth out (hold: tear and throw)", [ABILITY_PRIMARY]],
	["Rock: hold on a rock sticking out to cut it free whole", [ABILITY_PRIMARY]],
	["Rock: raise or lower the cut (while cutting free)", [MANIPULATE_PUSH, MANIPULATE_PULL]],
	["Rock: size of the chunk (while aiming at earth)", [MANIPULATE_PUSH, MANIPULATE_PULL]],
	["Rock: click to throw (hold to charge)", [ABILITY_PRIMARY]],
	["Rock: grab a loose rock you aim at (hold for heavy ones)", [ABILITY_PRIMARY]],
	["Rock: drop it", [ABILITY_SECONDARY]],
	["Rock: push away / pull closer (while holding)", [MANIPULATE_PUSH, MANIPULATE_PULL]],
	["Rock: hold and move the mouse to turn it, wheel to roll it · tap to square it up", [TURN_HELD]],
	["Water: click on water (or standing in it) to draw it out", [ABILITY_PRIMARY]],
	["Water: how much to draw (while aiming at water)", [MANIPULATE_PUSH, MANIPULATE_PULL]],
	["Water: click on water in the air to take hold of it", [ABILITY_PRIMARY]],
	["Water: click to throw (hold to charge) · let go of it", [ABILITY_PRIMARY, ABILITY_SECONDARY]],
	["Water: push away / pull closer (while holding)", [MANIPULATE_PUSH, MANIPULATE_PULL]],
	["Reset the arena", [RESET_ARENA]],
	["Show or hide controls", [TOGGLE_HELP]],
	["Debug info (FPS, speed)", [TOGGLE_DEBUG]],
	["Test: hit yourself (knockback)", [DEBUG_SELF_HIT]],
	["Test: change the earth mastery level", [DEBUG_MASTERY]],
	["Prototype: giant water on / off (draw a whole pond as one surface)", [DEBUG_GIANT_WATER]],
	["Prototype: giant water held: ball / wall · send it as a wave", [DEBUG_WATER_FORM, DEBUG_WATER_WAVE]],
	["Pause and free the mouse", [PAUSE]],
]


## Replaces {primary}, {secondary}... in a hint written by game logic with the keys currently
## bound to those logical buttons, {adjust} with the push/pull keys, {switch} with the element
## switch key and {turn} with the key that turns a held object.
static func fill_key_names(text: String) -> String:
	for button_name: StringName in INTENT_BUTTON_ACTIONS:
		text = text.replace("{%s}" % button_name, first_key_name(INTENT_BUTTON_ACTIONS[button_name]))
	if text.contains("{switch}"):
		text = text.replace("{switch}", first_key_name(SWITCH_ELEMENT))
	if text.contains("{turn}"):
		text = text.replace("{turn}", first_key_name(TURN_HELD))
	var push := first_key_name(MANIPULATE_PUSH)
	var pull := first_key_name(MANIPULATE_PULL)
	var adjust := "Wheel" if push.begins_with("Wheel") and pull.begins_with("Wheel") else push + "/" + pull
	return text.replace("{adjust}", adjust)


## Text for the first key bound to each action, e.g. "W A S D" or "Wheel Up / Wheel Down".
static func keys_text(actions: Array) -> String:
	var parts := PackedStringArray()
	var multi_word := false
	for action: StringName in actions:
		var key_name := first_key_name(action)
		multi_word = multi_word or key_name.contains(" ")
		parts.append(key_name)
	return (" / " if multi_word else " ").join(parts)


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
