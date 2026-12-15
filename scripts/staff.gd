class_name Staff
extends Node
## Keeps every staff building crewed and hands out jobs:
##   Ranger Station: two ranger jeeps. Jobs by priority: requested
##     tranquilizing, escaped carnivores, other escapees, sick animals.
##   Maintenance Workshop: two mechanics' trucks. Jobs by priority: broken
##     fences, broken-down buildings, damaged fences.
##   Cleaning Hut: two cleaners on foot, who find litter themselves.
##   Landscaping Shed: two landscapers (`Gardener`) who mow the grass by the
##     paths and tend the gardens (`grounds`).
##   Guest Services Office: two employees (`Surveyor`) who ask guests about
##     their visit; they write the Feedback window's `report`.
##   Security Post: two guards (`Guard`) who patrol among the guests, keep a
##     loose dinosaur off them and give first aid until the medics come.
##   Safari Tour Station: one tour jeep. Bus Depot: one bus.
## The player chooses how many of each kind to employ (Staff window), from 0 to
## the crew of every building of that kind (`capacity`); wages are paid per
## person employed (`payroll`), and fewer staff means slower service.

## Vehicle crews per building kind. (Any kind added here is employed, paid and
## shown in the Staff window like the rest.)
## Two buses a depot (Matt, 2026-12-13: it was one): half the wait at a stop.
const CREW := {"ranger": 2, "maintenance": 2, "tour": 1, "bus_depot": 2}
## Staff on foot per building kind.
const WALKERS := {"cleaning": 2, "landscaping": 2, "guest_services": 2, "security": 3, "hq": 1, "lab": 1}
## Kinds with one post in the whole park, however many buildings they have
## (the head paleontologist works from the first Fossil Lab).
const ONE_PER_PARK := ["lab"]
## The advisers, Dave and Paula: with the park from its first day, never laid
## off. They advise without a building; these posts are their desks (the Park
## Headquarters, the first Fossil Lab), where they are seen and paid.
const PERMANENT := ["hq", "lab"]
const CLEANERS_PER_HUT := 2
## Of a Security Post's three, two walk and the third drives its cart.
const GUARDS_ON_FOOT := 2
## A day's pay for one person, for kinds whose building has no "salaries"
## (otherwise a person costs the building's salaries / its crew).
## The scale (Matt, 2026-12-08): Dave $500, Paula $300, nobody else over $200:
## rangers $200, mechanics $150, tour and bus drivers $120, guest services
## $100, cleaners and landscapers $80. Security guards $120 (ours, 2026-12-10).
const WAGES := {"tour": 120, "lab": 300}
const ROLE_NAMES := {"ranger": "Rangers", "maintenance": "Mechanics", "tour": "Tour drivers",
	"bus_depot": "Bus drivers", "cleaning": "Cleaners", "landscaping": "Landscapers", "guest_services": "Guest services", "security": "Security", "hq": "Park manager", "lab": "Head paleontologist"}
## What fewer of them means, for the Staff window.
const ROLE_NOTES := {
	"ranger": "Ranger jeeps catch escaped dinosaurs and treat sick ones. Fewer means a longer wait.",
	"maintenance": "Mechanics mend fences and fix broken-down buildings. Fewer means repairs wait.",
	"tour": "A Safari Tour Station without its driver closes.",
	"bus_depot": "Without a driver the park bus doesn't run.",
	"cleaning": "Each cleaner keeps the paths clean for %d more guests." % GUESTS_PER_CLEANER,
	"landscaping": "Landscapers mow the grass along the paths and tend the gardens within 80 m of their shed. The shed needs no path.",
	"guest_services": "They survey guests for the Feedback window: more staff, fresher and fuller reports.",
	"security": "Two guards patrol within 140 m of their post and the third drives its cart. They stop theft, calm guests who make a scene, keep a loose dinosaur off the guests near them and give first aid.",
	"hq": "Dave reviews the park every few hours and advises you (Manager window). His salary is paid from the Park Headquarters.",
	"lab": "Paula advises on digs and hatching (Paleontology window) and runs the paleontology studies once there is a Fossil Lab, where her salary is paid.",
}
## Litter: guests use the bins, and the bins cope, as long as there are enough
## cleaners to empty them. A park manages FREE_GUESTS guests with no cleaners at
## all, and every cleaner looks after GUESTS_PER_CLEANER more. Beyond that the
## bins overflow and guests start dropping litter (`litter_pressure` > 0).
const FREE_GUESTS := 30
## (80 since 2026-12-09, Matt: 45 needed seven huts for a park of 650.)
const GUESTS_PER_CLEANER := 80

