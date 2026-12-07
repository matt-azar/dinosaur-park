class_name Gardener
extends StaffWalker
## A landscaper from a Landscaping Shed. Pushes a mower along the guest paths
## to the longest grass within WORK_RADIUS of the shed and cuts it (a
## Grounds block at a time), and tends the gardens (Fountain Gardens and other
## "decor" buildings) before they look neglected.

const NAMES: Array[String] = ["Ada", "Bram", "Cora", "Dev", "Edda", "Finn", "Greta", "Hugo", "Iris", "Jory", "Kai", "Lena"]
## Cells from the shed a landscaper will work.
const WORK_RADIUS := 40
const MOW_TIME := 5.0
const TEND_TIME := 7.0
## Grass shorter than this is left alone.
const MOW_FROM := 0.35
## Gardens are tended once their care falls below this.
const TEND_BELOW := 0.7

var job_block := -1
var job_garden: Building = null
var mowed := 0      # blocks cut
var tended := 0     # gardens seen to

var _work := 0.0
var _anchor := Vector3.ZERO
var _think := 0.0
var _mower: MeshInstance3D
var _blocks := PackedInt32Array()   # blocks with path within reach, by graph version
var _blocks_version := -1

static var _mower_mesh: ArrayMesh


func setup(shed: Building) -> void:
	home = shed
	display_name = "Landscaper %s" % NAMES[randi() % NAMES.size()]
	_make_body(Person.TYPE_RANGER)
	if _mower_mesh == null:
		_mower_mesh = _make_mower()
	_mower = MeshInstance3D.new()
	_mower.mesh = _mower_mesh
	_mower.position = Vector3(0, 0, 0.75)
	_mower.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mower)
	_start_at_home()
	_think = randf() * 2.0


func has_job() -> bool:
	return job_block >= 0 or job_garden != null


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	if job_garden != null and not is_instance_valid(job_garden):
		job_garden = null
		_work = 0.0
	if _work > 0.0:
		_work -= dt
		_working(dt)
		if _work <= 0.0:
			_finish()
		return
	_think -= dt
	if not has_job() and _think <= 0.0:
		_think = 2.0
		_pick()
	if _walk(dt):
		if has_job():
			_work = MOW_TIME if job_block >= 0 else TEND_TIME
			_anchor = position
			status = "Mowing the grass" if job_block >= 0 else "Tending the %s" % job_garden.display_name()
		else:
			_stand()


## Mowing: pushing the mower back and forth beside the path. Tending: kneeling
## about the beds (turning to face different ones).
func _working(dt: float) -> void:
	if job_block >= 0:
		var t := MOW_TIME - _work
		var dir := 1.0 if int(t / 1.25) % 2 == 0 else -1.0
		rotation.y = (0.5 * PI if dir > 0.0 else -0.5 * PI) + int(t / 2.5) * 0.6
		var off := Vector3(sin(rotation.y), 0, cos(rotation.y)) * fmod(t, 1.25) * 1.2
		position = _anchor + off
		position.y = Game.map.ground_y(position.x, position.z)
		_phase += dt * 5.0
		Person.set_pose(_body, _phase, 0.3)
	else:
		rotation.y += dt * 0.4
		_stand()


func _finish() -> void:
	var grounds := Game.staff.grounds
	if job_block >= 0:
		grounds.cut(job_block)
		mowed += 1
	elif job_garden != null and is_instance_valid(job_garden):
		grounds.tend(job_garden)
		tended += 1
	job_block = -1
	job_garden = null
	status = "Looking for work"
	_think = 0.0


## Path blocks within reach of the shed (rebuilt when the paths change).
func _reach() -> PackedInt32Array:
	var map := Game.map
	if _blocks_version == map.graph_version:
		return _blocks
	_blocks_version = map.graph_version
	_blocks = PackedInt32Array()
	var grounds := Game.staff.grounds
	if not is_instance_valid(home):
		return _blocks
	var hb := home.origin / Grounds.BLOCK
	var r := WORK_RADIUS / Grounds.BLOCK
	for bz in range(maxi(0, hb.y - r), mini(grounds.n, hb.y + r + 1)):
		for bx in range(maxi(0, hb.x - r), mini(grounds.n, hb.x + r + 1)):
			var b := bz * grounds.n + bx
			if grounds.has_path(map, b):
				_blocks.append(b)
	return _blocks


## The most pressing job nearby: a garden going untended, or the longest grass
## (less the walk to it), skipping what other landscapers are already doing.
func _pick() -> void:
	var map := Game.map
	var grounds := Game.staff.grounds
	if not is_instance_valid(home):
		return
	var taken: Dictionary = Game.staff.gardener_targets(self)
	var my := cell()
	var best_score := 0.0
	var best_block := -1
	var best_garden: Building = null
	var best_cell := ParkMap.NO_CELL
	for g in Game.buildings:
		if g.data.get("kind", "") != "decor" or taken.has(g):
			continue
		if Vector2(g.origin - home.origin).length() > WORK_RADIUS:
			continue
		var care := grounds.care(g)
		if care >= TEND_BELOW:
			continue
		var cells := map.access_cells(g, "visitor")
		if cells.is_empty():
			continue
		var score := 1.4 - care - Vector2(cells[0] - my).length() * 0.004
		if score > best_score:
			best_score = score
			best_garden = g
			best_block = -1
			best_cell = cells[0]
	for b in _reach():
		if taken.has(b):
			continue
		var len := grounds.length(b)
		if len < MOW_FROM:
			continue
		var at := grounds.block_cell(b) + Vector2i(Grounds.BLOCK / 2, Grounds.BLOCK / 2)
		var score := len - Vector2(at - my).length() * 0.004
		if score > best_score:
			var c := grounds.path_cell(map, b)
			if c == ParkMap.NO_CELL:
				continue
			best_score = score
			best_block = b
			best_garden = null
			best_cell = c
	if best_cell != ParkMap.NO_CELL and route_to(best_cell):
		job_block = best_block
		job_garden = best_garden
		status = "Off to tend the %s" % best_garden.display_name() if best_garden != null else "Off to mow the grass"
		return
	status = "The grounds are tidy"
	go_home()


## A walk-behind mower: a red deck on four wheels, a grass box, a handle.
static func _make_mower() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.ground_shade = true
	var red := Color(0.78, 0.2, 0.16)
	var dark := Color(0.14, 0.14, 0.15)
	mb.mat = Tex.S_METAL
	mb.add_box(Transform3D(Basis(), Vector3(0, 0.2, 0.08)), Vector3(0.5, 0.14, 0.52), red, MeshBuilder.NO_BOTTOM)
	mb.add_cylinder(Transform3D(Basis(), Vector3(0, 0.27, 0.1)), 0.12, 0.1, 0.12, 6, dark)
	mb.mat = Tex.S_PLAIN
	mb.add_box(Transform3D(Basis(), Vector3(0, 0.3, -0.3)), Vector3(0.38, 0.26, 0.3), Color(0.22, 0.45, 0.25))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.add_cylinder(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(sx * 0.27, 0.09, 0.08 + sz * 0.2)), 0.09, 0.09, 0.06, 6, dark)
	mb.mat = Tex.S_METAL
	for sx: float in [-1.0, 1.0]:
		mb.add_beam(Vector3(sx * 0.2, 0.24, -0.12), Vector3(sx * 0.2, 0.95, -0.62), 0.03, 0.03, dark)
	mb.add_beam(Vector3(-0.22, 0.95, -0.62), Vector3(0.22, 0.95, -0.62), 0.035, 0.035, dark)
	return mb.commit()
