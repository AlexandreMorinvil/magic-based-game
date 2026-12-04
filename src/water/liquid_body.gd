class_name LiquidBody
extends Node3D
## A body of water in the air: water held up by magic, a slug of water thrown, water pouring out of
## a rock's hollow. It is not one rigid ball but a small cloud of parcels: 4 to 32 points, each
## carrying a share of its water, held together the way water holds together:
## - Cohesion: each pair of parcels near each other is pulled back towards a rest distance, as
##   surface tension does, hardest halfway to a break distance and less from there, so the most
##   stretched link gives way first (a neck). Stretched past the break distance, the pair stops
##   pulling: the link breaks.
## - Pressure: parcels closer than the rest distance push apart, so the water keeps its size.
## - Viscosity: each parcel's velocity is evened out a little with its neighbours', so a stream
##   stays a stream instead of turning to spray at once.
## So the water stretches, necks and splits. Every few frames it looks for the groups of parcels
## still linked together: a group that came apart becomes a body of its own, and a lone small
## parcel becomes a drop (WaterDrops). Bodies whose parcels touch merge again (Liquids).
##
## Every parcel lands on its own, where water comes to rest: on a floor (the terrain's matter,
## sampled from its grid, facing up), in the water lying on the terrain, or over a rock's hollow.
## It gives its water to the water lying on the terrain there (WaterField.add()), or to the hollow
## (WaterPocket), and leaves the body. A pour lands as a continuous series of small splashes.
## Anything else it touches (a wall, an overhang, a rock's side or top, a character: one ray per
## parcel, only while something is near the body) it doesn't land on: it touches it (_touch()).
## What of its speed went into the surface spreads out along it, away from the middle of the water
## (a slug thrown at a wall splats), it clings a little, and it slides down along the surface,
## slowed by it, until it reaches a floor, or drips off an overhang. Held water touches the ground
## too, without landing: nothing strips water from its holder (water bending is precise: what the
## bender holds is only lost when the control lets it go). Parcels flying into a character hit it,
## from their momentum (as a PhysicalObject does), then run off it.
##
## Free water hitting something hard throws spray: a share of each parcel's water, more the harder
## it hit, leaves as drops (WaterDrops) flung off the surface (_spray()). The parcels of one body
## that hit within IMPACT_WINDOW make one splash (an effect and a sound, through Liquids.splash()),
## not one per parcel.
##
## Its water is never lost: World counts it (total_water_volume(), through Liquids), and the
## arena's reset discards it with the rest of the water, which is put back where it was.
##
## Magic holds it through its own small API (it is not a RigidBody): can_be_grabbed_by(), grab(),
## set_control(), release(). Held, its parcels are pulled by a control field (WaterControl) towards
## a form, with a grip that weakens away from the form: weak control, or a form moved faster than
## the grip can follow, lets the water furthest out sag, drip and break off.
##
## Drawn as one smooth surface (liquid_body.gdshader): its parcels blended into each other in a box
## around it, so that neighbours read as one surface, a stretched link as a thin neck, and two
## bodies touching flow into one. Far away or small on screen, it is drawn as one sphere per parcel
## (a MultiMesh) instead, much cheaper and no different at that size.
##
## Made with Liquids.spawn() (World.liquids); a rock's hollow pours into one with feed().

## Fewest and most parcels in a body; a body made from a volume has one parcel per PARCEL_VOLUME
## (m³) of it, within those.
const MIN_PARCELS := 4
const MAX_PARCELS := 32
const PARCEL_VOLUME := 0.012
## Gravity on the water, as on a free object (PhysicalObject.free_gravity_scale) (held water feels
## it too: the control field holds it up as far as its grip allows); how quickly the air slows it
## (1/s).
const GRAVITY_SCALE := 1.4
const AIR_DRAG := 0.15
## Held by a control field (WaterControl), a parcel is moved with this many times the grip it has
## left once it is held up, at most the grip left at the water's middle: the water held well
## enough moves as one, the water barely held up trails.
const CONTROL_MOVE_GAIN := 3.0
## The air pushes on the water it reaches: on a parcel with no neighbours, AIR_FRICTION (1/m) times
## its speed squared, against its motion (m/s²); less the more neighbours shield it, none with
## SHIELDED neighbours or more. Fast water loses the parcels on its outside first: they trail
## behind, draw out and break off.
const AIR_FRICTION := 0.05
const SHIELDED := 10
## Distances between two parcels, in units of their two radii added up: the rest distance, and
## the break distance past which they no longer pull on each other.
const REST := 0.95
const BREAK := 1.3
## The pairs are worked out every RELAX_FRAMES physics frames (the bodies take turns), which
## halves their cost; the shares below are per time they are worked out.
const RELAX_FRAMES := 2
## Share of a pair's overlap (closer than the rest distance) undone each time: pressure. It never
## pushes two parcels apart faster than PRESSURE_SPEED (m/s): water poured in a heap (a strong pour
## at the lip) oozes apart instead of bursting.
const PRESSURE := 0.3
const PRESSURE_SPEED := 1.5
## Share of a pair's stretch (beyond the rest distance) undone each time, halfway to the break
## distance (it pulls hardest there, and less the further apart): cohesion.
const COHESION := 0.13
## Share of the difference between two neighbours' velocities evened out each time, at the
## closest (less further apart, none at the break distance): viscosity.
const VISCOSITY := 0.012
## The groups of linked parcels are looked for, and the parcels the air reaches counted, every this
## many physics frames (a multiple of RELAX_FRAMES).
const SPLIT_FRAMES := 4
## A parcel left on its own that carries less than this (m³) becomes a drop (WaterDrops).
const DROP_VOLUME := 0.02
## A parcel lands once its centre is this share of its radius from the matter's surface, the
## water's surface, or what its ray hits.
const LAND_REACH := 0.6
## The terrain's matter is sampled again only once a parcel may have moved this share of the way
## to it (from the distance the last sample gave); the water lying on the terrain is looked at in
## points WATER_SAMPLING (m) apart under the body, and parcel by parcel only below its highest.
const CLEARANCE_SHARE := 0.8
const WATER_SAMPLING := 1.5
## Water touching the terrain's matter where it faces up more than this (the y of its normal) is on
## a floor: it lands. Steeper, it is a wall or an overhang: the water touches it and runs down.
const FLOOR_NORMAL := 0.7
## Touching a surface (_touch()): the share of the speed it hit the surface with that is turned into
## speed along it, away from the middle of the water (the splat), the share it bounces back with,
## how quickly the surface slows the water sliding along it (1/s: water runs down a wall at about
## GRAVITY_SCALE × g / SURFACE_DRAG), and how hard the water clings to it (m/s², towards it:
## gravity pulling it off an overhang harder than this makes it drip).
const SPLAT := 0.15
const RESTITUTION := 0.0
const SURFACE_DRAG := 6.0
const ADHESION := 4.0
## Free water still touching something after this long (s) lands where it is (caught in a corner,
## lying on top of a rock).
const CLING_TIME := 4.0
## Free water hitting something (a wall, a floor, a rock, a character) at SPRAY_SPEED (m/s) or
## faster throws off a share of its water as spray: up to SPRAY_SHARE of it at SPRAY_FULL_SPEED, in
## SPRAY_DROPS drops (none smaller than MIN_SPRAY_VOLUME, m³), which leave the surface at
## SPRAY_LAUNCH_MIN to SPRAY_LAUNCH_MAX of the speed it hit with, between straight out from it
## and along it, away from the middle of the water.
const SPRAY_SPEED := 4.0
const SPRAY_FULL_SPEED := 14.0
const SPRAY_SHARE := 0.3
const SPRAY_DROPS := 3
const MIN_SPRAY_VOLUME := 0.0003
const SPRAY_LAUNCH_MIN := 0.25
const SPRAY_LAUNCH_MAX := 0.6
## Its parcels hitting things within this long (s) of the first make one splash: a splash of the
## water where they fall into water at least SPLASH_DEPTH (m) deep (not a puddle), a splat off the
## surface they hit otherwise.
const IMPACT_WINDOW := 0.1
const SPLASH_DEPTH := 0.15
## Thrown, the water at the front of it leaves faster than the water at the back, by up to
## THROW_SPREAD of the throw's speed either way, plus a random THROW_JITTER of it: the slug draws
## out and breaks up as it flies.
const THROW_SPREAD := 0.15
const THROW_JITTER := 0.03
## Water running out of a rock doesn't touch that rock for this long (s) after it left it. Water
## thrown (or a piece breaking off water in flight) goes through its former holder for RELEASE_CLEAR
## (s); water spilling from water still held goes through its holder until it lands (a bender's own
## drips and shed edge never knock it).
const SOURCE_CLEAR := 0.5
const RELEASE_CLEAR := 0.3
## Fed by a pour (feed()) within this long (s), it is still the pour's stream.
const FEED_GAP := 0.6
## Hits, as for a rock (PhysicalObject) but softer: closing speed (m/s) below which it hurts nobody, damage per unit
## of momentum (kg·m/s), the most damage, the share of the momentum passed on as knockback and the
## most knockback (kg·m/s), the upward push added to it (share of its horizontal part), and how
## long (s) before the same target can be hit again.
const MIN_IMPACT_SPEED := 5.0
const DAMAGE_PER_MOMENTUM := 0.012
const MAX_DAMAGE := 60.0
const KNOCKBACK_TRANSFER := 0.5
const MAX_KNOCKBACK := 2600.0
const KNOCKBACK_LIFT := 0.3
const HIT_COOLDOWN := 0.5
## A hit carries the momentum of every parcel of the body that reaches within HIT_REACH (m) of
## the target's centre in the next HIT_LOOKAHEAD (s): the whole slug, not the first parcel.
const HIT_REACH := 0.9
const HIT_LOOKAHEAD := 0.12
## Water meeting water (collide()): two bodies closing faster than CLASH_SPEED (m/s) knock together;
## CLASH_SPREAD of the speed they met with is thrown out across the line between them (a sheet), and
## the CLASH_SPRAYING parcels of each nearest where they met throw spray.
const CLASH_SPEED := 1.5
const CLASH_SPREAD := 0.55
const CLASH_SPRAYING := 3
## A rock (or other physical object) moving faster than this (m/s) near the water pushes the parcels
## it comes into out of its way.
const MOVER_SPEED := 1.0
## Drawn as one surface, each parcel is a sphere SURFACE_SCALE times its radius, and two parcels'
## surfaces blend into one up to BLEND times their mean radius apart. A body smaller on screen than
## SMOOTH_SIZE (its half size over its distance from the camera, about a share of the screen's
## height) is drawn as spheres instead.
const SURFACE_SCALE := 1.1
const BLEND := 1.2
const SMOOTH_SIZE := 0.008
## Drawn as one surface, a moving parcel is drawn out along its motion, both ways, by the way it
## travels in SURFACE_STREAK_TIME (s) (at most SURFACE_MAX_STREAK times its radius), and thinner (the
## same water). Water pouring out of a rock leaves it in parcels STREAM_INTERVAL apart
## (WaterPocket): drawn out by half that, they meet, and the pour reads as one stream however fast
## it falls.
const SURFACE_STREAK_TIME := 1.0 / 60.0
const SURFACE_MAX_STREAK := 3.0
## Drawn as spheres: each parcel's sphere is DRAW_SCALE times its radius; a parcel moving faster
## than STREAK_SPEED (m/s) is drawn longer along its motion, by the way it travels in STREAK_TIME
## (s), at most MAX_STREAK times as long (and thinner, the same volume).
const DRAW_SCALE := 1.3
const STREAK_SPEED := 2.0
const STREAK_TIME := 0.01
const MAX_STREAK := 1.6

