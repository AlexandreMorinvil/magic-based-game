class_name Ballistics
extends RefCounted
## Projectile helpers shared by every thrower (player abilities, the turret dummy later).


## Launch velocity of magnitude `speed` that makes a projectile under `gravity` (m/s², positive,
## pulling down) pass through `to`, using the flatter of the two possible arcs. When the target
## is out of reach the projectile is sent straight at it, so it still goes where it was aimed.
static func launch_velocity(from: Vector3, to: Vector3, speed: float, gravity: float) -> Vector3:
	var offset := to - from
	var flat := Vector3(offset.x, 0.0, offset.z)
	var distance := flat.length()
	if distance < 0.01 or gravity <= 0.0:
		return offset.normalized() * speed
	var height := offset.y
	var speed_squared := speed * speed
	var discriminant := speed_squared * speed_squared - gravity * (gravity * distance * distance + 2.0 * height * speed_squared)
	if discriminant < 0.0:
		return offset.normalized() * speed
	var angle := atan((speed_squared - sqrt(discriminant)) / (gravity * distance))
	return flat / distance * cos(angle) * speed + Vector3.UP * sin(angle) * speed
