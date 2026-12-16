class_name MenuTest
extends Node
## --demo --menutest: the Esc menu's tabs (Menu) in each place it is shown.
##
##  - In a park: Game, Graphics, Interface, Sound, Controls, Sandbox,
##    Achievements, and no Exercises (Matt, 2026-12-11: those start from the
##    title). The Game tab names the island's seed.
##  - In a nature reserve: the same without the Sandbox (no money there).
##  - On the title: Load, Exercises (a Start for every exercise), Graphics,
##    Interface, Sound, Controls, Achievements, Credits with licenses, and no Sandbox.
##  - Opening it pauses the game, closing gives the speed back (`Game.hold`, shared with every dialog).
##  - The modes (`Game.mode()`, `Game.has(rule)`): which mode each of a park,
##    an exercise, a reserve and a mission is, and that every `has(&"...")`
##    in the scripts names a rule of `Game.RULES`.

const PARK: Array[String] = ["Game", "Graphics", "Interface", "Sound", "Controls", "Sandbox", "Achievements"]
const RESERVE: Array[String] = ["Game", "Graphics", "Interface", "Sound", "Controls", "Achievements"]
const TITLE: Array[String] = ["Load", "Exercises", "Missions", "Graphics", "Interface", "Sound", "Controls", "Achievements", "Credits"]

