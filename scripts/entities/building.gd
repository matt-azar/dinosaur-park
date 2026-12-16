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
## Waiting parties at a stop, tour or balloon. Use the methods below to
## change the order so the drawn line can be updated before the next frame.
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
## Shops that sell items (ShopItems): item id -> [sold, takings] all time, the
## counts sold as the day began, and guests who looked around and bought
## nothing they were not put off by the prices (all time, as the day began). Saved.
var sold := {}
var _day_sold := {}
var looked := 0
var _day_looked := 0
## Resort: guests currently booked in.
var occupants: Array[Visitor] = []
## Housing, set by `Staff._house` and never saved: hotel rooms the park's own
## employees have taken (free), and the employees living in a lodge.
var staff_rooms := 0
var residents := 0
## Shops, stands, tours, the museum and the resort can break down; they stop
## working until a mechanic (or a paid contractor) fixes them.
var broken := false
## A Livestock Feeder lets animals out only while this is set (the player's switch).
var feeder_on := true
## The staff character who works here (StaffStory.of): "" not yet chosen, "-" a plain employee. Saved.
var persona := ""
## The cell it was first built on, once it has been moved (BuildTool.move_building).
## Who works here goes by it (`cast_cell`), so a move changes nobody. Saved.
var founded := ParkMap.NO_CELL
var _server: Node3D
var _within: MeshInstance3D
var customers_at_fix := 0
var dome_at := ParkMap.NO_CELL   # a Dome Entrance: the origin of the dome it was built for
var _broken_sign: MeshInstance3D
## Its place in BuildingDraw, which draws it while it is not near the camera (-1: none).
var draw_id := -1
static var _sign_mesh: ArrayMesh
## Built models by type (see _make_mesh).
static var _models := {}


func enqueue(v: Visitor) -> void:
	queue.append(v)
	Crowd.changed(self)


func remove_queued(at: int) -> void:
	var v: Variant = queue[at]
	if is_instance_valid(v):
		GuestDraw.kernel.leave_line(v._gid)
	queue.remove_at(at)
	Crowd.changed(self)


func unqueue(v: Visitor) -> void:
	var at := queue.find(v)
	if at >= 0:
		remove_queued(at)


func _clear_ranks() -> void:
	Crowd.forget(self)
	for v in queue:
		if is_instance_valid(v):
			GuestDraw.kernel.leave_line(v._gid)


func clear_queue() -> void:
	_clear_ranks()
	queue.clear()


static func footprint(t: String, r: int) -> Vector2i:
	var s: Vector2i = Game.BUILDINGS[t]["size"]
	return Vector2i(s.y, s.x) if r % 2 == 1 else s


## Where guests come and go through an entrance (its front cell).
func gate_cell() -> Vector2i:
	return front_cell(type, origin, rot)


## The way a building turned `r` quarter turns faces, in cells: its model's
## front (+Z, where the door is) turned with it.
const FRONTS: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]


## The cell just outside the middle of a building's front (the side it faces).
static func front_cell(t: String, o: Vector2i, r: int) -> Vector2i:
	var s := footprint(t, r)
	var f := FRONTS[r % 4]
	var mid := Vector2(o) + Vector2(s) * 0.5
	var p := mid + Vector2(f) * ((s.x if f.x != 0 else s.y) * 0.5 + 0.5)
	return Vector2i(floori(p.x), floori(p.y))


## Whether cell `c` lies just outside the front of a footprint at `o` of
## `size` turned `r` (along the whole side, corners not included).
static func on_front(o: Vector2i, size: Vector2i, r: int, c: Vector2i) -> bool:
	match r % 4:
		0:
			return c.y == o.y + size.y and c.x >= o.x and c.x < o.x + size.x
		1:
			return c.x == o.x + size.x and c.y >= o.y and c.y < o.y + size.y
		2:
			return c.y == o.y - 1 and c.x >= o.x and c.x < o.x + size.x
		_:
			return c.x == o.x - 1 and c.y >= o.y and c.y < o.y + size.y


## The cells just outside the front of a building of type `t` at `o` turned `r`
## (the side `on_front` takes).
static func front_cells(t: String, o: Vector2i, r: int) -> Array[Vector2i]:
	var size := footprint(t, r)
	var out: Array[Vector2i] = []
	for z in range(o.y - 1, o.y + size.y + 1):
		for x in range(o.x - 1, o.x + size.x + 1):
			if on_front(o, size, r, Vector2i(x, z)):
				out.append(Vector2i(x, z))
	return out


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
		_within = MeshInstance3D.new()
		_within.mesh = RideModels.hut_inside()
		_within.transform = mi.transform
		_within.layers = Tunnel.LAYER
		_within.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_within)
	if can_break():
		_broken_sign = MeshInstance3D.new()
		_broken_sign.mesh = _warning_sign()
		_broken_sign.position = mi.position + Vector3.UP * maxf(5.5, mi.mesh.get_aabb().end.y + 0.1)
		_broken_sign.visible = false
		add_child(_broken_sign)
	if data.has("balloon"):
		add_child(Balloon.new())
	Game.set_view_range(self)


