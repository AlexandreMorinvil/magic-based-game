class_name WaterStream
extends MeshInstance3D
## Water running out of a rock's hollow (WaterPocket), drawn as one stream instead of a string of
## separate balls: a tube from the lip of the rim through each mass of water that ran out
## (WaterBlob), from the newest to the oldest, rounded off at its ends, thinner where it falls
## faster. Each mass still falls and
## splashes on its own; the stream only draws them together (it hides the masses it draws).
##
## Where two masses have drawn apart, the tube between them narrows (a neck), and past MAX_GAP it
## breaks: the stream falls in pieces, and a mass alone is drawn as itself again. While water runs
## out (feed()), the stream starts at the lip, so the water is seen leaving the rock.
##
## WaterPocket makes one when it starts pouring. It lives under World and frees itself once its
## masses have all splashed and nothing feeds it.

## Sides of the tube, and samples along it between two masses.
const SIDES := 8
const STEPS := 3
## Two masses further apart than this many times their radius (and at least MIN_GAP, m) are not
## joined.
const MAX_GAP_RADII := 7.0
const MIN_GAP := 0.8
## How much the tube narrows between two masses as they draw apart (share of its radius).
const NECK := 0.6
## Falling faster, water stretches thinner (the same water over a longer way): at a mass moving
## faster than THIN_SPEED (m/s) the tube is narrower by the square root of the ratio, down to
## THINNEST of the mass's radius.
const THIN_SPEED := 2.0
const THINNEST := 0.45
## The lip feeds the stream for this long (s) after water last ran out over it, and is drawn this
## much narrower than the newest mass.
const FEED_TIME := 0.2
const LIP_RADIUS := 0.7
## Rings rounding off each end.
const CAP_RINGS := 3

var _blobs: Array[WaterBlob] = []
var _hidden: Dictionary[int, WaterBlob] = {}
var _source: Node3D
var _source_point := Vector3.ZERO
var _fed_until := -1.0
var _mesh: ArrayMesh


func _init() -> void:
	name = "WaterStream"
	top_level = true
	# Drawn each frame from the masses' interpolated positions.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh = ArrayMesh.new()
	mesh = _mesh
	material_override = GameMaterials.water_stream()


func _exit_tree() -> void:
	_show_all()


## A mass of water just ran out into the stream.
func add(blob: WaterBlob) -> void:
	_blobs.append(blob)


## Water is running out over `point` (in `source`'s own space): the stream starts there.
func feed(source: Node3D, point: Vector3) -> void:
	_source = source
	_source_point = point
	_fed_until = _now() + FEED_TIME


## How many masses it draws together now (in pieces of two or more).
func joined_count() -> int:
	return _hidden.size()


func _process(_delta: float) -> void:
	for k in range(_blobs.size() - 1, -1, -1):
		if not is_instance_valid(_blobs[k]) or _blobs[k].is_splashed():
			_blobs.remove_at(k)
	var fed := _now() < _fed_until and is_instance_valid(_source)
	if _blobs.is_empty() and not fed:
		_show_all()
		queue_free()
		return
	# The points along the stream, from the lip to the oldest mass, and where it breaks.
	var points := PackedVector3Array()
	var radii := PackedFloat32Array()
	var owners: Array[WaterBlob] = []
	if fed and not _blobs.is_empty():
		points.append(_source.get_global_transform_interpolated() * _source_point)
		radii.append(_blobs[_blobs.size() - 1].get_radius() * LIP_RADIUS)
		owners.append(null)
	for k in range(_blobs.size() - 1, -1, -1):
		var blob := _blobs[k]
		points.append(blob.get_global_transform_interpolated().origin)
		var speed := blob.linear_velocity.length()
		radii.append(blob.get_radius() * clampf(sqrt(THIN_SPEED / maxf(speed, THIN_SPEED)), THINNEST, 1.0))
		owners.append(blob)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var joined: Dictionary[int, WaterBlob] = {}
	var start := 0
	for k in range(1, points.size() + 1):
		var breaks := k == points.size()
		if not breaks:
			var gap := points[k].distance_to(points[k - 1])
			breaks = gap > _max_gap(radii[k], radii[k - 1])
		if not breaks:
			continue
		if k - start >= 2:
			_build_tube(points.slice(start, k), radii.slice(start, k), vertices, normals, indices)
			for j in range(start, k):
				if owners[j] != null:
					joined[owners[j].get_instance_id()] = owners[j]
		start = k
	_mesh.clear_surfaces()
	if not indices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = indices
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Masses drawn by the tube are hidden; the others are drawn as themselves.
	for id in _hidden.keys():
		if not joined.has(id) and is_instance_valid(_hidden[id]):
			_hidden[id].set_streamed(false)
	for id in joined:
		joined[id].set_streamed(true)
	_hidden = joined


