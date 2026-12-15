extends Node
## Bake the reserve truck's close fittings onto the original packed shell.
## The base mesh, rolling faces and distant index buffer stay intact.

const TARGET := "res://assets/environment/old_truck.res"
# A pale fleck of enamel in the truck's own albedo. Sample its center for
# the vertex washes so all the fittings stay on the shell's one surface.
const ENAMEL := Vector2(1019.5, 114.5) / 1024.0
const SEGMENTS := 24

var positions: PackedVector3Array
var normals: PackedVector3Array
var colors: PackedColorArray
var uv: PackedVector2Array
var indices: PackedInt32Array


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Pass the path to the original packed old truck shell after --")
		get_tree().quit(1)
		return
	var source := load(args[0]) as ArrayMesh
	if source == null or source.get_surface_count() != 1 or source.surface_get_array_index_len(0) != 9566 * 3:
		push_error("Expected the original 9,566-triangle old truck shell")
		get_tree().quit(1)
		return
	var arrays := source.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_COLOR] != null:
		push_error("Use the untrimmed shell from pack.gd")
		get_tree().quit(1)
		return
	positions = arrays[Mesh.ARRAY_VERTEX]
	normals = arrays[Mesh.ARRAY_NORMAL]
	uv = arrays[Mesh.ARRAY_TEX_UV]
	indices = arrays[Mesh.ARRAY_INDEX]
	colors.resize(positions.size())
	colors.fill(Color.WHITE)
	var start := indices.size()
	var fit: Array = WheelSet.FIT.old_truck
	for axle: Vector3 in [fit[1], fit[2]]:
		for x: float in [axle.x, axle.y]:
			_rim(Vector3(x, fit[0], axle.z))
	_cab()
	print("Old truck: added %d triangles" % ((indices.size() - start) / 3))
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TANGENT] = null
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	var lods := {MeshLod.coarsest_error(source, 0): MeshLod.coarsest(source, 0)}
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	mesh.surface_set_material(0, source.surface_get_material(0))
	get_tree().quit(ResourceSaver.save(mesh, TARGET, ResourceSaver.FLAG_COMPRESS))


func _vertex(point: Vector3, normal: Vector3, color: Color) -> void:
	positions.append(point)
	normals.append(normal)
	colors.append(Color(color, 1.0))
	uv.append(ENAMEL)


func _quad(a: int, b: int, c: int, d: int, outward: Vector3) -> void:
	if (positions[c] - positions[a]).cross(positions[b] - positions[a]).dot(outward) < 0:
		indices.append_array([a, d, c, a, c, b])
	else:
		indices.append_array([a, b, c, a, c, d])


func _rim(center: Vector3) -> void:
	# A turned profile only. Any lug or spoke on this fixed shell would
	# appear to stand still against the rotating cap and shoulder.
	var axis := Vector3.RIGHT * signf(center.x)
	var profile := [Vector2(.087, .037), Vector2(.101, .051), Vector2(.11, .051), Vector2(.16, .046),
		Vector2(.169, .037), Vector2(.212, .037), Vector2(.223, .049), Vector2(.239, .035)]
	var paint := ["484549", "d6c7ac", "918779", "b6a790", "383943", "585155", "d9ccaf", "665851"]
	for j in profile.size():
		var p: Vector2 = profile[j]
		var tangent: Vector2 = profile[mini(j + 1, profile.size() - 1)] - profile[maxi(j - 1, 0)]
		var start := positions.size()
		for i in SEGMENTS:
			var a := TAU * i / SEGMENTS
			var radial := Vector3(0, cos(a), sin(a))
			var n := (axis * tangent.x - radial * tangent.y).normalized()
			_vertex(center + radial * p.x + axis * p.y, n, Color(paint[j]))
		if j > 0:
			for i in SEGMENTS:
				var a := start + i
				var b := start + (i + 1) % SEGMENTS
				_quad(a - SEGMENTS, b - SEGMENTS, b, a, axis)


func _cab() -> void:
	var front := [Vector3(-.763, 1.535, .903), Vector3(.763, 1.535, .903),
		Vector3(.649, 1.967, .669), Vector3(-.649, 1.967, .669)]
	var normal := Vector3(0, .54, 1).normalized()
	_pane(front, normal)
	# Continue the two existing arms from their pivots below the seal.
	for pivot: float in [.36, .76]:
		var joint := _point(front, pivot - .15, .17)
		_strip(_point(front, pivot, -.025), joint, normal, .016, .012)
		_strip(joint - Vector3.RIGHT * .19, joint + Vector3.RIGHT * .22, normal, .011, .018)
	for side: float in [-1.0, 1.0]:
		_pane([Vector3(.823 * side, 1.505, -.128), Vector3(.823 * side, 1.505, .611),
			Vector3(.764 * side, 1.935, .462), Vector3(.764 * side, 1.935, -.103)],
			Vector3(side, .14, 0).normalized())
	_pane([Vector3(-.598, 1.55, -.335), Vector3(.598, 1.55, -.335),
		Vector3(.582, 1.929, -.326), Vector3(-.582, 1.929, -.326)], Vector3.FORWARD)


func _strip(a: Vector3, b: Vector3, n: Vector3, depth: float, width: float) -> void:
	var edge := n.cross(b - a).normalized() * (width * .5)
	var start := positions.size()
	for point: Vector3 in [a - edge, b - edge, b + edge, a + edge]:
		_vertex(point + n * depth, n, Color("383b41"))
	_quad(start, start + 1, start + 2, start + 3, n)


func _point(corners: Array, u: float, v: float) -> Vector3:
	var sill: Vector3 = corners[0].lerp(corners[1], u)
	var header: Vector3 = corners[3].lerp(corners[2], u)
	return sill.lerp(header, v)


func _pane(corners: Array, n: Vector3) -> void:
	# Seal, raised reveal and recessed glass. Each band gives the inset,
	# depth in meters and tint strength.
	var width: float = corners[0].distance_to(corners[1])
	var height: float = corners[0].distance_to(corners[3])
	for band: Vector3 in [Vector3(0, -.022, .23), Vector3(.012, .008, .55), Vector3(.025, 0, .24)]:
		var start := positions.size()
		var x := band.x / width
		var y := band.x / height
		for corner: Vector2 in [Vector2(x, y), Vector2(1 - x, y), Vector2(1 - x, 1 - y), Vector2(x, 1 - y)]:
			_vertex(_point(corners, corner.x, corner.y) + n * band.y, n, Color("c4c3b6") * band.z)
		if band.x > 0:
			for i in 4:
				var a := start + i
				var b := start + (i + 1) % 4
				_quad(a - 4, b - 4, b, a, n)
	var base := positions.size() - 4
	var glass := [positions[base], positions[base + 1], positions[base + 2], positions[base + 3]]
	# Long broken bands of sky in the dusty glass.
	for stroke: Vector3 in [Vector3(0, 0, .71), Vector3(.30, .13, .78), Vector3(.34, .16, .94),
			Vector3(.35, .17, .78), Vector3(.40, .22, .83), Vector3(.47, .28, .99),
			Vector3(.49, .30, .79), Vector3(.83, .76, .87), Vector3(1, 1, .74)]:
		var k := positions.size()
		_vertex(_point(glass, stroke.x, 0), n, Color("587179") * stroke.z)
		_vertex(_point(glass, stroke.y, 1), n, Color("b6d4e7") * stroke.z)
		if stroke.x > 0:
			_quad(k - 2, k, k + 1, k - 1, n)
