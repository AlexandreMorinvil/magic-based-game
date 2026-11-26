class_name CharacterController
extends Node
## Base class for whatever drives a GameCharacter: local player input, the training dummy,
## AI, or later a network peer. Add one as a child of the character; the character asks it
## to fill its intent at the start of every physics tick.


## Fills `intent` for this tick. The intent's per-tick inputs were cleared just before.
func update_intent(_intent: CharacterIntent, _character: GameCharacter, _delta: float) -> void:
	pass
