class_name Menu
extends CanvasLayer
## The pause menu (Escape): save and load slots, graphics, interface and sound
## settings, sandbox, quit to the main menu (a new park is started there).
## The game is paused while it is open.

var _root: Control
## The Game tab's line about this park's own save, and its one-click button.
var _current_label: Label
var _current_save: Button
## The saves window ("save": New Save or overwrite; "open": load), a panel
## over the menu; on the title the list is the Load tab itself (_title_list).
var _browser: Control
var _browser_mode := ""
var _browser_title: Label
var _browser_new: HBoxContainer
var _browser_name: LineEdit
var _browser_list: VBoxContainer
var _title_list: VBoxContainer
## The button that asked "click again": "over:SLOT", "delete:SLOT", "load:SLOT".
var _armed := ""
## Save files in and out (Export / Import): what the last one came to, shown
## under the list; the desktop's file dialog; the browser's file-chosen callback
## (kept here: JavaScriptBridge callbacks die with their last reference).
var _file_note := ""
var _file_dialog: FileDialog
var _picked_cb: Variant
var _speed_before := 1.0
var _graphics_box: VBoxContainer
var _tabs: TabContainer
var _exercise_buttons := {}
var _exercise_armed := ""
var _quit_armed := false
var _quit_button: Button
var _mission_row: Control   # Restart mission, shown only in a mission
## Set before adding it to the tree: the main menu's version (scripts/ui/title.gd).
## There is no park yet, so nothing to save or abandon: slots only load, an
## exercise starts at once, and the new park is the title's own button.
var title_mode := false
var _awards_box: VBoxContainer
var _dev: DevTools   # the title's Developer tab (DevEdits), in a build made to be worked on
var _seed_label: Label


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
	if title_mode:
		center.anchor_left = 0.3   # clear of the title and its buttons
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
	tabs.custom_minimum_size = Vector2(640, 500)
	col.add_child(tabs)
	_build_game_tab(_tab(tabs, "Load" if title_mode else "Game"))
	# Exercises are started from the main menu only (Matt, 2026-12-11).
	if title_mode:
		_build_exercises_tab(_tab(tabs, "Exercises"))
		_build_missions_tab(_tab(tabs, "Missions"))
	_graphics_box = _tab(tabs, "Graphics")
	_build_graphics_tab()
	_build_interface_tab(_tab(tabs, "Interface"))
	_build_audio_tab(_tab(tabs, "Sound"))
	_build_controls_tab(_tab(tabs, "Controls"))
	# The sandbox has a tab of its own (Matt, 2026-12-11). A reserve has no money.
	if not title_mode and not Game.reserve:
		_build_sandbox(_tab(tabs, "Sandbox"))
	_awards_box = _tab(tabs, "Achievements")
	# Last, so the other tabs keep their places (Title opens them by number).
	if title_mode and DevEdits.enabled():
		_dev = DevTools.new()
		var scroll := ScrollContainer.new()
		scroll.name = "Developer"
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tabs.add_child(scroll)
		_dev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(_dev)
	_button(col, "Back" if title_mode else "Resume", close)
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
	if title_mode:
		_heading(col, "Saved parks, the newest first  (in the park, F5 quick-saves and F9 quick-loads)")
		_title_list = VBoxContainer.new()
		_title_list.add_theme_constant_override("separation", 6)
		col.add_child(_title_list)
		_button(col, IMPORT_LABEL, import_save).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		return
	_mission_row = _button(col, "Restart mission", func() -> void:
		close()
		if Game.mission != null and is_instance_valid(Game.mission):
			Game.mission.restart())
	_mission_row.visible = false
	_heading(col, "Save and load  (F5 quick-saves, F9 quick-loads)")
	var row := HBoxContainer.new()
	col.add_child(row)
	_current_label = Label.new()
	_current_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_current_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(_current_label)
	_current_save = _button(row, "Save", func() -> void:
		SaveSystem.save_current()
		_refresh())
	_current_save.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var both := HBoxContainer.new()
	col.add_child(both)
	_button(both, "Save as...", func() -> void: open_browser("save")).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(both, "Open...", func() -> void: open_browser("open")).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_option(col, "Autosave at the end of each day", ["Off", "On"], 1 if Settings.autosave else 0, func(i: int) -> void: Settings.set_value("autosave", i == 1))
	_build_browser()
	_quit_button = _button(col, "Quit to main menu", func() -> void:
		if _quit_armed:
			close()
			Title.open(get_tree())
		else:
			_quit_armed = true
			_quit_button.text = "Click again to leave this park (save it first)")
	_button(col, "Quit to desktop", func() -> void: get_tree().quit())
	# The island's seed, at the foot of the tab (Matt, 2026-12-11).
	_seed_label = Label.new()
	_seed_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	col.add_child(_seed_label)


