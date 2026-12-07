class_name SkinBuilder
extends RefCounted
## Builds one skinned, vertex-coloured mesh for a dinosaur, with UVs and
## tangents for the scale texture and its bump map. Every part is a smooth
## lofted surface (`Loft`): bodies, heads, jaws, legs, toes, teeth, claws and
## eyes. Each vertex is tied to up to two bones by a weighing function, most
## often a `Chain` (a polyline of joints), so necks, tails, hips and knees
## bend smoothly.
##
## Vertex colour alpha tells the skin shader what a surface is:
##   1 scaly hide, 0.6 horn / claw / beak / tooth, 0.25 wet mouth, 0 eye.

const HIDE := 1.0
const HORN := 0.6
const MOUTH := 0.25
const EYE := 0.0

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var bones := PackedInt32Array()
var weights := PackedFloat32Array()
var indices := PackedInt32Array()
var uvs := PackedVector2Array()
var tangents := PackedFloat32Array()
## Scale-texture repeats per metre of skin.
var uv_scale := 1.5


## A weighing function that ties everything to one bone.
static func fixed(bone: int) -> Callable:
	return func(_p: Vector3) -> Array: return [bone, bone, 0.0]


## A paint function of one colour (alpha = surface kind).
static func solid(c: Color) -> Callable:
	return func(_p: Vector3, _n: Vector3) -> Color: return c


## Joints along a limb or spine. `nodes` are points; segment i (nodes[i] to
## nodes[i + 1]) belongs to bone owners[i]. Near each joint the two bones
## blend over `blend` of the shorter neighbouring segment.
class Chain:
	var nodes: PackedVector3Array
	var owners: PackedInt32Array
	var acc: PackedFloat32Array
	var blend: float

	func _init(n: Array, o: Array, b := 0.35) -> void:
		nodes = PackedVector3Array(n)
		owners = PackedInt32Array(o)
		blend = b
		acc.resize(nodes.size())
		acc[0] = 0.0
		for i in range(1, nodes.size()):
			acc[i] = acc[i - 1] + nodes[i].distance_to(nodes[i - 1])

	func at(p: Vector3) -> Array:
		var best := INF
		var l := 0.0
		for i in nodes.size() - 1:
			var a := nodes[i]
			var ab := nodes[i + 1] - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
			var d := p.distance_squared_to(a + ab * t)
			if d < best:
				best = d
				l = lerpf(acc[i], acc[i + 1], t)
		var s := 0
		while s < owners.size() - 1 and l > acc[s + 1]:
			s += 1
		var last := nodes.size() - 1
		if s + 1 < last:
			var hw := blend * minf(acc[s + 1] - acc[s], acc[s + 2] - acc[s + 1])
			var d := acc[s + 1] - l
			if d < hw:
				return [owners[s], owners[s + 1], smoothstep(0.0, 1.0, 0.5 - 0.5 * d / hw)]
		if s > 0:
			var hw := blend * minf(acc[s] - acc[s - 1], acc[s + 1] - acc[s])
			var d := l - acc[s]
			if d < hw:
				return [owners[s - 1], owners[s], smoothstep(0.0, 1.0, 0.5 + 0.5 * d / hw)]
		return [owners[s], owners[s], 0.0]

	## A weighing function (it keeps the chain alive; a bare `at` would not).
	func weigh() -> Callable:
		var me := self
		return func(p: Vector3) -> Array: return me.at(p)


## A smooth surface through `rings` (see `Loft`), placed by `local`.
## paint(p, n) -> Color colours each vertex, weigh(p) -> [b0, b1, w] ties it
## to bones. The texture wraps a whole number of times round the thickest ring.
func loft(rings: Array, segs: int, weigh: Callable, paint: Callable, caps := true, local := Transform3D()) -> void:
	var g := Loft.grid(rings, segs, caps)
	var girth := 0.0
	for r: Array in rings:
		girth = maxf(girth, float(r[1]) + float(r[2]))
	var wraps := maxf(1.0, roundf(girth * PI * uv_scale))
	var first := verts.size()
	var pos: PackedVector3Array = g["pos"]
	var nrm: PackedVector3Array = g["nrm"]
	var tan: PackedVector3Array = g["tan"]
	var uv: PackedVector2Array = g["uv"]
	for k in pos.size():
		var p := local * pos[k]
		var n := (local.basis * nrm[k]).normalized()
		var t := local.basis * tan[k]
		t = (t - n * n.dot(t))
		t = t.normalized() if t.length() > 0.00001 else n.cross(Vector3.UP).normalized()
		verts.append(p)
		normals.append(n)
		colors.append(paint.call(p, n))
		uvs.append(Vector2(uv[k].x * wraps, uv[k].y * uv_scale))
		tangents.append_array([t.x, t.y, t.z, 1.0])
		var bw: Array = weigh.call(p)
		var w: float = bw[2]
		if int(bw[0]) == int(bw[1]) or w <= 0.001:
			bones.append_array([bw[0], 0, 0, 0])
			weights.append_array([1.0, 0.0, 0.0, 0.0])
		elif w >= 0.999:
			bones.append_array([bw[1], 0, 0, 0])
			weights.append_array([1.0, 0.0, 0.0, 0.0])
		else:
			bones.append_array([bw[0], bw[1], 0, 0])
			weights.append_array([1.0 - w, w, 0.0, 0.0])
	for i: int in g["idx"]:
		indices.append(first + i)


