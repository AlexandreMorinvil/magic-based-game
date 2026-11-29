@tool
class_name MatterMechanics
extends RefCounted
## How a piece of matter stands up to blows: what Breakage reads to decide whether it dents,
## cracks, splits or shatters, and Fracture to shape the pieces. The values of a single material
## come from TerrainMaterials; a piece made of several (soil over stone) gets their average,
## weighted by how much of each it holds.
##
## Anything that can break (rocks now; ice, walls and pillars later) describes itself with one of
## these, so the rules of breaking don't need to know what it is.

## Energy per kilogram (J/kg) of a blow a 1 m piece takes before it breaks.
var strength := 170.0
## How little it gives under a blow (the one that gives more takes more of it).
var hardness := 1.0
## Energy (J) it takes to crush a cubic metre of it into a dent.
var crush := 600000.0
## 0..1: brittle matter flies into many sharp pieces, soft matter into a few lumps.
var brittleness := 0.8
## How rough the faces it breaks along are, relative to the size of the piece.
var roughness := 0.06
## 0..1: how much it breaks along straight lines.
var grain := 0.0
## The material most of it is made of (a TerrainMaterials id): its dust, chips and sounds.
var material := TerrainMaterials.STONE

static var _by_material: Dictionary[int, MatterMechanics] = {}


## The mechanics of one material (shared: don't change it).
static func of(material_id: int) -> MatterMechanics:
	var found: MatterMechanics = _by_material.get(material_id)
	if found != null:
		return found
	found = MatterMechanics.new()
	found.strength = TerrainMaterials.property(TerrainMaterials.STRENGTHS, material_id)
	found.hardness = TerrainMaterials.property(TerrainMaterials.HARDNESS, material_id)
	found.crush = TerrainMaterials.property(TerrainMaterials.CRUSH, material_id)
	found.brittleness = TerrainMaterials.property(TerrainMaterials.BRITTLENESS, material_id)
	found.roughness = TerrainMaterials.property(TerrainMaterials.ROUGHNESS, material_id)
	found.grain = TerrainMaterials.property(TerrainMaterials.GRAIN, material_id)
	found.material = material_id
	_by_material[material_id] = found
	return found


## The mechanics of the matter in `grid`: each material's values weighted by how much of it the
## grid holds. Unbreakable matter (bedrock) in it makes the whole unbreakable.
static func of_grid(grid: VoxelGrid) -> MatterMechanics:
	var amounts: Dictionary[int, float] = {}
	var d := grid.density
	var m := grid.material
	for i in d.size():
		if d[i] > 0.0:
			amounts[m[i]] = amounts.get(m[i], 0.0) + grid.solid_fraction(d[i])
	if amounts.is_empty():
		return of(TerrainMaterials.STONE)
	if amounts.size() == 1:
		return of(amounts.keys()[0])
	var blend := MatterMechanics.new()
	blend.strength = 0.0
	blend.hardness = 0.0
	blend.crush = 0.0
	blend.brittleness = 0.0
	blend.roughness = 0.0
	blend.grain = 0.0
	var total := 0.0
	var most := 0.0
	for id in amounts:
		var share := amounts[id]
		var one := of(id)
		total += share
		blend.strength += one.strength * share
		blend.hardness += one.hardness * share
		blend.crush += one.crush * share
		blend.brittleness += one.brittleness * share
		blend.roughness += one.roughness * share
		blend.grain += one.grain * share
		if share > most:
			most = share
			blend.material = id
	blend.strength /= total
	blend.hardness /= total
	blend.crush /= total
	blend.brittleness /= total
	blend.roughness /= total
	blend.grain /= total
	return blend
