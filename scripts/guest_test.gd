class_name GuestTest
extends Node
## --guesttest (with --demo): the guests' rows (`GuestDraw`) and the library's
## loops over them (`GuestKernel`, native/src/guests.zig), each against its
## GDScript reference (`GuestDraw.*_gd`) on made-up guests, in kernels of the
## test's own:
##
##  - `needs`: the time in the park, the needs, the wrapper, the time to the
##    next thought.
##  - `step`: waits, routes (given as points and as path cells), patients,
##    leaders who stay by one who is down, followers, and rows that name
##    someone who has gone. At a road, check the wait and crossing speed
##    directly with traffic coming, going, standing still and cleared.
##  - `index` and `blocks`: who stands in which cell, eased apart, and the
##    crowd's count.
##  - `draw`: where each is drawn between two ticks: hidden, beyond reach,
##    drawn by the script or by the bus, turning to an animal or to the party.
##  - `present` and `follow` alone at every step size (`follow` also against
##    the sums `Visitor._follow` did before 2026-12-12).
##  - `deck_step`: a guest on a viewing deck or its stairs drawn a step nearer
##    the goal, on the way or easing into a place, turning or not.
##  - `render`: the MultiMesh buffers, culling included, against `render_gd`,
##    and against what the renderer wrote before (a Basis and `Person.custom`).
##  - The park's own guests: every one has a row, they walk where they are
##    drawn, the followers' rows name their leaders, the cells list who is on
##    foot, and one guest stepped by hand walks its route.
##
## To 1e-9: the library's `exp`, `sin` and `atan2` are not the engine's to the
## bit. The game never calls the GDScript references.

const GUESTS := 300
const FRAMES := 240
const CROWD := 400      # made-up guests in the tick's and the frame's tests
const TICKS := 240
const SOLO := 0
const FOLLOWER := 1
const BY := 2
const NONE := 3

var main: Node
var failures: Array[String] = []
# The made-up crowd of `_steps`, `_cells` and `_draws`: the script's rows, the
# kernel that has the same, each one's route as the script walks it.
var _st := PackedFloat64Array()
var _k: GuestKernel
var _routes: Array[PackedVector2Array] = []
var _rng := RandomNumberGenerator.new()
var _version := 7
var _counts := {}
var _gd_usec := 0
var _k_usec := 0


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("GUEST %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


var _frame := 0


func _process(_delta: float) -> void:
	_frame += 1
	if _frame < 240:
		return
	set_process(false)
	_check(GuestDraw.kernel != null, "the park's guests are stepped and drawn by the kernel")
	print("GUEST status: ", Native.status())
	var differ := Native.fields_differ(GuestDraw.kernel, GuestDraw as Script)
	_check(differ == "", "the script's fields are the library's%s" % ("" if differ == "" else " (" + differ + ")"))
	_slots()
	_park()
	_picks()
	_needs()
	_budgets()
	_steps()
	_crossing()
	_cells()
	_draws()
	var st := _rows()
	var k := _kernel(st)
	_presents(st, k)
	_follows(k)
	_decks()
	_views(st, k)
	_exhibit_views()
	print("GUESTTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


# --- Rows in the script and in a kernel ----------------------------------------

## A row as the kernel's `add` leaves it.
static func _blank(st: PackedFloat64Array, o: int) -> void:
	for f in GuestDraw.ROW:
		st[o + f] = 0.0
	st[o + GuestDraw.FLAGS] = GuestDraw.USED
	st[o + GuestDraw.SCALE] = 1.0
	st[o + GuestDraw.FRAME] = 1.0
	st[o + GuestDraw.STRIDEK] = 1.0
	st[o + GuestDraw.STATE] = Visitor.S.PAUSE
	st[o + GuestDraw.SPEED] = 1.4
	st[o + GuestDraw.TIRE] = 1.0 / 320.0
	st[o + GuestDraw.ENERGY] = 1.0
	st[o + GuestDraw.LITTER] = -1.0
	st[o + GuestDraw.LEADER] = -1.0
	st[o + GuestDraw.STANDBY] = -1.0
	st[o + GuestDraw.EYED] = -1.0
	st[o + GuestDraw.ROUTE_VER] = -1.0
	st[o + GuestDraw.FACE] = NAN


## A kernel of the test's own with the rows of `st`.
static func _kernel(st: PackedFloat64Array) -> GuestKernel:
	var k := Native.make("GuestKernel", GuestDraw.KERNEL) as GuestKernel
	k.set_gait(Gait.LEG, Gait.WALK_SWING, Gait.RUN_SWING, Gait.WALK_PACE, Gait.RUN_PACE)
	for i in st.size() / GuestDraw.ROW:
		var id: int = k.add()
		for f in GuestDraw.ROW:
			k.set_f(id, f, st[i * GuestDraw.ROW + f])
	return k


## The largest difference between the script's rows and the kernel's (relative
## above 1), and the field it is in.
static func _differ(st: PackedFloat64Array, k: GuestKernel) -> Array:
	var worst := 0.0
	var field := -1
	for i in st.size() / GuestDraw.ROW:
		var o := i * GuestDraw.ROW
		for f in GuestDraw.ROW:
			var a := st[o + f]
			var b: float = k.get_f(i, f)
			var err := absf(a - b) / maxf(1.0, absf(a))
			if is_nan(a) or is_nan(b):
				err = 0.0 if is_nan(a) and is_nan(b) else INF
			if err > worst:
				worst = err
				field = f
	return [worst, field]


func _put(i: int, field: int, value: float) -> void:
	_st[i * GuestDraw.ROW + field] = value
	_k.set_f(i, field, value)


func _flag(i: int, flag: int, on: bool) -> void:
	var o := i * GuestDraw.ROW + GuestDraw.FLAGS
	var f := int(_st[o])
	_st[o] = float((f | flag) if on else (f & ~flag))
	_k.set_f(i, GuestDraw.FLAGS, _st[o])


func _has(i: int, flag: int) -> bool:
	return int(_st[i * GuestDraw.ROW + GuestDraw.FLAGS]) & flag != 0


func _count(what: String, by := 1) -> void:
	_counts[what] = int(_counts.get(what, 0)) + by


## In the park and not gone: stepped and drawn (the kernel's `about`).
static func _about(st: PackedFloat64Array, o: int) -> bool:
	var flags := int(st[o + GuestDraw.FLAGS])
	return flags & GuestDraw.IN_PARK != 0 and flags & GuestDraw.DEAD == 0


## The row a row's field names (a leader, one they stay with), -1 if that
## guest is not about (the kernel's `other`).
static func _other(st: PackedFloat64Array, v: float) -> int:
	if not (v >= 0.0 and v < 1.0e9):
		return -1
	var id := int(v)
	if id >= st.size() / GuestDraw.ROW or not _about(st, id * GuestDraw.ROW):
		return -1
	return id


## What kind of step a row takes (the kernel's `kindOf`).
static func _kind(st: PackedFloat64Array, o: int) -> int:
	if int(st[o + GuestDraw.FLAGS]) & GuestDraw.DOWN != 0:
		return SOLO
	if st[o + GuestDraw.LEADER] >= 0.0 and _other(st, st[o + GuestDraw.LEADER]) >= 0:
		return FOLLOWER
	if st[o + GuestDraw.STANDBY] >= 0.0:
		return BY if _other(st, st[o + GuestDraw.STANDBY]) >= 0 else NONE
	return SOLO


## A kernel of our own so no park guest moves. Synchronized timers must
## drain in row order with all elapsed time and every wrapper accounted for.
func _budgets() -> void:
	var k := Native.make("GuestKernel", GuestDraw.KERNEL) as GuestKernel
	for i in 8:
		var id := k.add()
		k.set_flag(id, GuestDraw.IN_PARK, 1)
		k.set_f(id, GuestDraw.LITTER, 0.03)
		k.set_f(id, GuestDraw.ROUTE_VER, Game.map.graph_version)
	k.set_f(5, GuestDraw.STATE, Visitor.S.WAIT_BUS)
	k.set_f(6, GuestDraw.STATE, Visitor.S.WALK)
	k.set_opening(7, 0)   # a service wait, never deferred
	var done := k.step(Sim.TICK, Game.map.graph_version, 3)
	_check(done == PackedInt32Array([0, GuestDraw.WAITED, 1, GuestDraw.WAITED, 2, GuestDraw.WAITED,
			5, GuestDraw.WAITED, 6, GuestDraw.ARRIVED, 7, GuestDraw.WAITED]),
			"opening pauses are limited without delaying service, buses or arrivals")
	for i in [0, 1, 2, 5, 6, 7]:
		k.set_f(i, GuestDraw.STATE, Visitor.S.RIDE)
	done = k.step(Sim.TICK, Game.map.graph_version, 3)
	_check(done == PackedInt32Array([3, GuestDraw.WAITED, 4, GuestDraw.WAITED]), "expired pauses retry on the next tick")
	var ok := true
	for tick in 3:
		var due := k.needs(Sim.TICK, 0.5, 3)
		var want := PackedInt32Array()
		for i in 8:
			var code := GuestDraw.LITTERED if tick == 0 else 0
			if i / 3 == tick:
				code |= GuestDraw.THINKS
				ok = ok and is_equal_approx(k.get_f(i, GuestDraw.TDT), 0.5 + (tick + 1) * Sim.TICK)
			if code != 0:
				want.append(i)
				want.append(code)
		ok = ok and due == want
	_check(ok, "thought budgets preserve order, litter and time spent waiting")
	k.remove(7)
	var fresh := k.add()
	k.set_flag(fresh, GuestDraw.IN_PARK, 1)
	_check(fresh == 7 and k.step(Sim.TICK, Game.map.graph_version, 0).is_empty(),
			"a reused row starts a fresh opening pause")


# --- needs -----------------------------------------------------------------------

func _needs() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var n := 400
	var st := PackedFloat64Array()
	st.resize(n * GuestDraw.ROW)
	for i in n:
		var o := i * GuestDraw.ROW
		_blank(st, o)
		var flags := GuestDraw.USED
		if i % 23 != 0:
			flags |= GuestDraw.IN_PARK
		if i % 29 == 0:
			flags |= GuestDraw.DEAD
		if i % 7 == 0:
			flags |= GuestDraw.HIDDEN
		if i % 5 == 0:
			flags |= GuestDraw.NO_NEEDS
		if i % 31 == 0:
			flags |= GuestDraw.FROZEN
		st[o + GuestDraw.FLAGS] = flags
		st[o + GuestDraw.STATE] = rng.randi_range(0, 8)
		st[o + GuestDraw.HUNGER] = rng.randf()
		st[o + GuestDraw.THIRST] = rng.randf()
		st[o + GuestDraw.BLADDER] = rng.randf()
		st[o + GuestDraw.ENERGY] = rng.randf() * 0.3 if i % 3 == 0 else rng.randf()
		st[o + GuestDraw.TIRE] = 1.0 / rng.randf_range(230.0, 420.0)
		st[o + GuestDraw.TIME] = rng.randf_range(0.0, 400.0)
		st[o + GuestDraw.LITTER] = rng.randf_range(0.0, 3.0) if i % 4 == 0 else -1.0
		st[o + GuestDraw.THINK] = rng.randf()
	var k := _kernel(st)
	var lists_differ := 0
	var thoughts := 0
	var wrappers := 0
	var gd_usec := 0
	var k_usec := 0
	for tick in 200:
		var dt := [1.0 / 15.0, 1.0 / 60.0, 0.27, 0.004][tick % 4] as float
		var every := [0.5, 1.0, 0.75][tick % 3] as float
		var want := PackedInt32Array()
		var t0 := Time.get_ticks_usec()
		for i in n:
			var o := i * GuestDraw.ROW
			if not _about(st, o) or int(st[o + GuestDraw.FLAGS]) & GuestDraw.FROZEN != 0:
				continue
			var code := GuestDraw.needs_gd(st, o, dt, every)
			if code != 0:
				want.append(i)
				want.append(code)
				thoughts += 1 if code & GuestDraw.THINKS != 0 else 0
				wrappers += 1 if code & GuestDraw.LITTERED != 0 else 0
		gd_usec += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		var got: PackedInt32Array = k.needs(dt, every, n)
		k_usec += Time.get_ticks_usec() - t0
		if got != want:
			lists_differ += 1
		# Now and then one is handed something in a wrapper, or does something else.
		for j in 6:
			var i := rng.randi() % n
			var o := i * GuestDraw.ROW
			st[o + GuestDraw.LITTER] = rng.randf_range(0.0, 2.0)
			st[o + GuestDraw.STATE] = rng.randi_range(0, 8)
			k.set_f(i, GuestDraw.LITTER, st[o + GuestDraw.LITTER])
			k.set_f(i, GuestDraw.STATE, st[o + GuestDraw.STATE])
	var d := _differ(st, k)
	_check(thoughts > 5000 and wrappers > 300, "the made-up guests think (%d thoughts) and finish what they carry (%d wrappers)" % [thoughts, wrappers])
	_check(lists_differ == 0 and d[0] < 1e-9, "needs names the same guests and leaves the same rows (%d lists differ, worst %s, field %d)" % [lists_differ, String.num_scientific(d[0]), d[1]])
	# One guest at a time.
	var one_differ := 0
	for i in n:
		var o := i * GuestDraw.ROW
		if int(k.needs_one(i, 0.3, 0.5)) != GuestDraw.needs_gd(st, o, 0.3, 0.5):
			one_differ += 1
	d = _differ(st, k)
	_check(one_differ == 0 and d[0] < 1e-9, "and one guest's needs_one gives the same (%d differ, worst %s)" % [one_differ, String.num_scientific(d[0])])
	print("GUEST speed: needs of %d guests in GDScript %.0f us, native %.1f us" % [n, gd_usec / 200.0, k_usec / 200.0])


# --- step ------------------------------------------------------------------------

## A new route for made-up guest `i` from where they stand, for the script
## and the kernel: points, or path cells (`Visitor._walk_route`).
func _new_route(i: int) -> void:
	var map: ParkMap = Game.map
	var o := i * GuestDraw.ROW
	var span := map.n * Game.CELL
	var pts := PackedVector2Array()
	if _rng.randf() < 0.5:
		var c := map.world_to_cell(Vector3(_st[o + GuestDraw.SX], 0.0, _st[o + GuestDraw.SZ]))
		var ids := PackedInt64Array()
		var off := Vector3(_rng.randf_range(-0.6, 0.6), 0.0, _rng.randf_range(-0.6, 0.6))
		for s in _rng.randi_range(1, 14):
			var way: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][_rng.randi() % 4]
			c = (c + way).clamp(Vector2i(2, 2), Vector2i(map.n - 3, map.n - 3))
			ids.append(map.idx_v(c))
			# (As `Visitor._walk_route` did: the cell's middle and the offset, in 32 bits.)
			var mid := Vector3((c.x + 0.5) * Game.CELL, 0.0, (c.y + 0.5) * Game.CELL) + off
			pts.append(Vector2(mid.x, mid.z))
		_k.set_route_cells(i, ids, map.n, Game.CELL, off.x, off.z)
		_count("routes by cells")
	else:
		var p := Vector2(_st[o + GuestDraw.SX], _st[o + GuestDraw.SZ])
		var pts3 := PackedVector3Array()
		for s in _rng.randi_range(1, 10):
			p += Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.3, 6.0)
			p = p.clamp(Vector2(4.0, 4.0), Vector2(span - 4.0, span - 4.0))
			pts.append(p)
			pts3.append(Vector3(p.x, 0.0, p.y))
		_k.set_route(i, pts3)
	_routes[i] = pts
	_st[o + GuestDraw.ROUTE_N] = pts.size()
	_put(i, GuestDraw.ROUTE_VER, _version)


