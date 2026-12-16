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
	title.theme_type_variation = "PlateTitle"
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
	if not title_mode and Game.has(&"money"):
		_build_sandbox(_tab(tabs, "Sandbox"))
	_awards_box = _tab(tabs, "Achievements")
	if title_mode:
		var credits := VBoxContainer.new()
		credits.name = "Credits"
		tabs.add_child(credits)
		credits.visibility_changed.connect(_show_credits.bind(credits))
	# Last, so the other tabs keep their places (Title opens them by number).
	if title_mode and DevEdits.enabled():
		_dev = DevTools.new()
		var scroll := ScrollContainer.new()
		scroll.name = "Developer"
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tabs.add_child(scroll)
		_dev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(_dev)
	_button(col, "Back" if title_mode else "Resume", close).theme_type_variation = "PlateAction"
	_root.visible = false


## Read the notices only on the first visit. Lay out one section at a time
## so even the long legal texts don't slow down opening the menu.
func _show_credits(col: VBoxContainer) -> void:
	if not col.is_visible_in_tree() or col.get_child_count() > 0:
		return
	var pages := preload("res://scripts/ui/licenses.gd").sections()
	if pages.is_empty():
		_heading(col, "Could not load the credits.")
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	var heading := Label.new()
	heading.text = "Licenses"
	heading.theme_type_variation = "PlateTitle"
	heading.add_theme_font_size_override("font_size", 22)
	row.add_child(heading)
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.get_popup().max_size.y = 360
	row.add_child(picker)
	for section: String in pages:
		picker.add_item(section)
	var body := RichTextLabel.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_color_override("default_color", UiKit.TEXT)
	body.selection_enabled = true
	col.add_child(body)
	picker.item_selected.connect(func(index: int) -> void:
		body.text = pages[picker.get_item_text(index)]
		body.scroll_to_line(0))
	picker.item_selected.emit(0)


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
		_heading(col, "Saved parks, the newest first  (in the park, %s quick-saves and %s quick-loads)" % [Keys.short("quick_save"), Keys.short("quick_load")])
		_title_list = VBoxContainer.new()
		_title_list.add_theme_constant_override("separation", 6)
		col.add_child(_title_list)
		_button(col, IMPORT_LABEL, import_save).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		return
	_mission_row = _button(col, "Restart mission", func() -> void:
		close()
		if Game.in_mission():
			Game.mission.restart())
	_mission_row.visible = false
	_heading(col, "Save and load  (%s quick-saves, %s quick-loads)" % [Keys.short("quick_save"), Keys.short("quick_load")])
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
			_quit_button.text = "Are you sure?")
	_button(col, "Quit to desktop", func() -> void: get_tree().quit())
	# The island's seed, at the foot of the tab (Matt, 2026-12-11).
	_seed_label = Label.new()
	_seed_label.add_theme_color_override("font_color", UiKit.DIM)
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
	_browser_title.theme_type_variation = "PlateTitle"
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
	UiKit.clear(box)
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
		name.theme_type_variation = "PlateTitle"
		name.clip_text = true
		text.add_child(name)
		var sub := Label.new()
		# A save this game cannot load says why: too old, too new, or in the browser a Large or Huge island.
		sub.text = "%s  -  %s" % [h["summary"], SaveSystem.when(int(h["saved_at"]))] if h["ok"] else String(h["why"])
		sub.add_theme_color_override("font_color", UiKit.DIM)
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
		ex.tooltip_text = "Keep this save as a file of your own. It loads in the desktop and the browser game alike." if Edition.cells_ok(int(h["cells"])) \
			else "Keep this save as a file of your own. It loads in the desktop game."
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
		var where := "again here or in the desktop game" if Edition.cells_ok(int(SaveSystem.head(slot).get("cells", 0))) else "in the desktop game"
		_file_done("\"%s\" was downloaded as %s. Keep that file: it can be imported %s." % [SaveSystem.name_of(slot), fname, where])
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
		t.theme_type_variation = "PlateTitle"
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(t)
		var sub := Label.new()
		sub.text = String(def.get("lesson", ""))
		sub.add_theme_color_override("font_color", UiKit.DIM)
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
		size.add_theme_color_override("font_color", UiKit.DIM)
		row.add_child(size)
		var start := _button(row, "Start", func() -> void: _start_exercise(id))
		# The browser version (Matt, 2026-12-13): an exercise on a Large or
		# Huge island is listed but cannot be started.
		if not Edition.cells_ok(int(def["cells"])):
			start.text = Edition.DESKTOP_ONLY
			start.tooltip_text = Edition.size_problem(int(def["cells"]))
			start.disabled = true
		_exercise_buttons[id] = start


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
		t.theme_type_variation = "PlateTitle"
		box.add_child(t)
		var goal := Label.new()
		goal.text = "Goal: %s" % str(def.get("goal", ""))
		goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		goal.custom_minimum_size = Vector2(470, 0)
		box.add_child(goal)
		_heading(box, Missions.brief_text(def))
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		box.add_child(row)
		var best := Missions.best(id)
		var note := Label.new()
		note.text = "%s island   Best time: %s  " % [Game.MAP_SIZE_NAMES[maxi(0, Game.MAP_SIZES.find(int(def["cells"])))].get_slice(" ", 0),
				Missions.time_text(best) if best > 0.0 else "none yet"]
		note.add_theme_color_override("font_color", UiKit.DIM)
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
	if not Edition.cells_ok(int(DevEdits.def_of("exercise", id)["cells"])):
		return   # the browser version: a Large or Huge island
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
		var b := _exercise_buttons[k] as Button
		if not b.disabled:   # one the browser cannot start keeps its note
			b.text = "Start"


