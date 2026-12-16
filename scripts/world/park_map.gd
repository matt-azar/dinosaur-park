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
## What counts as a fence to a body (`body_fence`, map.zig `BODY_...`).
const BODY_ALL := 0
const BODY_GATES := 1
const BODY_OPEN := 2
const BODY_FENCES := 3   # mask, also both bits set for no fences (walls only)
## Added to one of those: the buildings' outlines count as walls too (every
## vehicle's body; `body_walls` leaves a box of cells open).
const BODY_WALLS := 4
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
## The line the tour jeeps follow (`tour_route`). Track is two cells wide:
## each cell of the line has the three cells to its east and south as its
## other half, so the middle of the track is a meter east and south of the
## line (`track_wide`, `track_point`). Old parks' track is its own line.
var track_mid := PackedByteArray()
## Service roads. Jeeps, trucks and buses drive fastest on them and keep to
## them where they can. A cell may be both road and path (a crossing).
var road := PackedByteArray()
## Bridges over water: BRIDGE_FOOT carries a path, BRIDGE_ROAD a road; add
## BRIDGE_ALONG_Z if it runs north-south. `deck` is the walking height at the
## middle of the cell. Dinosaurs never use bridge cells (they are water), so a
## footbridge across an enclosure's lake is a safe walkway. A road bridge is
## as wide as the road: four cells side by side, all part of one bridge.
## BRIDGE_OVER marks a footbridge over a road, on dry land: its stair cells
## and the road cells it spans (those keep their road; guests are up on the
## deck, `ground_y`, and vehicles pass underneath, `road_y`).
var bridge := PackedByteArray()
## Goes up whenever `bridge` is written: GuestDraw's kernel keeps a copy and
## watches it. Code outside this file that writes `bridge` or `deck` itself
## bumps it afterward, which hands every cell to the library again.
var bridge_rev: int:
	get:
		return _bridge_rev
	set(v):
		_bridge_rev = v
		_push_cells()
var _bridge_rev := 0
var deck := PackedFloat32Array()
var tree := PackedByteArray()
## Rocks set down as scenery: 0 = none, else Rocks.code(shape, size). Looks only.
var rock := PackedByteArray()
## "Employees only" bollards (Matt, 2026-12-12): 1 on a path cell that staff and
## the owner may pass and guests may not. Only counts while the cell is a path
## (`has_bollard`). See docs/concepts/map.md, Bollards.
var bollard := PackedByteArray()
## Bumped when a bollard goes up or comes down: ParkVisuals redraws them.
var bollard_version := 0
var water := PackedByteArray()
## Litter on path cells, 0 (clean) upward; guests drop it, cleaners sweep it.
## Read snapshots only. Use set_litter for a bulk replacement.
var litter: PackedFloat32Array:
	get: return _k.litter()
var litter_version: int:
	get: return _k.litter_version()
var bld: Array = []                 # Building or null, per cell
## 1 where a building stands (`bld[i] != null`): what the library is given.
var built := PackedByteArray()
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

## Where dinosaurs (and stock, and landscapers off the paths) can go is asked
## of the map itself: `dino_path(from_id, to_id)` (the library searches the
## cells as they stand, native/src/route.zig). Until 2026-12-13 this was the
## engine's AStar2D (`dino_graph`) with a point a cell, built on every load
## and relinked on every edit.
var visitor_graph := AStar2D.new()   # guests: paths, but not cells with bollards
## Staff on foot: every path cell, bollards too (`is_staff_cell`).
var staff_graph := AStar2D.new()
## Driving across open country costs this many times a road cell when vehicles plan routes.
const OFFROAD_WEIGHT := 12.0
## And this many times more next to a building, and in a gap one cell wide
## between two (route.zig `BESIDE_BUILT` and `BETWEEN_BUILT`. Matt, 2026-12-15:
## vehicles drove through buildings): a way a cell clear of them, where there
## is room, leaves room for the body, and no vehicle fits a two-meter gap
## (the Grand Garden's footpaths are such gaps).
const BESIDE_BUILT := 2.0
const BETWEEN_BUILT := 2.0
const BRIDGE_FOOT := 1
const BRIDGE_ROAD := 2
## A tour track bridge: two cells wide, like the track.
const BRIDGE_TRACK := 3
const BRIDGE_ALONG_Z := 4
const BRIDGE_OVER := 8
## A footbridge over a road: cells of stairs on each side, the most road cells
## it spans, how high the deck is at its middle and the least room left over
## the road. Two cells of stairs climb OVER_CLEAR in 4 m (it had ramps four
## cells long until 2026-12-09; `restair` shortens old parks' bridges).
const OVER_STAIRS := 2
## How much higher the middle of the span is than its ends.
const OVER_CAMBER := 0.2
const OVER_MAX := 9
const OVER_CLEAR := 3.8
## How many cells a road and a road bridge are wide. Four: each lane is two
## whole cells, and the center line is the edge they share. The dragged cell
## is the south or east cell of that pair (lower z is south, lower x is east),
## so a piece covers offsets -1, 0, 1 and 2 from it (`road_lo`, `road_hi`).
const ROAD_WIDTH := 4


## The first offset of a road piece around the dragged cell (inclusive).
static func road_lo() -> int:
	return -((ROAD_WIDTH - 1) / 2)


## The offset just past a road piece (exclusive). Width 4 is -1, 0, 1, 2.
static func road_hi() -> int:
	return road_lo() + ROAD_WIDTH
## The most cells a footbridge is wide (the path tool's widest brush).
const FOOT_WIDTH_MAX := 4
const BRIDGE_MAX := 60      # water cells in one bridge
## Deck height above the water at the middle of a bridge.
const DECK_CLEARANCE := 1.3
## Bumped whenever a graph changes; movers compare it to re-plan routes.
var graph_version := 0
## Counts every change to what stands on the map (trees, fences, surfaces,
## buildings): the minimap repaints quickly only after one.
var changes := 0
var _tree_share := {}   # region -> [key, Vector2i(land, trees)], region_tree_counts

var region := PackedInt32Array()
var region_cells := {}    # region id -> PackedInt32Array of cell indices
var region_public := {}   # region id -> bool (reachable from the visitor paths)
var sea := PackedByteArray()   # 1 = water joined to the map's edge
var fresh_shore := {}     # region id -> the shore cells beside water that is not sea
var region_shore := {}    # region id -> PackedInt32Array of cells next to water
var region_weak := {}     # region id -> true if any of its fence is basic (not high-security)
## The biggest region: the open land outside the enclosures.
var region_largest := -1
## Visitor-graph ids of the bus stops' pavement cells. Guests can ride between
## any two, so a path network joined to the entrance only by bus still counts
## as reachable (and its enclosures public).
var bus_links := PackedInt32Array()
## The regions must be flooded again. (The library floods its own when it is
## next asked: it is told here where guests come in.)
var _regions_dirty := true:
	set(v):
		_regions_dirty = v
		if v and _k != null:
			_k.regions_stale(idx_v(entrance_cell) if in_bounds(entrance_cell) else -1, idx_v(entrance2_cell) if in_bounds(entrance2_cell) else -1, bus_links)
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
	track_mid.resize(nn)
	road.resize(nn)
	bridge.resize(nn)
	_bridge_rev += 1
	deck.resize(nn)
	tree.resize(nn)
	rock.resize(nn)
	bollard.resize(nn)
	water.resize(nn)
	region.resize(nn)
	bld.resize(nn)
	built.resize(nn)
	fence_h.resize((n + 1) * n)
	fence_v.resize(n * (n + 1))
	fence_kind_h.resize((n + 1) * n)
	fence_kind_v.resize(n * (n + 1))
	terrain.cell_surface = _cell_surface
	terrain.cell_bend = bend_code
	terrain.vertex_locked = is_vertex_locked
	terrain.heights_changed.connect(_on_heights_changed)
	_k = terrain._kernel
	_sight_cache.map = self
	_push_all()
	trees_changed.connect(_rehand_trees)
	Sim.register("world", self)


## Rebuilds the water flags and all the graphs from the heights and the cell
## and fence arrays, all at once. A loading screen does it in steps instead,
## with a frame drawn between them: `rebuild_begin()`, then `rebuild_step()`
## until it says false (the graphs are whole only then: nothing may ask for a
## route in between).
func rebuild_all() -> void:
	rebuild_begin()
	while rebuild_step():
		pass


## The rebuild when a park starts: in steps, with a frame for the loading
## screen whenever it asks for one (`Loading.part`: `from_part` of the stage is
## done before this). Not staged, it is `rebuild_all()`. Call it with `await`.
func rebuild_staged(from_part: float) -> void:
	rebuild_begin()
	while rebuild_step():
		if Loading.part(lerpf(from_part, 1.0, rebuild_progress())): await Loading.frame()


## Cells whose links one `rebuild_step` makes (whole rows of them: 32 rows of
## a 256-cell map), and twice as many when it makes points. A step is a
## millisecond or two now that the dinosaurs have no graph (it was about 12
## with one, most of it the engine's own bookkeeping for a point or a link).
const REBUILD_CELLS := 8192
# Where a rebuild in steps stands: -1 with none under way, rows 0 to n the
# points of that row next, n to 2n the links of row `_rebuild_row - n`.
var _rebuild_row := -1


## Rows of links a step makes on this map.
func rebuild_rows() -> int:
	return maxi(1, REBUILD_CELLS / maxi(1, n))


## How many times `rebuild_step` is called for a whole rebuild.
func rebuild_steps() -> int:
	var rows := rebuild_rows()
	return ceili(float(n) / (rows * 2)) + ceili(float(n) / rows)


## The first part of a rebuild: which cells are under water, the library
## told of everything, and the graphs emptied.
func rebuild_begin() -> void:
	var t0 := Sim.clock()
	var nn := n * n
	var w: PackedByteArray = _k.water_from_heights(terrain.heights, n, Game.WATER_LEVEL * 4.0)
	if w.size() == nn:
		water = w
	for i in nn:
		built[i] = _built_code(bld[i], Vector2i(i % n, i / n))
	_push_all()
	visitor_graph.clear()
	staff_graph.clear()
	_rebuild_row = 0
	Sim.charge("map.rebuild", t0)


## The next part of a rebuild, made by the library from its own copy of the
## cells through the engine's own calls, in the order the script made them
## (native/src/map.zig). First the points, a few rows a step
## (`Map.graphPoints`): a path cell is a point of the staff's graph and (with
## no bollard) of the guests', vehicles are shut out of water and buildings,
## and driving is cheap on a road and costly across open country. Then the
## links (`Map.graphLinks`): the steps of staff and guests along paths, which
## enter and leave a bridge only at its ends. False once the last rows are
## done and the rebuild is over, true while there is more to do. (Dinosaurs
## have no graph to build: `dino_path`.)
func rebuild_step() -> bool:
	if _rebuild_row < 0:
		return false
	var t0 := Sim.clock()
	var rows := rebuild_rows()
	if _rebuild_row < n:
		var upto := mini(n, _rebuild_row + rows * 2)
		_k.graph_points(visitor_graph, staff_graph, _rebuild_row, upto)
		_rebuild_row = upto
		Sim.charge("map.rebuild", t0)
		return true
	var to := mini(n, _rebuild_row - n + rows)
	_k.graph_links(visitor_graph, staff_graph, _rebuild_row - n, to)
	_rebuild_row = n + to
	if to < n:
		Sim.charge("map.rebuild", t0)
		return true
	_rebuild_row = -1
	damaged.clear()
	for e in all_fence_edges():
		if edge_hp(e) < edge_max_hp(e):
			damaged[e] = true
	graph_version += 1
	_regions_dirty = true
	tree_dirty_all = true
	fence_dirty_all = true
	Sim.charge("map.rebuild", t0)
	fences_changed.emit()
	paths_changed.emit()
	trees_changed.emit()
	return false


## How far a rebuild in steps has come, 0 to 1 (1 with none under way). The
## links are two thirds of the work.
func rebuild_progress() -> float:
	if _rebuild_row < 0:
		return 1.0
	var rows := float(maxi(1, n))
	if _rebuild_row < n:
		return _rebuild_row / rows / 3.0
	return (1.0 + 2.0 * (_rebuild_row - n) / rows) / 3.0


func to_dict() -> Dictionary:
	var broken_list: Array = []
	for e: Vector3i in broken:
		broken_list.append([e.x, e.y, e.z, int(broken[e])])
	return {
		"path": Marshalls.raw_to_base64(path),
		"track": Marshalls.raw_to_base64(track),
		"track_mid": Marshalls.raw_to_base64(track_mid),
		"road": Marshalls.raw_to_base64(road),
		"bridge": Marshalls.raw_to_base64(bridge),
		"deck": Marshalls.raw_to_base64(deck.to_byte_array()),
		"tree": Marshalls.raw_to_base64(tree),
		"rock": Marshalls.raw_to_base64(rock),
		"bollard": Marshalls.raw_to_base64(bollard),
		"fence_h": Marshalls.raw_to_base64(fence_h.to_byte_array()),
		"fence_v": Marshalls.raw_to_base64(fence_v.to_byte_array()),
		"fence_kind_h": Marshalls.raw_to_base64(fence_kind_h),
		"fence_kind_v": Marshalls.raw_to_base64(fence_kind_v),
		"entrance": [entrance_cell.x, entrance_cell.y],
		"entrance2": [entrance2_cell.x, entrance2_cell.y],
		"broken": broken_list,
		"litter": Marshalls.raw_to_base64(litter.to_byte_array()),
		"gates": gate_list(),
	}


