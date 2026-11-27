@tool
class_name TerrainCarve
extends RefCounted
## The region of matter one extraction takes from the terrain: a lumpy ball sunk into the
## surface, so the chunk includes a piece of the surface itself (flat where the ground was flat)
## and breaks off rounded and irregular underneath. Where there is less matter in the region
## (the edge of a hole, a thin wall), the chunk is smaller.

## How deep the centre sits under the surface, relative to the radius.
const SINK := 0.35
## Flattening along the surface normal (1 = round).
const DEPTH_SCALE := 0.85
## Number of random bulges and dents, and their strength relative to the radius.
const LOBES := 5
const LOBE_STRENGTH := 0.17

var center := Vector3.ZERO
var radius := 0.5
## Outward normal of the surface the chunk is taken from: it comes out this way.
var normal := Vector3.UP

var _to_local := Basis.IDENTITY
var _lobe_directions: Array[Vector3] = []
var _lobe_amounts := PackedFloat32Array()


## A region of `chunk_radius` (m) taken from the surface at `point`, facing `surface_normal`.
## The same seed always gives the same shape.
static func at_surface(point: Vector3, surface_normal: Vector3, chunk_radius: float, seed_value: int) -> TerrainCarve:
	var carve := TerrainCarve.new()
	carve.normal = surface_normal.normalized()
	carve.radius = chunk_radius
	carve.center = point - carve.normal * chunk_radius * SINK
	var frame := Basis(Vector3.RIGHT, PI) if carve.normal.y < -0.999 else Basis(Quaternion(Vector3.UP, carve.normal))
	carve._to_local = frame.transposed()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for i in LOBES:
		var direction := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		carve._lobe_directions.append(direction.normalized() if direction.length_squared() > 0.01 else Vector3.RIGHT)
		carve._lobe_amounts.append(rng.randf_range(-LOBE_STRENGTH, LOBE_STRENGTH))
	return carve


## Approximate signed distance (m) to the edge of the region: positive inside.
func density(at: Vector3) -> float:
	var local := _to_local * (at - center)
	local.y /= DEPTH_SCALE
	var distance := local.length()
	var reach := radius
	if distance > 0.0001:
		var direction := local / distance
		for i in _lobe_directions.size():
			var along := direction.dot(_lobe_directions[i])
			# Squared terms stretch the ball, cubed ones push one side out and the other in.
			var shape := along * along if i % 2 == 0 else along * along * along
			reach += radius * _lobe_amounts[i] * shape
	reach = clampf(reach, radius * 0.65, radius * 1.3)
	return (reach - distance) * DEPTH_SCALE


## World box containing the whole region.
func get_bounds() -> AABB:
	var half := Vector3.ONE * (radius * 1.3 + 0.05)
	return AABB(center - half, half * 2.0)


## Radius of the opening the chunk leaves in a flat surface (m).
func get_surface_radius() -> float:
	return radius * sqrt(1.0 - SINK * SINK)
