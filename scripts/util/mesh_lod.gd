class_name MeshLod
extends RefCounted
## The distant level of a model as a mesh of its own (2026-12-12): what
## BuildingDraw and the fences draw far from the camera. No autoloads are used
## here, so tool scripts can load it.

static var _far_meshes := {}          # full model -> its distant copy
static var _kernel: Object = null

## A copy of `model` at its distant level: each surface's coarsest index list
## (the level `tools/environment/pack.gd` and `MeshBuilder.commit` store with
## the surface) and only the vertices it uses, with the same materials. A
## surface without one (the plain, vertex-colored parts) is copied as it is.
static func far_copy(model: ArrayMesh) -> ArrayMesh:
	if _far_meshes.has(model):
		return _far_meshes[model]
	var out := ArrayMesh.new()
	for s in model.get_surface_count():
		var arrays := model.surface_get_arrays(s)
		var index: PackedInt32Array = coarsest(model, s)
		if not index.is_empty() and arrays[Mesh.ARRAY_INDEX] != null and index.size() < (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size():
			arrays = compact(arrays, index)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, model.surface_get_material(s))
	_far_meshes[model] = out
	return out


## The coarsest level of detail stored with surface `s` ({}: none): its
## `edge_length` (the error it was made to) and `index_data`.
static func coarsest_lod(model: ArrayMesh, s: int) -> Dictionary:
	var data: Dictionary = RenderingServer.mesh_get_surface(model.get_rid(), s)
	var best := {}
	for l: Dictionary in data.get("lods", []):
		if best.is_empty() or float(l["edge_length"]) > float(best["edge_length"]):
			best = l
	return best


static func coarsest_error(model: ArrayMesh, s: int) -> float:
	return float(coarsest_lod(model, s).get("edge_length", 0.0))


## Its triangles' indices (empty: none).
static func coarsest(model: ArrayMesh, s: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var best := coarsest_lod(model, s)
	if best.is_empty():
		return out
	var bytes: PackedByteArray = best["index_data"]
	if model.surface_get_array_len(s) > 65535:
		return bytes.to_int32_array()
	if _kernel == null:
		_kernel = Native.make("DrawKernel", 1)
	return _kernel.widen(bytes)


## Surface arrays cut down to the triangles of `index` and the vertices they use.
static func compact(arrays: Array, index: PackedInt32Array) -> Array:
	var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var remap := PackedInt32Array()
	remap.resize(count)
	remap.fill(-1)
	var order := PackedInt32Array()
	var new_index := PackedInt32Array()
	new_index.resize(index.size())
	for i in index.size():
		var v := index[i]
		var at := remap[v]
		if at < 0:
			at = order.size()
			remap[v] = at
			order.append(v)
		new_index[i] = at
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for k: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		var src: Variant = arrays[k]
		if src == null:
			continue
		if src is PackedVector3Array:
			var a := PackedVector3Array()
			a.resize(order.size())
			for i in order.size():
				a[i] = src[order[i]]
			out[k] = a
		elif src is PackedVector2Array:
			var a := PackedVector2Array()
			a.resize(order.size())
			for i in order.size():
				a[i] = src[order[i]]
			out[k] = a
		elif src is PackedColorArray:
			var a := PackedColorArray()
			a.resize(order.size())
			for i in order.size():
				a[i] = src[order[i]]
			out[k] = a
		elif src is PackedFloat32Array:
			# Tangents: four floats a vertex.
			var a := PackedFloat32Array()
			a.resize(order.size() * 4)
			for i in order.size():
				for j in 4:
					a[i * 4 + j] = src[order[i] * 4 + j]
			out[k] = a
	out[Mesh.ARRAY_INDEX] = new_index
	return out
