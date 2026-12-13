class_name Crowd
## How a crowd is drawn (Matt, 2026-12-10: "authentic" crowds). The simulation
## keeps every guest on the middle line of the path cells of its route, and a
## whole waiting line on one cell. `Crowd.place` says where within reach of
## that each guest is drawn instead (`Visitor._place`, an offset from its
## simulated position that `Visitor._present` eases to): walkers keep to the
## right of however wide the path is, each party on a line of its own;
## watchers step up to the path's edge nearest the animal and spread along
## it, some in a second row; a queue for the tour, the balloon or the bus
## stands in line in the order it will board and shuffles up. Drawing only:
## nothing here feeds back into the simulation, and nothing uses the global
## RNG. The one thing that does reach the simulation is the panic that
## spreads (`alarm`, `spooked`, from `Visitor._think`).

## Seconds between one look at a guest's place and the next.
const EVERY := 0.4
const HALF := 1.0            # half a cell, meters
const ROOM_PARTY := 0.8      # a party keeps this far from the path's edge
const ROOM_ALONE := 0.4
const RAIL_REACH := 5.0      # furthest a watcher steps toward the animal
const RAIL_BACK := 0.2       # how far back from the edge the front row stands
const ROW := 0.6             # and the second row behind it
const LINE_GAP := 0.7        # between one in a line and the next
const AHEAD := 1.6           # a child runs up to twice this ahead of the party

## Panic spreads from guest to guest: someone who runs from a dinosaur sets
## off those within `PANIC_REACH` who had not seen it, and they the next,
## `PANIC_HOPS` times at most.
const PANIC_REACH := 12.0
const PANIC_HOPS := 2
const PANIC_LASTS := 5.0     # game-seconds a runner goes on alarming others
const PANIC_WAVE := 0.07     # seconds a meter: it takes a moment to catch on
const PANIC_FEAR := 0.5      # of the fright of one who saw the animal

static var clock := 0.0      # game-seconds, from ParkSim
static var alarms: Array = []    # [x, z, clock, hops]
static var _lines := {}      # building id > [changes, cell, dir, origin, per row]


static func reset() -> void:
	clock = 0.0
	alarms.clear()
	_lines.clear()


static func tick(dt: float) -> void:
	clock += dt
	while not alarms.is_empty() and clock - float(alarms[0][2]) > PANIC_LASTS:
		alarms.pop_front()


## Someone at `pos` has taken fright and run (`hops`: 0 saw the animal).
static func alarm(pos: Vector3, hops: int) -> void:
	if alarms.size() < 64:
		alarms.append([pos.x, pos.z, clock, hops])


## Whether a guest at `pos` sees people running: the hops the fright has made
## to reach here, or -1.
static func spooked(pos: Vector3) -> int:
	for a: Array in alarms:
		var hops: int = a[3]
		if hops >= PANIC_HOPS:
			continue
		var dx: float = a[0] - pos.x
		var dz: float = a[1] - pos.z
		var d2 := dx * dx + dz * dz
		if d2 < PANIC_REACH * PANIC_REACH and clock - float(a[2]) >= sqrt(d2) * PANIC_WAVE:
			return hops
	return -1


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


## Works out where `v` should be drawn: sets `_place`, `_firm` (ignore the
## push apart: it has an exact place) and `_face` (NAN: as simulated).
static func place(v: Visitor) -> void:
	v._firm = false
	v._face = NAN
	v._place = Vector2.ZERO
	var lead: Visitor = v
	if v.party != null and is_instance_valid(v.party.leader):
		lead = v.party.leader
	if v.emergency != "" or lead.emergency != "" or v.rotation.x != 0.0 or v.state != lead.state:
		return
	match lead.state:
		Visitor.S.QUEUE, Visitor.S.WAIT_BUS:
			_line(v, lead)
		Visitor.S.PAUSE:
			_rail(v, lead)
		Visitor.S.WALK, Visitor.S.LEAVE:
			_lane(v, lead)


