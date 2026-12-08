class_name LiquidShell
extends Node3D
## Water bent into the air (from a small throw up to a whole pond) as one closed surface: the points of
## a mesh (an icosahedron divided 0 to 2 times: see LEVELS) that move, rather than a cloud of parcels
## (LiquidBody, now only for loose water nobody holds). Its cost grows with its points, not with its
## water, and each point's neighbours come from the mesh (no search for pairs). Its mesh follows its
## water and whether it is held (level_for()): small free water has few points (cheap, many can fly at
## once), held water more (it is seen from close up), big water the most.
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
##   fast, it throws spray (WaterDrops) and a crown of small bodies of water (LiquidBody), as much as
##   its water allows (CROWN_SHARE, SPRAY_SHARE), and makes a splash. Little water (below
##   FIELD_LANDING_VOLUME) goes straight into the water lying on the terrain rather than through a
##   flood. Landing on a rock with a hollow, it goes into the hollow as far as it fits. Small water
##   (SPLAT_VOLUME) hitting a wall fast splats: it becomes parcels, which splat on it and run down it;
##   bigger water throws spray off it. What is left below HANDOFF_VOLUME becomes parcels (or lands,
##   if touching).
## - Held, it never loses water to being moved: moved faster than the control can follow, it only
##   lags behind its place (the bender weakens its grip). Only a hard blow sheds water: a rock
##   plunging in with more than IMPACT_SHED_ENERGY throws some of it back out, more for a harder blow.
##
## Bodies near it (each step: _find_bodies(), then _push_bodies()):
## - Rocks keep its points out, as the terrain's matter does (a ray each, for the points in a rock's
##   box), and take the momentum the points lose against them, unless flying through it
##   (ROCK_FLYING_SPEED). A free point on a rock's top drains there, as on a floor.
## - A rock or a character in its water is dragged along by it (WaterPush), and the water loses what
##   it gives. Held as a wall, it is a shield: it stops rocks going through it across its face, up to
##   a force (SHIELD_FORCE), and turns aside those coming in at an angle.
## - Its points reaching a character fast strike it as a slug (a Hit). It passes through characters
##   (a mesh can't open round them).
##
## Other water meeting it (see Liquids): what is in it is told by its shape (contains(); a wall held is
## square-edged, as it is drawn). Water coming into it (bodies of parcels, drops, a wave's water
## running into it while it is held) goes into it where it comes in (entry(), take_in()), however fast;
## another shell knocks against it along the way their surfaces face where they touch (meet()), and
## one taken into water held splats on its surface while it drains into it (push_against()).
##
## A tug of war (begin_tug(), pull()): another bender can pull water held away from its holder. Each
## step it stands between where the two want it, nearer the one winning, and the tug goes towards the
## stronger control (holder_strength against the contender's pull) at TUG_RATE; a hit to one jolts it
## against them. At 1 the contender holds it, at -1 their pull breaks; the holder letting go hands it
## to the contender.
##
## Not done: tearing apart (a mesh can't split: only its crown, spray and shed water leave it), a ring
## form (the mesh would need a hole).

enum Form { BALL, WALL }

## The finest mesh: an icosahedron divided this many times (2: 162 points, 320 triangles; 3, 642
## points, would cost four times as much). Shapes held (form_half_size()) are worked out on it.
const SUBDIVISIONS := 2
## Meshes a shell can be made of (see level_for()): the icosahedron itself (12 points), divided once
## (42), twice (162). Fewer points cost less (its cost grows with them; much of a small shell's cost is
## per shell, though) but draw a coarser shape: 12 points look lumpy held from close up.
const LEVELS := [0, 1, 2]
## Its mesh by its water (m³): FINE_VOLUME or more, 162 points; less, 42 held, and free 42 down to
## COARSE_VOLUME, 12 below.
const FINE_VOLUME := 3.0
const COARSE_VOLUME := 1.5
## Drawn, each triangle of points is cut into this many along each edge (4: 16 small triangles), for
## each of LEVELS: more on coarser meshes, whose triangles are bigger.
const DRAW_SEGMENTS := [8, 6, 4]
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
## Below this much water (m³) it is a body of parcels instead (the fewest parcels a body has).
const HANDOFF_VOLUME := 0.05
## Free, landing with less water than this (m³), it gives it straight to the water lying on the terrain
## (bigger water piles up there: it goes through a flood, see _give()).
const FIELD_LANDING_VOLUME := 2.0
## Free with at most SPLAT_VOLUME (m³), hitting a wall (a surface steeper than FLOOR_NORMAL) at
## SPLAT_SPEED (m/s) or faster into it, it becomes parcels going as it went, which splat on the wall
## and run down it (LiquidBody).
const SPLAT_VOLUME := 1.0
const SPLAT_SPEED := 3.0
## Free, it reads the water lying under it on a grid of columns this far apart (m) at most; narrower
## than that, once under its middle.
const WATER_COLUMN := 1.5
## The wall: its width, height and thickness in proportion, and how square its edges are (1: an
## ellipsoid, towards 0: a box).
const WALL_PROPORTIONS := Vector3(5.5, 2.6, 0.8)
const WALL_SQUARENESS := 0.45
## Held standing on the ground (see grounded), a wall has a foot, as water rising out of the ground
## rather than a rounded edge resting on it: it sweeps out towards its bottom (concave), up to
## WALL_FOOT_FLARE of its thickness wider at its very bottom, fading over WALL_FOOT_HEIGHT of its
## height, and narrows by WALL_TAPER of its thickness from its bottom to its top. Its ends widen by
## as much (m) as its faces. Its lower half is square-edged (its rounded edges widened out to its
## middle's width and thickness, but the bottom's by at most WALL_FOOT_SQUARING times). It is made
## thinner throughout to hold the same water.
const WALL_FOOT_FLARE := 1.5
const WALL_FOOT_HEIGHT := 0.12
const WALL_TAPER := 0.3
const WALL_FOOT_SQUARING := 1.6
## Telling where a vertical line goes through a footed wall (see _footed_chord()): the heights (in
## its shape's frame: -1 its bottom, 1 its top) looked at for a point of the line in its water, and
## the times each end is narrowed down.
const FOOT_CHORD_SAMPLES := [-0.96, -0.9, -0.8, -0.6, -0.3, 0.0, 0.4]
const FOOT_CHORD_NARROWING := 6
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
## A landing throws at most SPRAY_SHARE of its water as spray, and CROWN_SHARE of it as its crown
## (small water throws a few drops and no crown).
const SPRAY_SPEED := 4.0
const SPRAY_PER_STEP := 10
const SPRAY_VOLUME := 0.004
const SPRAY_SHARE := 0.1
const CROWN_SPEED := 5.0
const CROWN_BODIES := 10
const CROWN_VOLUME := 0.08
const CROWN_TIME := 0.4
const CROWN_SHARE := 0.2
## Its points reaching a character at WaterPush.DAMAGE_SPEED or faster strike it with the momentum of
## every point closing on it that passes within HIT_REACH (m) of its middle in the next HIT_LOOKAHEAD
## (s), each point carrying an even share of its water: the whole slug, not the first point. Once
## each HIT_COOLDOWN (s) for the same character.
const HIT_REACH := 0.9
const HIT_LOOKAHEAD := 0.12
const HIT_COOLDOWN := 0.5
## Let go of, it doesn't touch the character who held it for this long (s).
const RELEASE_CLEAR := 0.3
## A tug of war (see begin_tug()): it goes TUG_RATE a second towards the stronger of the two benders
## when one pulls with all the strength and the other with none (as hard as each other: it stays),
## and a hit to one of them moves it TUG_JOLT against them. A contender who hasn't pulled for TUG_LAPSE
## (s) has let go.
const TUG_RATE := 2.0
const TUG_JOLT := 0.35
const TUG_LAPSE := 0.2
## Meeting other water (see take_in() and meet()): water coming in gives its momentum mostly to the
## points within TAKE_IN_REACH of its radius of where it came in (a dent that wobbles out); arriving
## at SPLASH_IN_SPEED (m/s) or faster it throws spray back out (up to LiquidBody.SPRAY_SHARE of it at
## LiquidBody.SPRAY_FULL_SPEED). Two shells meeting faster than CLASH_SPEED knock together and throw
## up a crown (CROWN_PER_SPEED bodies per m/s, at most CROWN_BODIES); one merging into another drains
## into it over MERGE_TIME (s).
const TAKE_IN_REACH := 0.8
const SPLASH_IN_SPEED := 4.0
const CLASH_SPEED := 1.5
const CROWN_PER_SPEED := 0.4
const MERGE_TIME := 0.3
## Telling where a move comes into a wall's square-edged shape (see entry()): looked at in steps of
## this share of its half thickness, then narrowed down ENTRY_NARROWING times.
const SWEEP_STEP := 0.25
const ENTRY_NARROWING := 5
## Putting a point inside its water back on its surface (push_out()): along its shape's normal, in at
## most PUSH_OUT_STEPS steps of at most PUSH_OUT_REACH (m) each.
const PUSH_OUT_STEPS := 4
const PUSH_OUT_REACH := 0.5
## Its points are kept out of the rocks moving slower than this (m/s): one resting, or pressed on, or
## rolled into it. A rock flying faster goes into its water instead (the water can't run round it: its
## points would ride on its front face and be dragged out into long blades); its drag, lift and
## shield take it on (_push_bodies()).
const ROCK_FLYING_SPEED := 4.0
## What it throws out of its own water (crown bodies, drops) doesn't go back into it for this long (s).
const OUT_CLEAR := 0.3
## A rock (anything thrown) plunging into it with more than IMPACT_SHED_ENERGY (J: half its mass times
## the square of the speed it closes on the water at) sheds water where it struck: IMPACT_SHED_PER_KJ
## (m³) for each kJ over that, at most IMPACT_SHED_SHARE of its water and IMPACT_SHED_MOST (m³).
## IMPACT_DROP_SHARE of it flies as drops, the rest as up to IMPACT_SHED_BODIES small bodies (of
## CROWN_VOLUME at least), thrown back out of the face it was struck on at half the blow's speed (at
## most IMPACT_SHED_SPEED, m/s). A lighter blow only throws a little spray.
const IMPACT_SHED_ENERGY := 5000.0
const IMPACT_SHED_PER_KJ := 0.01
const IMPACT_SHED_SHARE := 0.15
const IMPACT_SHED_MOST := 3.0
const IMPACT_DROP_SHARE := 0.2
const IMPACT_SHED_BODIES := 12
const IMPACT_SHED_SPEED := 14.0
## Held as a wall, it is a shield: the bender holds its water still against a rock going through it
## with up to this force (N) at a control strength of 1 (holder_strength; times the share of the rock
## in the water), against the rock's speed across its face only. So a rock with less energy across
## it than this force times its thickness stops in it (a thrown chunk; a bigger wall stops more), a
## heavier one goes through slowed (a boulder), and one coming in at an angle keeps its speed along
## the face: it is turned aside. It only takes speed away (a wall moved over a rock lying on the
## ground doesn't shove it), and never holds a rock up: one stopped in it sinks out of it (a rock is
## denser than water; see WaterPush.lift()).
const SHIELD_FORCE := 32000.0

