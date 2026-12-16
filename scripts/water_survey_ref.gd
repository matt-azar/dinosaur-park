extends RefCounted
## Test-only reference for the Zig port. The survey, flood order and island
## check below are from WaterHabitat at d917d50d. The order matters because
## swimmers pick from the dictionary's keys with a seeded random index.

var parent := {}
var region := -2
var version := -1
var candidate := WaterHabitat.new()
static var _surveys := {}
static var _survey_keys := {}
static var _surveys_version := -1


func survey(r: int) -> void:
	var map := Game.map
	if version == map.graph_version and region == r:
		return
	version = map.graph_version
	region = r
	if _surveys_version != version:
		_surveys_version = version
		_surveys.clear()
		_survey_keys.clear()
	var key := Vector2i(r, 1 if Game.reserve else 0)
	if _surveys.has(key):
		parent = _surveys[key]
		return
	parent = {}
	_surveys[key] = parent
	var wild := Game.reserve and r >= 0
	if not map.is_exhibit(r) and not wild:
		return
	# The arrays themselves, by cell index: a reserve's lakes are tens of
	# thousands of cells, and a call a cell and step cost tens of ms.
	var n := map.n
	map.region_of(Vector2i.ZERO)   # regions settled first
	var water := map.water
	var bridge := map.bridge
	var sea := map.sea
	var reg := map.region
	var fh := map.fence_h
	var fv := map.fence_v
	var seen := PackedByteArray()
	seen.resize(n * n)
	for id: int in map.region_shore.get(r, PackedInt32Array()):
		var sx := id % n
		var sz := id / n
		for k in 4:
			var fx := sx + _DX[k]
			var fz := sz + _DZ[k]
			if fx < 0 or fz < 0 or fx >= n or fz >= n:
				continue
			var fi := fz * n + fx
			if seen[fi] == 1 or water[fi] != 1 or bridge[fi] != 0 or _fence(fh, fv, n, sx, sz, fx, fz):
				continue
			if wild and sea[fi] == 1:
				continue
			var roots := {Vector2i(fx, fz): Vector2i(sx, sz)}
			var cells := PackedInt32Array([fi])
			seen[fi] = 1
			var enclosed := true
			var landed := {}
			var i := 0
			while i < cells.size():
				var ci := cells[i]
				i += 1
				var cx := ci % n
				var cz := ci / n
				for step in 4:
					var nx := cx + _DX[step]
					var nz := cz + _DZ[step]
					if _fence(fh, fv, n, cx, cz, nx, nz):
						continue
					if nx < 0 or nz < 0 or nx >= n or nz >= n:
						enclosed = false
						continue
					var ni := nz * n + nx
					if water[ni] == 1 and bridge[ni] == 0:
						# Open water (never walkable).
						if seen[ni] == 0:
							seen[ni] = 1
							roots[Vector2i(nx, nz)] = Vector2i(cx, cz)
							cells.append(ni)
					elif map.is_walkable(Vector2i(nx, nz)):
						# Dry land that is not the exhibit: the far bank, or an
						# island (land cut off by water is a region of its own).
						var other := reg[ni]
						if other != r:
							landed[other] = true
			for other: int in landed:
				if not enclosed:
					break
				enclosed = _is_island(other, roots)
			if enclosed:
				parent.merge(roots)


const _DX: Array[int] = [1, -1, 0, 0]
const _DZ: Array[int] = [0, 0, 1, -1]


## ParkMap.fence_between(a, b) > 0 for neighbors, from the fence arrays.
static func _fence(fh: PackedFloat32Array, fv: PackedFloat32Array, n: int, ax: int, az: int, bx: int, bz: int) -> bool:
	if ax == bx:
		var z := maxi(az, bz)
		return ax >= 0 and ax < n and z >= 0 and z <= n and fh[z * n + ax] > 0.0
	var x := maxi(ax, bx)
	return az >= 0 and az < n and x >= 0 and x <= n and fv[az * (n + 1) + x] > 0.0


## Land in the pool `pool` (its cells as keys) that leads nowhere else: not the
## open land, not where guests walk, and all the water it touches is that pool.
func _is_island(r: int, pool: Dictionary) -> bool:
	var map := Game.map
	if r < 0 or r == map.region_largest or map.is_region_public(r):
		return false
	for id in map.region_shore.get(r, PackedInt32Array()):
		var shore := map.cell_of(id)
		for dir in ParkMap.DIRS4:
			var next := shore + dir
			if map.is_water(next) and map.fence_between(shore, next) <= 0.0 and not pool.has(next):
				return false
	return true


## Count the conversion back into the parent dictionary in the new time.
## Leave region rebuilding and the result checks out of both times.
func compare(r: int, samples := 1) -> bool:
	var old_us: Array[int] = []
	var new_us: Array[int] = []
	for i in samples:
		# Bypass both the per-swimmer and shared caches.
		version = -1
		_surveys_version = -1
		candidate.version = -1
		WaterHabitat._surveys_version = -1
		var start := Time.get_ticks_usec()
		survey(r)
		var middle := Time.get_ticks_usec()
		candidate.survey(r)
		var end := Time.get_ticks_usec()
		old_us.append(middle - start)
		new_us.append(end - middle)
		if not matches_survey():
			return false
	old_us.sort()
	new_us.sort()
	print("WATER SURVEY region=%d cells=%d median of %d script=%d us native=%d us" % [
		r, parent.size(), samples, old_us[samples / 2], new_us[samples / 2]])
	var other := WaterHabitat.new()
	other.survey(r)
	return is_same(candidate.parent, other.parent) and is_same(candidate.pool_cells(), other.pool_cells())


func matches_survey() -> bool:
	return candidate.parent == parent and candidate.parent.keys() == parent.keys() and candidate.pool_cells() == parent.keys()
