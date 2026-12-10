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
var income_today := 0     # takings since the day began, and over the day before
var income_yesterday := 0
## The books: the last DAYS_KEPT finished days, oldest first, each
## [income, customers, refusals, cost]. `close_day` (Game._end_of_day) adds one.
const DAYS_KEPT := 7
var days: Array = []
var _day_customers := 0   # the all-time counters as the day began
var _day_refusals := 0
var refusals := 0         # guests who wanted it but thought the price too high
## Resort: guests currently booked in.
var occupants: Array[Visitor] = []
## Shops, stands, tours, the museum and the resort can break down; they stop
## working until a mechanic (or a paid contractor) fixes them.
var broken := false
## A Livestock Feeder lets animals out only while this is set (the player's switch).
var feeder_on := true
## The staff character who works here (StaffStory.of): "" not yet chosen, "-" a plain employee. Saved.
var persona := ""
var _server: Node3D
var customers_at_fix := 0
var dome_at := ParkMap.NO_CELL   # a Dome Entrance: the origin of the dome it was built for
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
		# Whoever serves is known only once the building stands in the park (or is loaded).
		_show_server.call_deferred()
		# The server used to be cast here with the shared dice. The cast no longer
		# rolls them, so this roll keeps everything else's luck (and the tests
		# that lean on it, --exhibittest for one) as it was.
		var old := RandomNumberGenerator.new()
		old.seed = hash("%s %d %d %d" % [type, origin.x, origin.y, 0])
		NpcProfile.new([Person.TYPE_POLO, 6, Person.TYPE_POLO, 7][old.randi() % 4])
	elif Interior.has_room(self):
		_settle.call_deferred()
	if type == "dome_entrance":
		# The tunnel to its dome (dug, and dug again, as domes come and go).
		var tunnel := Tunnel.new()
		tunnel.name = "Tunnel"
		tunnel.entrance = self
		add_child(tunnel)
		var within := MeshInstance3D.new()
		within.mesh = RideModels.hut_inside()
		within.transform = mi.transform
		within.layers = Tunnel.LAYER
		within.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(within)
	if can_break():
		_broken_sign = MeshInstance3D.new()
		_broken_sign.mesh = _warning_sign()
		_broken_sign.position = mi.position + Vector3.UP * maxf(5.5, mi.mesh.get_aabb().end.y + 0.1)
		_broken_sign.visible = false
		add_child(_broken_sign)
	if data.has("balloon"):
		add_child(Balloon.new())
	Game.set_view_range(self)


## Whoever works here is chosen as soon as the building stands (StaffStory).
func _settle() -> void:
	StaffStory.of(self)


## The server at an open counter: the building's own person (Interior.cast).
func _show_server() -> void:
	if not Interior.COUNTERS.has(type) or get_child_count() == 0:
		return
	var mi := get_child(0) as MeshInstance3D
	if _server != null:
		_server.queue_free()
	var spot: Dictionary = Interior.COUNTERS[type]
	var employee := Interior.cast(self)
	_server = Person.single(employee.variant, employee.look)
	_server.scale = Vector3(employee.frame, employee.height, employee.frame)
	_server.position = spot.at
	_server.rotation.y = spot.yaw
	mi.add_child(_server)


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


## What it costs to run for a day: upkeep and the wages of those who work
## there (its share of the staff of its kind, or its own "salaries").
func daily_cost() -> int:
	var cost := daily_upkeep()
	var staff := Game.staff
	if staff == null or not staff.pays(self):
		return cost + int(data.get("salaries", 0))
	var kind := String(data.get("kind", ""))
	return cost + roundi(float(staff.employed(kind) * Staff.wage(kind)) / maxf(1.0, Game.count_buildings(kind)))


func customers_today() -> int:
	return customers - _day_customers


func refusals_today() -> int:
	return refusals - _day_refusals


## Ends the day in the books.
func close_day() -> void:
	days.append([income_today, customers_today(), refusals_today(), daily_cost() - Game.rebate_share(self)])
	if days.size() > DAYS_KEPT:
		days = days.slice(days.size() - DAYS_KEPT)
	income_yesterday = income_today
	income_today = 0
	_day_customers = customers
	_day_refusals = refusals


