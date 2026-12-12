class_name MeshBuilder
extends RefCounted
## Accumulates vertex-colored triangles and turns them into an ArrayMesh.
## Nearly everything built here is drawn with the single shared material from
## shared_material(), which keeps material and state changes to a minimum on
## integrated GPUs. Set `mat` (a Tex.S_* surface) before adding parts to pick
## the detail texture laid over their color: wood, brick, shingles, metal...

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
## The surface texture for whatever is added next (a Tex.S_* layer).
var mat := 0
## Bake soft shade into the colors near y = 0 (where a model meets the
## ground) when committing. Only for models built standing on their own base.
var ground_shade := false
## Turn the surface texture a quarter on whatever is added next (the shader
## lays it along the face's main axis; roof rows and awning stripes sometimes
## need the other way round).
var swap := false

## Faces add_box can leave out (sides hidden against a wall or the ground).
const NO_LEFT := 1
const NO_RIGHT := 2
const NO_BOTTOM := 4
const NO_TOP := 8
const NO_BACK := 16
const NO_FRONT := 32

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
	var uv := Vector2(mat, 1.0 if swap else 0.0)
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
	var uv := Vector2(mat, 1.0 if swap else 0.0)
	uvs.append_array([uv, uv, uv])


## Adds a planar quad given as a polygon (a, b, c, d in order around the edge).
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, outward := Vector3.ZERO) -> void:
	tri(a, b, c, col, outward)
	tri(a, c, d, col, outward)


## Adds a box of `size` centered on the origin of `xf`. `skip` leaves out faces
## nobody sees (NO_BOTTOM | NO_BACK...; back is -Z, front +Z, left -X).
func add_box(xf: Transform3D, size: Vector3, col: Color, skip := 0) -> void:
	var h := size * 0.5
	for axis in 3:
		for s: float in [-1.0, 1.0]:
			if skip & (1 << (axis * 2 + (1 if s > 0.0 else 0))):
				continue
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


## Whether a face pointing along `n` needs its texture turned (`swap`) so that
## rows (roof courses) step down its slope and stripes (awnings) run down it.
## The shader lays textures on shallow faces with v along X.
static func slope_swap(n: Vector3) -> bool:
	return absf(n.y) > 0.55 * n.length() and absf(n.z) > absf(n.x)


## A triangle on a slope (roof, awning): its texture is turned to suit.
func slope_tri(a: Vector3, b: Vector3, c: Vector3, col: Color, outward: Vector3) -> void:
	var keep := swap
	var nrm := (c - a).cross(b - a)
	swap = slope_swap(nrm if nrm.dot(outward) >= 0.0 else -nrm)
	tri(a, b, c, col, outward)
	swap = keep


func slope_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, outward: Vector3) -> void:
	slope_tri(a, b, c, col, outward)
	slope_tri(a, c, d, col, outward)


## Adds the top half of a ball (domes): `rings` bands from the equator up.
func add_dome(xf: Transform3D, radius: Vector3, segments: int, rings: int, col: Color) -> void:
	for r in rings:
		var p0 := PI * 0.5 * r / rings
		var p1 := PI * 0.5 * (r + 1) / rings
		for i in segments:
			var a0 := TAU * i / segments
			var a1 := TAU * (i + 1) / segments
			var d: Array[Vector3] = [
				Vector3(cos(p0) * cos(a0), sin(p0), cos(p0) * sin(a0)), Vector3(cos(p0) * cos(a1), sin(p0), cos(p0) * sin(a1)),
				Vector3(cos(p1) * cos(a1), sin(p1), cos(p1) * sin(a1)), Vector3(cos(p1) * cos(a0), sin(p1), cos(p1) * sin(a0))]
			var p: Array[Vector3] = []
			var nr: Array[Vector3] = []
			for k in 4:
				p.append(xf * (d[k] * radius))
				nr.append((xf.basis * (d[k] / radius)).normalized())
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
	slope_quad(p0, r0, r1, p3, col, xf.basis * Vector3(-hgt, w, 0))
	slope_quad(p1, p2, r1, r0, col, xf.basis * Vector3(hgt, w, 0))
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


