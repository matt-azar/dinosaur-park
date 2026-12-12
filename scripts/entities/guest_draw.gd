class_name GuestDraw
## Where and how every guest is drawn: a row of numbers a guest, stepped once
## a guest a frame (`present`, from `Visitor._present`) and turned into the
## MultiMesh buffers for all of them at once (`render`, from VisitorRenderer).
##
## The rows live in the native library's `GuestKernel` (native/src/guests.zig,
## docs/native.md) and both steps run there: the game does not start without
## the library (2026-12-12), so `kernel` is never null. `present_gd`,
## `render_gd` and `follow_gd` are the kernel's references in `--guesttest`
## (the same sums in the same order), not called by the game. The branches
## below for a missing kernel are dead and go with workstream C's rewrite.
##
## Drawing only: the simulation keeps a guest at `position`. `Visitor`'s
## `draw_pos`, `draw_yaw`, `stride` and the rest read and write these rows.

## Numbers a guest, and where each is in the row (guests.zig has the same).
const ROW := 28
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
const SX := 15       # where the simulation has one who is not drawn yet
const SY := 16
const SZ := 17
const SYAW := 18
const ROTX := 19     # rotation.x: lying down
const FRAME := 20    # profile.frame
const SCALE := 21    # scale_factor
const ZA := 22       # look.x | look.y << 4 | gait << 7
const WA := 23       # look.z | look.w << 3
const POSE := 24
const VARIANT := 25
const FLAGS := 26
const STRIDEK := 27  # _stride_k

const USED := 1
const DRAWN := 2
const HIDDEN := 4
const BUS_WALK := 8
const IN_PARK := 16   # in the scene: only these are drawn

## What `present` answers (bits).
const STAND := 1    # standing or lying: `Visitor._stand` follows
const GROUND := 2   # (the kernel only) on a bridge cell: draw_pos.y comes from ParkMap.ground_y
const NEW := 4      # drawn here for the first time, or after a jump
const WALKED := 8   # striding out: the standing pose is chosen again at the next stop
const MOVING := 16  # (`follow`) walking to keep up, not standing in place

## Floats an instance in a guest MultiMesh buffer, and in the blobs'.
const INSTANCE := 20
const BLOB := 12

## The native kernel, or null.
static var kernel: Variant = null
## The rows without it.
static var rows := PackedFloat64Array()
## Who has each slot (a Visitor, or null).
static var owners: Array = []
static var _free: Array[int] = []
static var _started := false
static var _ground_frame := -1
static var _ground_key := ""


static func _start() -> void:
	_started = true
	kernel = Native.make("GuestKernel", 1)
	if kernel != null:
		kernel.set_gait(Gait.LEG, Gait.WALK_SWING, Gait.RUN_SWING, Gait.WALK_PACE, Gait.RUN_PACE)


## A slot for a new guest.
static func add(owner: Object) -> int:
	if not _started:
		_start()
	var id: int
	if kernel != null:
		id = kernel.add()
	elif not _free.is_empty():
		id = _free.pop_back()
	else:
		id = rows.size() / ROW
		rows.resize(rows.size() + ROW)
	if kernel == null:
		var o := id * ROW
		for i in ROW:
			rows[o + i] = 0.0
		rows[o + FLAGS] = USED
		rows[o + SCALE] = 1.0
		rows[o + FRAME] = 1.0
		rows[o + STRIDEK] = 1.0
	if id >= owners.size():
		owners.resize(id + 1)
	owners[id] = owner
	return id


static func remove(id: int) -> void:
	if id < 0 or id >= owners.size() or owners[id] == null:
		return
	owners[id] = null
	if kernel != null:
		kernel.remove(id)
	else:
		rows[id * ROW + FLAGS] = 0.0
		_free.append(id)


static func get_f(id: int, field: int) -> float:
	if kernel != null:
		return kernel.get(id, field)
	return rows[id * ROW + field]


