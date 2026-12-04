class_name Vfx
extends Node3D
## Lightweight placeholder effects: a dry blast of dust and chips when a chunk is torn out or a
## rock is cut free, dust trickling from the cut while it is being cut (or from under a heavy rock
## being lifted), a burst when matter breaks off, dust and chips on impacts (bigger for harder
## hits; a ring of dust where a heavy rock knocks the ground), splashes of water (rocks and characters falling in or bursting out, masses of water
## landing, fine spray where a mass of water hits a wall or the ground), the dust of a character's moves (a dash, a jump in the air, a hard
## landing, the ring thrown out by a slam), drops of water landing, rock breaking (a burst of chips and dust, more
## dust and fewer chips for soil; a ring of dust along the ground for a big shatter), dents and
## craters (dust and chips thrown out of them) and floating texts (damage numbers, a dodge).
## Under water there is no dust.
## It only listens to the World's presentation events and to characters being damaged:
## removing this node changes nothing in the game.

## Effects beyond this many are skipped (performance budget for the browser).
const MAX_LIVE_EFFECTS := 40
const DUST_COLOR := Color(0.88, 0.8, 0.68, 0.9)
const SPRAY_COLOR := Color(0.86, 0.93, 0.97, 0.85)
## Fine mist off water slapping a surface: faint, so the water itself still shows through it.
const MIST_COLOR := Color(0.86, 0.93, 0.97, 0.5)

var _world: World
## Dust trickling while someone strains at a rock, by who strains (an instance id).
var _trickles: Dictionary[int, CPUParticles3D] = {}
var _dust_mesh: QuadMesh
var _chip_mesh: BoxMesh
var _grow_curve: Curve
var _shrink_curve: Curve
var _fade_gradient: Gradient


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_build_resources()


func setup(world: World) -> void:
	_world = world
	world.effect_requested.connect(_on_effect)
	world.reset_performed.connect(_clear)
	for child in world.characters.get_children():
		var character := child as GameCharacter
		if character != null:
			character.damaged.connect(_on_character_damaged.bind(character))


