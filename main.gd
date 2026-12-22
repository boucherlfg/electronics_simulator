extends Node2D

const Lib := preload("res://lib.gd")
const Log := preload("res://log.gd")
const HelpText := preload("res://help_text.gd")
const Mobile := preload("res://mobile.gd")
const CELL := 20.0
const CLICK_SLOP := 4.0   # screen px of movement still counted as a click

var _palette: Control
var _palette_box: VBoxContainer
var _custom_box: VBoxContainer       # saved components (folders and items)
var _open_folders := {}              # folder path -> true while expanded
var _pal_type := ""          # palette button currently held down
var _pal_row: Control = null   # its row, for saved components
var _pal_reordered := false
var _save_dialog: Control
var _console: Control
var _console_text: TextEdit
var _console_btn: Button
var _console_version := -1
var _last_error_toast := -100000
var _poll_acc := 0.0
var _wires: Node2D
var _sim_refresh: Callable
const PIN_RADIUS := 10.0
var _dragged: Node2D = null
var _sel: Array = []          # selected components
var _boxing := false          # rubber-band selection in progress
var _box_add := false
var _box_start := Vector2.ZERO
var _box_screen := Vector2.ZERO
var _overlay: Node2D
var _wire_mode := false          # plain drags draw wires instead of selecting
var _io_box: Control
var _help_panel: Control
var _save_scope: Label
var _io_flyout: Control
var _flyouts: Array = []   # [{panel, header}] of every folder menu
var _wire_btn: Button
var _split_backup: Dictionary = {}   # when a wire was started from the middle of another wire
var _wire_origin_junction: Node2D = null   # junction created by Shift+press for the wire being drawn
var _hist: Array = []        # undo history: [{key, full}] (JSON strings)
var _hist_i := 0
var _next_uid := 1
var _undo_btn: Button
var _redo_btn: Button
const HISTORY_LIMIT := 100
var _grab_offset := Vector2.ZERO
var _press_screen := Vector2.ZERO
var _moved := false
var _is_new := false
var _counters := {}
var _edit: Control = null
var _editing: Node2D = null
var _hint_key := ""                 # the pin the wire being drawn is over (for the tick when it changes)
var _pending_folder := ""            # a folder tapped in the parts list, opened on the next frame
var _edit_cb: Callable = Callable()   # touch: what to do with the text of the top bar when it is finished
var _web_edit: Callable = Callable()   # touch in the browser: what to do with the text typed in the page's own box
var _edit_wrap: Control = null     # touch: the bar holding the text box and its Done button
var _mobile := false             # touch layout (phones and tablets)
var _select_mode := false        # touch: a drag on empty space draws a selection rectangle instead of panning
var _panning := false            # touch: one finger is dragging the empty grid
var _lp_comp: Node2D = null      # touch: part being held for a long press (rename)
var _lp_start := 0
const IconButton := preload("res://icon_button.gd")
var _select_btn: Button = null
var _tb_wire: Button = null
var _parts_btn: Button = null
var _edit_btns: Dictionary = {}
var _info_panel: Control = null
var _sim_panel: Control = null
var _edit_grid: GridContainer = null
const LONG_PRESS_MS := 550

func _ready() -> void:
	_mobile = Mobile.active()
	if _mobile:
		Mobile.apply_scale(get_window())
		get_window().size_changed.connect(func():   # turning the phone: pick the matching layout
			Mobile.apply_scale(get_window())
			_relayout_mobile.call_deferred())
	_wires = Node2D.new()
	_wires.set_script(preload("res://wires.gd"))
	add_child(_wires)
	if _mobile:
		_wires.touch_scale = 2.2
	_overlay = Node2D.new()
	_overlay.set_script(preload("res://overlay.gd"))
	add_child(_overlay)
	Lib.load_defs()
	_build_palette()
	_build_info()
	_build_sim_bar()
	_build_save_dialog()
	_build_console()
	_hook_browser_console()
	_hist = [_snapshot_entry()]
	_hist_i = 0

func _build_palette() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(10, 10)
	$UI.add_child(panel)
	_palette = panel
	_palette_box = VBoxContainer.new()
	if _mobile:
		var sc := ScrollContainer.new()   # taller than the screen: scroll inside a fixed-height list
		sc.name = "PaletteScroll"
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		panel.add_child(sc)
		_palette_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(_palette_box)
	else:
		panel.add_child(_palette_box)
	_build_io_folder()
	_add_palette_button("N-transistor", "ntrans", "A switch: joins its top and bottom pins while the gate is 1 (one tick after it changes). Drag out onto the grid to place it")
	_add_palette_button("P-transistor", "ptrans", "A switch: joins its top and bottom pins while the gate is 0 (one tick after it changes). Drag out onto the grid to place it")
	_add_palette_button("Note", "note")
	_wire_btn = Button.new()
	_wire_btn.text = "Wire (click to toggle)"
	_wire_btn.toggle_mode = true
	_wire_btn.tooltip_text = "Wire mode (W): drag on empty space or on a wire to draw a wire. Esc leaves it."
	_wire_btn.focus_mode = Control.FOCUS_NONE
	_wire_btn.visible = not _mobile   # touch has the Wire icon
	_style_button(_wire_btn)
	_wire_btn.toggled.connect(_set_wire_mode)
	_palette_box.add_child(_wire_btn)
	_custom_box = VBoxContainer.new()
	_palette_box.add_child(_custom_box)
	_rebuild_custom_palette()

func _style_button(b: Button, compact := false) -> void:
	for state in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.18, 0.2, 0.25)
		if state == "hover":
			sb.bg_color = Color(0.26, 0.29, 0.36)
		elif state == "pressed":
			sb.bg_color = Color(0.12, 0.13, 0.17)
		sb.border_color = Color(1.0, 0.2, 0.2)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 8.0 if (_mobile and compact) else 10.0
		sb.content_margin_right = 8.0 if (_mobile and compact) else 10.0
		var pad := 9.0 if compact else 12.0   # compact: the parts list
		sb.content_margin_top = pad if _mobile else 4.0
		sb.content_margin_bottom = pad if _mobile else 4.0
		b.add_theme_stylebox_override(state, sb)

func _build_info() -> void:
	var panel := PanelContainer.new()
	panel.visible = false
	$UI.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = -10.0
	panel.offset_right = -10.0
	panel.offset_top = 52.0
	# while the help is open, the mouse wheel scrolls it instead of zooming the grid behind it
	_help_panel = panel
	panel.visibility_changed.connect(_update_zoom_lock)
	var tabs := TabContainer.new()
	tabs.name = "HelpTabs"
	panel.add_child(tabs)
	for page in HelpText.pages():
		var rt := RichTextLabel.new()
		rt.name = page[0]
		rt.bbcode_enabled = true
		rt.text = page[1]
		rt.scroll_active = true
		rt.selection_enabled = true
		rt.focus_mode = Control.FOCUS_NONE
		tabs.add_child(rt)
	# fit the window: as wide as is useful, scrolling inside each page when it is taller than the window
	var fit := func():
		var vp := get_viewport().get_visible_rect().size
		tabs.custom_minimum_size = Vector2(clampf(vp.x - 40.0, 240.0, 640.0), clampf(vp.y - 140.0, 160.0, 600.0))
		if _mobile:
			_relayout_mobile.call_deferred()
	fit.call()
	get_viewport().size_changed.connect(fit)
	_info_panel = panel
	if _mobile:
		return   # placed and sized by _relayout_mobile; opened from the menu
	var btn := Button.new()
	btn.text = "i"
	btn.focus_mode = Control.FOCUS_NONE
	_style_button(btn)
	btn.custom_minimum_size = Vector2(32, 32)
	$UI.add_child(btn)
	btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn.offset_left = -42.0
	btn.offset_right = -10.0
	btn.offset_top = 10.0
	btn.offset_bottom = 42.0
	btn.pressed.connect(func(): panel.visible = not panel.visible)

func _build_sim_bar() -> void:
	if _mobile:
		_build_mobile_ui()
		return
	var panel := PanelContainer.new()
	$UI.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 10.0
	panel.offset_top = -10.0
	panel.offset_bottom = -10.0
	var row := HBoxContainer.new()
	panel.add_child(row)

	var run := Button.new()
	run.text = "Pause"
	run.focus_mode = Control.FOCUS_NONE
	_style_button(run)
	row.add_child(run)
	var step := Button.new()
	step.text = "Step"
	step.focus_mode = Control.FOCUS_NONE
	_style_button(step)
	row.add_child(step)
	var reset := Button.new()
	reset.text = "Reset"
	reset.focus_mode = Control.FOCUS_NONE
	_style_button(reset)
	row.add_child(reset)

	_undo_btn = Button.new()
	_undo_btn.text = "Undo"
	_undo_btn.focus_mode = Control.FOCUS_NONE
	_style_button(_undo_btn)
	_undo_btn.pressed.connect(_undo)
	row.add_child(_undo_btn)
	_redo_btn = Button.new()
	_redo_btn.text = "Redo"
	_redo_btn.focus_mode = Control.FOCUS_NONE
	_style_button(_redo_btn)
	_redo_btn.pressed.connect(_redo)
	row.add_child(_redo_btn)
	var save := Button.new()
	save.text = "Save as component"
	save.focus_mode = Control.FOCUS_NONE
	_style_button(save)
	row.add_child(save)
	var clear := Button.new()
	clear.text = "Clear"
	clear.focus_mode = Control.FOCUS_NONE
	_style_button(clear)
	row.add_child(clear)
	_console_btn = Button.new()
	_console_btn.text = "Console"
	_console_btn.tooltip_text = "Show or hide the console: errors and warnings you can copy (key: `)"
	_console_btn.focus_mode = Control.FOCUS_NONE
	_style_button(_console_btn)
	_console_btn.pressed.connect(_toggle_console)
	row.add_child(_console_btn)
	save.pressed.connect(func():
		_update_save_scope()
		_save_dialog.visible = true
		_save_dialog.find_child("NameEdit", true, false).grab_focus())
	clear.pressed.connect(_clear_grid)

	var speed := HSlider.new()
	speed.min_value = 0.5
	speed.max_value = 30.0
	speed.step = 0.5
	speed.value = _wires.rate
	speed.custom_minimum_size = Vector2(120, 0)
	speed.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed.focus_mode = Control.FOCUS_NONE
	row.add_child(speed)
	var info := Label.new()
	row.add_child(info)

	var refresh := func():
		info.text = " %.1f ticks/s   tick %d" % [_wires.rate, _wires.tick]
		run.text = "Pause" if _wires.running else "Run"
	run.pressed.connect(func():
		_wires.running = not _wires.running
		refresh.call())
	step.pressed.connect(func():
		_wires.running = false
		_wires.step()
		refresh.call())
	reset.pressed.connect(func():
		_wires.reset_sim()
		refresh.call())
	speed.value_changed.connect(func(v):
		_wires.rate = v
		refresh.call())
	_sim_refresh = refresh
	refresh.call()

