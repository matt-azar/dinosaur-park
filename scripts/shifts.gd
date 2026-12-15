class_name Shifts
extends Node
## Shifts and commutes (Matt, 2026-12-11: "for employees that don't have
## dialog trees, make them work in shifts. Have them come to and from the
## employee lodge buildings", and "have some of the off-duty employees
## occasionally walk around the park and go to restaurants". The pattern and
## the figures are ours).
##
## Every post in the Staff window (cleaners, landscapers, guest services,
## guards, rangers, mechanics, drivers and the security cart, but not Dave and
## Paula, who are with the park all day) is worked by two people in turn: an
## early shift from 06:00 to 14:00 and a late one from 14:00 to 22:00, each
## handover a little earlier or later for each post (`SPREAD`) so they do not
## all go at once. The two share one bed where the staff are housed (a lodge,
## a hotel room or the boat from the mainland, `Staff._house`), sleeping while
## the other works, so housing, wages and rent are as they were.
##
## Nobody leaves a post empty: the one coming on goes from where he sleeps to
## the one at work (to the building's door for a vehicle, and only while it is
## free there), on the paths and by the park bus where it saves a long walk
## (Matt, 2026-12-13, see Commuter), and they change over where they meet. The node at work keeps
## working and takes the newcomer's face and name, and the one going off walks
## home as a `Commuter`. Some go first to a restaurant, a stand, a shop, a
## decoration or for a walk (`AFTER_WORK`), and now and then one off duty comes
## out from a lodge or hotel to do the same (`OUTINGS`). Off duty they pay for
## what they buy like anyone. Nothing here is saved: a loaded park has everyone
## at work and the others asleep.

## The day's handovers, as `Game.day_time`: 06:00 and 14:00.
const CHANGES := [0.0, 0.5]
## Each post hands over up to this share of a day either side (about 25
## minutes of the clock), by a hash of the post.
const SPREAD := 0.025
## Past its time a handover that has not met happens where the newcomer
## stands (game-seconds): a worker far out on a job, a jeep that never stops.
const PATIENCE := 120.0
## Close enough to hand over on foot, and to a vehicle at its building.
const MEET := 3.0
const VEHICLE_MEET := 18.0
## The longest the one coming on sets out ahead of time (share of a day).
const LEAD_MOST := 0.2
## Of those going off, the share that goes somewhere in the park first.
const AFTER_WORK := 0.3
## Outings from a lodge or hotel per person off duty per shift.
const OUTINGS := 0.15
## How far an outing goes from where it starts (cells).
const OUTING_REACH := 90
## Game-seconds at each kind of place.
const STAYS := {"meal": 40.0, "hunger": 18.0, "thirst": 12.0, "souvenir": 20.0, "museum": 35.0, "": 16.0}

var commuters: Array[Commuter] = []
var handovers := 0     # since the park was loaded, for tests
var outings := 0
var arrived := 0       # off duty and gone home, for tests
var unmet := 0         # handovers made where the newcomer stood (they never met)
var bus_trips := 0     # rides on the park bus by those coming and going, for tests
var _posts := {}       # worker instance id -> {"w", "other", "done", "off", "due", "relief", "out"}
var _beds := {}        # worker instance id -> Building (null: the mainland)
var _tick := 0.0
var _made := 0         # posts made so far
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = Sim.seed_of("shifts")


