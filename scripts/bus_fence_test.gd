extends Node
## --busfencetest (with --demo; run_all gives it --speed=4): no vehicle crosses
## a fence but through a gate, and a bus not even there (Matt, 2026-12-13: "Bus
## can drive through fences", then "No vehicles driving through fences
## anymore", rangers "enter/exit through" sliding gates, and "If an exhibit has
## no gate then rangers can't access them via ground vehicle").
##   1. Two bus stops about 90 cells apart with a closed fenced pen across the
##      straight way between them: neither a staff vehicle's route nor the
##      bus's runs through the pen, and the bus calls at both stops without its
##      middle ever crossing a fence or any of its body (nose, tail, corners
##      round the bends) over one (Matt, 2026-12-14, the collision pass).
##   2. The owner drives the bus, then a ranger jeep, straight at the pen's
##      fence: each stops with its nose at the fence and no part of it is ever
##      over one.
##   3. A sick dinosaur in the pen with no gate: no ranger is sent, though one
##      is idle and its treatment asked for, and Dave says to put in a gate.
##   4. A gate in the pen's fence (saved and drawn): a ranger drives in through
##      it, the gate opening before him and closing after, treats the animal
##      and comes out, never over a fence.
##   5. The owner drives the jeep through the gate: it opens for him.
##   6. A bus shut in the pen leaves through the gate (the one way out) and
##      keeps off gates again after. With the gate taken away, nothing leads in
##      and a bus shut in there is brought out to its depot.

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
## The pen's cell at the fence where the run meets it, and the gate put there.
var _inside := ParkMap.NO_CELL
var _gate := Vector3i.ZERO
var _pen := -1
var _dino: Dinosaur
var _jeep: Vehicle
var _in_pen := false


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
			_jeep_run(since)
		4:
			_no_gate(since)
		5:
			_through_gate(since)
		6:
			_owner_gate(since)
		7:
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
	# The depot on open land: --bustest's place for it was in the demo's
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
	var staff := map.vehicle_path(ia, ib)
	_s["staff_way"] = staff.size()
	_s["staff_over"] = _fences_crossed(staff, true)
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


## Fences a route crosses (`gates`: not counting a gate).
func _fences_crossed(ids: PackedInt64Array, gates := false) -> int:
	var map := Game.map
	var over := 0
	for i in range(1, ids.size()):
		var a := map.cell_of(int(ids[i - 1]))
		var b := map.cell_of(int(ids[i]))
		if map.fenced(a, b) and not (gates and map.gate_between(a, b)):
			over += 1
	return over


## Where the simulation has `v`: between ticks its node is drawn eased
## between its last two places (`Eased`) while its heading is the tick's.
func _at(v: Vehicle) -> Vector3:
	return v._ease.to if v.pilot == null and v._ease.stamp >= 0 else v.position


## Whether any of its body (nose, tail, a corner round a bend:
## Drive.body_shape) is over a fence where the simulation has it.
func _over(v: Vehicle) -> bool:
	var p := _at(v)
	return Game.map.body_fence(p.x, p.z, v.drive.heading, v.drive.body_shape(), v.drive._body_mode(false)) > 0.001


## Whether the bus's middle crossed a fence since the last frame, or any of
## its body is over one.
func _watch(v: Vehicle) -> void:
	var p := _at(v)
	if _was != Vector3.INF and v.drive._line_fenced(Vector2(_was.x, _was.z), Vector2(p.x, p.z)):
		_s["crossed"] = int(_s["crossed"]) + 1
	elif _over(v):
		_s["crossed"] = int(_s["crossed"]) + 1
	_was = p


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
			_inside = inside
			var a := map.cell_center(inside)
			var b := map.cell_center(inside - d)
			_line_at = Vector2((a.x + b.x) * 0.5, (a.z + b.z) * 0.5)
			return true
	return false


