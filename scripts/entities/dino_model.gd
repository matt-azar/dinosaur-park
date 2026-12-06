class_name DinoModel
extends Node3D
## A dinosaur drawn as one smooth, skinned mesh (one draw call) on a small
## skeleton: a body, a three-bone tail, a neck and head, and two bones (thigh
## and shin) per leg, so tails swing in a wave, necks dip to graze, and knees
## bend as the animal walks. Meshes and skeleton layouts are built once per
## species and colour variant and shared. Models face +Z with feet at y = 0.

const VARIANTS := 3

static var _cache := {}  # "species:variant" -> {"mesh", "skin", "bones", "legs", "hip", "graze"}

var _skel: Skeleton3D
var _body := 0
var _tail: Array[int] = []
var _neck := 0
var _head := 0
var _legs: Array = []          # [thigh bone, shin bone, phase offset]
var _body_rest := Vector3.ZERO
var _hip := 2.5
var _graze_pitch := 0.5
var _phase := 0.0
var _time := 0.0
var _head_pitch := 0.0
var _head_yaw := 0.0
var _crouch := 0.0
var _fall := 0.0
var _dead := false
var _size := 1.0


func build(species: String, data: Dictionary, variant: int) -> void:
	var key := "%s:%d" % [species, variant]
	if not _cache.has(key):
		_cache[key] = _make(data, variant)
	var spec: Dictionary = _cache[key]
	_hip = spec["hip"]
	_graze_pitch = spec["graze"]
	_time = randf() * 10.0
	_phase = randf() * TAU
	_skel = Skeleton3D.new()
	add_child(_skel)
	var layout: Array = spec["bones"]
	for b: Array in layout:
		var idx := _skel.add_bone(b[0])
		var parent: int = b[1]
		var gpos: Vector3 = b[2]
		if parent >= 0:
			_skel.set_bone_parent(idx, parent)
			gpos -= (layout[parent] as Array)[2]
		_skel.set_bone_rest(idx, Transform3D(Basis(), gpos))
	_skel.reset_bone_poses()
	_body = _skel.find_bone("body")
	_neck = _skel.find_bone("neck")
	_head = _skel.find_bone("head")
	_tail = [_skel.find_bone("tail1"), _skel.find_bone("tail2"), _skel.find_bone("tail3")]
	_body_rest = _skel.get_bone_rest(_body).origin
	_legs = spec["legs"]
	if not spec.has("skin"):
		spec["skin"] = _skel.create_skin_from_rest_transforms()
	var mi := MeshInstance3D.new()
	mi.mesh = spec["mesh"]
	mi.skin = spec["skin"]
	mi.extra_cull_margin = 4.0
	_skel.add_child(mi)
	mi.skeleton = NodePath("..")


func set_size(s: float) -> void:
	_size = s
	scale = Vector3.ONE * s


