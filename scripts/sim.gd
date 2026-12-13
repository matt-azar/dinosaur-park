extends Node
## Sim (autoload): the simulation's tick, apart from drawing, and the timers
## round every system (docs/perf-overhaul-plan.md, "Contracts").
##
## The simulation steps a fixed length of game time, `TICK`, as many times a
## frame as the game speed and the real time passed call for. Drawing happens
## every frame and only eases toward the simulated state.
##
## A system (guests, animals, staff...) is any object registered in a slot of
## `ORDER`. It may have either half, or both:
##
##   func sim_tick(dt: float) -> void             # simulation: may change state. dt is always TICK
##   func draw_frame(delta: float, alpha: float) -> void   # drawing: reads state, changes only what is drawn
##
##   Sim.register("vehicles", self)     # in _ready, or when the park is built
##
## Each frame Sim runs the ticks that are due (every system's `sim_tick` in
## `ORDER`, a tick at a time), then every system's `draw_frame` once, all
## before any node's `_process`. `alpha` is how far the frame is between the
## last tick and the next (0 to 1). Nothing in `_process` or `draw_frame` may
## change simulated state once a file is converted. The player (walking,
## driving, flying), the camera and the UI stay per frame.
##
## Code not yet converted still steps in `_process` with `Game.sim_dt(delta)`,
## which is what it always was, so files convert one at a time.
##
## Work a tick leaves for later ("settling"): a tick's costly decisions (a
## guest's thought) need not all run in the frame of the tick, which at speed
## 1 is one long frame in four. A system may queue them in `sim_tick` and
## offer a third function beside `sim_tick` and `draw_frame`:
##
##   func sim_settle(share: float) -> void   # do `share` (0 to 1) of what is still queued, in the queue's order
##
## Sim calls it after a frame's ticks and before the draws, with the share
## that spreads the queue evenly over the frames until the next tick, and
## with 1.0 before every tick (on every system, before any system steps), so
## nothing a tick queued is ever left when the next begins. The rules: the
## queue and its order are fixed by the tick; the work must decide the same
## if it all ran at the end of its own tick (that is how every locked and
## `--unlocked` test runs it: `spread` is off there and the share is always
## 1.0); it draws random numbers from a stream of its own; and it must not
## read what another system's settling writes. Between ticks it may see the
## drawn places of things that are eased, a tick old at most: fine for play,
## never to be relied on. `Sim.settle()` finishes everything at once (a
## checksum, a save).
##
## Tests: `--ticks=N` runs N ticks and quits with a `TICKS` line (the park's
## checksum). It locks the tick to the frame: every frame is one tick, for
## everything. Unconverted code gets `TICK` from `Game.sim_dt`, and with the
## engine's `--fixed-fps F` (any F) the frame's own delta is a tick's worth of
## real time at the game's speed too (`Engine.time_scale`), so drawing, the UI
## and their timers also see the same frames. The same seed and tick count
## then give the same run at any frame rate.
## `--deterministic` locks the tick the same way and runs the library's jobs
## on one thread. `--unlocked` with `--ticks` keeps the real pace (ticks follow
## frame time and speed) and still stops after exactly N: the same checksum at
## two frame rates then shows that nothing per frame changes simulated state,
## which holds only for a scene whose code is all on the tick.
##
## Measuring: `Sim.measure()` (`--framecost=N`, the benchmark) times every
## system: converted ones round their ticks and draws, the rest by grouping
## their nodes (see `measure`). `cost_lines()` is the report.

## Game-seconds a tick. A quarter of a 60 fps frame at speed 1: at speed 4 and
## 60 fps a tick is a frame, which is what the headless tests always stepped.
const TICK := 1.0 / 15.0
## Ticks a frame at most, so a slow frame cannot spiral: past it the game
## falls behind real time instead (speed 4 below 7.5 fps).
const MAX_TICKS := 8