var vehicles: Array[Vehicle] = []
## The stops the buses call at, line after line (`bus`). Empty unless a depot
## has a bus on the road and there are at least two usable stops.
var bus_route: Array[Building] = []
## The bus lines, what their legs take and the trip planner (`BusLines`).
var bus := BusLines.new()
var _bus_warned := false
var _stop_cells := {}   # stop -> {"walk": Vector2i, "road": Vector2i}
var cleaners: Array[Cleaner] = []
var staff_deaths := 0         # killed since the park was loaded
var manual_tranq: Array[Dinosaur] = []
var returned := 0   # escapees brought home, for objectives and tests
## 0 while the cleaners keep up; rises to 1 as guests outnumber what they can
## handle by half again. Scales how much litter guests drop.
var litter_pressure := 0.0
var gardeners: Array[Gardener] = []
var surveyors: Array[Surveyor] = []
var guards: Array[Guard] = []
## The park manager on foot (Park Headquarters; the advice is Game.manager's).
var managers: Array[ParkManager] = []
## The head paleontologist on foot (a Fossil Lab; the advice is Game.paleo's).
var paleontologists: Array[ParkManager] = []
## Sick dinosaurs the player (or the manager) asked a ranger to treat first.
var manual_treat: Array[Dinosaur] = []
var manual_catch: Array[Stock] = []   # wild goats and pigs the player sent rangers for
var caught := 0     # wild animals rangers have let out in exhibits, for tests
## Grass and garden upkeep (landscapers).
var grounds := Grounds.new()
## Posts the player has left empty, per staff kind (missing: everyone employed).
var unfilled := {}
## The latest guest survey (guest services): {"at" (game days), "staff",
## "summary", "advice", "stars", "rating"}, or {} if there has never been one.
var report := {}

## The staff's own random numbers (pauses, picks, how long an outing lasts): a
## stream apart, seeded from the run's seed, so that nothing drawn per frame
## shifts what the staff do and they shift nobody else's dice.
var rng := RandomNumberGenerator.new()

var _tick := 0.0
## During `_sync` only: the park's buildings by kind, counted once for the round.
var _census := {}
var _counted := false
var _threats: Array[Vector3] = []
var _threats_at := -10.0
var _report_t := 0.0


## Who works when, and the walks to and from work (see Shifts).
var shifts: Shifts


func _ready() -> void:
	grounds.setup(Game.map.n)
	shifts = Shifts.new()
	add_child(shifts)
	rng.seed = Sim.seed_of("staff")
	# On the tick (docs/perf/tick-rest.md).
	Sim.register("staff", self)
	Sim.register("vehicles", Vehicle.Fleet.new())


## One tick (Sim slot "staff"): the half-second round (who is employed, jobs
## for the jeeps and trucks, the guests' report), then everyone at work on
## foot, then the shifts and those off duty.
func sim_tick(dt: float) -> void:
	_tick -= dt
	if _tick <= 0.0:
		_tick = 0.5
		_sync()
		var capacity := cleaning_capacity()
		litter_pressure = clampf((Game.visitors.size() - capacity) / (capacity * 0.5), 0.0, 1.0)
		_assign("ranger", _ranger_jobs())
		_assign("maintenance", _maintenance_jobs())
		_update_report(0.5)
	bus.tick(dt)
	# One standing aside for a vehicle (`StaffWalker.make_way`) waits.
	for c in cleaners:
		if not c.stepping_aside(dt):
			c.sim_tick(dt)
		c.ticked()
	for g in gardeners:
		if not g.stepping_aside(dt):
			g.sim_tick(dt)
		g.ticked()
	for s in surveyors:
		if not s.stepping_aside(dt):
			s.sim_tick(dt)
		s.ticked()
	for g in guards:
		if not g.stepping_aside(dt):
			g.sim_tick(dt)
		g.ticked()
	for m in managers:
		if not m.stepping_aside(dt):
			m.sim_tick(dt)
		m.ticked()
	for p in paleontologists:
		if not p.stepping_aside(dt):
			p.sim_tick(dt)
		p.ticked()
	shifts.sim_tick(dt)


## Every frame: everyone on foot between his last two simulated places, the
## legs walked by the ground covered in the frame's game time.
func draw_frame(delta: float, alpha: float) -> void:
	var dt := Game.sim_dt(delta)
	for c in cleaners:
		c.draw_frame(dt, alpha)
	for g in gardeners:
		g.draw_frame(dt, alpha)
	for s in surveyors:
		s.draw_frame(dt, alpha)
	for g in guards:
		g.draw_frame(dt, alpha)
	for m in managers:
		m.draw_frame(dt, alpha)
	for p in paleontologists:
		p.draw_frame(dt, alpha)
	for c in shifts.commuters:
		if is_instance_valid(c):
			c.draw_frame(dt, alpha)


func to_dict() -> Dictionary:
	return {"unfilled": unfilled, "grounds": grounds.to_dict(), "bus": bus.to_dict()}


## Old saves have no staff data: everyone employed, the grass freshly tidy.
func from_dict(d: Dictionary) -> void:
	unfilled = {}
	var u: Dictionary = d.get("unfilled", {})
	for k: String in u:
		unfilled[k] = int(u[k])
	grounds.setup(Game.map.n)
	if d.has("grounds"):
		grounds.from_dict(d["grounds"])
	bus.from_dict(d.get("bus", {}))


# --- Employment ----------------------------------------------------------------

## Every staff kind (building kinds with a crew), vehicle crews first.
static func kinds() -> Array[String]:
	var out: Array[String] = []
	for k: String in CREW:
		out.append(k)
	for k: String in WALKERS:
		out.append(k)
	return out


