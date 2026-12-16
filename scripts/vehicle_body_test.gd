extends RefCounted
## --vehiclebodytest[=TICKS] (with --demo, --showcase or --load=SLOT): every
## vehicle's body against fences and buildings in a park left to run (Matt, 2026-12-14,
## the collision pass), with a count of people on foot it ran down
## (`_people`, reported, not yet a failure). Each tick, after the vehicles have stepped, every one
## on the ground is weighed against the fences as the rectangle it is drawn
## as (`Drive.length` by `Drive.width`), and as the body it drives with
## (`Drive.body_shape`, its flanks counted up to `Dinosaur.SIDE_MOST`): how often
## and how far a fence reaches into it, kind by kind, and which vehicles stood
## still with somewhere to go. Prints `VBODY` lines and `VBODYTEST PASS` when
## no driven body went over a fence except while squeezing past one it could
## not get round (`Drive._give`, and until it is clear again after it: counted
## apart), none was stuck, and the squeezes stayed under the cap, then quits.
## No wall overlap above 0.01 m is allowed, even when squeezing. Buses
## never squeeze. Other vehicles may squeeze past a few fences but not an
## unbounded number; with --vbodystrict any one fails it. Before the run it
## also checks that a teleport and a new route drop a detour, and that a way
## leg stops for traffic (the collision review's items 1 and 2).

const STUCK_S := 40.0      # game-seconds without a meter of headway on a route
## Squeezes the run may contain. One per 500 ticks, and at least 8: a tight
## corner can force one, and a vehicle that gives up on its body all day cannot.
const SQUEEZE_PER := 500

var main: Node
var _ticks := 0
var _limit := 20000
var _by := {}              # kind -> {ticks, moving, over, over_side, deep, deep_side, meters}
var _worst := {}           # kind -> [depth, where, tick] of the deepest drawn overlap
var _seen := {}            # Drive -> [where it last made headway, game-seconds since]
var _stuck: Array[String] = []
var _t := 0.0
var _log := false
var _strict := false
var _wall := 0.0
var _routes := {}          # routes already printed by --vbodytrace
var _squeezing := {}       # Drive -> true while squeezing past a fence and until clear after
var _trace := []           # --vbodytrace=KIND,FROM,TO: that kind's state every few ticks
var _ep := {}              # Drive -> the overlap it is in: [kind, start, deepest, where, what]
var _proved := false


static func run(m: Node, args: Dictionary) -> void:
	var t := new()
	t.main = m
	t._log = args.has("vbodylog")
	t._strict = args.has("vbodystrict")
	if args.has("vbodytrace"):
		t._trace = String(args["vbodytrace"]).split(",")
	if String(args.get("vehiclebodytest", "1")) != "1":
		t._limit = maxi(100, int(args["vehiclebodytest"]))
	if args.has("vbodymap"):
		var at := String(args["vbodymap"]).split(",")
		t.draw_map(Vector2i(int(at[0]), int(at[1])), int(at[2]) if at.size() > 2 else 12)
	# The crews are not in Drive.all until the park has finished building, so
	# the prove runs on the first tick that has a vehicle (below).
	Sim.register("world", t)


