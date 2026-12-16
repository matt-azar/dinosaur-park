extends Node
## --demo --posetest. Compare local transforms of every bone on every rig.

const Reference = preload("res://scripts/pose_ref.gd")
const DT := 1.0 / 60.0


func _ready() -> void:
	assert(not Game.no_draw)
	var timings := "--posecost" in OS.get_cmdline_user_args()
	for species: String in Game.SPECIES:
		if timings:
			var a := DinoModel.new()
			add_child(a)
			a.build(species, Game.SPECIES[species], 0)
			_cost(a, species)
			a.free()
		if not _check(species):
			get_tree().quit(1)
			return
	print("POSETEST PASS")
	get_tree().quit()


func _grade(x: float, z: float) -> float:
	return x * 0.03 + z * 0.06


func _bend(part: int, angle: float) -> float:
	return clampf(angle, -0.08 * part, 0.06 * part)


func _check(species: String) -> bool:
	var d := Dinosaur.new()
	add_child(d)
	d.data = Game.SPECIES[species]
	d.growth = 1.0
	# A backward step, a sidestep and a forward step at the same pace.
	d._speed = maxf(0.6, float(d.data.walk_speed) * 0.35)
	d._k.dset(d.row, Animals.D_PHEADING, PI * 0.5)
	for x: float in [-0.05, 0.0, 0.05]:
		d._k.dset(d.row, Animals.D_X, x)
		d._k.dset(d.row, Animals.D_Z, 0.02)
		if d._pose_speed() != (-d._speed if x < 0.0 else d._speed):
			print("POSETEST FAIL %s step direction at x=%f" % [species, x])
			return false
	d._speed = 0.0
	var prey := Dinosaur.new()
	add_child(prey)
	d._target = prey
	var actual := DinoModel.new()
	var expected := Reference.new()
	var pair: Array[DinoModel] = [actual, expected]
	for a in pair:
		d.add_child(a)
		seed(42)
		a.build(species, d.data, 0)
		a.set_size(d.size())
	DinoModel._rng.seed = 42
	var worst := 0.0
	var differences := 0
	# Exercise all clips, including a partial blend and the change of
	# cadence when foot contact switches on and fades back out.
	const SPEED := [0.0, 1.0, 1.4, 2.2, 0.0, 0.0, 0.6, -0.35, 1.0]
	const FRAMES := 240
	for frame in SPEED.size() * FRAMES:
		@warning_ignore("integer_division")
		var stage := frame / FRAMES
		var i := frame % FRAMES
		var attention := DinoModel.Attention.NEUTRAL
		var ground := Callable()
		if stage in [1, 2, 3, 7, 8] and i >= 120:
			ground = _grade
		if stage == 4:
			if i < 60:
				attention = DinoModel.Attention.WATCH
			elif i < 120:
				attention = DinoModel.Attention.INVESTIGATE
			elif i < 180:
				attention = DinoModel.Attention.BROWSE
		elif stage == 5 and d.data.diet == "carnivore":
			match i:
				0:
					d.state = Dinosaur.State.HUNT
					d.stalking = true
					d._route.append(Vector3.BACK * 20.0)
				30:
					d.stalking = false
				60:
					d._route.clear()
				135:
					d.state = Dinosaur.State.EAT
					d._food_kind = "carcass"
		elif stage == 6:
			d.state = Dinosaur.State.IDLE
			if i < 100:
				attention = DinoModel.Attention.SWIM
		var glance := DinoModel._rng.state
		for a in pair:
			DinoModel._rng.state = glance
			a.turn_rate = sin(0.04 * frame)
			a.limp = 0.7 if stage == 2 else 0.0
			a.bend_of = _bend if stage == 3 else Callable()
			match frame:
				80: a.roar()
				300: a.contact_call()
				570: a.flinch(0.8, -1.0)
			var yaw := 1.1 * sin(0.03 * frame) if i < 90 else 0.0
			a.animate(DT if i < 200 else 4.0 * DT, SPEED[stage], stage == 4 and i >= 180,
					yaw, stage == 6 and i >= 100, attention, 0.2 * cos(0.05 * frame), ground)
		for b in actual._skel.get_bone_count():
			var left := actual._skel.get_bone_pose(b)
			var right := expected._skel.get_bone_pose(b)
			if left != right:
				differences += 1
			var error := maxf(left.origin.distance_to(right.origin), left.basis.x.distance_to(right.basis.x))
			error = maxf(error, maxf(left.basis.y.distance_to(right.basis.y), left.basis.z.distance_to(right.basis.z)))
			if not left.is_finite() or not right.is_finite() or error > 0.00001:
				print("POSETEST FAIL %s frame %d bone %s error %.9f: %s vs %s" % [
						species, frame, actual._skel.get_bone_name(b), error, left, right])
				return false
			worst = maxf(worst, error)
	print("POSE %s %d frames, %d differing transforms, worst error %.9f" % [species, FRAMES * SPEED.size(), differences, worst])
	d.free()
	prey.free()
	return true


## Replay the same number and kinds of writes with precalculated arguments.
## This includes the script loops and dispatch, so the split is approximate.
func _cost(a: DinoModel, species: String) -> void:
	const FRAMES := 1500
	var sk := a._skel
	var rotations: Array[int] = [a._body, a._neck1, a._neck2, a._head, a._jaw]
	rotations.append_array(a._tail)
	rotations.append_array(a._arms)
	for leg: Array in a._leg_tracks:
		rotations.append(leg[0])
	var positions: Array[int] = [a._body]
	for leg: Array in a._leg_slides:
		positions.append(leg[0])
	var scales := a._body_kids.duplicate()
	scales.append(a._body)
	var start := Time.get_ticks_usec()
	for i in FRAMES:
		a.animate(DT, 1.0, false, 0.0, false)
	var elapsed := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	for i in FRAMES:
		for b in rotations:
			sk.set_bone_pose_rotation(b, Quaternion.IDENTITY)
		for b in positions:
			sk.set_bone_pose_position(b, Vector3.ZERO)
		for b in scales:
			sk.set_bone_pose_scale(b, Vector3.ONE)
	var writes := Time.get_ticks_usec() - start
	print("POSECOST %s animate %.2f us, setters %.2f us" % [species, float(elapsed) / FRAMES, float(writes) / FRAMES])
