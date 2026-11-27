class_name IntentButton
extends RefCounted
## State of one logical button during one physics tick (part of a CharacterIntent).
## A very quick tap can be pressed and released within the same tick.

## Down at the end of this tick.
var held := false
## Went down during this tick.
var pressed := false
## Went up during this tick.
var released := false


func set_state(is_held: bool, was_pressed: bool, was_released: bool) -> void:
	held = is_held
	pressed = was_pressed
	released = was_released


func clear() -> void:
	held = false
	pressed = false
	released = false
