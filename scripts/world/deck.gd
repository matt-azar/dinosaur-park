class_name Deck
extends RefCounted
## The floor of a viewing building that people walk on: a Viewing Platform's
## landing, a Viewing Tower's deck, the floor of a Viewing Dome. Nothing of it
## is on the map (the buildings' cells stay solid): the owner walks it by
## `can_stand` (Player, busy "deck") and guests who use the building are drawn
## on it, at places along the rail first (`claim`, `spot`), instead of being
## hidden. People reach it by a Way: the stairs, or a dome's tunnel
## (`way_of`). The measures are those of the models in RideModels and Way
## (model space: front +Z, centered on the footprint).
##
## `Deck.of(b)` gives the deck a building leads to: its own, or for a Dome
## Entrance the floor of the dome its tunnel leads to (null without one).

const BODY := 0.27           # room a person needs from a rail, meters
const TOWER_FLOOR := Way.TOWER_FLOOR
const PLATFORM_FLOOR := 1.86
const DOME_FLOOR := Way.DOME_TOP.y

var building: Building       # the platform, tower or dome itself
var kind := ""               # "platform", "tower", "dome"
var xf := Transform3D.IDENTITY   # model space to the world
var mid := Vector3.ZERO      # middle of the floor, model space (y = the floor)
var half := Vector2.ZERO     # platform, tower: half the walkable floor (x, z)
var radius := 0.0            # dome: walkable radius
var door := Vector3.ZERO     # where people step onto the floor: the head of the stairs
var holes: Array[Rect2] = []      # stairwells in the floor (x, z), with a body's room round them
var way: Way                 # platform, tower: the stairs up, in the world (a dome's is its entrance's: way_of)
var spots: Array[Vector3] = []    # standing places, model space, the best first
var facing: Array[float] = []     # which way each looks (yaw, model space)
var users := {}              # Visitor instance id -> spot index
var _side := Vector2i.ZERO   # tower: the side its stairs are entered from
var _checked := 0

static var _all := {}        # Building instance id -> Deck


## The deck people reach by using `b`, or null.
static func of(b: Building) -> Deck:
	if not is_instance_valid(b):
		return null
	var kind: String = b.data.get("kind", "")
	if kind == "lookout":
		kind = "tower"   # his lookout in a reserve (Camp): the Viewing Tower's deck and stairs
	if kind == "dome_entrance":
		b = b.linked_dome()
		if b == null:
			return null
		kind = "dome"
	if kind != "viewing" and kind != "tower" and kind != "dome":
		return null
	var id := b.get_instance_id()
	var d: Deck = _all.get(id)
	if d == null or d.building != b:
		if _all.size() > 64:
			for k: int in _all.keys():
				if not is_instance_valid((_all[k] as Deck).building):
					_all.erase(k)
		d = Deck.new()
		d._setup(b, kind)
		_all[id] = d
	return d


## A building has been moved: its deck is measured again the next time it is asked for.
static func forget(b: Building) -> void:
	var d: Deck = _all.get(b.get_instance_id())
	if d != null:
		d.users.clear()
		_all.erase(b.get_instance_id())


func _setup(b: Building, k: String) -> void:
	building = b
	xf = Transform3D(Basis(Vector3.UP, b.rot * PI * 0.5), b.center())
	match k:
		"viewing":
			kind = "platform"
			mid = Vector3(0, PLATFORM_FLOOR, -0.37)
			half = Vector2(0.92 - BODY, 0.57 - BODY)
			door = Vector3(0, PLATFORM_FLOOR, mid.z + half.y - 0.02)
			way = Way.from(xf * PackedVector3Array([Vector3(0, 0, 1.3), Vector3(0, 0.05, 0.98), door + Vector3(0, 0, 0.10), door]))
			# Four at the rail over the fence, two behind them.
			for x: float in [-0.2, 0.2, -0.6, 0.6]:
				_spot(Vector3(x, mid.y, mid.z - half.y), PI)
			for x: float in [-0.42, 0.42]:
				_spot(Vector3(x, mid.y, mid.z + half.y - 0.05), PI)
		"tower":
			kind = "tower"
			mid = Vector3(0, TOWER_FLOOR, 0)
			half = Vector2(2.33 - BODY, 2.34 - BODY)
			# The last flight comes up through the floor in the front lane.
			door = Vector3(-Way.TOWER_LAND, TOWER_FLOOR, Way.TOWER_LANE)
			holes.append(Rect2(-Way.TOWER_RUN, -BODY, 2.33 + Way.TOWER_RUN, 1.0 + BODY * 2.0))
			_tower_way()
			# Round the rail, then the floor behind.
			var n := 7
			for ring in 3:
				var r := n / 2 - ring
				for iz in range(-r, r + 1):
					for ix in range(-r, r + 1):
						if maxi(absi(ix), absi(iz)) != r:
							continue
						var p := Vector3(ix * half.x / (n / 2), mid.y, iz * half.y / (n / 2))
						var out := 0.0
						if absi(ix) > absi(iz):
							out = PI / 2 if ix > 0 else -PI / 2
						else:
							out = 0.0 if iz > 0 else PI
						_spot(p, out)
		"dome":
			kind = "dome"
			mid = Vector3(0, DOME_FLOOR, 0)
			radius = 2.47 - BODY - 0.05
			door = Way.DOME_TOP + Vector3(0, 0, 0.32)
			var slot := Way.dome_slot_z() - 0.05
			holes.append(Rect2(-Way.SHAFT_HALF - BODY, slot - BODY, (Way.SHAFT_HALF + BODY) * 2.0, Way.DOME_TOP.z - slot + BODY))
			for ring: Array in [[radius - 0.05, 20], [1.45, 12], [0.7, 6]]:
				var count: int = ring[1]
				for i in count:
					var a := TAU * (i + 0.5) / count
					var p := mid + Vector3(sin(a), 0, cos(a)) * float(ring[0])
					_spot(p, a)


