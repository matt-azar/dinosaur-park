class_name Outpost
extends RefCounted
## The abandoned research outpost of a nature reserve (Matt, 2026-12-12: "sparsely
## placed and heavily overgrown buildings (not used in years) throughout the map
## and other remnants of some sort of abandoned research outpost", with notes the
## researchers left; and from the survival list he approved the same day: a goal,
## radio parts to find and an evacuation to call from a high point, and rifle
## rounds that come only from supply crates). All figures are ours.
##
## `settle` places the ruins once on a reserve's island (new or loaded, never in a
## mission): the radio relay on the highest open ground the landing can reach,
## and `SITES` other sites spread over the island, each a main building (an old
## laboratory, bunkhouse or storage shed) with now and then a water tower, a truck
## or a shed beside it, trees grown in close round them. The ruins are hidden
## buildings of kind "ruin" (`Game.BUILDINGS`, fal models through `Building.ART`),
## so they block the ground and are saved with the park. What lies in them is
## here: a supply crate by each main building with `CRATE_LEAST` to `CRATE_MOST`
## rounds, one of the radio's `PARTS` in each of four sites, and a researcher's
## note in each building that can be searched (`notes.json`, by the site's
## distance from the landing, so the first found are the first written).
##
## F at a crate takes its rounds (`Rifle.spare`, at most `SPARE_MOST`), F at a
## building searches it once. F at the relay with every part calls the coast
## station, and after `EVAC_WAIT` game-seconds a helicopter (`EvacFlight`) lands
## by the relay and waits `EVAC_STAY` for him. Boarding it is the end of a run:
## a message with the time he lasted, back to the park view, and the parts and
## crates are put back for the next run (`new_run`). The notes he has read stay
## read: J on foot goes through them (`NoteView`).
##
## The old garage (Matt, 2026-12-12: "an old mechanics shack with an old truck in
## the garage that can be made functional with parts found in the building"): one
## to an island, its open bay facing open ground. The truck in it (a `Vehicle` of
## kind "old_truck") is missing its `TRUCK_PARTS`, each in one of the garage's
## `GARAGE_SPOTS`. With all three fitted (F at the truck) he can drive it (F again;
## F gets out). It stays where he leaves it. A rescue puts it back in the garage
## with its parts back in their places, like the radio's.

const PARTS := ["battery", "handset", "tuning coil", "antenna lead"]
const START_SPARE := 10          # rounds beside the magazine at the start of a reserve
const SPARE_MOST := 40           # rounds he can carry beside the magazine
const CRATE_LEAST := 4
const CRATE_MOST := 9
const EVAC_WAIT := 120.0         # game-seconds from the call to the landing (four hours)
const EVAC_STAY := 240.0         # game-seconds it waits on the ground
const REACH := 2.2               # meters from a crate or a building's wall to use it
const BOARD_REACH := 7.0         # meters from the helicopter to board it
const NOTE_KEEP := 40.0          # real seconds a note stays up unless he walks off
const MAIN_TYPES := ["ruin_lab", "ruin_bunkhouse", "ruin_shed"]
const EXTRA_TYPES := ["ruin_tank", "ruin_truck", "ruin_shed"]
const SEARCHABLE := ["ruin_lab", "ruin_bunkhouse", "ruin_shed", "ruin_truck"]
const RELAY := "ruin_relay"
const GARAGE := "ruin_garage"
const TRUCK_PARTS := ["battery", "fan belt", "spark plugs"]
## Where in the garage things lie, in the model's own space (meters; the bay opens
## toward +x). Each holds one part. The bench also has the mechanic's note.
const GARAGE_SPOTS := [
	{"id": "bench", "name": "workbench", "at": Vector2(0.9, -2.45), "part": "fan belt"},
	{"id": "boxes", "name": "boxes by the back wall", "at": Vector2(-1.7, 1.3), "part": "battery"},
	{"id": "crate", "name": "crate by the door", "at": Vector2(0.85, 2.25), "part": "spark plugs"}]
const TRUCK_AT := Vector2(0.4, -1.1)   # where the truck stands in the bay, nose out
const TRUCK_REACH := 3.2               # meters from the truck's middle to work on it or get in
const GARAGE_NOTE := "garage_1"
const NOTES_PATH := "res://assets/outpost/notes.json"
const CRATE_MODEL := "res://assets/environment/supply_crate.res"

## Placed on this island (saved). Sites: {"type", "o": origin, "r", "crate": cell
## or NO_CELL, "rounds", "part", "searched"}; the first is the relay.
static var placed := false
static var sites: Array[Dictionary] = []
static var pad := ParkMap.NO_CELL      # where the helicopter lands
static var have: Array[String] = []    # parts in his pack
static var read: Array[String] = []    # note ids read, in the order found
static var evac := ""                  # "", "called", "landed"
static var evac_t := 0.0
static var called_at := 0.0            # his alive_time when he called
static var rescues := 0
static var best_rescue := 0.0          # fewest game-seconds on foot to a rescue
## The note on screen: {"id", "t"} (real seconds left), and where he read it.
static var truck_have: Array[String] = []   # the truck's parts in his pack or fitted
static var truck_fixed := false
static var spots_done: Array[String] = []   # GARAGE_SPOTS ids searched
static var truck_pos := Vector3.INF         # where he left it (INF: in the garage)
static var truck_heading := 0.0
static var garage_tried := false            # placed on an island whose ruins came before the garage
static var truck: Vehicle
static var reading: Dictionary = {}
static var _read_at := Vector3.ZERO
static var _notes: Array = []          # notes.json, loaded once
static var _crates: Node3D
static var _flight: Node3D
static var _ticker: Node


