class_name Walkway
extends RefCounted
## Where the owner can walk in a viewing building, as floors in the world
## (Matt, 2026-12-12: "just walk in/up them" instead of E and then W / S
## along the stairs). A Viewing Tower (and the reserve's lookout): the ground
## under the frame round the stairs, four flights, their landings and the
## deck. A Viewing Platform: a strip of ground at its foot, its stair and its
## landing. A Dome Entrance: in at the door, the hut's floor, the stair down,
## the tunnel, the stair up and the dome's floor.
##
## Each floor is a `Piece`: a strip from `a` to `b` (the world, heights at
## both ends), `half` wide either side, or the Deck's floor itself. A stair is
## a strip with `steps` treads: `y` is the smooth line he walks (for his
## place), `tread` the tread under a foot (for his feet). Where floors lie over
## one another (flights over flights, the ground under the landings) the one
## at his height counts (`find`, within `STEP`). Nothing else is anywhere:
## walls, rails and the stairs' sides are where the floors stop.
##
## Player walks it (busy "deck", `Player.walkway`): he steps onto it from the
## open ground into the building's cells and off it onto the open ground
## again. The guests keep their own walk (Way, Deck): the measures are the same.

const STEP := 0.4            # meters up or down a step can take him
const BODY := 0.2            # room he needs from a wall or a rail

class Piece:
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var u := Vector3.ZERO     # flat, along
	var v := Vector3.ZERO     # flat, across
	var length := 0.0
	var half := 0.3
	var pad := 0.06           # it runs on this far past each end at that end's height
	var steps := 0
	var lift := 0.0           # a tower flight's first tread is a step up from its foot (1); a shaft's is level with it (0)
	var ground := false       # its height is the ground's (Game.map.ground_y)
	var closed := false       # in the dome's hut, its stairs or the tunnel
	var deck := false         # the Deck's floor
	var cells: Array[Vector2i] = []   # ground: only inside these

	func has(p: Vector3) -> bool:
		var d := p - a
		var s := d.x * u.x + d.z * u.z
		var l := d.x * v.x + d.z * v.z
		return absf(l) <= half and s >= -pad and s <= length + pad

	## How far past either end `p` is (0 within its length).
	func beyond(p: Vector3) -> float:
		var d := p - a
		var s := d.x * u.x + d.z * u.z
		return maxf(0.0, maxf(-s, s - length))

	func share(p: Vector3) -> float:
		var d := p - a
		return clampf((d.x * u.x + d.z * u.z) / maxf(length, 0.001), 0.0, 1.0)

	func y(p: Vector3) -> float:
		if ground:
			return Game.map.ground_y(p.x, p.z)
		var y := lerpf(a.y, b.y, share(p))
		if steps > 0:
			# Level with the middle of the treads about him, so his feet reach
			# as far up as down.
			var rise := absf(b.y - a.y) / steps
			y = clampf(y + (lift - 0.5) * rise, minf(a.y, b.y), maxf(a.y, b.y))
		return y

	func tread(p: Vector3) -> float:
		if steps <= 0 or ground:
			return y(p)
		var t := share(p)
		var lo := a.y
		var hi := b.y
		if lo > hi:
			t = 1.0 - t
			lo = b.y
			hi = a.y
		var u := t * steps
		return lo + minf(floorf(u) + lift, float(steps)) * (hi - lo) / steps


var building: Building
var kind := ""               # "tower", "platform", "dome"
var deck: Deck
var pieces: Array[Piece] = []
var posts: Array[Vector3] = []   # the frame's legs (x, z, radius): he walks round them
var _key := ""

static var _all := {}        # Building instance id -> Walkway


