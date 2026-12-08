class_name SaveSystem
extends RefCounted
## Saves the park as JSON under user://saves/, and loads one by handing the
## data to Game.pending_load and reloading the scene (main.gd rebuilds the
## world from it).

const DIR := "user://saves"
## 2: the Resort Hotel grew to 8 x 6; version 1 resorts load as "resort_small".
## 3: the day went from 240 to 480 game-seconds (Game.DAY_LENGTH).
## 6: roads are two lanes; older parks' single-width roads are widened on loading.
## 7: road bridges are as wide as the road and tour track is two cells; older ones are widened on loading.
const VERSION := 7
const SLOTS: Array[String] = ["slot1", "slot2", "slot3", "quick"]


static func path(slot: String) -> String:
	return "%s/%s.json" % [DIR, slot]


static func collect() -> Dictionary:
	var buildings: Array = []
	for b in Game.buildings:
		buildings.append(b.to_dict())
	var dinos: Array = []
	for d in Game.dinosaurs:
		dinos.append(d.to_dict())
	return {
		"version": VERSION,
		"summary": "Day %d, $%d, %d dinosaurs" % [Game.day, Game.money, Game.alive_dinosaurs()],
		"cells": Game.terrain.n,
		"terrain": Marshalls.raw_to_base64(Game.terrain.heights.to_byte_array()),
		"map": Game.map.to_dict(),
		"game": Game.to_dict(),
		"buildings": buildings,
		"dinosaurs": dinos,
		"research": Game.research.to_dict(),
		"events": Game.events.to_dict(),
		"staff": Game.staff.to_dict(),
		"manager": Game.manager.to_dict(),
		"paleo": Game.paleo.to_dict(),
		"exercise": Game.exercise.to_dict() if Game.exercise != null else {},
	}


static func save(slot: String) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(path(slot), FileAccess.WRITE)
	if f == null:
		Game.post("Could not write the save file.", "alert")
		return false
	f.store_string(JSON.stringify(collect()))
	f.close()
	Game.post("Park saved.", "good")
	return true


static func read(slot: String) -> Dictionary:
	if not FileAccess.file_exists(path(slot)):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path(slot)))
	if not data is Dictionary:
		return {}
	var d: Dictionary = data
	var version := int(d.get("version", 0))
	if version == 1:
		_migrate_v1(d)
		version = 2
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
	elif version != VERSION:
		return {}
	return d


## Version 1 saves: their 4 x 3 resorts (and the price set for them) become
## the "resort_small" type, which still loads and works but is no longer built.
static func _migrate_v1(d: Dictionary) -> void:
	for b: Dictionary in d.get("buildings", []):
		if String(b.get("type", "")) == "resort":
			b["type"] = "resort_small"
	var game: Dictionary = d.get("game", {})
	var prices: Dictionary = game.get("prices", {})
	if prices.has("resort"):
		prices["resort_small"] = prices["resort"]
		prices.erase("resort")
	d["version"] = VERSION


## Version 2 saves were made with a day half as long (they have no
## "day_length"). Day numbers, money, prices and everything timed in
## game-seconds stay as they were; the grass and garden clocks, kept as moments
## in days, are moved by Grounds.from_dict (Game.loaded_day_length), and advice
## the manager was keeping quiet about comes back sooner by the same measure.
static func _migrate_v2(d: Dictionary) -> void:
	var now := float(d.get("game", {}).get("day", 1)) + float(d.get("game", {}).get("day_time", 0.0))
	var manager: Dictionary = d.get("manager", {})
	for key: String in ["dismissed", "posted"]:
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
## there is room (BuildTool.grow_entrances, after the buildings are placed).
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


## One-line description of a slot, or "" if it is empty.
static func info(slot: String) -> String:
	return String(read(slot).get("summary", ""))


static func slot_name(slot: String) -> String:
	return "Quick save" if slot == "quick" else "Slot %s" % slot.substr(4)


## The save written last: {"slot", "data"} (the main menu's Continue), or {}.
static func latest() -> Dictionary:
	var order: Array[String] = []
	for slot in SLOTS:
		if FileAccess.file_exists(path(slot)):
			order.append(slot)
	order.sort_custom(func(a: String, b: String) -> bool:
		return FileAccess.get_modified_time(path(a)) > FileAccess.get_modified_time(path(b)))
	for slot in order:
		var data := read(slot)
		if not data.is_empty():
			return {"slot": slot, "data": data}
	return {}


static func load_slot(slot: String, tree: SceneTree) -> bool:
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
