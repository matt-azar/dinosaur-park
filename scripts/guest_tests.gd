class_name GuestTests
extends Node
## Test drivers for guests, medical care and hotkeys (added by main.gd):
##   --disperse[=FRAMES]: every game day (and at the end) prints how guests are
##     spread over the park: the share within 40 m of the entrance, their mean
##     straight-line distance from it, the share on buses, and what the guests
##     near the gate are doing. Combine with --demo, --scratch or --load=SLOT.
##   --preytest (with --demo): a loose raptor hunts the owner on foot, bites,
##     knocks him down; he wakes at the clinic and the park pays; nothing hunts
##     him across a fence or at the wheel.
##   --stopgonetest (with --demo): a Bus Stop on a route of three is bulldozed;
##     the route drops it at once, guests plan rides on what is left, and a
##     freed stop in the route does not stop a guest's planning (Matt,
##     2026-12-13: errors from Visitor._plan_bus after demolishing a stop).

const NEAR := 40.0

var main: Node
var _args := {}
var _frame := 0
var _samples: Array[Vector3] = []   # (near share, mean distance, guests)
var _ratings: Array[float] = []
var _sample_t := 0.0
var _income := {}   # finance category -> total over the run (whole days)
var _day := -1
var _viewable := {}   # species -> (samples in view of a path, samples)
var _day0 := -1     # the first whole day counted in _income
var _t0 := 0.0
var _money0 := 0
var _guests0 := 0
## Species whose nearest animal is further than this from the gate are "far".
const FAR := 150.0


func _init(m: Node, args: Dictionary) -> void:
	main = m
	_args = args


func _process(delta: float) -> void:
	_frame += 1
	if _args.has("disperse"):
		_disperse(delta)
	if _args.has("venuetest") and _frame == 20:
		_venue_test()
	if _args.has("medtest"):
		_med_test()
	if _args.has("hotkeytest"):
		_hotkey_test()
	if _args.has("flytest"):
		_fly_test()
	if _args.has("fly"):
		_fly_look()
	if _args.has("drivetest"):
		_drive_test()
	if _args.has("preytest"):
		_prey_test()
	if _args.has("jobtest") and _frame == 150:
		_job_test()
	if _args.has("drive") and _frame == 40:
		_drive_look()
	if (_args.has("seattest") or _args.has("seats")) and _frame == 20:
		# The demo park has no buses: a depot and a stop a little way in.
		Game.research.unlock_all()
		var near: Vector2i = Game.map.entrance_cell
		for k in range(4, 12):
			if Game.map.is_visitor_cell(Game.map.entrance_cell + Vector2i(0, k)):
				near = Game.map.entrance_cell + Vector2i(0, k)
		main._place_with_road("bus_stop", near, true)
		main._place_with_road("bus_depot", near + Vector2i(8, 2), false)
	if _args.has("seattest") and _frame == 60:
		_seat_test()
	if _args.has("seats") and _frame == 40:
		_seat_look()
	if _door_bus != null:
		# (One stop is no route: the bus is held there and its doors run from here.)
		_door_bus._show_aboard()
		_door_bus._show_door()
		_door_bus._tick_doors(Game.sim_dt(1.0 / 60.0))
	if _args.has("partytest") and _frame == 20:
		_party_test()
	if _args.has("migratetest") and _frame == 20:
		_migrate_test()
	if _args.has("entrancetest") and _frame == 20:
		_entrance_test()
	if _args.has("entrance2") and _frame == 20:
		_second_entrance()
	if _args.has("stopgonetest"):
		_stop_gone_test()


# --- Dispersal -----------------------------------------------------------------

## {"n", "near", "mean", "bus", "far", "doing": {state: count}} over the guests now in the park.
static func dispersal() -> Dictionary:
	var map := Game.map
	var gate := map.cell_center(map.entrance_cell)
	var n := 0
	var near := 0
	var far := 0
	var bus := 0
	var total := 0.0
	var doing := {}
	for v in Game.visitors:
		if v.dead:
			continue
		n += 1
		var d := Vector2(v.position.x - gate.x, v.position.z - gate.z).length()
		total += d
		if d < NEAR:
			near += 1
			var s := v.state_name()
			if s.begins_with("At the ") or s.begins_with("Eating") or s.begins_with("Sitting"):
				s = "Using a building"
			doing[s] = int(doing.get(s, 0)) + 1
			if v.state == Visitor.S.WALK and not v.is_follower():
				var k := "walk:" + v.plan + (":bus" if not v._bus.is_empty() else "")
				doing[k] = int(doing.get(k, 0)) + 1
		if d > 120.0:
			far += 1
		if v.state == Visitor.S.WAIT_BUS or (v.state == Visitor.S.RIDE and v.bus_to() != null):
			bus += 1
	return {"n": n, "near": float(near) / maxf(1.0, n), "mean": total / maxf(1.0, n), "far": float(far) / maxf(1.0, n), "bus": bus, "doing": doing}


## Share of the guest path network within NEAR meters of the entrance: what an
## even spread over the paths would put there.
static func path_share_near() -> float:
	var map := Game.map
	var gate := map.cell_center(map.entrance_cell)
	var ids := map.visitor_graph.get_point_ids()
	var near := 0
	for id in ids:
		var p := map.cell_center(map.cell_of(int(id)))
		if Vector2(p.x - gate.x, p.z - gate.z).length() < NEAR:
			near += 1
	return float(near) / maxf(1.0, ids.size())


func _disperse(delta: float) -> void:
	var end := int(_args.get("disperse", "1"))
	if end <= 1:
		end = 12000
	if _frame == 1:
		Visitor.log_exits = true
		Visitor.exit_log.clear()
		Visitor.bus_trips = 0
		Medical.guest_seconds = 0.0
		Medical.risk_seconds = 0.0
		Medical.causes = {}
		_t0 = (Game.day + Game.day_time) * Game.DAY_LENGTH
		_money0 = Game.money
		_guests0 = Game.visitors_total
	if _day != Game.day:
		if _day >= 0 and _day0 < 0:
			_day0 = Game.day   # the day that was running at the start is not a whole one
		elif _day >= 0:
			for k: String in Game.finance_yesterday:
				_income[k] = int(_income.get(k, 0)) + int(Game.finance_yesterday[k])
		_day = Game.day
	_sample_t -= Game.sim_dt(delta)
	if _sample_t <= 0.0 and Game.map.in_bounds(Game.map.entrance_cell):
		_sample_t = 20.0
		# How often each species can be watched from a path at all.
		for dino in Game.dinosaurs:
			if dino.dead:
				continue
			var pid := Game.map.visitor_graph.get_closest_point(Vector2(dino.cell()))
			var ok := pid >= 0 and Game.map.cell_center(Game.map.cell_of(pid)).distance_to(dino.position) <= Visitor.VIEW_RANGE * 0.8
			var tally: Vector2 = _viewable.get(dino.species, Vector2.ZERO)
			_viewable[dino.species] = tally + Vector2(1.0 if ok else 0.0, 1.0)
		var d := dispersal()
		if int(d["n"]) >= 10:
			_samples.append(Vector3(d["near"], d["mean"], d["n"]))
			if Game.has_rating():
				_ratings.append(Game.rating)
	if _frame % 2400 == 0 or _frame == end:
		var d := dispersal()
		var stops := []
		if Game.staff != null:
			for b in Game.staff.bus_route:
				stops.append("%d@%.0fm" % [b.queue.size(), b.center().distance_to(Game.map.cell_center(Game.map.entrance_cell))])
		var est := 0.0
		var real := 0.0
		for b in Visitor.bus_log:
			est += b.x
			real += b.y
		print("  stop queues: ", stops, " bus trips %d: planned %.0f s, took %.0f s" % [Visitor.bus_log.size(), est / maxf(1.0, Visitor.bus_log.size()), real / maxf(1.0, Visitor.bus_log.size())])
		print("DISPERSE frame %d day %d guests %d: %d%% within %d m of the gate, mean %.0f m, %d%% beyond 120 m, %d on buses; near the gate: %s" % [
			_frame, Game.day, d["n"], roundi(float(d["near"]) * 100.0), NEAR, d["mean"], roundi(float(d["far"]) * 100.0), d["bus"], d["doing"]])
	if _frame == end:
		var near := 0.0
		var mean := 0.0
		var w := 0.0
		# Skip the first fifth: the park is still filling from the gate.
		for i in range(_samples.size() / 5, _samples.size()):
			var s := _samples[i]
			near += s.x * s.z
			mean += s.y * s.z
			w += s.z
		var stars := 0.0
		for i in range(_ratings.size() / 5, _ratings.size()):
			stars += _ratings[i]
		stars /= maxf(1.0, _ratings.size() - _ratings.size() / 5)
		print("DISPERSE AVERAGE %d%% within %d m of the gate (paths there: %d%%), mean %.0f m from it, over %d samples; mean rating %.2f (now %.2f), money %d, guests so far %d" % [
			roundi(near / maxf(1.0, w) * 100.0), NEAR, roundi(path_share_near() * 100.0), mean / maxf(1.0, w), _samples.size(), stars, Game.rating, Game.money, Game.visitors_total])
		var fin: Array[String] = []
		for k: String in _income:
			fin.append("%s %+d" % [k, int(_income[k])])
		print("DISPERSE FINANCE since start (deaths %d): %s" % [Game.visitor_deaths, ", ".join(fin)])
		_reach_report()
		get_tree().quit()


## How far the guests who went home had got, what they saw, and what the park
## earned (per day and per minute of play at normal speed).
func _reach_report() -> void:
	var map := Game.map
	var gate := map.cell_center(map.entrance_cell)
	var secs := (Game.day + Game.day_time) * Game.DAY_LENGTH - _t0
	# Species on show: wow, and how far the nearest one is from the gate.
	var near := {}
	var count := {}
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var dist := Vector2(d.position.x - gate.x, d.position.z - gate.z).length()
		near[d.species] = minf(float(near.get(d.species, INF)), dist)
		count[d.species] = int(count.get(d.species, 0)) + 1
	var far_species: Array[String] = []
	var best_species := ""
	for sp: String in near:
		if float(near[sp]) > FAR:
			far_species.append(sp)
		if best_species == "" or float(Game.SPECIES[sp]["wow"]) > float(Game.SPECIES[best_species]["wow"]):
			best_species = sp
	var groups := {"day": [], "resort": []}
	for e in Visitor.exit_log:
		(groups["resort" if int(e["nights"]) > 0 else "day"] as Array).append(e)
	print("REACH over %.0f game-s (%.1f days of %.0f s, %.1f min of play at 1x): %d guests went home, %d arrived, bus trips %d (%.2f a guest)" % [
		secs, secs / Game.DAY_LENGTH, Game.DAY_LENGTH, secs / 60.0, Visitor.exit_log.size(), Game.visitors_total - _guests0,
		Visitor.bus_trips, Visitor.bus_trips / maxf(1.0, Visitor.exit_log.size())])
	for g: String in groups:
		var list: Array = groups[g]
		if list.is_empty():
			continue
		var r: Array[float] = []
		var t := 0.0
		var seen := 0.0
		var happy := 0.0
		var spent := 0.0
		var saw_far := 0
		var saw_best := 0
		var used := {"bus": 0, "tour": 0, "museum": 0, "view": 0}
		var per := {}
		var parts := {}
		for e: Dictionary in list:
			for k: String in e["parts"]:
				parts[k] = float(parts.get(k, 0.0)) + float(e["parts"][k])
			r.append(float(e["reach"]))
			t += float(e["time"])
			seen += (e["seen"] as Array).size()
			happy += float(e["happy"])
			spent += float(e["spent"])
			var any_far := false
			for sp: String in e["seen"]:
				per[sp] = int(per.get(sp, 0)) + 1
				any_far = any_far or far_species.has(sp)
			saw_far += 1 if any_far else 0
			saw_best += 1 if (e["seen"] as Array).has(best_species) else 0
			for k: String in used:
				used[k] = int(used[k]) + (1 if bool(e[k]) else 0)
		r.sort()
		var n := float(list.size())
		var over := func(m: float) -> float:
			var c := 0
			for x in r:
				if x >= m:
					c += 1
			return c / n * 100.0
		print("REACH %s guests %d: farthest from the gate p10 %.0f, p25 %.0f, median %.0f, p75 %.0f, p90 %.0f m; reached 100 m %.0f%%, 150 m %.0f%%, 200 m %.0f%%, 250 m %.0f%%, 300 m %.0f%%" % [
			g, list.size(), r[int(n * 0.1)], r[int(n * 0.25)], r[int(n * 0.5)], r[int(n * 0.75)], r[int(n * 0.9)],
			over.call(100.0), over.call(150.0), over.call(200.0), over.call(250.0), over.call(300.0)])
		print("REACH %s: stayed %.0f game-s, species seen %.2f of %d, saw a far species (over %d m: %s) %.0f%%, saw the best (%s) %.0f%%, happiness %.2f, spent $%.0f each; used bus %.0f%%, tour %.0f%%, museum %.0f%%, view %.0f%%" % [
			g, t / n, seen / n, near.size(), int(FAR), ", ".join(far_species), saw_far / n * 100.0, best_species, saw_best / n * 100.0, happy / n, spent / n,
			int(used["bus"]) / n * 100.0, int(used["tour"]) / n * 100.0, int(used["museum"]) / n * 100.0, int(used["view"]) / n * 100.0])
		var rows: Array[String] = []
		var order := near.keys()
		order.sort_custom(func(a: String, b: String) -> bool: return float(near[a]) < float(near[b]))
		for sp: String in order:
			var tally: Vector2 = _viewable.get(sp, Vector2(0, 1))
			rows.append("%s (wow %.1f, x%d, %.0f m, by a path %.0f%% of the time) %.0f%%" % [sp, float(Game.SPECIES[sp]["wow"]), int(count[sp]), float(near[sp]), tally.x / maxf(1.0, tally.y) * 100.0, int(per.get(sp, 0)) / n * 100.0])
		print("REACH %s saw: %s" % [g, "; ".join(rows)])
		var bits: Array[String] = []
		for k: String in parts:
			bits.append("%s %+.2f" % [k, float(parts[k]) / n])
		print("REACH %s happiness parts (base %.2f): %s" % [g, Game.BASE_HAPPINESS, ", ".join(bits)])
	var gdays := Medical.guest_seconds / Game.DAY_LENGTH
	var ordinary := int(Medical.causes.get("ordinary", 0))
	var rep := ParkSim.report()
	print("EMERGENCIES %d ordinary in %.0f guest-days: %.2f per 1,000 guest-days (aim %.2f; expected %.1f); frights %d, mauled %d on top; mean risk %.3f (Medical.MEAN_RISK %.3f); day guests %d of cap %d, all guests %d" % [
		ordinary, gdays, ordinary / maxf(1.0, gdays) * 1000.0, 1000.0 / Medical.GUEST_DAYS_PER_EMERGENCY, gdays / Medical.GUEST_DAYS_PER_EMERGENCY,
		int(Medical.causes.get("fright", 0)), int(Medical.causes.get("mauled", 0)), Medical.risk_seconds / maxf(1.0, Medical.guest_seconds), Medical.MEAN_RISK,
		Game.day_visitors(), int(rep["cap"]), Game.visitors.size()])
	var income := 0
	var costs := 0
	for k: String in _income:
		var v := int(_income[k])
		if Game.INCOME_CATEGORIES.has(k):
			income += v
		elif Game.RUNNING_CATEGORIES.has(k):
			costs -= v
	var days := maxf(1.0, float(Game.day - _day0))
	var whole := days * Game.DAY_LENGTH
	print("REACH MONEY over %d whole days: income $%.0f a day, running costs $%.0f, profit $%.0f a day; per minute of play at 1x: income $%.0f, profit $%.0f; rating now %.2f" % [
		int(days), income / days, costs / days, (income - costs) / days, income / whole * 60.0, (income - costs) / whole * 60.0, Game.rating])