## Touch layout: icon buttons only. Simulation along the bottom, Parts/Select/Wire at the top left,
## editing actions down the right edge, Save/Clear/Console behind the menu button.
func _icon(parent: Node, kind: String, title: String, on_tap: Callable) -> Button:
	var b: Button = IconButton.new()
	b.kind = kind
	b.title = title
	b.tooltip_text = title
	parent.add_child(b)
	b.tap.connect(on_tap)
	b.held.connect(func(): _toast(title, Color(0.8, 0.9, 1.0), false))
	return b

func _build_mobile_ui() -> void:
	# simulation: bottom row
	var panel := PanelContainer.new()
	$UI.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.anchor_right = 1.0
	panel.offset_left = 6.0
	panel.offset_right = -6.0
	panel.offset_top = -6.0
	panel.offset_bottom = -6.0
	_sim_panel = panel
	var row := HFlowContainer.new()   # wraps onto a second line on a narrow (upright) phone
	row.add_theme_constant_override("h_separation", 4)
	row.add_theme_constant_override("v_separation", 4)
	panel.add_child(row)
	var run := _icon(row, "pause", "Run / Pause", func(): pass)
	var step := _icon(row, "step", "Step", func(): pass)
	var reset := _icon(row, "reset", "Reset", func(): pass)
	_undo_btn = _icon(row, "undo", "Undo", _undo)
	_redo_btn = _icon(row, "redo", "Redo", _redo)
	var speed := HSlider.new()
	speed.min_value = 0.5
	speed.max_value = 30.0
	speed.step = 0.5
	speed.value = _wires.rate
	speed.custom_minimum_size = Vector2(110, 40)
	speed.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed.focus_mode = Control.FOCUS_NONE
	row.add_child(speed)
	var info := Label.new()
	row.add_child(info)
	var refresh := func():
		info.text = " %.1f/s  t%d" % [_wires.rate, _wires.tick]
		run.kind = "pause" if _wires.running else "play"
	run.tap.connect(func():
		_wires.running = not _wires.running
		refresh.call())
	step.tap.connect(func():
		_wires.running = false
		_wires.step()
		refresh.call())
	reset.tap.connect(func():
		_wires.reset_sim()
		refresh.call())
	speed.value_changed.connect(func(v):
		_wires.rate = v
		refresh.call())
	_sim_refresh = refresh
	refresh.call()

	# tools: top left (the parts list opens to their right)
	var tools := VBoxContainer.new()
	tools.add_theme_constant_override("separation", 6)
	$UI.add_child(tools)
	tools.position = Vector2(6, 6)
	_parts_btn = _icon(tools, "parts", "Parts", func():
		_parts_btn.active = not _parts_btn.active
		_palette.visible = _parts_btn.active)
	_select_btn = _icon(tools, "select", "Select: drag to draw a rectangle, tap parts to add them", func():
		_select_btn.active = not _select_btn.active
		_select_mode = _select_btn.active)
	_tb_wire = _icon(tools, "wire", "Wire: draw wires from anywhere", func(): _set_wire_mode(not _wire_mode))
	_palette.visible = false

	# editing: right edge, below the help and menu buttons
	var edit := GridContainer.new()
	edit.columns = 1   # one upright line when there is room (see _relayout_mobile)
	edit.add_theme_constant_override("h_separation", 4)
	edit.add_theme_constant_override("v_separation", 4)
	$UI.add_child(edit)
	_edit_grid = edit
	edit.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	edit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_edit_btns["rename"] = _icon(edit, "rename", "Rename the selected part", func():
		if _sel.size() == 1:
			_start_rename(_sel[0]))
	_edit_btns["rotate"] = _icon(edit, "rotate", "Rotate", func(): _for_selection("rotate"))
	_edit_btns["copy"] = _icon(edit, "copy", "Copy", func(): _copy_selection())
	_edit_btns["cut"] = _icon(edit, "cut", "Cut", func(): _cut_selection())
	_edit_btns["paste"] = _icon(edit, "paste", "Paste", func(): _paste_from_system(_screen_center_world()))
	_edit_btns["dup"] = _icon(edit, "dup", "Duplicate", func(): _duplicate_selection())
	_edit_btns["delete"] = _icon(edit, "delete", "Delete", func(): _touch_delete())
	_edit_btns["decompose"] = _icon(edit, "decompose", "Decompose: replace a saved part by what is inside it", func(): _for_selection("decompose"))

	# menu: Save, Clear, Console
	var menu := PanelContainer.new()
	menu.visible = false
	$UI.add_child(menu)
	menu.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	menu.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	menu.offset_left = -76.0
	menu.offset_right = -72.0
	menu.offset_top = 6.0
	var mrow := GridContainer.new()
	mrow.columns = 2
	mrow.add_theme_constant_override("h_separation", 4)
	mrow.add_theme_constant_override("v_separation", 4)
	menu.add_child(mrow)
	_icon(mrow, "save", "Save as component", func():
		menu.visible = false
		_mobile_save())
	_icon(mrow, "clear", "Clear the grid", func():
		menu.visible = false
		_clear_grid())
	_icon(mrow, "console", "Console", func():
		menu.visible = false
		_toggle_console())
	_icon(mrow, "info", "Help", func():
		menu.visible = false
		_info_panel.visible = not _info_panel.visible)
	var mb := _icon($UI, "menu", "Menu: help, save, clear, console", func(): menu.visible = not menu.visible)
	mb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	mb.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	mb.offset_left = -66.0
	mb.offset_right = -6.0
	mb.offset_top = 6.0
	mb.offset_bottom = 66.0
	_relayout_mobile.call_deferred()

## Room the bottom simulation bar takes (it is one or two lines, depending on the width).
func _mobile_reserve() -> float:
	return (_sim_panel.get_combined_minimum_size().y + 12.0) if _sim_panel != null else 90.0

## Touch: positions that depend on the screen shape. Upright, the edit icons make one line down the
## right side; on a short (landscape) screen they fold into several columns. Panels open below the
## menu row and above the simulation bar.
func _relayout_mobile() -> void:
	if not _mobile or _edit_grid == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var reserve := _mobile_reserve()
	var step := 64.0
	var top := 72.0
	var cols := 4
	for c in [1, 2, 3, 4]:
		if top + ceilf(_edit_btns.size() / float(c)) * step <= vp.y - reserve:
			cols = c
			break
	_edit_grid.columns = cols
	_edit_grid.offset_left = -(6.0 + cols * step)
	_edit_grid.offset_right = -6.0
	_edit_grid.offset_top = top
	_edit_grid.offset_bottom = top
	_palette.position = Vector2(72, 6)
	if _info_panel != null:
		_info_panel.offset_left = -6.0
		_info_panel.offset_right = -6.0
		_info_panel.offset_top = top
		var tabs := _info_panel.get_node_or_null("HelpTabs") as Control
		if tabs != null:
			tabs.custom_minimum_size = Vector2(clampf(vp.x - 24.0, 200.0, 640.0), clampf(vp.y - top - reserve - 8.0, 120.0, 600.0))
	if _console != null:
		_console.offset_left = 6.0
		_console.offset_right = -6.0
		_console.offset_top = top
		_console.offset_bottom = -reserve

## Touch: grey out the edit icons that have nothing to act on.
func _sync_touch_ui() -> void:
	var sc := _palette.get_node_or_null("PaletteScroll") as ScrollContainer
	if sc != null and _palette.visible:   # as tall as the list needs, scrolling only when it can't fit
		var room := get_viewport().get_visible_rect().size.y - _mobile_reserve() - 6.0
		sc.custom_minimum_size.y = minf(_palette_box.get_combined_minimum_size().y, room)
	if _edit_btns.is_empty():
		return
	var any: bool = not _sel.is_empty() or not _wires.selected.is_empty()
	var parts: bool = not _sel.is_empty()
	var saved: bool = _sel.any(func(c): return c.type_id.begins_with("custom:"))
	_edit_btns.rename.disabled = _sel.size() != 1
	_edit_btns.rotate.disabled = not parts
	_edit_btns.copy.disabled = not parts
	_edit_btns.cut.disabled = not parts
	_edit_btns.dup.disabled = not parts
	_edit_btns.delete.disabled = not any
	_edit_btns.decompose.disabled = not saved
	for b in _edit_btns.values():
		b.queue_redraw()
func _need_selection() -> bool:
	if _sel.is_empty():
		_toast("Select a part first", Color(1, 0.85, 0.4), false)
		return false
	return true

