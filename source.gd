extends "res://component.gd"
## Digital source: click to toggle between 0 and 1.

const PREFIX := "S"

func pins() -> Dictionary:
	return {"out": {"kind": "out", "pos": Vector2(40, 0)}}

func toggle() -> void:
	value = not value
	queue_redraw()

func _draw() -> void:
	var col := level_color()
	draw_line(Vector2(half.x, 0), Vector2(40, 0), col, 2.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, Color(0.25, 0.85, 0.4) if value else Color(0.25, 0.28, 0.33))
	draw_rect(r, col, false, 2.0)
	draw_pin("out", Vector2(40, 0), Vector2(-1, 0))
	draw_aligned_text("1" if value else "0", Vector2.ZERO, 24, Color.BLACK if value else Color.WHITE)
	draw_name()
