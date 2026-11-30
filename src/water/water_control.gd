class_name WaterControl
extends RefCounted
## A water bender's hold on a body of water (LiquidBody): a control field, not a grip on one point.
##
## Each parcel of the body is pulled towards a target point on a form (a ball in front of the
## bender now; a ring, a whip or a wall later). The field brings the water's middle to the form,
## gathers stray parcels back to it, evens their velocity out with the form's, and holds the water
## up against gravity. But it can only give each parcel so much acceleration (its grip): all of it
## at the middle of the water the bender holds, less further out, none past `reach`. The grip holds
## the water up first, and moves it with what is left. So nothing is scripted:
## - strong control (a high grip) holds a tight form;
## - weak control can't hold the water furthest out up: it sags, necks and drips;
## - moving the form faster than the grip can follow leaves the parcels at the edge behind, and
##   they break off.
## Cohesion and pressure (LiquidBody) still act: they are what keeps the form round.
##
## The magic that holds the body owns its WaterControl and updates it every tick; the body reads it
## in LiquidBody._apply_forces().

## The shapes the water can be held in. Only BALL exists yet.
enum Form { BALL }

var form := Form.BALL
## The form's middle, and how fast it moves (m/s).
var center := Vector3.ZERO
var velocity := Vector3.ZERO
## Most acceleration (m/s²) the field gives a parcel at the middle of the water, gravity included:
## it falls off with the square of the share of the way left to `reach` (m) from there, so the
## water's edge is held much less than its middle, and water past `reach` is let go of. Below
## gravity (about 13.7 m/s² on water), a parcel can't be held up.
var grip := 60.0
var reach := 1.2
## How strongly the water's middle is brought to the form's middle (1/s²), and how quickly each
## parcel's velocity comes to the form's (1/s).
var stiffness := 60.0
var damping := 12.0
## How strongly each parcel is pulled towards the form itself (1/s²): gathers strays without
## squeezing the water (pressure keeps it its size).
var shaping := 10.0


## The point of the form that a parcel at `point` is pulled towards.
func target_for(_point: Vector3) -> Vector3:
	return center
