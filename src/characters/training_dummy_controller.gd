class_name TrainingDummyController
extends CharacterController
## Drives the training dummy. It stands at its post facing its target (the player). After a
## knockback it waits until it has settled, then hops back to its post.
##
## It can also bend (set_attacks(), from the pause menu): it then stands as a turret and attacks
## its target with its own magic (the dummy's ElementalMagic, dormant until then), through the same
## logical buttons a player uses. One attack: it aims at the ground near it and tears a chunk of
## earth out, or at water and draws some out (picking its water technique as a player does: Ball for
## a throw, small or large, or Wave for a large wave); it waits until it holds it, aims where its
## target will be when it gets there, charges and throws (or sends large water down as a wave
## running at its target). Earth, water or both in turn; small, large or both.
## A hit that staggers it makes it lose what it holds. It draws water only within reach of it, so
## for water it moves its post to the shore of the water nearest its target.

## What it attacks with: nothing (it only stands there), earth, water, or both in turn.
enum Attacks { OFF, EARTH, WATER, BOTH }
## How big its attacks are: small, large, or now and then large (`large_share`).
enum Sizes { SMALL, LARGE, MIXED }
## Where one attack is: resting before the next, aiming at the earth or water it takes, waiting
## until it holds it, aiming its throw.
enum Step { REST, GATHER, RAISE, AIM }

## Water shallower than this (m) is no more than a puddle: its post for water can be in it.
const SHORE_DEPTH := 0.1

## Seconds of calm before it heads back to its post.
@export var return_delay := 1.2
## Distance (m) from its post that counts as "home".
@export var home_tolerance := 0.35

@export_group("Bending")
## Seconds it rests after a small attack, and after a large one.
@export var attack_interval := 2.0
@export var large_attack_interval := 3.5
## Share of its target's movement it allows for (1: it aims where the target will be if it keeps
## going the same way).
@export var lead := 0.9
## Most it misses by (m), at random.
@export var spread := 0.7
## Width (m) of the chunk of earth it tears out for a small and for a large attack.
@export var small_rock_size := 0.7
@export var large_rock_size := 1.7
## Water (m³) it draws for a small attack, and for a large one (thrown as a ball, or sent as a wave).
@export var small_water_volume := 0.35
@export var large_water_volume := 5.0
## Share of its large water attacks sent as a wave along the ground instead of thrown.
@export var wave_share := 0.5
## With MIXED sizes, the share of its attacks that are large.
@export var large_share := 0.35
## How long (s) it aims at the earth or water before it takes it, aims before it throws, and
## charges a throw.
@export var gather_time := 0.25
@export var aim_time := 0.35
@export var charge_time := 0.45
## Longest it waits (s) to hold what it took before it gives the attack up.
@export var raise_timeout := 3.0
## Height of its eyes above its feet (m): where it aims from.
@export var eye_height := 1.7
## How high above its target's feet (m) it throws rock, water, and large water (so it meets its
## body, not the ground in front of it).
@export var rock_aim_height := 0.7
@export var water_aim_height := 0.9
@export var large_water_aim_height := 0.5

## What it faces and attacks. Set by Main (the player).
var target: Node3D
var attacks := Attacks.OFF
var sizes := Sizes.SMALL

