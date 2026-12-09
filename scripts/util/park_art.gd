class_name ParkArt
extends RefCounted
## Shared textured meshes. Props on the same atlas also share their material,
## allowing their transformed copies to form one surface in a building or chunk.

## Building models whose key is not a building type.
const BUILDING_ART := ["welcome_center", "maintenance_shop", "balloon_kiosk",
	"restaurant_tidewater", "restaurant_orchard", "food_stand_tidewater", "food_stand_orchard"]

static var _meshes := {}
static var _materials := {}

static func mesh(key: String) -> ArrayMesh:
	if not _meshes.has(key):
		var model := load("res://assets/environment/%s.res" % key) as ArrayMesh
		var material := model.surface_get_material(0) as ShaderMaterial
		var texture := material.get_shader_parameter("albedo_tex") as Texture2D
		var finish := Game.BUILDINGS.has(key) or key in BUILDING_ART
		var material_key := [texture, finish]
		if _materials.has(material_key):
			model.surface_set_material(0, _materials[material_key])
		else:
			material = material.duplicate() as ShaderMaterial
			material.set_shader_parameter("noise_tex", Tex.clouds())
			material.set_shader_parameter("park_finish", 1.0 if finish else 0.0)
			model.surface_set_material(0, material)
			_materials[material_key] = material
		_meshes[key] = model
	return _meshes[key]
