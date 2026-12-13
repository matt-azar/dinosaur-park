class_name OwnerJobs
## The work the owner can do himself from a vehicle he has taken over (E at the
## wheel or the controls): what the crew would do, done at once and at the same
## price.
##   Helicopter: dart a dinosaur below, sling a sleeping one and set it down,
##     take a guest who has collapsed aboard and hand him over at a clinic (or
##     fly him out to sea, for the mainland hospital).
##   Ranger jeep: dart, treat a sick animal, load a sleeping one and let it out.
##   Maintenance truck: mend the fence beside it, fix a broken-down building.
##   Bus: open the doors at a stop (guests get off and on).
##   Safari jeep: take the next party aboard at its station, let them off there.
##   Paramedic's buggy: treat a guest where he lies, or carry him to the clinic.
## `action(v)` says what E would do right now: {"prompt": String, "do": Callable},
## {"prompt": String} for a hint with nothing to do yet, or {}.
## `resume(v)` is called when the owner gets out with something half done: the
## crew finishes it.

const DART_REACH := 32.0      # meters across, from the helicopter
const DART_HEIGHT := 45.0     # and at most this far above the animal
const SLING_REACH := 7.0
const JEEP_DART := 18.0
const JEEP_TREAT := 10.0
const JEEP_LOAD := 7.0
const FENCE_REACH := 8.0
const STOP_REACH := 9.0
const GUEST_REACH := 7.0      # a guest who is down, from a buggy
const HELI_GUEST_REACH := 12.0
const CLINIC_REACH := 22.0    # setting a guest down by a clinic
const SLEEP := 90.0


static func action(v: Node3D) -> Dictionary:
	if v is Helicopter:
		return _heli(v as Helicopter)
	if v is SecurityCart:
		return _cart(v as SecurityCart)
	if v is Medic:
		return _medic(v as Medic)
	if v is Vehicle:
		var j := v as Vehicle
		match j.kind:
			"ranger":
				return _ranger(j)
			"maintenance":
				return _mechanic(j)
			"bus":
				return _bus(j)
			"tour":
				return _tour(j)
	return {}


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _money(n: int) -> String:
	return "$%d" % n


## The nearest living dinosaur within `reach` meters across (loose ones first).
static func _dino_near(p: Vector3, reach: float, asleep: int = -1) -> Dinosaur:
	var best: Dinosaur = null
	var best_d := INF
	for d in Game.dinosaurs:
		if d.dead or d.carried:
			continue
		var sleeping := d.state == Dinosaur.State.SLEEP
		if asleep >= 0 and sleeping != (asleep == 1):
			continue
		var dist := _flat(d.position, p)
		if dist > reach:
			continue
		if not d.loose:
			dist += reach
		if dist < best_d:
			best_d = dist
			best = d
	return best


static func _dart(d: Dinosaur, from: String) -> void:
	d.tranquilize(SLEEP)
	Game.charge(Game.TRANQ_COST, "Staff work")
	Game.post("You darted %s from the %s." % [d.display_name, from], "good", true)


## Puts a carried animal down at `c`; it counts as brought home if that is its
## own enclosure.
static func _set_down(d: Dinosaur, c: Vector2i) -> void:
	var map := Game.map
	var was_loose := d.loose
	d.place_at(c)
	var home := d.home_cell != ParkMap.NO_CELL and map.region_of(c) == map.region_of(d.home_cell) and not map.is_region_public(map.region_of(c))
	if home and was_loose and Game.staff != null:
		Game.staff.returned += 1
	Game.post("You %s." % ("brought %s back to its enclosure" % d.display_name if home else "set %s down" % d.display_name), "good", true)


## A guest who is down, with an open case and nobody carrying him, within reach.
static func _guest_down(p: Vector3, reach: float) -> Dictionary:
	if Game.medical == null:
		return {}
	var best := {}
	var best_d := reach
	for c in Game.medical.cases:
		var g: Visitor = Game.live(c["guest"])
		if not is_instance_valid(g) or g.dead or g.hidden:
			continue
		var dist := _flat(g.position, p)
		if dist < best_d:
			best_d = dist
			best = c
	return best


