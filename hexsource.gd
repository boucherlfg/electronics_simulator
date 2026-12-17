extends "res://component.gd"
## Hex input: click to count 0, 1 ... F, 0. Drives a hex wire (4 bits) carrying that value.

const PREFIX := "HS"

func _init() -> void:
	value = 0

func pins() -> Dictionary:
	return {"out": {"kind": "out", "pos": Vector2(40, 0), "bits": 4}}

func accept_input(v) -> void:
	value = int(v) & 15

func out_value(_pin: String):
	return int(value) & 15

func toggle() -> void:
	value = (int(value) + 1) & 15
	queue_redraw()

func reset_state() -> void:
	value = 0
	queue_redraw()

func _draw() -> void:
	var on := int(value) != 0
	var col := HEX_COLOR if on else Color(0.45, 0.4, 0.6)
	draw_line(Vector2(half.x, 0), Vector2(40, 0), col, 3.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, HEX_COLOR if on else Color(0.25, 0.28, 0.33))
	draw_rect(r, col, false, 2.0)
	draw_pin("out", Vector2(40, 0), Vector2(-1, 0), 4)
	draw_aligned_text(HEX_DIGITS[int(value) & 15], Vector2.ZERO, 24, Color.BLACK if on else Color.WHITE)
	draw_name()
