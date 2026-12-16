class_name Grounds
extends RefCounted
## Grass and garden upkeep, kept by landscapers (Staff, `Gardener`).
##
## Grass grows everywhere, in blocks of BLOCK x BLOCK cells: each block only
## remembers when it was last cut (`cut_at`, on the growing clock `clock()`:
## game days that pass faster in the wet season and slower in the dry,
## `Season.grown`, 2026-12-13), so growth costs nothing per frame. Long grass on a block guests walk through looks untidy
## and costs them stars (`untidy_at`, Visitor "Scenery"). Gardens (buildings of
## kind "decor") need tending too: `care` falls from 1 to 0 over CARE_DAYS
## after a gardener last saw to them. Clutter draws the grass cards taller and
## denser the longer a block has grown (`stage`).

const BLOCK := 4
## Days for cut grass to grow back to full length.
const GROW_DAYS := 2.0
## Grass shorter than this looks fine; it is fully untidy at UNTIDY_FULL.
const UNTIDY_FROM := 0.55
const UNTIDY_FULL := 0.9
## Grass on a new park (and an old save) starts this long.
const START_LENGTH := 0.3
## Days for a tended garden to become fully neglected.
const CARE_DAYS := 1.25
## Visual stages clutter draws (signature buckets).
const STAGES := 4

var n := 0          # blocks per side
var _k: Object
var cut_at: PackedFloat32Array:
	get: return _k.cuts()
## Garden origin (Vector2i) -> day it was last tended.
var tended_at := {}


func setup(cells: int, kernel: Object = null) -> void:
	# Standalone grounds (season tests) must leave the park's cuts alone.
	_k = kernel if kernel != null else Native.make("MapKernel", Terrain.KERNEL)
	n = ceili(float(cells) / BLOCK)
	var cuts := PackedFloat32Array()
	cuts.resize(n * n)
	cuts.fill(clock() - START_LENGTH * GROW_DAYS)
	set_cuts(cuts)
	tended_at = {}


func set_cuts(values: PackedFloat32Array) -> void:
	var accepted: int = _k.set_cuts(values, n, BLOCK, GROW_DAYS, UNTIDY_FROM, UNTIDY_FULL)
	assert(accepted == 1)


static func now() -> float:
	return float(Game.day) + Game.day_time


static var _clock_at := -1.0
static var _clock_shift := 0.0
static var _clock := 0.0

## Days of growth the grass has known by now, at the season's rate
## (`Season.grown(now())`, worked out once per moment of game time).
static func clock() -> float:
	var t := now()
	if t != _clock_at or Season.shift != _clock_shift:
		_clock_at = t
		_clock_shift = Season.shift
		_clock = Season.grown(t)
	return _clock


func block_of(c: Vector2i) -> int:
	return clampi(c.y / BLOCK, 0, n - 1) * n + clampi(c.x / BLOCK, 0, n - 1)


func block_cell(b: int) -> Vector2i:
	return Vector2i((b % n) * BLOCK, (b / n) * BLOCK)


## Grass length on a block, 0 (just cut) .. 1 (fully grown).
func length(b: int) -> float:
	return _k.grass_length(b, clock())


func length_at(c: Vector2i) -> float:
	return length(block_of(c))


## How untidy the grass beside cell `c` looks, 0..1.
func untidy_at(c: Vector2i) -> float:
	return _k.untidy_at(c.x, c.y, clock())


## 0..STAGES-1 for clutter (changes about once a day on a block).
func stage(b: int) -> int:
	return mini(STAGES - 1, int(length(b) * STAGES))


func cut(b: int) -> void:
	_k.cut(b, clock())


## How well kept a garden is, 1 (just tended) .. 0 (neglected).
func care(g: Building) -> float:
	if not tended_at.has(g.origin):
		tended_at[g.origin] = now()
	return clampf(1.0 - (now() - float(tended_at[g.origin])) / CARE_DAYS, 0.0, 1.0)


## A garden has been moved from `from`: it is as well kept as it was.
func moved(g: Building, from: Vector2i) -> void:
	if tended_at.has(from):
		tended_at[g.origin] = tended_at[from]
		tended_at.erase(from)


func tend(g: Building) -> void:
	tended_at[g.origin] = now()


