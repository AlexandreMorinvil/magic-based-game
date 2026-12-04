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
##
## Rocks are heavy to move too. They don't bounce, they grip the ground (friction above 1: pushing
## one along takes more than its weight in force), and lying on something they don't roll from a
## nudge and soon stop rolling. Characters push them only with the force a person has (see
## GameCharacter._keep_out_of_contacts()), so a light chunk slides away, a heavy rock doesn't budge.
## And a rock moving into a character meets an 80 kg body, not a wall: a heavy one keeps going and
## carries the character along or knocks it aside (see _plow_through_characters()).
##
## Rocks break. A hard knock against the ground or another rock is passed on to Breakage (from the
## rock striking: a rock lying still may be asleep), which decides what the blow does to each of
## the two: nothing, a crack, a dent, a split or a shatter, and a crater in the ground. Each rock
## has its own hidden flaws (`flaw`), and the cracks of earlier blows weaken it (`wear`).
##
## Rocks hold water. Matter lifted out of the terrain with water lying in a hollow of it (the stone
## cistern) takes the water along, and water poured into a hollow stays there: a WaterPocket child
## (`water_pocket`) keeps it in and adds its weight to the rock's. Its water is simulated, fixed to
## the rock (TankWater): it sloshes when the rock is swung, slops over the side, pours out when the
## rock is tipped, and characters and rocks in it wade, swim, float and make waves. Only rocks that
## hold water have one, and it costs nothing while its water lies still.
##
## A rock collides as one convex hull, unless that would close over a hollow worth getting into:
## then as the convex parts of its piece (TerrainPiece.parts: the cistern's floor and four walls),
## so rocks, water and characters fall or step into it.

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
## How rock rubs on what it lies on: the friction (above 1, it takes more force to slide a rock
## along than to lift it) and the bounce (none: heavy rock lands and stays).
const FRICTION := 1.3
const BOUNCE := 0.0
## Lying on something, a rock resists rolling: its spin slows by ROLL_RESISTANCE x gravity / its
## radius each second (a nudge that would set it rolling slower than that does nothing), and on top
## of its usual damping, by ROLL_DAMP more per second (1/s).
const ROLL_RESISTANCE := 0.1
const ROLL_DAMP := 2.0
## Turning slower than this (m/s at its surface), it is left alone: the physics engine stops it and
## puts it to sleep (it sleeps below about 0.03 m/s), and then it costs nothing. Writing its spin
## each step, even to zero, would wake it each time.
const STILL_SPIN := 0.01
## A rock that has lain still for SEAT_TIME (s) has settled into the ground: it resists rolling
## SEATED_ROLL_RESISTANCE instead, so pushing or rubbing against it hardly turns it, until it is
## knocked loose: tipped more than SEAT_TILT (rad) or moved more than SEAT_SHIFT (share of its
## size) from where it settled, or set moving faster than LOOSE_SPEED (m/s). Loose, it tumbles
## and topples freely again.
const SEAT_TIME := 0.3
const SEATED_ROLL_RESISTANCE := 0.5
const SEAT_TILT := 0.17
const SEAT_SHIFT := 0.25
const LOOSE_SPEED := 2.0
## Contacts it reports each step (see _init()). A rock rolling over the terrain can take 20 or more.
const CONTACTS_REPORTED := 32
## When a rock lying still gains more in a step than a person's push could give it, a character
## is taken to be the cause only if the excess is more than CHARACTER_KICK (m/s, or rad/s of
## spin), the character is within TOUCH_MARGIN (m) of the rock, and its centre within
## CHARACTER_REACH (m) of the rock's box.
const CHARACTER_KICK := 0.05
const TOUCH_MARGIN := 0.05
const CHARACTER_REACH := 1.2
## A rock carries a character along only if it was itself moving into it faster than this (m/s);
## slower, it is the character leaning on it (see _limit_character_push()).
const PLOW_SPEED := 0.5
## After pressing on a character, the rock stays awake this long (s): asleep, it would stop
## telling the character it lies on it (see _press_on_characters()).
const PRESS_AWAKE_TIME := 0.3

