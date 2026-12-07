class_name Person
extends RefCounted
## How guests and staff look: smooth low-poly people lofted in code, with
## painted faces and hairlines, hair, hats, clothes and things carried, in a
## dozen guest types (age, build, hair, hat, outfit, accessory) and four staff
## uniforms. Colours and smaller choices come per person from palettes and a
## hash of their look, so a crowd is varied while each type is still one
## MultiMesh (one draw call).
##
## The person shader (shaders/person.gdshader) walks them without skeletons:
## legs and arms swing, knees and elbows bend, the shoulders twist, the body
## bobs and sways and the head nods; standing people shift their weight and
## look about. It also paints what geometry would cost: faces, hairlines, hems
## (shorts or trousers, sleeve length), belts, shirt patterns, uniform details
## and shoe soles. Per vertex it reads:
##   UV    = (limb: LIMB_*, the limb's pivot height: hip, shoulder or neck)
##   UV2   = (knee or elbow height, what the vertex is: a PART_* value)
##   COLOR = the colour of PART_FIXED vertices; for other parts, data about
##           them (see the PART_* notes below)
## and per instance (MultiMesh custom data, custom()): walk phase, stride and
## the look packed into two numbers.
## People face +Z with their feet at y = 0; adults stand about 1.75 m tall,
## children are built at adult size with a child's proportions (the guest's
## scale shrinks them).
##
## Budget: at most 1600 triangles and 1100 vertices per type (--peopletest).

## FIXED: COLOR. SHIRT, PANTS, SKIN, HAIR, ACCENT: palette colours (HAIR also
## reads COLOR as FACE does, for its strands). FACE: skin, with eyes, brows,
## mouth and the hairline painted; COLOR.rgb = direction from the head's centre
## (0..1), COLOR.a = hairline style / 8. TORSO: shirt above the belt, trousers
## below; COLOR = (belt height / 2, uniform / 8, shoulder height / 2).
## ARM: shirt above the sleeve's hem, skin below; COLOR = (sleeve / 4, uniform
## / 8, shoulder height / 2). LEG: trousers above the hem, skin below; COLOR =
## (leg kind / 4, uniform / 8). SHOE: the shoe palette (COLOR.a = 0) or COLOR,
## with a sole. ACCENT and FIXED with COLOR.a = 0.5: carried only by some (an
## optional extra: balloons, cameras).
enum { PART_FIXED, PART_SHIRT, PART_PANTS, PART_SKIN, PART_HAIR, PART_FACE, PART_TORSO, PART_ARM, PART_LEG, PART_SHOE, PART_ACCENT }
enum { LIMB_NONE, LIMB_LEG_L, LIMB_LEG_R, LIMB_ARM_L, LIMB_ARM_R, LIMB_HEAD, LIMB_BALLOON }
## Hairline styles painted on the head and shaping the hair shell.
enum { HL_NONE, HL_SHORT, HL_LONG, HL_BALDING, HL_BOB, HL_TIED, HL_CHILD, HL_CAP }
## Staff uniforms (painted by the shader; colours in UNIFORMS).
enum { UNI_NONE, UNI_RANGER, UNI_MECHANIC, UNI_CLEANER, UNI_DRIVER }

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
## Shoes: white trainers, black, brown, grey, red trainers, navy, tan, green.
const SHOES: Array[Color] = [
	Color(0.92, 0.92, 0.9), Color(0.12, 0.12, 0.13), Color(0.4, 0.25, 0.15), Color(0.5, 0.5, 0.52),
	Color(0.8, 0.22, 0.2), Color(0.18, 0.22, 0.38), Color(0.7, 0.55, 0.38), Color(0.25, 0.42, 0.3),
]
## Hats, bags, balloons and shirt trims.
const ACCENTS: Array[Color] = [
	Color(0.85, 0.2, 0.17), Color(0.16, 0.24, 0.45), Color(0.96, 0.82, 0.25), Color(0.22, 0.55, 0.3),
	Color(0.95, 0.55, 0.15), Color(0.15, 0.6, 0.62), Color(0.55, 0.3, 0.7), Color(0.95, 0.95, 0.92),
]
## Per uniform (UNI_RANGER...): shirt, trousers, trim.
const UNIFORMS: Array[Color] = [
	Color(0.68, 0.62, 0.44), Color(0.36, 0.38, 0.24), Color(0.3, 0.36, 0.2),
	Color(0.9, 0.46, 0.13), Color(0.86, 0.43, 0.12), Color(0.86, 0.9, 0.55),
	Color(0.24, 0.48, 0.78), Color(0.2, 0.24, 0.32), Color(0.95, 0.95, 0.92),
	Color(0.94, 0.94, 0.9), Color(0.15, 0.2, 0.32), Color(0.12, 0.5, 0.45),
]
const EYES: Array[Color] = [Color(0.22, 0.13, 0.07), Color(0.12, 0.08, 0.05), Color(0.25, 0.42, 0.6), Color(0.3, 0.42, 0.25)]

