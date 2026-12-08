class_name WaterPush
extends RefCounted
## How big water (a wave, WaterWave; a shell, LiquidShell) moves what is in it, and is moved back:
## momentum goes both ways (what a body gains, the water loses; the callers take it out of the
## water).
## - Drag: of the water meeting a body in a step (the water's density × the area the body shows the
##   flow × the speed between them × the step), the body takes DRAG of the momentum it carries
##   relative to the body (the rest flows round it). It never ends up faster than the water.
## - Footing: a character pushed harder than FOOTING_FORCE loses its footing: the push staggers it
##   (momentum rules its motion, as after a knockback) and the water carries it off. Gentler water
##   only shoves it, which its legs take up: it stands in a slow flood.
## - Strikes: water closing on a character fast hits it, as the water in the air does
##   (LiquidBody._strike()): one Hit from the momentum of the water reaching it. A thrown shell's
##   strike hurts; a wave's never does (it knocks people down and carries them off).
## - Rocks take what the water gives them as a blow (PhysicalObject.shove()), and are lifted by the
##   water they displace: their friction and their seat in the ground (see Rock) decide how far
##   that moves them, so a seated boulder barely shifts and a small loose rock is carried off.
## - Push back (recoil): the bender feels its own water. Throwing it, sending it off as a wave, or
##   holding it against what it pushes, the water pushes the bender back, braced (BRACE_MASS) and
##   capped (MAX_RECOIL) so that a whole pond thrown only skids it back.

## Share of the momentum (relative to a body) of the water meeting it that the body takes: about a
## round body's drag (a drag coefficient of 1.2, as DRAG × 2).
const DRAG := 0.6
## The most force (N) of moving water a character keeps its footing against.
const FOOTING_FORCE := 200.0
## Pushes that would change a rock's velocity by less than this (m/s) are left out: they would only
## wake it up.
const MIN_PUSH := 0.003
## The bender braces against its own water as if it weighed this much more (kg): the water's push
## back changes its velocity by that momentum over its mass plus this. A 10 m³ ball thrown level at
## 13 m/s (400 kg of water) pushes it back about 1.3 m/s, which its legs take; from about 12 m³
## thrown, or 22 m³ sent as a wave, the push passes PUSH_STAGGER_SPEED and skids it back.
const BRACE_MASS := 4000.0
## The most a push back changes the bender's velocity at once (m/s): a whole pond thrown, or sent off
## as a wave. Over PUSH_STAGGER_SPEED (GameCharacter) it staggers the bender for a moment.
const MAX_RECOIL := 4.0
## Push backs smaller than this (m/s) are left out: the bender's legs take them.
const MIN_RECOIL := 0.02
## A strike only knocks back, without hurting, below this closing speed (m/s); its damage per unit
## of momentum (kg·m/s), the most damage, the share of the momentum passed on as knockback and the
## most knockback (kg·m/s), and the upward push added to it (share of its horizontal part): as the
## water in the air (LiquidBody).
const DAMAGE_SPEED := LiquidBody.MIN_IMPACT_SPEED
const DAMAGE_PER_MOMENTUM := LiquidBody.DAMAGE_PER_MOMENTUM
const MAX_DAMAGE := LiquidBody.MAX_DAMAGE
const KNOCKBACK_TRANSFER := LiquidBody.KNOCKBACK_TRANSFER
const MAX_KNOCKBACK := LiquidBody.MAX_KNOCKBACK
const KNOCKBACK_LIFT := LiquidBody.KNOCKBACK_LIFT


## The velocity change (m/s) that water moving at `water_velocity` gives, in a step of `delta` s, to
## a body of `mass` kg moving at `body_velocity` and showing `area` m² to the flow. Level parts only
## if `level` (water lying on the ground: its weight is buoyancy's business); otherwise up and down
## too (a rock sinking through water held up in the air).
static func drag(water_velocity: Vector3, body_velocity: Vector3, area: float, mass: float, delta: float, level := true) -> Vector3:
	var relative := water_velocity - body_velocity
	if level:
		relative.y = 0.0
	var speed := relative.length()
	if speed < 1e-4 or area <= 0.0:
		return Vector3.ZERO
	var meeting := WaterField.DENSITY * area * speed * delta * DRAG
	return relative * (meeting / (maxf(mass, 0.1) + meeting))


