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
signal roads_changed

const FENCE_HP := 400.0
## Fence kinds, stored per edge in fence_kind_h / fence_kind_v. A high-security
## fence takes six times the battering (more than even an angry Tyrannosaurus
## manages before it gives up), and only it keeps the largest animals
## (species with "security": 1) in.
const FENCE_BASIC := 0
const FENCE_HIGH := 1
const FENCE_TYPES: Array[Dictionary] = [
	{"name": "Fence", "hp": 400.0, "cost": 60},
	{"name": "High-security fence", "hp": 2400.0, "cost": 180},
]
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
## Service roads. Jeeps, trucks and buses drive fastest on them and keep to
## them where they can. A cell may be both road and path (a crossing).
var road := PackedByteArray()
## Bridges over water: BRIDGE_FOOT carries a path, BRIDGE_ROAD a road; add
## BRIDGE_ALONG_Z if it runs north-south. `deck` is the walking height at the
## middle of the cell. Dinosaurs never use bridge cells (they are water), so a
## footbridge across an enclosure's lake is a safe walkway.
var bridge := PackedByteArray()
var deck := PackedFloat32Array()
var tree := PackedByteArray()
## Rocks set down as scenery: 0 = none, else Rocks.code(shape, size). Looks only.
var rock := PackedByteArray()
var water := PackedByteArray()
## Litter on path cells, 0 (clean) upwards; guests drop it, cleaners sweep it.
var litter := PackedFloat32Array()
var litter_version := 0
var bld: Array = []                 # Building or null, per cell
var fence_h := PackedFloat32Array() # fence health on dir-0 edges, index z*n + x
var fence_v := PackedFloat32Array() # fence health on dir-1 edges, index z*(n+1) + x
var fence_kind_h := PackedByteArray() # FENCE_BASIC / FENCE_HIGH, same indexing as fence_h
var fence_kind_v := PackedByteArray()
var broken := {}                    # edge -> fence kind: destroyed by dinosaurs or storms, awaiting repair
var damaged := {}                   # edges standing but below full health
## The gates where guests arrive and leave: the main entrance's, and the
## second entrance's (NO_CELL until one is built). See gates().
var entrance_cell := NO_CELL
var entrance2_cell := NO_CELL
var _open_gates: Array[Vector2i] = []
var _open_key := Vector3i(-1, 0, 0)

var dino_graph := AStar2D.new()
var visitor_graph := AStar2D.new()
var vehicle_grid := AStarGrid2D.new()   # jeeps: blocked by water and buildings only
## Driving across open country costs this many times a road cell when vehicles plan routes.
const OFFROAD_WEIGHT := 12.0
const BRIDGE_FOOT := 1
const BRIDGE_ROAD := 2
const BRIDGE_ALONG_Z := 4
const BRIDGE_MAX := 60      # water cells in one bridge
## Deck height above the water at the middle of a bridge.
const DECK_CLEARANCE := 1.3
## Bumped whenever a graph changes; movers compare it to re-plan routes.
var graph_version := 0

