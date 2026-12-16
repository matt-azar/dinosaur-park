class_name SaveSystem
extends RefCounted
## Saves the park as JSON under user://saves/, and loads one by handing the
## data to Game.pending_load and reloading the scene (main.gd rebuilds the
## world from it).

const DIR := "user://saves"
## 2: the Resort Hotel grew to 8 x 6 (version 1 saves no longer load).
## 3: the day went from 240 to 480 game-seconds (Game.DAY_LENGTH).
## 6: roads are two lanes; older parks' single-width roads are widened on loading.
## 7: road bridges are as wide as the road and tour track is two cells; older ones are widened on loading.
## 10: a road is four cells wide, two cells a lane. A version 9 park's three-cell
## roads gain one cell on the west or north side where the ground is clear.
const VERSION := 10
## Saves the automated tests write (and the copy of a park kept for testing):
## real files, but not offered in the menu.
const HIDDEN: Array[String] = ["test", "mtest", "extest", "migrated", "entrancetest", "slottest", "autotest", "oldpark"]
## The quick save (F5 / F9): one file, always overwritten.
const QUICK := "quick"
## The save this park was loaded from or last saved to ("" = never saved):
## the menu's one-click Save overwrites it. Set by main when a park is built.
static var current := ""
## The autosave: the park is saved by itself at the end of each game day into
## this one file, each over the last (Settings.autosave; `auto_wanted`). It is
## a slot of its own that no save made by hand can take or overwrite. It is
## listed and loaded like any save but is never this park's own save
## (`current`): it carries that as `park_slot`, as a quick save does.
## (A var only so the test can use a file of its own.)
const AUTO := "autosave"
static var auto_slot := AUTO
## The three rotating autosaves of the first version: still autosaves if a
## player has them, and cleared away by the next autosave.
const OLD_AUTO: Array[String] = ["auto1", "auto2", "auto3"]
static var _heads := {}   # slot -> [modified time, head]
## Which park this is, made once when a park is begun and kept in its saves
## (and their heads, as "park"). A save of one park is never taken for
## another's own save: a quick save of park A whose named save was deleted
## and then reused by park B must not make Save write A over B.
static var park_id := ""
## What the park read last is made of: {"buildings": {type: true}, "species":
## {species: true}, "reserve": bool}. The loading screen reads the models
## these need on worker threads while the park is rebuilt (Loading._wanted).
## Only a hint: a park loads the same with it empty or wrong.
static var wanted := {}


## A new park's id (its own RNG: never the global one).
static func new_park_id() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "%08x%08x" % [rng.randi(), rng.randi()]


## Whether `slot` holds this park (or a save from before parks had ids).
static func same_park(slot: String) -> bool:
	var h := head(slot)
	return not h.is_empty() and (String(h.get("park", "")) == "" or String(h["park"]) == park_id)


static func path(slot: String) -> String:
	return "%s/%s.json" % [DIR, slot]


static func collect() -> Dictionary:
	# A save holds a whole tick (on the main thread, before anything is read):
	Sim.settle()      # what the last tick queued for the frames after it (guests' thoughts)
	Eased.restore()   # nodes drawn between ticks go back to where the simulation has them
	var buildings: Array = []
	for b in Game.buildings:
		buildings.append(b.to_dict())
	var dinos: Array = []
	for d in Game.dinosaurs:
		dinos.append(d.to_dict())
	return {
		"version": VERSION,
		"park_id": park_id,
		"summary": ("Nature reserve, day %d, %d dinosaurs" % [Game.day, Game.alive_dinosaurs()]) if Game.reserve else "Day %d, $%s, %d dinosaurs" % [Game.day, Hud.thousands(Game.money), Game.alive_dinosaurs()],
		"cells": Game.terrain.n,
		"terrain": Marshalls.raw_to_base64(Game.terrain.heights.to_byte_array()),
		"map": Game.map.to_dict(),
		"game": Game.to_dict(),
		"buildings": buildings,
		"dinosaurs": dinos,
		"research": Game.research.to_dict(),
		"events": Game.events.to_dict(),
		"staff": Game.staff.to_dict(),
		"security": Game.security.to_dict() if Game.security != null else {},
		"marketing": Game.marketing.to_dict() if Game.marketing != null else {},
		"livestock": Game.livestock.to_dict() if Game.livestock != null else {},
		"fishery": Game.fishery.to_dict() if Game.fishery != null else {},
		"wildlife": Game.wildlife.to_dict() if Game.wildlife != null else {},
		"plot": Game.plot.to_dict() if Game.plot != null else {},
		"manager": Game.manager.to_dict(),
		"paleo": Game.paleo.to_dict(),
		"exercise": Game.exercise.to_dict() if Game.exercise != null else {},
	}


