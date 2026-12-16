extends RefCounted
## One identity node and one mesh. Write the arrays directly so glTF readers
## see the game's exact UV2 and RGBA (including joint pivots in alpha).

const FLOAT := 5126
const UNSIGNED_INT := 5125
const ARRAY_BUFFER := 34962
const ELEMENT_ARRAY_BUFFER := 34963

var _bytes := PackedByteArray()
var _views: Array[Dictionary] = []
var _accessors: Array[Dictionary] = []
var _primitives: Array[Dictionary] = []
var _materials: Array[Dictionary] = []
var _images: Array[Dictionary] = []
var _textures: Array[Dictionary] = []
var _samplers: Array[Dictionary] = []


func _accessor(data: PackedByteArray, count: int, shape: String) -> int:
	var indices := shape == "SCALAR"
	var index := _accessors.size()
	_views.append({"buffer": 0, "byteOffset": _bytes.size(), "byteLength": data.size(),
		"target": ELEMENT_ARRAY_BUFFER if indices else ARRAY_BUFFER})
	_bytes.append_array(data)
	_accessors.append({"bufferView": index, "componentType": UNSIGNED_INT if indices else FLOAT,
		"count": count, "type": shape})
	return index


func _texture(uri: String, repeat: bool) -> int:
	var wrap := 10497 if repeat else 33071  # REPEAT, CLAMP_TO_EDGE
	var sampler := {"wrapS": wrap, "wrapT": wrap}
	if not _samplers.has(sampler):
		_samplers.append(sampler)
	var image := {"uri": uri}
	if not _images.has(image):
		_images.append(image)
	var texture := {"source": _images.find(image), "sampler": _samplers.find(sampler)}
	if not _textures.has(texture):
		_textures.append(texture)
	return _textures.find(texture)


func add_surface(arrays: Array, material: Dictionary, uri := "", repeat := false) -> bool:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var count := vertices.size()
	if count < 3 or normals.size() != count or uv.size() != count:
		printerr("Incomplete position, normal or UV array")
		return false
	var low := vertices[0]
	var high := low
	for i in count:
		if not vertices[i].is_finite() or not normals[i].is_normalized() or not uv[i].is_finite():
			printerr("Invalid position, normal or UV at vertex ", i)
			return false
		low = low.min(vertices[i])
		high = high.max(vertices[i])
	var pos := _accessor(vertices.to_byte_array(), count, "VEC3")
	_accessors[pos]["min"] = [low.x, low.y, low.z]
	_accessors[pos]["max"] = [high.x, high.y, high.z]
	var attributes := {
		"POSITION": pos,
		"NORMAL": _accessor(normals.to_byte_array(), count, "VEC3"),
		"TEXCOORD_0": _accessor(uv.to_byte_array(), count, "VEC2"),
	}
	if arrays[Mesh.ARRAY_TEX_UV2] != null:
		var rig: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		if rig.size() != count:
			printerr("Incomplete rig array")
			return false
		for pair in rig:
			if not pair.is_finite():
				printerr("Non-finite UV2 data")
				return false
		attributes["TEXCOORD_1"] = _accessor(rig.to_byte_array(), count, "VEC2")
	if arrays[Mesh.ARRAY_COLOR] != null:
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		if colors.size() != count:
			printerr("Incomplete vertex colors")
			return false
		for color in colors:
			if color != color.clamp():
				printerr("Vertex color out of range")
				return false
		attributes["COLOR_0"] = _accessor(colors.to_byte_array(), count, "VEC4")

	var indices: PackedInt32Array
	if arrays[Mesh.ARRAY_INDEX] == null:
		indices = PackedInt32Array(range(count))
	else:
		indices = arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty() or indices.size() % 3 != 0:
		printerr("Incomplete triangle array")
		return false
	# Godot faces clockwise. glTF faces counterclockwise in the same axes.
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if mini(a, mini(b, c)) < 0 or maxi(a, maxi(b, c)) >= count:
			printerr("Vertex index out of range at triangle ", i / 3)
			return false
		indices[i + 1] = c
		indices[i + 2] = b
	var index := _accessor(indices.to_byte_array(), indices.size(), "SCALAR")
	if not uri.is_empty():
		material.pbrMetallicRoughness.baseColorTexture = {"index": _texture(uri, repeat)}
	_primitives.append({"attributes": attributes, "indices": index, "mode": 4, "material": _materials.size()})
	_materials.append(material)
	return true


func save(path: String) -> bool:
	if _primitives.is_empty():
		printerr("No surfaces for ", path)
		return false
	var doc := {
		"asset": {"version": "2.0", "generator": "Dinosaur Park"},
		"scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}],
		"meshes": [{"name": path.get_file().get_basename(), "primitives": _primitives}],
		"materials": _materials, "accessors": _accessors, "bufferViews": _views,
		"buffers": [{"byteLength": _bytes.size()}],
	}
	if not _images.is_empty():
		doc["images"] = _images
		doc["textures"] = _textures
		doc["samplers"] = _samplers
	var json := JSON.stringify(doc, "", true, true).to_utf8_buffer()
	while json.size() % 4 != 0:
		json.append(32)
	# All accessors are 32-bit, so the BIN chunk needs no padding.
	var glb := "glTF".to_ascii_buffer()
	glb.append_array(PackedInt32Array([2, 28 + json.size() + _bytes.size(), json.size()]).to_byte_array())
	glb.append_array("JSON".to_ascii_buffer())
	glb.append_array(json)
	glb.append_array(PackedInt32Array([_bytes.size()]).to_byte_array())
	glb.append_array("BIN".to_ascii_buffer())
	glb.append(0)
	glb.append_array(_bytes)
	return write_file(path, glb)


static func write_file(path: String, bytes: PackedByteArray) -> bool:
	# A repeated export is safe even if OUTDIR points at existing source art.
	if FileAccess.file_exists(path):
		var old := FileAccess.open(path, FileAccess.READ)
		if old != null and old.get_length() == bytes.size() and old.get_buffer(bytes.size()) == bytes:
			return true
		printerr("Refusing to replace ", path, ". Choose a fresh output directory.")
		return false
	var temp := path + ".part.%d" % OS.get_process_id()
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		printerr("Cannot open ", temp, ": ", error_string(FileAccess.get_open_error()))
		return false
	var ok := not bytes.is_empty() and file.store_buffer(bytes)
	file.flush()
	ok = ok and file.get_error() == OK and file.get_length() == bytes.size()
	file.close()
	if ok and not FileAccess.file_exists(path) and DirAccess.rename_absolute(temp, path) == OK:
		return true
	DirAccess.remove_absolute(temp)
	printerr("Could not write ", path)
	return false
