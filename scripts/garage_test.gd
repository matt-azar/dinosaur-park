extends Node
## --garagetest (with --demo; run_all gives it --speed=4): garages (Matt,
## 2026-12-13: "Give the maintenance workshop a garage that fits both trucks
## ... Currently the trucks are parking in the road", and the Ranger Station's
## jeeps the same; see Garage).
##   1. The demo's Ranger Station and Maintenance Workshop each start with
##      their two vehicles standing in their own bays, pointing in.
##   2. A fence is damaged: a truck backs straight out of its bay (its heading
##      kept, its middle never in the workshop's room), drives to the fence,
##      mends it and drives back into a bay, lined up with it at the doors.
##   3. A dinosaur falls sick: a jeep does the same from the Ranger Station.
##   4. With a fence right in front of the doors the site is refused for a
##      garage (the build tool's warning) and a truck coming home parks
##      outside.
##   5. A workshop and a station from an old save (the hidden 3 x 2 and 2 x 2
##      ones) grow into the new ones with their fronts on the same line; one
##      hemmed in by a path stays as it was.
## Coming home each must find a way into its bay (Drive.dock), not be eased in
## along the line as a last resort. `--garagelog` prints the watched
## vehicle's state twice a game-second.

const LIMIT := 9000   # frames for a vehicle's round (600 game-seconds at --speed=4)
## How far off its bay's middle a vehicle's middle may be as it goes through
## the doors (meters): the bays are about 2.5 m wide, the vehicles 2.1 and 2.2.
const DOOR_SLACK := 0.3

var main: Node
var _args := {}
var _frame := 0
var _stage := 0
var _t0 := 0
var _problems: Array[String] = []
var _shop: Building
var _station: Building
var _watch: Vehicle
var _left := false       # it has been seen out of its bay
var _out_heading := 0.0
var _at_door := INF      # its offset from the bay's middle as it crossed the doors coming home
var _worst_in := 0.0     # the most its heading turned while backing out
var _eased := false      # it had to be eased in along the line (Drive.dock's last resort)
var _backed := 0.0       # meters it backed up to find a way in
var _edge := Vector3i.ZERO
var _sick: Dinosaur


func _init(m: Node, args: Dictionary) -> void:
	main = m
	_args = args


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 20:
		_start()
		return
	if _stage == 0:
		return
	var since := _frame - _t0
	match _stage:
		1:
			_round(since, "truck")
		2:
			_round(since, "jeep")


func _fail(why: String) -> void:
	print("GARAGETEST FAIL (%s)" % why)
	get_tree().quit(1)


func _next(stage: int) -> void:
	_stage = stage
	_t0 = _frame


func _of(b: Building) -> Array[Vehicle]:
	var out: Array[Vehicle] = []
	for v in Game.staff.vehicles:
		if is_instance_valid(v) and v.home == b:
			out.append(v)
	return out


## Standing in a bay of its home, pointing in, alone in that bay.
func _in_bay(v: Vehicle) -> String:
	if not v._berthed or v._bay < 0:
		return "not in a bay (bay %d)" % v._bay
	var at := Garage.spot(v.home, v._bay)
	var off := Vector2(v.position.x - at.x, v.position.z - at.z).length()
	var turn := absf(wrapf(v.drive.heading - Garage.heading_in(v.home), -PI, PI))
	if off > 0.35 or turn > 0.12:
		return "in bay %d but %.2f m off its middle and turned %.2f" % [v._bay, off, turn]
	return ""


