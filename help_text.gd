extends RefCounted
## The text of the Help panel (the "i" button). Written for people new to the simulator:
## a short hands-on tutorial first, then reference pages that are quick to scan.
## BBCode: [b] bold, [color=...], [font_size=...].

const TITLE := "[font_size=20][b]%s[/b][/font_size]"
const STEP := "[color=#7fd0ff][b]%s[/b][/color]"
const KEY := "[color=#ffd166][b]%s[/b][/color]"

static func h(text: String) -> String:
	return "\n" + TITLE % text + "\n"

static func step(n: int, title: String) -> String:
	return "\n" + STEP % ("Step %d. %s" % [n, title]) + "\n"

static func key(k: String) -> String:
	return KEY % k

## [[tab name, bbcode text], ...] in display order.
static func pages() -> Array:
	return [["Start here", _start()], ["Controls", _controls()], ["Parts", _parts()], ["Wires", _wires()], ["Tips", _tips()]]

static func _start() -> String:
	return TITLE % "Build your first circuit" + "\nIn about two minutes you will build a NOT gate from two transistors, test it, and save it as a reusable part.\n" \
		+ step(1, "Place the parts") \
		+ "Open the [b]IO[/b] folder (top left) and drag out an [b]Input pin[/b], an [b]Output pin[/b], [b]ON[/b] and [b]OFF[/b]. Then drag a [b]P-transistor[/b] and an [b]N-transistor[/b] from the palette.\n" \
		+ step(2, "Connect them") \
		+ "Drag from a pin to another pin. Blue arrowheads are inputs, orange dots are outputs or switch terminals. Wire ON to the top of the P-transistor, the bottom of the P-transistor to the top of the N-transistor, and the bottom of the N-transistor to OFF. Wire the Input pin to the [b]gate[/b] (left pin) of [b]both[/b] transistors. Drag from the wire between the transistors to the Output pin.\n" \
		+ step(3, "Run it") \
		+ "Click the input to flip it between 0 and 1. The output lamp turns on and off the other way round: that is a NOT gate. A transistor takes one tick to react (see Pause, Step and the speed slider at the bottom).\n" \
		+ step(4, "Save it as a part") \
		+ "Select the parts (drag a rectangle on empty space), press [b]Save as component[/b] and name it [b]gates/NOT[/b]. The slash makes a folder. Inputs become the part's inputs and output pins become its outputs, named after their labels (right-click a name above a part to rename it).\n" \
		+ step(5, "Reuse it") \
		+ "Your part is now in the palette: drag [b]gates/NOT[/b] onto the grid like any other part. Add a second P and a second N to make a NAND, then AND, OR, XOR and so on. Everything else in the simulator is built the same way.\n" \
		+ h("Where to go next") \
		+ "[b]Controls[/b]: mouse and keys.   [b]Parts[/b]: what each part does.   [b]Wires[/b]: how nets work and hex wires.   [b]Tips[/b]: sharing, timing and pitfalls.\n" \
		+ "Try a challenge: make a [b]latch[/b] from two cross-coupled NANDs, then a one-bit memory (a latch that only changes while a Write input is 1).\n"

static func _controls() -> String:
	return TITLE % "Mouse" + "\n" \
		+ "• [b]Click[/b] a part to select it; click a source or hex input to change its value.\n" \
		+ "• [b]Drag[/b] a part to move it (the whole selection moves together). Drag from a pin to draw a wire.\n" \
		+ "• [b]Drag on empty space[/b] for a selection rectangle; add " + key("Ctrl") + " to add to the selection. " + key("Ctrl") + "+click toggles one part.\n" \
		+ "• [b]Right-click a name[/b] above a part to rename it. [b]Double-click a note[/b] to edit its text.\n" \
		+ "• [b]Wheel[/b] zooms. [b]Middle or right drag[/b] pans (there are no keyboard pan keys).\n" \
		+ "• [b]Drop on the palette[/b] to delete what you are dragging.\n" \
		+ h("Keyboard") \
		+ key("Delete") + " / " + key("Backspace") + "  delete the selection\n" \
		+ key("D") + "  duplicate     " + key("R") + "  rotate     " + key("E") + "  decompose a saved part back into its gates\n" \
		+ key("W") + "  wire mode (draw wires from anywhere); " + key("Esc") + " leaves it. Holding " + key("Shift") + " does the same temporarily\n" \
		+ key("Ctrl+Z") + " undo     " + key("Ctrl+Y") + " or " + key("Ctrl+Shift+Z") + " redo\n" \
		+ key("Ctrl+C") + " copy    " + key("Ctrl+X") + " cut    " + key("Ctrl+V") + " paste at the mouse\n" \
		+ key("`") + "  open or close the Console\n" \
		+ h("Bottom bar") \
		+ "[b]Pause / Step / Reset[/b] control the clock; the slider sets ticks per second. [b]Undo / Redo[/b]. [b]Save as component[/b]. [b]Clear[/b] empties the grid. [b]Console[/b] shows errors and warnings."

