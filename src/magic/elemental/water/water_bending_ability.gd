class_name WaterBendingAbility
extends Ability
## Water ability "Water Bending". All the water it bends is one surface (LiquidShell), of any size,
## from a small throw to a whole pond; loose water nobody holds (drips, spray, splashes) is parcels
## (LiquidBody) and drops (WaterDrops).
##
## What a click does depends on the technique picked in the hotbar (MagicSystem.get_technique(), the
## number keys; see data/magic/water/water.tres):
## - Ball and Wall: a click on water (a pond, the cistern, a puddle, the water held in a rock's
##   hollow; or, standing in water, the water around the caster) draws `draw_volume` m³ out of it
##   (the mouse wheel sets it, up to what the caster's mastery lets them hold). It rises out of the
##   surface and is held in front of the caster: a small ball follows the aim, a big ball stands
##   before them, a wall stands on the ground (aiming up lifts it). A click throws it (hold first to
##   charge a faster throw). Picking the other one while holding reshapes the water held.
## - Wave: a click on the water lying on the terrain (a pond, the lake, a puddle, the water round the
##   caster) raises a wave straight out of it (WaterWave): `draw_volume` m³ is taken from round the
##   point aimed at over a short time (get_raise_time()) and put into the wave there, which comes up to
##   speed as it rises and runs along the aim. Water held when Wave is picked (drawn as a ball, or out
##   of a rock or a running wave) is sent down by a click in front of the caster as a wave.
## - Steering: while a wave the caster raised or sent is driven, it turns towards what they aim at
##   (WaterWave.steer(), at WaterWave.TURN_RATE at most), until they take hold of other water.
## - A running wave is water to draw from too: aiming at it and clicking draws out of its water (the
##   draw follows it as it runs).
## - Water already in the air: aiming at it and clicking takes hold of it: a free shell, or loose
##   water, which is gathered (with the loose water round it) into a shell. Water another bender holds
##   can be pulled away from them: a tug of war (LiquidShell.begin_tug()). The water stands between
##   the two, nearer the one winning; it goes towards the stronger control (mastery, load, energy),
##   both pay TUG_COST energy a second while it lasts (so the one whose energy runs low weakens), and
##   a hit to one moves it against them. Letting go loses it.
## - `secondary` lets go of it: it falls.
##
## Held, the shell is shaped by a control field (LiquidShell's form_* variables and grip) whose
## strength comes from the caster's mastery, falls with the load (the share of what they can hold),
## and falls when their energy runs low. Moved much faster than the control can follow, it slips:
## the control weakens and the water lags behind (it never sheds: held water loses nothing).
## Drawing takes time (get_draw_time(): about 1 s for a small throw, 3 s for 150 m³): the water
## comes up out of the surface and grows over it while the surface drops, then rises to the caster.
## Letting go, throwing or sending it early keeps what has come up; a hit, a dry source or walking off
## ends the draw, and the caster holds what has come up.
## Energy: drawing, taking hold and charging a throw cost a little, whatever the water.

## IDLE (steering a wave, maybe), HOLDING water (drawing it too, maybe), RAISING a wave out of a
## pond, TUGGING at water another bender holds.
enum State { IDLE, HOLDING, RAISING, TUGGING }

## The techniques it knows (TechniqueDefinition ids in data/magic/water/water.tres).
const BALL := &"ball"
const WALL := &"wall"
const WAVE := &"wave"

const AIM_RAY_LENGTH := 150.0
## How long the arms keep pointing at the target after a throw (s).
const FOLLOW_THROUGH_TIME := 0.3
## Water in the air is taken hold of when the aim passes within its radius plus this (m).
const GRAB_MARGIN := 0.4
## Taking hold of loose water gathers the loose water (bodies and drops) within this far (m) of it
## too.
const GATHER_REACH := 1.5
## The water held in a rock lies under where the aim meets the rock (a small rock collides as one
## hull over its hollow): it is looked for up to this far (m) past that point.
const POCKET_REACH := 1.5

## The least water (m³) a click draws; each wheel notch multiplies or divides the amount by
## VOLUME_STEP. It is drawn from round the aim, over a radius growing with the amount (data's
## draw_radius for `draw_radius_volume` m³, at most MAX_DRAW_RADIUS m).
const MIN_VOLUME := 0.1
const VOLUME_STEP := 1.25
const DRAW_RADIUS_VOLUME := 0.25
const MAX_DRAW_RADIUS := 7.5
## Drawing takes time: the water flows up out of the surface over DRAW_TIME_SMALL (s) for the least
## amount, longer with the square root of the amount, up to DRAW_TIME_FULL (s) for DRAW_TIME_VOLUME
## (m³). It comes up slowly at first and fastest half-way (a smoothstep of the time).
const DRAW_TIME_SMALL := 0.8
const DRAW_TIME_FULL := 3.0
const DRAW_TIME_VOLUME := 150.0
## While it is drawn, the water hangs over where it comes from, its bottom DRAW_DIP (m) in the
## surface, growing as it comes up.
const DRAW_DIP := 0.15
## The draw stops (and the caster holds what has come up) when the source has given less than half
## of what was asked for DRAW_STALL_TIME (s) (it ran dry), or when the caster is more than
## DRAW_LEASH (m) beyond their draw_range from it.
const DRAW_STALL_TIME := 0.3
const DRAW_LEASH := 3.0
## Below AIMED_HOLD_VOLUME (m³) a ball is held along the aim, as a ball in the hand (data's
## control_* values, hold_distance); from it, it stands in front of the caster, its near side
## SHELL_GAP (m) away, held by the SHELL_* values: the most acceleration it gives the water (m/s²,
## see LiquidShell.grip), how strongly its middle is brought to the form (1/s²), how quickly its
## velocity comes to the form's (1/s), how strongly each point is pulled to its place (1/s²), how fast
## its form moves at most (m/s) and how far it leads the water (m). All at a control strength of 1.
const AIMED_HOLD_VOLUME := 3.0
const SHELL_GRIP := 45.0
const SHELL_STIFFNESS := 14.0
const SHELL_DAMPING := 4.5
const SHELL_SHAPING := 60.0
const SHELL_MAX_FORM_SPEED := 9.0
const SHELL_LEAD := 2.0
const SHELL_GAP := 2.5
## Held along the aim, its form moves at most this fast (m/s).
const MAX_FORM_SPEED := 40.0
## Thrown, small water leaves at data's throw_speed, big water slower: SHELL_THROW_SPEED (m/s) from
## SLOW_THROW_VOLUME (m³).
const SHELL_THROW_SPEED := 13.0
const SLOW_THROW_VOLUME := 20.0
## A wall stands on what lies under it (the ground, or the water's surface: WaterField.top_at()),
## WALL_SINK (m) into it so its stirring never lifts it off, so that nothing runs or flies under it:
## the lowest of WALL_GROUND_SAMPLES points across its width, but at most WALL_GROUND_DROP (m) below
## the one under its middle. Aiming up past WALL_LIFT_DEAD_ZONE (the aim's upward share) lifts it off
## the ground as it lifts a ball (a wall against what comes from above; what runs or flies lower
## then goes under it).
const WALL_SINK := 0.2
const WALL_GROUND_SAMPLES := 5
const WALL_GROUND_DROP := 0.6
const WALL_LIFT_DEAD_ZONE := 0.2
## Standing on the ground, a wall has a foot (LiquidShell.grounded): gone once it is lifted
## WALL_FOOT_LIFT (m) off, and it comes and goes over WALL_FOOT_TIME (s).
const WALL_FOOT_LIFT := 0.4
const WALL_FOOT_TIME := 0.3
## A wave raised out of a pond rises over RAISE_TIME_SMALL (s) for the least water, longer with the
## square root of the amount, up to RAISE_TIME_FULL (s) for DRAW_TIME_VOLUME; it comes up to speed as
## it rises (a smoothstep of the time). Its crest is RAISE_CREST (m) long per cube-root m³, from
## RAISE_CREST_LEAST to RAISE_CREST_MOST (m), and it is taken from round the point aimed at over half
## that (data's draw_radius to MAX_DRAW_RADIUS). Its window is placed so the point is RAISE_PLACEMENT
## of the way along it. Its ground (the pond, dropping as it is taken) is read again while it rises
## and RAISE_REFRESH (s) after.
const RAISE_TIME_SMALL := 0.5
const RAISE_TIME_FULL := 1.5
const RAISE_CREST := 4.0
const RAISE_CREST_LEAST := 3.0
const RAISE_CREST_MOST := 14.0
const RAISE_PLACEMENT := 0.3
const RAISE_REFRESH := 2.0
## Standing in water, a wave raised from the water round the caster rises this far (m) ahead of them.
const RAISE_AHEAD := 2.5
## Steering: a wave turns towards the point aimed at, unless it is within STEER_DEAD_ZONE (m) of the
## wave's middle (it runs on as it is heading).
const STEER_DEAD_ZONE := 3.0
## Energy a second a tug of war costs each of the two benders.
const TUG_COST := 8.0

