class_name Menu
extends CanvasLayer
## The pause menu (Escape): save and load slots, graphics settings, new park, quit.
## The game is paused while it is open.

var _root: Control
var _slot_labels := {}
var _speed_before := 1.0
var _new_armed := false
var _new_button: Button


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
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_button(col, "Resume", close)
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
	_heading(col, "Graphics")
	_option(col, "Shadows", ["Off", "Low", "High"], Settings.shadows, func(i: int) -> void: Settings.set_value("shadows", i))
	_option(col, "Anti-aliasing", ["Off", "2x"], Settings.msaa, func(i: int) -> void: Settings.set_value("msaa", i))
	_option(col, "3D resolution", ["50%", "75%", "100%"], [0.5, 0.75, 1.0].find(Settings.render_scale), func(i: int) -> void: Settings.set_value("render_scale", [0.5, 0.75, 1.0][i]))
	_option(col, "View distance", ["Short", "Normal", "Far"], Settings.view, func(i: int) -> void: Settings.set_value("view", i))
	_option(col, "Performance stats", ["Hidden", "Shown"], 1 if Settings.show_stats else 0, func(i: int) -> void: Settings.set_value("show_stats", i == 1))
	_heading(col, "")
	_new_button = _button(col, "New park", func() -> void:
		if _new_armed:
			close()
			SaveSystem.new_park(get_tree())
		else:
			_new_armed = true
			_new_button.text = "Click again to abandon this park and start a new one")
	_button(col, "Quit", func() -> void: get_tree().quit())
	_root.visible = false


func is_open() -> bool:
	return _root.visible


func toggle() -> void:
	if is_open():
		close()
	else:
		open()


func open() -> void:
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
	ob.selected = maxi(current, 0)
	ob.item_selected.connect(cb)
	row.add_child(ob)