## Puts vehicle `v` at `p` (world; the run's start if omitted), facing the
## fence, and the owner at its wheel.
func _put_at_wheel(v: Vehicle, p := Vector2.INF) -> void:
	var map := Game.map
	if p == Vector2.INF:
		var c := map.cell_center(_start)
		p = Vector2(c.x, c.z)
	v.position = Vector3(p.x, map.ground_y(p.x, p.y), p.y)
	v.drive.heading = atan2(float(_dir.x), float(_dir.y))
	v.drive.halt()
	v._route.clear()
	v._ease.reset()
	var rig: CameraRig = main.rig
	if not rig.walking():
		rig.cycle_mode()
	Game.player.take_controls(v)
	v.test_input = Vector2(1, 0)


## The owner's run at the fence in vehicle `v` (stages 2 and 3): `key` keeps
## its figures. True once done.
func _run_at_fence(v: Vehicle, key: String, since: int) -> bool:
	if since == 1:
		_put_at_wheel(v)
		_s[key + "wheel"] = Game.player.driving == v
		_s[key + "over"] = 0
		_s[key + "from"] = v.position
		return false
	if v.drive.over_fence(true):
		_s[key + "over"] = int(_s[key + "over"]) + 1
	if since < 360:
		return false
	v.test_input = Vector2.ZERO
	var fwd := Vector2(sin(v.drive.heading), cos(v.drive.heading))
	var nose := Vector2(v.position.x, v.position.z) + fwd * v.drive.length * 0.5
	_s[key + "gap"] = (_line_at - nose).dot(Vector2(_dir))
	var from: Vector3 = _s[key + "from"]
	_s[key + "drove"] = Vector2(v.position.x - from.x, v.position.z - from.z).length()
	_s[key + "still"] = absf(v.drive.speed) < 0.5
	v.drive.speed = 0.0
	Game.player.leave_controls()
	return true


func _stopped(key: String) -> bool:
	return _s[key + "wheel"] and int(_s[key + "over"]) == 0 and float(_s[key + "drove"]) > 4.0 and _s[key + "still"] \
		and float(_s[key + "gap"]) >= 0.2 and float(_s[key + "gap"]) < 2.0


## 2. The owner drives the bus at the pen's fence.
func _owner_run(since: int) -> void:
	var bus := _bus()
	if since == 1 and not _pick_run():
		_fail("no clear run up to the pen's fence")
		return
	if since > 1:
		_watch(bus)   # from where it was put
	if _run_at_fence(bus, "drv_bus_", since):
		_next(3)


## 3. A ranger jeep driven the same way stops at the fence too.
func _jeep_run(since: int) -> void:
	_jeep = _ranger()
	if _jeep == null:
		_fail("no ranger jeep")
		return
	if _run_at_fence(_jeep, "drv_jeep_", since):
		_next(4)


## 4. A sick dinosaur in the pen, which has no gate: no ranger goes, Dave
## asks for a gate.
func _no_gate(since: int) -> void:
	var map := Game.map
	if since == 1:
		var c := map.nearest_walkable(_box.get_center(), 6)
		_pen = map.region_of(c)
		_dino = BuildTool.spawn_dino("edmontosaurus", c)
		Events.start_illness(_dino)
		if Game.notices.back()["minor"]:
			_fail("illness behind a fence without a gate was logged quietly")
			return
		_s["asked"] = Game.staff.request_treat(_dino)
		_s["sent"] = false
		_s["idle"] = 0
		return
	if Game.staff.ranger_for(_dino) != null:
		_s["sent"] = true
	for v in Game.staff.vehicles:
		if is_instance_valid(v) and v.kind == "ranger" and not v.has_job():
			_s["idle"] = int(_s["idle"]) + 1
			break
	if since < 600:
		return
	_s["reaches"] = Game.staff.ranger_reaches(_dino.cell())
	_s["advice"] = false
	for a in Game.manager.survey():
		if a["id"] == "gate:%d" % _dino.number:
			_s["advice"] = true
			_s["advice_title"] = a["title"]
	# The gate, where the owner drove up to the fence.
	_gate = map.edge_between(_inside - _dir, _inside)
	if not map.can_place_gate(_gate):
		_fail("can't put a gate at %s" % _gate)
		return
	map.place_gate(_gate)
	var saved: Array = map.to_dict().get("gates", [])
	_s["saved"] = saved.size()
	_s["reaches_now"] = Game.staff.ranger_reaches(_dino.cell())
	_s["through_shut"] = 0
	_s["max_open"] = 0.0
	_s["closed_after"] = false
	_jeep = null
	_in_pen = false
	_next(5)


