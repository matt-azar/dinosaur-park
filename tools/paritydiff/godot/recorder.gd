extends Node
## Read-only scenario recorder for Godot 0.3.1 (tools/paritydiff/godot.py).
## Reads configuration from environment variables:
##   PARITYDIFF_SCENARIO  path to scenario JSON (optional in passive invariance mode)
##   PARITYDIFF_OUT       path to output TSV file
##   PARITYDIFF_PASSIVE   "1" to attach without modifying state or quitting

var _scenario: Dictionary = {}
var _out: FileAccess
var _passive := false
var _start_tick := 0
var _end_tick := -1
var _every_ticks := 15
var _warmup_ticks := 0
var _ops: Array = []
var _op_idx := 0
var _metrics: Array = []
var _started := false
var _finished := false
var _deaths_seen := 0
var _kills_seen := 0
var _births_seen := 0
var _last_day := -1
var _litter_cell := Vector2i(-1, -1)
var _litter_placed := 0.0
var _litter_cleaner: Cleaner = null
var _companion_party: Party = null
var _companion_members: Array = []
var _companion_building: Building = null
var _companion_tick := -1
var _companion_emitted := false
var _cases_done := false
var _prev_died_total := 0
var _prev_kills_total := 0
var _prev_born_total := 0


func _ready() -> void:
	process_priority = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_passive = OS.get_environment("PARITYDIFF_PASSIVE") == "1"
	if _passive:
		return
	var scen_path := OS.get_environment("PARITYDIFF_SCENARIO")
	var out_path := OS.get_environment("PARITYDIFF_OUT")
	if scen_path == "" or out_path == "":
		push_error("paritydiff: PARITYDIFF_SCENARIO and PARITYDIFF_OUT required")
		get_tree().quit(2)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(scen_path))
	if not (parsed is Dictionary):
		push_error("paritydiff: invalid scenario JSON: " + scen_path)
		get_tree().quit(2)
		return
	_scenario = parsed
	_out = FileAccess.open(out_path, FileAccess.WRITE)
	if _out == null:
		push_error("paritydiff: cannot open output: " + out_path)
		get_tree().quit(2)
		return
	_out.store_line("t\tkind\tname\tvalue\tfields")


func _emit(t_sec: float, kind: String, mname: String, value: Variant, fields := "") -> void:
	if _out == null:
		return
	_out.store_line("%.4f\t%s\t%s\t%s\t%s" % [t_sec, kind, mname, str(value), fields])


func _main() -> Node:
	return get_parent()


func _process(_delta: float) -> void:
	if _passive or _finished:
		return
	if not _started:
		_started = true
		_start_tick = Sim.tick
		_warmup_ticks = int(round(float(_scenario.get("warmup", 0.0)) * 15.0))
		_end_tick = _start_tick + _warmup_ticks + int(round(float(_scenario.get("seconds", 0.0)) * 15.0))
		_every_ticks = maxi(1, int(round(float(_scenario.get("every", 1.0)) * 15.0)))
		_metrics = _scenario.get("metrics", [])
		_ops = _scenario.get("ops", []).duplicate()
		_ops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("at", 0.0)) < float(b.get("at", 0.0)))
		if bool(_scenario.get("restart_transients", false)):
			_restart_transients()
		_last_day = Game.day
		_sync_reserve_counters()
		_run_due_ops(0)
		if _scenario.has("export_park"):
			_export_park(String(_scenario["export_park"]))
			_finish()
			return
		if _scenario.get("cases", []).size() > 0:
			_run_cases()
			_finish()
			return
		if float(_scenario.get("seconds", 0.0)) <= 0.0:
			_sample_metrics(0.0)
			_finish()
			return

	var rel_tick := Sim.tick - _start_tick
	_poll_events()
	_run_due_ops(rel_tick)
	if _companion_party != null and not _companion_emitted and Sim.tick >= _companion_tick + 1:
		_emit_companion_metrics(rel_tick / 15.0)
	if rel_tick >= _warmup_ticks and (rel_tick - _warmup_ticks) % _every_ticks == 0:
		_sample_metrics(rel_tick / 15.0)
	if Sim.tick >= _end_tick:
		_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	if _out != null:
		_out.flush()
		_out.close()
		_out = null
	print("PARITYDIFF DONE id=%s tick=%d" % [String(_scenario.get("id", "unknown")), Sim.tick])
	get_tree().quit(0)


