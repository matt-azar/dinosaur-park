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
## Built models by type (see _make_mesh).
static var _models := {}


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
	# Every building of a type shares one mesh (it doesn't depend on the instance).
	if not _models.has(t):
		_models[t] = _make_mesh()
	mi.mesh = _models[t]
	mi.position = Vector3(size.x * Game.CELL * 0.5, 0, size.y * Game.CELL * 0.5)
	mi.rotation.y = rot * PI * 0.5
	add_child(mi)
	if can_break():
		_broken_sign = MeshInstance3D.new()
		_broken_sign.mesh = _warning_sign()
		_broken_sign.position = mi.position + Vector3(0, 5.5, 0)
		_broken_sign.visible = false
		add_child(_broken_sign)
	if data.has("balloon"):
		add_child(Balloon.new())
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
	if data.has("balloon"):
		var bl := get_node_or_null("Balloon") as Balloon
		return bl.eye() if bl != null else Vector3.INF
	var at := center()
	if data.get("kind", "") == "dome_entrance":
		var dome := linked_dome()
		if dome == null:
			return Vector3.INF
		at = dome.center()
	return at + Vector3(0, float(v["height"]), 0)


# --- Models --------------------------------------------------------------------
# Every building is one mesh (one draw call) built from MeshBuilder parts in
# the shared surfaces (`mb.mat = Tex.S_*`). The model is centred on its
# footprint (unrotated), front towards +Z, feet at y = 0, and must stay inside
# the footprint. Budget: about 1,500 triangles (4,000 for the resort and the
# museum); `--buildingtris` prints them. Parts that rest on the ground leave
# out their bottom faces (GND), parts on a wall their backs.

const WOOD := Color(0.52, 0.38, 0.24)
const WOOD_DARK := Color(0.34, 0.24, 0.16)
const CREAM := Color(0.93, 0.88, 0.75)
const WHITE := Color(0.95, 0.94, 0.9)
const STONE := Color(0.66, 0.63, 0.57)
const SAND := Color(0.86, 0.79, 0.64)
const TERRA := Color(0.72, 0.37, 0.24)
const THATCH := Color(0.74, 0.62, 0.4)
const LEAF := Color(0.3, 0.5, 0.22)
const TRIM := Color(0.93, 0.91, 0.86)
const STEEL := Color(0.42, 0.45, 0.49)
const GLASS := Color(0.36, 0.5, 0.64)
const GLOW := Color(1.0, 0.86, 0.55)
const SHADOW := Color(0.1, 0.09, 0.09)
const PARK_GREEN := Color(0.2, 0.4, 0.27)
const GND := MeshBuilder.NO_BOTTOM
const FLAT := MeshBuilder.NO_BACK


static func _at(p: Vector3) -> Transform3D:
	return Transform3D(Basis(), p)


## A transform at `p` (on a wall's surface) whose local +Z points out along `out`.
static func _wall(p: Vector3, out: Vector3) -> Transform3D:
	var z := out.normalized()
	return Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), p)


## At `p`, turned `yaw` about Y (local +Z faces Vector3(sin(yaw), 0, cos(yaw))).
static func _yaw(p: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), p)


static func _box(mb: MeshBuilder, p: Vector3, size: Vector3, col: Color, skip := 0) -> void:
	mb.add_box(_at(p), size, col, skip)


## Which way a wall at `p` faces (for the helpers below that guess it): out
## along X for a side wall, along Z otherwise, away from the model's centre.
static func _out(p: Vector3, side: bool) -> Vector3:
	if side:
		return Vector3(1.0 if p.x >= 0.0 else -1.0, 0, 0)
	return Vector3(0, 0, 1.0 if p.z >= 0.0 else -1.0)


## A window on a wall (`xf` from _wall, its origin the window's centre):
## frame, glass, glazing bars and a sill, and shutters if `shutters` has alpha.
static func _win(mb: MeshBuilder, xf: Transform3D, w: float, h: float, frame := TRIM, shutters := Color(0, 0, 0, 0)) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	mb.add_box(xf * _at(Vector3(0, 0, 0.03)), Vector3(w + 0.16, h + 0.16, 0.06), frame, FLAT)
	mb.add_box(xf * _at(Vector3(0, -h * 0.5 - 0.11, 0.08)), Vector3(w + 0.3, 0.07, 0.16), frame.darkened(0.12), FLAT)
	mb.mat = Tex.S_GLASS
	mb.add_panel(xf * _at(Vector3(0, 0, 0.064)), w, h, GLASS)
	mb.mat = Tex.S_PLAIN
	mb.add_box(xf * _at(Vector3(0, 0, 0.075)), Vector3(0.05, h, 0.025), frame, FLAT)
	if w > 1.3 or h > 1.3:
		mb.add_box(xf * _at(Vector3(0, h * 0.12, 0.075)), Vector3(w, 0.05, 0.025), frame, FLAT)
	if shutters.a > 0.0:
		mb.mat = Tex.S_WOOD
		for s: float in [-1.0, 1.0]:
			mb.add_box(xf * _at(Vector3(s * (w * 0.75 + 0.1), 0, 0.03)), Vector3(w * 0.5, h + 0.1, 0.05), shutters, FLAT)
	mb.mat = keep


## A cheap window for big facades: glass and a sill (12 triangles).
static func _glazing(mb: MeshBuilder, xf: Transform3D, w: float, h: float, sill := Color(0.82, 0.8, 0.74)) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_GLASS
	mb.add_panel(xf * _at(Vector3(0, 0, 0.03)), w, h, GLASS)
	mb.mat = Tex.S_PLAIN
	mb.add_box(xf * _at(Vector3(0, -h * 0.5 - 0.05, 0.08)), Vector3(w + 0.16, 0.08, 0.16), sill, FLAT | GND)
	mb.mat = keep


## A door on a wall (`xf` from _wall, its origin the middle of the door's
## foot): frame, a panelled or half-glazed leaf, and a handle.
static func _door_at(mb: MeshBuilder, xf: Transform3D, w: float, h: float, col := WOOD_DARK, frame := TRIM, glazed := false) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	mb.add_box(xf * _at(Vector3(0, (h + 0.1) * 0.5, 0.03)), Vector3(w + 0.22, h + 0.1, 0.06), frame, FLAT | GND)
	mb.mat = Tex.S_WOOD
	mb.add_box(xf * _at(Vector3(0, h * 0.5, 0.05)), Vector3(w, h, 0.05), col, FLAT | GND)
	if glazed:
		mb.mat = Tex.S_GLASS
		mb.add_panel(xf * _at(Vector3(0, h * 0.66, 0.08)), w * 0.66, h * 0.4, GLASS)
	else:
		mb.mat = Tex.S_PLAIN
		mb.add_box(xf * _at(Vector3(0, h * 0.7, 0.08)), Vector3(w * 0.64, h * 0.3, 0.02), col.lightened(0.1), FLAT)
		mb.add_box(xf * _at(Vector3(0, h * 0.28, 0.08)), Vector3(w * 0.64, h * 0.34, 0.02), col.lightened(0.1), FLAT)
	mb.mat = Tex.S_METAL
	mb.add_box(xf * _at(Vector3(w * 0.32, h * 0.47, 0.1)), Vector3(0.07, 0.07, 0.07), Color(0.8, 0.72, 0.4), FLAT)
	mb.mat = keep


## A window centred at `p` on a wall facing along Z, or along X with `side`
## (out of the model, away from its centre).
static func _window(mb: MeshBuilder, p: Vector3, w: float, h: float, side := false, frame := TRIM) -> void:
	_win(mb, _wall(p, _out(p, side)), w, h, frame)


## A door in a wall facing along Z (`p` is the middle of its foot).
static func _door(mb: MeshBuilder, p: Vector3, w: float, h: float, col := Color(0.34, 0.24, 0.16), frame := TRIM) -> void:
	_door_at(mb, _wall(p, _out(p, false)), w, h, col, frame)


## A plain window for big facades: glass and a sill.
static func _flat_window(mb: MeshBuilder, p: Vector3, w: float, h: float, side := false) -> void:
	_glazing(mb, _wall(p, _out(p, side)), w, h)


## A sign board facing local +Z of `xf`: a wooden frame and a picture
## (Tex.SIGN_*) painted on `col`; `both` paints the back too.
static func _sign(mb: MeshBuilder, xf: Transform3D, w: float, h: float, col: Color, icon: int, frame := WOOD_DARK, both := false) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	mb.add_sign(xf, w, h, col, icon, frame, both)
	mb.mat = keep


## A sign on a post, the board's foot `h` up.
static func _sign_post(mb: MeshBuilder, p: Vector3, yaw: float, h: float, bw: float, bh: float, col: Color, icon: int) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	mb.add_box(_at(p + Vector3(0, (h + bh * 0.5) * 0.5, 0)), Vector3(0.1, h + bh * 0.5, 0.1), WOOD_DARK, GND)
	mb.add_sign(_yaw(p + Vector3(0, h + bh * 0.5, 0.0), yaw) * _at(Vector3(0, 0, 0.08)), bw, bh, col, icon, WOOD_DARK, true)
	mb.mat = keep


# --- Props ---------------------------------------------------------------------

## A park bench facing local +Z after turning `yaw`, 1.5 m long.
static func _bench(mb: MeshBuilder, p: Vector3, yaw: float, col := WOOD) -> void:
	var xf := _yaw(p, yaw)
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	mb.add_box(xf * _at(Vector3(0, 0.45, 0.02)), Vector3(1.5, 0.06, 0.42), col)
	mb.add_box(xf * Transform3D(Basis(Vector3.RIGHT, -0.15), Vector3(0, 0.78, -0.2)), Vector3(1.5, 0.3, 0.05), col)
	mb.mat = Tex.S_METAL
	for s: float in [-1.0, 1.0]:
		mb.add_box(xf * _at(Vector3(s * 0.62, 0.4, -0.06)), Vector3(0.06, 0.8, 0.46), Color(0.2, 0.22, 0.22), GND)
	mb.mat = keep


## A litter bin with a lid.
static func _bin(mb: MeshBuilder, p: Vector3, col := PARK_GREEN) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(p), 0.24, 0.27, 0.8, 6, col, false)
	mb.add_cylinder(_at(p + Vector3(0, 0.8, 0)), 0.29, 0.18, 0.14, 6, col.darkened(0.25))
	mb.mat = keep


## A park lamp: a post with a lantern.
static func _lamp(mb: MeshBuilder, p: Vector3, h := 2.8) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_METAL
	var iron := Color(0.16, 0.18, 0.18)
	mb.add_box(_at(p + Vector3(0, 0.2, 0)), Vector3(0.2, 0.4, 0.2), iron, GND)
	mb.add_cylinder(_at(p), 0.05, 0.04, h, 5, iron, false)
	mb.mat = Tex.S_PLAIN
	mb.add_box(_at(p + Vector3(0, h + 0.18, 0)), Vector3(0.22, 0.3, 0.22), GLOW)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(p + Vector3(0, h + 0.33, 0)), 0.2, 0.0, 0.18, 4, iron)
	mb.mat = keep


## A bush: a ball of leaves.
static func _bush(mb: MeshBuilder, p: Vector3, r: Vector3, col := LEAF) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_LEAF
	mb.add_sphere(_at(p), r, 6, 4, col)
	mb.mat = keep


## A box planter with a bush in it, and blooms if `bloom` has alpha.
static func _planter(mb: MeshBuilder, p: Vector3, size: Vector3, box_col := STONE, bloom := Color(0, 0, 0, 0)) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_STONE
	mb.add_box(_at(p + Vector3(0, size.y * 0.5, 0)), size, box_col, GND)
	mb.mat = Tex.S_LEAF
	mb.add_sphere(_at(p + Vector3(0, size.y, 0)), Vector3(size.x * 0.46, size.y * 0.8, size.z * 0.46), 6, 3, LEAF)
	if bloom.a > 0.0:
		mb.mat = Tex.S_PLAIN
		for k in 3:
			var a := k * 2.1 + 0.4
			mb.add_sphere(_at(p + Vector3(cos(a) * size.x * 0.24, size.y * 1.45, sin(a) * size.z * 0.24)), Vector3(0.09, 0.07, 0.09), 4, 2, bloom)
	mb.mat = keep


## A palm: a leaning trunk and a crown of fronds (two-sided cut leaves).
static func _palm(mb: MeshBuilder, p: Vector3, h: float, turn := 0.0) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	var lean := Vector3(sin(turn), 0, cos(turn)) * h * 0.12
	var top := p + Vector3(0, h, 0) + lean
	mb.add_beam(p, p + Vector3(0, h * 0.5, 0) + lean * 0.3, 0.2, 0.2, Color(0.5, 0.4, 0.3))
	mb.add_beam(p + Vector3(0, h * 0.5, 0) + lean * 0.3, top, 0.16, 0.16, Color(0.55, 0.44, 0.33))
	mb.mat = Tex.S_LEAF
	var green := Color(0.3, 0.52, 0.2)
	for i in 7:
		var a := turn + i * TAU / 7.0
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-dir.z, 0, dir.x)
		var len := h * 0.42
		var mid := top + dir * len * 0.5 + Vector3(0, 0.15, 0)
		var tip := top + dir * len + Vector3(0, -len * 0.45, 0)
		var half := side * len * 0.2
		for up: float in [1.0, -1.0]:
			mb.tri(top, mid + half, mid - half, green, Vector3(0, up, 0))
			mb.tri(mid + half, tip, mid - half, green.darkened(0.1), Vector3(0, up, 0))
	mb.mat = Tex.S_PLAIN
	mb.add_sphere(_at(top - Vector3(0, 0.12, 0)), Vector3(0.18, 0.14, 0.18), 5, 3, Color(0.4, 0.3, 0.16))
	mb.mat = keep


## A broadleaf shade tree: a trunk and three clumps of leaves.
static func _tree(mb: MeshBuilder, p: Vector3, h: float) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	mb.add_cylinder(_at(p), 0.16, 0.1, h * 0.7, 5, Color(0.42, 0.32, 0.22), false)
	mb.mat = Tex.S_LEAF
	mb.add_sphere(_at(p + Vector3(0, h * 0.72, 0)), Vector3(h * 0.3, h * 0.24, h * 0.3), 7, 4, LEAF)
	mb.add_sphere(_at(p + Vector3(h * 0.16, h * 0.86, h * 0.06)), Vector3(h * 0.2, h * 0.17, h * 0.2), 6, 4, LEAF.lightened(0.08))
	mb.add_sphere(_at(p + Vector3(-h * 0.12, h * 0.9, -h * 0.1)), Vector3(h * 0.18, h * 0.15, h * 0.18), 6, 4, LEAF.darkened(0.08))
	mb.mat = keep


## A sunshade: a pole and a striped canvas cone.
static func _parasol(mb: MeshBuilder, p: Vector3, col: Color, r := 0.95, h := 2.2) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	mb.add_box(_at(p + Vector3(0, h * 0.5, 0)), Vector3(0.06, h, 0.06), WOOD, GND)
	mb.mat = Tex.S_CANVAS
	mb.add_cylinder(_at(p + Vector3(0, h - 0.4, 0)), r, 0.04, 0.42, 8, col)
	mb.mat = keep


## A round café table.
static func _table(mb: MeshBuilder, p: Vector3) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(_at(p + Vector3(0, 0.72, 0)), 0.42, 0.42, 0.05, 7, WHITE)
	mb.add_box(_at(p + Vector3(0, 0.36, 0)), Vector3(0.07, 0.72, 0.07), Color(0.3, 0.3, 0.3), GND)
	mb.mat = keep


## A chair facing local +Z after turning `yaw`.
static func _chair(mb: MeshBuilder, p: Vector3, yaw: float, col := WOOD) -> void:
	var xf := _yaw(p, yaw)
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	mb.add_box(xf * _at(Vector3(0, 0.23, 0)), Vector3(0.42, 0.46, 0.42), col, GND)
	mb.add_box(xf * _at(Vector3(0, 0.7, -0.19)), Vector3(0.42, 0.5, 0.05), col)
	mb.mat = keep


## A guest, low-poly (the full Person mesh is far too heavy to bake into
## buildings), facing local +Z after turning `yaw`. Seated figures sit with
## their hips at `p`; standing ones stand on it. `k` picks the clothes.
static func _figure(mb: MeshBuilder, p: Vector3, yaw: float, k: int, seated := false) -> void:
	var shirt: Color = Person.SHIRTS[(k * 5 + 1) % Person.GUEST_SHIRTS]
	var pants: Color = Person.PANTS[(k * 3 + 2) % Person.PANTS.size()]
	var skin: Color = Person.SKINS[(k * 2 + 1) % Person.SKINS.size()]
	var hair: Color = Person.HAIRS[(k * 7 + 3) % Person.HAIRS.size()]
	var xf := _yaw(p, yaw)
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	var hip := 0.0 if seated else 0.86
	if seated:
		for s: float in [-1.0, 1.0]:
			mb.add_box(xf * _at(Vector3(s * 0.09, 0.07, 0.2)), Vector3(0.13, 0.14, 0.42), pants)
			mb.add_box(xf * _at(Vector3(s * 0.09, -0.2, 0.38)), Vector3(0.11, 0.42, 0.12), pants)
	else:
		# Round, tapered limbs and body (about as many triangles as the old
		# boxes) so the figures sit with the lofted guests in walk mode.
		for s: float in [-1.0, 1.0]:
			mb.add_cylinder(xf * _at(Vector3(s * 0.09, 0, 0)), 0.055, 0.075, 0.87, 5, pants, false)
	mb.add_cylinder(xf * Transform3D(Basis.from_scale(Vector3(1.0, 1.0, 0.6)), Vector3(0, hip + 0.01, 0)), 0.15, 0.19, 0.58, 6, shirt)
	for s: float in [-1.0, 1.0]:
		var arm := Basis(Vector3.RIGHT, PI - (0.5 if seated else 0.0)) * Basis(Vector3.FORWARD, s * 0.08)
		mb.add_cylinder(xf * Transform3D(arm, Vector3(s * 0.235, hip + 0.55, 0.0)), 0.055, 0.042, 0.52, 4, shirt.darkened(0.08), false)
	mb.add_sphere(xf * _at(Vector3(0, hip + 0.73, 0)), Vector3(0.11, 0.13, 0.12), 6, 4, skin)
	mb.add_dome(xf * _at(Vector3(0, hip + 0.745, -0.012)), Vector3(0.122, 0.13, 0.13), 6, 2, hair)
	mb.mat = keep