## Once a tick (Staff's system, after those at work: docs/perf/tick-rest.md):
## the posts every half game-second, and everyone off duty on his way.
func sim_tick(dt: float) -> void:
	if not Game.has(&"staff") or Game.staff == null:
		return
	for c: Commuter in commuters.duplicate():   # (one who gets home leaves the list)
		if is_instance_valid(c) and not c.is_queued_for_deletion():
			if not c.stepping_aside(dt):   # standing aside for a vehicle (StaffWalker.make_way)
				c.sim_tick(dt)
			c.ticked()
	_tick -= dt
	if _tick > 0.0:
		return
	_tick = 0.5
	_assign_beds()
	var seen := {}
	for w in workers():
		var id := w.get_instance_id()
		seen[id] = true
		var e: Dictionary = _posts.get(id, {})
		if e.is_empty():
			e = _new_post(w)
			_posts[id] = e
		_run_post(w, e)
	for id: int in _posts.keys():
		if not seen.has(id):
			_end_post(_posts[id])
			_posts.erase(id)
	_maybe_outing()
	for i in range(commuters.size() - 1, -1, -1):
		if not is_instance_valid(commuters[i]):
			commuters.remove_at(i)


## Everyone who works shifts, in a fixed order (beds are given in this order).
func workers() -> Array[Node3D]:
	var st := Game.staff
	var out: Array[Node3D] = []
	for v in st.vehicles:
		out.append(v)
	out.append_array(st.cleaners)
	out.append_array(st.gardeners)
	out.append_array(st.surveyors)
	out.append_array(st.guards)
	if Game.security != null:
		for c in Game.security.carts:
			out.append(c)
	return out


## The day as a running number of days (06:00 of day 1 is 1.0).
static func now() -> float:
	return Game.day + Game.day_time


## The next handover after the one numbered `done`, as `now()`.
static func due_of(index: int, off: float) -> float:
	@warning_ignore("integer_division")
	return float(index / 2) + float(CHANGES[index % 2]) + off


static func index_at(t: float, off: float) -> int:
	var day := floori(t - off)
	var into := (t - off) - day
	return day * 2 + (1 if into >= float(CHANGES[1]) else 0)


func _new_post(w: Node3D) -> Dictionary:
	# By the count of posts made (not the worker's instance id, which differs from run to run).
	_made += 1
	var off := (float(absi(hash(_made * 31 + 7)) % 1000) / 1000.0 * 2.0 - 1.0) * SPREAD
	var p: NpcProfile = w.get("profile")
	return {"w": w, "other": NpcProfile.new(p.variant), "done": index_at(now(), off), "off": off,
		"due": 0.0, "relief": null, "out": null}


func _run_post(w: Node3D, e: Dictionary) -> void:
	var relief := _alive(e, "relief")
	var out := _alive(e, "out")
	var t := now()
	if relief == null:
		var next := int(e["done"]) + 1
		var due := due_of(next, float(e["off"]))
		var lead := minf(LEAD_MOST, _travel(w) / Game.DAY_LENGTH)
		if t >= due - lead:
			e["due"] = due
			if out != null:
				relief = out       # out and about, or not home yet: he turns round
				e["out"] = null
			else:
				relief = _spawn(e["other"], w, _bed_door(w))
			relief.relieve(w)
			e["relief"] = relief
		return
	var late := (t - float(e["due"])) * Game.DAY_LENGTH
	if w is Vehicle or w is Medic:
		if not _vehicle_free(w):
			return
		var door: Variant = door_of(w)
		var at_door := door != null and relief.position.distance_to(door as Vector3) < MEET + 1.0
		var near := relief.position.distance_to(w.position) < VEHICLE_MEET
		if (at_door and near) or (late > PATIENCE and not relief.on_bus() and (at_door or relief._route.is_empty())):
			_hand_over(w, e, near)
	elif relief.position.distance_to(w.position) < MEET or (late > PATIENCE and not relief.on_bus()):
		# (Late, he takes over where he stands, but never at a bus stop or aboard.)
		_hand_over(w, e, relief.position.distance_to(w.position) < MEET)


