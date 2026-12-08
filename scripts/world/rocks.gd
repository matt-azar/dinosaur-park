class_name Rocks
extends RefCounted
## Rocks the player sets down as scenery (the Rocks tool, Terrain tab): five
## shapes in eight sizes, one to a cell (`ParkMap.rock`, 0 = none, else
## `code(shape, size)`). They are looks only: nothing is blocked by one, and
## a path, road, track or building laid over a rock clears it, as with trees.
## ParkVisuals merges a chunk's rocks into one mesh in the world material.

enum { BOULDER, SLAB, SPIRE, OUTCROP, CRAG }
const SHAPES := 5
const NAMES: Array[String] = ["Boulder", "Slab", "Standing stone", "Outcrop", "Crag"]
const SIZES := 8
## How far across the smallest rock is, in metres, and how much each size step adds.
const BASE_WIDTH := 0.6
const STEP := 1.4
const COST := 20


static func code(shape: int, size: int) -> int:
	return 1 + clampi(shape, 0, SHAPES - 1) + 8 * clampi(size, 0, SIZES - 1)


static func shape_of(v: int) -> int:
	return (v - 1) & 7


static func size_of(v: int) -> int:
	return (v - 1) >> 3


## About how wide a rock of this size is, in metres.
static func width(size: int) -> float:
	return BASE_WIDTH * pow(STEP, size)


static func cost(size: int) -> int:
	return COST * (size + 1)


## The shape the "mixed" setting gives a cell.
static func mixed_shape(c: Vector2i) -> int:
	return int(Terrain._hash01(c.x * 11 + 5, c.y * 17 + 3) * 4.999)


## Adds the rock for cell `c` standing at `p` (its base, on the ground).
## `tint` (the build preview) replaces the stone's own colour.
static func add(mb: MeshBuilder, v: int, c: Vector2i, p: Vector3, tint := Color(0, 0, 0, 0)) -> void:
	var shape := shape_of(v)
	var w := width(size_of(v))
	var seed := c.x * 131 + c.y * 977
	var yaw := Terrain._hash01(c.x * 5 + 1, c.y * 3 + 7) * TAU
	var shade := 0.6 + 0.14 * Terrain._hash01(c.x + 31, c.y + 57)
	var col := Color(shade * 1.03, shade, shade * 0.93)
	if tint.a > 0.0:
		col = tint
	var keep := mb.mat
	mb.mat = Tex.S_STONE
	var turn := Basis(Vector3.UP, yaw)
	match shape:
		BOULDER:
			_lump(mb, Transform3D(turn, p), Vector3(0.5, 0.42, 0.44) * w, 7, 4, 0.22, 0.28, seed, col, tint.a > 0.0)
		SLAB:
			var tilt := Basis(Vector3.RIGHT, 0.12 * (Terrain._hash01(seed, 3) - 0.5))
			_lump(mb, Transform3D(turn * tilt, p), Vector3(0.62, 0.17, 0.42) * w, 7, 3, 0.16, 0.2, seed, col, tint.a > 0.0, 0.55)
		SPIRE:
			var lean := Basis(Vector3.RIGHT, 0.1 + 0.16 * Terrain._hash01(seed, 5))
			_lump(mb, Transform3D(turn * lean, p), Vector3(0.24, 0.72, 0.2) * w, 6, 4, 0.2, 0.12, seed, col, tint.a > 0.0, 1.0, 0.55)
		OUTCROP:
			_lump(mb, Transform3D(turn, p), Vector3(0.36, 0.36, 0.33) * w, 6, 3, 0.24, 0.28, seed, col, tint.a > 0.0)
			_lump(mb, Transform3D(turn.rotated(Vector3.UP, 1.9), p + turn * Vector3(0.36, 0, 0.14) * w), Vector3(0.24, 0.2, 0.22) * w, 6, 3, 0.24, 0.3, seed + 7, col.darkened(0.06), tint.a > 0.0)
			_lump(mb, Transform3D(turn.rotated(Vector3.UP, 4.1), p + turn * Vector3(-0.3, 0, -0.26) * w), Vector3(0.2, 0.26, 0.18) * w, 6, 3, 0.24, 0.26, seed + 13, col.lightened(0.05), tint.a > 0.0)
		_:
			var lean := Basis(Vector3.FORWARD, 0.22 + 0.2 * Terrain._hash01(seed, 9))
			_lump(mb, Transform3D(turn * lean, p), Vector3(0.42, 0.56, 0.34) * w, 5, 3, 0.42, 0.22, seed, col, true, 0.8, 0.7)
	mb.mat = keep