func _restart_transients() -> void:
	# Mirror offline importer semantics: clear guests and reset transient state.
	for v in Game.visitors.duplicate():
		if is_instance_valid(v):
			v.queue_free()
	Game.visitors.clear()
	Game.finance_today.clear()
	Game.finance_yesterday.clear()
	Game.history.clear()
	Game.peak_today = 0
	var map := Game.map
	if map != null:
		for i in map.fence_h.size():
			if map.fence_h[i] > 0.0 and map.fence_h[i] < 1.0:
				map.fence_h[i] = 1.0
		for i in map.fence_v.size():
			if map.fence_v[i] > 0.0 and map.fence_v[i] < 1.0:
				map.fence_v[i] = 1.0
	if Game.staff != null:
		for c in Game.staff.cleaners:
			if is_instance_valid(c):
				c.target = ParkMap.NO_CELL
				c._sweeping = 0.0
				c._route.clear()
				c._start_at_home()


func _export_park(dest: String) -> void:
	Sim.settle()
	var data := SaveSystem.collect()
	data["name"] = String(_scenario.get("id", "parity"))
	data["saved_at"] = 1700000000
	data["park_slot"] = "parity"
	var top := {
		"name": data["name"], "summary": data["summary"], "saved_at": 1700000000,
		"version": SaveSystem.VERSION, "park": SaveSystem.park_id, "cells": data["cells"],
	}
	var f := FileAccess.open(dest, FileAccess.WRITE)
	if f == null:
		push_error("paritydiff: cannot write park export: " + dest)
		get_tree().quit(2)
		return
	f.store_string(SaveSystem._text(top, data))
	f.close()
	print("PARITYDIFF EXPORTED %s version=%d day=%d buildings=%d dinos=%d" % [
		dest, int(data["version"]), int(data["game"]["day"]), data["buildings"].size(), data["dinosaurs"].size()])


func _sum_dict(d: Dictionary) -> int:
	var total := 0
	for k in d:
		total += int(d[k])
	return total


func _sync_reserve_counters() -> void:
	if Game.wildlife != null:
		_prev_born_total = int(Game.wildlife.born_today)
		_prev_died_total = _sum_dict(Game.wildlife.died_today)
		_prev_kills_total = _sum_dict(Game.wildlife.kills_today)


func _poll_events() -> void:
	if Game.wildlife == null:
		return
	if Game.day != _last_day:
		_last_day = Game.day
		_sync_reserve_counters()
		return
	var b := int(Game.wildlife.born_today)
	var d := _sum_dict(Game.wildlife.died_today)
	var k := _sum_dict(Game.wildlife.kills_today)
	if b > _prev_born_total:
		_births_seen += b - _prev_born_total
		_prev_born_total = b
	if d > _prev_died_total:
		_deaths_seen += d - _prev_died_total
		_prev_died_total = d
	if k > _prev_kills_total:
		_kills_seen += k - _prev_kills_total
		_prev_kills_total = k