var _calm_time := 0.0
var _step := Step.REST
## Seconds in the current step, and left to rest.
var _step_time := 0.0
var _rest := 1.0
## The attack under way: water or earth, large or small, sent as a wave, and where it aims to take
## its earth or water (INF until found).
var _water := false
var _large := false
var _as_wave := false
var _source := Vector3.INF
var _tries := 0
## Where it misses by this attack (m, level).
var _miss := Vector3.ZERO
## The trigger down last tick (the button's pressed and released come from it).
var _was_primary := false
## Earth next, when it attacks with both.
var _earth_next := true
## Whether it found water to draw from when its attacks were set: without, it throws earth only.
var _water_near := true
## Its post in the scene, and where it faces there (its post for water is found at the shore).
var _home := Vector3.INF
var _home_yaw := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func update_intent(intent: CharacterIntent, character: GameCharacter, delta: float) -> void:
	if target != null:
		intent.face_aim = true
		intent.aim_direction = (target.global_position - character.global_position).normalized()
	if attacks != Attacks.OFF:
		_bend(intent, character, delta)
	if character.is_staggered() or not character.is_on_floor():
		_calm_time = 0.0
		return
	_calm_time += delta
	var to_home := character.spawn_position - character.global_position
	to_home.y = 0.0
	if to_home.length() <= home_tolerance or _calm_time < return_delay:
		return
	# Movement in world space: view yaw 0 means "forward" is -Z.
	intent.view_yaw = 0.0
	intent.move = Vector2(to_home.x, -to_home.z).normalized() * clampf(to_home.length() / 1.5, 0.3, 1.0)


## Sets what it attacks with and how big (see Attacks and Sizes), waking its magic or putting it to
## sleep. For water it moves its post to the shore of the water nearest its target, and back to its
## own post without. Returns a line for the HUD about what it does now.
func set_attacks(new_attacks: Attacks, new_sizes: Sizes) -> String:
	var character := get_parent() as GameCharacter
	if character == null or character.magic == null:
		return "The training dummy can't bend"
	if not _home.is_finite():
		_home = character.spawn_position
		_home_yaw = character.spawn_yaw
	attacks = new_attacks
	sizes = new_sizes
	character.magic.cancel_all(true)
	character.magic.dormant = attacks == Attacks.OFF
	_was_primary = false
	_earth_next = true
	_rest_for(1.5)
	var post := _home
	var yaw := _home_yaw
	var note := ""
	_water_near = true
	if attacks == Attacks.WATER or attacks == Attacks.BOTH:
		var shore := _find_water_post(character)
		if shore.is_finite():
			post = shore
			var facing := (target.global_position - shore) if target != null else Vector3.FORWARD
			yaw = atan2(-facing.x, -facing.z)
			note = " (it moved to the water's edge)"
		else:
			_water_near = false
			note = " (no water anywhere near: it throws earth only)"
	if post.distance_to(character.spawn_position) > 0.01:
		character.set_spawn(post, yaw)
		character.reset_to_spawn()
	if attacks == Attacks.OFF:
		return "Training dummy: stands still"
	var what: String = ["", "earth", "water", "earth and water"][attacks]
	var how: String = ["small", "large", "small and large"][sizes]
	return "Training dummy: throws %s, %s%s" % [what, how, note]

#region Bending

