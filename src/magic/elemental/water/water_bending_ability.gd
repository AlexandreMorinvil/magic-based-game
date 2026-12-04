class_name WaterBendingAbility
extends Ability
## Water ability "Water Bending".
##
## - Draw: aim at water (a pond, the cistern, a puddle, the water held in a rock's hollow) and
##   click. The water is taken out of its surface there (WaterField.take(), WaterPocket.take()) and
##   rises out of it as a body of water (LiquidBody) that comes to the caster. Standing in water, the caster draws it from around them when not aiming
##   at water. While aiming, `adjust` (mouse wheel) picks how much, up to what the caster's mastery
##   lets them hold.
## - Take hold: aiming at water already in the air (thrown, poured, dripping) and clicking takes
##   hold of it.
## - Hold: the water is held by a control field (WaterControl), a ball in front of the caster that
##   follows the aim; `adjust` pushes it away or pulls it closer. The control's strength comes from
##   the caster's mastery and energy, and weakens with the load: strong control holds a tight ball,
##   weak control lets it sag and drip, and swinging it faster than the control can follow makes
##   the control slip, and the water at its edge flies off. All of that comes from the water's own
##   simulation. Holding drains
##   energy for the water held; when it runs out, the water slips away.
## - Throw: press the trigger to throw it at the crosshair; hold first to charge a faster throw.
##   The water's front leaves faster than its back: the slug draws out and breaks up as it flies.
## - `secondary` lets go of it: it falls.

enum State { IDLE, HOLDING, HOLDING_SHELL }

const AIM_RAY_LENGTH := 150.0
## How long the arms keep pointing at the target after a throw (s).
const FOLLOW_THROUGH_TIME := 0.3
## Water in the air is taken hold of when the aim passes within its radius plus this (m).
const GRAB_MARGIN := 0.4
## The water held in a rock lies under where the aim meets the rock (a small rock collides as one
## hull over its hollow): it is looked for up to this far (m) past that point.
const POCKET_REACH := 1.5
## Fastest the form is taken to move (m/s) when working out its velocity from where it was.
const MAX_FORM_SPEED := 40.0

var data: WaterBendingDefinition
var state := State.IDLE
## The water held.
var body: LiquidBody
## The control field holding it.
var control := WaterControl.new()
## Current distance between the caster and the held water (m).
var hold_distance := 2.6
## Water (m³) the next click draws (changed with the mouse wheel).
var draw_volume := 0.25

var _target: Dictionary = {}
## Time (s) since the water was drawn: it rises to the caster until `rise_time`.
var _rise_time := INF
var _rise_from := Vector3.ZERO
var _charging := false
var _charge_time := 0.0
## Trigger still down from the click that drew or took the water: no throw until it is let go.
var _await_release := false
var _follow_through := 0.0
var _follow_through_point := Vector3.ZERO
## Where the form was last tick, before it was held to its lead (its velocity is worked out from
## it).
var _last_center := Vector3.ZERO
var _ray := PhysicsRayQueryParameters3D.new()

## PROTOTYPE (branch prototype/mesh-water): giant water. On (G, for every caster), a click on water
## draws up to `giant_volume` m³ (a whole pond) from GIANT_DRAW_RADIUS around the aim, and holds it as
## one surface (LiquidShell) in front of the caster: {form} switches it between a ball and a wall,
## {primary} throws it, {wave} sends it down as a wave running along the aim (WaterWave), {secondary}
## lets go. No energy, no capacity limit: it is only there to see big water.
static var giant := false
const GIANT_DRAW_RADIUS := 7.5
const GIANT_MIN_VOLUME := 2.0
const GIANT_MAX_VOLUME := 80.0
const GIANT_VOLUME_STEP := 5.0
const GIANT_THROW_SPEED := 13.0
## The control holding giant water (see LiquidShell's form_* variables), how fast its form moves at
## most (m/s), how far it leads the water (m), and the gap (m) between the caster and the water.
const GIANT_GRIP := 45.0
const GIANT_STIFFNESS := 14.0
const GIANT_DAMPING := 4.5
const GIANT_SHAPING := 60.0
const GIANT_MAX_FORM_SPEED := 9.0
const GIANT_LEAD := 2.0
const GIANT_GAP := 2.5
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
## Water (m³) a click draws as giant water (changed with the mouse wheel).
var giant_volume := 60.0
## Giant water for this caster only, whatever `giant` says: -1 follows `giant` (the G key), 0 is
## off, 1 is on. (The training dummy's large water attacks turn it on for the dummy alone.)
var giant_override := -1
## The giant water held.
var shell: LiquidShell
var _giant_distance := 0.0
## How far (m) the wall held is lifted off the ground (see _giant_hold_point()).
var _wall_lift := 0.0


