class_name GuestTests
extends Node
## Test drivers for guests, medical care and hotkeys (added by main.gd):
##   --disperse[=FRAMES]: every game day (and at the end) prints how guests are
##     spread over the park: the share within 40 m of the entrance, their mean
##     straight-line distance from it, the share on buses, and what the guests
##     near the gate are doing. Combine with --demo, --scratch or --load=SLOT.

const NEAR := 40.0

var main: Node
var _args := {}
var _frame := 0
var _samples: Array[Vector3] = []   # (near share, mean distance, guests)
var _ratings: Array[float] = []
var _sample_t := 0.0
var _income := {}   # finance category -> total over the run (whole days)
var _day := -1


func _init(m: Node, args: Dictionary) -> void:
	main = m
	_args = args


func _process(delta: float) -> void:
	_frame += 1
	if _args.has("disperse"):
		_disperse(delta)
	if _args.has("medtest"):
		_med_test()
	if _args.has("hotkeytest"):
		_hotkey_test()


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


## Share of the guest path network within NEAR metres of the entrance: what an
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
	if _day != Game.day:
		if _day >= 0:
			for k: String in Game.finance_yesterday:
				_income[k] = int(_income.get(k, 0)) + int(Game.finance_yesterday[k])
		_day = Game.day
	_sample_t -= Game.sim_dt(delta)
	if _sample_t <= 0.0 and Game.map.in_bounds(Game.map.entrance_cell):
		_sample_t = 20.0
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
		print("  stop queues: ", stops, " bus trips %d: planned %.0f cells, took %.0f" % [Visitor.bus_log.size(), est / maxf(1.0, Visitor.bus_log.size()), real / maxf(1.0, Visitor.bus_log.size())])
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
		get_tree().quit()


# --- Medical (--medtest, with --demo) ------------------------------------------------
# 1. A guest collapses with no clinic or helipad: nobody comes, they leave with
#    "no_help" and the rating advice says to build a clinic.
# 2. With a First Aid Clinic and an Emergency Helipad: a minor case beside the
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
			var g1: Visitor = gs[0]
			var g2: Visitor = gs[1]
			var g3: Visitor = gs[2]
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
				# A loose plant-eater by the paths, for the helicopter.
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
	for pair: Array in [[KEY_P, "path:"], [KEY_R, "road:"], [KEY_H, "fence:high"], [KEY_B, "bridge:foot"], [KEY_O, "pond:"], [KEY_DELETE, "bulldoze:"], [KEY_I, "select:"]]:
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
	# Walk mode: R toggles running; build keys do nothing.
	rig.cycle_mode()
	var was := pl.running()
	_key(rig, KEY_R)
	var runs := pl.running() and not was
	_key(rig, KEY_R)
	var walks := not pl.running()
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
	print("HOTKEYTEST %s (keys %s; R rotates a building %s, the entrance %s; labels %s; walk mode: R runs %s and walks again %s, build keys ignored %s; talk: guest cheered %s (%.2f -> %.2f), only once %s; jeep spurred on %s; help: %s)" % [
		"PASS" if ok else "FAIL", got, rotates, rotates_gate, label, runs, walks, ignored, cheered, h0, g.happiness, not again, spurred, BuildTool.hotkey_help()])
	get_tree().quit()