func _on_effect(kind: StringName, at: Vector3, details: Dictionary) -> void:
	if kind == &"water_splash":
		_splash(at, details)
		return
	if kind == &"water_splat":
		_splat(at, details)
		return
	if kind == &"water_drop":
		_drop_splash(at, details)
		return
	if kind == &"water_clash":
		_clash(at, details)
		return
	if _is_underwater(at):
		return # No dust in the water: the water's own splashes and waves show it.
	if kind == &"impact" and details.get("material", &"") == Surface.WATER:
		return # A mass of water hitting something: it splashes (water_splash).
	match kind:
		&"rock_extracted":
			_extraction_blast(at, details.get("normal", Vector3.UP), details.get("radius", 0.4), details.get("mass", 50.0))
		&"rock_severed":
			_extraction_blast(at, Vector3.UP, details.get("radius", 0.8), details.get("mass", 500.0))
			var footprint: Vector2 = details.get("footprint", Vector2.ONE)
			for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
				_dust_burst(at + Vector3(corner.x * footprint.x, 0.0, corner.y * footprint.y) * 0.45, 6, 0.5 + footprint.length() * 0.15, 2.5, 1.0)
		&"strain_started", &"strain_changed":
			_trickle(details.get("source", 0), details.get("cut", at), details.get("footprint", Vector2.ONE * 0.8), details.get("mass", 500.0))
		&"strain_ended":
			_stop_trickle(details.get("source", 0))
		&"impact" when details.has("ground"):
			_knock(at, details)
		&"impact":
			var momentum: float = details.get("momentum", 0.0)
			var strength := clampf(momentum / 1500.0, 0.0, 1.0)
			_dust_burst(at, int(4 + strength * 18.0), 0.35 + strength * 0.9, 1.5 + strength * 4.0, 0.9)
			if momentum > 300.0:
				_chips(at, int(3 + strength * 10.0), 3.0 + strength * 4.0)
		&"rock_broke":
			_break_burst(at, details)
		&"rock_dented", &"ground_dented":
			_dent_burst(at, details, kind == &"ground_dented")
		&"terrain_broke_off":
			var radius: float = details.get("radius", 0.5)
			_dust_burst(at, int(10 + radius * 14.0), 0.7 + radius * 0.8, 2.0, 1.4)
			_chips(at, int(5 + radius * 8.0), 3.5)
		&"terrain_crumbled", &"rock_settled":
			var radius: float = details.get("radius", 0.4)
			_dust_burst(at, int(6 + radius * 10.0), 0.4 + radius, 1.2, 1.0)
		&"rock_thrown", &"rock_grabbed", &"rock_dropped", &"object_dissolved":
			_dust_burst(at, 5, 0.4, 1.2, 0.6)
		&"dash":
			# Dust kicked up behind a dash from the ground; a thin puff in the air.
			var back: Vector3 = -(details.get("direction", Vector3.FORWARD) as Vector3)
			if details.get("airborne", false):
				_puff(at + Vector3.UP * 0.9, back, 5, 0.3, 3.0, 0.3)
			else:
				_puff(at, (back + Vector3.UP * 0.5).normalized(), 9, 0.5, 5.0, 0.45)
		&"air_jump":
			_puff(at, Vector3.DOWN, 7, 0.35, 2.5, 0.35)
		&"mantle":
			_dust_burst(at, 4, 0.3, 1.0, 0.4)
		&"hard_landing":
			var weight := clampf(float(details.get("speed", 15.0)) / 40.0, 0.2, 1.0)
			_skirt(at, int(8 + weight * 14.0), 0.4 + weight * 0.5, 3.0 + weight * 4.0, 0.7)
		&"slam_landed":
			var power: float = details.get("power", 0.3)
			_skirt(at, int(18 + power * 30.0), 0.7 + power * 0.9, 7.0 + power * 9.0, 0.9 + power * 0.4)
			_dust_burst(at, int(8 + power * 12.0), 0.6 + power * 0.6, 2.0 + power * 3.0, 1.1)
			_chips(at, int(8 + power * 22.0), 5.0 + power * 6.0)
		&"dodged":
			_float_text(details.get("at", at + Vector3.UP * 1.2), "Dodge", Color(0.65, 0.9, 1.0), 40)
		&"pinned":
			_float_text(at + Vector3.UP * 1.4, "Pinned", Color(1.0, 0.75, 0.35), 40)
		&"character_crushed":
			# Burst out from under the weight, along the ground.
			_skirt(at, 22, 0.8, 6.0, 1.0)
			_dust_burst(at + Vector3.UP * 0.3, 14, 0.9, 3.0, 1.2)
			_chips(at + Vector3.UP * 0.2, 16, 5.0)
			_float_text(at + Vector3.UP * 1.4, "Crushed", Color(1.0, 0.3, 0.2), 64)


## A rock knocking the ground or another rock (see Rock). On the ground: dust thrown up where it
## hit, a ring of dust running out along the ground for a heavy knock, and chips for a hard one.
## Rocks meeting in the air: a few chips and a wisp of stone dust.
func _knock(at: Vector3, details: Dictionary) -> void:
	var strength: float = details.get("strength", 0.0)
	var speed: float = details.get("speed", 0.0)
	if details.get("ground", false):
		if strength > 0.2 or speed > 4.0:
			_dust_burst(at, int(4 + strength * 16.0), 0.3 + strength * 1.1, 1.2 + strength * 3.0, 0.9 + strength * 0.6)
		if strength > 0.45:
			_skirt(at, int(10 + strength * 24.0), 0.5 + strength * 1.1, 3.0 + strength * 7.0, 0.8 + strength * 0.5)
	elif speed > 3.0:
		_dust_burst(at, 3, 0.25 + strength * 0.4, 1.0, 0.5)
	if speed > 4.0 and strength > 0.25:
		_chips(at, int(2 + strength * 10.0), 2.5 + strength * 4.0)


## A rock breaking (see Breakage): chips flying out every way and a burst of dust; soil throws up
## more dust and fewer chips. Heavier rock, a shatter, more of both.
func _break_burst(at: Vector3, details: Dictionary) -> void:
	var heft := Rock.heft_of(details.get("mass", 50.0))
	var radius: float = details.get("radius", 0.4)
	var pieces: int = details.get("pieces", 2)
	var shatter: bool = details.get("mode", &"split") == &"shatter"
	var soft: bool = details.get("material", TerrainMaterials.STONE) == TerrainMaterials.SOIL
	_dust_burst(at, int((12 if soft else 6) + pieces * 2 + heft * 16.0), 0.4 + radius * (1.1 if soft else 0.7), 2.5 + heft * 3.0 + (1.5 if shatter else 0.0), 1.0 + heft * 0.6)
	_chips(at, int((5 if soft else 12) + pieces * (1 if soft else 3) + heft * 18.0), 4.5 + heft * 4.0 + (2.0 if shatter else 0.0), Vector3.UP, 180.0)
	if shatter and details.get("ground", false) and heft > 0.25:
		_skirt(at, int(10 + heft * 20.0), 0.5 + heft, 3.0 + heft * 5.0, 0.8 + heft * 0.4)


