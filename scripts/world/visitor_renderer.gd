class_name VisitorRenderer
extends Node3D
## Draws every guest with a handful of MultiMeshes (one per Person type)
## instead of one mesh node each, so hundreds of guests cost about a dozen
## draw calls. Each frame's transforms, walk phases and colours are packed
## into one buffer per type.

var _sets: Array[MultiMeshInstance3D] = []
var _blobs: MultiMeshInstance3D   # soft round shadows under every guest


func _ready() -> void:
	var big := Game.map_cells * Game.CELL
	for mesh in Visitor.meshes():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(0, -20, 0), Vector3(big, 80, big))
		add_child(mmi)
		_sets.append(mmi)
	_blobs = MultiMeshInstance3D.new()
	var bm := MultiMesh.new()
	bm.transform_format = MultiMesh.TRANSFORM_3D
	bm.mesh = blob_mesh()
	_blobs.multimesh = bm
	_blobs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blobs.custom_aabb = AABB(Vector3(0, -20, 0), Vector3(big, 80, big))
	add_child(_blobs)


## A dark disc that fades out to its rim: a cheap contact shadow.
static func blob_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var mid := Color(0, 0, 0, 0.38)
	var rim := Color(0, 0, 0, 0.0)
	var seg := 10
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := Vector3(cos(a0), 0, sin(a0))
		var p1 := Vector3(cos(a1), 0, sin(a1))
		mb.verts.append_array([Vector3.ZERO, p0, p1])
		mb.normals.append_array([Vector3.UP, Vector3.UP, Vector3.UP])
		mb.colors.append_array([mid, rim, rim])
	var m := mb.commit()
	m.surface_set_material(0, Looks.soft())
	return m


func _process(_delta: float) -> void:
	var shadows := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Settings.shadows >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not _sets.is_empty() and _sets[0].cast_shadow != shadows:
		for mmi in _sets:
			mmi.cast_shadow = shadows
	var groups: Array[Array] = []
	for k in _sets.size():
		groups.append([])
	var cam := get_viewport().get_camera_3d()
	var cam_p := cam.global_position if cam != null else Vector3.ZERO
	var reach := Settings.view_distance() * 0.6
	var blob_buf := PackedFloat32Array()
	var shown := 0
	blob_buf.resize(Game.visitors.size() * 12)
	for v in Game.visitors:
		if v.hidden or v.position.distance_to(cam_p) > reach:
			continue
		groups[v.variant].append(v)
		var s := 0.45 * v.scale_factor
		var o := shown * 12
		blob_buf[o] = s
		blob_buf[o + 3] = v.position.x
		blob_buf[o + 5] = 1.0
		blob_buf[o + 7] = v.position.y + 0.05
		blob_buf[o + 10] = s
		blob_buf[o + 11] = v.position.z
		shown += 1
	var bm := _blobs.multimesh
	if bm.instance_count != shown:
		bm.instance_count = shown
	if shown > 0:
		blob_buf.resize(shown * 12)
		bm.buffer = blob_buf
	for k in _sets.size():
		var group: Array = groups[k]
		var buf := PackedFloat32Array()
		buf.resize(group.size() * 16)
		var o := 0
		for v: Visitor in group:
			var b := Basis(Vector3.UP, v.rotation.y).scaled(Vector3.ONE * v.scale_factor)
			var p := v.position
			# MultiMesh buffer layout: a 3x4 matrix, row by row.
			buf[o] = b.x.x
			buf[o + 1] = b.y.x
			buf[o + 2] = b.z.x
			buf[o + 3] = p.x
			buf[o + 4] = b.x.y
			buf[o + 5] = b.y.y
			buf[o + 6] = b.z.y
			buf[o + 7] = p.y + v.bob
			buf[o + 8] = b.x.z
			buf[o + 9] = b.y.z
			buf[o + 10] = b.z.z
			buf[o + 11] = p.z
			# Custom data: walk phase, stride, colours (see Person.custom).
			var cd := Person.custom(v.walk_phase, v.stride, v.look)
			buf[o + 12] = cd.r
			buf[o + 13] = cd.g
			buf[o + 14] = cd.b
			buf[o + 15] = cd.a
			o += 16
		var mm := _sets[k].multimesh
		if mm.instance_count != group.size():
			mm.instance_count = group.size()
		if not group.is_empty():
			mm.buffer = buf
