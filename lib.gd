extends RefCounted
## Part factory and storage for saved (custom) components.

const SourceScript := preload("res://source.gd")
const OutputScript := preload("res://output.gd")
const CustomScript := preload("res://custom.gd")
const JunctionScript := preload("res://junction.gd")
const NoteScript := preload("res://note.gd")
const HexSourceScript := preload("res://hexsource.gd")
const HexOutputScript := preload("res://hexoutput.gd")
const Hex2BinScript := preload("res://hex2bin.gd")
const Bin2HexScript := preload("res://bin2hex.gd")
const RailScript := preload("res://rail.gd")
const TransistorScript := preload("res://transistor.gd")
const Log := preload("res://log.gd")
static var save_path := "user://components.json"   # overridable for tests

static var defs := {}
static var extra_scripts := {}   # type -> script: extra part types (the tests register a stand-in NAND)   # name -> {parts: [...], wires: [...]}

static func make(type: String) -> Node2D:
	var n: Node2D = null
	match type:
		"source": n = SourceScript.new()
		"output": n = OutputScript.new()
		"junction": n = JunctionScript.new()
		"note": n = NoteScript.new()
		"hexsource": n = HexSourceScript.new()
		"hexoutput": n = HexOutputScript.new()
		"hex2bin": n = Hex2BinScript.new()
		"bin2hex": n = Bin2HexScript.new()
		"on", "off": n = RailScript.new()
		"ntrans", "ptrans": n = TransistorScript.new()
		_:
			if extra_scripts.has(type):
				n = extra_scripts[type].new()
			elif type.begins_with("custom:") and defs.has(type.substr(7)):
				n = CustomScript.new()
				n.setup(type.substr(7), defs[type.substr(7)], make)
	if n != null:
		n.set("type_id", type)
	return n

## Parts that become input / output ports when a circuit is saved as a component.
static func is_in_type(t: String) -> bool:
	return t == "source" or t == "hexsource"

static func is_out_type(t: String) -> bool:
	return t == "output" or t == "hexoutput"

## Signal width of a saved circuit's port made from this part type.
static func port_bits(t: String) -> int:
	return 4 if t == "hexsource" or t == "hexoutput" else 1

static func prefix(type: String) -> String:
	match type:
		"source": return "S"
		"output": return "O"
		"nand": return "N"
		"junction": return "J"
		"note": return "T"
		"hexsource": return "HS"
		"hexoutput": return "HO"
		"hex2bin", "bin2hex": return "C"
		"on", "off": return "R"
		"ntrans", "ptrans": return "T"
	return "U"

static func load_defs() -> void:
	if FileAccess.file_exists(save_path):
		var f := FileAccess.open(save_path, FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			defs = d
			var changed := migrate_all() > 0
			changed = repair_all() > 0 or changed
			if changed:
				save_defs()

# ---------- circuits saved while the simulator still had a built-in NAND ----------

const NAND_NAME := "GATES/NAND"

## True when the library has a circuit named GATES/NAND with the ports A, B and Q. Only then can the
## old built-in NAND parts be pointed at it; nothing is ever added to the library automatically.
static func _nand_ready() -> bool:
	if extra_scripts.has("nand") or not defs.has(NAND_NAME):
		return false
	var ps := pins_of_type("custom:" + NAND_NAME)
	return ps.in == ["i_A", "i_B"] and ps.out == ["o_Q"]

## The old built-in "nand" part had pins a, b, out; GATES/NAND has i_A, i_B, o_Q.
const NAND_PINS := {"a": "i_A", "b": "i_B", "out": "o_Q"}

## Converts the built-in NAND parts of one saved circuit (if the library has a GATES/NAND to point at). Returns how many were converted.
static func migrate_def(d: Dictionary) -> int:
	if not _nand_ready():
		return 0
	var ids := {}
	for p in d.parts:
		if p.type == "nand":
			p.type = "custom:" + NAND_NAME
			ids[p.id] = true
	if ids.is_empty():
		return 0
	for w in d.wires:
		if ids.has(w[0]) and NAND_PINS.has(w[1]):
			w[1] = NAND_PINS[w[1]]
		if ids.has(w[2]) and NAND_PINS.has(w[3]):
			w[3] = NAND_PINS[w[3]]
	return ids.size()

static func migrate_all() -> int:
	var n := 0
	for name in defs:
		if _valid_def(defs[name]):
			n += migrate_def(defs[name])
	return n

## Do all the parts of a saved circuit resolve (builtin types or saved circuits that exist)?
static func validate_defs_ok(def_name: String) -> bool:
	for p in defs[def_name].parts:
		var ty: String = p.type
		if ty.begins_with("custom:"):
			if not defs.has(ty.substr(7)):
				return false
		elif not BUILTIN_TYPES.has(ty) and not extra_scripts.has(ty):
			return false
	return true

static func save_defs() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(defs, "", false))   # keep insertion order (the palette order)

