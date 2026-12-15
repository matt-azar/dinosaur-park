class_name Benchmark
extends Node
## The frame-rate benchmark (2026-12-12): a fixed scene and camera path through
## the showcase park, with frame times written to a file. The targets are in
## CLAUDE.md: 60 fps the goal on a mid-range PC (`dellpc`), mainly in first
## person, and at least 30 fps on Low on the old laptop (`mjapc`, i7-10510U,
## Intel UHD).
##
##   ./play --benchmark          the current graphics preset
##   ./play --benchmark=all      Low, Medium, High and Ultra in turn (about 5 minutes)
##   ./play --benchmark=2        one preset by number (0 Low .. 3 Ultra)
##
## The park is the showcase (`SaveSystem.read_showcase`), not a save of the
## player's, so every run sees the same scene. Vsync and any frame cap are off
## while it runs so the numbers are what the machine can do, not the screen's
## refresh rate. The player's settings are put back afterward. Results go to
## user://benchmarks/ (on Linux ~/.local/share/godot/app_userdata/Dinosaur Park/benchmarks/):
## a .txt summary, a .csv with every frame and a picture from the middle of each shot.
## The game quits when it is done.

## Seconds the park runs before measuring starts, after each preset change too.
const WARM_UP := 4.0
## The camera path: one shot after another, each `SHOT` seconds.
const SHOT := 12.0
## "walk" (2026-12-13, workstream E) is the owner in first person, the view
## Matt's frame-rate targets are mainly for: from the gate along the guest
## paths toward the dinosaur of the exhibit shot, looking at it. It comes last, so the first
## five are the same shots as before it, and "first five" in the report is the
## figure to compare with earlier runs.
const SHOTS: Array[String] = ["overview", "exhibit", "sweep", "low", "horizon", "walk"]
## Meters a second the owner walks in the walk shot (ours: a brisk walk).
const WALK_SPEED := 3.0
## Seconds in first person at the walk's start after the first pass's warm-up
## (then as long again over the park): the first time into walk mode costs a
## slow frame (seconds in software rendering, the next time not), reported
## apart and kept out of the shots.
const FIRST_PERSON_WARM := 2.0
## Late morning (0..1 is 06:00 to 22:00) at the start of each pass.
const DAY_TIME := 0.3
## Guests in the park before measuring starts. The showcase was saved at dawn
## with only a few, and the morning crowd kept arriving through the run, so the
## later presets were measured with several times the guests of the first
## (2026-12-12 on the laptop: Low about 50, Ultra 350). Topped up to this at the
## start of each pass, so every preset draws and thinks about the same crowd.
const GUESTS := 350

var main: Node3D
var rig: CameraRig
var presets: Array[int] = []
var _pass := -1
var _t := 0.0
var _warm := 0.0
var _frames: Array = []        # rows [pass, shot, ms, draws, tris]
var _last_us := 0
var _old_settings := {}
var _old_preset := 0
var _old_vsync := -1
var _old_max_fps := 0
var _center := Vector3.ZERO
var _gate := Vector3.ZERO
var _animal := Vector3.ZERO
var _animal_d: Dinosaur = null   # followed in the exhibit shot (it stays in its exhibit)
var _route := PackedVector3Array()   # the walk shot: from the gate along the paths toward `_animal`
var _walk_at := Vector3.ZERO  # where the walk shot looks: that dinosaur where it was at the start
var _prewalk := 0.0          # seconds left in first person before the first pass's warm-up
var _first_ms := 0.0         # the slowest frame of the first time into first person
var _walked := false         # the last frame was aimed in first person
var _prewalked := false
var _started_at := ""
var _shot_saved := -1
var _skip := false   # the frame after a picture is saved is not counted (reading the picture back stalls it)
var _glide := false  # the frame after a preset change still has the glide speck in view
var _guests: Array[int] = []   # guests in the park as each pass started measuring
var _costs: Array = []         # each pass's cost lines by system (Sim.cost_lines)


func setup(main_node: Node3D, camera: CameraRig, arg: String) -> void:
	main = main_node
	rig = camera
	if arg == "all":
		presets = [0, 1, 2, 3]
	elif arg.is_valid_int() and "--benchmark=%s" % arg in OS.get_cmdline_user_args():
		presets = [clampi(int(arg), 0, Settings.PRESETS.size() - 1)]
	else:
		presets = [Settings.preset if Settings.preset < Settings.PRESETS.size() else -1]
	for k: String in Settings.KEYS:
		_old_settings[k] = Settings.get(k)
	_old_preset = Settings.preset
	_started_at = Time.get_datetime_string_from_system().replace(":", "-")


