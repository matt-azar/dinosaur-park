extends Node3D
## Builds the game world in code and runs it. A saved park is loaded by
## putting its data in Game.pending_load and reloading this scene.
##
## Command-line options (after `--`), mostly for automated testing:
##   --seed=N            terrain seed
##   --cells=N           map size in cells per side (default: the size chosen in the menu)
##   --demo              start with a sample park
##   --speed=N           starting game speed
##   --cam=x,z,yaw,pitch,dist[,height]   camera placement (cells, cells, radians, radians, metres, metres above ground)
##   --frames=N --screenshot=PATH   save a PNG after N frames, then quit
##   --simtest=N         run N frames, print a daily report, then quit
##   --breach            with --demo: open the predator pen, no feeder (escape test)
##   --storm             force a storm at the start
##   --research          run expeditions and hatch whatever becomes available
##   --savetest=N        after N frames save, reload and check the park survived
##   --sick              with --demo: make one dinosaur sick
##   --juveniles         with --demo: dinosaurs start as hatchlings
##   --scratch           a starter park bought at full price by a scripted "player"
##                       (economy test: everything is paid for, dinosaurs start as eggs)
##   --crowd=N           with --demo: add N guests at once (performance test; frame time is printed)
##   --select=guest|TYPE|fence:X,Z,DIR  select the biggest-spending guest, a building of TYPE or a fence section just before the screenshot
##   --people            every Person type in two rows around cell (50..62, 60): standing and walking
##   --models[=MODE]     one posed dinosaur model of each species on dry ground (idle, walk, run, graze, roar, sleep); --only=SPECIES[,SPECIES] shows some, --turn=RADIANS faces them another way
##   --zoo               one dinosaur of each species in a row on open ground (prints the first cell), for model screenshots
##   --tool=NAME[:ARG]   pick a build tool at start (e.g. building:restaurant), for UI screenshots
##   --menutab=N         with --window=menu: open that menu tab
##   --preset=N          apply graphics preset N (0 Low .. 3 Ultra) at start (saved to settings)
##   --mapimg=PATH       save the minimap picture of the whole island as a PNG, then quit
##   --bench             print how long the map-wide rebuilds take (regions, trees, fences, graphs)
##   --drypen            with --demo: no pond in the predator pen (thirst warnings)
##   --move-entrance     with --demo: move the entrance to the west side
##   --window=NAME       open a panel at start: feedback, finances, dinos, research or menu
##   --scrolltest        scroll the Research window to the bottom and check it stays there through refreshes
##   --load=SLOT         load a saved park at start (slot1, slot2, slot3, quick, test): for testing against a real park
##   --bridges           builds a footbridge and a road bridge near the landing (prints where)
##   --viewtest          with --demo: guests use a viewing tower and a viewing dome
##   --walk[=first]      start in walk mode (third or first person), at the --cam target
##   --waterfence        builds a fence straight across the lake crossing nearest the landing, to look at
##   --fenceinspect      with --demo: split a pen in two, inspect, upgrade one exhibit then the other
##   --walktest          with --demo: walk mode: walking, collisions, a drink, a talk, a tour, views
##   --bustest           with --demo: a guest takes the bus to a far path network
##   --bridgetest        bridges carry guests and vehicles, not dinosaurs
##   --roadtest          with --demo: ranger routes keep to the service road
##   --fencetest         with --demo: a Tyrannosaurus breaks ordinary fence but not high-security fence
##   --brushtest         check the mouse wheel resizes an area tool's brush instead of zooming
##   --noplatform        with --scratch: leave out the viewing platform (rating test)
##   --dinos --feedback --guests  add per-dinosaur and guest-feedback detail to the daily report

var _scroll_bottom := -1
var _scroll_worst := 0


## The HUD rebuilds open windows every second; scrolling must survive that.
func _scroll_test() -> void:
	var sc: ScrollContainer = hud._window_scroll
	if _frame == 10:
		hud.open_window("research")
	elif _frame == 40:
		sc.scroll_vertical = 100000
	elif _frame == 45:
		_scroll_bottom = sc.scroll_vertical
		print("SCROLLTEST bottom=%d of content %d, view %d" % [_scroll_bottom, int(hud._window_body.size.y), int(sc.size.y)])
	elif _frame > 45 and _frame < 400:
		_scroll_worst = maxi(_scroll_worst, absi(sc.scroll_vertical - _scroll_bottom))
	elif _frame == 400:
		var ok := _scroll_bottom > 0 and _scroll_worst <= 2
		print("SCROLLTEST %s (moved up to %d px)" % ["PASS" if ok else "FAIL", _scroll_worst])
		get_tree().quit()


## --brushtest: the wheel must resize the brush of an area tool (and not zoom),
## and zoom as usual with any other tool or with Ctrl held.
func _brush_test() -> void:
	var wheel := func(ctrl: bool) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.ctrl_pressed = ctrl
		ev.position = Vector2(800, 300)
		Input.parse_input_event(ev)
	match _frame:
		20:
			build_tool.set_tool("raise")
			Game.test_state = {"size": build_tool.terrain_size, "zoom": rig._want_distance}
		25:
			wheel.call(false)
		30:
			var resized: bool = build_tool.terrain_size == int(Game.test_state["size"]) + 1 and is_equal_approx(rig._want_distance, float(Game.test_state["zoom"]))
			Game.test_state["a"] = resized
			wheel.call(true)
		35:
			Game.test_state["b"] = rig._want_distance < float(Game.test_state["zoom"]) and build_tool.terrain_size == int(Game.test_state["size"]) + 1
			build_tool.set_tool("path")
			Game.test_state["zoom"] = rig._want_distance
			wheel.call(false)
		40:
			var c: bool = rig._want_distance < float(Game.test_state["zoom"])
			print("BRUSHTEST %s (wheel resizes: %s, ctrl+wheel zooms: %s, other tools zoom: %s)" % [
				"PASS" if Game.test_state["a"] and Game.test_state["b"] and c else "FAIL", Game.test_state["a"], Game.test_state["b"], c])
			Game.test_state = {}
			get_tree().quit()


## The nearest straight crossing (land, 4-30 cells of water, land) to `near`
## along x, as [bank_a, bank_b], or [] if none.
func _find_crossing(near: Vector2i, skip_row := -1) -> Array[Vector2i]:
	var best: Array[Vector2i] = []
	var best_d := 1 << 30
	for z in range(4, map.n - 4, 3):
		if absi(z - skip_row) < 4:
			continue
		var x := 1
		while x < map.n - 2:
			if not map.is_water(Vector2i(x, z)) and map.is_water(Vector2i(x + 1, z)):
				var e := x + 1
				while e < map.n - 1 and map.is_water(Vector2i(e, z)):
					e += 1
				var run := e - x - 1
				if run >= 4 and run <= 30 and e < map.n - 1:
					var d := Vector2i(x, z).distance_squared_to(near)
					if d < best_d:
						best_d = d
						best = [Vector2i(x, z), Vector2i(e, z)]
				x = e
			else:
				x += 1
	return best


## --bridgetest: a footbridge carries guests (not dinosaurs) over a lake at
## deck height, a road bridge carries vehicles, and both come down again.
func _bridge_test() -> void:
	var ok := true
	var notes: Array[String] = []
	var cross := _find_crossing(LANDING)
	if cross.is_empty():
		print("BRIDGETEST FAIL (no lake crossing found)")
		get_tree().quit()
		return
	var a := cross[0]
	var b := cross[1]
	var plan := map.bridge_plan(a, b, ParkMap.BRIDGE_FOOT)
	var cells: Array[Vector2i] = plan["cells"]
	map.add_bridge(cells, ParkMap.BRIDGE_FOOT)
	var mid := cells[cells.size() / 2]
	var route := map.visitor_graph.get_id_path(map.idx_v(a), map.idx_v(b)) if map.visitor_graph.has_point(map.idx_v(a)) and map.visitor_graph.has_point(map.idx_v(b)) else PackedInt64Array()
	var deck_y := map.cell_center(mid).y
	ok = ok and route.size() == cells.size() + 2
	ok = ok and deck_y > Game.WATER_LEVEL + 1.0
	ok = ok and not map.is_walkable(mid)
	ok = ok and map.dino_graph.get_point_connections(map.idx_v(mid)).is_empty()
	# Heights along the deck change smoothly (no step over 0.6 m in half a cell).
	var worst := 0.0
	var prev := map.ground_y((a.x + 0.5) * Game.CELL, (a.y + 0.5) * Game.CELL)
	for k in range(1, (cells.size() + 1) * 4 + 1):
		var x := (a.x + 0.5 + k * 0.25) * Game.CELL
		var y := map.ground_y(x, (a.y + 0.5) * Game.CELL)
		worst = maxf(worst, absf(y - prev))
		prev = y
	ok = ok and worst < 0.6
	notes.append("footbridge %d cells, guest route %d, deck %.1f m above water, worst step %.2f m" % [cells.size(), route.size(), deck_y - Game.WATER_LEVEL, worst])
	# A road bridge on another crossing: the vehicle route keeps to it.
	var cross2 := _find_crossing(LANDING, a.y)
	if not cross2.is_empty():
		var plan2 := map.bridge_plan(cross2[0], cross2[1], ParkMap.BRIDGE_ROAD)
		var cells2: Array[Vector2i] = plan2["cells"]
		map.add_bridge(cells2, ParkMap.BRIDGE_ROAD)
		var vr := map.vehicle_route(cross2[0], cross2[1])
		var straight := vr.size() == cells2.size() + 2
		ok = ok and straight and map.is_drivable(cells2[0])
		notes.append("road bridge %d cells, vehicle route %d" % [cells2.size(), vr.size()])
		map.remove_bridge(cells2[0])
		ok = ok and not map.is_drivable(cells2[0])
	var removed := map.remove_bridge(mid)
	ok = ok and removed == cells.size() and not map.visitor_graph.has_point(map.idx_v(mid))
	# The deck holds the ground under it in place.
	var c0 := cells[0]
	ok = ok and not map.is_vertex_locked(c0.x, c0.y)
	print("BRIDGETEST %s (%s)" % ["PASS" if ok else "FAIL", "; ".join(notes)])
	get_tree().quit()