static func _take_aboard(c: Dictionary, by: Node3D, how: String) -> void:
	var g: Visitor = Game.live(c["guest"])
	var was: Object = Game.live(c["by"])
	c["by"] = by
	Game.medical.reached(c, by)
	g.carry_off(how)
	# Whoever was on the way stands down.
	if is_instance_valid(was) and was != by:
		if was is Medic and (was as Medic).case == c:
			(was as Medic)._finish()
		elif was is Helicopter and (was as Helicopter).task.get("case") == c:
			(was as Helicopter).task = {}


# --- Helicopter ----------------------------------------------------------------------

static func _heli(h: Helicopter) -> Dictionary:
	var map := Game.map
	var med := Game.medical
	var up := h.position.y - h._ground(h.position.x, h.position.z)
	if h.sling != null and is_instance_valid(h.sling):
		var d := h.sling
		var c := map.nearest_walkable(map.world_to_cell(h.position), 3)
		if c == ParkMap.NO_CELL or up > Helicopter.SLING + 6.0:
			return {"prompt": "Come down low over open ground to set %s down" % d.display_name}
		return {"prompt": Keys.short("drive") + ": set %s down here" % d.display_name, "do": func() -> void:
			h.sling = null
			_set_down(d, c)}
	if h.cargo != null and is_instance_valid(h.cargo):
		var g := h.cargo
		var c := med.case_of(g)
		var size := map.n * Game.CELL
		var out := maxf(maxf(-h.position.x, h.position.x - size), maxf(-h.position.z, h.position.z - size))
		var clinic := med.nearest_clinic(h.position)
		if out > 40.0:
			return {"prompt": Keys.short("drive") + ": fly %s on to the mainland hospital" % g.first_name, "do": func() -> void:
				h.cargo = null
				if not c.is_empty():
					c["to"] = "mainland"
					med.delivered(c, true)}
		if clinic != null and h.landed() and _flat(clinic.center(), h.position) < CLINIC_REACH:
			return {"prompt": Keys.short("drive") + ": hand %s over at the clinic" % g.first_name, "do": func() -> void:
				h.cargo = null
				if not c.is_empty():
					c["to"] = "clinic"
					med.delivered(c, true)}
		return {"prompt": "%s is aboard: land by a First Aid Clinic%s" % [g.first_name, "" if clinic != null else " (there is none: fly out to sea for the mainland)"]}
	if h.landed():
		var c := _guest_down(h.position, HELI_GUEST_REACH)
		if not c.is_empty():
			var g: Visitor = Game.live(c["guest"])
			return {"prompt": Keys.short("drive") + ": take %s aboard" % g.first_name, "do": func() -> void:
				_take_aboard(c, h, "Being flown to care by the owner")
				h.cargo = g}
	var asleep := _dino_near(h.position, SLING_REACH, 1)
	if asleep != null:
		var over := h.position.y - asleep.position.y
		if over >= Helicopter.SLING - 1.0 and over <= Helicopter.SLING + 8.0:
			return {"prompt": Keys.short("drive") + ": sling %s" % asleep.display_name, "do": func() -> void:
				asleep.carried = true
				h.sling = asleep}
		return {"prompt": "Hover %s over %s to sling it" % ["lower" if over > Helicopter.SLING else "a little higher", asleep.display_name]}
	var awake := _dino_near(h.position, DART_REACH, 0)
	if awake != null and h.position.y - awake.position.y < DART_HEIGHT:
		return {"prompt": Keys.short("drive") + ": dart %s (%s)" % [awake.display_name, _money(Game.TRANQ_COST)], "do": func() -> void:
			h.darted += 1
			_dart(awake, "helicopter")}
	return {}


# --- Ranger jeep -----------------------------------------------------------------------

