extends "res://component.gd"
## Note: a sticky label for the grid. It has no pins and takes no part in the simulation.
## Its text (several lines allowed) is kept in label_name.

const PREFIX := "T"
const FONT_SIZE := 16
const LINE_H := 22.0
const PAD := 10.0
const DEFAULT_TEXT := "Note"

func _init() -> void:
	_fit()

func pins() -> Dictionary:
	return {}

func _fit() -> void:
	var font := ThemeDB.fallback_font
	var w := 40.0
	var lines := label_name.split("\n")
	for l in lines:
		w = maxf(w, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x)
	half = Vector2(w / 2.0 + PAD, lines.size() * LINE_H / 2.0 + PAD * 0.6)

func hit(world_pos: Vector2) -> bool:
	_fit()
	return super.hit(world_pos)

func name_hit(_world_pos: Vector2) -> bool:
	return false

## Notes stay upright.
func rotate_cw() -> void:
	pass

func set_quarter_turns(_q: int) -> void:
	pass

func _draw() -> void:
	_fit()
	var r := Rect2(-half, half * 2.0)
	draw_rect(r, Color(0.98, 0.9, 0.45, 0.92))
	draw_rect(r, Color(0.55, 0.45, 0.1), false, 2.0)
	var lines := label_name.split("\n")
	var y := -half.y + PAD * 0.6 + LINE_H / 2.0
	for l in lines:
		draw_aligned_text(l, Vector2(-half.x + PAD, y), FONT_SIZE, Color(0.15, 0.12, 0.02), "l")
		y += LINE_H
	if selected:
		draw_rect(Rect2(-half - Vector2(6, 6), half * 2.0 + Vector2(12, 12)), Color(1.0, 0.9, 0.3), false, 2.0)
