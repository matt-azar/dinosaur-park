class_name RideModels
extends RefCounted
## Occupied spaces in +Z-forward model coordinates, shared by every instance.

const PLATFORM_EYE := Vector3(0, 3.45, -0.36)
const FRAME := Color(0.24, 0.27, 0.25)
const RUBBER := Color(0.14, 0.15, 0.14)
const SAGE := Color(0.42, 0.47, 0.37)
const VINYL := Color(0.32, 0.38, 0.33)
const LINER := Color(0.73, 0.70, 0.60)
static var _glass: ShaderMaterial
static var _doors := {}


const SHUTTLE_DRIVER := Vector3(0.53, 1.30, 2.52)
## The bus's doorway, along its side (see `Vehicle.DOOR`).
const DOOR_Z0 := 1.22
const DOOR_Z1 := 2.04
## The doorway's sill, at the floor.
const DOOR_SILL := 0.9
const SAFARI_DRIVER := Vector3(0.45, 1.22, 0.29)


static func _box(mb: MeshBuilder, p: Vector3, size: Vector3, col: Color) -> void:
	mb.add_box(Transform3D(Basis(), p), size, col)


static func _glaze(mb: MeshBuilder, panes: MeshBuilder) -> ArrayMesh:
	var model := mb.commit()
	model.surface_set_material(0, Looks.interior())
	var surface := model.get_surface_count()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = panes.verts
	arrays[Mesh.ARRAY_NORMAL] = panes.normals
	model.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _glass == null:
		_glass = ShaderMaterial.new()
		_glass.shader = preload("res://shaders/park_glazing.gdshader")
	model.surface_set_material(surface, _glass)
	return model


## Adds an imported model without the triangles whose middle `cut` says to leave out.
static func _add_art_cut(mb: MeshBuilder, key: String, cut: Callable) -> void:
	var model := ParkArt.mesh(key)
	var arrays: Array = model.surface_get_arrays(0).duplicate()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var full: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var distant: PackedInt32Array = model.get_meta("batch_lod", full)
	arrays[Mesh.ARRAY_INDEX] = _kept(points, full, cut)
	mb.add_textured(model.surface_get_material(0), arrays, Transform3D.IDENTITY, _kept(points, distant, cut), float(model.get_meta("lod_error", 0.0)))


## Adds an imported model with a hole cut through its side wall at -X: every
## triangle whose middle is at `x` or less loses what lies inside `hole`
## (z along the rect's x, height along its y). The skin's triangles run the
## bus's length, so they are clipped, not dropped: the pieces round the hole
## are new triangles, their vertices weighted from the old ones'.
static func _add_art_holed(mb: MeshBuilder, key: String, hole: Rect2, x: float) -> void:
	var model := ParkArt.mesh(key)
	var arrays: Array = model.surface_get_arrays(0).duplicate()
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var tan = arrays[Mesh.ARRAY_TANGENT]
	var full: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var distant: PackedInt32Array = model.get_meta("batch_lod", full)
	var made := {}
	var out: Array[PackedInt32Array] = []
	for list: PackedInt32Array in [full, distant]:
		var kept := PackedInt32Array()
		for i in range(0, list.size(), 3):
			var t := [list[i], list[i + 1], list[i + 2]]
			var a := pos[t[0]]
			var b := pos[t[1]]
			var c := pos[t[2]]
			var lo := Vector2(minf(a.z, minf(b.z, c.z)), minf(a.y, minf(b.y, c.y)))
			var hi := Vector2(maxf(a.z, maxf(b.z, c.z)), maxf(a.y, maxf(b.y, c.y)))
			if (a.x + b.x + c.x) / 3.0 > x or not Rect2(lo, hi - lo).intersects(hole):
				kept.append_array(PackedInt32Array(t))
				continue
			var corners: Array[Vector2] = [Vector2(a.z, a.y), Vector2(b.z, b.y), Vector2(c.z, c.y)]
			# Four pieces round the hole: behind it, ahead of it, under and over it.
			var z0 := hole.position.x
			var z1 := hole.end.x
			var pieces := [[Vector3(-1, 0, z0)], [Vector3(1, 0, z1)], [Vector3(1, 0, z0), Vector3(-1, 0, z1), Vector3(0, -1, hole.position.y)], [Vector3(1, 0, z0), Vector3(-1, 0, z1), Vector3(0, 1, hole.end.y)]]
			for planes: Array in pieces:
				var poly: Array[Vector3] = [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
				for plane: Vector3 in planes:
					poly = _clip(poly, corners, plane)
					if poly.size() < 3:
						break
				if poly.size() < 3:
					continue
				var ids := PackedInt32Array()
				for w: Vector3 in poly:
					ids.append(_weighted(t, w, made, pos, nrm, uv, tan))
				for k in range(1, ids.size() - 1):
					kept.append_array(PackedInt32Array([ids[0], ids[k], ids[k + 1]]))
		out.append(kept)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TANGENT] = tan
	arrays[Mesh.ARRAY_INDEX] = out[0]
	mb.add_textured(model.surface_get_material(0), arrays, Transform3D.IDENTITY, out[1], float(model.get_meta("lod_error", 0.0)))


