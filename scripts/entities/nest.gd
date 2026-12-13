class_name Nest
extends RefCounted
## A nest of eggs as something the player selects (Matt, 2026-12-13: "Let the
## player move/sell eggs in exhibits"). The nest itself stays one of
## `Wildlife.nests`, a dictionary that Wildlife saves, draws and hatches; this
## is the inspector's handle on it, made when it is picked, like FencePart.
## Moved with the dinosaurs' airlift (`BuildTool.start_move`), sold with their
## sale (`Research.sell_nest`).

var data: Dictionary


func _init(nest: Dictionary) -> void:
	data = nest


## Still lying (not hatched, eaten or sold).
func exists() -> bool:
	return Game.wildlife != null and Game.wildlife.nest_index(data) >= 0


func species() -> String:
	return String(data["species"])


func eggs() -> int:
	return int(data["eggs"])


func position() -> Vector3:
	var x := float(data["x"])
	var z := float(data["z"])
	return Vector3(x, Game.terrain.height_at(x, z), z)


func cell() -> Vector2i:
	return Game.map.world_to_cell(position())


## "Edmontosaurus nest".
func title() -> String:
	return "%s nest" % String(Game.SPECIES[species()]["name"])


## How big it is drawn (Wildlife._draw_nests), for picking and the ring.
func scale() -> float:
	return clampf(float(Game.SPECIES[species()]["bulk"]), 0.6, 1.8)