## The changeover: `w` takes the newcomer's face and name and goes on with its
## work; the one going off walks away from where `w` was (or, if they never
## met, from where the newcomer stood).
func _hand_over(w: Node3D, e: Dictionary, met: bool) -> void:
	var relief: Commuter = e["relief"]
	var old: NpcProfile = w.get("profile")
	var fresh: NpcProfile = relief.profile
	# A vehicle's crew changes at its building's door, where the newcomer stands.
	var from := w.position if met and not (w is Vehicle or w is Medic) else relief.position
	if w is Vehicle:
		(w as Vehicle).set_driver(fresh)
	elif w is Medic:
		(w as Medic).set_driver(fresh)
	else:
		_set_person(w, fresh)
		if not met:
			# They never met (he was out of reach): he takes over at the door.
			w.position = relief.position
			var r: Variant = w.get("_route")
			if r is Array:
				(r as Array).clear()
			if w is Cleaner:
				(w as Cleaner).target = ParkMap.NO_CELL
	relief.worker = null
	if Game.selected == relief:
		Game.select(w)
	relief.queue_free()
	commuters.erase(relief)
	e["relief"] = null
	e["other"] = old
	e["done"] = int(e["done"]) + 1
	handovers += 1
	if not met:
		unmet += 1
	var going := _spawn(old, w, from)
	e["out"] = going
	if _rng.randf() < AFTER_WORK and _send_out(going):
		outings += 1
	else:
		going.head_home()


## The post is gone (laid off, building bulldozed): both of them go home.
func _end_post(e: Dictionary) -> void:
	for k: String in ["relief", "out"]:
		var c := _alive(e, k)
		if c != null and c.go == Commuter.Go.TO_WORK:
			c.head_home()


## The commuter kept under `key` in a post, if he still exists.
static func _alive(e: Dictionary, key: String) -> Commuter:
	var v: Variant = e[key]
	if v == null or not is_instance_valid(v):
		e[key] = null
		return null
	return v as Commuter


## A Commuter wearing `p`, who does `w`'s job and sleeps where `w`'s post does.
func _spawn(p: NpcProfile, w: Node3D, at: Vector3) -> Commuter:
	var c := Commuter.new()
	var bed: Building = _beds.get(w.get_instance_id(), null)
	if bed != null and not is_instance_valid(bed):
		bed = null
	c.setup(p, job_of(w), at, bed, door(bed) if bed != null else _landing())
	Game.entities.add_child(c)
	commuters.append(c)
	return c


## Those waiting at `stop` for the bus, in the order they came (Commuter).
func waiting_at(stop: Building, line := -1) -> Array[Commuter]:
	var out: Array[Commuter] = []
	for x: Variant in commuters:
		var c := Game.live(x) as Commuter
		if c != null and not c.is_queued_for_deletion() and c.waiting_at(stop, line):
			out.append(c)
	return out


func dropped(c: Commuter) -> void:
	commuters.erase(c)
	arrived += 1
	for e: Dictionary in _posts.values():
		if is_same(e["out"], c):
			e["out"] = null
		if is_same(e["relief"], c):
			e["relief"] = null


## Where the one coming on starts: the door of where the post sleeps.
func _bed_door(w: Node3D) -> Vector3:
	var bed: Building = _beds.get(w.get_instance_id(), null)
	var c := door(bed) if bed != null and is_instance_valid(bed) else _landing()
	if c == ParkMap.NO_CELL:
		return w.position
	return Game.map.cell_center(c)


## People from the mainland come and go by the main gate, or the landing.
func _landing() -> Vector2i:
	var gates := Game.map.gates()
	if not gates.is_empty():
		return gates[0]
	return Game.terrain.landing_cell()


## Game-seconds for the walk from his bed to the post, roughly.
func _travel(w: Node3D) -> float:
	var from := _bed_door(w)
	return from.distance_to(w.position) * 1.4 / Commuter.WALK