## Is giant water on for this caster (see `giant` and `giant_override`)?
func is_giant() -> bool:
	return giant if giant_override < 0 else giant_override > 0


func _init(ability_definition: AbilityDefinition, owner_magic: MagicSystem) -> void:
	super(ability_definition, owner_magic)
	data = ability_definition as WaterBendingDefinition
	hold_distance = data.hold_distance
	draw_volume = data.draw_volume


func tick(intent: CharacterIntent, delta: float) -> void:
	_follow_through = maxf(_follow_through - delta, 0.0)
	var trigger := intent.button(data.trigger_button)
	var secondary := intent.button(&"secondary")
	if trigger == null or secondary == null:
		return
	if _await_release and not trigger.held:
		_await_release = false
	match state:
		State.IDLE:
			if intent.adjust != 0:
				if is_giant():
					giant_volume = clampf(giant_volume + intent.adjust * GIANT_VOLUME_STEP, GIANT_MIN_VOLUME, GIANT_MAX_VOLUME)
				else:
					draw_volume = clampf(draw_volume + intent.adjust * data.draw_volume_step, data.min_draw_volume, get_capacity())
			_update_target(intent)
			if trigger.pressed and not _await_release:
				_start()
		State.HOLDING:
			_tick_holding(intent, trigger, secondary, delta)
		State.HOLDING_SHELL:
			_tick_holding_shell(intent, trigger, secondary, delta)


func cancel() -> void:
	if state == State.HOLDING and is_instance_valid(body) and body.holder == caster:
		body.release(body.get_velocity(), 0.0)
	if state == State.HOLDING_SHELL and is_instance_valid(shell) and shell.holder == caster:
		shell.release(shell.get_velocity())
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

#region Queries (HUD, target marker, body animation)

func is_active() -> bool:
	return state != State.IDLE


func is_holding() -> bool:
	if state == State.HOLDING_SHELL:
		return is_instance_valid(shell) and shell.holder == caster and _rise_time >= data.rise_time * 2.0
	return state == State.HOLDING and is_instance_valid(body) and body.holder == caster and _rise_time >= data.rise_time


func wants_aim_stance() -> bool:
	return state != State.IDLE or _follow_through > 0.0


func get_move_speed_multiplier() -> float:
	if state == State.HOLDING_SHELL:
		return 0.75
	if state != State.HOLDING or not is_instance_valid(body):
		return 1.0
	return lerpf(1.0, data.full_load_speed, clampf(body.get_volume() / get_capacity(), 0.0, 1.0))


func get_hint() -> String:
	if state == State.HOLDING_SHELL:
		if _charging:
			return "Release {primary} to throw"
		return "{primary} throw · {secondary} let go · {form} ball / wall · {wave} send it as a wave · {adjust} push / pull"
	if state == State.HOLDING:
		if _charging:
			return "Release {primary} to throw"
		return "{primary} throw (hold to charge) · {secondary} let go · {adjust} push / pull"
	match _target.get("kind", &""):
		&"water":
			if not _target.get("valid", false):
				return String(_target.get("reason", ""))
			return "{primary} draw %s of water%s · {adjust} how much" % [_format_volume(_target.get("volume", draw_volume)), " (giant)" if is_giant() else ""]
		&"water_body":
			if not _target.get("valid", false):
				return String(_target.get("reason", ""))
			return "{primary} take hold of this water (%s)" % _format_volume(_target.get("volume", 0.0))
	return String(_target.get("reason", "Aim at water (a pond, a puddle), or stand in it, to draw it out"))


