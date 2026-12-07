class_name SkinBuilder
extends RefCounted
## Builds one skinned, vertex-coloured mesh for a dinosaur, with UVs and
## tangents for the scale texture and its bump map. Bodies are lofted
## tubes (a chain of elliptical rings) with smooth normals; small parts
## (horns, plates, claws) are flat-shaded triangles. Every vertex is tied to
## up to two bones so necks and tails bend smoothly.

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var bones := PackedInt32Array()
var weights := PackedFloat32Array()
var indices := PackedInt32Array()
var uvs := PackedVector2Array()
var tangents := PackedFloat32Array()
## Scale-texture repeats per metre of skin.
var uv_scale := 1.2


func _add(p: Vector3, n: Vector3, c: Color, b0: int, b1: int, w1: float, uv := Vector2.INF, tangent := Vector3.ZERO) -> int:
	verts.append(p)
	normals.append(n)
	colors.append(c)
	if uv == Vector2.INF:
		# Small flat parts: lay the texture on along their main plane.
		uv = Vector2(p.z + p.x, p.y) * uv_scale
	if tangent == Vector3.ZERO:
		tangent = n.cross(Vector3.UP)
		if tangent.length() < 0.01:
			tangent = Vector3.RIGHT
	tangent = (tangent - n * n.dot(tangent)).normalized()
	uvs.append(uv)
	tangents.append_array([tangent.x, tangent.y, tangent.z, 1.0])
	if b0 == b1 or w1 <= 0.001:
		bones.append_array([b0, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	elif w1 >= 0.999:
		bones.append_array([b1, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	else:
		bones.append_array([b0, b1, 0, 0])
		weights.append_array([1.0 - w1, w1, 0.0, 0.0])
	return verts.size() - 1


## A triangle of existing vertices, wound so it faces along their normals.
func _tri(a: int, b: int, c: int) -> void:
	var pa := verts[a]
	var nrm := (verts[c] - pa).cross(verts[b] - pa)
	if nrm.dot(normals[a] + normals[b] + normals[c]) < 0.0:
		indices.append_array([a, c, b])
	else:
		indices.append_array([a, b, c])


## Bone pair and blend for a position `t` along `chain` (an array of bone ids).
static func chain_bones(chain: Array, t: float) -> Array:
	var i := clampi(floori(t), 0, chain.size() - 1)
	var j := mini(i + 1, chain.size() - 1)
	return [chain[i], chain[j], clampf(t - i, 0.0, 1.0)]


## A smooth tube through `rings`: each ring is [centre: Vector3, half-width,
## half-height, chain position]. Ring planes face along the tube; "width" is
## along +X. `paint(p, up, along)` colours each vertex (up: -1 belly .. 1 back).
func loft(rings: Array, segs: int, chain: Array, paint: Callable, cap_ends := true) -> void:
	var n := rings.size()
	var first := verts.size()
	# The texture wraps a whole number of times round the tube's thickest part.
	var girth := 0.0
	for r: Array in rings:
		girth = maxf(girth, float(r[1]) + float(r[2]))
	var wraps := maxf(1.0, roundf(girth * PI * uv_scale))
	var length := 0.0
	var cols := segs + 1
	for i in n:
		var r: Array = rings[i]
		var c: Vector3 = r[0]
		var prev: Vector3 = (rings[maxi(i - 1, 0)] as Array)[0]
		var next: Vector3 = (rings[mini(i + 1, n - 1)] as Array)[0]
		var t := (next - prev).normalized()
		if i > 0:
			length += c.distance_to(prev)
		var side := Vector3.RIGHT
		if absf(t.dot(side)) > 0.9:
			side = Vector3.FORWARD
		var up := t.cross(side).normalized()
		side = up.cross(t).normalized()
		var w: float = r[1]
		var h: float = r[2]
		var bb := chain_bones(chain, float(r[3]))
		var along := float(i) / maxf(1.0, n - 1.0)
		# One extra column closes the tube so the texture meets itself cleanly.
		for j in cols:
			var a := TAU * j / segs - PI * 0.5
			var ca := cos(a)
			var sa := sin(a)
			var p := c + side * ca * w + up * sa * h
			var nrm := (side * ca / maxf(w, 0.01) + up * sa / maxf(h, 0.01)).normalized()
			_add(p, nrm, paint.call(p, sa, along), bb[0], bb[1], bb[2], Vector2(float(j) / segs * wraps, length * uv_scale), -side * sa + up * ca)
	for i in n - 1:
		for j in segs:
			var a := first + i * cols + j
			var b := first + i * cols + j + 1
			var c := first + (i + 1) * cols + j + 1
			var d := first + (i + 1) * cols + j
			_tri(a, b, c)
			_tri(a, c, d)
	if cap_ends:
		for end in 2:
			var ri := 0 if end == 0 else n - 1
			var r: Array = rings[ri]
			var other: Vector3 = (rings[1 if end == 0 else n - 2] as Array)[0]
			var out := ((r[0] as Vector3) - other).normalized()
			var bb := chain_bones(chain, float(r[3]))
			var centre := _add(r[0], out, paint.call(r[0], 0.0, float(end)), bb[0], bb[1], bb[2])
			for j in segs:
				var a := first + ri * cols + j
				var b := first + ri * cols + j + 1
				var ia := _add(verts[a], out, colors[a], bb[0], bb[1], bb[2])
				var ib := _add(verts[b], out, colors[b], bb[0], bb[1], bb[2])
				_tri(centre, ia, ib)


## Smooths a coarse ring list into a finer one (Catmull-Rom through the
## centres, linear radii), so profiles can be written with a few key rings.
static func refine(rings: Array, steps: int) -> Array:
	var out: Array = []
	var n := rings.size()
	for i in n - 1:
		var p0: Vector3 = (rings[maxi(i - 1, 0)] as Array)[0]
		var p1: Vector3 = (rings[i] as Array)[0]
		var p2: Vector3 = (rings[i + 1] as Array)[0]
		var p3: Vector3 = (rings[mini(i + 2, n - 1)] as Array)[0]
		for s in steps:
			var t := float(s) / steps
			var t2 := t * t
			var t3 := t2 * t
			var p := 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			var a: Array = rings[i]
			var b: Array = rings[i + 1]
			var e := smoothstep(0.0, 1.0, t)
			out.append([p, lerpf(a[1], b[1], e), lerpf(a[2], b[2], e), lerpf(a[3], b[3], t)])
	out.append(rings[n - 1])
	return out


## A small smooth ellipsoid (eyes, bumps).
func blob(c: Vector3, r: Vector3, col: Color, bone: int, segs := 6) -> void:
	var rings: Array = []
	for k in 5:
		var a := PI * (k / 4.0 - 0.5)
		var s := maxf(0.05, cos(a))
		rings.append([c + Vector3(0, 0, sin(a) * r.z), r.x * s, r.y * s, 0.0])
	loft(rings, segs, [bone], func(_p: Vector3, _u: float, _a: float) -> Color: return col, true)


## A flat-shaded triangle on one bone.
func flat(a: Vector3, b: Vector3, c: Vector3, col: Color, bone: int, outward := Vector3.ZERO) -> void:
	var nrm := (c - a).cross(b - a)
	if outward != Vector3.ZERO and nrm.dot(outward) < 0.0:
		var t := b
		b = c
		c = t
		nrm = -nrm
	nrm = nrm.normalized()
	var i := _add(a, nrm, col, bone, bone, 0.0)
	_add(b, nrm, col, bone, bone, 0.0)
	_add(c, nrm, col, bone, bone, 0.0)
	indices.append_array([i, i + 1, i + 2])


## A thin double-sided plate: the polygon `pts` (a fan from pts[0]) with some thickness along `normal`.
func plate(pts: Array, normal: Vector3, thick: float, col: Color, bone: int) -> void:
	var off := normal.normalized() * thick * 0.5
	for k in range(1, pts.size() - 1):
		flat(pts[0] + off, pts[k] + off, pts[k + 1] + off, col, bone, normal)
		flat(pts[0] - off, pts[k] - off, pts[k + 1] - off, col.darkened(0.1), bone, -normal)
	for k in pts.size():
		var a: Vector3 = pts[k]
		var b: Vector3 = pts[(k + 1) % pts.size()]
		var mid := (a + b) * 0.5
		var centre: Vector3 = pts[0]
		var out := mid - centre
		flat(a + off, b + off, b - off, col.darkened(0.15), bone, out)
		flat(a + off, b - off, a - off, col.darkened(0.15), bone, out)


## A cone from `base` to `tip` (horns, spikes, claws).
func cone(base: Vector3, tip: Vector3, r: float, col: Color, bone: int, segs := 5) -> void:
	var axis := (tip - base).normalized()
	var side := axis.cross(Vector3.UP)
	if side.length() < 0.01:
		side = axis.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(axis).normalized()
	for j in segs:
		var a0 := TAU * j / segs
		var a1 := TAU * (j + 1) / segs
		var p0 := base + (side * cos(a0) + up * sin(a0)) * r
		var p1 := base + (side * cos(a1) + up * sin(a1)) * r
		flat(p0, p1, tip, col, bone, (p0 + p1) * 0.5 - base)


func commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TANGENT] = tangents
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, Looks.skin())
	return mesh
