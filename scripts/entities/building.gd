class_name Building
extends Node3D
## A placed structure occupying a rectangle of cells. Its node origin sits at
## the footprint's minimum corner, on the (flattened) ground. `rot` turns the
## model in quarter turns (and swaps the footprint of non-square buildings).

var type := ""
var data: Dictionary = {}
var food_theme := VenueDesign.DEFAULT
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


## Where guests come and go through an entrance (its front cell).
func gate_cell() -> Vector2i:
	return front_cell(type, origin, rot)


## The cell just outside the middle of a building's front (the side it faces).
static func front_cell(t: String, o: Vector2i, r: int) -> Vector2i:
	var s := footprint(t, r)
	var fronts: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]
	var f := fronts[r % 4]
	var mid := Vector2(o) + Vector2(s) * 0.5
	var p := mid + Vector2(f) * ((s.x if f.x != 0 else s.y) * 0.5 + 0.5)
	return Vector2i(floori(p.x), floori(p.y))


func setup(t: String, o: Vector2i, r := 0, theme_key := VenueDesign.DEFAULT) -> void:
	type = t
	data = Game.BUILDINGS[t]
	food_theme = VenueDesign.resolve(theme_key)
	origin = o
	rot = r % 4
	size = footprint(t, rot)
	price = Game.price_of(t)
	position = Vector3(o.x * Game.CELL, Game.terrain.vh(o.x, o.y), o.y * Game.CELL)
	var mi := MeshInstance3D.new()
	mi.mesh = shared_model()
	mi.position = Vector3(size.x * Game.CELL * 0.5, 0, size.y * Game.CELL * 0.5)
	mi.rotation.y = rot * PI * 0.5
	add_child(mi)
	if Interior.COUNTERS.has(type):
		var spot: Dictionary = Interior.COUNTERS[type]
		var employee := Interior.cast(self)
		var server := Person.single(employee.variant, employee.look)
		server.scale = Vector3(employee.frame, employee.height, employee.frame)
		server.position = spot.at
		server.rotation.y = spot.yaw
		mi.add_child(server)
	if VenueDesign.WAYFINDING.has(type):
		var base: Vector2i = data["size"]
		var plaque := Vector3(-base.x * Game.CELL * 0.43 + 0.80, 1.08, base.y * Game.CELL * 0.45 + 0.05)
		var words := String(data["name"]).to_upper()
		VenueDesign.lettering(mi, words, plaque, minf(0.12, 1.82 / words.length()))
	if VenueDesign.themed(type):
		var height := 2.60 if type == "food_stand" else 3.11
		var face := (float(data["size"].y) * Game.CELL - 1.05) * 0.5 - 0.29
		VenueDesign.lettering(mi, String(VenueDesign.THEMES[food_theme].name).to_upper(), Vector3(0, height, face + 0.27), 0.22)
	elif type == "fossil_museum":
		VenueDesign.lettering(mi, "F O S S I L   M U S E U M", Vector3(0, 2.80, 2.775), 0.29)
	elif type == "resort":
		VenueDesign.lettering(mi, "P A R K   L O D G E", Vector3(0, 2.91, 2.255), 0.34)
	if can_break():
		_broken_sign = MeshInstance3D.new()
		_broken_sign.mesh = _warning_sign()
		_broken_sign.position = mi.position + Vector3.UP * maxf(5.5, mi.mesh.get_aabb().end.y + 0.1)
		_broken_sign.visible = false
		add_child(_broken_sign)
	if data.has("balloon"):
		add_child(Balloon.new())
	Game.set_view_range(self)


func shared_model() -> ArrayMesh:
	var key := type + "/" + food_theme if VenueDesign.themed(type) else type
	if not _models.has(key):
		_models[key] = _make_mesh()
	return _models[key]