## A dent in a rock or a crater in the ground: dust and chips thrown out of it, more for a wider
## one; a crater in soil throws up more dust, and a big one a ring of it along the ground.
func _dent_burst(at: Vector3, details: Dictionary, ground: bool) -> void:
	var radius: float = details.get("radius", 0.3)
	var depth: float = details.get("depth", 0.05)
	var normal: Vector3 = details.get("normal", Vector3.UP)
	var soft: bool = details.get("material", TerrainMaterials.STONE) == TerrainMaterials.SOIL
	var size := clampf(radius * (depth / 0.15 + 0.5), 0.1, 1.5)
	_puff(at, normal, int((8 if soft else 4) + size * 14.0), 0.3 + size * 0.6, 2.0 + size * 3.0, 0.7 + size * 0.4)
	_chips(at, int((3 if soft else 6) + size * 10.0), 3.0 + size * 3.0, normal)
	if ground and radius > 0.6:
		_skirt(at, int(8 + radius * 8.0), 0.4 + radius * 0.4, 2.5 + radius * 2.0, 0.8)


## A mass of water hitting a surface (a wall, the ground, a rock: see Liquids.splash()), facing
## `normal`: fine spray thrown off it in a cone. (The water itself, and the drops of its spray,
## are simulated: this is only the finest spray, too small to simulate.)
## Bigger for more water hitting harder.
func _splat(at: Vector3, details: Dictionary) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS - 2:
		return
	var normal: Vector3 = details.get("normal", Vector3.UP)
	var strength := clampf(float(details.get("volume", 0.05)) * 3.0 * clampf(float(details.get("speed", 6.0)) / 8.0, 0.3, 1.2), 0.1, 1.0)
	var spray := _make_dust(at, int(8 + strength * 16.0), 0.03 + strength * 0.04, 2.5 + strength * 5.0, 0.6, normal)
	spray.color = MIST_COLOR
	spray.gravity = Vector3(0.0, -12.0, 0.0)
	spray.spread = 70.0
	spray.damping_min = 0.3
	spray.damping_max = 1.0
	spray.emission_sphere_radius = 0.15 + strength * 0.2
	spray.scale_amount_curve = _shrink_curve
	spray.global_position = at + normal * 0.08
	spray.finished.connect(spray.queue_free)
	spray.emitting = true


## Water thrown up where something hit the water or burst out of it, or where a mass of water
## landed: drops flying up and falling back, and a ring of spray. Bigger for heavier, faster
## things and for more water.
func _splash(at: Vector3, details: Dictionary) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS - 3:
		return
	var speed: float = details.get("speed", 3.0)
	var strength := clampf(float(details.get("mass", 20.0)) * speed / 1200.0, 0.0, 1.0)
	if details.get("water_landed", false):
		strength = clampf(float(details.get("volume", 0.05)) * 3.0 + 0.1, 0.1, 1.0)
	var size := clampf(float(details.get("radius", 0.3)), 0.15, 1.5)
	var rising: bool = details.get("rising", false)
	# Drops thrown up and out, falling back.
	var drops := _make_dust(at, int(16 + strength * 50.0), 0.22 + size * 0.2, 3.5 + strength * 7.0, 1.0)
	drops.color = SPRAY_COLOR
	drops.gravity = Vector3(0.0, -14.0, 0.0)
	drops.damping_min = 0.2
	drops.damping_max = 0.6
	drops.spread = 25.0 if rising else 40.0
	drops.emission_sphere_radius = size * 0.7
	drops.scale_amount_curve = _shrink_curve
	drops.global_position = at + Vector3.UP * 0.05
	drops.finished.connect(drops.queue_free)
	drops.emitting = true
	# A ring of spray running out along the surface.
	var ring := _make_dust(at, int(10 + strength * 20.0), 0.5 + size * 0.7, 2.0 + strength * 3.5, 0.8)
	ring.color = SPRAY_COLOR
	ring.gravity = Vector3(0.0, -2.0, 0.0)
	ring.spread = 88.0
	ring.emission_sphere_radius = size
	ring.global_position = at + Vector3.UP * 0.1
	ring.finished.connect(ring.queue_free)
	ring.emitting = true
	# Something heavy or fast going in throws up a column of water.
	if strength > 0.25 and not rising:
		var column := _make_dust(at, int(8 + strength * 16.0), 0.35 + size * 0.4, 5.0 + strength * 6.0, 0.9)
		column.color = SPRAY_COLOR
		column.gravity = Vector3(0.0, -12.0, 0.0)
		column.spread = 8.0
		column.emission_sphere_radius = size * 0.3
		column.initial_velocity_min = column.initial_velocity_max * 0.5
		column.global_position = at
		column.finished.connect(column.queue_free)
		column.emitting = true