## Walking: to the right of the path's middle, further the wider it is.
static func _lane(v: Visitor, lead: Visitor) -> void:
	# The way the route runs, not the way they are drawn turning: stepping
	# across to the lane must not change which side the lane is on.
	var yaw := lead.rotation.y
	var f := Vector2(sin(yaw), cos(yaw))
	if v != lead:
		v._place = lead._place
		if v.age_group == "Child" and lead.state == Visitor.S.WALK and _frac(v, 3) < 0.6:
			# Runs on ahead and drops back again.
			var a := AHEAD * (1.0 + sin(lead.time_in_park * 0.21 + _frac(v, 4) * TAU))
			var to := v._place + f * a
			if _plain(v.position.x + to.x, v.position.z + to.y):
				v._place = to
		return
	var p := lead.position
	if not _plain(p.x, p.z):
		return
	var right := Vector2(0.0, signf(f.x)) if absf(f.x) > absf(f.y) else Vector2(-signf(f.y), 0.0)
	var r := 0
	var l := 0
	while r < 3 and _plain(p.x + right.x * Game.CELL * (r + 1), p.z + right.y * Game.CELL * (r + 1)):
		r += 1
	while l < 3 and _plain(p.x - right.x * Game.CELL * (l + 1), p.z - right.y * Game.CELL * (l + 1)):
		l += 1
	var mid := float(r - l) * HALF
	var w := float(r + l + 1) * HALF
	var room := ROOM_PARTY if (v.party != null and v.party.size() > 1) else ROOM_ALONE
	var t := minf(mid + w * (0.15 + 0.6 * _frac(v, 1)), mid + w - room)
	v._place = right * maxf(t, mid - w + room)


## Watching: up to the edge of the path nearest the animal, spread along it.
static func _rail(v: Visitor, lead: Visitor) -> void:
	var d: Dinosaur = v._eyed
	if not is_instance_valid(d) or d.dead:
		d = lead._eyed
		if not is_instance_valid(d) or d.dead:
			return
	var from := Vector2(lead.position.x, lead.position.z)
	var to := Vector2(d.position.x, d.position.z) - from
	var dist := to.length()
	if dist < 3.0 or dist > Visitor.WATCH_REACH or not _plain(from.x, from.y):
		return
	to /= dist
	var edge := 0.0
	while edge < RAIL_REACH:
		var q := from + to * (edge + 0.5)
		if not _plain(q.x, q.y):
			break
		edge += 0.5
	if edge >= RAIL_REACH:
		edge = 0.0   # the path runs on toward it: no edge to stand at
	var n := 1
	var k := 0
	if v.party != null:
		n = v.party.size()
		k = maxi(0, v.party.members.find(v))
	var row := 1 if (v.age_group != "Child" and hash(lead._n * 131 + k) % 3 == 0) else 0
	var along := maxf(edge - RAIL_BACK - ROW * row, -0.6)
	var side := Vector2(-to.y, to.x)
	var own := (float(k) - float(n - 1) * 0.5) * 0.55
	var lat := own + (_frac(lead, 2) - 0.5) * 2.4
	var at := from + to * along + side * lat
	if not _plain(at.x, at.y):
		at = from + to * along + side * own
		if not _plain(at.x, at.y):
			at = from + to * along
	v._place = at - Vector2(v.position.x, v.position.z)


## Queueing: in line in the order they will board.
static func _line(v: Visitor, lead: Visitor) -> void:
	# (What they queue for may have gone since they last looked: `Visitor._check_goal`.)
	var b := Game.live(lead._goal_building if lead.state == Visitor.S.QUEUE else lead._bus_from()) as Building
	if b == null:
		return
	var qi := b.queue.find(lead)
	if qi < 0:
		return
	var ahead := 0
	for j in qi:
		var q = b.queue[j]
		if is_instance_valid(q):
			ahead += q.party.size() if q.party != null else 1
	if v.party != null:
		ahead += maxi(0, v.party.members.find(v))
	var info := _line_of(b, lead.position)
	var dir: Vector2 = info[2]
	var per: int = info[4]
	var side := Vector2(-dir.y, dir.x)
	var row := mini(ahead / per, 2)
	var at: Vector2 = info[3] + dir * (float(ahead % per) * LINE_GAP) + side * (float(row) * -0.65)
	v._place = at - Vector2(v.position.x, v.position.z)
	v._firm = true
	v._face = atan2(-dir.x, -dir.y)


## Which way a building's line runs from the cell its queue stands on: along
## the path, the way it runs furthest.
static func _line_of(b: Building, at: Vector3) -> Array:
	var map := Game.map
	var c := map.world_to_cell(at)
	var key := b.get_instance_id()
	var had = _lines.get(key)
	if had != null and had[0] == map.changes and had[1] == c:
		return had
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
	var per := maxi(3, int((most * Game.CELL + 1.4) / LINE_GAP))
	var info := [map.changes, c, best, mid - best * 0.6 + side * 0.5, per]
	_lines[key] = info
	return info
