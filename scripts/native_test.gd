class_name NativeTest
extends Node
## --nativetest: the native library against the GDScript it stands in for.
##
##  - MapKernel.height_at and heights_at give Terrain.height_at's answers to the
##    bit (the batch as 32-bit floats) on a real island, on and off the map.
##  - The kernel keeps its own copy of the heights when the script's change
##    (copy on write), ignores heights of the wrong size, and does not leak
##    (a reference count of 1: an older binding leaked every object).
##  - The core (`DinoparkNative`): its allocator, row table, job chunks and
##    random numbers (`self_test`), the tick and seed Sim hands it.
##  - The world: the park's terrain is the world's map, which any kernel that
##    joins the world reads, and a kernel that has not keeps a map of its own.
##  - The map (docs/perf/map.md): the library's copy of the cells, the fences
##    and the heights is the script's (`ParkMap.drift`) after every kind of
##    edit the build tool, the terrain tools, a storm and a load can make, and
##    every question the game asks it through `ParkMap` and `Terrain` (what
##    lies on a cell, steps and fences, the ground with bridge decks, trees,
##    litter, grass, sight lines, rays, regions, the cells beside a building) is answered as
##    the GDScript those questions were written in answers it (`MapRef`,
##    scripts/map_ref.gd), to the bit. On a new island and, with --showcase,
##    on the showcase park.
## The game does not start without the library (Native.stop), so neither does this.

const POINTS := 200000

var failures: Array[String] = []


func _check(ok: bool, what: String) -> void:
	print("NATIVE %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


## --showcase --nativetest --routefingerprint: compare builds on the same
## ordered pairs before any map edits. Include a run at the API weight cap.
func _route_fingerprints(verify := false) -> bool:
	var rows := PackedStringArray()
	var park_map: ParkMap = Game.map
	park_map.ensure_regions()
	var land: PackedInt32Array = park_map.region_cells.get(park_map.region_largest, PackedInt32Array())
	if land.size() < 2:
		push_error("No open ground for route fingerprints")
		return false
	var kernel: Object = Game.terrain._kernel
	var rng := RandomNumberGenerator.new()
	for kind in ["dinosaur", "vehicle", "bus", "vehicle1000", "bus1000"]:
		rng.seed = 884733
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		var found := 0
		for i in 300:
			var a := land[rng.randi_range(0, land.size() - 1)]
			var b := land[rng.randi_range(0, land.size() - 1)]
			var path: PackedInt64Array
			match kind:
				"dinosaur": path = park_map.dino_path(a, b)
				"vehicle1000": path = kernel.vehicle_path(a, b, 1000)
				"bus1000": path = kernel.bus_path(a, b, 1000)
				_: path = park_map.vehicle_path(a, b, kind == "bus")
			if path.size() > 1:
				found += 1
			digest.update(PackedInt64Array([path.size(), kernel.route_expanded()]).to_byte_array())
			digest.update(path.to_byte_array())
		var row := "ROUTES %s %d/300 %s" % [kind, found, digest.finish().hex_encode()]
		print(row)
		rows.append(row)
		if found == 0:
			return false
	if verify:
		var expected := FileAccess.get_file_as_string("res://tools/test/fixtures/showcase-routes.txt")
		return "\n".join(rows) == expected.strip_edges().replace("\r\n", "\n")
	return true


func _process(_delta: float) -> void:
	set_process(false)
	if Game.test_state.has("native_v9"):
		_check_old_roads(Game.test_state["native_v9"])
		_finish()
		return
	if OS.get_cmdline_user_args().has("--routefingerprint"):
		get_tree().quit(0 if _route_fingerprints() else 1)
		return
	if OS.get_cmdline_user_args().has("--checkroutes"):
		_check(_route_fingerprints(true), "all 1,500 showcase paths and expansion counts match the fixture")
	var core: Object = Native.core()
	_check(core != null and int(core.call("version")) == Native.CORE, "the library is loaded and its core is version %d" % Native.CORE)
	var k: Object = Native.make("MapKernel", Terrain.KERNEL)
	print("NATIVE status: ", Native.status())
	_check(Native.status().contains("MapKernel %d" % Terrain.KERNEL), "each class answers its own version (%s)" % Native.status())
	var step: int = core.call("self_test")
	_check(step == 0, "the core's allocator, row table, job chunks and random numbers hold (step %d)" % step)
	_check(int(core.call("threads")) == Sim.threads and int(core.call("chunk")) > 0, "jobs may use Sim.threads threads (%d), %d rows a chunk" % [Sim.threads, core.call("chunk")])
	# A job on several threads writes the same as on one (the self test holds
	# it to the bit), and what handing it over costs (docs/perf/threads.md).
	var same := true
	for n in [300, 5000, 100000]:
		var one: int = core.call("job_probe", n, 1, 1)
		for t in [2, 4, 8]:
			same = same and int(core.call("job_probe", n, 1, t)) == one
	_check(same, "jobs on 2, 4 and 8 threads write what one thread does")
	var counts: Vector3 = core.call("job_counts")
	_check(counts.y > 0.0, "helpers on the engine's threads ran chunks (%d, the calling thread %d)" % [counts.y, counts.x])
	for n in [600, 5000, 50000]:
		var line := "JOBS %6d rows:" % n
		for t in [1, 2, 4]:
			var t0 := Time.get_ticks_usec()
			core.call("job_probe", n, 200, t)
			line += "  %d threads %.1f us" % [t, float(Time.get_ticks_usec() - t0) / 200.0]
		print(line)
	_check(int(core.call("tick")) == Sim.tick and int(core.call("seed")) == 12345, "the world has Sim's tick (%d) and the run's seed" % Sim.tick)
	var draw: float = core.call("random", 5, 1, 0)
	_check(draw >= 0.0 and draw < 1.0 and draw == float(core.call("random", 5, 1, 0)) and draw != float(core.call("random", 6, 1, 0))
		and draw != float(core.call("random", 5, 2, 0)) and draw != float(core.call("random", 5, 1, 1)),
		"an entity's random numbers follow from its id, the tick and the purpose")
	# The park's terrain is the world's map: a kernel that joins the world reads it.
	var park: Terrain = Game.terrain
	var joined: Object = Native.make("MapKernel", Terrain.KERNEL)
	_check(int(joined.call("in_world")) == 0 and float(joined.call("height_at", 300.0, 280.0)) == 0.0, "a new kernel has an empty map of its own")
	joined.call("use_world")
	var park_h := park.height_at(300.0, 280.0)
	_check(int(park._kernel.call("in_world")) == 1 and int(joined.call("in_world")) == 1
		and float(joined.call("height_at", 300.0, 280.0)) == park_h and park_h == park.height_at_gd(300.0, 280.0),
		"the park's terrain is the world's map, and a kernel that joins the world reads it (%.3f m)" % park_h)
	var rev: int = joined.call("rev")
	var open := _open_corner()   # (a building or a bridge holds the corners round it in place)
	var open_h := park.height_at(open.x * park.cell, open.y * park.cell)
	park.apply_brush(Vector2(open), 6.0, "raise", 2.0)   # the brush works in corners
	var raised := park.height_at(open.x * park.cell, open.y * park.cell)
	_check(raised > open_h and float(joined.call("height_at", open.x * park.cell, open.y * park.cell)) == raised and int(joined.call("rev")) > rev,
		"an edit to the park's ground reaches the world (%.3f m to %.3f m, handed over %d times)" % [open_h, raised, joined.call("rev")])
	raised = park.height_at(300.0, 280.0)
	var refs: int = k.call("get_reference_count")
	_check(refs == 1, "a new kernel has one reference (%d)" % refs)
	var t := Terrain.new()
	t.generate(256, 7)
	k.call("set_heights", t.heights, t.n, t.cell)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var span := t.n * t.cell
	var points := PackedVector2Array()
	points.resize(POINTS)
	for i in POINTS:
		# Some off the map on every side, for the clamping; some on cell corners and edges.
		var p := Vector2(rng.randf_range(-20.0, span + 20.0), rng.randf_range(-20.0, span + 20.0))
		if i % 10 == 0:
			p = (p / t.cell).round() * t.cell
		points[i] = p
	var t0 := Time.get_ticks_usec()
	var want := PackedFloat64Array()
	want.resize(POINTS)
	for i in POINTS:
		want[i] = t.height_at_gd(points[i].x, points[i].y)
	var gd_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	t0 = Time.get_ticks_usec()
	var wrong := 0
	for i in POINTS:
		var h: float = k.call("height_at", points[i].x, points[i].y)
		if h != want[i]:
			wrong += 1
	var one_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	_check(wrong == 0, "height_at matches Terrain.height_at (%d of %d differ)" % [wrong, POINTS])
	t0 = Time.get_ticks_usec()
	var got: PackedFloat32Array = k.call("heights_at", points)
	var batch_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	var wrong_batch := 0 if got.size() == POINTS else POINTS
	var w32 := PackedFloat32Array()
	w32.resize(POINTS)
	for i in POINTS:
		w32[i] = want[i]
	for i in got.size():
		if got[i] != w32[i]:
			wrong_batch += 1
	_check(wrong_batch == 0, "heights_at matches as 32-bit floats (%d differ)" % wrong_batch)
	print("NATIVE speed: GDScript %.0f ns a lookup, native one at a time %.0f ns, batch %.1f ns (x%.0f)" % [gd_ns, one_ns, batch_ns, gd_ns / maxf(batch_ns, 0.001)])
	var before: float = k.call("height_at", 10.0, 10.0)
	t.heights[t._vi(5, 5)] += 100.0
	_check(k.call("height_at", 10.0, 10.0) == before, "the kernel keeps its copy when the script's heights change")
	k.call("set_heights", PackedFloat32Array([1.0, 2.0]), t.n, t.cell)
	_check(k.call("height_at", 10.0, 10.0) == before, "heights of the wrong size are ignored")
	k.call("set_heights", t.heights, t.n, t.cell)
	_check(k.call("height_at", 10.0, 10.0) == t.height_at_gd(10.0, 10.0), "new heights are taken")
	# The game's own path: Terrain.height_at asks its kernel, also after edits.
	t.generate(256, 7)
	t0 = Time.get_ticks_usec()
	var wrong_game := 0
	for i in POINTS:
		if t.height_at(points[i].x, points[i].y) != want[i]:
			wrong_game += 1
	var game_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	_check(int(t._kernel.call("in_world")) == 0 and wrong_game == 0, "a terrain outside the park answers from a kernel of its own, the same (%d differ, %.0f ns a lookup)" % [wrong_game, game_ns])
	_check(float(joined.call("height_at", 300.0, 280.0)) == raised, "and leaves the world's map alone")
	var edits_ok := true
	t.apply_brush(Vector2(60.0, 60.0), 6.0, "raise", 3.0)
	edits_ok = edits_ok and _heights_same(t, points)
	t.set_rect_height(Vector2i(100, 90), Vector2i(4, 3), 5.5)
	edits_ok = edits_ok and _heights_same(t, points)
	t.set_corners([Vector2i(30, 30), Vector2i(31, 30)], 9.0)
	edits_ok = edits_ok and _heights_same(t, points)
	t.blend_rect(Rect2i(140, 60, 5, 5), 7.0, 4.0)
	edits_ok = edits_ok and _heights_same(t, points)
	edits_ok = edits_ok and t.raise_rect(Rect2i(20, 200, 5, 5), 30.0, 4.0) > 0.0 and _heights_same(t, points)
	var ramp := PackedFloat32Array()
	ramp.resize(129 * 129)
	for i in ramp.size():
		ramp[i] = (i % 129) * 0.25 + (i / 129) * 0.125
	t.load_heights(128, ramp)
	edits_ok = edits_ok and _heights_same(t, points)
	_check(edits_ok, "and follows every way the heights are edited or loaded")
	var empty: Object = Native.make("MapKernel", Terrain.KERNEL)
	_check(empty.call("height_at", 10.0, 10.0) == 0.0 and (empty.call("heights_at", points) as PackedFloat32Array).is_empty(), "a kernel with no heights answers 0 and nothing")
	t.free()
	_map_checks()
	if failures.is_empty():
		_load_old_roads()
	else:
		_finish()


## A corner of the park's ground with nothing built within eight cells of it.
func _open_corner() -> Vector2i:
	var map: ParkMap = Game.map
	for z in range(20, map.n - 20, 6):
		for x in range(20, map.n - 20, 6):
			var free := true
			for dz in range(-8, 9):
				for dx in range(-8, 9):
					if map.is_vertex_locked(x + dx, z + dz):
						free = false
			if free:
				return Vector2i(x, z)
	return Vector2i(150, 140)


## Terrain.height_at (the kernel) against the GDScript on a sample of the points.
func _heights_same(t: Terrain, points: PackedVector2Array) -> bool:
	for i in range(0, points.size(), 7):
		if t.height_at(points[i].x, points[i].y) != t.height_at_gd(points[i].x, points[i].y):
			return false
	return true


func _finish() -> void:
	print("NATIVETEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


# --- The map -----------------------------------------------------------------------

const NEAR9: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1), Vector2i(0, 0),
]
const FAR3: Array[Vector2i] = [Vector2i(2, 0), Vector2i(1, -2), Vector2i(-2, 2)]

