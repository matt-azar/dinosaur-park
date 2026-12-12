class_name HitView
extends MeshInstance3D

## Draws every dinosaur's hit shapes (`DinoModel.hit_shapes`) as wire rings over
## the model, colored by zone, so they can be checked against the animal as it
## moves (`--hitballs`, with `--models=...` or any park). Drawing only.

const ZONES := {
	Rifle.VITAL: Color(1.0, 0.15, 0.15), Rifle.NECK: Color(1.0, 0.6, 0.1),
	Rifle.CHEST: Color(1.0, 1.0, 0.2), Rifle.BODY: Color(0.3, 1.0, 0.3),
	Rifle.TAIL: Color(0.3, 0.6, 1.0), Rifle.LIMB: Color(0.85, 0.4, 1.0),
}

var _im := ImmediateMesh.new()


func _ready() -> void:
	mesh = _im
	top_level = true
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material_override = m
	extra_cull_margin = 16384.0


func _process(_delta: float) -> void:
	_im.clear_surfaces()
	var models: Array = get_tree().get_nodes_in_group("hit_models")
	for d in Game.dinosaurs:
		if is_instance_valid(d) and d.model != null and d.visible:
			models.append(d.model)
	var any := false
	for m: DinoModel in models:
		for ball: Array in m.hit_shapes(true):
			if not any:
				_im.surface_begin(Mesh.PRIMITIVE_LINES)
				any = true
			var shape: Transform3D = ball[3]
			var col: Color = ZONES.get(ball[2], Color.WHITE)
			col.a = 0.7
			# The slice's picture at the middle of the prism.
			var lines: PackedVector2Array = ball[5]
			for i in range(0, lines.size() - 1, 2):
				var p := lines[i]
				var q := lines[i + 1]
				for x: float in [0.0]:
					_line(shape * Vector3(x, p.x, p.y), shape * Vector3(x, q.x, q.y), col)
	if any:
		_im.surface_end()


func _line(a: Vector3, b: Vector3, col: Color) -> void:
	_im.surface_set_color(col)
	_im.surface_add_vertex(a)
	_im.surface_set_color(col)
	_im.surface_add_vertex(b)
