extends "res://component.gd"
## A saved circuit used as a component. Source parts of the saved circuit become
## input pins, Output parts become output pins; the rest runs inside, tick by tick.

const PREFIX := "U"
const Nets := preload("res://nets.gd")

var def_name := ""
var last_changed := false        # did anything inside change on the last evaluation?
var def := {}                    # the saved definition this instance was built from
var parts: Array = []            # internal components (never added to the scene tree)
var conns: Array = []            # internal wires: {from, fp, to, tp}
var _in_nodes := {}              # pin key -> internal Source
var _out_nodes := {}             # pin key -> internal Output
var _pins := {}
var _in_keys: Array = []
var _out_keys: Array = []
var _last_ins := {}

func setup(p_name: String, p_def: Dictionary, factory: Callable) -> void:
	def_name = p_name
	def = p_def
	ticked = true
	var by_id := {}
	var ins: Array = []
	var outs: Array = []
	for p in def.parts:
		var n: Node2D = factory.call(p.type)
		if n == null:
			continue
		n.label_name = p.name
		n.position = Vector2(p.pos[0], p.pos[1])
		n.set_quarter_turns(int(p.get("rot", 0)))
		parts.append(n)
		by_id[p.id] = n
		if p.type == "source":
			ins.append(n)
		elif p.type == "output":
			outs.append(n)
	var by_pos := func(a, b): return a.position.y < b.position.y or (a.position.y == b.position.y and a.position.x < b.position.x)
	ins.sort_custom(by_pos)
	outs.sort_custom(by_pos)
	for w in def.wires:
		if by_id.has(w[0]) and by_id.has(w[2]):
			conns.append({"from": by_id[w[0]], "fp": w[1], "to": by_id[w[2]], "tp": w[3]})

	var font := ThemeDB.fallback_font
	var max_in := 0.0
	var max_out := 0.0
	for n in ins:
		max_in = maxf(max_in, font.get_string_size(n.label_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x)
	for n in outs:
		max_out = maxf(max_out, font.get_string_size(n.label_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x)
	var hx := maxf(40.0, ceilf((max_in + max_out + 24.0) / 2.0 / 20.0) * 20.0)
	half = Vector2(hx, maxi(maxi(ins.size(), outs.size()), 1) * 20.0)
	for i in ins.size():
		var key: String = "i_" + ins[i].label_name
		_in_nodes[key] = ins[i]
		_in_keys.append(key)
		_pins[key] = {"kind": "in", "pos": Vector2(-(hx + 20.0), (i - (ins.size() - 1) / 2.0) * 40.0)}
	for i in outs.size():
		var key: String = "o_" + outs[i].label_name
		_out_nodes[key] = outs[i]
		_out_keys.append(key)
		_pins[key] = {"kind": "out", "pos": Vector2(hx + 20.0, (i - (outs.size() - 1) / 2.0) * 40.0)}

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for n in parts:
			if is_instance_valid(n):
				n.free()

func pins() -> Dictionary:
	return _pins

func out_value(pin: String) -> bool:
	return _out_nodes[pin].value if _out_nodes.has(pin) else false

func next_value(ins: Dictionary, tick: int) -> bool:
	_last_ins = ins
	for key in _in_nodes:
		_in_nodes[key].value = ins.get(key, false)
	# The inner circuit settles completely within this one outer tick: keep running it
	# until it stops changing (capped, so oscillators can't hang).
	var before := capture_state()
	last_changed = _settle(tick, false)
	if last_changed:
		# It never settled. Parts that all switch together can lock into a symmetric flip-flop
		# (two cross-coupled NANDs that start equal swap forever, which real gates would resolve
		# through tiny differences). Try again letting the parts switch one after the other.
		restore_state(before)
		last_changed = _settle(tick, true)
	if last_changed:
		# A true oscillator (a ring of inverters, a clock): it can never settle, so don't pretend to.
		# Advance by a single gate delay per tick instead, so it runs at its natural speed.
		restore_state(before)
		last_changed = _substep(tick, false)
	queue_redraw()
	return _out_nodes[_out_keys[0]].value if not _out_keys.is_empty() else false

## The state of everything inside (part values, recursively), to roll back a failed settle.
func capture_state() -> Array:
	var out := []
	for n in parts:
		out.append([n.value, n.capture_state() if n.has_method("capture_state") else null])
	return [last_changed, out]

func restore_state(s: Array) -> void:
	last_changed = s[0]
	for i in parts.size():
		parts[i].value = s[1][i][0]
		if s[1][i][1] != null:
			parts[i].restore_state(s[1][i][1])

## Runs inner ticks until nothing changes. Returns true if it still had not settled (oscillating).
func _settle(tick: int, sequential: bool) -> bool:
	var changed := _substep(tick, sequential)
	var cap := parts.size() * 2 + 4
	while changed and cap > 0:
		cap -= 1
		changed = _substep(tick, sequential)
	return changed

## One inner tick. Returns true if anything inside changed. Normally every delayed part reads the
## same snapshot and they switch together; `sequential` lets each one see the one before it.
func _substep(tick: int, sequential := false) -> bool:
	var changed := false
	var lv := Nets.levels(conns)
	if sequential:
		for n in parts:
			if not n.ticked:
				continue
			var v: bool = n.next_value(Nets.inputs_of(n, Nets.levels(conns)), tick)
			if n.value != v or n.get("last_changed") == true:
				changed = true
			n.value = v
	else:
		var snapshot := {}
		for n in parts:
			if n.ticked:
				snapshot[n] = Nets.inputs_of(n, lv)
		var next := {}
		for n in snapshot:
			next[n] = n.next_value(snapshot[n], tick)
		for n in next:
			if n.value != next[n] or n.get("last_changed") == true:
				changed = true
			n.value = next[n]
	lv = Nets.levels(conns)   # levels after the parts switched
	for n in parts:
		if not n.ticked:
			var v: bool
			if n.type_id == "junction":
				v = lv.get(Nets.key(n, "io"), false)
			else:
				v = n.next_value(Nets.inputs_of(n, lv), tick)
			if v != n.value:
				changed = true
			n.value = v
	return changed

func reset_state() -> void:
	for n in parts:
		n.reset_state()
	value = false
	queue_redraw()

func _draw() -> void:
	var neutral := Color(0.6, 0.65, 0.7)
	for key in _pins:
		var pin: Dictionary = _pins[key]
		var inp: bool = pin.kind == "in"
		var lit: bool = _last_ins.get(key, false) if inp else out_value(key)
		var col := Color(0.25, 0.85, 0.4) if lit else neutral
		var edge := Vector2(-half.x if inp else half.x, pin.pos.y)
		draw_line(edge, pin.pos, col, 2.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, Color(0.2, 0.22, 0.3))
	draw_rect(r, neutral, false, 2.0)
	for key in _pins:
		var pin: Dictionary = _pins[key]
		var inp: bool = pin.kind == "in"
		var toward := Vector2(1, 0) if inp else Vector2(-1, 0)
		draw_pin(pin.kind, pin.pos, toward)
		# label just inside the body, anchored away from the nearest edge as seen on screen
		var inward := toward.rotated(rotation)
		var anchor := "l" if inward.x > 0.5 else ("r" if inward.x < -0.5 else "c")
		var at: Vector2 = Vector2(pin.pos.x + toward.x * 14.0, pin.pos.y)
		draw_local_text(key.substr(2), at, 11, Color.WHITE, anchor)
	draw_local_text(def_name.get_slice("/", def_name.count("/")), Vector2(0, half.y - 8.0), 10, Color(0.6, 0.7, 0.9))   # leaf name only
	draw_name()
