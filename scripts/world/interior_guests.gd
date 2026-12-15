class_name InteriorGuests
extends Node3D
## The visitors using the one room the player has open, as figures.
##
## A figure stands for a real visitor who is being served here (it appears only
## when `Visitor.indoor_service_at` says so), but it keeps its own, calm pace:
## it walks in at walking speed in real time, takes one free seat or place and
## keeps it for a sensible while (`DWELL`), then walks out by the door. The
## simulated visit is much shorter than that (a meal is ten game-seconds, and
## the game may run at four times speed), so tying the figure to it made people
## run in, sit for a moment and run out again. Nothing here feeds back into the
## simulation: no guest AI, booking, price or the game's RNG.

const CELL := 0.4
const WALK := 1.2             # meters a second, real time
## Real seconds a figure stays at its place at least: [shortest, longest].
const DWELL := {"meal": [50.0, 85.0], "hunger": [9.0, 15.0], "thirst": [7.0, 11.0],
	"rest": [30.0, 50.0], "shelter": [8.0, 12.0], "museum": [25.0, 40.0],
	"souvenir": [14.0, 24.0], "first_aid": [20.0, 30.0], "room": [0.0, 0.0], "bladder": [6.0, 10.0]}

var room: Interior
var _grid := AStarGrid2D.new()
var _open: Array[Vector2i] = []
var _bodies := {}             # visitor instance id -> figure
var _taken := {}
var _door := Vector2i.ZERO
var _seeded := false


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


## The figure shown for a visitor ({} if none): `pose`, `use`, `slot`, `stage`
## ("in", "stay", "out").
func figure(v: Visitor) -> Dictionary:
	return _bodies.get(v.get_instance_id(), {})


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


## A number in 0..1 that is this visitor's own. `id` is the park guest number
## (`Visitor._n`), never an instance id (those shift when other objects are
## allocated) and never the game's RNG.
static func _own(id: int, salt: int) -> float:
	return float(absi(hash(Vector2i(id, salt))) % 1000) / 999.0


func _allocate(v: Visitor, use: String, seated_already: bool) -> void:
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
		# Hotel guests go up in the lift, and a restroom is private once through
		# its door. Anyone else waits outside until a place is free: nobody
		# stands about in the aisles.
		if use == "room" and room.lift != Vector3.INF:
			approach = room.lift
		elif use == "bladder":
			var found := false
			for place in room.places:
				if place.service == "bladder":
					approach = place.approach
					found = true
					break
			if not found:
				return
		else:
			return
		pose = "private"
		at = approach
	var path := _path(approach)
	if path.point_count == 0:
		return
	if slot >= 0:
		_taken[slot] = true
	var id := v.get_instance_id()
	var model := Person.single(v.variant, v.look)
	model.scale = v.body_scale
	add_child(model)
	var span: Array = DWELL.get(use, [10.0, 15.0])
	var dwell := lerpf(float(span[0]), float(span[1]), _own(v._n, 1))
	var item := {"walker": model, "posed": null, "pose": pose, "slot": slot, "use": use,
		"at": at, "yaw": facing, "path": path, "length": path.get_baked_length(),
		"stage": "in", "dist": 0.0, "stay": dwell,
		"variant": v.variant, "look": v.look, "scale": v.body_scale, "factor": v.scale_factor}
	if seated_already:
		# Already here when the owner walked in: part of the way through.
		item.stage = "stay"
		item.dist = item.length
		item.stay = dwell * _own(v._n, 2)
	_bodies[id] = item
	_draw_guest(item)


func _discard(id: int) -> void:
	var item: Dictionary = _bodies[id]
	for key in ["walker", "posed"]:
		var body := item[key] as Node3D
		if body != null:
			body.hide()
			body.queue_free()
	_taken.erase(item.slot)
	_bodies.erase(id)


func _draw_guest(item: Dictionary) -> void:
	var moving: bool = item.stage != "stay"
	var walker: MultiMeshInstance3D = item.walker
	var at: Vector3 = item.at
	var posed := item.posed as Node3D
	var size: Vector3 = item.scale
	if not moving and item.pose == "sit" and posed == null:
		var mb := MeshBuilder.new()
		Person.bake(mb, Transform3D.IDENTITY, item.variant, item.look, true)
		var seat := MeshInstance3D.new()
		seat.mesh = mb.commit()
		seat.scale = size
		seat.position = at + Vector3.UP * (0.46 - 0.89 * size.y)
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
		var path: Curve3D = item.path
		var length: float = item.length
		var dist: float = clampf(item.dist, 0.0, length)
		walker.position = path.sample_baked(dist)
		var dir := path.sample_baked(minf(length, dist + 0.12)) - path.sample_baked(maxf(0, dist - 0.12))
		if item.stage == "out":
			dir = -dir
		if dir.length_squared() > 0.000001:
			walker.rotation.y = atan2(dir.x, dir.z)
		var covered: float = dist if item.stage == "in" else 2.0 * length - dist
		Person.set_pose(walker, covered * Gait.cadence(0.75, item.factor), 0.75)
	else:
		walker.position = at
		walker.rotation.y = item.yaw
		if item.pose == "sleep":
			walker.rotation.x = -PI / 2
			walker.position += Vector3(0, 0.75, 0.74 * size.y)
		Person.set_pose(walker, 0.0, 0.0)


func _process(delta: float) -> void:
	if not is_instance_valid(room.building) or room.is_queued_for_deletion():
		return
	var dt := delta if Game.sim_dt(1.0) > 0.0 else 0.0
	var using := {}
	for v in Game.visitors:
		var use := v.indoor_service_at(room.building)
		if use == "":
			continue
		var id := v.get_instance_id()
		using[id] = use
		# Back for something else (a hotel guest down for dinner): a new figure.
		if _bodies.has(id) and _bodies[id].use != use:
			_discard(id)
		if not _bodies.has(id):
			_allocate(v, use, not _seeded)
	_seeded = true
	for id: int in _bodies.keys():
		var item: Dictionary = _bodies[id]
		var here: bool = using.get(id, "") == item.use
		match item.stage:
			"in":
				item.dist += WALK * dt
				if item.dist >= item.length:
					item.dist = item.length
					item.stage = "stay"
			"stay":
				item.stay -= dt
				if item.stay <= 0.0 and not here:
					item.stage = "out"
					_taken.erase(item.slot)
					item.slot = -1
			"out":
				item.dist -= WALK * dt
				if item.dist <= 0.0:
					_discard(id)
					continue
		_draw_guest(item)
