class_name Person
extends RefCounted
## Textured park characters share one GPU-animated crowd mesh per saved type.
## UV carries the albedo atlas. UV2.x packs limb + 0.25 * influence, UV2.y
## is the knee/elbow height. COLOR.rgb masks shirt, trousers and skin tint.
## COLOR.a stores half the hip/shoulder/neck height. Static occupants keep their UVs and palette when their pose is baked.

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
const HAIR_GRAY := 6
const TYPES: Array[Dictionary] = [
	{"mesh": "polo", "age": "Adult", "build": "m", "hair": "short", "hat": "", "outfit": "trousers", "sleeves": "any", "extra": ""},
	{"mesh": "hiker", "age": "Adult", "build": "m", "hair": "short", "hat": "cap", "outfit": "shorts", "sleeves": "any", "extra": "backpack"},
	{"mesh": "photographer", "age": "Adult", "build": "m", "hair": "bald", "hat": "", "outfit": "trousers", "sleeves": "any", "extra": "camera"},
	{"mesh": "birder", "age": "Adult", "build": "m", "hair": "short", "hat": "bucket", "outfit": "shorts", "sleeves": "any", "extra": "camera"},
	{"mesh": "backpacker", "age": "Adult", "build": "f", "hair": "ponytail", "hat": "cap", "outfit": "shorts", "sleeves": "any", "extra": "backpack"},
	{"mesh": "sundress", "age": "Adult", "build": "f", "hair": "long", "hat": "sunhat", "outfit": "dress", "sleeves": "short", "extra": ""},
	{"mesh": "day_visitor", "age": "Adult", "build": "f", "hair": "bob", "hat": "", "outfit": "trousers", "sleeves": "any", "extra": "bag"},
	{"mesh": "shoulder_bag", "age": "Adult", "build": "f", "hair": "bun", "hat": "", "outfit": "skirt", "sleeves": "any", "extra": "bag"},
	{"mesh": "boy", "age": "Child", "build": "m", "hair": "short", "hat": "cap", "outfit": "shorts", "sleeves": "short", "extra": "balloon"},
	{"mesh": "girl", "age": "Child", "build": "f", "hair": "pigtails", "hat": "", "outfit": "dress", "sleeves": "short", "extra": "backpack"},
	{"mesh": "flat_cap", "age": "Senior", "build": "m", "hair": "bald", "hat": "flatcap", "outfit": "trousers", "sleeves": "long", "extra": ""},
	{"mesh": "cardigan", "age": "Senior", "build": "f", "hair": "bob", "hat": "", "outfit": "skirt", "sleeves": "any", "extra": "bag"},
	# Staff (VisitorRenderer draws none of these: no guest wears them).
	{"mesh": "cleaner", "age": "Staff", "build": "m", "hair": "short", "hat": "cap", "outfit": "trousers", "sleeves": "short", "extra": "", "uniform": UNI_CLEANER},
	{"mesh": "ranger", "age": "Staff", "build": "m", "hair": "short", "hat": "ranger", "outfit": "trousers", "sleeves": "rolled", "extra": "", "uniform": UNI_RANGER},
	{"mesh": "mechanic", "age": "Staff", "build": "m", "hair": "short", "hat": "cap", "outfit": "trousers", "sleeves": "long", "extra": "", "uniform": UNI_MECHANIC},
	{"mesh": "driver", "age": "Staff", "build": "f", "hair": "ponytail", "hat": "peaked", "outfit": "trousers", "sleeves": "short", "extra": "", "uniform": UNI_DRIVER},
	# Security guards: the ranger's mesh in its own colors ("tex": light blue
	# shirt, navy trousers and hat; tools/people/guard.py).
	{"mesh": "ranger", "tex": "guard", "age": "Staff", "build": "m", "hair": "short", "hat": "ranger", "outfit": "trousers", "sleeves": "rolled", "extra": "", "uniform": UNI_RANGER},
	# The owner in a nature reserve (Matt, 2026-12-11: wilderness survival
	# clothes): the ranger's mesh with an olive field shirt and brown canvas
	# trousers and bush hat (tools/people/survival.py). Nobody else wears it.
	{"mesh": "ranger", "tex": "survival", "age": "Owner", "build": "m", "hair": "short", "hat": "ranger", "outfit": "trousers", "sleeves": "rolled", "extra": "", "uniform": UNI_NONE},
]
## Cleaners on foot (the uniform comes with the type: the look only gives skin and hair).
const TYPE_POLO := 0
const TYPE_STAFF := 12
const TYPE_CLEANER := 12
const TYPE_RANGER := 13
const TYPE_MECHANIC := 14
const TYPE_DRIVER := 15
const TYPE_GUARD := 16
const TYPE_SURVIVAL := 17

