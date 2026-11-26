class_name Crosshair
extends Control
## Screen-centre aiming reticle, drawn with primitives.

@export var color := Color(1.0, 1.0, 1.0, 0.9)
@export var outline_color := Color(0.0, 0.0, 0.0, 0.55)
@export var ring_radius := 9.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Zero-size control pinned to the screen centre; _draw() draws around its origin.
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)


func _draw() -> void:
	draw_circle(Vector2.ZERO, 3.0, outline_color)
	draw_circle(Vector2.ZERO, 1.8, color)
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 40, outline_color, 3.0, true)
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 40, Color(color, 0.5), 1.5, true)
