extends SceneTree
## Checks host.gd's lock_turn (the sun's shadow turn) over a day of frames:
##   godot --headless --path godot --script res://scripts/sun_lock_test.gd
## Prints SUNLOCKTEST PASS or the failures, and exits nonzero on failure.

const Host = preload("res://scripts/host.gd")


func _init() -> void:
	var fails: Array[String] = []
	var frames := 480 * 60 # one day at speed 1
	var lag_max := deg_to_rad(2.0)
	for p in [Vector3(193, 0, 92), Vector3(900, 12, 1300), Vector3(30, 0, -40)]:
		var b := Basis.looking_at(-_sun(0.25), Vector3.UP).orthonormalized()
		var worst_drift := 0.0
		var held_changed := 0 # still frames under the lag that turned the light
		var worst_lag := 0.0
		var worst_turn := 0.0
		var worst_away := 0.0 # grid slide a frame 85 m from p, view still
		var plain_away := 0.0 # the same with the light turned freely
		var q: Vector3 = p + Vector3(60, 0, -60)
		for f in range(1, frames / 2):
			var dir := _sun(0.25 + 0.5 * float(f) / (frames / 2))
			var moving := (f / 600) % 5 == 4 # the view moves now and then
			var last := _sun(0.25 + 0.5 * float(f - 1) / (frames / 2))
			var next: Basis = Host.lock_turn(b, dir, p, lag_max, deg_to_rad(0.02) if moving else 0.0, dir.angle_to(last))
			if next == Basis():
				fails.append("reset at frame %d for %s" % [f, p])
				break
			var lag := next.z.angle_to(dir)
			worst_lag = maxf(worst_lag, lag)
			worst_turn = maxf(worst_turn, next.z.angle_to(b.z))
			if not moving: # catching up while the view moves may slide it more
				worst_away = maxf(worst_away, Vector2(next.x.dot(q) - b.x.dot(q), next.y.dot(q) - b.y.dot(q)).length())
			var free := Basis.looking_at(-dir, Vector3.UP)
			var free_prev := Basis.looking_at(-last, Vector3.UP)
			plain_away = maxf(plain_away, Vector2(free.x.dot(q) - free_prev.x.dot(q), free.y.dot(q) - free_prev.y.dot(q)).length())
			if not moving and b.z.angle_to(dir) <= lag_max - 1e-4 and next != b:
				held_changed += 1
			if not moving and lag < lag_max - 1e-4:
				worst_drift = maxf(worst_drift, Vector2(next.x.dot(p) - b.x.dot(p), next.y.dot(p) - b.y.dot(p)).length())
			b = next
		print("SUNLOCK p=%s drift %.5f m lag %.3f deg turn %.4f deg slide 85 m away %.4f m (free %.4f m)" % [p, worst_drift, rad_to_deg(worst_lag), rad_to_deg(worst_turn), worst_away, plain_away])
		# Away from p the grid may slide, but never faster than a freely
		# turning light's (a roll about the sun's rays swung it round p).
		if worst_away > plain_away * 1.5 + 0.002:
			fails.append("grid slid %.4f m a frame 85 m from %s (free %.4f m)" % [worst_away, p, plain_away])
		# While the lag is under its cap and the view is still, the light holds,
		# and the grid under p must not slide (float32: under a millimeter).
		if worst_drift > 0.001:
			fails.append("grid slid %.4f m at %s" % [worst_drift, p])
		if held_changed > 0:
			fails.append("%d still frames turned the light at %s" % [held_changed, p])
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
