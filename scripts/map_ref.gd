class_name MapRef
extends RefCounted
## The map's questions in GDScript, as `ParkMap` and `Terrain` answered them
## before the native library did (docs/perf/map.md). The game does not call
## this: it is the reference `--nativetest` holds the library to, to the bit.
## Whoever changes a rule of the map changes it in `native/src/map.zig` and
## here, and the test says whether the two agree.
##
## It reads the script's own arrays (`ParkMap.water`, `bld`, `fence_h` ...),
## never the library, and the ground through `Terrain.height_at_gd`.

var map: ParkMap
var t: Terrain

# The regions as `flood` leaves them: what ParkMap's own must be.
var region := PackedInt32Array()
var region_cells := {}
var region_public := {}
var region_shore := {}
var fresh_shore := {}
var region_weak := {}
var region_largest := -1
var sea := PackedByteArray()


func _init(m: ParkMap) -> void:
	map = m
	t = m.terrain


# --- Upkeep (the test supplies its own grids) ----------------------------------------

func litter_near(c: Vector2i, litter: PackedFloat32Array) -> float:
	if not map.in_bounds(c):
		return 0.0
	var total := litter[map.idx_v(c)]
	for d in ParkMap.DIRS4:
		var o := c + d
		if map.in_bounds(o):
			total += litter[map.idx_v(o)] * 0.5
	return total / 3.0


func sweep(c: Vector2i, amount: float, litter: PackedFloat32Array) -> float:
	var got := 0.0
	for d: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
		if map.in_bounds(c + d):
			var i := map.idx_v(c + d)
			var take := minf(litter[i], amount if d == Vector2i.ZERO else amount * 0.5)
			litter[i] -= take
			got += take
	return got


func litter_stats(litter: PackedFloat32Array) -> Vector2:
	var total := 0.0
	var tiles := 0
	var dirty := 0
	for i in map.path.size():
		if map.path[i] == 1:
			tiles += 1
			total += litter[i]
			if litter[i] > 0.6:
				dirty += 1
	return Vector2(total / tiles, float(dirty) / tiles) if tiles > 0 else Vector2.ZERO


func untidy_at(c: Vector2i, n: int, cuts: PackedFloat32Array) -> float:
	var b := clampi(c.y / Grounds.BLOCK, 0, n - 1) * n + clampi(c.x / Grounds.BLOCK, 0, n - 1)
	var length := clampf((Grounds.clock() - cuts[b]) / Grounds.GROW_DAYS, 0.0, 1.0)
	return clampf((length - Grounds.UNTIDY_FROM) / (Grounds.UNTIDY_FULL - Grounds.UNTIDY_FROM), 0.0, 1.0)


# --- The ground ---------------------------------------------------------------------

func ground_y(x: float, z: float) -> float:
	var n := map.n
	var cx := floori(x / Game.CELL)
	var cz := floori(z / Game.CELL)
	if cx < 0 or cz < 0 or cx >= n or cz >= n:
		return t.height_at_gd(x, z)
	var i := cz * n + cx
	var b := map.bridge[i]
	if b == 0:
		return t.height_at_gd(x, z)
	# Offset from the middle of the cell along the bridge, -0.5..0.5 cells.
	var along_z := b & ParkMap.BRIDGE_ALONG_Z != 0
	var f := (z / Game.CELL - cz - 0.5) if along_z else (x / Game.CELL - cx - 0.5)
	var step := Vector2i(0, 1 if f >= 0.0 else -1) if along_z else Vector2i(1 if f >= 0.0 else -1, 0)
	var o := Vector2i(cx, cz) + step
	if map.in_bounds(o) and map.bridge[o.y * n + o.x] != 0:
		if b & ParkMap.BRIDGE_OVER != 0 and (map.road[i] == 1) != (map.road[o.y * n + o.x] == 1):
			# Stairs meet the span at the span's height: the flight runs
			# straight to the edge, and the span's end is a level landing.
			return map.deck[i] if map.road[i] == 1 else lerpf(map.deck[i], map.deck[o.y * n + o.x], absf(f) * 2.0)
		# Halfway to the next cell's deck at the shared edge.
		return lerpf(map.deck[i], map.deck[o.y * n + o.x], absf(f))
	# The last cell meets the bank at the ground's height on the shared edge.
	return lerpf(map.deck[i], _bank_y(x, z, Vector2i(cx, cz), step), absf(f) * 2.0)


## Ground height (at least the water) where the deck of bridge cell `c`
## comes down on the bank beyond it in direction `step`, in line with (x, z).
func _bank_y(x: float, z: float, c: Vector2i, step: Vector2i) -> float:
	if step.x != 0:
		x = (c.x + 0.5 + 0.5 * step.x) * Game.CELL
	else:
		z = (c.y + 0.5 + 0.5 * step.y) * Game.CELL
	return maxf(t.height_at_gd(x, z), Game.WATER_LEVEL)


func road_y(x: float, z: float) -> float:
	var n := map.n
	var cx := floori(x / Game.CELL)
	var cz := floori(z / Game.CELL)
	if cx >= 0 and cz >= 0 and cx < n and cz < n and map.bridge[cz * n + cx] & ParkMap.BRIDGE_OVER != 0:
		return t.height_at_gd(x, z)
	return ground_y(x, z)


func cell_center(c: Vector2i) -> Vector3:
	var x := (c.x + 0.5) * Game.CELL
	var z := (c.y + 0.5) * Game.CELL
	return Vector3(x, ground_y(x, z), z)


## Terrain.raycast: marches a ray against the height field. The hit or null.
func raycast(from: Vector3, dir: Vector3, max_dist := 1500.0) -> Variant:
	var at := 0.0
	if dir.y < 0.0 and from.y > Terrain.MAX_H:
		at = (from.y - Terrain.MAX_H) / -dir.y
	var prev := at
	var step := 0.75
	while at < max_dist:
		var p := from + dir * at
		if p.y < t.height_at_gd(p.x, p.z):
			var lo := prev
			var hi := at
			for i in 12:
				var mid := (lo + hi) * 0.5
				var q := from + dir * mid
				if q.y < t.height_at_gd(q.x, q.z):
					hi = mid
				else:
					lo = mid
			return from + dir * hi
		if dir.y >= 0.0 and p.y > Terrain.MAX_H:
			return null
		prev = at
		at += step
	return null


# --- Cells ------------------------------------------------------------------------