func _for_selection(what: String) -> void:
	if not _need_selection():
		return
	if what == "rotate":
		for c in _sel.duplicate():
			c.rotate_cw()
		_commit()
	elif what == "decompose":
		for c in _sel.duplicate():
			if c.type_id.begins_with("custom:"):
				_sel.erase(c)
				_decompose(c)

func _touch_delete() -> void:
	if _sel.is_empty() and _wires.selected.is_empty():
		_toast("Select a part or a wire first", Color(1, 0.85, 0.4), false)
		return
	_delete_selection()

func _screen_center_world() -> Vector2:
	return get_canvas_transform().affine_inverse() * (get_viewport().get_visible_rect().size / 2.0)

func _process(_delta: float) -> void:
	_check_long_press()
	_poll_web_edit()
	if _pending_folder != "":
		var fp := _pending_folder
		_pending_folder = ""
		_toggle_folder(fp)
	_sync_touch_ui()
	Log.clock = "tick %d" % _wires.tick
	_poll_acc += _delta
	if _poll_acc >= 0.3:
		_poll_acc = 0.0
		_poll_browser_log()
	_refresh_console()
	_place_flyouts()
	_wires.hint = _wire_hint() if not _wires.preview.is_empty() else {}
	if _mobile:   # a tick each time the wire being drawn comes onto a new pin
		var key := ""
		if not _wires.preview.is_empty() and _wires.hint.get("kind", "") == "pin":
			key = str(_wires.hint.pos)
		if key != "" and key != _hint_key:
			Mobile.buzz(18)
		_hint_key = key
	if _undo_btn != null:
		_undo_btn.disabled = _hist_i <= 0
		_redo_btn.disabled = _hist_i >= _hist.size() - 1
	_sel = _sel.filter(func(c): return is_instance_valid(c) and not c.is_queued_for_deletion())
	if _sim_refresh.is_valid():
		_sim_refresh.call()

const BUILTIN_COUNT := 3

func _add_palette_button(text: String, type: String, tip := "Drag out onto the grid to place it", parent: Control = null) -> void:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	_style_button(b, true)
	b.button_down.connect(_palette_press.bind(type, null))
	(parent if parent != null else _palette_box).add_child(b)

## The built-in IO folder: every input and output part. Click its header to open or close it.
func _build_io_folder() -> void:
	var wrapper := VBoxContainer.new()
	var header := Button.new()
	header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	header.tooltip_text = "Inputs and outputs. Click to open or close"
	_style_button(header, true)
	wrapper.add_child(header)
	var inner := VBoxContainer.new()
	var margin := _make_flyout(header, inner, true)
	wrapper.add_child(margin)
	_add_palette_button("Input pin", "source", "A 1-bit input: click it to switch 0/1. Drag out onto the grid to place it", inner)
	_add_palette_button("Output pin", "output", "A 1-bit output lamp. Drag out onto the grid to place it", inner)
	_add_palette_button("Hex input", "hexsource", "A hex input (4 bits on one wire): click it to count 0 to F. Drag out onto the grid to place it", inner)
	_add_palette_button("Hex output", "hexoutput", "A hex output: shows the digit 0 to F on a hex wire. Drag out onto the grid to place it", inner)
	_add_palette_button("ON (1)", "on", "A power rail that always drives 1. Wire it to a transistor to pull a wire high. Drag out onto the grid to place it", inner)
	_add_palette_button("OFF (0)", "off", "A ground rail that always drives 0. Wire it to a transistor to pull a wire low. Drag out onto the grid to place it", inner)
	_add_palette_button("Hex to Binary", "hex2bin", "1 hex input (4 bits on one wire) -> 4 one-bit outputs (b0 = least significant). Drag out onto the grid to place it", inner)
	_add_palette_button("Binary to Hex", "bin2hex", "4 one-bit inputs (b0 = least significant) -> 1 hex output (4 bits on one wire). Drag out onto the grid to place it", inner)
	header.text = "IO  >"
	header.pressed.connect(func():
		margin.visible = not margin.visible
		if margin.visible and not _open_folders.is_empty():
			_open_folders = {}   # one menu at a time on the same level
			_rebuild_custom_palette())
	_palette_box.add_child(wrapper)
	_io_box = wrapper
	_io_flyout = margin

## Rebuilds the saved components in the palette: folders (from "/" in names) and items.
func _rebuild_custom_palette() -> void:
	for c in _custom_box.get_children():
		_custom_box.remove_child(c)
		c.queue_free()
	_fill_palette(_custom_box, Lib.tree(Lib.defs.keys()))
	if _io_flyout != null and _open_folders.keys().any(func(p): return not "/" in p):
		_io_flyout.visible = false   # two menus can't share the same spot: the folder that was just opened wins

func _fill_palette(parent: Control, entries: Array) -> void:
	for e in entries:
		if e.type == "item":
			parent.add_child(_item_row(e.name, e.label))
			continue
		var open: bool = _open_folders.has(e.path)
		var wrapper := VBoxContainer.new()
		wrapper.set_meta("folder_path", e.path)
		var header := Button.new()
		header.text = e.label + "  >"
		header.alignment = HORIZONTAL_ALIGNMENT_LEFT
		header.tooltip_text = "Click to open or close; drag up or down to reorder; right-click to rename"
		_style_button(header, true)
		header.button_down.connect(_palette_press.bind("folder:" + e.path, wrapper))
		header.gui_input.connect(_palette_right_click.bind(e.path, true, wrapper))
		_palette_hold(header, e.path, true)
		wrapper.add_child(header)
		var inner := VBoxContainer.new()
		wrapper.add_child(_make_flyout(header, inner, open))
		_fill_palette(inner, e.children)
		parent.add_child(wrapper)

func _item_row(def_name: String, label: String) -> Control:
	var row := HBoxContainer.new()
	row.set_meta("def_name", def_name)
	var b := Button.new()
	b.text = label
	b.tooltip_text = "%s\nDrag out to place it; drag up or down inside the list to reorder; right-click to rename" % def_name
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(b, true)
	b.button_down.connect(_palette_press.bind("custom:" + def_name, row))
	b.gui_input.connect(_palette_right_click.bind(def_name, false, row))
	_palette_hold(b, def_name, false)
	row.add_child(b)
	row.add_child(_small_button("x", "Remove from the component list", false, func():
		var err := Lib.remove_def(def_name)
		if err != "":
			_toast(err)
		else:
			_rebuild_custom_palette()))
	return row

## Right-click on a palette entry: rename it in place (the full path is editable, so "/" moves it).
## Touch: holding a saved circuit or folder in the parts list renames it (the right-click of a mouse).
func _palette_hold(button: Button, path: String, is_folder: bool) -> void:
	if not _mobile:
		return
	button.button_down.connect(func():
		await get_tree().create_timer(LONG_PRESS_MS / 1000.0).timeout
		if is_instance_valid(button) and button.button_pressed and not _pal_reordered:
			Mobile.buzz(40)
			_pal_type = ""   # the release that follows must not place the part
			_pal_row = null
			_text_entry(path, func(v):
				if v == null:
					return
				var err := rename_saved(path, str(v), is_folder)
				if err != "":
					_toast(err)))

func _palette_right_click(event: InputEvent, path: String, is_folder: bool, row: Control) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		return
	_pal_type = ""
	_pal_row = null
	var button: Button = row.get_child(0)
	var edit := LineEdit.new()
	edit.text = path
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.name = "PaletteRename"
	row.add_child(edit)
	row.move_child(edit, 0)
	button.visible = false
	edit.grab_focus()
	edit.select_all()
	var done := [false]
	var finish := func(apply: bool):
		if done[0]:
			return
		done[0] = true
		var err := ""
		if apply:
			err = rename_saved(path, edit.text, is_folder)
		if err != "":
			_toast(err)
		if is_instance_valid(edit):
			edit.queue_free()
		if is_instance_valid(button):
			button.visible = true
	edit.text_submitted.connect(func(_t): finish.call(true))
	edit.focus_exited.connect(func(): finish.call(false))
	edit.gui_input.connect(func(ev):
		if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
			finish.call(false)
			get_viewport().set_input_as_handled())

## Renames a saved circuit (or a whole folder) and everything that refers to it: other saved
## circuits, parts already on the grid and the undo history. Returns an error message or "".
func rename_saved(old: String, raw_new: String, is_folder: bool) -> String:
	var new_path := Lib.normalize_name(raw_new)
	if new_path == old:
		return ""
	var map := Lib.rename_map(old, new_path, is_folder)
	if map.is_empty():
		return "Nothing to rename."
	if is_folder and (new_path == "" or Lib.defs.has(new_path)):
		return "Give it a name." if new_path == "" else "'%s' already exists." % new_path
	var err := Lib.rename_many(map)
	if err != "":
		return err
	for c in get_children():
		if not c.is_in_group("components") or not c.type_id.begins_with("custom:"):
			continue
		var cur: String = c.type_id.substr(7)
		if map.has(cur):
			c.type_id = "custom:" + map[cur]
			c.def_name = map[cur]
			c.queue_redraw()
		for p in c.def.get("parts", []):
			if p.type.begins_with("custom:") and map.has(p.type.substr(7)):
				p.type = "custom:" + map[p.type.substr(7)]
	for i in _hist.size():
		for k in ["key", "full"]:
			for o in map:
				_hist[i][k] = _hist[i][k].replace(JSON.stringify("custom:" + o), JSON.stringify("custom:" + map[o]))
	if is_folder:
		var opened := {}
		for f in _open_folders:
			opened[new_path + f.substr(old.length()) if (f == old or f.begins_with(old + "/")) else f] = true
		_open_folders = opened
	var parts := new_path.split("/")
	var acc := ""
	for i in parts.size() - (0 if is_folder else 1):
		acc = parts[i] if acc == "" else acc + "/" + parts[i]
		_open_folders[acc] = true
	_rebuild_custom_palette()
	_toast("Renamed to '%s'" % new_path, Color(0.5, 0.9, 0.6))
	return ""

