class_name SimTest
extends Node
## --ticktest (with --demo, at --fixed-fps 60): the tick's contract, `Sim`
## (scripts/sim.gd), on made-up systems.
##
##  - Systems step a tick at a time in the order of `Sim.ORDER` (and, within a
##    slot, in the order they registered), with `dt` always `Sim.TICK`.
##  - The ticks a frame follow the game speed: one in four frames at speed 1,
##    one in two at 2, one a frame at 4, none while paused or held, and never
##    more than `Sim.MAX_TICKS` (a slow frame's backlog is dropped).
##  - `draw_frame` runs once every frame, paused or not, with `alpha` from 0 to 1.
##  - A system that is unregistered or freed drops out.
##  - The library knows the tick, and unconverted code's `Game.sim_dt` is the
##    frame's delta times the speed, as it always was.
##  - The timers: a line a system, a detail a slot, `charge` apart, and the
##    lines add up to the mean frame.

var main: Node
var failures: Array[String] = []
var _frame := 0
var _log: Array[String] = []     # which probe ticked, in order
var _a: Probe
var _b: Probe
var _c: Probe
var _d: Probe
var _e: Probe
var _node: NodeProbe
var _think: Thinker
var _from := {}                  # counts at the start of a stage


## A system: counts its ticks and draws.
class Probe extends RefCounted:
	var name := ""
	var log: Array[String]
	var ticks := 0
	var draws := 0
	var bad_dt := 0
	var alphas: Array[float] = []

	func sim_tick(dt: float) -> void:
		ticks += 1
		if dt != Sim.TICK:
			bad_dt += 1
		log.append(name)
		var x := 0.0
		for i in 300:   # a little work, so its timer has something to show
			x += sqrt(i)

	func draw_frame(_delta: float, alpha: float) -> void:
		draws += 1
		alphas.append(alpha)


## A system that only draws.
class Painter extends Probe:
	func sim_tick(_dt: float) -> void:
		pass


## A system that leaves work for the frames after its tick (Sim's settling):
## eight pieces a tick.
class Thinker extends RefCounted:
	var left := 0          # pieces still queued
	var done := 0
	var ticks := 0
	var late := 0          # ticks that began with work still queued: must stay 0
	var most := 0          # the most pieces one call did
	var calls := 0         # calls that did any

	func sim_tick(_dt: float) -> void:
		ticks += 1
		if left > 0:
			late += 1
		left += 8

	func sim_settle(share: float) -> void:
		var n := mini(left, ceili(left * share))
		if n <= 0:
			return
		left -= n
		done += n
		calls += 1
		most = maxi(most, n)

	func fresh() -> void:
		most = 0
		calls = 0
		ticks = 0
		done = 0