## Sutherland-Hodgman on a triangle's barycentric weights. `plane` is a
## direction (x along z, y along height) and a bound: (1, 0, b) keeps z >= b,
## (-1, 0, b) keeps z <= b, and likewise (0, 1, b) and (0, -1, b) for height.
static func _clip(poly: Array[Vector3], corners: Array[Vector2], plane: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var side := func(w: Vector3) -> float:
		var q: Vector2 = corners[0] * w.x + corners[1] * w.y + corners[2] * w.z
		var d := Vector2(plane.x, plane.y)
		return d.dot(q) - plane.z * (d.x + d.y)
	for i in poly.size():
		var p := poly[i]
		var q := poly[(i + 1) % poly.size()]
		var sp: float = side.call(p)
		var sq: float = side.call(q)
		if sp >= 0.0:
			out.append(p)
		if (sp >= 0.0) != (sq >= 0.0):
			out.append(p.lerp(q, sp / (sp - sq)))
	return out


## A vertex at weights `w` of triangle `t`: the corner itself, or a new one.
static func _weighted(t: Array, w: Vector3, made: Dictionary, pos: PackedVector3Array, nrm: PackedVector3Array, uv: PackedVector2Array, tan) -> int:
	for k in 3:
		if w[k] > 0.9999:
			return t[k]
	var key := [t[0], t[1], t[2], w.snappedf(0.0001)]
	if made.has(key):
		return made[key]
	pos.append(pos[t[0]] * w.x + pos[t[1]] * w.y + pos[t[2]] * w.z)
	nrm.append((nrm[t[0]] * w.x + nrm[t[1]] * w.y + nrm[t[2]] * w.z).normalized())
	uv.append(uv[t[0]] * w.x + uv[t[1]] * w.y + uv[t[2]] * w.z)
	if tan != null:
		for c in 4:
			tan.append(tan[t[0] * 4 + c] * w.x + tan[t[1] * 4 + c] * w.y + tan[t[2] * 4 + c] * w.z)
	made[key] = pos.size() - 1
	return pos.size() - 1


static func _kept(points: PackedVector3Array, indices: PackedInt32Array, cut: Callable) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		if not cut.call((a + b + c) / 3.0, a, b, c):
			out.append(indices[i])
			out.append(indices[i + 1])
			out.append(indices[i + 2])
	return out


## A stair down a closed shaft, from `top` toward -Z to the tunnel's floor
## (Way.SHAFT_*): steps, side walls and a ceiling that follows the steps but
## never rises over `cap`. `open`: no ceiling where it would be over `cap`
## (the stair comes up through a floor there).
static func shaft(mb: MeshBuilder, top: Vector3, cap: float, open: bool, shade := 1.0, sink := -INF) -> void:
	var rise := Way.shaft_rise(top)
	var half := Way.SHAFT_HALF
	var wall := Color(0.66, 0.64, 0.58) * shade
	var step_col := Color(0.50, 0.49, 0.46) * shade
	var liner := LINER * shade
	mb.mat = Tex.S_CONCRETE
	for k in Way.SHAFT_STEPS:
		var z0 := top.z - k * Way.SHAFT_GOING
		var z1 := z0 - Way.SHAFT_GOING
		var y := top.y - (k + 1) * rise
		mb.quad(Vector3(-half, y + rise, z0), Vector3(half, y + rise, z0), Vector3(half, y, z0), Vector3(-half, y, z0), step_col.darkened(0.2), Vector3.FORWARD)
		mb.quad(Vector3(-half, y, z0), Vector3(half, y, z0), Vector3(half, y, z1), Vector3(-half, y, z1), step_col, Vector3.UP)
		# `sink`: from there on (toward -Z) the ceiling stays under the ground.
		var c0 := minf(y + rise + Way.SHAFT_HEAD, cap if z0 > sink else minf(cap, -0.05))
		var c1 := minf(y + Way.SHAFT_HEAD, cap if z1 > sink else minf(cap, -0.05))
		for sx: float in [-1.0, 1.0]:
			mb.quad(Vector3(sx * half, y, z0), Vector3(sx * half, y, z1), Vector3(sx * half, c1, z1), Vector3(sx * half, c0, z0), wall, Vector3(-sx, 0, 0))
		if not open or y + rise + Way.SHAFT_HEAD <= cap + 0.001:
			mb.quad(Vector3(-half, c0, z0), Vector3(half, c0, z0), Vector3(half, c1, z1), Vector3(-half, c1, z1), liner, Vector3.DOWN)


static func dome() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var panes := MeshBuilder.new()
	mb.add_art("viewing_dome", Transform3D.IDENTITY)
	mb.mat = Tex.S_CONCRETE
	var floor_col := Color(0.55, 0.54, 0.50)
	var top := Way.DOME_TOP
	mb.add_cylinder(Transform3D.IDENTITY, 2.72, 2.72, top.y, 32, floor_col, false)
	# The floor, with a slot where the stairs from the tunnel come up.
	var slot_end := Way.dome_slot_z()
	var half := Way.SHAFT_HALF
	var disk := PackedVector2Array()
	for i in 32:
		disk.append(Vector2(cos(i * TAU / 32), sin(i * TAU / 32)) * 2.72)
	for part: Rect2 in [Rect2(-3, top.z, 6, 3), Rect2(-3, -3, 6, 3 + slot_end), Rect2(-3, slot_end, 3 - half, top.z - slot_end), Rect2(half, slot_end, 3 - half, top.z - slot_end)]:
		var box := PackedVector2Array([part.position, Vector2(part.end.x, part.position.y), part.end, Vector2(part.position.x, part.end.y)])
		for poly: PackedVector2Array in Geometry2D.intersect_polygons(disk, box):
			for i in range(1, poly.size() - 1):
				mb.tri(Vector3(poly[0].x, top.y, poly[0].y), Vector3(poly[i].x, top.y, poly[i].y), Vector3(poly[i + 1].x, top.y, poly[i + 1].y), floor_col, Vector3.UP)
	shaft(mb, top, top.y, true)
	# Ground the dome's rim does not cover, over the foot of the stairs.
	mb.mat = Tex.S_PLAIN
	mb.quad(Vector3(-1.02, 0.02, -3.02), Vector3(1.02, 0.02, -3.02), Vector3(1.02, 0.02, -2.5), Vector3(-1.02, 0.02, -2.5), Color(0.27, 0.17, 0.10), Vector3.UP)
	mb.mat = Tex.S_CONCRETE
	# The cut stone curb has an inner face, coping and a continuous handrail.
	var base := Vector3.UP * 0.88
	# Inner face of the parapet.
	for i in 32:
		var a := Vector3(cos(i * TAU / 32), 0, sin(i * TAU / 32))
		var b := Vector3(cos((i + 1) * TAU / 32), 0, sin((i + 1) * TAU / 32))
		mb.quad(a * 2.61 + Vector3.UP * top.y, b * 2.61 + Vector3.UP * top.y,
			b * 2.61 + base, a * 2.61 + base, LINER, -a)
	mb.add_ring(base, 2.60, 2.85, 32, FRAME)
	mb.mat = Tex.S_METAL
	const RADIUS := 2.68
	const RISE := 2.52
	panes.add_dome(Transform3D(Basis(), base), Vector3(RADIUS, RISE, RADIUS), 24, 8, Color.WHITE)
	for i in 24:
		var a := Vector3(cos(i * TAU / 24), 0, sin(i * TAU / 24))
		var b := Vector3(cos((i + 1) * TAU / 24), 0, sin((i + 1) * TAU / 24))
		var rail := Vector3.UP * 0.95
		mb.add_bar(a * 2.47 + rail, b * 2.47 + rail, 0.045, 0.05, FRAME)
		if i % 3 == 0:
			mb.add_bar(a * 2.47 + rail, a * 2.65 + Vector3.UP * 0.75, 0.03, 0.035, FRAME)
		for j in 8:
			var t := j * PI / 16.0
			var u := (j + 1) * PI / 16.0
			var p := base + Vector3.UP * (RISE * sin(t)) + a * (RADIUS * cos(t))
			if i % 3 == 0:
				var q := base + Vector3.UP * (RISE * sin(u)) + a * (RADIUS * cos(u))
				mb.add_bar(p, q, 0.055, 0.055, FRAME)
			if j in [0, 3, 6]:
				mb.add_bar(p, base + Vector3.UP * (RISE * sin(t)) + b * (RADIUS * cos(t)), 0.04, 0.045, FRAME)
	# A guard rail round the stairwell, open at the head of the stairs.
	var g := half + 0.05
	_deck_rail(mb, Vector3(-g, top.y, top.z), Vector3(-g, top.y, slot_end - 0.05), FRAME, 0.04)
	_deck_rail(mb, Vector3(g, top.y, top.z), Vector3(g, top.y, slot_end - 0.05), FRAME, 0.04)
	_deck_rail(mb, Vector3(-g, top.y, slot_end - 0.05), Vector3(g, top.y, slot_end - 0.05), FRAME, 0.04)
	return _glaze(mb, panes)


## The Dome Entrance: the imported hut, and behind its door a closed stair
## down to the tunnel (the door itself stays a dark panel people walk into).
const HUT_FRONT := 1.06         # just inside the model's door
static var _hut_inside: ArrayMesh
const DOOR_HALF := 0.36
const DOOR_TOP := 1.55


static func hut() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var top := Way.HUT_TOP
	var half := Way.SHAFT_HALF
	var cap := Way.HUT_CEILING
	# What stood inside makes way for the stairs, and the door's leaf (a flat
	# panel between the jambs, whatever triangles the level of detail has) is taken out.
	_add_art_cut(mb, "dome_entrance", func(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> bool:
		if absf(p.x) < half + 0.12 and p.z < 0.85 and p.z > -1.25 and p.y < 1.9:
			return true
		if p.y < 0.165:
			return false
		for q: Vector3 in [a, b, c]:
			if absf(q.x) > DOOR_HALF + 0.05 or q.z < 0.95 or q.z > 1.2 or q.y > 1.6:
				return false
		return true)
	mb.mat = Tex.S_CONCRETE
	var paving := Color(0.55, 0.54, 0.50)
	var wall := Color(0.66, 0.64, 0.58)
	var front := HUT_FRONT
	# Ground round the hut's base (the ground itself is left out under it).
	for strip: Rect2 in [Rect2(-1.03, -2.03, 0.13, 4.06), Rect2(0.90, -2.03, 0.13, 4.06), Rect2(-0.90, front, 1.80, 2.03 - front), Rect2(-0.90, -2.03, 1.80, 0.43)]:
		mb.quad(Vector3(strip.position.x, 0.03, strip.position.y), Vector3(strip.end.x, 0.03, strip.position.y), Vector3(strip.end.x, 0.03, strip.end.y), Vector3(strip.position.x, 0.03, strip.end.y), paving, Vector3.UP)
	var model := mb.commit()
	model.surface_set_material(0, Looks.interior())
	return model


## What is behind a Dome Entrance's door: a step of floor, walls, a ceiling
## and the stair down to the tunnel. Its own mesh (Building puts it on
## Tunnel.LAYER), so that the sun does not light it through the roof.
static func hut_inside() -> ArrayMesh:
	if _hut_inside != null:
		return _hut_inside
	var mb := MeshBuilder.new()
	var top := Way.HUT_TOP
	var half := Way.SHAFT_HALF
	var cap := Way.HUT_CEILING
	var front := HUT_FRONT
	var paving := Color(0.40, 0.39, 0.36)
	var wall := Color(0.44, 0.42, 0.38)
	mb.mat = Tex.S_CONCRETE
	# Inside the door: a step of floor, walls, a ceiling, and the doorway.
	mb.quad(Vector3(-half, top.y, top.z), Vector3(half, top.y, top.z), Vector3(half, top.y, front), Vector3(-half, top.y, front), paving, Vector3.UP)
	mb.quad(Vector3(-half, cap, top.z), Vector3(half, cap, top.z), Vector3(half, cap, front), Vector3(-half, cap, front), LINER.darkened(0.35), Vector3.DOWN)
	for sx: float in [-1.0, 1.0]:
		mb.quad(Vector3(sx * half, top.y, top.z), Vector3(sx * half, top.y, front), Vector3(sx * half, cap, front), Vector3(sx * half, cap, top.z), wall, Vector3(-sx, 0, 0))
		mb.quad(Vector3(sx * half, top.y, front), Vector3(sx * DOOR_HALF, top.y, front), Vector3(sx * DOOR_HALF, cap, front), Vector3(sx * half, cap, front), wall, Vector3.FORWARD)
	mb.quad(Vector3(-DOOR_HALF, DOOR_TOP, front), Vector3(DOOR_HALF, DOOR_TOP, front), Vector3(DOOR_HALF, cap, front), Vector3(-DOOR_HALF, cap, front), wall, Vector3.FORWARD)
	# Dim, so that the doorway reads as a way in; and under the back wall's footing.
	shaft(mb, top, cap, false, 0.5, -1.12)
	_hut_inside = mb.commit()
	_hut_inside.surface_set_material(0, Looks.underground())
	return _hut_inside


## Both decks keep the imported roof. Build the frame around the walkable
## surfaces so the visible steps match the owner's feet.
static func deck(tower: bool) -> ArrayMesh:
	if tower:
		return _tower()
	var mb := MeshBuilder.new()
	var floor_y := Deck.PLATFORM_FLOOR
	_add_art_cut(mb, "viewing_platform", func(p: Vector3, _a: Vector3, _b: Vector3, _c: Vector3) -> bool:
		return p.y < floor_y)
	var hw := 0.92
	var back := -0.94
	var front := 0.20
	var eaves := 3.79
	var posts := Palette.STAINED_TIMBER
	var rail := posts.lerp(Palette.BRASS, 0.38)
	var corners: Array[Vector3] = [Vector3(-hw, floor_y, back), Vector3(hw, floor_y, back),
		Vector3(hw, floor_y, front), Vector3(-hw, floor_y, front)]
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		var foot := Vector3(a.x, 0, a.z)
		# Set the feet just inside the plot, clear of neighboring fences.
		var base := Vector3(signf(a.x) * 0.89, 0, maxf(a.z, -0.89))
		mb.mat = Tex.S_CONCRETE
		_box(mb, base, Vector3(0.22, 0.34, 0.22), Palette.ROCK_LIT)
		mb.mat = Tex.S_PLAIN
		_box(mb, foot.lerp(base, 0.4) + Vector3.UP * 0.22, Vector3(0.16, 0.14, 0.16), Palette.ENAMEL)
		_tower_bar(mb, foot + Vector3.UP * 0.16, Vector3(a.x, eaves, a.z), 0.115, 0.115, posts)
		_tower_bar(mb, Vector3(a.x, eaves, a.z), Vector3(b.x, eaves, b.z), 0.12, 0.13, posts)
		var beam := Vector3.DOWN * 0.15
		var out := Vector3.UP.cross(b - a).normalized()
		mb.mat = Tex.S_PLAIN
		_box(mb, a + beam, Vector3(0.15, 0.19, 0.12), Palette.ENAMEL)
		_tower_bolt(mb, a + beam + Vector3.BACK * 0.06, Vector3.BACK)
		if i == 2:
			continue  # The front beam and rail stop at the stair posts.
		_tower_bar(mb, a + beam, b + beam, 0.11, 0.17, posts)
		var offset := out * 0.03
		var low := Vector3.DOWN * (floor_y - 0.32)
		_tower_bar(mb, a + low + offset, b + beam + offset, 0.055, 0.105, Palette.UMBER)
		_tower_bar(mb, b + low - offset, a + beam - offset, 0.055, 0.105, posts)
		if i != 0:
			_tower_bolt(mb, (a + low + b + beam) * 0.5 + out * 0.058, out)
		_platform_rail(mb, a, b, rail)
	_platform_landing(mb, hw, back, front, rail)
	var model := mb.commit()
	model.surface_set_material(0, Looks.interior())
	return model


static func _platform_landing(mb: MeshBuilder, hw: float, back: float, front: float, rail: Color) -> void:
	var boards := Palette.PACKED_EARTH.lerp(Palette.SAND, 0.32)
	var posts := Palette.STAINED_TIMBER
	var floor_y := Deck.PLATFORM_FLOOR
	# Walkway's eight treads end 10 cm in front of Deck.door.
	var top_z := front - Deck.BODY - 0.02 + 0.10
	var plank_depth := (top_z - back + 0.045) / 7.0
	for i in 7:
		var p := Vector3(0, floor_y - 0.033, top_z - (i + 0.5) * plank_depth)
		var half_span := Vector3.RIGHT * (hw + 0.045)
		_tower_bar(mb, p - half_span, p + half_span, plank_depth - 0.004, 0.066, boards.darkened(0.035 * (i % 3)), true)
	var foot_z := 0.98
	var going := (foot_z - top_z) / 8.0
	var rise := (floor_y - 0.05) / 8.0
	for i in 8:
		var p := Vector3(0, floor_y - i * rise - 0.033, top_z + (i + 0.5) * going)
		var half_span := Vector3.RIGHT * 0.38
		_tower_bar(mb, p - half_span, p + half_span, going, 0.066, boards.darkened(0.035 * (i % 3)), true)
	for side: float in [-1.0, 1.0]:
		var p := Vector3(0, floor_y - 0.033, (front + 0.045 + top_z) * 0.5)
		_tower_bar(mb, p + Vector3.RIGHT * side * 0.385, p + Vector3.RIGHT * side * (hw + 0.045),
				front + 0.041 - top_z, 0.066, boards, true)
		var bottom := Vector3(side * 0.4, 0.0, foot_z - going * 0.75)
		var top := Vector3(side * 0.4, floor_y, top_z)
		_tower_bar(mb, bottom, top, 0.085, 0.23, posts, true)
		var end := Vector3(side * 0.4, floor_y, front)
		var corner := Vector3(side * hw, floor_y, front)
		var beam := Vector3.DOWN * 0.15
		_tower_bar(mb, end + beam, corner + beam, 0.11, 0.17, posts, true)
		_platform_rail(mb, end, corner, rail)
		var grip := Vector3.UP * 0.97
		_tower_bar(mb, bottom + grip, end + grip, 0.075, 0.065, rail, true)
		var base := top.lerp(bottom, (front - top_z) / (bottom.z - top_z))
		_tower_bar(mb, base, end + grip, 0.085, 0.085, posts, true)
		_tower_bar(mb, bottom, bottom + grip, 0.085, 0.085, posts, true)
		for joint: Vector3 in [bottom, end]:
			mb.mat = Tex.S_PLAIN
			_box(mb, joint + Vector3.UP * 0.89, Vector3(0.103, 0.055, 0.103), Palette.BRASS)


static func _platform_rail(mb: MeshBuilder, a: Vector3, b: Vector3, rail: Color) -> void:
	var grip := Vector3.UP * 0.97
	var middle := Vector3.UP * 0.45
	_tower_bar(mb, a + grip, b + grip, 0.09, 0.07, rail)
	_tower_bar(mb, a + middle, b + middle, 0.05, 0.055, Palette.ENAMEL)


static func _tower() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var floor_y := Way.TOWER_FLOOR
	# Only the roof is the model's. Its frame was one piece with its stairs,
	# leaning in and out across them, so cutting the stairs out left holes in
	# the legs and bracing (Matt, 2026-12-13: parts of the frame invisible).
	# The frame is built here instead, round the stairs that can be climbed.
	_add_art_cut(mb, "viewing_tower", func(p: Vector3, _a: Vector3, _b: Vector3, _c: Vector3) -> bool:
		return p.y < floor_y + 2.2)
	var hw := 2.33
	var hd := 2.34
	var eaves := 10.93
	var boards := Palette.PACKED_EARTH.lerp(Palette.SAND, 0.32)
	var posts := Palette.STAINED_TIMBER
	var rail := posts.lerp(Palette.BRASS, 0.38)
	_tower_frame(mb, hw, hd, floor_y, posts)
	var run := Way.TOWER_RUN
	var edge := Way.TOWER_EDGE
	mb.mat = Tex.S_WOOD
	# The deck, open over the last flight and the landing it starts from.
	for part: Rect2 in [Rect2(-hw, -hd, hw - run, hd * 2.0), Rect2(-run, -hd, hw + run, hd), Rect2(-run, 1.0, hw + run, hd - 1.0)]:
		_box(mb, Vector3(part.get_center().x, floor_y - 0.105, part.get_center().y), Vector3(part.size.x + 0.05, 0.21, part.size.y + 0.05), boards)
	var corners: Array[Vector3] = [Vector3(-hw, floor_y, -hd), Vector3(hw, floor_y, -hd), Vector3(hw, floor_y, hd), Vector3(-hw, floor_y, hd)]
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		_tower_bar(mb, a, Vector3(a.x, eaves, a.z), 0.115, 0.115, posts)
		_tower_bar(mb, Vector3(a.x, eaves, a.z), Vector3(b.x, eaves, b.z), 0.12, 0.13, posts)
		_deck_rail(mb, a, b, posts)
	_deck_rail(mb, Vector3(-run, floor_y, 0), Vector3(hw, floor_y, 0), posts)
	_deck_rail(mb, Vector3(-run, floor_y, 1.0), Vector3(hw, floor_y, 1.0), posts)
	# Four flights in two lanes, a landing at each end.
	var rise := floor_y / Way.TOWER_FLIGHTS
	var step := rise / Way.TOWER_STEPS
	var going := run * 2.0 / Way.TOWER_STEPS
	for f in Way.TOWER_FLIGHTS:
		var east := f % 2 == 0
		var z := -Way.TOWER_LANE if east else Way.TOWER_LANE
		var sx := 1.0 if east else -1.0
		var low := f * rise
		for k in Way.TOWER_STEPS:
			var center := Vector3(sx * (-run + (k + 0.5) * going), low + (k + 1) * step - 0.035, z)
			var half_span := Vector3.BACK * 0.47
			var plank := boards.darkened(0.035 * (k % 3))
			_tower_bar(mb, center - half_span, center + half_span, going + 0.03, 0.07, plank, true)
		for side: float in [-0.5, 0.5]:
			var a := Vector3(-sx * run, low, z + side)
			var b := Vector3(sx * run, low + rise, z + side)
			_tower_bar(mb, a + Vector3.DOWN * 0.08, b + Vector3.DOWN * 0.08, 0.095, 0.22, posts)
			_tower_bar(mb, a + Vector3.UP * 1.0, b + Vector3.UP * 1.0, 0.075, 0.06, rail, true)
			for t: float in [0.0, 0.5, 1.0]:
				var p := a.lerp(b, t)
				# The two flights share a newel at the turn.
				if side == -z and t == 0.0 and f > 0:
					continue
				# The landing rails already supply the outer posts and
				# both posts at the stairwell opening on the deck.
				var outer := side == z
				var at_deck := f == Way.TOWER_FLIGHTS - 1 and t == 1.0
				if t == 0.5 or (t == 0.0 and f == 0) or (not outer and not at_deck):
					_tower_bar(mb, p, p + Vector3.UP, 0.06, 0.06, posts)
				mb.mat = Tex.S_PLAIN
				_box(mb, p + Vector3.UP * 0.92, Vector3(0.082, 0.055, 0.082), Palette.BRASS)
		mb.mat = Tex.S_WOOD
		if f < Way.TOWER_FLIGHTS - 1:
			# The landing at the top of this flight, on beams across the frame.
			var h := low + rise
			var x0 := sx * run
			var x1 := sx * edge
			_box(mb, Vector3((x0 + x1) * 0.5, h - 0.04, 0), Vector3(absf(x1 - x0), 0.08, 2.0), boards)
			for x: float in [x0 + sx * 0.12, x1 - sx * 0.12]:
				var reach := hd + TOWER_SPLAY * (1.0 - (h - 0.15) / floor_y)
				_tower_bar(mb, Vector3(x, h - 0.15, -reach), Vector3(x, h - 0.15, reach), 0.1, 0.14, posts)
			_deck_rail(mb, Vector3(x1, h, -1.0), Vector3(x1, h, 1.0), posts)
			_deck_rail(mb, Vector3(x0, h, -1.0), Vector3(x1, h, -1.0), posts)
			_deck_rail(mb, Vector3(x0, h, 1.0), Vector3(x1, h, 1.0), posts)
	var model := mb.commit()
	model.surface_set_material(0, Looks.interior())
	return model


## How much farther out the tower's legs stand at the ground than under the deck.
const TOWER_SPLAY := 0.28

## The tower's legs on concrete footings, leaning in a little toward the deck
## (`TOWER_SPLAY`), a girt round all four sides at each landing's beams and
## under the deck, and X bracing in every bay but the lowest, which only has
## knee braces at the corners so that people walk in under it from any side
## (`Way.tower_points`). Braces lie in two layers either side of the face,
## clear of the landings' rails (`Way.TOWER_EDGE`).
static func _tower_frame(mb: MeshBuilder, hw: float, hd: float, floor_y: float, col: Color) -> void:
	var corner := func(i: int, y: float) -> Vector3:
		var out := TOWER_SPLAY * (1.0 - y / floor_y)
		var sx := -1.0 if i == 0 or i == 3 else 1.0
		var sz := -1.0 if i < 2 else 1.0
		return Vector3(sx * (hw + out), y, sz * (hd + out))
	for i in 4:
		var foot: Vector3 = corner.call(i, 0.0)
		mb.mat = Tex.S_CONCRETE
		_box(mb, foot + Vector3.DOWN * 0.07, Vector3(0.46, 0.66, 0.46), Palette.ROCK_LIT)
		mb.mat = Tex.S_PLAIN
		_box(mb, foot + Vector3.UP * 0.28, Vector3(0.36, 0.05, 0.36), Palette.SLATE)
		_box(mb, corner.call(i, 0.4), Vector3(0.26, 0.21, 0.26), Palette.ENAMEL)
		_tower_bar(mb, corner.call(i, 0.26), corner.call(i, floor_y - 0.02), 0.19, 0.19, col)
	var rise := floor_y / Way.TOWER_FLIGHTS
	var levels: Array[float] = []
	for k in range(1, Way.TOWER_FLIGHTS):
		levels.append(k * rise - 0.15)
	levels.append(floor_y - 0.3)
	var knee := 0.8
	for i in 4:
		var j := (i + 1) % 4
		var at := corner
		var a0: Vector3 = at.call(i, 0.0)
		var b0: Vector3 = at.call(j, 0.0)
		var along := (b0 - a0).normalized()
		var out := Vector3(along.z, 0, -along.x)
		if out.dot(a0) < 0.0:
			out = -out
		for y in levels:
			var joint: Vector3 = at.call(i, y)
			mb.mat = Tex.S_PLAIN
			_box(mb, joint, Vector3(0.25, 0.34, 0.25), Palette.ENAMEL)
			for face: Vector3 in [out, -along]:
				_tower_bolt(mb, joint + face * 0.125, face)
			_tower_bar(mb, at.call(i, y), at.call(j, y), 0.12, 0.17, col)
		for k in levels.size() - 1:
			var y0 := levels[k]
			var y1 := levels[k + 1]
			var a: Vector3 = at.call(i, y0) + out * 0.045
			var b: Vector3 = at.call(j, y1) + out * 0.045
			_tower_bar(mb, a, b, 0.08, 0.155, Palette.UMBER)
			_tower_bolt(mb, (a + b) * 0.5 + out * 0.04, out)
			_tower_bar(mb, at.call(j, y0) - out * 0.045, at.call(i, y1) - out * 0.045, 0.08, 0.155, col)
		var y_knee := levels[0] - knee
		_tower_bar(mb, at.call(i, y_knee), at.call(i, levels[0]) + along * knee, 0.08, 0.155, col)
		_tower_bar(mb, at.call(j, y_knee), at.call(j, levels[0]) - along * knee, 0.08, 0.155, col)


## Keep the timber square to the frame even on the splayed legs. Map one
## joinery tile down each long face, including the narrow fronts of treads.
static func _tower_bar(mb: MeshBuilder, a: Vector3, b: Vector3, width: float, height: float, col: Color, capped := false) -> void:
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP).normalized()
	if absf(axis.y) > 0.99:
		side = Vector3.RIGHT.slide(axis).normalized()
	var up := side.cross(axis)
	var center := (a + b) * 0.5
	var start := mb.verts.size()
	var basis := Basis(axis, up, side)
	mb.mat = Tex.S_WOOD
	mb.add_box(Transform3D(basis, center), Vector3(a.distance_to(b), height, width), col,
			0 if capped else MeshBuilder.NO_LEFT | MeshBuilder.NO_RIGHT)
	for i in range(start, mb.verts.size()):
		var normal := mb.normals[i]
		if absf(normal.dot(axis)) > 0.5:
			continue
		var p := mb.verts[i] - center
		var u := signf(p.dot(axis))
		var v := signf(p.dot(normal.cross(axis)))
		mb.uvs[i] = Vector2(Tex.S_JOINERY + u * 0.48, 0.5 + v * 0.48)


static func _tower_bolt(mb: MeshBuilder, p: Vector3, face: Vector3) -> void:
	mb.mat = Tex.S_PLAIN
	var basis := Basis(Vector3.UP, face, Vector3.UP.cross(face))
	mb.add_box(Transform3D(basis, p + face * 0.008), Vector3(0.069, 0.025, 0.069), Palette.BRASS, MeshBuilder.NO_BOTTOM)


static func _deck_rail(mb: MeshBuilder, a: Vector3, b: Vector3, col: Color, thick := 0.07) -> void:
	var spans := maxi(1, ceili(a.distance_to(b) / 1.35))
	for i in range(spans + 1):
		var p := a.lerp(b, float(i) / spans)
		mb.add_bar(p, p + Vector3.UP * 0.97, thick, thick, col)
	for h in [0.45, 0.97]:
		mb.add_bar(a + Vector3.UP * h, b + Vector3.UP * h, thick + 0.01, thick, col)


static func vehicle(bus: bool) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var panes := MeshBuilder.new()
	if bus:
		# The body's skin is solid where the door is: cut the doorway out of it.
		_add_art_holed(mb, "bus", Rect2(DOOR_Z0, DOOR_SILL, DOOR_Z1 - DOOR_Z0, 2.74 - DOOR_SILL), -0.75)
	else:
		mb.add_art("tour", Transform3D.IDENTITY)
	if bus:
		_shuttle(mb, panes)
	else:
		_safari(mb, panes)
	return _glaze(mb, panes)


## Chamfered upholstery with piping along the cushion edge.
static func _pad(mb: MeshBuilder, xf: Transform3D, size: Vector3, col: Color) -> void:
	var w := size.x * 0.5
	var d := size.z * 0.5
	var h := size.y * 0.5
	var r := minf(0.065, minf(w, d) * 0.5)
	var rim := PackedVector2Array([Vector2(-w + r, -d), Vector2(w - r, -d), Vector2(w, -d + r), Vector2(w, d - r),
		Vector2(w - r, d), Vector2(-w + r, d), Vector2(-w, d - r), Vector2(-w, -d + r)])
	for i in 8:
		var a := Vector3(rim[i].x, 0, rim[i].y)
		var b := Vector3(rim[(i + 1) % 8].x, 0, rim[(i + 1) % 8].y)
		var at := xf * (a * 0.94 + Vector3.UP * h)
		var bt := xf * (b * 0.94 + Vector3.UP * h)
		var ab := xf * (a - Vector3.UP * h)
		var bb := xf * (b - Vector3.UP * h)
		mb.quad(ab, bb, xf * b, xf * a, col.darkened(0.14), xf.basis * (a + b))
		mb.quad(xf * a, xf * b, bt, at, col, xf.basis * (a + b))
		mb.tri(at, bt, xf * (Vector3.UP * h), col, xf.basis.y)
		mb.tri(ab, bb, xf * (Vector3.DOWN * h), col, -xf.basis.y)


static func _seat(mb: MeshBuilder, p: Vector3, width: float) -> void:
	mb.mat = Tex.S_METAL
	_box(mb, p + Vector3.DOWN * 0.22, Vector3(width * 0.58, 0.36, 0.31), FRAME)
	mb.mat = Tex.S_PLAIN
	_pad(mb, Transform3D(Basis(), p), Vector3(width, 0.12, 0.48), VINYL)
	var back := Transform3D(Basis(Vector3.RIGHT, PI / 2 - 0.10), p + Vector3(0, 0.28, -0.23))
	_pad(mb, back, Vector3(width * 0.98, 0.105, 0.60), VINYL)


static func _controls(mb: MeshBuilder, driver: Vector3, dash_width: float) -> void:
	mb.mat = Tex.S_PLAIN
	var dash := driver + Vector3(0, 0.31, 0.62)
	_box(mb, Vector3(0, dash.y, dash.z + 0.16), Vector3(dash_width, 0.22, 0.39), FRAME)
	_box(mb, dash + Vector3(0, 0.10, -0.05), Vector3(0.43, 0.14, 0.11), RUBBER)
	# Recessed gauges on the binnacle, facing back into the cab.
	var gauge := Basis(Vector3.RIGHT, -PI / 2)
	for x: float in [-0.10, 0.02, 0.12]:
		var g := dash + Vector3(x, 0.11, -0.109)
		var r := 0.048 if x < 0.0 else 0.033
		mb.add_cylinder(Transform3D(gauge, g), r, r, 0.008, 16, LINER)
		mb.add_cylinder(Transform3D(gauge, g + Vector3.FORWARD * 0.009), r * 0.86, r * 0.86, 0.004, 16, RUBBER)
		mb.add_bar(g + Vector3.FORWARD * 0.016, g + Vector3(-r * 0.45, r * 0.57, -0.016), 0.006, 0.006, LINER)
	var hub := driver + Vector3(0, 0.34, 0.51)
	mb.add_bar(hub, dash, 0.048, 0.048, FRAME)
	for i in 16:
		var a := TAU * i / 16
		var b := TAU * (i + 1) / 16
		var p := hub + Vector3(cos(a), sin(a) * 0.82, sin(a) * 0.57) * 0.215
		var q := hub + Vector3(cos(b), sin(b) * 0.82, sin(b) * 0.57) * 0.215
		mb.add_bar(p, q, 0.028, 0.028, RUBBER)
		if i in [0, 8, 12]:
			mb.add_bar(p, hub, 0.024, 0.024, FRAME)


static func _safari(mb: MeshBuilder, panes: MeshBuilder) -> void:
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(0, 0.79, -0.74), Vector3(1.67, 0.13, 3.53), RUBBER)
	# The doors and tailgate have upholstered inner faces and finished top edges.
	for side: float in [-1.0, 1.0]:
		_box(mb, Vector3(side * 0.82, 1.13, -1.37), Vector3(0.085, 0.60, 2.30), SAGE)
		_box(mb, Vector3(side * 0.82, 1.435, -1.37), Vector3(0.115, 0.045, 2.34), RUBBER)
		for z: float in [-2.48, -0.30]:
			mb.add_bar(Vector3(side * 0.82, 1.43, z), Vector3(side * 0.84, 2.57, z), 0.055, 0.055, FRAME)
		mb.add_bar(Vector3(side * 0.84, 2.56, -2.49), Vector3(side * 0.84, 2.56, 0.80), 0.055, 0.055, FRAME)
	_box(mb, Vector3(0, 1.13, -2.48), Vector3(1.68, 0.61, 0.09), SAGE)
	_canvas_roof(mb)
	var driver := SAFARI_DRIVER
	# Two seats in front (the driver's and the crew seat) and two benches of
	# three behind them: where Seating puts people.
	for x: float in [-0.45, 0.45]:
		_seat(mb, Vector3(x, 1.22, 0.29), 0.68)
	for z in Seating.SAFARI_ROWS:
		_seat(mb, Vector3(0, Seating.SAFARI_Y, z), 1.50)
	_box(mb, Vector3(0, 1.12, 1.05), Vector3(1.68, 0.65, 0.10), SAGE)
	_controls(mb, driver, 1.58)
	mb.mat = Tex.S_METAL
	var bottom := Vector3(0, 1.47, 1.17)
	var top := Vector3(0, 2.49, 0.80)
	_windscreen(mb, panes, bottom, top, 0.85)
	_box(mb, Vector3(0, 2.36, 0.76), Vector3(0.26, 0.09, 0.045), RUBBER)
	for side: float in [-1.0, 1.0]:
		_mirror(mb, Vector3(side * 0.85, 1.61, 1.08), side, 0.16)


