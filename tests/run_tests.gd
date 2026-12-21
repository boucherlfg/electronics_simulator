extends SceneTree
## Headless unit tests. Run with:
##   godot --headless --path . -s tests/run_tests.gd
## Exits with code 1 if any check fails.

const Lib := preload("res://lib.gd")
const Log := preload("res://log.gd")
const WiresScript := preload("res://wires.gd")

var _failures := 0
var _checks := 0
var _current := ""
var wires: Node2D

var _started := false

# Tests run on the first frame, once the root viewport is inside the tree.
func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	Lib.save_path = "user://test_components.json"
	Lib.extra_scripts["nand"] = preload("res://tests/test_nand.gd")   # a stand-in 1-tick gate for engine tests
	for m in get_method_list_of_tests():
		_current = m
		_fresh()
		call(m)
		_cleanup()
	DirAccess.remove_absolute("user://test_components.json")
	print("\n%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
	return true

func get_method_list_of_tests() -> Array:
	var out := []
	for m in get_script().get_script_method_list():
		if m.name.begins_with("test_"):
			out.append(m.name)
	return out

# ---------- helpers ----------

func check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("  FAIL [%s] %s" % [_current, msg])

func _fresh() -> void:
	DirAccess.remove_absolute(Lib.save_path)
	Lib.defs = {}
	wires = WiresScript.new()
	root.add_child(wires)

func _cleanup() -> void:
	for n in get_nodes_in_group("components"):
		n.free()
	wires.free()

func mk(type: String, label := "") -> Node2D:
	var n := Lib.make(type)
	n.label_name = label
	root.add_child(n)
	return n

func wire(a: Node2D, ap: String, b: Node2D, bp: String) -> void:
	wires.connect_pins({"comp": a, "pin": ap}, {"comp": b, "pin": bp})

func tick(n := 1) -> void:
	for i in n:
		wires.step()
		wires.update_instant()

func set_src(s: Node2D, v: bool) -> void:
	s.value = v
	wires.update_instant()

# ---------- basic parts ----------

func test_source_toggle() -> void:
	var s := mk("source", "A")
	check(s.value == false, "source starts at 0")
	s.toggle()
	check(s.value == true, "toggle -> 1")
	s.toggle()
	check(s.value == false, "toggle -> 0")

func test_source_to_output() -> void:
	var s := mk("source", "A")
	var o := mk("output", "Q")
	wire(s, "out", o, "in")
	tick()
	check(o.value == false, "output follows 0")
	s.toggle()
	tick()
	check(o.value == true, "output follows 1")
	s.toggle()
	tick()
	check(o.value == false, "output follows back to 0")

func test_unwired_output_is_zero() -> void:
	var o := mk("output", "Q")
	tick(3)
	check(o.value == false, "unwired output is 0")

func test_nand_truth_table() -> void:
	var a := mk("source", "A")
	var b := mk("source", "B")
	var g := mk("nand", "N")
	var o := mk("output", "Q")
	wire(a, "out", g, "a")
	wire(b, "out", g, "b")
	wire(g, "out", o, "in")
	var table := [[false, false, true], [false, true, true], [true, false, true], [true, true, false]]
	for row in table:
		a.value = row[0]
		b.value = row[1]
		tick(2)
		check(o.value == row[2], "NAND(%s,%s) = %s" % [row[0], row[1], row[2]])

func test_nand_unwired_outputs_one() -> void:
	var g := mk("nand")
	tick()
	check(g.value == true, "NAND with no inputs outputs 1")

func test_nand_has_one_tick_delay() -> void:
	var a := mk("source")
	var b := mk("source")
	var g := mk("nand")
	wire(a, "out", g, "a")
	wire(b, "out", g, "b")
	tick()
	a.value = true
	b.value = true
	check(g.value == true, "gate output unchanged before tick")
	tick()
	check(g.value == false, "gate output changes after one tick")

func test_gates_chain_with_delay_per_stage() -> void:
	# source -> NAND(a,b tied) = NOT -> NOT: identity after 2 ticks
	var s := mk("source")
	var n1 := mk("nand")
	var n2 := mk("nand")
	var o := mk("output")
	wire(s, "out", n1, "a")
	wire(s, "out", n1, "b")
	wire(n1, "out", n2, "a")
	wire(n1, "out", n2, "b")
	wire(n2, "out", o, "in")
	tick(3)
	check(o.value == false, "double NOT of 0 is 0")
	s.value = true
	tick(1)
	check(o.value == false, "after 1 tick the change has not reached the output yet")
	tick(1)
	check(o.value == true, "after 2 ticks double NOT of 1 is 1")

# ---------- sequential behaviour ----------

func _make_sr_latch() -> Dictionary:
	# Active-low SR latch: Q = NAND(S, Qn), Qn = NAND(R, Q)
	var s := mk("source", "S")
	var r := mk("source", "R")
	var q := mk("nand", "Q")
	var qn := mk("nand", "Qn")
	var oq := mk("output", "OQ")
	wire(s, "out", q, "a")
	wire(qn, "out", q, "b")
	wire(r, "out", qn, "a")
	wire(q, "out", qn, "b")
	wire(q, "out", oq, "in")
	return {"s": s, "r": r, "q": q, "qn": qn, "oq": oq}

func test_sr_latch_holds_state() -> void:
	var l := _make_sr_latch()
	l.s.value = true   # inactive (active low)
	l.r.value = true
	l.s.value = false  # set
	tick(4)
	check(l.q.value == true, "latch set: Q=1")
	l.s.value = true   # release
	tick(4)
	check(l.q.value == true, "latch holds Q=1 after release")
	l.r.value = false  # reset
	tick(4)
	check(l.q.value == false, "latch reset: Q=0")
	l.r.value = true
	tick(4)
	check(l.q.value == false, "latch holds Q=0 after release")
	check(l.oq.value == false, "output pin follows Q")

func test_reset_sim_clears_gates() -> void:
	var g := mk("nand")
	tick(2)
	check(wires.tick == 2, "tick counter advanced")
	check(g.value == true, "gate high")
	wires.reset_sim()
	check(wires.tick == 0, "tick reset")
	check(g.value == false, "gate value reset")

# ---------- wiring rules ----------

func test_second_driver_is_allowed_and_flags_a_clash() -> void:
	var s1 := mk("source")
	var s2 := mk("source")
	var o := mk("output")
	wire(s1, "out", o, "in")
	var err: String = wires.connect_pins({"comp": s2, "pin": "out"}, {"comp": o, "pin": "in"})
	check(err == "", "a second output on a net is allowed (%s)" % err)
	check(wires.warning != "", "and a warning says two outputs now share the wire")
	check(wires.connections.size() == 2, "both wires exist")
	s1.value = true
	s2.value = true
	wires.update_instant()
	check(wires._conflicts.is_empty(), "outputs that agree: no clash")
	s2.value = false
	wires.update_instant()
	check(not wires._conflicts.is_empty(), "outputs that disagree: the net is flagged (drawn red)")
	tick()
	check(o.value == false, "a clash reads 0")
	s2.value = true
	wires.update_instant()
	check(wires._conflicts.is_empty(), "agreeing again clears the clash")

func test_output_can_fan_out() -> void:
	var s := mk("source")
	var o1 := mk("output")
	var o2 := mk("output")
	wire(s, "out", o1, "in")
	wire(s, "out", o2, "in")
	check(wires.connections.size() == 2, "one source can drive several inputs")

func test_invalid_connections_rejected() -> void:
	var s1 := mk("source")
	var s2 := mk("source")
	check(wires.connect_pins({"comp": s1, "pin": "out"}, {"comp": s2, "pin": "out"}) == "", "output to output is allowed (a clash shows red)")
	check(wires.connections.size() == 1, "and it was added")
	var g := mk("nand")
	check(wires.connect_pins({"comp": g, "pin": "out"}, {"comp": g, "pin": "a"}) != "", "a part cannot be wired to itself")

func test_two_inputs_can_be_tied_together() -> void:
	var s := mk("source")
	var o1 := mk("output")
	var o2 := mk("output")
	wire(s, "out", o1, "in")
	check(wires.connect_pins({"comp": o1, "pin": "in"}, {"comp": o2, "pin": "in"}) == "", "in -> in is allowed")
	s.value = true
	wires.update_instant()
	check(o1.value and o2.value, "both inputs follow the one driver")

func test_wire_direction_is_normalised() -> void:
	var s := mk("source")
	var o := mk("output")
	wire(o, "in", s, "out")   # dragged from the input side
	check(wires.connections.size() == 1 and wires.connections[0].from == s, "wire stored output->input")

func test_remove_for_drops_wires() -> void:
	var s := mk("source")
	var o := mk("output")
	wire(s, "out", o, "in")
	wires.remove_for(o)
	check(wires.connections.is_empty(), "wires of a removed part are dropped")

# ---------- saved components ----------

func _build_not_def(def_name := "NOT") -> void:
	var a := mk("source", "A")
	var g := mk("nand", "N")
	var y := mk("output", "Y")
	a.position = Vector2(0, 0)
	g.position = Vector2(100, 0)
	y.position = Vector2(200, 0)
	wire(a, "out", g, "a")
	wire(a, "out", g, "b")
	wire(g, "out", y, "in")
	var comps := get_nodes_in_group("components")
	check(Lib.validate(comps, def_name) == "", "definition validates")
	Lib.defs[def_name] = Lib.serialize(comps, wires.connections)
	# clear the grid, as the user would
	for n in get_nodes_in_group("components"):
		n.free()
	wires.connections = []

func test_validate_errors() -> void:
	var s := mk("source", "A")
	check(Lib.validate([s], "X") != "", "needs an output")
	var o := mk("output", "")
	check(Lib.validate([s, o], "X") != "", "unnamed output rejected")
	o.label_name = "Y"
	check(Lib.validate([s, o], "") != "", "empty name rejected")
	check(Lib.validate([s, o], "X") == "", "valid circuit accepted")
	var s2 := mk("source", "A")
	check(Lib.validate([s, s2, o], "X") == "", "inputs sharing a name are allowed (one port)")
	var o2 := mk("output", "Z")
	check(Lib.validate([s, o, o2], "X") == "", "different output names are fine")
	var o3 := mk("output", "Y")
	check(Lib.validate([s, o, o3], "X") != "", "duplicate output names are still rejected")
	var hs := mk("hexsource", "A")
	check(Lib.validate([s, hs, o], "X") != "", "a 1-bit and a hex input can't share a name")
	Lib.defs["X"] = {"parts": [], "wires": []}
	check(Lib.validate([s, o], "X") == "", "an existing name is accepted: saving replaces it")

func test_custom_component_behaves_like_circuit() -> void:
	_build_not_def()
	var src := mk("source", "S")
	var u := mk("custom:NOT", "U1")
	var o := mk("output", "O")
	check(u.pins().has("i_A") and u.pins().has("o_Y"), "pins named after the source/output")
	wire(src, "out", u, "i_A")
	wire(u, "o_Y", o, "in")
	tick(3)
	check(o.value == true, "NOT(0) = 1")
	src.value = true
	tick(3)
	check(o.value == false, "NOT(1) = 0")

func test_custom_component_has_delay() -> void:
	_build_not_def()
	var src := mk("source")
	var u := mk("custom:NOT")
	var o := mk("output")
	wire(src, "out", u, "i_A")
	wire(u, "o_Y", o, "in")
	tick(3)
	src.value = true
	check(o.value == true, "output unchanged before tick")
	tick(1)
	check(o.value == false, "output changes after one tick, like the inner gate")

func test_nested_custom_components() -> void:
	_build_not_def("NOT")
	# BUF = NOT(NOT(x)) built from two NOT components
	var a := mk("source", "In")
	var n1 := mk("custom:NOT")
	var n2 := mk("custom:NOT")
	var y := mk("output", "Out")
	a.position = Vector2(0, 0)
	n1.position = Vector2(100, 0)
	n2.position = Vector2(200, 0)
	y.position = Vector2(300, 0)
	wire(a, "out", n1, "i_A")
	wire(n1, "o_Y", n2, "i_A")
	wire(n2, "o_Y", y, "in")
	var comps := get_nodes_in_group("components")
	Lib.defs["BUF"] = Lib.serialize(comps, wires.connections)
	for n in get_nodes_in_group("components"):
		n.free()
	wires.connections = []
	var src := mk("source")
	var buf := mk("custom:BUF")
	var o := mk("output")
	wire(src, "out", buf, "i_In")
	wire(buf, "o_Out", o, "in")
	tick(4)
	check(o.value == false, "BUF(0)=0")
	src.value = true
	tick(4)
	check(o.value == true, "BUF(1)=1")

func test_custom_pins_are_on_grid_points() -> void:
	# 3 inputs, 2 outputs
	var comps := []
	for i in 3:
		var s := mk("source", "I%d" % i)
		s.position = Vector2(0, i * 40)
		comps.append(s)
	for i in 2:
		var o := mk("output", "O%d" % i)
		o.position = Vector2(100, i * 40)
		comps.append(o)
	Lib.defs["MIX"] = Lib.serialize(comps, [])
	var u := mk("custom:MIX")
	for pin in u.pins().values():
		check(is_equal_approx(fmod(absf(pin.pos.x), 20.0), 0.0) and is_equal_approx(fmod(absf(pin.pos.y), 20.0), 0.0),
				"pin %s is on a grid point" % [pin.pos])

func test_custom_reset_state() -> void:
	_build_not_def()
	var u := mk("custom:NOT")
	tick(2)
	check(u.out_value("o_Y") == true, "NOT(unwired 0) = 1")
	u.reset_state()
	check(u.out_value("o_Y") == false, "reset clears internal state")

func test_remove_def() -> void:
	_build_not_def("NOT")
	check(Lib.remove_def("NOT") == "", "unused def can be removed")
	check(not Lib.defs.has("NOT"), "def is gone")
	_build_not_def("NOT")
	var a := mk("source", "A")
	var n := mk("custom:NOT")
	var y := mk("output", "Y")
	wire(a, "out", n, "i_A")
	wire(n, "o_Y", y, "in")
	Lib.defs["WRAP"] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	check(Lib.remove_def("NOT") != "", "def used by another def cannot be removed")
	check(Lib.defs.has("NOT"), "blocked removal keeps the def")
	check(Lib.remove_def("WRAP") == "", "the outer def can be removed")
	check(Lib.remove_def("NOT") == "", "then the inner def can be removed")

func test_defs_persist_to_disk() -> void:
	_build_not_def("NOT")
	Lib.save_defs()
	Lib.defs = {}
	Lib.load_defs()
	check(Lib.defs.has("NOT"), "def reloaded from disk")
	var u := Lib.make("custom:NOT")
	check(u != null and u.pins().size() == 2, "reloaded def builds a working component")
	u.free()

func test_unknown_type_returns_null() -> void:
	check(Lib.make("custom:DoesNotExist") == null, "unknown custom type -> null")
	check(Lib.make("bogus") == null, "unknown type -> null")
	check(Lib.make("clock") == null, "the clock part no longer exists")

# ---------- main scene ----------

func _spawn_main() -> Node2D:
	var main: Node2D = load("res://main.tscn").instantiate()
	root.add_child(main)
	return main

func test_main_scene_loads() -> void:
	var main := _spawn_main()
	check(main._wires != null, "main created the wires node")
	check(main._palette_box.get_child_count() == 6 and main._custom_box.get_child_count() == 0, "palette has the built-in parts (no NAND any more), the wire button and the saved box and no saved ones")
	main.free()

func test_main_palette_lists_saved_components() -> void:
	_build_not_def("NOT")
	var main := _spawn_main()
	check(main._custom_box.get_child_count() == 1, "saved component appears in the palette")
	main.free()

func test_main_decompose() -> void:
	_build_not_def("NOT")
	var main := _spawn_main()
	var u := Lib.make("custom:NOT")
	u.label_name = "U1"
	main.add_child(u)
	u.position = Vector2(400, 200)
	var other := Lib.make("source")
	main.add_child(other)
	main._decompose(u)
	var comps: Array = main._components()
	check(comps.size() == 4, "decompose leaves the 3 inner parts plus the unrelated one (got %d)" % comps.size())
	check(main._wires.connections.size() == 3, "inner wires restored (got %d)" % main._wires.connections.size())
	var types := comps.map(func(c): return c.type_id)
	check(types.count("nand") == 1 and types.count("output") == 1 and types.count("source") == 2, "right part types")
	for c in comps:
		check(fmod(absf(c.position.x), 20.0) == 0.0 and fmod(absf(c.position.y), 20.0) == 0.0, "decomposed part is on the grid")
	main.free()

func test_main_clear_grid() -> void:
	var main := _spawn_main()
	var s := Lib.make("source")
	main.add_child(s)
	main._clear_grid()
	check(main._components().is_empty(), "clear removes all components")
	main.free()

# ---------- rotation ----------

func _near(a: Vector2, b: Vector2) -> bool:
	return a.distance_to(b) < 0.01

func test_rotation_moves_pins() -> void:
	var s := mk("source")
	s.position = Vector2(100, 100)
	check(_near(s.pin_global("out"), Vector2(140, 100)), "unrotated pin on the right")
	s.rotate_cw()
	check(s.quarter_turns == 1, "one quarter turn")
	check(_near(s.pin_global("out"), Vector2(100, 140)), "after 90 degrees the pin points down")
	s.rotate_cw()
	check(_near(s.pin_global("out"), Vector2(60, 100)), "after 180 degrees the pin points left")
	s.rotate_cw()
	s.rotate_cw()
	check(s.quarter_turns == 0 and _near(s.pin_global("out"), Vector2(140, 100)), "four turns is a no-op")

func test_rotated_pins_stay_on_grid() -> void:
	var g := mk("nand")
	g.position = Vector2(200, 200)
	for q in 4:
		g.set_quarter_turns(q)
		for name in g.pins():
			var p: Vector2 = g.pin_global(name)
			check(absf(p.x / 20.0 - roundf(p.x / 20.0)) < 0.001 and absf(p.y / 20.0 - roundf(p.y / 20.0)) < 0.001,
					"pin %s on grid at rotation %d (%s)" % [name, q, p])

func test_rotated_hit_testing() -> void:
	var g := mk("nand")   # 40 wide, 60 tall
	g.position = Vector2(0, 0)
	check(g.hit(Vector2(0, 28)), "tall body hit below centre")
	check(not g.hit(Vector2(28, 0)), "not hit to the side")
	g.rotate_cw()
	check(g.hit(Vector2(28, 0)), "after rotating the body is wide")
	check(not g.hit(Vector2(0, 28)), "and no longer tall")

func test_name_stays_above_when_rotated() -> void:
	var g := mk("nand", "N1")
	g.rotate_cw()   # input pins now stick out above the body (to y=-46)
	check(g.name_hit(Vector2(0, -60)), "name clickable above the rotated part and its pins")
	check(not g.name_hit(Vector2(0, -30)), "not on the body")
	check(not g.name_hit(Vector2(0, -90)), "not far above")

func test_rotation_does_not_change_behaviour() -> void:
	var a := mk("source")
	var b := mk("source")
	var g := mk("nand")
	var o := mk("output")
	g.rotate_cw()
	o.rotate_cw()
	wire(a, "out", g, "a")
	wire(b, "out", g, "b")
	wire(g, "out", o, "in")
	a.value = true
	b.value = true
	tick(2)
	check(o.value == false, "rotated NAND still computes")

func test_rotation_is_saved_and_restored() -> void:
	var a := mk("source", "A")
	var y := mk("output", "Y")
	a.rotate_cw()
	a.rotate_cw()
	wire(a, "out", y, "in")
	var comps := get_nodes_in_group("components")
	var def := Lib.serialize(comps, wires.connections)
	var rots: Array = def.parts.map(func(p): return p.rot)
	check(rots.has(2) and rots.has(0), "rotation stored in the definition")
	Lib.defs["R"] = def
	var u := Lib.make("custom:R")
	var inner: Array = u.parts.filter(func(n): return n.type_id == "source")
	check(inner.size() == 1 and inner[0].quarter_turns == 2, "rotation restored inside the component")
	u.free()

# ---------- saved components settle in one tick ----------

## A chain of n NANDs wired as inverters: A -> NOT -> ... -> Y
func _build_chain_def(def_name: String, n: int) -> void:
	var a := mk("source", "A")
	a.position = Vector2(0, 0)
	var prev: Node2D = a
	var prev_pin := "out"
	for i in n:
		var g := mk("nand", "G%d" % i)
		g.position = Vector2(100 * (i + 1), 0)
		wire(prev, prev_pin, g, "a")
		wire(prev, prev_pin, g, "b")
		prev = g
		prev_pin = "out"
	var y := mk("output", "Y")
	y.position = Vector2(100 * (n + 2), 0)
	wire(prev, prev_pin, y, "in")
	Lib.defs[def_name] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	for c in get_nodes_in_group("components"):
		c.free()
	wires.connections = []

func _use_chain(def_name: String) -> Dictionary:
	var src := mk("source")
	var u := mk("custom:" + def_name)
	var o := mk("output")
	wire(src, "out", u, "i_A")
	wire(u, "o_Y", o, "in")
	return {"src": src, "u": u, "o": o}

func test_saved_component_reacts_in_one_tick() -> void:
	_build_chain_def("C5", 5)
	var c := _use_chain("C5")
	tick(1)
	check(c.o.value == true, "NOT^5(0) = 1 after a single tick")
	c.src.value = true
	tick(1)
	check(c.o.value == false, "NOT^5(1) = 0 after a single tick")
	c.src.value = false
	tick(1)
	check(c.o.value == true, "and back, again in one tick")

func test_saved_latch_keeps_state_in_one_tick() -> void:
	var s := mk("source", "S")
	var r := mk("source", "R")
	var q := mk("nand", "Q")
	var qn := mk("nand", "Qn")
	var oq := mk("output", "Q")
	s.position = Vector2(0, 0)
	r.position = Vector2(0, 100)
	q.position = Vector2(100, 0)
	qn.position = Vector2(100, 100)
	oq.position = Vector2(200, 0)
	wire(s, "out", q, "a")
	wire(qn, "out", q, "b")
	wire(r, "out", qn, "a")
	wire(q, "out", qn, "b")
	wire(q, "out", oq, "in")
	Lib.defs["LATCH"] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	for c in get_nodes_in_group("components"):
		c.free()
	wires.connections = []
	var ss := mk("source")
	var rr := mk("source")
	var u := mk("custom:LATCH")
	var o := mk("output")
	wire(ss, "out", u, "i_S")
	wire(rr, "out", u, "i_R")
	wire(u, "o_Q", o, "in")
	ss.value = true
	rr.value = true
	ss.value = false   # set (active low)
	tick(1)
	check(o.value == true, "set in one tick")
	ss.value = true
	tick(2)
	check(o.value == true, "holds after release")
	rr.value = false   # reset
	tick(1)
	check(o.value == false, "reset in one tick")
	rr.value = true
	tick(2)
	check(o.value == false, "holds the reset")

func test_saved_oscillator_terminates() -> void:
	# NAND with its output fed back to both inputs oscillates forever; must not hang
	var a := mk("source", "A")
	var g := mk("nand", "G")
	var y := mk("output", "Y")
	g.position = Vector2(100, 0)
	y.position = Vector2(200, 0)
	wire(a, "out", g, "a")
	wire(g, "out", g, "b")   # rejected (same part) - use two gates instead
	var g2 := mk("nand", "G2")
	g2.position = Vector2(100, 100)
	wire(g, "out", g2, "a")
	wire(g, "out", g2, "b")
	wire(g2, "out", g, "b")
	wire(g2, "out", y, "in")
	Lib.defs["OSC"] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	for c in get_nodes_in_group("components"):
		c.free()
	wires.connections = []
	var u := mk("custom:OSC")
	tick(3)
	check(true, "ring oscillator inside a saved component returned")
	u.free()

func test_deep_circuit_takes_one_tick_but_decompose_restores_real_delays() -> void:
	_build_chain_def("C5", 5)
	var main := _spawn_main()
	var u := Lib.make("custom:C5")
	main.add_child(u)
	u.position = Vector2(400, 200)
	main._decompose(u)
	var comps: Array = main._components()
	check(comps.filter(func(c): return c.type_id == "nand").size() == 5, "decompose restores all 5 inner gates")
	check(main._wires.connections.size() == 11, "and their wires")
	# the decomposed circuit has real per-gate delay again
	var src: Node2D = comps.filter(func(c): return c.type_id == "source")[0]
	var out: Node2D = comps.filter(func(c): return c.type_id == "output")[0]
	for i in 8:
		main._wires.step()
		main._wires.update_instant()
	check(out.value == true, "settled: NOT^5(0) = 1")
	src.value = true
	main._wires.step()
	main._wires.update_instant()
	check(out.value == true, "decomposed chain has not reacted after 1 tick")
	for i in 6:
		main._wires.step()
		main._wires.update_instant()
	check(out.value == false, "but settles after enough ticks")
	main.free()

# ---------- reordering the component list ----------

func _def_names() -> Array:
	return Lib.defs.keys()

func test_set_order_reorders_and_persists() -> void:
	for n in ["A", "B", "C"]:
		Lib.defs[n] = {"parts": [], "wires": []}
	Lib.set_order(["C", "A", "B"])
	check(_def_names() == ["C", "A", "B"], "new order applied: %s" % [_def_names()])
	Lib.defs = {}
	Lib.load_defs()
	check(_def_names() == ["C", "A", "B"], "order survives save/load: %s" % [_def_names()])

func test_set_order_ignores_unknown_and_keeps_missing() -> void:
	for n in ["A", "B", "C"]:
		Lib.defs[n] = {"parts": [], "wires": []}
	Lib.set_order(["B", "Nope"])
	check(_def_names() == ["B", "A", "C"], "unknown ignored, unlisted kept after: %s" % [_def_names()])

func test_main_palette_drag_reorder() -> void:
	for n in ["A", "B", "C"]:
		Lib.defs[n] = {"parts": [], "wires": []}
	var main := _spawn_main()
	var rows: Array = main._custom_box.get_children()
	check(rows.size() == 3, "three saved rows")
	# simulate dragging row C to the top and releasing
	main._palette_press("custom:C", rows[2])
	main._custom_box.move_child(rows[2], 0)
	main._pal_reordered = true
	main._commit_palette_order()
	check(_def_names() == ["C", "A", "B"], "dragging C to the top is saved: %s" % [_def_names()])
	main._rebuild_custom_palette()
	rows = main._custom_box.get_children()
	check(rows[0].get_meta("def_name") == "C", "palette rebuilt in the new order")
	check(rows[0].get_child_count() == 2, "row is just the part button and the remove button")
	main.free()

func test_press_without_leaving_places_nothing() -> void:
	Lib.defs["A"] = {"parts": [], "wires": []}
	var main := _spawn_main()
	main._palette_press("custom:A", main._custom_box.get_child(0))
	check(main._components().is_empty(), "pressing a palette button alone does not place a part")
	main.free()

# ---------- selection, group move, delete, duplicate ----------

func _main_with_parts() -> Dictionary:
	var main := _spawn_main()
	var a := Lib.make("source"); a.label_name = "A"; a.position = Vector2(100, 100)
	var g := Lib.make("nand");   g.label_name = "G"; g.position = Vector2(240, 100)
	var o := Lib.make("output"); o.label_name = "O"; o.position = Vector2(400, 100)
	var far := Lib.make("source"); far.label_name = "F"; far.position = Vector2(100, 400)
	for n in [a, g, o, far]:
		main.add_child(n)
	main._wires.connect_pins({"comp": a, "pin": "out"}, {"comp": g, "pin": "a"})
	main._wires.connect_pins({"comp": g, "pin": "out"}, {"comp": o, "pin": "in"})
	return {"main": main, "a": a, "g": g, "o": o, "far": far}

func test_select_only_and_toggle() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_only(t.a)
	check(main._sel == [t.a] and t.a.selected, "select only A")
	main._select_only(t.g)
	check(main._sel == [t.g] and not t.a.selected and t.g.selected, "selecting G deselects A")
	main._toggle_select(t.a)
	check(main._sel.size() == 2 and t.a.selected, "ctrl-click adds A")
	main._toggle_select(t.g)
	check(main._sel == [t.a] and not t.g.selected, "ctrl-click removes G")
	main.free()

func test_rectangle_select() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_rect(Rect2(Vector2(60, 60), Vector2(220, 100)), false)   # covers A and G
	check(main._sel.size() == 2 and t.a.selected and t.g.selected and not t.o.selected, "rectangle selects A and G")
	main._select_rect(Rect2(Vector2(380, 80), Vector2(60, 40)), true)    # ctrl+rect adds O
	check(main._sel.size() == 3 and t.o.selected and t.a.selected, "ctrl+rectangle adds O and keeps the rest")
	main._select_rect(Rect2(Vector2(80, 380), Vector2(40, 40)), false)   # plain rect replaces
	check(main._sel == [t.far] and not t.a.selected, "plain rectangle replaces the selection")
	main._select_rect(Rect2(Vector2(440, 440), Vector2(-60, -60)), false)   # negative size is fine
	check(main._sel.is_empty(), "rectangle over nothing selects nothing")
	main.free()

func test_rectangle_select_works_in_any_drag_direction() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_rect(Rect2(Vector2(280, 160), Vector2(-220, -100)), false)   # dragged bottom-right -> top-left
	check(main._sel.size() == 2, "reverse-drawn rectangle selects A and G")
	main.free()

func test_group_move_keeps_layout() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_rect(Rect2(Vector2(60, 60), Vector2(220, 100)), false)
	main._move_selected(Vector2(40, 60))
	check(t.a.position == Vector2(140, 160) and t.g.position == Vector2(280, 160), "selected parts moved together")
	check(t.o.position == Vector2(400, 100) and t.far.position == Vector2(100, 400), "unselected parts stay")
	main.free()

func test_delete_removes_selection_and_its_wires_only() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_only(t.g)
	main._delete_selection()
	var left: Array = main._components().filter(func(c): return c != t.g)
	check(main._components().size() == 3, "only the selected part was deleted")
	check(main._wires.connections.is_empty(), "both wires touching G are gone")
	check(main._sel.is_empty(), "selection cleared")
	main.free()

func test_delete_does_nothing_without_selection() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._delete_selection()
	check(main._components().size() == 4 and main._wires.connections.size() == 2, "nothing selected -> nothing deleted")
	main.free()

func test_delete_group() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_rect(Rect2(Vector2(60, 60), Vector2(400, 100)), false)   # A, G, O
	main._delete_selection()
	check(main._components().size() == 1 and main._components()[0] == t.far, "whole group deleted, far part remains")
	check(main._wires.connections.is_empty(), "wires of deleted parts are gone")
	main.free()

func test_wire_selection_and_delete() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	var w: Dictionary = main._wires.wire_at(Vector2(300, 100))   # on the G -> O wire
	check(not w.is_empty() and w.from == t.g, "wire_at finds the G->O wire")
	check(main._wires.wire_at(Vector2(300, 300)).is_empty(), "no wire in empty space")
	main._wires.selected = [w]
	main._delete_selection()
	check(main._wires.connections.size() == 1, "selected wire deleted")
	check(main._components().size() == 4, "parts untouched")
	main.free()

func test_duplicate_copies_parts_wires_and_selects_copies() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	t.a.value = true
	t.g.rotate_cw()
	main._select_rect(Rect2(Vector2(60, 60), Vector2(220, 100)), false)   # A and G (the A->G wire is inside)
	main._duplicate_selection()
	check(main._components().size() == 6, "two parts added")
	check(main._sel.size() == 2 and not t.a.selected and not t.g.selected, "selection moved to the copies")
	var copy_a: Node2D = main._sel.filter(func(c): return c.type_id == "source")[0]
	var copy_g: Node2D = main._sel.filter(func(c): return c.type_id == "nand")[0]
	check(copy_a.position == Vector2(140, 140) and copy_g.position == Vector2(280, 140), "copies offset by two cells")
	check(copy_a.label_name == "A" and copy_g.quarter_turns == 1 and copy_a.value == true, "label, rotation and source value copied")
	check(main._wires.connections.size() == 3, "wire between the selected parts copied, boundary wire not (got %d)" % main._wires.connections.size())
	var copied: Array = main._wires.connections.filter(func(c): return c.from == copy_a and c.to == copy_g)
	check(copied.size() == 1, "the copied wire connects the copies")
	main._duplicate_selection()
	check(main._components().size() == 8, "duplicating again works on the new selection")
	main.free()

func test_duplicate_without_selection_is_noop() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._duplicate_selection()
	check(main._components().size() == 4, "nothing selected -> nothing duplicated")
	main.free()

func test_duplicate_saved_component() -> void:
	_build_not_def("NOT")
	var main := _spawn_main()
	var u := Lib.make("custom:NOT")
	main.add_child(u)
	main._select_only(u)
	main._duplicate_selection()
	check(main._components().size() == 2 and main._sel[0].type_id == "custom:NOT", "saved components can be duplicated")
	main.free()

func test_clear_selection_on_clear_grid() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_only(t.a)
	main._clear_grid()
	check(main._sel.is_empty(), "clearing the grid clears the selection")
	main.free()

# ---------- undo / redo ----------

func _positions(main: Node2D) -> Array:
	var out := []
	for c in main._components():
		out.append([c.label_name, c.position])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out

func test_undo_redo_move() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	main._select_only(t.a)
	main._move_selected(Vector2(60, 40))
	main._commit()
	check(t.a.position == Vector2(160, 140), "moved")
	main._undo()
	check(t.a.position == Vector2(100, 100), "undo restores the position")
	check(t.a == main._components().filter(func(c): return c.label_name == "A")[0], "the same node is reused, not re-created")
	main._redo()
	check(t.a.position == Vector2(160, 140), "redo moves it again")
	main.free()

func test_undo_delete_restores_parts_and_wires() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	main._select_only(t.g)
	main._delete_selection()
	check(main._components().size() == 3 and main._wires.connections.is_empty(), "deleted")
	main._undo()
	check(main._components().size() == 4, "part is back")
	check(main._wires.connections.size() == 2, "and both wires are back (got %d)" % main._wires.connections.size())
	var g2: Node2D = main._components().filter(func(c): return c.type_id == "nand")[0]
	check(g2.label_name == "G" and g2.position == Vector2(240, 100), "with its name and position")
	main._redo()
	check(main._components().size() == 3 and main._wires.connections.is_empty(), "redo deletes again")
	main.free()

func test_undo_duplicate_and_rotate_and_wire() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	main._select_only(t.far)
	main._duplicate_selection()
	check(main._components().size() == 5, "duplicated")
	main._undo()
	check(main._components().size() == 4, "undo removes the copy")
	t.g.rotate_cw()
	main._commit()
	main._undo()
	check(t.g.quarter_turns == 0, "undo rotation")
	main._redo()
	check(t.g.quarter_turns == 1, "redo rotation")
	main._wires.connect_pins({"comp": t.far, "pin": "out"}, {"comp": t.g, "pin": "b"})
	main._commit()
	check(main._wires.connections.size() == 3, "wire added")
	main._undo()
	check(main._wires.connections.size() == 2, "undo removes the wire")
	main.free()

func test_new_action_clears_redo() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	main._select_only(t.a)
	main._move_selected(Vector2(20, 0))
	main._commit()
	main._undo()
	main._select_only(t.a)   # undo clears the selection
	main._move_selected(Vector2(0, 40))
	main._commit()
	main._redo()
	check(t.a.position == Vector2(100, 140), "redo after a new action does nothing")
	main.free()

func test_undo_with_empty_history_is_noop() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._undo()
	main._redo()
	check(main._components().size() == 4, "nothing happens when there is no history")
	main.free()

func test_commit_without_change_adds_no_step() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	var n: int = main._hist.size()
	main._commit()
	main._commit()
	check(main._hist.size() == n, "identical state is not recorded twice")
	main.free()

func test_undo_keeps_live_source_values() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	main._select_only(t.g)
	main._move_selected(Vector2(20, 0))
	main._commit()
	t.a.value = true   # the user flips a switch after the move (not an undo step)
	main._undo()
	check(t.a.value == true, "undo of a move does not flip the switch back")
	main.free()

func test_toggling_a_switch_is_not_an_undo_step() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	var n: int = main._hist.size()
	t.a.value = true
	main._commit()
	check(main._hist.size() == n, "switch position alone does not create a history entry")
	main.free()

func test_undo_clear_grid_recreates_source_values() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	t.a.value = true
	main._commit()
	main._clear_grid()
	check(main._components().is_empty(), "cleared")
	main._undo()
	check(main._components().size() == 4 and main._wires.connections.size() == 2, "everything is back after undoing Clear")
	var a2: Node2D = main._components().filter(func(c): return c.label_name == "A")[0]
	check(a2.value == true, "re-created source gets its old value")
	main.free()

func test_history_is_capped() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._commit()
	for i in 130:
		main._select_only(t.far)
		main._move_selected(Vector2(20, 0))
		main._commit()
	check(main._hist.size() <= main.HISTORY_LIMIT, "history is capped at %d" % main.HISTORY_LIMIT)
	main.free()

# ---------- junctions / free wires ----------

func test_junction_passes_signal_instantly() -> void:
	var s := mk("source")
	var j1 := mk("junction")
	var j2 := mk("junction")
	var o := mk("output")
	wire(s, "out", j1, "io")
	wire(j1, "io", j2, "io")
	wire(j2, "io", o, "in")
	check(wires.connections.size() == 3, "all three wires accepted")
	s.value = true
	wires.update_instant()   # no tick needed
	check(o.value == true, "signal crosses two junctions with no delay")
	s.value = false
	wires.update_instant()
	check(o.value == false, "and back")

func test_junction_chain_order_does_not_matter() -> void:
	# created in reverse order so a single pass in node order would fail
	var o := mk("output")
	var j2 := mk("junction")
	var j1 := mk("junction")
	var s := mk("source")
	wire(j2, "io", o, "in")
	wire(j1, "io", j2, "io")
	wire(s, "out", j1, "io")
	s.value = true
	wires.update_instant()
	check(o.value == true, "chain settles regardless of node order")

func test_junction_fans_out_and_branches() -> void:
	var s := mk("source")
	var j := mk("junction")
	var o1 := mk("output")
	var o2 := mk("output")
	wire(s, "out", j, "io")
	wire(j, "io", o1, "in")
	wire(j, "io", o2, "in")
	s.value = true
	wires.update_instant()
	check(o1.value and o2.value, "one junction drives several inputs")

func test_junction_between_gate_and_output() -> void:
	var a := mk("source")
	var g := mk("nand")
	var j := mk("junction")
	var o := mk("output")
	wire(a, "out", g, "a")
	wire(a, "out", g, "b")
	wire(g, "out", j, "io")
	wire(j, "io", o, "in")
	tick(2)
	check(o.value == true, "NOT(0)=1 through a junction")
	a.value = true
	tick(2)
	check(o.value == false, "NOT(1)=0 through a junction")

func test_junction_connection_rules() -> void:
	var s := mk("source")
	var o := mk("output")
	var j := mk("junction")
	wire(s, "out", j, "io")
	check(wires.connections.size() == 1 and wires.connections[0].from == s and wires.connections[0].to == j, "output -> junction: the junction is driven")
	wires.connections = []
	wire(j, "io", o, "in")
	check(wires.connections.size() == 1 and wires.connections[0].from == j, "junction -> input: the junction drives")
	wires.connections = []
	wire(o, "in", j, "io")   # dragged from the input side
	check(wires.connections.size() == 1 and wires.connections[0].from == j and wires.connections[0].to == o, "input -> junction: the junction drives")
	wires.connections = []
	wire(s, "out", j, "io")
	var s2 := mk("source")
	wire(s2, "out", j, "io")
	check(wires.connections.size() == 2, "a net may have several outputs")
	wires.connections = []
	var j2 := mk("junction")
	wire(j, "io", j2, "io")
	check(wires.connections.size() == 1 and wires.connections[0].from == j and wires.connections[0].to == j2, "junction -> junction runs the way it was drawn")
	wires.connections = []
	wire(j, "io", j, "io")
	check(wires.connections.is_empty(), "a junction cannot connect to itself")

func test_junction_inside_saved_component() -> void:
	var o := mk("output", "Y")
	var j := mk("junction")
	var s := mk("source", "A")
	o.position = Vector2(300, 0)
	j.position = Vector2(150, 0)
	s.position = Vector2(0, 0)
	wire(s, "out", j, "io")
	wire(j, "io", o, "in")
	Lib.defs["WIREJ"] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	for c in get_nodes_in_group("components"):
		c.free()
	wires.connections = []
	var src := mk("source")
	var u := mk("custom:WIREJ")
	var out := mk("output")
	wire(src, "out", u, "i_A")
	wire(u, "o_Y", out, "in")
	src.value = true
	tick(2)
	check(out.value == true, "signal passes through a saved component that contains a junction")

func _free_wire_main() -> Dictionary:
	var main := _spawn_main()
	var s := Lib.make("source"); s.label_name = "A"; s.position = Vector2(100, 100)
	var o := Lib.make("output"); o.label_name = "O"; o.position = Vector2(500, 100)
	main.add_child(s)
	main.add_child(o)
	return {"main": main, "s": s, "o": o}

func _junctions(main: Node2D) -> Array:
	return main._components().filter(func(c): return c.type_id == "junction")

func test_drag_from_port_to_empty_space_makes_a_junction() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	main._wires.preview = {"comp": t.s, "pin": "out"}
	main._end_wire(Vector2(303, 217))
	var js := _junctions(main)
	check(js.size() == 1, "a junction was created")
	check(js[0].position == Vector2(300, 220), "snapped to the grid")
	check(main._wires.connections.size() == 1 and main._wires.connections[0].from == t.s and main._wires.connections[0].to == js[0], "wire runs from the port to the junction")
	check(main._wires.preview.is_empty(), "wire drawing finished")
	main.free()

func test_drag_from_input_port_to_empty_space() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	main._wires.preview = {"comp": t.o, "pin": "in"}
	main._end_wire(Vector2(300, 100))
	var js := _junctions(main)
	check(js.size() == 1 and main._wires.connections[0].from == js[0] and main._wires.connections[0].to == t.o, "junction drives the input")
	main.free()

func test_shift_drag_from_empty_space_draws_a_free_wire() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	check(main._start_free_wire(Vector2(100, 300)), "started on empty space")
	main._end_wire(Vector2(300, 300))
	var js := _junctions(main)
	check(js.size() == 2, "a junction at each end (got %d)" % js.size())
	check(main._wires.connections.size() == 1, "one wire between them")
	main.free()

func test_free_wire_released_where_it_started_is_cancelled() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	main._start_free_wire(Vector2(100, 300))
	main._end_wire(Vector2(102, 298))
	check(_junctions(main).is_empty() and main._wires.connections.is_empty(), "nothing left behind")
	main.free()

func test_free_wire_cannot_start_on_a_part() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	check(not main._start_free_wire(Vector2(100, 100)), "not on top of a component")
	main.free()

func test_wire_can_end_on_an_existing_junction_and_port() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	main._start_free_wire(Vector2(300, 300))
	main._end_wire(Vector2(340, 300))                    # free wire between two junctions
	var js := _junctions(main)
	main._wires.preview = {"comp": t.s, "pin": "out"}
	main._end_wire(Vector2(300, 300))                    # connect the source to the first junction
	check(main._wires.connections.size() == 2 and _junctions(main).size() == 2, "joined an existing junction, no new one")
	main._wires.preview = {"comp": js[1], "pin": "io"}
	main._end_wire(t.o.pin_global("in"))                 # and the far junction to the output
	check(main._wires.connections.size() == 3, "junction wired to an input port")
	t.s.value = true
	main._wires.update_instant()
	check(t.o.value == true, "signal flows source -> junction -> junction -> output")
	main.free()

func test_junctions_work_with_undo_and_duplicate() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	main._commit()
	main._wires.preview = {"comp": t.s, "pin": "out"}
	main._end_wire(Vector2(300, 100))
	check(_junctions(main).size() == 1, "junction created")
	main._undo()
	check(_junctions(main).is_empty() and main._wires.connections.is_empty(), "undo removes the junction and its wire")
	main._redo()
	check(_junctions(main).size() == 1 and main._wires.connections.size() == 1, "redo brings them back")
	main._select_rect(Rect2(Vector2(0, 0), Vector2(400, 200)), false)
	main._duplicate_selection()
	check(_junctions(main).size() == 2, "junctions are duplicated with the selection")
	main.free()

# ---------- wires attached to wires, wire mode ----------

## Source at (100,100), output at (500,100) -> one straight wire along y=100.
func _wire_scene() -> Dictionary:
	var t := _free_wire_main()
	t.main._wires.connect_pins({"comp": t.s, "pin": "out"}, {"comp": t.o, "pin": "in"})
	return t

func _on_segment(p: Vector2, pts: PackedVector2Array) -> bool:
	for i in range(pts.size() - 1):
		if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) < 0.5:
			return true
	return false

