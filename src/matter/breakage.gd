class_name Breakage
extends Node
## Breaks and deforms matter under blows. Every blow to matter is an Impact: a rock knocking into
## the ground or another rock (sent by Rock, see knock()), a blast (blast()), and later the blows
## of other kinds of magic (strike(), strike_ground()). What a blow does depends on how much of
## its energy the matter takes and on the matter itself (MatterMechanics: soil, stone, dressed
## stone, cliff rock):
##
## - Sharing a knock: of two things knocking together, the one that gives more takes more of the
##   energy the knock spends. A clod of soil thrown at stone takes most of it; a stone thrown at
##   soil leaves most of it to the ground, which gives more than a loose rock of the same matter.
## - A rock compares its share, per kilogram, with its strength: its matter's, lower for a bigger
##   rock (bigger flaws), times its own flaws (Rock.flaw), lower for the cracks of earlier blows
##   (Rock.wear). A long rock struck across its length snaps far sooner. From the weakest blow to
##   the hardest it then: takes nothing; cracks (it is weaker next time), with a dent where it was
##   struck if the blow crushes enough of it to show; splits in two (across its length if it is
##   long, along the blow if it is compact); shatters into more pieces the harder the blow and
##   the more brittle it is, smaller where it was struck. A rock breaking under another hardly
##   slows it: the striker goes through.
## - The ground's share crushes a crater, deep in soil, shallow in stone, none in bedrock, with a
##   rim of what it pushed aside. A hard enough blow to something standing out of the ground (a
##   column, a cover wall, a step, a spire, a boulder: see VoxelTerrain.find_outcrop()) snaps it
##   where it was struck instead, the way a rock breaks: when the part above takes more than its
##   strength per kilogram, far sooner for something tall and thin struck from the side. That part
##   becomes a rock, thrown by the blow (and broken too if the blow was much more than it takes).
##
## Matter is kept: the fragments share out the rock's mass exactly, and dents and craters pile what
## they push aside around them. Fragments are Rocks of kind &"fragment": they can be grabbed,
## thrown, broken again and settle into the ground. A rock held when it breaks leaves its holder
## holding its biggest piece (PhysicalObject.successor).
##
## Cost: weak blows are dismissed after a few multiplications. The real work (cutting fragments,
## building their meshes, denting) is queued and done one step at a time, within BUDGET_MS per
## physics frame. Dust and sounds are sent at once, so the fragments arriving a frame or two later
## come out of the dust.

## What a blow did to a rock, from nothing to the worst.
enum Outcome { NONE, CRACK, DENT, SPLIT, SHATTER }

## Blows spending less energy than this (J) are ignored without a look.
const MIN_ENERGY := 150.0
## How much more the ground gives than a loose rock of the same matter (it isn't held together
## on every side), so how much more of a knock it takes.
const GROUND_GIVE := 2.0
## A rock's strength against its size s (m): times (s / 1 m) ^ -SIZE_EFFECT.
const SIZE_EFFECT := 0.35
## A long rock struck across its length snaps when its share reaches its strength times
## (length / width) ^ -SNAP_EXPONENT, and never lower than MIN_SNAP times its strength.
const SNAP_EXPONENT := 1.2
const MIN_SNAP := 0.25
## A blow above CRACK_AT of a rock's strength cracks it: its wear grows by WEAR_GAIN for each
## strength beyond that, up to MAX_WEAR (it is then that much weaker).
const CRACK_AT := 0.3
const WEAR_GAIN := 0.45
const MAX_WEAR := 0.5
## A blow past a rock's strength splits it; past SHATTER_AT times its strength it shatters.
const SHATTER_AT := 1.2
## A shatter makes at most MAX_FRAGMENTS pieces, none holding less than MIN_FRAGMENT_VOLUME (m³).
const MAX_FRAGMENTS := 8
const MIN_FRAGMENT_VOLUME := 0.03
## Fragments may go past World's fragment limit by this many for a moment (the oldest settle back
## into the ground one per frame).
const FRAGMENT_SLACK := 6
## Share of the energy a breaking rock takes that throws its pieces apart (more for brittle rock),
## and the fastest they fly apart (m/s).
const SCATTER_SHARE := 0.1
const MAX_SCATTER_SPEED := 6.0
## How much of the speed a striker lost in a knock it gets back when what it struck splits or
## shatters under it.
const GO_THROUGH_SPLIT := 0.35
const GO_THROUGH_SHATTER := 0.6
## Blows to the ground spending at least this (J) may snap what stands out of it there.
const SNAP_ENERGY := 12000.0
## Share of a blow's energy that throws a part it snapped off.
const SNAP_PUSH := 0.25
## Seconds a new fragment holds together, so one blow doesn't break it twice.
const FRAGMENT_SETTLE_TIME := 0.35
## Share of a blow's energy spent crushing a dent or a crater (the rest goes into the knock: its
## sound, heat, the shake of the ground).
const CRUSH_SHARE := 0.3
## A dent's depth for its radius.
const DENT_ASPECT := 0.45
## Shallowest dent made in a rock (m, or this share of its grid spacing if that is more): below
## it, it wouldn't show.
const MIN_DENT := 0.03
const MIN_DENT_SHARE := 0.35
## A dent never goes through a wall (the struck matter, measured along the blow): it leaves at
## least WALL_SKIN grid steps of it. A blow that would dent deeper cracks the rock (dented as deep
## as the wall allows) or, BREAK_THROUGH times too deep or more, breaks it where it was struck.
const WALL_SKIN := 1.25
const BREAK_THROUGH := 2.0
## Craters: none shallower than MIN_CRATER_DEPTH (m), none narrower than MIN_CRATER_RADIUS (m),
## none deeper than MAX_CRATER_DEPTH (m).
const MIN_CRATER_DEPTH := 0.04
const MIN_CRATER_RADIUS := 0.25
const MAX_CRATER_DEPTH := 1.0
## Most time (ms) spent on queued work per physics frame (at least one step is always done).
const BUDGET_MS := 4.0