func sim_tick(dt: float) -> void:
	if not _proved and not Drive.all.is_empty():
		_proved = true
		var proved := _prove()
		if proved == "":
			proved = _prove_people()
		if proved == "" and main._args.has("showcase"):
			proved = _prove_fence_and_wall()
		if proved != "":
			print("VBODY prove FAIL: %s" % proved)
			print("VBODYTEST FAIL")
			main.get_tree().quit(1)
			return
		print("VBODY prove: detour reset, traffic, guest cells, wall sweep and open berth")
	_ticks += 1
	_t += dt
	var map := Game.map
	for d: Drive in Drive.all:
		if not is_instance_valid(d.owner) or not d.owner.visible or not d.fences:
			continue
		var kind := String(d.owner.get("kind")) if d.owner.get("kind") != null else "medic"
		if not _by.has(kind):
			_by[kind] = {"ticks": 0, "moving": 0, "over": 0, "over_side": 0, "deep": 0.0, "deep_side": 0.0, "meters": 0.0}
		var s: Dictionary = _by[kind]
		s["ticks"] = int(s["ticks"]) + 1
		var p := d.owner.position
		var mode := ParkMap.BODY_GATES if d.gates else ParkMap.BODY_ALL
		var full := PackedFloat64Array([d.length * 0.5, d.length * 0.5, d.width * 0.5, 0.0, 0.0, 0.0, 0.0])
		var deep := map.body_fence(p.x, p.z, d.heading, full, mode)
		var side := PackedFloat64Array([d.length * 0.5, d.length * 0.5, minf(d.width * 0.5, Dinosaur.SIDE_MOST), 0.0, 0.0, 0.0, 0.0])
		var deep_side := map.body_fence(p.x, p.z, d.heading, side, mode)
		# Building clearance is independent of any squeeze at a fence.
		var wall := d.wall_depth(p)
		if wall > _wall:
			_wall = wall
			if wall > 0.01:
				print("VBODY wall %s at %s h %.3f tick %d: %.4f m (%s)" % [kind, p, d.heading, _ticks, wall, d.owner.get("status")])
		if absf(d.speed) > 0.1:
			s["moving"] = int(s["moving"]) + 1
		if deep > 0.01:
			s["over"] = int(s["over"]) + 1
			s["deep"] = maxf(float(s["deep"]), deep)
			var w: Array = _worst.get(kind, [0.0])
			if deep > float(w[0]):
				_worst[kind] = [deep, map.world_to_cell(p), _ticks]
		if _log:
			_episode(d, kind, deep, p)
		if not _trace.is_empty() and kind == _trace[0] and _ticks >= int(_trace[1]) and _ticks <= int(_trace[2]) and _ticks % int(_trace[3] if _trace.size() > 3 else "5") == 0:
			var route = d.owner.get("_route")
			var nxt := ""
			if route is Array and not (route as Array).is_empty():
				nxt = str(map.world_to_cell((route as Array)[0])) + ".." + str(map.world_to_cell((route as Array)[-1])) + " n%d" % (route as Array).size()
				var key := "%s %s" % [d.get_instance_id(), (route as Array)[-1]]
				if not _routes.has(key):
					_routes[key] = true
					var cells := ""
					for q: Vector3 in route:
						cells += " " + str(map.world_to_cell(q))
					print("VBODY route %s:%s" % [kind, cells])
			print("VBODY trace %d %s at %.1f,%.1f h %.2f v %.1f steer %.2f deep %.2f/%.2f rail %.1f way %.1f/%d fenced %.1f lost %.1f give %.2f gate %s rev %s back %s next %s" % [_ticks, kind, p.x, p.z, d.heading, d.speed, d.steer, deep, deep_side, d._rail, d._way_back, d._way.size(), d._fenced_t, d._lost, d._give, d._gate_mid, d.reversing, d._backing, nxt])
		if deep_side > 0.01 and _log:
			print("VBODY hard over: %s tick %d %.2f m at %s (%.1f, %.1f) h %.2f v %.1f steer %.2f rail %.1f way %.1f/%d give %.2f rev %s status %s" % [kind, _ticks, deep_side, map.world_to_cell(p), p.x, p.z, d.heading, d.speed, d.steer, d._rail, d._way_back, d._way.size(), d._give, d.reversing, d.owner.get("status")])
		# Squeezing past (Drive._give), and until clear again after it, a
		# vehicle may be over a fence: counted apart.
		if d._give > 0.0:
			if kind == "bus":
				print("VBODYTEST FAIL: bus reduced its driving width at tick %d" % _ticks)
				main.get_tree().quit(1)
				return
			_squeezing[d] = true
		elif deep_side <= 0.01:
			_squeezing.erase(d)
		if deep_side > 0.01:
			var key := "sq_ticks" if _squeezing.has(d) else "over_side"
			s[key] = int(s.get(key, 0)) + 1
			if not _squeezing.has(d):
				s["deep_side"] = maxf(float(s["deep_side"]), deep_side)
		_people(d, kind, s)
		# Headway: somewhere to go, and no meter made toward it for a long while.
		var route = d.owner.get("_route")
		var going := route is Array and not (route as Array).is_empty()
		var was: Array = _seen.get(d, [p, 0.0])
		if not going or p.distance_to(was[0]) > 1.0:
			if going:
				s["meters"] = float(s["meters"]) + p.distance_to(was[0])
			_seen[d] = [p, 0.0]
		else:
			var still := float(was[1]) + dt
			_seen[d] = [was[0], still]
			if still >= STUCK_S and still - dt < STUCK_S:
				_stuck.append("%s at %s after %.0f s (status %s)" % [kind, map.world_to_cell(p), _t, d.owner.get("status")])
	if _ticks >= _limit:
		_report()


