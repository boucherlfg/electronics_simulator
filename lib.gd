extends RefCounted
## Part factory and storage for saved (custom) components.

const SourceScript := preload("res://source.gd")
const OutputScript := preload("res://output.gd")
const NandScript := preload("res://nand.gd")
const CustomScript := preload("res://custom.gd")
const JunctionScript := preload("res://junction.gd")
static var save_path := "user://components.json"   # overridable for tests

static var defs := {}   # name -> {parts: [...], wires: [...]}

static func make(type: String) -> Node2D:
	var n: Node2D = null
	match type:
		"source": n = SourceScript.new()
		"output": n = OutputScript.new()
		"nand": n = NandScript.new()
		"junction": n = JunctionScript.new()
		_:
			if type.begins_with("custom:") and defs.has(type.substr(7)):
				n = CustomScript.new()
				n.setup(type.substr(7), defs[type.substr(7)], make)
	if n != null:
		n.set("type_id", type)
	return n

static func prefix(type: String) -> String:
	match type:
		"source": return "S"
		"output": return "O"
		"nand": return "N"
		"junction": return "J"
	return "U"

static func load_defs() -> void:
	if FileAccess.file_exists(save_path):
		var f := FileAccess.open(save_path, FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			defs = d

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
	var ins := {}
	var outs := {}
	for c in comps:
		var seen: Dictionary = ins if c.type_id == "source" else (outs if c.type_id == "output" else {})
		if c.type_id == "source" or c.type_id == "output":
			if c.label_name == "":
				return "Every source and output needs a name."
			if seen.has(c.label_name):
				return "Source/output names must be unique ('%s')." % c.label_name
			seen[c.label_name] = true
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
const BUILTIN_TYPES := ["source", "output", "nand", "junction"]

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

const PACK_PREFIX := "esim1:"

## Compact form for the clipboard: the JSON text deflated, then base64. Much smaller than the JSON.
static func pack(json_text: String) -> String:
	var raw := json_text.to_utf8_buffer()
	return PACK_PREFIX + Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))

## The JSON text inside a packed string; text that is not packed is returned unchanged.
static func unpack(text: String) -> String:
	var t := text.strip_edges()
	if not t.begins_with(PACK_PREFIX):
		return text
	var packed := Marshalls.base64_to_raw(t.substr(PACK_PREFIX.length()))
	if packed.is_empty() or t.length() > CLIP_MAX_CHARS:
		return ""
	var raw := packed.decompress_dynamic(CLIP_MAX_CHARS, FileAccess.COMPRESSION_DEFLATE)   # capped: no zip bombs
	return raw.get_string_from_utf8()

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
		items.append({"type": it.type, "name": it.name, "rot": int(it.get("rot", 0)), "value": it.get("value") == true,
			"pos": Vector2(it.pos[0], it.pos[1])})
	var wires := []
	for w in d.wires:
		if not (w is Dictionary and _is_num(w.get("a")) and _is_num(w.get("b")) and w.get("fp") is String and w.get("tp") is String):
			return fail.call("malformed circuit")
		var a := int(w.a)
		var b := int(w.b)
		if a < 0 or b < 0 or a >= items.size() or b >= items.size():
			return fail.call("malformed circuit")
		wires.append({"a": a, "fp": w.fp, "b": b, "tp": w.tp, "mx": w.mx if _is_num(w.get("mx")) else null})
	var in_defs := {}
	var raw_defs = d.get("defs", {})
	if not raw_defs is Dictionary:
		return fail.call("malformed circuit")
	for n in raw_defs:
		if normalize_name(n) != n or n == "" or not _valid_def(raw_defs[n]):
			return fail.call("malformed circuit")
		in_defs[n] = raw_defs[n]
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
	var err := ""
	for n in added:
		for p in defs[n].parts:
			var ty: String = p.type
			if ty.begins_with("custom:"):
				if not defs.has(ty.substr(7)):
					err = "'%s' needs a circuit that is missing ('%s')." % [n, ty.substr(7)]
			elif not BUILTIN_TYPES.has(ty):
				err = "'%s' contains an unknown part." % n
		if err == "" and _uses(n, n, {}):
			err = "'%s' contains itself." % n
	if err != "":
		for n in added:
			defs.erase(n)
		return {"err": err, "added": []}
	if not added.is_empty():
		save_defs()
	return {"err": "", "added": added}
