class_name Guard
extends StaffWalker
## A security guard from a Security Post, on foot (our own choice of duties,
## 2026-12-10; Matt asked only for "park security"):
##   - He walks a round among the guests within WORK_RADIUS of the post. A
##     guest who passes within SEEN of a guard feels looked after ("saw_guard",
##     Game.GUARD_HAPPINESS in Safety).
##   - With a dangerous dinosaur loose (or the giant in the park) he runs to
##     the guests nearest it. A dinosaur will not take a guest within SHIELD
##     of a guard (flares and an air horn: Dinosaur._valid_prey), and guests
##     who take fright within CALM of one keep their heads: no collapse, and
##     only FEAR of the usual fright ("guard_help").
##   - A guest who is down and waiting for the medics gets first aid: with a
##     guard beside him (AID_REACH) the time help has to reach him runs at
##     AID_SLOW of its speed (Medical._process).
## Guards never dart or move an animal (the rangers' work) and nothing but the
## helicopter's gun harms them. Their own RNG: a post changes no other dice.

const WORK_RADIUS := 70        # cells from the post: 140 m
const SEEN := 12.0
const SHIELD := 12.0
const CALM := 18.0
const FEAR := 0.5
const AID_REACH := 3.5
const AID_SLOW := 0.5
const RUN := 3.4
## How near a loose animal must be to a guest for him to need a guard.
const THREAT_NEAR := 60.0

## What he is about: "patrol", "alert" (a dinosaur is loose), "scene" (a guest
## making one: Security) or "aid".
var mode := "patrol"
var calmed := 0                # guests who kept their heads beside him
var aided := 0                 # guests given first aid
var settled := 0               # scenes calmed (Security)
## The scene he is walking to or dealing with, else empty.
var scene := {}
## The guest he is making for or standing by (alert, aid), else null.
var ward: Visitor = null
var _think := 0.0
var _pause := 0.0
var _counted: Visitor = null
var _rng := RandomNumberGenerator.new()


func setup(post: Building) -> void:
	home = post
	_make_body(NpcProfile.new(Person.TYPE_GUARD))
	display_name = "Security: %s" % profile.first_name
	_start_at_home()
	_rng.seed = hash("guard %d %d %d" % [post.origin.x, post.origin.y, Game.staff.guards.size() if Game.staff != null else 0])
	_think = _rng.randf() * 2.0
	status = "At the post"


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta) * Player.work_boost(self)
	if dt <= 0.0:
		return
	if ward != null and (not is_instance_valid(ward) or ward.dead or ward.hidden):
		ward = null
	_think -= dt
	if _think <= 0.0:
		_think = 1.0
		_decide()
	if mode == "aid" and ward != null and ward.position.distance_to(position) < AID_REACH:
		_route.clear()
		var to := ward.position - position
		rotation.y = atan2(to.x, to.z)
		if _counted != ward:
			_counted = ward
			aided += 1
		status = "Giving %s first aid" % ward.display_name
		_stand()
		return
	if not scene.is_empty() and Game.live(scene["building"]) == null:
		scene = {}   # the building went while he was on his way
		mode = "patrol"
	if mode == "scene" and not scene.is_empty():
		var sb: Building = Game.live(scene["building"])
		if bool(scene["reached"]):
			_route.clear()
			status = "Calming a guest in the %s" % sb.display_name()
			_stand()
			return
		if _route.is_empty() or position.distance_to(sb.center()) < 3.0 + (sb.data["size"] as Vector2i).length():
			Game.security.reached(scene, self)
			return
	if _pause > 0.0 and mode == "patrol":
		_pause -= dt
		_stand()
		return
	if _walk(dt, RUN if mode != "patrol" else SPEED):
		_stand()
		if mode == "patrol":
			_pause = _rng.randf_range(3.0, 8.0)
			_patrol()


## Once a second: what most needs him.
func _decide() -> void:
	if not is_instance_valid(home):
		return
	var threat: Vector3 = Game.staff.threat_for(home) if Game.staff != null else Vector3.INF
	if threat != Vector3.INF:
		mode = "alert"
		ward = _nearest_guest(threat, THREAT_NEAR)
		if ward != null:
			status = "Seeing guests away from the loose dinosaur"
			if ward.position.distance_to(position) > 4.0:
				route_to(Game.map.world_to_cell(ward.position))
		else:
			status = "Watching for the loose dinosaur"
		return
	scene = Game.security.scene_for(self) if Game.security != null else {}
	if not scene.is_empty():
		var sb: Building = Game.live(scene["building"])
		if mode != "scene" or (_route.is_empty() and not bool(scene["reached"])):
			mode = "scene"
			ward = null
			status = "Going to a scene in the %s" % sb.display_name()
			var doors := Game.map.access_cells(sb, "visitor")
			if doors.is_empty() or not route_to(doors[0]):
				scene["by"] = null
				scene = {}
				mode = "patrol"
		if mode == "scene":
			return
	var down := _case()
	if down != null:
		if mode != "aid" or ward != down:
			mode = "aid"
			ward = down
			status = "Going to help %s" % down.display_name
		if down.position.distance_to(position) >= AID_REACH and _route.is_empty():
			if not route_to(_path_cell_by(down.position)):
				mode = "patrol"
				ward = null
		return
	if mode != "patrol":
		mode = "patrol"
		ward = null
		_patrol()


## The guest nearest `p` within `reach` whom no other guard is seeing to.
func _nearest_guest(p: Vector3, reach: float) -> Visitor:
	var taken: Dictionary = Game.staff.guard_wards(self)
	var best: Visitor = null
	var best_d := reach * reach
	for v in Game.visitors:
		if v.hidden or v.dead or taken.has(v):
			continue
		var d := v.position.distance_squared_to(p)
		if d < best_d and _in_reach(v.position):
			best_d = d
			best = v
	return best


## A guest who is down within reach, not yet reached by the medics and with no
## other guard beside him or on his way.
func _case() -> Visitor:
	if Game.medical == null:
		return null
	var taken: Dictionary = Game.staff.guard_wards(self)
	var best: Visitor = null
	var best_d := INF
	for c: Dictionary in Game.medical.cases:
		var v: Visitor = Game.live(c["guest"])
		if bool(c["reached"]) or not is_instance_valid(v) or v.dead or taken.has(v) or not _in_reach(v.position):
			continue
		var d := v.position.distance_squared_to(position)
		if d < best_d:
			best_d = d
			best = v
	return best


func _in_reach(p: Vector3) -> bool:
	return Vector2(Game.map.world_to_cell(p) - home.origin).length() <= WORK_RADIUS


## The path cell at `p`, or the nearest one to it.
func _path_cell_by(p: Vector3) -> Vector2i:
	var map := Game.map
	var c := map.world_to_cell(p)
	var g := map.visitor_graph
	if map.in_bounds(c) and g.has_point(map.idx_v(c)):
		return c
	if g.get_point_count() == 0:
		return ParkMap.NO_CELL
	return map.cell_of(g.get_closest_point(Vector2(c)))


## A round among the guests near the post, and back to it when there are none.
func _patrol() -> void:
	var map := Game.map
	var n := Game.visitors.size()
	for k in 5:
		if n == 0:
			break
		var v: Visitor = Game.visitors[_rng.randi() % n]
		if not is_instance_valid(v) or v.hidden or not _in_reach(v.position):
			continue
		var c := map.world_to_cell(v.position)
		if map.in_bounds(c) and map.visitor_graph.has_point(map.idx_v(c)) and route_to(c):
			status = "On patrol"
			return
	status = "At the post"
	go_home()