static var _sphere: SphereMesh
static var _box: BoxMesh

## The character holding it with magic, or null when it is free.
var holder: GameCharacter = null
## The rock whose hollow it pours out of, if it does: its water doesn't fall back in there.
var poured_from: Rock

## The parcels: where each is, where it was a step ago (drawn between the two), its velocity
## (m/s), its water (m³), its radius (m) and the physics frame it came into the air.
var _pos := PackedVector3Array()
var _prev := PackedVector3Array()
var _vel := PackedVector3Array()
var _vol := PackedFloat64Array()
var _rad := PackedFloat32Array()
var _born := PackedInt64Array()
## The normal of the surface each parcel touched in its last step (ZERO when it touched nothing),
## and for how long (s) it has been touching something.
var _normal := PackedVector3Array()
var _touching := PackedFloat32Array()
## The box around its parcels (their centres), as of the last step, and the largest radius of a
## parcel it has had since it was last measured (_update_bounds()).
var _low := Vector3.ZERO
var _high := Vector3.ZERO
var _largest_radius := 0.0

## The control field holding it while it is held (see WaterControl).
var _control := WaterControl.new()
## The character it ignores (its former holder, just after a throw) and for how long (s).
var _ignored: GameCharacter
var _ignore_time := 0.0
## The shell (LiquidShell) it was thrown out of, which it doesn't go back into for _left_time (s).
var _left_shell: LiquidShell
var _left_time := 0.0
## Time (s) since a pour last fed it.
var _since_fed := INF
## Targets (instance id) it hit recently, and how long (s) before it can hit each again.
var _hit_cooldowns: Dictionary[int, float] = {}
## Union-find over its parcels while looking for linked groups.
var _parent := PackedInt32Array()
## How many neighbours each parcel has (within the break distance), counted every SPLIT_FRAMES.
var _near := PackedInt32Array()
## How far (m) each parcel can still move before it could touch the terrain's matter.
var _clear := PackedFloat32Array()
## Parcels that landed this step.
var _landed := PackedByteArray()
## Speed (m/s) the last parcel to touch something (_touch()) hit it with, and how fast that
## surface was moving.
var _hit_speed := 0.0
var _hit_surface_velocity := Vector3.ZERO
## The impact being gathered into one splash: water (m³) that hit, and summed weighted by it, where
## it hit, the surface's normal and the speed it hit with; how much of it fell into water lying on
## the terrain; time (s) since the first parcel hit.
var _impact_volume := 0.0
var _impact_at := Vector3.ZERO
var _impact_normal := Vector3.ZERO
var _impact_speed := 0.0
var _impact_in_water := 0.0
var _impact_time := 0.0
var _discarded := false
var _liquids: Liquids
var _view: MultiMeshInstance3D
## The smooth surface: a box around the body, its own material (its parcels are uniforms), and the
## parcels as the shader takes them.
var _surface: MeshInstance3D
var _surface_material: ShaderMaterial
var _shapes := PackedVector4Array()
var _stretches := PackedVector4Array()


func _init() -> void:
	name = "LiquidBody"
	_view = MultiMeshInstance3D.new()
	_view.top_level = true
	# Drawn from the positions between physics steps it works out itself.
	_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _sphere_mesh()
	multimesh.instance_count = MAX_PARCELS
	multimesh.visible_instance_count = 0
	_view.multimesh = multimesh
	_view.material_override = GameMaterials.liquid_parcels()
	add_child(_view)
	_surface = MeshInstance3D.new()
	_surface.top_level = true
	_surface.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_surface.mesh = _box_mesh()
	_surface_material = GameMaterials.liquid_surface()
	_surface.material_override = _surface_material
	_surface.visible = false
	add_child(_surface)
	_shapes.resize(MAX_PARCELS)
	_stretches.resize(MAX_PARCELS)


