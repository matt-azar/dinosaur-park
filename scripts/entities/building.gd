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
## Shops, tours, the museum and the resort: the player-set price, and how it is going.
var price := 0
var revenue := 0          # all-time takings
var refusals := 0         # guests who wanted it but thought the price too high
## Resort: guests currently booked in.
var occupants: Array[Visitor] = []
## Shops, stands, tours, the museum and the resort can break down; they stop
## working until a mechanic (or a paid contractor) fixes them.
var broken := false
var customers_at_fix := 0
var _broken_sign: MeshInstance3D
static var _sign_mesh: ArrayMesh


static func footprint(t: String, r: int) -> Vector2i:
	var s: Vector2i = Game.BUILDINGS[t]["size"]
	return Vector2i(s.y, s.x) if r % 2 == 1 else s


## The cell just outside the middle of a building's front (the side it faces).
static func front_cell(t: String, o: Vector2i, r: int) -> Vector2i:
	var s := footprint(t, r)
	var fronts: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]
	var f := fronts[r % 4]
	var mid := Vector2(o) + Vector2(s) * 0.5
	var p := mid + Vector2(f) * ((s.x if f.x != 0 else s.y) * 0.5 + 0.5)
	return Vector2i(floori(p.x), floori(p.y))


func setup(t: String, o: Vector2i, r := 0) -> void:
	type = t
	data = Game.BUILDINGS[t]
	origin = o
	rot = r % 4
	size = footprint(t, rot)
	price = Game.price_of(t)
	position = Vector3(o.x * Game.CELL, Game.terrain.vh(o.x, o.y), o.y * Game.CELL)
	var mi := MeshInstance3D.new()
	mi.mesh = _make_mesh()
	mi.position = Vector3(size.x * Game.CELL * 0.5, 0, size.y * Game.CELL * 0.5)
	mi.rotation.y = rot * PI * 0.5
	add_child(mi)
	if can_break():
		_broken_sign = MeshInstance3D.new()
		_broken_sign.mesh = _warning_sign()
		_broken_sign.position = mi.position + Vector3(0, 5.5, 0)
		_broken_sign.visible = false
		add_child(_broken_sign)
	Game.set_view_range(self)


func can_break() -> bool:
	return String(data.get("kind", "")) in ["shop", "tour", "attraction", "resort"]


func set_broken(value: bool) -> void:
	broken = value
	if not value:
		customers_at_fix = customers
	if _broken_sign != null:
		_broken_sign.visible = value


static func _warning_sign() -> ArrayMesh:
	if _sign_mesh == null:
		var mb := MeshBuilder.new()
		mb.add_box(Transform3D(Basis(), Vector3(0, 0.6, 0)), Vector3(0.9, 1.2, 0.15), Color(0.95, 0.75, 0.1))
		mb.add_box(Transform3D(Basis(), Vector3(0, 0.75, 0.09)), Vector3(0.16, 0.55, 0.04), Color(0.1, 0.1, 0.1))
		mb.add_box(Transform3D(Basis(), Vector3(0, 0.3, 0.09)), Vector3(0.16, 0.14, 0.04), Color(0.1, 0.1, 0.1))
		_sign_mesh = mb.commit()
	return _sign_mesh


func to_dict() -> Dictionary:
	return {"type": type, "x": origin.x, "z": origin.y, "rot": rot, "customers": customers,
		"price": price, "revenue": revenue, "refusals": refusals, "broken": broken}


func load_dict(d: Dictionary) -> void:
	customers = int(d.get("customers", 0))
	price = Game.price_of(type) if Game.type_prices.has(type) else int(d.get("price", price))
	revenue = int(d.get("revenue", 0))
	refusals = int(d.get("refusals", 0))
	set_broken(bool(d.get("broken", false)))


## Whether the player can set a price for this building.
func is_priced() -> bool:
	return int(data.get("price", 0)) > 0


## The price guests consider fair (the default price).
func fair_price() -> int:
	return int(data.get("price", 0))


func rooms() -> int:
	return int(data.get("rooms", 0))


