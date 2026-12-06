class_name Hud
extends CanvasLayer
## The on-screen interface, built in code: a status bar along the top, a
## build menu along the bottom, an inspector on the right, a message feed on
## the left, an objectives tracker, and one pop-up window that shows guest
## feedback, finances, the dinosaur list or research.

var build_tool: BuildTool

var _money: Button
var _clock: Label
var _guests: Label
var _rating: Button
var _dinos: Button
var _weather: Label
var _fps: Label
var _fee: Label
var _speed_buttons: Array[Button] = []
var _hint: Label
var _items: HBoxContainer
var _cat_buttons: Array[Button] = []
var _messages: VBoxContainer
var _info: PanelContainer
var _info_title: Label
var _info_body: VBoxContainer
var _goals: PanelContainer
var _goals_body: VBoxContainer
var _window: PanelContainer
var _window_title: Label
var _window_body: VBoxContainer
var _window_scroll: ScrollContainer
var _window_kind := ""
var _tool_group := ButtonGroup.new()
var _category_group := ButtonGroup.new()
var _categories: Array = []
var _shown_category := -1
var _syncing := false
var _fast_t := 0.0
var _slow_t := 0.0

const SPEEDS: Array[float] = [0.0, 1.0, 2.0, 4.0]
const GOOD := Color(0.55, 0.95, 0.55)
const BAD := Color(1.0, 0.5, 0.45)
const WARN := Color(1.0, 0.85, 0.35)
const DIM := Color(0.75, 0.78, 0.75)
const MESSAGE_COLORS := {"info": Color(0.92, 0.92, 0.92), "good": GOOD, "warn": WARN, "alert": BAD}


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = make_theme()
	add_child(root)
	_categories = _make_categories()
	_build_top_bar(root)
	_build_bottom(root)
	_build_info(root)
	_build_goals(root)
	_build_window(root)
	_messages = VBoxContainer.new()
	_messages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_messages.position = Vector2(12, 52)
	_messages.custom_minimum_size = Vector2(560, 0)
	root.add_child(_messages)
	Game.message_posted.connect(_on_message)
	Game.selection_changed.connect(func(_o: Object) -> void: _update_info())
	build_tool.tool_changed.connect(_on_tool_changed)
	_show_category(0)


static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 15
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.08, 0.1, 0.09, 0.88)
	panel.set_corner_radius_all(6)
	panel.set_content_margin_all(8)
	theme.set_stylebox("panel", "PanelContainer", panel)
	return theme


# --- Top bar -----------------------------------------------------------------

