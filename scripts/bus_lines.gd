class_name BusLines
extends RefCounted
## The park's bus lines, what each leg really takes, and the one trip planner
## guests and staff share (`plan`). Owned by Staff (`Staff.bus`), rebuilt from
## `Staff._update_buses` whenever the stops, depots or buses change.
##
## Matt, 2026-12-13 ("Each depot runs its own short loop", with planning by
## real times): one loop through every stop took longer than a game day
## (570-720 s on the showcase and his Day 86 park), so the buses spread no
## guests. Now:
## - Lines: depots within GROUP cells of each other share one line and its
##   buses. Every stop belongs to the line of the depot nearest it. Lines
##   meet at a shared stop where riders change: for each pair of neighboring
##   lines (joined as a tree, nearest first, so every line is reached) the
##   smaller line also calls at the larger one's stop nearest it. A line calls at
##   its stops in a loop that starts by its depot, nearest stop next, then
##   shortened by swapping (2-opt). One group of depots: one line through
##   every stop, as before.
## - Times: each leg (leaving one stop to leaving the next) a bus drives is
##   measured, and the room left on a bus calling at each stop, and how long
##   parties really wait there (2026-12-13: on busy stops by the gate it was
##   often three times half the gap), as running means (LEARN). An unmeasured
##   leg is guessed from its length. All are kept by the stops' cells and
##   saved, so a rebuilt line keeps them.
## - Planning: seconds on foot to and from the stops, the wait (half the gap
##   between buses, a whole gap more for each busload queued ahead that the
##   room on the bus will not take, or the measured wait if longer) and the
##   ride, with any change of line, against the walk.

const GROUP := 24          # cells: depots this close share a line
const ROAD := 1.35         # first guess of road length over the straight line
const DWELL := 9.0         # first guess of seconds at a stop (doors, people on and off)
const LEARN := 0.25        # weight of each new measurement
const CHANGE := 8.0        # seconds to change lines, on top of half the new line's gap
const NEAR_STOPS := 3      # stops tried at each end of a trip
const TABLE_EVERY := 15.0  # game-seconds between re-reckonings of the trip table once times change
## A second aboard weighs this much against a second on foot or at a stop:
## seated, resting and watching the park go by (needs grow at a third of the
## rate aboard). Plans and reach are weighed with it, times kept in real seconds.
const RIDE_WEIGHT := 0.5
## A bus ready to leave a stop that the line's last bus left under `SPACING`
## of a gap ago waits, up to `HOLD_MOST` seconds, so its buses stay spread
## round the line instead of running nose to tail.
const SPACING := 0.6
const HOLD_MOST := 20.0


class Line:
	## The depot that names the line (its first by place): `id` is its instance
	## id, what plans keep, so a plan survives the line being rebuilt.
	var depot: Building
	var id := 0
	var number := 1         # for the player: Line 1, Line 2, ...
	var stops: Array[Building] = []
	var depots: Array[Building] = []
	var buses: Array[Vehicle] = []
	var legs := PackedFloat32Array()   # seconds from leaving stops[i] to leaving stops[i + 1]
	var room := PackedFloat32Array()   # places free on a bus calling at stops[i]
	var left_at := {}                  # stop -> Sim.tick a bus of the line last left it (not saved)

	func lap() -> float:
		var t := 0.0
		for x in legs:
			t += x
		return t

	## Seconds between buses at a stop.
	func gap() -> float:
		return lap() / maxf(1.0, buses.size())

	## The line's last bus left `s` too short a while ago (`SPACING`).
	func too_close(s: Building) -> bool:
		if buses.size() < 2 or not left_at.has(s):
			return false
		var since := float(Sim.tick - int(left_at[s])) * Sim.TICK
		return since >= 0.0 and since < gap() * SPACING

	## Seconds aboard from stops[i] to stops[j], round the loop.
	func ride(i: int, j: int) -> float:
		var t := 0.0
		var k := i
		while k != j:
			t += legs[k]
			k = (k + 1) % stops.size()
		return t