## The water pushes `character` with `impulse` (kg·m/s) this step, a force of `force` N: past
## FOOTING_FORCE it knocks it off its feet.
static func push_character(character: GameCharacter, impulse: Vector3, force: float) -> void:
	if character.is_dead or impulse == Vector3.ZERO:
		return
	if force > FOOTING_FORCE:
		character.apply_knockback(impulse)
	else:
		character.apply_push(impulse / maxf(character.mass, 0.1), 0.0)


## The water pushes `body` (a rock) with `impulse` (kg·m/s) this step. Returns whether it did (a
## rock being raised or sinking away takes nothing, nor does a push too small to matter).
static func push_object(body: PhysicalObject, impulse: Vector3) -> bool:
	if body.freeze or body.is_emerging() or body.is_dissolving() or body.is_queued_for_deletion():
		return false
	if impulse.length() < MIN_PUSH * body.mass:
		return false
	body.shove(impulse)
	return true


## The box (world space) of `object` (a rock's own; a ball of its radius for other objects).
static func bounds_of(object: PhysicalObject) -> AABB:
	var rock := object as Rock
	if rock != null:
		return rock.get_world_bounds()
	var r := object.get_radius()
	return AABB(object.global_position - Vector3.ONE * r, Vector3.ONE * r * 2.0)


## Upward push (kg·m/s) in a step of `delta` s on `body` with `share` of its height in the water:
## the weight of the water it displaces (as PhysicalObject._float()).
static func lift(body: PhysicalObject, share: float, delta: float) -> Vector3:
	return Vector3.UP * (WaterField.DENSITY * body.get_volume() * clampf(share, 0.0, 1.0) * body.get_free_gravity() * delta)


## Water strikes `target` (a character): `momentum` kg·m/s of water closing on it, moving along
## `push` (any length), at `at`. It knocks the character back (KNOCKBACK_TRANSFER of the momentum,
## with a lift), and hurts it too if `hurts` (the caller decides: a shell's water closing at
## DAMAGE_SPEED or faster). Returns the knockback given (kg·m/s), for the water to lose.
static func strike(target: GameCharacter, momentum: float, push: Vector3, hurts: bool, at: Vector3, source: Node, world: World) -> Vector3:
	if momentum <= 0.0 or push.length_squared() < 1e-8 or target.is_dead:
		return Vector3.ZERO
	var impulse := push.normalized() * minf(momentum * KNOCKBACK_TRANSFER, MAX_KNOCKBACK)
	var lifted := impulse
	lifted.y = maxf(impulse.y, 0.0) + Vector2(impulse.x, impulse.z).length() * KNOCKBACK_LIFT
	var damage := minf(momentum * DAMAGE_PER_MOMENTUM, MAX_DAMAGE) if hurts else 0.0
	var hit := Hit.create(damage, lifted, at, source)
	hit.tags.append(Surface.WATER)
	target.receive_hit(hit)
	if world != null:
		world.emit_effect(&"impact", at, {"momentum": momentum, "radius": 0.6, "material": Surface.WATER, "hit": true})
	return impulse


## The water `bender` holds, throws or sends off pushes it back: `impulse` (kg·m/s) is the push, the
## momentum the water lost by the bender's doing (what it gave bodies, or the opposite of what a
## throw gave it). Only its level part: the magic holds the water's weight up, and the ground takes
## what presses the bender down. Returns the velocity change given (m/s).
static func recoil(bender: GameCharacter, impulse: Vector3) -> Vector3:
	if bender == null or bender.is_dead:
		return Vector3.ZERO
	var change := (Vector3(impulse.x, 0.0, impulse.z) / (maxf(bender.mass, 0.1) + BRACE_MASS)).limit_length(MAX_RECOIL)
	if change.length() < MIN_RECOIL:
		return Vector3.ZERO
	bender.apply_push(change, 0.0)
	return change