func _sample_metrics(t_sec: float) -> void:
	var fin := Game.finance_today
	var tot := Game.finance_totals(fin)
	for m in _metrics:
		match m:
			"park.cash":
				_emit(t_sec, "sample", m, Game.money)
			"park.day":
				_emit(t_sec, "sample", m, Game.day)
			"park.guests":
				_emit(t_sec, "sample", m, Game.visitors.size())
			"park.visitors_total":
				_emit(t_sec, "sample", m, Game.visitors_total)
			"park.dinosaurs", "reserve.dinosaurs":
				var n := 0
				for d in Game.dinosaurs:
					if is_instance_valid(d) and not d.dead:
						n += 1
				_emit(t_sec, "sample", m, n)
			"reserve.herbivores":
				var n := 0
				for d in Game.dinosaurs:
					if is_instance_valid(d) and not d.dead and not d.carnivore:
						n += 1
				_emit(t_sec, "sample", m, n)
			"reserve.carnivores":
				var n := 0
				for d in Game.dinosaurs:
					if is_instance_valid(d) and not d.dead and d.carnivore:
						n += 1
				_emit(t_sec, "sample", m, n)
			"park.livestock", "reserve.livestock":
				var n := 0
				if Game.livestock != null:
					n = Game.livestock.count()
				_emit(t_sec, "sample", m, n)
			"reserve.carcasses":
				var n := 0
				for d in Game.dinosaurs:
					if is_instance_valid(d) and d.dead:
						n += 1
				_emit(t_sec, "sample", m, n)
			"reserve.day":
				_emit(t_sec, "sample", m, Game.day)
			"reserve.births":
				_emit(t_sec, "sample", m, _births_seen)
			"reserve.deaths":
				_emit(t_sec, "sample", m, _deaths_seen)
			"reserve.kills":
				_emit(t_sec, "sample", m, _kills_seen)
			"park.rating":
				_emit(t_sec, "sample", m, "%.4f" % Game.rating)
			"park.fin_tickets":
				_emit(t_sec, "sample", m, int(fin.get("Tickets", 0)))
			"park.fin_food":
				_emit(t_sec, "sample", m, int(fin.get("Food & drink", 0)))
			"park.fin_hotel":
				_emit(t_sec, "sample", m, int(fin.get("Resort", 0)))
			"park.fin_souvenirs":
				_emit(t_sec, "sample", m, int(fin.get("Souvenirs", 0)))
			"park.fin_rides":
				_emit(t_sec, "sample", m, int(fin.get("Tours", 0)))
			"park.fin_upkeep":
				_emit(t_sec, "sample", m, int(fin.get("Upkeep", 0)) + int(fin.get("Salaries", 0)))
			"park.fin_profit":
				_emit(t_sec, "sample", m, tot.x + tot.y)
			"park.litter_tiles":
				_emit(t_sec, "sample", m, Game.map.littered(0.05).size())
			"park.litter_total":
				var s := 0.0
				for v in Game.map.litter:
					s += v
				_emit(t_sec, "sample", m, "%.4f" % s)
			"litter.amount", "litter.remaining":
				var amt := Game.map.litter[Game.map.idx_v(_litter_cell)] if _litter_cell.x >= 0 else 0.0
				_emit(t_sec, "sample", m, "%.4f" % amt)
			"litter.swept":
				var rem := Game.map.litter[Game.map.idx_v(_litter_cell)] if _litter_cell.x >= 0 else 0.0
				_emit(t_sec, "sample", m, "%.4f" % maxf(0.0, _litter_placed - rem))


func _run_due_ops(rel_tick: int) -> void:
	while _op_idx < _ops.size():
		var op: Dictionary = _ops[_op_idx]
		if int(round(float(op.get("at", 0.0)) * 15.0)) > rel_tick:
			break
		_op_idx += 1
		_exec_op(op, rel_tick / 15.0)


func _exec_op(op: Dictionary, t_sec: float) -> void:
	var kind := String(op.get("op", ""))
	if kind == "place_litter":
		_op_place_litter(op)
	elif kind == "stage_partial_meal":
		_op_stage_partial_meal(op, t_sec)
	elif kind == "probe_grade_brushes":
		_op_probe_grade_brushes()
	elif kind == "setup_lab":
		_op_setup_lab()
	elif kind == "probe_economy":
		_op_probe_economy()
	elif kind == "probe_staff_fleet":
		_op_probe_staff_fleet()
	elif kind == "probe_rating_cases":
		_op_probe_rating_cases()
	elif kind == "probe_research":
		_op_probe_research()
	elif kind == "open":
		Game.closed = not bool(op.get("value", true))
	elif kind == "price":
		if op.has("entrance"):
			Game.entrance_fee = int(op["entrance"])
	elif kind == "grant":
		Game.money += int(op.get("amount", 0))
	elif kind == "build":
		var btype := String(op["type"])
		var x := int(op["x"])
		var z := int(op["z"])
		var r := int(op.get("turn", 0))
		BuildTool.spawn_building(btype, Vector2i(x, z), r)
	else:
		push_error("paritydiff: unsupported op: " + kind)
		get_tree().quit(2)


