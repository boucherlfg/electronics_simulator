extends Node2D
## Base class for placeable components. Subclasses define pins(), evaluate() and _draw().
## A component has a single output level, `value`.

var value := false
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
func next_value(_ins: Dictionary, _tick: int) -> bool:
	return value

## Level on one of this part's output pins.
func out_value(_pin: String) -> bool:
	return value

func reset_state() -> void:
	value = false
	queue_redraw()

func pin_global(pin_name: String) -> Vector2:
	return to_global(pins()[pin_name].pos)

func hit(world_pos: Vector2) -> bool:
	var p := to_local(world_pos)
	return absf(p.x) <= half.x and absf(p.y) <= half.y

## True when the world position is over the name drawn above the body.
func name_hit(world_pos: Vector2) -> bool:
	var p := to_local(world_pos)
	var w := ThemeDB.fallback_font.get_string_size(label_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var half_w := maxf(w / 2.0, 16.0) + 4.0
	return absf(p.x) <= half_w and p.y >= -half.y - 24.0 and p.y <= -half.y

func toggle() -> void:
	pass

func draw_name() -> void:
	if label_name != "":
		draw_string(ThemeDB.fallback_font, Vector2(-80.0, -half.y - 6.0), label_name,
				HORIZONTAL_ALIGNMENT_CENTER, 160.0, 16, Color(0.85, 0.9, 1.0))

func level_color() -> Color:
	return Color(0.25, 0.85, 0.4) if value else Color(0.6, 0.65, 0.7)
