class_name World
extends Node3D
## Owns everything that exists in the arena: the arena with its terrain and water, the
## characters, and the objects created during play. Provides spawning (with per-kind limits), the
## arena reset, and an event channel that presentation (effects, sound) listens to.
##
## Matter is kept, not deleted: pieces of terrain that break off become rocks, and when there
## are too many rocks the oldest one lying still settles back into the ground where it lies.
## Water is kept too: water in the air (a body of water, LiquidBody, under `liquids`; drops) lands
## back into the water lying on the terrain rather than vanishing, and water lying
## in a hollow of matter lifted out of the terrain goes with the rock (lift_water_with(),
## WaterPocket). total_water_volume() counts all of it, and stays the same through everything but
## the reset. What asks where the water is (the camera: water_level_near()) asks both the water
## lying on the terrain and the water held in rocks (`water_pockets`).

signal reset_performed
## Something happened that effects or sound may want to show, e.g. &"impact" or
## &"rock_extracted". Game logic never depends on it; it is purely for presentation.
signal effect_requested(kind: StringName, at: Vector3, details: Dictionary)

## Maximum number of objects of each kind alive at once (browser performance budget).
## Beyond it, the oldest one lying still settles into the ground (terrain matter) or crumbles
## away; one being held is never taken. (Bodies of water in the air are limited by their parcels
## instead: Liquids.MAX_TOTAL_PARCELS.)
const OBJECT_LIMITS: Dictionary[StringName, int] = {
	&"rock": 20,
	&"fragment": 30,
}
## A rock must have lain still this long (s) to settle into the ground.
const SETTLE_REST_TIME := 0.5
## At most one rock settles into the ground per physics frame (each rebuilds a piece of the
## terrain): past a limit by up to this many, the others wait their turn.
const SETTLE_SLACK := 10

@onready var arena: Arena = $Arena
@onready var characters: Node3D = $Characters
## Everything created during play (rocks, walls, pillars, fragments) lives here, so a reset can
## remove all of it at once.
@onready var spawned: Node3D = $Spawned
@onready var player: GameCharacter = $Characters/Player

## The ground, cliffs and features: matter that can be dug, pulled out and broken.
var terrain: VoxelTerrain:
	get:
		return arena.terrain if arena != null else null
## The water lying on the terrain: ponds, pools, puddles.
var water: WaterField:
	get:
		return arena.water if arena != null else null
## Breaks and dents matter under blows: rocks knocking together or into the ground, blasts.
var breakage: Breakage
## Drops of water in the air (spray, and the lone small parcels loose water breaks into).
var drops: WaterDrops
## Loose bodies of water in the air (LiquidBody): poured, splashed, shed.
var liquids: Liquids
## The water held in rocks' hollows (each WaterPocket adds itself while it is in the world).
var water_pockets: Array[WaterPocket] = []

var _objects_by_kind: Dictionary[StringName, Array] = {}
## Kinds over their limit waiting for the next frame to retire more, and the last physics frame
## a rock settled into the ground.
var _over_limit: Dictionary[StringName, bool] = {}
var _settle_frame := -1


func _ready() -> void:
	breakage = Breakage.new()
	breakage.name = "Breakage"
	add_child(breakage)
	drops = WaterDrops.new()
	add_child(drops)
	liquids = Liquids.new()
	add_child(liquids)
	breakage.setup(self)
	for child in characters.get_children():
		var character := child as GameCharacter
		if character != null:
			character.world = self
	if terrain != null:
		terrain.piece_detached.connect(_on_terrain_piece_detached)
		terrain.crumbled.connect(_on_terrain_crumbled)
	if water != null:
		water.splashed.connect(_on_water_splashed)


func _physics_process(_delta: float) -> void:
	if not _over_limit.is_empty():
		for kind in _over_limit.keys():
			_over_limit.erase(kind)
			_enforce_limit(kind)


## The World a node belongs to (searching up the tree), or null.
static func of(node: Node) -> World:
	var current := node
	while current != null:
		var found := current as World
		if found != null:
			return found
		current = current.get_parent()
	return null


## Adds an object created during play. reset_arena() removes it. When `kind` has a limit in
## OBJECT_LIMITS, the oldest objects of that kind are retired to stay within it.
func spawn(node: Node3D, kind: StringName = &"") -> void:
	spawned.add_child(node)
	if kind == &"":
		return
	if not _objects_by_kind.has(kind):
		_objects_by_kind[kind] = []
	var list: Array = _objects_by_kind[kind]
	list.append(node)
	_enforce_limit(kind)


## Sends a presentation event (see effect_requested).
func emit_effect(kind: StringName, at: Vector3, details: Dictionary = {}) -> void:
	effect_requested.emit(kind, at, details)


## Removes everything created during play, restores the terrain and puts every character back
## at its spawn point.
func reset_arena() -> void:
	# Characters first, so abilities let go of their objects before those are removed.
	for child in characters.get_children():
		var character := child as GameCharacter
		if character != null:
			character.reset_to_spawn()
	# The water held in rocks is put back where it was with the rest of the water.
	for child in spawned.get_children():
		var rock := child as Rock
		if rock != null and rock.water_pocket != null:
			rock.water_pocket.discard()
	arena.reset()
	drops.clear()
	liquids.clear()
	for child in spawned.get_children():
		spawned.remove_child(child)
		child.queue_free()
	_objects_by_kind.clear()
	_over_limit.clear()
	reset_performed.emit()


func get_spawned_count() -> int:
	return spawned.get_child_count()