func _run_cases() -> void:
	for c in _scenario.get("cases", []):
		_exec_op(c, 0.0)


func _op_place_litter(op: Dictionary) -> void:
	var amount := float(op.get("amount", 3.0))
	var map := Game.map
	var cell := Vector2i(-1, -1)
	if op.has("x") and op.has("z"):
		cell = Vector2i(int(op["x"]), int(op["z"]))
	elif Game.staff != null:
		for c in Game.staff.cleaners:
			if not is_instance_valid(c):
				continue
			var pos := map.world_to_cell(c.position)
			if map.in_bounds(pos) and map.path[map.idx_v(pos)] == 1:
				cell = pos
				_litter_cleaner = c
				break
			var near: Vector2i = map.nearest_path(pos)
			if near.x >= 0:
				cell = near
				_litter_cleaner = c
				break
	if cell.x < 0:
		push_error("paritydiff: no cleaner path cell for place_litter")
		get_tree().quit(2)
		return
	var zeros := PackedFloat32Array()
	zeros.resize(map.n * map.n)
	map.set_litter(zeros)
	map.add_litter(cell, amount)
	_litter_cell = cell
	_litter_placed = amount
	if _litter_cleaner != null:
		_litter_cleaner.position = map.cell_center(cell)
		_litter_cleaner._route.clear()
		_litter_cleaner.target = ParkMap.NO_CELL
		_litter_cleaner._sweeping = 0.0
		_litter_cleaner._think = 0.0
	if Game.staff != null:
		Game.staff._littered_at = -1000


func _op_stage_partial_meal(_op: Dictionary, t_sec: float) -> void:
	var b: Building = null
	for row in Game.buildings:
		if row.type == "restaurant" and not row.broken:
			b = row
			break
	if b == null:
		push_error("paritydiff: no restaurant for stage_partial_meal")
		get_tree().quit(2)
		return
	var door := Building.front_cell(b.type, b.origin, b.rot)
	var door_pos := Game.map.cell_center(door)
	var party := Party.new()
	party.kind = "family"
	party.surname = "Parity"
	var ages := ["Adult", "Adult", "Child", "Child"]
	var hungers := [0.9, 0.0, 0.9, 0.0]
	for i in 4:
		var v := Visitor.new()
		v.setup(door, Game.next_visitor_number(), ages[i], "Parity", "Tourist", "m" if i % 2 == 0 else "f")
		v.party = party
		party.members.append(v)
		if i == 0:
			party.leader = v
			v.cash = 5000
			v.budget = 5000
		else:
			v.cash = 0
			v.budget = 0
		v.hunger = hungers[i]
		v.thirst = 0.0
		v.bladder = 0.0
		v.energy = 1.0
		v.happiness = 1.0
		v.position = door_pos
		Game.entities.add_child(v)
		Game.visitors.append(v)
	var lead := party.leader
	lead._goal_building = b
	lead._use = "meal"
	lead.state = Visitor.S.USE
	lead._wait = 12.0
	var ok := lead._begin_service(b, "meal")
	if not ok:
		push_error("paritydiff: _begin_service failed")
		get_tree().quit(2)
		return
	# Followers update their own hidden flag inside _follow (as in guest_tests.gd:2059).
	for f in party.followers():
		f._follow(0.1)
	_companion_party = party
	_companion_members = lead._service_party.duplicate()
	_companion_building = b
	_companion_tick = Sim.tick
	_emit_companion_metrics(t_sec)


func _emit_companion_metrics(t_sec: float) -> void:
	_companion_emitted = true
	var served_n := _companion_members.size()
	var visible_out := 0
	var hidden_in := 0
	for m in _companion_party.members:
		if m.hidden:
			hidden_in += 1
		else:
			visible_out += 1
	_emit(t_sec, "case", "companion.served_count", served_n, "venue=restaurant")
	_emit(t_sec, "case", "companion.visible_outside", visible_out, "venue=restaurant")
	_emit(t_sec, "case", "companion.hidden_inside", hidden_in, "venue=restaurant")


