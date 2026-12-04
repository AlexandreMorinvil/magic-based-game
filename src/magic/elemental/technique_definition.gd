class_name TechniqueDefinition
extends Resource
## One technique of an element (water: a ball, a wall, a wave...): a way its abilities shape what
## they bend. An element lists its techniques in order (ElementDefinition.techniques), and that list
## is the hotbar: slot 1 is the first, and the number keys pick one (CharacterIntent.technique_slot).
## The ability of the element in hand reads which one is picked (MagicSystem.get_technique()) and
## decides what that means; the technique itself is only its name and what the HUD shows.

## What the abilities know it by (e.g. &"ball").
@export var id: StringName
## Its name in the hotbar.
@export var display_name := ""
## One line on what it does (for the help panel and tooltips).
@export_multiline var description := ""