# --- Saves -----------------------------------------------------------------------

func _build_browser() -> void:
	_browser = Control.new()
	_browser.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_browser.visible = false
	_root.add_child(_browser)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_browser.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_browser.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	_browser_title = Label.new()
	_browser_title.add_theme_font_size_override("font_size", 22)
	_browser_title.add_theme_color_override("font_color", Hud.ACCENT)
	_browser_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_browser_title)
	_browser_new = HBoxContainer.new()
	col.add_child(_browser_new)
	_browser_name = LineEdit.new()
	_browser_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_browser_name.max_length = 40
	_browser_name.text_submitted.connect(func(_t: String) -> void: _save_new())
	_browser_new.add_child(_browser_name)
	_button(_browser_new, "New Save", _save_new)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(580, 420)
	col.add_child(scroll)
	_browser_list = VBoxContainer.new()
	_browser_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_browser_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_browser_list)
	var foot := HBoxContainer.new()
	col.add_child(foot)
	_button(foot, "Back", close_browser).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(foot, IMPORT_LABEL, import_save)


func open_browser(mode: String) -> void:
	_browser_mode = mode
	_armed = ""
	_file_note = ""
	_browser_title.text = "Save park" if mode == "save" else "Open park"
	_browser_new.visible = mode == "save"
	_browser_name.text = ""
	_browser_name.placeholder_text = "Name for a new save (%s)" % SaveSystem.free_name(_park_name())
	_fill_saves()
	_browser.visible = true
	Audio.ui("ui_open")


func close_browser() -> void:
	if _browser == null or not _browser.visible:
		return
	_browser.visible = false
	_browser_name.release_focus()
	_refresh()


func browser_open() -> bool:
	return _browser != null and _browser.visible


## The name this park's save has ("" if it has none yet).
func _park_name() -> String:
	return SaveSystem.name_of(SaveSystem.current) if SaveSystem.current != "" and SaveSystem.exists(SaveSystem.current) else ""


func _save_new() -> void:
	var name := _browser_name.text.strip_edges()
	if SaveSystem.save_new(name if name != "" else _park_name()) != "":
		close_browser()