## Any number of saves may exist: a save is a file, `slot` its name without
## ".json". `name` is what the player called it; left empty, a save that is
## overwritten keeps its name. The file's first line is a short head (name,
## summary, when) so the menu can list many saves without parsing each park.
##
## `later` (the autosave, which comes by itself in the middle of play): the
## park is gathered here, but turned into text and written by a worker thread,
## which is two thirds of the time a save holds the game still (showcase park:
## gathering 24 ms, text 38, file 11). The save then counts as made at once
## (true), and whatever asks about that file next waits for it (`settle`).
static func save(slot: String, name := "", later := false) -> bool:
	if not Game.has(&"saving"):
		Game.post("A mission cannot be saved.", "warn")
		return false
	settle()   # one save at a time, in the order asked
	DirAccess.make_dir_recursive_absolute(DIR)
	if name.strip_edges() == "":
		name = name_of(slot)
	var data := collect()
	data["name"] = name
	data["saved_at"] = int(Time.get_unix_time_from_system())
	var own := slot != QUICK and not HIDDEN.has(slot) and not is_auto(slot)
	data["park_slot"] = slot if own else current   # a quick save or autosave remembers whose park it is
	var top := {"name": name, "summary": data["summary"], "saved_at": data["saved_at"], "version": VERSION, "park": park_id, "cells": data["cells"]}
	if later:
		# A copy all its own: nothing in it is still the game's to change.
		_writing = {"slot": slot, "name": name, "own": own, "ok": false}
		_write_task = WorkerThreadPool.add_task(_write_later.bind(slot, top, data.duplicate(true)), true, "Saving the park")
		return true
	return _wrote(slot, name, own, _write(slot, _text(top, data)))


## A save file's text: the head on a line of its own, then the park.
static func _text(top: Dictionary, data: Dictionary) -> String:
	return "{\"head\":%s,\n%s" % [JSON.stringify(top), JSON.stringify(data).substr(1)]


## After the file is written (or not): the messages, and whose save it is.
static func _wrote(slot: String, name: String, own: bool, ok: bool) -> bool:
	if not ok:
		Game.post("Could not write the save file.", "alert")
		return false
	if own:
		current = slot   # only once it is written
	_heads.erase(slot)
	if is_auto(slot):
		Game.post("Autosaved.", "info", true)
	else:
		Game.post("Park saved." if slot == QUICK or HIDDEN.has(slot) else "Park saved as \"%s\"." % name, "good")
	return true


## The save a worker thread is writing: {"slot", "name", "own", "ok"}, and its task.
static var _writing := {}
static var _write_task := -1


## On a worker thread: the text and the file of a save made `later`.
static func _write_later(slot: String, top: Dictionary, data: Dictionary) -> void:
	_writing["ok"] = _write(slot, _text(top, data))
	settle.call_deferred()   # the main thread finishes it at its next turn


