extends RefCounted
## Part factory and storage for saved (custom) components.

const SourceScript := preload("res://source.gd")
const OutputScript := preload("res://output.gd")
const NandScript := preload("res://nand.gd")
const CustomScript := preload("res://custom.gd")
static var save_path := "user://components.json"   # overridable for tests

static var defs := {}   # name -> {parts: [...], wires: [...]}

static func make(type: String) -> Node2D:
	var n: Node2D = null
	match type:
		"source": n = SourceScript.new()
		"output": n = OutputScript.new()
		"nand": n = NandScript.new()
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
	if defs.has(def_name):
		return "A component named '%s' already exists." % def_name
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

## Moves a saved component up (-1) or down (+1) in the list. Returns true if the order changed.
static func move_def(def_name: String, direction: int) -> bool:
	var names := defs.keys()
	var i := names.find(def_name)
	var j := i + direction
	if i < 0 or j < 0 or j >= names.size():
		return false
	names[i] = names[j]
	names[j] = def_name
	var reordered := {}
	for n in names:
		reordered[n] = defs[n]
	defs = reordered
	save_defs()
	return true