## Beds as `Staff._house` gives them: the advisers first, then the posts in
## `workers()` order, lodges in the order built, then hotel rooms, then the
## mainland. (Two to a post, sharing the bed.)
func _assign_beds() -> void:
	_beds.clear()
	var st := Game.staff
	var slots: Array = []
	for b in Game.buildings:
		if b.residents > 0:
			slots.append([b, b.residents])
	for b in Game.buildings:
		if b.staff_rooms > 0:
			slots.append([b, b.staff_rooms * Staff.STAFF_PER_ROOM])
	var skip := st.employed("hq") + st.employed("lab")
	var i := 0
	for w in workers():
		while i < slots.size() and int(slots[i][1]) <= 0:
			i += 1
		while skip > 0 and i < slots.size():
			var take := mini(skip, int(slots[i][1]))
			slots[i][1] = int(slots[i][1]) - take
			skip -= take
			if int(slots[i][1]) <= 0:
				i += 1
		if i < slots.size():
			_beds[w.get_instance_id()] = slots[i][0]
			slots[i][1] = int(slots[i][1]) - 1
		# else: the mainland (no entry)


## Now and then one off duty comes out from a lodge or hotel.
func _maybe_outing() -> void:
	var resting: Array[Dictionary] = []
	for id: int in _posts:
		var e: Dictionary = _posts[id]
		if _alive(e, "relief") == null and _alive(e, "out") == null and _beds.has(id):
			resting.append(e)
	if resting.is_empty():
		return
	# OUTINGS per person per shift (half a day), checked every half second.
	var chance := resting.size() * OUTINGS * 0.5 / (Game.DAY_LENGTH * 0.5)
	if _rng.randf() >= chance:
		return
	var e: Dictionary = resting[_rng.randi() % resting.size()]
	var w: Node3D = e["w"]
	if not is_instance_valid(w):
		return
	# Not when his shift is close: he would only have to turn round.
	var due := due_of(int(e["done"]) + 1, float(e["off"]))
	if (due - now()) * Game.DAY_LENGTH < 90.0:
		return
	var c := _spawn(e["other"], w, _bed_door(w))
	if _send_out(c):
		e["out"] = c
		outings += 1
	else:
		_drop_now(c)


func _drop_now(c: Commuter) -> void:
	commuters.erase(c)
	c.queue_free()


## Chooses where `c` goes on his own time: one of the nearest few places to
## eat, drink, shop or look at, or a walk to somewhere on the paths.
func _send_out(c: Commuter) -> bool:
	var map := Game.map
	var here := map.world_to_cell(c.position)
	var near: Array = []
	for b in Game.buildings:
		if b.broken:
			continue
		var serves := String(b.data.get("serves", ""))
		if not (serves in ["meal", "hunger", "thirst", "souvenir", "museum"] or b.data.has("scenery")):
			continue
		var d := Vector2(b.origin - here).length()
		if d <= OUTING_REACH and door(b) != ParkMap.NO_CELL:
			near.append([d, b])
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	if not near.is_empty() and _rng.randf() < 0.8:
		var pick: Building = near[_rng.randi() % mini(5, near.size())][1]
		c.go_out(pick, ParkMap.NO_CELL)
		return true
	var g := map.staff_graph
	if g.get_point_count() == 0:
		return false
	var aim := Vector2(here) + Vector2(_rng.randf_range(-40, 40), _rng.randf_range(-40, 40))
	var id := g.get_closest_point(aim)
	c.go_out(null, map.cell_of(id))
	return true


# --- People and places -----------------------------------------------------------

## A building's door for people on foot (NO_CELL if it has none): on a path
## where one touches it, else the open ground beside it nearest a path (off
## a road where it can be), so staff walk as little grass as they can
## (Matt, 2026-12-13: staff keep to the paths, see Commuter).
static func door(b: Building) -> Vector2i:
	if b == null or not is_instance_valid(b):
		return ParkMap.NO_CELL
	var c := access(b, "staff")
	if c != ParkMap.NO_CELL:
		return c
	access(b, "walk")   # (keeps the cache in step with the map)
	var key := "%d door" % b.get_instance_id()
	var found: Variant = _access.get(key)
	if found != null:
		return found
	var map := Game.map
	var best := ParkMap.NO_CELL
	var best_d := INF
	for o in map.access_cells(b, "walk"):
		var p := StaffWalker.path_near(o)
		var d := Vector2(o).distance_to(Vector2(p)) if p != ParkMap.NO_CELL else 1000.0
		if map.is_road(o):
			d += 3.0
		if d < best_d:
			best_d = d
			best = o
	_access[key] = best
	return best


