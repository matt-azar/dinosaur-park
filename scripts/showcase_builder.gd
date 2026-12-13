extends Node
## --makeshowcase=PATH (headless; added by main.gd only with that flag): builds
## the browser version's showcase park and writes it to PATH as an ordinary
## save file (2026-12-13: a small park about halfway developed, for the
## browser build; the layout and what "halfway" means are ours, see "Small
## showcase park" in docs/main-menu.md). The shipped file is
## assets/parks/showcase_small.json:
##
##   godot --headless --path . --fixed-fps 60 -- --makeshowcase=assets/parks/showcase_small.json --nodraw
##
## A new Small island (CELLS) on a fixed seed (SEED), a scripted player who
## pays full price for everything through main's scratch helpers (`_buy_*`,
## Game.spend), and the real game run day by day: dig teams, Fossil Labs,
## paleontology studies, park development, eggs hatched and released, guests.
## Nothing is unlocked or decoded by hand. At DAY, SAVE_TIME it checks that
## the island's story has not begun (the journal's own first entry is cleared,
## so the plot is a new park's), writes the file and quits. `--fixed-fps 60`
## makes the same park every time. Without --cells/--seed the island is
## chosen here (the scene is reloaded once with it).

const SEED := 8
const CELLS := 128
const DAY := 20              # the day the park is saved on
const SAVE_TIME := 0.3       # in the morning, so the player has the day ahead
const NAME := "Showcase park"
## Money kept back: from what makes the park grow (eggs, exhibits, the
## studies and digs they need), and from everything else.
const FLOOR := 8000
const SPARE := 50000
## How many of each species the park keeps, in the order they are hatched.
const HERD := {"edmontosaurus": 6, "deinosuchus": 2, "thescelosaurus": 4, "stegosaurus": 2}
## Paleontology in this order: the embryologies up the chain to the
## Stegosaurus (the Deinonychus's is on the way: its eggs are left to the
## player), with Kestrel Ridge's survey while the genomes come in; then the
## next steps (Saltmarsh, a third dig team), which the player carries on.
const STUDIES: Array[String] = ["embryo_deinonychus", "survey_kestrel", "embryo_thescelosaurus", "embryo_deinosuchus", "embryo_stegosaurus", "survey_saltmarsh", "field_camp"]
const LATER := "survey_saltmarsh"   # this study and those after it wait for SPARE
## Park development, 5 of Game.TECH's 13 (and LAST_PROJECT under way). The
## rest is left to the player.
const PROJECTS: Array[String] = ["engineering", "sanitation", "medical", "guest_services", "catering"]
## Started on the last morning, so one is under way in the save.
const LAST_PROJECT := "exhibits"

var main: Node
var args: Dictionary
var out_path := ""
var _frame := 0
var _t := 0.0
var _built := false
var _done := false
var _titan := false          # the giant came (the run is no good then)
var _day := 0
var _lx := 64                # the landing's column (main.LANDING.x)

# The exhibits: fence corners, where hatchlings are let out.
var _west_p := Vector2i.ZERO      # herbivores round the big lake
var _west_q := Vector2i.ZERO
var _lagoon_p := Vector2i.ZERO    # crocodiles: the small lake, dug wider
var _lagoon_q := Vector2i.ZERO
var _meadow_p := Vector2i.ZERO    # stegosaurs east of it, a pond dug for them
var _meadow_q := Vector2i.ZERO
var _has_lagoon := false
var _has_meadow := false


func _init(m: Node, a: Dictionary) -> void:
	main = m
	args = a
	out_path = String(a.get("makeshowcase", ""))
	if out_path == "" or out_path == "1":
		out_path = "res://assets/parks/showcase_small.json"


func _process(delta: float) -> void:
	_frame += 1
	if _done:
		return
	if _frame == 1:
		if not _right_island():
			return
		_build()
		return
	if Game.titan != null and Game.titan.active():
		_titan = true
	_t -= Game.sim_dt(delta)
	if _t <= 0.0:
		_t = 2.0
		_step()
	if Game.day != _day:
		_day = Game.day
		_report_line()
	if Game.day >= DAY and Game.day_time >= SAVE_TIME:
		_finish()