## speed_factor: speed relative to walking. look_yaw: where the head should
## turn, relative to the body, in radians. sleeping: lie down.
func animate(dt: float, speed_factor: float, grazing: bool, look_yaw: float, sleeping: bool) -> void:
	if _dead:
		if _fall < 1.0:
			_fall = minf(1.0, _fall + dt * 1.2)
			var k := _fall * _fall
			rotation.z = PI * 0.5 * k
			position.y = 0.8 * _size * k
		return
	_time += dt
	var moving := speed_factor > 0.05
	var amp := clampf(speed_factor, 0.0, 2.2) * 0.32
	if moving:
		_phase += dt * (3.0 + speed_factor * 2.2)
	_crouch = lerpf(_crouch, 1.0 if sleeping else 0.0, minf(1.0, dt * 2.0))
	var settle := minf(1.0, dt * 6.0)
	for leg: Array in _legs:
		var p := _phase + float(leg[2])
		var thigh := 0.0
		var shin := 0.0
		if moving:
			thigh = sin(p) * amp
			# The knee bends while the foot swings forward, lifting it clear.
			shin = maxf(0.0, -cos(p)) * amp * 1.5
		thigh = lerpf(thigh, -0.7, _crouch)
		shin = lerpf(shin, 1.5, _crouch)
		var k := 1.0 if moving else settle
		_skel.set_bone_pose_rotation(leg[0], _skel.get_bone_pose_rotation(leg[0]).slerp(Quaternion(Vector3.RIGHT, thigh), k))
		_skel.set_bone_pose_rotation(leg[1], _skel.get_bone_pose_rotation(leg[1]).slerp(Quaternion(Vector3.RIGHT, shin), k))
	var bob := absf(sin(_phase)) * 0.06 * clampf(speed_factor, 0.0, 2.0)
	var breathe := sin(_time * 1.6) * 0.015
	_skel.set_bone_pose_position(_body, _body_rest + Vector3(0, -_hip * 0.45 * _crouch + bob + breathe, 0))
	_skel.set_bone_pose_rotation(_body, Quaternion(Vector3.BACK, sin(_phase) * 0.035 * clampf(speed_factor, 0.0, 1.5)))
	var want_pitch := 0.0
	if sleeping:
		want_pitch = _graze_pitch * 0.8
	elif grazing:
		want_pitch = _graze_pitch + sin(_time * 5.0) * 0.06
	else:
		want_pitch = sin(_phase * 2.0) * 0.04 * clampf(speed_factor, 0.0, 1.5) + sin(_time * 0.7) * 0.03
	_head_pitch = lerpf(_head_pitch, want_pitch, minf(1.0, dt * 3.0))
	_head_yaw = lerpf(_head_yaw, 0.0 if sleeping else clampf(look_yaw, -0.9, 0.9), minf(1.0, dt * 2.5))
	_skel.set_bone_pose_rotation(_neck, Quaternion.from_euler(Vector3(_head_pitch * 0.65, _head_yaw * 0.55, 0)))
	_skel.set_bone_pose_rotation(_head, Quaternion.from_euler(Vector3(_head_pitch * 0.35, _head_yaw * 0.45, 0)))
	# The tail swings in a travelling wave, and droops while asleep.
	var sway := (0.1 + 0.08 * clampf(speed_factor, 0.0, 2.0)) * (1.0 - _crouch)
	for k in 3:
		var yaw := sin(_time * 1.4 + _phase * 0.5 - k * 0.8) * sway * (0.6 + 0.3 * k)
		_skel.set_bone_pose_rotation(_tail[k], Quaternion.from_euler(Vector3(0.12 * _crouch, yaw, 0)))


func set_dead(instant := false) -> void:
	_dead = true
	if instant:
		_fall = 1.0
		rotation.z = PI * 0.5
		position.y = 0.8 * _size


# --- Building the meshes -----------------------------------------------------

const B_BODY := 1
const B_TAIL1 := 2
const B_TAIL2 := 3
const B_TAIL3 := 4
const B_NECK := 5
const B_HEAD := 6
const SPINE := [B_TAIL3, B_TAIL2, B_TAIL1, B_BODY, B_NECK, B_HEAD]


## Spine rings are written as [z, y, half-width, half-height, chain position]
## where the chain is tail3, tail2, tail1, body, neck, head (0..5).
static func _rings(list: Array) -> Array:
	var out: Array = []
	for r: Array in list:
		out.append([Vector3(0, r[1], r[0]), r[2], r[3], r[4]])
	return out


static func _hash(p: Vector3) -> float:
	return Terrain._hash01(int(floor(p.x * 1.7)) * 31 + int(floor(p.y * 1.7)) * 7, int(floor(p.z * 1.7)))


