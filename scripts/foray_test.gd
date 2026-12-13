extends Node
## --demo --speed=4 --foraytest: a park's Quetzalcoatlus hunting outside its
## exhibit (Matt, 2026-12-13: "let quetzalcoatlus in exhibits leave to hunt
## wild goats and pigs", "they should carry the carcass back to their
## exhibit, and guests get the same excitement"; Flight "Hunting outside its
## exhibit"). With meat due and none in its exhibit it stays put with no
## wild prey in reach, and with a wild goat in reach it flies out, comes
## down short of it, runs it down, flies the carcass home hanging under it
## and eats it there. All the while it is not loose and counts as in its
## exhibit: no escape alert, no ranger sent. Its hunt outside is a show for
## the guests, as one in an exhibit is. A trip is saved, a flyer saved in the
## air stands where it took off, and should its exhibit go while it is out it
## is loose where it stands. Prints `FORAYTEST PASS`.

var main: Node
var failures: Array[String] = []
var _frame := 0
var _step := 0
var _t := 0
var q: Dinosaur
var prey: Stock
var kind := "goat"
var _trips := 0
var _took := 0   # frames the trip took
var pen := ParkMap.NO_CELL
var home := -1
var seen := {}
var states: Array[String] = []
var _hang := 0.0       # meters the carcass hung under it, at most
var _apart := 0.0      # meters between it and the carcass in the air, at most
var _hunger := 0.0


func _init(m: Node = null) -> void:
	main = m


func _process(_delta: float) -> void:
	_frame += 1
	match _step:
		0:
			if _frame >= 20:
				_setup()
		1:
			_watch()
		2:
			_after()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("FORAYTEST FAIL: %s" % what)


