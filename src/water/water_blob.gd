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
## It behaves like a liquid, not a ball: it never spins as a whole, and its shape follows what it
## feels (drawn by water_blob.gdshader):
## - It sways: the pull it feels (gravity, less its own acceleration) draws it out along that pull,
##   and a spring brings it back, overshooting, so it wobbles longer and flatter in turn, slower
##   the bigger it is. Falling freely it feels nothing and rounds up. Held by magic it feels a
##   share of that pull (HELD_FEEL): it sags a little, and stretches when swung or stopped hard.
## - Shaken (the pull it feels changing suddenly), it ripples harder for a moment (agitation).
## - Flying fast, it draws out a tail behind it and sheds drops from it (WaterDrops). Stretched
##   too far, it throws drops off its ends. Held up, it drips now and then from its lowest point.
## The drops carry their water away from it, and give it back if they land on it.
##
## Water magic makes one by taking water out of the field (WaterField.take()), then:
##   var blob := WaterBlob.create(taken)
##   world.spawn(blob, blob.kind)
##   blob.global_position = where_it_was_taken

## Smallest blob drawn and collided (m³ of water); a smaller one still carries what it has.
const MIN_VOLUME := 0.004
## Where it lands, its water is spread over this many times its radius.
const SPLASH_SPREAD := 2.5

## Swaying: how much longer it grows per m/s² of pull it feels, and at most; the share of the pull
## it feels while magic holds it; how quickly the swaying dies away (share of critical damping);
## how quickly the axis it sways along turns to a new pull (1/s); the most pull it is taken to
## feel (m/s²).
const COMPLIANCE := 0.014
const MAX_STRETCH := 0.45
const HELD_FEEL := 0.35
const WOBBLE_DAMPING := 0.15
const AXIS_TURN := 6.0
const MAX_FELT := 60.0
## Agitation gained per m/s² the pull changes in a frame, and how long it lasts (s).
const AGITATION_PER_CHANGE := 0.02
const AGITATION_TIME := 0.6
## The tail: from TRAIL_START (m/s) it grows, MAX_TRAIL radii long at TRAIL_FULL (m/s); how quickly
## it follows the speed (1/s).
const TRAIL_START := 3.0
const TRAIL_FULL := 15.0
const MAX_TRAIL := 1.0
const TRAIL_RESPONSE := 8.0
## Drops shed: per second, SHED_PER_SPEED per m/s it flies faster than SHED_SPEED (free only), and
## SHED_PER_STRETCH per unit it is stretched beyond SHED_STRETCH. Drops are SHED_SIZE times its
## radius (within DROP_RADII, m). It keeps at least MIN_SHED_VOLUME (m³).
const SHED_SPEED := 7.0
const SHED_PER_SPEED := 1.5
const SHED_STRETCH := 0.2
const SHED_PER_STRETCH := 80.0
const SHED_SIZE := 0.09
const DROP_RADII := Vector2(0.012, 0.035)
const MIN_SHED_VOLUME := 0.003
## Held up, it drips about DRIP_RATE drops a second (more when shaken), DRIP_RADII (m) across.
const DRIP_RATE := 1.2
const DRIP_RADII := Vector2(0.010, 0.017)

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

## Its shape: how much longer it is along `_axis` (negative: flatter) and how fast that changes,
## its tail (radii) and which way it points, and how stirred up it is (0 to 1).
var _stretch := 0.0
var _stretch_rate := 0.0
var _axis := Vector3.UP
var _trail := 0.0
var _trail_direction := Vector3.UP
var _agitation := 0.0
## The pull it felt last frame (m/s²), and its velocity then.
var _felt := Vector3.ZERO
var _last_velocity := Vector3.ZERO
var _measured := false
## Drops due to be shed and dripped (one leaves at each whole one).
var _shed_due := 0.0
var _drip_due := 0.0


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
	# Water doesn't turn as a whole: its shape follows its motion instead.
	lock_rotation = true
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
	# Drawn out (a tail, a stretch), it reaches past its sphere.
	_mesh_instance.custom_aabb = AABB(Vector3.ONE * -3.0, Vector3.ONE * 6.0)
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


## How much longer it is than round along the way it sways (negative: flatter).
func get_stretch() -> float:
	return _stretch


## Its tail, in radii (0: none).
func get_trail() -> float:
	return _trail


## Drawn as part of a stream (WaterStream) instead of on its own.
func set_streamed(streamed: bool) -> void:
	_mesh_instance.visible = not streamed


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
	if is_emerging():
		return
	_update_shape(delta)
	if holder != null:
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


#region Shape and drops

