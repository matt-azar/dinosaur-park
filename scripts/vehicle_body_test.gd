extends RefCounted
## --vehiclebodytest[=TICKS] (with --demo, --showcase or --load=SLOT): every
## vehicle's body against the fences in a park left to run (Matt, 2026-12-14,
## the collision pass). Each tick, after the vehicles have stepped, every one
## on the ground is weighed against the fences as the rectangle it is drawn
## as (`Drive.length` by `Drive.width`), and as the body it drives with
## (`Drive.body_shape`, its flanks counted up to `Drive.SIDE_MOST`): how often
## and how far a fence reaches into it, kind by kind, and which vehicles stood
## still with somewhere to go. Prints `VBODY` lines and `VBODYTEST PASS` when
## no driven body went over a fence except while squeezing past one it could
## not get round (`Drive._give`, and until it is clear again after it: counted
## apart) and none was stuck, then quits. Squeezes are allowed (a park can be
## too tight for a bus) but counted; with --vbodystrict any one fails it.

const STUCK_S := 40.0      # game-seconds without a meter of headway on a route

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
var _routes := {}          # routes already printed by --vbodytrace
var _squeezing := {}       # Drive -> true while squeezing past a fence and until clear after
var _trace := []           # --vbodytrace=KIND,FROM,TO: that kind's state every few ticks
var _ep := {}              # Drive -> the overlap it is in: [kind, start, deepest, where, what]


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
	Sim.register("world", t)


func sim_tick(dt: float) -> void:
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
		var side := PackedFloat64Array([d.length * 0.5, d.length * 0.5, minf(d.width * 0.5, 0.75), 0.0, 0.0, 0.0, 0.0])
		var deep_side := map.body_fence(p.x, p.z, d.heading, side, mode)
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
			_squeezing[d] = true
		elif deep_side <= 0.01:
			_squeezing.erase(d)
		if deep_side > 0.01:
			var key := "sq_ticks" if _squeezing.has(d) else "over_side"
			s[key] = int(s.get(key, 0)) + 1
			if not _squeezing.has(d):
				s["deep_side"] = maxf(float(s["deep_side"]), deep_side)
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
	var ok := _stuck.is_empty()
	for kind: String in _by:
		var s: Dictionary = _by[kind]
		var w: Array = _worst.get(kind, [0.0, Vector2i.ZERO, 0])
		print("VBODY %-12s %6d ticks (%d moving, %.0f m on its way): drawn body over a fence %d ticks, deepest %.2f m (cell %s, tick %d); flanks to %.2f m over %d ticks, deepest %.2f m, and %d ticks squeezing past" % [
			kind, s["ticks"], s["moving"], s["meters"], s["over"], s["deep"], w[1], w[2], 0.75, s["over_side"], s["deep_side"], int(s.get("sq_ticks", 0))])
		if int(s["over_side"]) > 0:
			ok = false
	for line in _stuck:
		print("VBODY stuck: %s" % line)
	print("VBODY %d ticks, %.0f game-seconds, %d vehicles stuck, %d squeezed past a fence" % [_ticks, _t, _stuck.size(), Drive.squeezed])
	if Drive.squeezed > 0 and _strict:
		ok = false
	print("VBODYTEST %s" % ("PASS" if ok else "FAIL"))
	main.get_tree().quit(0 if ok else 1)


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
				ch = "B"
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