## A mesh shells are made of (one per level of division, see _mesh_of()): rest directions (unit),
## triangles (counter-clockwise seen from outside: they enclose a positive volume), the same drawn the
## way round Godot draws front faces, each point's neighbours (nb[nb_start[i]] to
## nb[nb_start[i + 1] - 1]), each form's points for 1 m³ of water and its half size then, a footed
## wall's points for 1 m³ (see WALL_FOOT_FLARE, _footed_wall_form()) and the share its thickness is
## made thinner by, (REFERENCE_EDGE / its mean edge)² (it scales tension and viscosity to the mesh),
## and the mesh it is drawn with (see _build_draw_mesh()).
class ShellMesh:
	var subdivisions := 0
	## Its points from coarse_count on are the middles of edges of the mesh one level coarser (whose
	## points are its first coarse_count): parents holds each one's two ends (two indices a point).
	var coarse_count := 0
	var parents := PackedInt32Array()
	var rest := PackedVector3Array()
	var tris := PackedInt32Array()
	var draw_tris := PackedInt32Array()
	var nb_start := PackedInt32Array()
	var nb := PackedInt32Array()
	var unit_forms: Dictionary[int, PackedVector3Array] = {}
	var unit_half: Dictionary[int, Vector3] = {}
	var footed_wall := PackedVector3Array()
	var foot_thin := 1.0
	var scale := 1.0
	var draw_mesh: ArrayMesh

## The meshes made so far, by their level of division.
static var _meshes: Dictionary[int, ShellMesh] = {}
## The share a footed wall's thickness is made thinner by, for telling what is in it (the finest mesh's:
## the shape it is taken to fill is the same whatever its mesh).
static var _foot_thin := 1.0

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
## Held as a wall, how much it stands on the ground (0 to 1; the bender sets it): that much of the way
## from a plain wall to a footed one (see WALL_FOOT_FLARE), drawn and as its shape.
var grounded := 0.0
## A tug of war: another bender pulling it away from its holder (begin_tug(), pull()), or null; how
## strong its holder's control is (their ability sets it each tick; 0 to about 2); and how far the
## tug has gone, from -1 (the holder kept it: the contender's pull broke) to 1 (the contender has it).
var contender: GameCharacter = null
var holder_strength := 1.0
var tug := 0.0

## Time (ms) its last physics step took, and its last redraw.
var last_step_ms := 0.0
var last_draw_ms := 0.0

## The mesh it is made of.
var _mesh: ShellMesh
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
## Its water when it first landed (m³), and the water it has sprayed since (m³).
var _landing_volume := 0.0
var _sprayed := 0.0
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
## The character who last held it, untouched for _ignore_time more seconds.
var _ignored: GameCharacter = null
var _ignore_time := 0.0
## Seconds before each character (instance id) can be struck again.
var _hit_cooldowns: Dictionary[int, float] = {}
## The bodies near it this step (_find_bodies()): rocks (with their boxes, grown by twice CONTACT,
## and the momentum its points gave each, kg·m/s) and characters.
var _rocks: Array[PhysicalObject] = []
var _rock_boxes: Array[AABB] = []
var _rock_pushes := PackedVector3Array()
## Whether each rock is flying through (ROCK_FLYING_SPEED): its points don't keep out of it.
var _rock_flying := PackedByteArray()
var _characters: Array[GameCharacter] = []
## Time (µs) keeping its points out of rocks took in this step's _collide().
var _rocks_usec := 0
## Bodies it pushed in its last step (characters, rocks), and the time (ms) finding them, keeping
## its points out of rocks and pushing them took (part of last_step_ms).
var last_bodies := 0
var last_bodies_ms := 0.0
## The velocity change (m/s) its water's push back last gave its holder (WaterPush.recoil()): in its
## last step while held, or when it was thrown.
var last_recoil := Vector3.ZERO
## The shell it is merging into (it met it: see meet()), or null; its water when that began (m³).
var merge_into: LiquidShell = null
var _merge_volume := 0.0
## The shape its water fills, as of its last step: |x|^p + |y|^p + |z|^p < 1 for the point taken into
## the frame of _inverse (see _ellipsoid_inverse()), p being _power: 2 (an ellipsoid), but a wall held
## is square-edged as it is drawn (2 / WALL_SQUARENESS), so its corners are water too.
var _inverse := Basis.IDENTITY
var _power := 2.0
## A wall held standing on the ground: how footed its shape is, as of its last step (see grounded;
## 0 otherwise). The foot changes the shape's width and thickness with height (_foot_widths()).
var _foot := 0.0
## Rocks (instance ids) in its water last step: a rock coming in fast splashes.
var _wet_rocks: Dictionary[int, bool] = {}
## The contender's pull (see pull()): where it wants the water's middle, how fast that moves, how
## strong its control is, and the time (s) since it last pulled.
var _pull_center := Vector3.ZERO
var _pull_velocity := Vector3.ZERO
var _pull_strength := 0.0
var _pull_wait := 0.0


func _init() -> void:
	name = "LiquidShell"
	_view = MeshInstance3D.new()
	_view.top_level = true
	_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material = GameMaterials.liquid_mesh()
	_view.material_override = _material
	add_child(_view)


func _enter_tree() -> void:
	_liquids = get_parent() as Liquids


## A shell of `water_volume` m³ of water (already taken from somewhere), a ball round `center`, made
## of the icosahedron divided `subdivisions` times (one of LEVELS; by default as level_for() says for
## free water). Add it with Liquids.add_big().
static func create(water_volume: float, center: Vector3, velocity := Vector3.ZERO, subdivisions := -1) -> LiquidShell:
	var shell := LiquidShell.new()
	var mesh := _mesh_of(subdivisions if subdivisions >= 0 else level_for(water_volume, false))
	shell._mesh = mesh
	shell._view.mesh = mesh.draw_mesh
	shell._volume = maxf(water_volume, 0.0)
	var radius := LiquidBody.radius_of(shell._volume)
	var rest := mesh.rest
	var n := rest.size()
	for i in n:
		var at := center + rest[i] * radius
		shell._pos.append(at)
		shell._prev.append(at)
		shell._vel.append(velocity)
	shell._next.resize(n)
	shell._grad = rest.duplicate() # (Outwards, until its first step works them out.)
	shell._clear.resize(n)
	shell._touch.resize(n)
	shell._normal.resize(n)
	shell._normal_at.resize(n)
	shell._make_points_texture()
	shell._center = center
	shell._velocity = velocity
	shell._low = center - Vector3.ONE * radius
	shell._high = center + Vector3.ONE * radius
	shell.form_center = center
	shell._inverse = shell._ellipsoid_inverse()
	return shell


## The level of mesh (see LEVELS) for `water_volume` m³ of water, `held` or free.
static func level_for(water_volume: float, held: bool) -> int:
	if water_volume >= FINE_VOLUME:
		return 2
	if held or water_volume >= COARSE_VOLUME:
		return 1
	return 0


## Half its size (m) held in `shape` with `water_volume` m³ of water (along the form's axes: width,
## height, thickness).
static func form_half_size(shape: Form, water_volume: float) -> Vector3:
	var mesh := _mesh_of(SUBDIVISIONS)
	_unit_form(mesh, shape)
	return mesh.unit_half[shape] * pow(maxf(water_volume, 0.0), 1.0 / 3.0)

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


## The level of division of its mesh (see LEVELS).
func get_subdivisions() -> int:
	return _mesh.subdivisions if _mesh != null else SUBDIVISIONS


func is_discarded() -> bool:
	return _discarded

#endregion

#region Holding it

func grab(character: GameCharacter) -> void:
	holder = character
	form_center = _center
	form_velocity = Vector3.ZERO
	merge_into = null
	feed_wave = null
	_landed_time = INF
	_set_level(level_for(_volume, true))


## Lets go, throwing it at `launch_velocity`: its front leaves a little faster than its back. The
## momentum the throw gives it pushes the one who held it back (WaterPush.recoil()). Let go in a tug
## of war, the other bender has it.
func release(launch_velocity: Vector3) -> void:
	var thrower := holder
	if holder != null:
		_ignored = holder
		_ignore_time = RELEASE_CLEAR
	holder = null
	_set_level(level_for(_volume, false))
	var speed := launch_velocity.length()
	if speed < 0.01 or _pos.is_empty():
		_hand_to_contender()
		return
	var direction := launch_velocity / speed
	var reach := 0.05
	for i in _pos.size():
		reach = maxf(reach, absf((_pos[i] - _center).dot(direction)))
	var gained := Vector3.ZERO
	for i in _pos.size():
		var along := (_pos[i] - _center).dot(direction) / reach
		var launched := launch_velocity * (1.0 + THROW_SPREAD * along)
		gained += launched - _vel[i]
		_vel[i] = launched
	if thrower != null:
		last_recoil = WaterPush.recoil(thrower, -gained * (_volume * WaterField.DENSITY / _pos.size()))
	_hand_to_contender()


## Another bender (`character`) starts pulling it away from its holder: a tug of war (see pull()).
## False if it isn't held, is held by them, or someone pulls at it already.
func begin_tug(character: GameCharacter) -> bool:
	if holder == null or character == null or holder == character or (contender != null and is_instance_valid(contender)):
		return false
	contender = character
	tug = 0.0
	_pull_center = _center
	_pull_velocity = _velocity
	_pull_strength = 0.0
	_pull_wait = 0.0
	return true


