@tool
class_name Arena
extends Node3D
## The combat arena, built entirely from code: floor, boundary cliffs, terrain features,
## lighting and sky. It also builds in the editor (@tool), so the 3D view shows the real arena.
##
## Everything here is static and permanent. Things created during a fight (rocks, walls,
## extraction marks...) are spawned into World/Spawned instead, so a reset can remove them.
## Static bodies are tagged with Surface so abilities can tell what they are made of.
## Characters spawn wherever they are placed in main.tscn; keep the centre and the
## south side of the arena clear for them.

## The playable area is a square of 2 x HALF_SIZE metres.
const HALF_SIZE := 30.0
## Height of the invisible boundary collision. Taller than the cliffs so nothing escapes.
const BOUNDARY_HEIGHT := 16.0
const COMBAT_RING_RADIUS := 13.0

## Seed of the decorative rock layout. Change it for a different look.
@export var layout_seed := 7:
	set(value):
		layout_seed = value
		if is_node_ready():
			_rebuild()


func _ready() -> void:
	_build()


## Restores anything a fight changed in the static arena. Nothing yet: everything a fight
## creates lives in World/Spawned and is removed by World.reset_arena().
func reset() -> void:
	pass


func _build() -> void:
	_build_lighting()
	_build_floor()
	_build_boundary()
	_build_features()
	_build_scenery()


func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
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


func _build_floor() -> void:
	var extent := HALF_SIZE * 2.0 + 8.0
	var floor_body := _create_static_body("Floor", Vector3(0.0, -1.0, 0.0), true)
	_add_box_collision(floor_body, Vector3(extent, 2.0, extent))
	var plane := PlaneMesh.new()
	plane.size = Vector2(extent, extent)
	var floor_material := GameMaterials.ground()
	floor_material.set_shader_parameter(&"ring_radius", COMBAT_RING_RADIUS)
	floor_material.set_shader_parameter(&"arena_half_size", HALF_SIZE)
	_add_mesh(floor_body, plane, floor_material, Vector3(0.0, 1.0, 0.0))


## Invisible collision walls plus a ring of rough rock blocks merged into one mesh.
func _build_boundary() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = layout_seed
	var cliffs := SurfaceTool.new()
	cliffs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rock_index := 0
	var sides := {"North": Vector3.FORWARD, "East": Vector3.RIGHT, "South": Vector3.BACK, "West": Vector3.LEFT}
	for side_name: String in sides:
		var outward: Vector3 = sides[side_name]
		var along := outward.cross(Vector3.UP)
		var span := HALF_SIZE * 2.0 + 8.0
		var wall_size := Vector3(span, BOUNDARY_HEIGHT, 4.0) if absf(outward.z) > 0.5 else Vector3(4.0, BOUNDARY_HEIGHT, span)
		var wall_center := outward * (HALF_SIZE + 2.0) + Vector3.UP * (BOUNDARY_HEIGHT * 0.5 - 1.0)
		var wall := _create_static_body("Boundary" + side_name, wall_center, false)
		_add_box_collision(wall, wall_size)

		var segments := 11
		for i in segments:
			var t := lerpf(-HALF_SIZE - 3.0, HALF_SIZE + 3.0, (float(i) + 0.5) / float(segments))
			var block_size := Vector3(rng.randf_range(6.5, 8.5), rng.randf_range(5.5, 9.0), rng.randf_range(4.0, 6.0))
			var block_center := along * t + outward * (HALF_SIZE + block_size.z * 0.5 + 0.1) + Vector3.UP * (block_size.y * 0.5 - 0.6)
			var block_basis := Basis(along, Vector3.UP, -outward)
			block_basis = block_basis.rotated(Vector3.UP, rng.randf_range(-0.12, 0.12))
			block_basis = block_basis.rotated(along, rng.randf_range(-0.06, 0.06))
			RockMesh.append(cliffs, Transform3D(block_basis, block_center), block_size, layout_seed * 100 + rock_index, 0.12)
			rock_index += 1

	for corner: Vector2 in [Vector2(1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, 1.0), Vector2(-1.0, -1.0)]:
		var corner_size := Vector3(rng.randf_range(8.0, 10.0), rng.randf_range(8.0, 11.0), rng.randf_range(8.0, 10.0))
		var corner_center := Vector3(corner.x * (HALF_SIZE + 2.5), corner_size.y * 0.5 - 0.8, corner.y * (HALF_SIZE + 2.5))
		RockMesh.append(cliffs, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), corner_center), corner_size, layout_seed * 100 + rock_index, 0.14)
		rock_index += 1

	var cliff_instance := MeshInstance3D.new()
	cliff_instance.name = "Cliffs"
	cliff_instance.mesh = cliffs.commit()
	cliff_instance.material_override = GameMaterials.cliff()
	add_child(cliff_instance)


