class_name ParkArt
extends RefCounted
## Shared textured meshes. Props on the same atlas also share their material,
## allowing their transformed copies to form one surface in a building or chunk.

## Building models whose key is not a building type.
const BUILDING_ART := ["welcome_center", "maintenance_shop", "maintenance_garage", "ranger_garage", "balloon_kiosk",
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
		if not model.has_meta("batch_lod"):
			# Every model is packed with a distant level (tools/environment/pack.gd),
			# but only some were marked for merging: the rest take theirs from the
			# surface, so a merged or far copy of any model is as cheap as it can be.
			var distant := MeshLod.coarsest(model, 0)
			if not distant.is_empty() and distant.size() < model.surface_get_array_index_len(0):
				model.set_meta("batch_lod", distant)
				model.set_meta("lod_error", MeshLod.coarsest_error(model, 0))
		_meshes[key] = model
	return _meshes[key]
