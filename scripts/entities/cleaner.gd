class_name Cleaner
extends Node3D
## A cleaner from a Cleaning Hut. Walks the paths to the worst litter (any
## scrap that shows, wherever it lies: nearer and worse first), sweeps it up,
## and moves on. With the paths clean he walks a round among the guests
## (`_patrol`) so as to be near the next thing dropped (Matt, 2026-12-09).
##
## On the tick (docs/perf/tick-rest.md): `sim_tick` walks and sweeps (the Staff
## system calls it once a tick, then `ticked`), `draw_frame` puts the node
## between its last two places and walks the legs, as for `StaffWalker`.

const SPEED := 1.7
const SWEEP_RATE := 0.6   # litter removed per second at the swept tile
## Litter on a tile from which he sweeps it: just under what LitterRenderer
## draws (0.15, one stray drop), so nothing that shows is ever left.
const SWEEP_FROM := 0.14

var profile: NpcProfile
var home: Building
var display_name := ""
var status := "Idle"
var health := 1.0            # only the helicopter's gun takes it
var target := ParkMap.NO_CELL
var swept := 0.0          # total litter picked up

var _route: Array[Vector3] = []
var _version := -1
var _sweeping := 0.0
var _think := 0.0
var _phase := 0.0
var _gait := Gait.new()
var _body: MultiMeshInstance3D
var _stride := 0.0
var _rng := RandomNumberGenerator.new()
## Drawn between ticks (see `draw_frame`).
var _ease := Eased.new(self)
var _resting := false    # drawn standing still: nothing more to draw until he moves or turns
var _far := false        # far from the camera when last drawn
var _draw_dt := 0.0      # game time since he was last drawn
var _unseen := false   # not drawn last frame (StaffWalker.unseen)
var _slot := 0           # which of four frames he is drawn in when far off


func setup(hut: Building) -> void:
	home = hut
	_rng.seed = hash(hut.origin) + Game.staff.cleaners.size() * 7919 if Game.staff != null else hash(hut.origin)
	profile = NpcProfile.new(Person.TYPE_CLEANER)
	_body = Person.single(profile.variant, profile.look)
	display_name = "Cleaner %s" % profile.first_name
	add_child(_body)
	var cells := Game.map.access_cells(hut, "staff")
	var start := cells[0] if not cells.is_empty() else hut.origin
	position = Game.map.cell_center(start)
	_slot = StaffWalker._made
	StaffWalker._made += 1


func sim_tick(tick: float) -> void:
	var dt := tick * Player.work_boost(self)   # faster for a while after a chat with the owner
	var map := Game.map
	if _sweeping > 0.0:
		_sweeping -= dt
		swept += map.sweep(target, SWEEP_RATE * dt)
		if _sweeping <= 0.0 or map.litter_near(target) < 0.05:
			_sweeping = 0.0
			target = ParkMap.NO_CELL
		return
	_think -= dt
	if target == ParkMap.NO_CELL and _think <= 0.0:
		_think = 1.5
		_pick_target()
	if _route.is_empty():
		if target != ParkMap.NO_CELL:
			_sweeping = 3.0
			status = "Sweeping"
		return
	if _version != map.graph_version:
		if target == ParkMap.NO_CELL or not _route_to(target):
			_route.clear()
			target = ParkMap.NO_CELL
			return
	var tgt := _route[0]
	var to := Vector3(tgt.x - position.x, 0, tgt.z - position.z)
	var dist := to.length()
	var step := SPEED * dt
	if dist <= step:
		position.x = tgt.x
		position.z = tgt.z
		_route.pop_front()
	else:
		position += to / dist * step
		rotation.y = atan2(to.x, to.z)
	position.y = Game.map.ground_y(position.x, position.z)


## After his tick (the Staff system): where he stands now is his simulated place.
func ticked() -> void:
	_ease.ticked(rotation.y)


