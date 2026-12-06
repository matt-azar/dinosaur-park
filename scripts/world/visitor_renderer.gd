class_name VisitorRenderer
extends Node3D
## Draws every guest with a handful of MultiMeshes (one per outfit) instead of
## one mesh node each, so 200 guests cost about 8 draw calls.

var _sets: Array[MultiMeshInstance3D] = []
var _counts: Array[int] = []


func _ready() -> void:
	var big := Game.MAP_CELLS * Game.CELL
	for mesh in Visitor.meshes():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = 32
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(0, -20, 0), Vector3(big, 80, big))
		add_child(mmi)
		_sets.append(mmi)
		_counts.append(0)


func _process(_delta: float) -> void:
	for k in _counts.size():
		_counts[k] = 0
	for v in Game.visitors:
		if v.hidden:
			continue
		var k := v.variant
		var mm := _sets[k].multimesh
		var i := _counts[k]
		if i >= mm.instance_count:
			mm.instance_count = mm.instance_count * 2   # resets the buffer; refilled within a frame
			mm.visible_instance_count = 0
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, v.rotation.y), v.position + Vector3(0, v.bob, 0)))
		_counts[k] = i + 1
	for k in _counts.size():
		_sets[k].multimesh.visible_instance_count = _counts[k]
