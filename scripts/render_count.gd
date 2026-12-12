class_name RenderCount
extends Node
## Counts what the picture costs, kind by kind (`--rendercount`, 2026-12-12, the
## performance pass's workstream E): draw calls and triangles of the terrain,
## the water, fences, trees near and far, rocks, clutter, buildings, guests,
## animals and the rest, from the benchmark's five camera shots on the park
## that is loaded (the showcase with `--load=showcase` or `--benchmark`'s park).
##
##   xvfb-run ... godot --path . --rendering-driver opengl3 --resolution 1600x900 -- --rendercount [--load=SLOT] [--preset=N] [--rcout=CSV] [--rcshots=DIR] [--rcshot=NAME] [--rcquick] [--nohud]
##
## A kind is counted by taking it out of the picture (its instances' layers set
## to 0, so neither the camera nor the sun's shadow pass draws it) and reading
## the renderer's totals two frames later: what is missing is that kind's cost,
## shadow pass included. The simulation stands still while it counts, so every
## kind is read from the same moment. It needs a real renderer (software
## rendering will do, the counts are the same): headless it prints nothing.
##
## Lines: `RCOUNT <shot> <kind> draws=<n> tris=<n>k objects=<n>`, the whole
## picture as kind `all`, the shadow pass by itself as `(shadow pass)`. With
## `--rcout=PATH` the same goes to a CSV, and with `--rcshots=DIR` a picture of
## each shot is saved there (the same moment every run, so before and after
## can be laid side by side). `--rcshot=NAME` counts that shot alone and
## `--rcquick` only the whole picture and the shadow pass of each (half a
## minute, for a look at a change). With `--rctime[=FRAMES]` (on a real
## graphics card) each reading is also timed over that many frames (60) with
## vsync off: `RTIME <shot> <kind> gpu=<ms> draw_cpu=<ms> frame=<ms>` is what
## taking the kind out saved, so what it costs, and kind `all` is the whole
## frame. A reading wanders by a few tenths of a millisecond: the whole
## picture is read twice a shot to show by how much. Also `RMODEL` lines: the triangles and surfaces
## of each building type's model and each dinosaur's, by itself.

## Frames a change is given before the totals are read.
const SETTLE := 2
## Frames after the camera moves: chunks near it are made, and the fences near
## it start to cast shadows (ParkVisuals looks every tenth frame).
const SETTLE_CAMERA := 14
## Frames the park runs before counting starts (chunks built, guests walking).
const WARM := 12

var main: Node3D
var rig: CameraRig
var out_path := ""
var shots_dir := ""         # --rcshots=DIR: a picture of each shot, for before and after
var _bench: Benchmark
var _kinds: Array = []      # [label, Array of Node]
var _rows: Array = []       # [shot, kind, draws, tris, objects]
var _wait := WARM
var _shot := -1
var _step := -1             # -1 the whole picture, then one kind a step, last the shadow pass
var _all := [0, 0, 0]
var _saved := {}            # VisualInstance3D -> its layers, while a kind is out
var _sun_shadows := true
var _speed := 1.0
var _sorted := false
var _only := ""             # --rcshot=NAME: that shot alone
var _quick := false         # --rcquick: the whole picture of each shot and no kinds
var _time_frames := 0       # --rctime[=N]: frames each reading is timed over (0: counts only)
var _acc := [0.0, 0.0]      # GPU and drawing CPU milliseconds summed over the frames so far
var _acc_n := 0
var _t0 := 0
var _timed := [0.0, 0.0, 0.0]      # the last reading: GPU, drawing CPU and whole frame, ms
var _timed_all := [0.0, 0.0, 0.0]
var _trows: Array = []      # [shot, kind, gpu, cpu, frame]


func setup(main_node: Node3D, camera: CameraRig, args: Dictionary) -> RenderCount:
	main = main_node
	rig = camera
	out_path = String(args.get("rcout", ""))
	shots_dir = String(args.get("rcshots", ""))
	_only = String(args.get("rcshot", ""))
	_quick = args.has("rcquick")
	if args.has("rctime"):
		_time_frames = maxi(10, int(args["rctime"])) if String(args["rctime"]).is_valid_int() else 60
	return self


func _ready() -> void:
	process_priority = 1000   # after everything else in the frame