func _build_top_bar(root: Control) -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	root.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	bar.add_child(row)
	_money = _button(row, "", func() -> void: _toggle_window("finances"), "Finances: where the money comes from and goes.")
	_clock = _label(row)
	_guests = _label(row)
	_rating = _button(row, "", func() -> void: _toggle_window("feedback"), "Guest feedback: why guests rate the park the way they do.")
	_dinos = _button(row, "", func() -> void: _toggle_window("dinos"), "List of every dinosaur and how it is doing.")
	_button(row, "Research", func() -> void: _toggle_window("research"), "Fossil expeditions, genomes and hatching.")
	_weather = _label(row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	var fee_box := HBoxContainer.new()
	row.add_child(fee_box)
	_label(fee_box, "Ticket")
	_button(fee_box, "-", func() -> void: Game.entrance_fee = maxi(0, Game.entrance_fee - 5), "Lower the ticket price.")
	_fee = _label(fee_box)
	_button(fee_box, "+", func() -> void: Game.entrance_fee = mini(300, Game.entrance_fee + 5), "Raise the ticket price. Guests judge it against how much they enjoyed the park.")
	var speed_box := HBoxContainer.new()
	row.add_child(speed_box)
	var names: Array[String] = ["Pause", "1x", "2x", "4x"]
	for i in names.size():
		var s := SPEEDS[i]
		var b := _button(speed_box, names[i], func() -> void: Game.set_speed(s), "Space pauses; keys 1, 2 and 3 set the speed.")
		b.toggle_mode = true
		_speed_buttons.append(b)
	_fps = _label(row)


# --- Build menu --------------------------------------------------------------

## [label, [[item label, tool, arg, cost, tooltip], ...]] per category.
func _make_categories() -> Array:
	var guest_b: Array = []
	var ops_b: Array = []
	for key: String in Game.BUILDINGS:
		var info: Dictionary = Game.BUILDINGS[key]
		var entry := [info["name"], "building", key, info["cost"], info["desc"]]
		match info["kind"]:
			"shop", "viewing", "shelter", "tour":
				guest_b.append(entry)
			"feeder", "lab", "hatchery", "ranger":
				ops_b.append(entry)
	return [
		["Inspect", [["Inspect (I)", "select", "", 0, "Click things to see how they are doing."]]],
		["Terrain", [
			["Raise", "raise", "", Game.COST_TERRAIN, "Hold to raise the ground."],
			["Lower", "lower", "", Game.COST_TERRAIN, "Hold to lower the ground. Dig below sea level to make a lake for drinking."],
			["Flatten", "flatten", "", Game.COST_TERRAIN, "Hold to level the ground to where you first clicked."]]],
		["Paths & Fences", [
			["Path (P)", "path", "", Game.COST_PATH, "Guests only walk on paths. Connect them to the entrance."],
			["Fence (F)", "fence", "", Game.COST_FENCE, "Drag along grid lines. A closed loop of fence makes an enclosure."],
			["Tour Track (K)", "track", "", Game.COST_TRACK, "For safari jeeps. Start beside a Safari Tour Station; a loop works best."]]],
		["Trees", [["Plant trees (T)", "tree", "", Game.COST_TREE, "Cover for dinosaurs, and emergency food for plant-eaters."]]],
		["Guest Buildings", guest_b],
		["Operations", ops_b],
		["Bulldoze", [["Bulldoze (X)", "bulldoze", "", 0, "Remove fences, buildings, trees, track and paths."]]],
	]


func _build_bottom(root: Control) -> void:
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	var hint_panel := PanelContainer.new()
	hint_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(hint_panel)
	_hint = _label(hint_panel)
	var items_panel := PanelContainer.new()
	col.add_child(items_panel)
	_items = HBoxContainer.new()
	_items.add_theme_constant_override("separation", 6)
	items_panel.add_child(_items)
	var cats_panel := PanelContainer.new()
	col.add_child(cats_panel)
	var cats := HBoxContainer.new()
	cats.add_theme_constant_override("separation", 6)
	cats_panel.add_child(cats)
	for i in _categories.size():
		var b := _button(cats, _categories[i][0], func() -> void: _show_category(i))
		b.toggle_mode = true
		b.button_group = _category_group
		_cat_buttons.append(b)


## Shows a category's items. `pick` >= 0 highlights that item without activating it;
## otherwise the first item is activated.
func _show_category(index: int, pick := -1) -> void:
	_shown_category = index
	_cat_buttons[index].set_pressed_no_signal(true)
	for c in _items.get_children():
		_items.remove_child(c)
		c.queue_free()
	var entries: Array = _categories[index][1]
	for k in entries.size():
		var e: Array = entries[k]
		var cost: int = e[3]
		var t: String = e[1]
		var a: String = e[2]
		var pick_tool := func() -> void:
			if not _syncing:
				build_tool.set_tool(t, a)
		var b := _button(_items, e[0] if cost <= 0 else "%s  $%d" % [e[0], cost], pick_tool, e[4])
		b.toggle_mode = true
		b.button_group = _tool_group
		if k == maxi(pick, 0):
			b.set_pressed_no_signal(true)
	if pick < 0 and not entries.is_empty():
		_syncing = true
		build_tool.set_tool(entries[0][1], entries[0][2])
		_syncing = false


## Keeps the menu in step when the tool changes by hotkey, Escape or the game.
func _on_tool_changed(tool: String) -> void:
	if _syncing:
		return
	for i in _categories.size():
		var entries: Array = _categories[i][1]
		for k in entries.size():
			if entries[k][1] == tool and (tool != "building" or entries[k][2] == build_tool.arg):
				if tool == "building" and i == _shown_category:
					return
				_show_category(i, k)
				return
	# Tools with no menu entry ("dino", "move"): show nothing as selected.
	var pressed := _tool_group.get_pressed_button()
	if pressed != null:
		pressed.set_pressed_no_signal(false)


# --- Inspector ---------------------------------------------------------------

func _build_info(root: Control) -> void:
	_info = PanelContainer.new()
	_info.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_info.offset_top = 56
	_info.offset_right = -12
	_info.custom_minimum_size = Vector2(310, 0)
	root.add_child(_info)
	var col := VBoxContainer.new()
	_info.add_child(col)
	_info_title = _label(col)
	_info_title.add_theme_font_size_override("font_size", 18)
	_info_body = VBoxContainer.new()
	col.add_child(_info_body)
	_info.visible = false


func _update_info() -> void:
	var obj: Object = Game.selected
	if obj == null or not is_instance_valid(obj):
		_info.visible = false
		return
	_info.visible = true
	_clear(_info_body)
	var body := _info_body
	if obj is Dinosaur:
		var d := obj as Dinosaur
		_info_title.text = d.display_name
		_text(body, "%s, %s" % [d.data["name"], d.data["diet"]], DIM)
		if d.dead:
			_text(body, "Dead: %s" % d.cause_of_death, BAD)
			return
		_text(body, d.state_name())
		if d.loose:
			_text(body, "LOOSE IN THE PARK", BAD)
		if d.sick:
			_text(body, "Sick: needs a ranger", WARN)
		_bar(body, "Health", d.health)
		_bar(body, "Fed", 1.0 - d.hunger)
		_bar(body, "Watered", 1.0 - d.thirst)
		_bar(body, "Comfort", d.comfort)
		for note in d.comfort_notes():
			_text(body, "- " + note, WARN)
		var stage := "Adult" if d.growth >= 1.0 else "Juvenile (%d%% grown)" % int(d.growth * 100.0)
		_text(body, "%s, age %.1f of about %d days" % [stage, d.age, int(d.lifespan())], DIM)
		_text(body, "Genome %d%% complete" % int(d.genome * 100.0), DIM)
		var row := HBoxContainer.new()
		body.add_child(row)
		_button(row, "Follow", func() -> void: Game.follow_requested.emit(d), "Keep the camera on this dinosaur.")
		if d.state == Dinosaur.State.SLEEP:
			_button(row, "Move  $%d" % Game.MOVE_COST, func() -> void: build_tool.start_move(d), "Airlift this sleeping dinosaur to a spot you click.")
		else:
			_button(row, "Tranquilize", func() -> void: Game.staff.request_tranq(d), "Send a ranger to put it to sleep, so it can be moved.")
	elif obj is Visitor:
		var v := obj as Visitor
		_info_title.text = v.display_name
		_text(body, v.state_name())
		_bar(body, "Happiness", v.happiness)
		_bar(body, "Excitement", minf(v.excitement, 1.0))
		_bar(body, "Fed", 1.0 - v.hunger)
		_bar(body, "Comfort", 1.0 - v.bladder)
		_text(body, "Cash $%d, in the park %d min" % [v.cash, int(v.time_in_park / 60.0)], DIM)
		for key: String in v.thoughts:
			_text(body, "\"%s\"" % Game.thought_text(key), GOOD if Game.thought_is_good(key) else BAD)
	elif obj is Vehicle:
		var j := obj as Vehicle
		_info_title.text = "Ranger jeep" if j.kind == "ranger" else "Safari tour jeep"
		_text(body, j.status)
	elif obj is Building:
		var b := obj as Building
		_info_title.text = b.display_name()
		_text(body, String(b.data["desc"]), DIM)
		_text(body, "Upkeep: $%d / day" % (int(b.data.get("upkeep", 0)) + int(b.data.get("salaries", 0))))
		match b.data.get("kind", ""):
			"shop":
				_text(body, "Customers served: %d" % b.customers)
			"tour":
				_text(body, "Open, %d guests waiting" % b.queue.size() if b.tour_open else "Closed: needs tour track beside it (6+ tiles)", GOOD if b.tour_open else WARN)


# --- Objectives --------------------------------------------------------------

func _build_goals(root: Control) -> void:
	_goals = PanelContainer.new()
	_goals.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_goals.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_goals.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_goals.offset_right = -12
	_goals.offset_bottom = -150
	_goals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_goals)
	_goals_body = VBoxContainer.new()
	_goals_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_goals.add_child(_goals_body)