## The slots systems step in, in this order, every tick. Several systems may
## share a slot (they step in the order they registered). A new slot is a
## line here, added by workstream A on request.
const ORDER: PackedStringArray = [
	"clock",       # the day and the night (Game)
	"guests", "parties", "arrivals",
	"animals", "livestock", "fishery", "wildlife",
	"staff", "medical", "security",
	"vehicles",
	"research", "events", "marketing", "story",
	"world",       # anything else simulated
]
## The line of the cost report a slot is counted under.
const SLOT_LINE := {
	"clock": "world", "guests": "guests", "parties": "guests", "arrivals": "guests",
	"animals": "animals", "livestock": "animals", "fishery": "animals", "wildlife": "wildlife",
	"staff": "staff", "medical": "staff", "security": "staff", "vehicles": "vehicles",
	"research": "world", "events": "world", "marketing": "world", "story": "world", "world": "world",
}
## The cost report's lines, in the order printed. Together they are the frame.
const LINES: PackedStringArray = ["guests", "animals", "wildlife", "staff", "vehicles", "world", "player", "drawing", "ui", "engine", "rest"]
## Unconverted code, by script file: the line its nodes' `_process` time is
## counted under while measuring (a subclass counts as its base). Controls and
## CanvasLayers are "ui", anything else "world".
const SCRIPT_LINE := {
	"visitor": "guests", "park_sim": "guests", "visitor_renderer": "guests", "interior_guests": "guests",
	"dinosaur": "animals", "titan": "animals", "livestock": "animals", "fishery": "animals",
	"wildlife": "wildlife",
	"staff": "staff", "staff_walker": "staff", "cleaner": "staff", "medic": "staff", "employee": "staff",
	"medical": "staff", "security": "staff", "shifts": "staff",
	"vehicle": "vehicles", "helicopter": "vehicles", "evac_flight": "vehicles", "balloon": "vehicles",
	"player": "player", "owner_body": "player", "rifle": "player", "axe": "player", "spear": "player",
	"snare": "player", "campfire": "player",
	"terrain": "drawing", "park_visuals": "drawing", "litter_renderer": "drawing", "bollards": "drawing",
	"clutter": "drawing", "effects": "drawing", "graze_marks": "drawing", "forage_marks": "drawing",
	"tracks": "drawing", "tunnel": "drawing",
	"camera_rig": "ui", "build_tool": "ui", "benchmark": "ui", "audio": "ui",
}

## Ticks run since the park started.
var tick := 0
## How far this frame is between the last tick and the next, 0 to 1. Locked
## (a tick every frame) it is 1: what is drawn is the tick just run.
var alpha := 1.0
## Ticks run this frame.
var ticks_frame := 0
## A tick every frame whatever the frame's length (--ticks, --deterministic).
var locked := false
## --deterministic: locked, and the library's jobs on one thread.
var deterministic := false
## Threads the library's jobs may use: cores less 2, at least 1. 1 in the
## browser and with --deterministic. `--threads=N` sets it.
var threads := 1
## True once a --ticks run has done its ticks: the frame after the last one.
var finished := false
## Whether what a tick queues for settling is spread over the frames until the
## next tick (play, and `--spread` in a test that proves a system's settling
## decides the same either way), or finished in the tick's own frame (every
## other run that counts ticks, locked or `--unlocked`, and `--nospread`).
var spread := true
## The library's core (`DinoparkNative`).
var core: Object = null

var _park: Node = null
var _fixed_fps := 0                  # the engine's --fixed-fps, 0 without
var _goal := 0                       # --ticks=N
var _acc := 0.0                      # game time not yet ticked
var _holds := {}                     # why ticks are held (Sim.hold)
var _by_slot := {}                   # slot -> Array of systems
var _streams := {}                   # name -> the run's shared generator (stream)
var _tickers: Array = []             # [system, cost key], in ORDER
var _drawers: Array = []
var _settlers: Array = []
var _stale := false                  # _tickers and _drawers need rebuilding