func _process(_delta: float) -> void:
	if Loading.busy or DisplayServer.get_name() == "headless":
		if DisplayServer.get_name() == "headless":
			print("RCOUNT needs a renderer (run under xvfb with --rendering-driver opengl3)")
			get_tree().quit()
		return
	if _bench == null:
		_bench = Benchmark.new()
		_bench.setup(main, rig, "")
		Game.day_time = Benchmark.DAY_TIME
		if _time_frames > 0:
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			Engine.max_fps = 0
		if main.has_method("seed_guests"):
			main.seed_guests(Benchmark.GUESTS)
		return
	_wait -= 1
	if _wait > 0:
		return
	if _shot < 0:
		_bench._places()
		_models()
		_speed = Game.speed
		Game.speed = 0.0   # every kind is counted at the same moment
		_next_shot()
		return
	if not _sorted:
		# Sorted once the camera has settled: buildings change level with it.
		_sorted = true
		_kinds = [] if _quick else _sort()
		print("RCOUNT %-9s buildings near %d, mid %d, far %d, out %d" % ([Benchmark.SHOTS[_shot]] + Array(main.visuals.buildings.counts())))
		print("RCOUNT %-9s staff on foot drawn together %d" % [Benchmark.SHOTS[_shot], main.visuals.people.count()])
		print("RCOUNT %-9s fence chunks piece by piece %d of %d, pieces whole %d, distant %d" % ([Benchmark.SHOTS[_shot]] + Array(main.visuals.fence_counts())))
	if _time_frames > 0 and not _measured():
		return
	var now := _read()
	if _step < 0:
		_all = now
		_note("all", now)
		_timed_all = _timed.duplicate()
		_note_time("all", _timed)
		if shots_dir != "":
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shots_dir, Benchmark.SHOTS[_shot]])
	elif _step <= _kinds.size():
		_put_back()
		var label: String = "(shadow pass)" if _step >= _kinds.size() else String(_kinds[_step][0])
		if _note(label, [_all[0] - now[0], _all[1] - now[1], _all[2] - now[2]]):
			_note_time(label, [_timed_all[0] - _timed[0], _timed_all[1] - _timed[1], _timed_all[2] - _timed[2]])
	_step += 1
	if _step == _kinds.size() + 1:
		_wait = SETTLE   # the whole picture once more: it must be what it was
		return
	if _step > _kinds.size() + 1:
		_note_time("all (again)", _timed)
		if now[0] != _all[0] or absi(now[1] - _all[1]) > 2000:
			print("RCOUNT %-9s drifted while counting: draws %d > %d, tris %dk > %dk" % [Benchmark.SHOTS[_shot], _all[0], now[0], _all[1] / 1000, now[1] / 1000])
		_next_shot()
		return
	if _step == _kinds.size():
		_sun_shadows = main.sun.shadow_enabled
		main.sun.shadow_enabled = false
	else:
		_take_out(_kinds[_step][1])
	_wait = SETTLE


## Times this frame into the reading under way. True once the reading is whole
## (`_timed`); the frame it started on is not counted.
func _measured() -> bool:
	var vp := get_viewport().get_viewport_rid()
	if _acc_n == 0:
		_t0 = Time.get_ticks_usec()
		_acc = [0.0, 0.0]
		_acc_n = 1
		return false
	_acc[0] += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	_acc[1] += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
	_acc_n += 1
	if _acc_n <= _time_frames:
		return false
	var n := float(_acc_n - 1)
	_timed = [_acc[0] / n, _acc[1] / n, (Time.get_ticks_usec() - _t0) / 1000.0 / n]
	_acc_n = 0
	return true


func _note_time(kind: String, v: Array) -> void:
	if _time_frames <= 0:
		return
	_trows.append([Benchmark.SHOTS[_shot], kind, v[0], v[1], v[2]])
	print("RTIME  %-9s %-24s gpu=%-7.2f draw_cpu=%-7.2f frame=%.2f" % [Benchmark.SHOTS[_shot], kind, v[0], v[1], v[2]])


func _read() -> Array:
	return [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)]


## False for a kind that draws nothing in this shot (no line).
func _note(kind: String, v: Array) -> bool:
	if kind != "all" and v[0] == 0 and v[1] == 0:
		return false
	_rows.append([Benchmark.SHOTS[_shot], kind, v[0], v[1], v[2]])
	print("RCOUNT %-9s %-24s draws=%-5d tris=%-6s objects=%d" % [Benchmark.SHOTS[_shot], kind, v[0], "%dk" % roundi(v[1] / 1000.0), v[2]])
	return true


func _next_shot() -> void:
	_shot += 1
	while _only != "" and _shot < Benchmark.SHOTS.size() and Benchmark.SHOTS[_shot] != _only:
		_shot += 1
	if _shot >= Benchmark.SHOTS.size():
		_finish()
		return
	_bench._aim(_shot, 0.5)
	_sorted = false
	_step = -1
	_wait = SETTLE_CAMERA


func _take_out(nodes: Array) -> void:
	_saved.clear()
	for n: Variant in nodes:   # (a commuter may have gone home since the kinds were sorted)
		if is_instance_valid(n):
			_hide(n as Node)


func _hide(n: Node) -> void:
	if n is VisualInstance3D:
		_saved[n] = (n as VisualInstance3D).layers
		(n as VisualInstance3D).layers = 0
	for c in n.get_children():
		_hide(c)


func _put_back() -> void:
	if _step >= _kinds.size():
		main.sun.shadow_enabled = _sun_shadows
	for n: Variant in _saved:
		if is_instance_valid(n):
			(n as VisualInstance3D).layers = _saved[n]
	_saved.clear()


## What a node is called in the table: its script's class, else its name.
static func _label(n: Node) -> String:
	var s: Script = n.get_script()
	var name := String(s.get_global_name()) if s != null else ""
	return name if name != "" else String(n.name)