func _no_route(i: int) -> void:
	_routes[i] = PackedVector2Array()
	_st[i * GuestDraw.ROW + GuestDraw.ROUTE_N] = 0.0
	_k.clear_route(i)


## What made-up guest `i` is doing, and with them those who follow (as
## `Party.sync` copies it).
func _state(i: int, s: int) -> void:
	_put(i, GuestDraw.STATE, s)
	for j in CROWD:
		if int(_st[j * GuestDraw.ROW + GuestDraw.LEADER]) == i and _st[j * GuestDraw.ROW + GuestDraw.LEADER] >= 0.0 and not _has(j, GuestDraw.DOWN):
			_put(j, GuestDraw.STATE, s)


## `GuestKernel.step` in GDScript, on `_st`: the three passes in its order.
func _step_gd(dt: float) -> PackedInt32Array:
	var map: ParkMap = Game.map
	var st := _st
	var codes := PackedInt32Array()
	codes.resize(CROWD)
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o):
			continue
		st[o + GuestDraw.PX] = st[o + GuestDraw.SX]
		st[o + GuestDraw.PY] = st[o + GuestDraw.SY]
		st[o + GuestDraw.PZ] = st[o + GuestDraw.SZ]
		if _has(i, GuestDraw.FROZEN) or _kind(st, o) != SOLO:
			continue
		codes[i] = GuestDraw.step_gd(st, o, _routes[i], dt, _version, map)
		GuestDraw.turn_head_gd(st, o, dt)
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o) or _has(i, GuestDraw.FROZEN) or _kind(st, o) != BY:
			continue
		var down := _other(st, st[o + GuestDraw.STANDBY]) * GuestDraw.ROW
		GuestDraw.stand_by_gd(st, o, st[down + GuestDraw.SX], st[down + GuestDraw.SZ], dt, map)
		GuestDraw.turn_head_gd(st, o, dt)
		_count("ticks by one who is down")
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o) or _has(i, GuestDraw.FROZEN) or _kind(st, o) != FOLLOWER:
			continue
		GuestDraw.follow_row_gd(st, o, st, _other(st, st[o + GuestDraw.LEADER]) * GuestDraw.ROW, dt, map)
		if int(st[o + GuestDraw.FLAGS]) & GuestDraw.PACING != 0:
			_count("ticks keeping up")
	var out := PackedInt32Array()
	for i in CROWD:
		if codes[i] != 0:
			out.append(i)
			out.append(codes[i])
	return out


## One tick of the made-up crowd in both, and what each answer leads to
## (decided the same for both). True if the kernel named the same guests.
func _tick(dt: float) -> bool:
	var t0 := Time.get_ticks_usec()
	var want := _step_gd(dt)
	_gd_usec += Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	var got: PackedInt32Array = _k.step(dt, _version, CROWD)
	_k_usec += Time.get_ticks_usec() - t0
	for j in range(0, want.size(), 2):
		var i := want[j]
		var code := want[j + 1]
		if code & GuestDraw.REROUTE != 0:
			_count("rerouted")
			if _rng.randf() < 0.2:
				_no_route(i)
			else:
				_new_route(i)
		elif code & GuestDraw.ARRIVED != 0:
			_count("arrived")
			if _rng.randf() < 0.5:
				_new_route(i)
			else:
				_state(i, [Visitor.S.PAUSE, Visitor.S.USE, Visitor.S.QUEUE, Visitor.S.WAIT_BUS][_rng.randi() % 4])
				_put(i, GuestDraw.WAIT, _rng.randf_range(0.2, 3.0))
		elif code & GuestDraw.WAITED != 0:
			_count("waited")
			_state(i, [Visitor.S.WALK, Visitor.S.WALK, Visitor.S.LEAVE, Visitor.S.FLEE][_rng.randi() % 4])
			_new_route(i)
		elif code & GuestDraw.TREATED != 0:
			_count("treated")
			_flag(i, GuestDraw.DOWN, false)
			_put(i, GuestDraw.ROTX, 0.0)
			_state(i, Visitor.S.WALK)
			_new_route(i)
		elif code & GuestDraw.LOST != 0:
			_count("lost the way")
			_put(i, GuestDraw.STATE, Visitor.S.DOWN)
	return got == want


## Things that happen to the made-up crowd between ticks, the same in both.
func _events(tick: int) -> void:
	var map: ParkMap = Game.map
	if tick % 40 == 39:
		_version += 1    # the paths changed
	for e in 3:
		var i := _rng.randi() % CROWD
		var o := i * GuestDraw.ROW
		if not _about(_st, o):
			continue
		var lead := _other(_st, _st[o + GuestDraw.LEADER])
		match _rng.randi() % 12:
			0, 1:
				if lead >= 0 and not _has(i, GuestDraw.DOWN):
					_flag(i, GuestDraw.HIDDEN, not _has(i, GuestDraw.HIDDEN))
			2, 3:
				# Collapses. The leader (if another leads) stays by them.
				if not _has(i, GuestDraw.DOWN):
					_flag(i, GuestDraw.DOWN, true)
					_put(i, GuestDraw.STATE, Visitor.S.DOWN)
					_put(i, GuestDraw.ROTX, -1.45)
					_no_route(i)
					if lead >= 0 and not _has(lead, GuestDraw.DOWN):
						_no_route(lead)
						_put(lead, GuestDraw.STANDBY, i)
						_state(lead, Visitor.S.USE)
			4, 5:
				# A patient is helped along to the clinic, is treated there, or
				# is left in no state of a patient's.
				if _has(i, GuestDraw.DOWN):
					match _rng.randi() % 4:
						0, 1:
							_put(i, GuestDraw.STATE, Visitor.S.WALK)
							_new_route(i)
						2:
							_put(i, GuestDraw.STATE, Visitor.S.USE)
							_put(i, GuestDraw.WAIT, _rng.randf_range(0.2, 2.0))
						3:
							_put(i, GuestDraw.STATE, Visitor.S.PAUSE)
			6:
				_flag(i, GuestDraw.HURRY, not _has(i, GuestDraw.HURRY))
				# One in a while is stopped by hand, or let go again.
				if tick % 4 == 0:
					_flag(i, GuestDraw.FROZEN, not _has(i, GuestDraw.FROZEN))
					_count("stopped by hand")
			7:
				# Put somewhere else (a jump: there now and a tick ago).
				var p := Vector3(_rng.randf_range(30.0, 200.0), 0.0, _rng.randf_range(30.0, 200.0))
				p.y = map.ground_y(p.x, p.z)
				_k.place(i, p)
				for a in 3:
					_st[o + GuestDraw.SX + a] = p[a]
					_st[o + GuestDraw.PX + a] = p[a]
			8:
				if tick % 16 == 0:
					_flag(i, GuestDraw.DEAD, true)
					_count("gone")
			9:
				if tick % 24 == 0:
					_flag(i, GuestDraw.IN_PARK, false)
					_count("gone")
			10:
				# Names a leader who is no row at all, or nobody.
				if lead >= 0 and tick % 8 == 0:
					_put(i, GuestDraw.LEADER, 100000.0 if tick % 16 == 0 else -1.0)
			11:
				# Whoever stayed by someone moves on.
				if _st[o + GuestDraw.STANDBY] >= 0.0:
					_put(i, GuestDraw.STANDBY, -1.0)
					_state(i, Visitor.S.WALK)
					_new_route(i)