class TexturedSurface:
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var distant_indices := PackedInt32Array()
	var lod_error := 0.0

	func append(arrays: Array, distant: PackedInt32Array, error: float, xf: Transform3D, tint: Color) -> void:
		var offset := positions.size()
		if far:
			_append_far(arrays, distant, xf, tint)
			return
		var normal_basis := xf.basis.inverse().transposed()
		for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			positions.append(xf * point)
		if arrays[Mesh.ARRAY_COLOR] != null:
			for col: Color in arrays[Mesh.ARRAY_COLOR]:
				colors.append(col * tint)
		else:
			for i in arrays[Mesh.ARRAY_VERTEX].size():
				colors.append(tint)
		if arrays[Mesh.ARRAY_TEX_UV2] != null:
			uv2.append_array(arrays[Mesh.ARRAY_TEX_UV2])
		for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
			normals.append((normal_basis * normal).normalized())
		uv.append_array(arrays[Mesh.ARRAY_TEX_UV])
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			indices.append(offset + index)
		for index in distant:
			distant_indices.append(offset + index)
		lod_error = maxf(lod_error, error * xf.basis.get_scale().length() / sqrt(3.0))

	## Only the vertices the distant indices use, and no finer level.
	var far := false

	func _append_far(arrays: Array, distant: PackedInt32Array, xf: Transform3D, tint: Color) -> void:
		var src_p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var src_n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var src_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var src_c = arrays[Mesh.ARRAY_COLOR]
		var src_uv2 = arrays[Mesh.ARRAY_TEX_UV2]
		var normal_basis := xf.basis.inverse().transposed()
		var remap := PackedInt32Array()
		remap.resize(src_p.size())
		remap.fill(-1)
		for index: int in distant:
			var at := remap[index]
			if at < 0:
				at = positions.size()
				remap[index] = at
				positions.append(xf * src_p[index])
				normals.append((normal_basis * src_n[index]).normalized())
				uv.append(src_uv[index])
				colors.append((src_c[index] * tint) if src_c != null else tint)
				if src_uv2 != null:
					uv2.append(src_uv2[index])
			indices.append(at)

	func commit_to(mesh: ArrayMesh, material: Material) -> void:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = positions
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uv
		if not uv2.is_empty():
			arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var lods := {}
		if lod_error > 0.0 and distant_indices.size() < indices.size():
			lods[lod_error] = distant_indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)


var _textured := {}
## Imported models go in at their distant level only (`batch_lod`), with
## only the vertices it uses: the cheap copy of a mesh drawn far off.
var far := false
static var _source_arrays := {}

## With `log_art`, every model added is also noted in `art_log` as [key,
## transform, tint]: the fences draw those near the camera piece by piece.
var log_art := false
var art_log: Array = []

func add_art(key: String, xf: Transform3D, tint := Color.WHITE) -> void:
	if log_art:
		art_log.append([key, xf, tint])
	var model := ParkArt.mesh(key)
	var material := model.surface_get_material(0)
	if not _source_arrays.has(key):
		_source_arrays[key] = model.surface_get_arrays(0)
	var arrays: Array = _source_arrays[key]
	var distant: PackedInt32Array = model.get_meta("batch_lod", arrays[Mesh.ARRAY_INDEX])
	add_textured(material, arrays, xf, distant, float(model.get_meta("lod_error", 0.0)), tint)


func add_textured(material: Material, arrays: Array, xf: Transform3D, distant: PackedInt32Array, error := 0.0, tint := Color.WHITE) -> void:
	if not _textured.has(material):
		_textured[material] = TexturedSurface.new()
		_textured[material].far = far
	_textured[material].append(arrays, distant, error, xf, tint)


## Writes the accumulated surfaces into a new or reusable mesh: all of them,
## or only the plain (vertex-colored) parts or only the imported models.
const PLAIN := 1
const ART := 2

func commit(mesh: ArrayMesh = null, what := PLAIN | ART) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	else:
		mesh.clear_surfaces()
	if what & PLAIN and not verts.is_empty():
		_append_plain_surface(mesh)
	if what & ART:
		for material: Material in _textured:
			_textured[material].commit_to(mesh, material)
	return mesh


func _append_plain_surface(mesh: ArrayMesh) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	if ground_shade:
		# A cheap stand-in for ambient occlusion: darker toward the ground,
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


## Adds a flat ring in the XZ plane, facing up.
func add_ring(center: Vector3, r_in: float, r_out: float, segments: int, col: Color) -> void:
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		quad(center + d0 * r_in, center + d0 * r_out, center + d1 * r_out, center + d1 * r_in, col, Vector3.UP)


# --- Architectural parts ---------------------------------------------------------

