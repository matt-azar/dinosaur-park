extends RefCounted
## The console's frame figures for the Godot frontend (item-172, Matt 2026-12-20).
##
## At start: `[system]` and `[graphics]` (again whenever the preset, view or
## window size changes). Every 10 s in a park: `[frames]` (fps, 1% low,
## longest, hitches) and `[cost]` (where the frame goes: the Zig game's
## input, simulation and drawing, this script feeding Godot, Godot's render
## CPU and the GPU, then what bounds the frame, draws, triangles, memory).
## A frame much longer than usual prints `[hitch]` with its slowest parts,
## once per cause every 10 s; the rest are counted in `[frames]`.
## The park's notices, refused commands and rebuilds come from the Zig side
## (src/presentation/dev_console.zig). PARK_CONSOLE=0 turns this off.
##
## In a host built with Tracy (`./play --tracy`, docs/profiling.md) it also
## marks this script's part of the frame and Godot's drawing as zones and
## graphs Godot's render CPU, GPU, draws and triangles, console or not.

const REPORT_S := 10.0
const FIRST_REPORT_S := 3.0
## A hitch is a frame over both this and HITCH_FACTOR times the average.
const HITCH_MIN_MS := 50.0
const HITCH_FACTOR := 2.5
const STALL_MS := 500.0

var host: Object
var enabled := true
var vp_rid: RID
var _viewport: Viewport
var gpu_timer := false
## The host library was built with Tracy zones.
var tracing := false

# This frame, filled in as it runs.
var _frame_start_us := 0
var _lap_us := 0
var _laps := {}
var _zig: PackedFloat64Array = PackedFloat64Array()
var _process_ms := 0.0

# The interval being summed.
var _since := 0.0
var _next_report := FIRST_REPORT_S
var _walls: PackedFloat32Array = PackedFloat32Array()
var _sum := {}
var _ticks := 0.0
var _hitches := {}
var _hitch_count := 0
var _hitch_printed := {}
var _avg_ms := 33.0
## Frames measured since the park opened (or the view last changed).
var _measured := 0
var _skip := 3

var _label := ""
var _size := Vector2i.ZERO
var _label_check := 0.0


func _init(p_host: Object, viewport: Viewport) -> void:
	host = p_host
	_viewport = viewport
	enabled = OS.get_environment("PARK_CONSOLE") != "0"
	vp_rid = viewport.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	tracing = host.trace_enabled() == 1
	if tracing:
		RenderingServer.frame_pre_draw.connect(_trace_begin.bind("Godot render"))
		RenderingServer.frame_post_draw.connect(_trace_end)
		print("[tracy] Tracy zones on: open the Tracy 0.14.1 profiler and connect to this machine (docs/profiling.md)")
	if enabled:
		_header(viewport)


func _header(viewport: Viewport) -> void:
	var mem := OS.get_memory_info()
	var info := Engine.get_version_info()
	print("[system] Dinosaur Park 0.5.0 on Godot %s, %s %s %s, CPU %s (%d threads), RAM %.1f GB, simulation threads %s" % [
		info.get("string", "?"), OS.get_name(), OS.get_distribution_name(), OS.get_version(), OS.get_processor_name(),
		OS.get_processor_count(), float(mem.get("physical", 0)) / 1073741824.0,
		_arg("threads", str(OS.get_processor_count()))])
	_size = Vector2i(viewport.get_visible_rect().size)
	_print_graphics()


func _arg(name: String, fallback: String) -> String:
	var list := OS.get_cmdline_user_args()
	for i in list.size():
		if list[i] == "--" + name and i + 1 < list.size():
			return list[i + 1]
		if list[i].begins_with("--" + name + "="):
			return list[i].get_slice("=", 1)
	return fallback


func _print_graphics() -> void:
	var screen: int = DisplayServer.window_get_current_screen() if DisplayServer.get_name() != "headless" else 0
	var vsync: String = ["off", "on", "adaptive", "mailbox"][DisplayServer.window_get_vsync_mode()] if DisplayServer.get_name() != "headless" else "n/a"
	var hz := DisplayServer.screen_get_refresh_rate(screen)
	print("[graphics] %s (%s), %s, %s renderer, window %dx%d on a %dx%d screen at %s, vsync %s, fps cap %s, %s" % [
		RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
		RenderingServer.get_video_adapter_api_version(),
		ProjectSettings.get_setting("rendering/renderer/rendering_method", "?"),
		_size.x, _size.y, DisplayServer.screen_get_size(screen).x, DisplayServer.screen_get_size(screen).y,
		("%d Hz" % roundi(hz)) if hz > 0 else "unknown Hz", vsync,
		str(Engine.max_fps) if Engine.max_fps > 0 else "none", _describe_label()])


