class_name PathCells
extends RefCounted
## The guest path cells (`map.idx_v`) within a radius of a cell, kept until the
## map's graphs change (`ParkMap.graph_version`, bumped with every path edit)
## or the center moves. For staff and rides that look for guests near them:
## the guests on those cells are `ParkSim.people_at(i)`, the library's index,
## instead of a pass over every guest in the park (8 ms with 5,000 guests;
## A, 2026-12-13).

var cells := PackedInt32Array()
var _version := -1
var _at := Vector2i(-1, -1)
var _radius := -1.0


## The path cells whose center is within `radius` cells of `at`, in row order.
func within(map: ParkMap, at: Vector2i, radius: float) -> PackedInt32Array:
	if _version == map.graph_version and _at == at and _radius == radius:
		return cells
	_version = map.graph_version
	_at = at
	_radius = radius
	cells.clear()
	var r := ceili(radius)
	var lo := (at - Vector2i(r, r)).clamp(Vector2i.ZERO, Vector2i(map.n - 1, map.n - 1))
	var hi := (at + Vector2i(r, r)).clamp(Vector2i.ZERO, Vector2i(map.n - 1, map.n - 1))
	for z in range(lo.y, hi.y + 1):
		var row := z * map.n
		for x in range(lo.x, hi.x + 1):
			if map.path[row + x] == 1 and Vector2(Vector2i(x, z) - at).length() < radius:
				cells.append(row + x)
	return cells