## Only the second entrance pays upkeep, including a gatehouse from an older save.
func daily_upkeep() -> int:
	if data.get("kind") == "entrance" and gate_cell() == Game.map.entrance2_cell:
		return Game.SECOND_ENTRANCE_UPKEEP
	return int(data.get("upkeep", 0))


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
	var saved := {"type": type, "x": origin.x, "z": origin.y, "rot": rot, "customers": customers,
		"price": price, "revenue": revenue, "refusals": refusals, "broken": broken}
	if VenueDesign.themed(type):
		saved["food_theme"] = food_theme
	return saved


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
	if VenueDesign.themed(type):
		return "%s (%s)" % [VenueDesign.THEMES[food_theme].name, data["name"]]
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
# Imported landmarks and shops face +Z and are centred on the unrotated
# footprint. Other buildings combine shared world surfaces and a furniture atlas.
# The building mesh is cached across instances, including rotated placements.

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
	mb.add_art("bench", _yaw(p, yaw) * Transform3D(Basis.from_scale(Vector3(1.5, 0.94, 0.52)), Vector3.ZERO), Color.WHITE.lerp(col, 0.22))


## A litter bin with a lid.
static func _bin(mb: MeshBuilder, p: Vector3, col := PARK_GREEN) -> void:
	mb.add_art("bin", _at(p) * Transform3D(Basis.from_scale(Vector3(0.56, 0.94, 0.56)), Vector3.ZERO), Color.WHITE.lerp(col, 0.22))


## A park lamp: a post with a lantern.
static func _lamp(mb: MeshBuilder, p: Vector3, h := 2.8) -> void:
	mb.add_art("lamp", _at(p) * Transform3D(Basis.from_scale(Vector3(0.4, h + 0.4, 0.4)), Vector3.ZERO))


## A box planter with a bush in it, and blooms if `bloom` has alpha.
static func _planter(mb: MeshBuilder, p: Vector3, size: Vector3, box_col := STONE, _bloom := Color(0, 0, 0, 0)) -> void:
	mb.add_art("planter", _at(p) * Transform3D(Basis.from_scale(Vector3(size.x, size.y * 1.8, size.z)), Vector3.ZERO), Color.WHITE.lerp(box_col, 0.22))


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
	mb.add_art("parasol", _at(p) * Transform3D(Basis.from_scale(Vector3(r * 2, h, r * 2)), Vector3.ZERO), Color.WHITE.lerp(col, 0.22))


## A round café table.
static func _table(mb: MeshBuilder, p: Vector3) -> void:
	mb.add_art("table", _at(p) * Transform3D(Basis.from_scale(Vector3(0.84, 0.77, 0.84)), Vector3.ZERO))


## A chair facing local +Z after turning `yaw`.
static func _chair(mb: MeshBuilder, p: Vector3, yaw: float, col := WOOD) -> void:
	var xf := _yaw(p, yaw)
	var keep := mb.mat
	mb.mat = Tex.S_WOOD
	for x: float in [-0.18, 0.18]:
		for z: float in [-0.18, 0.18]:
			var h := 0.89 if z < 0 else 0.42
			mb.add_box(xf * _at(Vector3(x, h * 0.5, z)), Vector3(0.052, h, 0.052), col, GND)
	mb.add_box(xf * _at(Vector3(0, 0.425, 0)), Vector3(0.45, 0.07, 0.45), col.lightened(0.08))
	for h: float in [0.67, 0.85]:
		mb.add_box(xf * _at(Vector3(0, h, -0.18)), Vector3(0.40, 0.09, 0.045), col)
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