## Finishes the save a worker thread is writing, waiting for it if need be
## (main thread). With a `slot`, only if that is the file being written.
## Everything that reads, lists or changes save files calls this first, so a
## save made `later` is as good as written from the moment `save` returns.
## The loading screen calls it when the game closes.
static func settle(slot := "") -> void:
	if _write_task < 0 or (slot != "" and slot != String(_writing.get("slot", ""))):
		return
	WorkerThreadPool.wait_for_task_completion(_write_task)
	_write_task = -1
	var w := _writing
	_writing = {}
	_wrote(String(w["slot"]), String(w["name"]), bool(w["own"]), bool(w["ok"]))


## Writes a save beside the old one and then puts it in its place, so a crash
## or a full disk part-way never costs the save that was there (the autosave
## above all: there is only one). The ".tmp" file is not listed as a save.
static func _write(slot: String, text: String) -> bool:
	var tmp := path(slot) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	var ok := f.get_error() == OK
	f.close()
	if ok and DirAccess.rename_absolute(tmp, path(slot)) != OK:
		# Where a rename will not replace a file: move the old one aside first,
		# and put it back if the new one still cannot take its place.
		var bak := path(slot) + ".bak"
		var had := FileAccess.file_exists(path(slot))
		DirAccess.remove_absolute(bak)
		if had and DirAccess.rename_absolute(path(slot), bak) != OK:
			ok = false
		elif DirAccess.rename_absolute(tmp, path(slot)) == OK:
			DirAccess.remove_absolute(bak)
		else:
			ok = false
			if had:
				DirAccess.rename_absolute(bak, path(slot))
	if not ok:
		DirAccess.remove_absolute(tmp)
	return ok


static func is_auto(slot: String) -> bool:
	return slot == AUTO or slot == auto_slot or OLD_AUTO.has(slot)


## Whether this run saves by itself: the setting, and never in a headless run,
## a test or a screenshot (their parks are not the player's).
static func auto_wanted() -> bool:
	if not Settings.autosave or DisplayServer.get_name() == "headless" or Game.map == null or not Game.has(&"saving"):
		return false
	for arg in OS.get_cmdline_user_args():
		var flag := arg.split("=")[0]
		if flag.ends_with("test") or flag in ["--screenshot", "--frames", "--bench", "--benchmark", "--loadtime"]:
			return false
	return true


## Saves the park over the last autosave. The name says whose park it is, so
## the list reads "Autosave: My park".
static func autosave() -> bool:
	var own := name_of(current) if current != "" and exists(current) else "unsaved park"
	if not save(auto_slot, "Autosave: %s" % own, true):
		return false
	if auto_slot == AUTO:   # not the test's own autosave: it leaves the player's files alone
		for s in OLD_AUTO:
			delete(s)
	return true


## Saves under a new name in a file of its own; returns its slot ("" if it failed).
static func save_new(name: String) -> String:
	name = free_name(name)
	var slot := new_slot(name)
	return slot if save(slot, name) else ""


## The one-click save: over this park's own save, or a new one the first time.
static func save_current() -> bool:
	if current != "" and exists(current) and same_park(current):
		return save(current)
	return save_new("") != ""


## The file an exported save is offered as: "<slot>.dinopark.json".
static func export_name(slot: String) -> String:
	return "%s.dinopark.json" % slot


## A save's whole file as text, to hand to the player as a file of his own
## (Menu: Export). It is the file as it lies in user://saves, so a save taken
## out of the browser build loads on the desktop and the other way round.
static func export_text(slot: String) -> String:
	return FileAccess.get_file_as_string(path(slot)) if exists(slot) else ""


## Why `text` cannot be taken in as a save ("" if it can).
static func import_problem(text: String) -> String:
	var json := JSON.new()   # (parse_string logs an error for a file that is not JSON)
	var data: Variant = json.data if json.parse(text) == OK else null
	if not data is Dictionary or not (data as Dictionary).has("summary"):
		return "That file is not a saved park."
	var version := int((data as Dictionary).get("version", 0))
	if version > VERSION:
		return "That save was made by a newer version of the game."
	if version < 2:
		return "That save is too old for this version of the game."
	var too_big := size_refusal(int((data as Dictionary).get("cells", 0)))
	if too_big != "":
		return too_big
	if _parse(text, "import").is_empty():
		return "That save is damaged or incomplete."
	return ""