## Rebuilt whenever a setting changes, so the preset and the options stay in step.
func _build_graphics_tab() -> void:
	var col := _graphics_box
	UiKit.clear(col)
	_option(col, "Quality preset", Settings.PRESET_NAMES.slice(0, 4) if Settings.preset != Settings.CUSTOM else Settings.PRESET_NAMES, Settings.preset, func(i: int) -> void:
		if i < Settings.CUSTOM:
			Settings.apply_preset(i)
			_build_graphics_tab.call_deferred())
	var set_and_refresh := func(key: String, value: Variant) -> void:
		Settings.set_value(key, value)
		_build_graphics_tab.call_deferred()
	_option(col, "Render distance", ["Short", "Normal", "Far", "Very far"], Settings.view, func(i: int) -> void: set_and_refresh.call("view", i))
	_option(col, "Model detail", ["Low", "Medium", "High", "Very high"], Settings.models, func(i: int) -> void: set_and_refresh.call("models", i))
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
	_option(col, "Frame rate and draw calls (%s)" % Keys.short("stats"), ["Hidden", "Shown"], 1 if Settings.show_stats else 0, func(i: int) -> void: Settings.set_value("show_stats", i == 1))
	_option(col, "Management dock", ["Icons", "Icons and names"], 1 if Settings.dock_labels else 0, func(i: int) -> void: Settings.set_value("dock_labels", i == 1))


func _build_audio_tab(col: VBoxContainer) -> void:
	_option(col, "Sound", ["On", "Muted"], 1 if Settings.mute else 0, func(i: int) -> void: Settings.set_value("mute", i == 1))
	_slider(col, "Master volume", "vol_master", "")
	_slider(col, "Dinosaurs, vehicles and footsteps", "vol_effects", "Effects")
	_slider(col, "Ambience (wind, birds, surf, rain, crowds)", "vol_ambience", "Ambience")
	_slider(col, "Interface", "vol_ui", "UI")
	_option(col, "Background music", ["Off", "On"], 1 if Settings.music else 0, func(i: int) -> void: Settings.set_value("music", i == 1))
	_slider(col, "Music volume", "vol_music", "")
	# The browser version has no voices (Matt, 2026-12-13): nothing to set for them.
	if not Edition.voices():
		_heading(col, VOICELESS_NOTE)
		return
	_slider(col, "Voices (guests, staff, the manager)", "vol_speech", "Speech")
	_option(col, "Advisers speak their advice", ["Off", "On"], 1 if Settings.manager_voice else 0, func(i: int) -> void: Settings.set_value("manager_voice", i == 1))
	_option(col, "Guests remark as you walk past", ["Off", "On"], 1 if Settings.guest_remarks else 0, func(i: int) -> void: Settings.set_value("guest_remarks", i == 1))
	_heading(col, "Every sound is synthesized for the game, and the voices come from a text-to-speech model. Calls and engines are heard near the camera. Walking (%s) brings the ambience closer." % Keys.short("walk_mode"))


## The Sound tab's note in the browser version, which has no voices.
const VOICELESS_NOTE := "Every sound is synthesized for the game. Calls and engines are heard near the camera. Walking (Tab) brings the ambience closer. Voices are in the desktop version only."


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


## The Controls tab: one table per way of playing, grouped, key on the left
## (Matt, 2026-12-12: the paragraphs were unreadable). Keep it in step with
## CameraRig._walk_input, BuildTool.HOTKEYS and main._unhandled_input.
var controls_pages: Array[VBoxContainer] = []   # the Controls tab, one per way of playing (pictures, tests)
var _controls_picks: Array[Button] = []
var _controls_col: VBoxContainer
var _controls_filled := false     # the tab's rows are made when it is first shown (`_need_controls`)
var _controls_page := 0
var rebinding := ""               # the action waiting for a key (Keys), "" if none
var _key_buttons := {}            # action id -> its Button in the tab