static func reset() -> void:
	placed = false
	sites = []
	pad = ParkMap.NO_CELL
	have = []
	read = []
	evac = ""
	evac_t = 0.0
	called_at = 0.0
	rescues = 0
	best_rescue = 0.0
	reading = {}
	truck_have = []
	truck_fixed = false
	spots_done = []
	truck_pos = Vector3.INF
	truck_heading = 0.0
	garage_tried = false
	truck = null
	_crates = null
	_flight = null
	_ticker = null


static func active() -> bool:
	return Game.has(&"outpost") and placed and not sites.is_empty()


# --- Placing the ruins ------------------------------------------------------------

## Once the park stands: places the ruins if this island has none yet, and draws
## the crates. Never in a mission (its island is kept as designed).
static func settle(parent: Node) -> void:
	if not Game.has(&"outpost"):
		return
	if not placed:
		_place()
	elif garage_site().is_empty() and not garage_tried and not sites.is_empty():
		# An island whose ruins came before the garage: it gets one now.
		var rng := Sim.island_rng("garage", [Game.map.n])
		var g := _place_garage(rng)
		if not g.is_empty():
			_overgrow_site(g, rng)
			Game.map.trees_changed.emit()
	garage_tried = true
	_ticker = _Ticker.new()
	parent.add_child(_ticker)
	_show_crates(parent)
	_show_truck()
	var hud: Variant = parent.get("hud")
	if hud is Hud and (hud as Hud)._survival != null:
		(hud as Hud)._survival.get_parent().add_child(NoteView.new())
	if evac == "landed":
		_send_flight(true)


## Where the way off the island is (`GoalMark`): the relay, and the helicopter
## once it is down. Compass only: neither is on the minimap (a choice for Matt).
static func marks() -> Array[GoalMark]:
	var out: Array[GoalMark] = []
	if not active():
		return out
	var b := building_of(sites[0])
	if b != null:
		out.append(GoalMark.at(b.global_position, "Radio relay", Color(0.75, 0.95, 0.75)).on_map("spot", b.global_position))
	if evac == "landed" and _flight != null and is_instance_valid(_flight):
		out.append(GoalMark.at(_flight.global_position, "Helicopter", Color(1.0, 0.9, 0.5)).on_map("spot", _flight.global_position))
	return out


## The number of sites besides the relay: about one per 8,000 cells.
static func site_count(n: int) -> int:
	return clampi(roundi(float(n * n) / 8000.0), 4, 12)


static func _place() -> void:
	var map := Game.map
	var n := map.n
	var rng := Sim.island_rng("outpost", [n])
	var landing := map.terrain.landing_cell()
	var home := _home()
	placed = true
	sites = []
	# The relay: the highest ground a 4 x 4 footprint fits on, joined to the landing.
	var best := ParkMap.NO_CELL
	var best_h := -INF
	var size: Vector2i = Game.BUILDINGS[RELAY]["size"]
	for z in range(4, n - 8, 2):
		for x in range(4, n - 8, 2):
			var c := Vector2i(x, z)
			var h := map.terrain.cell_height(c)
			if h <= best_h or map.region_of(c) != home or not _summit_ok(c, size):
				continue
			best = c
			best_h = h
	if best == ParkMap.NO_CELL:
		return
	var relay := _put(RELAY, best, rng.randi_range(0, 3))
	relay["searched"] = false
	sites.append(relay)
	pad = _pad_near(best + size / 2, rng)
	# The other sites, spread out, none near the landing or the relay.
	var want := site_count(n)
	var spacing := float(n) / sqrt(float(want + 1)) * 0.6
	var tries := 0
	var mains := 0
	while mains < want and tries < 3000:
		tries += 1
		var c := Vector2i(rng.randi_range(6, n - 12), rng.randi_range(6, n - 12))
		if c.distance_to(landing) < 30.0 or map.region_of(c) != home:
			continue
		var crowded := false
		for s: Dictionary in sites:
			if c.distance_to(s["o"]) < spacing:
				crowded = true
				break
		if crowded:
			continue
		var t: String = MAIN_TYPES[mains % MAIN_TYPES.size()]
		var r := rng.randi_range(0, 3)
		if not map.footprint_ok(c, Building.footprint(t, r)):
			continue
		var s := _put(t, c, r)
		s["crate"] = _crate_cell(s)
		s["rounds"] = rng.randi_range(CRATE_LEAST, CRATE_MOST)
		sites.append(s)
		mains += 1
		# Now and then something else of the station beside it.
		for k in rng.randi_range(0, 2):
			var et: String = EXTRA_TYPES[rng.randi_range(0, EXTRA_TYPES.size() - 1)]
			for attempt in 12:
				var er := rng.randi_range(0, 3)
				var off := Vector2i(rng.randi_range(-10, 10), rng.randi_range(-10, 10))
				if absi(off.x) < 6 and absi(off.y) < 6:
					continue
				var ec := c + off
				if map.in_bounds(ec) and map.region_of(ec) == home and map.footprint_ok(ec, Building.footprint(et, er)):
					sites.append(_put(et, ec, er))
					break
	_place_garage(rng)
	garage_tried = true
	# The radio's parts, one to a site, from sites spread from near to far.
	var holders: Array[Dictionary] = []
	for s: Dictionary in sites:
		if String(s["type"]) in SEARCHABLE:
			holders.append(s)
	holders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return Vector2(a["o"]).distance_to(landing) < Vector2(b["o"]).distance_to(landing))
	var k := 0
	for part: String in PARTS:
		if holders.is_empty():
			break
		var lo := k * holders.size() / PARTS.size()
		var hi := maxi(lo, (k + 1) * holders.size() / PARTS.size() - 1)
		var pick := rng.randi_range(lo, mini(hi, holders.size() - 1))
		while pick < holders.size() and String(holders[pick]["part"]) != "":
			pick += 1
		if pick >= holders.size():
			pick = 0
			while String(holders[pick]["part"]) != "":
				pick += 1
		holders[pick]["part"] = part
		k += 1
	_overgrow(rng)


