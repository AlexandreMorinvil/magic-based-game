class_name LiquidShell
extends Node3D
## PROTOTYPE (branch prototype/mesh-water). A big body of water in the air (from a few m³ up to a
## whole pond) as one closed surface: the points of a mesh (an icosahedron divided SUBDIVISIONS
## times) that move, rather than a cloud of parcels (LiquidBody). Its cost grows with its points,
## not with its water, and each point's neighbours come from the mesh (no search for pairs).
##
## Drawn smoother than its points: the shader bends each triangle of points into a curved patch
## through them and their normals, cut into DRAW_SEGMENTS² small triangles (liquid_mesh.gdshader).
## After each physics step the points go to the shader as a float texture; nothing is rebuilt.
##
## Each physics step (position-based):
## - Surface tension: each point is pulled towards the middle of its neighbours (the mesh's
##   Laplacian, which is the surface's curvature): bumps flatten, the whole rounds up, and it wobbles
##   (WOBBLE_PERIOD). Its velocity is evened out with its neighbours' (viscosity).
## - Held, the bender's control field (see the form_* variables) moves its middle to the form and
##   pulls each point to its place on the form: a ball, or a wall facing away from the bender. Free,
##   gravity.
## - Volume: the points are moved along the surface's normals so the volume enclosed is exactly the
##   water it carries. Water is never made or lost.
## - Contact: points are kept off the terrain's matter. Free, the water touching a floor (or the water
##   lying on the terrain) leaves it there: drained into the water lying on the terrain
##   (WaterField.add()), or into a wave (feed_wave), at DRAIN_SPEED or as fast as it arrives. Arriving
##   fast, it throws spray (WaterDrops) and a crown of small bodies of water (LiquidBody), and makes a
##   splash. What is left below HANDOFF_VOLUME becomes parcels (or lands, if touching).
##
## Not in the prototype: hitting characters and rocks (it goes through them), tearing apart (a mesh
## can't split: only its crown and spray leave it), a ring form (the mesh would need a hole).

enum Form { BALL, WALL }

## The mesh: an icosahedron divided this many times (2: 162 points, 320 triangles; 3, 642 points,
## cost four times as much).
const SUBDIVISIONS := 2
## Drawn, each triangle of points is cut into this many along each edge (4: 16 small triangles).
const DRAW_SEGMENTS := 4
## Surface tension: the period (s) of the slowest wobble of a ball of it 1 m in radius (longer the
## bigger: with the square root of its radius). The pull is capped at MAX_TENSION (1/s²), past
## which the step would not be stable. Held, the bender holds its shape: tension is HELD_TENSION of
## it.
const WOBBLE_PERIOD := 0.9
const MAX_TENSION := 2500.0
const HELD_TENSION := 0.12
## Turns the wobble's rate into the pull on a point, for a mesh whose edges are REFERENCE_EDGE long
## on a ball 1 m in radius (an icosahedron divided 3 times): (radius / edge)² × about 4/6.
const TENSION_FACTOR := 34.7
## Share of the difference between a point's velocity and its neighbours' evened out per second, on
## a mesh whose edges are REFERENCE_EDGE long.
const VISCOSITY := 8.0
## Tension and viscosity act through each point's neighbours, so on a mesh with longer edges the
## same water needs them weaker, by (REFERENCE_EDGE / edge)² (edges on a ball 1 m in radius).
const REFERENCE_EDGE := 0.1507
## Distance (m) the points are kept off the terrain's matter; how quickly (1/s) the terrain slows
## water sliding along it.
const CONTACT := 0.08
const SURFACE_DRAG := 3.0
## A point touching the terrain keeps the terrain's normal it found while it stays within this
## distance (m) of where it found it (finding it takes three more samples of the terrain, and a
## shell lying on the ground has most of its points touching it).
const NORMAL_REUSE := 0.1
## Free water touching a floor (FLOOR_NORMAL) or water leaves through it at this speed (m/s), or as
## fast as it arrives, whichever is faster: into a wave at WAVE_DRAIN_SPEED.
const FLOOR_NORMAL := 0.6
const DRAIN_SPEED := 5.0
const WAVE_DRAIN_SPEED := 14.0
## How quickly (1/s) the water lying on the terrain slows the points that go into it.
const WATER_DRAG := 5.0
## Below this much water (m³) it is a body of parcels (LiquidBody) instead.
const HANDOFF_VOLUME := 0.35
## The wall: its width, height and thickness in proportion, and how square its edges are (1: an
## ellipsoid, towards 0: a box).
const WALL_PROPORTIONS := Vector3(5.5, 2.6, 0.8)
const WALL_SQUARENESS := 0.45
## Held, the bender's control keeps the water stirring: each point's place on the form moves in and
## out by up to AGITATION of its size (the cube root of its volume), in slow lumps (AGITATION_RATE,
## 1/s): it lives, rather than standing still as glass.
const AGITATION := 0.07
const AGITATION_RATE := 1.2
## Thrown, its front leaves faster than its back by up to this share of the throw's speed.
const THROW_SPREAD := 0.1
## Hitting a floor at SPRAY_SPEED (m/s) or faster, points throw drops (at most SPRAY_PER_STEP a step,
## SPRAY_VOLUME m³ each). Its first hit at CROWN_SPEED or faster throws up to CROWN_BODIES bodies of
## CROWN_VOLUME m³ each from the edge of where it touches, in the first CROWN_TIME (s).
const SPRAY_SPEED := 4.0
const SPRAY_PER_STEP := 10
const SPRAY_VOLUME := 0.004
const CROWN_SPEED := 5.0
const CROWN_BODIES := 10
const CROWN_VOLUME := 0.08
const CROWN_TIME := 0.4