## 5. A ranger drives in through the gate, treats the animal and comes out.
func _through_gate(since: int) -> void:
	var map := Game.map
	var g := Gates.current
	_s["max_open"] = maxf(float(_s["max_open"]), g.openness(_gate))
	if _jeep == null:
		_jeep = Game.staff.ranger_for(_dino)
		if _jeep == null:
			if since > 3000:
				_fail("no ranger sent through the gate")
			return
	_s["drawn"] = g.drawn().has(_gate) and g.drawn().has(map.edge_along(_gate, 1))
	var jp := _at(_jeep)
	if (_was != Vector3.INF and _jeep.drive._line_fenced(Vector2(_was.x, _was.z), Vector2(jp.x, jp.z), true)) or _over(_jeep):
		_s["through_shut"] = int(_s["through_shut"]) + 1
	_was = jp
	var inside := map.region_of(_jeep.cell()) == _pen
	if inside:
		_in_pen = true
	if _in_pen and not inside and g.openness(_gate) == 0.0 and not _dino.sick:
		_s["closed_after"] = true
	if not bool(_s["closed_after"]) and since < 12000:
		return
	_s["went_in"] = _in_pen
	_s["cured"] = not _dino.sick
	_s["treat_s"] = since * Game.sim_dt(1.0 / 60.0)
	_next(6)


## 6. The owner drives the jeep in through the gate: it opens for him.
func _owner_gate(since: int) -> void:
	var map := Game.map
	var g := Gates.current
	if since == 1:
		var c := map.cell_center(_inside)
		var along := Vector2(absf(float(_dir.y)), absf(float(_dir.x)))   # along the fence
		var mid := Vector2(c.x, c.z) + along * (Game.CELL * 0.5 + 0.05)
		_put_at_wheel(_jeep, mid - Vector2(_dir) * 14.0)
		_s["own_over"] = 0
		_s["own_open"] = 0.0
		return
	_s["own_open"] = maxf(float(_s["own_open"]), g.openness(_gate))
	if _jeep.drive.over_fence(true):
		_s["own_over"] = int(_s["own_over"]) + 1
	var c := map.cell_center(_inside)
	var past := (Vector2(_jeep.position.x - c.x, _jeep.position.z - c.z)).dot(Vector2(_dir))
	if past < 8.0 and since < 600:
		return
	_jeep.test_input = Vector2.ZERO
	_jeep.drive.speed = 0.0
	_s["own_in"] = map.region_of(_jeep.cell()) == _pen
	_s["own_s"] = since * Game.sim_dt(1.0 / 60.0)
	Game.player.leave_controls()
	# The bus shut in the pen: it leaves through the gate.
	var bus := _bus()
	var inside := map.nearest_walkable(_box.get_center() + Vector2i(3, 3), 6)
	var p := map.cell_center(inside)
	bus.position = Vector3(p.x, bus.position.y, p.z)
	bus.drive.halt()
	bus._ease.reset()
	_s["shut"] = map.is_exhibit(map.region_of(inside)) and map.vehicle_route(inside, _road[0], true).is_empty()
	_s["way_out"] = bus._go_to(_road[0])
	_s["by_gate"] = bus.drive.gates
	_s["bus_shut"] = 0
	_next(7)