func _max_gap(radius_a: float, radius_b: float) -> float:
	return maxf(MIN_GAP, MAX_GAP_RADII * (radius_a + radius_b) * 0.5)


## Adds a tube through `points` (with `radii`), rounded off at both ends, to the arrays.
func _build_tube(points: PackedVector3Array, radii: PackedFloat32Array, vertices: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array) -> void:
	# Samples along a smooth curve through the points (Catmull-Rom), narrower between two points
	# drawn apart.
	var centers := PackedVector3Array()
	var widths := PackedFloat32Array()
	var count := points.size()
	for k in count - 1:
		var p0 := points[maxi(k - 1, 0)]
		var p1 := points[k]
		var p2 := points[k + 1]
		var p3 := points[mini(k + 2, count - 1)]
		var apart := clampf(p1.distance_to(p2) / _max_gap(radii[k], radii[k + 1]), 0.0, 1.0)
		for s in STEPS:
			var t := float(s) / STEPS
			centers.append(_catmull_rom(p0, p1, p2, p3, t))
			widths.append(lerpf(radii[k], radii[k + 1], t) * (1.0 - NECK * apart * sin(PI * t)))
	centers.append(points[count - 1])
	widths.append(radii[count - 1])
	# A frame carried along the curve (parallel transport), so the tube doesn't twist.
	var n := centers.size()
	var tangents := PackedVector3Array()
	tangents.resize(n)
	for j in n:
		var ahead := centers[mini(j + 1, n - 1)] - centers[maxi(j - 1, 0)]
		tangents[j] = ahead.normalized() if ahead.length_squared() > 1e-10 else (tangents[j - 1] if j > 0 else Vector3.DOWN)
	var normal := tangents[0].cross(Vector3.UP if absf(tangents[0].y) < 0.9 else Vector3.RIGHT).normalized()
	# Rings: each a center, a radius, the frame, and how far round the end cap it is (0: along the
	# tube, -1 or 1: the tip of a cap).
	var ring_centers := PackedVector3Array()
	var ring_radii := PackedFloat32Array()
	var ring_normals := PackedVector3Array()
	var ring_tangents := PackedVector3Array()
	var ring_caps := PackedFloat32Array()
	for j in n:
		var t := tangents[j]
		normal = (normal - t * normal.dot(t))
		normal = normal.normalized() if normal.length_squared() > 1e-8 else t.cross(Vector3.RIGHT).normalized()
		if j == 0:
			for m in range(CAP_RINGS, 0, -1):
				var phi := PI * 0.5 * float(m) / CAP_RINGS
				ring_centers.append(centers[j] - t * widths[j] * sin(phi))
				ring_radii.append(widths[j] * cos(phi))
				ring_normals.append(normal)
				ring_tangents.append(t)
				ring_caps.append(-sin(phi))
		ring_centers.append(centers[j])
		ring_radii.append(widths[j])
		ring_normals.append(normal)
		ring_tangents.append(t)
		ring_caps.append(0.0)
		if j == n - 1:
			for m in range(1, CAP_RINGS + 1):
				var phi := PI * 0.5 * float(m) / CAP_RINGS
				ring_centers.append(centers[j] + t * widths[j] * sin(phi))
				ring_radii.append(widths[j] * cos(phi))
				ring_normals.append(normal)
				ring_tangents.append(t)
				ring_caps.append(sin(phi))
	var first := vertices.size()
	for r in ring_centers.size():
		var t := ring_tangents[r]
		var a := ring_normals[r]
		var b := t.cross(a)
		var cap := ring_caps[r]
		var across := sqrt(maxf(1.0 - cap * cap, 0.0))
		for side in SIDES:
			var angle := TAU * float(side) / SIDES
			var out := a * cos(angle) + b * sin(angle)
			vertices.append(ring_centers[r] + out * ring_radii[r])
			normals.append((out * across + t * cap).normalized())
	for r in ring_centers.size() - 1:
		var here := first + r * SIDES
		var next := here + SIDES
		for side in SIDES:
			var side_next := (side + 1) % SIDES
			indices.append(here + side)
			indices.append(next + side)
			indices.append(here + side_next)
			indices.append(here + side_next)
			indices.append(next + side)
			indices.append(next + side_next)


func _show_all() -> void:
	for id in _hidden:
		if is_instance_valid(_hidden[id]):
			_hidden[id].set_streamed(false)
	_hidden.clear()


static func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
