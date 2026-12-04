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
## Water lies on it (a WaterField): a pond in the south-west, a stone cistern held shut by a plug
## of earth above a dry channel that runs down to the pond, a rock pool in the north-east, and a
## deep lake along the north cliffs, deep enough to swim in, with water for the biggest bending.
## The water follows the terrain as it changes: dig beside the pond and it pours into the hole.
## Things created during a fight (rocks, pieces that broke off) are spawned into World/Spawned.
## Characters spawn wherever they are placed in main.tscn; keep the centre and the south side
## of the arena clear for them.

## The arena floor is a square of 2 x HALF_SIZE metres, ringed by cliffs.
const HALF_SIZE := 30.0
## The invisible boundary stands this far from the centre: behind the cliff faces, on top of the
## cliffs, so they can be stood on, short of their outer edge.
const BOUNDARY_DISTANCE := 33.5
## Height of the invisible boundary walls. Taller than the cliffs so nothing escapes.
const BOUNDARY_HEIGHT := 18.0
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

## The water covers x and z from -WATER_EXTENT to WATER_EXTENT (the playable area and a little more).
const WATER_EXTENT := 32.0
## The pond: centre (x, z), radii (m), turn (rad), water level (m) and greatest depth (m).
const POND_CENTER := Vector2(-18.0, 21.0)
const POND_RADII := Vector2(6.0, 4.2)
const POND_YAW := 0.3
const POND_LEVEL := -0.3
const POND_DEPTH := 1.6
## The cistern: a square stone tank (centre, half its outer width, wall thickness, height of the
## wall tops and of its inside floor) full of water up to CISTERN_LEVEL. A plug of earth
## PLUG_WIDTH wide closes the middle of its south wall: pull it out and the water pours out.
const CISTERN_CENTER := Vector2(-26.4, 11.2)
const CISTERN_HALF := 2.1
const CISTERN_WALL := 0.7
const CISTERN_TOP := 1.5
const CISTERN_FLOOR := 0.25
const CISTERN_LEVEL := 1.2
const PLUG_WIDTH := 1.0
## The dry channel from the plug down to the pond: a curve through these points. Its bed rises from
## CHANNEL_START at the cistern to a sill (CHANNEL_SILL, above the pond's level, so the channel
## stays dry) four fifths of the way along, and drops to CHANNEL_END in the pond.
const CHANNEL_POINTS: Array[Vector2] = [Vector2(-26.4, 13.4), Vector2(-24.8, 16.2), Vector2(-20.9, 17.6)]
const CHANNEL_START := -0.4
const CHANNEL_SILL := -0.22
const CHANNEL_END := -0.55
const CHANNEL_HALF_WIDTH := 0.35
const CHANNEL_SIDE := 0.45
## The rock pool, north-east: centre, radius, water level and depth.
const POOL_CENTER := Vector2(24.5, -10.5)
const POOL_RADIUS := 2.3
const POOL_LEVEL := -0.15
const POOL_DEPTH := 0.7
## The lake, north, between the cliffs and the jump steps: a long basin (centre, radii) and a round
## lobe east of the steps (centre, radii), joined, with one water level (m) and greatest depth (m).
## About 580 m³ of water, so the strongest bender can draw a full ball (150 m³) and leave plenty.
const LAKE_CENTER := Vector2(10.5, -24.0)
const LAKE_RADII := Vector2(12.0, 4.2)
const LAKE_EAST_CENTER := Vector2(23.5, -21.8)
const LAKE_EAST_RADII := Vector2(4.6, 5.6)
## Its water lies well below the floor (with a wide, gentle bank up to it), so that water landing in
## it (a big ball let go over it) mostly stays in it instead of flooding the floor; its bed stays
## above the bedrock.
const LAKE_LEVEL := -0.7
const LAKE_DEPTH := 4.4
const LAKE_BANK := 2.0
## Width (m) of the lake's slope from its shore down to its greatest depth (the pond's is at most
## 3.8 m): a wide shelf to wade, then deep water to swim.
const LAKE_SLOPE := 5.0

## Seed of the cliff layout. Change it for a different look.
@export var layout_seed := 7:
	set(value):
		layout_seed = value
		if is_node_ready():
			_rebuild()

