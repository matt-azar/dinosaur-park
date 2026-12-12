class_name GuestTest
extends Node
## --guesttest (with --demo): how guests are drawn, `GuestDraw`.
##
##  - The native kernel's `present` gives the GDScript's (`present_gd`) rows
##    for a few hundred made-up guests over many frames: walking, standing,
##    lying, jumping, in exact places, pushed, on a bridge, at every step size.
##    To 1e-9: its `exp`, `sin` and `atan2` are not the engine's to the bit.
##  - Its `render` gives `render_gd`'s buffers, culling included, and both
##    give what the renderer wrote before (a Basis and `Person.custom`).
##  - A guest has a row from when it is made until it is freed, is drawn only
##    while in the scene, and the park's own guests are all there.
## With --nonative the kernel parts are left out and the rest must hold.
## Without the library (and no --nonative) it fails and says so.

const GUESTS := 300
const FRAMES := 240

var main: Node
var failures: Array[String] = []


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
	var off := "--nonative" in OS.get_cmdline_user_args()
	print("GUEST status: ", Native.status())
	_check((GuestDraw.kernel == null) == off, "the park's guests are drawn %s" % ("by the script" if off else "by the kernel"))
	_slots()
	var st := _rows()
	var k: Variant = null
	if not off:
		k = Native.make("GuestKernel")
		_check(k != null, "GuestKernel exists")
	if k != null:
		k.set_gait(Gait.LEG, Gait.WALK_SWING, Gait.RUN_SWING, Gait.WALK_PACE, Gait.RUN_PACE)
		for i in GUESTS:
			var id: int = k.add()
			for f in GuestDraw.ROW:
				k.set(id, f, st[i * GuestDraw.ROW + f])
	_steps(st, k)
	_follows(k)
	_views(st, k)
	print("GUESTTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


## Rows for made-up guests, as `GuestDraw.add` and `Visitor.sync_draw` leave them.
func _rows() -> PackedFloat64Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var st := PackedFloat64Array()
	st.resize(GUESTS * GuestDraw.ROW)
	for i in GUESTS:
		var o := i * GuestDraw.ROW
		st[o + GuestDraw.FLAGS] = GuestDraw.USED | GuestDraw.IN_PARK
		st[o + GuestDraw.SCALE] = rng.randf_range(0.6, 1.1)
		st[o + GuestDraw.FRAME] = rng.randf_range(0.85, 1.2)
		st[o + GuestDraw.STRIDEK] = rng.randf_range(0.8, 1.1)
		st[o + GuestDraw.ZA] = rng.randi_range(0, 1023)
		st[o + GuestDraw.WA] = rng.randi_range(0, 63)
		st[o + GuestDraw.POSE] = rng.randi_range(0, 5)
		st[o + GuestDraw.VARIANT] = rng.randi_range(0, 5)
	return st


## Steps every made-up guest FRAMES times through both and compares the rows.
func _steps(st: PackedFloat64Array, k: Variant) -> void:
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
	if k != null:
		k.set_ground(t.heights, map.bridge, t.n, t.cell)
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
			var yaw := atan2(vel[i].x, vel[i].y)
			var rot_x := -1.45 if (i % 37 == 0 and frame % 90 > 60) else 0.0
			var firm := i % 5 == 0
			var o := i * GuestDraw.ROW
			var t0 := Time.get_ticks_usec()
			var want := GuestDraw.present_gd(st, o, dt, p.x, p.y, p.z, yaw, rot_x, place[i].x, place[i].y, firm, push[i].x, push[i].y, map)
			gd_usec += Time.get_ticks_usec() - t0
			if want & GuestDraw.STAND != 0:
				stands += 1
			if map.bridge[map.idx_v(map.world_to_cell(Vector3(st[o], 0, st[o + 2])))] != 0 if map.in_bounds(map.world_to_cell(Vector3(st[o], 0, st[o + 2]))) else false:
				bridge_fixes += 1
			if k == null:
				continue
			t0 = Time.get_ticks_usec()
			var got := GuestDraw.present_native(k, i, dt, p.x, p.y, p.z, yaw, rot_x, place[i].x, place[i].y, firm, push[i].x, push[i].y, map)
			k_usec += Time.get_ticks_usec() - t0
			if got != want:
				codes_differ += 1
			for f in GuestDraw.ROW:
				var a := st[o + f]
				var b: float = k.get(i, f)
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
	if k != null:
		_check(codes_differ == 0, "present answers the same (%d differ)" % codes_differ)
		_check(worst < 1e-9, "present leaves the same rows (worst %s, field %d)" % [String.num_scientific(worst), worst_field])
		print("GUEST speed: present in GDScript %.0f ns a guest, native %.0f ns" % [gd_usec * 1000.0 / calls, k_usec * 1000.0 / calls])
		# The kernel now has the script's rows exactly, for the views.
		for i in GUESTS:
			for f in GuestDraw.ROW:
				k.set(i, f, st[i * GuestDraw.ROW + f])
	for i in patch.size():
		map.bridge[patch[i]] = old_bridge[patch[i]]
		map.deck[patch[i]] = old_deck[patch[i]]
	map.bridge_rev += 1


## A follower's step: the script against the sums `Visitor._follow` did before
## (vectors, 32-bit), and the kernel against the script.
func _follows(k: Variant) -> void:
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
		var t0 := Time.get_ticks_usec()
		var want := GuestDraw.follow_gd(st, 0, dt, at.x, at.z, yaw, lead.x, lead.z, slot.x, slot.z, face, top, lead_yaw, map)
		gd_usec += Time.get_ticks_usec() - t0
		# Near the 0.06 m, 0.2 m and 10 m edges 32 and 64 bits may fall either side.
		if absf(dist - 0.06) > 1e-4 and absf(dist - 0.2) > 1e-4 and absf(dist - 10.0) > 1e-3 and absf(minf(top, dist * 3.2) - 0.2) > 1e-4:
			worst_old = maxf(worst_old, maxf(maxf(absf(st[GuestDraw.SX] - pos.x), absf(st[GuestDraw.SZ] - pos.z)), maxf(absf(st[GuestDraw.SY] - pos.y), absf(angle_difference(st[GuestDraw.SYAW], rot)))))
			if (want & GuestDraw.MOVING != 0) != was_moving:
				worst_old = 1.0
		if k == null:
			continue
		t0 = Time.get_ticks_usec()
		var got := GuestDraw.follow_native(k, 0, dt, at.x, at.z, yaw, lead.x, lead.z, slot.x, slot.z, face, top, lead_yaw, map)
		k_usec += Time.get_ticks_usec() - t0
		if got != want:
			codes_differ += 1
		for f in [GuestDraw.SX, GuestDraw.SY, GuestDraw.SZ, GuestDraw.SYAW]:
			var b: float = k.get(0, f)
			worst = maxf(worst, absf(st[f] - b) / maxf(1.0, absf(st[f])))
	_check(moving > 10000 and jumps > 5000, "the made-up followers walk (%d), stand and rejoin at once (%d)" % [moving, jumps])
	_check(worst_old < 2e-4, "follow_gd gives what a follower's step gave before (worst %s m)" % String.num_scientific(worst_old))
	if k != null:
		_check(codes_differ == 0 and worst < 1e-9, "the kernel's follow gives the script's (%d answers differ, worst %s)" % [codes_differ, String.num_scientific(worst)])
		print("GUEST speed: follow in GDScript %.0f ns a guest, native %.0f ns" % [gd_usec * 1000.0 / tries, k_usec * 1000.0 / tries])


## The buffers for several views from both, and against the old renderer's sums.
func _views(st: PackedFloat64Array, k: Variant) -> void:
	var variants := 6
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
		if k != null:
			for field in [GuestDraw.FLAGS, GuestDraw.STRIDE, GuestDraw.HEADK, GuestDraw.HEADYAW, GuestDraw.ROTX]:
				k.set(i, field, st[o + field])
	var hidden_ok := true
	if k != null:
		var a: PackedInt32Array = k.undrawn()
		var b := PackedInt32Array()
		for i in GUESTS:
			var f := int(st[i * GuestDraw.ROW + GuestDraw.FLAGS])
			if f & GuestDraw.IN_PARK != 0 and f & GuestDraw.DRAWN == 0 and (f & GuestDraw.HIDDEN == 0 or f & GuestDraw.BUS_WALK != 0):
				b.append(i)
		_check(a == b and not b.is_empty(), "undrawn lists the same guests (%d)" % b.size())
		if a != b:
			print("DBG ", a, " ", b)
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
	if k == null:
		return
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
	g.draw_pos = Vector3(1, 2, 3)
	g.stride = 0.4
	g.hidden = true
	var flags := int(GuestDraw.get_f(id, GuestDraw.FLAGS))
	_check(GuestDraw.owners[id] == g and g.draw_pos == Vector3(1, 2, 3) and is_equal_approx(g.stride, 0.4) and flags & GuestDraw.HIDDEN != 0 and flags & GuestDraw.IN_PARK == 0, "a new guest has a row of its own, not yet in the park")
	g.free()
	var h := Visitor.new()
	_check(GuestDraw.owners[id] == h and h.draw_pos == Vector3.ZERO and h.stride == 0.0 and not h.hidden and int(GuestDraw.get_f(id, GuestDraw.FLAGS)) & GuestDraw.HIDDEN == 0, "a freed guest's row is given to the next, wiped")
	h.free()
