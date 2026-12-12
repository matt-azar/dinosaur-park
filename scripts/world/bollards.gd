class_name Bollards
extends Node3D
## "Employees only" bollards on paths (Matt, 2026-12-12: "useful for the
## employee lodging village and sections of the park that you want to reserve
## for staff and operations buildings"). The map keeps which path cells have
## them (`ParkMap.bollard`): guests' graph leaves those cells out, staff's
## (`ParkMap.staff_graph`) keeps them. This node only draws them: two posts a
## cell in a line across the path, all in one MultiMesh, redrawn when a bollard
## goes up or down or the map changes. See docs/concepts/map.md, Bollards.

## Price of one cell's bollards.
const COST := 150
## The fal model (tools/environment/bollard.py); a plain post if it is missing.
const MODEL := "res://assets/environment/bollard.res"
## Posts a cell, and how far apart along the line (a cell is 2 m).
const SPACING := 1.0
## The model is 0.95 m tall: drawn a little larger, 1.1 m.
const SCALE := 1.15

var _mm: MultiMesh
var _version := -1
var _changes := -1
var _dirty := true   # the ground moved
var _wait := 0.0


func _ready() -> void:
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.mesh = post_mesh()
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _mm
	add_child(mi)


static func post_mesh() -> Mesh:
	if ResourceLoader.exists(MODEL):
		var mesh := load(MODEL) as ArrayMesh
		# The sage green came out pale and read as white in the sun.
		(mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("shade", 0.78)
		return mesh
	var m := CylinderMesh.new()
	m.top_radius = 0.1
	m.bottom_radius = 0.11
	m.height = 0.95
	m.radial_segments = 10
	m.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.72, 0.2)
	m.material = mat
	return m


func _process(delta: float) -> void:
	var map := Game.map
	if map == null:
		return
	_wait -= delta
	if not Game.terrain.heights_changed.is_connected(_on_heights):
		Game.terrain.heights_changed.connect(_on_heights)
	if map.bollard_version == _version and (_wait > 0.0 or (map.changes == _changes and not _dirty)):
		return
	_wait = 0.5
	_version = map.bollard_version
	_changes = map.changes
	_dirty = false
	_redraw()


func _on_heights(_rect: Rect2i) -> void:
	_dirty = true


func _redraw() -> void:
	var map := Game.map
	var cells := map.bollard_cells()
	_mm.instance_count = cells.size() * 2
	var k := 0
	for c in cells:
		# The line runs along the bollards beside it, else across the path.
		var along_x: bool
		if map.has_bollard(c + Vector2i(1, 0)) or map.has_bollard(c - Vector2i(1, 0)):
			along_x = true
		elif map.has_bollard(c + Vector2i(0, 1)) or map.has_bollard(c - Vector2i(0, 1)):
			along_x = false
		else:
			var px := int(map.is_staff_cell(c + Vector2i(1, 0))) + int(map.is_staff_cell(c - Vector2i(1, 0)))
			var pz := int(map.is_staff_cell(c + Vector2i(0, 1))) + int(map.is_staff_cell(c - Vector2i(0, 1)))
			along_x = pz > px   # the path runs north-south: the line goes east-west
		var mid := map.cell_center(c)
		var step := Vector3(SPACING * 0.5, 0, 0) if along_x else Vector3(0, 0, SPACING * 0.5)
		for side in [-1.0, 1.0]:
			var p: Vector3 = mid + step * float(side)
			p.y = map.ground_y(p.x, p.z) - 0.02
			var yaw := (0.0 if along_x else PI * 0.5) + float(hash(c * 3 + Vector2i(int(side), 0)) % 100) * 0.002
			_mm.set_instance_transform(k, Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * SCALE), p))
			k += 1
