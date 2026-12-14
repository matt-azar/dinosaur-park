class_name BoneIK
extends RefCounted
## Two-bone posing shared by the owner and animals. All targets are in skeleton space.


## Thigh and calf turned so the ankle reaches `target` (skeleton space), the knee bending the way it was.
static func two_bone(skel: Skeleton3D, thigh: int, calf: int, foot: int, target: Vector3) -> void:
	var a := skel.get_bone_global_pose(thigh).origin
	var b := skel.get_bone_global_pose(calf).origin
	var c := skel.get_bone_global_pose(foot).origin
	var la := a.distance_to(b)
	var lb := b.distance_to(c)
	var to := target - a
	var d := clampf(to.length(), 0.05, (la + lb) * 0.999)
	var dir := to.normalized()
	var line := (c - a).normalized()
	var bend := (b - a) - line * (b - a).dot(line)
	if bend.length_squared() < 1e-6:
		bend = Vector3(0, 0, 1)
	bend = (bend - dir * bend.dot(dir))
	if bend.length_squared() < 1e-8:
		return
	bend = bend.normalized()
	var x := (la * la - lb * lb + d * d) / (2.0 * d)
	var knee := a + dir * x + bend * sqrt(maxf(la * la - x * x, 0.0))
	swing_bone(skel, thigh, b - a, knee - a)
	var b2 := skel.get_bone_global_pose(calf).origin
	var c2 := skel.get_bone_global_pose(foot).origin
	swing_bone(skel, calf, c2 - b2, target - b2)


static func swing_bone(skel: Skeleton3D, bone: int, from: Vector3, to: Vector3) -> void:
	if from.length_squared() < 1e-8 or to.length_squared() < 1e-8:
		return
	var f := from.normalized()
	var t := to.normalized()
	if f.dot(t) > 0.99999:
		return
	rotate_global(skel, bone, Basis(Quaternion(f, t)))


## Turns a bone in skeleton space about its own origin.
static func rotate_global(skel: Skeleton3D, bone: int, by: Basis) -> void:
	set_global(skel, bone, by * skel.get_bone_global_pose(bone).basis)


static func set_global(skel: Skeleton3D, bone: int, basis: Basis) -> void:
	var parent := skel.get_bone_parent(bone)
	var pb := skel.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	skel.set_bone_pose_rotation(bone, (pb.inverse() * basis).orthonormalized().get_rotation_quaternion())
