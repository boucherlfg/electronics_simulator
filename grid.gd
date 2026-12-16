extends Node2D
## Draws an infinite grid covering the visible area.

const CELL := 20.0          # world units per minor cell
const MAJOR_EVERY := 5      # minor cells per major line
const MIN_SCREEN_SPACING := 8.0

const BG_COLOR := Color(0.09, 0.10, 0.12)
const MINOR_COLOR := Color(1, 1, 1, 0.07)
const MAJOR_COLOR := Color(1, 1, 1, 0.18)
const AXIS_COLOR := Color(0.9, 0.4, 0.3, 0.7)

var _last_xform := Transform2D()

func _process(_delta: float) -> void:
	var xf := get_canvas_transform()
	if xf != _last_xform:
		_last_xform = xf
		queue_redraw()

func _draw() -> void:
	var inv := get_canvas_transform().affine_inverse()
	var screen := get_viewport_rect()
	var tl := inv * screen.position
	var br := inv * screen.end
	var zoom_x := get_canvas_transform().x.x
	var w := 1.0 / zoom_x

	draw_rect(Rect2(tl, br - tl), BG_COLOR)

	var show_minor := CELL * zoom_x >= MIN_SCREEN_SPACING
	var i0 := int(floor(tl.x / CELL))
	var i1 := int(ceil(br.x / CELL))
	for i in range(i0, i1 + 1):
		var x := i * CELL
		if i == 0:
			draw_line(Vector2(x, tl.y), Vector2(x, br.y), AXIS_COLOR, w * 2.0)
		elif i % MAJOR_EVERY == 0:
			draw_line(Vector2(x, tl.y), Vector2(x, br.y), MAJOR_COLOR, w)
		elif show_minor:
			draw_line(Vector2(x, tl.y), Vector2(x, br.y), MINOR_COLOR, w)
	var j0 := int(floor(tl.y / CELL))
	var j1 := int(ceil(br.y / CELL))
	for j in range(j0, j1 + 1):
		var y := j * CELL
		if j == 0:
			draw_line(Vector2(tl.x, y), Vector2(br.x, y), AXIS_COLOR, w * 2.0)
		elif j % MAJOR_EVERY == 0:
			draw_line(Vector2(tl.x, y), Vector2(br.x, y), MAJOR_COLOR, w)
		elif show_minor:
			draw_line(Vector2(tl.x, y), Vector2(br.x, y), MINOR_COLOR, w)