var terrain: VoxelTerrain
## The water lying on the terrain.
var water: WaterField

var _water_noise: FastNoiseLite


func _ready() -> void:
	_build()


## Restores everything a fight changed in the arena: the terrain goes back to how it was built,
## and the water to where it was.
func reset() -> void:
	if terrain != null:
		terrain.reset()
	if water != null:
		water.reset()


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
	water = null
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
	_add_basins(grid)
	_add_features(grid)
	_add_outcrops(grid)
	_add_cistern(grid)

	var material := GameMaterials.terrain()
	material.set_shader_parameter(&"ring_radius", COMBAT_RING_RADIUS)
	material.set_shader_parameter(&"arena_half_size", HALF_SIZE)
	material.set_shader_parameter(&"floor_level", FLOOR_LEVEL)
	terrain = VoxelTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.setup(grid, BEDROCK_HEIGHT)
	_build_water()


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

#region Water

## The water lying on the terrain, filling the pond (and the end of the channel), the cistern, the
## pool and the lake, and what draws it.
func _build_water() -> void:
	water = WaterField.new()
	water.name = "Water"
	add_child(water)
	water.setup(terrain, Rect2(-WATER_EXTENT, -WATER_EXTENT, WATER_EXTENT * 2.0, WATER_EXTENT * 2.0))
	water.fill(Vector3(POND_CENTER.x, 0.0, POND_CENTER.y), POND_LEVEL)
	water.fill(Vector3(CISTERN_CENTER.x, 0.0, CISTERN_CENTER.y), CISTERN_LEVEL)
	water.fill(Vector3(POOL_CENTER.x, 0.0, POOL_CENTER.y), POOL_LEVEL)
	water.fill(Vector3(LAKE_CENTER.x, 0.0, LAKE_CENTER.y), LAKE_LEVEL)
	water.mark_initial()
	var surface := WaterSurface.new()
	surface.name = "WaterSurface"
	add_child(surface)
	surface.setup(water)


## Hollows in the floor for water: the pond, the channel down to it, the rock pool and the lake.
func _add_basins(grid: VoxelGrid) -> void:
	_water_noise = FastNoiseLite.new()
	_water_noise.seed = layout_seed + 3
	_water_noise.frequency = 0.5
	var pond_reach := maxf(POND_RADII.x, POND_RADII.y) + 2.0
	_lower_ground(grid, Rect2(POND_CENTER - Vector2.ONE * pond_reach, Vector2.ONE * pond_reach * 2.0), _pond_height)
	var low := CHANNEL_POINTS[0].min(CHANNEL_POINTS[1]).min(CHANNEL_POINTS[2]) - Vector2.ONE * 1.2
	var high := CHANNEL_POINTS[0].max(CHANNEL_POINTS[1]).max(CHANNEL_POINTS[2]) + Vector2.ONE * 1.2
	_lower_ground(grid, Rect2(low, high - low), _channel_height)
	var pool_reach := POOL_RADIUS + 1.5
	_lower_ground(grid, Rect2(POOL_CENTER - Vector2.ONE * pool_reach, Vector2.ONE * pool_reach * 2.0), _pool_height)
	var lake_low := (LAKE_CENTER - LAKE_RADII).min(LAKE_EAST_CENTER - LAKE_EAST_RADII) - Vector2.ONE * 2.0
	var lake_high := (LAKE_CENTER + LAKE_RADII).max(LAKE_EAST_CENTER + LAKE_EAST_RADII) + Vector2.ONE * 2.0
	_lower_ground(grid, Rect2(lake_low, lake_high - lake_low), _lake_height)