## The mesh shared by every shell: rest directions (unit), triangles (counter-clockwise seen from
## outside: they enclose a positive volume), the same drawn the way round Godot draws front faces,
## and each point's neighbours (_nb[_nb_start[i]] to _nb[_nb_start[i + 1] - 1]).
static var _rest := PackedVector3Array()
static var _tris := PackedInt32Array()
static var _draw_tris := PackedInt32Array()
static var _nb_start := PackedInt32Array()
static var _nb := PackedInt32Array()
## Each form's points for 1 m³ of water, and its half size then.
static var _unit_forms: Dictionary[int, PackedVector3Array] = {}
static var _unit_half: Dictionary[int, Vector3] = {}
## (REFERENCE_EDGE / this mesh's mean edge)²: scales tension and viscosity to the mesh.
static var _mesh_scale := 1.0
## The mesh every shell is drawn with (see _build_draw_mesh()).
static var _draw_mesh: ArrayMesh

## The character holding it, or null when it is free.
var holder: GameCharacter = null
## Free, the water it leaves where it lands goes into this wave instead of the ground's water.
var feed_wave: WaterWave = null
## The control field while held: the form, where its middle should be and how fast that moves, which
## way it faces (its z axis away from the bender), the most acceleration it gives a point beyond
## holding it up (m/s²), how strongly its middle is brought there (1/s²), how quickly its velocity
## comes to the form's (1/s), and how strongly each point is pulled to its place on the form (1/s²).
var form := Form.BALL
var form_center := Vector3.ZERO
var form_velocity := Vector3.ZERO
var form_basis := Basis.IDENTITY
var grip := 40.0
var stiffness := 18.0
var damping := 5.0
var shaping := 60.0

## Time (ms) its last physics step took, and its last redraw.
var last_step_ms := 0.0
var last_draw_ms := 0.0

