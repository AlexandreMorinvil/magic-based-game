@abstract
class_name Ability
extends RefCounted
## Runtime state of one ability for one caster, created from an AbilityDefinition.
##
## Its MagicSystem calls tick() every physics tick, after the caster has moved. Abilities act
## on the shared world only: they spawn and move PhysicalObjects and deliver Hits, so what
## they create interacts with everything else in the arena, whatever magic made it.
## Abilities never read input devices; they read the caster's CharacterIntent.

var definition: AbilityDefinition
var magic: MagicSystem
## The character using the ability.
var caster: GameCharacter:
	get:
		return magic.character
## The world the caster is in.
var world: World:
	get:
		return magic.character.world


func _init(ability_definition: AbilityDefinition, owner_magic: MagicSystem) -> void:
	definition = ability_definition
	magic = owner_magic


## Advances the ability by one physics tick.
@abstract func tick(intent: CharacterIntent, delta: float) -> void


## Stops whatever is in progress (the caster was defeated, the arena was reset...).
func cancel() -> void:
	pass


## True while the ability is in use (pulling, holding, channelling...).
func is_active() -> bool:
	return false


## True while it holds something ready to be thrown (a rock, water): the trigger would now wind up a
## throw. (An AI caster waits for this before it aims its throw.)
func is_holding() -> bool:
	return false


## Whether the caster should turn to face where it aims.
func wants_aim_stance() -> bool:
	return is_active()


## Movement speed factor while in use (1 = unaffected).
func get_move_speed_multiplier() -> float:
	return 1.0


## Context help for the HUD. Logical buttons are written {primary}, {secondary}, {adjust};
## the HUD replaces them with the keys currently bound to them.
func get_hint() -> String:
	return ""


## What the ability would affect right now, for the target marker. Keys: "kind"
## (StringName), "position" (Vector3), "radius" (float), "valid" (bool), optionally "object",
## and optionally the outline's shape: "outline" (&"square" or &"circle"), "normal" (Vector3),
## "half_size" (Vector2) and "basis" (Basis), as TerrainCarve.get_opening() gives them.
## Empty when there is nothing to show.
func get_target_preview() -> Dictionary:
	return {}


## Progress (0..1) of a charge or accumulation in progress, or -1 when there is none.
func get_charge() -> float:
	return -1.0


## World point the caster's hands should reach towards, or null (body animation only).
func get_focus_point() -> Variant:
	return null


## The object the ability is holding or moving, or null (the camera frames big ones).
func get_held_object() -> PhysicalObject:
	return null


## True while it holds something the caster can turn (CharacterIntent.turn): the player's mouse
## then turns that instead of the view while the turn button is held.
func can_turn_held() -> bool:
	return false


## A short line about what the ability can do at the caster's level, for the HUD (e.g. "lifts
## up to 2.5 t"), or "".
func get_status_text() -> String:
	return ""