## The walkway of `b`, up to date, or null if it has none (a dome is walked
## from its entrances; a Dome Entrance with no dome leads nowhere).
static func of(b: Building) -> Walkway:
	if not is_instance_valid(b):
		return null
	var kind: String = b.data.get("kind", "")
	if kind not in ["tower", "lookout", "viewing", "dome_entrance"]:
		return null
	var deck := Deck.of(b)
	if deck == null:
		return null
	var way: Way = Deck.way_of(b) if kind == "dome_entrance" else null
	if kind == "dome_entrance" and way == null:
		return null
	var key := "%s|%d|%d|%d" % [str(b.global_position), b.rot, way.get_instance_id() if way != null else 0, deck.get_instance_id()]
	var id := b.get_instance_id()
	var w: Walkway = _all.get(id)
	if w == null or w._key != key or w.building != b:
		if _all.size() > 64:
			for k: int in _all.keys():
				if not is_instance_valid((_all[k] as Walkway).building):
					_all.erase(k)
		w = Walkway.new()
		w._key = key
		w.building = b
		w.deck = deck
		w._build(kind, way)
		_all[id] = w
	return w


func _build(k: String, way: Way) -> void:
	var xf := Transform3D(Basis(Vector3.UP, building.rot * PI * 0.5), building.center())
	match k:
		"tower", "lookout":
			kind = "tower"
			_tower(xf)
		"viewing":
			kind = "platform"
			# A strip of ground at its foot, the steep stair, then the landing.
			_add(xf * Vector3(0, 0, 1.0), xf * Vector3(0, 0, 0.97), 0.55, {"ground": true, "pad": 0.0})
			var top := deck.door + Vector3(0, 0, 0.10)
			_add(xf * Vector3(0, 0.05, 0.98), xf * top, 0.18, {"steps": 8, "lift": 1.0})
			_add(xf * top, xf * (deck.door - Vector3(0, 0, 0.08)), 0.18, {})
		"dome_entrance":
			kind = "dome"
			_dome(xf, way)
	var d := Piece.new()
	d.deck = true
	pieces.append(d)


## The tower's floors (Way.TOWER_*, RideModels._tower).
func _tower(xf: Transform3D) -> void:
	var run := Way.TOWER_RUN
	var lane := Way.TOWER_LANE
	var rise := Way.TOWER_FLOOR / Way.TOWER_FLIGHTS
	var foot := 3.0      # the ground of its cells reaches this far from the middle
	var core_x := 1.15   # the flights' ends
	var core_z := 1.05   # beyond both lanes
	# The ground round the stairs: front, back, and either end.
	var g := {"ground": true, "pad": 0.0}
	_add(xf * Vector3(-foot, 0, (core_z + foot) * 0.5), xf * Vector3(foot, 0, (core_z + foot) * 0.5), (foot - core_z) * 0.5, g)
	_add(xf * Vector3(-foot, 0, -(core_z + foot) * 0.5), xf * Vector3(foot, 0, -(core_z + foot) * 0.5), (foot - core_z) * 0.5, g)
	_add(xf * Vector3(-foot, 0, 0), xf * Vector3(-core_x, 0, 0), core_z + 0.01, g)
	_add(xf * Vector3(core_x, 0, 0), xf * Vector3(foot, 0, 0), core_z + 0.01, g)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var p := xf * Vector3(sx * 2.33, 0, sz * 2.33)
			posts.append(Vector3(p.x, p.z, 0.3))
	# The flights (treads 0.94 wide between their rails), and a landing at the top of each but the last.
	for f in Way.TOWER_FLIGHTS:
		var east := f % 2 == 0
		var z := -lane if east else lane
		var sx := 1.0 if east else -1.0
		var low := f * rise
		_add(xf * Vector3(-sx * run, low, z), xf * Vector3(sx * run, low + rise, z), 0.47 - BODY, {"steps": Way.TOWER_STEPS, "lift": 1.0})
		if f < Way.TOWER_FLIGHTS - 1:
			_add(xf * Vector3(sx * core_x, low + rise, 0), xf * Vector3(sx * (Way.TOWER_EDGE - BODY), low + rise, 0), 1.0 - BODY, {"pad": 0.0})


