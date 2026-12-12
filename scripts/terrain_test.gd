class_name TerrainTest
extends Node
## --terraintest: the island generator (Terrain.generate) on islands of its
## own, apart from the park being played.
##
##  - The same seed makes the same island, another seed another.
##  - Heights stay within MIN_H and MAX_H, and the map's edge is sea (a
##    headland used to run off it on 128 and 384 cells).
##  - The landing place is dry and gentle, and no mountain rises near it
##    (Terrain.MOUNTAIN_FROM).
##  - A big island has mountains (Matt, 2026-12-11: peaks of about 55 m) and
##    a fair share of land.

const NEAR_MOST := 30.0       # meters: the hills near the landing stay under this
const MOUNTAIN_LEAST := 35.0  # meters: a big island's highest peak is over this

var failures: Array[String] = []


func _check(ok: bool, what: String) -> void:
	print("TERRAIN %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


static func _island(n: int, s: int) -> PackedFloat32Array:
	var t := Terrain.new()
	t.generate(n, s)
	var h := t.heights
	t.free()
	return h


func _process(_delta: float) -> void:
	set_process(false)
	var t0 := Time.get_ticks_msec()
	var a := _island(256, 7)
	_check(a == _island(256, 7), "the same seed makes the same island")
	_check(a != _island(256, 8), "another seed makes another")
	for n: int in [128, 256, 384]:
		for s: int in [7, 1234]:
			_survey(n, s, a if n == 256 and s == 7 else _island(n, s))
	print("TERRAIN %d islands in %d ms" % [8, Time.get_ticks_msec() - t0])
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

	# The landing (Terrain.generate's blend_rect) and the ground near it.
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
	_check(flat_lo > 0.3 and flat_hi - flat_lo < 1.5, "%s: the landing is dry and gentle (%.1f to %.1f m)" % [tag, flat_lo, flat_hi])
	_check(near_hi < NEAR_MOST, "%s: nothing near the landing over %.0f m (highest %.1f m within %.0f cells)" % [tag, NEAR_MOST, near_hi, reach])
	_check(share > 0.3 and share < 0.95, "%s: %.0f%% of the island is land" % [tag, share * 100.0])
	if n >= 256:
		_check(hi > MOUNTAIN_LEAST, "%s: mountains (highest %.1f m)" % [tag, hi])