static func _parts() -> String:
	return TITLE % "Inputs and outputs (IO folder)" + "\n" \
		+ "• [b]Input pin[/b]: a 1-bit input. Click to flip 0 / 1.\n" \
		+ "• [b]Output pin[/b]: a 1-bit lamp that shows the level on its wire.\n" \
		+ "• [b]Hex input[/b]: a 4-bit input. Click to count 0, 1 ... F. [b]Hex output[/b]: shows the digit 0-F.\n" \
		+ "• [b]Hex to Binary[/b]: one hex wire in, four 1-bit outputs b0-b3 (b0 is the least significant bit). [b]Binary to Hex[/b] does the reverse. Neither adds delay.\n" \
		+ h("Logic and notes") \
		+ "• There is no built-in gate: build NAND from transistors (two P in parallel from ON, two N in series to OFF) and save it.\n" \
		+ "• [b]ON / OFF[/b] (IO folder): rails that always drive 1 / 0.\n" \
		+ "• [b]N-transistor / P-transistor[/b]: a switch. Its top and bottom pins are joined while it conducts: an N when its gate is 1, a P when its gate is 0 (one tick after the gate changes). Pull a wire up through P-transistors from ON and down through N-transistors to OFF to build gates from scratch. If both rails get joined the wire turns red (a short); a wire nothing drives keeps its last level.\n" \
		+ "• [b]Note[/b]: a sticky note for the grid (several lines). It has no pins and does not affect the simulation.\n" \
		+ h("Saved components") \
		+ "Parts you saved appear below the Wire button. A [b]/[/b] in a name makes folders; click a folder to open its menu to the right.\n" \
		+ "• [b]Drag[/b] one out onto the grid to place it. Drag up or down inside the list to reorder.\n" \
		+ "• [b]Right-click[/b] the name above a part, or a palette entry or folder, to rename it (Enter confirms, Esc cancels; a path with / moves it).\n" \
		+ "• Inputs that share a name become [b]one input[/b] on the saved component, feeding all of them. Output names must be unique.\n" \
		+ "• [b]x[/b] removes it from the list (copies on the grid keep working).\n" \
		+ "• [b]Save as component[/b] saves the [b]selected[/b] parts. With nothing selected it saves everything and warns you first. Saving under an existing name replaces it (copies already on the grid keep their old insides until you reload).\n" \
		+ "• If a new version changes the ports (you renamed or added a source or output), the dialog and a warning list which circuits use it, and their wires are re-pointed where that is unambiguous."

static func _wires() -> String:
	return TITLE % "How wires work" + "\n" \
		+ "Wires have no direction. Everything joined by wires and junctions is one [b]net[/b], and its level is whatever the outputs on it drive. Several outputs may share a net: if they agree that is the level, and if they disagree the wire turns [color=#ff5a5a]red[/color] and reads 0 (a short). A net that nothing drives keeps the level it had last (0 at the start).\n" \
		+ h("Drawing") \
		+ "• Drag from a pin to another pin.\n" \
		+ "• Release on [b]empty space[/b] to end the wire in a junction; release on [b]another wire[/b] to attach to it (the wire is split by a junction).\n" \
		+ "• To start from nothing, from a junction or from the middle of a wire, hold " + key("Shift") + " or switch on [b]Wire[/b] mode (" + key("W") + ").\n" \
		+ "• While you drag, what you would attach to lights up: [color=#66ff99]green ring[/color] a pin, [color=#66ff99]green wire + dot[/color] a wire, [color=#99bbff]blue ring[/color] a new junction, [color=#ff5a5a]red[/color] refused.\n" \
		+ h("1-bit wires and hex wires") \
		+ "A normal wire carries one bit (grey, green when 1). A [color=#bf8cff]hex wire[/color] carries four bits (a digit 0-F) and is purple and thicker; its pins have a ring. A hex pin can only be joined to hex pins, and a 1-bit pin only to 1-bit pins. Use [b]Hex to Binary[/b] and [b]Binary to Hex[/b] to cross over. Junctions simply take the width of the wire they sit on.\n" \
		+ "Hex inputs and outputs inside a saved component become hex ports on it."

static func _tips() -> String:
	return TITLE % "Time" + "\n" \
		+ "• Every NAND (and every transistor) takes [b]one tick[/b] to react. That delay is what lets feedback loops such as latches hold a value.\n" \
		+ "• A saved component reacts within a single tick however deep it is inside (it \"compresses\"). Decompose it ([b]E[/b]) to get the real gates and their delays back. Build edge detectors and pulse generators on the grid, not inside saved parts.\n" \
		+ "• A circuit that can never settle (a clock) advances one gate delay per tick.\n" \
		+ h("Sharing circuits") \
		+ "• [b]Copy[/b] (Ctrl+C) puts the selection on the system clipboard as a short text beginning [b]esim1:[/b]. Paste it into a file or another tab, and paste it back with Ctrl+V. The saved parts it uses come along; existing parts with the same name are never overwritten.\n" \
		+ h("When something looks wrong") \
		+ "• Open the [b]Console[/b] (bottom bar or `): errors and warnings with a trace, with [b]Copy all[/b]. The button turns red when a new error arrives.\n" \
		+ "• A level-sensitive latch changes while its enable is 1: use a master/slave pair when the output feeds back into its own input.\n" \
		+ "• After re-saving a part that other circuits use, reload the page to see them all use the new version.\n" \
		+ "• Wires that no longer match a part's ports are ignored, never fatal; the Console says which."