var _volume := 0.0
var _pos := PackedVector3Array()
var _prev := PackedVector3Array()
var _vel := PackedVector3Array()
var _next := PackedVector3Array()
## Each point's outward normal, scaled: 6 times the gradient of the volume (its length is 6 times
## the area around the point).
var _grad := PackedVector3Array()
## How far (m) each point can still move before it could touch the terrain's matter.
var _clear := PackedFloat32Array()
## What each point touches: 0 nothing, 1 a wall, 2 a floor, 3 the water lying on the terrain.
var _touch := PackedByteArray()
var _normal := PackedVector3Array()
## Where each point was when it found the terrain's normal it has (_normal).
var _normal_at := PackedVector3Array()
var _center := Vector3.ZERO
var _velocity := Vector3.ZERO
var _low := Vector3.ZERO
var _high := Vector3.ZERO
## Time (s) since it first touched a floor (INF before), how fast that was, and the crown bodies
## thrown so far.
var _landed_time := INF
var _landing_speed := 0.0
var _crowns := 0
var _discarded := false
var _time := 0.0
var _liquids: Liquids
var _view: MeshInstance3D
var _material: ShaderMaterial
## Its points for the shader, a row each (one point per texel): where they were the step before,
## where they are, their normals (_grad).
var _points_image: Image
var _points_texture: ImageTexture
## A physics step moved it since its points were last uploaded.
var _dirty := true


func _init() -> void:
	name = "LiquidShell"
	_build_topology()
	_build_draw_mesh()
	_view = MeshInstance3D.new()
	_view.top_level = true
	_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_view.mesh = _draw_mesh
	_material = GameMaterials.liquid_mesh()
	_view.material_override = _material
	add_child(_view)


func _enter_tree() -> void:
	_liquids = get_parent() as Liquids


## A shell of `water_volume` m³ of water (already taken from somewhere), a ball round `center`.
## Add it with Liquids.add_big().
static func create(water_volume: float, center: Vector3, velocity := Vector3.ZERO) -> LiquidShell:
	var shell := LiquidShell.new()
	shell._volume = maxf(water_volume, 0.0)
	var radius := LiquidBody.radius_of(shell._volume)
	var n := _rest.size()
	for i in n:
		var at := center + _rest[i] * radius
		shell._pos.append(at)
		shell._prev.append(at)
		shell._vel.append(velocity)
	shell._next.resize(n)
	shell._grad = _rest.duplicate() # (Outwards, until its first step works them out.)
	shell._clear.resize(n)
	shell._touch.resize(n)
	shell._normal.resize(n)
	shell._normal_at.resize(n)
	shell._points_image = Image.create_from_data(n, 3, false, Image.FORMAT_RGBF, shell._points_bytes())
	shell._points_texture = ImageTexture.create_from_image(shell._points_image)
	shell._material.set_shader_parameter(&"shell_points", shell._points_texture)
	shell._center = center
	shell._velocity = velocity
	shell._low = center - Vector3.ONE * radius
	shell._high = center + Vector3.ONE * radius
	shell.form_center = center
	return shell


## Half its size (m) held in `shape` with `water_volume` m³ of water (along the form's axes: width,
## height, thickness).
static func form_half_size(shape: Form, water_volume: float) -> Vector3:
	_unit_form(shape)
	return _unit_half[shape] * pow(maxf(water_volume, 0.0), 1.0 / 3.0)

#region Reading it

func get_volume() -> float:
	return 0.0 if _discarded else _volume


func get_center() -> Vector3:
	return _center


func get_velocity() -> Vector3:
	return _velocity


func get_bounds() -> AABB:
	return AABB(_low, _high - _low)


func get_point_count() -> int:
	return _pos.size()


func is_discarded() -> bool:
	return _discarded

#endregion

#region Holding it

func grab(character: GameCharacter) -> void:
	holder = character
	form_center = _center
	form_velocity = Vector3.ZERO


## Lets go, throwing it at `launch_velocity`: its front leaves a little faster than its back.
func release(launch_velocity: Vector3) -> void:
	holder = null
	var speed := launch_velocity.length()
	if speed < 0.01:
		return
	var direction := launch_velocity / speed
	var reach := 0.05
	for i in _pos.size():
		reach = maxf(reach, absf((_pos[i] - _center).dot(direction)))
	for i in _pos.size():
		var along := (_pos[i] - _center).dot(direction) / reach
		_vel[i] = launch_velocity * (1.0 + THROW_SPREAD * along)


## Forgets its water without giving it back (the arena's reset puts all the water back), and goes.
func discard() -> void:
	_discarded = true
	holder = null
	feed_wave = null
	_volume = 0.0
	queue_free()