## A bus heading 30 degrees from the x axis missed the cell of a guest
## five meters straight ahead. Include both flanks and travel both ways.
func _prove_people() -> String:
	var start := Vector2(20.0, 21.0)
	var wide := 2.8 * 0.5 + Drive.PERSON_SIDE
	for turn in 12:
		var dir := Vector2.from_angle(turn * TAU / 12.0)
		var side := Vector2(-dir.y, dir.x)
		var cells := Drive._people_cells(PackedVector2Array([start, start + dir * 14.0]), wide)
		for step in range(16, 57):
			for offset: float in [-1.75, 0.0, 1.75]:
				var p := start + dir * (step * 0.25) + side * offset
				var c := Game.map.world_to_cell(Vector3(p.x, 0.0, p.y))
				if not cells.has(Game.map.idx_v(c)):
					return "guest at %s missing from a bus's path through %s" % [p, c]
	# The back bumper is more than 2 m from the middle. A worker just
	# behind it is in the way when backing, even at rest between gears.
	var truck := Vehicle.new()
	truck.kind = "maintenance"
	var d := Drive.new(truck)
	truck.drive = d
	d.heading = PI * 0.5
	var behind := Vector3(-3.0, 0.0, 0.0)
	var passed := d.staff_aside(behind, 0.6, 0.3, false) == Vector3.INF
	d.reversing = true
	var backing := d.staff_aside(behind, 0.6, 0.3, false)
	d.reversing = false
	d._turn = PackedVector3Array([Vector3(-2.0, d.heading, 0.0)])
	var turning := d.staff_aside(behind, 0.6, 0.3, false)
	# A parked car 20 cm away may be passed, a pedestrian 1 m away
	# along the passing lane must still hold up the truck.
	d._gap_drive = Drive.all[0]
	d._gap = 0.2
	d._pass = 5.0
	var line := PackedVector2Array([Vector2.ZERO, Vector2(6, 0)])
	d._person_on(truck, Vector3(3.4, 0, 0), line, 1.4, 2.4, false)
	var must_stop := d.blocker() == truck and d._gap_cap() == 0.0
	d.retire()
	truck.free()
	if not passed or not backing.is_finite() or absf(backing.z) < 1.6 or not turning.is_equal_approx(backing):
		return "staff ignored the rear of a reversing vehicle"
	if not must_stop:
		return "a vehicle being passed hid a pedestrian in the lane"
	return ""


## People inside a moving vehicle (Matt, 2026-12-15: "Vehicles are still
## able to drive through people"): guests where they are drawn
## (`Visitor.shown_at`), staff on foot and the owner on foot, counted when
## one stands `PERSON_DEEP` meters or more inside its drawn rectangle while it
## rolls faster than `PERSON_SPEED`. Someone at its flank, someone it edges
## past at a walk (a guest drawn aside as it creeps by, `Drive.part_guests`)
## and someone up on a footbridge over its road are not counted; one it runs
## down is.
const PERSON_DEEP := 0.3
const PERSON_SPEED := 1.5

func _people(d: Drive, kind: String, s: Dictionary) -> void:
	if absf(d.speed) <= PERSON_SPEED:
		return
	var map := Game.map
	var p := d.owner.position
	var fwd := Vector2(sin(d.heading), cos(d.heading))
	var right := Vector2(-fwd.y, fwd.x)
	var hl := d.length * 0.5 - PERSON_DEEP
	var hw := d.width * 0.5 - PERSON_DEEP
	var where := [0.0, 0.0]
	var inside := func(at: Vector3) -> bool:
		var rel := Vector2(at.x - p.x, at.z - p.z)
		if absf(rel.dot(fwd)) < hl and absf(rel.dot(right)) < hw:
			where[0] = rel.dot(fwd)
			where[1] = rel.dot(right)
			return true
		return false
	var who := ""
	var c0 := map.world_to_cell(p)
	var r := ceili((d.length * 0.5 + 3.0) / Game.CELL)
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := c0 + Vector2i(dx, dz)
			if not map.in_bounds(c):
				continue
			if map.bridge[map.idx_v(c)] & ParkMap.BRIDGE_OVER != 0:
				continue   # up on the footbridge over the road
			for g in ParkSim.people_at(map.idx_v(c)):
				var v: Visitor = g
				if not v.hidden and not v.bus_walk and v._drawn and inside.call(v.shown_at()):
					who = "guest %s" % v.name
	for w: Node3D in Drive.people_on_foot():
		if Drive.overhead(w.position):
			continue
		if inside.call(w.position):
			who = "staff %s" % (w as StaffWalker).status
	var pl: Player = Game.player
	if pl != null and pl.exposed() and pl.driving == null and not Drive.overhead(pl.position) and inside.call(pl.position):
		who = "the owner"
	if who == "":
		return
	s["people"] = int(s.get("people", 0)) + 1
	if _log:
		print("VBODY person: %s tick %d at %s speed %.1f steer %.2f %s at %.1f ahead %.1f right (status %s)" % [kind, _ticks, c0, d.speed, d.steer, who, where[0], where[1], d.owner.get("status")])


