class_name BuildingDraw
extends Node3D
## Draws the park's buildings and decorations that are not close to the camera
## (2026-12-12, the performance pass's workstream E). A building near the
## camera is its own node with its full model, as it always was. Further off
## it is drawn at its model's distant level (`MeshLod.far_copy`: about a fifth
## of the triangles), and not by itself:
##
##   NEAR  nearer than `near_r` (the Model detail setting): the building's own MeshInstance3D, full detail
##   MID   to `mid_r` (as far as the sun's shadows reach)
##   FAR   to `out_r` (the render distance)
##   OUT   beyond
##
## **Merged blocks** (2026-12-13). The distant levels of every building in a
## block of `BLOCK` cells are one mesh of two surfaces: the imported models
## (their textures the layers of one array, `LayerStack`, shader
## `building_far`) and the plain vertex-colored parts (`world_far`). So the
## far buildings of a view are two draw calls a block, the engine leaves out
## blocks the camera does not see, and a building costs no script time while
## it stays far. Each vertex carries its building's slot in the block, and a
## building that is NEAR is left out of the block by a bit in the materials'
## `hidden` (shaders/far_hide.gdshaderinc), with no change to the mesh. A
## block is made again a frame after a building in it is added, moved or
## removed. Until then that building is its own node at any distance.
##
## A model with a surface of some other material (glass) is not merged: its
## buildings are instances in a MultiMesh a model as before (`Batch`), with
## shadows at MID and without at FAR.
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

## Cells a side of a merged block (128 m).
const BLOCK := 64
## Buildings one merged mesh holds: the bits of `hidden` in far_hide.gdshaderinc.
const HOLDS := 256
## Pixels a side of a model's texture in the merged meshes, by the Model
## detail setting. On Low the far level starts at 30 m but the picture is
## drawn at three quarters of its size.
const LAYER_PX: Array[int] = [256, 512, 512, 512]

static var current: BuildingDraw = null

var near_r := 60.0
var mid_r := 110.0
var out_r := 340.0

## One model at one level: a MultiMesh and who is in each of its slots.
class Batch:
	var mmi: MultiMeshInstance3D
	var who: Array[int] = []
	var stale := false                # its box is to be measured again


## What a model adds to a merged mesh: its distant level in the model's own
## space, the imported surfaces as one with an index list and the plain ones
## as one without.
class Part:
	var ok := true                    # false: a surface of some other material, not merged
	var av := PackedVector3Array()
	var an := PackedVector3Array()
	var auv := PackedVector2Array()
	var auv2 := PackedVector2Array()  # (layer of the texture, park finish)
	var acol := PackedColorArray()
	var aidx := PackedInt32Array()
	var pv := PackedVector3Array()
	var pn := PackedVector3Array()
	var puv := PackedVector2Array()
	var pcol := PackedColorArray()
	var parch := PackedFloat32Array() # 1 where the part is of `Looks.architecture()`, 2 of `Looks.interior()`


## The merged mesh of a block.
class Block:
	var ids: Array[int] = []          # the building in each slot (-1: free)
	var free: Array[int] = []
	var count := 0
	var mi: MeshInstance3D
	var art: ShaderMaterial
	var plain: ShaderMaterial
	var hidden := PackedInt32Array()  # a bit a slot: not drawn from the mesh
	var stale := false                # the mesh is to be made again
	var bits := false                 # `hidden` is to be handed to the materials
	var box := AABB()

var _batches := {}                    # the building's full model (ArrayMesh) -> [Batch (MID), Batch (FAR)]
var _parts := {}                      # the building's full model -> Part
var _blocks := {}                     # Vector2i (block) -> Array[Block], HOLDS buildings each
var _stale: Array[Block] = []
var _stack := LayerStack.new()
var _kernel: Object = Native.make("DrawKernel", 1)
var _art_base: ShaderMaterial
var _plain_base: ShaderMaterial
var _block: Array[Block] = []         # by id: the block it is merged into (null: a Batch)
var _inmesh := PackedByteArray()      # by id: 1 once the block's mesh holds it where it stands
var _box: Array[AABB] = []            # by id: its model's box in the world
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
	_stack.resize(LAYER_PX[clampi(Settings.models, 0, 3)])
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
		_block.append(null)
		_inmesh.append(0)
		_box.append(AABB())
	else:
		id = _free.pop_back()
		_who[id] = b
		_tier[id] = NEAR
		_slot[id] = -1
		_block[id] = null
		_inmesh[id] = 0
	b.draw_id = id
	_place(id)
	_dirty = true
	# Its model's distant copy and its texture's layer are made now, while
	# the park loads, and not in the first frame that looks for them: forty
	# models at once were 100 to 200 ms there. Headless nothing is drawn.
	if is_processing() and _part(_model(id)).ok:
		_enter_block(id)