## A summit is rarely level: the relay takes ground up to RELAY_SLOPE meters
## out of level across its footprint (the site is leveled for it).
const RELAY_SLOPE := 7.0


static func _summit_ok(o: Vector2i, size: Vector2i) -> bool:
	var map := Game.map
	var lo := INF
	var hi := -INF
	for z in range(o.y, o.y + size.y):
		for x in range(o.x, o.x + size.x):
			var c := Vector2i(x, z)
			if not map.in_bounds(c) or not map.is_walkable(c):
				return false
			var h := map.terrain.cell_height(c)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return hi - lo < RELAY_SLOPE


static func _put(t: String, o: Vector2i, r: int) -> Dictionary:
	var b := BuildTool.spawn_building(t, o, r)
	return {"type": t, "o": o, "r": r, "crate": ParkMap.NO_CELL, "rounds": 0, "part": "", "searched": false, "b": b}


## The land the landing is on: where the ruins, the relay and the garage stand.
static func _home() -> int:
	return Game.map.region_of(_dry_near(Game.map.terrain.landing_cell()))


static func _dry_near(c: Vector2i) -> Vector2i:
	var map := Game.map
	var o := ParkMap.first_in_rings(c, 29, func(at: Vector2i) -> bool: return map.in_bounds(at) and map.is_walkable(at))
	return o if o != ParkMap.NO_CELL else c


## A walkable cell beside the building's front, for its crate.
static func _crate_cell(s: Dictionary) -> Vector2i:
	var map := Game.map
	var f := Building.front_cell(String(s["type"]), s["o"], int(s["r"]))
	for o: Vector2i in [f + Vector2i(1, 0), f + Vector2i(-1, 0), f, f + Vector2i(0, 1), f + Vector2i(0, -1)]:
		if map.in_bounds(o) and map.is_walkable(o) and map.bld[map.idx_v(o)] == null:
			return o
	return f


## Open, level ground for the helicopter some way from the relay.
static func _pad_near(c: Vector2i, rng: RandomNumberGenerator) -> Vector2i:
	var map := Game.map
	for d in range(6, 30):
		for t in 24:
			var a := float(t) / 24.0 * TAU + rng.randf() * 0.2
			var o := c + Vector2i(roundi(cos(a) * d), roundi(sin(a) * d))
			if map.in_bounds(o) and map.footprint_ok(o - Vector2i(2, 2), Vector2i(5, 5)):
				return o
	return _dry_near(c + Vector2i(6, 0))


## Woods grown in close round each building: most cells within a few of its walls.
static func _overgrow(rng: RandomNumberGenerator) -> void:
	for s: Dictionary in sites:
		_overgrow_site(s, rng)
	Game.map.trees_changed.emit()


static func _overgrow_site(s: Dictionary, rng: RandomNumberGenerator) -> void:
	var map := Game.map
	var o: Vector2i = s["o"]
	var size := Building.footprint(String(s["type"]), int(s["r"]))
	var crate: Vector2i = s["crate"]
	if String(s["type"]) == RELAY:
		# The summit is kept bare round the mast, so it shows from afar.
		for z in range(o.y - 5, o.y + size.y + 5):
			for x in range(o.x - 5, o.x + size.x + 5):
				var q := Vector2i(x, z)
				if map.in_bounds(q) and map.tree[map.idx_v(q)] != 0:
					map.tree[map.idx_v(q)] = 0
					map._tree_changed(q)
		return
	var reach := 5
	for z in range(o.y - reach, o.y + size.y + reach):
		for x in range(o.x - reach, o.x + size.x + reach):
			var c := Vector2i(x, z)
			if not map.in_bounds(c) or c.distance_to(crate) < 2.5 or (pad != ParkMap.NO_CELL and c.distance_to(pad) < 4.0):
				continue
			var dx := maxi(maxi(o.x - x, x - (o.x + size.x - 1)), 0)
			var dz := maxi(maxi(o.y - z, z - (o.y + size.y - 1)), 0)
			var d := maxi(dx, dz)
			if d <= 1 or ((d <= 3 or String(s["type"]) == GARAGE) and _at_door(s, c)):
				continue
			var chance := 0.3 if d <= 3 else 0.18
			if rng.randf() < chance:
				map.add_tree(c, false)