## A lumpy ball standing on `xf`'s origin: `radius` with each corner pushed in
## or out by up to `rough`, the bottom `sunk` (a share of its height) below
## the ground. `flat` gives it hard facets; `top` squashes the upper half
## (slabs) and `taper` narrows it towards the top (standing stones).
static func _lump(mb: MeshBuilder, xf: Transform3D, radius: Vector3, segs: int, rings: int, rough: float, sunk: float, seed: int, col: Color, flat: bool, top := 1.0, taper := 1.0) -> void:
	var pts: Array[Vector3] = []
	var lift := radius.y * (1.0 - 2.0 * sunk)
	# Rings from the top pole down; each pole is one point.
	for r in rings + 1:
		var phi := PI * r / rings
		var count := 1 if r == 0 or r == rings else segs
		for i in count:
			var a := TAU * (i + 0.5 * (r % 2)) / segs
			var k := 1.0 + rough * (Terrain._hash01(seed + r * 37 + i * 101, seed * 3 + r * 11 + i) * 2.0 - 1.0)
			var d := Vector3(sin(phi) * cos(a), cos(phi), sin(phi) * sin(a)) * k
			var narrow := lerpf(1.0, taper, clampf(d.y * 0.5 + 0.5, 0.0, 1.0))
			if d.y > 0.0:
				d.y *= top
			pts.append(Vector3(d.x * radius.x * narrow, d.y * radius.y + lift, d.z * radius.z * narrow))
	var faces: Array[Vector3i] = []
	var last := pts.size() - 1
	for i in segs:
		var j := (i + 1) % segs
		faces.append(Vector3i(0, 1 + i, 1 + j))
		faces.append(Vector3i(last, last - segs + i, last - segs + j))
	for r in range(1, rings - 1):
		var a0 := 1 + (r - 1) * segs
		var b0 := a0 + segs
		for i in segs:
			var j := (i + 1) % segs
			# Alternate rings are turned half a step, so the strip is triangles.
			if r % 2 == 0:
				faces.append(Vector3i(a0 + i, b0 + i, a0 + j))
				faces.append(Vector3i(a0 + j, b0 + i, b0 + j))
			else:
				faces.append(Vector3i(a0 + i, b0 + i, b0 + j))
				faces.append(Vector3i(a0 + i, b0 + j, a0 + j))
	var centre := Vector3(0, lift, 0)
	var nrm: Array[Vector3] = []
	nrm.resize(pts.size())
	nrm.fill(Vector3.ZERO)
	for f in faces:
		var fn := (pts[f.y] - pts[f.x]).cross(pts[f.z] - pts[f.x])
		if fn.dot(pts[f.x] + pts[f.y] + pts[f.z] - centre * 3.0) < 0.0:
			fn = -fn
		nrm[f.x] += fn
		nrm[f.y] += fn
		nrm[f.z] += fn
	# Darker where it meets the ground, lighter on top.
	var cols: Array[Color] = []
	for q in pts:
		var k := 0.7 + 0.36 * clampf(q.y / maxf(0.01, radius.y * 1.4), 0.0, 1.0)
		cols.append(Color(col.r * k, col.g * k, col.b * k) if col.a >= 1.0 else col)
	for f in faces:
		var a := xf * pts[f.x]
		var b := xf * pts[f.y]
		var c := xf * pts[f.z]
		if flat:
			var mid := (pts[f.x] + pts[f.y] + pts[f.z]) / 3.0
			var shade := (cols[f.x] + cols[f.y] + cols[f.z]) / 3.0
			mb.tri(a, b, c, shade, xf.basis * (mid - centre))
		else:
			_smooth(mb, a, b, c, (xf.basis * nrm[f.x]).normalized(), (xf.basis * nrm[f.y]).normalized(), (xf.basis * nrm[f.z]).normalized(), cols[f.x], cols[f.y], cols[f.z])


## MeshBuilder.smooth_tri with a colour per corner.
static func _smooth(mb: MeshBuilder, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	if (c - a).cross(b - a).dot(na + nb + nc) < 0.0:
		mb.verts.append_array([a, c, b])
		mb.normals.append_array([na, nc, nb])
		mb.colors.append_array([ca, cc, cb])
	else:
		mb.verts.append_array([a, b, c])
		mb.normals.append_array([na, nb, nc])
		mb.colors.append_array([ca, cb, cc])
	var uv := Vector2(mb.mat, 0.0)
	mb.uvs.append_array([uv, uv, uv])