func _steps() -> void:
	var map: ParkMap = Game.map
	_rng.seed = 31
	var span := map.n * Game.CELL
	_st.resize(CROWD * GuestDraw.ROW)
	_routes.clear()
	var i := 0
	while i < CROWD:
		# A party: a leader and up to four who follow.
		var size := mini(CROWD - i, [1, 2, 2, 3, 4, 5][_rng.randi() % 6])
		var at := Vector2(_rng.randf_range(30.0, span - 30.0), _rng.randf_range(30.0, span - 30.0))
		for m in size:
			var o := (i + m) * GuestDraw.ROW
			_blank(_st, o)
			_st[o + GuestDraw.FLAGS] = GuestDraw.USED | GuestDraw.IN_PARK | (GuestDraw.GROUP if size > 1 else 0)
			var p := at + (Vector2(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5)) if m > 0 else Vector2.ZERO)
			_st[o + GuestDraw.SX] = p.x
			_st[o + GuestDraw.SY] = map.ground_y(p.x, p.y)
			_st[o + GuestDraw.SZ] = p.y
			for a in 3:
				_st[o + GuestDraw.PX + a] = _st[o + GuestDraw.SX + a]
			_st[o + GuestDraw.SYAW] = _rng.randf_range(-PI, PI)
			_st[o + GuestDraw.HEAD] = _rng.randf_range(-PI, PI)
			_st[o + GuestDraw.SPEED] = _rng.randf_range(1.0, 1.5)
			_st[o + GuestDraw.ENERGY] = 0.1 if _rng.randf() < 0.15 else _rng.randf_range(0.3, 1.0)
			_st[o + GuestDraw.SCALE] = _rng.randf_range(0.6, 1.1)
			_st[o + GuestDraw.FRAME] = _rng.randf_range(0.85, 1.2)
			_st[o + GuestDraw.STRIDEK] = _rng.randf_range(0.8, 1.1)
			_st[o + GuestDraw.VARIANT] = _rng.randi_range(0, 5)
			if m > 0:
				var slot: Vector3 = Party.BESIDE if size == 2 else Party.SLOTS[m - 1]
				_st[o + GuestDraw.LEADER] = i
				_st[o + GuestDraw.SLOTX] = slot.x
				_st[o + GuestDraw.SLOTZ] = slot.z
			_routes.append(PackedVector2Array())
		i += size
	_k = _kernel(_st)
	# What each party is doing to begin with.
	for j in CROWD:
		if _st[j * GuestDraw.ROW + GuestDraw.LEADER] >= 0.0:
			continue
		match _rng.randi() % 10:
			0, 1, 2, 3, 4:
				_state(j, Visitor.S.WALK)
				_new_route(j)
			5:
				_state(j, Visitor.S.LEAVE)
				_new_route(j)
			6:
				_state(j, Visitor.S.FLEE)
				_new_route(j)
			7:
				_state(j, Visitor.S.PAUSE)
				_put(j, GuestDraw.WAIT, _rng.randf_range(0.5, 4.0))
			8:
				_state(j, [Visitor.S.USE, Visitor.S.QUEUE, Visitor.S.WAIT_BUS][_rng.randi() % 3])
				_put(j, GuestDraw.WAIT, _rng.randf_range(0.5, 4.0))
			9:
				_state(j, Visitor.S.RIDE)
	var lists_differ := 0
	var worst := 0.0
	var worst_field := -1
	for tick in TICKS:
		var dt := [1.0 / 15.0, 1.0 / 60.0, 0.27, 0.004][tick % 4] as float
		if not _tick(dt):
			lists_differ += 1
		_events(tick)
		if tick % 8 == 7 or tick == TICKS - 1:
			var d := _differ(_st, _k)
			if d[0] > worst:
				worst = d[0]
				worst_field = d[1]
	# What is left of each route.
	var routes_differ := 0
	for j in CROWD:
		var left: PackedVector3Array = _k.route(j)
		var same := left.size() == _routes[j].size()
		for p in (left.size() if same else 0):
			same = same and left[p].x == _routes[j][p].x and left[p].z == _routes[j][p].y
		if not same:
			routes_differ += 1
	_check(int(_counts.get("arrived", 0)) > 100 and int(_counts.get("waited", 0)) > 50 and int(_counts.get("rerouted", 0)) > 20 and int(_counts.get("routes by cells", 0)) > 50,
			"the made-up crowd walks its routes (%d arrived, %d rerouted, %d routes along cells) and waits (%d)" % [_counts.get("arrived", 0), _counts.get("rerouted", 0), _counts.get("routes by cells", 0), _counts.get("waited", 0)])
	_check(int(_counts.get("treated", 0)) > 0 and int(_counts.get("lost the way", 0)) > 0 and int(_counts.get("ticks by one who is down", 0)) > 100 and int(_counts.get("ticks keeping up", 0)) > 5000 and int(_counts.get("gone", 0)) > 3 and int(_counts.get("stopped by hand", 0)) > 3,
			"with patients (%d treated, %d lost), leaders who stay by them (%d ticks), followers keeping up (%d ticks), guests who go (%d) and guests stopped by hand (%d times)" % [_counts.get("treated", 0), _counts.get("lost the way", 0), _counts.get("ticks by one who is down", 0), _counts.get("ticks keeping up", 0), _counts.get("gone", 0), _counts.get("stopped by hand", 0)])
	_check(lists_differ == 0, "step names the same guests every tick (%d of %d lists differ)" % [lists_differ, TICKS])
	_check(worst < 1e-9, "and leaves the same rows (worst %s, field %d)" % [String.num_scientific(worst), worst_field])
	_check(routes_differ == 0, "and the same of every route (%d differ)" % routes_differ)
	print("GUEST speed: step of %d guests in GDScript %.0f us, native %.1f us" % [CROWD, float(_gd_usec) / TICKS, float(_k_usec) / TICKS])
	# One guest at a time: whichever step it is, and each alone.
	_gd_usec = 0
	_k_usec = 0
	var one_differ := 0
	for j in CROWD:
		var o := j * GuestDraw.ROW
		if not _about(_st, o):
			continue
		for a in 3:
			_st[o + GuestDraw.PX + a] = _st[o + GuestDraw.SX + a]
		var want := 0
		var got := 0
		match j % 4:
			0, 1:
				match _kind(_st, o):
					SOLO:
						want = GuestDraw.step_gd(_st, o, _routes[j], 0.2, _version, map)
						GuestDraw.turn_head_gd(_st, o, 0.2)
					BY:
						var down := _other(_st, _st[o + GuestDraw.STANDBY]) * GuestDraw.ROW
						GuestDraw.stand_by_gd(_st, o, _st[down + GuestDraw.SX], _st[down + GuestDraw.SZ], 0.2, map)
						GuestDraw.turn_head_gd(_st, o, 0.2)
					FOLLOWER:
						GuestDraw.follow_row_gd(_st, o, _st, _other(_st, _st[o + GuestDraw.LEADER]) * GuestDraw.ROW, 0.2, map)
				got = _k.step_one(j, 0.2, _version)
			2:
				want = GuestDraw.walk_gd(_st, o, _routes[j], 0.2, _version, map)
				GuestDraw.turn_head_gd(_st, o, 0.2)
				got = _k.walk_one(j, 0.2, _version)
			3:
				var lead := _other(_st, _st[o + GuestDraw.LEADER])
				if lead >= 0:
					GuestDraw.follow_row_gd(_st, o, _st, lead * GuestDraw.ROW, 0.2, map)
				_k.follow_one(j, 0.2)
		if want != got:
			one_differ += 1
	var d1 := _differ(_st, _k)
	_check(one_differ == 0 and d1[0] < 1e-9, "one guest's step_one, walk_one and follow_one give the same (%d differ, worst %s, field %d)" % [one_differ, String.num_scientific(d1[0]), d1[1]])


## Walk south across the demo's service road. Find the curb from the map so
## the test still crosses the first lane when the road's width changes.
func _crossing() -> void:
	var map: ParkMap = Game.map
	var lane := Vector3.ZERO
	for i in map.road.size():
		if map.road[i] == 0:
			continue
		var c := map.cell_of(i)
		if not map.is_road(c + Vector2i.UP) and map.is_road(c + Vector2i.LEFT * 5) and not map.is_over(c):
			lane = map.cell_center(c)
			break
	if lane == Vector3.ZERO:
		_check(false, "a road with room for an approaching vehicle")
		return
	var curb := lane + Vector3.FORWARD * (Game.CELL * 0.5 + 0.05)
	var k := Native.make("GuestKernel", GuestDraw.KERNEL) as GuestKernel
	var id: int = k.add()
	k.set_flag(id, GuestDraw.IN_PARK, 1)
	k.set_f(id, GuestDraw.STATE, Visitor.S.WALK)
	k.set_f(id, GuestDraw.ROUTE_VER, map.graph_version)
	k.set_route(id, PackedVector3Array([lane]))
	var stride: float = k.get_f(id, GuestDraw.SPEED) * Sim.TICK
	for speed: float in [0.0, 0.99, -4.0]:
		k.place(id, curb)
		k.set_traffic(PackedFloat64Array([lane.x - 10.0, lane.z, speed, 0.0, 1.0]))
		k.step(Sim.TICK, map.graph_version, CROWD)
		_check(is_equal_approx(k.get_f(id, GuestDraw.SZ) - curb.z, stride), "crosses normally with the vehicle moving at %.2f m/s" % speed)
	k.place(id, curb)
	k.set_traffic(PackedFloat64Array([lane.x - 18.1, lane.z, 4.0, 0.0, 1.0]))
	k.step(Sim.TICK, map.graph_version, CROWD)
	_check(is_equal_approx(k.get_f(id, GuestDraw.SZ) - curb.z, stride), "traffic beyond 18 m does not hold the guest")
	# Stand a full cell back. Only the next route point is in the lane.
	k.place(id, lane + Vector3.FORWARD * Game.CELL)
	k.set_traffic(PackedFloat64Array([lane.x - 10.0, lane.z, 1.0, 0.0, 0.9]))
	k.step_one(id, Sim.TICK, map.graph_version)
	_check(k.get_f(id, GuestDraw.SZ) == lane.z - Game.CELL, "yields before reaching the vehicle's path")
	k.set_traffic(PackedFloat64Array())
	k.step_one(id, Sim.TICK, map.graph_version)
	_check(k.get_f(id, GuestDraw.CURB_WAIT) == 0.0, "the wait ends when traffic clears")
	k.place(id, curb)
	k.set_traffic(PackedFloat64Array([lane.x + 8.0, lane.z, 4.0, 0.0, 1.0,
			lane.x - 10.0, lane.z, 4.0, 0.0, 1.0]))
	for tick in floori(3.5 / Sim.TICK):
		k.step(Sim.TICK, map.graph_version, CROWD)
	_check(k.get_f(id, GuestDraw.SZ) == curb.z, "waits at the curb for approaching traffic")
	k.step(Sim.TICK, map.graph_version, CROWD)
	_check(is_equal_approx(k.get_f(id, GuestDraw.SZ) - curb.z, stride * 1.45), "hurries onto the road at the 3.5 s limit")
	k.walk_one(id, Sim.TICK, map.graph_version)
	_check(is_equal_approx(k.get_f(id, GuestDraw.SZ) - curb.z, 2.0 * stride * 1.45), "keeps hurrying while in the lane")
	k.set_traffic(PackedFloat64Array())
	k.place(id, curb)
	k.step(Sim.TICK, map.graph_version, CROWD)
	_check(is_equal_approx(k.get_f(id, GuestDraw.SZ) - curb.z, stride), "an empty traffic list restores the normal step")


