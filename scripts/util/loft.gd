class_name Loft
extends RefCounted
## Smooth tubes through a list of rings: the shared geometry behind the
## dinosaurs (SkinBuilder) and the people (Person). A ring is
##   [centre: Vector3, half_width, half_height_up, half_height_down = up, power = 2]
## The ring lies across the tube's direction; "width" is sideways (+X for a
## tube running along Z or Y) and "up" is the other way. Power 2 is an
## ellipse; higher powers are boxier. Normals come from the finished surface,
## so any profile shades smoothly.


## Returns {"pos", "nrm", "tan", "uv", "idx"}: vertices (with a duplicated
## seam column so textures wrap cleanly), smooth normals, a tangent running
## round the tube, UVs (u: 0..1 round, v: metres along) and triangles facing out.
## `caps` closes ends that are not already pinched to a point.
static func grid(rings: Array, segs: int, caps := true) -> Dictionary:
	var n := rings.size()
	var cols := segs + 1
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	pos.resize(n * cols)
	uv.resize(n * cols)
	var centres: Array[Vector3] = []
	var axes: Array[Vector3] = []
	var length := 0.0
	for i in n:
		var r: Array = rings[i]
		var c: Vector3 = r[0]
		var prev: Vector3 = (rings[maxi(i - 1, 0)] as Array)[0]
		var next: Vector3 = (rings[mini(i + 1, n - 1)] as Array)[0]
		var t := next - prev
		t = t.normalized() if t.length() > 0.00001 else Vector3.BACK
		if i > 0:
			length += c.distance_to(prev)
		centres.append(c)
		axes.append(t)
		var side := Vector3.RIGHT
		if absf(t.dot(side)) > 0.9:
			side = Vector3.FORWARD
		var up := t.cross(side).normalized()
		side = up.cross(t).normalized()
		var w: float = r[1]
		var h: float = r[2]
		var hd: float = r[3] if r.size() > 3 else h
		var e := 2.0 / (float(r[4]) if r.size() > 4 else 2.0)
		for j in cols:
			var a := TAU * j / segs - PI * 0.5
			var ca := cos(a)
			var sa := sin(a)
			var x := signf(ca) * pow(absf(ca), e) * w
			var y := signf(sa) * pow(absf(sa), e) * (h if sa >= 0.0 else hd)
			pos[i * cols + j] = c + side * x + up * y
			uv[i * cols + j] = Vector2(float(j) / segs, length)
	var nrm := PackedVector3Array()
	var tan := PackedVector3Array()
	nrm.resize(n * cols)
	tan.resize(n * cols)
	for i in n:
		for j in cols:
			var k := i * cols + j
			var jm := j - 1 if j > 0 else segs - 1
			var jp := j + 1 if j < segs else 1
			var around := pos[i * cols + jp] - pos[i * cols + jm]
			var along := pos[mini(i + 1, n - 1) * cols + j] - pos[maxi(i - 1, 0) * cols + j]
			var nv := along.cross(around)
			var end_sign := -1.0 if i == 0 else (1.0 if i == n - 1 else 0.0)
			var ref := pos[k] - centres[i] + axes[i] * 0.001 * end_sign
			if nv.length() < 0.0000001:
				nv = ref if ref.length() > 0.00001 else axes[i] * (end_sign if end_sign != 0.0 else 1.0)
			elif nv.dot(ref) < 0.0:
				nv = -nv
			nrm[k] = nv.normalized()
			tan[k] = around.normalized() if around.length() > 0.00001 else axes[i].cross(nrm[k]).normalized()
	var idx := PackedInt32Array()
	for i in n - 1:
		for j in segs:
			var a := i * cols + j
			_tri(idx, pos, nrm, a, a + 1, a + cols + 1)
			_tri(idx, pos, nrm, a, a + cols + 1, a + cols)
	if caps:
		for end in 2:
			var i := 0 if end == 0 else n - 1
			var r: Array = rings[i]
			if minf(float(r[1]), float(r[2])) < 0.004:
				continue
			var out := axes[i] * (-1.0 if end == 0 else 1.0)
			var bulge := minf(float(r[1]), float(r[2])) * 0.35
			var ci := pos.size()
			pos.append(centres[i] + out * bulge)
			nrm.append(out)
			tan.append(axes[i].cross(Vector3.UP).normalized() if absf(axes[i].y) < 0.9 else Vector3.RIGHT)
			uv.append(Vector2(0.5, length if end == 1 else 0.0))
			for j in segs:
				_tri(idx, pos, nrm, ci, i * cols + j, i * cols + j + 1)
	return {"pos": pos, "nrm": nrm, "tan": tan, "uv": uv, "idx": idx}


## Adds triangle a-b-c, wound so it faces the way its vertex normals point.
static func _tri(idx: PackedInt32Array, pos: PackedVector3Array, nrm: PackedVector3Array, a: int, b: int, c: int) -> void:
	var face := (pos[c] - pos[a]).cross(pos[b] - pos[a])
	if face.dot(nrm[a] + nrm[b] + nrm[c]) < 0.0:
		idx.append_array([a, c, b])
	else:
		idx.append_array([a, b, c])


## Rings for an ellipsoid of radii `r` around the origin, along Z.
static func ellipsoid_rings(r: Vector3, bands := 8) -> Array:
	var out: Array = []
	for k in bands + 1:
		var a := PI * (float(k) / bands - 0.5)
		var s := maxf(0.0, cos(a))
		out.append([Vector3(0, 0, sin(a) * r.z), r.x * s, r.y * s])
	return out


## Rings for a round tube through `points` with a radius at each (`flat` < 1
## squashes it sideways). A last radius of about 0 makes a point.
static func tube_rings(points: Array, radii: Array, flat := 1.0) -> Array:
	var out: Array = []
	for i in points.size():
		out.append([points[i], float(radii[i]) * flat, radii[i]])
	return out


## A smoother ring list: Catmull-Rom through the centres, eased sizes. Lets a
## profile be written as a few key rings.
static func refine(rings: Array, steps: int) -> Array:
	var out: Array = []
	var n := rings.size()
	for i in n - 1:
		var p0: Vector3 = (rings[maxi(i - 1, 0)] as Array)[0]
		var p1: Vector3 = (rings[i] as Array)[0]
		var p2: Vector3 = (rings[i + 1] as Array)[0]
		var p3: Vector3 = (rings[mini(i + 2, n - 1)] as Array)[0]
		var a: Array = _full(rings[i])
		var b: Array = _full(rings[i + 1])
		for s in steps:
			var t := float(s) / steps
			var t2 := t * t
			var t3 := t2 * t
			var p := 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			var e := smoothstep(0.0, 1.0, t)
			out.append([p, lerpf(a[1], b[1], e), lerpf(a[2], b[2], e), lerpf(a[3], b[3], e), lerpf(a[4], b[4], e)])
	out.append(_full(rings[n - 1]))
	return out


static func _full(r: Array) -> Array:
	return [r[0], float(r[1]), float(r[2]), float(r[3]) if r.size() > 3 else float(r[2]), float(r[4]) if r.size() > 4 else 2.0]
