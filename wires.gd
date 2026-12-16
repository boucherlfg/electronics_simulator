extends Node2D
## Holds wires between pins, propagates levels and draws everything.
## A connection is {from, fp, to, tp}: component + pin name at each end.

const CELL := 20.0
const HOVER_DIST := 6.0

var connections: Array = []
var preview: Dictionary = {}   # {comp, pin} while the user drags a new wire
var _hover := -1

func _snap(v: float) -> float:
	return roundf(v / CELL) * CELL

func route(a: Vector2, b: Vector2) -> PackedVector2Array:
	var mx := _snap((a.x + b.x) / 2.0)
	return PackedVector2Array([a, Vector2(mx, a.y), Vector2(mx, b.y), b])

func _kind(e: Dictionary) -> String:
	return e.comp.pins()[e.pin].kind

func connect_pins(a: Dictionary, b: Dictionary) -> void:
	if a.comp == b.comp or _kind(a) == _kind(b):
		return
	var src: Dictionary = a if _kind(a) == "out" else b
	var dst: Dictionary = b if _kind(a) == "out" else a
	# an input pin takes a single driver
	connections = connections.filter(func(c): return not (c.to == dst.comp and c.tp == dst.pin))
	connections.append({"from": src.comp, "fp": src.pin, "to": dst.comp, "tp": dst.pin})

func remove_for(comp: Node2D) -> void:
	connections = connections.filter(func(c): return c.from != comp and c.to != comp)

func _wire_points(c: Dictionary) -> PackedVector2Array:
	return route(c.from.pin_global(c.fp), c.to.pin_global(c.tp))

func _dist_to_wire(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for i in range(pts.size() - 1):
		var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
		best = minf(best, p.distance_to(q))
	return best

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE) \
			and _hover >= 0 and _hover < connections.size():
		connections.remove_at(_hover)
		_hover = -1

func _propagate() -> void:
	var comps := get_tree().get_nodes_in_group("components")
	for _pass in range(comps.size() + 1):
		var changed := false
		for comp in comps:
			var ins := {}
			for c in connections:
				if c.to == comp:
					ins[c.tp] = c.from.value
			var before: bool = comp.value
			comp.evaluate(ins)
			if comp.value != before:
				changed = true
				comp.queue_redraw()
		if not changed:
			break

func _process(_delta: float) -> void:
	connections = connections.filter(func(c): return is_instance_valid(c.from) and is_instance_valid(c.to))
	_propagate()
	var mp := get_global_mouse_position()
	_hover = -1
	var best := HOVER_DIST / get_canvas_transform().x.x
	for i in connections.size():
		var d := _dist_to_wire(mp, _wire_points(connections[i]))
		if d < best:
			best = d
			_hover = i
	queue_redraw()

func _draw() -> void:
	for i in connections.size():
		var c: Dictionary = connections[i]
		var col := Color(0.25, 0.85, 0.4) if c.from.value else Color(0.6, 0.65, 0.7)
		if i == _hover:
			col = Color(1, 0.4, 0.4)
		draw_polyline(_wire_points(c), col, 2.0)
	if not preview.is_empty() and is_instance_valid(preview.comp):
		var m := get_global_mouse_position()
		m = Vector2(_snap(m.x), _snap(m.y))
		var a: Vector2 = preview.comp.pin_global(preview.pin)
		var pts := route(a, m) if _kind(preview) == "out" else route(m, a)
		draw_polyline(pts, Color(0.5, 0.7, 1.0), 2.0)