## Returns an error message, or "" if the circuit can be saved as a component.
static func validate(comps: Array, def_name: String) -> String:
	if def_name.strip_edges() == "":
		return "Give the component a name."
	# (an existing name is fine: saving replaces it)
	for c in comps:
		if c.type_id.begins_with("custom:"):
			var inner: String = c.type_id.substr(7)
			if inner == def_name or _uses(inner, def_name, {}):
				return "'%s' can't contain itself (directly or through another component)." % def_name
	var ins := {}   # input name -> its type (inputs may share a name: they are one port)
	var outs := {}
	for c in comps:
		if is_in_type(c.type_id) or is_out_type(c.type_id):
			if c.label_name == "":
				return "Every source and output needs a name."
			if is_in_type(c.type_id):
				if ins.has(c.label_name) and port_bits(ins[c.label_name]) != port_bits(c.type_id):
					return "Inputs named '%s' must all be 1-bit or all hex." % c.label_name
				ins[c.label_name] = c.type_id
			else:
				if outs.has(c.label_name):
					return "Output names must be unique ('%s')." % c.label_name
				outs[c.label_name] = true
	if outs.is_empty():
		return "Add at least one output pin."
	return ""

static func serialize(comps: Array, conns: Array) -> Dictionary:
	var idx := {}
	var parts := []
	for i in comps.size():
		var c: Node2D = comps[i]
		idx[c] = str(i)
		parts.append({"id": str(i), "type": c.type_id, "name": c.label_name, "pos": [c.position.x, c.position.y], "rot": c.quarter_turns})
	var wires := []
	for c in conns:
		if idx.has(c.from) and idx.has(c.to):
			wires.append([idx[c.from], c.fp, idx[c.to], c.tp])
	return {"parts": parts, "wires": wires}

## Removes a saved component from the list. Returns an error message, or "" on success.
## Instances already on the grid keep working.
static func remove_def(def_name: String) -> String:
	for other in defs:
		if other == def_name:
			continue
		for p in defs[other].parts:
			if p.type == "custom:" + def_name:
				return "'%s' is used inside '%s'; remove that first." % [def_name, other]
	defs.erase(def_name)
	save_defs()
	return ""

## Puts the saved components in the given order (names not listed keep their relative order, last).
static func set_order(names: Array) -> void:
	var reordered := {}
	for n in names:
		if defs.has(n):
			reordered[n] = defs[n]
	for n in defs:
		if not reordered.has(n):
			reordered[n] = defs[n]
	defs = reordered
	save_defs()

## Renames saved components: map is old name -> new name. Keeps palette order, rewrites the
## references inside other definitions and saves. Returns an error message, or "" on success
## (nothing is changed on error).
static func rename_many(map: Dictionary) -> String:
	var targets := {}
	for old in map:
		var nn: String = map[old]
		if nn == "" or normalize_name(nn) != nn:
			return "Give it a name."
		if defs.has(nn):
			return "'%s' already exists." % nn
		if targets.has(nn):
			return "Two circuits would get the name '%s'." % nn
		targets[nn] = true
		for other in defs:
			if map.has(other):
				continue
			if other.begins_with(nn + "/") or nn.begins_with(other + "/"):
				return "'%s' can't be both a circuit and a folder." % nn
		for other in targets:
			if other != nn and (other.begins_with(nn + "/") or nn.begins_with(other + "/")):
				return "'%s' can't be both a circuit and a folder." % nn
	var reordered := {}
	for n in defs:
		reordered[map.get(n, n)] = defs[n]
	defs = reordered
	for n in defs:
		for p in defs[n].parts:
			if p.type.begins_with("custom:") and map.has(p.type.substr(7)):
				p.type = "custom:" + map[p.type.substr(7)]
	save_defs()
	return ""

