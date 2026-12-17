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