func _ready() -> void:
	process_priority = 1000   # after everything else in the frame
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if DisplayServer.get_name() != "headless":
		_old_vsync = DisplayServer.window_get_vsync_mode()
	_old_max_fps = Engine.max_fps


func _process(_delta: float) -> void:
	if Loading.busy:
		_last_us = 0
		return   # the loading screen is still up (main does not process before the park is built)
	if _glide:
		# Last frame drew the compile specks (glide, livestock, fish).
		_glide = false
		Flight.stow_after_compile()
		Livestock.stow_after_compile()
		ShaderWarm.stow_fish()
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0 if _last_us > 0 else 0.0
	_last_us = now
	if _pass < 0:
		_places()
		_next_pass()
		return
	if _prewalk > 0.0:
		# The first time into first person, kept out of the figures (`_first_ms`).
		if _walked:
			_first_ms = maxf(_first_ms, ms)
		_walked = true
		_prewalk -= ms / 1000.0
		_walk(0.0)
		return
	if _walked:
		_first_ms = maxf(_first_ms, ms)   # the frame that drew the last of it
		_walked = false
	if _warm > 0.0:
		_warm -= ms / 1000.0
		_aim(0, 0.0)
		if _warm <= 0.0 and _pass == 0 and not _prewalked:
			# Once the first warm-up has drawn the park, into first person
			# (`_first_ms`), then back to the overview to settle again.
			_prewalked = true
			_prewalk = FIRST_PERSON_WARM
			_warm = FIRST_PERSON_WARM
			return
		if _warm <= 0.0:
			_guests.append(Game.visitors.size())
			Sim.cost_reset()   # the pass's costs by system start here
		return
	var shot := mini(int(_t / SHOT), SHOTS.size() - 1)
	if _skip:
		_skip = false
		_aim(shot, fmod(_t, SHOT) / SHOT)
		return
	_frames.append([_pass, shot, ms,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu(),
		RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())])
	_t += ms / 1000.0
	if _t >= SHOT * SHOTS.size():
		_next_pass()
		return
	shot = mini(int(_t / SHOT), SHOTS.size() - 1)
	_aim(shot, fmod(_t, SHOT) / SHOT)
	if _pass == 0 and shot > _shot_saved and fmod(_t, SHOT) > SHOT * 0.5 and DisplayServer.get_name() != "headless":
		# A picture from the middle of each shot of the first pass, beside the results.
		_shot_saved = shot
		_skip = true
		DirAccess.make_dir_recursive_absolute("user://benchmarks")
		get_viewport().get_texture().get_image().save_jpg("user://benchmarks/%s-%s.jpg" % [_started_at, SHOTS[shot]], 0.85)


func _next_pass() -> void:
	if _pass >= 0:
		_costs.append(Sim.cost_lines())   # the pass that just ended
	else:
		Sim.measure(true)   # time every system, old code too (scripts/sim.gd)
	_pass += 1
	if _pass >= presets.size():
		_finish()
		return
	if presets[_pass] >= 0:
		Settings.apply_preset(presets[_pass])
		# Low turns shadows off, which is a shader variant of its own. Compile
		# the glide, the livestock and the fish now, during the warm-up, not
		# the first time one of them is actually on screen.
		Flight.present_for_compile(main)
		Livestock.present_for_compile(main)
		ShaderWarm.present_fish(main)
		_glide = true
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_t = 0.0
	_warm = WARM_UP
	Game.day_time = DAY_TIME   # the same light every pass (the showcase was saved at dawn)
	if main.has_method("seed_guests"):
		main.seed_guests(GUESTS)
	print("BENCHMARK pass %d of %d: %s" % [_pass + 1, presets.size(), _preset_name(presets[_pass])])


## Fixed places in the park: the middle of what is built, the main gate and the living dinosaur nearest the gate.
func _places() -> void:
	var sum := Vector3.ZERO
	var count := 0
	for b: Building in Game.buildings:
		sum += b.center()
		count += 1
	_center = sum / count if count > 0 else Game.map.cell_center(Vector2i(Game.map.n / 2, Game.map.n / 2))
	_gate = Game.map.cell_center(Game.map.entrance_cell) if Game.map.entrance_cell != ParkMap.NO_CELL else _center
	var best := INF
	_animal = _center
	for d: Dinosaur in Game.dinosaurs:
		if d.dead:
			continue
		var dist := d.global_position.distance_to(_gate)
		if dist < best:
			best = dist
			_animal = d.global_position
			_animal_d = d
	_walk_at = _animal
	_route = _walk_route(Game.map)


