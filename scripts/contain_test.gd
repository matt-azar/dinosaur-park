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
##  - No part of a long animal goes over a fence (Matt, 2026-12-14: a
##    Brachiosaurus's nose went 10.82 m through one and its tail swung 4.37 m
##    through while its middle stayed in). Its body (DinoModel.BODY) stays
##    behind the fence's thickness whether it runs about in slow frames or
##    good ones, its neck and tail bending at a fence, the skin as drawn
##    stays inside its body (the drawing bends them the same way), and set
##    down over a corner it is freed and still gets where it is going.
##  - A vehicle placed over the same pen prefers its original heading on
##    the nearest ring. A growing animal exports current dimensions and bends.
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
	d.queue_free()
	_long_bodies()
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



# --- Long bodies --------------------------------------------------------------

## A pen `half` cells each way from a clear middle, high-security fence: the
## pen's rectangle in cells, or an empty one.
func _pen(half: int, avoid: Rect2i) -> Rect2i:
	var map := Game.map
	for r in range(10, 110, 3):
		for k in 24:
			var c := Vector2i(map.n / 2 + roundi(cos(k * 0.26) * r), map.n / 2 + roundi(sin(k * 0.26) * r))
			if avoid.grow(half + 2).has_point(c):
				continue
			var ok := true
			for dx in range(-half - 1, half + 2):
				for dz in range(-half - 1, half + 2):
					var q := c + Vector2i(dx, dz)
					ok = ok and map.in_bounds(q) and map.is_walkable(q) and map.region_of(q) == map.region_largest and map.path[map.idx_v(q)] == 0
					if not ok:
						break
				if not ok:
					break
			if ok:
				var pen: Array[Vector3i] = []
				for x in range(c.x - half, c.x + half):
					pen.append(Vector3i(x, c.y - half, 0))
					pen.append(Vector3i(x, c.y + half, 0))
				for z in range(c.y - half, c.y + half):
					pen.append(Vector3i(c.x - half, z, 1))
					pen.append(Vector3i(c.x + half, z, 1))
				map.add_fences(pen, ParkMap.FENCE_HIGH)
				map.ensure_regions()
				return Rect2i(c.x - half, c.y - half, half * 2, half * 2)
	return Rect2i()


## How far a point (world x, z) is past the inner face of a pen's fence, meters (0 inside).
static func _past(p: Vector2, pen: Rect2i) -> float:
	var c := Game.CELL
	var t := 0.2   # a high-security fence's half thickness (map.zig FENCE_HALF_HIGH)
	var lo := Vector2(pen.position) * c + Vector2(t, t)
	var hi := Vector2(pen.end) * c - Vector2(t, t)
	return maxf(maxf(maxf(lo.x - p.x, p.x - hi.x), maxf(lo.y - p.y, p.y - hi.y)), 0.0)


## [nose, tail tip, the rest of the body] past the fence, meters: the
## body's shapes (DinoModel.BODY) at its middle and heading, the neck and
## tail at the bends the library keeps them at, or straight (`bent` false).
static func _body_past(d: Dinosaur, pen: Rect2i, bent := true) -> Vector3:
	var b := d.body()
	var h := d._heading
	var f := Vector2(sin(h), cos(h))
	var side := Vector2(f.y, -f.x)
	var mid := Vector2(d.position.x, d.position.z)
	var shapes := d.body_shapes()
	var an := shapes[12] if bent else 0.0
	var at := shapes[19] if bent else 0.0
	var nose := 0.0
	var tail := 0.0
	var rest := 0.0
	var neck := mid + f * b[7]
	var nf := f * cos(an) + side * sin(an)
	var ns := Vector2(nf.y, -nf.x)
	var root := mid - f * b[8]
	var tf := -(f * cos(at) + side * sin(at))
	var ts := Vector2(tf.y, -tf.x)
	for s in [-1.0, 1.0]:
		nose = maxf(nose, maxf(_past(neck + nf * (b[3] - b[7]) + ns * b[4] * s, pen), _past(neck + ns * b[4] * s, pen)))
		tail = maxf(tail, maxf(_past(root + tf * (b[5] - b[8]) + ts * b[6] * s, pen), _past(root + ts * b[6] * s, pen)))
		for along: float in [b[0], -b[1]]:
			rest = maxf(rest, _past(mid + f * along + side * b[2] * s, pen))
	return Vector3(nose, tail, rest)


## The skinned mesh as drawn now, every `every`th vertex, in world space (x, z).
static func _skin(d: Dinosaur, every := 4) -> PackedVector2Array:
	var skel: Skeleton3D = d.model._skel
	var mi: MeshInstance3D = d.model.find_children("*", "MeshInstance3D", true, false)[0]
	var arr := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	var mats: Array[Transform3D] = []
	for b in mi.skin.get_bind_count():
		var bb := mi.skin.get_bind_bone(b)
		if bb < 0:
			bb = skel.find_bone(mi.skin.get_bind_name(b))
		mats.append(skel.global_transform * skel.get_bone_global_pose(bb) * mi.skin.get_bind_pose(b))
	var out := PackedVector2Array()
	for v in range(0, verts.size(), every):
		var p := Vector3.ZERO
		for j in per:
			var w := weights[v * per + j]
			if w > 0.0:
				p += mats[bones[v * per + j]] * verts[v] * w
		out.append(Vector2(p.x, p.z))
	return out