## A tensioned cloth top with shallow camber and a bound hem.
static func _canvas_roof(mb: MeshBuilder) -> void:
	var canvas := Color(0.67, 0.62, 0.46)
	var hem := canvas.darkened(0.23)
	var front := 0.91
	var rear := -2.66
	mb.mat = Tex.S_PLAIN
	for i in 8:
		var x0 := (i - 4) * 0.235
		var x1 := (i - 3) * 0.235
		var a := Vector3(x0, 2.68 - 0.12 * pow(x0 / 0.94, 2), front)
		var b := Vector3(x1, 2.68 - 0.12 * pow(x1 / 0.94, 2), front)
		var c := Vector3(x1, b.y, rear)
		var d := Vector3(x0, a.y, rear)
		var depth := Vector3.UP * 0.038
		mb.quad(a, b, c, d, canvas, Vector3.UP)
		mb.quad(a - depth, b - depth, c - depth, d - depth, LINER, Vector3.DOWN)
		mb.quad(a, b, b - depth, a - depth, hem, Vector3.BACK)
		mb.quad(c, d, d - depth, c - depth, hem, Vector3.FORWARD)
		for z: float in [-2.48, -1.37, -0.30, 0.80]:
			mb.add_bar(Vector3(x0, a.y - 0.040, z), Vector3(x1, b.y - 0.040, z), 0.028, 0.022, FRAME)
	for side: float in [-1.0, 1.0]:
		var a := Vector3(side * 0.94, 2.56, front)
		var b := Vector3(a.x, 2.56, rear)
		mb.add_bar(a, b, 0.045, 0.095, hem)