## Fills the cell and fence arrays from a save. Call rebuild_all() afterward.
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
		var tm := Marshalls.base64_to_raw(d.get("track_mid", ""))
		track_mid = tm if tm.size() == nn else tk.duplicate()
	var rd := Marshalls.base64_to_raw(d.get("road", ""))
	if rd.size() == nn:
		road = rd
	var br := Marshalls.base64_to_raw(d.get("bridge", ""))
	var dk := Marshalls.base64_to_raw(d.get("deck", "")).to_float32_array()
	if br.size() == nn and dk.size() == nn:
		bridge = br
		_bridge_rev += 1
		deck = dk
	if tr.size() == nn:
		tree = tr
	var rk := Marshalls.base64_to_raw(d.get("rock", ""))
	if rk.size() == nn:
		rock = rk
	var bo := Marshalls.base64_to_raw(d.get("bollard", ""))
	bollard = bo if bo.size() == nn else PackedByteArray()
	bollard.resize(nn)
	bollard_version += 1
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
		set_litter(lt)
	var e: Array = d.get("entrance", [-1, -1])
	entrance_cell = Vector2i(int(e[0]), int(e[1]))
	var e2: Array = d.get("entrance2", [-1, -1])
	entrance2_cell = Vector2i(int(e2[0]), int(e2[1]))
	broken.clear()
	for b: Array in d.get("broken", []):
		broken[Vector3i(int(b[0]), int(b[1]), int(b[2]))] = int(b[3]) if b.size() > 3 else FENCE_BASIC
	hand_gates.clear()
	for g: Array in d.get("gates", []):
		var ge := Vector3i(int(g[0]), int(g[1]), int(g[2]))
		if edge_valid(ge):
			hand_gates[ge] = true
	gates_rev += 1
	_push_all()


# --- The native map ------------------------------------------------------------
# The library keeps a copy of what lies on the cells and of the fences
# (native/src/map.zig; the function list is docs/perf/map.md), and every
# kernel asks it there, never the script. So it is told of each write as it is
# made: `_push(i)` once a cell's arrays are written, `_push_edge(e)` for a
# fence edge, `_push_all()` after a load. Code outside this file that writes
# the arrays itself calls `touch()` afterward (`_tree_changed`, `trees_changed`
# and `bridge_rev += 1` do as much for what they are about).

## The map's kernel (`MapKernel`): the terrain's own, which in a park is the
## native world's map.
var _k: Object
## Times the library's map was found behind these arrays (`sim_tick`): 0
## unless something wrote them behind the hooks' backs.
var drifts := 0
## Every this many ticks one part of the map is compared with the library's.
const DRIFT_EVERY := 32
const _DRIFT_NAMES: PackedStringArray = ["water", "path", "road", "track", "track_mid", "bridge", "tree", "bollard", "built", "deck", "the arrays' size"]


## Tells the library what cell `i` now holds. If that leaves its regions
## stale, so are these: the two are flooded again together (`ensure_regions`
## fetches the library's), so a region has the same number on both sides.
func _push(i: int) -> void:
	if _k.set_cell(i, water[i] | (path[i] << 8) | (road[i] << 16) | (track[i] << 24) | (built[i] << 32) | (bollard[i] << 40) | (track_mid[i] << 48), bridge[i], tree[i], deck[i]) != 0 and not _regions_dirty:
		_regions_dirty = true


## Tells the library what stands on fence edge `e`: nothing, or which kind.
func _push_edge(e: Vector3i) -> void:
	var stale := 0
	if e.z == 0:
		var at := e.y * n + e.x
		stale = _k.set_edge(0, at, fence_kind_h[at] + 1 if fence_h[at] > 0.0 else 0)
	else:
		var at := e.y * (n + 1) + e.x
		stale = _k.set_edge(1, at, fence_kind_v[at] + 1 if fence_v[at] > 0.0 else 0)
	if stale != 0 and not _regions_dirty:
		_regions_dirty = true


## Tells the library which edges hold a gate the player built (the others,
## where road or track runs through a fence, it sees for itself).
func _push_gates() -> void:
	var edges := PackedInt64Array()
	for e: Vector3i in hand_gates:
		edges.append(e.x | e.y << 12 | e.z << 24)
	_k.set_gates(edges)


## Hands the library every cell again.
func _push_cells() -> void:
	if _k != null:
		_k.set_cells(n, water, path, road, track, track_mid, bridge, tree, bollard, built, deck)
		_access.clear()
		_regions_dirty = true


## Hands the library every cell and every fence edge again.
func _push_all() -> void:
	_k.set_water_level(Game.WATER_LEVEL)
	_push_cells()
	_k.set_fences(fence_h, fence_v, fence_kind_h, fence_kind_v)
	_push_gates()
	_regions_dirty = true


## The trees again (`trees_changed`: whoever planted them may have written `tree` itself).
func _rehand_trees() -> void:
	_k.set_trees(tree)


## The map's arrays (or the terrain's heights) were written from outside this
## file or Terrain: the library takes them all again.
func touch() -> void:
	_push_all()
	_k.set_heights(terrain.heights, terrain.n, terrain.cell)


## "" if the library's map is what these arrays say, otherwise what differs
## first. `part`: 0 the cells, 1 the fences, 2 the heights, -1 all three.
func drift(part := -1) -> String:
	if part <= 0:
		var c: int = _k.cells_drift(water, path, road, track, track_mid, bridge, tree, bollard, built, deck)
		if c >= 0:
			return "%s at cell %s" % [_DRIFT_NAMES[c >> 32], cell_of(c & 0xffffffff)]
	if part < 0 or part == 1:
		var f: int = _k.fences_drift(fence_h, fence_v, fence_kind_h, fence_kind_v)
		var at := f & 0xffffffff
		if f >= 0 and f >> 32 == 0:
			return "the fence on edge %s" % Vector3i(at % n, at / n, 0)
		if f >= 0:
			return "the fence on edge %s" % Vector3i(at % (n + 1), at / (n + 1), 1) if f >> 32 == 1 else "the fence arrays' size"
	if part < 0 or part == 2:
		var h: int = _k.heights_drift(terrain.heights)
		if h >= 0:
			return "the height of corner %s" % Vector2i(h % (n + 1), h / (n + 1))
	return ""


## The safety net (the map is registered with Sim): every DRIFT_EVERY ticks
## one part of the map is compared with the library's copy. A difference
## means a write went round the hooks: it is said (a test fails on the line)
## and everything is handed over again.
func sim_tick(_dt: float) -> void:
	if Sim.tick % DRIFT_EVERY != 0:
		return
	_drifted(drift(Sim.tick / DRIFT_EVERY % 3))


## A last look when the park is left (the game quits, another park loads), so
## that a test that ends in the frame it changed the map in is checked too.
func _exit_tree() -> void:
	if _k != null and is_instance_valid(terrain):
		_drifted(drift())


func _drifted(what: String) -> void:
	if what == "":
		return
	drifts += 1
	print("MAP FAIL: the library's map was behind the script's (%s). Handed over again. Code that writes ParkMap's arrays itself must call touch() afterward." % what)
	touch()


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


## The middle of a cell, on what people stand on there (`ground_y`).
func cell_center(c: Vector2i) -> Vector3:
	return _k.cell_center(c.x, c.y)


## Height of what people and vehicles stand on: a bridge deck, else the ground.
## Along a bridge the deck slopes smoothly from cell to cell and to the banks:
## halfway to the next cell's deck at the shared edge, down to the ground's
## height (at least the water) where its last cell meets the bank, and the
## stairs of a footbridge over a road run straight up to the span, whose end
## is a level landing. (The library's answer, `Map.groundY` in
## native/src/map.zig. `MapRef.ground_y` is the same in GDScript, for the test.)
func ground_y(x: float, z: float) -> float:
	return _k.ground_y(x, z)


## Ground height (at least the water) in the middle of the edge between
## bridge cell `c` and the bank beyond it in direction `step`.
func _bank_edge_y(c: Vector2i, step: Vector2i) -> float:
	var e := (Vector2(c) + Vector2(0.5, 0.5) + Vector2(step) * 0.5) * Game.CELL
	return maxf(terrain.height_at(e.x, e.y), Game.WATER_LEVEL)


## Height of what a vehicle stands on: as `ground_y`, but the road itself
## under a footbridge that crosses it.
func road_y(x: float, z: float) -> float:
	return _k.road_y(x, z)


func is_bridge(c: Vector2i) -> bool:
	return in_bounds(c) and bridge[idx_v(c)] != 0


## A cell of a footbridge over a road (its stairs, or the road it spans).
func is_over(c: Vector2i) -> bool:
	return in_bounds(c) and bridge[idx_v(c)] & BRIDGE_OVER != 0


## A step between cells `i` and `j` (along z or along x) as far as decks go:
## a bridge is entered and left only at its ends, never over the side.
func _deck_open(i: int, j: int, step_z: bool) -> bool:
	var bi := bridge[i]
	var bj := bridge[j]
	if bi == 0 and bj == 0:
		return true
	if bi != 0 and (bi & BRIDGE_ALONG_Z != 0) != step_z:
		return false
	return bj == 0 or (bj & BRIDGE_ALONG_Z != 0) == step_z


## The strips of a bridge of `kind`, as offsets across its line: a road
## bridge has four strips, a track bridge its other half to the east or
## south, a footbridge as many as the path is wide (the same cells the path
## tool's square covers).
static func bridge_offsets(kind: int, wide := 1) -> Array[int]:
	var lo := 0
	var w := 1
	if kind == BRIDGE_ROAD:
		lo = road_lo()
		w = ROAD_WIDTH
	elif kind == BRIDGE_TRACK:
		w = 2
	else:
		w = clampi(wide, 1, FOOT_WIDTH_MAX)
		lo = -((w - 1) / 2)
	var out: Array[int] = []
	for m in range(lo, lo + w):
		out.append(m)
	return out


## A straight bridge from cell `a` to cell `b`, or why it can't be built.
## Returns {"line": the bridge's cells along its line, "cells": every cell of
## the bridge, "over": true for a footbridge over a road (then "strips": its
## cells strip by strip, each in order), "problem": ""}.
## - A bridge over water is a rectangle: as wide as its way (`wide` cells for
##   a footbridge) and as long as the longest of its strips, so both ends are
##   straight lines across. Where the shore is ragged the deck carries on over
##   the dry ground inside that rectangle (those cells are bridge too), and
##   "line" is then longer than the water between `a` and `b`.
## - A footbridge whose line is road (kind BRIDGE_FOOT, on land) goes over
##   it: OVER_STAIRS cells of stairs on each side, from `a` and `b` outward.
## `widen` plans the side strips of a road bridge that already stands.
func bridge_plan(a: Vector2i, b: Vector2i, kind: int, widen := false, wide := 1) -> Dictionary:
	var out := {"cells": [] as Array[Vector2i], "line": [] as Array[Vector2i], "pave": [] as Array[Vector2i], "over": false, "problem": ""}
	# Straighten to the longer axis.
	if absi(b.x - a.x) >= absi(b.y - a.y):
		b.y = a.y
	else:
		b.x = a.x
	var d := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	out["along_z"] = d.x == 0   # the way it was dragged, even for a one-cell span
	var foot := kind == BRIDGE_FOOT
	var drag := "Drag from one bank across the water to the other, or from one side of a road to the other." if foot else "Drag from one bank across the water to the other."
	if d == Vector2i.ZERO:
		out["problem"] = drag
		return out
	if not in_bounds(a) or not in_bounds(b) or is_water(a) or is_water(b):
		out["problem"] = "A bridge must start and end on dry land."
		return out
	var over := foot and not is_water(a + d) and is_road(a + d)
	if over and (is_road(a) or is_road(b)):
		out["problem"] = "Start and end beside the road, not on it."
		return out
	var c := a + d
	var line: Array[Vector2i] = []
	while c != b:
		if over:
			if is_water(c) or not is_road(c):
				out["problem"] = "Only road between the two ends (or only water)."
				return out
		elif not is_water(c):
			out["problem"] = "Only open water, or only road, between the two ends." if foot else "Only open water between the two banks."
			return out
		if (bridge[idx_v(c)] != 0 and not widen) or building_at(c) != null:
			out["problem"] = "Something is already there."
			return out
		line.append(c)
		c += d
	out["line"] = line
	var cells: Array[Vector2i] = line.duplicate()
	var across := Vector2i(absi(d.y), absi(d.x))
	var offs := bridge_offsets(kind, wide)
	if line.is_empty():
		out["problem"] = drag
	elif over:
		out["over"] = true
		if line.size() > OVER_MAX:
			out["problem"] = "Too wide: a footbridge spans at most %d cells of road." % OVER_MAX
		cells.clear()
		var strips: Array = []
		for m in offs:
			var o := across * m
			var strip: Array[Vector2i] = []
			for k in range(OVER_STAIRS - 1, -1, -1):
				strip.append(a - d * k + o)
			for lc in line:
				strip.append(lc + o)
			for k in OVER_STAIRS:
				strip.append(b + d * k + o)
			for k in strip.size():
				var t := strip[k]
				if k < OVER_STAIRS or k >= strip.size() - OVER_STAIRS:
					if not _ramp_free(t):
						out["problem"] = "The stairs need %d clear cells of dry ground on each side of the road." % OVER_STAIRS
				elif m != 0 and (not in_bounds(t) or is_water(t) or not is_road(t) or bridge[idx_v(t)] != 0 or building_at(t) != null):
					out["problem"] = "A footbridge this wide needs the road to run straight under all of it."
			strips.append(strip)
			cells.append_array(strip)
		out["strips"] = strips
	elif line.size() > BRIDGE_MAX:
		out["problem"] = "Too long: at most %d cells of water." % BRIDGE_MAX
	elif offs.size() > 1:
		var wide_text := "a road bridge is %d cells wide" % offs.size()
		if kind == BRIDGE_TRACK:
			wide_text = "a track bridge is two cells wide"
		elif foot:
			wide_text = "this footbridge is %d cells wide" % offs.size()
		var count := line.size()
		# How far the water of any strip runs on past the line's two banks:
		# the whole bridge is that much longer, so its ends are straight.
		var ext: Array[int] = [0, 0]
		for m in offs:
			if m == 0:
				continue
			var side := across * m
			var first := -1
			var last := -1
			for k in count:
				if is_water(line[k] + side):
					if first < 0:
						first = k
					last = k
			for k in range(first + 1, last):
				if first >= 0 and not is_water(line[k] + side):
					out["problem"] = "Land in the way beside it: %s, all over open water." % wide_text
			for e in 2:
				var way := -1 if e == 0 else 1
				if first < 0 or (way < 0 and first > 0) or (way > 0 and last < count - 1):
					continue
				var t := (line[0] if way < 0 else line[count - 1]) + side + d * way
				var more := 0
				while in_bounds(t) and is_water(t) and more <= ROAD_WIDTH:
					t += d * way
					more += 1
				if more > ROAD_WIDTH or not in_bounds(t):
					out["problem"] = "The bank is too ragged here for a bridge that wide: cross where the shore is straighter."
				else:
					ext[e] = maxi(ext[e], more)
		var rows: Array[Vector2i] = []
		for k in range(ext[0], 0, -1):
			rows.append(line[0] - d * k)
		rows.append_array(line)
		for k in range(1, ext[1] + 1):
			rows.append(line[count - 1] + d * k)
		cells.clear()
		for r in rows:
			for m in offs:
				var t := r + across * m
				if not in_bounds(t) or building_at(t) != null or (bridge[idx_v(t)] != 0 and not (widen and bridge[idx_v(t)] & 3 == BRIDGE_ROAD)):
					out["problem"] = "Something is in the way beside it: %s." % wide_text
					continue
				if not is_water(t) and not _deck_ground(t, kind):
					out["problem"] = "Something is in the way beside it: %s." % wide_text
				cells.append(t)
		# Both ends come down on dry ground, right across.
		for m in offs:
			for t: Vector2i in [rows[0] - d + across * m, rows[rows.size() - 1] + d + across * m]:
				if not in_bounds(t) or is_water(t):
					out["problem"] = "The bank is too ragged here for a bridge that wide: cross where the shore is straighter."
		out["line"] = rows
	out["cells"] = cells
	return out


