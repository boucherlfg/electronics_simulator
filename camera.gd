extends Camera2D
## Pan and zoom camera for the circuit grid.

const MIN_ZOOM := 0.1
const MAX_ZOOM := 8.0
const ZOOM_STEP := 1.15

var _dragging := false
var pinching := false      # two fingers are down: the grid is being panned and zoomed
var _touches := {}         # finger index -> screen position
var _pinch_dist := 0.0
var _pinch_mid := Vector2.ZERO
var zoom_locked := false   # true while the help page is open: the wheel scrolls the help, not the grid

func _ready() -> void:
	make_current()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if not zoom_locked:
					_zoom_at(mb.position, ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				if not zoom_locked:
					_zoom_at(mb.position, 1.0 / ZOOM_STEP)
			MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT:
				_dragging = mb.pressed
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
		else:
			_touches.erase(st.index)
		if _touches.size() >= 2:
			var pts: Array = _touches.values()
			_pinch_dist = maxf((pts[0] as Vector2).distance_to(pts[1]), 1.0)
			_pinch_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) / 2.0
			pinching = true
		elif _touches.is_empty():
			pinching = false   # the last finger is up
	elif event is InputEventScreenDrag and not zoom_locked:
		var sd := event as InputEventScreenDrag
		if _touches.has(sd.index):
			_touches[sd.index] = sd.position
		if pinching and _touches.size() >= 2:
			var pts2: Array = _touches.values()
			var dist := maxf((pts2[0] as Vector2).distance_to(pts2[1]), 1.0)
			var mid := ((pts2[0] as Vector2) + (pts2[1] as Vector2)) / 2.0
			position -= (mid - _pinch_mid) / zoom.x
			_zoom_at(mid, dist / _pinch_dist)
			_pinch_dist = dist
			_pinch_mid = mid
	elif event is InputEventMouseMotion and _dragging:
		position -= (event as InputEventMouseMotion).relative / zoom.x
	elif event is InputEventPanGesture and not zoom_locked:
		position += (event as InputEventPanGesture).delta * 10.0 / zoom.x
	elif event is InputEventMagnifyGesture and not zoom_locked:
		_zoom_at(get_viewport().get_mouse_position(), (event as InputEventMagnifyGesture).factor)

## Pan by a screen-space movement (one finger dragging the empty grid).
func pan_by(screen_delta: Vector2) -> void:
	position -= screen_delta / zoom.x

## Zoom keeping the world point under `screen_pos` fixed.
func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var center := get_viewport_rect().size / 2.0
	var world := position + (screen_pos - center) / zoom.x
	var z := clampf(zoom.x * factor, MIN_ZOOM, MAX_ZOOM)
	zoom = Vector2(z, z)
	position = world - (screen_pos - center) / z