# --- index, blocks ---------------------------------------------------------------

func _cells() -> void:
	var map: ParkMap = Game.map
	var st := _st
	# A knot of them in a few cells, some on the very same spot.
	var spot := Vector2(120.3, 96.7)
	for i in 90:
		var p := spot + (Vector2(_rng.randf_range(-2.0, 2.0), _rng.randf_range(-2.0, 2.0)) if i >= 12 else Vector2.ZERO)
		_put(i, GuestDraw.SX, p.x)
		_put(i, GuestDraw.SZ, p.y)
	var side: int = map.n
	var inv := 1.0 / Game.CELL
	var cells := {}
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o) or int(st[o + GuestDraw.FLAGS]) & GuestDraw.HIDDEN != 0:
			continue
		st[o + GuestDraw.PTX] = 0.0
		st[o + GuestDraw.PTZ] = 0.0
		var key := clampi(int(st[o + GuestDraw.SZ] * inv), 0, side - 1) * side + clampi(int(st[o + GuestDraw.SX] * inv), 0, side - 1)
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(i)
	var pushed := 0
	for key: int in cells:
		var ids: Array = cells[key]
		var m := mini(ids.size(), 8)
		for a in m:
			for b in range(a + 1, m):
				GuestDraw.push_gd(st, ids[a], ids[b], ParkSim.PERSONAL_SPACE, ParkSim.PUSH_MAX)
	for i in CROWD:
		if st[i * GuestDraw.ROW + GuestDraw.PTX] != 0.0:
			pushed += 1
	_k.index(side, Game.CELL, ParkSim.PERSONAL_SPACE, ParkSim.PUSH_MAX)
	var lists_differ := 0
	for key: int in cells:
		if _k.cell_count(key) != (cells[key] as Array).size() or Array(_k.cell_ids(key)) != cells[key]:
			lists_differ += 1
	var empty_ok := _k.cell_count(0) == 0 and _k.cell_ids(0).is_empty() and _k.cell_count(-5) == 0 and _k.cell_count(side * side + 9) == 0
	var d := _differ(st, _k)
	_check(pushed > 20 and cells.size() > 50, "the made-up crowd stands in %d cells and %d of them are eased apart" % [cells.size(), pushed])
	_check(lists_differ == 0 and empty_ok and d[0] < 1e-9, "index lists the same guests a cell and eases them the same (%d cells differ, worst %s)" % [lists_differ, String.num_scientific(d[0])])
	# The crowd's count, in blocks (`ParkSim.count_crowds` as it was).
	var blocks := ceili(float(side) / ParkSim.CROWD_BLOCK)
	var want := PackedInt32Array()
	want.resize(blocks * blocks)
	var scale := 1.0 / (Game.CELL * ParkSim.CROWD_BLOCK)
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o) or int(st[o + GuestDraw.FLAGS]) & GuestDraw.HIDDEN != 0:
			continue
		want[clampi(int(st[o + GuestDraw.SZ] * scale), 0, blocks - 1) * blocks + clampi(int(st[o + GuestDraw.SX] * scale), 0, blocks - 1)] += 1
	_check(_k.blocks(blocks, Game.CELL * ParkSim.CROWD_BLOCK) == want, "blocks counts the crowd as the script did")
	# Forgetting the cells.
	_k.index(0, 0.0, 0.0, 0.0)
	var some: int = cells.keys()[0]
	_check(_k.cell_count(some) == 0, "and the cells are forgotten when asked")
	_k.index(side, Game.CELL, ParkSim.PERSONAL_SPACE, ParkSim.PUSH_MAX)


# --- draw ------------------------------------------------------------------------

## `GuestKernel.draw` in GDScript, on `_st`.
func _draw_gd(dt: float, alpha: float, eye: Vector3, far2: float, reach2: float, eyes: PackedFloat32Array) -> PackedInt32Array:
	var map: ParkMap = Game.map
	var st := _st
	var sums := PackedFloat64Array()
	sums.resize(CROWD * 3)
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o):
			continue
		var flags := int(st[o + GuestDraw.FLAGS])
		if flags & GuestDraw.GROUP == 0 or flags & GuestDraw.DRAWN == 0:
			continue
		var lead := st[o + GuestDraw.LEADER]
		var key := int(lead) if lead >= 0.0 and lead < CROWD else i
		sums[key * 3] += st[o + GuestDraw.DX]
		sums[key * 3 + 1] += st[o + GuestDraw.DZ]
		sums[key * 3 + 2] += 1.0
	var has_eye := absf(eye.x) < 1.0e30 and absf(eye.y) < 1.0e30 and absf(eye.z) < 1.0e30
	var out := PackedInt32Array()
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o):
			continue
		var flags := int(st[o + GuestDraw.FLAGS])
		if flags & GuestDraw.FROZEN != 0 or flags & GuestDraw.BUS_WALK != 0:
			continue
		if flags & GuestDraw.SPECIAL != 0:
			# The script's own: every frame near the camera, one frame in
			# FAR_EVERY (FAR) beyond `far2` of it. (The kernel counts the
			# frame it is about to draw.)
			var code := GuestDraw.BY_SCRIPT
			if has_eye:
				var ex := st[o + GuestDraw.DX] - eye.x
				var ey := st[o + GuestDraw.DY] - eye.y
				var ez := st[o + GuestDraw.DZ] - eye.z
				if ex * ex + ey * ey + ez * ez > far2:
					code = (GuestDraw.BY_SCRIPT | GuestDraw.FAR) if (_k.frame_count() + 1 + i) % GuestDraw.FAR_EVERY == 0 else 0
			if code != 0:
				out.append(i)
				out.append(code)
			continue
		if flags & GuestDraw.HIDDEN != 0:
			st[o + GuestDraw.FLAGS] = float(flags & ~GuestDraw.DRAWN)
			st[o + GuestDraw.STRIDE] = 0.0
			_count("frames hidden")
			continue
		if has_eye:
			var ex := st[o + GuestDraw.SX] - eye.x
			var ey := st[o + GuestDraw.SY] - eye.y
			var ez := st[o + GuestDraw.SZ] - eye.z
			if ex * ex + ey * ey + ez * ez > reach2:
				# Too far to be seen: kept where the simulation has them.
				for a in 3:
					st[o + GuestDraw.DX + a] = st[o + GuestDraw.SX + a]
				st[o + GuestDraw.DYAW] = st[o + GuestDraw.SYAW]
				st[o + GuestDraw.WYAW] = st[o + GuestDraw.SYAW]
				for f: int in [GuestDraw.PLX, GuestDraw.PLZ, GuestDraw.PUSHX, GuestDraw.PUSHZ, GuestDraw.PACE, GuestDraw.STRIDE]:
					st[o + f] = 0.0
				st[o + GuestDraw.FLAGS] = float(flags | GuestDraw.DRAWN)
				_count("frames out of reach")
				continue
		var many := false
		var cx := 0.0
		var cz := 0.0
		if flags & GuestDraw.GROUP != 0:
			var lead := st[o + GuestDraw.LEADER]
			var key := int(lead) if lead >= 0.0 and lead < CROWD else i
			many = sums[key * 3 + 2] > 1.0
			if many:
				cx = sums[key * 3] / sums[key * 3 + 2]
				cz = sums[key * 3 + 1] / sums[key * 3 + 2]
		var code := GuestDraw.draw_gd(st, o, i, dt, alpha, eye, far2, eyes, cx, cz, many, map)
		if st[o + GuestDraw.HEADK] > 0.0:
			_count("frames turned to an animal")
		if code != 0:
			out.append(i)
			out.append(code)
	return out


## The former script pose decision applied to a made-up row.
static func _pose_gd(st: PackedFloat64Array, i: int, stops: int, eyes: PackedFloat32Array) -> int:
	var o := i * GuestDraw.ROW
	var state := int(st[o + GuestDraw.STATE])
	var flags := int(st[o + GuestDraw.FLAGS])
	if st[o + GuestDraw.ROTX] != 0.0 or state == Visitor.S.DOWN or flags & GuestDraw.DOWN or state == Visitor.S.FLEE:
		return Person.POSE_NONE
	var h := hash(i * 31 + stops * 977)
	if flags & GuestDraw.HURRY:
		return [Person.POSE_FOLDED, Person.POSE_SHADE, Person.POSE_FOLDED][h % 3]
	var e := int(st[o + GuestDraw.EYED])
	var choice: Array
	if state == Visitor.S.PAUSE and e >= 0 and e * 2 < eyes.size() and not is_nan(eyes[e * 2]):
		match i % 4:
			1: choice = [Person.POSE_POINT, Person.POSE_CHEER, Person.POSE_POINT, Person.POSE_NONE, Person.POSE_SHADE]
			2: choice = [Person.POSE_BEHIND, Person.POSE_SHADE, Person.POSE_FOLDED, Person.POSE_POINT, Person.POSE_NONE, Person.POSE_HIPS]
			3: choice = [Person.POSE_CAMERA, Person.POSE_CAMERA, Person.POSE_POINT, Person.POSE_SHADE]
			_: choice = [Person.POSE_CAMERA, Person.POSE_POINT, Person.POSE_SHADE, Person.POSE_HIPS, Person.POSE_FOLDED, Person.POSE_NONE, Person.POSE_CAMERA]
	else:
		match i % 4:
			1: choice = [Person.POSE_NONE, Person.POSE_NONE, Person.POSE_HIPS]
			2: choice = [Person.POSE_BEHIND, Person.POSE_NONE, Person.POSE_FOLDED, Person.POSE_HIPS]
			_: choice = [Person.POSE_NONE, Person.POSE_HIPS, Person.POSE_FOLDED, Person.POSE_NONE, Person.POSE_NONE]
	return choice[h % choice.size()]