## The contender's pull this tick (their ability calls it while they pull): where they want its
## middle, how fast that moves, and how strong their control is (as holder_strength). Each step the
## water stands between where its holder and its contender want it, nearer the one winning, and the
## tug goes towards the stronger: at 1 the contender holds it, at -1 their pull breaks.
func pull(character: GameCharacter, center: Vector3, velocity: Vector3, strength: float) -> void:
	if character != contender:
		return
	_pull_center = center
	_pull_velocity = velocity
	_pull_strength = maxf(strength, 0.0)
	_pull_wait = 0.0


## Its contender (`character`) lets go: the tug of war is over, its holder keeps it.
func end_tug(character: GameCharacter) -> void:
	if character == contender:
		contender = null
		tug = 0.0


## `character` (its holder or its contender) was hit: the tug moves TUG_JOLT against them.
func jolt(character: GameCharacter) -> void:
	if contender == null:
		return
	if character == holder:
		tug += TUG_JOLT
	elif character == contender:
		tug -= TUG_JOLT


## The share (0 to 1) of the water its contender has won so far (0.5: even); 0 with no tug.
func get_tug_share() -> float:
	return clampf((1.0 + tug) * 0.5, 0.0, 1.0) if contender != null else 0.0


## One step of a tug of war: the contender gone, dead or not pulling ends it; else it goes towards
## the stronger, and the contender takes it at 1 or loses it at -1.
func _tug(delta: float) -> void:
	_pull_wait += delta
	if not is_instance_valid(contender) or contender.is_dead or _pull_wait > TUG_LAPSE:
		contender = null
		tug = 0.0
		return
	var total := holder_strength + _pull_strength
	if total > 1e-4:
		tug += TUG_RATE * (_pull_strength - holder_strength) / total * delta
	if tug >= 1.0:
		var lost := holder
		holder = null
		_hand_to_contender()
		_ignored = lost
		_ignore_time = RELEASE_CLEAR
	elif tug <= -1.0:
		contender = null
		tug = 0.0


## Its holder let go of it (or lost the tug): its contender, if any, holds it now.
func _hand_to_contender() -> void:
	var winner := contender
	contender = null
	tug = 0.0
	if winner == null or not is_instance_valid(winner) or winner.is_dead or holder != null or _discarded:
		return
	grab(winner)
	form_center = _pull_center
	form_velocity = _pull_velocity
	holder_strength = _pull_strength


## Forgets its water without giving it back (the arena's reset puts all the water back), and goes.
func discard() -> void:
	_discarded = true
	holder = null
	contender = null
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
	if merge_into != null:
		_drain_into(delta)
		if _discarded:
			return
	var started := Time.get_ticks_usec()
	var world := _liquids.get_world() if _liquids != null else null
	var g := LiquidBody.gravity()
	var fall := Vector3.DOWN * g
	var drag := exp(-LiquidBody.AIR_DRAG * delta)
	var held := holder != null
	var radius := LiquidBody.radius_of(_volume)
	var omega := TAU / (WOBBLE_PERIOD * sqrt(maxf(radius, 0.1)))
	var mesh := _mesh
	var rest := mesh.rest
	var nb_start := mesh.nb_start
	var nb := mesh.nb
	var tension := minf(TENSION_FACTOR * mesh.scale * omega * omega, MAX_TENSION) * (HELD_TENSION if held else 1.0)
	var viscosity := VISCOSITY * mesh.scale
	var unit := PackedVector3Array()
	var size := 0.0
	var carry := Vector3.ZERO
	var top := maxf(grip - g, 0.0)
	var middle := _center
	_time += delta
	var stir := _time * AGITATION_RATE
	var footing := clampf(grounded, 0.0, 1.0) if held and form == Form.WALL else 0.0
	var footed := PackedVector3Array()
	# In a tug of war it stands between where its holder and its contender want it, nearer the one
	# winning.
	var aim_center := form_center
	var aim_velocity := form_velocity
	if held and contender != null:
		_tug(delta)
		held = holder != null
		if contender != null:
			var share := get_tug_share()
			aim_center = form_center.lerp(_pull_center, share)
			aim_velocity = form_velocity.lerp(_pull_velocity, share)
		else:
			aim_center = form_center
			aim_velocity = form_velocity
	if held:
		unit = _unit_form(mesh, form)
		if footing > 0.0:
			footed = _footed_wall_form(mesh)
		size = pow(_volume, 1.0 / 3.0)
		carry = (aim_center - middle) * stiffness
	# Forces, and where each point would go.
	for i in n:
		var p := _pos[i]
		var v := _vel[i]
		var first := nb_start[i]
		var last := nb_start[i + 1]
		var sum := Vector3.ZERO
		var vsum := Vector3.ZERO
		for k in range(first, last):
			var j := nb[k]
			sum += _pos[j]
			vsum += _vel[j]
		var inv := 1.0 / (last - first)
		var acc := (sum * inv - p) * tension + (vsum * inv - v) * viscosity
		if held:
			var u := rest[i]
			var lump := (sin(u.x * 3.1 + u.y * 1.3 + stir) + sin(u.y * 3.7 - u.z * 2.2 - stir * 1.3) + sin(u.z * 4.3 + u.x * 2.9 + stir * 0.7)) * (AGITATION * size / 3.0)
			var place := unit[i] if footed.is_empty() else unit[i].lerp(footed[i], footing)
			var target := middle + form_basis * (place * size + u * lump)
			acc += (carry + (target - p) * shaping + (aim_velocity - v) * damping).limit_length(top)
		else:
			acc += fall
		if _touch[i] == 3:
			v *= exp(-WATER_DRAG * delta)
		v = (v + acc * delta) * drag
		_vel[i] = v
		_next[i] = p + v * delta
	_keep_volume()
	var bodies_started := Time.get_ticks_usec()
	_find_bodies(delta)
	var collide_started := Time.get_ticks_usec()
	_collide(world, held, delta)
	if _discarded:
		return # (It splatted on a wall: it is parcels now.)
	var rocks_ms := _rocks_usec / 1000.0
	var push_started := Time.get_ticks_usec()
	_push_bodies(delta)
	last_bodies_ms = (collide_started - bodies_started + Time.get_ticks_usec() - push_started) / 1000.0 + rocks_ms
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
	_inverse = _ellipsoid_inverse()
	_power = _shape_power()
	_foot = footing
	if not held and _landed_time == INF and merge_into == null:
		_set_level(level_for(_volume, false))
	if not held and merge_into == null:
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
	var tris := _mesh.tris
	for t in range(0, tris.size(), 3):
		var a := tris[t]
		var b := tris[t + 1]
		var c := tris[t + 2]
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
	# The highest water under it (as LiquidBody): only points below it look for the water. Under
	# small water (narrower than WATER_COLUMN), read once under its middle.
	var water_top := -INF
	if water != null and not held:
		var reach := AABB(_low, _high - _low)
		var columns := Vector2i(ceili(reach.size.x / WATER_COLUMN), ceili(reach.size.z / WATER_COLUMN))
		if columns.x <= 1 and columns.y <= 1:
			columns = Vector2i(-1, -1)
			water_top = water.level_at(Vector3(_center.x, _low.y, _center.z))
		for x in columns.x + 1:
			for z in columns.y + 1:
				var at := reach.position + Vector3(reach.size.x * x / maxi(columns.x, 1), 0.0, reach.size.z * z / maxi(columns.y, 1))
				water_top = maxf(water_top, water.level_at(Vector3(at.x, _low.y, at.z)))
	# Waves under it: its points coming down into their water touch it as the water on the terrain,
	# and what drains there goes into that wave.
	var waves: Array[WaterWave] = []
	if not held and _liquids != null:
		waves = _liquids.waves_near(AABB(_low, _high - _low).grow(0.3))
	var drained := 0.0
	var drained_at := Vector3.ZERO
	var drained_velocity := Vector3.ZERO
	var area_touching := 0.0
	var landing := Array()
	var fastest_in := 0.0
	var point_mass := _volume * WaterField.DENSITY / maxi(_next.size(), 1)
	# Water touching a rock's top this step, by the rock (index in _rocks): [water, where × water,
	# velocity × water]; small water hitting a wall fast: how fast, where and which way it faces.
	var on_rocks: Dictionary[int, Array] = {}
	var splat_speed := 0.0
	var splat_normal := Vector3.ZERO
	_rocks_usec = 0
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
		# Kept out of the rocks round it: a ray along its move, in a rock's box. The rock takes the
		# momentum it loses.
		var rocks_started := Time.get_ticks_usec() if not _rocks.is_empty() else 0
		var on_rock := -1
		for r in _rocks.size():
			if _rock_flying[r] or not _rock_boxes[r].has_point(to):
				continue
			var from := _pos[i]
			var way := to - from
			var hit := _liquids.cast_obstacle(from, to + way.normalized() * CONTACT if way.length_squared() > 1e-10 else to)
			if hit.is_empty():
				continue
			var hit_normal: Vector3 = hit["normal"]
			var placed: Vector3 = (hit["position"] as Vector3) + hit_normal * CONTACT
			var struck := _rocks.find(hit["collider"])
			if struck >= 0 and _rock_flying[struck]:
				continue
			_rock_pushes[struck if struck >= 0 else r] += (to - placed) * (point_mass / delta)
			to = placed
			kind = 2 if hit_normal.y >= FLOOR_NORMAL else 1
			normal = hit_normal
			on_rock = struck if struck >= 0 else r
			_normal_at[i] = Vector3.INF # (Not the terrain's normal: never reused for it.)
			break
		if rocks_started > 0:
			_rocks_usec += Time.get_ticks_usec() - rocks_started
		if kind == 0 and not held and to.y < water_top and to.y < water.level_at(to):
			kind = 3
			normal = Vector3.UP
		# (On the floor under a wave's water too: its water may be only a few cm deep.)
		if (kind == 0 or kind == 2) and not waves.is_empty():
			for wave in waves:
				if to.y < wave.surface_at(to):
					kind = 3
					normal = Vector3.UP
					if feed_wave == null or not is_instance_valid(feed_wave) or feed_wave.is_discarded() or feed_wave.is_lying():
						feed_wave = wave
					break
		_next[i] = to
		_touch[i] = kind
		_normal[i] = normal
		if held or kind == 0:
			continue
		var speed_in := maxf(-_vel[i].dot(normal), 0.0)
		if kind == 1:
			# A wall: small water hitting it fast splats into parcels, bigger water throws spray.
			if was == 0 and speed_in >= SPLAT_SPEED and speed_in > splat_speed:
				splat_speed = speed_in
				splat_normal = normal
			if was == 0 and speed_in >= SPRAY_SPEED:
				landing.append(i)
			continue
		var area := _grad[i].length() / 6.0
		var rate := area * maxf(speed_in, WAVE_DRAIN_SPEED if feed_wave != null else DRAIN_SPEED) * delta
		if on_rock >= 0:
			if not on_rocks.has(on_rock):
				on_rocks[on_rock] = [0.0, Vector3.ZERO, Vector3.ZERO]
			var lot: Array = on_rocks[on_rock]
			lot[0] += rate
			lot[1] += to * rate
			lot[2] += _vel[i] * rate
		drained += rate
		drained_at += to * rate
		drained_velocity += _vel[i] * rate
		area_touching += area
		if was < 2:
			fastest_in = maxf(fastest_in, speed_in)
			if speed_in >= SPRAY_SPEED:
				landing.append(i)
	if splat_speed > 0.0 and _volume <= SPLAT_VOLUME and drained <= 0.0 and _liquids != null and _liquids.has_room_for_body():
		_splat(splat_normal, splat_speed)
		return
	if drained <= 0.0:
		_spray(world, landing)
		return
	var at := drained_at / drained
	var velocity := drained_velocity / drained
	var scale := minf(drained, _volume) / drained
	drained *= scale
	if _landed_time == INF:
		_landed_time = 0.0
		_landing_speed = fastest_in
		_landing_volume = _volume
		if _liquids != null:
			_liquids.splash(at, Vector3.UP, minf(_volume, 2.0), maxf(fastest_in, velocity.length()), water_top > at.y - 0.3)
	_volume -= drained
	# What lands on a rock with a hollow goes into the hollow, as far as it fits.
	for r: int in on_rocks:
		var lot: Array = on_rocks[r]
		var rock := _rocks[r] as Rock
		var amount: float = lot[0] * scale
		if rock == null or amount <= 0.0:
			continue
		var on: Vector3 = lot[1] / lot[0]
		var radius := sqrt(area_touching / PI) + 0.2
		if not _liquids.catches(rock, on, radius):
			continue
		var pocket := WaterPocket.attach(rock)
		var caught := pocket.catch_water(on, amount, radius, lot[2] / lot[0])
		drained -= caught
	if drained > 1e-9:
		_give(world, at, drained, sqrt(area_touching / PI) + 0.4, velocity)
	_spray(world, landing)
	_throw_crown(at)