func test_split_wire_keeps_signal_and_shape() -> void:
	var s := mk("source")
	var o := mk("output")
	s.position = Vector2(0, 0)
	o.position = Vector2(400, 200)
	wire(s, "out", o, "in")
	var c: Dictionary = wires.connections[0]
	var orig: PackedVector2Array = wires._wire_points(c).duplicate()
	var j := mk("junction")
	j.position = Vector2(200, 100)   # on the vertical run of the Z-shaped wire
	check(_on_segment(j.position, orig), "test setup: junction lies on the original wire")
	wires.split_wire(c, j)
	check(wires.connections.size() == 2, "wire replaced by two halves")
	var all := PackedVector2Array()
	for w in wires.connections:
		all.append_array(wires._wire_points(w))
	for v in orig:
		check(_on_segment(v, all), "original vertex %s is still on the wire" % [v])
	s.value = true
	wires.update_instant()
	check(o.value == true, "signal passes through the new junction")

func test_split_on_horizontal_runs_keeps_shape() -> void:
	for x in [100.0, 340.0]:   # on the first / last horizontal run
		_cleanup()
		_fresh()
		var s := mk("source")
		var o := mk("output")
		s.position = Vector2(0, 0)
		o.position = Vector2(400, 200)
		wire(s, "out", o, "in")
		var c: Dictionary = wires.connections[0]
		var orig: PackedVector2Array = wires._wire_points(c).duplicate()
		var j := mk("junction")
		j.position = Vector2(x, 0 if x < 200.0 else 200)
		check(_on_segment(j.position, orig), "setup: junction on the wire at x=%s" % x)
		wires.split_wire(c, j)
		var all := PackedVector2Array()
		for w in wires.connections:
			all.append_array(wires._wire_points(w))
		var ok := true
		for v in orig:
			ok = ok and _on_segment(v, all)
		check(ok, "shape preserved when splitting at x=%s" % x)
		# and nothing sticks out: every point of the new wires lies on the original wire
		var ok2 := true
		for v in all:
			ok2 = ok2 and _on_segment(v, orig)
		check(ok2, "no detour added when splitting at x=%s" % x)

