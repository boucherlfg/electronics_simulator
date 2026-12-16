extends Node2D

const SourceScript := preload("res://source.gd")
const CELL := 20.0
const CLICK_SLOP := 4.0   # screen px of movement still counted as a click

var _palette_btn: Button
var _dragged: Node2D = null
var _grab_offset := Vector2.ZERO
var _press_screen := Vector2.ZERO
var _moved := false
var _is_new := false
var _counter := 0
var _edit: LineEdit = null
var _editing: Node2D = null

func _ready() -> void:
	_build_palette()

func _build_palette() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(10, 40)
	$UI.add_child(panel)
	_palette_btn = Button.new()
	_palette_btn.text = "Digital source (drag me)"
	_palette_btn.button_down.connect(_on_palette_down)
	panel.add_child(_palette_btn)

func _snap(p: Vector2) -> Vector2:
	return (p / CELL).round() * CELL

func _on_palette_down() -> void:
	var s := Node2D.new()
	s.set_script(SourceScript)
	add_child(s)
	_counter += 1
	s.label_name = "S%d" % _counter
	s.position = _snap(get_global_mouse_position())
	_begin_drag(s, Vector2.ZERO, true)

func _begin_drag(s: Node2D, offset: Vector2, is_new: bool) -> void:
	_dragged = s
	_grab_offset = offset
	_is_new = is_new
	_moved = is_new
	_press_screen = get_viewport().get_mouse_position()

func _over_palette() -> bool:
	return _palette_btn.get_global_rect().grow(8).has_point(get_viewport().get_mouse_position())

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_finish_rename(false)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var wp := get_global_mouse_position()
		# topmost = last added
		var kids := get_children()
		kids.reverse()
		for c in kids:
			if c.get_script() == SourceScript and c.hit(wp):
				if event.double_click:
					c.toggle()   # undo the toggle from the first click
					_start_rename(c)
					break
				_begin_drag(c, c.position - wp, false)
				move_child(c, -1)
				break

# _input runs before the GUI, so drag motion/release work even over the palette.
func _input(event: InputEvent) -> void:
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