## In at the hut's door, its floor, the stair down, the tunnel, the stair up
## into the dome (Way.HUT_TOP / DOME_TOP, Tunnel).
func _dome(xf: Transform3D, way: Way) -> void:
	var pts := way.pts
	var n := pts.size()
	var half := Way.SHAFT_HALF - BODY
	_add(xf * Vector3(0, 0.03, 2.0), xf * Vector3(0, Way.HUT_TOP.y, RideModels.HUT_FRONT), RideModels.DOOR_HALF - 0.1, {"pad": 0.0})
	_add(xf * Vector3(0, Way.HUT_TOP.y, RideModels.HUT_FRONT), pts[2], half, {"closed": true})
	_add(pts[2], pts[3], half, {"steps": Way.SHAFT_STEPS, "closed": true})
	for i in range(3, n - 3):
		_add(pts[i], pts[i + 1], Tunnel.HALF - BODY, {"closed": true, "pad": Tunnel.HALF - BODY})
	_add(pts[n - 3], pts[n - 2], half, {"steps": Way.SHAFT_STEPS, "closed": true})


func _add(a: Vector3, b: Vector3, half: float, opts: Dictionary) -> Piece:
	var p := Piece.new()
	p.a = a
	p.b = b
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	p.length = flat.length()
	p.u = flat / p.length if p.length > 0.001 else Vector3.FORWARD
	p.v = Vector3(-p.u.z, 0, p.u.x)
	p.half = half
	p.pad = float(opts.get("pad", 0.06))
	p.steps = int(opts.get("steps", 0))
	p.lift = float(opts.get("lift", 0.0))
	p.ground = bool(opts.get("ground", false))
	p.closed = bool(opts.get("closed", false))
	if p.ground:
		p.cells = building.cells()
	pieces.append(p)
	return p


## The floor he would stand on at `p`, coming from height `near`: the index
## of the piece nearest that height within STEP, or -1. A piece's own length
## comes before where it runs on past its ends (the run-on of a landing must
## not keep him off the stairs that start there).
func find(p: Vector3, near: float) -> int:
	for q in posts:
		if Vector2(p.x - q.x, p.z - q.y).length() < q.z:
			return -1
	var best := -1
	var best_d := INF
	for i in pieces.size():
		var piece := pieces[i]
		if piece.deck:
			if not deck.can_stand(p):
				continue
		elif not piece.has(p):
			continue
		elif piece.ground and not piece.cells.has(Game.map.world_to_cell(p)):
			continue
		var d := absf(y_at(i, p) - near)
		if d > STEP:
			continue
		if not piece.deck and piece.beyond(p) > 0.0:
			d += 1.0
		if d <= best_d:
			best = i
			best_d = d
	return best


func y_at(i: int, p: Vector3) -> float:
	var piece := pieces[i]
	return deck.floor_y() if piece.deck else piece.y(p)


## The top of the tread (or floor) under a foot at `p`, his place at height `near`.
func tread_at(p: Vector3, near: float) -> float:
	var i := find(p, near)
	if i < 0:
		return near
	var piece := pieces[i]
	return deck.floor_y() if piece.deck else piece.tread(p)


func is_deck(i: int) -> bool:
	return i >= 0 and i < pieces.size() and pieces[i].deck


func is_ground(i: int) -> bool:
	return i >= 0 and i < pieces.size() and pieces[i].ground


func is_closed(i: int) -> bool:
	return i >= 0 and i < pieces.size() and pieces[i].closed


func is_stair(i: int) -> bool:
	return i >= 0 and i < pieces.size() and pieces[i].steps > 0


## Where it starts on the open ground outside (where he is set down when he
## leaves walk mode from up there).
func outside() -> Vector3:
	var way := Deck.way_of(building)
	return way.at(0.0) if way != null else building.center()


func debug(p: Vector3, near: float) -> String:
	var out := []
	for i in pieces.size():
		var q := pieces[i]
		if q.deck:
			out.append("%d deck %s %.2f" % [i, deck.can_stand(p), deck.floor_y()])
		else:
			out.append("%d has %s y %.2f g %s" % [i, q.has(p), q.y(p), q.ground])
	return "; ".join(out)