## Whether the deck of a bridge of `kind` may run over dry cell `c` (ragged
## shore inside the bridge's rectangle): bare ground or its own kind of way.
func _deck_ground(c: Vector2i, kind: int) -> bool:
	var i := idx_v(c)
	if kind == BRIDGE_TRACK:
		return is_track(c) or can_place_track(c)
	if kind == BRIDGE_ROAD:
		return path[i] == 0 and (road[i] == 1 or can_place_road(c))
	return road[i] == 0 and (path[i] == 1 or can_place_path(c)) and not is_entrance_gate(c)


## Whether a ramp of a footbridge over a road can stand on `c`.
func _ramp_free(c: Vector2i) -> bool:
	if not in_bounds(c) or is_water(c) or building_at(c) != null or is_entrance_gate(c):
		return false
	var i := idx_v(c)
	return road[i] == 0 and track[i] == 0 and bridge[i] == 0


## Builds what `bridge_plan` planned.
func build_bridge(plan: Dictionary, kind: int) -> void:
	var line: Array[Vector2i] = plan["line"]
	var cells: Array[Vector2i] = plan["cells"]
	if bool(plan.get("over", false)):
		_add_overpass(plan.get("strips", [cells]))
		return
	add_bridge(line, kind, cells, (1 if bool(plan["along_z"]) else 0) if plan.has("along_z") else -1)


## Builds a bridge over `line` (a straight line between two banks). `cells`
## is every cell of it where it is wider than the line: a rectangle, whose
## dry cells (ragged shore) are decked over like the water. `dir`: 1 along z,
## 0 along x, -1 read off the line (a one-cell line: the way the banks lie).
func add_bridge(line: Array[Vector2i], kind: int, cells: Array[Vector2i] = [], dir := -1) -> void:
	if line.is_empty():
		return
	if cells.is_empty():
		cells = line
	var along_z := line.size() > 1 and line[1].x == line[0].x
	if dir >= 0:
		along_z = dir == 1
	elif line.size() == 1:
		# A one-cell bridge: run it the way the banks lie.
		along_z = not is_water(line[0] + Vector2i(0, 1)) and not is_water(line[0] - Vector2i(0, 1))
	var step := Vector2i(0, 1) if along_z else Vector2i(1, 0)
	var trees_removed := false
	for c in cells:
		var i := idx_v(c)
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
		if tree[i] != 0:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		bridge[i] = kind | (BRIDGE_ALONG_Z if along_z else 0)
		_bridge_rev += 1
		if kind == BRIDGE_FOOT:
			path[i] = 1
		elif kind == BRIDGE_TRACK:
			track[i] = 1
			track_mid[i] = 1 if line.has(c) else 0
		else:
			road[i] = 1
		_push(i)
		_cell_fences_changed(c)
		_road_marks_dirty(c)
	_shape_bridge(cells, along_z)
	# The way runs on onto the bank at each end.
	var banks: Array[Vector2i] = []
	for c in cells:
		for s: Vector2i in [step, -step]:
			var o := c + s
			if not in_bounds(o) or bridge[idx_v(o)] != 0:
				continue
			if kind == BRIDGE_TRACK:
				if is_track(o) or can_place_track(o):
					banks.append(o)
					if line.has(c):
						add_tracks([o] as Array[Vector2i], false)
						track_mid[idx_v(o)] = 1
						_push(idx_v(o))
			elif can_place_path(o) if kind == BRIDGE_FOOT else can_place_road(o):
				banks.append(o)
	if kind == BRIDGE_FOOT:
		add_paths(banks)
	elif kind == BRIDGE_TRACK:
		add_tracks(banks, false)
	else:
		add_roads(banks)
	_bridge_graphs(cells)
	paths_changed.emit()
	roads_changed.emit()
	fences_changed.emit()
	if trees_removed:
		trees_changed.emit()


## How much a bridge's deck climbs in a cell from each bank.
const DECK_RISE := 0.5

## Sets the deck heights of a bridge over water (all its `cells`): the same
## across each row, rising evenly from each bank and level over the middle,
## and never under dry ground the deck covers.
func _shape_bridge(cells: Array[Vector2i], along_z: bool) -> bool:
	var step := Vector2i(0, 1) if along_z else Vector2i(1, 0)
	var lo := 1 << 30
	var hi := -(1 << 30)
	for c in cells:
		var v := c.y if along_z else c.x
		lo = mini(lo, v)
		hi = maxi(hi, v)
	var count := hi - lo + 1
	var leveled := _level_banks(cells, along_z, lo, hi)
	var ha := 0.0
	var hb := 0.0
	var na := 0
	var nb := 0
	var land := PackedFloat32Array()
	land.resize(count)
	land.fill(-1e9)
	for c in cells:
		var v := c.y if along_z else c.x
		if v == lo:
			ha += _bank_edge_y(c, -step)
			na += 1
		if v == hi:
			hb += _bank_edge_y(c, step)
			nb += 1
		if water[idx_v(c)] == 0:
			var top_here := maxf(maxf(terrain.vh(c.x, c.y), terrain.vh(c.x + 1, c.y)), maxf(terrain.vh(c.x, c.y + 1), terrain.vh(c.x + 1, c.y + 1)))
			land[v - lo] = maxf(land[v - lo], top_here)
	ha /= maxi(na, 1)
	hb /= maxi(nb, 1)
	var top := maxf(maxf(ha, hb), Game.WATER_LEVEL + DECK_CLEARANCE)
	for c in cells:
		var k := (c.y if along_z else c.x) - lo
		var h := minf(top, minf(ha + (k + 0.5) * DECK_RISE, hb + (count - k - 0.5) * DECK_RISE))
		h = maxf(h, lerpf(ha, hb, (k + 0.5) / count))
		deck[idx_v(c)] = maxf(h, land[k] + 0.05)
		_push(idx_v(c))
	return leveled


## How far above the water the ground is made where a bridge lands, at least.
const BANK_LEAST := 0.25

## Levels the ground along the two lines a bridge's ends come down on (the
## corners between its first and last rows, `lo` and `hi` along it, and the
## banks), each to the mean of what was there: the deck, the road on the bank
## and every strip of a wide bridge then meet at one height right across.
## Corners a building holds are left as they are. Returns true if any moved.
func _level_banks(cells: Array[Vector2i], along_z: bool, lo: int, hi: int) -> bool:
	var moved := false
	var own := {}
	for c in cells:
		own[c] = true
	for e in 2:
		var at := lo if e == 0 else hi
		var seen := {}
		var corners: Array[Vector2i] = []
		var banks: Array[Vector2i] = []
		for c in cells:
			if (c.y if along_z else c.x) != at:
				continue
			banks.append(c + (Vector2i(0, 1) if along_z else Vector2i(1, 0)) * (-1 if e == 0 else 1))
			for s in 2:
				var v := Vector2i(c.x + s, c.y + e) if along_z else Vector2i(c.x + e, c.y + s)
				if seen.has(v):
					continue
				seen[v] = true
				var free := true
				for dz in range(-1, 1):
					for dx in range(-1, 1):
						var o := Vector2i(v.x + dx, v.y + dz)
						if in_bounds(o) and (bld[idx_v(o)] != null or (bridge[idx_v(o)] != 0 and not own.has(o))):
							free = false
				if free:
					corners.append(v)
		if corners.is_empty():
			continue
		var mean := 0.0
		for v in corners:
			mean += terrain.vh(v.x, v.y)
		var h := maxf(mean / corners.size(), Game.WATER_LEVEL + BANK_LEAST)
		var off := false
		for v in corners:
			off = off or absf(terrain.vh(v.x, v.y) - h) > 0.002
		if not off:
			continue
		# A bank cell that hung low on its far side must not end up under water.
		var lift: Array[Vector2i] = []
		for bc in banks:
			if not in_bounds(bc) or water[idx_v(bc)] == 1:
				continue
			var sum := 0.0
			var outer: Array[Vector2i] = []
			for dz in 2:
				for dx in 2:
					var v := Vector2i(bc.x + dx, bc.y + dz)
					if seen.has(v) and corners.has(v):
						sum += h
					else:
						sum += terrain.vh(v.x, v.y)
						if not seen.has(v):
							outer.append(v)
			if sum * 0.25 < Game.WATER_LEVEL + 0.03:
				for v in outer:
					if terrain.vh(v.x, v.y) < Game.WATER_LEVEL + 0.1 and not lift.has(v):
						lift.append(v)
		terrain.set_corners(lift, Game.WATER_LEVEL + 0.1)
		terrain.set_corners(corners, h)
		moved = true
	return moved


## A footbridge over a road. `strips`: its strips side by side, each the
## cells in order: OVER_STAIRS cells of stairs, the road cells, OVER_STAIRS
## cells of stairs.
func _add_overpass(strips: Array) -> void:
	if strips.is_empty() or (strips[0] as Array).size() < 2:
		return
	var step: Vector2i = strips[0][1] - strips[0][0]
	var along_z := step.x == 0
	var trees_removed := false
	var all: Array[Vector2i] = []
	for strip: Array in strips:
		for c: Vector2i in strip:
			all.append(c)
			var i := idx_v(c)
			bridge[i] = BRIDGE_FOOT | BRIDGE_OVER | (BRIDGE_ALONG_Z if along_z else 0)
			_bridge_rev += 1
			path[i] = 1
			if rock[i] != 0:
				rock[i] = 0
				_tree_changed(c)
			if tree[i] != 0:
				tree[i] = 0
				_tree_changed(c)
				trees_removed = true
			_push(i)
			_cell_fences_changed(c)
			_road_marks_dirty(c)
	_shape_overpass(strips)
	var ends: Array[Vector2i] = []
	for strip: Array in strips:
		for o: Vector2i in [strip[0] - step, strip[strip.size() - 1] + step]:
			if can_place_path(o):
				ends.append(o)
	add_paths(ends)
	_bridge_graphs(all)
	paths_changed.emit()
	roads_changed.emit()
	fences_changed.emit()
	if trees_removed:
		trees_changed.emit()


## Sets the deck heights of a footbridge over a road (its `strips`, each in
## order): the span is level over the highest road cell but for a slight
## camber, and each flight of stairs is a straight line from the ground at
## its foot to the span's end (`ground_y` knows the stairs run to the shared
## edge). Every strip gets the same heights.
func _shape_overpass(strips: Array) -> void:
	var cells0: Array = strips[0]
	var count := cells0.size()
	var step: Vector2i = cells0[1] - cells0[0]
	var first := -1
	var last := -1
	var top := -1e9
	var ha := 0.0
	var hb := 0.0
	for strip: Array in strips:
		ha += _bank_edge_y(strip[0], -step) / strips.size()
		hb += _bank_edge_y(strip[count - 1], step) / strips.size()
		for k in count:
			if road[idx_v(strip[k])] == 1:
				if first < 0 or k < first:
					first = k
				last = maxi(last, k)
				top = maxf(top, terrain.cell_height(strip[k]) + OVER_CLEAR)
	if first < 0:
		return
	var span := last - first + 1
	var after := count - 1 - last
	for strip: Array in strips:
		for k in range(first, last + 1):
			var t := (k - first + 0.5) / span
			deck[idx_v(strip[k])] = top + OVER_CAMBER * (1.0 - pow(2.0 * t - 1.0, 2.0))
		var ta := deck[idx_v(strip[first])]
		var tb := deck[idx_v(strip[last])]
		for k in first:
			deck[idx_v(strip[k])] = lerpf(ha, ta, (k + 0.5) / first)
		for k in after:
			deck[idx_v(strip[count - 1 - k])] = lerpf(hb, tb, (k + 0.5) / after)
		for c: Vector2i in strip:
			_push(idx_v(c))