## The walk shot's way: guest path cells from the gate to the one nearest the
## exhibit shot's dinosaur (a straight line if the paths do not join them).
func _walk_route(map: ParkMap) -> PackedVector3Array:
	var route := PackedVector3Array()
	var from := map.world_to_cell(_gate)
	var near := map.world_to_cell(_animal)
	var to := ParkMap.NO_CELL
	var best := 1 << 30
	for dz in range(-20, 21):
		for dx in range(-20, 21):
			var o := near + Vector2i(dx, dz)
			if dx * dx + dz * dz < best and map.is_visitor_cell(o):
				best = dx * dx + dz * dz
				to = o
	if to != ParkMap.NO_CELL and map.visitor_graph.has_point(map.idx_v(from)) and map.visitor_graph.has_point(map.idx_v(to)):
		for id in map.visitor_graph.get_id_path(map.idx_v(from), map.idx_v(to)):
			route.append(map.cell_center(map.cell_of(id)))
	if route.size() < 2:
		route = PackedVector3Array([_gate, _gate.lerp(_animal, 0.8)])
	return route


## The point `meters` along the walk shot's route (its end if the route is shorter).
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


## Puts the camera on the path: shot `i`, `k` of the way through it (0..1).
func _aim(i: int, k: float) -> void:
	var s := smoothstep(0.0, 1.0, k)
	if SHOTS[i] == "walk":
		_walk(k * SHOT * WALK_SPEED)
		return
	if rig.walking():
		rig._set_mode("orbit")
	match SHOTS[i]:
		"overview":   # high over the park, turning slowly
			_view(_center, 0.3 + 0.8 * s, 0.95, 150.0)
		"exhibit":    # round an animal, close
			if is_instance_valid(_animal_d) and not _animal_d.dead:
				_animal = _animal_d.global_position
			_view(_animal, 1.2 + 1.6 * s, 0.55, 40.0)
		"sweep":      # from the gate across the park
			_view(_gate.lerp(_center, s), 2.9, 0.62, 60.0)
		"low":        # low over the guests by the gate, looking across the park (the most drawn)
			_view(_gate, 3.14 + 0.5 * sin(s * TAU), 0.2, 26.0)
		"horizon":    # far out, toward the rest of the island
			_view(_center, 3.6 + 0.9 * s, 0.32, 200.0)


## The owner `meters` along the route in first person, looking where the
## exhibit shot's dinosaur was at the start (what a visitor on foot looks at;
## a fixed point, so runs see the same view; along the way ahead once he is
## within 6 m of it).
func _walk(meters: float) -> void:
	if rig.player == null:
		return
	if rig.mode != "first":
		rig._set_mode("first")
	var map := Game.map
	var at := _along(meters)
	var ahead := _walk_at
	if Vector2(ahead.x - at.x, ahead.z - at.z).length() < 6.0:
		ahead = _along(meters + 8.0)
	if Vector2(ahead.x - at.x, ahead.z - at.z).length() < 0.5:
		ahead = at + (_route[_route.size() - 1] - _route[0]).normalized()
	rig.player.position = Vector3(at.x, map.ground_y(at.x, at.z), at.z)
	var yaw := atan2(at.x - ahead.x, at.z - ahead.z)
	rig.yaw = yaw
	rig._want_yaw = yaw
	rig.player.heading = yaw + PI


func _view(target: Vector3, yaw: float, pitch: float, dist: float) -> void:
	rig.target = Vector3(target.x, Game.map.ground_y(target.x, target.z), target.z)
	rig.set_view(yaw, pitch, dist)


func _preset_name(p: int) -> String:
	return Settings.PRESET_NAMES[p] if p >= 0 else "Custom"


