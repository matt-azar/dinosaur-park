extends RefCounted
## The browser version's limits on the title (Edition; Matt, 2026-12-13), a
## part of `--title --titletest` (Title._test), loaded only by that test.
##
## With --asweb (run_all `titleweb`): the island size list still has all four
## sizes, but Large and Huge are disabled and say "Desktop version only"; a
## stored Large choice selects Medium and makes a Medium park (checked when
## the test is back at the menu); an exercise on a Large island is labeled,
## disabled and cannot be started; the Sound tab has no voice settings.
## Without it (the desktop game, `titletest`): all four sizes and every
## exercise can be picked, and the voice settings are there.

const VOICE_LABELS: Array[String] = ["Voices (guests, staff, the manager)", "Advisers speak their advice", "Guests remark as you walk past"]


## The first visit's checks, with the menu built: what is wrong ("" if nothing).
static func on_title(t: Title) -> String:
	var web := Edition.web()
	# The island sizes.
	var pick := t._size_pick
	if pick == null or pick.item_count != Game.MAP_SIZES.size():
		return "the island size list"
	for i in pick.item_count:
		var big := Game.MAP_SIZES[i] > Edition.WEB_MOST_CELLS
		var name: String = Game.MAP_SIZE_NAMES[i]
		if web and big:
			if not pick.is_item_disabled(i) or pick.get_item_text(i) != "%s - %s" % [name, Edition.DESKTOP_ONLY] or pick.get_item_tooltip(i) == "":
				return "%s should be disabled and labeled (%s)" % [name, pick.get_item_text(i)]
		elif pick.is_item_disabled(i) or pick.get_item_text(i) != name:
			return "%s should be an ordinary choice (%s)" % [name, pick.get_item_text(i)]
	if pick.selected != Edition.new_park_size() or pick.is_item_disabled(pick.selected):
		return "the size selected (%d)" % pick.selected
	if web:
		# A stored Large choice (the settings' default, and the desktop's)
		# gives a Medium park. Set in memory only: the player's settings file
		# is not written; the second visit puts it back.
		Game.test_state["map_size"] = Settings.map_size
		Settings.map_size = 2
		if Edition.new_park_size() != 1 or Edition.new_park_cells() != Edition.WEB_MOST_CELLS:
			return "a stored Large choice gives %d cells" % Edition.new_park_cells()
		Settings.map_size = 3
		if Edition.new_park_cells() != Edition.WEB_MOST_CELLS:
			return "a stored Huge choice gives %d cells" % Edition.new_park_cells()
		Settings.map_size = 2
	# The exercises: one on a Large island is listed in either version.
	var large := ""
	for id: String in t._menu._exercise_buttons:
		var b := t._menu._exercise_buttons[id] as Button
		var big := int(DevEdits.def_of("exercise", id)["cells"]) > Edition.WEB_MOST_CELLS
		if big:
			large = id
		if web and big:
			if not b.disabled or b.text != Edition.DESKTOP_ONLY or b.tooltip_text == "":
				return "the exercise %s should say %s and be disabled (%s)" % [id, Edition.DESKTOP_ONLY, b.text]
		elif b.disabled or b.text != "Start":
			return "the exercise %s should have a Start (%s)" % [id, b.text]
	if large == "":
		return "no exercise on a Large or Huge island to check"
	if web:
		t._menu._start_exercise(large)
		if Game.pending_exercise != "" or Title.entered:
			Game.pending_exercise = ""
			return "the exercise %s started in the browser" % large
	# The Sound tab's voice settings.
	var texts: Array[String] = []
	for l: Node in t._menu.find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	for v: String in VOICE_LABELS:
		if texts.has(v) == web:
			return "the setting \"%s\" should be %s" % [v, "hidden" if web else "shown"]
	if texts.has(Menu.VOICELESS_NOTE) != web:
		return "the Sound tab's note"
	return ""


## Back at the menu after the new park: what is wrong ("" if nothing).
static func after_park() -> String:
	var want := Edition.new_park_cells()
	if Game.test_state.has("map_size"):
		Settings.map_size = int(Game.test_state["map_size"])
		Game.test_state.erase("map_size")
	if Game.map_cells != want:
		return "the new park has %d cells, not %d" % [Game.map_cells, want]
	if Edition.web() and Game.map_cells > Edition.WEB_MOST_CELLS:
		return "a %d-cell park in the browser" % Game.map_cells
	return ""