func _draws() -> void:
	var st := _st
	# Animals to watch: one for every third guest, near them or a long way
	# off. A few have gone, and a few guests name one that never was.
	var eyes := PackedFloat32Array()
	var watchers := CROWD / 3
	eyes.resize(watchers * 2)
	for s in watchers:
		var near := s * 3 * GuestDraw.ROW
		var off := 30.0 if s % 4 != 0 else 200.0
		eyes[s * 2] = st[near + GuestDraw.SX] + _rng.randf_range(-off, off)
		eyes[s * 2 + 1] = st[near + GuestDraw.SZ] + _rng.randf_range(-off, off)
		_k.set_eye(s, eyes[s * 2], eyes[s * 2 + 1])
		if s % 10 == 9:
			eyes[s * 2] = NAN
			eyes[s * 2 + 1] = NAN
			_k.clear_eye(s)
	var stops := PackedInt32Array()
	stops.resize(CROWD)
	for i in CROWD:
		_k.set_crowd(i, i, i % 4)
		if i % 31 == 0:
			_flag(i, GuestDraw.SPECIAL, true)
		if i % 37 == 0:
			_flag(i, GuestDraw.HIDDEN, true)
			_flag(i, GuestDraw.BUS_WALK, true)
		if i % 3 == 0:
			_put(i, GuestDraw.EYED, i / 3 if i % 21 != 0 else 100000)
		if i % 13 == 0:
			_put(i, GuestDraw.ROTX, -1.45)
	# Half the parties of the knot of `_cells` stop for a while: to watch, in a
	# queue, at a bus stop.
	for i in 90:
		if st[i * GuestDraw.ROW + GuestDraw.LEADER] < 0.0 and i % 2 == 0 and not _has(i, GuestDraw.DOWN) and st[i * GuestDraw.ROW + GuestDraw.STANDBY] < 0.0:
			_no_route(i)
			_state(i, [Visitor.S.PAUSE, Visitor.S.PAUSE, Visitor.S.QUEUE, Visitor.S.WAIT_BUS][_rng.randi() % 4])
			_put(i, GuestDraw.WAIT, 30.0)
	# The camera stands over that knot: most of the crowd is beyond its reach.
	var cam := Vector3(120.0, 40.0, 97.0)
	var far2 := 60.0 * 60.0
	var reach2 := 170.0 * 170.0
	var lists_differ := 0
	var worst := 0.0
	var worst_field := -1
	var gd_usec := 0
	var k_usec := 0
	var frames := 200
	for frame in frames:
		if frame % 4 == 0:
			_tick(1.0 / 15.0)
			if frame % 16 == 0:
				_events(frame)
		var alpha := [0.25, 0.5, 0.75, 1.0, 0.0][frame % 5] as float
		var dt := [1.0 / 60.0, 1.0 / 30.0, 0.004, 1.0 / 15.0][frame % 4] as float
		var eye := Vector3.INF if frame % 50 >= 45 else cam
		var t0 := Time.get_ticks_usec()
		var want := _draw_gd(dt, alpha, eye, far2, reach2, eyes)
		gd_usec += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		var got: PackedInt32Array = _k.draw(dt, alpha, eye, far2, reach2, eyes)
		k_usec += Time.get_ticks_usec() - t0
		# Only a guest at a deck, a seat or play comes back to the script.
		var special := PackedInt32Array()
		for j in range(0, want.size(), 2):
			var i := want[j]
			var code := want[j + 1]
			if code & GuestDraw.BY_SCRIPT != 0:
				_count("frames by the script")
				special.append(i)
				special.append(code)
				continue
			if code & GuestDraw.CHOOSE_POSE != 0:
				_count("poses")
				stops[i] += 1
				st[i * GuestDraw.ROW + GuestDraw.POSE] = _pose_gd(st, i, stops[i], eyes)
			if code & GuestDraw.ASK_PLACE != 0:
				_count("places")
				# Their own place in the crowd (exact for some, facing a way of
				# its own), now and then another.
				var firm := i % 5 == 0
				var shift := _rng.randf_range(-0.3, 0.3) if _rng.randf() < 0.1 else 0.0
				_flag(i, GuestDraw.FIRM, firm)
				_put(i, GuestDraw.PLACEX, float((i * 37) % 19 - 9) * 0.1 + shift)
				_put(i, GuestDraw.PLACEZ, float((i * 53) % 17 - 8) * 0.1)
				_put(i, GuestDraw.FACE, float(i % 7) - 3.0 if firm else NAN)
		if got != special:
			lists_differ += 1
		if frame % 10 == 9 or frame == frames - 1:
			var d := _differ(st, _k)
			if d[0] > worst:
				worst = d[0]
				worst_field = d[1]
	var walked := 0.0
	for i in CROWD:
		walked += st[i * GuestDraw.ROW + GuestDraw.PHASE]
	_check(walked > 1000.0 and int(_counts.get("poses", 0)) > 100 and int(_counts.get("places", 0)) > 500 and int(_counts.get("frames turned to an animal", 0)) > 200,
			"the made-up crowd is drawn walking (%.0f radians of stride), stopping (%d poses), in places (%d asked) and turning to animals (%d frames)" % [walked, _counts.get("poses", 0), _counts.get("places", 0), _counts.get("frames turned to an animal", 0)])
	_check(int(_counts.get("frames hidden", 0)) > 200 and int(_counts.get("frames out of reach", 0)) > 2000 and int(_counts.get("frames by the script", 0)) > 500,
			"with guests hidden (%d frames), beyond reach (%d) and drawn by the script (%d)" % [_counts.get("frames hidden", 0), _counts.get("frames out of reach", 0), _counts.get("frames by the script", 0)])
	_check(lists_differ == 0, "draw names the same guests every frame (%d of %d lists differ)" % [lists_differ, frames])
	_check(worst < 1e-9, "and leaves the same rows (worst %s, field %d)" % [String.num_scientific(worst), worst_field])
	print("GUEST speed: draw of %d guests in GDScript %.0f us, native %.1f us" % [CROWD, float(gd_usec) / frames, float(k_usec) / frames])
	# Nobody beyond reach stops being drawn: whether a guest is on the ground
	# must not depend on the camera.
	var undrawn := 0
	for i in CROWD:
		var o := i * GuestDraw.ROW
		var flags := int(st[o + GuestDraw.FLAGS])
		if _about(st, o) and flags & (GuestDraw.HIDDEN | GuestDraw.SPECIAL | GuestDraw.BUS_WALK | GuestDraw.FROZEN) == 0 and flags & GuestDraw.DRAWN == 0:
			undrawn += 1
	_check(undrawn == 0, "everyone on the ground is drawn, near the camera or not (%d are not)" % undrawn)
	# One guest at a time (`Visitor._present`).
	var one_differ := 0
	for i in CROWD:
		var o := i * GuestDraw.ROW
		if not _about(st, o):
			continue
		var n := i % 4
		# CrowdTest checks the actual places on paving and in queues.
		_put(i, GuestDraw.PLACE_T, 1.0)
		var want := GuestDraw.draw_gd(st, o, i, 0.05, 0.5, cam, far2, eyes, 118.0, 95.0, n > 1, Game.map)
		if want & GuestDraw.CHOOSE_POSE:
			stops[i] += 1
			st[o + GuestDraw.POSE] = _pose_gd(st, i, stops[i], eyes)
		_k.draw_one(i, 0.05, 0.5, cam, far2, 118.0, 95.0, n, eyes)
		if int(_k.get_f(i, GuestDraw.POSE)) != int(st[o + GuestDraw.POSE]):
			one_differ += 1
	var d1 := _differ(st, _k)
	_check(one_differ == 0 and d1[0] < 1e-9, "one guest's draw_one gives the same (%d differ, worst %s, field %d)" % [one_differ, String.num_scientific(d1[0]), d1[1]])


# --- present, follow, render -----------------------------------------------------

## Rows for made-up guests, as `GuestDraw.add` and `Visitor.sync_draw` leave them.
func _rows() -> PackedFloat64Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var st := PackedFloat64Array()
	st.resize(GUESTS * GuestDraw.ROW)
	for i in GUESTS:
		var o := i * GuestDraw.ROW
		_blank(st, o)
		st[o + GuestDraw.FLAGS] = GuestDraw.USED | GuestDraw.IN_PARK
		st[o + GuestDraw.SCALE] = rng.randf_range(0.6, 1.1)
		st[o + GuestDraw.FRAME] = rng.randf_range(0.85, 1.2)
		st[o + GuestDraw.STRIDEK] = rng.randf_range(0.8, 1.1)
		st[o + GuestDraw.ZA] = rng.randi_range(0, 1023)
		st[o + GuestDraw.WA] = rng.randi_range(0, 63)
		st[o + GuestDraw.POSE] = rng.randi_range(0, 5)
		st[o + GuestDraw.VARIANT] = rng.randi_range(0, 5)
	return st


