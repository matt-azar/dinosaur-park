class_name RestTest
extends RefCounted
## --resttest: a park of everything that is neither a guest nor an animal,
## for the tick's two-frame-rate check (docs/perf/tick-rest.md).
##
## `build` lays out, before the first tick, a park with no gate and no
## animals: paths with litter on them, a road with a bus depot and two stops,
## a tour loop, a fenced field with three sections of fence damaged, gardens,
## lodges, and one of each building that employs somebody (cleaners,
## landscapers, guest services, security with its cart, rangers, mechanics, a
## paramedic, a helicopter, Dave and Paula). A restaurant has broken down and
## a guest is making a scene in it, and a severe storm is on its way, so that
## the trucks, the cart and the lightning all have work.
##
## Everything in it steps on the tick, so `run_all.sh` runs
##
##   SAME 30 144 --resttest --speed=4 --ticks=N --unlocked
##
## and the two runs must print the same `TICKS` line: `sum` is this park's
## checksum (the clock, the money, the weather, every vehicle's and every
## walker's place and state, the litter, the fences, the grass), which
## `main._checksum` hands over with --resttest. A difference means something
## per frame changed simulated state (or drew from the same random numbers
## as code that runs per frame).


static func build(main: Node) -> void:
	var map: ParkMap = Game.map
	var terrain: Terrain = Game.terrain
	var cx := Game.map_cells / 2
	terrain.blend_rect(Rect2i(cx - 32, 8, 60, 44), 1.8, 5.0)
	Game.research.unlock_all()
	# Paths: a main walk south from the landing, and a cross walk.
	map.add_paths(main._line(Vector2i(cx, 10), Vector2i(cx, 46)))
	map.add_paths(main._line(Vector2i(cx - 21, 28), Vector2i(cx + 20, 28)))
	# A road down the west side with the bus depot on it and two stops between
	# it and a walk, and the ranger station and the workshop beside its branch.
	map.add_roads(main._line(Vector2i(cx - 24, 12), Vector2i(cx - 24, 46)))
	map.add_roads(main._line(Vector2i(cx - 23, 12), Vector2i(cx - 6, 12)))
	map.add_paths(main._line(Vector2i(cx - 21, 14), Vector2i(cx - 21, 44)))
	for row: Array in [["bus_depot", Vector2i(cx - 28, 16)], ["bus_stop", Vector2i(cx - 23, 22)], ["bus_stop", Vector2i(cx - 23, 40)],
			["ranger_station", Vector2i(cx - 14, 14)], ["maintenance", Vector2i(cx - 8, 14)]]:
		BuildTool.spawn_building(String(row[0]), row[1])
	# One of each building that employs somebody, along the walks.
	var spots := {
		"park_hq": Vector2i(cx + 2, 12), "fossil_lab": Vector2i(cx + 3, 18), "cleaning_hut": Vector2i(cx - 3, 18),
		"landscaping_shed": Vector2i(cx - 3, 23), "guest_office": Vector2i(cx + 3, 23), "security_post": Vector2i(cx + 6, 30),
		"first_aid": Vector2i(cx - 6, 30), "helipad": Vector2i(cx + 12, 30), "staff_lodge": Vector2i(cx - 12, 30),
		"restaurant": Vector2i(cx + 3, 36), "garden": Vector2i(cx - 3, 36), "flower_garden": Vector2i(cx - 3, 41),
		"tour_station": Vector2i(cx + 3, 42), "souvenir_shop": Vector2i(cx + 16, 26),
	}
	for type: String in spots:
		if type == "park_hq" and Game.count_buildings("hq") > 0:
			continue
		if main._place_near(type, spots[type], 8) == null:
			print("RESTTEST could not place %s" % type)
	main._place_near("cleaning_hut", Vector2i(cx + 14, 30), 8)
	main._place_near("staff_lodge", Vector2i(cx - 16, 26), 8)
	# A tour loop from the station, and a fenced field east of the main walk.
	var st: Building = null
	for b in Game.buildings:
		if b.type == "tour_station":
			st = b
	if st != null:
		var o := st.origin + Vector2i(st.size.x + 1, 0)
		var track: Array[Vector2i] = []
		track.append_array(main._line(o, o + Vector2i(10, 0)))
		track.append_array(main._line(o + Vector2i(10, 1), o + Vector2i(10, 6)))
		track.append_array(main._line(o + Vector2i(9, 6), o + Vector2i(0, 6)))
		track.append_array(main._line(o + Vector2i(0, 5), o + Vector2i(0, 1)))
		map.add_tracks(track)
	main._fence_rect(Vector2i(cx + 8, 12), Vector2i(cx + 22, 24))
	map.ensure_regions()
	var edges := map.all_fence_edges()
	for k in 3:
		if edges.size() > k * 7:
			map.damage_fence(edges[k * 7], 60.0)
	# Litter on the walks, a breakdown, a scene and a storm.
	for c: Vector2i in main._line(Vector2i(cx, 12), Vector2i(cx, 44)):
		if (c.y * 7 + c.x) % 3 == 0:
			map.add_litter(c, 1.0 + float(c.y % 3) * 0.5)
	for b in Game.buildings:
		if b.type == "restaurant":
			b.set_broken(true)
			Game.security.start_scene(b)
	Game.events.force_storm(240.0, 0.95)
	print("RESTTEST park: %d buildings, %d fence sections, litter %.1f" % [Game.buildings.size(), edges.size(), map.litter_stats().x])


