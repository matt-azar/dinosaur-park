class_name GuestDraw
## Every guest's row of numbers: where the simulation has them, what the tick
## steps (needs, timers, the route, who they follow) and how they are drawn.
## The rows live in the native library's `GuestKernel` (native/src/guests.zig
## and guest_kernel.zig, docs/perf/guests.md), which runs the loops over all
## of them: `ParkSim` calls it once a tick (`needs`, `step`, `index`) and once
## a frame (`draw`), and VisitorRenderer takes the MultiMesh buffers from it
## (`render`). The game does not start without the library, so `kernel` is
## there from the first guest on.
##
## A `Visitor` is the thin object of a row (`owners`): its `position`,
## `hunger`, `_wait` and the rest read and write the row, and its decisions
## (`_think`, `_arrive`, `_finish_wait`) are called for the few guests a loop
## names. The functions ending in `_gd` are the kernel's references in
## `--guesttest` (the same sums in the same order, on a copy of the rows), not
## called by the game.

## Numbers a guest, and where each is in the row (guests.zig's `F` has the
## same names in the same order: `Native.fields_differ` in --guesttest).
const ROW := 58
# What is drawn.
const DX := 0        # draw_pos (DX, DY, DZ)
const DY := 1
const DZ := 2
const DYAW := 3      # draw_yaw
const WYAW := 4      # walk_yaw
const PACE := 5      # _pace
const STRIDE := 6    # stride
const PHASE := 7     # _phase
const WPHASE := 8    # walk_phase
const HEADK := 9     # head_k
const HEADYAW := 10  # head_yaw
const PUSHX := 11    # _push
const PUSHZ := 12
const PLX := 13      # _placed
const PLZ := 14
# Where the simulation has them, which way they face, how they lie.
const SX := 15       # position (SX, SY, SZ)
const SY := 16
const SZ := 17
const SYAW := 18     # rotation.y, `facing`
const ROTX := 19     # rotation.x, `lie`
# Who they are.
const FRAME := 20    # profile.frame
const SCALE := 21    # scale_factor
const ZA := 22       # look.x | look.y << 4 | gait << 7
const WA := 23       # look.z | look.w << 3
const POSE := 24
const VARIANT := 25
const FLAGS := 26
const STRIDEK := 27  # _stride_k
# What the tick steps.
const STATE := 28    # Visitor.S
const SPEED := 29    # _speed
const TIRE := 30     # _tire
const HUNGER := 31
const THIRST := 32
const BLADDER := 33
const ENERGY := 34
const TIME := 35     # time_in_park
const LITTER := 36   # _litter_t: seconds until the wrapper is dropped, below 0 none
const THINK := 37    # _tick: seconds until the next thought
const TDT := 38      # the time the thought that is due stands for
const WAIT := 39     # _wait
const LEADER := 40   # the row of the leader they follow, -1 none
const SLOTX := 41    # their place beside the leader, in the leader's frame
const SLOTZ := 42
const HEAD := 43     # the way they are heading, turned gradually
const STANDBY := 44  # the row of the one of their party they stay with, -1 none
const ROUTE_N := 45  # points left on the route
const ROUTE_VER := 46    # _route_version
const PX := 47       # where they were a tick ago: drawn between the two
const PY := 48
const PZ := 49
# Where the crowd has them (guests.zig placeGuest), for the drawing.
const PLACEX := 50   # _place
const PLACEZ := 51
const FACE := 52     # _face (not a number: as simulated)
const PTX := 53      # push_to
const PTZ := 54
const PLACE_T := 55  # _place_t
const EYED := 56     # the animal they have the best view of (`eye_slot`), -1 none
const CURB_WAIT := 57 # seconds yielding on this approach

## FLAGS (bits).
const USED := 1
const DRAWN := 2      # _drawn
const HIDDEN := 4     # hidden
const BUS_WALK := 8   # bus_walk: drawn by the bus, though hidden
const IN_PARK := 16   # in the scene: only these are stepped and drawn
const DEAD := 32      # dead: gone, the object not freed yet
const DOWN := 64      # emergency != "": a patient
const HURRY := 128    # _hurry: walking in a storm
const NO_NEEDS := 256     # the party is on its way out: needs no longer grow
const FIRM := 512     # _firm: the crowd's place is exact (a line)
const POSED := 1024   # _pose_set: the pose for this stop is chosen
const SPECIAL := 2048     # drawn by the script (a deck, a seat, at play, back to the party)
const GROUP := 4096   # one of a party of more than one
const PACING := 8192  # _follow_moving: walking to keep up with the leader
const FROZEN := 16384     # left alone by the tick and the frame (a test's `set_process(false)`)
const STAYING := 32768    # staying: a resort guest, not one of the day's guests