## The cells right in front of the building's front, kept clear.
static func _at_door(s: Dictionary, c: Vector2i) -> bool:
	if String(s["type"]) == GARAGE:
		# The way out of the bay is kept open for the truck.
		var local := Building.to_local_xz(GARAGE, s["o"], int(s["r"]), (Vector2(c) + Vector2(0.5, 0.5)) * Game.CELL)
		return local.x > 0.0 and absf(local.y) < 5.0
	return c.distance_to(Building.front_cell(String(s["type"]), s["o"], int(s["r"]))) < 2.5


# --- The old garage and its truck ------------------------------------------------------

## The garage's site ({} if this island has none).
static func garage_site() -> Dictionary:
	for s: Dictionary in sites:
		if String(s["type"]) == GARAGE:
			return s
	return {}


## One garage, a fair walk from the landing, on open ground with room in front of
## its bay to drive out.
static func _place_garage(rng: RandomNumberGenerator) -> Dictionary:
	var map := Game.map
	var n := map.n
	var landing := map.terrain.landing_cell()
	var home := _home()
	var size: Vector2i = Game.BUILDINGS[GARAGE]["size"]
	# Open country suits a truck: of the places that fit, the one with the fewest trees about.
	var best := ParkMap.NO_CELL
	var best_r := 0
	var best_trees := 1 << 30
	var found := 0
	for tries in 20000:
		if found >= 200:
			break
		var c := Vector2i(rng.randi_range(8, n - 14), rng.randi_range(8, n - 14))
		var far := c.distance_to(landing)
		if far < n * 0.18 or far > n * 0.6 or map.region_of(c) != home:
			continue
		var crowded := false
		for s: Dictionary in sites:
			if c.distance_to(s["o"]) < 14.0:
				crowded = true
				break
		if crowded:
			continue
		var r := rng.randi_range(0, 3)
		if not map.footprint_ok(c, Building.footprint(GARAGE, r)) or not _garage_ground_ok(c, r):
			continue
		found += 1
		var trees := _trees_about(c + size / 2, 30)
		if trees < best_trees:
			best = c
			best_r = r
			best_trees = trees
	if best == ParkMap.NO_CELL:
		return {}
	var g := _put(GARAGE, best, best_r)
	sites.append(g)
	# The bay and the way out are bare ground.
	for q in _garage_clear_cells(g):
		var i := map.idx_v(q)
		if map.tree[i] != 0 or map.rock[i] != 0:
			map.tree[i] = 0
			map.rock[i] = 0
			map._tree_changed(q)
	return g


## Trees, rocks and water within `reach` cells of c (every third cell).
static func _trees_about(c: Vector2i, reach: int) -> int:
	var map := Game.map
	var count := 0
	for z in range(c.y - reach, c.y + reach + 1, 3):
		for x in range(c.x - reach, c.x + reach + 1, 3):
			var q := Vector2i(x, z)
			if not map.in_bounds(q):
				count += 1
				continue
			var i := map.idx_v(q)
			if map.tree[i] != 0 or map.rock[i] != 0 or map.water[i] != 0:
				count += 1
	return count


## Cells in the bay and in front of it, out to EXIT meters.
const EXIT := 9.0