## Average size (m) of its bounding box.
var size := 1.0
## The matter it is made of, when it comes from the terrain (null for procedural stones until
## they are dented or broken: see get_piece()).
var piece: TerrainPiece
## How much stronger or weaker than its matter's strength this rock is (its own flaws): random
## from 0.8 to 1.25, so the same blow breaks one rock and not another.
var flaw := 1.0
## How cracked it is from earlier blows, 0 to Breakage.MAX_WEAR: it is that much weaker.
var wear := 0.0
## Water held in a hollow of it (null when it holds none and never did): see WaterPocket.
var water_pocket: WaterPocket

var _mesh_instance: MeshInstance3D
## What it collides as: one convex hull, or the convex parts of a hollow rock (TerrainPiece.parts).
var _collisions: Array[CollisionShape3D] = []
## What it touched in the last physics step (instance ids): only a new contact is a knock.
var _touching: Dictionary[int, bool] = {}
## Seconds since it last touched the ground (directly or through a rock lying on it).
var _off_ground_time := INF
var _knock_cooldown := 0.0
## The strongest knock of the last step, sent on the next frame (empty when none).
var _pending_knock: Dictionary = {}
## Settled into the ground (see SEAT_TIME), and how it lay then; how long it has lain still so far.
var _seated := false
var _seat := Transform3D.IDENTITY
var _still_time := 0.0
## Its velocity and spin as it was left for the next physics step (_integrate_forces() runs right
## after a step), and its velocity as it went into the last one.
var _last_velocity := Vector3.ZERO
var _last_spin := Vector3.ZERO
var _step_velocity := Vector3.ZERO
## Its spin as it went into the last step.
var _step_spin := Vector3.ZERO
## The hardest blow of the last step that Breakage should hear about, sent on the next frame
## (empty when none).
var _pending_blow: Dictionary = {}
## Seconds left before a blow can break it again (a fragment just born), and whether it is
## being broken (it is about to be replaced by its fragments).
var _break_cooldown := 0.0
var _breaking := false
## Mass of its matter alone (kg; -1 until it holds water, which adds to its mass), and whether its
## matter was found to have no hollow that could hold water (see WaterPocket.attach()).
var _matter_mass := -1.0
var _no_hollow := false
## Seconds left during which it must not fall asleep (see PRESS_AWAKE_TIME).
var _press_time := 0.0

static var _rock_material: PhysicsMaterial
static var _touch_query: PhysicsShapeQueryParameters3D
static var _flaws := _random_generator()


func _init() -> void:
	super()
	kind = &"rock"
	flaw = _flaws.randf_range(0.8, 1.25)
	material_kind = Surface.EARTH
	# Some chunks of earth (lumps, pieces that broke off) have a rounded underside: damp their
	# spin so they settle instead of rocking for seconds after landing.
	angular_damp = 1.8
	physics_material_override = _heavy_material()
	# Lying on the ground takes several contacts already: report enough to also see what else
	# touches it (a character leaning on it, a rock knocking into it).
	max_contacts_reported = CONTACTS_REPORTED
	# Before the characters move: a rock that ran into one pushes it on this frame (see
	# _plow_through_characters()).
	process_physics_priority = -1
	# Rocks are part of the battlefield: they never vanish on their own. When there are too
	# many, World puts the oldest resting one back into the ground.
	rest_lifetime = INF


## Builds the rock from matter taken out of the terrain. Placed at piece.center with no
## rotation, it sits exactly where that matter was. Call before adding it to the tree.
func build_from_piece(source: TerrainPiece) -> void:
	piece = source
	_add_visual(source.mesh, GameMaterials.terrain())
	_set_shapes(source.collision_shapes())
	mass = maxf(source.mass, 0.5)
	size = (source.dimensions.x + source.dimensions.y + source.dimensions.z) / 3.0


## Builds a procedural stone of the given dimensions (m) and mass (kg, or the engine default).
## Call before adding it to the tree.
func build(dimensions: Vector3, seed_value: int, rock_mass: float = -1.0) -> void:
	var mesh := RockMesh.build(dimensions, seed_value, 0.13)
	_add_visual(mesh, GameMaterials.rock())
	var shapes: Array[ConvexPolygonShape3D] = [mesh.create_convex_shape(true, false) as ConvexPolygonShape3D]
	_set_shapes(shapes)
	size = (dimensions.x + dimensions.y + dimensions.z) / 3.0
	if rock_mass > 0.0:
		mass = rock_mass


func get_radius() -> float:
	return size * 0.5


func get_volume() -> float:
	return piece.volume if piece != null else super()


