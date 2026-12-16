extends Node3D
## Run after asset import: godot --headless tools/rigging/check.tscn

## Most a leg may differ from its opposite number half a cycle later, as a
## fraction of hip height (and radians for the sole). The Deinonychus stands
## with its trunk to one side of its feet, which leaves about 1%.
const GAIT_TOLERANCE := 0.015

const PoseSheet = preload("res://tools/rigging/pose_sheet.gd")

var failures := 0
var output := ""

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--poses="):
			output = arg.trim_prefix("--poses=")
			if output.is_empty() or DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(output) != OK:
				push_error("--poses needs a display and a writable output directory")
				get_tree().quit(1)
				return
	var hunters := 0
	for species: String in Game.SPECIES:
		if output.is_empty():
			check_species(species)
		if Game.SPECIES[species].diet == "carnivore":
			hunters += 1
			await check_hunt(species)
	var test := "RIGTEST" if output.is_empty() else "POSES"
	var count := Game.SPECIES.size() if output.is_empty() else hunters
	print("%s %s (%d species, %d failures)" % [test, "PASS" if failures == 0 else "FAIL", count, failures])
	get_tree().quit(0 if failures == 0 else 1)


func check_species(species: String) -> void:
	var animal := DinoModel.new()
	add_child(animal)
	var data: Dictionary = Game.SPECIES[species]
	animal.build(species, data, 1)
	animal.set_size(float(data.scale))
	var mesh := animal.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var skeleton := animal.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var limbs := 2 if animal._biped else 4
	if mesh.skin == null or animal._leg_tracks.size() != limbs * 3:
		failures += 1
		push_error("%s has an incomplete bound skeleton or gait" % species)
		animal.free()
		return
	for track: Array in animal._leg_tracks:
		if int(track[0]) < 0 or int(track[2]) < 0:
			failures += 1
			push_error("%s has an unresolved animation track" % species)
			animal.free()
			return
	var thigh: int = animal._leg_tracks[0][0]
	for speed: float in [1.0, 2.0]:
		var start := skeleton.get_bone_pose_rotation(thigh)
		var excursion := 0.0
		for frame in 90:
			animal.animate(1.0 / 30.0, speed, false, 0.0, false)
			excursion = maxf(excursion, start.angle_to(skeleton.get_bone_pose_rotation(thigh)))
		if excursion < 0.15:
			failures += 1
			push_error("%s gait did not move the thigh at speed %.1f" % [species, speed])
	measure_gait(species, animal, skeleton)
	measure_drift(species, animal, skeleton)
	measure_drift(species, animal, skeleton, 1.0)
	measure_drift(species, animal, skeleton, -1.0)
	check_stop(species, animal, skeleton)
	check_switch(species, animal, skeleton)
	check_lag(species, animal)
	animal.roar()
	for frame in 150:
		animal.animate(1.0 / 30.0, 0.0, frame < 75, 0.3, frame >= 75)
	animal.set_dead()
	for frame in 60:
		animal.animate(1.0 / 30.0, 0.0, false, 0.0, false)
	if not is_equal_approx(animal.rotation.z, PI * 0.5):
		failures += 1
		push_error("%s death pose did not finish" % species)
	animal.free()


