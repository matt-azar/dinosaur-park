class_name Person
extends RefCounted
## How guests and staff look: smooth low-poly people with faces, hair, hats,
## clothes and accessories, in a dozen body-and-outfit types. Their shirt,
## trousers, skin and hair colours come from palettes, chosen per person, so
## a crowd is varied while each type is still one MultiMesh (one draw call).
##
## The person shader (shaders/person.gdshader) swings the legs and arms, so a
## crowd walks without skeletons. Per vertex it reads:
##   UV  = (limb, the limb's pivot height: hip or shoulder)
##   UV2 = (knee or elbow height, what the vertex is: a PART_* value)
## and per instance (MultiMesh custom data) custom(): walk phase, stride, colours.
## People face +Z with their feet at y = 0 and stand about 1.75 m tall.

enum { PART_FIXED, PART_SHIRT, PART_PANTS, PART_SKIN, PART_HAIR }
enum { LIMB_NONE, LIMB_LEG_L, LIMB_LEG_R, LIMB_ARM_L, LIMB_ARM_R }

const SHIRTS: Array[Color] = [
	Color(0.82, 0.2, 0.18), Color(0.2, 0.4, 0.82), Color(0.95, 0.8, 0.22), Color(0.25, 0.62, 0.3),
	Color(0.94, 0.94, 0.9), Color(0.52, 0.3, 0.68), Color(0.95, 0.5, 0.16), Color(0.18, 0.62, 0.62),
	Color(0.92, 0.55, 0.65), Color(0.18, 0.22, 0.38), Color(0.55, 0.75, 0.92), Color(0.5, 0.55, 0.28),
	Color(0.55, 0.56, 0.58), Color(0.95, 0.45, 0.4),
	# Uniforms: ranger khaki and cleaner blue (not picked for guests).
	Color(0.66, 0.6, 0.42), Color(0.24, 0.45, 0.78),
]
const GUEST_SHIRTS := 14
const SHIRT_RANGER := 14
const SHIRT_CLEANER := 15
const PANTS: Array[Color] = [
	Color(0.22, 0.27, 0.4), Color(0.62, 0.56, 0.4), Color(0.25, 0.25, 0.27), Color(0.42, 0.52, 0.68),
	Color(0.12, 0.12, 0.13), Color(0.36, 0.4, 0.26), Color(0.42, 0.3, 0.2), Color(0.85, 0.83, 0.76),
]
const SKINS: Array[Color] = [
	Color(0.96, 0.8, 0.68), Color(0.9, 0.7, 0.55), Color(0.78, 0.57, 0.42),
	Color(0.62, 0.43, 0.3), Color(0.45, 0.3, 0.2), Color(0.32, 0.21, 0.15),
]
const HAIRS: Array[Color] = [
	Color(0.07, 0.06, 0.05), Color(0.2, 0.13, 0.08), Color(0.38, 0.24, 0.13), Color(0.5, 0.22, 0.1),
	Color(0.78, 0.62, 0.34), Color(0.9, 0.8, 0.55), Color(0.55, 0.54, 0.52), Color(0.86, 0.85, 0.83),
]
const HAIR_GREY := 6

