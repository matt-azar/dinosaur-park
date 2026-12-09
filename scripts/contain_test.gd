class_name ContainTest
extends Node
## --demo --containtest: fences hold whatever the frame rate (Matt, 2026-12-09:
## a Deinonychus was out of a sound high-security exhibit, and a section of
## its fence standing in the lake read "Incomplete").
##
##  - An animal running about a pen in half-second frames (a slow frame at
##    game speed 4) never leaves it, and still gets where it is going.
##  - A fence section standing in water belongs to the exhibit whose fence it
##    carries across the water, like `ParkMap.region_fence` says.
##  - A wader remembers its exhibit by a cell, not by a region number, which
##    changes when anything is built elsewhere.
##
## `report` (--load=SLOT --regioncheck[=X0,Z0,X1,Z1]) prints what a real park's
## fences and animals look like to the simulation.

var _frames := 0
var failures: Array[String] = []
var _finished := false


func _process(_delta: float) -> void:
	_frames += 1
	if _frames != 5:
		return
	_run()
	var ok := _finished and failures.is_empty()
	print("CONTAINTEST %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


func _check(ok: bool, what: String) -> void:
	print("CONTAIN %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _run() -> void:
	var map := Game.map
	Game.speed = 0.0   # only this test moves anything
	# Open country for a pen 14 cells square.
	var g := ParkMap.NO_CELL
	for r in range(10, 90, 3):
		for k in 16:
			var c := Vector2i(map.n / 2 + roundi(cos(k * 0.39) * r), 40 + roundi(sin(k * 0.39) * r))
			var ok := true
			for dx in range(-12, 13, 2):
				for dz in range(-12, 13, 2):
					var q := c + Vector2i(dx, dz)
					ok = ok and map.in_bounds(q) and map.is_walkable(q) and map.region_of(q) == map.region_largest and map.path[map.idx_v(q)] == 0
			if ok:
				g = c
				break
		if g != ParkMap.NO_CELL:
			break
	_check(g != ParkMap.NO_CELL, "open ground for a pen")
	if g == ParkMap.NO_CELL:
		return
	var x0 := g.x - 7
	var x1 := g.x + 7
	var z0 := g.y - 7
	var z1 := g.y + 7
	# A pond across the north side, so the fence there stands in water.
	Game.terrain.apply_brush(Vector2(g.x, z0), 3.0, "flatten", 1.0, -0.6)
	var pen: Array[Vector3i] = []
	for x in range(x0, x1):
		pen.append(Vector3i(x, z0, 0))
		pen.append(Vector3i(x, z1, 0))
	for z in range(z0, z1):
		pen.append(Vector3i(x0, z, 1))
		pen.append(Vector3i(x1, z, 1))
	map.add_fences(pen, ParkMap.FENCE_HIGH)
	map.ensure_regions()
	var inside := g + Vector2i(0, 3)
	var r := map.region_of(inside)
	_check(map.is_exhibit(r), "the pen is an exhibit")

	# --- The inspector on a section in the water --------------------------------
	var wet := ParkMap.NO_EDGE
	for x in range(x0, x1):
		if map.is_water(Vector2i(x, z0)) and map.is_water(Vector2i(x, z0 - 1)):
			wet = Vector3i(x, z0, 0)
			break
	_check(wet != ParkMap.NO_EDGE, "the pond lies across the north fence")
	if wet != ParkMap.NO_EDGE:
		var part := FencePart.new(wet)
		_check(part.sides() == [-1, -1] and not part.on_ground(), "that section has water on both sides")
		_check(map.region_fence(r).has(wet) and part.exhibits() == [r], "and is part of the exhibit's fence, not incomplete (exhibits %s)" % [part.exhibits()])
	var dry := FencePart.new(Vector3i(g.x, z1, 0))
	_check(dry.exhibits() == [r] and dry.on_ground(), "a section on dry ground reads as before")
	# A spur on dry ground inside still closes nothing.
	var spur: Array[Vector3i] = [Vector3i(g.x + 3, g.y + 2, 1), Vector3i(g.x + 3, g.y + 3, 1)]
	map.add_fences(spur, ParkMap.FENCE_HIGH)
	map.ensure_regions()
	r = map.region_of(inside)
	var sp := FencePart.new(spur[0])
	_check(sp.on_ground() and sp.sides()[0] == sp.sides()[1] and sp.exhibits().is_empty(), "a spur on dry ground is still incomplete")
	for e in spur:
		map.remove_fence(e)
	map.ensure_regions()
	r = map.region_of(inside)

	# --- Running about in slow frames --------------------------------------------
	var d := BuildTool.spawn_dino("deinonychus", inside)
	var cells: Array[Vector2i] = []
	for i: int in map.region_cells[r]:
		cells.append(map.cell_of(i))
	# Half a game-second a frame is 8 frames a second at speed 4; a twentieth
	# is a good frame rate, to compare with.
	var slow := _runs(d, cells, 0.5, Rect2i(x0, z0, x1 - x0, z1 - z0))
	var fine := _runs(d, cells, 0.05, Rect2i(x0, z0, x1 - x0, z1 - z0))
	_check(slow[0] == 0 and fine[0] == 0, "a Deinonychus running in half-second frames left its pen %d times in %d runs (longest move in a frame %.1f m)" % [slow[0], RUNS, slow[2]])
	_check(slow[2] > 2.0 and slow[1] >= fine[1] * 0.8, "and got where it was going as often as at a good frame rate (%d and %d of %d)" % [slow[1], fine[1], RUNS])
	_check(not map.can_step(Vector2i(g.x, z1 - 1), Vector2i(g.x, z1 + 1)) and map.fenced(Vector2i(g.x, z1 - 1), Vector2i(g.x, z1))
		and not map.fenced(g, g + Vector2i(1, 1)), "cells two apart are never one step")

	# --- A wader's exhibit survives regions being renumbered ----------------------
	d.place_at(inside)
	d.state = Dinosaur.State.IDLE
	d.water_habitat.cooldown = 0.0
	var went := d.water_habitat._start_wade(d)
	_check(went and d.water_habitat.home_region() == r, "it sets out to wade from its exhibit")
	# Something built further up the map takes the earlier number.
	var up := Vector2i(x0 - 3, z0 - 12)
	var far_pen: Array[Vector3i] = [Vector3i(up.x, up.y, 0), Vector3i(up.x, up.y + 1, 0), Vector3i(up.x, up.y, 1), Vector3i(up.x + 1, up.y, 1)]
	var was := r
	if map.is_walkable(up):
		map.add_fences(far_pen)
		map.ensure_regions()
	var now := map.region_of(inside)
	_check(now != was, "building elsewhere renumbers the exhibit (%d to %d)" % [was, now])
	_check(d.water_habitat.home_region() == now, "and the wader still knows which exhibit is its own")
	d.water_habitat.finish(d)
	_finished = true


const RUNS := 300


## Sends the animal running from one random cell of its pen to another, RUNS
## times, in frames of `dt`: [times it left `pen`, times it arrived, longest
## move in one frame].
func _runs(d: Dinosaur, cells: Array[Vector2i], dt: float, pen: Rect2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var out := 0
	var arrived := 0
	var furthest := 0.0
	for t in RUNS:
		d.place_at(cells[rng.randi_range(0, cells.size() - 1)])
		var goal := cells[rng.randi_range(0, cells.size() - 1)]
		d.state = Dinosaur.State.FLEE
		d._heading = rng.randf_range(-PI, PI)
		if not d._route_to(goal):
			continue
		for k in int(40.0 / dt):
			var before := d.position
			d._move(dt)
			furthest = maxf(furthest, Vector2(d.position.x - before.x, d.position.z - before.z).length())
			if not pen.has_point(d.cell()):
				out += 1
				break
			if d._route.is_empty():
				break
		if d.cell().distance_squared_to(goal) <= 8:
			arrived += 1
	return [out, arrived, furthest]


## What a park's fences and animals look like to the simulation: every
## exhibit, each animal's cell and region, each standing fence section with
## the same thing on both sides, and a text map of `X0,Z0,X1,Z1` if given
## (several, separated by ";").
static func report(areas: String) -> void:
	var map := Game.map
	map.ensure_regions()
	print("REGIONS open land %d, map %d cells" % [map.region_largest, map.n])
	for r: int in map.region_cells:
		var cells: PackedInt32Array = map.region_cells[r]
		if cells.size() > 30 and r != map.region_largest:
			var c0 := map.cell_of(cells[0])
			print("REGION %d: %d cells, public %s, exhibit %s, first cell (%d, %d), %d dinosaurs" % [r, cells.size(), map.is_region_public(r), map.is_exhibit(r), c0.x, c0.y, map.region_dinosaurs(r).size()])
	for d in Game.dinosaurs:
		var c := d.cell()
		print("DINO %s at (%d, %d) region %d (exhibit %d), home (%d, %d) region %d, loose %s, %s, in water %s" % [d.display_name, c.x, c.y, map.region_of(c), d.exhibit_region(), d.home_cell.x, d.home_cell.y, map.region_of(d.home_cell), d.loose, d.state_name(), map.is_water(c)])
	var gaps := 0
	var carried := 0
	var orphan := 0
	for e in map.all_fence_edges():
		if map.edge_hp(e) <= 0.0:
			print("EDGE %s is down" % e)
			continue
		var part := FencePart.new(e)
		var s := part.sides()
		if s[0] != s[1]:
			continue
		if part.on_ground():
			gaps += 1
			print("EDGE %s has region %d on both sides (a real gap somewhere in this line)" % [e, s[0]])
		elif part.exhibits().is_empty():
			orphan += 1
		else:
			carried += 1
	print("REGIONCHECK %d sections with the same ground on both sides, %d in water or under buildings that carry an exhibit's fence, %d that carry none" % [gaps, carried, orphan])
	for a: String in areas.split(";", false):
		var v := a.split(",")
		if v.size() == 4:
			_dump(int(v[0]), int(v[1]), int(v[2]), int(v[3]))


## A text map: fences as - and |, water ~, buildings #, bridges =, paths p,
## track t, open land blank, each exhibit a letter (public regions P).
static func _dump(x0: int, z0: int, x1: int, z1: int) -> void:
	var map := Game.map
	for z in range(maxi(0, z0), mini(map.n - 1, z1) + 1):
		var top := ""
		var row := ""
		for x in range(maxi(0, x0), mini(map.n - 1, x1) + 1):
			var c := Vector2i(x, z)
			var i := map.idx_v(c)
			top += "+" + ("-" if map.fence_between(c, c + Vector2i(0, -1)) > 0.0 else " ")
			var ch := "."
			var r := map.region_of(c)
			if map.bld[i] != null:
				ch = "#"
			elif map.bridge[i] != 0:
				ch = "="
			elif map.water[i] == 1:
				ch = "~"
			elif map.path[i] == 1:
				ch = "p"
			elif map.track[i] != 0:
				ch = "t"
			elif r == map.region_largest:
				ch = " "
			elif r >= 0:
				ch = "P" if map.is_region_public(r) else char(97 + r % 26)
			row += ("|" if map.fence_between(c, c + Vector2i(-1, 0)) > 0.0 else " ") + ch
		print("MAP " + top)
		print("MAP " + row + "  " + str(z))
