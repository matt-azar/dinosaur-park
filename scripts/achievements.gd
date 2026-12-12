extends Node
## Achievements, autoloaded as `Achievements`. They belong to the player, not
## to a park: kept in user://achievements.cfg, whatever park is played or
## loaded. `LIST` is the roster in the order shown (the species ones are put
## in from Game.SPECIES); the last one is a secret: the window shows that it
## exists and nothing about how it is earned.
##
## Most are found by looking at the park once a second (`_survey`), so no
## other file needs a hook: only what cannot be read off the park afterward
## calls `Achievements.unlock(id)` itself (the secret, in Titan.take_damage).
##
## Nothing is earned or written headless, in a `--*test`, `--demo`,
## `--screenshot`, `--frames` or `--bench` run (`live()`), except by
## `--achievetest`, which keeps its own file.

signal unlocked(id: String)

const PATH := "user://achievements.cfg"
const TEST_PATH := "user://achievements_test.cfg"
## The secret's id.
const SECRET := "moby"
## Fewer guests than this and a rating says little.
const RATING_GUESTS := 50

const LIST: Array[Dictionary] = [
	{"id": "hq", "title": "Breaking Ground", "text": "Build the Park Headquarters."},
	{"id": "exhibit", "title": "First Exhibit", "text": "Have a living dinosaur in a fenced exhibit."},
	{"id": "open", "title": "Open for Business", "text": "Open the park to guests."},
	{"id": "species"},   # replaced by one per species
	{"id": "all_species", "title": "The Full Roster", "text": "Have every species alive in the park at the same time."},
	{"id": "guests100", "title": "A Good Crowd", "text": "Have 100 guests in the park at once.", "guests": 100},
	{"id": "guests300", "title": "Standing Room Only", "text": "Have 300 guests in the park at once.", "guests": 300},
	{"id": "guests600", "title": "The Whole Mainland", "text": "Have 600 guests in the park at once.", "guests": 600},
	{"id": "profit10", "title": "In the Black", "text": "Make an operating profit of $10,000 in one day.", "profit": 10000},
	{"id": "profit50", "title": "Money Machine", "text": "Make an operating profit of $50,000 in one day.", "profit": 50000},
	{"id": "profit200", "title": "The Investors Are Smiling", "text": "Make an operating profit of $200,000 in one day.", "profit": 200000},
	{"id": "rating4", "title": "Four Stars", "text": "Reach a park rating of 4.0 with at least 50 guests in the park.", "rating": 4.0},
	{"id": "rating45", "title": "World Class", "text": "Reach a park rating of 4.5 with at least 50 guests in the park.", "rating": 4.5},
	{"id": "day30", "title": "A Month on the Island", "text": "Keep a park running to day 30.", "day": 30},
	{"id": "day100", "title": "Here to Stay", "text": "Keep a park running to day 100.", "day": 100},
	{"id": "goals", "title": "Everything on the List", "text": "Complete every objective in the Goals window."},
	{"id": "exercise", "title": "Passed with Honors", "text": "Win an exercise."},
	{"id": "pilot", "title": "Taking the Controls", "text": "Fly the helicopter yourself."},
	{"id": SECRET, "title": "The White Whale", "text": "Bring Moby down with the helicopter's gun.", "secret": true},
]

## Every achievement, in the order shown.
var roster: Array[Dictionary] = []
## id -> the date it was earned.
var earned := {}
## Set by --achievetest: earn and save whatever the run is, in TEST_PATH.
var testing := false
var _t := 0.0
var _live := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in LIST:
		if a["id"] != "species":
			roster.append(a)
			continue
		for key: String in Game.SPECIES:
			var name := String(Game.SPECIES[key]["name"])
			roster.append({"id": "species_" + key, "title": name, "text": "Hatch %s %s." % ["an" if name[0] in "AEIOU" else "a", name], "species": key})
	_live = _find_live()
	if _live:
		_load(PATH)


func _find_live() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	for arg in OS.get_cmdline_user_args():
		var flag := arg.split("=")[0]
		if flag.ends_with("test") or flag in ["--demo", "--screenshot", "--frames", "--bench", "--benchmark", "--loadtime"]:
			return false
	return true


## Whether achievements are being earned and kept in this run.
func live() -> bool:
	return (_live or testing) and not Game.reserve


## For --achievetest: its own file, empty unless `keep`.
func start_test(keep := false) -> void:
	testing = true
	earned.clear()
	if keep:
		_load(TEST_PATH)
	elif FileAccess.file_exists(TEST_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))


## For pictures (--achievements[=N]): the first N shown as earned, nothing
## written, and the card for the last of them.
func preview(n: int) -> void:
	for i in mini(n, roster.size()):
		earned[roster[i]["id"]] = Time.get_date_string_from_system()
	if n > 0:
		unlocked.emit(String(roster[mini(n, roster.size()) - 1]["id"]))