## --vbodylog: one line per overlap, from its first tick to its last.
func _episode(d: Drive, kind: String, deep: float, p: Vector3) -> void:
	var map := Game.map
	if deep > 0.01:
		var what := "speed %.1f rail %.1f rev %s berth %s dock %s lane %.2f curving %s pass %.1f oncoming %s at %.1f,%.1f heading %.2f status %s" % [d.speed, d._rail, d.reversing, d.berth != null, d.owner.get("_docking"), d.lane, d._curving, d._pass, d._oncoming, p.x, p.z, d.heading, d.owner.get("status")]
		if not _ep.has(d):
			_ep[d] = [kind, _ticks, deep, map.world_to_cell(p), what]
		elif deep > float(_ep[d][2]):
			_ep[d][2] = deep
			_ep[d][3] = map.world_to_cell(p)
			_ep[d][4] = what
	elif _ep.has(d):
		var e: Array = _ep[d]
		print("VBODY over: %-11s ticks %d-%d deepest %.2f m at %s (%s)" % [e[0], e[1], _ticks, e[2], e[3], e[4]])
		_ep.erase(d)


func _report() -> void:
	Sim.unregister(self)
	print("VBODY deepest wall overlap %.5f m" % _wall)
	var ok := _stuck.is_empty() and _wall <= 0.01
	if not _proved or _by.is_empty():
		print("VBODY no active vehicle to check")
		ok = false
	for kind: String in _by:
		var s: Dictionary = _by[kind]
		var w: Array = _worst.get(kind, [0.0, Vector2i.ZERO, 0])
		print("VBODY %-12s %6d ticks (%d moving, %.0f m on its way): drawn body over a fence %d ticks, deepest %.2f m (cell %s, tick %d); flanks to %.2f m over %d ticks, deepest %.2f m, and %d ticks squeezing past; someone on foot inside it while it rolled %d ticks" % [
			kind, s["ticks"], s["moving"], s["meters"], s["over"], s["deep"], w[1], w[2], 0.75, s["over_side"], s["deep_side"], int(s.get("sq_ticks", 0)), int(s.get("people", 0))])
		# People inside are reported, not yet a failure. See Vehicle overlap checks
		# in docs/testing-flags.md.
		if int(s["over_side"]) > 0:
			ok = false
	for line in _stuck:
		print("VBODY stuck: %s" % line)
	var cap := _squeeze_cap()
	print("VBODY %d ticks, %.0f game-seconds, %d vehicles stuck, %d squeezed past a fence (cap %d)" % [_ticks, _t, _stuck.size(), Drive.squeezed, cap])
	if Drive.squeezed > 0 and _strict:
		ok = false
	if Drive.squeezed > cap:
		ok = false
		print("VBODY squeeze cap: %d squeezes, cap %d" % [Drive.squeezed, cap])
	print("VBODYTEST %s" % ("PASS" if ok else "FAIL"))
	main.get_tree().quit(0 if ok else 1)


func _squeeze_cap() -> int:
	return maxi(8, ceili(float(_limit) / float(SQUEEZE_PER)))


## Items 1 and 2 of the collision review, on a live vehicle, then put back
## so the run below is the park as it was loaded. Empty string when they hold.
func _prove() -> String:
	if Drive.all.is_empty():
		return "no vehicle"
	var d: Drive = Drive.all[1] if Drive.all.size() > 1 else Drive.all[0]
	var why := _prove_halt(d)
	if why != "":
		return why
	why = _prove_new_route(d)
	if why != "":
		return why
	why = _prove_way_gap(d)
	if why != "":
		return why
	return _prove_walls()