## One row per save, the newest first, in the saves window or on the title's
## Load tab. A button that destroys something (overwrite, delete, or in the
## park loading over it) asks for a second click.
func _fill_saves() -> void:
	var box := _title_list if title_mode else _browser_list
	var mode := "open" if title_mode else _browser_mode
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	var saves := SaveSystem.list()
	if saves.is_empty():
		_heading(box, "No saved parks yet.")
	if _file_note != "":
		_heading(box, _file_note)
	for h: Dictionary in saves:
		var slot := String(h["slot"])
		# An autosave can be opened or deleted, never saved over by hand.
		if mode == "save" and SaveSystem.is_auto(slot):
			continue
		var panel := PanelContainer.new()
		box.add_child(panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		panel.add_child(row)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_theme_constant_override("separation", 0)
		row.add_child(text)
		var name := Label.new()
		name.text = String(h["name"]) + ("  (this park)" if slot == SaveSystem.current and not title_mode else "")
		name.add_theme_color_override("font_color", Hud.ACCENT)
		name.clip_text = true
		text.add_child(name)
		var sub := Label.new()
		sub.text = "%s  -  %s" % [h["summary"], SaveSystem.when(int(h["saved_at"]))] if h["ok"] else ("Too old for this version of the game" if int(h["version"]) < 2 else "Made by a newer version of the game")
		sub.modulate = Color(0.75, 0.78, 0.75)
		sub.add_theme_font_size_override("font_size", 14)
		sub.clip_text = true
		text.add_child(sub)
		if mode == "save":
			_armed_button(row, "Overwrite", "Click again to overwrite", "over:" + slot, func() -> void:
				if SaveSystem.save(slot):
					close_browser())
		else:
			var b := _armed_button(row, "Load", "Click again to leave this park", "load:" + slot, func() -> void: _load(slot), not title_mode)
			b.disabled = not h["ok"]
		var ex := _button(row, "Export", func() -> void: export_save(slot))
		ex.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ex.tooltip_text = "Keep this save as a file of your own. It loads in the desktop and the browser game alike."
		_armed_button(row, "Delete", "Click again to delete", "delete:" + slot, func() -> void:
			SaveSystem.delete(slot)
			_armed = ""
			_fill_saves())


## A button that acts at once, or (`confirm`) on the second click.
func _armed_button(parent: Node, text: String, sure: String, key: String, cb: Callable, confirm := true) -> Button:
	var b := _button(parent, sure if _armed == key else text, func() -> void:
		if confirm and _armed != key:
			_armed = key
			_fill_saves.call_deferred()
		else:
			cb.call())
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


# --- Save files in and out ------------------------------------------------------
# A save can be taken out as a file and put back in (Matt, 2026-12-09: the
# browser keeps saves in the site's storage, which goes when the player clears
# his browsing data). In the browser Export is a download and Import the
# browser's own file chooser; on the desktop both are the system's file dialog.
# The file is the save as it lies in user://saves, the same for both.

const IMPORT_LABEL := "Import a save file..."


func export_save(slot: String) -> void:
	var text := SaveSystem.export_text(slot)
	if text == "":
		_file_done("That save could not be read.")
		return
	var fname := SaveSystem.export_name(slot)
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(text.to_utf8_buffer(), fname, "application/json")
		_file_done("\"%s\" was downloaded as %s. Keep that file: it can be imported again here or in the desktop game." % [SaveSystem.name_of(slot), fname])
		return
	_ask_file(FileDialog.FILE_MODE_SAVE_FILE, fname, func(path: String) -> void:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			_file_done("Could not write %s." % path)
			return
		f.store_string(text)
		f.close()
		_file_done("\"%s\" was exported to %s." % [SaveSystem.name_of(slot), path]))


func import_save() -> void:
	if OS.has_feature("web"):
		_picked_cb = JavaScriptBridge.create_callback(func(args: Array) -> void:
			if args.size() >= 2:
				take_file(String(args[0]), String(args[1])))
		var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
		window.dinoparkPicked = _picked_cb
		JavaScriptBridge.eval("""
			(function () {
				var input = document.createElement('input');
				input.type = 'file';
				input.accept = '.json,application/json';
				input.onchange = function () {
					var file = input.files[0];
					if (!file) return;
					var reader = new FileReader();
					reader.onload = function () { window.dinoparkPicked(file.name, reader.result); };
					reader.readAsText(file);
				};
				input.click();
			})();
		""", true)
		return
	_ask_file(FileDialog.FILE_MODE_OPEN_FILE, "", func(path: String) -> void:
		take_file(path.get_file(), FileAccess.get_file_as_string(path)))


## A chosen file's name and text: taken in as a new save, or refused with why.
func take_file(fname: String, text: String) -> void:
	var problem := SaveSystem.import_problem(text)
	if problem != "":
		_file_done(problem)
		return
	var slot := SaveSystem.import_text(text, fname.get_basename().trim_suffix(".dinopark"))
	_file_done("Imported as \"%s\"." % SaveSystem.name_of(slot) if slot != "" else "Could not write the save file.")


func _file_done(note: String) -> void:
	_file_note = note
	_armed = ""
	if title_mode or browser_open():
		_fill_saves()


func _ask_file(mode: FileDialog.FileMode, fname: String, cb: Callable) -> void:
	if _file_dialog != null:
		_file_dialog.queue_free()
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.file_mode = mode
	_file_dialog.use_native_dialog = true
	_file_dialog.filters = PackedStringArray(["*.json ; Saved parks"])
	_file_dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if fname != "":
		_file_dialog.current_file = fname
	_file_dialog.file_selected.connect(cb)
	add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.6)


