extends RefCounted
## Capture at a settled tick before the private kernel replays. See engine/entities.zig.
## Slots start at generation one. Only the local dictionaries use Godot objects as keys.

enum Kind { GUEST, DINOSAUR, STAFF, VEHICLE }
enum Role { NONE, CLEANER, GARDENER, SURVEYOR, GUARD, MANAGER, PALEONTOLOGIST,
	COMMUTER, RANGER, MAINTENANCE, TOUR, BUS, OLD_TRUCK, MEDIC, SECURITY }
const VEHICLES := {"ranger": Role.RANGER, "maintenance": Role.MAINTENANCE, "tour": Role.TOUR,
	"bus": Role.BUS, "old_truck": Role.OLD_TRUCK}
const LIMITS := [32768, 8192, 32768, 4096]


static func _ref(ids: Dictionary, obj: Variant) -> int:
	if typeof(obj) != TYPE_OBJECT or not is_instance_valid(obj):
		return 0
	return ids.get(obj, 0)


static func _row(file: FileAccess, number: int, role: int, shown: bool, x: float, y: float,
		z: float, vx: float, vz: float, half_width: float, leader: int, standby: int,
		vehicle: int, target: int) -> void:
	file.store_32(number)
	file.store_16(role)
	file.store_16(int(shown))
	for value: float in [x, y, z, vx, vz, half_width]:
		file.store_double(value)
	for link: int in [leader, standby, vehicle, target]:
		file.store_64(link)


static func _guest(file: FileAccess, v: Visitor, ids: Dictionary, vehicle: int, dt: float) -> void:
	var k := GuestDraw.kernel
	var i := v._gid
	var x := k.get_f(i, GuestDraw.SX)
	var z := k.get_f(i, GuestDraw.SZ)
	var lead := GuestDraw.guest(int(k.get_f(i, GuestDraw.LEADER)))
	var stay := GuestDraw.guest(int(k.get_f(i, GuestDraw.STANDBY)))
	# EYED is an eye slot, unrelated to a dinosaur's row. A slot may have expired.
	var eye := int(k.get_f(i, GuestDraw.EYED))
	var target := _ref(ids, GuestDraw._eyes[eye]) if eye >= 0 and eye < GuestDraw._eyes.size() else 0
	_row(file, v._n, Role.NONE, not v.hidden, x, k.get_f(i, GuestDraw.SY), z,
			(x - k.get_f(i, GuestDraw.PX)) / dt, (z - k.get_f(i, GuestDraw.PZ)) / dt,
			0.0, _ref(ids, lead), _ref(ids, stay), vehicle, target)


static func _dinosaur(file: FileAccess, d: Dinosaur, ids: Dictionary, vehicle: int) -> void:
	var k := Animals.K
	var i := d.row
	var speed := k.dget(i, Animals.D_SPEED)
	var heading := k.dget(i, Animals.D_HEADING)
	_row(file, int(k.dget(i, Animals.D_NUMBER)), Role.NONE, d.visible,
			k.dget(i, Animals.D_X), k.dget(i, Animals.D_Y), k.dget(i, Animals.D_Z),
			sin(heading) * speed, cos(heading) * speed, 0.0, 0, 0, vehicle, _ref(ids, d._target))


static func _staff(file: FileAccess, w: StaffWalker, ids: Dictionary, vehicle: int, role: int, dt: float) -> void:
	var target := 0
	if w is Guard:
		target = _ref(ids, w.ward)
	elif w is Surveyor:
		target = _ref(ids, w._guest)
	elif w is Commuter:
		target = _ref(ids, w.worker)
	var p := w.position
	var speed := (w._ease.to - w._ease.from) / dt
	_row(file, 0, role, w.visible, p.x, p.y, p.z, speed.x, speed.z, 0.0, 0, 0, vehicle, target)


static func _vehicle(file: FileAccess, d: Drive, ids: Dictionary, role: int) -> void:
	var target := 0
	if d.owner is Vehicle:
		target = _ref(ids, (d.owner as Vehicle).job.get("target"))
	var p := d.owner.position
	_row(file, 0, role, d.owner.visible, p.x, p.y, p.z, sin(d.heading) * d.speed,
			cos(d.heading) * d.speed, d.width * 0.5, 0, 0, 0, target)


