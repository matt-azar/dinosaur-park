class_name TerrainTest
extends Node
## --terraintest: the island generator (Terrain.generate) on islands of its
## own, apart from the park being played.
##
##  - The same seed makes the same island, another seed another.
##  - Heights stay within MIN_H and MAX_H, and the map's edge is sea (a
##    headland used to run off it on 128 and 384 cells).
##  - No flat square at the landing (Matt, 2026-12-13): the ground there is
##    the island's own, the shore (`Terrain.shore_landing`) is near it, and no
##    mountain rises near it (Terrain.MOUNTAIN_FROM). `level_landing`, for
##    parks laid out by script, makes the square dry and level.
##  - A big island has mountains (Matt, 2026-12-11: peaks of about 55 m) and
##    a fair share of land.
##  - The rain (Erosion) run by the native library wears every island exactly
##    as the GDScript does (`Erosion.run_gd`, the reference), to the bit.

const NEAR_MOST := 30.0       # meters: the hills near the landing stay under this
const MOUNTAIN_LEAST := 35.0  # meters: a big island's highest peak is over this

var failures: Array[String] = []
static var _made := 0   # islands generated


func _check(ok: bool, what: String) -> void:
	print("TERRAIN %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


## The heights of island `s` of `n` cells. `gd`: with the rain run in
## GDScript (`Erosion.run_gd`), the reference for the library's.
static func _island(n: int, s: int, gd := false) -> PackedFloat32Array:
	_made += 1
	var t := Terrain.new()
	t.erode_gd = gd
	t.generate(n, s)
	var h := t.heights
	t.free()
	return h


## `level_landing` (parks laid out by script): a dry, level square at the
## landing, which is then the shore, and the ground beyond it as it was.
func _level(n: int, s: int) -> void:
	var t := Terrain.new()
	t.generate(n, s)
	var was := t.heights.duplicate()
	t.level_landing()
	var land := Terrain.landing(n)
	var lo := INF
	var hi := -INF
	for z in range(land.y - 4, land.y + 12):
		for x in range(land.x - 8, land.x + 9):
			lo = minf(lo, t.vh(x, z))
			hi = maxf(hi, t.vh(x, z))
	var w := n + 1
	var far := land + Vector2i(20, 30)
	_check(lo > Terrain.LANDING_DRY and hi - lo < 0.01 and t.landing_cell() == land and t.heights[far.y * w + far.x] == was[far.y * w + far.x],
		"%d cells, seed %d: level_landing makes a dry, level square (%.2f to %.2f m) and the landing is on it" % [n, s, lo, hi])
	t.free()


## The rain alone on a field of its own: the library's against the
## GDScript's, with what each took in ms.
func _rain(n: int, s: int) -> void:
	var w := n + 1
	var field := PackedFloat32Array()
	var weight := PackedFloat32Array()
	field.resize(w * w)
	weight.resize(w * w)
	var noise := FastNoiseLite.new()
	noise.seed = s
	noise.frequency = 0.02
	for z in w:
		for x in w:
			field[z * w + x] = noise.get_noise_2d(x, z) * 30.0 + 12.0
			weight[z * w + x] = clampf((x - 8.0) / 40.0, 0.0, 1.0)   # none at the west edge, all of it further in
	var a := field.duplicate()
	var b := field.duplicate()
	var t0 := Time.get_ticks_usec()
	Erosion.run(a, n, weight, n * n / Terrain.ERODE_CELLS, s, 8.0)
	var native_ms := (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	Erosion.run_gd(b, n, weight, n * n / Terrain.ERODE_CELLS, s, 8.0)
	var gd_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var worn := 0
	for i in a.size():
		if a[i] != field[i]:
			worn += 1
	_check(a == b and worn > a.size() / 10, "%d cells, seed %d: the rain alone on a field of noise is the GDScript's to the bit (%d corners worn; %.1f ms in the library, %.0f ms in GDScript)" % [n, s, worn, native_ms, gd_ms])
	# Nothing to wear, and a field of the wrong size: left as it was.
	var flat := PackedFloat32Array()
	flat.resize(w * w)
	var flat_was := flat.duplicate()
	Erosion.run(flat, n, weight, 100, s, 8.0)
	_check(flat == flat_was, "%d cells: rain on a field with nowhere to start changes nothing" % n)


func _process(_delta: float) -> void:
	set_process(false)
	var t0 := Time.get_ticks_msec()
	var a := _island(256, 7)
	_check(a == _island(256, 7), "the same seed makes the same island")
	_check(a != _island(256, 8), "another seed makes another")
	for n: int in [128, 256, 384]:
		for s: int in [7, 1234]:
			var t1 := Time.get_ticks_msec()
			var h := a if n == 256 and s == 7 else _island(n, s)
			var took := Time.get_ticks_msec() - t1
			_survey(n, s, h)
			# The same island with the rain in GDScript, as it was before the library ran it.
			t1 = Time.get_ticks_msec()
			var ref := _island(n, s, true)
			_check(h == ref, "%d cells, seed %d: the island with the library's rain is the island with the GDScript's, to the bit (generate %s, %d ms with the rain in GDScript)" % [n, s, "not timed" if n == 256 and s == 7 else "%d ms" % took, Time.get_ticks_msec() - t1])
	_level(256, 7)
	_level(128, 1234)
	_rain(128, 3)
	_rain(256, 11)
	print("TERRAIN %d islands in %d ms" % [_made, Time.get_ticks_msec() - t0])
	print("TERRAINTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


func _survey(n: int, s: int, h: PackedFloat32Array) -> void:
	var w := n + 1
	var lo := INF
	var hi := -INF
	var land := 0
	for v in h:
		lo = minf(lo, v)
		hi = maxf(hi, v)
		if v > 0.0:
			land += 1
	var edge_dry := 0
	for i in w:
		for v: float in [h[i], h[(w - 1) * w + i], h[i * w], h[i * w + w - 1]]:
			if v > 0.0:
				edge_dry += 1

	# Where the flat square was (now only `level_landing`) and the ground near it.
	var flat_lo := INF
	var flat_hi := -INF
	for z in range(3, 20):
		for x in range(n / 2 - 8, n / 2 + 9):
			flat_lo = minf(flat_lo, h[z * w + x])
			flat_hi = maxf(flat_hi, h[z * w + x])
	var home := Vector2(n * 0.5, 22.0)
	var reach := minf(Terrain.MOUNTAIN_FROM, n * 0.3)
	var near_hi := -INF
	for z in w:
		for x in w:
			if Vector2(x, z).distance_to(home) < reach:
				near_hi = maxf(near_hi, h[z * w + x])
	var share := float(land) / h.size()
	print("TERRAIN %d cells, seed %d: heights hash %d" % [n, s, hash(h)])
	var tag := "%d cells, seed %d" % [n, s]
	_check(lo >= Terrain.MIN_H and hi <= Terrain.MAX_H, "%s: heights %.1f to %.1f m within the limits" % [tag, lo, hi])
	_check(edge_dry == 0, "%s: the map's edge is sea (%d of %d corners dry)" % [tag, edge_dry, 4 * w])
	_check(flat_hi - flat_lo > 1.5, "%s: no flat square at the landing (%.1f to %.1f m)" % [tag, flat_lo, flat_hi])
	var shore := Terrain.shore_landing(h, n)
	var land_at := Terrain.landing(n)
	var shore_h := (h[shore.y * w + shore.x] + h[shore.y * w + shore.x + 1] + h[(shore.y + 1) * w + shore.x] + h[(shore.y + 1) * w + shore.x + 1]) * 0.25
	_check(shore_h > Terrain.LANDING_DRY and shore.x == land_at.x and shore.y >= land_at.y and shore.y < n / 2, "%s: the shore at the landing is dry, %d cells in (%.1f m)" % [tag, shore.y - land_at.y, shore_h])
	_check(near_hi < NEAR_MOST, "%s: nothing near the landing over %.0f m (highest %.1f m within %.0f cells)" % [tag, NEAR_MOST, near_hi, reach])
	_check(share > 0.3 and share < 0.95, "%s: %.0f%% of the island is land" % [tag, share * 100.0])
	if n >= 256:
		_check(hi > MOUNTAIN_LEAST, "%s: mountains (highest %.1f m)" % [tag, hi])
