extends Node
## --busfencetest (with --demo; run_all gives it --speed=4): a bus never
## crosses a fence (Matt, 2026-12-13: "Bus can drive through fences"). Staff
## vehicles still do (the rangers use the gates).
##   1. Two bus stops about 90 cells apart with a closed fenced pen across the
##      straight way between them: a staff vehicle's route runs through the
##      pen, the bus's goes round it, and the bus calls at both stops without
##      its middle ever crossing a fence.
##   2. The owner drives the bus straight at the pen's fence: it stops with its
##      nose at the fence and no part of it is ever over one. A ranger jeep
##      driven the same way passes.
##   3. A bus found inside the pen (its depot built in an exhibit, a fence put
##      up round it, or a save from before) drives out over the fence, the
##      one way out, and keeps off fences again after.

const LIMIT := 9000   # frames for the round (600 game-seconds at --speed=4)

var main: Node
var _args := {}
var _frame := 0
var _s := {}
var _stage := 0
var _t0 := 0
var _stops: Array[Building] = []
var _road: Array[Vector2i] = []
var _box := Rect2i()
var _calls := {}
var _was := Vector3.INF
## The owner's run at the fence: where it starts, which way, the fence line.
var _start := ParkMap.NO_CELL
var _dir := Vector2i.ZERO
var _line_at := Vector2.ZERO


func _init(m: Node, args: Dictionary) -> void:
	main = m
	_args = args


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 20:
		_lay_out()
		return
	if _stage == 0:
		return
	var since := _frame - _t0
	match _stage:
		1:
			_round(since)
		2:
			_owner_run(since)
		3:
			_ranger_run(since)
		4:
			_get_out(since)


func _bus() -> Vehicle:
	for v in Game.staff.vehicles:
		if is_instance_valid(v) and v.kind == "bus":
			return v
	return null


func _ranger() -> Vehicle:
	for v in Game.staff.vehicles:
		if is_instance_valid(v) and v.kind == "ranger":
			return v
	return null


func _next(stage: int) -> void:
	_stage = stage
	_t0 = _frame
	_was = Vector3.INF


func _fail(why: String) -> void:
	print("BUSFENCETEST FAIL (%s)" % why)
	get_tree().quit()


## Stops by the entrance and 90 cells on (as --bustest lays them), and the pen.
func _lay_out() -> void:
	Game.research.unlock_all()
	var map := Game.map
	var ent := map.entrance_cell
	var near := ent
	for k in range(4, 12):
		if map.is_visitor_cell(ent + Vector2i(0, k)):
			near = ent + Vector2i(0, k)
	var a: Building = main._place_with_road("bus_stop", near, true)
	# The depot on open land: --bustest's place for it is in the demo's
	# predator pen, where its bus starts shut in (part 3 tries that).
	var spot := ParkMap.NO_CELL
	for dz in range(-10, 11, 2):
		for dx in range(-30, 31, 2):
			if spot == ParkMap.NO_CELL and _open_land(near + Vector2i(dx, dz), 6):
				spot = near + Vector2i(dx, dz)
	var depot: Building = main._place_with_road("bus_depot", spot, false) if spot != ParkMap.NO_CELL else null
	var far := ParkMap.NO_CELL
	for dz in range(0, 40, 2):
		for dx in range(-40, 41, 4):
			var o := Vector2i(ent.x + dx, ent.y + 90 + dz)
			var ok := true
			for k in 14:
				if not map.can_place_path(o + Vector2i(k, 0)) or not map.footprint_ok(o + Vector2i(k, 1), Vector2i(1, 2)):
					ok = false
					break
			if ok:
				far = o
				break
		if far != ParkMap.NO_CELL:
			break
	if a == null or depot == null or far == ParkMap.NO_CELL:
		_fail("could not lay out the stops: stop %s, depot %s, far %s" % [a != null, depot != null, far])
		return
	map.add_paths(main._line(far, far + Vector2i(13, 0)))
	var b: Building = main._place_with_road("bus_stop", far + Vector2i(2, 1), true)
	if b == null:
		_fail("no room for the far stop")
		return
	Game.staff.set_employed("bus_depot", 1)
	Game.staff._update_buses()
	_stops = [a, b]
	_road = [Game.staff.stop_road_cell(a), Game.staff.stop_road_cell(b)]
	if _road.has(ParkMap.NO_CELL):
		_fail("a stop has no road cell")
		return
	# A closed pen, 20 cells a side, across the middle of the way.
	var mid := (_road[0] + _road[1]) / 2
	_box = Rect2i(mid - Vector2i(10, 10), Vector2i(20, 20))
	var edges: Array[Vector3i] = []
	for x in range(_box.position.x, _box.end.x):
		edges.append(Vector3i(x, _box.position.y, 0))
		edges.append(Vector3i(x, _box.end.y, 0))
	for z in range(_box.position.y, _box.end.y):
		edges.append(Vector3i(_box.position.x, z, 1))
		edges.append(Vector3i(_box.end.x, z, 1))
	map.add_fences(edges)
	var ia := map.idx_v(_road[0])
	var ib := map.idx_v(_road[1])
	_s["staff_over"] = _fences_crossed(map.vehicle_path(ia, ib))
	var way := map.vehicle_path(ia, ib, true)
	_s["bus_way"] = way.size()
	_s["bus_over"] = _fences_crossed(way)
	_s["crossed"] = 0
	_next(1)