## The park's state, as much of it as the kinds in it have: one number a
## group, so that a difference says where to look.
static func sum() -> String:
	Eased.restore()   # what is summed is where the simulation has things, not where the last frame drew them
	var map: ParkMap = Game.map
	var staff := Game.staff
	var clock := [Game.day, Game.day_time, Game.money, Game.night_left]
	var ev := Game.events
	var weather := [ev.weather, ev.severity, ev.storm, ev.cloud, ev._left, ev._next, ev.completed.size()]
	var vehicles := []
	for v in Vehicle.all:
		if is_instance_valid(v) and not v.is_queued_for_deletion():
			vehicles.append([v.kind, v.phase, v.status, v.position, v._heading, v.drive.speed, v.job.get("type", "")])
	var walkers := []
	for list: Array in [staff.cleaners, staff.gardeners, staff.surveyors, staff.guards, staff.managers, staff.paleontologists, staff.shifts.commuters]:
		walkers.append(list.size())
		for w: Node3D in list:
			walkers.append([w.position, w.rotation.y, String(w.get("status"))])
	var crews := []
	for m in Game.medical.medics:
		crews.append([m.position, m._heading, m.phase, m.status])
	for h in Game.medical.helis:
		crews.append([h.position, h._heading, h.phase, h.rotor])
	for c in Game.security.carts:
		crews.append([c.position, c._heading, c.phase, c.status])
	var sec := Game.security
	var crime := [sec.settled, sec.ignored, sec.thefts, sec.prevented, sec.losses, sec.scenes.size()]
	var litter := 0.0
	for i in map.n * map.n:
		litter += map.litter[i]
	var grass := 0.0
	for b in staff.grounds.n * staff.grounds.n:
		grass += staff.grounds.length(b)
	var broken := 0
	for b in Game.buildings:
		broken += 1 if b.broken else 0
	var hp := 0.0
	for e in map.all_fence_edges():
		hp += map.edge_hp(e)
	var hired := []
	for k in Staff.kinds():
		hired.append(staff.employed(k))
	var research := [Game.research.completed, Game.research.projects_done, Game.research.fossils.values(), Game.research.genome.values(), Game.research._lab_progress]
	return "rest day=%d time=%.6f money=%d weather=%s/%d clock=%d vehicles=%d/%d walkers=%d/%d crews=%d/%d security=%d litter=%.4f grass=%.4f fences=%d/%.2f broken=%d/%d hired=%d returned=%d reputation=%.6f research=%d advice=%d" % [
		Game.day, Game.day_time, Game.money, ev.weather, hash(weather), hash(clock), Vehicle.all.size(), hash(vehicles),
		staff.shifts.commuters.size(), hash(walkers), crews.size(), hash(crews), hash(crime), litter, grass,
		map.all_fence_edges().size(), hp, map.broken.size(), broken, hash(hired), staff.returned,
		Game.marketing.reputation, hash(research), Game.manager.items.size() * 1000 + Game.manager.reviews]