## The matter the rock is made of. A procedural stone gets one the first time it is asked (when a
## blow is hard enough to dent or break it), shaped like its mesh, as heavy as it is.
func get_piece() -> TerrainPiece:
	if piece == null and _mesh_instance != null and _mesh_instance.mesh != null:
		piece = _piece_from_mesh(_mesh_instance.mesh)
	return piece


## How the rock's matter stands up to blows (a procedural stone is stone).
func get_mechanics() -> MatterMechanics:
	return piece.get_mechanics() if piece != null else MatterMechanics.of(TerrainMaterials.STONE)


## True while a blow is breaking it: it is about to be replaced by its fragments.
func is_breaking() -> bool:
	return _breaking


## True if a blow may break or dent it now (not a fragment just born, not already breaking).
func can_break() -> bool:
	return not _breaking and _break_cooldown <= 0.0 and not is_emerging() and not is_dissolving() and is_inside_tree()


## Marks it as being broken (Breakage replaces it with its fragments once they are ready).
func begin_breaking() -> void:
	_breaking = true


## It didn't come apart after all (Breakage found no way to cut it).
func cancel_breaking() -> void:
	_breaking = false


## A fragment just broken off: blows don't break it again for `seconds`.
func hold_together(seconds: float) -> void:
	_break_cooldown = maxf(_break_cooldown, seconds)


## Shows the piece's new shape (after a dent): its mesh, and its hull (or parts) for collisions.
## The piece's mesh must have been rebuilt (TerrainPiece.build_mesh()).
func reshape() -> void:
	if piece == null or piece.mesh == null or piece.hull.size() < 4:
		return
	_mesh_instance.mesh = piece.mesh
	_mesh_instance.material_override = GameMaterials.terrain()
	_set_shapes(piece.collision_shapes())
	size = (piece.dimensions.x + piece.dimensions.y + piece.dimensions.z) / 3.0
	_no_hollow = false
	if water_pocket != null:
		water_pocket.rebuild() # The dent may have changed its hollow.


## Mass (kg) of the rock's matter, without the water it holds.
func get_matter_mass() -> float:
	return _matter_mass if _matter_mass >= 0.0 else mass


## Water it holds weighs `water_mass` kg: the rock weighs its matter plus that.
func set_held_water_mass(water_mass: float) -> void:
	if _matter_mass < 0.0:
		_matter_mass = mass
	mass = maxf(_matter_mass + water_mass, 0.5)


## Volume of water (m³) it holds in a hollow.
func get_held_water() -> float:
	return water_pocket.held_volume() if water_pocket != null else 0.0


## True if its matter was found to have no hollow that could hold water.
func has_no_hollow() -> bool:
	return _no_hollow


func mark_no_hollow() -> void:
	_no_hollow = true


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
	_step_velocity = _last_velocity
	_step_spin = _last_spin
	if _press_on_characters(state):
		_press_time = PRESS_AWAKE_TIME
	_limit_character_push(state)
	super(state)
	_off_ground_time += state.step
	_knock_cooldown -= state.step
	var touching: Dictionary[int, bool] = {}
	var lying_on := false
	for i in state.get_contact_count():
		var id := state.get_contact_collider_id(i)
		var other := instance_from_id(id) as CollisionObject3D
		if other == null:
			continue
		var other_rock := other as Rock
		var ground := other_rock == null and other.collision_layer & GROUND_LAYERS != 0
		if ground or (other_rock != null and other_rock.is_on_ground()):
			_off_ground_time = 0.0
			lying_on = true
		if touching.has(id):
			continue
		touching[id] = true
		if _touching.has(id) or _knock_cooldown > 0.0 or (other_rock == null and not ground):
			continue # Still touching, too soon, or not something a rock knocks (characters take hits).
		if other_rock != null and not _strikes(other_rock, state.get_contact_local_normal(i)):
			continue # Both rocks of a pair may see the contact: the striking one sends the knock.
		_consider_knock(state, i, other_rock, ground)
	_touching = touching
	_update_seat(state, lying_on and holder == null)
	if lying_on and holder == null:
		_resist_rolling(state)
	_last_velocity = state.linear_velocity
	_last_spin = state.angular_velocity