# Costs, in microseconds since cost_reset().
var measuring := false
var _want_measure := false
var _cost := {}                      # "line.detail" -> usec, whole frames only
var _inside := {}                    # the same for time counted inside other lines (Sim.charge)
var _now_cost := {}                  # this frame's, added to `_cost` when the frame ends
var _now_inside := {}
var _reset := false                  # cost_reset() asked: at the end of this frame
var _frame_us := PackedInt32Array()  # every frame's length
## The slowest frames since `cost_reset`, slowest first: [usec, frame number, {key: usec}].
var _spikes: Array = []
const SPIKES := 5
## A system's single tick, settle or draw longer than this is named in the
## spike report by its script ("advisor tick 30.1"), not only by its slot.
const SLOW_US := 4000
var _now_slow := {}                  # "file tick" -> usec, this frame
var _names := {}                     # Script of an inner class -> the name the report gives it
var _frame_start := 0
var _last := 0                       # the last mark
var _cur := "rest"                   # what the time since `_last` is spent on
var _marks := {}                     # priority -> Mark
var _entity_groups := {}             # key -> priority
var _entity_base := 0
var _late_group := 0
var _line_cache := {}                # Script -> key


func _init() -> void:
	# Before anything else in a frame: mission bots press keys at -50.
	process_priority = -1000
	process_mode = Node.PROCESS_MODE_ALWAYS
	core = Native.core()   # stops the game if the library is missing or stale
	if core == null:
		return
	threads = 1 if OS.has_feature("web") else maxi(1, OS.get_processor_count() - 2)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ticks="):
			_goal = maxi(1, int(a.substr(8)))
			locked = true
		elif a == "--deterministic":
			deterministic = true
		elif a.begins_with("--threads="):
			threads = maxi(1, int(a.substr(10)))
		elif a.begins_with("--framecost"):
			_want_measure = not ("--nomeasure" in OS.get_cmdline_user_args())   # --nomeasure: the plain run's frame time, to check the grouping costs nothing
	if deterministic:
		locked = true
		threads = 1
	elif "--unlocked" in OS.get_cmdline_user_args():
		locked = false
	spread = ("--spread" in OS.get_cmdline_user_args()
		or (_goal == 0 and not deterministic and not ("--nospread" in OS.get_cmdline_user_args())))
	_fixed_fps = _engine_fixed_fps()
	core.call("set_threads", threads)


## The time scale that makes a frame's delta exactly `TICK / speed` at
## `--fixed-fps` (the engine multiplies 1 / F by it): the nearest value that
## lands on it to the bit, so 30, 60 and 144 fps give the very same delta.
func _lock_scale(speed: float) -> float:
	var want := TICK / speed
	var step := 1.0 / _fixed_fps
	var scale := want / step
	for k: int in [0, 1, -1, 2, -2, 3, -3, 4, -4]:
		var s := scale * (1.0 + k * 2.220446049250313e-16)
		if step * s == want:
			return s
	return scale


## The engine's `--fixed-fps`, or 0. The engine keeps that argument to itself,
## so on Linux it is read from the process's own command line. Elsewhere 0,
## and `_process` takes it from the first frame's delta instead (exactly 1 / F).
func _engine_fixed_fps() -> int:
	var f := FileAccess.open("/proc/self/cmdline", FileAccess.READ)
	if f == null:
		return 0
	var raw := f.get_buffer(65536)   # the arguments, each ended by a 0 byte
	var args: PackedStringArray = []
	var from := 0
	for i in raw.size():
		if raw[i] == 0:
			args.append(raw.slice(from, i).get_string_from_utf8())
			from = i + 1
	for i in args.size() - 1:
		if args[i] == "--":
			break
		if args[i] == "--fixed-fps":
			return maxi(0, int(args[i + 1]))
	return 0


