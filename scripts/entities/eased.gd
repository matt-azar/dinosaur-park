class_name Eased
extends RefCounted
## A node that steps on the tick and is drawn between ticks
## (docs/perf/tick-rest.md, "Nodes on the tick").
##
## While the ticks run the node stands where the simulation has it, so the
## code that moves it, and everything that reads its `position` during a
## tick, needs no change. When the frame is drawn, `draw` puts the node
## between its last two simulated places (`alpha` of the way), which is what
## the camera, the selection ring and whoever rides along see. Before the next
## tick `Eased.restore` puts every node drawn that way back where the
## simulation left it (the `Restorer` system, first in the tick).
##
##   _ease = Eased.new(self)
##   func sim_tick(dt):  ...move `position`...  _ease.ticked(facing)
##   func draw_frame(delta, alpha):
##       if _ease.draw(alpha): rotation.y = _ease.yaw(alpha)  ...animate...
##
## The way it faces is eased the same way but is the owner's to keep: the
## simulation's is a field of the owner (`ticked(yaw)`), the node's own
## `rotation.y` is only what is drawn.
##
## A node moved by anything else (a teleport, a test, the owner at the wheel)
## is taken to be where it was put: nothing is eased across that.

var node: Node3D
## Its last two simulated places and the ways it faced there.
var from := Vector3.ZERO
var to := Vector3.ZERO
var yaw_from := 0.0
var yaw_to := 0.0
## The tick `to` is of (-1: it has not stepped yet).
var stamp := -1
## Further than this in one tick is a teleport, not a move (meters).
var snap := 6.0

## Something the node carries that is not its child (the animal in the
## helicopter's sling, on a ranger's truck): drawn as far from its own
## simulated place as the node is from its own, and put back with it. Only
## until animals are drawn between ticks themselves (workstream D): then the
## carrier leaves this null.
var rider: Node3D = null

var _shown := Vector3.INF   # where the node was last known to be
var _away := false          # drawn away from `to`, and listed in `_list`
var _rider_at := Vector3.ZERO   # where the rider is in the simulation
var _rider_moved: Node3D = null   # the rider as last drawn away from there

## The nodes drawn away from their simulated place.
static var _list: Array[Eased] = []
## Where the camera is this frame (INF: nowhere known) and the frame's number,
## for what is drawn afresh less often far from the view. Set once a frame
## by the `Restorer`, before any other system draws.
static var eye := Vector3.INF
static var frame := 0
## True while this frame's ticks run (from the first tick to the first draw):
## for the few things that answer the simulation one way and the drawing
## another (where a balloon's passengers see from).
static var ticking := false


func _init(n: Node3D) -> void:
	node = n


## After the node's tick: where it stands now is its new simulated place.
func ticked(yaw := 0.0) -> void:
	var p := node.position
	from = to
	yaw_from = yaw_to
	to = p
	yaw_to = yaw
	if stamp < 0 or from.distance_squared_to(p) > snap * snap:
		from = p
		yaw_from = yaw
	stamp = Sim.tick
	_shown = p
	if rider != null:
		if is_instance_valid(rider):
			_rider_at = rider.position
		else:
			rider = null


## The node was put somewhere (a teleport, a new job's start): nothing is eased across it.
func reset(yaw := NAN) -> void:
	from = node.position
	to = from
	_shown = from
	if not is_nan(yaw):
		yaw_to = yaw
	yaw_from = yaw_to


## When the frame is drawn: puts the node `alpha` of the way from its last
## place to this one. False while it stands as it stood (nothing to animate).
func draw(alpha: float) -> bool:
	var p := node.position
	if p != _shown:
		# Something else moved it: that is where it is.
		from = p
		to = p
		yaw_from = yaw_to
		_shown = p
		return true
	if from == to and yaw_from == yaw_to:
		return false
	if stamp != Sim.tick:
		# No step this tick: it has come to rest where it was going.
		from = to
		yaw_from = yaw_to
	var q := to if alpha >= 1.0 else from.lerp(to, alpha)
	if q != p:
		node.position = q
		_shown = q
		if rider != null and is_instance_valid(rider):
			rider.position = _rider_at + (q - to)
			_rider_moved = rider if q != to else null
	if q != to and not _away:
		_away = true
		_list.append(self)
	return true


## The way it faces `alpha` of the way from the last tick to this one.
func yaw(alpha: float) -> float:
	return yaw_to if alpha >= 1.0 or yaw_from == yaw_to else lerp_angle(yaw_from, yaw_to, alpha)


## Before a tick: every node drawn between two places goes back to where the
## simulation left it.
static func restore() -> void:
	# The dinosaurs as well: they are drawn from their rows in the library
	# (`Animals`, docs/perf/animals.md), not through this list.
	Animals.restore()
	if _list.is_empty():
		return
	for e in _list:
		e._away = false
		if e._rider_moved != null:
			if is_instance_valid(e._rider_moved):
				e._rider_moved.position = e._rider_at
			e._rider_moved = null
		if not is_instance_valid(e.node):
			continue
		var p := e.node.position
		if p == e._shown:
			e.node.position = e.to
			e._shown = e.to
		else:
			# Moved since it was drawn: that is where it is.
			e.from = p
			e.to = p
			e.yaw_from = e.yaw_to
			e._shown = p
	_list.clear()


## The system that puts the nodes back, in the first slot of the tick so that
## nothing simulated sees a drawn place. First to draw as well: it notes
## where the camera is.
class Restorer extends RefCounted:
	func sim_tick(_dt: float) -> void:
		Eased.ticking = true
		Eased.restore()

	func draw_frame(_delta: float, _alpha: float) -> void:
		Eased.ticking = false
		var tree := Engine.get_main_loop() as SceneTree
		var cam := tree.root.get_camera_3d() if tree != null else null
		Eased.eye = cam.global_position if cam != null else Vector3.INF
		Eased.frame += 1


## True when `at` is further than `reach` meters from the camera (false when
## nobody knows where the camera is).
static func far(at: Vector3, reach: float) -> bool:
	return eye != Vector3.INF and at.distance_squared_to(eye) > reach * reach


## Called in `main._ready` right after `Sim.begin`. Clear the previous park's
## eased nodes and register the restorer before Game joins the clock slot.
static func begin() -> void:
	_list.clear()
	ticking = false
	Sim.register("clock", Restorer.new())
