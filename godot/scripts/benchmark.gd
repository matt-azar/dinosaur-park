class_name HostBenchmark
extends RefCounted
## 0.3.1's frame-rate benchmark route (0ac406c5:scripts/benchmark.gd) adapted
## for the 0.5.0 Godot host: overview, exhibit, sweep, low, horizon, walk.
## Runs all requested presets in a single Godot process (vsync off, uncapped),
## measures the first transition into first-person walk mode apart from shots,
## and writes .txt and .csv reports under user://benchmarks/.
##
## The fixed benchmark (tools/bench/compare.sh, docs/profiling.md) adds:
##   --bench_fixed          advance the route and the game by 1/60 s a frame,
##                          whatever the frame took (with Godot's --fixed-fps 60),
##                          so every build draws the same frames in the same order
##   --bench_route FILE     the route's places from a JSON file instead of the park
##   --bench_shot S, --bench_warm S   seconds per shot and of warm-up
##   --bench_out DIR        write report.txt, report.csv and route.json there

const SHOTS: Array[String] = ["overview", "exhibit", "sweep", "low", "horizon", "walk"]
const PRESET_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra"]
const WALK_SPEED := 3.0
const DAY_TIME := 0.3
const FIXED_MS := 1000.0 / 60.0

var host_node: Node
var host: Object
var presets: Array[int] = []
var warm_up_s := 4.0
var shot_s := 12.0
var first_person_warm_s := 2.0
var quick := false
var fixed := false
var route_file := ""
var out_dir := ""
var _route_doc := {}

var _pass := -1
var _t := 0.0
var _warm := 0.0
var _prewalk := 0.0
var _prewalked := false
var _first_ms := 0.0
var _last_us := 0
var _frames: Array = [] # [pass, shot, ms, draws, tris, gpu, cpu, zig sim, zig draw, ticks]
var _center := Vector3.ZERO
var _gate := Vector3.ZERO
var _animal := Vector3.ZERO
var _route := PackedVector3Array()
var _started_at := ""
var _finished := false


func setup(node: Node, arg: String, is_quick: bool) -> void:
	host_node = node
	host = node.host
	quick = is_quick
	if quick:
		warm_up_s = 0.4
		shot_s = 0.5
		first_person_warm_s = 0.3
	if arg == "all":
		presets = [0, 1, 2, 3]
	elif arg == "current":
		var c: PackedFloat32Array = host.camera()
		presets = [clampi(int(c[59]), 0, 3)]
	elif arg.is_valid_int():
		presets = [clampi(int(arg), 0, 3)]
	else:
		presets = [1] if quick else [0, 1, 2, 3]
	var a: Dictionary = node.args
	fixed = a.has("bench_fixed")
	route_file = String(a.get("bench_route", ""))
	out_dir = String(a.get("bench_out", ""))
	if a.has("bench_shot"):
		shot_s = maxf(0.05, float(a.bench_shot))
	if a.has("bench_warm"):
		warm_up_s = maxf(0.0, float(a.bench_warm))
		first_person_warm_s = minf(first_person_warm_s, maxf(0.05, warm_up_s))
	_started_at = Time.get_datetime_string_from_system().replace(":", "-")
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var vp: Viewport = host_node._viewport()
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	_load_places()
	_next_pass()


func is_finished() -> bool:
	return _finished


func _load_places() -> void:
	var p := PackedFloat32Array()
	if route_file != "":
		var doc = JSON.parse_string(FileAccess.get_file_as_string(route_file))
		if doc is Dictionary and doc.has("center") and doc.has("gate") and doc.has("animal"):
			for key in ["center", "gate", "animal"]:
				for v in doc[key]:
					p.append(float(v))
			for pt in doc.get("route", []):
				for v in pt:
					p.append(float(v))
		else:
			push_error("--bench_route %s: expected center, gate, animal and route" % route_file)
	if p.size() < 9:
		p = host.benchmark_places()
	if p.size() >= 9:
		_center = Vector3(p[0], p[1], p[2])
		_gate = Vector3(p[3], p[4], p[5])
		_animal = Vector3(p[6], p[7], p[8])
	_route = PackedVector3Array()
	for i in range(9, p.size() - 2, 3):
		_route.append(Vector3(p[i], p[i + 1], p[i + 2]))
	if _route.size() < 2:
		_route = PackedVector3Array([_gate, _gate.lerp(_animal, 0.8)])
	var pts := []
	for v in _route:
		pts.append([v.x, v.y, v.z])
	_route_doc = {"center": [_center.x, _center.y, _center.z], "gate": [_gate.x, _gate.y, _gate.z],
		"animal": [_animal.x, _animal.y, _animal.z], "route": pts}