## Left and right legs must do the same thing half a cycle apart. Samples one
## walk and one run cycle and prints, per pair of legs, the worst difference
## between the left ankle and the mirrored right ankle half a cycle later
## (height, fore-aft), the same for the hip joints and the sole's pitch, how far
## each foot reaches ahead of and behind its hip, and how far the body bone
## (the pivot the animal rolls and turns about) sits off the line between the hips.
func measure_gait(species: String, animal: DinoModel, skeleton: Skeleton3D) -> void:
	var pairs: Array[String] = []
	for i in skeleton.get_bone_count():
		var bn := skeleton.get_bone_name(i)
		if bn.begins_with("thigh_") and bn.ends_with("_L"):
			pairs.append(bn.trim_prefix("thigh_").trim_suffix("L"))
	var body := skeleton.find_bone("body")
	for speed: float in [1.0, 2.0]:
		var period := lerpf(1.0, 2.4, smoothstep(1.0, 1.8, speed)) / (animal._walk_cadence * speed)
		var half := maxi(8, roundi(period * 30.0))
		var dt := period / (2.0 * half)
		var rows := {}
		for frame in 6 * half:
			animal._time = 0.0  # no breathing or idle sway in the measurement
			animal.animate(dt, speed, false, 0.0, false)
			if frame < 4 * half:
				continue
			for pair in pairs:
				for side: String in ["L", "R"]:
					var foot := skeleton.find_bone("foot_" + pair + side)
					var pose := skeleton.get_bone_global_pose(foot)
					var hip := skeleton.get_bone_global_pose(skeleton.find_bone("thigh_" + pair + side)).origin
					var sole := pose.basis.z
					if not rows.has(pair + side):
						rows[pair + side] = []
					(rows[pair + side] as Array).append([pose.origin, hip, atan2(sole.y, sole.z)])
		for pair in pairs:
			var left: Array = rows[pair + "L"]
			var right: Array = rows[pair + "R"]
			var hip_y: float = skeleton.get_bone_global_rest(skeleton.find_bone("thigh_" + pair + "L")).origin.y
			var d_ankle := Vector2.ZERO
			var d_hip := 0.0
			var d_sole := 0.0
			var reach := [INF, -INF, INF, -INF]
			var low := [INF, INF]
			for k in 2 * half:
				var a: Array = left[k]
				var b: Array = right[(k + half) % (2 * half)]
				var pa: Vector3 = a[0]
				var pb: Vector3 = b[0]
				d_ankle.x = maxf(d_ankle.x, absf(pa.y - pb.y))
				d_ankle.y = maxf(d_ankle.y, absf(pa.z - pb.z))
				d_hip = maxf(d_hip, absf((a[1] as Vector3).y - (b[1] as Vector3).y))
				d_sole = maxf(d_sole, absf(angle_difference(float(a[2]), float(b[2]))))
				reach[0] = minf(reach[0], pa.z - (a[1] as Vector3).z)
				reach[1] = maxf(reach[1], pa.z - (a[1] as Vector3).z)
				reach[2] = minf(reach[2], pb.z - (b[1] as Vector3).z)
				reach[3] = maxf(reach[3], pb.z - (b[1] as Vector3).z)
				low[0] = minf(low[0], pa.y)
				low[1] = minf(low[1], pb.y)
			var mid: float = (skeleton.get_bone_global_rest(skeleton.find_bone("thigh_" + pair + "L")).origin.x + skeleton.get_bone_global_rest(skeleton.find_bone("thigh_" + pair + "R")).origin.x) * 0.5
			var off: float = skeleton.get_bone_global_rest(body).origin.x - mid
			var worst := maxf(maxf(d_ankle.x, d_ankle.y), d_hip) / hip_y
			if pair.begins_with("front"):
				off = 0.0  # the trunk turns about the hips
			var ok := worst <= GAIT_TOLERANCE and d_sole <= GAIT_TOLERANCE and absf(off) / hip_y <= GAIT_TOLERANCE
			if not ok:
				failures += 1
			print("GAIT %-13s %-4s %-5s ankle dy %.3f dz %.3f m, hip dy %.3f m, sole %.3f rad, reach L %+.2f..%+.2f R %+.2f..%+.2f m, lowest L %.3f R %.3f (stands at %.3f), pivot off center %+.3f m: worst %.1f%% of hip height %s" % [
				species, "walk" if speed < 1.5 else "run", pair + "legs" if pair != "" else "legs", d_ankle.x, d_ankle.y, d_hip, d_sole,
				reach[0], reach[1], reach[2], reach[3], low[0], low[1], skeleton.get_bone_global_rest(skeleton.find_bone("foot_" + pair + "L")).origin.y, off, 100.0 * maxf(worst, absf(off) / hip_y), "ok" if ok else "UNEVEN"])