## What the library's `flags_at` must say of a cell: its bits.
func flags(c: Vector2i) -> int:
	if not map.in_bounds(c):
		return 0
	var i := map.idx_v(c)
	return (1 if map.water[i] != 0 else 0) | (2 if map.path[i] != 0 else 0) | (4 if map.road[i] != 0 else 0) | (8 if map.track[i] != 0 else 0) \
		| (16 if map.bld[i] != null else 0) | (32 if map.bollard[i] != 0 else 0) | (64 if map.track_mid[i] != 0 else 0) | (128 if is_walkable(c) else 0)


## Dinosaurs can stand here.
func is_walkable(c: Vector2i) -> bool:
	if not map.in_bounds(c):
		return false
	var i := map.idx_v(c)
	var b := map.bridge[i]
	# The deck of a tour track bridge is open ground to them, like the track.
	if b != 0 and b & 3 != ParkMap.BRIDGE_TRACK and not (b & ParkMap.BRIDGE_OVER != 0 and map.road[i] == 1):
		return false   # stairs, or a deck (also where it runs over a ragged shore)
	return (map.water[i] == 0 or b & 3 == ParkMap.BRIDGE_TRACK) and map.bld[i] == null


## Visitors can stand here.
func is_visitor_cell(c: Vector2i) -> bool:
	if not map.in_bounds(c):
		return false
	var i := map.idx_v(c)
	return map.path[i] == 1 and map.bollard[i] == 0 and map.bld[i] == null and (map.water[i] == 0 or map.bridge[i] & 3 == ParkMap.BRIDGE_FOOT)


## A path cell staff on foot may use: any guest's, and those with bollards.
func is_staff_cell(c: Vector2i) -> bool:
	if not map.in_bounds(c):
		return false
	var i := map.idx_v(c)
	return map.path[i] == 1 and map.bld[i] == null and (map.water[i] == 0 or map.bridge[i] & 3 == ParkMap.BRIDGE_FOOT)


## Jeeps, trucks and buses can be here: open land, or a road bridge.
func is_drivable(c: Vector2i) -> bool:
	return is_walkable(c) or (map.in_bounds(c) and map.bridge[map.idx_v(c)] & 3 >= ParkMap.BRIDGE_ROAD)