## No cell within `r` of `c` is in an exhibit.
func _open_land(c: Vector2i, r: int) -> bool:
	var map := Game.map
	for z in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var q := Vector2i(x, z)
			if not map.in_bounds(q) or map.is_exhibit(map.region_of(q)):
				return false
	return true


func _fences_crossed(ids: PackedInt64Array) -> int:
	var map := Game.map
	var over := 0
	for i in range(1, ids.size()):
		if map.fenced(map.cell_of(int(ids[i - 1])), map.cell_of(int(ids[i]))):
			over += 1
	return over


## Whether the bus's middle crossed a fence since the last frame.
func _watch(v: Vehicle) -> void:
	if _was != Vector3.INF and v.drive._line_fenced(Vector2(_was.x, _was.z), Vector2(v.position.x, v.position.z)):
		_s["crossed"] = int(_s["crossed"]) + 1
	_was = v.position


## 1. The bus's round between the two stops.
func _round(since: int) -> void:
	var bus := _bus()
	if bus == null:
		if since > 600:
			_fail("no bus")
		return
	_watch(bus)
	if bus.phase == "dwell" and bus.status.begins_with("At the stop") and is_instance_valid(bus._stop):
		_calls[bus._stop] = true
	if (_calls.has(_stops[0]) and _calls.has(_stops[1])) or since > LIMIT:
		_s["called"] = _calls.size()
		_s["round_s"] = since * Game.sim_dt(1.0 / 60.0)
		_next(2)


## The cell beside the pen to drive at its fence from: 7 cells out, with a
## clear three-cell lane to the fence. Sets `_start`, `_dir` and `_line_at`.
func _pick_run() -> bool:
	var map := Game.map
	var sides: Array = [
		[Vector2i(0, 1), _box.position.y, true],    # up to the side at low z, driving +z
		[Vector2i(0, -1), _box.end.y - 1, true],
		[Vector2i(1, 0), _box.position.x, false],
		[Vector2i(-1, 0), _box.end.x - 1, false],
	]
	for side: Array in sides:
		var d: Vector2i = side[0]
		var edge: int = side[1]
		var along_x: bool = side[2]
		var lo := (_box.position.x if along_x else _box.position.y) + 4
		var hi := (_box.end.x if along_x else _box.end.y) - 4
		for k in range(lo, hi):
			var inside := Vector2i(k, edge) if along_x else Vector2i(edge, k)
			var ok := true
			for step in range(1, 10):
				for w in range(-1, 2):
					var c := inside - d * step + (Vector2i(w, 0) if along_x else Vector2i(0, w))
					if not map.is_drivable(c) or map.building_at(c) != null:
						ok = false
			# And room inside for the jeep that passes.
			for step in range(0, 6):
				if not map.is_drivable(inside + d * step):
					ok = false
			if not ok:
				continue
			_start = inside - d * 7
			_dir = d
			var a := map.cell_center(inside)
			var b := map.cell_center(inside - d)
			_line_at = Vector2((a.x + b.x) * 0.5, (a.z + b.z) * 0.5)
			return true
	return false


## Puts vehicle `v` at the start of the run, facing the fence, and the owner at its wheel.
func _put_at_wheel(v: Vehicle) -> void:
	var map := Game.map
	var p := map.cell_center(_start)
	v.position = Vector3(p.x, v.position.y, p.z)
	v.drive.heading = atan2(float(_dir.x), float(_dir.y))
	v.drive.halt()
	v._route.clear()
	var rig: CameraRig = main.rig
	if not rig.walking():
		rig.cycle_mode()
	Game.player.take_controls(v)
	v.test_input = Vector2(1, 0)