## One tick of its attacks (see Step): works out its aim and what it does with its buttons.
func _bend(intent: CharacterIntent, character: GameCharacter, delta: float) -> void:
	var magic := character.magic as ElementalMagic
	if magic == null or magic.dormant:
		return
	_step_time += delta
	var primary := false
	var ability := _ability_in_hand(magic)
	var aim := Vector3.INF
	var exact := false
	if _step != Step.REST and (character.is_staggered() or not _target_alive()):
		# Knocked about (or its target is down), it loses its hold on what it took.
		if ability != null and ability.is_active():
			intent.button(&"secondary").set_state(true, true, false)
		_rest_for(attack_interval)
	match _step:
		Step.REST:
			_rest -= delta
			if _rest <= 0.0 and character.is_on_floor() and not character.is_staggered() and _target_alive() and (ability == null or not ability.is_active()):
				_begin_attack()
		Step.GATHER:
			var wanted := &"water" if _water else &"earth"
			if magic.element == null or magic.element.id != wanted:
				intent.switch_element_pressed = true
				_step_time = 0.0
			elif ability != null:
				_prepare(ability)
				if _water:
					intent.technique = _water_technique()
				if not _source.is_finite():
					_source = _water_spot(character) if _water else _earth_spot(character)
					if not _source.is_finite():
						_give_up()
				aim = _source
				if _source.is_finite() and _step_time >= gather_time:
					var preview := ability.get_target_preview()
					var kind: StringName = preview.get("kind", &"")
					if preview.get("valid", false) and kind in [&"extract", &"water", &"water_body"]:
						primary = true
						_enter(Step.RAISE)
					else:
						_try_again()
		Step.RAISE:
			aim = _lead_point(character, 0.0)
			var bending := ability as WaterBendingAbility
			if _as_wave and bending != null and (bending.is_raising() or bending.is_steering()):
				pass # A wave rising out of the pond, then running: it steers it at its target (its aim).
			elif _as_wave and bending != null and _step_time > 0.1 and not bending.is_active():
				_rest_for(large_attack_interval) # (Its wave has run out of drive.)
			elif ability == null or (_step_time > 0.1 and not ability.is_active()):
				_rest_for(1.0) # Nothing came: try again soon.
			elif ability.is_holding():
				_miss = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).limit_length(1.0) * spread
				_enter(Step.AIM)
			elif _step_time > raise_timeout:
				intent.button(&"secondary").set_state(true, true, false)
				_rest_for(attack_interval)
		Step.AIM:
			aim = _lead_point(character, _throw_speed(ability)) + Vector3.UP * _aim_height()
			exact = true
			if ability == null or not ability.is_holding():
				_rest_for(attack_interval) # Lost it (taken, broken, out of energy).
			elif ability is WaterBendingAbility and (ability as WaterBendingAbility).is_contested():
				_step_time = 0.0 # Someone pulls at its water: it holds on, and aims again after.
			elif _as_wave:
				if _step_time >= aim_time * 2.0:
					primary = true # (Wave picked: a click sends it.)
					_rest_for(large_attack_interval)
			elif _step_time < aim_time + charge_time:
				primary = _step_time >= aim_time
			else:
				_rest_for(large_attack_interval if _large else attack_interval) # Let go: it throws.
	_press(intent, primary)
	_aim(intent, character, aim, exact)


## Starts an attack: earth or water, small or large.
func _begin_attack() -> void:
	match attacks:
		Attacks.EARTH:
			_water = false
		Attacks.WATER:
			_water = true
		Attacks.BOTH:
			_water = not _earth_next
			_earth_next = not _earth_next
	match sizes:
		Sizes.SMALL:
			_large = false
		Sizes.LARGE:
			_large = true
		Sizes.MIXED:
			_large = _rng.randf() < large_share
	if not _water_near:
		_water = false
	_as_wave = _water and _large and _rng.randf() < wave_share
	_source = Vector3.INF
	_tries = 0
	_enter(Step.GATHER)


## Sets the ability in hand up for this attack: the size of the chunk, or how much water.
func _prepare(ability: Ability) -> void:
	var rocks := ability as RockManipulationAbility
	if rocks != null:
		rocks.chunk_size = clampf(large_rock_size if _large else small_rock_size, rocks.data.min_chunk_size, rocks.data.max_chunk_size)
	var water := ability as WaterBendingAbility
	if water != null:
		water.draw_volume = minf(large_water_volume if _large else small_water_volume, water.get_capacity())


## The water technique for this attack (picked through its intent, as the number keys do for a
## player): Wave for a large wave, Ball for a throw.
func _water_technique() -> StringName:
	return WaterBendingAbility.WAVE if _as_wave else WaterBendingAbility.BALL


## What it aimed at can't be taken: another spot, or, after a few, a small attack instead of a
## large one, and then no attack this time.
func _try_again() -> void:
	_tries += 1
	_source = Vector3.INF
	_step_time = 0.0
	if _tries == 3 and _large:
		_large = false
		_as_wave = false
	elif _tries > 5:
		_give_up()


func _give_up() -> void:
	if attacks == Attacks.BOTH:
		_earth_next = not _water # (The other element next time.)
	_rest_for(1.0)


func _rest_for(seconds: float) -> void:
	_rest = seconds
	_enter(Step.REST)