## Two masses of water meeting (see Liquids.clash()), along `normal` (the line between them): a
## sheet of spray thrown out flat across that line, and a burst of fine spray up and out. Bigger
## for more water meeting faster. (The bodies of water and drops it throws up are simulated.)
func _clash(at: Vector3, details: Dictionary) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS - 3:
		return
	var axis: Vector3 = details.get("normal", Vector3.FORWARD)
	if axis.length_squared() < 1e-6:
		axis = Vector3.FORWARD
	axis = axis.normalized()
	var speed: float = details.get("speed", 4.0)
	var strength := clampf(float(details.get("volume", 0.2)) * 1.5 * clampf(speed / 8.0, 0.25, 1.5), 0.1, 1.0)
	var size := clampf(float(details.get("radius", 0.4)), 0.2, 1.5)
	# The sheet: spray flung out every way across the line they met along (a disc facing it). The
	# emitter is turned so its local Y is that line: spread all round and flattened, it throws in its
	# local XZ plane. Its particles live in its space, so its gravity is turned back to point down.
	var sheet := _make_dust(at, int(20 + strength * 40.0), 0.08 + strength * 0.1, 3.0 + strength * 6.0 + speed * 0.3, 0.8)
	var across := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	sheet.basis = Basis(across, axis, across.cross(axis))
	sheet.direction = Vector3.BACK
	sheet.spread = 180.0
	sheet.flatness = 1.0
	sheet.gravity = sheet.basis.transposed() * Vector3(0.0, -10.0, 0.0)
	sheet.color = SPRAY_COLOR
	sheet.damping_min = 0.4
	sheet.damping_max = 1.2
	sheet.emission_sphere_radius = size * 0.4
	sheet.scale_amount_curve = _shrink_curve
	sheet.global_position = at
	sheet.finished.connect(sheet.queue_free)
	sheet.emitting = true
	# Fine spray thrown up where they met.
	var mist := _make_dust(at, int(10 + strength * 24.0), 0.04 + strength * 0.05, 2.0 + strength * 4.0, 0.7)
	mist.color = MIST_COLOR
	mist.gravity = Vector3(0.0, -8.0, 0.0)
	mist.spread = 50.0
	mist.damping_min = 0.6
	mist.damping_max = 1.4
	mist.emission_sphere_radius = size * 0.5
	mist.scale_amount_curve = _shrink_curve
	mist.global_position = at + Vector3.UP * 0.1
	mist.finished.connect(mist.queue_free)
	mist.emitting = true


## A drop of water landing (WaterDrops): a few tiny droplets thrown up.
func _drop_splash(at: Vector3, details: Dictionary) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS - 10:
		return
	var speed: float = details.get("speed", 3.0)
	var droplets := _make_dust(at, 4, 0.05, 0.8 + minf(speed, 10.0) * 0.15, 0.35)
	droplets.color = SPRAY_COLOR
	droplets.gravity = Vector3(0.0, -12.0, 0.0)
	droplets.damping_min = 0.0
	droplets.damping_max = 0.2
	droplets.spread = 35.0
	droplets.emission_sphere_radius = 0.02
	droplets.scale_amount_curve = _shrink_curve
	droplets.global_position = at + Vector3.UP * 0.02
	droplets.finished.connect(droplets.queue_free)
	droplets.emitting = true


func _is_underwater(at: Vector3) -> bool:
	var water := _world.water if _world != null else null
	return water != null and water.level_at(at) > at.y + 0.05


