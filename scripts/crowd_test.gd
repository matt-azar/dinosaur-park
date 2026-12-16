class_name CrowdTest
extends Node
## --demo --crowdtest (added by main.gd): how a crowd is drawn (Crowd).
##   Walkers keep to the right of a wide path, each way on its own side, and
##   stay on the paving. A party watching an animal steps to the edge of the
##   path nearest it and spreads out. A queue stands in line in boarding
##   order and closes up. Two walk side by side. Panic spreads to those near
##   a runner, a moment later, and not for ever. Resting guests take seats at
##   a Picnic Area and give them up. In a storm people walk faster.
## Prints CROWDTEST PASS or the checks that failed.
## `--crowdlook` (with --demo): a wide path with parties passing, people at
## the edge watching a Triceratops, a line, and a Picnic Area in use.

var main: Node
var _fails: Array[String] = []
var _done := false


func _init(m: Node) -> void:
	main = m


func _check(what: String, ok: bool) -> void:
	if not ok:
		_fails.append(what)


static func _make(c: Vector2i, ages: Array[String]) -> Array[Visitor]:
	var party := Party.new()
	party.kind = "family" if ages.size() > 2 else "couple"
	var out: Array[Visitor] = []
	var at := Game.map.cell_center(c)
	for age in ages:
		var v := Visitor.new()
		v.setup(c, Game.next_visitor_number(), age)
		v.party = party
		party.members.append(v)
		if party.leader == null:
			party.leader = v
			v.position = at
		else:
			v.position = at + party.slot(v)
		Game.entities.add_child(v)
		Game.visitors.append(v)
		out.append(v)
	return out


## The ground used by the test and the picture: a path three cells wide and
## 24 long, running along x, with `c` in its middle row.
static func _ground() -> Vector2i:
	var c := SceneryTest.clearing(34)
	if c == ParkMap.NO_CELL:
		return c
	var cells: Array[Vector2i] = []
	for k in range(-12, 13):
		for w in range(-1, 2):
			cells.append(c + Vector2i(k, w))
	Game.map.add_paths(cells)
	return c


static func _settle(all: Array, secs: float) -> void:
	Party.sync_all()
	Crowd.flush_lines()
	var n := int(secs / 0.1)
	for i in n:
		for v: Visitor in all:
			v._place_t = 0.0
			v._present(0.1)


static func _on_path(v: Visitor) -> bool:
	return _plain(v.draw_pos.x, v.draw_pos.z)