## 2. The owner drives the bus at the pen's fence.
func _owner_run(since: int) -> void:
	var bus := _bus()
	if since == 1:
		if not _pick_run():
			_fail("no clear run up to the pen's fence")
			return
		_put_at_wheel(bus)
		_s["at_wheel"] = Game.player.driving == bus
		_s["over"] = 0
		_s["from"] = bus.position
		return
	_watch(bus)
	if bus.drive._fence_hits(bus.position.x, bus.position.z, bus.drive.heading) > 0:
		_s["over"] = int(_s["over"]) + 1
	if since < 360:
		return
	bus.test_input = Vector2.ZERO
	var fwd := Vector2(sin(bus.drive.heading), cos(bus.drive.heading))
	var nose := Vector2(bus.position.x, bus.position.z) + fwd * bus.drive.length * 0.5
	_s["gap"] = (_line_at - nose).dot(Vector2(_dir))
	var from: Vector3 = _s["from"]
	_s["drove"] = Vector2(bus.position.x - from.x, bus.position.z - from.z).length()
	_s["still"] = absf(bus.drive.speed) < 0.5
	Game.player.leave_controls()
	_next(3)


## 2b. A ranger jeep driven the same way goes through (the gates); 3. a bus
## inside the pen gets out.
func _ranger_run(since: int) -> void:
	var map := Game.map
	var jeep := _ranger()
	if jeep == null:
		_s["ranger_through"] = false
	elif since == 1:
		_put_at_wheel(jeep)
		_s["jeep_from"] = jeep.position
		return
	elif since < 300:
		return
	else:
		jeep.test_input = Vector2.ZERO
		var from: Vector3 = _s["jeep_from"]
		_s["ranger_through"] = jeep.drive._line_fenced(Vector2(from.x, from.z), Vector2(jeep.position.x, jeep.position.z))
		jeep.drive.speed = 0.0
		Game.player.leave_controls()
	# The bus shut in the pen: it gets out.
	var bus := _bus()
	var inside := map.nearest_walkable(_box.get_center(), 6)
	var p := map.cell_center(inside)
	bus.position = Vector3(p.x, bus.position.y, p.z)
	bus.drive.halt()
	_s["shut"] = map.is_exhibit(map.region_of(inside)) and map.vehicle_route(inside, _road[0], true).is_empty()
	_s["way_out"] = bus._go_to(_road[0])
	_s["over_fence"] = not bus.drive.fences
	_next(4)


## 3. The bus drives out of the pen; its next route keeps off fences again.
func _get_out(since: int) -> void:
	var map := Game.map
	var bus := _bus()
	var out := not map.is_exhibit(map.region_of(bus.cell()))
	if not (out and bus.drive.fences) and since < 3000:
		return
	var s := _s
	var ok: bool = int(s["staff_over"]) > 0 and int(s["bus_way"]) > 1 and int(s["bus_over"]) == 0 and int(s["crossed"]) == 0 and int(s["called"]) == 2 \
		and s["at_wheel"] and int(s["over"]) == 0 and float(s["drove"]) > 4.0 and s["still"] and float(s["gap"]) >= 0.2 and float(s["gap"]) < 2.0 \
		and s["ranger_through"] and s["shut"] and s["way_out"] and s["over_fence"] and out and bus.drive.fences
	print("BUSFENCETEST %s (a staff vehicle's way crosses %d fences, the bus's %d in %d cells; the bus called at %d of 2 stops in %.0f s, its middle over a fence %d times; at the owner's wheel %s, drove %.1f m at the fence and stopped %s with its nose %.2f m short of it, frames with part of it over a fence %d; a ranger jeep goes through %s; a bus shut in the pen %s finds a way out over the fence %s %s, out %s and keeping off fences again %s after %.0f s)" % [
		"PASS" if ok else "FAIL", s["staff_over"], s["bus_over"], s["bus_way"], s["called"], s["round_s"], s["crossed"], s["at_wheel"], s["drove"], s["still"], s["gap"], s["over"],
		s["ranger_through"], s["shut"], s["way_out"], s["over_fence"], out, bus.drive.fences, since * Game.sim_dt(1.0 / 60.0)])
	get_tree().quit()
