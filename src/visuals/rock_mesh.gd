@tool
class_name RockMesh
extends RefCounted
## Procedural low-poly rocks: subdivided boxes whose vertices are jittered and whose edges and
## corners are pulled in, with flat shading and a slight per-face colour variation.
## Used for the distant mesas and for procedural stones (terrain chunks are meshed from the terrain).

## For each cube face: [outward normal, first tangent, second tangent].
const _FACES: Array[Array] = [
	[Vector3.RIGHT, Vector3.UP, Vector3.BACK],
	[Vector3.LEFT, Vector3.UP, Vector3.FORWARD],
	[Vector3.UP, Vector3.BACK, Vector3.RIGHT],
	[Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT],
	[Vector3.BACK, Vector3.UP, Vector3.LEFT],
	[Vector3.FORWARD, Vector3.UP, Vector3.RIGHT],
]


## Builds a standalone rock mesh centred on the origin.
static func build(size: Vector3, seed_value: int, jitter: float = 0.15, subdivisions: int = 2) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	append(tool, Transform3D.IDENTITY, size, seed_value, jitter, subdivisions)
	return tool.commit()


## Appends a rock to `tool` (begun with PRIMITIVE_TRIANGLES), transformed by `xform`.
## Many rocks appended to one tool become a single mesh, i.e. a single draw call.
## `jitter` is relative to the smallest side of the rock.
static func append(tool: SurfaceTool, xform: Transform3D, size: Vector3, seed_value: int, jitter: float = 0.15, subdivisions: int = 2) -> void:
	var steps := maxi(subdivisions, 1)
	var displacement := jitter * minf(size.x, minf(size.y, size.z))
	for face_index in _FACES.size():
		var face: Array = _FACES[face_index]
		var normal: Vector3 = face[0]
		var u_axis: Vector3 = face[1]
		var v_axis: Vector3 = face[2]
		for i in steps:
			for j in steps:
				var u0 := -0.5 + float(i) / steps
				var u1 := -0.5 + float(i + 1) / steps
				var v0 := -0.5 + float(j) / steps
				var v1 := -0.5 + float(j + 1) / steps
				var p00 := _shape_point(normal * 0.5 + u_axis * u0 + v_axis * v0, size, seed_value, displacement)
				var p10 := _shape_point(normal * 0.5 + u_axis * u1 + v_axis * v0, size, seed_value, displacement)
				var p11 := _shape_point(normal * 0.5 + u_axis * u1 + v_axis * v1, size, seed_value, displacement)
				var p01 := _shape_point(normal * 0.5 + u_axis * u0 + v_axis * v1, size, seed_value, displacement)
				var cell := Vector3i(face_index, i, j)
				_add_triangle(tool, xform, p00, p10, p11, 0.84 + 0.2 * _random01(seed_value, cell, 7))
				_add_triangle(tool, xform, p00, p11, p01, 0.84 + 0.2 * _random01(seed_value, cell, 8))


## Maps a point on the unit cube to the rock surface. The offset depends only on the unit
## point, so vertices shared by neighbouring faces move together and the mesh stays closed.
static func _shape_point(unit: Vector3, size: Vector3, seed_value: int, displacement: float) -> Vector3:
	var boundary_axes := 0
	for axis in 3:
		if absf(unit[axis]) > 0.499:
			boundary_axes += 1
	# Faces stay put, edges move in a little, corners more: reads as eroded stone.
	var inset := 1.0 - 0.1 * float(boundary_axes - 1)
	var key := Vector3i(roundi(unit.x * 1000.0), roundi(unit.y * 1000.0), roundi(unit.z * 1000.0))
	var offset := Vector3(
		_random01(seed_value, key, 1),
		_random01(seed_value, key, 2),
		_random01(seed_value, key, 3)) * 2.0 - Vector3.ONE
	return unit * inset * size + offset * displacement


static func _add_triangle(tool: SurfaceTool, xform: Transform3D, a: Vector3, b: Vector3, c: Vector3, shade: float) -> void:
	var normal := (c - a).cross(b - a)
	if normal.dot(a + b + c) < 0.0:
		# Godot treats clockwise triangles as front faces: flip so the face points outwards.
		var swap := b
		b = c
		c = swap
		normal = -normal
	tool.set_color(Color(shade, shade, shade))
	tool.set_normal((xform.basis * normal).normalized())
	tool.add_vertex(xform * a)
	tool.add_vertex(xform * b)
	tool.add_vertex(xform * c)


## Deterministic pseudo-random value in [0, 1] (same inputs give the same layout everywhere).
static func _random01(seed_value: int, key: Vector3i, salt: int) -> float:
	return float(hash([seed_value, key, salt]) & 0xFFFF) / 65535.0