## Steps every made-up guest FRAMES times through `present` in both and
## compares the rows.
func _presents(st: PackedFloat64Array, k: GuestKernel) -> void:
	var map: ParkMap = Game.map
	var t: Terrain = Game.terrain
	# A patch of bridge deck over the ground for some of them to be drawn on.
	var patch: Array[int] = []
	var old_bridge := map.bridge.duplicate()
	var old_deck := map.deck.duplicate()
	for z in range(40, 46):
		for x in range(40, 52):
			var i := map.idx(x, z)
			map.bridge[i] = ParkMap.BRIDGE_FOOT
			map.deck[i] = t.cell_height(Vector2i(x, z)) + 2.0
			patch.append(i)
	map.bridge_rev += 1
	map.touch()    # written by hand: the library's map is told
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var span := t.n * t.cell
	var at: Array[Vector3] = []
	var vel: Array[Vector2] = []
	var place: Array[Vector2] = []
	var push: Array[Vector2] = []
	for i in GUESTS:
		# A third start on the bridge patch.
		var p := Vector2(rng.randf_range(81.0, 103.0), rng.randf_range(81.0, 91.0)) if i % 3 == 0 else Vector2(rng.randf_range(0.0, span), rng.randf_range(0.0, span))
		at.append(Vector3(p.x, t.height_at(p.x, p.y), p.y))
		vel.append(Vector2.ZERO)
		place.append(Vector2.ZERO)
		push.append(Vector2.ZERO)
	var worst := 0.0
	var worst_field := -1
	var codes_differ := 0
	var bridge_fixes := 0
	var stands := 0
	var gd_usec := 0
	var k_usec := 0
	for frame in FRAMES:
		for i in GUESTS:
			# What the simulation would do: walk, stop, turn, now and then jump.
			if rng.randf() < 0.03:
				vel[i] = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 3.8) if rng.randf() < 0.7 else Vector2.ZERO
			if rng.randf() < 0.02:
				place[i] = Vector2(rng.randf_range(-0.9, 0.9), rng.randf_range(-0.9, 0.9)) if rng.randf() < 0.7 else Vector2.ZERO
			if rng.randf() < 0.05:
				push[i] = Vector2(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.4, 0.4))
			var dt := [1.0 / 60.0, 1.0 / 15.0, 0.004, 0.27][(i + frame) % 4] as float
			var p := at[i]
			p.x += vel[i].x * dt
			p.z += vel[i].y * dt
			if rng.randf() < 0.004:
				p.x += 20.0
			p.y = t.height_at(p.x, p.z)
			at[i] = p
			var o := i * GuestDraw.ROW
			# What the row says of the guest: the way they face, lying or not,
			# the crowd's place (exact for some) and the push from others.
			var flags := int(st[o + GuestDraw.FLAGS])
			st[o + GuestDraw.FLAGS] = float(flags | GuestDraw.FIRM if i % 5 == 0 else flags & ~GuestDraw.FIRM)
			st[o + GuestDraw.SYAW] = atan2(vel[i].x, vel[i].y)
			st[o + GuestDraw.ROTX] = -1.45 if (i % 37 == 0 and frame % 90 > 60) else 0.0
			st[o + GuestDraw.PLACEX] = place[i].x
			st[o + GuestDraw.PLACEZ] = place[i].y
			st[o + GuestDraw.PTX] = push[i].x
			st[o + GuestDraw.PTZ] = push[i].y
			for f: int in [GuestDraw.FLAGS, GuestDraw.SYAW, GuestDraw.ROTX, GuestDraw.PLACEX, GuestDraw.PLACEZ, GuestDraw.PTX, GuestDraw.PTZ]:
				k.set_f(i, f, st[o + f])
			var t0 := Time.get_ticks_usec()
			var want := GuestDraw.present_gd(st, o, dt, p.x, p.y, p.z, map)
			gd_usec += Time.get_ticks_usec() - t0
			if want & GuestDraw.STAND != 0:
				stands += 1
			var c := map.world_to_cell(Vector3(st[o], 0, st[o + 2]))
			if map.in_bounds(c) and map.bridge[map.idx_v(c)] != 0:
				bridge_fixes += 1
			t0 = Time.get_ticks_usec()
			var got: int = k.present(i, dt, p.x, p.y, p.z)
			k_usec += Time.get_ticks_usec() - t0
			if got != want:
				codes_differ += 1
			for f in GuestDraw.ROW:
				var a := st[o + f]
				var b: float = k.get_f(i, f)
				var err := absf(a - b) / maxf(1.0, absf(a))
				if err > worst:
					worst = err
					worst_field = f
	var calls := float(GUESTS * FRAMES)
	_check(stands > 1000 and bridge_fixes > 1000, "the made-up guests stand (%d) and cross the bridge patch (%d)" % [stands, bridge_fixes])
	var walked := 0.0
	for i in GUESTS:
		walked += st[i * GuestDraw.ROW + GuestDraw.PHASE]
	_check(walked > 1000.0, "and walk (%.0f radians of stride between them)" % walked)
	_check(codes_differ == 0, "present answers the same (%d differ)" % codes_differ)
	_check(worst < 1e-9, "present leaves the same rows (worst %s, field %d)" % [String.num_scientific(worst), worst_field])
	print("GUEST speed: present in GDScript %.0f ns a guest, native %.0f ns" % [gd_usec * 1000.0 / calls, k_usec * 1000.0 / calls])
	# The kernel now has the script's rows exactly, for the views.
	for i in GUESTS:
		for f in GuestDraw.ROW:
			k.set_f(i, f, st[i * GuestDraw.ROW + f])
	for i in patch.size():
		map.bridge[patch[i]] = old_bridge[patch[i]]
		map.deck[patch[i]] = old_deck[patch[i]]
	map.bridge_rev += 1
	map.touch()


## Up on a deck: `deck_step` against `GuestDraw.deck_gd` (the end of
## `Visitor._present_deck` as it was), FRAMES steps of every made-up guest in
## rows and a kernel of their own. A goal on the way moves on at walking pace,
## one at a place stands and now and then moves to the next. Turning to a
## view or not (NAN), seniors' shorter stride, and every step size.
func _decks() -> void:
	var st := _rows()
	var k := _kernel(st)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var goal: Array[Vector3] = []
	var way: Array[Vector3] = []
	for i in GUESTS:
		var o := i * GuestDraw.ROW
		var p := Vector3(rng.randf_range(0.0, 200.0), rng.randf_range(0.0, 12.0), rng.randf_range(0.0, 200.0))
		for f: int in [GuestDraw.DX, GuestDraw.DY, GuestDraw.DZ]:
			st[o + f] = p[f - GuestDraw.DX]
			k.set_f(i, f, st[o + f])
		goal.append(p + Vector3(rng.randf_range(-3.0, 3.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-3.0, 3.0)))
		way.append(Vector3.ZERO)
	var worst := 0.0
	var worst_field := -1
	var moved := 0.0
	var turned := 0
	var gd_usec := 0
	var k_usec := 0
	for frame in FRAMES:
		for i in GUESTS:
			var o := i * GuestDraw.ROW
			var dt := [1.0 / 60.0, 1.0 / 15.0, 0.004, 0.27, 0.1][(i + frame) % 5] as float
			# On the stairs or the walkway half of the time: the goal walks on.
			if rng.randf() < 0.02:
				way[i] = Vector3.ZERO if rng.randf() < 0.5 else Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.4, 0.4), rng.randf_range(-1.0, 1.0)).normalized() * 1.4
			var on_way := way[i] != Vector3.ZERO
			if on_way:
				goal[i] += way[i] * dt
			elif rng.randf() < 0.01:
				goal[i] += Vector3(rng.randf_range(-2.0, 2.0), 0.0, rng.randf_range(-2.0, 2.0))
			# (32-bit, as the kernel is handed it.)
			var g := Vector3(goal[i])
			var turn_to := NAN if on_way or i % 4 == 0 else float(i % 7) - 3.0
			var stride_k := 0.86 if i % 3 == 0 else 1.0
			var before := st[o + GuestDraw.DYAW]
			var t0 := Time.get_ticks_usec()
			GuestDraw.deck_gd(st, o, dt, g.x, g.y, g.z, on_way, turn_to, stride_k)
			gd_usec += Time.get_ticks_usec() - t0
			t0 = Time.get_ticks_usec()
			k.deck_step(i, dt, g, 1 if on_way else 0, turn_to, stride_k)
			k_usec += Time.get_ticks_usec() - t0
			moved += st[o + GuestDraw.PACE] * dt
			if absf(st[o + GuestDraw.DYAW] - before) > 1e-4:
				turned += 1
			for f in GuestDraw.ROW:
				var a := st[o + f]
				var b: float = k.get_f(i, f)
				var err := absf(a - b) / maxf(1.0, absf(a))
				if is_nan(a) or is_nan(b):
					err = 0.0 if is_nan(a) and is_nan(b) else INF
				if err > worst:
					worst = err
					worst_field = f
	_check(moved > 1000.0 and turned > 10000, "the made-up guests on decks walk (%.0f m) and turn (%d steps)" % [moved, turned])
	_check(worst < 1e-9, "deck_step leaves the same rows as deck_gd (worst %s, field %d)" % [String.num_scientific(worst), worst_field])
	var calls := float(GUESTS * FRAMES)
	print("GUEST speed: deck step in GDScript %.0f ns a guest, native %.0f ns" % [gd_usec * 1000.0 / calls, k_usec * 1000.0 / calls])


## A follower's step: the script against the sums `Visitor._follow` did before
## (vectors, 32-bit), and the kernel against the script.
func _follows(k: GuestKernel) -> void:
	var map: ParkMap = Game.map
	var t: Terrain = Game.terrain
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var span := t.n * t.cell
	var st := PackedFloat64Array()
	st.resize(GuestDraw.ROW)
	var worst_old := 0.0
	var worst := 0.0
	var codes_differ := 0
	var moving := 0
	var jumps := 0
	var gd_usec := 0
	var k_usec := 0
	var tries := 40000
	for i in tries:
		var lead := Vector3(rng.randf_range(10.0, span - 10.0), 0.0, rng.randf_range(10.0, span - 10.0))
		var gap := [0.03, 0.15, 1.0, 4.0, 14.0][i % 5] as float
		var at := lead + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * gap * rng.randf_range(0.5, 1.5)
		var yaw := rng.randf_range(-PI, PI)
		var lead_yaw := rng.randf_range(-PI, PI)
		var face := rng.randf_range(-PI, PI)
		var slot: Vector3 = Party.SLOTS[i % Party.SLOTS.size()] if i % 6 != 0 else Party.BESIDE
		var top := rng.randf_range(1.0, 3.8) * 1.45
		var dt := [1.0 / 60.0, 1.0 / 15.0, 0.004, 0.27][i % 4] as float
		# As `_follow` was before 2026-12-12.
		var pos := at
		var rot := yaw
		var was_moving := false
		var tgt := lead + slot.rotated(Vector3.UP, face)
		var to := Vector3(tgt.x - pos.x, 0, tgt.z - pos.z)
		var dist := to.length()
		if dist > 10.0:
			pos = tgt
			jumps += 1
		elif dist > 0.06:
			var speed := minf(top, dist * 3.2)
			pos += to / dist * minf(dist, speed * dt)
			if dist > 0.2:
				rot = atan2(to.x, to.z)
			was_moving = speed > 0.2
		if not was_moving:
			rot = lerp_angle(rot, lead_yaw, minf(1.0, dt * 4.0))
		pos.y = map.ground_y(pos.x, pos.z)
		if was_moving:
			moving += 1
		# Where the follower is and faces, in the row.
		st[GuestDraw.SX] = at.x
		st[GuestDraw.SZ] = at.z
		st[GuestDraw.SYAW] = yaw
		for f: int in [GuestDraw.SX, GuestDraw.SZ, GuestDraw.SYAW]:
			k.set_f(0, f, st[f])
		var t0 := Time.get_ticks_usec()
		var want := GuestDraw.follow_gd(st, 0, dt, lead.x, lead.z, slot.x, slot.z, face, top, lead_yaw, map)
		gd_usec += Time.get_ticks_usec() - t0
		# Near the 0.06 m, 0.2 m and 10 m edges 32 and 64 bits may fall either side.
		if absf(dist - 0.06) > 1e-4 and absf(dist - 0.2) > 1e-4 and absf(dist - 10.0) > 1e-3 and absf(minf(top, dist * 3.2) - 0.2) > 1e-4:
			worst_old = maxf(worst_old, maxf(maxf(absf(st[GuestDraw.SX] - pos.x), absf(st[GuestDraw.SZ] - pos.z)), maxf(absf(st[GuestDraw.SY] - pos.y), absf(angle_difference(st[GuestDraw.SYAW], rot)))))
			if (want & GuestDraw.MOVING != 0) != was_moving:
				worst_old = 1.0
		t0 = Time.get_ticks_usec()
		var got: int = k.follow(0, dt, lead.x, lead.z, slot.x, slot.z, face, top, lead_yaw)
		k_usec += Time.get_ticks_usec() - t0
		if got != want:
			codes_differ += 1
		for f: int in [GuestDraw.SX, GuestDraw.SY, GuestDraw.SZ, GuestDraw.SYAW]:
			var b: float = k.get_f(0, f)
			worst = maxf(worst, absf(st[f] - b) / maxf(1.0, absf(st[f])))
	_check(moving > 10000 and jumps > 5000, "the made-up followers walk (%d), stand and rejoin at once (%d)" % [moving, jumps])
	_check(worst_old < 2e-4, "follow_gd gives what a follower's step gave before (worst %s m)" % String.num_scientific(worst_old))
	_check(codes_differ == 0 and worst < 1e-9, "the kernel's follow gives the script's (%d answers differ, worst %s)" % [codes_differ, String.num_scientific(worst)])
	print("GUEST speed: follow in GDScript %.0f ns a guest, native %.0f ns" % [gd_usec * 1000.0 / tries, k_usec * 1000.0 / tries])
	# (Row 0 is put back as it was for the views.)