func get_target_preview() -> Dictionary:
	if state == State.HOLDING_SHELL:
		return {"kind": &"held", "position": shell.get_center(), "valid": true} if is_instance_valid(shell) else {}
	if state == State.HOLDING:
		if not is_instance_valid(body):
			return {}
		return {"kind": &"held", "position": body.get_center(), "valid": true}
	return _target


func get_charge() -> float:
	return _charge_amount() if state == State.HOLDING and _charging else -1.0


func get_focus_point() -> Variant:
	if state == State.HOLDING_SHELL and is_instance_valid(shell):
		return shell.get_center()
	if state == State.HOLDING and is_instance_valid(body):
		return body.get_center()
	if _follow_through > 0.0:
		return _follow_through_point
	return null


func get_status_text() -> String:
	if is_giant():
		return "is_giant() water (prototype): draws up to %s" % _format_volume(giant_volume)
	return "holds up to %s" % _format_volume(get_capacity())

#endregion

#region Drawing and taking hold

## The trigger went down while aiming.
func _start() -> void:
	var kind: StringName = _target.get("kind", &"")
	if _target.get("valid", false):
		if kind == &"water_body":
			var candidate: Variant = _target.get("body")
			if is_instance_valid(candidate) and (candidate as LiquidBody).can_be_grabbed_by(caster) and magic.pay(data.grab_cost):
				_hold(candidate as LiquidBody)
				_await_release = true
				world.emit_effect(&"water_grabbed", body.get_center(), {"volume": body.get_volume()})
				return
		elif kind == &"water" and _draw(_target["position"]):
			return
	world.emit_effect(&"ability_failed", caster.get_center(), {"reason": _target.get("reason", "")})


## Takes water out of the surface at `point` and makes it rise to the caster. False if there was
## too little to take or not enough energy.
func _draw(point: Vector3) -> bool:
	var water := world.water
	if water == null:
		return false
	if is_giant():
		return _draw_giant(point)
	var wanted := minf(draw_volume, get_capacity())
	var cost := data.draw_cost + data.draw_cost_per_m3 * wanted
	if not magic.can_pay(cost):
		return false
	var taken := _take_water(point, data.draw_radius, wanted)
	if taken < data.min_draw_volume * 0.5:
		if taken > 0.0:
			_give_back(point, taken, data.draw_radius) # Too little to hold: it stays where it was.
		return false
	magic.pay(data.draw_cost + data.draw_cost_per_m3 * taken)
	# It comes up out of the surface: its lowest water just above it.
	var start := point + Vector3.UP * (LiquidBody.radius_of(taken) * 1.2 + 0.1)
	_hold(world.liquids.spawn(taken, start))
	_rise_time = 0.0
	_rise_from = start
	_last_center = start
	control.center = start
	_await_release = true
	world.emit_effect(&"water_drop", point, {"volume": taken, "speed": 2.0})
	world.emit_effect(&"water_drawn", point, {"volume": taken, "source": caster.get_instance_id()})
	return true


## Takes up to `amount` m³ of water from round `point` (on its surface, `radius` m round): out of
## the water held in a rock when the target is (its "pocket"), else out of the water lying on the
## terrain. Returns the volume taken.
func _take_water(point: Vector3, radius: float, amount: float) -> float:
	var pocket := _target_pocket()
	if pocket != null:
		return pocket.take(point, amount)
	return world.water.take(point, radius, amount)


## Puts `amount` m³ of water just taken (see _take_water()) back where it was taken.
func _give_back(point: Vector3, amount: float, radius: float) -> void:
	var pocket := _target_pocket()
	if pocket != null:
		amount -= pocket.catch_water(point, amount, 0.2)
	if amount > 0.0:
		world.water.add(point, amount, radius)