## Dome Entrance (2 x 4 m): stairs down into the tunnel, between low walls
## with glass balustrades, under an arched glass canopy, with a sign.
## Welcome Center (10 x 12 m, a park entrance): a tiled forecourt with a
## timber gateway on the gate side (front, +Z) under the park's sign, two
## ticket booths either side of the walk in with turnstiles, and the hall
## behind (information desk, shop) under a terracotta hip roof with a thatched
## porch and flags. Guests come out through the gateway to the gate cell in
## front of it.
static func _m_welcome_center(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var hall_z := -hd + 3.0           # the hall's centre
	var hall_front := hall_z + 2.6
	# Forecourt and the walk in from the hall doors to the gate.
	mb.mat = Tex.S_TILE
	_box(mb, Vector3(0, 0.06, 0), Vector3(w - 0.1, 0.12, d - 0.1), Color(0.82, 0.77, 0.68), GND)
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.13, (hall_front + hd) * 0.5), Vector3(2.6, 0.04, hd - hall_front), Color(0.72, 0.64, 0.52), GND)
	# The hall: plastered walls on a stone plinth, a hip roof of terracotta.
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.45, hall_z), Vector3(w - 0.9, 0.7, 5.3), STONE, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(0, 2.3, hall_z), Vector3(w - 1.0, 3.8, 5.2), CREAM, GND)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 4.25, hall_z), Vector3(w - 0.7, 0.22, 5.5), WOOD_DARK)
	mb.mat = Tex.S_SHINGLE
	mb.add_hip_roof(_at(Vector3(0, 4.36, hall_z)), Vector3(w + 0.1, 2.3, 6.4), TERRA)
	# Its front: tall glazing either side of glazed double doors under a thatched porch.
	_glazing(mb, _wall(Vector3(-2.75, 2.0, hall_front), Vector3.BACK), 2.4, 2.2)
	_glazing(mb, _wall(Vector3(2.75, 2.0, hall_front), Vector3.BACK), 2.4, 2.2)
	_door_at(mb, _wall(Vector3(-0.55, 0.8, hall_front), Vector3.BACK), 1.05, 2.4, WOOD_DARK, TRIM, true)
	_door_at(mb, _wall(Vector3(0.55, 0.8, hall_front), Vector3.BACK), 1.05, 2.4, WOOD_DARK, TRIM, true)
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 1.45, 1.95, hall_front + 1.0), Vector3(0.3, 3.7, 0.3), WOOD, GND)
	_box(mb, Vector3(0, 3.85, hall_front + 0.55), Vector3(3.4, 0.3, 1.4), WOOD_DARK)
	mb.mat = Tex.S_THATCH
	mb.add_hip_roof(_at(Vector3(0, 4.0, hall_front + 0.55)), Vector3(3.8, 1.1, 1.9), THATCH)
	_sign(mb, _wall(Vector3(0, 3.35, hall_front + 0.02), Vector3.BACK), 1.6, 0.5, PARK_GREEN, Tex.SIGN_INFO, WOOD_DARK)
	# Windows down the sides and along the back.
	for sx: float in [-1.0, 1.0]:
		for z: float in [hall_z - 1.3, hall_z + 1.1]:
			_win(mb, _wall(Vector3(sx * (hw - 0.5), 2.3, z), Vector3(sx, 0, 0)), 1.1, 1.4, TRIM)
	for x: float in [-2.6, 0.0, 2.6]:
		_win(mb, _wall(Vector3(x, 2.3, hall_z - 2.6), Vector3.FORWARD), 1.2, 1.4, TRIM)
	# Flags on the roof's front corners.
	for sx: float in [-1.0, 1.0]:
		var base := Vector3(sx * (hw - 0.7), 4.3, hall_front - 0.2)
		mb.mat = Tex.S_METAL
		mb.add_cylinder(_at(base), 0.05, 0.04, 3.2, 5, STEEL, false)
		mb.mat = Tex.S_CANVAS
		_box(mb, base + Vector3(sx * 0.55, 2.75, 0), Vector3(1.0, 0.6, 0.03), col.lightened(0.15) if sx < 0 else PARK_GREEN.lightened(0.1))
	# Ticket booths either side of the walk, windows and awnings facing it.
	for sx: float in [-1.0, 1.0]:
		var bx := sx * 3.1
		var bz := hd - 3.3
		mb.mat = Tex.S_WOOD
		_box(mb, Vector3(bx, 1.35, bz), Vector3(2.6, 2.5, 2.4), WOOD, GND)
		mb.mat = Tex.S_PLAIN
		_box(mb, Vector3(bx, 2.68, bz), Vector3(2.9, 0.16, 2.7), WOOD_DARK)
		mb.mat = Tex.S_THATCH
		mb.add_hip_roof(_at(Vector3(bx, 2.76, bz)), Vector3(3.1, 1.2, 2.9), THATCH)
		var face := Vector3(-sx, 0, 0)
		_glazing(mb, _wall(Vector3(bx - sx * 1.3, 1.55, bz), face), 1.4, 0.9)
		mb.mat = Tex.S_PLAIN
		_box(mb, Vector3(bx - sx * 1.45, 1.05, bz), Vector3(0.3, 0.08, 1.6), WHITE.darkened(0.1))
		mb.add_awning(_wall(Vector3(bx - sx * 1.3, 2.35, bz), face), 1.8, 0.7, 0.3, col.lightened(0.2))
		_sign(mb, _wall(Vector3(bx, 2.0, bz + 1.21), Vector3.BACK), 0.6, 0.42, col.darkened(0.2), Tex.SIGN_TICKET)
		# Turnstiles across the walk beside the booth.
		mb.mat = Tex.S_METAL
		for k in 2:
			_box(mb, Vector3(sx * (0.35 + k * 0.6), 0.55, bz - 0.4), Vector3(0.18, 0.9, 0.5), STEEL, GND)
	# The gateway: two log pillars on stone bases, a double lintel, the park sign.
	var gz := hd - 0.55
	for sx: float in [-1.0, 1.0]:
		mb.mat = Tex.S_STONE
		_box(mb, Vector3(sx * 1.7, 0.45, gz), Vector3(0.9, 0.9, 0.9), STONE, GND)
		mb.mat = Tex.S_WOOD
		mb.add_cylinder(_at(Vector3(sx * 1.7, 0.9, gz)), 0.3, 0.26, 4.6, 8, WOOD)
		_box(mb, Vector3(sx * 1.7, 5.55, gz), Vector3(0.75, 0.2, 0.75), WOOD_DARK)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, 5.1, gz), Vector3(4.6, 0.34, 0.4), WOOD_DARK)
	_box(mb, Vector3(0, 4.2, gz), Vector3(3.4, 0.22, 0.3), WOOD_DARK)
	_sign(mb, _at(Vector3(0, 4.65, gz + 0.05)), 2.6, 0.55, PARK_GREEN, Tex.SIGN_TITLE, WOOD_DARK, true)
	_sign(mb, _at(Vector3(0, 5.95, gz)), 1.0, 0.75, col.darkened(0.25), Tex.SIGN_DINO, WOOD_DARK, true)
	# Palms, planters, lamps and benches on the forecourt.
	for sx: float in [-1.0, 1.0]:
		_palm(mb, Vector3(sx * (hw - 0.8), 0.12, hd - 0.9), 4.6, 0.7 * sx)
		_planter(mb, Vector3(sx * 2.75, 0.12, hd - 0.6), Vector3(0.9, 0.45, 0.6), STONE, Color(0.95, 0.55, 0.3))
		_lamp(mb, Vector3(sx * 1.6, 0.12, hall_front + 2.4), 2.8)
		_bench(mb, Vector3(sx * (hw - 0.9), 0.12, hall_front + 0.9), -sx * PI * 0.5)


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

