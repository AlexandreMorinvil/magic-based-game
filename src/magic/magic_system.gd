@abstract
class_name MagicSystem
extends Node
## Base class for a kind of magic a character can wield.
##
## Elemental manipulation is one kind (ElementalMagic). Future kinds, with their own resources,
## activation rules and targeting, extend this class too: nothing here assumes elements.
## A MagicSystem is a child node of a GameCharacter, which ticks it every physics tick after
## moving. Every kind acts on the same shared things (characters through Hit, PhysicalObjects,
## the World), which is what lets different kinds of magic interact.
##
## The query methods below let the HUD, target marker and body animation present any kind of
## magic without knowing which kind it is.

## Highest mastery level.
const MAX_MASTERY := 4

## Emitted when the abilities it provides change (an elemental wielder switched elements): the HUD
## lists them again.
signal abilities_changed

## How skilled the wielder is with this magic, from 1 (a beginner) to MAX_MASTERY. Abilities
## scale with it: an earth bender of a higher level lifts heavier rock, and sooner. There is no
## progression yet: it is set here, or changed with a test key while playing.
@export_range(1, 4) var mastery := 2:
	set(value):
		mastery = clampi(value, 1, MAX_MASTERY)

## A dormant system is not ticked (see GameCharacter): its wielder doesn't use magic for now (the
## training dummy, until it is set to attack).
@export var dormant := false

## Runtime abilities this system provides now (filled by subclasses).
var abilities: Array[Ability] = []
## The character wielding this magic.
var character: GameCharacter:
	get:
		return get_parent() as GameCharacter


## Runs the system for one physics tick: reads the intent and drives the abilities.
@abstract func tick(intent: CharacterIntent, delta: float) -> void


## True if an ability may spend `cost` of this system's resource right now.
func can_pay(_cost: float) -> bool:
	return true


## Spends `cost` of this system's resource. Returns false (spending nothing) if it can't.
func pay(_cost: float) -> bool:
	return true


## Stops everything in progress. With `restore`, resources are refilled too (reset, respawn).
func cancel_all(_restore: bool) -> void:
	for ability in abilities:
		ability.cancel()


func get_display_name() -> String:
	return String(name)


## What switching (element, mode...) would change to, for the HUD, with the switch key written
## {switch} (e.g. "{switch} Water"), or "" when there is nothing to switch to.
func get_switch_hint() -> String:
	return ""


## Resource bars for the HUD: dictionaries with "name", "value", "max" and "color".
func get_resource_bars() -> Array[Dictionary]:
	return []


## Abilities for the HUD: dictionaries with "name", "button", "active" and "color".
func get_ability_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for ability in abilities:
		entries.append({
			"name": ability.definition.display_name,
			"button": ability.definition.trigger_button,
			"active": ability.is_active(),
			"color": ability.definition.color,
		})
	return entries


## The technique in use (see TechniqueDefinition), or &"" when the magic in hand has none.
func get_technique() -> StringName:
	return &""


## The hotbar for the HUD: one dictionary per slot, slot 1 first, with "name" ("" for an empty
## slot), "selected" (bool) and "color". Empty when the magic has no techniques at all.
func get_hotbar() -> Array[Dictionary]:
	return []


## The ability in use, or null.
func get_active_ability() -> Ability:
	for ability in abilities:
		if ability.is_active():
			return ability
	return null


func get_hint() -> String:
	var active := get_active_ability()
	if active != null:
		return active.get_hint()
	for ability in abilities:
		var hint := ability.get_hint()
		if hint != "":
			return hint
	return ""


func get_target_preview() -> Dictionary:
	var active := get_active_ability()
	if active != null:
		return active.get_target_preview()
	for ability in abilities:
		var preview := ability.get_target_preview()
		if not preview.is_empty():
			return preview
	return {}


func get_charge() -> float:
	for ability in abilities:
		var charge := ability.get_charge()
		if charge >= 0.0:
			return charge
	return -1.0


func get_focus_point() -> Variant:
	for ability in abilities:
		var point: Variant = ability.get_focus_point()
		if point != null:
			return point
	return null


## The object an ability is holding or moving, or null.
func get_held_object() -> PhysicalObject:
	for ability in abilities:
		var held := ability.get_held_object()
		if held != null:
			return held
	return null


## True if an ability holds something the caster can turn.
func can_turn_held() -> bool:
	for ability in abilities:
		if ability.can_turn_held():
			return true
	return false


## One line for the HUD: the mastery level and what the abilities can do at it.
func get_status_text() -> String:
	var parts := PackedStringArray(["%s mastery %d" % [get_display_name(), mastery]])
	for ability in abilities:
		var text := ability.get_status_text()
		if text != "":
			parts.append(text)
	return " · ".join(parts)


func wants_aim_stance() -> bool:
	for ability in abilities:
		if ability.wants_aim_stance():
			return true
	return false


func get_move_speed_multiplier() -> float:
	var multiplier := 1.0
	for ability in abilities:
		multiplier *= ability.get_move_speed_multiplier()
	return multiplier
