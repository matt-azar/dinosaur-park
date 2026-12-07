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


## The Viewing Dome a Dome Entrance leads to: the nearest within 30 tiles.
func linked_dome() -> Building:
	var best: Building = null
	var best_d := (30.0 * Game.CELL) ** 2
	for b in Game.buildings:
		if b.data.get("kind", "") == "dome":
			var d := center().distance_squared_to(b.center())
			if d < best_d:
				best_d = d
				best = b
	return best


## Where a guest using this building sees dinosaurs from, or INF if it isn't
## a viewing building (or a dome entrance with no dome).
func view_eye() -> Vector3:
	var v: Dictionary = data.get("view", {})
	if v.is_empty():
		return Vector3.INF
	var at := center()
	if data.get("kind", "") == "dome_entrance":
		var dome := linked_dome()
		if dome == null:
			return Vector3.INF
		at = dome.center()
	return at + Vector3(0, float(v["height"]), 0)


static func _at(p: Vector3) -> Transform3D:
	return Transform3D(Basis(), p)


## A window set into a wall: frame, glass and a glazing bar. `p` is its centre
## on the wall's surface; the wall faces along Z, or along X with `side`.
static func _window(mb: MeshBuilder, p: Vector3, w: float, h: float, side := false, frame := Color(0.93, 0.91, 0.86)) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(p), Vector3(0.08, h + 0.18, w + 0.18) if side else Vector3(w + 0.18, h + 0.18, 0.08), frame)
	mb.add_box(_at(p - Vector3(0, h * 0.5 + 0.1, 0)), Vector3(0.2, 0.07, w + 0.3) if side else Vector3(w + 0.3, 0.07, 0.2), frame.darkened(0.12))
	mb.mat = Tex.S_GLASS
	mb.add_box(_at(p), Vector3(0.12, h, w) if side else Vector3(w, h, 0.12), Color(0.36, 0.5, 0.64))
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(p), Vector3(0.15, h, 0.05) if side else Vector3(0.05, h, 0.15), frame)
	if w > 1.3:
		mb.add_box(_at(p), Vector3(0.15, 0.05, w) if side else Vector3(w, 0.05, 0.15), frame)
	mb.mat = keep


## A door in a wall facing along Z (`p` is the middle of its foot): frame, leaf, handle.
static func _door(mb: MeshBuilder, p: Vector3, w: float, h: float, col := Color(0.34, 0.24, 0.16), frame := Color(0.93, 0.91, 0.86)) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(p + Vector3(0, h * 0.5 + 0.05, 0)), Vector3(w + 0.22, h + 0.1, 0.08), frame)
	mb.mat = Tex.S_WOOD
	mb.add_box(_at(p + Vector3(0, h * 0.5, 0)), Vector3(w, h, 0.13), col)
	mb.mat = Tex.S_METAL
	mb.add_box(_at(p + Vector3(w * 0.32, h * 0.48, 0)), Vector3(0.08, 0.08, 0.2), Color(0.8, 0.72, 0.4))
	mb.mat = keep


## A plain window for big facades: glass and a sill (two boxes, not five).
static func _flat_window(mb: MeshBuilder, p: Vector3, w: float, h: float, side := false) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_GLASS
	mb.add_box(_at(p), Vector3(0.1, h, w) if side else Vector3(w, h, 0.1), Color(0.36, 0.5, 0.64))
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(p - Vector3(0, h * 0.5 + 0.06, 0)), Vector3(0.22, 0.08, w + 0.2) if side else Vector3(w + 0.2, 0.08, 0.22), Color(0.82, 0.8, 0.74))
	mb.mat = keep


