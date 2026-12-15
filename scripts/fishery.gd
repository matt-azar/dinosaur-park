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

## One meter, nose to +Z. Cross sections from the snout through the gill
## cover and shoulder to the narrow tail stock. Each row gives the center
## and radii in meters (z, y, width radius, height radius).
const FISH_SECTIONS := [
	Vector4(0.455, -0.009, 0.042, 0.039),
	Vector4(0.345, 0.004, 0.081, 0.093),
	Vector4(0.235, 0.009, 0.100, 0.123),
	Vector4(0.065, 0.012, 0.106, 0.132),
	Vector4(-0.135, 0.009, 0.076, 0.098),
	Vector4(-0.310, 0.001, 0.031, 0.043),
]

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


static func _fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var back := Palette.DEEP_TEAL.lerp(Palette.SLATE, 0.25)
	for side: float in [1.0, -1.0]:
		st.set_smooth_group(0)
		_fish_body(st, side, back)
		# Keep the two faces of a thin fin from averaging to a zero normal.
		st.set_smooth_group(-1)
		_fish_fins(st, side, back)
		_fish_head(st, side)
	st.generate_normals()
	st.index()
	return st.commit()


static func _fish_body(st: SurfaceTool, side: float, back: Color) -> void:
	var silver := Palette.SKY_MID.lerp(Palette.BELLY_CREAM, 0.42)
	var last: Array[Vector3] = []
	var colors: Array[Color] = []
	for i in FISH_SECTIONS.size():
		var s: Vector4 = FISH_SECTIONS[i]
		var w := side * s.z
		var ring: Array[Vector3] = [
			Vector3(0, s.y + s.w, s.x),
			Vector3(w * 0.74, s.y + s.w * 0.64, s.x),
			Vector3(w, s.y, s.x),
			Vector3(w * 0.77, s.y - s.w * 0.68, s.x),
			Vector3(0, s.y - s.w, s.x),
		]
		# Break the jade shoulder into bars above a warm lateral stripe.
		var shoulder := Palette.SHALLOWS if i % 2 else Palette.JADE
		var stripe := Palette.HIDE_OCHRE if i >= 2 else silver
		var paint: Array[Color] = [back, shoulder, stripe, Palette.BELLY_CREAM, Palette.CREAM_PLASTER]
		for j in 4:
			# A clean silver edge immediately below the stripe.
			var upper := silver if j == 2 else paint[j]
			if i == 0:
				var lip := Palette.INK if j == 2 else silver
				_face(st, side, Vector3(0, -0.012, 0.5), ring[j], ring[j + 1], lip, upper, paint[j + 1])
			else:
				var bar := j == 1 and i >= 3
				var start := silver if j == 2 else colors[j]
				var end := back if bar else upper
				_face(st, side, last[j], ring[j], last[j + 1], start, end, colors[j + 1])
				_face(st, side, last[j + 1], ring[j], ring[j + 1], colors[j + 1], upper, paint[j + 1])
		last = ring
		colors = paint
	for j in 4:
		_face(st, side, last[j], Vector3(0, 0, -0.37), last[j + 1], colors[j], back, colors[j + 1])


static func _fish_fins(st: SurfaceTool, side: float, back: Color) -> void:
	var copper := Palette.HIDE_OCHRE
	var fin := Palette.UMBER.lerp(Palette.MADDER, 0.4)
	# Overlap the roots so the shader's tail beat cannot open a gap.
	var root := Vector3(0, 0, -0.29)
	var notch := Vector3(0, 0, -0.445)
	for lobe: float in [1.0, -1.0]:
		var tip := Vector3(0, lobe * 0.155, -0.54)
		var edge := Vector3(0, lobe * 0.112, -0.525)
		_face(st, side, root, Vector3(0, lobe * 0.048, -0.363), tip, back, copper, back)
		_face(st, side, root, tip, edge, fin, back, fin)
		_face(st, side, root, edge, notch, copper, fin, copper)
	var crown := Vector3(0, 0.223, -0.045)
	var base := Vector3(0, 0.099, -0.035)
	_face(st, side, base, Vector3(0, 0.135, 0.105), crown, Palette.JADE, back, back)
	_face(st, side, base, crown, Vector3(0, 0.165, -0.112), Palette.SHALLOWS, back, Palette.JADE)
	_face(st, side, base, Vector3(0, 0.165, -0.112), Vector3(0, 0.068, -0.16), back, Palette.JADE, back)
	_face(st, side, Vector3(0, -0.065, -0.16), Vector3(0, -0.126, -0.269), Vector3(0, -0.04, -0.264), copper, fin, fin)
	# Paired fins sweep out and back. Draw both faces of each.
	for face: float in [1.0, -1.0]:
		var joint := Vector3(side * 0.09, -0.031, 0.228)
		var point := Vector3(side * 0.163, -0.101, 0.046)
		_face(st, face, joint, point, Vector3(side * 0.137, -0.042, 0.126), fin, fin, copper)
		_face(st, face, joint, Vector3(side * 0.076, -0.08, 0.193), point, copper, fin, fin)
		_face(st, face, Vector3(side * 0.043, -0.09, -0.01), Vector3(side * 0.084, -0.153, -0.119), Vector3(side * 0.043, -0.085, -0.09), copper, fin, copper)


static func _fish_head(st: SurfaceTool, side: float) -> void:
	# A dark seam behind the gill cover, tapering toward the throat.
	var cheek := Vector3(side * 0.105, 0.009, 0.232)
	var rim := Vector3(side * 0.105, 0.009, 0.249)
	var seam := Palette.DEEP_TEAL
	_face(st, side, cheek, rim, Vector3(side * 0.076, 0.083, 0.276), seam, seam, Palette.JADE)
	_face(st, -side, cheek, rim, Vector3(side * 0.079, -0.071, 0.266), seam, seam, Palette.UMBER)
	var lip := Vector3(side * 0.045, -0.006, 0.455)
	var jaw := Vector3(side * 0.045, -0.016, 0.455)
	_face(st, -side, lip, Vector3(0, -0.012, 0.502), jaw, Palette.INK, Palette.INK, seam)
	_face(st, -side, jaw, Vector3(side * 0.073, -0.019, 0.374), lip, seam, Palette.INK, Palette.INK)

	# Tilt the iris to follow the narrowing snout.
	var center := Vector3(side * 0.069, 0.029, 0.366)
	var across := Vector3(-side * 0.34, 0, 1).normalized()
	var up := Vector3(-side * 0.34, 1, 0).normalized()
	for i in 8:
		var a := TAU * i / 8.0
		var b := TAU * (i + 1) / 8.0
		var u := across * cos(a) + up * sin(a)
		var v := across * cos(b) + up * sin(b)
		var p := center + u * 0.012
		var q := center + v * 0.012
		var gold := Palette.OCHRE_LIGHT
		_face(st, side, center, p, q, Palette.INK, Palette.INK, Palette.INK)
		_face(st, side, p, center + u * 0.023, q, gold, Palette.BRASS, gold)
		_face(st, side, q, center + u * 0.023, center + v * 0.023, gold, Palette.BRASS, Palette.BRASS)


## Godot winds front faces clockwise. Mirror the colors with the vertices.
static func _face(st: SurfaceTool, side: float, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb if side > 0 else cc)
	st.add_vertex(b if side > 0 else c)
	st.set_color(cc if side > 0 else cb)
	st.add_vertex(c if side > 0 else b)