## R&D Workshop (6 x 4 m): a brick engineering shop under a two-bay sawtooth
## roof with north lights, a glazed drawing office at the front corner, a
## flue, and a test mast with a dish on the yard beside it.
static func _m_rd_workshop(mb: MeshBuilder, w: float, d: float, col: Color) -> void:
	var cx := -0.55
	var zc := -0.35
	var hw := 2.2
	var hd := 1.45
	var front := zc + hd
	var brick := Color(0.66, 0.42, 0.33)
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(0, 0.07, 0), Vector3(w * 0.97, 0.14, d * 0.95), STONE.darkened(0.1), GND)
	mb.mat = Tex.S_BRICK
	_box(mb, Vector3(cx, 1.54, zc), Vector3(hw * 2.0, 2.8, hd * 2.0), brick, GND)
	# Sawtooth roof: two bays, each a slope up to a strip of north-light glass.
	for i in 2:
		var bx := cx - hw * 0.5 + i * hw
		mb.mat = Tex.S_METAL
		for s: float in [-1.0, 1.0]:
			var z := zc + s * hd
			mb.tri(Vector3(bx - hw * 0.5, 2.94, z), Vector3(bx + hw * 0.5, 3.84, z), Vector3(bx + hw * 0.5, 2.94, z), col.lightened(0.35), Vector3(0, 0, s))
		mb.mat = Tex.S_STRIPE
		mb.add_box(Transform3D(Basis(Vector3.BACK, atan2(0.9, hw)), Vector3(bx, 3.42, zc)), Vector3(hw * 1.1, 0.08, hd * 2.0 + 0.2), STEEL.lightened(0.2))
		mb.mat = Tex.S_GLASS
		_box(mb, Vector3(bx + hw * 0.5 - 0.02, 3.4, zc), Vector3(0.06, 0.8, hd * 2.0 - 0.1), GLASS)
	# Front: wide workshop door, the drawing office's windows, signs.
	mb.mat = Tex.S_STRIPE
	mb.swap = true
	_box(mb, Vector3(cx - 0.95, 1.3, front + 0.03), Vector3(1.9, 2.3, 0.06), Color(0.5, 0.53, 0.56), FLAT | GND)
	mb.swap = false
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(cx - 0.95, 2.52, front + 0.06), Vector3(2.2, 0.16, 0.12), col, FLAT)
	_door_at(mb, _wall(Vector3(cx + 0.55, 0.14, front), Vector3.BACK), 0.8, 1.95, col.darkened(0.35), TRIM, true)
	_win(mb, _wall(Vector3(cx + 1.5, 1.6, front), Vector3.BACK), 0.9, 1.0, TRIM)
	_win(mb, _wall(Vector3(cx + hw, 1.6, zc + 0.6), Vector3.RIGHT), 1.2, 1.0, TRIM)
	_win(mb, _wall(Vector3(cx - hw, 1.9, zc), Vector3.LEFT), 1.6, 0.7, TRIM)
	_sign(mb, _wall(Vector3(cx + 0.55, 2.5, front), Vector3.BACK), 0.5, 0.5, col, Tex.SIGN_WRENCH, TRIM)
	_sign(mb, _wall(Vector3(cx + 1.5, 2.5, front), Vector3.BACK), 0.5, 0.5, col, Tex.SIGN_BOLT, TRIM)
	# Flue at the back.
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(cx - 1.6, 2.9, zc - 0.9)), 0.14, 0.14, 1.5, 6, STEEL)
	mb.add_cylinder(_at(Vector3(cx - 1.6, 4.4, zc - 0.9)), 0.2, 0.2, 0.12, 6, SHADOW)
	# Test yard: a lattice mast with a dish, a workbench and crates.
	var mx := 2.35
	var mz := -1.1
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		mb.add_beam(Vector3(mx + c.x * 0.28, 0.14, mz + c.y * 0.28), Vector3(mx + c.x * 0.08, 4.6, mz + c.y * 0.08), 0.06, 0.06, col)
	for y: float in [1.2, 2.3, 3.4]:
		var r := 0.28 - 0.2 * (y - 0.14) / 4.46
		_box(mb, Vector3(mx, y, mz), Vector3(r * 2.0 + 0.06, 0.05, r * 2.0 + 0.06), col.darkened(0.2))
	mb.add_cylinder(Transform3D(Basis(Vector3.RIGHT, 1.1), Vector3(mx, 4.3, mz + 0.22)), 0.06, 0.42, 0.16, 8, TRIM)
	mb.add_cylinder(_at(Vector3(mx, 4.6, mz)), 0.02, 0.02, 0.7, 4, SHADOW, false)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(mx + 0.05, 0.86, 0.75), Vector3(0.7, 0.07, 1.5), WOOD_DARK.lightened(0.2))
	for s: float in [-1.0, 1.0]:
		_box(mb, Vector3(mx + 0.05, 0.5, 0.75 + s * 0.65), Vector3(0.6, 0.72, 0.07), WOOD_DARK, GND)
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(mx + 0.05, 1.02, 0.5), Vector3(0.36, 0.25, 0.42), STEEL.lightened(0.1))
	_drum(mb, Vector3(mx - 0.1, 0.14, 1.72), col)
	_crate(mb, Vector3(-2.55, 0.14, 1.5), 0.6, 0.15)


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


