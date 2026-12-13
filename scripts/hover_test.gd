extends Node
## --hovertest (with --demo --scrolltest, which opens the Paleontology window and
## scrolls it; see `UiKit.clear` and `UiKit.reading_tip`). Matt, 2026-12-13:
## "buttons flicker and glitch when hovered". Three parts, all with a still
## pointer:
##   window     a button stays hovered while the window is rebuilt round it
##              (every second); without the fix it was never hovered again
##   tooltip    on a button with a tooltip the window waits, so the tooltip
##              shows and stays (a rebuild took it away)
##   inspector  a button in a dinosaur's inspector stays hovered through its
##              rebuilds (three a second)
## The first and last wait for no tooltip (`UiKit.tip_hold` 0), to see the
## rebuilds. The look is taken at the start of each frame, after the last one
## was drawn, so it sees what the player saw. Prints `HOVERTEST PASS` or `FAIL`.

var hud: Hud
var _frame := 0
var _part := ""
var _at := Vector2(-1, -1)        # where the pointer is, in the viewport
var _panel: Control               # the panel being checked
var _aimed := 0                   # the frame the pointer was put there
var _looked := 0
var _missed := 0
var _tipped := 0                  # frames the tooltip showed
var _seen := {}                   # instance ids of the buttons found under the pointer
var _results: Array[String] = []
var _ok := true


func _ready() -> void:
	# Headless the window is 64 pixels square: the pointer could not reach the
	# panels. Embedded, a tooltip is a window the test can see.
	get_window().size = Vector2i(1600, 900)
	get_viewport().gui_embed_subwindows = true
	get_tree().process_frame.connect(_look)


func _look() -> void:
	_frame += 1
	match _frame:
		50:
			UiKit.tip_hold = 0.0
			_aim("window", hud._window_body, false)
		165:
			_finish()
			_move(Vector2(4, 896))   # off the panels: the tooltip goes
		170:
			UiKit.tip_hold = 8.0
			_aim("tooltip", hud._window_body, true)
		260:
			_finish()
			var d: Dinosaur = null
			for x: Dinosaur in Game.dinosaurs:
				if not x.dead:
					d = x
					break
			Game.select(d)
		275:
			UiKit.tip_hold = 0.0
			_aim("inspector", hud._info_body, false)
		392:
			_finish()
			UiKit.tip_hold = 8.0
			print("HOVERTEST %s (%s)" % ["PASS" if _ok else "FAIL", ", ".join(_results)])
	if _panel != null and _frame - _aimed >= 2:
		_check()


## Puts the pointer on the middle of the button nearest the middle of `panel`'s
## visible part (one with a tooltip if `tip`, otherwise any).
func _aim(part: String, panel: Control, tip: bool) -> void:
	_part = part
	_panel = panel
	_aimed = _frame
	_looked = 0
	_missed = 0
	_tipped = 0
	_seen.clear()
	var view := _view_rect(panel)
	var best: Button = null
	for b in _buttons(panel):
		var r := _rect(b)
		if view.encloses(r) and (b.tooltip_text != "" or not tip) \
				and (best == null or r.get_center().distance_to(view.get_center()) < _rect(best).get_center().distance_to(view.get_center())):
			best = b
	if best == null:
		_ok = false
		_results.append("%s: no button to point at FAIL" % part)
		_panel = null
		return
	_at = _rect(best).get_center()
	_move(_at)


func _move(at: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = at
	mm.global_position = at
	mm.relative = Vector2(1, 0)
	# Headless there is no real mouse: Input keeps the pointer's place from the
	# event, and the viewport is told directly. On a screen the mouse goes there.
	Input.warp_mouse(at)
	Input.parse_input_event(mm)
	get_viewport().push_input(mm)


func _check() -> void:
	var under: Button = null
	for b in _buttons(_panel):
		if _rect(b).has_point(_at):
			under = b
	if under == null:
		return   # the rows moved: nothing there to be hovered
	_looked += 1
	_seen[under.get_instance_id()] = true
	if not under.is_hovered():
		_missed += 1
	for w in under.get_children(true):
		if w is Window and (w as Window).visible:
			_tipped += 1


func _finish() -> void:
	if _panel == null:
		return
	var rebuilds := _seen.size() - 1
	var good := _looked > 60 and _missed == 0
	match _part:
		"window":
			good = good and rebuilds >= 1
		"inspector":
			good = good and rebuilds >= 4
		"tooltip":
			# The tooltip shows after half a second (30 frames) and stays.
			good = good and rebuilds == 0 and _tipped >= _looked - 40 and _tipped > 0
	_ok = _ok and good
	_results.append("%s: %d frames, %d unhovered, %d rebuilds, tooltip %d frames%s" % [_part, _looked, _missed, rebuilds, _tipped, "" if good else " FAIL"])
	_panel = null


func _buttons(panel: Control) -> Array[Button]:
	var out: Array[Button] = []
	var stack: Array[Node] = [panel]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and (n as Button).is_visible_in_tree() and not (n as Button).disabled:
			out.append(n as Button)
		stack.append_array(n.get_children())
	return out


## A control's rectangle in the viewport (the Hud is scaled by the interface size).
func _rect(c: Control) -> Rect2:
	var xf := c.get_global_transform_with_canvas()
	return Rect2(xf.origin, c.size * xf.get_scale())


## The part of `panel` that shows: inside its scroll container if it has one.
func _view_rect(panel: Control) -> Rect2:
	var p: Node = panel
	while p != null and not (p is ScrollContainer):
		p = p.get_parent()
	return _rect(p as Control) if p != null else _rect(panel)