## Gives `amount` m³ of its water to where it landed: the wave it feeds. Landing with little water
## (FIELD_LANDING_VOLUME), straight to the water lying on the terrain. Landing with more, it starts a
## wave of its own (not driven: the water just runs on and spreads, far faster than the water lying on
## the terrain could take it), which lies down into the water on the terrain later.
func _give(world: World, at: Vector3, amount: float, spread: float, velocity: Vector3) -> void:
	if amount <= 0.0:
		return
	if feed_wave == null and _landing_volume < FIELD_LANDING_VOLUME and world != null and world.water != null:
		world.water.add(at, amount, spread, velocity)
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
	var most := maxf(_landing_volume, _volume) * SPRAY_SHARE
	for d in mini(landing.size(), SPRAY_PER_STEP):
		if _volume < HANDOFF_VOLUME + SPRAY_VOLUME or _sprayed + SPRAY_VOLUME > most:
			return
		var i: int = landing[randi() % landing.size()]
		var normal := _normal[i]
		var v := _vel[i]
		var into := -v.dot(normal)
		var along := v + normal * into
		var side := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
		var velocity := along * 0.7 + normal * into * randf_range(0.25, 0.6) + side * into * 0.25
		if drops.emit(_next[i] + normal * 0.15, velocity, SPRAY_VOLUME, null, self):
			_volume -= SPRAY_VOLUME
			_sprayed += SPRAY_VOLUME


## A hard landing throws a crown: small bodies of water from the edge of where it touches, out and
## up.
func _throw_crown(landed_at: Vector3) -> void:
	var bodies := mini(CROWN_BODIES, int(_landing_volume * CROWN_SHARE / CROWN_VOLUME))
	if _liquids == null or _landing_speed < CROWN_SPEED or _landed_time > CROWN_TIME or _crowns >= bodies:
		return
	var due := ceili(bodies * clampf(_landed_time / CROWN_TIME + 0.2, 0.0, 1.0))
	var tries := 0
	while _crowns < due and tries < 40:
		tries += 1
		var i := randi() % _pos.size()
		if _touch[i] < 2 or _volume < HANDOFF_VOLUME + CROWN_VOLUME or not _liquids.has_room_for_body():
			continue
		# On the edge: a neighbour not touching.
		var edge := false
		for k in range(_mesh.nb_start[i], _mesh.nb_start[i + 1]):
			if _touch[_mesh.nb[k]] < 2:
				edge = true
				break
		if not edge:
			continue
		var out := _next[i] - landed_at
		out.y = 0.0
		out = out.normalized() if out.length_squared() > 1e-4 else Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
		var speed := minf(_landing_speed, 14.0)
		var velocity := out * speed * randf_range(0.35, 0.6) + Vector3.UP * speed * randf_range(0.35, 0.65) + _velocity * 0.3
		_liquids.spawn(CROWN_VOLUME, _next[i] + out * 0.3 + Vector3.UP * 0.35, velocity).leave_shell(self, OUT_CLEAR)
		_volume -= CROWN_VOLUME
		_crowns += 1


## Small water hit a wall at `speed` (m/s) into it (facing `normal`): it becomes a body of parcels
## going as it went (its points' velocities before the wall stopped them), which splats on the wall
## and runs down it, and it is gone.
func _splat(normal: Vector3, speed: float) -> void:
	var velocity := Vector3.ZERO
	for v in _vel:
		velocity += v
	velocity /= maxi(_vel.size(), 1)
	var body := _liquids.spawn(_volume, _center, velocity)
	body.leave_shell(self, OUT_CLEAR)
	_liquids.splash(_center - normal * LiquidBody.radius_of(_volume), normal, _volume, speed, false)
	_volume = 0.0
	_discarded = true
	holder = null
	contender = null
	queue_free()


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

#region Bodies near it

## The bodies near it this step (_rocks, _characters): in its box, grown by more than its points
## move in a step. Not the character holding it, nor for RELEASE_CLEAR the one who let it go.
func _find_bodies(delta: float) -> void:
	_rocks.clear()
	_rock_boxes.clear()
	_rock_pushes.clear()
	_rock_flying.clear()
	_characters.clear()
	last_bodies = 0
	for id: int in _hit_cooldowns.keys():
		_hit_cooldowns[id] -= delta
		if _hit_cooldowns[id] <= 0.0:
			_hit_cooldowns.erase(id)
	_ignore_time -= delta
	if _liquids == null:
		return
	var box := AABB(_low, _high - _low).grow(_velocity.length() * delta + 0.6)
	var exclude: Array[RID] = []
	if contender != null and is_instance_valid(contender):
		exclude.append(contender.get_rid())
	if holder != null:
		exclude.append(holder.get_rid())
	elif _ignored != null and is_instance_valid(_ignored) and _ignore_time > 0.0:
		exclude.append(_ignored.get_rid())
	for body in _liquids.bodies_in(Transform3D(Basis.IDENTITY, box.get_center()), box.size, exclude):
		if body is GameCharacter:
			_characters.append(body as GameCharacter)
		elif body is PhysicalObject:
			var object := body as PhysicalObject
			if object.is_dissolving() or object.is_emerging() or object.is_queued_for_deletion():
				continue
			_rocks.append(object)
			_rock_boxes.append(WaterPush.bounds_of(object).grow(CONTACT * 2.0))
			_rock_pushes.append(Vector3.ZERO)
			_rock_flying.append(1 if object.linear_velocity.length() > ROCK_FLYING_SPEED else 0)


## What it does to the bodies near it this step, and they to it (after its points were kept out of
## the rocks):
## - each rock takes the momentum its points lost against it, but never upwards: water doesn't hold
##   up a rock (denser than it), it only lifts it by the water it displaces (WaterPush.lift());
## - a rock or character in its water (inside its ellipsoid, see _ellipsoid_inverse()) is dragged
##   along by it at its mean velocity (WaterPush), a rock is lifted, and a character wades or swims
##   in it (GameCharacter.feel_water()); held as a wall, it stops rocks across its face (_shield());
## - its points reaching a character fast strike it (_strike()).
## What it gives by drag and strikes, all its points lose (an even change of velocity). Held, all it
## gives (the rocks' pushes and the shield's too) pushes its holder back (WaterPush.recoil()); what the
## shield gives only them (they hold the water still).
func _push_bodies(delta: float) -> void:
	if holder != null:
		last_recoil = Vector3.ZERO
	if _rocks.is_empty() and _characters.is_empty():
		_wet_rocks.clear()
		return
	var world := _liquids.get_world() if _liquids != null else null
	var mass := _volume * WaterField.DENSITY
	var inverse := _ellipsoid_inverse()
	var taken := Vector3.ZERO
	var given := Vector3.ZERO
	var wet_now: Dictionary[int, bool] = {}
	for r in _rocks.size():
		var object := _rocks[r]
		var push := _rock_pushes[r]
		push.y = minf(push.y, 0.0) # (Water never holds a rock up: that is the lift's business.)
		given += push
		var box := _rock_boxes[r].grow(-CONTACT * 2.0)
		var chord := _chord(inverse, box.get_center())
		var wetted := maxf(minf(chord.y, box.end.y) - maxf(chord.x, box.position.y), 0.0)
		var drag := Vector3.ZERO
		if wetted > 0.0:
			# A rock plunging in fast throws its water up where it went in.
			var id := object.get_instance_id()
			wet_now[id] = true
			var plunge := (object.linear_velocity - _velocity).length()
			if not _wet_rocks.has(id) and plunge >= SPLASH_IN_SPEED:
				var into := object.global_position - _center
				var shed := _shed_from_blow(object.global_position, object.get_radius(), 0.5 * object.mass * plunge * plunge, plunge)
				_splash_out(object.global_position, into.normalized() if into.length_squared() > 1e-6 else Vector3.UP, plunge, maxf(minf(object.get_volume(), 1.0), shed), object.linear_velocity)
			var width := (box.size.x + box.size.z) * 0.5
			var share := clampf(wetted / maxf(box.size.y, 0.01), 0.0, 1.0)
			drag = WaterPush.drag(_velocity, object.linear_velocity, width * wetted, object.mass, delta, false) * object.mass
			# (What the shield takes, its holder takes: they hold the water still against the rock.)
			push += drag + _shield(object, share, delta) + WaterPush.lift(object, share, delta)
		if WaterPush.push_object(object, push):
			taken += drag
			last_bodies += 1
	_wet_rocks = wet_now
	for character in _characters:
		if character.is_dead:
			continue
		if merge_into == null: # (Water being taken in by other water strikes no one.)
			taken += _strike(character, mass, world)
		var feet := character.global_position
		var chord := _chord(inverse, feet)
		var wetted := maxf(minf(chord.y, feet.y + character.get_body_height()) - maxf(chord.x, feet.y), 0.0)
		if wetted <= 0.0:
			continue
		character.feel_water(chord.y, _velocity)
		var change := WaterPush.drag(_velocity, character.velocity, 2.0 * character.get_body_radius() * wetted, character.mass, delta)
		var impulse := change * character.mass
		WaterPush.push_character(character, impulse, impulse.length() / delta)
		taken += impulse
		last_bodies += 1
	given += taken
	if holder != null:
		last_recoil = WaterPush.recoil(holder, -given)
	if taken != Vector3.ZERO and mass > 0.0:
		var shift := -taken / mass * delta
		for i in _next.size():
			_next[i] += shift