## A triangle with its own texture coordinates (sign pictures: see add_sign).
func tri_uv(a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, col: Color, outward: Vector3) -> void:
	var nrm := (c - a).cross(b - a)
	if nrm.dot(outward) < 0.0:
		var t := b
		b = c
		c = t
		var tu := ub
		ub = uc
		uc = tu
		nrm = -nrm
	nrm = nrm.normalized()
	verts.append_array([a, b, c])
	normals.append_array([nrm, nrm, nrm])
	colors.append_array([col, col, col])
	uvs.append_array([ua, ub, uc])


## A single quad facing local +Z (w wide, h tall), centered on xf's origin.
func add_panel(xf: Transform3D, w: float, h: float, col: Color) -> void:
	var x := w * 0.5
	var y := h * 0.5
	quad(xf * Vector3(-x, -y, 0), xf * Vector3(x, -y, 0), xf * Vector3(x, y, 0), xf * Vector3(-x, y, 0), col, xf.basis * Vector3.BACK)


## A sign board facing local +Z: a frame `frame_col` (in the current `mat`)
## and a face showing picture `icon` (a Tex.SIGN_*) painted on `col`. With
## `both`, the picture is on the back too. Thin boards: depth 0.06.
func add_sign(xf: Transform3D, w: float, h: float, col: Color, icon: int, frame_col: Color, both := false, border := 0.06, depth := 0.06) -> void:
	add_box(xf, Vector3(w + border * 2.0, h + border * 2.0, depth), frame_col)
	var layer := Tex.S_SIGN + icon / 16
	var cell := icon % 16
	var u0 := (cell % 4) * 0.25 + 2.0 / 128.0
	var v0 := (cell / 4) * 0.25 + 2.0 / 128.0
	var span := 28.0 / 128.0
	for side: float in ([1.0, -1.0] if both else [1.0]):
		var z := side * (depth * 0.5 + 0.006)
		var p: Array[Vector3] = []
		var uv: Array[Vector2] = []
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			p.append(xf * Vector3(c.x * w * 0.5, c.y * h * 0.5, z))
			# Mirrored on the back so it reads the right way round from there.
			var u := u0 + span * (c.x * side * 0.5 + 0.5)
			var v := v0 + span * (0.5 - c.y * 0.5)
			uv.append(Vector2(layer + (u - 0.5) * 0.98, v))
		var out := xf.basis * Vector3(0, 0, side)
		tri_uv(p[0], p[1], p[2], uv[0], uv[1], uv[2], col, out)
		tri_uv(p[0], p[2], p[3], uv[0], uv[2], uv[3], col, out)


## A hip roof: base `size.x` by `size.z` at local y = 0, `size.y` high, the
## ridge along the longer side (a pyramid on a square base). Fascia boards
## along the eaves, and darker caps on the hips and ridge.
func add_hip_roof(xf: Transform3D, size: Vector3, col: Color) -> void:
	if size.x > size.z + 0.001:
		add_hip_roof(xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO), Vector3(size.z, size.y, size.x), col)
		return
	var w := size.x * 0.5
	var d := size.z * 0.5
	var hgt := size.y
	var r := d - w
	var p0 := xf * Vector3(-w, 0, -d)
	var p1 := xf * Vector3(w, 0, -d)
	var p2 := xf * Vector3(w, 0, d)
	var p3 := xf * Vector3(-w, 0, d)
	var r0 := xf * Vector3(0, hgt, -r)
	var r1 := xf * Vector3(0, hgt, r)
	if r > 0.001:
		slope_quad(p0, r0, r1, p3, col, xf.basis * Vector3(-hgt, w, 0))
		slope_quad(p1, p2, r1, r0, col, xf.basis * Vector3(hgt, w, 0))
	else:
		slope_tri(p0, r0, p3, col, xf.basis * Vector3(-hgt, w, 0))
		slope_tri(p1, p2, r0, col, xf.basis * Vector3(hgt, w, 0))
	slope_tri(p0, p1, r0, col, xf.basis * Vector3(0, w, -hgt))
	slope_tri(p3, r1, p2, col, xf.basis * Vector3(0, w, hgt))
	var k := clampf(minf(size.x, size.z) / 4.0, 0.5, 1.0)
	var cap := col.darkened(0.3)
	var up := xf.basis * Vector3(0, 0.04 * k, 0)
	if r > 0.001:
		add_beam(r0 + up, r1 + up, 0.18 * k, 0.1 * k, cap)
	for c: Vector3 in [p0, p1]:
		add_beam(c + up, r0 + up, 0.14 * k, 0.08 * k, cap)
	for c: Vector3 in [p2, p3]:
		add_beam(c + up, r1 + up, 0.14 * k, 0.08 * k, cap)
	_eaves(xf, w, d, k)