func _load(slot: String) -> void:
	var data := SaveSystem.read(slot)
	if data.is_empty():
		Game.post("That save could not be read.", "warn")
		return
	close()
	Game.pending_load = data
	if title_mode:
		Title.start(get_tree())
	else:
		Loading.reload(get_tree())


# --- Sandbox -------------------------------------------------------------------

const SANDBOX_CATEGORY := "Grants"


## Money for nothing, for trying things out. It is booked as "Grants" (not
## operating income), so the Finances window shows where it came from.
static func grant(amount: int) -> void:
	Game.earn(amount, SANDBOX_CATEGORY)
	Game.post("Sandbox: a grant of $%s." % Hud.thousands(amount), "good")


func _build_sandbox(col: VBoxContainer) -> void:
	_heading(col, "Sandbox  (for trying things out: grants show in Finances as \"%s\")" % SANDBOX_CATEGORY)
	var row := HBoxContainer.new()
	col.add_child(row)
	for amount: int in [10000, 100000, 1000000]:
		_button(row, "+$%s" % Hud.thousands(amount), func() -> void: grant(amount))
	_button(col, "Unlock all park development", func() -> void:
		Game.research.unlock_all()
		Game.post("Sandbox: every park development project is unlocked.", "good"))
	# The giant (entities/titan.gd) at once, instead of one day in a thousand.
	_button(col, "Release %s" % Titan.NAME, func() -> void:
		if Game.titan.active():
			Game.post("Sandbox: %s is already here." % Titan.NAME, "warn")
		elif Game.titan.summon():
			close()
		else:
			Game.post("Sandbox: %s found no dry ground to come from." % Titan.NAME, "warn"))

## Exercises (scripts/exercises.gd): one entry each, started with a second click.
func _build_exercises_tab(col: VBoxContainer) -> void:
	_heading(col, "Exercises are ready-made parks, each with one assignment." + ("" if title_mode else " Starting one leaves the park you are playing (save it first)."))
	for id: String in DevEdits.ids("exercise"):
		var def := DevEdits.def_of("exercise", id)
		var panel := PanelContainer.new()
		col.add_child(panel)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		panel.add_child(box)
		var head := HBoxContainer.new()
		box.add_child(head)
		var t := Label.new()
		t.text = String(def["title"])
		t.add_theme_font_size_override("font_size", 18)
		t.add_theme_color_override("font_color", Hud.ACCENT)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(t)
		var sub := Label.new()
		sub.text = String(def.get("lesson", ""))
		sub.modulate = Color(0.75, 0.78, 0.75)
		head.add_child(sub)
		var goal := Label.new()
		goal.text = "Goal: %s" % str(def.get("goal", ""))
		goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		goal.custom_minimum_size = Vector2(470, 0)
		box.add_child(goal)
		_heading(box, str(def.get("brief", "")))
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		box.add_child(row)
		var size := Label.new()
		size.text = "%s island, $%s to start  " % [Game.MAP_SIZE_NAMES[maxi(0, Game.MAP_SIZES.find(int(def["cells"])))].get_slice(" ", 0), Hud.thousands(int(def["money"]))]
		size.modulate = Color(0.75, 0.78, 0.75)
		row.add_child(size)
		_exercise_buttons[id] = _button(row, "Start", func() -> void: _start_exercise(id))


## Missions (scripts/missions.gd), on the title only: one entry each with the best time.
func _build_missions_tab(col: VBoxContainer) -> void:
	# _heading(col, "Missions are trials on foot in a nature reserve. Every try is on the same island, so your times compare.")
	for id: String in DevEdits.ids("mission"):
		var def := DevEdits.def_of("mission", id)
		var panel := PanelContainer.new()
		col.add_child(panel)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		panel.add_child(box)
		var t := Label.new()
		t.text = String(def["title"])
		t.add_theme_font_size_override("font_size", 18)
		t.add_theme_color_override("font_color", Hud.ACCENT)
		box.add_child(t)
		var goal := Label.new()
		goal.text = "Goal: %s" % str(def.get("goal", ""))
		goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		goal.custom_minimum_size = Vector2(470, 0)
		box.add_child(goal)
		_heading(box, str(def.get("brief", "")))
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		box.add_child(row)
		var best := Missions.best(id)
		var note := Label.new()
		note.text = "%s island   Best time: %s  " % [Game.MAP_SIZE_NAMES[maxi(0, Game.MAP_SIZES.find(int(def["cells"])))].get_slice(" ", 0),
				Missions.time_text(best) if best > 0.0 else "none yet"]
		note.modulate = Color(0.75, 0.78, 0.75)
		row.add_child(note)
		_button(row, "Start", func() -> void: _start_mission(id))