## --viewtest (with --demo): a guest up a viewing tower and one in a viewing
## dome (inside the herbivore pen, entered from outside) must get there, be
## thrilled faster than from the path, and say so.
var _view_guests: Array[Visitor] = []
var _view_t := 0.0


func _view_test() -> void:
	var cx := Game.map_cells / 2
	if _frame == 20:
		Game.research.unlock_all()
		var tower := _buy_building("viewing_tower", Vector2i(cx + 1, 24), true, false)
		var dome := _buy_building("viewing_dome", Vector2i(cx - 10, 22), false, false)
		var door := _buy_building("dome_entrance", Vector2i(cx - 1, 20), true, false)
		Game.test_state = {"built": tower != null and dome != null and door != null, "linked": door != null and door.linked_dome() == dome, "gain": {}}
		for b: Building in [tower, door]:
			if b == null:
				continue
			var g := Visitor.new()
			g.setup(map.entrance_cell, Game.next_visitor_number())
			Game.entities.add_child(g)
			Game.visitors.append(g)
			g.state = Visitor.S.WALK
			g.excitement = 0.0
			g._go_to(b)
			_view_guests.append(g)
		_view_t = 0.0
	elif _frame > 20:
		_view_t += get_process_delta_time() * Game.speed
		var s := Game.test_state
		for g in _view_guests:
			if not is_instance_valid(g):
				continue
			g.hunger = 0.0
			g.thirst = 0.0
			g.bladder = 0.0
			g.energy = 1.0
			if g.state == Visitor.S.USE and not s["gain"].has(g.activity):
				s["gain"][g.activity] = [g.excitement, -1.0]
			for key: String in s["gain"]:
				if g.thoughts.has("dome" if key.begins_with("Down") else "tower") and float(s["gain"][key][1]) < 0.0 and key == ("Down in the viewing dome" if g.thoughts.has("dome") else "Up the viewing tower"):
					s["gain"][key][1] = g.excitement
		var done := 0
		for key: String in s["gain"]:
			if float(s["gain"][key][1]) >= 0.0:
				done += 1
		if done == 2 or _view_t > 200.0:
			var ok: bool = s["built"] and s["linked"] and done == 2
			var notes: Array[String] = []
			for key: String in s["gain"]:
				var pair: Array = s["gain"][key]
				notes.append("%s: excitement %.2f -> %.2f" % [key, pair[0], pair[1]])
				ok = ok and float(pair[1]) > float(pair[0]) + 0.05
			print("VIEWTEST %s (built %s, entrance linked %s; %s)" % ["PASS" if ok else "FAIL", s["built"], s["linked"], "; ".join(notes)])
			Game.test_state = {}
			get_tree().quit()


## --fenceinspect (with --demo): divides the predator pen with a fence, then
## checks what the inspector knows about its sections, that each half is an
## exhibit with the divider in both fences, that upgrading one half charges
## for its sections and the other half then only for what is left, and that
## a click on a fence picks it.
func _fence_inspect_test() -> void:
	var cx := Game.map_cells / 2
	var notes: Array[String] = []
	var ok := true
	var outer := Vector3i(cx + 4, 18, 0)
	map.ensure_regions()
	var before := FencePart.new(outer).exhibits().size()
	notes.append("pen exhibits before %d" % before)
	ok = ok and before == 1
	var divider := map.fence_line_edges(Vector2i(cx + 10, 18), Vector2i(cx + 10, 38))
	map.add_fences(divider)
	map.ensure_regions()
	var mid := FencePart.new(divider[divider.size() / 2])
	var halves := mid.exhibits()
	notes.append("divider borders %d exhibits" % halves.size())
	ok = ok and halves.size() == 2
	if halves.size() != 2:
		print("FENCEINSPECT FAIL (%s)" % ", ".join(notes))
		get_tree().quit()
		return
	var west := halves[0]
	var east := halves[1]
	var fw := map.region_fence(west)
	var fe := map.region_fence(east)
	var shared := 0
	for e in fw:
		if fe.has(e):
			shared += 1
	notes.append("west fence %d, east %d, shared %d of %d divider sections" % [fw.size(), fe.size(), shared, divider.size()])
	ok = ok and shared == divider.size()
	# Upgrade the west half, then the east.
	Game.money = 1000000
	var sw := FencePart.survey(fw)
	var se_before := FencePart.survey(fe)
	var m0 := Game.money
	FencePart.upgrade(sw["to_upgrade"])
	var paid_w := m0 - Game.money
	var se := FencePart.survey(fe)
	notes.append("west paid $%d for %d; east then %d to upgrade ($%d), was %d" % [paid_w, (sw["to_upgrade"] as Array).size(), (se["to_upgrade"] as Array).size(), se["cost"], (se_before["to_upgrade"] as Array).size()])
	ok = ok and paid_w == (sw["to_upgrade"] as Array).size() * BuildTool.upgrade_cost()
	ok = ok and (se["to_upgrade"] as Array).size() == (se_before["to_upgrade"] as Array).size() - shared
	var m1 := Game.money
	FencePart.upgrade(se["to_upgrade"])
	ok = ok and m1 - Game.money == int(se["cost"]) and (FencePart.survey(fe)["to_upgrade"] as Array).is_empty()
	ok = ok and not map.is_region_weak(west) and not map.is_region_weak(east)
	# A spur inside the east half closes nothing off.
	var spur := map.fence_line_edges(Vector2i(cx + 14, 28), Vector2i(cx + 14, 32))
	map.add_fences(spur)
	map.ensure_regions()
	var sp := FencePart.new(spur[1])
	var spur_open: bool = sp.sides()[0] == sp.sides()[1] and sp.exhibits().is_empty()
	notes.append("spur incomplete %s, its line %d sections" % [spur_open, sp.run().size()])
	ok = ok and spur_open and sp.run().size() == spur.size()
	# The whole line of the outer fence knows about the divider joined to it.
	var line := FencePart.new(outer).run().size()
	notes.append("outer line %d sections" % line)
	ok = ok and line >= fw.size() + fe.size() - shared
	# Damage shows up.
	map.damage_fence(outer, 100.0)
	var dmg := int(FencePart.survey(map.region_fence(west if fw.has(outer) else east))["damaged"])
	notes.append("damaged %d" % dmg)
	ok = ok and dmg == 1
	# A click picks the section.
	var at := map.edge_midpoint(outer) + Vector3(0, 1.5, 0)
	var eye := at + Vector3(3, 12, 14)
	var hit: Array = BuildTool.pick_fence(eye, (at - eye).normalized(), eye.distance_to(at) + 2.0)
	var picked: bool = not hit.is_empty() and hit[0] == outer
	notes.append("click picks it %s" % picked)
	ok = ok and picked
	# The inspector for the divider.
	Game.select(mid)
	hud._update_info()
	var texts: Array[String] = []
	for c in hud._info_body.get_children():
		if c is Label:
			texts.append((c as Label).text)
		elif c is Button:
			texts.append("[%s]" % (c as Button).text)
	notes.append("inspector: %s | %s" % [hud._info_title.text, " / ".join(texts)])
	print("FENCEINSPECT %s (%s)" % ["PASS" if ok else "FAIL", "; ".join(notes)])
	get_tree().quit()


## --walktest (with --demo): Tab into walk mode, walk, bump into a building
## and the water, buy a drink, talk to a guest, ride the safari tour, then
## first person and back to the strategy view.
func _walk_test() -> void:
	var pl := Game.player
	var s := Game.test_state
	if _frame == 20:
		rig.cycle_mode()
		var c := map.world_to_cell(pl.position)
		s["mode"] = rig.mode
		s["on_path"] = map.is_visitor_cell(c)
		# Walk: try each way for a second and keep the furthest.
		var best := 0.0
		for dir: Vector2 in [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)]:
			var from := pl.position
			for k in 60:
				pl.move(dir, Player.WALK_SPEED / 60.0)
			best = maxf(best, from.distance_to(pl.position))
			pl.position = from
		s["walked"] = best
		# Blocked by buildings and open water.
		var bld: Building = null
		for b in Game.buildings:
			if b.type == "drinks_stand":
				bld = b
		var inside := map.cell_center(bld.origin)
		var beside := inside + Vector3(-Game.CELL, 0, 0)
		s["blocked_building"] = not pl.can_move(beside, inside) or map.building_at(map.world_to_cell(beside)) != null
		var wet := ParkMap.NO_CELL
		for z in range(map.n):
			for x in range(1, map.n):
				if wet == ParkMap.NO_CELL and map.is_water(Vector2i(x, z)) and not map.is_water(Vector2i(x - 1, z)) and not map.is_bridge(Vector2i(x, z)):
					wet = Vector2i(x, z)
		s["blocked_water"] = wet != ParkMap.NO_CELL and not pl.can_move(map.cell_center(wet - Vector2i(1, 0)), map.cell_center(wet))
		# A drink at the stand.
		var front := map.access_cells(bld, "visitor")
		pl.position = map.cell_center(front[0])
		pl.heading = (bld.center() - pl.position).signed_angle_to(Vector3.BACK, Vector3.DOWN)
		pl.thirst = 0.8
		var sold := bld.customers
		var t := pl.target()
		s["drink_prompt"] = String(t.get("prompt", ""))
		pl.interact()
		s["drank"] = pl.thirst == 0.0 and bld.customers == sold + 1
		# A guest right in front of them.
		var g := Visitor.new()
		g.setup(front[0], Game.next_visitor_number())
		Game.entities.add_child(g)
		Game.visitors.append(g)
		g.position = pl.position + Vector3(sin(pl.heading), 0, cos(pl.heading)) * 1.2
		g.hunger = 0.9
		pl.interact()
		s["talk"] = pl.reply
		s["selected"] = Game.selected == g
		# On to the safari tour.
		for b in Game.buildings:
			if b.data.get("kind", "") == "tour":
				pl.position = map.cell_center(map.access_cells(b, "visitor")[0])
				pl.heading = (b.center() - pl.position).signed_angle_to(Vector3.BACK, Vector3.DOWN)
				s["tour_prompt"] = String(pl.target().get("prompt", ""))
				s["station"] = b
		s["t"] = 0.0
		s["rode"] = false
		Game.speed = 4.0
	elif _frame > 20 and s.has("station"):
		s["t"] = float(s["t"]) + get_process_delta_time() * Game.speed
		if pl.busy == "" and not s["rode"] and float(s["t"]) > 0.5:
			pl.interact()   # the jeep may be out: keep asking
		if pl.busy == "ride":
			s["rode"] = true
			s["max_dist"] = maxf(float(s.get("max_dist", 0.0)), pl.position.distance_to((s["station"] as Building).center()))
		var back := bool(s["rode"]) and pl.busy == ""
		if back or float(s["t"]) > 400.0:
			var feet: float = absf(pl.position.y - map.ground_y(pl.position.x, pl.position.z))
			rig.cycle_mode()
			var first: bool = rig.mode == "first" and is_equal_approx(rig.camera.near, 0.1) and rig.camera.position.distance_to(pl.eye()) < 0.01
			rig.cycle_mode()
			var orbit: bool = rig.mode == "orbit" and build_tool.is_processing()
			var ok: bool = s["mode"] == "third" and s["on_path"] and float(s["walked"]) > 1.5 and s["blocked_building"] and s["blocked_water"] \
				and s["drank"] and String(s["talk"]) != "" and s["selected"] and back and float(s.get("max_dist", 0.0)) > 10.0 and first and orbit and feet < 0.05
			print("WALKTEST %s (on path %s, walked %.1f m in 1 s, blocked by building %s / water %s; \"%s\" -> drank %s; talk: %s; \"%s\" -> rode %s, back %s after %.0f s, went %.0f m out; feet %.2f m off the ground; first person %s, back to strategy view %s)" % [
				"PASS" if ok else "FAIL", s["on_path"], s["walked"], s["blocked_building"], s["blocked_water"], s["drink_prompt"], s["drank"],
				s["talk"], s["tour_prompt"], s["rode"], back, s["t"], s.get("max_dist", 0.0), feet, first, orbit])
			Game.test_state = {}
			get_tree().quit()