var lines: Array[Line] = []
var _by_bus := {}          # Vehicle -> Line
var _key := ""
var _legs := {}            # Vector4i(stop cell a, stop cell b) -> seconds (measured)
var _room := {}            # Vector4i(stop cell, depot origin) -> places free (measured)
var _waits := {}           # Vector4i(stop cell, depot origin) -> seconds parties wait (measured)
var _cells := {}           # Building -> walk cell, as of the last rebuild
var _trips := {}           # stop -> {line id -> {stop -> [weighed seconds, segments, real seconds]}}
var _best := {}            # stop -> {stop -> weighed seconds incl. half the first gap}
var _dirty := true
var _since := 0.0          # game-seconds since the trip table was reckoned


# --- Building the lines -------------------------------------------------------

## Rebuilds the lines if anything they depend on changed. `stops`: the usable
## stops with their walk cells; `fleet`: depot -> its buses on the road.
## Returns the stops served, line after line (`Staff.bus_route`).
func update(stops: Dictionary, fleet: Dictionary) -> Array[Building]:
	var key := _key_of(stops, fleet)
	if key != _key:
		_key = key
		_rebuild(stops, fleet)
	var out: Array[Building] = []
	for line in lines:
		for s in line.stops:
			if not out.has(s):
				out.append(s)
	return out


func _key_of(stops: Dictionary, fleet: Dictionary) -> String:
	var parts: PackedStringArray = []
	for s: Building in stops:
		parts.append("s%d:%s" % [s.get_instance_id(), stops[s]])
	for d: Building in fleet:
		parts.append("d%d:%s:%d" % [d.get_instance_id(), d.origin, (fleet[d] as Array).size()])
	parts.sort()
	return ",".join(parts)


func _rebuild(stops: Dictionary, fleet: Dictionary) -> void:
	lines.clear()
	_by_bus.clear()
	_walks.clear()
	_cells.clear()
	_dirty = true
	for s: Building in stops:
		_cells[s] = stops[s]
	var depots: Array[Building] = []
	for d: Building in fleet:
		if not (fleet[d] as Array).is_empty():
			depots.append(d)
	if depots.is_empty() or stops.size() < 2:
		return
	# Depots in place order, so the lines' numbers do not hang on build order.
	depots.sort_custom(func(a: Building, b: Building) -> bool:
		return a.origin.y < b.origin.y or (a.origin.y == b.origin.y and a.origin.x < b.origin.x))
	# Groups of depots near each other.
	var group := {}
	for d in depots:
		group[d] = d
	for i in depots.size():
		for j in range(i + 1, depots.size()):
			if Vector2(depots[i].origin).distance_to(Vector2(depots[j].origin)) <= GROUP:
				var gi: Building = _root(group, depots[i])
				var gj: Building = _root(group, depots[j])
				if gi != gj:
					group[gj] = gi
	var by_root := {}
	for d in depots:
		var r: Building = _root(group, d)
		if not by_root.has(r):
			var line := Line.new()
			line.depot = d
			line.id = d.get_instance_id()
			by_root[r] = line
			lines.append(line)
		(by_root[r] as Line).depots.append(d)
		for v: Vehicle in fleet[d]:
			(by_root[r] as Line).buses.append(v)
	# Each stop to the line of the nearest depot.
	var all: Array[Building] = []
	for s: Building in stops:
		all.append(s)
	all.sort_custom(func(a: Building, b: Building) -> bool:
		var ca := _cell(a)
		var cb := _cell(b)
		return ca.y < cb.y or (ca.y == cb.y and ca.x < cb.x))
	for s in all:
		var best: Line = null
		var best_d := INF
		for line in lines:
			for d in line.depots:
				var dd := Vector2(_cell(s)).distance_squared_to(Vector2(d.origin))
				if dd < best_d:
					best_d = dd
					best = line
		best.stops.append(s)
	# A line with no stop of its own merges into the nearest one with stops.
	for i in range(lines.size() - 1, -1, -1):
		var line := lines[i]
		if not line.stops.is_empty():
			continue
		var into: Line = null
		var near := INF
		for o in lines:
			if o == line or o.stops.is_empty():
				continue
			for s in o.stops:
				var dd := Vector2(_cell(s)).distance_squared_to(Vector2(line.depot.origin))
				if dd < near:
					near = dd
					into = o
		if into != null:
			into.depots.append_array(line.depots)
			into.buses.append_array(line.buses)
		lines.remove_at(i)
	# Join the lines as a tree, closest first: the nearer stop of each joined
	# pair is served by the other line as well (where riders change).
	var joined := {lines[0]: true}
	while joined.size() < lines.size():
		var link := []   # [line joined, line to join, stop shared]
		var near := INF
		for a: Line in joined:
			for b in lines:
				if joined.has(b):
					continue
				for sa in a.stops:
					for sb in b.stops:
						var dd := Vector2(_cell(sa)).distance_squared_to(Vector2(_cell(sb)))
						if dd < near:
							near = dd
							# The smaller line calls at the larger one's stop too.
							link = [b, a, sa] if a.stops.size() >= b.stops.size() else [a, b, sb]
		if link.is_empty():
			break
		var host: Line = link[0]
		var shared: Building = link[2]
		if not host.stops.has(shared):
			host.stops.append(shared)
		joined[link[0]] = true
		joined[link[1]] = true
	for k in lines.size():
		var line := lines[k]
		_order(line)
		for v in line.buses:
			_by_bus[v] = line
		line.legs.resize(line.stops.size())
		line.room.resize(line.stops.size())
		for i in line.stops.size():
			line.legs[i] = _leg(line.stops[i], line.stops[(i + 1) % line.stops.size()])
			line.room[i] = float(_room.get(_room_key(line, line.stops[i]), Vehicle.BUS_ROOM * 0.5))
	# A line left with fewer than two stops has nowhere to run: its stop is on
	# the line it joined, so its buses run that one (the nearest that runs).
	for i in range(lines.size() - 1, -1, -1):
		var line := lines[i]
		if line.stops.size() >= 2:
			continue
		var into: Line = null
		var near := INF
		for o in lines:
			if o == line or o.stops.size() < 2:
				continue
			for st in o.stops:
				var dd := Vector2(_cell(st)).distance_squared_to(Vector2(line.depot.origin))
				if dd < near:
					near = dd
					into = o
		for v in line.buses:
			_by_bus.erase(v)
		if into != null:
			into.depots.append_array(line.depots)
			into.buses.append_array(line.buses)
			for v in line.buses:
				_by_bus[v] = into
		lines.remove_at(i)
	for k in lines.size():
		lines[k].number = k + 1