func _enter_tree() -> void:
	_liquids = get_parent() as Liquids


## A body of `water_volume` m³ of water gathered round `center`, moving at `velocity`: one parcel
## per PARCEL_VOLUME of it (within MIN_PARCELS and MAX_PARCELS), packed at their rest distance.
## Add it to the world with Liquids.add() (or make it with Liquids.spawn()).
static func create(water_volume: float, center: Vector3, velocity := Vector3.ZERO) -> LiquidBody:
	var body := LiquidBody.new()
	if water_volume <= 0.0:
		return body
	var count := clampi(roundi(water_volume / PARCEL_VOLUME), MIN_PARCELS, MAX_PARCELS)
	var share := water_volume / count
	var radius := radius_of(share)
	var spacing := radius * 2.0 * REST
	# The points of a close packing (face-centred cubic: every neighbour at the rest distance) nearest
	# a point a little off its centre, so the ball comes out round and at rest. (A cubic lattice keeps
	# its corners: a cube of water; points scattered unevenly push and pull, and it shakes apart.)
	var unit := spacing / sqrt(2.0)
	var side := ceili(pow(count, 1.0 / 3.0)) + 2
	var off_centre := Vector3(randf(), randf(), randf()) * 0.3
	var points: Array[Vector3] = []
	for x in range(-side, side + 1):
		for y in range(-side, side + 1):
			for z in range(-side, side + 1):
				if (x + y + z) % 2 == 0:
					points.append(Vector3(x, y, z) - off_centre)
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.length_squared() < b.length_squared())
	var middle := Vector3.ZERO
	for k in count:
		middle += points[k]
	middle /= count
	for k in count:
		body._append(center + (points[k] - middle) * unit, velocity, share)
	return body


## A body of one parcel of `water_volume` m³ at `at`, moving at `velocity` (a drop that hit a wall:
## see Liquids.add_touching()).
static func single(water_volume: float, at: Vector3, velocity: Vector3) -> LiquidBody:
	var body := LiquidBody.new()
	if water_volume > 0.0:
		body._append(at, velocity, water_volume)
	return body


## Radius (m) of a parcel carrying `water_volume` m³.
static func radius_of(water_volume: float) -> float:
	return pow(3.0 * maxf(water_volume, 0.0) / (4.0 * PI), 1.0 / 3.0)

#region Reading it

## Water it carries (m³).
func get_volume() -> float:
	var sum := 0.0
	for v in _vol:
		sum += v
	return sum


## What its water weighs (kg).
func get_mass() -> float:
	return get_volume() * WaterField.DENSITY


## The middle of its water (volume-weighted).
func get_center() -> Vector3:
	var sum := Vector3.ZERO
	var total := 0.0
	for k in _pos.size():
		sum += _pos[k] * _vol[k]
		total += _vol[k]
	return sum / total if total > 0.0 else global_position


## Its mean velocity (m/s, volume-weighted).
func get_velocity() -> Vector3:
	var sum := Vector3.ZERO
	var total := 0.0
	for k in _vel.size():
		sum += _vel[k] * _vol[k]
		total += _vol[k]
	return sum / total if total > 0.0 else Vector3.ZERO


func get_parcel_count() -> int:
	return _pos.size()


## The box around its water (parcel centres grown by the largest radius).
func get_bounds() -> AABB:
	var grow := Vector3.ONE * _largest_radius
	return AABB(_low - grow, _high - _low + grow * 2.0)


## Where parcel k is.
func get_parcel_position(k: int) -> Vector3:
	return _pos[k]


func is_discarded() -> bool:
	return _discarded

#endregion

#region Holding it

func can_be_grabbed_by(character: GameCharacter) -> bool:
	return not _discarded and not _pos.is_empty() and (holder == null or holder == character)


## Takes control of it: its parcels are held by a control field, a ball where it is until told
## otherwise (set_control()), and it goes through its holder.
func grab(character: GameCharacter) -> void:
	holder = character
	_control = WaterControl.new()
	_control.center = get_center()
	_ignored = character
	_ignore_time = INF


## While held: the control field holding it (the holder keeps it and changes it as it moves).
func set_control(control: WaterControl) -> void:
	_control = control


## The control field holding it (meaningful while it is held).
func get_control() -> WaterControl:
	return _control


## Lets go, throwing it at `launch_velocity`: its front leaves a little faster than its back (it
## draws out as it flies). The former holder is ignored for `ignore_holder_for` seconds.
func release(launch_velocity: Vector3, ignore_holder_for := RELEASE_CLEAR) -> void:
	if holder != null:
		_ignored = holder
		_ignore_time = maxf(ignore_holder_for, 0.0)
	holder = null
	var speed := launch_velocity.length()
	if speed < 0.01:
		return
	var direction := launch_velocity / speed
	var center := get_center()
	var reach := 0.0
	for k in _pos.size():
		reach = maxf(reach, absf((_pos[k] - center).dot(direction)))
	reach = maxf(reach, 0.05)
	for k in _pos.size():
		var along := (_pos[k] - center).dot(direction) / reach
		var jitter := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * THROW_JITTER * speed
		_vel[k] = launch_velocity * (1.0 + THROW_SPREAD * along) + jitter

#endregion

#region Feeding and moving water in and out

## A pour adds a parcel of `water_volume` m³ at `at`, moving at `velocity` (water running out of a
## rock's hollow). Past MAX_PARCELS, its two nearest parcels become one first.
func feed(at: Vector3, velocity: Vector3, water_volume: float) -> void:
	if water_volume <= 0.0:
		return
	if _pos.size() >= MAX_PARCELS:
		merge_nearest()
	_append(at, velocity, water_volume)
	_since_fed = 0.0


## Can a pour keep feeding it (it is still the stream running from the lip)?
func can_feed() -> bool:
	return not _discarded and not _pos.is_empty() and _since_fed < FEED_GAP


## Was it fed by a pour lately?
func is_fed() -> bool:
	return _since_fed < FEED_GAP


## Makes its two nearest parcels one (their water, momentum and middle kept). Returns false if it
## has fewer than two.
func merge_nearest() -> bool:
	var n := _pos.size()
	if n < 2:
		return false
	var best := INF
	var a := 0
	var b := 1
	for i in n:
		var p := _pos[i]
		for j in range(i + 1, n):
			var d := p.distance_squared_to(_pos[j])
			if d < best:
				best = d
				a = i
				b = j
	var va := _vol[a]
	var vb := _vol[b]
	var total := va + vb
	_pos[a] = (_pos[a] * va + _pos[b] * vb) / total
	_prev[a] = (_prev[a] * va + _prev[b] * vb) / total
	_vel[a] = (_vel[a] * va + _vel[b] * vb) / total
	_vol[a] = total
	_rad[a] = radius_of(total)
	_largest_radius = maxf(_largest_radius, _rad[a])
	_born[a] = maxi(_born[a], _born[b])
	_clear[a] = 0.0
	_remove(b)
	return true


## Takes in all the parcels of `other` (two bodies touching), which is left empty.
func absorb(other: LiquidBody) -> void:
	for k in other._pos.size():
		_pos.append(other._pos[k])
		_prev.append(other._prev[k])
		_vel.append(other._vel[k])
		_vol.append(other._vol[k])
		_rad.append(other._rad[k])
		_born.append(other._born[k])
		_normal.append(other._normal[k])
		_touching.append(other._touching[k])
		_clear.append(0.0)
	for id in other._hit_cooldowns:
		_hit_cooldowns[id] = maxf(_hit_cooldowns.get(id, 0.0), other._hit_cooldowns[id])
	if not is_instance_valid(poured_from) and is_instance_valid(other.poured_from):
		poured_from = other.poured_from
	if _ignored == null and other._ignored != null:
		_ignored = other._ignored
		_ignore_time = other._ignore_time
	_since_fed = minf(_since_fed, other._since_fed)
	_impact_volume += other._impact_volume
	_impact_at += other._impact_at
	_impact_normal += other._impact_normal
	_impact_speed += other._impact_speed
	_impact_in_water += other._impact_in_water
	_impact_time = maxf(_impact_time, other._impact_time)
	_low = _low.min(other._low)
	_high = _high.max(other._high)
	_largest_radius = maxf(_largest_radius, other._largest_radius)
	other._clear_parcels()
	while _pos.size() > MAX_PARCELS:
		merge_nearest()