## Income less cost on the finished day `back` days ago (1 = yesterday); 0 if not kept.
func profit(back := 1) -> int:
	if back < 1 or back > days.size():
		return 0
	var row: Array = days[days.size() - back]
	return int(row[0]) - int(row[3])


## Mean of column `col` (0 income, 1 customers, 2 refusals, 3 cost) over the days kept.
func mean(col: int) -> float:
	if days.is_empty():
		return 0.0
	var total := 0.0
	for row: Array in days:
		total += float(row[col])
	return total / days.size()


## Days in a row, counting back from yesterday, that it lost money.
func losing_days() -> int:
	var n := 0
	for back in range(1, days.size() + 1):
		if profit(back) >= 0:
			break
		n += 1
	return n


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
		"price": price, "revenue": revenue, "refusals": refusals, "broken": broken,
		"income": [income_today, income_yesterday],
		"days": days.duplicate(true), "day_start": [_day_customers, _day_refusals], "at_fix": customers_at_fix}
	if VenueDesign.themed(type):
		saved["food_theme"] = food_theme
	if not feeder_on:
		saved["feeder_off"] = true
	if persona != "":
		saved["persona"] = persona
	if dome_at != ParkMap.NO_CELL:
		saved["dome"] = [dome_at.x, dome_at.y]
	return saved


func load_dict(d: Dictionary) -> void:
	persona = String(d.get("persona", ""))
	var dome: Array = d.get("dome", [])
	if dome.size() == 2:
		dome_at = Vector2i(int(dome[0]), int(dome[1]))
	feeder_on = not bool(d.get("feeder_off", false))
	customers = int(d.get("customers", 0))
	price = Game.price_of(type) if Game.type_prices.has(type) else int(d.get("price", price))
	revenue = int(d.get("revenue", 0))
	var inc: Array = d.get("income", [])
	if inc.size() == 2:
		income_today = int(inc[0])
		income_yesterday = int(inc[1])
	days = []
	for row: Array in d.get("days", []):
		if row.size() == 4:
			days.append([int(row[0]), int(row[1]), int(row[2]), int(row[3])])
	var start: Array = d.get("day_start", [])
	_day_customers = int(start[0]) if start.size() == 2 else int(d.get("customers", 0))
	_day_refusals = int(start[1]) if start.size() == 2 else int(d.get("refusals", 0))
	refusals = int(d.get("refusals", 0))
	set_broken(bool(d.get("broken", false)))
	customers_at_fix = clampi(int(d.get("at_fix", customers)), 0, customers)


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
	var open: bool = data.has("walks")
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			if open and is_walk(type, x - origin.x, z - origin.y):
				continue
			out.append(Vector2i(x, z))
	return out


## The Grand Garden (Matt, 2026-12-10: 9 x 9, a footpath from each side to a
## fountain in the middle and a loop round it like a traffic circle) is the one
## building with real footpaths inside its footprint (data `"walks"`): those
## cells are not the building's (`cells()` leaves them out), they are ordinary
## path laid with it (`BuildTool.spawn_building`) and taken up with it. The
## plan is the same whichever way it is turned.
const GRAND := 9          # cells a side
const GRAND_RING := 2     # the loop runs this many cells in from the edge
const GRAND_FOUNTAIN := 0.85   # the fountain model's scale, to leave the corners of its paving for benches
const GRAND_BENCH := 2.3       # metres from the middle to each bench, along both axes

static func is_walk(t: String, x: int, z: int) -> bool:
	if not Game.BUILDINGS[t].has("walks"):
		return false
	var lo := GRAND_RING
	var hi := GRAND - 1 - GRAND_RING
	var mid := GRAND / 2
	if x >= lo and x <= hi and z >= lo and z <= hi:
		return x == lo or x == hi or z == lo or z == hi
	return x == mid or z == mid


## The path cells laid with this building, inside its footprint.
func walk_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if data.has("walks"):
		for z in size.y:
			for x in size.x:
				if is_walk(type, x, z):
					out.append(origin + Vector2i(x, z))
	return out