## The Controls tab (Matt, 2026-12-12: the paragraphs were unreadable; then
## "let the player change hotkeys"): a page per way of playing, picked by the
## buttons at the top, each a table of key and short action in groups. A row
## that is a String is an action of `Keys`: its key is a button, click it and
## press a key. Other rows are [key, action] and fixed (the mouse, Esc).
const CONTROLS := [
	["Park view", [
		["Mouse", [
			["Left click", "Inspect anything"],
			["Double-click", "Follow it with the camera"],
			["Right click", "Use the build tool (hold or drag)"],
			["Left drag", "Pan"],
			["Ctrl + left drag", "Turn and tilt"],
			["Middle drag", "Turn and tilt"],
			["Wheel", "Zoom, or size of the tool"],
			["Ctrl + wheel", "Zoom while a tool is sized"],
			["Shift + wheel", "Tilt"],
		]],
		["Camera", ["forward", "back", "left", "right", "turn_left", "turn_right", "tilt_down", "tilt_up", "zoom_in", "zoom_out", "top_down", "reset_view"]],
		["Game", ["pause", "speed_1", "speed_2", "speed_3", ["Esc", "Back, close, menu"], "walk_mode", "map", "advice", "quick_save", "quick_load", "stats", "hide_ui"]],
		["Build tools", ["rotate", "tool_select", "tool_path", "tool_road", "tool_fence", "tool_high", "tool_track", "tool_tree", "tool_rock",
			"tool_raise", "tool_lower", "tool_flatten", "tool_pond", "tool_bulldoze", "tool_measure"]],
	]],
	["Walking", [
		["Move", ["forward", "back", "left", "right", ["Mouse", "Look"], "jump", "run", "crouch_hold", "crouch", "prone", ["Wheel", "Camera distance"], "view", "walk_mode"]],
		["Act", ["use", ["1 to 9", "Pick an answer in a conversation"], "drive", "free_mouse"]],
	]],
	["Driving", [
		["Vehicle", ["drive", "forward", "back", "left", "right", "use"]],
	]],
	["Helicopter", [
		["Fly", ["use", "forward", "back", "left", "right", "climb", "descend", ["Mouse", "Look"]]],
		["Work", ["drive", "hand_call", "gun", ["Left mouse (hold)", "Fire"]]],
	]],
	["Nature reserve", [
		["Move", ["forward", "back", "left", "right", "jump", "run", "crouch_hold", "crouch", "prone", "sleep"]],
		["Hands", ["slot_1", "slot_2", "slot_3", ["Wheel", "Next in hand"], "swap"]],
		["Rifle", [["Right mouse (hold)", "Aim"], ["Left mouse", "Fire"], "breath", "reload"]],
		["Axe and spear", [["Left mouse", "Chop, or thrust the spear"], ["Right mouse", "Throw the spear"]]],
		["Items", ["inventory", ["Right mouse", "Build what you picked"], "use", "eat", "sip", "bandage", "torch", "notes"]],
	]],
	["Missions", [
		["Animal", ["bite", "eat", "use", "run", "view"]],
		["Extra", ["slot_4", ["Esc", "Restart mission"], ["Tab", "Off: you stay on foot"]]],
	]],
]


func _build_controls_tab(col: VBoxContainer) -> void:
	_controls_col = col
	# Its rows are made when the tab is first shown, not with the menu: they
	# were about half of building the menu (55 of 114 ms in the cloud), the
	# longest frame left while a park starts (docs/perf/render-thread.md).
	_tabs.tab_changed.connect(func(_i: int) -> void: _need_controls())


## Makes the Controls tab's rows if they are not made yet and the tab is the
## one showing (or `always`: something is about to read them).
func _need_controls(always := false) -> void:
	if _controls_filled:
		return
	if always or _tabs.get_current_tab_control() == _controls_col.get_parent():
		_fill_controls()


