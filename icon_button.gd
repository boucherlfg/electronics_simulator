extends Button
## A square touch button that draws a vector icon instead of a word. `tap` fires on a normal tap;
## holding it for a moment fires `held` instead (the name is shown, nothing happens).

const Mobile := preload("res://mobile.gd")

signal tap
signal held

const HOLD_MS := 500

var kind := "":
	set(v):
		kind = v
		queue_redraw()
var active := false:          # toggle look (Parts, Select, Wire); the owner flips it
	set(v):
		active = v
		queue_redraw()
var title := ""
var _down_at := -1
var _held := false

func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(44, 44)
	flat = true

func _ready() -> void:
	button_down.connect(func():
		_down_at = Time.get_ticks_msec()
		_held = false
		set_process(true))
	button_up.connect(func():
		_down_at = -1
		set_process(false))
	set_process(false)

func _process(_d: float) -> void:
	if _down_at >= 0 and not _held and Time.get_ticks_msec() - _down_at >= HOLD_MS:
		_held = true
		Mobile.buzz(40)
		held.emit()

func _pressed() -> void:
	if _held:
		_held = false
		return
	Mobile.buzz()
	tap.emit()

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := Color(0.18, 0.2, 0.25)
	if active:
		bg = Color(0.55, 0.14, 0.14)
	elif is_pressed() and not disabled:
		bg = Color(0.12, 0.13, 0.17)
	elif is_hovered() and not disabled:
		bg = Color(0.26, 0.29, 0.36)
	draw_rect(r, bg)
	draw_rect(r, Color(1.0, 0.2, 0.2, 0.35 if disabled else 1.0), false, 2.0)
	var col := Color(0.95, 0.95, 0.95, 0.3 if disabled else 1.0)
	var c := size / 2.0
	var u := minf(size.x, size.y) / 2.0 - 9.0   # half-size of the glyph
	_glyph(c, u, col)

func _line(a: Vector2, b: Vector2, col: Color) -> void:
	draw_line(a, b, col, 2.0, true)

