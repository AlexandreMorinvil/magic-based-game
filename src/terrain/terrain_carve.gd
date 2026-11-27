@tool
class_name TerrainCarve
extends RefCounted
## The region of matter one extraction takes from the terrain. It is set against the surface the
## matter is taken from and reaches a little above it, so the chunk includes a piece of that
## surface (flat where the ground was flat). Two shapes:
##
## - BLOCK: a squared-off block cut straight into the surface, with flat sides and a flat bottom.
##   It comes out as a block of earth and leaves a rectangular pit. What earth magic pulls by
##   default.
## - LUMP: a lumpy ball sunk into the surface, rounded and irregular underneath. It leaves a
##   bowl. Kept for abilities that scoop matter out rather than cut it.
##
## Where there is less matter in the region (the edge of a hole, a thin wall), the chunk is
## smaller: it is the matter really there.

enum Shape { BLOCK, LUMP }

## A lump whose radius is this share of a block's width holds about as much matter as the block.
const LUMP_RADIUS_PER_WIDTH := 0.7

## Block: how far it reaches above the surface, relative to its width, so the chunk's top is the
## real surface even where that isn't flat.
const BLOCK_HEADROOM := 0.3
## Block: depth under the surface relative to its width (random within this range).
const BLOCK_DEPTH_MIN := 0.88
const BLOCK_DEPTH_MAX := 1.05
## Block: how much longer than wide it may be (0.1 = up to 10% longer one way, shorter the other).
const BLOCK_STRETCH := 0.1

## Lump: how deep its centre sits under the surface, relative to the radius.
const SINK := 0.35
## Lump: flattening along the surface normal (1 = round).
const DEPTH_SCALE := 0.85
## Lump: number of random bulges and dents, and their strength relative to the radius.
const LOBES := 5
const LOBE_STRENGTH := 0.17

var shape := Shape.BLOCK
## Middle of the region: the lump's centre, or the middle of the block.
var center := Vector3.ZERO
## Lump: its radius. Block: half its width.
var radius := 0.5
## Outward normal of the surface the chunk is taken from: it comes out this way.
var normal := Vector3.UP
## The region's axes: x across, y along the normal, z along its facing (a block's sides line up
## with x and z).
var basis := Basis.IDENTITY
## Block: half its size along x, y and z of `basis`.
var half_extents := Vector3.ONE * 0.5

var _to_local := Basis.IDENTITY
var _lobe_directions: Array[Vector3] = []
var _lobe_amounts := PackedFloat32Array()


## A region of the given shape taken from the surface at `point`, facing `surface_normal`.
## `size` is a block's width; a lump of the same size holds about as much matter. A block's
## sides line up with `facing` (any direction: only its part along the surface counts). The
## same seed always gives the same shape.
static func shaped(kind: Shape, point: Vector3, surface_normal: Vector3, facing: Vector3, size: float, seed_value: int) -> TerrainCarve:
	if kind == Shape.LUMP:
		return lump(point, surface_normal, size * LUMP_RADIUS_PER_WIDTH, seed_value)
	return block(point, surface_normal, facing, size, seed_value)


## A block about `width` (m) wide and as deep, cut into the surface at `point`.
static func block(point: Vector3, surface_normal: Vector3, facing: Vector3, width: float, seed_value: int) -> TerrainCarve:
	var carve := TerrainCarve.new()
	carve.shape = Shape.BLOCK
	carve.normal = surface_normal.normalized()
	carve.basis = _frame(carve.normal, facing)
	carve._to_local = carve.basis.transposed()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var stretch := 1.0 + rng.randf_range(-BLOCK_STRETCH, BLOCK_STRETCH)
	var depth := width * rng.randf_range(BLOCK_DEPTH_MIN, BLOCK_DEPTH_MAX)
	var headroom := width * BLOCK_HEADROOM
	carve.half_extents = Vector3(width * stretch, depth + headroom, width / stretch) * 0.5
	carve.center = point + carve.normal * (headroom - depth) * 0.5
	carve.radius = width * 0.5
	return carve


## A lump of `lump_radius` (m) sunk into the surface at `point`.
static func lump(point: Vector3, surface_normal: Vector3, lump_radius: float, seed_value: int) -> TerrainCarve:
	var carve := TerrainCarve.new()
	carve.shape = Shape.LUMP
	carve.normal = surface_normal.normalized()
	carve.radius = lump_radius
	carve.center = point - carve.normal * lump_radius * SINK
	carve.basis = Basis(Vector3.RIGHT, PI) if carve.normal.y < -0.999 else Basis(Quaternion(Vector3.UP, carve.normal))
	carve._to_local = carve.basis.transposed()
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
	if shape == Shape.BLOCK:
		var q := local.abs() - half_extents
		var outside := Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length()
		return -(outside + minf(maxf(q.x, maxf(q.y, q.z)), 0.0))
	local.y /= DEPTH_SCALE
	var distance := local.length()
	var reach := radius
	if distance > 0.0001:
		var direction := local / distance
		for i in _lobe_directions.size():
			var along := direction.dot(_lobe_directions[i])
			# Squared terms stretch the ball, cubed ones push one side out and the other in.
			var lobe := along * along if i % 2 == 0 else along * along * along
			reach += radius * _lobe_amounts[i] * lobe
	reach = clampf(reach, radius * 0.65, radius * 1.3)
	return (reach - distance) * DEPTH_SCALE


## World box containing the whole region.
func get_bounds() -> AABB:
	if shape == Shape.BLOCK:
		return (Transform3D(basis, center) * AABB(-half_extents, half_extents * 2.0)).grow(0.05)
	var half := Vector3.ONE * (radius * 1.3 + 0.05)
	return AABB(center - half, half * 2.0)


## Half the width of the opening the chunk leaves in a flat surface (m).
func get_surface_radius() -> float:
	if shape == Shape.BLOCK:
		return (half_extents.x + half_extents.z) * 0.5
	return radius * sqrt(1.0 - SINK * SINK)


## The opening the chunk leaves in a flat surface, for markers: "outline" (&"square" or
## &"circle"), "radius" (half its width, m), "half_size" (Vector2: half its size across and along
## the facing, m) and "basis" (x across, y along the normal, z along the facing).
func get_opening() -> Dictionary:
	var half_size := Vector2(half_extents.x, half_extents.z) if shape == Shape.BLOCK else Vector2.ONE * get_surface_radius()
	return {
		"outline": &"square" if shape == Shape.BLOCK else &"circle",
		"radius": get_surface_radius(),
		"half_size": half_size,
		"basis": basis,
	}


## Axes with y along `up` and z along `facing` as seen on the plane across `up`.
static func _frame(up: Vector3, facing: Vector3) -> Basis:
	var forward := facing - up * facing.dot(up)
	if forward.length_squared() < 0.0001:
		# Facing straight out of the surface: any direction along it will do.
		var helper := Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT
		forward = helper - up * helper.dot(up)
	forward = forward.normalized()
	return Basis(up.cross(forward), up, forward)
