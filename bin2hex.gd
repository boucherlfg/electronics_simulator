extends "res://component.gd"
## Binary -> Hex converter: four 1-bit inputs (b0 is the least significant bit), one hex output.

const PREFIX := "C"

func _init() -> void:
	half = Vector2(30.0, 80.0)
	value = 0

func pins() -> Dictionary:
	var p := {"out": {"kind": "out", "pos": Vector2(50, 0), "bits": 4}}
	for i in 4:
		p["b%d" % i] = {"kind": "in", "pos": Vector2(-50, -60 + i * 40)}
	return p

func next_value(ins: Dictionary, _tick: int):
	var v := 0
	for i in 4:
		if ins.get("b%d" % i, false):
			v |= 1 << i
	return v

func out_value(_pin: String):
	return int(value) & 15

func reset_state() -> void:
	value = 0
	queue_redraw()

func _draw() -> void:
	var neutral := Color(0.6, 0.65, 0.7)
	draw_line(Vector2(half.x, 0), Vector2(50, 0), HEX_COLOR, 3.0)
	for i in 4:
		draw_line(Vector2(-50, -60 + i * 40), Vector2(-half.x, -60 + i * 40), neutral, 2.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, Color(0.2, 0.22, 0.3))
	draw_rect(r, neutral, false, 2.0)
	draw_pin("out", Vector2(50, 0), Vector2(-1, 0), 4)
	draw_local_text("BIN", Vector2(4, -4), 12, Color(0.6, 0.7, 0.9), "l")
	draw_local_text("HEX", Vector2(4, 12), 12, Color.WHITE, "l")
	for i in 4:
		draw_pin("in", Vector2(-50, -60 + i * 40), Vector2(1, 0))
		draw_local_text("b%d" % i, Vector2(-14, -60 + i * 40), 11, Color.WHITE, "l")
	draw_name()
