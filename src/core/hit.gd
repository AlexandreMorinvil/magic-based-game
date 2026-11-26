class_name Hit
extends RefCounted
## One physical hit delivered to something that can take it (characters now; walls and
## other objects later). Every magic system describes its impacts with this same type,
## so receivers don't need to know which element or system caused them.

## Health removed from the receiver.
var damage := 0.0
## Momentum transferred to the receiver, in kg·m/s. Receivers divide it by their own mass,
## so the same hit moves a light target further than a heavy one.
var impulse := Vector3.ZERO
## World-space point of impact.
var position := Vector3.ZERO
## The node responsible (a character, a rock...). May be null.
var source: Node = null
## Free-form tags for future interactions, e.g. &"earth" or &"blunt".
var tags: Array[StringName] = []


static func create(hit_damage: float, hit_impulse: Vector3, hit_position: Vector3, hit_source: Node = null) -> Hit:
	var hit := Hit.new()
	hit.damage = hit_damage
	hit.impulse = hit_impulse
	hit.position = hit_position
	hit.source = hit_source
	return hit