## How the arms are held while standing (person.gdshader `arm_pose`): the
## first three are kept up for as long as someone stands, the rest are
## gestures that come up for a few seconds and go down again.
enum { POSE_NONE, POSE_HIPS, POSE_FOLDED, POSE_POINT, POSE_CAMERA, POSE_SHADE, POSE_BEHIND, POSE_CHEER, POSE_SIT }
## A seated figure (POSE_SIT) is drawn this far (meters, at full size) below the seat it is on.
const SIT_DROP := 0.42
## Seed bit: a child who skips (the low three bits are the way of walking).
const SEED_SKIP := 8

const MAX_TRIS := 1600
const MAX_VERTS := 1100

static var _meshes: Array[ArrayMesh] = []
static var _posed_materials := {}
static var _palette: ImageTexture


static func meshes() -> Array[ArrayMesh]:
	if _meshes.is_empty():
		for type in TYPES:
			var mesh := load("res://assets/people/%s.res" % type.mesh) as ArrayMesh
			var mat := mesh.surface_get_material(0) as ShaderMaterial
			if type.has("tex"):
				# The same body in other colors: its own mesh and material.
				mesh = mesh.duplicate() as ArrayMesh
				mat = mat.duplicate() as ShaderMaterial
				mat.set_shader_parameter("albedo_tex", load("res://assets/people/%s.jpg" % type.tex))
				mesh.surface_set_material(0, mat)
			# Where this body's limbs hang, for the shader's joints (one mesh
			# stands 11 cm forward of the others).
			var arrays := mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var rig: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
			var leg_z := 0.0
			var legs := 0
			var arm_x := 0.0
			var arms := 0
			for i in verts.size():
				var limb := floori(rig[i].x)
				if rig[i].x - limb < 0.22:
					continue
				if limb == 1 and verts[i].y > 0.25:
					leg_z += verts[i].z
					legs += 1
				elif limb == 3 or limb == 4:
					arm_x += absf(verts[i].x)
					arms += 1
			mat.set_shader_parameter("mid_z", leg_z / maxi(legs, 1))
			mat.set_shader_parameter("arm_x", arm_x / maxi(arms, 1) if arms > 0 else 0.21)
			mat.set_shader_parameter("noise_tex", Tex.clouds())
			mat.set_shader_parameter("palette", palette())
			mat.set_shader_parameter("skin_mask", load("res://assets/people/%s_skin.png" % type.mesh))
			_meshes.append(mesh)
	return _meshes


## The types worn by an age group ("Child", "Adult", "Senior", "Staff").
static func types_for(age: String, sex := "") -> Array[int]:
	var out: Array[int] = []
	for i in TYPES.size():
		if TYPES[i]["age"] == age and (sex == "" or TYPES[i]["build"] == sex):
			out.append(i)
	return out


## Phase, stride and the four saved palette indices for the crowd shader,
## with the person's own way of walking (`gait`, 0-15), the pose of the arms
## while standing (`pose`, POSE_*) and, for someone standing still, how far
## the head is turned to what they watch (`head`, radians, `head_k` of it on).
## The two whole numbers stay under 2,048: this renderer keeps custom data
## as half floats.
static func custom(phase: float, stride: float, look: Vector4i, gait := 0, pose := 0, head := 0.0, head_k := 0.0) -> Color:
	var za := look.x | (look.y << 4) | (gait << 7)
	var wa := look.z | (look.w << 3) | (pose << 6)
	if stride <= 0.0 and head_k > 0.0:
		return Color(head, -1.0 - head_k, za, wa)
	return Color(fposmod(phase, TAU), stride, za, wa)