static func _ranger(j: Vehicle) -> Dictionary:
	var map := Game.map
	if j.carrying != null and is_instance_valid(j.carrying):
		var d := j.carrying
		var c := map.nearest_walkable(j.cell(), 3)
		if c == ParkMap.NO_CELL or not j.can_get_out():
			return {"prompt": "Stop on open ground to let %s out" % d.display_name}
		return {"prompt": Keys.short("drive") + ": let %s out here" % d.display_name, "do": func() -> void:
			j.carrying = null
			_set_down(d, c)}
	var d := _dino_near(j.position, JEEP_DART)
	if d == null:
		return {}
	# A sick animal within reach comes before a healthy herd-mate standing
	# nearer, and so does one waiting to be spayed or neutered.
	if not d.sick and not d.spay_wanted:
		for o in Game.dinosaurs:
			if (o.sick or (o.spay_wanted and not o.sterile)) and not o.dead and not o.carried and _flat(o.position, j.position) < JEEP_TREAT:
				d = o
				break
	var dist := _flat(d.position, j.position)
	if d.sick and dist < JEEP_TREAT:
		return {"prompt": Keys.short("drive") + ": treat %s (%s)" % [d.display_name, _money(Game.TREAT_COST)], "do": func() -> void:
			d.cure()
			Game.charge(Game.TREAT_COST, "Staff work")
			Game.post("You treated %s." % d.display_name, "good", true)}
	if d.spay_wanted and not d.sterile and dist < JEEP_TREAT:
		var cost := Game.spay_cost(d.species)
		return {"prompt": Keys.short("drive") + ": %s %s (%s)" % ["neuter" if d.male else "spay", d.display_name, _money(cost)], "do": func() -> void:
			d.spay()
			Game.charge(cost, "Staff work")
			Game.post("You had %s %s." % [d.display_name, d.spay_word()], "good", true)}
	if d.state != Dinosaur.State.SLEEP:
		return {"prompt": Keys.short("drive") + ": dart %s (%s)" % [d.display_name, _money(Game.TRANQ_COST)], "do": func() -> void: _dart(d, "jeep")}
	if dist < JEEP_LOAD and j.can_get_out():
		return {"prompt": Keys.short("drive") + ": load %s into the jeep" % d.display_name, "do": func() -> void:
			d.carried = true
			d.visible = false
			j.carrying = d}
	return {"prompt": "Pull up beside %s to load it" % d.display_name}


# --- Maintenance truck -----------------------------------------------------------------

static func _mechanic(j: Vehicle) -> Dictionary:
	var map := Game.map
	for b in Game.buildings:
		if b.broken and _flat(b.center(), j.position) < maxf(b.size.x, b.size.y) * Game.CELL * 0.5 + 6.0:
			return {"prompt": Keys.short("drive") + ": fix the %s (%s)" % [b.display_name(), _money(Game.FIX_COST)], "do": func() -> void:
				Game.charge(Game.FIX_COST, "Staff work")
				b.set_broken(false)
				Game.post("You fixed the %s." % b.display_name(), "good", true)}
	var best := Vector3i(-1, -1, -1)
	var best_d := FENCE_REACH
	for src: Dictionary in [map.broken, map.damaged]:
		for e: Vector3i in src:
			var dist := _flat(map.edge_midpoint(e), j.position)
			if dist < best_d:
				best_d = dist
				best = e
	if best.x >= 0:
		return {"prompt": Keys.short("drive") + ": mend the fence (%s)" % _money(Game.REPAIR_COST), "do": func() -> void:
			Game.charge(Game.REPAIR_COST, "Staff work")
			map.repair_fence(best)}
	return {}


# --- Bus -------------------------------------------------------------------------------

static func _bus(j: Vehicle) -> Dictionary:
	if Game.staff == null:
		return {}
	var aboard := j.aboard()
	if not j._doors.is_empty():
		var off := 0
		var on := 0
		for w in j._doors:
			if not w["done"]:
				if w["on"]:
					on += 1
				else:
					off += 1
		return {"prompt": "Doors open: %d getting off, %d getting on" % [off, on]}
	if j.door_open > 0.05:
		return {"prompt": "Doors closing"}
	var stop := j.stop_here()
	if stop != null:
		# The doors open by themselves once the bus stands still here.
		var ex := j.exchange_at(stop)
		if ex != Vector2i.ZERO:
			if not j.can_get_out():
				return {"prompt": "Stop here and the doors open (%d off, %d waiting)" % [ex.x, ex.y]}
			return {"prompt": "Doors opening (%d off, %d waiting)" % [ex.x, ex.y]}
		if aboard == 0:
			return {"prompt": "Doors shut. Nobody aboard, nobody waiting at this stop"}
		if not j.can_get_out():
			return {"prompt": "Doors shut. Nobody for this stop. %s" % _bound(j)}
		# They are all going somewhere else, but the owner may turn them out.
		return {"prompt": "Doors shut. Nobody for this stop. %s. %s: everyone off here" % [_bound(j), Keys.short("drive")], "do": func() -> void:
			j.let_off_here(Game.staff.stop_walk_cell(stop))}
	if aboard == 0:
		return {}
	# Away from the stops: where they want to go, and the choice to let them
	# all off beside a path, to walk the rest.
	var path := _path_near(j.position)
	if j.can_get_out() and path != ParkMap.NO_CELL:
		return {"prompt": "Doors shut. %s. %s: everyone off here" % [_bound(j), Keys.short("drive")], "do": func() -> void: j.let_off_here(path)}
	return {"prompt": "Doors shut. %s" % _bound(j)}