static func _windscreen(mb: MeshBuilder, panes: MeshBuilder, bottom: Vector3, top: Vector3, half: float) -> void:
	var w := Vector3.RIGHT * half
	mb.add_bar(bottom - w, bottom + w, 0.055, 0.06, FRAME)
	mb.add_bar(top - w, top + w, 0.055, 0.06, FRAME)
	for side: float in [-1.0, 1.0]:
		mb.add_bar(bottom + w * side, top + w * side, 0.068, 0.07, FRAME)
	panes.quad(bottom - w, bottom + w, top + w, top - w, Color.WHITE, Vector3.BACK)


static func _mirror(mb: MeshBuilder, anchor: Vector3, side: float, width: float) -> void:
	var p := anchor + Vector3(side * 0.22, 0.16, 0)
	mb.add_bar(anchor, p, 0.022, 0.022, FRAME)
	_box(mb, p, Vector3(width, width * 1.28, 0.048), RUBBER)
	_box(mb, p + Vector3.FORWARD * 0.027, Vector3(width * 0.85, width * 1.12, 0.008), Color(0.56, 0.62, 0.63))


## Just outside the body's skin, where the doorway is cut (`vehicle`): shut,
## the leaves cover it; open, the passengers step through it onto the floor.
const DOOR_X := -1.15