## A flag on a pole, the pole's foot at `p`.
static func _flag(mb: MeshBuilder, p: Vector3, h: float, col: Color) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(p), 0.04, 0.03, h, 5, Color(0.82, 0.82, 0.8), false)
	mb.add_sphere(_at(p + Vector3(0, h, 0)), Vector3(0.06, 0.06, 0.06), 4, 2, Color(0.85, 0.72, 0.3))
	mb.mat = Tex.S_PLAIN
	mb.add_box(Transform3D(Basis(Vector3.UP, 0.25), p + Vector3(0.32, h - 0.32, 0.04)), Vector3(0.62, 0.48, 0.03), col)
	mb.add_box(Transform3D(Basis(Vector3.UP, -0.2), p + Vector3(0.88, h - 0.34, 0.05)), Vector3(0.52, 0.46, 0.03), col.darkened(0.08))
	mb.mat = keep


## A wooden crate.
static func _crate(mb: MeshBuilder, p: Vector3, s: float, yaw := 0.0) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	mb.add_box(_yaw(p + Vector3(0, s * 0.5, 0), yaw), Vector3(s, s, s), WOOD.lightened(0.08), GND)
	mb.mat = keep


## An oil drum.
static func _drum(mb: MeshBuilder, p: Vector3, col: Color) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(p), 0.28, 0.28, 0.85, 7, col)
	mb.mat = keep


## The side walls under a lean-to roof: triangles from `y_low` up to `y_high`
## at the back (z0) down to the front (z1), on both sides x = +-xh, and the
## back wall's top strip.
static func _lean_to_gables(mb: MeshBuilder, xh: float, z0: float, z1: float, y_low: float, y_high: float, col: Color, cx := 0.0) -> void:
	for s: float in [-1.0, 1.0]:
		var x := cx + s * xh
		mb.tri(Vector3(x, y_low, z0), Vector3(x, y_high, z0), Vector3(x, y_low, z1), col, Vector3(s, 0, 0))
	mb.quad(Vector3(cx - xh, y_low, z0), Vector3(cx + xh, y_low, z0), Vector3(cx + xh, y_high, z0), Vector3(cx - xh, y_high, z0), col, Vector3(0, 0, signf(z0 - z1)))


# --- Buildings -----------------------------------------------------------------
# One static function per type, called from _make_mesh: (mb, width, depth in
# metres, the type's data colour).

## Park Entrance (6 x 4 m): two lodge towers with thatched caps and flags, a
## timber lintel with the park's name and its footprint crest, ticket windows.
static func _m_entrance(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var flag := Color(0.82, 0.3, 0.18)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.06, 0), Vector3(w * 0.98, 0.12, d * 0.9), STONE.lightened(0.08), GND)
	for sx: float in [-1.0, 1.0]:
		var tx := sx * 2.3
		mb.mat = Tex.S_STONE
		_box(mb, Vector3(tx, 0.85, 0), Vector3(1.32, 1.7, 1.4), STONE, GND)
		_box(mb, Vector3(tx, 1.76, 0), Vector3(1.44, 0.14, 1.52), STONE.darkened(0.18))
		mb.mat = Tex.S_WOOD
		_box(mb, Vector3(tx, 3.7, 0), Vector3(1.1, 3.9, 1.2), col.lightened(0.12), GND)
		for cx: float in [-1.0, 1.0]:
			for cz: float in [-1.0, 1.0]:
				_box(mb, Vector3(tx + cx * 0.55, 3.7, cz * 0.6), Vector3(0.16, 3.9, 0.16), WOOD_DARK, GND)
		mb.mat = Tex.S_PLAIN
		_box(mb, Vector3(tx, 5.7, 0), Vector3(1.36, 0.16, 1.46), TRIM.darkened(0.15))
		mb.mat = Tex.S_THATCH
		mb.add_hip_roof(_at(Vector3(tx, 5.78, 0)), Vector3(1.75, 1.5, 1.85), THATCH)
		_flag(mb, Vector3(tx, 7.2, 0), 1.5, flag)
		# The ticket window, its awning and sign, at the front of each tower.
		_win(mb, _wall(Vector3(tx, 1.0, 0.7), Vector3.BACK), 0.72, 0.62, TRIM)
		mb.add_awning(_at(Vector3(tx, 1.62, 0.7)), 1.1, 0.5, 0.28, flag)
		_sign(mb, _wall(Vector3(tx, 2.55, 0.62), Vector3.BACK), 0.55, 0.55, PARK_GREEN, Tex.SIGN_TICKET)
		# A torch on the inner face.
		mb.mat = Tex.S_METAL
		_box(mb, Vector3(tx - sx * 0.6, 3.25, 0.3), Vector3(0.1, 0.34, 0.12), SHADOW)
		mb.mat = Tex.S_PLAIN
		mb.add_sphere(_at(Vector3(tx - sx * 0.62, 3.52, 0.3)), Vector3(0.13, 0.2, 0.13), 5, 3, Color(1.0, 0.62, 0.18))
		# A palm in a planter in front of each tower.
		_planter(mb, Vector3(tx, 0.12, 1.45), Vector3(1.0, 0.45, 0.7), STONE.darkened(0.1))
		_palm(mb, Vector3(tx + sx * 0.15, 0.5, 1.45), 3.4, 1.2 + sx)
	# The lintel: two beams braced to the towers, the name board between them.
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 5.3, 0), Vector3(3.62, 0.5, 0.75), WOOD_DARK)
	_box(mb, Vector3(0, 4.25, 0), Vector3(3.5, 0.22, 0.42), WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(sx * 1.76, 3.55, 0), Vector3(sx * 1.25, 4.18, 0), 0.16, 0.16, WOOD_DARK)
	_sign(mb, _at(Vector3(0, 4.72, 0)), 3.0, 0.48, PARK_GREEN, Tex.SIGN_TITLE, WOOD_DARK, true)
	mb.mat = Tex.S_THATCH
	mb.add_roof(_yaw(Vector3(0, 5.55, 0), PI * 0.5), Vector3(1.5, 0.75, 3.7), THATCH)
	_sign(mb, _at(Vector3(0, 6.85, 0)), 0.9, 0.9, flag, Tex.SIGN_TRACK, WOOD_DARK, true)
	# Turnstiles.
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 0.55, 0.5, 0), Vector3(0.24, 0.76, 0.5), STEEL, GND)
		mb.add_beam(Vector3(sx * 0.55, 0.85, 0), Vector3(sx * 0.15, 0.85, 0), 0.05, 0.05, Color(0.8, 0.8, 0.78))


## Food Stand (4 x 4 m): a timber grill shack under a tiled hip roof, a
## serving hatch with a striped awning, a menu board and a rooftop sign.
static func _m_food_stand(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.25
	var front := zc + 1.4
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.1, 0), Vector3(w * 0.92, 0.2, d * 0.9), STONE, GND)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 1.4, zc), Vector3(3.2, 2.4, 2.8), WOOD.lightened(0.18), GND)
	for cx: float in [-1.0, 1.0]:
		for cz: float in [-1.0, 1.0]:
			_box(mb, Vector3(cx * 1.6, 1.4, zc + cz * 1.4), Vector3(0.16, 2.4, 0.16), WOOD_DARK, GND)
	# Hatch, counter and awning.
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0.35, 1.68, front + 0.01), Vector3(1.9, 0.86, 0.04), SHADOW, FLAT)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0.35, 1.2, front + 0.2), Vector3(2.2, 0.08, 0.44), WOOD_DARK)
	_box(mb, Vector3(0.35, 0.7, front + 0.05), Vector3(2.2, 1.0, 0.1), col.darkened(0.1), FLAT | GND)
	mb.add_awning(_at(Vector3(0.35, 2.45, front)), 2.5, 0.95, 0.45, col)
	_sign(mb, _wall(Vector3(-1.12, 1.62, front), Vector3.BACK), 0.5, 0.78, Color(0.16, 0.26, 0.19), Tex.SIGN_MENU)
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * 1.6, 1.62, zc - 0.2), Vector3(sx, 0, 0)), 0.8, 0.7, TRIM, col.darkened(0.3))
	# Roof, stovepipe, rooftop sign.
	mb.mat = Tex.S_TILE
	mb.add_hip_roof(_at(Vector3(0, 2.6, zc)), Vector3(3.7, 1.25, 3.3), TERRA)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(-0.95, 2.9, zc - 0.85)), 0.1, 0.1, 1.3, 6, STEEL, false)
	mb.add_cylinder(_at(Vector3(-0.95, 4.2, zc - 0.85)), 0.2, 0.02, 0.18, 6, STEEL.darkened(0.2))
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 0.6, 3.75, zc + 0.15), Vector3(0.1, 0.9, 0.1), WOOD_DARK)
	_sign(mb, _at(Vector3(0, 4.3, zc + 0.15)), 1.7, 0.75, col, Tex.SIGN_FOOD, WOOD_DARK, true)
	# Stools at the counter, a bin, a gas bottle.
	mb.mat = Tex.S_METAL
	for sx: float in [-0.4, 1.1]:
		mb.add_cylinder(_at(Vector3(sx, 0.2, front + 0.62)), 0.05, 0.05, 0.55, 4, Color(0.25, 0.25, 0.25), false)
		mb.add_cylinder(_at(Vector3(sx, 0.75, front + 0.62)), 0.2, 0.2, 0.07, 6, col.darkened(0.25))
	_bin(mb, Vector3(-1.6, 0.2, 1.55))
	mb.add_cylinder(_at(Vector3(1.72, 0.2, zc - 0.5)), 0.16, 0.16, 0.6, 6, Color(0.85, 0.85, 0.8))


## Restrooms (4 x 4 m): a low pavilion with a tiled plinth band, two doors
## under a WC sign, louvres high in the walls and a lean-to roof rising to
## the front; a drinking fountain and a planter outside.
static func _m_restroom(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.3
	var front := zc + 1.4
	var pale := Color(0.9, 0.92, 0.92)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.1, 0), Vector3(w * 0.92, 0.2, d * 0.9), STONE, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 1.45, zc), Vector3(3.3, 2.5, 2.8), pale, GND)
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(0, 0.55, zc), Vector3(3.36, 0.7, 2.86), col.lightened(0.3), GND)
	mb.mat = Tex.S_PLASTER
	_lean_to_gables(mb, 1.65, front, zc - 1.4, 2.7, 3.15, pale)
	for sx: float in [-1.0, 1.0]:
		_door_at(mb, _wall(Vector3(sx * 0.85, 0.2, front), Vector3.BACK), 0.76, 1.85, col.darkened(0.2))
		# High louvres on the sides.
		mb.mat = Tex.S_PLAIN
		_box(mb, Vector3(sx * 1.655, 2.2, zc), Vector3(0.02, 0.42, 1.7), SHADOW)
		for k in 3:
			_box(mb, Vector3(sx * 1.68, 2.36 - k * 0.14, zc), Vector3(0.05, 0.07, 1.72), TRIM)
	_sign(mb, _wall(Vector3(0, 2.3, front), Vector3.BACK), 0.85, 0.6, col, Tex.SIGN_WC)
	# Lean-to roof, high at the front, corrugated.
	mb.mat = Tex.S_STRIPE
	mb.add_shed_roof(_yaw(Vector3(0, 3.25, zc), PI), Vector3(3.8, 0.5, 3.4), col.darkened(0.15))
	mb.mat = Tex.S_METAL
	for sx: float in [-0.7, 0.8]:
		mb.add_cylinder(_at(Vector3(sx, 2.9, zc - 0.6)), 0.12, 0.12, 0.55, 6, STEEL)
		mb.add_cylinder(_at(Vector3(sx, 3.45, zc - 0.6)), 0.2, 0.02, 0.14, 6, STEEL.darkened(0.2))
	# Drinking fountain, planter, bin.
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(1.5, 0.6, 1.5), Vector3(0.32, 0.8, 0.32), STONE.lightened(0.1), GND)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(1.5, 1.0, 1.5)), 0.24, 0.2, 0.1, 6, Color(0.75, 0.77, 0.8))
	_planter(mb, Vector3(-1.4, 0.2, 1.55), Vector3(0.9, 0.42, 0.6), STONE.darkened(0.12), Color(0.95, 0.8, 0.3))
	_bush(mb, Vector3(-1.75, 0.2, -1.9 + 0.35), Vector3(0.3, 0.45, 0.3))


## Souvenir Shop (4 x 4 m): a plastered shop with a stepped false front
## carrying its name and a gift sign, a display window under an awning, and
## a cheerful long-necked dinosaur statue on the roof; balloons by the door.
static func _m_souvenir_shop(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.35
	var front := zc + 1.45
	var facade := col.lightened(0.45)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.1, 0), Vector3(w * 0.92, 0.2, d * 0.9), STONE, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 1.55, zc), Vector3(3.4, 2.7, 2.9), Color(0.95, 0.9, 0.84), GND)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.42, zc), Vector3(3.46, 0.44, 2.96), STONE.darkened(0.1), GND)
	# The false front.
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 3.3, front + 0.04), Vector3(3.5, 0.9, 0.12), facade)
	_box(mb, Vector3(0, 4.0, front + 0.04), Vector3(1.9, 0.5, 0.12), facade)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 3.78, front + 0.06), Vector3(3.6, 0.08, 0.18), col.darkened(0.2))
	_box(mb, Vector3(0, 4.28, front + 0.06), Vector3(2.0, 0.08, 0.18), col.darkened(0.2))
	_sign(mb, _wall(Vector3(0, 3.28, front + 0.1), Vector3.BACK), 3.0, 0.52, col.darkened(0.25), Tex.SIGN_TITLE)
	_sign(mb, _wall(Vector3(0, 3.98, front + 0.1), Vector3.BACK), 0.4, 0.4, col, Tex.SIGN_GIFT)
	mb.mat = Tex.S_SHINGLE
	mb.add_roof(_at(Vector3(0, 2.9, zc - 0.05)), Vector3(3.7, 1.2, 2.95), col.darkened(0.2))
	# Display window and awning, door, side windows.
	_win(mb, _wall(Vector3(-0.55, 1.45, front), Vector3.BACK), 1.8, 1.15, TRIM)
	mb.add_awning(_at(Vector3(-0.55, 2.4, front)), 2.2, 0.75, 0.35, col)
	_door_at(mb, _wall(Vector3(1.05, 0.2, front), Vector3.BACK), 0.8, 1.95, col.darkened(0.35), TRIM, true)
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * 1.7, 1.6, zc - 0.3), Vector3(sx, 0, 0)), 0.8, 0.8, TRIM, col.darkened(0.15))
	# The rooftop statue: body, neck, head, tail, legs.
	var green := Color(0.42, 0.66, 0.32)
	mb.mat = Tex.S_PLAIN
	var bz := zc - 0.55
	mb.add_sphere(_at(Vector3(0, 4.2, bz)), Vector3(0.42, 0.4, 0.72), 8, 5, green)
	mb.add_beam(Vector3(0, 4.38, bz + 0.5), Vector3(0, 5.25, bz + 1.0), 0.2, 0.2, green)
	mb.add_sphere(_at(Vector3(0, 5.32, bz + 1.12)), Vector3(0.14, 0.13, 0.22), 6, 4, green)
	mb.add_beam(Vector3(0, 4.15, bz - 0.6), Vector3(0, 3.85, bz - 1.15), 0.16, 0.14, green)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 0.24, 3.92, bz + sz * 0.38), Vector3(0.14, 0.5, 0.14), green.darkened(0.15))
	mb.add_sphere(_at(Vector3(0, 4.5, bz)), Vector3(0.2, 0.16, 0.4), 6, 3, Color(0.95, 0.82, 0.3))
	# Balloons tied to a post by the door, a bin.
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(1.75, 0.75, 1.6), Vector3(0.08, 1.1, 0.08), WOOD_DARK, GND)
	mb.mat = Tex.S_PLAIN
	var balloons: Array[Color] = [Color(0.92, 0.25, 0.25), Color(0.25, 0.55, 0.92), Color(0.95, 0.82, 0.25)]
	for k in 3:
		var bp := Vector3(1.75 + (k - 1) * 0.2, 2.2 + (k % 2) * 0.3, 1.6 + (k - 1) * 0.08)
		mb.add_beam(Vector3(1.75, 1.3, 1.6), bp, 0.015, 0.015, Color(0.9, 0.9, 0.9))
		mb.add_sphere(_at(bp + Vector3(0, 0.17, 0)), Vector3(0.15, 0.19, 0.15), 6, 4, balloons[k])
	_bin(mb, Vector3(-1.65, 0.2, 1.6))