## All the water in the arena (m³): what lies on the terrain, the bodies of water and the drops in
## the air, and what rocks hold in their hollows. It only changes when water is added from outside
## the arena (nothing does, yet).
func total_water_volume() -> float:
	var total := water.total_volume() if water != null else 0.0
	if drops != null:
		total += drops.total_volume()
	if liquids != null:
		total += liquids.total_volume()
	for child in spawned.get_children():
		if child.is_queued_for_deletion():
			continue
		var rock := child as Rock
		if rock != null:
			total += rock.get_held_water()
	return total


## Height (m) of the surface of the water near `at` (within about `radius` m): the water lying on
## the terrain's, or the water held in a rock's hollow there, whichever is higher; -INF where there
## is none.
func water_level_near(at: Vector3, radius: float) -> float:
	var level := water.level_near(at, radius) if water != null else -INF
	for pocket in water_pockets:
		level = maxf(level, pocket.surface_at(at))
	return level


## A rock just made of matter taken out of the terrain (cut free, pulled out, broken off), placed
## where that matter was: the water lying in a hollow of it (a stone tank's water) goes with it.
## Call right after spawning it.
func lift_water_with(rock: Rock) -> void:
	if water == null or rock == null or rock.piece == null:
		return
	var lying := water.volume_resting_on(rock.piece.grid)
	if lying < WaterPocket.EMPTY:
		return
	var pocket := WaterPocket.attach(rock)
	if pocket == null:
		return # No hollow: the water stays, and falls where the matter was.
	pocket.fill(water.take_resting_on(rock.piece.grid, pocket.room_for(lying)))


## Number of live objects of a kind (as counted for OBJECT_LIMITS).
func count_objects(kind: StringName) -> int:
	_prune(kind)
	return _objects_by_kind.get(kind, []).size()


## Puts a rock made of terrain matter back into the ground where it lies, if it lies on the
## ground and no character is in the way. Returns false (changing nothing) otherwise.
func settle_rock(rock: Rock) -> bool:
	if terrain == null or not rock.can_settle():
		return false
	var reach := rock.get_radius() + 0.3
	var space := AABB(rock.global_position - Vector3.ONE * reach, Vector3.ONE * reach * 2.0)
	for child in characters.get_children():
		var character := child as GameCharacter
		if character != null and space.intersects(AABB(character.global_position + Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 2.2, 1.0))):
			return false # Never bury a character.
	if not terrain.deposit(rock.piece, rock.global_transform):
		return false
	if rock.water_pocket != null:
		rock.water_pocket.pour_into_ground() # Its water stays in the hollow it leaves in the ground.
	_settle_frame = Engine.get_physics_frames()
	emit_effect(&"rock_settled", rock.global_position, {"radius": rock.get_radius()})
	rock.queue_free()
	return true


func _enforce_limit(kind: StringName) -> void:
	var limit: int = OBJECT_LIMITS.get(kind, -1)
	if limit < 0:
		return
	_prune(kind)
	var list: Array = _objects_by_kind[kind]
	while list.size() > limit:
		var index := _pick_to_retire(list)
		if index < 0:
			return # Everything is being held.
		var candidate: Node = list[index]
		if _would_settle(candidate) and _settle_frame == Engine.get_physics_frames() and list.size() <= limit + SETTLE_SLACK:
			_over_limit[kind] = true # One rock has settled this frame already: the next one waits.
			return
		list.remove_at(index)
		_retire(candidate)


## The object to retire first: the oldest rock lying still that can settle into the ground,
## or else the oldest object nobody holds. -1 if every object is held.
func _pick_to_retire(list: Array) -> int:
	var fallback := -1
	for i in list.size():
		var object := list[i] as PhysicalObject
		if object == null:
			return i
		if object.holder != null or object.is_emerging():
			continue
		if fallback < 0:
			fallback = i
		var rock := object as Rock
		if rock != null and rock.can_settle() and rock.get_rest_time() >= SETTLE_REST_TIME:
			return i
	return fallback


func _would_settle(node: Node) -> bool:
	var rock := node as Rock
	return rock != null and rock.can_settle() and rock.get_rest_time() >= SETTLE_REST_TIME


func _retire(node: Node) -> void:
	var rock := node as Rock
	if rock != null and rock.get_rest_time() >= SETTLE_REST_TIME and settle_rock(rock):
		return
	var object := node as PhysicalObject
	if object != null:
		object.dissolve()
	else:
		node.queue_free()


func _prune(kind: StringName) -> void:
	if not _objects_by_kind.has(kind):
		return
	var list: Array = _objects_by_kind[kind]
	for i in range(list.size() - 1, -1, -1):
		var node: Variant = list[i] # Untyped: the object may already be freed.
		if not is_instance_valid(node) or (node as Node).is_queued_for_deletion():
			list.remove_at(i)
		else:
			var object := node as PhysicalObject
			if object != null and object.is_dissolving():
				list.remove_at(i)


## Matter of the terrain lost its support: it becomes a rock where it was, and falls.
func _on_terrain_piece_detached(piece: TerrainPiece) -> void:
	var rock := Rock.new()
	rock.build_from_piece(piece)
	rock.position = piece.center
	spawn(rock, rock.kind)
	rock.reset_physics_interpolation()
	lift_water_with(rock)
	emit_effect(&"terrain_broke_off", piece.center, {"radius": rock.get_radius(), "mass": piece.mass})


func _on_terrain_crumbled(at: Vector3, volume: float) -> void:
	emit_effect(&"terrain_crumbled", at, {"radius": clampf(pow(volume, 1.0 / 3.0), 0.2, 0.6)})


func _on_water_splashed(at: Vector3, details: Dictionary) -> void:
	emit_effect(&"water_splash", at, details)