## One leaf of the bus's door (`end` -1: the rear one, +1: the front one), with
## its hinge at the origin and the leaf along the bus's side: `Vehicle` hangs
## it at `door_hinge(end)` and turns it outward to open.
static func shuttle_leaf(end: float) -> ArrayMesh:
	var key := "leaf%d" % int(end)
	if _doors.has(key):
		return _doors[key]
	var mb := MeshBuilder.new()
	var panes := MeshBuilder.new()
	mb.mat = Tex.S_METAL
	var w := (DOOR_Z1 - DOOR_Z0) * 0.5
	var along := Vector3(0, 0, -end)
	var a := along * 0.03
	var b := along * (w - 0.01)
	for y: float in [0.92, 1.62, 2.74]:
		mb.add_bar(a + Vector3.UP * y, b + Vector3.UP * y, 0.05, 0.035, FRAME)
	for p: Vector3 in [a, b]:
		mb.add_bar(p + Vector3.UP * 0.92, p + Vector3.UP * 2.74, 0.035, 0.035, FRAME)
	mb.quad(a + Vector3.UP * 0.92, b + Vector3.UP * 0.92, b + Vector3.UP * 1.62, a + Vector3.UP * 1.62, SAGE, Vector3.LEFT)
	mb.quad(b + Vector3.UP * 0.92, a + Vector3.UP * 0.92, a + Vector3.UP * 1.62, b + Vector3.UP * 1.62, SAGE, Vector3.RIGHT)
	panes.quad(a + Vector3.UP * 1.62, b + Vector3.UP * 1.62, b + Vector3.UP * 2.74, a + Vector3.UP * 2.74, Color.WHITE, Vector3.LEFT)
	_doors[key] = _glaze(mb, panes)
	return _doors[key]