func _root(group: Dictionary, d: Building) -> Building:
	while group[d] != d:
		d = group[d]
	return d


## The line's stops in calling order: from the stop nearest its depot, the
## nearest next, then shortened by reversing stretches while that helps.
func _order(line: Line) -> void:
	var left := line.stops.duplicate()
	var at := Vector2(line.depot.origin)
	var order: Array[Building] = []
	while not left.is_empty():
		var best := 0
		for k in left.size():
			if Vector2(_cell(left[k])).distance_squared_to(at) < Vector2(_cell(left[best])).distance_squared_to(at):
				best = k
		at = Vector2(_cell(left[best]))
		order.append(left[best])
		left.remove_at(best)
	var n := order.size()
	var better := n > 3
	var rounds := 0
	while better and rounds < 50:
		better = false
		rounds += 1
		for i in range(1, n - 1):
			for j in range(i + 1, n):
				var a := Vector2(_cell(order[i - 1]))
				var b := Vector2(_cell(order[i]))
				var c := Vector2(_cell(order[j]))
				var d := Vector2(_cell(order[(j + 1) % n]))
				if a.distance_to(c) + b.distance_to(d) < a.distance_to(b) + c.distance_to(d) - 0.01:
					var part := order.slice(i, j + 1)
					part.reverse()
					for k in part.size():
						order[i + k] = part[k]
					better = true
	line.stops = order


func _cell(s: Building) -> Vector2i:
	return _cells.get(s, s.origin)


# --- Times ----------------------------------------------------------------------

func _leg_key(a: Building, b: Building) -> Vector4i:
	var ca := _cell(a)
	var cb := _cell(b)
	return Vector4i(ca.x, ca.y, cb.x, cb.y)


func _room_key(line: Line, s: Building) -> Vector4i:
	var c := _cell(s)
	return Vector4i(c.x, c.y, line.depot.origin.x, line.depot.origin.y)


