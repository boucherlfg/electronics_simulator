extends Node2D
## Output pin: a 2x2-cell box with one input pin on the left.
## Shows the level on its input (0 until wires exist).

const HALF := 20.0
const PIN := Vector2(-40.0, 0.0)   # input pin, lands on a grid point
const PREFIX := "O"
const PIN_KIND := "in"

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
	pass   # outputs are driven by the circuit, not clicks

func pin_position() -> Vector2:
	return to_global(PIN)

func _draw() -> void:
	var line_col := Color(1.0, 0.75, 0.2) if value else Color(0.6, 0.65, 0.7)
	draw_line(PIN, Vector2(-HALF, 0), line_col, 2.0)
	draw_circle(PIN, 4.0, line_col)
	draw_rect(Rect2(-HALF, -HALF, HALF * 2, HALF * 2), Color(1.0, 0.75, 0.2) if value else Color(0.25, 0.28, 0.33))
	draw_rect(Rect2(-HALF, -HALF, HALF * 2, HALF * 2), line_col, false, 2.0)
	var font := ThemeDB.fallback_font
	var col := Color.BLACK if value else Color.WHITE
	draw_string(font, Vector2(-HALF, 8.0), "1" if value else "0", HORIZONTAL_ALIGNMENT_CENTER, HALF * 2, 24, col)
	if label_name != "":
		draw_string(font, Vector2(-HALF - 40.0, -HALF - 6.0), label_name, HORIZONTAL_ALIGNMENT_CENTER, HALF * 2 + 80.0, 16, Color(0.85, 0.9, 1.0))