var region := PackedInt32Array()
var region_cells := {}    # region id -> PackedInt32Array of cell indices
var region_public := {}   # region id -> bool (reachable from the visitor paths)
var region_shore := {}    # region id -> PackedInt32Array of cells next to water
var region_weak := {}
## The biggest region: the open land outside the enclosures.
var region_largest := -1
## Visitor-graph ids of the bus stops' pavement cells. Guests can ride between
## any two, so a path network joined to the entrance only by bus still counts
## as reachable (and its enclosures public).
var bus_links := PackedInt32Array()     # region id -> true if any of its fence is basic (not high-security)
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
	road.resize(nn)
	bridge.resize(nn)
	deck.resize(nn)
	tree.resize(nn)
	rock.resize(nn)
	water.resize(nn)
	litter.resize(nn)
	region.resize(nn)
	bld.resize(nn)
	fence_h.resize((n + 1) * n)
	fence_v.resize(n * (n + 1))
	fence_kind_h.resize((n + 1) * n)
	fence_kind_v.resize(n * (n + 1))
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
	var vis := PackedByteArray()   # 1 where a guest can stand (a path, on land or a footbridge)
	vis.resize(nn)
	for z in n:
		for x in n:
			var i := z * n + x
			var v := z * n1 + x
			var w := 1 if hs[v] + hs[v + 1] + hs[v + n1] + hs[v + n1 + 1] < wl4 else 0
			water[i] = w
			walk[i] = 1 if w == 0 and bld[i] == null else 0
			vis[i] = 1 if path[i] == 1 and bld[i] == null and (w == 0 or bridge[i] & 3 == BRIDGE_FOOT) else 0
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
			vehicle_grid.set_point_solid(Vector2i(x, z), not ok and bridge[i] & 3 != BRIDGE_ROAD)
			if vis[i] == 1:
				visitor_graph.add_point(i, Vector2(x, z))
			if ok and x < n - 1 and walk[i + 1] == 1 and fence_v[z * n1 + x + 1] <= 0.0:
				east[i] = 1
			if ok and z < n - 1 and walk[i + n] == 1 and fence_h[(z + 1) * n + x] <= 0.0:
				south[i] = 1
	for z in n:
		for x in n:
			var i := z * n + x
			if walk[i] == 0 and vis[i] == 0:
				continue
			var e := east[i] == 1
			var so := south[i] == 1
			if e and walk[i] == 1:
				dino_graph.connect_points(i, i + 1)
			if so and walk[i] == 1:
				dino_graph.connect_points(i, i + n)
				# Diagonals need both side routes open (nothing squeezes past a fence corner).
				if e and south[i + 1] == 1 and east[i + n] == 1:
					dino_graph.connect_points(i, i + n + 1)
				if x > 0 and east[i - 1] == 1 and south[i - 1] == 1 and east[i + n - 1] == 1:
					dino_graph.connect_points(i, i + n - 1)
			if vis[i] == 0:
				continue
			if x < n - 1 and vis[i + 1] == 1 and fence_v[z * n1 + x + 1] <= 0.0:
				visitor_graph.connect_points(i, i + 1)
			if z < n - 1 and vis[i + n] == 1 and fence_h[(z + 1) * n + x] <= 0.0:
				visitor_graph.connect_points(i, i + n)
	# Vehicles: open country is costly to drive, roads cheap.
	vehicle_grid.fill_weight_scale_region(Rect2i(0, 0, n, n), OFFROAD_WEIGHT)
	for i in nn:
		if road[i] == 1:
			vehicle_grid.set_point_weight_scale(Vector2i(i % n, i / n), 1.0)
	damaged.clear()
	for e in all_fence_edges():
		if edge_hp(e) < edge_max_hp(e):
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
		broken_list.append([e.x, e.y, e.z, int(broken[e])])
	return {
		"path": Marshalls.raw_to_base64(path),
		"track": Marshalls.raw_to_base64(track),
		"road": Marshalls.raw_to_base64(road),
		"bridge": Marshalls.raw_to_base64(bridge),
		"deck": Marshalls.raw_to_base64(deck.to_byte_array()),
		"tree": Marshalls.raw_to_base64(tree),
		"rock": Marshalls.raw_to_base64(rock),
		"fence_h": Marshalls.raw_to_base64(fence_h.to_byte_array()),
		"fence_v": Marshalls.raw_to_base64(fence_v.to_byte_array()),
		"fence_kind_h": Marshalls.raw_to_base64(fence_kind_h),
		"fence_kind_v": Marshalls.raw_to_base64(fence_kind_v),
		"entrance": [entrance_cell.x, entrance_cell.y],
		"entrance2": [entrance2_cell.x, entrance2_cell.y],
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
	var rd := Marshalls.base64_to_raw(d.get("road", ""))
	if rd.size() == nn:
		road = rd
	var br := Marshalls.base64_to_raw(d.get("bridge", ""))
	var dk := Marshalls.base64_to_raw(d.get("deck", "")).to_float32_array()
	if br.size() == nn and dk.size() == nn:
		bridge = br
		deck = dk
	if tr.size() == nn:
		tree = tr
	var rk := Marshalls.base64_to_raw(d.get("rock", ""))
	if rk.size() == nn:
		rock = rk
	if fh.size() == fence_h.size():
		fence_h = fh
	if fv.size() == fence_v.size():
		fence_v = fv
	var kh := Marshalls.base64_to_raw(d.get("fence_kind_h", ""))
	var kv := Marshalls.base64_to_raw(d.get("fence_kind_v", ""))
	if kh.size() == fence_kind_h.size():
		fence_kind_h = kh
	if kv.size() == fence_kind_v.size():
		fence_kind_v = kv
	var lt := Marshalls.base64_to_raw(d.get("litter", "")).to_float32_array()
	if lt.size() == nn:
		litter = lt
	var e: Array = d.get("entrance", [-1, -1])
	entrance_cell = Vector2i(int(e[0]), int(e[1]))
	var e2: Array = d.get("entrance2", [-1, -1])
	entrance2_cell = Vector2i(int(e2[0]), int(e2[1]))
	broken.clear()
	for b: Array in d.get("broken", []):
		broken[Vector3i(int(b[0]), int(b[1]), int(b[2]))] = int(b[3]) if b.size() > 3 else FENCE_BASIC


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
	return Vector3(x, ground_y(x, z), z)


## Height of what people and vehicles stand on: a bridge deck, else the ground.
## Along a bridge the deck slopes smoothly from cell to cell and to the banks.
func ground_y(x: float, z: float) -> float:
	var cx := floori(x / Game.CELL)
	var cz := floori(z / Game.CELL)
	if cx < 0 or cz < 0 or cx >= n or cz >= n:
		return terrain.height_at(x, z)
	var i := cz * n + cx
	var b := bridge[i]
	if b == 0:
		return terrain.height_at(x, z)
	# Offset from the middle of the cell along the bridge, -0.5..0.5 cells.
	var along_z := b & BRIDGE_ALONG_Z != 0
	var f := (z / Game.CELL - cz - 0.5) if along_z else (x / Game.CELL - cx - 0.5)
	var step := Vector2i(0, 1 if f >= 0.0 else -1) if along_z else Vector2i(1 if f >= 0.0 else -1, 0)
	var o := Vector2i(cx, cz) + step
	if in_bounds(o) and bridge[o.y * n + o.x] != 0:
		# Halfway to the next cell's deck at the shared edge.
		return lerpf(deck[i], deck[o.y * n + o.x], absf(f))
	# The last cell meets the bank at the ground's height on the shared edge.
	return lerpf(deck[i], _bank_edge_y(Vector2i(cx, cz), step), absf(f) * 2.0)


## Ground height (at least the water) in the middle of the edge between
## bridge cell `c` and the bank beyond it in direction `step`.
func _bank_edge_y(c: Vector2i, step: Vector2i) -> float:
	var e := (Vector2(c) + Vector2(0.5, 0.5) + Vector2(step) * 0.5) * Game.CELL
	return maxf(terrain.height_at(e.x, e.y), Game.WATER_LEVEL)


func is_bridge(c: Vector2i) -> bool:
	return in_bounds(c) and bridge[idx_v(c)] != 0


## The cells of a straight bridge from bank cell `a` to bank cell `b`, or why
## it can't be built. Returns {"cells": [...], "problem": ""}.
func bridge_plan(a: Vector2i, b: Vector2i, kind: int) -> Dictionary:
	var out := {"cells": [] as Array[Vector2i], "problem": ""}
	# Straighten to the longer axis.
	if absi(b.x - a.x) >= absi(b.y - a.y):
		b.y = a.y
	else:
		b.x = a.x
	var d := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	if d == Vector2i.ZERO:
		out["problem"] = "Drag from one bank across the water to the other."
		return out
	if not in_bounds(a) or not in_bounds(b) or is_water(a) or is_water(b):
		out["problem"] = "A bridge must start and end on dry land."
		return out
	var c := a + d
	var cells: Array[Vector2i] = []
	while c != b:
		if not is_water(c):
			out["problem"] = "Only open water between the two banks."
			return out
		if bridge[idx_v(c)] != 0 or building_at(c) != null:
			out["problem"] = "Something is already there."
			return out
		cells.append(c)
		c += d
	if cells.is_empty():
		out["problem"] = "Drag from one bank across the water to the other."
	elif cells.size() > BRIDGE_MAX:
		out["problem"] = "Too long: at most %d cells of water." % BRIDGE_MAX
	out["cells"] = cells
	return out


## Builds a bridge over `cells` (water, in a straight line between two banks).
func add_bridge(cells: Array[Vector2i], kind: int) -> void:
	if cells.is_empty():
		return
	var along_z := cells.size() > 1 and cells[1].x == cells[0].x
	if cells.size() == 1:
		# A one-cell bridge: run it the way the banks lie.
		along_z = not is_water(cells[0] + Vector2i(0, 1)) and not is_water(cells[0] - Vector2i(0, 1))
	var step := Vector2i(0, 1) if along_z else Vector2i(1, 0)
	if cells.size() > 1 and cells[1] - cells[0] != step:
		step = -step
	var bank_a := cells[0] - step
	var bank_b := cells[cells.size() - 1] + step
	var ha := _bank_edge_y(cells[0], -step)
	var hb := _bank_edge_y(cells[cells.size() - 1], step)
	var top := maxf(maxf(ha, hb), Game.WATER_LEVEL + DECK_CLEARANCE)
	var count := cells.size()
	for k in count:
		var c := cells[k]
		var i := idx_v(c)
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
		# Rise from each bank half a metre a cell, level across the middle.
		var t := (k + 1.0) / (count + 1.0)
		var h := minf(top, minf(ha + (k + 1) * 0.5, hb + (count - k) * 0.5))
		h = maxf(h, lerpf(ha, hb, t))
		bridge[i] = kind | (BRIDGE_ALONG_Z if along_z else 0)
		deck[i] = h
		if kind == BRIDGE_FOOT:
			path[i] = 1
		else:
			road[i] = 1
		_cell_fences_changed(c)
		terrain.mark_cell_dirty(c.x, c.y)
	var bank_cells: Array[Vector2i] = [bank_a, bank_b]
	if kind == BRIDGE_FOOT:
		var ends: Array[Vector2i] = []
		for c in bank_cells:
			if can_place_path(c):
				ends.append(c)
		if not ends.is_empty():
			add_paths(ends)
	else:
		add_roads(bank_cells)
	_bridge_graphs(cells)
	paths_changed.emit()
	roads_changed.emit()
	fences_changed.emit()


## All cells of the bridge that `c` is part of.
func bridge_cells(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_bridge(c):
		return out
	var step := Vector2i(0, 1) if bridge[idx_v(c)] & BRIDGE_ALONG_Z != 0 else Vector2i(1, 0)
	var s := c
	while is_bridge(s - step):
		s -= step
	while is_bridge(s):
		out.append(s)
		s += step
	return out


## Takes down the whole bridge that `c` is part of. Returns how many cells it had.
func remove_bridge(c: Vector2i) -> int:
	var cells := bridge_cells(c)
	for b in cells:
		var i := idx_v(b)
		bridge[i] = 0
		deck[i] = 0.0
		path[i] = 0
		road[i] = 0
		_cell_fences_changed(b)
		terrain.mark_cell_dirty(b.x, b.y)
	if not cells.is_empty():
		_bridge_graphs(cells)
		paths_changed.emit()
		roads_changed.emit()
		fences_changed.emit()
	return cells.size()


func is_water(c: Vector2i) -> bool:
	return in_bounds(c) and water[idx_v(c)] == 1


func is_track(c: Vector2i) -> bool:
	return in_bounds(c) and track[idx_v(c)] == 1


func is_road(c: Vector2i) -> bool:
	return in_bounds(c) and road[idx_v(c)] == 1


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
	return path[i] == 1 and bld[i] == null and (water[i] == 0 or bridge[i] & 3 == BRIDGE_FOOT)


func is_vertex_locked(x: int, z: int) -> bool:
	for dz in range(-1, 1):
		for dx in range(-1, 1):
			var c := Vector2i(x + dx, z + dz)
			if in_bounds(c) and (bld[idx_v(c)] != null or bridge[idx_v(c)] != 0):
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


## FENCE_BASIC or FENCE_HIGH (meaningless where there is no fence).
func edge_kind(e: Vector3i) -> int:
	if not edge_valid(e):
		return FENCE_BASIC
	return fence_kind_h[e.y * n + e.x] if e.z == 0 else fence_kind_v[e.y * (n + 1) + e.x]


## Full health of the fence on an edge.
func edge_max_hp(e: Vector3i) -> float:
	return float(FENCE_TYPES[edge_kind(e)]["hp"])


func _set_edge_kind(e: Vector3i, kind: int) -> void:
	if e.z == 0:
		fence_kind_h[e.y * n + e.x] = kind
	else:
		fence_kind_v[e.y * (n + 1) + e.x] = kind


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
	return Vector3(x, maxf(ground_y(x, z), Game.WATER_LEVEL), z)


## The four edges around a cell.
func cell_edges(c: Vector2i) -> Array[Vector3i]:
	return [Vector3i(c.x, c.y, 0), Vector3i(c.x, c.y + 1, 0), Vector3i(c.x, c.y, 1), Vector3i(c.x + 1, c.y, 1)]


## A fence section the safari track or a road passes through is drawn as a gate.
func is_gate(e: Vector3i) -> bool:
	var cs := edge_cells(e)
	return (is_track(cs[0]) and is_track(cs[1])) or (is_road(cs[0]) and is_road(cs[1]))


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
	# Fences may stand in water (posts down to the bed, rails above the
	# surface), but not across a bridge deck.
	return not (is_bridge(cs[0]) or is_bridge(cs[1]))


func add_fences(edges: Array[Vector3i], kind := FENCE_BASIC) -> void:
	var touched: Array[Vector2i] = []
	for e in edges:
		if can_place_fence(e):
			_set_edge_kind(e, kind)
			_set_edge_hp(e, float(FENCE_TYPES[kind]["hp"]))
			_fence_changed(e)
			broken.erase(e)
			touched.append_array(edge_cells(e))
	_after_fence_change(touched)


## Whether a fence section is ordinary and so needs upgrading: standing, or
## destroyed and waiting to be rebuilt as it was.
func needs_upgrade(e: Vector3i) -> bool:
	if edge_hp(e) > 0.0:
		return edge_kind(e) != FENCE_HIGH
	return broken.has(e) and int(broken[e]) != FENCE_HIGH


## Turns basic fences into high-security ones, at full health. A destroyed
## basic section will be rebuilt as high-security.
func upgrade_fences(edges: Array[Vector3i]) -> void:
	var any := false
	for e in edges:
		if edge_hp(e) <= 0.0 and broken.has(e) and int(broken[e]) != FENCE_HIGH:
			broken[e] = FENCE_HIGH
			any = true
		elif edge_hp(e) > 0.0 and edge_kind(e) != FENCE_HIGH:
			_set_edge_kind(e, FENCE_HIGH)
			_set_edge_hp(e, float(FENCE_TYPES[FENCE_HIGH]["hp"]))
			damaged.erase(e)
			_fence_changed(e)
			any = true
	if any:
		_regions_dirty = true
		fences_changed.emit()


## Removes a fence. `was_destroyed` marks it for rangers to rebuild.
func remove_fence(e: Vector3i, was_destroyed := false) -> void:
	if edge_hp(e) <= 0.0:
		if not was_destroyed and broken.erase(e):
			_fence_changed(e)
			fences_changed.emit()
		return
	var kind := edge_kind(e)
	_set_edge_hp(e, 0.0)
	_fence_changed(e)
	damaged.erase(e)
	if was_destroyed:
		broken[e] = kind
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
	var full := edge_max_hp(e)
	var before := int(hp / full * 4.0)
	_set_edge_hp(e, hp - amount)
	_fence_changed(e)
	damaged[e] = true
	if int((hp - amount) / full * 4.0) != before:
		fences_changed.emit()  # repaint the damage tint now and then
	return false


## Restores a damaged fence to full health, or rebuilds a destroyed one.
func repair_fence(e: Vector3i) -> void:
	damaged.erase(e)
	if edge_hp(e) > 0.0:
		_set_edge_hp(e, edge_max_hp(e))
		_fence_changed(e)
		fences_changed.emit()
	elif broken.has(e):
		var kind := int(broken[e])
		broken.erase(e)
		if can_place_fence(e):
			_set_edge_kind(e, kind)
			_set_edge_hp(e, float(FENCE_TYPES[kind]["hp"]))
			_fence_changed(e)
			_after_fence_change(edge_cells(e))


## Whether there is a fence on an edge, standing or destroyed and awaiting repair.
func has_fence(e: Vector3i) -> bool:
	return edge_hp(e) > 0.0 or broken.has(e)


## The whole fence a section belongs to: every section joined to it end to
## end (destroyed ones included), up to `limit` sections.
func fence_run(e: Vector3i, limit := 20000) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if not has_fence(e):
		return out
	var seen := {e: true}
	var stack: Array[Vector3i] = [e]
	while not stack.is_empty() and out.size() < limit:
		var cur: Vector3i = stack.pop_back()
		out.append(cur)
		for v in edge_vertices(cur):
			for o: Vector3i in [Vector3i(v.x - 1, v.y, 0), Vector3i(v.x, v.y, 0), Vector3i(v.x, v.y - 1, 1), Vector3i(v.x, v.y, 1)]:
				if not seen.has(o) and edge_valid(o) and has_fence(o):
					seen[o] = true
					stack.append(o)
	return out


## Whether a region is an exhibit: an area fenced off from the open land
## (not the biggest region) that guests cannot walk into.
func is_exhibit(r: int) -> bool:
	ensure_regions()
	return r >= 0 and r != region_largest and region_cells.has(r) and not is_region_public(r)


## The standing fence sections round a region: each separates one of its
## cells from a cell outside it. A section dividing two exhibits is in both.
func region_fence(r: int) -> Array[Vector3i]:
	ensure_regions()
	var out: Array[Vector3i] = []
	var seen := {}
	var cells: PackedInt32Array = region_cells.get(r, PackedInt32Array())
	for i in cells:
		var c := Vector2i(i % n, i / n)
		for e in cell_edges(c):
			if seen.has(e) or edge_hp(e) <= 0.0:
				continue
			seen[e] = true
			var cs := edge_cells(e)
			var other := cs[1] if cs[0] == c else cs[0]
			if region_of(other) != r:
				out.append(e)
	# Sections in water or against a building (no ground an animal could
	# stand on) that carry the fence on, across a pond, out into a lake or
	# past a feeding station: any joined end to end through sections blocked
	# on both sides, and those straight on along a line blocked on one side.
	# So a divider is whole in both exhibits' fences even where it runs
	# through a pond, but a neighbour's fence along the same shore is not
	# taken in.
	var stack: Array[Vector3i] = out.duplicate()
	while not stack.is_empty():
		var cur: Vector3i = stack.pop_back()
		for v in edge_vertices(cur):
			for o: Vector3i in [Vector3i(v.x - 1, v.y, 0), Vector3i(v.x, v.y, 0), Vector3i(v.x, v.y - 1, 1), Vector3i(v.x, v.y, 1)]:
				if seen.has(o) or not edge_valid(o) or edge_hp(o) <= 0.0:
					continue
				var oc := edge_cells(o)
				var wet := int(not _roams(oc[0])) + int(not _roams(oc[1]))
				var straight := o.z == cur.z and (o.y == cur.y if o.z == 0 else o.x == cur.x)
				if wet == 2 or (wet == 1 and straight):
					seen[o] = true
					out.append(o)
					stack.append(o)
	return out


## Whether an animal could stand on a cell (land with no building).
func _roams(c: Vector2i) -> bool:
	return in_bounds(c) and not is_water(c) and building_at(c) == null


## The dinosaurs living in a region.
func region_dinosaurs(r: int) -> Array[Dinosaur]:
	var out: Array[Dinosaur] = []
	for d in Game.dinosaurs:
		if not d.dead and not d.carried and region_of(world_to_cell(d.position)) == r:
			out.append(d)
	return out


## "Triceratops exhibit", "Stegosaurus and Edmontosaurus exhibit", "Empty exhibit".
func exhibit_name(r: int) -> String:
	var names: Array[String] = []
	for d in region_dinosaurs(r):
		var s := String(d.data["name"])
		if not names.has(s):
			names.append(s)
	if names.is_empty():
		return "Empty exhibit"
	if names.size() > 2:
		return "Mixed exhibit (%s)" % ", ".join(names)
	return "%s exhibit" % " and ".join(names)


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
			vehicle_grid.set_point_solid(c, not is_drivable(c))
	graph_version += 1
	_regions_dirty = true


## Jeeps, trucks and buses can be here: open land, or a road bridge.
func is_drivable(c: Vector2i) -> bool:
	return is_walkable(c) or (in_bounds(c) and bridge[idx_v(c)] & 3 == BRIDGE_ROAD)


## Graph updates after a bridge goes up or comes down.
func _bridge_graphs(cells: Array[Vector2i]) -> void:
	var touched: Array[Vector2i] = cells.duplicate()
	if not cells.is_empty():
		var step := cells[cells.size() - 1] - cells[0]
		step = Vector2i(signi(step.x), signi(step.y))
		if step == Vector2i.ZERO:
			step = Vector2i(0, 1) if bridge[idx_v(cells[0])] & BRIDGE_ALONG_Z != 0 else Vector2i(1, 0)
		touched.append(cells[0] - step)
		touched.append(cells[cells.size() - 1] + step)
	for c in touched:
		if in_bounds(c):
			vehicle_grid.set_point_solid(c, not is_drivable(c))
			vehicle_grid.set_point_weight_scale(c, 1.0 if is_road(c) else OFFROAD_WEIGHT)
	_refresh_visitor_graph(touched)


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
	if not is_drivable(from):
		from = nearest_walkable(from)
	if not is_drivable(to):
		to = nearest_walkable(to)
	if from == NO_CELL or to == NO_CELL:
		return out
	for c in vehicle_grid.get_id_path(from, to):
		out.append(cell_center(c))
	return out


# --- Paths, tour track, trees, buildings ---------------------------------------

func can_place_path(c: Vector2i) -> bool:
	return in_bounds(c) and not is_water(c) and building_at(c) == null and path[idx_v(c)] == 0 and track[idx_v(c)] == 0


## Roads go on dry, open ground; over a path they make a crossing.
func can_place_road(c: Vector2i) -> bool:
	return in_bounds(c) and not is_water(c) and building_at(c) == null and road[idx_v(c)] == 0 and track[idx_v(c)] == 0


func add_roads(cells: Array[Vector2i]) -> void:
	var placed: Array[Vector2i] = []
	var trees_removed := false
	for c in cells:
		if not can_place_road(c):
			continue
		var i := idx_v(c)
		road[i] = 1
		vehicle_grid.set_point_weight_scale(c, 1.0)
		_cell_fences_changed(c)
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
		if tree[i] == 1:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		placed.append(c)
		_road_marks_dirty(c)
	if placed.is_empty():
		return
	graph_version += 1
	fences_changed.emit()  # gates may have appeared
	roads_changed.emit()
	if trees_removed:
		trees_changed.emit()


## Road markings depend on the road cells up to two away (Terrain._lane_marks).
func _road_marks_dirty(c: Vector2i) -> void:
	for d: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		terrain.mark_cell_dirty(clampi(c.x + d.x, 0, n - 1), clampi(c.y + d.y, 0, n - 1))


## Makes single-width roads two lanes (old parks: roads used to be one cell
## wide; a two-lane road is three). Each straight stretch grows a cell on
## both sides where the ground is free, cell by cell; a side hemmed in by a
## building, water, a path, track or a fence running alongside stays as it
## is, so a stretch may come out two cells wide, or stay single. Lone free
## cells are left (a lane one cell long is no use). Returns the cells added.
func widen_roads() -> int:
	var add: Array[Vector2i] = []
	var taken := {}
	for axis in 2:
		var along := Vector2i(1, 0) if axis == 0 else Vector2i(0, 1)
		var across := Vector2i(0, 1) if axis == 0 else Vector2i(1, 0)
		for z in n:
			for x in n:
				var c := Vector2i(x, z)
				if not _single_lane(c, along, across) or _single_lane(c - along, along, across):
					continue
				var run: Array[Vector2i] = []
				while _single_lane(c, along, across):
					run.append(c)
					c += along
				if run.size() < 2:
					continue
				for side: Vector2i in [across, -across]:
					var piece: Array[Vector2i] = []
					for k in run.size() + 1:
						if k < run.size() and _lane_free(run[k], run[k] + side) and not taken.has(run[k] + side):
							piece.append(run[k])
							continue
						if piece.size() >= 2:
							for r in piece:
								taken[r + side] = true
								add.append(r + side)
						piece.clear()
	# Corners and junctions: fill the notches where widened legs meet.
	for c: Vector2i in taken.keys():
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var t := c + d
			if taken.has(t) or not in_bounds(t) or not can_place_road(t) or path[idx_v(t)] == 1 or bridge[idx_v(t)] != 0:
				continue
			for e: Vector2i in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:
				if (is_road(t + e) or taken.has(t + e)) and is_road(c + e) and fence_between(c, t) <= 0.0 and fence_between(t, t + e) <= 0.0:
					taken[t] = true
					add.append(t)
					break
	add_roads(add)
	return add.size()


## A road cell with no road on either side of it across the way it runs.
func _single_lane(c: Vector2i, along: Vector2i, across: Vector2i) -> bool:
	return is_road(c) and not is_road(c + across) and not is_road(c - across) and (is_road(c + along) or is_road(c - along)) and bridge[idx_v(c)] == 0


## Whether `t`, beside road cell `c`, can become its second lane.
func _lane_free(c: Vector2i, t: Vector2i) -> bool:
	return in_bounds(t) and can_place_road(t) and path[idx_v(t)] == 0 and bridge[idx_v(t)] == 0 and fence_between(c, t) <= 0.0


func remove_road(c: Vector2i) -> void:
	if not is_road(c):
		return
	road[idx_v(c)] = 0
	vehicle_grid.set_point_weight_scale(c, OFFROAD_WEIGHT)
	_cell_fences_changed(c)
	_road_marks_dirty(c)
	graph_version += 1
	fences_changed.emit()
	roads_changed.emit()


func add_paths(cells: Array[Vector2i]) -> void:
	var placed: Array[Vector2i] = []
	var trees_removed := false
	for c in cells:
		if not can_place_path(c):
			continue
		var i := idx_v(c)
		path[i] = 1
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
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


## The gates built (main first), each in bounds.
func gates() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in [entrance_cell, entrance2_cell]:
		if in_bounds(c):
			out.append(c)
	return out


## Gate `slot` (0 the main entrance, 1 the second), NO_CELL if not built.
func gate(slot: int) -> Vector2i:
	return entrance2_cell if slot == 1 else entrance_cell


func is_entrance_gate(c: Vector2i) -> bool:
	return in_bounds(c) and (c == entrance_cell or c == entrance2_cell)


## Gates guests can come in by now: the main gate once it is on the guest
## path graph, the second gate once a path joins it to the main gate (so no
## guests arrive into a stretch of path that leads nowhere). Kept until the
## graph changes (ParkSim asks every frame).
func open_gates() -> Array[Vector2i]:
	var key := Vector3i(graph_version, entrance_cell.x * 4096 + entrance_cell.y, entrance2_cell.x * 4096 + entrance2_cell.y)
	if key == _open_key:
		return _open_gates.duplicate()
	_open_key = key
	_open_gates.clear()
	var main_ok := in_bounds(entrance_cell) and visitor_graph.has_point(idx_v(entrance_cell))
	if main_ok:
		_open_gates.append(entrance_cell)
		if in_bounds(entrance2_cell) and visitor_graph.has_point(idx_v(entrance2_cell)) \
				and not visitor_graph.get_id_path(idx_v(entrance_cell), idx_v(entrance2_cell)).is_empty():
			_open_gates.append(entrance2_cell)
	return _open_gates.duplicate()


## The gate nearest `p` in a straight line (NO_CELL if none).
func nearest_gate(p: Vector3) -> Vector2i:
	var best := NO_CELL
	var best_d := INF
	for c in gates():
		var dist := cell_center(c).distance_squared_to(p)
		if dist < best_d:
			best_d = dist
			best = c
	return best


## Makes `c` the cell where guests enter and leave by entrance `slot`
## (0 main, 1 second; NO_CELL takes the gate away), laying a path there.
func set_entrance(c: Vector2i, slot := 0) -> void:
	if slot == 1:
		entrance2_cell = c
	else:
		entrance_cell = c
	if not in_bounds(c):
		graph_version += 1
		_regions_dirty = true
		return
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
	if not in_bounds(c) or path[idx_v(c)] == 0 or is_entrance_gate(c):
		return
	path[idx_v(c)] = 0
	litter[idx_v(c)] = 0.0
	litter_version += 1
	terrain.mark_cell_dirty(c.x, c.y)
	_refresh_visitor_graph([c])
	paths_changed.emit()


func can_place_track(c: Vector2i) -> bool:
	return is_walkable(c) and path[idx_v(c)] == 0 and track[idx_v(c)] == 0 and road[idx_v(c)] == 0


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
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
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
	return is_walkable(c) and path[idx_v(c)] == 0 and track[idx_v(c)] == 0 and road[idx_v(c)] == 0 and tree[idx_v(c)] == 0 and rock[idx_v(c)] == 0


## Rocks go on open ground or in water, one to a cell.
func can_place_rock(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var i := idx_v(c)
	return bld[i] == null and path[i] == 0 and track[i] == 0 and road[i] == 0 and bridge[i] == 0 and tree[i] == 0 and rock[i] == 0


func add_rock(c: Vector2i, shape: int, size: int) -> bool:
	if not can_place_rock(c):
		return false
	rock[idx_v(c)] = Rocks.code(shape, size)
	_tree_changed(c)
	return true


func remove_rock(c: Vector2i) -> void:
	if in_bounds(c) and rock[idx_v(c)] != 0:
		rock[idx_v(c)] = 0
		_tree_changed(c)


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
			if not is_walkable(c) or path[idx_v(c)] == 1 or track[idx_v(c)] == 1 or road[idx_v(c)] == 1:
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


func footprint_touches_road(origin: Vector2i, size: Vector2i) -> bool:
	return _footprint_touches(origin, size, is_road)


func place_building(b: Building) -> void:
	var cells := b.cells()
	var trees_removed := false
	for c in cells:
		var i := idx_v(c)
		bld[i] = b
		terrain.mark_cell_dirty(c.x, c.y)
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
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
				"road":
					if is_road(o) and is_walkable(o):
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


## Whether a region is fenced (partly) with basic fence, which the largest animals break.
func is_region_weak(r: int) -> bool:
	ensure_regions()
	return region_weak.get(r, false)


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
	region_weak.clear()
	region_largest = -1
	var largest_size := 0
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
		var weak := false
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
				elif fence_kind_v[z * n1 + x + 1] == FENCE_BASIC:
					weak = true
			if x > 0:
				if fence_v[z * n1 + x] <= 0.0:
					if walk[i - 1] == 1:
						if region[i - 1] == -1:
							region[i - 1] = rid
							queue[tail] = i - 1
							tail += 1
					elif water[i - 1] == 1:
						near_water = true
				elif fence_kind_v[z * n1 + x] == FENCE_BASIC:
					weak = true
			if z < n - 1:
				if fence_h[(z + 1) * n + x] <= 0.0:
					if walk[i + n] == 1:
						if region[i + n] == -1:
							region[i + n] = rid
							queue[tail] = i + n
							tail += 1
					elif water[i + n] == 1:
						near_water = true
				elif fence_kind_h[(z + 1) * n + x] == FENCE_BASIC:
					weak = true
			if z > 0:
				if fence_h[z * n + x] <= 0.0:
					if walk[i - n] == 1:
						if region[i - n] == -1:
							region[i - n] = rid
							queue[tail] = i - n
							tail += 1
					elif water[i - n] == 1:
						near_water = true
				elif fence_kind_h[z * n + x] == FENCE_BASIC:
					weak = true
			if near_water:
				shore.append(i)
		region_cells[rid] = queue.slice(0, tail)
		if tail > largest_size:
			largest_size = tail
			region_largest = rid
		region_public[rid] = public
		region_shore[rid] = shore
		if weak:
			region_weak[rid] = true


func _visitor_reachable() -> Dictionary:
	var out := {}
	var stack: Array[int] = []
	for g in gates():
		var start := idx_v(g)
		if visitor_graph.has_point(start) and not out.has(start):
			out[start] = true
			stack.append(start)
	var rode := false
	while not stack.is_empty():
		var i: int = stack.pop_back()
		var next: Array = Array(visitor_graph.get_point_connections(i))
		if not rode and bus_links.has(i):
			rode = true
			next.append_array(Array(bus_links))
		for j: int in next:
			if not out.has(j) and visitor_graph.has_point(j):
				out[j] = true
				stack.append(j)
	return out


## Called by Staff when the bus network changes.
func set_bus_links(links: PackedInt32Array) -> void:
	if links == bus_links:
		return
	bus_links = links
	_regions_dirty = true
	graph_version += 1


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
			if w == 1 and bridge[i] != 0:
				continue
			if w == 1:
				track[i] = 0
				road[i] = 0
				if tree[i] == 1:
					tree[i] = 0
					_tree_changed(c)
					trees_removed = true
				if path[i] == 1 and not is_entrance_gate(c):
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
	if bridge[i] != 0:
		return Terrain.SURFACE_BRIDGE
	if road[i] == 1:
		return Terrain.SURFACE_CROSSING if path[i] == 1 else Terrain.SURFACE_ROAD
	if path[i] == 1:
		return Terrain.SURFACE_PATH
	if track[i] == 1:
		return Terrain.SURFACE_TRACK
	if bld[i] != null:
		return Terrain.SURFACE_WORN
	if tree[i] == 1 and water[i] == 0:
		return Terrain.SURFACE_TREES
	return Terrain.SURFACE_NONE