func _process(_delta: float) -> void:
	if _done:
		return
	_done = true
	var c := _ground()
	_check("found open ground", c != ParkMap.NO_CELL)
	if c != ParkMap.NO_CELL:
		_run(c)
	print("CROWDTEST %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _run(c: Vector2i) -> void:
	var map := Game.map
	Visitor.eye = Vector3.INF
	# Lanes.
	var east := _make(c + Vector2i(-6, 0), ["Adult", "Adult", "Child"])
	var west := _make(c + Vector2i(6, 0), ["Adult"])
	for v in east:
		v.state = Visitor.S.WALK
		v.rotation.y = PI * 0.5
		v.walk_yaw = PI * 0.5
	west[0].state = Visitor.S.WALK
	west[0].rotation.y = -PI * 0.5
	west[0].walk_yaw = -PI * 0.5
	_settle(east + west, 4.0)
	# Going east (+X) the right hand is +Z.
	_check("a party going east keeps right", east[0].draw_pos.z > east[0].position.z + 0.3)
	_check("one going west keeps to the other side", west[0].draw_pos.z < west[0].position.z - 0.3)
	var paved := true
	for v in east + west:
		paved = paved and _on_path(v)
	_check("walkers stay on the paving", paved)
	var pair := _make(c + Vector2i(-9, 0), ["Adult", "Adult"])
	_check("two walk side by side", pair[0].party.slot(pair[1]) == Party.BESIDE)
	# The rail.
	var d := BuildTool.spawn_dino("triceratops", c + Vector2i(0, 9))
	var watch := _make(c + Vector2i(0, 0), ["Adult", "Adult", "Child", "Child"])
	for v in watch:
		v.state = Visitor.S.PAUSE
		v._eyed = d
	_settle(watch, 5.0)
	var up := true
	var apart := true
	for i in watch.size():
		var v := watch[i]
		up = up and v.draw_pos.z > map.cell_center(c).z + 1.2 and _on_path(v)
		for j in i:
			apart = apart and Vector2(v.draw_pos.x - watch[j].draw_pos.x, v.draw_pos.z - watch[j].draw_pos.z).length() > 0.3
	_check("watchers step to the edge nearest the animal", up)
	_check("and spread along it", apart)
	var same := true
	for v in watch:
		same = same and _rail_gd(v, watch[0]) == v._place
	_check("rail offsets match the script", same)
	_check("they face it", absf(wrapf(watch[0].draw_yaw - 0.0, -PI, PI)) < 0.5)
	# The animals move after update_eyes. Places use the new target, even
	# for a follower watching through the leader.
	GuestDraw.update_eyes()
	var old := d.position
	d.position += Vector3(3.375, 0.0, -2.25)
	watch[1]._eyed = null
	_settle(watch, 0.4)
	same = true
	for v in watch:
		same = same and _rail_gd(v, watch[0]) == v._place
	_check("rail offsets follow the animal after it moves", same)
	d.position = old
	_settle(watch, 0.4)
	_check("redrawing between ticks sees a changed target", _rail_gd(watch[1], watch[0]) == watch[1]._place)
	GuestDraw.update_eyes()
	# A line.
	var b := BuildTool.spawn_building("picnic_area", c + Vector2i(8, -3))
	var line: Array = []
	var leaders: Array[Visitor] = []
	for k in 3:
		var p := _make(c + Vector2i(8, -1), ["Adult", "Adult"])
		leaders.append(p[0])
		b.enqueue(p[0])
		for v in p:
			v.position = map.cell_center(c + Vector2i(8, -1))
			v.state = Visitor.S.QUEUE
			line.append(v)
		p[0]._goal_building = b
	_settle(line, 6.0)
	var info := _line_of(leaders[0].position)
	var dir: Vector2 = info[2]
	var ordered := true
	var spaced := true
	for i in range(1, line.size()):
		var a: Visitor = line[i - 1]
		var v: Visitor = line[i]
		var gap := Vector2(v.draw_pos.x - a.draw_pos.x, v.draw_pos.z - a.draw_pos.z)
		ordered = ordered and gap.dot(dir) > 0.4
		spaced = spaced and gap.length() > 0.5
	_check("a queue stands in line in order", ordered and spaced)
	var third: Visitor = leaders[2]
	var was := Vector2(third.draw_pos.x, third.draw_pos.z)
	b.unqueue(leaders[0])
	for v in leaders[0].party.members:
		v.state = Visitor.S.WALK
	_settle(line.slice(2), 4.0)
	_check("and closes up when the first board", (Vector2(third.draw_pos.x, third.draw_pos.z) - was).dot(dir) < -1.0)
	_check("the line matches the script after boarding", _same_line(line.slice(2)))
	b.unqueue(leaders[1])
	b.enqueue(leaders[1])
	_settle(line.slice(2), 0.4)
	_check("a party that rejoins goes to the back", _same_line(line.slice(2)))
	leaders[2].party.remove(line[5])
	line[5].party = null
	line.pop_back()
	_settle(line.slice(2), 0.4)
	_check("losing a member at the front moves the next party up", _same_line(line.slice(2)))
	b.clear_queue()
	_settle(line.slice(2), 0.4)
	_check("clearing a line releases every place", _same_line(line.slice(2)))
	# Panic.
	Crowd.reset()
	var at := map.cell_center(c + Vector2i(-10, 0))
	Crowd.alarm(at, 0)
	_check("panic takes a moment to catch on", Crowd.spooked(at + Vector3(8, 0, 0)) < 0)
	Crowd.tick(1.0)
	_check("then reaches those near", Crowd.spooked(at + Vector3(8, 0, 0)) == 0)
	_check("not those far off", Crowd.spooked(at + Vector3(20, 0, 0)) < 0)
	var calm := _make(c + Vector2i(-8, 0), ["Adult"])[0]
	calm.state = Visitor.S.WALK
	calm._think(0.5)
	_check("someone near a runner runs too", calm.state == Visitor.S.FLEE and calm.thoughts.has("escape") and calm.fear > 0.0 and calm.fear < 1.0)
	Crowd.reset()
	Crowd.alarm(at, Crowd.PANIC_HOPS)
	Crowd.tick(1.0)
	_check("the fright dies out after a few hands", Crowd.spooked(at + Vector3(4, 0, 0)) < 0)
	Crowd.tick(Crowd.PANIC_LASTS + 1.0)
	_check("and is forgotten", Crowd.alarms.is_empty())
	# Seats.
	var rest := _make(c + Vector2i(8, -1), ["Adult", "Adult", "Child"])
	var lead := rest[0]
	for v in rest:
		v.position = map.cell_center(c + Vector2i(8, -1))
		v.state = Visitor.S.USE
		v.draw_pos = v.position
		v._drawn = true
	lead._goal_building = b
	lead._use = "rest" if String(b.data.get("serves", "")) != "rest" else ""
	_settle(rest, 8.0)
	var sat := true
	var seats := {}
	for v in rest:
		sat = sat and v.pose == Person.POSE_SIT and v._seat >= 0
		seats[v._seat] = true
	_check("resting guests sit down", sat)
	_check("each on a seat of their own", seats.size() == rest.size())
	for v in rest:
		v.state = Visitor.S.WALK
	lead._goal_building = null
	_settle(rest, 0.3)
	_check("and give the seats up", rest[0]._seat < 0 and rest[0].pose != Person.POSE_SIT and b._sitter(seats.keys()[0]) == null)
	# Rain.
	var w := _make(c + Vector2i(-11, 1), ["Adult"])[0]
	w._route = [map.cell_center(c + Vector2i(11, 1))]
	w._route_version = map.graph_version
	w.state = Visitor.S.WALK
	var x0 := w.position.x
	w._move(1.0)
	var dry := w.position.x - x0
	w._hurry = true
	x0 = w.position.x
	w._move(1.0)
	_check("in a storm people hurry", w.position.x - x0 > dry * 1.15)


## --crowdlook: the same ground with people on it, to look at.
static func look() -> void:
	var c := _ground()
	if c == ParkMap.NO_CELL:
		return
	var map := Game.map
	var d := BuildTool.spawn_dino("triceratops", c + Vector2i(2, 8))
	d.hunger = 0.0
	var ages: Array = [["Adult", "Adult"], ["Adult", "Adult", "Child", "Child"], ["Adult"], ["Senior", "Senior"], ["Adult", "Child"], ["Adult", "Adult", "Adult"]]
	for k in 6:
		var typed: Array[String] = []
		typed.assign(ages[k])
		var p := _make(c + Vector2i(-6 + k * 2 if k < 4 else -5 + (k - 4) * 3, 1 if k < 4 else 0), typed)
		for v in p:
			v.state = Visitor.S.PAUSE
			v._eyed = d
		p[0]._wait = 600.0
	for k in 8:
		var typed: Array[String] = []
		typed.assign(ages[(k + 1) % 6])
		var from := c + Vector2i(-12 + (k / 2) * 3 if k % 2 == 0 else 12 - (k / 2) * 3, -1 + (k % 3))
		var p := _make(from, typed)
		p[0]._walk_route(c + Vector2i(12 if k % 2 == 0 else -12, -1 + ((k + 1) % 3)))
		p[0].state = Visitor.S.WALK
	var b := BuildTool.spawn_building("picnic_area", c + Vector2i(6, -3))
	for k in 3:
		var typed: Array[String] = []
		typed.assign(ages[k])
		var p := _make(c + Vector2i(6 + (k % 2), -1), typed)
		var lead := p[0]
		lead._goal_building = b
		lead.state = Visitor.S.WALK
		lead._arrive()
		lead._wait = 600.0
	var g := BuildTool.spawn_building("grand_garden", c + Vector2i(-14, 2))
	for k in 2:
		var typed: Array[String] = []
		typed.assign(ages[k])
		var p := _make(c + Vector2i(-10, 1), typed)
		var lead := p[0]
		lead._goal_building = g
		lead._use = "rest"
		lead.state = Visitor.S.USE
		lead._wait = 600.0
		for v in p:
			v.state = Visitor.S.USE
	print("CROWDLOOK at cell ", c)


## The previous crowd rules, kept here for exact offset comparisons.
static func _same_line(line: Array) -> bool:
	for v: Visitor in line:
		var lead := v.party.leader
		var b := lead._goal_building
		if v._firm != b.queue.has(lead) or v._place != _line_gd(v, lead):
			return false
		if v._firm:
			var dir: Vector2 = _line_of(lead.position)[2]
			if not is_equal_approx(v._face, atan2(-dir.x, -dir.y)):
				return false
		elif not is_nan(v._face):
			return false
	return true


static func _plain(x: float, z: float) -> bool:
	var map := Game.map
	var cx := floori(x / Game.CELL)
	var cz := floori(z / Game.CELL)
	if cx < 0 or cz < 0 or cx >= map.n or cz >= map.n:
		return false
	var i := cz * map.n + cx
	return map.path[i] != 0 and map.bridge[i] == 0 and map.bollard[i] == 0


static func _frac(v: Visitor, salt: int) -> float:
	return float(hash(v._n * 7919 + salt) % 1000) / 1000.0


## Watching: up to the edge of the path nearest the animal, spread along it.
static func _rail_gd(v: Visitor, lead: Visitor) -> Vector2:
	var d: Dinosaur = v._eyed
	if not is_instance_valid(d) or d.dead:
		d = lead._eyed
		if not is_instance_valid(d) or d.dead:
			return Vector2.ZERO
	var from := Vector2(lead.position.x, lead.position.z)
	var to := Vector2(d.position.x, d.position.z) - from
	var dist := to.length()
	if dist < 3.0 or dist > Visitor.WATCH_REACH or not _plain(from.x, from.y):
		return Vector2.ZERO
	to /= dist
	var edge := 0.0
	while edge < Crowd.RAIL_REACH:
		var q := from + to * (edge + 0.5)
		if not _plain(q.x, q.y):
			break
		edge += 0.5
	if edge >= Crowd.RAIL_REACH:
		edge = 0.0   # the path runs on toward it: no edge to stand at
	var n := 1
	var k := 0
	if v.party != null:
		n = v.party.size()
		k = maxi(0, v.party.members.find(v))
	var row := 1 if (v.age_group != "Child" and hash(lead._n * 131 + k) % 3 == 0) else 0
	var along := maxf(edge - Crowd.RAIL_BACK - Crowd.ROW * row, -0.6)
	var side := Vector2(-to.y, to.x)
	var own := (float(k) - float(n - 1) * 0.5) * 0.55
	var lat := own + (_frac(lead, 2) - 0.5) * 2.4
	var at := from + to * along + side * lat
	if not _plain(at.x, at.y):
		at = from + to * along + side * own
		if not _plain(at.x, at.y):
			at = from + to * along
	return at - Vector2(v.position.x, v.position.z)


## Queueing: in line in the order they will board.
static func _line_gd(v: Visitor, lead: Visitor) -> Vector2:
	# (What they queue for may have gone since they last looked: `Visitor._check_goal`.)
	var b := Game.live(lead._goal_building if lead.state == Visitor.S.QUEUE else lead._bus_from()) as Building
	if b == null:
		return Vector2.ZERO
	var qi := b.queue.find(lead)
	if qi < 0:
		return Vector2.ZERO
	var ahead := 0
	for j in qi:
		var q = b.queue[j]
		if is_instance_valid(q):
			ahead += q.party.size() if q.party != null else 1
	if v.party != null:
		ahead += maxi(0, v.party.members.find(v))
	var info := _line_of(lead.position)
	var dir: Vector2 = info[2]
	var per: int = info[4]
	var side := Vector2(-dir.y, dir.x)
	var row := mini(ahead / per, 2)
	var at: Vector2 = info[3] + dir * (float(ahead % per) * Crowd.LINE_GAP) + side * (float(row) * -0.65)
	return at - Vector2(v.position.x, v.position.z)


## Which way a building's line runs from the cell its queue stands on: along
## the path, the way it runs furthest.
static func _line_of(at: Vector3) -> Array:
	var map := Game.map
	var c := map.world_to_cell(at)
	var mid := Vector2((c.x + 0.5) * Game.CELL, (c.y + 0.5) * Game.CELL)
	var best := Vector2(1.0, 0.0)
	var most := -1
	for dir: Vector2 in [Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]:
		var run := 0
		while run < 6 and _plain(mid.x + dir.x * Game.CELL * (run + 1), mid.y + dir.y * Game.CELL * (run + 1)):
			run += 1
		if run > most:
			most = run
			best = dir
	var side := Vector2(-best.y, best.x)
	var per := maxi(3, int((most * Game.CELL + 1.4) / Crowd.LINE_GAP))
	var info := [map.changes, c, best, mid - best * 0.6 + side * 0.5, per]
	return info