## Builds `type` beside `near` (touching a path if `path`), with a road cell
## laid against it. Free; for tests. Returns null if nothing fits.
func _place_with_road(type: String, near: Vector2i, path: bool) -> Building:
	var size := Building.footprint(type, 0)
	for radius in range(1, 7):
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				var o := near + Vector2i(dx, dz)
				if maxi(absi(dx), absi(dz)) != radius or not map.footprint_ok(o, size):
					continue
				if path and not map.footprint_touches_path(o, size):
					continue
				# A road cell against the far side (not on the path).
				var road := ParkMap.NO_CELL
				for x in range(o.x - 1, o.x + size.x + 1):
					for z in range(o.y - 1, o.y + size.y + 1):
						var c := Vector2i(x, z)
						var inside := x >= o.x and x < o.x + size.x and z >= o.y and z < o.y + size.y
						var corner := (x == o.x - 1 or x == o.x + size.x) and (z == o.y - 1 or z == o.y + size.y)
						if not inside and not corner and road == ParkMap.NO_CELL and map.can_place_road(c) and map.path[map.idx_v(c)] == 0:
							road = c
				if road == ParkMap.NO_CELL:
					continue
				var b := BuildTool.spawn_building(type, o)
				map.add_roads([road] as Array[Vector2i])
				return b
	return null


## --bustest (with --demo): a path network 90 cells from the entrance, joined
## to it only by the park bus. It must count as reachable, a guest sent there
## must plan a bus trip, and must get there.
var _bus_guest: Visitor
var _bus_goal := ParkMap.NO_CELL
var _bus_t := 0.0


func _bus_test() -> void:
	if _frame == 20:
		Game.research.unlock_all()
		var ent := map.entrance_cell
		# A path cell on the demo's main path a little way in.
		var near := ent
		for k in range(4, 12):
			var c := ent + Vector2i(0, k)
			if map.is_visitor_cell(c):
				near = c
		var a := _place_with_road("bus_stop", near, true)
		var depot := _place_with_road("bus_depot", near + Vector2i(8, 2), false)
		# The far network: a straight path of 14 cells on open land.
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
		if far == ParkMap.NO_CELL or a == null or depot == null:
			print("BUSTEST FAIL (could not lay out the test: stop %s depot %s far %s)" % [a != null, depot != null, far])
			get_tree().quit()
			return
		map.add_paths(_line(far, far + Vector2i(13, 0)))
		var b := _place_with_road("bus_stop", far + Vector2i(2, 1), true)
		_bus_goal = far + Vector2i(12, 0)
		Game.test_state = {"stop_b": b != null}
	elif _frame == 30:
		var reach := map._visitor_reachable()
		Game.test_state["reachable"] = reach.has(map.idx_v(_bus_goal))
		Game.test_state["route"] = Game.staff.bus_route.size()
		_bus_guest = Visitor.new()
		_bus_guest.setup(map.entrance_cell, Game.next_visitor_number())
		Game.entities.add_child(_bus_guest)
		Game.visitors.append(_bus_guest)
		_bus_guest.hunger = 0.0
		_bus_guest.thirst = 0.0
		_bus_guest.bladder = 0.0
		_bus_guest.state = Visitor.S.WALK
		var planned := _bus_guest._route_to_cell(_bus_goal)
		Game.test_state["planned"] = planned and not _bus_guest._bus.is_empty()
		_bus_t = 0.0
	elif _frame > 30:
		_bus_t += get_process_delta_time() * Game.speed
		var g := _bus_guest
		if is_instance_valid(g):
			# Nothing else on their mind (a thirsty guest rightly heads off for a drink).
			g.hunger = 0.0
			g.thirst = 0.0
			g.bladder = 0.0
			g.energy = 1.0
		var arrived := is_instance_valid(g) and not g.dead and map.world_to_cell(g.position).distance_to(_bus_goal) <= 2.0
		if is_instance_valid(g) and not g.dead and g.state == Visitor.S.RIDE and not g._bus.is_empty():
			Game.test_state["rode"] = true
		if arrived or _bus_t > 400.0:
			var s := Game.test_state
			var ok: bool = s.get("stop_b", false) and s["reachable"] and s["planned"] and s.get("rode", false) and arrived
			print("BUSTEST %s (stops on route %d, far network reachable %s, trip planned %s, rode %s, arrived %s after %.0f s)" % [
				"PASS" if ok else "FAIL", s["route"], s["reachable"], s["planned"], s.get("rode", false), arrived, _bus_t])
			Game.test_state = {}
			get_tree().quit()


## --roadtest (with --demo): a ranger's route from its station into the
## herbivore pen must keep to the demo's service road, and the jeeps park on it.
func _road_test() -> void:
	var cx := Game.map_cells / 2
	var t := Time.get_ticks_usec()
	var from := Vector2i(cx - 6, 16)
	var route := map.vehicle_route(from, Vector2i(cx - 12, 28))
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	var on := 0
	for p in route:
		if map.is_road(map.world_to_cell(p)):
			on += 1
	var parked := 0
	var rangers := 0
	for v in Game.staff.vehicles:
		if v.kind == "ranger":
			rangers += 1
			if map.is_road(v._park_cell()):
				parked += 1
	var share := float(on) / maxf(1.0, route.size())
	var ok := route.size() > 10 and share > 0.6 and parked == rangers and rangers > 0
	print("ROADTEST %s (route %d cells, %d%% on road, %.1f ms; %d of %d ranger jeeps park on the road)" % ["PASS" if ok else "FAIL", route.size(), roundi(share * 100.0), ms, parked, rangers])
	get_tree().quit()


## --fencetest (with --demo): a grown Tyrannosaurus in the ordinary-fenced
## predator pen must break out when it tests the fence; once the pen is
## upgraded to high-security it must not find a fence to test, and an angry
## rampage must not get through either.
var _fence_rex: Dinosaur
var _fence_t := 0.0


func _fence_test() -> void:
	var cx := Game.map_cells / 2
	var pen := [Vector2i(cx + 2, 18), Vector2i(cx + 18, 38)]
	if _frame == 10:
		_fence_rex = BuildTool.spawn_dino("tyrannosaurus", Vector2i(cx + 16, 21), 1.0, 1.0)
		map.ensure_regions()
		var weak := _fence_rex.in_weak_pen()
		var started := _fence_rex._start_rampage(true)
		Game.test_state = {"weak": weak, "started": started}
		_fence_t = 0.0
	elif _frame > 10 and not Game.test_state.has("broke"):
		_fence_t += get_process_delta_time() * Game.speed
		if not map.broken.is_empty():
			Game.test_state["broke"] = _fence_t
		elif _fence_t > 120.0:
			Game.test_state["broke"] = -1.0
		if Game.test_state.has("broke"):
			# Mend the pen, upgrade it all and put the animal back.
			for e: Vector3i in map.broken.keys():
				map.repair_fence(e)
			var edges: Array[Vector3i] = []
			for pair: Array in [[pen[0], Vector2i(pen[1].x, pen[0].y)], [Vector2i(pen[1].x, pen[0].y), pen[1]], [pen[1], Vector2i(pen[0].x, pen[1].y)], [Vector2i(pen[0].x, pen[1].y), pen[0]]]:
				edges.append_array(map.fence_line_edges(pair[0], pair[1]))
			map.upgrade_fences(edges)
			map.ensure_regions()
			_fence_rex.place_at(Vector2i(cx + 16, 21))
			_fence_rex.state = Dinosaur.State.IDLE
			Game.test_state["weak_after"] = _fence_rex.in_weak_pen()
			Game.test_state["test_after"] = _fence_rex._start_rampage(true)
			Game.test_state["rampage"] = _fence_rex._start_rampage(false)
			_fence_t = 0.0
	elif Game.test_state.has("broke") and not Game.test_state.has("held"):
		_fence_t += get_process_delta_time() * Game.speed
		if not map.broken.is_empty():
			Game.test_state["held"] = false
		elif _fence_rex.state != Dinosaur.State.RAMPAGE and _fence_t > 5.0:
			Game.test_state["held"] = true
		if Game.test_state.has("held"):
			var s := Game.test_state
			var ok: bool = s["weak"] and s["started"] and float(s["broke"]) > 0.0 and not s["weak_after"] and not s["test_after"] and s["rampage"] and s["held"]
			print("FENCETEST %s (weak pen %s, test started %s, broke out after %.1f s; upgraded: weak %s, test %s, rampage started %s, held %s)" % [
				"PASS" if ok else "FAIL", s["weak"], s["started"], float(s["broke"]), s["weak_after"], s["test_after"], s["rampage"], s["held"]])
			Game.test_state = {}
			get_tree().quit()