## The first cell beside building `b` of `kind` (as `ParkMap.access_cells`),
## NO_CELL if there is none. Kept for the map as it is now: finding it walks
## round the whole building (tens of microseconds), the posts ask for their
## doors twice a game-second, and it changes only when the paths, the fences
## or the buildings do (`ParkMap.graph_version`).
static func access(b: Building, kind: String) -> Vector2i:
	var map := Game.map
	if map.get_instance_id() != _access_map or map.graph_version != _access_version:
		_access_map = map.get_instance_id()
		_access_version = map.graph_version
		_access.clear()
	var key := "%d %s" % [b.get_instance_id(), kind]
	var found: Variant = _access.get(key)
	if found != null:
		return found
	var cells := map.access_cells(b, kind)
	var c := cells[0] if not cells.is_empty() else ParkMap.NO_CELL
	_access[key] = c
	return c

static var _access := {}
static var _access_map := 0
static var _access_version := -1


## The door of a vehicle's building, in the world (null if none).
static func door_of(w: Node3D) -> Variant:
	var c := door(w.get("home"))
	return Game.map.cell_center(c) if c != ParkMap.NO_CELL else null


## Where the one coming on walks to: the worker on foot, or a vehicle's door.
static func meet_cell(w: Node3D) -> Vector2i:
	if w is Vehicle or w is Medic:
		return door(w.get("home"))
	return Game.map.world_to_cell(w.position)


static func name_of(w: Node3D) -> String:
	var p: NpcProfile = w.get("profile")
	return "%s %s" % [job_of(w).to_lower(), p.first_name] if p != null else "the one on duty"


static func job_of(w: Node3D) -> String:
	if w is Cleaner:
		return "Cleaner"
	if w is Gardener:
		return "Landscaper"
	if w is Surveyor:
		return "Guest services"
	if w is Guard or w is SecurityCart:
		return "Guard"
	if w is Vehicle:
		return {"ranger": "Ranger", "maintenance": "Mechanic", "tour": "Tour driver", "bus": "Bus driver"}.get((w as Vehicle).kind, "Driver")
	return "Staff"


func _vehicle_free(w: Node3D) -> bool:
	if w is Vehicle:
		var v := w as Vehicle
		return v.pilot == null and not v.player_aboard and not v.has_job() and v.carrying == null and v.caught.is_empty()
	var m := w as Medic
	return m.pilot == null and m.is_free()


## Puts `p`'s face and name on a member of staff on foot.
static func _set_person(w: Node3D, p: NpcProfile) -> void:
	var old: NpcProfile = w.get("profile")
	var body: Node = w.get("_body")
	var fresh := Person.single(p.variant, p.look)
	if body != null:
		fresh.rotation = (body as Node3D).rotation
		body.queue_free()
	w.add_child(fresh)
	w.set("_body", fresh)
	w.set("profile", p)
	var name: String = w.get("display_name")
	if old != null and old.first_name != "":
		w.set("display_name", name.replace(old.first_name, p.first_name))


## The Staff window's line.
func text() -> String:
	var out := 0
	var going := 0
	for c in commuters:
		if not is_instance_valid(c):
			continue
		if c.go == Commuter.Go.TO_WORK:
			going += 1
		else:
			out += 1
	var s := "Shifts: two people work each post in turn, 06:00 to 14:00 and 14:00 to 22:00, and share a bed."
	if going + out > 0:
		s += " Now %d on the way in, %d off duty and out." % [going, out]
	return s