## Takes a save file's text in as a new save of its own (Menu: Import): never
## over a save that is here, under its own name or that name with a number.
## Returns the new slot, or "" (see import_problem). `fallback` names a save
## from before saves had names (the file's name will do).
static func import_text(text: String, fallback := "") -> String:
	if import_problem(text) != "":
		return ""
	DirAccess.make_dir_recursive_absolute(DIR)
	var data: Dictionary = JSON.parse_string(text)
	var top := {}
	var cut := text.find("\n")
	if text.begins_with("{\"head\":") and cut > 0 and text.substr(0, cut).strip_edges().ends_with(","):
		var parsed: Variant = JSON.parse_string(text.substr(0, cut).strip_edges().trim_suffix(",") + "}")
		if parsed is Dictionary and (parsed as Dictionary).get("head") is Dictionary:
			top = parsed["head"]
	var name := String(top.get("name", data.get("name", fallback))).trim_prefix("Autosave: ")
	name = free_name(name if name.strip_edges() != "" else fallback)
	var slot := new_slot(name)
	var out := text
	if top.is_empty():
		# No head: give it one, so it is listed under its name.
		top = {"summary": data["summary"], "saved_at": int(data.get("saved_at", Time.get_unix_time_from_system())), "version": int(data.get("version", 0))}
		top["name"] = name
		top["cells"] = int(data.get("cells", 0))
		out = "{\"head\":%s,\n%s" % [JSON.stringify(top), JSON.stringify(data).substr(1)]
	else:
		top["name"] = name
		top["cells"] = int(data.get("cells", 0))   # the park's own, also where an older head had none
		for key: String in ["saved_at", "version"]:
			if top.has(key):
				top[key] = int(top[key])
		out = "{\"head\":%s,\n%s" % [JSON.stringify(top), text.substr(cut + 1)]
	if not _write(slot, out):
		return ""
	_heads.erase(slot)
	return slot


static func exists(slot: String) -> bool:
	settle(slot)
	return FileAccess.file_exists(path(slot))


static func delete(slot: String) -> void:
	if exists(slot):
		DirAccess.remove_absolute(path(slot))
	_heads.erase(slot)
	if current == slot:
		current = ""


## `name` if no listed save has it, else with the first free number after it
## ("" gives "My park").
static func free_name(name: String) -> String:
	name = name.strip_edges().left(40)
	if name == "":
		name = "My park"
	var taken := {}
	for h: Dictionary in list():
		if not is_auto(String(h["slot"])):
			taken[String(h["name"]).to_lower()] = true
	var out := name
	var k := 2
	while taken.has(out.to_lower()):
		out = "%s %d" % [name, k]
		k += 1
	return out


## A file name for a new save called `name`, not in use.
static func new_slot(name: String) -> String:
	var base := ""
	for ch in name.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			base += ch
		elif not base.ends_with("-"):
			base += "-"
	base = base.trim_prefix("-").trim_suffix("-").left(32)
	if base == "":
		base = "save"
	var slot := base
	var k := 2
	while exists(slot) or slot == QUICK or HIDDEN.has(slot) or is_auto(slot):
		slot = "%s-%d" % [base, k]
		k += 1
	return slot