## 7. The bus drives out through the gate; its next route keeps off gates
## again. Then the gate is taken away: nothing drives in, and a bus shut in
## the pen is brought out to its depot.
func _get_out(since: int) -> void:
	var map := Game.map
	var bus := _bus()
	var bp := _at(bus)
	if (_was != Vector3.INF and bus.drive._line_fenced(Vector2(_was.x, _was.z), Vector2(bp.x, bp.z), true)) or _over(bus):
		_s["bus_shut"] = int(_s["bus_shut"]) + 1
	_was = bp
	var out := map.region_of(bus.cell()) != _pen
	if not (out and not bus.drive.gates) and since < 3000:
		return
	var out_s := since * Game.sim_dt(1.0 / 60.0)
	map.remove_gate(_gate)
	var gone: bool = not map.is_gate(_gate) and not map.is_gate(map.edge_along(_gate, 1)) and map.to_dict().get("gates", []).is_empty()
	var closed := not map.vehicle_reaches(_dino.cell(), _road[0])
	var inside := map.nearest_walkable(_box.get_center() + Vector2i(3, 3), 6)
	var p := map.cell_center(inside)
	bus.position = Vector3(p.x, bus.position.y, p.z)
	bus.drive.halt()
	var moved := bus._go_to(_road[0]) and map.region_of(bus.cell()) != _pen and not bus.drive.gates
	var s := _s
	var ok: bool = int(s["staff_way"]) > 1 and int(s["staff_over"]) == 0 and int(s["bus_way"]) > 1 and int(s["bus_over"]) == 0 \
		and int(s["crossed"]) == 0 and int(s["called"]) == 2 and _stopped("drv_bus_") and _stopped("drv_jeep_") \
		and s["asked"] and not s["sent"] and int(s["idle"]) > 0 and not s["reaches"] and s["advice"] \
		and int(s["saved"]) == 2 and s["reaches_now"] and s["drawn"] and s["went_in"] and s["cured"] and int(s["through_shut"]) == 0 \
		and float(s["max_open"]) >= Gates.OPEN_ENOUGH and s["closed_after"] \
		and int(s["own_over"]) == 0 and float(s["own_open"]) >= Gates.OPEN_ENOUGH and s["own_in"] \
		and s["shut"] and s["way_out"] and s["by_gate"] and int(s["bus_shut"]) == 0 and out and not bus.drive.gates \
		and gone and closed and moved
	print("BUSFENCETEST %s (round: a staff vehicle's way crosses %d fences in %d cells, the bus's %d in %d, the bus called at %d of 2 stops in %.0f s, its middle or body over a fence %d times; the owner drove the bus %.1f m and stopped %s %.2f m short of the fence, frames over it %d; the jeep %.1f m, stopped %s %.2f m short, frames over %d; no gate: treatment asked %s, ranger sent %s with one idle %d frames, reaches %s, Dave's advice %s; a gate: saved %d edges, drawn %s, reaches %s, a ranger went in %s, cured it %s in %.0f s, opened to %.2f, closed after %s, crossed a fence or shut gate %d times; the owner's jeep through the gate: in %s after %.1f s, opened to %.2f, frames over %d; a bus shut in leaves %s by the gate %s, crossings %d, out %s after %.0f s and off gates again %s; gate taken away %s, pen shut again %s, a bus shut in is brought out %s)" % [
		"PASS" if ok else "FAIL", s["staff_over"], s["staff_way"], s["bus_over"], s["bus_way"], s["called"], s["round_s"], s["crossed"],
		s["drv_bus_drove"], s["drv_bus_still"], s["drv_bus_gap"], s["drv_bus_over"], s["drv_jeep_drove"], s["drv_jeep_still"], s["drv_jeep_gap"], s["drv_jeep_over"],
		s["asked"], s["sent"], s["idle"], s["reaches"], s.get("advice_title", false),
		s["saved"], s["drawn"], s["reaches_now"], s["went_in"], s["cured"], s["treat_s"], s["max_open"], s["closed_after"], s["through_shut"],
		s["own_in"], s["own_s"], s["own_open"], s["own_over"],
		s["way_out"], s["by_gate"], s["bus_shut"], out, out_s, not bus.drive.gates, gone, closed, moved])
	get_tree().quit()