func _glyph(c: Vector2, u: float, col: Color) -> void:
	match kind:
		"play":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-u * 0.7, -u), c + Vector2(u, 0), c + Vector2(-u * 0.7, u)]), col)
		"pause":
			draw_rect(Rect2(c + Vector2(-u * 0.8, -u), Vector2(u * 0.6, u * 2)), col)
			draw_rect(Rect2(c + Vector2(u * 0.2, -u), Vector2(u * 0.6, u * 2)), col)
		"step":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-u, -u), c + Vector2(u * 0.6, 0), c + Vector2(-u, u)]), col)
			draw_rect(Rect2(c + Vector2(u * 0.6, -u), Vector2(u * 0.4, u * 2)), col)
		"reset":
			draw_arc(c, u * 0.85, -PI * 0.2, PI * 1.5, 24, col, 2.0, true)
			var tip := c + Vector2(cos(-PI * 0.2), sin(-PI * 0.2)) * u * 0.85
			draw_colored_polygon(PackedVector2Array([tip + Vector2(-u * 0.5, -u * 0.2), tip + Vector2(u * 0.5, -u * 0.5), tip + Vector2(u * 0.2, u * 0.5)]), col)
		"undo", "redo":
			var f := 1.0 if kind == "undo" else -1.0
			_line(c + Vector2(-f * u * 0.9, -u * 0.2), c + Vector2(f * u * 0.4, -u * 0.2), col)
			_line(c + Vector2(f * u * 0.4, -u * 0.2), c + Vector2(f * u, u * 0.4), col)
			_line(c + Vector2(f * u, u * 0.4), c + Vector2(f * u * 0.2, u * 0.9), col)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-f * u, -u * 0.2), c + Vector2(-f * u * 0.4, -u * 0.8), c + Vector2(-f * u * 0.4, u * 0.4)]), col)
		"parts":
			_line(c + Vector2(-u, 0), c + Vector2(u, 0), col)
			_line(c + Vector2(0, -u), c + Vector2(0, u), col)
		"select":
			for i in 4:
				var a := [Vector2(-u, -u), Vector2(u, -u), Vector2(u, u), Vector2(-u, u)]
				var b: Vector2 = a[(i + 1) % 4]
				var p: Vector2 = a[i]
				for k in 3:
					var t0 := float(k) / 3.0
					var t1 := t0 + 0.2
					_line(c + p.lerp(b, t0 + 0.05), c + p.lerp(b, t1 + 0.1), col)
		"wire":
			draw_polyline(PackedVector2Array([c + Vector2(-u, u * 0.6), c + Vector2(-u * 0.3, u * 0.6), c + Vector2(-u * 0.3, -u * 0.6), c + Vector2(u * 0.4, -u * 0.6), c + Vector2(u * 0.4, u * 0.2), c + Vector2(u, u * 0.2)]), col, 2.0, true)
			draw_circle(c + Vector2(-u, u * 0.6), 2.5, col)
			draw_circle(c + Vector2(u, u * 0.2), 2.5, col)
		"rotate":
			draw_arc(c, u * 0.8, PI * 0.1, PI * 1.6, 20, col, 2.0, true)
			var t := c + Vector2(cos(PI * 0.1), sin(PI * 0.1)) * u * 0.8
			draw_colored_polygon(PackedVector2Array([t + Vector2(-u * 0.5, -u * 0.1), t + Vector2(u * 0.5, -u * 0.1), t + Vector2(0, u * 0.6)]), col)
		"copy":
			draw_rect(Rect2(c + Vector2(-u, -u), Vector2(u * 1.3, u * 1.3)), col, false, 2.0)
			draw_rect(Rect2(c + Vector2(-u * 0.3, -u * 0.3), Vector2(u * 1.3, u * 1.3)), col, false, 2.0)
		"cut":
			draw_circle(c + Vector2(-u * 0.5, u * 0.6), u * 0.35, col)
			draw_circle(c + Vector2(u * 0.5, u * 0.6), u * 0.35, col)
			_line(c + Vector2(-u * 0.5, u * 0.3), c + Vector2(u * 0.6, -u), col)
			_line(c + Vector2(u * 0.5, u * 0.3), c + Vector2(-u * 0.6, -u), col)
		"paste":
			draw_rect(Rect2(c + Vector2(-u * 0.8, -u * 0.8), Vector2(u * 1.6, u * 1.9)), col, false, 2.0)
			draw_rect(Rect2(c + Vector2(-u * 0.35, -u), Vector2(u * 0.7, u * 0.4)), col)
			_line(c + Vector2(-u * 0.4, 0), c + Vector2(u * 0.4, 0), col)
			_line(c + Vector2(-u * 0.4, u * 0.5), c + Vector2(u * 0.4, u * 0.5), col)
		"dup":
			draw_rect(Rect2(c + Vector2(-u, -u), Vector2(u * 1.4, u * 1.4)), col, false, 2.0)
			_line(c + Vector2(u * 0.5, -u * 0.1), c + Vector2(u * 0.5, u), col)
			_line(c + Vector2(u * 0.0, u * 0.45), c + Vector2(u, u * 0.45), col)
			_line(c + Vector2(u * 0.5, u * 0.45) + Vector2(0, 0), c + Vector2(u * 0.5, u * 0.45), col)
		"delete":
			_line(c + Vector2(-u, -u * 0.6), c + Vector2(u, -u * 0.6), col)
			_line(c + Vector2(-u * 0.3, -u * 0.6), c + Vector2(-u * 0.3, -u), col)
			_line(c + Vector2(u * 0.3, -u * 0.6), c + Vector2(u * 0.3, -u), col)
			draw_polyline(PackedVector2Array([c + Vector2(-u * 0.7, -u * 0.6), c + Vector2(-u * 0.55, u), c + Vector2(u * 0.55, u), c + Vector2(u * 0.7, -u * 0.6)]), col, 2.0, true)
		"decompose":
			var s := u * 0.8
			for p in [Vector2(-u, -u), Vector2(u - s, -u), Vector2(-u, u - s), Vector2(u - s, u - s)]:
				draw_rect(Rect2(c + p, Vector2(s, s)), col, false, 2.0)
		"rename":
			_line(c + Vector2(-u, u), c + Vector2(u * 0.7, -u * 0.7), col)
			_line(c + Vector2(-u * 0.6, u), c + Vector2(u, -u * 0.6), col)
			_line(c + Vector2(-u, u), c + Vector2(-u * 0.6, u), col)
			_line(c + Vector2(-u, u), c + Vector2(-u, u * 0.6), col)
			_line(c + Vector2(u * 0.7, -u * 0.7), c + Vector2(u, -u * 0.6), col)
		"info":
			draw_circle(c + Vector2(0, -u * 0.75), 2.2, col)
			_line(c + Vector2(0, -u * 0.2), c + Vector2(0, u), col)
		"menu":
			for y in [-0.7, 0.0, 0.7]:
				_line(c + Vector2(-u, u * y), c + Vector2(u, u * y), col)
		"save":
			draw_rect(Rect2(c + Vector2(-u, -u), Vector2(u * 2, u * 2)), col, false, 2.0)
			draw_rect(Rect2(c + Vector2(-u * 0.5, -u), Vector2(u, u * 0.7)), col)
			draw_rect(Rect2(c + Vector2(-u * 0.5, u * 0.1), Vector2(u, u * 0.9)), col, false, 2.0)
		"clear":
			_line(c + Vector2(-u * 0.8, -u * 0.8), c + Vector2(u * 0.8, u * 0.8), col)
			_line(c + Vector2(u * 0.8, -u * 0.8), c + Vector2(-u * 0.8, u * 0.8), col)
		"console":
			draw_polyline(PackedVector2Array([c + Vector2(-u, -u * 0.6), c + Vector2(-u * 0.2, 0), c + Vector2(-u, u * 0.6)]), col, 2.0, true)
			_line(c + Vector2(u * 0.1, u * 0.7), c + Vector2(u, u * 0.7), col)
