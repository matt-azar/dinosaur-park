class_name MissionFlag
extends Node3D
## The flag at a mission's goal (Missions): a tall pole in a cairn of stones
## with a red cloth that waves (`shaders/flag.gdshader`, by UV.x, the distance
## from the pole). One mesh, one draw call, built in code. Tall and bright on
## purpose: it is meant to be seen from the far side of the island.

const POLE := 7.0
const CLOTH := Vector2(2.6, 1.6)
const RED := Color(0.86, 0.16, 0.1)

static var _mesh: ArrayMesh
static var _mat: ShaderMaterial

var _st: SurfaceTool


func _ready() -> void:
	if _mesh == null:
		_mesh = _build()
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://shaders/flag.gdshader")
		_mat.set_shader_parameter("noise_tex", Tex.clouds())
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mat
	add_child(mi)


func _build() -> ArrayMesh:
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The cairn: stones piled in rings, smaller toward the top.
	var r := RandomNumberGenerator.new()
	r.seed = 4417
	for ring in 3:
		var count := 7 - ring * 2
		var rad := 0.75 - ring * 0.25
		for k in count:
			var a := TAU * k / count + ring * 0.6
			var s := Vector3(r.randf_range(0.32, 0.45), r.randf_range(0.22, 0.3), r.randf_range(0.3, 0.42)) * (1.0 - ring * 0.18)
			var at := Vector3(cos(a) * rad, ring * 0.22 + s.y * 0.5, sin(a) * rad)
			var g := r.randf_range(0.42, 0.56)
			_box(Transform3D(Basis(Vector3.UP, r.randf() * TAU), at), s, Color(g, g * 0.97, g * 0.92))
	# The pole and its cap.
	_box(Transform3D(Basis(), Vector3(0, POLE * 0.5, 0)), Vector3(0.09, POLE, 0.09), Color(0.72, 0.72, 0.68))
	_box(Transform3D(Basis(Vector3.UP, PI * 0.25), Vector3(0, POLE + 0.08, 0)), Vector3(0.2, 0.16, 0.2), Color(0.95, 0.78, 0.3))
	# The cloth, out along +X from the pole near its top, in strips that bend.
	var top := POLE - 0.15
	var cols := 12
	var rows := 4
	for i in cols:
		for j in rows:
			var x0 := CLOTH.x * i / cols + 0.05
			var x1 := CLOTH.x * (i + 1) / cols + 0.05
			var y0 := top - CLOTH.y * j / rows
			var y1 := top - CLOTH.y * (j + 1) / rows
			var u0 := x0 / CLOTH.x
			var u1 := x1 / CLOTH.x
			var a := Vector3(x0, y0, 0)
			var b := Vector3(x1, y0, 0)
			var c := Vector3(x1, y1, 0)
			var d := Vector3(x0, y1, 0)
			# A pale band across the middle.
			var col := RED
			if j == 1 and i >= 3 and i <= 8:
				col = Color(0.97, 0.94, 0.86)
			_quad(a, b, c, d, Vector3.BACK, col, u0, u1, 1.0)
	_st.index()
	return _st.commit()


func _vert(p: Vector3, n: Vector3, col: Color, u: float, glow: float) -> void:
	_st.set_normal(n)
	_st.set_color(col)
	_st.set_uv(Vector2(u, glow))
	_st.add_vertex(p)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color, ua := 0.0, ub := 0.0, glow := 0.0) -> void:
	for t: Array in [[a, ua], [b, ub], [c, ub], [a, ua], [c, ub], [d, ua]]:
		_vert(t[0], n, col, t[1], glow)


func _box(xf: Transform3D, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var faces := [
		[Vector3.RIGHT, Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
		[Vector3.LEFT, Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3.UP, Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3.BACK, Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
		[Vector3.FORWARD, Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
	]
	for f: Array in faces:
		var n: Vector3 = xf.basis * (f[0] as Vector3)
		_quad(xf * (f[1] as Vector3), xf * (f[2] as Vector3), xf * (f[3] as Vector3), xf * (f[4] as Vector3), n, col)