## A park starts (main, as it is built): no systems, tick 0, the world empty,
## `run_seed` the seed of the library's random numbers.
func begin(park: Node, run_seed: int) -> void:
	_park = park
	_by_slot.clear()
	_stale = true
	_holds.clear()
	tick = 0
	_acc = 0.0
	alpha = 1.0
	ticks_frame = 0
	finished = false
	Game.locked_dt = 0.0 if locked else -1.0
	if locked and _fixed_fps > 0:
		# One physics step a frame, as at 60 fps (above 60 some frames would have
		# none, and what asks the physics world would see it a frame late), and
		# no nudging of the frame's step to even the two rates out.
		Engine.physics_ticks_per_second = _fixed_fps
		Engine.physics_jitter_fix = 0.0
		Engine.time_scale = _lock_scale(maxf(1.0, Game.speed))
	core.call("reset", run_seed)
	core.call("set_threads", threads)
	_ungroup()
	_cost.clear()
	_inside.clear()
	_frame_us.clear()
	_now_cost.clear()
	_now_inside.clear()
	_frame_start = 0
	measuring = false
	_streams.clear()


# --- Random numbers ------------------------------------------------------
# Every generator the simulation draws from is made here, so `--rng=N` changes
# them all and one seed repeats them (docs/perf/tick-rest.md). What happens in
# a run (weather, guests, incidents, the story, a shot's spread) draws from the
# run (`rng`, `stream`); what the island is (where the old outpost stands, its
# crates) from the island seed (`island_rng`), the same in every run on it.
# What a thing is for its whole life (a dinosaur's routine, a room's
# furniture, who works in a building) stays keyed to the thing itself, so it
# is the same after loading. Drawing, sound and effects draw from the global
# generator or their own; never the simulation's.

## The seed of the run's stream `name`: `"<name> <run seed>"` and `parts` (a
## balloon's field), hashed.
func seed_of(name: String, parts: Array = []) -> int:
	var key := "%s %d" % [name, int(core.call("seed")) if core != null else 12345]
	for p: Variant in parts:
		key += " %s" % str(p)
	return hash(key)


## A new generator for the run's stream `name`, from its start.
func rng(name: String, parts: Array = []) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_of(name, parts)
	return r


## The run's one shared generator for `name`, for code with no object of its
## own to keep it in (Ailments): made on first use, started again with a run.
func stream(name: String) -> RandomNumberGenerator:
	if not _streams.has(name):
		_streams[name] = rng(name)
	return _streams[name]


## A new generator for the island's stream `name` (with `parts`): the island
## seed, the parts and the name, hashed.
func island_rng(name: String, parts: Array = []) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([Game.island_seed] + parts + [name])
	return r


## Adds `system` to `slot` (one of ORDER). It is stepped from the next tick,
## after the systems already in the slot. A freed system drops out by itself.
func register(slot: String, system: Object) -> void:
	assert(slot in ORDER, "Sim.register: no slot %s in Sim.ORDER" % slot)
	if not _by_slot.has(slot):
		_by_slot[slot] = []
	if not (_by_slot[slot] as Array).has(system):
		(_by_slot[slot] as Array).append(system)
		var script: Script = system.get_script()
		if script != null and script.resource_path == "" and not _names.has(script):
			# A class inside another script has no file of its own: the spike
			# report names it by the file that registered it (debug builds only).
			var stack := get_stack()
			if stack.size() > 1:
				_names[script] = String(stack[1]["source"]).get_file().get_basename() + " (inner)"
	_stale = true


func unregister(system: Object) -> void:
	for slot: String in _by_slot:
		(_by_slot[slot] as Array).erase(system)
	_stale = true


## Holds the ticks (and unconverted code's game time, when locked) until
## `release(why)`: a park being loaded, a test setting a scene up.
func hold(why: String) -> void:
	_holds[why] = true


func release(why: String) -> void:
	_holds.erase(why)


## True while anything holds the ticks.
func held() -> bool:
	return not _holds.is_empty()


## Finishes what the last tick queued for later, on every system: before a
## checksum or a save, so that they read the whole of a tick.
func settle() -> void:
	if _park == null or tick == 0:
		return
	if _stale:
		_rebuild()
	_settle(1.0)


## Game-seconds simulated on ticks since the park started.
func now() -> float:
	return tick * TICK


## Sets the threads the library's jobs may use (1: in order on the main thread).
func set_threads(n: int) -> void:
	threads = 1 if deterministic or OS.has_feature("web") else maxi(1, n)
	core.call("set_threads", threads)