## Does a parcel of it touch a parcel of `other`?
func touches(other: LiquidBody) -> bool:
	var reach := other.get_bounds().grow(_largest_radius)
	for i in _pos.size():
		var p := _pos[i]
		if not reach.has_point(p):
			continue
		var ri := _rad[i]
		for j in other._pos.size():
			var r := ri + other._rad[j]
			if p.distance_squared_to(other._pos[j]) < r * r:
				return true
	return false


## Water meeting water: it and `other` (another body whose parcels touch its own, see Liquids) don't
## go through each other. Closing faster than CLASH_SPEED, they knock together: along the line between
## their middles both come to the velocity they share (all the momentum is kept: water doesn't bounce
## off water), and CLASH_SPREAD of the speed they met with is thrown out across that line, from where
## they met, most for the water nearest it (it carries no momentum of its own: what it adds is taken
## back evenly). So fast water splashes out in a sheet that tears into pieces, and slow water flows
## into one. The water nearest where they met also throws spray (as hitting a wall does), and they
## make a splash (Liquids.clash()). Returns the speed (m/s) they met at.
func collide(other: LiquidBody) -> float:
	var ma := get_volume()
	var mb := other.get_volume()
	if ma <= 0.0 or mb <= 0.0:
		return 0.0
	var ca := get_center()
	var cb := other.get_center()
	var va := get_velocity()
	var vb := other.get_velocity()
	var axis := cb - ca
	if axis.length_squared() < 1e-6:
		axis = va - vb
	if axis.length_squared() < 1e-8:
		return 0.0
	axis = axis.normalized()
	var closing := (va - vb).dot(axis)
	if closing < CLASH_SPEED:
		return maxf(closing, 0.0)
	var total := ma + mb
	var common := (va * ma + vb * mb) / total
	var ra := radius_of(ma)
	var rb := radius_of(mb)
	var meet := ca + (cb - ca) * (ra / (ra + rb))
	var depth := ra + rb
	var sheet := closing * CLASH_SPREAD
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var across := axis.cross(side)
	var added := Vector3.ZERO
	for body: LiquidBody in [self, other]:
		for k in body._pos.size():
			var v := body._vel[k]
			v -= axis * (v - common).dot(axis)
			var offset := body._pos[k] - meet
			var out := offset - axis * offset.dot(axis)
			if out.length_squared() < 1e-4:
				var turn := randf() * TAU
				out = side * cos(turn) + across * sin(turn)
			var near := clampf(1.0 - absf(offset.dot(axis)) / depth, 0.3, 1.0)
			var push := out.normalized() * (sheet * near * randf_range(0.75, 1.0))
			body._vel[k] = v + push
			added += push * body._vol[k]
	var shift := added / total
	for body: LiquidBody in [self, other]:
		for k in body._vel.size():
			body._vel[k] -= shift
	# Spray off the water nearest where they met, flung across the line between them.
	for body: LiquidBody in [self, other]:
		var facing := axis if body == self else -axis
		var order: Array[int] = []
		for k in body._pos.size():
			order.append(k)
		order.sort_custom(func(a: int, b: int) -> bool: return body._pos[a].distance_squared_to(meet) < body._pos[b].distance_squared_to(meet))
		for n in mini(CLASH_SPRAYING, order.size()):
			var k := order[n]
			body._spray(k, body._pos[k], facing, closing, common, meet)
	if _liquids != null:
		_liquids.clash(meet, axis, minf(ma, mb), closing)
	return closing


## Held by two different benders, it and `other` don't merge: each holds its own. Where their parcels
## overlap they are pushed apart (each by the other's share of the water), and the speed at which
## they close on each other stops, shared between them so the momentum is kept: the two waters press
## against each other.
func repel(other: LiquidBody) -> void:
	var reach := other.get_bounds().grow(_largest_radius)
	for i in _pos.size():
		var p := _pos[i]
		if not reach.has_point(p):
			continue
		var vi := _vel[i]
		var mi := _vol[i]
		for j in other._pos.size():
			var apart := other._pos[j] - p
			var sum := (_rad[i] + other._rad[j]) * REST
			var d2 := apart.length_squared()
			if d2 >= sum * sum:
				continue
			var d := sqrt(d2)
			var normal := apart / d if d > 1e-5 else (other.get_center() - get_center()).normalized()
			var mj := other._vol[j]
			var share := mj / (mi + mj)
			var overlap := sum - d
			p -= normal * (overlap * share)
			other._pos[j] += normal * (overlap * (1.0 - share))
			var closing := (vi - other._vel[j]).dot(normal)
			if closing > 0.0:
				vi -= normal * (closing * share)
				other._vel[j] += normal * (closing * (1.0 - share))
		_pos[i] = p
		_vel[i] = vi


## Its parcels coming into `shell`'s water go into it (LiquidShell.take_in()) where they came in, and
## leave this body: the whole of each one's move this step is looked at (LiquidShell.entry()), so none
## slips through, however fast, nor past a wall's edge. A parcel already in its water when the step
## began goes in too, unless it is on its way out through the shell's surface (water thrown up out of
## it); nothing goes back into the shell it was just thrown out of (see leave_shell()). Returns the
## water that went (x, m³) and that water times the speed it went in at (y).
func give_to(shell: LiquidShell) -> Vector2:
	var n := _pos.size()
	if n == 0 or shell == null or (shell == _left_shell and _left_time > 0.0):
		return Vector2.ZERO
	_landed.resize(n)
	_landed.fill(0)
	var moving := shell.get_velocity()
	var given := Vector2.ZERO
	for k in n:
		var from := _prev[k]
		var t := shell.entry(from, _pos[k])
		if t < 0.0:
			continue
		if t == 0.0:
			var relative := _vel[k] - moving
			if relative.dot(shell.normal_at(from)) > 0.0 and relative.length_squared() > 1.0:
				continue
		var speed := shell.take_in(from.lerp(_pos[k], t), _vol[k], _vel[k])
		given += Vector2(_vol[k], _vol[k] * speed)
		_landed[k] = 1
		_vol[k] = 0.0
	if given.x > 0.0:
		_remove_landed()
		_update_bounds()
	else:
		_landed.clear()
	return given


## It was thrown out of `shell` (a crown it threw up): it doesn't go back into it for `seconds`.
func leave_shell(shell: LiquidShell, seconds: float) -> void:
	_left_shell = shell
	_left_time = seconds


## Forgets its water without giving it back (the arena is being reset: the water lying on the
## terrain is put back where it was), and goes.
func discard() -> void:
	_discarded = true
	holder = null
	_clear_parcels()
	queue_free()

#endregion

#region Simulation