func center() -> Vector3:
	return position + Vector3(size.x * Game.CELL * 0.5, 0, size.y * Game.CELL * 0.5)


## Whether the ground is left out under this cell of the building: stairs go
## down through it (a Dome Entrance's hut; a Viewing Dome's middle and the
## cell its stairs run under).
func opens_ground(c: Vector2i) -> bool:
	match type:
		"dome_entrance":
			return true
		"viewing_dome":
			var back := Basis(Vector3.UP, rot * PI * 0.5) * Vector3.FORWARD
			var mid := origin + Vector2i(1, 1)
			return c == mid or c == mid + Vector2i(roundi(back.x), roundi(back.z))
	return false


## The Viewing Dome a Dome Entrance leads to: the one it was built for
## (`dome_at`, saved) while that stands, else the nearest within 30 tiles.
func linked_dome() -> Building:
	var best: Building = null
	var best_d := (30.0 * Game.CELL) ** 2
	for b in Game.buildings:
		if b.data.get("kind", "") == "dome":
			var d := center().distance_squared_to(b.center())
			if b.origin == dome_at and d < (30.0 * Game.CELL) ** 2:
				return b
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


## The generated hotel came back with a bare terrace where its reference had a
## pool (the mesh generator dropped the water): a small tiled pool with a
## stone coping on that terrace.
## Places are those of `assets/environment/resort.res`; move them if the model
## is made again.
static func _resort_pool(mb: MeshBuilder) -> void:
	var keep := mb.mat
	var c := Vector3(5.45, 0.56, 4.55)
	var hx := 0.95
	var hz := 0.72
	var rim := 0.16
	mb.mat = Tex.S_STONE
	var stone := Color(0.86, 0.82, 0.72)
	for sx: float in [-1.0, 1.0]:
		mb.add_box(_at(c + Vector3(sx * (hx + rim * 0.5), 0.06, 0)), Vector3(rim, 0.12, (hz + rim) * 2.0), stone)
		mb.add_box(_at(c + Vector3(0, 0.06, sx * (hz + rim * 0.5))), Vector3(hx * 2.0, 0.12, rim), stone)
	mb.mat = Tex.S_TILE
	mb.add_box(_at(c + Vector3(0, 0.04, 0)), Vector3(hx * 2.0, 0.08, hz * 2.0), Color(0.2, 0.68, 0.72))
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