func _enter_tree() -> void:
	Crowd.changed(self)
	BuildingDraw.add(self)
	Clutter.ground_changed(Rect2i(origin, size))


func _exit_tree() -> void:
	_clear_ranks()
	BuildingDraw.remove(self)
	Clutter.ground_changed(Rect2i(origin, size))


## The cell that decides who works here: where it was first built.
func cast_cell() -> Vector2i:
	return founded if founded != ParkMap.NO_CELL else origin


## Sets the building down at `o`, turned `r` quarter turns: the node's own
## part of a move (BuildTool.move_building does the map, the people and the
## rest). Everything it has counted, who works here and what they have told
## the owner stay as they are.
func move_to(o: Vector2i, r: int) -> void:
	if founded == ParkMap.NO_CELL:
		founded = origin
	Clutter.ground_changed(Rect2i(origin, size))
	origin = o
	rot = posmod(r, 4)
	size = footprint(type, rot)
	position = Vector3(o.x * Game.CELL, Game.terrain.vh(o.x, o.y), o.y * Game.CELL)
	var mi := get_child(0) as MeshInstance3D
	var lift := _broken_sign.position.y - mi.position.y if _broken_sign != null else 0.0
	mi.position = Vector3(size.x * Game.CELL * 0.5, 0, size.y * Game.CELL * 0.5)
	mi.rotation.y = rot * PI * 0.5
	if _within != null:
		_within.transform = mi.transform
	if _broken_sign != null:
		_broken_sign.position = mi.position + Vector3.UP * lift
	BuildingDraw.moved(self)
	Clutter.ground_changed(Rect2i(origin, size))
	Deck.forget(self)
	var balloon := get_node_or_null("Balloon") as Balloon
	if balloon != null:
		balloon.field_moved()
	# Tunnels are dug again: this entrance's, or those that lead to this dome.
	for b in Game.buildings:
		var tunnel := b.get_node_or_null("Tunnel") as Tunnel
		if tunnel != null and (b == self or tunnel.dome == self):
			tunnel.redig()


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


func looked_today() -> int:
	return looked - _day_looked


## Item `id` sold today (shops with items).
func sold_today(id: String) -> int:
	return int((sold.get(id, [0, 0]) as Array)[0]) - int(_day_sold.get(id, 0))


## A shop sold one `id` for `amount` (the money itself goes through Visitor._pay).
func sell(id: String, amount: int) -> void:
	var row: Array = sold.get(id, [0, 0])
	sold[id] = [int(row[0]) + 1, int(row[1]) + amount]


## Ends the day in the books.
func close_day() -> void:
	days.append([income_today, customers_today(), refusals_today(), daily_cost() - Game.rebate_share(self)])
	if days.size() > DAYS_KEPT:
		days = days.slice(days.size() - DAYS_KEPT)
	income_yesterday = income_today
	income_today = 0
	_day_customers = customers
	_day_refusals = refusals
	_day_looked = looked
	_day_sold = {}
	for id: String in sold:
		_day_sold[id] = int((sold[id] as Array)[0])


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
	if founded != ParkMap.NO_CELL:
		saved["founded"] = [founded.x, founded.y]
	if dome_at != ParkMap.NO_CELL:
		saved["dome"] = [dome_at.x, dome_at.y]
	if not sold.is_empty() or looked > 0:
		saved["sold"] = sold.duplicate(true)
		saved["sold_start"] = _day_sold.duplicate()
		saved["looked"] = [looked, _day_looked]
	return saved


func load_dict(d: Dictionary) -> void:
	persona = StaffStory.now(String(d.get("persona", "")))
	var first: Array = d.get("founded", [])
	if first.size() == 2:
		founded = Vector2i(int(first[0]), int(first[1]))
	var dome: Array = d.get("dome", [])
	if dome.size() == 2:
		dome_at = Vector2i(int(dome[0]), int(dome[1]))
	feeder_on = not bool(d.get("feeder_off", false))
	customers = int(d.get("customers", 0))
	price = Game.price_of(type) if Game.type_prices.has(type) else int(d.get("price", price))
	if data.has("items"):
		price = 0   # each item has its price (a save from before items priced the shop)
	sold = {}
	var items: Dictionary = d.get("sold", {})
	for id: String in items:
		var row: Array = items[id]
		if row.size() == 2:
			sold[id] = [int(row[0]), int(row[1])]
	_day_sold = {}
	var start_sold: Dictionary = d.get("sold_start", {})
	for id: String in start_sold:
		_day_sold[id] = int(start_sold[id])
	var look: Array = d.get("looked", [])
	looked = int(look[0]) if look.size() == 2 else 0
	_day_looked = int(look[1]) if look.size() == 2 else 0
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
	return int(data.get("price", 0)) > 0 or data.has("items")