## A wall held is a shield (see SHIELD_FORCE): the push (kg·m/s) it gives `object` (a rock with
## `share` of its height in its water) this step against the speed it has across its face, never more
## than stops that. It only takes speed away: a rock lying still in it isn't shoved along as the wall
## moves (its drag moves it, gently). Nothing for a ball, or water nobody holds.
func _shield(object: PhysicalObject, share: float, delta: float) -> Vector3:
	if holder == null or form != Form.WALL or share <= 0.0:
		return Vector3.ZERO
	var facing := form_basis.z.normalized()
	var across := object.linear_velocity.dot(facing)
	var most := SHIELD_FORCE * holder_strength * share * delta
	return -facing * signf(across) * minf(absf(across) * object.mass, most)


## Its points reaching `character` fast strike it as a slug (as LiquidBody._strike()): when a point
## comes into its body this step closing at WaterPush.DAMAGE_SPEED or faster, the momentum of every
## point closing on it that passes within HIT_REACH of its middle in the next HIT_LOOKAHEAD, each
## carrying an even share of its water (`mass`, kg), makes one Hit. Once each HIT_COOLDOWN. Returns
## the knockback given (kg·m/s).
func _strike(character: GameCharacter, mass: float, world: World) -> Vector3:
	var id := character.get_instance_id()
	var target_velocity := character.velocity
	if _hit_cooldowns.has(id) or (_velocity - target_velocity).length() < WaterPush.DAMAGE_SPEED * 0.5:
		return Vector3.ZERO # (No point closes fast enough when the whole of it moves slowly.)
	var radius := character.get_body_radius()
	var feet := character.global_position
	var bottom := feet.y + radius
	var top := feet.y + maxf(character.get_body_height() - radius, radius)
	var center := character.get_center()
	# A point coming into its body (within its radius of the middle line of its capsule)?
	var touching := -1
	for i in _next.size():
		var p := _next[i]
		var axis := Vector3(feet.x, clampf(p.y, bottom, top), feet.z)
		if p.distance_squared_to(axis) > radius * radius:
			continue
		var toward := axis - _pos[i]
		toward = toward.normalized() if toward.length_squared() > 1e-6 else (center - _pos[i]).normalized()
		var v := _vel[i]
		if v.dot(toward) >= WaterPush.DAMAGE_SPEED and (v - target_velocity).dot(toward) >= WaterPush.DAMAGE_SPEED:
			touching = i
			break
	if touching < 0:
		return Vector3.ZERO
	var point_mass := mass / _next.size()
	var momentum := 0.0
	var push := Vector3.ZERO
	var fastest := 0.0
	for i in _next.size():
		var relative := _vel[i] - target_velocity
		var offset := center - _pos[i]
		var when := clampf(offset.dot(relative) / maxf(relative.length_squared(), 1e-6), 0.0, HIT_LOOKAHEAD)
		if (offset - relative * when).length_squared() > HIT_REACH * HIT_REACH:
			continue
		var closing := relative.dot(offset.normalized())
		if closing <= 0.0:
			continue
		momentum += point_mass * closing
		push += relative * point_mass
		fastest = maxf(fastest, closing)
	_hit_cooldowns[id] = HIT_COOLDOWN
	return WaterPush.strike(character, momentum, push, fastest >= WaterPush.DAMAGE_SPEED, _next[touching], self, world)


## The ellipsoid its water is taken to fill, to tell what is in it (and for the shader's thickness):
## the form's when held, the box round it when free, round its middle. Returns the change from world
## space (relative to its middle) to its unit sphere.
func _ellipsoid_inverse() -> Basis:
	var axes: Basis
	if holder != null:
		var half := form_half_size(form, _volume)
		axes = Basis(form_basis.x * half.x, form_basis.y * half.y, form_basis.z * half.z)
	else:
		var half := ((_high - _low) * 0.5).max(Vector3.ONE * 0.05)
		axes = Basis.from_scale(half)
	return axes.inverse()


## The power of its shape (see _power): a wall held is square-edged, as it is drawn.
func _shape_power() -> float:
	return 2.0 / WALL_SQUARENESS if holder != null and form == Form.WALL else 2.0


## Its shape at `q` (a point in the frame of _inverse): below 1 inside its water, 1 on its surface.
func _shape(q: Vector3) -> float:
	if _power == 2.0:
		return q.length_squared()
	if _foot > 0.0:
		var widths := _foot_widths(q.y, _foot)
		q = Vector3(q.x / widths.x, q.y, q.z / widths.y)
	return pow(absf(q.x), _power) + pow(absf(q.y), _power) + pow(absf(q.z), _power)


## The way its shape grows fastest at `q` (in the frame of _inverse): its gradient, but for a constant
## factor.
func _shape_gradient(q: Vector3) -> Vector3:
	if _power == 2.0:
		return q
	var e := _power - 1.0
	if _foot > 0.0:
		# Footed, its width and thickness change with height: its foot's sweep leans the way out up.
		var w := _foot_widths(q.y, _foot)
		var s := Vector3(q.x / w.x, q.y, q.z / w.y)
		var g := Vector3(signf(s.x) * pow(absf(s.x), e), signf(s.y) * pow(absf(s.y), e), signf(s.z) * pow(absf(s.z), e))
		return Vector3(g.x / w.x, g.y - g.x * s.x * w.z / w.x - g.z * s.z * w.w / w.y, g.z / w.y)
	return Vector3(signf(q.x) * pow(absf(q.x), e), signf(q.y) * pow(absf(q.y), e), signf(q.z) * pow(absf(q.z), e))


## A footed wall's width and thickness (x, y) as shares of a plain wall's at `qy` (its height in its
## shape's frame: -1 its bottom, 1 its top), `foot` of the way from a plain wall (see
## WALL_FOOT_FLARE), and how fast they change with qy (z, w).
static func _foot_widths(qy: float, foot: float) -> Vector4:
	var h := clampf((qy + 1.0) * 0.5, 0.0, 1.0)
	var flare := WALL_FOOT_FLARE * exp(-h / WALL_FOOT_HEIGHT)
	var spread := WALL_TAPER * (0.5 - h) + flare
	var spread_rate := 0.0 if qy <= -1.0 or qy >= 1.0 else -0.5 * (WALL_TAPER + flare / WALL_FOOT_HEIGHT)
	# Below its middle it is square-edged: a level slice of a plain wall there is narrower than its
	# middle's (by r, its shape's slice), a footed one's isn't (but for the bottom: WALL_FOOT_SQUARING).
	var square := 1.0
	var square_rate := 0.0
	if qy < 0.0:
		var p := 2.0 / WALL_SQUARENESS
		var down := minf(-qy, 1.0)
		var r := pow(1.0 - pow(down, p), 1.0 / p)
		if r > 1.0 / WALL_FOOT_SQUARING:
			square = 1.0 / r
			# (dr/dqy = r^(1-p) |qy|^(p-1).)
			square_rate = -pow(r, 1.0 - p) * pow(down, p - 1.0) / (r * r)
		else:
			square = WALL_FOOT_SQUARING
	var across := WALL_PROPORTIONS.z / WALL_PROPORTIONS.x
	var x := (1.0 + spread * across) * square
	var z := _foot_thin * (1.0 + spread) * square
	var x_rate := spread_rate * across * square + (1.0 + spread * across) * square_rate
	var z_rate := _foot_thin * (spread_rate * square + (1.0 + spread) * square_rate)
	return Vector4(lerpf(1.0, x, foot), lerpf(1.0, z, foot), x_rate * foot, z_rate * foot)


## Where a vertical line at `at` (its level position) goes into its water and comes out (the
## heights, m, as x and y; y below x where it misses): through its shape (`inverse`, see
## _ellipsoid_inverse(), and _power). A square-edged shape is followed exactly when one of its axes is
## upright (a wall standing, or lying flat), as an ellipsoid otherwise.
func _chord(inverse: Basis, at: Vector3) -> Vector2:
	var start := inverse * Vector3(at.x - _center.x, 0.0, at.z - _center.z)
	var up := inverse * Vector3.UP
	if _power != 2.0:
		var axis := -1
		for k in 3:
			if absf(up[k]) > 1e-6:
				axis = k if axis < 0 else 3
		if axis == 1 and _foot > 0.0:
			return _footed_chord(start, up.y)
		if axis >= 0 and axis < 3:
			var rest := 1.0
			for k in 3:
				if k != axis:
					rest -= pow(absf(start[k]), _power)
			if rest <= 0.0:
				return Vector2(0.0, -1.0)
			var reach := pow(rest, 1.0 / _power)
			var one := (-reach - start[axis]) / up[axis]
			var other := (reach - start[axis]) / up[axis]
			return Vector2(_center.y + minf(one, other), _center.y + maxf(one, other))
	var a := up.length_squared()
	var b := 2.0 * start.dot(up)
	var c := start.length_squared() - 1.0
	var disc := b * b - 4.0 * a * c
	if disc <= 0.0 or a <= 0.0:
		return Vector2(0.0, -1.0)
	var root := sqrt(disc)
	return Vector2(_center.y + (-b - root) / (2.0 * a), _center.y + (-b + root) / (2.0 * a))