#endregion

#region Simulation

## One physics step (Liquids steps it).
func step(delta: float) -> void:
	var n := _pos.size()
	if n == 0 or _discarded or delta <= 0.0:
		return
	var started := Time.get_ticks_usec()
	var world := _liquids.get_world() if _liquids != null else null
	var g := LiquidBody.gravity()
	var fall := Vector3.DOWN * g
	var drag := exp(-LiquidBody.AIR_DRAG * delta)
	var held := holder != null
	var radius := LiquidBody.radius_of(_volume)
	var omega := TAU / (WOBBLE_PERIOD * sqrt(maxf(radius, 0.1)))
	var tension := minf(TENSION_FACTOR * _mesh_scale * omega * omega, MAX_TENSION) * (HELD_TENSION if held else 1.0)
	var viscosity := VISCOSITY * _mesh_scale
	var unit := PackedVector3Array()
	var size := 0.0
	var carry := Vector3.ZERO
	var top := maxf(grip - g, 0.0)
	var middle := _center
	_time += delta
	var stir := _time * AGITATION_RATE
	if held:
		unit = _unit_form(form)
		size = pow(_volume, 1.0 / 3.0)
		carry = (form_center - middle) * stiffness
	# Forces, and where each point would go.
	for i in n:
		var p := _pos[i]
		var v := _vel[i]
		var first := _nb_start[i]
		var last := _nb_start[i + 1]
		var sum := Vector3.ZERO
		var vsum := Vector3.ZERO
		for k in range(first, last):
			var j := _nb[k]
			sum += _pos[j]
			vsum += _vel[j]
		var inv := 1.0 / (last - first)
		var acc := (sum * inv - p) * tension + (vsum * inv - v) * viscosity
		if held:
			var u := _rest[i]
			var lump := (sin(u.x * 3.1 + u.y * 1.3 + stir) + sin(u.y * 3.7 - u.z * 2.2 - stir * 1.3) + sin(u.z * 4.3 + u.x * 2.9 + stir * 0.7)) * (AGITATION * size / 3.0)
			var target := middle + form_basis * (unit[i] * size + u * lump)
			acc += (carry + (target - p) * shaping + (form_velocity - v) * damping).limit_length(top)
		else:
			acc += fall
		if _touch[i] == 3:
			v *= exp(-WATER_DRAG * delta)
		v = (v + acc * delta) * drag
		_vel[i] = v
		_next[i] = p + v * delta
	_keep_volume()
	_collide(world, held, delta)
	# The velocities the moves made (contact and volume included), slowed along what it touches.
	var low := Vector3.INF
	var high := -Vector3.INF
	var center_sum := Vector3.ZERO
	var velocity_sum := Vector3.ZERO
	var keep := exp(-SURFACE_DRAG * delta)
	for i in n:
		var to := _next[i]
		var v := (to - _pos[i]) / delta
		if _touch[i] == 1 or _touch[i] == 2:
			var normal := _normal[i]
			var into := v.dot(normal)
			v = (v - normal * into) * keep + normal * maxf(into, 0.0)
		_vel[i] = v
		_prev[i] = _pos[i]
		_pos[i] = to
		low = low.min(to)
		high = high.max(to)
		center_sum += to
		velocity_sum += v
	_low = low
	_high = high
	_center = center_sum / n
	_velocity = velocity_sum / n
	if not held:
		if _landed_time < INF:
			_landed_time += delta
		if _volume < HANDOFF_VOLUME or _center.y < PhysicalObject.FALL_LIMIT:
			_hand_off(world)
	_dirty = true
	last_step_ms = (Time.get_ticks_usec() - started) / 1000.0