var _map: ParkMap
var _t: Terrain
var _k: Object
var _ref: MapRef   # the same questions in GDScript: what every answer must be
var _rng := RandomNumberGenerator.new()
var _asked := 0


## The park's map: the library's copy against the script's arrays, and its
## answers against the script's, as the park was built, after every kind of
## edit, and after a save and load.
func _map_checks() -> void:
	_map = Game.map
	_t = Game.terrain
	_k = _t._kernel
	_ref = MapRef.new(_map)
	_rng.seed = 11
	var t0 := Time.get_ticks_msec()
	var n := _map.n
	var whole := Rect2i(-2, -2, n + 4, n + 4)
	var bridges := 0
	var fences := _map.all_fence_edges().size()
	for i in n * n:
		if _map.bridge[i] != 0:
			bridges += 1
	print("NATIVE map: %d cells a side, %d buildings, %d fence sections, %d bridge cells, %d regions" % [n, Game.buildings.size(), fences, bridges, _map.region_cells.size()])
	_same("as the park was built,", whole, true)
	var site := _site(40, 34)
	if site == ParkMap.NO_CELL:
		# A park with no gentle ground left (the showcase since 2026-12-13):
		# any block outside the exhibits will do, since _edits levels it first.
		site = _site(40, 34, false)
	_check(site != ParkMap.NO_CELL, "there is open ground for the edits (at %s)" % site)
	if site == ParkMap.NO_CELL:
		return
	_edits(site)
	_same("after all of it,", whole, true)
	# The rebuild a load ends with: all at once, and in steps as a loading
	# screen takes it. Every point and link as the GDScript made them, in its order.
	_map.rebuild_all()
	var g := _graphs_wrong(true)
	_check(g == "", "rebuild_all makes the water and the two path graphs as the GDScript did, link for link, and a dinosaur's and a vehicle's steps from every cell are the links of the graph and grid the GDScript made%s" % ("" if g == "" else " (wrong: %s)" % g))
	_map.rebuild_begin()
	var steps := 1
	var first := _map.rebuild_progress()
	var rising := true
	var last := first
	while _map.rebuild_step():
		steps += 1
		var p := _map.rebuild_progress()
		if p <= last or p >= 1.0:
			rising = false
		last = p
	g = _graphs_wrong(true)
	_check(g == "" and steps == _map.rebuild_steps() and first == 0.0 and rising and _map.rebuild_progress() == 1.0 and _map.drift() == "",
		"and the same in %d steps, the progress rising from 0 to 1%s" % [steps, "" if g == "" else " (wrong: %s)" % g])
	_routes(2400, 600)
	_fenced_routes(600, false)
	_fenced_routes(600, true)
	_speed(whole)
	print("NATIVE map: %d answers compared in %d ms" % [_asked, Time.get_ticks_msec() - t0])


## One line: the library's copy is the script's, and over `rect` (cells) its
## answers are the script's. `full` asks more of each.
func _same(when: String, rect: Rect2i, full := false) -> void:
	var bad: Array[String] = []
	var was := _asked
	var d := _map.drift()
	if d != "":
		bad.append("its copy differs (%s)" % d)
	_note(bad, _cells_wrong(rect), "cells")
	_note(bad, _steps_wrong(rect, 1 if full else 3), "steps")
	_note(bad, _ground_wrong(_ground_points(rect, 6000 if full else 500)), "heights of the ground")
	_note(bad, _centers_wrong(rect, 7 if full else 1), "cell centers")
	_note(bad, _trees_wrong(rect, 1200 if full else 120), "answers about trees and the nearest ground")
	_note(bad, _sight_wrong(rect, 20000 if full else 1500), "sight lines")
	_note(bad, _rays_wrong(rect, 300 if full else 30), "rays")
	_note(bad, _access_wrong(60 if full else 12), "lists of the cells beside a building")
	var g0 := _ground_mesh_wrong(rect)
	if g0 != "":
		bad.append("the ground's mesh (%s)" % g0)
	var r := _regions_wrong()
	if r != "":
		bad.append("regions (%s)" % r)
	if _map.all_fence_edges() != _ref.all_fence_edges():
		bad.append("the list of fence edges")
	if full:
		# The graphs as they have been kept edit by edit: the same steps as
		# built anew, in whatever order they were made.
		var g := _graphs_wrong(false)
		if g != "":
			bad.append("graphs (%s)" % g)
	_check(bad.is_empty(), "%s the library's map is the script's, and so are its answers (%d compared%s)" % [when, _asked - was, "" if bad.is_empty() else "; wrong: " + ", ".join(bad)])


func _note(bad: Array[String], wrong: int, what: String) -> void:
	if wrong > 0:
		bad.append("%d %s" % [wrong, what])


## What lies on each cell: the library's bits (`flags_at`), who may stand
## there (`is_walkable`, `is_visitor_cell`, `is_staff_cell`, `is_drivable`),
## and `built` against `bld`.
func _cells_wrong(rect: Rect2i) -> int:
	var wrong := 0
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var c := Vector2i(x, z)
			if _map.in_bounds(c) and _map.built[z * _map.n + x] != ParkMap._built_code(_map.bld[z * _map.n + x], c):
				wrong += 1
			if _map.in_bounds(c) and _map._cell_surface(x, z) != _ref.cell_surface(x, z):
				wrong += 1
			if _map.bend_code(x, z) != _ref.bend_code(x, z):
				wrong += 1
			if int(_k.flags_at(x, z)) != _ref.flags(c):
				wrong += 1
			if _map.is_walkable(c) != _ref.is_walkable(c) or _map.is_visitor_cell(c) != _ref.is_visitor_cell(c) \
					or _map.is_staff_cell(c) != _ref.is_staff_cell(c) or _map.is_drivable(c) != _ref.is_drivable(c):
				wrong += 1
			_asked += 7
	return wrong


## The ground's mesh (`Terrain._build_chunk`, the library's `ground_chunk`)
## of every chunk that `rect` (cells) touches against the GDScript's
## (`MapRef.ground_chunk`), byte for byte: "" if all the same, otherwise the
## first difference.
func _ground_mesh_wrong(rect: Rect2i) -> String:
	var n := _t.n
	var tint := _t.tint_grid()
	var names: Array[String] = ["vertex", "normal", "color", "uv", "uv2"]
	for cz in range(maxi(0, rect.position.y) / Terrain.CHUNK, mini(n - 1, rect.end.y) / Terrain.CHUNK + 1):
		for cx in range(maxi(0, rect.position.x) / Terrain.CHUNK, mini(n - 1, rect.end.x) / Terrain.CHUNK + 1):
			var c := Vector2i(cx, cz)
			var x0 := cx * Terrain.CHUNK
			var z0 := cz * Terrain.CHUNK
			var w := mini(Terrain.CHUNK, n - x0)
			var d := mini(Terrain.CHUNK, n - z0)
			var count: int = _k.ground_chunk(n, _t.cell, x0, z0, w, d, tint, Game.WATER_LEVEL, 3)
			if count != w * d * 6:
				return "chunk %s: %d vertices, not %d" % [c, count, w * d * 6]
			var got: Array = [_k.ground_verts(), _k.ground_normals(), _k.ground_colors(), _k.ground_uv(), _k.ground_uv2()]
			var want: Array = _ref.ground_chunk(c)
			_asked += count
			for k in 5:
				if got[k].to_byte_array() != want[k].to_byte_array():
					for i in count:
						if var_to_bytes(got[k][i]) != var_to_bytes(want[k][i]):
							return "chunk %s, %s %d: %s, not %s" % [c, names[k], i, got[k][i], want[k][i]]
					return "chunk %s: the %s arrays differ" % [c, names[k]]
	return ""


## `can_step`, `can_step_ortho`, `fenced` and the library's `may_step` from
## every cell of `rect` to its eight neighbors, to itself and (every `thin`th
## cell) to cells further off.
func _steps_wrong(rect: Rect2i, thin: int) -> int:
	var wrong := 0
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var a := Vector2i(x, z)
			var more := (x * 7 + z * 13) % (thin * 5) == 0
			for d in NEAR9:
				var b := a + d
				if _map.can_step(a, b) != _ref.can_step(a, b):
					wrong += 1
				if _map.fenced(a, b) != _ref.fenced(a, b):
					wrong += 1
				_asked += 2
				# A vehicle on the move: through gates, or (a bus) not.
				if _map.in_bounds(a) and _map.in_bounds(b):
					if _map.vehicle_fenced(a, b) != _ref.vehicle_fenced(a, b) or _map.vehicle_fenced(a, b, false) != _ref.vehicle_fenced(a, b, false):
						wrong += 1
					_asked += 2
				if more or thin > 1:
					if (int(_k.may_step(x, z, b.x, b.y)) == 1) != _ref.may_step(a, b) or _map.can_step_ortho(a, b) != _ref.can_step_ortho(a, b):
						wrong += 1
					_asked += 2
			# A bus's steps (route.zig busSteps): a vehicle's, none across a fence.
			if _map.in_bounds(a):
				var bus := 0
				for k in 8:
					if _ref.can_drive(a, a + STEP_TO[k], true):
						bus |= 1 << k
				if int(_k.bus_steps(x, z)) != bus:
					wrong += 1
				# And a staff vehicle's: through gates (2026-12-13).
				var car := 0
				for k in 8:
					if _ref.can_drive(a, a + STEP_TO[k]):
						car |= 1 << k
				if int(_k.vehicle_steps(x, z)) != car:
					wrong += 1
				_asked += 2
			if more:
				for d in FAR3:
					var b := a + d
					if _map.can_step(a, b) != _ref.can_step(a, b) or _map.fenced(a, b) != _ref.fenced(a, b) \
							or (int(_k.may_step(x, z, b.x, b.y)) == 1) != _ref.may_step(a, b) or _map.can_step_ortho(a, b) != _ref.can_step_ortho(a, b):
						wrong += 1
					_asked += 4
	return wrong