## The island must be the showcase's: a new park on CELLS cells from SEED.
func _right_island() -> bool:
	var ok := true
	if Sim._fixed_fps <= 0:
		print("MAKESHOWCASE FAIL: run with the engine's --fixed-fps 60 (before --), or the park is not the same each time")
		ok = false
	if Game.map.n == CELLS and Game.island_seed == SEED and not main._loaded and not main._args.has("demo") and not main._args.has("scratch"):
		if ok:
			return true
	elif not args.has("seed") and not args.has("cells") and not main._loaded and Game.test_state.get("makeshowcase", 0) == 0:
		# Pick the island ourselves: once, with the seed and size the title would pass.
		Game.test_state = {"makeshowcase": 1}
		Game.pending_seed = SEED
		Settings.map_size = Game.MAP_SIZES.find(CELLS)   # for this run only: not saved
		get_tree().reload_current_scene.call_deferred()
		_done = true
		return false
	else:
		print("MAKESHOWCASE FAIL: the showcase is a new park on --cells=%d --seed=%d (no --demo, --scratch or --load)" % [CELLS, SEED])
	_done = true
	get_tree().quit(1)
	return false


func _r(type: String, want: Vector2i, needs_path := true) -> Building:
	var b: Building = main._buy_building(type, want, needs_path)
	if _built:
		print("MAKESHOWCASE day %d: %s %s, $%d left" % [Game.day, type, "built" if b != null else "FAILED", Game.money])
	return b


func _path(a: Vector2i, b: Vector2i) -> void:
	main._buy_paths(main._line(a, b))


# --- Day one -----------------------------------------------------------------

## What the player builds on the first morning (all bought at full price):
## the gate and headquarters (free), the avenue north between the two lakes,
## a street of staff and research buildings east of the gate, the first
## amenities, and the herbivore exhibit round the big lake.
func _build() -> void:
	Game.test_state = {}
	Game.set_speed(4.0)
	_lx = main.LANDING.x
	var x := _lx
	var gate: Vector2i = main.LANDING
	# Fence corners (the far corner is one past the last cell inside).
	_west_p = Vector2i(x - 28, 22)
	_west_q = Vector2i(x - 1, 57)
	_lagoon_p = Vector2i(x + 2, 25)
	_lagoon_q = Vector2i(x + 23, 48)
	_meadow_p = Vector2i(x + 26, 25)
	_meadow_q = Vector2i(x + 43, 46)
	BuildTool.place_entrance(BuildTool.entrance_origin(gate))
	_r("park_hq", Vector2i(x + 2, 9), false)
	# The avenue north from the gate, the staff street east of it, and a path
	# along the herbivores' south fence.
	_path(gate, Vector2i(x, 62))
	_path(Vector2i(x + 1, 12), Vector2i(x + 20, 12))
	_path(Vector2i(x - 1, 20), Vector2i(x - 28, 20))
	# Something to eat and drink, and a restroom, by the gate.
	_r("food_stand", Vector2i(x - 2, 9))
	_r("drinks_stand", Vector2i(x - 1, 12))
	_r("restroom", Vector2i(x - 2, 14))
	_r("picnic_area", Vector2i(x - 2, 17))
	# Research: the Fossil Lab and the Hatchery on the staff street.
	_r("fossil_lab", Vector2i(x + 6, 10))
	_r("hatchery", Vector2i(x + 9, 10))
	# The herbivore exhibit: the big lake and the meadows round it.
	main._buy_fence_rect(_west_p, _west_q)
	_r("herbivore_feeder", Vector2i(x - 8, 27), false)
	_r("viewing_platform", Vector2i(x - 1, 29))
	_r("viewing_platform", Vector2i(x - 1, 45))
	_r("viewing_platform", Vector2i(x - 15, 21))
	Game.map.ensure_regions()
	_built = true
	print("MAKESHOWCASE day one: spent $%d, $%d left" % [main._scratch_spent, Game.money])


