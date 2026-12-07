class_name ParkMap
extends Node
## The park's grid: what is on each cell (water, path, tour track, tree,
## building), the fences on cell edges, the pathfinding graphs for dinosaurs,
## visitors and vehicles, and the "regions" (areas dinosaurs can roam,
## separated by fences and water).
##
## Fence edges are addressed as Vector3i(x, z, dir):
##   dir 0: edge from corner (x, z) to (x+1, z), between cells (x, z-1) and (x, z)
##   dir 1: edge from corner (x, z) to (x, z+1), between cells (x-1, z) and (x, z)

signal fences_changed
signal paths_changed
signal trees_changed

const FENCE_HP := 400.0
const NO_EDGE := Vector3i(-1, -1, -1)
const NO_CELL := Vector2i(-1, -1)
const DIRS4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DIRS8: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
]

var n := 0
var terrain: Terrain
var path := PackedByteArray()
var track := PackedByteArray()      # safari tour track
var tree := PackedByteArray()
var water := PackedByteArray()
## Litter on path cells, 0 (clean) upwards; guests drop it, cleaners sweep it.
var litter := PackedFloat32Array()
var litter_version := 0
var bld: Array = []                 # Building or null, per cell
var fence_h := PackedFloat32Array() # fence health on dir-0 edges, index z*n + x
var fence_v := PackedFloat32Array() # fence health on dir-1 edges, index z*(n+1) + x
var broken := {}                    # edges destroyed by dinosaurs or storms, awaiting repair
var damaged := {}                   # edges standing but below full health
var entrance_cell := NO_CELL

var dino_graph := AStar2D.new()
var visitor_graph := AStar2D.new()
var vehicle_grid := AStarGrid2D.new()   # jeeps: blocked by water and buildings only
## Bumped whenever a graph changes; movers compare it to re-plan routes.
var graph_version := 0

var region := PackedInt32Array()
var region_cells := {}    # region id -> PackedInt32Array of cell indices
var region_public := {}   # region id -> bool (reachable from the visitor paths)
var region_shore := {}    # region id -> PackedInt32Array of cells next to water
var _regions_dirty := true
## Chunks (of VIS_CHUNK cells) whose trees or fences changed since ParkVisuals
## last drew them; `*_all` asks for everything.
const VIS_CHUNK := 32
var tree_dirty := {}
var fence_dirty := {}
var tree_dirty_all := true
var fence_dirty_all := true


func setup(t: Terrain) -> void:
	terrain = t
	n = t.n
	var nn := n * n
	path.resize(nn)
	track.resize(nn)
	tree.resize(nn)
	water.resize(nn)
	litter.resize(nn)
	region.resize(nn)
	bld.resize(nn)
	fence_h.resize((n + 1) * n)
	fence_v.resize(n * (n + 1))
	vehicle_grid.region = Rect2i(0, 0, n, n)
	vehicle_grid.cell_size = Vector2.ONE
	vehicle_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	vehicle_grid.update()
	terrain.cell_surface = _cell_surface
	terrain.vertex_locked = is_vertex_locked
	terrain.heights_changed.connect(_on_heights_changed)