func _settle_vehicle(pen: Rect2i) -> void:
	var car := Node3D.new()
	var drive := Drive.new(car)
	var start := Game.map.cell_center(Vector2i(pen.position.x, pen.get_center().y))
	start.x = pen.position.x * Game.CELL + 0.6
	car.position = start
	# On the first ring it can face 0 at 60 degrees around the ring,
	# but at 90 degrees it can keep its original heading.
	drive.heading = 0.05
	drive.settle(0.0)
	_check(car.position == start + Vector3(0.5, 0.0, 0.0) and drive.heading == 0.05,
			"on the nearest ring a vehicle prefers to keep its heading")
	drive.retire()
	car.free()


func _check_shapes(d: Dinosaur) -> void:
	var growth := d.growth
	d.growth = growth - 0.002
	d._k.dset(d.row, Animals.D_NECK_BEND, 0.25)
	d._k.dset(d.row, Animals.D_TAIL_BEND, -0.5)
	var b := d.body()
	var s := d.body_shapes()
	_check(s.size() == 21 and s[0] == b[0] and s[7] == b[3] - b[7] and s[12] == 0.25
			and s[15] == b[5] - b[8] and s[19] == -0.5,
			"the rectangles use current growth between model resizes and both bends")
	var straight := d.body_shapes(true)
	_check(straight[12] == 0.0 and straight[19] == 0.0 and d.body_shapes() == s,
			"checking a straight landing leaves the bent body intact")
	d.growth = growth
	d._k.dset(d.row, Animals.D_NECK_BEND, 0.0)
	d._k.dset(d.row, Animals.D_TAIL_BEND, 0.0)


func _long_bodies() -> void:
	var map := Game.map
	var pen := _pen(15, Rect2i())
	_check(pen.size.x > 0, "open ground for a pen 30 cells square")
	if pen.size.x == 0:
		return
	var inside := pen.get_center()
	var r := map.region_of(inside)
	var cells: Array[Vector2i] = []
	for i: int in map.region_cells[r]:
		cells.append(map.cell_of(i))
	_settle_vehicle(pen)
	var d := BuildTool.spawn_dino("brachiosaurus", inside)
	_check_shapes(d)
	var b := d.body()
	print("CONTAIN Brachiosaurus body: trunk %.1f ahead, %.1f behind, %.1f to each side; head %.1f ahead; tail %.1f behind" % [b[0], b[1], b[2], b[3], b[5]])
	# Running and walking about the pen in slow frames and good ones.
	for dt: float in [0.5, 0.05]:
		for run in 2:
			var got := _long_runs(d, cells, dt, pen, run == 1, 60)
			_check(got[0] == Vector3.ZERO, "a Brachiosaurus %s in %.2f s frames: nose %.2f m, tail tip %.2f m, trunk %.2f m past the fence" % ["running" if run else "walking", dt, got[0].x, got[0].y, got[0].z])
			_check(got[2] == 0 and got[1] >= 45, "and it got where it was going %d times of 60, out of its pen %d times" % [got[1], got[2]])
	# A corner: put in it facing the corner (already over the fences, as a
	# save from before bodies or a fence put up across it might leave it),
	# it is set down at the nearest place clear of them (animals.zig
	# `freeBody`) and gets out to the middle.
	d.place_at(pen.position + Vector2i(2, 2))
	d._heading = atan2(-1.0, -1.0)
	d.state = Dinosaur.State.WANDER
	var start_past := _body_past(d, pen, false)
	var out := false
	if d._route_to(inside):
		for k in int(60.0 / 0.1):
			d._move(0.1)
			if d._route.is_empty():
				break
		out = Vector2(d.position.x, d.position.z).distance_to(Vector2(map.cell_center(inside).x, map.cell_center(inside).z)) < 6.0
	_check(start_past.x > 1.0 and out, "from a corner with its nose %.1f m over the fence it walked out to the middle" % start_past.x)
	# The skin as drawn: walking up to the fence and along it, turning at it.
	Game.no_draw = false
	var worst := 0.0
	var worst_sim := Vector3.ZERO
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for t in 24:
		_place_clear(d, cells, rng)
		d.state = Dinosaur.State.WANDER
		var edge := pen.position + Vector2i(rng.randi_range(1, pen.size.x - 2), rng.randi_range(1, pen.size.y - 2))
		match t % 4:
			0: edge.x = pen.position.x
			1: edge.x = pen.end.x - 1
			2: edge.y = pen.position.y
			3: edge.y = pen.end.y - 1
		if not d._route_to(edge):
			continue
		for k in 300:
			d._move(1.0 / 30.0)
			d._pose(1.0 / 30.0, 1.0 / 30.0)
			if k % 6 == 5:
				for p in _skin(d, 6):
					worst = maxf(worst, _past(p, pen))
				var bp := _body_past(d, pen)
				worst_sim = worst_sim.max(bp)
			if d._route.is_empty():
				break
	Game.no_draw = true
	_check(worst_sim == Vector3.ZERO and worst <= 0.15, "walking up to the fence and turning there: body %.2f m past it, skin as drawn %.2f m" % [maxf(worst_sim.x, maxf(worst_sim.y, worst_sim.z)), worst])
	_feeds_by_fence(d, pen)
	d.queue_free()