## The price guests consider fair (the default price). 0 for a shop that
## sells items: each item has its own (ShopItems).
func fair_price() -> int:
	return int(data.get("price", 0))


func rooms() -> int:
	return int(data.get("rooms", 0))


func vacancies() -> int:
	return rooms() - occupants.size() - staff_rooms


## Employees a lodge has beds for.
func beds() -> int:
	return int(data.get("beds", 0))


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
			if type == "ruin_garage" and open_inside(type, origin, rot, Vector2i(x, z)):
				continue
			out.append(Vector2i(x, z))
	return out


## The cells under the Old Garage's open bay (the model's +x half, between its
## back and side walls) are not the building's: he walks in and the truck drives out.
static func open_inside(t: String, o: Vector2i, r: int, c: Vector2i) -> bool:
	if t != "ruin_garage":
		return false
	var local := to_local_xz(t, o, r, (Vector2(c) + Vector2(0.5, 0.5)) * Game.CELL)
	return local.x > -Game.CELL and absf(local.y) < Game.CELL


## A point on the ground (x, z in meters) in the model's own space (x, z), for a
## building of type t at origin o turned r quarter turns.
static func to_local_xz(t: String, o: Vector2i, r: int, p: Vector2) -> Vector2:
	var s := footprint(t, r)
	var mid := (Vector2(o) + Vector2(s) * 0.5) * Game.CELL
	var d := p - mid
	var a := r * PI * 0.5
	# The mesh is turned by a about Y: world = (x cos a + z sin a, -x sin a + z cos a).
	return Vector2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a))


## The other way: a point in the model's space to the ground (x, z in meters).
static func to_world_xz(t: String, o: Vector2i, r: int, local: Vector2) -> Vector2:
	var s := footprint(t, r)
	var mid := (Vector2(o) + Vector2(s) * 0.5) * Game.CELL
	var a := r * PI * 0.5
	return mid + Vector2(local.x * cos(a) + local.y * sin(a), -local.x * sin(a) + local.y * cos(a))


## The Grand Garden (Matt, 2026-12-10: 9 x 9, a footpath from each side to a
## fountain in the middle and a loop round it like a traffic circle) is the one
## building with real footpaths inside its footprint (data `"walks"`): those
## cells are not the building's (`cells()` leaves them out), they are ordinary
## path laid with it (`BuildTool.spawn_building`) and taken up with it. The
## plan is the same whichever way it is turned.
const GRAND := 9          # cells a side
const GRAND_RING := 2     # the loop runs this many cells in from the edge
const GRAND_FOUNTAIN := 0.85   # the fountain model's scale, to leave the corners of its paving for benches
const GRAND_BENCH := 2.3       # meters from the middle to each bench, along both axes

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


## Places to sit (Matt, 2026-12-10: resting guests sit down), in the model's
## own space: [where on the seat, the way a sitter faces]. The Grand Garden's
## four benches and the Picnic Area's two tables with a bench each side.
## The Gazebo's seats are inside the model and have not been found.
static func seat_plan(t: String) -> Array:
	var out: Array = []
	match t:
		"grand_garden":
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var yaw := atan2(-sx, -sz)
					var along := Vector3(cos(yaw), 0.0, -sin(yaw))
					for k: float in [-0.38, 0.38]:
						out.append([Vector3(sx * GRAND_BENCH, 0.5, sz * GRAND_BENCH) + along * k, yaw])
		"picnic_area":
			for bench: Array in [[-1.3, 1.0], [-0.25, -1.0], [0.4, 1.0], [1.45, -1.0]]:
				for z: float in [0.22, 0.82]:
					out.append([Vector3(bench[0], 0.42, z), PI * 0.5 * float(bench[1])])
	return out


## Who sits where (seat number > Visitor). Drawing only, never saved.
var sitters := {}


func _sitter(k: int) -> Visitor:
	var v = sitters.get(k)
	if v == null or not is_instance_valid(v) or v._seat != k or v._seat_at != self:
		return null
	return v


## A free seat for `v`, the nearest within `reach` meters (-1: none).
func take_seat(v: Visitor, reach: float) -> int:
	var plan := seat_plan(type)
	var best := -1
	var best_d := reach * reach
	for k in plan.size():
		if _sitter(k) != null:
			continue
		var at := seat(k)
		var dx: float = at[0].x - v.position.x
		var dz: float = at[0].z - v.position.z
		if dx * dx + dz * dz < best_d:
			best_d = dx * dx + dz * dz
			best = k
	if best >= 0:
		sitters[best] = v
	return best