func _along(meters: float) -> Vector3:
	var left := maxf(0.0, meters)
	for i in _route.size() - 1:
		var a := _route[i]
		var b := _route[i + 1]
		var leg := Vector2(b.x - a.x, b.z - a.z).length()
		if left <= leg:
			return a.lerp(b, left / maxf(leg, 0.001))
		left -= leg
	return _route[_route.size() - 1]


func _aim(shot_idx: int, k: float) -> void:
	var s := smoothstep(0.0, 1.0, k)
	match SHOTS[shot_idx]:
		"overview":
			host.benchmark_aim(0, _center.x, _center.y, _center.z, 0.3 + 0.8 * s, 0.95, 150.0)
		"exhibit":
			host.benchmark_aim(0, _animal.x, _animal.y, _animal.z, 1.2 + 1.6 * s, 0.55, 40.0)
		"sweep":
			var tgt := _gate.lerp(_center, s)
			host.benchmark_aim(0, tgt.x, tgt.y, tgt.z, 2.9, 0.62, 60.0)
		"low":
			host.benchmark_aim(0, _gate.x, _gate.y, _gate.z, 3.14 + 0.5 * sin(s * TAU), 0.2, 26.0)
		"horizon":
			host.benchmark_aim(0, _center.x, _center.y, _center.z, 3.6 + 0.9 * s, 0.32, 200.0)
		"walk":
			_aim_walk(k * shot_s * WALK_SPEED)


func _aim_walk(meters: float) -> void:
	var at := _along(meters)
	var ahead := _animal
	if Vector2(ahead.x - at.x, ahead.z - at.z).length() < 6.0:
		ahead = _along(meters + 8.0)
	if Vector2(ahead.x - at.x, ahead.z - at.z).length() < 0.5:
		ahead = at + (_route[_route.size() - 1] - _route[0]).normalized()
	var yaw := atan2(ahead.x - at.x, ahead.z - at.z)
	host.benchmark_aim(1, at.x, at.y, at.z, yaw, 0.0, 0.0)


func _next_pass() -> void:
	_pass += 1
	if _pass >= presets.size():
		_finish()
		return
	var q := presets[_pass]
	host.set_quality(q)
	host.set_light_time(DAY_TIME)
	_t = 0.0
	_warm = warm_up_s
	_prewalk = 0.0
	_last_us = 0
	_aim(0, 0.0)
	print("BENCHMARK pass %d of %d: %s" % [_pass + 1, presets.size(), PRESET_NAMES[q]])


func step() -> void:
	if _finished:
		return
	var now_us := Time.get_ticks_usec()
	if _last_us == 0:
		_last_us = now_us
		return
	var ms := (now_us - _last_us) / 1000.0
	_last_us = now_us
	# How far the route moves: the frame's own time, or 1/60 s in the fixed
	# benchmark so the camera stands at the same place on the same frame.
	var adv := FIXED_MS if fixed else ms
	if _prewalk > 0.0:
		# Measure first-person walk entry stall separately from shots.
		if ms > _first_ms:
			_first_ms = ms
		_prewalk -= adv / 1000.0
		_aim_walk(0.0)
		if _prewalk <= 0.0:
			_aim(0, 0.0)
			_warm = warm_up_s
			_last_us = Time.get_ticks_usec()
		return
	if _warm > 0.0:
		_warm -= adv / 1000.0
		_aim(0, 0.0)
		if _warm <= 0.0 and _pass == 0 and not _prewalked:
			_prewalked = true
			_prewalk = first_person_warm_s
			_first_ms = 0.0
			_aim_walk(0.0)
			_last_us = Time.get_ticks_usec()
		return
	var shot_idx := mini(int(_t / shot_s), SHOTS.size() - 1)
	var draws := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var tris := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	var rid: RID = host_node._viewport().get_viewport_rid()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(rid)
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu()
	var z: PackedFloat64Array = host.frame_report()
	_frames.append([_pass, shot_idx, ms, draws, tris, gpu, cpu, z[1], z[2], int(z[4])])
	_t += adv / 1000.0
	if _t >= shot_s * SHOTS.size():
		_next_pass()
		return
	_aim(mini(int(_t / shot_s), SHOTS.size() - 1), fmod(_t, shot_s) / shot_s)


