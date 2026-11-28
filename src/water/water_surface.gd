@tool
class_name WaterSurface
extends Node3D
## Draws a WaterField: presentation only, it never changes the water.
##
## The surface is a grid of vertices, one per water column, cut in the field's tiles; only tiles
## with water in them are drawn. The vertices don't move on the CPU: after each simulation step,
## the columns that changed are written into a texture (surface height, ground height, speed of
## the water), and the water shader lifts each vertex to its column's surface. Two textures take
## turns, so the shader can blend from the previous step to the latest one and the water moves
## smoothly between steps.
##
## Next to the water, dry columns take the height of the water beside them, so the surface
## reaches under the bank and the bank cuts it: the shoreline follows the real ground, not the
## grid of columns. The shader fades the water out where its depth reaches zero.

## Water shallower than this (m) is not drawn.
const DRAWN_DEPTH := 0.002
## Where a dry column has no water next to it, the surface is put this far below its ground
## (out of sight).
const HIDDEN_DROP := 0.6

var field: WaterField

var _texels := PackedFloat32Array()
var _images: Array[Image] = []
var _textures: Array[ImageTexture] = []
## The texture that holds the latest step.
var _latest := 0
var _material: ShaderMaterial
var _tile_mesh: ArrayMesh
var _instances: Dictionary[int, MeshInstance3D] = {}


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _process(_delta: float) -> void:
	if _material != null and field != null:
		_material.set_shader_parameter(&"blend", field.step_fraction())


## Draws `source` from now on.
func setup(source: WaterField) -> void:
	field = source
	_texels = PackedFloat32Array()
	_texels.resize(field.size.x * field.size.y * 4)
	_images.clear()
	_textures.clear()
	for k in 2:
		var image := Image.create_from_data(field.size.x, field.size.y, false, Image.FORMAT_RGBAF, _texels.to_byte_array())
		_images.append(image)
		_textures.append(ImageTexture.create_from_image(image))
	_material = GameMaterials.water()
	_material.set_shader_parameter(&"field_origin", field.origin)
	_material.set_shader_parameter(&"cell_size", field.cell_size)
	_material.set_shader_parameter(&"field_size", field.size)
	_tile_mesh = _build_tile_mesh()
	for instance in _instances.values():
		instance.queue_free()
	_instances.clear()
	if not field.stepped.is_connected(_on_stepped):
		field.stepped.connect(_on_stepped)
	refresh(field.ready_tiles(), true)


## Redraws the given tiles. `both`: into both textures (no blending from what was there).
func refresh(tile_list: PackedInt32Array, both := false) -> void:
	if field == null or tile_list.is_empty():
		return
	for t in tile_list:
		var rect := field.tile_columns(t)
		_write_columns(rect.grow(1))
	var check: Dictionary[int, bool] = {}
	for t in tile_list:
		var tx := t % field.tiles.x
		var tz := t / field.tiles.x
		# A tile's mesh also reaches the first column and row of the tiles after it.
		for n: Vector2i in [Vector2i(tx, tz), Vector2i(tx - 1, tz), Vector2i(tx, tz - 1), Vector2i(tx - 1, tz - 1)]:
			if n.x >= 0 and n.y >= 0:
				check[n.y * field.tiles.x + n.x] = true
	for t: int in check:
		_update_visibility(t)
	_upload(both)


func _on_stepped(tile_list: PackedInt32Array) -> void:
	refresh(tile_list)