## World points (x, z) over `rect`: `count` anywhere (some on cell corners and
## edges), and a grid of points over every bridge cell and the cells beside it.
func _ground_points(rect: Rect2i, count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cell := Game.CELL
	for i in count:
		var p := Vector2(_rng.randf_range(rect.position.x, rect.end.x), _rng.randf_range(rect.position.y, rect.end.y))
		if i % 8 == 0:
			p = p.round()
		elif i % 8 == 1:
			p = Vector2(roundf(p.x), p.y)
		out.append(p * cell)
	var seen := {}
	for z in range(maxi(0, rect.position.y), mini(_map.n, rect.end.y)):
		for x in range(maxi(0, rect.position.x), mini(_map.n, rect.end.x)):
			if _map.bridge[z * _map.n + x] == 0:
				continue
			for d: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var c := Vector2i(x, z) + d
				if seen.has(c):
					continue
				seen[c] = true
				for fz: float in [0.0, 0.02, 0.25, 0.5, 0.75, 0.98]:
					for fx: float in [0.0, 0.02, 0.25, 0.5, 0.75, 0.98]:
						out.append(Vector2(c.x + fx, c.y + fz) * cell)
	return out


func _ground_wrong(points: PackedVector2Array) -> int:
	var wrong := 0
	for p in points:
		if _map.ground_y(p.x, p.y) != _ref.ground_y(p.x, p.y):
			wrong += 1
		if _map.road_y(p.x, p.y) != _ref.road_y(p.x, p.y):
			wrong += 1
	_asked += points.size() * 2
	return wrong


func _centers_wrong(rect: Rect2i, every: int) -> int:
	var wrong := 0
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if (x + z * 3) % every != 0 and not (_map.in_bounds(Vector2i(x, z)) and _map.bridge[z * _map.n + x] != 0):
				continue
			if _map.cell_center(Vector2i(x, z)) != _ref.cell_center(Vector2i(x, z)):
				wrong += 1
			_asked += 1
	return wrong


## `tree_fraction`, `giant_near` and `nearest_walkable` round `count` cells of `rect`.
func _trees_wrong(rect: Rect2i, count: int) -> int:
	var wrong := 0
	for i in count:
		var c := Vector2i(_rng.randi_range(rect.position.x, rect.end.x - 1), _rng.randi_range(rect.position.y, rect.end.y - 1))
		for r: int in [0, 1, 3, 6]:
			if _map.tree_fraction(c, r) != _ref.tree_fraction(c, r):
				wrong += 1
			if _map.giant_near(c, r) != _ref.giant_near(c, r):
				wrong += 1
		for radius: int in [0, 2, 4, 7]:
			if _map.nearest_walkable(c, radius) != _ref.nearest_walkable(c, radius):
				wrong += 1
		_asked += 12
	return wrong


const EYES: Array[float] = [1.6, 1.6, 0.4, 4.0, 12.0, 40.0]
const TARGETS: Array[float] = [0.5, 1.5, 3.0, 6.0, 9.5, 14.0, 20.0]

## `sight` between `count` pairs of points over `rect`, from a guest's eye to
## a balloon's, to targets from the ground to over the giants' crowns.
func _sight_wrong(rect: Rect2i, count: int) -> int:
	var wrong := 0
	var cell := Game.CELL
	for i in count:
		var a := Vector2(_rng.randf_range(rect.position.x, rect.end.x), _rng.randf_range(rect.position.y, rect.end.y)) * cell
		var b := a + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(1.0, 110.0)
		var eye := Vector3(a.x, _t.height_at(a.x, a.y) + EYES[i % EYES.size()], a.y)
		var target := Vector3(b.x, _t.height_at(b.x, b.y) + TARGETS[i % TARGETS.size()], b.y)
		if _map.sight(eye, target) != _ref.sight(eye, target):
			wrong += 1
	_asked += count
	return wrong


## `raycast` for `count` rays from over `rect`, most of them down at the ground.
func _rays_wrong(rect: Rect2i, count: int) -> int:
	var wrong := 0
	var cell := Game.CELL
	for i in count:
		var from := Vector3(_rng.randf_range(rect.position.x, rect.end.x) * cell, _rng.randf_range(1.0, 140.0), _rng.randf_range(rect.position.y, rect.end.y) * cell)
		var dir := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 0.15), _rng.randf_range(-1.0, 1.0)).normalized()
		var far := _rng.randf_range(20.0, 900.0)
		var want: Variant = _ref.raycast(from, dir, far)
		var got: Variant = _t.raycast(from, dir, far)
		if (want == null) != (got == null) or (want != null and got != want):
			wrong += 1
	_asked += count
	return wrong


## The bits of `ParkMap.dino_steps`, in order: east, west, south, north,
## southeast, southwest, northeast, northwest.
const STEP_TO: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
var STEP_BIT := {}   # the same by how far the neighbor's index is from the cell's


## The map's two path graphs against the ones the
## GDScript rebuild makes from the same arrays, and the steps the library
## takes from each cell (a dinosaur's and a vehicle's) against the dinosaurs'
## graph and the grid the GDScript makes. `exact`: every cell's links in the
## same order too (right after a rebuild). "" if all the same.
func _graphs_wrong(exact: bool) -> String:
	var n := _map.n
	var dino := AStar2D.new()
	var visitor := AStar2D.new()
	var staff := AStar2D.new()
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, n, n)
	grid.cell_size = Vector2.ONE
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var water := _ref.rebuild(dino, visitor, staff, grid)
	_asked += n * n * 7
	STEP_BIT.clear()
	for d in 8:
		STEP_BIT[STEP_TO[d].y * n + STEP_TO[d].x] = 1 << d
	if water != _map.water:
		return "the water"
	if _map.visitor_graph.get_point_count() != visitor.get_point_count() or _map.staff_graph.get_point_count() != staff.get_point_count():
		return "how many points (%d, %d, not %d, %d)" % [_map.visitor_graph.get_point_count(), _map.staff_graph.get_point_count(), visitor.get_point_count(), staff.get_point_count()]
	var pairs: Array = [[_map.visitor_graph, visitor, "a guest's"], [_map.staff_graph, staff, "the staff's"]]
	for i in n * n:
		var c := Vector2i(i % n, i / n)
		for pair: Array in pairs:
			var have: AStar2D = pair[0]
			var want: AStar2D = pair[1]
			if have.has_point(i) != want.has_point(i):
				return "%s point at %s" % [pair[2], c]
			if not want.has_point(i):
				continue
			var a := have.get_point_connections(i)
			var b := want.get_point_connections(i)
			if not exact:
				a.sort()
				b.sort()
			if a != b or have.get_point_position(i) != want.get_point_position(i) or have.get_point_weight_scale(i) != want.get_point_weight_scale(i):
				return "%s steps from %s (%s, not %s)" % [pair[2], c, a, b]
		# The steps the library's route search takes from the cell are the
		# links of the dinosaurs' graph, and a vehicle's the grid's.
		var steps := 0
		for id in dino.get_point_connections(i):
			steps |= int(STEP_BIT.get(id - i, 256))
		if _map.dino_steps(c) != steps:
			return "a dinosaur's steps from %s (%d, not %d)" % [c, _map.dino_steps(c), steps]
		# A vehicle's: the grid's, less a fence crossed but straight through a gate.
		var drive := 0
		for d in 8:
			var q := c + STEP_TO[d]
			if grid.is_in_boundsv(q) and not grid.is_point_solid(q) and (d < 4 or (not grid.is_point_solid(Vector2i(q.x, c.y)) and not grid.is_point_solid(Vector2i(c.x, q.y)))) and _ref.can_drive(c, q):
				drive |= 1 << d
		if int(_k.vehicle_steps(c.x, c.y)) != drive:
			return "a vehicle's steps from %s (%d, not %d)" % [c, int(_k.vehicle_steps(c.x, c.y)), drive]
	return ""