## Check a known contact as well as clear poses. Move a small box all the
## way through the front edge of a built cell with both endpoints clear.
## Opening just that building as a berth lets the same move through.
func _prove_walls() -> String:
	var map := Game.map
	var box := PackedFloat64Array([0.4, 0.4, 0.4, 0.0, 0.0, 0.0, 0.0])
	for b: Building in Game.buildings:
		var cell := b.origin
		if cell.y < 1 or map.building_at(cell) != b or map.building_at(cell + Vector2i.UP) != null:
			continue
		var p := map.cell_center(cell)
		var mode := map.body_walls(ParkMap.BODY_FENCES)
		var open := map.body_walls(ParkMap.BODY_FENCES, b)
		if map.body_fence(p.x, p.z - Game.CELL * 0.5, 0.0, box, mode) < 0.39:
			return "building edge did not hold a stationary body"
		if map.body_sweep(p.x, p.z - Game.CELL, 0.0, p.x, p.z, 0.0, box, mode) >= 1.0:
			return "sweep missed a building edge between two clear endpoints"
		if map.body_sweep(p.x, p.z - Game.CELL, 0.0, p.x, p.z, 0.0, box, open) < 1.0:
			return "berth kept its own walls"
		return ""
	return "no exposed building edge to test"


## Replay the maintenance truck's first move into the viewing platform
## after a fence squeeze. At tick 4615 the truck was still over the fence.
## Retreat from the fence must grant no allowance at the neighboring wall.
func _prove_fence_and_wall() -> String:
	var map := Game.map
	var start := Vector3(160.298, -1.413, 139.16)
	var end := Vector3(160.1405, -1.380, 139.2009)
	var truck := Node3D.new()
	var d := Drive.new(truck)
	d.length = 4.9
	d.width = 2.2
	var shape := d.wall_shape()
	var fence := ParkMap.BODY_OPEN
	var wall := ParkMap.BODY_WALLS | ParkMap.BODY_FENCES
	var old_depth := map.body_fence(start.x, start.z, start.y, shape, fence)
	var clear := map.body_fence(start.x, start.z, start.y, shape, wall)
	var hit := map.body_fence(end.x, end.z, end.y, shape, wall)
	var move := d._sweep(start.x, start.z, start.y, end.x, end.z, end.y)
	d.retire()
	truck.free()
	if old_depth < 1.0 or clear > 0.0 or hit <= 0.01:
		return "recheck the showcase fence and platform at (80, 70)"
	return "fence contact hid a new building collision" if move >= 1.0 else ""


func _snap(d: Drive) -> Dictionary:
	return {
		"p": d.owner.position, "h": d.heading, "speed": d.speed, "steer": d.steer,
		"yaw": d.yaw_rate, "lane": d.lane, "held": d.held, "rev": d.reversing,
		"rail": d._rail, "known": d._known, "last": d._last, "from": d._from,
		"best": d._best, "stall": d._stall, "lost": d._lost, "lost_best": d._lost_best,
		"give": d._give, "fence_cap": d._fence_cap, "fence_shift": d._fence_shift,
		"shift_want": d._shift_want, "gate_ahead": d._gate_ahead, "gate_behind": d._gate_behind,
		"gate_mid": d._gate_mid, "fenced_t": d._fenced_t, "backing": d._backing,
		"turn": d._turn.duplicate(), "turn_next": d._turn_next, "turn_skip": d._turn_skip, "next_turn": d._next_turn,
		"way": d._way.duplicate(), "way_back": d._way_back, "way_steer": d._way_steer,
		"rail_blocked": d._rail_blocked, "gap": d._gap, "gap_speed": d._gap_speed,
		"pass": d._pass, "creep": d._creep, "waiting": d.waiting_for, "traveled": d.traveled,
		"scan_in": d._scan_in, "reverse": d._reverse,
	}