## Middle of the flat area the generator leaves at the south edge (set in _ready).
var LANDING := Vector2i(64, 7)

var terrain: Terrain
var map: ParkMap
var rig: CameraRig
var build_tool: BuildTool
var visuals: ParkVisuals
var menu: Menu
var hud: Hud
var sun: DirectionalLight3D
var env: Environment
var sky_dome: MeshInstance3D
var rain: CPUParticles3D
var ring: MeshInstance3D
var _args := {}
var _frame := 0
var _sky_cloud := -1.0
var _sky_golden := -1.0
var _wind := 1.0
var _cloud_offset := Vector2.ZERO
var _height_tex: ImageTexture
var _height_dirty := false
var _test_t := 0.0
var _scratch_t := 0.0
var _frame_ms_avg := 0.0
var _frame_ms_max := 0.0
var _last_usec := 0
var _scratch_pen := Vector2i.ZERO
var _scratch_spent := 0
var _loaded := false


func _ready() -> void:
	_parse_args()
	if _args.has("preset"):
		Settings.apply_preset(int(_args["preset"]))
	var save: Dictionary = Game.pending_load
	Game.pending_load = {}
	_loaded = not save.is_empty()
	Game.reset()
	var seed_value := int(_args.get("seed", "7"))
	seed(int(_args.get("rng", "12345")))
	_setup_environment()

	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	if _loaded:
		terrain.load_heights(int(save["cells"]), Marshalls.base64_to_raw(save["terrain"]).to_float32_array())
	else:
		terrain.generate(int(_args.get("cells", str(Game.MAP_SIZES[clampi(Settings.map_size, 0, Game.MAP_SIZES.size() - 1)]))), seed_value)
	Game.map_cells = terrain.n
	LANDING = Vector2i(terrain.n / 2, 7)
	map = ParkMap.new()
	map.name = "ParkMap"
	add_child(map)
	map.setup(terrain)
	if _loaded:
		map.load_dict(save["map"])
	map.rebuild_all()
	Game.terrain = terrain
	Game.map = map
	_add_water()

	visuals = ParkVisuals.new()
	add_child(visuals)
	visuals.setup(map, terrain)
	var entities := Node3D.new()
	entities.name = "Entities"
	add_child(entities)
	Game.entities = entities
	add_child(VisitorRenderer.new())
	add_child(LitterRenderer.new())
	var clutter := Clutter.new()
	add_child(clutter)
	clutter.setup(map, terrain)
	Game.fx = Effects.new()
	add_child(Game.fx)
	Game.research = Research.new()
	add_child(Game.research)
	Game.events = Events.new()
	add_child(Game.events)
	Game.staff = Staff.new()
	add_child(Game.staff)
	add_child(ParkSim.new())

	if _loaded:
		_restore(save)
	else:
		if _args.has("demo"):
			_place_entrance()
		_scatter_trees(seed_value)

	rig = CameraRig.new()
	add_child(rig)
	var start_cell := map.entrance_cell if map.in_bounds(map.entrance_cell) else LANDING
	rig.target = map.cell_center(start_cell + Vector2i(0, 16))
	rig.set_view(PI, rig.pitch)
	build_tool = BuildTool.new()
	add_child(build_tool)
	build_tool.camera = rig.camera
	hud = Hud.new()
	hud.build_tool = build_tool
	hud.rig = rig
	add_child(hud)
	menu = Menu.new()
	add_child(menu)
	rig.menu = menu
	var player := Player.new()
	player.rig = rig
	add_child(player)
	player.visible = true
	Game.player = player
	rig.player = player
	rig.walk_changed.connect(func(m: String) -> void:
		_apply_shadows()
		build_tool.set_walking(m != "orbit")
		hud.set_walking(m != "orbit"))
	build_tool.menu_requested.connect(menu.open)
	hud.menu_requested.connect(menu.toggle)
	Game.follow_requested.connect(func(obj: Object) -> void:
		if obj is Node3D:
			rig.focus((obj as Node3D).position)
			rig.follow = obj)
	if _args.has("window"):
		if _args["window"] == "menu":
			menu.open.call_deferred(int(_args.get("menutab", "0")))
		else:
			hud.open_window.call_deferred(String(_args["window"]))
	_add_selection_ring()
	_add_rain()
	Settings.changed.connect(_apply_settings)
	_apply_settings()

	# Test and showcase parks start with everything unlocked; --scratch researches as it goes.
	if not _loaded and not _args.has("scratch") and (_args.has("demo") or _args.has("zoo") or _args.has("models") or _args.has("people")):
		Game.research.unlock_all()
	if _args.has("demo") and not _loaded:
		_build_demo()
	if _args.has("scratch") and not _loaded:
		_build_scratch()
	if _args.has("zoo"):
		var spot := _dry_spot(-4, Game.SPECIES.size() * 9 - 4, -6, 7, 1.5)
		print("ZOO at cell ", spot)
		var k := 0
		for sp: String in Game.SPECIES:
			BuildTool.spawn_dino(sp, spot + Vector2i(k * 9, 0))
			k += 1
	if _args.has("people"):
		_people_lineup()
	if _args.has("models"):
		_model_lineup(String(_args["models"]))
	if _args.has("speed"):
		Game.set_speed(float(_args["speed"]))
	if _args.has("cam"):
		var p: PackedStringArray = String(_args["cam"]).split(",")
		rig.target = map.cell_center(Vector2i(int(p[0]), int(p[1])))
		if p.size() > 5:
			rig.lift = float(p[5])
			rig.target.y += rig.lift
		rig.set_view(float(p[2]), float(p[3]), float(p[4]))
	if _args.has("storm") and not _loaded:
		Game.events.force_storm(120.0)
	if _args.has("simtest") or _args.has("savetest"):
		Game.day_started.connect(_report_day)
	if _loaded:
		Game.post("Park loaded.", "good")
		if Game.test_state.has("checksum"):
			var now := _checksum()
			print("SAVETEST %s" % ("PASS" if now == Game.test_state["checksum"] else "FAIL"))
			print("  before: ", Game.test_state["checksum"])
			print("  after:  ", now)
	elif map.in_bounds(map.entrance_cell):
		Game.post("Welcome! Fence an enclosure, then open Research to hatch your first dinosaurs.", "good")
	if not map.in_bounds(map.entrance_cell):
		build_tool.set_tool("entrance")
		Game.post("Welcome! Start by choosing where to build your park entrance. R rotates it.", "good")
	Game.post("Esc or the menu button (top left) saves, loads and changes settings. The ? button (bottom right) lists the controls.")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var eq := s.find("=")
		if eq >= 0:
			_args[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			_args[s] = "1"


func _restore(save: Dictionary) -> void:
	Game.from_dict(save["game"])
	for b: Dictionary in save["buildings"]:
		var built := BuildTool.spawn_building(String(b["type"]), Vector2i(int(b["x"]), int(b["z"])), int(b.get("rot", 0)))
		built.load_dict(b)
	map.ensure_regions()
	for d: Dictionary in save["dinosaurs"]:
		var pos := Vector3(float(d["x"]), 0, float(d["z"]))
		var dino := BuildTool.spawn_dino(String(d["species"]), map.world_to_cell(pos), float(d.get("genome", 1.0)), float(d.get("growth", 1.0)), int(d["number"]))
		dino.position = Vector3(pos.x, terrain.height_at(pos.x, pos.z), pos.z)
		dino.load_dict(d)
	Game.research.from_dict(save.get("research", {}))
	Game.events.from_dict(save.get("events", {}))


func _process(delta: float) -> void:
	_frame += 1
	var now := Time.get_ticks_usec()
	if _last_usec > 0:
		var ms := (now - _last_usec) / 1000.0
		_frame_ms_avg = lerpf(_frame_ms_avg, ms, 0.02)
		_frame_ms_max = maxf(_frame_ms_max, ms)
	_last_usec = now
	if _args.has("bench") and _frame == 10:
		_bench()
	if _args.has("mapimg") and _frame == 3:
		hud.minimap.save_png(String(_args["mapimg"]))
		print("Saved map image to ", _args["mapimg"])
		get_tree().quit()
	if _args.has("crowd") and _frame == 5:
		# Parties dropped on random path tiles until there are N guests.
		var want := int(_args["crowd"])
		var ids := map.visitor_graph.get_point_ids()
		while Game.visitors.size() < want:
			var party := ParkSim.spawn_party(Party.roll())
			var at := map.cell_center(map.cell_of(int(ids[randi() % ids.size()])))
			for v in party.members:
				v.position = at + (v.position - party.leader.position)
	if _args.has("load") and not _loaded and _frame == 2:
		SaveSystem.load_slot(String(_args["load"]), get_tree())
		return
	_update_sky(delta)
	if _height_dirty:
		_update_height_texture()
	_update_ring()
	if _args.has("research"):
		_test_t -= Game.sim_dt(delta)
		if _test_t <= 0.0:
			_test_t = 2.0
			_research_test_step()
	if _args.has("scratch"):
		_scratch_t -= Game.sim_dt(delta)
		if _scratch_t <= 0.0:
			_scratch_t = 2.0
			_scratch_step()
	if _args.has("tool") and _frame == 20:
		var tp: PackedStringArray = String(_args["tool"]).split(":")
		build_tool.set_tool(tp[0], tp[1] if tp.size() > 1 else "")
	if _args.has("select") and _frame == int(_args.get("frames", "90")) - 8:
		var want := String(_args["select"])
		var pick: Object = null
		if want.begins_with("fence:"):
			var p := want.substr(6).split(",")
			pick = FencePart.new(Vector3i(int(p[0]), int(p[1]), int(p[2])))
		elif want == "guest":
			for v in Game.visitors:
				if not v.hidden and (pick == null or v.total_spent() > (pick as Visitor).total_spent()):
					pick = v
		else:
			for b in Game.buildings:
				if b.type == want:
					pick = b
			if pick != null:
				var at := (pick as Building).center()
				print("SELECT %s at cell (%d, %d)" % [want, floori(at.x / Game.CELL), floori(at.z / Game.CELL)])
		Game.select(pick)
	if _args.has("screenshot") and _frame == int(_args.get("frames", "90")):
		var img := get_viewport().get_texture().get_image()
		img.save_png(String(_args["screenshot"]))
		print("Saved screenshot to ", _args["screenshot"])
		print("RENDER draws=%d objects=%d tris=%dk preset=%s" % [
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
			Settings.PRESET_NAMES[Settings.preset]])
		get_tree().quit()
	if _args.has("scrolltest"):
		_scroll_test()
	if _args.has("brushtest"):
		_brush_test()
	if _args.has("fencetest"):
		_fence_test()
	if _args.has("roadtest") and _frame == 30:
		_road_test()
	if _args.has("bridgetest") and _frame == 30:
		_bridge_test()
	if _args.has("bustest"):
		_bus_test()
	if _args.has("viewtest"):
		_view_test()
	if _args.has("walktest"):
		_walk_test()
	if _args.has("waterfence") and _frame == 3:
		var cross := _find_crossing(LANDING)
		if not cross.is_empty():
			var line := map.fence_line_edges(cross[0], cross[1] + Vector2i(1, 0))
			map.add_fences(line)
			var placed := 0
			var wet := 0
			for e in line:
				if map.edge_hp(e) > 0.0:
					placed += 1
					var cs := map.edge_cells(e)
					if map.is_water(cs[0]) and map.is_water(cs[1]):
						wet += 1
			print("WATERFENCE placed %d of %d sections (%d with water both sides) from (%d, %d) to (%d, %d)" % [placed, line.size(), wet, cross[0].x, cross[0].y, cross[1].x, cross[1].y])
	if _args.has("fenceinspect") and _frame == 20:
		_fence_inspect_test()
	if _args.has("walk") and _frame == 10:
		rig.cycle_mode()
		if _args["walk"] == "first":
			rig.cycle_mode()
	if _args.has("bridges") and _frame == 3:
		# A footbridge and a road bridge on the lake crossings nearest the landing, to look at.
		var cross := _find_crossing(LANDING)
		if not cross.is_empty():
			map.add_bridge(map.bridge_plan(cross[0], cross[1], ParkMap.BRIDGE_FOOT)["cells"], ParkMap.BRIDGE_FOOT)
			var cross2 := _find_crossing(LANDING, cross[0].y)
			if not cross2.is_empty():
				map.add_bridge(map.bridge_plan(cross2[0], cross2[1], ParkMap.BRIDGE_ROAD)["cells"], ParkMap.BRIDGE_ROAD)
				print("BRIDGES foot %s-%s road %s-%s" % [cross[0], cross[1], cross2[0], cross2[1]])
	if _args.has("simtest") and _frame >= int(_args["simtest"]):
		_report_day(Game.day)
		get_tree().quit()
	if _args.has("savetest"):
		var n := int(_args["savetest"])
		if not _loaded and _frame == n:
			Game.test_state = {"checksum": _checksum()}
			SaveSystem.save("test")
			SaveSystem.load_slot("test", get_tree())
		elif _loaded and _frame >= 600:
			_report_day(Game.day)
			Game.test_state = {}
			get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				Game.toggle_pause()
			KEY_1:
				Game.set_speed(1.0)
			KEY_2:
				Game.set_speed(2.0)
			KEY_3:
				Game.set_speed(4.0)
			KEY_M:
				hud.toggle_minimap()
			KEY_F3:
				Settings.set_value("show_stats", not Settings.show_stats)
			KEY_F5:
				SaveSystem.save("quick")
			KEY_F9:
				SaveSystem.load_slot("quick", get_tree())


# --- World setup -------------------------------------------------------------

func _setup_environment() -> void:
	var made := Tex.warm_up()
	if _args.has("simtest") or _args.has("screenshot"):
		print("Textures painted in %d ms" % made)
	env = Environment.new()
	# The sky is a dome mesh (see _add_sky); the background colour only shows for a frame.
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.7, 0.85)
	# Ambient light is added by the shaders (sky above, ground bounce below: `hemi`).
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	# A touch more colour and contrast than the raw render: a warmer, livelier park.
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	env.adjustment_contrast = 1.06
	env.adjustment_brightness = 1.0
	# Glow only blooms highlights (sun glints on water, lit roofs), it doesn't restyle the image.
	env.glow_intensity = 0.4
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	# Depth fog: the park near the camera stays crisp; haze builds towards the horizon.
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.2
	add_child(sun)
	_add_sky()


