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
## Then the map's header shows only while the pointer is on the map, and the
## window is as tall as what it holds, and the dock's foot button shows and hides
## the names (Matt, 2026-12-15: less intrusive panes).
## The Paths instructions must wrap inside a narrow tiled window. Manager
## refreshes must keep controls and point at the latest advice.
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
			hud.show_minimap(true)
			_move(_rect(hud.minimap).get_center())
		397:
			# The map's header (overlay list, Larger) shows only while pointed at.
			var shown := hud._map_head.visible
			_result("idle guest report", hud._guests.tooltip_text.is_empty())
			_move(_rect(hud._guests).get_center())
			_result("map header", shown)
		402:
			_result("map header hides", not hud._map_head.visible)
			_result("guest report on hover", hud._guests.tooltip_text.begins_with("Guests in the park:"))
			_move(Vector2(800, 450))
			hud.open_window("goals")   # shorter than the usual height (after --scrolltest's last look)
		407:
			# The window is only as tall as what it holds, up to the usual height.
			var want := minf(hud._window_body.get_combined_minimum_size().y, 440.0)
			_result("window fits (%d of %d)" % [hud._window_scroll.size.y, want], absf(hud._window_scroll.size.y - want) <= 2.0)
			hud._dock_toggle.pressed.emit()   # the dock widens to show the names
		412:
			var b: Button = hud._dock["park"]
			_result("dock names (%d px)" % hud._dock_panel.size.x, Settings.dock_labels and b.text == "Park" and hud._dock_panel.size.x > 120.0 \
				and hud._window.position.x >= hud._dock_panel.get_rect().end.x)
			hud._dock_toggle.pressed.emit()
		414:
			_result("dock icons (%d px)" % hud._dock_panel.size.x, not Settings.dock_labels and (hud._dock["park"] as Button).text == "" \
				and hud._dock_panel.size.x < 60.0 and hud._window.position.x < hud._dock_panel.position.x + 70.0)
			get_window().size = Vector2i(932, 1005)
			hud.build_tool.fake_pointer = Vector2(466, 502)
			hud.build_tool.set_tool("path")
		419:
			var hint := _rect(hud._hint_panel)
			_result("path hint %s" % hint, hud._hint_panel.is_visible_in_tree() and hud._hint.get_line_count() > 1 \
				and get_viewport().get_visible_rect().encloses(hint))
			_manager_refresh()
			print("HOVERTEST %s (%s)" % ["PASS" if _ok else "FAIL", ", ".join(_results)])
	if _panel != null and _frame - _aimed >= 2:
		_check()


## Use a fixed review at the end of the run so that the test can change
## the destination without changing either the problem or the button label.
func _manager_refresh() -> void:
	var m := Game.manager
	m.items.clear()
	m._add(m.items, "test", "build", 1, 1.0, "First", "Reason", {}, {"window": "goals"})
	m._add(m.items, "other", "build", 1, 0.5, "Second", "Another reason")
	hud.open_window("manager")
	var body := hud._window_body
	var first := hud._manager_page.cards[0]
	hud._fill_window()
	_result("unchanged advice retained", hud._manager_page.cards[0] == first)
	m.items[0]["text"] = "New reason"
	m.items.reverse()
	hud._fill_window()
	_result("advice moved in place", hud._manager_page.cards[1] == first and first.reason.text == "New reason" \
		and first.panel.get_index() > hud._manager_page.cards[0].panel.get_index())
	m.asked.append({"q": "Where?", "text": "Here.", "advice": "test", "show": {}})
	hud._fill_window()
	m.items[1]["show"] = {"window": "staff"}
	hud._fill_window()
	var shows := _buttons(body).filter(func(b: Button) -> bool: return b.text == "Show me")
	_result("answer and card actions", shows.size() == 2)
	if shows.size() == 2:
		for b: Button in shows:
			if hud._manager_page.header.is_ancestor_of(b):
				b.pressed.emit()
				break
		_result("updated answer target", hud._window_kind == "staff")
		hud.open_window("manager")
		m.items[1]["show"] = {"window": "goals"}
		hud._fill_window()
		for b in _buttons(hud._manager_page.cards[1].panel):
			if b.text == "Show me":
				b.pressed.emit()
				break
		_result("updated card target", hud._window_kind == "goals")
	hud.open_window("manager")
	for b in _buttons(hud._manager_page.cards[1].panel):
		if b.text == "Dismiss":
			b.pressed.emit()
			break
	_result("dismiss updates answer", not m.has_item("test") and hud._manager_page.cards.size() == 1 \
		and not _buttons(body).any(func(b: Button) -> bool: return b.text == "Show me"))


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


func _result(what: String, good: bool) -> void:
	_ok = _ok and good
	_results.append(what + ("" if good else " FAIL"))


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
