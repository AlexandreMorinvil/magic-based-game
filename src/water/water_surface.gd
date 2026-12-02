@tool
class_name WaterSurface
extends Node3D
## Draws a WaterField: presentation only, it never changes the water.
##
## The surface is a grid of vertices, one per water column, cut in the field's tiles; only tiles
## with water in them are drawn. The vertices don't move on the CPU: after each simulation step,
## the tiles that changed are written into a texture array, one layer per tile and one texel per
## column (floor height, depth, and the flows to the next columns in +x and +z), and the water
## shader lifts each vertex to its column's surface. Only the layers of the tiles that changed are
## uploaded. Two texture arrays take turns, so the shader can blend from the previous step to the
## latest one and the water moves smoothly between steps.
##
## The shader works out from those what the surface looks like: next to the water, dry columns take
## the height of the water beside them, so the surface reaches under the bank and the bank cuts it
## (the shoreline follows the real ground, not the grid of columns), and the flows give the water's
## velocity, which carries the ripples along. The shader fades the water out where its depth
## reaches zero.
##
## Where something lands in the water (a rock or a character falling in, a parcel of water from
## the air), rings spread over the surface. They only bend its light: the field makes the real
## waves.

## Water shallower than this (m) is not drawn (the shader has the same threshold).
const DRAWN_DEPTH := 0.002
## Columns along each side of a texture layer: one tile.
const LAYER := WaterField.TILE
## Most layers a texture array is sure to have (the least OpenGL ES 3 and WebGL 2 allow).
const MAX_LAYERS := 256
## Rings drawn at once (the shader's `impacts`): a new landing takes the place of the oldest.
const RING_SLOTS := 8
## How long a ring lasts (s; the shader's RING_LIFE).
const RING_LIFE := 1.6
## Landings closer together than this (m), and less than MERGE_TIME (s) apart, make one ring: a
## pour lands many parcels a second.
const MERGE_DISTANCE := 0.8
const MERGE_TIME := 0.25
## Where the water is shallower than this (m), a landing makes no ring (a puddle, wet ground).
const RING_DEPTH := 0.03
## A parcel carrying this much water (m³) makes a full-strength ring; less makes a weaker one (as
## the square root of the volume), but no weaker than FAINTEST_RING (0..1).
const FULL_RING_VOLUME := 0.05
const FAINTEST_RING := 0.15

var field: WaterField

## Per tile: its layer as last written, as bytes (RGBA float per column: floor height, depth, flow
## to +x, flow to +z).
var _layers: Array[PackedByteArray] = []
## Per tile: 1 if any of its columns has water deep enough to be drawn.
var _wet := PackedByteArray()
## One layer's texels, written before they are turned into bytes.
var _texels := PackedFloat32Array()
var _textures: Array[Texture2DArray] = []
## The texture array that holds the latest step.
var _latest := 0
## Per texture array: tiles written into the other one since this one was last written, still to
## be copied into it (tile -> true).
var _owed: Array[Dictionary] = [{}, {}]
## Physics frame of the last redraw.
var _redrawn_at := 0
var _material: ShaderMaterial
var _tile_mesh: ArrayMesh
var _instances: Dictionary[int, MeshInstance3D] = {}
## Per ring slot: world x and z of the landing, the time it landed (on `_clock`, s) and its strength
## (0..1), and its radius (m).
var _impacts := PackedVector4Array()
var _impact_radii := PackedFloat32Array()
## Time (s) the rings go by: it stops while the game is paused.
var _clock := 0.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _process(delta: float) -> void:
	if _material == null or field == null:
		return
	_material.set_shader_parameter(&"blend", field.step_fraction())
	_clock += delta
	_material.set_shader_parameter(&"impact_clock", _clock)
	# No redraw came after the last one (the water went to sleep): the previous texture array must
	# catch up with the latest, or the drawing would keep blending back to what was there before.
	var behind: Dictionary = _owed[1 - _latest]
	if not behind.is_empty() and Engine.get_physics_frames() - _redrawn_at >= WaterField.DRAW_TICKS:
		for t: int in behind:
			_upload_layer(1 - _latest, t)
		behind.clear()