## Lowers the floor inside `area` (x, z) to the height `height` gives (a function of x and z, m);
## where it gives the floor level or more, the ground is left as it is.
func _lower_ground(grid: VoxelGrid, area: Rect2, height: Callable) -> void:
	var spacing := grid.spacing
	var first_x := maxi(ceili((area.position.x - grid.origin.x) / spacing), 0)
	var last_x := mini(floori((area.end.x - grid.origin.x) / spacing), grid.size.x - 1)
	var first_z := maxi(ceili((area.position.y - grid.origin.z) / spacing), 0)
	var last_z := mini(floori((area.end.y - grid.origin.z) / spacing), grid.size.z - 1)
	var d := grid.density
	var top_y := mini(ceili((FLOOR_LEVEL + spacing * 2.0 - grid.origin.y) / spacing), grid.size.y - 1)
	for z in range(first_z, last_z + 1):
		var wz := grid.origin.z + z * spacing
		for x in range(first_x, last_x + 1):
			var wx := grid.origin.x + x * spacing
			var h: float = height.call(wx, wz)
			if h >= FLOOR_LEVEL - 0.0001:
				continue
			# The distance to a sloping surface is shorter than the height above it.
			var slope := Vector2(float(height.call(wx + 0.1, wz)) - h, float(height.call(wx, wz + 0.1)) - h).length() / 0.1
			var scale := 1.0 / sqrt(1.0 + slope * slope)
			for y in range(maxi(floori((h - spacing * 2.0 - grid.origin.y) / spacing), 0), top_y + 1):
				var value := clampf((h - (grid.origin.y + y * spacing)) * scale, -spacing, spacing)
				var i := (y * grid.size.z + z) * grid.size.x + x
				if value < d[i]:
					d[i] = value


func _pond_height(x: float, z: float) -> float:
	return _basin_height(Vector2(x, z), POND_CENTER, POND_RADII, POND_YAW, POND_LEVEL, POND_DEPTH, 1.3, 0.07)


func _pool_height(x: float, z: float) -> float:
	return _basin_height(Vector2(x, z), POOL_CENTER, Vector2(POOL_RADIUS, POOL_RADIUS * 0.85), 0.6, POOL_LEVEL, POOL_DEPTH, 0.9, 0.1)


## The lake's two basins joined: the lower ground of the two.
func _lake_height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	return minf(_basin_height(p, LAKE_CENTER, LAKE_RADII, 0.0, LAKE_LEVEL, LAKE_DEPTH, LAKE_BANK, 0.07, LAKE_SLOPE),
		_basin_height(p, LAKE_EAST_CENTER, LAKE_EAST_RADII, 0.0, LAKE_LEVEL, LAKE_DEPTH, LAKE_BANK, 0.07, LAKE_SLOPE))


## Height of the ground at `p` in an oval basin whose shoreline (where the ground meets `level`) has
## the given radii, wavering by `waver` (share of the radius). Under the water the bed slopes gently
## from the shore and flattens out `deepest` m below the level, at most `slope` m from the shore; out
## of it, a bank `bank` m wide rises to the floor.
func _basin_height(p: Vector2, center: Vector2, radii: Vector2, yaw: float, level: float, deepest: float, bank: float, waver: float, slope := 3.8) -> float:
	var local := (p - center).rotated(-yaw)
	var rho := (local / radii).length()
	var distance := local.length()
	var reach := distance / rho if rho > 0.0001 else minf(radii.x, radii.y)
	if distance > 0.0001:
		reach *= 1.0 + waver * _water_noise.get_noise_2d(local.x / distance * 3.0, local.y / distance * 3.0)
	var inside := reach - distance
	if inside < 0.0:
		var u := -inside / bank
		if u >= 1.0:
			return FLOOR_LEVEL
		return level + (FLOOR_LEVEL - level) * (1.5 * u - 0.5 * u * u * u)
	# The bed falls at a gentle 0.3 from the shore, steepest half-way, and is flat at the bottom.
	var flat := clampf(reach * 0.7, 1.0, slope)
	var a := minf(0.3, 1.4 * deepest / flat)
	var c := (a * flat - 2.0 * deepest) / (flat * flat * flat)
	var b := (-a - 3.0 * c * flat * flat) / (2.0 * flat)
	var s := minf(inside, flat)
	var below := a * s + b * s * s + c * s * s * s
	return level - below + _water_noise.get_noise_2dv(p * 1.7) * 0.07 * below / deepest


