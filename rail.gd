extends "res://component.gd"
## Power rails: "on" always drives 1, "off" always drives 0. Wire them to transistors to build gates.

const PREFIX := "R"

func _init() -> void:
	half = Vector2(20.0, 20.0)

func is_on() -> bool:
	return type_id == "on"

func pins() -> Dictionary:
	return {"out": {"kind": "out", "pos": Vector2(40, 0)}}

func next_value(_ins: Dictionary, _tick: int):
	return is_on()

func out_value(_pin: String):
	return is_on()

func reset_state() -> void:
	value = is_on()
	queue_redraw()

func toggle() -> void:
	pass

func _draw() -> void:
	var col := level_color()
	draw_line(Vector2(half.x, 0), Vector2(40, 0), col, 2.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, Color(0.25, 0.85, 0.4) if is_on() else Color(0.18, 0.2, 0.24))
	draw_rect(r, col, false, 2.0)
	draw_pin("out", Vector2(40, 0), Vector2(-1, 0))
	draw_aligned_text("ON" if is_on() else "OFF", Vector2.ZERO, 14, Color.BLACK if is_on() else Color.WHITE)
	draw_name()