func _finish() -> void:
	_step = 3
	print("FORAYTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


## The predators' pond exhibit, cleared for one Quetzalcoatlus: no other
## animals, no goats, no feeder letting any out, and no wild goats or pigs
## anywhere but the one let out for it.
func _setup() -> void:
	_step = 1
	var map := Game.map
	Animals.seed_all(7)
	Game.events.weather = "clear"
	Game.events.storm = 0.0
	Game.day_time = 0.4
	var cx := Game.map_cells / 2
	pen = Vector2i(cx + 14, 30)
	home = map.region_of(pen)
	_check(map.is_exhibit(home), "the pen at %s is an exhibit" % pen)
	for d: Dinosaur in Game.dinosaurs.duplicate():
		if map.region_of(d.cell()) == home:
			d.remove()
	for b in Game.buildings:
		if Livestock.is_feeder(b):
			b.feeder_on = false
	for a: Stock in Game.livestock.animals.duplicate():
		if a.dead or map.region_of(a.cell()) == home or Game.livestock.is_wild(a):
			a.remove()
	q = BuildTool.spawn_dino("quetzalcoatlus", pen)
	q.hunger = 0.7
	q.fish_balance = 5.0   # meat is due
	q.fish_poor = 0.0
	q.thirst = 0.0
	# Out of reach: it stays. Then a goat 60 to 150 m off on public ground.
	var far := _ground(pen, 130, 160)
	var near := _ground(pen, 30, 75)
	_check(far != ParkMap.NO_CELL and near != ParkMap.NO_CELL, "public ground near and far from the exhibit (%s, %s)" % [far, near])
	if far == ParkMap.NO_CELL or near == ParkMap.NO_CELL:
		_finish()
		return
	prey = Game.livestock.release_grown("goat", far)
	_refresh()
	_check(not Flight.may_foray(q), "no wild prey within %.0f m: it stays home" % Flight.FORAY_REACH)
	prey.place(map.cell_center(near))
	_refresh()
	_check(Flight.may_foray(q), "with a wild goat %.0f m off it may fly out (may_stray %s, wet %s, here %d, exhibit %d, wild near %d, wild %s, region %d)" % [
		q.position.distance_to(prey.position), Flight.may_stray(q), q._in_water(), map.region_of(q.cell()), q.exhibit_region(),
		Game.livestock.wild_near(q.position, Flight.FORAY_REACH), Game.livestock.is_wild(prey), prey.region])
	print("FORAYTEST pen %s (region %d), goat at %s, %.0f m" % [pen, home, near, q.position.distance_to(prey.position)])
	q._think = 0.0
	q.state = Dinosaur.State.IDLE


## The index and the count of wild animals as a tick would leave them.
func _refresh() -> void:
	Animals.refresh()
	Game.livestock.wild_count = Animals.K.wild_count()
	_check(Game.livestock.wild_count == 1, "one wild animal on the island (%d)" % Game.livestock.wild_count)


## A walkable cell of public ground (no road, path or water) `least` to
## `most` cells from `c`, or NO_CELL.
func _ground(c: Vector2i, least: int, most: int) -> Vector2i:
	var map := Game.map
	for r in range(least, most):
		for k in 32:
			var a := TAU * k / 32.0
			var at := c + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
			if not map.in_bounds(at) or not map.is_walkable(at) or map.is_water(at) or map.is_road(at) or map.path[map.idx_v(at)] != 0:
				continue
			var reg := map.region_of(at)
			if reg >= 0 and map.is_region_public(reg):
				return at
	return ParkMap.NO_CELL


func _watch() -> void:
	_t += 1
	var map := Game.map
	var name := q.state_name()
	if states.is_empty() or states[states.size() - 1] != name:
		states.append(name)
	if q.foray != ParkMap.NO_CELL:
		seen["out"] = true
		if q.loose:
			seen["loose"] = true
		if q.exhibit_region() != home:
			seen["elsewhere"] = true
		if q.state == Dinosaur.State.HUNT and not q.flight.active:
			seen["hunt"] = true
			ParkSim.list_shows()
			if ParkSim.shows.has(q):
				seen["show"] = true
		if q.flight.active and q.carry != null:
			seen["carry"] = true
			if q.spectacle() == "hunt":
				seen["carry_show"] = true
			var row := q.carry.row
			var at := Vector3(Animals.K.sget(row, Animals.S_X), Animals.K.sget(row, Animals.S_Y), Animals.K.sget(row, Animals.S_Z))
			_apart = maxf(_apart, Vector2(at.x - q.position.x, at.z - q.position.z).length())
			_hang = maxf(_hang, at.y - map.road_y(at.x, at.z))
	if is_instance_valid(prey) and prey.dead:
		seen["kill"] = true
	if Game.staff != null:
		for v in Game.staff.vehicles:
			if is_instance_valid(v) and not v.job.is_empty() and is_same(v.job.get("target"), q):
				seen["ranger"] = true
	if seen.has("out") and q.foray == ParkMap.NO_CELL and not q.flight.active and q.state == Dinosaur.State.EAT:
		_hunger = q.hunger
		_took = _t
		_step = 2
		_t = 0
		return
	if _t > 12000:
		_check(false, "a whole trip for a %s in 12,000 frames (seen %s, states %s, prey %s)" % [kind, seen.keys(), states, "dead" if is_instance_valid(prey) and prey.dead else "alive"])
		_finish()


func _after() -> void:
	_t += 1
	if _t < 300:
		return
	var map := Game.map
	_trips += 1
	print("FORAYTEST %s: %d ticks out, the carcass %.0f m up and %.1f m off at most, states %s" % [kind, _took, _hang, _apart, states])
	_check(seen.has("out"), "it flew out")
	_check(not seen.has("loose"), "not loose while out")
	_check(not seen.has("elsewhere"), "it counts as in its exhibit while out")
	_check(seen.has("hunt") and seen.has("kill"), "it hunted the %s down on the ground outside (hunt %s, kill %s)" % [kind, seen.has("hunt"), seen.has("kill")])
	_check(seen.has("show"), "its hunt outside is a show for the guests")
	_check(seen.has("carry") and seen.has("carry_show"), "it flew the carcass home, a show too")
	_check(_hang > 5.0 and _apart < 3.0, "the carcass hung under it in the air (%.0f m up, %.1f m off at most)" % [_hang, _apart])
	_check(not seen.has("ranger"), "no ranger was sent for it")
	_check(is_instance_valid(prey) and map.region_of(prey.cell()) == home and not prey.aloft, "the %s's carcass lies in its exhibit" % kind)
	_check(is_instance_valid(prey) and prey.meat < float(Stock.KINDS[kind]["meat"]) - 1.0 and q.hunger < _hunger, "it is eating it (%.1f kg left)" % (prey.meat if is_instance_valid(prey) else -1.0))
	_check(map.region_of(q.cell()) == home and not q.loose, "it is home")
	var notes := 0
	for n: Dictionary in Game.notices:
		var text := String(n["text"])
		_check(not (text.contains(q.display_name) and text.contains("escaped")), "no escape alert (%s)" % text)
		if text.contains(q.display_name) and text.contains("to hunt a wild %s" % kind) and bool(n["minor"]):
			notes += 1
	_check(notes == 1, "a quiet note said it flew out to hunt a %s (%d)" % [kind, notes])
	if _trips == 1:
		_pig_trip()
		return
	_saved()
	_exhibit_gone()
	_finish()


## Again for a pig (a grown one stands up to a hunter of its size: it gores).
func _pig_trip() -> void:
	var map := Game.map
	if is_instance_valid(prey):
		prey.remove()
	kind = "pig"
	seen.clear()
	states.clear()
	_hang = 0.0
	_apart = 0.0
	q.hunger = 0.7
	q.fish_balance = 5.0
	q._foray_rest = 0.0
	q.health = 1.0
	var near := _ground(pen, 40, 90)
	prey = Game.livestock.release_grown("pig", near)
	_refresh()
	print("FORAYTEST pig at %s, %.0f m" % [near, q.position.distance_to(prey.position)])
	q._think = 0.0
	q.state = Dinosaur.State.IDLE
	_step = 1
	_t = 0


## A trip is saved. A flyer saved in the air stands where it took off.
func _saved() -> void:
	var map := Game.map
	var out := _ground(pen, 30, 75)
	q.foray = pen
	q.place_at(out)   # by hand: the trip ends
	_check(q.foray == ParkMap.NO_CELL, "set down by hand, a trip is over")
	q.place_at(pen)
	q.foray = pen
	var d := q.to_dict()
	q.foray = ParkMap.NO_CELL
	q.load_dict(d)
	_check(q.foray == pen, "a trip is saved (%s)" % q.foray)
	q.foray = ParkMap.NO_CELL
	var to: Array[Vector3] = [map.cell_center(pen + Vector2i(30, 0))]
	q.flight.start(q, to)
	q.flight.step(q, q.flight._span * 0.5, 0.0)
	var mid := q.to_dict()
	var at := Vector2(float(mid["x"]), float(mid["z"]))
	var took := map.cell_center(pen)
	_check(at.distance_to(Vector2(took.x, took.z)) < 0.01, "a flyer saved in the air stands where it took off")
	q.flight.land(q)
	q.place_at(pen)


## Its exhibit gone while it is out (here: a trip from public ground): it is
## loose where it stands, and the rangers' rules take over.
func _exhibit_gone() -> void:
	var out := _ground(pen, 30, 75)
	q.place_at(out)
	q.foray = out   # "its exhibit" is public ground now
	q.state = Dinosaur.State.IDLE
	q._decide()
	_check(q.foray == ParkMap.NO_CELL and q.loose, "with its exhibit gone it is loose (foray %s, loose %s)" % [q.foray, q.loose])
	q.place_at(pen)
	_check(not q.loose, "and contained once set down at home")