# --- Medical (--medtest, with --demo) ------------------------------------------------
# 1. A guest collapses with no clinic or helipad: nobody comes, they leave with
#    "no_help" and the rating advice says to build a clinic.
# 2. With a First Aid Clinic and a Helipad: a minor case beside the
#    clinic is helped in on foot, one along the street gets the paramedic, and a
#    critical one far out on the island is flown in by the air ambulance.
# 3. A dinosaur loose by the paths: the helicopter flies out and darts it.

var _med := {}


func _spawn_guest_at(c: Vector2i) -> Visitor:
	var g := Visitor.new()
	g.setup(c, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = Game.map.cell_center(c)
	return g


## A guest path cell between `lo` and `hi` cells from `from` (NO_CELL if none).
func _path_cell_between(from: Vector2i, lo: float, hi: float) -> Vector2i:
	var map := Game.map
	var best := ParkMap.NO_CELL
	var best_d := INF
	for id in map.visitor_graph.get_point_ids():
		var c := map.cell_of(int(id))
		var d := Vector2(c - from).length()
		if d >= lo and d <= hi and absf(d - (lo + hi) * 0.5) < best_d:
			best_d = absf(d - (lo + hi) * 0.5)
			best = c
	return best


## A road cut after dispatch leaves the paramedic to finish on foot.
## Use an isolated buggy in a separate vehicle zone from the real guest.
func _med_cut_off(v: Visitor) -> bool:
	var map := Game.map
	var target := map.world_to_cell(v.position)
	for d in Game.dinosaurs:
		var c := d.cell()
		if not map.is_drivable(c) or map.vehicle_reaches(c, target):
			continue
		var buggy := Medic.new()
		buggy.position = map.cell_center(c)
		buggy.drive = Drive.new(buggy)
		buggy.drive.park_clear()
		var here := buggy.position
		var request := {"guest": v, "critical": false}
		buggy.assign(request)
		buggy._work(1.0 / 60.0)
		var ok := buggy.position == here and buggy.phase == "treat" and bool(request.get("reached", false))
		buggy.drive.retire()
		buggy.free()
		return ok
	return false


func _med_test() -> void:
	var s := _med
	var map := Game.map
	var med := Game.medical
	var cx := Game.map_cells / 2
	if _frame == 20:
		Game.research.unlock_all()
		Game.set_speed(4.0)
		var g := _spawn_guest_at(Vector2i(cx, 20))
		g.collapse("fall")
		med.case_of(g)["left"] = 3.0
		s["g0"] = g
		s["stage"] = 1
		return
	match int(s.get("stage", 0)):
		1:
			var g: Visitor = s["g0"]
			if is_instance_valid(g) and not g.dead:
				return
			var last: Dictionary = Game.feedback[-1] if not Game.feedback.is_empty() else {}
			s["no_help"] = (last.get("thoughts", []) as Array).has("no_help")
			var advice := ""
			for a: Array in Game.rating_advice():
				advice += String(a[1])
			s["advice"] = advice.contains("First Aid Clinic")
			s["lost"] = med.lost
			# Now a clinic by the entrance and a helipad on open ground.
			var clinic: Building = main._place_with_road("first_aid", Vector2i(cx - 3, 18), true)
			var spot: Vector2i = main._dry_spot(0, 5, 0, 5, 1.0)
			var pad := BuildTool.spawn_building("helipad", spot)
			s["clinic"] = clinic
			s["pad"] = pad
			s["stage"] = 2
			s["t0"] = _frame
		2:
			if _frame < int(s["t0"]) + 90:
				return
			var clinic: Building = s["clinic"]
			var cc := map.world_to_cell(clinic.center())
			# Beside the clinic (walked in), along the paths (paramedic), far out (helicopter).
			var near := _path_cell_between(cc, 2.0, 8.0)
			var mid := _path_cell_between(cc, 30.0, 60.0)
			var far := map.nearest_walkable(cc + Vector2i(0, 120), 20)
			s["cells"] = [near, mid, far]
			var g1 := _spawn_guest_at(near)
			g1.collapse("asthma")
			var g2 := _spawn_guest_at(mid)
			g2.collapse("faint")
			if not _med_cut_off(g2):
				print("MEDTEST FAIL (a cut-off paramedic must reach the patient without moving the buggy)")
				get_tree().quit(1)
				return
			print("MEDTEST cut-off crew reached the guest on foot, buggy stayed put")
			var g3 := _spawn_guest_at(far)
			g3.collapse("heart")
			s["walked"] = med.case_of(g1).get("by") is Building
			s["medic"] = med.case_of(g2).get("by") is Medic
			s["heli"] = med.case_of(g3).get("by") is Helicopter
			s["g"] = [g1, g2, g3]
			s["stage"] = 3
			s["t0"] = _frame
		3:
			var gs: Array = s["g"]
			# (A guest who went home is freed: read them through Game.live.)
			var g1 := Game.live(gs[0]) as Visitor
			var g2 := Game.live(gs[1]) as Visitor
			var g3 := Game.live(gs[2]) as Visitor
			s["max_alt"] = maxf(float(s.get("max_alt", 0.0)), med.helis[0].position.y - map.ground_y(med.helis[0].position.x, med.helis[0].position.z) if not med.helis.is_empty() else 0.0)
			var up1 := is_instance_valid(g1) and not g1.dead and g1.emergency == "" and g1.thoughts.has("treated")
			var up2 := is_instance_valid(g2) and not g2.dead and g2.emergency == "" and g2.thoughts.has("treated")
			var gone3 := not is_instance_valid(g3) or g3.dead
			if (up1 and up2 and gone3 and med.flown >= 1) or _frame > int(s["t0"]) + 5000:
				s["up1"] = up1
				s["up2"] = up2
				s["flown"] = med.flown
				s["treated"] = med.treated
				s["secs3"] = (_frame - int(s["t0"])) / 60.0 * Game.speed
				# A loose herbivore by the paths, for the helicopter.
				var dc := map.nearest_walkable(Vector2i(cx + 12, 8), 10)
				var d := BuildTool.spawn_dino("edmontosaurus", dc)
				map.ensure_regions()
				s["dino"] = d
				s["stage"] = 4
				s["t0"] = _frame
		4:
			var d: Dinosaur = s["dino"]
			var h: Helicopter = med.helis[0] if not med.helis.is_empty() else null
			var darted := h != null and h.darted > 0
			if darted or _frame > int(s["t0"]) + 3000:
				var ok: bool = s["no_help"] and s["advice"] and int(s["lost"]) == 1 and s["walked"] and s["medic"] and s["heli"] \
					and s["up1"] and s["up2"] and int(s["flown"]) >= 1 and float(s["max_alt"]) > 15.0 and darted
				if h != null:
					print("  helicopter: %s (%s), dinosaur %s" % [h.status, h.phase, d.state_name()])
				print("MEDTEST %s (alone: no_help thought %s, advice names the clinic %s, lost %d; helped in on foot %s, paramedic sent %s, helicopter sent %s; walked-in treated %s, paramedic treated %s, flown %d, all done in %.0f game-s, helicopter climbed to %.0f m; loose %s (loose %s) darted from the air %s in %.0f game-s)" % [
					"PASS" if ok else "FAIL", s["no_help"], s["advice"], s["lost"], s["walked"], s["medic"], s["heli"], s["up1"], s["up2"], s["flown"], s["secs3"],
					s["max_alt"], d.display_name, d.loose, darted, (_frame - int(s["t0"])) / 60.0 * Game.speed])
				get_tree().quit()


# --- Flying the helicopter (--flytest, with --demo) -----------------------------------
# The owner boards the helicopter on its Helipad, climbs, flies forward and is
# kept clear of the ground; an emergency far away takes it over with the owner
# aboard and hands it back; out on open ground (the pilot flies it home); aboard
# again and back to the strategy view in mid-air.

var _fly := {}


## The helicopter's gun: off until armed, kills the goat it is aimed at and
## nothing else, sets the rest running. "ok" or what went wrong.
func _gun_check(h: Helicopter) -> String:
	var stock := Game.livestock
	var map := Game.map
	var c := map.nearest_walkable(map.world_to_cell(h.position), 30)
	if c == ParkMap.NO_CELL:
		return "no ground below"
	var goats: Array[Stock] = []
	for i in 3:
		goats.append(stock._make("goat", c, null))
		goats[i].position = map.cell_center(c) + Vector3(i * 3.0, 0, 0)
	var pig := stock._make("pig", c, null)
	pig.position = map.cell_center(c) + Vector3(-3.0, 0, 0)
	stock._rebuild_grid()
	if h.gun_on:
		return "armed before G"
	h.test_aim = goats[0].position + Vector3(0, 0.4, 0)
	h.test_fire = true
	h._work_gun(0.1, true)
	if h.firing or goats[0].health < 1.0:
		return "fired while safe"
	if not h.toggle_gun() or not String(Game.player.target().get("prompt", "")).begins_with("Gun live"):
		return "G did not arm it"
	for i in 6:
		h._work_gun(0.1, true)
	if not goats[0].dead or goats[0].cause != "shot" or h.gun_kills != 1:
		return "the goat aimed at was not shot (health %.2f)" % goats[0].health
	if goats[1].dead or goats[2].dead or pig.dead:
		return "others were hit"
	if h.mark.t <= 0.0 or not h.mark.kill:
		return "no kill marker (%.2f, %s)" % [h.mark.t, h.mark.kill]
	stock._step(0.6)
	stock._step(0.6)
	if goats[1].state != "flee" or pig.state != "flee":
		return "the others did not run (%s, %s)" % [goats[1].state, pig.state]
	# The giant is the one other thing it hurts.
	var titan := Game.titan
	if not titan.summon(c):
		return "no giant to shoot at"
	h.test_aim = titan.position + Vector3.UP * Titan.HEIGHT * 0.6
	for i in 10:
		h._work_gun(0.1, true)
	if absf(Titan.MAX_HEALTH - titan.health - Helicopter.GUN_DAMAGE) > 1.0:
		return "a second of fire took %.0f off the giant" % (Titan.MAX_HEALTH - titan.health)
	h.test_aim = titan.position + Vector3(40, Titan.HEIGHT * 0.6, 0)
	var before := titan.health
	h._work_gun(0.1, true)
	if titan.health != before:
		return "a burst wide of the giant hurt it"
	h.test_aim = titan.position + Vector3.UP * Titan.HEIGHT * 0.6
	titan.health = Helicopter.GUN_DAMAGE * 0.15
	for i in 3:
		h._work_gun(0.1, true)
	if titan.mode != Titan.Mode.DYING or titan.kills != 1:
		return "the giant did not fall"
	titan._gone()
	# Anything alive can be shot (Matt, 2026-12-09): a guest, a member of staff
	# and one of the park's dinosaurs, each with what its death costs.
	var at := map.cell_center(c)
	var guest := Visitor.new()
	guest.setup(c, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(guest)
	Game.visitors.append(guest)
	guest.position = at + Vector3(6, 0, 0)
	var deaths := Game.visitor_deaths
	var money := Game.money
	h.test_aim = guest.position + Vector3.UP * 0.9
	h._work_gun(0.1, true)
	if guest.health >= 1.0 or guest.dead:
		return "a guest took no harm, or fell to one round"
	for i in 6:
		h._work_gun(0.1, true)
	if not guest.dead or Game.visitor_deaths != deaths + 1 or Game.money != money - Game.DEATH_COMPENSATION:
		return "a shot guest did not die at the usual cost"
	if Game.staff.targets().is_empty():
		return "no staff on foot to test"
	var worker: Node3D = Game.staff.targets()[0]
	var post: String = (worker.get("home") as Building).data.get("kind", "")
	var staffed := Game.staff.employed(post)
	worker.position = at + Vector3(-6, 0, 0)
	money = Game.money
	h.test_aim = worker.position + Vector3.UP * 0.9
	for i in 7:
		h._work_gun(0.1, true)
	if Game.staff.targets().has(worker) or Game.staff.employed(post) != staffed - 1 or Game.money != money - Game.DEATH_COMPENSATION or Game.staff.staff_deaths != 1:
		return "shot staff: the post was not left empty at the usual cost"
	Game.staff.set_employed(post, staffed)
	if Game.dinosaurs.is_empty():
		return "no dinosaur to test"
	var beast: Dinosaur = Game.dinosaurs[0]
	beast.position = at + Vector3(0, 0, 8)
	h.test_aim = beast.position + Vector3.UP * beast.model.head_height() * 0.45
	# A herbivore near where the gun hits bolts, as goats and pigs do (Matt,
	# 2026-12-13: not only when hit).
	var near: Dinosaur = null
	for o in Game.dinosaurs:
		if o != beast and not o.dead and not o.is_carnivore():
			near = o
			break
	if near != null:
		near.position = beast.position + Vector3(15.0, 0, 0)
		near.state = Dinosaur.State.IDLE
	h._work_gun(0.1, true)
	if beast.health >= 1.0 or beast.dead:
		return "a dinosaur took no harm, or fell to one round"
	for i in 80:
		h._work_gun(0.1, true)
	if not beast.dead or beast.cause_of_death != "shot from the helicopter":
		return "a shot dinosaur did not die"
	if near != null and (near.state != Dinosaur.State.FLEE or near.health < 1.0):
		return "a dinosaur near the gun's strike did not bolt, or was hit (%s)" % near.state_name()
	for manager in Game.staff.managers:
		if Game.staff.targets().has(manager):
			return "an adviser can be shot"
	h.test_fire = false
	h._work_gun(0.1, true)
	h.toggle_gun()
	h.test_aim = Vector3.INF
	if h.gun_on or h.firing:
		return "G did not make it safe"
	for a in stock.animals.duplicate():
		a.remove()
	return "ok"


func _fly_test() -> void:
	var s := _fly
	var med := Game.medical
	var pl := Game.player
	var rig: CameraRig = main.rig
	if _frame == 20:
		Game.research.unlock_all()
		s["name"] = String(Game.BUILDINGS["helipad"]["name"]) == "Helipad"
		s["pad"] = BuildTool.spawn_building("helipad", main._dry_spot(0, 5, 0, 5, 1.0))
		main._place_with_road("first_aid", Vector2i(Game.map_cells / 2 - 3, 18), true)
		s["stage"] = 1
		s["t0"] = _frame
		return
	if not s.has("stage") or med.helis.is_empty():
		return
	var h: Helicopter = med.helis[0]
	var alt := h.position.y - h._floor(h.position.x, h.position.z)
	var since := _frame - int(s["t0"])
	match int(s["stage"]):
		1:
			if since < 60:
				return
			s["could"] = h.can_take()
			rig.cycle_mode()
			pl.place_near(h.position)
			pl.position = h.position + Vector3(3.5, 0, 0)
			pl.heading = -PI / 2
			s["prompt"] = String(pl.target().get("prompt", "")) == "F: talk to the pilot     E: fly it yourself"
			pl.interact()   # F talks to the pilot, as at a car: he stays on the pad
			s["talked"] = pl.busy == "" and h.can_take() and pl.reply.begins_with("Pilot")
			pl.take_wheel()   # E takes the controls
			s["aboard"] = pl.busy == "fly" and h.pilot == pl and not h.can_take()
			h.test_input = Vector3(0, 0, 1)
			_next_fly(2)
		2:
			if alt < 30.0 and since < 900:
				return
			s["climbed"] = alt >= 30.0
			s["from"] = h.position
			h.test_input = Vector3(1, 0.15, 0)
			s["low"] = INF
			_next_fly(3)
		3:
			s["low"] = minf(float(s["low"]), alt)
			if since == 200:
				h.test_input = Vector3(1, 0, -1)   # hold it down: the ground and the trees must keep it up
			if since < 500:
				return
			var from: Vector3 = s["from"]
			s["flew"] = Vector2(h.position.x - from.x, h.position.z - from.z).length()
			s["with"] = pl.position.distance_to(h.position) < 0.1 and rig.camera.position.distance_to(h.position) < 60.0
			h.test_input = Vector3.ZERO
			# A guest collapses far away: the pilot takes over.
			var g := _spawn_guest_at(Game.map.nearest_walkable(Game.map.world_to_cell(Game.map.cell_center(main.LANDING)) + Vector2i(0, 120), 20))
			g.collapse("heart")
			s["g"] = g
			_next_fly(4)
		4:
			if since == 20:
				# The owner keeps the controls: the pilot only points the call out, until H.
				s["kept"] = not h.on_call() and not h.waiting_call().is_empty() and String(pl.target().get("prompt", "")).begins_with("H:")
				pl.hand_call()
			if since == 30:
				s["call"] = bool(s["kept"]) and h.on_call() and pl.busy == "fly" and med.case_of(s["g"]).get("by") == h
			if since < 30 or (h.on_call() and since < 8000):
				return
			s["back"] = not h.on_call() and h.pilot == pl and med.flown >= 1
			s["secs"] = since / 60.0
			h.test_input = Vector3(0, 0, -1)
			_next_fly(5)
		5:
			if not h.can_get_out() and since < 900:
				return
			s["down"] = h.can_get_out()
			pl.interact()
			var c := Game.map.world_to_cell(pl.position)
			s["out"] = pl.busy == "" and h.pilot == null and Game.map.is_walkable(c)
			_next_fly(6)
		6:
			if h.phase != "parked" and since < 3000:
				return
			s["home"] = h.can_take()
			pl.take_controls(h)
			h.test_input = Vector3(0, 0, 1)
			_next_fly(7)
		7:
			if since < 400:
				return
			s["up2"] = alt > 10.0
			s["gun"] = _gun_check(h)
			rig.cycle_mode()
			if rig.walking():
				rig.cycle_mode()
			s["left"] = pl.busy == "" and h.pilot == null and not rig.walking()
			_next_fly(8)
		8:
			if h.phase != "parked" and since < 3000:
				return
			var ok: bool = s["name"] and s["could"] and s["prompt"] and s["talked"] and s["aboard"] and s["climbed"] and float(s["flew"]) > 150.0 and float(s["low"]) > -0.01 \
				and s["with"] and s["call"] and s["back"] and s["down"] and s["out"] and s["home"] and s["up2"] and s["left"] and h.phase == "parked" and String(s["gun"]) == "ok"
			print("FLYGUN %s" % s["gun"])
			print("FLYTEST %s (named Helipad %s; boardable %s, prompt %s, F talked %s, E aboard %s; climbed %s, flew %.0f m, lowest %.1f m over the floor, player and camera with it %s; call took it over %s, handed back %s after %.0f s; landed %s, out on foot %s, flew itself home %s; up again %s, left in the air %s, parked %s)" % [
				"PASS" if ok else "FAIL", s["name"], s["could"], s["prompt"], s["talked"], s["aboard"], s["climbed"], s["flew"], s["low"], s["with"], s["call"], s["back"], s["secs"],
				s["down"], s["out"], s["home"], s["up2"], s["left"], h.phase == "parked"])
			get_tree().quit()


# --- Driving (--drivetest, with --demo) -----------------------------------------------
# The owner takes the wheel of an idle ranger jeep (E), checks both views in the
# garage, backs out while paused, drives, steers, stops and
# gets out, and the jeep goes home by itself; then takes a paramedic's buggy
# off a call (the paramedic says so), drives it away, hands it back, and the
# guest is still treated; leaving walk mode at the wheel hands back too.

var _drv := {}


func _ranger_jeep() -> Vehicle:
	for v in Game.staff.vehicles:
		if v.kind == "ranger":
			return v
	return null


## The way from `v` with the longest straight run (up to 40 m) on drivable
## ground and through no fence.
func _open_heading(v: Vehicle) -> float:
	var map := Game.map
	var best := v.drive.heading
	var far := -1.0
	for k in 16:
		var h := v.drive.heading + k * TAU / 16.0
		var fw := Vector2(sin(h), cos(h))
		var c := v.cell()
		var run := 0.0
		while run < 40.0:
			var p := Vector2(v.position.x, v.position.z) + fw * (run + 1.0)
			var q := map.world_to_cell(Vector3(p.x, 0.0, p.y))
			if q != c and (not map.is_drivable(q) or map.vehicle_fenced(c, q) or map.building_at(q) != null):
				break
			c = q
			run += 1.0
		if run > far:
			far = run
			best = h
	return best


func _drive_test() -> void:
	var s := _drv
	var pl := Game.player
	var rig: CameraRig = main.rig
	var map := Game.map
	var med := Game.medical
	if _frame == 20:
		Game.research.unlock_all()
		s["clinic"] = main._place_with_road("first_aid", Vector2i(Game.map_cells / 2 - 3, 18), true)
		s["stage"] = 1
		s["t0"] = _frame
		return
	if not s.has("stage"):
		return
	var since := _frame - int(s["t0"])
	var jeep := _ranger_jeep()
	match int(s["stage"]):
		1:
			if since < 120 or jeep == null:
				return
			rig.cycle_mode()
			# Behind it, at the garage doors (it stands in its bay, nose in,
			# beside the station's other jeep: Garage, 2026-12-13).
			var back := Vector3(sin(jeep.drive.heading), 0.0, cos(jeep.drive.heading))
			pl.position = jeep.position - back * (jeep.drive.length * 0.5 + 0.4)
			s["prompt"] = String(pl.target().get("prompt", "")).contains("E: drive it yourself")
			s["idle"] = jeep.busy_with() == ""
			pl.take_wheel()
			s["aboard"] = pl.busy == "drive" and jeep.pilot == pl and pl.reply.contains("all yours")
			s["resume_speed"] = Game.speed
			Game.set_speed(0.0)
			s["in"] = map.building_at(jeep.cell()) == jeep.home
			# The driver's seat is in the station. Turn sideways so the
			# third-person camera would be inside the garage too.
			rig._set_mode("first")
			var eye := rig.camera.position
			s["first"] = map.building_at(map.world_to_cell(pl.eye())) == jeep.home and (
				map.building_at(map.world_to_cell(eye)) == null or eye.y >= map.ground_y(eye.x, eye.z) + 7.0)
			rig.turn_by(PI * 0.5)
			rig._set_mode("third")
			eye = rig.camera.position
			s["third"] = is_equal_approx(eye.y, map.ground_y(eye.x, eye.z) + 7.4)
			rig.turn_by(-PI * 0.5)
			s["h_in"] = jeep.drive.heading
			jeep.test_input = Vector2(-1, 0)
			_next_drive(10)
		10:
			var clear := map.building_at(jeep.cell()) == null and map.building_at(map.world_to_cell(jeep.position + Vector3(sin(jeep.drive.heading), 0.0, cos(jeep.drive.heading)) * (jeep.drive.length * 0.5 + 0.3))) == null
			if not clear and since < 600:
				return
			jeep.test_input = Vector2.ZERO
			s["backed"] = Game.speed == 0.0 and clear and absf(angle_difference(float(s["h_in"]), jeep.drive.heading)) < 0.05
			if not jeep.can_get_out() and since < 900:
				return
			Game.set_speed(s["resume_speed"])
			# Facing open ground: no vehicle drives through a fence (2026-12-13).
			jeep.drive.heading = _open_heading(jeep)
			s["from"] = jeep.position
			s["h0"] = jeep.drive.heading
			jeep.test_input = Vector2(1, 0)
			_next_drive(2)
		2:
			if since == 150:
				s["speed"] = jeep.drive.speed
				jeep.test_input = Vector2(1, 1)
			if since == 210:
				jeep.test_input = Vector2(-1, 0)
			if since < 211 or (jeep.drive.speed > 0.0 and since < 600):
				return
			jeep.test_input = Vector2.ZERO
			var from: Vector3 = s["from"]
			s["drove"] = Vector2(jeep.position.x - from.x, jeep.position.z - from.z).length()
			s["turned"] = absf(angle_difference(float(s["h0"]), jeep.drive.heading))
			s["with"] = pl.position.distance_to(jeep.position) < 0.1 and rig.camera.position.distance_to(jeep.position) < 25.0
			s["dry"] = not map.is_water(jeep.cell()) and map.building_at(jeep.cell()) == null
			_next_drive(3)
		3:
			if not jeep.can_get_out() and since < 300:
				return
			pl.interact()
			s["out"] = pl.busy == "" and jeep.pilot == null and map.is_walkable(map.world_to_cell(pl.position))
			_next_drive(4)
		4:
			if not jeep._parked and since < 4000:
				return
			s["home"] = jeep._parked and jeep._berthed   # back in its bay
			# A guest collapses along the paths: the paramedic sets out, and the owner takes the buggy.
			var clinic: Building = s["clinic"]
			var g := _spawn_guest_at(_path_cell_between(map.world_to_cell(clinic.center()), 30.0, 60.0))
			g.collapse("faint")
			s["g"] = g
			_next_drive(5)
		5:
			if since < 20:
				return
			var m: Medic = med.medics[0]
			s["called"] = m.busy_with() != ""
			pl.take_controls(m)
			s["warned"] = pl.busy == "drive" and pl.reply.contains("a guest is waiting")
			m.test_input = Vector2(-1, 0)
			s["m0"] = m.position
			_next_drive(6)
		6:
			if since < 120:
				return
			var m: Medic = med.medics[0]
			var m0: Vector3 = s["m0"]
			s["took"] = m.position.distance_to(m0) > 1.0 and not m.case.is_empty()
			# Leaving walk mode at the wheel hands it back.
			rig.cycle_mode()
			if rig.walking():
				rig.cycle_mode()
			s["left"] = pl.busy == "" and m.pilot == null and not rig.walking()
			_next_drive(7)
		7:
			var g: Visitor = s["g"]
			var seen := not is_instance_valid(g) or g.emergency == ""
			if not seen and since < 6000:
				return
			var ok: bool = s["prompt"] and s["idle"] and s["aboard"] and s["in"] and s["backed"] and float(s["speed"]) > 5.0 and float(s["drove"]) > 12.0 and float(s["turned"]) > 0.3 \
				and s["first"] and s["third"] and s["with"] and s["dry"] and s["out"] and s["home"] and s["called"] and s["warned"] and s["took"] and s["left"] and seen and med.lost == 0
			print("DRIVETEST camera clear of garage: first %s, third %s" % [s["first"], s["third"]])
			print("DRIVETEST %s (prompt %s, idle %s, at the wheel %s, in its garage %s, backed out straight while paused %s; %.1f m/s, drove %.0f m, turned %.2f rad, player and camera with it %s, on dry ground %s; out %s, jeep went home into its bay %s; paramedic on a call %s, warned %s, taken %s, handed back on leaving walk mode %s, guest still seen to %s after %.0f s, lost %d)" % [
				"PASS" if ok else "FAIL", s["prompt"], s["idle"], s["aboard"], s["in"], s["backed"], s["speed"], s["drove"], s["turned"], s["with"], s["dry"], s["out"], s["home"],
				s["called"], s["warned"], s["took"], s["left"], seen, since / 60.0, med.lost])
			get_tree().quit()


# --- The owner as prey (--preytest, with --demo) -------------------------------

var _prey := {}

func _prey_test() -> void:
	var s := _prey
	var pl := Game.player
	var rig: CameraRig = main.rig
	var map := Game.map
	if _frame == 20:
		Game.research.unlock_all()
		s["clinic"] = main._place_with_road("first_aid", Vector2i(Game.map_cells / 2 - 3, 18), true)
		return
	if _frame == 60:
		rig.cycle_mode()
		var at := _path_cell_between(map.entrance_cell, 30.0, 45.0)
		pl.position = map.cell_center(at)
		# Across a fence: an animal in its exhibit never comes for him.
		var penned: Dinosaur = null
		for d in Game.dinosaurs:
			if d.is_carnivore() and not d.loose and not d.dead:
				penned = d
		if penned != null:
			var keep := pl.position
			pl.position = penned.position + Vector3(4, 0, 0)
			var r_pl := map.region_of(map.world_to_cell(pl.position))
			penned.hunger = 0.9
			s["fence"] = r_pl == map.region_of(penned.cell()) or not penned._hunt_owner()
			pl.position = keep
		else:
			s["fence"] = true
		var dc := _path_cell_between(at, 5.0, 7.0)
		var d := BuildTool.spawn_dino("deinonychus", dc)
		d.hunger = 0.6
		s["d"] = d
		s["money"] = Game.money
		s["t0"] = _frame
		return
	if not s.has("d"):
		return
	var d: Dinosaur = s["d"]
	var since := _frame - int(s["t0"])
	if not s.has("hunted") and d.state == Dinosaur.State.HUNT and d._target == pl:
		s["hunted"] = since
		s["warned"] = pl.reply.contains("hunting you")
	if pl.health < 1.0 and not s.has("bitten"):
		s["bitten"] = since
		# At the wheel he is out of reach.
		pl.busy = "drive"
		s["wheel"] = not d._valid_prey(pl)
		pl.busy = ""
	if pl.maulings == 0 and since < 3000:
		return
	# A few frames for the hunter to notice he is gone.
	if not s.has("down"):
		s["down"] = since
	if since - int(s["down"]) < 30:
		return
	var clinic: Building = s["clinic"]
	var mauled := pl.maulings == 1
	var at_clinic := pl.position.distance_to(clinic.center()) < 20.0
	var paid := int(Game.finance_today.get("Medical", 0)) == -Player.MAUL_BILL
	var let_go: bool = d.state != Dinosaur.State.HUNT or d._target != pl
	# Spared a while: the same raptor does not take him again at once.
	d.position = pl.position + Vector3(3, 0, 0)
	var spared := not d._hunt_owner()
	var ok: bool = s.has("hunted") and s.get("warned", false) and s.has("bitten") and s.get("wheel", false) and s["fence"] \
		and mauled and at_clinic and paid and let_go and spared and pl.health > 0.4
	print("PREYTEST %s (hunted after %s frames, warned %s, bitten after %s, safe at the wheel %s, safe across a fence %s, knocked down %s, at the clinic %s, bill paid %s, let go %s, spared %s, health %.2f)" % [
		"PASS" if ok else "FAIL", s.get("hunted", "-"), s.get("warned", false), s.get("bitten", "-"), s.get("wheel", false), s["fence"],
		mauled, at_clinic, paid, let_go, spared, pl.health])
	get_tree().quit()


# --- Doing the job yourself (--jobtest, with --demo) ----------------------------------
# The owner takes each vehicle over and does its work with F: the truck mends a
# fence, the jeep treats, darts, loads and lets out a dinosaur, the buggy treats
# a guest and drives another to the clinic, the helicopter darts, slings and sets
# down a dinosaur and flies a guest to the clinic. Each is charged as the crew's.

func _job(v: Node3D, word: String) -> bool:
	var a := OwnerJobs.action(v)
	if not String(a.get("prompt", "")).contains(word) or not a.has("do"):
		print("  JOB wanted '%s', got '%s'" % [word, a.get("prompt", "")])
		return false
	Game.player.take_wheel()
	return true


## Moves every other dinosaur within `reach` meters of `d` out to that distance.
func _clear_round(d: Dinosaur, reach: float) -> void:
	for o in Game.dinosaurs:
		if o == d or o.dead:
			continue
		var off := o.position - d.position
		off.y = 0.0
		if off.length() < reach:
			var dir := off.normalized() if off.length() > 0.1 else Vector3(0, 0, 1)
			var p := d.position + dir * reach
			o.position = Vector3(p.x, Game.map.ground_y(p.x, p.z), p.z)


func _put(v: Node3D, p: Vector3) -> void:
	v.position = Vector3(p.x, Game.map.ground_y(p.x, p.z), p.z)
	if v is Vehicle or v is Medic:
		v.drive.halt()


func _job_test() -> void:
	var map := Game.map
	var med := Game.medical
	var pl := Game.player
	var rig: CameraRig = main.rig
	var r := {}
	Game.research.unlock_all()
	var clinic: Building = main._place_with_road("first_aid", Vector2i(Game.map_cells / 2 - 3, 18), true)
	BuildTool.spawn_building("helipad", main._dry_spot(0, 5, 0, 5, 1.0))
	med._sync()
	rig.cycle_mode()
	var truck: Vehicle = null
	var jeep := _ranger_jeep()
	for v in Game.staff.vehicles:
		if v.kind == "maintenance":
			truck = v
	# Every vehicle answers without error, whatever it is doing.
	for v in Game.staff.vehicles:
		OwnerJobs.action(v)
	# Maintenance truck: a damaged fence.
	var edge := Vector3i(-1, -1, -1)
	for e: Vector3i in map.fences.keys() if "fences" in map else []:
		edge = e
		break
	if edge.x < 0:
		for d in Game.dinosaurs:
			var f := map.region_fence(map.region_of(d.cell()))
			if not f.is_empty():
				edge = f[0]
				break
	map.damage_fence(edge, 1.0)
	var money := Game.money
	if truck != null:
		pl.take_controls(truck)
		_put(truck, map.edge_midpoint(edge) + Vector3(2.0, 0, 2.0))
		r["mend"] = _job(truck, "mend the fence") and not map.damaged.has(edge) and Game.money == money - Game.REPAIR_COST
		pl.leave_controls()
	# Patching fence in bulk (Jobs.patch): Dave's one-click repair and the
	# Fence tool dragged along damaged sections.
	var two: Array[Vector3i] = [edge]
	for o in Game.dinosaurs:
		for e: Vector3i in map.region_fence(map.region_of(o.cell())):
			if two.size() < 2 and e != edge:
				two.append(e)
	for e in two:
		map.damage_fence(e, 0.5)
	var owed: Vector2i = Game.manager._repair_cost()
	var before := Game.money
	var by_dave: bool = Game.manager._do({"do": "repair"})
	var after_dave := Game.money
	map.damage_fence(edge, 0.5)
	var by_tool := Jobs.patch([edge])
	r["patch"] = owed.x >= Jobs.patch_cost(1) and by_dave and after_dave == before - owed.x - owed.y and by_tool \
			and Game.money == after_dave - Jobs.patch_cost(1) and map.damaged.is_empty()
	# Ranger jeep: treat, dart, load, let out at home.
	var d: Dinosaur = null
	for o in Game.dinosaurs:
		if not o.dead and o.state != Dinosaur.State.SLEEP and not o.is_carnivore():
			d = o
			break
	var home := d.position
	d.sick = true
	# The jobs go to the nearest animal: stand the rest of the herd well clear,
	# so the test does not depend on where they happened to wander.
	_clear_round(d, 40.0)
	pl.take_controls(jeep)
	_put(jeep, d.position + Vector3(4.0, 0, 0))
	money = Game.money
	r["treat"] = _job(jeep, "treat") and not d.sick and Game.money == money - Game.TREAT_COST
	r["dart"] = _job(jeep, "dart") and d.state == Dinosaur.State.SLEEP and Game.money == money - Game.TREAT_COST - Game.TRANQ_COST
	r["load"] = _job(jeep, "load") and jeep.carrying == d and d.carried
	_put(jeep, home + Vector3(12.0, 0, 0))
	var returned := Game.staff.returned
	r["out"] = _job(jeep, "out here") and jeep.carrying == null and not d.carried and d.visible and d.position.distance_to(jeep.position) < 8.0
	# Brought home counts for an escapee only, whoever brings it (Jobs.set_down):
	# not this one, which was in its exhibit, but a loose one the rangers return.
	r["count"] = Game.staff.returned == returned
	Jobs.pick_up(d, jeep)
	d.loose = true
	Jobs.set_down(d, d.home_cell, jeep, false)
	r["count"] = r["count"] and Game.staff.returned == returned + 1 and jeep.carrying == null and not d.carried and not d.loose
	pl.leave_controls()
	# Paramedic's buggy: one guest treated where he lies, one driven to the clinic.
	var m: Medic = med.medics[0]
	var cc := map.world_to_cell(clinic.center())
	var g1 := _spawn_guest_at(_path_cell_between(cc, 30.0, 60.0))
	g1.collapse("faint")
	pl.take_controls(m)
	_put(m, g1.position + Vector3(2.5, 0, 0))
	var treated := med.treated
	r["aid"] = _job(m, "treat") and g1.emergency == "" and med.treated == treated + 1
	var g2 := _spawn_guest_at(_path_cell_between(cc, 30.0, 60.0))
	g2.collapse("heart")
	_put(m, g2.position + Vector3(2.5, 0, 0))
	r["lift"] = _job(m, "aboard") and m.cargo == g2
	_put(m, clinic.center() + Vector3(0, 0, 8.0))
	r["clinic"] = _job(m, "hand") and m.cargo == null and g2.emergency == "" and med.treated == treated + 2
	pl.leave_controls()
	# Helicopter: dart from the air, sling, set down; a guest flown to the clinic.
	var h: Helicopter = med.helis[0]
	var d2: Dinosaur = null
	for o in Game.dinosaurs:
		if o != d and not o.dead and o.state != Dinosaur.State.SLEEP:
			d2 = o
			break
	_clear_round(d2, 60.0)
	pl.take_controls(h)
	if pl.busy != "fly":
		print("  JOB could not board: phase %s task %s pilot %s busy %s" % [h.phase, h.task, h.pilot, pl.busy])
	h.rotor = 1.0
	h.position = d2.position + Vector3(6.0, 22.0, 0)
	r["airdart"] = _job(h, "dart") and d2.state == Dinosaur.State.SLEEP and h.darted == 1
	h.position = d2.position + Vector3(0, Helicopter.SLING + 2.0, 0)
	r["sling"] = _job(h, "sling") and h.sling == d2 and d2.carried
	h.position = home + Vector3(-14.0, Helicopter.SLING + 2.0, 0)
	r["down"] = _job(h, "down here") and h.sling == null and not d2.carried
	var g3 := _spawn_guest_at(map.nearest_walkable(cc + Vector2i(0, 120), 20))
	g3.collapse("heart")
	var spot := h._landing_spot(map.world_to_cell(g3.position))
	h.position = spot
	h._vel = Vector3.ZERO
	r["called"] = not h.on_call() and med.case_of(g3).get("by") == null
	r["aboard"] = _job(h, "aboard") and h.cargo == g3 and med.case_of(g3).get("by") == h
	h.position = h._landing_spot(cc)
	var flown := med.flown
	r["flown"] = _job(h, "hand") and h.cargo == null and med.flown == flown + 1 and g3.emergency == ""
	pl.leave_controls()
	var ok := truck != null
	for k: String in ["mend", "patch", "treat", "dart", "load", "out", "count", "aid", "lift", "clinic", "airdart", "sling", "down", "called", "aboard", "flown"]:
		ok = ok and bool(r.get(k, false))
	print("JOBTEST %s %s" % ["PASS" if ok else "FAIL", r])
	get_tree().quit()


func _next_drive(stage: int) -> void:
	_drv["stage"] = stage
	_drv["t0"] = _frame


## --drive[=first][,KIND][,stop][,yaw=R][,dist=M]: the owner at the wheel of
## a ranger jeep (or a vehicle of KIND: maintenance, medic...), rolling or
## stopped, seen from R radians round from behind at M meters.
func _drive_look() -> void:
	var bits := String(_args["drive"]).split(",")
	var jeep: Node3D = _ranger_jeep()
	var turn := 0.0
	var dist := -1.0
	for b in bits:
		if b.begins_with("yaw="):
			turn = float(b.substr(4))
		elif b.begins_with("dist="):
			dist = float(b.substr(5))
		elif b == "medic" and not Game.medical.medics.is_empty():
			jeep = Game.medical.medics[0]
		elif b not in ["", "first", "stop"]:
			for v in Game.staff.vehicles:
				if v.kind == b:
					jeep = v
	if jeep == null:
		return
	var rig: CameraRig = main.rig
	rig.cycle_mode()
	if bits.has("first"):
		rig.cycle_mode()
	Game.player.take_controls(jeep)
	if not bits.has("stop"):
		jeep.test_input = Vector2(1, 0.2)
	rig.yaw += turn
	if dist > 0.0:
		rig._walk_dist = dist
	print("DRIVE %s at %s" % [jeep.get("kind"), jeep.position])


# --- Passengers (--seattest, --seats, with --demo) ------------------------------------

func _vehicle_of(kind: String) -> Vehicle:
	for v in Game.staff.vehicles:
		if v.kind == kind:
			return v
	return null


## Parties of guests who do nothing but ride: at least `n` people.
func _passengers(n: int) -> Array[Visitor]:
	var leaders: Array[Visitor] = []
	var count := 0
	var tries := 0
	while count < n and tries < 400:
		tries += 1
		var party := ParkSim.spawn_party(Party.roll())
		for m in party.members:
			m.hidden = true
			m.frozen = true
		if count + party.size() > n:
			continue   # would not fit: left out of sight
		leaders.append(party.leader)
		count += party.size()
	return leaders


## --seattest: everyone aboard has a place of their own, parties sit together
## and apart from each other, people stand only when the seats are full, the
## bus refuses more than it holds, and the driver gives up the wheel.
func _seat_test() -> void:
	var fails: Array[String] = []
	var bus := _vehicle_of("bus")
	var jeep := _vehicle_of("tour")
	if bus == null or jeep == null:
		print("SEATTEST FAIL: the demo park has no bus or no safari jeep")
		main.get_tree().quit()
		return
	var plan := Seating.plan("bus")
	var seats: Array[Vector3] = plan["seats"]
	if seats.size() != Vehicle.BUS_SEATS or Seating.capacity("bus") != Vehicle.BUS_ROOM:
		fails.append("the bus plan has %d seats and room for %d" % [seats.size(), Seating.capacity("bus")])
	if (Seating.plan("tour")["seats"] as Array).size() != Vehicle.TOUR_SEATS:
		fails.append("the safari jeep's seats are not TOUR_SEATS")
	# No two places share a spot, and none is the driver's or the crew's.
	for kind: String in ["bus", "tour"]:
		var pl := Seating.plan(kind)
		var spots: Array[Vector3] = []
		spots.append_array(pl["seats"])
		spots.append(pl["driver"])
		spots.append(pl["crew"])
		for i in spots.size():
			for j in i:
				if absf(spots[i].x - spots[j].x) < 0.44 and absf(spots[i].z - spots[j].z) < 0.6:
					fails.append("%s: seats %d and %d overlap" % [kind, i, j])
	# A few parties in an empty bus: together, and not on top of each other.
	var places := {}
	var few := _passengers(7)
	Seating.assign("bus", places, few)
	var where := {}
	for lead in few:
		var group: Array[Visitor] = [lead]
		var mine: Array[int] = []
		for m in Seating.members(group):
			if not places.has(m.get_instance_id()):
				fails.append("a guest got no place")
				continue
			var at: int = places[m.get_instance_id()]
			if where.has(at):
				fails.append("two guests in place %d" % at)
			where[at] = true
			if at >= seats.size():
				fails.append("a guest stands in a bus with free seats")
			else:
				mine.append(at)
		for a in mine:
			for b in mine:
				if absf(seats[a].z - seats[b].z) > 0.9 * maxi(1, (mine.size() - 1) / 2) + 0.1:
					fails.append("a party of %d is split up (rows %.1f and %.1f)" % [mine.size(), seats[a].z, seats[b].z])
	print("SEATS 7 aboard: places ", places.values())
	# Getting off frees the places; a full bus stands, the old and young sit.
	few.pop_front()
	Seating.assign("bus", places, few)
	if places.size() != Seating.members(few).size():
		fails.append("a place was kept for someone who got off")
	places.clear()
	var crowd := _passengers(Vehicle.BUS_ROOM)
	Seating.assign("bus", places, crowd)
	var sitting := 0
	var standing := 0
	var adult_standing := 0
	var needy_standing := 0
	var used := {}
	for m in Seating.members(crowd):
		if not places.has(m.get_instance_id()):
			continue
		var at: int = places[m.get_instance_id()]
		if used.has(at):
			fails.append("two guests in place %d of a full bus" % at)
		used[at] = true
		if at < seats.size():
			sitting += 1
		else:
			standing += 1
			if m.age_group == "Adult":
				adult_standing += 1
			else:
				needy_standing += 1
	var people := Seating.members(crowd).size()
	print("SEATS %d aboard: %d sitting, %d standing (%d of them adults)" % [people, sitting, standing, adult_standing])
	if sitting != mini(people, seats.size()) or sitting + standing != mini(people, Vehicle.BUS_ROOM):
		fails.append("a full bus seats %d and stands %d of %d" % [sitting, standing, people])
	# The bus itself: draws them, counts them, and takes no more than it holds.
	bus.riders = crowd
	bus._show_aboard()
	var tris := Seating.drawn_triangles(bus._people)
	if tris == 0:
		fails.append("the bus draws no passengers")
	else:
		var t0 := Time.get_ticks_usec()
		var shown := Seating.draw(bus._people, "bus", bus._places, crowd)
		print("SEATS a full bus's passengers: %d drawn, %d triangles, %.2f ms to draw again" % [shown, tris, (Time.get_ticks_usec() - t0) / 1000.0])
		if shown != mini(people, Vehicle.BUS_ROOM):
			fails.append("the bus draws %d of %d passengers" % [shown, mini(people, Vehicle.BUS_ROOM)])
	if bus.aboard() != people:
		fails.append("the bus counts %d aboard, not %d" % [bus.aboard(), people])
	var first := crowd[0]
	if bus.place_of(first).distance_to(bus.position) > 5.0:
		fails.append("a passenger's place is not in the bus")
	var stop: Building = null
	for b in Game.buildings:
		if b.type == "bus_stop":
			stop = b
	if stop != null:
		var extra := _passengers(2)
		for v in extra:
			v.frozen = false
			v.hidden = false
			stop.enqueue(v)
		var before := bus.aboard()
		bus._call_at(stop)
		if bus.aboard() > Vehicle.BUS_ROOM:
			fails.append("the bus took %d aboard (it had %d)" % [bus.aboard(), before])
	bus.riders = []
	bus._show_aboard()
	if Seating.drawn_triangles(bus._people) != 0:
		fails.append("an empty bus still shows passengers")
	# Getting off and on is walked: seat, aisle, door, and the other way.
	if stop != null:
		bus._clear_doors()
		seed(11)
		Visitor.rng.seed = 11   # the guests draw from their own generator
		var some := _passengers(7)
		var off_n := 0
		for k in some.size():
			some[k].state = Visitor.S.RIDE
			if k % 2 == 0:
				some[k]._bus = {"to": stop}
				off_n += some[k].party_size()
		bus.riders = some.duplicate()
		bus._aboard_key = -1
		bus._show_aboard()
		var on := _waiting(stop, 4, bus.global_transform * Vector3(-4.0, 0, 1.0))
		var on_n := 0
		for lead in on:
			on_n += lead.party_size()
		bus._call_at(stop)
		bus._show_aboard()
		if bus._doors.size() != off_n + on_n:
			fails.append("%d walk at the door, not %d off and %d on" % [bus._doors.size(), off_n, on_n])
		var walkers: Array[Visitor] = []
		var last := {}
		for w in bus._doors:
			var v: Visitor = w["v"]
			walkers.append(v)
			last[v] = v.draw_pos
			if not v.bus_walk:
				fails.append("a passenger at the door is not drawn walking")
		var t := 0.0
		var jump := 0.0
		var inside := 0
		var took_off := 0.0
		while not bus._doors.is_empty() and t < 60.0:
			bus._tick_doors(0.1)
			bus._show_aboard()
			t += 0.1
			for v in walkers:
				if v.bus_walk:
					var local: Vector3 = bus._body.global_transform.affine_inverse() * v.draw_pos
					if t > 0.25:
						jump = maxf(jump, Vector2(v.draw_pos.x - last[v].x, v.draw_pos.z - last[v].z).length())
					if absf(local.x) < 1.0 and absf(local.z) < 3.7 and local.y > 0.8:
						inside += 1
				last[v] = v.draw_pos
			if took_off == 0.0 and some[0].state != Visitor.S.RIDE:
				took_off = t
		print("SEATS doors: %d off and %d on walked in %.1f s (first party off after %.1f s), longest step %.2f m" % [off_n, on_n, t, took_off, jump])
		if not bus._doors.is_empty():
			fails.append("the doors never finished")
		if jump > Vehicle.DOOR_PACE * 0.1 + 0.08:
			fails.append("a passenger jumped %.2f m in a tenth of a second at the door" % jump)
		if inside < (off_n + on_n) * 8:
			fails.append("the passengers hardly walked inside the bus")
		for k in some.size():
			var lead := some[k]
			if k % 2 == 0 and (lead.hidden or lead.state == Visitor.S.RIDE or bus.riders.has(lead)):
				fails.append("a party that walked off is still aboard")
			if k % 2 == 1 and (not lead.hidden or not bus.riders.has(lead)):
				fails.append("a party staying aboard was put off")
		for lead in on:
			if not bus.riders.has(lead) or lead.state != Visitor.S.RIDE or lead.bus_walk or not bus._places.has(lead.get_instance_id()):
				fails.append("a party that walked on is not in its places")
		if not bus._boarding.is_empty():
			fails.append("someone is still on the way to a seat")
		# Riders get off only at their own stop, unless it is gone from the route
		# or the ride has gone on far too long; the owner may turn everyone out.
		bus.riders = []
		bus._clear_doors()
		var stay := _passengers(3)
		stay.append_array(_passengers(3))
		stay.append_array(_passengers(3))
		var depot: Building = null
		for b in Game.buildings:
			if b.type == "bus_depot":
				depot = b
		for k in stay.size():
			stay[k].state = Visitor.S.RIDE
			stay[k]._bus = {"to": depot, "on": stay[k].time_in_park} if k == 0 else {"to": stop, "on": stay[k].time_in_park - (400.0 if k == 1 else 0.0)}
		# (With one stop this park has no route, so a rider for the stop itself
		# is stranded too; --bustest covers riders who reach their own stop.)
		var free := Visitor.new()
		if not stay[0].bus_stranded() or not stay[1].bus_stranded() or free.bus_stranded():
			fails.append("who is stranded aboard is wrong")
		free.free()
		bus.riders = stay.duplicate()
		bus._show_aboard()
		var hint: Dictionary = OwnerJobs._bus(bus)
		print("SEATS owner's prompt: ", hint.get("prompt", ""))
		if not String(hint.get("prompt", "")).contains("aboard"):
			fails.append("the owner is not told where his passengers are going")
		var here: Vector2i = Game.staff.stop_walk_cell(stop)
		bus.let_off_here(here)
		var n := 0
		while not bus._doors.is_empty() and n < 600:
			bus._tick_doors(0.1)
			n += 1
		for lead in stay:
			if lead.hidden or lead.state == Visitor.S.RIDE or bus.riders.has(lead):
				fails.append("a passenger stayed aboard when everyone was let off")
				break
		# The owner pulls up at a stop: the doors swing open by themselves, the
		# passenger for it walks off, and they shut again.
		var was_route: Array[Building] = Game.staff.bus_route
		var one: Array[Building] = [stop]
		Game.staff.bus_route = one
		var rc: Vector3 = Game.map.cell_center(Game.staff.stop_road_cell(stop))
		bus.position = Vector3(rc.x, Game.map.road_y(rc.x, rc.z), rc.z)
		bus.drive.halt()
		bus._clear_doors()
		bus.phase = "drive"
		var fare := _passengers(2)
		for lead in fare:
			lead.state = Visitor.S.RIDE
			lead._bus = {"to": stop, "on": lead.time_in_park}
		if fare[0].bus_stranded():
			fails.append("a rider bound for a stop on the route counts as stranded")
		bus.riders = fare.duplicate()
		bus._show_aboard()
		if bus.stop_here() != stop or bus.exchange_at(stop).x == 0:
			fails.append("the bus does not know it is at its stop")
		for k in 4:
			bus._owner_stop(0.2)
		if bus._doors.is_empty() or bus.phase != "dwell":
			fails.append("the doors did not open by themselves at the stop")
		var widest := 0.0
		var ticks := 0
		while (not bus._doors.is_empty() or bus.door_open > 0.0 or bus.phase == "dwell") and ticks < 600:
			bus._owner_stop(0.1)
			bus._tick_doors(0.1)
			bus._show_door(0.1)
			widest = maxf(widest, bus.door_open)
			ticks += 1
		print("SEATS owner's stop: doors opened to %.2f and shut after %.1f s, %d aboard" % [widest, ticks * 0.1, bus.aboard()])
		if widest < 0.99 or bus.door_open > 0.0 or ticks >= 600:
			fails.append("the doors did not swing open and shut")
		if bus.aboard() != 0:
			fails.append("the passenger for the stop stayed aboard")
		for k in 10:
			bus._owner_stop(0.2)
		if not bus._doors.is_empty() or bus.phase == "dwell":
			fails.append("the doors opened again with nobody for the stop")
		Game.staff.bus_route = was_route
		# Driven off by the owner mid-way: nobody is left hanging in the air.
		var more := _waiting(stop, 3, bus.global_transform * Vector3(-4.0, 0, 1.0))
		bus._call_at(stop)
		bus._tick_doors(0.1)
		bus._clear_doors()
		for lead in more:
			if lead.bus_walk or not bus.riders.has(lead):
				fails.append("clearing the doors left a passenger outside")
		bus.riders = []
		bus._show_aboard()
	# The owner at the wheel: in the driver's seat, the driver in the crew seat.
	var owner: Player = Game.player
	main.rig.cycle_mode()
	for v: Vehicle in [bus, jeep, _vehicle_of("ranger")]:
		if v == null:
			continue
		var seat: Vector3 = v._body.global_transform * Seating.eye(v.kind, Seating.plan(v.kind)["driver"])
		if v.is_processing():
			fails.append("%s: processing before takeover" % v.kind)
		owner.take_controls(v)
		if not v.is_processing():
			fails.append("%s: no frame callback at the wheel" % v.kind)
		v._show_aboard()
		if v.pilot != owner or v._driver.visible or v._crew == null or not v._crew.visible:
			fails.append("%s: the driver did not move over for the owner" % v.kind)
		if v.driver_eye().distance_to(seat) > 0.05:
			fails.append("%s: the owner is not in the driver's seat" % v.kind)
		owner.leave_controls()
		if v.is_processing():
			fails.append("%s: still processing after handback" % v.kind)
		v._show_aboard()
		if not v._driver.visible or v._crew.visible:
			fails.append("%s: the driver did not take the wheel back" % v.kind)
	for m in Game.medical.medics:
		owner.take_controls(m)
		if m._driver.visible or not m._crew.visible:
			fails.append("buggy: the paramedic did not move over")
		owner.leave_controls()
		if not m._driver.visible:
			fails.append("buggy: the paramedic did not take the wheel back")
		break
	for f in fails:
		print("SEATTEST FAIL: ", f)
	if fails.is_empty():
		print("SEATTEST PASS")
	main.get_tree().quit()


## --seats[=tour][,N][,drive][,first]: a bus (or safari jeep) standing with N
## people aboard (default: full, some standing), to look at; `drive` puts the
## owner at the wheel. Prints where it is.
func _seat_look() -> void:
	var opts: PackedStringArray = String(_args["seats"]).split(",")
	var kind := "tour" if opts.has("tour") else "bus"
	var v := _vehicle_of(kind)
	if v == null:
		print("SEATS no ", kind, " in this park")
		return
	var n := Vehicle.BUS_ROOM if kind == "bus" else Vehicle.TOUR_SEATS
	for o in opts:
		if o.is_valid_int() and String(_args["seats"]) != "1":
			n = int(o)
	# Out in the open, on the path inside the gate.
	var c: Vector2i = main.LANDING + Vector2i(0, 13)
	var at: Vector3 = Game.map.cell_center(c)
	v.position = Vector3(at.x, Game.map.ground_y(at.x, at.z), at.z)
	v.drive.halt()
	seed(7)
	Visitor.rng.seed = 7   # the guests draw from their own generator
	v.riders = _passengers(n) if n > 0 else ([] as Array[Visitor])
	v._show_aboard()
	if opts.has("doors"):
		_door_look(v, n)
		return
	if opts.has("drive"):
		main.rig.cycle_mode()
		if opts.has("first"):
			main.rig.cycle_mode()
		Game.player.take_controls(v)
		v.test_input = Vector2.ZERO
	else:
		v.process_mode = Node.PROCESS_MODE_DISABLED
	print("SEATS %s at %s cell %s heading %.2f, %d aboard" % [kind, v.position, Game.map.world_to_cell(v.position), v.rotation.y, v.aboard()])


var _door_bus: Vehicle = null


## Parties of about `n` people waiting at `stop` for the bus.
func _waiting(stop: Building, n: int, at: Vector3) -> Array[Visitor]:
	var leads := _passengers(n)
	for lead in leads:
		lead._bus = {"from": stop}
		lead.state = Visitor.S.WAIT_BUS
		lead._wait = 600.0
		stop.enqueue(lead)
		for m in lead.party.members:
			m.hidden = false
			m.position = at + Vector3(randf_range(-0.8, 0.8), 0, randf_range(-0.8, 0.8))
			m.position.y = Game.map.ground_y(m.position.x, m.position.z)
			m.rotation.y = randf() * TAU
			m.draw_pos = m.position
			m.draw_yaw = m.rotation.y
			m._drawn = true
	return leads


## --seats=doors[,N]: the bus at its stop with N aboard, about half of them
## getting off and as many waiting to get on.
func _door_look(bus: Vehicle, n: int) -> void:
	var stop: Building = null
	for b in Game.buildings:
		if b.type == "bus_stop":
			stop = b
	# On the easternmost road that runs north-south, where its door is to the open side.
	var map: ParkMap = Game.map
	var road: Vector2i = main.LANDING + Vector2i(0, 13)
	var runs: Array[Vector2i] = []
	for x in range(4, map.n - 4):
		for z in range(4, map.n - 4):
			var c := Vector2i(x, z)
			if map.is_road_core(c) and map.is_road(c + Vector2i(0, 3)) and map.is_road(c - Vector2i(0, 3)) and not map.is_road(c + Vector2i(2, 0)) and not map.is_road(c - Vector2i(2, 0)):
				if runs.is_empty() or x > runs[0].x:
					runs.clear()
				if runs.is_empty() or x == runs[0].x:
					runs.append(c)
	if not runs.is_empty():
		road = runs[runs.size() / 2]
	var at: Vector3 = Game.map.cell_center(road)
	bus.position = Vector3(at.x, Game.map.road_y(at.x, at.z), at.z)
	bus.drive.halt()
	bus._route.clear()
	bus.riders = _passengers(n) if n > 0 else ([] as Array[Visitor])
	for k in bus.riders.size():
		if k % 2 == 0:
			bus.riders[k]._bus = {"to": stop}
	bus._show_aboard()
	_waiting(stop, maxi(2, n / 2), bus.global_transform * Vector3(-4.6, 0, 0.5))
	bus._stop = stop
	bus.hold_door = String(_args["seats"]).split(",").has("open")
	bus.process_mode = Node.PROCESS_MODE_DISABLED
	bus._call_at(stop)
	_door_bus = bus
	print("SEATS bus at its stop, cell %s (stop at %s, path cell %s), heading %.2f: %d walking" % [road, stop.origin, Game.staff.stop_walk_cell(stop), bus.rotation.y, bus._doors.size()])


## --fly[=first|pad|gun|gun3]: a Helipad, and the owner in its helicopter 35 m over the park.
func _fly_look() -> void:
	if _frame == 20:
		Game.research.unlock_all()
		BuildTool.spawn_building("helipad", main._dry_spot(0, 5, 0, 5, 1.0))
	if _frame != 40 or Game.medical.helis.is_empty():
		return
	var h: Helicopter = Game.medical.helis[0]
	var rig: CameraRig = main.rig
	rig.cycle_mode()
	var gun := String(_args["fly"]).begins_with("gun")
	if String(_args["fly"]) in ["first", "gun"]:
		rig.cycle_mode()
	Game.player.take_controls(h)
	if String(_args["fly"]) == "pad":
		return
	var at: Vector3 = Game.map.cell_center(main.LANDING + Vector2i(-6, 4))
	h.position = Vector3(at.x, h._ground(at.x, at.z) + 35.0, at.z)
	h._heading = 0.25
	h.rotation.y = 0.25
	h.rotor = 1.0
	h.test_input = Vector3(0.5, 0, 0)
	rig.face_direction(Vector3(sin(0.25), 0, cos(0.25)), 0.3 if rig.mode == "third" else -0.3)
	if gun:
		# --fly=gun (his own view) or gun3 (from behind): low over a herd, firing.
		h.position.y = h._ground(at.x, at.z) + 16.0
		h.test_input = Vector3.ZERO
		h.toggle_gun()
		h.test_fire = true
		var ahead := at + Vector3(sin(0.25), 0, cos(0.25)) * 34.0
		var c := Game.map.nearest_walkable(Game.map.world_to_cell(ahead), 12)
		for i in 9:
			var a := Game.livestock._make(Livestock.KINDS[i % 2], c, null)
			a.position += Vector3((i % 3 - 1) * 2.4, 0, (i / 3 - 1) * 2.4)
		rig.face_direction(Vector3(sin(0.25), 0, cos(0.25)), 0.45 if rig.mode == "third" else -0.42)
		if String(_args["fly"]) == "gunf":
			# From in front and below, to look at the gun itself.
			rig._walk_dist = 2.6
			h.test_aim = h.position + Vector3(sin(0.25), -0.3, cos(0.25)) * 40.0
			rig.face_direction(-Vector3(sin(0.9), 0, cos(0.9)), -0.12)
	print("FLY helicopter at ", h.position)


func _next_fly(stage: int) -> void:
	_fly["stage"] = stage
	_fly["t0"] = _frame


# --- Hotkeys and walk mode (--hotkeytest, with --demo) -------------------------------

func _key(target: Node, code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	target.call("_unhandled_input", ev)


func _hotkey_test() -> void:
	if _frame != 20:
		return
	Game.research.unlock_all()
	var bt: BuildTool = main.build_tool
	var rig: CameraRig = main.rig
	var pl := Game.player
	var got := {}
	for pair: Array in [[KEY_P, "path:"], [KEY_R, "road:"], [KEY_H, "fence:high"], [KEY_K, "track:"], [KEY_O, "pond:"], [KEY_DELETE, "bulldoze:"], [KEY_I, "select:"]]:
		_key(bt, pair[0])
		got[OS.get_keycode_string(pair[0])] = "%s:%s" % [bt.tool, bt.arg] == pair[1]
	var keys_ok := not got.values().has(false)
	# R rotates while placing a building or the entrance.
	bt.set_tool("building", "food_stand")
	var r0 := bt.rot
	_key(bt, KEY_R)
	var rotates := bt.tool == "building" and bt.rot == (r0 + 1) % 4
	bt.set_tool("entrance")
	_key(bt, KEY_R)
	var rotates_gate := bt.tool == "entrance" and bt.rot == (r0 + 2) % 4
	var label := BuildTool.with_hotkey("Path", "path", "") == "Path (P)" and BuildTool.with_hotkey("Road", "road", "") == "Road (R)"
	# Walk mode: he runs until Ctrl sets him walking, and Ctrl again runs. Build keys do nothing.
	rig.cycle_mode()
	var was := pl.running()
	_key(rig, KEY_CTRL)
	var walks := was and not pl.running()
	_key(rig, KEY_CTRL)
	var runs := pl.running()
	_key(bt, KEY_P)
	var ignored := bt.tool == "select"
	# Talking: a guest is cheered for good, once; a jeep's driver is spurred on.
	var g := _spawn_guest_at(Game.map.world_to_cell(pl.position))
	g.position = pl.position + Vector3(sin(pl.heading), 0, cos(pl.heading)) * 1.0
	g._update_happiness()
	var h0 := g.happiness
	pl.interact()
	g._update_happiness()
	var cheered := g.met_owner and g.thoughts.has("met_owner") and g.happiness > h0
	var again := g.meet_owner()
	g.position = Vector3(-500, 0, -500)
	var jeep: Vehicle = null
	for v in Game.staff.vehicles:
		if v.kind == "ranger":
			jeep = v
	pl.position = jeep.position + Vector3(0, 0, -1.5)
	pl.heading = 0.0
	pl.interact()
	var talked: Object = Game.selected
	var spurred := (talked is Vehicle or talked is Cleaner) and Player.work_boost(talked) > 1.0 and Player.boost_left(talked) > 0.0
	rig.cycle_mode()
	rig.cycle_mode()
	var ok := keys_ok and rotates and rotates_gate and label and runs and walks and ignored and cheered and not again and spurred
	print("HOTKEYTEST %s (keys %s; R rotates a building %s, the entrance %s; labels %s; walk mode: runs, Ctrl walks %s and runs again %s, build keys ignored %s; talk: guest cheered %s (%.2f -> %.2f), only once %s; jeep spurred on %s; help: %s)" % [
		"PASS" if ok else "FAIL", got, rotates, rotates_gate, label, walks, runs, ignored, cheered, h0, g.happiness, not again, spurred, BuildTool.hotkey_help()])
	get_tree().quit()


# --- Parties (--partytest, with --demo) ----------------------------------------------
# Rolls thousands of parties and checks who is in them (Party.problem): couples
# and parents are one man and one woman with one surname, children take it, and
# friends (so any two men or two women together) each have their own. Then
# brings some in at the gate and checks the guests themselves match.

func _party_test() -> void:
	seed(1980)
	Visitor.rng.seed = 1980   # the guests draw from their own generator
	var rolls := 60000
	var background := PackedInt32Array()
	background.resize(NpcProfile.POPULATION.size())
	var ages := {"Child": 0, "Adult": 0, "Senior": 0}
	var men := {"Child": 0, "Adult": 0, "Senior": 0}
	var bad: Array[String] = []
	var kinds := {}
	var same_sex_pairs := 0
	var couples := 0
	var people_n := 0
	for i in rolls:
		var info := Party.roll()
		var people := Party.cast(info)
		var kind := String(info["kind"])
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		people_n += people.size()
		for person in people:
			background[person.background.census_bin()] += 1
			ages[person.age] += 1
			if person.sex == "m":
				men[person.age] += 1
		var why := Party.problem(kind, people)
		if why != "" and bad.size() < 5:
			bad.append("%s: %s %s" % [kind, why, people])
		if kind == "couple" or kind == "seniors":
			couples += 1
		if people.size() == 2 and people[0]["age"] != "Child" and people[1]["age"] != "Child" and people[0]["sex"] == people[1]["sex"]:
			same_sex_pairs += 1
	# Household members are correlated draws. Check the person-weighted mix across parties.
	for i in background.size():
		var expected := float(NpcProfile.POPULATION[i]) / NpcProfile.TOTAL
		var observed := float(background[i]) / people_n
		var tolerance := 6.0 * sqrt(expected * (1.0 - expected) * 4.0 / people_n)
		if absf(expected - observed) > tolerance or background[i] == 0:
			bad.append("background %d: %.4f, expected %.4f" % [i, observed, expected])
	for age: String in ages:
		if absf(float(men[age]) / ages[age] - float(NpcProfile.MALE_SHARE[age])) > 0.015:
			bad.append("male share for %s: %.4f" % [age, float(men[age]) / ages[age]])
	if absf(float(ages.Child) / people_n - NpcProfile.CHILD_SHARE) > 0.007 \
			or absf(float(ages.Senior) / people_n - NpcProfile.SENIOR_SHARE) > 0.007:
		bad.append("age shares: %s" % ages)
	print("POPULATION %d arrivals, backgrounds %s, ages %s, men by age %s" % [people_n, background, ages, men])
	# Real guests: what was cast is what walks in.
	var spawned := 0
	var money := Game.money
	var total := Game.visitors_total
	var today := Game.finance_today.duplicate()
	for i in 400:
		var info := Party.roll()
		var party := ParkSim.spawn_party(info)
		var people: Array[Dictionary] = []
		for v in party.members:
			var first := v.display_name.get_slice(" ", 0)
			var names := NpcProfile.MEN + NpcProfile.SPANISH_MEN if v.male else NpcProfile.WOMEN + NpcProfile.SPANISH_WOMEN
			if first != v.first_name or not names.has(first):
				bad.append("%s: first name and sex disagree" % v.display_name)
			if v.male != (String(Person.TYPES[v.variant]["build"]) == "m") or String(Person.TYPES[v.variant]["age"]) != v.age_group:
				bad.append("%s: wrong model for a %s %s" % [v.display_name, "male" if v.male else "female", v.age_group])
			people.append({"age": v.age_group, "sex": "m" if v.male else "f", "surname": v.display_name.substr(first.length() + 1)})
		var why := Party.problem(party.kind, people)
		if why != "" and bad.size() < 8:
			bad.append("spawned %s (%s): %s" % [party.kind, party.label(), why])
		if (info["sexes"] as Array).size() != people.size():
			bad.append("spawned %s: %d sexes for %d people" % [party.kind, (info["sexes"] as Array).size(), people.size()])
		else:
			for k in people.size():
				if people[k]["sex"] != info["sexes"][k]:
					bad.append("spawned %s: member %d is not the sex that was rolled" % [party.kind, k])
		spawned += people.size()
		for v in party.members.duplicate():
			Game.visitors.erase(v)
			v.dead = true
			v.queue_free()
	Game.money = money
	Game.visitors_total = total
	Game.finance_today = today
	var shares: Array[String] = []
	for k: String in kinds:
		shares.append("%s %.0f%%" % [k, int(kinds[k]) * 100.0 / rolls])
	var ok := bad.is_empty() and couples > 0 and same_sex_pairs > 0 and int(kinds.get("friends", 0)) > 0
	print("PARTYTEST %s (%d parties rolled, %.2f people each: %s; %d couples all one man and one woman; %d same-sex pairs, all friends with different surnames; %d guests brought in and checked; problems: %s)" % [
		"PASS" if ok else "FAIL", rolls, float(people_n) / rolls, ", ".join(shares), couples, same_sex_pairs, spawned, bad])
	get_tree().quit()


# --- Old saves (--migratetest, with --load=SLOT of a version 2 save) -------------------
# A save from the 240-second day loads into the 480-second one: same day
# number, money and prices; the grass exactly as long as it was (its clock is
# kept in days, which are now twice as long); and saving it again writes
# version 3 with the new day length.

func _migrate_test() -> void:
	var slot := String(_args.get("load", ""))
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(SaveSystem.path(slot)))
	if not raw is Dictionary:
		print("MIGRATETEST FAIL (no save in slot '%s')" % slot)
		get_tree().quit()
		return
	var old: Dictionary = raw
	var og: Dictionary = old.get("game", {})
	var old_len := float(og.get("day_length", Game.OLD_DAY_LENGTH))
	var old_now := float(og.get("day", 1)) + float(og.get("day_time", 0.0))
	# Mean grass length as the old game would have shown it (it took 4 days to grow then).
	var old_grass := -1.0
	var cut: Variant = (old.get("staff", {}) as Dictionary).get("grounds", {}).get("cut", "")
	if cut is String and cut != "":
		var a := Marshalls.base64_to_raw(String(cut)).to_float32_array()
		var sum := 0.0
		for x in a:
			sum += clampf((old_now - x) / (Grounds.GROW_DAYS * Game.DAY_LENGTH / old_len), 0.0, 1.0)
		old_grass = sum / maxf(1.0, a.size())
	var grounds := Game.staff.grounds
	var sum_now := 0.0
	for b in grounds.cut_at.size():
		sum_now += grounds.length(b)
	var grass := sum_now / maxf(1.0, grounds.cut_at.size())
	# The first frames of play move the clock a little: allow for that.
	var same_grass := old_grass < 0.0 or absf(grass - old_grass) < 0.01
	var kept := Game.day == int(og.get("day", 1)) and Game.entrance_fee == int(og.get("entrance_fee", 0)) * 3 and absi(Game.money - int(og.get("money", 0))) < 20000
	var prices_kept := true
	for k: String in og.get("prices", {}):
		# Prices double on the way to version 4 (SaveSystem._migrate_v3).
		prices_kept = prices_kept and Game.price_of(k) == int(og["prices"][k]) * 2
	SaveSystem.save("migrated")
	var again := SaveSystem.read("migrated")
	var raw2: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SaveSystem.path("migrated")))
	var new_len := float((raw2.get("game", {}) as Dictionary).get("day_length", 0.0))
	var ok := int(old.get("version", 0)) == 2 and is_equal_approx(old_len, Game.OLD_DAY_LENGTH) and is_equal_approx(Game.loaded_day_length, old_len) \
		and kept and prices_kept and same_grass and int(raw2.get("version", 0)) == SaveSystem.VERSION and is_equal_approx(new_len, Game.DAY_LENGTH) and not again.is_empty()
	print("MIGRATETEST %s (save version %d, day %.0f s -> loaded into a %.0f s day: day %d kept %s, ticket $%d, prices kept %s, %d buildings, %d dinosaurs; mean grass length %.3f then, %.3f now; saved again as version %d with day_length %.0f, reads back %s)" % [
		"PASS" if ok else "FAIL", int(old.get("version", 0)), old_len, Game.DAY_LENGTH, Game.day, kept, Game.entrance_fee, prices_kept, Game.buildings.size(), Game.dinosaurs.size(),
		old_grass, grass, int(raw2.get("version", 0)), new_len, not again.is_empty()])
	get_tree().quit()