## Draws `source` from now on.
func setup(source: WaterField) -> void:
	field = source
	var tile_count := field.tiles.x * field.tiles.y
	if tile_count > MAX_LAYERS:
		push_error("WaterSurface: %d tiles, but a texture array may hold only %d layers." % [tile_count, MAX_LAYERS])
	_texels = PackedFloat32Array()
	_texels.resize(LAYER * LAYER * 4)
	# Until a tile is written, its columns are dry ground too high to matter (like a wall).
	for k in range(0, _texels.size(), 4):
		_texels[k] = 60.0
	var blank := _texels.to_byte_array()
	_layers.clear()
	_layers.resize(tile_count)
	var images: Array[Image] = []
	for t in tile_count:
		_layers[t] = blank
		images.append(Image.create_from_data(LAYER, LAYER, false, Image.FORMAT_RGBAF, blank))
	_wet = PackedByteArray()
	_wet.resize(tile_count)
	_textures.clear()
	for k in 2:
		var texture := Texture2DArray.new()
		texture.create_from_images(images)
		_textures.append(texture)
	_owed = [{}, {}]
	_latest = 0
	_material = GameMaterials.water()
	_material.set_shader_parameter(&"field_origin", field.origin)
	_material.set_shader_parameter(&"cell_size", field.cell_size)
	_material.set_shader_parameter(&"tile_count", field.tiles)
	_tile_mesh = _build_tile_mesh()
	for instance in _instances.values():
		instance.queue_free()
	_instances.clear()
	if not field.stepped.is_connected(_on_stepped):
		field.stepped.connect(_on_stepped)
	refresh(field.ready_tiles(), true)
	_impacts = PackedVector4Array()
	_impacts.resize(RING_SLOTS)
	_impacts.fill(Vector4(0.0, 0.0, -RING_LIFE * 2.0, 0.0))
	_impact_radii = PackedFloat32Array()
	_impact_radii.resize(RING_SLOTS)
	_send_rings()
	if not field.splashed.is_connected(_on_splashed):
		field.splashed.connect(_on_splashed)
	_listen_to_landings.call_deferred()


## Sends rings spreading from `at` (on the water), `strength` 0..1, starting at `radius` (m). A
## landing close to a ring that has just started makes that ring stronger instead.
func add_ring(at: Vector3, strength: float, radius: float) -> void:
	if field == null or _material == null or field.depth_at(at) < RING_DEPTH:
		return
	var spot := Vector2(at.x, at.z)
	var oldest := 0
	for i in RING_SLOTS:
		var impact := _impacts[i]
		if impact.w > 0.0 and _clock - impact.z < MERGE_TIME and Vector2(impact.x, impact.y).distance_to(spot) < MERGE_DISTANCE:
			impact.w = minf(impact.w + strength * 0.5, 1.0)
			_impacts[i] = impact
			_impact_radii[i] = maxf(_impact_radii[i], radius)
			_send_rings()
			return
		if impact.z < _impacts[oldest].z:
			oldest = i
	_impacts[oldest] = Vector4(at.x, at.z, _clock, clampf(strength, 0.0, 1.0))
	_impact_radii[oldest] = radius
	_send_rings()


func _send_rings() -> void:
	_material.set_shader_parameter(&"impacts", _impacts)
	_material.set_shader_parameter(&"impact_radii", _impact_radii)


## Rings where the water from the air lands (Liquids is made after the water, so this waits).
func _listen_to_landings() -> void:
	if Engine.is_editor_hint() or not is_inside_tree():
		return
	var world := World.of(self)
	if world != null and world.liquids != null and not world.liquids.landed.is_connected(_on_landed):
		world.liquids.landed.connect(_on_landed)


## A rock or a character fell into the water (or came up out of it, more gently).
func _on_splashed(at: Vector3, details: Dictionary) -> void:
	var strength := clampf(0.3 + 0.1 * float(details.get("speed", 0.0)), 0.3, 1.0)
	if details.get("rising", false):
		strength *= 0.5
	add_ring(at, strength, float(details.get("radius", 0.2)))