## Body and outfit types. age: who wears it ("Staff" for uniforms); build:
## m(asculine) or f(eminine); hair: short, long, ponytail, bun, bob, pigtails,
## bald; hat: cap, sunhat, bucket, flatcap, ranger, peaked or ""; outfit:
## trousers, shorts, skirt, dress (the shader picks trouser and shorts lengths
## per person); sleeves: any (picked per person), short, long, rolled; extra:
## backpack, bag, camera, balloon or ""; uniform: a UNI_* value.
const TYPES: Array[Dictionary] = [
	{"age": "Adult", "build": "m", "hair": "short", "hat": "", "outfit": "trousers", "sleeves": "any", "extra": ""},
	{"age": "Adult", "build": "m", "hair": "short", "hat": "cap", "outfit": "shorts", "sleeves": "any", "extra": "backpack"},
	{"age": "Adult", "build": "m", "hair": "bald", "hat": "", "outfit": "trousers", "sleeves": "any", "extra": "camera"},
	{"age": "Adult", "build": "m", "hair": "short", "hat": "bucket", "outfit": "shorts", "sleeves": "any", "extra": "camera"},
	{"age": "Adult", "build": "f", "hair": "ponytail", "hat": "cap", "outfit": "shorts", "sleeves": "any", "extra": "backpack"},
	{"age": "Adult", "build": "f", "hair": "long", "hat": "sunhat", "outfit": "dress", "sleeves": "short", "extra": ""},
	{"age": "Adult", "build": "f", "hair": "bob", "hat": "", "outfit": "trousers", "sleeves": "any", "extra": "bag"},
	{"age": "Adult", "build": "f", "hair": "bun", "hat": "", "outfit": "skirt", "sleeves": "any", "extra": "bag"},
	{"age": "Child", "build": "m", "hair": "short", "hat": "cap", "outfit": "shorts", "sleeves": "short", "extra": "balloon"},
	{"age": "Child", "build": "f", "hair": "pigtails", "hat": "", "outfit": "dress", "sleeves": "short", "extra": "backpack"},
	{"age": "Senior", "build": "m", "hair": "bald", "hat": "flatcap", "outfit": "trousers", "sleeves": "long", "extra": ""},
	{"age": "Senior", "build": "f", "hair": "bob", "hat": "", "outfit": "skirt", "sleeves": "any", "extra": "bag"},
	# Staff (VisitorRenderer draws none of these: no guest wears them).
	{"age": "Staff", "build": "m", "hair": "short", "hat": "cap", "outfit": "trousers", "sleeves": "short", "extra": "", "uniform": UNI_CLEANER},
	{"age": "Staff", "build": "m", "hair": "short", "hat": "ranger", "outfit": "trousers", "sleeves": "rolled", "extra": "", "uniform": UNI_RANGER},
	{"age": "Staff", "build": "m", "hair": "short", "hat": "cap", "outfit": "trousers", "sleeves": "long", "extra": "", "uniform": UNI_MECHANIC},
	{"age": "Staff", "build": "f", "hair": "ponytail", "hat": "peaked", "outfit": "trousers", "sleeves": "short", "extra": "", "uniform": UNI_DRIVER},
]
## Cleaners on foot (the uniform comes with the type: the look only gives skin and hair).
const TYPE_STAFF := 12
const TYPE_CLEANER := 12
const TYPE_RANGER := 13
const TYPE_MECHANIC := 14
const TYPE_DRIVER := 15

const MAX_TRIS := 1600
const MAX_VERTS := 1100

static var _meshes: Array[ArrayMesh] = []
static var _palette: ImageTexture


## One mesh per type, for the person shader.
static func meshes() -> Array[ArrayMesh]:
	if _meshes.is_empty():
		for t in TYPES:
			_meshes.append(_build(t).mesh())
	return _meshes


## The types worn by an age group ("Child", "Adult", "Senior", "Staff").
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


## A staff member's look (the uniform itself comes with the type).
static func staff_look() -> Vector4i:
	return Vector4i(SHIRT_CLEANER, 0, randi() % SKINS.size(), randi() % 6)


## The smaller choices that follow from a look (so they need no saving):
## Vector4i(shirt pattern 0..3, sleeves 0..3, shoes 0..7, hem 0..3).
static func style_of(look: Vector4i) -> Vector4i:
	var h := _style_hash(look)
	return Vector4i(PATTERNS[h & 7], (h >> 3) & 3, (h >> 5) & 7, (h >> 8) & 3)


const PATTERNS: Array[int] = [0, 0, 0, 1, 2, 3, 0, 1]


static func _style_hash(look: Vector4i) -> int:
	var h := (look.x * 7919 + look.y * 104729 + look.z * 1299709 + look.w * 15485863) * 2654435761
	return (h >> 7) ^ (h >> 17)


## The MultiMesh custom data for one person: walk phase, stride and the look
## packed into two numbers of at most 11 bits (exact even as half floats):
## shirt + 16 pants + 128 pattern + 512 sleeves, skin + 8 hair + 64 shoes + 512 hem.
## (Called for every guest every frame: style_of() is inlined.)
static func custom(phase: float, stride: float, look: Vector4i) -> Color:
	var h := (look.x * 7919 + look.y * 104729 + look.z * 1299709 + look.w * 15485863) * 2654435761
	h = (h >> 7) ^ (h >> 17)
	var a := (look.x & 15) | ((look.y & 7) << 4) | (PATTERNS[h & 7] << 7) | (((h >> 3) & 3) << 9)
	var b := (look.z & 7) | ((look.w & 7) << 3) | (((h >> 5) & 7) << 6) | (((h >> 8) & 3) << 9)
	return Color(fposmod(phase, TAU), stride, a, b)


## All palettes in one small texture, a row each: shirts, trousers, skin,
## hair, shoes, accents, uniforms, eyes.
static func palette() -> ImageTexture:
	if _palette == null:
		var img := Image.create(16, 8, false, Image.FORMAT_RGB8)
		var rows: Array = [SHIRTS, PANTS, SKINS, HAIRS, SHOES, ACCENTS, UNIFORMS, EYES]
		for y in rows.size():
			var row: Array[Color] = rows[y]
			for x in 16:
				img.set_pixel(x, y, row[mini(x, row.size() - 1)])
		_palette = ImageTexture.create_from_image(img)
	return _palette


## A single animated person (staff on foot, the player): a one-instance
## MultiMesh. Update it with set_pose().
static func single(type: int, look: Vector4i) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# Colours on too: without them this renderer reads the custom data as colours.
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = meshes()[type]
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D())
	mm.set_instance_color(0, Color.WHITE)
	mm.set_instance_custom_data(0, custom(0.0, 0.0, look))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.set_meta("look", look)
	return mmi