func _model(id: int) -> ArrayMesh:
	return (_who[id].get_child(0) as MeshInstance3D).mesh as ArrayMesh


func _place(id: int) -> void:
	var b := _who[id]
	var mi := b.get_child(0) as MeshInstance3D
	_xf[id] = b.transform * mi.transform
	_box[id] = _xf[id] * mi.mesh.get_aabb()
	_center[id] = _box[id].get_center()


func _moved(b: Building) -> void:
	var id := b.draw_id
	if _block[id] != null:
		_leave_block(id)
		_place(id)
		_enter_block(id)
		_show(id)
	else:
		_place(id)
		if _tier[id] == MID or _tier[id] == FAR:
			var batch := _batch(id, _tier[id])
			batch.mmi.multimesh.set_instance_transform(_slot[id], _xf[id])
			batch.stale = true
	_dirty = true


func _remove(b: Building) -> void:
	var id := b.draw_id
	if _block[id] != null:
		_leave_block(id)
		(b.get_child(0) as MeshInstance3D).layers = 1
	else:
		_set_tier(id, NEAR)
	b.draw_id = -1
	_who[id] = null
	_free.append(id)
	_dirty = true


# --- Merged blocks ---------------------------------------------------------------

## What `model` adds to a block's mesh, made once a model.
func _part(model: ArrayMesh) -> Part:
	if _parts.has(model):
		return _parts[model]
	var part := Part.new()
	_parts[model] = part
	if _art_base == null:
		_art_base = ShaderMaterial.new()
		_art_base.shader = load("res://shaders/building_far.gdshader")
		_art_base.set_shader_parameter("albedo_tex", _stack.texture)
		_art_base.set_shader_parameter("noise_tex", Tex.clouds())
		_plain_base = ShaderMaterial.new()
		_plain_base.shader = load("res://shaders/world_far.gdshader")
		_plain_base.set_shader_parameter("surface_tex", Tex.surface())
		_plain_base.set_shader_parameter("noise_tex", Tex.clouds())
	var art_shader: Shader = load("res://shaders/environment_art.gdshader")
	var far := MeshLod.far_copy(model)
	for s in far.get_surface_count():
		var material := far.surface_get_material(s)
		var arrays := far.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_NORMAL] == null:
			part.ok = false
		elif (material == Looks.world() or material == Looks.architecture() or material == Looks.interior()) and arrays[Mesh.ARRAY_INDEX] == null and arrays[Mesh.ARRAY_COLOR] != null:
			# (Looks.interior(): the viewing platform, tower and dome entrance.
			# Its colors and ambient are brighter, so its parts say so: 2.)
			var arch := PackedFloat32Array()
			arch.resize(verts.size())
			arch.fill(1.0 if material == Looks.architecture() else (2.0 if material == Looks.interior() else 0.0))
			part.parch.append_array(arch)
			part.pv.append_array(verts)
			part.pn.append_array(arrays[Mesh.ARRAY_NORMAL])
			part.pcol.append_array(arrays[Mesh.ARRAY_COLOR])
			if arrays[Mesh.ARRAY_TEX_UV] != null:
				part.puv.append_array(arrays[Mesh.ARRAY_TEX_UV])
			part.puv.resize(part.pv.size())
		elif material is ShaderMaterial and (material as ShaderMaterial).shader == art_shader and arrays[Mesh.ARRAY_INDEX] != null and arrays[Mesh.ARRAY_TEX_UV] != null:
			var mat := material as ShaderMaterial
			var base := part.av.size()
			part.av.append_array(verts)
			part.an.append_array(arrays[Mesh.ARRAY_NORMAL])
			part.auv.append_array(arrays[Mesh.ARRAY_TEX_UV])
			var uv2 := PackedVector2Array()
			uv2.resize(verts.size())
			uv2.fill(Vector2(_stack.layer(mat.get_shader_parameter("albedo_tex")), float(mat.get_shader_parameter("park_finish"))))
			part.auv2.append_array(uv2)
			if arrays[Mesh.ARRAY_COLOR] != null:
				part.acol.append_array(arrays[Mesh.ARRAY_COLOR])
			else:
				var white := PackedColorArray()
				white.resize(verts.size())
				white.fill(Color.WHITE)
				part.acol.append_array(white)
			part.aidx.append_array(_kernel.offset(arrays[Mesh.ARRAY_INDEX], base))
		else:
			part.ok = false
		if not part.ok:
			break
	return part