## Seat `k` in the world: [where, the way a sitter faces].
func seat(k: int) -> Array:
	var s: Array = seat_plan(type)[k]
	var turn := Basis(Vector3.UP, rot * PI * 0.5)
	return [center() + turn * s[0], float(s[1]) + rot * PI * 0.5]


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
## Measured across the ground in tiles, as the tool measures it when building
## (on a hillside the straight line is longer and was refused).
func linked_dome() -> Building:
	var best: Building = null
	var reach := float(BuildTool.DOME_REACH) ** 2
	var best_d := reach
	var mine := Vector2(origin) + Vector2(size) * 0.5
	for b in Game.buildings:
		if b.data.get("kind", "") == "dome":
			var d := mine.distance_squared_to(Vector2(b.origin) + Vector2(b.size) * 0.5)
			if b.origin == dome_at and d < reach:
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
# Imported landmarks and shops face +Z and are centered on the unrotated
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
## along X for a side wall, along Z otherwise, away from the model's center.
static func _out(p: Vector3, side: bool) -> Vector3:
	if side:
		return Vector3(1.0 if p.x >= 0.0 else -1.0, 0, 0)
	return Vector3(0, 0, 1.0 if p.z >= 0.0 else -1.0)


## A window on a wall (`xf` from _wall, its origin the window's center):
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
## foot): frame, a paneled or half-glazed leaf, and a handle.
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


## A window centered at `p` on a wall facing along Z, or along X with `side`
## (out of the model, away from its center).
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


## The slats and enamel hoops carry their own colors in the furniture atlas.
static func _bin(mb: MeshBuilder, p: Vector3) -> void:
	mb.add_art("bin", _at(p) * Transform3D(Basis.from_scale(Vector3(0.56, 0.94, 0.56)), Vector3.ZERO))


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
# meters, the type's data color).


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


## Helipad (8 x 8 m): the fal model (limestone curb, steps, edge lights, a
## windsock and a roofed fuel store in the back corners) with the landing
## surface and its markings laid over the model's own top: a ring and an H
## painted on a flat top come out of the model's reduction smeared. The model
## is sunk so the surface is the `PAD_TOP` the helicopter stands at.
static func _m_helipad(mb: MeshBuilder) -> void:
	mb.add_art("helipad", _at(Vector3(0, PAD_TOP - 0.02 - 0.444, 0)))
	var concrete := Color(0.56, 0.56, 0.54)
	mb.mat = Tex.S_CONCRETE
	mb.add_box(_at(Vector3(-0.035, PAD_TOP - 0.01, -0.24)), Vector3(7.0, 0.02, 6.5), concrete, GND)
	mb.mat = Tex.S_PLAIN
	mb.add_ring(Vector3(0, PAD_TOP + 0.012, 0), 2.5, 2.8, 32, Color(0.95, 0.8, 0.15))
	var white := Color(0.95, 0.95, 0.93)
	for sx: float in [-1.0, 1.0]:
		_box(mb, Vector3(sx * 0.75, PAD_TOP + 0.008, 0), Vector3(0.32, 0.016, 2.4), white, GND)
	_box(mb, Vector3(0, PAD_TOP + 0.008, 0), Vector3(1.2, 0.016, 0.32), white, GND)


