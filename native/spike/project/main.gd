extends Node
## Spike: the same height lookup in GDScript, C++ and Zig. Same answers? How fast?
var heights := PackedFloat32Array()
var n := 256
var cell := 2.0

func _vi(x: int, z: int) -> int:
	return z * (n + 1) + x

func vh(x: int, z: int) -> float:
	return heights[_vi(clampi(x, 0, n), clampi(z, 0, n))]

func height_at(wx: float, wz: float) -> float:
	var fx := clampf(wx / cell, 0.0, n - 0.001)
	var fz := clampf(wz / cell, 0.0, n - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h00 := vh(ix, iz)
	var h10 := vh(ix + 1, iz)
	var h01 := vh(ix, iz + 1)
	var h11 := vh(ix + 1, iz + 1)
	if tx >= tz:
		return h00 + (h10 - h00) * tx + (h11 - h10) * tz
	return h00 + (h11 - h01) * tx + (h01 - h00) * tz

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	heights.resize((n + 1) * (n + 1))
	for i in heights.size():
		heights[i] = rng.randf_range(-3.0, 55.0)
	var count := 200000
	var points := PackedVector2Array()
	points.resize(count)
	for i in count:
		# Some off the map on every side, to test the clamping.
		points[i] = Vector2(rng.randf_range(-20.0, n * cell + 20.0), rng.randf_range(-20.0, n * cell + 20.0))
	var t := Time.get_ticks_usec()
	var want := PackedFloat64Array()
	want.resize(count)
	for i in count:
		want[i] = height_at(points[i].x, points[i].y)
	var gd_ns := (Time.get_ticks_usec() - t) * 1000.0 / count
	print("SPIKE gdscript: %.0f ns a lookup" % gd_ns)
	var ok := true
	for cls: String in ["MapKernelCpp", "MapKernelZig"]:
		if not ClassDB.class_exists(cls):
			print("SPIKE %s: MISSING" % cls)
			ok = false
			continue
		var k: Object = ClassDB.instantiate(cls)
		k.call("set_heights", heights, n, cell)
		# One at a time (a call into the library each).
		t = Time.get_ticks_usec()
		var wrong := 0
		for i in count:
			var h: float = k.call("height_at", points[i].x, points[i].y)
			if h != want[i]:
				wrong += 1
		var one_ns := (Time.get_ticks_usec() - t) * 1000.0 / count
		# All in one call.
		t = Time.get_ticks_usec()
		var got: PackedFloat32Array = k.call("heights_at", points)
		var batch_ns := (Time.get_ticks_usec() - t) * 1000.0 / count
		var wrong_batch := 0 if got.size() == count else count
		for i in got.size():
			# The batch returns 32-bit floats: compare as such.
			var w := PackedFloat32Array([want[i]])
			if got[i] != w[0]:
				wrong_batch += 1
		# The script's array changed afterward must not change the kernel's (copy on write).
		var before: float = k.call("height_at", 10.0, 10.0)
		var copy := heights.duplicate()
		heights[0] = 999.0
		var after: float = k.call("height_at", 10.0, 10.0)
		heights = copy
		var good := wrong == 0 and wrong_batch == 0 and before == after
		ok = ok and good
		print("SPIKE %s: %s, one at a time %.0f ns (%d wrong), batch %.1f ns (%d wrong), x%.0f faster in a batch than GDScript" % [cls, "ok" if good else "FAIL", one_ns, wrong, batch_ns, wrong_batch, gd_ns / maxf(batch_ns, 0.01)])
		k = null
	print("SPIKE PASS" if ok else "SPIKE FAIL")
	if not OS.has_feature("web"):
		get_tree().quit()