## Colours a body: a paler belly, a darker back, and the species' markings.
static func _painter(base: Color, belly: Color, back: Color, pattern: String, freq: float) -> Callable:
	return func(p: Vector3, up: float, _along: float) -> Color:
		var c := base
		if up < -0.15:
			c = c.lerp(belly, clampf((-up - 0.15) / 0.5, 0.0, 1.0))
		var k := clampf((up + 0.1) / 0.9, 0.0, 1.0)
		match pattern:
			"stripes":
				var band := sin(p.z * freq + p.y * 0.6)
				c = c.lerp(back, k * (0.65 if band > 0.3 else 0.12))
			"dorsal":
				c = c.lerp(back, k * k * 0.85)
			"spots":
				c = c.lerp(back, k * 0.3)
				if up > -0.2 and _hash(p) > 0.74:
					c = c.lerp(back, 0.55)
			_:
				c = c.lerp(back, k * 0.35)
		return c


static func _make(data: Dictionary, variant: int) -> Dictionary:
	var c1: Color = data["color"]
	var c2: Color = data["color2"]
	match variant:
		1:
			c1 = c1.darkened(0.14)
			c2 = c2.darkened(0.08)
		2:
			c1 = c1.lightened(0.1)
	match String(data["model"]):
		"theropod":
			return _theropod(c1, c2, false)
		"raptor":
			return _theropod(c1, c2, true)
		"ceratopsian":
			return _ceratopsian(c1, c2)
		"stegosaur":
			return _stegosaur(c1, c2)
		"sauropod":
			return _sauropod(c1, c2)
	return _hadrosaur(c1, c2)


## Bone layout shared by every species: [name, parent index, model-space position].
## Legs are appended by _add_leg.
static func _skeleton(body: Vector3, tail1: Vector3, tail2: Vector3, tail3: Vector3, neck: Vector3, head: Vector3) -> Array:
	return [
		["root", -1, Vector3.ZERO],
		["body", 0, body],
		["tail1", 1, tail1],
		["tail2", 2, tail2],
		["tail3", 3, tail3],
		["neck", 1, neck],
		["head", 5, head],
	]


## Adds a pair of legs (mirrored in X): bones, and a smooth lofted limb from
## inside the body down through the knee and ankle to a flattened foot.
## `r` = [thigh, knee, ankle, foot width] radii.
static func _add_leg(sb: SkinBuilder, bones: Array, legs: Array, hip: Vector3, knee: Vector3, ankle: Vector3, toe: Vector3, r: Array, paint: Callable, phases: Array, claw := Color(0, 0, 0, 0)) -> void:
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var m := Vector3(sx, 1, 1)
		var h := hip * m
		var kn := knee * m
		var an := ankle * m
		var to := toe * m
		var thigh := bones.size()
		bones.append(["thigh%d" % thigh, B_BODY, h])
		var shin := bones.size()
		bones.append(["shin%d" % shin, thigh, kn])
		legs.append([thigh, shin, phases[side]])
		var fwd := to - an
		fwd.y = 0.0
		fwd = fwd.normalized()
		var r0: float = r[0]
		var r1: float = r[1]
		var r2: float = r[2]
		var r3: float = r[3]
		var rings := [
			[h + Vector3(0, r0 * 0.9, 0), r0 * 0.8, r0 * 0.8, 0.4],
			[h, r0, r0 * 1.1, 1.0],
			[h.lerp(kn, 0.55), r0 * 0.82, r0 * 0.9, 1.0],
			[kn, r1, r1, 1.5],
			[kn.lerp(an, 0.5), r1 * 0.8, r1 * 0.8, 2.0],
			[an, r2, r2, 2.0],
			[an.lerp(to, 0.6) + Vector3(0, 0.02, 0), r3, r2 * 0.55, 2.0],
			[to, r3 * 0.9, 0.07, 2.0],
			[to + fwd * 0.12 + Vector3(0, -0.02, 0), r3 * 0.5, 0.04, 2.0],
		]
		sb.loft(rings, 8, [B_BODY, thigh, shin], paint)
		if claw.a > 0.0:
			for k in 3:
				var off := Vector3((k - 1) * r3 * 0.6, 0.03, 0)
				sb.cone(to + off, to + off + fwd * 0.3 + Vector3(0, -0.04, 0), 0.05, claw, shin, 4)