func _running() -> bool:
	return _park != null and is_instance_valid(_park) and _park.is_inside_tree() and _park.can_process()


func _rebuild() -> void:
	_stale = false
	_tickers.clear()
	_drawers.clear()
	_settlers.clear()
	for slot in ORDER:
		if not _by_slot.has(slot):
			continue
		var live: Array = []
		for s: Variant in _by_slot[slot]:
			if is_instance_valid(s):
				live.append(s)
		_by_slot[slot] = live
		var line := String(SLOT_LINE[slot])
		for s: Object in live:
			if s.has_method("sim_tick"):
				_tickers.append([s, "%s.%s tick" % [line, slot]])
			if s.has_method("draw_frame"):
				_drawers.append([s, "%s.%s draw" % [line, slot]])
			if s.has_method("sim_settle"):
				_settlers.append([s, "%s.%s settle" % [line, slot]])


## `share` of what every system's last tick queued for later, in ORDER.
func _settle(share: float) -> void:
	if _settlers.is_empty():
		return
	if _frame_start > 0:
		_hit(_cur)   # the time up to here is whoever's it was
	for s: Array in _settlers:
		if not is_instance_valid(s[0]):
			_stale = true
			continue
		(s[0] as Object).call("sim_settle", share)
		if _frame_start > 0:
			var t := Time.get_ticks_usec()
			_now_cost[s[1]] = int(_now_cost.get(s[1], 0)) + t - _last
			if t - _last > SLOW_US:
				_note_slow(s[0], "settle", t - _last)
			_last = t


func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	if locked and _fixed_fps == 0 and Engine.get_process_frames() <= 1 and is_equal_approx(Engine.time_scale, 1.0):
		# No command line to read: a first delta of exactly 1 / F is --fixed-fps F.
		var f := roundi(1.0 / maxf(delta, 0.0001))
		if f >= 1 and f <= 1000 and delta == 1.0 / f:
			_fixed_fps = f
	if not _running():
		_frame_start = 0
		return
	# The frame before this one ends here: its costs join the totals.
	if _frame_start > 0:
		_now_cost[_cur] = int(_now_cost.get(_cur, 0)) + t0 - _last
		for key: String in _now_cost:
			_cost[key] = int(_cost.get(key, 0)) + int(_now_cost[key])
		for key: String in _now_inside:
			_inside[key] = int(_inside.get(key, 0)) + int(_now_inside[key])
		_frame_us.append(t0 - _frame_start)
		_keep_spike(t0 - _frame_start)
	_now_cost.clear()
	_now_slow.clear()
	_now_inside.clear()
	if _reset:
		_reset = false
		_cost.clear()
		_inside.clear()
		_frame_us.clear()
		_spikes.clear()
	_frame_start = t0
	_last = t0
	_cur = "world.sim"
	if _want_measure and not measuring:
		measure(true)
	if finished:
		ticks_frame = 0
		return
	if _goal > 0 and tick >= _goal:
		# The frame of the last tick has run to its end: stop here.
		finished = true
		ticks_frame = 0
		Game.locked_dt = 0.0
		if _stale:
			_rebuild()
		_settle(1.0)   # the checksum reads the whole of the last tick
		_report.call_deferred()
		return
	var n := 0
	if Game.speed > 0.0 and _holds.is_empty():
		if locked:
			n = 1
		else:
			_acc += delta * Game.speed
			n = int(_acc / TICK + 1e-9)
			if n > MAX_TICKS:
				n = MAX_TICKS
				_acc = n * TICK + fmod(_acc, TICK)   # the backlog is dropped
			if _goal > 0:
				n = mini(n, _goal - tick)
			_acc = maxf(0.0, _acc - n * TICK)
	ticks_frame = n
	if locked:
		Game.locked_dt = TICK * n
		if _fixed_fps > 0 and Game.speed > 0.0:
			# From the next frame, a frame's delta is a tick at this speed, whatever --fixed-fps is.
			Engine.time_scale = _lock_scale(Game.speed)
	if _stale:
		_rebuild()
	for i in n:
		_settle(1.0)   # what the tick before queued and no frame got to: done before anything steps
		tick += 1
		core.call("begin_tick", tick)
		for s: Array in _tickers:
			if not is_instance_valid(s[0]):
				_stale = true
				continue
			(s[0] as Object).call("sim_tick", TICK)
			var t := Time.get_ticks_usec()
			_now_cost[s[1]] = int(_now_cost.get(s[1], 0)) + t - _last
			if t - _last > SLOW_US:
				_note_slow(s[0], "tick", t - _last)
			_last = t
	alpha = 1.0 if locked else clampf(_acc / TICK, 0.0, 1.0)
	if not _settlers.is_empty() and Game.speed > 0.0 and _holds.is_empty():
		# This frame's share of what the last tick queued: all of it unless it
		# is spread, then an even part for each frame until the next tick.
		var frames := 1
		if spread and not locked:
			frames = maxi(1, ceili((1.0 - alpha) * TICK / maxf(delta * Game.speed, 1e-9) - 0.001))
		_settle(1.0 / frames)
	for s: Array in _drawers:
		if not is_instance_valid(s[0]):
			_stale = true
			continue
		(s[0] as Object).call("draw_frame", delta, alpha)
		var t := Time.get_ticks_usec()
		_now_cost[s[1]] = int(_now_cost.get(s[1], 0)) + t - _last
		if t - _last > SLOW_US:
			_note_slow(s[0], "draw", t - _last)
		_last = t
	# What follows until the first mark (or, unmeasured, the next frame).
	var end := Time.get_ticks_usec()
	_now_cost["world.sim"] = int(_now_cost.get("world.sim", 0)) + end - _last
	_last = end
	_cur = "world.main" if measuring else "rest"