## The moving basket belongs to Balloon. Keep the approach clear between
## the kiosk and bench, with all the field equipment outside the launch ring.
static func _m_balloon_field(mb: MeshBuilder, w: float, d: float) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	mb.mat = Tex.S_CONCRETE
	mb.add_cylinder(_at(Vector3(0, 0, -0.3)), 2.9, 2.8, 0.2, 20, Palette.ROCK_LIT)
	mb.mat = Tex.S_PLAIN
	var center := Vector3(0, 0.205, -0.3)
	mb.add_ring(center, 2.14, 2.32, 20, Palette.MADDER_RED)
	mb.add_ring(center, 2.32, 2.39, 20, Palette.ROAD_PAINT)
	# The basket floor starts 4 cm above the pad. A rubber mat takes the landing.
	mb.add_cylinder(_at(Vector3(0, 0.19, -0.3)), 1.88, 1.84, 0.05, 20, Palette.SLATE)
	mb.add_ring(Vector3(0, 0.243, -0.3), 1.72, 1.78, 20, Palette.KHAKI)
	# A low timber apron bridges the curved lip of the pad to the path.
	for i in 7:
		var z := 2.32 + i * 0.25
		var y := 0.21 if i < 5 else 0.13
		var stain := Palette.UMBER.lerp(Palette.PACKED_EARTH, 0.35 if i % 3 else 0.6)
		RideModels._tower_bar(mb, Vector3(-0.98, y - 0.04, z), Vector3(0.98, y - 0.04, z), 0.242, 0.08, stain, true)
		mb.mat = Tex.S_METAL
		for x: float in [-0.86, 0.86]:
			var head := Vector3(x, y + 0.004, z)
			var u := Vector3.RIGHT * 0.024
			var v := Vector3.BACK * 0.024
			mb.quad(head - u, head + v, head + u, head - v, Palette.BRASS, Vector3.UP)
	mb.mat = Tex.S_METAL
	for side: float in [-1.0, 1.0]:
		_box(mb, Vector3(side * 0.86, 0.07, 2.94), Vector3(0.12, 0.14, 1.0), Palette.ENAMEL, GND)
		_box(mb, Vector3(side * 0.86, 0.03, 3.69), Vector3(0.12, 0.06, 0.52), Palette.ENAMEL, GND)
	for edge: Vector3 in [Vector3(0, 0.214, 3.41), Vector3(0, 0.134, 3.91)]:
		_box(mb, edge, Vector3(1.96, 0.012, 0.06), Palette.BRASS, GND)
	# Hemp rope hangs between brass collars. Keep even the caps below the basket rim.
	var last := Vector3.ZERO
	for i in 9:
		var angle := PI * (0.78 + i * 0.18)
		var foot := Vector3(cos(angle) * 3.45, 0, -0.3 + sin(angle) * 3.45)
		var tie := foot + Vector3.UP * 0.81
		RideModels._tower_bar(mb, foot, foot + Vector3.UP * 0.94, 0.12, 0.12, Palette.STAINED_TIMBER)
		mb.mat = Tex.S_METAL
		_box(mb, foot + Vector3.UP * 0.09, Vector3(0.16, 0.18, 0.16), Palette.ENAMEL, GND)
		_box(mb, tie, Vector3(0.14, 0.09, 0.14), Palette.BRASS, GND)
		_box(mb, foot + Vector3.UP * 0.95, Vector3(0.15, 0.05, 0.15), Palette.ENAMEL, GND)
		if i > 0:
			mb.mat = Tex.S_PLAIN
			var start := last
			for j in range(1, 4):
				var t := j / 3.0
				var end := last.lerp(tie, t) + Vector3.DOWN * (0.58 * t * (1.0 - t))
				mb.add_bar(start, end, 0.04, 0.04, Palette.SAND)
				start = end
		last = tie
	# Canvas ballast with gathered ends, laid tangentially along the rim.
	mb.mat = Tex.S_PLAIN
	for i in 4:
		var angle := PI * (0.78 + i * 0.48)
		var p := Vector3(cos(angle) * 2.58, 0.31, -0.3 + sin(angle) * 2.58)
		var bag := _yaw(p, PI * 0.5 - angle)
		mb.add_sphere(bag, Vector3(0.33, 0.125, 0.17), 8, 4, Palette.KHAKI if i % 2 else Palette.SAND)
		var neck := bag * Transform3D(Basis(Vector3.FORWARD, 1.1), Vector3(0.28, 0.04, 0))
		mb.add_cylinder(neck, 0.04, 0.085, 0.11, 6, Palette.KHAKI)
	_field_fan(mb, Vector3(hw - 0.8, 0, -hd + 0.7))
	_field_windsock(mb, Vector3(-hw + 0.6, 0, -hd + 0.6))
	mb.add_art("balloon_kiosk", _at(Vector3(-hw + 1.1, 0.04, hd - 1.0)))
	_bench(mb, Vector3(hw - 1.2, 0.06, hd - 0.6), PI)
	_lamp(mb, Vector3(hw - 0.4, 0.06, hd - 0.4), 2.6)


## A parked inflator with a recessed rotor behind the guard.
static func _field_fan(mb: MeshBuilder, p: Vector3) -> void:
	var frame := _yaw(p, -0.72)
	mb.mat = Tex.S_METAL
	for side: float in [-1.0, 1.0]:
		var x := side * 0.38
		mb.add_box(frame.translated_local(Vector3(x, 0.05, 0)), Vector3(0.09, 0.1, 0.74), Palette.ENAMEL, GND)
		mb.add_box(frame.translated_local(Vector3(x, 0.36, 0)), Vector3(0.06, 0.6, 0.07), Palette.ENAMEL)
	var hub := frame.translated_local(Vector3.UP * 0.68)
	var drum := hub.rotated_local(Vector3.RIGHT, PI * 0.5)
	mb.add_cylinder(drum.translated_local(Vector3.DOWN * 0.23), 0.45, 0.45, 0.46, 16, Palette.OCHRE_LIGHT, false)
	mb.add_cylinder(drum.translated_local(Vector3.DOWN * 0.22), 0.449, 0.449, 0.38, 16, Palette.CHARCOAL)
	mb.add_cylinder(drum.translated_local(Vector3.UP * 0.23), 0.45, 0.41, 0.02, 16, Palette.BRASS, false)
	for i in 6:
		var blade := hub.rotated_local(Vector3.BACK, i * TAU / 6)
		mb.add_box(blade.translated_local(Vector3(0, 0.24, 0.17)), Vector3(0.115, 0.31, 0.03), Palette.LIMESTONE, MeshBuilder.NO_BACK)
		mb.add_bar(hub * Vector3(0, 0, 0.23), blade * Vector3(0.22, 0.38, 0.24), 0.021, 0.021, Palette.ENAMEL)
	mb.add_cylinder(drum.translated_local(Vector3.UP * 0.16), 0.11, 0.09, 0.10, 8, Palette.BRASS)