## Moves its water one physics step: forces, the pairs (pressure, cohesion, viscosity), then each
## parcel moves and maybe lands. Every SPLIT_FRAMES it splits into the groups still linked.
func step(delta: float) -> void:
	var n := _pos.size()
	if n == 0 or _liquids == null or delta <= 0.0:
		return
	_since_fed += delta
	if _left_shell != null:
		_left_time -= delta
		if _left_time <= 0.0 or not is_instance_valid(_left_shell):
			_left_shell = null
	if _ignore_time < INF:
		_ignore_time -= delta
		if _ignore_time <= 0.0:
			_ignored = null
	if not _hit_cooldowns.is_empty():
		for id in _hit_cooldowns.keys():
			_hit_cooldowns[id] -= delta
			if _hit_cooldowns[id] <= 0.0:
				_hit_cooldowns.erase(id)
	_apply_forces(delta)
	var turn := Engine.get_physics_frames() + get_instance_id()
	var find_groups := turn % SPLIT_FRAMES == 0
	if turn % RELAX_FRAMES == 0:
		_relax(delta * RELAX_FRAMES, find_groups)
	if find_groups:
		_apply_air(delta * SPLIT_FRAMES)
	_move_and_land(delta)
	if find_groups:
		_split()
	else:
		_remove_landed()
	_gather_splash(delta)


## Gravity on the water (m/s², pulling down).
static func gravity() -> float:
	return float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * GRAVITY_SCALE


## Gravity, the air, and, while held, the control field. The field's grip on a parcel is all of
## it at the water's middle and less further out, none past its reach (that water is let go of,
## and falls). It holds the parcel up first, as far as its grip allows (a grip weaker than gravity
## lets it sag), and with what is left it moves it: brings the water's middle to the form, gathers
## it to the form and matches the form's velocity. What is left is multiplied by CONTROL_MOVE_GAIN
## (up to what is left at the middle), so the water held well enough moves as one; water held up
## with little to spare is moved little, and is left behind when the water moves fast.
func _apply_forces(delta: float) -> void:
	var fall := Vector3.DOWN * gravity()
	var drag := exp(-AIR_DRAG * delta)
	if holder == null:
		for i in _vel.size():
			_vel[i] = (_vel[i] + fall * delta) * drag
		return
	var control := _control
	var middle := get_center()
	var weight := fall.length()
	var top := control.grip - weight
	var carry := (control.center - middle) * control.stiffness
	var reach := maxf(control.reach, 0.01)
	for i in _vel.size():
		var v := _vel[i]
		var p := _pos[i]
		var hold := 1.0 - p.distance_to(middle) / reach
		var grip := control.grip * hold * hold if hold > 0.0 else 0.0
		if grip <= weight:
			_vel[i] = (v + fall * (1.0 - grip / weight) * delta) * drag
			continue
		var wanted := carry + (control.target_for(p) - p) * control.shaping + (control.velocity - v) * control.damping
		_vel[i] = (v + wanted.limit_length(minf((grip - weight) * CONTROL_MOVE_GAIN, top)) * delta) * drag


## One pass over every pair of parcels within the break distance: pushed apart closer than the
## rest distance, pulled together beyond it, their velocities evened out a little. The changes go
## into the velocities, shared by how much water each carries (momentum is kept), to act over
## `interval` (s), until the next pass. With `find_groups`, the pairs still linked are joined
## (union-find) to find the groups after, and each parcel's neighbours are counted.
func _relax(interval: float, find_groups: bool) -> void:
	var n := _pos.size()
	# (This loop is most of the cost of the water in the air: kept lean.)
	var pressure := PRESSURE / interval
	var cohesion := COHESION * 2.0 / interval
	var band := BREAK - REST
	if find_groups:
		_near.resize(n)
		_near.fill(0)
		_parent.resize(n)
		for i in n:
			_parent[i] = i
	# No pair of parcels reaches further than this (squared): most pairs are turned away at once.
	var farthest := (_largest_radius * 2.0 * BREAK) ** 2
	for i in n:
		var pi := _pos[i]
		var vi := _vel[i]
		var ri := _rad[i]
		var mi := _vol[i]
		for j in range(i + 1, n):
			var apart := _pos[j] - pi
			var d2 := apart.length_squared()
			if d2 >= farthest:
				continue
			var sum := ri + _rad[j]
			var reach := sum * BREAK
			if d2 >= reach * reach:
				continue
			var d := sqrt(d2)
			if d < 1e-5:
				# On top of each other: pushed apart some way of their own.
				d = 1e-5
				apart = Vector3(sin(i * 12.9898 + j * 78.233), cos(i * 4.1 + j * 1.7), sin(i * 2.3 - j * 5.1)).normalized() * d
			var stretch := d - sum * REST
			# Pushed apart in proportion to the overlap; pulled together hardest halfway to the break
			# distance and less from there, so the most stretched link gives way first (a neck).
			var pull := maxf(stretch * pressure, -PRESSURE_SPEED) if stretch < 0.0 else stretch * cohesion * (1.0 - stretch / (sum * band))
			var vj := _vel[j]
			var impulse := apart * (pull / d) + (vj - vi) * (VISCOSITY * (1.0 - d / reach))
			var mj := _vol[j]
			var share := mj / (mi + mj)
			vi += impulse * share
			_vel[j] = vj - impulse * (1.0 - share)
			if find_groups:
				_near[i] += 1
				_near[j] += 1
				_union(i, j)
		_vel[i] = vi


## The air slows the parcels it reaches (those with few neighbours), more the faster they go, over
## `delta` (s).
func _apply_air(delta: float) -> void:
	for i in mini(_vel.size(), _near.size()):
		var exposure := 1.0 - float(_near[i]) / SHIELDED
		if exposure <= 0.0:
			continue
		var v := _vel[i]
		var slowing := AIR_FRICTION * exposure * v.length() * delta
		_vel[i] = v / (1.0 + slowing)