## What `kernel.needs` answers for a guest (bits).
const LITTERED := 1   # the wrapper they carried is to be dropped or binned
const THINKS := 2     # a thought is due (TDT seconds' worth)
## What `kernel.step` answers.
const ARRIVED := 1    # the route is walked: Visitor._arrive
const WAITED := 2     # the wait is over: Visitor._wait_over
const REROUTE := 4    # the paths changed under the route: Visitor._reroute
const TREATED := 8    # a patient's time in the clinic is up
const LOST := 16      # a patient in no state of a patient's: help is sent again
## Only the reference reports the two ordinary drawing operations.
## The kernel resolves them before returning its list of scripted guests.
const CHOOSE_POSE := 32
const ASK_PLACE := 64
const BY_SCRIPT := 128    # the script draws this one: Visitor._present
const FAR := 256          # (with BY_SCRIPT) far from the camera: asked once in FAR_EVERY frames, for that many frames' time
## How seldom the script draws one of its own guests who is far from the camera.
const FAR_EVERY := 6
## What `present` and `follow` answer (the references and the kernel's own).
const STAND := 1    # standing or lying: `stand` follows
const NEW := 4      # drawn here for the first time, or after a jump
const WALKED := 8   # striding out: the standing pose is chosen again at the next stop
const MOVING := 16  # (`follow`) walking to keep up, not standing in place

## Floats an instance in a guest MultiMesh buffer, and in the blobs'.
const INSTANCE := 20
const BLOB := 12

## The version of `GuestKernel` these scripts were written for.
const KERNEL := 8

## The lists of places the kernel keeps for guests' thoughts (`Visitor.look_about`,
## `kernel.set_points`, `kernel.near`).
const ANIMALS := 0
const GARDENS := 1
const SHELTERS := 2
const SHOPS := 3        # what a guest may step into as he passes (Visitor._passing)

## The native kernel that holds the rows, made when this script loads. Typed,
## so a call is the library's own function and not a lookup by name (a third
## of the time).
static var kernel: GuestKernel = _make()
## Who has each row (a Visitor, or null).
static var owners: Array = []
## How far the frame being drawn is from the tick before last to the last
## (Sim.alpha), while `ParkSim.draw_frame` draws. 1 at any other time: a guest
## a test draws by hand is drawn where the simulation has it.
static var alpha := 1.0
## The animals guests have an eye on: each has a slot in the kernel's list of
## where they are (a row's EYED names the slot). A slot is not used twice in a
## park, so a row that still names an animal that is gone never turns to another.
static var _eye_of := {}        # animal instance id -> slot
static var _eyes: Array = []    # slot -> the animal
static var _targets := PackedFloat32Array()
static var _eyes_live := PackedInt32Array()   # the slots of those still about


static func _make() -> GuestKernel:
	var k := Native.make("GuestKernel", KERNEL) as GuestKernel
	if k != null:
		k.set_gait(Gait.LEG, Gait.WALK_SWING, Gait.RUN_SWING, Gait.WALK_PACE, Gait.RUN_PACE)
	return k


## A park is being built (`ParkSim._ready`): what the last one left is dropped.
static func reset() -> void:
	alpha = 1.0
	_eye_of.clear()
	_eyes.clear()
	_eyes_live.clear()
	_targets.clear()
	kernel.clear_eyes()
	kernel.index(0, 0.0, 0.0, 0.0)


## A row for a new guest.
static func add(owner: Object) -> int:
	var id := kernel.add()
	if id >= owners.size():
		owners.resize(id + 1)
	owners[id] = owner
	return id


static func remove(id: int) -> void:
	if id < 0 or id >= owners.size() or owners[id] == null:
		return
	owners[id] = null
	kernel.remove(id)


## The guest of row `id`, or null (gone since a list was made).
static func guest(id: int) -> Visitor:
	var v: Variant = owners[id] if id >= 0 and id < owners.size() else null
	return v if is_instance_valid(v) else null


static func get_f(id: int, field: int) -> float:
	return kernel.get_f(id, field)


static func set_f(id: int, field: int, value: float) -> void:
	kernel.set_f(id, field, value)


static func get3(id: int, field: int) -> Vector3:
	return kernel.get3(id, field)


static func set3(id: int, field: int, v: Vector3) -> void:
	kernel.set3(id, field, v)


static func get2(id: int, field: int) -> Vector2:
	return Vector2(kernel.get_f(id, field), kernel.get_f(id, field + 1))


static func set2(id: int, field: int, v: Vector2) -> void:
	kernel.set_f(id, field, v.x)
	kernel.set_f(id, field + 1, v.y)


static func set_flag(id: int, flag: int, on: bool) -> void:
	kernel.set_flag(id, flag, 1 if on else 0)


static func flag(id: int, which: int) -> bool:
	return kernel.flag(id, which) != 0


## The slot of animal `d` in the kernel's list (-1 for none): where it is goes
## there from now on (`update_eyes`).
static func eye_slot(d: Object) -> int:
	if not is_instance_valid(d):
		return -1
	var key := d.get_instance_id()
	var slot: int = _eye_of.get(key, -1)
	if slot < 0:
		slot = _eyes.size()
		_eyes.append(d)
		_eyes_live.append(slot)
		_targets.append(NAN)
		_targets.append(0.0)
		_eye_of[key] = slot
		var p: Vector3 = d.get("position")
		kernel.set_eye(slot, p.x, p.z)
	return slot