static func set_pose(mmi: MultiMeshInstance3D, phase: float, stride: float) -> void:
	mmi.multimesh.set_instance_custom_data(0, custom(phase, stride, mmi.get_meta("look")))


## Adds a still person, posed and coloured, to a MeshBuilder (drivers and
## passengers baked into a vehicle's mesh, figures on buildings). `seated`
## bends hips and knees. Painted details (faces, patterns) are left out.
static func bake(mb: MeshBuilder, xf: Transform3D, type: int, look: Vector4i, seated: bool, arms_forward := 0.0) -> void:
	var t: Dictionary = TYPES[type]
	var pb := _build(t)
	var st := style_of(look)
	var uni := int(t.get("uniform", UNI_NONE))
	var shirt := SHIRTS[look.x % SHIRTS.size()]
	var pants := PANTS[look.y % PANTS.size()]
	var accent := ACCENTS[(st.z + look.x * 3 + look.w) & 7]
	if uni != UNI_NONE:
		shirt = UNIFORMS[(uni - 1) * 3]
		pants = UNIFORMS[(uni - 1) * 3 + 1]
		accent = UNIFORMS[(uni - 1) * 3 + 2]
	var skin := SKINS[look.z % SKINS.size()]
	var hair := HAIRS[look.w % HAIRS.size()]
	var optional := ((look.x ^ look.y) & 1) == 0
	var keep := mb.mat
	mb.mat = Tex.S_PLAIN
	for k in range(0, pb.idx.size(), 3):
		var p: Array[Vector3] = []
		var nr: Array[Vector3] = []
		var mid := Vector3.ZERO
		var i0 := pb.idx[k]
		var vc := pb.colors[i0]
		var part := int(pb.uv2[i0].y)
		if (part == PART_FIXED or part == PART_ACCENT) and absf(vc.a - 0.5) < 0.1 and not optional:
			continue
		for m in 3:
			var i := pb.idx[k + m]
			var v := pb.verts[i]
			var n := pb.normals[i]
			mid += v / 3.0
			var limb := int(pb.uv[i].x)
			var pivot := pb.uv[i].y
			var bend_at := pb.uv2[i].x
			var hip := 0.0
			var knee := 0.0
			if limb == LIMB_LEG_L or limb == LIMB_LEG_R:
				hip = -1.45 if seated else 0.0
				knee = 1.5 if seated else 0.0
			elif limb == LIMB_ARM_L or limb == LIMB_ARM_R:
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
		var col := vc
		match part:
			PART_SHIRT:
				col = shirt
			PART_PANTS:
				col = pants
			PART_SKIN, PART_FACE:
				col = skin
			PART_HAIR:
				col = hair
			PART_ACCENT:
				col = accent
			PART_SHOE:
				col = vc if vc.a > 0.5 else SHOES[st.z]
			PART_TORSO:
				col = shirt if mid.y >= vc.r * 2.0 else pants
			PART_ARM:
				col = shirt if mid.y >= pb.uv2[i0].x + 0.12 or int(vc.r * 4.0 + 0.5) == 2 else skin
			PART_LEG:
				var kind := int(vc.r * 4.0 + 0.5)
				var hem := -1.0 if kind == 0 else (pb.uv2[i0].x + 0.13 if kind == 1 else 9.0)
				col = (shirt if uni == UNI_MECHANIC else pants) if mid.y >= hem else skin
		mb.smooth_tri(p[0], p[1], p[2], nr[0], nr[1], nr[2], Color(col, 1.0))
	mb.mat = keep


static func _rot_x(v: Vector3, pivot_y: float, a: float, is_normal := false) -> Vector3:
	var y := v.y - (0.0 if is_normal else pivot_y)
	var z := v.z
	var c := cos(a)
	var s := sin(a)
	return Vector3(v.x, y * c - z * s + (0.0 if is_normal else pivot_y), y * s + z * c)


## How much of the head a hairline style covers in direction `d` (unit, from
## the head's centre, +Z forward): 0 bare, 1 hair. The shader paints the same.
## (front, sides, back): how high the hairline is there, -1..1.
const HAIRLINES: Array[Vector3] = [
	Vector3(2, 2, 2), Vector3(0.5, 0.16, -0.5), Vector3(0.44, -0.45, -0.95), Vector3(2, 2, 2),
	Vector3(0.2, -0.5, -0.8), Vector3(0.48, 0.02, -0.62), Vector3(0.4, 0.12, -0.55), Vector3(0.34, 0.12, -0.12),
]


static func hair_mask(d: Vector3, style: int) -> float:
	if style == HL_NONE:
		return 0.0
	if style == HL_BALDING:
		var band := (1.0 - smoothstep(0.12, 0.3, d.y)) * smoothstep(-0.55, -0.38, d.y)
		return band * (1.0 - smoothstep(0.1, 0.4, d.z))
	var l := HAIRLINES[style]
	var line := lerpf(l.y, l.x, smoothstep(0.0, 0.75, d.z)) if d.z >= 0.0 else lerpf(l.y, l.z, smoothstep(0.0, 0.8, -d.z))
	return smoothstep(line - 0.07, line + 0.07, d.y)


# --- Building --------------------------------------------------------------