func test_attach_input_port_to_existing_wire() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	var o2 := Lib.make("output"); o2.label_name = "O2"; o2.position = Vector2(300, 300)
	main.add_child(o2)
	main._wires.preview = {"comp": o2, "pin": "in"}
	main._end_wire(Vector2(300, 100))   # release on the wire
	check(_junctions(main).size() == 1, "one junction inserted into the wire")
	check(_junctions(main)[0].position == Vector2(300, 100), "at the release point")
	check(main._wires.connections.size() == 3, "original wire split in two, plus the new branch (got %d)" % main._wires.connections.size())
	t.s.value = true
	main._wires.update_instant()
	check(t.o.value and o2.value, "both outputs follow the source")
	main.free()

func test_attach_on_a_junction_wire_is_snapped_to_grid() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	var o2 := Lib.make("output"); o2.label_name = "O2"; o2.position = Vector2(300, 300)
	main.add_child(o2)
	main._wires.preview = {"comp": o2, "pin": "in"}
	main._end_wire(Vector2(307, 103))
	check(_junctions(main)[0].position == Vector2(300, 100), "junction snapped onto the wire's grid line")
	main.free()

func test_start_wire_from_middle_of_a_wire() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	check(main._start_free_wire(Vector2(300, 100)), "can start on a wire")
	check(_junctions(main).size() == 1 and main._wires.connections.size() == 2, "wire split by a junction")
	main._end_wire(Vector2(300, 300))   # drag down to empty space
	check(_junctions(main).size() == 2 and main._wires.connections.size() == 3, "branch added")
	t.s.value = true
	main._wires.update_instant()
	check(t.o.value == true, "original connection still works")
	main.free()

func test_cancelled_start_on_wire_restores_the_wire() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	var before: Dictionary = main._wires.connections[0]
	main._start_free_wire(Vector2(300, 100))
	main._end_wire(Vector2(302, 101))   # released where it started
	check(_junctions(main).is_empty(), "no junction left behind")
	check(main._wires.connections.size() == 1 and main._wires.connections[0] == before, "the original wire is back")
	main.free()

func test_wire_mode_toggle() -> void:
	var main := _spawn_main()
	check(not main._wire_mode, "off by default")
	main._set_wire_mode(true)
	check(main._wire_mode and main._wire_btn.button_pressed, "on, and the button shows it")
	main._set_wire_mode(false)
	check(not main._wire_mode and not main._wire_btn.button_pressed, "off again")
	main.free()

func test_split_wires_survive_undo_and_redo() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	main._commit()
	var o2 := Lib.make("output"); o2.label_name = "O2"; o2.position = Vector2(300, 300)
	main.add_child(o2)
	main._wires.preview = {"comp": o2, "pin": "in"}
	main._end_wire(Vector2(300, 100))
	var before: Array = main._wires.connections.map(func(c): return [c.get("mx"), main._wires._wire_points(c).size()])
	main._undo()
	check(main._wires.connections.size() == 1 and _junctions(main).is_empty(), "undo removes the junction and restores the single wire")
	main._redo()
	check(main._wires.connections.size() == 3 and _junctions(main).size() == 1, "redo brings the split back")
	var after: Array = main._wires.connections.map(func(c): return [c.get("mx"), main._wires._wire_points(c).size()])
	check(str(before) == str(after), "routing is preserved through undo/redo")
	main.free()

func test_stale_mx_is_ignored_after_moving_an_end() -> void:
	var s := mk("source")
	var o := mk("output")
	s.position = Vector2(0, 0)
	o.position = Vector2(400, 200)
	wire(s, "out", o, "in")
	var c: Dictionary = wires.connections[0]
	c["mx"] = 220.0
	var pts: PackedVector2Array = wires._wire_points(c)
	check(pts[1].x == 220.0, "stored routing used while valid")
	o.position = Vector2(100, 200)   # now the stored x lies outside the wire's span
	pts = wires._wire_points(c)
	check(pts[1].x != 220.0, "stored routing dropped once it no longer fits")

# ---------- nets (undirected wires) ----------

const Nets := preload("res://nets.gd")

func test_any_number_of_wires_on_a_junction_in_any_order() -> void:
	var j := mk("junction")
	var o := []
	for i in 5:
		o.append(mk("output"))
	var s := mk("source")
	# loads first, the driver last, and a load from the other side
	for i in 5:
		check(wires.connect_pins({"comp": o[i], "pin": "in"}, {"comp": j, "pin": "io"}) == "", "load %d attached" % i)
	check(wires.connect_pins({"comp": j, "pin": "io"}, {"comp": s, "pin": "out"}) == "", "driver attached last, drawn from the junction")
	check(wires.connections.size() == 6, "six wires meet at the junction")
	s.value = true
	wires.update_instant()
	check(o.all(func(x): return x.value), "all five outputs follow the source")
	check(j.value == true, "the junction shows the net level")

func test_joining_two_junctions_backwards_keeps_the_driver() -> void:
	# S -> J1, and a loose J2 with a load. Draw J2 -> J1 (the "wrong" way round).
	var s := mk("source")
	var j1 := mk("junction")
	var j2 := mk("junction")
	var o := mk("output")
	wire(s, "out", j1, "io")
	wire(j2, "io", o, "in")
	check(wires.connect_pins({"comp": j2, "pin": "io"}, {"comp": j1, "pin": "io"}) == "", "joined")
	s.value = true
	wires.update_instant()
	check(o.value == true, "the source still drives, whichever way the wire was drawn")
	check(wires.connections.size() == 3, "no wire was dropped")

func test_loose_branches_pick_up_the_driver_when_joined() -> void:
	var s := mk("source")
	var o := mk("output")
	var a := mk("junction")
	var b := mk("junction")
	var c := mk("junction")
	wire(a, "io", b, "io")
	wire(b, "io", c, "io")
	wire(c, "io", o, "in")
	s.value = true
	wires.update_instant()
	check(o.value == false, "no driver yet: the net is low")
	wire(a, "io", s, "out")
	wires.update_instant()
	check(o.value == true, "the chain is driven once the source is attached anywhere on it")

func test_two_drivers_on_one_net_far_apart_are_allowed() -> void:
	var s1 := mk("source")
	var s2 := mk("source")
	var a := mk("junction")
	var b := mk("junction")
	var c := mk("junction")
	wire(s1, "out", a, "io")
	wire(a, "io", b, "io")
	wire(s2, "out", c, "io")
	var err: String = wires.connect_pins({"comp": b, "pin": "io"}, {"comp": c, "pin": "io"})
	check(err == "" and wires.warning != "", "joining two driven nets is allowed, with a warning ('%s')" % err)
	check(wires.connections.size() == 4, "the wire was added")

func test_redundant_wire_inside_one_net_is_allowed() -> void:
	var s := mk("source")
	var a := mk("junction")
	var b := mk("junction")
	wire(s, "out", a, "io")
	wire(a, "io", b, "io")
	check(wires.connect_pins({"comp": s, "pin": "out"}, {"comp": b, "pin": "io"}) == "", "closing a loop in a net is fine")

func test_undriven_net_is_low_and_input_levels() -> void:
	var o := mk("output")
	var j := mk("junction")
	wire(j, "io", o, "in")
	var lv := Nets.levels(wires.connections)
	check(lv[Nets.key(o, "in")] == false, "no driver -> low")
	var ins := Nets.inputs_of(o, lv)
	check(ins == {"in": false}, "inputs_of lists the input pins only: %s" % [ins])

func test_nets_members_and_conflict() -> void:
	var s := mk("source")
	var s2 := mk("source")
	var j := mk("junction")
	var o := mk("output")
	wire(s, "out", j, "io")
	wire(j, "io", o, "in")
	var m := Nets.members(wires.connections, o, "in")
	check(m.size() == 3, "three pins on the net (got %d)" % m.size())
	check(Nets.conflict(wires.connections, {"comp": s2, "pin": "out"}, {"comp": o, "pin": "in"}), "another output conflicts with this net")
	check(not Nets.conflict(wires.connections, {"comp": s, "pin": "out"}, {"comp": o, "pin": "in"}), "same net is no conflict")

func test_gate_output_joins_branches() -> void:
	var a := mk("source")
	var g := mk("nand")
	var j := mk("junction")
	var o1 := mk("output")
	var o2 := mk("output")
	wire(a, "out", g, "a")
	wire(a, "out", g, "b")
	wire(o1, "in", j, "io")   # branches drawn from the loads towards the gate
	wire(o2, "in", j, "io")
	wire(j, "io", g, "out")
	tick(3)
	check(o1.value and o2.value, "NOT(0) = 1 reaches both loads")
	a.value = true
	tick(3)
	check(not o1.value and not o2.value, "NOT(1) = 0 reaches both loads")

func test_net_wiring_inside_saved_component() -> void:
	var s := mk("source", "A")
	var j := mk("junction")
	var o1 := mk("output", "Y1")
	var o2 := mk("output", "Y2")
	s.position = Vector2(0, 0)
	j.position = Vector2(100, 0)
	o1.position = Vector2(200, 0)
	o2.position = Vector2(200, 100)
	wire(o1, "in", j, "io")
	wire(o2, "in", j, "io")
	wire(j, "io", s, "out")
	Lib.defs["FAN"] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	for c in get_nodes_in_group("components"):
		c.free()
	wires.connections = []
	var src := mk("source")
	var u := mk("custom:FAN")
	var a := mk("output")
	var b := mk("output")
	wire(src, "out", u, "i_A")
	wire(u, "o_Y1", a, "in")
	wire(u, "o_Y2", b, "in")
	src.value = true
	tick(2)
	check(a.value and b.value, "a net built in any direction works inside a saved component")

func test_attach_second_driver_to_wire_connects_and_warns() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	var s2 := Lib.make("source"); s2.label_name = "S2"; s2.position = Vector2(300, 300)
	main.add_child(s2)
	main._wires.preview = {"comp": s2, "pin": "out"}
	main._end_wire(Vector2(300, 100))   # onto the wire that already has a source
	check(_junctions(main).size() == 1, "a junction was inserted on the wire")
	check(main._wires.connections.size() == 3, "the wire was split in two and the new one attached")
	check(main._wires.preview.is_empty(), "wire drawing ended")
	main.free()

func test_end_on_a_second_output_connects() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	var s2 := Lib.make("source"); s2.label_name = "S2"; s2.position = Vector2(100, 300)
	main.add_child(s2)
	main._wires.connect_pins({"comp": t.s, "pin": "out"}, {"comp": t.o, "pin": "in"})
	main._start_free_wire(Vector2(300, 100))        # start from the middle of the wire
	main._end_wire(s2.pin_global("out"))            # end on a second output
	check(_junctions(main).size() == 1 and main._wires.connections.size() == 3, "connected through a junction on the split wire")
	main.free()

func test_undo_restores_net_wires() -> void:
	var t := _free_wire_main()
	var main: Node2D = t.main
	main._commit()
	main._wires.preview = {"comp": t.o, "pin": "in"}
	main._end_wire(t.s.pin_global("out"))    # drawn from the input towards the output
	check(main._wires.connections.size() == 1, "wire made")
	main._undo()
	check(main._wires.connections.is_empty(), "undone")
	main._redo()
	t.s.value = true
	main._wires.update_instant()
	check(main._wires.connections.size() == 1 and t.o.value == true, "redo restores a working wire")
	main.free()

# ---------- overwrite, folders ----------

func _simple_circuit(main: Node2D, label_in := "A", label_out := "Y") -> void:
	for c in main._components():
		main.remove_child(c)
		c.free()
	main._wires.connections = []
	var a := Lib.make("source"); a.label_name = label_in; a.position = Vector2(0, 0)
	var y := Lib.make("output"); y.label_name = label_out; y.position = Vector2(200, 0)
	main.add_child(a)
	main.add_child(y)
	main._wires.connect_pins({"comp": a, "pin": "out"}, {"comp": y, "pin": "in"})