func _start() -> void:
	for b: Building in Game.buildings:
		if b.type == "maintenance" and _shop == null:
			_shop = b
		elif b.type == "ranger_station" and _station == null:
			_station = b
	if _shop == null or _station == null:
		_fail("the demo has no workshop or station")
		return
	for b: Building in [_shop, _station]:
		if not Garage.site_ok(b.type, b.origin, b.rot):
			_dump(b)
			_fail("the demo's %s can't be driven into" % b.type)
			return
		var crew := _of(b)
		if crew.size() != 2 or crew[0]._bay == crew[1]._bay:
			_fail("%s: %d vehicles, bays %s" % [b.type, crew.size(), crew.map(func(v: Vehicle) -> int: return v._bay)])
			return
		for v in crew:
			var why := _in_bay(v)
			if why != "":
				_fail("%s at the start: %s" % [b.type, why])
				return
	print("GARAGE 1 both crews start in their bays: workshop at %s turned %d, station at %s turned %d" % [_shop.origin, _shop.rot, _station.origin, _station.rot])
	# A road turn can still have one or several points when it reaches
	# the apron. Both cases must hand off to a fresh docking maneuver.
	for remaining: int in [3, 1, 0]:
		if not _turn_home(remaining):
			_fail("truck did not hand off its road turn to docking or a new job (%d route points)" % remaining)
			return
	print("GARAGE road turns handed off to docking and a new job released the reserved bay")
	# 2. A fence to mend: the demo's pen edge nearest the workshop.
	_edge = _near_fence(_shop.center())
	if _edge == Vector3i.ZERO:
		_fail("no fence to damage")
		return
	Game.map.damage_fence(_edge, Game.map.edge_max_hp(_edge) * 0.5)
	_watch = null
	_next(1)


## At the last chord of a swept approach. With three points, completing
## it consumes the route. With one, the truck is already close enough to dock.
func _turn_home(remaining: int) -> bool:
	var v := Vehicle.new()
	v.kind = "maintenance"
	v.home = _shop
	v._bay = 0
	v._parked = false
	var d := Drive.new(v)
	v.drive = d
	d.berth = v.home
	var at := Garage.line_up(v.home, v._bay, d.length)
	v.position = at
	for i in remaining:
		v._route.append(at + Vector3(2.0 * (remaining - i - 1), 0.0, 0.0))
	d._known = remaining
	d._last = at
	d._turn = PackedVector3Array([Vector3(at.x, d.heading, at.z)])
	d._turn_skip = remaining
	d._scan_in = 0.1
	var ready := false
	if remaining == 0:
		# The next dispatch can also supersede the entire trip home.
		v.assign({"type": "repair"})
		ready = v._bay == -1 and d.berth == null and not d._way_going()
	else:
		v._process_ranger(1.0 / 60.0)
		ready = v._docking and not v._parked and v._route.is_empty() and not d._way_going()
	d.retire()
	v.free()
	return ready


## A fence edge near `p` (the map's fence list, by cells round it).
func _near_fence(p: Vector3) -> Vector3i:
	var map := Game.map
	var c := map.world_to_cell(p)
	for r in range(6, 60):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				for e in map.cell_edges(c + Vector2i(dx, dz)):
					if map.edge_hp(e) > 0.0:
						return e
	return Vector3i.ZERO


## One vehicle's round from its bay and back.
func _round(since: int, what: String) -> void:
	var home := _shop if what == "truck" else _station
	if _watch == null:
		for v in _of(home):
			if v.has_job():
				_watch = v
				_out_heading = v.drive.heading
		if _watch == null:
			if since > 600:
				_fail("no %s took the job" % what)
			return
	var v := _watch
	var map := Game.map
	if _args.has("garagelog") and since % 30 == 0:
		var dl := Vector2.ZERO
		if v._bay >= 0:
			dl = Building.to_local_xz(home.type, home.origin, home.rot, Vector2(v.position.x, v.position.z))
		print("  t=%d %s dock %s bay %d berthed %s parked %s job %s status %s local %s heading %.2f route %d" % [since, v.cell(), v._docking, v._bay, v._berthed, v._parked, v.job.get("type", ""), v.status, dl, v.drive.heading, v._route.size()])
	if v._docking:
		_eased = _eased or v.drive._dock_eased
		_backed = maxf(_backed, v.drive._dock_backed)
	var at := map.building_at(v.cell())
	if at == home and not Garage.holds(home, v.cell()):
		_fail("the %s's middle went into the building's room at %s" % [what, v.cell()])
		return
	if at != null and at != home:
		_fail("the %s drove into a %s" % [what, at.type])
		return
	if not _left:
		if at == home or v._berthed:
			_worst_in = maxf(_worst_in, absf(wrapf(v.drive.heading - _out_heading, -PI, PI)))
		else:
			_left = true
			if _worst_in > 0.02:
				_fail("the %s turned %.2f rad backing out of its bay" % [what, _worst_in])
				return
	elif v.job.is_empty() and v._bay >= 0:
		# Coming home: where it crosses the door line.
		var door := Garage.door(home, v._bay)
		var inward := Vector2(sin(Garage.heading_in(home)), cos(Garage.heading_in(home)))
		var rel := Vector2(v.position.x - door.x, v.position.z - door.z)
		if absf(rel.dot(inward)) < 0.6 and _at_door == INF:
			_at_door = absf(rel.dot(Vector2(-inward.y, inward.x)))
		if v._berthed and v._parked:
			var why := _in_bay(v)
			if why != "":
				_fail("the %s came home: %s" % [what, why])
				return
			if _at_door == INF or _at_door > DOOR_SLACK:
				_fail("the %s came through the doors %.2f m off its bay's middle" % [what, _at_door])
				return
			if _eased:
				_fail("the %s found no way into its bay and was eased in" % what)
				return
			print("GARAGE %d the %s backed out straight (turned %.3f), did its job and drove into bay %d (%.2f m off the middle at the doors, backed %.1f m to line up) in %.0f s" % [_stage + 1, what, _worst_in, v._bay, _at_door, _backed, since / 60.0 * Game.speed])
			if what == "truck":
				_jeep_job()
			else:
				_blocked()
			return
	if since > LIMIT:
		_fail("the %s did not come home (job %s, bay %d, berthed %s, status %s, at %s)" % [what, v.job, v._bay, v._berthed, v.status, v.cell()])