## Moves the points it would go to (_next) along the surface's normals so that the volume they
## enclose is the water it carries (one step of a volume constraint: exact to first order, the rest
## is made up next step). Fills _grad.
func _keep_volume() -> void:
	var n := _next.size()
	var o := Vector3.ZERO
	for p in _next:
		o += p
	o /= n
	_grad.fill(Vector3.ZERO)
	var six_volume := 0.0
	for t in range(0, _tris.size(), 3):
		var a := _tris[t]
		var b := _tris[t + 1]
		var c := _tris[t + 2]
		var pa := _next[a] - o
		var pb := _next[b] - o
		var pc := _next[c] - o
		var bc := pb.cross(pc)
		six_volume += pa.dot(bc)
		_grad[a] += bc
		_grad[b] += pc.cross(pa)
		_grad[c] += pa.cross(pb)
	var squares := 0.0
	for gradient in _grad:
		squares += gradient.length_squared()
	if squares <= 1e-12:
		return
	# ΔV = Σ (grad/6)·Δp: Δp = λ grad/6 with λ = (V - V_now) / Σ |grad/6|².
	var scale := (_volume - six_volume / 6.0) * 6.0 / squares
	for i in n:
		_next[i] += _grad[i] * scale


## Keeps the points off the terrain's matter; free, drains the water touching a floor or water.
func _collide(world: World, held: bool, delta: float) -> void:
	var grid: VoxelGrid = world.terrain.grid if world != null and world.terrain != null else null
	var water: WaterField = world.water if world != null else null
	# The highest water under it (as LiquidBody): only points below it look for the water.
	var water_top := -INF
	if water != null and not held:
		var reach := AABB(_low, _high - _low)
		var columns := Vector2i(ceili(reach.size.x / 1.5), ceili(reach.size.z / 1.5))
		for x in columns.x + 1:
			for z in columns.y + 1:
				var at := reach.position + Vector3(reach.size.x * x / maxi(columns.x, 1), 0.0, reach.size.z * z / maxi(columns.y, 1))
				water_top = maxf(water_top, water.level_at(Vector3(at.x, _low.y, at.z)))
	var drained := 0.0
	var drained_at := Vector3.ZERO
	var drained_velocity := Vector3.ZERO
	var area_touching := 0.0
	var landing := Array()
	var fastest_in := 0.0
	for i in _next.size():
		var to := _next[i]
		var was := _touch[i]
		var kind := 0
		var normal := Vector3.ZERO
		var clear := _clear[i] - to.distance_to(_pos[i])
		if (clear <= 0.0 or was == 1 or was == 2) and grid != null:
			var density := grid.sample(to)
			if density > -CONTACT:
				if (was == 1 or was == 2) and to.distance_squared_to(_normal_at[i]) < NORMAL_REUSE * NORMAL_REUSE:
					normal = _normal[i]
				else:
					normal = LiquidBody._terrain_normal(grid, to, density)
					if normal == Vector3.ZERO:
						normal = Vector3.UP # Deep in the matter: out upwards.
					_normal_at[i] = to
				to += normal * (density + CONTACT)
				kind = 2 if normal.y >= FLOOR_NORMAL else 1
				clear = 0.0
			else:
				clear = (-density - CONTACT) * 0.8
		_clear[i] = clear
		if kind == 0 and not held and to.y < water_top and to.y < water.level_at(to):
			kind = 3
			normal = Vector3.UP
		_next[i] = to
		_touch[i] = kind
		_normal[i] = normal
		if held or kind < 2:
			continue
		var area := _grad[i].length() / 6.0
		var speed_in := maxf(-_vel[i].dot(normal), 0.0)
		var rate := area * maxf(speed_in, WAVE_DRAIN_SPEED if feed_wave != null else DRAIN_SPEED) * delta
		drained += rate
		drained_at += to * rate
		drained_velocity += _vel[i] * rate
		area_touching += area
		if was < 2:
			fastest_in = maxf(fastest_in, speed_in)
			if speed_in >= SPRAY_SPEED:
				landing.append(i)
	if drained <= 0.0:
		return
	var at := drained_at / drained
	var velocity := drained_velocity / drained
	drained = minf(drained, _volume)
	if _landed_time == INF:
		_landed_time = 0.0
		_landing_speed = fastest_in
		if _liquids != null:
			_liquids.splash(at, Vector3.UP, minf(_volume, 2.0), maxf(fastest_in, velocity.length()), water_top > at.y - 0.3)
	_volume -= drained
	_give(world, at, drained, sqrt(area_touching / PI) + 0.4, velocity)
	_spray(world, landing)
	_throw_crown(at)


