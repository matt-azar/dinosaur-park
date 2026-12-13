class_name Fishery
extends Node3D
## The fish in the island's water (Matt, 2026-12-11: "make fish a real resource
## shared by Deinosuchus, Spinosaurus and Quetzalcoatlus. Show fish in the water
## that get depleted over time"; `Game.fishery`). The figures are ours.
##
## Water is split into patches of PATCH cells square, as the pasture is. A
## patch holds at most KG_PER_CELL kilograms of fish for each cell of water in
## it (`capacity`), and what is left grows back toward that along a logistic
## curve at GROWTH a day (`stock`): fast when a patch is half fished, slowly
## when it is nearly empty or nearly full. So a pool gives most when it is
## kept about half full: a pool of `WaterHabitat.REQUIRED` cells feeds the
## fish share of one Spinosaurus, the `LIKED` size two or three fishers.
## Only patches that have been fished are kept (and saved); the rest are full.
##
## Every catch (`catch_at`) takes from the patch the fisher is in or beside: a
## Spinosaurus or Deinosuchus swimming, a Quetzalcoatlus on the bank. How
## likely a catch is goes with how full the patch is (`density`). A fisher
## that keeps missing gives up on fish for a while and eats meat
## (`Dinosaur.fish_poor`), and next time goes to the patch with most fish.
##
## Drawn: fish swim in circles just under the surface near the camera and now
## and then leap clear, as many in a patch as its stock (`_draw`, one
## MultiMesh, `shaders/fish.gdshader`). Nothing is drawn headless.

const PATCH := 8              # cells: a patch of water is this many square (16 m)
const KG_PER_CELL := 10.0     # kilograms of fish a cell of water holds at most
const GROWTH := 0.35          # a day: the logistic rate the stock grows back at
const SEED := 0.04            # share of a patch's fish that always survive to breed again
const CATCH_ODDS := 1.6       # the chance of a catch is the patch's density times this
const SHOW_REACH := 80.0      # meters from the camera fish are drawn within
const FISH_PER_CELL := 0.22   # fish drawn per deep cell of a full patch
const MOST := 600             # fish drawn at once

var clock := 0.0              # game-seconds the fish have known (saved)
var _stock := {}              # patch -> Vector2(kg then, clock then), only patches fished
var _cap := {}                # patch -> kilograms at most (cached for `_cap_version`)
var _cap_version := -1
var _deep := {}               # patch -> Array[Vector2i] cells deep enough to draw fish in
var caught := 0.0             # kilograms caught since the park was loaded (not saved)
var _mm: MultiMeshInstance3D
var _draw_t := 0.0


func _ready() -> void:
	Sim.register("fishery", self)
	if DisplayServer.get_name() == "headless":
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# A MultiMesh with custom data but no colors gets the custom data as its color.
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _fish_mesh()
	mm.instance_count = MOST
	mm.visible_instance_count = 0
	_mm = MultiMeshInstance3D.new()
	_mm.multimesh = mm
	_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mm.custom_aabb = AABB(Vector3(-4000, -50, -4000), Vector3(8000, 100, 8000))
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/fish.gdshader")
	mat.set_shader_parameter("water_y", Game.WATER_LEVEL)
	_mm.material_override = mat
	add_child(_mm)


## The fish's clock runs on the tick (slot "fishery"): what a patch holds
## follows from it (`stock`).
func sim_tick(dt: float) -> void:
	clock += dt


## The fish near the camera, drawn afresh twice a second of real time.
func draw_frame(delta: float, _alpha: float) -> void:
	if _mm == null:
		return
	_draw_t -= delta
	if _draw_t <= 0.0:
		_draw_t = 0.5
		_draw()


static func patch_of(c: Vector2i) -> Vector2i:
	return Vector2i(c.x / PATCH, c.y / PATCH)


## Kilograms of fish patch `p` holds when nobody fishes it: KG_PER_CELL for
## each cell of open water in it.
func capacity(p: Vector2i) -> float:
	var map := Game.map
	if _cap_version != map.graph_version:
		_cap_version = map.graph_version
		_cap.clear()
		_deep.clear()
	var have: Variant = _cap.get(p)
	if have != null:
		return have
	var n := 0
	for z in range(p.y * PATCH, mini(p.y * PATCH + PATCH, map.n)):
		for x in range(p.x * PATCH, mini(p.x * PATCH + PATCH, map.n)):
			if map.water[z * map.n + x] == 1:
				n += 1
	var kg := n * KG_PER_CELL
	_cap[p] = kg
	return kg


## Kilograms of fish in patch `p` now.
func stock(p: Vector2i) -> float:
	var k := capacity(p)
	if k <= 0.0:
		return 0.0
	var e: Variant = _stock.get(p)
	if e == null:
		return k
	var v := e as Vector2
	var n0 := clampf(v.x, k * SEED, k)
	var t := (clock - v.y) / Game.DAY_LENGTH
	# The logistic curve from n0, t days on.
	return k / (1.0 + (k / n0 - 1.0) * exp(-GROWTH * t))


