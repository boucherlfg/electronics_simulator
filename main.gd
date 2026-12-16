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
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var wp := get_global_mouse_position()
		# topmost = last added
		var kids := get_children()
		kids.reverse()
		for c in kids:
			if c.get_script() == SourceScript and c.hit(wp):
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