func _enter_block(id: int) -> void:
	var size := BLOCK * Game.CELL
	var key := Vector2i(floori(_center[id].x / size), floori(_center[id].z / size))
	if not _blocks.has(key):
		var none: Array[Block] = []
		_blocks[key] = none
	var block: Block = null
	for b: Block in _blocks[key]:
		if b.count < HOLDS:
			block = b
			break
	if block == null:
		block = Block.new()
		block.hidden.resize(HOLDS / 32)
		block.art = _art_base.duplicate() as ShaderMaterial
		block.plain = _plain_base.duplicate() as ShaderMaterial
		block.mi = MeshInstance3D.new()
		block.mi.visible = false
		add_child(block.mi)
		_blocks[key].append(block)
	var slot := block.ids.size()
	if block.free.is_empty():
		block.ids.append(id)
	else:
		slot = block.free.pop_back()
		block.ids[slot] = id
	block.count += 1
	_block[id] = block
	_slot[id] = slot
	_inmesh[id] = 0
	_hide(block, slot, true)
	_ask(block)


func _leave_block(id: int) -> void:
	var block := _block[id]
	var slot := _slot[id]
	block.ids[slot] = -1
	block.free.append(slot)
	block.count -= 1
	# What the mesh still holds of it is not drawn from now on.
	_hide(block, slot, true)
	_ask(block)
	_block[id] = null
	_slot[id] = -1
	_inmesh[id] = 0


func _ask(block: Block) -> void:
	if not block.stale:
		block.stale = true
		_stale.append(block)


func _hide(block: Block, slot: int, yes: bool) -> void:
	var word := block.hidden[slot >> 5]
	var bit := 1 << (slot & 31)
	var now := (word | bit) if yes else (word & ~bit)
	if now != word:
		block.hidden[slot >> 5] = now
		block.bits = true


## Building `id` of a block is drawn by its own node while it is near, and
## while the block's mesh does not hold it yet. Otherwise from the mesh.
func _show(id: int) -> void:
	var own := _tier[id] == NEAR or _inmesh[id] == 0
	(_who[id].get_child(0) as MeshInstance3D).layers = 1 if own else 0
	_hide(_block[id], _slot[id], own)