## Routes: the library's search over the map (native/src/route.zig) against
## the engine's on the graphs the GDScript rebuild makes from the same
## arrays. `dinos` pairs of cells for a dinosaur and `cars` for a vehicle, a
## third anywhere on the map and the rest within 40 cells. A route is there
## exactly when the engine finds one, runs from the one cell to the other by
## steps the GDScript allows, and costs no more than the engine's (ties may
## run through other cells). Then what one costs to find.
func _routes(dinos: int, cars: int) -> void:
	var n := _map.n
	var dino := AStar2D.new()
	var visitor := AStar2D.new()
	var staff := AStar2D.new()
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, n, n)
	grid.cell_size = Vector2.ONE
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	_ref.rebuild(dino, visitor, staff, grid)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711
	# A vehicle's routes keep to fences and gates since 2026-12-13, which the
	# engine's grid can't hold: they are checked by `_fenced_routes`.
	for vehicle: bool in [false]:
		var bad := ""
		var found := 0
		var none := 0
		var other := 0     # as short, through other cells
		var shorter := 0   # the engine's was longer (it adds in 32 bits)
		var engine_us := [0, 0]   # routes found, pairs with no way
		var library_us := [0, 0]
		var looked := 0
		var steps := 0
		var pairs := cars if vehicle else dinos
		for k in pairs:
			var a := Vector2i(rng.randi_range(0, n - 1), rng.randi_range(0, n - 1))
			if vehicle and not _ref.is_drivable(a):
				a = _ref.nearest_walkable(a)
				if a == ParkMap.NO_CELL:
					continue
			var b := Vector2i(rng.randi_range(0, n - 1), rng.randi_range(0, n - 1))
			if k % 3 != 0:
				b = Vector2i(clampi(a.x + rng.randi_range(-40, 40), 0, n - 1), clampi(a.y + rng.randi_range(-40, 40), 0, n - 1))
			if k % 7 == 3:
				b = a
			var ia := a.y * n + a.x
			var ib := b.y * n + b.x
			var want := PackedInt64Array()
			var t := Time.get_ticks_usec()
			if vehicle:
				for c: Vector2i in grid.get_id_path(a, b):
					want.append(c.y * n + c.x)
			else:
				want = dino.get_id_path(ia, ib)
			var engine_took := Time.get_ticks_usec() - t
			t = Time.get_ticks_usec()
			var got := _map.vehicle_path(ia, ib) if vehicle else _map.dino_path(ia, ib)
			var library_took := Time.get_ticks_usec() - t
			_asked += 1
			if want.is_empty() != got.is_empty():
				bad = "%s to %s: %s" % [a, b, "the engine finds a way and the library none" if got.is_empty() else "the library finds a way and the engine none"]
				break
			var which := 1 if got.is_empty() else 0
			engine_us[which] += engine_took
			library_us[which] += library_took
			if got.is_empty():
				none += 1
				continue
			found += 1
			looked += int(_k.route_expanded())
			steps += got.size() - 1
			if got[0] != ia or got[got.size() - 1] != ib:
				bad = "%s to %s: the route does not run from the one to the other" % [a, b]
				break
			for i in range(1, got.size()):
				var p := Vector2i(got[i - 1] % n, got[i - 1] / n)
				var q := Vector2i(got[i] % n, got[i] / n)
				var open := false
				if maxi(absi(p.x - q.x), absi(p.y - q.y)) == 1:
					if vehicle:
						open = _ref.is_drivable(q) and (p.x == q.x or p.y == q.y or (_ref.is_drivable(Vector2i(q.x, p.y)) and _ref.is_drivable(Vector2i(p.x, q.y))))
					else:
						open = _ref.can_step(p, q)
				if not open:
					bad = "%s to %s: the step from %s to %s is not open" % [a, b, p, q]
					break
			if bad != "":
				break
			var mine := _route_cost(got, vehicle)
			var theirs := _route_cost(want, vehicle)
			if mine > theirs + 1e-9 or absf(_k.route_cost(got, int(vehicle), int(ParkMap.OFFROAD_WEIGHT)) - mine) > 1e-9:
				bad = "%s to %s: the route costs %.6f, the engine's %.6f" % [a, b, mine, theirs]
				break
			if theirs > mine + 1e-6:
				shorter += 1
			elif got != want:
				other += 1
		var who := "a vehicle's" if vehicle else "a dinosaur's"
		_check(bad == "" and found > pairs / 6 and none > 0, "%s routes: %d found where the engine finds one and none where it finds none (%d), every step open, none longer than the engine's (%d as short through other cells, %d shorter)%s" % [
			who, found, none, other, shorter, "" if bad == "" else " (wrong: %s)" % bad])
		print("NATIVE route speed, %s: a route found (%d steps on average) %.0f us by the engine's graph and %.0f us by the library (%d cells looked at); no way %.0f us and %.1f us" % [
			who, steps / maxi(1, found), float(engine_us[0]) / maxi(1, found), float(library_us[0]) / maxi(1, found), looked / maxi(1, found),
			float(engine_us[1]) / maxi(1, none), float(library_us[1]) / maxi(1, none)])
	# Long ways: between cells anywhere on the open land.
	_map.ensure_regions()
	var land: PackedInt32Array = _map.region_cells.get(_map.region_largest, PackedInt32Array())
	if land.size() < 100:
		return
	var ends: Array[Vector2i] = []
	for k in 300:
		ends.append(Vector2i(land[rng.randi() % land.size()], land[rng.randi() % land.size()]))
	for vehicle: bool in [false, true]:
		var steps := 0
		var looked := 0
		var worst := 0
		var t := Time.get_ticks_usec()
		for e in ends:
			var t1 := Time.get_ticks_usec()
			var r: PackedInt64Array = _map.vehicle_path(e.x, e.y) if vehicle else _map.dino_path(e.x, e.y)
			worst = maxi(worst, Time.get_ticks_usec() - t1)
			steps += r.size()
			looked += int(_k.route_expanded())
		var library := (Time.get_ticks_usec() - t) / float(ends.size())
		var worst_engine := 0
		t = Time.get_ticks_usec()
		for e in ends:
			var t1 := Time.get_ticks_usec()
			if vehicle:
				grid.get_id_path(Vector2i(e.x % n, e.x / n), Vector2i(e.y % n, e.y / n))
			else:
				dino.get_id_path(e.x, e.y)
			worst_engine = maxi(worst_engine, Time.get_ticks_usec() - t1)
		var engine := (Time.get_ticks_usec() - t) / float(ends.size())
		print("NATIVE route speed, %s across the open land (%d steps on average): %.0f us by the engine's graph (the slowest %.1f ms) and %.0f us by the library (the slowest %.1f ms; %d cells looked at, %.0f ns a cell)" % [
			"a vehicle's" if vehicle else "a dinosaur's", steps / ends.size(), engine, worst_engine / 1000.0, library, worst / 1000.0, looked / ends.size(), library * 1000.0 * ends.size() / maxi(1, looked)])


## A vehicle's routes (`vehicle_path`, route.zig's `.vehicle`: through gates)
## or a bus's (`bus`: `.bus`, no fence at all) against the engine's AStar2D on
## a graph the GDScript makes of the steps `MapRef.can_drive(a, b, bus)`
## allows, each cell weighing `ParkMap.wheel_weight`: a
## route exactly when the engine finds one, every step open, none dearer.
## For a bus, then how many go round or find no way where a staff vehicle's
## route goes through a gate.
func _fenced_routes(pairs: int, bus: bool) -> void:
	var n := _map.n
	var t := Time.get_ticks_msec()
	var g := AStar2D.new()
	g.reserve_space(n * n)
	for z in n:
		for x in n:
			var c := Vector2i(x, z)
			if _ref.is_drivable(c):
				g.add_point(z * n + x, Vector2(x, z), _map.wheel_weight(z * n + x))
	for z in n:
		for x in n:
			var c := Vector2i(x, z)
			if not g.has_point(z * n + x):
				continue
			for k: int in [0, 2, 4, 5]:   # east, south, southeast, southwest: each pair once
				var q: Vector2i = c + STEP_TO[k]
				if _ref.can_drive(c, q, bus):
					g.connect_points(z * n + x, q.y * n + q.x)
	var built := Time.get_ticks_msec() - t
	var rng := RandomNumberGenerator.new()
	rng.seed = 4712 if bus else 4713
	var bad := ""
	var found := 0
	var none := 0
	var round_fence := 0   # dearer than a staff vehicle's way, or none where it has one
	for k in pairs:
		var a := Vector2i(rng.randi_range(0, n - 1), rng.randi_range(0, n - 1))
		if not _ref.is_drivable(a):
			a = _ref.nearest_walkable(a)
			if a == ParkMap.NO_CELL:
				continue
		var b := Vector2i(rng.randi_range(0, n - 1), rng.randi_range(0, n - 1))
		if k % 3 != 0:
			b = Vector2i(clampi(a.x + rng.randi_range(-40, 40), 0, n - 1), clampi(a.y + rng.randi_range(-40, 40), 0, n - 1))
		if k % 7 == 3:
			b = a
		var ia := a.y * n + a.x
		var ib := b.y * n + b.x
		var want := PackedInt64Array()
		if g.has_point(ia) and g.has_point(ib):
			want = g.get_id_path(ia, ib)
		var got := _map.vehicle_path(ia, ib, bus)
		var staff := _map.vehicle_path(ia, ib)
		_asked += 1
		if want.is_empty() != got.is_empty():
			bad = "%s to %s: %s" % [a, b, "the engine finds a way and the library none" if got.is_empty() else "the library finds a way and the engine none"]
			break
		if got.is_empty():
			none += 1
			if not staff.is_empty():
				round_fence += 1
			continue
		found += 1
		if got[0] != ia or got[got.size() - 1] != ib:
			bad = "%s to %s: the route does not run from the one to the other" % [a, b]
			break
		for i in range(1, got.size()):
			var p := Vector2i(got[i - 1] % n, got[i - 1] / n)
			var q := Vector2i(got[i] % n, got[i] / n)
			if not _ref.can_drive(p, q, bus):
				bad = "%s to %s: the step from %s to %s is not open to a %s" % [a, b, p, q, "bus" if bus else "vehicle"]
				break
		if bad != "":
			break
		var mine := _route_cost(got, true)
		var theirs := _route_cost(want, true)
		if mine > theirs + 1e-9 or absf(_k.route_cost(got, 1, int(ParkMap.OFFROAD_WEIGHT)) - mine) > 1e-9:
			bad = "%s to %s: the route costs %.6f, the engine's %.6f" % [a, b, mine, theirs]
			break
		if mine > _route_cost(staff, true) + 1e-6:
			round_fence += 1
	if not bus:
		_check(bad == "" and found > pairs / 6 and none > 0,
			"a vehicle's routes: %d found where the engine finds one and none where it finds none (%d), every step open, across a fence only through a gate, none dearer than the engine's (graph made in %d ms)%s" % [
				found, none, built, "" if bad == "" else " (wrong: %s)" % bad])
		return
	var gated_park := not _map.gate_edges().is_empty()
	_check(bad == "" and found > pairs / 6 and none > 0 and (round_fence > 0 or not gated_park),
		"a bus's routes: %d found where the engine finds one and none where it finds none (%d), every step open to a bus, none dearer than the engine's; %d go round a gate or find no way where a staff vehicle drives through one (graph made in %d ms)%s" % [
			found, none, round_fence, built, "" if bad == "" else " (wrong: %s)" % bad])


## What a route of cells costs: a straight step 1, a diagonal the square root
## of 2, and for a vehicle times the cell's `ParkMap.wheel_weight`.
func _route_cost(ids: PackedInt64Array, vehicle: bool) -> float:
	var n := _map.n
	var straight := 0
	var diagonal := 0
	for i in range(1, ids.size()):
		var w := int(_map.wheel_weight(ids[i])) if vehicle else 1
		if ids[i - 1] % n != ids[i] % n and ids[i - 1] / n != ids[i] / n:
			diagonal += w
		else:
			straight += w
	return straight + diagonal * sqrt(2.0)


## `access_cells` for `count` buildings (every `step`th) and every kind of
## cell, twice over: the second answer is the remembered one.
func _access_wrong(count: int) -> int:
	var wrong := 0
	var all: Array = Game.buildings
	if all.is_empty():
		return 0
	var step := maxi(1, all.size() / count)
	for k in range(0, all.size(), step):
		var b: Building = Game.live(all[k])
		if b == null:
			continue
		for kind: String in ["visitor", "staff", "track", "road", "dino"]:
			var want := _ref.access_cells(b, kind)
			var got := _map.access_cells(b, kind)
			got.append(Vector2i(-9, -9))   # the answer is the caller's: this must not reach the next one
			if got.slice(0, got.size() - 1) != want or _map.access_cells(b, kind) != want:
				wrong += 1
			_asked += 2
	return wrong