## Once a tick: where each animal someone has an eye on now is. One that has
## died or gone is struck off.
static func update_eyes() -> void:
	var k := 0
	while k < _eyes_live.size():
		var slot := _eyes_live[k]
		var d: Variant = _eyes[slot]
		if not is_instance_valid(d) or d.dead:
			kernel.clear_eye(slot)
			_targets[slot * 2] = NAN
			_eyes[slot] = null
			_eyes_live[k] = _eyes_live[_eyes_live.size() - 1]
			_eyes_live.resize(_eyes_live.size() - 1)
			continue
		var p: Vector3 = d.position
		kernel.set_eye(slot, p.x, p.z)
		k += 1


## Heads follow the eyes as of the guest tick. Poses and places at the rail
## have always used positions after the animals move, later on the same tick.
## Read them once per draw, including changes between ticks. Single guests
## drawn in the same batch use that snapshot.
static func watch_targets(refresh: bool) -> PackedFloat32Array:
	if refresh:
		for slot in _eyes_live:
			var d: Variant = _eyes[slot]
			if is_instance_valid(d) and not d.dead:
				var p: Vector3 = d.position
				_targets[slot * 2] = p.x
				_targets[slot * 2 + 1] = p.z
			else:
				_targets[slot * 2] = NAN
	return _targets


## The buffers for the guests in view: one a body type (`INSTANCE` floats a
## guest: the transform row by row, white, the shader's custom data) and, last,
## the blobs' (`BLOB` floats). In view: within `reach` of `cam` and inside
## every plane of `planes` (normal and d, four numbers a plane) by `margin`.
static func render(cam: Vector3, reach: float, planes: PackedFloat32Array, margin: float, variants: int) -> Array[PackedFloat32Array]:
	var t0 := Sim.clock()
	kernel.render(cam, reach * reach, planes, margin, variants)
	Sim.charge("jobs.guest render", t0)
	var out: Array[PackedFloat32Array] = []
	for v in variants:
		out.append(kernel.buffer(v))
	out.append(kernel.blob_buffer())
	return out


# --- The kernel's references (--guesttest) -------------------------------------
# Each is the function of the same name in native/src/guests.zig, step for
# step, on the row at `o` of `st`.

## `needs`: the time in the park, the needs, the wrapper and the time to the
## next thought (`Visitor._simulate`'s start, as it was).
static func needs_gd(st: PackedFloat64Array, o: int, dt: float, every: float) -> int:
	var code := 0
	var flags := int(st[o + FLAGS])
	var state := int(st[o + STATE])
	st[o + TIME] += dt
	if state != Visitor.S.LEAVE and flags & NO_NEEDS == 0:
		var need_dt := dt * (0.35 if state == Visitor.S.RIDE else 1.0)
		st[o + HUNGER] = minf(1.0, st[o + HUNGER] + need_dt / 220.0)
		st[o + THIRST] = minf(1.0, st[o + THIRST] + need_dt / 200.0)
		st[o + BLADDER] = minf(1.0, st[o + BLADDER] + need_dt / 200.0)
	if state != Visitor.S.USE and state != Visitor.S.RIDE and state != Visitor.S.LEAVE:
		st[o + ENERGY] = maxf(0.0, st[o + ENERGY] - st[o + TIRE] * dt * (2.5 if state == Visitor.S.FLEE else 1.0))
	if st[o + LITTER] >= 0.0 and flags & HIDDEN == 0:
		st[o + LITTER] -= dt
		if st[o + LITTER] < 0.0:
			code |= LITTERED
	st[o + THINK] -= dt
	if st[o + THINK] <= 0.0:
		st[o + TDT] = minf(every - st[o + THINK], every * 4.0)
		st[o + THINK] = every
		code |= THINKS
	return code


## `move` (`Visitor._move`): along `route`, the points still to walk to (the
## first one next; a point reached is taken off).
static func walk_gd(st: PackedFloat64Array, o: int, route: PackedVector2Array, dt: float, version: float, map: ParkMap) -> int:
	if not route.is_empty() and st[o + ROUTE_VER] != version:
		return REROUTE
	if route.is_empty():
		return ARRIVED
	var flags := int(st[o + FLAGS])
	var state := int(st[o + STATE])
	var step := (Visitor.RUN_SPEED if state == Visitor.S.FLEE else st[o + SPEED] * (0.75 if st[o + ENERGY] < 0.2 else 1.0) * (0.5 if flags & DOWN != 0 else 1.0)) * dt
	if flags & HURRY != 0:
		step *= Visitor.RAIN_HURRY
	while not route.is_empty():
		var tx: float = route[0].x
		var tz: float = route[0].y
		var dx := tx - st[o + SX]
		var dz := tz - st[o + SZ]
		var dist := sqrt(dx * dx + dz * dz)
		if dist <= step:
			st[o + SX] = tx
			st[o + SZ] = tz
			route.remove_at(0)
			step -= dist
			if step < 0.02:
				break
		else:
			st[o + SX] += dx / dist * step
			st[o + SZ] += dz / dist * step
			st[o + SYAW] = atan2(dx, dz)
			break
	st[o + ROUTE_N] = route.size()
	st[o + SY] = map.ground_y(st[o + SX], st[o + SZ])
	return 0