## Seconds from leaving `a` to leaving `b`: measured, or guessed from the distance.
func _leg(a: Building, b: Building) -> float:
	var k := _leg_key(a, b)
	if _legs.has(k):
		return float(_legs[k])
	return Vector2(_cell(a)).distance_to(Vector2(_cell(b))) * Game.CELL * ROAD / Vehicle.BUS_SPEED + DWELL


## A bus of `line` took `seconds` from leaving `a` to leaving `b` (the next stop).
func learn_leg(line: Line, a: Building, b: Building, seconds: float) -> void:
	var k := _leg_key(a, b)
	var was := float(_legs.get(k, _leg(a, b)))
	_legs[k] = lerpf(was, seconds, LEARN)
	var i := line.stops.find(a)
	if i >= 0 and line.stops[(i + 1) % line.stops.size()] == b:
		line.legs[i] = float(_legs[k])
	_dirty = true


## A bus of `line` called at `s` with `free` places left once those getting off had.
func learn_room(line: Line, s: Building, free: int) -> void:
	var k := _room_key(line, s)
	var was := float(_room.get(k, Vehicle.BUS_ROOM * 0.5))
	_room[k] = lerpf(was, float(free), LEARN)
	var i := line.stops.find(s)
	if i >= 0:
		line.room[i] = float(_room[k])


## A party waited `seconds` at `s` for a bus of `line`: it boarded, or gave up
## out of patience (Visitor).
func learn_wait(line: Line, s: Building, seconds: float) -> void:
	var k := _room_key(line, s)
	_waits[k] = lerpf(float(_waits.get(k, line.gap() * 0.5)), seconds, LEARN)


## Seconds a party of `ahead` places (itself and those queued before it) can
## expect to wait at `line`'s stop `i`: half the gap, a whole gap more for
## each busload the room on the bus will not take, or what parties there have
## really waited, if longer.
func wait_at(line: Line, i: int, ahead: int) -> float:
	var wait := line.gap() * (0.5 + floorf(float(ahead) / maxf(2.0, line.room[i])))
	return maxf(wait, float(_waits.get(_room_key(line, line.stops[i]), 0.0)))


## Keeps the trip table up to date (Staff, once a tick).
func tick(dt: float) -> void:
	_since += dt
	if _dirty and _since >= TABLE_EVERY:
		_reckon()


## A stop that is gone leaves its lines at once (Staff._stop_gone).
func stop_gone(s: Building) -> void:
	for line in lines:
		var i := line.stops.find(s)
		if i < 0:
			continue
		line.stops.remove_at(i)
		line.legs.resize(line.stops.size())
		line.room.resize(line.stops.size())
		for k in line.stops.size():
			line.legs[k] = _leg(line.stops[k], line.stops[(k + 1) % line.stops.size()])
			line.room[k] = float(_room.get(_room_key(line, line.stops[k]), Vehicle.BUS_ROOM * 0.5))
	for i in range(lines.size() - 1, -1, -1):
		if lines[i].stops.size() < 2:
			for v in lines[i].buses:
				_by_bus.erase(v)
			lines.remove_at(i)
	_key = ""   # rebuilt at the next staffing round
	_dirty = true
	_walks.clear()
	_trips.clear()
	_best.clear()


# --- Asking -----------------------------------------------------------------------

func running() -> bool:
	return not lines.is_empty()


## The line bus `v` runs, or null.
func line_of(v: Vehicle) -> Line:
	return _by_bus.get(v)


## The line named by `id` (a plan's), or null.
func line_by_id(id: int) -> Line:
	for line in lines:
		if line.id == id:
			return line
	return null


## The lines that call at `s`.
func lines_at(s: Building) -> Array[Line]:
	var out: Array[Line] = []
	for line in lines:
		if line.stops.has(s):
			out.append(line)
	return out


## The line depot `d` sends its buses out on, or null.
func line_of_depot(d: Building) -> Line:
	for line in lines:
		if line.depots.has(d):
			return line
	return null