## At constant speed on flat or sloping ground, a planted ankle should stay over the
## same spot. Advance the model independently of the clip, in world meters.
## From rig.py's stride(): right is half a cycle ahead, front a quarter.
## Use the full blended stance. Also check the cadence without foot placement.
func measure_drift(species: String, animal: DinoModel, sk: Skeleton3D, slope := 0.0) -> void:
	var data: Dictionary = Game.SPECIES[species]
	var walk := float(data.walk_speed)
	var run := float(data.run_speed)
	var feet: Array[int] = []
	var offsets: Array[float] = []
	for i in sk.get_bone_count():
		var bone := sk.get_bone_name(i)
		if bone.begins_with("foot_"):
			feet.append(i)
			offsets.append((0.5 if bone.ends_with("_R") else 0.0) + (0.25 if bone.begins_with("foot_front") else 0.0))
	var floor_y := func(x: float, z: float) -> float: return (x * 0.06 + z * 0.08) * slope
	# Test the body planner’s half-speed retreat and a slower backing clip.
	var speeds: Array[float] = [-maxf(0.6, walk * 0.35), -0.5 * walk, 0.5 * walk, walk, run]
	if slope == 0.0:
		for n in range(1, ceili(10.0 * run / walk)):
			if n != 5 and n != 10:
				speeds.append(n * 0.1 * walk)
		speeds.sort()
	for speed: float in speeds:
		var factor := speed / walk
		var blend := smoothstep(1.0, 1.8, factor)
		var duty := lerpf(0.63, 0.44, blend)
		var dt := 1.0 / 120.0
		animal._phase = 0.0
		animal._time = 0.0
		animal._stride = 1.0
		animal.position = Vector3.ZERO
		var start: Array[Vector3] = []
		start.resize(feet.size())
		start.fill(Vector3.INF)
		var worst := 0.0
		var contacts := 0
		var vertical := 0.0
		# Check the clip clock independently too. IK could otherwise
		# conceal a wrong cadence from a viewer standing close by.
		var clip_period := lerpf(1.0, 2.4, blend) / (animal._walk_cadence * factor)
		var period := clip_period * animal._gait.x
		var stance := 2.0 * signf(speed)
		for frame in ceili(3.0 * absf(period) / dt):
			animal.position.z += dt * speed
			animal.position.y = floor_y.call(0.0, animal.position.z)
			animal.animate(dt, factor, false, 0.0, false, DinoModel.Attention.NEUTRAL, 0.0, floor_y)
			var cycle := animal._phase / TAU
			for j in feet.size():
				var t := cycle + offsets[j]
				# Take one complete stance per foot after settling.
				if t < stance or t > stance + duty:
					continue
				var at := sk.global_transform * sk.get_bone_global_pose(feet[j]).origin
				if start[j] == Vector3.INF:
					start[j] = at
					contacts += 1
				var floor_at: float = floor_y.call(at.x, at.z)
				var sole := sk.get_bone_global_rest(feet[j]).origin.y * animal._size
				vertical = maxf(vertical, absf(at.y - sole - floor_at))
				var drift := at - start[j]
				worst = maxf(worst, Vector2(drift.x, drift.z).length())
			if cycle > 2.0 + duty:
				break
		var height := animal._hip * animal._size
		var timed := absf(animal._phase / TAU - animal._time / period) < 0.001
		var phase := animal._phase
		animal.animate(dt, factor, false, 0.0, false)
		timed = timed and absf((animal._phase - phase) / TAU - dt / clip_period) < 0.000001
		var ok := timed and contacts == feet.size() and worst < 0.02 * height and vertical < 0.025 * height
		if speed < 0.0 and slope == 0.0:
			ok = check_reverse_swing(animal, sk, feet, offsets, factor, -clip_period) and ok
		if not ok:
			failures += 1
		var grade := slope * signf(speed)
		var label := "UPHILL" if grade > 0.0 else ("DOWNHILL" if grade < 0.0 else "DRIFT")
		var gait := "run" if speed == run else ("walk" if speed == walk else "other")
		print("%s %-15s %5.2f m/s  %7.4f m  vertical %.4f  %s  %s" % [label, species, speed, worst, vertical,
			"back" if speed < 0.0 else gait, "ok" if ok else "SLIP"])
	animal.position = Vector3.ZERO


## Low detail has no foot planting. In model space the foot must swing
## backward (-Z) and travel forward under load while the body backs up.
func check_reverse_swing(animal: DinoModel, sk: Skeleton3D, feet: Array[int], offsets: Array[float], factor: float, period: float) -> bool:
	animal._phase = 0.0
	var start: Array[float] = []
	start.resize(feet.size())
	# Sample the third cycle after contact correction has faded away.
	for frame in range(1, 161):
		animal.animate(period / 40.0, factor, false, 0.0, false)
		for j in feet.size():
			# Phase falls from 1 to 0.63 in swing, then to 0 in stance.
			var sample := frame - 80 - roundi(offsets[j] * 40.0)
			if sample == 2 or sample == 18:
				start[j] = sk.get_bone_global_pose(feet[j]).origin.z
			elif sample == 12 or sample == 34:
				var travel := sk.get_bone_global_pose(feet[j]).origin.z - start[j]
				if (travel if sample == 34 else -travel) < 0.1 * animal._hip:
					return false
	return true