func _fill_controls() -> void:
	_controls_filled = true
	var col := _controls_col
	UiKit.clear(col)
	controls_pages.clear()
	_controls_picks.clear()
	_key_buttons.clear()
	var top := HBoxContainer.new()
	col.add_child(top)
	var note := Label.new()
	note.text = "Click a key, then press the new one. Esc cancels."
	note.add_theme_color_override("font_color", UiKit.DIM)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(note)
	var reset := _button(top, "Reset all keys", func() -> void:
		Keys.reset_all()
		rebinding = ""
		_fill_controls())
	reset.disabled = not Keys.any_changed()
	# One way of playing at a time, picked by the buttons at the top.
	var picks := HFlowContainer.new()
	picks.add_theme_constant_override("h_separation", 4)
	picks.add_theme_constant_override("v_separation", 4)
	col.add_child(picks)
	var group := ButtonGroup.new()
	for pi in CONTROLS.size():
		var s: Array = CONTROLS[pi]
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 6)
		page.visible = pi == _controls_page
		col.add_child(page)
		controls_pages.append(page)
		var b := Button.new()
		b.text = String(s[0])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = page.visible
		b.focus_mode = Control.FOCUS_NONE
		b.toggled.connect(func(on: bool) -> void:
			page.visible = on
			if on:
				_controls_page = pi)
		picks.add_child(b)
		_controls_picks.append(b)
		for g: Array in s[1]:
			var sub := Label.new()
			sub.text = String(g[0]).to_upper()
			sub.add_theme_font_size_override("font_size", 12)
			sub.add_theme_color_override("font_color", UiKit.DIM)
			page.add_child(sub)
			var grid := GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 14)
			grid.add_theme_constant_override("v_separation", 3)
			page.add_child(grid)
			for row: Variant in g[1]:
				if row is String:
					_key_row(grid, String(row))
				else:
					_fixed_row(grid, String(row[0]), String(row[1]))


func _key_style(bg: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(4)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 1
	box.content_margin_bottom = 1
	return box


func _fixed_row(grid: GridContainer, key: String, what: String) -> void:
	var k := Label.new()
	k.text = key
	k.custom_minimum_size = Vector2(170, 0)
	k.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	k.add_theme_color_override("font_color", UiKit.DIM)
	k.add_theme_stylebox_override("normal", _key_style(UiKit.ROW_ODD))
	grid.add_child(k)
	_action_label(grid, what)


func _key_row(grid: GridContainer, id: String) -> void:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(170, 0)
	b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	b.add_theme_stylebox_override("normal", _key_style(Color(Palette.DEEP_TEAL, 0.09)))
	b.add_theme_stylebox_override("hover", _key_style(UiKit.ROW_HOVER))
	b.add_theme_stylebox_override("pressed", _key_style(Palette.SAND))
	b.pressed.connect(func() -> void:
		rebinding = "" if rebinding == id else id
		_show_keys())
	grid.add_child(b)
	_key_buttons[id] = b
	_action_label(grid, Keys.title(id))
	_show_key(id)


func _action_label(grid: GridContainer, what: String) -> void:
	var a := Label.new()
	a.text = what
	a.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	a.custom_minimum_size = Vector2(280, 0)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(a)


## Every key button's text and color (an action shows on several pages).
func _show_keys() -> void:
	for id: String in _key_buttons:
		_show_key(id)


func _show_key(id: String) -> void:
	var b: Button = Game.live(_key_buttons.get(id))
	if b == null:
		return
	var clash := Keys.clashes(id)
	var col := UiKit.TEXT
	if rebinding == id:
		b.text = "Press a key..."
		col = UiKit.WARN
	else:
		b.text = Keys.label(id)
		if not clash.is_empty():
			col = UiKit.BAD
		elif Keys.changed(id):
			col = UiKit.GOOD
	for st: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(st, col)
	var tip := "Click, then press the new key."
	if not clash.is_empty():
		var names: Array[String] = []
		for c: String in clash:
			names.append(Keys.title(c))
		tip = "Also: %s. Click, then press the new key." % ", ".join(names)
	if Keys.changed(id):
		tip += " Was %s." % _default_label(id)
	b.tooltip_text = tip


func _default_label(id: String) -> String:
	var bits: Array[String] = []
	for c: int in Keys.defaults(id):
		bits.append(Keys.key_name(c))
	return " or ".join(bits)


## Takes the next key for the action being rebound. Esc cancels.
func _input(event: InputEvent) -> void:
	if rebinding == "" or not is_open() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var code := (event as InputEventKey).keycode
	if code != KEY_ESCAPE:
		Keys.bind(rebinding, code)
	rebinding = ""
	get_viewport().set_input_as_handled()
	_fill_controls()


## Shows the Controls tab's page `i` (pictures).
func show_controls(i: int) -> void:
	_need_controls(true)
	if i >= 0 and i < _controls_picks.size():
		_controls_picks[i].button_pressed = true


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
	_need_controls()
	Audio.ui("ui_open")
	if title_mode:
		Game.speed = 0.0
	else:
		Game.hold(self)   # closing gives the speed back exactly as it was, paused or not
	_quit_armed = false
	if not title_mode:
		_quit_button.text = "Quit to main menu"
		_mission_row.visible = Game.in_mission()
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
	if rebinding != "":
		rebinding = ""
		_show_keys()
	_root.visible = false
	Audio.ui("ui_close")
	if not title_mode:
		Game.release(self)


func _unhandled_input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		if browser_open():
			close_browser()
		else:
			close()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	UiKit.clear(_awards_box)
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
	l.add_theme_color_override("font_color", UiKit.DIM)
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