var data: WaterBendingDefinition
var state := State.IDLE
## The water held.
var shell: LiquidShell
## Water (m³) the next click draws (changed with the mouse wheel).
var draw_volume := 0.5
## Distance (m) between the caster and a ball held along the aim (changed with the mouse wheel).
var hold_distance := 2.6

var _target: Dictionary = {}
## Time (s) since the water was drawn: it rises to the caster over _rise_duration.
var _rise_time := INF
var _rise_duration := 0.6
var _rise_from := Vector3.ZERO
var _charging := false
var _charge_time := 0.0
## Trigger still down from the click that drew or took the water: no throw until it is let go.
var _await_release := false
var _follow_through := 0.0
var _follow_through_point := Vector3.ZERO
## Where the form was last tick, before it was held to its lead (its velocity is worked out from it).
var _last_center := Vector3.INF
var _ray := PhysicsRayQueryParameters3D.new()
## How far (m) the mouse wheel has pushed water held in front of the caster out (or pulled it in,
## below 0).
var _shell_distance := 0.0
## How far (m) the wall held is lifted off the ground (see _stand_point()).
var _wall_lift := 0.0
## The water still coming up out of the surface (see _tick_draw()): is it, where from (a point on
## the surface, the water held in a rock it comes from if any, else the field's cells round the point
## it is taken from), how much
## was wanted, how much the first take was, how much has come up, for how long (s) and over how long
## it comes up (s), how long (s) the source has been giving too little, and the caster's health when
## it started (a hit stops it).
var _drawing := false
var _draw_from := Vector3.ZERO
var _draw_pocket: WaterPocket = null
var _draw_plan: WaterField.DrawPlan = null
var _draw_wanted := 0.0
var _draw_first := 0.0
var _draw_got := 0.0
var _draw_time := 0.0
var _draw_duration := 1.0
var _draw_stall := 0.0
var _draw_health := 0.0
## Time (ms) the last tick of a draw took to take its water from the source (for measuring).
var last_draw_ms := 0.0
## A running wave the water is drawn out of (instead of the field or a rock's water), and the radius
## (m) it is drawn from.
var _draw_wave: WaterWave = null
var _draw_reach := 1.0
## The wave the caster raised or sent, which they steer while it is driven (null: none).
var _steered: WaterWave = null
## Raising a wave out of a pond (see _tick_raise()): where from, the field's cells it is taken from,
## its crest's length (m) and level way across it, how much was wanted, the first take, how much has
## come up, for how long (s) and over how long it rises (s), how long (s) the pond has been giving too
## little, and the caster's health when it started.
var _raise_from := Vector3.ZERO
var _raise_plan: WaterField.DrawPlan = null
var _raise_crest := 4.0
var _raise_across := Vector3.RIGHT
var _raise_wanted := 0.0
var _raise_first := 0.0
var _raise_got := 0.0
var _raise_time := 0.0
var _raise_duration := 1.0
var _raise_stall := 0.0
var _raise_health := 0.0
## The caster's health last tick (a hit in a tug of war jolts it).
var _last_health := INF


func _init(ability_definition: AbilityDefinition, owner_magic: MagicSystem) -> void:
	super(ability_definition, owner_magic)
	data = ability_definition as WaterBendingDefinition
	hold_distance = data.hold_distance
	draw_volume = data.draw_volume


## The technique picked (BALL, WALL or WAVE): BALL when none is.
func get_technique() -> StringName:
	var picked := magic.get_technique()
	return picked if picked in [BALL, WALL, WAVE] else BALL


func tick(intent: CharacterIntent, delta: float) -> void:
	_follow_through = maxf(_follow_through - delta, 0.0)
	var trigger := intent.button(data.trigger_button)
	var secondary := intent.button(&"secondary")
	if trigger == null or secondary == null:
		return
	if _await_release and not trigger.held:
		_await_release = false
	var hit := caster.health < _last_health
	_last_health = caster.health
	if hit and (state == State.HOLDING or state == State.TUGGING) and is_instance_valid(shell):
		shell.jolt(caster)
	_tick_steering(intent)
	match state:
		State.IDLE:
			if intent.adjust != 0:
				draw_volume = clampf(minf(draw_volume, get_capacity()) * pow(VOLUME_STEP, intent.adjust), MIN_VOLUME, get_capacity())
			_update_target(intent)
			if trigger.pressed and not _await_release:
				_start(intent)
		State.HOLDING:
			_tick_holding(intent, trigger, secondary, delta)
		State.RAISING:
			_tick_raise(secondary, delta)
		State.TUGGING:
			_tick_tugging(intent, secondary, delta)