## `stepSolo`: the rest of a tick for one who decides for themselves, or a patient.
static func step_gd(st: PackedFloat64Array, o: int, route: PackedVector2Array, dt: float, version: float, map: ParkMap) -> int:
	var flags := int(st[o + FLAGS])
	var state := int(st[o + STATE])
	if flags & DOWN != 0:
		match state:
			Visitor.S.WALK:
				st[o + ROTX] = 0.0
				return walk_gd(st, o, route, dt, version, map)
			Visitor.S.USE:
				st[o + WAIT] -= dt
				return TREATED if st[o + WAIT] <= 0.0 else 0
			Visitor.S.DOWN, Visitor.S.RIDE:
				return 0
		return LOST
	match state:
		Visitor.S.PAUSE, Visitor.S.USE, Visitor.S.QUEUE, Visitor.S.WAIT_BUS:
			st[o + WAIT] -= dt
			return WAITED if st[o + WAIT] <= 0.0 else 0
		Visitor.S.RIDE:
			return 0
	return walk_gd(st, o, route, dt, version, map)


## `standBy`: a leader keeps within a step of the one who is down, at (down_x, down_z).
static func stand_by_gd(st: PackedFloat64Array, o: int, down_x: float, down_z: float, dt: float, map: ParkMap) -> void:
	var dx := down_x - st[o + SX]
	var dz := down_z - st[o + SZ]
	var dist := sqrt(dx * dx + dz * dz)
	if dist > 1.6:
		var step := minf(dist - 1.5, st[o + SPEED] * dt)
		st[o + SX] += dx / dist * step
		st[o + SZ] += dz / dist * step
		st[o + SYAW] = atan2(dx, dz)
		st[o + SY] = map.ground_y(st[o + SX], st[o + SZ])


## `follow`: one who walks with a party, at the row's SX, SZ facing SYAW: on to
## their place beside the leader (at `lead`, `slot` in the leader's frame
## turned by `face`), faster the further behind, at most `top` meters a
## second. Standing, they turn the way the leader faces (`lead_yaw`).
static func follow_gd(st: PackedFloat64Array, o: int, dt: float, lead_x: float, lead_z: float, slot_x: float, slot_z: float, face: float, top: float, lead_yaw: float, map: ParkMap) -> int:
	# Their place beside the leader: the slot turned about the upright by `face`.
	var c := cos(face)
	var s := sin(face)
	var tx := lead_x + slot_x * c + slot_z * s
	var tz := lead_z - slot_x * s + slot_z * c
	var x := st[o + SX]
	var z := st[o + SZ]
	var yaw := st[o + SYAW]
	var dx := tx - x
	var dz := tz - z
	var dist := sqrt(dx * dx + dz * dz)
	var code := 0
	if dist > 10.0:
		# Just off a bus or out of a building: rejoin at once.
		x = tx
		z = tz
	elif dist > 0.06:
		# The further behind, the faster: they settle into the leader's pace a
		# short step back instead of stopping and starting.
		var speed := minf(top, dist * 3.2)
		var step := minf(dist, speed * dt)
		x += dx / dist * step
		z += dz / dist * step
		if dist > 0.2:
			yaw = atan2(dx, dz)
		if speed > 0.2:
			code |= MOVING
	if code & MOVING == 0:
		yaw = lerp_angle(yaw, lead_yaw, minf(1.0, dt * 4.0))
	st[o + SX] = x
	st[o + SY] = map.ground_y(x, z)
	st[o + SZ] = z
	st[o + SYAW] = yaw
	return code


## `followRow`: a follower's tick, beside the leader whose row is at `lo` of `lead`.
static func follow_row_gd(st: PackedFloat64Array, o: int, lead: PackedFloat64Array, lo: int, dt: float, map: ParkMap) -> void:
	var flags := int(st[o + FLAGS]) & ~PACING
	if flags & HIDDEN != 0:
		st[o + SX] = lead[lo + SX]
		st[o + SY] = lead[lo + SY]
		st[o + SZ] = lead[lo + SZ]
	else:
		var top := Visitor.RUN_SPEED if int(st[o + STATE]) == Visitor.S.FLEE else maxf(st[o + SPEED], lead[lo + SPEED]) * 1.45
		if follow_gd(st, o, dt, lead[lo + SX], lead[lo + SZ], st[o + SLOTX], st[o + SLOTZ], lead[lo + HEAD], top, lead[lo + SYAW], map) & MOVING != 0:
			flags |= PACING
	st[o + FLAGS] = flags
	st[o + HEAD] = st[o + SYAW]


