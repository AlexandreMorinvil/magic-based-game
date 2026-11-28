@tool
class_name Arena
extends Node3D
## The combat arena, built entirely from code: lighting and sky, the terrain, the invisible
## boundary and the distant scenery. It also builds in the editor (@tool), so the 3D view shows
## the real arena.
##
## Everything solid in the arena is terrain (a VoxelTerrain): the floor, the cliffs around it,
## the platform, ramp, steps, cover walls and columns, and natural rock sticking out of the ground
## (boulders, a spire, a slab). All of it is matter that earth magic can pull out, dig into, cut
## free and break, and the changes last until reset(). The ground is layered: soil on top, stone
## under it, and bedrock at the bottom that nothing can remove.
## Things created during a fight (rocks, pieces that broke off) are spawned into World/Spawned.
## Characters spawn wherever they are placed in main.tscn; keep the centre and the south side
## of the arena clear for them.

## The playable area is a square of 2 x HALF_SIZE metres.
const HALF_SIZE := 30.0
## Height of the invisible boundary walls. Taller than the cliffs so nothing escapes.
const BOUNDARY_HEIGHT := 16.0
const COMBAT_RING_RADIUS := 13.0

## Distance between terrain grid points (m): smaller is more detailed but slower to rebuild.
const TERRAIN_SPACING := 1.0 / 3.0
## The terrain covers x and z from -TERRAIN_EXTENT to TERRAIN_EXTENT, and heights from
## TERRAIN_BOTTOM to TERRAIN_TOP.
const TERRAIN_EXTENT := 36.0
const TERRAIN_BOTTOM := -6.0
const TERRAIN_TOP := 10.0
## Height of the arena floor, depth of its soil layer, and the top of the bedrock.
const FLOOR_LEVEL := 0.0
const SOIL_DEPTH := 1.4
const BEDROCK_HEIGHT := -5.4

## Seed of the cliff layout. Change it for a different look.
@export var layout_seed := 7:
	set(value):
		layout_seed = value
		if is_node_ready():
			_rebuild()

var terrain: VoxelTerrain


func _ready() -> void:
	_build()


## Restores everything a fight changed in the arena: the terrain goes back to how it was built.
func reset() -> void:
	if terrain != null:
		terrain.reset()


func _build() -> void:
	_build_lighting()
	_build_terrain()
	_build_boundary()
	_build_scenery()


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	terrain = null
	_build()


