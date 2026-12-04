class_name CharacterIntent
extends RefCounted
## What a character wants to do during one physics tick.
##
## Filled by a CharacterController (local input, AI, or later a network peer) and read by
## GameCharacter and its magic. Plain data only: no references to input devices, cameras or
## UI, so intents could later be recorded, replayed or sent over a network.

## Logical buttons for magic. What each one does is decided by the character's magic system
## (from its data), so the same intent works for any kind of magic.
const BUTTON_NAMES: Array[StringName] = [&"primary", &"secondary"]

## Desired movement on the ground: x = right, y = forward, length <= 1.
var move := Vector2.ZERO
## Yaw (radians) of the frame `move` is expressed in. For the local player: the camera yaw.
var view_yaw := 0.0
## True only on the tick the dash button went down: a dash (a dodge) along `move`.
var dash_pressed := false
## Sprint on the ground. For the player: the dash button is
## held, or a direction key was tapped twice (PlayerInput's DOUBLE_TAP mode).
var sprint := false
## True only on the tick the jump button went down.
var jump_pressed := false
## Held: a higher jump; held after a press in the air: a glide.
var jump_held := false
## True only on the tick the slam button went down: dive from the air.
var slam_pressed := false
## True only on the tick the switch button went down: the magic changes element (ElementalMagic).
var switch_element_pressed := false
## Only on the tick a hotbar slot was picked (the number keys): its index (0 is slot 1), else -1.
## The magic makes that slot's technique (ElementDefinition.techniques) the one in use.
var technique_slot := -1
## Only on the tick a technique is picked by its id (an AI controller): e.g. &"wall", else &"".
## Ignored when the element in hand has no technique of that id.
var technique := &""

## Aim ray, usually from the camera through the crosshair.
var aim_origin := Vector3.ZERO
var aim_direction := Vector3.FORWARD
## The point under the crosshair, or the end of the ray when nothing was hit.
var aim_point := Vector3.ZERO
var aim_normal := Vector3.UP
var aim_has_hit := false
## The aim point is exactly where to throw (an AI's aim, worked out from where its target will be):
## abilities throw at `aim_point` instead of at what their own ray along the aim meets.
var aim_exact := false
## When true the character faces the aim direction (combat stance) instead of where it moves.
var face_aim := false

var buttons: Dictionary[StringName, IntentButton] = {}
## Fine adjustment steps this tick (mouse wheel): positive = push away, negative = pull closer.
var adjust := 0
## Held: the caster is turning what it holds (the wheel rolls it rather than pushing it).
var turning := false
## How far to turn what it holds this tick (radians), around axes of the aim: x tips it around
## the aim's horizontal right axis (positive: the side facing the caster goes down), y turns it
## around the vertical (positive: that side goes right), z rolls it around the aim (positive:
## clockwise as the caster sees it).
var turn := Vector3.ZERO
## True only on the tick a quick tap of the turn button asks to square what it holds up.
var square_up_pressed := false


func _init() -> void:
	for button_name in BUTTON_NAMES:
		buttons[button_name] = IntentButton.new()


## The logical button with this name, or null if there is none.
func button(button_name: StringName) -> IntentButton:
	return buttons.get(button_name)


## Clears per-tick inputs. View and aim are kept so a controller that skips a tick doesn't
## snap them back to defaults.
func clear() -> void:
	move = Vector2.ZERO
	dash_pressed = false
	sprint = false
	jump_pressed = false
	jump_held = false
	slam_pressed = false
	switch_element_pressed = false
	technique_slot = -1
	technique = &""
	face_aim = false
	aim_exact = false
	adjust = 0
	turning = false
	turn = Vector3.ZERO
	square_up_pressed = false
	for state in buttons.values():
		(state as IntentButton).clear()