## `turnHead`: the way they are heading comes round to the way they face.
static func turn_head_gd(st: PackedFloat64Array, o: int, dt: float) -> void:
	var moved := st[o + SX] != st[o + PX] or st[o + SZ] != st[o + PZ]
	st[o + HEAD] = lerp_angle(st[o + HEAD], st[o + SYAW], 1.0 - exp(-dt * (9.0 if moved else 5.0)))


## `pushApart` (`ParkSim._separate`, as it was): rows `ia` and `ib` of `st`
## closer than `space` lean apart, `most` meters at most.
static func push_gd(st: PackedFloat64Array, ia: int, ib: int, space: float, most: float) -> void:
	var a := ia * ROW
	var b := ib * ROW
	var dx := st[a + SX] - st[b + SX]
	var dz := st[a + SZ] - st[b + SZ]
	var d2 := dx * dx + dz * dz
	if d2 >= space * space:
		return
	var d := sqrt(d2)
	var push := (space - d) * 0.5
	if d < 0.02:
		# On the same spot: part them the same way every time.
		var ang := float(((ia * 2654435761) ^ (ib * 40503)) % 628) * 0.01
		dx = cos(ang)
		dz = sin(ang)
		d = 1.0
	var px := dx / d * push
	var pz := dz / d * push
	_limit(st, a, st[a + PTX] + px, st[a + PTZ] + pz, most)
	_limit(st, b, st[b + PTX] - px, st[b + PTZ] - pz, most)


static func _limit(st: PackedFloat64Array, o: int, x: float, z: float, most: float) -> void:
	var length := sqrt(x * x + z * z)
	if length > 0.0 and most < length:
		st[o + PTX] = x / length * most
		st[o + PTZ] = z / length * most
	else:
		st[o + PTX] = x
		st[o + PTZ] = z


## `guests.deck`'s reference (the end of `Visitor._present_deck` as it was):
## one on a viewing deck or its stairs is drawn a step nearer (gx, gy, gz),
## at the pace of the way (`on_way`) or easing into the place. One who
## stands turns to `turn_to` (not a number: stays as they are).
static func deck_gd(st: PackedFloat64Array, o: int, dt: float, gx: float, gy: float, gz: float, on_way: bool, turn_to: float, stride_k: float) -> void:
	var tx := gx - st[o + DX]
	var ty := gy - st[o + DY]
	var tz := gz - st[o + DZ]
	var gap := sqrt(tx * tx + ty * ty + tz * tz)
	var body := st[o + SCALE]
	var speed := (2.2 if on_way else minf(1.0, gap * 3.0 + 0.15)) * body
	var dist := minf(gap, speed * dt)
	if gap > 0.02:
		st[o + DX] += tx / gap * dist
		st[o + DY] += ty / gap * dist
		st[o + DZ] += tz / gap * dist
	else:
		dist = 0.0
	st[o + PACE] = lerpf(st[o + PACE], dist / maxf(dt, 0.0001), 1.0 - exp(-dt * 8.0))
	var pace := st[o + PACE] / body
	if pace < 0.1:
		st[o + STRIDE] = move_toward(st[o + STRIDE], 0.0, dt * 2.5)
		if not is_nan(turn_to):
			st[o + DYAW] = lerp_angle(st[o + DYAW], turn_to, 1.0 - exp(-dt * 4.0))
	else:
		st[o + STRIDE] = move_toward(st[o + STRIDE], Gait.swing(minf(pace, 1.3)) * stride_k, dt * 2.5)
		if sqrt(tx * tx + tz * tz) > 0.03:
			st[o + DYAW] = lerp_angle(st[o + DYAW], atan2(tx, tz), 1.0 - exp(-dt * 9.0))
	st[o + PHASE] += dist * Gait.cadence(maxf(st[o + STRIDE], 0.12), body)
	st[o + WPHASE] = st[o + PHASE]


