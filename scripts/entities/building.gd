class_name Building
extends Node3D
## A placed structure occupying a rectangle of cells. Its node origin sits at
## the footprint's minimum corner, on the (flattened) ground. `rot` turns the
## model in quarter turns (and swaps the footprint of non-square buildings).

var type := ""
var data: Dictionary = {}
var origin := Vector2i.ZERO
var size := Vector2i.ONE
var rot := 0
var customers := 0
## Safari tour stations: guests waiting, and whether a usable track is attached.
var queue: Array[Visitor] = []
var tour_open := false


static func footprint(t: String, r: int) -> Vector2i:
	var s: Vector2i = Game.BUILDINGS[t]["size"]
	return Vector2i(s.y, s.x) if r % 2 == 1 else s


func setup(t: String, o: Vector2i, r := 0) -> void:
	type = t
	data = Game.BUILDINGS[t]
	origin = o
	rot = r % 4
	size = footprint(t, rot)
	position = Vector3(o.x * Game.CELL, Game.terrain.vh(o.x, o.y), o.y * Game.CELL)
	var mi := MeshInstance3D.new()
	mi.mesh = _make_mesh()
	mi.position = Vector3(size.x * Game.CELL * 0.5, 0, size.y * Game.CELL * 0.5)
	mi.rotation.y = rot * PI * 0.5
	add_child(mi)


func to_dict() -> Dictionary:
	return {"type": type, "x": origin.x, "z": origin.y, "rot": rot, "customers": customers}


func display_name() -> String:
	return data["name"]


func cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			out.append(Vector2i(x, z))
	return out


func center() -> Vector3:
	return position + Vector3(size.x * Game.CELL * 0.5, 0, size.y * Game.CELL * 0.5)


static func _at(p: Vector3) -> Transform3D:
	return Transform3D(Basis(), p)


