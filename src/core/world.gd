class_name World
extends Node3D
## Owns everything that exists in the arena: the static arena, the characters, and the
## physical objects created during play. Provides spawning and the arena reset.

signal reset_performed

@onready var arena: Arena = $Arena
@onready var characters: Node3D = $Characters
## Everything created during play (rocks, walls, pillars, fragments, marks) lives here,
## so a reset can remove all of it at once.
@onready var spawned: Node3D = $Spawned
@onready var player: GameCharacter = $Characters/Player


## Adds an object created during play. reset_arena() will remove it.
func spawn(node: Node) -> void:
	spawned.add_child(node)


## Removes everything created during play and puts every character back at its spawn point.
func reset_arena() -> void:
	for child in spawned.get_children():
		spawned.remove_child(child)
		child.queue_free()
	arena.reset()
	for child in characters.get_children():
		var character := child as GameCharacter
		if character != null:
			character.reset_to_spawn()
	reset_performed.emit()


func get_spawned_count() -> int:
	return spawned.get_child_count()
