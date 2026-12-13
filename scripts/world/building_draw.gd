class_name BuildingDraw
extends Node3D
## Draws the park's buildings and decorations that are not close to the camera
## (2026-12-12, the performance pass's workstream E). A building near the
## camera is its own node with its full model, as it always was. Further off
## it is one instance in a MultiMesh shared by every building of its model, at
## the model's distant level (`MeshLod.far_copy`: about a fifth of the triangles), so
## a park's far buildings cost a draw call a model and not one each:
##
##   NEAR  nearer than `near_r` (the Model detail setting): the building's own MeshInstance3D, full detail
##   MID   to `mid_r` (as far as the sun's shadows reach): the distant model, casting shadows
##   FAR   to `out_r` (the render distance): the distant model (the far one where a model has it), no shadows
##   OUT   beyond: not drawn
##
## Measured on the showcase, Medium, the benchmark's overview: buildings 179
## draw calls and 567k triangles before, see docs/perf/rendering.md for after.
##
## A Building tells this node when it enters the tree, moves and leaves
## (`add`, `moved`, `remove`). Which level each is at is looked at again only
## when the camera has moved a meter or the settings changed. The building's
## own model is taken out of the picture by its layers (0: no camera and no
## light draws it), not by `visible`, so whatever stands in it (the server at a
## counter) is still drawn while its own range lasts.

enum { NEAR, MID, FAR, OUT }

## A level is left this much further out than it is entered (meters), so a
## building on the line does not flicker between two models.
const SLACK := 4.0
## Full models nearer than this, by the Model detail setting (low .. very high).
const NEAR_R: Array[float] = [30.0, 60.0, 80.0, 110.0]
## The field of view the ranges are given for (CameraRig.FOV); a scope narrows
## it and the near range grows to match.
const BASE_FOV := 60.0

static var current: BuildingDraw = null

var near_r := 60.0
var mid_r := 110.0
var out_r := 340.0

## One model at one level: a MultiMesh and who is in each of its slots.
class Batch:
	var mmi: MultiMeshInstance3D
	var who: Array[int] = []

var _batches := {}                    # the building's full model (ArrayMesh) -> [Batch (MID), Batch (FAR)]
var _who: Array[Building] = []        # by id; null where the id is free
var _free: Array[int] = []
var _center := PackedVector3Array()
var _xf: Array[Transform3D] = []
var _tier := PackedByteArray()
var _slot := PackedInt32Array()
var _eye := Vector3.INF
var _zoom := 1.0
var _dirty := true


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


func _ready() -> void:
	apply_settings()
	# Nothing is drawn headless: every building stays its own node.
	set_process(DisplayServer.get_name() != "headless")


## The ranges from the graphics settings: the full model's by the Model
## detail setting, the shadow-casting level's from how far the sun's shadows
## reach (main._apply_shadows), the last from the render distance.
func apply_settings() -> void:
	near_r = NEAR_R[clampi(Settings.models, 0, 3)]
	mid_r = maxf(near_r, [0.0, 110.0, 170.0, 260.0][clampi(Settings.shadows, 0, 3)])
	out_r = Settings.view_distance() * 0.9
	_dirty = true


# --- Buildings come and go -------------------------------------------------------

## `b` stands in the park (Building._enter_tree, after its setup).
static func add(b: Building) -> void:
	if current != null:
		current._add(b)


## `b` was set down somewhere else (Building.move_to).
static func moved(b: Building) -> void:
	if current != null and b.draw_id >= 0:
		current._moved(b)


## `b` is leaving the park (Building._exit_tree).
static func remove(b: Building) -> void:
	if current != null and b.draw_id >= 0:
		current._remove(b)


func _add(b: Building) -> void:
	if b.draw_id >= 0 or b.get_child_count() == 0 or not b.get_child(0) is MeshInstance3D:
		return
	var id := _who.size()
	if _free.is_empty():
		_who.append(b)
		_center.append(Vector3.ZERO)
		_xf.append(Transform3D())
		_tier.append(NEAR)
		_slot.append(-1)
	else:
		id = _free.pop_back()
		_who[id] = b
		_tier[id] = NEAR
		_slot[id] = -1
	b.draw_id = id
	_place(id)
	_dirty = true
	# Its model's distant copy is made now, while the park loads, and not in
	# the first frame that looks for it: forty models at once were 100 to
	# 200 ms there.
	if is_processing():
		_batch(id, MID)