## The renames that turn the circuit `old` (or, for a folder, everything under it) into `new`.
static func rename_map(old: String, new_path: String, is_folder: bool) -> Dictionary:
	var map := {}
	if not is_folder:
		map[old] = new_path
		return map
	for n in defs:
		if n.begins_with(old + "/"):
			map[n] = new_path + n.substr(old.length())
	return map

## Does saved component `name` use `target` anywhere inside it (at any depth)?
static func _uses(name: String, target: String, seen: Dictionary) -> bool:
	if seen.has(name) or not defs.has(name):
		return false
	seen[name] = true
	for p in defs[name].parts:
		if p.type.begins_with("custom:"):
			var inner: String = p.type.substr(7)
			if inner == target or _uses(inner, target, seen):
				return true
	return false

## "a / b//c " -> "a/b/c": folders are separated by "/", empty parts are dropped.
static func normalize_name(raw: String) -> String:
	var parts := PackedStringArray()
	for p in raw.split("/"):
		var t := p.strip_edges()
		if t != "":
			parts.append(t)
	return "/".join(parts)

## Folder tree for the palette, in the order the names are listed:
## entries are {type:"item", name, label} or {type:"folder", path, label, children}.
static func tree(names: Array) -> Array:
	var root := []
	for full in names:
		var parts: PackedStringArray = String(full).split("/")
		var level: Array = root
		var path := ""
		for i in parts.size() - 1:
			path = parts[i] if path == "" else path + "/" + parts[i]
			var folder = null
			for e in level:
				if e.type == "folder" and e.path == path:
					folder = e
					break
			if folder == null:
				folder = {"type": "folder", "path": path, "label": parts[i], "children": []}
				level.append(folder)
			level = folder.children
		level.append({"type": "item", "name": full, "label": parts[parts.size() - 1]})
	return root

# ---------- clipboard text ----------

const CLIP_APP := "electronics_simulator"
const CLIP_MAX_CHARS := 2000000
const CLIP_MAX_PARTS := 5000
const BUILTIN_TYPES := ["source", "output", "junction", "note", "hexsource", "hexoutput", "hex2bin", "bin2hex", "on", "off", "ntrans", "ptrans"]

static func _collect_used(def_name: String, used: Dictionary) -> void:
	if used.has(def_name) or not defs.has(def_name):
		return
	used[def_name] = true
	for p in defs[def_name].parts:
		if p.type.begins_with("custom:"):
			_collect_used(p.type.substr(7), used)

## Serializes a clip ({items, wires}, see main._selection_clip) to JSON text, including the full
## definitions of every saved circuit it uses so it can be pasted on a machine that lacks them.
static func clip_to_text(clip: Dictionary) -> String:
	var used := {}
	var items := []
	for it in clip.items:
		if it.type.begins_with("custom:"):
			_collect_used(it.type.substr(7), used)
		items.append({"type": it.type, "name": it.name, "rot": it.rot, "value": it.value, "pos": [it.pos.x, it.pos.y]})
	var out_defs := {}
	for n in used:
		out_defs[n] = defs[n]
	return JSON.stringify({"app": CLIP_APP, "version": 1, "items": items, "wires": clip.wires, "defs": out_defs}, "", false)

const PACK_PREFIX := "esim1:"    # deflated JSON (still understood when pasting)
const PACK2_PREFIX := "esim2:"   # deflated compact form (what copying produces now)

## Text for the clipboard. The circuit JSON is first rewritten in a compact form (part types and pin
## names listed once and referred to by number, parts and wires as short arrays, positions in grid units),
## then deflated and base64-encoded. That is about a quarter shorter than deflating the JSON itself.
## (Encoding each saved circuit as its own base64 string would be longer, not shorter: base64 text
## compresses badly.)
static func pack(json_text: String) -> String:
	var c = _compact(JSON.parse_string(json_text))
	var raw := (JSON.stringify(c, "", false) if c != null else json_text).to_utf8_buffer()
	return (PACK2_PREFIX if c != null else PACK_PREFIX) + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))