## Fossil Dig Pit (6 x 6 m): a sand pit in a timber kerb, open at the front,
## with a half-buried rib cage, a skull, a long bone and buckets, under a
## shade sail.
static func _m_dig_pit(mb: MeshBuilder) -> void:
	const BONE := Color(0.9, 0.86, 0.74)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 0.07, 0), Vector3(5.2, 0.14, 5.2), SAND.lightened(0.08), GND)
	mb.mat = Tex.S_WOOD
	for s: float in [-1.0, 1.0]:
		_box(mb, Vector3(s * 2.7, 0.17, 0), Vector3(0.24, 0.34, 5.64), WOOD, GND)
		_box(mb, Vector3(s * 1.75, 0.17, 2.7), Vector3(1.9, 0.34, 0.24), WOOD, GND)
	_box(mb, Vector3(0, 0.17, -2.7), Vector3(5.64, 0.34, 0.24), WOOD, GND)
	# The rib cage: arches along a spine, sinking into the sand.
	mb.mat = Tex.S_PLASTER
	for i in 5:
		var z := -1.5 + i * 0.5
		var sink := 0.12 * i
		mb.add_arch(_at(Vector3(-0.9, -sink, z)), 1.3 - i * 0.1, 0.95 - sink * 0.5, 0.1, 0.1, 6, BONE)
	mb.add_beam(Vector3(-0.9, 0.9, -1.6), Vector3(-0.9, 0.3, 0.7), 0.14, 0.14, BONE)
	# The skull and a long bone.
	mb.add_sphere(_at(Vector3(1.1, 0.3, -0.9)), Vector3(0.42, 0.34, 0.6), 8, 5, BONE)
	_box(mb, Vector3(1.1, 0.24, -0.25), Vector3(0.4, 0.22, 0.6), BONE.darkened(0.05))
	mb.add_beam(Vector3(0.5, 0.2, 1.2), Vector3(1.9, 0.2, 0.7), 0.14, 0.12, BONE)
	for e: Vector3 in [Vector3(0.5, 0.2, 1.2), Vector3(1.9, 0.2, 0.7)]:
		mb.add_sphere(_at(e), Vector3(0.16, 0.13, 0.16), 6, 4, BONE)
	# Buckets and a spade.
	mb.mat = Tex.S_PLAIN
	mb.add_cylinder(_at(Vector3(-1.8, 0.14, 1.5)), 0.13, 0.17, 0.26, 8, Color(0.85, 0.25, 0.2))
	mb.add_cylinder(_at(Vector3(0.2, 0.14, 0.1)), 0.13, 0.17, 0.26, 8, Color(0.2, 0.45, 0.75))
	mb.add_beam(Vector3(-1.5, 0.16, 1.9), Vector3(-1.0, 0.4, 1.7), 0.05, 0.05, Color(0.9, 0.7, 0.2))
	# The shade sail on four posts.
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(mb, Vector3(sx * 2.7, 1.5 + (0.25 if sz < 0.0 else 0.0), sz * 2.7), Vector3(0.16, 3.0 + (0.5 if sz < 0.0 else 0.0), 0.16), WOOD_DARK, GND)
	mb.mat = Tex.S_CANVAS
	mb.quad(Vector3(-2.7, 3.4, -2.7), Vector3(2.7, 3.4, -2.7), Vector3(2.7, 2.9, 2.7), Vector3(-2.7, 2.9, 2.7), CREAM, Vector3.UP)
	mb.quad(Vector3(-2.7, 2.89, 2.7), Vector3(2.7, 2.89, 2.7), Vector3(2.7, 3.39, -2.7), Vector3(-2.7, 3.39, -2.7), CREAM.darkened(0.15), Vector3.DOWN)


## Dinosaur Playground (6 x 6 m): a long-necked dinosaur whose neck is the
## slide, a rib-cage climbing frame, a spring rider and a bench, on bark chips.
static func _m_playground(mb: MeshBuilder) -> void:
	const BONE := Color(0.9, 0.86, 0.74)
	const HIDE := Color(0.38, 0.6, 0.36)
	mb.mat = Tex.S_PLAIN
	_box(mb, Vector3(0, 0.05, 0), Vector3(5.7, 0.1, 5.7), Color(0.55, 0.4, 0.26), GND)
	mb.mat = Tex.S_WOOD
	for s: float in [-1.0, 1.0]:
		_box(mb, Vector3(s * 2.85, 0.1, 0), Vector3(0.16, 0.2, 5.86), WOOD_DARK, GND)
	_box(mb, Vector3(0, 0.1, -2.85), Vector3(5.86, 0.2, 0.16), WOOD_DARK, GND)
	# The dinosaur: body on four legs at the back left, its neck down to the front.
	mb.mat = Tex.S_PLAIN
	var body := Vector3(-1.3, 1.75, -1.5)
	mb.add_sphere(_at(body), Vector3(0.85, 0.7, 1.25), 10, 6, HIDE)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_cylinder(_at(body + Vector3(sx * 0.5, -1.75, sz * 0.7)), 0.2, 0.24, 1.5, 8, HIDE.darkened(0.08), false)
	mb.add_beam(body + Vector3(0, 0.1, -1.0), body + Vector3(0, -0.9, -1.25), 0.3, 0.3, HIDE)
	# The slide down the neck, between two rails.
	var top := body + Vector3(0, 0.35, 1.0)
	var foot := Vector3(-1.3, 0.3, 2.1)
	mb.add_beam(top, foot, 0.7, 0.1, Color(0.95, 0.75, 0.2))
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(top + Vector3(sx * 0.38, 0.14, 0), foot + Vector3(sx * 0.38, 0.14, 0), 0.07, 0.24, HIDE)
	mb.add_sphere(_at(foot + Vector3(0, 0.12, 0.3)), Vector3(0.45, 0.3, 0.5), 8, 5, HIDE)
	# The ladder up its tail side.
	mb.mat = Tex.S_WOOD
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(-2.35, 0.1, -1.5 + sx * 0.25), Vector3(-1.95, 2.0, -1.5 + sx * 0.25), 0.07, 0.07, WOOD)
	for i in 5:
		var t := 0.15 + i * 0.17
		mb.add_beam(Vector3(-2.35 + 0.4 * t, 0.1 + 1.9 * t, -1.75), Vector3(-2.35 + 0.4 * t, 0.1 + 1.9 * t, -1.25), 0.06, 0.06, WOOD)
	# The rib-cage climbing frame.
	mb.mat = Tex.S_PLASTER
	for i in 6:
		mb.add_arch(_at(Vector3(1.35, 0.1, -2.0 + i * 0.6)), 1.7 - absf(i - 2.5) * 0.16, 1.75 - absf(i - 2.5) * 0.12, 0.11, 0.11, 7, BONE)
	mb.add_beam(Vector3(1.35, 1.9, -2.2), Vector3(1.35, 1.9, 1.2), 0.16, 0.16, BONE)
	mb.add_sphere(_at(Vector3(1.35, 1.75, 1.55)), Vector3(0.32, 0.28, 0.45), 8, 5, BONE)
	# A spring rider and a bench by the way in.
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(Vector3(0.2, 0.1, 1.6)), 0.07, 0.07, 0.4, 6, STEEL, false)
	mb.mat = Tex.S_PLAIN
	mb.add_sphere(_at(Vector3(0.2, 0.68, 1.6)), Vector3(0.2, 0.22, 0.42), 8, 5, Color(0.85, 0.4, 0.2))
	_bench(mb, Vector3(1.9, 0.1, 2.3), PI)