static func crew_size(kind: String) -> int:
	return int(CREW.get(kind, WALKERS.get(kind, 0)))


static func role_name(kind: String) -> String:
	return String(ROLE_NAMES.get(kind, kind.capitalize()))


## A day's pay for one person of `kind`.
static func wage(kind: String) -> int:
	if WAGES.has(kind):
		return int(WAGES[kind])
	for key: String in Game.BUILDINGS:
		var info: Dictionary = Game.BUILDINGS[key]
		if info.get("kind", "") == kind and info.has("salaries"):
			return roundi(float(info["salaries"]) / maxf(1.0, crew_size(kind)))
	return 0


## Most that can be employed: the crew of every building of that kind.
func capacity(kind: String) -> int:
	var n := (_census.get(kind, []) as Array).size() if _counted else Game.count_buildings(kind)
	if ONE_PER_PARK.has(kind):
		return mini(1, n)
	return crew_size(kind) * n


func employed(kind: String) -> int:
	var cap := capacity(kind)
	if PERMANENT.has(kind):
		return cap
	return clampi(cap - int(unfilled.get(kind, 0)), 0, cap)


## Hires or lays off staff of `kind` (takes effect at once; vehicles out on a
## job finish it first).
func set_employed(kind: String, count: int) -> void:
	if PERMANENT.has(kind):
		return
	var cap := capacity(kind)
	var left := cap - clampi(count, 0, cap)
	if left <= 0:
		unfilled.erase(kind)
	else:
		unfilled[kind] = left
	_sync()


## Daily wages of everyone employed.
func payroll() -> int:
	var total := 0
	for k in kinds():
		total += employed(k) * wage(k)
	return total


## True if a building's crew is paid per person here (not from its "salaries").
func pays(b: Building) -> bool:
	return crew_size(String(b.data.get("kind", ""))) > 0


## How many of `kind`'s employees work from each of its buildings: spread
## evenly, earlier buildings first.
func _posts(kind: String) -> Dictionary:
	var out := {}
	var mine: Array = []
	if _counted:
		mine = _census.get(kind, [])
	else:
		for b in Game.buildings:
			if b.data.get("kind", "") == kind:
				mine.append(b)
	if mine.is_empty():
		return out
	var staff := employed(kind)
	var each := staff / mine.size()
	var extra := staff % mine.size()
	for i in mine.size():
		out[mine[i]] = mini(crew_size(kind), each + (1 if i < extra else 0))
	return out


# --- Housing -------------------------------------------------------------------
# (Matt, 2026-12-10. The figures are ours.) Everyone on the payroll needs a
# bed. Employee Lodges come first: a lodger pays LODGE_RENT a day. Those left
# over take free rooms at the Resort Hotels, STAFF_PER_ROOM to a room and
# without paying, so those rooms earn nothing. They never turn out a guest who
# has booked: they take rooms as they fall free. With no room anywhere they
# come over from the mainland each morning, and the park pays COMMUTE_COST a
# day for each one's transport (Matt, 2026-12-13: $150 per unlodged employee).

const LODGE_RENT := 20
const STAFF_PER_ROOM := 2
const COMMUTE_COST := 150
## Where the staff sleep, worked out twice a game-second and never saved:
## "staff" (everyone employed), "beds" (in all lodges), "lodged", "hotel"
## (employees in hotel rooms), "rooms" (the rooms they hold), "none".
var housing := {"staff": 0, "beds": 0, "lodged": 0, "hotel": 0, "rooms": 0, "none": 0}


## Everyone on the payroll.
func headcount() -> int:
	var n := 0
	for k in kinds():
		n += employed(k)
	return n


## A day's rent from the employees living in lodges.
func rent() -> int:
	return int(housing["lodged"]) * LODGE_RENT


## A day's transport for the employees with no bed on the island, charged as
## "Staff transport" at the end of the day.
func commute_cost() -> int:
	return int(housing["none"]) * COMMUTE_COST


## Gives every employee a bed: lodges in the order built, then hotel rooms
## that are free (`Building.staff_rooms`, which `vacancies` leaves out).
func _house() -> void:
	var left := headcount()
	var out := {"staff": left, "beds": 0, "lodged": 0, "hotel": 0, "rooms": 0, "none": 0}
	for b in Game.buildings:
		if b.beds() > 0:
			b.residents = mini(left, b.beds())
			left -= b.residents
			out["beds"] += b.beds()
			out["lodged"] += b.residents
	for b in Game.buildings:
		if b.rooms() > 0:
			var want := ceili(float(left) / STAFF_PER_ROOM)
			b.staff_rooms = clampi(want, 0, b.rooms() - b.occupants.size())
			var here := mini(left, b.staff_rooms * STAFF_PER_ROOM)
			left -= here
			out["hotel"] += here
			out["rooms"] += b.staff_rooms
	out["none"] = left
	housing = out