var world: World
## The longest a single step of queued work took (ms), and the most spent in one frame (ms),
## since the last reset (for the tests and for tuning).
var longest_step_ms := 0.0
var longest_frame_ms := 0.0

var _jobs: Array[_Job] = []
var _frame_usec := 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	# Before the rocks (-1): the queue goes on from the start of each frame.
	process_physics_priority = -2
	_rng.randomize()


func setup(owner_world: World) -> void:
	world = owner_world
	world.reset_performed.connect(_on_reset)


func _physics_process(_delta: float) -> void:
	_frame_usec = 0
	_run_jobs()


## True while work is queued (fragments still being cut, dents still to make).
func is_busy() -> bool:
	return not _jobs.is_empty()


#region Blows

## A rock knocked into `other` (the terrain, a structure, another rock): sent by Rock from the
## rock that struck. `blow` holds where ("at", world), the contact's normal (from `other` to the
## rock), the closing speed (m/s), the energy the knock spent (J) and the contact's spread (m).
## The energy is shared between the two (see the class description).
func knock(rock: Rock, other: Node, blow: Dictionary) -> void:
	var energy: float = blow["energy"]
	var at: Vector3 = blow["at"]
	var normal: Vector3 = blow["normal"]
	var spread: float = blow["spread"]
	var speed: float = blow["speed"]
	var other_rock := other as Rock
	if other_rock != null and other_rock.is_on_ground():
		# Struck from above while it lies on the ground, it can't get out of the way: it is crushed
		# between the two, as if it were as heavy as the ground (the physics step only sees it pushed).
		var pinned := clampf(normal.dot(Vector3.UP), 0.0, 1.0)
		var free := rock.mass * other_rock.mass / (rock.mass + other_rock.mass)
		energy = maxf(energy, 0.5 * lerpf(free, rock.mass, pinned) * speed * speed)
	if energy < MIN_ENERGY:
		return
	var own_give := 1.0 / rock.get_mechanics().hardness
	var other_give := 0.0
	var ground_material := TerrainMaterials.AIR
	var terrain := world.terrain
	if other_rock != null:
		other_give = 1.0 / other_rock.get_mechanics().hardness
	else:
		if terrain != null and other.get_parent() == terrain:
			ground_material = _ground_material(at, -normal)
		other_give = GROUND_GIVE / MatterMechanics.of(ground_material if ground_material != TerrainMaterials.AIR else TerrainMaterials.STONE).hardness
	var own_share := own_give / (own_give + other_give)
	strike(rock, Impact.create(energy * own_share, at, normal, spread, other))
	if other_rock != null:
		var outcome := strike(other_rock, Impact.create(energy * (1.0 - own_share), at, -normal, spread, rock))
		if outcome >= Outcome.SPLIT and not rock.is_breaking():
			_go_through(rock, normal, GO_THROUGH_SHATTER if outcome == Outcome.SHATTER else GO_THROUGH_SPLIT)
	elif ground_material != TerrainMaterials.AIR:
		var outcome := strike_ground(Impact.create(energy * (1.0 - own_share), at, -normal, spread, rock), ground_material)
		if outcome >= Outcome.SPLIT and not rock.is_breaking():
			_go_through(rock, normal, GO_THROUGH_SPLIT)