# --- Entrances -------------------------------------------------------------------

## A spot for a second Welcome Center (its origin, turned 0) on the south side
## of a path cell the guests can reach, as far from the main gate as can be
## found (NO_CELL if none). Leaves the build tool set for the second entrance.
static func second_entrance_spot(bt: BuildTool) -> Vector2i:
	var map := Game.map
	bt.set_tool("entrance", "2")
	bt.rot = 0
	var best := ParkMap.NO_CELL
	var best_d := 0.0
	for i: int in map._visitor_reachable():
		var p := Vector2i(i % map.n, i / map.n)
		var g := p + Vector2i(0, -1)
		var dist := Vector2(g - map.entrance_cell).length()
		if dist < Game.ENTRANCE_GAP + 4 or dist <= best_d or map.path[map.idx_v(g)] == 1:
			continue
		var o := BuildTool.entrance_origin(g, 0)
		if bt._entrance_problem(o) == "":
			best = o
			best_d = dist
	return best


## --entrance2 (with --load=SLOT or --demo): buys a second entrance where
## second_entrance_spot finds room (money is added to cover it, as a grant).
func _second_entrance() -> void:
	var bt: BuildTool = main.build_tool
	var origin := second_entrance_spot(bt)
	if origin == ParkMap.NO_CELL:
		print("ENTRANCE2 no room found")
		return
	Game.earn(Game.SECOND_ENTRANCE_COST, "Grants")
	var size := Building.footprint("entrance", 0)
	bt._hover_cell = origin + Vector2i((size.x - 1) / 2, (size.y - 1) / 2)
	bt._place_entrance()
	print("ENTRANCE2 gate %s (main %s), open gates %d" % [Game.map.entrance2_cell, Game.map.entrance_cell, Game.map.open_gates().size()])