func cancel() -> void:
	if state == State.HOLDING and is_instance_valid(shell) and shell.holder == caster:
		shell.release(shell.get_velocity())
	if state == State.TUGGING and is_instance_valid(shell):
		shell.end_tug(caster)
	if state == State.RAISING:
		_end_raise()
	_stop_steering()
	_clear_state()
	_target = {}
	_follow_through = 0.0
	_await_release = false


## Most water (m³) the caster can hold, at their current mastery.
func get_capacity() -> float:
	return data.capacity_at(magic.mastery)


## Strength of the caster's control over `water_volume` m³ now: from their mastery, less with the
## load, and less when their energy runs low.
func get_control_strength(water_volume: float) -> float:
	var strength := data.strength_at(magic.mastery)
	strength *= lerpf(1.0, data.full_load_strength, clampf(water_volume / get_capacity(), 0.0, 1.0))
	var elemental := magic as ElementalMagic
	if elemental != null and data.weak_energy > 0.0:
		strength *= lerpf(data.weakest_strength, 1.0, clampf(elemental.energy / data.weak_energy, 0.0, 1.0))
	return strength


## How fast (m/s) `water_volume` m³ is thrown, uncharged.
func get_throw_speed(water_volume: float) -> float:
	return lerpf(data.throw_speed, SHELL_THROW_SPEED, smoothstep(1.0, SLOW_THROW_VOLUME, water_volume))


## Is `water_volume` m³ held along the aim (a ball in the hand), rather than standing in front?
func is_held_along_aim(water_volume: float, form: LiquidShell.Form) -> bool:
	return form == LiquidShell.Form.BALL and water_volume < AIMED_HOLD_VOLUME

#region Queries (HUD, target marker, body animation)

func is_active() -> bool:
	return state != State.IDLE


func is_holding() -> bool:
	return state == State.HOLDING and is_instance_valid(shell) and shell.holder == caster and _rise_time >= _rise_duration


## Is another bender pulling at the water held (a tug of war)?
func is_contested() -> bool:
	return state == State.HOLDING and is_instance_valid(shell) and shell.holder == caster and shell.contender != null


## Is a wave rising out of a pond, or is a wave the caster raised or sent still driven (they steer it)?
func is_raising() -> bool:
	return state == State.RAISING


func is_steering() -> bool:
	return is_instance_valid(_steered) and _steered.is_driven()


func wants_aim_stance() -> bool:
	return state != State.IDLE or _follow_through > 0.0


func get_move_speed_multiplier() -> float:
	if state != State.HOLDING or not is_instance_valid(shell):
		return 1.0
	return lerpf(1.0, data.full_load_speed, clampf(shell.get_volume() / get_capacity(), 0.0, 1.0))


func get_hint() -> String:
	if state == State.RAISING:
		return "Raising a wave: %s of %s · aim to steer · {secondary} let it go" % [_short_volume(_raise_got), _short_volume(_raise_wanted)]
	if state == State.TUGGING:
		var won := shell.get_tug_share() if is_instance_valid(shell) else 0.0
		return "Tug of war: %d%% yours · {secondary} let go" % roundi(won * 100.0)
	if state == State.HOLDING:
		if is_contested():
			return "Hold on: your water is being pulled away (%d%% yours) · {secondary} let go" % roundi((1.0 - shell.get_tug_share()) * 100.0)
		if _charging:
			return "Release {primary} to throw"
		if is_drawing():
			return "Drawing %s of %s · {secondary} let go" % [_short_volume(_draw_got), _short_volume(_draw_wanted)]
		if get_technique() == WAVE:
			return "{primary} send it down as a wave · {secondary} let go · {adjust} push / pull"
		return "{primary} throw (hold to charge) · {secondary} let go · {adjust} push / pull"
	match _target.get("kind", &""):
		&"water":
			if not _target.get("valid", false):
				return String(_target.get("reason", ""))
			if _raises_wave():
				return "{primary} raise a wave of %s · {adjust} how much" % _format_volume(_target.get("volume", draw_volume))
			var shape: String = {BALL: " into a ball", WALL: " into a wall", WAVE: " to send as a wave"}.get(get_technique(), "")
			return "{primary} draw %s of water%s · {adjust} how much" % [_format_volume(_target.get("volume", draw_volume)), shape]
		&"water_body":
			if not _target.get("valid", false):
				return String(_target.get("reason", ""))
			if _target.get("tug", false):
				return "{primary} pull this water away from its bender (%s)" % _format_volume(_target.get("volume", 0.0))
			return "{primary} take hold of this water (%s)" % _format_volume(_target.get("volume", 0.0))
	var steering := "The wave turns towards your aim · " if is_steering() else ""
	return steering + String(_target.get("reason", "Aim at water (a pond, a puddle), or stand in it, to draw it out"))


func get_target_preview() -> Dictionary:
	if state == State.HOLDING or state == State.TUGGING:
		return {"kind": &"held", "position": shell.get_center(), "valid": true} if is_instance_valid(shell) else {}
	if state == State.RAISING:
		return {}
	return _target


func get_charge() -> float:
	return _charge_amount() if state != State.IDLE and _charging else -1.0


func get_focus_point() -> Variant:
	if (state == State.HOLDING or state == State.TUGGING) and is_instance_valid(shell):
		return shell.get_center()
	if state == State.RAISING:
		return _raise_from
	if _follow_through > 0.0:
		return _follow_through_point
	return null


## The status line under the bars: how much a click draws, and the most the caster can hold.
func get_status_text() -> String:
	return "draws %s, holds up to %s" % [_short_volume(minf(draw_volume, get_capacity())), _short_volume(get_capacity())]

#endregion

#region Drawing and taking hold

## The trigger went down while aiming.
func _start(intent: CharacterIntent) -> void:
	var kind: StringName = _target.get("kind", &"")
	_stop_steering()
	if _target.get("valid", false):
		if kind == &"water_body":
			var candidate: Variant = _target.get("body")
			if _target.get("tug", false):
				if _begin_tug(candidate):
					return
			elif _can_take_hold(candidate) and magic.pay(data.grab_cost):
				if candidate is LiquidShell:
					_hold(candidate as LiquidShell, false)
				else:
					_hold(_gather(candidate as LiquidBody), false)
				_await_release = true
				world.emit_effect(&"water_grabbed", shell.get_center(), {"volume": shell.get_volume()})
				return
		elif kind == &"water" and _raises_wave():
			if _raise_wave(_target["position"], _flat_aim(intent)):
				return
		elif kind == &"water" and _draw(_target["position"]):
			return
	world.emit_effect(&"ability_failed", caster.get_center(), {"reason": _target.get("reason", "")})