## A blow to a rock: what it does to it (see the class description). Returns the Outcome.
func strike(rock: Rock, impact: Impact) -> Outcome:
	if rock == null or not rock.can_break() or impact.energy < MIN_ENERGY * 0.5:
		return Outcome.NONE
	var strength := strength_of(rock)
	if not is_finite(strength):
		return Outcome.NONE
	var ratio := impact.energy / maxf(rock.mass, 0.1) / maxf(strength, 0.001)
	if ratio < CRACK_AT * MIN_SNAP:
		return Outcome.NONE # Not even a long rock would feel it.
	var piece := rock.get_piece()
	if piece == null:
		return Outcome.NONE
	var mechanics := piece.get_mechanics()
	# A long rock struck across its length snaps like a beam.
	var shape := Fracture.shape_of(piece)
	var half: Vector3 = shape["half"]
	var long_axis := (rock.global_basis * (shape["axes"] as Basis).x).normalized()
	var across := impact.direction.cross(long_axis).length()
	var snap := lerpf(1.0, maxf(pow(half.x / maxf(half.y, 0.01), -SNAP_EXPONENT), MIN_SNAP), across)
	var snap_ratio := ratio / snap
	var room := _fragment_room()
	var smallest := Fracture.min_fragment_volume(piece.grid.spacing, MIN_FRAGMENT_VOLUME)
	if ratio >= SHATTER_AT and room >= 3:
		var count := roundi(2.0 + (ratio - 1.0) * (2.0 + 6.0 * mechanics.brittleness))
		count = mini(mini(count, MAX_FRAGMENTS), mini(room, int(piece.volume / smallest)))
		if count >= 3:
			_break(rock, impact, count, mechanics)
			return Outcome.SHATTER
	if (ratio >= 1.0 or snap_ratio >= 1.0) and piece.volume >= 2.0 * smallest:
		_break(rock, impact, 2, mechanics)
		return Outcome.SPLIT
	# It holds: cracked, and dented where it was struck.
	var cracked := maxf(ratio, snap_ratio * 0.7)
	if cracked > CRACK_AT:
		rock.wear = minf(rock.wear + WEAR_GAIN * (cracked - CRACK_AT), MAX_WEAR)
	var dented := _dent_rock(rock, impact, mechanics)
	if dented != Outcome.NONE:
		return dented
	return Outcome.CRACK if cracked > CRACK_AT else Outcome.NONE


## How much energy per kilogram (J/kg) a blow must give the rock now to break it: its matter's
## strength, for its size, times its flaws, less its cracks (INF if it can't break).
func strength_of(rock: Rock) -> float:
	var mechanics := rock.get_mechanics()
	if not is_finite(mechanics.strength):
		return INF
	var size := pow(rock.piece.volume, 1.0 / 3.0) if rock.piece != null else rock.size * 0.85
	return mechanics.strength * pow(clampf(size, 0.2, 8.0), -SIZE_EFFECT) * rock.flaw * (1.0 - rock.wear)


## A blow to the ground (the terrain): it snaps what stands out of the ground there if it is hard
## enough (SPLIT, or SHATTER when what snapped breaks too), or else crushes a crater (DENT; none
## in bedrock), with a rim of what it pushed aside. `material` is what the ground is made of there
## (looked up if not given).
func strike_ground(impact: Impact, material: int = TerrainMaterials.AIR) -> Outcome:
	var terrain := world.terrain if world != null else null
	if terrain == null or impact.energy < MIN_ENERGY * 0.5:
		return Outcome.NONE
	if material == TerrainMaterials.AIR:
		material = _ground_material(impact.position, impact.direction)
		if material == TerrainMaterials.AIR:
			return Outcome.NONE
	var mechanics := MatterMechanics.of(material)
	if not is_finite(mechanics.crush):
		return Outcome.NONE
	if impact.energy >= SNAP_ENERGY:
		var snapped := _snap(impact, mechanics)
		if snapped != Outcome.NONE:
			return snapped
	var volume := impact.energy * CRUSH_SHARE / mechanics.crush
	var dent := _dent_size(volume, maxf(impact.radius, MIN_CRATER_RADIUS))
	if dent.y < MIN_CRATER_DEPTH:
		return Outcome.NONE
	dent.y = minf(dent.y, MAX_CRATER_DEPTH)
	# A crater still waiting nearby takes this blow too.
	for queued in _jobs:
		var crater := queued as _GroundDentJob
		if crater != null and crater.at.distance_to(impact.position) < maxf(crater.radius, dent.x):
			var merged := _dent_size(crater.volume() + volume, maxf(crater.radius, dent.x))
			crater.radius = merged.x
			crater.depth = minf(merged.y, MAX_CRATER_DEPTH)
			return Outcome.DENT
	var job := _GroundDentJob.new()
	job.at = impact.position
	job.into = impact.direction
	job.radius = dent.x
	job.depth = dent.y
	_jobs.append(job)
	world.emit_effect(&"ground_dented", impact.position, {
		"radius": dent.x,
		"depth": dent.y,
		"material": material,
		"normal": -impact.direction,
	})
	_run_jobs()
	return Outcome.DENT