## The regions as the game has them (`ParkMap.ensure_regions`, which fetches
## the library's flood) against the flood in GDScript: every cell's region,
## each region's cells in order, its shore, its fresh shore, whether guests
## can walk in and whether its fence is weak, the largest, and the sea. And
## the library's own answers, which a kernel gets. "" if all the same.
func _regions_wrong() -> String:
	_ref.flood()
	_map.ensure_regions()
	_asked += 1
	if _map.region != _ref.region:
		return "the region of a cell"
	if _map.region_cells.size() != _ref.region_cells.size():
		return "%d regions, not %d" % [_map.region_cells.size(), _ref.region_cells.size()]
	if _map.region_largest != _ref.region_largest:
		return "the largest"
	if _map.region_cells != _ref.region_cells:
		return "a region's cells"
	if _map.region_public != _ref.region_public:
		return "which regions are public"
	if _map.region_weak != _ref.region_weak:
		return "which regions are weak"
	if _map.region_shore != _ref.region_shore:
		return "a region's shore"
	if _map.fresh_shore != _ref.fresh_shore:
		return "a region's fresh shore"
	if _map.sea != _ref.sea:
		return "the sea"
	# What a kernel is told is what the script has: the same numbers.
	var grid: PackedInt32Array = _k.region_grid()
	if grid != _map.region:
		return "the library's region of a cell"
	var info: PackedInt32Array = _k.region_info()
	if info[0] != _map.region_cells.size() or info[1] != _map.region_largest:
		return "the library's count or largest"
	for i in 400:
		var c := Vector2i(_rng.randi_range(-2, _map.n + 1), _rng.randi_range(-2, _map.n + 1))
		if int(_k.region_at(c.x, c.y)) != _ref.region_of(c) or _map.region_of(c) != _ref.region_of(c):
			return "region_of %s" % c
		if _map.is_fresh(c) != _ref.is_fresh(c):
			return "is_fresh %s" % c
	_asked += 800
	return ""


## The first block of `w` by `h` cells of open, dry ground in the park's
## largest region with nothing on it but trees, away from the map's edge, and
## (`gentle`) fairly level and not low. NO_CELL if there is none.
func _site(w: int, h: int, gentle := true) -> Vector2i:
	var n := _map.n
	_map.ensure_regions()
	# Cells that will not do, summed so that a block is four lookups.
	var sum := PackedInt32Array()
	sum.resize((n + 1) * (n + 1))
	for z in n:
		var row := 0
		for x in n:
			var i := z * n + x
			var c := Vector2i(x, z)
			var bad := _map.water[i] != 0 or _map.bld[i] != null or _map.path[i] != 0 or _map.road[i] != 0 or _map.track[i] != 0 or _map.bridge[i] != 0 \
				or _map.region[i] != _map.region_largest or _map.fence_h[i] > 0.0 or _map.fence_v[z * (n + 1) + x] > 0.0 \
				or (gentle and (_t.cell_slope(c) > 1.6 or _t.cell_height(c) < 0.6))
			row += 1 if bad else 0
			sum[(z + 1) * (n + 1) + x + 1] = sum[z * (n + 1) + x + 1] + row
	# 10 cells clear of the top and left edges, 8 of the others. A step of one:
	# the showcase's only block sat on an even column, and the fourth cell of
	# the road beside it (higher x, the west side) took that column. The open
	# ground is the next column over.
	for z in range(10, n - h - 8):
		for x in range(10, n - w - 8):
			if sum[(z + h) * (n + 1) + x + w] - sum[z * (n + 1) + x + w] - sum[(z + h) * (n + 1) + x] + sum[z * (n + 1) + x] == 0:
				return Vector2i(x, z)
	return ParkMap.NO_CELL


func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var c := a
	while true:
		out.append(c)
		if c == b:
			break
		c += d
	return out


## A bridge of `kind` from `a` to `b`; true if it was built.
func _bridge(a: Vector2i, b: Vector2i, kind: int, wide := 1) -> bool:
	var plan := _map.bridge_plan(a, b, kind, false, wide)
	if String(plan["problem"]) != "":
		print("NATIVE (no bridge %s to %s: %s)" % [a, b, plan["problem"]])
		return false
	_map.build_bridge(plan, kind)
	return true


## Over the same canal as a new bridge, load the older one- and three-strip
## decks. Migration must reuse the center line and grow exactly to today's
## footprint. The final bridge stays in place for the map comparisons.
func _old_road_bridges(a: Vector2i, b: Vector2i) -> bool:
	var m := _map
	var plan := m.bridge_plan(a, b, ParkMap.BRIDGE_ROAD)
	if plan["problem"] != "":
		return false
	var line: Array[Vector2i] = plan["line"]
	var cells: Array[Vector2i] = plan["cells"]
	var across := Vector2i(0, 1)
	for width: int in [1, 3]:
		var strips: Array[Vector2i] = []
		for c in cells:
			if absi(c.y - a.y) <= width / 2:
				strips.append(c)
		m.add_bridge(line, ParkMap.BRIDGE_ROAD, strips, 0)
		if width == 3:
			var edge := m.edge_between(line[0] + across * 2, line[0] + across * 3)
			m.add_fences([edge] as Array[Vector3i])
			m.widen_fourth_bridges()
			_check(m.edge_hp(edge) > 0.0 and m.bridge_cells(line[0]).size() == strips.size(),
				"a fence in the water blocks a fourth bridge strip")
			m.remove_fence(edge)
			m.widen_fourth_bridges()
			m.widen_fourth_bridges()
		else:
			m.widen_bridges()
			m.widen_bridges()
		var deck := m.bridge_cells(line[0])
		var matches := deck.size() == cells.size()
		for c in cells:
			matches = matches and m.is_bridge(c)
		_check(matches, "a %d-strip road bridge widens once to exactly the new four strips" % width)
		if width == 1:
			m.remove_bridge(line[0])
	return true


## A version 9 park of its own, so the test needs no particular island or
## free space on it. Six three-cell roads cross the same canal (x 36..39).
## The first can grow all the way. The other bridges have a tree on the
## bank, a rock in the water, a steep bank, water past a landing or a
## parallel bridge one strip away.
func _load_old_roads() -> void:
	var t := Terrain.new()
	var heights := PackedFloat32Array()
	heights.resize(65 * 65)
	heights.fill(0.5)
	t.load_heights(64, heights)
	t.set_rect_height(Vector2i(37, 0), Vector2i(2, 64), -1.5)
	# The fourth cell of the road at z=28 would run through a pond (x 16..18)
	# and up a steep bank (19..20). The last bridge has a cliff at x 34..35.
	t.set_corners([Vector2i(17, 31), Vector2i(18, 31)], -2.5)
	# The new strip at z=22 would have to extend the old deck west
	# onto the dry lanes at x=35 to span this inlet.
	t.set_corners([Vector2i(36, 23)], -2.5)
	t.set_corners([Vector2i(20, 31), Vector2i(35, 57)], 4.5)
	var m := ParkMap.new()
	m.setup(t)
	m.rebuild_all()
	for z: int in [12, 20, 28, 44, 50, 54]:
		var deck: Array[Vector2i] = []
		for row in range(z - 1, z + 2):
			m.add_roads(_line(Vector2i(5, row), Vector2i(58, row)))
			deck.append_array(_line(Vector2i(36, row), Vector2i(39, row)))
		m.add_bridge(_line(Vector2i(36, z), Vector2i(39, z)), ParkMap.BRIDGE_ROAD, deck, 0)
	# Beside the road at z 28, x 10..15 are a tree, a rock, a two-cell
	# statue and a fence across the proposed strip (no new gate).
	m.add_tree(Vector2i(10, 30))
	m.add_rock(Vector2i(11, 30), 1, 1)
	m.add_fences([Vector3i(15, 30, 1)])
	m.add_tree(Vector2i(35, 30))
	m.add_rock(Vector2i(37, 46), 0, 2)
	var save := {
		"version": 9, "cells": m.n, "terrain": Marshalls.raw_to_base64(t.heights.to_byte_array()),
		"map": m.to_dict(), "buildings": [{"type": "statue", "x": 12, "z": 30}],
		"game": {}, "research": {}, "events": {}, "staff": {}, "dinosaurs": [],
	}
	Game.test_state["native_v9"] = {
		"road": m.road, "bridge": m.bridge, "deck": m.deck, "heights": t.heights,
		"tree": m.tree, "rock": m.rock, "fence": m.fence_v,
	}
	Sim.unregister(m)
	m.free()
	t.free()
	# Read the JSON and reload as load_slot does, without a shared save file.
	Game.pending_load = SaveSystem._parse(SaveSystem._text({"version": 9}, save), "")
	_check(bool(Game.pending_load.get("widen_fourth", false)), "version 9 save requests a fourth road strip")
	if not failures.is_empty():
		_finish()
		return
	Loading.reload(get_tree())


## After main._restore, compare the whole map to the save plus just the
## clear strips. Neither a detour nor a displaced old strip can pass.
func _check_old_roads(saved: Dictionary) -> void:
	var m := Game.map
	var road: PackedByteArray = saved["road"]
	var bridge: PackedByteArray = saved["bridge"]
	var deck: PackedFloat32Array = saved["deck"]
	var clear := {
		14: [[5, 58]],
		22: [[5, 34], [40, 58]],
		30: [[5, 9], [21, 34], [40, 58]],
		46: [[5, 35], [40, 58]],
		52: [],  # keep the gap between the two parallel roads and decks
		56: [[5, 33], [40, 58]],
	}
	for z: int in clear:
		for stretch: Array in clear[z]:
			for x in range(stretch[0], stretch[1] + 1):
				var i := m.idx_v(Vector2i(x, z))
				road[i] = 1
				if x >= 36 and x <= 39:
					bridge[i] = ParkMap.BRIDGE_ROAD
					deck[i] = deck[i - m.n]
	_check(m.road == road, "only the clear stretches of saved three-cell roads gain a fourth cell")
	_check(m.bridge == bridge and m.deck == deck, "only the clear bridge grows and the five blocked decks stay intact")
	var statue := m.building_at(Vector2i(12, 30))
	_check(statue != null and statue.type == "statue" and statue.origin == Vector2i(12, 30)
		and m.tree == saved["tree"] and m.rock == saved["rock"] and m.fence_v == saved["fence"]
		and not m.is_gate(Vector3i(15, 30, 1)) and m.terrain.heights == saved["heights"],
		"the statue, trees, rocks, fence, pond and banks stay as saved")
	_check(m.drift() == "", "the loaded road and bridge cells agree with the native map")
	_check(_drive_old_road(6, 57) and _drive_old_road(57, 6), "a jeep drives the narrow road and bridge both ways")
	_check(m.remove_bridge(Vector2i(36, 50)) == 12 and m.bridge_cells(Vector2i(36, 54)).size() == 12,
		"two parallel decks can still be removed separately after loading")