## "14 aboard: 6 for the stop 120 m to the north-east, 8 for other stops".
static func _bound(j: Vehicle) -> String:
	var want := {}
	var total := 0
	for v in j.riders:
		if is_instance_valid(v) and not v.dead:
			var to := v.bus_to()
			total += v.party_size()
			if to != null:
				want[to] = int(want.get(to, 0)) + v.party_size()
	var best: Building = null
	var best_d := INF
	for stop: Building in want:
		var rc := Game.staff.stop_road_cell(stop)
		if rc == ParkMap.NO_CELL:
			continue
		var d := _flat(Game.map.cell_center(rc), j.position)
		if d < best_d:
			best_d = d
			best = stop
	if best == null:
		return "%d aboard" % total
	var at := Game.map.cell_center(Game.staff.stop_road_cell(best))
	var to := Vector2(at.x - j.position.x, at.z - j.position.z)
	var where := "%s to the %s" % [Units.dist(to.length(), false, 10), ParkMap.compass(to.x, to.y)]
	var rest := total - int(want[best])
	return "%d aboard: %d for the stop %s%s" % [total, int(want[best]), where, ", %d for other stops" % rest if rest > 0 else ""]


## A guest path cell within a few steps of the bus, or NO_CELL.
static func _path_near(p: Vector3) -> Vector2i:
	var map := Game.map
	var c := map.world_to_cell(p)
	var best := ParkMap.NO_CELL
	var best_d := INF
	for dx in range(-5, 6):
		for dz in range(-5, 6):
			var o := c + Vector2i(dx, dz)
			if map.in_bounds(o) and map.is_visitor_cell(o):
				var d := _flat(map.cell_center(o), p)
				if d < best_d:
					best_d = d
					best = o
	return best


# --- Safari jeep -----------------------------------------------------------------------

static func _tour(j: Vehicle) -> Dictionary:
	var map := Game.map
	var st := j.home
	if not is_instance_valid(st):
		return {}
	var starts := map.access_cells(st, "track")
	if starts.is_empty() or _flat(map.cell_center(starts[0]), j.position) > STOP_REACH:
		return {"prompt": "%d aboard: bring them back to the station to let them off" % j.riders.size()} if not j.riders.is_empty() else {}
	if not j.can_get_out():
		return {"prompt": "Stop at the station"}
	if not j.riders.is_empty():
		return {"prompt": Keys.short("drive") + ": let the guests off", "do": func() -> void:
			var drops := map.access_cells(st, "visitor")
			var drop := map.entrance_cell if drops.is_empty() else drops[0]
			for v in j.riders:
				if is_instance_valid(v) and not v.dead:
					v.finish_tour(drop)
			j.riders.clear()}
	var waiting := 0
	for v in st.queue:
		if is_instance_valid(v) and not v.dead:
			waiting += v.party_size()
	if waiting == 0:
		return {}
	return {"prompt": Keys.short("drive") + ": take guests aboard (%d waiting)" % waiting, "do": func() -> void:
		var seats := 0
		while not st.queue.is_empty():
			var v: Visitor = st.queue[0]
			if not is_instance_valid(v) or v.dead:
				st.queue.pop_front()
				continue
			if seats > 0 and seats + v.party_size() > Vehicle.TOUR_SEATS:
				break
			st.queue.pop_front()
			v.board_tour(st)
			j.riders.append(v)
			seats += v.party_size()}


# --- Paramedic's buggy -----------------------------------------------------------------