## Dome Entrance (2 x 4 m): stairs down into the tunnel, between low walls
## with glass balustrades, under an arched glass canopy, with a sign.
## Welcome Center (10 x 12 m, a park entrance): a tiled forecourt with a
## timber gateway on the gate side (front, +Z) under the park's sign, two
## ticket booths either side of the walk in with turnstiles, and the hall
## behind (information desk, shop) under a terracotta hip roof with a thatched
## porch and flags. Guests come out through the gateway to the gate cell in
## front of it.
static func _m_welcome_center(mb: MeshBuilder, w: float, d: float) -> void:
	# The hall stands at the back of its plot; a paved forecourt with lamps,
	# benches and planters leads from the gate to its porch.
	var hall := ParkArt.mesh("welcome_center").get_aabb()
	var back := -d * 0.5 + 0.2 - hall.position.z
	mb.add_art("welcome_center", _at(Vector3(0, 0, back)))
	var front := back + hall.end.z
	var court := d * 0.5 - front
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.05, front + court * 0.5 - 0.3), Vector3(w - 0.6, 0.1, court + 0.5), Color(0.74, 0.7, 0.6), GND)
	_box(mb, Vector3(0, 0.07, front + court * 0.5 - 0.3), Vector3(2.6, 0.1, court + 0.5), Color(0.62, 0.56, 0.47), GND)
	for side: float in [-1.0, 1.0]:
		_lamp(mb, Vector3(side * 1.75, 0.1, d * 0.5 - 0.5), 2.8)
		_bench(mb, Vector3(side * 3.4, 0.1, front + court * 0.5), -side * PI * 0.5)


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
	mb.add_art("balloon_kiosk", _at(Vector3(-hw + 1.1, 0.04, hd - 1.0)))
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


