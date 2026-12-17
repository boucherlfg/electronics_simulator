extends Node2D
## Holds wires between pins, propagates levels and draws everything.
## A connection is {from, fp, to, tp}: component + pin name at each end.

const CELL := 20.0
const HOVER_DIST := 6.0

var connections: Array = []
var preview: Dictionary = {}   # {comp, pin} while the user drags a new wire
var _hover := -1

var tick := 0
var running := true
var rate := 4.0   # ticks per second
var _accum := 0.0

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
		var mp := get_global_mouse_position()
		for comp in get_tree().get_nodes_in_group("components"):
			if comp.hit(mp):
				return   # the component under the mouse gets deleted instead
		connections.remove_at(_hover)
		_hover = -1

## Advance the simulation by one tick: every delayed part (gates and saved components) reads
## the levels from the previous tick, then all of them switch together.
func step() -> void:
	tick += 1
	var snapshot := {}
	for comp in get_tree().get_nodes_in_group("components"):
		if comp.ticked:
			snapshot[comp] = _inputs_of(comp)   # read everything before anything changes
	var next := {}
	for comp in snapshot:
		next[comp] = comp.next_value(snapshot[comp], tick)
	for comp in next:
		if comp.value != next[comp]:
			comp.value = next[comp]
			comp.queue_redraw()

func reset_sim() -> void:
	tick = 0
	for comp in get_tree().get_nodes_in_group("components"):
		if comp.ticked:
			comp.reset_state()

func _inputs_of(comp: Node2D) -> Dictionary:
	var ins := {}
	for c in connections:
		if c.to == comp:
			ins[c.tp] = c.from.out_value(c.fp)
	return ins

## Parts without delay (output pins) just follow their inputs.
func update_instant() -> void:
	for comp in get_tree().get_nodes_in_group("components"):
		if not comp.ticked:
			var v: bool = comp.next_value(_inputs_of(comp), tick)
			if v != comp.value:
				comp.value = v
				comp.queue_redraw()

func _process(_delta: float) -> void:
	connections = connections.filter(func(c): return is_instance_valid(c.from) and is_instance_valid(c.to))
	if running:
		_accum += _delta * rate
		var n := 0
		while _accum >= 1.0 and n < 10:
			_accum -= 1.0
			step()
			n += 1
		_accum = minf(_accum, 1.0)
	update_instant()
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
		var col := Color(0.25, 0.85, 0.4) if c.from.out_value(c.fp) else Color(0.6, 0.65, 0.7)
		if i == _hover:
			col = Color(1, 0.4, 0.4)
		draw_polyline(_wire_points(c), col, 2.0)
	if not preview.is_empty() and is_instance_valid(preview.comp):
		var m := get_global_mouse_position()
		m = Vector2(_snap(m.x), _snap(m.y))
		var a: Vector2 = preview.comp.pin_global(preview.pin)
		var pts := route(a, m) if _kind(preview) == "out" else route(m, a)
		draw_polyline(pts, Color(0.5, 0.7, 1.0), 2.0)
