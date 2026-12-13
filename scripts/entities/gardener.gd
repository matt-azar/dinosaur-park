class_name Gardener
extends StaffWalker
## A landscaper from a Landscaping Shed. Pushes a mower over open ground
## (`off_path`: the shed needs no path), along the paths where they lead
## there without much of a detour (`StaffWalker.route_to`), to the longest
## grass within WORK_RADIUS of the shed and cuts it (a Grounds block at a
## time, standing on the grass itself), and tends the gardens (Fountain Gardens and other
## "decor" buildings) before they look neglected. The grass guests walk
## through comes first; with that short, the verges a block either side of the
## paths. Fences stop him, so he enters no exhibit, and one whose shed stands
## inside an exhibit with a living dinosaur stays in.

## Cells from the shed a landscaper will work.
const WORK_RADIUS := 40
const MOW_TIME := 5.0
const TEND_TIME := 7.0
## Grass shorter than this is left alone.
const MOW_FROM := 0.35
## Gardens are tended once their care falls below this.
const TEND_BELOW := 0.7
## Verges (blocks beside a path block) are cut from this length, and only
## when no grass on the paths wants cutting.
const VERGE_FROM := 0.5

var job_block := -1
var job_garden: Building = null
var mowed := 0      # blocks cut
var tended := 0     # gardens seen to

var _work := 0.0
var _anchor := Vector3.ZERO
var _think := 0.0
var _mower: MeshInstance3D
var _blocks := PackedInt32Array()   # blocks with path within reach, by graph version
var _verges := PackedInt32Array()   # blocks beside those, with no path of their own
var _blocks_version := -1

static var _mower_mesh: ArrayMesh


func setup(shed: Building) -> void:
	home = shed
	off_path = true
	_make_body(NpcProfile.new(Person.TYPE_RANGER))
	display_name = "Landscaper %s" % profile.first_name
	if _mower_mesh == null:
		_mower_mesh = _make_mower()
	_mower = MeshInstance3D.new()
	_mower.mesh = _mower_mesh
	_mower.position = Vector3(0, 0, 0.75)
	_mower.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mower)
	_start_at_home()
	_think = Game.staff.rng.randf() * 2.0 if Game.staff != null else 0.0


func has_job() -> bool:
	return job_block >= 0 or job_garden != null


func sim_tick(dt: float) -> void:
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
		if has_job() and not _there():
			# The way went (a path taken up, a fence put across): the job is
			# not done, and he looks for another.
			job_block = -1
			job_garden = null
			status = "Looking for work"
			_think = 0.0
		elif has_job():
			_work = MOW_TIME if job_block >= 0 else TEND_TIME
			_anchor = position
			status = "Mowing the grass" if job_block >= 0 else "Tending the %s" % job_garden.display_name()


## Whether he has got to where his job is.
func _there() -> bool:
	if _goal == ParkMap.NO_CELL:
		return false
	var at := Game.map.cell_center(_goal)
	return Vector2(at.x - position.x, at.z - position.z).length() < 3.0


## Mowing: pushing the mower back and forth beside the path. Tending: kneeling
## about the beds (turning to face different ones).
func _working(dt: float) -> void:
	if job_block >= 0:
		var t := MOW_TIME - _work
		var dir := 1.0 if int(t / 1.25) % 2 == 0 else -1.0
		rotation.y = (0.5 * PI if dir > 0.0 else -0.5 * PI) + int(t / 2.5) * 0.6
		var off := Vector3(sin(rotation.y), 0, cos(rotation.y)) * fmod(t, 1.25) * 1.2
		# Not through a fence or into water: he turns where his own ground ends.
		var map := Game.map
		if map.region_of(map.world_to_cell(_anchor + off)) != map.region_of(map.world_to_cell(_anchor)):
			off = Vector3.ZERO
		position = _anchor + off
		position.y = Game.map.ground_y(position.x, position.z)
	else:
		rotation.y += dt * 0.4


## Pushing the mower he faces where it points.
func _body_yaw(step: float) -> float:
	return 0.0 if _work > 0.0 and job_block >= 0 else super(step)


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


