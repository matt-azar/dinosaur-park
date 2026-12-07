class_name MeshBuilder
extends RefCounted
## Accumulates vertex-coloured triangles and turns them into an ArrayMesh.
## Nearly everything built here is drawn with the single shared material from
## shared_material(), which keeps material and state changes to a minimum on
## integrated GPUs. Set `mat` (a Tex.S_* surface) before adding parts to pick
## the detail texture laid over their colour: wood, brick, shingles, metal...

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
## The surface texture for whatever is added next (a Tex.S_* layer).
var mat := 0
## Bake soft shade into the colours near y = 0 (where a model meets the
## ground) when committing. Only for models built standing on their own base.
var ground_shade := false

static func shared_material() -> Material:
	return Looks.world()


## Adds one triangle. If `outward` is given, the winding is fixed so the face
## points that way (Godot treats clockwise triangles as front-facing).
func tri(a: Vector3, b: Vector3, c: Vector3, col: Color, outward := Vector3.ZERO) -> void:
	var nrm := (c - a).cross(b - a)
	if outward != Vector3.ZERO and nrm.dot(outward) < 0.0:
		var t := b
		b = c
		c = t
		nrm = -nrm
	nrm = nrm.normalized()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	normals.append(nrm)
	normals.append(nrm)
	normals.append(nrm)
	colors.append(col)
	colors.append(col)
	colors.append(col)
	var uv := Vector2(mat, 0)
	uvs.append(uv)
	uvs.append(uv)
	uvs.append(uv)


## Adds a triangle with a normal per corner (for rounded shapes).
func smooth_tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
	if (c - a).cross(b - a).dot(na + nb + nc) < 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	verts.append_array([a, b, c])
	normals.append_array([na, nb, nc])
	colors.append_array([col, col, col])
	var uv := Vector2(mat, 0)
	uvs.append_array([uv, uv, uv])


## Adds a planar quad given as a polygon (a, b, c, d in order around the edge).
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, outward := Vector3.ZERO) -> void:
	tri(a, b, c, col, outward)
	tri(a, c, d, col, outward)