## --entrancetest (with --demo): the main entrance is a Welcome Center with
## its gate at the landing place and nothing built over it; a second entrance
## is refused too close to the first, then bought ($SECOND_ENTRANCE_COST)
## where a path passes; it opens once joined to the paths and doubles the
## guests drawn; parties come in by both gates and leave by the nearer; the
## gates are saved; an old 3 x 2 gatehouse grows backward into a Welcome
## Center with its gate unchanged.
func _entrance_test() -> void:
	var map := Game.map
	var bt: BuildTool = main.build_tool
	var problems: Array[String] = []
	var main_b := BuildTool.entrance_building(0)
	if main_b == null or main_b.type != "entrance" or main_b.gate_cell() != main.LANDING:
		problems.append("main entrance is not a Welcome Center at the landing (%s)" % [main_b.type if main_b != null else "none"])
	for e: Building in Game.buildings:
		if e.data.get("kind", "") != "entrance":
			continue
		for b: Building in Game.buildings:
			if b != e and Rect2i(b.origin, b.size).intersects(Rect2i(e.origin, e.size)):
				problems.append("%s overlaps the entrance" % b.type)
	var initial_costs := Game.manager.dave._daily_costs()
	var cap1 := int(ParkSim.report()["cap"])
	var gates1 := map.open_gates().size()
	# Too close: right beside the main gate.
	bt.set_tool("entrance", "2")
	bt.rot = 0
	var refused := 0
	var allowed_near := 0
	for dz in range(4, 26):
		for dx in range(-20, 21, 2):
			var g := map.entrance_cell + Vector2i(dx, dz)
			if Vector2(g - map.entrance_cell).length() >= Game.ENTRANCE_GAP:
				continue
			var pr := bt._entrance_problem(BuildTool.entrance_origin(g, 0))
			if pr.begins_with("Too close"):
				refused += 1
			elif pr == "":
				allowed_near += 1
	if refused == 0 or allowed_near > 0:
		problems.append("near the first gate: %d refused as too close, %d allowed" % [refused, allowed_near])
	var origin := second_entrance_spot(bt)
	if origin == ParkMap.NO_CELL:
		problems.append("no spot for a second entrance in the demo")
	else:
		Game.money = maxi(Game.money, Game.SECOND_ENTRANCE_COST + 50000)
		var m0 := Game.money
		var size := Building.footprint("entrance", 0)
		bt._hover_cell = origin + Vector2i((size.x - 1) / 2, (size.y - 1) / 2)
		bt._place_entrance()
		var second := BuildTool.entrance_building(1)
		if second == null or m0 - Game.money != Game.SECOND_ENTRANCE_COST:
			problems.append("second entrance not bought (cost %d)" % (m0 - Game.money))
		else:
			var costs := Game.manager.dave._daily_costs()
			if main_b.daily_upkeep() != 0 or second.daily_upkeep() != Game.SECOND_ENTRANCE_UPKEEP:
				problems.append("wrong upkeep for the main or second entrance")
			if costs.x - initial_costs.x != Game.SECOND_ENTRANCE_UPKEEP:
				problems.append("the manager misquoted the second entrance's upkeep")
			var open := map.open_gates()
			var cap2 := int(ParkSim.report()["cap"])
			if open.size() != 2 or gates1 != 1:
				problems.append("open gates %d then %d" % [gates1, open.size()])
			if absi(cap2 - cap1 * 2) > 2:
				problems.append("cap %d with one gate, %d with two" % [cap1, cap2])
			# The soft top end: small parks untouched, big ones eased, never level.
			var e := [ParkSim.eased(120.0), ParkSim.eased(200.0), ParkSim.eased(600.0), ParkSim.eased(1200.0), ParkSim.eased(2400.0)]
			if e[0] != 120.0 or e[1] != 200.0 or e[2] < 420.0 or e[2] > 460.0 or e[3] < 580.0 or e[3] > 620.0 or e[4] <= e[3] or e[4] > 800.0:
				problems.append("soft top end gives %s" % [e])
			# Parties by both gates.
			var by_gate := {}
			var spawned: Array[Visitor] = []
			for k in 40:
				var party := ParkSim.spawn_party(Party.roll())
				for v in party.members:
					by_gate[v.came_in] = int(by_gate.get(v.came_in, 0)) + 1
					spawned.append(v)
			if int(by_gate.get(map.entrance_cell, 0)) == 0 or int(by_gate.get(map.entrance2_cell, 0)) == 0:
				problems.append("guests came in by %s" % by_gate)
			# One by the second gate leaves by it.
			var leaver: Visitor = null
			for v in spawned:
				if v.came_in == map.entrance2_cell and not v.is_follower():
					leaver = v
					break
			if leaver != null:
				leaver._leave()
				var goal := Vector2i(-1, -1)
				if not leaver._bus.is_empty():
					goal = leaver._bus["goal"]
				elif not leaver._route.is_empty():
					goal = map.world_to_cell(leaver._route[-1])
				if goal != map.entrance2_cell:
					problems.append("a guest by the second gate leaves by %s, not %s" % [goal, map.entrance2_cell])
			# Saved.
			if SaveSystem.save("entrancetest"):
				var d := SaveSystem.read("entrancetest")
				var e2: Array = d.get("map", {}).get("entrance2", [-1, -1])
				if Vector2i(int(e2[0]), int(e2[1])) != map.entrance2_cell:
					problems.append("second gate not saved")
			else:
				problems.append("save failed")
	# An old gatehouse grows backward: put a 3 x 2 one where the main one is.
	var gate := map.entrance_cell
	var old := BuildTool.entrance_building(0)
	map.remove_building(old)
	Game.buildings.erase(old)
	old.queue_free()
	var small := BuildTool.spawn_building("entrance_small", gate + Vector2i(-1, -2), 0)
	var small_ok := small.gate_cell() == gate and BuildTool.entrance_building(0) == small and small.daily_upkeep() == 0
	var grown := int(BuildTool.grow_buildings().get("entrance", 0))
	var big := BuildTool.entrance_building(0)
	if not small_ok or grown != 1 or big == null or big.type != "entrance" or big.gate_cell() != gate:
		problems.append("old gatehouse did not grow (%s, grown %d)" % [small_ok, grown])
	elif big.origin.y + big.size.y != small.origin.y + small.size.y:
		problems.append("the grown entrance's front moved")
	if BuildTool.entrance_building(1) != null:
		var expected := initial_costs.x + initial_costs.y + Game.SECOND_ENTRANCE_UPKEEP
		var prior_upkeep := int(Game.finance_today.get("Upkeep", 0))
		Game._end_of_day()
		if prior_upkeep - int(Game.finance_yesterday.get("Upkeep", 0)) != expected:
			problems.append("daily upkeep did not include exactly one second entrance")
	print("ENTRANCETEST %s (cap %d with one gate; %s)" % ["PASS" if problems.is_empty() else "FAIL", cap1, "; ".join(problems) if not problems.is_empty() else "second entrance, both gates, leaving, saving, growing all fine"])
	main.get_tree().quit()


