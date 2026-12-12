class_name DevBar
extends CanvasLayer
## Developer tools (DevEdits): the bar across the top while a mission's or an
## exercise's island is open for editing. The island is edited with the usual
## tools (a mission's are the reserve's: terrain, trees, rocks, bulldozer;
## an exercise's are the park's, all unlocked, money to spare). A mission's
## start and goal are put where the view is centered (or where he stands on
## foot). "Save island" writes the park into the developer folder.

var _kind := ""
var _id := ""
var _note: Label


func _ready() -> void:
	layer = 6
	_kind = String(DevEdits.editing.get("kind", ""))
	_id = String(DevEdits.editing.get("id", ""))
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	root.theme = Hud.make_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.scale = Vector2.ONE * Settings.ui_scale
	add_child(root)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	center.offset_top = 4
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var col := VBoxContainer.new()
	panel.add_child(col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	col.add_child(row)
	var t := Label.new()
	t.text = "Editing %s  " % DevEdits.def_of(_kind, _id).get("title", _id)
	t.add_theme_color_override("font_color", Hud.ACCENT)
	row.add_child(t)
	if _kind == "mission":
		_button(row, "Start here", _set_start, "Put the start where the view is centered (on foot: where you stand)")
		_button(row, "Goal here", _set_goal, "Put the flag (or where the stray is let out) where the view is centered")
	_button(row, "Save island", _save, "Write this island to the developer folder")
	_button(row, "Save and play", func() -> void:
		if _save():
			DevEdits.start(_kind, _id, "play", get_tree()), "Save, then play it as a player would")
	_button(row, "Developer tools", func() -> void:
		Title.open(get_tree(), "dev"), "Back to the main menu's Developer tools (unsaved changes are lost)")
	_note = Label.new()
	_note.text = "Folder: %s" % DevEdits.folder()
	_note.modulate = Color(0.8, 0.82, 0.8)
	_note.add_theme_font_size_override("font_size", 12)
	col.add_child(_note)


func _button(parent: Node, text: String, cb: Callable, tip: String) -> void:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)


## The cell the view is centered on, or his on foot.
func _point() -> Vector2i:
	var pl := Game.player
	if pl == null or pl.rig == null:
		return ParkMap.NO_CELL
	var p := pl.position if pl.rig.walking() else pl.rig.target
	return Game.map.world_to_cell(p)


func _set_start() -> void:
	var c := Game.map.nearest_walkable(_point(), 12)
	if c == ParkMap.NO_CELL:
		_say("No dry ground there.")
		return
	var err := DevEdits.set_keys(_kind, _id, {"start_cell": [c.x, c.y]})
	if Game.mission != null and is_instance_valid(Game.mission):
		Game.mission.spawn = c
	_say(err if err != "" else "Start set to cell %d, %d (saved)." % [c.x, c.y])


func _set_goal() -> void:
	var c := Game.map.nearest_walkable(_point(), 12)
	if c == ParkMap.NO_CELL:
		_say("No dry ground there.")
		return
	var err := DevEdits.set_keys(_kind, _id, {"goal_cell": [c.x, c.y]})
	if Game.mission != null and is_instance_valid(Game.mission):
		Game.mission.place_flag(c)
	_say(err if err != "" else "Goal set to cell %d, %d (saved)." % [c.x, c.y])


func _save() -> bool:
	var err := DevEdits.save_island(_kind, _id)
	_say(err if err != "" else "Island saved: %s" % DevEdits.island_path(_kind, _id).get_file())
	return err == ""


func _say(text: String) -> void:
	_note.text = text
	Game.post("Developer tools: %s" % text, "info", true)
