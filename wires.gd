extends Node2D
## Holds wires between pins, propagates levels and draws everything.
## A connection is [source_component, output_component].

const CELL := 20.0
const HOVER_DIST := 6.0

var connections: Array = []
var preview_from: Node2D = null   # set while the user drags a new wire
var _hover := -1

func _snap(v: float) -> float:
	return roundf(v / CELL) * CELL

func route(a: Vector2, b: Vector2) -> PackedVector2Array:
	var mx := _snap((a.x + b.x) / 2.0)
	return PackedVector2Array([a, Vector2(mx, a.y), Vector2(mx, b.y), b])

func connect_pins(a: Node2D, b: Node2D) -> void:
	if a == b or a.PIN_KIND == b.PIN_KIND:
		return
	var src: Node2D = a if a.PIN_KIND == "out" else b
	var dst: Node2D = b if a.PIN_KIND == "out" else a
	# an input pin takes a single driver
	connections = connections.filter(func(c): return c[1] != dst)
	connections.append([src, dst])

func remove_for(comp: Node2D) -> void:
	connections = connections.filter(func(c): return c[0] != comp and c[1] != comp)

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

func _process(_delta: float) -> void:
	connections = connections.filter(func(c): return is_instance_valid(c[0]) and is_instance_valid(c[1]))
	# propagate levels
	var driven := {}
	for c in connections:
		driven[c[1]] = c[0].value
	for node in get_tree().get_nodes_in_group("components"):
		if node.PIN_KIND == "in":
			var v: bool = driven.get(node, false)
			if node.value != v:
				node.value = v
				node.queue_redraw()
	# hover
	var mp := get_global_mouse_position()
	_hover = -1
	var best := HOVER_DIST / get_canvas_transform().x.x
	for i in connections.size():
		var d := _dist_to_wire(mp, route(connections[i][0].pin_position(), connections[i][1].pin_position()))
		if d < best:
			best = d
			_hover = i
	queue_redraw()

func _draw() -> void:
	var w := 2.0
	for i in connections.size():
		var c = connections[i]
		var on: bool = c[0].value
		var col := Color(0.25, 0.85, 0.4) if on else Color(0.6, 0.65, 0.7)
		if i == _hover:
			col = Color(1, 0.4, 0.4)
		draw_polyline(route(c[0].pin_position(), c[1].pin_position()), col, w)
	if preview_from != null and is_instance_valid(preview_from):
		var m := get_global_mouse_position()
		m = Vector2(_snap(m.x), _snap(m.y))
		var a: Vector2 = preview_from.pin_position()
		var pts := route(a, m) if preview_from.PIN_KIND == "out" else route(m, a)
		draw_polyline(pts, Color(0.5, 0.7, 1.0), w)