static func _garage_clear_cells(s: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var o: Vector2i = s["o"]
	var r := int(s["r"])
	for z in range(o.y - 6, o.y + 10):
		for x in range(o.x - 6, o.x + 10):
			var c := Vector2i(x, z)
			if not Game.map.in_bounds(c):
				continue
			var local := Building.to_local_xz(GARAGE, o, r, (Vector2(c) + Vector2(0.5, 0.5)) * Game.CELL)
			if local.x > -Game.CELL and local.x < 4.0 + EXIT and absf(local.y) < (2.0 if local.x < 4.0 else 4.0):
				out.append(c)
	return out


## The ground in front of the bay is dry, open and not too steep for the truck.
static func _garage_ground_ok(o: Vector2i, r: int) -> bool:
	var map := Game.map
	var lo := INF
	var hi := -INF
	for d: float in [5.0, 7.0, 9.0]:
		for side: float in [-1.0, 1.0]:
			var w := Building.to_world_xz(GARAGE, o, r, Vector2(d, side))
			var c := map.world_to_cell(Vector3(w.x, 0.0, w.y))
			if not map.in_bounds(c) or not map.is_walkable(c):
				return false
			var h := map.terrain.cell_height(c)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return hi - lo < 2.5


## Where one of GARAGE_SPOTS lies, in the world.
static func spot_pos(s: Dictionary, spot: Dictionary) -> Vector3:
	var w := Building.to_world_xz(GARAGE, s["o"], int(s["r"]), spot["at"])
	return Vector3(w.x, Game.map.ground_y(w.x, w.y), w.y)


## Where the truck stands in the bay, and its heading (nose out of the bay).
static func truck_home(s: Dictionary) -> Array:
	var w := Building.to_world_xz(GARAGE, s["o"], int(s["r"]), TRUCK_AT)
	var a := int(s["r"]) * PI * 0.5
	return [Vector3(w.x, Game.map.ground_y(w.x, w.y), w.y), atan2(cos(a), -sin(a))]


## Draws the truck where it was left (or in the bay).
static func _show_truck() -> void:
	var s := garage_site()
	if s.is_empty():
		return
	if truck != null and is_instance_valid(truck):
		truck.drive.retire()
		truck.queue_free()
	truck = Vehicle.new()
	truck.name = "OldTruck"
	truck.setup("old_truck", null)
	Game.entities.add_child(truck)
	_park_truck(s)


static func _park_truck(s: Dictionary) -> void:
	if truck == null or not is_instance_valid(truck):
		return
	if truck_pos == Vector3.INF:
		var home := truck_home(s)
		truck.park_at(home[0], home[1])
	else:
		truck.park_at(Vector3(truck_pos.x, Game.map.ground_y(truck_pos.x, truck_pos.z), truck_pos.z), truck_heading)


static func truck_line() -> String:
	var left: Array[String] = []
	for p: String in TRUCK_PARTS:
		if not truck_have.has(p):
			left.append(p)
	if left.is_empty():
		return "You have all the truck needs."
	return "The truck still needs %s." % _and_list(left)


static func _and_list(xs: Array[String]) -> String:
	var named: Array[String] = []
	for x in xs:
		named.append(("a " if x != "spark plugs" else "") + x)
	if named.size() == 1:
		return named[0]
	return "%s and %s" % [", ".join(named.slice(0, named.size() - 1)), named[-1]]


static func search_spot(pl: Player, s: Dictionary, spot: Dictionary) -> void:
	pl.gesture("interact")
	var id := String(spot["id"])
	spots_done.append(id)
	var part := String(spot["part"])
	var found: Array[String] = []
	if part != "" and not truck_have.has(part) and not truck_fixed:
		truck_have.append(part)
		found.append({"battery": "a truck battery, still in its wrapping",
			"fan belt": "a fan belt on a nail", "spark plugs": "a box of spark plugs"}.get(part, part))
	if id == "bench":
		var note := note_by_id(GARAGE_NOTE)
		if not note.is_empty():
			show_note(pl, note)
			found.append("a note")
	if found.is_empty():
		pl.say("You", "Rust, leaf litter and nothing of use.")
		return
	pl.say("You", "You find %s." % " and ".join(found))
	if part != "" and not truck_fixed:
		Game.post("Found the truck's %s. %s" % [part, truck_line()], "good", true)


## F at the truck: fit what he has, and once it is whole, start it.
static func work_on_truck(pl: Player) -> void:
	if truck_fixed:
		if truck != null and is_instance_valid(truck):
			pl.take_controls(truck)
		return
	if truck_have.size() < TRUCK_PARTS.size():
		pl.say("You", "The hood is up and the engine bay half empty. %s The garage may still have them." % truck_line())
		return
	pl.gesture("interact")
	truck_fixed = true
	pl.say("You", "You fit the battery, the belt and the plugs. It turns over on the fourth try and settles into a rough idle.")
	Game.post("The old truck runs. %s at the truck drives it, %s again gets out." % [Keys.short("use"), Keys.short("use")], "good")


static func _truck_gap(pl: Player) -> float:
	if truck == null or not is_instance_valid(truck):
		return INF
	return Vector2(truck.position.x - pl.position.x, truck.position.z - pl.position.z).length()


# --- The crates ----------------------------------------------------------------------

static func _show_crates(parent: Node) -> void:
	if Game.no_draw:
		return
	if _crates != null and is_instance_valid(_crates):
		_crates.queue_free()
	_crates = Node3D.new()
	_crates.name = "SupplyCrates"
	parent.add_child(_crates)
	var mesh: Mesh = load(CRATE_MODEL) if ResourceLoader.exists(CRATE_MODEL) else _box_mesh()
	for s: Dictionary in sites:
		var c: Vector2i = s["crate"]
		if c == ParkMap.NO_CELL:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var p := Game.map.cell_center(c)
		p.y = Game.map.ground_y(p.x, p.z)
		mi.position = p
		mi.rotation.y = int(s["r"]) * PI * 0.5 + 0.3
		mi.visibility_range_end = 160.0
		_crates.add_child(mi)


static func _box_mesh() -> Mesh:
	var m := BoxMesh.new()
	m.size = Vector3(1.0, 0.5, 0.6)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.34, 0.22)
	m.material = mat
	var mb := ArrayMesh.new()
	var arrays := m.get_mesh_arrays()
	for i in arrays[Mesh.ARRAY_VERTEX].size():
		arrays[Mesh.ARRAY_VERTEX][i].y += 0.25
	mb.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mb.surface_set_material(0, mat)
	return mb


static func crate_pos(s: Dictionary) -> Vector3:
	var p := Game.map.cell_center(s["crate"])
	p.y = Game.map.ground_y(p.x, p.z)
	return p


# --- Using them ------------------------------------------------------------------------