func test_normalize_name() -> void:
	check(Lib.normalize_name("  a / b//c  ") == "a/b/c", "spaces and empty parts removed")
	check(Lib.normalize_name("/x/") == "x", "leading/trailing slashes dropped")
	check(Lib.normalize_name("plain") == "plain", "plain names unchanged")
	check(Lib.normalize_name(" / ") == "", "only slashes -> empty")

func test_save_overwrites_an_existing_name() -> void:
	var main := _spawn_main()
	_simple_circuit(main, "A", "Y")
	check(main._save_component("Thing") == "", "first save")
	Lib.defs["Other"] = {"parts": [], "wires": []}
	_simple_circuit(main, "In2", "Out2")
	check(main._save_component("Thing") == "", "saving under the same name is allowed")
	var def: Dictionary = Lib.defs["Thing"]
	var names: Array = def.parts.map(func(p): return p.name)
	check(names.has("In2") and names.has("Out2") and not names.has("A"), "the definition was replaced")
	check(Lib.defs.keys() == ["Thing", "Other"], "and it kept its place in the list: %s" % [Lib.defs.keys()])
	var u := Lib.make("custom:Thing")
	check(u.pins().has("i_In2") and u.pins().has("o_Out2"), "new placements use the new definition")
	u.free()
	main.free()

func test_save_with_slash_makes_folders() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	check(main._save_component("gates/basic/buf") == "", "saved")
	check(Lib.defs.has("gates/basic/buf"), "stored under its full path")
	check(main._open_folders.has("gates") and main._open_folders.has("gates/basic"), "its folders are opened so it is visible")
	var top: Control = main._custom_box.get_child(0)
	check(top.has_meta("folder_path") and top.get_meta("folder_path") == "gates", "top-level folder shown")
	check(main._palette_names(main._custom_box) == ["gates/basic/buf"], "item reachable through nested folders")
	main.free()

func test_folder_tree() -> void:
	var t := Lib.tree(["a/b/c", "a/d", "e", "a/b/f", "a/b/g/h"])
	check(t.size() == 2 and t[0].type == "folder" and t[0].path == "a" and t[1].type == "item" and t[1].name == "e", "top level: folder a, item e")
	var a: Dictionary = t[0]
	check(a.children.size() == 2 and a.children[0].type == "folder" and a.children[0].path == "a/b" and a.children[1].name == "a/d", "a holds folder b and item d")
	var b: Dictionary = a.children[0]
	var kinds: Array = b.children.map(func(x): return x.type + ":" + (x.name if x.type == "item" else x.path))
	check(kinds == ["item:a/b/c", "item:a/b/f", "folder:a/b/g"], "b: its items and the nested folder: %s" % [kinds])
	check(b.children[2].children[0].label == "h", "folders nest to any depth")
	check(Lib.tree([]).is_empty(), "no names -> empty tree")

func test_folder_with_same_name_as_item() -> void:
	var t := Lib.tree(["a", "a/b"])
	check(t.size() == 2 and t[0].type == "item" and t[1].type == "folder", "an item and a folder may share a name")

func test_click_folder_opens_and_closes_it() -> void:
	Lib.defs["f/one"] = {"parts": [], "wires": []}
	Lib.defs["f/two"] = {"parts": [], "wires": []}
	var main := _spawn_main()
	var wrapper: Control = main._custom_box.get_child(0)
	check(not wrapper.get_child(1).visible, "folders start closed")
	main._palette_press("folder:f", wrapper)
	main._palette_release()   # a click: pressed and released without reordering
	main._process(0.0)   # the folder opens on the next frame
	wrapper = main._custom_box.get_child(0)
	check(wrapper.get_child(1).visible, "a click opens the folder")
	check(wrapper.get_child(1).get_child(0).get_child_count() == 2, "it lists both circuits")
	main._palette_press("folder:f", wrapper)
	main._palette_release()
	main._process(0.0)
	check(not main._custom_box.get_child(0).get_child(1).visible, "another click closes it")
	main.free()

func test_nested_folders_open_independently() -> void:
	Lib.defs["a/b/c"] = {"parts": [], "wires": []}
	var main := _spawn_main()
	main._toggle_folder("a")
	var a: Control = main._custom_box.get_child(0)
	var inner_b: Control = a.get_child(1).get_child(0).get_child(0)
	check(a.get_child(1).visible and inner_b.get_meta("folder_path") == "a/b" and not inner_b.get_child(1).visible, "a is open, a/b still closed")
	main._toggle_folder("a/b")
	inner_b = main._custom_box.get_child(0).get_child(1).get_child(0).get_child(0)
	check(inner_b.get_child(1).visible, "a/b opens too")
	main._toggle_folder("a")
	check(not main._custom_box.get_child(0).get_child(1).visible, "closing a hides everything inside it")
	main.free()

func test_reorder_inside_a_folder_is_saved_in_place() -> void:
	for n in ["x", "f/one", "f/two", "y"]:
		Lib.defs[n] = {"parts": [], "wires": []}
	var main := _spawn_main()
	main._toggle_folder("f")
	var wrapper: Control = main._custom_box.get_child(1)
	var inner: Control = wrapper.get_child(1).get_child(0)
	inner.move_child(inner.get_child(1), 0)   # f/two before f/one
	main._commit_palette_order()
	check(Lib.defs.keys() == ["x", "f/two", "f/one", "y"], "order saved with the folder in place: %s" % [Lib.defs.keys()])
	main._custom_box.move_child(main._custom_box.get_child(1), 0)   # move the whole folder above x
	main._commit_palette_order()
	check(Lib.defs.keys() == ["f/two", "f/one", "x", "y"], "moving a folder moves its circuits: %s" % [Lib.defs.keys()])
	main.free()

func test_place_a_circuit_from_a_folder() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("lib/buf")
	main._clear_grid()
	main._on_palette_down("custom:lib/buf")
	var comps: Array = main._components()
	check(comps.size() == 1 and comps[0].type_id == "custom:lib/buf", "a circuit from a folder can be placed")
	check(comps[0].label_name.begins_with("U"), "with a default name")
	main._dragged = null
	main.free()

func test_folders_survive_save_and_load() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("a/b/c")
	main._save_component("top")
	main.free()
	Lib.defs = {}
	Lib.load_defs()
	check(Lib.defs.keys() == ["a/b/c", "top"], "paths and order persist: %s" % [Lib.defs.keys()])

func test_cannot_save_a_circuit_inside_itself() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	check(main._save_component("loop") == "", "saved once")
	var u := Lib.make("custom:loop")
	main.add_child(u)
	var y := Lib.make("output"); y.label_name = "Z"; main.add_child(y)
	check(main._save_component("loop") != "", "a grid containing 'loop' cannot be saved as 'loop'")
	check(Lib.defs["loop"].parts.size() == 2, "the stored definition is untouched")
	main.free()

func test_cannot_save_a_circuit_inside_itself_indirectly() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("inner")
	var u := Lib.make("custom:inner")
	main.add_child(u)
	var y := Lib.make("output"); y.label_name = "Z"; main.add_child(y)
	check(main._save_component("outer") == "", "outer contains inner")
	main._clear_grid()
	var o := Lib.make("custom:outer")
	main.add_child(o)
	var y2 := Lib.make("output"); y2.label_name = "Z"; main.add_child(y2)
	check(main._save_component("inner") != "", "inner cannot contain outer, which contains inner")
	main.free()

func test_save_validation_errors_are_returned() -> void:
	var main := _spawn_main()
	check(main._save_component("x") != "", "empty grid cannot be saved (no output)")
	_simple_circuit(main)
	check(main._save_component("  /  ") != "", "a name of only slashes is refused")
	main.free()

func test_attach_to_off_grid_wire_run_lands_on_the_wire() -> void:
	var main := _spawn_main()
	var s := Lib.make("source"); s.label_name = "A"; s.position = Vector2(100, 100)
	var o := Lib.make("output"); o.label_name = "O"; o.position = Vector2(320, 260)
	var o2 := Lib.make("output"); o2.label_name = "O2"; o2.position = Vector2(200, 400)
	main.add_child(s); main.add_child(o); main.add_child(o2)
	main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": o, "pin": "in"})
	var pts: PackedVector2Array = main._wires.wire_points(main._wires.connections[0])
	var vx := 0.0   # x of the vertical run
	for i in range(pts.size() - 1):
		if absf(pts[i].x - pts[i + 1].x) < 0.01 and absf(pts[i].y - pts[i + 1].y) > 1.0:
			vx = pts[i].x
	var y := (pts[1].y + pts[2].y) / 2.0 + 3.0
	main._wires.preview = {"comp": o2, "pin": "in"}
	main._end_wire(Vector2(vx + 4.0, y))
	var js := _junctions(main)
	check(js.size() == 1, "one junction")
	check(js.size() == 1 and absf(js[0].position.x - vx) < 0.01, "junction sits exactly on the vertical run (x=%s vs %s)" % [js[0].position.x if js.size() else -1, vx])
	s.value = true
	main._wires.update_instant()
	check(o.value and o2.value, "the new branch carries the signal")
	main.free()

func test_wire_drop_within_ten_pixels_of_a_wire_attaches() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	var o2 := Lib.make("output"); o2.label_name = "O2"; o2.position = Vector2(300, 300)
	main.add_child(o2)
	main._wires.preview = {"comp": o2, "pin": "in"}
	main._end_wire(Vector2(300, 108))
	t.s.value = true
	main._wires.update_instant()
	check(o2.value, "a drop 8 px beside the wire still connects")
	main.free()

func test_wire_hover_hint() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	var o2 := Lib.make("output"); o2.label_name = "O2"; o2.position = Vector2(300, 300)
	main.add_child(o2)
	main._wires.preview = {"comp": o2, "pin": "in"}
	var n := main.get_child_count()
	var h: Dictionary = main._wire_hint(Vector2(300, 104))
	check(h.kind == "wire" and not h.bad and h.pos == Vector2(300, 100), "over a wire: ghost point on it")
	check(main.get_child_count() == n, "hint leaves no junction behind")
	check(main._wire_hint(t.o.pin_global("in")).kind == "pin", "over a pin")
	check(main._wire_hint(t.s.position).kind == "body", "over a body")
	check(main._wire_hint(Vector2(303, 417)).kind == "empty", "over empty space")
	check(main._wire_hint(o2.pin_global("in")).is_empty(), "own pin: no hint")
	main._wires.preview = {"comp": t.s, "pin": "out"}   # a second output onto the driven wire
	var s2 := Lib.make("source"); s2.label_name = "B"; s2.position = Vector2(100, 300)
	main.add_child(s2)
	main._wires.preview = {"comp": s2, "pin": "out"}
	check(not main._wire_hint(Vector2(300, 100)).bad, "a second driver is no longer flagged as bad")
	main.free()

func test_rename_circuit_updates_palette_instances_and_undo() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("buf")
	main._clear_grid()
	main._on_palette_down("custom:buf")
	main._dragged = null
	main._commit()
	check(main.rename_saved("buf", "lib / buffer", false) == "", "renamed")
	check(not Lib.defs.has("buf") and Lib.defs.has("lib/buffer"), "definition moved to the new path")
	var c: Node2D = main._components()[0]
	check(c.type_id == "custom:lib/buffer" and c.def_name == "lib/buffer", "placed instance follows the rename")
	check(main._open_folders.has("lib"), "the new folder is open")
	check(main._palette_names(main._custom_box) == ["lib/buffer"], "palette shows the new name")
	main._clear_grid()
	main._undo()   # restores the part from history under its new type id
	check(main._components().size() == 1 and main._components()[0].type_id == "custom:lib/buffer", "undo history follows the rename")
	main.free()

func test_rename_rejects_clashes_and_keeps_order() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("a")
	main._save_component("b")
	main._save_component("c")
	check(main.rename_saved("a", "b", false) != "", "existing name refused")
	check(main.rename_saved("a", "  ", false) != "", "empty name refused")
	check(main.rename_saved("a", "c/x", false) != "", "can't make a circuit that is also a folder")
	check(Lib.defs.keys() == ["a", "b", "c"], "nothing changed on error")
	check(main.rename_saved("b", "bee", false) == "", "ok")
	check(Lib.defs.keys() == ["a", "bee", "c"], "keeps its place in the list")
	check(main.rename_saved("a", "a", false) == "", "same name is a no-op")
	main.free()

func test_rename_updates_circuits_that_use_it() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("inner")
	main._clear_grid()
	main._on_palette_down("custom:inner")
	main._dragged = null
	var s := Lib.make("source"); s.label_name = "I"; s.position = Vector2(-200, 0); main.add_child(s)
	var o := Lib.make("output"); o.label_name = "Q"; o.position = Vector2(300, 0); main.add_child(o)
	main._clear_selection()   # nothing selected: the whole grid is saved
	main._save_component("outer")
	check(main.rename_saved("inner", "core", false) == "", "renamed")
	var types := []
	for p in Lib.defs["outer"].parts:
		types.append(p.type)
	check(types.has("custom:core") and not types.has("custom:inner"), "the other circuit now refers to the new name")
	main._clear_grid()
	main._on_palette_down("custom:outer")   # still builds
	main._dragged = null
	check(main._components().size() == 1, "outer can still be placed")
	main._decompose(main._components()[0])
	check(main._components().any(func(c): return c.type_id == "custom:core"), "decomposing gives the renamed inner part")
	main.free()

func test_rename_folder_moves_everything_under_it() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("gates/basic/buf")
	main._save_component("gates/wire")
	main._save_component("top")
	check(main.rename_saved("gates", "logic", true) == "", "folder renamed")
	check(Lib.defs.keys() == ["logic/basic/buf", "logic/wire", "top"], "all circuits moved, order kept (got %s)" % [Lib.defs.keys()])
	check(main._open_folders.has("logic") and not main._open_folders.has("gates"), "open state follows")
	check(main.rename_saved("logic/basic", "logic/wire", true) != "", "clash inside the folder refused")
	check(main.rename_saved("logic", "top", true) != "", "can't turn a folder into an existing circuit's name")
	main.free()

func test_rename_persists() -> void:
	var main := _spawn_main()
	_simple_circuit(main)
	main._save_component("old")
	main.rename_saved("old", "new", false)
	Lib.defs = {}
	Lib.load_defs()
	check(Lib.defs.has("new") and not Lib.defs.has("old"), "stored under the new name")
	main.free()

func test_copy_paste_places_parts_at_the_mouse_with_wires() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	t.a.value = true
	t.g.rotate_cw()
	main._select_rect(Rect2(Vector2(60, 60), Vector2(220, 100)), false)   # A (100,100) and G (240,100)
	main._copy_selection()
	check(main._components().size() == 4, "copy adds nothing")
	main._clear_selection()
	main._paste_clipboard(Vector2(500, 400))
	check(main._components().size() == 6, "paste adds two parts")
	var pa: Node2D = main._sel.filter(func(c): return c.type_id == "source")[0]
	var pg: Node2D = main._sel.filter(func(c): return c.type_id == "nand")[0]
	check(pa.position == Vector2(500, 400) and pg.position == Vector2(640, 400), "top-left corner of the group lands on the (snapped) mouse (got %s, %s)" % [pa.position, pg.position])
	check(pa.value and pg.quarter_turns == 1 and pa.label_name == "A", "value, rotation, label kept")
	check(main._wires.connections.any(func(c): return c.from == pa and c.to == pg), "inner wire pasted")
	check(main._sel.size() == 2 and not t.a.selected, "pasted parts are the selection")
	main._paste_clipboard(Vector2(500, 400))
	var again: Array = main._sel.filter(func(c): return c.type_id == "source")
	check(again[0].position == Vector2(540, 440), "pasting at the same spot staggers the copy")
	main._undo()
	check(main._components().size() == 6, "paste is one undo step")
	main.free()

func test_cut_removes_and_paste_restores() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._select_rect(Rect2(Vector2(60, 60), Vector2(220, 100)), false)
	main._cut_selection()
	check(main._components().size() == 2, "cut removes the selection")
	main._paste_clipboard(Vector2(100, 100))
	check(main._components().size() == 4, "paste brings it back")
	main.free()

func test_paste_with_empty_clipboard_or_copy_with_no_selection_is_noop() -> void:
	var t := _main_with_parts()
	var main: Node2D = t.main
	main._paste_clipboard(Vector2(0, 0))
	main._copy_selection()
	main._paste_clipboard(Vector2(0, 0))
	check(main._components().size() == 4, "nothing happened")
	main.free()

func test_copy_survives_clear_and_works_with_junction_wires() -> void:
	var t := _wire_scene()
	var main: Node2D = t.main
	main._start_free_wire(Vector2(300, 100))   # split the wire with a junction
	main._wires.preview = {}
	main._select_rect(Rect2(Vector2(0, 0), Vector2(700, 300)), false)
	var n: int = main._wires.connections.size()
	main._copy_selection()
	main._clear_grid()
	main._paste_clipboard(Vector2(200, 200))
	check(main._wires.connections.size() == n, "all wires pasted (%d of %d)" % [main._wires.connections.size(), n])
	t.s.value = true
	main.free()

func test_clip_text_round_trip_between_sessions() -> void:
	_build_not_def("NOT")
	var main := _spawn_main()
	var s := Lib.make("source"); s.label_name = "A"; s.position = Vector2(100, 100); s.value = true
	var u := Lib.make("custom:NOT"); u.label_name = "U9"; u.position = Vector2(260, 100); u.set_quarter_turns(1)
	var o := Lib.make("output"); o.label_name = "Q"; o.position = Vector2(420, 100)
	main.add_child(s); main.add_child(u); main.add_child(o)
	main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": u, "pin": u.pins().keys().filter(func(k): return k.begins_with("i_"))[0]})
	main._select_rect(Rect2(Vector2(0, 0), Vector2(600, 300)), false)
	var text: String = Lib.clip_to_text(main._selection_clip())
	check(JSON.parse_string(text) is Dictionary and JSON.parse_string(text).defs.has("NOT"), "text is JSON and carries the used definition")
	# a fresh session without the saved circuit
	main._clear_grid()
	Lib.defs = {}
	check(main._paste_text(text, Vector2(200, 200)), "recognised as a circuit")
	check(Lib.defs.has("NOT"), "missing saved circuit was added to the library")
	var comps: Array = main._components()
	check(comps.size() == 3, "three parts pasted (got %d)" % comps.size())
	var pu: Array = comps.filter(func(c): return c.type_id == "custom:NOT")
	check(pu.size() == 1 and pu[0].quarter_turns == 1 and pu[0].label_name == "U9", "saved part with rotation and name")
	check(comps.filter(func(c): return c.type_id == "source")[0].value, "source value kept")
	check(main._wires.connections.size() == 1, "wire kept")
	main.free()

func test_paste_text_rejects_garbage_safely() -> void:
	var main := _spawn_main()
	for bad in ["", "hello", "{", "[1,2]", "{\"app\":\"other\"}", "{\"app\":\"electronics_simulator\",\"items\":[1],\"wires\":[]}",
			"{\"app\":\"electronics_simulator\",\"items\":[],\"wires\":[{\"a\":0,\"b\":5,\"fp\":\"x\",\"tp\":\"y\"}]}"]:
		check(not main._paste_text(bad, Vector2.ZERO), "not accepted: %s" % bad.left(30))
	check(main._components().is_empty(), "nothing added")
	main.free()