## Builds the model centred on the origin, using the unrotated footprint.
func _make_mesh() -> ArrayMesh:
	var base: Vector2i = data["size"]
	var w := base.x * Game.CELL
	var d := base.y * Game.CELL
	var col: Color = data.get("color", Color.GRAY)
	var wood := Color(0.5, 0.36, 0.22)
	var cream := Color(0.93, 0.88, 0.75)
	var door := Color(0.25, 0.25, 0.3)
	var mb := MeshBuilder.new()
	match type:
		"entrance":
			var stone := Color(0.62, 0.58, 0.5)
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * (w * 0.5 - 0.6), 3.2, 0)), Vector3(1.1, 6.4, 1.1), stone)
				mb.add_box(_at(Vector3(sx * (w * 0.5 - 0.6), 6.6, 0)), Vector3(1.4, 0.4, 1.4), stone.darkened(0.15))
				mb.add_box(_at(Vector3(sx * (w * 0.5 + 0.9), 1.2, -0.8)), Vector3(1.4, 2.4, 1.4), Color(0.85, 0.82, 0.72))
				mb.add_roof(_at(Vector3(sx * (w * 0.5 + 0.9), 2.4, -0.8)), Vector3(1.7, 0.8, 1.7), col)
			mb.add_box(_at(Vector3(0, 6.2, 0)), Vector3(w, 0.8, 1.0), wood)
			mb.add_box(_at(Vector3(0, 5.1, 0)), Vector3(w * 0.62, 1.0, 0.2), Color(0.9, 0.72, 0.25))
			mb.add_roof(_at(Vector3(0, 6.6, 0)), Vector3(w + 0.6, 1.2, 1.6), col.darkened(0.2))
		"food_stand", "souvenir_shop":
			mb.add_box(_at(Vector3(0, 1.2, 0)), Vector3(w * 0.8, 2.4, d * 0.8), cream)
			mb.add_box(_at(Vector3(0, 1.0, d * 0.4)), Vector3(w * 0.8, 0.15, 0.4), wood)
			mb.add_box(_at(Vector3(0, 1.7, d * 0.405)), Vector3(w * 0.6, 0.9, 0.05), door)
			mb.add_roof(_at(Vector3(0, 2.4, 0)), Vector3(w * 0.98, 1.3, d * 0.98), col)
			if type == "souvenir_shop":
				mb.add_box(_at(Vector3(0, 3.9, 0)), Vector3(0.15, 0.9, 0.15), wood)
				mb.add_box(_at(Vector3(0, 4.5, 0)), Vector3(1.4, 0.7, 0.12), Color(0.95, 0.85, 0.3))
		"restroom":
			mb.add_box(_at(Vector3(0, 1.3, 0)), Vector3(w * 0.8, 2.6, d * 0.8), Color(0.82, 0.84, 0.86))
			mb.add_box(_at(Vector3(0, 2.75, 0)), Vector3(w * 0.92, 0.3, d * 0.92), col)
			mb.add_box(_at(Vector3(0, 1.0, d * 0.4)), Vector3(0.8, 2.0, 0.05), door)
		"viewing_platform":
			var deck_y := 2.6
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_box(_at(Vector3(sx * 0.75, deck_y * 0.5, sz * 0.75)), Vector3(0.18, deck_y, 0.18), wood)
			mb.add_box(_at(Vector3(0, deck_y, 0)), Vector3(w, 0.2, d), wood.lightened(0.15))
			var r := w * 0.5
			var corners: Array[Vector3] = [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(r, 0, r), Vector3(-r, 0, r)]
			for i in 4:
				var a := corners[i] + Vector3(0, deck_y + 0.9, 0)
				var b := corners[(i + 1) % 4] + Vector3(0, deck_y + 0.9, 0)
				mb.add_beam(a, b, 0.08, 0.1, wood.darkened(0.2))
				mb.add_box(_at(corners[i] + Vector3(0, deck_y + 0.45, 0)), Vector3(0.1, 0.9, 0.1), wood.darkened(0.2))
			mb.add_roof(_at(Vector3(0, deck_y + 2.0, 0)), Vector3(w * 1.05, 0.8, d * 1.05), col.darkened(0.3))
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * (r - 0.05), deck_y + 1.4, 0)), Vector3(0.1, 1.2, 0.1), wood.darkened(0.2))
		"shelter":
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_box(_at(Vector3(sx * (w * 0.5 - 0.4), 1.4, sz * (d * 0.5 - 0.4))), Vector3(0.22, 2.8, 0.22), wood)
			mb.add_roof(_at(Vector3(0, 2.8, 0)), Vector3(w * 1.1, 1.2, d * 1.1), col)
			mb.add_box(_at(Vector3(0, 0.45, 0)), Vector3(w * 0.5, 0.12, 0.5), wood.lightened(0.1))
		"tour_station":
			mb.add_box(_at(Vector3(0, 0.15, 0)), Vector3(w * 0.95, 0.3, d * 0.95), Color(0.55, 0.53, 0.5))
			mb.add_box(_at(Vector3(-w * 0.22, 1.4, 0)), Vector3(w * 0.4, 2.2, d * 0.6), cream)
			mb.add_roof(_at(Vector3(0, 2.6, 0)), Vector3(w, 1.0, d * 0.8), col)
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(w * 0.42, 1.45, sx * d * 0.32)), Vector3(0.16, 2.3, 0.16), wood)
			mb.add_box(_at(Vector3(w * 0.25, 3.9, 0)), Vector3(0.14, 1.2, 0.14), wood)
			mb.add_box(_at(Vector3(w * 0.25, 4.5, 0)), Vector3(1.3, 0.6, 0.1), Color(0.2, 0.5, 0.3))
		"herbivore_feeder":
			mb.add_box(_at(Vector3(0, 1.6, 0)), Vector3(0.3, 3.2, 0.3), wood)
			mb.add_box(_at(Vector3(0, 2.9, 0)), Vector3(1.4, 1.0, 1.4), col)
			mb.add_roof(_at(Vector3(0, 3.4, 0)), Vector3(1.7, 0.7, 1.7), Color(0.4, 0.3, 0.2))
			mb.add_box(_at(Vector3(0, 0.3, 0)), Vector3(1.7, 0.6, 0.9), wood.darkened(0.15))
		"carnivore_feeder":
			var metal := Color(0.32, 0.33, 0.35)
			mb.add_box(_at(Vector3(0, 0.1, 0)), Vector3(w * 0.9, 0.2, d * 0.9), Color(0.5, 0.48, 0.45))
			var r := w * 0.42
			for i in 8:
				var a := TAU * i / 8.0
				mb.add_box(_at(Vector3(cos(a) * r, 1.4, sin(a) * r)), Vector3(0.12, 2.6, 0.12), metal)
			mb.add_box(_at(Vector3(0, 2.75, 0)), Vector3(w * 0.9, 0.15, d * 0.9), metal)
			mb.add_box(_at(Vector3(0, 0.75, 0)), Vector3(0.45, 0.45, 0.9), Color(0.92, 0.9, 0.85))
			mb.add_box(_at(Vector3(0, 1.05, 0.5)), Vector3(0.3, 0.32, 0.35), Color(0.92, 0.9, 0.85))
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_box(_at(Vector3(sx * 0.15, 0.32, sz * 0.3)), Vector3(0.09, 0.45, 0.09), Color(0.3, 0.27, 0.25))
		"fossil_lab":
			mb.add_box(_at(Vector3(0, 1.4, 0)), Vector3(w * 0.85, 2.8, d * 0.85), col)
			mb.add_box(_at(Vector3(0, 2.95, 0)), Vector3(w * 0.92, 0.3, d * 0.92), Color(0.35, 0.4, 0.5))
			mb.add_box(_at(Vector3(0, 1.6, d * 0.43)), Vector3(w * 0.6, 1.0, 0.05), Color(0.35, 0.55, 0.75))
			mb.add_box(_at(Vector3(0, 0.9, -d * 0.43)), Vector3(0.9, 1.8, 0.05), door)
			# A fossil skull on the roof.
			mb.add_box(_at(Vector3(0, 3.5, 0)), Vector3(0.7, 0.6, 1.2), Color(0.93, 0.9, 0.8))
			mb.add_box(_at(Vector3(0, 3.25, 0.5)), Vector3(0.55, 0.2, 0.8), Color(0.85, 0.82, 0.72))
		"hatchery":
			mb.add_box(_at(Vector3(0, 0.9, 0)), Vector3(w * 0.9, 1.8, d * 0.9), Color(0.6, 0.62, 0.6))
			mb.add_cylinder(_at(Vector3(0, 1.8, 0)), w * 0.36, w * 0.3, 1.0, 8, col)
			mb.add_cylinder(_at(Vector3(0, 2.8, 0)), w * 0.3, w * 0.12, 0.9, 8, col.lightened(0.1))
			mb.add_cylinder(_at(Vector3(0, 3.7, 0)), w * 0.12, 0.0, 0.3, 8, col.lightened(0.15))
			mb.add_box(_at(Vector3(0, 0.8, d * 0.455)), Vector3(1.0, 1.6, 0.05), door)
		"ranger_station":
			mb.add_box(_at(Vector3(-w * 0.15, 1.2, 0)), Vector3(w * 0.6, 2.4, d * 0.8), col)
			mb.add_roof(_at(Vector3(-w * 0.15, 2.4, 0)), Vector3(w * 0.7, 1.0, d * 0.9), wood.darkened(0.2))
			# Watchtower.
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_box(_at(Vector3(w * 0.32 + sx * 0.4, 2.5, sz * 0.4)), Vector3(0.14, 5.0, 0.14), wood)
			mb.add_box(_at(Vector3(w * 0.32, 5.0, 0)), Vector3(1.2, 0.15, 1.2), wood.lightened(0.1))
			mb.add_roof(_at(Vector3(w * 0.32, 6.3, 0)), Vector3(1.5, 0.6, 1.5), col.darkened(0.2))
			mb.add_box(_at(Vector3(-w * 0.15, 0.9, d * 0.405)), Vector3(0.9, 1.8, 0.05), door)
		_:
			mb.add_box(_at(Vector3(0, 1.0, 0)), Vector3(w * 0.8, 2.0, d * 0.8), col)
	return mb.commit()
