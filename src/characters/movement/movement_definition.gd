class_name MovementDefinition
extends Resource
## How a character moves: every speed, height, time and cost of its movement set, and which
## moves it has. The values in use live in data/movement/ (edit them in the Inspector).
## A character without one gets the defaults below.
##
## The set: run, sprint, jump and air jump, a dash that is also a dodge, running up and along
## walls, climbing over ledges, gliding, and a slam down from the air. Stamina pays for the
## moves that defy gravity or dodge; running and sprinting on the ground are free.

@export_group("Moves")
@export var can_dash := true
@export var can_wall_run := true
## Stepping up small ledges and pulling up over taller ones.
@export var can_mantle := true
@export var can_glide := true
@export var can_slam := true
## Jumps allowed in the air before landing (or touching a wall) again.
@export_range(0, 3) var air_jumps := 1

@export_group("Ground")
## Default movement speed (m/s).
@export var run_speed := 6.5
## Speed while holding the dash button after a dash (m/s).
@export var sprint_speed := 11.0
## Speed while pinned under a heavy weight, crawling out from under it (m/s).
@export var crawl_speed := 1.3
## How quickly the wished speed is reached (m/s²).
@export var ground_acceleration := 55.0
## Deceleration when stopping or turning back (m/s²).
@export var ground_braking := 65.0
## Deceleration when going faster than the wished speed (after a dash, a fast landing): the
## momentum is kept for a moment instead of being cut at once (m/s²).
@export var overspeed_friction := 14.0
## How fast the direction of travel turns towards the wished one, at running speed and at
## sprinting speed (rad/s). Running turns on the spot; a sprint carves an arc.
@export var run_turn_rate := 18.0
@export var sprint_turn_rate := 7.5

@export_group("Air")
## Steering acceleration while airborne (m/s²).
@export var air_acceleration := 26.0
## How fast the direction of travel turns in the air (rad/s). Speed is kept through the turn.
@export var air_turn_rate := 4.5
## Horizontal slowdown in the air when there is no movement input (m/s²).
@export var air_drag := 1.5

@export_group("Jump")
## Apex height of a full jump (m).
@export var jump_height := 1.5
## Apex height of a jump made in the air (m).
@export var air_jump_height := 1.4
@export var gravity := 24.0
## Extra gravity while falling, for snappier jumps.
@export var fall_gravity_multiplier := 1.6
## Extra gravity while still rising after Jump was released (short hop).
@export var jump_cut_gravity_multiplier := 2.5
@export var max_fall_speed := 45.0
## A jump still works this long after walking off a ledge (s).
@export var coyote_time := 0.12
## A jump pressed this long before landing happens on landing (s).
@export var jump_buffer_time := 0.12

@export_group("Dash")
## Speed at the start of a dash (m/s), how long it lasts (s), and the speed it ends at: the
## sprint speed, so holding the button carries straight on into a sprint.
@export var dash_speed := 21.0
@export var dash_time := 0.2
@export var dash_exit_speed := 11.0
## A dash with no direction held is a step back, this much shorter.
@export_range(0.3, 1.0) var backstep_share := 0.7
## For this long from its start (s), a dash is a dodge: hits pass through.
@export var dodge_window := 0.25
## Shortest time between the start of two dashes (s).
@export var dash_cooldown := 0.42
## A dash pressed this long before it is possible happens when it is (s).
@export var dash_buffer_time := 0.18
## Most of its speed a jump out of a dash keeps (m/s): the long jump.
@export var dash_jump_speed := 14.5
@export var dash_cost := 18.0

