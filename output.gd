extends "res://component.gd"
## Output pin: shows the level on its input.

const PREFIX := "O"

func pins() -> Dictionary:
	return {"in": {"kind": "in", "pos": Vector2(-40, 0)}}

func next_value(ins: Dictionary, _tick: int) -> bool:
	return ins.get("in", false)

func _draw() -> void:
	var lit := Color(1.0, 0.75, 0.2)
	var col := lit if value else Color(0.6, 0.65, 0.7)
	draw_line(Vector2(-40, 0), Vector2(-half.x, 0), col, 2.0)
	draw_circle(Vector2(-40, 0), 4.0, col)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, lit if value else Color(0.25, 0.28, 0.33))
	draw_rect(r, col, false, 2.0)
	draw_string(ThemeDB.fallback_font, Vector2(-half.x, 8.0), "1" if value else "0",
			HORIZONTAL_ALIGNMENT_CENTER, half.x * 2.0, 24, Color.BLACK if value else Color.WHITE)
	draw_name()