## Height of the channel's bed at (x, z), or the floor level away from it. It starts at the
## cistern's wall (nothing behind that) and ends in the pond.
func _channel_height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := INF
	var best_t := 0.0
	const SAMPLES := 30
	for k in SAMPLES + 1:
		var t := float(k) / SAMPLES
		var distance := p.distance_squared_to(_channel_point(t))
		if distance < best:
			best = distance
			best_t = t
	if best_t <= 0.0 and (p - CHANNEL_POINTS[0]).dot(CHANNEL_POINTS[1] - CHANNEL_POINTS[0]) < 0.0:
		return FLOOR_LEVEL
	var across := sqrt(best)
	var bed := lerpf(CHANNEL_START, CHANNEL_SILL, best_t / 0.8) if best_t < 0.8 else lerpf(CHANNEL_SILL, CHANNEL_END, (best_t - 0.8) / 0.2)
	if across <= CHANNEL_HALF_WIDTH:
		return bed
	var u := (across - CHANNEL_HALF_WIDTH) / CHANNEL_SIDE
	if u >= 1.0:
		return FLOOR_LEVEL
	return lerpf(bed, FLOOR_LEVEL, smoothstep(0.0, 1.0, u))


func _channel_point(t: float) -> Vector2:
	var a := CHANNEL_POINTS[0].lerp(CHANNEL_POINTS[1], t)
	var b := CHANNEL_POINTS[1].lerp(CHANNEL_POINTS[2], t)
	return a.lerp(b, t)


## The cistern: a square tank of cut stone, sunk a little into the ground, whose south wall is
## closed in the middle by a plug of packed earth (soil), right where the channel starts.
func _add_cistern(grid: VoxelGrid) -> void:
	var center := Vector3(CISTERN_CENTER.x, FLOOR_LEVEL, CISTERN_CENTER.y)
	var bottom := FLOOR_LEVEL - 0.6
	var outer_center := Vector3(center.x, (CISTERN_TOP + bottom) * 0.5, center.z)
	var outer_half := Vector3(CISTERN_HALF, (CISTERN_TOP - bottom) * 0.5, CISTERN_HALF)
	var inner := CISTERN_HALF - CISTERN_WALL
	var inner_center := Vector3(center.x, (CISTERN_FLOOR + CISTERN_TOP + 1.0) * 0.5, center.z)
	var inner_half := Vector3(inner, (CISTERN_TOP + 1.0 - CISTERN_FLOOR) * 0.5, inner)
	var plug_center := Vector3(center.x, outer_center.y, center.z + CISTERN_HALF - CISTERN_WALL * 0.5)
	var plug_half := Vector3(PLUG_WIDTH * 0.5, outer_half.y, CISTERN_WALL * 0.5 + 0.05)
	var reach := outer_half + Vector3.ONE * grid.spacing * 2.0
	var bounds := AABB(outer_center - reach, reach * 2.0)
	var tank := func(at: Vector3) -> float:
		return maxf(_box_distance(at - outer_center, outer_half), -_box_distance(at - inner_center, inner_half))
	grid.stamp(bounds, func(at: Vector3) -> float:
		return -maxf(float(tank.call(at)), -_box_distance(at - plug_center, plug_half)), TerrainMaterials.CUT_STONE)
	grid.stamp(bounds, func(at: Vector3) -> float:
		return -maxf(float(tank.call(at)), _box_distance(at - plug_center, plug_half)), TerrainMaterials.SOIL)

#endregion

## Invisible walls at the edge of the playable area: on top of the cliffs, a few metres behind
## their faces, so the cliffs can be climbed and stood on but not left. They are on their own
## physics layer: they stop characters, objects and the camera, but the crosshair passes through
## them.
func _build_boundary() -> void:
	var sides := {"North": Vector3.FORWARD, "East": Vector3.RIGHT, "South": Vector3.BACK, "West": Vector3.LEFT}
	for side_name: String in sides:
		var outward: Vector3 = sides[side_name]
		var span := BOUNDARY_DISTANCE * 2.0 + 8.0
		var wall_size := Vector3(span, BOUNDARY_HEIGHT, 4.0) if absf(outward.z) > 0.5 else Vector3(4.0, BOUNDARY_HEIGHT, span)
		var wall := StaticBody3D.new()
		wall.name = "Boundary" + side_name
		wall.collision_layer = PhysicsLayers.BOUNDARY
		wall.collision_mask = 0
		wall.position = outward * (BOUNDARY_DISTANCE + 2.0) + Vector3.UP * (BOUNDARY_HEIGHT * 0.5 - 1.0)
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
