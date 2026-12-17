extends Node2D
## Draws the rubber-band selection rectangle above everything else.

var rect := Rect2()
var active := false

func _ready() -> void:
	z_index = 100

func _process(_delta: float) -> void:
	if active or _was_active:
		queue_redraw()
	_was_active = active

var _was_active := false

func _draw() -> void:
	if not active:
		return
	var r := rect.abs()
	draw_rect(r, Color(0.4, 0.7, 1.0, 0.15))
	draw_rect(r, Color(0.4, 0.7, 1.0, 0.9), false, 1.0 / get_canvas_transform().x.x)