func _update_goals() -> void:
	_clear(_goals_body)
	_text(_goals_body, "Objectives", DIM)
	var shown := 0
	for o in Game.OBJECTIVES:
		if Game.events.objective_done(o["id"]):
			continue
		_text(_goals_body, "%s  ($%d)" % [o["text"], o["reward"]])
		shown += 1
		if shown >= 3:
			break
	if shown == 0:
		_text(_goals_body, "All objectives complete!", GOOD)


# --- Pop-up window -----------------------------------------------------------

func _build_window(root: Control) -> void:
	_window = PanelContainer.new()
	_window.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_window.offset_left = 12
	_window.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(_window)
	var col := VBoxContainer.new()
	_window.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_window_title = _label(head)
	_window_title.add_theme_font_size_override("font_size", 18)
	_window_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(head, "Close", func() -> void: _toggle_window(_window_kind))
	_window_scroll = ScrollContainer.new()
	_window_scroll.custom_minimum_size = Vector2(540, 430)
	_window_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_window_scroll)
	_window_body = VBoxContainer.new()
	_window_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_scroll.add_child(_window_body)
	_window.visible = false


func open_window(kind: String) -> void:
	if _window_kind != kind:
		_toggle_window(kind)


func _toggle_window(kind: String) -> void:
	if _window_kind == kind:
		_window_kind = ""
		_window.visible = false
		return
	_window_kind = kind
	_window.visible = true
	_window_scroll.scroll_vertical = 0
	_fill_window()