func _start_mission(id: String) -> void:
	close()
	if DevEdits.edited("mission", id):
		DevEdits.start("mission", id, "play", get_tree())
		return
	Game.pending_load = {}
	Game.pending_exercise = ""
	Game.pending_mission = id
	Title.start(get_tree())


func _start_exercise(id: String) -> void:
	if _exercise_armed != id and not title_mode:
		_disarm_exercises()
		_exercise_armed = id
		(_exercise_buttons[id] as Button).text = "Click again to leave this park and start"
		return
	close()
	if DevEdits.edited("exercise", id):
		DevEdits.start("exercise", id, "play", get_tree())
		return
	Game.pending_load = {}
	Game.pending_exercise = id
	if title_mode:
		Title.start(get_tree())
	else:
		Loading.reload(get_tree())


func _disarm_exercises() -> void:
	_exercise_armed = ""
	for k: String in _exercise_buttons:
		(_exercise_buttons[k] as Button).text = "Start"


## Rebuilt whenever a setting changes, so the preset and the options stay in step.
func _build_graphics_tab() -> void:
	var col := _graphics_box
	for c in col.get_children():
		c.queue_free()
	_option(col, "Quality preset", Settings.PRESET_NAMES.slice(0, 4) if Settings.preset != Settings.CUSTOM else Settings.PRESET_NAMES, Settings.preset, func(i: int) -> void:
		if i < Settings.CUSTOM:
			Settings.apply_preset(i)
			_build_graphics_tab.call_deferred())
	_heading(col, "Medium is the default and should run smoothly on integrated graphics. Ultra is the most your hardware may manage. If the game stutters, step down. F3 shows the frame rate.")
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
	_option(col, "Nights in a reserve", Settings.NIGHT_NAMES, Settings.night_light, func(i: int) -> void: Settings.set_value("night_light", i))
	_option(col, "Anti-aliasing", ["Off", "2x", "4x"], Settings.msaa, func(i: int) -> void: set_and_refresh.call("msaa", i))
	_option(col, "3D resolution", ["50%", "75%", "100%"], [0.5, 0.75, 1.0].find(Settings.render_scale), func(i: int) -> void: set_and_refresh.call("render_scale", [0.5, 0.75, 1.0][i]))


func _build_interface_tab(col: VBoxContainer) -> void:
	_option(col, "Interface size", ["Small", "Normal", "Large", "Larger"], Settings.UI_SCALES.find(Settings.ui_scale), func(i: int) -> void: Settings.set_value("ui_scale", Settings.UI_SCALES[i]))
	_option(col, "Distances", Units.DIST_NAMES, Settings.dist_unit, func(i: int) -> void: Settings.set_value("dist_unit", i))
	_option(col, "Elevations", Units.HEIGHT_NAMES, Settings.height_unit, func(i: int) -> void: Settings.set_value("height_unit", i))
	_option(col, "Frame rate and draw calls (F3)", ["Hidden", "Shown"], 1 if Settings.show_stats else 0, func(i: int) -> void: Settings.set_value("show_stats", i == 1))


