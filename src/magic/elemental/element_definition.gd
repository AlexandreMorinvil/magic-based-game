class_name ElementDefinition
extends Resource
## Data for one element of elemental magic (earth and water now; fire and air later): its name,
## colour and the abilities that wielding it gives. See data/magic/earth/earth.tres and
## data/magic/water/water.tres.

@export var id: StringName = &"earth"
@export var display_name := "Earth"
@export var color := Color(0.80, 0.56, 0.30)
@export var abilities: Array[AbilityDefinition] = []
