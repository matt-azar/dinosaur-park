extends SceneTree
# Ground speed of each walking clip: how fast the planted foot slides back (m/s).
func _init() -> void:
	var model: Node3D = load("res://assets/people/owner.glb").instantiate()
	get_root().add_child(model)
	var ap: AnimationPlayer = model.find_child("AnimationPlayer", true, false)
	var sk: Skeleton3D = model.find_child("Skeleton3D", true, false)
	await process_frame
	var bl := sk.find_bone("ball_l")
	var br := sk.find_bone("ball_r")
	for clip in ["walk", "jog", "sprint", "crouch_walk", "crawl", "swim", "carry"]:
		ap.play(clip)
		var a := ap.get_animation(clip)
		var n := 80
		var sum := 0.0
		var cnt := 0
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		for i in n + 1:
			ap.seek(a.length * i / n, true)
			ap.advance(0.0)
			sk.force_update_all_bone_transforms()
			var l := sk.get_bone_global_pose(bl).origin
			var r := sk.get_bone_global_pose(br).origin
			if i > 0:
				var low := l if l.y < r.y else r
				var pl := prev_l if l.y < r.y else prev_r
				sum += absf(low.z - pl.z) / (a.length / n)
				cnt += 1
			prev_l = l
			prev_r = r
		print("SPEED %s %.2f m/s over %.2f s" % [clip, sum / cnt, a.length])
	quit()
