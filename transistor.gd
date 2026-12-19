extends "res://component.gd"
## Transistor used as a switch. The gate (g) controls whether terminals a and b are joined:
## an N-transistor conducts while its gate is 1, a P-transistor while its gate is 0.
## While it conducts the two wires on a and b become one net. `value` is "conducting".
## It reacts one tick after the gate changes.

const PREFIX := "T"

func _init() -> void:
	half = Vector2(20.0, 40.0)
	ticked = true

func is_p() -> bool:
	return type_id == "ptrans"

func pins() -> Dictionary:
	return {
		"g": {"kind": "in", "pos": Vector2(-40, 0)},
		"a": {"kind": "any", "pos": Vector2(0, -40)},
		"b": {"kind": "any", "pos": Vector2(0, 40)},
	}

func conducts() -> bool:
	return value

func next_value(ins: Dictionary, _tick: int):
	var g: bool = ins.get("g", false)
	return (not g) if is_p() else g

func _draw() -> void:
	var neutral := Color(0.6, 0.65, 0.7)
	var chan := Color(0.25, 0.85, 0.4) if value else neutral
	var gate_end := -4.0
	if is_p():
		gate_end = -10.0
		draw_circle(Vector2(-7, 0), 3.0, Color(0.09, 0.10, 0.12))
		draw_arc(Vector2(-7, 0), 3.0, 0, TAU, 12, neutral, 2.0)
	draw_line(Vector2(-40, 0), Vector2(gate_end if is_p() else -4.0, 0), neutral, 2.0)
	draw_line(Vector2(-4, -16), Vector2(-4, 16), neutral, 3.0)
	draw_polyline(PackedVector2Array([Vector2(0, -40), Vector2(0, -24), Vector2(8, -24)]), chan, 2.0)
	draw_polyline(PackedVector2Array([Vector2(0, 40), Vector2(0, 24), Vector2(8, 24)]), chan, 2.0)
	draw_line(Vector2(8, -24), Vector2(8, 24), chan, 3.0)
	draw_pin("in", Vector2(-40, 0), Vector2(1, 0))
	draw_pin("out", Vector2(0, -40), Vector2(0, 1))
	draw_pin("out", Vector2(0, 40), Vector2(0, -1))
	draw_local_text("P" if is_p() else "N", Vector2(16, 0), 11, neutral, "l")
	draw_name()