func _fill_window() -> void:
	var scroll := _window_scroll.scroll_vertical
	_clear(_window_body)
	match _window_kind:
		"feedback":
			_window_title.text = "Guest Feedback"
			_fill_feedback(_window_body)
		"finances":
			_window_title.text = "Finances"
			_fill_finances(_window_body)
		"dinos":
			_window_title.text = "Dinosaurs"
			_fill_dinos(_window_body)
		"research":
			_window_title.text = "Research"
			_fill_research(_window_body)
	_window_scroll.set_deferred("scroll_vertical", scroll)


func _fill_feedback(body: VBoxContainer) -> void:
	var s := Game.feedback_summary()
	var n: int = s["count"]
	if n == 0:
		_text(body, "No guests have left yet. Their opinions will appear here.", DIM)
		return
	_text(body, "Park rating %.1f / 5, from the last %d guests to leave." % [Game.rating, mini(n, 50)])
	_text(body, "What makes up the average guest's happiness:", DIM)
	var parts: Dictionary = s["parts"]
	_signed_row(body, "Just being here", Game.BASE_HAPPINESS)
	for p in Game.PARTS:
		_signed_row(body, p, float(parts[p]))
	_text(body, "")
	_text(body, "What guests are saying:", DIM)
	for t: Array in s["thoughts"]:
		var key: String = t[0]
		_text(body, "%3d%%  %s" % [int(round(float(t[1]) * 100.0)), Game.thought_text(key)], GOOD if Game.thought_is_good(key) else BAD)


func _signed_row(body: VBoxContainer, name: String, value: float) -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	var l := _label(row, name)
	l.custom_minimum_size = Vector2(150, 0)
	var stars := value * 5.0
	var v := _label(row, "%+.2f stars" % stars)
	v.custom_minimum_size = Vector2(110, 0)
	v.modulate = GOOD if stars > 0.05 else (BAD if stars < -0.05 else DIM)
	var bar := ColorRect.new()
	bar.color = GOOD if value >= 0.0 else BAD
	bar.custom_minimum_size = Vector2(absf(value) * 380.0, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)