## "Medium map" from the host as "Medium preset, map view".
func _describe_label() -> String:
	if _label == "":
		return "title"
	var words := _label.split(" ")
	return "%s preset, %s view" % [words[0], words[1] if words.size() > 1 else "?"]


## First thing in host._process: closes the previous frame.
func frame_start(viewport: Viewport) -> void:
	if tracing:
		host.trace_frame()
		_trace_plots()
		_trace_begin("Godot scripts")
	if not enabled:
		return
	var now := Time.get_ticks_usec()
	if _frame_start_us > 0:
		_close_frame((now - _frame_start_us) / 1000.0, viewport)
	_frame_start_us = now
	_lap_us = now
	_laps = {}


## After a part of the frame: charges the time since the last lap to `name`.
func lap(name: String) -> void:
	if not enabled:
		return
	var now := Time.get_ticks_usec()
	_laps[name] = _laps.get(name, 0.0) + (now - _lap_us) / 1000.0
	_lap_us = now


## After host.frame(): the Zig split of the same frame.
func zig_done() -> void:
	if not enabled:
		return
	lap("zig")
	_zig = host.frame_report()


## Last thing in host._process.
func process_end() -> void:
	if tracing:
		_trace_end()
	if not enabled:
		return
	_process_ms = (Time.get_ticks_usec() - _frame_start_us) / 1000.0


func _parts() -> Dictionary:
	# Where this frame's time went, in ms.
	var p := {}
	if _zig.size() >= 5:
		p["zig input"] = _zig[0]
		p["simulation"] = _zig[1]
		p["zig drawing"] = _zig[2] - _zig[3]
		p["park mesh rebuild"] = _zig[3]
		var rest: float = _laps.get("zig", 0.0) - _zig[0] - _zig[1] - _zig[2]
		p["zig other"] = maxf(0.0, rest)
	for k in _laps:
		if k != "zig":
			p[k] = _laps[k]
	p["render cpu"] = RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	if gpu > 0.0:
		gpu_timer = true
		p["gpu"] = gpu
	return p


func _close_frame(wall_ms: float, viewport: Viewport) -> void:
	if wall_ms >= STALL_MS:
		_stall(wall_ms)
	var dt := wall_ms / 1000.0
	_since += dt
	_label_check += dt
	if _label_check >= 1.0:
		_label_check = 0.0
		var label: String = host.frame_label().get_string_from_utf8()
		var size := Vector2i(viewport.get_visible_rect().size)
		if label != _label or size != _size:
			_label = label
			_size = size
			_print_graphics()
			_skip = 3
	var at_title := _zig.size() >= 8 and _zig[7] > 0.5
	if at_title or _zig.size() < 10:
		_reset_interval()
		_measured = 0
		_next_report = FIRST_REPORT_S
		return
	# The frames right after a change of park, preset or window load
	# textures and compile shaders: don't let them skew the figures.
	if _skip > 0:
		_skip -= 1
		return
	var parts := _parts()
	# Right after a park opens Godot's render timer can report seconds for a
	# frame that took a fraction of that (Matt's log, 2026-12-20: "render cpu
	# 3678.7 ms" at 112 ms a frame). No part of a frame outlasts the frame.
	for k in ["render cpu", "gpu"]:
		if parts.has(k):
			parts[k] = minf(parts[k], wall_ms)
	parts["script other"] = maxf(0.0, _process_ms - _sum_values(parts, ["gpu", "render cpu"]))
	parts["wait"] = maxf(0.0, wall_ms - _process_ms - parts["render cpu"])
	_walls.append(wall_ms)
	for k in parts:
		_sum[k] = _sum.get(k, 0.0) + parts[k]
	_ticks += _zig[4]
	_measured += 1
	# Counted across reports: the interval's own list starts empty after each
	# one, and a stall in its first frames went unreported (2026-12-20).
	if wall_ms > maxf(HITCH_MIN_MS, HITCH_FACTOR * _avg_ms) and _measured > 10:
		_hitch(wall_ms, parts)
	else:
		_avg_ms = lerpf(_avg_ms, wall_ms, 0.05)
	if _since >= _next_report and _walls.size() >= 10:
		_report()