## Pale fascia boards round a roof's base rectangle.
func _eaves(xf: Transform3D, w: float, d: float, k: float) -> void:
	var keep := mat
	mat = Tex.S_PLAIN
	var trim := Color(0.9, 0.87, 0.8).darkened(0.2)
	var drop := Vector3(0, -0.07 * k, 0)
	var c: Array[Vector3] = [Vector3(-w, 0, -d), Vector3(w, 0, -d), Vector3(w, 0, d), Vector3(-w, 0, d)]
	for i in 4:
		add_beam(xf * (c[i] + drop), xf * (c[(i + 1) % 4] + drop), 0.07 * k, 0.18 * k, trim)
	mat = keep


## A lean-to roof: a slab `size.x` wide and `size.z` deep (in plan), high at
## -Z and `size.y` lower at +Z, with a fascia board along the low edge.
func add_shed_roof(xf: Transform3D, size: Vector3, col: Color, thick := 0.16) -> void:
	var len := Vector2(size.z, size.y).length()
	var tilt := atan2(size.y, size.z)
	var keep_swap := swap
	var slab := xf * Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(0, -size.y * 0.5, 0))
	swap = slope_swap(slab.basis * Vector3.UP)
	add_box(slab, Vector3(size.x, thick, len), col)
	swap = keep_swap
	var keep := mat
	mat = Tex.S_PLAIN
	add_box(xf * Transform3D(Basis(), Vector3(0, -size.y - thick * 0.3, size.z * 0.5)), Vector3(size.x + 0.04, thick + 0.12, 0.07), Color(0.9, 0.87, 0.8).darkened(0.2), NO_BACK)
	mat = keep


## A barrel (curved) roof `w` wide, `d` long along Z and `rise` high, with its
## end walls filled in (`ends_col`), on local y = 0.
func add_barrel_roof(xf: Transform3D, w: float, d: float, rise: float, segments: int, col: Color, ends_col: Color) -> void:
	var r := w * 0.5
	var z := d * 0.5
	for i in segments:
		var a0 := PI * i / segments
		var a1 := PI * (i + 1) / segments
		var q0 := Vector3(cos(a0) * r, sin(a0) * rise, 0)
		var q1 := Vector3(cos(a1) * r, sin(a1) * rise, 0)
		var n0 := (xf.basis * Vector3(cos(a0) / r, sin(a0) / rise, 0)).normalized()
		var n1 := (xf.basis * Vector3(cos(a1) / r, sin(a1) / rise, 0)).normalized()
		var b0 := xf * (q0 + Vector3(0, 0, -z))
		var b1 := xf * (q1 + Vector3(0, 0, -z))
		var f0 := xf * (q0 + Vector3(0, 0, z))
		var f1 := xf * (q1 + Vector3(0, 0, z))
		smooth_tri(b0, f0, f1, n0, n0, n1, col)
		smooth_tri(b0, f1, b1, n0, n1, n1, col)
		for e: float in [-1.0, 1.0]:
			tri(xf * Vector3(0, 0, e * z), xf * (q0 + Vector3(0, 0, e * z)), xf * (q1 + Vector3(0, 0, e * z)), ends_col, xf.basis * Vector3(0, 0, e))


## A flight of `n` steps `w` wide climbing toward -Z from local origin (the
## foot of the bottom step), each `rise` high and `run` deep.
func add_steps(xf: Transform3D, w: float, n: int, rise: float, run: float, col: Color) -> void:
	for k in n:
		var top := (k + 1) * rise
		add_box(xf * Transform3D(Basis(), Vector3(0, top * 0.5, -(k + 0.5) * run)), Vector3(w, top, run), col, NO_BOTTOM | (NO_BACK if k < n - 1 else 0))