class PersonBuilder:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()

	## Adds a Loft grid as one part of one limb.
	func emit(g: Dictionary, local: Transform3D, col: Color, part: int, limb: int, pivot: float, bend: float) -> void:
		var base := verts.size()
		var nb := local.basis.inverse().transposed()
		var pos: PackedVector3Array = g["pos"]
		var nrm: PackedVector3Array = g["nrm"]
		for i in pos.size():
			verts.append(local * pos[i])
			normals.append((nb * nrm[i]).normalized())
			colors.append(col)
			uv.append(Vector2(limb, pivot))
			uv2.append(Vector2(bend, part))
		for i: int in g["idx"]:
			idx.append(base + i)

	## Like emit(), with each vertex's direction from the head's centre in its
	## colour (faces and hair are painted from it).
	func emit_head(g: Dictionary, part: int, pivot: float, hc: Vector3, hr: Vector3, style: int) -> void:
		var base := colors.size()
		emit(g, Transform3D(), Color.WHITE, part, LIMB_HEAD, pivot, 0.0)
		for i in range(base, verts.size()):
			var d := ((verts[i] - hc) / hr).normalized()
			colors[i] = Color(d.x * 0.5 + 0.5, d.y * 0.5 + 0.5, d.z * 0.5 + 0.5, style / 8.0)

	func ellipsoid(c: Vector3, r: Vector3, col: Color, part: int, limb := 0, pivot := 0.0, bend := 0.0, basis := Basis(), bands := 5, segs := 8) -> void:
		emit(Loft.grid(Loft.ellipsoid_rings(r, bands), segs), Transform3D(basis, c), col, part, limb, pivot, bend)

	func tube(points: Array, radii: Array, col: Color, part: int, limb := 0, pivot := 0.0, bend := 0.0, segs := 8, flat := 1.0, caps := true) -> void:
		emit(Loft.grid(Loft.tube_rings(points, radii, flat), segs, caps), Transform3D(), col, part, limb, pivot, bend)

	## A tube of rings [centre, half-width (x), half-depth behind, half-depth
	## in front] going up (or along any line).
	func rings(r: Array, col: Color, part: int, segs := 12, limb := 0, pivot := 0.0, bend := 0.0, caps := true) -> void:
		emit(Loft.grid(r, segs, caps), Transform3D(), col, part, limb, pivot, bend)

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


## Vertex and triangle counts of every type: [[verts, tris], ...].
static func counts() -> Array:
	var out: Array = []
	for t in TYPES:
		var pb := _build(t)
		out.append([pb.verts.size(), pb.idx.size() / 3])
	return out


## --peopletest: every type within MAX_TRIS / MAX_VERTS, every look packed
## into custom data and read back as the shader does, every type bakes.
## The last line is PEOPLETEST PASS or FAIL.
static func self_test() -> Array[String]:
	var out: Array[String] = []
	var ok := true
	var total := 0
	var guests := 0
	var c := counts()
	for i in TYPES.size():
		var vt: Array = c[i]
		out.append("PEOPLE type %d %s %s/%s/%s: %d verts, %d tris" % [i, TYPES[i]["age"], TYPES[i]["hair"], TYPES[i]["hat"], TYPES[i]["outfit"], vt[0], vt[1]])
		if int(vt[0]) > MAX_VERTS or int(vt[1]) > MAX_TRIS:
			ok = false
		if TYPES[i]["age"] != "Staff":
			total += int(vt[1])
			guests += 1
	var bad := 0
	for x in SHIRTS.size():
		for y in PANTS.size():
			for z in SKINS.size():
				for w in HAIRS.size():
					var look := Vector4i(x, y, z, w)
					var cd := custom(1.0, 0.4, look)
					var st := style_of(look)
					var za := int(cd.b)
					var wa := int(cd.a)
					if za > 2047 or wa > 2047 or za & 15 != x or (za >> 4) & 7 != y or (za >> 7) & 3 != st.x or (za >> 9) & 3 != st.y \
							or wa & 7 != z or (wa >> 3) & 7 != w or (wa >> 6) & 7 != st.z or (wa >> 9) & 3 != st.w:
						bad += 1
	if bad > 0:
		ok = false
	var baked := 0
	for i in TYPES.size():
		var mb := MeshBuilder.new()
		bake(mb, Transform3D(), i, Vector4i(i % GUEST_SHIRTS, i % PANTS.size(), i % SKINS.size(), i % HAIRS.size()), i % 2 == 0)
		if mb.verts.size() >= 3:
			baked += 1
	if baked != TYPES.size():
		ok = false
	out.append("PEOPLETEST %s: %d types, guests average %d tris (budget %d tris, %d verts), %d bad looks, %d of %d baked" % [
			"PASS" if ok else "FAIL", TYPES.size(), total / maxi(guests, 1), MAX_TRIS, MAX_VERTS, bad, baked, TYPES.size()])
	return out


## Body measurements for an age group and build (model space: adults 1.75 m).
static func _proportions(age: String, fem: bool) -> Dictionary:
	var p := {
		"hip": 0.93, "knee": 0.5, "shoulder": 1.44, "elbow": 1.14, "wrist": 0.87,
		"sw": 0.192, "lx": 0.088, "hipw": 0.152, "waist": 0.142, "chest": 0.166, "depth": 0.102, "bust": 0.0,
		"neck": 1.51, "neck_r": 0.047, "hc": Vector3(0, 1.645, 0.012), "hr": Vector3(0.094, 0.114, 0.104),
		"leg_r": [0.088, 0.074, 0.051, 0.057, 0.037], "arm_r": 1.0, "stoop": 0.0, "foot": 1.0,
	}
	if fem:
		p.merge({"sw": 0.17, "lx": 0.085, "hipw": 0.17, "waist": 0.124, "chest": 0.148, "depth": 0.097, "bust": 0.024,
			"neck_r": 0.041, "hr": Vector3(0.09, 0.11, 0.1), "leg_r": [0.09, 0.072, 0.047, 0.052, 0.032], "arm_r": 0.86, "foot": 0.9}, true)
	if age == "Child":
		p.merge({"hip": 0.8, "knee": 0.44, "shoulder": 1.3, "elbow": 1.04, "wrist": 0.81,
			"sw": 0.172, "lx": 0.082, "hipw": 0.15, "waist": 0.152, "chest": 0.158, "depth": 0.11, "bust": 0.0,
			"neck": 1.37, "neck_r": 0.05, "hc": Vector3(0, 1.525, 0.012), "hr": Vector3(0.118, 0.15, 0.132),
			"leg_r": [0.08, 0.068, 0.05, 0.055, 0.037], "arm_r": 0.95, "foot": 1.0}, true)
	elif age == "Senior":
		p["waist"] = float(p["waist"]) + 0.018
		p["hipw"] = float(p["hipw"]) + 0.008
		p["sw"] = float(p["sw"]) - 0.008
		p["shoulder"] = float(p["shoulder"]) - 0.015
		p["neck"] = float(p["neck"]) - 0.025
		p["hc"] = (p["hc"] as Vector3) + Vector3(0, -0.035, 0.045)
		p["stoop"] = 0.05
	if fem and age != "Child":
		# A little shorter overall.
		for k: String in ["hip", "knee", "shoulder", "elbow", "wrist", "neck"]:
			p[k] = float(p[k]) * 0.97
		p["hc"] = Vector3(0, (p["hc"] as Vector3).y * 0.97, (p["hc"] as Vector3).z)
	return p