## A dome that follows the camera, drawn behind everything by the sky shader.
func _add_sky() -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	sky_dome = MeshInstance3D.new()
	sky_dome.mesh = ball
	sky_dome.material_override = Looks.sky()
	sky_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky_dome.extra_cull_margin = 16000.0
	add_child(sky_dome)


func _apply_settings() -> void:
	_apply_shadows()
	var vp := get_viewport()
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(Settings.msaa, 0, 2)]
	vp.scaling_3d_scale = Settings.render_scale
	env.glow_enabled = Settings.glow > 0
	var vd := Settings.view_distance()
	rig.camera.far = vd * 2.0 + 300.0
	sky_dome.scale = Vector3.ONE * rig.camera.far * 0.9
	RenderingServer.global_shader_parameter_set("surface_detail", float(Settings.detail))
	visuals.set_tree_distance(vd)
	Game.apply_view_distance()
	var water_mat := Looks.water()
	water_mat.set_shader_parameter("detail", 1.0 if Settings.water > 0 else 0.0)
	Looks.terrain().set_shader_parameter("detail", float(Settings.detail))
	_sky_cloud = -1.0


## The sun's shadows from the Shadows setting (and walk mode).
func _apply_shadows() -> void:
	var sh := Settings.shadows
	sun.shadow_enabled = sh > 0
	RenderingServer.directional_shadow_atlas_set_size([1024, 1024, 2048, 4096][clampi(sh, 0, 3)], true)
	sun.directional_shadow_max_distance = [110.0, 110.0, 170.0, 260.0][clampi(sh, 0, 3)]
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if sh >= 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# Walking: one unsplit shadow map over a shorter range. Split seams show
	# as dark lines on the ground at eye height, and near shadows come out sharper.
	if rig != null and rig.walking():
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = [50.0, 50.0, 70.0, 90.0][clampi(sh, 0, 3)]
	RenderingServer.directional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][clampi(sh, 0, 3)])


## Sun position and colour through the day, dimmed and greyed by the weather;
## warm light at sunrise and sunset. Also drives the shaders' wind and cloud shadows.
func _update_sky(delta: float) -> void:
	var t := Game.day_time
	var ev := Game.events
	var cloud := ev.cloud if ev != null else 0.0
	var storm := ev.storm if ev != null else 0.0
	var flash := ev.flash if ev != null else 0.0
	sun.rotation_degrees = Vector3(-lerpf(18.0, 162.0, t), -35.0, 0.0)
	var e := sin(t * PI)
	var golden := 1.0 - smoothstep(0.0, 0.22, t) + smoothstep(0.78, 1.0, t)
	var dim := 1.0 - 0.3 * cloud - 0.4 * storm
	sun.light_energy = (0.62 + 0.38 * e) * dim + flash * 1.5
	sun.light_color = Color(1.0, 0.96, 0.88).lerp(Color(1.0, 0.66, 0.4), golden).lerp(Color(0.8, 0.84, 0.9), cloud)
	var amb := (1.0 - 0.25 * storm) * (0.75 + 0.25 * e) + flash * 1.2
	var amb_sky := Color(0.62, 0.7, 0.84).lerp(Color(0.72, 0.6, 0.66), golden * 0.6).lerp(Color(0.62, 0.66, 0.72), cloud * 0.7)
	var amb_ground := Color(0.5, 0.46, 0.36).lerp(Color(0.5, 0.36, 0.26), golden * 0.6)
	RenderingServer.global_shader_parameter_set("amb_sky", _lin(amb_sky) * 1.15 * amb)
	RenderingServer.global_shader_parameter_set("amb_ground", _lin(amb_ground) * 1.45 * amb)
	var away := -sun.global_basis.z
	away.y = 0.0
	RenderingServer.global_shader_parameter_set("fill_dir", away.normalized() if away.length() > 0.01 else Vector3.FORWARD)
	var vd := Settings.view_distance()
	env.fog_density = 0.35 / vd * (1.0 + 4.0 * storm)
	# Shader globals: wind picks up with the weather; cloud shadows drift over the land.
	var wind := 0.7 + 0.8 * cloud + 2.2 * storm
	_wind = lerpf(_wind, wind, minf(1.0, delta * 0.5))
	RenderingServer.global_shader_parameter_set("wind_strength", _wind)
	var shadow_k := 0.0 if Settings.effects == 0 else clampf(0.18 + 0.25 * cloud - 0.4 * storm, 0.0, 0.5)
	RenderingServer.global_shader_parameter_set("cloud_shadow", shadow_k)
	if Game.speed > 0.0:
		_cloud_offset += Vector2(0.004, 0.0025) * delta * (1.0 + _wind)
	RenderingServer.global_shader_parameter_set("cloud_offset", _cloud_offset)
	sky_dome.position = rig.camera.global_position
	var sky := Looks.sky()
	sky.set_shader_parameter("sun_dir", sun.global_basis.z)
	# The sky is only repainted when the weather or light has visibly moved on.
	var mix := cloud * 0.6 + storm * 0.4
	if absf(mix - _sky_cloud) > 0.02 or absf(golden - _sky_golden) > 0.03:
		_sky_cloud = mix
		_sky_golden = golden
		var grey := Color(0.5, 0.53, 0.57).lerp(Color(0.3, 0.32, 0.36), storm)
		var top := Color(0.2, 0.42, 0.8).lerp(Color(0.28, 0.33, 0.6), golden * 0.7)
		var horizon := Color(0.72, 0.84, 0.94).lerp(Color(0.98, 0.72, 0.5), golden * 0.8)
		top = top.lerp(grey, mix)
		horizon = horizon.lerp(grey.lightened(0.15), mix)
		var cover := clampf(0.36 + 0.5 * cloud + 0.3 * storm, 0.0, 0.95)
		var lit := Color(1.0, 0.99, 0.96).lerp(Color(1.0, 0.82, 0.66), golden * 0.7).lerp(grey.lightened(0.35), mix)
		var dark := Color(0.62, 0.68, 0.78).lerp(Color(0.5, 0.42, 0.5), golden * 0.6).lerp(grey.darkened(0.25), mix)
		sky.set_shader_parameter("top_col", top)
		sky.set_shader_parameter("horizon_col", horizon)
		sky.set_shader_parameter("cloud_lit", lit)
		sky.set_shader_parameter("cloud_dark", dark)
		sky.set_shader_parameter("sun_col", sun.light_color)
		sky.set_shader_parameter("cover", cover)
		env.background_color = horizon
		env.fog_light_color = Color(0.75, 0.82, 0.88).lerp(Color(0.92, 0.75, 0.6), golden * 0.6).lerp(grey, mix)
		var water := Looks.water()
		water.set_shader_parameter("sky_col", horizon.lerp(top, 0.45))
		water.set_shader_parameter("cloud_col", lit)
		water.set_shader_parameter("cloud_cover", cover)
	rain.emitting = storm > 0.25 and Game.speed > 0.0
	if rain.emitting:
		rain.position = rig.target + Vector3(0, 28, 0)


