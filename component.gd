extends Node2D
## Base class for placeable components. Subclasses define pins(), evaluate() and _draw().
## A component has a single output level, `value`.

const IN_COLOR := Color(0.35, 0.7, 1.0)
const OUT_COLOR := Color(1.0, 0.6, 0.2)
const HEX_COLOR := Color(0.75, 0.55, 1.0)
const HEX_DIGITS := "0123456789ABCDEF"

var value = false   # false/true for a 1-bit part, an int 0..15 for a hex part
var selected := false:
	set(v):
		selected = v
		queue_redraw()
var quarter_turns := 0   # rotation in 90-degree steps, clockwise
var uid := 0        # stable id used by undo/redo (assigned by the grid)
var type_id := ""   # e.g. "nand" or "custom:<name>"
var half := Vector2(20.0, 20.0)   # half-size of the body (world units)
var label_name := "":
	set(v):
		label_name = v
		queue_redraw()

func _ready() -> void:
	add_to_group("components")

## name -> {kind: "in"/"out", pos: local Vector2 (on a grid point)}
func pins() -> Dictionary:
	return {}

## True for parts with a propagation delay: they only change on simulation ticks.
var ticked := false

## Next output level given input levels (pin name -> bool) and the tick number.
func next_value(_ins: Dictionary, _tick: int):
	return value

## Level on one of this part's output pins.
func out_value(_pin: String):
	return value

## Sets the level this part drives (used for the sources inside saved circuits).
func accept_input(v) -> void:
	value = v

## Width of a pin's signal: 1 for a normal pin, 4 for a hex pin, 0 for a junction (takes the wire's).
func pin_bits(pin: String) -> int:
	return int(pins()[pin].get("bits", 1))

func reset_state() -> void:
	value = false
	queue_redraw()

func pin_global(pin_name: String) -> Vector2:
	return to_global(pins()[pin_name].pos)

## Half-size of the body as it appears on screen (swapped when turned 90/270 degrees).
func rot_half() -> Vector2:
	return Vector2(half.y, half.x) if quarter_turns % 2 == 1 else half

## Screen-space y of the topmost thing on the part (body or pin glyph), negative = above the origin.
func top_extent() -> float:
	var t := -rot_half().y
	for pin in pins().values():
		t = minf(t, pin.pos.rotated(rotation).y - 6.0)
	return t

func rotate_cw() -> void:
	set_quarter_turns(quarter_turns + 1)

func set_quarter_turns(q: int) -> void:
	quarter_turns = posmod(q, 4)
	rotation = quarter_turns * PI / 2.0
	queue_redraw()

func hit(world_pos: Vector2) -> bool:
	var p := to_local(world_pos)
	return absf(p.x) <= half.x and absf(p.y) <= half.y

## True when the world position is over the name drawn above the body.
func name_hit(world_pos: Vector2) -> bool:
	var p := world_pos - global_position   # name is always drawn upright
	var w := ThemeDB.fallback_font.get_string_size(label_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var half_w := maxf(w / 2.0, 16.0) + 4.0
	var top := top_extent()
	return absf(p.x) <= half_w and p.y >= top - 24.0 and p.y <= top

func toggle() -> void:
	pass

## Text is drawn upright whatever the part's rotation.
## `aligned_pos` is the visual centre/edge of the text relative to the part's origin, in screen orientation.
func draw_aligned_text(text: String, aligned_pos: Vector2, size: int, col: Color, anchor := "c") -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := aligned_pos.x
	if anchor == "c":
		x -= w / 2.0
	elif anchor == "r":
		x -= w
	draw_set_transform(Vector2.ZERO, -rotation, Vector2.ONE)
	draw_string(font, Vector2(x, aligned_pos.y + size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## Same, with the position given in the part's own (unrotated) coordinates.
func draw_local_text(text: String, local_pos: Vector2, size: int, col: Color, anchor := "c") -> void:
	draw_aligned_text(text, local_pos.rotated(rotation), size, col, anchor)

func draw_name() -> void:
	if selected:
		draw_rect(Rect2(-half - Vector2(8, 8), half * 2.0 + Vector2(16, 16)), Color(1.0, 0.9, 0.3), false, 2.0)
	if label_name != "":
		draw_aligned_text(label_name, Vector2(0.0, top_extent() - 12.0), 16, Color(0.85, 0.9, 1.0))

## Inputs are blue arrowheads pointing into the part; outputs are orange dots.
func draw_pin(kind: String, pos: Vector2, toward_body: Vector2, bits := 1) -> void:
	if bits > 1:
		draw_arc(pos, 10.0, 0.0, TAU, 20, HEX_COLOR, 2.0)
	if kind == "in":
		var d := toward_body.normalized()
		var n := d.orthogonal()
		draw_colored_polygon(PackedVector2Array([pos + d * 8.0, pos - d * 5.0 + n * 6.0, pos - d * 5.0 - n * 6.0]), IN_COLOR)
	else:
		draw_circle(pos, 6.0, OUT_COLOR)
		draw_circle(pos, 2.5, Color(0.09, 0.10, 0.12))

func level_color() -> Color:
	return Color(0.25, 0.85, 0.4) if value else Color(0.6, 0.65, 0.7)