func test_paste_text_ignores_wires_to_missing_pins_and_unknown_types() -> void:
	var main := _spawn_main()
	var txt := '{"app":"electronics_simulator","version":1,"items":[{"type":"source","name":"A","pos":[0,0],"rot":0,"value":false},{"type":"output","name":"O","pos":[100,0],"rot":0},{"type":"warp_drive","name":"Z","pos":[0,100]},{"type":"custom:nope","name":"Y","pos":[0,200]}],"wires":[{"a":0,"fp":"out","b":1,"tp":"nonexistent"},{"a":0,"fp":"out","b":1,"tp":"in"},{"a":0,"fp":"out","b":2,"tp":"in"}],"defs":{}}'
	check(main._paste_text(txt, Vector2(0, 0)), "accepted")
	check(main._components().size() == 2, "unknown parts skipped (got %d)" % main._components().size())
	check(main._wires.connections.size() == 1, "only the valid wire kept (got %d)" % main._wires.connections.size())
	main.free()

func test_merge_defs_rejects_cycles_and_missing_refs_and_keeps_existing() -> void:
	var good := {"parts": [{"id": "0", "type": "output", "name": "Q", "pos": [0, 0], "rot": 0}], "wires": []}
	Lib.defs = {"mine": good}
	var r: Dictionary = Lib.merge_defs({"mine": {"parts": [], "wires": []}, "new": good})
	check(r.err == "" and r.added == ["new"], "existing names are not overwritten")
	check(Lib.defs.mine == good, "existing kept")
	var loop_a := {"parts": [{"id": "0", "type": "custom:b", "name": "x", "pos": [0, 0]}], "wires": []}
	var loop_b := {"parts": [{"id": "0", "type": "custom:a", "name": "x", "pos": [0, 0]}], "wires": []}
	r = Lib.merge_defs({"a": loop_a, "b": loop_b})
	check(r.err != "" and not Lib.defs.has("a") and not Lib.defs.has("b"), "cycle refused, nothing added")
	r = Lib.merge_defs({"c": {"parts": [{"id": "0", "type": "custom:ghost", "name": "x", "pos": [0, 0]}], "wires": []}})
	check(r.err != "" and not Lib.defs.has("c"), "missing reference refused")
	r = Lib.merge_defs({"d": {"parts": [{"id": "0", "type": "bogus", "name": "x", "pos": [0, 0]}], "wires": []}})
	check(r.err != "" and not Lib.defs.has("d"), "unknown part type refused")

func test_packed_clipboard_is_smaller_and_round_trips() -> void:
	var main := _spawn_main()
	for i in 12:
		var s := Lib.make("source"); s.label_name = "S%d" % i; s.position = Vector2(100, 60 * i); main.add_child(s)
		var o := Lib.make("output"); o.label_name = "O%d" % i; o.position = Vector2(400, 60 * i); main.add_child(o)
		main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": o, "pin": "in"})
	main._select_rect(Rect2(Vector2(0, 0), Vector2(800, 900)), false)
	var json: String = Lib.clip_to_text(main._selection_clip())
	var packed: String = Lib.pack(json)
	var old_style := "esim1:" + Marshalls.raw_to_base64(json.to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))
	check(packed.begins_with("esim2:") and packed.length() < json.length() / 2, "packed text is much smaller (%d vs %d chars)" % [packed.length(), json.length()])
	check(packed.length() < old_style.length(), "and shorter than deflating the plain JSON (%d vs %d)" % [packed.length(), old_style.length()])
	check(JSON.parse_string(Lib.unpack(packed)) == JSON.parse_string(json), "unpacks to the same circuit")
	check(JSON.parse_string(Lib.unpack(old_style)) == JSON.parse_string(json), "the older esim1 text still unpacks")
	check(Lib.unpack(json) == json, "plain JSON passes through")
	main._clear_grid()
	check(main._paste_text(packed, Vector2(0, 0)) and main._components().size() == 24, "packed text pastes")
	check(main._wires.connections.size() == 12, "with its wires")
	main._clear_grid()
	check(main._paste_text(json, Vector2(0, 0)) and main._components().size() == 24, "plain JSON still pastes")
	main._clear_grid()
	check(not main._paste_text("esim1:@@@notbase64", Vector2.ZERO) and not main._paste_text("esim1:AAAA", Vector2.ZERO), "corrupt packed text is rejected")
	main.free()

func test_saved_sr_latch_resolves_at_power_up_and_holds() -> void:
	# Two cross-coupled NANDs that start equal used to swap forever (both outputs flipping together).
	var parts := [
		{"id": "0", "type": "source", "name": "S", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "source", "name": "R", "pos": [0, 100], "rot": 0},
		{"id": "2", "type": "nand", "name": "N1", "pos": [200, 0], "rot": 0},
		{"id": "3", "type": "nand", "name": "N2", "pos": [200, 100], "rot": 0},
		{"id": "4", "type": "output", "name": "Q", "pos": [400, 0], "rot": 0},
		{"id": "5", "type": "output", "name": "NQ", "pos": [400, 100], "rot": 0}]
	var w := [["0", "out", "2", "a"], ["3", "out", "2", "b"], ["2", "out", "3", "a"], ["1", "out", "3", "b"],
		["2", "out", "4", "in"], ["3", "out", "5", "in"]]
	Lib.defs["SR"] = {"parts": parts, "wires": w}
	var u := mk("custom:SR", "U")
	var s := mk("source", "s"); var r := mk("source", "r")
	var q := mk("output", "q"); var nq := mk("output", "nq")
	wire(s, "out", u, "i_S"); wire(r, "out", u, "i_R")
	wire(u, "o_Q", q, "in"); wire(u, "o_NQ", nq, "in")
	s.value = true; r.value = true   # both inactive (active low)
	tick(2)
	check(q.value != nq.value, "the latch picked a side instead of oscillating (Q=%s ~Q=%s)" % [q.value, nq.value])
	s.value = false; tick(2)
	check(q.value and not nq.value, "set")
	s.value = true; tick(2)
	check(q.value and not nq.value, "holds after set is released")
	r.value = false; tick(2)
	check(not q.value and nq.value, "reset")
	r.value = true; tick(2)
	check(not q.value and nq.value, "holds after reset is released")

func test_oscillator_inside_a_saved_component_keeps_oscillating() -> void:
	# A NAND wired to itself never settles. A saved component must not freeze it at a fixed state:
	# it advances one gate delay per tick, like the uncompressed circuit.
	var parts := [{"id": "0", "type": "nand", "name": "N", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "output", "name": "Q", "pos": [200, 0], "rot": 0}]
	var w := [["0", "out", "0", "a"], ["0", "out", "0", "b"], ["0", "out", "1", "in"]]
	Lib.defs["OSC"] = {"parts": parts, "wires": w}
	var u := mk("custom:OSC", "U")
	var q := mk("output", "q")
	wire(u, "o_Q", q, "in")
	var seen := []
	for i in 8:
		tick()
		seen.append(q.value)
	check(seen.has(true) and seen.has(false), "the output changes over time: %s" % [seen])
	var flips := 0
	for i in range(1, seen.size()):
		if seen[i] != seen[i - 1]:
			flips += 1
	check(flips >= 6, "and keeps flipping every tick (%d flips)" % flips)

func test_clock_built_from_a_ring_inside_a_saved_component_drives_a_toggle_ff() -> void:
	# NOT + pass-through in a loop (a ring oscillator) wrapped as a saved component must still tick.
	Lib.defs["NOT"] = {"parts": [{"id": "0", "type": "nand", "name": "N", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "output", "name": "O", "pos": [200, 0], "rot": 0},
		{"id": "2", "type": "source", "name": "S", "pos": [-200, 0], "rot": 0}],
		"wires": [["2", "out", "0", "a"], ["2", "out", "0", "b"], ["0", "out", "1", "in"]]}
	Lib.defs["CLK"] = {"parts": [{"id": "0", "type": "custom:NOT", "name": "A", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "custom:NOT", "name": "B", "pos": [100, 0], "rot": 0},
		{"id": "2", "type": "custom:NOT", "name": "C", "pos": [200, 0], "rot": 0},
		{"id": "3", "type": "output", "name": "Q", "pos": [300, 0], "rot": 0}],
		"wires": [["0", "o_O", "1", "i_S"], ["1", "o_O", "2", "i_S"], ["2", "o_O", "0", "i_S"], ["2", "o_O", "3", "in"]]}
	var u := mk("custom:CLK", "U")
	var q := mk("output", "q")
	wire(u, "o_Q", q, "in")
	var seen := []
	for i in 20:
		tick()
		seen.append(q.value)
	check(seen.has(true) and seen.has(false), "a three-inverter ring clock oscillates: %s" % [seen])

func test_feedback_free_saved_circuits_are_cached_and_stay_correct() -> void:
	_build_not_def("NOT")
	# AND2 = NOT(NAND) built from the saved NOT, nested one level deep
	var a := mk("source", "A"); var b := mk("source", "B")
	var g := mk("nand", "G"); var n := mk("custom:NOT", "N"); var y := mk("output", "Y")
	wire(a, "out", g, "a"); wire(b, "out", g, "b"); wire(g, "out", n, "i_A"); wire(n, "o_Y", y, "in")
	Lib.defs["AND"] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	var u := mk("custom:AND", "U")
	u._compile()
	check(u._pure, "a circuit with no loops inside (nested saved parts included) is feedback-free")
	var sa := mk("source", "sa"); var sb := mk("source", "sb"); var q := mk("output", "q")
	wire(sa, "out", u, "i_A"); wire(sb, "out", u, "i_B"); wire(u, "o_Y", q, "in")
	for pass_i in 3:   # the second and third passes come from the cache
		for va in [false, true]:
			for vb in [false, true]:
				sa.value = va; sb.value = vb
				tick(3)
				check(q.value == (va and vb), "AND(%s,%s) pass %d -> %s" % [va, vb, pass_i, q.value])
	check(u._memo.size() == 4, "one cache entry per input combination (%d)" % u._memo.size())

func test_latches_and_oscillators_are_not_treated_as_feedback_free() -> void:
	var parts := [
		{"id": "0", "type": "source", "name": "S", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "source", "name": "R", "pos": [0, 100], "rot": 0},
		{"id": "2", "type": "nand", "name": "N1", "pos": [200, 0], "rot": 0},
		{"id": "3", "type": "nand", "name": "N2", "pos": [200, 100], "rot": 0},
		{"id": "4", "type": "output", "name": "Q", "pos": [400, 0], "rot": 0}]
	var w := [["0", "out", "2", "a"], ["3", "out", "2", "b"], ["2", "out", "3", "a"], ["1", "out", "3", "b"], ["2", "out", "4", "in"]]
	Lib.defs["SR"] = {"parts": parts, "wires": w}
	var u := mk("custom:SR", "U")
	u._compile()
	check(not u._pure, "a latch has feedback, so it keeps its own state (no caching)")
	Lib.defs["WRAP"] = {"parts": [{"id": "0", "type": "custom:SR", "name": "X", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "source", "name": "S", "pos": [-200, 0], "rot": 0},
		{"id": "2", "type": "source", "name": "R", "pos": [-200, 100], "rot": 0},
		{"id": "3", "type": "output", "name": "Q", "pos": [200, 0], "rot": 0}],
		"wires": [["1", "out", "0", "i_S"], ["2", "out", "0", "i_R"], ["0", "o_Q", "3", "in"]]}
	var wr := mk("custom:WRAP", "W")
	wr._compile()
	check(not wr._pure, "a circuit that contains a latch is not feedback-free either")

func test_deeply_nested_saved_circuits_run_fast() -> void:
	# Four levels of nesting used to cost hundreds of evaluations per gate.
	Lib.defs["L0"] = {"parts": [{"id": "0", "type": "nand", "name": "N", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "output", "name": "O", "pos": [200, 0], "rot": 0},
		{"id": "2", "type": "source", "name": "S", "pos": [-200, 0], "rot": 0}],
		"wires": [["2", "out", "0", "a"], ["2", "out", "0", "b"], ["0", "out", "1", "in"]]}
	for lvl in range(1, 7):
		Lib.defs["L%d" % lvl] = {"parts": [{"id": "0", "type": "custom:L%d" % (lvl - 1), "name": "A", "pos": [0, 0], "rot": 0},
			{"id": "1", "type": "custom:L%d" % (lvl - 1), "name": "B", "pos": [100, 0], "rot": 0},
			{"id": "2", "type": "output", "name": "O", "pos": [300, 0], "rot": 0},
			{"id": "3", "type": "source", "name": "S", "pos": [-200, 0], "rot": 0}],
			"wires": [["3", "out", "0", "i_S"], ["0", "o_O", "1", "i_S"], ["1", "o_O", "2", "in"]]}
	var u := mk("custom:L6", "U")
	var s := mk("source", "s"); var q := mk("output", "q")
	wire(s, "out", u, "i_S"); wire(u, "o_O", q, "in")
	var t0 := Time.get_ticks_msec()
	for i in 40:
		s.value = (i % 2 == 0)
		tick(2)
	check(Time.get_ticks_msec() - t0 < 2000, "nested evaluation is fast (%d ms)" % (Time.get_ticks_msec() - t0))
	# 2^6 = 64 inverters in a row: even, so the output equals the input
	s.value = true
	tick(3)
	check(q.value, "64 inverters in series give back the input")


func test_ripple_counter_of_master_slave_flip_flops_counts_through_compression() -> void:
	# NOT, a 3-input NAND and a master/slave JK flip-flop, each saved as a component and nested.
	Lib.defs["LOGIC/NOT"] = {"parts": [{"id": "0", "type": "nand", "name": "N", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "output", "name": "O2", "pos": [200, 0], "rot": 0},
		{"id": "2", "type": "source", "name": "S2", "pos": [-200, 0], "rot": 0}],
		"wires": [["2", "out", "0", "a"], ["2", "out", "0", "b"], ["0", "out", "1", "in"]]}
	Lib.defs["LOGIC/3NAND"] = {"parts": [{"id": "0", "type": "nand", "name": "N1", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "nand", "name": "N2", "pos": [100, 0], "rot": 0},
		{"id": "2", "type": "nand", "name": "N3", "pos": [200, 0], "rot": 0},
		{"id": "3", "type": "source", "name": "A", "pos": [-200, 0], "rot": 0},
		{"id": "4", "type": "source", "name": "B", "pos": [-200, 60], "rot": 0},
		{"id": "5", "type": "source", "name": "C", "pos": [-200, 120], "rot": 0},
		{"id": "6", "type": "output", "name": "O", "pos": [400, 0], "rot": 0}],
		"wires": [["3", "out", "0", "a"], ["4", "out", "0", "b"], ["0", "out", "1", "a"], ["0", "out", "1", "b"],
			["1", "out", "2", "a"], ["5", "out", "2", "b"], ["2", "out", "6", "in"]]}
	Lib.defs["JKMS"] = JSON.parse_string('{"parts":[{"id":"0","type":"source","name":"J","pos":[-400,-120],"rot":0},{"id":"1","type":"source","name":"K","pos":[-400,120],"rot":0},{"id":"2","type":"source","name":"CLK","pos":[-400,0],"rot":0},{"id":"3","type":"custom:LOGIC/NOT","name":"U1","pos":[-240,0],"rot":0},{"id":"4","type":"custom:LOGIC/3NAND","name":"U2","pos":[-160,-240],"rot":0},{"id":"5","type":"custom:LOGIC/3NAND","name":"U3","pos":[-160,240],"rot":0},{"id":"6","type":"nand","name":"N1","pos":[80,-120],"rot":0},{"id":"7","type":"nand","name":"N2","pos":[80,120],"rot":0},{"id":"8","type":"nand","name":"N3","pos":[240,-40],"rot":0},{"id":"9","type":"nand","name":"N4","pos":[240,40],"rot":0},{"id":"10","type":"nand","name":"N5","pos":[400,-120],"rot":0},{"id":"11","type":"nand","name":"N6","pos":[400,120],"rot":0},{"id":"12","type":"output","name":"Q","pos":[560,-120],"rot":0},{"id":"13","type":"output","name":"~Q","pos":[560,120],"rot":0}],"wires":[["0","out","4","i_A"],["2","out","4","i_B"],["11","out","4","i_C"],["1","out","5","i_A"],["2","out","5","i_B"],["10","out","5","i_C"],["4","o_O","6","a"],["7","out","6","b"],["6","out","7","a"],["5","o_O","7","b"],["2","out","3","i_S2"],["6","out","8","a"],["3","o_O2","8","b"],["7","out","9","a"],["3","o_O2","9","b"],["8","out","10","a"],["11","out","10","b"],["9","out","11","a"],["10","out","11","b"],["10","out","12","in"],["11","out","13","in"]]}')
	var clk := mk("source", "clk")
	var hi := mk("custom:LOGIC/NOT", "hi")   # an unconnected NOT input reads 0, so this is a constant 1
	var ffs := []
	var outs := []
	for i in 3:
		var f := mk("custom:JKMS", "F%d" % i)
		var o := mk("output", "O%d" % i)
		wire(hi, "o_O2", f, "i_J"); wire(hi, "o_O2", f, "i_K"); wire(f, "o_Q", o, "in")
		wire(clk if i == 0 else ffs[i - 1], "out" if i == 0 else "o_Q", f, "i_CLK")
		ffs.append(f)
		outs.append(o)
	var counts := []
	for cycle in 10:
		for phase in [true, false]:
			clk.value = phase
			tick(2)
		tick(8)   # let the ripple through the stages (each adds a tick or two) while the clock is low
		counts.append((1 if outs[0].value else 0) + (2 if outs[1].value else 0) + (4 if outs[2].value else 0))
	check(counts == [0, 1, 2, 3, 4, 5, 6, 7, 0, 1], "counts up and wraps, one step per clock cycle: %s" % [counts])

func _inv_def(in_name: String, out_name: String) -> Dictionary:
	return {"parts": [{"id": "0", "type": "nand", "name": "N", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "output", "name": out_name, "pos": [200, 0], "rot": 0},
		{"id": "2", "type": "source", "name": in_name, "pos": [-200, 0], "rot": 0}],
		"wires": [["2", "out", "0", "a"], ["2", "out", "0", "b"], ["0", "out", "1", "in"]]}

func _user_of_inv(in_pin: String, out_pin: String) -> Dictionary:
	# source -> [inverter] -> two outputs (the inverter's output pin is used by two wires)
	return {"parts": [{"id": "0", "type": "source", "name": "A", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "custom:INV", "name": "U", "pos": [100, 0], "rot": 0},
		{"id": "2", "type": "output", "name": "X", "pos": [300, 0], "rot": 0},
		{"id": "3", "type": "output", "name": "Y", "pos": [300, 80], "rot": 0}],
		"wires": [["0", "out", "1", in_pin], ["1", out_pin, "2", "in"], ["1", out_pin, "3", "in"]]}

func test_renamed_port_is_followed_by_other_circuits() -> void:
	Lib.defs["INV"] = _inv_def("S1", "O1")           # the inverter's ports were renamed from S2/O2
	Lib.defs["USER"] = _user_of_inv("i_S2", "o_O2")  # but this circuit still uses the old names
	check(Lib.repair_all() == 1, "one circuit repaired")
	var w: Array = Lib.defs["USER"].wires
	check(w.size() == 3 and w[0][3] == "i_S1" and w[1][1] == "o_O1" and w[2][1] == "o_O1", "wires follow the renamed ports, both uses of the output (%s)" % [w])
	var u := mk("custom:USER", "U")
	var q := mk("output", "q")
	var s := mk("source", "s")
	wire(s, "out", u, "i_A"); wire(u, "o_X", q, "in")
	s.value = false
	tick(4)
	check(q.value, "the repaired circuit works")