## The JSON text inside a packed string; text that is not packed is returned unchanged.
static func unpack(text: String) -> String:
	var t := text.strip_edges()
	var v2 := t.begins_with(PACK2_PREFIX)
	if not v2 and not t.begins_with(PACK_PREFIX):
		return text
	var packed := Marshalls.base64_to_raw(t.substr(PACK2_PREFIX.length()))   # (both prefixes have the same length)
	if packed.is_empty() or t.length() > CLIP_MAX_CHARS:
		return ""
	var raw := packed.decompress_dynamic(CLIP_MAX_CHARS, FileAccess.COMPRESSION_DEFLATE)   # capped: no zip bombs
	var s := raw.get_string_from_utf8()
	if not v2:
		return s
	var d = _expand(JSON.parse_string(s))
	return JSON.stringify(d, "", false) if d != null else ""

static func _grid(v) -> float:
	return snappedf(float(v) / 20.0, 0.0001)

static func _ungrid(v) -> float:
	return snappedf(float(v) * 20.0, 0.001)

static func _index_of(list: Array, v: String) -> int:
	var i := list.find(v)
	if i < 0:
		list.append(v)
		i = list.size() - 1
	return i

## Clip dictionary -> compact one, or null if it is not shaped as expected (then the plain form is used).
static func _compact(d):
	if not (d is Dictionary and d.get("items") is Array and d.get("wires") is Array and d.get("defs") is Dictionary):
		return null
	var types: Array = []
	var pins: Array = []
	var items := []
	for it in d.items:
		if not (it is Dictionary and it.get("type") is String and it.get("name") is String and it.get("pos") is Array and it.pos.size() == 2):
			return null
		items.append([_index_of(types, it.type), it.name, _grid(it.pos[0]), _grid(it.pos[1]), int(it.get("rot", 0)), it.get("value", false)])
	var wires := []
	for w in d.wires:
		if not (w is Dictionary and w.get("fp") is String and w.get("tp") is String):
			return null
		wires.append([int(w.get("a", -1)), _index_of(pins, w.fp), int(w.get("b", -1)), _index_of(pins, w.tp), w.get("mx")])
	var defs_out := {}
	for n in d.defs:
		var df = d.defs[n]
		if not (df is Dictionary and df.get("parts") is Array and df.get("wires") is Array):
			return null
		var ids := {}
		var parts := []
		for p in df.parts:
			if not (p is Dictionary and p.get("id") is String and p.get("type") is String and p.get("name") is String and p.get("pos") is Array and p.pos.size() == 2):
				return null
			ids[p.id] = parts.size()
			parts.append([_index_of(types, p.type), p.name, _grid(p.pos[0]), _grid(p.pos[1]), int(p.get("rot", 0))])
		var dw := []
		for w in df.wires:
			if not (w is Array and w.size() == 4 and ids.has(w[0]) and ids.has(w[2])):
				return null
			dw.append([ids[w[0]], _index_of(pins, w[1]), ids[w[2]], _index_of(pins, w[3])])
		defs_out[n] = [parts, dw]
	return {"app": d.get("app", CLIP_APP), "v": 2, "t": types, "p": pins, "i": items, "w": wires, "d": defs_out}