func _fill_finances(body: VBoxContainer) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 28)
	body.add_child(grid)
	_label(grid, "").custom_minimum_size = Vector2(170, 0)
	_label(grid, "Today").modulate = DIM
	_label(grid, "Yesterday").modulate = DIM
	var cats := {}
	for k: String in Game.finance_today:
		cats[k] = true
	for k: String in Game.finance_yesterday:
		cats[k] = true
	var names: Array = cats.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		return int(Game.finance_today.get(a, 0)) + int(Game.finance_yesterday.get(a, 0)) > int(Game.finance_today.get(b, 0)) + int(Game.finance_yesterday.get(b, 0)))
	for k: String in names:
		_label(grid, k)
		_money_cell(grid, int(Game.finance_today.get(k, 0)))
		_money_cell(grid, int(Game.finance_yesterday.get(k, 0)))
	var t := Game.finance_totals(Game.finance_today)
	var y := Game.finance_totals(Game.finance_yesterday)
	_label(grid, "Total").modulate = DIM
	_money_cell(grid, t.x - t.y)
	_money_cell(grid, y.x - y.y)
	_text(body, "")
	_text(body, "Yesterday's operating profit (income minus running costs): $%s" % thousands(Game.last_profit), GOOD if Game.last_profit >= 0 else BAD)
	_text(body, "Upkeep and salaries are charged at the end of each day.", DIM)