func _on_character_damaged(hit: Hit, _character: GameCharacter) -> void:
	if hit.damage < 0.5:
		return
	var color := Color(1.0, 0.9, 0.4).lerp(Color(1.0, 0.3, 0.2), clampf(hit.damage / 40.0, 0.0, 1.0))
	_float_text(hit.position, str(roundi(hit.damage)), color, int(clampf(36.0 + hit.damage * 1.2, 36.0, 96.0)))


## A short text that rises from `at` and fades: damage numbers, a dodge.
func _float_text(at: Vector3, text: String, color: Color, font_size: int) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS:
		return
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = font_size
	label.outline_size = 12
	label.pixel_size = 0.006
	label.modulate = color
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.8)
	add_child(label)
	label.global_position = at + Vector3(randf_range(-0.2, 0.2), 0.4, randf_range(-0.2, 0.2))
	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "global_position", label.global_position + Vector3.UP * 1.1, 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(label, "modulate:a", 0.0, 0.45).set_delay(0.45)
	tween.chain().tween_callback(label.queue_free)


## A chunk torn out of `at` on a surface facing `normal`: a dry, sudden blast rather than a
## cloud. Dust shoots out of the hole and stops short (heavy damping, short life), a skirt of it
## is thrown out along the surface, and chips fly. Heavier chunks throw more, further.
func _extraction_blast(at: Vector3, normal: Vector3, radius: float, mass: float) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS - 3:
		return
	var heft := Rock.heft_of(mass)
	var puff := _make_dust(at, int(10 + radius * 16.0), 0.45 + radius * 0.8, 8.0 + heft * 6.0, 0.5 + heft * 0.4, normal)
	puff.spread = 30.0
	puff.damping_min = 12.0
	puff.damping_max = 18.0
	puff.finished.connect(puff.queue_free)
	puff.emitting = true
	var skirt := _make_dust(at, int(8 + radius * 14.0), 0.4 + radius * 0.7, 5.0 + heft * 4.0, 0.6 + heft * 0.5, normal)
	skirt.spread = 88.0
	skirt.initial_velocity_min = skirt.initial_velocity_max * 0.6
	skirt.emission_sphere_radius = radius
	skirt.damping_min = 9.0
	skirt.damping_max = 13.0
	skirt.finished.connect(skirt.queue_free)
	skirt.emitting = true
	_chips(at, int(8 + radius * 14.0 + heft * 20.0), 8.0 + heft * 4.0, normal)


## Dust trickling out along a cut `footprint` (m, across x and z) wide while a rock strains
## against the ground, for as long as it lasts (until _stop_trickle()). More for heavier rock.
func _trickle(source: int, at: Vector3, footprint: Vector2, mass: float) -> void:
	var dust: CPUParticles3D = _trickles.get(source)
	if dust == null or not is_instance_valid(dust):
		if get_child_count() >= MAX_LIVE_EFFECTS:
			return
		var heft := Rock.heft_of(mass)
		dust = _make_dust(at, int(10 + heft * 30.0), 0.3 + heft * 0.5, 1.2, 0.9)
		dust.one_shot = false
		dust.explosiveness = 0.0
		dust.spread = 60.0
		dust.gravity = Vector3(0.0, -0.6, 0.0)
		dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_trickles[source] = dust
	dust.emission_box_extents = Vector3(footprint.x * 0.5, 0.05, footprint.y * 0.5)
	dust.global_position = at + Vector3.UP * 0.1
	dust.emitting = true


func _stop_trickle(source: int) -> void:
	var dust: CPUParticles3D = _trickles.get(source)
	_trickles.erase(source)
	if dust == null or not is_instance_valid(dust):
		return
	dust.emitting = false
	get_tree().create_timer(dust.lifetime + 0.1).timeout.connect(dust.queue_free)


func _dust_burst(at: Vector3, amount: int, size: float, speed: float, lifetime: float) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS:
		return
	var dust := _make_dust(at, amount, size, speed, lifetime)
	dust.finished.connect(dust.queue_free)
	dust.emitting = true


## A short puff of dust thrown along `direction` (a dash, a jump in the air).
func _puff(at: Vector3, direction: Vector3, amount: int, size: float, speed: float, lifetime: float) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS:
		return
	var dust := _make_dust(at, amount, size, speed, lifetime, direction)
	dust.spread = 28.0
	dust.damping_min = 6.0
	dust.damping_max = 10.0
	dust.global_position = at + Vector3.UP * 0.1
	dust.finished.connect(dust.queue_free)
	dust.emitting = true


