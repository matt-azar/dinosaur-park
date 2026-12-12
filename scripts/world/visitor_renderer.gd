class_name VisitorRenderer
extends Node3D
## Draws every guest with a handful of MultiMeshes (one per Person type)
## instead of one mesh node each, so hundreds of guests cost about a dozen
## draw calls (types nobody is wearing are hidden). Each frame's transforms,
## walk phases and looks are packed into one buffer per type (`GuestDraw.render`);
## the person shader does the walking, bobbing and idling.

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
	var cam := get_viewport().get_camera_3d()
	var cam_p := cam.global_position if cam != null else Vector3.ZERO
	var reach := Settings.view_distance() * 0.6
	var margin := SHADOW_MARGIN if Settings.shadows >= 2 else FRUSTUM_MARGIN
	# Guests outside the view are not sent to the shader at all (the
	# MultiMeshes cover the whole map, so the engine cannot cull them).
	var planes := PackedFloat32Array()
	if cam != null:
		for pl: Plane in cam.get_frustum():
			planes.append_array([pl.normal.x, pl.normal.y, pl.normal.z, pl.d])
	# One not drawn yet (new, or just out of a building) is shown where the
	# simulation has it. Culled where they are drawn otherwise: up a tower or
	# in a dome that is far from the path cell the simulation keeps them at.
	for id in GuestDraw.undrawn():
		var v: Visitor = GuestDraw.owners[id]
		GuestDraw.set3(id, GuestDraw.SX, v.position)
		GuestDraw.set_f(id, GuestDraw.SYAW, v.rotation.y)
		GuestDraw.set_f(id, GuestDraw.ROTX, v.rotation.x)
	# The transforms, walk phases and looks of everyone in view, packed by
	# GuestDraw (natively when the library is there): a buffer a body type
	# and the blobs' last.
	var bufs := GuestDraw.render(cam_p, reach, planes, margin, _sets.size())
	var blob_buf := bufs[_sets.size()]
	var shown := blob_buf.size() / GuestDraw.BLOB
	var bm := _blobs.multimesh
	if bm.instance_count != shown:
		bm.instance_count = shown
	if shown > 0:
		bm.buffer = blob_buf
	for k in _sets.size():
		var buf := bufs[k]
		var count := buf.size() / STRIDE
		var mm := _sets[k].multimesh
		if mm.instance_count != count:
			mm.instance_count = count
		_sets[k].visible = count > 0
		if count > 0:
			mm.buffer = buf