## The stegosaurs' meadow, east of the lagoon: the path out to it along the
## lagoon's south side and up between the two, a pond dug for them.
func _build_meadow() -> void:
	var x := _lx
	_path(Vector2i(x + 1, 23), Vector2i(x + 42, 23))
	_path(Vector2i(x + 24, 24), Vector2i(x + 24, 47))
	main._buy_terrain(func() -> void: Game.terrain.apply_brush(Vector2(x + 31, 33), 3.0, "flatten", 1.0, -1.4))
	main._buy_fence_rect(_meadow_p, _meadow_q)
	_r("herbivore_feeder", Vector2i(x + 35, 29), false)
	_r("viewing_platform", Vector2i(x + 25, 31))
	_r("viewing_platform", Vector2i(x + 25, 40))
	_r("viewing_platform", Vector2i(x + 32, 24))
	_r("drinks_stand", Vector2i(x + 22, 21))
	Game.map.ensure_regions()
	_has_meadow = true
	print("MAKESHOWCASE day %d: stegosaur meadow built, $%d left" % [Game.day, Game.money])


## The crocodiles' lagoon: the small lake beside the avenue, dug out to more
## than the open water a Deinosuchus likes, with a Livestock Feeder.
func _build_lagoon() -> void:
	var x := _lx
	_r("ranger_station", Vector2i(x + 12, 10))
	_path(Vector2i(x + 1, 23), Vector2i(x + 23, 23))
	for dig: Vector3 in [Vector3(x + 13, 37, 4.0), Vector3(x + 11, 31, 3.5), Vector3(x + 9, 42, 3.0)]:
		main._buy_terrain(func() -> void: Game.terrain.apply_brush(Vector2(dig.x, dig.y), dig.z, "flatten", 1.0, -1.6))
	main._buy_fence_rect(_lagoon_p, _lagoon_q)
	_r("carnivore_feeder", Vector2i(x + 18, 43), false)
	_r("viewing_platform", Vector2i(x + 1, 33))
	_r("viewing_platform", Vector2i(x + 1, 41))
	_r("viewing_platform", Vector2i(x + 12, 24))
	Game.map.ensure_regions()
	var water := 0
	for z in range(_lagoon_p.y, _lagoon_q.y):
		for wx in range(_lagoon_p.x, _lagoon_q.x):
			if Game.map.is_water(Vector2i(wx, z)):
				water += 1
	_has_lagoon = true
	print("MAKESHOWCASE day %d: the lagoon built (%d cells of water), $%d left" % [Game.day, water, Game.money])


# --- Every two game-seconds ----------------------------------------------------

## What makes the park grow comes first (hatchlings out, eggs, the next
## exhibit, the studies and digs that lead to the next species, and the
## mechanics who keep the stands open), keeping FLOOR in hand. Park
## development and the other buildings wait until the crocodiles are in, and
## then for SPARE to spare: a park this size earns little until it has them.
func _step() -> void:
	if not _built:
		return
	var r := Game.research
	_release()
	_eggs()
	if r.can_breed("deinosuchus") and not _has_lagoon and Game.money > 17000 + FLOOR:
		_build_lagoon()
	if _crocs_in() and r.can_breed("stegosaurus") and not _has_meadow and Game.money > 12000 + FLOOR:
		_build_meadow()
	# Paleontology: the first study on the list that can start.
	if r.study.is_empty():
		for id in STUDIES:
			var later: bool = STUDIES.find(id) >= STUDIES.find(LATER)
			if later and not _has_meadow:
				continue
			if r.study_problem(id) == "" and Game.money > int(Game.PALEO[id]["cost"]) + (SPARE if later else FLOOR):
				r.start_study(id)
				break
	_digs()
	# Park development, in order, one at a time: mechanics first.
	if r.project.is_empty():
		for id in PROJECTS:
			if not r.unlocked.has(id):
				var first := PROJECTS.find(id) == 0
				if (first or _crocs_in()) and r.project_problem(id) == "" and Game.money > int(Game.TECH[id]["cost"]) + (FLOOR * 2 if first else SPARE):
					r.start_project(id)
				break
	if Game.day >= DAY and r.project.is_empty() and r.project_problem(LAST_PROJECT) == "":
		r.start_project(LAST_PROJECT)
	_buildings()
	# The ticket: whatever the park manager advises (his one click).
	for it: Dictionary in Game.manager.items:
		if String(it["id"]) == "fee":
			Game.manager.apply("fee")
			print("MAKESHOWCASE day %d: ticket set to $%d on Dave's advice" % [Game.day, Game.entrance_fee])
			break