## A blast of `energy` J at `center`, reaching `radius` m (an explosion, a shockwave): each rock in
## reach takes the share of it its size catches (less, further away) and is thrown back by part
## of it, and the ground under the blast is cratered by what reaches it. It does nothing to
## characters: the Hits a blast deals are the caller's to give.
func blast(center: Vector3, energy: float, radius: float, source: Node = null) -> void:
	if world == null or energy <= 0.0 or radius <= 0.0:
		return
	var space := world.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, center)
	query.collision_mask = PhysicsLayers.OBJECTS
	for found in space.intersect_shape(query, 64):
		var rock := found["collider"] as Rock
		if rock == null or rock.is_dissolving() or rock.is_emerging():
			continue
		var away := rock.global_position - center
		var direction := away.normalized() if away.length_squared() > 1e-6 else Vector3.UP
		var distance := maxf(away.length() - rock.get_radius(), 0.25)
		if distance > radius:
			continue
		# The share of the blast its size catches: its cross-section over the sphere at that distance.
		var caught := clampf(rock.get_radius() * rock.get_radius() / (4.0 * distance * distance), 0.0, 0.5) * (1.0 - distance / radius)
		var share := energy * caught
		rock.shove(direction * sqrt(maxf(share, 0.0) * rock.mass))
		var impact := Impact.create(share * 0.5, rock.global_position - direction * rock.get_radius(), direction, rock.get_radius() * 0.5, source)
		impact.tags.append(&"blast")
		strike(rock, impact)
	# The ground under it.
	var ray := PhysicsRayQueryParameters3D.create(center, center + Vector3.DOWN * radius, PhysicsLayers.WORLD)
	var hit := space.intersect_ray(ray)
	if not hit.is_empty():
		var height := center.distance_to(hit["position"])
		var reach := 1.0 - height / radius
		var impact := Impact.create(energy * 0.5 * reach * reach, hit["position"], -(hit["normal"] as Vector3), radius * 0.3 * reach, source)
		impact.tags.append(&"blast")
		strike_ground(impact)

#endregion

#region Deciding

## Snaps off what stands out of the ground where `impact` struck, if the blow is enough: the part
## above where it was struck, like a long rock breaking. Returns the outcome (NONE if it holds or
## nothing stands out there).
func _snap(impact: Impact, ground: MatterMechanics) -> Outcome:
	var terrain := world.terrain
	# Nothing heavier than this could snap, even at the weakest.
	var heaviest := impact.energy / maxf(ground.strength * MIN_SNAP * 0.3, 1.0)
	var outcrop := terrain.find_outcrop(impact.position, -impact.direction, heaviest)
	if outcrop == null:
		return Outcome.NONE
	var grid := terrain.grid
	var cut := terrain.recut_outcrop(outcrop, roundi((impact.position.y - grid.origin.y) / grid.spacing) - 1)
	if cut == null or cut.mass <= 0.0:
		return Outcome.NONE
	var mechanics := MatterMechanics.of(cut.main_material)
	if not is_finite(mechanics.strength):
		return Outcome.NONE
	var strength := mechanics.strength * pow(clampf(pow(cut.volume, 1.0 / 3.0), 0.2, 8.0), -SIZE_EFFECT)
	# Standing out of the ground, it bends like a long rock held at one end: the taller it is for
	# its width, the sooner a blow from the side snaps it.
	var tall := (cut.top_height - cut.cut_height) / maxf(maxf(cut.footprint.x, cut.footprint.y), grid.spacing)
	var across := impact.direction.cross(Vector3.UP).length()
	var snap := lerpf(1.0, clampf(pow(maxf(tall, 1.0), -SNAP_EXPONENT), MIN_SNAP, 1.0), across)
	var ratio := impact.energy / cut.mass / maxf(strength, 0.001)
	if ratio < snap:
		return Outcome.NONE
	var job := _SnapJob.new()
	job.outcrop = cut
	job.impact = impact
	job.ratio = ratio
	_jobs.append(job)
	world.emit_effect(&"rock_broke", impact.position, {
		"mode": &"snap",
		"pieces": 1,
		"mass": cut.mass,
		"radius": maxf(cut.footprint.x, cut.footprint.y) * 0.5,
		"material": cut.main_material,
		"energy": impact.energy,
		"ground": true,
	})
	_run_jobs()
	return Outcome.SHATTER if ratio >= SHATTER_AT else Outcome.SPLIT