static func set_f(id: int, field: int, value: float) -> void:
	if kernel != null:
		kernel.set(id, field, value)
	else:
		rows[id * ROW + field] = value


static func get3(id: int, field: int) -> Vector3:
	if kernel != null:
		return kernel.get3(id, field)
	var o := id * ROW + field
	return Vector3(rows[o], rows[o + 1], rows[o + 2])


static func set3(id: int, field: int, v: Vector3) -> void:
	if kernel != null:
		kernel.set3(id, field, v)
	else:
		var o := id * ROW + field
		rows[o] = v.x
		rows[o + 1] = v.y
		rows[o + 2] = v.z


static func get2(id: int, field: int) -> Vector2:
	if kernel != null:
		return Vector2(kernel.get(id, field), kernel.get(id, field + 1))
	var o := id * ROW + field
	return Vector2(rows[o], rows[o + 1])


static func set2(id: int, field: int, v: Vector2) -> void:
	if kernel != null:
		kernel.set(id, field, v.x)
		kernel.set(id, field + 1, v.y)
	else:
		var o := id * ROW + field
		rows[o] = v.x
		rows[o + 1] = v.y


static func set_flag(id: int, flag: int, on: bool) -> void:
	if kernel != null:
		kernel.set_flag(id, flag, 1 if on else 0)
	else:
		var o := id * ROW + FLAGS
		var f := int(rows[o])
		rows[o] = float(((f | flag) if on else (f & ~flag)) | USED)


## The kernel reads the ground from the terrain's heights and the map's
## bridge cells, which it shares until the script next writes them: handed
## over again, at most once a frame, when either says it changed.
static func _sync_ground() -> void:
	_ground_frame = Engine.get_process_frames()
	var t: Terrain = Game.terrain
	var m: ParkMap = Game.map
	if t == null or m == null:
		return
	var key := "%d %d %d %d" % [t.get_instance_id(), t.rev, m.get_instance_id(), m.bridge_rev]
	if key != _ground_key:
		_ground_key = key
		kernel.set_ground(t.heights, m.bridge, t.n, t.cell)


## A guest on the ground (not on a deck, a seat or at play), simulated at `p`
## facing `yaw`: the drawn place follows a moment behind, rounding corners and
## keeping the place the crowd gave it (`place`, exact if `firm`) and clear of
## others (`push_to`), and the legs go by the ground really covered.
static func present(id: int, dt: float, p: Vector3, yaw: float, rot_x: float, place: Vector2, firm: bool, push_to: Vector2) -> int:
	if kernel == null:
		return present_gd(rows, id * ROW, dt, p.x, p.y, p.z, yaw, rot_x, place.x, place.y, firm, push_to.x, push_to.y, Game.map)
	if _ground_frame != Engine.get_process_frames():
		_sync_ground()
	return present_native(kernel, id, dt, p.x, p.y, p.z, yaw, rot_x, place.x, place.y, firm, push_to.x, push_to.y, Game.map)


## `present` by kernel `k`: its sums, and the script's `ground_y` where the
## guest is drawn on a bridge (the kernel knows the ground, not the decks).
static func present_native(k: Variant, id: int, dt: float, px: float, py: float, pz: float, yaw: float, rot_x: float, place_x: float, place_z: float, firm: bool, push_to_x: float, push_to_z: float, map: ParkMap) -> int:
	var code: int = k.present(id, dt, px, py, pz, yaw, rot_x, place_x, place_z, 1 if firm else 0, push_to_x, push_to_z)
	if code & GROUND != 0:
		k.set(id, DY, map.ground_y(k.get(id, DX), k.get(id, DZ)))
		code &= ~GROUND
	return code