func _build_audio_tab(col: VBoxContainer) -> void:
	_option(col, "Sound", ["On", "Muted"], 1 if Settings.mute else 0, func(i: int) -> void: Settings.set_value("mute", i == 1))
	_slider(col, "Master volume", "vol_master", "")
	_slider(col, "Dinosaurs, vehicles and footsteps", "vol_effects", "Effects")
	_slider(col, "Ambience (wind, birds, surf, rain, crowds)", "vol_ambience", "Ambience")
	_slider(col, "Interface", "vol_ui", "UI")
	_option(col, "Background music", ["Off", "On"], 1 if Settings.music else 0, func(i: int) -> void: Settings.set_value("music", i == 1))
	_slider(col, "Music volume", "vol_music", "")
	_slider(col, "Voices (guests, staff, the manager)", "vol_speech", "Speech")
	_option(col, "Advisers speak their advice", ["Off", "On"], 1 if Settings.manager_voice else 0, func(i: int) -> void: Settings.set_value("manager_voice", i == 1))
	_option(col, "Guests remark as you walk past", ["Off", "On"], 1 if Settings.guest_remarks else 0, func(i: int) -> void: Settings.set_value("guest_remarks", i == 1))
	_heading(col, "Every sound is synthesized for the game, and the voices come from a text-to-speech model. Calls and engines are heard near the camera. Walking (Tab) brings the ambience closer.")


