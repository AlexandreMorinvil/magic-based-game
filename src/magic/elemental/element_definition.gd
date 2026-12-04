class_name ElementDefinition
extends Resource
## Data for one element of elemental magic (earth and water now; fire and air later): its name,
## colour, the abilities that wielding it gives, and its techniques (the hotbar). See
## data/magic/earth/earth.tres and data/magic/water/water.tres.

@export var id: StringName = &"earth"
@export var display_name := "Earth"
@export var color := Color(0.80, 0.56, 0.30)
@export var abilities: Array[AbilityDefinition] = []
## Its techniques, in hotbar order (slot 1 first). A null entry is an empty slot. Empty: the element
## has no techniques (yet), and its abilities work as they always did.
@export var techniques: Array[TechniqueDefinition] = []
