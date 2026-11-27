@tool
class_name GameMaterials
extends RefCounted
## Shared placeholder materials, created on first use and cached.

const GROUND_SHADER := preload("res://assets/shaders/ground.gdshader")
const STONE_SHADER := preload("res://assets/shaders/stone.gdshader")
const HIGHLIGHT_SHADER := preload("res://assets/shaders/highlight.gdshader")

static var _cache := {}


## Loose rocks pulled out of the ground: darker and browner than the floor so they stand out.
static func rock() -> ShaderMaterial:
	return _stone(&"rock", Color(0.30, 0.24, 0.19), Color(0.50, 0.41, 0.32), 2.2, 0.25)


## The hollow left where a rock was extracted (vertex coloured).
static func ground_mark() -> StandardMaterial3D:
	if not _cache.has(&"ground_mark"):
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		material.roughness = 1.0
		_cache[&"ground_mark"] = material
	return _cache[&"ground_mark"]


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


## Arena floor (tiles, combat ring marking).
static func ground() -> ShaderMaterial:
	if not _cache.has(&"ground"):
		var material := ShaderMaterial.new()
		material.shader = GROUND_SHADER
		_cache[&"ground"] = material
	return _cache[&"ground"]


## Rough reddish rock of the boundary cliffs.
static func cliff() -> ShaderMaterial:
	return _stone(&"cliff", Color(0.37, 0.30, 0.24), Color(0.57, 0.46, 0.36), 0.45, 0.4)


## Cut stone for platforms, steps and columns.
static func cut_stone() -> ShaderMaterial:
	return _stone(&"cut_stone", Color(0.40, 0.35, 0.30), Color(0.55, 0.49, 0.42), 0.8, 0.1)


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
