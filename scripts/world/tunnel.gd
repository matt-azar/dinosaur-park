class_name Tunnel
extends Node3D
## The tunnel from a Dome Entrance to its Viewing Dome: a child of the
## entrance, dug when a dome is in reach and again when that changes. Both
## buildings' models end in a stair down to Way.SHAFT_DEPTH (RideModels.shaft);
## this is the passage between the two stair feet, under the ground all the
## way (it dips under ponds and low ground), and `way` is the whole walk in
## the world: in at the hut's door, down, along, and up into the dome.

## Render layer of what is under the ground: the sun leaves it alone (main._setup_sky).
const LAYER := 2
const HALF := 0.75           # half the passage's width
const HEIGHT := 2.3
const COVER := 2.9           # floor at least this far under the ground above
const STATION := 1.5         # metres between cross-sections
const LEAD := 1.6            # straight on from the foot of each stair
const JOG := 2.6             # a step aside where the passage has to double back
const MAX_SLOPE := 0.3

var entrance: Building
var dome: Building
var way: Way
var _mesh: MeshInstance3D
var _t := 0.0
var _dome_at := Vector3.INF


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY


func _process(delta: float) -> void:
	_t -= delta
	if _t <= 0.0:
		_t = 1.0
		sync()


## The tunnel of entrance `b`, up to date (null if it leads nowhere).
static func of(b: Building) -> Tunnel:
	var t := b.get_node_or_null("Tunnel") as Tunnel
	if t == null:
		return null
	t.sync()
	return t if t.way != null else null


func sync() -> void:
	var d := entrance.linked_dome()
	var at := d.global_position if d != null else Vector3.INF
	if d == dome and at == _dome_at:
		return
	dome = d
	_dome_at = at
	_dig()


static func _xf(b: Building) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, b.rot * PI * 0.5), b.center())