## Drinks Stand (2 x 2 m): a round kiosk under a striped canvas cone,
## crowned by a giant cup with a straw.
static func _m_drinks_stand(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	mb.mat = Tex.S_STONE
	mb.add_cylinder(_at(Vector3.ZERO), 0.95, 0.95, 0.12, 8, STONE)
	mb.mat = Tex.S_WOOD
	mb.add_cylinder(_at(Vector3(0, 0.12, 0)), 0.7, 0.7, 1.05, 8, CREAM, false)
	mb.add_cylinder(_at(Vector3(0, 1.17, 0)), 0.84, 0.84, 0.07, 8, WOOD_DARK)
	for k in 4:
		var a := PI * 0.25 + k * PI * 0.5
		_box(mb, Vector3(cos(a) * 0.62, 1.7, sin(a) * 0.62), Vector3(0.07, 1.0, 0.07), WOOD_DARK)
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(_at(Vector3(0, 1.24, 0)), 0.55, 0.55, 0.5, 8, SHADOW, false)
	mb.mat = Tex.S_CANVAS
	mb.add_cylinder(_at(Vector3(0, 2.0, 0)), 0.98, 0.98, 0.16, 8, col, false)
	mb.add_cylinder(_at(Vector3(0, 2.16, 0)), 0.98, 0.0, 0.5, 8, col)
	# The giant cup.
	mb.mat = Tex.S_PLAIN
	var cup := Color(0.92, 0.3, 0.24)
	mb.add_cylinder(_at(Vector3(0, 2.5, 0)), 0.2, 0.3, 0.55, 8, cup)
	mb.add_cylinder(_at(Vector3(0, 2.7, 0)), 0.25, 0.27, 0.14, 8, WHITE, false)
	mb.add_cylinder(_at(Vector3(0, 3.05, 0)), 0.32, 0.3, 0.07, 8, WHITE)
	mb.add_beam(Vector3(0.05, 3.08, 0), Vector3(0.2, 3.55, 0.05), 0.05, 0.05, Color(0.95, 0.9, 0.3))
	_sign(mb, _wall(Vector3(0, 0.72, 0.74), Vector3.BACK), 0.42, 0.42, col.darkened(0.25), Tex.SIGN_DRINK)
	# A cool box behind.
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 0.3, -0.84), Vector3(0.6, 0.42, 0.26), Color(0.25, 0.5, 0.8), GND)
	_box(mb, Vector3(0, 0.53, -0.84), Vector3(0.64, 0.06, 0.3), WHITE)


## Restaurant (6 x 4 m): a lodge dining room with a stone base, shuttered
## windows, a tiled hip roof with a chimney, a porch over the door with the
## name board above, and a deck terrace with parasols and diners.
static func _m_restaurant(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.7
	var front := zc + 1.2
	var shut := Color(0.24, 0.42, 0.3)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.15, zc), Vector3(5.6, 0.3, 2.7), STONE, GND)
	_box(mb, Vector3(0, 0.66, zc), Vector3(5.28, 0.72, 2.48), STONE.darkened(0.06), GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 1.7, zc), Vector3(5.2, 2.8, 2.4), CREAM, GND)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 3.12, zc), Vector3(5.3, 0.12, 2.5), TRIM.darkened(0.1))
	mb.mat = Tex.S_TILE
	mb.add_hip_roof(_at(Vector3(0, 3.16, zc)), Vector3(5.75, 1.45, 2.75), col)
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(1.7, 3.9, zc - 0.55), Vector3(0.5, 1.7, 0.5), Color(0.62, 0.4, 0.32))
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(1.7, 4.8, zc - 0.55), Vector3(0.62, 0.12, 0.62), STONE.darkened(0.2))
	# Door, porch and name board.
	_door_at(mb, _wall(Vector3(0, 0.3, front), Vector3.BACK), 1.0, 2.0, WOOD_DARK, TRIM, true)
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 0.75, 1.35, front + 0.7), Vector3(0.12, 2.1, 0.12), WOOD_DARK, GND)
	mb.mat = Tex.S_TILE
	mb.add_roof(_at(Vector3(0, 2.42, front + 0.38)), Vector3(1.75, 0.6, 0.85), col)
	_sign(mb, _wall(Vector3(0, 3.62, front - 0.3), Vector3.BACK) * Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3.ZERO), 2.4, 0.55, Color(0.3, 0.2, 0.13), Tex.SIGN_TITLE, WOOD_DARK)
	_sign(mb, _wall(Vector3(0, 4.25, front - 0.62), Vector3.BACK) * Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3.ZERO), 0.55, 0.55, col, Tex.SIGN_FOOD, WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * 1.55, 1.75, front), Vector3.BACK), 0.95, 1.25, TRIM, shut)
		_win(mb, _wall(Vector3(sx * 2.6, 1.75, zc), Vector3(sx, 0, 0)), 0.9, 1.2, TRIM, shut)
	# The terrace.
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 0.1, 1.33), Vector3(5.7, 0.2, 1.3), WOOD.lightened(0.12), GND)
	for sx: float in [-1.0, 1.0]:
		mb.add_railing(Vector3(sx * 2.8, 0.2, 1.93), Vector3(sx * 0.7, 0.2, 1.93), 0.8, WOOD_DARK)
	for k in 2:
		var sx := -1.0 if k == 0 else 1.0
		var tp := Vector3(sx * 1.75, 0.2, 1.3)
		_table(mb, tp)
		_parasol(mb, tp, col.lightened(0.15), 0.95, 2.3)
		_chair(mb, tp + Vector3(-0.6, 0, 0), PI * 0.5)
		_chair(mb, tp + Vector3(0.6, 0, 0), -PI * 0.5)
		_figure(mb, tp + Vector3(0.6, 0.46, 0), -PI * 0.5, k + 2, true)
	_lamp(mb, Vector3(-0.68, 0.2, 1.86), 2.0)


## Picnic Area (4 x 4 m): two picnic tables with a family at one, a shade
## tree, a grill, a blanket on the grass, a bin and a sign.
static func _m_picnic_area(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	for k in 2:
		var c := Vector3(-0.45, 0, -0.95 if k == 0 else 0.95)
		mb.mat = Tex.S_WOOD
		_box(mb, c + Vector3(0, 0.74, 0), Vector3(1.6, 0.07, 0.78), WOOD.lightened(0.12))
		for sx: float in [-1.0, 1.0]:
			mb.add_beam(c + Vector3(sx * 0.6, 0.0, -0.55), c + Vector3(sx * 0.6, 0.72, 0), 0.07, 0.07, WOOD_DARK)
			mb.add_beam(c + Vector3(sx * 0.6, 0.0, 0.55), c + Vector3(sx * 0.6, 0.72, 0), 0.07, 0.07, WOOD_DARK)
			_box(mb, c + Vector3(0, 0.44, sx * 0.62), Vector3(1.6, 0.06, 0.3), WOOD.lightened(0.05))
	# A family at the far table.
	_figure(mb, Vector3(-0.9, 0.47, -1.6), 0.0, 4, true)
	_figure(mb, Vector3(-0.05, 0.47, -1.6), 0.0, 9, true)
	_figure(mb, Vector3(-0.5, 0.47, -0.3), PI, 7, true)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(-0.6, 0.79, -0.95), Vector3(0.3, 0.04, 0.22), Color(0.9, 0.3, 0.2))
	_box(mb, Vector3(-0.2, 0.8, -0.9), Vector3(0.18, 0.06, 0.18), WHITE)
	_tree(mb, Vector3(1.3, 0, 1.25), 4.2)
	# The grill.
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(1.3 + sx * 0.2, 0, -1.4), Vector3(1.3 + sx * 0.1, 0.62, -1.4), 0.04, 0.04, SHADOW)
	_box(mb, Vector3(1.3, 0.72, -1.4), Vector3(0.62, 0.22, 0.4), Color(0.18, 0.18, 0.2))
	mb.add_cylinder(_at(Vector3(1.48, 0.83, -1.48)), 0.04, 0.04, 0.45, 4, SHADOW, false)
	# A blanket, a bin, a sign.
	mb.mat = Tex.S_CANVAS
	mb.add_box(_yaw(Vector3(1.1, 0.015, 0.0), 0.3), Vector3(1.2, 0.03, 0.9), Color(0.82, 0.22, 0.2), GND)
	_bin(mb, Vector3(1.75, 0, -0.5))
	_sign_post(mb, Vector3(-1.8, 0, 1.75), 0.0, 1.0, 0.5, 0.5, PARK_GREEN, Tex.SIGN_SUN)


## Fountain Garden (4 x 4 m): clipped hedges round a paved cross, flower
## beds, and a fountain whose bronze long-necked dinosaur spouts water.
static func _m_garden(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 0.03, 0), Vector3(w * 0.97, 0.06, d * 0.97), Color(0.3, 0.5, 0.22), GND)
	mb.mat = Tex.S_STONE
	var pave := Color(0.82, 0.78, 0.7)
	_box(mb, Vector3(0, 0.05, 0), Vector3(w * 0.97, 0.06, 0.9), pave, GND)
	_box(mb, Vector3(0, 0.05, 0), Vector3(0.9, 0.06, d * 0.97), pave, GND)
	# Hedges round the edge, broken by the paths.
	mb.mat = Tex.S_LEAF
	for k in 4:
		var a := k * PI * 0.5
		var out := Vector3(sin(a), 0, cos(a))
		var along := Vector3(cos(a), 0, -sin(a))
		for s: float in [-1.0, 1.0]:
			var p := out * 1.72 + along * s * 1.2 + Vector3(0, 0.3, 0)
			mb.add_box(Transform3D(Basis(Vector3.UP, a), p), Vector3(1.3, 0.55, 0.4), LEAF.darkened(0.1), GND)
	# Flower beds in the quarters.
	var petals: Array[Color] = [col, Color(0.95, 0.85, 0.3), Color(0.96, 0.96, 0.95), Color(0.85, 0.3, 0.25)]
	for q in 4:
		var c := Vector3(1.0 if q % 2 == 0 else -1.0, 0, 1.0 if q < 2 else -1.0) * 0.98
		mb.mat = Tex.S_LEAF
		mb.add_box(_at(c + Vector3(0, 0.14, 0)), Vector3(0.9, 0.2, 0.9), LEAF.lightened(0.05), GND)
		mb.mat = Tex.S_PLAIN
		for k in 5:
			var b := q * 1.3 + k * 1.26
			var r := 0.14 + 0.18 * (k % 2)
			mb.add_sphere(_at(c + Vector3(cos(b) * r, 0.27, sin(b) * r)), Vector3(0.11, 0.08, 0.11), 4, 2, petals[(q + k) % 4])
	# The fountain.
	var stone := Color(0.8, 0.78, 0.72)
	mb.mat = Tex.S_STONE
	mb.add_cylinder(_at(Vector3(0, 0.06, 0)), 0.98, 0.95, 0.4, 10, stone)
	mb.mat = Tex.S_GLASS
	mb.add_cylinder(_at(Vector3(0, 0.4, 0)), 0.84, 0.84, 0.04, 10, Color(0.4, 0.66, 0.85))
	mb.mat = Tex.S_STONE
	mb.add_cylinder(_at(Vector3(0, 0.4, 0)), 0.32, 0.26, 0.55, 8, stone)
	var bronze := Color(0.36, 0.55, 0.48)
	mb.mat = Tex.S_METAL
	mb.add_sphere(_at(Vector3(0, 1.12, -0.08)), Vector3(0.24, 0.2, 0.36), 7, 4, bronze)
	mb.add_beam(Vector3(0, 1.2, 0.18), Vector3(0, 1.62, 0.32), 0.1, 0.1, bronze)
	mb.add_sphere(_at(Vector3(0, 1.68, 0.38)), Vector3(0.07, 0.07, 0.11), 5, 3, bronze)
	mb.add_beam(Vector3(0, 1.08, -0.38), Vector3(0.16, 0.98, -0.66), 0.08, 0.07, bronze)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 0.13, 0.98, -0.08 + sz * 0.18), Vector3(0.08, 0.2, 0.08), bronze)
	_bench(mb, Vector3(-1.0, 0.06, -1.25), PI * 0.25)
	_bench(mb, Vector3(1.0, 0.06, -1.25), -PI * 0.25)
	for sx: float in [-1.0, 1.0]:
		_lamp(mb, Vector3(sx * 0.6, 0.06, 1.75), 2.4)


## Fossil Museum (6 x 6 m): a sandstone hall on a podium with front steps, a
## columned portico under a pediment, a frieze with its name, banners, a
## copper dome and a theropod skeleton on a plinth outside.
static func _m_fossil_museum(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.9
	var hall_front := zc + 1.7
	var pale := SAND.lightened(0.12)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.3, -0.45), Vector3(5.6, 0.6, 4.7), SAND.darkened(0.15), GND)
	_box(mb, Vector3(0, 0.62, -0.45), Vector3(5.7, 0.08, 4.8), SAND.darkened(0.05))
	mb.add_steps(_at(Vector3(0, 0, 2.75)), 3.0, 3, 0.2, 0.3, SAND.darkened(0.1))
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(0, 2.33, zc), Vector3(4.8, 3.4, 3.4), SAND, GND)
	# Pilasters on the sides.
	mb.mat = Tex.S_STONE
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			_box(mb, Vector3(sx * 2.42, 2.33, zc - 1.6 + k * 1.6), Vector3(0.1, 3.4, 0.3), pale, GND)
	# The portico.
	for i in 4:
		var cp := Vector3(-1.8 + i * 1.2, 0.66, 1.55)
		mb.add_box(_at(cp + Vector3(0, 0.1, 0)), Vector3(0.56, 0.2, 0.56), pale, GND)
		mb.add_cylinder(_at(cp + Vector3(0, 0.2, 0)), 0.22, 0.18, 2.7, 10, pale, false)
		mb.add_box(_at(cp + Vector3(0, 2.98, 0)), Vector3(0.52, 0.16, 0.52), pale)
	_box(mb, Vector3(0, 3.86, 0.95), Vector3(4.9, 0.5, 1.5), pale)
	_sign(mb, _wall(Vector3(0, 3.86, 1.7), Vector3.BACK), 3.4, 0.3, Color(0.42, 0.32, 0.24), Tex.SIGN_TITLE, SAND.darkened(0.25))
	mb.mat = Tex.S_TILE
	mb.add_roof(_at(Vector3(0, 4.1, -0.42)), Vector3(5.2, 1.25, 4.3), Color(0.6, 0.45, 0.36))
	# The pediment's face, and a medallion in it.
	mb.mat = Tex.S_STONE
	mb.tri(Vector3(-2.35, 4.16, 1.8), Vector3(2.35, 4.16, 1.8), Vector3(0, 5.25, 1.8), pale.darkened(0.05), Vector3.BACK)
	_sign(mb, _wall(Vector3(0, 4.55, 1.8), Vector3.BACK), 0.5, 0.5, col.darkened(0.35), Tex.SIGN_BONE, pale)
	# The doors, windows either side, and banners.
	_door_at(mb, _wall(Vector3(0, 0.66, hall_front), Vector3.BACK), 1.4, 2.3, Color(0.36, 0.22, 0.14), pale)
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * 1.45, 2.0, hall_front), Vector3.BACK), 0.75, 1.5, pale)
		_sign(mb, _wall(Vector3(sx * 0.6, 2.95, hall_front + 0.08), Vector3.BACK), 0.34, 0.9, Color(0.68, 0.2, 0.16), Tex.SIGN_DINO if sx < 0.0 else Tex.SIGN_BONE, Color(0.85, 0.72, 0.3))
		for k in 3:
			_win(mb, _wall(Vector3(sx * 2.4, 2.3, zc - 1.25 + k * 1.15), Vector3(sx, 0, 0)), 0.6, 1.6, pale)
	for k in 2:
		_win(mb, _wall(Vector3(-1.0 + k * 2.0, 2.3, zc - 1.7), Vector3.FORWARD), 0.7, 1.6, pale)
	# The dome over the back of the hall.
	mb.mat = Tex.S_STONE
	mb.add_cylinder(_at(Vector3(0, 4.9, -1.75)), 0.78, 0.78, 0.55, 10, pale, false)
	mb.mat = Tex.S_METAL
	mb.add_dome(_at(Vector3(0, 5.45, -1.75)), Vector3(0.86, 0.75, 0.86), 10, 4, Color(0.36, 0.58, 0.5))
	mb.add_cylinder(_at(Vector3(0, 6.15, -1.75)), 0.06, 0.0, 0.45, 4, Color(0.85, 0.72, 0.3))
	# The skeleton on its plinth, front left.
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(-2.1, 0.2, 2.35), Vector3(1.5, 0.4, 1.1), SAND.darkened(0.2), GND)
	mb.mat = Tex.S_PLAIN
	var bone := Color(0.95, 0.92, 0.84)
	var hip := Vector3(-2.25, 1.45, 2.35)
	var neck := Vector3(-1.62, 1.78, 2.35)
	mb.add_beam(hip, Vector3(-1.85, 1.62, 2.35), 0.1, 0.12, bone)
	mb.add_beam(Vector3(-1.85, 1.62, 2.35), neck, 0.09, 0.1, bone)
	mb.add_box(Transform3D(Basis(Vector3.BACK, -0.2), Vector3(-1.45, 1.86, 2.35)), Vector3(0.38, 0.18, 0.16), bone)
	mb.add_box(Transform3D(Basis(Vector3.BACK, 0.15), Vector3(-1.45, 1.73, 2.35)), Vector3(0.32, 0.06, 0.12), bone.darkened(0.1))
	mb.add_beam(hip, Vector3(-2.6, 1.32, 2.35), 0.08, 0.09, bone)
	mb.add_beam(Vector3(-2.6, 1.32, 2.35), Vector3(-2.82, 1.0, 2.35), 0.06, 0.06, bone)
	for k in 4:
		var rx := -2.1 + k * 0.13
		mb.add_box(Transform3D(Basis(Vector3.BACK, 0.25), Vector3(rx, 1.36, 2.35)), Vector3(0.04, 0.42, 0.34), bone)
	for sz: float in [-1.0, 1.0]:
		var knee := Vector3(-2.12, 0.98, 2.35 + sz * 0.12)
		mb.add_beam(hip + Vector3(0, 0, sz * 0.12), knee, 0.07, 0.08, bone)
		mb.add_beam(knee, Vector3(-2.3, 0.42, 2.35 + sz * 0.12), 0.06, 0.06, bone)
		mb.add_beam(Vector3(-1.72, 1.55, 2.35 + sz * 0.08), Vector3(-1.6, 1.4, 2.35 + sz * 0.1), 0.03, 0.03, bone)
	for sx: float in [-1.0, 1.0]:
		_lamp(mb, Vector3(sx * 1.75, 0.0, 2.75), 2.4)
	_planter(mb, Vector3(2.15, 0.0, 2.45), Vector3(1.1, 0.5, 0.8), SAND.darkened(0.2), Color(0.85, 0.3, 0.25))