func _stats(rows: Array) -> Dictionary:
	if rows.is_empty():
		return {"frames": 0, "mean": 0.0, "fps": 0.0, "low1": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0, "draws": 0, "tris": 0, "gpu": 0.0, "cpu": 0.0, "sim": 0.0, "zig_draw": 0.0}
	var vals: Array[float] = []
	var sum := 0.0
	var draws := 0.0
	var tris := 0.0
	var gpu := 0.0
	var cpu := 0.0
	var zsim := 0.0
	var zdraw := 0.0
	for r: Array in rows:
		gpu += float(r[5])
		cpu += float(r[6])
		zsim += float(r[7])
		zdraw += float(r[8])
		var m := float(r[2])
		vals.append(m)
		sum += m
		draws += float(r[3])
		tris += float(r[4])
	vals.sort()
	var n := vals.size()
	var mean := sum / float(n)
	var p99: float = vals[mini(n - 1, int(float(n) * 0.99))]
	var worst := vals.slice(int(float(n) * 0.99))
	var wsum := 0.0
	for w: float in worst:
		wsum += w
	var low1 := float(worst.size()) * 1000.0 / maxf(wsum, 0.001)
	return {
		"frames": n,
		"mean": mean,
		"fps": 1000.0 / maxf(mean, 0.001),
		"low1": low1,
		"p50": vals[n / 2],
		"p95": vals[mini(n - 1, int(float(n) * 0.95))],
		"p99": p99,
		"max": vals[n - 1],
		"draws": roundi(draws / float(n)),
		"tris": roundi(tris / float(n) / 1000.0),
		"gpu": gpu / float(n),
		"cpu": cpu / float(n),
		"sim": zsim / float(n),
		"zig_draw": zdraw / float(n),
	}


func _line(label: String, rows: Array) -> String:
	var s := _stats(rows)
	return "  %-10s %6.1f fps  1%%low %5.1f  mean %5.1f ms  median %5.1f  p95 %5.1f  p99 %5.1f  max %6.1f  draw CPU %5.2f GPU %5.2f ms  Zig sim %5.2f draw %5.2f ms  draws %4d  tris %4dk  (%d frames)\n" % [
		label, s.fps, s.low1, s.mean, s.p50, s.p95, s.p99, s.max, s.cpu, s.gpu, s.sim, s.zig_draw, s.draws, s.tris, s.frames]


func _finish() -> void:
	_finished = true
	var vp_size: Vector2 = host_node._viewport().get_visible_rect().size
	var t := "Dinosaur Park 0.5.0 benchmark, %s\n" % Time.get_datetime_string_from_system(false, true)
	t += "CPU: %s (%d threads)\n" % [OS.get_processor_name(), OS.get_processor_count()]
	t += "GPU: %s, %s, %s\n" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_api_version()]
	t += "Window: %dx%d (vsync off, quick=%s)\n" % [int(vp_size.x), int(vp_size.y), str(quick)]
	t += "First time into first person (outside shots): slowest frame %.1f ms\n" % _first_ms
	t += "Route: %s, %s, %.2f s a shot, %.2f s warm-up\n" % [
		route_file if route_file != "" else "from the park", "fixed 1/60 s a frame" if fixed else "real time", shot_s, warm_up_s]
	var z: PackedFloat64Array = host.frame_report()
	var state := "tick=%d guests=%d dinosaurs=%d" % [int(z[5]), int(z[8]), int(z[9])]
	t += "End state: %s\n" % state
	for p in presets.size():
		var rows: Array = _frames.filter(func(r: Array) -> bool: return r[0] == p)
		t += "\n%s\n" % PRESET_NAMES[presets[p]]
		t += _line("all", rows)
		var walk_i := SHOTS.find("walk")
		t += _line("first five", rows.filter(func(r: Array) -> bool: return r[1] != walk_i))
		for i in SHOTS.size():
			t += _line(SHOTS[i], rows.filter(func(r: Array) -> bool: return r[1] == i))
	var dir := "user://benchmarks"
	var base := "%s/%s" % [dir, _started_at]
	if out_dir != "":
		dir = out_dir
		base = out_dir + "/report"
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(base + ".txt", FileAccess.WRITE)
	if f != null:
		f.store_string(t)
		f.close()
	var csv := FileAccess.open(base + ".csv", FileAccess.WRITE)
	if csv != null:
		csv.store_line("preset,shot,ms,draws,tris,gpu_ms,cpu_ms,zig_sim_ms,zig_draw_ms,ticks")
		for r: Array in _frames:
			csv.store_line("%s,%s,%.3f,%d,%d,%.3f,%.3f,%.3f,%.3f,%d" % [PRESET_NAMES[presets[r[0]]], SHOTS[r[1]], float(r[2]), int(r[3]), int(r[4]),
				float(r[5]), float(r[6]), float(r[7]), float(r[8]), int(r[9])])
		csv.close()
	var rf := FileAccess.open((dir + "/route.json") if out_dir != "" else (base + ".route.json"), FileAccess.WRITE)
	if rf != null:
		rf.store_string(JSON.stringify(_route_doc, "\t") + "\n")
		rf.close()
	print(t)
	print("BENCH_STATE %s" % state)
	print("M4_BENCH_PASS presets=%d frames=%d first_person_entry_ms=%.1f report=%s.txt" % [presets.size(), _frames.size(), _first_ms, base])
	host_node.get_tree().quit(0)