## Moves each parcel along its velocity. One that touches the terrain's matter, the water lying on
## the terrain (unless held), or something its ray hits (only looked for while something is near
## the body), lands: its water goes where it landed (Liquids.deposit()).
func _move_and_land(delta: float) -> void:
	var n := _pos.size()
	_landed.resize(n)
	_landed.fill(0)
	var world := _liquids.get_world()
	var water := world.water if world != null else null
	var grid := world.terrain.grid if world != null and world.terrain != null else null
	# Anything (rock, character) near enough to be hit this step? Only then a ray per parcel.
	var fastest := 0.0
	for i in n:
		fastest = maxf(fastest, _vel[i].length_squared())
	var travel := sqrt(fastest) * delta
	var swept := get_bounds().grow(travel + 0.05)
	# Parcels younger than this frame went through the rock they ran out of.
	var clear_after := Engine.get_physics_frames() - roundi(SOURCE_CLEAR * Engine.physics_ticks_per_second)
	var exclude: Array[RID] = []
	if _ignored != null and is_instance_valid(_ignored):
		exclude.append(_ignored.get_rid())
	var near := _liquids.things_in(swept, exclude)
	var rays := not near.is_empty()
	# Rocks moving near it: one that comes into a parcel pushes it out of its way (found from where the
	# parcel was, seen from the rock, a step ago).
	var movers: Array[PhysicalObject] = []
	for thing in near:
		var object := thing as PhysicalObject
		if object != null and not object.is_emerging() and object.linear_velocity.length_squared() > MOVER_SPEED * MOVER_SPEED:
			movers.append(object)
	# What its water gives the rocks it touches (momentum, kg·m/s), given them after its parcels moved.
	var pushes: Dictionary[PhysicalObject, Vector3] = {}
	# Free water coming down into a wave's water lands in it.
	var waves: Array[WaterWave] = _liquids.waves_near(swept) if holder == null else ([] as Array[WaterWave])
	var source_exclude: Array[RID] = []
	source_exclude.append_array(exclude)
	if poured_from != null and is_instance_valid(poured_from):
		source_exclude.append(poured_from.get_rid())
	# The highest water under it (free water lands in it; held water is pulled out of it). Deep water
	# lies level, so a few points under it find it (shallower water lies on the ground, which the
	# terrain's matter finds).
	var water_top := -INF
	if water != null and holder == null:
		var columns := Vector2i(ceili(swept.size.x / WATER_SAMPLING), ceili(swept.size.z / WATER_SAMPLING))
		for x in columns.x + 1:
			for z in columns.y + 1:
				var at := swept.position + Vector3(swept.size.x * x / columns.x, 0.0, swept.size.z * z / columns.y)
				water_top = maxf(water_top, water.level_at(at))
	var low := Vector3.INF
	var high := -Vector3.INF
	# The middle of the water, which a splat spreads away from (worked out once something is touched).
	var middle := Vector3.INF
	for i in n:
		var from := _pos[i]
		var velocity := _vel[i]
		var to := from + velocity * delta
		var r := _rad[i]
		var touch := r * LAND_REACH
		_prev[i] = from
		var last_normal := _normal[i]
		_normal[i] = Vector3.ZERO
		if rays:
			var reach := velocity.normalized() * touch if velocity.length_squared() > 1e-6 else Vector3.ZERO
			# Sliding along something, it also feels for it (it moves along it, not into it).
			var probe := to + reach - last_normal * touch
			var ignoring := source_exclude if _born[i] > clear_after else exclude
			var hit := _liquids.cast(from, probe, ignoring)
			var rammed := false
			if hit.is_empty():
				for object in movers:
					if not WaterPush.bounds_of(object).grow(r + 0.05).has_point(to):
						continue
					var coming := object.linear_velocity
					var ahead := from + coming * delta + coming.normalized() * touch
					var met := _liquids.cast(ahead, to, ignoring)
					if not met.is_empty() and met["collider"] == object:
						hit = met
						rammed = true
						break
			if not hit.is_empty():
				var collider: Object = hit["collider"]
				if collider != null and collider.has_method(&"receive_hit") and collider != holder:
					_strike(collider as Node, i)
				var point: Vector3 = hit["position"]
				var normal: Vector3 = hit["normal"]
				var rock := collider as Rock
				if holder == null and rock != null and rock != poured_from and not rammed and _liquids.catches(rock, point, r):
					_land(i, point - reach, collider)
					continue
				if middle == Vector3.INF:
					middle = get_center()
				to = point + normal * touch
				var before := velocity
				var surface := _surface_velocity(collider, point)
				velocity = _touch(i, velocity, normal, surface, middle, delta)
				var object := collider as PhysicalObject
				if object != null:
					pushes[object] = pushes.get(object, Vector3.ZERO) + (before - velocity) * (_vol[i] * WaterField.DENSITY)
				if rammed and last_normal == Vector3.ZERO and holder != null:
					# Held water smashed into by a rock splashes off it too (free water does below).
					_add_impact(to, normal, _vol[i], _hit_speed, false)
					_spray(i, to, normal, _hit_speed, surface, middle)
		# Into a wave's water (before the ground under it: its water may be only a few cm deep).
		if not waves.is_empty():
			var into: WaterWave = null
			for wave in waves:
				if to.y - touch < wave.surface_at(to):
					into = wave
					break
			if into != null:
				_add_impact(to, Vector3.UP, _vol[i], velocity.length(), true)
				_vel[i] = velocity
				_land(i, to, null, into)
				continue
		var clear := _clear[i] - travel
		if (clear <= 0.0 or last_normal != Vector3.ZERO) and grid != null:
			var density := grid.sample(to)
			if density > -touch:
				var normal := _terrain_normal(grid, to, density)
				# (Deep in the matter there is no telling the way out: it lands there.)
				if normal == Vector3.ZERO or (holder == null and normal.y >= FLOOR_NORMAL):
					if normal != Vector3.ZERO and holder == null:
						if middle == Vector3.INF:
							middle = get_center()
						var hit_speed := maxf(-velocity.dot(normal), 0.0)
						_add_impact(to, normal, _vol[i], hit_speed, false)
						_spray(i, to, normal, hit_speed, Vector3.ZERO, middle)
					_vel[i] = velocity
					_land(i, to, null)
					continue
				if middle == Vector3.INF:
					middle = get_center()
				to += normal * (density + touch)
				velocity = _touch(i, velocity, normal, Vector3.ZERO, middle, delta)
				clear = 0.0
			else:
				clear = (-density - touch) * CLEARANCE_SHARE
		_clear[i] = clear
		_vel[i] = velocity
		if _normal[i] != Vector3.ZERO:
			if last_normal == Vector3.ZERO and holder == null:
				_add_impact(to, _normal[i], _vol[i], _hit_speed, false)
				_spray(i, to, _normal[i], _hit_speed, _hit_surface_velocity, middle)
			_touching[i] += delta
			if holder == null and _touching[i] > CLING_TIME:
				_land(i, to, null)
				continue
		else:
			_touching[i] = 0.0
		if to.y - touch < water_top and to.y - touch < water.level_at(to):
			_add_impact(to, Vector3.UP, _vol[i], maxf(-velocity.y, 0.0), water.depth_at(to + Vector3.DOWN * touch) >= SPLASH_DEPTH)
			_land(i, to, null)
			continue
		if to.y < PhysicalObject.FALL_LIMIT:
			_land(i, to, null)
			continue
		_pos[i] = to
		low = low.min(to)
		high = high.max(to)
	if low.x <= high.x:
		_low = low
		_high = high
	for object in pushes:
		WaterPush.push_object(object, pushes[object])


## Parcel k, moving at `velocity`, touches a surface facing `normal` and moving at `surface_velocity`
## (as seen from the parcel's middle, `middle` being the water's): returns its velocity after. What
## of its speed went into the surface is turned, SPLAT of it, into speed along it, away from the
## middle of the water (water thrown at a wall splats out over it); it bounces back with
## RESTITUTION of it. Along the surface it is slowed (SURFACE_DRAG) and it clings (ADHESION): on a
## wall it runs down, off an overhang it drips.
func _touch(k: int, velocity: Vector3, normal: Vector3, surface_velocity: Vector3, middle: Vector3, delta: float) -> Vector3:
	var relative := velocity - surface_velocity
	var into := relative.dot(normal)
	var along := relative - normal * into
	_hit_speed = maxf(-into, 0.0)
	_hit_surface_velocity = surface_velocity
	if into < 0.0:
		var out := _pos[k] - middle
		out -= normal * out.dot(normal)
		if out.length_squared() < 1e-4:
			out = along
		if out.length_squared() > 1e-8:
			along += out.normalized() * (-into * SPLAT)
		into *= -RESTITUTION
	along *= exp(-SURFACE_DRAG * delta)
	_normal[k] = normal
	return surface_velocity + along + normal * (into - ADHESION * delta)


## How fast the surface of `collider` moves at `point` (m/s).
static func _surface_velocity(collider: Object, point: Vector3) -> Vector3:
	var body := collider as RigidBody3D
	if body != null:
		return body.linear_velocity + body.angular_velocity.cross(point - body.global_position)
	var mover := collider as CharacterBody3D
	if mover != null:
		return mover.velocity
	return Vector3.ZERO


## Which way the terrain's matter faces at `at` (just outside it, `density` the grid's value there),
## from how its density changes around; ZERO where it doesn't change (deep inside).
static func _terrain_normal(grid: VoxelGrid, at: Vector3, density: float) -> Vector3:
	var h := grid.spacing * 0.5
	var change := Vector3(
		clampf(grid.sample(at + Vector3(h, 0.0, 0.0)) - density, -2.0 * h, 2.0 * h),
		clampf(grid.sample(at + Vector3(0.0, h, 0.0)) - density, -2.0 * h, 2.0 * h),
		clampf(grid.sample(at + Vector3(0.0, 0.0, h)) - density, -2.0 * h, 2.0 * h))
	if change.length_squared() < 0.0025 * h * h:
		return Vector3.ZERO
	return -change.normalized()