## Resort Hotel (16 x 12 m): a four-storey main block across the back and
## three-storey wings either side of a pool courtyard, white render under
## terracotta hip roofs, blue shutters and balconies on the courtyard, and a
## canopied entrance with the hotel's name at the front.
static func _m_resort(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var wall := WHITE
	var blue := col
	var storey := 2.5
	var x1 := w * 0.475
	var back := -d * 0.48
	var mid := back + 4.0          # front of the main block
	var wing_w := 4.0
	var wing_front := d * 0.38
	var hx := x1 - wing_w          # inner face of each wing
	var base := 0.3
	# Plinth and courtyard paving.
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.15, 0), Vector3(w * 0.97, 0.3, d * 0.97), STONE, GND)
	_box(mb, Vector3(0, 0.32, (mid + d * 0.48) * 0.5), Vector3(hx * 2.0, 0.05, d * 0.48 - mid), Color(0.88, 0.84, 0.74), GND)
	# Main block and wings: render, floor bands, roofs.
	var main_h := storey * 4.0
	var wing_h := storey * 3.0
	var blocks: Array[Array] = [[Vector3(0, 0, (back + mid) * 0.5), Vector3(x1 * 2.0, main_h, mid - back)]]
	for s: float in [-1.0, 1.0]:
		blocks.append([Vector3(s * (hx + wing_w * 0.5), 0, (mid + wing_front) * 0.5), Vector3(wing_w, wing_h, wing_front - mid)])
	for bl: Array in blocks:
		var c: Vector3 = bl[0]
		var sz: Vector3 = bl[1]
		mb.mat = Tex.S_PLASTER
		_box(mb, c + Vector3(0, base + sz.y * 0.5, 0), sz, wall, GND)
		mb.mat = Tex.S_STONE
		_box(mb, c + Vector3(0, base + 0.45, 0), sz + Vector3(0.08, -sz.y + 0.9, 0.08), STONE.darkened(0.05), GND)
		mb.mat = Tex.S_PLAIN
		for f in range(1, int(sz.y / storey) + 1):
			_box(mb, c + Vector3(0, base + f * storey - 0.05, 0), Vector3(sz.x + 0.12, 0.12, sz.z + 0.12), TRIM.darkened(0.08))
		mb.mat = Tex.S_TILE
		mb.add_hip_roof(_at(c + Vector3(0, base + sz.y + 0.04, 0)), Vector3(sz.x + 0.4, 1.7 if sz.y > 9.0 else 1.4, sz.z + 0.4), TERRA)
	# Windows: blue panels behind each one read as shutters from afar.
	var wins: Array[Transform3D] = []
	for f in 4:
		var y := base + storey * (f + 0.5)
		for k in 8:
			var x := -x1 + (k + 0.5) * x1 / 4.0
			wins.append(_wall(Vector3(x, y, back), Vector3.FORWARD))
			if absf(x) < hx - 0.6 or f == 3:
				wins.append(_wall(Vector3(x, y, mid), Vector3.BACK))
		for s: float in [-1.0, 1.0]:
			for k in 2:
				wins.append(_wall(Vector3(s * x1, y, back + 1.0 + k * 2.0), Vector3(s, 0, 0)))
	for f in 3:
		var y := base + storey * (f + 0.5)
		for s: float in [-1.0, 1.0]:
			for k in 3:
				var z := mid + (k + 0.5) * (wing_front - mid) / 3.0
				wins.append(_wall(Vector3(s * x1, y, z), Vector3(s, 0, 0)))
				wins.append(_wall(Vector3(s * hx, y, z), Vector3(-s, 0, 0)))
			for k in 2:
				wins.append(_wall(Vector3(s * (hx + wing_w * (0.27 + 0.46 * k)), y, wing_front), Vector3.BACK))
	for xf in wins:
		mb.mat = Tex.S_WOOD
		mb.add_panel(xf * _at(Vector3(0, 0, 0.02)), 1.3, 1.2, blue)
		_glazing(mb, xf * _at(Vector3(0, 0, 0.02)), 0.72, 1.15)
	# Balconies on the courtyard faces of the wings.
	for f in range(1, 3):
		var y := base + storey * f + 0.02
		for s: float in [-1.0, 1.0]:
			for k in 3:
				var z := mid + (k + 0.5) * (wing_front - mid) / 3.0
				mb.mat = Tex.S_STONE
				_box(mb, Vector3(s * (hx - 0.4), y, z), Vector3(0.8, 0.1, 1.5), TRIM.darkened(0.05))
				mb.mat = Tex.S_METAL
				_box(mb, Vector3(s * (hx - 0.78), y + 0.5, z), Vector3(0.05, 0.9, 1.5), blue.lightened(0.2), GND)
				_box(mb, Vector3(s * (hx - 0.4), y + 0.95, z + 0.73), Vector3(0.8, 0.05, 0.05), blue.lightened(0.2))
				_box(mb, Vector3(s * (hx - 0.4), y + 0.95, z - 0.73), Vector3(0.8, 0.05, 0.05), blue.lightened(0.2))
	# Rooftop: the name board and the hotel's stars over the courtyard.
	var top := base + main_h + 1.7
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 2.0, top - 0.5, mid - 1.4), Vector3(0.12, 1.5, 0.12), STEEL)
	_sign(mb, _at(Vector3(0, top + 0.45, mid - 1.4)), 5.0, 0.9, blue.darkened(0.25), Tex.SIGN_TITLE, TRIM, true)
	_sign(mb, _at(Vector3(0, top + 1.3, mid - 1.4)), 0.6, 0.6, Color(0.85, 0.65, 0.2), Tex.SIGN_STAR, TRIM, true)
	# The pool, loungers with sunbathers, sunshades and palms.
	var pz := (mid + d * 0.48) * 0.5 - 0.6
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.38, pz), Vector3(hx * 1.3 + 0.6, 0.1, 4.6), Color(0.92, 0.9, 0.84))
	mb.mat = Tex.S_GLASS
	mb.add_panel(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0.44, pz)), hx * 1.3, 4.0, Color(0.32, 0.72, 0.92))
	for k in 4:
		var lx := (k - 1.5) * hx * 0.45
		mb.mat = Tex.S_PLAIN
		mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.15), Vector3(lx, 0.55, mid + 0.9)), Vector3(0.6, 0.12, 1.6), WHITE)
		if k % 2 == 1:
			_figure(mb, Vector3(lx, 0.7, mid + 0.75), PI, k + 5, true)
	for s: float in [-1.0, 1.0]:
		_parasol(mb, Vector3(s * hx * 0.8, 0.35, pz + 2.9), blue, 1.1, 2.3)
		_planter(mb, Vector3(s * (hx - 0.5), 0.35, pz - 1.2), Vector3(0.7, 0.5, 0.7), STONE.darkened(0.1))
		_palm(mb, Vector3(s * (hx - 0.5), 0.85, pz - 1.2), 4.2, 1.0 + s)
	# The entrance canopy across the courtyard's mouth.
	var fz := d * 0.44
	mb.mat = Tex.S_STONE
	for s: float in [-1.0, 1.0]:
		mb.add_cylinder(_at(Vector3(s * hx * 0.75, 0.3, fz)), 0.16, 0.14, 2.9, 8, TRIM, false)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 3.3, fz), Vector3(hx * 1.75, 0.28, 1.7), TRIM.darkened(0.05))
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(0, 3.3, fz + 0.86), Vector3(hx * 1.75, 0.36, 0.06), blue, FLAT)
	_sign(mb, _wall(Vector3(0, 3.85, fz + 0.3), Vector3.BACK), hx * 0.9, 0.55, blue.darkened(0.2), Tex.SIGN_TITLE, TRIM)
	for s: float in [-1.0, 1.0]:
		_planter(mb, Vector3(s * hx * 0.95, 0.3, fz + 0.4), Vector3(0.8, 0.55, 0.8), STONE.darkened(0.1), Color(0.95, 0.4, 0.5))
		_lamp(mb, Vector3(s * (hx + 0.6), 0.3, fz + 0.7), 2.6)


## The old 4 x 3 resort (8 x 6 m; saves from before the big one): a
## three-storey block with balconies at the front and a pool terrace.
static func _m_resort_small(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -d * 0.12
	var bd := d * 0.55
	var front := zc + bd * 0.5
	var bw := w * 0.9
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.2, zc), Vector3(w * 0.93, 0.4, d * 0.58), STONE, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 3.2, zc), Vector3(bw, 5.6, bd), WHITE, GND)
	mb.mat = Tex.S_PLAIN
	for f in range(1, 4):
		_box(mb, Vector3(0, 0.4 + f * 1.85, zc), Vector3(bw + 0.1, 0.1, bd + 0.1), TRIM.darkened(0.08))
	mb.mat = Tex.S_TILE
	mb.add_hip_roof(_at(Vector3(0, 6.0, zc)), Vector3(bw + 0.4, 1.3, bd + 0.4), TERRA)
	for f in 3:
		var wy := 1.35 + f * 1.85
		for k in 6:
			var wx := (k - 2.5) * bw / 6.0
			for out: float in [1.0, -1.0]:
				var xf := _wall(Vector3(wx, wy, zc + out * bd * 0.5), Vector3(0, 0, out))
				mb.mat = Tex.S_WOOD
				mb.add_panel(xf * _at(Vector3(0, 0, 0.02)), 0.85, 0.95, col)
				_glazing(mb, xf * _at(Vector3(0, 0, 0.02)), 0.5, 0.9)
			if f > 0:
				mb.mat = Tex.S_STONE
				_box(mb, Vector3(wx, wy - 0.55, front + 0.3), Vector3(1.0, 0.08, 0.6), TRIM.darkened(0.05))
				mb.mat = Tex.S_METAL
				_box(mb, Vector3(wx, wy - 0.15, front + 0.58), Vector3(1.0, 0.7, 0.04), col.lightened(0.2))
		for sx: float in [-1.0, 1.0]:
			_win(mb, _wall(Vector3(sx * bw * 0.5, wy, zc), Vector3(sx, 0, 0)), 0.8, 0.95, TRIM, col)
	_door_at(mb, _wall(Vector3(0, 0.4, front), Vector3.BACK), 1.3, 1.9, WOOD_DARK, TRIM, true)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 2.45, front + 0.5), Vector3(2.0, 0.14, 1.0), TRIM.darkened(0.05))
	_sign(mb, _wall(Vector3(0, 2.75, front + 0.97), Vector3.BACK), 1.6, 0.36, col.darkened(0.2), Tex.SIGN_TITLE, TRIM)
	# Pool terrace in front.
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.08, d * 0.33), Vector3(w * 0.9, 0.16, d * 0.3), Color(0.85, 0.82, 0.72), GND)
	mb.mat = Tex.S_GLASS
	mb.add_panel(Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(w * 0.14, 0.17, d * 0.33)), w * 0.42, d * 0.2, Color(0.32, 0.72, 0.92))
	_parasol(mb, Vector3(-w * 0.3, 0.16, d * 0.33), col, 0.95, 2.2)
	mb.mat = Tex.S_PLAIN
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.15), Vector3(-w * 0.18, 0.3, d * 0.36)), Vector3(0.55, 0.12, 1.4), WHITE)
	_planter(mb, Vector3(w * 0.43, 0.16, d * 0.42), Vector3(0.5, 0.4, 0.5))
	_palm(mb, Vector3(w * 0.43, 0.5, d * 0.42), 3.6, 2.0)


## Viewing Platform (2 x 2 m): a timber deck on braced stilts with a ladder,
## a railing, a thatched cap and a coin telescope.
static func _m_viewing_platform(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var deck_y := 2.6
	var r := 0.82
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_cylinder(_at(Vector3(sx * r, 0, sz * r)), 0.1, 0.09, deck_y + 2.1, 6, WOOD, false)
		mb.add_beam(Vector3(sx * r, 0.3, -r), Vector3(sx * r, deck_y - 0.2, r), 0.07, 0.07, WOOD_DARK)
		mb.add_beam(Vector3(-r, 0.3, sx * r), Vector3(r, deck_y - 0.2, sx * r), 0.07, 0.07, WOOD_DARK)
	_box(mb, Vector3(0, deck_y, 0), Vector3(w * 0.98, 0.18, d * 0.98), WOOD.lightened(0.15))
	var c: Array[Vector3] = [Vector3(-r, deck_y, -r), Vector3(r, deck_y, -r), Vector3(r, deck_y, r), Vector3(-r, deck_y, r)]
	for i in 4:
		var a := c[i]
		var b := c[(i + 1) % 4]
		if i == 2:
			# The front, left open over the ladder.
			mb.add_railing(a, a.lerp(b, 0.3), 0.95, WOOD_DARK)
			mb.add_railing(a.lerp(b, 0.7), b, 0.95, WOOD_DARK)
		else:
			mb.add_beam(a + Vector3(0, 0.95, 0), b + Vector3(0, 0.95, 0), 0.08, 0.1, WOOD_DARK)
			mb.add_beam(a + Vector3(0, 0.5, 0), b + Vector3(0, 0.5, 0), 0.05, 0.06, WOOD_DARK)
	# Ladder.
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(sx * 0.25, 0, 0.98), Vector3(sx * 0.25, deck_y + 0.9, r + 0.05), 0.06, 0.08, WOOD_DARK)
	for k in 6:
		var t := (k + 0.6) / 7.0
		_box(mb, Vector3(0, t * (deck_y + 0.9), lerpf(0.98, r + 0.05, t)), Vector3(0.5, 0.05, 0.07), WOOD)
	mb.mat = Tex.S_THATCH
	mb.add_hip_roof(_at(Vector3(0, deck_y + 2.05, 0)), Vector3(w * 1.0, 1.0, d * 1.0), THATCH)
	# Coin telescope.
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(-0.35, deck_y + 0.55, -0.4), Vector3(0.08, 0.9, 0.08), STEEL)
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(-0.35, deck_y + 1.1, -0.42)), Vector3(0.34, 0.18, 0.36), col.darkened(0.2))
	_sign(mb, _wall(Vector3(r + 0.1, 1.5, 0), Vector3.RIGHT), 0.45, 0.45, PARK_GREEN, Tex.SIGN_VIEW)