## Starts drawing `draw_volume` m³ out of the surface round `point`, in the form of the technique
## picked: the first of it comes up at once, the rest flows up into it over a time that grows with the
## amount (see _tick_draw()), and then it rises to the caster. False if there was too little to take
## or not enough energy.
func _draw(point: Vector3) -> bool:
	if world.water == null or not magic.can_pay(data.draw_cost):
		return false
	var wanted := minf(draw_volume, get_capacity())
	var radius := _draw_radius(wanted)
	var taken := _take_water(point, radius, minf(wanted, MIN_VOLUME))
	if taken < MIN_VOLUME * 0.5:
		if taken > 0.0:
			_give_back(point, taken, radius) # Too little to hold: it stays where it was.
		return false
	magic.pay(data.draw_cost)
	var form := LiquidShell.Form.WALL if get_technique() == WALL else LiquidShell.Form.BALL
	var start := _draw_hang_point(point, form, taken)
	var drawn := LiquidShell.create(taken, start)
	drawn.form = form
	world.liquids.add_big(drawn)
	_hold(drawn, true)
	_drawing = true
	_draw_from = point
	_draw_pocket = _target_pocket()
	_draw_wave = _target_wave()
	_draw_reach = radius
	_draw_plan = world.water.plan_draw(point, radius) if _draw_pocket == null and _draw_wave == null else null
	_draw_wanted = wanted
	_draw_first = taken
	_draw_got = taken
	_draw_time = 0.0
	_draw_duration = get_draw_time(wanted)
	_draw_stall = 0.0
	_draw_health = caster.health
	_rise_from = start
	_last_center = start
	_await_release = true
	world.emit_effect(&"water_drop", point, {"volume": wanted, "speed": 2.0})
	world.emit_effect(&"water_drawn", point, {"volume": wanted, "source": caster.get_instance_id()})
	return true


## How long (s) drawing `water_volume` m³ takes.
func get_draw_time(water_volume: float) -> float:
	return lerpf(DRAW_TIME_SMALL, DRAW_TIME_FULL, sqrt(clampf((water_volume - MIN_VOLUME) / (DRAW_TIME_VOLUME - MIN_VOLUME), 0.0, 1.0)))


## Is water still coming up out of the surface into the water held?
func is_drawing() -> bool:
	return _drawing and state == State.HOLDING


## Where the middle of `water_volume` m³ in `form` hangs while it is drawn out of the surface at
## `point`: its bottom DRAW_DIP in the surface.
func _draw_hang_point(point: Vector3, form: LiquidShell.Form, water_volume: float) -> Vector3:
	return point + Vector3.UP * (LiquidShell.form_half_size(form, water_volume).y - DRAW_DIP)


## One tick of the draw: the water held grows to where the draw's curve says it should be by now,
## taken from the source (the field round the point, or the rock's water). It ends when all of it is
## up, or early (keeping what has come up) when the source runs dry, the caster is hit or goes too far
## from it, or the rock it comes from is gone. Then the water rises to the caster.
func _tick_draw(delta: float) -> void:
	_draw_time += delta
	var from_rock := _draw_pocket != null
	var from_wave := _draw_wave != null
	var stop := caster.health < _draw_health or (from_rock and (not is_instance_valid(_draw_pocket)))
	if from_wave:
		if not is_instance_valid(_draw_wave) or _draw_wave.is_discarded() or _draw_wave.is_lying():
			stop = true
		else:
			_draw_from += _draw_wave.velocity_at(_draw_from) * delta # (It runs on: the draw follows it.)
	if Vector2(caster.global_position.x - _draw_from.x, caster.global_position.z - _draw_from.z).length() > data.draw_range + DRAW_LEASH:
		stop = true
	if not stop:
		var u := clampf(_draw_time / _draw_duration, 0.0, 1.0)
		var due := _draw_first + (_draw_wanted - _draw_first) * smoothstep(0.0, 1.0, u)
		var ask := minf(due - _draw_got, get_capacity() - shell.get_volume())
		if ask > 1e-6:
			var started := Time.get_ticks_usec()
			var got := 0.0
			if from_rock:
				got = _draw_pocket.take(_draw_from, ask)
			elif from_wave:
				got = _draw_wave.take_near(_draw_from, ask, _draw_reach)
			else:
				got = world.water.take_planned(_draw_plan, ask)
			last_draw_ms = (Time.get_ticks_usec() - started) / 1000.0
			if got > 0.0:
				var bottom := shell.get_center() + Vector3.DOWN * LiquidShell.form_half_size(shell.form, shell.get_volume()).y
				shell.grow(bottom, got, shell.get_velocity())
				_draw_got += got
			_draw_stall = _draw_stall + delta if got < ask * 0.5 else 0.0
		stop = _draw_stall >= DRAW_STALL_TIME or (u >= 1.0 and _draw_got >= _draw_wanted - 1e-5)
	if stop:
		_end_draw()


## The draw is over: the water held rises to the caster from where it hangs.
func _end_draw() -> void:
	_drawing = false
	_draw_pocket = null
	_draw_plan = null
	_draw_wave = null
	_rise_from = shell.get_center()
	_rise_time = 0.0
	_rise_duration = data.rise_time * lerpf(1.0, 2.0, smoothstep(1.0, SLOW_THROW_VOLUME, shell.get_volume()))


## The radius (m) of the surface `water_volume` m³ is drawn from (wider for more).
func _draw_radius(water_volume: float) -> float:
	return clampf(data.draw_radius * sqrt(water_volume / DRAW_RADIUS_VOLUME), data.draw_radius, MAX_DRAW_RADIUS)


## Takes up to `amount` m³ of water from round `point` (on its surface, `radius` m round): out of
## the water held in a rock when the target is (its "pocket"), else out of the water lying on the
## terrain. Returns the volume taken.
func _take_water(point: Vector3, radius: float, amount: float) -> float:
	var pocket := _target_pocket()
	if pocket != null:
		return pocket.take(point, amount)
	var wave := _target_wave()
	if wave != null:
		return wave.take_near(point, amount, radius)
	return world.water.take(point, radius, amount)


## Puts `amount` m³ of water just taken (see _take_water()) back where it was taken.
func _give_back(point: Vector3, amount: float, radius: float) -> void:
	var pocket := _target_pocket()
	if pocket != null:
		amount -= pocket.catch_water(point, amount, 0.2)
	var wave := _target_wave()
	if wave != null and amount > 0.0:
		wave.add_water(point, amount, radius, Vector3.ZERO)
		amount = 0.0
	if amount > 0.0:
		world.water.add(point, amount, radius)


## The water held in a rock the target is on, or null.
func _target_pocket() -> WaterPocket:
	var candidate: Variant = _target.get("pocket")
	if candidate == null or not is_instance_valid(candidate):
		return null
	return candidate as WaterPocket


## The running wave the target is on, or null.
func _target_wave() -> WaterWave:
	var candidate: Variant = _target.get("wave")
	if candidate == null or not is_instance_valid(candidate):
		return null
	var wave := candidate as WaterWave
	return wave if not wave.is_discarded() and not wave.is_lying() else null