## Each guest, commuter or animal names its carrier. Vehicle.riders contains
## party leaders. Count everyone in those parties, just as Vehicle.aboard does.
static func _passengers(v: Vehicle, id: int, aboard: Dictionary) -> bool:
	var before := aboard.size()
	for lead in v.riders:
		if not is_instance_valid(lead) or lead.dead:
			continue
		if lead.party == null:
			aboard[lead] = id
		else:
			for m in lead.party.members:
				if is_instance_valid(m) and not m.dead:
					aboard[m] = id
	for c: Variant in v.staff_riders:
		if is_instance_valid(c):
			aboard[c] = id
	if aboard.size() - before != v.aboard():
		return false
	if is_instance_valid(v.carrying):
		aboard[v.carrying] = id
	return true


static func write(file: FileAccess, tree: SceneTree) -> bool:
	var st: Staff = tree.root.get_node("Game").staff
	var dt: float = tree.root.get_node("Sim").TICK
	var pools: Array[Array] = [[], [], [], []]
	var roles := {}
	for i in GuestDraw.owners.size():
		var v := GuestDraw.guest(i)
		if v != null and v._gid != i:
			return false
		pools[Kind.GUEST].append(v)
	for i in Animals.dinos.size():
		var d := Animals.dino_of(i)
		if d != null and d.row != i:
			return false
		pools[Kind.DINOSAUR].append(d)
	# All walkers in Staff.sim_tick order, including commuters and both advisers.
	var walkers := [st.cleaners, st.gardeners, st.surveyors, st.guards, st.managers,
			st.paleontologists, st.shifts.commuters]
	for i in walkers.size():
		for w: StaffWalker in walkers[i]:
			if is_instance_valid(w):
				pools[Kind.STAFF].append(w)
				roles[w] = Role.CLEANER + i
	# Same order as ParkSim._traffic. Preserve hidden vehicles as well.
	for d in Drive.all:
		var obj := d.owner
		if not is_instance_valid(obj):
			continue
		if obj is Vehicle and VEHICLES.has(obj.kind):
			roles[obj] = VEHICLES[obj.kind]
		elif obj is Medic:
			roles[obj] = Role.SECURITY if obj is SecurityCart else Role.MEDIC
		else:
			return false
		pools[Kind.VEHICLE].append(obj)

	var ids := {}
	for kind in pools.size():
		var pool := pools[kind]
		if pool.size() > LIMITS[kind]:
			return false
		for i in pool.size():
			if pool[i] != null:
				ids[pool[i]] = (1 << 32) | (kind << 24) | i
	var aboard := {}
	for obj: Node3D in pools[Kind.VEHICLE]:
		if obj is Vehicle:
			if not _passengers(obj, ids[obj], aboard):
				return false
		elif obj is Medic and is_instance_valid(obj.cargo):
			aboard[obj.cargo] = ids[obj]
	for obj: Object in aboard:
		if not ids.has(obj):
			return false

	var start := file.get_position()
	file.store_buffer("DPENTITY".to_ascii_buffer())
	var slots := 0
	for kind in pools.size():
		var pool := pools[kind]
		slots += pool.size()
		file.store_32(pool.size())
		file.store_32(pool.size() - pool.count(null))
		file.store_32(pool.find(null))  # initial free list in ascending row order
		for i in pool.size():
			file.store_32(1)
			var obj: Object = pool[i]
			if obj == null:
				file.store_32(pool.find(null, i + 1))
				continue
			file.store_32(-2)  # live
			var ride: int = aboard.get(obj, 0)
			match kind:
				Kind.GUEST:
					_guest(file, obj, ids, ride, dt)
				Kind.DINOSAUR:
					_dinosaur(file, obj, ids, ride)
				Kind.STAFF:
					_staff(file, obj, ids, ride, roles[obj], dt)
				Kind.VEHICLE:
					_vehicle(file, obj.get("drive"), ids, roles[obj])
	print("ENTITIES live=%d slots=%d walkers=%d vehicles=%d aboard=%d" % [
			ids.size(), slots, pools[Kind.STAFF].size(), pools[Kind.VEHICLE].size(), aboard.size()])
	return file.get_error() == OK and file.get_position() - start == 8 + 4 * 12 + 8 * slots + 88 * ids.size()