func _drive_old_road(start: int, finish: int) -> bool:
	var m := Game.map
	var from := Vector2i(start, 28)
	var route := m.vehicle_route(from, Vector2i(finish, 28))
	if route.size() < 2:
		return false
	route.pop_front()
	var car := Node3D.new()
	add_child(car)
	car.position = m.cell_center(from)
	var driver := Drive.new(car)
	driver.heading = signi(finish - start) * PI * 0.5
	var narrow := false
	var crossed := false
	var arrived := false
	# Twice the 102 m journey at 10 m/s, with room to start and stop.
	for tick in 720:
		var done := driver.drive(route, 1.0 / 30.0, 10.0)
		var at := m.world_to_cell(car.position)
		if not m.is_road(at):
			break
		narrow = narrow or at.x == 14
		crossed = crossed or (at.x == 38 and m.is_bridge(at))
		if done:
			arrived = at.x == finish
			break
	driver.retire()
	car.free()
	return arrived and narrow and crossed


## A right angle, a straight cell and a diagonal of tour track, then a road
## corner. Taken up again so the edits below still start from bare ground.
## The bend is the road's, at the track's span (docs/concepts/movement.md).
func _track_curves(o: Vector2i) -> void:
	var m := _map
	var a := o + Vector2i(6, 6)
	var corner := o + Vector2i(16, 6)
	var b := o + Vector2i(16, 16)
	_check(m.lay_track(_line(a, corner)) > 0 and m.lay_track(_line(corner, b)) > 0, "a right-angle tour track was laid")
	var whole := 0
	var mismatch := 0
	var on_circle := false
	var straight_ok := false
	for z in range(a.y - 2, b.y + 4):
		for x in range(a.x - 2, corner.x + 4):
			var code := m.bend_code(x, z)
			if code != _ref.bend_code(x, z):
				mismatch += 1
			if code >= 401 and code < 601:
				whole += 1
				var c := Vector2i(x, z)
				if m.is_track(c):
					var center := m.bend_center(c)
					if center != Vector2.INF:
						var p := m.track_point(c)
						if absf(Vector2(p.x, p.z).distance_to(center) - 2.0 * Game.CELL) < 0.05:
							on_circle = true
			if code == 0 and x < corner.x - 5 and m.track_mid[m.idx_v(Vector2i(x, z))] == 1 and m.track_wide(Vector2i(x, z)):
				var p := m.track_point(Vector2i(x, z))
				var mid := m.cell_center(Vector2i(x, z))
				straight_ok = absf(p.x - (mid.x + Game.CELL * 0.5)) < 0.01 and absf(p.z - (mid.z + Game.CELL * 0.5)) < 0.01
	_check(mismatch == 0, "track bend codes match the script (%d cells differ)" % mismatch)
	_check(whole > 0, "a right-angle track has a whole bend (401..600), %d cells" % whole)
	_check(on_circle, "a corner track point sits on the radius-2 circle")
	_check(straight_ok, "a straight track point stays in the middle of the two cells")
	for z in range(a.y - 2, b.y + 5):
		for x in range(a.x - 2, corner.x + 5):
			if m.is_track(Vector2i(x, z)):
				m.remove_track(Vector2i(x, z))
	var d0 := o + Vector2i(6, 20)
	var far := d0 + Vector2i(7, 7)
	_check(m.lay_track(_line(d0, far)) > 0, "a diagonal tour track was laid")
	var route := m.tour_route(d0)
	_check(route.size() > 1 and route.has(far), "a diagonal tour route connects the run (got %d cells)" % route.size())
	var diag_mismatch := 0
	for z in range(d0.y - 2, far.y + 4):
		for x in range(d0.x - 2, far.x + 4):
			if m.bend_code(x, z) != _ref.bend_code(x, z):
				diag_mismatch += 1
	_check(diag_mismatch == 0, "diagonal bend codes match the script (%d cells differ)" % diag_mismatch)
	for z in range(d0.y - 2, far.y + 5):
		for x in range(d0.x - 2, far.x + 5):
			if m.is_track(Vector2i(x, z)):
				m.remove_track(Vector2i(x, z))
	var r0 := o + Vector2i(8, 8)
	var rc := o + Vector2i(20, 8)
	var r1 := o + Vector2i(20, 20)
	_check(m.lay_road(_line(r0, rc)) > 0 and m.lay_road(_line(rc, r1)) > 0, "a right-angle road was laid")
	var road_whole := 0
	var track_on_road := false
	var road_mismatch := 0
	for z in range(r0.y - 3, r1.y + 6):
		for x in range(r0.x - 3, rc.x + 6):
			var code := m.bend_code(x, z)
			if code != _ref.bend_code(x, z):
				road_mismatch += 1
			if code >= 1 and code <= 144:
				road_whole += 1
			if code >= 401:
				track_on_road = true
	_check(road_mismatch == 0, "road bend codes match the script (%d cells differ)" % road_mismatch)
	_check(road_whole > 0 and not track_on_road, "a road corner keeps a road bend and never a track code (%d whole)" % road_whole)
	for z in range(r0.y - 3, r1.y + 8):
		for x in range(r0.x - 3, rc.x + 8):
			if m.is_road(Vector2i(x, z)):
				m.remove_road(Vector2i(x, z))
	var left := 0
	for z in range(o.y, o.y + 34):
		for x in range(o.x, o.x + 40):
			if m.is_track(Vector2i(x, z)) or m.is_road(Vector2i(x, z)):
				left += 1
	_check(left == 0, "curve checks left the pad bare (%d cells still covered)" % left)


## Compare independent packed grids, including a sweep reaching in from off the map.
func _upkeep(c: Vector2i) -> void:
	var m := _map
	var saved := m.litter
	var scraps := PackedFloat32Array()
	scraps.resize(m.n * m.n)
	scraps[0] = 0.15
	scraps[1] = 0.33
	scraps[m.idx_v(c + Vector2i.RIGHT)] = 0.6
	scraps[m.idx_v(c + Vector2i.LEFT)] = 0.19
	scraps[m.idx_v(c + Vector2i.UP)] = 0.09
	scraps[m.idx_v(c + Vector2i.DOWN)] = 0.43
	m.set_litter(scraps.duplicate())
	var before := m.litter
	var rev := m.litter_version
	m.add_litter(c + Vector2i.UP, 0.7)
	m.add_litter(Vector2i.LEFT, 1.0)
	m.add_litter(c, 2.75)
	m.add_litter(c, 0.4)
	scraps[m.idx_v(c)] = 3.0
	_check(m.litter == scraps and before[m.idx_v(c)] == 0.0 and m.litter_version == rev + 2,
		"only paths take litter, capped at 3, leaving snapshots alone")
	_check(m.litter_stats() == _ref.litter_stats(scraps), "path litter mean and dirty share")
	var targets := PackedInt64Array()
	for id in m.staff_graph.get_point_ids():
		if scraps[id] >= Cleaner.SWEEP_FROM:
			targets.append(id)
	_check(m.littered(Cleaner.SWEEP_FROM) == targets, "cleaner targets keep staff graph order")
	for at: Vector2i in [c, Vector2i.LEFT, Vector2i.ZERO, Vector2i(m.n, m.n)]:
		_check(m.litter_near(at) == _ref.litter_near(at, scraps), "litter near %s" % at)
		rev = m.litter_version
		var got := m.sweep(at, 0.217)
		var want := _ref.sweep(at, 0.217, scraps)
		_check(got == want and m.litter == scraps and m.litter_version == rev + int(want > 0.0),
			"sweep amount, remaining scraps and revision at %s" % at)
	m.set_litter(saved)

	var g := Game.staff.grounds
	var original := g.cut_at
	var cuts := original.duplicate()
	var lengths: Array[float] = [0.2, 0.55, 0.71, 0.9, 1.2]
	for i in cuts.size():
		cuts[i] = Grounds.clock() - lengths[i % lengths.size()] * Grounds.GROW_DAYS
	g.set_cuts(cuts.duplicate())
	var wrong := 0
	for z in range(-1, m.n + 1):
		for x in range(-1, m.n + 1):
			var at := Vector2i(x, z)
			if g.untidy_at(at) != _ref.untidy_at(at, g.n, cuts):
				wrong += 1
	_check(wrong == 0, "untidy grass on and off the map (%d differ)" % wrong)
	var snapshot := g.cut_at
	g.cut(2)
	_check(snapshot[2] == cuts[2] and g.untidy_at(Vector2i(2 * Grounds.BLOCK, 0)) == 0.0,
		"mowing clears untidy grass and preserves the previous cuts")
	g.set_cuts(original)