## One line on where the staff sleep, for the Staff window and Dave.
func housing_text() -> String:
	var h := housing
	if int(h["staff"]) == 0:
		return "Nobody is employed yet."
	var bits: Array[String] = []
	if int(h["lodged"]) > 0:
		bits.append("%d in Employee Lodges ($%d rent a day)" % [int(h["lodged"]), rent()])
	if int(h["hotel"]) > 0:
		bits.append("%d in %d free hotel room%s" % [int(h["hotel"]), int(h["rooms"]), "" if int(h["rooms"]) == 1 else "s"])
	if int(h["none"]) > 0:
		bits.append("%d coming over from the mainland each day ($%s a day in transport)" % [int(h["none"]), Hud.thousands(commute_cost())])
	return "Housing: %s." % ", ".join(bits)


# --- Guest services -------------------------------------------------------------

## Game-seconds between reports: four times a day per employee.
func report_interval() -> float:
	return Game.DAY_LENGTH / (4.0 * maxf(1.0, employed("guest_services")))


func _update_report(dt: float) -> void:
	var staff := employed("guest_services")
	if staff == 0:
		return
	_report_t -= dt
	if _report_t > 0.0 and not report.is_empty():
		return
	_report_t = report_interval()
	report = {"at": Grounds.now(), "staff": staff, "summary": Game.feedback_summary(),
		"advice": Game.rating_advice(), "stars": Game.star_counts(), "rating": Game.rating}


## Grass blocks and gardens other landscapers are already seeing to.
func gardener_targets(except: Gardener) -> Dictionary:
	var out := {}
	for g in gardeners:
		if g != except:
			if g.job_block >= 0:
				out[g.job_block] = true
			if g.job_garden != null:
				out[g.job_garden] = true
	return out


## All staff on foot except cleaners (for picking and the inspector).
func walkers() -> Array[StaffWalker]:
	var out: Array[StaffWalker] = []
	out.append_array(gardeners)
	out.append_array(surveyors)
	out.append_array(guards)
	out.append_array(managers)
	out.append_array(paleontologists)
	if shifts != null:
		for c in shifts.commuters:
			if is_instance_valid(c):
				out.append(c)
	return out


func count(kind: String) -> int:
	var n := 0
	for v in vehicles:
		if v.kind == kind:
			n += 1
	return n


## How many guests the park's cleaners can keep the paths clean for.
func cleaning_capacity() -> int:
	return FREE_GUESTS + GUESTS_PER_CLEANER * cleaners.size()


func ranger_count() -> int:
	return count("ranger")


## Asks a ranger to spay or neuter a dinosaur (Matt, 2026-12-13): it is done
## when one gets to it, after loose and sick animals, and paid then
## (`Game.spay_cost`). The wish is kept on the animal, so it is saved.
## False, with a notice, when there is nobody to send.
func request_spay(d: Dinosaur) -> bool:
	if d.dead or d.sterile or not Game.has(&"staff"):
		return false
	if ranger_count() == 0:
		if capacity("ranger") > 0:
			Game.post("You have no rangers employed: hire some in the Staff window.", "warn")
		else:
			Game.post("You need a Ranger Station to have dinosaurs spayed or neutered.", "warn")
		return false
	d.spay_wanted = true
	return true


func request_tranq(d: Dinosaur) -> void:
	if ranger_count() == 0:
		if capacity("ranger") > 0:
			Game.post("You have no rangers employed: hire some in the Staff window.", "warn")
		else:
			Game.post("You need a Ranger Station to tranquilize dinosaurs.", "warn")
		return
	if not manual_tranq.has(d):
		manual_tranq.append(d)
		Game.post("A ranger has been sent to tranquilize %s." % d.display_name, "info", true)


## The path tiles with litter a cleaner would sweep (`Cleaner.SWEEP_FROM`), as
## of this game-second: one pass over the paths for every cleaner who is
## looking for work. (A tile swept since may still be listed: the cleaner
## looks at its litter again.)
func littered() -> PackedInt64Array:
	if Sim.tick - _littered_at >= 15 or Sim.tick < _littered_at:
		_littered_at = Sim.tick
		_littered = PackedInt64Array()
		var map := Game.map
		var litter := map.litter
		for id in map.staff_graph.get_point_ids():
			if litter[id] >= Cleaner.SWEEP_FROM:
				_littered.append(id)
	return _littered

var _littered := PackedInt64Array()
var _littered_at := -1000


## Tiles other cleaners are already heading for.
func cleaner_targets(except: Cleaner) -> Dictionary:
	var out := {}
	for c in cleaners:
		if c != except and c.target != ParkMap.NO_CELL:
			out[c.target] = true
	return out


## Building `b` has been moved: whatever is parked at it goes to its new place.
## Staff on foot walk back to it by themselves.
func building_moved(b: Building) -> void:
	for v in vehicles:
		if v.home == b:
			v.home_moved()
	if Game.medical != null:
		for u in Game.medical.units():
			if u.get("home") == b:
				u.call("home_moved")
	_update_buses()