## Can the caster take hold of `candidate` (water in the air: a shell, or a body of loose water)?
func _can_take_hold(candidate: Variant) -> bool:
	if candidate is LiquidShell:
		var free := candidate as LiquidShell
		return is_instance_valid(free) and not free.is_discarded() and free.holder == null and free.merge_into == null and free.get_volume() <= get_capacity()
	if candidate is LiquidBody:
		var body := candidate as LiquidBody
		return is_instance_valid(body) and not body.is_discarded() and body.get_parcel_count() > 0
	return false


## Loose water in the air gathered into one shell: `body`, the other bodies and the drops within
## GATHER_REACH of it, as much as the caster can hold. Its water and momentum are kept.
func _gather(body: LiquidBody) -> LiquidShell:
	var middle := body.get_center()
	var room := get_capacity()
	var total := 0.0
	var at := Vector3.ZERO
	var momentum := Vector3.ZERO
	for candidate in world.liquids.get_bodies():
		if candidate != body and candidate.get_center().distance_to(middle) > GATHER_REACH + candidate.get_bounds().size.length() * 0.5:
			continue
		var amount := candidate.get_volume()
		if total + amount > room and candidate != body:
			continue
		var center := candidate.get_center()
		var velocity := candidate.get_velocity()
		amount = candidate.take_all()
		total += amount
		at += center * amount
		momentum += velocity * amount
	var gathered := world.drops.take_within(middle, GATHER_REACH, maxf(room - total, 0.0))
	total += gathered
	at += middle * gathered
	var gathered_shell := LiquidShell.create(total, at / total, momentum / total)
	world.liquids.add_big(gathered_shell)
	return gathered_shell


## Takes hold of `water` (drawn just now, `rising` out of its surface, or taken hold of in the air).
func _hold(water: LiquidShell, rising: bool) -> void:
	shell = water
	shell.grab(caster)
	state = State.HOLDING
	hold_distance = data.hold_distance
	_shell_distance = 0.0
	_charging = false
	_charge_time = 0.0
	_last_center = Vector3.INF
	_rise_duration = data.rise_time * lerpf(1.0, 2.0, smoothstep(1.0, SLOW_THROW_VOLUME, shell.get_volume()))
	_rise_time = 0.0 if rising else _rise_duration

#endregion

#region Holding and throwing