## The rock is breaking into `count` pieces: it is marked and the work is queued.
func _break(rock: Rock, impact: Impact, count: int, mechanics: MatterMechanics) -> void:
	rock.begin_breaking()
	var piece := rock.piece
	var to_piece := rock.global_transform.affine_inverse()
	var job := _FractureJob.new()
	job.rock = rock
	job.count = count
	job.mechanics = mechanics
	job.energy = impact.energy
	job.focus = to_piece * impact.position + piece.center
	job.into = (rock.global_basis.inverse() * impact.direction).normalized()
	job.holder = rock.holder
	job.rng.seed = _rng.randi()
	_jobs.append(job)
	world.emit_effect(&"rock_broke", impact.position, {
		"mode": &"split" if count == 2 else &"shatter",
		"pieces": count,
		"mass": rock.mass,
		"radius": rock.get_radius(),
		"material": mechanics.material,
		"energy": impact.energy,
		"ground": rock.is_on_ground() or impact.source == null or not (impact.source is Rock),
	})
	_run_jobs()


## Dents the rock where it was struck if the blow crushes enough of it to show. Where the struck
## matter is too thin for the dent (a wall), it is dented as deep as it can be and cracked, or
## broken where it was struck if the dent would go far deeper than that. Returns DENT, CRACK,
## SPLIT or SHATTER, or NONE if the blow leaves no mark.
func _dent_rock(rock: Rock, impact: Impact, mechanics: MatterMechanics) -> Outcome:
	var piece := rock.piece
	if piece == null or not is_finite(mechanics.crush):
		return Outcome.NONE
	var volume := impact.energy * CRUSH_SHARE / mechanics.crush
	var dent := _dent_size(volume, impact.radius)
	# A dent is no wider than half the rock nor deeper than a third of it.
	dent.x = minf(dent.x, rock.get_radius())
	var wanted := volume / (0.5 * PI * dent.x * dent.x)
	dent.y = minf(wanted, rock.size * 0.33)
	var s := piece.grid.spacing
	var least := maxf(MIN_DENT, MIN_DENT_SHARE * s)
	if dent.y < least:
		return Outcome.NONE
	for queued in _jobs:
		var other := queued as _RockDentJob
		if other != null and other.rock == rock:
			return Outcome.NONE # One dent at a time.
	var to_piece := rock.global_transform.affine_inverse()
	var at := to_piece * impact.position + piece.center
	var into := (rock.global_basis.inverse() * impact.direction).normalized()
	# How thick the struck matter is along the blow, as far as the dent could reach.
	var reach := dent.x * Fracture.RIM_REACH + s
	var under := Fracture.matter_under(piece.grid, at, into, reach)
	var max_along := INF
	if under.y >= 0.0 and under.y < reach:
		max_along = under.x + under.y + s
		var room := under.y - WALL_SKIN * s
		if dent.y > room:
			var through := wanted / maxf(room, 0.001)
			if through >= BREAK_THROUGH:
				return _break_through(rock, impact, mechanics, through)
			rock.wear = minf(rock.wear + WEAR_GAIN * (through - 1.0), MAX_WEAR)
			dent.y = room
			if dent.y < least:
				return Outcome.CRACK
	var job := _RockDentJob.new()
	job.rock = rock
	job.at = at
	job.into = into
	job.radius = dent.x
	job.depth = dent.y
	job.max_along = max_along
	_jobs.append(job)
	world.emit_effect(&"rock_dented", impact.position, {
		"radius": dent.x,
		"depth": dent.y,
		"material": mechanics.material,
		"mass": rock.mass,
		"normal": -impact.direction,
	})
	_run_jobs()
	return Outcome.DENT


