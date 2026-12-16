extends Node2D
## Digital source: a 2x2-cell box with one output pin on the right.
## Click to toggle between 0 and 1.

const HALF := 20.0                 # half size of the body (world units)
const PIN := Vector2(40.0, 0.0)    # output pin, lands on a grid point

const PREFIX := "S"
const PIN_KIND := "out"

var value := false
var label_name := "":
	set(v):
		label_name = v
		queue_redraw()

func _ready() -> void:
	add_to_group("components")

func hit(world_pos: Vector2) -> bool:
	var p := to_local(world_pos)
	return absf(p.x) <= HALF and absf(p.y) <= HALF

## True when the world position is over the name drawn above the box.
func name_hit(world_pos: Vector2) -> bool:
	var p := to_local(world_pos)
	var w := ThemeDB.fallback_font.get_string_size(label_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var half_w := maxf(w / 2.0, 16.0) + 4.0
	return absf(p.x) <= half_w and p.y >= -HALF - 24.0 and p.y <= -HALF

func toggle() -> void:
	value = not value
	queue_redraw()

func pin_position() -> Vector2:
	return to_global(PIN)

func _draw() -> void:
	var on_col := Color(0.25, 0.85, 0.4)
	var off_col := Color(0.25, 0.28, 0.33)
	var line_col := on_col if value else Color(0.6, 0.65, 0.7)
	draw_line(Vector2(HALF, 0), PIN, line_col, 2.0)
	draw_rect(Rect2(-HALF, -HALF, HALF * 2, HALF * 2), on_col if value else off_col)
	draw_rect(Rect2(-HALF, -HALF, HALF * 2, HALF * 2), line_col, false, 2.0)
	draw_circle(PIN, 4.0, line_col)
	var font := ThemeDB.fallback_font
	var text := "1" if value else "0"
	var col := Color.BLACK if value else Color.WHITE
	draw_string(font, Vector2(-HALF, 8.0), text, HORIZONTAL_ALIGNMENT_CENTER, HALF * 2, 24, col)
	if label_name != "":
		draw_string(font, Vector2(-HALF - 40.0, -HALF - 6.0), label_name, HORIZONTAL_ALIGNMENT_CENTER, HALF * 2 + 80.0, 16, Color(0.85, 0.9, 1.0))