## Viewing Tower (6 x 6 m): tapering braced steel legs, a glass lift shaft,
## a glazed cabin with a balcony at 9 m under a pyramid roof and a flag, and
## a ticket kiosk at the foot.
static func _m_viewing_tower(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var steel := Color(0.4, 0.43, 0.47)
	var deck := 9.0
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.1, 0), Vector3(w * 0.92, 0.2, d * 0.92), STONE.lightened(0.05), GND)
	mb.mat = Tex.S_METAL
	var lo := 2.4
	var hi := 1.75
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * lo, 0.4, sz * lo), Vector3(0.6, 0.4, 0.6), STONE.darkened(0.1), GND)
			mb.add_beam(Vector3(sx * lo, 0.2, sz * lo), Vector3(sx * hi, deck, sz * hi), 0.28, 0.28, steel)
	# Braces: a ring half-way and crosses on each face, two tiers.
	var mid_r := (lo + hi) * 0.5
	var ys: Array[float] = [0.6, deck * 0.5, deck - 0.2]
	var rs: Array[float] = [lerpf(lo, hi, 0.6 / deck), mid_r, lerpf(lo, hi, (deck - 0.2) / deck)]
	for f in 4:
		var a := f * PI * 0.5
		var u := Vector3(cos(a), 0, sin(a))
		var v := Vector3(-sin(a), 0, cos(a))
		mb.add_beam(u * mid_r + v * mid_r + Vector3(0, ys[1], 0), u * mid_r - v * mid_r + Vector3(0, ys[1], 0), 0.12, 0.14, steel.darkened(0.15))
		for t in 2:
			var p0 := u * rs[t] + Vector3(0, ys[t], 0)
			var p1 := u * rs[t + 1] + Vector3(0, ys[t + 1], 0)
			mb.add_beam(p0 + v * rs[t], p1 - v * rs[t + 1], 0.08, 0.08, steel.darkened(0.2))
			mb.add_beam(p0 - v * rs[t], p1 + v * rs[t + 1], 0.08, 0.08, steel.darkened(0.2))
	# Lift shaft and car.
	mb.mat = Tex.S_GLASS
	_box(mb, Vector3(0, deck * 0.5 + 0.1, 0), Vector3(1.4, deck, 1.4), Color(0.55, 0.7, 0.8), GND)
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 0.72, deck * 0.5 + 0.1, sz * 0.72), Vector3(0.1, deck, 0.1), steel, GND)
	_box(mb, Vector3(0, 4.2, 0), Vector3(1.2, 2.1, 1.2), col)
	# The cabin.
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, deck, 0), Vector3(5.3, 0.3, 5.3), STONE.lightened(0.1))
	mb.mat = Tex.S_GLASS
	_box(mb, Vector3(0, deck + 1.3, 0), Vector3(4.0, 2.3, 4.0), Color(0.5, 0.66, 0.78), GND)
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 2.0, deck + 1.3, sz * 2.0), Vector3(0.14, 2.3, 0.14), steel, GND)
		for k in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 2.02, deck + 1.3, k * 0.67), Vector3(0.06, 2.3, 0.06), steel, GND)
			_box(mb, Vector3(k * 0.67, deck + 1.3, sx * 2.02), Vector3(0.06, 2.3, 0.06), steel, GND)
	_box(mb, Vector3(0, deck + 2.6, 0), Vector3(4.3, 0.3, 4.3), col.darkened(0.1))
	# Balcony rail round the deck.
	var e := 2.6
	var c: Array[Vector3] = [Vector3(-e, deck + 0.15, -e), Vector3(e, deck + 0.15, -e), Vector3(e, deck + 0.15, e), Vector3(-e, deck + 0.15, e)]
	for i in 4:
		mb.add_beam(c[i] + Vector3(0, 1.0, 0), c[(i + 1) % 4] + Vector3(0, 1.0, 0), 0.07, 0.07, steel)
		mb.add_beam(c[i] + Vector3(0, 0.5, 0), c[(i + 1) % 4] + Vector3(0, 0.5, 0), 0.04, 0.04, steel)
		_box(mb, c[i] + Vector3(0, 0.5, 0), Vector3(0.07, 1.0, 0.07), steel, GND)
	mb.mat = Tex.S_METAL
	mb.add_hip_roof(_at(Vector3(0, deck + 2.75, 0)), Vector3(5.0, 1.5, 5.0), col)
	_flag(mb, Vector3(0, deck + 4.2, 0), 1.6, Color(0.82, 0.3, 0.18))
	# The kiosk at the foot.
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 1.3, 1.1), Vector3(2.2, 2.2, 0.8), CREAM, GND)
	_door_at(mb, _wall(Vector3(0, 0.2, 1.5), Vector3.BACK), 0.9, 1.85, col.darkened(0.3), TRIM, true)
	mb.add_awning(_at(Vector3(0, 2.3, 1.5)), 2.0, 0.6, 0.3, col)
	_sign(mb, _wall(Vector3(0, 2.75, 1.5), Vector3.BACK), 0.55, 0.55, col.darkened(0.2), Tex.SIGN_VIEW)
	_lamp(mb, Vector3(-1.4, 0.2, 2.6), 2.6)
	_bench(mb, Vector3(1.35, 0.2, 2.35), PI)


## Viewing Dome (6 x 6 m): a glass dome on a concrete ring, steel ribs and a
## ring beam, a crown, lamps and a sign.
static func _m_viewing_dome(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var rr := w * 0.44
	var hgt := 3.0
	mb.mat = Tex.S_CONCRETE
	mb.add_cylinder(_at(Vector3.ZERO), w * 0.48, w * 0.46, 0.6, 16, STONE.lightened(0.05))
	for k in 8:
		var a := (k + 0.5) * TAU / 8.0
		mb.add_box(Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * w * 0.47, 0.55, sin(a) * w * 0.47)), Vector3(0.5, 1.1, 0.4), STONE, GND)
	mb.mat = Tex.S_GLASS
	mb.add_dome(_at(Vector3(0, 0.6, 0)), Vector3(rr, hgt, rr), 14, 5, Color(0.6, 0.76, 0.85))
	mb.mat = Tex.S_METAL
	var rib := Color(0.35, 0.37, 0.4)
	var steps := 4
	for k in 8:
		var a := k * TAU / 8.0
		var dir := Vector3(cos(a), 0, sin(a))
		for i in steps:
			var t0 := PI * 0.5 * i / steps
			var t1 := PI * 0.5 * (i + 1) / steps
			var p0 := dir * cos(t0) * (rr + 0.04) + Vector3(0, 0.6 + sin(t0) * (hgt + 0.04), 0)
			var p1 := dir * cos(t1) * (rr + 0.04) + Vector3(0, 0.6 + sin(t1) * (hgt + 0.04), 0)
			mb.add_beam(p0, p1, 0.1, 0.1, rib)
	var ring_t := PI * 0.2
	for k in 12:
		var a0 := k * TAU / 12.0
		var a1 := (k + 1) * TAU / 12.0
		var y := 0.6 + sin(ring_t) * (hgt + 0.04)
		var r := cos(ring_t) * (rr + 0.04)
		mb.add_beam(Vector3(cos(a0) * r, y, sin(a0) * r), Vector3(cos(a1) * r, y, sin(a1) * r), 0.09, 0.09, rib)
	mb.add_cylinder(_at(Vector3(0, 0.6 + hgt - 0.1, 0)), 0.5, 0.35, 0.3, 8, rib)
	mb.add_cylinder(_at(Vector3(0, 0.6 + hgt + 0.2, 0)), 0.08, 0.0, 0.5, 4, Color(0.85, 0.72, 0.3))
	mb.mat = Tex.S_PLAIN
	for k in 4:
		var a := k * PI * 0.5 + PI * 0.25
		mb.add_sphere(_at(Vector3(cos(a) * w * 0.47, 1.25, sin(a) * w * 0.47)), Vector3(0.14, 0.14, 0.14), 5, 3, GLOW)
	_sign(mb, _wall(Vector3(0, 0.35, w * 0.47 + 0.02), Vector3.BACK), 0.9, 0.36, col.darkened(0.35), Tex.SIGN_TITLE, STONE)


## Dome Entrance (2 x 4 m): stairs down into the tunnel, between low walls
## with glass balustrades, under an arched glass canopy, with a sign.
static func _m_dome_entrance(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.1, -1.55), Vector3(w * 0.9, 0.2, 0.8), STONE, GND)
	_box(mb, Vector3(0, 0.1, 1.82), Vector3(w * 0.9, 0.2, 0.3), STONE, GND)
	# The stairwell: dark, with paler treads stepping down into it.
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 0.03, 0.12), Vector3(1.3, 0.06, 3.1), SHADOW, GND)
	for k in 7:
		_box(mb, Vector3(0, 0.07, 1.5 - k * 0.42), Vector3(1.3, 0.02, 0.16), Color(0.6, 0.58, 0.55).darkened(k * 0.11), GND)
	for sx: float in [-1.0, 1.0]:
		mb.mat = Tex.S_STONE
		_box(mb, Vector3(sx * 0.8, 0.5, 0.12), Vector3(0.3, 1.0, 3.5), STONE.lightened(0.05), GND)
		mb.mat = Tex.S_GLASS
		_box(mb, Vector3(sx * 0.8, 1.4, 0.12), Vector3(0.05, 0.8, 3.4), Color(0.6, 0.76, 0.85))
		mb.mat = Tex.S_METAL
		_box(mb, Vector3(sx * 0.8, 1.82, 0.12), Vector3(0.1, 0.06, 3.5), STEEL)
	# The glass canopy and its arched ribs.
	mb.mat = Tex.S_GLASS
	mb.add_barrel_roof(_at(Vector3(0, 2.4, 0.12)), 1.9, 3.4, 0.6, 6, Color(0.6, 0.76, 0.85), Color(0.6, 0.76, 0.85))
	mb.mat = Tex.S_METAL
	for k in 3:
		var z := 0.12 + (k - 1) * 1.6
		for sx: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 0.9, 2.1, z), Vector3(0.1, 0.6, 0.1), STEEL)
		for i in 4:
			var a0 := PI * i / 4.0
			var a1 := PI * (i + 1) / 4.0
			mb.add_beam(Vector3(cos(a0) * 0.96, 2.4 + sin(a0) * 0.62, z), Vector3(cos(a1) * 0.96, 2.4 + sin(a1) * 0.62, z), 0.08, 0.08, STEEL)
	_sign(mb, _at(Vector3(0, 3.38, 1.75)), 0.55, 0.55, col.darkened(0.35), Tex.SIGN_DOME, STEEL, true)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(0, 3.06, 1.75), Vector3(0.06, 0.12, 0.06), STEEL)


## Storm Shelter (4 x 4 m): a stone-walled pavilion under a deep thatched
## roof with a cupola, benches with guests waiting out the weather, a lantern.
static func _m_shelter(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var e := 1.62
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.1, 0), Vector3(w * 0.95, 0.2, d * 0.95), STONE.darkened(0.05), GND)
	_box(mb, Vector3(0, 0.7, -e), Vector3(3.4, 1.0, 0.3), STONE, GND)
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * e, 0.7, -0.45), Vector3(0.3, 1.0, 2.1), STONE, GND)
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * e, 1.4, sz * e), Vector3(0.24, 2.4, 0.24), WOOD_DARK, GND)
	var c: Array[Vector3] = [Vector3(-e, 2.55, -e), Vector3(e, 2.55, -e), Vector3(e, 2.55, e), Vector3(-e, 2.55, e)]
	for i in 4:
		mb.add_beam(c[i], c[(i + 1) % 4], 0.2, 0.26, WOOD_DARK)
	mb.mat = Tex.S_THATCH
	mb.add_hip_roof(_at(Vector3(0, 2.62, 0)), Vector3(w * 0.99, 1.55, d * 0.99), THATCH)
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 0.4, 4.0, sz * 0.4), Vector3(0.08, 0.5, 0.08), WOOD_DARK)
	mb.mat = Tex.S_THATCH
	mb.add_hip_roof(_at(Vector3(0, 4.22, 0)), Vector3(1.2, 0.6, 1.2), THATCH.darkened(0.08))
	_bench(mb, Vector3(0, 0.2, -1.2), 0.0)
	_bench(mb, Vector3(-1.15, 0.2, 0.1), PI * 0.5)
	_figure(mb, Vector3(0.35, 0.68, -1.15), 0.0, 3, true)
	_figure(mb, Vector3(-1.1, 0.68, 0.4), PI * 0.5, 10, true)
	mb.mat = Tex.S_METAL
	mb.add_beam(Vector3(0, 2.55, 0), Vector3(0, 2.15, 0), 0.03, 0.03, SHADOW)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 2.0, 0), Vector3(0.2, 0.28, 0.2), GLOW)
	_sign(mb, _wall(Vector3(-e, 1.95, e + 0.12), Vector3.BACK), 0.5, 0.5, col, Tex.SIGN_UMBRELLA)


## Safari Tour Station (4 x 4 m): a raised boarding deck under a thatched
## lean-to, a ticket office with a clock, queue rails and a tall jeep sign.
static func _m_tour_station(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var khaki := Color(0.58, 0.6, 0.42)
	var floor_y := 0.4
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.17, 0), Vector3(w * 0.95, 0.34, d * 0.95), STONE, GND)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 0.37, 0), Vector3(w * 0.93, 0.06, d * 0.93), WOOD.lightened(0.1))
	mb.mat = Tex.S_STONE
	mb.add_steps(_at(Vector3(-0.6, 0, 1.98)), 1.1, 2, 0.2, 0.25, STONE.lightened(0.05))
	# The office.
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(-1.0, floor_y + 1.15, -1.1), Vector3(1.7, 2.3, 1.5), khaki, GND)
	_win(mb, _wall(Vector3(-1.0, floor_y + 1.25, -0.35), Vector3.BACK), 0.9, 0.7, TRIM, col.darkened(0.2))
	_door_at(mb, _wall(Vector3(-0.15, floor_y, -1.1), Vector3.RIGHT), 0.75, 1.85, WOOD_DARK)
	_sign(mb, _wall(Vector3(-1.0, floor_y + 2.0, -0.35), Vector3.BACK), 0.36, 0.36, WHITE, Tex.SIGN_CLOCK, WOOD_DARK)
	# Canopy over everything.
	mb.mat = Tex.S_WOOD
	for p: Vector3 in [Vector3(1.75, 0, 1.75), Vector3(-1.75, 0, 1.75), Vector3(1.75, 0, -1.75)]:
		_box(mb, p + Vector3(0, floor_y + 1.25, 0), Vector3(0.16, 2.5, 0.16), WOOD_DARK, GND)
	mb.mat = Tex.S_THATCH
	mb.add_shed_roof(_at(Vector3(0, floor_y + 3.1, 0)), Vector3(w * 0.98, 0.6, d * 0.98), THATCH)
	# Queue rails.
	for k in 2:
		mb.add_railing(Vector3(0.2, floor_y, 0.3 + k * 0.6), Vector3(1.5, floor_y, 0.3 + k * 0.6), 0.9, col.darkened(0.25), 0.04)
	_bench(mb, Vector3(0.9, floor_y, -1.4), 0.0)
	_figure(mb, Vector3(1.0, floor_y, 1.25), PI * 0.6, 6)
	_figure(mb, Vector3(0.5, floor_y, 0.62), PI * 0.5, 11)
	_sign_post(mb, Vector3(1.75, floor_y, 1.75), 0.0, 3.0, 1.1, 0.65, col, Tex.SIGN_JEEP)


## Herbivore Feeder (2 x 2 m): a roofed hay rack on posts, hay spilling over,
## a trough below and bales on the ground.
static func _m_herbivore_feeder(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var hay := Color(0.8, 0.72, 0.38)
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 0.6, 1.4, sz * 0.6), Vector3(0.12, 2.8, 0.12), WOOD_DARK, GND)
	for k in 4:
		var a := k * PI * 0.5
		var out := Vector3(sin(a), 0, cos(a))
		mb.add_box(Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, 0.35), out * 0.55 + Vector3(0, 1.95, 0)), Vector3(1.2, 0.8, 0.06), WOOD)
	mb.mat = Tex.S_THATCH
	mb.add_sphere(_at(Vector3(0, 2.2, 0)), Vector3(0.62, 0.32, 0.62), 7, 4, hay)
	mb.mat = Tex.S_SHINGLE
	mb.add_hip_roof(_at(Vector3(0, 2.82, 0)), Vector3(1.75, 0.75, 1.75), Color(0.42, 0.3, 0.2))
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 0.25, 0), Vector3(1.4, 0.5, 0.6), WOOD.darkened(0.1), GND)
	mb.mat = Tex.S_THATCH
	_box(mb, Vector3(0, 0.5, 0), Vector3(1.3, 0.06, 0.5), Color(0.5, 0.6, 0.25))
	for p: Vector3 in [Vector3(-0.65, 0, 0.75), Vector3(0.7, 0, -0.72)]:
		mb.add_box(_yaw(p + Vector3(0, 0.2, 0), p.x), Vector3(0.6, 0.4, 0.4), hay, GND)