## The Resort Hotel (8 x 6 cells, front +z): a four-storey main block across
## the back, three-storey wings either side of a pool courtyard, balconies on
## the courtyard, and a canopied entrance at the front.
static func _grand_resort(mb: MeshBuilder, w: float, d: float, col: Color, stone: Color, wood: Color) -> void:
	var wall := Color(0.94, 0.9, 0.82)
	var trim := col.darkened(0.2)
	var storey := 2.5
	var x0 := -w * 0.475
	var x1 := w * 0.475
	var back := -d * 0.48
	var mid := back + 4.0          # front of the main block
	var wing_w := 4.0
	var wing_front := d * 0.38
	var hx := w * 0.475 - wing_w   # inner face of each wing
	# Plinth and courtyard paving.
	mb.mat = Tex.S_STONE
	mb.add_box(_at(Vector3(0, 0.15, 0)), Vector3(w * 0.97, 0.3, d * 0.97), stone)
	mb.add_box(_at(Vector3(0, 0.32, (mid + d * 0.48) * 0.5)), Vector3(hx * 2.0, 0.06, d * 0.48 - mid), Color(0.86, 0.83, 0.74))
	# Main block.
	mb.mat = Tex.S_PLAIN
	var main_h := storey * 4.0
	mb.add_box(_at(Vector3(0, 0.3 + main_h * 0.5, (back + mid) * 0.5)), Vector3(x1 - x0, main_h, mid - back), wall)
	mb.mat = Tex.S_STRIPE
	mb.add_box(_at(Vector3(0, 0.3 + main_h + 0.15, (back + mid) * 0.5)), Vector3(x1 - x0 + 0.3, 0.3, mid - back + 0.3), trim)
	mb.mat = Tex.S_SHINGLE
	mb.add_roof(_at(Vector3(0, 0.6 + main_h, (back + mid) * 0.5)), Vector3(x1 - x0 + 0.2, 1.6, mid - back + 0.2), col)
	# Wings.
	var wing_h := storey * 3.0
	for s: float in [-1.0, 1.0]:
		var cxw := s * (hx + wing_w * 0.5)
		mb.mat = Tex.S_PLAIN
		mb.add_box(_at(Vector3(cxw, 0.3 + wing_h * 0.5, (mid + wing_front) * 0.5)), Vector3(wing_w, wing_h, wing_front - mid), wall)
		mb.mat = Tex.S_STRIPE
		mb.add_box(_at(Vector3(cxw, 0.3 + wing_h + 0.15, (mid + wing_front) * 0.5)), Vector3(wing_w + 0.3, 0.3, wing_front - mid + 0.3), trim)
		mb.mat = Tex.S_SHINGLE
		mb.add_roof(_at(Vector3(cxw, 0.6 + wing_h, (mid + wing_front) * 0.5)), Vector3(wing_w + 0.2, 1.3, wing_front - mid + 0.2), col)
	# Windows: main block back and ends, its top storey and the courtyard face.
	for f in 4:
		var y := 0.3 + storey * (f + 0.55)
		for k in 8:
			var x := x0 + (k + 0.5) * (x1 - x0) / 8.0
			_flat_window(mb, Vector3(x, y, back - 0.03), 1.0, 1.2)
			if absf(x) < hx - 0.6 or f == 3:
				_flat_window(mb, Vector3(x, y, mid + 0.03), 1.0, 1.2)
		for s: float in [-1.0, 1.0]:
			for k in 2:
				_flat_window(mb, Vector3(s * (x1 + 0.03), y, back + 1.0 + k * 2.0), 1.0, 1.2, true)
	# Wing windows, and balconies facing the pool.
	for f in 3:
		var y := 0.3 + storey * (f + 0.55)
		for s: float in [-1.0, 1.0]:
			for k in 3:
				var z := mid + (k + 0.5) * (wing_front - mid) / 3.0
				_flat_window(mb, Vector3(s * (x1 + 0.03), y, z), 1.0, 1.2, true)
				_flat_window(mb, Vector3(s * (hx - 0.03), y, z), 1.0, 1.2, true)
				if f > 0:
					mb.mat = Tex.S_METAL
					mb.add_box(_at(Vector3(s * (hx - 0.4), y - 0.72, z)), Vector3(0.8, 0.08, 1.3), Color(0.6, 0.6, 0.62))
					mb.add_box(_at(Vector3(s * (hx - 0.78), y - 0.42, z)), Vector3(0.05, 0.55, 1.3), col)
			for k in 2:
				_flat_window(mb, Vector3(s * (hx + wing_w * (0.3 + 0.4 * k)), y, wing_front + 0.03), 1.0, 1.2)
	# The pool, loungers and sunshades.
	var pz := (mid + d * 0.48) * 0.5 - 0.6
	mb.mat = Tex.S_STONE
	mb.add_box(_at(Vector3(0, 0.38, pz)), Vector3(hx * 1.3 + 0.6, 0.1, 4.6), Color(0.92, 0.9, 0.84))
	mb.mat = Tex.S_GLASS
	mb.add_box(_at(Vector3(0, 0.42, pz)), Vector3(hx * 1.3, 0.08, 4.0), Color(0.35, 0.72, 0.9))
	mb.mat = Tex.S_PLAIN
	for k in 4:
		var lx := (k - 1.5) * hx * 0.45
		mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.15), Vector3(lx, 0.55, mid + 0.9)), Vector3(0.6, 0.12, 1.6), Color(0.97, 0.96, 0.92))
	for s: float in [-1.0, 1.0]:
		mb.mat = Tex.S_WOOD
		mb.add_cylinder(_at(Vector3(s * hx * 0.8, 0.35, pz + 2.9)), 0.05, 0.05, 2.2, 5, wood)
		mb.mat = Tex.S_STRIPE
		mb.add_cylinder(_at(Vector3(s * hx * 0.8, 2.3, pz + 2.9)), 1.1, 0.05, 0.45, 8, Color(0.95, 0.9, 0.85))
	# Entrance canopy across the courtyard's mouth, with a name board.
	var fz := d * 0.44
	mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * hx * 0.75, 1.75, fz)), Vector3(0.25, 2.9, 0.25), Color(0.85, 0.83, 0.78))
	mb.mat = Tex.S_STRIPE
	mb.add_box(_at(Vector3(0, 3.3, fz)), Vector3(hx * 1.7, 0.25, 1.6), col)
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(Vector3(0, 3.75, fz + 0.3)), Vector3(hx * 0.9, 0.6, 0.08), Color(0.95, 0.92, 0.82))
	# Planters by the door.
	mb.mat = Tex.S_STONE
	for s: float in [-1.0, 1.0]:
		mb.add_box(_at(Vector3(s * hx * 0.95, 0.6, fz + 0.4)), Vector3(0.8, 0.6, 0.8), stone.darkened(0.1))
		mb.mat = Tex.S_PLAIN
		mb.add_sphere(_at(Vector3(s * hx * 0.95, 1.2, fz + 0.4)), Vector3(0.5, 0.45, 0.5), 6, 4, Color(0.25, 0.5, 0.25))
		mb.mat = Tex.S_STONE


