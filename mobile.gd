extends RefCounted
## Phone and tablet layout: used when the main pointer is a finger (touch device). Add ?ui=mobile or
## ?ui=desktop to the page address to force one or the other.

static var override := -1   # tests: 1 forces the touch layout, 0 the desktop one, -1 detects
static var _cached := -1

const SCALE_LANDSCAPE := Vector2i(600, 340)   # the layout is drawn as if the screen were this big (bigger buttons)
const SCALE_PORTRAIT := Vector2i(340, 600)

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
	win.content_scale_size = SCALE_PORTRAIT if win.size.y > win.size.x else SCALE_LANDSCAPE
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

## A short buzz as feedback for a tap (phones that support it; elsewhere nothing happens).
static func buzz(ms := 15) -> void:
	if active():
		Input.vibrate_handheld(ms)

# ---------- text entry through the browser ----------
# Godot's own text boxes do not get phone keyboards reliably, so on a phone in the browser the
# text is typed in a real <input> pinned to the top of the page (which the keyboard never hides).

static func web_edit_available() -> bool:
	return active() and OS.has_feature("web")

## Opens the browser text box. Poll `edit_result()` until it reports it is finished.
static func begin_edit(initial: String, multiline: bool) -> void:
	var js := """(function(init, multi){
var old = document.getElementById('esim-edit'); if (old) old.remove();
var d = document.createElement('div'); d.id = 'esim-edit';
d.style.cssText = 'position:fixed;left:0;right:0;top:0;z-index:99999;display:flex;gap:6px;padding:6px;background:#1f2430;border-bottom:2px solid #f33;font-family:sans-serif';
var i = document.createElement(multi ? 'textarea' : 'input'); i.value = init;
if (multi) i.rows = 3;
i.style.cssText = 'flex:1;min-width:0;font-size:18px;padding:8px;background:#0f1117;color:#fff;border:1px solid #888;border-radius:4px';
function btn(t){ var b = document.createElement('button'); b.textContent = t;
  b.style.cssText = 'font-size:16px;padding:8px 12px;background:#2a2f3a;color:#fff;border:2px solid #f33;border-radius:4px'; return b; }
var ok = btn('Done'), no = btn('Cancel');
window.__esimEdit = {open: true, value: null};
function finish(v){ d.remove(); window.__esimEdit = {open: false, value: v}; }
ok.onclick = function(){ finish(i.value); };
no.onclick = function(){ finish(null); };
i.onkeydown = function(e){ if (e.key === 'Enter' && !multi){ e.preventDefault(); finish(i.value); } };
d.appendChild(i); d.appendChild(ok); d.appendChild(no); document.body.appendChild(d);
i.focus(); i.select();
})(""" + JSON.stringify(initial) + "," + ("true" if multiline else "false") + ")"
	JavaScriptBridge.eval(js, true)

## {open: bool, value: String or null (cancelled)}; open is false once Done or Cancel was pressed.
static func edit_result() -> Dictionary:
	var s = JavaScriptBridge.eval("JSON.stringify(window.__esimEdit || {open:false,value:null})", true)
	var d = JSON.parse_string(str(s))
	return d if d is Dictionary else {"open": false, "value": null}