func _enter(step: Step) -> void:
	_step = step
	_step_time = 0.0


## The ability of the element in hand that it attacks with, or null.
func _ability_in_hand(magic: MagicSystem) -> Ability:
	for ability in magic.abilities:
		if ability is RockManipulationAbility or ability is WaterBendingAbility:
			return ability
	return null


func _target_alive() -> bool:
	var character := target as GameCharacter
	return target != null and (character == null or not character.is_dead)


## The trigger (`primary`) this tick, pressed and released as a player's would be.
func _press(intent: CharacterIntent, primary: bool) -> void:
	intent.button(&"primary").set_state(primary, primary and not _was_primary, _was_primary and not primary)
	_was_primary = primary


## Aims from its eyes at `point` (or at its target, when INF). Its abilities read the aim as they
## read a player's crosshair; an `exact` aim is where to throw (CharacterIntent.aim_exact).
func _aim(intent: CharacterIntent, character: GameCharacter, point: Vector3, exact := false) -> void:
	if not point.is_finite():
		if target == null:
			return
		point = target.global_position + Vector3.UP * 1.0
	var eye := character.global_position + Vector3.UP * eye_height
	var direction := point - eye
	if direction.length_squared() < 1e-4:
		return
	direction = direction.normalized()
	intent.aim_origin = eye
	intent.aim_direction = direction
	# (A little past the point, so a ray along the aim reaches it, unless it is where to throw.)
	intent.aim_point = point if exact else point + direction * 0.6
	intent.aim_normal = Vector3.UP
	intent.aim_has_hit = true
	intent.aim_exact = exact
	intent.face_aim = true


## How high above its target's feet it throws what it holds now (see rock_aim_height).
func _aim_height() -> float:
	if not _water:
		return rock_aim_height
	return large_water_aim_height if _large else water_aim_height


## Where to throw so it meets its target: where its target's feet will be after the flight (at
## `speed` m/s; 0: where they are now), allowing for `lead` of its movement, missed by `_miss`.
func _lead_point(character: GameCharacter, speed: float) -> Vector3:
	if target == null:
		return Vector3.INF
	var feet := target.global_position
	var moving := Vector3.ZERO
	var body := target as CharacterBody3D
	if body != null:
		moving = Vector3(body.velocity.x, 0.0, body.velocity.z)
	var time := 0.0
	if speed > 0.0:
		time = Vector2(feet.x - character.global_position.x, feet.z - character.global_position.z).length() / speed
	return feet + moving * time * lead + _miss


## How fast (m/s) what it holds will fly when it lets go after charging `charge_time`: as the
## ability works it out when it throws.
func _throw_speed(ability: Ability) -> float:
	var rocks := ability as RockManipulationAbility
	if rocks != null and is_instance_valid(rocks.rock):
		var data := rocks.data
		var charge := clampf(charge_time / data.charge_time, 0.0, 1.0)
		var slowest := data.min_throw_speed
		if rocks.rock.mass > data.big_hold_mass:
			slowest = maxf(data.min_throw_speed * pow(data.big_hold_mass / rocks.rock.mass, 0.3), data.min_heavy_throw_speed)
		return clampf(sqrt(2.0 * data.throw_energy / rocks.rock.mass), slowest, data.max_throw_speed) * lerpf(1.0, data.charge_speed_multiplier, charge)
	var water := ability as WaterBendingAbility
	if water != null:
		if _as_wave:
			return WaterWave.SPEED
		var charge := clampf(charge_time / water.data.charge_time, 0.0, 1.0)
		var held := water.shell.get_volume() if is_instance_valid(water.shell) else water.draw_volume
		return water.get_throw_speed(held) * lerpf(1.0, water.data.charge_speed_multiplier, charge)
	return 15.0