## A system that is a node, to be freed while registered.
class NodeProbe extends Node:
	var ticks := 0

	func sim_tick(_dt: float) -> void:
		ticks += 1


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("TICK %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _probe(name: String, slot: String) -> Probe:
	var p := Probe.new()
	p.name = name
	p.log = _log
	Sim.register(slot, p)
	return p


func _mark() -> void:
	_from = {"tick": Sim.tick, "a": _a.ticks, "draws": _a.draws, "log": _log.size()}


func _process(delta: float) -> void:
	_frame += 1
	match _frame:
		30:
			# Registered out of order on purpose: the slots decide.
			_a = _probe("a", "vehicles")
			_d = _probe("d", "world")
			_b = _probe("b", "guests")
			_c = _probe("c", "vehicles")
			_e = Painter.new()
			_e.name = "e"
			_e.log = _log
			Sim.register("animals", _e)
			_node = NodeProbe.new()
			add_child(_node)
			Sim.register("staff", _node)
			_think = Thinker.new()
			Sim.register("story", _think)
			_check(not Sim.locked and Game.locked_dt < 0.0 and is_equal_approx(Game.sim_dt(0.5), 0.5 * Game.speed),
				"unlocked, unconverted code's sim_dt is the frame's delta times the speed")
			Game.set_speed(1.0)
			_mark()
			Sim.cost_reset()
		70:
			_check(is_equal_approx(delta, 1.0 / 60.0), "the test runs at 60 frames a second (delta %.5f)" % delta)
			var ticks: int = _a.ticks - int(_from["a"])
			_check(ticks == 10 and Sim.tick - int(_from["tick"]) == 10, "speed 1: a tick every four frames (%d in 40)" % ticks)
			_check(_a.draws - int(_from["draws"]) == 40 and _e.draws == _a.draws, "and a draw every frame (%d in 40)" % (_a.draws - int(_from["draws"])))
			var order := "".join(_log.slice(int(_from["log"]), int(_from["log"]) + 8))
			_check(order == "bacdbacd", "systems step in Sim.ORDER, then as registered, a tick at a time (%s)" % order)
			_check(_a.bad_dt + _b.bad_dt + _c.bad_dt + _d.bad_dt == 0, "every tick is Sim.TICK long")
			var lo := 1.0
			var hi := 0.0
			var kinds := {}
			for al in _a.alphas:
				lo = minf(lo, al)
				hi = maxf(hi, al)
				kinds[snappedf(al, 0.01)] = true
			_check(lo >= 0.0 and hi < 1.0 and kinds.size() == 4, "alpha goes round between ticks (%s)" % str(kinds.keys()))
			_check(_e.ticks == 0 and _node.ticks == 10, "a system with only a draw is never ticked, and a node can be a system")
			_check(int(Sim.core.call("tick")) == Sim.tick and is_equal_approx(Sim.now(), Sim.tick * Sim.TICK), "the library has the tick (%d)" % Sim.tick)
			var c := Sim.cost()
			var sum := 0.0
			for l: String in c["lines"]:
				sum += float(c["lines"][l])
			var detail: Dictionary = c["detail"]
			_check(float(detail.get("vehicles.vehicles tick", 0.0)) > 0.0 and float(detail.get("guests.guests tick", 0.0)) > 0.0
				and float(detail.get("animals.animals draw", 0.0)) > 0.0 and float(c["lines"]["vehicles"]) >= float(detail["vehicles.vehicles tick"]),
				"every system's ticks and draws are timed under its line (vehicles %.4f ms a frame)" % c["lines"]["vehicles"])
			_check(int(c["frames"]) == 39 and absf(sum - float(c["mean"])) < 1e-6, "the lines add up to the mean of the whole frames (%.3f of %.3f ms over %d)" % [sum, c["mean"], c["frames"]])
			# Settling: what a tick queues is spread over the frames until the next.
			_check(Sim.spread and _think.ticks == 10 and _think.late == 0 and _think.done + _think.left == 80,
				"what a tick queues is done before the next tick begins (%d done, %d left, %d late)" % [_think.done, _think.left, _think.late])
			_check(_think.most == 2 and _think.calls >= 37, "speed 1: spread evenly, two of eight a frame (%d at most, %d calls)" % [_think.most, _think.calls])
			_check(float(detail.get("world.story settle", 0.0)) > 0.0, "and it is timed under its line")
			Sim.settle()
			_check(_think.left == 0, "Sim.settle() finishes what is queued")
			var t := Sim.clock()
			var x := 0.0
			for i in 2000:
				x += sqrt(i)
			Sim.charge("map.test", t)
			Game.set_speed(4.0)
			_mark()
			_think.fresh()
		90:
			var c := Sim.cost()
			_check(float((c["inside"] as Dictionary).get("map.test", 0.0)) > 0.0 and not (c["detail"] as Dictionary).has("map.test"),
				"charged time is counted apart, inside the lines")
			_check(Sim.cost_lines().size() >= 3, "and the report prints")
			_check(_a.ticks - int(_from["a"]) == 20, "speed 4: a tick every frame (%d in 20)" % (_a.ticks - int(_from["a"])))
			_check(_think.most == 8 and _think.calls == 20 and _think.left == 0 and _think.late == 0, "and what it queues is done in its own frame (%d a call, %d calls)" % [_think.most, _think.calls])
			Game.set_speed(2.0)
			_mark()
		110:
			_check(_a.ticks - int(_from["a"]) == 10, "speed 2: a tick every other frame (%d in 20)" % (_a.ticks - int(_from["a"])))
			Game.set_speed(0.0)
			_mark()
		120:
			_check(_a.ticks == int(_from["a"]) and _a.draws - int(_from["draws"]) == 10 and Game.sim_dt(0.5) == 0.0,
				"paused: no ticks, a draw every frame")
			Game.set_speed(4.0)
			Sim.hold("test")
			_mark()
		130:
			_check(_a.ticks == int(_from["a"]) and Sim.held(), "held: no ticks")
			Sim.release("test")
			_check(not Sim.held(), "and released")
			Sim.unregister(_c)
			_node.free()
			_mark()
		140:
			var ran := "".join(_log.slice(int(_from["log"])))
			_check(_a.ticks - int(_from["a"]) == 10 and not ran.contains("c") and ran.begins_with("bad"),
				"released, and a system unregistered or freed has dropped out (%s...)" % ran.left(9))
			# A frame that took a second: the cap, and the rest is dropped.
			_mark()
			Sim._process(1.0)
			_check(Sim.ticks_frame == Sim.MAX_TICKS and _a.ticks - int(_from["a"]) == Sim.MAX_TICKS,
				"a slow frame runs Sim.MAX_TICKS ticks at most (%d)" % Sim.ticks_frame)
			_mark()
		141:
			_check(Sim.ticks_frame <= 2, "and its backlog is dropped (%d the frame after)" % Sim.ticks_frame)
			# Not spread (how every run that counts ticks goes): all in the tick's own frame.
			Sim.settle()
			Sim.spread = false
			Game.set_speed(1.0)
			_think.fresh()
		181:
			Sim.spread = true
			_check(_think.ticks >= 9 and _think.most == 8 and _think.calls == _think.ticks and _think.left == 0 and _think.late == 0,
				"not spread: a tick's queue is done in the tick's frame (%d ticks, %d calls of %d)" % [_think.ticks, _think.calls, _think.most])
			print("TICKTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
			get_tree().quit(0 if failures.is_empty() else 1)
