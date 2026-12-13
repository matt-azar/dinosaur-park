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
## ones. `fences` (a bus, `busSteps`): never across a fence either.
func can_drive(a: Vector2i, b: Vector2i, fences := false) -> bool:
	if maxi(absi(a.x - b.x), absi(a.y - b.y)) != 1 or not map.in_bounds(a) or not is_drivable(b):
		return false
	if a.x != b.x and a.y != b.y and not (is_drivable(Vector2i(b.x, a.y)) and is_drivable(Vector2i(a.x, b.y))):
		return false
	return not (fences and fenced(a, b))


## Dinosaur._may_step.
func may_step(a: Vector2i, b: Vector2i) -> bool:
	if a == b:
		return true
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
	# Vehicles: open country is costly to drive, roads cheap.
	grid.fill_weight_scale_region(Rect2i(0, 0, n, n), ParkMap.OFFROAD_WEIGHT)
	for i in nn:
		if map.road[i] == 1:
			grid.set_point_weight_scale(Vector2i(i % n, i / n), 1.0)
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