## Compact dictionary -> the usual clip dictionary, or null if malformed.
static func _expand(c):
	if not (c is Dictionary and c.get("t") is Array and c.get("p") is Array and c.get("i") is Array and c.get("w") is Array and c.get("d") is Dictionary):
		return null
	var types: Array = c.t
	var pins: Array = c.p
	var ty := func(i) -> String: return str(types[int(i)]) if _is_num(i) and int(i) >= 0 and int(i) < types.size() else "?"
	var pn := func(i) -> String: return str(pins[int(i)]) if _is_num(i) and int(i) >= 0 and int(i) < pins.size() else "?"
	var items := []
	for it in c.i:
		if not (it is Array and it.size() >= 5 and it[1] is String and _is_num(it[2]) and _is_num(it[3])):
			return null
		items.append({"type": ty.call(it[0]), "name": it[1], "rot": int(it[4]), "value": it[5] if it.size() > 5 else false, "pos": [_ungrid(it[2]), _ungrid(it[3])]})
	var wires := []
	for w in c.w:
		if not (w is Array and w.size() == 5):
			return null
		wires.append({"a": w[0], "fp": pn.call(w[1]), "b": w[2], "tp": pn.call(w[3]), "mx": w[4]})
	var defs_out := {}
	for n in c.d:
		var df = c.d[n]
		if not (df is Array and df.size() == 2 and df[0] is Array and df[1] is Array):
			return null
		var parts := []
		for k in df[0].size():
			var p = df[0][k]
			if not (p is Array and p.size() >= 5 and p[1] is String and _is_num(p[2]) and _is_num(p[3])):
				return null
			parts.append({"id": str(k), "type": ty.call(p[0]), "name": p[1], "pos": [_ungrid(p[2]), _ungrid(p[3])], "rot": int(p[4])})
		var dw := []
		for w in df[1]:
			if not (w is Array and w.size() == 4 and _is_num(w[0]) and _is_num(w[2])):
				return null
			dw.append([str(int(w[0])), pn.call(w[1]), str(int(w[2])), pn.call(w[3])])
		defs_out[n] = {"parts": parts, "wires": dw}
	return {"app": c.get("app", CLIP_APP), "version": 1, "items": items, "wires": wires, "defs": defs_out}

## A part's saved level: true/false for a 1-bit source, 0..15 for a hex source.
static func _clip_value(v):
	if v is bool:
		return v
	if v is float or v is int:
		return int(v) & 15
	return false

static func _is_num(v) -> bool:
	return v is float or v is int

static func _valid_def(d) -> bool:
	if not (d is Dictionary and d.get("parts") is Array and d.get("wires") is Array):
		return false
	var ids := {}
	for p in d.parts:
		if not (p is Dictionary and p.get("id") is String and p.get("type") is String and p.get("name") is String \
				and p.get("pos") is Array and p.pos.size() == 2 and _is_num(p.pos[0]) and _is_num(p.pos[1])):
			return false
		if p.has("rot") and not _is_num(p.rot):
			return false
		ids[p.id] = true
	for w in d.wires:
		if not (w is Array and w.size() == 4 and w[0] is String and w[1] is String and w[2] is String and w[3] is String \
				and ids.has(w[0]) and ids.has(w[2])):
			return false
	return true

## Parses clipboard text. Returns {err, clip, defs}; `clip` is empty (and err set) when the text is
## not a circuit of ours. Nothing is added to the library here (see merge_defs).
static func clip_from_text(text: String) -> Dictionary:
	var fail := func(msg: String): return {"err": msg, "clip": {}, "defs": {}}
	var t := unpack(text).strip_edges()
	if t.length() > CLIP_MAX_CHARS or not t.begins_with("{"):
		return fail.call("not a circuit")
	var d = JSON.parse_string(t)
	if not (d is Dictionary and d.get("app") == CLIP_APP and d.get("items") is Array and d.get("wires") is Array):
		return fail.call("not a circuit")
	if d.items.size() > CLIP_MAX_PARTS or d.wires.size() > CLIP_MAX_PARTS * 4:
		return fail.call("circuit too large")
	var items := []
	for it in d.items:
		if not (it is Dictionary and it.get("type") is String and it.get("name") is String and it.get("pos") is Array \
				and it.pos.size() == 2 and _is_num(it.pos[0]) and _is_num(it.pos[1]) and _is_num(it.get("rot", 0))):
			return fail.call("malformed circuit")
		items.append({"type": it.type, "name": it.name, "rot": int(it.get("rot", 0)), "value": _clip_value(it.get("value")),
			"pos": Vector2(it.pos[0], it.pos[1])})
	var legacy := _nand_ready()
	var was_nand := []   # items that were the old built-in NAND
	for it in items:
		was_nand.append(legacy and it.type == "nand")
		if was_nand[-1]:
			it.type = "custom:" + NAND_NAME
	var wires := []
	for w in d.wires:
		if not (w is Dictionary and _is_num(w.get("a")) and _is_num(w.get("b")) and w.get("fp") is String and w.get("tp") is String):
			return fail.call("malformed circuit")
		var a := int(w.a)
		var b := int(w.b)
		if a < 0 or b < 0 or a >= items.size() or b >= items.size():
			return fail.call("malformed circuit")
		var fp: String = NAND_PINS.get(w.fp, w.fp) if was_nand[a] else w.fp
		var tp: String = NAND_PINS.get(w.tp, w.tp) if was_nand[b] else w.tp
		wires.append({"a": a, "fp": fp, "b": b, "tp": tp, "mx": w.mx if _is_num(w.get("mx")) else null})
	var in_defs := {}
	var raw_defs = d.get("defs", {})
	if not raw_defs is Dictionary:
		return fail.call("malformed circuit")
	for n in raw_defs:
		if normalize_name(n) != n or n == "" or not _valid_def(raw_defs[n]):
			return fail.call("malformed circuit")
		in_defs[n] = raw_defs[n]
		migrate_def(in_defs[n])
	return {"err": "", "clip": {"items": items, "wires": wires}, "defs": in_defs}

