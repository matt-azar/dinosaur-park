class_name Looks
extends RefCounted
## The game's few shared materials, built once from the shaders in res://shaders.
## Everything vertex-coloured uses world(); trees, ground clutter, terrain and
## water have their own so they can sway, fade or ripple.

static var _cache := {}


static func _mat(name: String) -> ShaderMaterial:
	if not _cache.has(name):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % name)
		_cache[name] = m
	return _cache[name]


static func world() -> ShaderMaterial:
	return _mat("world")


static func tree() -> ShaderMaterial:
	return _mat("tree")


static func grass() -> ShaderMaterial:
	return _mat("grass")


static func terrain() -> ShaderMaterial:
	return _mat("terrain")


static func water() -> ShaderMaterial:
	return _mat("water")


static func birds() -> ShaderMaterial:
	return _mat("birds")


## Unshaded, vertex-coloured and see-through: blob shadows, dust, spray.
static func soft() -> StandardMaterial3D:
	if not _cache.has("soft"):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_cache["soft"] = m
	return _cache["soft"]


## Like soft(), but the per-instance MultiMesh colour tints it (particles).
static func soft_instanced() -> StandardMaterial3D:
	if not _cache.has("soft_i"):
		var m := soft().duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = true
		_cache["soft_i"] = m
	return _cache["soft_i"]