## _chord() through a footed wall standing upright (`start`: the line's level position in its shape's
## frame, `up`: a metre up in it). Its width changes with height, so the line's ends are looked for:
## the point of it deepest in the water of FOOT_CHORD_SAMPLES, then each end narrowed down
## FOOT_CHORD_NARROWING times (kept on the water's side).
func _footed_chord(start: Vector3, up: float) -> Vector2:
	var inside := 0.0
	var least := 1.0
	for y: float in FOOT_CHORD_SAMPLES:
		var f := _shape(Vector3(start.x, y, start.z))
		if f < least:
			least = f
			inside = y
	if least >= 1.0:
		return Vector2(0.0, -1.0)
	var below := -1.0
	var bottom := inside
	var top := inside
	var above := 1.0
	for k in FOOT_CHORD_NARROWING:
		var low := (below + bottom) * 0.5
		if _shape(Vector3(start.x, low, start.z)) < 1.0:
			bottom = low
		else:
			below = low
		var high := (top + above) * 0.5
		if _shape(Vector3(start.x, high, start.z)) < 1.0:
			top = high
		else:
			above = high
	return Vector2(_center.y + bottom / up, _center.y + top / up)

#endregion

#region Meeting other water

## Is `at` inside its water (the shape it is taken to fill, as of its last step: see _power)?
func contains(at: Vector3) -> bool:
	if _discarded or _pos.is_empty():
		return false
	return _shape(_inverse * (at - _center)) < 1.0


## The way out of its water at `at` (unit, world space): the normal of its shape's surface through
## `at` (on a wall, its face's, but near its edges).
func normal_at(at: Vector3) -> Vector3:
	var normal := _inverse.transposed() * _shape_gradient(_inverse * (at - _center))
	return normal.normalized() if normal.length_squared() > 1e-12 else Vector3.UP


## Where a move from `from` to `to` (a parcel's, a drop's, a point's) first comes into its water: the
## share of the way (0 to 1; 0 when it starts in it), or -1 when it doesn't. Every point of the way is
## looked at, so nothing slips through, however fast. Exact for an ellipsoid; a square-edged shape is
## looked at in steps (SWEEP_STEP), and the way in found to within 1/2^ENTRY_NARROWING of a step,
## just outside.
func entry(from: Vector3, to: Vector3) -> float:
	if _discarded or _pos.is_empty():
		return -1.0
	var a := _inverse * (from - _center)
	if _shape(a) < 1.0:
		return 0.0
	var b := _inverse * (to - _center)
	# (The box round its shape missed: most moves stop here.)
	for k in 3:
		if (a[k] > 1.0 and b[k] > 1.0) or (a[k] < -1.0 and b[k] < -1.0):
			return -1.0
	var d := b - a
	if _power == 2.0:
		var dd := d.length_squared()
		if dd < 1e-12:
			return -1.0
		var ad := a.dot(d)
		var disc := ad * ad - dd * (a.length_squared() - 1.0)
		if disc < 0.0:
			return -1.0
		var t := (-ad - sqrt(disc)) / dd
		return t if t >= 0.0 and t <= 1.0 else -1.0
	var steps := maxi(ceili(d.length() / SWEEP_STEP), 1)
	var outside := 0.0
	for s in range(1, steps + 1):
		var t := float(s) / steps
		if _shape(a + d * t) < 1.0:
			var inside := t
			for k in ENTRY_NARROWING:
				var middle := (outside + inside) * 0.5
				if _shape(a + d * middle) < 1.0:
					inside = middle
				else:
					outside = middle
			return outside
		outside = t
	return -1.0


## `at` put back on its water's surface if it is inside it (moved out along its shape's normal, the
## nearest way out but near its edges; at most PUSH_OUT_STEPS × PUSH_OUT_REACH), or as it is.
func push_out(at: Vector3) -> Vector3:
	var transposed := _inverse.transposed()
	var x := at
	for k in PUSH_OUT_STEPS:
		var q := _inverse * (x - _center)
		var f := _shape(q)
		if f >= 1.0:
			break
		var gradient := transposed * (_shape_gradient(q) * _power)
		var g2 := gradient.length_squared()
		if g2 < 1e-12:
			gradient = Vector3.UP
			g2 = 1.0
		# (A step of Newton's method for its shape = 1 along its gradient.)
		x += gradient * minf((1.0 - f) / g2, PUSH_OUT_REACH / sqrt(g2))
	return x


## Where a vertical line at `at` (its level position) goes into its water and comes out (the heights,
## m, as x and y; y below x where it misses). See _chord().
func chord_at(at: Vector3) -> Vector2:
	if _discarded or _pos.is_empty():
		return Vector2(0.0, -1.0)
	return _chord(_inverse, at)


## Does its water touch `other`'s (another shell)? One's middle, or one of the points of one's
## surface, is inside the other's water.
func touches(other: LiquidShell) -> bool:
	if _discarded or other._discarded or _pos.is_empty() or other._pos.is_empty():
		return false
	if contains(other._center) or other.contains(_center):
		return true
	for p in _pos:
		if other.contains(p):
			return true
	for p in other._pos:
		if contains(p):
			return true
	return false


## Water from outside comes into it (a parcel of a LiquidBody that came into it, see Liquids):
## `water_volume` m³ at `at`, moving at `velocity`. It joins its water, and its momentum goes to its
## points: those round where it came in take the most (a dent that wobbles out), and all of them
## together take all of it. Coming in fast (`spray`), it throws spray back out where it came in, more
## the faster (see SPLASH_IN_SPEED). Returns the speed (m/s) it came in at.
func take_in(at: Vector3, water_volume: float, velocity: Vector3, spray := true) -> float:
	var n := _pos.size()
	if water_volume <= 0.0 or _discarded or n == 0:
		return 0.0
	var relative := velocity - _velocity
	var normal := normal_at(at)
	var closing := maxf(-relative.dot(normal), 0.0)
	var kept := water_volume
	if spray and closing >= SPLASH_IN_SPEED:
		kept -= _spray_back(at, normal, closing, water_volume)
	# All of it ends at the same momentum: (V + kept) × (its velocity + change) = V × its velocity +
	# kept × the water's velocity.
	var change := relative * (kept / (_volume + kept))
	var reach := LiquidBody.radius_of(_volume) * TAKE_IN_REACH
	var inverse_reach := 1.0 / maxf(reach * reach, 1e-4)
	var weights := PackedFloat32Array()
	weights.resize(n)
	var total := 0.0
	for i in n:
		var w := 0.15 + exp(-_pos[i].distance_squared_to(at) * inverse_reach)
		weights[i] = w
		total += w
	var scale := n / total
	for i in n:
		_vel[i] += change * (weights[i] * scale)
	_velocity += change
	_volume += kept
	return closing


## Takes `water_volume` m³ more into it, coming in at `at` with `velocity` (m/s), without spray (water
## drawn up into it out of a pond: see WaterBendingAbility). It swells from `at` keeping its shape (its
## points moved out from there to hold the new volume exactly: the volume constraint alone, fed this
## fast, bulges it unevenly). Held, its mesh is made finer once it is big enough for it (level_for()).
func grow(at: Vector3, water_volume: float, velocity: Vector3) -> void:
	var before := _volume
	take_in(at, water_volume, velocity, false)
	if before > 0.0 and _volume > before:
		var k := pow(_volume / before, 1.0 / 3.0)
		for i in _pos.size():
			_pos[i] = at + (_pos[i] - at) * k
			_prev[i] = at + (_prev[i] - at) * k
		_center = at + (_center - at) * k
		_low = at + (_low - at) * k
		_high = at + (_high - at) * k
		_dirty = true
	if holder != null:
		_set_level(level_for(_volume, true))


## It meets `other` (another shell: see Liquids). Faster than CLASH_SPEED, their water knocks
## together: along the way their surfaces face where they touch (contact()) both come to their common
## velocity (all the momentum kept, as two masses of water that don't bounce), and the harder they met
## the more is thrown up there (_burst()). Water striking a wall away from its middle is stopped by its
## face as it is at its middle. Returns the speed (m/s) they met at.
func meet(other: LiquidShell) -> float:
	var touch := contact(other)
	var at: Vector3 = touch[0]
	var axis: Vector3 = touch[1]
	if axis == Vector3.ZERO:
		return 0.0
	var closing := (_velocity - other._velocity).dot(axis)
	if closing < CLASH_SPEED:
		return maxf(closing, 0.0)
	var total := _volume + other._volume
	var common := (_velocity * _volume + other._velocity * other._volume) / total
	for shell: LiquidShell in [self, other]:
		for i in shell._vel.size():
			shell._vel[i] -= axis * (shell._vel[i] - common).dot(axis)
		shell._velocity -= axis * (shell._velocity - common).dot(axis)
	(self if _volume >= other._volume else other)._burst(at, axis, closing, common, minf(_volume, other._volume))
	return closing


## Where its water and `other`'s (another shell) touch, and which way they face there: [the middle of
## the points of each inside the other, the way from it to the other (unit: its surface's normal there
## less the other's, so a wall's face counts for what strikes it anywhere on it)]. The way is ZERO when
## there is no telling.
func contact(other: LiquidShell) -> Array:
	var sum := Vector3.ZERO
	var count := 0
	for p in _pos:
		if other.contains(p):
			sum += p
			count += 1
	for p in other._pos:
		if contains(p):
			sum += p
			count += 1
	var at := sum / count if count > 0 else (_center + other._center) * 0.5
	var axis := normal_at(at) - other.normal_at(at)
	if axis.length_squared() < 1e-8:
		axis = other._center - _center
	if axis.length_squared() < 1e-8:
		axis = _velocity - other._velocity
	return [at, axis.normalized() if axis.length_squared() > 1e-8 else Vector3.ZERO]