## Gives `amount` m³ of its water to where it landed: the wave it feeds. Landing, it starts one of its
## own (not driven: the water just runs on and spreads, far faster than the water lying on the
## terrain could take it), which lies down into the water on the terrain later.
func _give(world: World, at: Vector3, amount: float, spread: float, velocity: Vector3) -> void:
	if amount <= 0.0:
		return
	if (feed_wave == null or not is_instance_valid(feed_wave) or feed_wave.is_discarded()) and world != null and world.water != null and _liquids != null:
		var flat := Vector3(velocity.x, 0.0, velocity.z)
		if flat.length_squared() < 0.25:
			flat = Vector3(_velocity.x, 0.0, _velocity.z)
		feed_wave = WaterWave.create(world.water, at, flat, 0.5, false)
		_liquids.add_big(feed_wave)
	if feed_wave != null and is_instance_valid(feed_wave) and not feed_wave.is_discarded():
		feed_wave.add_water(at, amount, spread, velocity)
	elif world != null and world.water != null:
		world.water.add(at, amount, spread, velocity)


## Points that hit the floor fast throw drops off it.
func _spray(world: World, landing: Array) -> void:
	var drops: WaterDrops = world.drops if world != null else null
	if drops == null or landing.is_empty():
		return
	for d in mini(landing.size(), SPRAY_PER_STEP):
		if _volume < HANDOFF_VOLUME + SPRAY_VOLUME:
			return
		var i: int = landing[randi() % landing.size()]
		var normal := _normal[i]
		var v := _vel[i]
		var into := -v.dot(normal)
		var along := v + normal * into
		var side := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
		var velocity := along * 0.7 + normal * into * randf_range(0.25, 0.6) + side * into * 0.25
		if drops.emit(_next[i] + normal * 0.15, velocity, SPRAY_VOLUME):
			_volume -= SPRAY_VOLUME


## A hard landing throws a crown: small bodies of water from the edge of where it touches, out and
## up.
func _throw_crown(landed_at: Vector3) -> void:
	if _liquids == null or _landing_speed < CROWN_SPEED or _landed_time > CROWN_TIME or _crowns >= CROWN_BODIES:
		return
	var due := ceili(CROWN_BODIES * clampf(_landed_time / CROWN_TIME + 0.2, 0.0, 1.0))
	var tries := 0
	while _crowns < due and tries < 40:
		tries += 1
		var i := randi() % _pos.size()
		if _touch[i] < 2 or _volume < HANDOFF_VOLUME + CROWN_VOLUME or not _liquids.has_room_for_body():
			continue
		# On the edge: a neighbour not touching.
		var edge := false
		for k in range(_nb_start[i], _nb_start[i + 1]):
			if _touch[_nb[k]] < 2:
				edge = true
				break
		if not edge:
			continue
		var out := _next[i] - landed_at
		out.y = 0.0
		out = out.normalized() if out.length_squared() > 1e-4 else Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
		var speed := minf(_landing_speed, 14.0)
		var velocity := out * speed * randf_range(0.35, 0.6) + Vector3.UP * speed * randf_range(0.35, 0.65) + _velocity * 0.3
		_liquids.spawn(CROWN_VOLUME, _next[i] + out * 0.3 + Vector3.UP * 0.35, velocity)
		_volume -= CROWN_VOLUME
		_crowns += 1


## Too little water left for a shell: it lands where it touches, or becomes parcels.
func _hand_off(world: World) -> void:
	var touching := 0
	for kind in _touch:
		if kind >= 2:
			touching += 1
	if _volume > 0.0:
		if touching > 0 or _center.y < PhysicalObject.FALL_LIMIT:
			_give(world, Vector3(_center.x, _low.y, _center.z), _volume, LiquidBody.radius_of(_volume) * 2.0, _velocity)
		elif _liquids != null:
			_liquids.spawn(_volume, _center, _velocity)
	_volume = 0.0
	_discarded = true
	queue_free()