## A frame of STALL_MS or more, also under the loading screen and on the title,
## where the frame figures are not kept: what the script spent and what was
## left for Godot's drawing (shader compiles land there on a first run).
func _stall(wall_ms: float) -> void:
	var bits := PackedStringArray()
	for k in _laps:
		if _laps[k] >= 1.0:
			bits.append("%s %.0f" % [k, _laps[k]])
	print("[stall] %.0f ms frame at frame %d: script %.0f ms (%s), left for drawing %.0f ms%s" % [
		wall_ms, Engine.get_frames_drawn(), _process_ms, ", ".join(bits), maxf(0.0, wall_ms - _process_ms), _where(false)])


const POINTS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

## Where the camera is, for [frames], [hitch] and [stall] (Matt 2026-12-20):
## the eye in meters and cells, the compass heading (north is +Z, east is -X,
## as the measure tool), how far it looks up or down, the view mode, and in
## the map view the orbit as `./play --camera X,Y,Z,D,YAW,PITCH` takes it, so
## the same view can be opened again. Empty when there is no camera.
func _where(full: bool) -> String:
	var cam: Camera3D = _viewport.get_camera_3d() if _viewport != null else null
	if cam == null or not cam.is_inside_tree():
		return ""
	var eye := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var angle := rad_to_deg(atan2(-fwd.x, fwd.z))
	var heading := posmod(roundi(angle), 360)
	var point: String = POINTS[posmod(roundi(angle / 45.0), 8)]
	var tilt := rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0)))
	var c: PackedFloat64Array = host.camera_report()
	var view := _label.get_slice(" ", 1) if _label.contains(" ") else "title"
	if c.size() >= 8 and c[7] > 0.5:
		view += ", first person"
	var cell := ""
	if c.size() >= 8 and c[6] > 0.0:
		cell = " (cell %d, %d)" % [floori(eye.x / c[6]), floori(eye.z / c[6])]
	var text := "  |  camera %s view at %.1f, %.1f, %.1f m%s facing %03d %s, %d° %s" % [
		view, eye.x, eye.y, eye.z, cell, heading, point, absi(roundi(tilt)), "down" if tilt < 0.0 else "up"]
	if full and c.size() >= 8 and view == "map":
		text += "  --camera %.1f,%.1f,%.1f,%.1f,%.3f,%.3f" % [c[0], c[1], c[2], c[3], c[4], c[5]]
	return text


func _sum_values(d: Dictionary, skip: Array) -> float:
	var total := 0.0
	for k in d:
		if not skip.has(k):
			total += d[k]
	return total


func _hitch(wall_ms: float, parts: Dictionary) -> void:
	_hitch_count += 1
	var names := parts.keys()
	names.sort_custom(func(a, b): return parts[a] > parts[b])
	var cause: String = names[0]
	_hitches[cause] = _hitches.get(cause, 0) + 1
	if _hitch_printed.has(cause):
		return
	_hitch_printed[cause] = true
	var top := PackedStringArray()
	for k in names.slice(0, 4):
		if parts[k] >= 1.0:
			top.append("%s %.1f" % [k, parts[k]])
	var extra := ""
	if _zig[4] > 0:
		extra += ", %d ticks stepped" % int(_zig[4])
	if _zig[3] > 0:
		extra += ", the park mesh was rebuilt after an edit"
	print("[hitch] %.0f ms frame (usual %.0f ms) at tick %d, mostly %s: %s ms%s%s%s" % [
		wall_ms, _avg_ms, int(_zig[5]), cause, ", ".join(top), extra,
		"" if gpu_timer else " (no GPU timer: \"wait\" is GPU, vsync or the system)", _where(false)])