static func building_of(s: Dictionary) -> Building:
	var b: Building = Game.live(s.get("b"))
	if b != null:
		return b
	var map := Game.map
	if map.in_bounds(s["o"]):
		b = Game.live(map.bld[map.idx_v(s["o"])])
		if b != null and b.type == String(s["type"]):
			s["b"] = b
			return b
	return null


## Meters from p to the nearest point of the site's footprint (INF if it is gone).
static func _gap(s: Dictionary, p: Vector3) -> float:
	if building_of(s) == null:
		return INF
	var size := Building.footprint(String(s["type"]), int(s["r"]))
	var o: Vector2i = s["o"]
	var lo := Game.map.cell_center(o) - Vector3(Game.CELL, 0, Game.CELL) * 0.5
	var hi := lo + Vector3(size.x, 0, size.y) * Game.CELL
	var dx := maxf(maxf(lo.x - p.x, p.x - hi.x), 0.0)
	var dz := maxf(maxf(lo.z - p.z, p.z - hi.z), 0.0)
	return Vector2(dx, dz).length()


static func site_name(t: String) -> String:
	return String(Game.BUILDINGS[t]["name"]).to_lower()


## What F would do here (Survival.target asks first): {} if nothing.
static func target(pl: Player) -> Dictionary:
	if not active():
		return {}
	if evac == "landed" and _flight != null and is_instance_valid(_flight) and pl.position.distance_to(_flight.global_position) < BOARD_REACH:
		return {"obj": null, "prompt": "F: board the helicopter", "survival": "outpost", "do": "board"}
	if _truck_gap(pl) < TRUCK_REACH:
		if truck_fixed:
			return {"obj": null, "prompt": "F: drive the truck", "survival": "outpost", "do": "truck"}
		if truck_have.size() >= TRUCK_PARTS.size():
			return {"obj": null, "prompt": "F: fit the parts and start the truck", "survival": "outpost", "do": "truck"}
	var g := garage_site()
	if not g.is_empty():
		var best := {}
		var best_d := REACH
		for spot: Dictionary in GARAGE_SPOTS:
			var d := Vector2(pl.position.x, pl.position.z).distance_to(Vector2(spot_pos(g, spot).x, spot_pos(g, spot).z))
			if d < best_d and not spots_done.has(String(spot["id"])):
				best = spot
				best_d = d
		if not best.is_empty():
			return {"obj": null, "prompt": "F: search the %s" % best["name"], "survival": "outpost", "do": "spot", "spot": String(best["id"])}
	if _truck_gap(pl) < TRUCK_REACH:
		return {"obj": null, "prompt": "F: look at the truck", "survival": "outpost", "do": "truck"}
	var empty: Dictionary = {}
	for i in sites.size():
		var s := sites[i]
		if s["crate"] != ParkMap.NO_CELL and pl.position.distance_to(crate_pos(s)) < REACH:
			if int(s["rounds"]) > 0 and pl.rifle != null and pl.rifle.spare < SPARE_MOST:
				return {"obj": null, "prompt": "F: open the supply crate", "survival": "outpost", "do": "crate", "site": i}
			empty = {"obj": null, "prompt": "An empty supply crate"}
	for i in sites.size():
		var s := sites[i]
		var t := String(s["type"])
		if _gap(s, pl.position) > REACH:
			continue
		if t == RELAY:
			var line := "F: use the radio"
			if evac == "called":
				line = "The helicopter is on its way. About %s." % Survival.span(evac_t)
			elif evac == "landed":
				line = "The helicopter is down by the mast."
			elif have.size() >= PARTS.size():
				line = "F: call for evacuation"
			return {"obj": null, "prompt": line, "survival": "outpost", "do": "relay", "site": i}
		if t in SEARCHABLE and not bool(s["searched"]):
			return {"obj": null, "prompt": "F: search the %s" % site_name(t), "survival": "outpost", "do": "search", "site": i}
	return empty


static func use(pl: Player, t: Dictionary) -> void:
	var i := int(t.get("site", -1))
	match String(t.get("do", "")):
		"crate":
			if i >= 0 and i < sites.size():
				_open_crate(pl, sites[i])
		"search":
			if i >= 0 and i < sites.size():
				search(pl, sites[i])
		"relay":
			radio(pl)
		"board":
			rescue(pl)
		"truck":
			work_on_truck(pl)
		"spot":
			var g := garage_site()
			for spot: Dictionary in GARAGE_SPOTS:
				if String(spot["id"]) == String(t.get("spot", "")) and not g.is_empty():
					search_spot(pl, g, spot)


static func _open_crate(pl: Player, s: Dictionary) -> void:
	var rifle := pl.rifle
	if rifle == null:
		return
	pl.gesture("pick_up")
	var room := SPARE_MOST - rifle.spare
	if room <= 0:
		pl.say("You", "You can carry no more rounds.")
		return
	var got := mini(int(s["rounds"]), room)
	s["rounds"] = int(s["rounds"]) - got
	rifle.spare += got
	pl.say("You", "%d rifle rounds in the crate. You have %d spare.%s" % [got, rifle.spare,
		" Some are left." if int(s["rounds"]) > 0 else ""])