func vacancies() -> int:
	return rooms() - occupants.size()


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
		"drinks_stand":
			mb.add_box(_at(Vector3(0, 0.6, 0)), Vector3(1.3, 1.2, 1.0), cream)
			mb.add_box(_at(Vector3(0, 1.25, 0.1)), Vector3(1.4, 0.1, 1.2), wood)
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * 0.6, 1.8, 0.45)), Vector3(0.08, 1.1, 0.08), wood)
			mb.add_roof(_at(Vector3(0, 2.35, 0.05)), Vector3(1.8, 0.6, 1.6), col)
			mb.add_cylinder(_at(Vector3(-0.35, 1.3, -0.2)), 0.18, 0.18, 0.45, 6, Color(0.9, 0.3, 0.25))
			mb.add_cylinder(_at(Vector3(0.3, 1.3, -0.2)), 0.18, 0.18, 0.45, 6, Color(0.95, 0.85, 0.3))
		"restaurant":
			mb.add_box(_at(Vector3(0, 1.5, -d * 0.1)), Vector3(w * 0.85, 3.0, d * 0.6), cream)
			mb.add_roof(_at(Vector3(0, 3.0, -d * 0.1)), Vector3(w * 0.92, 1.3, d * 0.7), col)
			mb.add_box(_at(Vector3(0, 1.0, d * 0.205)), Vector3(1.0, 2.0, 0.05), door)
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * w * 0.28, 1.7, d * 0.205)), Vector3(1.2, 0.9, 0.05), Color(0.45, 0.6, 0.75))
			# Terrace with tables and parasols.
			mb.add_box(_at(Vector3(0, 0.08, d * 0.36)), Vector3(w * 0.85, 0.16, d * 0.26), Color(0.7, 0.62, 0.5))
			for sx: float in [-1.0, 0.0, 1.0]:
				var p := Vector3(sx * w * 0.3, 0, d * 0.37)
				mb.add_cylinder(_at(p + Vector3(0, 0.55, 0)), 0.35, 0.35, 0.08, 6, Color(0.95, 0.95, 0.9))
				mb.add_box(_at(p + Vector3(0, 1.1, 0)), Vector3(0.06, 2.2, 0.06), wood)
				mb.add_cylinder(_at(p + Vector3(0, 2.1, 0)), 0.9, 0.05, 0.4, 6, col.lightened(0.25))
		"picnic_area":
			for sz: float in [-1.0, 1.0]:
				var c := Vector3(0, 0, sz * d * 0.25)
				mb.add_box(_at(c + Vector3(0, 0.75, 0)), Vector3(1.6, 0.08, 0.8), wood.lightened(0.1))
				for sx: float in [-1.0, 1.0]:
					mb.add_box(_at(c + Vector3(sx * 0.6, 0.37, 0)), Vector3(0.1, 0.74, 0.7), wood)
					mb.add_box(_at(c + Vector3(0, 0.45, sx * 0.65)), Vector3(1.6, 0.07, 0.3), wood.lightened(0.05))
			mb.add_box(_at(Vector3(w * 0.38, 0.45, 0)), Vector3(0.4, 0.9, 0.4), Color(0.3, 0.45, 0.3))
		"garden":
			mb.add_box(_at(Vector3(0, 0.06, 0)), Vector3(w * 0.95, 0.12, d * 0.95), Color(0.3, 0.5, 0.22))
			mb.add_cylinder(_at(Vector3(0, 0.12, 0)), 1.1, 1.1, 0.45, 10, Color(0.75, 0.73, 0.68))
			mb.add_cylinder(_at(Vector3(0, 0.5, 0)), 0.95, 0.95, 0.1, 10, Color(0.35, 0.6, 0.8))
			mb.add_cylinder(_at(Vector3(0, 0.5, 0)), 0.18, 0.12, 1.1, 6, Color(0.75, 0.73, 0.68))
			mb.add_cylinder(_at(Vector3(0, 1.6, 0)), 0.45, 0.45, 0.08, 8, Color(0.75, 0.73, 0.68))
			var petals: Array[Color] = [col, Color(0.95, 0.85, 0.3), Color(0.95, 0.95, 0.95), Color(0.85, 0.3, 0.25)]
			for i in 8:
				var a := TAU * i / 8.0 + 0.4
				mb.add_box(_at(Vector3(cos(a) * 1.5, 0.3, sin(a) * 1.5)), Vector3(0.45, 0.35, 0.45), petals[i % 4])
		"fossil_museum":
			var stone := Color(0.85, 0.8, 0.68)
			mb.add_box(_at(Vector3(0, 0.25, 0)), Vector3(w * 0.9, 0.5, d * 0.9), stone.darkened(0.1))
			mb.add_box(_at(Vector3(0, 2.2, -0.3)), Vector3(w * 0.78, 3.4, d * 0.65), stone)
			for i in 5:
				mb.add_cylinder(_at(Vector3((i - 2) * w * 0.17, 0.5, d * 0.33)), 0.22, 0.22, 3.2, 6, Color(0.93, 0.9, 0.82))
			mb.add_box(_at(Vector3(0, 3.85, d * 0.08)), Vector3(w * 0.85, 0.3, d * 0.6), stone.lightened(0.1))
			mb.add_roof(_at(Vector3(0, 4.0, -0.1)), Vector3(w * 0.86, 1.2, d * 0.8), col.darkened(0.25))
			mb.add_box(_at(Vector3(0, 1.2, d * 0.03)), Vector3(1.2, 1.9, 0.05), door)
			# A skeleton on the lawn: spine, ribs and skull.
			mb.add_beam(Vector3(-w * 0.35, 1.6, d * 0.42), Vector3(w * 0.15, 1.9, d * 0.42), 0.12, 0.12, Color(0.95, 0.93, 0.86))
		"cleaning_hut":
			mb.add_box(_at(Vector3(0, 1.2, 0)), Vector3(w * 0.8, 2.4, d * 0.75), Color(0.9, 0.92, 0.95))
			mb.add_roof(_at(Vector3(0, 2.4, 0)), Vector3(w * 0.92, 1.0, d * 0.88), col)
			mb.add_box(_at(Vector3(0, 0.9, d * 0.38)), Vector3(0.9, 1.8, 0.05), door)
			# Bins and a broom by the door.
			for sx: float in [-1.0, 1.0]:
				mb.add_cylinder(_at(Vector3(sx * w * 0.32, 0.0, d * 0.43)), 0.25, 0.22, 0.75, 6, Color(0.25, 0.55, 0.3))
			mb.add_beam(Vector3(w * 0.12, 0.05, d * 0.42), Vector3(w * 0.18, 1.5, d * 0.4), 0.05, 0.05, wood)
		"maintenance":
			var metal := Color(0.55, 0.57, 0.6)
			mb.add_box(_at(Vector3(0, 1.6, -d * 0.05)), Vector3(w * 0.85, 3.2, d * 0.75), metal)
			mb.add_box(_at(Vector3(0, 3.3, -d * 0.05)), Vector3(w * 0.9, 0.2, d * 0.8), col)
			mb.add_box(_at(Vector3(-w * 0.12, 1.3, d * 0.33)), Vector3(w * 0.45, 2.6, 0.05), Color(0.4, 0.42, 0.45))
			for k in 4:
				mb.add_box(_at(Vector3(-w * 0.12, 0.4 + k * 0.6, d * 0.335)), Vector3(w * 0.45, 0.04, 0.03), metal.darkened(0.2))
			mb.add_box(_at(Vector3(w * 0.28, 1.0, d * 0.33)), Vector3(0.8, 2.0, 0.05), door)
			# Gear sign and a stack of crates.
			mb.add_cylinder(_at(Vector3(w * 0.28, 3.5, 0)), 0.55, 0.55, 0.15, 8, col)
			mb.add_box(_at(Vector3(-w * 0.4, 0.35, d * 0.42)), Vector3(0.7, 0.7, 0.7), wood)
		"resort":
			var wall := Color(0.93, 0.9, 0.84)
			mb.add_box(_at(Vector3(0, 3.0, -d * 0.12)), Vector3(w * 0.9, 6.0, d * 0.55), wall)
			mb.add_box(_at(Vector3(0, 6.15, -d * 0.12)), Vector3(w * 0.94, 0.3, d * 0.6), col.darkened(0.2))
			for floor_i in 3:
				for k in 6:
					mb.add_box(_at(Vector3((k - 2.5) * w * 0.14, 1.3 + floor_i * 1.6, d * 0.155)), Vector3(0.6, 0.8, 0.05), col)
			mb.add_box(_at(Vector3(0, 0.9, d * 0.16)), Vector3(1.4, 1.8, 0.05), door)
			# Pool terrace in front.
			mb.add_box(_at(Vector3(0, 0.08, d * 0.33)), Vector3(w * 0.9, 0.16, d * 0.3), Color(0.85, 0.82, 0.72))
			mb.add_box(_at(Vector3(w * 0.12, 0.12, d * 0.33)), Vector3(w * 0.42, 0.1, d * 0.2), Color(0.35, 0.7, 0.85))
			mb.add_cylinder(_at(Vector3(-w * 0.32, 0.1, d * 0.33)), 0.05, 0.05, 2.0, 4, wood)
			mb.add_cylinder(_at(Vector3(-w * 0.32, 1.9, d * 0.33)), 1.0, 0.05, 0.4, 6, Color(0.95, 0.9, 0.85))
		_:
			mb.add_box(_at(Vector3(0, 1.0, 0)), Vector3(w * 0.8, 2.0, d * 0.8), col)
	return mb.commit()
