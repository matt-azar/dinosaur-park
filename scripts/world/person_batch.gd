class_name PersonBatch
extends Node3D
## Draws the staff on foot together (2026-12-12, the performance pass's
## workstream E): every PersonBody that stands in a StaffWalker or a Cleaner
## and is in the camera's view is an instance in one MultiMesh a uniform
## (`Person.TYPES`), with a round blob under it as the guests have. Before,
## each was a MultiMesh of its own: a draw call each and another for the
## shadow, 84 to 157 on the showcase.
##
## Such a body is on the roll from when it enters the tree visible until it is
## hidden or freed. A few of the roll are looked at each frame (all of it
## every `ROUND` frames): a body in view, or nearly, joins the MultiMesh, and
## one well out of view leaves and is its own node again, which the engine
## culls for nothing. So staff out of view cost neither a draw call nor their
## triangles, and one that the camera swings round to is there at once (as
## its own node, until it is looked at). A body in the MultiMesh tells this
## node when it has moved (its transform notification) or been posed: nothing
## else is gone through every frame. Like the guests, staff are drawn to
## `Settings.view_distance() * 0.6` and cast real shadows only from the Medium
## Shadows setting up.
##
## A child of ParkVisuals at the world's origin. Where there is none (the
## title screen, a model lineup) a body draws itself as before.

static var current: PersonBatch = null

## The blob's radius for a body of ordinary size (GuestDraw's is the same).
const BLOB := 0.45

class Kind:
	var mmi: MultiMeshInstance3D
	var who: Array[PersonBody] = []

var _kinds := {}          # Person type -> Kind
var _blobs: MultiMeshInstance3D
var _blob_who: Array[PersonBody] = []
var _casting := -1
var _roll: Array[PersonBody] = []
var _next := 0
var _reach := 200.0
## The whole roll is looked at once in this many frames.
const ROUND := 8
## A body joins within this of the camera's view (meters outside it) and
## leaves beyond the second figure.
const JOIN := 3.0
const LEAVE := 9.0
## Times a body told the batch it had moved (for --peopletest).
var moves := 0


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


func _ready() -> void:
	_blobs = MultiMeshInstance3D.new()
	var bm := MultiMesh.new()
	bm.transform_format = MultiMesh.TRANSFORM_3D
	bm.mesh = VisitorRenderer.blob_mesh()
	_blobs.multimesh = bm
	_blobs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blobs.custom_aabb = _everywhere()
	_blobs.visible = false
	add_child(_blobs)
	Settings.changed.connect(_apply_settings)
	_apply_settings()


func _apply_settings() -> void:
	var want := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Settings.shadows >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var reach := Settings.view_distance() * 0.6
	if want == _casting and is_equal_approx(reach, _reach):
		return
	_casting = want
	_reach = reach
	for k: Kind in _kinds.values():
		k.mmi.cast_shadow = want
	for body in _roll:
		body.cast_shadow = want
		body.visibility_range_end = reach


## A staff body is in the tree and visible: on the roll, and drawn here until
## it is seen to be out of view.
func enroll(body: PersonBody) -> void:
	body.roll = _roll.size()
	_roll.append(body)
	body.cast_shadow = _casting
	body.visibility_range_end = _reach
	join(body)


## It was hidden or is leaving the tree.
func withdraw(body: PersonBody) -> void:
	if body.slot >= 0:
		leave(body)
	var last: PersonBody = _roll.pop_back()
	if last != body:
		_roll[body.roll] = last
		last.roll = body.roll
	body.roll = -1


func _process(_delta: float) -> void:
	if _roll.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var planes := cam.get_frustum()
	var eye := cam.global_position
	var far2 := (_reach + LEAVE) * (_reach + LEAVE)
	var near2 := _reach * _reach
	for _i in ceili(_roll.size() / float(ROUND)):
		_next = (_next + 1) % _roll.size()
		var body := _roll[_next]
		var at := body.global_position + Vector3(0, 0.9, 0)
		# How far outside the view it is (the frustum's planes face outward).
		var out := -1.0e9
		for plane: Plane in planes:
			out = maxf(out, plane.distance_to(at))
		var d2 := at.distance_squared_to(eye)
		if body.slot >= 0:
			if out > LEAVE or d2 > far2:
				leave(body)
		elif out < JOIN and d2 < near2:
			join(body)