## --ticks: the run is over. The park's checksum, then quit.
func _report() -> void:
	var sum := ""
	if _running() and _park.has_method("_checksum"):
		sum = String(_park.call("_checksum"))
	print("TICKS %d %s" % [tick, sum])
	get_tree().quit()


# --- Costs -------------------------------------------------------------------

## The clock, in microseconds: `var t := Sim.clock()` ... `Sim.charge("map.sight", t)`.
func clock() -> int:
	return Time.get_ticks_usec()


## Counts the time since `since` under `key` ("map.sight") as time spent
## inside other lines: the report prints it apart ("of which") and it is not
## part of the sum. For work called from many systems (the map), a batch at a
## time, never an entity at a time: the two clock reads cost about 0.3 µs.
func charge(key: String, since: int) -> void:
	_now_inside[key] = int(_now_inside.get(key, 0)) + Time.get_ticks_usec() - since


## Forgets the costs so far, from the end of this frame (--framecost does at
## frame 300, once things settle).
func cost_reset() -> void:
	_reset = true


func _note_slow(system: Object, what: String, us: int) -> void:
	var script: Script = system.get_script()
	var file := script.resource_path.get_file().get_basename() if script != null else system.get_class()
	if file == "":
		file = String(_names.get(script, system.get_class()))
	var key := "%s %s" % [file, what]
	_now_slow[key] = int(_now_slow.get(key, 0)) + us


## Keeps the frame that just ended if it is among the SPIKES slowest, with
## what it was spent on: a hitch then names its system in the report.
func _keep_spike(us: int) -> void:
	if _spikes.size() >= SPIKES and us <= int(_spikes[-1][0]):
		return
	var at := 0
	while at < _spikes.size() and int(_spikes[at][0]) >= us:
		at += 1
	var by := _now_cost.duplicate()
	for key: String in _now_slow:
		by["  " + key] = _now_slow[key]   # beside its slot's total, marked by the spaces
	_spikes.insert(at, [us, Engine.get_process_frames() - 1, by])
	if _spikes.size() > SPIKES:
		_spikes.resize(SPIKES)