static func _eyes(sb: SkinBuilder, pos: Vector3, r: float) -> void:
	for sx: float in [-1.0, 1.0]:
		sb.blob(Vector3(pos.x * sx, pos.y, pos.z), Vector3(r * 0.6, r, r), Color(0.05, 0.05, 0.05), B_HEAD, 6)


static func _finish(sb: SkinBuilder, bones: Array, legs: Array, hip: float, graze: float) -> Dictionary:
	return {"mesh": sb.commit(), "bones": bones, "legs": legs, "hip": hip, "graze": graze}


static func _solid(col: Color) -> Callable:
	return func(_p: Vector3, _u: float, _a: float) -> Color: return col


# --- Species -----------------------------------------------------------------

static func _hadrosaur(c1: Color, c2: Color) -> Dictionary:
	var sb := SkinBuilder.new()
	var paint := _painter(c1, c2, c1.darkened(0.35), "dorsal", 0.0)
	var bones := _skeleton(Vector3(0, 2.6, 0), Vector3(0, 2.75, -1.5), Vector3(0, 2.5, -3.2), Vector3(0, 2.25, -4.8), Vector3(0, 3.0, 1.6), Vector3(0, 3.65, 2.95))
	var spine := _rings([
		[-6.4, 2.05, 0.04, 0.04, 0.0], [-5.6, 2.15, 0.14, 0.17, 0.2], [-4.6, 2.3, 0.24, 0.3, 0.7],
		[-3.6, 2.45, 0.36, 0.44, 1.3], [-2.6, 2.6, 0.5, 0.6, 1.8], [-1.6, 2.75, 0.66, 0.8, 2.4],
		[-0.7, 2.85, 0.78, 0.92, 3.0], [0.3, 2.8, 0.82, 0.92, 3.0], [1.2, 2.8, 0.72, 0.82, 3.1],
		[1.8, 2.95, 0.5, 0.6, 3.6], [2.3, 3.3, 0.33, 0.4, 4.2], [2.75, 3.62, 0.32, 0.4, 4.8],
		[3.15, 3.78, 0.34, 0.4, 5.0], [3.6, 3.68, 0.3, 0.32, 5.0], [4.05, 3.52, 0.3, 0.2, 5.0],
		[4.4, 3.45, 0.31, 0.12, 5.0], [4.52, 3.44, 0.14, 0.05, 5.0],
	])
	sb.loft(SkinBuilder.refine(spine, 3), 12, SPINE, paint)
	# A pale duck-bill.
	sb.loft(_rings([[3.8, 3.42, 0.3, 0.1, 5.0], [4.3, 3.4, 0.33, 0.08, 5.0], [4.55, 3.4, 0.2, 0.04, 5.0]]), 8, SPINE, _solid(c2.lightened(0.2)))
	_eyes(sb, Vector3(0.3, 3.86, 3.3), 0.08)
	var legs: Array = []
	_add_leg(sb, bones, legs, Vector3(0.62, 2.6, -0.3), Vector3(0.7, 1.55, 0.3), Vector3(0.68, 0.5, -0.35), Vector3(0.68, 0.07, 0.3), [0.5, 0.3, 0.18, 0.2], paint, [0.0, PI])
	_add_leg(sb, bones, legs, Vector3(0.5, 2.45, 1.3), Vector3(0.56, 1.35, 1.15), Vector3(0.55, 0.38, 1.35), Vector3(0.55, 0.06, 1.5), [0.26, 0.17, 0.12, 0.13], paint, [PI, 0.0])
	return _finish(sb, bones, legs, 2.4, 0.6)