func _tick_holding(intent: CharacterIntent, trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(shell) or shell.is_discarded() or shell.holder != caster:
		_clear_state() # Gone (merged into other water, taken by someone else).
		return
	if secondary.pressed:
		shell.release(shell.get_velocity())
		world.emit_effect(&"water_released", shell.get_center(), {"volume": shell.get_volume()})
		_clear_state()
		return
	if _drawing:
		if shell.contender != null:
			_end_draw() # (Pulled at, it stops coming up.)
		else:
			_tick_draw(delta)
	# Picking Ball or Wall reshapes the water held; Wave keeps its form.
	var technique := get_technique()
	if technique == BALL:
		shell.form = LiquidShell.Form.BALL
	elif technique == WALL:
		shell.form = LiquidShell.Form.WALL
	var water_volume := shell.get_volume()
	var aimed := is_held_along_aim(water_volume, shell.form)
	if intent.adjust != 0:
		if aimed:
			hold_distance = clampf(hold_distance + intent.adjust * data.hold_distance_step, data.min_hold_distance, data.max_hold_distance)
		else:
			_shell_distance = clampf(_shell_distance + intent.adjust * data.hold_distance_step, -1.0, 8.0)
	if shell.contender != null:
		_charging = false # (Pulled at, it can't be thrown or sent: win the tug, or let go.)
	elif technique == WAVE and not _charging:
		if trigger.pressed and not _await_release:
			_send_wave(intent)
			return
	elif trigger.pressed and not _charging and not _await_release:
		_charging = true
		_charge_time = 0.0
	if _charging:
		_charge_time += delta
		if not trigger.held:
			_throw(intent)
			return
	var flat := _flat_aim(intent)
	var center := _aimed_point(intent, water_volume) if aimed else _stand_point(intent, flat)
	if _drawing:
		# Still coming up: it hangs over where it comes from, growing, its bottom in the surface as the
		# surface drops.
		var from := _draw_from
		if is_instance_valid(_draw_wave):
			var top := _draw_wave.surface_at(_draw_from)
			if top > -INF:
				from.y = top
		elif _draw_pocket == null:
			var level := world.water.level_around(_draw_from, 0.5)
			if level > -INF:
				from.y = minf(level, _draw_from.y)
		center = _draw_hang_point(from, shell.form, water_volume)
	elif _rise_time < _rise_duration:
		# Risen out of the surface: up first, then over to the caster.
		_rise_time += delta
		var s := smoothstep(0.0, 1.0, clampf(_rise_time / _rise_duration, 0.0, 1.0))
		var lift := _rise_from + Vector3.UP * (data.rise_height + (0.0 if aimed else 1.0))
		center = _rise_from.lerp(lift, s).lerp(lift.lerp(center, s), s)
	# A wall on the ground has its foot once it has risen and come down there.
	var footing := 0.0
	if shell.form == LiquidShell.Form.WALL and _rise_time >= _rise_duration:
		footing = clampf(1.0 - _wall_lift / WALL_FOOT_LIFT, 0.0, 1.0)
	shell.grounded = move_toward(shell.grounded, footing, delta / WALL_FOOT_TIME)
	# The form leads the water by no more than its lead: far water is drawn in, not dropped. It moves
	# as the bender moves it, though: moved faster than the control can follow, the control slips
	# and the water lags behind (none of it is lost).
	var wanted_velocity := Vector3.ZERO
	if _last_center.is_finite(): # (Not on the first tick of a hold.)
		wanted_velocity = ((center - _last_center) / maxf(delta, 1e-4)).limit_length(MAX_FORM_SPEED if aimed else SHELL_MAX_FORM_SPEED)
	_last_center = center
	var middle := shell.get_center()
	var slipping := smoothstep(data.slip_speed, data.slip_speed * 3.0, (wanted_velocity - shell.get_velocity()).length())
	var strength := get_control_strength(water_volume) * lerpf(1.0, data.slipping_strength, slipping)
	shell.holder_strength = get_control_strength(water_volume)
	if shell.contender != null:
		_pay_tug(delta)
	shell.form_center = middle + (center - middle).limit_length(data.control_lead if aimed else SHELL_LEAD)
	shell.form_velocity = wanted_velocity
	shell.form_basis = Basis(Vector3.UP.cross(flat).normalized(), Vector3.UP, flat)
	shell.grip = (data.control_grip if aimed else SHELL_GRIP) * strength
	shell.stiffness = (data.control_stiffness if aimed else SHELL_STIFFNESS) * strength
	shell.damping = (data.control_damping if aimed else SHELL_DAMPING) * sqrt(strength)
	shell.shaping = SHELL_SHAPING * strength


## The aim, made level (the way the caster faces when it is straight up or down).
func _flat_aim(intent: CharacterIntent) -> Vector3:
	var flat := Vector3(intent.aim_direction.x, 0.0, intent.aim_direction.z)
	if flat.length_squared() < 1e-4:
		flat = -caster.global_basis.z
		flat.y = 0.0
	return flat.normalized()


## Where a ball held along the aim should be: `hold_distance` beyond the caster, a little above the
## line of sight so it doesn't hide the target, and clear of the ground. Charging a throw draws it
## back.
func _aimed_point(intent: CharacterIntent, water_volume: float) -> Vector3:
	var direction := intent.aim_direction
	var origin := intent.aim_origin
	var radius := LiquidBody.radius_of(water_volume) * 1.2
	var chest := caster.get_center() + Vector3.UP * 0.3
	var distance := maxf((chest - origin).dot(direction), 0.0) + maxf(hold_distance, radius + 1.0) - 0.7 * _charge_amount()
	var point := origin + direction * distance
	var view_up := Vector3.UP - direction * direction.y
	if view_up.length_squared() > 0.001:
		point += view_up.normalized() * (0.25 + radius * 0.5)
	point.y = maxf(point.y, caster.global_position.y + radius + 0.4)
	return point


## Where water standing in front of the caster is held: its near side SHELL_GAP away; a ball's bottom
## just off the ground, a wall standing on the ground (see WALL_SINK); aiming up lifts it. Charging a
## throw draws it back.
func _stand_point(intent: CharacterIntent, flat: Vector3) -> Vector3:
	var half := LiquidShell.form_half_size(shell.form, shell.get_volume())
	var feet := caster.global_position
	var distance := half.z + SHELL_GAP + _shell_distance - 1.0 * _charge_amount()
	var point := feet + flat * distance
	if shell.form == LiquidShell.Form.WALL:
		var ground := _ground_under(point, Vector3.UP.cross(flat).normalized() * half.x, feet.y)
		_wall_lift = maxf(intent.aim_direction.y - WALL_LIFT_DEAD_ZONE, 0.0) * distance
		point.y = ground + half.y - WALL_SINK + _wall_lift
	else:
		point.y = feet.y + half.y + 0.5 + maxf(intent.aim_direction.y, 0.0) * distance
	return point


## The top of what lies under a wall whose middle stands at `point` (`across`: half its width, level),
## for it to stand on (see WALL_SINK); `fallback` where nothing is known.
func _ground_under(point: Vector3, across: Vector3, fallback: float) -> float:
	var water := world.water if world != null else null
	if water == null:
		return fallback
	var lowest := INF
	for k in WALL_GROUND_SAMPLES:
		var top := water.top_at(point + across * lerpf(-0.8, 0.8, float(k) / (WALL_GROUND_SAMPLES - 1)))
		if top < WaterField.WALL:
			lowest = minf(lowest, top)
	if lowest == INF:
		return fallback
	var middle := water.top_at(point)
	return maxf(lowest, middle - WALL_GROUND_DROP) if middle < WaterField.WALL else lowest


## Throws the water held at the crosshair, faster with the charge (which costs energy).
func _throw(intent: CharacterIntent) -> void:
	var charge := _charge_amount()
	if not magic.pay(data.full_charge_cost * charge):
		charge = 0.0
	var speed := get_throw_speed(shell.get_volume()) * lerpf(1.0, data.charge_speed_multiplier, charge)
	var from := shell.get_center()
	var target := _throw_target(intent)
	if (target - from).dot(intent.aim_direction) < 2.0:
		target = from + intent.aim_direction * 20.0 # Never throw backwards at something very close.
	shell.release(Ballistics.launch_velocity(from, target, speed, LiquidBody.gravity()))
	_follow_through = FOLLOW_THROUGH_TIME
	_follow_through_point = target
	world.emit_effect(&"water_thrown", from, {"speed": speed, "charge": charge, "volume": shell.get_volume()})
	_clear_state()


## Sends the water held down in front of the caster as a wave running along the aim: it falls onto
## the ground there and pours into the wave (LiquidShell.feed_wave).
func _send_wave(intent: CharacterIntent) -> void:
	var flat := _flat_aim(intent)
	var water := world.water
	var middle := shell.get_center()
	var ground := water.top_at(middle) if water != null else caster.global_position.y
	if ground >= WaterField.WALL:
		ground = caster.global_position.y
	var wave := WaterWave.create(water, Vector3(middle.x, ground, middle.z), flat)
	wave.sender = caster
	world.liquids.add_big(wave)
	shell.release(flat * WaterWave.SPEED + Vector3.DOWN * 4.0)
	shell.feed_wave = wave
	_follow_through = FOLLOW_THROUGH_TIME
	_follow_through_point = middle + flat * 10.0
	world.emit_effect(&"water_thrown", middle, {"speed": WaterWave.SPEED, "charge": 0.0, "volume": shell.get_volume()})
	_clear_state()
	_steered = wave


## Where the thrown water's middle should pass: what the crosshair is on (ignoring the caster), or
## the aim point itself for an exact aim (CharacterIntent.aim_exact).
func _throw_target(intent: CharacterIntent) -> Vector3:
	if intent.aim_exact:
		return intent.aim_point
	var origin := intent.aim_origin
	var direction := intent.aim_direction
	var skip := maxf((caster.get_center() - origin).dot(direction), 0.0)
	_ray.from = origin + direction * skip
	_ray.to = origin + direction * AIM_RAY_LENGTH
	_ray.collision_mask = PhysicsLayers.AIM_TARGETS
	_ray.exclude = [caster.get_rid()]
	var hit := caster.get_world_3d().direct_space_state.intersect_ray(_ray)
	if hit.is_empty():
		return _ray.to
	var struck := hit["collider"] as GameCharacter
	if struck != null:
		return struck.get_center()
	return hit["position"]


func _charge_amount() -> float:
	if not _charging:
		return 0.0
	return clampf(_charge_time / data.charge_time, 0.0, 1.0)


func _clear_state() -> void:
	state = State.IDLE
	shell = null
	_drawing = false
	_draw_pocket = null
	_draw_plan = null
	_draw_wave = null
	_raise_plan = null
	_charging = false
	_charge_time = 0.0
	_rise_time = INF

#endregion

#region Raising a wave out of a pond, and steering

## Does a click on the target raise a wave (Wave picked, aiming at the water lying on the terrain:
## not a rock's water nor a running wave, which are drawn from)?
func _raises_wave() -> bool:
	return get_technique() == WAVE and _target.get("kind", &"") == &"water" and _target_pocket() == null and _target_wave() == null


## How long (s) a wave of `water_volume` m³ takes to rise out of a pond.
func get_raise_time(water_volume: float) -> float:
	return lerpf(RAISE_TIME_SMALL, RAISE_TIME_FULL, sqrt(clampf((water_volume - MIN_VOLUME) / (DRAW_TIME_VOLUME - MIN_VOLUME), 0.0, 1.0)))


## Starts raising a wave of `draw_volume` m³ out of the water round `point` (on its surface), running
## along `flat`: the first of it is taken at once and the wave made there; the rest comes up over
## get_raise_time() (see _tick_raise()). False if there was too little to take or not enough energy.
func _raise_wave(point: Vector3, flat: Vector3) -> bool:
	var water := world.water
	if water == null or not magic.can_pay(data.draw_cost):
		return false
	if Vector2(point.x - caster.global_position.x, point.z - caster.global_position.z).length() < 0.5:
		var ahead := caster.global_position + flat * RAISE_AHEAD
		var level := water.level_at(ahead)
		if level > -INF:
			point = Vector3(ahead.x, level, ahead.z) # (Standing in it: it rises ahead of the caster.)
	var wanted := minf(draw_volume, get_capacity())
	var crest := clampf(RAISE_CREST * pow(wanted, 1.0 / 3.0), RAISE_CREST_LEAST, RAISE_CREST_MOST)
	var radius := clampf(crest * 0.5, data.draw_radius, MAX_DRAW_RADIUS)
	var plan := water.plan_draw(point, radius)
	var taken := water.take_planned(plan, minf(wanted, MIN_VOLUME))
	if taken < MIN_VOLUME * 0.5:
		if taken > 0.0:
			water.add(point, taken, radius) # Too little: it stays where it was.
		return false
	magic.pay(data.draw_cost)
	var wave := WaterWave.create(water, point, flat, RAISE_PLACEMENT)
	wave.sender = caster
	wave.drive_speed = 0.0
	_raise_duration = get_raise_time(wanted)
	wave.extend_drive(_raise_duration)
	wave.refresh_ground(_raise_duration + RAISE_REFRESH)
	world.liquids.add_big(wave)
	_raise_from = point
	_raise_plan = plan
	_raise_crest = crest
	_raise_across = Vector3(-flat.z, 0.0, flat.x)
	_raise_wanted = wanted
	_raise_first = taken
	_raise_got = taken
	_raise_time = 0.0
	_raise_stall = 0.0
	_raise_health = caster.health
	_feed_raise(wave, taken)
	_steered = wave
	state = State.RAISING
	_await_release = true
	world.emit_effect(&"water_drop", point, {"volume": wanted, "speed": 2.0})
	world.emit_effect(&"water_drawn", point, {"volume": wanted, "source": caster.get_instance_id()})
	return true


## Puts `amount` m³ just taken out of the pond into the rising wave, along its crest's line across
## the point it rises at.
func _feed_raise(wave: WaterWave, amount: float) -> void:
	var count := maxi(ceili(_raise_crest / 1.6), 1)
	var reach := _raise_crest / count * 0.65
	var velocity := wave.get_heading() * wave.drive_speed
	for k in count:
		var along := lerpf(-0.5, 0.5, (k + 0.5) / count) * _raise_crest
		wave.add_water(_raise_from + _raise_across * along, amount / count, reach, velocity)


## One tick of a wave rising out of a pond: the water due by now (a smoothstep of the time) is taken
## from round the point and put into the wave, which comes up to speed as it rises. It ends when all
## of it is up, or early (the wave runs on with what has risen) when the caster lets go, is hit or
## goes too far from it, or the pond gives too little.
func _tick_raise(secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(_steered) or _steered.is_discarded() or _steered.is_lying():
		_end_raise()
		_clear_state()
		return
	_raise_time += delta
	var u := clampf(_raise_time / _raise_duration, 0.0, 1.0)
	var stop := secondary.pressed or caster.health < _raise_health
	if Vector2(caster.global_position.x - _raise_from.x, caster.global_position.z - _raise_from.z).length() > data.draw_range + DRAW_LEASH:
		stop = true
	_steered.drive_speed = WaterWave.SPEED * smoothstep(0.0, 1.0, u)
	if not stop:
		var due := _raise_first + (_raise_wanted - _raise_first) * smoothstep(0.0, 1.0, u)
		var ask := due - _raise_got
		if ask > 1e-6:
			var started := Time.get_ticks_usec()
			var got := world.water.take_planned(_raise_plan, ask)
			last_draw_ms = (Time.get_ticks_usec() - started) / 1000.0
			if got > 0.0:
				_feed_raise(_steered, got)
				_raise_got += got
			_raise_stall = _raise_stall + delta if got < ask * 0.5 else 0.0
		stop = _raise_stall >= DRAW_STALL_TIME or (u >= 1.0 and _raise_got >= _raise_wanted - 1e-5)
	if stop:
		_end_raise()
		_follow_through = FOLLOW_THROUGH_TIME
		_follow_through_point = _raise_from + _steered.get_heading() * 10.0
		world.emit_effect(&"water_thrown", _raise_from, {"speed": WaterWave.SPEED, "charge": 0.0, "volume": _raise_got})
		_clear_state()


## The wave stops rising: it runs on at full speed, driven for the time it had left to rise less (its
## drive was lengthened by all of it at the start).
func _end_raise() -> void:
	if is_instance_valid(_steered) and not _steered.is_discarded():
		_steered.drive_speed = WaterWave.SPEED
		_steered.extend_drive(-maxf(_raise_duration - _raise_time, 0.0))
	_raise_plan = null


## While the wave the caster raised or sent is driven (and they hold no other water), it turns towards
## the point they aim at.
func _tick_steering(intent: CharacterIntent) -> void:
	if _steered == null:
		return
	if not is_instance_valid(_steered) or not _steered.is_driven() or state == State.HOLDING or state == State.TUGGING:
		_stop_steering()
		return
	var middle := _steered.get_middle()
	var way := intent.aim_point - middle
	way.y = 0.0
	_steered.steer(way if way.length() > STEER_DEAD_ZONE else Vector3.ZERO)


## The caster stops steering their wave: it runs on the way it heads.
func _stop_steering() -> void:
	if is_instance_valid(_steered):
		_steered.steer(Vector3.ZERO)
	_steered = null

#endregion

#region Tug of war

## Starts pulling `candidate` (water another bender holds) away from its holder. False if it can't be
## (taken, too much water, not enough energy).
func _begin_tug(candidate: Variant) -> bool:
	var held := candidate as LiquidShell
	if held == null or not is_instance_valid(held) or held.is_discarded() or held.get_volume() > get_capacity():
		return false
	if not magic.can_pay(data.grab_cost) or not held.begin_tug(caster):
		return false
	magic.pay(data.grab_cost)
	shell = held
	state = State.TUGGING
	_last_center = Vector3.INF
	_charging = false
	_rise_time = INF
	_await_release = true
	world.emit_effect(&"water_grabbed", held.get_center(), {"volume": held.get_volume()})
	return true


## One tick of pulling at water another bender holds: the caster pulls it to where they would hold
## it, as strongly as their control is; won, they hold it; lost (or it is gone), it is over. Letting
## go ends it.
func _tick_tugging(intent: CharacterIntent, secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(shell) or shell.is_discarded():
		_clear_state()
		return
	if shell.holder == caster:
		_hold(shell, false) # Won: it is theirs.
		return
	if shell.contender != caster:
		world.emit_effect(&"ability_failed", caster.get_center(), {"reason": "Lost the tug of war"})
		_clear_state()
		return
	if secondary.pressed:
		shell.end_tug(caster)
		_clear_state()
		return
	_pay_tug(delta)
	var water_volume := shell.get_volume()
	var aimed := is_held_along_aim(water_volume, shell.form)
	var center := _aimed_point(intent, water_volume) if aimed else _stand_point(intent, _flat_aim(intent))
	var velocity := Vector3.ZERO
	if _last_center.is_finite():
		velocity = ((center - _last_center) / maxf(delta, 1e-4)).limit_length(MAX_FORM_SPEED if aimed else SHELL_MAX_FORM_SPEED)
	_last_center = center
	var middle := shell.get_center()
	shell.pull(caster, middle + (center - middle).limit_length(data.control_lead if aimed else SHELL_LEAD), velocity, get_control_strength(water_volume))


## A tick's share of TUG_COST, or what energy is left.
func _pay_tug(delta: float) -> void:
	var cost := TUG_COST * delta
	if not magic.pay(cost):
		var elemental := magic as ElementalMagic
		if elemental != null:
			magic.pay(elemental.energy)

#endregion

#region Targeting

## Finds what pressing the trigger would do: take hold of water in the air the aim passes
## through, or draw water out of the surface the aim meets (within reach), or, standing in
## water, out of the water around the caster.
func _update_target(intent: CharacterIntent) -> void:
	var water := world.water
	var origin := intent.aim_origin
	var direction := intent.aim_direction
	var skip := maxf((caster.get_center() - origin).dot(direction), 0.0)
	var from := origin + direction * skip
	var aim_length := (intent.aim_point - from).length() if intent.aim_has_hit else AIM_RAY_LENGTH
	var floating := _water_along_aim(from, direction, aim_length)
	if floating != null:
		var amount: float = floating.call(&"get_volume")
		var bounds: AABB = floating.call(&"get_bounds")
		var tug := floating is LiquidShell and (floating as LiquidShell).holder != null
		var reason := ""
		if amount > get_capacity():
			reason = "Too much water to hold (%s, you can hold %s)" % [_format_volume(amount), _format_volume(get_capacity())]
		elif not magic.can_pay(data.grab_cost):
			reason = "Not enough energy"
		_target = {"kind": &"water_body", "body": floating, "position": floating.call(&"get_center"), "volume": amount,
			"radius": bounds.size.length() * 0.3, "normal": Vector3.UP, "valid": reason == "", "reason": reason, "tug": tug}
		return
	if water == null:
		_target = {}
		return
	var reach := minf(aim_length, data.draw_range + skip + 2.0)
	var surface := water.intersect_ray(from, from + direction * reach)
	# The water held in rocks, if the aim meets it first.
	var pocket: WaterPocket = null
	var pocket_reach := minf(aim_length + POCKET_REACH, data.draw_range + skip + 2.0)
	for candidate in world.water_pockets:
		var hit := candidate.intersect_ray(from, from + direction * pocket_reach)
		if not hit.is_empty() and (surface.is_empty() or from.distance_squared_to(hit["position"]) < from.distance_squared_to(surface["position"])):
			surface = hit
			pocket = candidate
	# A running wave, if the aim meets it first.
	var running: WaterWave = null
	for node in world.liquids.get_big():
		var wave := node as WaterWave
		if wave == null or wave.is_discarded() or wave.is_lying():
			continue
		var at := wave.intersect_ray(from, from + direction * reach)
		if at.is_finite() and (surface.is_empty() or from.distance_squared_to(at) < from.distance_squared_to(surface["position"])):
			surface = {"position": at}
			pocket = null
			running = wave
	var point := Vector3.ZERO
	var feet := caster.global_position
	var around_level := water.level_around(feet, 0.6) # (The water right at the caster is pushed aside.)
	if not surface.is_empty():
		point = surface["position"]
	elif around_level - feet.y >= data.wade_depth:
		point = Vector3(feet.x, around_level, feet.z)
	else:
		_target = {"kind": &"water", "valid": false, "reason": "Aim at water (a pond, a puddle, a stone tank), or stand in it, to draw it out"}
		return
	var wanted := minf(draw_volume, get_capacity())
	var radius := _draw_radius(wanted)
	var around := Vector3.ONE * radius
	var available := 0.0
	if pocket != null:
		available = pocket.volume
	elif running != null:
		available = running.volume_near(point, radius)
	else:
		available = water.volume_in(AABB(point - around, around * 2.0))
	var amount := minf(wanted, available)
	var reason := ""
	if Vector2(point.x - caster.global_position.x, point.z - caster.global_position.z).length() > data.draw_range:
		reason = "Too far"
	elif amount < MIN_VOLUME:
		reason = "Not enough water here"
	elif not magic.can_pay(data.draw_cost):
		reason = "Not enough energy"
	_target = {"kind": &"water", "position": point, "normal": Vector3.UP, "radius": minf(radius, 3.0) * 0.6, "outline": &"circle",
		"volume": amount, "valid": reason == "", "reason": reason, "pocket": pocket, "wave": running}


## The water in the air nearest along the aim (from `from`, along `direction`, before `length`),
## within grab range and free to be taken (a free shell, or a body of loose water) or pulled at (a
## shell another bender holds that no one pulls at yet), or null.
func _water_along_aim(from: Vector3, direction: Vector3, length: float) -> Node3D:
	var best: Node3D = null
	var nearest := INF
	var candidates: Array[Node3D] = []
	for node in world.liquids.get_big():
		var big := node as LiquidShell
		if big == null or big.is_discarded() or big.merge_into != null:
			continue
		if big.holder == null or (big.holder != caster and big.contender == null):
			candidates.append(big)
	for body in world.liquids.get_bodies():
		if body.get_parcel_count() > 0:
			candidates.append(body)
	for candidate in candidates:
		var center: Vector3 = candidate.call(&"get_center")
		var bounds: AABB = candidate.call(&"get_bounds")
		var along := (center - from).dot(direction)
		var radius := bounds.size.length() * 0.3
		if along < 0.0 or along > length + radius or along >= nearest:
			continue
		if center.distance_to(caster.get_center()) > data.grab_range:
			continue
		if (from + direction * along).distance_to(center) <= radius + GRAB_MARGIN:
			best = candidate
			nearest = along
	return best

#endregion


static func _format_volume(water_volume: float) -> String:
	return "%.2f m³ (%d kg)" % [water_volume, roundi(water_volume * WaterField.DENSITY)]


## `water_volume` (m³) in few characters, for the status line: whole m³ from 10 up, one decimal from 1.
static func _short_volume(water_volume: float) -> String:
	if water_volume >= 10.0:
		return "%d m³" % roundi(water_volume)
	return ("%.1f m³" if water_volume >= 1.0 else "%.2f m³") % water_volume