func _op_setup_lab() -> void:
	var m := _main()
	var map: ParkMap = m.map
	var cx := Game.map_cells / 2
	# Ensure park_hq, a bollard spur, a footbridge cell, and a grown goat exist on the lab park.
	var has_hq := false
	for b in Game.buildings:
		if b.type == "park_hq":
			has_hq = true
			break
	if not has_hq:
		m._place_near("park_hq", Vector2i(cx + 8, 46), 16)
	# Short path spur with an employees-only bollard east of the main path.
	var spur := Vector2i(cx + 1, 24)
	if map.path[map.idx_v(spur)] == 0:
		map.add_paths([spur])
	map.add_bollard(spur)
	# Footbridge cell on an open non-water path tile near the guest street.
	var br := Vector2i(cx + 1, 25)
	if map.path[map.idx_v(br)] == 0:
		map.add_paths([br])
	map.bridge[map.idx_v(br)] = 1
	map.touch()
	map.ensure_regions()
	if Game.livestock != null and Game.livestock.count() == 0:
		var spot := map.nearest_walkable(Vector2i(cx - 10, 22))
		Game.livestock.release_grown("goat", spot)
	# --demo calls unlock_all() without populating genome fractions; fill them so import-park validates studied embryologies.
	if Game.research != null:
		for sp: String in Game.SPECIES:
			Game.research.genome[sp] = 1.0


func _op_probe_grade_brushes() -> void:
	var m := _main()
	var terrain: Terrain = m.terrain
	var map: ParkMap = m.map
	var bt: BuildTool = m.build_tool
	Game.money = 5000000
	for gx in range(29, 96):
		for gz in range(22, 71):
			map.remove_tree(Vector2i(gx, gz))
	terrain.set_rect_height(Vector2i(32, 27), Vector2i(61, 41), 2.0)
	# 1. All 11 brush sizes (0..10)
	bt.set_tool("raise")
	for step in 11:
		bt.terrain_size = step
		_emit(0.0, "case", "terrain.brush_cost", bt.brush_cost(), "size=%d" % step)
	# 2. 4 modes x vertex & cell center at size 2 on a 2.0 m plateau
	var center := Vector2(45, 38)
	for at in [center, center + Vector2(0.5, 0.5)]:
		var kind_tag := "vertex" if at == center else "center"
		for mode in ["raise", "lower", "flatten", "pond"]:
			terrain.set_rect_height(Vector2i(35, 28), Vector2i(23, 23), 2.0)
			bt.set_tool(mode)
			bt._hover_valid = true
			bt._hover_point = Vector3(at.x * Game.CELL, 2.0, at.y * Game.CELL)
			bt._flatten_target = 1.0
			bt.terrain_size = 2
			bt._apply_brush()
			var zmode: String = "level" if mode == "flatten" else mode
			_emit(0.0, "case", "terrain.vertex_h", "%.5f" % terrain.vh(45, 38), "at=%s,mode=%s" % [kind_tag, zmode])
			_emit(0.0, "case", "terrain.edge_h", "%.5f" % terrain.vh(47, 38), "at=%s,mode=%s" % [kind_tag, zmode])
	# 3. Sub-3mm flatten threshold
	terrain.set_rect_height(Vector2i(35, 28), Vector2i(23, 23), 2.0)
	bt.set_tool("flatten")
	bt._hover_valid = true
	bt._hover_point = Vector3(45 * Game.CELL, 2.0, 38 * Game.CELL)
	bt._flatten_target = 1.998
	bt.terrain_size = 2
	var cash := Game.money
	bt._apply_brush()
	_emit(0.0, "case", "terrain.sub3mm_moved", 1 if (cash - Game.money) > 0 else 0, "target=1.998")
	# 4. 8-stroke ponding on cells occupied by dino, goat, guest, deck
	bt.set_tool("pond")
	bt.terrain_size = 5
	var names := ["dino", "goat", "guest", "deck"]
	for row in 4:
		var c := Vector2i(39 + row * 14, 57)
		terrain.set_rect_height(c - Vector2i(6, 6), Vector2i(12, 12), 2.0)
		match row:
			0:
				BuildTool.spawn_dino("edmontosaurus", c)
			1:
				Game.livestock.release_grown("goat", c)
			2:
				var v := Visitor.new()
				v.setup(c, Game.next_visitor_number(), "Adult")
				Game.entities.add_child(v)
				Game.visitors.append(v)
				v.position = map.cell_center(c)
				v.state = Visitor.S.WALK
				v.plan = "stroll"
			3:
				map.bridge[map.idx_v(c)] = 1
				map.touch()
		var locked := map.is_vertex_locked(c.x, c.y)
		bt._hover_point = map.cell_center(c)
		for _s in 8:
			bt._hover_valid = true
			bt._apply_brush()
		_emit(0.0, "case", "terrain.pond_locked", 1 if locked else 0, "occupant=%s" % names[row])
		_emit(0.0, "case", "terrain.pond_wet", 1 if map.is_water(c) else 0, "occupant=%s" % names[row])
		_emit(0.0, "case", "terrain.pond_h", "%.5f" % terrain.cell_height(c), "occupant=%s" % names[row])
		_emit(0.0, "case", "terrain.pond_near_h", "%.5f" % terrain.cell_height(c + Vector2i(2, 0)), "occupant=%s" % names[row])