## Livestock Feeder (4 x 4 m): a concrete pad with a yellow and black kerb, a
## cage with a goat in it, a winch gantry over it and a control box.
static func _m_carnivore_feeder(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var metal := Color(0.4, 0.41, 0.44)
	var yellow := Color(0.92, 0.75, 0.15)
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.1, 0), Vector3(w * 0.9, 0.2, d * 0.9), STONE.darkened(0.15), GND)
	mb.mat = Tex.S_PLAIN
	for k in 4:
		var a := k * PI * 0.5
		var out := Vector3(sin(a), 0, cos(a))
		var along := Vector3(cos(a), 0, -sin(a))
		mb.add_box(Transform3D(Basis(Vector3.UP, a), out * 1.72 + Vector3(0, 0.26, 0)), Vector3(3.5, 0.12, 0.2), yellow)
		for i in 4:
			mb.add_box(Transform3D(Basis(Vector3.UP, a), out * 1.72 + along * (-1.3 + i * 0.86) + Vector3(0, 0.27, 0)), Vector3(0.3, 0.13, 0.21), SHADOW)
	# The cage.
	mb.mat = Tex.S_METAL
	var e := 1.1
	for k in 4:
		var a := k * PI * 0.5
		var out := Vector3(sin(a), 0, cos(a))
		var along := Vector3(cos(a), 0, -sin(a))
		for i in 4:
			mb.add_cylinder(_at(out * e + along * (-e + i * e * 2.0 / 3.0) + Vector3(0, 0.2, 0)), 0.05, 0.05, 2.3, 4, metal, false)
		mb.add_beam(out * e - along * e + Vector3(0, 2.5, 0), out * e + along * e + Vector3(0, 2.5, 0), 0.1, 0.1, metal)
		mb.add_beam(out * e - along * e + Vector3(0, 1.3, 0), out * e + along * e + Vector3(0, 1.3, 0), 0.06, 0.06, metal)
	# Gantry and hook.
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 1.55, 1.85, -1.4), Vector3(0.18, 3.5, 0.18), col.darkened(0.1), GND)
	mb.add_beam(Vector3(-1.6, 3.55, -1.4), Vector3(1.6, 3.55, -1.4), 0.2, 0.2, col.darkened(0.1))
	mb.add_beam(Vector3(0, 3.5, -1.4), Vector3(0, 3.5, 0), 0.14, 0.16, col.darkened(0.1))
	mb.add_beam(Vector3(0, 3.45, 0), Vector3(0, 2.7, 0), 0.03, 0.03, SHADOW)
	_box(mb, Vector3(0, 2.62, 0), Vector3(0.16, 0.18, 0.08), SHADOW)
	# Control box and warning sign.
	_box(mb, Vector3(1.55, 0.75, 1.3), Vector3(0.45, 0.9, 0.35), Color(0.5, 0.52, 0.55), GND)
	_sign(mb, _wall(Vector3(1.55, 1.5, 1.48), Vector3.BACK), 0.45, 0.45, yellow, Tex.SIGN_CLAW, SHADOW)
	# The goat.
	mb.mat = Tex.S_PLAIN
	var coat := Color(0.92, 0.9, 0.85)
	mb.add_sphere(_at(Vector3(0, 0.78, 0)), Vector3(0.26, 0.26, 0.48), 7, 5, coat)
	mb.add_sphere(_at(Vector3(0, 1.02, 0.5)), Vector3(0.15, 0.17, 0.2), 6, 4, coat)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 0.14, 0.42, sz * 0.3), Vector3(0.08, 0.45, 0.08), Color(0.3, 0.27, 0.25), GND)
		mb.add_beam(Vector3(sx * 0.06, 1.15, 0.45), Vector3(sx * 0.12, 1.32, 0.32), 0.04, 0.04, Color(0.4, 0.35, 0.28))


## Fossil Lab (4 x 4 m): a white modern lab with a coloured parapet, north-
## light skylights, a satellite dish, vents and a crate of finds outside.
static func _m_fossil_lab(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.2
	var front := zc + 1.5
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.12, 0), Vector3(w * 0.93, 0.24, d * 0.93), STONE, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 1.55, zc), Vector3(3.3, 2.65, 3.0), WHITE, GND)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(0, 3.0, zc), Vector3(3.42, 0.3, 3.12), col.darkened(0.25))
	# North lights: two sawtooth skylights.
	for k in 2:
		var z := zc - 0.75 + k * 1.3
		mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.6), Vector3(0, 3.35, z - 0.2)), Vector3(2.8, 0.08, 0.95), STEEL)
		mb.mat = Tex.S_GLASS
		mb.add_panel(_wall(Vector3(0, 3.3, z + 0.2), Vector3.BACK), 2.7, 0.5, GLASS)
		mb.mat = Tex.S_METAL
	# Front: window band, glazed door, sign.
	_win(mb, _wall(Vector3(-0.6, 1.6, front), Vector3.BACK), 1.6, 0.95, TRIM)
	_door_at(mb, _wall(Vector3(1.05, 0.24, front), Vector3.BACK), 0.8, 1.95, col.darkened(0.3), TRIM, true)
	_sign(mb, _wall(Vector3(-0.6, 2.5, front), Vector3.BACK), 1.6, 0.36, col.darkened(0.35), Tex.SIGN_TEXT, TRIM)
	_sign(mb, _wall(Vector3(1.05, 2.5, front), Vector3.BACK), 0.4, 0.4, col.darkened(0.35), Tex.SIGN_BONE, TRIM)
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * 1.65, 1.7, zc), Vector3(sx, 0, 0)), 1.4, 0.8, TRIM)
	# Dish and vents on the roof.
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(1.1, 3.45, zc - 1.1), Vector3(0.1, 0.6, 0.1), STEEL)
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(1.1, 3.7, zc - 1.1)), 0.05, 0.36, 0.14, 8, Color(0.85, 0.86, 0.86))
	mb.add_beam(Vector3(1.1, 3.75, zc - 1.05), Vector3(1.1, 3.95, zc - 0.85), 0.03, 0.03, STEEL)
	for sx: float in [-1.2, -0.8]:
		mb.add_cylinder(_at(Vector3(sx, 3.1, zc - 1.2)), 0.1, 0.1, 0.6, 6, STEEL)
	# An air conditioner on the side, a crate of fossils outside.
	_box(mb, Vector3(-1.82, 1.0, zc - 0.8), Vector3(0.3, 0.6, 0.7), Color(0.82, 0.83, 0.82))
	_crate(mb, Vector3(-1.4, 0.24, 1.55), 0.6, 0.2)
	mb.mat = Tex.S_PLAIN
	mb.add_beam(Vector3(-1.65, 0.86, 1.5), Vector3(-1.15, 0.95, 1.65), 0.08, 0.08, Color(0.93, 0.9, 0.8))
	mb.add_sphere(_at(Vector3(-1.3, 0.9, 1.45)), Vector3(0.13, 0.1, 0.17), 5, 3, Color(0.93, 0.9, 0.8))
	mb.mat = Tex.S_STONE
	mb.add_box(_yaw(Vector3(-0.6, 0.45, 1.6), 0.5), Vector3(0.5, 0.42, 0.45), Color(0.62, 0.55, 0.45), GND)


## Hatchery (4 x 4 m): a concrete base carrying a great incubator egg in a
## steel cradle, heated by pipes and lamps; a beacon and an egg sign.
static func _m_hatchery(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.8, 0), Vector3(w * 0.9, 1.6, d * 0.9), Color(0.68, 0.7, 0.68), GND)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(0, 1.66, 0), Vector3(w * 0.94, 0.14, d * 0.94), Color(0.42, 0.44, 0.47))
	_box(mb, Vector3(0, 0.12, 0), Vector3(w * 0.92, 0.24, d * 0.92), col.darkened(0.45), GND)
	_door_at(mb, _wall(Vector3(0, 0.0, d * 0.45), Vector3.BACK), 1.0, 1.4, Color(0.28, 0.3, 0.36), TRIM)
	_sign(mb, _wall(Vector3(0, 1.4, d * 0.45 + 0.02), Vector3.BACK), 0.32, 0.18, Color(0.85, 0.65, 0.2), Tex.SIGN_EGG, SHADOW)
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * w * 0.3, 0.95, d * 0.45), Vector3.BACK), 0.6, 0.55, TRIM)
		_win(mb, _wall(Vector3(sx * w * 0.45, 0.95, 0), Vector3(sx, 0, 0)), 1.4, 0.55, TRIM)
	# The egg.
	mb.mat = Tex.S_PLAIN
	mb.add_sphere(_at(Vector3(0, 2.75, 0)), Vector3(w * 0.27, 1.25, w * 0.27), 12, 7, col.lightened(0.15))
	for k in 5:
		var a := k * TAU / 5.0 + 0.3
		mb.add_sphere(_at(Vector3(cos(a) * 1.0, 2.6 + (k % 3) * 0.3, sin(a) * 1.0)), Vector3(0.12, 0.14, 0.12), 4, 2, col.darkened(0.15))
	# Cradle: a collar and ribs.
	mb.mat = Tex.S_METAL
	var steel := Color(0.5, 0.53, 0.57)
	mb.add_cylinder(_at(Vector3(0, 1.75, 0)), 1.25, 1.25, 0.25, 12, steel, false)
	mb.add_cylinder(_at(Vector3(0, 2.4, 0)), 1.12, 1.12, 0.14, 12, steel, false)
	for k in 6:
		var a := k * TAU / 6.0
		var dir := Vector3(cos(a), 0, sin(a))
		mb.add_beam(dir * 1.22 + Vector3(0, 1.75, 0), dir * 1.12 + Vector3(0, 2.9, 0), 0.08, 0.08, steel)
		mb.add_beam(dir * 1.12 + Vector3(0, 2.9, 0), dir * 0.62 + Vector3(0, 3.85, 0), 0.07, 0.07, steel)
	mb.add_cylinder(_at(Vector3(0, 3.82, 0)), 0.66, 0.5, 0.14, 10, steel)
	# Heating pipes and lamps, a beacon.
	for sx: float in [-1.0, 1.0]:
		mb.add_cylinder(_at(Vector3(sx * 1.5, 1.7, -1.4)), 0.08, 0.08, 1.0, 5, col.darkened(0.3), false)
		mb.add_beam(Vector3(sx * 1.5, 2.65, -1.4), Vector3(sx * 0.85, 2.47, -0.75), 0.15, 0.15, col.darkened(0.3))
		mb.mat = Tex.S_PLAIN
		_box(mb, Vector3(sx * 1.05, 3.25, sx * 0.5), Vector3(0.22, 0.14, 0.22), GLOW)
		mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(1.55, 1.73, 1.55)), 0.12, 0.12, 0.2, 6, Color(0.95, 0.5, 0.1))


## Ranger Station (4 x 4 m): a log cabin with a porch, steps and chimney, a
## watchtower with a ladder and radio mast, and a flag.
static func _m_ranger_station(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var cx := -0.65
	var zc := -0.55
	var front := zc + 1.25
	var logs := Color(0.48, 0.35, 0.23)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(cx, 0.15, zc), Vector3(2.5, 0.3, 2.7), STONE, GND)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(cx, 1.35, zc), Vector3(2.3, 2.1, 2.5), logs, GND)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(cx + sx * 1.15, 1.35, zc + sz * 1.25), Vector3(0.2, 2.1, 0.2), logs.darkened(0.2), GND)
	mb.mat = Tex.S_SHINGLE
	mb.add_roof(_at(Vector3(cx, 2.4, zc + 0.15)), Vector3(2.75, 1.15, 3.2), col)
	mb.mat = Tex.S_WOOD
	mb.tri(Vector3(cx - 1.15, 2.4, front), Vector3(cx + 1.15, 2.4, front), Vector3(cx, 3.5, front), logs.lightened(0.05), Vector3.BACK)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(cx - 0.6, 2.9, zc - 0.9), Vector3(0.45, 1.9, 0.45), STONE.darkened(0.1))
	_sign(mb, _wall(Vector3(cx, 2.85, front + 0.01), Vector3.BACK), 0.5, 0.5, col.darkened(0.2), Tex.SIGN_BADGE, WOOD_DARK)
	# Porch.
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(cx, 0.22, front + 0.4), Vector3(2.3, 0.14, 0.8), WOOD.lightened(0.05), GND)
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(cx + sx * 1.05, 1.3, front + 0.72), Vector3(0.12, 2.1, 0.12), WOOD_DARK, GND)
	mb.add_steps(_at(Vector3(cx, 0, front + 1.0)), 0.9, 1, 0.15, 0.2, WOOD)
	_door_at(mb, _wall(Vector3(cx + 0.35, 0.3, front), Vector3.BACK), 0.8, 1.85, WOOD_DARK, TRIM, true)
	_win(mb, _wall(Vector3(cx - 0.55, 1.5, front), Vector3.BACK), 0.6, 0.7, TRIM, col)
	_win(mb, _wall(Vector3(cx - 1.15, 1.5, zc), Vector3.LEFT), 0.8, 0.7, TRIM, col)
	# Watchtower.
	var tx := 1.3
	var tz := -0.6
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_cylinder(_at(Vector3(tx + sx * 0.45, 0, tz + sz * 0.45)), 0.09, 0.08, 5.0, 5, WOOD, false)
		mb.add_beam(Vector3(tx - 0.45, 0.4, tz + sx * 0.45), Vector3(tx + 0.45, 2.4, tz + sx * 0.45), 0.06, 0.06, WOOD_DARK)
		mb.add_beam(Vector3(tx + 0.45, 2.6, tz + sx * 0.45), Vector3(tx - 0.45, 4.6, tz + sx * 0.45), 0.06, 0.06, WOOD_DARK)
	_box(mb, Vector3(tx, 5.0, tz), Vector3(1.4, 0.15, 1.4), WOOD.lightened(0.1))
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(tx + sx * 0.66, 5.45, tz), Vector3(0.06, 0.8, 1.38), WOOD_DARK)
		_box(mb, Vector3(tx, 5.45, tz + sx * 0.66), Vector3(1.38, 0.8, 0.06), WOOD_DARK)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(tx + sx * 0.62, 6.0, tz + sz * 0.62), Vector3(0.07, 1.1, 0.07), WOOD_DARK)
	mb.mat = Tex.S_SHINGLE
	mb.add_hip_roof(_at(Vector3(tx, 6.5, tz)), Vector3(1.75, 0.7, 1.75), col.darkened(0.15))
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(tx + sx * 0.22, 0, tz + 0.75), Vector3(tx + sx * 0.22, 5.1, tz + 0.5), 0.05, 0.06, WOOD_DARK)
	for k in 8:
		var t := (k + 0.5) / 8.5
		_box(mb, Vector3(tx, t * 5.1, lerpf(tz + 0.75, tz + 0.5, t)), Vector3(0.44, 0.04, 0.05), WOOD)
	mb.mat = Tex.S_METAL
	mb.add_beam(Vector3(tx, 7.1, tz), Vector3(tx, 8.3, tz), 0.04, 0.04, STEEL)
	for k in 2:
		mb.add_beam(Vector3(tx - 0.25 + k * 0.05, 7.6 + k * 0.35, tz), Vector3(tx + 0.25 - k * 0.05, 7.6 + k * 0.35, tz), 0.03, 0.03, STEEL)
	_flag(mb, Vector3(1.75, 0, 1.6), 3.8, col.lightened(0.1))


## Cleaning Hut (4 x 4 m): a board shed under a corrugated lean-to, double
## doors, a row of coloured wheelie bins, a broom and mop, a hose reel.
static func _m_cleaning_hut(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.5
	var front := zc + 1.3
	var boards := Color(0.86, 0.9, 0.94)
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.08, 0), Vector3(w * 0.93, 0.16, d * 0.93), STONE, GND)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 1.33, zc), Vector3(3.2, 2.35, 2.6), boards, GND)
	_lean_to_gables(mb, 1.6, zc - 1.3, front, 2.5, 3.05, boards)
	mb.mat = Tex.S_STRIPE
	mb.add_shed_roof(_at(Vector3(0, 3.15, zc)), Vector3(3.5, 0.6, 3.0), col.darkened(0.1))
	for sx: float in [-1.0, 1.0]:
		_door_at(mb, _wall(Vector3(sx * 0.42, 0.16, front), Vector3.BACK), 0.82, 2.0, col.darkened(0.25), TRIM)
		_win(mb, _wall(Vector3(sx * 1.6, 1.55, zc), Vector3(sx, 0, 0)), 0.7, 0.6, TRIM)
	_sign(mb, _wall(Vector3(0, 2.4, front + 0.02), Vector3.BACK), 0.4, 0.4, col, Tex.SIGN_BROOM, TRIM)
	# Wheelie bins.
	var bins: Array[Color] = [Color(0.25, 0.55, 0.3), Color(0.25, 0.42, 0.75), Color(0.9, 0.75, 0.2)]
	mb.mat = Tex.S_PLAIN
	for k in 3:
		var p := Vector3(0.75 + k * 0.42, 0.16, 1.3)
		_box(mb, p + Vector3(0, 0.45, 0), Vector3(0.38, 0.9, 0.48), bins[k], GND)
		mb.add_box(Transform3D(Basis(Vector3.RIGHT, -0.12), p + Vector3(0, 0.93, -0.02)), Vector3(0.42, 0.05, 0.52), bins[k].darkened(0.2))
	# Broom and mop against the wall, a hose reel on the side.
	mb.mat = Tex.S_WOOD
	mb.add_beam(Vector3(-1.25, 0.2, front + 0.35), Vector3(-1.15, 1.6, front + 0.06), 0.04, 0.04, WOOD)
	_box(mb, Vector3(-1.25, 0.24, front + 0.36), Vector3(0.36, 0.1, 0.1), SHADOW)
	mb.add_beam(Vector3(-0.95, 0.2, front + 0.32), Vector3(-0.9, 1.55, front + 0.06), 0.04, 0.04, WOOD)
	mb.mat = Tex.S_PLAIN
	mb.add_sphere(_at(Vector3(-0.95, 0.28, front + 0.32)), Vector3(0.14, 0.12, 0.14), 5, 3, WHITE.darkened(0.1))
	mb.mat = Tex.S_METAL
	mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(-1.62, 1.1, zc + 0.6)), 0.3, 0.3, 0.16, 8, Color(0.25, 0.55, 0.3))


