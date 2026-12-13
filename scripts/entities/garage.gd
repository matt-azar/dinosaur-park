class_name Garage
extends RefCounted
## Garages (Matt, 2026-12-13: "Give the maintenance workshop a garage that
## fits both trucks and incorporate it into the size of the building's
## outline. Currently the trucks are parking in the road", and the Ranger
## Station's jeeps the same).
##
## A building whose data has "garage" keeps its vehicles in bays inside its own
## footprint. One drives in nose first through the doors on the building's
## front (the model's +Z) when it has nothing to do, and backs straight out
## when a job comes in (`Vehicle._head_home`, `_dock`, `_leave_bay`;
## `Drive.dock` shuffles it in as a driver would when it comes up askew). The bays' cells
## are the building's, so nothing else is built in them, but its own vehicles
## may drive there (`Drive.berth`). Where nothing can drive up to the doors
## (water, a fence or a building in front) they park outside, on a road beside
## the building if there is one, as before (`Vehicle._park_cell`); the build
## tool says so when one is placed like that. The same code serves any
## building given a garage in its data.
##
## Data: "garage": {"bays": [where a vehicle's middle stands in each bay, in
## the model's own space, meters], "door": the z of the door line, "width": a
## bay's width, "vehicle": the vehicle's width, "length": its length, "inside":
## the room behind the doors (Building._garage_inside), "kit": what stands in it}.

## How far out from the doors (beyond the vehicle's own length) it lines up
## before it drives in, meters.
const LINE_UP := 4.0
## How far its nose comes out past the doors before it turns away, meters.
const CLEAR := 1.2


static func bays(b: Building) -> int:
	if b == null or not b.data.has("garage"):
		return 0
	return (b.data["garage"]["bays"] as Array).size()


static func _g(t: String) -> Dictionary:
	return Game.BUILDINGS[t]["garage"]


## The bay's middle, where a vehicle stands in it, in the model's space.
static func _local(t: String, k: int) -> Vector2:
	return _g(t)["bays"][k]


## Where a vehicle's middle stands in bay `k` (world, on the ground).
static func spot(b: Building, k: int) -> Vector3:
	return _world(b.type, b.origin, b.rot, _local(b.type, k))


## The way a vehicle points standing in a bay: into it, away from the doors.
static func heading_in(b: Building) -> float:
	return wrapf(b.rot * PI * 0.5 + PI, -PI, PI)


## How far in from the doors a vehicle's middle stands in bay `k`, meters.
static func depth(b: Building, k: int) -> float:
	return float(_g(b.type)["door"]) - _local(b.type, k).y


## Where the middle of bay `k` meets the door line.
static func door(b: Building, k: int) -> Vector3:
	return _door(b.type, b.origin, b.rot, k)


## Where a vehicle `length` long stands with its nose `CLEAR` out of bay `k`.
static func apron(b: Building, k: int, length: float) -> Vector3:
	return _out(b.type, b.origin, b.rot, k, length * 0.5 + CLEAR)


## Where it lines up before driving into bay `k`.
static func line_up(b: Building, k: int, length: float) -> Vector3:
	return _out(b.type, b.origin, b.rot, k, length * 0.5 + LINE_UP)


static func _door(t: String, o: Vector2i, r: int, k: int) -> Vector3:
	return _world(t, o, r, Vector2(_local(t, k).x, float(_g(t)["door"])))


static func _out(t: String, o: Vector2i, r: int, k: int, by: float) -> Vector3:
	return _world(t, o, r, Vector2(_local(t, k).x, float(_g(t)["door"]) + by))


static func _world(t: String, o: Vector2i, r: int, local: Vector2) -> Vector3:
	var p := Building.to_world_xz(t, o, r, local)
	return Vector3(p.x, Game.map.ground_y(p.x, p.y), p.y)


## Whether cell `c` lies under the bays (one of the building's cells its
## vehicles may drive in).
static func holds(b: Building, c: Vector2i) -> bool:
	if bays(b) == 0 or Game.map.building_at(c) != b:
		return false
	var g: Dictionary = b.data["garage"]
	var local := Building.to_local_xz(b.type, b.origin, b.rot, (Vector2(c) + Vector2(0.5, 0.5)) * Game.CELL)
	var half := float(g["width"]) * 0.5
	for p: Vector2 in g["bays"]:
		if absf(local.x - p.x) < half + Game.CELL * 0.5 - 0.05:
			return true
	return false


## Whether a vehicle `length` long can drive straight into bay `k` from where
## it lines up: dry, open ground (or road) all the way, no fence across it.
static func usable(b: Building, k: int, length: float) -> bool:
	return _clear(b.type, b.origin, b.rot, k, length, b)


## Whether every bay of a building of type `t` at `o` turned `r` could be
## driven into, before it is built (the build tool's warning, test parks).
static func site_ok(t: String, o: Vector2i, r: int) -> bool:
	if not Game.BUILDINGS[t].has("garage"):
		return true
	for k in (_g(t)["bays"] as Array).size():
		if not _clear(t, o, r, k, float(_g(t).get("length", 4.9)), null):
			return false
	return true


static func _clear(t: String, o: Vector2i, r: int, k: int, length: float, b: Building) -> bool:
	var map := Game.map
	var size := Building.footprint(t, r)
	var was := ParkMap.NO_CELL
	for c in _way(t, o, r, k, length):
		if Rect2i(o, size).has_point(c):
			# At the doors: no fence along the building's face either.
			return was == ParkMap.NO_CELL or not map.vehicle_fenced(was, c)
		if not map.is_drivable(c) or (was != ParkMap.NO_CELL and map.vehicle_fenced(was, c)):
			return false
		var other := map.building_at(c)
		if other != null and other != b:
			return false
		was = c
	return true


## The cells a vehicle `length` long crosses from where it lines up to bay
## `k`'s doors, in order, ending with the first of the building's own.
static func _way(t: String, o: Vector2i, r: int, k: int, length: float) -> Array[Vector2i]:
	var map := Game.map
	var from := _out(t, o, r, k, length * 0.5 + LINE_UP)
	var to := _door(t, o, r, k)
	var steps := ceili(from.distance_to(to) / 0.5)
	var size := Building.footprint(t, r)
	var out: Array[Vector2i] = []
	for i in steps + 1:
		var c := map.world_to_cell(from.lerp(to, float(i) / steps))
		if not out.is_empty() and out[-1] == c:
			continue
		out.append(c)
		if Rect2i(o, size).has_point(c):
			break
	return out


## The yard in front of the doors that the vehicles drive over, the whole
## width of the front (cleared of trees when a building with a garage is put
## up, `BuildTool.spawn_building`).
static func driveway(t: String, o: Vector2i, r: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not Game.BUILDINGS[t].has("garage"):
		return out
	var size := Building.footprint(t, r)
	var foot := Rect2i(o, size)
	var deep := 0
	for k in (_g(t)["bays"] as Array).size():
		deep = maxi(deep, _way(t, o, r, k, float(_g(t).get("length", 4.9))).size() - 1)
	var fronts: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]
	var f := fronts[r % 4]
	for z in range(foot.position.y, foot.end.y):
		for x in range(foot.position.x, foot.end.x):
			var c := Vector2i(x, z)
			if foot.has_point(c + f):
				continue
			for j in range(1, deep + 1):
				out.append(c + f * j)
	return out
