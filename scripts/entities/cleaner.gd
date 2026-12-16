class_name Cleaner
extends StaffWalker
## A cleaner from a Cleaning Hut. Walks the paths to the worst litter (any
## scrap that shows, wherever it lies: nearer and worse first), sweeps it up,
## and moves on. With the paths clean he walks a round among the guests
## (`_patrol`) so as to be near the next thing dropped (Matt, 2026-12-09).
##
## Walking, routing (along the staff's paths, onto them only from his own side
## of the fences), drawing and being shot are StaffWalker's, as for every
## other member of staff on foot (one implementation, 2026-12-13); a cleaner
## adds the litter he goes for, the sweep (the body turning about on the spot)
## and the round. On the tick (docs/perf/tick-rest.md): the Staff system calls
## `sim_tick` once a tick, then `ticked`.

const PACE := 1.7         # a little brisker than other staff (StaffWalker.SPEED 1.6)
const SWEEP_RATE := 0.6   # litter removed per second at the swept tile
## Litter on a tile from which he sweeps it: just under what LitterRenderer
## draws (0.15, one stray drop), so nothing that shows is ever left.
const SWEEP_FROM := 0.14

var target := ParkMap.NO_CELL
var swept := 0.0          # total litter picked up

var _sweeping := 0.0
var _think := 0.0
var _rng := RandomNumberGenerator.new()


func setup(hut: Building) -> void:
	home = hut
	_rng.seed = Sim.seed_of("cleaner", [hut.origin.x, hut.origin.y, Game.staff.cleaners.size() if Game.staff != null else 0])
	_make_body(NpcProfile.new(Person.TYPE_CLEANER))
	display_name = "Cleaner %s" % profile.first_name
	_start_at_home()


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
	if _version != map.graph_version and target == ParkMap.NO_CELL:
		_route.clear()   # the paths changed under a round: think again
		return
	_walk(dt, PACE)


## The paths changed and the litter he was going for can no longer be reached.
func _lost_way() -> void:
	target = ParkMap.NO_CELL


## Sweeping, he stays where he is but keeps turning about.
func _busy_in_place() -> bool:
	return _sweeping > 0.0


func _body_yaw(step: float) -> float:
	return _body.rotation.y + step * 2.0 if _sweeping > 0.0 else super(step)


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
	var litter := map.litter
	for id in dirty:
		var amount := litter[id]
		if amount < SWEEP_FROM:
			continue
		var c := map.cell_of(id)
		if taken.has(c):
			continue
		var score := amount - Vector2(c - my).length() * 0.015
		if score > best_score:
			best_score = score
			best = c
	if best != ParkMap.NO_CELL and route_to(best):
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
		if map.in_bounds(c) and map.staff_graph.has_point(map.idx_v(c)) and route_to(c):
			return
	var door := Shifts.access(home, "staff") if is_instance_valid(home) else ParkMap.NO_CELL
	if door != ParkMap.NO_CELL and map.world_to_cell(position) != door:
		route_to(door)
