class_name DinoFeet
extends RefCounted
## Final, close-range pass over the animated legs. A contact belongs to a
## particular cycle, so skipping a swing cannot pin a foot to the last step.

class Leg:
	var thigh: int
	var shin: int
	var foot: int
	var sole: float
	var offset: float
	var step: int
	var anchored := false
	var anchor: Vector3
	var release := Vector3.ZERO

var _legs: Array[Leg] = []
var _body: int


func _init(sk: Skeleton3D) -> void:
	_body = sk.find_bone("body")
	for i in sk.get_bone_count():
		var tag := sk.get_bone_name(i)
		if not tag.begins_with("foot_"):
			continue
		var leg := Leg.new()
		leg.foot = i
		leg.shin = sk.get_bone_parent(i)
		leg.thigh = sk.get_bone_parent(leg.shin)
		leg.sole = sk.get_bone_global_rest(i).origin.y
		leg.offset = (0.5 if tag.ends_with("_R") else 0.0) + (0.25 if tag.begins_with("foot_front") else 0.0)
		_legs.append(leg)


## `fade` fades the whole correction in and out (DinoModel.CONTACT_FADE).
func plant(sk: Skeleton3D, floor_y: Callable, cycles: float, run: float, stride: float, hip: float, fade := 1.0) -> void:
	var world := sk.global_transform
	var local := world.affine_inverse()
	var scale := world.basis.y.length()
	var height := hip * scale
	# On a grade lower the hips so the downhill leg still reaches. Use
	# one ground normal across the stance, with a separate height per foot.
	var p := world.origin
	var e := clampf(0.5 * height, 0.2, 1.5)
	var dx := float(floor_y.call(p.x + e, p.z)) - float(floor_y.call(p.x - e, p.z))
	var dz := float(floor_y.call(p.x, p.z + e)) - float(floor_y.call(p.x, p.z - e))
	var grade := (Vector2(dx, dz) / (2.0 * e)).limit_length(0.3)
	var normal := (local.basis * Vector3(-grade.x, 1.0, -grade.y)).normalized()
	var tilt := Quaternion(Vector3.UP, normal)
	var drop := minf(0.12, grade.length() * 0.9) * hip * fade
	sk.set_bone_pose_position(_body, sk.get_bone_pose_position(_body) - Vector3.UP * drop)
	var duty := lerpf(0.63, 0.44, run)
	for leg in _legs:
		var pose := sk.get_bone_global_pose(leg.foot)
		var at := world * pose.origin
		var step := floori(cycles + leg.offset)
		var phase := cycles + leg.offset - step
		var goal := at
		var contact := 1.0 - smoothstep(duty, duty + 0.15, phase) + smoothstep(0.85, 1.0, phase)
		if stride <= 0.0:
			leg.anchored = false
			leg.release = Vector3.ZERO
		elif phase <= duty:
			if not leg.anchored or leg.step != step:
				leg.anchored = true
				leg.anchor = at
				leg.step = step
			# A sharp turn or a change of pace can pull the ankle out of
			# reach. Let it slip at the limit instead of snapping back.
			var offset := leg.anchor - at
			offset.y = 0.0
			leg.release = offset.limit_length(0.38 * height)
		if leg.anchored:
			# Distance beyond either end of this stance. Backing lifts
			# through phase zero into the previous numbered cycle.
			var progress := cycles + leg.offset - leg.step
			var beyond := maxf(-progress, progress - duty)
			var weight := stride * (1.0 - smoothstep(0.0, 0.25, beyond))
			if beyond >= 0.25:
				leg.anchored = false
			goal += leg.release * weight
		var ground: float = floor_y.call(goal.x, goal.z)
		var rise := clampf(ground - world.origin.y, -0.28 * height, 0.28 * height)
		var sole_y := world.origin.y + leg.sole * scale
		var lift := maxf(0.0, at.y + drop * scale - sole_y)
		lift *= 1.0 - stride * contact
		goal.y = sole_y + rise + lift
		goal = at.lerp(goal, fade)
		# The clip already slides knees and ankles along the bones. Continue
		# that slide a little for a downhill step beyond full extension.
		var target := local * goal
		var start := sk.get_bone_global_pose(leg.thigh).origin
		var upper := sk.get_bone_pose_position(leg.shin)
		var lower := sk.get_bone_pose_position(leg.foot)
		var reach := upper.length() + lower.length()
		var stretch := minf(1.12, start.distance_to(target) / (reach * 0.998))
		if stretch > 1.0:
			sk.set_bone_pose_position(leg.shin, upper * stretch)
			sk.set_bone_pose_position(leg.foot, lower * stretch)
		BoneIK.two_bone(sk, leg.thigh, leg.shin, leg.foot, target)
		BoneIK.set_global(sk, leg.foot, Basis(Quaternion.IDENTITY.slerp(tilt, lerpf(1.0, contact, stride) * fade)) * pose.basis)