## Body and outfit types. age: who wears it; build: m(asculine) or f(eminine);
## hair: short, long, ponytail, bun, bob, pigtails, bald, none; hat: cap,
## sunhat, flatcap or ""; outfit: trousers, shorts, skirt, dress; sleeves:
## short or long; extra: backpack, bag, camera or "".
const TYPES: Array[Dictionary] = [
	{"age": "Adult", "build": "m", "hair": "short", "hat": "", "outfit": "trousers", "sleeves": "short", "extra": ""},
	{"age": "Adult", "build": "m", "hair": "short", "hat": "cap", "outfit": "shorts", "sleeves": "short", "extra": "backpack"},
	{"age": "Adult", "build": "m", "hair": "bald", "hat": "", "outfit": "trousers", "sleeves": "long", "extra": "camera"},
	{"age": "Adult", "build": "m", "hair": "short", "hat": "sunhat", "outfit": "shorts", "sleeves": "short", "extra": "camera"},
	{"age": "Adult", "build": "f", "hair": "ponytail", "hat": "", "outfit": "shorts", "sleeves": "short", "extra": "backpack"},
	{"age": "Adult", "build": "f", "hair": "long", "hat": "sunhat", "outfit": "dress", "sleeves": "short", "extra": ""},
	{"age": "Adult", "build": "f", "hair": "bob", "hat": "", "outfit": "trousers", "sleeves": "long", "extra": "bag"},
	{"age": "Adult", "build": "f", "hair": "bun", "hat": "", "outfit": "skirt", "sleeves": "short", "extra": "bag"},
	{"age": "Child", "build": "m", "hair": "short", "hat": "cap", "outfit": "shorts", "sleeves": "short", "extra": ""},
	{"age": "Child", "build": "f", "hair": "pigtails", "hat": "", "outfit": "dress", "sleeves": "short", "extra": "backpack"},
	{"age": "Senior", "build": "m", "hair": "bald", "hat": "flatcap", "outfit": "trousers", "sleeves": "long", "extra": ""},
	{"age": "Senior", "build": "f", "hair": "bun", "hat": "", "outfit": "skirt", "sleeves": "long", "extra": "bag"},
	# Staff.
	{"age": "Staff", "build": "m", "hair": "short", "hat": "cap", "outfit": "trousers", "sleeves": "long", "extra": ""},
]
const TYPE_STAFF := 12

static var _meshes: Array[ArrayMesh] = []
static var _palette: ImageTexture


## One mesh per type, for the person shader.
static func meshes() -> Array[ArrayMesh]:
	if _meshes.is_empty():
		for t in TYPES:
			_meshes.append(_build(t).mesh())
	return _meshes


## The types worn by an age group ("Child", "Adult", "Senior").
static func types_for(age: String) -> Array[int]:
	var out: Array[int] = []
	for i in TYPES.size():
		if TYPES[i]["age"] == age:
			out.append(i)
	return out


## Random colours for a guest: Vector4i(shirt, pants, skin, hair).
static func random_look(age: String) -> Vector4i:
	var hair := randi() % 6
	if age == "Senior":
		hair = HAIR_GREY + randi() % 2
	elif randf() < 0.08:
		hair = HAIR_GREY
	return Vector4i(randi() % GUEST_SHIRTS, randi() % PANTS.size(), randi() % SKINS.size(), hair)


## The MultiMesh custom data for one person.
static func custom(phase: float, stride: float, look: Vector4i) -> Color:
	return Color(fposmod(phase, TAU), stride, look.x * 16 + look.y, look.z * 16 + look.w)


## All palettes in one small texture: a row each for shirts, trousers, skin and hair.
static func palette() -> ImageTexture:
	if _palette == null:
		var img := Image.create(16, 4, false, Image.FORMAT_RGB8)
		var rows: Array = [SHIRTS, PANTS, SKINS, HAIRS]
		for y in 4:
			var row: Array[Color] = rows[y]
			for x in 16:
				img.set_pixel(x, y, row[mini(x, row.size() - 1)])
		_palette = ImageTexture.create_from_image(img)
	return _palette


## A single animated person (for staff on foot): a one-instance MultiMesh.
## Update it with set_pose().
static func single(type: int, look: Vector4i) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = meshes()[type]
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D())
	mm.set_instance_custom_data(0, custom(0.0, 0.0, look))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.set_meta("look", look)
	return mmi


static func set_pose(mmi: MultiMeshInstance3D, phase: float, stride: float) -> void:
	mmi.multimesh.set_instance_custom_data(0, custom(phase, stride, mmi.get_meta("look")))