static func _field_windsock(mb: MeshBuilder, p: Vector3) -> void:
	mb.mat = Tex.S_METAL
	mb.add_cylinder(_at(p), 0.09, 0.07, 0.35, 8, Palette.ENAMEL)
	mb.add_cylinder(_at(p), 0.045, 0.032, 4.0, 8, Palette.SLATE, false)
	var pivot := p + Vector3.UP * 3.95
	mb.add_cylinder(_at(pivot), 0.06, 0.06, 0.09, 8, Palette.BRASS)
	var mouth := Transform3D(Basis(Vector3.FORWARD, PI * 0.5 + 0.32), pivot + Vector3(0.34, -0.1, 0))
	for side: float in [-1.0, 1.0]:
		mb.add_bar(pivot, mouth * Vector3(side * 0.24, 0, 0), 0.018, 0.018, Palette.KHAKI)
	mb.mat = Tex.S_PLAIN
	for i in 5:
		var radius := 0.24 - i * 0.03
		mb.add_cylinder(mouth.translated_local(Vector3.UP * (i * 0.25)), radius, radius - 0.03,
				0.25, 8, Palette.MADDER_RED if i % 2 == 0 else Palette.CREAM_PLASTER, false)


const LODGE_TALL := 1.25

## Building types whose model is an imported mesh under another name.
## How high a Helipad's top stands over its ground.
const PAD_TOP := 0.3
const ART := {"entrance": "welcome_center", "maintenance": "maintenance_garage", "maintenance_small": "maintenance_shop",
	"ranger_station": "ranger_garage", "ranger_station_small": "ranger_station",
	"first_aid": "first_aid", "rd_workshop": "rd_workshop", "cleaning_hut": "cleaning_hut",
	"bus_depot": "bus_depot", "bus_stop": "bus_stop", "landscaping_shed": "landscaping_shed",
	"guest_office": "guest_office", "dome_entrance": "dome_entrance", "security_post": "security_post",
	"camp_cabin": "camp_cabin", "ruin_lab": "ruin_lab", "ruin_bunkhouse": "ruin_bunkhouse",
	"ruin_relay": "ruin_relay", "ruin_tank": "ruin_tank", "ruin_truck": "ruin_truck", "ruin_shed": "ruin_shed", "ruin_garage": "ruin_garage"}

## Builds the model centered on the origin, using the unrotated footprint.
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
		if data.has("garage"):
			_garage_inside(mb)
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
		"garden", "flower_garden", "topiary", "statue", "fossil_display", "egg_sculpture", "gazebo", "billboard":
			mb.add_art(type, Transform3D.IDENTITY)
		"dig_pit", "playground":
			# The pit's pale sand and bones glare in full sun: take them down a little.
			mb.add_art(type, Transform3D.IDENTITY, Color(0.8, 0.77, 0.7) if type == "dig_pit" else Color.WHITE)
		"grand_garden":
			_m_grand_garden(mb)
		"drinks_stand", "fossil_museum", "tour_station", "herbivore_feeder", "carnivore_feeder", "souvenir_shop", "shelter", "fossil_lab", "park_hq":
			mb.add_art(type, Transform3D.IDENTITY)
		"viewing_dome":
			return RideModels.dome()
		"viewing_platform", "viewing_tower", "camp_tower":
			return RideModels.deck(type != "viewing_platform")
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
		"staff_lodge":
			# The model's floors came out too low for people: it is drawn a
			# quarter taller. Its back wall came bare, so the windows there
			# are added (places measured on the model: wall, bands, eaves).
			mb.add_art(type, Transform3D(Basis.from_scale(Vector3(1, LODGE_TALL, 1)), Vector3.ZERO))
			for y: float in [1.28, 3.1, 5.05]:
				for x: float in [-3.3, -1.1, 1.1, 3.3]:
					_win(mb, _wall(Vector3(x, y * LODGE_TALL, -2.79), Vector3.FORWARD), 0.7, 1.0, TRIM, Color(0.36, 0.44, 0.36))
		"helipad":
			_m_helipad(mb)
		"picnic_area":
			# Its pale paving glares in full sun, like the dig pit's sand.
			mb.add_art(type, Transform3D.IDENTITY, Color(0.86, 0.84, 0.8))
		"resort":
			mb.add_art("resort", Transform3D.IDENTITY)
			_resort_pool(mb)
		"balloon_field":
			_m_balloon_field(mb, w, d)
		_:
			mb.mat = Tex.S_PLASTER
			_box(mb, Vector3(0, 1.0, 0), Vector3(w * 0.8, 2.0, d * 0.8), col, GND)
	return mb.commit()


