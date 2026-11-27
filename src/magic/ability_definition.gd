@abstract
class_name AbilityDefinition
extends Resource
## Data describing one ability: its name, the logical button that triggers it and, in each
## subclass, its tuning values. Abilities are configured in .tres files under data/, so they
## can be tuned (or turned into variants) in the Inspector without touching code.

@export var id: StringName
@export var display_name := ""
@export_multiline var description := ""
## The CharacterIntent button that triggers it (&"primary", &"secondary").
@export var trigger_button: StringName = &"primary"
## Colour used by the HUD.
@export var color := Color(0.85, 0.6, 0.35)


## Creates the runtime state of this ability for one caster.
@abstract func create_ability(magic: MagicSystem) -> Ability