## A tower's stairs are entered from the side its path is on (the front if
## there is a path there, or none at all); looked at again now and then.
func _tower_way() -> void:
	_checked = Time.get_ticks_msec()
	var side := Vector2i(0, 1)
	var best := -2.0
	var back := xf.basis.inverse()
	for c in Game.map.access_cells(building, "visitor"):
		var l := back * (Game.map.cell_center(c) - xf.origin)
		var s := Vector2i(signi(roundi(l.x / 3.0)), 0) if absf(l.x) > absf(l.z) else Vector2i(0, signi(roundi(l.z / 3.0)))
		var score := float(s.y) + 0.1 * float(s.x)
		if s != Vector2i.ZERO and score > best:
			best = score
			side = s
	if side != _side or way == null:
		_side = side
		way = Way.from(xf * Way.tower_points(side))


func _spot(p: Vector3, yaw: float) -> void:
	# Not in a stairwell, nor in the way at the head of the stairs.
	if p.distance_to(door) < 0.75:
		return
	for h in holes:
		if h.grow(0.12).has_point(Vector2(p.x, p.z)):
			return
	spots.append(p)
	facing.append(yaw)


func floor_y() -> float:
	return xf.origin.y + mid.y


## A model-space point in the world.
func world(p: Vector3) -> Vector3:
	return xf * p


## Whether someone can stand at world position `p` (its height is not looked at).
func can_stand(p: Vector3) -> bool:
	var l := xf.affine_inverse() * p
	for h in holes:
		if h.has_point(Vector2(l.x, l.z)):
			return false
	if radius > 0.0:
		return Vector2(l.x, l.z).length() <= radius
	return absf(l.x - mid.x) <= half.x and absf(l.z - mid.z) <= half.y


## `p` moved to the nearest point of the floor, at floor height.
func clamp_to(p: Vector3) -> Vector3:
	var l := xf.affine_inverse() * p
	if radius > 0.0:
		var flat := Vector2(l.x, l.z).limit_length(radius - 0.01)
		l = Vector3(flat.x, mid.y, flat.y)
	else:
		l = Vector3(clampf(l.x, mid.x - half.x + 0.01, mid.x + half.x - 0.01), mid.y, clampf(l.z, mid.z - half.y + 0.01, mid.z + half.y - 0.01))
	return xf * l


## Where someone steps onto the floor (the end of the way up).
func entry() -> Vector3:
	return xf * door


## Whether world position `p` is at the head of the stairs.
func at_door(p: Vector3) -> bool:
	var l := xf.affine_inverse() * p
	return Vector2(l.x - door.x, l.z - door.z).length() < 0.6


## The walk from the ground to the deck `b` leads to: a platform's or a
## tower's stairs, or the tunnel from Dome Entrance `b` to its dome.
static func way_of(b: Building) -> Way:
	if not is_instance_valid(b):
		return null
	if b.data.get("kind", "") == "dome_entrance":
		var tunnel := Tunnel.of(b)
		return tunnel.way if tunnel != null else null
	var d := of(b)
	if d == null:
		return null
	if d.kind == "tower" and Time.get_ticks_msec() - d._checked > 2000:
		d._tower_way()
	return d.way


func free_spots() -> int:
	_prune()
	return spots.size() - users.size()


## A standing place for `who` (the same one while they keep it), -1 when all are taken.
func claim(who: Object) -> int:
	var id := who.get_instance_id()
	if users.has(id):
		return users[id]
	_prune()
	var taken := users.values()
	for i in spots.size():
		if not taken.has(i):
			users[id] = i
			return i
	return -1


## Another free place for `who`: the `pick`-th of those free (any number).
func move(who: Object, pick: int) -> int:
	var taken := users.values()
	var open: Array[int] = []
	for i in spots.size():
		if not taken.has(i):
			open.append(i)
	if open.is_empty():
		return claim(who)
	var i := open[absi(pick) % open.size()]
	users[who.get_instance_id()] = i
	return i


func release(who: Object) -> void:
	users.erase(who.get_instance_id())


func _prune() -> void:
	for id: int in users.keys():
		if not is_instance_id_valid(id):
			users.erase(id)


## World position of standing place `i`; with none (-1), somewhere on the
## floor chosen by `seed`.
func spot(i: int, seed := 0) -> Vector3:
	if i >= 0 and i < spots.size():
		return xf * spots[i]
	var a := float(absi(seed) % 628) / 100.0
	var r := 0.35 + float(absi(seed / 7) % 50) / 100.0
	var reach := (radius if radius > 0.0 else minf(half.x, half.y)) * 0.8
	return xf * (mid + Vector3(sin(a), 0, cos(a)) * minf(r, 1.0) * reach)


## World yaw someone at place `i` looks along: out over the rail.
func look(i: int) -> float:
	var yaw := facing[i] if i >= 0 and i < facing.size() else 0.0
	return yaw + building.rot * PI * 0.5