## Adds a still person, posed and coloured, to a MeshBuilder (drivers and
## passengers baked into a vehicle's mesh). `seated` bends hips and knees.
static func bake(mb: MeshBuilder, xf: Transform3D, type: int, look: Vector4i, seated: bool, arms_forward := 0.0) -> void:
	var pb := _build(TYPES[type])
	var cols: Array[Color] = [Color.WHITE, SHIRTS[look.x], PANTS[look.y], SKINS[look.z], HAIRS[look.w]]
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	for k in range(0, pb.idx.size(), 3):
		var p: Array[Vector3] = []
		var nr: Array[Vector3] = []
		var col := Color.WHITE
		for m in 3:
			var i := pb.idx[k + m]
			var v := pb.verts[i]
			var n := pb.normals[i]
			var limb := int(pb.uv[i].x)
			var pivot := pb.uv[i].y
			var bend_at := pb.uv2[i].x
			var hip := 0.0
			var knee := 0.0
			if limb == LIMB_LEG_L or limb == LIMB_LEG_R:
				hip = -1.45 if seated else 0.0
				knee = 1.5 if seated else 0.0
			elif limb != LIMB_NONE:
				hip = -arms_forward
				knee = -arms_forward * 0.6
			if knee != 0.0 and v.y < bend_at:
				v = _rot_x(v, bend_at, knee)
				n = _rot_x(n, 0.0, knee, true)
			if hip != 0.0:
				v = _rot_x(v, pivot, hip)
				n = _rot_x(n, 0.0, hip, true)
			p.append(xf * v)
			nr.append((xf.basis * n).normalized())
			var part := int(pb.uv2[i].y)
			col = pb.colors[i] if part == PART_FIXED else cols[part]
		mb.smooth_tri(p[0], p[1], p[2], nr[0], nr[1], nr[2], col)
	mb.mat = keep


static func _rot_x(v: Vector3, pivot_y: float, a: float, is_normal := false) -> Vector3:
	var y := v.y - (0.0 if is_normal else pivot_y)
	var z := v.z
	var c := cos(a)
	var s := sin(a)
	return Vector3(v.x, y * c - z * s + (0.0 if is_normal else pivot_y), y * s + z * c)


# --- Building --------------------------------------------------------------

class PersonBuilder:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	## Applied to everything added (children's big heads, seniors' stoop).
	var xf := Transform3D()

	## Adds a Loft grid as one part of one limb.
	func emit(g: Dictionary, local: Transform3D, col: Color, part: int, limb: int, pivot: float, bend: float) -> void:
		var base := verts.size()
		var t := xf * local
		var nb := t.basis.inverse().transposed()
		var pos: PackedVector3Array = g["pos"]
		var nrm: PackedVector3Array = g["nrm"]
		for i in pos.size():
			verts.append(t * pos[i])
			normals.append((nb * nrm[i]).normalized())
			colors.append(col)
			uv.append(Vector2(limb, pivot))
			uv2.append(Vector2(bend, part))
		for i: int in g["idx"]:
			idx.append(base + i)

	func ellipsoid(c: Vector3, r: Vector3, col: Color, part: int, limb := 0, pivot := 0.0, bend := 0.0, basis := Basis(), bands := 7, segs := 10) -> void:
		emit(Loft.grid(Loft.ellipsoid_rings(r, bands), segs), Transform3D(basis, c), col, part, limb, pivot, bend)

	func tube(points: Array, radii: Array, col: Color, part: int, limb := 0, pivot := 0.0, bend := 0.0, segs := 9, flat := 1.0) -> void:
		emit(Loft.grid(Loft.tube_rings(points, radii, flat), segs), Transform3D(), col, part, limb, pivot, bend)

	## A tube of rings [centre, half-width (x), half-depth (z)] going up.
	func trunk(rings: Array, col: Color, part: int, segs := 14) -> void:
		var r: Array = []
		for k: Array in rings:
			r.append([k[0], k[1], k[2]])
		emit(Loft.grid(Loft.refine(r, 2), segs), Transform3D(), col, part, 0, 0.0, 0.0)

	func mesh() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		m.surface_set_material(0, Looks.person())
		return m