func _toggle_folder(path: String) -> void:
	if _open_folders.has(path):
		_open_folders.erase(path)
	else:
		# one menu at a time per level: close the folders next to this one (and what is inside them)
		var parent_path := path.get_base_dir() if "/" in path else ""
		for other in _open_folders.keys():
			var other_parent: String = other.get_base_dir() if "/" in other else ""
			if other != path and other_parent == parent_path:
				_open_folders.erase(other)
				for sub in _open_folders.keys():
					if sub.begins_with(other + "/"):
						_open_folders.erase(sub)
		_open_folders[path] = true
		if parent_path == "" and _io_flyout != null:
			_io_flyout.visible = false
	_rebuild_custom_palette()

## A palette button was pressed. What happens depends on where the mouse goes next:
## out of the palette -> place the part; up/down inside the palette -> reorder among its siblings;
## released without reordering -> a folder opens or closes.
func _palette_press(type: String, row: Control) -> void:
	_pal_type = type
	_pal_row = row
	_pal_reordered = false

func _palette_motion() -> void:
	var m := get_viewport().get_mouse_position()
	if not _over_palette():
		if _pal_type.begins_with("folder:"):
			return   # folders cannot be placed
		var t := _pal_type
		_pal_type = ""
		if _pal_reordered:
			_commit_palette_order()
		_pal_row = null
		_on_palette_down(t)
		_close_parts_menu()   # dragged out onto the grid: the menu is done
	elif _pal_row != null:
		_reorder_pressed_row(m.y)

func _palette_release() -> void:
	var was_reordered := _pal_reordered
	var type := _pal_type
	if was_reordered:
		_commit_palette_order()
	_pal_type = ""
	_pal_row = null
	if type.begins_with("folder:") and not was_reordered:
		_pending_folder = type.substr(7)   # opened on the next frame: the release is still being delivered to this very button
	elif _mobile and type != "" and not was_reordered:
		_place_tapped(type)

## Moves the pressed row to where the mouse is, among its siblings (same folder).
func _reorder_pressed_row(mouse_y: float) -> void:
	var parent := _pal_row.get_parent()
	var rows := parent.get_children()
	var idx := rows.find(_pal_row)
	if idx < 0:
		return
	var target := 0
	for r in rows:
		if r != _pal_row and r.get_global_rect().get_center().y < mouse_y:
			target += 1
	if target != idx:
		parent.move_child(_pal_row, target)
		_pal_reordered = true

## Names in the order shown in the palette (folders flattened in place).
func _palette_names(box: Control) -> Array:
	var names := []
	for ch in box.get_children():
		if ch.has_meta("def_name"):
			names.append(ch.get_meta("def_name"))
		elif ch.has_meta("folder_path"):
			names.append_array(_palette_names(_flyout_content(ch.get_child(1))))
	return names

## Writes the order shown in the palette back to the saved list.
func _commit_palette_order() -> void:
	Lib.set_order(_palette_names(_custom_box))
	_pal_reordered = false

func _small_button(text: String, tip: String, disabled: bool, on_press: Callable) -> Button:
	var x := Button.new()
	x.text = text
	x.tooltip_text = tip
	x.disabled = disabled
	x.focus_mode = Control.FOCUS_NONE
	_style_button(x, true)
	if _mobile:
		x.custom_minimum_size = Vector2(72.0, 44.0)
	x.pressed.connect(on_press)
	return x

var _toast_label: Label = null

# ---------- console ----------

func _build_console() -> void:
	var panel := PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.12, 0.97)
	bg.border_color = Color(1.0, 0.2, 0.2)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(4)
	bg.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", bg)
	panel.visible = false
	$UI.add_child(panel)
	panel.anchor_left = 0.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 10.0
	panel.offset_right = -10.0
	panel.offset_top = -330.0
	panel.offset_bottom = -64.0
	if _mobile:   # below the menu row, above the bottom bar (_relayout_mobile sets the edges)
		panel.anchor_top = 0.0
	_console = panel
	panel.visibility_changed.connect(_update_zoom_lock)
	var col := VBoxContainer.new()
	panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := Label.new()
	title.text = "Console"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_small_button("Copy all", "Copy the whole log to the clipboard", false, func():
		DisplayServer.clipboard_set(Log.text())
		_toast("Console copied to the clipboard", Color(0.5, 0.9, 0.6))))
	head.add_child(_small_button("Clear", "Empty the log", false, func(): Log.clear()))
	head.add_child(_small_button("Close", "Hide the console", false, _toggle_console))
	_console_text = TextEdit.new()
	_console_text.editable = false
	_console_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_console_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_console_text.custom_minimum_size = Vector2(0, 80 if _mobile else 200)
	_console_text.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_console_text.add_theme_color_override("font_readonly_color", Color(0.85, 0.88, 0.92))
	col.add_child(_console_text)

## While the help or the console is open, the mouse wheel scrolls it instead of zooming the grid.
func _update_zoom_lock() -> void:
	var help_open: bool = _help_panel != null and _help_panel.visible
	var console_open: bool = _console != null and _console.visible
	$Camera.zoom_locked = help_open or console_open

func _toggle_console() -> void:
	_console.visible = not _console.visible
	if _console.visible:
		Log.unseen_errors = 0
		_console_version = -1
	_refresh_console()

func _refresh_console() -> void:
	if _console_btn == null:
		return
	var errors := Log.unseen_errors
	_console_btn.text = "Console (%d)" % errors if errors > 0 else "Console"
	_console_btn.add_theme_color_override("font_color", Color(1, 0.45, 0.45) if errors > 0 else Color(1, 1, 1))
	if not _console.visible:
		return
	Log.unseen_errors = 0
	if _console_version != Log.version:
		_console_version = Log.version
		_console_text.text = Log.text() if not Log.entries.is_empty() else "Nothing to report. Errors and warnings appear here."
		_console_text.scroll_vertical = _console_text.get_line_count()   # follow the newest entry