## The inside of a garage (Garage), seen through its open doors: the model's
## doors were cut open (tools/environment/cutaways.py `DOORS`) and the room
## behind them is built here. Data "inside": [left wall x, right wall x, back
## wall z, ceiling y] in the model's space. Walls a shade darker than the
## outside, a concrete floor, a timbered ceiling, and a few things of the trade
## (`kit`: "workshop" or "ranger") where the vehicles leave room.
const GARAGE_WALL := Color(0.66, 0.62, 0.53)
const GARAGE_DADO := Color(0.42, 0.4, 0.36)
const GARAGE_FLOOR := Color(0.5, 0.49, 0.46)

func _garage_inside(mb: MeshBuilder) -> void:
	var g: Dictionary = data["garage"]
	var room: Array = g["inside"]
	var x0: float = room[0]
	var x1: float = room[1]
	var back: float = room[2]
	var top: float = room[3]
	var front := float(g["door"]) - 0.05
	var w := x1 - x0
	var d := front - back
	var mid := Vector3((x0 + x1) * 0.5, 0, (front + back) * 0.5)
	mb.mat = Tex.S_CONCRETE
	_box(mb, Vector3(mid.x, 0.02, mid.z), Vector3(w, 0.04, d), GARAGE_FLOOR, GND)
	mb.mat = Tex.S_PLASTER
	_box(mb, Vector3(mid.x, top * 0.5, back - 0.05), Vector3(w, top, 0.1), GARAGE_WALL)
	for x: float in [x0, x1]:
		_box(mb, Vector3(x, top * 0.5, mid.z), Vector3(0.1, top, d), GARAGE_WALL)
	# A dark band along the foot of the walls, where the tires and boots scuff.
	_box(mb, Vector3(mid.x, 0.3, back + 0.01), Vector3(w, 0.6, 0.04), GARAGE_DADO)
	for x: float in [x0, x1]:
		_box(mb, Vector3(x + (0.06 if x == x0 else -0.06), 0.3, mid.z), Vector3(0.04, 0.6, d), GARAGE_DADO)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(mid.x, top + 0.04, mid.z), Vector3(w, 0.08, d), WOOD_DARK.darkened(0.25))
	for k in 4:
		_box(mb, Vector3(mid.x, top - 0.08, back + d * (k + 0.5) / 4.0), Vector3(w, 0.16, 0.14), WOOD_DARK)
	# Where the vehicles leave room: the back corners and the gaps between bays.
	var bays: Array = g["bays"]
	var half := float(g.get("vehicle", 2.2)) * 0.5
	var gaps: Array[Vector2] = []   # x ranges free of vehicles along the back wall
	var edge := x0 + 0.1
	for p: Vector2 in bays:
		if p.x - half - edge > 0.45:
			gaps.append(Vector2(edge, p.x - half))
		edge = p.x + half
	if x1 - 0.1 - edge > 0.45:
		gaps.append(Vector2(edge, x1 - 0.1))
	var kit := String(g.get("kit", "workshop"))
	var k := 0
	for gap in gaps:
		var at := (gap.x + gap.y) * 0.5
		var room_x := minf(gap.y - gap.x - 0.1, 0.9)
		if kit == "workshop":
			if k % 2 == 0:
				# A red tool chest on casters.
				mb.mat = Tex.S_METAL
				_box(mb, Vector3(at, 0.5, back + 0.3), Vector3(room_x, 0.9, 0.45), Color(0.62, 0.14, 0.1))
				for i in 4:
					_box(mb, Vector3(at, 0.25 + i * 0.2, back + 0.53), Vector3(room_x * 0.9, 0.02, 0.02), STEEL)
			else:
				# A stack of tires.
				mb.mat = Tex.S_CONCRETE
				for i in 3:
					_box(mb, Vector3(at, 0.12 + i * 0.23, back + 0.45), Vector3(minf(room_x, 0.65), 0.21, 0.65), Color(0.12, 0.12, 0.12))
		else:
			# Jerrycans on a shelf, and a gear locker.
			if k % 2 == 0:
				mb.mat = Tex.S_WOOD
				for y: float in [0.5, 1.2]:
					_box(mb, Vector3(at, y, back + 0.22), Vector3(room_x, 0.04, 0.4), WOOD)
				mb.mat = Tex.S_METAL
				for y: float in [0.52, 1.22]:
					var n := maxi(1, int(room_x / 0.24))
					for i in n:
						_box(mb, Vector3(at - room_x * 0.5 + (i + 0.5) * room_x / n, y + 0.2, back + 0.22), Vector3(0.18, 0.36, 0.28), Color(0.28, 0.36, 0.24))
			else:
				mb.mat = Tex.S_METAL
				_box(mb, Vector3(at, 0.9, back + 0.25), Vector3(room_x, 1.8, 0.45), Color(0.3, 0.38, 0.32))
				_box(mb, Vector3(at, 0.9, back + 0.48), Vector3(0.02, 1.7, 0.02), STEEL)
		k += 1
	# A pegboard of tools, or a map board, on the back wall over each bay.
	mb.mat = Tex.S_WOOD
	for p: Vector2 in bays:
		_box(mb, Vector3(p.x, 1.75, back + 0.02), Vector3(1.4, 0.8, 0.03), Color(0.6, 0.48, 0.32) if kit == "workshop" else Color(0.78, 0.74, 0.6))
		mb.mat = Tex.S_METAL
		for i in 5:
			_box(mb, Vector3(p.x - 0.5 + i * 0.25, 1.75 + (0.12 if i % 2 == 0 else -0.1), back + 0.05), Vector3(0.06, 0.4 if i % 2 == 0 else 0.25, 0.03), STEEL if kit == "workshop" else Color(0.3, 0.42, 0.55))
		mb.mat = Tex.S_WOOD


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
			# Keep a clipped spire at each corner. Each entrance gets a low
			# jade rosette on one side and flowering aloe on the other.
			var bed := Basis(Vector3.UP, (k % 4) * PI * 0.5)
			var tint := Color.WHITE
			if inner_x or inner_z:
				var flowering := (at.x * at.z > 0.0) == inner_x
				var height := 0.86 if flowering else 0.69
				bed = bed.scaled(Vector3(1, height, 1))
				tint = Color.WHITE.lerp(Palette.FLOWER_OCHRE if flowering else Palette.FLOWER_ROSE, 0.53)
				_garden_rosette(mb, at, k, flowering)
			mb.add_art("garden_bed", Transform3D(bed, at), tint)
			k += 1