## "Line 1" or "Lines 1 and 3": the lines that call at `s`, for the player.
func names_at(s: Building) -> String:
	var on := lines_at(s)
	if on.size() == 1:
		return "Line %d" % on[0].number
	var nums: PackedStringArray = []
	for line in on:
		nums.append(str(line.number))
	if nums.is_empty():
		return ""
	return "Lines %s and %s" % [", ".join(nums.slice(0, nums.size() - 1)), nums[nums.size() - 1]]


## How often a bus of `line` comes by, in park time ("a bus every 1.5 park hours").
static func every(line: Line) -> String:
	var hours := line.gap() / Game.DAY_LENGTH * 16.0
	if hours < 0.95:
		return "a bus every %d park minutes" % maxi(5, roundi(hours * 12.0) * 5)
	if hours < 1.05:
		return "a bus every park hour"
	var h := snappedf(hours, 0.5)
	return "a bus every %s park hours" % (str(roundi(h)) if is_equal_approx(h, roundf(h)) else "%.1f" % h)


## What a trip from stop `a` to stop `b` is worth in seconds on foot: half the
## first line's gap, the rides at `RIDE_WEIGHT` and any change of line; INF if
## no line gets there.
func cost(a: Building, b: Building) -> float:
	_ensure()
	var row: Dictionary = _best.get(a, {})
	return float(row.get(b, INF))


## Meters a walker would cover in the time a trip from `from` to `to` (in the
## world) is worth by bus: the straight walks to and from the stops nearest each
## end and the trip's `cost` at `speed`. INF without a bus that helps. For
## scoring destinations (Visitor._reach_m), so it is quick and rough.
func reach_m(from: Vector3, to: Vector3, speed: float) -> float:
	if lines.is_empty():
		return INF
	_ensure()
	var a := _nearest(from)
	var b := _nearest(to)
	if a == null or b == null or a == b:
		return INF
	var t := cost(a, b)
	if t == INF:
		return INF
	var pa := Game.map.cell_center(_cell(a))
	var pb := Game.map.cell_center(_cell(b))
	return Vector2(from.x - pa.x, from.z - pa.z).length() + Vector2(to.x - pb.x, to.z - pb.z).length() + t * speed


func _nearest(p: Vector3) -> Building:
	var best: Building = null
	var best_d := INF
	for s: Building in _best:
		var c := Game.map.cell_center(_cell(s))
		var d := Vector2(p.x - c.x, p.z - c.z).length_squared()
		if d < best_d:
			best_d = d
			best = s
	return best


## The best trip by bus from path cell `start` to path cell `goal`, or {} when
## walking (`walk_n` cells, -1 if there is no way on foot) is as good: the
## walks to and from the stops, the wait and the rides at `RIDE_WEIGHT`.
## `graph`: whose paths (the guests' or the staff's); `speed`: on foot, in
## meters a second; `party`: places needed; `slack`: how much more than the
## walk the trip may weigh and still be worth a seat; `stop_walk`: the longest
## walk to or from a stop, in cells.
## Returns {"from", "to" (the first leg's stops), "line" (its line id),
## "legs": [[line id, from, to], ...], "est": seconds waiting and aboard,
## "wait": seconds of that waiting for the first bus, "walk": seconds on foot
## to the first stop and from the last, "walk_to": of that, to the first}.
func plan(start: Vector2i, goal: Vector2i, walk_n: int, graph: AStar2D, speed: float, party: int, slack: float, stop_walk: int) -> Dictionary:
	if lines.is_empty() or start == ParkMap.NO_CELL or goal == ParkMap.NO_CELL:
		return {}
	_ensure()
	var froms := _stops_near(start, graph, stop_walk, true)
	var tos := _stops_near(goal, graph, stop_walk, false)
	if froms.is_empty() or tos.is_empty():
		return {}
	var best := {}
	var best_cost := INF
	for f: Array in froms:
		var from: Building = f[0]
		var rows: Dictionary = _trips.get(from, {})
		for line in lines_at(from):
			var i := line.stops.find(from)
			var ahead := party
			for x: Variant in from.queue:
				var q := Game.live(x) as Visitor
				if q != null and q.waiting_for_bus(from, line.id):
					ahead += q.party_size()
			var wait := wait_at(line, i, ahead)
			var row: Dictionary = rows.get(line.id, {})
			for t: Array in tos:
				var to: Building = t[0]
				if to == from or not row.has(to):
					continue
				var ride: Array = row[to]
				var felt := (float(f[1]) + float(t[1])) * Game.CELL / speed + wait + float(ride[0])
				if felt < best_cost:
					best_cost = felt
					var legs: Array = ride[1]
					best = {"from": from, "to": legs[0][2], "line": line.id, "legs": legs, "est": wait + float(ride[2]), "wait": wait,
						"walk": (float(f[1]) + float(t[1])) * Game.CELL / speed, "walk_to": float(f[1]) * Game.CELL / speed}
	if best.is_empty() or (walk_n >= 0 and best_cost >= walk_n * Game.CELL / speed * slack):
		return {}
	return best