## Takes back what a character did to the rock in the last step beyond the push a person has
## (GameCharacter.PUSH_FORCE). To the physics engine a moving character is infinitely heavy: in
## the rare step where one touches a rock despite keeping its distance (see
## GameCharacter._keep_out_of_contacts()), the rock would be shoved or spun whatever its weight.
## A rock moving fast is left alone: it is the one striking (see PhysicalObject), and so is a rock
## given a blow meant to move it (shove()).
func _limit_character_push(state: PhysicsDirectBodyState3D) -> void:
	if holder != null or _shoved or _last_velocity.length_squared() > LOOSE_SPEED * LOOSE_SPEED:
		return
	var push := GameCharacter.PUSH_FORCE * state.step / maxf(mass, 0.1)
	var gained := state.linear_velocity - _last_velocity
	gained.y = maxf(gained.y, 0.0) # Down is gravity.
	var excess := gained - gained.limit_length(push)
	var spun := state.angular_velocity - _last_spin
	var excess_spin := spun - spun.limit_length(push / maxf(get_radius(), 0.1))
	if excess.length_squared() < CHARACTER_KICK * CHARACTER_KICK and excess_spin.length_squared() < CHARACTER_KICK * CHARACTER_KICK:
		return # Nothing a character could have done (a rock settling, small knocks).
	# Lying on the ground, the rock reports only the ground's many contacts: look around it.
	if not _character_against(state):
		return
	# The step just taken moved and turned the rock with the velocities it ended with: take back
	# the excess motion too, not just the velocities.
	var corrected := state.transform
	corrected.origin -= excess * state.step
	var turn := excess_spin.length() * state.step
	if turn > 1e-6:
		corrected.basis = Basis(excess_spin / excess_spin.length(), -turn) * corrected.basis
	state.transform = corrected
	state.linear_velocity -= excess
	state.angular_velocity -= excess_spin


## To the physics engine a character is infinitely heavy, so a rock flying or rolling into one
## stopped dead against it, as against a wall (a 3 t rock lost half its speed on an 80 kg dummy).
## After each physics step, before the characters move, the rock reads the blow each character it
## ran into gave it, and turns that into the collision of two real bodies: against a body of the
## character's mass the rock would only have lost the share M / (m + M) of it, so it gets the rest
## back, and the character takes the push the rock gave it (less what a hit's knockback already
## gave it). Both end up moving together: a heavy rock keeps going and carries the character along,
## a light one is stopped.
## A character standing on the ground can't be pushed down: pressed from above, only sideways. Along
## a blow slanting by `flat` (its horizontal share) it is as heavy as M / flat²: a rock sliding off
## its shoulder shoves it aside and goes on falling, one coming down square on its head is stopped
## by it (its weight then bears down on it: see GameCharacter.add_load()).
func _plow_through_characters() -> void:
	if sleeping or _step_velocity.length_squared() < PLOW_SPEED * PLOW_SPEED:
		return # Lying still: nothing to plow with (a character leaning on it is _limit_character_push()).
	var state := PhysicsServer3D.body_get_direct_state(get_rid())
	if state == null:
		return
	var blows: Dictionary[GameCharacter, Vector3] = {}
	var levers: Dictionary[GameCharacter, Vector3] = {}
	var center := state.transform.origin + state.center_of_mass
	var solved_speed := state.linear_velocity.length()
	var solved_spin := state.angular_velocity.length()
	for i in state.get_contact_count():
		var character := instance_from_id(state.get_contact_collider_id(i)) as GameCharacter
		if character == null:
			continue
		var impulse := state.get_contact_impulse(i)
		blows[character] = blows.get(character, Vector3.ZERO) + impulse
		levers[character] = levers.get(character, Vector3.ZERO) + (state.get_contact_local_position(i) - center).cross(impulse)
	var plowed := false
	for character: GameCharacter in blows:
		var blow: Vector3 = blows[character]
		if blow.length_squared() < 1e-4:
			continue
		var into := -blow.normalized() # The way the rock pressed on the character.
		var was := _step_velocity.dot(into)
		if was < PLOW_SPEED:
			continue # The rock wasn't moving into it: the character ran into the rock.
		plowed = true
		var flat := Vector2(into.x, into.z).length()
		var standing := into.y < 0.0 and character.is_on_floor()
		var heavy := character.mass / maxf(flat * flat, 1e-4) if standing else character.mass
		var share := 1.0 / (mass + heavy)
		var velocity := linear_velocity - blow * share
		# Split by mass alone, a spinning rock could get back more than it had: never faster than
		# it was going.
		velocity -= into * maxf(velocity.dot(into) - was, 0.0)
		linear_velocity = velocity
		angular_velocity -= state.inverse_inertia_tensor * levers[character] * (mass * share)
		# The character takes the push the rock gave it (the share of the blow a body as heavy as it
		# is along the blow takes: no more momentum than the rock lost), up to moving on with the
		# rock. A hit's knockback already gave it some: only what goes beyond is added.
		var speed := blow.length() * share
		var along := velocity.dot(into)
		var away := into
		if standing:
			# Pushed aside, as fast as it must go to make way for the rock along the blow.
			var slant := maxf(flat, 0.15)
			speed /= slant
			along /= slant
			away = Vector3(into.x, 0.0, into.z)
			if flat < 0.05:
				away = character.get_center() - center
				away.y = 0.0
				if away.length_squared() < 0.0001:
					away = -character.get_facing_direction()
		away = away.normalized()
		var id := character.get_instance_id()
		if _hit_knockbacks.has(id):
			var knocked := minf(_hit_knockbacks[id] / character.mass, speed)
			_hit_knockbacks[id] -= knocked * character.mass
			speed -= knocked
		var gain := minf(along - character.velocity.dot(away), speed)
		if gain > 0.05:
			character.apply_push(away * gain, mass * along)
	if plowed:
		# Whatever it gets back, never more than it had going into the step (plus what gravity
		# gave it): running into a character never speeds a rock up or sets it spinning. Flung
		# about by a character it lies on, a rock would break when it lands.
		linear_velocity = linear_velocity.limit_length(maxf(_step_velocity.length() + get_free_gravity() * state.step, solved_speed))
		angular_velocity = angular_velocity.limit_length(maxf(_step_spin.length(), solved_spin))
		# What goes into the next step (see _integrate_forces()).
		_last_velocity = linear_velocity
		_last_spin = angular_velocity