static func door_hinge(end: float) -> Vector3:
	return Vector3(DOOR_X, 0.0, DOOR_Z0 if end < 0.0 else DOOR_Z1)


static func _shuttle(mb: MeshBuilder, panes: MeshBuilder) -> void:
	mb.mat = Tex.S_METAL
	_box(mb, Vector3(0, 0.88, -0.10), Vector3(2.16, 0.14, 7.30), RUBBER)
	_box(mb, Vector3(0, 2.775, -0.40), Vector3(2.20, 0.075, 6.82), LINER)
	var half := 1.09
	var bottom := Vector3(0, 1.65, 3.65)
	var top := Vector3(0, 2.76, 2.99)
	for side: float in [-1.0, 1.0]:
		var x := side * half
		if side < 0.0:
			# The doorway, opposite the driver: the wall stops either side of it.
			for run: Vector2 in [Vector2(-3.74, DOOR_Z0), Vector2(DOOR_Z1, 3.14)]:
				_box(mb, Vector3(x, 1.27, (run.x + run.y) * 0.5), Vector3(0.105, 0.74, run.y - run.x), SAGE)
				_box(mb, Vector3(x, 1.65, (run.x + run.y) * 0.5), Vector3(0.14, 0.055, run.y - run.x), RUBBER)
		else:
			_box(mb, Vector3(x, 1.27, -0.30), Vector3(0.105, 0.74, 6.88), SAGE)
			_box(mb, Vector3(x, 1.65, -0.30), Vector3(0.14, 0.055, 6.88), RUBBER)
		var rear := -3.76
		var posts: Array[float] = [-2.30, -0.87, 0.75, 1.65, 2.99]
		if side < 0.0:
			posts = [-2.30, -0.87, DOOR_Z0, DOOR_Z1, 2.99]
		for z in posts:
			if side > 0.0 or z != DOOR_Z1:
				panes.quad(Vector3(x, 1.65, rear), Vector3(x, 1.65, z), Vector3(x, 2.76, z), Vector3(x, 2.76, rear), Color.WHITE, Vector3.RIGHT * side)
			var foot := 0.9 if side < 0.0 and (z == DOOR_Z0 or z == DOOR_Z1) else 1.64
			mb.add_bar(Vector3(x, 1.64, rear), Vector3(x, 2.77, rear), 0.065, 0.065, FRAME)
			if foot < 1.64:
				mb.add_bar(Vector3(x, foot, z), Vector3(x, 2.77, z), 0.065, 0.065, FRAME)
			rear = z
		mb.add_bar(Vector3(x, 1.64, rear), Vector3(x, 2.77, rear), 0.06, 0.06, FRAME)
		panes.tri(Vector3(x, 1.65, rear), bottom + Vector3.RIGHT * x, top + Vector3.RIGHT * x, Color.WHITE, Vector3.RIGHT * side)
		if side < 0.0:
			# The sill rail stops either side of the doorway.
			mb.add_bar(Vector3(x, 1.64, -3.78), Vector3(x, 1.64, DOOR_Z0), 0.065, 0.065, FRAME)
			mb.add_bar(Vector3(x, 1.64, DOOR_Z1), bottom + Vector3.RIGHT * x, 0.065, 0.065, FRAME)
		else:
			mb.add_bar(Vector3(x, 1.64, -3.78), bottom + Vector3.RIGHT * x, 0.065, 0.065, FRAME)
		mb.add_bar(Vector3(x, 2.76, -3.78), top + Vector3.RIGHT * x, 0.065, 0.065, FRAME)
		mb.add_bar(Vector3(x * 0.76, 2.54, -3.40), Vector3(x * 0.76, 2.54, 1.58), 0.032, 0.032, FRAME)
		for z: float in [-3.40, -0.88, 1.58]:
			mb.add_bar(Vector3(x * 0.76, 2.54, z), Vector3(x * 0.76, 2.76, z), 0.032, 0.032, FRAME)
	_windscreen(mb, panes, bottom, top, half)
	for side: float in [-1.0, 1.0]:
		_mirror(mb, Vector3(side * half, 2.13, 3.31), side, 0.19)
	_windscreen(mb, panes, Vector3(0, 1.65, -3.77), Vector3(0, 2.76, -3.73), half)
	_box(mb, Vector3(0, 1.28, -3.70), Vector3(2.15, 0.72, 0.11), SAGE)
	# Door opposite the driver, with a step below the sill and a grab pole
	# (its leaves are apart: `shuttle_leaf`).
	_box(mb, Vector3(-0.77, 0.90, 1.63), Vector3(0.57, 0.09, 0.76), FRAME)
	_box(mb, Vector3(-1.16, 0.47, 1.63), Vector3(0.34, 0.06, DOOR_Z1 - DOOR_Z0 - 0.06), FRAME)
	for z: float in [DOOR_Z0 + 0.06, DOOR_Z1 - 0.06]:
		mb.add_bar(Vector3(-1.05, 0.84, z), Vector3(-1.30, 0.47, z), 0.03, 0.03, FRAME)
	mb.add_bar(Vector3(-0.64, 0.96, 1.85), Vector3(-0.64, 2.75, 1.85), 0.035, 0.035, FRAME)
	# One seat on the door side, a bench for two across the aisle, and a short
	# bench behind the driver (its window seat is the crew's): see Seating.
	var pair := (Seating.BUS_PAIR[0] + Seating.BUS_PAIR[1]) * 0.5
	for z in Seating.BUS_ROWS:
		_seat(mb, Vector3(Seating.BUS_SINGLE, Seating.BUS_Y, z), 0.54)
		_seat(mb, Vector3(pair, Seating.BUS_Y, z), 1.02)
	_seat(mb, Vector3(pair, Seating.BUS_Y, Seating.BUS_FRONT), 1.02)
	var driver := SHUTTLE_DRIVER
	_seat(mb, driver, 0.64)
	_box(mb, Vector3(0, 1.25, 3.20), Vector3(2.18, 0.78, 0.14), FRAME)
	_box(mb, Vector3(0, 1.635, 3.41), Vector3(2.18, 0.07, 0.51), FRAME)
	_controls(mb, driver, 2.12)