func _build_lighting() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.30, 0.47, 0.74)
	sky_material.sky_horizon_color = Color(0.74, 0.77, 0.82)
	sky_material.ground_bottom_color = Color(0.36, 0.30, 0.25)
	sky_material.ground_horizon_color = Color(0.70, 0.66, 0.60)
	var sky := Sky.new()
	sky.sky_material = sky_material

	var world_env := Environment.new()
	world_env.background_mode = Environment.BG_SKY
	world_env.sky = sky
	world_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	world_env.ambient_light_energy = 0.4
	world_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_env.tonemap_white = 4.0
	# Light bluish haze: gives depth to the distant mesas without washing them out.
	world_env.fog_enabled = true
	world_env.fog_light_color = Color(0.60, 0.67, 0.78)
	world_env.fog_density = 0.002
	world_env.fog_sky_affect = 0.0

	var environment_node := WorldEnvironment.new()
	environment_node.name = "WorldEnvironment"
	environment_node.environment = world_env
	add_child(environment_node)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	# Light comes from the south-west (behind and left of the player's start), 48° high.
	sun.rotation_degrees = Vector3(-48.0, -60.0, 0.0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 80.0
	add_child(sun)


#region Terrain

func _build_terrain() -> void:
	var spacing := TERRAIN_SPACING
	var count := Vector3i(
		roundi(2.0 * TERRAIN_EXTENT / spacing) + 1,
		roundi((TERRAIN_TOP - TERRAIN_BOTTOM) / spacing) + 1,
		roundi(2.0 * TERRAIN_EXTENT / spacing) + 1)
	# Offset by half a spacing so that flat surfaces at round heights (the floor, the platform,
	# the steps) fall between grid points rather than on them.
	var origin := Vector3(-TERRAIN_EXTENT, TERRAIN_BOTTOM, -TERRAIN_EXTENT) - Vector3.ONE * spacing * 0.5
	var grid := VoxelGrid.new(count, origin, spacing)
	_fill_ground(grid)
	_add_cliffs(grid)
	_add_features(grid)
	_add_outcrops(grid)

	var material := GameMaterials.terrain()
	material.set_shader_parameter(&"ring_radius", COMBAT_RING_RADIUS)
	material.set_shader_parameter(&"arena_half_size", HALF_SIZE)
	material.set_shader_parameter(&"floor_level", FLOOR_LEVEL)
	terrain = VoxelTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.setup(grid, BEDROCK_HEIGHT)


## The ground under the whole arena: soil, then stone, then bedrock. Filled a layer at a time.
func _fill_ground(grid: VoxelGrid) -> void:
	var layer_size := grid.size.x * grid.size.z
	var layer_density := PackedFloat32Array()
	layer_density.resize(layer_size)
	var layer_material := PackedByteArray()
	layer_material.resize(layer_size)
	var density := PackedFloat32Array()
	var material := PackedByteArray()
	for y in grid.size.y:
		var height := grid.origin.y + y * grid.spacing
		layer_density.fill(clampf(FLOOR_LEVEL - height, -grid.spacing, grid.spacing))
		var kind := TerrainMaterials.SOIL
		if height < BEDROCK_HEIGHT:
			kind = TerrainMaterials.BEDROCK
		elif height < FLOOR_LEVEL - SOIL_DEPTH:
			kind = TerrainMaterials.STONE
		layer_material.fill(kind)
		density.append_array(layer_density)
		material.append_array(layer_material)
	grid.density = density
	grid.material = material


## Terrain to move around, take cover behind and gain height on. Everything goes down into the
## ground a little, so it is joined to it.
func _add_features(grid: VoxelGrid) -> void:
	var stone := TerrainMaterials.CUT_STONE
	# Raised platform (2 m, too high to jump onto) with a ramp up its east side.
	_add_box(grid, Vector3(-17.0, 0.5, -15.0), Vector3(10.0, 3.0, 10.0), 0.0, stone)
	_add_ramp(grid, Vector3(-5.0, FLOOR_LEVEL, -15.0), Vector3(-12.0, 2.0, -15.0), 5.0, stone)
	# Steps of 0.6, 1.2, 1.8 and 2.4 m to practise jumping.
	for i in 4:
		var top := 0.6 * float(i + 1)
		_add_box(grid, Vector3(9.0 + 3.0 * i, (top - 1.0) * 0.5, -16.0), Vector3(2.2, top + 1.0, 2.2), 0.0, stone)
	# Low cover walls on both sides of the combat ring.
	_add_box(grid, Vector3(-11.0, 0.3, 5.0), Vector3(4.0, 1.6, 1.0), deg_to_rad(20.0), stone)
	_add_box(grid, Vector3(11.0, 0.3, 5.0), Vector3(4.0, 1.6, 1.0), deg_to_rad(-20.0), stone)
	# Tall columns: landmarks and full cover.
	_add_column(grid, Vector3(-21.0, FLOOR_LEVEL, 11.0), 1.1, 6.0, stone)
	_add_column(grid, Vector3(21.0, FLOOR_LEVEL, 11.0), 1.1, 6.0, stone)


## A box of `box_size` centred on `center`, turned by `yaw` around the vertical.
func _add_box(grid: VoxelGrid, center: Vector3, box_size: Vector3, yaw: float, material_id: int) -> void:
	var half := box_size * 0.5
	var to_local := Basis(Vector3.UP, yaw).inverse()
	var reach := Vector3.ONE * (half.length() + grid.spacing)
	grid.stamp(AABB(center - reach, reach * 2.0), func(at: Vector3) -> float:
		return -_box_distance(to_local * (at - center), half), material_id)


## A solid wedge whose top slopes from `low` up to `high`, `width` metres wide.
func _add_ramp(grid: VoxelGrid, low: Vector3, high: Vector3, width: float, material_id: int) -> void:
	var run := Vector3(high.x - low.x, 0.0, high.z - low.z)
	var length := run.length()
	var along := run / length
	var side := Vector3(-along.z, 0.0, along.x)
	var slope := (high.y - low.y) / length
	var slope_scale := 1.0 / sqrt(1.0 + slope * slope)
	var bottom := FLOOR_LEVEL - 1.0
	var reach := Vector3(length, high.y - bottom, width) + Vector3.ONE * 2.0
	grid.stamp(AABB((low + high) * 0.5 - reach * 0.5, reach), func(at: Vector3) -> float:
		var offset := at - low
		var distance_along := offset.dot(along)
		var under_top := (low.y + distance_along * slope - at.y) * slope_scale
		var within_run := minf(distance_along + 0.5, length + 0.4 - distance_along)
		var within_width := width * 0.5 - absf(offset.dot(side))
		return minf(minf(under_top, within_run), minf(within_width, at.y - bottom)), material_id)


## A slightly tapering round column standing on `base`.
func _add_column(grid: VoxelGrid, base: Vector3, radius: float, height: float, material_id: int) -> void:
	var reach := Vector3(radius + 1.0, 0.0, radius + 1.0)
	var bounds := AABB(base - reach + Vector3.DOWN * 1.5, reach * 2.0 + Vector3.UP * (height + 2.5))
	grid.stamp(bounds, func(at: Vector3) -> float:
		var above_base := at.y - base.y
		var r := lerpf(radius, radius * 0.88, clampf(above_base / height, 0.0, 1.0))
		var radial := Vector2(at.x - base.x, at.z - base.z).length() - r
		var vertical := absf(above_base - (height - 1.0) * 0.5) - (height + 1.0) * 0.5
		return -(minf(maxf(radial, vertical), 0.0) + Vector2(maxf(radial, 0.0), maxf(vertical, 0.0)).length()), material_id)


## Natural rock sticking out of the ground, away from the combat ring. Each piece looks loose but
## is joined to the ground, so earth magic can pull chunks out of it, or cut it free and lift it
## whole. Weights are for the parts above the floor.
func _add_outcrops(grid: VoxelGrid) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = layout_seed + 2
	noise.frequency = 0.8
	noise.fractal_octaves = 2
	var stone := TerrainMaterials.STONE
	var cliff := TerrainMaterials.CLIFF
	# A boulder half sunk in the ground, west of the ring (about 470 kg).
	_add_boulder(grid, Vector3(-17.0, FLOOR_LEVEL, 2.0), Vector3(1.1, 1.0, 1.05), 0.35, 0.4, stone, noise, 0.12)
	# A big rounded tor, north-east (about 3 t).
	_add_boulder(grid, Vector3(19.0, FLOOR_LEVEL, -4.0), Vector3(2.2, 1.7, 1.9), 0.5, -0.5, stone, noise, 0.16)
	# A leaning spire of cliff rock, north, near the cliffs (about 800 kg).
	_add_spire(grid, Vector3(-7.0, FLOOR_LEVEL, -24.0), 0.95, 0.45, 5.0, Vector3(0.16, 0.0, 0.06), cliff, noise)
	# A slab of cliff rock standing on its edge, south-east (about 340 kg).
	var slab_basis := Basis(Vector3.UP, deg_to_rad(35.0)) * Basis(Vector3.RIGHT, deg_to_rad(12.0))
	_add_slab(grid, Vector3(23.0, FLOOR_LEVEL + 0.6, 20.0), Vector3(2.8, 2.0, 0.75), slab_basis, cliff, noise)


## A rough, rounded boulder with the given radii, standing on `base` and sunk `sink` metres into
## the ground, turned by `yaw` around the vertical. `roughness` (m) is how far its surface strays
## from a smooth ellipsoid.
func _add_boulder(grid: VoxelGrid, base: Vector3, radii: Vector3, sink: float, yaw: float, material_id: int, noise: FastNoiseLite, roughness: float) -> void:
	var center := base + Vector3.UP * (radii.y - sink)
	var to_local := Basis(Vector3.UP, yaw).inverse()
	var reach := radii + Vector3.ONE * (roughness + grid.spacing * 2.0)
	grid.stamp(AABB(center - reach, reach * 2.0), func(at: Vector3) -> float:
		var local := to_local * (at - center)
		# Distance to an ellipsoid (a close estimate, exact on its surface).
		var k0 := (local / radii).length()
		var k1 := (local / (radii * radii)).length()
		var outside := k0 * (k0 - 1.0) / k1 if k1 > 0.0001 else -radii[radii.min_axis_index()]
		return -outside + noise.get_noise_3dv(at) * roughness, material_id)


## A rough spire leaning by `lean` (horizontal offset per metre of height), tapering from
## `base_radius` at the ground to `top_radius`, `height` metres above `base`. Its foot goes 0.6 m
## into the ground.
func _add_spire(grid: VoxelGrid, base: Vector3, base_radius: float, top_radius: float, height: float, lean: Vector3, material_id: int, noise: FastNoiseLite) -> void:
	var axis := (Vector3.UP + Vector3(lean.x, 0.0, lean.z)).normalized()
	var foot := base - axis * 0.6
	var length := (height + 0.6) / axis.y
	var top := foot + axis * length
	var low := foot.min(top) - Vector3.ONE * (base_radius + 0.6)
	var high := foot.max(top) + Vector3.ONE * (base_radius + 0.6)
	grid.stamp(AABB(low, high - low), func(at: Vector3) -> float:
		var offset := at - foot
		var along := offset.dot(axis)
		var radius := lerpf(base_radius, top_radius, clampf(along / length, 0.0, 1.0))
		var radial := (offset - axis * along).length() - radius
		var vertical := absf(along - length * 0.5) - length * 0.5
		var distance := minf(maxf(radial, vertical), 0.0) + Vector2(maxf(radial, 0.0), maxf(vertical, 0.0)).length()
		return -distance + noise.get_noise_3dv(at) * 0.12, material_id)


## A rough slab: a box of `slab_size` centred on `center`, turned by `slab_basis`.
func _add_slab(grid: VoxelGrid, center: Vector3, slab_size: Vector3, slab_basis: Basis, material_id: int, noise: FastNoiseLite) -> void:
	var half := slab_size * 0.5
	var to_local := slab_basis.inverse()
	var reach := Vector3.ONE * (half.length() + grid.spacing * 2.0)
	grid.stamp(AABB(center - reach, reach * 2.0), func(at: Vector3) -> float:
		return -_box_distance(to_local * (at - center), half) + noise.get_noise_3dv(at) * 0.08, material_id)


static func _box_distance(local: Vector3, half: Vector3) -> float:
	var q := local.abs() - half
	return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() + minf(maxf(q.x, maxf(q.y, q.z)), 0.0)


## The ring of cliffs around the arena: rough blocks of rock of different heights, leaning back
## a little. Built a vertical line of points at a time, which is much faster than shape by shape.
func _add_cliffs(grid: VoxelGrid) -> void:
	var blocks := _cliff_blocks()
	var centers := PackedVector2Array()
	var alongs := PackedVector2Array()
	var outs := PackedVector2Array()
	var halves := PackedVector2Array()
	var block_tops := PackedFloat32Array()
	for block in blocks:
		centers.append(block["center"])
		alongs.append(block["along"])
		outs.append(block["out"])
		halves.append(block["half"])
		block_tops.append(block["top"])
	# Which blocks reach into each 4 m square of the map.
	const CELL := 4.0
	var cells_per_side := ceili(2.0 * TERRAIN_EXTENT / CELL) + 1
	var index: Array[PackedInt32Array] = []
	index.resize(cells_per_side * cells_per_side)
	for b in blocks.size():
		var center := centers[b]
		var reach := halves[b].length() + 1.0
		var low := Vector2i(((center - Vector2.ONE * reach + Vector2.ONE * TERRAIN_EXTENT) / CELL).floor())
		var high := Vector2i(((center + Vector2.ONE * reach + Vector2.ONE * TERRAIN_EXTENT) / CELL).floor())
		for cz in range(maxi(low.y, 0), mini(high.y, cells_per_side - 1) + 1):
			for cx in range(maxi(low.x, 0), mini(high.x, cells_per_side - 1) + 1):
				var list := index[cz * cells_per_side + cx]
				list.append(b)
				index[cz * cells_per_side + cx] = list

	var noise := FastNoiseLite.new()
	noise.seed = layout_seed
	noise.frequency = 0.3
	noise.fractal_octaves = 2
	var spacing := grid.spacing
	var d := grid.density
	var m := grid.material
	var lean := 0.06
	var first_y := maxi(ceili((FLOOR_LEVEL - 0.6 - grid.origin.y) / spacing), 0)
	var insides := PackedFloat32Array()
	var tops := PackedFloat32Array()
	for z in grid.size.z:
		var wz := grid.origin.z + z * spacing
		for x in grid.size.x:
			var wx := grid.origin.x + x * spacing
			var cell := Vector2i(floori((wx + TERRAIN_EXTENT) / CELL), floori((wz + TERRAIN_EXTENT) / CELL))
			if cell.x < 0 or cell.y < 0 or cell.x >= cells_per_side or cell.y >= cells_per_side:
				continue
			var nearby: PackedInt32Array = index[cell.y * cells_per_side + cell.x]
			if nearby.is_empty():
				continue
			insides.clear()
			tops.clear()
			var highest := -INF
			for b in nearby:
				var offset := Vector2(wx, wz) - centers[b]
				var q := Vector2(absf(offset.dot(alongs[b])), absf(offset.dot(outs[b]))) - halves[b]
				var outside := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)
				if outside > spacing * 2.0:
					continue
				insides.append(-outside)
				tops.append(block_tops[b])
				highest = maxf(highest, block_tops[b])
			if insides.is_empty():
				continue
			var last_y := mini(ceili((highest + 1.0 - grid.origin.y) / spacing), grid.size.y - 1)
			for y in range(first_y, last_y + 1):
				var wy := grid.origin.y + y * spacing
				var value := -INF
				for k in insides.size():
					value = maxf(value, minf(insides[k] - lean * maxf(wy, 0.0), tops[k] - wy))
				if absf(value) < spacing * 2.0:
					value += noise.get_noise_3d(wx, wy, wz) * 0.45
				value = clampf(value, -spacing, spacing)
				var i := (y * grid.size.z + z) * grid.size.x + x
				if value > d[i]:
					d[i] = value
					m[i] = TerrainMaterials.CLIFF