## Matches crews to buildings as they are built and demolished.
## Also lays off staff beyond what the player employs (a vehicle once it is
## back from its job, so no dinosaur is dropped and no guest stranded).
func _sync() -> void:
	# One look at the park's buildings for the whole round (it runs twice a
	# game-second: asking Game for each kind's count, and looking each
	# employee's building up in the list, took two to four milliseconds).
	_census.clear()
	var live := {}
	for b in Game.buildings:
		live[b] = true
		var kind: String = b.data.get("kind", "")
		if kind != "":
			if not _census.has(kind):
				_census[kind] = []
			(_census[kind] as Array).append(b)
	_counted = true
	_sync_crews(live)
	_counted = false
	_census.clear()


func _sync_crews(live: Dictionary) -> void:
	var posts := {}   # building -> how many work from it
	for k in kinds():
		posts.merge(_posts(k))
	var have := {}
	for i in range(vehicles.size() - 1, -1, -1):
		var v := vehicles[i]
		var gone := not is_instance_valid(v.home) or not live.has(v.home)
		var n := 0 if gone else int(have.get(v.home, 0)) + 1
		var surplus := not gone and n > int(posts.get(v.home, 0)) and not v.has_job() and v.carrying == null and v.riders.is_empty() and not v.player_aboard
		if gone or surplus:
			if surplus and v.kind == "tour":
				v.home.tour_open = false
			v.dismiss()
			if Game.selected == v:
				Game.select(null)
			v.queue_free()
			vehicles.remove_at(i)
		else:
			have[v.home] = n
	_trim(cleaners, posts, have, live)
	_trim(gardeners, posts, have, live)
	_trim(surveyors, posts, have, live)
	# A Security Post: two guards on foot, and its third employee has the cart.
	var foot := {}
	for b: Building in posts:
		if b.data.get("kind", "") == "security":
			foot[b] = mini(GUARDS_ON_FOOT, int(posts[b]))
	_trim(guards, foot, have, live)
	var carted := {}
	if Game.security != null:
		var carts := Game.security.carts
		for i in range(carts.size() - 1, -1, -1):
			var c := carts[i]
			var gone := not is_instance_valid(c.home) or not live.has(c.home)
			if gone or (int(posts.get(c.home, 0)) <= GUARDS_ON_FOOT and c.is_free() and c.pilot == null):
				c.dismiss()
				if Game.selected == c:
					Game.select(null)
				c.queue_free()
				carts.remove_at(i)
			else:
				carted[c.home] = true
	_trim(managers, posts, have, live)
	_trim(paleontologists, posts, have, live)
	for b: Building in posts:
		var kind: String = b.data.get("kind", "")
		for k in range(int(have.get(b, 0)), int(posts[b])):
			if CREW.has(kind):
				var v := Vehicle.new()
				v.setup("bus" if kind == "bus_depot" else kind, b)
				Game.entities.add_child(v)
				vehicles.append(v)
			elif kind == "cleaning":
				var c := Cleaner.new()
				c.setup(b)
				Game.entities.add_child(c)
				cleaners.append(c)
			elif kind == "landscaping":
				var g := Gardener.new()
				g.setup(b)
				Game.entities.add_child(g)
				gardeners.append(g)
			elif kind == "guest_services":
				var s := Surveyor.new()
				s.setup(b)
				Game.entities.add_child(s)
				surveyors.append(s)
			elif kind == "security":
				if k < GUARDS_ON_FOOT:
					var s := Guard.new()
					s.setup(b)
					Game.entities.add_child(s)
					guards.append(s)
				elif not carted.has(b) and Game.security != null:
					var cart := SecurityCart.new()
					cart.setup(b)
					Game.entities.add_child(cart)
					Game.security.carts.append(cart)
					carted[b] = true
			elif kind == "hq":
				var m := ParkManager.new()
				m.setup(b)
				Game.entities.add_child(m)
				managers.append(m)
			elif kind == "lab":
				var p := ParkManager.new()
				p.setup(b, Game.paleo, Paleontologist.BODY, "In the lab, going over the fossils")
				Game.entities.add_child(p)
				paleontologists.append(p)
	# (After the crews: a bus just put on the road runs its line at once.)
	_update_buses()
	_house()


## Removes staff on foot whose building is gone or who are no longer employed,
## counting the rest into `have` (building -> number).
func _trim(list: Array, posts: Dictionary, have: Dictionary, live: Dictionary) -> void:
	for i in range(list.size() - 1, -1, -1):
		var w: Node3D = list[i]
		var home: Variant = w.get("home")
		var gone := not is_instance_valid(home) or not live.has(home)
		var n := int(have.get(home, 0)) + 1 if not gone else 0
		if gone or n > int(posts.get(home, 0)):
			if Game.selected == w:
				Game.select(null)
			w.queue_free()
			list.remove_at(i)
		else:
			have[home] = n


## Staff on foot the helicopter's gun can hit: everyone but the two advisers,
## whom the park cannot do without.
func targets() -> Array[Node3D]:
	var out: Array[Node3D] = []
	out.append_array(cleaners)
	out.append_array(gardeners)
	out.append_array(surveyors)
	out.append_array(guards)
	return out


