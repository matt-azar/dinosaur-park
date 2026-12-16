class_name Crowd
## How a crowd is drawn (Matt, 2026-12-10: "authentic" crowds). The simulation
## keeps every guest on the middle line of the path cells of its route, and a
## whole waiting line on one cell. Where within reach of that each guest is
## drawn (`Visitor._place`, an offset from its simulated position that
## `Visitor._present` eases to): walkers keep to the right of however wide the
## path is, each party on a line of its own, and that lane is the guest
## kernel's (`placeGuest`); watchers step up to the path's edge nearest the
## animal and spread along it, some in a second row; a queue for the tour, the
## balloon or the bus stands in line in the order it will board and shuffles
## up. Drawing only:
## nothing here feeds back into the simulation, and nothing uses the global
## RNG. The one thing that does reach the simulation is the panic that
## spreads (`alarm`, `spooked`, from `Visitor._think`).

## Seconds between one look at a guest's place and the next.
const EVERY := 0.4
const RAIL_REACH := 5.0      # furthest a watcher steps toward the animal
const RAIL_BACK := 0.2       # how far back from the edge the front row stands
const ROW := 0.6             # and the second row behind it
const LINE_GAP := 0.7        # between one in a line and the next

## Panic spreads from guest to guest: someone who runs from a dinosaur sets
## off those within `PANIC_REACH` who had not seen it, and they the next,
## `PANIC_HOPS` times at most.
const PANIC_REACH := 12.0
const PANIC_HOPS := 2
const PANIC_LASTS := 5.0     # game-seconds a runner goes on alarming others
const PANIC_WAVE := 0.07     # seconds a meter: it takes a moment to catch on
const PANIC_FEAR := 0.5      # of the fright of one who saw the animal

static var clock := 0.0      # game-seconds, from ParkSim
static var alarms: Array = []    # [x, z, clock, hops]
static var _changed := {}    # waiting lines with new membership or order
static var _leaders := PackedInt32Array()


static func reset() -> void:
	clock = 0.0
	alarms.clear()
	_changed.clear()
	_leaders.clear()


static func tick(dt: float) -> void:
	clock += dt
	while not alarms.is_empty() and clock - float(alarms[0][2]) > PANIC_LASTS:
		alarms.pop_front()


## Someone at `pos` has taken fright and run (`hops`: 0 saw the animal).
static func alarm(pos: Vector3, hops: int) -> void:
	if alarms.size() < 64:
		alarms.append([pos.x, pos.z, clock, hops])


## Whether a guest at `pos` sees people running: the hops the fright has made
## to reach here, or -1.
static func spooked(pos: Vector3) -> int:
	for a: Array in alarms:
		var hops: int = a[3]
		if hops >= PANIC_HOPS:
			continue
		var dx: float = a[0] - pos.x
		var dz: float = a[1] - pos.z
		var d2 := dx * dx + dz * dz
		if d2 < PANIC_REACH * PANIC_REACH and clock - float(a[2]) >= sqrt(d2) * PANIC_WAVE:
			return hops
	return -1


## Boarding can remove a whole busload in one tick. Pass the new order
## to the kernel just once before drawing. Followers use their leader's rank.
static func changed(b: Variant) -> void:
	if is_instance_valid(b) and not b.queue.is_empty():
		_changed[b] = true


static func forget(b: Variant) -> void:
	_changed.erase(b)


static func flush_lines() -> void:
	if _changed.is_empty():
		return
	for b in _changed:
		if not is_instance_valid(b):
			continue
		_leaders.clear()
		for v in b.queue:
			if is_instance_valid(v):
				_leaders.append(v._gid)
		GuestDraw.kernel.line_order(_leaders)
	_changed.clear()
