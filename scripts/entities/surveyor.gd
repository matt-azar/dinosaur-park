class_name Surveyor
extends StaffWalker
## A guest services employee from a Guest Services Office: walks up to guests
## near the office and asks them about their visit. What they hear becomes the
## Feedback window's report (Staff.report); more of them keep it fresher and
## fuller.

const WORK_RADIUS := 60
const ASK_TIME := 6.0

var surveyed := 0
var _guest: Visitor = null
var _asking := 0.0
var _think := 0.0
var _near := PathCells.new()   # the path cells within WORK_RADIUS of the office


func setup(office: Building) -> void:
	home = office
	_make_body(NpcProfile.new(Person.TYPE_DRIVER))
	display_name = "Guest Services: %s" % profile.first_name
	_start_at_home()
	_think = Game.staff.rng.randf() * 3.0 if Game.staff != null else 0.0


func sim_tick(dt: float) -> void:
	if _guest != null and (not is_instance_valid(_guest) or _guest.hidden):
		_guest = null
		_asking = 0.0
	if _asking > 0.0:
		_asking -= dt
		if _guest != null:
			var to := _guest.position - position
			rotation.y = atan2(to.x, to.z)
		if _asking <= 0.0:
			surveyed += 1
			_guest = null
			status = "Writing up notes"
			_think = 2.0
		return
	_think -= dt
	if _guest == null and _think <= 0.0:
		_think = 3.0
		_pick()
	if _walk(dt):
		if _guest != null:
			if _guest.position.distance_to(position) < 4.0:
				_asking = ASK_TIME
				status = "Asking %s about %s visit" % [_guest.display_name, _guest.his()]
			elif not route_to(Game.map.world_to_cell(_guest.position)):
				_guest = null


## A guest on the paths near the office, nearest first (with some chance).
## Only the path cells within WORK_RADIUS are looked in (PathCells), through
## the guests' cell index: going through every guest in the park was 8 ms a
## pick with 5,000 guests (2026-12-13).
func _pick() -> void:
	if not is_instance_valid(home):
		return
	var best: Visitor = null
	var best_d := INF
	for i in _near.within(Game.map, home.origin, WORK_RADIUS):
		for v: Visitor in ParkSim.people_at(i):
			if v.hidden or v.is_follower():
				continue
			var d := v.position.distance_to(position) * Game.staff.rng.randf_range(0.6, 1.4)
			if d < best_d:
				best_d = d
				best = v
	if best != null and route_to(Game.map.world_to_cell(best.position)):
		_guest = best
		status = "Going to talk to %s" % best.display_name
		return
	status = "Waiting for guests"
	go_home()