## Parks saved while footbridges over roads had ramps four cells long: each
## gets stairs instead, and the outer cells of its ramps become plain path.
## Returns how many bridges changed.
func restair() -> int:
	var changed := 0
	for z in n:
		for x in n:
			var i := z * n + x
			if bridge[i] & BRIDGE_OVER == 0 or road[i] == 1:
				continue
			var step := Vector2i(0, 1) if bridge[i] & BRIDGE_ALONG_Z != 0 else Vector2i(1, 0)
			var c := Vector2i(x, z)
			if is_over(c - step):
				continue   # not the bridge's first cell
			var cells: Array[Vector2i] = []
			while is_over(c):
				cells.append(c)
				c += step
			var first := -1
			var last := -1
			for k in cells.size():
				if road[idx_v(cells[k])] == 1:
					if first < 0:
						first = k
					last = k
			if first < 0:
				continue
			var keep: Array[Vector2i] = []
			for k in cells.size():
				if k >= first - OVER_STAIRS and k <= last + OVER_STAIRS:
					keep.append(cells[k])
					continue
				var j := idx_v(cells[k])
				bridge[j] = 0
				_bridge_rev += 1
				deck[j] = 0.0
				_push(j)
				_cell_fences_changed(cells[k])
				_road_marks_dirty(cells[k])
			if keep.size() == cells.size():
				continue
			_shape_overpass([keep])
			for k2 in keep:
				_road_marks_dirty(k2)
			_bridge_graphs(cells)
			changed += 1
	if changed > 0:
		paths_changed.emit()
		fences_changed.emit()
	return changed


## Old saves have one strip (before version 7) or three (before version 10).
## Keep the old center strip as the anchor so offsets -1, 0, 1, 2 give both
## kinds the same four strips. Starting at the positive edge would add two
## strips to a three-strip deck and leave its first strip at the old height.
func widen_bridges() -> int:
	return _widen_road_bridges(1)


func widen_fourth_bridges() -> int:
	return _widen_road_bridges(3)


func _widen_road_bridges(old_width: int) -> int:
	var grown := 0
	var seen := {}
	for i in bridge.size():
		var b := bridge[i]
		if b & 3 != BRIDGE_ROAD or seen.has(i):
			continue
		var step := Vector2i(0, 1) if b & BRIDGE_ALONG_Z != 0 else Vector2i(1, 0)
		var across := Vector2i(step.y, step.x)
		var first := Vector2i(i % n, i / n)
		var last := first
		var old := bridge_cells(first)
		for c in old:
			seen[idx_v(c)] = i
			first = first.min(c)
			last = last.max(c)
		# A partial strip or joined bridges are not a single rectangular deck.
		var size := last - first + Vector2i.ONE
		if size.x * size.y != old.size() or (size.x if step.x == 0 else size.y) != old_width:
			continue
		first += across * (old_width / 2)
		last -= across * (old_width / 2)
		# On an uneven shore the center strip can extend onto dry ground.
		# Give the planner its original water crossing, then check the result.
		while first != last and not is_water(first):
			first += step
		while last != first and not is_water(last):
			last -= step
		var plan := bridge_plan(first - step, last + step, BRIDGE_ROAD, true)
		if plan["problem"] != "":
			continue
		# add_bridge lays road on the two banks as well. Check both before
		# changing any part of the old deck or leveling either bank.
		var line: Array[Vector2i] = plan["line"]
		# A new crossing can extend past uneven banks. A migration must
		# leave the existing landings and all three lanes where they were.
		if line.size() * old_width != old.size():
			continue
		var clear := true
		for end: Vector2i in [line[0] - step, line[-1] + step]:
			for offset in bridge_offsets(BRIDGE_ROAD):
				var bank := end + across * offset
				if not is_road(bank) and not _free_for_widening(bank):
					clear = false
		if not clear:
			continue
		var cells: Array[Vector2i] = plan["cells"]
		var remaining := old.size()
		for cell in cells:
			if is_bridge(cell):
				if seen.get(idx_v(cell), -1) != i:
					clear = false
					break
				remaining -= 1
			elif not _free_for_widening(cell, true):
				clear = false
				break
			else:
				# bridge_cells joins touching strips. Keep a parallel
				# deck separate so removing one never takes both.
				for d in DIRS4:
					var neighbor := cell + d
					if in_bounds(neighbor) and bridge[idx_v(neighbor)] == b and seen.get(idx_v(neighbor), -1) != i:
						clear = false
						break
		if clear and remaining == 0:
			build_bridge(plan, BRIDGE_ROAD)
			grown += 1
	return grown


## Parks saved while a wide bridge's strips each followed their own bank:
## every road and track bridge becomes a rectangle (the road or track on dry
## ground inside it joins the deck) and gets today's even deck heights.
## Returns how many bridges changed.
func square_bridges() -> int:
	var changed := 0
	var seen := {}
	for z in n:
		for x in n:
			var i := z * n + x
			var b := bridge[i]
			if b == 0 or b & BRIDGE_OVER != 0 or b & 3 == BRIDGE_FOOT or seen.has(i):
				continue
			var cells := bridge_cells(Vector2i(x, z))
			var rect := Rect2i(x, z, 0, 0)
			for c in cells:
				seen[idx_v(c)] = true
				rect = rect.expand(c)
			var grew := false
			for tz in range(rect.position.y, rect.end.y + 1):
				for tx in range(rect.position.x, rect.end.x + 1):
					var t := Vector2i(tx, tz)
					if not in_bounds(t):
						continue
					var j := idx_v(t)
					if bridge[j] != 0 or water[j] == 1 or bld[j] != null or path[j] == 1:
						continue
					if (track[j] == 1) if b & 3 == BRIDGE_TRACK else (road[j] == 1):
						bridge[j] = b
						_bridge_rev += 1
						_push(j)
						seen[j] = true
						cells.append(t)
						grew = true
			var before := PackedFloat32Array()
			for c in cells:
				before.append(deck[idx_v(c)])
			var leveled := _shape_bridge(cells, b & BRIDGE_ALONG_Z != 0)
			var moved := grew or leveled
			for k in cells.size():
				moved = moved or absf(deck[idx_v(cells[k])] - before[k]) > 0.001
			if not moved:
				continue
			for c in cells:
				_cell_fences_changed(c)
				_road_marks_dirty(c)
			_bridge_graphs(cells)
			changed += 1
	if changed > 0:
		paths_changed.emit()
		roads_changed.emit()
		fences_changed.emit()
	return changed