## Tells each character the rock pressed on in the last step how hard it did (see
## GameCharacter.add_load(), which decides whether that pins or crushes it). The blow it gave a
## character only counts as far as what drives the rock into it: its weight, and for a rock
## held by magic the hold pushing it there plus, as much as the hold pushes it, its weight (the
## magic no longer holds it up: it bears down with it). A knock is a hit instead (see
## PhysicalObject), and a character walking into a rock lying still is never pressed against a
## wall by it. Returns true if it pressed on any.
func _press_on_characters(state: PhysicsDirectBodyState3D) -> bool:
	var pushes: Dictionary[GameCharacter, Vector3] = {}
	var points: Dictionary[GameCharacter, Vector3] = {}
	var amounts: Dictionary[GameCharacter, float] = {}
	for i in state.get_contact_count():
		var character := instance_from_id(state.get_contact_collider_id(i)) as GameCharacter
		if character == null:
			continue
		var impulse := state.get_contact_impulse(i)
		pushes[character] = pushes.get(character, Vector3.ZERO) - impulse
		points[character] = points.get(character, Vector3.ZERO) + state.get_contact_collider_position(i) * impulse.length()
		amounts[character] = amounts.get(character, 0.0) + impulse.length()
	if pushes.is_empty():
		return false
	var gravity := get_free_gravity()
	var weight := mass * gravity
	var pressed_any := false
	for character: GameCharacter in pushes:
		var push: Vector3 = pushes[character] / state.step
		var strength := push.length()
		if strength < 1.0:
			continue
		var direction := push / strength
		var down := maxf(-direction.y, 0.0)
		var force := 0.0
		if holder == null:
			force = minf(strength, weight * down)
		else:
			var driven := minf(strength, maxf(_hold_push.dot(direction), 0.0))
			force = driven + weight * down * clampf(driven / maxf(_hold_force, 1.0), 0.0, 1.0)
		if force <= 0.0:
			continue
		var at: Vector3 = points[character] / maxf(amounts[character], 1e-6)
		character.add_load(direction * force / gravity, self, at)
		pressed_any = true
	return pressed_any


