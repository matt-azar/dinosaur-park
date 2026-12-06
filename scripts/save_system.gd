class_name SaveSystem
extends RefCounted
## Saves the park as JSON under user://saves/, and loads one by handing the
## data to Game.pending_load and reloading the scene (main.gd rebuilds the
## world from it).

const DIR := "user://saves"
const VERSION := 1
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
	if data is Dictionary and int((data as Dictionary).get("version", 0)) == VERSION:
		return data
	return {}


## One-line description of a slot, or "" if it is empty.
static func info(slot: String) -> String:
	return String(read(slot).get("summary", ""))


static func load_slot(slot: String, tree: SceneTree) -> bool:
	var data := read(slot)
	if data.is_empty():
		Game.post("No saved park in that slot.", "warn")
		return false
	Game.pending_load = data
	tree.reload_current_scene.call_deferred()
	return true


static func new_park(tree: SceneTree) -> void:
	Game.pending_load = {}
	tree.reload_current_scene.call_deferred()