## Parcel k, at `at`, hit a surface facing `normal` (moving at `surface_velocity`) at `speed` (m/s):
## the harder, the more of its water it throws off as spray (see SPRAY_SPEED), drops flung off the
## surface, away from `middle` (the water's middle) along it. Its water is shared, never made: what
## the drops carry, it carries less of (none is sprayed when there is no room for drops).
func _spray(k: int, at: Vector3, normal: Vector3, speed: float, surface_velocity: Vector3, middle: Vector3) -> void:
	var share := SPRAY_SHARE * clampf((speed - SPRAY_SPEED) / (SPRAY_FULL_SPEED - SPRAY_SPEED), 0.0, 1.0)
	var each := _vol[k] * share / SPRAY_DROPS
	if each < MIN_SPRAY_VOLUME:
		return
	var world := _liquids.get_world()
	var drops := world.drops if world != null else null
	if drops == null:
		return
	# Two directions along the surface, and the one away from the middle of the water.
	var side := normal.cross(Vector3.RIGHT if absf(normal.x) < 0.9 else Vector3.FORWARD).normalized()
	var other := normal.cross(side)
	var away := at - middle
	away -= normal * away.dot(normal)
	var lift := radius_of(each) * 1.5
	for d in SPRAY_DROPS:
		var turn := randf() * TAU
		var along := side * cos(turn) + other * sin(turn)
		if away.length_squared() > 1e-4:
			along = (along * 0.6 + away.normalized()).normalized()
		var steep := randf_range(0.2, 0.8)
		var direction := (normal * steep + along * (1.0 - steep)).normalized()
		var velocity := surface_velocity + direction * speed * randf_range(SPRAY_LAUNCH_MIN, SPRAY_LAUNCH_MAX)
		if drops.emit(at + normal * lift, velocity, each):
			_vol[k] -= each
	_rad[k] = radius_of(_vol[k])


## `water_volume` m³ of it hit a surface facing `normal` at `at`, at `speed` (m/s) (`in_water`: it
## fell into water deep enough to splash): gathered into the splash being made. Water arriving
## slower than Liquids.SPLASH_MIN_SPEED (running down a wall to its foot) doesn't splash.
func _add_impact(at: Vector3, normal: Vector3, water_volume: float, speed: float, in_water: bool) -> void:
	if speed < Liquids.SPLASH_MIN_SPEED:
		return
	_impact_volume += water_volume
	_impact_at += at * water_volume
	_impact_normal += normal * water_volume
	_impact_speed += speed * water_volume
	if in_water:
		_impact_in_water += water_volume


## IMPACT_WINDOW after the first parcel hit (or once all its water has landed), the water that hit
## makes one splash.
func _gather_splash(delta: float) -> void:
	if _impact_volume <= 0.0:
		return
	_impact_time += delta
	if _impact_time < IMPACT_WINDOW and not _pos.is_empty():
		return
	var normal := _impact_normal.normalized() if _impact_normal.length_squared() > 1e-8 else Vector3.UP
	_liquids.splash(_impact_at / _impact_volume, normal, _impact_volume, _impact_speed / _impact_volume, _impact_in_water > _impact_volume * 0.5)
	_impact_volume = 0.0
	_impact_at = Vector3.ZERO
	_impact_normal = Vector3.ZERO
	_impact_speed = 0.0
	_impact_in_water = 0.0
	_impact_time = 0.0


## Parcel k landed at `at` (on `collider`, or in `wave`'s water, or on the terrain or its water when
## both are null).
func _land(k: int, at: Vector3, collider: Object, wave: WaterWave = null) -> void:
	_landed[k] = 1
	var rock := collider as Rock
	if rock != null and rock == poured_from:
		rock = null
	_liquids.deposit(at, _vol[k], _rad[k], _vel[k].length(), rock, _vel[k], wave)
	_vol[k] = 0.0


## Splits into the groups of parcels still linked (found in _relax()): the one it keeps is the one
## its pour feeds (holding its newest parcel) or else the biggest; each other group becomes a body
## of its own, or a drop when it is one small parcel. Landed parcels are dropped.
func _split() -> void:
	var n := _pos.size()
	var groups: Dictionary[int, PackedInt32Array] = {}
	for i in n:
		if _landed[i] == 1:
			continue
		var root := _find(i)
		if not groups.has(root):
			groups[root] = PackedInt32Array()
		groups[root].append(i)
	if groups.size() <= 1:
		_remove_landed()
		return
	# The group it keeps.
	var kept := -1
	var best := -INF
	var fed := is_fed()
	for root in groups:
		var score := -INF if fed else 0.0
		for i in groups[root]:
			if fed:
				score = maxf(score, _born[i]) # The youngest parcel: the pour's end at the lip.
			else:
				score += _vol[i]
		if score > best:
			best = score
			kept = root
	var drops := _liquids.get_world().drops if _liquids.get_world() != null else null
	for root in groups:
		if root == kept:
			continue
		var members: PackedInt32Array = groups[root]
		# (A lone parcel touching something stays water that runs along it, not a drop.)
		if members.size() == 1 and _vol[members[0]] < DROP_VOLUME and drops != null and _normal[members[0]] == Vector3.ZERO:
			var k := members[0]
			var source: PhysicsBody3D = poured_from if is_instance_valid(poured_from) else null
			if drops.emit(_pos[k], _vel[k], _vol[k], source):
				_landed[k] = 1
				_vol[k] = 0.0
				continue
		if not _liquids.has_room_for_body():
			continue # Too many bodies already: the group stays in this one (it is apart all the same).
		var piece := LiquidBody.new()
		piece.poured_from = poured_from if is_instance_valid(poured_from) else null
		piece._hit_cooldowns = _hit_cooldowns.duplicate()
		# Thrown water goes through its former holder's hands for a moment, not for ever; water
		# spilling from water still held (and what it breaks into) goes through its holder until it
		# lands.
		piece._ignored = _ignored
		piece._ignore_time = INF if is_inf(_ignore_time) else minf(_ignore_time, RELEASE_CLEAR)
		if _left_shell != null and is_instance_valid(_left_shell):
			piece._left_shell = _left_shell
			piece._left_time = _left_time
		for k in members:
			piece._append(_pos[k], _vel[k], _vol[k], _born[k])
			var last := piece._prev.size() - 1
			piece._prev[last] = _prev[k]
			piece._normal[last] = _normal[k]
			piece._touching[last] = _touching[k]
			_landed[k] = 1 # Gone from this body (its water goes with the piece).
			_vol[k] = 0.0
		piece._update_bounds()
		_liquids.add(piece)
	_remove_landed()
	_update_bounds()


func _remove_landed() -> void:
	for k in range(_landed.size() - 1, -1, -1):
		if _landed[k] == 1:
			_remove(k)
	_landed.clear()


