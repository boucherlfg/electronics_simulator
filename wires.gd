extends Node2D
## Holds wires between pins, propagates levels and draws everything.
## A connection is {from, fp, to, tp}: component + pin name at each end. Wires have no direction
## (see nets.gd): connected pins form a net whose level comes from the one output on it.

const Nets := preload("res://nets.gd")
const Log := preload("res://log.gd")

const CELL := 20.0
const HOVER_DIST := 10.0
var touch_scale := 1.0   # >1 on touch screens: a finger is less exact than a mouse

var connections: Array = []
var hint: Dictionary = {}      # what a wire being drawn would attach to (see main._wire_hint)
var preview: Dictionary = {}   # {comp, pin} while the user drags a new wire
var selected: Array = []   # selected connections (dictionaries from `connections`)

var tick := 0
var running := true
var rate := 4.0   # ticks per second
var _accum := 0.0
var _levels := {}   # net levels from the last update, for drawing
var _bits := {}     # pin key -> signal width of its net, for drawing
var _conflicts := {}   # pin key -> true on a net whose outputs disagree, drawn red
var _had_conflict := false
var warning := ""   # set by connect_pins when the new wire put a second output on a net

func _snap(v: float) -> float:
	return roundf(v / CELL) * CELL

func route(a: Vector2, b: Vector2, mx_override := INF) -> PackedVector2Array:
	var mx := _snap((a.x + b.x) / 2.0) if mx_override == INF else mx_override
	return PackedVector2Array([a, Vector2(mx, a.y), Vector2(mx, b.y), b])

func _kind(e: Dictionary) -> String:
	return e.comp.pins()[e.pin].kind

## Joins two pins with a wire. Returns "" on success or a message saying why it was refused.
func connect_pins(a: Dictionary, b: Dictionary) -> String:
	if a.comp == b.comp:
		return "A wire needs two different parts."
	var why := Nets.problem(connections, a, b)
	if why != "":
		return why
	warning = "Two outputs now drive the same wire. It turns red while they disagree." if Nets.conflict(connections, a, b) else ""
	# which end the wire is drawn from is cosmetic (it only affects routing): outputs first
	var first: Dictionary = a
	var second: Dictionary = b
	if _kind(b) == "out" or _kind(a) == "in":
		first = b
		second = a
	connections.append({"from": first.comp, "fp": first.pin, "to": second.comp, "tp": second.pin})
	return ""

## Would a wire from this pin onto the given wire be refused (hex vs 1 bit)?
func conflicts_with_wire(start: Dictionary, wire: Dictionary) -> bool:
	return wire_problem(start, wire) != ""

## Why a wire from this pin can't attach to that wire (hex vs 1 bit), or "".
func wire_problem(start: Dictionary, wire: Dictionary) -> String:
	return Nets.problem(connections, start, {"comp": wire.from, "pin": wire.fp})

## Why a wire from `start` can't end on `pin`, or "".
func pin_problem(start: Dictionary, pin: Dictionary) -> String:
	if start.comp == pin.comp:
		return "A wire needs two different parts."
	return Nets.problem(connections, start, pin)

func remove_for(comp: Node2D) -> void:
	connections = connections.filter(func(c): return c.from != comp and c.to != comp)

## The vertical run of a wire. Split wires remember the original one so they keep their shape;
## it is ignored if the ends have moved so that it no longer lies between them.
func _mx_for(c: Dictionary, a: Vector2, b: Vector2) -> float:
	if c.has("mx") and c.mx != null:
		var m: float = c.mx
		if m >= minf(a.x, b.x) - 0.01 and m <= maxf(a.x, b.x) + 0.01:
			return m
	return INF

func wire_points(c: Dictionary) -> PackedVector2Array:
	return _wire_points(c)

func _wire_points(c: Dictionary) -> PackedVector2Array:
	var a: Vector2 = c.from.pin_global(c.fp)
	var b: Vector2 = c.to.pin_global(c.tp)
	return route(a, b, _mx_for(c, a, b))

## Closest point on a wire to a world position: {point, seg} (seg = index of the segment).
func closest_on_wire(c: Dictionary, wp: Vector2) -> Dictionary:
	var pts := _wire_points(c)
	var best := INF
	var out := {"point": pts[0], "seg": 0}
	for i in range(pts.size() - 1):
		var q := Geometry2D.get_closest_point_to_segment(wp, pts[i], pts[i + 1])
		var d := wp.distance_to(q)
		if d < best:
			best = d
			out = {"point": q, "seg": i}
	return out

## Replaces wire `c` by two wires that meet at junction `j` (which must sit on the wire).
## Both halves keep the original routing so the wire does not change shape.
func split_wire(c: Dictionary, j: Node2D) -> Dictionary:
	var a: Vector2 = c.from.pin_global(c.fp)
	var b: Vector2 = c.to.pin_global(c.tp)
	var mx0 := _mx_for(c, a, b)
	if mx0 == INF:
		mx0 = _snap((a.x + b.x) / 2.0)
	var seg: int = closest_on_wire({"from": c.from, "fp": c.fp, "to": c.to, "tp": c.tp, "mx": mx0}, j.position).seg
	var ca := {"from": c.from, "fp": c.fp, "to": j, "tp": "io", "mx": j.position.x if seg == 0 else mx0}
	var cb := {"from": j, "fp": "io", "to": c.to, "tp": c.tp, "mx": j.position.x if seg == 2 else mx0}
	connections.erase(c)
	selected.erase(c)
	connections.append(ca)
	connections.append(cb)
	return {"a": ca, "b": cb}