## A blow that would have dented `through` times deeper than the struck wall leaves room for
## breaks the rock where it was struck: in two, or into more pieces the further past
## BREAK_THROUGH it is (more for brittle matter). A rock too small to break is only cracked.
func _break_through(rock: Rock, impact: Impact, mechanics: MatterMechanics, through: float) -> Outcome:
	var piece := rock.piece
	var smallest := Fracture.min_fragment_volume(piece.grid.spacing, MIN_FRAGMENT_VOLUME)
	if piece.volume < 2.0 * smallest:
		rock.wear = MAX_WEAR
		return Outcome.CRACK
	var count := 2
	var room := _fragment_room()
	if room >= 3:
		count = 2 + roundi((through / BREAK_THROUGH - 1.0) * (1.0 + 3.0 * mechanics.brittleness))
		count = maxi(mini(mini(count, MAX_FRAGMENTS), mini(room, int(piece.volume / smallest))), 2)
	_break(rock, impact, count, mechanics)
	return Outcome.SHATTER if count >= 3 else Outcome.SPLIT


## The radius and depth (m) of a round dent holding `volume` m³ (a paraboloid bowl), at least
## `least_radius` wide.
func _dent_size(volume: float, least_radius: float) -> Vector2:
	var radius := maxf(pow(maxf(volume, 0.0) / (0.5 * PI * DENT_ASPECT), 1.0 / 3.0), least_radius)
	radius = maxf(radius, 0.01)
	return Vector2(radius, volume / (0.5 * PI * radius * radius))


## What the ground is made of at a point on its surface (`into` points into it).
func _ground_material(at: Vector3, into: Vector3) -> int:
	var terrain := world.terrain
	if terrain == null:
		return TerrainMaterials.AIR
	for depth: float in [0.12, 0.3]:
		var kind := terrain.material_at(at + into * depth)
		if kind != TerrainMaterials.AIR:
			return kind
	return TerrainMaterials.AIR


## How many fragments a shatter may make now: fewer when there are already many about.
func _fragment_room() -> int:
	var limit: int = World.OBJECT_LIMITS.get(&"fragment", 30)
	var pending := 0
	for job in _jobs:
		var fracture := job as _FractureJob
		if fracture != null:
			pending += fracture.count
	return clampi(limit + FRAGMENT_SLACK - world.count_objects(&"fragment") - pending, 2, MAX_FRAGMENTS)


## The striker gets back `share` of the speed it lost knocking into a rock that gave way under it.
func _go_through(rock: Rock, normal: Vector3, share: float) -> void:
	var before := rock.get_recent_velocity_along(normal)
	var lost := before.dot(-normal) - rock.linear_velocity.dot(-normal)
	if lost > 0.0:
		rock.linear_velocity += -normal * lost * share

#endregion

#region The queued work

## Runs queued work, oldest first, until this frame's budget is spent.
func _run_jobs() -> void:
	var budget := int(BUDGET_MS * 1000.0)
	while not _jobs.is_empty() and _frame_usec < budget:
		var start := Time.get_ticks_usec()
		var job := _jobs[0]
		var done := job.step(self)
		if done:
			_jobs.remove_at(0)
		var spent := Time.get_ticks_usec() - start
		_frame_usec += spent
		longest_step_ms = maxf(longest_step_ms, spent / 1000.0)
		longest_frame_ms = maxf(longest_frame_ms, _frame_usec / 1000.0)


func _on_reset() -> void:
	_jobs.clear()
	longest_step_ms = 0.0
	longest_frame_ms = 0.0


## Some queued work, done a step at a time.
class _Job:
	## Does the next step. True when the job is done.
	func step(_breakage: Breakage) -> bool:
		return true