## The block's mesh from the buildings in it now.
func _remake(block: Block) -> void:
	block.stale = false
	var av := PackedVector3Array()
	var an := PackedVector3Array()
	var auv := PackedVector2Array()
	var auv2 := PackedVector2Array()
	var acol := PackedColorArray()
	var aslot := PackedFloat32Array()
	var aidx := PackedInt32Array()
	var pv := PackedVector3Array()
	var pn := PackedVector3Array()
	var puv := PackedVector2Array()
	var pcol := PackedColorArray()
	var pslot := PackedVector2Array()
	var parch := PackedFloat32Array()
	var slots := PackedFloat32Array()
	for slot in block.ids.size():
		var id := block.ids[slot]
		if id < 0:
			continue
		var part: Part = _parts[_model(id)]
		var xf := _xf[id]
		# Buildings are turned and set down, never stretched: normals turn with them.
		var turn := Transform3D(xf.basis, Vector3.ZERO)
		if not part.av.is_empty():
			aidx.append_array(_kernel.offset(part.aidx, av.size()))
			av.append_array(xf * part.av)
			an.append_array(turn * part.an)
			auv.append_array(part.auv)
			auv2.append_array(part.auv2)
			acol.append_array(part.acol)
			slots.resize(part.av.size())
			slots.fill(slot)
			aslot.append_array(slots)
		if not part.pv.is_empty():
			pv.append_array(xf * part.pv)
			pn.append_array(turn * part.pn)
			puv.append_array(part.puv)
			pcol.append_array(part.pcol)
			var pairs := PackedVector2Array()
			pairs.resize(part.pv.size())
			pairs.fill(Vector2(slot, 0.0))
			pslot.append_array(pairs)
			parch.append_array(part.parch)
		_inmesh[id] = 1
	var mesh := ArrayMesh.new()
	var flags := Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if not av.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = av
		arrays[Mesh.ARRAY_NORMAL] = an
		arrays[Mesh.ARRAY_TEX_UV] = auv
		arrays[Mesh.ARRAY_TEX_UV2] = auv2
		arrays[Mesh.ARRAY_COLOR] = acol
		arrays[Mesh.ARRAY_CUSTOM0] = aslot
		arrays[Mesh.ARRAY_INDEX] = aidx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		mesh.surface_set_material(mesh.get_surface_count() - 1, block.art)
	if not pv.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pv
		arrays[Mesh.ARRAY_NORMAL] = pn
		arrays[Mesh.ARRAY_TEX_UV] = puv
		arrays[Mesh.ARRAY_COLOR] = pcol
		# Two numbers a vertex: its building's slot and which of the plain
		# materials it is of (0 world, 1 architecture, 2 interior).
		var custom := pslot.to_byte_array().to_float32_array()
		for i in parch.size():
			if parch[i] > 0.5:
				custom[i * 2 + 1] = parch[i]
		arrays[Mesh.ARRAY_CUSTOM0] = custom
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		mesh.surface_set_material(mesh.get_surface_count() - 1, block.plain)
	block.mi.mesh = mesh if mesh.get_surface_count() > 0 else null
	block.box = mesh.get_aabb()
	# A free slot's bit stays set, so a bit that was left over hides nothing.
	for slot in block.ids.size():
		if block.ids[slot] >= 0:
			_show(block.ids[slot])


# --- Which level each is at ------------------------------------------------------

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# One block's mesh a frame (2 to 4 ms for the largest of the showcase).
	if not _stale.is_empty():
		_remake(_stale.pop_back())
		_dirty = true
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
	# A block is drawn while any of it is within the render distance, and
	# casts shadows while any of it is within their reach.
	for key: Vector2i in _blocks:
		for block: Block in _blocks[key]:
			if block.mi.mesh == null:
				block.mi.visible = false
				continue
			var d2 := _gap2(block.box, eye)
			block.mi.visible = d2 < (o0 if block.mi.visible else o1)
			var casts := block.mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			block.mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if d2 < (m0 if casts else m1) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if block.bits:
				block.bits = false
				block.art.set_shader_parameter("hidden", block.hidden)
				block.plain.set_shader_parameter("hidden", block.hidden)
	for model: ArrayMesh in _batches:
		for batch: Batch in _batches[model]:
			if batch.stale:
				batch.stale = false
				_fit(batch)


## The squared distance from `p` to the nearest point of `box`.
static func _gap2(box: AABB, p: Vector3) -> float:
	return p.distance_squared_to(p.clamp(box.position, box.end))


func _set_tier(id: int, want: int) -> void:
	var t := _tier[id]
	if t == want:
		return
	if _block[id] != null:
		_tier[id] = want
		_show(id)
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
	batch.stale = true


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
	batch.stale = true


## The batch's box around the buildings in it, so the engine leaves it out
## when none of them is in view.
func _fit(batch: Batch) -> void:
	if batch.who.is_empty():
		return
	var box := _box[batch.who[0]]
	for id in batch.who:
		box = box.merge(_box[id])
	batch.mmi.custom_aabb = box


## How many buildings are at each level (NEAR, MID, FAR, OUT), for tests and --rendercount.
func counts() -> Array[int]:
	var out: Array[int] = [0, 0, 0, 0]
	for id in _who.size():
		if _who[id] != null:
			out[_tier[id]] += 1
	return out


## Merged blocks with a mesh, those drawn now, and the buildings in them, for --rendercount.
func block_counts() -> Array[int]:
	var out: Array[int] = [0, 0, 0]
	for key: Vector2i in _blocks:
		for block: Block in _blocks[key]:
			if block.mi.mesh != null:
				out[0] += 1
				out[1] += int(block.mi.visible)
				out[2] += block.count
	return out