func _load(path: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for id: String in cfg.get_section_keys("earned") if cfg.has_section("earned") else PackedStringArray():
		if find(id).size() > 0:
			earned[id] = String(cfg.get_value("earned", id, ""))


func _save() -> void:
	var cfg := ConfigFile.new()
	for id: String in earned:
		cfg.set_value("earned", id, earned[id])
	cfg.save(TEST_PATH if testing else PATH)


func find(id: String) -> Dictionary:
	for a in roster:
		if a["id"] == id:
			return a
	return {}


func has(id: String) -> bool:
	return earned.has(id)


func count() -> int:
	return earned.size()


## What the player may read about one: a secret keeps its name and how it is
## earned to itself until it has been.
func title_of(a: Dictionary) -> String:
	return "???" if a.get("secret", false) and not has(a["id"]) else String(a["title"])


func text_of(a: Dictionary) -> String:
	if a.get("secret", false) and not has(a["id"]):
		return "A secret. Find out how to earn it."
	return String(a["text"])


## Earns one. Returns true the first time.
func unlock(id: String) -> bool:
	if not live() or earned.has(id) or find(id).is_empty():
		return false
	earned[id] = Time.get_date_string_from_system()
	_save()
	unlocked.emit(id)
	return true


func _process(delta: float) -> void:
	_t += delta
	if _t < 1.0:
		return
	_t = 0.0
	if live() and earned.size() < roster.size() and Game.map != null and is_instance_valid(Game.map) and Game.is_processing():
		_survey()


## Looks at the park for everything that can be read off it.
func _survey() -> void:
	var exercise := Game.exercise != null
	if exercise:
		# An exercise is a ready-made park: only winning it counts.
		if Game.exercise.status == "won":
			unlock("exercise")
		return
	var alive := {}
	var hatched := {}
	var shown := false
	for d in Game.dinosaurs:
		if d.dead:
			continue
		alive[d.species] = true
		if d.hatched:
			hatched[d.species] = true
		if not shown and Game.map.is_exhibit(d.exhibit_region()):
			shown = true
	var open := Game.map.in_bounds(Game.map.entrance_cell)
	var guests := Game.visitors.size()
	for a in roster:
		var id: String = a["id"]
		if earned.has(id):
			continue
		var got := false
		if a.has("species"):
			got = hatched.has(a["species"])
		elif a.has("guests"):
			got = guests >= int(a["guests"])
		elif a.has("profit"):
			got = Game.day > 1 and Game.last_profit >= int(a["profit"])
		elif a.has("rating"):
			got = Game.has_rating() and guests >= RATING_GUESTS and Game.rating >= float(a["rating"])
		elif a.has("day"):
			got = open and Game.day >= int(a["day"])
		else:
			match id:
				"hq":
					got = Game.count_buildings_of_type("park_hq") > 0
				"exhibit":
					got = shown
				"open":
					got = open
				"all_species":
					got = alive.size() >= Game.SPECIES.size()
				"goals":
					got = Game.events != null and Game.events.completed.size() >= Game.OBJECTIVES.size()
				"pilot":
					got = Game.player != null and is_instance_valid(Game.player) and Game.player.heli != null
		if got:
			unlock(id)


## Fills a window with the roster: `col` gets a line of how many are earned
## and a row per achievement (a medal, its title, how it is earned and when
## it was).
func fill(col: VBoxContainer, width := 520.0) -> void:
	var head := Label.new()
	head.text = "%d of %d earned. Achievements are yours, whatever park you play." % [count(), roster.size()]
	head.modulate = Color(0.75, 0.78, 0.75)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.custom_minimum_size = Vector2(width, 0)
	col.add_child(head)
	for a in roster:
		var done := has(a["id"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		col.add_child(row)
		row.add_child(medal(done, a.get("secret", false)))
		var text := VBoxContainer.new()
		text.add_theme_constant_override("separation", 0)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(text)
		var title := Label.new()
		title.text = title_of(a) + ("   " + String(earned[a["id"]]) if done else "")
		title.modulate = Hud.ACCENT if done else Color(0.8, 0.82, 0.8)
		text.add_child(title)
		var how := Label.new()
		how.text = text_of(a)
		how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		how.custom_minimum_size = Vector2(width - 40.0, 0)
		how.add_theme_font_size_override("font_size", 13)
		how.modulate = Color(0.92, 0.92, 0.92) if done else Color(0.6, 0.63, 0.6)
		text.add_child(how)


func medal(done: bool, secret: bool) -> Control:
	var m := Medal.new()
	m.done = done
	m.secret = secret
	return m


## The mark at the head of a row: a gold medal once earned, an empty ring
## until then, with a question mark on the secret.
class Medal extends Control:
	var done := false
	var secret := false

	func _init() -> void:
		custom_minimum_size = Vector2(26, 26)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		if done:
			draw_circle(c, 11.0, Color(0.55, 0.4, 0.12))
			draw_circle(c, 9.0, Hud.ACCENT)
			draw_circle(c, 5.0, Color(1.0, 0.9, 0.6))
		else:
			draw_arc(c, 10.0, 0.0, TAU, 28, Color(0.5, 0.53, 0.5, 0.8), 1.5, true)
		if secret and not done:
			var font := get_theme_default_font()
			draw_string(font, c + Vector2(-13, 6), "?", HORIZONTAL_ALIGNMENT_CENTER, 26, 16, Color(0.7, 0.73, 0.7))