## Follows what it feels: sways, trails, ripples, and sheds drops.
func _update_shape(delta: float) -> void:
	if delta <= 0.0:
		return
	var velocity := linear_velocity
	if not _measured:
		# Its acceleration is known from the next frame.
		_measured = true
		_last_velocity = velocity
		return
	var acceleration := (velocity - _last_velocity) / delta
	_last_velocity = velocity
	# What the water feels: gravity, less its acceleration (nothing while it falls freely).
	var felt := (Vector3.DOWN * get_free_gravity() - acceleration) * (HELD_FEEL if holder != null else 1.0)
	felt = felt.limit_length(MAX_FELT)
	_agitation = minf(_agitation * exp(-delta / AGITATION_TIME) + (felt - _felt).length() * AGITATION_PER_CHANGE, 1.0)
	_felt = felt
	var strength := felt.length()
	if strength > 0.5:
		var toward := felt / strength
		if toward.dot(_axis) < 0.0:
			toward = -toward # Drawn out along an axis, either way is the same.
		_axis = _axis.slerp(toward, 1.0 - exp(-AXIS_TURN * delta)).normalized()
	# A spring: drawn out along the pull, and back, overshooting. Big masses sway more slowly.
	var omega := TAU * clampf(2.0 * sqrt(0.3 / _radius), 1.2, 4.0)
	var target := minf(strength * COMPLIANCE, MAX_STRETCH)
	_stretch_rate += (omega * omega * (target - _stretch) - 2.0 * WOBBLE_DAMPING * omega * _stretch_rate) * delta
	var stretched := _stretch + _stretch_rate * delta
	_stretch = clampf(stretched, -MAX_STRETCH * 0.8, MAX_STRETCH)
	if _stretch != stretched:
		_stretch_rate = 0.0 # As far as it goes: it doesn't keep pushing past it.
	var speed := velocity.length()
	if speed > 0.1:
		_trail_direction = -velocity / speed
	_trail = lerpf(_trail, MAX_TRAIL * smoothstep(TRAIL_START, TRAIL_FULL, speed), 1.0 - exp(-TRAIL_RESPONSE * delta))
	var to_mesh := _mesh_instance.global_basis.orthonormalized().transposed()
	var axis := (to_mesh * _axis).normalized()
	var back := (to_mesh * _trail_direction).normalized()
	_mesh_instance.set_instance_shader_parameter(&"squash", Vector4(axis.x, axis.y, axis.z, _stretch))
	_mesh_instance.set_instance_shader_parameter(&"trail", Vector4(back.x, back.y, back.z, _trail))
	_mesh_instance.set_instance_shader_parameter(&"agitation", _agitation)
	_shed(delta, speed)


## Sheds drops: from its tail flying fast, from its ends stretched too far, and drips held up.
func _shed(delta: float, speed: float) -> void:
	var drops := _world.drops if _world != null else null
	if drops == null or volume < MIN_SHED_VOLUME:
		return
	var from_speed := maxf(speed - SHED_SPEED, 0.0) * SHED_PER_SPEED if holder == null else 0.0
	var from_stretch := maxf(absf(_stretch) - SHED_STRETCH, 0.0) * SHED_PER_STRETCH
	var rate := from_speed + from_stretch
	_shed_due += rate * delta * randf_range(0.5, 1.5)
	var shed := 0
	while _shed_due >= 1.0 and shed < 3:
		_shed_due -= 1.0
		shed += 1
		var size := clampf(_radius * SHED_SIZE, DROP_RADII.x, DROP_RADII.y) * randf_range(0.7, 1.2)
		if randf() * rate < from_speed:
			# Off its tail, a little slower than it: left behind.
			var side := _random_across(_trail_direction)
			var at := global_position + _trail_direction * _radius * (0.8 + _trail * 0.8) + side * _radius * randf_range(0.0, 0.5)
			_emit_drop(drops, at, linear_velocity * randf_range(0.82, 0.95) + side * randf_range(0.3, 1.5), size)
		else:
			# Off one of its ends, thrown outwards.
			var tip := _axis if randf() < 0.5 else -_axis
			var at := global_position + tip * _radius * (1.0 + maxf(_stretch, 0.0))
			_emit_drop(drops, at, linear_velocity + tip * randf_range(1.0, 2.5) + _random_across(tip) * randf_range(0.0, 0.6), size)
	_shed_due = minf(_shed_due, 1.0)
	if holder == null:
		return
	_drip_due += DRIP_RATE * (1.0 + _agitation * 4.0) * delta * randf_range(0.0, 2.0)
	if _drip_due >= 1.0:
		_drip_due -= 1.0
		var down := _felt.normalized() if _felt.length() > 0.5 else Vector3.DOWN
		var at := global_position + down * _radius * (1.0 + maxf(_stretch, 0.0)) * 0.95
		_emit_drop(drops, at, linear_velocity + down * 0.3, randf_range(DRIP_RADII.x, DRIP_RADII.y))


func _emit_drop(drops: WaterDrops, at: Vector3, velocity: Vector3, drop_radius: float) -> void:
	var drop_volume := 4.0 / 3.0 * PI * drop_radius * drop_radius * drop_radius
	if volume - drop_volume < MIN_SHED_VOLUME:
		return
	if drops.emit(at, velocity, drop_volume, self):
		set_volume(volume - drop_volume)


## A random direction across `axis` (unit length).
static func _random_across(axis: Vector3) -> Vector3:
	var a := axis.normalized() if axis.length_squared() > 1e-6 else Vector3.UP
	var b := a.cross(Vector3.RIGHT if absf(a.x) < 0.9 else Vector3.FORWARD).normalized()
	return b.rotated(a, randf() * TAU)

#endregion


static func _sphere_mesh() -> SphereMesh:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 1.0
		_sphere.height = 2.0
		_sphere.radial_segments = 24
		_sphere.rings = 12
	return _sphere