## `present` (`Visitor._present`'s end, as it was): a guest on the ground,
## simulated at (px, py, pz): the drawn place follows a moment behind, keeping
## the place the crowd gave it (PLACEX, PLACEZ, exact if FIRM) and clear of
## others (PTX, PTZ), and the legs go by the ground really covered.
static func present_gd(st: PackedFloat64Array, o: int, dt: float, px: float, py: float, pz: float, map: ParkMap) -> int:
	var flags := int(st[o + FLAGS])
	var firm := flags & FIRM != 0
	var yaw := st[o + SYAW]
	var rot_x := st[o + ROTX]
	var place_x := st[o + PLACEX]
	var place_z := st[o + PLACEZ]
	var jx := px + st[o + PLX] - st[o + DX]
	var jz := pz + st[o + PLZ] - st[o + DZ]
	if flags & DRAWN == 0 or jx * jx + jz * jz > 9.0:
		# New here, or just off a bus or out of a building.
		st[o + FLAGS] = float(flags | DRAWN)
		st[o + PLX] = place_x if firm else 0.0
		st[o + PLZ] = place_z if firm else 0.0
		st[o + DX] = px + st[o + PLX]
		st[o + DY] = py
		st[o + DZ] = pz + st[o + PLZ]
		st[o + DYAW] = yaw
		st[o + WYAW] = yaw
		st[o + PUSHX] = 0.0
		st[o + PUSHZ] = 0.0
		st[o + PACE] = 0.0
		st[o + STRIDE] = 0.0
		return NEW
	var code := 0
	# The push from other guests eases in and out; none in an exact place.
	var w := 1.0 - exp(-dt * 3.0)
	var push_x := lerpf(st[o + PUSHX], 0.0 if firm else st[o + PTX], w)
	var push_z := lerpf(st[o + PUSHZ], 0.0 if firm else st[o + PTZ], w)
	st[o + PUSHX] = push_x
	st[o + PUSHZ] = push_z
	# The place within the cell moves toward the one wanted.
	var pl_x := st[o + PLX]
	var pl_z := st[o + PLZ]
	var delta := dt * (1.6 if firm else 0.7)
	var vx := place_x - pl_x
	var vz := place_z - pl_z
	var vlen := sqrt(vx * vx + vz * vz)
	if vlen <= delta or vlen < 0.00001:
		pl_x = place_x
		pl_z = place_z
	else:
		pl_x += vx / vlen * delta
		pl_z += vz / vlen * delta
	st[o + PLX] = pl_x
	st[o + PLZ] = pl_z
	var k := 1.0 - exp(-dt * Visitor.LAG)
	var dx := (px + push_x + pl_x - st[o + DX]) * k
	var dz := (pz + push_z + pl_z - st[o + DZ]) * k
	var x := st[o + DX] + dx
	var z := st[o + DZ] + dz
	st[o + DX] = x
	st[o + DZ] = z
	st[o + DY] = py if pl_x * pl_x + pl_z * pl_z < 0.04 else map.ground_y(x, z)
	var dist := sqrt(dx * dx + dz * dz)
	var pace_now := lerpf(st[o + PACE], dist / dt, 1.0 - exp(-dt * 8.0))
	st[o + PACE] = pace_now
	# Leg lengths: a child takes more, shorter steps over the same ground.
	var scale := st[o + SCALE]
	var pace := pace_now / scale
	var stride := st[o + STRIDE]
	if pace < 0.1 or rot_x != 0.0:
		stride = move_toward(stride, 0.0, dt * 2.5)
		code |= STAND
	else:
		stride = move_toward(stride, Gait.swing(pace) * st[o + STRIDEK], dt * 2.5)
		if dist > 0.0005:
			st[o + DYAW] = lerp_angle(st[o + DYAW], atan2(dx, dz), 1.0 - exp(-dt * 9.0))
		st[o + WYAW] = st[o + DYAW]
		st[o + HEADK] = 0.0
		st[o + HEADYAW] = 0.0
		if stride > 0.2:
			code |= WALKED
	st[o + STRIDE] = stride
	var phase := st[o + PHASE] + dist * Gait.cadence(maxf(stride, 0.12), scale)
	st[o + PHASE] = phase
	st[o + WPHASE] = phase
	return code


## `stand` (`Visitor._stand`, as it was): the arms settle into a pose chosen
## as they stop (CHOOSE_POSE: the script chooses), and someone with a view of
## an animal turns to it and follows it with the head. `eyes`: x, z of each
## animal that may be watched (not a number: gone); (center_x, center_z):
## where the drawn members of their party are on average, if more than one
## is drawn (`many`).
static func stand_gd(st: PackedFloat64Array, o: int, dt: float, eyes: PackedFloat32Array, center_x: float, center_z: float, many: bool) -> int:
	var code := 0
	var flags := int(st[o + FLAGS])
	var lying := st[o + ROTX] != 0.0
	if flags & POSED == 0:
		st[o + FLAGS] = float(flags | POSED)
		code |= CHOOSE_POSE
	elif lying:
		st[o + POSE] = 0.0
	var state := int(st[o + STATE])
	var watching := not lying and st[o + STRIDE] <= 0.0 and (state == Visitor.S.PAUSE or state == Visitor.S.WAIT_BUS or state == Visitor.S.QUEUE) and flags & DOWN == 0
	var to_it := 0.0
	if watching:
		var e := int(st[o + EYED]) if st[o + EYED] >= 0.0 else -1
		watching = false
		if e >= 0 and e * 2 + 1 < eyes.size() and not is_nan(eyes[e * 2]):
			var dx: float = eyes[e * 2] - st[o + DX]
			var dz: float = eyes[e * 2 + 1] - st[o + DZ]
			watching = dx * dx + dz * dz < Visitor.WATCH_REACH * Visitor.WATCH_REACH
			to_it = atan2(dx, dz)
	if watching and state == Visitor.S.PAUSE:
		# The whole body comes round to face it, unhurried.
		st[o + DYAW] = lerp_angle(st[o + DYAW], to_it, 1.0 - exp(-dt * 2.2))
	else:
		var plain := is_nan(st[o + FACE])
		var face := st[o + SYAW] if plain else st[o + FACE]
		if plain and not watching and not lying and state == Visitor.S.PAUSE and flags & GROUP != 0 and many:
			# A party that has stopped with nothing to look at turns to itself.
			var mx := center_x - st[o + DX]
			var mz := center_z - st[o + DZ]
			if mx * mx + mz * mz > 0.04:
				face = atan2(mx, mz)
		st[o + DYAW] = lerp_angle(st[o + DYAW], face, 1.0 - exp(-dt * (5.0 if face == st[o + SYAW] else 2.5)))
		if not watching and plain:
			st[o + WYAW] = lerp_angle(st[o + WYAW], st[o + SYAW], 1.0 - exp(-dt * 5.0))
	st[o + HEADK] = move_toward(st[o + HEADK], 1.0 if watching else 0.0, dt * 1.8)
	var want := clampf(wrapf(to_it - st[o + DYAW], -PI, PI), -Visitor.HEAD_TURN, Visitor.HEAD_TURN) if watching else 0.0
	st[o + HEADYAW] = lerpf(st[o + HEADYAW], want, 1.0 - exp(-dt * 4.0))
	return code


