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
var _in_nodes := {}              # pin key -> internal Sources (several when they share a name)
var _out_nodes := {}             # pin key -> internal Output
var _pins := {}
var _in_keys: Array = []
var _out_keys: Array = []
var _last_ins := {}
var _oscillating := false        # did not settle last time (a clock or ring): advances one gate delay per tick
var _settled := false            # at rest for _last_ins: running again with the same inputs changes nothing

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
		if (p.type == "source" or p.type == "hexsource"):
			ins.append(n)
		elif (p.type == "output" or p.type == "hexoutput"):
			outs.append(n)
	var by_pos := func(a, b): return a.position.y < b.position.y or (a.position.y == b.position.y and a.position.x < b.position.x)
	ins.sort_custom(by_pos)
	outs.sort_custom(by_pos)
	for w in def.wires:
		# (a wire to a port that no longer exists is ignored rather than crashing the circuit)
		if by_id.has(w[0]) and by_id.has(w[2]) and by_id[w[0]].pins().has(w[1]) and by_id[w[2]].pins().has(w[3]):
			conns.append({"from": by_id[w[0]], "fp": w[1], "to": by_id[w[2]], "tp": w[3]})

	# Sources that share a name are one input port that feeds all of them.
	var same := {}
	var first: Array = []
	for n in ins:
		if same.has(n.label_name):
			same[n.label_name].append(n)
		else:
			same[n.label_name] = [n]
			first.append(n)
	ins = first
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
		_in_nodes[key] = same[ins[i].label_name]
		_in_keys.append(key)
		_pins[key] = {"kind": "in", "pos": Vector2(-(hx + 20.0), (i - (ins.size() - 1) / 2.0) * 40.0), "bits": 4 if ins[i].type_id == "hexsource" else 1}
	for i in outs.size():
		var key: String = "o_" + outs[i].label_name
		_out_nodes[key] = outs[i]
		_out_keys.append(key)
		_pins[key] = {"kind": "out", "pos": Vector2(hx + 20.0, (i - (outs.size() - 1) / 2.0) * 40.0), "bits": 4 if outs[i].type_id == "hexoutput" else 1}

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for n in parts:
			if is_instance_valid(n):
				n.free()

func pins() -> Dictionary:
	return _pins

func out_value(pin: String):
	return _out_nodes[pin].value if _out_nodes.has(pin) else false

## True if any output changed on the last evaluation. (`value` is only the first output, so the
## circuit around this part could otherwise miss a change on the second, third... output and stop
## settling too early.)
var out_changed := false

func _out_signature() -> Array:
	var sig := []
	for k in _out_keys:
		sig.append(_out_nodes[k].value)
	return sig

func next_value(ins: Dictionary, tick: int):
	var before := _out_signature()
	var result = _next_value(ins, tick)
	var after := _out_signature()
	out_changed = false
	for i in before.size():
		if Nets.differs(before[i], after[i]):
			out_changed = true
			break
	return result

func _next_value(ins: Dictionary, tick: int):
	_compile()
	var memo_key := -1
	if _pure:
		memo_key = _input_mask(ins)
		if memo_key >= 0 and _memo.has(memo_key):
			# A feedback-free circuit always settles to the same outputs for the same inputs.
			var outs: Array = _memo[memo_key]
			for i in _out_keys.size():
				_out_nodes[_out_keys[i]].value = outs[i]
			_last_ins = ins
			last_changed = false
			_settled = true
			_oscillating = false
			return outs[0] if not outs.is_empty() else false
	if _settled and ins == _last_ins:
		last_changed = false   # same inputs and already at rest: nothing can change
		return _out_nodes[_out_keys[0]].value if not _out_keys.is_empty() else false
	var same_inputs: bool = ins == _last_ins
	_last_ins = ins
	for key in _in_nodes:
		for n in _in_nodes[key]:
			n.accept_input(ins.get(key, false))
	if _oscillating and same_inputs:
		# Known oscillator under these inputs: don't retry settling, just advance one gate delay.
		last_changed = _substep(tick, false)
		queue_redraw()
		return _out_nodes[_out_keys[0]].value if not _out_keys.is_empty() else false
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
	_settled = not last_changed
	_oscillating = last_changed
	var floating := false
	if not _switches.is_empty():   # a floating wire that is read remembers the past: the result is not a function of the inputs
		_float_seen = false
		_net_levels()
		floating = _float_seen
	if memo_key >= 0 and _settled and not floating and _memo.size() < 4096:
		var outs2 := []
		for k in _out_keys:
			outs2.append(_out_nodes[k].value)
		_memo[memo_key] = outs2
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
	_settled = false
	_oscillating = false
	for i in parts.size():
		parts[i].value = s[1][i][0]
		if s[1][i][1] != null:
			parts[i].restore_state(s[1][i][1])

