extends RefCounted
## Phone and tablet layout: used when the main pointer is a finger (touch device). Add ?ui=mobile or
## ?ui=desktop to the page address to force one or the other.

static var override := -1   # tests: 1 forces the touch layout, 0 the desktop one, -1 detects
static var _cached := -1

const SCALE_SIZE := Vector2i(640, 360)   # the layout is drawn as if the screen were this big (bigger buttons)

static func active() -> bool:
	if override >= 0:
		return override == 1
	if _cached < 0:
		_cached = 0
		if OS.has_feature("web"):
			var v = JavaScriptBridge.eval("(function(){var p=new URLSearchParams(location.search).get('ui');" \
				+ "if(p==='mobile')return 1;if(p==='desktop')return 0;" \
				+ "return window.matchMedia('(pointer: coarse)').matches?1:0;})()")
			_cached = 1 if int(v) == 1 else 0
		elif DisplayServer.is_touchscreen_available():
			_cached = 1
	return _cached == 1

## Draw the interface larger so fingers can hit it: the window behaves as a 640x360 screen that grows
## to fill whatever shape the phone is.
static func apply_scale(win: Window) -> void:
	if not active() or win == null:
		return
	win.content_scale_size = SCALE_SIZE
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

## A short buzz as feedback for a tap (phones that support it; elsewhere nothing happens).
static func buzz(ms := 15) -> void:
	if active():
		Input.vibrate_handheld(ms)