static func _lin(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


func _add_water() -> void:
	var size := Game.map_cells * Game.CELL
	var plane := PlaneMesh.new()
	plane.size = Vector2(size + 1200.0, size + 1200.0)
	var mat := Looks.water()
	mat.set_shader_parameter("cells", float(terrain.n))
	mat.set_shader_parameter("cell_size", Game.CELL)
	mat.set_shader_parameter("water_level", Game.WATER_LEVEL - 0.02)
	Looks.terrain().set_shader_parameter("water_level", Game.WATER_LEVEL)
	_update_height_texture()
	terrain.heights_changed.connect(func(_r: Rect2i) -> void: _height_dirty = true)
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(size * 0.5, Game.WATER_LEVEL - 0.02, size * 0.5)
	add_child(mi)


## The water shader reads the terrain's heights from a float texture to colour
## deep and shallow water and to put foam on the shore.
func _update_height_texture() -> void:
	_height_dirty = false
	var side := terrain.n + 1
	var img := Image.create_from_data(side, side, false, Image.FORMAT_RF, terrain.heights.to_byte_array())
	if _height_tex == null:
		_height_tex = ImageTexture.create_from_image(img)
		Looks.water().set_shader_parameter("height_tex", _height_tex)
	else:
		_height_tex.update(img)


func _add_rain() -> void:
	var drop := BoxMesh.new()
	drop.size = Vector3(0.05, 1.0, 0.05)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.82, 0.92, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop.material = mat
	rain = CPUParticles3D.new()
	rain.mesh = drop
	rain.amount = 900
	rain.lifetime = 0.8
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = Vector3(45, 1, 45)
	rain.direction = Vector3(0.08, -1, 0)
	rain.spread = 2.0
	rain.gravity = Vector3.ZERO
	rain.initial_velocity_min = 40.0
	rain.initial_velocity_max = 48.0
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.emitting = false
	add_child(rain)


func _add_selection_ring() -> void:
	var mb := MeshBuilder.new()
	mb.add_ring(Vector3.ZERO, 0.88, 1.0, 24, Color(1.0, 0.9, 0.3, 0.9))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	ring = MeshInstance3D.new()
	ring.mesh = mb.commit()
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)


func _update_ring() -> void:
	var obj: Object = Game.selected
	if obj is FencePart and (obj as FencePart).exists():
		ring.visible = true
		ring.position = map.edge_midpoint((obj as FencePart).edge) + Vector3(0, 0.2, 0)
		ring.scale = Vector3(1.6, 1.0, 1.6)
		return
	if obj == null or not is_instance_valid(obj) or not obj is Node3D:
		ring.visible = false
		return
	var pos := (obj as Node3D).position
	var radius := 1.0
	if obj is Dinosaur:
		var d := obj as Dinosaur
		radius = maxf(1.5, 3.2 * d.size() * maxf(1.0, float(d.data["bulk"])))
	elif obj is Vehicle:
		radius = 2.6
	elif obj is Building:
		var b := obj as Building
		pos = b.center()
		radius = maxi(b.size.x, b.size.y) * Game.CELL * 0.75
	elif obj is Visitor and (obj as Visitor).hidden:
		ring.visible = false
		return
	ring.visible = true
	ring.position = pos + Vector3(0, 0.2, 0)
	ring.scale = Vector3(radius, 1.0, radius)


## The demo park's entrance, on the flat landing area the terrain generator leaves.
func _place_entrance() -> void:
	BuildTool.place_entrance(LANDING + Vector2i(-1, -2))
	var cells: Array[Vector2i] = []
	for z in range(LANDING.y, LANDING.y + 6):
		cells.append(Vector2i(LANDING.x, z))
	map.add_paths(cells)


func _scatter_trees(seed_value: int) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value + 101
	noise.frequency = 0.06
	var ec := LANDING
	for z in map.n:
		for x in map.n:
			var c := Vector2i(x, z)
			if absi(x - ec.x) < 9 and z < 22:
				continue
			if not map.can_place_tree(c) or terrain.cell_slope(c) > 2.5:
				continue
			if terrain.cell_height(c) < 0.4:
				continue
			var forest := noise.get_noise_2d(x, z)
			if (forest > 0.2 and randf() < 0.5) or randf() < 0.015:
				map.add_tree(c, false)
	map.trees_changed.emit()


# --- Testing helpers ---------------------------------------------------------

## Every person type, in a standing row and a walking row behind it, for model screenshots.
## The first dry, gentle stretch of ground without paths or buildings that
## covers cells (dx0..dx1, dz0..dz1) around it; its trees are cleared.
func _dry_spot(dx0: int, dx1: int, dz0: int, dz1: int, max_slope := 0.6) -> Vector2i:
	var spot := Vector2i(50, 60)
	for z in range(24 - dz0, map.n - 18 - dz1, 2):
		var found := false
		for x in range(20 - dx0, map.n - 18 - dx1, 2):
			var ok := true
			for dz in range(dz0, dz1):
				for dx in range(dx0, dx1):
					var c := Vector2i(x + dx, z + dz)
					var i := map.idx_v(c)
					if terrain.cell_height(c) < Game.WATER_LEVEL + 0.8 or terrain.cell_slope(c) > max_slope or map.path[i] == 1 or map.bld[i] != null or map.water[i] == 1:
						ok = false
						break
				if not ok:
					break
			if ok:
				spot = Vector2i(x, z)
				found = true
				break
		if found:
			break
	for z in range(spot.y + dz0, spot.y + dz1):
		for x in range(spot.x + dx0, spot.x + dx1):
			map.remove_tree(Vector2i(x, z))
	return spot


## --people: every guest type in two rows, standing and walking.
func _people_lineup() -> void:
	var spot := _dry_spot(-2, 18, -4, 4)
	print("PEOPLE at cell ", spot)
	var base := map.cell_center(spot)
	var walkers: Array[MultiMeshInstance3D] = []
	for i in Person.TYPES.size():
		for row in 2:
			var look := Vector4i((i * 5 + row * 3) % Person.GUEST_SHIRTS, (i + row) % Person.PANTS.size(), (i + row * 2) % Person.SKINS.size(), (i * 3 + row) % 6)
			if Person.TYPES[i]["age"] == "Senior":
				look.w = Person.HAIR_GREY + row
			var mmi := Person.single(i, look)
			var p := base + Vector3(i * 1.1, 0, -row * 2.0)
			p.y = terrain.height_at(p.x, p.z)
			var s := 0.72 if Person.TYPES[i]["age"] == "Child" else 1.0
			mmi.transform = Transform3D(Basis(Vector3.UP, 0.25 if row == 0 else PI * 0.5).scaled(Vector3.ONE * s), p)
			add_child(mmi)
			if row == 1:
				walkers.append(mmi)
	var t := 0.0
	get_tree().process_frame.connect(func() -> void:
		t += get_process_delta_time()
		for k in walkers.size():
			Person.set_pose(walkers[k], t * 6.4 + k, 0.42))

## --models[=idle|walk|run|graze|roar|sleep]: one dinosaur model of each
## species side by side, posed but not simulated.
func _model_lineup(mode: String) -> void:
	var spot := _dry_spot(-2, 44, -5, 6, 1.2)
	print("MODELS at cell ", spot)
	for z in range(spot.y - 6, spot.y + 26):
		for x in range(spot.x - 12, spot.x + 56):
			map.remove_tree(Vector2i(x, z))
	var t0 := Time.get_ticks_msec()
	var base := map.cell_center(spot)
	var models: Array[DinoModel] = []
	var k := 0
	for sp: String in Game.SPECIES:
		if _args.has("only") and not sp in String(_args["only"]).split(","):
			continue
		var data: Dictionary = Game.SPECIES[sp]
		var m := DinoModel.new()
		add_child(m)
		m.build(sp, data, k % DinoModel.VARIANTS)
		m.set_size(float(data["scale"]))
		var p := base + Vector3(k * 11.0, 0, 0)
		p.y = terrain.height_at(p.x, p.z)
		m.position = p
		m.rotation.y = float(_args.get("turn", "0.55"))
		models.append(m)
		k += 1
	print("MODELS built in %d ms" % (Time.get_ticks_msec() - t0))
	var t := 0.0
	get_tree().process_frame.connect(func() -> void:
		var dt := get_process_delta_time()
		t += dt
		_pose_models(models, mode, t, dt))