## The water held in a rock the target is on, or null.
func _target_pocket() -> WaterPocket:
	var candidate: Variant = _target.get("pocket")
	if candidate == null or not is_instance_valid(candidate):
		return null
	return candidate as WaterPocket


func _hold(liquid: LiquidBody) -> void:
	body = liquid
	body.grab(caster)
	control = WaterControl.new()
	control.center = body.get_center()
	_last_center = Vector3.INF
	body.set_control(control)
	state = State.HOLDING
	hold_distance = data.hold_distance
	_rise_time = INF
	_charging = false
	_charge_time = 0.0

#endregion

#region Holding and throwing

func _tick_holding(intent: CharacterIntent, trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(body) or body.is_discarded() or body.get_parcel_count() == 0 or body.holder != caster:
		_clear_state() # Landed, merged away, or taken by someone else.
		return
	if secondary.pressed:
		body.release(body.get_velocity(), 0.25)
		world.emit_effect(&"water_released", body.get_center(), {"volume": body.get_volume()})
		_clear_state()
		return
	var water_volume := body.get_volume()
	if not magic.pay(data.hold_drain * water_volume * delta):
		body.release(body.get_velocity(), 0.25)
		world.emit_effect(&"ability_failed", caster.get_center(), {"reason": "Out of energy: the water slips from your control"})
		_clear_state()
		return
	if intent.adjust != 0:
		hold_distance = clampf(hold_distance + intent.adjust * data.hold_distance_step, data.min_hold_distance, data.max_hold_distance)
	if trigger.pressed and not _charging and not _await_release:
		_charging = true
		_charge_time = 0.0
	if _charging:
		_charge_time += delta
		if not trigger.held:
			_throw(intent)
			return
	var center := _hold_point(intent, water_volume)
	if _rise_time < data.rise_time:
		# Rising out of the surface: up first, then over to the caster.
		_rise_time += delta
		var s := smoothstep(0.0, 1.0, clampf(_rise_time / data.rise_time, 0.0, 1.0))
		var lift := _rise_from + Vector3.UP * data.rise_height
		center = _rise_from.lerp(lift, s).lerp(lift.lerp(center, s), s)
	# The form leads the water by no more than `control_lead`: far water is drawn in, not dropped.
	# It moves as the bender moves it, though: moved faster than the control can follow, the water
	# held least (furthest out) trails behind and breaks off.
	var wanted_velocity := Vector3.ZERO
	if _last_center.is_finite(): # (Not on the first tick of a hold.)
		wanted_velocity = ((center - _last_center) / maxf(delta, 1e-4)).limit_length(MAX_FORM_SPEED)
	_last_center = center
	var middle := body.get_center()
	center = middle + (center - middle).limit_length(data.control_lead)
	var slip := (wanted_velocity - body.get_velocity()).length()
	var strength := get_control_strength(water_volume) * lerpf(1.0, data.slipping_strength, smoothstep(data.slip_speed, data.slip_speed * 3.0, slip))
	control.center = center
	control.velocity = wanted_velocity
	control.grip = data.control_grip * strength
	control.reach = data.control_radius
	control.stiffness = data.control_stiffness * strength
	control.damping = data.control_damping * sqrt(strength)
	control.shaping = data.control_shaping * strength


## Where the held water should be: along the aim, `hold_distance` beyond the caster, a little
## above the line of sight so it doesn't hide the target, and clear of the ground. Charging a
## throw draws it back.
func _hold_point(intent: CharacterIntent, water_volume: float) -> Vector3:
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


func _throw(intent: CharacterIntent) -> void:
	var charge := _charge_amount()
	if not magic.pay(data.full_charge_cost * charge):
		charge = 0.0
	var speed := data.throw_speed * lerpf(1.0, data.charge_speed_multiplier, charge)
	var from := body.get_center()
	var target := _throw_target(intent)
	if (target - from).dot(intent.aim_direction) < 2.0:
		target = from + intent.aim_direction * 20.0 # Never throw backwards at something very close.
	body.release(Ballistics.launch_velocity(from, target, speed, LiquidBody.gravity()))
	_follow_through = FOLLOW_THROUGH_TIME
	_follow_through_point = target
	world.emit_effect(&"water_thrown", from, {"speed": speed, "charge": charge, "volume": body.get_volume()})
	_clear_state()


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
	body = null
	shell = null
	_charging = false
	_charge_time = 0.0
	_rise_time = INF

#endregion

#region Giant water (prototype)

func _draw_giant(point: Vector3) -> bool:
	var taken := _take_water(point, GIANT_DRAW_RADIUS, giant_volume)
	if taken < GIANT_MIN_VOLUME * 0.5:
		if taken > 0.0:
			_give_back(point, taken, GIANT_DRAW_RADIUS)
		return false
	var start := point + Vector3.UP * (LiquidBody.radius_of(taken) + 0.2)
	shell = LiquidShell.create(taken, start)
	world.liquids.add_big(shell)
	shell.grab(caster)
	state = State.HOLDING_SHELL
	_giant_distance = 0.0
	_rise_time = 0.0
	_rise_from = start
	_last_center = start
	_charging = false
	_charge_time = 0.0
	_await_release = true
	world.emit_effect(&"water_drawn", point, {"volume": taken, "source": caster.get_instance_id()})
	return true


func _tick_holding_shell(intent: CharacterIntent, trigger: IntentButton, secondary: IntentButton, delta: float) -> void:
	if not is_instance_valid(shell) or shell.is_discarded() or shell.holder != caster:
		_clear_state()
		return
	if secondary.pressed:
		shell.release(shell.get_velocity())
		world.emit_effect(&"water_released", shell.get_center(), {"volume": shell.get_volume()})
		_clear_state()
		return
	var form_button := intent.button(&"form")
	if form_button != null and form_button.pressed:
		shell.form = LiquidShell.Form.WALL if shell.form == LiquidShell.Form.BALL else LiquidShell.Form.BALL
	var wave_button := intent.button(&"wave")
	if wave_button != null and wave_button.pressed:
		_send_wave(intent)
		return
	if intent.adjust != 0:
		_giant_distance = clampf(_giant_distance + intent.adjust * data.hold_distance_step, -1.0, 8.0)
	if trigger.pressed and not _charging and not _await_release:
		_charging = true
		_charge_time = 0.0
	if _charging:
		_charge_time += delta
		if not trigger.held:
			_throw_shell(intent)
			return
	var flat := _flat_aim(intent)
	var center := _giant_hold_point(intent, flat)
	var rise := data.rise_time * 2.0
	if _rise_time < rise:
		# Rising out of the surface: up first, then over to the caster.
		_rise_time += delta
		var s := smoothstep(0.0, 1.0, clampf(_rise_time / rise, 0.0, 1.0))
		var lift := _rise_from + Vector3.UP * (data.rise_height + 1.0)
		center = _rise_from.lerp(lift, s).lerp(lift.lerp(center, s), s)
	# A wall on the ground has its foot once it has risen and come down there.
	var footing := 0.0
	if shell.form == LiquidShell.Form.WALL and _rise_time >= rise:
		footing = clampf(1.0 - _wall_lift / WALL_FOOT_LIFT, 0.0, 1.0)
	shell.grounded = move_toward(shell.grounded, footing, delta / WALL_FOOT_TIME)
	var wanted_velocity := Vector3.ZERO
	if _last_center.is_finite():
		wanted_velocity = ((center - _last_center) / maxf(delta, 1e-4)).limit_length(GIANT_MAX_FORM_SPEED)
	_last_center = center
	var middle := shell.get_center()
	shell.form_center = middle + (center - middle).limit_length(GIANT_LEAD)
	shell.form_velocity = wanted_velocity
	shell.form_basis = Basis(Vector3.UP.cross(flat).normalized(), Vector3.UP, flat)
	shell.grip = GIANT_GRIP
	shell.stiffness = GIANT_STIFFNESS
	shell.damping = GIANT_DAMPING
	shell.shaping = GIANT_SHAPING


## The aim, made level (the way the caster faces when it is straight up or down).
func _flat_aim(intent: CharacterIntent) -> Vector3:
	var flat := Vector3(intent.aim_direction.x, 0.0, intent.aim_direction.z)
	if flat.length_squared() < 1e-4:
		flat = -caster.global_basis.z
		flat.y = 0.0
	return flat.normalized()


## Where is_giant() water is held: in front of the caster, its near side GIANT_GAP away; a ball's
## bottom just off the ground, a wall standing on the ground (see WALL_SINK); aiming up lifts it.
## Charging a throw draws it back.
func _giant_hold_point(intent: CharacterIntent, flat: Vector3) -> Vector3:
	var half := LiquidShell.form_half_size(shell.form, shell.get_volume())
	var feet := caster.global_position
	var distance := half.z + GIANT_GAP + _giant_distance - 1.0 * _charge_amount()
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


func _throw_shell(intent: CharacterIntent) -> void:
	var charge := _charge_amount()
	var speed := GIANT_THROW_SPEED * lerpf(1.0, data.charge_speed_multiplier, charge)
	var from := shell.get_center()
	var target := _throw_target(intent)
	if (target - from).dot(intent.aim_direction) < 2.0:
		target = from + intent.aim_direction * 20.0
	shell.release(Ballistics.launch_velocity(from, target, speed, LiquidBody.gravity()))
	_follow_through = FOLLOW_THROUGH_TIME
	_follow_through_point = target
	world.emit_effect(&"water_thrown", from, {"speed": speed, "charge": charge, "volume": shell.get_volume()})
	_clear_state()


## Sends the giant water down in front of the caster as a wave running along the aim: it falls onto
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
	shell.feed_wave = wave
	shell.release(flat * WaterWave.SPEED + Vector3.DOWN * 4.0)
	_follow_through = FOLLOW_THROUGH_TIME
	_follow_through_point = middle + flat * 10.0
	world.emit_effect(&"water_thrown", middle, {"speed": WaterWave.SPEED, "charge": 0.0, "volume": shell.get_volume()})
	_clear_state()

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
		var amount := floating.get_volume()
		var reason := ""
		if not magic.can_pay(data.grab_cost):
			reason = "Not enough energy"
		_target = {"kind": &"water_body", "body": floating, "position": floating.get_center(), "volume": amount,
			"radius": floating.get_bounds().size.length() * 0.3, "normal": Vector3.UP, "valid": reason == "", "reason": reason}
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
	var wanted := giant_volume if is_giant() else minf(draw_volume, get_capacity())
	var around := Vector3.ONE * (GIANT_DRAW_RADIUS if is_giant() else data.draw_radius)
	var available := pocket.volume if pocket != null else water.volume_in(AABB(point - around, around * 2.0))
	var amount := minf(wanted, available)
	var reason := ""
	if Vector2(point.x - caster.global_position.x, point.z - caster.global_position.z).length() > data.draw_range:
		reason = "Too far"
	elif amount < (GIANT_MIN_VOLUME if is_giant() else data.min_draw_volume):
		reason = "Not enough water here"
	elif not is_giant() and not magic.can_pay(data.draw_cost + data.draw_cost_per_m3 * amount):
		reason = "Not enough energy"
	_target = {"kind": &"water", "position": point, "normal": Vector3.UP, "radius": data.draw_radius * 0.6, "outline": &"circle",
		"volume": amount, "valid": reason == "", "reason": reason, "pocket": pocket}


## The body of water in the air nearest along the aim (from `from`, along `direction`, before
## `length`), within grab range and free to be taken, or null.
func _water_along_aim(from: Vector3, direction: Vector3, length: float) -> LiquidBody:
	var best: LiquidBody = null
	var nearest := INF
	for candidate in world.liquids.get_bodies():
		if not candidate.can_be_grabbed_by(caster):
			continue
		var center := candidate.get_center()
		var along := (center - from).dot(direction)
		var radius := candidate.get_bounds().size.length() * 0.3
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