## Staff on foot: the bodies made by StaffWalker._make_body (cleaners too) and
## Shifts (a change of clothes).
static func takes(body: PersonBody) -> bool:
	var p := body.get_parent()
	return p is StaffWalker


static func _everywhere() -> AABB:
	var big := Game.map_cells * Game.CELL
	return AABB(Vector3(-200, -40, -200), Vector3(big + 400, 240, big + 400))


func _kind(type: int) -> Kind:
	var k: Kind = _kinds.get(type)
	if k == null:
		k = Kind.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		# Colors on too: without them this renderer reads the custom data as colors.
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = Person.meshes()[type]
		k.mmi = MultiMeshInstance3D.new()
		k.mmi.multimesh = mm
		k.mmi.custom_aabb = _everywhere()
		k.mmi.cast_shadow = _casting
		k.mmi.visible = false
		add_child(k.mmi)
		_kinds[type] = k
	return k


func join(body: PersonBody) -> void:
	var k := _kind(body.type)
	var mm := k.mmi.multimesh
	k.who.append(body)
	body.slot = k.who.size() - 1
	if mm.instance_count < k.who.size():
		# Growing a MultiMesh clears it: every slot is written again.
		mm.instance_count = maxi(8, k.who.size() * 2)
		for i in k.who.size():
			_write(mm, i, k.who[i])
	else:
		_write(mm, body.slot, body)
	mm.visible_instance_count = k.who.size()
	k.mmi.visible = true
	var bm := _blobs.multimesh
	_blob_who.append(body)
	body.blob = _blob_who.size() - 1
	if bm.instance_count < _blob_who.size():
		bm.instance_count = maxi(16, _blob_who.size() * 2)
		for i in _blob_who.size():
			bm.set_instance_transform(i, _blob_at(_blob_who[i].global_transform))
	else:
		bm.set_instance_transform(body.blob, _blob_at(body.global_transform))
	bm.visible_instance_count = _blob_who.size()
	_blobs.visible = true
	body.layers = 0   # its own MultiMesh is not drawn meanwhile
	body.set_notify_transform(true)


func leave(body: PersonBody) -> void:
	var k := _kind(body.type)
	var last: PersonBody = k.who.pop_back()
	if last != body:
		k.who[body.slot] = last
		last.slot = body.slot
		_write(k.mmi.multimesh, last.slot, last)
	k.mmi.multimesh.visible_instance_count = k.who.size()
	k.mmi.visible = not k.who.is_empty()
	body.slot = -1
	last = _blob_who.pop_back()
	if last != body:
		_blob_who[body.blob] = last
		last.blob = body.blob
		_blobs.multimesh.set_instance_transform(last.blob, _blob_at(last.global_transform))
	_blobs.multimesh.visible_instance_count = _blob_who.size()
	_blobs.visible = not _blob_who.is_empty()
	body.blob = -1
	# Its transform notification stays on: the engine moves a visual
	# instance's own picture only on that notification. Turned off here (until
	# 2026-12-15), a body that left as the camera looked away stayed drawn
	# where it was, frozen mid-step, while its walker walked on: a figure that
	# nothing answered a click on (Matt's "frozen park ranger").
	body.multimesh.set_instance_custom_data(0, body.custom)
	body.layers = 1


func moved(body: PersonBody) -> void:
	moves += 1
	var xf := body.global_transform
	(_kinds[body.type] as Kind).mmi.multimesh.set_instance_transform(body.slot, xf)
	_blobs.multimesh.set_instance_transform(body.blob, _blob_at(xf))


func posed(body: PersonBody) -> void:
	(_kinds[body.type] as Kind).mmi.multimesh.set_instance_custom_data(body.slot, body.custom)


func _write(mm: MultiMesh, i: int, body: PersonBody) -> void:
	mm.set_instance_transform(i, body.global_transform)
	mm.set_instance_color(i, Color.WHITE)
	mm.set_instance_custom_data(i, body.custom)


static func _blob_at(xf: Transform3D) -> Transform3D:
	var r := BLOB * xf.basis.x.length()
	return Transform3D(Basis.from_scale(Vector3(r, 1.0, r)), xf.origin + Vector3(0, 0.05, 0))


## How many bodies are drawn here, for tests and --rendercount.
func count() -> int:
	return _blob_who.size()