## Every way the build tool, the terrain tools, a storm and a load change the
## map, on the block of open ground at `o`. After each the library's copy and
## its answers there are compared with the script's.
func _edits(o: Vector2i) -> void:
	var m := _map
	var site := Rect2i(o - Vector2i(3, 3), Vector2i(46, 40))
	var built_ok := true
	# Bare, level ground.
	for z in range(o.y, o.y + 34):
		for x in range(o.x, o.x + 40):
			m.remove_tree(Vector2i(x, z))
			m.remove_rock(Vector2i(x, z))
	_t.set_rect_height(o, Vector2i(40, 34), maxf(1.5, _t.cell_height(o + Vector2i(20, 17))))
	_same("the ground cleared and leveled:", site)
	_track_curves(o)
	# Paths, and a gate where the park has none.
	m.add_paths(_line(o + Vector2i(2, 2), o + Vector2i(37, 2)))
	m.add_paths(_line(o + Vector2i(6, 2), o + Vector2i(6, 4)))
	var gate_was := m.entrance_cell
	if not m.in_bounds(m.entrance_cell):
		m.set_entrance(o + Vector2i(2, 2))
	m.add_bollard(o + Vector2i(12, 2))
	_upkeep(o + Vector2i(20, 2))
	_same("paths, a gate and a bollard:", site)
	# An exhibit of basic fence, a divider of high fence, then every change to a fence.
	var x0 := o.x + 4
	var x1 := o.x + 16
	var z0 := o.y + 5
	var z1 := o.y + 13
	var ring: Array[Vector3i] = []
	ring.append_array(m.fence_line_edges(Vector2i(x0, z0), Vector2i(x1, z0)))
	ring.append_array(m.fence_line_edges(Vector2i(x0, z1), Vector2i(x1, z1)))
	ring.append_array(m.fence_line_edges(Vector2i(x0, z0), Vector2i(x0, z1)))
	ring.append_array(m.fence_line_edges(Vector2i(x1, z0), Vector2i(x1, z1)))
	var regions_were := m.region_cells.size()
	m.add_fences(ring)
	m.ensure_regions()
	var inside := m.region_of(Vector2i(x0 + 2, z0 + 2))
	_check(m.region_cells.size() == regions_were + 1 and m.is_exhibit(inside) and m.is_region_weak(inside), "a ring of fence makes an exhibit")
	_same("an exhibit fenced:", site)
	var divider := m.fence_line_edges(Vector2i(o.x + 10, z0), Vector2i(o.x + 10, z1))
	m.add_fences(divider, ParkMap.FENCE_HIGH)
	m.upgrade_fences(m.fence_line_edges(Vector2i(x0, z0), Vector2i(o.x + 10, z0)))
	m.damage_fence(ring[1], 100.0)
	m.damage_fence(ring[2], 1.0e6)   # battered down: the exhibit is open
	_same("a divider, an upgrade and a fence battered down:", site)
	m.repair_fence(ring[1])
	m.repair_fence(ring[2])
	m.remove_fence(divider[3])
	m.remove_fence(ring[ring.size() - 1])
	m.upgrade_fences([ring[ring.size() - 2]] as Array[Vector3i])
	_same("fences mended, taken down and upgraded:", site)
	m.add_fences([ring[ring.size() - 1]] as Array[Vector3i], ParkMap.FENCE_HIGH)
	# A path into the west half: that half is public, the other still an exhibit.
	m.add_paths(_line(o + Vector2i(6, 5), o + Vector2i(6, 8)))
	m.remove_fence(m.edge_between(o + Vector2i(6, 4), o + Vector2i(6, 5)))
	_same("a path into one half of it:", site)
	# Trees, a giant, rocks.
	for k in 30:
		m.add_tree(o + Vector2i(11 + k % 5, 6 + k / 5))
	m.add_tree(o + Vector2i(13, 11), true, ParkMap.TREE_GIANT)
	m.add_tree(o + Vector2i(19, 8), true, ParkMap.TREE_GIANT)
	m.remove_tree(o + Vector2i(12, 7))
	m.add_rock(o + Vector2i(18, 10), 1, 1)
	m.add_rock(o + Vector2i(19, 11), 0, 2)
	m.remove_rock(o + Vector2i(18, 10))
	_same("trees, giants and rocks:", site)
	# A road four cells wide, a footbridge over it, a tour track two cells wide.
	built_ok = m.lay_road(_line(o + Vector2i(3, 17), o + Vector2i(36, 17))) > 0 and built_ok
	built_ok = _bridge(o + Vector2i(10, 15), o + Vector2i(10, 20), ParkMap.BRIDGE_FOOT) and built_ok
	built_ok = _bridge(o + Vector2i(14, 15), o + Vector2i(14, 20), ParkMap.BRIDGE_FOOT, 3) and built_ok
	built_ok = m.lay_track(_line(o + Vector2i(3, 23), o + Vector2i(36, 23))) > 0 and built_ok
	_same("a road, footbridges over it and a tour track:", site)
	# A canal dug across all of them: what it drowns goes.
	_t.set_rect_height(o + Vector2i(24, 1), Vector2i(4, 32), -1.5)
	_check(m.is_water(o + Vector2i(25, 2)) and not m.is_road(o + Vector2i(25, 17)) and not m.is_track(o + Vector2i(25, 23)), "a canal dug across the path, the road and the track drowns them")
	_same("a canal dug across them:", site)
	# Bridges over it: a footbridge, a wide one, a road bridge, a track bridge.
	built_ok = _bridge(o + Vector2i(23, 2), o + Vector2i(28, 2), ParkMap.BRIDGE_FOOT) and built_ok
	built_ok = _bridge(o + Vector2i(23, 10), o + Vector2i(28, 10), ParkMap.BRIDGE_FOOT, 3) and built_ok
	built_ok = _old_road_bridges(o + Vector2i(23, 17), o + Vector2i(28, 17)) and built_ok
	built_ok = _bridge(o + Vector2i(23, 23), o + Vector2i(28, 23), ParkMap.BRIDGE_TRACK) and built_ok
	m.lay_road(_line(o + Vector2i(3, 17), o + Vector2i(22, 17)))
	m.lay_road(_line(o + Vector2i(29, 17), o + Vector2i(36, 17)))
	m.lay_track(_line(o + Vector2i(3, 23), o + Vector2i(22, 23)))
	m.lay_track(_line(o + Vector2i(30, 23), o + Vector2i(36, 23)))
	_check(built_ok, "the road, the track and every bridge were built")
	_same("four bridges over the canal:", site)
	# Buildings: one with footpaths through it, one put on a path's bollard, one taken away.
	var garden := BuildTool.spawn_building("grand_garden", o + Vector2i(30, 4))
	var statue := BuildTool.spawn_building("statue", o + Vector2i(6, 27))
	m.add_paths(_line(o + Vector2i(3, 30), o + Vector2i(9, 30)))
	m.add_bollard(o + Vector2i(5, 30))
	var shed := BuildTool.spawn_building("ruin_shed", o + Vector2i(11, 27))
	_same("three buildings:", site)
	m.remove_building(statue)
	Game.buildings.erase(statue)
	statue.queue_free()
	m.remove_bollard(o + Vector2i(12, 2))
	_same("a building demolished, a bollard taken up:", site)
	# The terrain tools: a hill, a pond that drowns trees and a path, a flat, raised and blended ground.
	for k in 12:
		m.add_tree(o + Vector2i(31 + k % 4, 27 + k / 4))
	m.add_paths(_line(o + Vector2i(30, 31), o + Vector2i(37, 31)))
	_t.apply_brush(Vector2(o.x + 16, o.y + 29), 4.0, "raise", 3.0)
	for k in 80:
		if not m.is_water(o + Vector2i(33, 29)):
			_t.apply_brush(Vector2(o.x + 33, o.y + 29), 4.5, "lower", 1.2)
	_check(m.is_water(o + Vector2i(33, 29)), "the lower brush digs a pond")
	_t.apply_brush(Vector2(o.x + 20, o.y + 30), 3.0, "flatten", 0.8, 2.5)
	_t.raise_rect(Rect2i(o.x + 2, o.y + 26, 2, 2), 4.0, 2.0)
	_t.blend_rect(Rect2i(o.x + 18, o.y + 3, 3, 2), 0.4, 2.0)
	_t.set_corners([o + Vector2i(22, 31), o + Vector2i(23, 31)] as Array[Vector2i], 2.2)
	_same("the terrain raised, lowered into a pond, flattened and blended:", site)
	# Things taken up again.
	m.remove_bridge(o + Vector2i(25, 2))
	m.remove_road(o + Vector2i(33, 17))
	m.remove_track(o + Vector2i(8, 23))
	var tile := o + Vector2i(20, 2)
	m.add_litter(tile, 0.2)
	var rev := m.litter_version
	m.remove_path(tile)
	_check(m.litter[m.idx_v(tile)] == 0.0 and m.litter_version == rev + 1, "removing a path clears its litter")
	m.remove_road(o + Vector2i(10, 17))   # under a footbridge: the bridge comes down with it
	_same("a bridge, road, track and path taken up:", site)
	# Buses join two path networks: where guests can get to follows.
	var links_were := m.bus_links
	m.set_bus_links(PackedInt32Array([m.idx_v(o + Vector2i(4, 2)), m.idx_v(o + Vector2i(31, 31))]))
	_same("a bus line between two paths:", site)
	m.set_bus_links(links_were)
	# What old parks are put through when they load.
	m.restair()
	m.widen_bridges()
	m.square_bridges()
	m.widen_roads()
	m.widen_fourth()
	m.widen_fourth_bridges()
	m.widen_tracks()
	_same("old parks' bridges, roads and track brought up to date:", site)
	# Code outside ParkMap that writes its arrays: the hooks it calls hand them over.
	var i0 := m.idx_v(o + Vector2i(20, 20))
	m.tree[i0] = ParkMap.TREE
	m._sight_cache.clear()
	_check(m.drift() == "", "a tree written straight into `tree`, then the sight cache cleared, reaches the library")
	m.tree[i0] = 0
	m.trees_changed.emit()
	_check(m.drift() == "", "and so does one followed by `trees_changed`")
	m.bridge[i0] = ParkMap.BRIDGE_FOOT
	m.deck[i0] = 3.25
	m.bridge_rev += 1
	_check(m.drift() == "" and m.ground_y((o.x + 20.5) * Game.CELL, (o.y + 20.5) * Game.CELL) == _ref.ground_y((o.x + 20.5) * Game.CELL, (o.y + 20.5) * Game.CELL)
		and absf(m.ground_y((o.x + 20.5) * Game.CELL, (o.y + 20.5) * Game.CELL) - 3.25) < 0.001,
		"a deck written straight into `bridge` and `deck`, then `bridge_rev` bumped, reaches the library")
	_same("with that deck:", site)
	m.bridge[i0] = 0
	m.deck[i0] = 0.0
	m.bridge_rev += 1
	# A write behind every hook's back is found, and mended by `touch`.
	m.path[i0] = 1
	var found := m.drift()
	m.touch()
	_check(found.begins_with("path at cell") and m.drift() == "", "a path written behind the hooks' backs is found (%s) and `touch` hands it over" % found)
	m.path[i0] = 0
	m.touch()
	var e0 := (o.y + 20) * m.n + o.x + 20
	m.fence_h[e0] = 400.0
	found = m.drift()
	m.fence_h[e0] = 0.0
	var corner := _t._vi(o.x + 20, o.y + 20)
	var h_was := _t.heights[corner]
	_t.heights[corner] = h_was + 1.0
	var found_h := m.drift()
	_t.heights[corner] = h_was
	_check(found.begins_with("the fence on edge") and found_h.begins_with("the height of corner") and m.drift() == "", "and so are a fence and a height (%s, %s)" % [found, found_h])
	# Saved and loaded.
	var spot := o + Vector2i(4, 2)
	m.add_litter(spot, 0.31)
	var litter := m.litter
	var pack := m.to_dict()
	m.sweep(spot, 1.0)
	m.load_dict(pack)
	m.rebuild_all()
	_check(m.litter == litter, "litter survives a save, load and rebuild")
	_same("saved and loaded:", site)
	if not m.in_bounds(gate_was):
		m.set_entrance(ParkMap.NO_CELL)
	Game.buildings.erase(garden)
	Game.buildings.erase(shed)
	m.remove_building(garden)
	m.remove_building(shed)
	garden.queue_free()
	shed.queue_free()


