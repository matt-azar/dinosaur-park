extends RefCounted
## --dinostucktest[=TICKS] (with --demo, --showcase or --load=SLOT): how often
## dinosaurs are held at a fence with somewhere to go (Matt, 2026-12-15:
## "Dinosaurs are still getting stuck on fences. The root cause needs to be
## addressed."). Each tick every dinosaur on its feet is weighed: whether it
## has a way to walk or an errand that needs one, whether a fence is within
## `NEAR` meters of its body, and where it last made `HEADWAY` meters of
## progress. An animal with somewhere to go that stays within `HEADWAY` of one
## spot beside a fence for `STUCK_S` game-seconds is stuck there until it
## moves on. Prints `DSTUCK` lines (each episode, the totals by species) and
## `DSTUCKTEST PASS` when no episode lasted `FAIL_S` or more, then quits.
## --dstucktrace=NUMBER prints that animal's walk, clearance and needs every 10 ticks.

const STUCK_S := 15.0
const FAIL_S := 60.0
const HEADWAY := 2.0
const NEAR := 0.6

var main: Node
var _ticks := 0
var _limit := 20000
var _t := 0.0
var _seen := {}       # Dinosaur -> [anchor position, ticks with intent and no headway, near-fence ticks, blocked at start, state names, first intent time]
var _ep := {}         # Dinosaur -> the episode it is in: [start time, where, state names, goal]
var _done: Array = [] # [seconds, text]
var _by := {}         # species -> {alive, stuck}
var _trace := -1
var _shown := 0


static func run(m: Node, args: Dictionary) -> void:
	var t := new()
	t.main = m
	if String(args.get("dinostucktest", "1")) != "1":
		t._limit = maxi(100, int(args["dinostucktest"]))
	t._trace = int(args.get("dstucktrace", "-1"))
	Sim.register("world", t)


## Somewhere to go: a way to walk, or an errand that needs one.
static func _intent(d: Dinosaur) -> bool:
	if not d._route.is_empty():
		return true
	# The ranger can ask a dinosaur to stand in WANDER with no route.
	if d.state == Dinosaur.State.WANDER and (d._for_ranger or d._vehicle_shy > 0.0):
		return false
	return d.state in [Dinosaur.State.TO_FOOD, Dinosaur.State.TO_WATER, Dinosaur.State.PATROL,
			Dinosaur.State.TO_REST, Dinosaur.State.HUNT, Dinosaur.State.FLEE, Dinosaur.State.WANDER]


func sim_tick(dt: float) -> void:
	_ticks += 1
	_t += dt
	var map := Game.map
	for d: Dinosaur in Game.dinosaurs:
		if not is_instance_valid(d) or d.dead or d.carried or d.state == Dinosaur.State.SLEEP \
				or (d.flight != null and d.flight.active) or d._in_water():
			_close(d)
			_seen.erase(d)
			continue
		var s: Dictionary = _by.get(d.species, {"alive": 0.0, "stuck": 0.0, "blocked": 0})
		_by[d.species] = s
		s["alive"] = float(s["alive"]) + dt
		var p := d.position
		var shapes := d.body_shapes().duplicate()
		for i in [0, 1, 2, 7, 9, 15, 16]:
			shapes[i] = shapes[i] + NEAR if shapes[i] > 0.0 else shapes[i]
		var near := map.body_fence(p.x, p.z, d._heading, shapes) > 0.0
		if d.number == _trace and _ticks % 10 == 0:
			var w := "-"
			if not d._route.is_empty():
				w = "%s n%d" % [map.world_to_cell(d._route[0]), d._route.size()]
			print("DSTUCK trace %d t %.1f %s at %.2f,%.2f cell %s h %.2f v %.2f near %s state %s goal %s next %s blocked %d bends %.2f/%.2f depth %.5f hunger %.4f thirst %.4f health %.4f" % [
				_ticks, _t, d.display_name, p.x, p.z, map.world_to_cell(p), d._heading, d._speed, near,
				d.state_name(), d._goal_cell, w, d.blocked_n, d._k.dget(d.row, Animals.D_NECK_BEND), d._k.dget(d.row, Animals.D_TAIL_BEND),
				map.body_fence(p.x, p.z, d._heading, d.body_shapes()), d.hunger, d.thirst, d.health])
		_observe(d, near, s)


func _observe(d: Dinosaur, near: bool, s: Dictionary) -> void:
	var was: Array = _seen.get(d, [d.position, 0, 0, d.blocked_n, {}, _t - Sim.TICK])
	if d.position.distance_to(was[0]) > HEADWAY:
		_close(d)
		_seen[d] = [d.position, 0, 0, d.blocked_n, {}, _t]
		return
	# Count only ticks with somewhere to go. An idle pause cannot lengthen
	# an episode, but giving up and retrying at the same spot still counts.
	if not _intent(d):
		return
	var still := int(was[1]) + 1
	if still == 1:
		was[5] = _t - Sim.TICK
	var by_fence := int(was[2]) + int(near)
	var states: Dictionary = was[4]
	states[d.state_name()] = true
	_seen[d] = [was[0], still, by_fence, was[3], states, was[5]]
	if still * Sim.TICK >= STUCK_S and by_fence * 2 >= still:
		s["stuck"] = float(s["stuck"]) + Sim.TICK
		if not _ep.has(d):
			_ep[d] = [was[5], Game.map.world_to_cell(d.position), was[3]]


func _close(d: Dinosaur) -> void:
	if not _ep.has(d):
		return
	var e: Array = _ep[d]
	_ep.erase(d)
	var was: Array = _seen[d]
	var secs := int(was[1]) * Sim.TICK
	var text := "%s (%s) %.0f s at %s from %.0f s, blocked %d times, %s" % [
		d.display_name if is_instance_valid(d) else "?", d.species if is_instance_valid(d) else "?",
		secs, e[1], float(e[0]), (d.blocked_n - int(e[2])) if is_instance_valid(d) else 0,
		", ".join((was[4] as Dictionary).keys())]
	_done.append([secs, text])
	if _shown < 40:
		_shown += 1
		print("DSTUCK episode " + text)


func _report() -> void:
	for d in _ep.keys():
		_close(d)
	_done.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	var total := 0.0
	var alive := 0.0
	for sp: String in _by:
		var s: Dictionary = _by[sp]
		total += float(s["stuck"])
		alive += float(s["alive"])
		print("DSTUCK %s: %.0f animal-seconds on its feet, %.0f held at a fence (%.1f%%)" % [
			sp, float(s["alive"]), float(s["stuck"]), 100.0 * float(s["stuck"]) / maxf(1.0, float(s["alive"]))])
	print("DSTUCK all: %d episodes of %.0f s or more, %.0f of %.0f animal-seconds held at a fence (%.2f%%)" % [
		_done.size(), STUCK_S, total, alive, 100.0 * total / maxf(1.0, alive)])
	for i in mini(15, _done.size()):
		print("DSTUCK longest %d: %s" % [i + 1, _done[i][1]])
	var worst := float(_done[0][0]) if not _done.is_empty() else 0.0
	print("DSTUCKTEST %s (longest %.0f s, limit %.0f)" % ["PASS" if worst < FAIL_S else "FAIL", worst, FAIL_S])
	main.get_tree().quit(0 if worst < FAIL_S else 1)


func draw_frame(_delta: float, _alpha: float) -> void:
	if _ticks >= _limit and _limit > 0:
		_limit = -1
		_report()
