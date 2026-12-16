extends Node2D

const SourceScript := preload("res://source.gd")
const OutputScript := preload("res://output.gd")
const CELL := 20.0
const CLICK_SLOP := 4.0   # screen px of movement still counted as a click

var _palette: Control
var _wires: Node2D
const PIN_RADIUS := 10.0
var _dragged: Node2D = null
var _grab_offset := Vector2.ZERO
var _press_screen := Vector2.ZERO
var _moved := false
var _is_new := false
var _counters := {}
var _edit: LineEdit = null
var _editing: Node2D = null

func _ready() -> void:
	_wires = Node2D.new()
	_wires.set_script(preload("res://wires.gd"))
	add_child(_wires)
	_build_palette()
	_build_info()

func _build_palette() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(10, 10)
	$UI.add_child(panel)
	_palette = panel
	var box := VBoxContainer.new()
	panel.add_child(box)
	_add_palette_button(box, "Digital source (drag me)", SourceScript)
	_add_palette_button(box, "Output pin (drag me)", OutputScript)

func _style_button(b: Button) -> void:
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
		sb.content_margin_left = 10.0
		sb.content_margin_right = 10.0
		sb.content_margin_top = 4.0
		sb.content_margin_bottom = 4.0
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
	$UI/Help.reparent(panel, false)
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

func _add_palette_button(box: Control, text: String, script: Script) -> void:
	var b := Button.new()
	b.text = text
	_style_button(b)
	b.button_down.connect(_on_palette_down.bind(script))
	box.add_child(b)

func _snap(p: Vector2) -> Vector2:
	return (p / CELL).round() * CELL

func _on_palette_down(script: Script) -> void:
	var s := Node2D.new()
	s.set_script(script)
	add_child(s)
	_counters[script] = _counters.get(script, 0) + 1
	s.label_name = "%s%d" % [script.PREFIX, _counters[script]]
	s.position = _snap(get_global_mouse_position())
	_begin_drag(s, Vector2.ZERO, true)

func _begin_drag(s: Node2D, offset: Vector2, is_new: bool) -> void:
	_dragged = s
	_grab_offset = offset
	_is_new = is_new
	_moved = is_new
	_press_screen = get_viewport().get_mouse_position()

func _over_palette() -> bool:
	return _palette.get_global_rect().grow(8).has_point(get_viewport().get_mouse_position())

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_finish_rename(false)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var wp := get_global_mouse_position()
		# topmost = last added
		var kids := get_children()
		kids.reverse()
		if not event.double_click:
			for c in kids:
				if c.is_in_group("components") and c.pin_position().distance_to(wp) <= PIN_RADIUS:
					_wires.preview_from = c
					return
		for c in kids:
			if c.is_in_group("components") and c.hit(wp):
				if event.double_click:
					c.toggle()   # undo the toggle from the first click
					_start_rename(c)
					break
				_begin_drag(c, c.position - wp, false)
				move_child(c, -1)
				break

# _input runs before the GUI, so drag motion/release work even over the palette.
func _input(event: InputEvent) -> void:
	if _wires.preview_from != null:
		if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			var wp := get_global_mouse_position()
			for c in get_children():
				if c.is_in_group("components") and c != _wires.preview_from \
						and c.pin_position().distance_to(wp) <= PIN_RADIUS:
					_wires.connect_pins(_wires.preview_from, c)
					break
			_wires.preview_from = null
		return
	if _dragged == null:
		return
	if event is InputEventMouseMotion:
		var screen := get_viewport().get_mouse_position()
		if not _moved and screen.distance_to(_press_screen) > CLICK_SLOP:
			_moved = true
		if _moved:
			_dragged.position = _snap(get_global_mouse_position() + _grab_offset)
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _moved:
			_dragged.toggle()
		elif _over_palette():
			_wires.remove_for(_dragged)
			_dragged.queue_free()   # dropped back on the palette: delete
		_dragged = null

func _start_rename(s: Node2D) -> void:
	_finish_rename(false)
	_editing = s
	_edit = LineEdit.new()
	_edit.text = s.label_name
	_edit.custom_minimum_size = Vector2(140, 0)
	var screen: Vector2 = get_canvas_transform() * s.position
	_edit.position = screen + Vector2(-70, -60)
	$UI.add_child(_edit)
	_edit.grab_focus()
	_edit.select_all()
	_edit.text_submitted.connect(func(_t): _finish_rename(true))
	_edit.focus_exited.connect(func(): _finish_rename(true))

func _finish_rename(apply: bool) -> void:
	if _edit == null:
		return
	var e := _edit
	_edit = null
	if apply and is_instance_valid(_editing):
		_editing.label_name = e.text
	_editing = null
	e.queue_free()