## `draw`: one guest's frame (row `id`), `alpha` of the way from where the
## tick before last had them to where the last has them. Within `far2`
## (meters, squared) of `eye` (INF: no camera) the crowd is asked for their
## place now and then.
static func draw_gd(st: PackedFloat64Array, o: int, id: int, dt: float, frame_alpha: float, eye: Vector3, far2: float, eyes: PackedFloat32Array, center_x: float, center_z: float, many: bool, map: ParkMap) -> int:
	var code := 0
	var near := true
	if absf(eye.x) < 1.0e30 and absf(eye.y) < 1.0e30 and absf(eye.z) < 1.0e30:
		var ex := st[o + SX] - eye.x
		var ey := st[o + SY] - eye.y
		var ez := st[o + SZ] - eye.z
		near = ex * ex + ey * ey + ez * ez <= far2
	if near:
		st[o + PLACE_T] -= dt
		if st[o + PLACE_T] <= 0.0:
			st[o + PLACE_T] = Crowd.EVERY * (0.8 + 0.4 * float(id % 8) / 8.0)
			code |= ASK_PLACE
	var px := st[o + SX]
	var py := st[o + SY]
	var pz := st[o + SZ]
	if frame_alpha < 1.0:
		var jx := px - st[o + PX]
		var jz := pz - st[o + PZ]
		# (A jump is not walked: off a bus, out of a building.)
		if jx * jx + jz * jz <= 9.0:
			px = st[o + PX] + jx * frame_alpha
			py = st[o + PY] + (py - st[o + PY]) * frame_alpha
			pz = st[o + PZ] + jz * frame_alpha
	var answer := present_gd(st, o, dt, px, py, pz, map)
	if answer & WALKED != 0:
		st[o + FLAGS] = float(int(st[o + FLAGS]) & ~POSED)
	if answer & STAND != 0:
		code |= stand_gd(st, o, dt, eyes, center_x, center_z, many)
	return code