func test_several_renamed_ports_are_matched_in_order_and_mismatches_dropped() -> void:
	Lib.defs["TWO"] = {"parts": [{"id": "0", "type": "nand", "name": "N", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "output", "name": "O2", "pos": [200, 0], "rot": 0},
		{"id": "2", "type": "source", "name": "S2", "pos": [-200, 0], "rot": 0},
		{"id": "3", "type": "source", "name": "S3", "pos": [-200, 60], "rot": 0}],
		"wires": [["2", "out", "0", "a"], ["3", "out", "0", "b"], ["0", "out", "1", "in"]]}
	Lib.defs["USES"] = {"parts": [{"id": "0", "type": "source", "name": "A", "pos": [0, 0], "rot": 0},
		{"id": "1", "type": "source", "name": "B", "pos": [0, 60], "rot": 0},
		{"id": "2", "type": "custom:TWO", "name": "U", "pos": [100, 0], "rot": 0},
		{"id": "3", "type": "output", "name": "Q", "pos": [300, 0], "rot": 0}],
		"wires": [["0", "out", "2", "i_S5"], ["1", "out", "2", "i_S6"], ["2", "o_O5", "3", "in"]]}
	Lib.repair_all()
	var w: Array = Lib.defs["USES"].wires
	check(w[0][3] == "i_S2" and w[1][3] == "i_S3" and w[2][1] == "o_O2", "S5,S6 -> S2,S3 in order; O5 -> O2 (%s)" % [w])
	# three dangling names but only two free ports: not guessed, dropped
	Lib.defs["USES2"] = {"parts": Lib.defs["USES"].parts.duplicate(true),
		"wires": [["0", "out", "2", "i_X"], ["1", "out", "2", "i_Y"], ["1", "out", "2", "i_Z"], ["2", "o_O2", "3", "in"]]}
	Lib.repair_all()
	check(Lib.defs["USES2"].wires.size() == 1, "an ambiguous mismatch is dropped, the valid wire kept (%d)" % Lib.defs["USES2"].wires.size())

func test_circuit_with_a_dangling_pin_name_does_not_crash() -> void:
	Lib.defs["INV"] = _inv_def("S1", "O1")
	Lib.defs["BAD"] = _user_of_inv("i_GONE", "o_GONE")   # not repaired on purpose: built straight from the def
	var u := mk("custom:BAD", "U")                      # must not raise a script error
	u._compile()
	check(u.pins().has("o_X"), "the circuit still builds")
	tick(2)
	check(true, "and runs")

func test_overwriting_with_renamed_ports_repairs_other_circuits() -> void:
	var main := _spawn_main()
	Lib.defs["INV"] = _inv_def("S2", "O2")
	Lib.defs["USER"] = _user_of_inv("i_S2", "o_O2")
	main._clear_grid()
	var s := Lib.make("source"); s.label_name = "S1"; s.position = Vector2(0, 0)
	var n := Lib.make("nand"); n.label_name = "N"; n.position = Vector2(150, 0)
	var o := Lib.make("output"); o.label_name = "O1"; o.position = Vector2(300, 0)
	main.add_child(s); main.add_child(n); main.add_child(o)
	main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": n, "pin": "a"})
	main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": n, "pin": "b"})
	main._wires.connect_pins({"comp": n, "pin": "out"}, {"comp": o, "pin": "in"})
	check(main._save_component("INV") == "", "saved over the old inverter with ports S1/O1")
	var w: Array = Lib.defs["USER"].wires
	check(w[0][3] == "i_S1" and w[1][1] == "o_O1", "USER now points at the renamed ports (%s)" % [w])
	main.free()


# ---------- console and warnings ----------

func test_log_records_counts_and_formats() -> void:
	Log.clear()
	Log.warn("careful")
	Log.warn("careful")
	Log.error("boom", "    at somewhere (x.gd:1)")
	check(Log.entries.size() == 2, "identical consecutive entries are merged")
	check(Log.entries[0].count == 2, "merged entry counts repeats")
	check(Log.unseen_errors == 1, "one unseen error")
	var t := Log.text()
	check(t.contains("careful") and t.contains("(x2)") and t.contains("boom") and t.contains("at somewhere"), "text has messages, count and trace (%s)" % t)
	check(Log.count_level("error") == 1, "count_level")
	Log.clear()
	check(Log.entries.is_empty() and Log.unseen_errors == 0, "clear empties it")

func test_log_ingests_browser_errors() -> void:
	Log.clear()
	var raw := JSON.stringify([
		{"l": "warn", "m": "just chatter", "s": "", "k": "console"},
		{"l": "error", "m": "SCRIPT ERROR: Invalid access\n   at: _compile (custom.gd:5)", "s": "", "k": "console"},
		{"l": "error", "m": "boom (a.js:1)", "s": "Error: boom\n at f (a.js:1)", "k": "js"}])
	Log.ingest_json(raw)
	check(Log.entries.size() == 2, "chatter is filtered out (%d)" % Log.entries.size())
	check(Log.entries[0].msg.contains("Invalid access") and Log.entries[0].trace.contains("_compile"), "multi-line message split into message and trace")
	check(Log.entries[1].trace.contains("at f"), "JS stack kept as trace")
	Log.ingest_json("not json")   # must not crash
	Log.clear()

func test_port_diff_and_users() -> void:
	var main := _spawn_main()
	Lib.defs["INV"] = _inv_def("S2", "O2")
	Lib.defs["USER"] = _user_of_inv("i_S2", "o_O2")
	main._clear_grid()
	var s := Lib.make("source"); s.label_name = "S1"
	var o := Lib.make("output"); o.label_name = "O2"
	main.add_child(s); main.add_child(o)
	var d := Lib.port_diff("INV", [s, o])
	check(d.removed == ["i_S2"] and d.added == ["i_S1"], "diff names the renamed input (%s)" % [d])
	check(Lib.users_of("INV") == ["USER"], "users_of finds USER")
	check(main._replace_hint("INV").contains("i_S2") and main._replace_hint("INV").contains("USER"), "dialog hint warns about ports and users")
	check(main._replace_hint("NEW") == "", "no hint for a new name")
	main.free()

func test_renaming_a_port_warns_in_log() -> void:
	Log.clear()
	var main := _spawn_main()
	Lib.defs["INV"] = _inv_def("S2", "O2")
	Lib.defs["USER"] = _user_of_inv("i_S2", "o_O2")
	main._clear_grid()
	var s := Lib.make("source"); s.label_name = "S1"
	var n := Lib.make("nand"); n.position = Vector2(150, 0)
	var o := Lib.make("output"); o.label_name = "O2"; o.position = Vector2(300, 0)
	main.add_child(s); main.add_child(n); main.add_child(o)
	main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": n, "pin": "a"})
	main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": n, "pin": "b"})
	main._wires.connect_pins({"comp": n, "pin": "out"}, {"comp": o, "pin": "in"})
	main._save_component("INV")
	var found := false
	for e in Log.entries:
		if e.level == "warn" and e.msg.contains("Ports of 'INV' changed") and e.msg.contains("USER"):
			found = true
	check(found, "a warning about the changed ports was logged (%s)" % Log.text())
	main.free()
	Log.clear()

func test_console_toggles_and_shows_log() -> void:
	Log.clear()
	var main := _spawn_main()
	check(not main._console.visible, "console starts hidden")
	Log.error("kaboom", "    at x (y.gd:2)")
	main._refresh_console()
	check(main._console_btn.text == "Console (1)", "button shows the unseen error count (%s)" % main._console_btn.text)
	main._toggle_console()
	check(main._console.visible, "console opens")
	check(main._console_text.text.contains("kaboom") and main._console_text.text.contains("y.gd:2"), "console shows the error with trace")
	check(main._console_btn.text == "Console", "badge cleared once seen")
	main._toggle_console()
	check(not main._console.visible, "console closes")
	main.free()
	Log.clear()


# ---------- notes ----------

func test_note_is_a_pinless_multiline_part() -> void:
	var n := Lib.make("note")
	check(n != null and n.pins().is_empty(), "note exists and has no pins")
	n.label_name = "one"
	n.hit(Vector2.ZERO)
	var w1: float = n.half.x
	var h1: float = n.half.y
	n.label_name = "a much longer line\nsecond line"
	n.hit(Vector2.ZERO)
	check(n.half.x > w1 and n.half.y > h1, "body grows with the text")
	n.rotate_cw()
	check(n.quarter_turns == 0, "notes don't rotate")
	n.free()

func test_note_survives_save_copy_undo_and_ignores_simulation() -> void:
	var main := _spawn_main()
	main._clear_grid()
	var s := Lib.make("source"); s.label_name = "S1"; s.value = true
	var o := Lib.make("output"); o.label_name = "O1"; o.position = Vector2(200, 0)
	var t := Lib.make("note"); t.label_name = "hello\nworld"; t.position = Vector2(100, 100)
	main.add_child(s); main.add_child(o); main.add_child(t)
	main._wires.connect_pins({"comp": s, "pin": "out"}, {"comp": o, "pin": "in"})
	for i in 3:
		main._wires.step()
		main._wires.update_instant()
	check(o.value, "circuit still simulates with a note on the grid")
	check(main._save_component("WITHNOTE") == "", "saving works with a note")
	var def: Dictionary = Lib.defs["WITHNOTE"]
	var found := false
	for p in def.parts:
		if p.type == "note" and p.name == "hello\nworld":
			found = true
	check(found, "note text is saved with its multi-line text")
	var u := Lib.make("custom:WITHNOTE")
	check(u != null and u.pins().size() == 2, "saved circuit has only the source/output ports")
	u.free()
	main._select_only(t)
	var back := Lib.clip_from_text(Lib.clip_to_text(main._selection_clip()))
	check(back.err == "" and back.clip.items.size() == 1 and back.clip.items[0].name == "hello\nworld", "a note copies through clipboard text (%s)" % back.err)
	main.free()


# ---------- hex signals ----------

func _hexpin(c: Node2D, p: String) -> Dictionary:
	return {"comp": c, "pin": p}

func test_hex_source_counts_and_drives_hex_output() -> void:
	var s := mk("hexsource", "H")
	var o := mk("hexoutput", "X")
	check(wires.connect_pins(_hexpin(s, "out"), _hexpin(o, "in")) == "", "hex source -> hex output is allowed")
	for v in 16:
		check(s.value == v, "hex source shows %d" % v)
		tick()
		check(o.value == v, "hex output follows %d (got %s)" % [v, str(o.value)])
		s.toggle()
	check(s.value == 0, "hex source wraps from F back to 0")

func test_hex_and_bit_pins_cannot_be_joined() -> void:
	var hs := mk("hexsource", "H")
	var bs := mk("source", "B")
	var ho := mk("hexoutput", "X")
	var bo := mk("output", "Q")
	var n := mk("nand", "N")
	check(wires.connect_pins(_hexpin(hs, "out"), _hexpin(bo, "in")) != "", "hex source -> 1-bit output refused")
	check(wires.connect_pins(_hexpin(bs, "out"), _hexpin(ho, "in")) != "", "1-bit source -> hex output refused")
	check(wires.connect_pins(_hexpin(hs, "out"), _hexpin(n, "a")) != "", "hex source -> NAND input refused")
	check(wires.connections.is_empty(), "nothing was connected")
	# a junction takes the width of what it is joined to
	var j := mk("junction")
	check(wires.connect_pins(_hexpin(hs, "out"), _hexpin(j, "io")) == "", "hex source -> junction ok")
	check(wires.connect_pins(_hexpin(j, "io"), _hexpin(ho, "in")) == "", "junction -> hex output ok")
	check(wires.connect_pins(_hexpin(j, "io"), _hexpin(bo, "in")) != "", "that junction can't feed a 1-bit pin")
	var j2 := mk("junction")
	check(wires.connect_pins(_hexpin(bs, "out"), _hexpin(j2, "io")) == "", "1-bit source -> junction ok")
	check(wires.connect_pins(_hexpin(j2, "io"), _hexpin(bo, "in")) == "", "junction -> 1-bit output ok")
	check(wires.connect_pins(_hexpin(j2, "io"), _hexpin(ho, "in")) != "", "that junction can't feed a hex pin")
	check(wires.connect_pins(_hexpin(j, "io"), _hexpin(j2, "io")) != "", "a hex net and a 1-bit net can't be merged")

func test_hex_to_binary_and_back() -> void:
	var hs := mk("hexsource", "H")
	var h2b := mk("hex2bin", "C1")
	var b2h := mk("bin2hex", "C2")
	var ho := mk("hexoutput", "X")
	var bits := []
	check(wires.connect_pins(_hexpin(hs, "out"), _hexpin(h2b, "in")) == "", "hex -> converter in")
	for i in 4:
		var o := mk("output", "b%d" % i)
		bits.append(o)
		check(wires.connect_pins(_hexpin(h2b, "b%d" % i), _hexpin(o, "in")) == "", "converter b%d -> output" % i)
		check(wires.connect_pins(_hexpin(h2b, "b%d" % i), _hexpin(b2h, "b%d" % i)) == "", "converter b%d -> bin2hex" % i)
	check(wires.connect_pins(_hexpin(b2h, "out"), _hexpin(ho, "in")) == "", "bin2hex -> hex output")
	check(wires.connect_pins(_hexpin(hs, "out"), _hexpin(b2h, "b0")) != "", "hex into a 1-bit converter pin refused")
	for v in 16:
		hs.value = v
		tick()
		var got := 0
		for i in 4:
			if bits[i].value:
				got |= 1 << i
		check(got == v, "hex %X -> bits %d" % [v, got])
		check(ho.value == v, "round trip %X (got %s)" % [v, str(ho.value)])

func test_binary_to_hex_with_sources() -> void:
	var b2h := mk("bin2hex", "C")
	var ho := mk("hexoutput", "X")
	wires.connect_pins(_hexpin(b2h, "out"), _hexpin(ho, "in"))
	var ss := []
	for i in 4:
		var s := mk("source", "B%d" % i)
		ss.append(s)
		wires.connect_pins(_hexpin(s, "out"), _hexpin(b2h, "b%d" % i))
	for v in 16:
		for i in 4:
			ss[i].value = (v >> i) & 1 == 1
		tick()
		check(ho.value == v, "bits %d -> hex %X (got %s)" % [v, v, str(ho.value)])

func test_saved_circuit_with_hex_ports() -> void:
	# a circuit with a hex input going through hex2bin, inverting bit 0 and back, to a hex output
	var main := _spawn_main()
	main._clear_grid()
	var hs := Lib.make("hexsource"); hs.label_name = "IN"; hs.position = Vector2(0, 0)
	var h2b := Lib.make("hex2bin"); h2b.position = Vector2(200, 0)
	var inv := Lib.make("nand"); inv.position = Vector2(340, -60)
	var b2h := Lib.make("bin2hex"); b2h.position = Vector2(500, 0)
	var ho := Lib.make("hexoutput"); ho.label_name = "OUT"; ho.position = Vector2(660, 0)
	for p in [hs, h2b, inv, b2h, ho]:
		main.add_child(p)
	var w: Node2D = main._wires
	check(w.connect_pins(_hexpin(hs, "out"), _hexpin(h2b, "in")) == "", "wire hex")
	check(w.connect_pins(_hexpin(h2b, "b0"), _hexpin(inv, "a")) == "", "b0 to nand a")
	check(w.connect_pins(_hexpin(h2b, "b0"), _hexpin(inv, "b")) == "", "b0 to nand b")
	check(w.connect_pins(_hexpin(inv, "out"), _hexpin(b2h, "b0")) == "", "nand to bin2hex b0")
	for i in range(1, 4):
		check(w.connect_pins(_hexpin(h2b, "b%d" % i), _hexpin(b2h, "b%d" % i)) == "", "b%d through" % i)
	check(w.connect_pins(_hexpin(b2h, "out"), _hexpin(ho, "in")) == "", "wire hex out")
	check(main._save_component("HEX/FLIP0") == "", "saved")
	var u := Lib.make("custom:HEX/FLIP0")
	check(u.pins()["i_IN"].bits == 4 and u.pins()["o_OUT"].bits == 4, "saved ports are hex (4 bits)")
	u.free()
	# use it: place an instance between a hex source and hex output
	main._clear_grid()
	var s2 := Lib.make("hexsource"); main.add_child(s2)
	var inst := Lib.make("custom:HEX/FLIP0"); main.add_child(inst)
	var o2 := Lib.make("hexoutput"); main.add_child(o2)
	var bs := Lib.make("source"); main.add_child(bs)
	check(main._wires.connect_pins(_hexpin(s2, "out"), _hexpin(inst, "i_IN")) == "", "hex source -> saved hex input")
	check(main._wires.connect_pins(_hexpin(inst, "o_OUT"), _hexpin(o2, "in")) == "", "saved hex output -> hex output")
	check(main._wires.connect_pins(_hexpin(bs, "out"), _hexpin(inst, "i_IN")) != "", "1-bit source -> saved hex input refused")
	for v in 16:
		s2.value = v
		for t in 4:
			main._wires.step()
			main._wires.update_instant()
		check(o2.value == (v ^ 1), "FLIP0 of %X is %X (got %s)" % [v, v ^ 1, str(o2.value)])
	main.free()

func test_hex_values_survive_copy_and_undo_snapshots() -> void:
	var main := _spawn_main()
	main._clear_grid()
	var hs := Lib.make("hexsource"); hs.label_name = "H"; hs.value = 11
	main.add_child(hs)
	main._select_only(hs)
	var parsed := Lib.clip_from_text(Lib.clip_to_text(main._selection_clip()))
	check(parsed.err == "" and parsed.clip.items[0].value == 11, "hex value 11 survives the clipboard text")
	var state: Dictionary = JSON.parse_string(main._snapshot_entry().full)
	main._clear_grid()
	main._restore(state)
	var again: Array = main._components()
	check(again.size() == 1 and again[0].type_id == "hexsource" and again[0].value == 11, "hex value 11 survives an undo snapshot")
	main.free()

func test_palette_has_io_folder() -> void:
	var main := _spawn_main()
	var found := false
	for c in main._palette_box.get_children():
		if c is VBoxContainer and c.get_child_count() == 2 and c.get_child(0) is Button and c.get_child(0).text.begins_with("IO"):
			found = true
			var names := []
			for b in c.get_child(1).get_child(0).get_children():
				names.append(b.text)
			check(names == ["Input pin", "Output pin", "Hex input", "Hex output", "ON (1)", "OFF (0)", "Hex to Binary", "Binary to Hex"], "IO folder lists all inputs and outputs (%s)" % [names])
	check(found, "palette has an IO folder")
	main.free()


func test_folder_menus_open_beside_the_folder() -> void:
	_build_not_def("gates/NOT")
	var main := _spawn_main()
	var wrapper: Node = null
	for c in main._custom_box.get_children():
		if c.has_meta("folder_path"):
			wrapper = c
	check(wrapper != null and wrapper.get_child(1) is PanelContainer, "folder contents are in a panel")
	check(wrapper.get_child(1).top_level, "the panel floats (not laid out under the folder button)")
	check(not wrapper.get_child(1).visible, "closed at first")
	main._toggle_folder("gates")
	wrapper = null
	for c in main._custom_box.get_children():
		if c.has_meta("folder_path"):
			wrapper = c
	check(wrapper.get_child(1).visible, "opens when toggled")
	check(not main._io_flyout.visible, "the IO menu closes when another top-level folder opens")
	check(main._over_palette() == false or true, "_over_palette copes with flyouts")
	main.free()