## A member of staff has been killed (the owner's gun: nothing else harms
## them): compensation as for a guest, and his place stays empty until the
## player hires again in the Staff window.
func lost(w: Node3D) -> void:
	var list: Array = cleaners
	if w is Gardener:
		list = gardeners
	elif w is Surveyor:
		list = surveyors
	elif w is Guard:
		list = guards
	if not list.has(w):
		return
	list.erase(w)
	var home: Variant = w.get("home")
	var kind: String = (home as Building).data.get("kind", "") if is_instance_valid(home) else ""
	if kind != "":
		unfilled[kind] = int(unfilled.get(kind, 0)) + 1
	staff_deaths += 1
	if Game.selected == w:
		Game.select(null)
	Game.charge(Game.DEATH_COMPENSATION, "Compensation")
	Game.post("%s was killed! Compensation paid: $%d. The post is empty until you hire again." % [String(w.get("display_name")), Game.DEATH_COMPENSATION], "alert")
	w.queue_free()
	_sync()


# --- Security ------------------------------------------------------------------

## Whether a security guard is within `reach` meters of `p`.
func guard_near(p: Vector3, reach: float) -> bool:
	var r2 := reach * reach
	for g in guards:
		if g.position.distance_squared_to(p) < r2:
			return true
	if Game.security != null:
		for c in Game.security.carts:
			if c.pilot == null and c.position.distance_squared_to(p) < r2:
				return true
	return false


## The buildings of `kind` with at least one employee.
func staffed(kind: String) -> Array[Building]:
	var out: Array[Building] = []
	var posts := _posts(kind)
	for b: Building in posts:
		if int(posts[b]) > 0:
			out.append(b)
	return out


## A guest took fright beside a guard and kept his head: the nearest guard's tally.
func note_calmed(p: Vector3) -> void:
	var best: Guard = null
	var best_d := INF
	for g in guards:
		var d := g.position.distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = g
	if best != null:
		best.calmed += 1


## The guests other guards are seeing to.
func guard_wards(except: Guard) -> Dictionary:
	var out := {}
	for g in guards:
		if g != except and g.ward != null:
			out[g.ward] = true
	return out


## Where the danger is for the guards of `post`: the nearest loose, waking
## carnivore or high-security species within their reach, or the giant
## anywhere in the park. Vector3.INF when all is quiet. Worked out once a
## game-second for all guards.
func threat_for(post: Building) -> Vector3:
	var now := Grounds.now() * Game.DAY_LENGTH
	if absf(now - _threats_at) >= 1.0:
		_threats_at = now
		_threats.clear()
		for d in Game.dinosaurs:
			if d.loose and not d.dead and not d.carried and d.state != Dinosaur.State.SLEEP and (d.is_carnivore() or d.needs_high_fence()):
				_threats.append(d.position)
		if Game.titan != null and Game.titan.scares(Game.titan.position):
			_threats.append(Game.titan.position)
	var best := Vector3.INF
	var best_d := INF
	var at := post.center()
	var reach := (Guard.WORK_RADIUS * Game.CELL + Guard.THREAT_NEAR)
	for p in _threats:
		var d := Vector2(p.x - at.x, p.z - at.z).length()
		if d < reach and d < best_d:
			best_d = d
			best = p
	return best


## Where guests wait for the bus at a stop (a path cell beside it).
func stop_walk_cell(b: Building) -> Vector2i:
	return _stop_cells[b]["walk"] if _stop_cells.has(b) else ParkMap.NO_CELL


## Where the bus pulls in at a stop (a road cell beside it).
func stop_road_cell(b: Building) -> Vector2i:
	return _stop_cells[b]["road"] if _stop_cells.has(b) else ParkMap.NO_CELL


## Recomputes the bus lines (`BusLines`, only when the stops, depots or buses
## changed) and tells the map which pavements they link.
func _update_buses() -> void:
	var map := Game.map
	var depot: Building = null
	var stops := {}   # usable stop -> walk cell
	_stop_cells.clear()
	for b in Game.buildings:
		var kind: String = b.data.get("kind", "")
		if kind == "bus_depot" and depot == null:
			depot = b
		elif kind == "bus_stop":
			_watch_stop(b)
			var walk := Shifts.access(b, "visitor")
			var road := Shifts.access(b, "road")
			if walk != ParkMap.NO_CELL and road != ParkMap.NO_CELL:
				_stop_cells[b] = {"walk": walk, "road": road}
				stops[b] = walk
	# Each depot's buses on the road. No bus runs without a driver (Staff
	# window): guests then walk.
	var fleet := {}
	for v in vehicles:
		if v.kind == "bus" and is_instance_valid(v.home) and not v.is_queued_for_deletion():
			if not fleet.has(v.home):
				fleet[v.home] = [] as Array[Vehicle]
			(fleet[v.home] as Array[Vehicle]).append(v)
	var route := bus.update(stops, fleet)
	bus_route = route
	# Say once when a depot has nowhere to run its bus (again if it recurs).
	var driven := employed("bus_depot") > 0
	var idle := depot != null and driven and stops.size() < 2
	if idle and not _bus_warned:
		var usable := 0
		var unusable := 0
		for b in Game.buildings:
			if b.data.get("kind", "") == "bus_stop":
				if _stop_cells.has(b):
					usable += 1
				else:
					unusable += 1
		var why := "Build at least two Bus Stops (Roads menu), each touching both a guest path and a road."
		if unusable > 0:
			why += " %d of your stops can't be used: they need a path and a road right beside them." % unusable
		Game.post("The park bus has no route (%d usable stop%s). %s" % [usable, "" if usable == 1 else "s", why], "warn")
	_bus_warned = idle
	var links := PackedInt32Array()
	for b in route:
		links.append(map.idx_v(stop_walk_cell(b)))
	map.set_bus_links(links)