## Runs inner ticks until nothing changes. Returns true if it still had not settled (oscillating).
func _settle(tick: int, sequential: bool) -> bool:
	var changed := _substep(tick, sequential)
	var cap := _ticked_parts().size() * 2 + 4   # an acyclic circuit settles within its depth
	while changed and cap > 0:
		cap -= 1
		changed = _substep(tick, sequential)
	return changed

# ---- compiled wiring: the inner circuit never changes, so work out its nets once ----

var _compiled := false
var _pure := false               # no feedback anywhere inside (nested parts included)
var _memo := {}                  # input bits -> settled output values (only for pure circuits)
var _n_nets := 0
var _drivers: Array = []         # net -> [[part, pin], ...] of output pins on it
var _in_nets := {}               # part -> [[pin, net], ...] of its input pins (all other inputs read false)
var _io_net := {}                # junction -> net
var _switches: Array = []        # [transistor, net of a, net of b]
var _read: Array = []            # net -> true if some input pin reads it
var _float_seen := false         # set by _net_levels when a net that is read is driven by nothing
var _held: Array = []            # net -> level it had when last driven (floating nets keep it)
var _ticked_list: Array = []
var _plain_list: Array = []

func _ticked_parts() -> Array:
	_compile()
	return _ticked_list

func _compile() -> void:
	if _compiled:
		return
	_compiled = true
	var idx := {}
	var parent: Array = []
	var ends: Array = []
	var ep := func(p: Node2D, pin: String) -> int:
		var k := Nets.key(p, pin)
		if not idx.has(k):
			idx[k] = parent.size()
			parent.append(parent.size())
			ends.append([p, pin])
		return idx[k]
	var find := func(i: int) -> int:
		while parent[i] != i:
			parent[i] = parent[parent[i]]
			i = parent[i]
		return i
	for w in conns:
		var a: int = find.call(ep.call(w.from, w.fp))
		var b: int = find.call(ep.call(w.to, w.tp))
		if a != b:
			parent[a] = b
	var net_id := {}
	for i in parent.size():
		var r: int = find.call(i)
		if not net_id.has(r):
			net_id[r] = net_id.size()
	_n_nets = net_id.size()
	var _sw_nets := {}
	_drivers = []
	for i in _n_nets:
		_drivers.append([])
	for i in parent.size():
		var n: int = net_id[find.call(i)]
		var p: Node2D = ends[i][0]
		var pin: String = ends[i][1]
		var kind: String = p.pins()[pin].kind
		if kind == "out":
			_drivers[n].append([p, pin])
		elif kind == "in":
			if not _in_nets.has(p):
				_in_nets[p] = []
			_in_nets[p].append([pin, n])
		elif p.type_id == "junction":
			_io_net[p] = n
		elif p.has_method("conducts"):
			if not _sw_nets.has(p):
				_sw_nets[p] = {}
			_sw_nets[p][pin] = n
	for p in parts:
		if p.ticked:
			_ticked_list.append(p)
		else:
			_plain_list.append(p)
	for p in _sw_nets:
		if _sw_nets[p].has("a") and _sw_nets[p].has("b"):
			_switches.append([p, _sw_nets[p].a, _sw_nets[p].b])
	_read = []
	_read.resize(_n_nets)
	_read.fill(false)
	for p in _in_nets:
		for e in _in_nets[p]:
			_read[e[1]] = true
	_held = []
	_held.resize(_n_nets)
	_held.fill(false)
	_pure = _input_bits() <= 60 and _acyclic()