func _jeep_job() -> void:
	_watch = null
	_left = false
	_at_door = INF
	_worst_in = 0.0
	_eased = false
	_backed = 0.0
	for d in Game.dinosaurs:
		if not d.dead and not d.loose and map_reach(d):
			_sick = d
			break
	if _sick == null:
		_fail("no dinosaur to treat")
		return
	_sick.sick = true
	_next(2)


func map_reach(d: Dinosaur) -> bool:
	return Game.map.vehicle_reaches(Game.map.world_to_cell(Garage.apron(_station, 0, 4.2)), d.cell())


## 4. A fence across the front of the doors: no longer a site for a garage,
## and a truck sent home parks outside.
func _blocked() -> void:
	var map := Game.map
	var line: Array[Vector3i] = []
	# One cell out from the front, all along it.
	var fronts: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]
	var f := fronts[_shop.rot % 4]
	var foot := Rect2i(_shop.origin, _shop.size)
	for z in range(foot.position.y, foot.end.y):
		for x in range(foot.position.x, foot.end.x):
			var c := Vector2i(x, z)
			if not foot.has_point(c + f):
				line.append(map.edge_between(c + f, c + f * 2))
	map.add_fences(line)
	if Garage.site_ok(_shop.type, _shop.origin, _shop.rot):
		_fail("a fence across the doors still counts as a site for a garage")
		return
	var truck := _of(_shop)[0]
	truck._parked = false
	truck._route.clear()
	truck._unberth()
	var ok := truck._head_home()
	if truck._bay >= 0:
		_fail("a truck heading home went for a bay behind a fence")
		return
	for e in line:
		map.remove_fence(e)
	print("GARAGE 4 a fence across the doors: no site for a garage, the truck parks outside (route %s)" % ok)
	_grow()


func _shop_center_cell() -> Vector2i:
	return Game.map.world_to_cell(_shop.center())