## What a question costs: in GDScript as it was (`MapRef`), as the game asks
## it now (`ParkMap`'s function, which asks the library), and the library
## asked straight (`MapKernel`), for docs/perf/map.md.
func _speed(_rect: Rect2i) -> void:
	var cell := Game.CELL
	var pts := PackedVector2Array()
	var cells: Array[Vector2i] = []
	for i in 20000:
		pts.append(Vector2(_rng.randf_range(0, _map.n), _rng.randf_range(0, _map.n)) * cell)
		cells.append(Vector2i(_rng.randi_range(0, _map.n - 2), _rng.randi_range(0, _map.n - 2)))
	var out: Array[String] = []
	var count := pts.size()
	var t0 := Time.get_ticks_usec()
	for p in pts:
		_ref.ground_y(p.x, p.y)
	var was := _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for p in pts:
		_map.ground_y(p.x, p.y)
	var now := _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for p in pts:
		_k.ground_y(p.x, p.y)
	out.append("ground_y %.0f / %.0f / %.0f" % [was, now, _ns(t0, count)])
	t0 = Time.get_ticks_usec()
	for c in cells:
		_ref.cell_center(c)
	was = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_map.cell_center(c)
	now = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_k.cell_center(c.x, c.y)
	out.append("cell_center %.0f / %.0f / %.0f" % [was, now, _ns(t0, count)])
	var litter := _map.litter
	t0 = Time.get_ticks_usec()
	for c in cells:
		_ref.litter_near(c, litter)
	was = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_map.litter_near(c)
	now = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_k.litter_near(c.x, c.y)
	out.append("litter_near %.0f / %.0f / %.0f" % [was, now, _ns(t0, count)])
	var grounds := Game.staff.grounds
	var cuts := grounds.cut_at
	var blocks := grounds.n
	var clock := Grounds.clock()
	t0 = Time.get_ticks_usec()
	for c in cells:
		_ref.untidy_at(c, blocks, cuts)
	was = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		grounds.untidy_at(c)
	now = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_k.untidy_at(c.x, c.y, clock)
	out.append("untidy_at %.0f / %.0f / %.0f" % [was, now, _ns(t0, count)])
	t0 = Time.get_ticks_usec()
	for c in cells:
		_ref.is_walkable(c)
	was = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_map.is_walkable(c)
	now = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_k.walkable(c.x, c.y)
	out.append("is_walkable %.0f / %.0f / %.0f" % [was, now, _ns(t0, count)])
	t0 = Time.get_ticks_usec()
	for c in cells:
		_ref.can_step(c, c + Vector2i(1, 1))
	was = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_map.can_step(c, c + Vector2i(1, 1))
	now = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_k.can_step(c.x, c.y, c.x + 1, c.y + 1)
	out.append("can_step (diagonal) %.0f / %.0f / %.0f" % [was, now, _ns(t0, count)])
	t0 = Time.get_ticks_usec()
	for c in cells:
		_ref.fenced(c, c + Vector2i(1, 0))
	was = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_map.fenced(c, c + Vector2i(1, 0))
	now = _ns(t0, count)
	t0 = Time.get_ticks_usec()
	for c in cells:
		_k.fenced(c.x, c.y, c.x + 1, c.y)
	out.append("fenced %.0f / %.0f / %.0f" % [was, now, _ns(t0, count)])
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_ref.nearest_walkable(cells[i], 4)
	was = _ns(t0, 4000)
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_map.nearest_walkable(cells[i], 4)
	now = _ns(t0, 4000)
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_k.nearest_walkable(cells[i].x, cells[i].y, 4)
	out.append("nearest_walkable %.0f / %.0f / %.0f" % [was, now, _ns(t0, 4000)])
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_ref.tree_fraction(cells[i], 6)
	was = _ns(t0, 4000)
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_map.tree_fraction(cells[i], 6)
	now = _ns(t0, 4000)
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_k.tree_fraction(cells[i].x, cells[i].y, 6)
	out.append("tree_fraction (6 cells) %.0f / %.0f / %.0f" % [was, now, _ns(t0, 4000)])
	var eyes: Array[Vector3] = []
	var targets: Array[Vector3] = []
	for i in 4000:
		var a := pts[i]
		var b := a + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(10.0, 80.0)
		eyes.append(Vector3(a.x, _t.height_at(a.x, a.y) + 1.6, a.y))
		targets.append(Vector3(b.x, _t.height_at(b.x, b.y) + 2.0, b.y))
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_ref.sight(eyes[i], targets[i])
	was = _ns(t0, 4000)
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_map.sight(eyes[i], targets[i])
	now = _ns(t0, 4000)
	t0 = Time.get_ticks_usec()
	for i in 4000:
		_k.sight(eyes[i], targets[i])
	out.append("sight (10 to 80 m) %.0f / %.0f / %.0f" % [was, now, _ns(t0, 4000)])
	var down := Vector3(0.5, -0.7, 0.5).normalized()
	t0 = Time.get_ticks_usec()
	for i in 200:
		_ref.raycast(Vector3(pts[i].x, 60.0, pts[i].y), down, 400.0)
	was = _ns(t0, 200)
	t0 = Time.get_ticks_usec()
	for i in 200:
		_t.raycast(Vector3(pts[i].x, 60.0, pts[i].y), down, 400.0)
	now = _ns(t0, 200)
	t0 = Time.get_ticks_usec()
	for i in 200:
		_k.raycast(Vector3(pts[i].x, 60.0, pts[i].y), down, 400.0)
	out.append("raycast %.0f / %.0f / %.0f" % [was, now, _ns(t0, 200)])
	print("NATIVE map speed, ns a question, GDScript as it was / the game's call now / the library asked straight: %s" % "; ".join(out))
	# The ground's mesh, a chunk at a time: the GDScript as it was with the
	# mesh made from its arrays, the game's `_build_chunk` now (the library's
	# arrays into the mesh), and the library's call alone with its arrays
	# handed over. Then the tint's noise for a whole map, asked the first time.
	var chunks: Array[Vector2i] = []
	for cz in ceili(float(_t.n) / Terrain.CHUNK):
		for cx in ceili(float(_t.n) / Terrain.CHUNK):
			chunks.append(Vector2i(cx, cz))
	var some := chunks.slice(0, 12)
	var scratch_mesh := ArrayMesh.new()
	t0 = Time.get_ticks_usec()
	for c: Vector2i in some:
		var parts: Array = _ref.ground_chunk(c)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = parts[0]
		arrays[Mesh.ARRAY_NORMAL] = parts[1]
		arrays[Mesh.ARRAY_COLOR] = parts[2]
		arrays[Mesh.ARRAY_TEX_UV] = parts[3]
		arrays[Mesh.ARRAY_TEX_UV2] = parts[4]
		scratch_mesh.clear_surfaces()
		scratch_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mesh_was := (Time.get_ticks_usec() - t0) / 1000.0 / some.size()
	t0 = Time.get_ticks_usec()
	for c: Vector2i in some:
		_t._build_chunk(c)
	var mesh_now := (Time.get_ticks_usec() - t0) / 1000.0 / some.size()
	var tint := _t.tint_grid()
	t0 = Time.get_ticks_usec()
	for c: Vector2i in some:
		var x0 := c.x * Terrain.CHUNK
		var z0 := c.y * Terrain.CHUNK
		_k.ground_chunk(_t.n, _t.cell, x0, z0, mini(Terrain.CHUNK, _t.n - x0), mini(Terrain.CHUNK, _t.n - z0), tint, Game.WATER_LEVEL, 3)
		_k.ground_verts()
		_k.ground_normals()
		_k.ground_colors()
		_k.ground_uv()
		_k.ground_uv2()
	var mesh_kernel := (Time.get_ticks_usec() - t0) / 1000.0 / some.size()
	_t._tint_done.clear()
	t0 = Time.get_ticks_usec()
	_t.tint_grid()
	var tint_ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("NATIVE ground speed, ms a chunk of 32 cells, GDScript as it was / _build_chunk now / the library's call alone: %.2f / %.2f / %.3f; the tint's noise for the whole map (%d chunks) %.1f ms" % [mesh_was, mesh_now, mesh_kernel, chunks.size(), tint_ms])
	# The cells beside a building: worked out, and remembered.
	_map._access.clear()
	var asked := 0
	var all: Array = Game.buildings
	t0 = Time.get_ticks_usec()
	for b: Building in all:
		_ref.access_cells(b, "visitor")
		asked += 1
	was = _ns(t0, maxi(1, asked))
	t0 = Time.get_ticks_usec()
	for b: Building in all:
		_map.access_cells(b, "visitor")
	now = _ns(t0, maxi(1, asked))
	t0 = Time.get_ticks_usec()
	for b: Building in all:
		_map.access_cells(b, "visitor")
	if asked > 0:
		print("NATIVE map speed, access_cells over %d buildings, ns: worked out in GDScript %.0f, the game's call the first time %.0f, and again (remembered) %.0f" % [asked, was, now, _ns(t0, asked)])
	# The rebuild a load ends with: in GDScript as it was (into graphs of its
	# own), the game's now, and its longest step when a loading screen takes
	# it in steps.
	var dino := AStar2D.new()
	var visitor := AStar2D.new()
	var staff := AStar2D.new()
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, _map.n, _map.n)
	grid.cell_size = Vector2.ONE
	grid.update()
	t0 = Time.get_ticks_usec()
	_ref.rebuild(dino, visitor, staff, grid)
	var rebuild_gd := (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	_map.rebuild_all()
	var rebuild := (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	_map.rebuild_begin()
	var first := (Time.get_ticks_usec() - t0) / 1000.0
	var longest := 0.0
	var ending := 0.0
	var steps := 0
	var more := true
	while more:
		t0 = Time.get_ticks_usec()
		more = _map.rebuild_step()
		var took := (Time.get_ticks_usec() - t0) / 1000.0
		steps += 1
		if more:
			longest = maxf(longest, took)
		else:
			ending = took
	print("NATIVE map speed, ms: rebuild_all in GDScript %.1f, the game's now %.1f; in steps: the start (water, cells, graphs emptied) %.1f, the longest of %d steps %.1f, the last (its links, damaged fences, the signals) %.1f" % [rebuild_gd, rebuild, first, steps, longest, ending])
	# The regions: the flood in GDScript, the library's, and the game's
	# ensure_regions (the library's flood and its lists fetched into the script's).
	t0 = Time.get_ticks_usec()
	_ref.flood()
	var flood_gd := (Time.get_ticks_usec() - t0) / 1000.0
	_map._regions_dirty = true
	t0 = Time.get_ticks_usec()
	_k.region_rev()
	var flood := (Time.get_ticks_usec() - t0) / 1000.0
	_map._regions_dirty = true
	t0 = Time.get_ticks_usec()
	_map.ensure_regions()
	var ensure := (Time.get_ticks_usec() - t0) / 1000.0
	var parts: Array[float] = []
	var drift := ""
	for part in 3:
		t0 = Time.get_ticks_usec()
		for k in 10:
			drift += _map.drift(part)
		parts.append((Time.get_ticks_usec() - t0) / 10000.0)
	t0 = Time.get_ticks_usec()
	_map.touch()
	print("NATIVE map speed, ms: regions flooded in GDScript %.2f, by the library %.3f, the game's ensure_regions now %.3f (%d regions); compared (drift): cells %.3f, fences %.3f, heights %.3f%s; all handed over again (touch) %.3f" % [flood_gd, flood, ensure, _map.region_cells.size(), parts[0], parts[1], parts[2], "" if drift == "" else " DIFFERS", (Time.get_ticks_usec() - t0) / 1000.0])
	# One edit: a fence section put up on open ground and taken down again,
	# with all the map does to keep up.
	var spot := _site(12, 6)
	if spot != ParkMap.NO_CELL:
		var edges := _map.fence_line_edges(spot + Vector2i(1, 3), spot + Vector2i(11, 3))
		var put_up := 0
		var taken_down := 0
		for e in edges:
			var one: Array[Vector3i] = [e]
			t0 = Time.get_ticks_usec()
			_map.add_fences(one)
			put_up += Time.get_ticks_usec() - t0
			t0 = Time.get_ticks_usec()
			_map.remove_fence(e)
			taken_down += Time.get_ticks_usec() - t0
		print("NATIVE map speed, one edit, us: a fence section put up %.0f, taken down %.0f (%d of each)" % [float(put_up) / maxi(1, edges.size()), float(taken_down) / maxi(1, edges.size()), edges.size()])


func _ns(since: int, count: int) -> float:
	return (Time.get_ticks_usec() - since) * 1000.0 / count