## A parcel of water from the air landed (a pour lands many of these a second).
func _on_landed(at: Vector3, volume: float) -> void:
	var strength := clampf(sqrt(volume / FULL_RING_VOLUME), FAINTEST_RING, 1.0)
	add_ring(at, strength, 0.62 * pow(volume, 1.0 / 3.0))


## Redraws the given tiles. `both`: into both texture arrays (no blending from what was there).
func refresh(tile_list: PackedInt32Array, both := false) -> void:
	if field == null or tile_list.is_empty():
		return
	for t in tile_list:
		_write_tile(t)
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
	var target := 1 - _latest
	var owed: Dictionary = _owed[target]
	for t in tile_list:
		_upload_layer(target, t)
		owed.erase(t)
	for t: int in owed:
		_upload_layer(target, t)
	owed.clear()
	var other: Dictionary = _owed[_latest]
	if both:
		for t in tile_list:
			_upload_layer(_latest, t)
			other.erase(t)
	else:
		for t in tile_list:
			other[t] = true
		_latest = target
	_redrawn_at = Engine.get_physics_frames()
	_material.set_shader_parameter(&"field_previous", _textures[1 - _latest])
	_material.set_shader_parameter(&"field_latest", _textures[_latest])


func _on_stepped(tile_list: PackedInt32Array) -> void:
	refresh(tile_list)


## Writes a tile's layer: for each column, the height of the floor the water rests on (the ground
## plus anything standing in the water), the depth, and the flows to the next columns.
func _write_tile(t: int) -> void:
	var rect := field.tile_columns(t)
	var sx := field.size.x
	var g := field.ground
	var o := field.obstacle
	var d := field.depth
	var fx := field.flow_x
	var fz := field.flow_z
	var texels := _texels
	var k := 0
	var wet := 0
	for z in range(rect.position.y, rect.end.y):
		var c := z * sx + rect.position.x
		for i in LAYER:
			var deep := d[c]
			texels[k] = g[c] + o[c]
			texels[k + 1] = deep
			texels[k + 2] = fx[c]
			texels[k + 3] = fz[c]
			if deep > DRAWN_DEPTH:
				wet = 1
			k += 4
			c += 1
	_wet[t] = wet
	_layers[t] = texels.to_byte_array()


## Copies tile `t`'s layer into texture array `k`.
func _upload_layer(k: int, t: int) -> void:
	_textures[k].update_layer(Image.create_from_data(LAYER, LAYER, false, Image.FORMAT_RGBAF, _layers[t]), t)


## Shows a tile's mesh if there is water anywhere under it (its own columns, or the first column
## and row of the tiles after it, which its mesh reaches).
func _update_visibility(t: int) -> void:
	var tx := t % field.tiles.x
	var tz := t / field.tiles.x
	var wet := _wet[t] == 1
	if not wet:
		var rect := field.tile_columns(t)
		var d := field.depth
		var sx := field.size.x
		if tx + 1 < field.tiles.x and _wet[t + 1] == 1:
			for z in range(rect.position.y, rect.end.y):
				if d[z * sx + rect.end.x] > DRAWN_DEPTH:
					wet = true
					break
		if not wet and tz + 1 < field.tiles.y and _wet[t + field.tiles.x] == 1:
			for x in range(rect.position.x, rect.end.x):
				if d[rect.end.y * sx + x] > DRAWN_DEPTH:
					wet = true
					break
		if not wet and tx + 1 < field.tiles.x and tz + 1 < field.tiles.y and _wet[t + field.tiles.x + 1] == 1:
			wet = d[rect.end.y * sx + rect.end.x] > DRAWN_DEPTH
	var instance: MeshInstance3D = _instances.get(t)
	if not wet:
		if instance != null:
			instance.visible = false
		return
	if instance == null:
		var rect := field.tile_columns(t)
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