## 5. Old buildings from a version 8 save grow into the new ones.
func _grow() -> void:
	var map := Game.map
	var spots: Array[Vector2i] = []
	var c := map.world_to_cell(_station.center())
	for r in range(12, 70, 2):
		for dz in range(-r, r + 1, 2):
			for dx in range(-r, r + 1, 2):
				if maxi(absi(dx), absi(dz)) != r or spots.size() >= 3:
					continue
				var o := c + Vector2i(dx, dz)
				if _open(o - Vector2i(3, 3), Vector2i(11, 9)):
					var clash := false
					for s in spots:
						if Rect2i(s - Vector2i(3, 3), Vector2i(11, 9)).intersects(Rect2i(o - Vector2i(3, 3), Vector2i(11, 9))):
							clash = true
					if not clash:
						spots.append(o)
	if spots.size() < 3:
		_fail("no open ground for the old buildings")
		return
	var shop := BuildTool.spawn_building("maintenance_small", spots[0], 1)
	var station := BuildTool.spawn_building("ranger_station_small", spots[1], 2)
	var hemmed := BuildTool.spawn_building("maintenance_small", spots[2], 0)
	# A path all round the hemmed-in one but its front.
	var ring: Array[Vector2i] = []
	for x in range(hemmed.origin.x - 1, hemmed.origin.x + hemmed.size.x + 1):
		ring.append(Vector2i(x, hemmed.origin.y - 1))
	for z in range(hemmed.origin.y, hemmed.origin.y + hemmed.size.y):
		ring.append(Vector2i(hemmed.origin.x - 1, z))
		ring.append(Vector2i(hemmed.origin.x + hemmed.size.x, z))
	map.add_paths(ring)
	shop.revenue = 1234   # something of its own to keep
	var fronts := {}
	for b: Building in [shop, station, hemmed]:
		fronts[b] = _front_line(b)
	var grown := BuildTool.grow_buildings()
	if int(grown.get("maintenance", 0)) != 1 or int(grown.get("ranger_station", 0)) != 1:
		_fail("grown: %s" % grown)
		return
	var new_shop: Building = map.building_at(map.world_to_cell(shop.center()))
	var new_station: Building = map.building_at(map.world_to_cell(station.center()))
	if new_shop == null or new_shop.type != "maintenance" or new_station == null or new_station.type != "ranger_station":
		_fail("the old ones did not become the new ones")
		return
	if new_shop.rot != 1 or new_station.rot != 2:
		_fail("a grown one was turned")
		return
	if _front_line(new_shop) != fronts[shop] or _front_line(new_station) != fronts[station]:
		_fail("a grown one's front moved: %s -> %s, %s -> %s" % [fronts[shop], _front_line(new_shop), fronts[station], _front_line(new_station)])
		return
	if new_shop.revenue != 1234:
		_fail("the grown workshop lost its books")
		return
	if not is_instance_valid(hemmed) or hemmed.is_queued_for_deletion() or hemmed.type != "maintenance_small":
		_fail("the hemmed-in workshop was grown")
		return
	print("GARAGE 5 an old workshop and station grew in place (front lines kept), the hemmed-in one stayed")
	print("GARAGETEST PASS")
	get_tree().quit()


## The line a building's front stands on: the front cell's coordinate across it.
func _front_line(b: Building) -> int:
	var f := Building.front_cell(b.type, b.origin, b.rot)
	return f.y if b.rot % 2 == 0 else f.x


func _open(o: Vector2i, size: Vector2i) -> bool:
	var map := Game.map
	if not map.footprint_ok(o, size) or map.is_exhibit(map.region_of(o)):
		return false
	var lo := INF
	var hi := -INF
	for z in range(o.y, o.y + size.y):
		for x in range(o.x, o.x + size.x):
			var c := Vector2i(x, z)
			if map.is_road(c) or map.path[map.idx_v(c)] == 1:
				return false
			var h := Game.terrain.cell_height(c)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return hi - lo < 2.0


## The ground round a building, for a failure: # its cells, B other buildings,
## = road, : path, ~ water, t track, x not drivable, | fenced from the cell west, _ from the north.
func _dump(b: Building) -> void:
	var map := Game.map
	print("%s at %s turned %d, size %s" % [b.type, b.origin, b.rot, b.size])
	for z in range(b.origin.y - 10, b.origin.y + b.size.y + 10):
		var row := "%4d " % z
		for x in range(b.origin.x - 12, b.origin.x + b.size.x + 12):
			var c := Vector2i(x, z)
			var ch := "."
			var at := map.building_at(c)
			if at == b:
				ch = "#"
			elif at != null:
				ch = "B"
			elif map.is_water(c):
				ch = "~"
			elif map.is_road(c):
				ch = "="
			elif map.is_track(c):
				ch = "t"
			elif map.path[map.idx_v(c)] == 1:
				ch = ":"
			elif not map.is_drivable(c):
				ch = "x"
			if map.vehicle_fenced(c - Vector2i(0, 1), c):
				ch = "_" if ch == "." else ch
			if map.vehicle_fenced(c - Vector2i(1, 0), c):
				ch = "|" if ch == "." else ch
			row += ch
		print(row)