## Starts merging into `target` (they met, and it is the one taken in): its water drains into it over
## MERGE_TIME.
func merge_with(target: LiquidShell) -> void:
	if target == self or target == null:
		return
	merge_into = target
	_merge_volume = _volume


## It presses into `other`, which keeps its form: its points inside the other's water are put back on
## the other's surface (push_out()), and what of their velocity went into the other stops, the other
## taking that momentum. Two benders' water pushing against each other, each holding its own; and water
## draining into water held (see Liquids), which splats on it rather than going through it.
func push_against(other: LiquidShell) -> void:
	var n := _pos.size()
	if n == 0 or other._pos.is_empty() or _discarded or other._discarded:
		return
	var given := Vector3.ZERO
	for i in n:
		if not other.contains(_pos[i]):
			continue
		_pos[i] = other.push_out(_pos[i])
		var normal := other.normal_at(_pos[i])
		var into := (_vel[i] - other._velocity).dot(normal)
		if into < 0.0:
			_vel[i] -= normal * into
			given += normal * into
	if given == Vector3.ZERO:
		return
	# (Each point carries an even share of the water; the other's points share what it takes.)
	var change := given * (_volume / n) / maxf(other._volume, 1e-3)
	for i in other._vel.size():
		other._vel[i] += change


## Merging (see merge_with()): its water drains into the shell it merges with, with its momentum, a
## share each step; once what is left is too little for a shell, all of it goes, and it is gone.
func _drain_into(delta: float) -> void:
	var target := merge_into
	if not is_instance_valid(target) or target.is_discarded():
		merge_into = null
		return
	var moved := minf(_volume, maxf(_merge_volume * delta / MERGE_TIME, 0.0))
	if _volume - moved < HANDOFF_VOLUME:
		moved = _volume
	target.take_in(_center, moved, _velocity, false)
	_volume -= moved
	# What is left flows into the water it drains into (through its surface, the nearest way in).
	var toward := -target.normal_at(_center) * minf(_merge_volume, 4.0)
	for i in _vel.size():
		_vel[i] += toward * delta
	if _volume <= 0.0:
		_volume = 0.0
		_discarded = true
		holder = null
		contender = null
		feed_wave = null
		merge_into = null
		queue_free()


## Spray thrown back out of it where water came in at `speed` (m/s) (at `at`, its surface facing
## `normal` there): drops of what came in (`water_volume` m³), up to LiquidBody.SPRAY_SHARE of it,
## more the faster, flung back out and across its surface. Returns the water sprayed (m³).
func _spray_back(at: Vector3, normal: Vector3, speed: float, water_volume: float) -> float:
	var world := _liquids.get_world() if _liquids != null else null
	var drops: WaterDrops = world.drops if world != null else null
	if drops == null:
		return 0.0
	var share := LiquidBody.SPRAY_SHARE * clampf((speed - SPLASH_IN_SPEED) / (LiquidBody.SPRAY_FULL_SPEED - SPLASH_IN_SPEED), 0.0, 1.0)
	var each := water_volume * share / LiquidBody.SPRAY_DROPS
	if each < LiquidBody.MIN_SPRAY_VOLUME:
		return 0.0
	var side := normal.cross(Vector3.RIGHT if absf(normal.x) < 0.9 else Vector3.FORWARD).normalized()
	var other := normal.cross(side)
	var sprayed := 0.0
	for d in LiquidBody.SPRAY_DROPS:
		var turn := randf() * TAU
		var along := side * cos(turn) + other * sin(turn)
		var launch := _velocity + (normal * randf_range(0.3, 0.6) + along * randf_range(0.3, 0.7)) * speed
		if drops.emit(at + normal * 0.15, launch, each, null, self):
			sprayed += each
	return sprayed


## Water hit its water fast at `at` (a rock plunging in, water coming in): spray thrown out of its own
## water (as for a landing), and a splash, more for `speed` (m/s) and for the `size` (m³) of what came.
func _splash_out(at: Vector3, normal: Vector3, speed: float, size: float, velocity: Vector3) -> void:
	var world := _liquids.get_world() if _liquids != null else null
	var drops: WaterDrops = world.drops if world != null else null
	if drops != null:
		var count := clampi(int(speed * 0.8 + size * 6.0), 2, SPRAY_PER_STEP)
		var side := normal.cross(Vector3.RIGHT if absf(normal.x) < 0.9 else Vector3.FORWARD).normalized()
		var across := normal.cross(side)
		for d in count:
			if _volume < HANDOFF_VOLUME + SPRAY_VOLUME:
				break
			var turn := randf() * TAU
			var launch := _velocity + (normal * randf_range(0.3, 0.7) + (side * cos(turn) + across * sin(turn)) * randf_range(0.3, 0.6)) * speed - velocity * 0.1
			if drops.emit(at + normal * 0.2, launch, SPRAY_VOLUME, null, self):
				_volume -= SPRAY_VOLUME
	if _liquids != null:
		_liquids.splash(at, normal, clampf(size, 0.05, 1.5), speed, true)


## Struck at `at` by something of `radius` (m) plunging in with `energy` (J) at `speed` (m/s): sheds
## water there in proportion to the blow (see IMPACT_SHED_ENERGY), as drops and small bodies thrown
## back out of the face it was struck on, round where the blow went in. None of it goes straight back
## in (OUT_CLEAR), and none of it knocks its holder. Returns the water shed (m³).
func _shed_from_blow(at: Vector3, radius: float, energy: float, speed: float) -> float:
	var amount := minf((energy - IMPACT_SHED_ENERGY) / 1000.0 * IMPACT_SHED_PER_KJ, minf(_volume * IMPACT_SHED_SHARE, IMPACT_SHED_MOST))
	if amount <= 0.0 or _liquids == null:
		return 0.0
	var normal := normal_at(at)
	var side := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
	var across := normal.cross(side)
	var fling := minf(speed * 0.5, IMPACT_SHED_SPEED)
	var shed := 0.0
	var world := _liquids.get_world()
	var drops: WaterDrops = world.drops if world != null else null
	if drops != null:
		for d in mini(int(amount * IMPACT_DROP_SHARE / SPRAY_VOLUME), SPRAY_PER_STEP * 4):
			if _volume < HANDOFF_VOLUME * 2.0:
				break
			var turn := randf() * TAU
			var out := side * cos(turn) + across * sin(turn)
			var launch := _velocity + (normal * randf_range(0.4, 1.0) + out * randf_range(0.3, 0.9)) * fling + Vector3.UP * fling * randf_range(0.0, 0.3)
			if drops.emit(at + normal * 0.2 + out * radius, launch, SPRAY_VOLUME, holder, self):
				_volume -= SPRAY_VOLUME
				shed += SPRAY_VOLUME
	var bodies := mini(int((amount - shed) / CROWN_VOLUME), IMPACT_SHED_BODIES)
	if bodies > 0:
		var piece := (amount - shed) / bodies
		for k in bodies:
			if _volume < HANDOFF_VOLUME + piece * 2.0 or not _liquids.has_room_for_body():
				break
			var turn := TAU * (k + randf() * 0.6) / bodies
			var out := side * cos(turn) + across * sin(turn)
			var launch := _velocity + (normal * randf_range(0.5, 1.0) + out * randf_range(0.3, 0.7)) * fling + Vector3.UP * fling * randf_range(0.1, 0.35)
			var body := _liquids.spawn(piece, at + normal * 0.3 + out * (radius + 0.2), launch)
			body.leave_shell(self, OUT_CLEAR)
			body.ignore_for(holder, RELEASE_CLEAR)
			_volume -= piece
			shed += piece
	return shed


## Where it met other water at `speed` (m/s), along `axis`: a crown of small bodies of water thrown
## out from `at`, across the axis, up and back out of its surface there, carried along at `common` (the
## velocity they share now), and spray. More for a harder meeting, and for more water (`size`, m³: the
## smaller of the two), but no more than CROWN_SHARE of `size` as crown and SPRAY_SHARE of it as spray
## (a small throw meeting big water throws a few drops, not a crown). Its own water makes it (it is the
## bigger of the two), and none of it goes straight back in (OUT_CLEAR).
func _burst(at: Vector3, axis: Vector3, speed: float, common: Vector3, size: float) -> void:
	if _liquids == null:
		return
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var across := axis.cross(side)
	var away := normal_at(at)
	var bodies := mini(mini(int(speed * CROWN_PER_SPEED * clampf(size / 2.0, 0.4, 1.5)), CROWN_BODIES), int(size * CROWN_SHARE / CROWN_VOLUME))
	for k in bodies:
		if _volume < HANDOFF_VOLUME + CROWN_VOLUME * 2.0 or not _liquids.has_room_for_body():
			break
		var turn := TAU * (k + randf() * 0.6) / maxf(bodies, 1)
		var out := side * cos(turn) + across * sin(turn)
		var launch := common + out * speed * randf_range(0.35, 0.65) + Vector3.UP * speed * randf_range(0.2, 0.45) + away * speed * randf_range(0.15, 0.35)
		_liquids.spawn(CROWN_VOLUME, at + out * 0.4 + away * 0.3, launch).leave_shell(self, OUT_CLEAR)
		_volume -= CROWN_VOLUME
	var world := _liquids.get_world()
	var drops: WaterDrops = world.drops if world != null else null
	if drops != null:
		for d in mini(mini(int(speed * 1.5), SPRAY_PER_STEP * 2), int(size * SPRAY_SHARE / SPRAY_VOLUME)):
			if _volume < HANDOFF_VOLUME + SPRAY_VOLUME:
				break
			var turn := randf() * TAU
			var out := side * cos(turn) + across * sin(turn)
			var launch := common + out * speed * randf_range(0.4, 0.9) + Vector3.UP * speed * randf_range(0.1, 0.5) + away * speed * randf_range(0.1, 0.3)
			if drops.emit(at + out * 0.3 + away * 0.2, launch, SPRAY_VOLUME, null, self):
				_volume -= SPRAY_VOLUME
	_liquids.clash(at, axis, size, speed)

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
	_material.set_shader_parameter(&"body_center", _center.lerp(_center + _velocity * get_physics_process_delta_time(), fraction))
	_material.set_shader_parameter(&"body_axes_inverse", _ellipsoid_inverse())
	last_draw_ms = (Time.get_ticks_usec() - started) / 1000.0