func _op_probe_economy() -> void:
	for exc in [0.0, 0.5, 1.0]:
		for tour in [false, true]:
			var tf := 1 if tour else 0
			_emit(0.0, "case", "economy.felt_worth", "%.4f" % Game.felt_worth(exc, tour), "exc=%.1f,tour=%d" % [exc, tf])
			for paid in [150, 300, 600, 900]:
				_emit(0.0, "case", "economy.ticket_value", "%.6f" % Game.ticket_value(exc, tour, float(paid)), "exc=%.1f,paid=%d,tour=%d" % [exc, paid, tf])
	var prev_fee := Game.entrance_fee
	for fee in [300, 450]:
		Game.entrance_fee = fee
		for age in ["Child", "Adult", "Senior"]:
			_emit(0.0, "case", "economy.ticket_for", Game.ticket_for(age), "age=%s,fee=%d" % [age.to_lower(), fee])
	Game.entrance_fee = prev_fee


func _op_probe_staff_fleet() -> void:
	var upkeep := Game.alive_dinosaurs() * Game.DINO_UPKEEP
	var salaries := 0
	var bld_count := 0
	for b in Game.buildings:
		bld_count += 1
		upkeep += b.daily_upkeep()
		if Game.staff == null or not Game.staff.pays(b):
			salaries += int(b.data.get("salaries", 0))
	var employees := 0
	if Game.staff != null:
		salaries += Game.staff.payroll()
		for k in Game.staff.kinds():
			employees += Game.staff.employed(k)
	_emit(0.0, "case", "staff.buildings", bld_count)
	_emit(0.0, "case", "staff.employees", employees)
	_emit(0.0, "case", "staff.bill_upkeep", upkeep)
	_emit(0.0, "case", "staff.bill_salaries", salaries)
	for kind in ["ranger", "maintenance", "tour", "bus", "helicopter"]:
		var n := 0
		if kind == "helicopter":
			n = Game.medical.helis.size() if Game.medical != null else 0
		elif Game.staff != null:
			n = Game.staff.count(kind)
		_emit(0.0, "case", "vehicles.fleet", n, "kind=%s" % kind)
	var lines := 0
	if Game.staff != null and Game.staff.bus != null:
		lines = Game.staff.bus.lines.size()
	_emit(0.0, "case", "vehicles.bus_lines", lines)


