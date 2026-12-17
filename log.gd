extends RefCounted
## The console's log. Everything that goes wrong (or deserves a heads-up) is recorded here with a
## trace, so the Console panel can show it and you can copy it. In the browser, engine and script
## errors are collected from the page's JavaScript console as well (see main.gd).

const MAX_ENTRIES := 500

static var entries: Array = []   # [{time, level, msg, trace, count}]
static var version := 0          # bumped on every change, so the UI knows when to redraw
static var unseen_errors := 0    # errors since the console was last opened
static var clock := ""           # extra context shown with every entry (the tick), set by main

static func info(msg: String, trace := "") -> void:
	_add("info", msg, trace)

static func warn(msg: String, trace := "") -> void:
	_add("warn", msg, trace)

static func error(msg: String, trace := "") -> void:
	_add("error", msg, trace)

static func _add(level: String, msg: String, trace: String) -> void:
	if trace == "":
		trace = _stack_text()
	# the same message again right away is counted, not repeated
	if not entries.is_empty():
		var last: Dictionary = entries[-1]
		if last.level == level and last.msg == msg and last.trace == trace:
			last.count += 1
			version += 1
			if level == "error":
				unseen_errors += 1
			return
	entries.append({"time": Time.get_time_string_from_system(), "tick": clock, "level": level, "msg": msg, "trace": trace, "count": 1})
	if entries.size() > MAX_ENTRIES:
		entries.pop_front()
	version += 1
	if level == "error":
		unseen_errors += 1

## The GDScript call stack, skipping this file. (Empty in release exports, which have no stack.)
static func _stack_text() -> String:
	var lines := []
	for f in get_stack():
		if String(f.source).ends_with("log.gd"):
			continue
		lines.append("    at %s (%s:%d)" % [f.function, f.source, f.line])
	return "\n".join(lines)

static func clear() -> void:
	entries = []
	unseen_errors = 0
	version += 1

## The whole log as plain text, for the console and for copying.
static func text() -> String:
	var out := PackedStringArray()
	for e in entries:
		var head := "[%s%s] %s  %s" % [e.time, (" " + e.tick) if e.tick != "" else "", String(e.level).to_upper(), e.msg]
		if e.count > 1:
			head += "  (x%d)" % e.count
		out.append(head)
		if e.trace != "":
			out.append(e.trace)
	return "\n".join(out)

static func count_level(level: String) -> int:
	var n := 0
	for e in entries:
		if e.level == level:
			n += e.count
	return n

## Entries reported by the browser's JavaScript console: a JSON array of {l: level, m: message, s: stack}.
## Only real problems are kept (engine/script errors and warnings), not ordinary engine chatter.
## Returns how many entries were added.
static func ingest_json(text: String) -> int:
	var data = JSON.parse_string(text)
	if not data is Array:
		return 0
	var added := 0
	for it in data:
		if not (it is Dictionary and it.get("m") is String):
			continue
		var msg: String = it.m
		var level := "error" if it.get("l") == "error" else "warn"
		var up := msg.to_upper()
		if up.contains("SCRIPT ERROR") or up.contains("ERROR:") or up.contains("UNCAUGHT") or up.contains("EXCEPTION"):
			level = "error"
		elif not (up.contains("WARNING") or level == "error"):
			continue   # ordinary engine output
		var stack: String = String(it.get("s", ""))
		# the JavaScript stack of the console call itself is noise; keep it only for real JS errors
		var trace := ""
		if msg.contains("\n"):
			var parts := msg.split("\n", false)
			msg = parts[0]
			trace = "\n".join(parts.slice(1))
		elif it.get("k") == "js" and stack != "":
			trace = stack
		_add(level, "[browser] " + msg, trace if trace != "" else "    (no trace available)")
		added += 1
	return added
