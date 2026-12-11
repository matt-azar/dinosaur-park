class_name Way
extends RefCounted
## A line people walk in single file where there is no grid to walk on: the
## stairs up a Viewing Tower or a Viewing Platform, and the stairs and tunnel
## from a Dome Entrance to its Viewing Dome (see Deck, Tunnel). Points are in
## the world; `at(s)` is the place `s` meters along it, `yaw(s)` the way it
## runs there (turning over a short stretch at each corner).
##
## The measures of the stairs are here, in model space (front +Z, centered on
## the footprint), for the models (RideModels), the walking and the tunnel.

# Viewing Tower: four flights inside the frame, side by side in two lanes,
# with a landing at each end; the last comes up through the deck.
const TOWER_FLOOR := 8.56
const TOWER_FLIGHTS := 4
const TOWER_STEPS := 10            # risers a flight
const TOWER_RUN := 1.2             # a flight runs from x = -RUN to +RUN
const TOWER_LANE := 0.5            # lane centers at z = -LANE and +LANE
const TOWER_LAND := 1.7            # landing centers at x = -LAND and +LAND
const TOWER_EDGE := 2.2            # the landings' outer edge

# Dome Entrance: in at the door, down a closed stair to the tunnel.
const HUT_TOP := Vector3(0, 0.15, 1.0)
# Viewing Dome: up out of the floor.
const DOME_TOP := Vector3(0, 0.16, 0.40)
const SHAFT_STEPS := 14
const SHAFT_GOING := 0.22
const SHAFT_DEPTH := -2.60         # the tunnel's floor below both buildings
const SHAFT_HALF := 0.55           # half the stairs' width
const SHAFT_HEAD := 2.10
const HUT_CEILING := 2.20

const TURN := 0.45                 # meters either side of a corner over which the way turns

var pts := PackedVector3Array()
var marks := PackedFloat32Array()  # meters along the way at each point
var length := 0.0


static func from(points: PackedVector3Array) -> Way:
	var w := Way.new()
	for p in points:
		if not w.pts.is_empty():
			var step := p.distance_to(w.pts[w.pts.size() - 1])
			if step < 0.01:
				continue
			w.length += step
		w.pts.append(p)
		w.marks.append(w.length)
	return w


func _seg(s: float) -> int:
	var i := marks.bsearch(s) - 1
	return clampi(i, 0, pts.size() - 2)


func at(s: float) -> Vector3:
	s = clampf(s, 0.0, length)
	var i := _seg(s)
	var span := marks[i + 1] - marks[i]
	return pts[i].lerp(pts[i + 1], (s - marks[i]) / span)


func _seg_yaw(i: int) -> float:
	# A flight of stairs straight down a shaft has no bend; a vertical step has no heading.
	var d := pts[i + 1] - pts[i]
	return atan2(d.x, d.z)


## The heading (yaw, as Node3D.rotation.y of someone walking up the way).
func yaw(s: float) -> float:
	s = clampf(s, 0.0, length)
	var i := _seg(s)
	var a := _seg_yaw(i)
	var into := s - marks[i]
	var left := marks[i + 1] - s
	if into < TURN and i > 0:
		return lerp_angle(_seg_yaw(i - 1), a, 0.5 + 0.5 * into / TURN)
	if left < TURN and i < pts.size() - 2:
		return lerp_angle(a, _seg_yaw(i + 1), 0.5 - 0.5 * left / TURN)
	return a


## The stairs of a Viewing Tower, model space: in under the frame from
## `side` (the side the path is on: (0, 1) is the front), across the ground
## to the foot of the first flight, up the four flights to the deck.
static func tower_points(side := Vector2i(0, 1)) -> PackedVector3Array:
	var out := PackedVector3Array([Vector3(side.x * 3.3, 0, side.y * 3.3), Vector3(side.x * 2.2, 0, side.y * 2.2)])
	if side.x > 0:
		out.append(Vector3(1.9, 0, 1.3))
	if side.x > 0 or side.y > 0:
		out.append(Vector3(-TOWER_LAND, 0, 1.3))
	elif side.y < 0:
		out.append(Vector3(-TOWER_LAND, 0, -1.4))
	out.append(Vector3(-TOWER_LAND, 0, -TOWER_LANE))
	var rise := TOWER_FLOOR / TOWER_FLIGHTS
	for f in TOWER_FLIGHTS:
		var east := f % 2 == 0          # flights 1 and 3 climb east in the back lane
		var z := -TOWER_LANE if east else TOWER_LANE
		var sx := 1.0 if east else -1.0
		out.append(Vector3(-sx * TOWER_RUN, f * rise, z))
		out.append(Vector3(sx * TOWER_RUN, (f + 1) * rise, z))
		out.append(Vector3(sx * TOWER_LAND, (f + 1) * rise, z))
		if f < TOWER_FLIGHTS - 1:
			out.append(Vector3(sx * TOWER_LAND, (f + 1) * rise, -z))
	return out


static func shaft_rise(top: Vector3) -> float:
	return (top.y - SHAFT_DEPTH) / SHAFT_STEPS


## The foot of a shaft stair that starts at `top` and runs toward -Z.
static func shaft_foot(top: Vector3) -> Vector3:
	return Vector3(top.x, SHAFT_DEPTH, top.z - SHAFT_STEPS * SHAFT_GOING)


## Where the slot in a Viewing Dome's floor ends: the stairs have headroom
## under the floor from there on.
static func dome_slot_z() -> float:
	return DOME_TOP.z - ceilf(SHAFT_HEAD / shaft_rise(DOME_TOP)) * SHAFT_GOING