func _pose_models(models: Array[DinoModel], mode: String, t: float, dt: float) -> void:
	for i in models.size():
		var m := models[i]
		match mode:
			"walk":
				m.animate(dt, 1.0, false, 0.0, false)
			"run":
				m.animate(dt, 2.0, false, 0.0, false)
			"graze":
				m.animate(dt, 0.0, true, 0.0, false)
			"sleep":
				m.animate(dt, 0.0, false, 0.0, true)
			"roar":
				if t > 0.5:
					m.roar()
				m.animate(dt, 0.0, false, 0.0, false)
			_:
				m.animate(dt, 0.0, false, 0.5 * sin(t * 0.5 + i), false)


func _fence_rect(p: Vector2i, q: Vector2i) -> void:
	var edges: Array[Vector3i] = []
	edges.append_array(map.fence_line_edges(p, Vector2i(q.x, p.y)))
	edges.append_array(map.fence_line_edges(Vector2i(q.x, p.y), q))
	edges.append_array(map.fence_line_edges(q, Vector2i(p.x, q.y)))
	edges.append_array(map.fence_line_edges(Vector2i(p.x, q.y), p))
	map.add_fences(edges)


func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var c := a
	out.append(c)
	while c != b:
		c += d
		out.append(c)
	return out


## A small working park: two enclosures either side of a main path, guest
## buildings, a ranger station, a lab and hatchery, and a safari loop.
func _build_demo() -> void:
	var cx := Game.map_cells / 2
	terrain.blend_rect(Rect2i(cx - 22, 8, 46, 38), 1.8, 5.0)
	terrain.apply_brush(Vector2(cx - 11, 23), 3.5, "flatten", 1.0, -1.4)
	if not _args.has("drypen"):
		terrain.apply_brush(Vector2(cx + 13, 23), 3.0, "flatten", 1.0, -1.4)
	map.add_paths(_line(Vector2i(cx, 13), Vector2i(cx, 41)))
	var b0 := Vector2i(cx + 2, 18)
	_fence_rect(Vector2i(cx - 18, 18), Vector2i(cx - 2, 38))
	_fence_rect(b0, Vector2i(cx + 18, 38))
	BuildTool.spawn_building("herbivore_feeder", Vector2i(cx - 6, 33))
	if not _args.has("breach"):
		BuildTool.spawn_building("carnivore_feeder", Vector2i(cx + 8, 32))
	BuildTool.spawn_building("viewing_platform", Vector2i(cx - 1, 28))
	BuildTool.spawn_building("viewing_platform", Vector2i(cx + 1, 30))
	BuildTool.spawn_building("food_stand", Vector2i(cx + 1, 14))
	BuildTool.spawn_building("restroom", Vector2i(cx - 2, 14))
	BuildTool.spawn_building("souvenir_shop", Vector2i(cx + 1, 10))
	BuildTool.spawn_building("shelter", Vector2i(cx - 2, 10))
	BuildTool.spawn_building("ranger_station", Vector2i(cx - 6, 14))
	BuildTool.spawn_building("fossil_lab", Vector2i(cx + 4, 14))
	BuildTool.spawn_building("hatchery", Vector2i(cx + 7, 14))
	# Safari loop: out from the station, through the herbivore enclosure and back.
	BuildTool.spawn_building("tour_station", Vector2i(cx - 2, 40))
	var track: Array[Vector2i] = []
	track.append_array(_line(Vector2i(cx - 3, 40), Vector2i(cx - 14, 40)))
	track.append_array(_line(Vector2i(cx - 14, 39), Vector2i(cx - 14, 30)))
	track.append_array(_line(Vector2i(cx - 13, 30), Vector2i(cx - 3, 30)))
	track.append_array(_line(Vector2i(cx - 3, 31), Vector2i(cx - 3, 39)))
	map.add_tracks(track)
	# A guest street south of the enclosures with one of each newer building.
	map.add_paths(_line(Vector2i(cx + 1, 41), Vector2i(cx + 24, 41)))
	var street := ["drinks_stand", "restaurant", "picnic_area", "garden", "cleaning_hut", "fossil_museum", "maintenance", "resort"]
	var sx := cx + 2
	for k in street.size():
		var t: String = street[k]
		var south := k % 2 == 1
		var b := _buy_building(t, Vector2i(sx, 42 if south else 39), t != "maintenance", false)
		if b != null and south:
			sx = b.origin.x + b.size.x + 1
	var growth := 0.0 if _args.has("juveniles") else 1.0
	var herd: Array[Dinosaur] = []
	for i in 4:
		herd.append(BuildTool.spawn_dino("edmontosaurus", Vector2i(cx - 12 + i * 2, 26 + (i % 2) * 2), 1.0, growth))
	var allo := BuildTool.spawn_dino("allosaurus", Vector2i(cx + 10, 26), 1.0, growth)
	map.ensure_regions()
	if _args.has("move-entrance"):
		# Re-site the gate west of the main path, facing east, and join it up.
		BuildTool.place_entrance(Vector2i(cx - 9, 8), 1)
		map.add_paths(_line(Vector2i(cx - 6, 9), Vector2i(cx - 1, 9)))
	if _args.has("breach"):
		for z in range(24, 30):
			map.remove_fence(Vector3i(b0.x, z, 1), true)
		allo.hunger = 0.7
	# A service road from the ranger station round the herbivore pen, with a gate into it.
	map.add_roads(_line(Vector2i(cx - 6, 16), Vector2i(cx - 20, 16)))
	map.add_roads(_line(Vector2i(cx - 20, 17), Vector2i(cx - 20, 40)))
	map.add_roads(_line(Vector2i(cx - 19, 28), Vector2i(cx - 16, 28)))
	# A high-security stretch on the herbivore pen's far side, so saves and screenshots include both kinds.
	map.upgrade_fences(map.fence_line_edges(Vector2i(cx - 18, 18), Vector2i(cx - 18, 30)))
	if _args.has("sick"):
		herd[0].make_sick()


# --- From-scratch economy test ------------------------------------------------
# A scripted player builds a modest starter park on a new map, paying full price
# for everything (including terraforming), then hatches Edmontosaurus as money
# allows. This, not the free --demo park, is what the economy is tuned against.

func _pay(amount: int, category := "Construction") -> bool:
	if Game.spend(amount, category, true):
		_scratch_spent += amount
		return true
	return false


func _buy_paths(cells: Array[Vector2i]) -> void:
	var ok: Array[Vector2i] = []
	for c in cells:
		if map.can_place_path(c):
			ok.append(c)
	if _pay(ok.size() * Game.COST_PATH):
		map.add_paths(ok)


func _buy_fence_rect(p: Vector2i, q: Vector2i) -> void:
	var edges: Array[Vector3i] = []
	for pair: Array in [[p, Vector2i(q.x, p.y)], [Vector2i(q.x, p.y), q], [q, Vector2i(p.x, q.y)], [Vector2i(p.x, q.y), p]]:
		for e in map.fence_line_edges(pair[0], pair[1]):
			if map.can_place_fence(e):
				edges.append(e)
	if _pay(edges.size() * Game.COST_FENCE):
		map.add_fences(edges)


## Terraforming, charged like the brush tool: $10 per step, a step moving about 3 m of height in total.
func _buy_terrain(edit: Callable) -> void:
	var before := terrain.heights.duplicate()
	edit.call()
	var moved := 0.0
	for i in before.size():
		moved += absf(terrain.heights[i] - before[i])
	_pay(ceili(moved / 3.0) * Game.COST_TERRAIN)


## Buys a building at the first valid spot near `want`.
func _buy_building(type: String, want: Vector2i, needs_path := true, pay := true) -> Building:
	if pay and not Game.research.is_unlocked(type):
		print("SCRATCH %s is not unlocked yet" % type)
		return null
	var size := Building.footprint(type, 0)
	for radius in 4:
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dz)) != radius:
					continue
				var o := want + Vector2i(dx, dz)
				if not map.footprint_ok(o, size):
					continue
				if needs_path and not map.footprint_touches_path(o, size):
					continue
				if not pay or _pay(int(Game.BUILDINGS[type]["cost"])):
					return BuildTool.spawn_building(type, o)
				return null
	print("SCRATCH could not place ", type)
	return null


func _build_scratch() -> void:
	var cx := LANDING.x
	BuildTool.place_entrance(LANDING + Vector2i(-1, -2))
	# Level a site north of the gate and dig a pond for the herd.
	_buy_terrain(func() -> void: terrain.blend_rect(Rect2i(cx - 20, 8, 34, 26), 1.6, 4.0))
	_scratch_pen = Vector2i(cx - 10, 20)
	_buy_terrain(func() -> void: terrain.apply_brush(Vector2(_scratch_pen.x - 3, _scratch_pen.y + 4), 3.0, "flatten", 1.0, -1.4))
	_buy_paths(_line(Vector2i(cx, LANDING.y + 1), Vector2i(cx, 32)))
	# One 20 x 20 enclosure west of the path: room for 8 Edmontosaurus.
	_buy_fence_rect(Vector2i(cx - 21, 11), Vector2i(cx - 1, 31))
	_buy_building("herbivore_feeder", _scratch_pen + Vector2i(4, -4), false)
	_buy_building("hatchery", Vector2i(cx + 3, 10), false)
	_buy_building("food_stand", Vector2i(cx + 1, 14))
	_buy_building("restroom", Vector2i(cx + 1, 18))
	if not _args.has("noplatform"):
		_buy_building("viewing_platform", Vector2i(cx - 1, 22) + Vector2i(1, 0))
	_buy_building("drinks_stand", Vector2i(cx + 1, 16))
	_buy_building("picnic_area", Vector2i(cx + 1, 20))
	print("SCRATCH starter park cost $%d" % _scratch_spent)