## The costs of the whole frames since `cost_reset`, in ms a frame: "frames",
## "mean", "median", "max", "lines" (line -> ms, in LINES order; they add up
## to the mean), "detail" ("line.detail" -> ms) and "inside" (charged keys -> ms).
func cost() -> Dictionary:
	var frames := _frame_us.size()
	var per := 1.0 / (1000.0 * maxi(1, frames))
	var sorted := _frame_us.duplicate()
	sorted.sort()
	var total := 0
	for us in _frame_us:
		total += us
	var lines := {}
	for l in LINES:
		lines[l] = 0.0
	var detail := {}
	for key: String in _cost:
		var ms := int(_cost[key]) * per
		var line := key.get_slice(".", 0)
		lines[line] = float(lines.get(line, 0.0)) + ms
		detail[key] = ms
	var inside := {}
	for key: String in _inside:
		inside[key] = int(_inside[key]) * per
	return {
		"frames": frames, "mean": total * per, "median": (sorted[frames / 2] / 1000.0) if frames > 0 else 0.0,
		"max": (sorted[frames - 1] / 1000.0) if frames > 0 else 0.0, "lines": lines, "detail": detail, "inside": inside,
	}


## The report as text: a COST line a system with what it is made of, the sum,
## and what was charged inside them.
func cost_lines() -> PackedStringArray:
	var c := cost()
	var out := PackedStringArray()
	var lines: Dictionary = c["lines"]
	var detail: Dictionary = c["detail"]
	var sum := 0.0
	for l: String in lines:
		var ms := float(lines[l])
		sum += ms
		if ms < 0.0005:
			continue
		var parts: Array = []
		for key: String in detail:
			if key.get_slice(".", 0) == l and key.contains("."):
				parts.append([float(detail[key]), key.substr(l.length() + 1)])
		parts.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var bits: Array[String] = []
		for p: Array in parts:
			if float(p[0]) >= 0.005 and bits.size() < 8:
				bits.append("%s %.2f" % [p[1], p[0]])
		out.append("COST %-9s %7.2f ms%s" % [l, ms, "" if bits.is_empty() else "  (" + ", ".join(bits) + ")"])
	out.append("COST %-9s %7.2f ms  (mean frame %.2f, median %.2f, %d frames%s)" % ["sum", sum, c["mean"], c["median"], c["frames"],
		"" if measuring else ", not measuring: unconverted code and the engine are in rest"])
	var inside: Dictionary = c["inside"]
	var keys := inside.keys()
	keys.sort()
	for key: String in keys:
		out.append("COST   of which %-14s %7.2f ms" % [key, inside[key]])
	# The slowest frames, each with the parts that took most of it.
	for sp: Array in _spikes:
		var parts: Array = []
		var by: Dictionary = sp[2]
		for key: String in by:
			parts.append([int(by[key]), key])
		parts.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var bits: Array[String] = []
		for p: Array in parts:
			if bits.size() < 5 and int(p[0]) >= 500:
				var name := String(p[1])
				bits.append(("[%s] %.1f" % [name.strip_edges(), int(p[0]) / 1000.0]) if name.begins_with("  ") else ("%s %.1f" % [name, int(p[0]) / 1000.0]))
		out.append("COST spike %6.1f ms  frame %d%s" % [int(sp[0]) / 1000.0, int(sp[1]),
			"" if bits.is_empty() else "  (" + ", ".join(bits) + ")"])
	return out


## Starts (or stops) timing unconverted code as well. Converted systems are
## always timed round their ticks and draws. Unconverted ones step in their
## nodes' `_process`, so while measuring Sim groups those nodes by priority
## (the engine runs lower priorities first, and the tree's order within one)
## and puts a mark between the groups: each top-level node of the park keeps
## its place, the entities are taken a kind at a time (all guests, then all
## dinosaurs... in the order the kinds first appear) and everything inside a
## node goes with it. So between kinds of entity the order differs from an
## unmeasured run: the costs are right, but a seeded run is not the same run.
func measure(on := true) -> void:
	if on == measuring or not _running():
		return
	measuring = on
	if not on:
		_ungroup()
		_cur = "rest"
		return
	_marks.clear()
	_entity_groups.clear()
	# Autoloads first (they are before the park in the tree), then the park's own _process.
	var p := -900
	for c in get_tree().root.get_children():
		if c == self or c == _park:
			continue
		_mark(p, _key_of(c))
		_assign(c, p)
		p += 10
	_mark(-100, "world.main")
	p = 0
	var prev := ""
	for c in _park.get_children():
		if c == Game.entities:
			p += 1000
			_entity_base = p
			prev = ""
			for e in c.get_children():
				_assign(e, _entity_group(e))
			continue
		var key := _key_of(c)
		if key != prev:
			p += 1000
			_mark(p, key)
			prev = key
		_assign(c, p)
	# Nodes added to the park later, and those that ask to run after the rest (the camera).
	_late_group = p + 1000
	_mark(_late_group, "world.late")
	_mark(1000000, "ui.late")
	_mark(2000000000, "engine")
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)
	_cur = "world.main"


