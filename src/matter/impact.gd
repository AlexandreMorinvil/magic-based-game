class_name Impact
extends RefCounted
## One blow to matter (a rock, the ground): what Breakage turns into a dent, a crack, a split or a
## shatter. It is to matter what a Hit is to a character, and every source describes its blows
## with it: a rock knocking into another (Rock), a blast (Breakage.blast()), and later a fireball,
## a spike or a sword. The receiver decides what the energy does to it from its own mechanics.

## Energy (J) the struck matter takes from the blow: its share of what the blow spends.
var energy := 0.0
## Where it struck (world space), on the struck matter's surface.
var position := Vector3.ZERO
## Which way the blow drives into the matter (world space, unit length).
var direction := Vector3.DOWN
## How wide the blow lands (m): the radius of the contact patch, 0 for a point.
var radius := 0.0
## What struck (a rock, a character, a spell). May be null.
var source: Node = null
## Free-form tags, e.g. &"earth" or &"blast".
var tags: Array[StringName] = []


static func create(blow_energy: float, at: Vector3, into: Vector3, contact_radius: float = 0.0, blow_source: Node = null) -> Impact:
	var impact := Impact.new()
	impact.energy = blow_energy
	impact.position = at
	impact.direction = into.normalized() if into.length_squared() > 1e-8 else Vector3.DOWN
	impact.radius = contact_radius
	impact.source = blow_source
	return impact