## One palette row each for shirts, trousers, skin and hair.
static func palette() -> ImageTexture:
	if _palette == null:
		var img := Image.create(16, 4, false, Image.FORMAT_RGB8)
		var rows: Array = [SHIRTS, PANTS, SKINS, HAIRS]
		for y in rows.size():
			var row: Array[Color] = rows[y]
			for x in 16:
				img.set_pixel(x, y, row[mini(x, row.size() - 1)])
		_palette = ImageTexture.create_from_image(img)
	return _palette


## A single animated person (staff on foot, the player): a one-instance
## MultiMesh. Update it with set_pose(). Staff on foot are drawn together
## instead, by PersonBatch (see PersonBody).
static func single(type: int, look: Vector4i) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	# Colors on too: without them this renderer reads the custom data as colors.
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = meshes()[type]
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D())
	mm.set_instance_color(0, Color.WHITE)
	mm.set_instance_custom_data(0, custom(0.0, 0.0, look))
	var mmi := PersonBody.new()
	mmi.multimesh = mm
	mmi.type = type
	mmi.look = look
	mmi.custom = custom(0.0, 0.0, look)
	mmi.set_meta("look", look)
	return mmi


static func set_pose(mmi: MultiMeshInstance3D, phase: float, stride: float, gait := 0, pose := 0) -> void:
	var c := custom(phase, stride, mmi.get_meta("look"), gait, pose)
	if mmi is PersonBody:
		(mmi as PersonBody).pose(c)
	else:
		mmi.multimesh.set_instance_custom_data(0, c)


## Pose the same weighted vertices on the CPU for a static seated passenger.
static func bake(mb: MeshBuilder, xf: Transform3D, type: int, look: Vector4i, seated: bool, arms_forward := 0.0) -> void:
	var arrays := meshes()[type].surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var rig: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var masks: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var packed := custom(0.0, 0.0, look)
	var palette_uv := Vector2(packed.b, packed.a)
	for i in verts.size():
		var mask := masks[i]
		var limb := floori(rig[i].x)
		var weight := clampf((rig[i].x - limb) * 4.0, 0.0, 1.0)
		var pivot := mask.a * 2.0
		var hip := 0.0
		var knee := 0.0
		if limb == 1 or limb == 2:
			# Both thighs move together when seated. Fabric between the legs
			# follows them fully, including the center of a skirt.
			weight = 1.0 - smoothstep(pivot - 0.075, pivot + 0.085, verts[i].y)
			hip = -1.45 if seated else 0.0
			knee = 1.5 if seated else 0.0
		elif limb == 3 or limb == 4:
			hip = -arms_forward
			knee = -arms_forward * 0.6
		var v := verts[i]
		var n := normals[i]
		var bend := knee * weight * (1.0 - smoothstep(rig[i].y - 0.035, rig[i].y + 0.035, v.y))
		v = _rot_x(v, rig[i].y, bend)
		n = _rot_x(n, 0.0, bend)
		verts[i] = _rot_x(v, pivot, hip * weight)
		normals[i] = _rot_x(n, 0.0, hip * weight)
		masks[i] = Color(mask, float(rig[i].y < 0))
		rig[i] = palette_uv
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = masks
	arrays[Mesh.ARRAY_TEX_UV2] = rig
	if not _posed_materials.has(type):
		var mat := meshes()[type].surface_get_material(0).duplicate() as ShaderMaterial
		mat.shader = preload("res://shaders/posed_person.gdshader")
		_posed_materials[type] = mat
	mb.add_textured(_posed_materials[type], arrays, xf, arrays[Mesh.ARRAY_INDEX])


static func _rot_x(v: Vector3, pivot_y: float, angle: float) -> Vector3:
	var y := v.y - pivot_y
	var c := cos(angle)
	var s := sin(angle)
	return Vector3(v.x, y * c - v.z * s + pivot_y, y * s + v.z * c)