func _ungroup() -> void:
	if get_tree() != null and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	for p: int in _marks:
		(_marks[p] as Node).queue_free()
	_marks.clear()
	if get_tree() != null:
		_restore(get_tree().root)


func _restore(n: Node) -> void:
	if n.has_meta(&"sim_group"):
		n.process_priority = int(n.get_meta(&"sim_own"))
		n.remove_meta(&"sim_group")
		n.remove_meta(&"sim_own")
	for c in n.get_children():
		_restore(c)


## A mark that starts the group at priority `p`: time from it to the next mark is `key`'s.
func _mark(p: int, key: String) -> void:
	var m := Mark.new()
	m.sim = self
	m.key = key
	m.process_priority = p - 5
	_marks[p] = m
	add_child(m)


func _hit(key: String) -> void:
	var t := Time.get_ticks_usec()
	_now_cost[_cur] = int(_now_cost.get(_cur, 0)) + t - _last
	_last = t
	_cur = key


## Puts `n` and everything in it in the group at priority `p`. A node with a
## priority of its own keeps its wish: below 0 before the park, above after everything.
func _assign(n: Node, p: int) -> void:
	if n is Mark:
		return
	var own := int(n.get_meta(&"sim_own")) if n.has_meta(&"sim_group") else n.process_priority
	n.set_meta(&"sim_group", p)
	n.set_meta(&"sim_own", own)
	n.process_priority = p if own == 0 else (own if own < 0 else 1000000 + own)
	for c in n.get_children():
		_assign(c, p)


func _entity_group(e: Node) -> int:
	var key := _key_of(e)
	if not _entity_groups.has(key):
		var p := _entity_base + 10 * (_entity_groups.size() + 1)
		_entity_groups[key] = p
		_mark(p, key)
	return int(_entity_groups[key])


func _on_node_added(n: Node) -> void:
	if not measuring or n is Mark or not is_instance_valid(_park):
		return
	var parent := n.get_parent()
	if parent == null:
		return
	if parent == Game.entities:
		_assign(n, _entity_group(n))
	elif parent == _park:
		_assign(n, _late_group)
	elif parent.has_meta(&"sim_group"):
		_assign(n, int(parent.get_meta(&"sim_group")))


## "line.script" for a node: the line from SCRIPT_LINE (by its script, or the
## script that one extends), the detail its script's file name.
func _key_of(n: Node) -> String:
	var script: Script = n.get_script()
	if script == null:
		return "ui.nodes" if (n is Control or n is CanvasLayer) else "world.nodes"
	if _line_cache.has(script):
		return _line_cache[script]
	var file := script.resource_path.get_file().get_basename()
	if file == "":
		file = "nodes"   # a class inside another script
	var line := ""
	var s := script
	while s != null and line == "":
		line = String(SCRIPT_LINE.get(s.resource_path.get_file().get_basename(), ""))
		s = s.get_base_script()
	if line == "":
		line = "ui" if (n is Control or n is CanvasLayer) else "world"
	var key := "%s.%s" % [line, file]
	_line_cache[script] = key
	return key


## A node between two groups of nodes: when the engine reaches it, the time
## since the mark before goes to that group.
class Mark extends Node:
	var sim: Node
	var key := ""

	func _process(_delta: float) -> void:
		sim._hit(key)