## Rebuilds water flags and all three graphs from the cell and fence arrays.
## Written with plain array indexing: on a large map this runs over every cell.
func rebuild_all() -> void:
	var nn := n * n
	var hs := terrain.heights
	var n1 := n + 1
	var wl4: float = Game.WATER_LEVEL * 4.0
	# 1 where a dinosaur can stand.
	var walk := PackedByteArray()
	walk.resize(nn)
	for z in n:
		for x in n:
			var i := z * n + x
			var v := z * n1 + x
			var w := 1 if hs[v] + hs[v + 1] + hs[v + n1] + hs[v + n1 + 1] < wl4 else 0
			water[i] = w
			walk[i] = 1 if w == 0 and bld[i] == null else 0
	# Open steps to the east and to the south of each cell.
	var east := PackedByteArray()
	var south := PackedByteArray()
	east.resize(nn)
	south.resize(nn)
	dino_graph.clear()
	dino_graph.reserve_space(nn)
	visitor_graph.clear()
	for z in n:
		for x in n:
			var i := z * n + x
			dino_graph.add_point(i, Vector2(x, z))
			var ok := walk[i] == 1
			vehicle_grid.set_point_solid(Vector2i(x, z), not ok)
			if ok and path[i] == 1:
				visitor_graph.add_point(i, Vector2(x, z))
			if ok and x < n - 1 and walk[i + 1] == 1 and fence_v[z * n1 + x + 1] <= 0.0:
				east[i] = 1
			if ok and z < n - 1 and walk[i + n] == 1 and fence_h[(z + 1) * n + x] <= 0.0:
				south[i] = 1
	for z in n:
		for x in n:
			var i := z * n + x
			if walk[i] == 0:
				continue
			var e := east[i] == 1
			var so := south[i] == 1
			if e:
				dino_graph.connect_points(i, i + 1)
			if so:
				dino_graph.connect_points(i, i + n)
				# Diagonals need both side routes open (nothing squeezes past a fence corner).
				if e and south[i + 1] == 1 and east[i + n] == 1:
					dino_graph.connect_points(i, i + n + 1)
				if x > 0 and east[i - 1] == 1 and south[i - 1] == 1 and east[i + n - 1] == 1:
					dino_graph.connect_points(i, i + n - 1)
			if path[i] == 1:
				if e and path[i + 1] == 1:
					visitor_graph.connect_points(i, i + 1)
				if so and path[i + n] == 1:
					visitor_graph.connect_points(i, i + n)
	damaged.clear()
	for e in all_fence_edges():
		if edge_hp(e) < FENCE_HP:
			damaged[e] = true
	graph_version += 1
	_regions_dirty = true
	tree_dirty_all = true
	fence_dirty_all = true
	fences_changed.emit()
	paths_changed.emit()
	trees_changed.emit()


func to_dict() -> Dictionary:
	var broken_list: Array = []
	for e: Vector3i in broken:
		broken_list.append([e.x, e.y, e.z])
	return {
		"path": Marshalls.raw_to_base64(path),
		"track": Marshalls.raw_to_base64(track),
		"tree": Marshalls.raw_to_base64(tree),
		"fence_h": Marshalls.raw_to_base64(fence_h.to_byte_array()),
		"fence_v": Marshalls.raw_to_base64(fence_v.to_byte_array()),
		"entrance": [entrance_cell.x, entrance_cell.y],
		"broken": broken_list,
		"litter": Marshalls.raw_to_base64(litter.to_byte_array()),
	}


## Fills the cell and fence arrays from a save. Call rebuild_all() afterwards.
func load_dict(d: Dictionary) -> void:
	var nn := n * n
	var p := Marshalls.base64_to_raw(d.get("path", ""))
	var tk := Marshalls.base64_to_raw(d.get("track", ""))
	var tr := Marshalls.base64_to_raw(d.get("tree", ""))
	var fh := Marshalls.base64_to_raw(d.get("fence_h", "")).to_float32_array()
	var fv := Marshalls.base64_to_raw(d.get("fence_v", "")).to_float32_array()
	if p.size() == nn:
		path = p
	if tk.size() == nn:
		track = tk
	if tr.size() == nn:
		tree = tr
	if fh.size() == fence_h.size():
		fence_h = fh
	if fv.size() == fence_v.size():
		fence_v = fv
	var lt := Marshalls.base64_to_raw(d.get("litter", "")).to_float32_array()
	if lt.size() == nn:
		litter = lt
	var e: Array = d.get("entrance", [-1, -1])
	entrance_cell = Vector2i(int(e[0]), int(e[1]))
	broken.clear()
	for b: Array in d.get("broken", []):
		broken[Vector3i(int(b[0]), int(b[1]), int(b[2]))] = true


# --- Basic queries -----------------------------------------------------------

func idx(x: int, z: int) -> int:
	return z * n + x


func idx_v(c: Vector2i) -> int:
	return c.y * n + c.x


func cell_of(i: int) -> Vector2i:
	return Vector2i(i % n, i / n)


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < n and c.y < n


func world_to_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / Game.CELL), floori(p.z / Game.CELL))


func cell_center(c: Vector2i) -> Vector3:
	var x := (c.x + 0.5) * Game.CELL
	var z := (c.y + 0.5) * Game.CELL
	return Vector3(x, terrain.height_at(x, z), z)