## A stop leaves the route the moment it is demolished (or freed any other
## way), not at the next staffing round: guests plan rides and buses look for
## their stop in between, and a freed stop in the route stopped them (Matt,
## 2026-12-13, after demolishing a Bus Stop). The map's links and the warning
## catch up at the next round, as before.
func _watch_stop(b: Building) -> void:
	var gone := _stop_gone.bind(b)
	if not b.tree_exiting.is_connected(gone):
		b.tree_exiting.connect(gone)


func _stop_gone(b: Building) -> void:
	bus.stop_gone(b)
	_stop_cells.erase(b)
	if bus_route.has(b):
		bus_route.erase(b)
		if bus_route.size() < 2:
			bus_route.clear()   # as `_update_buses` leaves it: no route with fewer than two stops


## Sends a ranger to treat a sick dinosaur ahead of other jobs (the manager's
## one-click action; rangers treat sick animals anyway, in turn).
func request_treat(d: Dinosaur) -> bool:
	if ranger_count() == 0 or not d.sick or d.dead:
		return false
	if not manual_treat.has(d):
		manual_treat.append(d)
	return true


## Sends rangers for a wild goat or pig, to let it out in the carnivores'
## exhibit that most needs one. False if there are no rangers or no such exhibit.
func request_catch(a: Stock) -> bool:
	var stock := Game.livestock
	if ranger_count() == 0 or stock == null or not stock.is_wild(a) or stock.best_exhibit() < 0:
		return false
	if not manual_catch.has(a):
		manual_catch.append(a)
	return true


## Whether rangers have been sent for `a` or are on their way to it.
func catching(a: Stock) -> bool:
	if manual_catch.has(a):
		return true
	for v in vehicles:
		if v.kind == "ranger" and v.has_job() and is_same(v.job.get("target"), a):
			return true
	return false


## The vehicle zones a job's vehicle must reach (ParkMap.drive_zone): the
## animal to treat, spay or dart; for a catch the wild animal and the exhibit
## it goes to. None for fence and building work, which is done from the
## nearest place a vehicle gets to.
func job_zones(j: Dictionary) -> Array[int]:
	var map := Game.map
	var out: Array[int] = []
	var t: Variant = j["target"]
	if t is Dinosaur:
		out.append(map.drive_zone((t as Dinosaur).cell()))
	elif t is Stock:
		out.append(map.drive_zone((t as Stock).cell()))
		if j.has("home"):
			out.append(map.drive_zone(j["home"]))
	return out


func _zones_fit(zone: int, need: Array[int]) -> bool:
	for z in need:
		if z < 0 or z != zone:
			return false
	return true


## Whether a ranger jeep can drive to cell `c` (through gates, never over a
## fence): one of them, or a Ranger Station's parking place, is in its zone.
func ranger_reaches(c: Vector2i) -> bool:
	var map := Game.map
	var z := map.drive_zone(c)
	if z < 0:
		return false
	for v in vehicles:
		if v.kind == "ranger" and map.drive_zone(v.cell()) == z:
			return true
	for b in Game.buildings:
		if is_instance_valid(b) and b.data.get("kind", "") == "ranger":
			for a in map.access_cells(b, "road") + map.access_cells(b, "dino"):
				if map.drive_zone(a) == z:
					return true
	return false


## A cell of region `r`. Jobs remember an exhibit by one, because regions are
## numbered afresh whenever anything is built.
func _region_cell(r: int) -> Vector2i:
	var cells: PackedInt32Array = Game.map.region_cells.get(r, PackedInt32Array())
	return Game.map.cell_of(cells[cells.size() / 2]) if not cells.is_empty() else ParkMap.NO_CELL


## Wild livestock for the carnivores (Matt, 2026-12-09): the ones the player
## pointed out, and one for each of their exhibits that has run low.
func _catch_jobs(jobs: Array[Dictionary]) -> void:
	var stock := Game.livestock
	if stock == null:
		return
	for i in range(manual_catch.size() - 1, -1, -1):
		var a := manual_catch[i]
		var r := stock.best_exhibit()
		if not is_instance_valid(a) or not stock.is_wild(a) or r < 0:
			manual_catch.remove_at(i)
		else:
			jobs.append({"type": "catch", "target": a, "region": r, "home": _region_cell(r), "manual": true})
	if stock.wild_count == 0:
		return
	var busy := {}
	for v in vehicles:
		if v.kind == "ranger" and v.has_job() and v.job.get("type") == "catch":
			busy[v.catch_region()] = true
	for r in stock.needy():
		if busy.has(r):
			continue
		var cells: PackedInt32Array = Game.map.region_cells.get(r, PackedInt32Array())
		if cells.is_empty():
			continue
		var a := stock.wild_nearest(Game.map.cell_center(Game.map.cell_of(cells[cells.size() / 2])))
		if a != null and not manual_catch.has(a):
			jobs.append({"type": "catch", "target": a, "region": r, "home": Game.map.cell_of(cells[cells.size() / 2])})


