class_name Rock
extends PhysicalObject
## A rock. Most rocks are matter taken from the terrain, pulled out by earth magic or broken off
## when nothing held them up any more. They keep the exact shape, material and mass of what was
## taken (a TerrainPiece) and can settle back into the ground for good. Others are procedural
## stones. Any ability that moves earth can grab a rock, and it hurts what it hits according to
## its momentum.
##
## Rocks are heavy, and they show it when they knock into things (an &"impact" event with
## "ground": true or false). A rock landing on the ground, or striking a rock that lies on it (or
## on a pile of rocks that does), knocks the ground: the earth shakes a little and thuds, more for
## heavier and faster rocks. Two rocks meeting in the air (held or flying) only clack.

## Masses (kg) at the two ends of the range earth magic works with: a small chunk, and about the
## heaviest piece of the arena it can lift whole (the platform).
const LIGHT_MASS := 20.0
const HEAVY_MASS := 25000.0
## Knocks: the closing speed (m/s) below which a rock touching something makes no knock, the
## least time (s) between two of its knocks, and how long (s) after it last touched the ground
## it still counts as lying on it.
const MIN_KNOCK_SPEED := 1.6
const KNOCK_COOLDOWN := 0.15
const GROUND_MEMORY := 0.2
## Momentum (kg·m/s) of the lightest knock (a small chunk dropped) and the hardest (the heaviest
## rock thrown down): knock strength goes from 0 to 1 between them, with the logarithm.
const SOFT_KNOCK := 30.0
const HARD_KNOCK := 250000.0
## What counts as the ground for a knock: the terrain and structures.
const GROUND_LAYERS := PhysicsLayers.WORLD | PhysicsLayers.STRUCTURES

## Average size (m) of its bounding box.
var size := 1.0
## The matter it is made of, when it comes from the terrain (null for procedural stones).
var piece: TerrainPiece

var _mesh_instance: MeshInstance3D
var _collision: CollisionShape3D
## What it touched in the last physics step (instance ids): only a new contact is a knock.
var _touching: Dictionary[int, bool] = {}
## Seconds since it last touched the ground (directly or through a rock lying on it).
var _off_ground_time := INF
var _knock_cooldown := 0.0
## The strongest knock of the last step, sent on the next frame (empty when none).
var _pending_knock: Dictionary = {}


func _init() -> void:
	super()
	kind = &"rock"
	material_kind = Surface.EARTH
	# Some chunks of earth (lumps, pieces that broke off) have a rounded underside: damp their
	# spin so they settle instead of rocking for seconds after landing.
	angular_damp = 1.8
	# Rocks are part of the battlefield: they never vanish on their own. When there are too
	# many, World puts the oldest resting one back into the ground.
	rest_lifetime = INF


## Builds the rock from matter taken out of the terrain. Placed at piece.center with no
## rotation, it sits exactly where that matter was. Call before adding it to the tree.
func build_from_piece(source: TerrainPiece) -> void:
	piece = source
	_add_visual(source.mesh, GameMaterials.terrain())
	var shape := ConvexPolygonShape3D.new()
	shape.points = source.hull
	_add_collision(shape)
	mass = maxf(source.mass, 0.5)
	size = (source.dimensions.x + source.dimensions.y + source.dimensions.z) / 3.0


## Builds a procedural stone of the given dimensions (m) and mass (kg, or the engine default).
## Call before adding it to the tree.
func build(dimensions: Vector3, seed_value: int, rock_mass: float = -1.0) -> void:
	var mesh := RockMesh.build(dimensions, seed_value, 0.13)
	_add_visual(mesh, GameMaterials.rock())
	_add_collision(mesh.create_convex_shape(true, false))
	size = (dimensions.x + dimensions.y + dimensions.z) / 3.0
	if rock_mass > 0.0:
		mass = rock_mass


func get_radius() -> float:
	return size * 0.5


func get_volume() -> float:
	return piece.volume if piece != null else super()


## How heavy rock of `mass` kg is on the scale earth magic works with, from 0 (a small chunk) to
## 1 (the heaviest piece it can lift), growing with the logarithm of the mass. Sounds, shakes and
## dust scale with it, so a tonne sounds clearly heavier than 100 kg, and 20 t heavier still.
static func heft_of(mass: float) -> float:
	return clampf(log(maxf(mass, LIGHT_MASS) / LIGHT_MASS) / log(HEAVY_MASS / LIGHT_MASS), 0.0, 1.0)