#endregion

#region Drawing

func _process(_delta: float) -> void:
	var n := _pos.size()
	if n == 0 or _discarded:
		_view.visible = false
		return
	_view.visible = true
	var started := Time.get_ticks_usec()
	# Its points go to the shader once per physics step (it blends between the last two).
	if _dirty:
		_dirty = false
		_points_image.set_data(n, 3, false, Image.FORMAT_RGBF, _points_bytes())
		_points_texture.update(_points_image)
	var fraction := Engine.get_physics_interpolation_fraction()
	_material.set_shader_parameter(&"shell_blend", fraction)
	var grow := Vector3.ONE * 0.5
	_view.custom_aabb = AABB(_low - grow, _high - _low + grow * 2.0)
	# The ellipsoid the shader looks through: the form's held, the box round it free.
	var axes: Basis
	if holder != null:
		var half := form_half_size(form, _volume)
		axes = Basis(form_basis.x * half.x, form_basis.y * half.y, form_basis.z * half.z)
	else:
		var half := ((_high - _low) * 0.5).max(Vector3.ONE * 0.05)
		axes = Basis.from_scale(half)
	_material.set_shader_parameter(&"body_center", _center.lerp(_center + _velocity * get_physics_process_delta_time(), fraction))
	_material.set_shader_parameter(&"body_axes_inverse", axes.inverse())
	last_draw_ms = (Time.get_ticks_usec() - started) / 1000.0


## Its points as the shader's texture holds them: the rows one after another, three floats a texel.
func _points_bytes() -> PackedByteArray:
	var bytes := _prev.to_byte_array()
	bytes.append_array(_pos.to_byte_array())
	bytes.append_array(_grad.to_byte_array())
	return bytes

#endregion

#region The mesh

static func _build_topology() -> void:
	if not _rest.is_empty():
		return
	var t := (1.0 + sqrt(5.0)) / 2.0
	var points: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1),
	]
	for k in points.size():
		points[k] = points[k].normalized()
	var faces := PackedInt32Array([
		0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11,
		1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9,
		4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
	])
	for s in SUBDIVISIONS:
		var middles: Dictionary[int, int] = {}
		var divided := PackedInt32Array()
		for f in range(0, faces.size(), 3):
			var a := faces[f]
			var b := faces[f + 1]
			var c := faces[f + 2]
			var ab := _middle(points, middles, a, b)
			var bc := _middle(points, middles, b, c)
			var ca := _middle(points, middles, c, a)
			divided.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		faces = divided
	_rest = PackedVector3Array(points)
	# Counter-clockwise seen from outside: a positive volume.
	if _volume_of(_rest, faces) < 0.0:
		for f in range(0, faces.size(), 3):
			var swap := faces[f + 1]
			faces[f + 1] = faces[f + 2]
			faces[f + 2] = swap
	_tris = faces
	# Godot draws front faces clockwise.
	_draw_tris = faces.duplicate()
	for f in range(0, _draw_tris.size(), 3):
		var swap := _draw_tris[f + 1]
		_draw_tris[f + 1] = _draw_tris[f + 2]
		_draw_tris[f + 2] = swap
	var neighbours: Array[Dictionary] = []
	neighbours.resize(_rest.size())
	for k in _rest.size():
		neighbours[k] = {}
	for f in range(0, faces.size(), 3):
		for e in 3:
			var a := faces[f + e]
			var b := faces[f + (e + 1) % 3]
			neighbours[a][b] = true
			neighbours[b][a] = true
	_nb_start.resize(_rest.size() + 1)
	_nb.clear()
	for k in _rest.size():
		_nb_start[k] = _nb.size()
		for j: int in neighbours[k]:
			_nb.append(j)
	_nb_start[_rest.size()] = _nb.size()
	var edges := 0
	var edge_sum := 0.0
	for k in _rest.size():
		for e in range(_nb_start[k], _nb_start[k + 1]):
			edges += 1
			edge_sum += _rest[k].distance_to(_rest[_nb[e]])
	var mean_edge := edge_sum / edges
	_mesh_scale = (REFERENCE_EDGE / mean_edge) * (REFERENCE_EDGE / mean_edge)