## True if no signal can travel in a loop, and every nested saved part is itself feedback-free.
func _acyclic() -> bool:
	for p in parts:
		if p.has_method("_compile"):
			p._compile()
			if not p._pure:
				return false
	var succ := {}
	var indeg := {}
	for p in parts:
		succ[p] = []
		indeg[p] = 0
	# Transistors can pass a signal between the nets on their terminals, so for this check all nets
	# a transistor touches count as one, and the transistor itself is a source of that net.
	var par := range(_n_nets)
	var find := func(i: int) -> int:
		while par[i] != i:
			par[i] = par[par[i]]
			i = par[i]
		return i
	for s in _switches:
		var ra: int = find.call(s[1])
		var rb: int = find.call(s[2])
		if ra != rb:
			par[ra] = rb
	var sources := {}   # net group -> parts that can change its level
	for net in _n_nets:
		var r: int = find.call(net)
		if not sources.has(r):
			sources[r] = []
		for d in _drivers[net]:
			sources[r].append(d[0])
	for s in _switches:
		sources[find.call(s[1])].append(s[0])
	for p in parts:
		if _in_nets.has(p):
			for e in _in_nets[p]:
				for src in sources.get(find.call(e[1]), []):
					succ[src].append(p)
					indeg[p] += 1
	var queue: Array = []
	for p in parts:
		if indeg[p] == 0:
			queue.append(p)
	var seen := 0
	while not queue.is_empty():
		var p = queue.pop_back()
		seen += 1
		for s in succ[p]:
			indeg[s] -= 1
			if indeg[s] == 0:
				queue.append(s)
	return seen == parts.size()

func _input_mask(ins: Dictionary) -> int:
	var m := 0
	var off := 0
	for k in _in_keys:
		var bits: int = _pins[k].bits
		m |= (int(ins.get(k, false)) & ((1 << bits) - 1)) << off
		off += bits
	return m

func _input_bits() -> int:
	var t := 0
	for k in _in_keys:
		t += _pins[k].bits
	return t

## Level of every net. Outputs on a net that agree give its level; if they disagree it reads 0.
## Conducting transistors join their two nets. A net nobody drives keeps the level it last had.
func _net_levels() -> Array:
	var lv := []
	lv.resize(_n_nets)
	var driven := []
	var clashed := []
	for i in _n_nets:
		var level = false
		var first := true
		var clash := false
		for d in _drivers[i]:
			var o = d[0].out_value(d[1])
			if first:
				level = o
				first = false
			elif Nets.differs(level, o):
				clash = true
				break
		if clash:   # outputs that disagree: the net reads 0
			level = 0 if typeof(level) == TYPE_INT else false
		lv[i] = level
		driven.append(not first)
		clashed.append(clash)
	if _switches.is_empty():
		return lv
	var par := range(_n_nets)
	var find := func(i: int) -> int:
		while par[i] != i:
			par[i] = par[par[i]]
			i = par[i]
		return i
	for s in _switches:
		if s[0].conducts():
			var ra: int = find.call(s[1])
			var rb: int = find.call(s[2])
			if ra != rb:
				par[ra] = rb
	var g_level := {}
	var g_clash := {}
	var g_held := {}
	var g_read := {}
	for i in _n_nets:
		var r: int = find.call(i)
		if _read[i]:
			g_read[r] = true
		if driven[i]:
			if clashed[i]:
				g_clash[r] = true
			if not g_level.has(r):
				g_level[r] = lv[i]
			elif Nets.differs(g_level[r], lv[i]):
				g_clash[r] = true
		g_held[r] = Nets.merge(g_held[r], _held[i]) if g_held.has(r) else _held[i]
	for r in g_clash:
		g_level[r] = 0 if typeof(g_level[r]) == TYPE_INT else false
	for i in _n_nets:
		var r: int = find.call(i)
		lv[i] = g_level[r] if g_level.has(r) else g_held[r]
		if g_level.has(r):
			_held[i] = lv[i]
		elif g_read.has(r):
			_float_seen = true
	return lv