## Cutting a rock into fragments: plan the cut, build each fragment and its mesh, then swap the
## rock for them.
class _FractureJob extends _Job:
	var rock: Rock
	var count := 2
	var mechanics: MatterMechanics
	var energy := 0.0
	## Where it was struck and the way the blow went, in the piece's frame.
	var focus := Vector3.ZERO
	var into := Vector3.DOWN
	var holder: GameCharacter
	var rng := RandomNumberGenerator.new()
	var plan: Fracture.Plan
	var fragments: Array[TerrainPiece] = []
	var built: Array[bool] = []
	var _next := 0
	var _meshing := false
	var _split_normal := Vector3.ZERO

	func step(breakage: Breakage) -> bool:
		if not is_instance_valid(rock) or rock.is_queued_for_deletion() or rock.is_dissolving():
			return true
		if plan == null:
			plan = _make_plan()
			if plan == null:
				rock.cancel_breaking() # It won't come apart after all: it only cracks.
				rock.wear = Breakage.MAX_WEAR
				return true
			fragments.resize(plan.count())
			built.resize(plan.count())
			return false
		if _next < plan.count():
			if not _meshing:
				fragments[_next] = Fracture.build_fragment(plan, _next)
				_meshing = true
			else:
				built[_next] = fragments[_next].build_mesh()
				_meshing = false
				_next += 1
			return false
		breakage._swap(self)
		return true

	func _make_plan() -> Fracture.Plan:
		var piece := rock.piece
		var roughness := mechanics.roughness
		var smallest := Fracture.min_fragment_volume(piece.grid.spacing, Breakage.MIN_FRAGMENT_VOLUME)
		if count >= 3:
			var shattered := Fracture.plan_shatter(piece, count, focus, roughness, mechanics.grain, smallest, rng)
			if shattered != null:
				return shattered
		var shape := Fracture.shape_of(piece)
		var axes: Basis = shape["axes"]
		var half: Vector3 = shape["half"]
		var center: Vector3 = shape["center"]
		# A long rock snaps across its length, through the blow; a compact one splits along the
		# blow, through where it was struck.
		var long := axes.x
		var across := long - into * long.dot(into)
		var normal: Vector3
		var through := 1.0
		if half.x > 1.4 * half.y and across.length() > 0.3:
			normal = across.normalized()
			through = 0.5 # Between where it was struck and its middle.
		else:
			normal = into.cross(long)
			if normal.length_squared() < 0.01:
				normal = into.cross(axes.y)
			normal = normal.normalized()
		if mechanics.grain > 0.5:
			normal = _nearest_axis(axes, normal) # Dressed stone splits square.
		else:
			var tilt := deg_to_rad(12.0) * (1.0 - mechanics.grain)
			var side := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
			normal = normal.rotated(side, rng.randf_range(-tilt, tilt)).normalized()
		var extent := absf(half.x * axes.x.dot(normal)) + absf(half.y * axes.y.dot(normal)) + absf(half.z * axes.z.dot(normal))
		var offset := clampf((focus - center).dot(normal) * through, -0.45 * extent, 0.45 * extent)
		_split_normal = normal
		var split := Fracture.plan_split(piece, center + normal * offset, normal, roughness, smallest, rng)
		if split == null and absf(offset) > 0.001:
			split = Fracture.plan_split(piece, center, normal, roughness, smallest, rng)
		return split

	static func _nearest_axis(axes: Basis, direction: Vector3) -> Vector3:
		var best := axes.x
		for axis: Vector3 in [axes.x, axes.y, axes.z]:
			if absf(axis.dot(direction)) > absf(best.dot(direction)):
				best = axis
		return best * signf(best.dot(direction)) if best.dot(direction) != 0.0 else best


## Denting a rock: press its piece, rebuild its mesh, show it.
class _RockDentJob extends _Job:
	var rock: Rock
	## Where and which way, in the piece's frame.
	var at := Vector3.ZERO
	var into := Vector3.DOWN
	var radius := 0.1
	var depth := 0.05
	## How far along `into` it may change the piece (past the struck wall, nothing).
	var max_along := INF
	var _pressed := false

	func step(_breakage: Breakage) -> bool:
		if not is_instance_valid(rock) or rock.is_breaking() or rock.piece == null:
			return true
		if not _pressed:
			var result := Fracture.press_loose(rock.piece.grid, at, into, radius, depth, max_along)
			if (result["changed"] as PackedInt32Array).is_empty():
				return true
			rock.piece.grid_changed()
			_pressed = true
			return false
		if rock.piece.build_mesh():
			rock.reshape()
		return true


## Snapping off what stands out of the ground: it is cut free where it was struck and becomes a
## rock, thrown by the blow, and broken too if the blow was much more than it takes.
class _SnapJob extends _Job:
	var outcrop: TerrainOutcrop
	var impact: Impact
	var ratio := 1.0

	func step(breakage: Breakage) -> bool:
		var world := breakage.world
		var piece := world.terrain.sever(outcrop) # Null if the terrain changed since.
		if piece == null:
			return true
		var rock := Rock.new()
		rock.build_from_piece(piece)
		rock.position = piece.center
		world.spawn(rock, rock.kind)
		rock.reset_physics_interpolation()
		world.lift_water_with(rock)
		var push := sqrt(2.0 * rock.mass * impact.energy * Breakage.SNAP_PUSH)
		rock.apply_impulse(impact.direction * push, impact.position - rock.global_position)
		world.emit_effect(&"terrain_broke_off", Vector3(outcrop.center.x, outcrop.cut_height, outcrop.center.z), {"radius": maxf(outcrop.footprint.x, outcrop.footprint.y) * 0.5, "mass": piece.mass})
		if ratio >= Breakage.SHATTER_AT:
			breakage.strike(rock, Impact.create(impact.energy * (1.0 - Breakage.SNAP_PUSH), impact.position, impact.direction, impact.radius, impact.source))
		return true