func _scratch_step() -> void:
	var r := Game.research
	for sp: String in r.hatchlings.duplicate():
		if r.take_ready(sp):
			var c := map.nearest_walkable(_scratch_pen + Vector2i(randi_range(-4, 4), randi_range(-4, 4)))
			BuildTool.spawn_dino(sp, c, float(r.genome[sp]), 0.0)
	var herd := 0
	for d in Game.dinosaurs:
		if not d.dead:
			herd += 1
	herd += r.eggs.size() + r.hatchlings.size()
	# Park development, cheapest first, keeping a reserve for the herd.
	if r.project.is_empty():
		for id: String in ["sanitation", "engineering", "guest_services", "catering", "hospitality"]:
			if not r.unlocked.has(id):
				if r.project_problem(id) == "" and Game.money > int(Game.TECH[id]["cost"]) + 20000:
					r.start_project(id)
				break
	# A sensible player adds cleaners and mechanics once the herd is in.
	if Game.day >= 2 and r.is_unlocked("cleaning_hut") and Game.count_buildings("cleaning") == 0 and Game.money > 30000:
		_buy_building("cleaning_hut", Vector2i(LANDING.x + 1, 24))
	if Game.day >= 2 and r.is_unlocked("maintenance") and Game.count_buildings("maintenance") == 0 and Game.money > 40000:
		_buy_building("maintenance", Vector2i(LANDING.x + 4, 28), false)
	if Game.day >= 4 and r.is_unlocked("resort") and Game.count_buildings("resort") == 0 and Game.money > 150000:
		_buy_building("resort", Vector2i(LANDING.x + 2, 31))
	# Keep $15k in reserve; grow the herd to what the enclosure can hold.
	if herd < 8 and Game.money > 6000 + 15000 and r.hatch_problem("edmontosaurus") == "":
		r.hatch("edmontosaurus")


## Sends dig teams and hatches whatever the labs unlock, releasing hatchlings
## into the herbivore enclosure.
func _research_test_step() -> void:
	var r := Game.research
	var sites: Array = Game.DIG_SITES.keys()
	if r.expeditions.size() < Research.MAX_EXPEDITIONS:
		r.send(sites[(r.completed + r.expeditions.size()) % sites.size()])
	for sp: String in Game.SPECIES:
		if sp != "edmontosaurus" and r.hatch_problem(sp) == "" and Game.species_on_show().get(sp, false) == false and r.ready_count(sp) == 0:
			var incubating := false
			for egg in r.eggs:
				if egg["species"] == sp:
					incubating = true
			if not incubating:
				r.hatch(sp)
	for sp: String in r.hatchlings.duplicate():
		if r.take_ready(sp):
			var carn: bool = Game.SPECIES[sp]["diet"] == "carnivore"
			var c := Vector2i(Game.map_cells / 2 + (8 if carn else -8) + randi_range(-3, 3), 28 + randi_range(-3, 3))
			BuildTool.spawn_dino(sp, map.nearest_walkable(c), float(r.genome[sp]), 0.0)


## --bench: times the work that grows with the map (printed in milliseconds).
func _bench() -> void:
	var t := Time.get_ticks_usec()
	map._regions_dirty = true
	map.ensure_regions()
	var regions := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	map.tree_dirty_all = true
	map.fence_dirty_all = true
	visuals._rebuild_trees()
	var trees := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	visuals._rebuild_fences()
	var fences := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	map.rebuild_all()
	var graphs := (Time.get_ticks_usec() - t) / 1000.0
	print("BENCH cells=%d regions=%.1f trees=%.1f fences=%.1f graphs=%.1f ms" % [map.n, regions, trees, fences, graphs])


func _checksum() -> String:
	var pos := 0.0
	var needs := 0.0
	for d in Game.dinosaurs:
		pos += d.position.x + d.position.z
		needs += d.hunger + d.thirst + d.health + d.growth + d.age
	var paths := 0
	var roads := 0
	var tracks := 0
	var trees := 0
	for i in map.n * map.n:
		paths += map.path[i]
		roads += map.road[i]
		tracks += map.track[i]
		trees += map.tree[i]
	var genome := 0.0
	for sp: String in Game.research.genome:
		genome += float(Game.research.genome[sp])
	var high := 0
	for e in map.all_fence_edges():
		if map.edge_kind(e) == ParkMap.FENCE_HIGH:
			high += 1
	var project := "-" if Game.research.project.is_empty() else "%s:%.1f" % [Game.research.project["id"], float(Game.research.project["left"])]
	return "money=%d day=%d buildings=%d dinos=%d fences=%d paths=%d tracks=%d trees=%d pos=%.1f needs=%.2f genome=%.2f feedback=%d objectives=%d unlocked=%d project=%s high_fences=%d broken=%d roads=%d" % [
		Game.money, Game.day, Game.buildings.size(), Game.dinosaurs.size(), map.all_fence_edges().size(),
		paths, tracks, trees, pos, needs, genome, Game.feedback.size(), Game.events.completed.size(),
		Game.research.unlocked.size(), project, high, map.broken.size(), roads]


func _report_day(day: int) -> void:
	var states := {}
	var comfort := 0.0
	var alive := 0
	var sick := 0
	for d in Game.dinosaurs:
		var s := d.state_name()
		states[s] = states.get(s, 0) + 1
		if not d.dead:
			alive += 1
			comfort += d.comfort
			sick += 1 if d.sick else 0
	var genome: Array[String] = []
	for sp: String in Game.research.genome:
		genome.append("%s:%d" % [sp.substr(0, 4), int(float(Game.research.genome[sp]) * 100.0)])
	var riders := 0
	for v in Game.staff.vehicles:
		riders += v.riders.size()
	print("DAY %d money=%d profit=%d guests=%d/%d rating=%.2f deaths=%d | dinos=%d species=%d comfort=%.2f sick=%d %s | %s broken=%d damaged=%d returned=%d jeeps=%d riding=%d | genome %s exp=%d | goals=%d draws=%d" % [
		day, Game.money, Game.last_profit, Game.visitors.size(), Game.visitors_total, Game.rating, Game.visitor_deaths,
		alive, Game.species_on_show().size(), comfort / maxf(1.0, alive), sick, states,
		Game.events.weather, map.broken.size(), map.damaged.size(), Game.staff.returned, Game.staff.vehicles.size(), riders,
		" ".join(genome), Game.research.completed, Game.events.completed.size(),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	if _args.has("dinos"):
		for d in Game.dinosaurs:
			var home_public := d.home_cell != ParkMap.NO_CELL and map.is_region_public(map.region_of(d.home_cell))
			print("  %s %s loose=%s carried=%s sleep=%.0f home=%s home_public=%s cell=%s hunger=%.2f health=%.2f" % [d.display_name, d.state_name(), d.loose, d.carried, d.sleep_left, d.home_cell, home_public, d.cell(), d.hunger, d.health])
		for v in Game.staff.vehicles:
			print("  jeep %s: %s phase=%s" % [v.kind, v.status, v.phase])
	if _args.has("scratch"):
		var parts: Array[String] = []
		for k: String in Game.finance_yesterday:
			parts.append("%s %+d" % [k, int(Game.finance_yesterday[k])])
		print("  yesterday: ", ", ".join(parts))
		var rep := ParkSim.report()
		print("  attraction %.1f cap %d arrivals/day %d" % [rep["attraction"], rep["cap"], roundi(float(rep["rate"]) * Game.DAY_LENGTH)])
	if _args.has("guests"):
		print(hud.guests_tooltip())
	if _args.has("scratch") or _args.has("crowd"):
		var staying := 0
		for v in Game.visitors:
			if v.staying:
				staying += 1
		var ls := map.litter_stats()
		var broken_b := 0
		for b in Game.buildings:
			if b.broken:
				broken_b += 1
		print("  resort guests %d, littered tiles %d%%, broken buildings %d, cleaners %d, frame %.2f ms (max %.1f)" % [staying, roundi(ls.y * 100.0), broken_b, Game.staff.cleaners.size(), _frame_ms_avg, _frame_ms_max])
		# Parties: how many, their make-up, and whether followers keep up.
		var kinds := {}
		var members := 0
		var leaders := 0
		var children := 0
		var near := 0
		var seen := 0
		for v in Game.visitors:
			if v.age_group == "Child":
				children += 1
			if v.party == null:
				continue
			if v.party.leader == v:
				leaders += 1
				members += v.party.size()
				kinds[v.party.kind] = int(kinds.get(v.party.kind, 0)) + 1
			elif v.is_follower() and not v.hidden:
				seen += 1
				if v.position.distance_to(v.party.leader.position) < 3.0:
					near += 1
		print("  parties %d, mean size %.2f, children %d%%, followers within 3 m of leader %d%% (of %d), kinds %s" % [
			leaders, float(members) / maxf(1.0, leaders), roundi(100.0 * children / maxf(1.0, Game.visitors.size())),
			roundi(100.0 * near / maxf(1.0, seen)), seen, kinds])
		_frame_ms_max = 0.0
		var shown := 0
		for v in Game.visitors:
			if v.staying and shown < 3:
				shown += 1
				print("    %s (%s %s): %d nights: %s" % [v.display_name, v.age_group, v.origin, v.nights, "; ".join(v.stay_reasons)])
	if _args.has("feedback"):
		var s := Game.feedback_summary()
		print("  parts: ", s["parts"], " stars ", Game.star_counts())
		for a: Array in Game.rating_advice():
			print("  -%.1f %s" % [a[0], a[1]])
		for t: Array in s["thoughts"]:
			print("  %3d%% %s" % [int(float(t[1]) * 100.0), Game.thought_text(t[0])])