func _place(id: int) -> void:
	var b := _who[id]
	var mi := b.get_child(0) as MeshInstance3D
	_xf[id] = b.transform * mi.transform
	_center[id] = _xf[id] * mi.mesh.get_aabb().get_center()


func _moved(b: Building) -> void:
	var id := b.draw_id
	_place(id)
	if _tier[id] == MID or _tier[id] == FAR:
		_batch(id, _tier[id]).mmi.multimesh.set_instance_transform(_slot[id], _xf[id])
	_dirty = true


func _remove(b: Building) -> void:
	var id := b.draw_id
	_set_tier(id, NEAR)
	b.draw_id = -1
	_who[id] = null
	_free.append(id)


# --- Which level each is at ------------------------------------------------------

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var zoom := tan(deg_to_rad(cam.fov) * 0.5) / tan(deg_to_rad(BASE_FOV) * 0.5)
	if not _dirty and eye.distance_squared_to(_eye) < 1.0 and is_equal_approx(zoom, _zoom):
		return
	_eye = eye
	_zoom = zoom
	_dirty = false
	# Squared ranges by the level a building is at now: it leaves a level SLACK further out.
	var near_now := near_r / zoom
	var n0 := (near_now + SLACK) * (near_now + SLACK)
	var n1 := near_now * near_now
	var mid_now := maxf(mid_r, near_now)
	var m0 := (mid_now + SLACK) * (mid_now + SLACK)
	var m1 := mid_now * mid_now
	var o0 := (out_r + SLACK) * (out_r + SLACK)
	var o1 := out_r * out_r
	for id in _who.size():
		if _who[id] == null:
			continue
		var d2 := _center[id].distance_squared_to(eye)
		var t := _tier[id]
		var want := OUT
		if d2 < (n0 if t == NEAR else n1):
			want = NEAR
		elif d2 < (m0 if t <= MID else m1):
			want = MID
		elif d2 < (o0 if t <= FAR else o1):
			want = FAR
		if want != t:
			_set_tier(id, want)


func _set_tier(id: int, want: int) -> void:
	var t := _tier[id]
	if t == want:
		return
	if t == MID or t == FAR:
		_leave(id, _batch(id, t))
	_tier[id] = want
	if want == MID or want == FAR:
		_join(id, _batch(id, want))
	var mi := _who[id].get_child(0) as MeshInstance3D
	mi.layers = 1 if want == NEAR else 0


func _batch(id: int, tier: int) -> Batch:
	var model := (_who[id].get_child(0) as MeshInstance3D).mesh as ArrayMesh
	if not _batches.has(model):
		var pair: Array[Batch] = []
		for k in 2:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = MeshLod.far_copy(model)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if k == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Its instances are anywhere in the park: never culled as a whole.
			var big := Game.map_cells * Game.CELL
			mmi.custom_aabb = AABB(Vector3(-40, -30, -40), Vector3(big + 80, 160, big + 80))
			mmi.visible = false
			add_child(mmi)
			var batch := Batch.new()
			batch.mmi = mmi
			pair.append(batch)
		_batches[model] = pair
	return _batches[model][tier - MID]


func _join(id: int, batch: Batch) -> void:
	var mm := batch.mmi.multimesh
	batch.who.append(id)
	_slot[id] = batch.who.size() - 1
	if mm.instance_count < batch.who.size():
		# Growing a MultiMesh clears it: every slot is written again.
		mm.instance_count = maxi(4, batch.who.size() * 2)
		for k in batch.who.size():
			mm.set_instance_transform(k, _xf[batch.who[k]])
	else:
		mm.set_instance_transform(_slot[id], _xf[id])
	mm.visible_instance_count = batch.who.size()
	batch.mmi.visible = true


func _leave(id: int, batch: Batch) -> void:
	var slot := _slot[id]
	var last: int = batch.who.pop_back()
	if last != id:
		batch.who[slot] = last
		_slot[last] = slot
		batch.mmi.multimesh.set_instance_transform(slot, _xf[last])
	_slot[id] = -1
	batch.mmi.multimesh.visible_instance_count = batch.who.size()
	batch.mmi.visible = not batch.who.is_empty()


## How many buildings are at each level (NEAR, MID, FAR, OUT), for tests and --rendercount.
func counts() -> Array[int]:
	var out: Array[int] = [0, 0, 0, 0]
	for id in _who.size():
		if _who[id] != null:
			out[_tier[id]] += 1
	return out