## Adds the circuits in `incoming` that are not in the library yet (existing names win).
## Everything they refer to must resolve and they must not contain themselves.
## Returns {err, added}; on error nothing is added.
static func merge_defs(incoming: Dictionary) -> Dictionary:
	var added := []
	for n in incoming:
		if not defs.has(n):
			defs[n] = incoming[n]
			added.append(n)
	repair_all()   # a pasted circuit may use older port names than the ones in the library
	var err := ""
	for n in added:
		for p in defs[n].parts:
			var ty: String = p.type
			if ty.begins_with("custom:"):
				if not defs.has(ty.substr(7)):
					err = "'%s' needs a circuit that is missing ('%s')." % [n, ty.substr(7)]
			elif not BUILTIN_TYPES.has(ty) and not extra_scripts.has(ty):
				err = "'%s' contains an unknown part." % n
		if err == "" and _uses(n, n, {}):
			err = "'%s' contains itself." % n
	if err != "":
		for n in added:
			defs.erase(n)
		Log.error("Pasted circuits were refused: " + err)
		return {"err": err, "added": []}
	if not added.is_empty():
		save_defs()
	return {"err": "", "added": added}

# ---------- keeping saved circuits consistent when ports are renamed ----------

## The pins a part type has, by kind: {in: [...], out: [...], any: [...]}.
static func pins_of_type(type: String) -> Dictionary:
	match type:
		"source", "hexsource": return {"in": [], "out": ["out"], "any": []}
		"output", "hexoutput": return {"in": ["in"], "out": [], "any": []}
		"hex2bin": return {"in": ["in"], "out": ["b0", "b1", "b2", "b3"], "any": []}
		"bin2hex": return {"in": ["b0", "b1", "b2", "b3"], "out": ["out"], "any": []}
		"on", "off": return {"in": [], "out": ["out"], "any": []}
		"ntrans", "ptrans": return {"in": ["g"], "out": [], "any": ["a", "b"]}
		"nand": return {"in": ["a", "b"], "out": ["out"], "any": []}
		"junction": return {"in": [], "out": [], "any": ["io"]}
		"note": return {"in": [], "out": [], "any": []}
	var r := {"in": [], "out": [], "any": []}
	if type.begins_with("custom:") and defs.has(type.substr(7)):
		for p in defs[type.substr(7)].parts:
			if is_in_type(p.type):
				if not r["in"].has("i_" + p.name):
					r["in"].append("i_" + p.name)
			elif is_out_type(p.type):
				r["out"].append("o_" + p.name)
	return r

