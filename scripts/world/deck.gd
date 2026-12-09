class_name Deck
extends RefCounted
## The floor of a viewing building that people walk on: a Viewing Platform's
## landing, a Viewing Tower's deck, the floor of a Viewing Dome. Nothing of it
## is on the map (the buildings' cells stay solid): the owner walks it by
## `can_stand` (Player, busy "deck") and guests who use the building are drawn
## on it, at places along the rail first (`claim`, `spot`), instead of being
## hidden. The measures are those of the models in RideModels (model space:
## front +Z, centred on the footprint).
##
## `Deck.of(b)` gives the deck a building leads to: its own, or for a Dome
## Entrance the floor of the dome its tunnel leads to (null without one).

const BODY := 0.27           # room a person needs from a rail, metres
const TOWER_FLOOR := 8.56
const PLATFORM_FLOOR := 1.86
const DOME_FLOOR := 0.16
const DOME_HATCH := Vector3(0, DOME_FLOOR, -1.05)

var building: Building       # the platform, tower or dome itself
var kind := ""               # "platform", "tower", "dome"
var xf := Transform3D.IDENTITY   # model space to the world
var mid := Vector3.ZERO      # middle of the floor, model space (y = the floor)
var half := Vector2.ZERO     # platform, tower: half the walkable floor (x, z)
var radius := 0.0            # dome: walkable radius
var door := Vector3.ZERO     # head of the stairs, or the tunnel's hatch
var spots: Array[Vector3] = []    # standing places, model space, the best first
var facing: Array[float] = []     # which way each looks (yaw, model space)
var users := {}              # Visitor instance id -> spot index

static var _all := {}        # Building instance id -> Deck


## The deck people reach by using `b`, or null.
static func of(b: Building) -> Deck:
	if not is_instance_valid(b):
		return null
	var kind: String = b.data.get("kind", "")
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


func _setup(b: Building, k: String) -> void:
	building = b
	xf = Transform3D(Basis(Vector3.UP, b.rot * PI * 0.5), b.center())
	match k:
		"viewing":
			kind = "platform"
			mid = Vector3(0, PLATFORM_FLOOR, -0.37)
			half = Vector2(0.92 - BODY, 0.57 - BODY)
			door = Vector3(0, PLATFORM_FLOOR, mid.z + half.y)
			# Four at the rail over the fence, two behind them.
			for x: float in [-0.2, 0.2, -0.6, 0.6]:
				_spot(Vector3(x, mid.y, mid.z - half.y), PI)
			for x: float in [-0.42, 0.42]:
				_spot(Vector3(x, mid.y, mid.z + half.y - 0.05), PI)
		"tower":
			kind = "tower"
			mid = Vector3(0, TOWER_FLOOR, 0)
			half = Vector2(2.33 - BODY, 2.34 - BODY)
			door = Vector3(0, TOWER_FLOOR, half.y)
			# Round the rail (not in the stair head), then the floor behind.
			var n := 7
			for ring in 3:
				var r := n / 2 - ring
				for iz in range(-r, r + 1):
					for ix in range(-r, r + 1):
						if maxi(absi(ix), absi(iz)) != r:
							continue
						var p := Vector3(ix * half.x / (n / 2), mid.y, iz * half.y / (n / 2))
						if p.distance_to(door) < 0.9:
							continue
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
			door = DOME_HATCH
			for ring: Array in [[radius - 0.05, 20], [1.45, 12], [0.7, 6]]:
				var count: int = ring[1]
				for i in count:
					var a := TAU * (i + 0.5) / count
					var p := mid + Vector3(sin(a), 0, cos(a)) * float(ring[0])
					if p.distance_to(door) > 0.7:
						_spot(p, a)


func _spot(p: Vector3, yaw: float) -> void:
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


## Where someone arrives: a step in from the stair head or the hatch.
func entry() -> Vector3:
	return clamp_to(xf * (door + (mid - door).normalized() * 0.3))


## Whether world position `p` is at the stairs or the hatch (the way out).
func at_door(p: Vector3) -> bool:
	var l := xf.affine_inverse() * p
	return kind == "platform" or Vector2(l.x - door.x, l.z - door.z).length() < 1.0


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