## Adds a box of `size` centred on the origin of `xf`.
func add_box(xf: Transform3D, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	for axis in 3:
		for s: float in [-1.0, 1.0]:
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			var pts: Array[Vector3] = []
			for uv: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var p := Vector3()
				p[axis] = s * h[axis]
				p[u] = uv.x * h[u]
				p[v] = uv.y * h[v]
				pts.append(xf * p)
			var out_local := Vector3()
			out_local[axis] = s
			quad(pts[0], pts[1], pts[2], pts[3], col, xf.basis * out_local)


## Adds a (possibly tapered) cylinder along local +Y, from y=0 to y=height,
## with a smoothly shaded side. A top radius of 0 makes a cone.
func add_cylinder(xf: Transform3D, r_bottom: float, r_top: float, height: float, segments: int, col: Color, caps := true) -> void:
	var top_c := xf * Vector3(0, height, 0)
	var bot_c := xf * Vector3.ZERO
	# The side's normals lean up or down with the taper.
	var lean := (r_bottom - r_top) / maxf(height, 0.001)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var n0 := (xf.basis * (d0 + Vector3(0, lean, 0))).normalized()
		var n1 := (xf.basis * (d1 + Vector3(0, lean, 0))).normalized()
		var b0 := xf * (d0 * r_bottom)
		var b1 := xf * (d1 * r_bottom)
		if r_top <= 0.001:
			smooth_tri(b0, b1, top_c, n0, n1, (n0 + n1).normalized(), col)
		else:
			var t0 := xf * (d0 * r_top + Vector3(0, height, 0))
			var t1 := xf * (d1 * r_top + Vector3(0, height, 0))
			smooth_tri(b0, b1, t1, n0, n1, n1, col)
			smooth_tri(b0, t1, t0, n0, n1, n0, col)
			if caps:
				tri(top_c, t0, t1, col, xf.basis * Vector3.UP)
		if caps:
			tri(bot_c, b0, b1, col, xf.basis * Vector3.DOWN)


## Adds a ball (heads, bushes, domes): `rings` bands from pole to pole.
func add_sphere(xf: Transform3D, radius: Vector3, segments: int, rings: int, col: Color) -> void:
	for r in rings:
		var p0 := PI * r / rings
		var p1 := PI * (r + 1) / rings
		for i in segments:
			var a0 := TAU * i / segments
			var a1 := TAU * (i + 1) / segments
			var d: Array[Vector3] = [
				Vector3(sin(p0) * cos(a0), cos(p0), sin(p0) * sin(a0)), Vector3(sin(p0) * cos(a1), cos(p0), sin(p0) * sin(a1)),
				Vector3(sin(p1) * cos(a1), cos(p1), sin(p1) * sin(a1)), Vector3(sin(p1) * cos(a0), cos(p1), sin(p1) * sin(a0))]
			var p: Array[Vector3] = []
			var nr: Array[Vector3] = []
			for k in 4:
				p.append(xf * (d[k] * radius))
				nr.append((xf.basis * (d[k] / radius)).normalized())
			if r > 0:
				smooth_tri(p[0], p[1], p[2], nr[0], nr[1], nr[2], col)
			if r < rings - 1:
				smooth_tri(p[0], p[2], p[3], nr[0], nr[2], nr[3], col)


## Adds a gable roof: base `size.x` by `size.z` at local y=0, ridge along Z.
func add_roof(xf: Transform3D, size: Vector3, col: Color) -> void:
	var w := size.x * 0.5
	var d := size.z * 0.5
	var hgt := size.y
	var p0 := xf * Vector3(-w, 0, -d)
	var p1 := xf * Vector3(w, 0, -d)
	var p2 := xf * Vector3(w, 0, d)
	var p3 := xf * Vector3(-w, 0, d)
	var r0 := xf * Vector3(0, hgt, -d)
	var r1 := xf * Vector3(0, hgt, d)
	quad(p0, r0, r1, p3, col, xf.basis * Vector3(-hgt, w, 0))
	quad(p1, p2, r1, r0, col, xf.basis * Vector3(hgt, w, 0))
	tri(p0, p1, r0, col.darkened(0.1), xf.basis * Vector3.FORWARD)
	tri(p3, r1, p2, col.darkened(0.1), xf.basis * Vector3.BACK)
	# Trim, so the roof has some thickness: a ridge cap, boards along the eaves
	# and pale bargeboards up the gable ends.
	var k := clampf(size.x / 4.0, 0.5, 1.0)
	var keep := mat
	var up := xf.basis * Vector3(0, 0.05 * k, 0)
	add_beam(r0 + up, r1 + up, 0.22 * k, 0.12 * k, col.darkened(0.3))
	var drop := xf.basis * Vector3(0, -0.07 * k, 0)
	mat = Tex.S_PLAIN
	var trim := Color(0.9, 0.87, 0.8)
	add_beam(p0 + drop, p3 + drop, 0.07 * k, 0.2 * k, trim.darkened(0.25))
	add_beam(p1 + drop, p2 + drop, 0.07 * k, 0.2 * k, trim.darkened(0.25))
	for end: float in [-1.0, 1.0]:
		var out := xf.basis * Vector3(0, 0, end * 0.05 * k)
		var ridge := (r0 if end < 0.0 else r1) + out
		add_beam((p0 if end < 0.0 else p3) + out, ridge, 0.09 * k, 0.2 * k, trim)
		add_beam((p1 if end < 0.0 else p2) + out, ridge, 0.09 * k, 0.2 * k, trim)
	mat = keep


## Adds a beam (box) running from `a` to `b`, `w` wide and `h` tall.
func add_beam(a: Vector3, b: Vector3, w: float, h: float, col: Color) -> void:
	var dir := b - a
	if dir.length() < 0.001:
		return
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized() * w
	add_box(Transform3D(Basis(dir, Vector3.UP * h, side), (a + b) * 0.5), Vector3.ONE, col)


## Writes the accumulated geometry into `mesh` (or a new mesh) and returns it.
func commit(mesh: ArrayMesh = null) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	else:
		mesh.clear_surfaces()
	if verts.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	if ground_shade:
		# A cheap stand-in for ambient occlusion: darker towards the ground,
		# and on faces that look down (eaves, undersides).
		var shaded := colors.duplicate()
		for i in shaded.size():
			var k := 0.72 + 0.28 * clampf(verts[i].y / 2.2, 0.0, 1.0)
			k *= 1.0 + 0.22 * minf(normals[i].y, 0.0)
			var c := shaded[i]
			shaded[i] = Color(c.r * k, c.g * k, c.b * k, c.a)
		arrays[Mesh.ARRAY_COLOR] = shaded
	else:
		arrays[Mesh.ARRAY_COLOR] = colors
	uvs.resize(verts.size())
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, shared_material())
	return mesh


## Adds a flat ring in the XZ plane, facing up.
func add_ring(center: Vector3, r_in: float, r_out: float, segments: int, col: Color) -> void:
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		quad(center + d0 * r_in, center + d0 * r_out, center + d1 * r_out, center + d1 * r_in, col, Vector3.UP)