## The mesh shells are drawn with: each triangle of points (a, b, c) cut into DRAW_SEGMENTS² small
## triangles. A vertex holds its weights on a, b and c (VERTEX) and their indices (UV: a, b; UV2.x:
## c); the shader puts it on the curved patch through them. A vertex on an edge or a corner is
## shared by the triangles that meet there (its place depends only on the points of that edge).
static func _build_draw_mesh() -> void:
	if _draw_mesh != null:
		return
	var n := DRAW_SEGMENTS
	var weights := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	var known: Dictionary[int, int] = {}
	var grid := PackedInt32Array()
	grid.resize((n + 1) * (n + 1))
	for f in range(0, _draw_tris.size(), 3):
		var tri := PackedInt32Array([_draw_tris[f], _draw_tris[f + 1], _draw_tris[f + 2]])
		for i in n + 1:
			for j in n + 1 - i:
				var w := PackedInt32Array([n - i - j, i, j])
				# Its key: the points it lies between (in order) with their weights (16 bits each).
				var parts: Array[int] = []
				for k in 3:
					if w[k] > 0:
						parts.append(tri[k] * (n + 1) + w[k])
				parts.sort()
				var key := 0
				for part in parts:
					key = (key << 16) | part
				if not known.has(key):
					known[key] = weights.size()
					weights.append(Vector3(w[0], w[1], w[2]) / n)
					uvs.append(Vector2(tri[0], tri[1]))
					uv2s.append(Vector2(tri[2], 0.0))
				grid[i * (n + 1) + j] = known[key]
		# The small triangles, turning the same way as (a, b, c).
		for i in n:
			for j in n - i:
				indices.append_array([grid[i * (n + 1) + j], grid[(i + 1) * (n + 1) + j], grid[i * (n + 1) + j + 1]])
				if i + j <= n - 2:
					indices.append_array([grid[(i + 1) * (n + 1) + j], grid[(i + 1) * (n + 1) + j + 1], grid[i * (n + 1) + j + 1]])
	var normals := PackedVector3Array()
	normals.resize(weights.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = weights
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	_draw_mesh = ArrayMesh.new()
	_draw_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


static func _middle(points: Array[Vector3], middles: Dictionary[int, int], a: int, b: int) -> int:
	var key := mini(a, b) * 100000 + maxi(a, b)
	if middles.has(key):
		return middles[key]
	points.append(((points[a] + points[b]) * 0.5).normalized())
	middles[key] = points.size() - 1
	return points.size() - 1


static func _volume_of(points: PackedVector3Array, faces: PackedInt32Array) -> float:
	var six := 0.0
	for f in range(0, faces.size(), 3):
		six += points[faces[f]].dot(points[faces[f + 1]].cross(points[faces[f + 2]]))
	return six / 6.0


## The points of `shape` holding 1 m³ (each point at its place on the form, by its rest direction).
static func _unit_form(shape: Form) -> PackedVector3Array:
	if _unit_forms.has(shape):
		return _unit_forms[shape]
	_build_topology()
	var points := PackedVector3Array()
	for u in _rest:
		match shape:
			Form.WALL:
				# A superellipsoid: square-ish edges, by the rest direction's parts raised to a power.
				var e := WALL_SQUARENESS
				points.append(Vector3(signf(u.x) * pow(absf(u.x), e) * WALL_PROPORTIONS.x,
					signf(u.y) * pow(absf(u.y), e) * WALL_PROPORTIONS.y,
					signf(u.z) * pow(absf(u.z), e) * WALL_PROPORTIONS.z))
			_:
				points.append(u)
	var scale := pow(1.0 / _volume_of(points, _tris), 1.0 / 3.0)
	var half := Vector3.ZERO
	for k in points.size():
		points[k] *= scale
		half = half.max(points[k].abs())
	_unit_forms[shape] = points
	_unit_half[shape] = half
	return points

#endregion