static func _theropod(c1: Color, c2: Color, raptor: bool) -> Dictionary:
	var sb := SkinBuilder.new()
	var w := 0.8 if raptor else 1.0
	var belly := c2 if not raptor else c1.lerp(c2, 0.5).lightened(0.25)
	var back := c1.darkened(0.4) if not raptor else c2
	var paint := _painter(c1, belly, back, "stripes", 1.6 if not raptor else 2.2)
	var bones := _skeleton(Vector3(0, 2.8, 0), Vector3(0, 2.9, -1.2), Vector3(0, 2.75, -3.0), Vector3(0, 2.55, -4.8), Vector3(0, 3.0, 1.4), Vector3(0, 3.65, 2.1))
	var spine := _rings([
		[-6.6, 2.35, 0.04, 0.04, 0.0], [-5.6, 2.5, 0.14 * w, 0.16 * w, 0.3], [-4.4, 2.65, 0.26 * w, 0.3 * w, 0.9],
		[-3.2, 2.8, 0.4 * w, 0.46 * w, 1.4], [-2.0, 2.92, 0.55 * w, 0.64 * w, 2.0], [-0.9, 3.0, 0.66 * w, 0.8 * w, 2.6],
		[0.2, 2.95, 0.7 * w, 0.88 * w, 3.0], [1.1, 2.95, 0.6 * w, 0.8 * w, 3.2], [1.6, 3.15, 0.42 * w, 0.55 * w, 3.7],
		[1.95, 3.5, 0.36 * w, 0.45 * w, 4.3], [2.25, 3.82, 0.42 * w, 0.5 * w, 5.0], [2.8, 3.88, 0.43 * w, 0.5 * w, 5.0],
		[3.4, 3.76, 0.34 * w, 0.4 * w, 5.0], [3.9, 3.64, 0.24 * w, 0.3 * w, 5.0], [4.15, 3.58, 0.1, 0.12, 5.0],
	])
	sb.loft(SkinBuilder.refine(spine, 3), 12, SPINE, paint)
	# Lower jaw and a row of teeth.
	sb.loft(_rings([[2.3, 3.42, 0.34 * w, 0.18, 5.0], [3.1, 3.38, 0.29 * w, 0.15, 5.0], [3.95, 3.44, 0.15 * w, 0.08, 5.0]]), 8, SPINE, _solid(c2.lerp(c1, 0.3)))
	var tooth := Color(0.95, 0.93, 0.85)
	for sx: float in [-1.0, 1.0]:
		for k in 6:
			var z := 2.6 + k * 0.24
			var x := sx * (0.3 - k * 0.025) * w
			sb.flat(Vector3(x, 3.56, z), Vector3(x, 3.56, z + 0.16), Vector3(x, 3.43, z + 0.08), tooth, B_HEAD, Vector3(sx, 0, 0))
	_eyes(sb, Vector3(0.38 * w, 4.0, 2.7), 0.09)
	if raptor:
		# Feathered crest and a tail fan.
		sb.plate([Vector3(0, 4.15, 2.2), Vector3(0, 4.55, 1.7), Vector3(0, 4.25, 1.4), Vector3(0, 3.95, 1.75)], Vector3.RIGHT, 0.06, c2, B_HEAD)
		sb.plate([Vector3(0, 2.45, -6.3), Vector3(0.5, 2.4, -6.9), Vector3(0, 2.38, -7.3), Vector3(-0.5, 2.4, -6.9)], Vector3.UP, 0.05, c2, B_TAIL3)
	else:
		for sx: float in [-1.0, 1.0]:
			sb.cone(Vector3(sx * 0.24, 4.2, 2.85), Vector3(sx * 0.26, 4.55, 2.75), 0.12, Color(0.75, 0.3, 0.2), B_HEAD, 4)
	# Arms (feathered on raptors).
	for sx: float in [-1.0, 1.0]:
		var sh := Vector3(sx * 0.45 * w, 2.75, 1.45)
		var el := Vector3(sx * 0.55 * w, 2.3, 1.75 if not raptor else 1.9)
		var hand := Vector3(sx * 0.5 * w, 2.0 if not raptor else 1.7, 2.15 if not raptor else 2.45)
		sb.loft([[sh, 0.15, 0.15, 0.0], [el, 0.11, 0.11, 0.0], [hand, 0.07, 0.07, 0.0], [hand + Vector3(0, -0.1, 0.12), 0.03, 0.03, 0.0]], 6, [B_BODY], paint)
		sb.cone(hand, hand + Vector3(0, -0.25, 0.2), 0.04, Color(0.15, 0.13, 0.12), B_BODY, 4)
		if raptor:
			sb.plate([el, sh + Vector3(sx * 0.05, -0.1, 0), el + Vector3(sx * 0.08, -0.45, -0.2), hand + Vector3(sx * 0.05, -0.4, -0.1)], Vector3(sx, 0, 0), 0.04, c2, B_BODY)
	var legs: Array = []
	_add_leg(sb, bones, legs, Vector3(0.58 * w, 2.85, 0.0), Vector3(0.68 * w, 1.75, 0.55), Vector3(0.66 * w, 0.6, -0.3), Vector3(0.66 * w, 0.07, 0.35), [0.6 * w, 0.32 * w, 0.16 * w, 0.2 * w], paint, [0.0, PI], Color(0.15, 0.13, 0.12))
	return _finish(sb, bones, legs, 2.6, 0.75)