## Both crocodiles hatched (the park's big draw).
func _crocs_in() -> bool:
	var n := 0
	for d in Game.dinosaurs:
		if not d.dead and d.species == "deinosuchus":
			n += 1
	return n >= int(HERD["deinosuchus"])


## Dig teams where the fossils for the next species are, until the
## Stegosaurus can be hatched; then one team at a time to Saltmarsh for the
## Allosaurus, the species after it, once that is open, short of its first egg
## (the player's next goal).
func _digs() -> void:
	var r := Game.research
	if r.expeditions.size() >= r.max_expeditions() or Game.count_buildings("lab") == 0:
		return
	var site := ""
	var keep := FLOOR
	if not r.can_hatch("deinonychus") or not r.can_hatch("thescelosaurus") or not r.site_open("kestrel"):
		site = "ashfall"
	elif not r.can_hatch("deinosuchus"):
		site = "kestrel"
	elif _crocs_in() and not r.can_hatch("stegosaurus"):
		site = "kestrel"
		keep = 20000
	elif r.site_open("saltmarsh") and r.expeditions.is_empty() and float(r.genome.get("allosaurus", 0.0)) < Game.HATCH_GENOME:
		site = "saltmarsh"
		keep = SPARE
	if site != "" and r.send_problem(site) == "" and Game.money > int(Game.DIG_SITES[site]["cost"]) + keep:
		r.send(site)


## What a sensible player adds as projects finish and money comes in: the
## maintenance workshop first (a broken stand stays broken without one), the
## rest once the crocodiles are in, one at a time with SPARE to spare.
func _buildings() -> void:
	var r := Game.research
	var x := _lx
	if r.is_unlocked("maintenance") and Game.count_buildings("maintenance") == 0 and Game.money > 5000 + FLOOR:
		_r("maintenance", Vector2i(x + 17, 13), false)
	if not _crocs_in() or Game.money < SPARE:
		return
	if Game.count_buildings_of_type("herbivore_feeder") < 2:
		_r("herbivore_feeder", Vector2i(x - 22, 32), false)   # the thescelosaurs are coming
	elif Game.count_buildings("landscaping") == 0:
		_r("landscaping_shed", Vector2i(x + 2, 13))
	elif r.is_unlocked("cleaning_hut") and Game.count_buildings("cleaning") == 0:
		_r("cleaning_hut", Vector2i(x + 5, 13))
	elif r.is_unlocked("first_aid") and Game.count_buildings("clinic") == 0:
		_r("first_aid", Vector2i(x + 11, 13))
	elif Game.count_buildings_of_type("picnic_area") < 2:
		# At the avenue's north end: somewhere to sit, a drink and a restroom.
		_r("picnic_area", Vector2i(x - 2, 59))
		_r("drinks_stand", Vector2i(x - 1, 61))
		_r("restroom", Vector2i(x + 1, 59))
	elif r.is_unlocked("souvenir_shop") and Game.count_buildings_of_type("souvenir_shop") == 0:
		_r("souvenir_shop", Vector2i(x + 1, 15))
	elif Game.count_buildings("guest_services") == 0:
		_r("guest_office", Vector2i(x + 8, 13))
	elif r.is_unlocked("garden") and Game.count_buildings_of_type("garden") == 0:
		_r("garden", Vector2i(x + 1, 18))
		_r("garden", Vector2i(x - 2, 60))