## The head's profile: rings [y, width, depth behind, depth in front, z], in
## units of the head's radii. Chin at the bottom, crown at the top.
const HEAD_RINGS: Array = [
	[-0.97, 0.3, 0.1, 0.24, 0.3], [-0.8, 0.56, 0.42, 0.52, 0.17], [-0.52, 0.8, 0.8, 0.7, 0.05],
	[-0.18, 0.92, 0.94, 0.86, 0.0], [0.16, 0.97, 0.99, 0.91, 0.0], [0.5, 0.92, 0.98, 0.86, -0.02],
	[0.8, 0.7, 0.8, 0.62, -0.04], [0.97, 0.32, 0.38, 0.28, -0.05], [1.0, 0.0, 0.0, 0.0, -0.05],
]


static func _head_rings(hc: Vector3, hr: Vector3, from: int, grow := 1.0) -> Array:
	var out: Array = []
	for i in range(from, HEAD_RINGS.size()):
		var r: Array = HEAD_RINGS[i]
		out.append([hc + Vector3(0, float(r[0]) * hr.y * grow, float(r[4]) * hr.z), float(r[1]) * hr.x * grow, float(r[2]) * hr.z * grow, float(r[3]) * hr.z * grow])
	return out


## A shell over the head, `thick` out where `style`'s mask is 1 and sunk just
## inside the head where it is 0, so it rises out of the scalp along the line.
static func _shell(pb: PersonBuilder, hc: Vector3, hr: Vector3, pivot: float, style: int, thick: float, part: int, col := Color.WHITE) -> void:
	var g := Loft.grid(_head_rings(hc, hr, 3 if style == HL_CAP else 2), 10)
	var pos: PackedVector3Array = g["pos"]
	var nrm: PackedVector3Array = g["nrm"]
	for i in pos.size():
		var d := ((pos[i] - hc) / hr).normalized()
		var m := hair_mask(d, style)
		pos[i] += nrm[i] * (thick * m - 0.008 * (1.0 - m))
	g["pos"] = pos
	if part == PART_HAIR:
		pb.emit_head(g, part, pivot, hc, hr, style)
	else:
		pb.emit(g, Transform3D(), col, part, LIMB_HEAD, pivot, 0.0)