var main: Node
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("MENU %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


static func tabs_of(m: Menu) -> Array[String]:
	var out: Array[String] = []
	for c in m._tabs.get_children():
		out.append(String(c.name))
	return out


## A menu made as the title or a reserve would make it, its tabs, then freed.
func _made(title: bool, reserve: bool) -> Menu:
	var was := Game.reserve
	Game.reserve = reserve
	var m := Menu.new()
	m.title_mode = title
	add_child(m)
	Game.reserve = was
	return m


func _process(_delta: float) -> void:
	set_process(false)
	var menu: Menu = main.menu
	var theme := menu._root.theme
	var body_font := theme.default_font as FontVariation
	var title_font := theme.get_font("font", "PlateTitle") as FontVariation
	_check(body_font != null and body_font.base_font is FontFile, "the imported body font is available")
	_check(title_font != null and title_font.base_font is FontFile, "the imported title font is available")
	var tabs := tabs_of(menu)
	_check(tabs == PARK, "a park's menu: %s" % ", ".join(tabs))
	var reserve := _made(false, true)
	tabs = tabs_of(reserve)
	_check(tabs == RESERVE, "a reserve's menu: %s" % ", ".join(tabs))
	reserve.queue_free()
	var title := _made(true, false)
	tabs = tabs_of(title)
	var want := TITLE.duplicate()
	if DevEdits.enabled():
		want.append("Developer")   # only where the game is worked on (DevEdits)
	_check(tabs == want, "the title's menu: %s" % ", ".join(tabs))
	_check(title._exercise_buttons.size() == Exercises.LIST.size() and Exercises.LIST.size() > 0,
		"a Start for each of the %d exercises" % Exercises.LIST.size())
	title.open_named("Credits")
	var credits := title._tabs.get_current_tab_control()
	_check(credits.name == &"Credits", "Credits opens by name")
	var body := credits.find_children("*", "RichTextLabel", true, false)
	var options := credits.find_children("*", "OptionButton", true, false)
	_check(body.size() == 1 and options.size() == 1, "one license reader and section list")
	if body.size() == 1 and options.size() == 1:
		_licenses(options[0], body[0])
	title.close()
	title.queue_free()
	# Opening it pauses the game and fills in the Game tab, closing it gives
	# the speed back.
	Game.speed = 2.0
	menu.open()
	var paused := menu.is_open() and Game.speed == 0.0
	_check(menu._seed_label.visible and str(Game.island_seed) in menu._seed_label.text,
		"the Game tab names the island's seed (%s)" % menu._seed_label.text)
	menu.close()
	_check(paused and not menu.is_open() and Game.speed == 2.0, "opening pauses, closing gives the speed back")
	# Every pause for the player's attention goes through Game.hold / release
	# (dialogs and the menu, 2026-12-13): holds stack, the last gives the
	# speed back, paused stays paused, and a speed set meanwhile is kept.
	var a := Node.new()
	var b := Node.new()
	Game.speed = 3.0
	Game.hold(a)
	Game.hold(b)
	Game.release(a)
	var still := Game.speed == 0.0
	Game.release(b)
	_check(still and Game.speed == 3.0, "two holds: paused until the last goes, then the speed comes back")
	Game.speed = 0.0
	Game.hold(a)
	Game.release(a)
	_check(Game.speed == 0.0, "paused before a hold: still paused after it")
	Game.speed = 2.0
	Game.hold(a)
	Game.speed = 4.0
	Game.release(a)
	Game.release(b)
	_check(Game.speed == 4.0, "a speed set while held is kept, and letting go of nothing changes nothing")
	Game.speed = 2.0
	Game.hold(a)
	menu.open()
	menu.close()
	_check(Game.speed == 0.0, "the menu over a paused dialog leaves it paused")
	Game.release(a)
	_check(Game.speed == 2.0, "and the dialog gives the speed back")
	a.free()
	b.free()
	_modes()
	print("MENUTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


func _licenses(picker: OptionButton, body: RichTextLabel) -> void:
	var texts := {}
	for i in picker.item_count:
		picker.item_selected.emit(i)
		texts[picker.get_item_text(i)] = body.text
	_check(body.scroll_active and body.selection_enabled, "notices scroll and can be copied")
	_check(texts.get("Godot Engine (MIT)") == Engine.get_license_text(), "Godot notice matches the engine")
	var components: String = texts.get("Godot components", "")
	_check("FreeType" in components and "ENet" in components, "bundled libraries")
	var licenses := Engine.get_license_info()
	for key: String in licenses:
		_check(texts.get(key) == licenses[key], "full license for " + key)
	for section: String in ["Dinosaur models", "People", "Voices", "Ask Dave", "Fonts", "Native library"]:
		_check(not String(texts.get(section, "")).is_empty(), "credits for " + section)


## The four modes and the rules table (2026-12-13, shared mechanics item 18).
func _modes() -> void:
	_check(Game.mode() == "park" and Game.has(&"money") and not Game.has(&"survival"), "the showcase is a park: %s" % Game.mode())
	var ex := Exercises.new()
	Game.exercise = ex
	var in_ex := Game.mode()
	Game.exercise = null
	ex.free()
	Game.reserve = true
	var in_reserve := Game.mode()
	var ms := Missions.new()
	Game.mission = ms
	var in_mission := Game.mode()
	var mission_rules := Game.has(&"kit") and not Game.has(&"saving") and not Game.has(&"ailments") and Game.in_mission()
	Game.mission = null
	ms.free()
	Game.reserve = false
	_check(in_ex == "exercise" and in_reserve == "reserve" and in_mission == "mission" and mission_rules,
		"an exercise, a reserve and a mission: %s, %s, %s" % [in_ex, in_reserve, in_mission])
	var all := Game.PARK | Game.EXERCISE | Game.RESERVE | Game.MISSION
	for rule: StringName in Game.RULES:
		var bits := int(Game.RULES[rule])
		_check(bits != 0 and bits & ~all == 0, "the rule %s names modes" % rule)
	# Every rule asked for is in the table: an unknown one would stop the
	# function that asks, maybe only in a mode no test plays.
	var asked := {}
	var re := RegEx.create_from_string("(?:Game\\.|[^.\\w])has\\(&\"(\\w+)\"\\)")
	var dirs: Array[String] = ["res://scripts"]
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(dir):
			dirs.append(dir.path_join(sub))
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				for m in re.search_all(FileAccess.get_file_as_string(dir.path_join(f))):
					asked[m.get_string(1)] = f
	var unknown: Array[String] = []
	for rule: String in asked:
		if not Game.RULES.has(StringName(rule)):
			unknown.append("%s (%s)" % [rule, asked[rule]])
	_check(asked.size() >= 15 and unknown.is_empty(), "%d rules asked for, all in Game.RULES%s" % [asked.size(), "" if unknown.is_empty() else ": not " + ", ".join(unknown)])