## Eggs, a species at a time in HERD's order, keeping FLOOR back.
func _eggs() -> void:
	var r := Game.research
	var counts := {}
	for d in Game.dinosaurs:
		if not d.dead:
			counts[d.species] = int(counts.get(d.species, 0)) + 1
	for e: Dictionary in r.eggs:
		counts[e["species"]] = int(counts.get(e["species"], 0)) + 1
	for sp: String in r.hatchlings:
		counts[sp] = int(counts.get(sp, 0)) + 1
	for sp: String in HERD:
		if int(counts.get(sp, 0)) >= int(HERD[sp]) or not r.can_breed(sp):
			continue
		if _home_ready(sp) and r.hatch_problem(sp) == "" and Game.money > int(Game.SPECIES[sp]["cost"]) + FLOOR:
			r.hatch(sp)
		return   # one species at a time: the next waits for this one's herd


func _home_ready(sp: String) -> bool:
	match sp:
		"thescelosaurus":
			return _crocs_in()   # the crocodiles first: they draw the most
		"deinosuchus":
			return _has_lagoon
		"stegosaurus":
			return _has_meadow
	return true


## Hatchlings are let out in their exhibits.
func _release() -> void:
	var r := Game.research
	for sp: String in r.hatchlings.duplicate():
		var at := _release_cell(sp)
		if at == ParkMap.NO_CELL or not r.take_ready(sp):
			continue
		var d := BuildTool.spawn_dino(sp, at, float(r.genome[sp]), 0.0)
		if d.loose:
			print("MAKESHOWCASE FAIL: %s was let out loose at %s" % [d.display_name, at])


func _release_cell(sp: String) -> Vector2i:
	var x := _lx
	var k := Game.dinosaurs.size() % 5
	var c := Vector2i(x - 10 - k * 2, 26 + k)   # the herbivores' meadow, south of the lake
	match sp:
		"stegosaurus":
			c = Vector2i(x + 30 + k, 28 + k)
		"deinosuchus":
			c = Vector2i(x + 18 + k, 36 + k)
	return Game.map.nearest_walkable(c)


# --- Reporting and the save ----------------------------------------------------

func _report_line() -> void:
	var r := Game.research
	var sp := {}
	for d in Game.dinosaurs:
		if not d.dead:
			sp[d.species.substr(0, 5)] = int(sp.get(d.species.substr(0, 5), 0)) + 1
	print("MAKESHOWCASE day %d money=%d rating=%.2f guests=%d dinos=%s unlocked=%d studied=%d study=%s project=%s eggs=%d genome=%s" % [
		Game.day, Game.money, Game.rating, Game.visitors.size(), str(sp), r.unlocked.size(), r.studied.size(),
		String(r.study.get("id", "-")), String(r.project.get("id", "-")), r.eggs.size(),
		" ".join(["deino", "thesc", "deinos", "stego", "allo"].map(func(k: String) -> String:
			for s: String in Game.SPECIES:
				if s.begins_with(k.substr(0, 4)) and (k != "deino" or s == "deinonychus") and (k != "deinos" or s == "deinosuchus"):
					return "%s:%d" % [k, roundi(float(r.genome[s]) * 100.0)]
			return k))])


## Land the park takes up: exhibits, buildings and paths with the cells
## within 3 of them, against all dry land.
## Dry cells used (in an exhibit, or within 3 cells of a path or building)
## of all dry cells (x, y), and the same for buildable land only, gentle
## enough for a 2 x 2 building and below 20 m (z, w).
func _land_used() -> Vector4:
	var map: ParkMap = Game.map
	map.ensure_regions()
	var land := 0
	var used := 0
	var gentle := 0
	var gentle_used := 0
	var near := PackedByteArray()
	near.resize(map.n * map.n)
	for z in map.n:
		for x in map.n:
			var c := Vector2i(x, z)
			if map.path[map.idx_v(c)] == 1 or map.bld[map.idx_v(c)] != null:
				for dz in range(-3, 4):
					for dx in range(-3, 4):
						var o := c + Vector2i(dx, dz)
						if map.in_bounds(o):
							near[map.idx_v(o)] = 1
	for z in map.n:
		for x in map.n:
			var c := Vector2i(x, z)
			if map.is_water(c) or Game.terrain.cell_height(c) <= Game.WATER_LEVEL:
				continue
			land += 1
			var reg := map.region_of(c)
			var is_used := near[map.idx_v(c)] == 1 or (reg >= 0 and not map.is_region_public(reg))
			if is_used:
				used += 1
			if Game.terrain.cell_slope(c) < 1.25 and Game.terrain.cell_height(c) < 20.0:
				gentle += 1
				if is_used:
					gentle_used += 1
	return Vector4(used, land, gentle_used, gentle)