# Many parties walk from the same gate or to the same attraction. Only
# the approach on foot is shared. Each party still checks the live queues and waits.
const WALK_CACHE_LIMIT := 4096
var _walks: Dictionary[Vector4i, Array] = {}
var _walk_version := -1


## The NEAR_STOPS stops nearest `at` as the crow flies that are at most
## `stop_walk` cells along `graph` from it (to it, if not `out`): [[stop, cells], ...].
func _stops_near(at: Vector2i, graph: AStar2D, stop_walk: int, out: bool) -> Array:
	var map := Game.map
	if _walk_version != map.graph_version:
		_walks.clear()
		_walk_version = map.graph_version
	# Staff can pass bollards. Other graphs have no version we can track.
	if graph != map.visitor_graph and graph != map.staff_graph:
		return _find_stops(at, graph, stop_walk, out)
	var kind := int(out) + 2 * int(graph == map.staff_graph)
	var key := Vector4i(at.x, at.y, stop_walk, kind)
	if not _walks.has(key):
		if _walks.size() >= WALK_CACHE_LIMIT:
			_walks.clear()
		_walks[key] = _find_stops(at, graph, stop_walk, out)
	return _walks[key]


func _find_stops(at: Vector2i, graph: AStar2D, stop_walk: int, out: bool) -> Array:
	var by: Array = []
	for s: Building in _trips:
		by.append([Vector2(_cell(s)).distance_squared_to(Vector2(at)), s])
	by.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	var map := Game.map
	var found: Array = []
	for k in mini(NEAR_STOPS, by.size()):
		var s: Building = by[k][1]
		var c := _cell(s)
		# Both park foot graphs have only cardinal links. A nonzero
		# walk counts both ends, so even a straight walk may be too long.
		if (graph == map.visitor_graph or graph == map.staff_graph) and at != c \
				and absi(c.x - at.x) + absi(c.y - at.y) >= stop_walk:
			continue
		var ia := map.idx_v(at if out else c)
		var ib := map.idx_v(c if out else at)
		if not graph.has_point(ia) or not graph.has_point(ib):
			continue
		var n := 0
		if ia != ib:
			var ids := graph.get_id_path(ia, ib)
			if ids.is_empty():
				continue
			n = ids.size()
		if n <= stop_walk:
			found.append([s, n])
	return found


func _ensure() -> void:
	if _trips.is_empty() and not lines.is_empty():
		_reckon()


