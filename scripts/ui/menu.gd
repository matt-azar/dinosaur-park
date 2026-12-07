class_name Menu
extends CanvasLayer
## The pause menu (Escape): save and load slots, graphics settings, new park, quit.
## The game is paused while it is open.

var _root: Control
var _slot_labels := {}
var _speed_before := 1.0
var _new_armed := false
var _new_button: Button
var _graphics_box: VBoxContainer
var _tabs: TabContainer


func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = Hud.make_theme()
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.custom_minimum_size = Vector2(460, 0)
	panel.add_child(col)
	var title := Label.new()
	title.text = "Dinosaur Park"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Hud.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var tabs := TabContainer.new()
	_tabs = tabs
	tabs.custom_minimum_size = Vector2(540, 500)
	col.add_child(tabs)
	_build_game_tab(_tab(tabs, "Game"))
	_graphics_box = _tab(tabs, "Graphics")
	_build_graphics_tab()
	_build_interface_tab(_tab(tabs, "Interface"))
	_build_controls_tab(_tab(tabs, "Controls"))
	_button(col, "Resume", close)
	_root.visible = false


func _tab(tabs: TabContainer, name: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)
	return box


func _build_game_tab(col: VBoxContainer) -> void:
	_heading(col, "Save and load  (F5 quick-saves, F9 quick-loads)")
	for slot in SaveSystem.SLOTS:
		var row := HBoxContainer.new()
		col.add_child(row)
		var l := Label.new()
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		_slot_labels[slot] = l
		_button(row, "Save", func() -> void:
			SaveSystem.save(slot)
			_refresh())
		_button(row, "Load", func() -> void:
			if SaveSystem.load_slot(slot, get_tree()):
				close())
	_heading(col, "New park")
	_option(col, "Island size", Game.MAP_SIZE_NAMES, Settings.map_size, func(i: int) -> void: Settings.set_value("map_size", i))
	_new_button = _button(col, "New park", func() -> void:
		if _new_armed:
			close()
			SaveSystem.new_park(get_tree())
		else:
			_new_armed = true
			_new_button.text = "Click again to abandon this park and start a new one")
	_button(col, "Quit", func() -> void: get_tree().quit())


## Rebuilt whenever a setting changes, so the preset and the options stay in step.
func _build_graphics_tab() -> void:
	var col := _graphics_box
	for c in col.get_children():
		c.queue_free()
	_option(col, "Quality preset", Settings.PRESET_NAMES.slice(0, 4) if Settings.preset != Settings.CUSTOM else Settings.PRESET_NAMES, Settings.preset, func(i: int) -> void:
		if i < Settings.CUSTOM:
			Settings.apply_preset(i)
			_build_graphics_tab.call_deferred())
	_heading(col, "Medium is the default and should run smoothly on integrated graphics. Ultra is the most your hardware may manage; if the game stutters, step down. F3 shows the frame rate.")
	var set_and_refresh := func(key: String, value: Variant) -> void:
		Settings.set_value(key, value)
		_build_graphics_tab.call_deferred()
	_option(col, "Render distance", ["Short", "Normal", "Far", "Very far"], Settings.view, func(i: int) -> void: set_and_refresh.call("view", i))
	_option(col, "Shadows", ["Off", "Low", "Medium", "High"], Settings.shadows, func(i: int) -> void: set_and_refresh.call("shadows", i))
	_option(col, "Ground detail (grass, flowers)", ["Off", "Low", "Medium", "Dense"], Settings.clutter, func(i: int) -> void: set_and_refresh.call("clutter", i))
	_option(col, "Water", ["Simple", "Detailed"], Settings.water, func(i: int) -> void: set_and_refresh.call("water", i))
	_option(col, "Effects (dust, spray, birds, cloud shadows)", ["Off", "On"], Settings.effects, func(i: int) -> void: set_and_refresh.call("effects", i))
	_option(col, "Surface detail", ["Plain", "Textured"], Settings.detail, func(i: int) -> void: set_and_refresh.call("detail", i))
	_option(col, "Glow", ["Off", "On"], Settings.glow, func(i: int) -> void: set_and_refresh.call("glow", i))
	_option(col, "Anti-aliasing", ["Off", "2x", "4x"], Settings.msaa, func(i: int) -> void: set_and_refresh.call("msaa", i))
	_option(col, "3D resolution", ["50%", "75%", "100%"], [0.5, 0.75, 1.0].find(Settings.render_scale), func(i: int) -> void: set_and_refresh.call("render_scale", [0.5, 0.75, 1.0][i]))


func _build_interface_tab(col: VBoxContainer) -> void:
	_option(col, "Interface size", ["Small", "Normal", "Large", "Larger"], Settings.UI_SCALES.find(Settings.ui_scale), func(i: int) -> void: Settings.set_value("ui_scale", Settings.UI_SCALES[i]))
	_option(col, "Frame rate and draw calls (F3)", ["Hidden", "Shown"], 1 if Settings.show_stats else 0, func(i: int) -> void: Settings.set_value("show_stats", i == 1))


func _build_controls_tab(col: VBoxContainer) -> void:
	for line: String in [
		"Left-click: inspect a dinosaur, guest, vehicle or building (works with any tool).",
		"Double-click: follow it with the camera.",
		"Right-click: use the current build tool (hold or drag for paths, fences, terrain).",
		"Esc: back to inspecting, then close the inspector, then this menu.",
		"Left-drag or WASD / arrows: pan.   Mouse wheel or + / -: zoom.",
		"With a terrain, tree or bulldoze tool: mouse wheel sets the brush size, Ctrl + wheel zooms.",
		"Ctrl + left-drag or middle-drag: turn and tilt.   Q / E: turn.   Z / C or Shift + wheel: tilt.",
		"V: top-down view.   Home: reset the view.   R: rotate a building.",
		"Space: pause.   1 / 2 / 3: game speed.   F5 / F9: quick save / load.   F3: stats.",
		"Hotkeys: I inspect, P path, F fence, K tour track, T trees, X bulldoze.",
		"Tab: walk the park yourself (third person, then first person, then back).",
		"Walking: WASD to move, Shift to run, the mouse to look, E to talk to someone or use what is in front, mouse wheel: camera distance.",
	]:
		var l := Label.new()
		l.text = line
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(480, 0)
		col.add_child(l)


func is_open() -> bool:
	return _root.visible


func toggle() -> void:
	if is_open():
		close()
	else:
		open()


func open(tab := -1) -> void:
	if tab >= 0:
		_tabs.current_tab = tab
	_speed_before = Game.speed if Game.speed > 0.0 else _speed_before
	Game.speed = 0.0
	_new_armed = false
	_new_button.text = "New park"
	_refresh()
	_root.visible = true


func close() -> void:
	if not is_open():
		return
	_root.visible = false
	Game.set_speed(_speed_before)


func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	for slot: String in _slot_labels:
		var info := SaveSystem.info(slot)
		var name := "Quick save" if slot == "quick" else "Slot %s" % slot.substr(4)
		(_slot_labels[slot] as Label).text = "%s: %s" % [name, info if info != "" else "empty"]


func _heading(parent: Node, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(480, 0)
	l.modulate = Color(0.75, 0.78, 0.75)
	parent.add_child(l)


func _button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _option(parent: Node, text: String, choices: Array, current: int, cb: Callable) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	for c: String in choices:
		ob.add_item(c)
	ob.selected = clampi(current, 0, choices.size() - 1)
	ob.item_selected.connect(cb)
	row.add_child(ob)