## Cratering the ground.
class _GroundDentJob extends _Job:
	var at := Vector3.ZERO
	var into := Vector3.DOWN
	var radius := 0.3
	var depth := 0.05

	func volume() -> float:
		return 0.5 * PI * radius * radius * depth

	func step(breakage: Breakage) -> bool:
		if breakage.world != null and breakage.world.terrain != null:
			breakage.world.terrain.dent(at, into, radius, depth)
		return true


## The rock's fragments are ready: put them where its matter was, moving as it moved and flying
## apart from where it was struck, and take the rock away.
func _swap(job: _FractureJob) -> void:
	var rock := job.rock
	var parent := rock.piece
	var plan := job.plan
	var total_volume := 0.0
	var total_mass := 0.0
	for k in plan.count():
		total_volume += plan.volumes[k]
		total_mass += plan.masses[k]
	# Each fragment's share of the rock's volume and mass; a fragment that came out with no
	# surface (a sliver) leaves its matter to the biggest.
	var biggest := -1
	for k in plan.count():
		if job.built[k] and (biggest < 0 or plan.volumes[k] > plan.volumes[biggest]):
			biggest = k
	if biggest < 0:
		rock.cancel_breaking()
		return
	var lost_volume := 0.0
	var lost_mass := 0.0
	for k in plan.count():
		var fragment := job.fragments[k]
		fragment.volume = parent.volume * plan.volumes[k] / maxf(total_volume, 1e-9)
		fragment.mass = rock.get_matter_mass() * plan.masses[k] / maxf(total_mass, 1e-9) # Its water splashes out.
		if not job.built[k]:
			lost_volume += fragment.volume
			lost_mass += fragment.mass
	job.fragments[biggest].volume += lost_volume
	job.fragments[biggest].mass += lost_mass
	# How fast they fly apart: a share of the energy the rock took.
	var scatter := minf(sqrt(2.0 * job.energy * SCATTER_SHARE * (0.5 + job.mechanics.brittleness) / maxf(rock.mass, 0.1)), MAX_SCATTER_SPEED)
	var xform := rock.global_transform
	var velocity := rock.linear_velocity
	var spin := rock.angular_velocity
	var struck := xform * (job.focus - parent.center)
	var split_normal := xform.basis * job._split_normal
	var spawned: Array[Rock] = []
	var pushes: Array[Vector3] = []
	var momentum := Vector3.ZERO
	var mass := 0.0
	for k in plan.count():
		if not job.built[k]:
			continue
		var fragment := job.fragments[k]
		var piece_rock := Rock.new()
		piece_rock.kind = &"fragment"
		piece_rock.build_from_piece(fragment)
		piece_rock.transform = Transform3D(xform.basis, xform * (fragment.center - parent.center))
		piece_rock.wear = rock.wear * 0.5
		piece_rock.hold_together(FRAGMENT_SETTLE_TIME)
		var away := piece_rock.transform.origin - struck
		if plan.count() == 2 and split_normal != Vector3.ZERO:
			away = split_normal * signf(away.dot(split_normal)) + away.normalized() * 0.3
		var push := away.normalized() * scatter * job.rng.randf_range(0.7, 1.2) if away.length_squared() > 1e-6 else Vector3.ZERO
		spawned.append(piece_rock)
		pushes.append(push)
		momentum += push * piece_rock.mass
		mass += piece_rock.mass
	# Flying apart doesn't move their common centre: the pushes add up to nothing.
	var drift := momentum / maxf(mass, 0.1)
	var largest: Rock = null
	for k in spawned.size():
		var piece_rock := spawned[k]
		world.spawn(piece_rock, piece_rock.kind)
		var offset := piece_rock.global_position - xform.origin
		piece_rock.linear_velocity = velocity + spin.cross(offset) + pushes[k] - drift
		piece_rock.angular_velocity = spin + Vector3(job.rng.randf_range(-1.0, 1.0), job.rng.randf_range(-1.0, 1.0), job.rng.randf_range(-1.0, 1.0)) * scatter / maxf(piece_rock.size, 0.2) * 0.5
		piece_rock.reset_physics_interpolation()
		if largest == null or piece_rock.mass > largest.mass:
			largest = piece_rock
	rock.successor = largest
	if largest != null and job.holder != null and is_instance_valid(job.holder) and rock.holder == job.holder:
		largest.grab(job.holder)
	rock.holder = null
	rock.queue_free()

#endregion