## True if it lies on the ground (or on rocks that do) and nobody holds it: something knocking
## into it knocks the ground.
func is_on_ground() -> bool:
	return holder == null and _off_ground_time < GROUND_MEMORY


## How hard a knock of `momentum` (kg·m/s) is, from 0 (a small chunk dropped) to 1.
static func knock_strength(momentum: float) -> float:
	return clampf(log(maxf(momentum, SOFT_KNOCK) / SOFT_KNOCK) / log(HARD_KNOCK / SOFT_KNOCK), 0.0, 1.0)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	super(state)
	_off_ground_time += state.step
	_knock_cooldown -= state.step
	var touching: Dictionary[int, bool] = {}
	for i in state.get_contact_count():
		var id := state.get_contact_collider_id(i)
		var other := instance_from_id(id) as CollisionObject3D
		if other == null:
			continue
		var other_rock := other as Rock
		var ground := other_rock == null and other.collision_layer & GROUND_LAYERS != 0
		if ground or (other_rock != null and other_rock.is_on_ground()):
			_off_ground_time = 0.0
		if touching.has(id):
			continue
		touching[id] = true
		if _touching.has(id) or _knock_cooldown > 0.0 or (other_rock == null and not ground):
			continue # Still touching, too soon, or not something a rock knocks (characters take hits).
		if other_rock != null and not _strikes(other_rock, state.get_contact_local_normal(i)):
			continue # Both rocks of a pair may see the contact: the striking one sends the knock.
		_consider_knock(state, i, other_rock, ground)
	_touching = touching


func _physics_process(delta: float) -> void:
	super(delta)
	if not _pending_knock.is_empty() and _world != null and not is_dissolving():
		var at: Vector3 = _pending_knock["at"]
		_pending_knock.erase("at")
		_world.emit_effect(&"impact", at, _pending_knock)
	_pending_knock = {}


## True if, of this rock and `other` meeting along `normal`, this one is the one striking: it was
## moving faster along the normal (a rock lying still, maybe asleep, never is), or as fast and it
## was made first. Both rocks of a pair agree on it.
func _strikes(other: Rock, normal: Vector3) -> bool:
	var own := absf(get_recent_velocity_along(normal).dot(normal))
	var theirs := absf(other.get_recent_velocity_along(normal).dot(normal))
	if absf(own - theirs) > 0.05:
		return own > theirs
	return get_instance_id() < other.get_instance_id()


## A new contact `index` with the ground or another rock: if they closed fast enough, it is a
## knock, as hard as the momentum they exchanged.
func _consider_knock(state: PhysicsDirectBodyState3D, index: int, other_rock: Rock, ground: bool) -> void:
	if is_dissolving() or is_emerging():
		return
	var normal := state.get_contact_local_normal(index)
	if normal.length_squared() < 0.5:
		return
	var closing := get_recent_velocity_along(normal)
	var reduced_mass := mass
	if other_rock != null:
		closing -= other_rock.get_recent_velocity_along(normal)
		reduced_mass = mass * other_rock.mass / (mass + other_rock.mass)
	var speed := absf(closing.dot(normal))
	if speed < MIN_KNOCK_SPEED:
		return
	var momentum := reduced_mass * speed
	if not _pending_knock.is_empty() and _pending_knock["momentum"] >= momentum:
		return
	_knock_cooldown = KNOCK_COOLDOWN
	var on_ground := ground or is_on_ground() or (other_rock != null and other_rock.is_on_ground())
	_pending_knock = {
		"at": state.get_contact_local_position(index),
		"momentum": momentum,
		"strength": knock_strength(momentum),
		"speed": speed,
		"mass": reduced_mass,
		"radius": get_radius(),
		"material": material_kind,
		"ground": on_ground,
		"stone": other_rock != null,
	}


## Box around the rock in the world, as it is turned now.
func get_world_bounds() -> AABB:
	if _mesh_instance == null or _mesh_instance.mesh == null:
		return AABB(global_position - Vector3.ONE * get_radius(), Vector3.ONE * size)
	return global_transform * _mesh_instance.mesh.get_aabb()


## True if it is terrain matter lying free, which could settle back into the ground.
func can_settle() -> bool:
	return piece != null and holder == null and not is_emerging() and not is_dissolving()


func _add_visual(mesh: Mesh, material: Material) -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = mesh
	_mesh_instance.material_override = material
	add_child(_mesh_instance)
	visual_root = _mesh_instance


func _add_collision(shape: Shape3D) -> void:
	_collision = CollisionShape3D.new()
	_collision.shape = shape
	add_child(_collision)
