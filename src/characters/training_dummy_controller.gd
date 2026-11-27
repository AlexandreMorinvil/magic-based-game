class_name TrainingDummyController
extends CharacterController
## Drives the training dummy. It stands at its post facing its target (the player). After a
## knockback it waits until it has settled, then hops back to its post.
## (Turret mode, where it throws rocks, arrives in Stage 3.)

## Seconds of calm before it heads back to its post.
@export var return_delay := 1.2
## Distance (m) from its post that counts as "home".
@export var home_tolerance := 0.35

## What it faces. Set by Main (the player).
var target: Node3D

var _calm_time := 0.0


func update_intent(intent: CharacterIntent, character: GameCharacter, delta: float) -> void:
	if target != null:
		intent.face_aim = true
		intent.aim_direction = (target.global_position - character.global_position).normalized()
	if character.is_staggered() or not character.is_on_floor():
		_calm_time = 0.0
		return
	_calm_time += delta
	var to_home := character.spawn_position - character.global_position
	to_home.y = 0.0
	if to_home.length() <= home_tolerance or _calm_time < return_delay:
		return
	# Movement in world space: view yaw 0 means "forward" is -Z.
	intent.view_yaw = 0.0
	intent.move = Vector2(to_home.x, -to_home.z).normalized() * clampf(to_home.length() / 1.5, 0.3, 1.0)