## The buffers for several views from both, and against the old renderer's sums.
func _views(st: PackedFloat64Array, k: GuestKernel) -> void:
	var variants := 6
	for f in GuestDraw.ROW:
		k.set_f(0, f, st[f])
	# Some are hidden, some not drawn yet, one hidden but walking to a bus, some lying.
	for i in GUESTS:
		var o := i * GuestDraw.ROW
		var f := int(st[o + GuestDraw.FLAGS])
		if i % 11 == 0:
			f |= GuestDraw.HIDDEN
		if i % 22 == 0:
			f |= GuestDraw.BUS_WALK
		if i % 13 == 0:
			f &= ~GuestDraw.DRAWN
		if i % 17 == 0:
			f &= ~GuestDraw.IN_PARK
		st[o + GuestDraw.FLAGS] = f
		if i % 7 == 0:
			st[o + GuestDraw.STRIDE] = 0.0
			st[o + GuestDraw.HEADK] = 0.6
			st[o + GuestDraw.HEADYAW] = 0.3
		if i % 19 == 0:
			st[o + GuestDraw.ROTX] = -1.45
		for field: int in [GuestDraw.FLAGS, GuestDraw.STRIDE, GuestDraw.HEADK, GuestDraw.HEADYAW, GuestDraw.ROTX]:
			k.set_f(i, field, st[o + field])
	var hidden_ok := true
	# Everyone, no planes: against the old renderer's sums, guest by guest.
	var all := GuestDraw.render_gd(st, Vector3(250, 30, 250), 1.0e6, PackedFloat32Array(), 3.0, variants)
	var next := PackedInt32Array()
	next.resize(variants)
	var worst_old := 0.0
	var count := 0
	for i in GUESTS:
		var o := i * GuestDraw.ROW
		var f := int(st[o + GuestDraw.FLAGS])
		if f & GuestDraw.IN_PARK == 0 or (f & GuestDraw.HIDDEN != 0 and f & GuestDraw.BUS_WALK == 0):
			continue
		count += 1
		var drawn := f & GuestDraw.DRAWN != 0
		var q := o + (GuestDraw.DX if drawn else GuestDraw.SX)
		var p := Vector3(st[q], st[q + 1], st[q + 2])
		var sf := st[o + GuestDraw.SCALE]
		var basis := (Basis(Vector3.UP, st[o + (GuestDraw.DYAW if drawn else GuestDraw.SYAW)]) * Basis(Vector3.RIGHT, st[o + GuestDraw.ROTX])).scaled_local(Vector3(st[o + GuestDraw.FRAME], 1.0, st[o + GuestDraw.FRAME]) * sf)
		var za := int(st[o + GuestDraw.ZA])
		var wa := int(st[o + GuestDraw.WA])
		var cd := Person.custom(st[o + GuestDraw.WPHASE], st[o + GuestDraw.STRIDE], Vector4i(za & 15, (za >> 4) & 7, wa & 7, wa >> 3), za >> 7, int(st[o + GuestDraw.POSE]), st[o + GuestDraw.HEADYAW], st[o + GuestDraw.HEADK])
		var want := PackedFloat32Array([basis.x.x, basis.y.x, basis.z.x, p.x, basis.x.y, basis.y.y, basis.z.y, p.y, basis.x.z, basis.y.z, basis.z.z, p.z, 1.0, 1.0, 1.0, 1.0, cd.r, cd.g, cd.b, cd.a])
		var v := int(st[o + GuestDraw.VARIANT])
		var buf := all[v]
		var at := next[v] * GuestDraw.INSTANCE
		next[v] += 1
		if at + GuestDraw.INSTANCE > buf.size():
			hidden_ok = false
			continue
		for j in GuestDraw.INSTANCE:
			worst_old = maxf(worst_old, absf(buf[at + j] - want[j]) / maxf(1.0, absf(want[j])))
	var sizes_ok := hidden_ok and all[variants].size() == count * GuestDraw.BLOB
	for v in variants:
		sizes_ok = sizes_ok and all[v].size() == next[v] * GuestDraw.INSTANCE
	_check(sizes_ok and count > 200, "render_gd draws who is in the park and not hidden (%d of %d)" % [count, GUESTS])
	_check(worst_old < 2e-5, "and writes what the renderer wrote before (worst %s)" % String.num_scientific(worst_old))
	# Several views, culled by distance and by planes: the kernel against the script.
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var worst := 0.0
	var same_sizes := true
	var culled := 0
	var gd_usec := 0
	var k_usec := 0
	for view in 24:
		var cam := Vector3(rng.randf_range(0, 500), rng.randf_range(5, 80), rng.randf_range(0, 500))
		var reach := rng.randf_range(80.0, 600.0)
		var planes := PackedFloat32Array()
		for pl in rng.randi_range(0, 6):
			var nrm := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)).normalized()
			planes.append_array([nrm.x, nrm.y, nrm.z, nrm.dot(cam) + rng.randf_range(-50, 150)])
		var t0 := Time.get_ticks_usec()
		var want := GuestDraw.render_gd(st, cam, reach, planes, 3.0, variants)
		gd_usec += Time.get_ticks_usec() - t0
		t0 = Time.get_ticks_usec()
		k.render(cam, reach * reach, planes, 3.0, variants)
		var got: Array[PackedFloat32Array] = []
		for v in variants:
			got.append(k.buffer(v))
		got.append(k.blob_buffer())
		k_usec += Time.get_ticks_usec() - t0
		culled += count - want[variants].size() / GuestDraw.BLOB
		for v in variants + 1:
			if got[v].size() != want[v].size():
				same_sizes = false
				continue
			for j in want[v].size():
				worst = maxf(worst, absf(got[v][j] - want[v][j]) / maxf(1.0, absf(want[v][j])))
	_check(same_sizes and culled > 500, "the kernel's render shows the same guests in 24 views (%d culled between them)" % culled)
	_check(worst < 2e-6, "and fills the same buffers (worst %s)" % String.num_scientific(worst))
	print("GUEST speed: render of %d guests in GDScript %.0f us, native %.0f us" % [GUESTS, gd_usec / 24.0, k_usec / 24.0])


# --- The park's own guests -------------------------------------------------------

## Rows are given and taken back with the guests, and the park's are all there.
func _slots() -> void:
	var in_park := 0
	var all_listed := true
	for id in GuestDraw.owners.size():
		if GuestDraw.owners[id] == null:
			continue
		if int(GuestDraw.get_f(id, GuestDraw.FLAGS)) & GuestDraw.IN_PARK != 0:
			in_park += 1
			all_listed = all_listed and Game.visitors.has(GuestDraw.owners[id])
	_check(in_park == Game.visitors.size() and all_listed and in_park > 0, "every guest in the park has a row marked in the park (%d rows, %d guests)" % [in_park, Game.visitors.size()])
	var walking := 0
	for v in Game.visitors:
		if v._drawn and not v.hidden and v.stride > 0.2 and v.draw_pos.distance_to(v.position) < 3.0:
			walking += 1
	_check(walking > 0, "and guests are walking where they are drawn (%d)" % walking)
	var g := Visitor.new()
	var id := g._gid
	var st := PackedFloat64Array()
	st.resize(GuestDraw.ROW)
	_blank(st, 0)
	var fresh := true
	for f in GuestDraw.ROW:
		var a: float = GuestDraw.kernel.get_f(id, f)
		fresh = fresh and (a == st[f] or (is_nan(a) and is_nan(st[f])))
	_check(fresh and g.state == Visitor.S.PAUSE and g.energy == 1.0 and g._route.is_empty(), "a new guest's row starts as the script's guest does")
	g.draw_pos = Vector3(1, 2, 3)
	g.stride = 0.4
	g.hidden = true
	g.hunger = 0.7
	g.frozen = true
	g._route = [Vector3(1, 0, 2), Vector3(3, 0, 4)]
	var flags := int(GuestDraw.get_f(id, GuestDraw.FLAGS))
	_check(GuestDraw.owners[id] == g and g.draw_pos == Vector3(1, 2, 3) and is_equal_approx(g.stride, 0.4) and flags & GuestDraw.HIDDEN != 0 and flags & GuestDraw.FROZEN != 0 and flags & GuestDraw.IN_PARK == 0 and g._route.size() == 2 and g._route_n() == 2,
			"a new guest has a row of its own, not yet in the park")
	g.free()
	var h := Visitor.new()
	_check(GuestDraw.owners[id] == h and h.draw_pos == Vector3.ZERO and h.stride == 0.0 and not h.hidden and h.hunger == 0.0 and h._route.is_empty() and int(GuestDraw.get_f(id, GuestDraw.FLAGS)) & GuestDraw.HIDDEN == 0,
			"a freed guest's row is given to the next, wiped")
	h.free()


## The park's guests on the tick: what the rows say of the parties and the
## cells of who is on foot, and one guest stepped by hand.
func _park() -> void:
	var map: ParkMap = Game.map
	var k := GuestDraw.kernel
	Party.sync_all()
	var followers := 0
	var wrong := 0
	for v in Game.visitors:
		if v.dead:
			continue
		var named := int(k.get_f(v._gid, GuestDraw.LEADER))
		if v.is_follower():
			followers += 1
			var lead := v.party.leader
			if named != lead._gid:
				wrong += 1
			elif v.emergency == "" and lead.emergency == "" and v.state != lead.state and not (lead.state == Visitor.S.USE and v.state == Visitor.S.PAUSE):
				wrong += 1
		elif named >= 0:
			wrong += 1
	_check(followers > 20 and wrong == 0, "the rows of those who follow name their leaders, and they do what the leader does (%d followers, %d wrong)" % [followers, wrong])
	k.index(map.n, Game.CELL, ParkSim.PERSONAL_SPACE, ParkSim.PUSH_MAX)
	var on_foot := 0
	var missing := 0
	var listed := 0
	for v in Game.visitors:
		if v.hidden or v.dead:
			continue
		on_foot += 1
		if not ParkSim.people_at(map.idx_v(map.world_to_cell(v.position))).has(v):
			missing += 1
	for i in map.n * map.n:
		listed += k.cell_count(i)
	_check(on_foot > 50 and missing == 0 and listed == on_foot, "the cells list every guest on foot (%d, %d missing, %d listed)" % [on_foot, missing, listed])
	ParkSim.count_crowds()
	var counted := 0
	for c in ParkSim.crowd:
		counted += c
	_check(counted == on_foot and ParkSim.crowd_side > 0, "and the crowd's blocks count them (%d)" % counted)
	# One guest by hand: a route is walked, and what is left of it can be read.
	var w := Visitor.new()
	w.setup(map.entrance_cell, Game.next_visitor_number())
	Game.entities.add_child(w)
	var from := map.cell_center(map.entrance_cell)
	w.position = from
	w.state = Visitor.S.WALK
	var to := from + Vector3(3.0, 0.0, 0.0)
	w._route = [from + Vector3(1.5, 0.0, 0.0), to]
	w._route_version = map.graph_version
	var steps := 0
	while w._route_n() > 0 and steps < 100:
		GuestDraw.kernel.walk_one(w._gid, 0.125, map.graph_version)
		steps += 1
	_check(steps > 5 and steps < 40 and absf(w.position.x - to.x) < 0.01 and absf(w.position.z - to.z) < 0.01 and is_equal_approx(w.position.y, map.ground_y(w.position.x, w.position.z)),
			"a guest walks the route it is given (%d steps of an eighth of a second for 3 m)" % steps)
	# Drawn by hand, it follows.
	Visitor.eye = Vector3.INF
	w.position = from
	for f in 30:
		w._present(0.05)
	# (Within the lane the crowd gives a walker on a path this wide.)
	_check(w._drawn and w.draw_pos.distance_to(from) < w._place.length() + 0.3, "and is drawn where it stands (%.1f m from the route's line, its lane %.1f m)" % [w.draw_pos.distance_to(from), w._place.length()])
	Game.entities.remove_child(w)
	w.free()


