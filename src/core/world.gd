class_name World
extends Node3D
## Owns everything that exists in the arena: the static arena, the characters, and the
## objects created during play. Provides spawning (with per-kind limits), the arena reset,
## and an event channel that presentation (effects, sound) listens to.

signal reset_performed
## Something happened that effects or sound may want to show, e.g. &"impact" or
## &"rock_extracted". Game logic never depends on it; it is purely for presentation.
signal effect_requested(kind: StringName, at: Vector3, details: Dictionary)

## Maximum number of objects of each kind alive at once (browser performance budget).
## When a new one would exceed it, the oldest one that isn't being held disappears.
const OBJECT_LIMITS: Dictionary[StringName, int] = {
	&"rock": 20,
	&"fragment": 30,
	&"mark": 30,
}

@onready var arena: Arena = $Arena
@onready var characters: Node3D = $Characters
## Everything created during play (rocks, walls, pillars, fragments, marks) lives here,
## so a reset can remove all of it at once.
@onready var spawned: Node3D = $Spawned
@onready var player: GameCharacter = $Characters/Player

var _objects_by_kind: Dictionary[StringName, Array] = {}


func _ready() -> void:
	for child in characters.get_children():
		var character := child as GameCharacter
		if character != null:
			character.world = self


## The World a node belongs to (searching up the tree), or null.
static func of(node: Node) -> World:
	var current := node
	while current != null:
		var found := current as World
		if found != null:
			return found
		current = current.get_parent()
	return null


## Adds an object created during play. reset_arena() removes it. When `kind` has a limit in
## OBJECT_LIMITS, the oldest objects of that kind are removed to stay within it.
func spawn(node: Node3D, kind: StringName = &"") -> void:
	spawned.add_child(node)
	if kind == &"":
		return
	if not _objects_by_kind.has(kind):
		_objects_by_kind[kind] = []
	var list: Array = _objects_by_kind[kind]
	list.append(node)
	_enforce_limit(kind)


## Sends a presentation event (see effect_requested).
func emit_effect(kind: StringName, at: Vector3, details: Dictionary = {}) -> void:
	effect_requested.emit(kind, at, details)


## Removes everything created during play and puts every character back at its spawn point.
func reset_arena() -> void:
	# Characters first, so abilities let go of their objects before those are removed.
	for child in characters.get_children():
		var character := child as GameCharacter
		if character != null:
			character.reset_to_spawn()
	arena.reset()
	for child in spawned.get_children():
		spawned.remove_child(child)
		child.queue_free()
	_objects_by_kind.clear()
	reset_performed.emit()


func get_spawned_count() -> int:
	return spawned.get_child_count()


## Number of live objects of a kind (as counted for OBJECT_LIMITS).
func count_objects(kind: StringName) -> int:
	_prune(kind)
	return _objects_by_kind.get(kind, []).size()


func _enforce_limit(kind: StringName) -> void:
	var limit: int = OBJECT_LIMITS.get(kind, -1)
	if limit < 0:
		return
	_prune(kind)
	var list: Array = _objects_by_kind[kind]
	var index := 0
	while list.size() > limit and index < list.size():
		var candidate: Node = list[index]
		var object := candidate as PhysicalObject
		if object != null and object.holder != null:
			index += 1 # Never take an object out of someone's hands.
			continue
		list.remove_at(index)
		if object != null:
			object.dissolve()
		else:
			candidate.queue_free()


func _prune(kind: StringName) -> void:
	if not _objects_by_kind.has(kind):
		return
	var list: Array = _objects_by_kind[kind]
	for i in range(list.size() - 1, -1, -1):
		var node: Variant = list[i] # Untyped: the object may already be freed.
		if not is_instance_valid(node) or (node as Node).is_queued_for_deletion():
			list.remove_at(i)
		else:
			var object := node as PhysicalObject
			if object != null and object.is_dissolving():
				list.remove_at(i)
