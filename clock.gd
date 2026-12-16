extends "res://component.gd"
## Clock source: toggles every HALF_PERIOD simulation ticks.

const PREFIX := "C"
const HALF_PERIOD := 4

func _init() -> void:
	ticked = true

func pins() -> Dictionary:
	return {"out": {"kind": "out", "pos": Vector2(40, 0)}}

func next_value(_ins: Dictionary, tick: int) -> bool:
	return (tick / HALF_PERIOD) % 2 == 1

func _draw() -> void:
	var col := level_color()
	draw_line(Vector2(half.x, 0), Vector2(40, 0), col, 2.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, Color(0.25, 0.85, 0.4) if value else Color(0.25, 0.28, 0.33))
	draw_rect(r, col, false, 2.0)
	draw_pin("out", Vector2(40, 0), Vector2(-1, 0))
	var wave := PackedVector2Array([Vector2(-14, 8), Vector2(-14, -8), Vector2(-4, -8), Vector2(-4, 8),
			Vector2(6, 8), Vector2(6, -8), Vector2(14, -8)])
	draw_polyline(wave, Color.BLACK if value else Color.WHITE, 2.0)
	draw_name()