## A texture for its points as many as its mesh has (see _points_bytes()), given to its shader.
func _make_points_texture() -> void:
	_points_image = Image.create_from_data(_pos.size(), 3, false, Image.FORMAT_RGBF, _points_bytes())
	_points_texture = ImageTexture.create_from_image(_points_image)
	_material.set_shader_parameter(&"shell_points", _points_texture)
	_dirty = false


## Its points as the shader's texture holds them: the rows one after another, three floats a texel.
func _points_bytes() -> PackedByteArray:
	var bytes := _prev.to_byte_array()
	bytes.append_array(_pos.to_byte_array())
	bytes.append_array(_grad.to_byte_array())
	return bytes

#endregion

#region Its mesh

## Makes it of the mesh of level `subdivisions` (see LEVELS), its shape kept: to a coarser mesh it
## keeps its first points (the coarser mesh's), to a finer one it adds the middles of its edges, on
## the curved surface it is drawn as (see _edge_middle()). Its water stays as it is; its volume
## constraint makes up the small change in shape over its next steps.
func _set_level(subdivisions: int) -> void:
	if _mesh == null or subdivisions == _mesh.subdivisions or subdivisions not in LEVELS:
		return
	while _mesh.subdivisions > subdivisions:
		var coarser := _mesh_of(_mesh.subdivisions - 1)
		var n := coarser.rest.size()
		_pos.resize(n)
		_prev.resize(n)
		_vel.resize(n)
		_next.resize(n)
		_grad.resize(n)
		_normal.resize(n)
		_normal_at.resize(n)
		_clear.resize(n)
		_touch.resize(n)
		_mesh = coarser
	while _mesh.subdivisions < subdivisions:
		var finer := _mesh_of(_mesh.subdivisions + 1)
		var parents := finer.parents
		for k in range(0, parents.size(), 2):
			var a := parents[k]
			var b := parents[k + 1]
			var na := _grad[a].normalized()
			var nb := _grad[b].normalized()
			_pos.append(_edge_middle(_pos[a], _pos[b], na, nb))
			_prev.append(_edge_middle(_prev[a], _prev[b], na, nb))
			_vel.append((_vel[a] + _vel[b]) * 0.5)
			_grad.append((_grad[a] + _grad[b]) * 0.25)
			_normal.append(Vector3.ZERO)
			_normal_at.append(Vector3.INF)
			_clear.append(0.0)
			_touch.append(0)
		_next.resize(_pos.size())
		_mesh = finer
	_view.mesh = _mesh.draw_mesh
	_make_points_texture()


## The middle of the edge from `a` to `b` (their normals `na`, `nb`) on the curved patch the shader
## draws through them (a cubic along the edge, its ends' tangents square to their normals).
static func _edge_middle(a: Vector3, b: Vector3, na: Vector3, nb: Vector3) -> Vector3:
	return (a + b) * 0.5 - (na * (b - a).dot(na) + nb * (a - b).dot(nb)) * 0.125

#endregion

#region The mesh

## The mesh of the icosahedron divided `subdivisions` times (made the first time it is asked for).
static func _mesh_of(subdivisions: int) -> ShellMesh:
	if _meshes.has(subdivisions):
		return _meshes[subdivisions]
	var mesh := ShellMesh.new()
	mesh.subdivisions = subdivisions
	_build_topology(mesh)
	_build_draw_mesh(mesh)
	_meshes[subdivisions] = mesh
	if subdivisions == SUBDIVISIONS:
		_footed_wall_form(mesh)
		_foot_thin = mesh.foot_thin
	elif not _meshes.has(SUBDIVISIONS):
		_mesh_of(SUBDIVISIONS)
	return mesh


static func _build_topology(mesh: ShellMesh) -> void:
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
	var parents := PackedInt32Array()
	for s in mesh.subdivisions:
		var middles: Dictionary[int, int] = {}
		var divided := PackedInt32Array()
		parents = PackedInt32Array()
		for f in range(0, faces.size(), 3):
			var a := faces[f]
			var b := faces[f + 1]
			var c := faces[f + 2]
			var ab := _middle(points, middles, a, b, parents)
			var bc := _middle(points, middles, b, c, parents)
			var ca := _middle(points, middles, c, a, parents)
			divided.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		faces = divided
	var rest := PackedVector3Array(points)
	mesh.rest = rest
	mesh.parents = parents
	mesh.coarse_count = rest.size() - parents.size() / 2
	# Counter-clockwise seen from outside: a positive volume.
	if _volume_of(rest, faces) < 0.0:
		for f in range(0, faces.size(), 3):
			var swap := faces[f + 1]
			faces[f + 1] = faces[f + 2]
			faces[f + 2] = swap
	mesh.tris = faces
	# Godot draws front faces clockwise.
	var draw_tris := faces.duplicate()
	for f in range(0, draw_tris.size(), 3):
		var swap := draw_tris[f + 1]
		draw_tris[f + 1] = draw_tris[f + 2]
		draw_tris[f + 2] = swap
	mesh.draw_tris = draw_tris
	var neighbours: Array[Dictionary] = []
	neighbours.resize(rest.size())
	for k in rest.size():
		neighbours[k] = {}
	for f in range(0, faces.size(), 3):
		for e in 3:
			var a := faces[f + e]
			var b := faces[f + (e + 1) % 3]
			neighbours[a][b] = true
			neighbours[b][a] = true
	var nb_start := PackedInt32Array()
	var nb := PackedInt32Array()
	nb_start.resize(rest.size() + 1)
	for k in rest.size():
		nb_start[k] = nb.size()
		for j: int in neighbours[k]:
			nb.append(j)
	nb_start[rest.size()] = nb.size()
	mesh.nb_start = nb_start
	mesh.nb = nb
	var edges := 0
	var edge_sum := 0.0
	for k in rest.size():
		for e in range(nb_start[k], nb_start[k + 1]):
			edges += 1
			edge_sum += rest[k].distance_to(rest[nb[e]])
	var mean_edge := edge_sum / edges
	mesh.scale = (REFERENCE_EDGE / mean_edge) * (REFERENCE_EDGE / mean_edge)


## The mesh `mesh`'s shells are drawn with: each triangle of points (a, b, c) cut into DRAW_SEGMENTS²
## small triangles. A vertex holds its weights on a, b and c (VERTEX) and their indices (UV: a, b;
## UV2.x: c); the shader puts it on the curved patch through them. A vertex on an edge or a corner is
## shared by the triangles that meet there (its place depends only on the points of that edge).
static func _build_draw_mesh(mesh: ShellMesh) -> void:
	var n: int = DRAW_SEGMENTS[LEVELS.find(mesh.subdivisions)]
	var draw_tris := mesh.draw_tris
	var weights := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	var known: Dictionary[int, int] = {}
	var grid := PackedInt32Array()
	grid.resize((n + 1) * (n + 1))
	for f in range(0, draw_tris.size(), 3):
		var tri := PackedInt32Array([draw_tris[f], draw_tris[f + 1], draw_tris[f + 2]])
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
	mesh.draw_mesh = ArrayMesh.new()
	mesh.draw_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## The point in the middle of the edge from point `a` to `b` (made the first time it is asked for, its
## ends added to `parents`).
static func _middle(points: Array[Vector3], middles: Dictionary[int, int], a: int, b: int, parents: PackedInt32Array) -> int:
	var key := mini(a, b) * 100000 + maxi(a, b)
	if middles.has(key):
		return middles[key]
	parents.append_array([a, b])
	points.append(((points[a] + points[b]) * 0.5).normalized())
	middles[key] = points.size() - 1
	return points.size() - 1


static func _volume_of(points: PackedVector3Array, faces: PackedInt32Array) -> float:
	var six := 0.0
	for f in range(0, faces.size(), 3):
		six += points[faces[f]].dot(points[faces[f + 1]].cross(points[faces[f + 2]]))
	return six / 6.0


## The points of `shape` holding 1 m³ in `mesh` (each point at its place on the form, by its rest
## direction).
static func _unit_form(mesh: ShellMesh, shape: Form) -> PackedVector3Array:
	if mesh.unit_forms.has(shape):
		return mesh.unit_forms[shape]
	var points := PackedVector3Array()
	for u in mesh.rest:
		match shape:
			Form.WALL:
				# A superellipsoid: square-ish edges, by the rest direction's parts raised to a power.
				var e := WALL_SQUARENESS
				points.append(Vector3(signf(u.x) * pow(absf(u.x), e) * WALL_PROPORTIONS.x,
					signf(u.y) * pow(absf(u.y), e) * WALL_PROPORTIONS.y,
					signf(u.z) * pow(absf(u.z), e) * WALL_PROPORTIONS.z))
			_:
				points.append(u)
	var scale := pow(1.0 / _volume_of(points, mesh.tris), 1.0 / 3.0)
	var half := Vector3.ZERO
	for k in points.size():
		points[k] *= scale
		half = half.max(points[k].abs())
	mesh.unit_forms[shape] = points
	mesh.unit_half[shape] = half
	return points


## A footed wall's points holding 1 m³ in `mesh` (see WALL_FOOT_FLARE): a plain wall's, as tall and as
## wide, widened towards its bottom and narrowed towards its top, then made thinner to hold the same
## water. (_foot_widths() takes the finest mesh's thinning, set by _mesh_of(): while working this one's
## out, it uses none, then this one's.)
static func _footed_wall_form(mesh: ShellMesh) -> PackedVector3Array:
	if not mesh.footed_wall.is_empty():
		return mesh.footed_wall
	var plain := _unit_form(mesh, Form.WALL)
	var half: Vector3 = mesh.unit_half[Form.WALL]
	var kept_thin := _foot_thin
	_foot_thin = 1.0
	var points := PackedVector3Array()
	for p in plain:
		var widths := _foot_widths(p.y / half.y, 1.0)
		points.append(Vector3(p.x * widths.x, p.y, p.z * widths.y))
	_foot_thin = kept_thin
	# (The plain wall holds 1 m³; its thickness alone scales what it holds.)
	mesh.foot_thin = 1.0 / _volume_of(points, mesh.tris)
	for k in points.size():
		points[k].z *= mesh.foot_thin
	mesh.footed_wall = points
	return points

#endregion