## Bus Depot (8 x 4 m): a garage under a curved corrugated roof with two
## roller doors and the bus sign in its gable, an office, a fuel pump.
static func _m_bus_depot(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var hx := -0.9
	var zc := -0.4
	var front := zc + 1.5
	var walls := Color(0.88, 0.87, 0.82)
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.07, 0), Vector3(w * 0.98, 0.14, d * 0.97), STONE.darkened(0.08), GND)
	_box(mb, Vector3(hx, 1.75, zc), Vector3(5.8, 3.2, 3.0), walls, GND)
	mb.mat = Tex.S_STRIPE
	mb.add_barrel_roof(_at(Vector3(hx, 3.35, zc)), 6.1, 3.3, 1.25, 8, col.lightened(0.15), walls)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(hx, 4.62, zc), Vector3(0.5, 0.14, 3.3), STEEL)
	# Roller doors with their frames.
	for k in 2:
		var dx := hx - 1.45 + k * 2.9
		mb.mat = Tex.S_STRIPE
		mb.swap = true
		_box(mb, Vector3(dx, 1.5, front + 0.03), Vector3(2.3, 2.7, 0.06), Color(0.55, 0.58, 0.62), FLAT | GND)
		mb.swap = false
		mb.mat = Tex.S_PLAIN
		_box(mb, Vector3(dx, 2.93, front + 0.06), Vector3(2.6, 0.2, 0.12), col, FLAT)
		for sx: float in [-1.0, 1.0]:
			_box(mb, Vector3(dx + sx * 1.22, 1.5, front + 0.06), Vector3(0.16, 2.7, 0.12), col, FLAT | GND)
	_sign(mb, _wall(Vector3(hx, 3.95, front + 0.01), Vector3.BACK), 0.8, 0.8, col, Tex.SIGN_BUS, TRIM)
	_sign(mb, _wall(Vector3(hx, 3.25, front + 0.12), Vector3.BACK), 3.6, 0.36, col.darkened(0.25), Tex.SIGN_TITLE, TRIM)
	# The office.
	var ox := 2.95
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(ox, 1.45, zc - 0.25), Vector3(1.8, 2.6, 2.5), CREAM, GND)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(ox, 2.82, zc - 0.15), Vector3(2.0, 0.16, 2.8), col.darkened(0.2))
	_door_at(mb, _wall(Vector3(ox + 0.35, 0.14, zc + 1.0), Vector3.BACK), 0.75, 1.9, col.darkened(0.3), TRIM, true)
	_win(mb, _wall(Vector3(ox - 0.4, 1.55, zc + 1.0), Vector3.BACK), 0.55, 0.8, TRIM)
	_win(mb, _wall(Vector3(ox + 0.9, 1.55, zc - 0.25), Vector3.RIGHT), 1.2, 0.8, TRIM)
	# Fuel pump, bollards, lamp.
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(3.35, 0.75, 1.55), Vector3(0.45, 1.2, 0.32), Color(0.85, 0.25, 0.2), GND)
	_box(mb, Vector3(3.35, 1.1, 1.72), Vector3(0.3, 0.25, 0.02), WHITE)
	mb.mat = Tex.S_METAL
	for x: float in [2.55, -3.75]:
		mb.add_cylinder(_at(Vector3(x, 0.14, 1.75)), 0.1, 0.1, 0.8, 6, Color(0.9, 0.75, 0.2))
	_lamp(mb, Vector3(1.9, 0.14, 1.75), 3.0)


## Bus Stop (4 x 2 m): a shelter with a curved roof, glass back with a
## poster, a bench with someone waiting, a timetable, the stop sign, a bin.
static func _m_bus_stop(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.07, -0.1), Vector3(w * 0.97, 0.14, d * 0.8), Color(0.62, 0.61, 0.58), GND)
	_box(mb, Vector3(0, 0.08, 0.85), Vector3(w * 0.97, 0.16, 0.25), STONE.lightened(0.1), GND)
	mb.mat = Tex.S_METAL
	var post := Color(0.25, 0.27, 0.3)
	for sx: float in [-1.0, 1.0]:
		for z: float in [-0.75, 0.25]:
			_box(mb, Vector3(sx * 1.3, 1.25, z), Vector3(0.08, 2.25, 0.08), post, GND)
	mb.add_barrel_roof(_yaw(Vector3(0, 2.32, -0.25), PI * 0.5), 1.45, 2.9, 0.22, 6, col, col.darkened(0.1))
	mb.mat = Tex.S_GLASS
	_box(mb, Vector3(0, 1.2, -0.76), Vector3(2.55, 1.7, 0.04), Color(0.55, 0.7, 0.8))
	_box(mb, Vector3(-1.31, 1.2, -0.25), Vector3(0.04, 1.7, 0.95), Color(0.55, 0.7, 0.8))
	_sign(mb, _wall(Vector3(0.75, 1.3, -0.72), Vector3.BACK), 0.75, 1.05, PARK_GREEN, Tex.SIGN_DINO, post)
	_sign(mb, _wall(Vector3(-1.32, 1.4, 0.26), Vector3.BACK), 0.4, 0.55, WHITE, Tex.SIGN_NOTICE, post)
	_bench(mb, Vector3(-0.35, 0.14, -0.5), 0.0, Color(0.6, 0.45, 0.3))
	_figure(mb, Vector3(-0.6, 0.6, -0.44), 0.0, 8, true)
	# The stop sign.
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(1.72, 0.14, 0.75)), 0.04, 0.04, 2.7, 5, Color(0.7, 0.72, 0.74), false)
	_sign(mb, _at(Vector3(1.72, 2.6, 0.75)), 0.5, 0.5, col, Tex.SIGN_BUS, post, true)
	_bin(mb, Vector3(-1.7, 0.14, 0.6))


## Maintenance Workshop (6 x 4 m): brick and metal-clad shop under a lean-to
## with a skylight, a big roller door, a jib crane, drums and crates.
static func _m_maintenance(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var cx := -0.6
	var zc := -0.5
	var front := zc + 1.38
	var clad := Color(0.6, 0.64, 0.68)
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.07, 0), Vector3(w * 0.97, 0.14, d * 0.95), STONE.darkened(0.1), GND)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(cx, 1.77, zc), Vector3(4.4, 3.25, 2.75), clad, GND)
	_lean_to_gables(mb, 2.2, zc - 1.375, front, 3.4, 3.95, clad, cx)
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(cx, 0.65, zc), Vector3(4.46, 1.0, 2.81), Color(0.62, 0.38, 0.3), GND)
	mb.mat = Tex.S_STRIPE
	mb.add_shed_roof(_at(Vector3(cx, 4.05, zc)), Vector3(4.8, 0.6, 3.1), STEEL.lightened(0.15))
	mb.mat = Tex.S_GLASS
	mb.add_box(Transform3D(Basis(Vector3.RIGHT, atan2(0.6, 3.1)), Vector3(cx + 0.6, 3.84, zc - 0.2)), Vector3(1.0, 0.04, 1.6), GLASS)
	# Roller door, side door, signs.
	mb.mat = Tex.S_STRIPE
	mb.swap = true
	_box(mb, Vector3(cx - 0.75, 1.5, front + 0.03), Vector3(2.4, 2.7, 0.06), Color(0.5, 0.53, 0.56), FLAT | GND)
	mb.swap = false
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(cx - 0.75, 2.93, front + 0.06), Vector3(2.7, 0.2, 0.12), col, FLAT)
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(cx - 0.75 + sx * 1.28, 1.5, front + 0.06), Vector3(0.16, 2.7, 0.12), col, FLAT | GND)
	_door_at(mb, _wall(Vector3(cx + 1.4, 0.14, front), Vector3.BACK), 0.8, 1.95, Color(0.3, 0.32, 0.38), TRIM)
	_sign(mb, _wall(Vector3(cx + 1.4, 2.55, front), Vector3.BACK), 0.55, 0.55, col, Tex.SIGN_WRENCH, TRIM)
	_sign(mb, _wall(Vector3(cx - 0.75, 3.25, front), Vector3.BACK), 2.4, 0.32, col.darkened(0.3), Tex.SIGN_TEXT, TRIM)
	_win(mb, _wall(Vector3(cx - 2.2, 2.0, zc), Vector3.LEFT), 1.4, 0.7, TRIM)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(cx - 1.3, 3.75, zc - 0.7)), 0.28, 0.28, 0.35, 8, STEEL)
	# Jib crane.
	var jx := 2.35
	_box(mb, Vector3(jx, 1.85, -1.3), Vector3(0.24, 3.4, 0.24), col, GND)
	mb.add_beam(Vector3(jx, 3.45, -1.55), Vector3(jx, 3.45, 0.9), 0.16, 0.2, col)
	mb.add_beam(Vector3(jx, 2.6, -1.3), Vector3(jx, 3.35, -0.5), 0.08, 0.08, col.darkened(0.2))
	_box(mb, Vector3(jx, 3.45, -1.62), Vector3(0.36, 0.4, 0.3), SHADOW)
	mb.add_beam(Vector3(jx, 3.35, 0.7), Vector3(jx, 2.1, 0.7), 0.03, 0.03, SHADOW)
	_box(mb, Vector3(jx, 2.0, 0.7), Vector3(0.12, 0.2, 0.06), SHADOW)
	# Drums and crates.
	_drum(mb, Vector3(2.1, 0.14, 1.45), Color(0.2, 0.38, 0.7))
	_drum(mb, Vector3(2.65, 0.14, 1.3), Color(0.75, 0.22, 0.18))
	_drum(mb, Vector3(2.65, 0.14, 0.7), Color(0.2, 0.38, 0.7))
	_crate(mb, Vector3(-2.45, 0.14, 1.45), 0.7, 0.1)
	_crate(mb, Vector3(-2.45, 0.84, 1.45), 0.5, -0.2)
	_crate(mb, Vector3(-1.75, 0.14, 1.55), 0.5, 0.4)

## First Aid Clinic (6 x 4 m): a white single-storey clinic with a green
## plinth, a flat roof and parapet, a canopy over glazed double doors, the
## green first-aid cross over the door and on a lit box on the roof, a bench
## and a planter.
static func _m_first_aid(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.35
	var depth := 2.9
	var front := zc + depth * 0.5
	var white := Color(0.95, 0.95, 0.93)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.1, 0), Vector3(w * 0.94, 0.2, d * 0.9), STONE, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 1.55, zc), Vector3(4.8, 2.7, depth), white, GND)
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(0, 0.5, zc), Vector3(4.86, 0.6, depth + 0.06), col, GND)
	# Flat roof with a parapet.
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 3.0, zc), Vector3(5.0, 0.22, depth + 0.2), white.darkened(0.06))
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 3.13, zc), Vector3(5.04, 0.06, depth + 0.24), col.darkened(0.2))
	# Glazed doors under a canopy on two posts.
	_door_at(mb, _wall(Vector3(0, 0.2, front), Vector3.BACK), 1.3, 2.05, col.darkened(0.25), TRIM, true)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(0, 2.55, front + 0.75), Vector3(2.4, 0.12, 1.5), white.darkened(0.1))
	for sx: float in [-1.0, 1.0]:
		mb.add_cylinder(_at(Vector3(sx * 1.05, 0.2, front + 1.35)), 0.06, 0.06, 2.3, 6, STEEL)
	_sign(mb, _wall(Vector3(0, 2.8, front + 1.5), Vector3.BACK), 0.5, 0.36, col, Tex.SIGN_CROSS, white)
	# Windows either side of the door, one on each end.
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * 1.6, 1.7, front), Vector3.BACK), 0.95, 1.0, TRIM)
		_win(mb, _wall(Vector3(sx * 2.4, 1.7, zc), Vector3(sx, 0, 0)), 0.9, 0.9, TRIM)
	# The cross on a box on the roof, lit, facing both ways.
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(1.4, 3.35, zc), Vector3(0.12, 0.45, 0.12), STEEL)
	_sign(mb, _wall(Vector3(1.4, 3.95, zc), Vector3.BACK), 0.8, 0.8, col, Tex.SIGN_CROSS, white, true)
	# A vent and an air-conditioning unit on the roof.
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(-1.3, 3.35, zc - 0.4), Vector3(0.9, 0.5, 0.7), Color(0.75, 0.76, 0.78))
	mb.add_cylinder(_at(Vector3(-0.3, 3.1, zc - 0.6)), 0.14, 0.14, 0.5, 6, STEEL)
	_bench(mb, Vector3(-2.1, 0.2, front + 1.2), PI)
	_planter(mb, Vector3(2.15, 0.2, front + 1.25), Vector3(1.0, 0.42, 0.6), STONE.darkened(0.12), Color(0.9, 0.3, 0.35))


## Emergency Helipad (8 x 8 m): a raised concrete pad with a yellow touchdown
## ring and a white H, edge lights all round, a windsock on a pole and a
## striped fuel cabinet in the corner. The helicopter parks in the middle.
static func _m_helipad(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var top := 0.3
	var concrete := Color(0.6, 0.6, 0.58)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, top * 0.5, 0), Vector3(w * 0.96, top, d * 0.96), concrete, GND)
	_box(mb, Vector3(0, top + 0.01, 0), Vector3(w * 0.86, 0.02, d * 0.86), concrete.darkened(0.12), GND)
	mb.mat = Tex.S_PLAIN
	mb.add_ring(Vector3(0, top + 0.03, 0), 2.55, 2.85, 24, Color(0.95, 0.8, 0.15))
	var white := Color(0.95, 0.95, 0.93)
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 0.75, top + 0.035, 0), Vector3(0.32, 0.02, 2.4), white, GND)
	_box(mb, Vector3(0, top + 0.035, 0), Vector3(1.2, 0.02, 0.32), white, GND)
	# Edge lights, green on the pad's rim.
	for k in 12:
		var a := TAU * k / 12.0
		var p := Vector3(cos(a), 0, sin(a)) * 3.55
		_box(mb, Vector3(p.x, top + 0.08, p.z), Vector3(0.16, 0.14, 0.16), Color(0.35, 0.95, 0.45), GND)
	# Windsock on a pole in one corner, a fuel cabinet in the opposite one.
	var corner := Vector3(w * 0.5 - 0.35, top, -d * 0.5 + 0.35)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(corner), 0.05, 0.04, 3.4, 5, STEEL)
	mb.mat = Tex.S_STRIPE
	mb.add_cylinder(Transform3D(Basis(Vector3.BACK, -PI * 0.5 + 0.25), corner + Vector3(0.05, 3.25, 0)), 0.24, 0.1, 1.2, 6, col)
	var cab := Vector3(-w * 0.5 + 0.55, top, d * 0.5 - 0.55)
	mb.mat = Tex.S_METAL
	_box(mb, cab + Vector3(0, 0.45, 0), Vector3(0.75, 0.9, 0.6), Color(0.8, 0.2, 0.15), GND)
	mb.mat = Tex.S_STRIPE
	_box(mb, cab + Vector3(0, 0.95, 0), Vector3(0.8, 0.1, 0.65), Color(0.95, 0.8, 0.15))
	# Steps up to the pad on the side guests see.
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.08, d * 0.5 - 0.05), Vector3(1.4, 0.16, 0.3), concrete.lightened(0.05), GND)


## Landscaping Shed (4 x 4 m): a timber potting shed under a shingled gable,
## a lean-to with a mower parked under it, tools on the wall, a wheelbarrow,
## compost bays and a flowering planter.
static func _m_landscaping_shed(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var cx := -0.55
	var zc := -0.55
	var front := zc + 1.1
	var boards := Color(0.6, 0.47, 0.3)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.06, 0), Vector3(w * 0.95, 0.12, d * 0.93), Color(0.6, 0.58, 0.52), GND)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(cx, 1.2, zc), Vector3(2.5, 2.16, 2.2), boards, GND)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(cx + sx * 1.25, 1.2, zc + sz * 1.1), Vector3(0.14, 2.16, 0.14), WOOD_DARK, GND)
	# Gable ends and the shingled roof.
	for sz: float in [-1.0, 1.0]:
		mb.tri(Vector3(cx - 1.25, 2.28, zc + sz * 1.1), Vector3(cx + 1.25, 2.28, zc + sz * 1.1), Vector3(cx, 3.15, zc + sz * 1.1), boards.lightened(0.05), Vector3(0, 0, sz))
	mb.mat = Tex.S_SHINGLE
	mb.add_roof(_at(Vector3(cx, 2.28, zc)), Vector3(3.0, 0.87, 2.6), col.darkened(0.15))
	_door_at(mb, _wall(Vector3(cx + 0.45, 0.12, front), Vector3.BACK), 0.85, 1.85, col.darkened(0.1), TRIM)
	_win(mb, _wall(Vector3(cx - 0.6, 1.4, front), Vector3.BACK), 0.6, 0.6, TRIM, col)
	_win(mb, _wall(Vector3(cx - 1.25, 1.4, zc), Vector3.LEFT), 0.7, 0.6, TRIM)
	_sign(mb, _wall(Vector3(cx, 2.62, front + 0.01), Vector3.BACK), 0.45, 0.45, col, Tex.SIGN_LEAF, WOOD_DARK)
	# Tools hanging on the front wall: a rake and a spade.
	mb.mat = Tex.S_WOOD
	mb.add_beam(Vector3(cx - 1.05, 0.15, front + 0.08), Vector3(cx - 1.0, 1.75, front + 0.06), 0.04, 0.04, WOOD)
	_box(mb, Vector3(cx - 1.0, 1.78, front + 0.08), Vector3(0.42, 0.06, 0.06), STEEL)
	mb.add_beam(Vector3(cx - 0.12, 0.35, front + 0.08), Vector3(cx - 0.1, 1.55, front + 0.06), 0.04, 0.04, WOOD)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(cx - 0.12, 0.25, front + 0.08), Vector3(0.2, 0.26, 0.03), STEEL)
	# The lean-to on the right with the mower under it.
	var lx := 1.35
	mb.mat = Tex.S_WOOD
	for sz: float in [-1.0, 1.0]:
		_box(mb, Vector3(lx + 0.5, 0.95, zc + sz * 1.0), Vector3(0.12, 1.7, 0.12), WOOD_DARK, GND)
	mb.mat = Tex.S_STRIPE
	mb.add_shed_roof(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(lx, 1.95, zc)), Vector3(2.3, 0.35, 1.35), STEEL.lightened(0.1))
	var red := Color(0.78, 0.2, 0.16)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(lx, 0.32, zc + 0.1), Vector3(0.7, 0.24, 1.0), red)
	_box(mb, Vector3(lx, 0.55, zc - 0.15), Vector3(0.42, 0.2, 0.4), Color(0.2, 0.2, 0.21))
	mb.add_beam(Vector3(lx, 0.45, zc + 0.35), Vector3(lx, 0.9, zc + 0.15), 0.05, 0.05, SHADOW)
	_box(mb, Vector3(lx, 0.95, zc + 0.12), Vector3(0.36, 0.05, 0.08), SHADOW)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(lx + sx * 0.38, 0.27, zc + 0.1 + sz * 0.36)), 0.15 if sz < 0.0 else 0.1, 0.15 if sz < 0.0 else 0.1, 0.08, 6, SHADOW)
	# A wheelbarrow of cuttings in front of the lean-to.
	mb.mat = Tex.S_METAL
	var wb := Vector3(1.15, 0.12, 1.25)
	mb.add_cylinder(_at(wb + Vector3(0, 0.3, 0)), 0.32, 0.22, 0.28, 6, PARK_GREEN)
	mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), wb + Vector3(0, 0.14, 0.45)), 0.14, 0.14, 0.06, 6, SHADOW)
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(wb + Vector3(sx * 0.16, 0.36, -0.1), wb + Vector3(sx * 0.22, 0.42, -0.75), 0.04, 0.04, WOOD_DARK)
	mb.mat = Tex.S_LEAF
	mb.add_sphere(_at(wb + Vector3(0, 0.58, 0)), Vector3(0.26, 0.12, 0.26), 5, 2, Color(0.45, 0.6, 0.25))
	# Compost bays at the back right, a planter by the door.
	mb.mat = Tex.S_WOOD
	for k in 2:
		var bx := 0.9 + k * 0.75
		for sx: float in [-1.0, 1.0]:
			_box(mb, Vector3(bx + sx * 0.33, 0.42, 1.55), Vector3(0.05, 0.6, 0.6), WOOD.lightened(0.05), GND)
		_box(mb, Vector3(bx, 0.42, 1.83), Vector3(0.7, 0.6, 0.05), WOOD.lightened(0.05), GND)
	mb.mat = Tex.S_LEAF
	for k in 2:
		mb.add_sphere(_at(Vector3(0.9 + k * 0.75, 0.5, 1.55)), Vector3(0.28, 0.2, 0.26), 5, 2, Color(0.4, 0.32, 0.18) if k == 0 else Color(0.38, 0.52, 0.22))
	_planter(mb, Vector3(-1.55, 0.12, 1.35), Vector3(0.6, 0.4, 0.6), WOOD, Color(0.95, 0.75, 0.25))
	_planter(mb, Vector3(-0.75, 0.12, 1.45), Vector3(0.5, 0.35, 0.5), WOOD, Color(0.85, 0.35, 0.55))