## Ground to tear a chunk out of: in front of it, towards its target, a little to one side or the
## other each time (so it doesn't dig one deep hole).
func _earth_spot(character: GameCharacter) -> Vector3:
	var feet := character.global_position
	var toward := (target.global_position - feet) if target != null else -character.global_basis.z
	toward.y = 0.0
	if toward.length_squared() < 1e-4:
		toward = Vector3.FORWARD
	var distance := _rng.randf_range(2.6, 4.0) + (0.9 if _large else 0.0)
	var flat := toward.normalized().rotated(Vector3.UP, _rng.randf_range(-1.1, 1.1)) * distance
	return feet + flat + Vector3.DOWN * 0.3


## Water to draw from: the deepest within reach of it (draw range), nearer first; INF if none.
func _water_spot(character: GameCharacter) -> Vector3:
	var water := character.world.water if character.world != null else null
	if water == null:
		return Vector3.INF
	var feet := character.global_position
	var best := Vector3.INF
	var best_score := -INF
	for ring in range(1, 12):
		var count := 6 + ring * 4
		for k in count:
			var turn := TAU * (k + 0.5 * (ring % 2)) / count
			var at := feet + Vector3(cos(turn), 0.0, sin(turn)) * float(ring)
			var level := water.level_at(Vector3(at.x, feet.y + 4.0, at.z))
			if level == -INF:
				continue
			var depth := water.depth_at(Vector3(at.x, level - 0.02, at.z))
			if depth < 0.12:
				continue
			var score := minf(depth, 1.5) - ring * 0.04
			if score > best_score:
				best_score = score
				best = Vector3(at.x, level, at.z)
	return best


## Where to stand to draw water: on dry ground at the edge of the nearest body of water to its
## target that holds enough for a large attack (a pond, not a puddle left by its last attacks),
## facing its target. INF if there is none within 50 m.
func _find_water_post(character: GameCharacter) -> Vector3:
	var water := character.world.water if character.world != null else null
	if water == null:
		return Vector3.INF
	var from := target.global_position if target != null else character.global_position
	# Deep water every metre, nearest first; the first with enough water round it.
	var deep: Array[Vector4] = []
	for x in range(-50, 51):
		for z in range(-50, 51):
			var distance := Vector2(x, z).length()
			if distance > 50.0:
				continue
			var at := Vector3(from.x + x, from.y + 30.0, from.z + z)
			var level := water.level_at(at)
			if level != -INF and water.depth_at(Vector3(at.x, level - 0.02, at.z)) >= 0.4:
				deep.append(Vector4(at.x, level, at.z, distance))
	deep.sort_custom(func(a: Vector4, b: Vector4) -> bool: return a.w < b.w)
	# (Within a few metres of it: a box as wide as a shell draws from would reach a pond from a
	# puddle beside it.)
	var wanted := large_water_volume + 2.0
	var reach := Vector3(3.5, 3.0, 3.5)
	var nearest := Vector3.INF
	for candidate in deep:
		var point := Vector3(candidate.x, candidate.y, candidate.z)
		if water.volume_in(AABB(point - reach, reach * 2.0)) >= wanted:
			nearest = point
			break
	if not nearest.is_finite():
		return Vector3.INF
	# Out of the water towards the target, until the ground has been dry for a metre and a half (water
	# shallower than SHORE_DEPTH, spilt by earlier attacks, counts as dry: it can be stood in).
	var toward := Vector3(from.x - nearest.x, 0.0, from.z - nearest.z)
	if toward.length_squared() < 1e-4:
		return Vector3.INF
	toward = toward.normalized()
	var dry := 0.0
	var at := nearest
	for k in 80:
		at += toward * 0.5
		var level := water.level_at(Vector3(at.x, at.y + 30.0, at.z))
		if level == -INF or water.depth_at(Vector3(at.x, level - 0.02, at.z)) < SHORE_DEPTH:
			dry += 0.5
			if dry >= 1.5:
				break
		else:
			dry = 0.0
	var ground := water.top_at(at)
	if dry < 1.5 or ground >= WaterField.WALL:
		return Vector3.INF
	return Vector3(at.x, ground + 0.05, at.z)

#endregion