static func _build(t: Dictionary) -> PersonBuilder:
	var pb := PersonBuilder.new()
	var fem: bool = t["build"] == "f"
	var age: String = t["age"]
	var child := age == "Child"
	var senior := age == "Senior"
	var outfit: String = t["outfit"]
	var long_sleeves: bool = t["sleeves"] == "long"
	var shoe := Color(0.18, 0.15, 0.13) if not fem else Color(0.55, 0.32, 0.25)
	if child:
		shoe = Color(0.85, 0.85, 0.88)
	elif outfit == "shorts" or outfit == "dress":
		shoe = Color(0.88, 0.88, 0.86) if not fem else Color(0.78, 0.6, 0.45)
	var hip_y := 0.93
	var knee_y := 0.5
	var shoulder_y := 1.43
	var elbow_y := 1.14
	var sw := 0.19 if not fem else 0.172   # shoulder half-width
	var lx := 0.095 if not fem else 0.088  # leg spacing
	if child:
		# A child is drawn at adult height (the guest's scale shrinks it) with
		# shorter legs, a rounder body and a bigger head.
		sw = 0.18
		lx = 0.09

	# --- Legs and feet -------------------------------------------------------
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var limb := LIMB_LEG_L if side == 0 else LIMB_LEG_R
		var x := sx * lx
		var pts := [Vector3(x, hip_y + 0.02, 0.0), Vector3(x, 0.74, 0.005), Vector3(x, knee_y, 0.012), Vector3(x, 0.32, -0.012), Vector3(x * 1.02, 0.1, 0.0)]
		var radii := [0.088, 0.078, 0.057, 0.06, 0.04]
		if fem:
			radii = [0.086, 0.072, 0.05, 0.054, 0.035]
		var legs_bare := outfit != "trousers"
		pb.tube(pts, radii, Color.WHITE, PART_SKIN if legs_bare else PART_PANTS, limb, hip_y, knee_y)
		if outfit == "shorts":
			pb.tube([Vector3(x, hip_y + 0.03, 0.0), Vector3(x, 0.74, 0.004), Vector3(x * 1.04, 0.6, 0.006)], [0.097, 0.09, 0.085], Color.WHITE, PART_PANTS, limb, hip_y, knee_y)
		elif outfit == "trousers":
			# Turn-ups over the shoe.
			pb.tube([Vector3(x, 0.16, 0.0), Vector3(x, 0.09, 0.0)], [0.05, 0.05], Color.WHITE, PART_PANTS, limb, hip_y, knee_y)
		pb.ellipsoid(Vector3(x * 1.02, 0.05, 0.045), Vector3(0.052, 0.048, 0.118), shoe, PART_FIXED, limb, hip_y, knee_y)
		pb.ellipsoid(Vector3(x * 1.02, 0.022, 0.045), Vector3(0.056, 0.022, 0.124), shoe.darkened(0.45), PART_FIXED, limb, hip_y, knee_y)

	# --- Hips and body -------------------------------------------------------
	var lower := PART_SHIRT if outfit == "dress" else PART_PANTS
	pb.ellipsoid(Vector3(0, hip_y + 0.03, 0), Vector3(0.17 if not fem else 0.175, 0.11, 0.115), Color.WHITE, lower)
	if outfit == "skirt" or outfit == "dress":
		pb.trunk([[Vector3(0, 1.0, 0), 0.16, 0.12], [Vector3(0, 0.86, -0.005), 0.19, 0.15], [Vector3(0, 0.62, -0.01), 0.23, 0.19], [Vector3(0, 0.56, -0.01), 0.232, 0.192], [Vector3(0, 0.555, -0.01), 0.15, 0.12]], Color.WHITE, lower)
	var waist := 0.15 if not fem else 0.135
	var chest := 0.17 if not fem else 0.16
	var depth := 0.105 if not fem else 0.11
	if child:
		waist = 0.155
		chest = 0.16
	pb.trunk([
		[Vector3(0, hip_y + 0.02, 0), waist + 0.02, depth],
		[Vector3(0, 1.06, 0), waist, depth * 0.95],
		[Vector3(0, 1.22, 0.008), chest, depth * 1.08],
		[Vector3(0, 1.34, 0.002), sw - 0.004, depth * 1.02],
		[Vector3(0, 1.41, -0.004), sw - 0.012, depth * 0.92],
		[Vector3(0, 1.455, -0.006), sw * 0.62, depth * 0.78],
		[Vector3(0, 1.5, -0.006), 0.07, 0.06],
	], Color.WHITE, PART_SHIRT)
	# A belt for trousers, shorts and skirts.
	if outfit != "dress":
		pb.trunk([[Vector3(0, hip_y + 0.075, 0), waist + 0.024, depth + 0.012], [Vector3(0, hip_y + 0.115, 0), waist + 0.02, depth + 0.01]], Color(0.2, 0.15, 0.1), PART_FIXED, 12)
	# Collar.
	pb.tube([Vector3(0, 1.47, -0.005), Vector3(0, 1.51, 0.0)], [0.068, 0.062], Color.WHITE, PART_SHIRT, 0, 0.0, 0.0, 10)

	# --- Arms ----------------------------------------------------------------
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var limb := LIMB_ARM_L if side == 0 else LIMB_ARM_R
		var sh := Vector3(sx * (sw - 0.018), shoulder_y - 0.025, -0.004)
		var el := Vector3(sx * (sw + 0.022), elbow_y, -0.014)
		var wr := Vector3(sx * (sw + 0.034), 0.88, 0.03)
		pb.ellipsoid(sh + Vector3(-sx * 0.008, -0.004, 0), Vector3(0.046, 0.044, 0.052), Color.WHITE, PART_SHIRT, limb, shoulder_y, elbow_y)
		pb.tube([sh, sh.lerp(el, 0.45), el, wr], [0.05, 0.047, 0.04, 0.034], Color.WHITE, PART_SHIRT if long_sleeves else PART_SKIN, limb, shoulder_y, elbow_y, 8)
		if not long_sleeves:
			pb.tube([sh + Vector3(0, 0.012, 0), sh.lerp(el, 0.5)], [0.054, 0.054], Color.WHITE, PART_SHIRT, limb, shoulder_y, elbow_y, 9)
		else:
			pb.tube([wr + Vector3(0, 0.05, -0.006), wr + Vector3(0, 0.01, 0)], [0.042, 0.04], Color.WHITE, PART_SHIRT, limb, shoulder_y, elbow_y, 8)
		pb.ellipsoid(wr + Vector3(0, -0.06, 0.008), Vector3(0.03, 0.056, 0.038), Color.WHITE, PART_SKIN, limb, shoulder_y, elbow_y)
		pb.ellipsoid(wr + Vector3(-sx * 0.012, -0.035, 0.038), Vector3(0.012, 0.03, 0.014), Color.WHITE, PART_SKIN, limb, shoulder_y, elbow_y, Basis(Vector3.RIGHT, -0.4), 4, 6)

	# --- Neck and head -------------------------------------------------------
	var neck_base := Vector3(0, 1.47, -0.01)
	var head_scale := 1.24 if child else 1.0
	pb.xf = Transform3D(Basis().scaled(Vector3.ONE * head_scale), neck_base - neck_base * head_scale)
	if senior:
		pb.xf = Transform3D(Basis(Vector3.RIGHT, 0.16), neck_base - Basis(Vector3.RIGHT, 0.16) * neck_base) * pb.xf
	pb.tube([Vector3(0, 1.44, -0.01), Vector3(0, 1.53, 0.0), Vector3(0, 1.57, 0.01)], [0.05, 0.047, 0.05], Color.WHITE, PART_SKIN, 0, 0.0, 0.0, 9)
	var hc := Vector3(0, 1.655, 0.012)
	pb.ellipsoid(hc, Vector3(0.093, 0.114, 0.104), Color.WHITE, PART_SKIN, 0, 0.0, 0.0, Basis(), 9, 14)
	# Jaw and chin, a nose and ears.
	pb.ellipsoid(hc + Vector3(0, -0.06, 0.03), Vector3(0.07 if not fem else 0.062, 0.05, 0.07), Color.WHITE, PART_SKIN, 0, 0.0, 0.0, Basis(), 6, 10)
	pb.ellipsoid(hc + Vector3(0, -0.012, 0.102), Vector3(0.016, 0.026, 0.022), Color.WHITE, PART_SKIN, 0, 0.0, 0.0, Basis(Vector3.RIGHT, 0.3), 5, 8)
	for sx: float in [-1.0, 1.0]:
		pb.ellipsoid(hc + Vector3(sx * 0.092, 0.0, 0.0), Vector3(0.016, 0.03, 0.022), Color.WHITE, PART_SKIN, 0, 0.0, 0.0, Basis(), 4, 6)
		# Eyes: a white with a dark iris, and a brow.
		pb.ellipsoid(hc + Vector3(sx * 0.036, 0.018, 0.088), Vector3(0.018, 0.012, 0.01), Color(0.95, 0.94, 0.9), PART_FIXED, 0, 0.0, 0.0, Basis(), 4, 8)
		pb.ellipsoid(hc + Vector3(sx * 0.036, 0.017, 0.096), Vector3(0.009, 0.01, 0.005), Color(0.12, 0.09, 0.07), PART_FIXED, 0, 0.0, 0.0, Basis(), 4, 6)
		pb.ellipsoid(hc + Vector3(sx * 0.038, 0.045, 0.094), Vector3(0.024, 0.006, 0.008), Color.WHITE, PART_HAIR, 0, 0.0, 0.0, Basis(Vector3.BACK, sx * 0.12), 3, 6)
	pb.ellipsoid(hc + Vector3(0, -0.05, 0.094), Vector3(0.022, 0.005, 0.006), Color(0.62, 0.36, 0.32), PART_FIXED, 0, 0.0, 0.0, Basis(), 3, 8)
	_hair(pb, hc, String(t["hair"]), String(t["hat"]) != "")
	_hat(pb, hc, String(t["hat"]))
	pb.xf = Transform3D()

	# --- Things carried ------------------------------------------------------
	match String(t["extra"]):
		"backpack":
			var bag := Color(0.75, 0.3, 0.15) if not child else Color(0.95, 0.75, 0.2)
			pb.ellipsoid(Vector3(0, 1.2, -0.17), Vector3(0.14, 0.17, 0.075), bag, PART_FIXED)
			pb.ellipsoid(Vector3(0, 1.1, -0.235), Vector3(0.1, 0.07, 0.035), bag.darkened(0.2), PART_FIXED)
			for sx: float in [-1.0, 1.0]:
				pb.tube([Vector3(sx * 0.1, 1.43, -0.05), Vector3(sx * 0.11, 1.42, 0.08), Vector3(sx * 0.1, 1.2, 0.115), Vector3(sx * 0.11, 1.05, 0.06)], [0.018, 0.018, 0.018, 0.018], bag.darkened(0.3), PART_FIXED, 0, 0.0, 0.0, 5, 0.5)
		"bag":
			var bag := Color(0.45, 0.28, 0.16)
			pb.tube([Vector3(-0.13, 1.44, -0.02), Vector3(0.0, 1.3, 0.12), Vector3(0.14, 1.06, 0.07)], [0.014, 0.014, 0.014], bag, PART_FIXED, 0, 0.0, 0.0, 5, 0.5)
			pb.ellipsoid(Vector3(0.19, 0.98, 0.02), Vector3(0.05, 0.1, 0.13), bag, PART_FIXED)
		"camera":
			pb.tube([Vector3(-0.1, 1.46, 0.02), Vector3(0.0, 1.3, 0.13), Vector3(0.1, 1.46, 0.02)], [0.01, 0.01, 0.01], Color(0.1, 0.1, 0.1), PART_FIXED, 0, 0.0, 0.0, 4)
			pb.ellipsoid(Vector3(0, 1.25, 0.15), Vector3(0.06, 0.04, 0.035), Color(0.12, 0.12, 0.13), PART_FIXED, 0, 0.0, 0.0, Basis(), 4, 8)
			pb.tube([Vector3(0, 1.25, 0.17), Vector3(0, 1.25, 0.22)], [0.026, 0.024], Color(0.2, 0.2, 0.22), PART_FIXED, 0, 0.0, 0.0, 8)
	return pb