## All cells of the bridge that `c` is part of (a road bridge is several
## strips side by side).
func bridge_cells(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_bridge(c):
		return out
	var b := bridge[idx_v(c)]
	var seen := {c: true}
	out.append(c)
	var at := 0
	while at < out.size():
		var s := out[at]
		at += 1
		for d in DIRS4:
			var o := s + d
			if not seen.has(o) and in_bounds(o) and bridge[idx_v(o)] == b:
				seen[o] = true
				out.append(o)
	return out


## Takes down the whole bridge that `c` is part of. Returns how many cells it had.
func remove_bridge(c: Vector2i) -> int:
	var cells := bridge_cells(c)
	for b in cells:
		var i := idx_v(b)
		var over := bridge[i] & BRIDGE_OVER != 0
		bridge[i] = 0
		_bridge_rev += 1
		deck[i] = 0.0
		path[i] = 0
		if not over:
			road[i] = 0
			track[i] = 0
			track_mid[i] = 0
		_push(i)
		_cell_fences_changed(b)
		_road_marks_dirty(b)
	if not cells.is_empty():
		_bridge_graphs(cells)
		paths_changed.emit()
		roads_changed.emit()
		fences_changed.emit()
	return cells.size()


# (These three are asked thousands of times a frame: one line each, nothing called.)
func is_water(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < n and c.y < n and water[c.y * n + c.x] == 1


func is_track(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < n and c.y < n and track[c.y * n + c.x] == 1


func is_road(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < n and c.y < n and road[c.y * n + c.x] == 1


func building_at(c: Vector2i) -> Building:
	if c.x < 0 or c.y < 0 or c.x >= n or c.y >= n:
		return null
	return bld[c.y * n + c.x]


## Dinosaurs can stand here: dry land with no building on it, the deck of a
## tour track bridge (open ground to them, like the track) and the road under
## a footbridge. Not stairs, nor any other deck, also where it runs over a
## ragged shore. (The library's answer, as are the next three: `Map.isWalkable`
## and the rest in native/src/map.zig, `MapRef` for the test.)
func is_walkable(c: Vector2i) -> bool:
	return _k.walkable(c.x, c.y) != 0


## Visitors can stand here: a path with no bollard and no building, on land
## or on a footbridge.
func is_visitor_cell(c: Vector2i) -> bool:
	return _k.visitor_cell(c.x, c.y) != 0


## A path cell staff on foot may use: any guest's, and those with bollards.
func is_staff_cell(c: Vector2i) -> bool:
	return _k.staff_cell(c.x, c.y) != 0


# --- "Employees only" bollards (Matt, 2026-12-12) ------------------------------

func has_bollard(c: Vector2i) -> bool:
	return in_bounds(c) and bollard[idx_v(c)] == 1 and path[idx_v(c)] == 1


## Bollards go on plain path on land: not on a gate, a crossing, a bridge or
## under a building.
func can_place_bollard(c: Vector2i) -> bool:
	if not in_bounds(c) or is_entrance_gate(c):
		return false
	var i := idx_v(c)
	return path[i] == 1 and bollard[i] == 0 and bld[i] == null and road[i] == 0 and bridge[i] == 0 and water[i] == 0


func add_bollard(c: Vector2i) -> bool:
	if not can_place_bollard(c):
		return false
	bollard[idx_v(c)] = 1
	_push(idx_v(c))
	_bollards_changed([c])
	return true


func remove_bollard(c: Vector2i) -> bool:
	if not in_bounds(c) or bollard[idx_v(c)] == 0:
		return false
	bollard[idx_v(c)] = 0
	_push(idx_v(c))
	_bollards_changed([c])
	return true


func _bollards_changed(cells: Array[Vector2i]) -> void:
	bollard_version += 1
	changes += 1
	_refresh_visitor_graph(cells)
	paths_changed.emit()


## Bollard cells, for drawing.
func bollard_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in n * n:
		if bollard[i] == 1 and path[i] == 1 and bld[i] == null:
			out.append(Vector2i(i % n, i / n))
	return out


func is_vertex_locked(x: int, z: int) -> bool:
	for dz in range(-1, 1):
		for dx in range(-1, 1):
			var c := Vector2i(x + dx, z + dz)
			if in_bounds(c) and (bld[idx_v(c)] != null or bridge[idx_v(c)] != 0):
				return true
	return false


## Nearest cell to `c` that dinosaurs (and jeeps) can stand on, or NO_CELL:
## the cell itself, else the first found ring by ring out to `radius`.
## The first cell round `c` for which `ok(cell)` is true, in square rings
## `from` to `radius` cells out (each ring row by row, from the north-west...
## the lowest z, then the lowest x), or NO_CELL. The one search for "the
## nearest spot that will do" (Matt's one-implementation rule, 2026-12-13);
## `ok` checks the bounds itself where it needs to. `nearest_walkable` is the
## same search in the library, for walkable ground.
static func first_in_rings(c: Vector2i, radius: int, ok: Callable, from := 0) -> Vector2i:
	for r in range(from, radius + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var o := c + Vector2i(dx, dz)
				if ok.call(o):
					return o
	return NO_CELL


func nearest_walkable(c: Vector2i, radius := 4) -> Vector2i:
	var i: int = _k.nearest_walkable(c.x, c.y, radius)
	return NO_CELL if i < 0 else Vector2i(i % n, i / n)


# --- What the visuals must redraw -----------------------------------------------

func _tree_changed(c: Vector2i) -> void:
	changes += 1
	_push(idx_v(c))
	tree_dirty[Vector2i(c.x / VIS_CHUNK, c.y / VIS_CHUNK)] = true


func _fence_changed(e: Vector3i) -> void:
	changes += 1
	gates_rev += 1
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
	_push_edge(e)


func _set_edge_hp(e: Vector3i, hp: float) -> void:
	if e.z == 0:
		fence_h[e.y * n + e.x] = hp
	else:
		fence_v[e.y * (n + 1) + e.x] = hp
	_push_edge(e)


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


## Gates (Matt, 2026-12-13: "Add fence gates ... and require rangers to
## enter/exit through them. No vehicles driving through fences anymore"). A
## gate is a fence section that vehicles (all but the bus) and the owner on
## foot pass through, sliding open for them (`Gates`), and that animals do
## not: to them, and to the regions, it is the fence it stands on. One is
## either built (`hand_gates`: the Gate tool in a park, `Camp` in a reserve)
## or made where road or tour track runs through a fence on both sides of it.
## The library knows both (`Map.gateBetween`), so routes, zones and
## `vehicle_fenced` follow them. A gate destroyed by an animal stays one when
## the fence is rebuilt; a fence taken down takes its gate with it.
func is_gate(e: Vector3i) -> bool:
	if hand_gates.has(e):
		return true
	var cs := edge_cells(e)
	return (is_track(cs[0]) and is_track(cs[1])) or (is_road(cs[0]) and is_road(cs[1]))


## A gate stands, on its fence, between two neighboring cells.
func gate_between(a: Vector2i, b: Vector2i) -> bool:
	return _k.gate_between(a.x, a.y, b.x, b.y) != 0


## The gates built by hand (Vector3i edge -> true). Saved with the map
## (`"gates"`; before 2026-12-13 a reserve's were saved by Camp).
var hand_gates := {}
## Moves on whenever a gate is built or taken away, or the fences or
## crossings that make gates change (what `Gates` redraws by).
var gates_rev := 0

func set_hand_gate(e: Vector3i, on: bool) -> void:
	if on == hand_gates.has(e):
		return
	if on:
		hand_gates[e] = true
	else:
		hand_gates.erase(e)
	_gate_changed(e)


func _gate_changed(e: Vector3i) -> void:
	_push_gates()
	gates_rev += 1
	# The posts at its ends and those of the gates in line with it change.
	for k in [-1, 0, 1]:
		var o := e + (Vector3i(k, 0, 0) if e.z == 0 else Vector3i(0, k, 0))
		if edge_valid(o):
			_fence_changed(o)


## The gates built by hand, as [x, z, dir] rows (the save's "gates").
func gate_list() -> Array:
	var out: Array = []
	for e: Vector3i in hand_gates:
		out.append([e.x, e.y, e.z])
	out.sort()
	return out


## The edge next to `e` along its line: `k` -1 before it, 1 after it.
func edge_along(e: Vector3i, k: int) -> Vector3i:
	return e + (Vector3i(k, 0, 0) if e.z == 0 else Vector3i(0, k, 0))


## A standing fence section that is a gate.
func is_standing_gate(e: Vector3i) -> bool:
	return edge_valid(e) and edge_hp(e) > 0.0 and is_gate(e)


## The run of standing gates in line that `e` is part of, first to last
## (empty if `e` is no standing gate): leaves that open together.
func gate_run(e: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if not is_standing_gate(e):
		return out
	var a := e
	while is_standing_gate(edge_along(a, -1)):
		a = edge_along(a, -1)
	while is_standing_gate(a):
		out.append(a)
		a = edge_along(a, 1)
	return out


## Where a gate can be built (the Gate tool): two sections in line of one
## standing fence, `e` and the next (Gates.WIDE: a vehicle wants 4 m), with
## ground a vehicle can stand on at both sides of both. Not where one stands.
func can_place_gate(e: Vector3i) -> bool:
	for k in Gates.WIDE:
		var g := edge_along(e, k)
		if not edge_valid(g) or edge_hp(g) <= 0.0 or is_gate(g) or edge_kind(g) != edge_kind(e):
			return false
		for c in edge_cells(g):
			if not in_bounds(c) or is_water(c) or building_at(c) != null:
				return false
	return true


## Builds a gate on `e` and the sections after it in line (`can_place_gate`).
func place_gate(e: Vector3i) -> void:
	for k in Gates.WIDE:
		var g := edge_along(e, k)
		hand_gates[g] = true
		_gate_changed(g)


## Takes the gate on `e` away with the others of its run that were built: the
## fence stays.
func remove_gate(e: Vector3i) -> void:
	for g in gate_run(e):
		if hand_gates.erase(g):
			_gate_changed(g)


## The edge between two neighboring cells.
func edge_between(a: Vector2i, b: Vector2i) -> Vector3i:
	if a.x == b.x:
		return Vector3i(a.x, maxi(a.y, b.y), 0)
	return Vector3i(maxi(a.x, b.x), a.y, 1)


## Straight run of edges from corner `a` toward corner `b` along the longer axis.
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
			# Paid for like the rest, so it is put up now, not left as a hole to
			# pay for again.
			broken[e] = FENCE_HIGH
			if can_place_fence(e):
				broken.erase(e)
				_set_edge_kind(e, FENCE_HIGH)
				_set_edge_hp(e, float(FENCE_TYPES[FENCE_HIGH]["hp"]))
				_after_fence_change(edge_cells(e))
			_fence_changed(e)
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
	# Broken by an animal, it is rebuilt as the gate it was; taken down, the
	# gate goes with it.
	if not was_destroyed and hand_gates.erase(e):
		_gate_changed(e)
	gates_rev += 1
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


## Restores a damaged fence to full health, or rebuilds a destroyed one. False
## if it could not be rebuilt (something has been built across it since: the
## section is then forgotten).
func repair_fence(e: Vector3i) -> bool:
	damaged.erase(e)
	if edge_hp(e) > 0.0:
		_set_edge_hp(e, edge_max_hp(e))
		_fence_changed(e)
		fences_changed.emit()
		return true
	if broken.has(e):
		var kind := int(broken[e])
		broken.erase(e)
		if can_place_fence(e):
			_set_edge_kind(e, kind)
			_set_edge_hp(e, float(FENCE_TYPES[kind]["hp"]))
			_fence_changed(e)
			_after_fence_change(edge_cells(e))
			return true
		_fence_changed(e)
		fences_changed.emit()
	return false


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
	# through a pond, but a neighbor's fence along the same shore is not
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
		if not d.dead and not d.carried and d.exhibit_region() == r:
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


## Every edge a fence stands on: those between a cell and the one south of
## it (dir 0) row by row, then those between a cell and the one east of it.
## (The library lists them from its own copy: scanning both health arrays
## here took 6 ms.)
func all_fence_edges() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var codes: PackedInt32Array = _k.fence_edges()
	for code in codes:
		out.append(Vector3i(code & 4095, (code >> 12) & 4095, code >> 24))
	return out


## Closest fence edge to a world point within `tolerance` meters, or NO_EDGE.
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

# (The library's answers, `Map.canStep` and the rest in native/src/map.zig.
# `MapRef` has the same rules in GDScript, for the test.)

## A body against the fences (map.zig `bodyFence`): how far the fences reach
## into a body standing at world (x, z) facing `heading`, meters, 0 when it
## is clear. `shapes`: seven numbers a shape (front, back, half, round,
## pivot, angle, most; see map.zig `Shape`). `mode` what counts as a fence: BODY_ALL every one,
## BODY_GATES all but gates, BODY_OPEN all but gates standing open.
func body_fence(x: float, z: float, heading: float, shapes: PackedFloat64Array, mode := BODY_ALL) -> float:
	return _k.body_fence(x, z, heading, shapes, mode)


## Drive's valid positions in rings, nearest first. Returns x, z and heading
## or an empty array if none clears the fences.
func nearest_pose(points: PackedVector2Array, headings: PackedFloat64Array, shapes: PackedFloat64Array, mode: int) -> PackedFloat64Array:
	return _k.nearest_pose(points, headings, shapes, mode)


## A body mode with the buildings' outlines as walls (Matt, 2026-12-15:
## "Vehicles are still able to drive through people and buildings"): `fences`
## (BODY_ALL, BODY_GATES or BODY_OPEN) and every edge between a cell with a
## building and one without, except round the cells of `open` (a vehicle's
## own garage as it docks). map.zig `bodyWalls`.
func body_walls(fences: int, open: Building = null) -> int:
	if open == null:
		return _k.body_walls(fences, 0, 0, 0, 0)
	return _k.body_walls(fences, open.origin.x, open.origin.y, open.origin.x + open.size.x, open.origin.y + open.size.y)


## A vehicle approaching a tight bend or pulling away from a stop.
## Each point holds x, heading and z. See body_route.zig DriveWay.
func drive_way(at: Vector3, heading: float, to: Vector3, face: float, shape: PackedFloat64Array, mode: int, radius: float, stop: float) -> PackedVector3Array:
	return _k.drive_way(at.x, at.z, heading, to.x, to.z, face, shape, mode, radius, stop)


## The share (0 to 1) of a straight move from (x0, z0) facing h0 to (x1, z1)
## facing h1, turning evenly, that a body makes before a fence reaches
## further into it than where it set out. Every pose between is weighed
## (map.zig `bodySweep`), so neither a corner nor a turning nose passes a
## fence between two of them.
func body_sweep(x0: float, z0: float, h0: float, x1: float, z1: float, h1: float, shapes: PackedFloat64Array, mode := BODY_ALL) -> float:
	return _k.body_sweep(x0, z0, h0, x1, z1, h1, shapes, mode)


## The angle, radians, shape `which` of a body (a neck, a tail: shapes that
## bend) is drawn at so it stays off the fences: from its angle in `shapes`
## as far toward `want` as stays clear (map.zig `bodyBend`).
func body_bend(x: float, z: float, heading: float, shapes: PackedFloat64Array, which: int, want: float, mode := BODY_ALL) -> float:
	return _k.body_bend(x, z, heading, shapes, which, want, mode)


## Whether a body could stand at world (x, z) facing `heading` clear of the
## fences, its neck and tail bent as need be (map.zig `bodyFits`).
func body_fits(x: float, z: float, heading: float, shapes: PackedFloat64Array, mode := BODY_ALL) -> bool:
	return _k.body_fits(x, z, heading, shapes, mode) != 0


## Gates tells the library which gates stand open (`BODY_OPEN`).
func set_gate_open(e: Vector3i, open: bool) -> void:
	if edge_valid(e):
		_k.set_gate_open(e.z, e.y * n + e.x if e.z == 0 else e.y * (n + 1) + e.x, 1 if open else 0)


## Both cells are ground a dinosaur can stand on and no fence stands between them.
func can_step_ortho(a: Vector2i, b: Vector2i) -> bool:
	return _k.can_step_ortho(a.x, a.y, b.x, b.y) != 0


## Whether a dinosaur may step from `a` to the neighboring cell `b`.
## Diagonal steps need both side routes open, so nothing squeezes past a fence corner.
## Only for neighbors: cells further apart are never one step (a fence
## between them would not be seen), so anything that moves must go cell by cell.
func can_step(a: Vector2i, b: Vector2i) -> bool:
	return _k.can_step(a.x, a.y, b.x, b.y) != 0


## As can_step, also allowing an animal to leave ground that has become
## unwalkable. Even there a stride must stay on the map and clear fences.
func may_step(a: Vector2i, b: Vector2i) -> bool:
	return _k.may_step(a.x, a.y, b.x, b.y) != 0


## Whether a fence stands between two cells, whatever the ground is: for
## neighbors the section between them (any of the four round the shared
## corner for a diagonal), and always for cells further apart, which no
## single step may join.
func fenced(a: Vector2i, b: Vector2i) -> bool:
	return _k.fenced(a.x, a.y, b.x, b.y) != 0


func _neighborhood(cells: Array[Vector2i]) -> Array[Vector2i]:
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


## After a change to where a dinosaur or a vehicle can go at `cells`: the
## library is told and whoever keeps a route sees `graph_version` move.
## (Dinosaurs and vehicles have no graph to keep: their routes are searched
## on the map as it stands, `dino_path`, `vehicle_path`. The vehicles' engine
## grid, `vehicle_grid`, went on 2026-12-13.)
func _refresh_dino_graph(cells: Array[Vector2i]) -> void:
	for c in cells:
		if in_bounds(c):
			_push(idx_v(c))   # (told already where this file wrote it: for a writer outside it)
	graph_version += 1
	_regions_dirty = true


## Jeeps, trucks and buses can be here: open land, or a road bridge.
## What a vehicle's route weighs a step onto cell index `i` (`vehicle_path`):
## 1 on a road, OFFROAD_WEIGHT off it, BESIDE_BUILT times that next to a
## building, BETWEEN_BUILT times it with buildings on both sides. For the
## tests' reference graphs.
func wheel_weight(i: int) -> float:
	if road[i] == 1:
		return 1.0
	var c := Vector2i(i % n, i / n)
	var built := func(dx: int, dz: int) -> bool:
		var o := c + Vector2i(dx, dz)
		return in_bounds(o) and bld[o.y * n + o.x] != null
	if (built.call(-1, 0) and built.call(1, 0)) or (built.call(0, -1) and built.call(0, 1)):
		return OFFROAD_WEIGHT * BETWEEN_BUILT
	# Orthogonal neighbors only, as route.zig `weight`. A diagonal touch is
	# not "beside": counting it sent a bus the long way round a corner.
	if built.call(-1, 0) or built.call(1, 0) or built.call(0, -1) or built.call(0, 1):
		return OFFROAD_WEIGHT * BESIDE_BUILT
	return OFFROAD_WEIGHT


func is_drivable(c: Vector2i) -> bool:
	return _k.drivable(c.x, c.y) != 0


## Graph updates after a bridge goes up or comes down.
func _bridge_graphs(cells: Array[Vector2i]) -> void:
	var touched := _neighborhood(cells)
	_refresh_dino_graph(cells)
	_refresh_visitor_graph(touched)


func _refresh_visitor_graph(cells: Array[Vector2i]) -> void:
	for c in cells:
		if in_bounds(c):
			_push(idx_v(c))
	var area := _neighborhood(cells)
	_refresh_foot_graph(visitor_graph, area, is_visitor_cell)
	_refresh_foot_graph(staff_graph, area, is_staff_cell)
	graph_version += 1
	_regions_dirty = true


func _refresh_foot_graph(g: AStar2D, area: Array[Vector2i], stands: Callable) -> void:
	for a in area:
		var ia := idx_v(a)
		if stands.call(a):
			if not g.has_point(ia):
				g.add_point(ia, Vector2(a))
		elif g.has_point(ia):
			g.remove_point(ia)
	for a in area:
		var ia := idx_v(a)
		if not g.has_point(ia):
			continue
		for d in DIRS4:
			var b := a + d
			if not in_bounds(b):
				continue
			var ib := idx_v(b)
			if not g.has_point(ib):
				continue
			var want := fence_between(a, b) <= 0.0 and _deck_open(ia, ib, d.x == 0)
			var have := g.are_points_connected(ia, ib)
			if want and not have:
				g.connect_points(ia, ib)
			elif have and not want:
				g.disconnect_points(ia, ib)


## Route for a jeep between two cells, as world points. Empty if unreachable.
## The library finds it on the map itself (`vehicle_path`), by the rules the
## vehicles' old engine grid had: the cheapest way, a road cell costing 1 and any other
## OFFROAD_WEIGHT, no corner cut past water or a building, across a fence
## only through a gate (straight on, so the two points either side of it are
## moved over to the gate's middle: `_through_gates`). `bus`: never across a
## fence, gates included.
func vehicle_route(from: Vector2i, to: Vector2i, bus := false) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not is_drivable(from):
		from = nearest_walkable(from)
	if not is_drivable(to):
		to = nearest_walkable(to)
	if from == NO_CELL or to == NO_CELL:
		return out
	var ids := vehicle_path(idx_v(from), idx_v(to), bus)
	for id: int in ids:
		out.append(_k.cell_center(id % n, id / n))
	if not bus:
		_through_gates(ids, out)
	return out


## A vehicle goes through the middle of a gate: a gate built by hand is two
## sections wide, and the route crosses one of them. The two points either
## side of a crossing are moved along the fence to the middle of the run of
## gates (or, in a wide one such as a road's, at least `Gates.CLEAR` from its
## ends).
func _through_gates(ids: PackedInt64Array, out: Array[Vector3]) -> void:
	for k in range(1, ids.size()):
		var a := cell_of(ids[k - 1])
		var b := cell_of(ids[k])
		if absi(a.x - b.x) + absi(a.y - b.y) != 1 or not gate_between(a, b):
			continue
		var run := gate_run(edge_between(a, b))
		if run.is_empty():
			continue
		# Along the fence: x for an edge of fence_h (z == 0), z for one of fence_v.
		var along := 0 if run[0].z == 0 else 2
		var lo := float(run[0][0 if along == 0 else 1]) * Game.CELL
		var hi := lo + run.size() * Game.CELL
		var at: float = out[k][along]
		var want := clampf(at, lo + Gates.CLEAR, hi - Gates.CLEAR) if hi - lo > 2.0 * Gates.CLEAR else (lo + hi) * 0.5
		for j in [k - 1, k]:
			var p := out[j]
			p[along] = want
			out[j] = p


## The cells of the cheapest way for a vehicle between two cells (indices),
## both ends included: what the old `vehicle_grid.get_id_path` gave, as indices. Empty
## if there is none. `bus`: a bus's way, never across a fence.
func vehicle_path(from_id: int, to_id: int, bus := false) -> PackedInt64Array:
	if bus:
		return _k.bus_path(from_id, to_id, int(OFFROAD_WEIGHT))
	return _k.vehicle_path(from_id, to_id, int(OFFROAD_WEIGHT))


## The zone a ground vehicle at cell `c` can drive about in: cells of one zone
## are joined through gates, never over a fence. -1 where none can be.
func vehicle_zone(c: Vector2i) -> int:
	return _k.vehicle_zone(idx_v(c)) if in_bounds(c) else -1


## `vehicle_zone` of the nearest cell to `c` a vehicle can stand on (as
## `vehicle_route` takes its ends): -1 if there is none near.
func drive_zone(c: Vector2i) -> int:
	if not is_drivable(c):
		c = nearest_walkable(c)
	return -1 if c == NO_CELL else vehicle_zone(c)


## A vehicle at cell `a` can drive to cell `b` (each taken to the nearest
## ground it can stand on, as `vehicle_route` does), going through gates.
func vehicle_reaches(a: Vector2i, b: Vector2i) -> bool:
	if not is_drivable(a):
		a = nearest_walkable(a)
	if not is_drivable(b):
		b = nearest_walkable(b)
	if a == NO_CELL or b == NO_CELL:
		return false
	var za := vehicle_zone(a)
	return za >= 0 and za == vehicle_zone(b)


## Every standing gate on the map, built or made by a crossing.
func gate_edges() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for v: int in _k.gate_edges():
		out.append(Vector3i(v & 0xfff, (v >> 12) & 0xfff, (v >> 24) & 1))
	return out


## `fenced` for a vehicle: true if it may not go from cell `a` to cell `b`.
## Straight across a gate it may (`gates`; not the bus), across a corner only
## where no fence stands on its four edges.
func vehicle_fenced(a: Vector2i, b: Vector2i, gates := true) -> bool:
	return _k.vehicle_fenced(a.x, a.y, b.x, b.y, 1 if gates else 0) != 0


## The shortest way for a dinosaur (or anyone who walks where one can: stock,
## landscapers off the paths) between two cells (indices, `idx_v`), cell by
## cell with both ends: what the dinosaurs' old graph's `get_id_path` gave.
## Empty if there is none, one cell if the two are the same. Found by the
## library on the map as it stands (native/src/route.zig): no graph is
## asked, so it is right the moment an edit is made. A straight step costs
## 1 and a diagonal the square root of 2, as before, so the way is as short
## as the engine's, but where several are equally short it may be another.
func dino_path(from_id: int, to_id: int) -> PackedInt64Array:
	return _k.dino_path(from_id, to_id)


## The steps open to a dinosaur from cell `c`, a bit a neighbor (1 east,
## 2 west, 4 south, 8 north, 16 southeast, 32 southwest, 64 northeast,
## 128 northwest): `can_step` to each of the eight. 0 where it cannot stand.
func dino_steps(c: Vector2i) -> int:
	return _k.dino_steps(c.x, c.y)


# --- Paths, tour track, trees, buildings ---------------------------------------

func can_place_path(c: Vector2i) -> bool:
	return in_bounds(c) and not is_water(c) and building_at(c) == null and path[idx_v(c)] == 0 and track[idx_v(c)] == 0


## Roads go on dry, open ground; over a path they make a crossing.
func can_place_road(c: Vector2i) -> bool:
	return in_bounds(c) and not is_water(c) and building_at(c) == null and road[idx_v(c)] == 0 and track[idx_v(c)] == 0 and bridge[idx_v(c)] == 0


## A road is made of whole pieces, ROAD_WIDTH cells square. The piece round
## `c` can go down if every cell of it is road already or can take one (and
## at least one is new), so a road is never laid narrower than it should be.
func can_place_road_piece(c: Vector2i, planned := {}) -> bool:
	var fresh := false
	var lo := road_lo()
	var hi := road_hi()
	for dz in range(lo, hi):
		for dx in range(lo, hi):
			var t := c + Vector2i(dx, dz)
			if is_road(t) or planned.has(t):
				continue
			if not can_place_road(t):
				return false
			fresh = true
	return fresh


## The dragged cell of a whole piece: every cell of the piece around `c` is road.
## An even width has no single middle cell, so this is the anchor, not the center.
func is_road_core(c: Vector2i) -> bool:
	var lo := road_lo()
	var hi := road_hi()
	if c.x + lo < 0 or c.y + lo < 0 or c.x + hi - 1 >= n or c.y + hi - 1 >= n:
		return false
	for dz in range(lo, hi):
		for dx in range(lo, hi):
			if road[(c.y + dz) * n + (c.x + dx)] != 1:
				return false
	return true


## Lays the pieces of road round each cell of `line` that fit whole. Returns
## how many cells became road.
func lay_road(line: Array[Vector2i]) -> int:
	var cells: Array[Vector2i] = []
	var seen := {}
	for c in line:
		if not can_place_road_piece(c):
			continue
		var lo := road_lo()
		var hi := road_hi()
		for dz in range(lo, hi):
			for dx in range(lo, hi):
				var t := c + Vector2i(dx, dz)
				if not seen.has(t) and not is_road(t):
					seen[t] = true
					cells.append(t)
	add_roads(cells)
	return cells.size()


func add_roads(cells: Array[Vector2i]) -> void:
	var placed: Array[Vector2i] = []
	var trees_removed := false
	for c in cells:
		if not can_place_road(c):
			continue
		var i := idx_v(c)
		road[i] = 1
		_cell_fences_changed(c)
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
		if tree[i] != 0:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		_push(i)
		placed.append(c)
		_road_marks_dirty(c)
	if placed.is_empty():
		return
	graph_version += 1
	fences_changed.emit()  # gates may have appeared
	roads_changed.emit()
	if trees_removed:
		trees_changed.emit()


## Road markings depend on the road cells up to four away (a four-cell road's
## center line). The walk in the mesh caps at eight; four covers the piece.
func _road_marks_dirty(c: Vector2i) -> void:
	for dz in range(-4, 5):
		for dx in range(-4, 5):
			_surface_dirty(clampi(c.x + dx, 0, n - 1), clampi(c.y + dz, 0, n - 1))


## What lies on a cell changed: the ground there is drawn again, and bends
## (which are read off the cells round about) are worked out afresh.
func _surface_dirty(x: int, z: int) -> void:
	changes += 1
	terrain.mark_cell_dirty(x, z)


# --- Bends ---------------------------------------------------------------------
# A road four cells wide that turns a right angle is drawn, and driven, as a
# curve: a quarter ring round a point C one cell out from the inside corner,
# from BEND_IN to BEND_OUT cells from it, so the road keeps its width all the
# way round. Nothing is stored: a bend is read off `road` (the cells stay
# road cells; only the drawing and `Drive` know about the curve). Any other
# inside corner of road (a junction's, a wider road's) gets the inner quarter
# circle alone, a fillet.
#
# `bend_code(x, z)` is 0, or 1 + quadrant * 36 + iu * 6 + iv for a whole road
# bend, or 201 + the same for a road fillet. A tour track uses the same bend
# with span 4: 401 + quadrant * 16 + iu * 4 + iv, fillet 601 + the same.
# Quadrant bit 0: the bend lies to the west of C, bit 1: to the north.
# (iu, iv) is the cell's place counted from the notch cell (0, 0), the bare
# cell in the inside corner, whose far corner is C. In a whole road bend
# cells 1..4 are the road and 5 the ground just outside it. In a whole track
# bend cells 1..2 are the track and 3 the ground just outside it. The center
# line is the circle at BEND_MID (roads) or TRACK_BEND_MID (track).

const BEND_IN := 1.0
const BEND_OUT := 5.0
const BEND_MID := 3.0
const BEND_RADIX := 6
const BEND_FILLET := 201
const TRACK_BEND := 401
const TRACK_BEND_FILLET := 601
const TRACK_BEND_RADIX := 4
const TRACK_BEND_MID := 2.0


func bend_code(x: int, z: int) -> int:
	# Worked out by the library from its copy of the cells every time it is
	# asked (native/src/ground.zig, `bendCode`; the rule in GDScript is
	# `MapRef.bend_code`). Until 2026-12-13 the script kept its answers until a
	# surface changed.
	return _k.bend_code(x, z)


## The middle of the curve a road or track cell of a whole bend belongs to
## (world x, z), or Vector2.INF. Fillets and straight cells have none.
func bend_center(c: Vector2i) -> Vector2:
	var code := bend_code(c.x, c.y)
	if code == 0:
		return Vector2.INF
	var track_bend := code >= TRACK_BEND
	var radix := TRACK_BEND_RADIX if track_bend else BEND_RADIX
	if track_bend:
		if code >= TRACK_BEND_FILLET or track[c.y * n + c.x] == 0:
			return Vector2.INF
		code -= TRACK_BEND
	else:
		if code >= BEND_FILLET or road[c.y * n + c.x] == 0:
			return Vector2.INF
		code -= 1
	var span := radix * radix
	var q := code / span
	var sx := -1 if q & 1 else 1
	var sz := -1 if q & 2 else 1
	var gx := c.x - (code % span) / radix * sx
	var gz := c.y - (code % radix) * sz
	return Vector2(gx + (1 if sx < 0 else 0), gz + (1 if sz < 0 else 0)) * Game.CELL


## Makes single-width roads two lanes (old parks: roads used to be one cell
## wide). Each straight stretch grows a cell on both sides where the ground
## is free, then `widen_fourth` adds the fourth cell on the west or north side.
## A side hemmed in by a building, water, a path, track or a fence running
## alongside stays as it is, so a stretch may come out narrower, or stay
## single. Lone free cells are left (a lane one cell long is no use).
## New layouts (the demo and exercises) may clear ground as the road tool
## does. A saved park keeps its obstacles. Returns the cells added.
func widen_roads(keep_obstacles := true) -> int:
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
						if k < run.size() and _lane_free(run[k], run[k] + side, keep_obstacles) and not taken.has(run[k] + side):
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
			if taken.has(t) or not _lane_free(c, t, keep_obstacles):
				continue
			for e: Vector2i in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:
				if (is_road(t + e) or taken.has(t + e)) and is_road(c + e) and fence_between(t, t + e) <= 0.0:
					taken[t] = true
					add.append(t)
					break
	add_roads(add)
	return add.size() + widen_fourth(keep_obstacles)


## Laying a new road can clear trees and rocks and turn a fence into a
## gate. Widening an old one must do none of those, even at a corner or
## under a new strip of bridge. Use the building sites' 2.5 m limit for
## the rise across dry ground. A deck may cross open water.
func _free_for_widening(c: Vector2i, on_deck := false) -> bool:
	if not in_bounds(c) or is_bridge(c) or building_at(c) != null:
		return false
	var i := idx_v(c)
	if path[i] != 0 or track[i] != 0 or tree[i] != 0 or rock[i] != 0:
		return false
	if is_water(c):
		if not on_deck:
			return false
	elif terrain.cell_slope(c) >= 2.5:
		return false
	for edge in cell_edges(c):
		if edge_hp(edge) > 0.0 or broken.has(edge):
			return false
	return true


## One cell on the west or north side of every straight run that is exactly
## three cells wide, where the ground is free. That side is higher x or
## higher z, the same way a new piece extends. A road under a footbridge is left
## (the new cell would sit beside the deck). Runs that are not a clean three
## cells stay as they are. Idempotent: a four-cell road is not a three-edge.
## Returns the cells added.
func widen_fourth(keep_obstacles := true) -> int:
	var add: Array[Vector2i] = []
	var taken := {}
	for axis in 2:
		var along := Vector2i(1, 0) if axis == 0 else Vector2i(0, 1)
		var across := Vector2i(0, 1) if axis == 0 else Vector2i(1, 0)
		for z in n:
			for x in n:
				var c := Vector2i(x, z)
				if not _three_edge(c, along, across) or _three_edge(c - along, along, across):
					continue
				var run: Array[Vector2i] = []
				while _three_edge(c, along, across):
					run.append(c)
					c += along
				if run.size() < 2:
					continue
				var piece: Array[Vector2i] = []
				for k in run.size() + 1:
					# Preserve the gap between parallel roads in a saved park.
					if k < run.size() and (not keep_obstacles or not is_road(run[k] + across * 2)) \
							and _lane_free(run[k], run[k] + across, keep_obstacles) and not taken.has(run[k] + across):
						piece.append(run[k])
						continue
					if piece.size() >= 2:
						for r in piece:
							taken[r + across] = true
							add.append(r + across)
					piece.clear()
	# A corner notch, but never a fifth cell across a strip.
	for c: Vector2i in taken.keys():
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var t := c + d
			if taken.has(t) or not _lane_free(c, t, keep_obstacles):
				continue
			for e: Vector2i in [Vector2i(d.y, d.x), Vector2i(-d.y, -d.x)]:
				if not ((is_road(t + e) or taken.has(t + e)) and is_road(c + e)):
					continue
				if fence_between(t, t + e) > 0.0:
					continue
				if _count_span(t, e, taken) > ROAD_WIDTH:
					continue
				taken[t] = true
				add.append(t)
				break
	add_roads(add)
	return add.size()


## The positive edge of a straight three-cell road: road here and two cells
## to the negative side, clear one cell positive and three cells negative.
func _three_edge(c: Vector2i, along: Vector2i, across: Vector2i) -> bool:
	return is_road(c) and bridge[idx_v(c)] == 0 and not is_road(c + across) and is_road(c - across) and is_road(c - across * 2) and not is_road(c - across * 3) and (is_road(c + along) or is_road(c - along))


## How many cells wide the road across `across` would be if `t` were road,
## counting cells already chosen in `extra`.
func _count_span(t: Vector2i, across: Vector2i, extra: Dictionary) -> int:
	var neg := 0
	while neg < 8 and _span_cell(t - across * (neg + 1), extra):
		neg += 1
	var pos := 0
	while pos < 8 and _span_cell(t + across * (pos + 1), extra):
		pos += 1
	return neg + pos + 1


func _span_cell(t: Vector2i, extra: Dictionary) -> bool:
	return extra.has(t) or is_road(t)


## A road cell with no road on either side of it across the way it runs.
func _single_lane(c: Vector2i, along: Vector2i, across: Vector2i) -> bool:
	return is_road(c) and not is_road(c + across) and not is_road(c - across) and (is_road(c + along) or is_road(c - along)) and bridge[idx_v(c)] == 0


## Whether the road at `c` can grow into `t`.
func _lane_free(c: Vector2i, t: Vector2i, keep_obstacles: bool) -> bool:
	if keep_obstacles:
		return not is_road(t) and _free_for_widening(t)
	return can_place_road(t) and path[idx_v(t)] == 0 and fence_between(c, t) <= 0.0


## Takes up the road at `c`. A road stays whole pieces: every piece `c` is
## part of goes, and with them the cells no remaining piece covers, so what
## is left is cut clean across and never narrower than a road. (Roads from
## old parks that never were full width come up a cell at a time.) Road
## bridges are not touched; a footbridge over a removed cell comes down.
func remove_road(c: Vector2i) -> void:
	if not is_road(c) or bridge[idx_v(c)] & 3 == BRIDGE_ROAD:
		return
	var lo := road_lo()
	var hi := road_hi()
	# Anchors whose piece covers c: from -(hi-1) through -lo.
	var back_lo := -(hi - 1)
	var back_hi := -lo + 1
	var drop := {}
	for dz in range(back_lo, back_hi):
		for dx in range(back_lo, back_hi):
			if is_road_core(c + Vector2i(dx, dz)):
				drop[c + Vector2i(dx, dz)] = true
	var gone: Array[Vector2i] = [c]
	var seen := {c: true}
	for s: Vector2i in drop:
		for dz in range(lo, hi):
			for dx in range(lo, hi):
				var t := s + Vector2i(dx, dz)
				if seen.has(t):
					continue
				seen[t] = true
				var kept := false
				for ez in range(back_lo, back_hi):
					for ex in range(back_lo, back_hi):
						var u := t + Vector2i(ex, ez)
						if not drop.has(u) and is_road_core(u):
							kept = true
				if not kept:
					gone.append(t)
	for t in gone:
		var i := idx_v(t)
		if road[i] == 0 or bridge[i] & 3 == BRIDGE_ROAD:
			continue
		if bridge[i] & BRIDGE_OVER != 0:
			remove_bridge(t)
		road[i] = 0
		_push(i)
		_cell_fences_changed(t)
		_road_marks_dirty(t)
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
		bollard[i] = 0   # a stale mark from a path that went under water
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
		if tree[i] != 0:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		_push(i)
		placed.append(c)
		_surface_dirty(c.x, c.y)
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

func set_litter(values: PackedFloat32Array) -> void:
	var accepted: int = _k.set_litter(values)
	assert(accepted == 1)


func add_litter(c: Vector2i, amount: float) -> void:
	_k.add_litter(c.x, c.y, amount)


func litter_near(c: Vector2i) -> float:
	return _k.litter_near(c.x, c.y)


func sweep(c: Vector2i, amount: float) -> float:
	return _k.sweep(c.x, c.y, amount)


## Average litter per path tile and share of noticeably dirty tiles.
func litter_stats() -> Vector2:
	return _k.litter_stats()


func littered(threshold: float) -> PackedInt64Array:
	return _k.littered(staff_graph.get_point_ids(), threshold)


func remove_path(c: Vector2i) -> void:
	if not in_bounds(c) or path[idx_v(c)] == 0 or is_entrance_gate(c):
		return
	path[idx_v(c)] = 0
	if bollard[idx_v(c)] != 0:
		bollard[idx_v(c)] = 0
		bollard_version += 1
	_k.clear_litter(c.x, c.y)
	_push(idx_v(c))
	_surface_dirty(c.x, c.y)
	_refresh_visitor_graph([c])
	paths_changed.emit()


func can_place_track(c: Vector2i) -> bool:
	return is_walkable(c) and path[idx_v(c)] == 0 and track[idx_v(c)] == 0 and road[idx_v(c)] == 0


## `mid`: the cells are the line the jeeps follow (a single-width track);
## false for the other half of a wide track.
func add_tracks(cells: Array[Vector2i], mid := true) -> void:
	var trees_removed := false
	var any := false
	for c in cells:
		if not can_place_track(c):
			continue
		var i := idx_v(c)
		track[i] = 1
		track_mid[i] = 1 if mid else 0
		_cell_fences_changed(c)
		_road_marks_dirty(c)
		any = true
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
		if tree[i] != 0:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		_push(i)
		_surface_dirty(c.x, c.y)
	if any:
		fences_changed.emit()  # gates may have appeared
	if trees_removed:
		trees_changed.emit()


const TRACK_HALF: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]


## The new cells a two-cell-wide track along `line` would take: the line
## itself and, for each of its cells, the three to its east and south where
## they are free and no fence lies between.
func track_cells(line: Array[Vector2i]) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen := {}
	for c in line:
		if not (can_place_track(c) or (is_track(c) and bridge[idx_v(c)] == 0)):
			continue
		if not is_track(c) and not seen.has(c):
			seen[c] = true
			out.append(c)
		var open := [false, false]
		for k in 3:
			var t := c + TRACK_HALF[k]
			var ok := can_place_track(t) or is_track(t)
			if k < 2:
				ok = ok and fence_between(c, t) <= 0.0
				open[k] = ok
			else:
				ok = ok and open[0] and open[1] and fence_between(c + TRACK_HALF[0], t) <= 0.0 and fence_between(c + TRACK_HALF[1], t) <= 0.0
			if ok and not is_track(t) and not seen.has(t):
				seen[t] = true
				out.append(t)
	return out


## Lays tour track two cells wide along `line` (the line the jeeps follow).
## Returns how many cells became track.
func lay_track(line: Array[Vector2i]) -> int:
	var cells := track_cells(line)
	add_tracks(cells, false)
	for c in line:
		if is_track(c) and bridge[idx_v(c)] == 0:
			track_mid[idx_v(c)] = 1
			_push(idx_v(c))
	return cells.size()


## Old parks' track was one cell wide: its other half is added where the
## ground is free. Returns the cells added.
func widen_tracks() -> int:
	var line: Array[Vector2i] = []
	for i in n * n:
		if track_mid[i] == 1 and bridge[i] == 0:
			line.append(Vector2i(i % n, i / n))
	return lay_track(line)


## Whether the track is two cells wide at line cell `c`.
func track_wide(c: Vector2i) -> bool:
	return is_track(c + TRACK_HALF[0]) and is_track(c + TRACK_HALF[1]) and is_track(c + TRACK_HALF[2])


## Where a tour jeep drives past line cell `c`: the middle of the track.
## On a whole bend that point is pulled onto the center circle. A straight
## cell, a bridge and a fillet stay where they were.
func track_point(c: Vector2i) -> Vector3:
	var p := cell_center(c)
	if track_wide(c):
		p.x += Game.CELL * 0.5
		p.z += Game.CELL * 0.5
		p.y = ground_y(p.x, p.z)
	var center := bend_center(c)
	if center != Vector2.INF and is_track(c):
		var off := Vector2(p.x, p.z) - center
		var len := off.length()
		if len > 0.001:
			off = off / len * TRACK_BEND_MID * Game.CELL
			p.x = center.x + off.x
			p.z = center.y + off.y
			p.y = ground_y(p.x, p.z)
	return p


## Takes up the track at `c`: its whole width (the line cells whose track it
## is part of, and their other halves that no remaining line cell needs).
func remove_track(c: Vector2i) -> void:
	if not is_track(c) or bridge[idx_v(c)] != 0:
		return
	var mids: Array[Vector2i] = []
	if track_mid[idx_v(c)] == 1:
		mids.append(c)
	for o in TRACK_HALF:
		var m := c - o
		if in_bounds(m) and track_mid[idx_v(m)] == 1 and bridge[idx_v(m)] == 0:
			mids.append(m)
	var gone: Array[Vector2i] = [c]
	for m in mids:
		track_mid[idx_v(m)] = 0
		gone.append(m)
	for m in mids:
		for o in TRACK_HALF:
			var t := m + o
			if not is_track(t) or track_mid[idx_v(t)] == 1 or bridge[idx_v(t)] != 0:
				continue
			var needed := false
			for o2 in TRACK_HALF:
				var m2 := t - o2
				needed = needed or (in_bounds(m2) and track_mid[idx_v(m2)] == 1)
			if not needed:
				gone.append(t)
	for t in gone:
		track[idx_v(t)] = 0
		track_mid[idx_v(t)] = 0
		_push(idx_v(t))
		_cell_fences_changed(t)
		_road_marks_dirty(t)
	fences_changed.emit()


## The loop a tour jeep drives from `start`: follows the track until it dead-ends
## (then returns the same way) or comes back round to the start.
func tour_route(start: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_track(start):
		return out
	if track_mid[idx_v(start)] == 0:
		# Beside the line (the track's other half): step across to it.
		for o in TRACK_HALF:
			if in_bounds(start - o) and track_mid[idx_v(start - o)] == 1:
				start = start - o
				break
	if track_mid[idx_v(start)] == 0:
		return out
	var seen := {start: true}
	out.append(start)
	var cur := start
	var last_dir := Vector2i.ZERO
	while true:
		var next := NO_CELL
		# Last step first, then the orthogonal neighbors, then the diagonals.
		# A diagonal step is the line itself: skip it while an unseen
		# orthogonal track cell is still there, so a corner is not cut.
		var dirs: Array[Vector2i] = []
		if last_dir != Vector2i.ZERO:
			dirs.append(last_dir)
		dirs.append_array(DIRS4)
		dirs.append_array(DIRS8)
		for d in dirs:
			var step := cur + d
			if not in_bounds(step) or track_mid[idx_v(step)] != 1 or seen.has(step):
				continue
			if absi(d.x) + absi(d.y) != 1:
				var ortho := false
				for s in DIRS4:
					var beside := cur + s
					if in_bounds(beside) and track_mid[idx_v(beside)] == 1 and not seen.has(beside):
						ortho = true
						break
				if ortho:
					continue
			next = step
			last_dir = d
			break
		if next == NO_CELL:
			break
		seen[next] = true
		out.append(next)
		cur = next
	var closes := out.size() > 3 and maxi(absi(cur.x - start.x), absi(cur.y - start.y)) == 1
	if closes:
		out.append(start)
	else:
		for i in range(out.size() - 2, -1, -1):
			out.append(out[i])
	return out


## Giant trees (Matt, 2026-12-10: taller trees only the Brachiosaurus can
## reach). `tree` holds TREE or TREE_GIANT on a cell. A giant's crown begins
## about `GIANT_CROWN` meters up, so only an animal whose head comes to
## `GIANT_REACH` feeds from one (`Dinosaur.reaches_giants`), and no two stand
## within `GIANT_GAP` cells of each other: their crowns are 8 m across.
const TREE := 1
const TREE_GIANT := 2
const GIANT_CROWN := 9.0
const GIANT_REACH := 7.0
const GIANT_GAP := 2
const GIANT_TOP := 17.0


func can_place_tree(c: Vector2i, kind := TREE) -> bool:
	if not (is_walkable(c) and path[idx_v(c)] == 0 and track[idx_v(c)] == 0 and road[idx_v(c)] == 0 and tree[idx_v(c)] == 0 and rock[idx_v(c)] == 0):
		return false
	return kind != TREE_GIANT or not giant_near(c, GIANT_GAP)


func is_giant(c: Vector2i) -> bool:
	return in_bounds(c) and tree[idx_v(c)] == TREE_GIANT


## Whether a giant tree stands within `r` cells of `c` (the cell itself too).
func giant_near(c: Vector2i, r: int) -> bool:
	return _k.giant_near(c.x, c.y, r) != 0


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


func add_tree(c: Vector2i, notify := true, kind := TREE) -> bool:
	if not can_place_tree(c, kind):
		return false
	tree[idx_v(c)] = kind
	_tree_changed(c)
	_surface_dirty(c.x, c.y)
	if notify:
		trees_changed.emit()
	return true


func remove_tree(c: Vector2i) -> void:
	if in_bounds(c) and tree[idx_v(c)] != 0:
		tree[idx_v(c)] = 0
		_tree_changed(c)
		_surface_dirty(c.x, c.y)
		trees_changed.emit()


# --- Line of sight -----------------------------------------------------------

## How much of the light one cell of trees lets through, how high a tree
## stands over its ground, and the least that still counts as seeing.
const SIGHT_TREE := 0.78
const SIGHT_TREE_TOP := 8.0
const SIGHT_MIN := 0.06

## Tests that write `tree` themselves call `_sight_cache.clear()` afterward,
## which hands the library the trees again. (The name is from when answers
## were remembered here: the library walks a line in less time than the
## memory took to ask, so nothing is kept any more.)
class SightCache:
	var map: ParkMap
	func clear() -> void:
		if map != null and map._k != null:
			map._k.set_trees(map.tree)

var _sight_cache := SightCache.new()
var sight_asked := 0           # how many lines were asked for, for measuring


## How well `target` can be seen from `eye` (world points), 0..1: every cell
## of trees the line passes under the treetops dims it (a giant's trunk is
## bare: only its crown, high up, is in the way), and ground higher than the
## line (a hill, a bank) hides it. From high up (a tower, a balloon) the line
## clears the trees, and a tall animal's head shows over them. The line is
## walked cell by cell every time, in the library (`Map.sight` in
## native/src/map.zig, `MapRef.sight` for the test).
func sight(eye: Vector3, target: Vector3) -> float:
	sight_asked += 1
	return _k.sight(eye, target)


## Fraction of the land cells within `r` of `c` that hold a tree.
func tree_fraction(c: Vector2i, r: int) -> float:
	return _k.tree_fraction(c.x, c.y, r)


## The share of region `r`'s dry land that is trees (any kind), kept until
## a tree, the ground or the regions change. What an animal in an exhibit
## feels as cover (`Dinosaur.cover`) and what Paula plants toward.
func region_tree_share(r: int) -> float:
	var counts := region_tree_counts(r)
	return float(counts.y) / maxf(1.0, counts.x)


## Dry land cells and tree cells of region `r`, as Vector2i(land, trees).
func region_tree_counts(r: int) -> Vector2i:
	ensure_regions()
	if not region_cells.has(r):
		return Vector2i.ZERO
	var cells: PackedInt32Array = region_cells[r]
	var key := Vector3i(changes, cells.size(), cells[0] if cells.size() > 0 else -1)
	var kept: Array = _tree_share.get(r, [])
	if not kept.is_empty() and kept[0] == key:
		return kept[1]
	var land := 0
	var trees := 0
	for i in cells:
		if water[i] == 0:
			land += 1
			if tree[i] != 0:
				trees += 1
	var out := Vector2i(land, trees)
	_tree_share[r] = [key, out]
	return out


## `moving`: a building being moved. Its own cells, and the footpaths laid
## inside it, count as clear ground: it will have left them.
func footprint_ok(origin: Vector2i, size: Vector2i, moving: Building = null) -> bool:
	if footprint_fenced(origin, size):
		return false
	var lo := INF
	var hi := -INF
	var own := Rect2i(moving.origin, moving.size) if moving != null else Rect2i()
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			var c := Vector2i(x, z)
			if not in_bounds(c):
				return false
			var i := idx_v(c)
			if moving != null and own.has_point(c) and (bld[i] == moving or (bld[i] == null and moving.data.has("walks"))):
				if water[i] != 0 or bridge[i] != 0 or track[i] == 1 or road[i] == 1:
					return false
			elif not is_walkable(c) or path[i] == 1 or track[i] == 1 or road[i] == 1:
				return false
			var h := terrain.cell_height(c)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return hi - lo < 2.5


## Whether a fence (standing, or destroyed and waiting to be rebuilt) runs
## between two cells of the footprint. No building stands over one (Matt,
## 2026-12-13: a Viewing Tower could be put halfway over a fence); a fence
## along the footprint's edge is fine.
func footprint_fenced(origin: Vector2i, size: Vector2i) -> bool:
	for z in range(origin.y, origin.y + size.y):
		for x in range(origin.x, origin.x + size.x):
			if x > origin.x and has_fence(Vector3i(x, z, 1)):
				return true
			if z > origin.y and has_fence(Vector3i(x, z, 0)):
				return true
	return false


## Whether a cell beside the footprint (not diagonal) satisfies `test`. With
## `front` (a turn, 0-3), only the cells along the side a building turned so
## faces (Building.FRONTS): the side its door is on.
func _footprint_touches(origin: Vector2i, size: Vector2i, test: Callable, moving: Building = null, front := -1) -> bool:
	var own := Rect2i(moving.origin, moving.size) if moving != null and moving.data.has("walks") else Rect2i()
	for z in range(origin.y - 1, origin.y + size.y + 1):
		for x in range(origin.x - 1, origin.x + size.x + 1):
			var inside_x := x >= origin.x and x < origin.x + size.x
			var inside_z := z >= origin.y and z < origin.y + size.y
			if inside_x == inside_z:
				continue
			if front >= 0 and not Building.on_front(origin, size, front, Vector2i(x, z)):
				continue
			if own.has_point(Vector2i(x, z)):
				continue   # a footpath of the building being moved: it goes with it
			if test.call(Vector2i(x, z)):
				return true
	return false


## Whether `o`, a cell beside the footprint, is a path guests can step from
## into it: one behind a fence is no door (access_cells would find none).
func is_path_door(origin: Vector2i, size: Vector2i, o: Vector2i) -> bool:
	if not is_staff_cell(o):
		return false
	var c := Vector2i(clampi(o.x, origin.x, origin.x + size.x - 1), clampi(o.y, origin.y, origin.y + size.y - 1))
	return fence_between(c, o) <= 0.0


## A path beside the footprint that guests can step from into it (`is_path_door`);
## with `front`, on the building's front (see _footprint_touches).
func footprint_touches_path(origin: Vector2i, size: Vector2i, moving: Building = null, front := -1) -> bool:
	return _footprint_touches(origin, size, func(o: Vector2i) -> bool: return is_path_door(origin, size, o), moving, front)


func footprint_touches_track(origin: Vector2i, size: Vector2i) -> bool:
	return _footprint_touches(origin, size, is_track)


## A road beside the footprint; with `front`, on the building's front.
func footprint_touches_road(origin: Vector2i, size: Vector2i, front := -1) -> bool:
	return _footprint_touches(origin, size, is_road, null, front)


func place_building(b: Building) -> void:
	var cells := b.cells()
	var trees_removed := false
	for c in cells:
		var i := idx_v(c)
		bld[i] = b
		built[i] = _built_code(b, c)
		if bollard[i] != 0:
			bollard[i] = 0
			bollard_version += 1
		_surface_dirty(c.x, c.y)
		if rock[i] != 0:
			rock[i] = 0
			_tree_changed(c)
		if tree[i] != 0:
			tree[i] = 0
			_tree_changed(c)
			trees_removed = true
		_push(i)
	_refresh_dino_graph(cells)
	_refresh_visitor_graph(cells)
	if trees_removed:
		trees_changed.emit()


func remove_building(b: Building) -> void:
	var cells := b.cells()
	for c in cells:
		if bld[idx_v(c)] == b:
			bld[idx_v(c)] = null
			built[idx_v(c)] = 0
			_push(idx_v(c))
			_surface_dirty(c.x, c.y)
	_refresh_dino_graph(cells)
	_refresh_visitor_graph(cells)


## `built` for a cell under building `b` (null for none): 0 none, 1 a
## building, 2 a building that opens the ground there for stairs going down
## (`Building.opens_ground`: the ground's mesh leaves a hole, Terrain.SURFACE_HOLE).
static func _built_code(b: Building, c: Vector2i) -> int:
	if b == null:
		return 0
	return 2 if b.opens_ground(c) else 1


## `access_cells`' answers while the map's cells and fences stand as they are:
## building id -> [its origin, size, turn, {kind -> cells}]. (Working them out
## each time was a millisecond a frame in a full park.)
var _access := {}
var _access_rev := -1


## Free cells next to a building's footprint, not separated from it by a fence.
## kind: "visitor" (path cells), "staff", "track", "road" or "dino" (walkable cells).
## The answer is the caller's own array.
func access_cells(b: Building, kind: String) -> Array[Vector2i]:
	var rev: int = _k.layout_rev()
	if rev != _access_rev:
		_access_rev = rev
		_access.clear()
	var id := b.get_instance_id()
	var kept: Array = _access.get(id, [])
	if kept.is_empty() or kept[0] != b.origin or kept[1] != b.size or kept[2] != b.rot:
		kept = [b.origin, b.size, b.rot, {}]
		_access[id] = kept
	var by_kind: Dictionary = kept[3]
	if not by_kind.has(kind):
		by_kind[kind] = _access_cells(b, kind)
	var out: Array[Vector2i] = []
	out.assign(by_kind[kind])
	return out


func _access_cells(b: Building, kind: String) -> Array[Vector2i]:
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
				"staff":
					if is_staff_cell(o):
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
	if c.x < 0 or c.y < 0 or c.x >= n or c.y >= n:
		return -1
	if _regions_dirty:
		ensure_regions()
	return region[c.y * n + c.x]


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
## the entrance: any dinosaur in such a region is loose among the guests. Its
## shore is its dry cells beside unfenced water, its fresh shore those beside
## water that is not sea (the water joined to the map's edge), and it is
## weak if any fence on its edge is basic. The library floods (`Map.flood`
## in native/src/map.zig: under a millisecond where this took 40 to 85) and
## these arrays are its answer, so a region has the same number in a kernel.
## (`MapRef.flood` is the same in GDScript, for the test.)
func ensure_regions() -> void:
	if not _regions_dirty:
		return
	_regions_dirty = false
	var t0 := Sim.clock()
	region = _k.region_grid()
	sea = _k.sea_grid()
	var info: PackedInt32Array = _k.region_info()
	var count := info[0]
	region_largest = info[1]
	region_cells.clear()
	region_public.clear()
	region_shore.clear()
	region_weak.clear()
	fresh_shore.clear()
	var at := 5 + count * 5
	var shore_at := at + info[2]
	var fresh_at := shore_at + info[3]
	for r in count:
		var head := 5 + r * 5
		region_public[r] = info[head] != 0
		if info[head + 1] != 0:
			region_weak[r] = true
		region_cells[r] = info.slice(at, at + info[head + 2])
		at += info[head + 2]
		region_shore[r] = info.slice(shore_at, shore_at + info[head + 3])
		shore_at += info[head + 3]
		fresh_shore[r] = info.slice(fresh_at, fresh_at + info[head + 4])
		fresh_at += info[head + 4]
	Sim.charge("map.regions", t0)


## Water an animal can drink: any in a park, only water that is not sea in a
## nature reserve (Matt, 2026-12-10).
func is_fresh(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var i := idx_v(c)
	return water[i] == 1 and sea[i] == 0


func is_sea(c: Vector2i) -> bool:
	return in_bounds(c) and sea[idx_v(c)] == 1


## The banks of region `r` where its animals can drink.
func drink_shore(r: int) -> PackedInt32Array:
	if Game.reserve:
		return fresh_shore.get(r, PackedInt32Array())
	return region_shore.get(r, PackedInt32Array())


func _visitor_reachable() -> Dictionary:
	var out := {}
	var stack: Array[int] = []
	# Only gates guests come in by: a second entrance with no path to the first
	# lets nobody in, so the ground round it is not public.
	for g in open_gates():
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
	var drowned: Array[Vector2i] = []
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
				_push(i)
				continue
			if w == 1:
				track[i] = 0
				track_mid[i] = 0
				if road[i] == 1:
					drowned.append(c)
				if tree[i] != 0:
					tree[i] = 0
					_tree_changed(c)
					trees_removed = true
				if path[i] == 1 and not is_entrance_gate(c):
					path[i] = 0
					paths_removed = true
			_push(i)
	if changed.is_empty():
		return
	for c in drowned:
		remove_road(c)   # the whole piece of road goes with it
	_refresh_dino_graph(changed)
	_refresh_visitor_graph(changed)
	if trees_removed:
		trees_changed.emit()
	if paths_removed:
		paths_changed.emit()


func _cell_surface(x: int, z: int) -> int:
	# The library reads its copy of the cells (native/src/ground.zig, `surface`):
	# a bridge, road, crossing, path, track, worn ground or a hole under a
	# building (`built` 2), the forest floor, or nothing. `MapRef.cell_surface`
	# is the rule in GDScript.
	return _k.surface_at(x, z)


## The compass point ("north-east") of the direction (dx, dz) on the ground.
## North is +Z and east is -X: the landing is in the south at low z, and the
## map and the opening view show +Z up the screen with +X to the left. Every
## text that names a direction must use this.
static func compass(dx: float, dz: float) -> String:
	var names := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	return names[posmod(roundi(atan2(-dx, dz) / (PI / 4.0)), 8)]
