extends SceneTree
## Checks host.gd's lock_turn (the sun's shadow turn) over a day of frames:
##   godot --headless --path godot --script res://scripts/sun_lock_test.gd
## Prints SUNLOCKTEST PASS or the failures, and exits nonzero on failure.

const Host = preload("res://scripts/host.gd")


func _init() -> void:
	var fails: Array[String] = []
	var frames := 480 * 60 # one day at speed 1
	var lag_max := deg_to_rad(1.5)
	for p in [Vector3(193, 0, 92), Vector3(900, 12, 1300), Vector3(30, 0, -40)]:
		var b := Basis.looking_at(-_sun(0.25), Vector3.UP).orthonormalized()
		var worst_drift := 0.0
		var worst_lag := 0.0
		var worst_turn := 0.0
		for f in range(1, frames / 2):
			var dir := _sun(0.25 + 0.5 * float(f) / (frames / 2))
			var moving := (f / 600) % 5 == 4 # the view moves now and then
			var next: Basis = Host.lock_turn(b, dir, p, lag_max, deg_to_rad(0.05) if moving else 0.0)
			if next == Basis():
				fails.append("reset at frame %d for %s" % [f, p])
				break
			var lag := next.z.angle_to(dir)
			worst_lag = maxf(worst_lag, lag)
			worst_turn = maxf(worst_turn, next.z.angle_to(b.z))
			if not moving and lag < lag_max - 1e-4:
				worst_drift = maxf(worst_drift, Vector2(next.x.dot(p) - b.x.dot(p), next.y.dot(p) - b.y.dot(p)).length())
			b = next
		print("SUNLOCK p=%s drift %.5f m lag %.3f deg turn %.4f deg" % [p, worst_drift, rad_to_deg(worst_lag), rad_to_deg(worst_turn)])
		# While the lag is under its cap and the view is still, the grid
		# under p must not slide (float32 bases: a fraction of a millimeter).
		if worst_drift > 0.001:
			fails.append("grid slid %.4f m at %s" % [worst_drift, p])
		if worst_lag > lag_max + 1e-4:
			fails.append("lag %.3f deg at %s" % [rad_to_deg(worst_lag), p])
		# No jumps: never more than a few frames of the sun's motion at once.
		if worst_turn > deg_to_rad(0.1):
			fails.append("turn of %.3f deg at %s" % [rad_to_deg(worst_turn), p])
	print("SUNLOCKTEST PASS" if fails.is_empty() else "SUNLOCKTEST FAIL " + "; ".join(fails))
	quit(0 if fails.is_empty() else 1)


## Toward the sun at day fraction t: up from the east, over the south.
func _sun(t: float) -> Vector3:
	var a := (t - 0.25) * PI * 2.0
	return Vector3(-cos(a) * 0.8, maxf(0.05, sin(a)), 0.45).normalized()