static func _build(t: Dictionary) -> PersonBuilder:
	var pb := PersonBuilder.new()
	var fem: bool = t["build"] == "f"
	var age: String = t["age"]
	var child := age == "Child"
	var outfit: String = t["outfit"]
	var uni := int(t.get("uniform", UNI_NONE))
	var staff := uni != UNI_NONE
	var p := _proportions(age, fem)
	var hip: float = p["hip"]
	var knee: float = p["knee"]
	var sh: float = p["shoulder"]
	var elbow: float = p["elbow"]
	var wrist: float = p["wrist"]
	var sw: float = p["sw"]
	var lx: float = p["lx"]
	var depth: float = p["depth"]
	var bust: float = p["bust"]
	var stoop: float = p["stoop"]
	var neck: float = p["neck"]
	var hc: Vector3 = p["hc"]
	var hr: Vector3 = p["hr"]
	var foot: float = p["foot"]

	# --- Legs and shoes ------------------------------------------------------
	var leg_kind := 0 if outfit == "trousers" else (1 if outfit == "shorts" else 2)
	var leg_col := Color(leg_kind / 4.0, uni / 8.0, 0.0)
	var boots := Color(0.3, 0.2, 0.12, 1.0)
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var limb := LIMB_LEG_L if side == 0 else LIMB_LEG_R
		var x := sx * lx
		var lr: Array = p["leg_r"]
		pb.tube([Vector3(x, hip + 0.03, 0.0), Vector3(x, lerpf(hip, knee, 0.45), 0.006), Vector3(x, knee, 0.012), Vector3(x, knee * 0.6, -0.014), Vector3(x, 0.085, 0.0)],
				lr, leg_col, PART_LEG, limb, hip, knee, 8, 1.0, false)
		# A shoe: a loft from heel to toe with a flat sole (the shader paints it).
		var fz := 0.035
		var fl := foot
		var srings: Array = [
			[Vector3(x, 0.045, fz - 0.07 * fl), 0.03 * fl, 0.035, 0.03],
			[Vector3(x, 0.05, fz - 0.04 * fl), 0.045 * fl, 0.06, 0.042, 2.4],
			[Vector3(x * 1.03, 0.045, fz + 0.035 * fl), 0.05 * fl, 0.045, 0.04, 2.6],
			[Vector3(x * 1.04, 0.035, fz + 0.1 * fl), 0.048 * fl, 0.03, 0.03, 2.6],
			[Vector3(x * 1.04, 0.03, fz + 0.14 * fl), 0.03 * fl, 0.018, 0.026],
		]
		if staff:
			pb.rings(srings, boots, PART_SHOE, 8, limb, hip, knee)
		else:
			pb.rings(srings, Color(0, 0, 0, 0), PART_SHOE, 8, limb, hip, knee)

	# --- Body ------------------------------------------------------------------
	var belt := hip + 0.06
	if outfit == "dress":
		belt = 0.0
	var torso_col := Color(belt / 2.0, uni / 8.0, sh / 2.0)
	var w: float = p["waist"]
	var hw: float = p["hipw"]
	var ch: float = p["chest"]
	pb.rings([
		[Vector3(0, hip - 0.13, 0), 0.085, 0.06, 0.06],
		[Vector3(0, hip - 0.065, 0), hw * 0.93, depth * 0.92, depth * 0.88],
		[Vector3(0, hip, 0), hw, depth, depth],
		[Vector3(0, hip + 0.12, 0.004), w, depth * 0.95, depth * 0.92],
		[Vector3(0, sh - 0.21, 0.008), ch, depth * 1.04, depth * 1.08 + bust],
		[Vector3(0, sh - 0.1, -stoop * 0.3), sw - 0.012, depth * 1.06, depth * 1.0 + bust * 0.4],
		[Vector3(0, sh - 0.03, -stoop * 0.5), sw - 0.022, depth * 0.94, depth * 0.86],
		[Vector3(0, sh + 0.02, -stoop * 0.4), sw * 0.66, depth * 0.74, depth * 0.68],
		[Vector3(0, neck - 0.025, -stoop * 0.2), float(p["neck_r"]) * 1.3, float(p["neck_r"]) * 1.15, float(p["neck_r"]) * 1.15],
	], torso_col, PART_TORSO, 12)
	if outfit == "skirt" or outfit == "dress":
		var hem_y := knee + (0.06 if child else 0.03)
		var sk_col := Color(0.0 if outfit == "dress" else 1.0, uni / 8.0, sh / 2.0)
		pb.rings([
			[Vector3(0, hem_y, -0.01), hw + 0.07, depth + 0.1, depth + 0.11],
			[Vector3(0, hem_y + 0.015, -0.01), hw + 0.068, depth + 0.098, depth + 0.108],
			[Vector3(0, lerpf(hem_y, hip, 0.55), -0.005), hw + 0.045, depth + 0.06, depth + 0.065],
			[Vector3(0, hip, 0), hw + 0.014, depth + 0.012, depth + 0.012],
			[Vector3(0, hip + 0.1, 0.004), w + 0.004, depth * 0.95 + 0.004, depth * 0.92 + 0.004],
		], sk_col, PART_TORSO, 12, 0, 0.0, 0.0, false)

	# --- Arms and hands ----------------------------------------------------------
	var sleeve_kind := {"any": 0, "short": 1, "long": 2, "rolled": 3}.get(String(t["sleeves"]), 0) as int
	var arm_col := Color(sleeve_kind / 4.0, uni / 8.0, sh / 2.0)
	var ar: float = p["arm_r"]
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var limb := LIMB_ARM_L if side == 0 else LIMB_ARM_R
		var ax := sw + 0.012
		var pts := [
			Vector3(sx * (sw - 0.075), sh - 0.035, -stoop * 0.4), Vector3(sx * (sw - 0.018), sh - 0.05, -stoop * 0.4),
			Vector3(sx * (ax + 0.004), lerpf(sh, elbow, 0.55), -0.01), Vector3(sx * (ax + 0.01), elbow, -0.016),
			Vector3(sx * (ax + 0.016), lerpf(elbow, wrist, 0.5), 0.004), Vector3(sx * (ax + 0.018), wrist, 0.022),
		]
		pb.tube(pts, [0.05 * ar, 0.054 * ar, 0.045 * ar, 0.038 * ar, 0.036 * ar, 0.028 * ar], arm_col, PART_ARM, limb, sh, elbow, 7, 1.0, false)
		# A mitten hand, palm in, and a thumb.
		var hx := sx * (ax + 0.019)
		var hz := 0.026
		var hs := ar * (1.08 if child else 1.0)
		pb.rings([
			[Vector3(hx, wrist + 0.012, hz), 0.022 * hs, 0.025 * hs, 0.025 * hs],
			[Vector3(hx, wrist - 0.03 * hs, hz + 0.002), 0.02 * hs, 0.038 * hs, 0.038 * hs],
			[Vector3(hx, wrist - 0.07 * hs, hz + 0.006), 0.016 * hs, 0.034 * hs, 0.036 * hs],
			[Vector3(hx, wrist - 0.095 * hs, hz + 0.008), 0.008 * hs, 0.018 * hs, 0.02 * hs],
		], Color.WHITE, PART_SKIN, 6, limb, sh, elbow)
		pb.tube([Vector3(hx - sx * 0.008, wrist - 0.02 * hs, hz + 0.03 * hs), Vector3(hx - sx * 0.012, wrist - 0.055 * hs, hz + 0.042 * hs)],
				[0.012 * hs, 0.008 * hs], Color.WHITE, PART_SKIN, limb, sh, elbow, 4)

	# --- Neck and head -------------------------------------------------------------
	var pivot := neck - 0.03
	var nr: float = p["neck_r"]
	pb.tube([Vector3(0, neck - 0.07, -stoop * 0.25), Vector3(0, neck + 0.02, -stoop * 0.05 + 0.004), Vector3(0, hc.y - hr.y * 0.45, hc.z - hr.z * 0.15)],
			[nr * 1.05, nr, nr * 0.98], Color.WHITE, PART_SKIN, LIMB_HEAD, pivot, 0.0, 8, 1.0, false)
	var hair: String = t["hair"]
	var hat: String = t["hat"]
	var style: int = {"short": HL_SHORT, "long": HL_LONG, "ponytail": HL_TIED, "bun": HL_TIED, "bob": HL_BOB,
			"pigtails": HL_LONG, "bald": HL_BALDING}.get(hair, HL_SHORT)
	if child and style == HL_SHORT:
		style = HL_CHILD
	pb.emit_head(Loft.grid(_head_rings(hc, hr, 0), 12), PART_FACE, pivot, hc, hr, style)
	# Nose and ears.
	var s := hr.y / 0.118
	pb.tube([hc + Vector3(0, -0.004 * s, hr.z * 0.84), hc + Vector3(0, -0.022 * s, hr.z * 1.0), hc + Vector3(0, -0.032 * s, hr.z * 1.0)],
			[0.014 * s, 0.012 * s, 0.008 * s], Color.WHITE, PART_SKIN, LIMB_HEAD, pivot, 0.0, 5)
	if style != HL_LONG and style != HL_BOB:
		for sx: float in [-1.0, 1.0]:
			pb.ellipsoid(hc + Vector3(sx * hr.x * 0.93, -0.012 * s, -0.004), Vector3(0.012, 0.026, 0.018) * s, Color.WHITE, PART_SKIN, LIMB_HEAD, pivot, 0.0, Basis(), 3, 6)
	# Hair: a shell rising from the painted hairline, and what hangs from it.
	var thick: float = {HL_SHORT: 0.014, HL_LONG: 0.02, HL_BALDING: 0.008, HL_BOB: 0.026, HL_TIED: 0.01, HL_CHILD: 0.018}.get(style, 0.014)
	if not (style == HL_BALDING and hat != ""):
		_shell(pb, hc, hr, pivot, style, thick * s, PART_HAIR)
	match hair:
		"long":
			pb.rings([
				[hc + Vector3(0, 0.02 * s, -0.035 * s), 0.09 * s, 0.075 * s, 0.03 * s],
				[hc + Vector3(0, -0.1 * s, -0.055 * s), 0.1 * s, 0.065 * s, 0.03 * s],
				[hc + Vector3(0, -0.2 * s, -0.07 * s), 0.09 * s, 0.045 * s, 0.025 * s],
				[hc + Vector3(0, -0.25 * s, -0.075 * s), 0.05 * s, 0.02 * s, 0.015 * s],
			], Color.WHITE, PART_HAIR, 8, LIMB_HEAD, pivot)
		"ponytail":
			pb.tube([hc + Vector3(0, 0.04 * s, -0.095 * s), hc + Vector3(0, 0.0, -0.135 * s), hc + Vector3(0, -0.1 * s, -0.145 * s), hc + Vector3(0, -0.19 * s, -0.125 * s)],
					[0.03 * s, 0.036 * s, 0.028 * s, 0.006 * s], Color.WHITE, PART_HAIR, LIMB_HEAD, pivot, 0.0, 6)
		"bun":
			pb.ellipsoid(hc + Vector3(0, 0.075 * s, -0.09 * s), Vector3(0.048, 0.044, 0.044) * s, Color.WHITE, PART_HAIR, LIMB_HEAD, pivot, 0.0, Basis(), 4, 7)
		"pigtails":
			for sx: float in [-1.0, 1.0]:
				pb.tube([hc + Vector3(sx * 0.085 * s, 0.0, -0.04 * s), hc + Vector3(sx * 0.12 * s, -0.06 * s, -0.05 * s), hc + Vector3(sx * 0.125 * s, -0.15 * s, -0.04 * s)],
						[0.03 * s, 0.03 * s, 0.006 * s], Color.WHITE, PART_HAIR, LIMB_HEAD, pivot, 0.0, 6)
	_hat(pb, hc, hr, pivot, hat, staff, uni)

	# --- Things carried --------------------------------------------------------------
	var opt := Color(0.1, 0.1, 0.11, 0.5)
	match String(t["extra"]):
		"backpack":
			var bz := -depth - 0.012
			var by := sh - 0.2
			var bs := 0.85 if child else 1.0
			pb.rings([
				[Vector3(0, by, bz + 0.01), 0.12 * bs, 0.15 * bs, 0.15 * bs, 3.0],
				[Vector3(0, by, bz - 0.06 * bs), 0.13 * bs, 0.165 * bs, 0.16 * bs, 3.0],
				[Vector3(0, by - 0.01, bz - 0.12 * bs), 0.11 * bs, 0.14 * bs, 0.14 * bs, 3.0],
			], Color.WHITE, PART_ACCENT, 8)
			for sx: float in [-1.0, 1.0]:
				pb.tube([Vector3(sx * 0.085, sh - 0.01, -depth * 0.6), Vector3(sx * 0.09, sh + 0.01, depth * 0.3), Vector3(sx * 0.095, sh - 0.12, depth + 0.012 + bust), Vector3(sx * 0.1, sh - 0.3, depth * 0.9)],
						[0.016, 0.016, 0.016, 0.016], Color(0.15, 0.15, 0.16), PART_FIXED, 0, 0.0, 0.0, 4, 0.5)
		"bag":
			var bag := Color(0.45, 0.28, 0.16)
			pb.tube([Vector3(-0.12, sh + 0.0, -0.01), Vector3(0.0, sh - 0.17, depth + 0.02 + bust), Vector3(0.15, hip + 0.1, 0.06)], [0.012, 0.012, 0.012], bag.darkened(0.3), PART_FIXED, 0, 0.0, 0.0, 4, 0.5)
			pb.rings([
				[Vector3(0.155, hip + 0.06, -0.06), 0.035, 0.08, 0.08, 3.0],
				[Vector3(0.155, hip + 0.06, 0.02), 0.045, 0.1, 0.09, 3.0],
				[Vector3(0.155, hip + 0.06, 0.1), 0.035, 0.08, 0.08, 3.0],
			], bag, PART_FIXED, 6)
		"camera":
			var cz := depth + 0.03 + bust
			pb.tube([Vector3(-0.1, sh + 0.02, -0.01), Vector3(0.0, sh - 0.18, cz), Vector3(0.1, sh + 0.02, -0.01)], [0.009, 0.009, 0.009], opt, PART_FIXED, 0, 0.0, 0.0, 4)
			pb.rings([
				[Vector3(0, sh - 0.21, cz - 0.01), 0.06, 0.04, 0.04, 3.0],
				[Vector3(0, sh - 0.21, cz + 0.04), 0.06, 0.04, 0.04, 3.0],
			], opt, PART_FIXED, 8)
			pb.tube([Vector3(0, sh - 0.215, cz + 0.04), Vector3(0, sh - 0.215, cz + 0.08)], [0.026, 0.024], Color(0.25, 0.25, 0.27, 0.5), PART_FIXED, 0, 0.0, 0.0, 8)
		"balloon":
			# Held in the right hand: the string's foot follows the arm, the
			# balloon (its own limb) bobs on the breeze.
			var hand := Vector3(-(sw + 0.03), wrist - 0.06, 0.03)
			var top := Vector3(-(sw + 0.08), 2.15, 0.05)
			var base := pb.verts.size()
			pb.tube([hand, hand.lerp(top, 0.5), top], [0.004, 0.004, 0.004], Color(0.9, 0.9, 0.9, 0.5), PART_FIXED, LIMB_ARM_R, sh, elbow, 3)
			for i in range(base, pb.verts.size()):
				if pb.verts[i].y > hand.y + 0.2:
					pb.uv[i] = Vector2(LIMB_BALLOON, 0.0)
			pb.ellipsoid(top + Vector3(0, 0.15, 0), Vector3(0.13, 0.13, 0.16), Color(1, 1, 1, 0.5), PART_ACCENT, LIMB_BALLOON, 0.0, 0.0, Basis(Vector3.RIGHT, PI * 0.5), 6, 8)
	return pb


