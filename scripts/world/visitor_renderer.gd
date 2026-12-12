class_name VisitorRenderer
extends Node3D
## Draws every guest with a handful of MultiMeshes (one per Person type)
## instead of one mesh node each, so hundreds of guests cost about a dozen
## draw calls (types nobody is wearing are hidden). Each frame's transforms,
## walk phases and looks are packed into one buffer per type; the person
## shader does the walking, bobbing and idling.

## Floats per instance in a MultiMesh buffer: a 3x4 transform, color, custom data.
const STRIDE := 20

var _sets: Array[MultiMeshInstance3D] = []
var _blobs: MultiMeshInstance3D   # soft round shadows under every guest
## How far outside the view's edges a guest is still drawn (meters): a
## guest stands about 2 m tall and his position is at his feet. Further
## while guests cast shadows, which can fall into the view from outside it.
const FRUSTUM_MARGIN := 3.0
const SHADOW_MARGIN := 15.0


func _ready() -> void:
	var big := Game.map_cells * Game.CELL
	for mesh in Visitor.meshes():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		# Colors on too: without them this renderer reads the custom data as colors.
		mm.use_colors = true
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


## A dark disk that fades out to its rim: a cheap contact shadow.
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
	var reach2 := reach * reach
	var margin := SHADOW_MARGIN if Settings.shadows >= 2 else FRUSTUM_MARGIN
	# Guests outside the view are not sent to the shader at all (the
	# MultiMeshes cover the whole map, so the engine cannot cull them).
	var planes: Array[Plane] = []
	if cam != null:
		planes.assign(cam.get_frustum())
	var blob_buf := PackedFloat32Array()
	var shown := 0
	blob_buf.resize(Game.visitors.size() * 12)
	for v in Game.visitors:
		# Culled where they are drawn: up a tower or in a dome that is far from
		# the path cell the simulation keeps them at.
		var at := v.draw_pos if v._drawn else v.position
		if (v.hidden and not v.bus_walk) or at.distance_squared_to(cam_p) > reach2:
			continue
		var out := false
		for pl: Plane in planes:
			if pl.distance_to(at) > margin:
				out = true
				break
		if out:
			continue
		groups[v.variant].append(v)
		var s := 0.45 * v.scale_factor
		var o := shown * 12
		blob_buf[o] = s
		blob_buf[o + 3] = at.x
		blob_buf[o + 5] = 1.0
		blob_buf[o + 7] = at.y + 0.05
		blob_buf[o + 10] = s
		blob_buf[o + 11] = at.z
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
		buf.resize(group.size() * STRIDE)
		var o := 0
		for v: Visitor in group:
			# rotation.x lays a guest who has collapsed on the ground.
			# Drawn where the guest's smoothed position and facing are (Visitor._present).
			var b := (Basis(Vector3.UP, v.draw_yaw if v._drawn else v.rotation.y) * Basis(Vector3.RIGHT, v.rotation.x)).scaled_local(v.body_scale)
			var p := v.draw_pos if v._drawn else v.position
			# MultiMesh buffer layout: a 3x4 matrix, row by row.
			buf[o] = b.x.x
			buf[o + 1] = b.y.x
			buf[o + 2] = b.z.x
			buf[o + 3] = p.x
			buf[o + 4] = b.x.y
			buf[o + 5] = b.y.y
			buf[o + 6] = b.z.y
			buf[o + 7] = p.y
			buf[o + 8] = b.x.z
			buf[o + 9] = b.y.z
			buf[o + 10] = b.z.z
			buf[o + 11] = p.z
			# Color (white: see _ready), then custom data: walk phase,
			# stride, look (see Person.custom). The shader bobs the body.
			buf[o + 12] = 1.0
			buf[o + 13] = 1.0
			buf[o + 14] = 1.0
			buf[o + 15] = 1.0
			var cd := Person.custom(v.walk_phase, v.stride, v.look, v.gait, v.pose, v.head_yaw, v.head_k)
			buf[o + 16] = cd.r
			buf[o + 17] = cd.g
			buf[o + 18] = cd.b
			buf[o + 19] = cd.a
			o += STRIDE
		var mm := _sets[k].multimesh
		if mm.instance_count != group.size():
			mm.instance_count = group.size()
		_sets[k].visible = not group.is_empty()
		if not group.is_empty():
			mm.buffer = buf