## Follow a party from the park path through a meal, a hotel stay and a museum
## visit. Inspecting a room must neither populate it nor charge anybody.
func _venue_test() -> void:
	var bad: PackedStringArray = []
	var venues := {}
	for b in Game.buildings:
		venues[b.type] = b
	for kind in ["restaurant", "resort", "fossil_museum"]:
		if not venues.has(kind):
			bad.append("missing demo building " + kind)
	if bad.is_empty():
		var party := ParkSim.spawn_party({"kind": "friends", "ages": ["Adult", "Adult", "Adult"]})
		var lead := party.leader
		var cafe: Building = venues.restaurant
		var hotel: Building = venues.resort
		var museum: Building = venues.fossil_museum
		for v in party.members:
			v.hunger = 0.9
		lead.cash = cafe.price * 2
		var room := Interior.open(cafe)
		add_child(room)
		var patrons := room._guests
		var receipts := cafe.revenue
		var sold := cafe.customers
		patrons._process(0)
		if not patrons._bodies.is_empty():
			bad.append("empty restaurant already has guests")
		if not _visit(lead, cafe):
			bad.append("could not arrive at restaurant on foot")
		var quoted := cafe.price
		cafe.price += 7
		lead._wait = lead.service_duration * 0.5
		for f in party.followers():
			f._follow(0.1)
		patrons._process(0)
		if patrons._bodies.size() != 2 or patrons.figure(lead).is_empty() or patrons.figure(party.members[1]).is_empty():
			bad.append("restaurant displayed %d of %d party members who ordered" % [patrons._bodies.size(), lead._service_party.size()])
		elif patrons.figure(lead).pose != "sit" or patrons.figure(lead).slot == patrons.figure(party.members[1]).slot:
			bad.append("diners did not take separate seats")
		elif patrons.figure(lead).stage != "in":
			bad.append("a diner did not walk in")
		else:
			# They walk to their chairs, sit, and keep the same chairs through the meal.
			var chair: int = patrons.figure(lead).slot
			for i in 400:
				patrons._process(0.1)
			if patrons.figure(lead).get("stage") != "stay" or patrons.figure(lead).posed == null or patrons.figure(lead).slot != chair:
				bad.append("a diner did not stay seated in his chair")
		if not lead.hidden or not party.members[1].hidden or party.members[2].hidden:
			bad.append("outdoor visibility did not match the bill")
		lead._finish_wait()
		# The meal is paid; the figures finish at their own pace and walk out.
		var left := false
		for i in 3000:
			patrons._process(0.1)
			if patrons._bodies.is_empty():
				left = true
				break
		if not left or lead.cash != 0 or cafe.revenue - receipts != quoted * 2 or cafe.customers - sold != 2:
			bad.append("checkout or departure incorrect")
		if party.members[1].hunger > 0 or party.members[2].hunger < 0.8:
			bad.append("the wrong guests ate")
		cafe.price = quoted
		room.free()

		room = Interior.open(hotel)
		add_child(room)
		lead.room = hotel
		lead.staying = true
		hotel.occupants.append(lead)
		room._guests._process(0)
		if not room._guests.figure(lead).is_empty():
			bad.append("reservation alone created a hotel guest")
		receipts = hotel.revenue
		if not _visit(lead, hotel):
			bad.append("could not reach hotel room")
		lead._wait = lead.service_duration * 0.5
		room._guests._process(0)
		if room._guests.figure(lead).get("pose") != "private" or room.places.any(func(p: Dictionary) -> bool: return p.pose == "sleep"):
			bad.append("booked guest did not head for the lift (no beds in the lobby)")
		lead._finish_wait()
		if hotel.revenue != receipts:
			bad.append("room was billed twice")
		lead.cash = int(hotel.data.meal_price)
		lead.position = Game.map.cell_center(Game.map.access_cells(hotel, "visitor")[0])
		lead.state = Visitor.S.WALK
		if not lead._go_to_service(["meal"]) or lead._goal_building != hotel:
			bad.append("hotel restaurant cannot be selected for a meal")
		else:
			lead._arrive()
			lead._wait = lead.service_duration * 0.5
			room._guests._process(0)
			if room._guests.figure(lead).get("pose") != "sit" or room._guests.figure(lead).get("use") != "meal":
				bad.append("hotel diner did not reach a dining chair")
			lead._finish_wait()
			if lead.cash != 0 or hotel.revenue - receipts != int(hotel.data.meal_price):
				bad.append("incorrect charge for hotel meal")
		room.free()

		room = Interior.open(museum)
		add_child(room)
		lead.cash = museum.price
		if not _visit(lead, museum):
			bad.append("could not enter museum")
		room._guests._process(0)
		if room._guests.figure(lead).get("use") != "museum":
			bad.append("museum ticket did not create a visitor")
		room.free()
		room = Interior.open(museum)
		add_child(room)
		room._guests._process(0)
		if room._guests.figure(lead).get("stage") != "stay" or lead.cash != museum.price:
			bad.append("reopening the museum changed the visit")
		lead._finish_wait()
		room.free()

		for type in ["restaurant", "food_stand"]:
			var meshes := {}
			for theme: String in VenueDesign.THEMES:
				var sample := Building.new()
				sample.setup(type, cafe.origin, 1, theme)
				var saved := sample.to_dict()
				var restored := Building.new()
				restored.setup(type, cafe.origin, int(saved.rot), String(saved.food_theme))
				if meshes.has(sample.shared_model()) or restored.shared_model() != sample.shared_model() or restored.food_theme != theme:
					bad.append("%s lost its %s design" % [type, theme])
				meshes[sample.shared_model()] = true
				restored.free()
				sample.free()
		if not _place_themed_restaurant():
			bad.append("theme selected in the build menu did not reach the preview, restaurant and park save")
		if VenueDesign.resolve("") != VenueDesign.DEFAULT or VenueDesign.resolve("unknown") != VenueDesign.DEFAULT:
			bad.append("legacy food theme has no fallback")
	for problem in bad:
		print("VENUETEST problem: ", problem)
	print("VENUETEST ", "PASS" if bad.is_empty() else "FAIL")
	get_tree().quit(0 if bad.is_empty() else 1)