## Every drawn thing under `main`, sorted into kinds.
func _sort() -> Array:
	var kinds := {}
	var add := func(label: String, n: Node) -> void:
		if not kinds.has(label):
			kinds[label] = []
		kinds[label].append(n)
	for n in main.get_children():
		if n == main.sky_dome:
			add.call("sky", n)
		elif n is Terrain:
			add.call("terrain", n)
		elif n is ParkVisuals:
			var v := n as ParkVisuals
			for m: Node in v._fence_chunks.values():
				add.call("fences plain parts", m)
			for m: Node in v._fence_far.values():
				add.call("fences far", m)
			for m: Node in v._fence_pieces:
				add.call("fences near", m)
			for m: Node in v._tree_chunks.values():
				add.call("trees near", m)
			for m: Node in v._far_chunks.values():
				add.call("trees far", m)
			for m: Node in v._rock_chunks.values():
				add.call("rocks", m)
			for m in v.buildings.get_children():
				add.call("buildings mid" if (m as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else "buildings far", m)
			add.call("staff on foot", v.people)
			for m in v.get_children():
				if m == v.buildings or m == v.people:
					continue
				if not (v._fence_chunks.values().has(m) or v._fence_far.values().has(m) or v._fence_pieces.has(m) or v._tree_chunks.values().has(m)
						or v._far_chunks.values().has(m) or v._rock_chunks.values().has(m)):
					add.call("scenery (other)", m)
		elif n == Game.entities:
			for e in n.get_children():
				if e is Building:
					# The model by itself, and whatever else stands in the building (its server, a tunnel, a balloon).
					for c in e.get_children():
						add.call("buildings" if c == e.get_child(0) else "building extras", c)
				elif e is Dinosaur:
					add.call("dinosaurs", e)
				else:
					add.call(_label(e), e)
		elif n is VisitorRenderer:
			add.call("guests", n)
		elif n is MeshInstance3D and (n as MeshInstance3D).mesh is PlaneMesh:
			add.call("water", n)
		elif n is Light3D:
			pass   # counted as the shadow pass
		elif n is Node3D or n.get_child_count() > 0:
			add.call(_label(n), n)
	var out: Array = []
	for label: String in kinds:
		if _draws_something(kinds[label]):
			out.append([label, kinds[label]])
	return out


func _draws_something(nodes: Array) -> bool:
	for n: Node in nodes:
		if n is VisualInstance3D:
			return true
		if _draws_something(n.get_children()):
			return true
	return false


## The models by themselves: triangles at full detail and surfaces (one draw
## call each), for every building type in the park and every species.
func _models() -> void:
	var seen := {}
	for b: Building in Game.buildings:
		var key := b.type
		if not seen.has(key):
			seen[key] = [0, _mesh_cost(b.get_child(0))]
		seen[key][0] += 1
	var keys := seen.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return seen[a][0] * seen[a][1][0] > seen[b][0] * seen[b][1][0])
	for key: String in keys:
		var c: Array = seen[key][1]
		print("RMODEL building %-18s x%-3d tris=%-6d surfaces=%d  total=%dk" % [key, seen[key][0], c[0], c[1], roundi(seen[key][0] * c[0] / 1000.0)])
	seen.clear()
	for d: Dinosaur in Game.dinosaurs:
		if not seen.has(d.species):
			seen[d.species] = [0, _mesh_cost(d)]
		seen[d.species][0] += 1
	for key: String in seen:
		var c: Array = seen[key][1]
		print("RMODEL dinosaur %-18s x%-3d tris=%-6d surfaces=%d  total=%dk" % [key, seen[key][0], c[0], c[1], roundi(seen[key][0] * c[0] / 1000.0)])


## [triangles, surfaces] of every mesh under `n`.
static func _mesh_cost(n: Node) -> Array:
	var tris := 0
	var surfaces := 0
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var mesh := (n as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			surfaces += 1
			var arrays := mesh.surface_get_arrays(s)
			var index = arrays[Mesh.ARRAY_INDEX]
			tris += (index.size() if index != null else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	for c in n.get_children():
		var sub := _mesh_cost(c)
		tris += sub[0]
		surfaces += sub[1]
	return [tris, surfaces]


func _finish() -> void:
	set_process(false)
	Game.speed = _speed
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_line("shot,kind,draw_calls,triangles,objects")
		for r: Array in _rows:
			f.store_line("%s,%s,%d,%d,%d" % r)
		f.close()
		print("RCOUNT written to ", out_path)
		if _time_frames > 0:
			var t := FileAccess.open(out_path.get_basename() + "-time.csv", FileAccess.WRITE)
			t.store_line("shot,kind,gpu_ms,draw_cpu_ms,frame_ms")
			for r: Array in _trows:
				t.store_line("%s,%s,%.3f,%.3f,%.3f" % r)
			t.close()
	print("RCOUNT done preset=%s guests=%d dinosaurs=%d buildings=%d" % [Settings.PRESET_NAMES[mini(Settings.preset, Settings.PRESET_NAMES.size() - 1)],
		Game.visitors.size(), Game.dinosaurs.size(), Game.buildings.size()])
	get_tree().quit()