## Path blocks within reach of the shed (rebuilt when the paths change), and
## into `_verges` the blocks next to them.
func _reach() -> PackedInt32Array:
	var map := Game.map
	if _blocks_version == map.graph_version:
		return _blocks
	_blocks_version = map.graph_version
	_blocks = PackedInt32Array()
	_verges = PackedInt32Array()
	var grounds := Game.staff.grounds
	if not is_instance_valid(home):
		return _blocks
	var hb := home.origin / Grounds.BLOCK
	var r := WORK_RADIUS / Grounds.BLOCK
	var z0 := maxi(0, hb.y - r)
	var z1 := mini(grounds.n, hb.y + r + 1)
	var x0 := maxi(0, hb.x - r)
	var x1 := mini(grounds.n, hb.x + r + 1)
	var pathed := {}
	for bz in range(z0, z1):
		for bx in range(x0, x1):
			var b := bz * grounds.n + bx
			if grounds.has_path(map, b):
				_blocks.append(b)
				pathed[b] = true
	var seen := {}
	for b in _blocks:
		var bx := b % grounds.n
		var bz := b / grounds.n
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var x := bx + dx
				var z := bz + dz
				var v := z * grounds.n + x
				if x < x0 or x >= x1 or z < z0 or z >= z1 or pathed.has(v) or seen.has(v):
					continue
				seen[v] = true
				_verges.append(v)
	return _blocks


## Where to stand to mow block `b`: the open grass nearest its middle that is
## in region `r` (the one the landscaper is in), else a path cell in it.
func _mow_cell(b: int, r: int) -> Vector2i:
	var map := Game.map
	var grounds := Game.staff.grounds
	var o := grounds.block_cell(b)
	var mid := o + Vector2i(Grounds.BLOCK / 2, Grounds.BLOCK / 2)
	var best := ParkMap.NO_CELL
	var best_d := 1 << 30
	if r >= 0:
		for z in range(o.y, mini(o.y + Grounds.BLOCK, map.n)):
			for x in range(o.x, mini(o.x + Grounds.BLOCK, map.n)):
				var i := z * map.n + x
				if map.region[i] != r or map.water[i] == 1 or map.path[i] == 1 or map.road[i] == 1 or map.track[i] == 1 or map.bridge[i] != 0:
					continue
				var d := Vector2i(x, z).distance_squared_to(mid)
				if d < best_d:
					best_d = d
					best = Vector2i(x, z)
	return best if best != ParkMap.NO_CELL else grounds.path_cell(map, b)


## False where the landscaper will not work: an exhibit with a living dinosaur.
static func safe_region(r: int) -> bool:
	if not Game.map.is_exhibit(r):
		return true
	for d in Game.dinosaurs:
		if not d.dead and d.exhibit_region() == r:
			return false
	return true


## The most pressing job nearby: a garden going untended, or the longest grass
## (less the walk to it), skipping what other landscapers are already doing.
func _pick() -> void:
	var map := Game.map
	var grounds := Game.staff.grounds
	if not is_instance_valid(home):
		return
	var taken: Dictionary = Game.staff.gardener_targets(self)
	var my := cell()
	var region := map.region_of(my)
	if not safe_region(region):
		status = "Staying in: there are dinosaurs out here"
		go_home()
		return
	var best_score := 0.0
	var best_block := -1
	var best_garden: Building = null
	var best_cell := ParkMap.NO_CELL
	for g in Game.buildings:
		if not g.data.get("tend", false) or taken.has(g):
			continue
		if Vector2(g.origin - home.origin).length() > WORK_RADIUS:
			continue
		var care := grounds.care(g)
		if care >= TEND_BELOW:
			continue
		var door := Shifts.access(g, "staff")
		if door == ParkMap.NO_CELL:
			continue
		var score := 1.4 - care - Vector2(door - my).length() * 0.004
		if score > best_score:
			best_score = score
			best_garden = g
			best_block = -1
			best_cell = door
	for b in _reach():
		if taken.has(b):
			continue
		var len := grounds.length(b)
		if len < MOW_FROM:
			continue
		var at := grounds.block_cell(b) + Vector2i(Grounds.BLOCK / 2, Grounds.BLOCK / 2)
		var score := len - Vector2(at - my).length() * 0.004
		if score > best_score:
			var c := _mow_cell(b, region)
			if c == ParkMap.NO_CELL:
				continue
			best_score = score
			best_block = b
			best_garden = null
			best_cell = c
	if best_cell == ParkMap.NO_CELL:
		# Nothing on the paths wants doing: the verges beside them.
		for b in _verges:
			if taken.has(b):
				continue
			var len := grounds.length(b)
			if len < VERGE_FROM:
				continue
			var at := grounds.block_cell(b) + Vector2i(Grounds.BLOCK / 2, Grounds.BLOCK / 2)
			var score := len - Vector2(at - my).length() * 0.004
			if score > best_score:
				var c := _mow_cell(b, region)
				if c == ParkMap.NO_CELL:
					continue
				best_score = score
				best_block = b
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
