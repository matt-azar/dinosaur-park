class_name MeshBuilder
extends RefCounted
## Accumulates flat-shaded, vertex-coloured triangles and turns them into an
## ArrayMesh. Nearly everything in the game is drawn with the single shared
## vertex-colour material from shared_material(), which keeps material and
## state changes to a minimum on integrated GPUs.

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()

static var _material: StandardMaterial3D


static func shared_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 1.0
		_material.metallic_specular = 0.15
	return _material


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


## Adds a (possibly tapered) cylinder along local +Y, from y=0 to y=height.
## A top radius of 0 makes a cone.
func add_cylinder(xf: Transform3D, r_bottom: float, r_top: float, height: float, segments: int, col: Color, caps := true) -> void:
	var top_c := xf * Vector3(0, height, 0)
	var bot_c := xf * Vector3.ZERO
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var b0 := xf * Vector3(cos(a0) * r_bottom, 0, sin(a0) * r_bottom)
		var b1 := xf * Vector3(cos(a1) * r_bottom, 0, sin(a1) * r_bottom)
		var mid := (a0 + a1) * 0.5
		var out := xf.basis * Vector3(cos(mid), 0, sin(mid))
		if r_top <= 0.001:
			tri(b0, b1, top_c, col, out)
		else:
			var t0 := xf * Vector3(cos(a0) * r_top, height, sin(a0) * r_top)
			var t1 := xf * Vector3(cos(a1) * r_top, height, sin(a1) * r_top)
			quad(b0, b1, t1, t0, col, out)
			if caps:
				tri(top_c, t0, t1, col, xf.basis * Vector3.UP)
		if caps:
			tri(bot_c, b0, b1, col, xf.basis * Vector3.DOWN)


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
	arrays[Mesh.ARRAY_COLOR] = colors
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