static func _ceratopsian(c1: Color, c2: Color) -> Dictionary:
	var sb := SkinBuilder.new()
	var paint := _painter(c1, c1.lightened(0.28), c1.darkened(0.3), "spots", 0.0)
	var ivory := Color(0.93, 0.9, 0.8)
	var bones := _skeleton(Vector3(0, 2.1, 0), Vector3(0, 2.2, -1.7), Vector3(0, 2.0, -2.7), Vector3(0, 1.8, -3.6), Vector3(0, 2.15, 1.7), Vector3(0, 2.2, 2.2))
	var spine := _rings([
		[-4.4, 1.6, 0.04, 0.04, 0.0], [-3.8, 1.75, 0.16, 0.18, 0.4], [-3.0, 1.95, 0.3, 0.34, 1.0],
		[-2.2, 2.15, 0.5, 0.6, 1.7], [-1.4, 2.3, 0.85, 0.95, 2.4], [-0.4, 2.35, 1.05, 1.05, 3.0],
		[0.6, 2.3, 1.05, 1.0, 3.0], [1.4, 2.2, 0.85, 0.85, 3.2], [1.9, 2.15, 0.55, 0.6, 3.8],
		[2.3, 2.15, 0.5, 0.55, 4.6], [2.9, 2.0, 0.46, 0.5, 5.0], [3.4, 1.8, 0.34, 0.38, 5.0],
		[3.8, 1.6, 0.2, 0.24, 5.0], [4.0, 1.5, 0.06, 0.08, 5.0],
	])
	sb.loft(SkinBuilder.refine(spine, 3), 12, SPINE, paint)
	# Beak.
	sb.loft(_rings([[3.55, 1.68, 0.22, 0.26, 5.0], [3.9, 1.5, 0.14, 0.18, 5.0], [4.1, 1.38, 0.04, 0.05, 5.0]]), 8, SPINE, _solid(ivory.darkened(0.35)))
	# The frill: a fan behind the head, tilted back, with a scalloped rim.
	var fc := Vector3(0, 2.75, 2.15)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-28.0))
	var fan: Array = [fc + tilt * Vector3(0, -0.4, 0)]
	for k in 11:
		var a := PI * k / 10.0
		var rr := 1.35 if k % 2 == 0 else 1.15
		fan.append(fc + tilt * Vector3(cos(a) * rr, sin(a) * rr - 0.2, 0))
	sb.plate(fan, tilt * Vector3.BACK, 0.14, c1.darkened(0.1), B_HEAD)
	var inner: Array = [fc + tilt * Vector3(0, -0.1, 0.09)]
	for k in 7:
		var a := PI * (0.1 + 0.8 * k / 6.0)
		inner.append(fc + tilt * Vector3(cos(a) * 0.8, sin(a) * 0.8 - 0.1, 0.09))
	sb.plate(inner, tilt * Vector3.BACK, 0.02, c2, B_HEAD)
	for sx: float in [-1.0, 1.0]:
		sb.cone(Vector3(sx * 0.3, 2.45, 2.75), Vector3(sx * 0.42, 3.15, 3.85), 0.14, ivory, B_HEAD, 6)
	sb.cone(Vector3(0, 1.95, 3.55), Vector3(0, 2.35, 3.8), 0.11, ivory, B_HEAD, 5)
	_eyes(sb, Vector3(0.44, 2.3, 2.95), 0.08)
	var legs: Array = []
	_add_leg(sb, bones, legs, Vector3(0.78, 2.0, -1.0), Vector3(0.86, 1.15, -0.7), Vector3(0.85, 0.42, -1.05), Vector3(0.85, 0.07, -0.85), [0.55, 0.36, 0.24, 0.27], paint, [0.0, PI])
	_add_leg(sb, bones, legs, Vector3(0.75, 1.9, 1.1), Vector3(0.95, 1.05, 1.15), Vector3(0.9, 0.38, 1.25), Vector3(0.9, 0.07, 1.42), [0.42, 0.28, 0.2, 0.23], paint, [PI, 0.0])
	return _finish(sb, bones, legs, 1.9, 0.3)