func _visit(guest: Visitor, b: Building) -> bool:
	guest.state = Visitor.S.WALK
	if not guest._go_to(b):
		return false
	for step in 2000:
		guest._move(0.125)
		if guest.state != Visitor.S.WALK:
			break
	return guest.state == Visitor.S.USE and guest._goal_building == b


func _place_themed_restaurant() -> bool:
	Game.research.unlock_all()
	var tool: BuildTool = main.build_tool
	var style: OptionButton = main.hud._food_style
	tool.set_tool("building", "restaurant")
	if not style.visible:
		return false
	for i in style.item_count:
		if style.get_item_metadata(i) == "orchard":
			style.select(i)
			style.item_selected.emit(i)
	var size := Building.footprint("restaurant", 0)
	for id in Game.map.visitor_graph.get_point_ids():
		var cell := Game.map.cell_of(id)
		var origin := cell + Vector2i.RIGHT
		if tool._building_problem(origin) != "":
			continue
		tool.rot = 0
		tool._hover_valid = true
		tool._hover_cell = origin + Vector2i((size.x - 1) / 2, (size.y - 1) / 2)
		tool._refresh_preview()
		tool._place_building()
		var b := Game.map.building_at(origin)
		if b == null or b.food_theme != "orchard" or tool._food_preview.mesh != b.shared_model():
			return false
		var built := b.to_dict()
		tool.set_tool("select")
		return not style.visible and SaveSystem.collect().buildings.has(built)
	return false