## Sends a long animal from one random cell of its pen to another `runs`
## times, in frames of `dt`: [the furthest its body went past the fence
## (nose, tail tip, trunk), times it got there (its head within reach of the
## goal, or the goal reached), times it left the pen].
func _long_runs(d: Dinosaur, cells: Array[Vector2i], dt: float, pen: Rect2i, running: bool, runs: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var worst := Vector3.ZERO
	var arrived := 0
	var out := 0
	var b := d.body()
	for t in runs:
		_place_clear(d, cells, rng)
		var goal := cells[rng.randi_range(0, cells.size() - 1)]
		d.state = Dinosaur.State.FLEE if running else Dinosaur.State.WANDER
		if not d._route_to(goal):
			continue
		for k in int(60.0 / dt):
			d._move(dt)
			worst = worst.max(_body_past(d, pen))
			if not pen.has_point(d.cell()):
				out += 1
				break
			if d._route.is_empty():
				break
		var g := Game.map.cell_center(goal)
		var to := Vector2(g.x - d.position.x, g.z - d.position.z)
		if to.length() < 3.0 or to.length() < b[3] + 2.5:
			arrived += 1
	return [worst, arrived, out]


## Puts it on a random cell of its pen facing a random way with its body
## clear of the fence (as it always is once it walks).
static func _place_clear(d: Dinosaur, cells: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for k in 200:
		d.place_at(cells[rng.randi_range(0, cells.size() - 1)])
		d._heading = rng.randf_range(-PI, PI)
		if Game.map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) <= 0.0:
			return


## Matt's park, 2026-12-15: Brachiosaurus starved and died of thirst by
## their fence. A giant tree on the cell inside the fence: its body cannot
## stand beside it, and its neck reaches the crown from where it has room. A
## tree its turn toward would swing its nose through the fence: it comes
## round the other way instead of walking on into the fence. A tree it gave up on is passed
## over for the next.
func _feeds_by_fence(d: Dinosaur, pen: Rect2i) -> void:
	var map := Game.map
	var r := map.region_of(pen.get_center())
	# Beside the west fence, the Brachiosaurus three cells off along it.
	var tree := Vector2i(pen.position.x, pen.get_center().y)
	_feed_at(d, tree, tree + Vector2i(3, 2), PI, "a giant tree on the cell inside the fence")
	d._miss(tree)
	_check(d._nearest_tree(r, 24, true) != tree, "a tree it gave up on is passed over for a while")
	d._missed.clear()


## Sets it down at `at` (`dz` meters along z from the cell's middle) facing
## about `heading` (turned away from the fence as little as frees its body), hungry, with a giant tree at `tree`, and walks
## it a minute: it must be eating from that tree and less hungry.
func _feed_at(d: Dinosaur, tree: Vector2i, at: Vector2i, heading: float, what: String, dz := 0.0) -> void:
	var map := Game.map
	map.add_tree(tree, false, ParkMap.TREE_GIANT)
	d.place_at(at)
	d.position.z += dz
	d._heading = heading
	while d._heading < heading + 1.5 and map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) > 0.0:
		d._heading += 0.05
	d.rotation.y = d._heading
	_check(map.is_giant(tree) and map.body_fence(d.position.x, d.position.z, d._heading, d.body_shapes()) <= 0.0, "%s: a Brachiosaurus clear of the fence, %.2f rad" % [what, d._heading])
	d.hunger = 0.7
	d.state = Dinosaur.State.IDLE
	var went := d._go_eat() and d._browse_tree == tree
	var secs := 0.0
	while went and secs < 60.0 and d.state == Dinosaur.State.TO_FOOD:
		d._move(0.1)
		d._act(0.1)
		secs += 0.1
	var fed := d.state == Dinosaur.State.EAT and d._food_kind == "browse" and d._browse_tree == tree
	for k in 50:
		if d.state != Dinosaur.State.EAT:
			break
		d._act(0.1)
	var t := map.cell_center(tree)
	_check(went and fed and d.hunger < 0.6, "%s: hungry, it browses it from %.1f m (%.1f s, hunger %.2f)" % [what, Vector2(d.position.x, d.position.z).distance_to(Vector2(t.x, t.z)), secs, d.hunger])
	map.remove_tree(tree)