## Drawn `alpha` of the way from the tick before to this one: the legs by the
## ground covered in the `dt` game-seconds since the last frame (see Gait), the
## body turned round to its heading, or turning about as he sweeps.
func draw_frame(dt: float, alpha: float) -> void:
	if StaffWalker.unseen(_body):
		# Out of the camera's view: nothing of him is drawn, so nothing is posed.
		_unseen = true
		return
	_draw_dt += dt
	if _far and (Eased.frame + _slot) & 3 != 0:
		return
	var moved := _ease.draw(alpha)
	var step := _draw_dt
	_draw_dt = 0.0
	if _unseen:
		_unseen = false
		_resting = false
		_gait.forget()
	if (_resting and not moved and _sweeping <= 0.0) or step <= 0.0:
		return
	_far = Eased.far(position, StaffWalker.FAR)
	_gait.step(step, position, rotation.y)
	_phase = _gait.phase
	if _sweeping > 0.0:
		_body.rotation.y += step * 2.0
	else:
		_body.rotation.y = _gait.yaw - rotation.y
	Person.set_pose(_body, _gait.phase, _gait.stride)
	_resting = not moved and _sweeping <= 0.0 and _gait.stride <= 0.0 and absf(angle_difference(_gait.yaw, rotation.y)) < 0.01


## The most littered path tile, discounted by distance and skipping tiles
## another cleaner is already heading for.
func _pick_target() -> void:
	var map := Game.map
	var my := map.world_to_cell(position)
	var best := ParkMap.NO_CELL
	var best_score := -INF
	var taken: Dictionary = Game.staff.cleaner_targets(self) if Game.staff != null else {}
	# The path tiles with litter that shows: one look over the paths a
	# game-second for all the cleaners (`Staff.littered`), not one each.
	var dirty: PackedInt64Array = Game.staff.littered() if Game.staff != null else map.staff_graph.get_point_ids()
	for id in dirty:
		var amount := map.litter[id]
		if amount < SWEEP_FROM:
			continue
		var c := map.cell_of(id)
		if taken.has(c):
			continue
		var score := amount - Vector2(c - my).length() * 0.015
		if score > best_score:
			best_score = score
			best = c
	if best != ParkMap.NO_CELL and _route_to(best):
		target = best
		status = "Heading to litter"
		return
	target = ParkMap.NO_CELL
	status = "Paths are clean"
	if _route.is_empty():
		_patrol()


## Nothing to sweep: a walk to where some guest is (litter starts where the
## guests are), or back to the hut when the park is empty.
func _patrol() -> void:
	var map := Game.map
	var n := Game.visitors.size()
	for k in 4:
		if n == 0:
			break
		var v: Visitor = Game.visitors[_rng.randi() % n]
		if not is_instance_valid(v) or v.hidden:
			continue
		var c := map.world_to_cell(v.position)
		if map.in_bounds(c) and map.staff_graph.has_point(map.idx_v(c)) and _route_to(c):
			return
	var door := Shifts.access(home, "staff") if is_instance_valid(home) else ParkMap.NO_CELL
	if door != ParkMap.NO_CELL and map.world_to_cell(position) != door:
		_route_to(door)


func _route_to(c: Vector2i) -> bool:
	var map := Game.map
	var g := map.staff_graph
	var my := map.world_to_cell(position)
	if not map.in_bounds(my) or not map.in_bounds(c):
		return false
	var from_id := map.idx_v(my)
	if not g.has_point(from_id):
		if g.get_point_count() == 0:
			return false
		from_id = g.get_closest_point(Vector2(my))
	var to_id := map.idx_v(c)
	if not g.has_point(to_id):
		return false
	var ids := g.get_id_path(from_id, to_id)
	if ids.is_empty():
		return false
	_route.clear()
	for id in ids:
		_route.append(map.cell_center(map.cell_of(int(id))))
	_version = map.graph_version
	return true


## The helicopter's gun on him (Matt, 2026-12-09): see `Staff.lost`.
func shot(amount: float) -> void:
	health -= amount / Game.SHOT_HP
	if health <= 0.0 and Game.staff != null:
		Game.staff.lost(self)