static func search(pl: Player, s: Dictionary) -> void:
	pl.gesture("interact")
	s["searched"] = true
	var found: Array[String] = []
	var part := String(s["part"])
	if part != "" and not have.has(part):
		have.append(part)
		found.append("the radio's %s (%d of %d)" % [part, have.size(), PARTS.size()])
	var note := note_for(s)
	if not note.is_empty():
		show_note(pl, note)
		found.append("a note")
	if found.is_empty():
		pl.say("You", "Rust, leaf litter and nothing of use.")
	else:
		pl.say("You", "You find %s." % " and ".join(found))
	if part != "":
		Game.post("Found the radio's %s. %s" % [part, parts_line()], "good", true)


static func parts_line() -> String:
	if have.size() >= PARTS.size():
		return "The radio is whole. Call from the relay on the summit."
	var left: Array[String] = []
	for p: String in PARTS:
		if not have.has(p):
			left.append(p)
	return "Still missing: %s." % ", ".join(left)


static func radio(pl: Player) -> void:
	var relay_note := note_by_id("relay")
	if not relay_note.is_empty() and not read.has("relay"):
		show_note(pl, relay_note)
	if evac != "":
		return
	if have.size() < PARTS.size():
		pl.say("You", "The radio set is stripped. %s" % parts_line())
		return
	pl.gesture("interact")
	evac = "called"
	evac_t = EVAC_WAIT
	called_at = pl.alive_time
	pl.say("Coast station", "We hear you. A helicopter will reach you in about %s. Wait by the mast." % Survival.span(EVAC_WAIT))
	Game.post("You called the coast station. A helicopter lands by the relay in about %s. Stay alive until then." % Survival.span(EVAC_WAIT), "good")


## He boards: the end of this run.
static func rescue(pl: Player) -> void:
	if evac != "landed":
		return
	rescues += 1
	var t := pl.alive_time
	var first := best_rescue <= 0.0
	var record := Runs.beats(t, best_rescue, true)
	best_rescue = t if record else best_rescue
	Survival.end_life(pl)
	if _flight != null and is_instance_valid(_flight):
		_flight.call("leave", true)
	evac = ""
	Game.post("Rescued after %s on foot (kills: %s).%s The island is as you found it: the parts, the crates and the truck are back where they were." % [
		Survival.span(t), Survival.kills_text(pl.life_kills), " Your fastest rescue." if record and not first else ""], "good")
	new_run()
	Survival.new_life(pl)


## Parts back in their buildings and the crates full again. Notes stay read.
static func new_run() -> void:
	have = []
	evac = ""
	evac_t = 0.0
	var rng := Sim.island_rng("crates", [rescues])
	for s: Dictionary in sites:
		s["searched"] = false
		if s["crate"] != ParkMap.NO_CELL:
			s["rounds"] = rng.randi_range(CRATE_LEAST, CRATE_MOST)
	# The truck back in the garage, its parts back where they lay.
	truck_have = []
	truck_fixed = false
	spots_done = []
	truck_pos = Vector3.INF
	var g := garage_site()
	if not g.is_empty():
		_park_truck(g)


## Each game-step (`_Ticker`): the helicopter's clock, the note on screen.
static func tick(delta: float) -> void:
	var pl := Game.player
	if not reading.is_empty():
		reading["t"] = float(reading["t"]) - delta
		if float(reading["t"]) <= 0.0 or pl == null or pl.position.distance_to(_read_at) > 4.0 or not Survival.active(pl):
			reading = {}
	var dt := Game.sim_dt(delta)
	if evac == "called" and dt > 0.0:
		evac_t -= dt
		if evac_t <= 0.0:
			_send_flight()
	elif evac == "landed" and (_flight == null or not is_instance_valid(_flight)):
		_send_flight(true)


static func _send_flight(on_ground := false) -> void:
	if _flight != null and is_instance_valid(_flight):
		return
	var f := EvacFlight.new()
	_flight = f
	Game.entities.add_child(f)
	var at := Game.map.cell_center(pad)
	at.y = Game.map.ground_y(at.x, at.z)
	f.setup(at, EVAC_STAY if evac != "landed" else maxf(evac_t, 30.0), on_ground)


## EvacFlight: it is down by the mast.
static func landed() -> void:
	evac = "landed"
	evac_t = EVAC_STAY
	Game.post("The helicopter is down by the relay. It waits %s." % Survival.span(EVAC_STAY), "good")


## EvacFlight: it gave up waiting and left without him.
static func left_without() -> void:
	if evac != "landed":
		return
	evac = ""
	evac_t = 0.0
	_flight = null
	Game.post("The helicopter could not wait any longer and left. Call again from the relay.", "warn")


# --- Notes ------------------------------------------------------------------------------

static func notes() -> Array:
	if _notes.is_empty() and FileAccess.file_exists(NOTES_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(NOTES_PATH))
		if parsed is Dictionary:
			_notes = (parsed as Dictionary).get("notes", [])
	return _notes


static func note_by_id(id: String) -> Dictionary:
	for n: Dictionary in notes():
		if String(n.get("id", "")) == id:
			return n
	return {}


