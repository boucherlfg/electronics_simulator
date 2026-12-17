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

## Level of every pin that has a wire on it: key(comp, pin) -> bool.
static func levels(conns: Array) -> Dictionary:
	var parent := {}
	var drivers := {}   # pin key -> level of an output pin
	for c in conns:
		var ends := [[c.from, c.fp], [c.to, c.tp]]
		for e in ends:
			var k := key(e[0], e[1])
			if not parent.has(k):
				parent[k] = k
				if e[0].pins()[e[1]].kind == "out":
					drivers[k] = e[0].out_value(e[1])
		var ra := _find(parent, key(c.from, c.fp))
		var rb := _find(parent, key(c.to, c.tp))
		if ra != rb:
			parent[ra] = rb
	var net_level := {}
	for k in drivers:
		var r := _find(parent, k)
		net_level[r] = net_level.get(r, false) or drivers[k]
	var out := {}
	for k in parent:
		out[k] = net_level.get(_find(parent, k), false)
	return out

## Input levels of one component (pin name -> bool) from a levels() result.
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