static func _stegosaur(c1: Color, c2: Color) -> Dictionary:
	var sb := SkinBuilder.new()
	var paint := _painter(c1, c1.lightened(0.3), c1.darkened(0.3), "dorsal", 0.0)
	var bones := _skeleton(Vector3(0, 2.4, 0), Vector3(0, 2.7, -1.6), Vector3(0, 2.4, -2.8), Vector3(0, 2.0, -4.0), Vector3(0, 2.0, 1.4), Vector3(0, 1.6, 2.3))
	var key := [
		[-5.2, 1.6, 0.04, 0.04, 0.0], [-4.4, 1.85, 0.15, 0.17, 0.3], [-3.4, 2.2, 0.28, 0.32, 0.9],
		[-2.4, 2.55, 0.45, 0.55, 1.6], [-1.4, 2.75, 0.75, 0.95, 2.4], [-0.4, 2.65, 0.9, 1.05, 3.0],
		[0.6, 2.35, 0.82, 0.9, 3.0], [1.3, 2.0, 0.55, 0.62, 3.4], [1.8, 1.75, 0.32, 0.36, 4.1],
		[2.3, 1.55, 0.26, 0.3, 4.8], [2.8, 1.4, 0.24, 0.26, 5.0], [3.25, 1.3, 0.18, 0.2, 5.0], [3.5, 1.25, 0.06, 0.07, 5.0],
	]
	sb.loft(SkinBuilder.refine(_rings(key), 3), 12, SPINE, paint)
	_eyes(sb, Vector3(0.2, 1.45, 2.95), 0.06)
	# Two staggered rows of plates along the back, biggest over the hips.
	for k in 11:
		var z := -3.9 + k * 0.48
		var top := 0.0
		var t := 0.0
		for i in key.size() - 1:
			var a: Array = key[i]
			var b: Array = key[i + 1]
			if z >= float(a[0]) and z <= float(b[0]):
				var f := (z - float(a[0])) / (float(b[0]) - float(a[0]))
				top = lerpf(float(a[1]) + float(a[3]), float(b[1]) + float(b[3]), f)
				t = lerpf(float(a[4]), float(b[4]), f)
		var s := 0.35 + 0.65 * sin(PI * clampf((z + 4.2) / 5.6, 0.0, 1.0))
		var x := 0.14 if k % 2 == 0 else -0.14
		var y := top - 0.15
		var bb := SkinBuilder.chain_bones(SPINE, t)
		var bone: int = bb[0] if float(bb[2]) < 0.5 else bb[1]
		sb.plate([Vector3(x, y, z), Vector3(x, y + 0.45 * s, z + 0.42 * s), Vector3(x * 1.3, y + 1.05 * s, z), Vector3(x, y + 0.45 * s, z - 0.42 * s)], Vector3(signf(x), 0, 0), 0.07, c2.lerp(Color(0.85, 0.45, 0.3), 0.25 * s), bone)
	# Tail spikes.
	for k in 2:
		var z := -4.35 - k * 0.4
		for sx: float in [-1.0, 1.0]:
			var base := Vector3(sx * 0.06, 1.85 - k * 0.12, z)
			sb.cone(base, base + Vector3(sx * 0.75, 0.45, -0.15), 0.07, Color(0.93, 0.9, 0.8), B_TAIL3, 5)
	var legs: Array = []
	_add_leg(sb, bones, legs, Vector3(0.7, 2.5, -1.0), Vector3(0.76, 1.4, -0.7), Vector3(0.76, 0.45, -1.0), Vector3(0.76, 0.07, -0.8), [0.55, 0.36, 0.22, 0.25], paint, [0.0, PI])
	_add_leg(sb, bones, legs, Vector3(0.6, 1.85, 1.1), Vector3(0.7, 1.0, 1.15), Vector3(0.68, 0.36, 1.25), Vector3(0.68, 0.07, 1.4), [0.36, 0.24, 0.17, 0.19], paint, [PI, 0.0])
	return _finish(sb, bones, legs, 2.3, 0.25)