## Building types whose model is an imported mesh under another name.
const ART := {"entrance": "welcome_center", "maintenance": "maintenance_shop",
	"first_aid": "first_aid", "rd_workshop": "rd_workshop", "cleaning_hut": "cleaning_hut",
	"bus_depot": "bus_depot", "bus_stop": "bus_stop", "landscaping_shed": "landscaping_shed",
	"guest_office": "guest_office", "dome_entrance": "dome_entrance", "security_post": "security_post"}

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
	if type == "entrance":
		_m_welcome_center(mb, w, d)
		return mb.commit()
	if type == "dome_entrance":
		return RideModels.hut()
	if ART.has(type):
		mb.add_art(ART[type], Transform3D.IDENTITY)
		return mb.commit()
	match type:
		"food_stand", "restaurant":
			mb.add_art(VenueDesign.art_key(type, food_theme), Transform3D.IDENTITY)
			if type == "food_stand" and food_theme == "tidewater":
				# The inside of the kitchen, seen through the serving hatch.
				var dark := Color(0.2, 0.24, 0.25)
				mb.mat = Tex.S_WOOD
				_box(mb, Vector3(0, 1.7, -1.3), Vector3(2.9, 1.7, 0.05), dark)
				for side: float in [-1.0, 1.0]:
					_box(mb, Vector3(side * 1.45, 1.7, -0.1), Vector3(0.05, 1.7, 2.4), dark)
				_box(mb, Vector3(0, 2.52, -0.1), Vector3(2.9, 0.05, 2.4), dark.darkened(0.3))
				_box(mb, Vector3(0, 0.9, -0.1), Vector3(2.9, 0.05, 2.4), dark.darkened(0.2))
				mb.mat = Tex.S_METAL
				_box(mb, Vector3(-0.7, 1.25, -1.05), Vector3(1.2, 0.7, 0.45), STEEL)
				_box(mb, Vector3(0.8, 1.9, -1.2), Vector3(1.0, 0.06, 0.3), WOOD)
		"garden", "flower_garden", "topiary", "statue", "fossil_display", "egg_sculpture", "gazebo":
			mb.add_art(type, Transform3D.IDENTITY)
		"dig_pit", "playground":
			# The generated model when it is installed, else the one built here.
			if ResourceLoader.exists("res://assets/environment/%s.res" % type):
				mb.add_art(type, Transform3D.IDENTITY)
			elif type == "dig_pit":
				_m_dig_pit(mb)
			else:
				_m_playground(mb)
		"grand_garden":
			_m_grand_garden(mb)
		"drinks_stand", "fossil_museum", "tour_station", "herbivore_feeder", "carnivore_feeder", "souvenir_shop", "shelter", "fossil_lab", "ranger_station", "park_hq":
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
		"helipad":
			_m_helipad(mb, w, d, col)
		"picnic_area":
			_m_picnic_area(mb, w, d, col)
		"resort":
			mb.add_art("resort", Transform3D.IDENTITY)
			_resort_pool(mb)
		"balloon_field":
			_m_balloon_field(mb, w, d, col)
		_:
			mb.mat = Tex.S_PLASTER
			_box(mb, Vector3(0, 1.0, 0), Vector3(w * 0.8, 2.0, d * 0.8), col, GND)
	return mb.commit()


## The Grand Garden: the big fountain in the middle and twelve hedged flower
## beds, three to a corner, in the cells its footpaths leave. The paths
## themselves are the map's own.
func _m_grand_garden(mb: MeshBuilder) -> void:
	# Paving under the fountain, out to the loop.
	mb.mat = Tex.S_STONE
	_box(mb, Vector3(0, 0.03, 0), Vector3(3 * Game.CELL, 0.06, 3 * Game.CELL), Color(0.78, 0.74, 0.64))
	mb.add_art("grand_fountain", Transform3D(Basis.from_scale(Vector3.ONE * GRAND_FOUNTAIN), Vector3.ZERO))
	# A bench in each corner of the paving, facing the fountain (Matt, 2026-12-10).
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_bench(mb, Vector3(sx * GRAND_BENCH, 0.06, sz * GRAND_BENCH), atan2(-sx, -sz))
	var half := GRAND * 0.5
	var k := 0
	for oz: int in [0, 2, 5, 7]:
		for ox: int in [0, 2, 5, 7]:
			var inner_x := ox == 2 or ox == 5
			var inner_z := oz == 2 or oz == 5
			if inner_x and inner_z:
				continue
			var at := Vector3((ox + 1.0 - half) * Game.CELL, 0, (oz + 1.0 - half) * Game.CELL)
			mb.add_art("garden_bed", Transform3D(Basis(Vector3.UP, (k % 4) * PI * 0.5), at))
			k += 1