static func _garden_rosette(mb: MeshBuilder, at: Vector3, index: int, flowering: bool) -> void:
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	var root := at + Vector3.UP * 0.2
	# The outer leaves arch over the flowers. Spiral inward to narrower,
	# upright blades that wrap the bed model's central cone.
	const BLADES := 16
	const GOLDEN_ANGLE := 2.4
	var turn := index * GOLDEN_ANGLE
	for i in BLADES:
		var angle := turn + i * GOLDEN_ANGLE
		var out := Vector3(cos(angle), 0, sin(angle))
		var side := Vector3(-out.z, 0, out.x)
		var t := float(i) / (BLADES - 1)
		var reach := (1.15 if flowering else 1.4) * (1.0 - 0.83 * t)
		var rise := (1.15 if flowering else 0.94) * (0.38 + 0.62 * t)
		var tip := root + out * reach + Vector3.UP * rise
		var mid := root + out * (0.45 * reach) + Vector3.UP * (0.55 * rise + 0.21)
		var fold := mid - Vector3.UP * 0.055 + out * 0.055
		var half := side * (0.18 - 0.08 * t)
		var green := Palette.JADE.lerp(Palette.LEAF, t if flowering else t * 0.5).lightened(0.22)
		for face: float in [-1.0, 1.0]:
			var normal := (Vector3.UP * reach - out * rise) * face
			mb.tri(root, mid - half, fold, green.darkened(0.16), normal)
			mb.tri(root, mid + half, fold, green, normal)
			mb.tri(tip, mid - half, fold, green, normal)
			mb.tri(tip, mid + half, fold, green.lightened(0.13), normal)
	if flowering:
		for i in 3:
			var angle := turn + i * TAU / 3.0
			var stem := root + Vector3(cos(angle), 0, sin(angle)) * (0.14 + i * 0.11)
			var h := 1.22 - i * 0.115
			mb.add_cylinder(_at(stem), 0.022, 0.014, h, 4, Palette.LEAF, false)
			var bloom := stem + Vector3.UP * h
			# Drooping florets spiral up the spike, gold below the closed buds.
			mb.add_cylinder(_at(bloom), 0.046, 0, 0.3, 4, Palette.FLOWER_MADDER, false)
			for j in 6:
				var color := Palette.FLOWER_OCHRE.lerp(Palette.FLOWER_MADDER, j * 0.15)
				var base := _yaw(bloom + Vector3.UP * (0.06 + j * 0.032), angle + j * GOLDEN_ANGLE)
				var floret := base.rotated_local(Vector3.RIGHT, 2.55 - j * 0.16)
				var length := 0.13 - j * 0.01
				var lip := floret.translated_local(Vector3.UP * length)
				mb.add_cylinder(lip.rotated_local(Vector3.RIGHT, PI), 0.04, 0, length, 3, color, false)
				mb.add_cylinder(lip, 0.04, 0, 0.025, 3, color.lightened(0.14), false)
	mb.mat = keep