## `present` in GDScript, on the row at `o` of `st`.
static func present_gd(st: PackedFloat64Array, o: int, dt: float, px: float, py: float, pz: float, yaw: float, rot_x: float, place_x: float, place_z: float, firm: bool, push_to_x: float, push_to_z: float, map: ParkMap) -> int:
	st[o + SX] = px
	st[o + SY] = py
	st[o + SZ] = pz
	st[o + SYAW] = yaw
	st[o + ROTX] = rot_x
	var flags := int(st[o + FLAGS])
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
	var push_x := lerpf(st[o + PUSHX], 0.0 if firm else push_to_x, w)
	var push_z := lerpf(st[o + PUSHZ], 0.0 if firm else push_to_z, w)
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


## One who walks with a party, now at `at` facing `yaw`: on to their place
## beside the leader (at `lead`, `slot` in the leader's frame turned by `face`,
## the way the leader is drawn facing), faster the further behind, at most
## `top` meters a second. Standing, they turn the way the leader faces
## (`lead_yaw`). Simulation, not drawing: the new place is left in the row's
## SX, SY, SZ and SYAW (`get3(id, SX)`), and MOVING is answered while walking.
static func follow(id: int, dt: float, at: Vector3, yaw: float, lead: Vector3, slot: Vector3, face: float, top: float, lead_yaw: float) -> int:
	if kernel == null:
		return follow_gd(rows, id * ROW, dt, at.x, at.z, yaw, lead.x, lead.z, slot.x, slot.z, face, top, lead_yaw, Game.map)
	if _ground_frame != Engine.get_process_frames():
		_sync_ground()
	return follow_native(kernel, id, dt, at.x, at.z, yaw, lead.x, lead.z, slot.x, slot.z, face, top, lead_yaw, Game.map)


## `follow` by kernel `k`, and the script's `ground_y` on a bridge.
static func follow_native(k: Variant, id: int, dt: float, x: float, z: float, yaw: float, lead_x: float, lead_z: float, slot_x: float, slot_z: float, face: float, top: float, lead_yaw: float, map: ParkMap) -> int:
	var code: int = k.follow(id, dt, x, z, yaw, lead_x, lead_z, slot_x, slot_z, face, top, lead_yaw)
	if code & GROUND != 0:
		k.set(id, SY, map.ground_y(k.get(id, SX), k.get(id, SZ)))
		code &= ~GROUND
	return code


## `follow` in GDScript, on the row at `o` of `st`.
static func follow_gd(st: PackedFloat64Array, o: int, dt: float, x: float, z: float, yaw: float, lead_x: float, lead_z: float, slot_x: float, slot_z: float, face: float, top: float, lead_yaw: float, map: ParkMap) -> int:
	# Their place beside the leader: the slot turned about the upright by `face`.
	var c := cos(face)
	var s := sin(face)
	var tx := lead_x + slot_x * c + slot_z * s
	var tz := lead_z - slot_x * s + slot_z * c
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


## Slots of guests in view that are not drawn yet (new, or just out of a
## building): the renderer hands their simulated place over before `render`.
static func undrawn() -> PackedInt32Array:
	if kernel != null:
		return kernel.undrawn()
	var out := PackedInt32Array()
	var slots := rows.size() / ROW
	for i in slots:
		var f := int(rows[i * ROW + FLAGS])
		if f & IN_PARK != 0 and f & DRAWN == 0 and (f & HIDDEN == 0 or f & BUS_WALK != 0):
			out.append(i)
	return out


## The buffers for the guests in view: one a body type (`INSTANCE` floats a
## guest: the transform row by row, white, the shader's custom data) and, last,
## the blobs' (`BLOB` floats). In view: within `reach` of `cam` and inside
## every plane of `planes` (normal and d, four numbers a plane) by `margin`.
static func render(cam: Vector3, reach: float, planes: PackedFloat32Array, margin: float, variants: int) -> Array[PackedFloat32Array]:
	if kernel == null:
		return render_gd(rows, cam, reach, planes, margin, variants)
	kernel.render(cam, reach * reach, planes, margin, variants)
	var out: Array[PackedFloat32Array] = []
	for v in variants:
		out.append(kernel.buffer(v))
	out.append(kernel.blob_buffer())
	return out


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