## Terrain to move around, take cover behind and gain height on.
func _build_features() -> void:
	var stone := GameMaterials.cut_stone()
	# Raised platform (2 m, too high to jump onto) with a ramp on its east side.
	_add_block("Platform", Vector3(-17.0, 1.0, -15.0), Vector3(10.0, 2.0, 10.0), stone, true)
	_add_ramp("PlatformRamp", Vector3(-5.0, 0.0, -15.0), Vector3(-12.0, 2.0, -15.0), 5.0, stone)
	# Steps of 0.6, 1.2, 1.8 and 2.4 m to practise jumping.
	for i in 4:
		var step_height := 0.6 * float(i + 1)
		_add_block("Step%d" % (i + 1), Vector3(9.0 + 3.0 * i, step_height * 0.5, -16.0), Vector3(2.2, step_height, 2.2), stone, true)
	# Low cover walls on both sides of the combat ring.
	_add_block("CoverWest", Vector3(-11.0, 0.55, 5.0), Vector3(4.0, 1.1, 1.0), stone, false, deg_to_rad(20.0))
	_add_block("CoverEast", Vector3(11.0, 0.55, 5.0), Vector3(4.0, 1.1, 1.0), stone, false, deg_to_rad(-20.0))
	# Tall columns: landmarks and full cover.
	_add_column("ColumnWest", Vector3(-21.0, 0.0, 11.0), 1.1, 6.0, stone)
	_add_column("ColumnEast", Vector3(21.0, 0.0, 11.0), 1.1, 6.0, stone)


## Distant mesas and the ground outside the arena (visual only).
func _build_scenery() -> void:
	var outer := MeshInstance3D.new()
	outer.name = "OuterGround"
	var outer_plane := PlaneMesh.new()
	outer_plane.size = Vector2(900.0, 900.0)
	outer.mesh = outer_plane
	outer.material_override = GameMaterials.outer_ground()
	outer.position = Vector3(0.0, -0.3, 0.0)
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


func _create_static_body(body_name: String, at: Vector3, extractable: bool) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = PhysicsLayers.WORLD
	body.collision_mask = 0
	body.position = at
	Surface.tag(body, Surface.EARTH, extractable)
	add_child(body)
	return body


func _add_box_collision(body: Node3D, box_size: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = box_size
	var collision := CollisionShape3D.new()
	collision.shape = box
	body.add_child(collision)


func _add_mesh(parent: Node3D, mesh: Mesh, material: Material, offset := Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = offset
	parent.add_child(instance)
	return instance


func _add_block(block_name: String, center: Vector3, block_size: Vector3, material: Material, extractable: bool, yaw := 0.0) -> void:
	var body := _create_static_body(block_name, center, extractable)
	body.rotation.y = yaw
	_add_box_collision(body, block_size)
	var mesh := BoxMesh.new()
	mesh.size = block_size
	_add_mesh(body, mesh, material)


## A sloped slab whose top surface goes from `low` to `high`.
func _add_ramp(ramp_name: String, low: Vector3, high: Vector3, width: float, material: Material) -> void:
	var thickness := 0.6
	var along := (high - low).normalized()
	var side := along.cross(Vector3.UP).normalized()
	var up := side.cross(along).normalized()
	if up.y < 0.0:
		up = -up
		side = -side
	var slab_size := Vector3(low.distance_to(high), thickness, width)
	var body := _create_static_body(ramp_name, (low + high) * 0.5 - up * thickness * 0.5, true)
	body.basis = Basis(along, up, side)
	_add_box_collision(body, slab_size)
	var mesh := BoxMesh.new()
	mesh.size = slab_size
	_add_mesh(body, mesh, material)


func _add_column(column_name: String, base: Vector3, radius: float, height: float, material: Material) -> void:
	var body := _create_static_body(column_name, base + Vector3.UP * height * 0.5, false)
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	var collision := CollisionShape3D.new()
	collision.shape = cylinder
	body.add_child(collision)
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.88
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 1
	_add_mesh(body, mesh, material)