func _ins_of(p: Node2D, lv: Array) -> Dictionary:
	var ins := {}
	var pins: Dictionary = p.pins()
	for pin_name in pins:
		if pins[pin_name].kind == "in":
			ins[pin_name] = false
	if _in_nets.has(p):
		for e in _in_nets[p]:
			ins[e[0]] = lv[e[1]]
	return ins

## One inner tick. Returns true if anything inside changed. Normally every delayed part reads the
## same snapshot and they switch together; `sequential` lets each one see the one before it.
func _substep(tick: int, sequential := false) -> bool:
	_compile()
	var changed := false
	if sequential:
		for n in _ticked_list:
			var v = n.next_value(_ins_of(n, _net_levels()), tick)
			if Nets.differs(n.value, v) or n.get("last_changed") == true or n.get("out_changed") == true:
				changed = true
			n.value = v
	else:
		var lv := _net_levels()
		var next := []
		for n in _ticked_list:
			next.append(n.next_value(_ins_of(n, lv), tick))
		for i in _ticked_list.size():
			var n: Node2D = _ticked_list[i]
			if Nets.differs(n.value, next[i]) or n.get("last_changed") == true or n.get("out_changed") == true:
				changed = true
			n.value = next[i]
	var lv2 := _net_levels()   # levels after the parts switched
	for n in _plain_list:
		var v
		if n.type_id == "junction":
			v = lv2[_io_net[n]] if _io_net.has(n) else false
		else:
			v = n.next_value(_ins_of(n, lv2), tick)
		if Nets.differs(v, n.value):
			changed = true
		n.value = v
	return changed

func reset_state() -> void:
	_held.fill(false)
	_settled = false
	_oscillating = false
	_last_ins = {}
	for n in parts:
		n.reset_state()
	value = false
	queue_redraw()

func _draw() -> void:
	var neutral := Color(0.6, 0.65, 0.7)
	for key in _pins:
		var pin: Dictionary = _pins[key]
		var inp: bool = pin.kind == "in"
		var lit = _last_ins.get(key, false) if inp else out_value(key)
		var col := (Color(0.75, 0.55, 1.0) if pin.bits == 4 else Color(0.25, 0.85, 0.4)) if lit else neutral
		var edge := Vector2(-half.x if inp else half.x, pin.pos.y)
		draw_line(edge, pin.pos, col, 2.0)
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, Color(0.2, 0.22, 0.3))
	draw_rect(r, neutral, false, 2.0)
	for key in _pins:
		var pin: Dictionary = _pins[key]
		var inp: bool = pin.kind == "in"
		var toward := Vector2(1, 0) if inp else Vector2(-1, 0)
		draw_pin(pin.kind, pin.pos, toward, pin.bits)
		# label just inside the body, anchored away from the nearest edge as seen on screen
		var inward := toward.rotated(rotation)
		var anchor := "l" if inward.x > 0.5 else ("r" if inward.x < -0.5 else "c")
		var at: Vector2 = Vector2(pin.pos.x + toward.x * 14.0, pin.pos.y)
		draw_local_text(key.substr(2), at, 11, Color.WHITE, anchor)
	draw_local_text(def_name.get_slice("/", def_name.count("/")), Vector2(0, half.y - 8.0), 10, Color(0.6, 0.7, 0.9))   # leaf name only
	draw_name()
