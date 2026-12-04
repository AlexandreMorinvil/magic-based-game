@tool
class_name GameMaterials
extends RefCounted
## Shared placeholder materials, created on first use and cached.

const TERRAIN_SHADER := preload("res://assets/shaders/terrain.gdshader")
const STONE_SHADER := preload("res://assets/shaders/stone.gdshader")
const HIGHLIGHT_SHADER := preload("res://assets/shaders/highlight.gdshader")
const WATER_SHADER := preload("res://assets/shaders/water.gdshader")
const WATER_DROPS_SHADER := preload("res://assets/shaders/water_drops.gdshader")
const LIQUID_BODY_SHADER := preload("res://assets/shaders/liquid_body.gdshader")
const HELD_WATER_SHADER := preload("res://assets/shaders/held_water.gdshader")
const LIQUID_MESH_SHADER := preload("res://assets/shaders/liquid_mesh.gdshader")

static var _cache := {}


## The terrain and the chunks of matter taken out of it (coloured by material, with the floor
## markings). Arena sets its layout uniforms (combat ring radius, arena size).
static func terrain() -> ShaderMaterial:
	if not _cache.has(&"terrain"):
		var material := ShaderMaterial.new()
		material.shader = TERRAIN_SHADER
		_cache[&"terrain"] = material
	return _cache[&"terrain"]


## The surface of the water lying on the terrain (WaterSurface sets the field textures).
static func water() -> ShaderMaterial:
	if not _cache.has(&"water"):
		var material := ShaderMaterial.new()
		material.shader = WATER_SHADER
		# Drawn before other see-through things (spray, dust), so it never covers them.
		material.render_priority = -1
		_cache[&"water"] = material
	return _cache[&"water"]


## The smooth surface of a body of water in the air (LiquidBody). Not shared: each body sets its own
## parcels.
static func liquid_surface() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = LIQUID_BODY_SHADER
	return material


## PROTOTYPE (prototype/mesh-water): big water drawn as a mesh (LiquidShell, WaterWave). Not shared:
## each sets its own uniforms.
static func liquid_mesh() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = LIQUID_MESH_SHADER
	return material


## The parcels of a body of water in the air (LiquidBody), one sphere each, overlapping: the same
## water, rippling a little (each sphere is a unit sphere scaled to its size).
static func liquid_parcels() -> ShaderMaterial:
	if not _cache.has(&"liquid_parcels"):
		var material := ShaderMaterial.new()
		material.shader = WATER_DROPS_SHADER
		material.set_shader_parameter(&"wobble", 0.04)
		# Many small spheres: each catching the sky at its rim would read as white beads.
		material.set_shader_parameter(&"reflection", 0.4)
		_cache[&"liquid_parcels"] = material
	return _cache[&"liquid_parcels"]


## Drops of water in the air (WaterDrops): the same water, still, catching the sky a little more.
static func water_drops() -> ShaderMaterial:
	if not _cache.has(&"water_drops"):
		var material := ShaderMaterial.new()
		material.shader = WATER_DROPS_SHADER
		material.set_shader_parameter(&"wobble", 0.0)
		material.set_shader_parameter(&"reflection", 0.95)
		_cache[&"water_drops"] = material
	return _cache[&"water_drops"]


## Water held in a hollow of a rock (WaterPocket). Not shared: each pocket sets its own columns.
static func held_water() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = HELD_WATER_SHADER
	material.render_priority = -1 # Like the water lying on the terrain.
	return material


## Procedural rocks that don't come from the terrain, and impact chips.
static func rock() -> ShaderMaterial:
	return _stone(&"rock", Color(0.30, 0.24, 0.19), Color(0.50, 0.41, 0.32), 2.2, 0.25)


## Rim-light overlay: &"target" (aimed at, white) or &"held" (being manipulated, warm).
static func highlight(mode: StringName) -> ShaderMaterial:
	var key := StringName("highlight_" + mode)
	if not _cache.has(key):
		var material := ShaderMaterial.new()
		material.shader = HIGHLIGHT_SHADER
		var held := mode == &"held"
		material.set_shader_parameter(&"rim_color", Color(1.0, 0.7, 0.35) if held else Color(1.0, 1.0, 1.0))
		material.set_shader_parameter(&"strength", 0.35 if held else 0.8)
		material.set_shader_parameter(&"base_glow", 0.0 if held else 0.04)
		_cache[key] = material
	return _cache[key]


## Distant scenery rock, slightly lighter so it reads as far away.
static func distant_rock() -> ShaderMaterial:
	return _stone(&"distant_rock", Color(0.44, 0.36, 0.30), Color(0.60, 0.50, 0.41), 0.06, 0.2)


## Ground outside the arena.
static func outer_ground() -> ShaderMaterial:
	return _stone(&"outer_ground", Color(0.55, 0.47, 0.37), Color(0.68, 0.59, 0.47), 0.08, 0.0)


static func _stone(key: StringName, dark: Color, light: Color, noise_scale: float, dust: float) -> ShaderMaterial:
	if not _cache.has(key):
		var material := ShaderMaterial.new()
		material.shader = STONE_SHADER
		material.set_shader_parameter(&"color_dark", dark)
		material.set_shader_parameter(&"color_light", light)
		material.set_shader_parameter(&"noise_scale", noise_scale)
		material.set_shader_parameter(&"dust_amount", dust)
		_cache[key] = material
	return _cache[key]