## Lying on the ground or on rocks: rolling slows by a fixed amount each step (so a small push
## never starts it, and a settled rock takes a strong one) and dies away quicker. Sliding is left
## to the friction.
func _resist_rolling(state: PhysicsDirectBodyState3D) -> void:
	var spin := state.angular_velocity
	if spin.length() * maxf(get_radius(), 0.1) < STILL_SPIN:
		return # As good as still: setting its spin (even to zero) would keep it awake for ever.
	var resistance := SEATED_ROLL_RESISTANCE if _seated else ROLL_RESISTANCE
	var slowed := maxf(spin.length() - resistance * get_free_gravity() / maxf(get_radius(), 0.1) * state.step, 0.0)
	state.angular_velocity = spin.limit_length(slowed) * exp(-ROLL_DAMP * state.step)


## True if it has settled into the ground (see SEAT_TIME).
func is_seated() -> bool:
	return _seated


## Settles the rock once it has lain still long enough, and knocks it loose when it is lifted,
## tipped, moved away or sent flying.
func _update_seat(state: PhysicsDirectBodyState3D, lying: bool) -> void:
	var still := lying and state.linear_velocity.length_squared() < 0.0225 and state.angular_velocity.length_squared() < 0.09
	_still_time = _still_time + state.step if still else 0.0
	if _seated:
		var tilt := _seat.basis.get_rotation_quaternion().angle_to(state.transform.basis.get_rotation_quaternion())
		var shift := _seat.origin.distance_to(state.transform.origin)
		var supported := holder == null and _off_ground_time < GROUND_MEMORY
		if not supported or tilt > SEAT_TILT or shift > SEAT_SHIFT * size or state.linear_velocity.length() > LOOSE_SPEED:
			_seated = false
	elif _still_time >= SEAT_TIME:
		_seated = true
		_seat = state.transform


func _physics_process(delta: float) -> void:
	super(delta)
	if _break_cooldown > 0.0:
		_break_cooldown -= delta
	_press_time = maxf(_press_time - delta, 0.0)
	if can_sleep != (_press_time <= 0.0):
		can_sleep = _press_time <= 0.0
	if is_inside_tree() and not freeze and not is_dissolving():
		_plow_through_characters()
	if not _pending_knock.is_empty() and _world != null and not is_dissolving():
		var at: Vector3 = _pending_knock["at"]
		_pending_knock.erase("at")
		_world.emit_effect(&"impact", at, _pending_knock)
	_pending_knock = {}
	if not _pending_blow.is_empty():
		var blow := _pending_blow
		_pending_blow = {}
		var other: Variant = blow["other"] # Untyped: it may have been freed since.
		if _world != null and _world.breakage != null and is_instance_valid(other) and not is_dissolving():
			_world.breakage.knock(self, other as Node, blow)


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
	_consider_blow(state, index, normal, speed, reduced_mass)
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


## Keeps the blow of a new contact `index` (closing at `speed` m/s along `normal`, which points
## from the other body to this rock) if it is the hardest of the step: Breakage hears about it on
## the next frame. Its energy is half the push the two gave each other times their closing speed
## (a knock that doesn't bounce), measured on every contact point between them: a rock struck
## while it lies on the ground is pinned against it and takes more than a free one.
func _consider_blow(state: PhysicsDirectBodyState3D, index: int, normal: Vector3, speed: float, reduced_mass: float) -> void:
	if _world == null or _world.breakage == null:
		return
	var id := state.get_contact_collider_id(index)
	var impulse := 0.0
	var centroid := Vector3.ZERO
	var points := 0
	for k in state.get_contact_count():
		if state.get_contact_collider_id(k) == id:
			impulse += absf(state.get_contact_impulse(k).dot(normal))
			centroid += state.get_contact_local_position(k)
			points += 1
	centroid /= float(maxi(points, 1))
	var spread := 0.0
	for k in state.get_contact_count():
		if state.get_contact_collider_id(k) == id:
			spread = maxf(spread, centroid.distance_to(state.get_contact_local_position(k)))
	var energy := minf(0.5 * speed * maxf(impulse, reduced_mass * speed), 0.5 * mass * speed * speed)
	if energy < Breakage.MIN_ENERGY:
		return
	if not _pending_blow.is_empty() and float(_pending_blow["energy"]) >= energy:
		return
	_pending_blow = {"other": instance_from_id(id), "at": centroid, "normal": normal, "speed": speed, "energy": energy, "spread": spread}


## Box around the rock in the world, as it is turned now (or placed at `at`).
func get_world_bounds(at: Transform3D = global_transform) -> AABB:
	if _mesh_instance == null or _mesh_instance.mesh == null:
		return AABB(at.origin - Vector3.ONE * get_radius(), Vector3.ONE * size)
	return at * _mesh_instance.mesh.get_aabb()