func _make_probe_visitor(exc: float, tour: bool, paid: int, hunger: float, thirst: float, bladder: float, energy: float, dirt: float, soaked: float, crowd: float, saw_dead: bool, no_help: bool, museum: bool, saw_death: bool) -> Visitor:
	var v := Visitor.new()
	v.setup(Game.map.entrance_cell, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(v)
	v.taste = "learner"
	v.excitement = exc
	v.rode_tour = tour
	if tour:
		v.amenity = 0.05
	v.spent["Ticket"] = paid
	v.time_in_park = 60.0
	v.dirt = dirt
	v._soaked = soaked
	v._saw_dead = saw_dead
	v._no_help = no_help
	v._visited_museum = museum
	if saw_death:
		v.thoughts["death"] = true
	var prev_crowd := Game.crowding
	Game.crowding = crowd
	GuestDraw.set_f(v._gid, GuestDraw.HUNGER, hunger)
	GuestDraw.set_f(v._gid, GuestDraw.THIRST, thirst)
	GuestDraw.set_f(v._gid, GuestDraw.BLADDER, bladder)
	GuestDraw.set_f(v._gid, GuestDraw.ENERGY, energy)
	v._update_happiness()
	Game.crowding = prev_crowd
	return v


func _op_probe_rating_cases() -> void:
	var specs := [
		["baseline", 0.0, false, 300, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, false, false, false, false],
		["happy_dinos", 1.0, true, 300, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, false, false, false, false],
		["hungry_thirsty", 0.5, false, 300, 0.9, 0.9, 0.0, 1.0, 0.0, 0.0, 0.0, false, false, false, false],
		["dirty_crowd", 0.5, false, 300, 0.0, 0.0, 0.0, 1.0, 0.8, 0.0, 4.0, false, false, false, false],
		["storm_soaked", 0.5, false, 300, 0.0, 0.0, 0.0, 1.0, 0.0, 15.0, 0.0, false, false, false, false],
		["saw_dead", 0.5, false, 300, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, true, false, false, false],
		["no_help", 0.5, false, 300, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, false, true, false, false],
		["overpriced", 0.5, false, 900, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, false, false, false, false],
	]
	for sp in specs:
		var v := _make_probe_visitor(sp[1], sp[2], sp[3], sp[4], sp[5], sp[6], sp[7], sp[8], sp[9], sp[10], sp[11], sp[12], sp[13], sp[14])
		_emit(0.0, "case", "rating.score", "%.6f" % v.happiness, "case=%s" % sp[0])
		v.queue_free()
	# Bug #9 probe: visit museum at exc=0.6 (1 species seen -> cap=0.66), then apply watch clamp as visitor.gd:1355 does.
	var vm := _make_probe_visitor(0.6, false, 300, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, false, false, true, false)
	vm.thoughts["saw:edmontosaurus"] = true
	vm.excitement = minf(1.2, vm.excitement + 0.25)
	var cap := vm.excitement_cap()
	vm.excitement = minf(cap, vm.excitement + 0.01 * maxf(0.0, 1.0 - vm.excitement / cap))
	_emit(0.0, "case", "rating.museum_exc", "%.6f" % vm.excitement, "species=1")
	vm.queue_free()
	var clinics := 0
	for b in Game.buildings:
		if String(b.data.get("kind", "")) == "clinic" and not b.broken:
			clinics += 1
	_emit(0.0, "case", "emergencies.clinics", clinics)


func _op_probe_research() -> void:
	for labs in [0, 1, 2, 3, 5, 6]:
		_emit(0.0, "case", "research.study_rate", "%.4f" % Research.study_rate(labs), "labs=%d" % labs)
	var sites := Game.DIG_SITES.keys()
	sites.sort()
	for site in sites:
		_emit(0.0, "case", "research.dig_cost", int(Game.DIG_SITES[site]["cost"]), "site=%s" % site)
	var studies := Game.PALEO.keys()
	studies.sort()
	for id in studies:
		_emit(0.0, "case", "research.study_cost", int(Game.PALEO[id]["cost"]), "id=%s" % id)
		_emit(0.0, "case", "research.study_days", "%.4f" % float(Game.PALEO[id]["days"]), "id=%s" % id)
	_emit(0.0, "case", "research.max_teams", Research.MAX_EXPEDITIONS)
	_emit(0.0, "case", "research.hatch_genome", "%.4f" % Game.HATCH_GENOME)