## What the menu shows of a save without loading it: {"slot", "name",
## "summary", "saved_at" (unix time), "version", "park", "cells" (the
## island's size, 0 if unknown), "ok" (this game can load it), "why" (if not,
## the reason, for the lists)}, or {} if there is no such file or it is not a
## save.
static func head(slot: String) -> Dictionary:
	if not exists(slot):
		return {}
	var stamp := FileAccess.get_modified_time(path(slot))
	if _heads.has(slot) and _heads[slot][0] == stamp:
		return _heads[slot][1]
	var top := {}
	var f := FileAccess.open(path(slot), FileAccess.READ)
	if f != null:
		var line := f.get_line()
		if line.begins_with("{\"head\":") and line.ends_with(","):
			var parsed: Variant = JSON.parse_string(line.trim_suffix(",") + "}")
			if parsed is Dictionary and (parsed as Dictionary).get("head") is Dictionary:
				top = parsed["head"]
				if not top.has("cells"):
					top["cells"] = _cells_after(f)   # a head from before 2026-12-13
		f.close()
	if top.is_empty():
		# A save from before heads: read it all, once.
		var whole: Variant = JSON.parse_string(FileAccess.get_file_as_string(path(slot)))
		if not whole is Dictionary or not (whole as Dictionary).has("summary"):
			_heads[slot] = [stamp, {}]
			return {}
		top = {"summary": whole["summary"], "version": whole.get("version", 0), "cells": whole.get("cells", 0)}
	var version := int(top.get("version", 0))
	var cells := int(top.get("cells", 0))
	var why := ""
	if version < 2:
		why = "Too old for this version of the game"
	elif version > VERSION:
		why = "Made by a newer version of the game"
	elif not Edition.cells_ok(cells):
		why = "%s island. Play it in the desktop version." % Edition.size_word(cells)
	var out := {
		"slot": slot,
		"name": String(top.get("name", old_name(slot))),
		"summary": String(top.get("summary", "")),
		"saved_at": int(top.get("saved_at", stamp)),
		"version": version,
		"park": String(top.get("park", "")),
		"cells": cells,
		"ok": why == "",
		"why": why,
	}
	_heads[slot] = [stamp, out]
	return out


## How far into a save `_cells_after` looks for the island's size.
const CELLS_SCAN := 4 << 20


## The island's size in a save whose head does not give it (saves made
## before 2026-12-13), read from `f` just after the head line without
## parsing the park, or 0. The park's keys are written in alphabetical order,
## so "cells" comes right after the buildings (39 KB into the showcase park's
## 2.6 MB) and always before the terrain, which is most of the file.
static func _cells_after(f: FileAccess) -> int:
	var found := RegEx.create_from_string("\"cells\"\\s*:\\s*(\\d+)\\D")
	var seen := ""
	while not f.eof_reached() and f.get_position() < CELLS_SCAN:
		# Bytes as Latin-1 (silent on the UTF-8 of a name): only digits and quotes are wanted.
		seen = seen.right(32) + f.get_buffer(65536).get_string_from_ascii()
		var m := found.search(seen)
		if m != null:
			return int(m.get_string(1))
		if seen.contains("\"terrain\""):
			break
	return 0


## Why this version cannot take a park of `cells` a side, for the player
## ("" if it can). Only the browser version refuses any (Edition, Matt,
## 2026-12-13): "That park is on a Large island. Large and Huge islands are
## in the desktop version only."
static func size_refusal(cells: int) -> String:
	if Edition.cells_ok(cells):
		return ""
	var big: Array[String] = []
	for n in Game.MAP_SIZES:
		if not Edition.cells_ok(n):
			big.append(Edition.size_word(n))
	if big.is_empty():
		return "That park is on a %s island. Islands that big are in the desktop version only." % Edition.size_word(cells)
	var sizes := big[0] if big.size() == 1 else "%s and %s" % [", ".join(big.slice(0, -1)), big[-1]]
	return "That park is on a %s island. %s islands are in the desktop version only." % [Edition.size_word(cells), sizes]


## Every save the menu offers, the newest first.
static func list() -> Array[Dictionary]:
	settle()
	var out: Array[Dictionary] = []
	var dir := DirAccess.open(DIR)
	if dir == null:
		return out
	for file in dir.get_files():
		if not file.ends_with(".json") or HIDDEN.has(file.get_basename()):
			continue
		var h := head(file.get_basename())
		if not h.is_empty():
			out.append(h)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["saved_at"]) > int(b["saved_at"]) if a["saved_at"] != b["saved_at"] else String(a["slot"]) < String(b["slot"]))
	return out