## Helipad (8 x 8 m): a raised concrete pad with a yellow touchdown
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
	if type == "entrance_small":
		return ParkArt.mesh("entrance")
	var base: Vector2i = data["size"]
	var w := base.x * Game.CELL
	var d := base.y * Game.CELL
	var col: Color = data.get("color", Color.GRAY)
	var mb := MeshBuilder.new()
	mb.ground_shade = true
	if VenueDesign.WAYFINDING.has(type):
		VenueDesign.marker(mb, w, d, VenueDesign.WAYFINDING[type])
	match type:
		"fossil_museum":
			VenueDesign.museum(mb)
		"food_stand", "restaurant":
			VenueDesign.food(mb, type == "food_stand", food_theme, w, d)
		"drinks_stand":
			mb.add_art(type, Transform3D.IDENTITY)
		"tour_station", "herbivore_feeder", "carnivore_feeder", "souvenir_shop", "shelter", "fossil_lab", "ranger_station", "park_hq":
			mb.add_art(type, Transform3D.IDENTITY)
		"viewing_dome":
			return RideModels.dome()
		"viewing_platform", "viewing_tower":
			return RideModels.deck(type == "viewing_tower")
		"restroom":
			mb.add_art(type, Transform3D.IDENTITY)
			_sign(mb, _at(Vector3(0, 2.07, 1.60)), 0.54, 0.38, WOOD_DARK, Tex.SIGN_WC)
		"hatchery":
			mb.add_art(type, Transform3D.IDENTITY)
			# A screened rooftop air handler for the incubation room.
			mb.mat = Tex.S_METAL
			_box(mb, Vector3(0, 2.52, 0), Vector3(3.32, 0.13, 3.05), WOOD_DARK)
			_box(mb, Vector3(-0.32, 2.89, -0.30), Vector3(1.40, 0.63, 0.92), STEEL)
			for i in 5:
				_box(mb, Vector3(-0.32, 2.66 + i * 0.10, 0.17), Vector3(1.21, 0.045, 0.055), WOOD_DARK)
			_sign(mb, _at(Vector3(-0.38, 2.12, 1.49)), 0.53, 0.34, WOOD_DARK, Tex.SIGN_EGG)
		"first_aid":
			_m_first_aid(mb, w, d, col)
		"helipad":
			_m_helipad(mb, w, d, col)
		"picnic_area":
			_m_picnic_area(mb, w, d, col)
		"garden":
			_m_garden(mb, w, d, col)
		"resort":
			VenueDesign.resort(mb)
		"resort_small":
			_m_resort_small(mb, w, d, col)
		"dome_entrance":
			_m_dome_entrance(mb, w, d, col)
		"entrance":
			_m_welcome_center(mb, w, d, col)
		"balloon_field":
			_m_balloon_field(mb, w, d, col)
		"cleaning_hut":
			_m_cleaning_hut(mb, w, d, col)
		"bus_depot":
			_m_bus_depot(mb, w, d, col)
		"bus_stop":
			_m_bus_stop(mb, w, d, col)
		"maintenance":
			_m_maintenance(mb, w, d, col)
		"rd_workshop":
			_m_rd_workshop(mb, w, d, col)
		"landscaping_shed":
			_m_landscaping_shed(mb, w, d, col)
		"guest_office":
			_m_guest_office(mb, w, d, col)
		_:
			mb.mat = Tex.S_PLASTER
			_box(mb, Vector3(0, 1.0, 0), Vector3(w * 0.8, 2.0, d * 0.8), col, GND)
	var mesh := mb.commit()
	if VenueDesign.themed(type) or type in ["fossil_museum", "resort"]:
		mesh.surface_set_material(0, Looks.architecture())
	return mesh