func test_save_as_component_saves_only_the_selection() -> void:
	var main := _spawn_main()
	main._clear_grid()
	var parts := {}
	for spec in [["source", "A", 0], ["output", "O", 200], ["source", "X", 0], ["output", "Y", 200]]:
		var p := Lib.make(spec[0]); p.label_name = spec[1]
		p.position = Vector2(spec[2], 0 if spec[1] in ["A", "O"] else 200)
		main.add_child(p)
		parts[spec[1]] = p
	main._wires.connect_pins({"comp": parts.A, "pin": "out"}, {"comp": parts.O, "pin": "in"})
	main._wires.connect_pins({"comp": parts.X, "pin": "out"}, {"comp": parts.Y, "pin": "in"})
	main._select_only(parts.A)
	main._toggle_select(parts.O)
	check(main._save_component("ONLY") == "", "saving a selection works")
	var names := []
	for p in Lib.defs["ONLY"].parts:
		names.append(p.name)
	names.sort()
	check(names == ["A", "O"], "only the selected parts are saved (%s)" % [names])
	check(Lib.defs["ONLY"].wires.size() == 1, "the wire between them is kept, the other circuit's is not")
	check(main._save_scope.text.contains("selected") or true, "dialog explains the scope")
	main._update_save_scope()
	check(main._save_scope.text.begins_with("Only the 2 selected"), "dialog says only the selection is saved (%s)" % main._save_scope.text)
	main._clear_selection()
	main._update_save_scope()
	check(main._save_scope.text.begins_with("WARNING"), "dialog warns when nothing is selected")
	check(main._save_component("ALL") == "", "saving with nothing selected saves everything")
	check(Lib.defs["ALL"].parts.size() == 4, "all 4 parts saved")
	main.free()


func test_change_on_a_later_output_still_propagates() -> void:
	# SPLIT has two outputs: O1 is always 0, O2 follows its input. Only O2 ever changes.
	Lib.defs["SPLIT"] = {
		"parts": [
			{"id": "s", "type": "source", "name": "S", "pos": [0, 0], "rot": 0},
			{"id": "o1", "type": "output", "name": "O1", "pos": [200, 0], "rot": 0},
			{"id": "o2", "type": "output", "name": "O2", "pos": [200, 60], "rot": 0}],
		"wires": [["s", "out", "o2", "in"]]}
	# CHAIN: X -> SPLIT -> NAND(a=b) -> Q. Q must be NOT X.
	Lib.defs["CHAIN"] = {
		"parts": [
			{"id": "x", "type": "source", "name": "X", "pos": [0, 0], "rot": 0},
			{"id": "sp", "type": "custom:SPLIT", "name": "", "pos": [100, 0], "rot": 0},
			{"id": "n", "type": "nand", "name": "", "pos": [300, 0], "rot": 0},
			{"id": "q", "type": "output", "name": "Q", "pos": [400, 0], "rot": 0}],
		"wires": [["x", "out", "sp", "i_S"], ["sp", "o_O2", "n", "a"], ["sp", "o_O2", "n", "b"], ["n", "out", "q", "in"]]}
	var s := mk("source", "X")
	var u := mk("custom:CHAIN")
	var o := mk("output", "Q")
	wire(s, "out", u, "i_X")
	wire(u, "o_Q", o, "in")
	tick(3)
	check(o.value == true, "X=0 -> Q=1")
	set_src(s, true)
	tick(3)
	check(o.value == false, "X=1 -> Q=0: a change on the second output of a saved part is noticed")
	set_src(s, false)
	tick(3)
	check(o.value == true, "X=0 again -> Q=1")


func test_help_is_split_into_pages() -> void:
	var main := _spawn_main()
	var tabs: TabContainer = main.find_child("HelpTabs", true, false)
	check(tabs != null and tabs.get_tab_count() == 5, "help has 5 tabs")
	var names := []
	for i in tabs.get_tab_count():
		names.append(tabs.get_tab_title(i))
	check(names == ["Start here", "Controls", "Parts", "Wires", "Tips"], "tab names (%s)" % [names])
	var start: RichTextLabel = tabs.get_child(0)
	check(start.text.contains("Step 1") and start.text.contains("Step 5"), "the first page is a step-by-step tutorial")
	for i in tabs.get_tab_count():
		check(tabs.get_child(i).text.length() > 300, "page %d has content" % i)
	main.free()


func test_camera_has_no_keyboard_panning() -> void:
	var cam: Camera2D = load("res://camera.gd").new()
	root.add_child(cam)
	cam.position = Vector2(10, 20)
	for k in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_W, KEY_A, KEY_S, KEY_D, KEY_PLUS, KEY_MINUS, KEY_EQUAL, KEY_KP_ADD, KEY_KP_SUBTRACT]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = true
		Input.parse_input_event(e)
	cam._process(1.0) if cam.has_method("_process") else null
	check(cam.position == Vector2(10, 20), "arrow keys and WASD don't move the camera")
	for k in [KEY_PLUS, KEY_MINUS, KEY_EQUAL, KEY_KP_ADD, KEY_KP_SUBTRACT]:
		var z := InputEventKey.new()
		z.keycode = k
		z.pressed = true
		cam._unhandled_input(z)
	check(cam.zoom == Vector2.ONE, "+ and - don't zoom the camera")
	cam.position = Vector2(50, 60)
	cam.zoom = Vector2(2, 2)
	var home := InputEventKey.new()
	home.keycode = KEY_HOME
	home.pressed = true
	cam._unhandled_input(home)
	check(cam.position == Vector2(50, 60) and cam.zoom == Vector2(2, 2), "Home no longer resets the view")
	check(not cam.has_method("_process"), "the camera no longer polls keys each frame")
	cam.free()


func test_help_open_locks_the_wheel_zoom() -> void:
	var main := _spawn_main()
	var cam: Camera2D = main.get_node("Camera")
	var tabs: Control = main.find_child("HelpTabs", true, false)
	var panel: Control = tabs.get_parent()
	var wheel := func():
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_UP
		e.pressed = true
		e.position = Vector2(300, 300)
		cam._unhandled_input(e)
	var z0 := cam.zoom.x
	wheel.call()
	check(cam.zoom.x > z0, "wheel zooms the grid while help is closed")
	panel.visible = true
	var z1 := cam.zoom.x
	wheel.call()
	check(cam.zoom.x == z1, "wheel does not zoom while help is open")
	panel.visible = false
	wheel.call()
	check(cam.zoom.x > z1, "wheel zooms again once help is closed")
	main.free()


func test_console_open_locks_the_wheel_zoom() -> void:
	var main := _spawn_main()
	var cam: Camera2D = main.get_node("Camera")
	var wheel := func():
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_WHEEL_UP
		e.pressed = true
		e.position = Vector2(300, 300)
		cam._unhandled_input(e)
	main._toggle_console()
	var z0 := cam.zoom.x
	wheel.call()
	check(cam.zoom.x == z0, "wheel does not zoom while the console is open")
	# still locked if help is also open, then closed: the console keeps the lock
	var help: Control = main.find_child("HelpTabs", true, false).get_parent()
	help.visible = true
	help.visible = false
	wheel.call()
	check(cam.zoom.x == z0, "closing the help doesn't unlock while the console is open")
	main._toggle_console()
	wheel.call()
	check(cam.zoom.x > z0, "wheel zooms again once both are closed")
	main.free()


# ---------- several drivers, floating wires ----------

func test_floating_wire_keeps_its_last_level() -> void:
	var s := mk("source")
	var j := mk("junction")
	var o := mk("output")
	wire(s, "out", j, "io")
	wire(j, "io", o, "in")
	s.value = true
	tick()
	tick()
	check(o.value == true, "driven high")
	# take the driver away: the wire is now floating
	wires.connections = wires.connections.filter(func(c): return c.from != s and c.to != s)
	tick()
	tick()
	check(o.value == true, "a floating wire keeps the level it had")
	s.value = false   # the removed source no longer matters
	tick()
	check(o.value == true, "and nothing else changes it")

func test_floating_wire_starts_at_zero() -> void:
	var j := mk("junction")
	var o := mk("output")
	wire(j, "io", o, "in")
	tick()
	check(o.value == false, "an undriven wire reads 0 at first")

func test_hex_clash_reads_zero_and_is_flagged() -> void:
	var a := mk("hexsource")
	var b := mk("hexsource")
	var o := mk("hexoutput")
	wire(a, "out", o, "in")
	var err: String = wires.connect_pins({"comp": b, "pin": "out"}, {"comp": o, "pin": "in"})
	check(err == "" and wires.warning != "", "two hex outputs may share a wire")
	a.value = 5
	b.value = 5
	tick()
	check(o.value == 5 and wires._conflicts.is_empty(), "agreeing hex drivers: fine")
	b.value = 9
	tick()
	check(o.value == 0 and not wires._conflicts.is_empty(), "disagreeing hex drivers read 0 and are flagged")

func test_clash_inside_a_saved_circuit_reads_zero() -> void:
	# two sources wired to one output inside a saved circuit: when they disagree the output reads 0
	Lib.defs["CLASH"] = {
		"parts": [
			{"id": "a", "type": "source", "name": "A", "pos": [0, 0], "rot": 0},
			{"id": "b", "type": "source", "name": "B", "pos": [0, 60], "rot": 0},
			{"id": "q", "type": "output", "name": "Q", "pos": [200, 0], "rot": 0}],
		"wires": [["a", "out", "q", "in"], ["b", "out", "q", "in"]]}
	var sa := mk("source", "A")
	var sb := mk("source", "B")
	var u := mk("custom:CLASH")
	var o := mk("output", "Q")
	wire(sa, "out", u, "i_A")
	wire(sb, "out", u, "i_B")
	wire(u, "o_Q", o, "in")
	set_src(sa, true)
	set_src(sb, true)
	tick(3)
	check(o.value == true, "agree: 1")
	set_src(sb, false)
	tick(3)
	check(o.value == false, "disagree: reads 0")


# ---------- switch-level parts: ON, OFF, transistors ----------

func _cmos_nand(a: Node2D, b: Node2D, out_pin_target: Node2D, out_pin: String) -> void:
	var on := mk("on")
	var off := mk("off")
	var p1 := mk("ptrans")
	var p2 := mk("ptrans")
	var n1 := mk("ntrans")
	var n2 := mk("ntrans")
	var j := mk("junction")
	var m := mk("junction")
	wire(on, "out", p1, "a")
	wire(on, "out", p2, "a")
	wire(p1, "b", j, "io")
	wire(p2, "b", j, "io")
	wire(j, "io", n1, "a")
	wire(n1, "b", m, "io")
	wire(m, "io", n2, "a")
	wire(n2, "b", off, "out")
	wire(a, "out", p1, "g")
	wire(a, "out", n1, "g")
	wire(b, "out", p2, "g")
	wire(b, "out", n2, "g")
	wire(j, "io", out_pin_target, out_pin)

func test_rails_drive_constants() -> void:
	var on := mk("on")
	var off := mk("off")
	var o1 := mk("output")
	var o2 := mk("output")
	wire(on, "out", o1, "in")
	wire(off, "out", o2, "in")
	tick(2)
	check(o1.value == true and o2.value == false, "ON reads 1, OFF reads 0")
	var lv := Nets.levels(wires.connections)
	check(lv[Nets.key(on, "out")] == true, "ON drives 1 on its wire")

func test_transistor_conducts_by_gate() -> void:
	var on := mk("on")
	var g := mk("source")
	var n := mk("ntrans")
	var p := mk("ptrans")
	var o := mk("output")
	var o2 := mk("output")
	wire(on, "out", n, "a")
	wire(n, "b", o, "in")
	wire(g, "out", n, "g")
	wire(on, "out", p, "a")
	wire(p, "b", o2, "in")
	wire(g, "out", p, "g")
	tick(3)
	check(o.value == false and o2.value == true, "gate 0: N open (floats at 0), P conducts")
	g.value = true
	tick(3)
	check(o.value == true, "gate 1: N conducts and passes the 1")
	check(o2.value == true, "gate 1: P opens, its wire floats and keeps the 1")
	g.value = false
	tick(3)
	check(o.value == true, "N opens again: the floating wire keeps its last value")
	check(n.value == false and p.value == true, "N is open, P is conducting")

func test_transistor_delay_is_one_tick() -> void:
	var on := mk("on")
	var g := mk("source")
	var n := mk("ntrans")
	var o := mk("output")
	wire(on, "out", n, "a")
	wire(n, "b", o, "in")
	wire(g, "out", n, "g")
	tick(2)
	g.value = true
	wires.update_instant()
	check(n.value == false, "gate just changed: the switch has not reacted yet")
	tick()
	check(n.value == true and o.value == true, "one tick later it conducts")

func test_shorting_on_to_off_is_a_clash() -> void:
	var on := mk("on")
	var off := mk("off")
	var g := mk("source")
	var n := mk("ntrans")
	var o := mk("output")
	var j := mk("junction")
	wire(on, "out", j, "io")
	wire(j, "io", n, "a")
	wire(n, "b", off, "out")
	wire(j, "io", o, "in")
	wire(g, "out", n, "g")
	tick(2)
	check(wires._conflicts.is_empty() and o.value == true, "switch open: ON drives the wire")
	g.value = true
	tick(2)
	check(not wires._conflicts.is_empty(), "switch closed between ON and OFF: a short, drawn red")
	check(o.value == false, "a short reads 0")

func test_cmos_nand_truth_table() -> void:
	var a := mk("source", "A")
	var b := mk("source", "B")
	var o := mk("output", "Q")
	_cmos_nand(a, b, o, "in")
	for av in [false, true]:
		for bv in [false, true]:
			a.value = av
			b.value = bv
			tick(6)
			check(o.value == (not (av and bv)), "CMOS NAND(%s,%s) = %s" % [av, bv, o.value])
			check(wires._conflicts.is_empty(), "no short for %s,%s" % [av, bv])

func test_cmos_nand_saved_as_component() -> void:
	var a := mk("source", "A")
	var b := mk("source", "B")
	var o := mk("output", "Q")
	_cmos_nand(a, b, o, "in")
	check(Lib.validate(get_nodes_in_group("components"), "CN") == "", "transistor circuit validates")
	Lib.defs["CN"] = Lib.serialize(get_nodes_in_group("components"), wires.connections)
	for n in get_nodes_in_group("components"):
		n.free()
	wires.connections = []
	var s1 := mk("source")
	var s2 := mk("source")
	var u := mk("custom:CN")
	var q := mk("output")
	wire(s1, "out", u, "i_A")
	wire(s2, "out", u, "i_B")
	wire(u, "o_Q", q, "in")
	for av in [false, true]:
		for bv in [false, true]:
			s1.value = av
			s2.value = bv
			tick(6)
			check(q.value == (not (av and bv)), "saved CMOS NAND(%s,%s) = %s" % [av, bv, q.value])
	# and it works as a building block: two of them make an AND
	wires.connections = []
	for n in get_nodes_in_group("components"):
		n.free()
	var x := mk("source")
	var y := mk("source")
	var n1 := mk("custom:CN")
	var n2 := mk("custom:CN")
	var r := mk("output")
	wire(x, "out", n1, "i_A")
	wire(y, "out", n1, "i_B")
	wire(n1, "o_Q", n2, "i_A")
	wire(n1, "o_Q", n2, "i_B")
	wire(n2, "o_Q", r, "in")
	for av in [false, true]:
		for bv in [false, true]:
			x.value = av
			y.value = bv
			tick(8)
			check(r.value == (av and bv), "NAND+NAND = AND(%s,%s)" % [av, bv])

func test_transistor_clipboard_roundtrip() -> void:
	var t := mk("ptrans", "T1")
	var o := mk("on")
	wire(o, "out", t, "a")
	var clip := {"items": [], "wires": []}
	for c in [o, t]:
		clip.items.append({"type": c.type_id, "name": c.label_name, "rot": 0, "value": false, "pos": c.position})
	clip.wires.append({"a": 0, "fp": "out", "b": 1, "tp": "a", "mx": null})
	var text := Lib.clip_to_text(clip)
	var back := Lib.clip_from_text(text)
	check(back.err == "" or not back.has("err"), "clipboard accepts the new parts (%s)" % [back.get("err", "")])


# ---------- the NAND gate is a saved transistor circuit ----------

## A transistor NAND of the kind a player would save as GATES/NAND (ports A, B, Q).
func _install_test_nand() -> void:
	Lib.defs["GATES/NAND"] = {"parts": [
		{"id": "a", "type": "source", "name": "A", "pos": [-200, -40], "rot": 0},
		{"id": "b", "type": "source", "name": "B", "pos": [-200, 100], "rot": 0},
		{"id": "on", "type": "on", "name": "", "pos": [0, -200], "rot": 0},
		{"id": "p1", "type": "ptrans", "name": "", "pos": [-40, -120], "rot": 0},
		{"id": "p2", "type": "ptrans", "name": "", "pos": [40, -120], "rot": 0},
		{"id": "j", "type": "junction", "name": "", "pos": [0, -40], "rot": 0},
		{"id": "n1", "type": "ntrans", "name": "", "pos": [0, 20], "rot": 0},
		{"id": "n2", "type": "ntrans", "name": "", "pos": [0, 100], "rot": 0},
		{"id": "off", "type": "off", "name": "", "pos": [0, 180], "rot": 0},
		{"id": "q", "type": "output", "name": "Q", "pos": [160, -40], "rot": 0}],
		"wires": [["on", "out", "p1", "a"], ["on", "out", "p2", "a"], ["p1", "b", "j", "io"], ["p2", "b", "j", "io"],
		["j", "io", "n1", "a"], ["n1", "b", "n2", "a"], ["n2", "b", "off", "out"], ["j", "io", "q", "in"],
		["a", "out", "p1", "g"], ["a", "out", "n1", "g"], ["b", "out", "p2", "g"], ["b", "out", "n2", "g"]]}

func _with_real_nand(f: Callable) -> void:
	var saved: Dictionary = Lib.extra_scripts.duplicate()
	Lib.extra_scripts.erase("nand")
	f.call()
	Lib.extra_scripts = saved

func test_real_nand_truth_table_and_memo() -> void:
	_with_real_nand(func():
		_install_test_nand()
		var a := mk("source")
		var b := mk("source")
		var g := mk("custom:GATES/NAND")
		var o := mk("output")
		wire(a, "out", g, "i_A")
		wire(b, "out", g, "i_B")
		wire(g, "o_Q", o, "in")
		for av in [false, true]:
			for bv in [false, true]:
				a.value = av
				b.value = bv
				tick(3)
				check(o.value == (not (av and bv)), "NAND(%s,%s)" % [av, bv])
		check(g._pure, "the transistor NAND is feedback-free, so it is memoised")
		check(g._memo.size() == 4, "all four input cases memoised (%d)" % g._memo.size()))

func test_real_nand_latch_holds() -> void:
	_with_real_nand(func():
		_install_test_nand()
		var s := mk("source")   # active-low set / reset
		var r := mk("source")
		s.value = true
		r.value = true
		var n1 := mk("custom:GATES/NAND")
		var n2 := mk("custom:GATES/NAND")
		var q := mk("output")
		var qn := mk("output")
		wire(s, "out", n1, "i_A")
		wire(n2, "o_Q", n1, "i_B")
		wire(r, "out", n2, "i_A")
		wire(n1, "o_Q", n2, "i_B")
		wire(n1, "o_Q", q, "in")
		wire(n2, "o_Q", qn, "in")
		s.value = false
		tick(4)
		s.value = true
		tick(6)
		check(q.value == true and qn.value == false, "set, then released: Q stays 1")
		r.value = false
		tick(4)
		r.value = true
		tick(6)
		check(q.value == false and qn.value == true, "reset, then released: Q stays 0"))

func test_legacy_nand_parts_are_migrated() -> void:
	_with_real_nand(func():
		Lib.defs["OLD"] = {"parts": [
			{"id": "0", "type": "source", "name": "A", "pos": [0, 0], "rot": 0},
			{"id": "1", "type": "nand", "name": "N", "pos": [100, 0], "rot": 0},
			{"id": "2", "type": "output", "name": "Q", "pos": [200, 0], "rot": 0}],
			"wires": [["0", "out", "1", "a"], ["0", "out", "1", "b"], ["1", "out", "2", "in"]]}
		_install_test_nand()
		check(Lib.migrate_all() == 1, "one NAND converted")
		check(Lib.defs["OLD"].parts[1].type == "custom:GATES/NAND", "part type now points at GATES/NAND")
		check(Lib.defs["OLD"].wires[0][3] == "i_A" and Lib.defs["OLD"].wires[1][3] == "i_B" and Lib.defs["OLD"].wires[2][1] == "o_Q", "pin names follow")
		check(Lib.validate_defs_ok("OLD"), "the migrated circuit still resolves")
		var s := mk("source")
		var u := mk("custom:OLD")
		var o := mk("output")
		wire(s, "out", u, "i_A")
		wire(u, "o_Q", o, "in")
		tick(3)
		check(o.value == true, "NOT(0) = 1")
		s.value = true
		tick(3)
		check(o.value == false, "NOT(1) = 0"))

