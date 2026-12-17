extends "res://component.gd"
## Hex output: shows the value (0-F) carried by the hex wire on its input.

const PREFIX := "HO"

func _init() -> void:
	value = 0

func pins() -> Dictionary:
	return {"in": {"kind": "in", "pos": Vector2(-40, 0), "bits": 4}}

func next_value(ins: Dictionary, _tick: int):
	return int(ins.get("in", 0)) & 15

func accept_input(v) -> void:
	value = int(v) & 15

func out_value(_pin: String):
	return int(value) & 15

func reset_state() -> void:
	value = 0
	queue_redraw()

func _draw() -> void:
	var on := int(value) != 0
	var col := HEX_COLOR if on else Color(0.45, 0.4, 0.6)
	draw_line(Vector2(-40, 0), Vector2(-half.x, 0), col, 3.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, HEX_COLOR if on else Color(0.25, 0.28, 0.33))
	draw_rect(r, col, false, 2.0)
	draw_pin("in", Vector2(-40, 0), Vector2(1, 0), 4)
	draw_aligned_text(HEX_DIGITS[int(value) & 15], Vector2.ZERO, 24, Color.BLACK if on else Color.WHITE)
	draw_name()