## Rings written as [z, y, half_width, half_up, half_down, power] along the
## middle of the animal, smoothed by `steps`.
static func spine_rings(key: Array, steps := 3, x := 0.0) -> Array:
	var rings: Array = []
	for r: Array in key:
		rings.append([Vector3(x, r[1], r[0]), r[2], r[3], r[4] if r.size() > 4 else r[3], r[5] if r.size() > 5 else 2.0])
	return Loft.refine(rings, steps) if steps > 1 else rings


## A smooth ellipsoid with radii `r` (x, y, z) at `c`, turned by `basis`.
func ellipsoid(c: Vector3, r: Vector3, weigh: Callable, paint: Callable, basis := Basis(), bands := 8, segs := 10) -> void:
	loft(Loft.ellipsoid_rings(r, bands), segs, weigh, paint, false, Transform3D(basis, c))


## A smooth round tube through `points`; a last radius of about 0 makes a point.
func tube(points: Array, radii: Array, weigh: Callable, paint: Callable, segs := 8, flat := 1.0) -> void:
	loft(Loft.refine(Loft.tube_rings(points, radii, flat), 3) if points.size() > 2 else Loft.tube_rings(points, radii, flat), segs, weigh, paint)


## A curved spike from `base` bending towards `bend` and ending at `tip`.
func spike(base: Vector3, bend: Vector3, tip: Vector3, r: float, weigh: Callable, col: Color, segs := 6) -> void:
	var mid := base.lerp(tip, 0.5).lerp(bend, 0.5)
	tube([base, mid, tip], [r, r * 0.55, 0.002], weigh, solid(col), segs)


## A thin plate: the polygon `pts` (a fan from its centre) with some
## thickness along `normal`, its rim bevelled so it reads as solid.
func plate(pts: Array, normal: Vector3, thick: float, weigh: Callable, col: Color, edge: Color) -> void:
	var nn := normal.normalized()
	var centre := Vector3.ZERO
	for p: Vector3 in pts:
		centre += p
	centre /= pts.size()
	var m := pts.size()
	var rims: Array = []
	for side in 2:
		var s := 1.0 if side == 0 else -1.0
		var off := nn * thick * 0.5 * s
		var ci := _vert(centre + off * 1.4, nn * s, col, weigh)
		var ring: Array[int] = []
		for p: Vector3 in pts:
			var out := (p - centre).normalized()
			ring.append(_vert(p + off * 0.3, (nn * s * 0.7 + out * 0.3).normalized(), edge, weigh))
		for k in m:
			_tri(ci, ring[k], ring[(k + 1) % m])
		rims.append(ring)
	var f: Array[int] = rims[0]
	var b: Array[int] = rims[1]
	for k in m:
		var j := (k + 1) % m
		_tri(f[k], f[j], b[j])
		_tri(f[k], b[j], b[k])


func _vert(p: Vector3, n: Vector3, c: Color, weigh: Callable) -> int:
	verts.append(p)
	normals.append(n)
	colors.append(c)
	uvs.append(Vector2(p.z + p.x, p.y) * uv_scale)
	var t := n.cross(Vector3.UP)
	t = t.normalized() if t.length() > 0.01 else Vector3.RIGHT
	tangents.append_array([t.x, t.y, t.z, 1.0])
	var bw: Array = weigh.call(p)
	var w: float = bw[2]
	if int(bw[0]) == int(bw[1]) or w <= 0.001:
		bones.append_array([bw[0], 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	else:
		bones.append_array([bw[0], bw[1], 0, 0])
		weights.append_array([1.0 - w, w, 0.0, 0.0])
	return verts.size() - 1


func _tri(a: int, b: int, c: int) -> void:
	var pa := verts[a]
	var f := (verts[c] - pa).cross(verts[b] - pa)
	if f.dot(normals[a] + normals[b] + normals[c]) < 0.0:
		indices.append_array([a, c, b])
	else:
		indices.append_array([a, b, c])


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
