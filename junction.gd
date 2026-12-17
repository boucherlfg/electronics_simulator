extends "res://component.gd"
## Junction: a free point on the grid. Wires can start/end here without touching a port.
## It passes its input straight through to any number of outputs (no delay).

const PREFIX := "J"

func _init() -> void:
	half = Vector2(8.0, 8.0)

func pins() -> Dictionary:
	# "any": wires may arrive at or leave from the same point
	return {"io": {"kind": "any", "pos": Vector2.ZERO, "bits": 0}}

func next_value(ins: Dictionary, _tick: int):
	return ins.get("io", false)

func name_hit(_world_pos: Vector2) -> bool:
	return false

func _draw() -> void:
	var col := level_color()
	draw_circle(Vector2.ZERO, 5.0, col)
	draw_arc(Vector2.ZERO, 5.0, 0, TAU, 16, Color(0.09, 0.10, 0.12), 1.5)
	draw_name()   # draws the selection outline when selected