## When a save was made, in the player's own time: "Today 14:05", "8 Dec 14:05".
static func when(unix: int) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var t := Time.get_datetime_dict_from_unix_time(unix + bias)
	var now := Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_system()) + bias)
	var clock := "%02d:%02d" % [t["hour"], t["minute"]]
	if t["year"] == now["year"] and t["month"] == now["month"] and t["day"] == now["day"]:
		return "Today %s" % clock
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var date := "%d %s" % [t["day"], months[int(t["month"]) - 1]]
	return "%s %s" % [date, clock] if t["year"] == now["year"] else "%s %d" % [date, t["year"]]


static func read(slot: String) -> Dictionary:
	if not exists(slot):
		return {}
	return _parse(FileAccess.get_file_as_string(path(slot)), slot)


## The park that comes with the game, for players to carry on from: a save
## file in the game's own files, offered on the title. It is only ever read:
## the park it starts belongs to no save (`current` is ""), so the player's
## first Save makes one of his own. Since 2026-12-13 it is a Medium park built
## by scripts/showcase_builder.gd (Matt: "make it the game's showcase park"),
## the same file on the desktop and in the browser.
const SHOWCASE := "res://assets/parks/showcase.json"


## The showcase file this version offers (one for both since 2026-12-13).
static func showcase_file() -> String:
	return SHOWCASE


## The showcase park's summary ("Day 97, ..."), or "" if the game has none or
## this version cannot load it.
static func showcase_summary() -> String:
	if not FileAccess.file_exists(showcase_file()):
		return ""
	var f := FileAccess.open(showcase_file(), FileAccess.READ)
	if f == null:
		return ""
	var line := f.get_line()
	f.close()
	var parsed: Variant = JSON.parse_string(line.trim_suffix(",") + "}") if line.begins_with("{\"head\":") else null
	if not parsed is Dictionary or not (parsed as Dictionary).get("head") is Dictionary:
		return ""
	var top: Dictionary = parsed["head"]
	var version := int(top.get("version", 0))
	return String(top.get("summary", "")) if version >= 2 and version <= VERSION else ""


static func read_showcase() -> Dictionary:
	if not FileAccess.file_exists(showcase_file()):
		return {}
	return _parse(FileAccess.get_file_as_string(showcase_file()), "")


static func _parse(text: String, slot: String) -> Dictionary:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return {}
	var d: Dictionary = data
	d.erase("head")
	d["slot"] = slot   # not saved: tells main which save this park is (current)
	if slot == "":
		d.erase("park_slot")
		d.erase("park_id")   # the showcase: every park begun from it is a park of its own
	var version := int(d.get("version", 0))
	if version == 2:
		_migrate_v2(d)
		version = 3
	if version == 3:
		_migrate_v3(d)
		version = 4
	if version == 4:
		_migrate_v4(d)
		version = 5
	if version == 5:
		_migrate_v5(d)
		version = 6
	if version == 6:
		_migrate_v6(d)
		version = 7
	if version == 7:
		_migrate_v7(d)
		version = 8
	if version == 8:
		_migrate_v8(d)
		version = 9
	if version == 9:
		_migrate_v9(d)
	elif version != VERSION:
		return {}
	if problem(d) != "":
		return {}   # never let a broken file take the place of the park being played
	if not Edition.cells_ok(int(d["cells"])):
		return {}   # the browser version and a Large or Huge park (size_refusal says why)
	wanted = _made_of(d)
	return d


## The kinds of building and animal in a park read from a file (see `wanted`).
static func _made_of(d: Dictionary) -> Dictionary:
	var types := {}
	for b: Dictionary in d["buildings"]:
		types[String(b["type"])] = true
	var species := {}
	for x: Dictionary in d["dinosaurs"]:
		species[String(x["species"])] = true
	var game: Dictionary = d["game"]
	return {"buildings": types, "species": species, "reserve": bool(game.get("reserve", false))}