@export_group("Walls")
## Speed up a wall while holding the dash button (m/s), and without it.
@export var wall_run_speed := 9.5
@export var wall_climb_speed := 4.0
## Share of those speeds when moving sideways along the wall.
@export_range(0.3, 1.0) var wall_side_share := 0.75
## Speed down a wall (m/s).
@export var wall_descend_speed := 7.0
## How quickly speed changes on a wall (m/s²).
@export var wall_acceleration := 70.0
## Stamina to get onto a wall, the least needed to try, and what staying on it drains per
## second: running, climbing, and hanging still.
@export var wall_start_cost := 4.0
@export var wall_min_stamina := 10.0
@export var wall_run_drain := 20.0
@export var wall_climb_drain := 10.0
@export var wall_hang_drain := 4.0
## A jump off a wall: speed away from it (m/s). It rises like a normal jump.
@export var wall_jump_push := 7.5
## Seconds after leaving a wall before another can be taken.
@export var wall_cooldown := 0.28
## Upward speed kept when the wall ends under the hands with nothing to stand on (m/s).
@export var wall_top_hop := 6.0

@export_group("Ledges")
## Ledges up to this high are stepped onto without breaking stride (m).
@export var step_height := 0.45
## Highest ledge above the feet that can be pulled up onto: from the air, from a wall, or from
## the ground while holding the dash button (m).
@export var mantle_reach := 1.9
## Time to get over a ledge: a base time plus this much per metre of height (s).
@export var mantle_base_time := 0.09
@export var mantle_time_per_metre := 0.14
## From the air, a ledge is only taken once the jump has slowed to this upward speed (m/s).
@export var mantle_max_rise_speed := 3.0

@export_group("Glide")
## Fall speed while gliding (m/s) and how hard a faster fall is braked (m/s²).
@export var glide_fall_speed := 2.2
@export var glide_brake := 55.0
## Speed the glide carries forward (m/s), how quickly it gets there (m/s²), and how slowly a
## faster arrival (out of a dash, a sprint jump) bleeds down to it (m/s²).
@export var glide_speed := 9.0
@export var glide_acceleration := 16.0
@export var glide_slowdown := 3.0
@export var glide_turn_rate := 3.6
## Stamina to open the glide, and drained per second while it lasts.
@export var glide_start_cost := 3.0
@export var glide_drain := 14.0

@export_group("Slam")
## Height above the ground needed to slam down (m).
@export var slam_min_height := 1.5
## The pause in the air before the dive (s), the dive's speed (m/s), and how much it can be
## steered (m/s).
@export var slam_windup := 0.12
@export var slam_speed := 40.0
@export var slam_steer_speed := 3.0
## Seconds after the impact during which the character barely moves (a dash cuts it short).
@export var slam_recovery := 0.22
## The fall (m) that gives the shockwave its full power.
@export var slam_full_height := 8.0
## Radius of the shockwave (m): the smallest, and what a full-power slam adds.
@export var slam_radius := 2.6
@export var slam_radius_gain := 3.0
## Damage to characters right at the impact: the least, and what full power adds.
@export var slam_damage := 4.0
@export var slam_damage_gain := 22.0
## Knockback given to characters (kg·m/s): the least, and what full power adds.
@export var slam_knockback := 250.0
@export var slam_knockback_gain := 650.0
## Speed given to loose objects (m/s): the least, and what full power adds. Heavy objects get
## less: the push is capped at `slam_object_impulse` (kg·m/s) at full power.
@export var slam_object_speed := 2.0
@export var slam_object_speed_gain := 7.0
@export var slam_object_impulse := 1800.0

@export_group("Stamina")
@export var max_stamina := 100.0
## Stamina regained per second on the ground (and in the water).
@export var stamina_regen := 40.0
## Seconds after spending before stamina starts coming back.
@export var stamina_regen_delay := 0.7

@export_group("Landing")
## Landing faster than this (m/s) is a hard landing: dust and a jolt, nothing more.
@export var hard_landing_speed := 15.0


func get_jump_velocity() -> float:
	return sqrt(2.0 * gravity * jump_height)


func get_air_jump_velocity() -> float:
	return sqrt(2.0 * gravity * air_jump_height)
