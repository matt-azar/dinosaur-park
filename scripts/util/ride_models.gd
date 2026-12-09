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


static func dome() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var panes := MeshBuilder.new()
	mb.add_art("viewing_dome", Transform3D.IDENTITY)
	mb.mat = Tex.S_CONCRETE
	mb.add_cylinder(Transform3D.IDENTITY, 2.72, 2.72, 0.15, 32, Color(0.55, 0.54, 0.50))
	# The cut stone curb has an inner face, coping and a continuous handrail.
	var base := Vector3.UP * 0.88
	# Inner face of the parapet.
	for i in 32:
		var a := Vector3(cos(i * TAU / 32), 0, sin(i * TAU / 32))
		var b := Vector3(cos((i + 1) * TAU / 32), 0, sin((i + 1) * TAU / 32))
		mb.quad(a * 2.61 + Vector3.UP * 0.15, b * 2.61 + Vector3.UP * 0.15,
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
	# Flush tunnel access cover, hinges, and a recessed pull.
	_box(mb, Vector3(0, 0.16, -1.05), Vector3(0.90, 0.032, 1.12), FRAME)
	_box(mb, Vector3(0, 0.18, -1.05), Vector3(0.83, 0.02, 1.05), SAGE)
	_box(mb, Vector3(0.25, 0.195, -1.05), Vector3(0.045, 0.012, 0.13), RUBBER)
	return _glaze(mb, panes)


## Retain the imported stair structure and roof. Build the occupied landing
## between them, with a walk-through opening at the head of the stairs.
static func deck(tower: bool) -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.add_art("viewing_tower" if tower else "viewing_platform", Transform3D.IDENTITY)
	var hw := 2.33 if tower else 0.92
	var hd := 2.34 if tower else 0.57
	var zc := 0.0 if tower else -0.37
	var floor_y := 8.56 if tower else 1.86
	var eaves := 10.93 if tower else 3.79
	var boards := Color(0.57, 0.49, 0.37)
	var posts := Color(0.38, 0.34, 0.26)
	mb.mat = Tex.S_WOOD
	_box(mb, Vector3(0, floor_y - 0.105, zc), Vector3(hw * 2.0 + 0.09, 0.21, hd * 2.0 + 0.09), boards)
	var corners: Array[Vector3] = [Vector3(-hw, floor_y, zc - hd), Vector3(hw, floor_y, zc - hd),
		Vector3(hw, floor_y, zc + hd), Vector3(-hw, floor_y, zc + hd)]
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		mb.add_bar(a, Vector3(a.x, eaves, a.z), 0.115, 0.115, posts)
		mb.add_bar(Vector3(a.x, eaves, a.z), Vector3(b.x, eaves, b.z), 0.12, 0.13, posts)
		if i == 2:
			var landing := (a + b) * 0.5
			_deck_rail(mb, a, landing + Vector3.RIGHT * 0.37, posts)
			_deck_rail(mb, landing - Vector3.RIGHT * 0.37, b, posts)
		else:
			_deck_rail(mb, a, b, posts)
	var model := mb.commit()
	model.surface_set_material(0, Looks.interior())
	return model


static func _deck_rail(mb: MeshBuilder, a: Vector3, b: Vector3, col: Color) -> void:
	var spans := maxi(1, ceili(a.distance_to(b) / 1.35))
	for i in range(spans + 1):
		var p := a.lerp(b, float(i) / spans)
		mb.add_bar(p, p + Vector3.UP * 0.97, 0.07, 0.07, col)
	for h in [0.45, 0.97]:
		mb.add_bar(a + Vector3.UP * h, b + Vector3.UP * h, 0.08, 0.07, col)


static func vehicle(bus: bool) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var panes := MeshBuilder.new()
	mb.add_art("bus" if bus else "tour", Transform3D.IDENTITY)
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


## The bus's two door leaves, shut across the doorway or folded back inside it.
static func shuttle_door(open: bool) -> ArrayMesh:
	var key := "open" if open else "shut"
	if _doors.has(key):
		return _doors[key]
	var mb := MeshBuilder.new()
	var panes := MeshBuilder.new()
	mb.mat = Tex.S_METAL
	# Just outside the body's skin, which has no opening of its own: shut, the
	# leaves cover it; open, the doorway is a dark panel the passengers step through.
	var x := -1.15
	var w := (DOOR_Z1 - DOOR_Z0) * 0.5
	if open:
		mb.quad(Vector3(x, 0.86, DOOR_Z0), Vector3(x, 0.86, DOOR_Z1), Vector3(x, 1.64, DOOR_Z1), Vector3(x, 1.64, DOOR_Z0), RUBBER, Vector3.LEFT)
	for end: float in [-1.0, 1.0]:
		# Each leaf hangs from its own side of the doorway.
		var hinge := Vector3(x, 0.0, DOOR_Z0 if end < 0.0 else DOOR_Z1)
		var along := Vector3(0, 0, -end) if not open else Vector3(0.96, 0, -end * 0.28).normalized()
		var a := hinge + along * 0.03
		var b := hinge + along * (w - 0.01)
		var out := Vector3(-1, 0, 0) if not open else Vector3(0, 0, end)
		for y: float in [0.92, 1.62, 2.74]:
			mb.add_bar(a + Vector3.UP * y, b + Vector3.UP * y, 0.05, 0.035, FRAME)
		for p: Vector3 in [a, b]:
			mb.add_bar(p + Vector3.UP * 0.92, p + Vector3.UP * 2.74, 0.035, 0.035, FRAME)
		mb.quad(a + Vector3.UP * 0.92, b + Vector3.UP * 0.92, b + Vector3.UP * 1.62, a + Vector3.UP * 1.62, SAGE, out)
		mb.quad(b + Vector3.UP * 0.92, a + Vector3.UP * 0.92, a + Vector3.UP * 1.62, b + Vector3.UP * 1.62, SAGE, -out)
		panes.quad(a + Vector3.UP * 1.62, b + Vector3.UP * 1.62, b + Vector3.UP * 2.74, a + Vector3.UP * 2.74, Color.WHITE, out)
	_doors[key] = _glaze(mb, panes)
	return _doors[key]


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
	# (its leaves are apart: `shuttle_door`).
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
