class_name NativeTest
extends Node
## --nativetest: the native library against the GDScript it stands in for.
##
##  - MapKernel.height_at and heights_at give Terrain.height_at's answers to the
##    bit (the batch as 32-bit floats) on a real island, on and off the map.
##  - The kernel keeps its own copy of the heights when the script's change
##    (copy on write), ignores heights of the wrong size, and does not leak
##    (a reference count of 1: an older binding leaked every object).
##  - With --nonative, Native.make returns null and the game would use GDScript.
## Without the library it fails and says so: CI and tools/setup.sh build it.

const POINTS := 200000

var failures: Array[String] = []


func _check(ok: bool, what: String) -> void:
	print("NATIVE %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _process(_delta: float) -> void:
	set_process(false)
	print("NATIVE status: ", Native.status())
	if "--nonative" in OS.get_cmdline_user_args():
		_check(not Native.available() and Native.make("MapKernel") == null, "--nonative turns the library off")
		_finish()
		return
	_check(Native.available(), "the library is loaded (%s)" % Native.status())
	var k: Object = Native.make("MapKernel")
	if k == null:
		_check(false, "MapKernel exists")
		_finish()
		return
	var refs: int = k.call("get_reference_count")
	_check(refs == 1, "a new kernel has one reference (%d)" % refs)
	var t := Terrain.new()
	t.generate(256, 7)
	k.call("set_heights", t.heights, t.n, t.cell)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var span := t.n * t.cell
	var points := PackedVector2Array()
	points.resize(POINTS)
	for i in POINTS:
		# Some off the map on every side, for the clamping; some on cell corners and edges.
		var p := Vector2(rng.randf_range(-20.0, span + 20.0), rng.randf_range(-20.0, span + 20.0))
		if i % 10 == 0:
			p = (p / t.cell).round() * t.cell
		points[i] = p
	var t0 := Time.get_ticks_usec()
	var want := PackedFloat64Array()
	want.resize(POINTS)
	for i in POINTS:
		want[i] = t.height_at_gd(points[i].x, points[i].y)
	var gd_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	t0 = Time.get_ticks_usec()
	var wrong := 0
	for i in POINTS:
		var h: float = k.call("height_at", points[i].x, points[i].y)
		if h != want[i]:
			wrong += 1
	var one_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	_check(wrong == 0, "height_at matches Terrain.height_at (%d of %d differ)" % [wrong, POINTS])
	t0 = Time.get_ticks_usec()
	var got: PackedFloat32Array = k.call("heights_at", points)
	var batch_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	var wrong_batch := 0 if got.size() == POINTS else POINTS
	var w32 := PackedFloat32Array()
	w32.resize(POINTS)
	for i in POINTS:
		w32[i] = want[i]
	for i in got.size():
		if got[i] != w32[i]:
			wrong_batch += 1
	_check(wrong_batch == 0, "heights_at matches as 32-bit floats (%d differ)" % wrong_batch)
	print("NATIVE speed: GDScript %.0f ns a lookup, native one at a time %.0f ns, batch %.1f ns (x%.0f)" % [gd_ns, one_ns, batch_ns, gd_ns / maxf(batch_ns, 0.001)])
	var before: float = k.call("height_at", 10.0, 10.0)
	t.heights[t._vi(5, 5)] += 100.0
	_check(k.call("height_at", 10.0, 10.0) == before, "the kernel keeps its copy when the script's heights change")
	k.call("set_heights", PackedFloat32Array([1.0, 2.0]), t.n, t.cell)
	_check(k.call("height_at", 10.0, 10.0) == before, "heights of the wrong size are ignored")
	k.call("set_heights", t.heights, t.n, t.cell)
	_check(k.call("height_at", 10.0, 10.0) == t.height_at_gd(10.0, 10.0), "new heights are taken")
	# The game's own path: Terrain.height_at asks its kernel, also after edits.
	t.generate(256, 7)
	t0 = Time.get_ticks_usec()
	var wrong_game := 0
	for i in POINTS:
		if t.height_at(points[i].x, points[i].y) != want[i]:
			wrong_game += 1
	var game_ns := (Time.get_ticks_usec() - t0) * 1000.0 / POINTS
	_check(t._kernel != null and wrong_game == 0, "Terrain.height_at answers from the kernel, the same (%d differ, %.0f ns a lookup)" % [wrong_game, game_ns])
	var edits_ok := true
	t.apply_brush(Vector2(60.0, 60.0), 6.0, "raise", 3.0)
	edits_ok = edits_ok and _same(t, points)
	t.set_rect_height(Vector2i(100, 90), Vector2i(4, 3), 5.5)
	edits_ok = edits_ok and _same(t, points)
	t.set_corners([Vector2i(30, 30), Vector2i(31, 30)], 9.0)
	edits_ok = edits_ok and _same(t, points)
	t.blend_rect(Rect2i(140, 60, 5, 5), 7.0, 4.0)
	edits_ok = edits_ok and _same(t, points)
	edits_ok = edits_ok and t.raise_rect(Rect2i(20, 200, 5, 5), 30.0, 4.0) > 0.0 and _same(t, points)
	var ramp := PackedFloat32Array()
	ramp.resize(129 * 129)
	for i in ramp.size():
		ramp[i] = (i % 129) * 0.25 + (i / 129) * 0.125
	t.load_heights(128, ramp)
	edits_ok = edits_ok and _same(t, points)
	_check(edits_ok, "and follows every way the heights are edited or loaded")
	var empty: Object = Native.make("MapKernel")
	_check(empty.call("height_at", 10.0, 10.0) == 0.0 and (empty.call("heights_at", points) as PackedFloat32Array).is_empty(), "a kernel with no heights answers 0 and nothing")
	t.free()
	_finish()


## Terrain.height_at (the kernel) against the GDScript on a sample of the points.
func _same(t: Terrain, points: PackedVector2Array) -> bool:
	for i in range(0, points.size(), 7):
		if t.height_at(points[i].x, points[i].y) != t.height_at_gd(points[i].x, points[i].y):
			return false
	return true


func _finish() -> void:
	print("NATIVETEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)