static func _hair(pb: PersonBuilder, hc: Vector3, style: String, hat: bool) -> void:
	var h := Color.WHITE
	match style:
		"short":
			pb.ellipsoid(hc + Vector3(0, 0.035, -0.014), Vector3(0.1, 0.09, 0.108), h, PART_HAIR)
		"long":
			pb.ellipsoid(hc + Vector3(0, 0.03, -0.016), Vector3(0.103, 0.094, 0.11), h, PART_HAIR)
			pb.trunk([[hc + Vector3(0, 0.02, -0.04), 0.1, 0.07], [hc + Vector3(0, -0.1, -0.06), 0.1, 0.06], [hc + Vector3(0, -0.2, -0.07), 0.09, 0.04], [hc + Vector3(0, -0.24, -0.07), 0.05, 0.02]], h, PART_HAIR, 10)
		"ponytail":
			pb.ellipsoid(hc + Vector3(0, 0.03, -0.016), Vector3(0.1, 0.092, 0.108), h, PART_HAIR)
			pb.tube([hc + Vector3(0, 0.03, -0.1), hc + Vector3(0, -0.02, -0.14), hc + Vector3(0, -0.12, -0.15), hc + Vector3(0, -0.2, -0.13)], [0.035, 0.038, 0.03, 0.006], h, PART_HAIR, 0, 0.0, 0.0, 7)
		"bun":
			pb.ellipsoid(hc + Vector3(0, 0.03, -0.016), Vector3(0.1, 0.09, 0.108), h, PART_HAIR)
			pb.ellipsoid(hc + Vector3(0, 0.08, -0.085), Vector3(0.05, 0.048, 0.048), h, PART_HAIR)
		"bob":
			pb.ellipsoid(hc + Vector3(0, 0.02, -0.022), Vector3(0.11, 0.105, 0.11), h, PART_HAIR)
		"pigtails":
			pb.ellipsoid(hc + Vector3(0, 0.03, -0.016), Vector3(0.1, 0.092, 0.108), h, PART_HAIR)
			for sx: float in [-1.0, 1.0]:
				pb.tube([hc + Vector3(sx * 0.09, 0.0, -0.04), hc + Vector3(sx * 0.13, -0.06, -0.05), hc + Vector3(sx * 0.13, -0.15, -0.04)], [0.03, 0.032, 0.008], h, PART_HAIR, 0, 0.0, 0.0, 7)
		"bald":
			if not hat:
				pb.ellipsoid(hc + Vector3(0, -0.005, -0.03), Vector3(0.097, 0.06, 0.09), h, PART_HAIR)