## A 0-100% slider for a volume setting; letting go plays a sample on `bus`.
func _slider(parent: Node, text: String, key: String, bus: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var pct := Label.new()
	pct.custom_minimum_size = Vector2(48, 0)
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var s := HSlider.new()
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(190, 0)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.min_value = 0
	s.max_value = 100
	s.step = 5
	s.value = roundf(float(Settings.get(key)) * 100.0)
	pct.text = "%d%%" % int(s.value)
	s.value_changed.connect(func(v: float) -> void:
		pct.text = "%d%%" % int(v)
		Settings.set_value(key, v / 100.0))
	s.drag_ended.connect(func(_changed: bool) -> void: Audio.preview(bus))
	row.add_child(s)
	row.add_child(pct)


func _build_controls_tab(col: VBoxContainer) -> void:
	for line: String in [
		"Left-click: inspect a dinosaur, guest, vehicle or building (works with any tool).",
		"Double-click: follow it with the camera.",
		"Right-click: use the current build tool (hold or drag for paths, fences, terrain).",
		"Esc: back to inspecting, then close the inspector, then this menu.",
		"Left-drag or WASD / arrows: pan.   Mouse wheel or + / -: zoom.",
		"With a terrain, tree, rock, path or bulldoze tool: mouse wheel sets its size or width, Ctrl + wheel zooms.",
		"Placing a restaurant or food stand: mouse wheel goes through its styles, Ctrl + wheel zooms.",
		"Ctrl + left-drag or middle-drag: turn and tilt.   Q / E: turn.   Z / C or Shift + wheel: tilt.",
		"V: top-down view.   Home: reset the view.   R: rotate a building while placing it (otherwise R picks the Road tool).",
		"Space: pause.   1 / 2 / 3: game speed.   F5 / F9: quick save / load.   F3: stats.   N: park manager's advice.",
		"Tool hotkeys: %s." % BuildTool.hotkey_help(),
		"Tab: walk the park yourself. Tab again goes back to the park view.",
		"V while walking, driving, flying or indoors: switch between third person and first person. The game remembers your choice.",
		"Walking: WASD to move, Space to jump, R or Ctrl to switch between walking and running (hold Shift to run), the mouse to look, E to talk to someone or use what is in front, mouse wheel: camera distance. Walk into water to wade, and swim where it is too deep to stand. Hold Alt to free the mouse and click advice, buttons and windows (the same when driving, flying and indoors). Let go to look round again. A chat cheers a guest up for the day and spurs staff on for a while.",
		"Missions (from the main menu): you start on foot and stay on foot. The clock and the distance to the flag are beside the compass, and the flag is on the map. Esc has Restart mission.",
		"Walking in a nature reserve: you carry a rifle. Right mouse: look through the scope (wheel: zoom, hold Ctrl: steady your aim). Left mouse: fire or chop. R: reload. Wheel or the number keys: rifle, axe, spear once you have made one, fence, gate, fire, cabin, lookout, snare. Right mouse: build the one in hand, or throw the spear (left mouse thrusts). Q: the last one. Space: jump. Ctrl or Caps Lock: run or walk. Hold Shift: crouch, C: stay crouched. Z: lie down (animals see you less crouched and less again lying down). B: sleep. L: torch. E: inventory and your survival record. F: cut meat from a carcass, cook at a fire, drink and fill your canteen at fresh water, pick up your dropped pack. X: eat. T: drink from your canteen. H: bandage a wound or a sprained leg. Animals downwind smell you however well you hide: the compass shows where your scent drifts. Stand at tracks or blood to read them. Meat spoils, and raw meat can make you sick. Wet at night you grow cold: get to a fire or into your cabin. Nights are long and dark, most animals sleep through them, and raptors hunt in packs. If you die you drop your pack and wake at your cabin.",
		"Driving: walk up to any jeep, truck, bus or buggy and press F (or select it and choose Drive it yourself). W: forward, S: brake, then reverse, A / D: steer. Stop and press E to get out. The driver goes on with the job.",
		("Helicopter: walk up to it on its Helipad and press E (or select it and choose Fly it yourself). W / S: forward and back, A / D: turn, Space: climb, %s: descend, mouse: look round, wheel: camera distance. Land on open ground and press E to get out. The pilot flies it home. The pilot points out calls as they come in. Do them yourself, or press H and the pilot flies that one. G arms and disarms the gun. Hold the left mouse button to fire where you are looking. In your own view (V) a reticle in the middle of the screen is the sight. It kills any animal or person it hits, and each death costs what it always does." % ("C" if OS.has_feature("web") else "C or Ctrl")),
		"Doing the job yourself (F, when the prompt offers it): from the helicopter dart a dinosaur below, hover low over a sleeping one to sling it and set it down elsewhere, land by a guest who has collapsed to take him aboard and land by a First Aid Clinic to hand him over. Ranger jeep: dart, treat, load and let out dinosaurs. Maintenance truck: mend fences and fix buildings. Bus: stop at a Bus Stop and the doors open by themselves for anyone getting off or on there (passengers get off only at the stop they are riding to, and the prompt says where that is and when the doors are shut again), or stop beside a path anywhere and press F to let everyone off to walk. Safari jeep: take guests aboard and let them off at its station. Paramedic's buggy: treat a guest or drive him to the clinic. Each costs what the crew's work costs.",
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
		_tabs.current_tab = mini(tab, _tabs.get_tab_count() - 1)
	Audio.ui("ui_open")
	if not is_open():
		_speed_before = Game.speed   # exactly as it was, paused or not: closing gives it back
	Game.speed = 0.0
	_quit_armed = false
	if not title_mode:
		_quit_button.text = "Quit to main menu"
		_mission_row.visible = Game.mission != null and is_instance_valid(Game.mission)
	_disarm_exercises()
	_refresh()
	_root.visible = true


## Opens the menu on the tab of that name (the title's "Developer").
func open_named(tab_name: String) -> void:
	for i in _tabs.get_tab_count():
		if _tabs.get_tab_control(i).name == tab_name:
			open(i)
			return
	open()


func close() -> void:
	if not is_open():
		return
	close_browser()
	_root.visible = false
	Audio.ui("ui_close")
	if not title_mode:
		Game.speed = _speed_before


func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		if browser_open():
			close_browser()
		else:
			close()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	for c in _awards_box.get_children():
		_awards_box.remove_child(c)
		c.queue_free()
	Achievements.fill(_awards_box, 480.0)
	_armed = ""
	if title_mode:
		_fill_saves()
		return
	var h := SaveSystem.head(SaveSystem.current) if SaveSystem.current != "" else {}
	if h.is_empty():
		_current_label.text = "This park has not been saved yet."
		_current_save.text = "Save"
		_current_save.tooltip_text = "Saves this park as a new save."
	else:
		_current_label.text = "%s\n%s  -  saved %s" % [h["name"], h["summary"], SaveSystem.when(int(h["saved_at"])).to_lower()]
		_current_save.text = "Save"
		_current_save.tooltip_text = "Saves over \"%s\" with the park as it is now." % h["name"]
	# The island's seed, to share. Parks from before 2026-12-11 have none.
	_seed_label.visible = Game.island_seed >= 0 and Game.exercise == null
	if _seed_label.visible:
		var size_name := Game.MAP_SIZE_NAMES[Game.MAP_SIZES.find(Game.map_cells)] if Game.MAP_SIZES.has(Game.map_cells) else "%d cells" % Game.map_cells
		_seed_label.text = "Island seed %d (%s)" % [Game.island_seed, size_name]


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