## Share of the blocks with a guest path on them, within `radius` cells of
## `center` (the whole map if radius < 0), whose grass is untidy.
func untidy_share(map: ParkMap, center := Vector2i.ZERO, radius := -1) -> float:
	var seen := 0
	var bad := 0
	var lo := Vector2i.ZERO
	var hi := Vector2i(n - 1, n - 1)
	if radius >= 0:
		lo = (center - Vector2i(radius, radius)).clamp(Vector2i.ZERO, Vector2i(map.n - 1, map.n - 1)) / BLOCK
		hi = (center + Vector2i(radius, radius)).clamp(Vector2i.ZERO, Vector2i(map.n - 1, map.n - 1)) / BLOCK
	if radius < 0:
		# The whole park (Dave's review): the blocks with a path are kept
		# until the paths change, a scan of every block was about 6 ms.
		for b in path_blocks(map):
			seen += 1
			if length(b) > UNTIDY_FROM:
				bad += 1
		return float(bad) / maxf(1.0, seen)
	for bz in range(lo.y, hi.y + 1):
		for bx in range(lo.x, hi.x + 1):
			var b := bz * n + bx
			if has_path(map, b):
				seen += 1
				if length(b) > UNTIDY_FROM:
					bad += 1
	return float(bad) / maxf(1.0, seen)


## Every block with a guest path in it, in block order. Kept until the
## visitor graph changes (`ParkMap.graph_version`, bumped with every path edit).
func path_blocks(map: ParkMap) -> PackedInt32Array:
	if _path_version != map.graph_version or _path_map != map.get_instance_id():
		_path_version = map.graph_version
		_path_map = map.get_instance_id()
		_path_blocks.clear()
		for b in n * n:
			if has_path(map, b):
				_path_blocks.append(b)
	return _path_blocks


var _path_blocks := PackedInt32Array()
var _path_version := -1
var _path_map := 0


## True if any cell of block `b` is a guest path.
func has_path(map: ParkMap, b: int) -> bool:
	var o := block_cell(b)
	for z in range(o.y, mini(o.y + BLOCK, map.n)):
		var row := z * map.n
		for x in range(o.x, mini(o.x + BLOCK, map.n)):
			if map.path[row + x] == 1:
				return true
	return false


## A path cell in block `b` (to stand on while mowing it), or NO_CELL.
func path_cell(map: ParkMap, b: int) -> Vector2i:
	var o := block_cell(b)
	var mid := o + Vector2i(BLOCK / 2, BLOCK / 2)
	var best := ParkMap.NO_CELL
	var best_d := 1 << 30
	for z in range(o.y, mini(o.y + BLOCK, map.n)):
		for x in range(o.x, mini(o.x + BLOCK, map.n)):
			if map.path[z * map.n + x] == 1 and map.visitor_graph.has_point(z * map.n + x):
				var d := Vector2i(x, z).distance_squared_to(mid)
				if d < best_d:
					best_d = d
					best = Vector2i(x, z)
	return best


func to_dict() -> Dictionary:
	var gardens: Array = []
	for o: Vector2i in tended_at:
		gardens.append([o.x, o.y, float(tended_at[o])])
	return {"n": n, "cut": Marshalls.raw_to_base64(cut_at.to_byte_array()), "grown": true, "gardens": gardens}


func from_dict(d: Dictionary) -> void:
	var cuts := PackedFloat32Array()
	if int(d.get("n", -1)) == n and d.has("cut"):
		var a := Marshalls.base64_to_raw(String(d["cut"])).to_float32_array()
		if a.size() == n * n:
			cuts = a
	var old: bool = not cuts.is_empty() and not bool(d.get("grown", false))
	tended_at = {}
	for g: Array in d.get("gardens", []):
		tended_at[Vector2i(int(g[0]), int(g[1]))] = float(g[2])
	# A save from when the day was shorter: the grass is as many game-seconds
	# long as it was, which is fewer of today's days.
	if not is_equal_approx(Game.loaded_day_length, Game.DAY_LENGTH):
		if old:
			for i in cuts.size():
				cuts[i] = Game.day_rescale(cuts[i])
		for o: Vector2i in tended_at:
			tended_at[o] = Game.day_rescale(float(tended_at[o]))
	# A save from before the seasons (2026-12-13) kept the day each block was
	# cut: the grass loads as long as it was, and grows by the season from now.
	if old:
		var clock_now := clock()
		var day_now := now()
		for i in cuts.size():
			cuts[i] = clock_now - (day_now - cuts[i])
	if not cuts.is_empty():
		set_cuts(cuts)