## Hits `target` with the momentum of the parcels of this body that are reaching it: parcel k,
## which just did, and the others about to (see HIT_REACH). As PhysicalObject._strike(): only its
## own motion makes it a hit; the closing speed sets how hard.
func _strike(target: Node, k: int) -> void:
	var id := target.get_instance_id()
	if _hit_cooldowns.has(id):
		return
	var target_velocity := Vector3.ZERO
	var moving := target as CharacterBody3D
	if moving != null:
		target_velocity = moving.velocity
	var center: Vector3 = target.call(&"get_center") if target.has_method(&"get_center") else (target as Node3D).global_position
	var toward := center - _pos[k]
	toward = toward.normalized() if toward.length_squared() > 1e-6 else _vel[k].normalized()
	if _vel[k].dot(toward) < MIN_IMPACT_SPEED or (_vel[k] - target_velocity).dot(toward) < MIN_IMPACT_SPEED:
		return
	var momentum := 0.0
	var push := Vector3.ZERO
	for i in _pos.size():
		if _landed[i] == 1 and i != k:
			continue
		var relative := _vel[i] - target_velocity
		if i != k:
			# Does it pass within reach of the target in the next moments?
			var offset := center - _pos[i]
			var when := clampf(offset.dot(relative) / maxf(relative.length_squared(), 1e-6), 0.0, HIT_LOOKAHEAD)
			if (offset - relative * when).length_squared() > HIT_REACH * HIT_REACH:
				continue
		var closing := relative.dot((center - _pos[i]).normalized())
		if closing <= 0.0:
			continue
		var mass := _vol[i] * WaterField.DENSITY
		momentum += mass * closing
		push += relative * mass
	if momentum <= 0.0:
		return
	var impulse := push.normalized() * minf(momentum * KNOCKBACK_TRANSFER, MAX_KNOCKBACK)
	impulse.y = maxf(impulse.y, 0.0) + Vector2(impulse.x, impulse.z).length() * KNOCKBACK_LIFT
	var contact := _pos[k]
	var hit := Hit.create(minf(momentum * DAMAGE_PER_MOMENTUM, MAX_DAMAGE), impulse, contact, self)
	hit.tags.append(Surface.WATER)
	_hit_cooldowns[id] = HIT_COOLDOWN
	target.call(&"receive_hit", hit)
	var world := _liquids.get_world()
	if world != null:
		world.emit_effect(&"impact", contact, {"momentum": momentum, "radius": _rad[k], "material": Surface.WATER, "hit": true})

#endregion

#region Drawing

func _process(_delta: float) -> void:
	var n := _pos.size()
	if n == 0:
		_view.multimesh.visible_instance_count = 0
		_surface.visible = false
		return
	var fraction := Engine.get_physics_interpolation_fraction()
	# Where the parcels are drawn (between their last two steps), and the box around them.
	var low := Vector3.INF
	var high := -Vector3.INF
	var mean_radius := 0.0
	var largest := 0.0
	var longest := 0.0
	for k in n:
		var at := _prev[k].lerp(_pos[k], fraction)
		low = low.min(at)
		high = high.max(at)
		mean_radius += _rad[k]
		largest = maxf(largest, _rad[k])
		longest = maxf(longest, minf(_vel[k].length() * SURFACE_STREAK_TIME, _rad[k] * SURFACE_SCALE * SURFACE_MAX_STREAK))
	mean_radius /= n
	var blend := mean_radius * BLEND
	var middle := (low + high) * 0.5
	var half_size := (high - low) * 0.5 + Vector3.ONE * (largest * SURFACE_SCALE + longest + blend * 0.25 + 0.02)
	var camera := get_viewport().get_camera_3d()
	var smooth := camera != null and half_size.length() > camera.global_position.distance_to(middle) * SMOOTH_SIZE
	_surface.visible = smooth
	_view.visible = not smooth
	if smooth:
		for k in n:
			var at := _prev[k].lerp(_pos[k], fraction) - middle
			var r := _rad[k] * SURFACE_SCALE
			var stretch := (_vel[k] * SURFACE_STREAK_TIME).limit_length(r * SURFACE_MAX_STREAK)
			var reach := stretch.length()
			_shapes[k] = Vector4(at.x, at.y, at.z, r * sqrt(r / (r + reach * 0.75)))
			_stretches[k] = Vector4(stretch.x, stretch.y, stretch.z, 0.0)
		_surface_material.set_shader_parameter(&"parcels", _shapes)
		_surface_material.set_shader_parameter(&"stretches", _stretches)
		_surface_material.set_shader_parameter(&"parcel_count", n)
		_surface_material.set_shader_parameter(&"blend", blend)
		_surface.global_transform = Transform3D(Basis.from_scale(half_size), middle)
		return
	_draw_spheres(fraction)


## Draws each parcel as a sphere (a little longer along its motion when fast).
func _draw_spheres(fraction: float) -> void:
	var n := _pos.size()
	var multimesh := _view.multimesh
	multimesh.visible_instance_count = n
	for k in n:
		var r := _rad[k] * DRAW_SCALE
		var velocity := _vel[k]
		var speed := velocity.length()
		var basis := Basis.from_scale(Vector3.ONE * r)
		if speed > STREAK_SPEED:
			var along := velocity / speed
			var across := along.cross(Vector3.RIGHT if absf(along.x) < 0.9 else Vector3.FORWARD).normalized()
			var third := along.cross(across)
			var streak := minf(1.0 + (speed - STREAK_SPEED) * STREAK_TIME / r, MAX_STREAK)
			var thin := r / sqrt(streak)
			basis = Basis(across * thin, along * r * streak, third * thin)
		multimesh.set_instance_transform(k, Transform3D(basis, _prev[k].lerp(_pos[k], fraction)))
	var grow := Vector3.ONE * _largest_radius * DRAW_SCALE * MAX_STREAK
	_view.custom_aabb = AABB(_low - grow, _high - _low + grow * 2.0)

#endregion

#region Parcels

func _append(at: Vector3, velocity: Vector3, water_volume: float, born := -1) -> void:
	_pos.append(at)
	_prev.append(at)
	_vel.append(velocity)
	_vol.append(water_volume)
	var r := radius_of(water_volume)
	_rad.append(r)
	_born.append(born if born >= 0 else Engine.get_physics_frames())
	_normal.append(Vector3.ZERO)
	_touching.append(0.0)
	_clear.append(0.0)
	if _pos.size() == 1:
		_low = at
		_high = at
		_largest_radius = r
	else:
		_low = _low.min(at)
		_high = _high.max(at)
		_largest_radius = maxf(_largest_radius, r)


## Removes parcel k (the last one takes its place).
func _remove(k: int) -> void:
	var last := _pos.size() - 1
	if k != last:
		_pos[k] = _pos[last]
		_prev[k] = _prev[last]
		_vel[k] = _vel[last]
		_vol[k] = _vol[last]
		_rad[k] = _rad[last]
		_born[k] = _born[last]
		_normal[k] = _normal[last]
		_touching[k] = _touching[last]
		_clear[k] = _clear[last]
		if _landed.size() > last:
			_landed[k] = _landed[last]
	_pos.resize(last)
	_prev.resize(last)
	_vel.resize(last)
	_vol.resize(last)
	_rad.resize(last)
	_born.resize(last)
	_normal.resize(last)
	_touching.resize(last)
	_clear.resize(last)
	if _landed.size() > last:
		_landed.resize(last)


func _clear_parcels() -> void:
	_pos.clear()
	_prev.clear()
	_vel.clear()
	_vol.clear()
	_rad.clear()
	_born.clear()
	_normal.clear()
	_touching.clear()
	_clear.clear()
	_landed.clear()
	_view.multimesh.visible_instance_count = 0
	_surface.visible = false


func _update_bounds() -> void:
	if _pos.is_empty():
		return
	_low = _pos[0]
	_high = _pos[0]
	_largest_radius = 0.0
	for k in _pos.size():
		_low = _low.min(_pos[k])
		_high = _high.max(_pos[k])
		_largest_radius = maxf(_largest_radius, _rad[k])


func _find(i: int) -> int:
	while _parent[i] != i:
		_parent[i] = _parent[_parent[i]]
		i = _parent[i]
	return i


func _union(a: int, b: int) -> void:
	var ra := _find(a)
	var rb := _find(b)
	if ra != rb:
		_parent[maxi(ra, rb)] = mini(ra, rb)

#endregion


## A cube from -1 to 1 on each axis (scaled to the box around a body).
static func _box_mesh() -> BoxMesh:
	if _box == null:
		_box = BoxMesh.new()
		_box.size = Vector3.ONE * 2.0
	return _box


static func _sphere_mesh() -> SphereMesh:
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 1.0
		_sphere.height = 2.0
		_sphere.radial_segments = 12
		_sphere.rings = 6
	return _sphere