func _report() -> void:
	var n := _walls.size()
	if n == 0:
		return
	var sorted := _walls.duplicate()
	sorted.sort()
	var total := 0.0
	for w in _walls:
		total += w
	var avg := total / n
	var low_n := maxi(1, n / 100)
	var low_total := 0.0
	for w in sorted.slice(n - low_n):
		low_total += w
	var hitch_text := ""
	if _hitch_count > 0:
		var bits := PackedStringArray()
		for k in _hitches:
			bits.append("%s x%d" % [k, _hitches[k]])
		hitch_text = "  hitches %d (%s)" % [_hitch_count, ", ".join(bits)]
	var speed := int(_zig[6])
	print("[frames] %s, %dx%d  %.1f fps  %.1f ms average  1%% low %.1f fps  %.1f ms longest%s  |  tick %d %s  guests %d  dinosaurs %d%s" % [
		_describe_label(), _size.x, _size.y, n / (total / 1000.0), avg, low_n / (low_total / 1000.0), sorted[n - 1], hitch_text,
		int(_zig[5]), ("%dx" % speed) if speed > 0 else "paused", int(_zig[8]), int(_zig[9]), _where(true)])
	var m := func(k: String) -> float: return _sum.get(k, 0.0) / n
	var zig_total: float = m.call("zig input") + m.call("simulation") + m.call("zig drawing") + m.call("park mesh rebuild") + m.call("zig other")
	var feed := 0.0
	var feed_bits := PackedStringArray()
	for k in _sum:
		if k in ["zig input", "simulation", "zig drawing", "park mesh rebuild", "zig other", "render cpu", "gpu", "wait"]:
			continue
		feed += m.call(k)
		if m.call(k) >= 0.3:
			feed_bits.append("%s %.1f" % [k, m.call(k)])
	var cpu: float = zig_total + feed + m.call("render cpu")
	var gpu: float = m.call("gpu")
	# Godot's render CPU time on GL includes waiting on the driver, so the
	# GPU's share decides first. Without a GPU timer the unexplained wait does.
	var bound := "mixed"
	var hz := DisplayServer.screen_get_refresh_rate() if DisplayServer.get_name() != "headless" else -1.0
	if DisplayServer.get_name() != "headless" and DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED and hz > 0 and avg < 1000.0 / hz * 1.1:
		bound = "vsync-capped"
	elif gpu_timer and gpu > 0.75 * avg and gpu >= cpu - 0.1 * avg:
		bound = "GPU-bound"
	elif cpu > 0.75 * avg:
		bound = "CPU-bound (main %.1f + render %.1f ms)" % [zig_total + feed, m.call("render cpu")]
	elif not gpu_timer and m.call("wait") > 0.3 * avg:
		bound = "likely GPU-bound"
	var sim_rate := _ticks / maxf(_since, 0.001)
	print("[cost] main thread %.1f ms: simulation %.1f (%.0f ticks/s), zig drawing %.1f, input %.1f, park rebuilds %.1f, feeding Godot %.1f (%s)  |  render cpu %.1f ms  gpu %s  wait %.1f ms  |  %s  |  %d draws  %s triangles  zig %d draws %d instances  |  memory %d MB  video %d MB" % [
		zig_total + feed, m.call("simulation"), sim_rate, m.call("zig drawing") + m.call("zig other"), m.call("zig input"), m.call("park mesh rebuild"),
		feed, ", ".join(feed_bits), m.call("render cpu"), ("%.1f ms" % gpu) if gpu_timer else "n/a", m.call("wait"), bound,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		_compact(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)),
		host.stats()[2], host.stats()[3],
		int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0),
		int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0)])
	_reset_interval()
	_next_report = REPORT_S


func _compact(v: int) -> String:
	if v >= 1000000:
		return "%.2fM" % (v / 1000000.0)
	if v >= 1000:
		return "%.0fk" % (v / 1000.0)
	return str(v)


func _reset_interval() -> void:
	_since = 0.0
	_walls = PackedFloat32Array()
	_sum = {}
	_ticks = 0.0
	_hitches = {}
	_hitch_count = 0
	_hitch_printed = {}


func _trace_begin(name: String) -> void:
	host.trace_begin(name.to_utf8_buffer())


func _trace_end() -> void:
	host.trace_end()


## The previous frame's figures from Godot, graphed in the profiler.
func _trace_plots() -> void:
	host.trace_plot("Godot render CPU ms".to_utf8_buffer(), RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu())
	host.trace_plot("GPU ms".to_utf8_buffer(), RenderingServer.viewport_get_measured_render_time_gpu(vp_rid))
	host.trace_plot("Draw calls".to_utf8_buffer(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	host.trace_plot("Triangles".to_utf8_buffer(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	host.trace_plot("Video memory MB".to_utf8_buffer(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0)