## Undoes split_wire (used when a wire started from a wire is cancelled).
func merge_split(orig: Dictionary, split: Dictionary, j: Node2D) -> void:
	connections.erase(split.a)
	connections.erase(split.b)
	connections.append(orig)



func _dist_to_wire(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for i in range(pts.size() - 1):
		var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
		best = minf(best, p.distance_to(q))
	return best

## The connection under a world position, or {} if none.
func wire_at(wp: Vector2) -> Dictionary:
	var best := HOVER_DIST * touch_scale / get_canvas_transform().x.x
	var found := {}
	for c in connections:
		var d := _dist_to_wire(wp, _wire_points(c))
		if d < best:
			best = d
			found = c
	return found

func delete_selected() -> void:
	connections = connections.filter(func(c): return not selected.has(c))
	selected = []

## Advance the simulation by one tick: every delayed part (gates and saved components) reads
## the levels from the previous tick, then all of them switch together.
func step() -> void:
	tick += 1
	var lv := Nets.levels(connections, _levels)
	var snapshot := {}
	for comp in get_tree().get_nodes_in_group("components"):
		if comp.ticked:
			snapshot[comp] = Nets.inputs_of(comp, lv)   # read everything before anything changes
	var next := {}
	for comp in snapshot:
		next[comp] = comp.next_value(snapshot[comp], tick)
	for comp in next:
		if Nets.differs(comp.value, next[comp]):
			comp.value = next[comp]
			comp.queue_redraw()

func reset_sim() -> void:
	tick = 0
	for comp in get_tree().get_nodes_in_group("components"):
		if comp.ticked:
			comp.reset_state()

## Parts without delay follow their net: junctions show its level, output pins read it.
func update_instant() -> void:
	# Converters feed each other with no delay, so repeat until nothing moves (a few passes at most).
	for _pass in 6:
		var info := Nets.analyze(connections, _levels)
		_levels = info.levels
		_bits = info.bits
		_conflicts = info.conflicts
		if not _conflicts.is_empty() and not _had_conflict:
			Log.warn("Two outputs drive the same wire and disagree: the wire is shown in red and reads 0.")
		_had_conflict = not _conflicts.is_empty()
		var moved := false
		for comp in get_tree().get_nodes_in_group("components"):
			if comp.ticked:
				continue
			var v
			if comp.type_id == "junction":
				v = _levels.get(Nets.key(comp, "io"), false)
			else:
				v = comp.next_value(Nets.inputs_of(comp, _levels), tick)
			if Nets.differs(v, comp.value):
				comp.value = v
				comp.queue_redraw()
				moved = true
		if not moved:
			return

func _process(_delta: float) -> void:
	connections = connections.filter(func(c): return is_instance_valid(c.from) and is_instance_valid(c.to) \
			and c.from.pins().has(c.fp) and c.to.pins().has(c.tp))
	selected = selected.filter(func(c): return connections.has(c))
	if running:
		_accum += _delta * rate
		var n := 0
		while _accum >= 1.0 and n < 10:
			_accum -= 1.0
			step()
			n += 1
		_accum = minf(_accum, 1.0)
	update_instant()
	queue_redraw()

func _draw() -> void:
	for i in connections.size():
		var c: Dictionary = connections[i]
		var k := Nets.key(c.from, c.fp)
		var hex: bool = _bits.get(k, 1) == 4
		var on = _levels.get(k, false)
		var col := Color(0.6, 0.65, 0.7)
		if on:
			col = Color(0.75, 0.55, 1.0) if hex else Color(0.25, 0.85, 0.4)
		elif hex:
			col = Color(0.45, 0.4, 0.6)
		if _conflicts.has(k):
			col = Color(1.0, 0.25, 0.25)
		if selected.has(c):
			draw_polyline(_wire_points(c), Color(1.0, 0.9, 0.3, 0.5), 6.0)
		draw_polyline(_wire_points(c), col, 3.0 if hex else 2.0)
	if not preview.is_empty() and is_instance_valid(preview.comp):
		var m := get_global_mouse_position()
		m = Vector2(_snap(m.x), _snap(m.y))
		var a: Vector2 = preview.comp.pin_global(preview.pin)
		var pts := route(a, m) if _kind(preview) != "in" else route(m, a)
		draw_polyline(pts, Color(0.5, 0.7, 1.0), 2.0)
	_draw_hint()

func _draw_hint() -> void:
	if hint.is_empty():
		return
	var ok := Color(0.4, 1.0, 0.6)
	var bad := Color(1.0, 0.35, 0.35)
	var z: float = 1.0 / get_canvas_transform().x.x   # keep marks the same size on screen
	match hint.kind:
		"pin":
			draw_arc(hint.pos, 13.0 * z, 0.0, TAU, 32, bad if hint.get("bad", false) else ok, 3.0 * z)
		"wire":
			var col := bad if hint.bad else ok
			draw_polyline(_wire_points(hint.wire), Color(col, 0.55), 6.0 * z)
			draw_circle(hint.pos, 6.0 * z, col)
		"empty":
			draw_arc(hint.pos, 6.0 * z, 0.0, TAU, 20, Color(0.6, 0.75, 1.0, 0.8), 2.0 * z)
		"body":
			draw_rect(hint.rect, bad, false, 3.0 * z)
			var m: Vector2 = hint.pos
			var d := 8.0 * z
			draw_line(m - Vector2(d, d), m + Vector2(d, d), bad, 3.0 * z)
			draw_line(m - Vector2(d, -d), m + Vector2(d, -d), bad, 3.0 * z)