## A ring of dust thrown out along the ground from `at` (a hard landing, a slam).
func _skirt(at: Vector3, amount: int, size: float, speed: float, lifetime: float) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS:
		return
	var dust := _make_dust(at, amount, size, speed, lifetime)
	dust.spread = 88.0
	dust.initial_velocity_min = speed * 0.6
	dust.emission_sphere_radius = 0.5
	dust.damping_min = 5.0
	dust.damping_max = 8.0
	dust.finished.connect(dust.queue_free)
	dust.emitting = true


func _make_dust(at: Vector3, amount: int, size: float, speed: float, lifetime: float, normal := Vector3.UP) -> CPUParticles3D:
	var dust := CPUParticles3D.new()
	# Particles live in the emitter's space: in world space they would all be emitted at the
	# world's origin (where the training dummy stands) instead of where the effect happens.
	dust.local_coords = true
	dust.mesh = _dust_mesh
	dust.amount = maxi(amount, 1)
	dust.lifetime = lifetime
	dust.one_shot = true
	dust.explosiveness = 1.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = size * 0.4
	dust.direction = normal
	dust.spread = 80.0
	dust.initial_velocity_min = speed * 0.3
	dust.initial_velocity_max = speed
	dust.gravity = Vector3(0.0, -1.5, 0.0)
	dust.damping_min = 2.0
	dust.damping_max = 4.0
	dust.scale_amount_min = size * 0.6
	dust.scale_amount_max = size
	dust.scale_amount_curve = _grow_curve
	dust.color = DUST_COLOR
	dust.color_ramp = _fade_gradient
	add_child(dust)
	# A little off the surface, so the puff isn't half hidden inside it.
	dust.global_position = at + normal * (0.15 + size * 0.3)
	return dust


func _chips(at: Vector3, amount: int, speed: float, normal := Vector3.UP, spread := 55.0) -> void:
	if get_child_count() >= MAX_LIVE_EFFECTS:
		return
	var chips := CPUParticles3D.new()
	chips.local_coords = true # See _make_dust().
	chips.mesh = _chip_mesh
	chips.material_override = GameMaterials.rock()
	chips.amount = maxi(amount, 1)
	chips.lifetime = 0.7
	chips.one_shot = true
	chips.explosiveness = 1.0
	chips.direction = normal
	chips.spread = spread
	chips.initial_velocity_min = speed * 0.5
	chips.initial_velocity_max = speed
	chips.gravity = Vector3(0.0, -16.0, 0.0)
	chips.scale_amount_min = 0.6
	chips.scale_amount_max = 1.4
	chips.scale_amount_curve = _shrink_curve
	add_child(chips)
	chips.global_position = at + normal * 0.15
	chips.finished.connect(chips.queue_free)
	chips.emitting = true


func _clear() -> void:
	_trickles.clear()
	for child in get_children():
		child.queue_free()


func _build_resources() -> void:
	var soft_dot := GradientTexture2D.new()
	soft_dot.width = 64
	soft_dot.height = 64
	soft_dot.fill = GradientTexture2D.FILL_RADIAL
	soft_dot.fill_from = Vector2(0.5, 0.5)
	soft_dot.fill_to = Vector2(1.0, 0.5)
	var dot_gradient := Gradient.new()
	dot_gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	dot_gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	soft_dot.gradient = dot_gradient

	var dust_material := StandardMaterial3D.new()
	dust_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dust_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dust_material.vertex_color_use_as_albedo = true
	dust_material.albedo_texture = soft_dot
	_dust_mesh = QuadMesh.new()
	_dust_mesh.material = dust_material

	_chip_mesh = BoxMesh.new()
	_chip_mesh.size = Vector3(0.09, 0.07, 0.08)

	_grow_curve = Curve.new()
	_grow_curve.add_point(Vector2(0.0, 0.4))
	_grow_curve.add_point(Vector2(1.0, 1.0))
	_shrink_curve = Curve.new()
	_shrink_curve.add_point(Vector2(0.0, 1.0))
	_shrink_curve.add_point(Vector2(0.7, 0.9))
	_shrink_curve.add_point(Vector2(1.0, 0.0))
	_fade_gradient = Gradient.new()
	_fade_gradient.set_color(0, Color(1.0, 1.0, 1.0, 0.9))
	_fade_gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