## What is missing or malformed in a park read from a file ("" if it can be
## built): checked before anything replaces the park on screen.
static func problem(d: Dictionary) -> String:
	var cells := int(d.get("cells", 0))
	if cells < 16 or cells > 1024:
		return "no island size"
	if not d.get("terrain") is String:
		return "no terrain"
	var bytes := Marshalls.base64_to_raw(String(d["terrain"])).size()
	if bytes != (cells + 1) * (cells + 1) * 4:
		return "terrain of the wrong size"
	for key: String in ["map", "game", "research", "events", "staff"]:
		if not d.get(key) is Dictionary:
			return "no %s" % key
	for key: String in ["buildings", "dinosaurs"]:
		if not d.get(key) is Array:
			return "no %s" % key
	for b: Variant in d["buildings"]:
		if not b is Dictionary or not Game.BUILDINGS.has(String((b as Dictionary).get("type", ""))) \
				or not (b as Dictionary).has("x") or not (b as Dictionary).has("z"):
			return "a building of no known kind"
	for x: Variant in d["dinosaurs"]:
		if not x is Dictionary or not Game.SPECIES.has(String((x as Dictionary).get("species", ""))) \
				or not (x as Dictionary).has("x") or not (x as Dictionary).has("z") or not (x as Dictionary).has("number"):
			return "a dinosaur of no known species"
	return ""


## Version 2 saves were made with a day half as long (they have no
## "day_length"). Day numbers, money, prices and everything timed in
## game-seconds stay as they were; the grass and garden clocks, kept as moments
## in days, are moved by Grounds.from_dict (Game.loaded_day_length), and advice
## the manager was keeping quiet about comes back sooner by the same measure.
static func _migrate_v2(d: Dictionary) -> void:
	var now := float(d.get("game", {}).get("day", 1)) + float(d.get("game", {}).get("day_time", 0.0))
	var manager: Dictionary = d.get("manager", {})
	for key: String in ["dismissed", "posted", "settled"]:
		var times: Variant = manager.get(key, {})
		if times is Dictionary:
			for id: String in times:
				times[id] = now - (now - float(times[id])) * 0.5
	d["version"] = VERSION


## Version 3 saves were made when a guest was worth half as much: fair
## prices (the ticket, every shop, ride and room) and guests' spending money
## have doubled, and half as many guests come. The park's own prices are
## doubled with them, so each stays as far from fair as the player set it.
static func _migrate_v3(d: Dictionary) -> void:
	var game: Dictionary = d.get("game", {})
	if game.has("entrance_fee"):
		game["entrance_fee"] = int(game["entrance_fee"]) * 2
	var prices: Dictionary = game.get("prices", {})
	for k: String in prices:
		prices[k] = int(prices[k]) * 2
	for b: Dictionary in d.get("buildings", []):
		if b.has("price"):
			b["price"] = int(b["price"]) * 2
	d["version"] = VERSION


## Version 4 saves have the old 3 x 2 gatehouse as their entrance: it loads
## as "entrance_small" and becomes a Welcome Center grown backward where
## there is room (BuildTool.grow_buildings, after the buildings are placed).
static func _migrate_v4(d: Dictionary) -> void:
	for b: Dictionary in d.get("buildings", []):
		if String(b.get("type", "")) == "entrance":
			b["type"] = "entrance_small"
	d["version"] = VERSION


## Version 5 saves were made when every road was one cell wide. Roads are two
## lanes now (two cells wide): main._restore gives the old ones a second lane
## wherever the ground beside them is free (ParkMap.widen_roads), at no charge.
static func _migrate_v5(d: Dictionary) -> void:
	d["widen_roads"] = true
	d["version"] = VERSION