## Nearest cell to `c` that dinosaurs (and jeeps) can stand on, or NO_CELL.
func nearest_walkable(c: Vector2i, radius := 4) -> Vector2i:
	if is_walkable(c):
		return c
	for r in range(1, radius + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var o := c + Vector2i(dx, dz)
				if is_walkable(o):
					return o
	return ParkMap.NO_CELL


# --- Fences and steps -----------------------------------------------------------------

## Fence health between two orthogonally adjacent cells (0 = no fence).
func fence_between(a: Vector2i, b: Vector2i) -> float:
	var n := map.n
	if a.x == b.x:
		var z := maxi(a.y, b.y)
		if a.x < 0 or a.x >= n or z < 0 or z > n:
			return 0.0
		return map.fence_h[z * n + a.x]
	var x := maxi(a.x, b.x)
	if a.y < 0 or a.y >= n or x < 0 or x > n:
		return 0.0
	return map.fence_v[a.y * (n + 1) + x]


func can_step_ortho(a: Vector2i, b: Vector2i) -> bool:
	return is_walkable(a) and is_walkable(b) and fence_between(a, b) <= 0.0


## Whether a dinosaur may step from `a` to the neighboring cell `b`.
func can_step(a: Vector2i, b: Vector2i) -> bool:
	if absi(a.x - b.x) > 1 or absi(a.y - b.y) > 1:
		return false
	if a.x == b.x or a.y == b.y:
		return can_step_ortho(a, b)
	var c1 := Vector2i(b.x, a.y)
	var c2 := Vector2i(a.x, b.y)
	return can_step_ortho(a, c1) and can_step_ortho(c1, b) and can_step_ortho(a, c2) and can_step_ortho(c2, b)


## Whether a fence stands between two cells, whatever the ground is.
func fenced(a: Vector2i, b: Vector2i) -> bool:
	var d := (b - a).abs()
	if d.x > 1 or d.y > 1:
		return true
	if d.x + d.y == 1:
		return fence_between(a, b) > 0.0
	var c1 := Vector2i(b.x, a.y)
	var c2 := Vector2i(a.x, b.y)
	return fence_between(a, c1) > 0.0 or fence_between(c1, b) > 0.0 or fence_between(a, c2) > 0.0 or fence_between(c2, b) > 0.0


## Whether a vehicle may step from `a` to the neighboring cell `b` (route.zig
## `vehicleSteps`): onto a drivable cell, diagonally only past two drivable
## ones, across a fence only straight through a gate (2026-12-13). `bus`
## (`busSteps`): never across a fence, gates included.
func can_drive(a: Vector2i, b: Vector2i, bus := false) -> bool:
	if maxi(absi(a.x - b.x), absi(a.y - b.y)) != 1 or not map.in_bounds(a) or not is_drivable(b):
		return false
	if a.x != b.x and a.y != b.y and not (is_drivable(Vector2i(b.x, a.y)) and is_drivable(Vector2i(a.x, b.y))):
		return false
	if not fenced(a, b):
		return true
	return not bus and (a.x == b.x or a.y == b.y) and gate_between(a, b)


## ParkMap.vehicle_fenced: a vehicle on the move may not go from `a` to `b`.
func vehicle_fenced(a: Vector2i, b: Vector2i, gates := true) -> bool:
	var d := (b - a).abs()
	if d.x > 1 or d.y > 1:
		return true
	var open := func(p: Vector2i, q: Vector2i) -> bool: return fence_between(p, q) <= 0.0 or (gates and gate_between(p, q))
	if d.x + d.y == 1:
		return not open.call(a, b)
	var c1 := Vector2i(b.x, a.y)
	var c2 := Vector2i(a.x, b.y)
	return not (open.call(a, c1) and open.call(c1, b) and open.call(a, c2) and open.call(c2, b))


## ParkMap.gate_between from the arrays: a fence stands between two
## neighbors and is a gate (built by hand, or road or tour track on both sides).
func gate_between(a: Vector2i, b: Vector2i) -> bool:
	if fence_between(a, b) <= 0.0 or not map.in_bounds(a) or not map.in_bounds(b):
		return false
	if map.hand_gates.has(map.edge_between(a, b)):
		return true
	var ia := a.y * map.n + a.x
	var ib := b.y * map.n + b.x
	return (map.road[ia] == 1 and map.road[ib] == 1) or (map.track[ia] == 1 and map.track[ib] == 1)


## ParkMap.may_step.
func may_step(a: Vector2i, b: Vector2i) -> bool:
	if a == b:
		return true
	if not map.in_bounds(b):
		return false
	if is_walkable(a):
		return can_step(a, b)
	return not fenced(a, b)


## A step between cells `i` and `j` (along z or along x) as far as decks go:
## a bridge is entered and left only at its ends, never over the side.
func deck_open(i: int, j: int, step_z: bool) -> bool:
	var bi := map.bridge[i]
	var bj := map.bridge[j]
	if bi == 0 and bj == 0:
		return true
	if bi != 0 and (bi & ParkMap.BRIDGE_ALONG_Z != 0) != step_z:
		return false
	return bj == 0 or (bj & ParkMap.BRIDGE_ALONG_Z != 0) == step_z


## Free cells next to a building's footprint, not separated from it by a fence.
func access_cells(b: Building, kind: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in b.cells():
		for d in ParkMap.DIRS4:
			var o := c + d
			if not map.in_bounds(o) or map.bld[map.idx_v(o)] == b or out.has(o):
				continue
			if fence_between(c, o) > 0.0:
				continue
			match kind:
				"visitor":
					if is_visitor_cell(o):
						out.append(o)
				"staff":
					if is_staff_cell(o):
						out.append(o)
				"track":
					if map.track[map.idx_v(o)] == 1:
						out.append(o)
				"road":
					if map.road[map.idx_v(o)] == 1 and is_walkable(o):
						out.append(o)
				_:
					if is_walkable(o):
						out.append(o)
	return out


# --- Trees and sight --------------------------------------------------------------------

## Whether a giant tree stands within `r` cells of `c` (the cell itself too).
func giant_near(c: Vector2i, r: int) -> bool:
	var n := map.n
	for z in range(maxi(0, c.y - r), mini(n, c.y + r + 1)):
		for x in range(maxi(0, c.x - r), mini(n, c.x + r + 1)):
			if map.tree[z * n + x] == ParkMap.TREE_GIANT:
				return true
	return false


## Fraction of the land cells within `r` of `c` that hold a tree.
func tree_fraction(c: Vector2i, r: int) -> float:
	var n := map.n
	var trees := 0
	var land := 0
	for z in range(maxi(0, c.y - r), mini(n, c.y + r + 1)):
		for x in range(maxi(0, c.x - r), mini(n, c.x + r + 1)):
			var i := z * n + x
			if map.water[i] == 0:
				land += 1
				trees += 1 if map.tree[i] != 0 else 0
	return float(trees) / maxf(1.0, land)


## How well `target` can be seen from `eye` (world points), 0..1: the line
## walked cell by cell, nothing remembered.
func sight(eye: Vector3, target: Vector3) -> float:
	var n := map.n
	var cell := Game.CELL
	var ax := clampi(int(eye.x / cell), 0, n - 1)
	var az := clampi(int(eye.z / cell), 0, n - 1)
	var bx := clampi(int(target.x / cell), 0, n - 1)
	var bz := clampi(int(target.z / cell), 0, n - 1)
	var steps := maxi(absi(bx - ax), absi(bz - az))
	if steps < 2:
		return 1.0
	var s := 1.0
	var inv := 1.0 / steps
	for i in range(1, steps):
		var f := i * inv
		var cx := ax + roundi((bx - ax) * f)
		var cz := az + roundi((bz - az) * f)
		var line_y := lerpf(eye.y, target.y, f)
		var ground := t.vh(cx, cz)
		if ground > line_y + 0.4:
			return 0.0
		var tr := map.tree[cz * n + cx]
		# A giant's trunk is bare: only its crown, high up, is in the way.
		if tr != 0 and (line_y < ground + ParkMap.SIGHT_TREE_TOP if tr == ParkMap.TREE else (line_y > ground + ParkMap.GIANT_CROWN - 1.0 and line_y < ground + ParkMap.GIANT_TOP)):
			s *= ParkMap.SIGHT_TREE
			if s < ParkMap.SIGHT_MIN:
				return 0.0
	return s


# --- Regions --------------------------------------------------------------------------

## Floods the connected areas dinosaurs can roam into the members above. A
## region is "public" if it contains a path cell visitors can reach from the
## entrance (`ParkMap._visitor_reachable`, which walks the guests' path graph).
func flood() -> void:
	var n := map.n
	var nn := n * n
	var n1 := n + 1
	var water := map.water
	var bridge := map.bridge
	var fence_h := map.fence_h
	var fence_v := map.fence_v
	var fence_kind_h := map.fence_kind_h
	var fence_kind_v := map.fence_kind_v
	var reach := PackedByteArray()
	reach.resize(nn)
	for i: int in map._visitor_reachable():
		reach[i] = 1
	var walk := PackedByteArray()
	walk.resize(nn)
	for i in nn:
		# The same rule as `is_walkable`: a deck or a stair is no ground to stand
		# on, dry or not, so it is in no region and cannot join two of them.
		var b := bridge[i]
		if b != 0 and b & 3 != ParkMap.BRIDGE_TRACK and not (b & ParkMap.BRIDGE_OVER != 0 and map.road[i] == 1):
			walk[i] = 0
		else:
			walk[i] = 1 if (water[i] == 0 or b & 3 == ParkMap.BRIDGE_TRACK) and map.bld[i] == null else 0
	region.resize(nn)
	region.fill(-1)
	region_cells.clear()
	region_public.clear()
	region_shore.clear()
	region_weak.clear()
	region_largest = -1
	var largest_size := 0
	var next_id := 0
	var queue := PackedInt32Array()
	queue.resize(nn)
	# Basic fence met on the way: [cell, the cell beyond, region]. Only fence on
	# the exhibit's edge makes it weak, never a divider with its ground on both sides.
	var weak_at := PackedInt32Array()
	for start in nn:
		if region[start] != -1 or walk[start] == 0:
			continue
		var rid := next_id
		next_id += 1
		var shore := PackedInt32Array()
		var public := false
		queue[0] = start
		region[start] = rid
		var head := 0
		var tail := 1
		while head < tail:
			var i := queue[head]
			head += 1
			var x := i % n
			var z := i / n
			if reach[i] == 1 and bridge[i] & ParkMap.BRIDGE_OVER == 0:
				public = true   # (guests on a footbridge are up on its deck, not on the road under it)
			var near_water := false
			# East, west, south, north: step if open, note unfenced water, and
			# note a basic fence in the way.
			if x < n - 1:
				if fence_v[z * n1 + x + 1] <= 0.0:
					if walk[i + 1] == 1:
						if region[i + 1] == -1:
							region[i + 1] = rid
							queue[tail] = i + 1
							tail += 1
					elif water[i + 1] == 1:
						near_water = true
				elif fence_kind_v[z * n1 + x + 1] == ParkMap.FENCE_BASIC:
					weak_at.append(i)
					weak_at.append(i + 1)
					weak_at.append(rid)
			if x > 0:
				if fence_v[z * n1 + x] <= 0.0:
					if walk[i - 1] == 1:
						if region[i - 1] == -1:
							region[i - 1] = rid
							queue[tail] = i - 1
							tail += 1
					elif water[i - 1] == 1:
						near_water = true
				elif fence_kind_v[z * n1 + x] == ParkMap.FENCE_BASIC:
					weak_at.append(i)
					weak_at.append(i - 1)
					weak_at.append(rid)
			if z < n - 1:
				if fence_h[(z + 1) * n + x] <= 0.0:
					if walk[i + n] == 1:
						if region[i + n] == -1:
							region[i + n] = rid
							queue[tail] = i + n
							tail += 1
					elif water[i + n] == 1:
						near_water = true
				elif fence_kind_h[(z + 1) * n + x] == ParkMap.FENCE_BASIC:
					weak_at.append(i)
					weak_at.append(i + n)
					weak_at.append(rid)
			if z > 0:
				if fence_h[z * n + x] <= 0.0:
					if walk[i - n] == 1:
						if region[i - n] == -1:
							region[i - n] = rid
							queue[tail] = i - n
							tail += 1
					elif water[i - n] == 1:
						near_water = true
				elif fence_kind_h[z * n + x] == ParkMap.FENCE_BASIC:
					weak_at.append(i)
					weak_at.append(i - n)
					weak_at.append(rid)
			if near_water and water[i] == 0:
				shore.append(i)   # not from up on a bridge deck
		region_cells[rid] = queue.slice(0, tail)
		if tail > largest_size:
			largest_size = tail
			region_largest = rid
		region_public[rid] = public
		region_shore[rid] = shore
	for k in range(0, weak_at.size(), 3):
		if region[weak_at[k]] != region[weak_at[k + 1]]:
			region_weak[weak_at[k + 2]] = true
	_mark_sea(nn)


## The sea is the water joined to the map's edge. `fresh_shore` keeps the banks
## of each region that lie beside water that is not sea (lakes, dug ponds).
func _mark_sea(nn: int) -> void:
	var n := map.n
	var water := map.water
	sea.resize(nn)
	sea.fill(0)
	var queue := PackedInt32Array()
	queue.resize(nn)
	var tail := 0
	for k in n:
		for i: int in [k, (n - 1) * n + k, k * n, k * n + n - 1]:
			if water[i] == 1 and sea[i] == 0:
				sea[i] = 1
				queue[tail] = i
				tail += 1
	var head := 0
	while head < tail:
		var i := queue[head]
		head += 1
		var x := i % n
		if x > 0 and water[i - 1] == 1 and sea[i - 1] == 0:
			sea[i - 1] = 1
			queue[tail] = i - 1
			tail += 1
		if x < n - 1 and water[i + 1] == 1 and sea[i + 1] == 0:
			sea[i + 1] = 1
			queue[tail] = i + 1
			tail += 1
		if i >= n and water[i - n] == 1 and sea[i - n] == 0:
			sea[i - n] = 1
			queue[tail] = i - n
			tail += 1
		if i < nn - n and water[i + n] == 1 and sea[i + n] == 0:
			sea[i + n] = 1
			queue[tail] = i + n
			tail += 1
	# Each region's banks beside water that is not sea.
	fresh_shore.clear()
	for rid: int in region_shore:
		var fresh := PackedInt32Array()
		for i: int in region_shore[rid]:
			if is_fresh(map.cell_of(i + 1)) or is_fresh(map.cell_of(i - 1)) or is_fresh(map.cell_of(i + n)) or is_fresh(map.cell_of(i - n)):
				fresh.append(i)
		fresh_shore[rid] = fresh


func is_fresh(c: Vector2i) -> bool:
	if not map.in_bounds(c):
		return false
	var i := map.idx_v(c)
	return map.water[i] == 1 and sea[i] == 0


func region_of(c: Vector2i) -> int:
	if not map.in_bounds(c):
		return -1
	return region[map.idx_v(c)]


# --- The whole map at once ---------------------------------------------------------------

## ParkMap.rebuild_all as it was written in GDScript: which cells are under
## water (returned; the map's own `water` is not touched), and the three
## graphs and the vehicles' grid built into the objects given, in the order
## the script made every point and link.
func rebuild(dino: AStar2D, visitor: AStar2D, staff: AStar2D, grid: AStarGrid2D) -> PackedByteArray:
	var n := map.n
	var nn := n * n
	var hs := t.heights
	var n1 := n + 1
	var wl4: float = Game.WATER_LEVEL * 4.0
	var bridge := map.bridge
	var fence_h := map.fence_h
	var fence_v := map.fence_v
	var water := PackedByteArray()
	water.resize(nn)
	# 1 where a dinosaur can stand.
	var walk := PackedByteArray()
	walk.resize(nn)
	var vis := PackedByteArray()   # 1 where a guest can stand (a path, on land or a footbridge)
	vis.resize(nn)
	var stf := PackedByteArray()   # 1 where staff on foot can stand: the same and bollard cells
	stf.resize(nn)
	for z in n:
		for x in n:
			var i := z * n + x
			var v := z * n1 + x
			var w := 1 if hs[v] + hs[v + 1] + hs[v + n1] + hs[v + n1 + 1] < wl4 else 0
			water[i] = w
			walk[i] = 1 if (w == 0 or bridge[i] & 3 == ParkMap.BRIDGE_TRACK) and map.bld[i] == null else 0
			stf[i] = 1 if map.path[i] == 1 and map.bld[i] == null and (w == 0 or bridge[i] & 3 == ParkMap.BRIDGE_FOOT) else 0
			vis[i] = 1 if stf[i] == 1 and map.bollard[i] == 0 else 0
			var bb := bridge[i]
			if bb != 0 and bb & 3 != ParkMap.BRIDGE_TRACK and not (bb & ParkMap.BRIDGE_OVER != 0 and map.road[i] == 1):
				walk[i] = 0   # stairs stand here, or a deck over a ragged shore
	# Open steps to the east and to the south of each cell.
	var east := PackedByteArray()
	var south := PackedByteArray()
	east.resize(nn)
	south.resize(nn)
	dino.clear()
	dino.reserve_space(nn)
	visitor.clear()
	staff.clear()
	for z in n:
		for x in n:
			var i := z * n + x
			dino.add_point(i, Vector2(x, z))
			var ok := walk[i] == 1
			grid.set_point_solid(Vector2i(x, z), not ok and bridge[i] & 3 < ParkMap.BRIDGE_ROAD)
			if vis[i] == 1:
				visitor.add_point(i, Vector2(x, z))
			if stf[i] == 1:
				staff.add_point(i, Vector2(x, z))
			if ok and x < n - 1 and walk[i + 1] == 1 and fence_v[z * n1 + x + 1] <= 0.0:
				east[i] = 1
			if ok and z < n - 1 and walk[i + n] == 1 and fence_h[(z + 1) * n + x] <= 0.0:
				south[i] = 1
	for z in n:
		for x in n:
			var i := z * n + x
			if walk[i] == 0 and stf[i] == 0:
				continue
			var e := east[i] == 1
			var so := south[i] == 1
			if e and walk[i] == 1:
				dino.connect_points(i, i + 1)
			if so and walk[i] == 1:
				dino.connect_points(i, i + n)
				# Diagonals need both side routes open (nothing squeezes past a fence corner).
				if e and south[i + 1] == 1 and east[i + n] == 1:
					dino.connect_points(i, i + n + 1)
				if x > 0 and east[i - 1] == 1 and south[i - 1] == 1 and east[i + n - 1] == 1:
					dino.connect_points(i, i + n - 1)
			if stf[i] == 0:
				continue
			if x < n - 1 and stf[i + 1] == 1 and fence_v[z * n1 + x + 1] <= 0.0 and deck_open(i, i + 1, false):
				staff.connect_points(i, i + 1)
				if vis[i] == 1 and vis[i + 1] == 1:
					visitor.connect_points(i, i + 1)
			if z < n - 1 and stf[i + n] == 1 and fence_h[(z + 1) * n + x] <= 0.0 and deck_open(i, i + n, true):
				staff.connect_points(i, i + n)
				if vis[i] == 1 and vis[i + n] == 1:
					visitor.connect_points(i, i + n)
	# Vehicles: open country is costly to drive, more so next to a building, roads cheap.
	for i in nn:
		grid.set_point_weight_scale(Vector2i(i % n, i / n), map.wheel_weight(i))
	return water


## Every edge a fence stands on, as ParkMap.all_fence_edges listed them.
func all_fence_edges() -> Array[Vector3i]:
	var n := map.n
	var out: Array[Vector3i] = []
	for z in n + 1:
		for x in n:
			if map.fence_h[z * n + x] > 0.0:
				out.append(Vector3i(x, z, 0))
	for z in n:
		for x in n + 1:
			if map.fence_v[z * (n + 1) + x] > 0.0:
				out.append(Vector3i(x, z, 1))
	return out


# --- The ground's mesh (Terrain._build_chunk, ParkMap._cell_surface, bend_code) ----

## ParkMap._cell_surface: what lies on a cell (a Terrain.SURFACE_* value).
func cell_surface(x: int, z: int) -> int:
	var i := map.idx(x, z)
	if map.bridge[i] & ParkMap.BRIDGE_OVER != 0:
		# A footbridge over land: the road runs on under it, bare ground under its stairs.
		return Terrain.SURFACE_ROAD if map.road[i] == 1 else Terrain.SURFACE_NONE
	if map.bridge[i] != 0:
		return Terrain.SURFACE_BRIDGE
	if map.road[i] == 1:
		return Terrain.SURFACE_CROSSING if map.path[i] == 1 else Terrain.SURFACE_ROAD
	if map.path[i] == 1:
		return Terrain.SURFACE_PATH
	if map.track[i] == 1:
		return Terrain.SURFACE_TRACK
	if map.bld[i] != null:
		return Terrain.SURFACE_HOLE if (map.bld[i] as Building).opens_ground(Vector2i(x, z)) else Terrain.SURFACE_WORN
	if map.tree[i] != 0 and map.water[i] == 0:
		return Terrain.SURFACE_TREES
	return Terrain.SURFACE_NONE


## ParkMap.bend_code, worked out every time (the script kept its answers
## until a surface changed). The same rule as ground.zig `bendCode`: roads
## at span 6 (codes 1 and 201), tour track at span 4 (codes 401 and 601).
func bend_code(x: int, z: int) -> int:
	if x < 0 or z < 0 or x >= map.n or z >= map.n:
		return 0
	var mine := _bend_kind(x, z)
	if mine != 2:
		var road := _find_bend(x, z, mine, 6, 1, 201, false)
		if road != 0 or mine == 1:
			return road
	var track_mine := _track_kind(x, z)
	if track_mine == 2:
		return 0
	return _find_bend(x, z, track_mine, 4, 401, 601, true)


## 1 plain road, 0 ground a curve may be drawn on, 2 anything else.
func _bend_kind(x: int, z: int) -> int:
	var n := map.n
	if x < 0 or z < 0 or x >= n or z >= n:
		return 2
	var i := z * n + x
	if map.bridge[i] != 0:
		return 2
	if map.road[i] == 1:
		return 2 if map.path[i] == 1 else 1
	return 2 if map.path[i] == 1 or map.track[i] == 1 else 0


## 1 plain track, 0 ground a track curve may be drawn on, 2 anything else.
func _track_kind(x: int, z: int) -> int:
	var n := map.n
	if x < 0 or z < 0 or x >= n or z >= n:
		return 2
	var i := z * n + x
	if map.bridge[i] != 0:
		return 2
	if map.road[i] == 1 or map.path[i] == 1:
		return 2
	return 1 if map.track[i] == 1 else 0


func _kind_of(x: int, z: int, track: bool) -> int:
	return _track_kind(x, z) if track else _bend_kind(x, z)


func _find_bend(x: int, z: int, mine: int, span: int, whole_base: int, fillet_base: int, track: bool) -> int:
	var shoulder := span - 1
	var inner := span - 2
	var qn := span * span
	for q in 4:
		var sx := -1 if q & 1 else 1
		var sz := -1 if q & 2 else 1
		for iu in span:
			for iv in span:
				var outside := iu == shoulder or iv == shoulder
				if (iu == shoulder and iv == shoulder) or (mine == 1) == (outside or iu + iv == 0):
					continue
				var gx := x - iu * sx
				var gz := z - iv * sz
				if _kind_of(gx + inner * sx, gz + inner * sz, track) != 1:
					continue
				if _kind_of(gx + shoulder * sx, gz + inner * sz, track) == 1 or _kind_of(gx + inner * sx, gz + shoulder * sz, track) == 1:
					continue
				if _is_bend(gx, gz, sx, sz, span, track):
					return whole_base + q * qn + iu * span + iv
	for q in 4:
		var sx := -1 if q & 1 else 1
		var sz := -1 if q & 2 else 1
		for k in 3:
			var iu := 1 if k == 1 else 0
			var iv := 1 if k == 2 else 0
			if (mine == 1) == (k == 0):
				continue
			var gx := x - iu * sx
			var gz := z - iv * sz
			if _kind_of(gx, gz, track) == 0 and _kind_of(gx + sx, gz, track) == 1 and _kind_of(gx, gz + sz, track) == 1 and _kind_of(gx + sx, gz + sz, track) == 1:
				if track and _diagonal_stair(gx, gz, sx, sz):
					continue
				return fillet_base + q * qn + iu * span + iv
	return 0


func _is_bend(gx: int, gz: int, sx: int, sz: int, span: int, track: bool) -> bool:
	var n := map.n
	if _kind_of(gx, gz, track) != 0:
		return false
	var shoulder := span - 1
	for iu in span:
		for iv in span:
			if iu + iv == 0:
				continue
			var x := gx + iu * sx
			var z := gz + iv * sz
			var k := _kind_of(x, z, track)
			if iu == shoulder or iv == shoulder:
				var blocked := map.bridge[map.idx(clampi(x, 0, n - 1), clampi(z, 0, n - 1))] != 0
				if track:
					blocked = blocked or map.is_track(Vector2i(x, z))
				else:
					blocked = blocked or map.is_road(Vector2i(x, z))
				if k == 1 or blocked:
					return false
			elif k != 1:
				return false
	return true


func _track_mid_at(x: int, z: int) -> bool:
	return map.in_bounds(Vector2i(x, z)) and map.track_mid[map.idx(x, z)] == 1


## 3 southwest-northeast, 12 northwest-southeast, 0 otherwise. ground.zig diagonalAxis.
func _diagonal_axis(mx: int, mz: int) -> int:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _track_mid_at(mx + d.x, mz + d.y):
			return 0
	var sw := _track_mid_at(mx + 1, mz + 1) or _track_mid_at(mx - 1, mz - 1)
	var nw := _track_mid_at(mx + 1, mz - 1) or _track_mid_at(mx - 1, mz + 1)
	if sw == nw:
		return 0
	return 3 if sw else 12


func _pure_diagonal_cell(x: int, z: int) -> bool:
	var mx := x
	var mz := z
	if not _track_mid_at(x, z):
		if _track_mid_at(x - 1, z):
			mx = x - 1
		elif _track_mid_at(x, z - 1):
			mz = z - 1
		elif _track_mid_at(x - 1, z - 1):
			mx = x - 1
			mz = z - 1
		else:
			return false
	return _diagonal_axis(mx, mz) != 0


func _diagonal_stair(gx: int, gz: int, sx: int, sz: int) -> bool:
	return _pure_diagonal_cell(gx + sx, gz) and _pure_diagonal_cell(gx, gz + sz) and _pure_diagonal_cell(gx + sx, gz + sz)


## other (3 or 12) and the line constant, or an empty dictionary. ground.zig ribbonOf.
func _ribbon(x: int, z: int) -> Dictionary:
	var best_other := 0
	var best_c := 0.0
	var best_abs := 99.0
	var cell := t.cell
	var px := (float(x) + 0.5) * cell
	var pz := (float(z) + 0.5) * cell
	for ox in range(-1, 3):
		for oz in range(-1, 3):
			var mx := x - ox
			var mz := z - oz
			if not _track_mid_at(mx, mz):
				continue
			var axis := _diagonal_axis(mx, mz)
			if axis == 0:
				continue
			var line := 0.0
			var sep := 0.0
			if axis == 3:
				line = float(mx - mz) * cell
				sep = px - pz
			else:
				var wide := map.is_track(Vector2i(mx + 1, mz)) and map.is_track(Vector2i(mx, mz + 1)) and map.is_track(Vector2i(mx + 1, mz + 1))
				line = float(mx + mz + (2 if wide else 1)) * cell
				sep = px + pz
			var perp := absf(sep - line) / 1.41421356237 / cell
			if perp < best_abs:
				best_abs = perp
				best_other = axis
				best_c = line
	if best_abs > 1.75:
		return {}
	return {"other": best_other, "c": best_c}


func _with_other(way: float, other: int) -> float:
	var bits := int(way)
	return float((bits / 256) * 256 + other * 16 + bits % 16)


## Terrain._build_chunk's arrays for chunk `c` as the GDScript made them:
## [vertices, normals, colors, uv, uv2]. `surfaces`: the map says what lies
## on cells (Terrain.cell_surface was set), `bend_roads`: roads bend (cell_bend).
func ground_chunk(c: Vector2i, surfaces := true, bend_roads := true) -> Array:
	var tint_noise := Terrain.tint_noise()
	var n := t.n
	var cell := t.cell
	var x0 := c.x * Terrain.CHUNK
	var z0 := c.y * Terrain.CHUNK
	var w := mini(Terrain.CHUNK, n - x0)
	var d := mini(Terrain.CHUNK, n - z0)
	# What covers each cell, with a one-cell border so corners can look around.
	var kinds := PackedByteArray()
	var kw := w + 2
	kinds.resize(kw * (d + 2))
	if surfaces:
		for z in d + 2:
			for x in kw:
				var cx := x0 + x - 1
				var cz := z0 + z - 1
				if cx >= 0 and cz >= 0 and cx < n and cz < n:
					kinds[z * kw + x] = cell_surface(cx, cz)
	# Per corner: position, smooth normal, tint and how much dirt, sand and rock shows.
	var cw := w + 1
	var count := cw * (d + 1)
	var c_pos := PackedVector3Array()
	var c_nrm := PackedVector3Array()
	var c_col := PackedColorArray()
	var c_uv := PackedVector2Array()
	var c_rock := PackedFloat32Array()
	c_pos.resize(count)
	c_nrm.resize(count)
	c_col.resize(count)
	c_uv.resize(count)
	c_rock.resize(count)
	var wl: float = Game.WATER_LEVEL
	for z in d + 1:
		for x in cw:
			var gx := x0 + x
			var gz := z0 + z
			var h := t.vh(gx, gz)
			var dx := t.vh(gx + 1, gz) - t.vh(gx - 1, gz)
			var dz := t.vh(gx, gz + 1) - t.vh(gx, gz - 1)
			var i := z * cw + x
			c_pos[i] = Vector3(gx * cell, h, gz * cell)
			c_nrm[i] = Vector3(-dx, 2.0 * cell, -dz).normalized()
			var steep := sqrt(dx * dx + dz * dz) / (2.0 * cell)
			# Rock shows on steep ground, and more readily the higher it is:
			# grass climbs the gentler slopes of a mountain and gives out near
			# the top (it used to give out at about 20 m whatever the slope).
			c_rock[i] = smoothstep(0.7, 1.15, steep + maxf(0.0, h - 24.0) * 0.035)
			var trees := 0
			for k in 4:
				if kinds[(z + (k >> 1)) * kw + x + (k & 1)] == Terrain.SURFACE_TREES:
					trees += 1
			var sand := 1.0 - smoothstep(wl + 0.15, wl + 0.75, h)
			c_uv[i] = Vector2(trees * 0.22, sand)
			# Lusher low down, drier and paler up high; every corner a little different.
			# Broad patches of greener and drier grass keep big views from looking flat.
			var dry := clampf(minf(h, 30.0) / 18.0 + tint_noise.get_noise_2d(gx, gz) * 0.45, 0.0, 1.0)
			var rnd := (Terrain._hash01(gx, gz) - 0.5) * 0.1
			var tc := Color(0.43, 0.5, 0.43).lerp(Color(0.62, 0.55, 0.46), dry)
			c_col[i] = Color(tc.r + rnd, tc.g + rnd, tc.b + rnd)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var total := w * d * 6
	verts.resize(total)
	normals.resize(total)
	colors.resize(total)
	uv.resize(total)
	uv2.resize(total)
	var o := 0
	var order: Array[int] = [0, 1, cw + 1, 0, cw + 1, cw]
	var nb: Array[int] = [-1, 1, -kw, kw]
	var bends := surfaces and bend_roads
	for z in d:
		for x in w:
			var ki := (z + 1) * kw + x + 1
			var kind := kinds[ki]
			var base := z * cw + x
			# Paths, roads and track: which way they run on, for edging,
			# curbs, road markings and ruts (see _way_code). Bare ground
			# beside a road gets a verge code so the shoulder can meet the curb.
			var way := 0.0
			var bend := 0
			var ribbon := {}
			if kind == Terrain.SURFACE_PATH or kind == Terrain.SURFACE_ROAD or kind == Terrain.SURFACE_CROSSING or kind == Terrain.SURFACE_TRACK:
				way = _way_code(kind, kinds[ki + nb[0]], kinds[ki + nb[1]], kinds[ki + nb[2]], kinds[ki + nb[3]])
				if kind == Terrain.SURFACE_ROAD:
					way += 16.0 * _lane_marks(kinds, ki, kw, x0 + x, z0 + z, surfaces)
					if bends:
						bend = bend_code(x0 + x, z0 + z)
				elif kind == Terrain.SURFACE_TRACK and bends:
					bend = bend_code(x0 + x, z0 + z)
					ribbon = _ribbon(x0 + x, z0 + z)
					if not ribbon.is_empty():
						way = _with_other(way, int(ribbon["other"]))
			elif kind == Terrain.SURFACE_NONE or kind == Terrain.SURFACE_TREES or kind == Terrain.SURFACE_WORN:
				way = _verge_code(kinds[ki + nb[0]], kinds[ki + nb[1]], kinds[ki + nb[2]], kinds[ki + nb[3]])
				if bends and way > 0.0:
					bend = bend_code(x0 + x, z0 + z)
				elif bends and kind == Terrain.SURFACE_NONE and way == 0.0:
					ribbon = _ribbon(x0 + x, z0 + z)
					if not ribbon.is_empty():
						way = float(int(ribbon["other"]) * 16)
			# A bend or a fillet the cell is part of rides above the way code
			# (the shader draws the curve; a whole bend's cells keep the
			# ground's own tint for the grass outside the curve).
			way += 4096.0 * bend
			# Road whole bends are 1..144. Fillets start at 201. Track whole
			# bends are 401..464 (fillets from 601).
			var curved := (bend > 0 and bend < 201 and kind == Terrain.SURFACE_ROAD) or (bend >= 401 and bend < 601 and kind == Terrain.SURFACE_TRACK) or not ribbon.is_empty()
			for k in 6:
				# No ground where stairs go down through it (a building stands over the gap).
				var i := base + (0 if kind == Terrain.SURFACE_HOLE else order[k])
				verts[o] = c_pos[i]
				normals[o] = c_nrm[i]
				var cu := c_uv[i]
				var col := c_col[i]
				var rock := c_rock[i]
				col.a = 1.0
				match kind:
					Terrain.SURFACE_ROAD, Terrain.SURFACE_PATH, Terrain.SURFACE_CROSSING, Terrain.SURFACE_TRACK:
						if not curved:
							col = Color(0.5 + (col.r - 0.5) * 0.25, 0.5 + (col.g - 0.5) * 0.25, 0.5 + (col.b - 0.5) * 0.25)
						cu = Vector2.ZERO
						rock = 0.0
					Terrain.SURFACE_WORN:
						cu.x = maxf(cu.x, 0.7)
				if not ribbon.is_empty():
					cu = Vector2(float(ribbon["c"]), 0.0)
				colors[o] = col
				uv[o] = cu
				uv2[o] = Vector2(rock, way)
				o += 1
	return [verts, normals, colors, uv, uv2]


## The UV2.y code of a path, road, crossing or track cell from what lies on
## its four neighbors (west, east, north, south).
static func _way_code(kind: int, w: int, e: int, nn: int, s: int) -> float:
	var way := Terrain.WAY_PATH
	match kind:
		Terrain.SURFACE_ROAD:
			way = Terrain.WAY_ROAD
		Terrain.SURFACE_CROSSING:
			way = Terrain.WAY_CROSSING
		Terrain.SURFACE_TRACK:
			way = Terrain.WAY_TRACK
	var joined := 0
	var other := 0
	var bit := 1
	if way == Terrain.WAY_CROSSING:
		# A zebra crossing stripes along the road, so the code carries the
		# road's axis (Terrain.WAY_CROSSING: along x, Terrain.WAY_CROSSING + 1: along z).
		# `joined` holds only the road cells it runs on into along that axis
		# (the stripes stop there); every other path or crossing neighbor,
		# such as the rest of a crossing over a wide path or a road two cells
		# wide, goes in `other` (no curb, the stripes run on).
		var rx := int(w == Terrain.SURFACE_ROAD) + int(e == Terrain.SURFACE_ROAD)
		var rz := int(nn == Terrain.SURFACE_ROAD) + int(s == Terrain.SURFACE_ROAD)
		var along_z := rz > rx or (rz == rx and int(w == Terrain.SURFACE_PATH) + int(e == Terrain.SURFACE_PATH) > int(nn == Terrain.SURFACE_PATH) + int(s == Terrain.SURFACE_PATH))
		var ks: Array[int] = [w, e, nn, s]
		for i in 4:
			var k := ks[i]
			if k == Terrain.SURFACE_ROAD and (i >= 2) == along_z:
				joined |= bit
			elif k == Terrain.SURFACE_ROAD or k == Terrain.SURFACE_PATH or k == Terrain.SURFACE_CROSSING or k == Terrain.SURFACE_BRIDGE:
				other |= bit
			bit <<= 1
		return float((way + int(along_z)) * 256 + other * 16 + joined)
	for k: int in [w, e, nn, s]:
		if k == Terrain.SURFACE_BRIDGE or k == Terrain.SURFACE_CROSSING:
			joined |= bit
		elif way == Terrain.WAY_PATH and k == Terrain.SURFACE_PATH:
			joined |= bit
		elif (way == Terrain.WAY_ROAD or way == Terrain.WAY_CROSSING) and k == Terrain.SURFACE_ROAD:
			joined |= bit
		elif way == Terrain.WAY_TRACK and k == Terrain.SURFACE_TRACK:
			joined |= bit
		elif way == Terrain.WAY_CROSSING and k == Terrain.SURFACE_PATH:
			other |= bit
		bit <<= 1
	if way == Terrain.WAY_TRACK:
		# One half of a track two cells wide on a straight run: `other` names
		# the side its other half lies on, so the ruts and the grassy crown
		# can be drawn for the pair (the crown along the edge they share).
		match joined:
			7:
				other = 4
			11:
				other = 8
			13:
				other = 1
			14:
				other = 2
	return float(way * 256 + other * 16 + joined)


## Markings for a cell of a road two or more cells wide (the `other` bits of
## a road's way code; 0 on a single-width road, which keeps its own center
## dashes). The center line follows the measured width, odd or even:
##   one bit (1 west, 2 east, 4 north, 8 south): the line runs along that
##     edge of the cell, which an even-width road shares between its lanes;
##   3 or 12: the middle cell of an odd-width road; the line runs through
##     the middle of the cell, along z (3) or along x (12);
##   15: part of a wide road with no line of its own.
func _lane_marks(kinds: PackedByteArray, ki: int, kw: int, cx: int, cz: int, surfaces: bool) -> int:
	var w := _roadish(kinds[ki - 1])
	var e := _roadish(kinds[ki + 1])
	var nn := _roadish(kinds[ki - kw])
	var s := _roadish(kinds[ki + kw])
	var nw := _roadish(kinds[ki - kw - 1])
	var ne := _roadish(kinds[ki - kw + 1])
	var sw := _roadish(kinds[ki + kw - 1])
	var se := _roadish(kinds[ki + kw + 1])
	var count := int(w) + int(e) + int(nn) + int(s)
	# An inside corner (a fillet, the crook of a bend): no straight dash.
	if count == 2 and ((w and nn and nw) or (w and s and sw) or (e and nn and ne) or (e and s and se)):
		return 15
	var zx := _road_span(cx, cz, 0, 1, surfaces)
	var xx := _road_span(cx, cz, 1, 0, surfaces)
	# Both ways wide and about the same: a junction, no line of its own.
	if zx.x >= 3 and xx.x >= 3 and absi(zx.x - xx.x) <= 1:
		return 0
	var across_z := zx.x <= xx.x
	var span := zx.x if across_z else xx.x
	var index := zx.y if across_z else xx.y
	if span <= 1:
		return 0
	var mid := 12 if across_z else 3
	var pos_bit := 8 if across_z else 2
	var neg_bit := 4 if across_z else 1
	if span % 2 == 1:
		return mid if index == span / 2 else 15
	if index == span / 2 - 1:
		return pos_bit
	if index == span / 2:
		return neg_bit
	return 15


## Road cells in a row along (dx, dz): x is the count, y this cell's index
## from the negative end. The walk stops at eight.
func _road_span(cx: int, cz: int, dx: int, dz: int, surfaces: bool) -> Vector2i:
	var neg := 0
	while neg < 8 and _road_at_ref(cx - (neg + 1) * dx, cz - (neg + 1) * dz, surfaces):
		neg += 1
	var pos := 0
	while pos < 8 and _road_at_ref(cx + (pos + 1) * dx, cz + (pos + 1) * dz, surfaces):
		pos += 1
	return Vector2i(neg + pos + 1, neg)


## Road (or a crossing) on a cell that may lie outside the chunk being meshed.
func _road_at_ref(cx: int, cz: int, surfaces: bool) -> bool:
	if cx < 0 or cz < 0 or cx >= t.n or cz >= t.n or not surfaces:
		return false
	return _roadish(cell_surface(cx, cz))


static func _roadish(k: int) -> bool:
	return k == Terrain.SURFACE_ROAD or k == Terrain.SURFACE_CROSSING


## UV2.y for a grass, forest or worn cell. Zero unless a side touches a road
## or a crossing; the bits then name those sides (west, east, north, south).
static func _verge_code(w: int, e: int, nn: int, s: int) -> float:
	var joined := 0
	var bit := 1
	for k: int in [w, e, nn, s]:
		if k == Terrain.SURFACE_ROAD or k == Terrain.SURFACE_CROSSING:
			joined |= bit
		bit <<= 1
	if joined == 0:
		return 0.0
	return float(Terrain.WAY_VERGE * 256 + joined)