## True if a character is pressed against the rock, and no rock that is held or moving fast is
## (a rock knocking into it moves it for real).
func _character_against(state: PhysicsDirectBodyState3D) -> bool:
	if _world == null or _collisions.is_empty():
		return false
	var around := get_world_bounds(state.transform).grow(CHARACTER_REACH)
	var near := false
	for child in _world.characters.get_children():
		var character := child as GameCharacter
		if character != null and around.has_point(character.get_center()):
			near = true
			break
	if not near:
		return false
	if _touch_query == null:
		_touch_query = PhysicsShapeQueryParameters3D.new()
		_touch_query.collision_mask = PhysicsLayers.CHARACTERS | PhysicsLayers.OBJECTS
		_touch_query.margin = TOUCH_MARGIN
	_touch_query.exclude = [get_rid()]
	var leaning := false
	for collision in _collisions:
		_touch_query.shape = collision.shape
		_touch_query.transform = state.transform * collision.transform
		for found in state.get_space_state().intersect_shape(_touch_query, 8):
			var other: Object = found["collider"]
			if other is CharacterBody3D:
				leaning = true
			elif other is PhysicalObject and ((other as PhysicalObject).holder != null or (other as PhysicalObject).get_recent_speed() > LOOSE_SPEED):
				return false
	return leaning


## True if it is terrain matter lying free, which could settle back into the ground.
func can_settle() -> bool:
	return piece != null and holder == null and not is_emerging() and not is_dissolving() and not _breaking


## A piece shaped like a procedural stone's mesh (the space inside all its faces), centred on
## the rock's origin, as heavy as the rock.
func _piece_from_mesh(mesh: Mesh) -> TerrainPiece:
	var faces := mesh.get_faces()
	var normals := PackedVector3Array()
	var offsets := PackedFloat32Array()
	for t in range(0, faces.size() - 2, 3):
		var a := faces[t]
		var n := (faces[t + 2] - a).cross(faces[t + 1] - a)
		if n.length_squared() < 1e-10:
			continue
		n = n.normalized()
		if n.dot(a + faces[t + 1] + faces[t + 2]) < 0.0:
			n = -n # Faces point away from the middle.
		var offset := n.dot(a)
		var duplicate := false
		for k in normals.size():
			if normals[k].dot(n) > 0.995 and absf(offsets[k] - offset) < 0.02:
				duplicate = true
				break
		if not duplicate:
			normals.append(n)
			offsets.append(offset)
	if normals.is_empty():
		return null
	var bounds := mesh.get_aabb()
	var spacing := clampf((bounds.size.x + bounds.size.y + bounds.size.z) / 3.0 / 7.0, 0.05, 0.34)
	var shape := func(p: Vector3) -> float:
		var outside := -INF
		for k in normals.size():
			outside = maxf(outside, normals[k].dot(p) - offsets[k])
		return -outside
	return TerrainPiece.from_shape(shape, bounds, spacing, TerrainMaterials.STONE, mass, Vector3.ZERO)


static func _random_generator() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng


func _add_visual(mesh: Mesh, material: Material) -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = mesh
	_mesh_instance.material_override = material
	add_child(_mesh_instance)
	visual_root = _mesh_instance


## Collides as `shapes` (one hull, or the parts of a hollow rock): the shapes it has are reused,
## and any left over removed.
func _set_shapes(shapes: Array[ConvexPolygonShape3D]) -> void:
	var disabled := not _collisions.is_empty() and _collisions[0].disabled
	while _collisions.size() > shapes.size():
		var extra: CollisionShape3D = _collisions.pop_back()
		remove_child(extra)
		extra.queue_free()
	for k in shapes.size():
		if k < _collisions.size():
			_collisions[k].shape = shapes[k]
			continue
		var collision := CollisionShape3D.new()
		collision.shape = shapes[k]
		collision.disabled = disabled
		_collisions.append(collision)
		add_child(collision)


static func _heavy_material() -> PhysicsMaterial:
	if _rock_material == null:
		_rock_material = PhysicsMaterial.new()
		_rock_material.friction = FRICTION
		_rock_material.rough = true
		_rock_material.bounce = BOUNCE
	return _rock_material