static func _hat(pb: PersonBuilder, hc: Vector3, hat: String) -> void:
	match hat:
		"cap":
			var c := Color(0.85, 0.2, 0.15)
			pb.ellipsoid(hc + Vector3(0, 0.055, -0.006), Vector3(0.104, 0.075, 0.112), c, PART_FIXED)
			pb.ellipsoid(hc + Vector3(0, 0.05, 0.115), Vector3(0.078, 0.01, 0.07), c.darkened(0.15), PART_FIXED, 0, 0.0, 0.0, Basis(Vector3.RIGHT, 0.12), 4, 10)
		"sunhat":
			var c := Color(0.9, 0.82, 0.6)
			pb.ellipsoid(hc + Vector3(0, 0.07, -0.005), Vector3(0.1, 0.075, 0.105), c, PART_FIXED)
			pb.ellipsoid(hc + Vector3(0, 0.06, -0.005), Vector3(0.2, 0.012, 0.2), c.darkened(0.05), PART_FIXED, 0, 0.0, 0.0, Basis(), 5, 14)
			pb.tube([hc + Vector3(0, 0.075, -0.005), hc + Vector3(0, 0.1, -0.005)], [0.103, 0.098], Color(0.6, 0.25, 0.2), PART_FIXED, 0, 0.0, 0.0, 12)
		"flatcap":
			var c := Color(0.42, 0.38, 0.32)
			pb.ellipsoid(hc + Vector3(0, 0.06, 0.012), Vector3(0.108, 0.05, 0.122), c, PART_FIXED, 0, 0.0, 0.0, Basis(Vector3.RIGHT, 0.1))
			pb.ellipsoid(hc + Vector3(0, 0.04, 0.105), Vector3(0.08, 0.012, 0.045), c.darkened(0.1), PART_FIXED, 0, 0.0, 0.0, Basis(Vector3.RIGHT, 0.2), 4, 8)
