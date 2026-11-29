class_name WaterBlob
extends PhysicalObject
## A mass of water out of its pond: held together by water magic, or flying through the air. It
## carries a volume of water and weighs what that water weighs. Like any PhysicalObject it can be
## held, moved and thrown. Once it is free, as soon as it touches something (the ground, a wall, a
## character, a rock) or falls back into water, it splashes: its water goes back into the
## WaterField where it lands, making waves in a pond, a puddle on dry ground, or a trickle running
## downhill into the nearest hole. Landing in a hollow of a rock, it stays there instead, as much
## as fits (WaterPocket).
##
## Its water is never lost. World's object limit splashes the oldest blob rather than removing it
## (see dissolve()), and resetting the arena puts all the water back where it was.
##
## Water magic makes one by taking water out of the field (WaterField.take()), then:
##   var blob := WaterBlob.create(taken)
##   world.spawn(blob, blob.kind)
##   blob.global_position = where_it_was_taken

## Smallest blob drawn and collided (m³ of water); a smaller one still carries what it has.
const MIN_VOLUME := 0.004
## Where it lands, its water is spread over this many times its radius.
const SPLASH_SPREAD := 2.5

static var _sphere: SphereMesh

## Water it carries (m³).
var volume := 0.0
## The rock whose hollow it ran out of, if it did: it doesn't fall back in (running down the
## rock's side, it would seem to).
var poured_from: Rock

var _radius := 0.2
var _mesh_instance: MeshInstance3D
var _shape: SphereShape3D
var _splashed := false


## A blob carrying `water_volume` m³ of water.
static func create(water_volume: float) -> WaterBlob:
	var blob := WaterBlob.new()
	blob.set_volume(water_volume)
	return blob


func _init() -> void:
	super()
	kind = &"water"
	material_kind = Surface.WATER
	rest_lifetime = INF
	angular_damp = 3.0
	# Water hits softer than rock of the same momentum.
	damage_per_momentum = 0.012
	knockback_transfer = 0.5
	min_impact_speed = 5.0
	_shape = SphereShape3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = _shape
	add_child(collision)
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = _sphere_mesh()
	_mesh_instance.material_override = GameMaterials.water_blob()
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)
	visual_root = _mesh_instance


## Sets how much water it carries (m³): its size and weight follow.
func set_volume(water_volume: float) -> void:
	volume = maxf(water_volume, 0.0)
	_radius = pow(3.0 * maxf(volume, MIN_VOLUME) / (4.0 * PI), 1.0 / 3.0)
	mass = maxf(volume * WaterField.DENSITY, 0.1)
	_shape.radius = _radius
	_mesh_instance.scale = Vector3.ONE * _radius


func get_radius() -> float:
	return _radius


func get_volume() -> float:
	return volume


func is_splashed() -> bool:
	return _splashed


## Lets its water go where it is, back into the water lying on the terrain.
func splash() -> void:
	if _splashed:
		return
	_splashed = true
	holder = null
	if _world != null:
		if _world.water != null:
			_world.water.add(global_position, volume, maxf(_radius * SPLASH_SPREAD, 0.5))
		_world.emit_effect(&"water_splash", global_position, {"volume": volume, "speed": linear_velocity.length(), "radius": _radius, "mass": mass, "blob": true})
	volume = 0.0
	# (Called from contact signals too, when bodies can't be changed: it is simply removed.)
	queue_free()


## Water is never thrown away: when World retires a blob (too many of them), it splashes.
func dissolve() -> void:
	splash()


func is_dissolving() -> bool:
	return _splashed


func _physics_process(delta: float) -> void:
	if _splashed:
		return
	if global_position.y < FALL_LIMIT + 1.0:
		splash()
		return
	super(delta)
	if holder != null or is_emerging():
		return
	# Let go while touching something, or back in the water: it splashes.
	if get_contact_count() > 0:
		splash()
	elif _world != null and _world.water != null and _world.water.level_at(global_position) > global_position.y:
		splash()


func _on_body_entered(body: Node) -> void:
	if _splashed or is_emerging() or holder != null:
		return
	if body.has_method(&"receive_hit") and not _hit_cooldowns.has(body.get_instance_id()):
		_strike(body)
	# Falling into a hollow of a rock (a stone tank, a bowl), the water stays there, what fits.
	var rock := body as Rock
	if rock != null and rock != poured_from and volume > 0.0:
		var pocket := WaterPocket.attach(rock)
		if pocket != null:
			volume -= pocket.catch_water(global_position, volume, _radius)
	splash()


static func _sphere_mesh() -> SphereMesh:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 1.0
		_sphere.height = 2.0
		_sphere.radial_segments = 24
		_sphere.rings = 12
	return _sphere