func _finish() -> void:
	_done = true
	var r := Game.research
	var fails: Array[String] = []
	if _titan:
		fails.append("the giant came")
	# The island's story must not have begun: the journal's first entry (written
	# by itself on day two) is cleared, and the rest must be a new park's.
	var plot: Plot = Game.plot
	plot.journal.clear()
	plot.unread = 0
	plot.built = 0
	plot.grew = true
	var fresh := Plot.new()
	var blank := fresh.to_dict()
	fresh.free()
	if JSON.stringify(plot.to_dict()) != JSON.stringify(blank):
		fails.append("the story has begun: %s" % JSON.stringify(plot.to_dict()))
	if not Game.stories.is_empty():
		fails.append("staff stories heard")
	for d in Game.dinosaurs:
		if not d.dead and d.loose:
			fails.append("%s is loose" % d.display_name)
	# The park, for the report.
	var counts := {}
	for d in Game.dinosaurs:
		if not d.dead:
			counts[d.species] = int(counts.get(d.species, 0)) + 1
	var types := {}
	for b in Game.buildings:
		types[b.type] = int(types.get(b.type, 0)) + 1
	var land := _land_used()
	print("MAKESHOWCASE park: day %d %.2f, $%d, rating %.2f, %d guests, %d dinosaurs %s" % [Game.day, Game.day_time, Game.money, Game.rating, Game.visitors.size(), Game.alive_dinosaurs(), str(counts)])
	print("MAKESHOWCASE buildings: %s" % str(types))
	print("MAKESHOWCASE research: projects %s (of %d), under way %s; studies %s (of %d), under way %s; digs out %d; genome %s" % [
		str(r.unlocked.keys()), Game.TECH.size(), String(r.project.get("id", "-")), str(r.studied.keys()), Game.PALEO.size(),
		String(r.study.get("id", "-")), r.expeditions.size(), str(r.genome)])
	print("MAKESHOWCASE land: %d of %d dry cells used (%d%%), %d of %d buildable cells (%d%%)" % [int(land.x), int(land.y), roundi(land.x / maxf(1.0, land.y) * 100.0),
			int(land.z), int(land.w), roundi(land.z / maxf(1.0, land.w) * 100.0)])
	for d in Game.dinosaurs:
		var e := Exhibit.of_dino(d)
		if e != null and not counts.has("told:%d" % e.region):
			counts["told:%d" % e.region] = true
			print("MAKESHOWCASE exhibit %s: %.1f / 10, %d animals, welfare %.2f, visibility %.2f" % [Game.map.exhibit_name(e.region), e.mark, e.animals.size(), e.welfare, e.visibility])
	if not fails.is_empty():
		print("MAKESHOWCASE FAIL: %s" % "; ".join(fails))
		get_tree().quit(1)
		return
	# As SaveSystem.save writes a file, but to `out_path` and as no park's own.
	var data := SaveSystem.collect()
	data.erase("park_id")
	data["name"] = NAME
	data["saved_at"] = int(Time.get_unix_time_from_system())
	var top := {"name": NAME, "summary": data["summary"], "saved_at": data["saved_at"], "version": SaveSystem.VERSION, "cells": int(data["cells"])}
	var text: String = SaveSystem._text(top, data)
	var path := out_path if out_path.contains("://") or out_path.is_absolute_path() else "res://" + out_path
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("MAKESHOWCASE FAIL: cannot write %s" % path)
		get_tree().quit(1)
		return
	f.store_string(text)
	f.close()
	var back := SaveSystem._parse(FileAccess.get_file_as_string(path), "")
	if back.is_empty():
		print("MAKESHOWCASE FAIL: %s does not load" % path)
		get_tree().quit(1)
		return
	print("MAKESHOWCASE PASS wrote %s (%d bytes): %s" % [path, text.length(), data["summary"]])
	get_tree().quit()