## Wires inside saved circuits name pins by label ("i_S2"). If a circuit's source/output was
## renamed, wires to its old name dangle. When a part has exactly as many unused ports of that kind
## as dangling names, the names are matched in order (a lone one is unambiguous; several are a best
## guess); anything left over is dropped. Returns 1 if the circuit was changed, else 0.
static func repair_def(def_name: String) -> int:
	var d: Dictionary = defs[def_name]
	var by_id := {}
	for p in d.parts:
		by_id[p.id] = p
	var before := JSON.stringify(d.wires)
	var valid := func(ps: Dictionary, pin: String) -> bool:
		return ps.in.has(pin) or ps.out.has(pin) or ps.any.has(pin)
	var used := {}      # "part|pin" of ports some wire already uses
	var missing := {}   # "part|kind" -> dangling names, in order of appearance
	for w in d.wires:
		for side in [[0, 1], [2, 3]]:
			var id: String = w[side[0]]
			var pin: String = w[side[1]]
			if not by_id.has(id):
				continue
			var ps := pins_of_type(by_id[id].type)
			if valid.call(ps, pin):
				used[id + "|" + pin] = true
			elif pin.begins_with("i_") or pin.begins_with("o_"):
				var k: String = id + "|" + pin.left(2)
				if not missing.has(k):
					missing[k] = []
				if not missing[k].has(pin):
					missing[k].append(pin)
	var remap := {}   # "part|old pin" -> new pin
	for k in missing:
		var id: String = k.get_slice("|", 0)
		var ps := pins_of_type(by_id[id].type)
		var pool: Array = ps.in if k.ends_with("|i_") else ps.out
		var free := pool.filter(func(c): return not used.has(id + "|" + c))
		var names: Array = missing[k].duplicate()
		names.sort_custom(func(x, y): return String(x).naturalnocasecmp_to(String(y)) < 0)
		if names.size() == free.size():
			for i in names.size():
				remap[id + "|" + names[i]] = free[i]
				Log.warn("In '%s': port '%s' of part '%s' (%s) no longer exists; its wires now use '%s'%s." % [
					def_name, names[i], by_id[id].name, by_id[id].type.substr(7), free[i],
					" (matched by order, please check)" if names.size() > 1 else ""])
	var keep := []
	for w in d.wires:
		var ok := true
		for side in [[0, 1], [2, 3]]:
			var id: String = w[side[0]]
			var pin: String = w[side[1]]
			if not by_id.has(id):
				ok = false
				continue
			if valid.call(pins_of_type(by_id[id].type), pin):
				continue
			if remap.has(id + "|" + pin):
				w[side[1]] = remap[id + "|" + pin]
			else:
				ok = false
				Log.warn("In '%s': dropped a wire to port '%s' of part '%s' (%s): it no longer exists and could not be matched." % [
					def_name, pin, by_id[id].name, by_id[id].type.substr(7)])
		if ok:
			keep.append(w)
	d.wires = keep
	return 0 if JSON.stringify(d.wires) == before else 1

## Repairs every saved circuit. Returns how many circuits were changed.
static func repair_all() -> int:
	var total := 0
	for n in defs:
		total += repair_def(n)
	return total

## Ports (as pin names) a circuit saved from `comps` would have.
static func ports_of_parts(comps: Array) -> Dictionary:
	var ins := []
	var outs := []
	for c in comps:
		if is_in_type(c.type_id):
			if not ins.has("i_" + c.label_name):
				ins.append("i_" + c.label_name)
		elif is_out_type(c.type_id):
			outs.append("o_" + c.label_name)
	return {"in": ins, "out": outs}

## How saving `comps` over the existing circuit `def_name` changes its ports: {removed, added}.
static func port_diff(def_name: String, comps: Array) -> Dictionary:
	var old := {"in": [], "out": []}
	if defs.has(def_name):
		for p in defs[def_name].parts:
			if is_in_type(p.type):
				if not old["in"].has("i_" + p.name):
					old["in"].append("i_" + p.name)
			elif is_out_type(p.type):
				old["out"].append("o_" + p.name)
	var new := ports_of_parts(comps)
	var removed := []
	var added := []
	for k in ["in", "out"]:
		for n in old[k]:
			if not new[k].has(n):
				removed.append(n)
		for n in new[k]:
			if not old[k].has(n):
				added.append(n)
	return {"removed": removed, "added": added}

## Saved circuits that contain `def_name` directly.
static func users_of(def_name: String) -> Array:
	var out := []
	for n in defs:
		if n == def_name:
			continue
		for p in defs[n].parts:
			if p.type == "custom:" + def_name:
				out.append(n)
				break
	return out
