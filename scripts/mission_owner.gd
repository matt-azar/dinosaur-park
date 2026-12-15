class_name MissionOwner
extends Player
## The owner in the Tyrannosaurus mission. Keep the ordinary Player's movement,
## body, kit and bite damage. Only the decisions and the outcome are different.

var _rest := 0.0
var _escape := Vector3.ZERO
var _turn := 0.0


static func create(spawn: Vector2i, control: AnimalControl) -> MissionOwner:
	var at := _hiding_place(spawn)
	if at == ParkMap.NO_CELL:
		return null
	var person := MissionOwner.new()
	# His own view lets him turn independently. Never enter walk mode on
	# this rig or let it read the player's input or take over the viewport.
	person.rig = CameraRig.new()
	person.rig.process_mode = Node.PROCESS_MODE_DISABLED
	person.rig.mode = "third"
	person.rig.force_free = true
	person.add_child(person.rig)
	person.position = Game.map.cell_center(at)
	Game.entities.add_child(person)
	person.rig.camera.current = false
	person._face_rex(control.body as Dinosaur)
	person._set_stance(Stance.CROUCH)
	control.prey = person
	return person


## Prefer a clearing beside trees on the same patch of dry land. Search
## nearer rings only if this island has no usable opening on the outer one.
static func _hiding_place(spawn: Vector2i) -> Vector2i:
	var map := Game.map
	var region := map.region_of(spawn)
	for meters: int in [50, 40, 30, 20, 10]:
		var best := ParkMap.NO_CELL
		var cover := -1.0
		for i in 32:
			var offset := Vector2.from_angle(TAU * i / 32.0) * (float(meters) / Game.CELL)
			var cell := spawn + Vector2i(offset.round())
			if not map.in_bounds(cell) or not map.is_walkable(cell) or map.region_of(cell) != region:
				continue
			var index := map.idx_v(cell)
			if map.tree[index] != 0 or map.rock[index] != 0:
				continue
			var trees := map.tree_fraction(cell, 3)
			if trees > cover:
				cover = trees
				best = cell
		if best != ParkMap.NO_CELL:
			return best
	return ParkMap.NO_CELL


func evade(rex: Dinosaur, dt: float) -> void:
	var gap := position.distance_to(rex.position)
	_rest = maxf(0.0, _rest - dt)
	moving = false
	if gap < 18.0 or (gap < 34.0 and _rest > 0.0):
		_set_stance(Stance.STAND)
		_turn -= dt
		if _turn <= 0.0:
			_escape = _away(rex.position)
			_turn = 0.4
		if _escape != Vector3.ZERO:
			rig.yaw = atan2(_escape.x, _escape.z) + PI
			var forward := Vector2(0, 1)
			move(forward, RUN_SPEED * slope_pace(forward) * dt)
			position.y = Game.map.ground_y(position.x, position.z)
			if not moving:
				_turn = 0.0
		return
	_turn = 0.0
	_set_stance(Stance.CROUCH)
	_face_rex(rex)
	if gap < 40.0 and _rest <= 0.0 and Game.map.sight(eye(), rex.sight_point()) > 0.1:
		use_held()
		_rest = 2.5


## Try a few directions near the way out, favoring tree cover. Never
## leave dry land for a refuge the player's animal cannot reach.
func _away(threat: Vector3) -> Vector3:
	var map := Game.map
	var away := position - threat
	away.y = 0.0
	away = away.normalized()
	var best := Vector3.ZERO
	var score := -INF
	for i in 8:
		var dir := away.rotated(Vector3.UP, TAU * i / 8.0)
		var cell := map.world_to_cell(position + dir * 3.0)
		if not map.in_bounds(cell) or not map.is_walkable(cell):
			continue
		var value := dir.dot(away) + map.tree_fraction(cell, 2)
		if value > score:
			score = value
			best = dir
	return best


func _face_rex(rex: Dinosaur) -> void:
	var to := rex.sight_point() - eye()
	heading = atan2(to.x, to.z)
	rig.yaw = heading + PI
	rig.camera.global_position = eye()
	if to.x * to.x + to.z * to.z > 0.001:
		rig.camera.look_at(rex.sight_point(), Vector3.UP)


func can_move(a: Vector3, b: Vector3) -> bool:
	var cell := Game.map.world_to_cell(b)
	return Game.map.in_bounds(cell) and Game.map.is_walkable(cell) and super(a, b)


func keys_taken() -> bool:
	return true


func _process(delta: float) -> void:
	# This is the quarry, so the player's survival clock and input stay
	# with the controller. Advance only the visible body's gait here.
	rotation.y = heading
	_gait.step(delta, position, heading)
	if body != null:
		body.update(delta)


func _downed(_how: String, _by: Dinosaur) -> void:
	# Survival.die would fail the mission and revive him.
	health = 0.0
	dead = true