## A dinosaur to dart or treat comes before livestock (Matt, 2026-12-09): for
## each such job nobody has and no idle jeep can take, a jeep out catching
## is called off (an animal already aboard is let go where the jeep is).
func _recall_catchers(jobs: Array[Dictionary]) -> void:
	var waiting := 0
	for j in jobs:
		if j["type"] != "catch" and ranger_for(j["target"]) == null:
			waiting += 1
	if waiting == 0:
		return
	var catchers: Array[Vehicle] = []
	for v in vehicles:
		if v.kind != "ranger":
			continue
		if not v.has_job():
			waiting -= 1
		elif v.job.get("type") == "catch":
			catchers.append(v)
	for v in catchers:
		if waiting <= 0:
			break
		v.drop_catch()
		waiting -= 1


## The ranger jeep already on its way to `d`, or null. A job's target is not
## always an animal (a jeep carrying caught livestock has the cell it is bound
## for), and `==` between a cell and an object is an error: hence `is_same`.
func ranger_for(d: Dinosaur) -> Vehicle:
	for v in vehicles:
		if v.kind == "ranger" and v.has_job() and is_same(v.job.get("target"), d):
			return v
	return null


func _ranger_jobs() -> Array[Dictionary]:
	var jobs: Array[Dictionary] = []
	for i in range(manual_treat.size() - 1, -1, -1):
		var d := manual_treat[i]
		if not is_instance_valid(d) or d.dead or not d.sick:
			manual_treat.remove_at(i)
		elif not d.carried:
			jobs.append({"type": "treat", "target": d, "manual": true})
	for i in range(manual_tranq.size() - 1, -1, -1):
		var d := manual_tranq[i]
		if not is_instance_valid(d) or d.dead or d.state == Dinosaur.State.SLEEP:
			manual_tranq.remove_at(i)
		else:
			jobs.append({"type": "tranq", "target": d, "manual": true})
	var later: Array[Dictionary] = []
	for d in Game.dinosaurs:
		if d.dead or d.carried or not d.loose:
			continue
		if d.state == Dinosaur.State.SLEEP and d.home_cell == ParkMap.NO_CELL:
			continue
		var j := {"type": "tranq", "target": d}
		if d.is_carnivore():
			jobs.append(j)
		else:
			later.append(j)
	jobs.append_array(later)
	for d in Game.dinosaurs:
		if d.sick and not d.dead and not d.carried:
			jobs.append({"type": "treat", "target": d})
	for d in Game.dinosaurs:
		if d.spay_wanted and not d.sterile and not d.dead and not d.carried:
			jobs.append({"type": "spay", "target": d})
	_catch_jobs(jobs)
	return jobs


func _maintenance_jobs() -> Array[Dictionary]:
	var jobs: Array[Dictionary] = []
	var map := Game.map
	for e: Vector3i in map.broken:
		jobs.append({"type": "repair", "target": e})
	for b in Game.buildings:
		if b.broken:
			jobs.append({"type": "fix", "target": b})
	for e: Vector3i in map.damaged:
		jobs.append({"type": "repair", "target": e})
	return jobs


func _assign(kind: String, jobs: Array[Dictionary]) -> void:
	var idle: Array[Vehicle] = []
	var claimed := {}
	if kind == "ranger":
		_recall_catchers(jobs)
	for v in vehicles:
		if v.kind != kind:
			continue
		if v.has_job():
			claimed[v.job["target"]] = true
		else:
			idle.append(v)
	if idle.is_empty():
		return
	var map := Game.map
	# Where each can drive (Matt, 2026-12-13: through gates only): a job
	# inside an exhibit with no gate is nobody's.
	var zones: Array[int] = []
	for v in idle:
		zones.append(map.drive_zone(v.cell()))
	for j in jobs:
		if idle.is_empty():
			break
		var target: Variant = j["target"]
		if claimed.has(target):
			continue
		var where: Vector3
		if target is Vector3i:
			where = map.edge_midpoint(target)
		elif target is Building:
			where = (target as Building).center()
		elif target is Stock:
			where = (target as Stock).position
		else:
			where = (target as Dinosaur).position
		var need := job_zones(j)
		var best := -1
		for k in idle.size():
			if not _zones_fit(zones[k], need):
				continue
			if best < 0 or idle[k].position.distance_squared_to(where) < idle[best].position.distance_squared_to(where):
				best = k
		if best < 0:
			continue
		idle[best].assign(j)
		zones.remove_at(best)
		idle.remove_at(best)
		claimed[target] = true
		if j.has("manual"):
			if target is Stock:
				manual_catch.erase(target)
			else:
				manual_tranq.erase(target)
				manual_treat.erase(target)