## How full the patch that cell `c` lies in is, 0..1 (0 where it has no water).
func density(c: Vector2i) -> float:
	var p := patch_of(c)
	var k := capacity(p)
	return stock(p) / k if k > 0.0 else 0.0


## A fisher at the water cell `c` tries for up to `want` kilograms: what it
## caught, 0 for a miss.
func catch_at(c: Vector2i, want: float) -> float:
	var p := patch_of(c)
	var k := capacity(p)
	if k <= 0.0:
		return 0.0
	var have := stock(p)
	if Animals.rng.randf() >= minf(1.0, have / k * CATCH_ODDS):
		return 0.0
	var got := minf(want, have - k * SEED)
	if got <= 0.0:
		return 0.0
	_stock[p] = Vector2(have - got, clock)
	caught += got
	return got


## Of the water cells in `cells`, the one whose patch has the most fish for
## the walk or swim to it from `from` (cells, each about a twentieth of a full
## patch less), or NO_CELL. Looks at no more than `tries` of them.
func best_of(cells: Array, from: Vector2i, tries := 24) -> Vector2i:
	var best := ParkMap.NO_CELL
	var best_s := -INF
	var n := cells.size()
	if n == 0:
		return best
	for k in mini(tries, n):
		var c: Vector2i = cells[k if n <= tries else Animals.rng.randi() % n]
		var s := density(c) - sqrt(float(c.distance_squared_to(from))) / 400.0
		if s > best_s:
			best_s = s
			best = c
	return best


## Fish in the water `cells` (a pool) as a share of what it holds at most, and
## its kilograms: Vector2(share, kg). Each patch counted once.
func pool_stock(cells: Array) -> Vector2:
	var seen := {}
	var kg := 0.0
	var most := 0.0
	for c: Vector2i in cells:
		var p := patch_of(c)
		if seen.has(p):
			continue
		seen[p] = true
		kg += stock(p)
		most += capacity(p)
	return Vector2(kg / most if most > 0.0 else 0.0, kg)


## Fish in the water within `reach` cells of `c`, as pool_stock.
func near(c: Vector2i, reach: int) -> Vector2:
	var kg := 0.0
	var most := 0.0
	var a := patch_of(c - Vector2i(reach, reach))
	var b := patch_of(c + Vector2i(reach, reach))
	for pz in range(maxi(0, a.y), b.y + 1):
		for px in range(maxi(0, a.x), b.x + 1):
			var p := Vector2i(px, pz)
			kg += stock(p)
			most += capacity(p)
	return Vector2(kg / most if most > 0.0 else 0.0, kg)


## Words for how full the water near an animal is, for its inspector.
func near_text(c: Vector2i, reach: int) -> String:
	var f := near(c, reach)
	if f.y < 1.0:
		return "No fish in the water nearby."
	var how := "plentiful" if f.x > 0.75 else ("thinning" if f.x > 0.4 else "fished out")
	return "Fish nearby: about %d kg, %s." % [roundi(f.y), how]


## The whole island: Vector2(share of what its water holds, kg). Only the
## fished patches can be under full, so this costs one pass over the map's
## patches for the capacity (kept until the water changes) and one over them.
func island_stock() -> Vector2:
	var map := Game.map
	var most := 0.0
	var short := 0.0
	var side := ceili(map.n / float(PATCH))
	for pz in side:
		for px in side:
			most += capacity(Vector2i(px, pz))
	for p: Vector2i in _stock:
		short += capacity(p) - stock(p)
	return Vector2((most - short) / most if most > 0.0 else 0.0, most - short)


func to_dict() -> Dictionary:
	var rows := []
	for p: Vector2i in _stock:
		var k := capacity(p)
		var now := stock(p)
		if now < k * 0.995:
			rows.append([p.x, p.y, snappedf(now, 0.1)])
	return {"clock": clock, "stock": rows}


func from_dict(d: Dictionary) -> void:
	clock = float(d.get("clock", 0.0))
	_stock.clear()
	for row: Array in d.get("stock", []):
		_stock[Vector2i(int(row[0]), int(row[1]))] = Vector2(float(row[2]), clock)