## In the browser, engine and script errors only go to the page's JavaScript console. Hook it so
## they show up in our console too (see Log.ingest_json).
func _hook_browser_console() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
(function () {
  if (window.__esimHooked) return;
  window.__esimHooked = true;
  window.__esimLog = [];
  function text(args) {
    return Array.prototype.map.call(args, function (a) {
      if (a && a.stack) return a.stack;
      if (typeof a === 'string') return a;
      try { return JSON.stringify(a); } catch (e) { return String(a); }
    }).join(' ');
  }
  function push(level, kind, msg, stack) {
    window.__esimLog.push({l: level, k: kind, m: msg, s: stack || ''});
    if (window.__esimLog.length > 200) window.__esimLog.shift();
  }
  var oe = console.error, ow = console.warn;
  console.error = function () { push('error', 'console', text(arguments), ''); oe.apply(console, arguments); };
  console.warn = function () { push('warn', 'console', text(arguments), ''); ow.apply(console, arguments); };
  window.addEventListener('error', function (e) {
    push('error', 'js', e.message + ' (' + e.filename + ':' + e.lineno + ')', (e.error && e.error.stack) || '');
  });
  window.addEventListener('unhandledrejection', function (e) {
    push('error', 'js', 'Unhandled promise rejection: ' + (e.reason && (e.reason.message || e.reason)), (e.reason && e.reason.stack) || '');
  });
})();
""", true)

func _poll_browser_log() -> void:
	if not OS.has_feature("web"):
		return
	var raw = JavaScriptBridge.eval("(function(){var a=window.__esimLog||[];window.__esimLog=[];return JSON.stringify(a);})()", true)
	if raw is String and raw != "[]":
		var before := Log.count_level("error")
		Log.ingest_json(raw)
		_warn_about_new_errors(Log.count_level("error") - before)

## A new error while the console is closed: say so, at most every few seconds.
func _warn_about_new_errors(new_errors: int) -> void:
	if new_errors <= 0 or _console.visible:
		return
	if Time.get_ticks_msec() - _last_error_toast < 4000:
		return
	_last_error_toast = Time.get_ticks_msec()
	_toast("An error occurred. Press Console (bottom bar) for details.", Color(1, 0.5, 0.5), false)

func _toast(text: String, color := Color(1, 0.5, 0.5), log_it := true) -> void:
	if not log_it:
		pass
	elif color.g < 0.85:   # red and amber toasts are refusals and problems: keep them in the console
		Log.warn(text)
	else:
		Log.info(text)
	if _toast_label != null and is_instance_valid(_toast_label):
		_toast_label.queue_free()
	var l := Label.new()
	_toast_label = l
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$UI.add_child(l)
	l.anchor_left = 0.0
	l.anchor_right = 1.0
	l.anchor_top = 1.0
	l.anchor_bottom = 1.0
	l.offset_left = 0.0
	l.offset_right = 0.0
	l.offset_top = -80.0
	l.offset_bottom = -56.0
	get_tree().create_timer(4.0).timeout.connect(l.queue_free)

## Replace a saved component on the grid by the circuit it was built from.
## Wires that were attached to its pins are dropped.
func _decompose(c: Node2D) -> void:
	var def: Dictionary = c.def
	if def.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in def.parts:
		lo = Vector2(minf(lo.x, p.pos[0]), minf(lo.y, p.pos[1]))
		hi = Vector2(maxf(hi.x, p.pos[0]), maxf(hi.y, p.pos[1]))
	var offset := _snap(c.position - (lo + hi) / 2.0)
	_wires.remove_for(c)
	c.queue_free()
	var by_id := {}
	for p in def.parts:
		var n := Lib.make(p.type)
		if n == null:
			continue
		n.label_name = p.name
		n.position = Vector2(p.pos[0], p.pos[1]) + offset
		n.set_quarter_turns(int(p.get("rot", 0)))
		add_child(n)
		by_id[p.id] = n
	for w in def.wires:
		if by_id.has(w[0]) and by_id.has(w[2]):
			_wires.connections.append({"from": by_id[w[0]], "fp": w[1], "to": by_id[w[2]], "tp": w[3]})
	_commit()

## Topmost pin under a world position: {comp, pin} or {}.
func _pin_at(wp: Vector2, include_junctions := false) -> Dictionary:
	var kids := get_children()
	kids.reverse()
	var reach := PIN_RADIUS
	if _mobile:   # a fingertip is wide: reach about 20 screen pixels, and take the nearest pin
		reach = clampf(20.0 / get_canvas_transform().x.x, 16.0, 30.0)
	var best := reach + 0.001
	var found := {}
	for c in kids:
		if c.is_in_group("components") and (include_junctions or c.type_id != "junction"):
			for pin_name in c.pins():
				var d: float = c.pin_global(pin_name).distance_to(wp)
				if d <= reach and d < best:
					best = d
					found = {"comp": c, "pin": pin_name}
	return found

func _snap(p: Vector2) -> Vector2:
	return (p / CELL).round() * CELL

func _on_palette_down(type: String) -> void:
	var s := _new_part(type, get_global_mouse_position())
	if s == null:
		return
	_begin_drag(s, Vector2.ZERO, true)

func _new_part(type: String, wp: Vector2) -> Node2D:
	var s := Lib.make(type)
	if s == null:
		return null
	add_child(s)
	_counters[type] = _counters.get(type, 0) + 1
	s.label_name = "Note" if type == "note" else "%s%d" % [Lib.prefix(type), _counters[type]]
	s.position = _snap(wp)
	_select_only(s)
	return s

## Touch: tapping a part in the list puts it in the middle of the screen (stepping aside if that
## spot is taken), then closes the list so the grid is visible.
func _place_tapped(type: String) -> void:
	var at := _snap(_screen_center_world())
	var taken := func(p: Vector2) -> bool:
		return _components().any(func(c): return c.position.distance_to(p) < CELL * 1.5)
	var tries := 0
	while taken.call(at) and tries < 20:
		at += Vector2(2, 2) * CELL
		tries += 1
	var s := _new_part(type, at)
	if s != null:
		Mobile.buzz(25)
		_commit()
		_close_parts_menu()

## Touch: the parts list behaves like a context menu: it closes after a choice, and when you
## touch anything outside it.
func _close_parts_menu() -> void:
	if not _mobile or _palette == null:
		return
	if _parts_btn != null:
		_parts_btn.active = false
	_palette.visible = false
	for f in _flyouts:
		if is_instance_valid(f.panel):
			f.panel.visible = false

func _begin_drag(s: Node2D, offset: Vector2, is_new: bool, screen := Vector2.INF) -> void:
	_dragged = s
	_grab_offset = offset
	_is_new = is_new
	_moved = is_new
	_press_screen = screen if screen != Vector2.INF else get_viewport().get_mouse_position()

func _over_palette(at := Vector2.INF) -> bool:
	var mouse := get_viewport().get_mouse_position() if at == Vector2.INF else at
	if not _palette.visible:
		return false
	if _palette.get_global_rect().grow(8).has_point(mouse):
		return true
	for f in _flyouts:
		if is_instance_valid(f.panel) and f.panel.is_visible_in_tree() and f.panel.get_global_rect().grow(8).has_point(mouse):
			return true
	return false

## A folder's contents: a panel that opens at the right of the folder button, not under it.
func _make_flyout(header: Button, content: Control, open: bool) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.top_level = true
	panel.z_index = 20
	panel.visible = open
	if _mobile:
		var sc := ScrollContainer.new()   # a long list scrolls instead of running off the screen
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(content)
		panel.add_child(sc)
	else:
		panel.add_child(content)
	_flyouts = _flyouts.filter(func(f): return is_instance_valid(f.panel) and is_instance_valid(f.header))
	_flyouts.append({"panel": panel, "header": header})
	return panel

func _flyout_content(panel: Control) -> Control:
	var c: Control = panel.get_child(0)
	return c.get_child(0) if c is ScrollContainer else c

func _place_flyouts() -> void:
	for f in _flyouts:
		if is_instance_valid(f.panel) and is_instance_valid(f.header) and f.panel.visible and f.panel.is_inside_tree():
			var pos: Vector2 = f.header.global_position + Vector2(f.header.size.x + 4.0, 0.0)
			if _mobile:
				var room := get_viewport().get_visible_rect().size.y - _mobile_reserve() - 6.0
				var sc: Control = f.panel.get_child(0)
				sc.custom_minimum_size = Vector2(0, minf(sc.get_child(0).get_combined_minimum_size().y, room - 6.0))
				f.panel.size = f.panel.get_combined_minimum_size()
				pos.y = clampf(pos.y, 6.0, maxf(6.0, room - f.panel.size.y))
			else:
				f.panel.size = f.panel.get_combined_minimum_size()
			f.panel.global_position = pos

# ---------- undo / redo ----------

func _snapshot(with_values: bool) -> Dictionary:
	var parts := []
	for c in _components():
		if c.uid == 0:
			c.uid = _next_uid
			_next_uid += 1
		var p := {"uid": c.uid, "type": c.type_id, "name": c.label_name,
				"pos": [c.position.x, c.position.y], "rot": c.quarter_turns}
		if with_values and (c.type_id == "source" or c.type_id == "hexsource"):
			p["value"] = c.value
		parts.append(p)
	var wires := []
	for w in _wires.connections:
		if is_instance_valid(w.from) and is_instance_valid(w.to) and w.from.uid != 0 and w.to.uid != 0:
			wires.append([w.from.uid, w.fp, w.to.uid, w.tp, w.get("mx")])
	return {"parts": parts, "wires": wires}

func _snapshot_entry() -> Dictionary:
	return {"key": JSON.stringify(_snapshot(false), "", true), "full": JSON.stringify(_snapshot(true), "", true)}

## Records the current grid as a new undo step (does nothing if nothing changed).
func _commit() -> void:
	var e := _snapshot_entry()
	if e.key == _hist[_hist_i].key:
		return
	_hist = _hist.slice(0, _hist_i + 1)
	_hist.append(e)
	if _hist.size() > HISTORY_LIMIT:
		_hist.pop_front()
	_hist_i = _hist.size() - 1

func _undo() -> void:
	if _hist_i > 0 and _dragged == null and _wires.preview.is_empty():
		_hist_i -= 1
		_restore(JSON.parse_string(_hist[_hist_i].full))

func _redo() -> void:
	if _hist_i < _hist.size() - 1 and _dragged == null and _wires.preview.is_empty():
		_hist_i += 1
		_restore(JSON.parse_string(_hist[_hist_i].full))

## Rebuilds the grid from a snapshot. Parts that still exist are reused (so their live state,
## such as a source's switch position, is kept); missing ones are re-created; extra ones removed.
func _restore(state: Dictionary) -> void:
	_clear_selection()
	var existing := {}
	for c in _components():
		existing[c.uid] = c
	var keep := {}
	for p in state.parts:
		var uid := int(p.uid)
		var n: Node2D = existing.get(uid)
		if n != null and n.type_id != p.type:
			n = null
		if n == null:
			n = Lib.make(p.type)
			if n == null:
				continue
			n.uid = uid
			if p.type == "source":
				n.value = bool(p.get("value", false))
			elif p.type == "hexsource":
				n.value = int(p.get("value", 0)) & 15
			add_child(n)
		n.label_name = p.name
		n.position = Vector2(p.pos[0], p.pos[1])
		n.set_quarter_turns(int(p.rot))
		keep[uid] = n
	for uid in existing:
		if not keep.has(uid):
			_wires.remove_for(existing[uid])
			existing[uid].queue_free()
	_wires.connections = []
	for w in state.wires:
		var a = keep.get(int(w[0]))
		var b = keep.get(int(w[2]))
		if a != null and b != null and a.pins().has(w[1]) and b.pins().has(w[3]):
			var conn := {"from": a, "fp": w[1], "to": b, "tp": w[3]}
			if w.size() > 4 and w[4] != null:
				conn["mx"] = float(w[4])
			_wires.connections.append(conn)

# ---------- selection ----------

func _clear_selection() -> void:
	for c in _sel:
		if is_instance_valid(c):
			c.selected = false
	_sel = []
	_wires.selected = []

func _select_only(c: Node2D) -> void:
	_clear_selection()
	_sel = [c]
	c.selected = true

func _toggle_select(c: Node2D) -> void:
	if _sel.has(c):
		_sel.erase(c)
		c.selected = false
	else:
		_sel.append(c)
		c.selected = true

## Select every component whose body touches `world_rect`. `add` keeps the current selection.
func _select_rect(world_rect: Rect2, add: bool) -> void:
	var r := world_rect.abs()
	if not add:
		_clear_selection()
	for c in _components():
		var h: Vector2 = c.rot_half()
		if r.intersects(Rect2(c.position - h, h * 2.0)) and not _sel.has(c):
			_sel.append(c)
			c.selected = true

func _move_selected(delta: Vector2) -> void:
	for c in _sel:
		c.position += delta

func _delete_selection() -> void:
	for c in _sel:
		if is_instance_valid(c):
			_wires.remove_for(c)
			c.queue_free()
	_sel = []
	_wires.delete_selected()
	_commit()

## The selected components and the wires between them, as plain data (for copy and duplicate).
func _selection_clip() -> Dictionary:
	var idx := {}
	var items := []
	for c in _sel:
		if not is_instance_valid(c):
			continue
		idx[c] = items.size()
		items.append({"type": c.type_id, "name": c.label_name, "rot": c.quarter_turns,
			"value": c.value if (c.type_id == "source" or c.type_id == "hexsource") else false, "pos": c.position})
	var wires := []
	for w in _wires.connections:
		if idx.has(w.from) and idx.has(w.to):
			wires.append({"a": idx[w.from], "fp": w.fp, "b": idx[w.to], "tp": w.tp, "mx": w.get("mx")})
	return {"items": items, "wires": wires}

## Adds the parts and wires of a clip with its positions shifted by `offset`, and selects them.
func _paste_clip(clip: Dictionary, offset: Vector2) -> void:
	var copies := []
	for it in clip.items:
		var n := Lib.make(it.type)
		if n == null:
			copies.append(null)
			continue
		n.label_name = it.name
		n.set_quarter_turns(it.rot)
		if it.type == "source" or it.type == "hexsource":
			n.accept_input(it.value)
		add_child(n)
		n.position = it.pos + offset
		copies.append(n)
	for w in clip.wires:
		var a = copies[w.a]
		var b = copies[w.b]
		if a == null or b == null or not a.pins().has(w.fp) or not b.pins().has(w.tp):
			continue
		var copy := {"from": a, "fp": w.fp, "to": b, "tp": w.tp}
		if w.mx != null:
			copy["mx"] = w.mx + offset.x
		_wires.connections.append(copy)
	_clear_selection()
	_sel = copies.filter(func(c): return c != null)
	for c in _sel:
		c.selected = true
	_commit()

## Copies the selected components (and the wires between them), offset by two cells.
## The copies become the new selection.
func _duplicate_selection() -> void:
	if _sel.is_empty():
		return
	_paste_clip(_selection_clip(), Vector2(2, 2) * CELL)

var _clipboard: Dictionary = {}
var _paste_at := Vector2.INF
var _paste_count := 0

func _copy_selection() -> void:
	if _sel.is_empty():
		return
	_clipboard = _selection_clip()
	DisplayServer.clipboard_set(Lib.pack(Lib.clip_to_text(_clipboard)))   # so it can be pasted as text elsewhere
	_paste_at = Vector2.INF
	_toast("Copied %d part%s" % [_clipboard.items.size(), "" if _clipboard.items.size() == 1 else "s"], Color(0.5, 0.9, 0.6))

func _cut_selection() -> void:
	if _sel.is_empty():
		return
	_copy_selection()
	_delete_selection()

## Pastes the clipboard with its top-left corner at `at` (snapped to the grid). Pasting again at the
## same spot staggers the copies by two cells so they don't pile up.
func _paste_clipboard(at: Vector2) -> void:
	_paste_clip_at(_clipboard, at)

## Ctrl+V: a circuit on the system clipboard (as text) wins over the internal clipboard.
## In the browser the clipboard is read asynchronously, so ask once and then wait for the answer.
func _paste_from_system(at: Vector2) -> void:
	if OS.has_feature("web"):
		DisplayServer.clipboard_get()   # starts the asynchronous browser read; the text arrives a moment later
		await get_tree().create_timer(0.2).timeout
	if not _paste_text(DisplayServer.clipboard_get(), at):
		_paste_clipboard(at)

## Pastes a circuit given as text. Returns false if the text is not one of our circuits.
func _paste_text(text: String, at: Vector2) -> bool:
	var parsed: Dictionary = Lib.clip_from_text(text)
	if parsed.clip.is_empty():
		return false
	var merged: Dictionary = Lib.merge_defs(parsed.defs)
	if merged.err != "":
		_toast(merged.err)
		return true
	if not merged.added.is_empty():
		_rebuild_custom_palette()
		_toast("Added %d saved circuit%s from the pasted text" % [merged.added.size(), "" if merged.added.size() == 1 else "s"], Color(0.5, 0.9, 0.6))
	_paste_clip_at(parsed.clip, at)
	return true

func _paste_clip_at(clip: Dictionary, at: Vector2) -> void:
	if clip.is_empty() or clip.items.is_empty():
		return
	var corner := Vector2.INF
	for it in clip.items:
		corner = Vector2(minf(corner.x, it.pos.x), minf(corner.y, it.pos.y)) if corner != Vector2.INF else it.pos
	var target := _snap(at)
	if target == _paste_at:
		_paste_count += 1
	else:
		_paste_at = target
		_paste_count = 0
	_paste_clip(clip, target - corner + Vector2(2, 2) * CELL * _paste_count)

## Starts a wire from nothing: from a new junction on empty space, or from a new junction
## inserted into the wire under the mouse. Returns false if a part is in the way.
func _start_free_wire(wp: Vector2) -> bool:
	if _top_component_at(wp) != null:
		return false
	_split_backup = {}
	var j: Node2D
	var target: Dictionary = _wires.wire_at(wp)
	if not target.is_empty():
		j = _junction_on_wire(target, wp)
		var halves: Dictionary = _wires.split_wire(target, j)
		_split_backup = {"orig": target, "split": halves, "junction": j}
	else:
		j = Lib.make("junction")
		add_child(j)
		j.position = _snap(wp)
	_wire_origin_junction = j
	_wires.preview = {"comp": j, "pin": "io"}
	return true

## A new junction placed on a wire at the grid point nearest to `wp`.
func _junction_on_wire(c: Dictionary, wp: Vector2) -> Node2D:
	var j := Lib.make("junction")
	add_child(j)
	var hit: Dictionary = _wires.closest_on_wire(c, wp)
	var p: Vector2 = hit.point
	# Snap only along the wire, never across it: a segment that is off the grid (a vertical run
	# halfway between two pins, say) would otherwise leave the junction beside the wire.
	var pts: PackedVector2Array = _wires.wire_points(c)
	var seg: int = hit.seg
	if absf(pts[seg].y - pts[seg + 1].y) < 0.01:   # horizontal run
		p.x = snappedf(p.x, CELL)
		p.x = clampf(p.x, minf(pts[seg].x, pts[seg + 1].x), maxf(pts[seg].x, pts[seg + 1].x))
	else:
		p.y = snappedf(p.y, CELL)
		p.y = clampf(p.y, minf(pts[seg].y, pts[seg + 1].y), maxf(pts[seg].y, pts[seg + 1].y))
	j.position = p
	return j

## What releasing the mouse would connect to right now, for the hover feedback while drawing a wire:
## {kind: "pin"|"wire"|"empty"|"body", pos, wire?}.
func _wire_hint(wp := get_global_mouse_position()) -> Dictionary:
	var start: Dictionary = _wires.preview
	var pin := _pin_at(wp, true)
	if not pin.is_empty():
		if pin.comp == start.comp:
			return {}
		return {"kind": "pin", "pos": pin.comp.pin_global(pin.pin), "bad": _wires.pin_problem(start, pin) != ""}
	if _top_component_at(wp) != null:
		var top := _top_component_at(wp)
		return {"kind": "body", "pos": wp, "rect": Rect2(top.global_position - top.rot_half() - Vector2(5, 5), top.rot_half() * 2 + Vector2(10, 10))}
	var target: Dictionary = _wires.wire_at(wp)
	if not target.is_empty():
		var ghost := _junction_on_wire(target, wp)
		var pos := ghost.position
		remove_child(ghost)
		ghost.free()
		return {"kind": "wire", "pos": pos, "wire": target,
			"bad": _wires.conflicts_with_wire(start, target)}
	return {"kind": "empty", "pos": _snap(wp)}

## Mouse released while drawing a wire: connect to the pin under it; or, on a wire, attach to it
## through a new junction; or, on empty space, end the wire in a new junction.
## Releasing where it started cancels.
func _end_wire(wp: Vector2) -> void:
	var start: Dictionary = _wires.preview
	_wires.preview = {}
	var pin := _pin_at(wp, true)
	var err := ""
	if not pin.is_empty():
		if pin.comp != start.comp:
			err = _wires.connect_pins(start, pin)
	elif _top_component_at(wp) != null:
		err = "Release on a pin (or on empty space / a wire) to connect."
	else:
		var j: Node2D = null
		var target: Dictionary = _wires.wire_at(wp)
		if not target.is_empty():
			var why: String = _wires.wire_problem(start, target)
			if why != "":
				err = why
			else:
				j = _junction_on_wire(target, wp)
				_wires.split_wire(target, j)
		else:
			j = Lib.make("junction")
			add_child(j)
			j.position = _snap(wp)
		if j != null:
			err = _wires.connect_pins(start, {"comp": j, "pin": "io"})
	if err == "" and _mobile:
		Mobile.buzz(25)   # the wire snapped on
	if err != "":
		_toast(err)
	elif _wires.warning != "":
		_toast(_wires.warning, Color(1, 0.8, 0.3))
		_wires.warning = ""
	# tidy up after a wire that was started from nothing or from a wire and went nowhere
	var origin := _wire_origin_junction
	_wire_origin_junction = null
	if origin != null and is_instance_valid(origin):
		var touching: Array = _wires.connections.filter(func(c): return c.from == origin or c.to == origin)
		if not _split_backup.is_empty() and _split_backup.junction == origin:
			if touching.size() <= 2:   # only the two halves of the split wire: put it back
				_wires.merge_split(_split_backup.orig, _split_backup.split, origin)
				origin.queue_free()
		elif touching.is_empty():
			origin.queue_free()
	_split_backup = {}
	_commit()

func _set_wire_mode(on: bool) -> void:
	_wire_mode = on
	if _tb_wire != null:
		_tb_wire.active = on
	Input.set_default_cursor_shape(Input.CURSOR_CROSS if on else Input.CURSOR_ARROW)
	if _wire_btn != null:
		_wire_btn.set_pressed_no_signal(on)

func _top_component_at(wp: Vector2) -> Node2D:
	var kids := get_children()
	kids.reverse()   # topmost = last added
	for c in kids:
		if c.is_in_group("components") and c.hit(wp):
			return c
	return null

## World position of a mouse/touch event (events carry their own position, so this also works
## for the mouse emulated from a finger and for tests).
func _ev_world(event: InputEventMouse) -> Vector2:
	return get_canvas_transform().affine_inverse() * event.position

## Touch: cancel whatever one finger had started (a second finger landed: that is a pinch).
func _cancel_touch_action() -> void:
	_dragged = null
	_boxing = false
	_overlay.active = false
	_panning = false
	_lp_comp = null
	if not _wires.preview.is_empty():
		_wires.preview = {}
		var origin := _wire_origin_junction
		_wire_origin_junction = null
		if origin != null and is_instance_valid(origin):
			if not _split_backup.is_empty() and _split_backup.junction == origin:
				_wires.merge_split(_split_backup.orig, _split_backup.split, origin)
			if not _wires.connections.any(func(c): return c.from == origin or c.to == origin) or not _split_backup.is_empty():
				origin.queue_free()
		_split_backup = {}

## Touch: a part held still for a moment is renamed.
func _check_long_press() -> void:
	if _lp_comp == null:
		return
	if not is_instance_valid(_lp_comp) or _dragged != _lp_comp or _moved:
		_lp_comp = null
	elif Time.get_ticks_msec() - _lp_start >= LONG_PRESS_MS:
		Mobile.buzz(40)
		var c := _lp_comp
		_lp_comp = null
		_dragged = null
		_start_rename(c)

## What R and E act on: the selection, or else the part under the mouse.
func _targets() -> Array:
	if not _sel.is_empty():
		return _sel.duplicate()
	var c := _top_component_at(get_global_mouse_position())
	return [c] if c != null else []

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_finish_rename(false)
		_clear_selection()
		_set_wire_mode(false)
	if event is InputEventKey and event.pressed and (event.ctrl_pressed or event.meta_pressed) \
			and (event.keycode == KEY_Z or event.keycode == KEY_Y):
		if event.keycode == KEY_Y or event.shift_pressed:
			_redo()
		else:
			_undo()
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.ctrl_pressed or event.meta_pressed):
		match event.keycode:
			KEY_C:
				_copy_selection()
			KEY_X:
				_cut_selection()
			KEY_V:
				_paste_from_system(get_global_mouse_position())
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_DELETE, KEY_BACKSPACE:
				_delete_selection()
			KEY_D:
				_duplicate_selection()
			KEY_QUOTELEFT:
				_toggle_console()
			KEY_W:
				_set_wire_mode(not _wire_mode)
			KEY_R:
				for c in _targets():
					c.rotate_cw()
				_commit()
			KEY_E:
				for c in _targets():
					if c.type_id.begins_with("custom:"):
						_sel.erase(c)
						_decompose(c)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		var rwp: Vector2 = get_canvas_transform().affine_inverse() * event.position   # right-click the name above a part to rename it
		var rkids := get_children()
		rkids.reverse()
		for c in rkids:
			if c.is_in_group("components") and c.name_hit(rwp):
				_start_rename(c)
				get_viewport().set_input_as_handled()
				return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().gui_release_focus()   # e.g. leave the console text so shortcuts work on the grid again
		if $Camera.pinching:
			return
		var wp := _ev_world(event)
		var ctrl: bool = event.ctrl_pressed or event.meta_pressed
		if _mobile and _select_mode:
			ctrl = true   # touch select mode: taps add to / remove from the selection
		if event.double_click:   # double-click a note to edit its text
			var hit_note := _top_component_at(wp)
			if hit_note != null and hit_note.type_id == "note":
				_start_rename(hit_note)
				return
		if not event.double_click:
			var free_draw: bool = event.shift_pressed or _wire_mode   # Shift or Wire mode: wires from anywhere
			var pin := _pin_at(wp, free_draw)
			if not pin.is_empty():
				_wires.preview = pin
				return
			if free_draw and _start_free_wire(wp):
				return
		var comp := _top_component_at(wp)
		if comp != null:
			if ctrl:
				_toggle_select(comp)
				return
			if not _sel.has(comp):
				_select_only(comp)
			move_child(comp, -1)
			_begin_drag(comp, comp.position - wp, false, event.position)
			if _mobile:
				_lp_comp = comp
				_lp_start = Time.get_ticks_msec()
			return
		var wire: Dictionary = _wires.wire_at(wp)
		if not wire.is_empty():
			if ctrl:
				if _wires.selected.has(wire):
					_wires.selected.erase(wire)
				else:
					_wires.selected.append(wire)
			else:
				_clear_selection()
				_wires.selected = [wire]
			return
		if _mobile and not _select_mode:
			_panning = true   # touch: dragging empty space pans; a plain tap clears the selection
			_box_screen = event.position
			_moved = false
			return
		# empty space: start a rubber-band selection
		_boxing = true
		_box_add = ctrl
		_box_start = wp
		_box_screen = event.position
		_overlay.rect = Rect2(wp, Vector2.ZERO)

# _input runs before the GUI, so drag motion/release work even over the palette.
func _input(event: InputEvent) -> void:
	if _mobile and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Mobile.buzz(12)   # every touch gets a tick
	if _mobile and _palette.visible and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT and _pal_type == "":
		var on_parts_icon: bool = _parts_btn != null and _parts_btn.get_global_rect().has_point(event.position)
		if not on_parts_icon and not _over_palette(event.position):
			_close_parts_menu()   # a tap outside the menu closes it
	if $Camera.pinching:
		if _dragged != null or _boxing or _panning or not _wires.preview.is_empty():
			_cancel_touch_action()
		return
	if _lp_comp != null and (event is InputEventMouseButton and not event.pressed):
		_lp_comp = null
	if _panning:
		if event is InputEventMouseMotion:
			if not _moved and event.position.distance_to(_box_screen) > CLICK_SLOP:
				_moved = true
			if _moved:
				$Camera.pan_by(event.relative)
		elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if not _moved:
				_clear_selection()
			_panning = false
		return
	if _pal_type != "":
		if event is InputEventMouseMotion:
			_palette_motion()
		elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_palette_release()
	if not _wires.preview.is_empty():
		if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_end_wire(_ev_world(event))
		return
	if _boxing:
		if event is InputEventMouseMotion:
			var screen: Vector2 = event.position
			if not _overlay.active and screen.distance_to(_box_screen) > CLICK_SLOP:
				_overlay.active = true
			if _overlay.active:
				_overlay.rect = Rect2(_box_start, _ev_world(event) - _box_start)
		elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			if _overlay.active:
				_select_rect(_overlay.rect, _box_add)
			elif not _box_add:
				_clear_selection()   # plain click on empty space
			_overlay.active = false
			_boxing = false
		return
	if _dragged == null:
		return
	if event is InputEventMouseMotion:
		var screen: Vector2 = event.position
		if not _moved and screen.distance_to(_press_screen) > CLICK_SLOP:
			_moved = true
		if _moved:
			var target := _snap(_ev_world(event) + _grab_offset)
			_move_selected(target - _dragged.position)
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _moved:
			_dragged.toggle()
			_select_only(_dragged)   # a plain click on a group member selects just that part
		elif _over_palette():
			_delete_selection()   # dropped on the palette: delete what was dragged
		else:
			_commit()   # moved or newly placed
		_dragged = null

## Touch in the browser: type in the page's own text box, then hand the text to `on_text`
## (called with null when cancelled).
func _web_text(initial: String, multiline: bool, on_text: Callable) -> void:
	_web_edit = on_text
	Mobile.begin_edit(initial, multiline)

## Touch: one line of text typed the same way everywhere (the browser's own box, or a bar at the
## top). `on_text` gets the text, or null if cancelled.
func _text_entry(initial: String, on_text: Callable) -> void:
	if Mobile.web_edit_available():
		_web_text(initial, false, on_text)
		return
	_finish_rename(false)
	var le := LineEdit.new()
	le.text = initial
	_edit = le
	_edit_cb = on_text
	_mount_editor_on_top(le)
	le.grab_focus()
	le.select_all()
	le.text_submitted.connect(func(_t): _finish_rename(true))

## Touch: saving is just a name. Nothing to fill in; refusals are toasts; replacing asks first.
func _mobile_save() -> void:
	var err := Lib.validate(_save_parts(), "x")
	if err != "":
		_toast(err)
		return
	_text_entry("", func(v):
		if v == null:
			return
		var name := Lib.normalize_name(str(v))
		if name == "":
			_toast("Give the component a name.")
		elif Lib.defs.has(name):
			_confirm("Replace '%s'?" % name, "Replace", func(): _do_mobile_save(name))
		else:
			_do_mobile_save(name))

func _do_mobile_save(name: String) -> void:
	var err := _save_component(name)
	if err != "":
		_toast(err)

## A small question bar at the top with a confirming button and Cancel.
func _confirm(question: String, ok_text: String, on_ok: Callable) -> void:
	var bar := PanelContainer.new()
	$UI.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 6)
	bar.z_index = 50
	var row := HBoxContainer.new()
	bar.add_child(row)
	var l := Label.new()
	l.text = question
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	var ok := Button.new()
	ok.text = ok_text
	ok.focus_mode = Control.FOCUS_NONE
	_style_button(ok, true)
	row.add_child(ok)
	var no := Button.new()
	no.text = "Cancel"
	no.focus_mode = Control.FOCUS_NONE
	_style_button(no, true)
	row.add_child(no)
	ok.pressed.connect(func():
		bar.queue_free()
		on_ok.call())
	no.pressed.connect(func(): bar.queue_free())

func _poll_web_edit() -> void:
	if not _web_edit.is_valid():
		return
	var r: Dictionary = Mobile.edit_result()
	if r.get("open", false):
		return
	var cb := _web_edit
	_web_edit = Callable()
	cb.call(r.get("value"))

func _start_rename(s: Node2D) -> void:
	_finish_rename(false)
	_editing = s
	if Mobile.web_edit_available():
		var target := s
		_web_text(s.label_name, s.type_id == "note", func(v):
			if v != null and is_instance_valid(target) and target.label_name != str(v):
				target.label_name = str(v)
				_commit()
			_editing = null)
		return
	if s.type_id == "note":
		_start_note_edit(s)
		return
	_edit = LineEdit.new()
	_edit.text = s.label_name
	_edit.custom_minimum_size = Vector2(140, 0)
	var screen: Vector2 = get_canvas_transform() * s.position
	_edit.position = screen + Vector2(-70, -60)
	if _mobile:
		_mount_editor_on_top(_edit)
	else:
		$UI.add_child(_edit)
	_edit.grab_focus()
	_edit.select_all()
	_edit.text_submitted.connect(func(_t): _finish_rename(true))
	_edit.focus_exited.connect(func(): _finish_rename(true))

## Notes are edited in a multi-line box: click away or press Ctrl+Enter to finish, Esc to cancel.
func _start_note_edit(s: Node2D) -> void:
	var t := TextEdit.new()
	t.text = s.label_name
	t.custom_minimum_size = Vector2(260, 110)
	t.size = Vector2(260, 110)
	var screen: Vector2 = get_canvas_transform() * s.position
	t.position = screen + Vector2(-130, 30)
	if _mobile:
		t.custom_minimum_size = Vector2(0, 56)
		_mount_editor_on_top(t)
	else:
		$UI.add_child(t)
	_edit = t
	t.grab_focus()
	t.select_all()
	t.gui_input.connect(func(ev):
		if ev is InputEventKey and ev.pressed:
			if ev.keycode == KEY_ESCAPE:
				_finish_rename(false)
				get_viewport().set_input_as_handled()
			elif ev.keycode in [KEY_ENTER, KEY_KP_ENTER] and (ev.ctrl_pressed or ev.meta_pressed):
				_finish_rename(true)
				get_viewport().set_input_as_handled())
	t.focus_exited.connect(func(): _finish_rename(true))

## Touch: the text box goes in a bar at the top of the screen (the phone keyboard covers the bottom)
## with a Done button, since there is no Enter or Ctrl+Enter to finish with.
func _mount_editor_on_top(e: Control) -> void:
	var bar := PanelContainer.new()
	$UI.add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 6)   # full width, so the box has room
	bar.z_index = 50
	var row := HBoxContainer.new()
	bar.add_child(row)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.custom_minimum_size.x = 120.0
	row.add_child(e)
	var done := Button.new()
	done.text = "Done"
	done.focus_mode = Control.FOCUS_NONE
	_style_button(done, true)
	row.add_child(done)
	done.pressed.connect(func(): _finish_rename(true))
	_edit_wrap = bar

func _finish_rename(apply: bool) -> void:
	if _edit == null:
		return
	var e := _edit
	_edit = null
	if _edit_wrap != null and is_instance_valid(_edit_wrap):
		_edit_wrap.queue_free()
	_edit_wrap = null
	if _edit_cb.is_valid():
		var cb := _edit_cb
		_edit_cb = Callable()
		e.queue_free()
		cb.call(e.text if apply else null)
		return
	if apply and is_instance_valid(_editing):
		var changed: bool = _editing.label_name != e.text
		_editing.label_name = e.text
		if changed:
			_commit()
	_editing = null
	e.queue_free()

func _components() -> Array:
	return get_children().filter(func(c): return c.is_in_group("components") and not c.is_queued_for_deletion())

func _clear_grid() -> void:
	_clear_selection()
	for c in _components():
		c.queue_free()
	_wires.connections = []
	_wires.reset_sim()
	_commit()

func _build_save_dialog() -> void:
	if _mobile:
		return   # touch saves by typing just a name, like a rename (see _mobile_save)
	var center := CenterContainer.new()
	center.visible = false
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$UI.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.13, 0.17)
	bg.border_color = Color(1.0, 0.2, 0.2)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(6)
	bg.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", bg)
	center.add_child(panel)
	if _mobile:
		bg.set_content_margin_all(8)
	_save_dialog = center
	var col := VBoxContainer.new()
	panel.add_child(col)
	if _mobile:
		col.custom_minimum_size = Vector2(380, 0)   # fixed width so the long lines wrap instead of running off the screen
	var title := Label.new()
	title.text = "Save the circuit as a component.\nSources become inputs, output pins become outputs.\nUse / in the name to put it in a folder. An existing name is replaced."
	if _mobile:
		title.text = "Save as component (/ makes folders)"
	col.add_child(title)
	_save_scope = Label.new()
	_save_scope.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_save_scope)
	var name_edit := LineEdit.new()
	name_edit.name = "NameEdit"
	name_edit.placeholder_text = "Name (use / for folders, e.g. gates/and)"
	name_edit.custom_minimum_size = Vector2(260, 0)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(name_edit)
	var hint := Label.new()
	hint.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(hint)
	name_edit.text_changed.connect(func(t):
		var n := Lib.normalize_name(t)
		hint.text = _replace_hint(n))
	var msg := Label.new()
	msg.add_theme_color_override("font_color", Color(1, 0.4, 0.4))
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(msg)
	var row := HBoxContainer.new()
	col.add_child(row)
	var ok := Button.new()
	ok.text = "Save"
	_style_button(ok)
	row.add_child(ok)
	var cancel := Button.new()
	cancel.text = "Cancel"
	_style_button(cancel)
	row.add_child(cancel)
	var do_save := func():
		var err := _save_component(name_edit.text)
		if err != "":
			msg.text = err
			return
		name_edit.text = ""
		msg.text = ""
		hint.text = ""
		center.visible = false
	ok.pressed.connect(do_save)
	name_edit.text_submitted.connect(func(_t): do_save.call())
	cancel.pressed.connect(func():
		msg.text = ""
		center.visible = false)

## Saves the grid as a component (replacing one with the same name). "/" in the name makes
## folders. Returns "" on success, or a message saying why it could not be saved.
## Text about what saving under `n` does: replaces an existing circuit, and which ports change.
func _replace_hint(n: String) -> String:
	if not Lib.defs.has(n):
		return ""
	var t := "This replaces the existing '%s'." % n
	var d := Lib.port_diff(n, _save_parts())
	if not d.removed.is_empty() or not d.added.is_empty():
		t += "\nPorts change: %s" % _diff_text(d)
		var users := Lib.users_of(n)
		if not users.is_empty():
			t += "\nUsed by: %s. Their wires are re-pointed where unambiguous." % ", ".join(users)
	return t

func _diff_text(d: Dictionary) -> String:
	var bits := []
	if not d.removed.is_empty():
		bits.append("removed " + ", ".join(d.removed))
	if not d.added.is_empty():
		bits.append("added " + ", ".join(d.added))
	return "; ".join(bits)

## What "Save as component" saves: the selected parts, or everything when nothing is selected.
func _save_parts() -> Array:
	var chosen: Array = _sel.filter(func(c): return is_instance_valid(c) and not c.is_queued_for_deletion() and c.is_in_group("components"))
	return chosen if not chosen.is_empty() else _components()

func _update_save_scope() -> void:
	if _save_scope == null:
		return
	var n := _save_parts().size()
	if _sel.filter(func(c): return is_instance_valid(c)).is_empty():
		_save_scope.text = "WARNING: nothing is selected, so EVERYTHING on the grid (%d parts) will be saved.\nSelect just the parts you want first (click, or drag a rectangle) to save only those." % n
		_save_scope.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	else:
		_save_scope.text = "Only the %d selected part%s will be saved." % [n, "" if n == 1 else "s"]
		_save_scope.add_theme_color_override("font_color", Color(0.5, 0.9, 0.6))

func _save_component(raw_name: String) -> String:
	var def_name := Lib.normalize_name(raw_name)
	var everything := _sel.filter(func(c): return is_instance_valid(c)).is_empty()
	var comps := _save_parts()
	var err := Lib.validate(comps, def_name)
	if err != "":
		return err
	var existed := Lib.defs.has(def_name)
	var diff := Lib.port_diff(def_name, comps) if existed else {"removed": [], "added": []}
	Lib.defs[def_name] = Lib.serialize(comps, _wires.connections)
	Lib.migrate_all()   # a GATES/NAND just saved adopts old circuits that used the built-in gate
	# if a port was renamed, point the wires of other circuits at its new name where that is unambiguous
	var repaired := Lib.repair_all() if existed else 0
	Lib.save_defs()
	var parts := def_name.split("/")
	var path := ""
	for i in parts.size() - 1:   # open the folders it is in, so it is visible
		path = parts[i] if path == "" else path + "/" + parts[i]
		_open_folders[path] = true
	_rebuild_custom_palette()
	var note := ("Replaced '%s'" if existed else "Saved '%s'") % def_name
	if repaired > 0:
		note += " (re-pointed wires in %d other circuit%s to its renamed ports)" % [repaired, "" if repaired == 1 else "s"]
	if everything:
		note += ". Nothing was selected, so the whole grid (%d parts) was saved" % comps.size()
	_toast(note, Color(1, 0.8, 0.3) if everything else Color(0.5, 0.9, 0.6))
	if not diff.removed.is_empty() or not diff.added.is_empty():
		var warn := "Ports of '%s' changed: %s." % [def_name, _diff_text(diff)]
		var users := Lib.users_of(def_name)
		if not users.is_empty():
			warn += " Used by %s: check their wiring." % ", ".join(users)
		_toast(warn, Color(1, 0.8, 0.3))
	return ""
