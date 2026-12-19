extends RefCounted
## Nets: wires have no direction. Pins joined by wires (directly or through junctions) form a
## net, and the net's level is whatever the output pin on it drives (false if nothing does).
## A connection is {from, fp, to, tp}; `from`/`to` only say which way it was drawn.

static func key(comp: Node, pin: String) -> String:
	return "%d:%s" % [comp.get_instance_id(), pin]

static func _find(parent: Dictionary, k: String) -> String:
	var root := k
	while parent[root] != root:
		root = parent[root]
	while parent[k] != root:   # path compression
		var nxt: String = parent[k]
		parent[k] = root
		k = nxt
	return root

## Levels are false/true on a 1-bit net and an int 0..15 on a hex (4-bit) net.
## Two levels combined on one net (only possible when nothing drives it, or in a clash).
static func merge(a, b):
	if typeof(a) == TYPE_INT or typeof(b) == TYPE_INT:
		return int(a) | int(b)
	return a or b

## True if two levels differ (a bool never equals an int, so a type change counts as a change).
static func differs(a, b) -> bool:
	return typeof(a) != typeof(b) or a != b

static func pin_bits(comp: Node, pin: String) -> int:
	return int(comp.pins()[pin].get("bits", 1))

## Level of every pin that has a wire on it: key(comp, pin) -> level.
static func levels(conns: Array, prev := {}) -> Dictionary:
	return analyze(conns, prev).levels

## For every wired pin: {levels: key -> level, bits: key -> 1 or 4 (0 if the net has only junctions),
## conflicts: key -> true on a net whose outputs disagree}.
## Several outputs may share a net. If they all agree, that is its level. If they disagree it is a
## clash: the net reads 0 and is flagged so it can be drawn red. A net nobody drives keeps the level
## it had last time (`prev`: the levels this function returned before), starting at 0.
static func analyze(conns: Array, prev := {}) -> Dictionary:
	var parent := {}
	var pbits := {}
	var drivers := {}   # pin key -> level of an output pin
	for c in conns:
		var ends := [[c.from, c.fp], [c.to, c.tp]]
		for e in ends:
			var k := key(e[0], e[1])
			if not parent.has(k):
				parent[k] = k
				var pin: Dictionary = e[0].pins()[e[1]]
				pbits[k] = int(pin.get("bits", 1))
				if pin.kind == "out":
					drivers[k] = e[0].out_value(e[1])
		var ra := _find(parent, key(c.from, c.fp))
		var rb := _find(parent, key(c.to, c.tp))
		if ra != rb:
			parent[ra] = rb
	# a conducting transistor joins the nets on its two terminals
	var seen := {}
	for c in conns:
		for comp in [c.from, c.to]:
			if seen.has(comp):
				continue
			seen[comp] = true
			if comp.has_method("conducts") and comp.conducts():
				var ka := key(comp, "a")
				var kb := key(comp, "b")
				if parent.has(ka) and parent.has(kb):
					var ra := _find(parent, ka)
					var rb := _find(parent, kb)
					if ra != rb:
						parent[ra] = rb
	var net_level := {}
	var net_clash := {}
	for k in drivers:
		var r := _find(parent, k)
		if not net_level.has(r):
			net_level[r] = drivers[k]
		elif differs(net_level[r], drivers[k]):
			net_clash[r] = true
	for r in net_clash:
		net_level[r] = 0 if typeof(net_level[r]) == TYPE_INT else false
	var held := {}   # undriven net -> the level it had last time
	if not prev.is_empty():
		for k in parent:
			var r := _find(parent, k)
			if not net_level.has(r) and prev.has(k):
				held[r] = merge(held[r], prev[k]) if held.has(r) else prev[k]
	var net_bits := {}
	for k in pbits:
		if pbits[k] > 0:
			net_bits[_find(parent, k)] = pbits[k]
	var out := {}
	var bits := {}
	var conflicts := {}
	for k in parent:
		var r := _find(parent, k)
		out[k] = net_level[r] if net_level.has(r) else held.get(r, false)
		bits[k] = net_bits.get(r, 0)
		if net_clash.has(r):
			conflicts[k] = true
	return {"levels": out, "bits": bits, "conflicts": conflicts}

## Input levels of one component (pin name -> level) from a levels() result.
static func inputs_of(comp: Node, lv: Dictionary) -> Dictionary:
	var ins := {}
	var pins: Dictionary = comp.pins()
	for pin_name in pins:
		if pins[pin_name].kind == "in":
			ins[pin_name] = lv.get(key(comp, pin_name), false)
	return ins

## Every [comp, pin] on the same net as the given pin (including itself).
static func members(conns: Array, comp: Node, pin: String) -> Array:
	var adj := {}
	for c in conns:
		var ka := key(c.from, c.fp)
		var kb := key(c.to, c.tp)
		if not adj.has(ka):
			adj[ka] = []
		if not adj.has(kb):
			adj[kb] = []
		adj[ka].append([c.to, c.tp])
		adj[kb].append([c.from, c.fp])
	var seen := {key(comp, pin): true}
	var queue := [[comp, pin]]
	var out := []
	while not queue.is_empty():
		var cur: Array = queue.pop_back()
		out.append(cur)
		for nb in adj.get(key(cur[0], cur[1]), []):
			var kn := key(nb[0], nb[1])
			if not seen.has(kn):
				seen[kn] = true
				queue.append(nb)
	return out

static func _has_driver(mem: Array) -> bool:
	for m in mem:
		if m[0].pins()[m[1]].kind == "out":
			return true
	return false

## Would joining the nets of these two pins put two outputs on one net?
static func conflict(conns: Array, a: Dictionary, b: Dictionary) -> bool:
	var ma := members(conns, a.comp, a.pin)
	var kb := key(b.comp, b.pin)
	for m in ma:
		if key(m[0], m[1]) == kb:
			return false   # already the same net
	return _has_driver(ma) and _has_driver(members(conns, b.comp, b.pin))

## The signal width of the net a pin is on (0 if only junctions are on it).
static func net_bits(conns: Array, comp: Node, pin: String) -> int:
	for m in members(conns, comp, pin):
		var b := pin_bits(m[0], m[1])
		if b > 0:
			return b
	return 0

## Would joining these two pins mix a hex wire with a 1-bit one?
static func bits_conflict(conns: Array, a: Dictionary, b: Dictionary) -> bool:
	var ba := net_bits(conns, a.comp, a.pin)
	var bb := net_bits(conns, b.comp, b.pin)
	return ba > 0 and bb > 0 and ba != bb

## Why joining two pins is refused, or "". (Two outputs on one net is allowed: it only turns the wire red
## while they disagree.)
static func problem(conns: Array, a: Dictionary, b: Dictionary) -> String:
	if bits_conflict(conns, a, b):
		return "Can't connect a hex pin (4 bits) to a 1-bit pin. Use a Hex/Binary converter."
	return ""