static func _medic(m: Medic) -> Dictionary:
	var med := Game.medical
	if m.cargo != null and is_instance_valid(m.cargo):
		var g := m.cargo
		var clinic := med.nearest_clinic(m.position)
		if clinic != null and m.can_get_out() and _flat(clinic.center(), m.position) < CLINIC_REACH * 0.6:
			return {"prompt": Keys.short("drive") + ": hand %s over at the clinic" % g.first_name, "do": func() -> void:
				var c := med.case_of(g)
				m.cargo = null
				if not c.is_empty():
					med.delivered(c, false)}
		return {"prompt": "%s is aboard: drive to the clinic" % g.first_name}
	var c := _guest_down(m.position, GUEST_REACH)
	if c.is_empty():
		return {}
	var g: Visitor = Game.live(c["guest"])
	if not m.can_get_out():
		return {"prompt": "Stop beside %s" % g.first_name}
	if bool(c["critical"]):
		return {"prompt": Keys.short("drive") + ": lift %s aboard (he needs the clinic)" % g.first_name if g.male else Keys.short("drive") + ": lift %s aboard (she needs the clinic)" % g.first_name, "do": func() -> void:
			_take_aboard(c, m, "Being driven to the clinic by the owner")
			m.cargo = g}
	return {"prompt": Keys.short("drive") + ": treat %s" % g.first_name, "do": func() -> void:
		var was: Object = Game.live(c["by"])
		med.treated_on_spot(c)
		if is_instance_valid(was) and was is Medic and (was as Medic).case == c:
			(was as Medic)._finish()}


# --- Security cart --------------------------------------------------------------------

## A guest making a scene: stopped at the door, the owner settles it himself.
static func _cart(c: SecurityCart) -> Dictionary:
	var sec := Game.security
	if sec == null:
		return {}
	for s: Dictionary in sec.scenes:
		var b: Building = Game.live(s["building"])
		var far := _flat(b.center(), c.position)
		if far < 14.0 + (b.data["size"] as Vector2i).length():
			if not c.can_get_out():
				return {"prompt": "Stop at the %s" % b.display_name()}
			return {"prompt": Keys.short("drive") + ": calm the guest in the %s" % b.display_name(), "do": func() -> void:
				c.settled += 1
				sec.settle_now(s)}
		return {"prompt": "A guest is making a scene in the %s: %s %s" % [b.display_name(), Units.dist(far), ParkMap.compass(b.center().x - c.position.x, b.center().z - c.position.z)]}
	return {}


# --- Handing back half-done work -------------------------------------------------------

## The owner got out with an animal or a guest aboard: the crew takes it from here.
static func resume(v: Node3D) -> void:
	var map := Game.map
	if v is Helicopter:
		var h := v as Helicopter
		if h.sling != null and is_instance_valid(h.sling):
			var d := h.sling
			if d.home_cell == ParkMap.NO_CELL:
				h.sling = null
				_set_down(d, map.nearest_walkable(map.world_to_cell(h.position), 12))
			else:
				h.task = {"type": "tranq", "target": d}
				h.phase = "lift"
				var p := map.cell_center(d.home_cell)
				h._set_goal(Vector3(p.x, h._ground(p.x, p.z) + Helicopter.SLING + 0.5, p.z), false)
		elif h.cargo != null and is_instance_valid(h.cargo):
			var c := Game.medical.case_of(h.cargo)
			if c.is_empty():
				h.cargo = null
				return
			h.task = {"type": "case", "case": c}
			h.phase = "carry"
			var clinic := Game.medical.nearest_clinic(h.position)
			if clinic != null:
				c["to"] = "clinic"
				h._set_goal(h._landing_spot(map.world_to_cell(clinic.center())), true)
			else:
				c["to"] = "mainland"
				var off := h._offshore()
				h._set_goal(Vector3(off.x, h._ground(off.x, off.z) + Helicopter.CRUISE_HEIGHT, off.z), false)
	elif v is Medic and not v is SecurityCart:
		var m := v as Medic
		if m.cargo != null and is_instance_valid(m.cargo):
			var c := Game.medical.case_of(m.cargo)
			if c.is_empty():
				m.cargo = null
				return
			m.case = c
			m.phase = "carry"
			m._go_to(m._park_cell())
	elif v is Vehicle:
		var j := v as Vehicle
		if j.kind == "ranger" and j.carrying != null and is_instance_valid(j.carrying):
			var d := j.carrying
			if d.home_cell == ParkMap.NO_CELL:
				j.carrying = null
				_set_down(d, map.nearest_walkable(j.cell(), 12))
			else:
				j.job = {"type": "tranq", "target": d}
				j.phase = "deliver"
				if not j._go_to(d.home_cell):
					j._deliver(d)
		elif j.kind == "tour" and not j.riders.is_empty() and j.phase != "drive":
			# They came for a tour: the guide gives them one.
			j._route.clear()
			var starts := map.access_cells(j.home, "track")
			if not starts.is_empty():
				for c in map.tour_route(starts[0]):
					j._route.append(map.cell_center(c))
			j.phase = "drive"