## Clicks land on the guest the player sees (Matt, 2026-12-15: they missed).
## A guest is drawn where the crowd places him in the path and clear of
## others, up to 3 m from where the simulation has him. A sight line through
## each drawn guest's chest near the view must pick a guest (often one in
## front of him in a crowd), from the camera and from over his shoulder,
## 18 m up, and from there him whenever nobody stands within a meter, and
## one held 2.5 m from his simulated place (which the test of before missed),
## and the helicopter's gun aimed at him hits him. The selection ring and a camera
## that follows him go by where he is drawn. The test of before (a point
## over the simulated place) is counted beside it.
func _picks() -> void:
	var cam := get_viewport().get_camera_3d()
	var tool: BuildTool = main.build_tool
	if cam == null or tool == null:
		_check(false, "a camera and the build tool to pick with")
		return
	var seen: Array[Visitor] = []
	var apart := 0.0
	var far: Visitor = null
	for v in Game.visitors:
		if v.hidden or v.dead or not v._drawn or v.shown_at().distance_to(cam.global_position) > 100.0:
			continue
		seen.append(v)
		var gap := Vector2(v.shown_at().x - v.position.x, v.shown_at().z - v.position.z).length()
		apart += gap
		if far == null or gap > far.shown_at().distance_to(far.position):
			far = v
	if seen.size() < 10:
		_check(false, "guests drawn near the camera to click on (%d)" % seen.size())
		return
	print("GUEST picks: %d guests within 100 m of the camera, drawn %.2f m from their simulated place on average, %.2f at most" % [seen.size(), apart / seen.size(), far.shown_at().distance_to(far.position)])
	# Those with nobody within a meter, whom no one can stand in front of.
	var alone := {}
	for v in seen:
		var by := false
		for w in seen:
			if w != v and Vector2(w.shown_at().x - v.shown_at().x, w.shown_at().z - v.shown_at().z).length() < 1.0:
				by = true
				break
		if not by:
			alone[v] = true
	for over in [false, true]:
		var lone := 0
		var own := 0
		var other := 0
		var missed := 0
		var old_hits := 0
		var off := 0        # drawn a meter or more from the simulated place
		var off_own := 0
		var off_old := 0
		for v in seen:
			var at := v.shown_at() + Vector3(0, 0.9 * v.scale_factor, 0)
			var eye := at + Vector3(0, 18, -8) if over else cam.global_position
			var dir := (at - eye).normalized()
			var got := tool.pick_at(eye, dir)
			own += int(got == v)
			lone += int(got == v and alone.has(v))
			missed += int(got == null)
			other += int(got != null and got != v)
			# Before 2026-12-15: within 0.8 m of a point 1 m over the simulated place.
			var p := v.position + Vector3(0, 1.0, 0)
			var t := (p - eye).dot(dir)
			var old := t > 0.0 and (eye + dir * t).distance_to(p) < 0.8
			old_hits += int(old)
			if Vector2(v.shown_at().x - v.position.x, v.shown_at().z - v.position.z).length() >= 1.0:
				off += 1
				off_own += int(got == v)
				off_old += int(old)
		var from := "from over each guest" if over else "from the camera, %.0f m up" % (cam.global_position.y - Game.map.ground_y(cam.global_position.x, cam.global_position.z))
		print("GUEST picks %s: %d picked, %d someone in front, %d missed (the old test caught %d); of the %d with nobody within a meter, %d picked; of the %d drawn a meter or more away, %d picked (the old test %d)" % [from, own, other, missed, old_hits, alone.size(), lone, off, off_own, off_old])
		if over:
			_check(missed == 0 and lone == alone.size() and alone.size() >= 5, "a click from over a guest's shoulder picks a guest, and him when nobody is beside him (%d of %d, %d missed)" % [lone, alone.size(), missed])
		else:
			# (From far and low one further off may stand across the line.)
			_check(missed == 0, "a click from the camera on any guest drawn near it picks a guest (%d missed)" % missed)
	# One alone, drawn 2.5 m from where he is simulated (held there): the
	# test of before missed him, and the ring stood on the empty path.
	var held: Visitor = null
	var spot := Vector3.ZERO
	for v: Visitor in alone:
		var to := v.position + Vector3(2.5, 0, 0)
		var clear := true
		for w in seen:
			clear = clear and (w == v or Vector2(w.shown_at().x - to.x, w.shown_at().z - to.z).length() > 1.5)
		if clear:
			held = v
			spot = to
			break
	if held == null:
		_check(false, "a lone guest with room beside him to draw him away from his simulated place")
		return
	held.frozen = true
	held.draw_pos = spot
	var aim := spot + Vector3(0, 0.9 * held.scale_factor, 0)
	var eye_over := aim + Vector3(0, 18, -8)
	var dir_over := (aim - eye_over).normalized()
	var t0 := Time.get_ticks_usec()
	var got := tool.pick_at(eye_over, dir_over)
	var usec := Time.get_ticks_usec() - t0
	var p_old := held.position + Vector3(0, 1.0, 0)
	var t_old := (p_old - eye_over).dot(dir_over)
	_check(got == held and (eye_over + dir_over * t_old).distance_to(p_old) > 0.8, "a guest drawn 2.5 m from his simulated place is picked where he is drawn, where the test of before missed him (%d us a click, %d guests)" % [usec, Game.visitors.size()])
	# The helicopter's gun aimed at him hits him (`Strike`, the shared test
	# of what a shot meets; Matt, 2026-12-15: it missed guests it was aimed at).
	var shot := Strike.ray(eye_over, dir_over, 40.0, Strike.BALLS | Strike.PEOPLE)
	_check(shot.what == held, "the helicopter's gun aimed at a guest as drawn hits him (hit: %s)" % ("nothing" if shot.what == null else String(shot.what.get("display_name"))))
	# Collapsed on the ground: picked along his body, by the shoulders too
	# (over a meter from his feet, beyond the reach of a standing body).
	held.lie = -1.45
	var shoulders := spot + held.shown_axis() * (0.8 * BuildTool.PERSON_HEIGHT * held.scale_factor) + Vector3(0, 0.1, 0)
	var eye_sh := shoulders + Vector3(0, 18, -8)
	var lying := tool.pick_at(eye_sh, (shoulders - eye_sh).normalized())
	held.lie = 0.0
	_check(lying == held and absf(held.shown_axis().y - 1.0) < 1e-6, "a guest who lies collapsed is picked along his body")
	far = held
	var was: Object = Game.selected
	Game.select(far)
	main._update_ring()
	var ring: Vector3 = main.ring.position
	Game.select(was)
	main._update_ring()
	_check(Vector2(ring.x - far.shown_at().x, ring.z - far.shown_at().z).length() < 0.01, "the selection ring stands under the guest as drawn (%.2f m from where he is simulated)" % far.shown_at().distance_to(far.position))
	_check(Game.shown_at(far) == far.shown_at() and Game.shown_at(cam) == cam.position, "the camera follows a guest where he is drawn, and a node at its place")
	held.frozen = false


## Last, before quitting. Put a sick animal, one out of view, a show and
## two causes of death in the same view, then look through the whole park.
func _exhibit_views() -> void:
	var herd := Game.dinosaurs
	if herd.size() < 5:
		_check(false, "five animals in the demo to compare sight lines")
		return
	var origin := herd[0].position
	for i in 5:
		var d := herd[i]
		d.position = origin
		d.pen_hidden = i == 1
		d.loose = false
		d.sick = i == 0
		d.dead = i >= 3
		d.cause_of_death = "killed by a predator" if i == 3 else "hunger"
		if i == 2:
			d.state = Dinosaur.State.HUNT
			d.comfort = 0.1
	Visitor.look_about()
	Visitor._prepare_views()
	var expected := []
	for d in herd:
		expected.append([d.watch_raw, d.watch_clear, d.watch_show, d.hid_cells])
	var reports := 0
	var eyes: Array[Vector3] = [origin, origin, origin, origin + Vector3(500, 0, 500)]
	for d in herd:
		eyes.append(d.position + Vector3(0.2, 0.0, 3.0))
		eyes.append(d.position + Vector3(-20.0, 0.0, 18.0))
		eyes.append(d.position + Vector3(12.0, 20.0, -5.0))
	for i in eyes.size():
		var at := eyes[i]
		if i == 4:
			# An exhibit can be remeasured between two consecutive guests.
			herd[1].pen_hidden = false
			Visitor._prepare_views()
			_check(Visitor._views[5] == herd[1].row, "guests see a holding pen put back on display")
		if i == 5:
			# The next frame's share of the same queue, after player edits.
			herd[2].state = Dinosaur.State.SLEEP
			herd[2].comfort = 0.9
			herd[2].model.set_size(0.5 * herd[2].model._size)
			Visitor.in_sim = true
			Visitor.look_about()
			Visitor._prepare_views()
			Visitor.in_sim = false
			_check(Visitor._views[13] == herd[2].sight_height(), "a later frame sees the new height")
		var skip := [0, Visitor.KILLED, Visitor.SICK_SEEN | Visitor.DEAD_SEEN][i % 3] as int
		var reach := Visitor.VIEW_RANGE if i % 2 else 80.0
		var want := GuestDraw.observe_gd(at, reach, 0.55, 1.35, 0.85, skip, 8.3, 0.2, expected)
		var got := GuestDraw.kernel.observe(Visitor._views, at, at + Visitor.EYE, reach, Visitor.NEAR_SLACK,
				0.55, 1.35, 0.85, skip, 8.3, 0.2, Visitor.HIDDEN_SIGHT, Taste.KILL_SIGHT)
		if got != want:
			_check(false, "guest sight %d got %s, expected %s" % [i, got, want])
			return
		reports += (got.size() - 5) / 2
	_check(reports > 0, "%d sight lines match in order, gain, focus, cover and %d memories" % [eyes.size(), reports])
	for i in herd.size():
		var d := herd[i]
		if [d.watch_raw, d.watch_clear, d.watch_show, d.hid_cells] != expected[i]:
			_check(false, "weighted looks and hidden cells differ for animal %d" % i)
			return
	_check(true, "weighted looks and hidden cells match the script on all animals")
