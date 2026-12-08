class_name InteriorGuests
extends Node3D
## Presentation of the simulated visitors in the one room the player has open.
## Routes and seat reservations are local to that room. Opening it never
## advances guest AI, books a room, changes a price or rolls the game's RNG.

const CELL := 0.4
var room: Interior
var _grid := AStarGrid2D.new()
var _open: Array[Vector2i] = []
var _bodies := {}
var _taken := {}
var _door := Vector2i.ZERO


func setup(interior: Interior) -> void:
	room = interior
	var extent := Vector2i((room.half * 2.0 / CELL).ceil())
	_grid.region = Rect2i(Vector2i.ZERO, extent)
	_grid.cell_size = Vector2.ONE * CELL
	_grid.offset = -room.half + Vector2.ONE * CELL * 0.5
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()
	for z in extent.y:
		for x in extent.x:
			var id := Vector2i(x, z)
			var q := _grid.get_point_position(id)
			if room.can_stand(room.position + Vector3(q.x, 0, q.y)):
				_open.append(id)
			else:
				_grid.set_point_solid(id)

	# Seats behind a tightly spaced table may have a clear approach tile on the
	# wrong side of a wall. Only choose tiles reachable from the entrance.
	if _open.is_empty():
		return
	_door = _nearest(Vector3(0, 0, room.half.y - 0.65))
	var reachable: Array[Vector2i] = [_door]
	var seen := {_door: true}
	var cursor := 0
	while cursor < reachable.size():
		var here := reachable[cursor]
		cursor += 1
		for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var id := here + direction
			if _grid.region.has_point(id) and not seen.has(id) and not _grid.is_point_solid(id):
				reachable.append(id)
				seen[id] = true
	_open = reachable


func _nearest(p: Vector3) -> Vector2i:
	var nearest := Vector2i.ZERO
	var distance := INF
	for id in _open:
		var d := _grid.get_point_position(id).distance_squared_to(Vector2(p.x, p.z))
		if d < distance:
			distance = d
			nearest = id
	return nearest


func _path(q: Vector3) -> Curve3D:
	var path := Curve3D.new()
	if _open.is_empty():
		return path
	for point in _grid.get_point_path(_door, _nearest(q)):
		path.add_point(Vector3(point.x, 0, point.y))
	return path


func _allocate(v: Visitor, use: String) -> void:
	var start := Vector3(0, 0, room.half.y - 0.65)
	var slot := -1
	var pose := "stand"
	var at := Vector3.ZERO
	var facing := PI
	var approach := at
	for i in room.places.size():
		var place := room.places[i]
		if place.service == use and not _taken.has(i):
			slot = i
			pose = place.pose
			at = place.at
			approach = place.approach
			facing = place.yaw
			break
	if slot < 0:
		# Additional room guests take the lift. A restroom is private once
		# through its door. Other overflow customers stand at free aisle spots.
		if use == "room":
			approach = Vector3(3.05, 0, -room.half.y + 0.70)
			pose = "private"
		elif use == "bladder":
			for place in room.places:
				if place.service == "bladder":
					approach = place.approach
					break
			pose = "private"
		else:
			for i in _open.size():
				var index := (v.get_instance_id() % _open.size() + i) % _open.size()
				var q := _grid.get_point_position(_open[index])
				if q.length_squared() < 0.5 or q.distance_to(Vector2(start.x, start.z)) < 1.2:
					continue
				var clear := true
				for other: Dictionary in _bodies.values():
					if Vector2(other.at.x, other.at.z).distance_to(q) < 0.65:
						clear = false
						break
				if clear:
					approach = Vector3(q.x, 0, q.y)
					break
		at = approach
	var path := _path(approach)
	if path.point_count == 0:
		return
	if slot >= 0:
		_taken[slot] = true
	var model := Person.single(v.variant, v.look)
	model.scale = v.body_scale
	add_child(model)
	_bodies[v] = {"walker": model, "posed": null, "pose": pose, "slot": slot, "use": use,
		"at": at, "yaw": facing, "path": path}


func _discard(v: Variant) -> void:
	var item: Dictionary = _bodies[v]
	for key in ["walker", "posed"]:
		var body := item[key] as Node3D
		if body != null:
			body.hide()
			body.queue_free()
	_taken.erase(item.slot)
	_bodies.erase(v)


func _draw_guest(v: Visitor, item: Dictionary) -> void:
	var lead := v.service_leader()
	var duration := maxf(lead.service_duration, 0.01)
	var elapsed := clampf(duration - lead._wait, 0, duration)
	var path: Curve3D = item.path
	var length := path.get_baked_length()
	var travel := clampf(length / 1.65, 0.1, duration * 0.28)
	var progress := clampf(minf(elapsed, lead._wait) / travel, 0, 1)
	var moving := progress < 1.0
	var walker: MultiMeshInstance3D = item.walker
	var at: Vector3 = item.at
	var posed := item.posed as Node3D
	if not moving and item.pose == "sit" and posed == null:
		var mb := MeshBuilder.new()
		Person.bake(mb, Transform3D.IDENTITY, v.variant, v.look, true)
		var seat := MeshInstance3D.new()
		seat.mesh = mb.commit()
		seat.scale = v.body_scale
		seat.position = at + Vector3.UP * (0.46 - 0.89 * v.body_scale.y)
		seat.rotation.y = item.yaw
		add_child(seat)
		item.posed = seat
		posed = seat
	if posed != null:
		posed.visible = not moving
	walker.visible = moving or item.pose not in ["private", "sit"]
	if not walker.visible:
		return
	walker.rotation = Vector3.ZERO
	if moving:
		var dist := length * progress
		walker.position = path.sample_baked(dist)
		var dir := path.sample_baked(minf(length, dist + 0.12)) - path.sample_baked(maxf(0, dist - 0.12))
		if lead._wait < travel:
			dir = -dir
			dist = 2.0 * length - dist
		walker.rotation.y = atan2(dir.x, dir.z)
		Person.set_pose(walker, dist * Gait.cadence(0.75, v.scale_factor), 0.75)
	else:
		walker.position = at
		walker.rotation.y = item.yaw
		if item.pose == "sleep":
			walker.rotation.x = -PI / 2
			walker.position += Vector3(0, 0.75, 0.74 * v.body_scale.y)
		Person.set_pose(walker, 0.0, 0.0)


func _process(_delta: float) -> void:
	if not is_instance_valid(room.building) or room.is_queued_for_deletion():
		return
	for v: Variant in _bodies.keys():
		if not is_instance_valid(v) or v.indoor_service_at(room.building) != _bodies[v].use:
			_discard(v)
	for v in Game.visitors:
		if not _bodies.has(v):
			var use := v.indoor_service_at(room.building)
			if use == "":
				continue
			_allocate(v, use)
		if _bodies.has(v):
			_draw_guest(v, _bodies[v])