## `render` in GDScript, on `st`.
static func render_gd(st: PackedFloat64Array, cam: Vector3, reach: float, planes: PackedFloat32Array, margin: float, variants: int) -> Array[PackedFloat32Array]:
	var slots := st.size() / ROW
	var reach2 := reach * reach
	var plane_n := planes.size() / 4
	# Who is in view, and how many of each body type.
	var seen := PackedInt32Array()
	var counts := PackedInt32Array()
	counts.resize(variants)
	for i in slots:
		var o := i * ROW
		var flags := int(st[o + FLAGS])
		if flags & IN_PARK == 0 or (flags & HIDDEN != 0 and flags & BUS_WALK == 0):
			continue
		var q := o + (DX if flags & DRAWN != 0 else SX)
		var x := st[q]
		var y := st[q + 1]
		var z := st[q + 2]
		var ex := x - cam.x
		var ey := y - cam.y
		var ez := z - cam.z
		if ex * ex + ey * ey + ez * ez > reach2:
			continue
		var outside := false
		for pl in plane_n:
			if planes[pl * 4] * x + planes[pl * 4 + 1] * y + planes[pl * 4 + 2] * z - planes[pl * 4 + 3] > margin:
				outside = true
				break
		if outside:
			continue
		var variant := int(st[o + VARIANT])
		if variant < 0 or variant >= variants:
			continue
		seen.append(i)
		counts[variant] += 1
	var out: Array[PackedFloat32Array] = []
	for v in variants:
		var buf := PackedFloat32Array()
		buf.resize(counts[v] * INSTANCE)
		out.append(buf)
		counts[v] = 0
	var blobs := PackedFloat32Array()
	blobs.resize(seen.size() * BLOB)
	var shown := 0
	for i in seen:
		var o := i * ROW
		var drawn := int(st[o + FLAGS]) & DRAWN != 0
		var q := o + (DX if drawn else SX)
		var x := st[q]
		var y := st[q + 1]
		var z := st[q + 2]
		var variant := int(st[o + VARIANT])
		# rotation.x lays a guest who has collapsed on the ground:
		# (Basis(UP, yaw) * Basis(RIGHT, rot_x)).scaled_local(body_scale).
		var yaw := st[o + (DYAW if drawn else SYAW)]
		var rx := st[o + ROTX]
		var c := cos(yaw)
		var s := sin(yaw)
		var ca := cos(rx)
		var sa := sin(rx)
		var sf := st[o + SCALE]
		var wide := st[o + FRAME] * sf
		var buf := out[variant]
		var b := counts[variant] * INSTANCE
		counts[variant] += 1
		buf[b] = c * wide
		buf[b + 1] = s * sa * sf
		buf[b + 2] = s * ca * wide
		buf[b + 3] = x
		buf[b + 4] = 0.0
		buf[b + 5] = ca * sf
		buf[b + 6] = -sa * wide
		buf[b + 7] = y
		buf[b + 8] = -s * wide
		buf[b + 9] = c * sa * sf
		buf[b + 10] = c * ca * wide
		buf[b + 11] = z
		# Color (white), then custom data as Person.custom packs it: walk
		# phase and stride, or the head's turn while standing, then the look.
		buf[b + 12] = 1.0
		buf[b + 13] = 1.0
		buf[b + 14] = 1.0
		buf[b + 15] = 1.0
		var stride := st[o + STRIDE]
		if stride <= 0.0 and st[o + HEADK] > 0.0:
			buf[b + 16] = st[o + HEADYAW]
			buf[b + 17] = -1.0 - st[o + HEADK]
		else:
			buf[b + 16] = fposmod(st[o + WPHASE], TAU)
			buf[b + 17] = stride
		buf[b + 18] = st[o + ZA]
		buf[b + 19] = float(int(st[o + WA]) | (int(st[o + POSE]) << 6))
		var bo := shown * BLOB
		var bs := 0.45 * sf
		blobs[bo] = bs
		blobs[bo + 3] = x
		blobs[bo + 5] = 1.0
		blobs[bo + 7] = y + 0.05
		blobs[bo + 10] = bs
		blobs[bo + 11] = z
		shown += 1
	out.append(blobs)
	return out


## The old visitor loop, applied to copies of the animals' watch totals
## and recent hidden cells. Use the park's own sight lines from the guest's
## left-to-right list, independent of the native spatial query and show data.
static func observe_gd(eye: Vector3, reach: float, tdt: float, carn: float, herb: float,
		ignore: int, obscured: float, clear_t: float, watches: Array) -> PackedFloat64Array:
	var report := PackedFloat64Array([0.0, -1.0, obscured, clear_t, 0.0])
	var best := 0.08
	for j in kernel.near(ANIMALS, eye, reach + Visitor.NEAR_SLACK):
		var d: Dinosaur = Game.live(Visitor._animals[j])
		if d == null or d.in_hidden_pen():
			continue
		var dist := eye.distance_to(d.position)
		if dist > reach:
			continue
		var code := 0
		var raw := 0.0 if d.dead else d.wow() * (1.0 - dist / reach)
		var concern := Visitor.DEAD_SEEN if d.dead else (Visitor.SICK_SEEN if d.sick else 0)
		var check := dist < 25.0 and (concern & ~ignore) != 0
		if raw <= 0.02 and not check:
			continue
		var clear := Game.map.sight(eye + Visitor.EYE, d.sight_point())
		report[4] += 1.0
		if check and clear >= Taste.KILL_SIGHT and not (d.dead and (ignore & Visitor.KILLED) != 0 and d.cause_of_death.begins_with("killed by")):
			code |= concern
			ignore |= concern
		if raw > 0.02:
			var g := raw * clear * d.showing()
			var weight := raw * tdt
			var values: Array = watches[j]
			values[0] += weight
			values[1] += weight * clear
			values[2] += weight * clear * d.showing()
			if clear < 0.5 and weight > 0.0:
				var cells: Array[Vector2i] = values[3]
				var c := d.cell()
				if cells.is_empty() or absi(cells[-1].x - c.x) + absi(cells[-1].y - c.y) >= 3:
					cells.erase(c)
					cells.append(c)
					if cells.size() > 8:
						cells.remove_at(0)
			report[0] += g * (carn if d.carnivore else herb)
			if g > best:
				best = g
				report[1] = j
			if raw > 0.25:
				if clear < Visitor.HIDDEN_SIGHT:
					report[2] += tdt
				elif clear > 0.7:
					report[3] += tdt
			if g > 0.25:
				code |= Visitor.SEEN
				if clear > 0.5:
					code |= Visitor.SHOWS.find(d.spectacle()) << 4
					if d.comfort < Dinosaur.UNHAPPY and dist < 30.0:
						code |= Visitor.UNHAPPY_SEEN
		if code:
			report.append(j)
			report.append(code)
	return report