## Guest Services Office (4 x 4 m): a bright little office with a glazed front
## under a canopy, the information sign, a notice board, a comment box and a
## bench for a chat.
static func _m_guest_office(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.45
	var front := zc + 1.15
	mb.mat = Tex.S_TILE
	_box(mb, Vector3(0, 0.07, 0), Vector3(w * 0.95, 0.14, d * 0.93), Color(0.8, 0.76, 0.68), GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 1.45, zc), Vector3(3.4, 2.6, 2.3), CREAM, GND)
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(0, 0.4, zc), Vector3(3.46, 0.52, 2.36), Color(0.6, 0.36, 0.28), GND)
	# A flat roof with a deep coloured fascia, and a canopy over the front.
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 2.86, zc + 0.05), Vector3(3.7, 0.24, 2.65), col)
	_box(mb, Vector3(0, 3.0, zc + 0.05), Vector3(3.5, 0.06, 2.45), col.darkened(0.25))
	mb.mat = Tex.S_CANVAS
	mb.add_awning(_at(Vector3(0, 2.45, front)), 3.2, 0.95, 0.35, col.lightened(0.1))
	# The glazed front: a counter window and a glass door.
	_glazing(mb, _wall(Vector3(-0.6, 1.5, front), Vector3.BACK), 1.6, 1.15)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(-0.6, 0.85, front + 0.18), Vector3(1.7, 0.08, 0.32), WHITE.darkened(0.1))
	_door_at(mb, _wall(Vector3(0.95, 0.14, front), Vector3.BACK), 0.85, 2.0, col.darkened(0.2), TRIM, true)
	_win(mb, _wall(Vector3(1.7, 1.55, zc), Vector3.RIGHT), 0.8, 0.8, TRIM)
	_win(mb, _wall(Vector3(-1.7, 1.55, zc), Vector3.LEFT), 0.8, 0.8, TRIM)
	# The information sign on the roof, both sides.
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 0.3, 3.2, zc), Vector3(0.06, 0.4, 0.06), STEEL)
	_sign(mb, _at(Vector3(0, 3.65, zc)), 0.75, 0.75, col, Tex.SIGN_INFO, WHITE, true)
	# A notice board, a comment box on a post, a bench, planters.
	_sign_post(mb, Vector3(-1.55, 0.14, 1.45), 0.0, 0.9, 0.75, 0.6, Color(0.92, 0.9, 0.84), Tex.SIGN_NOTICE)
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(1.6, 0.14, 1.45)), 0.04, 0.04, 0.9, 5, STEEL, false)
	_box(mb, Vector3(1.6, 1.2, 1.45), Vector3(0.36, 0.42, 0.3), col.darkened(0.1))
	_box(mb, Vector3(1.6, 1.33, 1.61), Vector3(0.2, 0.03, 0.02), SHADOW, FLAT)
	_bench(mb, Vector3(0.3, 0.14, 1.55), PI)
	_planter(mb, Vector3(-0.75, 0.14, 1.6), Vector3(0.45, 0.35, 0.45), STONE, Color(0.95, 0.5, 0.3))

## Park Headquarters (6 x 6 m): a two-storey plastered office under a hipped
## slate roof, with a pillared porch and steps, the park badge over the door,
## a clock in the roof, a flagpole, a bench and planters on the forecourt.
static func _m_park_hq(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var zc := -0.75
	var bw := 4.6
	var bd := 3.3
	var front := zc + bd * 0.5
	var floor_h := 2.45
	var roof := Color(0.32, 0.34, 0.38)
	# Forecourt, plinth, walls and the band between the storeys.
	mb.mat = Tex.S_TILE
	_box(mb, Vector3(0, 0.05, 0.1), Vector3(w * 0.96, 0.1, d * 0.94), Color(0.78, 0.74, 0.66), GND)
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(0, 0.4, zc), Vector3(bw + 0.08, 0.6, bd + 0.08), col, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 0.7 + floor_h, zc), Vector3(bw, floor_h * 2.0, bd), CREAM, GND)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 0.7 + floor_h, zc), Vector3(bw + 0.1, 0.14, bd + 0.1), TRIM)
	_box(mb, Vector3(0, 0.7 + floor_h * 2.0 + 0.08, zc), Vector3(bw + 0.3, 0.16, bd + 0.3), TRIM.darkened(0.08))
	mb.mat = Tex.S_SHINGLE
	var eave := 0.7 + floor_h * 2.0 + 0.16
	mb.add_hip_roof(_at(Vector3(0, eave, zc)), Vector3(bw + 0.5, 1.5, bd + 0.5), roof)
	# A clock in a little gable on the roof's front.
	mb.mat = Tex.S_PLASTER
	mb.tri(Vector3(-0.55, eave, front + 0.25), Vector3(0.55, eave, front + 0.25), Vector3(0, eave + 0.95, front - 0.1), CREAM, Vector3(0, 0.35, 1).normalized())
	_sign(mb, Transform3D(Basis(Vector3.RIGHT, -0.36), Vector3(0, eave + 0.35, front + 0.16)), 0.42, 0.42, WHITE, Tex.SIGN_CLOCK, TRIM)
	# The porch: steps, two pillars, a flat canopy with the park badge.
	mb.mat = Tex.S_STONE
	mb.add_steps(_at(Vector3(0, 0.1, front + 0.95)), 1.7, 3, 0.2, 0.3, STONE.lightened(0.1))
	_box(mb, Vector3(0, 0.4, front + 0.25), Vector3(1.9, 0.6, 0.5), STONE.lightened(0.1), GND)
	mb.mat = Tex.S_PLAIN
	for sx: float in [-1.0, 1.0]:
		mb.add_cylinder(_at(Vector3(sx * 0.78, 0.7, front + 0.35)), 0.11, 0.09, 2.35, 6, WHITE, false)
	_box(mb, Vector3(0, 3.12, front + 0.3), Vector3(2.0, 0.18, 0.75), TRIM)
	_sign(mb, _wall(Vector3(0, 3.5, front + 0.02), Vector3.BACK), 0.6, 0.48, col, Tex.SIGN_BADGE, TRIM)
	_door_at(mb, _wall(Vector3(0, 0.7, front), Vector3.BACK), 1.0, 2.05, col.darkened(0.35), TRIM, true)
	# Windows: two each side of the door, three upstairs; plain glazing round the sides and back.
	for sx: float in [-1.0, 1.0]:
		_win(mb, _wall(Vector3(sx * 1.55, 1.85, front), Vector3.BACK), 0.75, 1.0, TRIM, col.darkened(0.15))
	for k in 3:
		_win(mb, _wall(Vector3((k - 1) * 1.45, 4.25, front), Vector3.BACK), 0.75, 1.0, TRIM)
	for sx: float in [-1.0, 1.0]:
		for y: float in [1.85, 4.25]:
			_glazing(mb, _wall(Vector3(sx * bw * 0.5, y, zc), Vector3(sx, 0, 0)), 1.1, 0.95)
	for k in 2:
		_glazing(mb, _wall(Vector3((k - 0.5) * 2.0, 4.25, zc - bd * 0.5), Vector3.FORWARD), 0.9, 0.95)
	# Forecourt: flagpole, a bench, planters and a lamp.
	_flag(mb, Vector3(-2.35, 0.1, 2.3), 5.2, col.lightened(0.15))
	_bench(mb, Vector3(1.75, 0.1, 2.45), PI)
	_planter(mb, Vector3(-1.2, 0.1, front + 0.5), Vector3(0.5, 0.4, 0.5), STONE, Color(0.95, 0.75, 0.3))
	_planter(mb, Vector3(1.2, 0.1, front + 0.5), Vector3(0.5, 0.4, 0.5), STONE, Color(0.95, 0.75, 0.3))
	_lamp(mb, Vector3(2.55, 0.1, 1.45), 2.6)


## Balloon Ride (8 x 8 m): a round launch pad ringed by a rope fence and
## sandbags, a ticket kiosk, the inflator fan, a windsock and a bench. The
## balloon itself is a Balloon node that stands on the pad between flights.
static func _m_balloon_field(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	# The pad.
	mb.mat = Tex.S_CONCRETE
	mb.add_cylinder(_at(Vector3(0, 0.06, -0.3)), 2.9, 2.8, 0.14, 16, Color(0.78, 0.74, 0.66))
	mb.mat = Tex.S_CANVAS
	mb.add_ring(Vector3(0, 0.21, -0.3), 2.2, 2.45, 16, col)
	mb.add_ring(Vector3(0, 0.21, -0.3), 0.5, 0.75, 10, col)
	# Rope fence round the pad, open to the front.
	mb.mat = Tex.S_WOOD
	var posts: Array[Vector3] = []
	for k in 9:
		var a := PI * 0.5 + PI * 0.28 + k * (PI * 2.0 - PI * 0.56) / 8.0
		posts.append(Vector3(cos(a) * 3.45, 0.06, -0.3 + sin(a) * 3.45))
	for i in posts.size():
		_box(mb, posts[i] + Vector3(0, 0.45, 0), Vector3(0.12, 0.9, 0.12), WOOD_DARK, GND)
		if i > 0:
			mb.add_beam(posts[i - 1] + Vector3(0, 0.75, 0), posts[i] + Vector3(0, 0.75, 0), 0.04, 0.04, CREAM.darkened(0.15))
	# Sandbags round the pad.
	mb.mat = Tex.S_CANVAS
	for k in 7:
		var a := k * TAU / 7.0 + 0.3
		var p := Vector3(cos(a) * 2.6, 0.32, -0.3 + sin(a) * 2.6)
		mb.add_box(Transform3D(Basis(Vector3.UP, a), p), Vector3(0.5, 0.24, 0.32), SAND.darkened(0.12))
	# Ticket kiosk, front left.
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(-hw + 1.1, 1.15, hd - 0.9), Vector3(1.6, 2.2, 1.2), CREAM, GND)
	_door_at(mb, _wall(Vector3(-hw + 1.9, 0.06, hd - 0.9), Vector3.RIGHT), 0.7, 1.8, col.darkened(0.35))
	_win(mb, _wall(Vector3(-hw + 1.1, 1.0, hd - 0.3), Vector3.BACK), 0.8, 0.6)
	mb.mat = Tex.S_METAL
	mb.add_shed_roof(_at(Vector3(-hw + 1.1, 2.25, hd - 0.9)), Vector3(1.9, 0.35, 1.5), col)
	_sign(mb, _wall(Vector3(-hw + 1.1, 1.85, hd - 0.28), Vector3.BACK), 0.5, 0.36, col.darkened(0.2), Tex.SIGN_TICKET)
	# Inflator fan, back right: a drum on a frame.
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(hw - 1.0, 0.25, -hd + 0.9), Vector3(0.9, 0.4, 0.7), STEEL, GND)
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(hw - 1.0, 0.85, -hd + 0.9)), 0.5, 0.5, 0.5, 10, Color(0.85, 0.65, 0.18))
	# Windsock on a pole, back left.
	_box(mb, Vector3(-hw + 0.6, 2.0, -hd + 0.6), Vector3(0.1, 4.0, 0.1), STEEL, GND)
	mb.mat = Tex.S_STRIPE
	mb.add_cylinder(Transform3D(Basis(Vector3.FORWARD, -PI * 0.5 + 0.35), Vector3(-hw + 0.6 + 0.62, 3.65, -hd + 0.6)), 0.24, 0.1, 1.25, 8, Color(0.95, 0.5, 0.15), false)
	# A bench and a lamp by the path, front right.
	_bench(mb, Vector3(hw - 1.2, 0.06, hd - 0.6), PI)
	_lamp(mb, Vector3(hw - 0.4, 0.06, hd - 0.4), 2.6)


## Builds the model centred on the origin, using the unrotated footprint.
## Add a branch here for a new building type (and a _m_ function above).
func _make_mesh() -> ArrayMesh:
	var base: Vector2i = data["size"]
	var w := base.x * Game.CELL
	var d := base.y * Game.CELL
	var col: Color = data.get("color", Color.GRAY)
	var mb := MeshBuilder.new()
	mb.ground_shade = true
	match type:
		"entrance":
			_m_entrance(mb, w, d, col)
		"food_stand":
			_m_food_stand(mb, w, d, col)
		"souvenir_shop":
			_m_souvenir_shop(mb, w, d, col)
		"restroom":
			_m_restroom(mb, w, d, col)
		"first_aid":
			_m_first_aid(mb, w, d, col)
		"helipad":
			_m_helipad(mb, w, d, col)
		"drinks_stand":
			_m_drinks_stand(mb, w, d, col)
		"restaurant":
			_m_restaurant(mb, w, d, col)
		"picnic_area":
			_m_picnic_area(mb, w, d, col)
		"garden":
			_m_garden(mb, w, d, col)
		"fossil_museum":
			_m_fossil_museum(mb, w, d, col)
		"resort":
			_m_resort(mb, w, d, col)
		"resort_small":
			_m_resort_small(mb, w, d, col)
		"viewing_platform":
			_m_viewing_platform(mb, w, d, col)
		"viewing_tower":
			_m_viewing_tower(mb, w, d, col)
		"viewing_dome":
			_m_viewing_dome(mb, w, d, col)
		"dome_entrance":
			_m_dome_entrance(mb, w, d, col)
		"shelter":
			_m_shelter(mb, w, d, col)
		"tour_station":
			_m_tour_station(mb, w, d, col)
		"balloon_field":
			_m_balloon_field(mb, w, d, col)
		"herbivore_feeder":
			_m_herbivore_feeder(mb, w, d, col)
		"carnivore_feeder":
			_m_carnivore_feeder(mb, w, d, col)
		"fossil_lab":
			_m_fossil_lab(mb, w, d, col)
		"hatchery":
			_m_hatchery(mb, w, d, col)
		"ranger_station":
			_m_ranger_station(mb, w, d, col)
		"cleaning_hut":
			_m_cleaning_hut(mb, w, d, col)
		"bus_depot":
			_m_bus_depot(mb, w, d, col)
		"bus_stop":
			_m_bus_stop(mb, w, d, col)
		"maintenance":
			_m_maintenance(mb, w, d, col)
		"landscaping_shed":
			_m_landscaping_shed(mb, w, d, col)
		"guest_office":
			_m_guest_office(mb, w, d, col)
		"park_hq":
			_m_park_hq(mb, w, d, col)
		_:
			mb.mat = Tex.S_PLASTER
			_box(mb, Vector3(0, 1.0, 0), Vector3(w * 0.8, 2.0, d * 0.8), col, GND)
	return mb.commit()
