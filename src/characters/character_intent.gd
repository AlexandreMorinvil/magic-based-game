class_name CharacterIntent
extends RefCounted
## What a character wants to do during one physics tick.
##
## Filled by a CharacterController (local input, AI, or later a network peer) and read by
## GameCharacter (and, from Stage 2, by its abilities). Plain data only: no references to
## input devices, cameras or UI, so intents could later be recorded, replayed or sent over
## a network.

## Desired movement on the ground: x = right, y = forward, length <= 1.
var move := Vector2.ZERO
## Yaw (radians) of the frame `move` is expressed in. For the local player: the camera yaw.
var view_yaw := 0.0
var run := false
## True only on the tick the jump button went down.
var jump_pressed := false
var jump_held := false

## Aim ray, usually from the camera through the crosshair.
var aim_origin := Vector3.ZERO
var aim_direction := Vector3.FORWARD
## The point under the crosshair, or the end of the ray when nothing was hit.
var aim_point := Vector3.ZERO
var aim_normal := Vector3.UP
var aim_has_hit := false
## When true the character faces the aim direction (combat stance) instead of where it moves.
var face_aim := false


## Clears per-tick inputs. View and aim are kept so a controller that skips a tick doesn't
## snap them back to defaults.
func clear() -> void:
	move = Vector2.ZERO
	run = false
	jump_pressed = false
	jump_held = false
	face_aim = false