func _dig() -> void:
	if _mesh != null:
		_mesh.queue_free()
		_mesh = null
	way = null
	if dome == null:
		return
	var hut := _xf(entrance)
	var far := _xf(dome)
	var b1 := hut * Way.shaft_foot(Way.HUT_TOP)
	var b2 := far * Way.shaft_foot(Way.DOME_TOP)
	var d1 := hut.basis * Vector3.FORWARD
	var d2 := far.basis * Vector3.FORWARD
	# The line of the passage, seen from above.
	var c1 := b1 + d1 * LEAD
	var c2 := b2 + d2 * LEAD
	var plan: Array[Vector3] = [b1, c1]
	var to := _flat(c2 - c1)
	if d1.dot(to) < -0.3:
		var side := _side(d1)
		c1 += side * (JOG if side.dot(to) >= 0.0 else -JOG)
		plan.append(c1)
	var back := _flat(c1 - c2)
	var c2b := c2
	if d2.dot(back) < -0.3:
		var side := _side(d2)
		c2b = c2 + side * (JOG if side.dot(back) >= 0.0 else -JOG)
		plan.append(c2b)
	plan.append(c2)
	plan.append(b2)
	# Cross-sections along it: every corner, and every STATION between.
	var mid: Array[Vector3] = []
	var corner: Array[bool] = []
	for i in plan.size() - 1:
		var a := plan[i]
		var b := plan[i + 1]
		var n := maxi(1, ceili(Vector2(b.x - a.x, b.z - a.z).length() / STATION))
		for k in n:
			mid.append(a.lerp(b, float(k) / n))
			corner.append(k == 0)
	mid.append(b2)
	corner.append(true)
	# Heights: level out of each stair, then a straight grade from one to the
	# other, pressed down wherever the ground above is too near.
	var count := mid.size()
	var first := 0
	var last := count - 1
	for i in count:
		if mid[i].distance_to(plan[1]) < 0.01:
			first = i
		if mid[i].distance_to(plan[plan.size() - 2]) < 0.01:
			last = i
	var terrain := Game.terrain
	for i in count:
		var t := clampf(float(i - first) / maxf(1.0, float(last - first)), 0.0, 1.0)
		var y := lerpf(b1.y, b2.y, t)
		if i > first and i < last:
			y = minf(y, terrain.height_at(mid[i].x, mid[i].z) - COVER)
		mid[i].y = y
	for i in range(1, count):
		mid[i].y = minf(mid[i].y, mid[i - 1].y + MAX_SLOPE * _gap(mid[i], mid[i - 1])) if i > first and i < last else mid[i].y
	for i in range(count - 2, -1, -1):
		mid[i].y = minf(mid[i].y, mid[i + 1].y + MAX_SLOPE * _gap(mid[i], mid[i + 1])) if i > first and i < last else mid[i].y
	# The walls' feet either side, mitred at the corners.
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for i in count:
		var a := _flat(mid[i] - mid[i - 1]) if i > 0 else d1
		var b := _flat(mid[i + 1] - mid[i]) if i < count - 1 else -d2
		var along := a + b
		along = along.normalized() if along.length() > 0.2 else _side(a)
		var out := _side(along)
		var widen := 1.0 / maxf(0.5, absf(_side(a).dot(out)))
		var half := Way.SHAFT_HALF if i == 0 or i == count - 1 else HALF
		left.append(mid[i] - out * half * widen)
		right.append(mid[i] + out * half * widen)
	var mb := MeshBuilder.new()
	mb.mat = Tex.S_CONCRETE
	var wall := Color(0.66, 0.64, 0.58)
	var floor_col := Color(0.50, 0.49, 0.46)
	var up := Vector3.UP * HEIGHT
	var run := 0.0
	for i in count - 1:
		var across := right[i] - left[i]
		mb.quad(left[i], right[i], right[i + 1], left[i + 1], floor_col, Vector3.UP)
		mb.quad(left[i] + up, right[i] + up, right[i + 1] + up, left[i + 1] + up, RideModels.LINER, Vector3.DOWN)
		mb.quad(left[i], left[i + 1], left[i + 1] + up, left[i] + up, wall, across)
		mb.quad(right[i], right[i + 1], right[i + 1] + up, right[i] + up, wall, -across)
		run += _gap(mid[i], mid[i + 1])
		if run > 6.0:
			# A lamp on the ceiling.
			run = 0.0
			mb.mat = Tex.S_PLAIN
			mb.add_box(Transform3D(Basis(), mid[i] + up - Vector3.UP * 0.05), Vector3(0.5, 0.08, 0.5), Color(1.0, 0.96, 0.8))
			mb.mat = Tex.S_CONCRETE
	# The passage is higher than the stairs: close the gap over each stair's mouth.
	for end: int in [0, count - 1]:
		var lip := Vector3.UP * (Way.SHAFT_HEAD - Way.shaft_rise(Way.HUT_TOP))
		mb.quad(left[end] + lip, right[end] + lip, right[end] + up, left[end] + up, wall, d1 if end == 0 else d2)
	_mesh = MeshInstance3D.new()
	var mesh := mb.commit()
	mesh.surface_set_material(0, Looks.underground())
	_mesh.mesh = mesh
	_mesh.layers = LAYER
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	# The walk: to the door, in, down, along, up, and a step onto the dome's floor.
	var pts := PackedVector3Array([hut * Vector3(0, 0.03, 2.45), hut * Vector3(0, Way.HUT_TOP.y, 1.15), hut * Way.HUT_TOP])
	for p in mid:
		pts.append(p)
	pts.append(far * Way.DOME_TOP)
	pts.append(far * (Way.DOME_TOP + Vector3(0, 0, 0.32)))
	way = Way.from(pts)


static func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length() > 0.001 else Vector3.ZERO


## Level, at right angles to `dir`, on its right.
static func _side(dir: Vector3) -> Vector3:
	return Vector3(-dir.z, 0, dir.x)


static func _gap(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