## Version 6 saves' road bridges and tour track are one cell wide. A road
## bridge is as wide as the road now and track is two cells: main._restore
## gives each bridge a strip on both sides where the water and the banks
## allow (ParkMap.widen_bridges) and the track its other half where the
## ground is free (widen_tracks), at no charge.
static func _migrate_v6(d: Dictionary) -> void:
	d["widen_bridges"] = true
	d["version"] = VERSION


## Version 7 saves were made when the fair ticket was $200: it is $300 now
## (and half as many guests come). The park's ticket goes up by the same
## half, so it stays as far from fair as the player set it. No other price
## changed.
static func _migrate_v7(d: Dictionary) -> void:
	var game: Dictionary = d.get("game", {})
	if game.has("entrance_fee"):
		game["entrance_fee"] = int(round(float(game["entrance_fee"]) * 1.5))
	d["version"] = VERSION


## Version 8 saves were made before the Maintenance Workshop and the Ranger
## Station had garages (2026-12-13): theirs load as the old, smaller
## "maintenance_small" and "ranger_station_small" and grow into the new ones
## where there is room (BuildTool.grow_buildings, after the buildings are
## placed). Where there is not, they stay as they were, their vehicles
## parked outside.
static func _migrate_v8(d: Dictionary) -> void:
	var old := {"maintenance": "maintenance_small", "ranger_station": "ranger_station_small"}
	for b: Dictionary in d.get("buildings", []):
		var t := String(b.get("type", ""))
		if old.has(t):
			b["type"] = old[t]
	d["version"] = VERSION


## Version 9 saves were made when a road was three cells wide. A road is four
## now, two whole cells a lane: main._restore adds one cell on the west or
## north side of each straight three-cell run where the ground is clear
## (ParkMap.widen_fourth), and the same for a road bridge
## (widen_fourth_bridges). What is not a clean three cells is left as it was.
static func _migrate_v9(d: Dictionary) -> void:
	d["widen_fourth"] = true
	d["version"] = VERSION


## The name a save is shown by: the one it was given, or for the fixed slots
## of older versions "Slot 1".. and "Quick save".
static func name_of(slot: String) -> String:
	var h := head(slot)
	return String(h["name"]) if not h.is_empty() else old_name(slot)


static func old_name(slot: String) -> String:
	if slot == QUICK:
		return "Quick save"
	if slot.begins_with("slot") and slot.substr(4).is_valid_int():
		return "Slot %s" % slot.substr(4)
	return slot.capitalize()


## The save written last: {"slot", "data"} (the main menu's Continue), or {}.
## The title asks twice, to show the save and again when Continue is pressed:
## the second time finds the park already read, if the file has not changed
## since, so the press goes straight to the loading screen.
static func latest() -> Dictionary:
	for h: Dictionary in list():
		if not h["ok"]:
			continue
		var slot := String(h["slot"])
		var stamp := FileAccess.get_modified_time(path(slot))
		if _latest.size() == 3 and _latest[0] == slot and _latest[1] == stamp:
			var kept: Dictionary = _latest[2]
			_latest = []   # once only: whoever builds the park from it may change it
			wanted = _made_of(kept)
			return {"slot": slot, "data": kept}
		var data := read(slot)
		if not data.is_empty():
			_latest = [slot, stamp, data]
			return {"slot": slot, "data": data}
	return {}


static var _latest := []   # [slot, modified time, data] as `latest` read it last


## Lets go of the park `latest` kept (a park is being built: the loading screen calls this).
static func forget_latest() -> void:
	_latest = []


static func load_slot(slot: String, tree: SceneTree) -> bool:
	# The browser version and a Large or Huge park: said before the park is read.
	var too_big := size_refusal(int(head(slot).get("cells", 0)))
	if too_big != "":
		Game.post(too_big, "warn")
		return false
	var data := read(slot)
	if data.is_empty():
		Game.post("No saved park in that slot.", "warn")
		return false
	Game.pending_load = data
	Loading.reload(tree)
	return true


static func new_park(tree: SceneTree) -> void:
	Game.pending_load = {}
	Loading.reload(tree)