## Builds the model centred on the origin, using the unrotated footprint.
func _make_mesh() -> ArrayMesh:
	var base: Vector2i = data["size"]
	var w := base.x * Game.CELL
	var d := base.y * Game.CELL
	var col: Color = data.get("color", Color.GRAY)
	var wood := Color(0.52, 0.38, 0.24)
	var cream := Color(0.93, 0.88, 0.75)
	var stone := Color(0.66, 0.63, 0.57)
	var mb := MeshBuilder.new()
	mb.ground_shade = true
	match type:
		"entrance":
			var block := Color(0.7, 0.66, 0.57)
			for sx: float in [-1.0, 1.0]:
				mb.mat = Tex.S_BRICK
				mb.add_box(_at(Vector3(sx * (w * 0.5 - 0.6), 0.3, 0)), Vector3(1.4, 0.6, 1.4), block.darkened(0.15))
				mb.add_box(_at(Vector3(sx * (w * 0.5 - 0.6), 3.2, 0)), Vector3(1.1, 6.4, 1.1), block)
				mb.mat = Tex.S_STONE
				mb.add_box(_at(Vector3(sx * (w * 0.5 - 0.6), 6.6, 0)), Vector3(1.4, 0.4, 1.4), block.darkened(0.15))
				# A torch bowl on each tower.
				mb.add_cylinder(_at(Vector3(sx * (w * 0.5 - 0.6), 6.8, 0)), 0.3, 0.5, 0.4, 8, Color(0.3, 0.3, 0.32))
				mb.mat = Tex.S_PLAIN
				mb.add_sphere(_at(Vector3(sx * (w * 0.5 - 0.6), 7.3, 0)), Vector3(0.3, 0.4, 0.3), 6, 4, Color(1.0, 0.62, 0.15))
				# Ticket booths.
				mb.add_box(_at(Vector3(sx * (w * 0.5 + 0.9), 1.2, -0.8)), Vector3(1.4, 2.4, 1.4), Color(0.87, 0.84, 0.74))
				_window(mb, Vector3(sx * (w * 0.5 + 0.9), 1.5, -0.1), 0.8, 0.7)
				mb.mat = Tex.S_SHINGLE
				mb.add_roof(_at(Vector3(sx * (w * 0.5 + 0.9), 2.4, -0.8)), Vector3(1.8, 0.8, 1.8), col)
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(0, 6.2, 0)), Vector3(w, 0.8, 1.0), wood)
			mb.add_box(_at(Vector3(0, 5.1, 0)), Vector3(w * 0.62, 1.0, 0.2), Color(0.9, 0.72, 0.25))
			mb.add_box(_at(Vector3(0, 5.1, 0)), Vector3(w * 0.66, 1.16, 0.12), wood.darkened(0.3))
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 6.6, 0)), Vector3(w + 0.6, 1.2, 1.6), col.darkened(0.2))
		"food_stand", "souvenir_shop":
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.12, 0)), Vector3(w * 0.86, 0.24, d * 0.86), stone)
			mb.mat = Tex.S_WOOD if type == "food_stand" else Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 1.2, 0)), Vector3(w * 0.8, 2.4, d * 0.8), cream)
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(0, 1.0, d * 0.4)), Vector3(w * 0.8, 0.15, 0.5), wood)
			# The serving hatch, with an awning over it.
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 1.7, d * 0.405)), Vector3(w * 0.6, 0.9, 0.05), Color(0.16, 0.14, 0.14))
			mb.mat = Tex.S_STRIPE
			mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.45), Vector3(0, 2.3, d * 0.4 + 0.35)), Vector3(w * 0.72, 0.06, 0.9), col.lightened(0.35))
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.4, 1.6, 0), 0.8, 0.8, true)
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 2.4, 0)), Vector3(w * 0.98, 1.3, d * 0.98), col)
			if type == "souvenir_shop":
				mb.mat = Tex.S_WOOD
				mb.add_box(_at(Vector3(0, 3.9, 0)), Vector3(0.15, 0.9, 0.15), wood)
				mb.mat = Tex.S_PLAIN
				mb.add_box(_at(Vector3(0, 4.5, 0)), Vector3(1.4, 0.7, 0.12), Color(0.95, 0.85, 0.3))
				mb.add_box(_at(Vector3(0, 4.5, 0)), Vector3(1.55, 0.85, 0.06), wood.darkened(0.2))
		"restroom":
			mb.mat = Tex.S_BRICK
			mb.add_box(_at(Vector3(0, 1.3, 0)), Vector3(w * 0.8, 2.6, d * 0.8), Color(0.84, 0.86, 0.88))
			mb.mat = Tex.S_STRIPE
			mb.add_box(_at(Vector3(0, 2.75, 0)), Vector3(w * 0.92, 0.3, d * 0.92), col)
			_door(mb, Vector3(0, 0, d * 0.4), 0.8, 2.0, Color(0.3, 0.36, 0.45))
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.4, 2.0, 0), 0.9, 0.4, true)
		"viewing_platform":
			var deck_y := 2.6
			mb.mat = Tex.S_WOOD
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_cylinder(_at(Vector3(sx * 0.75, 0, sz * 0.75)), 0.11, 0.1, deck_y, 6, wood, false)
				mb.add_beam(Vector3(sx * 0.75, 0.3, -0.75), Vector3(sx * 0.75, deck_y - 0.2, 0.75), 0.07, 0.07, wood.darkened(0.15))
			mb.add_box(_at(Vector3(0, deck_y, 0)), Vector3(w, 0.2, d), wood.lightened(0.15))
			var r := w * 0.5
			var corners: Array[Vector3] = [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(r, 0, r), Vector3(-r, 0, r)]
			for i in 4:
				var a := corners[i] + Vector3(0, deck_y + 0.9, 0)
				var b := corners[(i + 1) % 4] + Vector3(0, deck_y + 0.9, 0)
				mb.add_beam(a, b, 0.08, 0.1, wood.darkened(0.2))
				mb.add_beam(a - Vector3(0, 0.45, 0), b - Vector3(0, 0.45, 0), 0.05, 0.06, wood.darkened(0.2))
				mb.add_box(_at(corners[i] + Vector3(0, deck_y + 1.05, 0)), Vector3(0.12, 2.1, 0.12), wood.darkened(0.2))
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, deck_y + 2.0, 0)), Vector3(w * 1.1, 0.8, d * 1.1), col.darkened(0.3))
		"shelter":
			mb.mat = Tex.S_WOOD
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_cylinder(_at(Vector3(sx * (w * 0.5 - 0.4), 0, sz * (d * 0.5 - 0.4))), 0.13, 0.11, 2.8, 6, wood, false)
				mb.add_beam(Vector3(sx * (w * 0.5 - 0.4), 2.7, -d * 0.5 + 0.4), Vector3(sx * (w * 0.5 - 0.4), 2.7, d * 0.5 - 0.4), 0.14, 0.18, wood.darkened(0.15))
			mb.add_box(_at(Vector3(0, 0.45, 0)), Vector3(w * 0.5, 0.12, 0.5), wood.lightened(0.1))
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * w * 0.2, 0.22, 0)), Vector3(0.1, 0.44, 0.4), wood.darkened(0.1))
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 2.8, 0)), Vector3(w * 1.1, 1.2, d * 1.1), col)
		"tour_station":
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.15, 0)), Vector3(w * 0.95, 0.3, d * 0.95), Color(0.58, 0.56, 0.53))
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(-w * 0.22, 1.4, 0)), Vector3(w * 0.4, 2.2, d * 0.6), cream)
			_window(mb, Vector3(-w * 0.22, 1.6, d * 0.3), w * 0.24, 0.8)
			_window(mb, Vector3(-w * 0.02, 1.6, 0), d * 0.3, 0.8, true)
			for sx: float in [-1.0, 1.0]:
				mb.add_cylinder(_at(Vector3(w * 0.42, 0.3, sx * d * 0.32)), 0.1, 0.09, 2.3, 6, wood, false)
			mb.add_box(_at(Vector3(w * 0.25, 3.9, 0)), Vector3(0.14, 1.2, 0.14), wood)
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 2.6, 0)), Vector3(w, 1.0, d * 0.8), col)
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(w * 0.25, 4.5, 0)), Vector3(1.3, 0.6, 0.1), Color(0.2, 0.5, 0.3))
		"herbivore_feeder":
			mb.mat = Tex.S_WOOD
			mb.add_cylinder(_at(Vector3.ZERO), 0.18, 0.15, 3.2, 6, wood, false)
			mb.add_box(_at(Vector3(0, 2.9, 0)), Vector3(1.4, 1.0, 1.4), col)
			mb.add_box(_at(Vector3(0, 0.3, 0)), Vector3(1.7, 0.6, 0.9), wood.darkened(0.15))
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 0.58, 0)), Vector3(1.5, 0.1, 0.7), Color(0.4, 0.55, 0.2))
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 3.4, 0)), Vector3(1.7, 0.7, 1.7), Color(0.4, 0.3, 0.2))
		"carnivore_feeder":
			var metal := Color(0.4, 0.41, 0.44)
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.1, 0)), Vector3(w * 0.9, 0.2, d * 0.9), Color(0.5, 0.48, 0.45))
			mb.mat = Tex.S_METAL
			var r := w * 0.42
			for i in 8:
				var a := TAU * i / 8.0
				mb.add_cylinder(_at(Vector3(cos(a) * r, 0.1, sin(a) * r)), 0.07, 0.07, 2.6, 5, metal, false)
			mb.add_box(_at(Vector3(0, 2.75, 0)), Vector3(w * 0.9, 0.15, d * 0.9), metal)
			mb.mat = Tex.S_PLAIN
			mb.add_sphere(_at(Vector3(0, 0.78, 0)), Vector3(0.26, 0.26, 0.5), 7, 5, Color(0.92, 0.9, 0.85))
			mb.add_sphere(_at(Vector3(0, 1.02, 0.5)), Vector3(0.17, 0.18, 0.2), 6, 4, Color(0.92, 0.9, 0.85))
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_box(_at(Vector3(sx * 0.15, 0.32, sz * 0.3)), Vector3(0.09, 0.45, 0.09), Color(0.3, 0.27, 0.25))
		"fossil_lab":
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.15, 0)), Vector3(w * 0.9, 0.3, d * 0.9), stone.darkened(0.1))
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 1.4, 0)), Vector3(w * 0.85, 2.8, d * 0.85), col)
			mb.mat = Tex.S_METAL
			mb.add_box(_at(Vector3(0, 2.95, 0)), Vector3(w * 0.92, 0.3, d * 0.92), Color(0.38, 0.43, 0.52))
			_window(mb, Vector3(0, 1.6, d * 0.425), w * 0.6, 1.0)
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.425, 1.6, 0), d * 0.45, 0.9, true)
			_door(mb, Vector3(0, 0.3, -d * 0.425), 0.9, 1.8, Color(0.28, 0.3, 0.36))
			# A fossil skull on the roof.
			mb.mat = Tex.S_PLAIN
			mb.add_sphere(_at(Vector3(0, 3.5, 0)), Vector3(0.4, 0.34, 0.62), 8, 5, Color(0.93, 0.9, 0.8))
			mb.add_box(_at(Vector3(0, 3.25, 0.5)), Vector3(0.5, 0.18, 0.8), Color(0.85, 0.82, 0.72))
		"hatchery":
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.9, 0)), Vector3(w * 0.9, 1.8, d * 0.9), Color(0.64, 0.66, 0.64))
			mb.mat = Tex.S_METAL
			mb.add_box(_at(Vector3(0, 1.85, 0)), Vector3(w * 0.94, 0.14, d * 0.94), Color(0.42, 0.44, 0.47))
			# The incubator: a great egg under glass-smooth shell.
			mb.mat = Tex.S_PLAIN
			mb.add_sphere(_at(Vector3(0, 2.5, 0)), Vector3(w * 0.34, 1.3, w * 0.34), 12, 7, col.lightened(0.1))
			_door(mb, Vector3(0, 0, d * 0.45), 1.0, 1.6, Color(0.28, 0.3, 0.36))
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.3, 1.1, d * 0.45), 0.7, 0.7)
				_window(mb, Vector3(sx * w * 0.45, 1.1, 0), d * 0.4, 0.7, true)
		"ranger_station":
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(-w * 0.15, 1.2, 0)), Vector3(w * 0.6, 2.4, d * 0.8), col)
			# Watchtower.
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_cylinder(_at(Vector3(w * 0.32 + sx * 0.4, 0, sz * 0.4)), 0.09, 0.08, 5.0, 5, wood, false)
				mb.add_beam(Vector3(w * 0.32 - 0.4, 0.4, sx * 0.4), Vector3(w * 0.32 + 0.4, 2.4, sx * 0.4), 0.06, 0.06, wood.darkened(0.15))
				mb.add_beam(Vector3(w * 0.32 + 0.4, 2.6, sx * 0.4), Vector3(w * 0.32 - 0.4, 4.6, sx * 0.4), 0.06, 0.06, wood.darkened(0.15))
			mb.add_box(_at(Vector3(w * 0.32, 5.0, 0)), Vector3(1.3, 0.15, 1.3), wood.lightened(0.1))
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(w * 0.32 + sx * 0.6, 5.45, 0)), Vector3(0.06, 0.8, 1.26), wood.darkened(0.1))
				mb.add_box(_at(Vector3(w * 0.32, 5.45, sx * 0.6)), Vector3(1.26, 0.8, 0.06), wood.darkened(0.1))
			_door(mb, Vector3(-w * 0.15, 0, d * 0.4), 0.9, 1.8)
			_window(mb, Vector3(-w * 0.34, 1.5, d * 0.4), 0.7, 0.8)
			_window(mb, Vector3(-w * 0.45, 1.5, 0), d * 0.4, 0.8, true)
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(-w * 0.15, 2.4, 0)), Vector3(w * 0.7, 1.0, d * 0.9), wood.darkened(0.2))
			mb.add_roof(_at(Vector3(w * 0.32, 6.3, 0)), Vector3(1.6, 0.6, 1.6), col.darkened(0.2))
		"drinks_stand":
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(0, 0.6, 0)), Vector3(1.3, 1.2, 1.0), cream)
			mb.add_box(_at(Vector3(0, 1.25, 0.1)), Vector3(1.4, 0.1, 1.2), wood)
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * 0.6, 1.8, 0.45)), Vector3(0.08, 1.1, 0.08), wood)
			mb.mat = Tex.S_STRIPE
			mb.add_roof(_at(Vector3(0, 2.35, 0.05)), Vector3(1.8, 0.6, 1.6), col)
			mb.mat = Tex.S_METAL
			mb.add_cylinder(_at(Vector3(-0.35, 1.3, -0.2)), 0.18, 0.18, 0.45, 8, Color(0.9, 0.3, 0.25))
			mb.add_cylinder(_at(Vector3(0.3, 1.3, -0.2)), 0.18, 0.18, 0.45, 8, Color(0.95, 0.85, 0.3))
		"restaurant":
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.15, -d * 0.1)), Vector3(w * 0.89, 0.3, d * 0.64), stone)
			mb.mat = Tex.S_BRICK
			mb.add_box(_at(Vector3(0, 1.5, -d * 0.1)), Vector3(w * 0.85, 3.0, d * 0.6), cream)
			_door(mb, Vector3(0, 0, d * 0.2), 1.0, 2.0)
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.28, 1.7, d * 0.2), 1.4, 1.0)
				_window(mb, Vector3(sx * w * 0.425, 1.7, -d * 0.1), d * 0.3, 1.0, true)
			mb.add_box(_at(Vector3(w * 0.25, 4.0, -d * 0.25)), Vector3(0.6, 1.6, 0.6), Color(0.6, 0.4, 0.33))
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 3.0, -d * 0.1)), Vector3(w * 0.92, 1.3, d * 0.7), col)
			# Terrace with tables and parasols.
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(0, 0.08, d * 0.36)), Vector3(w * 0.85, 0.16, d * 0.26), Color(0.7, 0.62, 0.5))
			for sx: float in [-1.0, 0.0, 1.0]:
				var p := Vector3(sx * w * 0.3, 0, d * 0.37)
				mb.mat = Tex.S_PLAIN
				mb.add_cylinder(_at(p + Vector3(0, 0.55, 0)), 0.35, 0.35, 0.08, 8, Color(0.95, 0.95, 0.9))
				mb.mat = Tex.S_WOOD
				mb.add_box(_at(p + Vector3(0, 1.1, 0)), Vector3(0.06, 2.2, 0.06), wood)
				mb.mat = Tex.S_STRIPE
				mb.add_cylinder(_at(p + Vector3(0, 2.1, 0)), 0.9, 0.05, 0.4, 8, col.lightened(0.25))
		"picnic_area":
			mb.mat = Tex.S_WOOD
			for sz: float in [-1.0, 1.0]:
				var c := Vector3(0, 0, sz * d * 0.25)
				mb.add_box(_at(c + Vector3(0, 0.75, 0)), Vector3(1.6, 0.08, 0.8), wood.lightened(0.1))
				for sx: float in [-1.0, 1.0]:
					mb.add_box(_at(c + Vector3(sx * 0.6, 0.37, 0)), Vector3(0.1, 0.74, 0.7), wood)
					mb.add_box(_at(c + Vector3(0, 0.45, sx * 0.65)), Vector3(1.6, 0.07, 0.3), wood.lightened(0.05))
			mb.mat = Tex.S_METAL
			mb.add_cylinder(_at(Vector3(w * 0.38, 0, 0)), 0.22, 0.25, 0.9, 8, Color(0.3, 0.45, 0.3))
		"garden":
			var marble := Color(0.78, 0.76, 0.71)
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 0.06, 0)), Vector3(w * 0.95, 0.12, d * 0.95), Color(0.3, 0.5, 0.22))
			mb.mat = Tex.S_STONE
			mb.add_cylinder(_at(Vector3(0, 0.12, 0)), 1.15, 1.1, 0.45, 14, marble)
			mb.add_cylinder(_at(Vector3(0, 0.5, 0)), 0.18, 0.12, 1.1, 8, marble)
			mb.add_cylinder(_at(Vector3(0, 1.6, 0)), 0.3, 0.5, 0.12, 10, marble)
			mb.mat = Tex.S_GLASS
			mb.add_cylinder(_at(Vector3(0, 0.5, 0)), 0.98, 0.98, 0.1, 14, Color(0.4, 0.66, 0.85))
			# Flower beds: mounds of leaves dotted with blooms.
			mb.mat = Tex.S_PLAIN
			var petals: Array[Color] = [col, Color(0.95, 0.85, 0.3), Color(0.95, 0.95, 0.95), Color(0.85, 0.3, 0.25)]
			for i in 8:
				var a := TAU * i / 8.0 + 0.4
				var bed := Vector3(cos(a) * 1.55, 0.12, sin(a) * 1.55)
				mb.add_sphere(_at(bed), Vector3(0.36, 0.3, 0.36), 6, 4, Color(0.22, 0.42, 0.16))
				for k in 4:
					var b := a * 3.0 + k * 1.7
					mb.add_sphere(_at(bed + Vector3(cos(b) * 0.2, 0.26, sin(b) * 0.2)), Vector3(0.1, 0.08, 0.1), 5, 3, petals[(i + k) % 4])
		"fossil_museum":
			var sandstone := Color(0.87, 0.82, 0.7)
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.25, 0)), Vector3(w * 0.9, 0.5, d * 0.9), sandstone.darkened(0.1))
			mb.add_box(_at(Vector3(0, 0.12, d * 0.4)), Vector3(w * 0.5, 0.24, d * 0.2), sandstone.darkened(0.15))
			mb.mat = Tex.S_BRICK
			mb.add_box(_at(Vector3(0, 2.2, -0.3)), Vector3(w * 0.78, 3.4, d * 0.65), sandstone)
			mb.mat = Tex.S_STONE
			for i in 5:
				var cp := Vector3((i - 2) * w * 0.17, 0.5, d * 0.33)
				mb.add_cylinder(_at(cp), 0.24, 0.2, 3.2, 10, Color(0.93, 0.9, 0.82), false)
				mb.add_box(_at(cp + Vector3(0, 0.08, 0)), Vector3(0.6, 0.16, 0.6), Color(0.93, 0.9, 0.82))
				mb.add_box(_at(cp + Vector3(0, 3.15, 0)), Vector3(0.56, 0.14, 0.56), Color(0.93, 0.9, 0.82))
			mb.add_box(_at(Vector3(0, 3.85, d * 0.08)), Vector3(w * 0.85, 0.3, d * 0.6), sandstone.lightened(0.1))
			_door(mb, Vector3(0, 0.5, -0.3 + d * 0.325), 1.3, 2.0)
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.25, 2.3, -0.3 + d * 0.325), 0.9, 1.6)
				_window(mb, Vector3(sx * w * 0.39, 2.3, -0.3), d * 0.3, 1.6, true)
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 4.0, -0.1)), Vector3(w * 0.86, 1.2, d * 0.8), col.darkened(0.25))
			# A skeleton on the lawn: spine, ribs and skull.
			mb.mat = Tex.S_PLAIN
			var bone := Color(0.95, 0.93, 0.86)
			mb.add_beam(Vector3(-w * 0.35, 1.6, d * 0.44), Vector3(w * 0.15, 1.9, d * 0.44), 0.12, 0.12, bone)
			for k in 5:
				var rx := lerpf(-w * 0.2, w * 0.05, k / 4.0)
				mb.add_box(_at(Vector3(rx, 1.35, d * 0.44)), Vector3(0.06, 0.7, 0.5), bone)
			mb.add_sphere(_at(Vector3(w * 0.2, 2.0, d * 0.44)), Vector3(0.3, 0.2, 0.18), 6, 4, bone)
			for lx: float in [-w * 0.2, w * 0.05]:
				mb.add_box(_at(Vector3(lx, 0.8, d * 0.44)), Vector3(0.1, 1.6, 0.1), bone.darkened(0.1))
		"cleaning_hut":
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(0, 1.2, 0)), Vector3(w * 0.8, 2.4, d * 0.75), Color(0.9, 0.92, 0.95))
			_door(mb, Vector3(0, 0, d * 0.375), 0.9, 1.8, Color(0.3, 0.42, 0.34))
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.4, 1.5, 0), 0.7, 0.7, true)
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 2.4, 0)), Vector3(w * 0.92, 1.0, d * 0.88), col)
			# Bins and a broom by the door.
			mb.mat = Tex.S_METAL
			for sx: float in [-1.0, 1.0]:
				mb.add_cylinder(_at(Vector3(sx * w * 0.32, 0.0, d * 0.43)), 0.25, 0.22, 0.75, 8, Color(0.25, 0.55, 0.3))
			mb.mat = Tex.S_WOOD
			mb.add_beam(Vector3(w * 0.12, 0.05, d * 0.42), Vector3(w * 0.18, 1.5, d * 0.4), 0.05, 0.05, wood)
		"bus_depot":
			var metal := Color(0.62, 0.64, 0.67)
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.1, 0)), Vector3(w * 0.98, 0.2, d * 0.95), Color(0.48, 0.48, 0.48))
			mb.mat = Tex.S_BRICK
			mb.add_box(_at(Vector3(0, 2.0, -d * 0.08)), Vector3(w * 0.9, 4.0, d * 0.7), cream)
			mb.mat = Tex.S_STRIPE
			mb.add_box(_at(Vector3(0, 4.05, -d * 0.08)), Vector3(w * 0.94, 0.3, d * 0.76), col)
			mb.mat = Tex.S_METAL
			mb.add_box(_at(Vector3(0, 4.3, -d * 0.08)), Vector3(w * 0.9, 0.2, d * 0.7), metal.darkened(0.2))
			# Two bus bays with roller doors.
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * w * 0.22, 1.6, d * 0.27 + 0.01)), Vector3(w * 0.34, 3.2, 0.05), Color(0.42, 0.44, 0.47))
				for k in 5:
					mb.add_box(_at(Vector3(sx * w * 0.22, 0.35 + k * 0.6, d * 0.27 + 0.03)), Vector3(w * 0.34, 0.04, 0.03), metal.darkened(0.25))
				mb.add_box(_at(Vector3(sx * w * 0.22, 3.3, d * 0.27 + 0.02)), Vector3(w * 0.38, 0.14, 0.06), col)
			# The sign: a round blue board with a white band.
			mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 3.6, d * 0.27 + 0.02)), 0.4, 0.4, 0.08, 12, col)
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 3.6, d * 0.27 + 0.08)), Vector3(0.62, 0.14, 0.03), Color(0.95, 0.95, 0.92))
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.45, 2.4, -d * 0.08), d * 0.36, 0.7, true)
		"bus_stop":
			# A glass-backed shelter with a bench, and a sign on a pole.
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.08, 0)), Vector3(w * 0.95, 0.16, d * 0.9), Color(0.6, 0.6, 0.58))
			mb.mat = Tex.S_METAL
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * w * 0.32, 1.25, -d * 0.3)), Vector3(0.1, 2.3, 0.1), Color(0.3, 0.32, 0.36))
				mb.add_box(_at(Vector3(sx * w * 0.32, 1.25, d * 0.1)), Vector3(0.1, 2.3, 0.1), Color(0.3, 0.32, 0.36))
			mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.08), Vector3(0, 2.45, -d * 0.1)), Vector3(w * 0.74, 0.1, d * 0.62), col)
			mb.add_box(_at(Vector3(0, 0.5, -d * 0.18)), Vector3(w * 0.55, 0.08, 0.4), Color(0.55, 0.4, 0.27))
			mb.add_box(_at(Vector3(0, 0.27, -d * 0.18)), Vector3(w * 0.5, 0.46, 0.06), Color(0.3, 0.32, 0.36))
			mb.mat = Tex.S_GLASS
			mb.add_box(_at(Vector3(0, 1.3, -d * 0.3)), Vector3(w * 0.62, 1.8, 0.05), Color(0.55, 0.7, 0.8))
			mb.mat = Tex.S_METAL
			mb.add_box(_at(Vector3(w * 0.44, 1.4, d * 0.3)), Vector3(0.08, 2.8, 0.08), Color(0.45, 0.47, 0.5))
			mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(w * 0.44, 2.75, d * 0.3)), 0.32, 0.32, 0.06, 12, col)
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(w * 0.44, 2.75, d * 0.3 + 0.04)), Vector3(0.48, 0.12, 0.02), Color(0.95, 0.95, 0.92))
		"viewing_tower":
			# Four legs, a glazed lift shaft and car, a roofed deck at 9 m.
			var steel := Color(0.4, 0.43, 0.47)
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.1, 0)), Vector3(w * 0.9, 0.2, d * 0.9), stone)
			mb.mat = Tex.S_METAL
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.add_box(_at(Vector3(sx * w * 0.36, 4.5, sz * d * 0.36)), Vector3(0.3, 9.0, 0.3), steel)
				mb.add_beam(Vector3(sx * w * 0.36, 0.5, -d * 0.36), Vector3(sx * w * 0.36, 8.5, d * 0.36), 0.1, 0.1, steel.darkened(0.2))
				mb.add_beam(Vector3(-w * 0.36, 0.5, sx * d * 0.36), Vector3(w * 0.36, 8.5, sx * d * 0.36), 0.1, 0.1, steel.darkened(0.2))
			mb.add_box(_at(Vector3(0, 5.0, d * 0.2)), Vector3(1.5, 10.0, 0.12), steel)
			mb.mat = Tex.S_GLASS
			mb.add_box(_at(Vector3(0, 5.0, 0)), Vector3(1.5, 10.0, 1.5), Color(0.55, 0.7, 0.8))
			mb.mat = Tex.S_METAL
			mb.add_box(_at(Vector3(0, 3.0, 0)), Vector3(1.2, 2.2, 1.2), col)
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(0, 9.0, 0)), Vector3(w * 0.95, 0.3, d * 0.95), wood)
			mb.mat = Tex.S_METAL
			for sx: float in [-1.0, 1.0]:
				mb.add_beam(Vector3(sx * w * 0.47, 10.1, -d * 0.47), Vector3(sx * w * 0.47, 10.1, d * 0.47), 0.08, 0.08, steel)
				mb.add_beam(Vector3(-w * 0.47, 10.1, sx * d * 0.47), Vector3(w * 0.47, 10.1, sx * d * 0.47), 0.08, 0.08, steel)
				for sz: float in [-1.0, 1.0]:
					mb.add_box(_at(Vector3(sx * w * 0.44, 10.6, sz * d * 0.44)), Vector3(0.14, 2.8, 0.14), steel)
			mb.mat = Tex.S_SHINGLE
			mb.add_roof(_at(Vector3(0, 12.0, 0)), Vector3(w * 1.02, 1.6, d * 1.02), col)
			_door(mb, Vector3(0, 0.2, 0.76), 0.9, 1.9, Color(0.35, 0.38, 0.42))
		"viewing_dome":
			# A glass hemisphere on a concrete ring, with steel ribs.
			mb.mat = Tex.S_STONE
			mb.add_cylinder(_at(Vector3(0, 0.0, 0)), w * 0.48, w * 0.46, 0.6, 16, stone)
			mb.mat = Tex.S_GLASS
			mb.add_sphere(_at(Vector3(0, 0.6, 0)), Vector3(w * 0.44, 3.0, d * 0.44), 14, 7, Color(0.6, 0.76, 0.85))
			mb.mat = Tex.S_METAL
			for k in 6:
				var a := k * PI / 6.0
				var dir := Vector3(cos(a), 0, sin(a))
				for s: float in [-1.0, 1.0]:
					var p0 := dir * s * w * 0.44 + Vector3(0, 0.6, 0)
					var p1 := dir * s * w * 0.3 + Vector3(0, 2.8, 0)
					mb.add_beam(p0, p1, 0.08, 0.08, Color(0.35, 0.37, 0.4))
					mb.add_beam(p1, Vector3(0, 3.6, 0), 0.08, 0.08, Color(0.35, 0.37, 0.4))
		"dome_entrance":
			# A kiosk over the stairs down to the tunnel.
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.1, 0)), Vector3(w * 0.9, 0.2, d * 0.92), stone)
			mb.add_box(_at(Vector3(0, 1.1, -d * 0.3)), Vector3(w * 0.85, 2.2, d * 0.3), cream)
			for sx: float in [-1.0, 1.0]:
				mb.add_box(_at(Vector3(sx * w * 0.4, 1.1, d * 0.05)), Vector3(0.14, 2.2, d * 0.6), cream)
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 0.22, d * 0.05)), Vector3(w * 0.66, 0.04, d * 0.6), Color(0.08, 0.08, 0.09))
			mb.mat = Tex.S_GLASS
			mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0, 2.4, 0)), Vector3(w * 0.95, 0.1, d * 0.95), Color(0.6, 0.76, 0.85))
			mb.mat = Tex.S_METAL
			mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 2.0, -d * 0.13)), 0.3, 0.3, 0.06, 12, col)
		"maintenance":
			var metal := Color(0.6, 0.62, 0.65)
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.1, 0)), Vector3(w * 0.95, 0.2, d * 0.95), Color(0.5, 0.5, 0.5))
			mb.mat = Tex.S_METAL
			mb.add_box(_at(Vector3(0, 1.6, -d * 0.05)), Vector3(w * 0.85, 3.2, d * 0.75), metal)
			mb.mat = Tex.S_STRIPE
			mb.add_box(_at(Vector3(0, 3.3, -d * 0.05)), Vector3(w * 0.9, 0.2, d * 0.8), col)
			# The roller door.
			mb.add_box(_at(Vector3(-w * 0.12, 1.3, d * 0.33)), Vector3(w * 0.45, 2.6, 0.05), Color(0.42, 0.44, 0.47))
			mb.mat = Tex.S_METAL
			for k in 4:
				mb.add_box(_at(Vector3(-w * 0.12, 0.4 + k * 0.6, d * 0.335)), Vector3(w * 0.45, 0.04, 0.03), metal.darkened(0.2))
			_door(mb, Vector3(w * 0.28, 0, d * 0.325), 0.8, 2.0, Color(0.3, 0.32, 0.38))
			for sx: float in [-1.0, 1.0]:
				_window(mb, Vector3(sx * w * 0.425, 2.2, -d * 0.05), d * 0.4, 0.6, true)
			# Gear sign and a stack of crates.
			mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(w * 0.28, 2.75, d * 0.33)), 0.45, 0.45, 0.12, 10, col)
			mb.mat = Tex.S_WOOD
			mb.add_box(_at(Vector3(-w * 0.4, 0.35, d * 0.42)), Vector3(0.7, 0.7, 0.7), wood)
			mb.add_box(_at(Vector3(-w * 0.4, 0.95, d * 0.42)), Vector3(0.5, 0.5, 0.5), wood.lightened(0.1))
		"resort":
			_grand_resort(mb, w, d, col, stone, wood)
		"resort_small":
			var wall := Color(0.93, 0.9, 0.84)
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.2, -d * 0.12)), Vector3(w * 0.93, 0.4, d * 0.58), stone)
			mb.mat = Tex.S_PLAIN
			mb.add_box(_at(Vector3(0, 3.0, -d * 0.12)), Vector3(w * 0.9, 6.0, d * 0.55), wall)
			mb.mat = Tex.S_SHINGLE
			mb.add_box(_at(Vector3(0, 6.15, -d * 0.12)), Vector3(w * 0.94, 0.3, d * 0.6), col.darkened(0.2))
			mb.add_roof(_at(Vector3(0, 6.3, -d * 0.12)), Vector3(w * 0.94, 1.1, d * 0.6), col.darkened(0.2))
			# Rooms: a window and a balcony each.
			for floor_i in 3:
				for k in 6:
					var wx := (k - 2.5) * w * 0.14
					var wy := 1.4 + floor_i * 1.7
					_window(mb, Vector3(wx, wy, d * 0.155), 0.7, 0.9)
					_window(mb, Vector3(wx, wy, -d * 0.395), 0.7, 0.9)
					if floor_i > 0:
						mb.mat = Tex.S_METAL
						mb.add_box(_at(Vector3(wx, wy - 0.62, d * 0.155 + 0.25)), Vector3(1.0, 0.06, 0.5), Color(0.5, 0.5, 0.52))
						mb.add_box(_at(Vector3(wx, wy - 0.32, d * 0.155 + 0.48)), Vector3(1.0, 0.55, 0.04), col)
				for sx: float in [-1.0, 1.0]:
					_window(mb, Vector3(sx * w * 0.45, 1.4 + floor_i * 1.7, -d * 0.12), 0.9, 0.9, true)
			_door(mb, Vector3(0, 0, d * 0.155), 1.4, 1.8)
			# Pool terrace in front.
			mb.mat = Tex.S_STONE
			mb.add_box(_at(Vector3(0, 0.08, d * 0.33)), Vector3(w * 0.9, 0.16, d * 0.3), Color(0.85, 0.82, 0.72))
			mb.mat = Tex.S_GLASS
			mb.add_box(_at(Vector3(w * 0.12, 0.12, d * 0.33)), Vector3(w * 0.42, 0.1, d * 0.2), Color(0.4, 0.75, 0.9))
			mb.mat = Tex.S_WOOD
			mb.add_cylinder(_at(Vector3(-w * 0.32, 0.1, d * 0.33)), 0.05, 0.05, 2.0, 5, wood)
			mb.mat = Tex.S_STRIPE
			mb.add_cylinder(_at(Vector3(-w * 0.32, 1.9, d * 0.33)), 1.0, 0.05, 0.4, 8, Color(0.95, 0.9, 0.85))
		_:
			mb.add_box(_at(Vector3(0, 1.0, 0)), Vector3(w * 0.8, 2.0, d * 0.8), col)
	return mb.commit()