## Drawing: the patches near the camera, as many fish in each as it holds.
func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	var mm := _mm.multimesh
	if cam == null or Game.map == null or Game.indoors:
		mm.visible_instance_count = 0
		return
	var map := Game.map
	var eye := cam.global_position
	var focus := eye
	# The strategy camera looks down from high up: fish only show close to it.
	var ground_y := maxf(map.terrain.height_at(eye.x, eye.z), Game.WATER_LEVEL)
	if eye.y - ground_y > SHOW_REACH * 1.2:
		mm.visible_instance_count = 0
		return
	var c0 := map.world_to_cell(focus)
	var reach := ceili(SHOW_REACH / (2.0 * PATCH))
	var p0 := patch_of(c0)
	var n := 0
	var y := Game.WATER_LEVEL
	for pz in range(p0.y - reach, p0.y + reach + 1):
		for px in range(p0.x - reach, p0.x + reach + 1):
			var p := Vector2i(px, pz)
			if px < 0 or pz < 0 or capacity(p) <= 0.0:
				continue
			var mid := map.cell_center(Vector2i(px * PATCH + PATCH / 2, pz * PATCH + PATCH / 2))
			if Vector2(mid.x - eye.x, mid.z - eye.z).length() > SHOW_REACH + PATCH:
				continue
			var deep := _deep_cells(p)
			if deep.is_empty():
				continue
			var count := roundi(deep.size() * FISH_PER_CELL * stock(p) / capacity(p))
			for k in count:
				if n >= MOST:
					break
				var h := hash(Vector3i(px, pz, k))
				var c: Vector2i = deep[h % deep.size()]
				var at := map.cell_center(c)
				var s := 1.0 + float((h >> 8) % 100) / 100.0 * 0.8
				var radius := 0.8 + float((h >> 15) % 100) / 100.0 * 1.6
				var speed := (0.25 + float((h >> 3) % 100) / 100.0 * 0.35) * (1.0 if h & 1 else -1.0)
				var depth := 0.32 + float((h >> 20) % 100) / 100.0 * 0.2
				# Matt, 2026-12-12: a leap is to be rare, about one now and then in a pond.
				var leaps := 1.0 if (h >> 11) % 25 == 0 else 0.0
				mm.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * s), Vector3(at.x, y - depth, at.z)))
				mm.set_instance_color(n, Color.WHITE)
				mm.set_instance_custom_data(n, Color(radius / s, speed, float((h >> 5) % 628) / 100.0, leaps))
				n += 1
	mm.visible_instance_count = n


## Cells of patch `p` deep enough for fish to show, with water all round so a
## fish circling there stays in it.
func _deep_cells(p: Vector2i) -> Array:
	var have: Variant = _deep.get(p)
	if have != null:
		return have
	var map := Game.map
	var out: Array[Vector2i] = []
	for z in range(p.y * PATCH, mini(p.y * PATCH + PATCH, map.n)):
		for x in range(p.x * PATCH, mini(p.x * PATCH + PATCH, map.n)):
			var c := Vector2i(x, z)
			if not map.is_water(c) or map.is_bridge(c):
				continue
			var ok := true
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if not map.is_water(c + Vector2i(dx, dz)):
						ok = false
			var at := map.cell_center(c)
			if ok and map.terrain.height_at(at.x, at.z) < Game.WATER_LEVEL - 0.7:
				out.append(c)
	_deep[p] = out
	return out


## A fish about a meter long, nose to +Z: a body of two cones back to back,
## a tail fin and a back fin, dark above and pale below (vertex colors).
static func _fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var back := Color(0.16, 0.2, 0.2)
	var belly := Color(0.72, 0.74, 0.68)
	var ring: Array[Vector3] = []
	var cols: Array[Color] = []
	for i in 6:
		var a := TAU * i / 6.0
		ring.append(Vector3(cos(a) * 0.11, sin(a) * 0.13, 0.05))
		cols.append(back.lerp(belly, 0.5 - 0.5 * sin(a)))
	var nose := Vector3(0, 0, 0.5)
	var tail := Vector3(0, 0, -0.38)
	for i in 6:
		var j := (i + 1) % 6
		_tri(st, nose, ring[j], ring[i], back.lerp(belly, 0.5), cols[j], cols[i])
		_tri(st, tail, ring[i], ring[j], back.lerp(belly, 0.5), cols[i], cols[j])
	# Tail fin and back fin, both sides.
	var fin := back.lerp(belly, 0.2)
	for side in [1.0, -1.0]:
		_tri_n(st, tail, tail + Vector3(0, 0.2, -0.16), tail + Vector3(0, -0.2, -0.16), fin, Vector3(side, 0, 0))
		_tri_n(st, Vector3(0, 0.12, 0.15), Vector3(0, 0.24, -0.08), Vector3(0, 0.1, -0.15), fin, Vector3(side, 0, 0))
	st.generate_normals()
	return st.commit()


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)


static func _tri_n(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, facing: Vector3) -> void:
	# Fins are drawn from both sides: wind each copy toward its own side.
	if (b - a).cross(c - a).dot(facing) < 0.0:
		var t := b
		b = c
		c = t
	_tri(st, a, b, c, col, col, col)