func _restore(d: Drive, s: Dictionary) -> void:
	d.owner.position = s["p"]
	d.heading = s["h"]
	d.speed = s["speed"]
	d.steer = s["steer"]
	d.yaw_rate = s["yaw"]
	d.lane = s["lane"]
	d.held = s["held"]
	d.reversing = s["rev"]
	d._rail = s["rail"]
	d._known = s["known"]
	d._last = s["last"]
	d._from = s["from"]
	d._best = s["best"]
	d._stall = s["stall"]
	d._lost = s["lost"]
	d._lost_best = s["lost_best"]
	d._give = s["give"]
	d._fence_cap = s["fence_cap"]
	d._fence_shift = s["fence_shift"]
	d._shift_want = s["shift_want"]
	d._gate_ahead = s["gate_ahead"]
	d._gate_behind = s["gate_behind"]
	d._gate_mid = s["gate_mid"]
	d._fenced_t = s["fenced_t"]
	d._backing = s["backing"]
	d._way.clear()
	d._way.assign(s["way"])
	d._turn = s["turn"]
	d._turn_next = s["turn_next"]
	d._turn_skip = s["turn_skip"]
	d._next_turn = s["next_turn"]
	d._way_back = s["way_back"]
	d._way_steer = s["way_steer"]
	d._rail_blocked = s["rail_blocked"]
	d._gap = s["gap"]
	d._gap_speed = s["gap_speed"]
	d._gap_drive = null
	d._pass = s["pass"]
	d._creep = s["creep"]
	d.waiting_for = s["waiting"]
	d.traveled = s["traveled"]
	d._scan_in = s["scan_in"]
	d._reverse = s["reverse"]


func _prove_halt(d: Drive) -> String:
	var s := _snap(d)
	d._way = [d.owner.position + Vector3(4.0, 0.0, 1.0)] as Array[Vector3]
	d._way_back = 2.5
	d._way_steer = 0.4
	d._rail_blocked = true
	d._turn.append(Vector3(7.0, 0.0, 7.0))
	d.halt()
	var clear := d._turn.is_empty() and d._way.is_empty() and d._way_back == 0.0 and d._way_steer == 0.0 and not d._rail_blocked
	_restore(d, s)
	return "" if clear else "halt() left the detour in place"


func _prove_new_route(d: Drive) -> String:
	var s := _snap(d)
	d._way = [Vector3(1.0, 0.0, 1.0)] as Array[Vector3]
	d._way_back = 3.0
	d._way_steer = -0.2
	d._rail_blocked = true
	d._known = 0
	d._last = Vector3.INF
	d._scan_in = 1.0   # do not scan or call a gate while proving
	var route: Array[Vector3] = [d.owner.position]
	d._advance(route, 0.0, 1.0)
	var clear := d._turn.is_empty() and d._way.is_empty() and d._way_back == 0.0 and d._way_steer == 0.0 and not d._rail_blocked
	_restore(d, s)
	return "" if clear else "a new route left the detour in place"


func _prove_way_gap(d: Drive) -> String:
	var s := _snap(d)
	d._gap = 0.2
	d._gap_speed = 0.0
	d._gap_drive = null
	d._pass = 0.0
	d._creep = 0.0
	d.held = 0.0
	d._way_back = 2.0
	d._way_steer = d.steer
	d._way = [d.owner.position] as Array[Vector3]
	d.speed = 2.0
	var r := d._way_step(0.05, 4.0)
	var back := d._way_back
	var spd := d.speed
	var stopped := r == 0 and back == 2.0 and absf(spd) < 2.0
	_restore(d, s)
	return "" if stopped else "a way leg drove on with traffic 0.2 m ahead (back %.2f, speed %.2f, step %d)" % [back, spd, r]


## --vbodymap=X,Z[,R]: the cells round (X, Z) as text, z down: R road, p path,
## B building, ~ water, k tour track, . ground, T tree; | and - fences, g a gate on them.
func draw_map(at: Vector2i, r: int) -> void:
	var map := Game.map
	print("VBODY map round %s (x %d to %d across)" % [at, at.x - r, at.x + r])
	for z in range(at.y - r, at.y + r + 1):
		var top := "   "
		var row := "%3d" % z
		for x in range(at.x - r, at.x + r + 1):
			var c := Vector2i(x, z)
			if not map.in_bounds(c):
				continue
			var up := Vector2i(x, z - 1)
			var e := " "
			if map.in_bounds(up) and map.fence_between(c, up) > 0.0:
				e = "g" if map.gate_between(c, up) else "-"
			top += "+" + e
			var w := " "
			var left := Vector2i(x - 1, z)
			if map.in_bounds(left) and map.fence_between(c, left) > 0.0:
				w = "g" if map.gate_between(c, left) else "|"
			var ch := "."
			if map.building_at(c) != null:
				ch = map.building_at(c).type.substr(0, 1).to_upper()
			elif map.is_road(c):
				ch = "R"
			elif map.path[map.idx_v(c)] != 0:
				ch = "p"
			elif map.is_water(c):
				ch = "~"
			elif map.is_track(c):
				ch = "k"
			elif map.tree[map.idx_v(c)] != 0:
				ch = "T"
			if c == at:
				ch = "@"
			row += w + ch
		print(top)
		print(row)