static func counts() -> Array:
	var out := []
	for mesh in meshes():
		out.append([mesh.surface_get_array_len(0), mesh.surface_get_array_index_len(0) / 3])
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
		var mesh := meshes()[i]
		var arrays := mesh.surface_get_arrays(0)
		var joints := {}
		for entry: Vector2 in arrays[Mesh.ARRAY_TEX_UV2]:
			if fmod(entry.x, 1.0) > 0.1:
				joints[floori(entry.x)] = true
		var mat := mesh.surface_get_material(0) as ShaderMaterial
		if not joints.has_all([1, 2, 3, 4, 5]) or mat.get_shader_parameter("albedo_tex") == null or mat.get_shader_parameter("skin_mask") == null:
			out.append("PEOPLE missing joint weights or albedo for %s" % TYPES[i].mesh)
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
					var za := int(cd.b)
					var wa := int(cd.a)
					if (za & 15) != x or (za >> 4) != y or (wa & 7) != z or (wa >> 3) != w:
						bad += 1
	if bad > 0:
		ok = false
	var baked := 0
	for i in TYPES.size():
		var mb := MeshBuilder.new()
		bake(mb, Transform3D(), i, Vector4i(i % GUEST_SHIRTS, i % PANTS.size(), i % SKINS.size(), i % HAIRS.size()), i % 2 == 0)
		var posed := mb.commit()
		if posed.get_surface_count() == 1 and posed.surface_get_array_len(0) == meshes()[i].surface_get_array_len(0) \
				and posed.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] == meshes()[i].surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]:
			baked += 1
	if baked != TYPES.size():
		ok = false
	# Staff on foot are drawn together (PersonBatch): a body under a walker
	# joins, follows the walker, leaves while hidden and when freed, and a
	# body anywhere else draws itself.
	var batch := PersonBatch.current
	var batched := batch != null
	if batched:
		var before := batch.count()
		var walker := StaffWalker.new()
		walker.set_process(false)
		batch.add_child(walker)
		var body := single(TYPE_RANGER, Vector4i(1, 1, 1, 1)) as PersonBody
		walker.add_child(body)
		batched = body.slot >= 0 and body.layers == 0 and batch.count() == before + 1
		var moves := batch.moves
		walker.position = Vector3(5, 0, 7)
		body.force_update_transform()
		batched = batched and batch.moves == moves + 1
		set_pose(body, 1.0, 0.4)
		batched = batched and is_equal_approx(body.custom.g, 0.4)
		walker.visible = false
		batched = batched and body.slot < 0 and body.layers == 1 and batch.count() == before
		walker.visible = true
		batched = batched and body.slot >= 0 and batch.count() == before + 1
		# Out of the camera's view it leaves and draws itself, and must go on
		# following the walker: the engine moves a body's own picture only on
		# its transform notification (one left off kept a staff member drawn
		# frozen where he had been, 2026-12-15).
		batch.leave(body)
		if body.slot >= 0 or body.layers != 1 or not body.is_transform_notification_enabled():
			out.append("PEOPLE a staff body drawing itself again no longer follows its walker")
			ok = false
		batch.join(body)
		batched = batched and body.slot >= 0 and body.layers == 0 and batch.count() == before + 1
		var lone := single(TYPE_RANGER, Vector4i(1, 1, 1, 1)) as PersonBody
		batch.add_child(lone)
		batched = batched and lone.slot < 0 and lone.layers == 1
		lone.free()
		walker.free()
		batched = batched and batch.count() == before
	if not batched:
		out.append("PEOPLE staff on foot are not drawn together as they should be")
		ok = false
	out.append("PEOPLETEST %s: %d types, guests average %d tris (budget %d tris, %d verts), %d bad looks, %d of %d baked" % [
			"PASS" if ok else "FAIL", TYPES.size(), total / maxi(guests, 1), MAX_TRIS, MAX_VERTS, bad, baked, TYPES.size()])
	return out
