class_name Crosshair
extends Control
## Screen-centre aiming reticle, drawn with primitives. An arc around it shows the progress
## of a charge or accumulation (e.g. how big the rock being pulled is).

@export var color := Color(1.0, 1.0, 1.0, 0.9)
@export var outline_color := Color(0.0, 0.0, 0.0, 0.55)
@export var charge_color := Color(0.96, 0.63, 0.26)
@export var ring_radius := 9.0

## 0..1 to show the charge arc, below 0 to hide it.
var charge := -1.0:
	set(value):
		if not is_equal_approx(value, charge):
			charge = value
			queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Zero-size control pinned to the screen centre; _draw() draws around its origin.
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)


func _draw() -> void:
	draw_circle(Vector2.ZERO, 3.0, outline_color)
	draw_circle(Vector2.ZERO, 1.8, color)
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 40, outline_color, 3.0, true)
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 40, Color(color, 0.5), 1.5, true)
	if charge >= 0.0:
		var end_angle := -PI / 2.0 + TAU * clampf(charge, 0.0, 1.0)
		draw_arc(Vector2.ZERO, ring_radius + 6.0, -PI / 2.0, end_angle, 48, outline_color, 6.0, true)
		draw_arc(Vector2.ZERO, ring_radius + 6.0, -PI / 2.0, end_angle, 48, charge_color, 3.5, true)