func is_water(c: Vector2i) -> bool:
	return in_bounds(c) and water[idx_v(c)] == 1


func is_track(c: Vector2i) -> bool:
	return in_bounds(c) and track[idx_v(c)] == 1


func building_at(c: Vector2i) -> Building:
	if not in_bounds(c):
		return null
	return bld[idx_v(c)]


## Dinosaurs can stand here.
func is_walkable(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var i := idx_v(c)
	return water[i] == 0 and bld[i] == null


## Visitors can stand here.
func is_visitor_cell(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var i := idx_v(c)
	return path[i] == 1 and bld[i] == null and water[i] == 0


func is_vertex_locked(x: int, z: int) -> bool:
	for dz in range(-1, 1):
		for dx in range(-1, 1):
			var c := Vector2i(x + dx, z + dz)
			if in_bounds(c) and bld[idx_v(c)] != null:
				return true
	return false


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
	return NO_CELL


# --- What the visuals must redraw -----------------------------------------------

func _tree_changed(c: Vector2i) -> void:
	tree_dirty[Vector2i(c.x / VIS_CHUNK, c.y / VIS_CHUNK)] = true


func _fence_changed(e: Vector3i) -> void:
	fence_dirty[Vector2i(e.x / VIS_CHUNK, e.y / VIS_CHUNK)] = true


## A cell's fences may now draw differently (a gate appears where track crosses).
func _cell_fences_changed(c: Vector2i) -> void:
	for e in cell_edges(c):
		_fence_changed(e)


# --- Fences ------------------------------------------------------------------

## Fence health between two orthogonally adjacent cells (0 = no fence).
func fence_between(a: Vector2i, b: Vector2i) -> float:
	if a.x == b.x:
		var z := maxi(a.y, b.y)
		if a.x < 0 or a.x >= n or z < 0 or z > n:
			return 0.0
		return fence_h[z * n + a.x]
	var x := maxi(a.x, b.x)
	if a.y < 0 or a.y >= n or x < 0 or x > n:
		return 0.0
	return fence_v[a.y * (n + 1) + x]


func edge_valid(e: Vector3i) -> bool:
	if e.z == 0:
		return e.x >= 0 and e.x < n and e.y >= 0 and e.y <= n
	return e.x >= 0 and e.x <= n and e.y >= 0 and e.y < n


func edge_hp(e: Vector3i) -> float:
	if not edge_valid(e):
		return 0.0
	return fence_h[e.y * n + e.x] if e.z == 0 else fence_v[e.y * (n + 1) + e.x]


func _set_edge_hp(e: Vector3i, hp: float) -> void:
	if e.z == 0:
		fence_h[e.y * n + e.x] = hp
	else:
		fence_v[e.y * (n + 1) + e.x] = hp


## The two cells an edge separates (either may be out of bounds).
func edge_cells(e: Vector3i) -> Array[Vector2i]:
	if e.z == 0:
		return [Vector2i(e.x, e.y - 1), Vector2i(e.x, e.y)]
	return [Vector2i(e.x - 1, e.y), Vector2i(e.x, e.y)]


## The two corners an edge runs between.
func edge_vertices(e: Vector3i) -> Array[Vector2i]:
	if e.z == 0:
		return [Vector2i(e.x, e.y), Vector2i(e.x + 1, e.y)]
	return [Vector2i(e.x, e.y), Vector2i(e.x, e.y + 1)]


func edge_midpoint(e: Vector3i) -> Vector3:
	var v := edge_vertices(e)
	var x := (v[0].x + v[1].x) * 0.5 * Game.CELL
	var z := (v[0].y + v[1].y) * 0.5 * Game.CELL
	return Vector3(x, terrain.height_at(x, z), z)


## The four edges around a cell.
func cell_edges(c: Vector2i) -> Array[Vector3i]:
	return [Vector3i(c.x, c.y, 0), Vector3i(c.x, c.y + 1, 0), Vector3i(c.x, c.y, 1), Vector3i(c.x + 1, c.y, 1)]


## A fence section the safari track passes through is drawn as a gate.
func is_gate(e: Vector3i) -> bool:
	var cs := edge_cells(e)
	return is_track(cs[0]) and is_track(cs[1])


## Straight run of edges from corner `a` towards corner `b` along the longer axis.
func fence_line_edges(a: Vector2i, b: Vector2i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if absi(b.x - a.x) >= absi(b.y - a.y):
		for x in range(mini(a.x, b.x), maxi(a.x, b.x)):
			var e := Vector3i(x, a.y, 0)
			if edge_valid(e):
				out.append(e)
	else:
		for z in range(mini(a.y, b.y), maxi(a.y, b.y)):
			var e := Vector3i(a.x, z, 1)
			if edge_valid(e):
				out.append(e)
	return out


func can_place_fence(e: Vector3i) -> bool:
	if not edge_valid(e) or edge_hp(e) > 0.0:
		return false
	var cs := edge_cells(e)
	var b0 := building_at(cs[0])
	if b0 != null and b0 == building_at(cs[1]):
		return false
	return not (is_water(cs[0]) and is_water(cs[1]))


func add_fences(edges: Array[Vector3i]) -> void:
	var touched: Array[Vector2i] = []
	for e in edges:
		if can_place_fence(e):
			_set_edge_hp(e, FENCE_HP)
			_fence_changed(e)
			broken.erase(e)
			touched.append_array(edge_cells(e))
	_after_fence_change(touched)


## Removes a fence. `was_destroyed` marks it for rangers to rebuild.
func remove_fence(e: Vector3i, was_destroyed := false) -> void:
	if edge_hp(e) <= 0.0:
		if not was_destroyed and broken.erase(e):
			_fence_changed(e)
			fences_changed.emit()
		return
	_set_edge_hp(e, 0.0)
	_fence_changed(e)
	damaged.erase(e)
	if was_destroyed:
		broken[e] = true
		_fence_changed(e)
	else:
		broken.erase(e)
	_after_fence_change(edge_cells(e))


## Damages a fence; returns true if it was destroyed.
func damage_fence(e: Vector3i, amount: float) -> bool:
	var hp := edge_hp(e)
	if hp <= 0.0:
		return true
	if hp - amount <= 0.0:
		remove_fence(e, true)
		return true
	var before := int(hp / FENCE_HP * 4.0)
	_set_edge_hp(e, hp - amount)
	_fence_changed(e)
	damaged[e] = true
	if int((hp - amount) / FENCE_HP * 4.0) != before:
		fences_changed.emit()  # repaint the damage tint now and then
	return false


## Restores a damaged fence to full health, or rebuilds a destroyed one.
func repair_fence(e: Vector3i) -> void:
	damaged.erase(e)
	if edge_hp(e) > 0.0:
		_set_edge_hp(e, FENCE_HP)
		_fence_changed(e)
		fences_changed.emit()
	elif broken.has(e):
		broken.erase(e)
		if can_place_fence(e):
			_set_edge_hp(e, FENCE_HP)
			_fence_changed(e)
			_after_fence_change(edge_cells(e))


func all_fence_edges() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for z in n + 1:
		for x in n:
			if fence_h[z * n + x] > 0.0:
				out.append(Vector3i(x, z, 0))
	for z in n:
		for x in n + 1:
			if fence_v[z * (n + 1) + x] > 0.0:
				out.append(Vector3i(x, z, 1))
	return out


## Closest fence edge to a world point within `tolerance` metres, or NO_EDGE.
func fence_edge_near(p: Vector3, tolerance: float) -> Vector3i:
	var fx := p.x / Game.CELL
	var fz := p.z / Game.CELL
	var tol := tolerance / Game.CELL
	var best := NO_EDGE
	var best_d := tol
	var hz := roundi(fz)
	var eh := Vector3i(floori(fx), hz, 0)
	if absf(fz - hz) < best_d and edge_hp(eh) > 0.0:
		best = eh
		best_d = absf(fz - hz)
	var vx := roundi(fx)
	var ev := Vector3i(vx, floori(fz), 1)
	if absf(fx - vx) < best_d and edge_hp(ev) > 0.0:
		best = ev
	return best


func _after_fence_change(cells: Array[Vector2i]) -> void:
	_refresh_dino_graph(cells)
	_refresh_visitor_graph(cells)
	fences_changed.emit()


# --- Movement rules ----------------------------------------------------------

func can_step_ortho(a: Vector2i, b: Vector2i) -> bool:
	return is_walkable(a) and is_walkable(b) and fence_between(a, b) <= 0.0


## Whether a dinosaur may step from `a` to the neighbouring cell `b`.
## Diagonal steps need both side routes open, so nothing squeezes past a fence corner.
func can_step(a: Vector2i, b: Vector2i) -> bool:
	if a.x == b.x or a.y == b.y:
		return can_step_ortho(a, b)
	var c1 := Vector2i(b.x, a.y)
	var c2 := Vector2i(a.x, b.y)
	return can_step_ortho(a, c1) and can_step_ortho(c1, b) and can_step_ortho(a, c2) and can_step_ortho(c2, b)


func _neighbourhood(cells: Array[Vector2i]) -> Array[Vector2i]:
	var seen := {}
	var out: Array[Vector2i] = []
	for c in cells:
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var a := c + Vector2i(dx, dz)
				if in_bounds(a) and not seen.has(a):
					seen[a] = true
					out.append(a)
	return out


func _refresh_dino_graph(cells: Array[Vector2i]) -> void:
	for a in _neighbourhood(cells):
		var ia := idx_v(a)
		for d in DIRS8:
			var b := a + d
			if not in_bounds(b):
				continue
			var ib := idx_v(b)
			var want := can_step(a, b)
			var have := dino_graph.are_points_connected(ia, ib)
			if want and not have:
				dino_graph.connect_points(ia, ib)
			elif have and not want:
				dino_graph.disconnect_points(ia, ib)
	for c in cells:
		if in_bounds(c):
			vehicle_grid.set_point_solid(c, not is_walkable(c))
	graph_version += 1
	_regions_dirty = true


func _refresh_visitor_graph(cells: Array[Vector2i]) -> void:
	var area := _neighbourhood(cells)
	for a in area:
		var ia := idx_v(a)
		if is_visitor_cell(a):
			if not visitor_graph.has_point(ia):
				visitor_graph.add_point(ia, Vector2(a))
		elif visitor_graph.has_point(ia):
			visitor_graph.remove_point(ia)
	for a in area:
		var ia := idx_v(a)
		if not visitor_graph.has_point(ia):
			continue
		for d in DIRS4:
			var b := a + d
			if not in_bounds(b):
				continue
			var ib := idx_v(b)
			if not visitor_graph.has_point(ib):
				continue
			var want := fence_between(a, b) <= 0.0
			var have := visitor_graph.are_points_connected(ia, ib)
			if want and not have:
				visitor_graph.connect_points(ia, ib)
			elif have and not want:
				visitor_graph.disconnect_points(ia, ib)
	graph_version += 1
	_regions_dirty = true


## Route for a jeep between two cells, as world points. Empty if unreachable.
func vehicle_route(from: Vector2i, to: Vector2i) -> Array[Vector3]:
	var out: Array[Vector3] = []
	from = nearest_walkable(from)
	to = nearest_walkable(to)
	if from == NO_CELL or to == NO_CELL:
		return out
	for c in vehicle_grid.get_id_path(from, to):
		out.append(cell_center(c))
	return out


# --- Paths, tour track, trees, buildings ---------------------------------------

func can_place_path(c: Vector2i) -> bool:
	return in_bounds(c) and not is_water(c) and building_at(c) == null and path[idx_v(c)] == 0 and track[idx_v(c)] == 0


func add_paths(cells: Array[Vector2i]) -> void:
	var placed: Array[Vector2i] = []
	var trees_removed := false
	for c in cells:
		if not can_place_path(c):
			continue
		var i := idx_v(c)
		path[i] = 1
		if tree[i] == 1:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		placed.append(c)
		terrain.mark_cell_dirty(c.x, c.y)
	if placed.is_empty():
		return
	_refresh_visitor_graph(placed)
	paths_changed.emit()
	if trees_removed:
		trees_changed.emit()


## Makes `c` the cell where guests enter and leave, laying a path there.
func set_entrance(c: Vector2i) -> void:
	entrance_cell = c
	if can_place_path(c):
		add_paths([c] as Array[Vector2i])
	graph_version += 1
	_regions_dirty = true


# --- Litter ------------------------------------------------------------------

## Drops litter on a path cell (litter off the paths is ignored).
func add_litter(c: Vector2i, amount: float) -> void:
	if not in_bounds(c):
		return
	var i := idx_v(c)
	if path[i] == 0:
		return
	litter[i] = minf(3.0, litter[i] + amount)
	litter_version += 1


## How littered the ground around a cell is: the cell itself counts most.
func litter_near(c: Vector2i) -> float:
	if not in_bounds(c):
		return 0.0
	var total := litter[idx_v(c)]
	for d in DIRS4:
		var o := c + d
		if in_bounds(o):
			total += litter[idx_v(o)] * 0.5
	return total / 3.0


## Sweeps a cell and its neighbours. Returns how much was picked up.
func sweep(c: Vector2i, amount: float) -> float:
	var got := 0.0
	for d: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var o := c + d
		if not in_bounds(o):
			continue
		var i := idx_v(o)
		var take := minf(litter[i], amount if d == Vector2i.ZERO else amount * 0.5)
		litter[i] -= take
		got += take
	if got > 0.0:
		litter_version += 1
	return got


## Average litter per path tile, and the share of path tiles that are noticeably dirty.
func litter_stats() -> Vector2:
	var total := 0.0
	var tiles := 0
	var dirty := 0
	for i in path.size():
		if path[i] == 1:
			tiles += 1
			total += litter[i]
			if litter[i] > 0.6:
				dirty += 1
	if tiles == 0:
		return Vector2.ZERO
	return Vector2(total / tiles, float(dirty) / tiles)


func remove_path(c: Vector2i) -> void:
	if not in_bounds(c) or path[idx_v(c)] == 0 or c == entrance_cell:
		return
	path[idx_v(c)] = 0
	litter[idx_v(c)] = 0.0
	litter_version += 1
	terrain.mark_cell_dirty(c.x, c.y)
	_refresh_visitor_graph([c])
	paths_changed.emit()


func can_place_track(c: Vector2i) -> bool:
	return is_walkable(c) and path[idx_v(c)] == 0 and track[idx_v(c)] == 0


func add_tracks(cells: Array[Vector2i]) -> void:
	var trees_removed := false
	var any := false
	for c in cells:
		if not can_place_track(c):
			continue
		var i := idx_v(c)
		track[i] = 1
		_cell_fences_changed(c)
		any = true
		if tree[i] == 1:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		terrain.mark_cell_dirty(c.x, c.y)
	if any:
		fences_changed.emit()  # gates may have appeared
	if trees_removed:
		trees_changed.emit()


func remove_track(c: Vector2i) -> void:
	if is_track(c):
		track[idx_v(c)] = 0
		_cell_fences_changed(c)
		terrain.mark_cell_dirty(c.x, c.y)
		fences_changed.emit()


## The loop a tour jeep drives from `start`: follows the track until it dead-ends
## (then returns the same way) or comes back round to the start.
func tour_route(start: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_track(start):
		return out
	var seen := {start: true}
	out.append(start)
	var cur := start
	var last_dir := Vector2i.ZERO
	while true:
		var next := NO_CELL
		var dirs: Array[Vector2i] = [last_dir]
		dirs.append_array(DIRS4)
		for d in dirs:
			if d == Vector2i.ZERO:
				continue
			var o := cur + d
			if is_track(o) and not seen.has(o):
				next = o
				last_dir = d
				break
		if next == NO_CELL:
			break
		seen[next] = true
		out.append(next)
		cur = next
	var closes := out.size() > 3 and absi(cur.x - start.x) + absi(cur.y - start.y) == 1
	if closes:
		out.append(start)
	else:
		for i in range(out.size() - 2, -1, -1):
			out.append(out[i])
	return out


func can_place_tree(c: Vector2i) -> bool:
	return is_walkable(c) and path[idx_v(c)] == 0 and track[idx_v(c)] == 0 and tree[idx_v(c)] == 0


func add_tree(c: Vector2i, notify := true) -> bool:
	if not can_place_tree(c):
		return false
	tree[idx_v(c)] = 1
	_tree_changed(c)
	terrain.mark_cell_dirty(c.x, c.y)
	if notify:
		trees_changed.emit()
	return true


func remove_tree(c: Vector2i) -> void:
	if in_bounds(c) and tree[idx_v(c)] == 1:
		tree[idx_v(c)] = 0
		_tree_changed(c)
		terrain.mark_cell_dirty(c.x, c.y)
		trees_changed.emit()


## Fraction of the land cells within `r` of `c` that hold a tree.
func tree_fraction(c: Vector2i, r: int) -> float:
	var trees := 0
	var land := 0
	for z in range(maxi(0, c.y - r), mini(n, c.y + r + 1)):
		for x in range(maxi(0, c.x - r), mini(n, c.x + r + 1)):
			var i := z * n + x
			if water[i] == 0:
				land += 1
				trees += tree[i]
	return float(trees) / maxf(1.0, land)


func footprint_ok(origin: Vector2i, size: Vector2i) -> bool:
	var lo := INF
	var hi := -INF
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			var c := Vector2i(x, z)
			if not is_walkable(c) or path[idx_v(c)] == 1 or track[idx_v(c)] == 1:
				return false
			var h := terrain.cell_height(c)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return hi - lo < 2.5


## Whether a cell beside the footprint (not diagonal) satisfies `test`.
func _footprint_touches(origin: Vector2i, size: Vector2i, test: Callable) -> bool:
	for z in range(origin.y - 1, origin.y + size.y + 1):
		for x in range(origin.x - 1, origin.x + size.x + 1):
			var inside_x := x >= origin.x and x < origin.x + size.x
			var inside_z := z >= origin.y and z < origin.y + size.y
			if inside_x == inside_z:
				continue
			if test.call(Vector2i(x, z)):
				return true
	return false


func footprint_touches_path(origin: Vector2i, size: Vector2i) -> bool:
	return _footprint_touches(origin, size, is_visitor_cell)


func footprint_touches_track(origin: Vector2i, size: Vector2i) -> bool:
	return _footprint_touches(origin, size, is_track)


func place_building(b: Building) -> void:
	var cells := b.cells()
	var trees_removed := false
	for c in cells:
		var i := idx_v(c)
		bld[i] = b
		terrain.mark_cell_dirty(c.x, c.y)
		if tree[i] == 1:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
	_refresh_dino_graph(cells)
	_refresh_visitor_graph(cells)
	if trees_removed:
		trees_changed.emit()


func remove_building(b: Building) -> void:
	var cells := b.cells()
	for c in cells:
		if bld[idx_v(c)] == b:
			bld[idx_v(c)] = null
			terrain.mark_cell_dirty(c.x, c.y)
	_refresh_dino_graph(cells)
	_refresh_visitor_graph(cells)


## Free cells next to a building's footprint, not separated from it by a fence.
## kind: "visitor" (path cells), "dino" (walkable cells) or "track".
func access_cells(b: Building, kind: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in b.cells():
		for d in DIRS4:
			var o := c + d
			if not in_bounds(o) or bld[idx_v(o)] == b or out.has(o):
				continue
			if fence_between(c, o) > 0.0:
				continue
			match kind:
				"visitor":
					if is_visitor_cell(o):
						out.append(o)
				"track":
					if is_track(o):
						out.append(o)
				_:
					if is_walkable(o):
						out.append(o)
	return out


## Visitors standing next to a viewing platform get a better view.
func viewing_bonus(c: Vector2i) -> float:
	for d in DIRS4:
		var b := building_at(c + d)
		if b != null and b.data.get("kind", "") == "viewing":
			return 2.0
	return 1.0


# --- Regions -----------------------------------------------------------------

func region_of(c: Vector2i) -> int:
	if not in_bounds(c):
		return -1
	ensure_regions()
	return region[idx_v(c)]


func region_size(r: int) -> int:
	var cells: PackedInt32Array = region_cells.get(r, PackedInt32Array())
	return cells.size()


func is_region_public(r: int) -> bool:
	return region_public.get(r, false)


## Recomputes the connected areas dinosaurs can roam, if anything changed.
## A region is "public" if it contains a path cell visitors can reach from
## the entrance: any dinosaur in such a region is loose among the guests.
func ensure_regions() -> void:
	if not _regions_dirty:
		return
	_regions_dirty = false
	var nn := n * n
	var n1 := n + 1
	var reach := PackedByteArray()
	reach.resize(nn)
	for i: int in _visitor_reachable():
		reach[i] = 1
	# Plain array work throughout: this floods the whole map.
	var walk := PackedByteArray()
	walk.resize(nn)
	for i in nn:
		walk[i] = 1 if water[i] == 0 and bld[i] == null else 0
	region.fill(-1)
	region_cells.clear()
	region_public.clear()
	region_shore.clear()
	var next_id := 0
	var queue := PackedInt32Array()
	queue.resize(nn)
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
			if reach[i] == 1:
				public = true
			var near_water := false
			# East, west, south, north: step if open, note unfenced water.
			if x < n - 1 and fence_v[z * n1 + x + 1] <= 0.0:
				if walk[i + 1] == 1:
					if region[i + 1] == -1:
						region[i + 1] = rid
						queue[tail] = i + 1
						tail += 1
				elif water[i + 1] == 1:
					near_water = true
			if x > 0 and fence_v[z * n1 + x] <= 0.0:
				if walk[i - 1] == 1:
					if region[i - 1] == -1:
						region[i - 1] = rid
						queue[tail] = i - 1
						tail += 1
				elif water[i - 1] == 1:
					near_water = true
			if z < n - 1 and fence_h[(z + 1) * n + x] <= 0.0:
				if walk[i + n] == 1:
					if region[i + n] == -1:
						region[i + n] = rid
						queue[tail] = i + n
						tail += 1
				elif water[i + n] == 1:
					near_water = true
			if z > 0 and fence_h[z * n + x] <= 0.0:
				if walk[i - n] == 1:
					if region[i - n] == -1:
						region[i - n] = rid
						queue[tail] = i - n
						tail += 1
				elif water[i - n] == 1:
					near_water = true
			if near_water:
				shore.append(i)
		region_cells[rid] = queue.slice(0, tail)
		region_public[rid] = public
		region_shore[rid] = shore


func _visitor_reachable() -> Dictionary:
	var out := {}
	if not in_bounds(entrance_cell):
		return out
	var start := idx_v(entrance_cell)
	if not visitor_graph.has_point(start):
		return out
	var stack: Array[int] = [start]
	out[start] = true
	while not stack.is_empty():
		var i: int = stack.pop_back()
		for j in visitor_graph.get_point_connections(i):
			if not out.has(j):
				out[j] = true
				stack.append(j)
	return out


# --- Terrain hooks -----------------------------------------------------------

func _on_heights_changed(rect: Rect2i) -> void:
	var changed: Array[Vector2i] = []
	var trees_removed := false
	var paths_removed := false
	for z in range(maxi(0, rect.position.y), mini(n, rect.end.y)):
		for x in range(maxi(0, rect.position.x), mini(n, rect.end.x)):
			var c := Vector2i(x, z)
			var i := idx_v(c)
			var w := 1 if terrain.cell_height(c) < Game.WATER_LEVEL else 0
			if w == water[i]:
				continue
			water[i] = w
			changed.append(c)
			if w == 1:
				track[i] = 0
				if tree[i] == 1:
					tree[i] = 0
					_tree_changed(c)
					trees_removed = true
				if path[i] == 1 and c != entrance_cell:
					path[i] = 0
					paths_removed = true
	if changed.is_empty():
		return
	_refresh_dino_graph(changed)
	_refresh_visitor_graph(changed)
	if trees_removed:
		trees_changed.emit()
	if paths_removed:
		paths_changed.emit()


func _cell_surface(x: int, z: int) -> int:
	var i := idx(x, z)
	if path[i] == 1:
		return Terrain.SURFACE_PATH
	if track[i] == 1:
		return Terrain.SURFACE_TRACK
	if bld[i] != null:
		return Terrain.SURFACE_WORN
	if tree[i] == 1 and water[i] == 0:
		return Terrain.SURFACE_TREES
	return Terrain.SURFACE_NONE