## A canvas awning hung from a wall: it starts at the local origin (top
## center, on the wall), reaches `depth` out along +Z and falls `drop`, with
## a scalloped valance. Uses S_CANVAS (white and `col` stripes).
func add_awning(xf: Transform3D, w: float, depth: float, drop: float, col: Color) -> void:
	var keep := mat
	var keep_swap := swap
	mat = Tex.S_CANVAS
	var len := Vector2(depth, drop).length()
	var tilt := atan2(drop, depth)
	var sheet := xf * Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(0, -drop * 0.5, depth * 0.5))
	swap = slope_swap(sheet.basis * Vector3.UP)
	add_box(sheet, Vector3(w, 0.04, len), col)
	swap = false
	var fz := depth + 0.01
	var y0 := -drop
	add_box(xf * Transform3D(Basis(), Vector3(0, y0 - 0.1, fz)), Vector3(w, 0.2, 0.03), col)
	var teeth := maxi(2, int(w / 0.5))
	var tw := w / teeth
	for i in teeth:
		var x0 := -w * 0.5 + i * tw
		var a := xf * Vector3(x0, y0 - 0.2, fz)
		var b := xf * Vector3(x0 + tw, y0 - 0.2, fz)
		var c := xf * Vector3(x0 + tw * 0.5, y0 - 0.34, fz)
		tri(a, b, c, col, xf.basis * Vector3.BACK)
		tri(a, b, c, col, xf.basis * Vector3.FORWARD)
	swap = keep_swap
	mat = keep


## A round arch (an opening `w` wide whose crown is at `h`), `depth` deep,
## the ring `thick` wide: two jambs and `segments` voussoirs.
func add_arch(xf: Transform3D, w: float, h: float, depth: float, thick: float, segments: int, col: Color) -> void:
	var r := w * 0.5
	var spring := h - r
	for s: float in [-1.0, 1.0]:
		add_box(xf * Transform3D(Basis(), Vector3(s * (r + thick * 0.5), spring * 0.5, 0)), Vector3(thick, spring, depth), col, NO_BOTTOM)
	var rr := r + thick * 0.5
	for i in segments:
		var a0 := PI * i / segments
		var a1 := PI * (i + 1) / segments
		var p0 := xf * Vector3(cos(a0) * rr, spring + sin(a0) * rr, 0)
		var p1 := xf * Vector3(cos(a1) * rr, spring + sin(a1) * rr, 0)
		var ext := (p1 - p0).normalized() * thick * 0.12
		add_beam(p0 - ext, p1 + ext, depth, thick, col)


## A railing from `a` to `b` (on the floor): a top rail `h` up, a mid rail
## and a post every meter or so.
func add_railing(a: Vector3, b: Vector3, h: float, col: Color, thick := 0.05) -> void:
	add_beam(a + Vector3(0, h, 0), b + Vector3(0, h, 0), thick * 1.3, thick, col)
	add_beam(a + Vector3(0, h * 0.5, 0), b + Vector3(0, h * 0.5, 0), thick * 0.7, thick * 0.7, col)
	var n := maxi(1, roundi(a.distance_to(b) / 1.1))
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		add_box(Transform3D(Basis(), p + Vector3(0, h * 0.5, 0)), Vector3(thick, h, thick), col, NO_BOTTOM)


## A painted picture (a Tex.SIGN_* cell) on a bare quad facing local +Z, `w`
## by `h`: decals on vehicles, hazard bands on fences. White paint (dark for
## the hazard and notice pictures) on `col`; nothing behind it.
func add_decal(xf: Transform3D, w: float, h: float, col: Color, icon: int) -> void:
	var layer := Tex.S_SIGN + icon / 16
	var cell := icon % 16
	var u0 := (cell % 4) * 0.25 + 2.0 / 128.0
	var v0 := (cell / 4) * 0.25 + 2.0 / 128.0
	var span := 28.0 / 128.0
	var p: Array[Vector3] = []
	var uv: Array[Vector2] = []
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		p.append(xf * Vector3(c.x * w * 0.5, c.y * h * 0.5, 0))
		uv.append(Vector2(layer + (u0 + span * (c.x * 0.5 + 0.5) - 0.5) * 0.98, v0 + span * (0.5 - c.y * 0.5)))
	var out := xf.basis * Vector3.BACK
	tri_uv(p[0], p[1], p[2], uv[0], uv[1], uv[2], col, out)
	tri_uv(p[0], p[2], p[3], uv[0], uv[2], uv[3], col, out)


## A bar from `a` to `b`, `w` wide and `h` tall, without end faces (rails
## that end inside posts): eight triangles instead of a box's twelve.
func add_bar(a: Vector3, b: Vector3, w: float, h: float, col: Color) -> void:
	var dir := b - a
	if dir.length() < 0.001:
		return
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized() * (w * 0.5)
	var up := side.cross(dir).normalized() * (h * 0.5)
	if up.y < 0.0:
		up = -up
	var c: Array[Vector3] = [side + up, -side + up, -side - up, side - up]
	for i in 4:
		var o0 := c[i]
		var o1 := c[(i + 1) % 4]
		quad(a + o0, b + o0, b + o1, a + o1, col, o0 + o1)