# --- A Bus Stop demolished under the route -------------------------------------

var _gone_fails: Array[String] = []
var _gone_stops: Array[Building] = []
var _gone_guest: Visitor


## --stopgonetest: three stops and a depot in the demo park, then the middle
## stop bulldozed as the player does it. Until the next staffing round (twice
## a game-second) the route used to keep the freed stop, and every guest who
## planned a ride in between stopped in `_plan_bus`'s sorts and
## `Staff.stop_walk_cell` (Matt, 2026-12-13).
func _stop_gone_test() -> void:
	var map := Game.map
	var staff := Game.staff
	if _frame == 20:
		Game.research.unlock_all()
		var ent := map.entrance_cell
		var near := ent
		for k in range(4, 12):
			if map.is_visitor_cell(ent + Vector2i(0, k)):
				near = ent + Vector2i(0, k)
		main._place_with_road("bus_depot", near + Vector2i(8, 2), false)
		var first: Building = main._place_with_road("bus_stop", near, true)
		if first != null:
			_gone_stops.append(first)
		# Two more along the paths, each at least 14 cells from the others.
		for want in [20.0, 26.0, 32.0, 40.0, 50.0, 60.0]:
			if _gone_stops.size() >= 3:
				break
			var placed := false
			for z in range(map.n):
				for x in range(map.n):
					var c := Vector2i(x, z)
					if placed or not map.is_visitor_cell(c) or absf(Vector2(c - ent).length() - want) > 2.0:
						continue
					var clear := true
					for s in _gone_stops:
						clear = clear and Vector2(c - s.origin).length() >= 14.0
					if not clear:
						continue
					var b: Building = main._place_with_road("bus_stop", c, true)
					if b != null:
						_gone_stops.append(b)
						placed = true
		staff.set_employed("bus_depot", 1)
		staff._update_buses()
		print("STOPGONE route of %d stops (%d placed)" % [staff.bus_route.size(), _gone_stops.size()])
		if staff.bus_route.size() < 3:
			print("STOPGONETEST FAIL (could not lay out a route of three stops: %d)" % staff.bus_route.size())
			main.get_tree().quit()
			return
		_gone_guest = Visitor.new()
		_gone_guest.setup(ent, Game.next_visitor_number())
		Game.entities.add_child(_gone_guest)
		Game.visitors.append(_gone_guest)
		_gone_guest.frozen = true
	elif _frame == 30:
		var route := staff.bus_route.duplicate()
		var a: Building = route[0]
		var b: Building = route[1]
		var c: Building = route[2]
		var g := _gone_guest
		g.position = map.cell_center(staff.stop_walk_cell(a))
		var goal := staff.stop_walk_cell(c)
		var before := g._plan_bus(goal, -1)
		if before.get("from") != a or before.get("to") != c:
			_gone_fails.append("no ride planned from the first stop to the third before the demolition")
		# The middle stop bulldozed with the build tool, as the player does.
		var bt: BuildTool = main.build_tool
		bt.set_tool("bulldoze")
		bt._hover_cell = b.origin
		bt._hover_point = map.cell_center(b.origin)
		bt._hover_valid = true
		bt._last_paint = Vector2i(-99, -99)
		bt._paint(true)
		if Game.buildings.has(b):
			_gone_fails.append("the build tool did not demolish the stop")
		# Freed now, where the engine would free it at the end of the frame:
		# nothing may run in between that still finds it in the route.
		b.free()
		for s in staff.bus_route.size():
			if not is_instance_valid(staff.bus_route[s]):
				_gone_fails.append("a freed stop is still in the route")
		if staff.bus_route.size() != route.size() - 1:
			_gone_fails.append("the route did not drop the demolished stop at once (%d of %d)" % [staff.bus_route.size(), route.size()])
		var after := g._plan_bus(goal, -1)
		if after.get("from") != a or after.get("to") != c:
			_gone_fails.append("no ride planned between the stops that are left")
		var rerouted := g._route_to_cell(goal)
		print("STOPGONE route %d stops after the demolition, ride planned %s, trip planned %s" % [staff.bus_route.size(), not after.is_empty(), rerouted])
		# A freed stop left in the route by some other way: planning carries on
		# with the stops that are left (it used to stop in the sort with "Cannot
		# convert argument from Object to Object", then in `stop_walk_cell`).
		var ghost := Building.new()
		var with_ghost: Array[Building] = staff.bus_route.duplicate()
		with_ghost.insert(1, ghost)
		ghost.free()
		var kept: Array[Building] = staff.bus_route
		staff.bus_route = with_ghost
		var ghosted := g._plan_bus(goal, -1)
		staff.bus_route = kept
		if ghosted.get("from") != a or ghosted.get("to") != c:
			_gone_fails.append("a freed stop in the route stopped the planning")
		g.frozen = false
	elif _frame == 400:
		# The park has run on with its guests (any error since fails the log).
		for s in staff.bus_route.size():
			if not is_instance_valid(staff.bus_route[s]):
				_gone_fails.append("a freed stop came back into the route")
		print("STOPGONETEST %s (route %d stops)%s" % ["PASS" if _gone_fails.is_empty() else "FAIL", staff.bus_route.size(),
				"" if _gone_fails.is_empty() else ": " + ", ".join(_gone_fails)])
		main.get_tree().quit()
