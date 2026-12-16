extends "res://component.gd"
## NAND gate: two inputs (a, b), output is NOT (a AND b).

const PREFIX := "N"
const R := 30.0

func _init() -> void:
	half = Vector2(20.0, 30.0)
	ticked = true   # one tick of propagation delay

func pins() -> Dictionary:
	return {
		"a": {"kind": "in", "pos": Vector2(-40, -20)},
		"b": {"kind": "in", "pos": Vector2(-40, 20)},
		"out": {"kind": "out", "pos": Vector2(40, 0)},
	}

func next_value(ins: Dictionary, _tick: int) -> bool:
	return not (ins.get("a", false) and ins.get("b", false))

func _draw() -> void:
	var col := level_color()
	var neutral := Color(0.6, 0.65, 0.7)
	draw_line(Vector2(-40, -20), Vector2(-20, -20), neutral, 2.0)
	draw_line(Vector2(-40, 20), Vector2(-20, 20), neutral, 2.0)
	draw_line(Vector2(R + 8.0, 0), Vector2(40, 0), col, 2.0)
	var pts := PackedVector2Array([Vector2(-20, -R)])
	for i in range(17):
		var a := -PI / 2.0 + PI * i / 16.0
		pts.append(Vector2(cos(a), sin(a)) * R)
	pts.append(Vector2(-20, R))
	draw_colored_polygon(pts, Color(0.25, 0.85, 0.4, 0.9) if value else Color(0.25, 0.28, 0.33))
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, col, 2.0)
	draw_circle(Vector2(R + 4.0, 0), 4.0, Color(0.09, 0.10, 0.12))
	draw_arc(Vector2(R + 4.0, 0), 4.0, 0, TAU, 12, col, 2.0)
	draw_circle(Vector2(-40, -20), 4.0, neutral)
	draw_circle(Vector2(-40, 20), 4.0, neutral)
	draw_circle(Vector2(40, 0), 4.0, col)
	draw_string(ThemeDB.fallback_font, Vector2(-20, 5), "NAND", HORIZONTAL_ALIGNMENT_CENTER, 36, 11,
			Color.BLACK if value else Color.WHITE)
	draw_name()
