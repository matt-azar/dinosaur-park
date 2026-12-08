extends Node
## godot --headless tools/environment/check_interiors.tscn
## Cast through the actual opaque surfaces from the passenger's eye. The same
## test catches an opaque shell, a seat at eye height or an obstructed window.

func clear_directions(model: ArrayMesh, eye: Vector3, directions: Array[Vector3]) -> int:
	var solids: Array[TriangleMesh] = []
	for surface in model.get_surface_count():
		var material := model.surface_get_material(surface) as ShaderMaterial
		if material != null and material.shader == preload("res://shaders/park_glazing.gdshader"):
			continue
		var arrays := model.surface_get_arrays(surface)
		var triangles := PackedVector3Array()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_INDEX] != null:
			for i in arrays[Mesh.ARRAY_INDEX]:
				triangles.append(vertices[i])
		else:
			triangles = vertices
		var collider := TriangleMesh.new()
		collider.create_from_faces(triangles)
		solids.append(collider)
	var count := 0
	for dir in directions:
		var blocked := false
		for solid in solids:
			if not solid.intersect_segment(eye, eye + dir.normalized() * 12.0).is_empty():
				blocked = true
				break
		if not blocked:
			count += 1
	return count


## Free look keeps its angle relative to the vehicle while it turns and banks.
func follows_passenger_seat() -> bool:
	var player := Player.new()
	var rig := CameraRig.new()
	var bus := Vehicle.new()
	process_mode = Node.PROCESS_MODE_DISABLED
	add_child(rig)
	add_child(player)
	add_child(bus)
	bus.kind = "bus"
	bus._body = MeshInstance3D.new()
	bus.add_child(bus._body)
	player.rig = rig
	rig.player = player
	rig.mode = "first"
	bus.rotation.y = 2.9
	player.board_bus(bus)
	rig._walk_process()
	var ahead := -rig.camera.global_basis.z
	var forward := bus.global_basis.z
	if ahead.dot(forward) < 0.99:
		return false
	rig.yaw += 0.8
	rig._walk_process()
	var local_look := bus.global_basis.inverse() * -rig.camera.global_basis.z
	bus.position = Vector3(14.0, 1.2, -7.0)
	bus.rotation.y = -2.9
	bus._body.rotation = Vector3(0.13, 0.0, -0.06)
	rig._walk_process()
	return rig.camera.position.is_equal_approx(bus._body.to_global(RideModels.SHUTTLE_EYE)) \
		and local_look.is_equal_approx(bus.global_basis.inverse() * -rig.camera.global_basis.z)


func _ready() -> void:
	var panorama: Array[Vector3] = []
	for i in 36:
		# Several rays fall on framing. Most of the horizon should be clear.
		panorama.append(Vector3.BACK.rotated(Vector3.UP, i * TAU / 36))
	var vehicle_views: Array[Vector3] = [Vector3.BACK, Vector3.LEFT, Vector3(-1, -0.15, 0.2), Vector3(0.16, 0, 1)]
	var outward: Array[Vector3] = [Vector3.BACK, Vector3.LEFT, Vector3(0, -1, 1), Vector3(-1, -0.6, 0.2)]
	Balloon._build_meshes()
	var results := {
		"dome panorama": [clear_directions(RideModels.dome(), Vector3.UP * float(Game.BUILDINGS.dome_entrance.view.height), panorama), 28],
		"tower panorama": [clear_directions(RideModels.deck(true), Vector3.UP * float(Game.BUILDINGS.viewing_tower.view.height), panorama), 28],
		"platform panorama": [clear_directions(RideModels.deck(false), RideModels.PLATFORM_EYE, panorama), 28],
		"safari windshield and side": [clear_directions(RideModels.vehicle(false), RideModels.SAFARI_EYE, vehicle_views), 4],
		"shuttle windshield and side": [clear_directions(RideModels.vehicle(true), RideModels.SHUTTLE_EYE, vehicle_views), 4],
		"basket horizon and ground": [clear_directions(Balloon._mesh, Balloon.PASSENGER_EYE, outward), 4],
	}
	var ok := follows_passenger_seat()
	print("moving passenger seat and free look: ", ok)
	for label in results:
		var result: Array = results[label]
		print("%s: %d clear, need %d" % [label, result[0], result[1]])
		ok = ok and result[0] >= result[1]
	print("INTERIORS ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