static func _sauropod(c1: Color, c2: Color) -> Dictionary:
	var sb := SkinBuilder.new()
	var paint := _painter(c1, c2, c1.darkened(0.25), "spots", 0.0)
	var bones := _skeleton(Vector3(0, 5.0, 0), Vector3(0, 5.3, -2.8), Vector3(0, 4.6, -5.4), Vector3(0, 3.7, -7.8), Vector3(0, 6.2, 2.4), Vector3(0, 10.6, 5.3))
	var spine := _rings([
		[-10.8, 2.7, 0.06, 0.06, 0.0], [-9.4, 3.1, 0.22, 0.24, 0.3], [-7.8, 3.7, 0.42, 0.46, 0.9],
		[-6.2, 4.35, 0.65, 0.72, 1.4], [-4.6, 5.0, 0.95, 1.05, 1.9], [-2.9, 5.45, 1.3, 1.45, 2.4],
		[-1.2, 5.65, 1.55, 1.65, 2.9], [0.6, 5.75, 1.6, 1.7, 3.0], [2.0, 5.95, 1.35, 1.45, 3.1],
		[2.9, 6.55, 0.9, 0.95, 3.5], [3.5, 7.45, 0.62, 0.66, 3.9], [4.1, 8.55, 0.5, 0.52, 4.2],
		[4.7, 9.65, 0.42, 0.44, 4.5], [5.2, 10.5, 0.38, 0.4, 4.8], [5.6, 11.05, 0.4, 0.44, 5.0],
		[6.1, 11.15, 0.4, 0.38, 5.0], [6.6, 10.95, 0.32, 0.28, 5.0], [6.95, 10.82, 0.24, 0.18, 5.0], [7.1, 10.78, 0.08, 0.06, 5.0],
	])
	sb.loft(SkinBuilder.refine(spine, 3), 14, SPINE, paint)
	sb.blob(Vector3(0, 11.45, 5.85), Vector3(0.28, 0.25, 0.35), c1.darkened(0.1), B_HEAD, 6)  # nasal crest
	_eyes(sb, Vector3(0.36, 11.2, 6.2), 0.09)
	var legs: Array = []
	_add_leg(sb, bones, legs, Vector3(1.15, 5.3, -2.2), Vector3(1.2, 3.0, -1.8), Vector3(1.2, 0.9, -2.2), Vector3(1.2, 0.08, -2.0), [0.9, 0.6, 0.48, 0.52], paint, [0.0, PI])
	_add_leg(sb, bones, legs, Vector3(1.15, 5.5, 2.0), Vector3(1.2, 3.2, 2.1), Vector3(1.2, 0.9, 2.0), Vector3(1.2, 0.08, 2.2), [0.8, 0.55, 0.45, 0.5], paint, [PI, 0.0])
	return _finish(sb, bones, legs, 4.6, 0.12)