static func _hat(pb: PersonBuilder, hc: Vector3, hr: Vector3, pivot: float, hat: String, staff: bool, uni: int) -> void:
	var s := hr.y / 0.118
	var col := Color.WHITE
	var part := PART_ACCENT
	if staff:
		part = PART_FIXED
		col = {UNI_CLEANER: Color(0.16, 0.3, 0.6), UNI_MECHANIC: Color(0.22, 0.22, 0.24), UNI_RANGER: Color(0.62, 0.54, 0.36), UNI_DRIVER: Color(0.94, 0.94, 0.92)}.get(uni, Color.WHITE)
	match hat:
		"cap", "peaked", "flatcap":
			var thick := 0.03 if hat != "flatcap" else 0.024
			_shell(pb, hc, hr, pivot, HL_CAP, thick * s, part, col)
			var peak := col.darkened(0.15)
			var peak_part := part
			if hat == "peaked":
				peak = Color(0.08, 0.08, 0.1)
				peak_part = PART_FIXED
				# A dark band round the crown.
				pb.rings([
					[hc + Vector3(0, hr.y * 0.3, -0.004), hr.x * 1.02, hr.z * 1.04, hr.z * 0.98],
					[hc + Vector3(0, hr.y * 0.5, -0.006), hr.x * 0.99, hr.z * 1.04, hr.z * 0.95],
				], Color(0.12, 0.16, 0.3), PART_FIXED, 12, LIMB_HEAD, pivot, 0.0, false)
			var by := hc.y + hr.y * (0.36 if hat != "flatcap" else 0.42)
			var len := 0.07 if hat != "flatcap" else 0.04
			pb.rings([
				[Vector3(0, by + 0.002, hc.z + hr.z * 0.55), hr.x * 0.95, 0.007, 0.004],
				[Vector3(0, by - 0.004 * s, hc.z + hr.z * 0.9 + len * 0.5 * s), hr.x * 0.9, 0.006, 0.004],
				[Vector3(0, by - 0.012 * s, hc.z + hr.z * 0.9 + len * s), hr.x * 0.6, 0.005, 0.004],
			], peak, peak_part, 8, LIMB_HEAD, pivot)
		"sunhat", "bucket", "ranger":
			var brim: float = {"sunhat": 0.2, "bucket": 0.135, "ranger": 0.18}[hat] * s
			var yb := hc.y + hr.y * 0.4
			var droop := 0.035 * s if hat == "bucket" else 0.008 * s
			var cr := hr.x * 1.04
			var cz := hr.z * 1.04
			var cht := (0.09 if hat == "ranger" else 0.08) * s
			var c := Vector3(0, 0, hc.z - 0.006)
			pb.rings([
				[c + Vector3(0, yb - 0.01, 0), cr * 0.9, cz * 0.9, cz * 0.9],
				[c + Vector3(0, yb - 0.006 - droop, 0), brim, brim, brim],
				[c + Vector3(0, yb + 0.002 - droop, 0), brim + 0.004, brim + 0.004, brim + 0.004],
				[c + Vector3(0, yb + 0.008, 0), lerpf(brim, cr, 0.7), lerpf(brim, cz, 0.7), lerpf(brim, cz, 0.7)],
				[c + Vector3(0, yb + 0.014, 0), cr, cz, cz],
				[c + Vector3(0, yb + cht, 0), cr * 0.95, cz * 0.93, cz * 0.93],
				[c + Vector3(0, yb + cht + 0.02 * s, 0), cr * 0.62, cz * 0.6, cz * 0.6],
				[c + Vector3(0, yb + cht + (0.012 if hat == "ranger" else 0.026) * s, 0), 0.0, 0.0, 0.0],
			], col, part, 12, LIMB_HEAD, pivot)
			if hat != "bucket":
				var band := Color(0.3, 0.2, 0.12) if hat == "ranger" else Color(0.62, 0.24, 0.2)
				pb.rings([
					[c + Vector3(0, yb + 0.014, 0), cr + 0.003, cz + 0.003, cz + 0.003],
					[c + Vector3(0, yb + 0.04 * s, 0), cr * 0.99 + 0.003, cz * 0.985 + 0.003, cz * 0.985 + 0.003],
				], band, PART_FIXED, 12, LIMB_HEAD, pivot, 0.0, false)