func check_lag(species: String, animal: DinoModel) -> void:
	for fps: int in [30, 60]:
		var dt := 1.0 / fps
		for i in fps * 2:
			animal.animate(dt, 0.0, false, 0.0, false)
		animal.turn_rate = 2.0
		for i in int(0.1 * fps):
			animal.animate(dt, 2.0, false, 0.0, false)
		var neck := animal._neck_lag
		var tail := animal._tail_lag
		var ok := neck.y < tail.y and tail.y < 0.0 and neck.x < tail.x and tail.x < 0.0
		animal.turn_rate = 0.0
		for i in fps * 2:
			animal.animate(dt, 2.0, false, 0.0, false)
		ok = ok and animal._tail_lag.length() < 0.001 and animal._neck_lag.length() < 0.001
		animal.animate(dt, 0.0, false, 0.0, false)
		if not ok or animal._neck_lag.x <= 0.0:
			failures += 1
			push_error("%s turn or braking lag at %d fps" % [species, fps])


## Braking on a bend can freeze a foot halfway through stance. Releasing
## the whole offset in one frame made an ankle jump by half a hip height.
func check_stop(species: String, animal: DinoModel, sk: Skeleton3D) -> void:
	var data: Dictionary = Game.SPECIES[species]
	var ground := func(x: float, z: float) -> float: return 0.15 * sin(0.42 * x) + 0.24 * sin(0.32 * z)
	var dt := 1.0 / 60.0
	var previous := {}
	var peak := 0.0
	animal.position = Vector3(5.0, 0.0, 5.0)
	animal._phase = 0.0
	animal._time = 0.0
	animal._stride = 0.0
	for frame in 600:
		var t := frame * dt
		var speed := float(data.run_speed) * smoothstep(0.3, 2.5, t) * (1.0 - smoothstep(7.0, 9.0, t))
		animal.turn_rate = 0.6 * sin(t * 1.8) * smoothstep(0.0, 1.0, speed)
		animal.rotation.y += animal.turn_rate * dt
		animal.position += animal.basis.z.normalized() * speed * dt
		animal.position.y = ground.call(animal.position.x, animal.position.z)
		animal.animate(dt, speed / float(data.walk_speed), false, 0.0, false, DinoModel.Attention.NEUTRAL, 0.0, ground)
		if t < 8.5:
			continue
		for i in sk.get_bone_count():
			if sk.get_bone_name(i).begins_with("foot_"):
				var ankle := sk.global_transform * sk.get_bone_global_pose(i).origin
				if speed < 0.1 and previous.has(i):
					peak = maxf(peak, ankle.distance_to(previous[i]))
				previous[i] = ankle
	var jump := peak / (animal._hip * animal._size)
	if jump > 0.06 or previous.is_empty():
		failures += 1
		push_error("%s foot jumped while stopping" % species)
	print("STOP %-15s %.1f%% of hip height per frame" % [species, jump * 100.0])
	animal.position = Vector3.ZERO
	animal.rotation = Vector3.ZERO


## Foot placement ends at the near range (DinoModel.CONTACT_FADE): walking
## up a 10% grade, the hips and feet ease back to the clips instead of
## jumping in one frame when the ground is taken away.
func check_switch(species: String, animal: DinoModel, sk: Skeleton3D) -> void:
	var ground := func(_x: float, z: float) -> float: return 0.1 * z
	var dt := 1.0 / 60.0
	var speed := float(Game.SPECIES[species].walk_speed)
	var height := animal._hip * animal._size
	var body := sk.find_bone("body")
	animal.position = Vector3.ZERO
	animal.rotation = Vector3.ZERO
	var last_hips := INF
	var hips := 0.0
	var last := {}
	var walking := 0.0
	var switched := 0.0
	for frame in 180:
		var near := frame < 90
		animal.position.z += speed * dt
		animal.position.y = ground.call(0.0, animal.position.z)
		animal.animate(dt, 1.0, false, 0.0, false, DinoModel.Attention.NEUTRAL, 0.0, ground if near else Callable())
		if frame < 30:
			continue
		var y := (sk.global_transform * sk.get_bone_global_pose(body).origin).y - animal.position.y
		if last_hips != INF:
			hips = maxf(hips, absf(y - last_hips) / height)
		last_hips = y
		for i in sk.get_bone_count():
			if sk.get_bone_name(i).begins_with("foot_"):
				var ankle := sk.global_transform * sk.get_bone_global_pose(i).origin - animal.position
				if last.has(i):
					var moved := ankle.distance_to(last[i]) / height
					if near:
						walking = maxf(walking, moved)
					else:
						switched = maxf(switched, moved)
				last[i] = ankle
	var ok := hips < 0.025 and switched < walking * 1.25
	if not ok:
		failures += 1
		push_error("%s jumped when foot placement ended" % species)
	print("SWITCH %-15s hips %.1f%%, feet %.1f%% (walking %.1f%%) of hip height per frame" % [species, hips * 100.0, switched * 100.0, walking * 100.0])
	animal.position = Vector3.ZERO