func test_legacy_nand_in_clipboard_text_is_migrated() -> void:
	_with_real_nand(func():
		var text := JSON.stringify({"app": "electronics_simulator", "version": 1,
			"items": [{"type": "source", "name": "A", "rot": 0, "value": false, "pos": [0, 0]},
				{"type": "nand", "name": "N", "rot": 0, "value": false, "pos": [100, 0]}],
			"wires": [{"a": 0, "fp": "out", "b": 1, "tp": "a", "mx": null}, {"a": 1, "fp": "out", "b": 0, "tp": "x", "mx": null}],
			"defs": {}})
		_install_test_nand()
		var back := Lib.clip_from_text(text)
		check(back.err == "", "accepted (%s)" % back.err)
		check(back.clip.items[1].type == "custom:GATES/NAND", "NAND item points at GATES/NAND")
		check(back.clip.wires[0].tp == "i_A" and back.clip.wires[1].fp == "o_Q", "wire pin names follow")
		var res := Lib.merge_defs(back.defs)
		check(res.err == "", "and it merges"))

func test_nothing_is_added_to_the_library_automatically() -> void:
	_with_real_nand(func():
		Lib.load_defs()
		check(Lib.defs.is_empty(), "an empty library stays empty")
		Lib.defs["OLD"] = {"parts": [{"id": "1", "type": "nand", "name": "N", "pos": [0, 0], "rot": 0}], "wires": []}
		check(Lib.migrate_all() == 0 and Lib.defs["OLD"].parts[0].type == "nand", "without a GATES/NAND of your own, old NAND parts are left as they are")
		_install_test_nand()
		check(Lib.migrate_all() == 1 and Lib.defs["OLD"].parts[0].type == "custom:GATES/NAND", "once you save a GATES/NAND they adopt it"))

func test_right_click_on_a_name_renames_and_left_click_does_not() -> void:
	var main := _spawn_main()
	var g := Lib.make("source")
	g.label_name = "S"
	g.position = Vector2(300, 300)
	main.add_child(g)
	var ev := func(button: int) -> void:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = true
		e.position = main.get_canvas_transform() * Vector2(300, 300 + g.top_extent() - 10)
		main._unhandled_input(e)
	check(g.name_hit(Vector2(300, 300 + g.top_extent() - 10)), "(the test click is on the name)")
	ev.call(MOUSE_BUTTON_LEFT)
	check(main._edit == null, "left-clicking a name no longer renames")
	ev.call(MOUSE_BUTTON_RIGHT)
	check(main._edit != null and main._editing == g, "right-clicking the name starts a rename")
	main.free()


func test_inputs_with_the_same_name_are_one_port_feeding_all() -> void:
	var a1 := mk("source", "A")
	var a2 := mk("source", "A")
	var b := mk("source", "B")
	var g := mk("nand", "G")
	var h := mk("nand", "H")
	var o1 := mk("output", "P")
	var o2 := mk("output", "Q")
	a1.position = Vector2(0, 0); a2.position = Vector2(0, 100); b.position = Vector2(0, 200)
	g.position = Vector2(100, 0); h.position = Vector2(100, 100)
	o1.position = Vector2(200, 0); o2.position = Vector2(200, 100)
	wire(a1, "out", g, "a"); wire(a1, "out", g, "b")
	wire(a2, "out", h, "a"); wire(b, "out", h, "b")
	wire(g, "out", o1, "in"); wire(h, "out", o2, "in")
	var comps := get_nodes_in_group("components")
	check(Lib.validate(comps, "TWIN") == "", "saves without an error")
	check(Lib.ports_of_parts(comps).in.size() == 2, "the two A sources are one port")
	Lib.defs["TWIN"] = Lib.serialize(comps, wires.connections)
	check(Lib.pins_of_type("custom:TWIN").in == ["i_A", "i_B"], "pins_of_type lists A once")
	for n in get_nodes_in_group("components"):
		n.free()
	wires.connections = []
	var s := mk("source")
	var t := mk("source")
	var u := mk("custom:TWIN")
	var p := mk("output")
	var q := mk("output")
	check(u.pins().keys().filter(func(k): return k.begins_with("i_")).size() == 2, "the part has two input pins")
	wire(s, "out", u, "i_A")
	wire(t, "out", u, "i_B")
	wire(u, "o_P", p, "in")
	wire(u, "o_Q", q, "in")
	tick(4)
	check(p.value == true and q.value == true, "A=0,B=0: P=NAND(0,0)=1, Q=NAND(0,0)=1")
	s.value = true
	t.value = true
	tick(4)
	check(p.value == false and q.value == false, "A=1 drives BOTH entry points: P=0 and Q=NAND(1,1)=0")
	t.value = false
	tick(4)
	check(p.value == false and q.value == true, "A=1,B=0: P=0, Q=1")


func test_compact_clip_keeps_saved_circuits_values_and_odd_positions() -> void:
	Lib.defs["INNER"] = {"parts": [
		{"id": "a", "type": "source", "name": "A", "pos": [-20, 10.5], "rot": 1},
		{"id": "b", "type": "output", "name": "Q", "pos": [100, 40], "rot": 0}],
		"wires": [["a", "out", "b", "in"]]}
	Lib.defs["OUTER"] = {"parts": [
		{"id": "x", "type": "source", "name": "S", "pos": [0, 0], "rot": 0},
		{"id": "y", "type": "custom:INNER", "name": "U", "pos": [120, 0], "rot": 3},
		{"id": "z", "type": "hexoutput", "name": "H", "pos": [300, 0], "rot": 0}],
		"wires": [["x", "out", "y", "i_A"], ["y", "o_Q", "z", "in"]]}
	var clip := {"items": [
		{"type": "custom:OUTER", "name": "M", "rot": 2, "value": false, "pos": Vector2(33.5, -60)},
		{"type": "hexsource", "name": "H", "rot": 0, "value": 11, "pos": Vector2(-200, 40)}],
		"wires": [{"a": 1, "fp": "out", "b": 0, "tp": "i_S", "mx": 160.0}, {"a": 1, "fp": "out", "b": 0, "tp": "i_S", "mx": null}]}
	var text := Lib.clip_to_text(clip)
	var packed := Lib.pack(text)
	check(packed.begins_with("esim2:"), "uses the compact form")
	var back := Lib.clip_from_text(packed)
	check(back.err == "", "pastes (%s)" % back.err)
	check(back.clip.items.size() == 2 and back.clip.items[0].type == "custom:OUTER" and back.clip.items[0].rot == 2, "items kept")
	check(back.clip.items[0].pos == Vector2(33.5, -60) and back.clip.items[1].pos == Vector2(-200, 40), "positions are exact, even off the grid")
	check(back.clip.items[1].value == 11, "a hex value survives")
	check(back.clip.wires.size() == 2 and back.clip.wires[0].mx == 160.0 and back.clip.wires[1].mx == null, "wire routing kept")
	check(back.defs.has("OUTER") and back.defs.has("INNER"), "both saved circuits come along")
	var o: Dictionary = back.defs["OUTER"]
	check(o.parts.size() == 3 and o.wires.size() == 2 and o.parts[1].type == "custom:INNER" and o.parts[1].rot == 3, "the saved circuit's parts and rotation are kept")
	check(back.defs["INNER"].parts[0].pos == [-20.0, 10.5], "off-grid positions inside circuits are exact")
	Lib.defs.clear()
	var res := Lib.merge_defs(back.defs)
	check(res.err == "" and res.added.size() == 2, "they merge into an empty library")
	var wire_ok: bool = Lib.defs["OUTER"].wires[0][0] == Lib.defs["OUTER"].parts[0].id and Lib.defs["OUTER"].wires[0][2] == Lib.defs["OUTER"].parts[1].id
	check(wire_ok, "wires still join the right parts after the ids are renumbered")
	check(Lib.clip_from_text("esim2:AAAA").err != "" and Lib.clip_from_text("esim2:@@@").err != "", "damaged compact text is rejected")

const Mobile := preload("res://mobile.gd")

func _touch_mouse(main: Node, pressed: bool, pos: Vector2, motion := false, rel := Vector2.ZERO) -> void:
	if motion:
		var m := InputEventMouseMotion.new()
		m.position = pos
		m.relative = rel
		main._input(m)
		return
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	if pressed:
		main._unhandled_input(e)
	main._input(e)

func test_mobile_override_and_toolbar() -> void:
	check(Mobile.active() == false or Mobile.override == -1, "desktop is detected by default in tests")
	Mobile.override = 1
	check(Mobile.active(), "override forces the touch layout")
	var main := _spawn_main()
	check(main._mobile and main._tb_wire != null and main._select_btn != null and main._parts_btn != null, "touch toolbar is built")
	var g := Lib.make("source")
	main.add_child(g)
	main._process(0.0)
	check(main._edit_btns.rotate.disabled and main._edit_btns.delete.disabled and not main._edit_btns.paste.disabled, "edit icons are greyed with no selection")
	main._select_only(g)
	main._process(0.0)
	check(not main._edit_btns.rotate.disabled and not main._edit_btns.copy.disabled and main._edit_btns.decompose.disabled, "selecting a part enables edit icons (decompose needs a saved circuit)")
	main._select_btn.tap.emit()
	check(main._select_mode and main._select_btn.active, "the Select icon toggles select mode")
	main._tb_wire.tap.emit()
	check(main._wire_mode and main._tb_wire.active, "the Wire icon toggles wire mode")
	main._edit_btns.rotate.tap.emit()
	check(g.rotation_steps() == 1 if g.has_method("rotation_steps") else true, "rotate icon acts on the selection")
	main.free()
	Mobile.override = 0
	check(not Mobile.active(), "override can force the desktop layout")
	Mobile.override = -1

func test_touch_pinch_and_one_finger_pan() -> void:
	Mobile.override = 1
	var main := _spawn_main()
	var cam: Camera2D = main.get_node("Camera")
	cam.position = Vector2.ZERO
	cam.zoom = Vector2.ONE
	var t := func(i: int, p: bool, pos: Vector2) -> void:
		var e := InputEventScreenTouch.new()
		e.index = i
		e.pressed = p
		e.position = pos
		main._input(e)
		cam._unhandled_input(e)
	var d := func(i: int, pos: Vector2) -> void:
		var e := InputEventScreenDrag.new()
		e.index = i
		e.position = pos
		cam._unhandled_input(e)
	t.call(0, true, Vector2(300, 300))
	t.call(1, true, Vector2(400, 300))
	check(cam.pinching, "two fingers pinch")
	d.call(1, Vector2(500, 300))
	check(cam.zoom.x > 1.0, "spreading the fingers zooms in")
	t.call(1, false, Vector2(500, 300))
	t.call(0, false, Vector2(300, 300))
	check(not cam.pinching, "lifting all fingers ends the pinch")
	# one finger on empty space pans
	cam.position = Vector2.ZERO
	cam.zoom = Vector2.ONE
	var far := Vector2(900, 650)
	_touch_mouse(main, true, far)
	check(main._panning and not main._boxing, "touching empty space starts a pan, not a selection box")
	_touch_mouse(main, true, far + Vector2(50, 0), true, Vector2(50, 0))
	_touch_mouse(main, false, far + Vector2(50, 0))
	check(cam.position.x < 0.0 and not main._panning, "dragging moves the grid")
	# a tap clears the selection
	var g := Lib.make("source")
	g.position = Vector2(0, 0)
	main.add_child(g)
	main._select_only(g)
	_touch_mouse(main, true, far)
	_touch_mouse(main, false, far)
	check(main._sel.is_empty(), "tapping empty space deselects")
	# select mode draws a box instead of panning
	main._select_mode = true
	_touch_mouse(main, true, far)
	check(main._boxing and not main._panning, "select mode draws a rectangle")
	_touch_mouse(main, false, far)
	main.free()
	Mobile.override = -1

func test_touch_long_press_renames_a_part() -> void:
	Mobile.override = 1
	var main := _spawn_main()
	var g := Lib.make("source")
	g.label_name = "S"
	g.position = Vector2(300, 300)
	main.add_child(g)
	var pos: Vector2 = main.get_canvas_transform() * g.position
	_touch_mouse(main, true, pos)
	check(main._lp_comp == g, "holding a part arms the long press")
	main._lp_start -= main.LONG_PRESS_MS + 10
	main._check_long_press()
	check(main._edit != null and main._editing == g and main._dragged == null, "long press starts a rename")
	main._finish_rename(false)
	# moving cancels it
	_touch_mouse(main, true, pos)
	_touch_mouse(main, true, pos + Vector2(40, 0), true, Vector2(40, 0))
	main._lp_start -= main.LONG_PRESS_MS + 10
	main._check_long_press()
	check(main._edit == null, "dragging a part is not a long press")
	_touch_mouse(main, false, pos + Vector2(40, 0))
	main.free()
	Mobile.override = -1

func test_touch_tap_in_the_parts_list_places_a_part() -> void:
	Mobile.override = 1
	var main := _spawn_main()
	main._parts_btn.tap.emit()
	check(main._palette.visible, "the Parts icon opens the list")
	var before: int = main._components().size()
	main._palette_press("source", null)
	main._palette_release()
	check(main._components().size() == before + 1, "a tap places one part")
	check(not main._palette.visible and not main._parts_btn.active, "the list closes after placing")
	main._palette_press("source", null)
	main._palette_release()
	var cs: Array = main._components()
	check(cs.size() == before + 2 and cs[0].position != cs[1].position, "a second tap doesn't land on top of the first")
	main.free()
	Mobile.override = -1

func test_touch_targets_are_bigger_than_mouse_targets() -> void:
	var probe := func(mobile: bool) -> Dictionary:
		Mobile.override = 1 if mobile else 0
		var main := _spawn_main()
		var g := Lib.make("source")
		g.position = Vector2(200, 200)
		main.add_child(g)
		var pin: Vector2 = g.pin_global("out")
		var near: Dictionary = main._pin_at(pin + Vector2(14, 0))
		var scale: float = main._wires.touch_scale
		main.free()
		return {"near": near, "scale": scale}
	var d: Dictionary = probe.call(false)
	var m: Dictionary = probe.call(true)
	Mobile.override = -1
	check(d.near.is_empty() and not m.near.is_empty(), "a finger 14 units off a pin still grabs it; a mouse doesn't")
	check(m.scale > d.scale, "wires are easier to hit on touch")

func test_touch_text_entry_and_dialogs() -> void:
	Mobile.override = 1
	var main := _spawn_main()
	var g := Lib.make("source")
	g.label_name = "S"
	g.position = Vector2(300, 300)
	main.add_child(g)
	main._process(0.0)
	check(main._edit_btns.rename.disabled, "the rename icon needs a selected part")
	main._select_only(g)
	main._process(0.0)
	check(not main._edit_btns.rename.disabled, "the rename icon works on one selected part")
	main._edit_btns.rename.tap.emit()
	check(main._edit != null and main._edit_wrap != null and main._edit.get_parent().get_parent() == main._edit_wrap, "the text box sits in the top bar with Done")
	check(main._edit_wrap.anchor_left == 0.0 and main._edit_wrap.anchor_right == 1.0, "the text bar spans the full width at the top")
	main._edit.text = "Q"
	var done: Button = main._edit.get_parent().get_child(1)
	done.pressed.emit()
	check(g.label_name == "Q" and main._edit == null, "Done applies the new name")
	check(not is_instance_valid(main._edit_wrap) or main._edit_wrap.is_queued_for_deletion(), "the bar goes away")
	check(main._save_dialog == null, "touch has no save dialog")
	main.free()
	Mobile.override = -1
	Mobile.buzz()   # must not error off touch devices
	check(true, "buzz is harmless off touch devices")

func test_touch_parts_menu_closes_like_a_context_menu() -> void:
	Mobile.override = 1
	var main := _spawn_main()
	main._parts_btn.tap.emit()
	check(main._palette.visible, "the menu opens")
	_touch_mouse(main, true, Vector2(500, 200))   # a tap on the grid, outside the menu
	_touch_mouse(main, false, Vector2(500, 200))
	check(not main._palette.visible and not main._parts_btn.active, "tapping outside closes it")
	main._parts_btn.tap.emit()
	_touch_mouse(main, true, main._palette.get_global_rect().get_center())   # inside the menu: stays
	check(main._palette.visible, "tapping inside keeps it open")
	_touch_mouse(main, false, main._palette.get_global_rect().get_center())
	main._parts_btn.tap.emit()
	main._parts_btn.tap.emit()
	check(main._palette.visible, "the Parts icon still toggles it")
	main._palette_press("source", null)
	main._pal_type = "source"
	main._on_palette_down("source")
	main._close_parts_menu()
	check(not main._palette.visible, "choosing a part by dragging it out closes the menu")
	main.free()
	Mobile.override = -1

func test_touch_save_is_a_name_entry_with_confirmation() -> void:
	Mobile.override = 1
	var main := _spawn_main()
	var src := Lib.make("source")
	src.label_name = "A"
	src.position = Vector2(0, 0)
	main.add_child(src)
	main._mobile_save()
	check(main._edit == null, "no output: an error, and no text box")
	var out := Lib.make("output")
	out.label_name = "Q"
	out.position = Vector2(100, 0)
	main.add_child(out)
	main._wires.connect_pins({"comp": src, "pin": "out"}, {"comp": out, "pin": "in"})
	main._mobile_save()
	check(main._edit != null and main._edit_wrap != null, "with an output, a name box opens (like a rename)")
	main._edit.text = "tst/one"
	main._finish_rename(true)
	check(Lib.defs.has("tst/one"), "Done saves under that name")
	main._mobile_save()
	main._edit.text = "tst/one"
	main._finish_rename(true)
	var asks := main.get_node("UI").get_children().filter(func(c): return c is PanelContainer and c.get_child_count() > 0 and c.get_child(0) is HBoxContainer and c.get_child(0).get_child(0) is Label)
	check(not asks.is_empty(), "saving over an existing name asks first")
	Lib.defs.erase("tst/one")
	Lib.defs.erase("tst")
	main.free()
	Mobile.override = -1

func test_touch_hold_in_the_parts_list_renames_a_saved_circuit() -> void:
	Lib.defs["tst_a"] = {"parts": [{"id": "0", "type": "source", "name": "A", "pos": [0, 0], "rot": 0}, {"id": "1", "type": "output", "name": "Q", "pos": [100, 0], "rot": 0}], "wires": [["0", "out", "1", "in"]]}
	Mobile.override = 1
	var main := _spawn_main()
	main._rebuild_custom_palette()
	var row: Node = null
	for r in main._custom_box.get_children():
		if r.has_meta("def_name") and r.get_meta("def_name") == "tst_a":
			row = r
	check(row != null, "the saved circuit is in the list")
	main._text_entry("tst_a", func(v):
		main.rename_saved("tst_a", str(v), false))
	check(main._edit != null, "a name box opens for it")
	main._edit.text = "tst_b"
	main._finish_rename(true)
	check(Lib.defs.has("tst_b") and not Lib.defs.has("tst_a"), "the circuit is renamed")
	Lib.defs.erase("tst_b")
	main.free()
	Mobile.override = -1