## The story notes (all but the relay's card) go to the searchable sites by their
## distance from the landing: worked out each time, so notes added to the file
## later find their places in parks already begun.
static func note_for(s: Dictionary) -> Dictionary:
	var story: Array = []
	for n: Dictionary in notes():
		if not String(n.get("id", "")) in ["relay", GARAGE_NOTE]:
			story.append(n)
	if story.is_empty():
		return {}
	var landing := Vector2(Game.map.terrain.landing_cell())
	var order: Array[Dictionary] = []
	for o: Dictionary in sites:
		if String(o["type"]) in SEARCHABLE:
			order.append(o)
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return Vector2(a["o"]).distance_to(landing) < Vector2(b["o"]).distance_to(landing))
	var k := order.find(s)
	return story[k] if k >= 0 and k < story.size() else {}


static func show_note(pl: Player, n: Dictionary) -> void:
	var id := String(n.get("id", ""))
	reading = {"id": id, "t": NOTE_KEEP}
	_read_at = pl.position
	if not read.has(id):
		read.append(id)
		# Kept in the Journal to read again (Matt, 2026-12-13), as the park's
		# story and staff are.
		if Game.plot != null:
			Game.plot.write("Note: %s" % n.get("title", ""), String(n.get("text", "")))


## J on foot: the notes read so far, one after another, then closed.
static func next_note(pl: Player) -> void:
	if read.is_empty():
		pl.say("You", "You have found no notes yet.")
		return
	var k := read.find(String(reading.get("id", ""))) if not reading.is_empty() else -1
	if k >= read.size() - 1 and not reading.is_empty():
		reading = {}
		return
	reading = {"id": read[k + 1], "t": NOTE_KEEP, "list": true}
	_read_at = pl.position


# --- Saving ---------------------------------------------------------------------------

static func to_dict() -> Dictionary:
	var rows: Array = []
	for s: Dictionary in sites:
		var o: Vector2i = s["o"]
		var c: Vector2i = s["crate"]
		rows.append([s["type"], o.x, o.y, s["r"], c.x, c.y, s["rounds"], s["part"], 1 if s["searched"] else 0])
	var pl := Game.player
	return {"placed": placed, "sites": rows, "pad": [pad.x, pad.y], "have": have, "read": read,
		"evac": evac, "evac_t": snappedf(evac_t, 0.1), "called_at": called_at, "rescues": rescues, "best": best_rescue,
		"truck": _truck_dict(),
		"spare": pl.rifle.spare if pl != null and pl.rifle != null else START_SPARE,
		"rounds": pl.rifle.rounds if pl != null and pl.rifle != null else Rifle.MAG}


static var _pending: Dictionary = {}


static func _truck_dict() -> Dictionary:
	var at := truck_pos
	var h := truck_heading
	if truck != null and is_instance_valid(truck) and (truck_fixed or truck_pos != Vector3.INF):
		at = truck.position
		h = truck.drive.heading
	var d := {"have": truck_have, "fixed": truck_fixed, "spots": spots_done, "tried": garage_tried}
	if at != Vector3.INF:
		d["at"] = [snappedf(at.x, 0.01), snappedf(at.z, 0.01), snappedf(h, 0.001)]
	return d


static func from_dict(d: Dictionary) -> void:
	reset()
	if d.is_empty():
		return
	placed = bool(d.get("placed", false))
	for row: Array in d.get("sites", []):
		sites.append({"type": String(row[0]), "o": Vector2i(int(row[1]), int(row[2])), "r": int(row[3]),
			"crate": Vector2i(int(row[4]), int(row[5])), "rounds": int(row[6]), "part": String(row[7]), "searched": int(row[8]) == 1})
	var p: Array = d.get("pad", [-1, -1])
	pad = Vector2i(int(p[0]), int(p[1]))
	for x: Variant in d.get("have", []):
		have.append(String(x))
	for x: Variant in d.get("read", []):
		read.append(String(x))
	evac = String(d.get("evac", ""))
	evac_t = float(d.get("evac_t", 0.0))
	called_at = float(d.get("called_at", 0.0))
	rescues = int(d.get("rescues", 0))
	best_rescue = float(d.get("best", 0.0))
	var tr: Dictionary = d.get("truck", {})
	for x: Variant in tr.get("have", []):
		truck_have.append(String(x))
	truck_fixed = bool(tr.get("fixed", false))
	for x: Variant in tr.get("spots", []):
		spots_done.append(String(x))
	garage_tried = bool(tr.get("tried", false))
	var at: Array = tr.get("at", [])
	if at.size() == 3:
		truck_pos = Vector3(float(at[0]), 0.0, float(at[1]))
		truck_heading = float(at[2])
	_pending = {"spare": int(d.get("spare", START_SPARE)), "rounds": int(d.get("rounds", Rifle.MAG))}
	if Game.player != null:
		restore(Game.player)


## His rounds come back once he stands (Player._ready, or loading after it).
static func restore(pl: Player) -> void:
	if pl == null or pl.rifle == null or _pending.is_empty():
		return
	pl.rifle.spare = int(_pending["spare"])
	pl.rifle.rounds = clampi(int(_pending["rounds"]), 0, Rifle.MAG)
	_pending = {}


class _Ticker extends Node:
	func _process(delta: float) -> void:
		Outpost.tick(delta)