func _finish() -> void:
	set_process(false)
	Sim.measure(false)
	var dir := "user://benchmarks"
	DirAccess.make_dir_recursive_absolute(dir)
	var base := "%s/%s" % [dir, _started_at]
	var text := _report()
	var f := FileAccess.open(base + ".txt", FileAccess.WRITE)
	f.store_string(text)
	f.close()
	var csv := FileAccess.open(base + ".csv", FileAccess.WRITE)
	csv.store_line("preset,shot,frame_ms,draw_calls,triangles")
	for r: Array in _frames:
		csv.store_line("%s,%s,%.3f,%d,%d" % [_preset_name(presets[r[0]]), SHOTS[r[1]], r[2], r[3], r[4]])
	csv.close()
	print(text)
	print("BENCHMARK written to %s.txt and .csv" % ProjectSettings.globalize_path(base))
	# Put the player's own settings back.
	for k: String in _old_settings:
		Settings.set(k, _old_settings[k])
	Settings.preset = _old_preset
	Settings._save()
	if _old_vsync >= 0:
		DisplayServer.window_set_vsync_mode(_old_vsync)
	Engine.max_fps = _old_max_fps
	get_tree().quit()


## Frame-time figures for some rows: mean, the 50th, 95th and 99th percentiles,
## the worst, and fps from the mean and from the slowest 1% of frames.
static func stats(ms: Array) -> Dictionary:
	if ms.is_empty():
		return {}
	var sorted := ms.duplicate()
	sorted.sort()
	var total := 0.0
	for v: float in sorted:
		total += v
	var n := sorted.size()
	var worst := sorted.slice(maxi(0, n - maxi(1, n / 100)))
	var worst_total := 0.0
	for v: float in worst:
		worst_total += v
	return {
		"frames": n,
		"mean": total / n,
		"p50": sorted[n / 2],
		"p95": sorted[mini(n - 1, int(n * 0.95))],
		"p99": sorted[mini(n - 1, int(n * 0.99))],
		"max": sorted[n - 1],
		"fps": 1000.0 * n / total,
		"low1": 1000.0 * worst.size() / worst_total,
	}


func _line(label: String, rows: Array) -> String:
	var ms: Array = rows.map(func(r: Array) -> float: return r[2])
	var s := stats(ms)
	if s.is_empty():
		return "%-10s no frames\n" % label
	var draws := 0.0
	var tris := 0.0
	var rcpu := 0.0
	var rgpu := 0.0
	for r: Array in rows:
		draws += r[3]
		tris += r[4]
		rcpu += r[5]
		rgpu += r[6]
	return "%-10s %6.1f fps  1%% low %5.1f  mean %6.2f ms  p50 %6.2f  p95 %6.2f  p99 %6.2f  max %6.1f  draw CPU %5.2f GPU %5.2f ms  draws %4d  tris %5dk  (%d frames)\n" % [
		label, s.fps, s.low1, s.mean, s.p50, s.p95, s.p99, s.max, rcpu / rows.size(), rgpu / rows.size(),
		roundi(draws / rows.size()), roundi(tris / rows.size() / 1000.0), s.frames]


func _report() -> String:
	var t := "Dinosaur Park benchmark, %s\n" % Time.get_datetime_string_from_system(false, true)
	t += "CPU: %s (%d threads)\n" % [OS.get_processor_name(), OS.get_processor_count()]
	t += "GPU: %s, %s, %s\n" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
		RenderingServer.get_video_adapter_api_version()]
	t += "OS: %s. Window %s, screen %s, UI scale %s\n" % [OS.get_name(),
		str(get_viewport().get_visible_rect().size), str(DisplayServer.screen_get_size()), str(Settings.get("ui_scale"))]
	t += "Park: the showcase, %d cells, %d dinosaurs, guests topped up to %d at the start of each pass. Vsync off.\n" % [
		Game.map.n, Game.dinosaurs.size(), GUESTS]
	t += "Each preset: %d s warm-up, then %s, %d s each.\n" % [int(WARM_UP), ", ".join(SHOTS), int(SHOT)]
	t += "The first time into first person (before the first pass, not in the figures): slowest frame %.0f ms.\n" % _first_ms
	for p in presets.size():
		var rows: Array = _frames.filter(func(r: Array) -> bool: return r[0] == p)
		t += "\n%s (%d guests)\n" % [_preset_name(presets[p]), _guests[p] if p < _guests.size() else Game.visitors.size()]
		t += _line("all", rows)
		var walk := SHOTS.find("walk")
		t += _line("first five", rows.filter(func(r: Array) -> bool: return r[1] != walk))
		for i in SHOTS.size():
			t += _line(SHOTS[i], rows.filter(func(r: Array) -> bool: return r[1] == i))
		if p < _costs.size():
			# Where the frame goes on the CPU, by system (Sim's timers: they add up to the
			# mean frame). "engine" is the engine's own work and, on screen, the drawing.
			t += "  The frame by system, ms:\n"
			for line: String in _costs[p]:
				t += "    %s\n" % line.trim_prefix("COST ")
	return t