## The trip table: from every stop, by each line that calls there, the
## quickest ride to every other stop, changing lines where they meet.
func _reckon() -> void:
	_dirty = false
	_since = 0.0
	_walks.clear()
	_trips.clear()
	_best.clear()
	# Nodes: (line, index of the stop on it).
	var nodes: Array[Vector2i] = []
	var node_of := {}
	for li in lines.size():
		for i in lines[li].stops.size():
			node_of[Vector2i(li, i)] = nodes.size()
			nodes.append(Vector2i(li, i))
	for li in lines.size():
		var start_line := lines[li]
		for i0 in start_line.stops.size():
			var from := start_line.stops[i0]
			var dist := PackedFloat32Array()     # weighed (RIDE_WEIGHT)
			dist.resize(nodes.size())
			dist.fill(INF)
			var real := PackedFloat32Array()     # seconds, along the same way
			real.resize(nodes.size())
			var prev := PackedInt32Array()
			prev.resize(nodes.size())
			prev.fill(-1)
			var done := PackedByteArray()
			done.resize(nodes.size())
			var s0: int = node_of[Vector2i(li, i0)]
			dist[s0] = 0.0
			real[s0] = 0.0
			while true:
				var u := -1
				for k in nodes.size():
					if done[k] == 0 and dist[k] < INF and (u < 0 or dist[k] < dist[u]):
						u = k
				if u < 0:
					break
				done[u] = 1
				var at := nodes[u]
				var line := lines[at.x]
				# Along the line to its next stop.
				var nxt: int = node_of[Vector2i(at.x, (at.y + 1) % line.stops.size())]
				if dist[u] + line.legs[at.y] * RIDE_WEIGHT < dist[nxt]:
					dist[nxt] = dist[u] + line.legs[at.y] * RIDE_WEIGHT
					real[nxt] = real[u] + line.legs[at.y]
					prev[nxt] = u
				# Changing to another line that calls here (not where the trip
				# starts: that is boarding the other line, planned on its own).
				var stop := line.stops[at.y]
				for lj in lines.size():
					if lj == at.x or u == s0:
						continue
					var k := lines[lj].stops.find(stop)
					if k < 0:
						continue
					var o: int = node_of[Vector2i(lj, k)]
					var c := CHANGE + lines[lj].gap() * 0.5
					if dist[u] + c < dist[o]:
						dist[o] = dist[u] + c
						real[o] = real[u] + c
						prev[o] = u
			# The quickest arrival at each stop, and its legs.
			var row := {}
			for k in nodes.size():
				if dist[k] == INF or k == s0:
					continue
				var stop := lines[nodes[k].x].stops[nodes[k].y]
				if stop == from:
					continue
				if row.has(stop) and float(row[stop][0]) <= dist[k]:
					continue
				row[stop] = [dist[k], _segments(k, prev, nodes), real[k]]
			if not _trips.has(from):
				_trips[from] = {}
			(_trips[from] as Dictionary)[start_line.id] = row
			var best_row: Dictionary = _best.get(from, {})
			for stop: Building in row:
				var t := float(row[stop][0]) + start_line.gap() * 0.5
				if t < float(best_row.get(stop, INF)):
					best_row[stop] = t
			_best[from] = best_row


## The legs of the way to node `k`: [[line id, board, alight], ...].
func _segments(k: int, prev: PackedInt32Array, nodes: Array[Vector2i]) -> Array:
	var chain: Array[int] = []
	while k >= 0:
		chain.push_front(k)
		k = prev[k]
	var out: Array = []
	var seg_line := -1
	var board: Building = null
	var last: Building = null
	for n in chain:
		var at := nodes[n]
		var stop := lines[at.x].stops[at.y]
		if at.x != seg_line:
			if seg_line >= 0 and board != last:
				out.append([lines[seg_line].id, board, last])
			seg_line = at.x
			board = stop
		last = stop
	if board != last:
		out.append([lines[seg_line].id, board, last])
	return out


# --- Saving -----------------------------------------------------------------------

func to_dict() -> Dictionary:
	var legs: Array = []
	for k: Vector4i in _legs:
		legs.append([k.x, k.y, k.z, k.w, snappedf(float(_legs[k]), 0.01)])
	var room: Array = []
	for k: Vector4i in _room:
		room.append([k.x, k.y, k.z, k.w, snappedf(float(_room[k]), 0.01)])
	var waits: Array = []
	for k: Vector4i in _waits:
		waits.append([k.x, k.y, k.z, k.w, snappedf(float(_waits[k]), 0.01)])
	return {"legs": legs, "room": room, "waits": waits}


func from_dict(d: Dictionary) -> void:
	_legs.clear()
	_room.clear()
	_waits.clear()
	for e: Array in d.get("legs", []):
		_legs[Vector4i(int(e[0]), int(e[1]), int(e[2]), int(e[3]))] = float(e[4])
	for e: Array in d.get("room", []):
		_room[Vector4i(int(e[0]), int(e[1]), int(e[2]), int(e[3]))] = float(e[4])
	for e: Array in d.get("waits", []):
		_waits[Vector4i(int(e[0]), int(e[1]), int(e[2]), int(e[3]))] = float(e[4])
	_key = ""
	_dirty = true
