extends RefCounted
## Bake the game's near fence kit on flat ground. Posts and the ends of
## a gate run are placed separately so neighbors can share a corner.

class GateRun extends ParkMap:
	func ground_y(_x: float, _z: float) -> float:
		return 0.0

	func is_standing_gate(edge: Vector3i) -> bool:
		return edge.x >= 0


static func build() -> Dictionary:
	var visuals := ParkVisuals.new()
	visuals.map = GateRun.new()
	visuals.terrain = Terrain.new()
	visuals.terrain.heights = PackedFloat32Array([0.0])
	for part in 4:
		var mesh := visuals._piece_mesh(part, true)
		var arrays := mesh.surface_get_arrays(0)
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(range(mesh.surface_get_array_len(0)))
		visuals._distant_parts.append(arrays)
	var result := {}
	for high: bool in [false, true]:
		var prefix := "tall_" if high else "basic_"
		var post := MeshBuilder.new()
		visuals._post(post, Vector2i.ZERO, Vector3.ZERO, 0.4 if high else 0.26, not high)
		result[prefix + "post"] = post.commit()
		var panel := _span(visuals, high, false, false)
		result[prefix + "panel"] = panel.commit()
		var frame := _span(visuals, high, true, false)
		result[prefix + "gate_frame"] = frame.commit()
		var first := _span(visuals, high, true, true)
		# _gate adds the end pillar before the lintel and guide rail.
		# Those last two have the same topology for every run length.
		var count := first.verts.size() - frame.verts.size()
		if count <= 0 or count % 3 != 0:
			printerr("Could not isolate ", prefix, "gate end")
			result.clear()
			break
		first.verts.resize(count)
		first.normals.resize(count)
		first.colors.resize(count)
		result[prefix + "gate_end"] = first.commit()
	visuals.terrain.free()
	visuals.map.free()
	visuals.free()
	return result


static func _span(visuals: ParkVisuals, high: bool, gate: bool, first: bool) -> MeshBuilder:
	var edge := Vector3i.ZERO if first else Vector3i(1, 0, 0)
	var ends := visuals.map.edge_vertices(edge)
	var posts := {ends[0]: true, ends[1]: true}
	var a := Vector3.ZERO if first else Vector3.LEFT * Game.CELL * 0.5
	# The viewer supplies the rail height and bends the span along the edge.
	if not gate:
		a.y = -0.58 if high else -0.6
	var b := a + Vector3.RIGHT * Game.CELL
	var mb := MeshBuilder.new()
	if high:
		visuals._high_fence(mb, edge, a, b, 1.0, gate, posts)
	else:
		visuals._basic_fence(mb, edge, a, b, 1.0, gate, posts)
	return mb