## Drive the real pose inputs without advancing the simulation. A watch
## sweep must yield to the stalk even with the prey straight ahead.
func check_hunt(species: String) -> void:
	var sheet: PoseSheet
	if not output.is_empty():
		seed(42)
		sheet = PoseSheet.new()
		add_child(sheet)
	var d := Dinosaur.new()
	add_child(d)
	d.data = Game.SPECIES[species]
	d.growth = 1.0
	var prey := Dinosaur.new()
	add_child(prey)
	d._target = prey
	var a := DinoModel.new()
	d.add_child(a)
	a.build(species, d.data, 0)
	a.set_size(d.size())
	d.state = Dinosaur.State.HUNT
	d.stalking = true
	d._route.append(Vector3.BACK * 20.0)
	const DT := 1.0 / 60.0
	for i in 60:
		a.animate(DT, 0.5, false, 0.0, false, DinoModel.Attention.WATCH)
	if sheet:
		sheet.sample(a, "Stalk", 60)
	var low := a._head_pitch > 0.02 and absf(a._head_yaw) < 0.01 and a._curl > 0.02
	d.stalking = false
	for i in 45:
		a.animate(DT, 2.4, false, 0.0, false)
	if sheet:
		sheet.sample(a, "Rush", 105)
	var rush := a._jaw_open > 0.02 and a._head_pitch < 0.0
	d._route.clear()
	var gape := 0.0
	var shut := false
	var jaw := a._skel.get_bone_pose_rotation(a._jaw)
	for i in 90:
		a.animate(DT, 0.0, false, 0.0, false)
		# The first snap, before the neck recovers for another bite.
		if sheet and a._hunt_s < 0.60 * a._style.x:
			if a._hunt_s < 0.35 * a._style.x:
				sheet.sample(a, "Open", 106 + i, a._jaw_open)
			else:
				sheet.sample(a, "Close", 106 + i, -a._jaw_open)
		gape = maxf(gape, jaw.angle_to(a._skel.get_bone_pose_rotation(a._jaw)))
		if gape > 0.03 and a._jaw_open < 0.01:
			shut = true
	prey.dead = true
	d.state = Dinosaur.State.TO_FOOD
	d._food_kind = "carcass"
	a.animate(DT, 0.0, false, 0.0, false)
	d.state = Dinosaur.State.EAT
	var pull := 0.0
	var high := INF
	var deep := -INF
	for i in 240:
		a.animate(DT, 0.0, true, 0.0, false)
		if a._hunt == DinoModel.Hunt.KILL:
			if sheet:
				sheet.sample(a, "Pull", 197 + i, absf(a._head_yaw))
			pull = maxf(pull, absf(a._head_yaw))
		elif a._hunt == DinoModel.Hunt.FEED:
			if sheet:
				sheet.sample(a, "Feed", 197 + i, a._head_pitch)
			deep = maxf(deep, a._head_pitch)
			high = minf(high, a._head_pitch)
	d.state = Dinosaur.State.DRINK
	a.animate(DT, 0.0, true, 0.0, false)
	print("HUNT %s low=%s rush=%s gape=%.3f shut=%s pull=%.3f lift=%.3f" % [species, low, rush, gape, shut, pull, deep - high])
	if not low or not rush or not shut or pull < 0.04 or deep - high < 0.15 or a._hunt != DinoModel.Hunt.NONE:
		failures += 1
		push_error("%s missed a hunting pose" % species)
	if sheet:
		if not await sheet.save(a, d.data, output.path_join(species + ".png")):
			failures += 1
		sheet.free()
	d.free()
	prey.free()
