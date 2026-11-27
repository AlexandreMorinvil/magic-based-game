@tool
class_name TerrainMaterials
extends RefCounted
## The kinds of matter the terrain is made of. Every point of the terrain grid stores one of
## these ids. It gives the surface its colour, and the chunks taken out of it their mass.

const AIR := 0
## Packed earth: the top layer of the arena floor.
const SOIL := 1
## Rock under the soil.
const STONE := 2
## Dressed stone of the built features: platform, ramp, steps, cover walls, columns.
const CUT_STONE := 3
## Rough rock of the boundary cliffs.
const CLIFF := 4
## The bottom of the world. Too hard to pull out, so digging always stops on it.
const BEDROCK := 5

const NAMES: Array[String] = ["air", "soil", "stone", "cut stone", "cliff rock", "bedrock"]
## Surface colours (sRGB).
const COLORS: Array[Color] = [
	Color(0.0, 0.0, 0.0),
	Color(0.63, 0.54, 0.42),
	Color(0.47, 0.43, 0.39),
	Color(0.55, 0.50, 0.44),
	Color(0.55, 0.42, 0.33),
	Color(0.25, 0.22, 0.21),
]
## Mass of one cubic metre (kg/m³). Game values, far lighter than real rock: they are tuned
## with the forces of earth magic, so that a 1.5 m chunk of soil weighs about 140 kg.
const DENSITIES: Array[float] = [0.0, 88.0, 105.0, 100.0, 105.0, 120.0]

static var _linear_colors := PackedColorArray()


static func density_of(id: int) -> float:
	return DENSITIES[id] if id >= 0 and id < DENSITIES.size() else DENSITIES[STONE]


static func name_of(id: int) -> String:
	return NAMES[id] if id >= 0 and id < NAMES.size() else "matter"


## Every material's colour in linear space (vertex colours are used as-is by the terrain
## shader), indexed by id. 256 entries, so any byte is a valid index.
static func linear_palette() -> PackedColorArray:
	if _linear_colors.is_empty():
		for i in 256:
			_linear_colors.append(COLORS[i].srgb_to_linear() if i < COLORS.size() else COLORS[STONE].srgb_to_linear())
	return _linear_colors