## Writes the texels of the columns in `rect` (clamped to the field): surface height, ground
## height (the surface minus the depth), and how fast the water runs there.
func _write_columns(rect: Rect2i) -> void:
	var sx := field.size.x
	var first_x := maxi(rect.position.x, 0)
	var first_z := maxi(rect.position.y, 0)
	var last_x := mini(rect.end.x, field.size.x) - 1
	var last_z := mini(rect.end.y, field.size.y) - 1
	var g := field.ground
	var o := field.obstacle
	var d := field.depth
	var fx := field.flow_x
	var fz := field.flow_z
	var texels := _texels
	var cell := field.cell_size
	var last_column := field.size.x - 1
	var last_row := field.size.y - 1
	for z in range(first_z, last_z + 1):
		var row := z * sx
		for x in range(first_x, last_x + 1):
			var c := row + x
			var floor_height := minf(g[c] + o[c], 60.0)
			var level: float
			var speed := 0.0
			if d[c] > DRAWN_DEPTH:
				level = floor_height + d[c]
				if x > 0 and z > 0:
					var through := absf(fx[c]) + absf(fx[c - 1]) + absf(fz[c]) + absf(fz[c - sx])
					speed = through * 0.5 / (cell * maxf(d[c], 0.04))
			else:
				var beside := -INF
				if x > 0 and d[c - 1] > DRAWN_DEPTH:
					beside = g[c - 1] + o[c - 1] + d[c - 1]
				if x < last_column and d[c + 1] > DRAWN_DEPTH:
					beside = maxf(beside, g[c + 1] + o[c + 1] + d[c + 1])
				if z > 0 and d[c - sx] > DRAWN_DEPTH:
					beside = maxf(beside, g[c - sx] + o[c - sx] + d[c - sx])
				if z < last_row and d[c + sx] > DRAWN_DEPTH:
					beside = maxf(beside, g[c + sx] + o[c + sx] + d[c + sx])
				level = minf(beside, floor_height) if beside > -INF else floor_height - HIDDEN_DROP
			var k := c * 4
			texels[k] = level
			texels[k + 1] = floor_height
			texels[k + 2] = minf(speed, 10.0)
			texels[k + 3] = 0.0


## Shows a tile's mesh if there is water anywhere under it.
func _update_visibility(t: int) -> void:
	var rect := field.tile_columns(t)
	var d := field.depth
	var sx := field.size.x
	var wet := false
	for z in range(rect.position.y, mini(rect.end.y + 1, field.size.y)):
		var row := z * sx
		for x in range(rect.position.x, mini(rect.end.x + 1, field.size.x)):
			if d[row + x] > DRAWN_DEPTH:
				wet = true
				break
		if wet:
			break
	var instance: MeshInstance3D = _instances.get(t)
	if not wet:
		if instance != null:
			instance.visible = false
		return
	if instance == null:
		instance = MeshInstance3D.new()
		instance.name = "WaterTile_%d" % t
		instance.mesh = _tile_mesh
		instance.material_override = _material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		instance.custom_aabb = AABB(Vector3(-0.5, -8.0, -0.5), Vector3(WaterField.TILE + 1.0, 0.0, WaterField.TILE + 1.0) * field.cell_size + Vector3(0.0, 20.0, 0.0))
		add_child(instance)
		instance.position = Vector3(field.origin.x + rect.position.x * field.cell_size, 0.0, field.origin.y + rect.position.y * field.cell_size)
		_instances[t] = instance
	instance.visible = true


func _upload(both: bool) -> void:
	var data := _texels.to_byte_array()
	var targets := PackedInt32Array([0, 1]) if both else PackedInt32Array([1 - _latest])
	for k in targets:
		_images[k].set_data(field.size.x, field.size.y, false, Image.FORMAT_RGBAF, data)
		_textures[k].update(_images[k])
	if not both:
		_latest = 1 - _latest
	_material.set_shader_parameter(&"field_previous", _textures[1 - _latest])
	_material.set_shader_parameter(&"field_latest", _textures[_latest])


## One tile's grid: (TILE + 1) x (TILE + 1) vertices, one per column (the last row and column are
## the first of the next tiles, so tiles join). The shader places them.
func _build_tile_mesh() -> ArrayMesh:
	var count := WaterField.TILE + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	for z in count:
		for x in count:
			vertices.append(Vector3(x, 0.0, z) * field.cell_size)
			normals.append(Vector3.UP)
	var indices := PackedInt32Array()
	for z in count - 1:
		for x in count - 1:
			var a := z * count + x
			var b := a + 1
			var c := a + count
			var e := c + 1
			indices.append_array([a, b, e, a, e, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