## The cliff blocks: 11 along each side and a big one in each corner. Each is a footprint
## (centre, axes, half size) and a top height.
func _cliff_blocks() -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = layout_seed
	var blocks: Array[Dictionary] = []
	for outward: Vector2 in [Vector2(0.0, -1.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(-1.0, 0.0)]:
		var along := Vector2(-outward.y, outward.x)
		var segments := 11
		for i in segments:
			var t := lerpf(-HALF_SIZE - 3.0, HALF_SIZE + 3.0, (float(i) + 0.5) / float(segments))
			var width := rng.randf_range(6.5, 8.5)
			var depth := rng.randf_range(4.5, 6.0)
			var yaw := rng.randf_range(-0.1, 0.1)
			blocks.append({
				"center": along * t + outward * (HALF_SIZE + rng.randf_range(0.1, 0.7) + depth * 0.5),
				"along": along.rotated(yaw),
				"out": outward.rotated(yaw),
				"half": Vector2(width, depth) * 0.5,
				"top": rng.randf_range(5.0, 8.5),
			})
	for corner: Vector2 in [Vector2(1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, 1.0), Vector2(-1.0, -1.0)]:
		var yaw := rng.randf() * TAU
		blocks.append({
			"center": corner * (HALF_SIZE + 2.5),
			"along": Vector2.RIGHT.rotated(yaw),
			"out": Vector2.DOWN.rotated(yaw),
			"half": Vector2.ONE * rng.randf_range(4.0, 5.0),
			"top": rng.randf_range(7.5, 9.3),
		})
	return blocks

#endregion

## Invisible walls at the edge of the playable area. They are on their own physics layer:
## they stop characters, objects and the camera, but the crosshair passes through them, so the
## cliff faces behind them can still be targeted.
func _build_boundary() -> void:
	var sides := {"North": Vector3.FORWARD, "East": Vector3.RIGHT, "South": Vector3.BACK, "West": Vector3.LEFT}
	for side_name: String in sides:
		var outward: Vector3 = sides[side_name]
		var span := HALF_SIZE * 2.0 + 8.0
		var wall_size := Vector3(span, BOUNDARY_HEIGHT, 4.0) if absf(outward.z) > 0.5 else Vector3(4.0, BOUNDARY_HEIGHT, span)
		var wall := StaticBody3D.new()
		wall.name = "Boundary" + side_name
		wall.collision_layer = PhysicsLayers.BOUNDARY
		wall.collision_mask = 0
		wall.position = outward * (HALF_SIZE + 2.0) + Vector3.UP * (BOUNDARY_HEIGHT * 0.5 - 1.0)
		var box := BoxShape3D.new()
		box.size = wall_size
		var collision := CollisionShape3D.new()
		collision.shape = box
		wall.add_child(collision)
		add_child(wall)


## Distant mesas and the ground outside the arena: backdrop only, far out of reach.
func _build_scenery() -> void:
	# The outside ground is a frame around the terrain, not a plane under it: holes dug in the
	# terrain must show the ground's insides, not a backdrop.
	var outer_size := 450.0
	var inner_size := TERRAIN_EXTENT - 0.5
	var height := FLOOR_LEVEL - 0.3
	var frame := SurfaceTool.new()
	frame.begin(Mesh.PRIMITIVE_TRIANGLES)
	frame.set_normal(Vector3.UP)
	for side in 4:
		var turn := Basis(Vector3.UP, side * PI * 0.5)
		# A strip from the terrain's edge out to the horizon, wide enough to meet the next strip.
		var corners := [
			Vector3(-outer_size, height, -outer_size), Vector3(outer_size, height, -outer_size),
			Vector3(inner_size, height, -inner_size), Vector3(-inner_size, height, -inner_size)]
		for k: int in [0, 1, 2, 0, 2, 3]:
			frame.add_vertex(turn * (corners[k] as Vector3))
	var outer := MeshInstance3D.new()
	outer.name = "OuterGround"
	outer.mesh = frame.commit()
	outer.material_override = GameMaterials.outer_ground()
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outer)

	var rng := RandomNumberGenerator.new()
	rng.seed = layout_seed + 1
	var mesas := SurfaceTool.new()
	mesas.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 18
	for i in count:
		var angle := TAU * float(i) / float(count) + rng.randf_range(-0.12, 0.12)
		var distance := rng.randf_range(140.0, 230.0)
		var mesa_size := Vector3(rng.randf_range(30.0, 70.0), rng.randf_range(18.0, 55.0), rng.randf_range(30.0, 70.0))
		var spot := Vector3(sin(angle), 0.0, cos(angle)) * distance + Vector3.UP * (mesa_size.y * 0.5 - 2.0)
		RockMesh.append(mesas, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), spot), mesa_size, layout_seed * 1000 + i, 0.12)
	var mesa_instance := MeshInstance3D.new()
	mesa_instance.name = "Mesas"
	mesa_instance.mesh = mesas.commit()
	mesa_instance.material_override = GameMaterials.distant_rock()
	mesa_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesa_instance)