func _money_cell(grid: GridContainer, v: int) -> void:
	var l := _label(grid, ("+$" if v > 0 else "$") + thousands(v) if v != 0 else "-")
	l.modulate = GOOD if v > 0 else (BAD if v < 0 else DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(100, 0)


func _fill_dinos(body: VBoxContainer) -> void:
	if Game.dinosaurs.is_empty():
		_text(body, "No dinosaurs yet. Open Research to hatch one.", DIM)
		return
	for d in Game.dinosaurs:
		var problems := d.problems()
		var text := "%s  -  %s" % [d.display_name, d.state_name()]
		if d.growth < 1.0 and not d.dead:
			text += "  (juvenile)"
		if not problems.is_empty():
			text += "  -  " + ", ".join(problems)
		var pick := func() -> void:
			Game.select(d)
			Game.follow_requested.emit(d)
		var b := _button(body, text, pick, "Click to select and follow.")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.flat = true
		if d.dead or d.loose:
			b.modulate = BAD
		elif not problems.is_empty():
			b.modulate = WARN


func _fill_research(body: VBoxContainer) -> void:
	var r := Game.research
	_text(body, "1. Send dig teams for fossils   2. A Fossil Lab extracts DNA   3. Hatch eggs in a Hatchery", DIM)
	_text(body, "Dig sites", DIM)
	for key: String in Game.DIG_SITES:
		var info: Dictionary = Game.DIG_SITES[key]
		var likely: Array[String] = []
		for sp: String in info["species"]:
			likely.append(Game.SPECIES[sp]["name"])
		var row := HBoxContainer.new()
		body.add_child(row)
		var problem := r.send_problem(key)
		var send := func() -> void:
			r.send(key)
			_fill_window()
		var b := _button(row, "Send  $%d" % info["cost"], send, problem if problem != "" else "Takes about %.1f days." % info["days"])
		b.disabled = problem != ""
		var l := _label(row, "%s: %s" % [info["name"], ", ".join(likely)])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for e in r.expeditions:
		_bar(body, String(Game.DIG_SITES[e["site"]]["name"]), 1.0 - float(e["left"]) / float(e["total"]), 200)
	var labs := Game.count_buildings("lab")
	var waiting := r.fossils_waiting()
	if waiting > 0:
		_text(body, "%d fossils waiting, %d lab%s working." % [waiting, labs, "" if labs == 1 else "s"], WARN if labs == 0 else Color.WHITE)
		if labs == 0:
			_text(body, "Build a Fossil Lab (Operations) to extract their DNA.", WARN)
	_text(body, "")
	_text(body, "Species", DIM)
	for sp: String in Game.SPECIES:
		var info: Dictionary = Game.SPECIES[sp]
		var g := float(r.genome[sp])
		_bar(body, "%s (%s)" % [info["name"], info["diet"]], g, 220, "%d%%" % int(g * 100.0))
		var row := HBoxContainer.new()
		body.add_child(row)
		var problem := r.hatch_problem(sp)
		var hatch := func() -> void:
			r.hatch(sp)
			_fill_window()
		var hb := _button(row, "Hatch  $%d" % info["cost"], hatch, problem if problem != "" else String(info["desc"]))
		hb.disabled = problem != ""
		var waiting_n := r.ready_count(sp)
		if waiting_n > 0:
			var release := func() -> void:
				build_tool.set_tool("dino", sp)
				_toggle_window("research")
			var rb := _button(row, "Release (%d)" % waiting_n, release, "Click, then click inside an enclosure to release the hatchling.")
			rb.modulate = GOOD
		var fossils := int(r.fossils[sp])
		var note := String(info["desc"])
		if fossils > 0:
			note = "%d fossils waiting. %s" % [fossils, note]
		var l := _label(row, note)
		l.modulate = DIM
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for egg in r.eggs:
		_bar(body, "%s egg" % Game.SPECIES[egg["species"]]["name"], 1.0 - float(egg["left"]) / float(egg["total"]), 200)


# --- Frame update ------------------------------------------------------------

func _process(delta: float) -> void:
	_money.text = "$%s" % thousands(Game.money)
	_money.modulate = BAD if Game.money < 0 else Color.WHITE
	var minutes := int(Game.day_time * 16.0 * 60.0) + 6 * 60
	_clock.text = "Day %d  %02d:%02d" % [Game.day, minutes / 60, minutes % 60]
	_guests.text = "Guests %d" % Game.visitors.size()
	_rating.text = "Rating %.1f / 5" % Game.rating if Game.has_rating() else "Rating -"
	_dinos.text = "Dinosaurs %d" % Game.alive_dinosaurs()
	_weather.text = Game.events.weather_name()
	_weather.modulate = WARN if Game.events.weather == "storm" else DIM
	_fee.text = "$%d" % Game.entrance_fee
	_fps.text = "%d fps" % Engine.get_frames_per_second()
	if Settings.show_stats:
		_fps.text += "  %d draws  %dk tris" % [
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000]
	for i in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal(is_equal_approx(Game.speed, SPEEDS[i]))
	_hint.text = Game.tool_hint
	_hint.get_parent().visible = Game.tool_hint != ""
	# Panels are rebuilt on a timer, but never mid-click (that would eat the click).
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	_fast_t -= delta
	if _fast_t <= 0.0:
		_fast_t = 0.3
		_update_info()
	_slow_t -= delta
	if _slow_t <= 0.0:
		_slow_t = 1.0
		_update_goals()
		if _window.visible:
			_fill_window()


# --- Small helpers -----------------------------------------------------------

func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _text(parent: Node, text: String, color := Color.WHITE) -> Label:
	var l := _label(parent, text)
	l.modulate = color
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(280, 0)
	return l


func _bar(parent: Node, name: String, value: float, name_width := 96, suffix := "") -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := _label(row, name)
	l.custom_minimum_size = Vector2(name_width, 0)
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = value
	bar.show_percentage = false
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(120, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.9, 0.3, 0.25).lerp(Color(0.35, 0.85, 0.4), clampf(value, 0.0, 1.0))
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)
	if suffix != "":
		_label(row, suffix).custom_minimum_size = Vector2(44, 0)


func _on_message(text: String, kind: String) -> void:
	var l := Label.new()
	l.text = text
	l.modulate = MESSAGE_COLORS.get(kind, Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	_messages.add_child(l)
	while _messages.get_child_count() > 7:
		var old := _messages.get_child(0)
		_messages.remove_child(old)
		old.queue_free()
	var fade := Timer.new()
	fade.one_shot = true
	fade.wait_time = 10.0
	fade.autostart = true
	fade.timeout.connect(l.queue_free)
	l.add_child(fade)


func _label(parent: Node, text := "") -> Label:
	var l := Label.new()
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


func _button(parent: Node, text: String, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


static func thousands(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + s + out
