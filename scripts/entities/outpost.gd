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
	_crates = null
	_flight = null
	_ticker = null


static func active() -> bool:
	return Game.reserve and placed and not sites.is_empty()


# --- Placing the ruins ------------------------------------------------------------

## Once the park stands: places the ruins if this island has none yet, and draws
## the crates. Never in a mission (its island is kept as designed).
static func settle(parent: Node) -> void:
	if not Game.reserve or (Game.mission != null and is_instance_valid(Game.mission)):
		return
	if not placed:
		_place()
	_ticker = _Ticker.new()
	parent.add_child(_ticker)
	_show_crates(parent)
	var hud: Variant = parent.get("hud")
	if hud is Hud and (hud as Hud)._survival != null:
		(hud as Hud)._survival.get_parent().add_child(NoteView.new())
	if evac == "landed":
		_send_flight(true)


## What the compass strip marks: the relay, and the helicopter once it is down.
static func marks() -> Array:
	var out: Array = []
	if not active():
		return out
	var b := building_of(sites[0])
	if b != null:
		out.append([b.global_position, "Radio relay", Color(0.75, 0.95, 0.75)])
	if evac == "landed" and _flight != null and is_instance_valid(_flight):
		out.append([_flight.global_position, "Helicopter", Color(1.0, 0.9, 0.5)])
	return out


## The number of sites besides the relay: about one per 8,000 cells.
static func site_count(n: int) -> int:
	return clampi(roundi(float(n * n) / 8000.0), 4, 12)


static func _place() -> void:
	var map := Game.map
	var n := map.n
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Game.island_seed, n, "outpost"])
	var landing := Vector2i(n / 2, 7)
	var home := map.region_of(_dry_near(landing))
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


static func _dry_near(c: Vector2i) -> Vector2i:
	var map := Game.map
	for d in 30:
		for dz in range(-d, d + 1):
			for dx in range(-d, d + 1):
				var o := c + Vector2i(dx, dz)
				if map.in_bounds(o) and map.is_walkable(o):
					return o
	return c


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
	var map := Game.map
	for s: Dictionary in sites:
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
			continue
		var reach := 5
		for z in range(o.y - reach, o.y + size.y + reach):
			for x in range(o.x - reach, o.x + size.x + reach):
				var c := Vector2i(x, z)
				if not map.in_bounds(c) or c.distance_to(crate) < 2.5 or (pad != ParkMap.NO_CELL and c.distance_to(pad) < 4.0):
					continue
				var dx := maxi(maxi(o.x - x, x - (o.x + size.x - 1)), 0)
				var dz := maxi(maxi(o.y - z, z - (o.y + size.y - 1)), 0)
				var d := maxi(dx, dz)
				if d <= 1 or (d <= 3 and _at_door(s, c)):
					continue
				var chance := 0.3 if d <= 3 else 0.18
				if rng.randf() < chance:
					map.add_tree(c, false)
	map.trees_changed.emit()


## The cells right in front of the building's front, kept clear.
static func _at_door(s: Dictionary, c: Vector2i) -> bool:
	return c.distance_to(Building.front_cell(String(s["type"]), s["o"], int(s["r"]))) < 2.5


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
	var record := first or t < best_rescue
	best_rescue = t if record else best_rescue
	pl.end_talk()
	pl.best_alive = maxf(pl.best_alive, pl.alive_time)
	pl.most_kills = maxi(pl.most_kills, Survival.kill_count(pl.life_kills))
	if _flight != null and is_instance_valid(_flight):
		_flight.call("leave", true)
	evac = ""
	Game.post("Rescued after %s on foot (kills: %s).%s The island is as you found it: the parts and the crates are back where they were." % [
		Survival.span(t), Survival.kills_text(pl.life_kills), " Your fastest rescue." if record and not first else ""], "good")
	new_run()
	var rig := pl.rig
	pl.revive()
	if rig != null and rig.walking():
		rig.toggle_walk()


## Parts back in their buildings and the crates full again. Notes stay read.
static func new_run() -> void:
	have = []
	evac = ""
	evac_t = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([Game.island_seed, rescues, "crates"])
	for s: Dictionary in sites:
		s["searched"] = false
		if s["crate"] != ParkMap.NO_CELL:
			s["rounds"] = rng.randi_range(CRATE_LEAST, CRATE_MOST)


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
		if String(n.get("id", "")) != "relay":
			story.append(n)
	if story.is_empty():
		return {}
	var landing := Vector2(Game.map.n / 2, 7)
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
		Game.post("Note: %s. %s" % [n.get("title", ""), n.get("text", "")], "info", true)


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
		"spare": pl.rifle.spare if pl != null and pl.rifle != null else START_SPARE,
		"rounds": pl.rifle.rounds if pl != null and pl.rifle != null else Rifle.MAG}


static var _pending: Dictionary = {}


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
