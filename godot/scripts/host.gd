extends Node3D
## Godot draws the Zig game (Dinosaur Park 0.5.0 trial).
##
## `ParkHost` (src/godot.zig) runs the simulation, interface and Zig's
## presentation each frame and records what it would draw. This script
## turns the record into Godot drawing: MultiMesh per model surface, an
## ArrayMesh for the terrain, and 0.3.1's environment, sun, sky, fog,
## tone mapping and grade (scripts/main.gd on shipping/godot).
##
## User arguments (after `--`):
##   --root DIR       the repository (assets, speech)
##   --save FILE      the park to open (tools/godot.sh builds the Showcase)
##   --models FILE    the model pack (tools/models.sh)
##   --profile DIR    preferences and saves (default: <user data>/profile, see
##                    docs/saves-folder.md)
##   --quality 0..3   Low, Medium, High, Ultra (default: the profile's)
##   --shots DIR --views FILE   write one PNG per view and quit
##   --benchmark SECONDS        print frame times and quit
##   --no_title_warm  skip compiling every shader on the title (shader_stage.gd)
##   --title_warm_quit          quit once the title's shader warm-up is done
##   --sculpt_bench             with --benchmark: raise or lower the ground under
##                              the focus every 80 ms, as a held terrain brush does
##   --edit_bench tree|fence    with --benchmark: clear and replant a tree, or break
##                              and mend a fence, near the focus every 500 ms
##   --verify_chunks            with --edit_bench: check every chunk kept unseen
##   --gpucost [quit]           once a park is open: the GPU cost of each part of
##                              the picture, one part taken away at a time
##                              (scripts/gpu_cost.gd); hold the view still
##   --playbot FILE [--playbot_out DIR]  scripted play, steps in scripts/playbot.gd
##   --film SUBJECT --film_out DIR  pictures of one subject (tools/film.sh)
##   --autosave_bench           with --benchmark: autosave every second, alternately
##                              in the frame and on the worker, and print each one's cost

const Checks = preload("res://scripts/host_checks.gd")
const Tex = preload("res://scripts/tex.gd")
const DiagLib = preload("res://scripts/diagnostics.gd")

const KEY_MAP := {
	KEY_ESCAPE: 0x1b, KEY_TAB: 0x09, KEY_BACKSPACE: 0x08, KEY_ENTER: 0x0d, KEY_KP_ENTER: 0x40000058,
	KEY_DELETE: 0x7f, KEY_SPACE: 0x20, KEY_LEFT: 0x40000050, KEY_RIGHT: 0x4000004f,
	KEY_UP: 0x40000052, KEY_DOWN: 0x40000051, KEY_HOME: 0x4000004a, KEY_END: 0x4000004d,
	KEY_PAGEUP: 0x4000004b, KEY_PAGEDOWN: 0x4000004e, KEY_INSERT: 0x40000049, KEY_PAUSE: 0x40000048,
	KEY_SHIFT: 0x400000e1, KEY_CTRL: 0x400000e0, KEY_ALT: 0x400000e2, KEY_META: 0x400000e3,
	KEY_CAPSLOCK: 0x40000039, KEY_MINUS: 0x2d, KEY_EQUAL: 0x3d, KEY_PERIOD: 0x2e,
	KEY_COMMA: 0x2c, KEY_SLASH: 0x2f, KEY_SEMICOLON: 0x3b, KEY_APOSTROPHE: 0x27,
	KEY_BRACKETLEFT: 0x5b, KEY_BRACKETRIGHT: 0x5d, KEY_BACKSLASH: 0x5c, KEY_QUOTELEFT: 0x60,
	KEY_PLUS: 0x2b, KEY_KP_ADD: 0x40000057, KEY_KP_SUBTRACT: 0x40000056,
	KEY_KP_MULTIPLY: 0x40000055, KEY_KP_DIVIDE: 0x40000054, KEY_KP_PERIOD: 0x40000063,
	KEY_KP_0: 0x40000062, KEY_KP_1: 0x40000059, KEY_KP_2: 0x4000005a, KEY_KP_3: 0x4000005b,
	KEY_KP_4: 0x4000005c, KEY_KP_5: 0x4000005d, KEY_KP_6: 0x4000005e, KEY_KP_7: 0x4000005f,
	KEY_KP_8: 0x40000060, KEY_KP_9: 0x40000061,
	KEY_F1: 0x4000003a, KEY_F2: 0x4000003b, KEY_F3: 0x4000003c, KEY_F4: 0x4000003d, KEY_F5: 0x4000003e,
	KEY_F6: 0x4000003f, KEY_F7: 0x40000040, KEY_F8: 0x40000041, KEY_F9: 0x40000042,
	KEY_F10: 0x40000043, KEY_F11: 0x40000044, KEY_F12: 0x40000045,
}
const EV_KEY_UP := 0
const EV_KEY_DOWN := 1
const EV_MOTION := 2
const EV_BUTTON_DOWN := 3
const EV_BUTTON_UP := 4
const EV_WHEEL := 5
const EV_FOCUS_LOST := 6
const EV_WINDOW_CLOSE := 11
const SHADOWS: Array[int] = [0, 1, 2, 3] # 0.3.1's Shadows setting by preset
## The farthest 0.3.1's strategy camera went from what it looked at (CameraRig.zoom_by).
const FOG_REACH_031 := 260.0
## 0.3.1's view distances, which its fog was tuned to. The fog keeps them so a
## shorter draw range (Normal is 320 m since 2026-12-19, for speed) is no hazier.
const FOG_VIEW_031: Array[float] = [240.0, 380.0, 560.0, 850.0]
const CLUTTER_DENSITY: Array[float] = [0.0, 1.5, 2.6, 4.0] # 0.3.1's Settings.clutter_density()
## How bright deep night is, by "Nights in a reserve" (0.3.1 NIGHT_LIGHTS).
const NIGHT_SHARES: Array[float] = [0.55, 0.78, 0.95, 1.15]
const FLAG_CLAMP := 1
const FLAG_GLASS := 2
const FLAG_SHADOW_ONLY := 4
const FLAG_NO_SHADOW := 8
const FLAG_CUTOUT := 16
const FLAG_HAS_ALBEDO := 32
const ShaderWarmLib = preload("res://scripts/shader_warm.gd")
const ShaderStageLib = preload("res://scripts/shader_stage.gd")
const CompileWatchLib = preload("res://scripts/compile_watch.gd")
const BenchmarkLib = preload("res://scripts/benchmark.gd")
const GpuCostLib = preload("res://scripts/gpu_cost.gd")
const PlaybotLib = preload("res://scripts/playbot.gd")
const FilmLib = preload("res://scripts/film.gd")
const OMNI_LIGHT_SLOTS := 7

var host: Object
var playbot: RefCounted # --playbot: scripted play (scripts/playbot.gd)
var film: RefCounted # --film: pictures of one subject (scripts/film.gd)
var diag = null # scripts/diagnostics.gd: the console's frame figures
var shader_warm = ShaderWarmLib.new()
## The title's warm-up of every shader variant (scripts/shader_stage.gd),
## off with --no_title_warm and in the test modes that open a park at once.
var shader_stage = null
## Prints a `[compile]` line for any shader compiled in play (compile_watch.gd).
var compile_watch = null
var route_bench = null
var gpu_cost = null # --gpucost: scripts/gpu_cost.gd
var was_at_title := true
var args := {}
var cam: Camera3D
var env: Environment
var sun: DirectionalLight3D
var sun_shadow: SunShadow
var spot_light: SpotLight3D
var omni_lights: Array[OmniLight3D] = []
var sky_dome: MeshInstance3D
var sky_mat: ShaderMaterial
var noise_tex: Texture2D
var surface_tex: Texture2DArray
var scale_tex: ImageTexture
var scale_normal_tex: ImageTexture
var water_normal_tex: ImageTexture
var ground_tex: Texture2DArray
var far_views_tex: ImageTexture
var far_normals_tex: ImageTexture
## The distant trees' data texture for each height used in this park.
var far_tree_texs := {}
## Terrain chunks to bring in over the next frames: [index, key, rev].
var terrain_waiting := []
var far_tree_mm: MultiMesh
var far_tree_mesh: QuadMesh
var far_tree_mat: ShaderMaterial
var far_tree_inst: MultiMeshInstance3D
var model_shader: Shader
var cutout_shader: Shader
var glass_shader: Shader
var far_tree_shader: Shader
var ground_shader: Shader
var ground_solid_shader: Shader
var water_shader: Shader
var hud_shader: Shader
var overlay_shader: Shader
var scenario: RID

var world_overlay: MeshInstance3D
var overlay_mat: ShaderMaterial
var fixed_layer: CanvasLayer
var fixed_vpc: SubViewportContainer
var fixed_vp: SubViewport
var scene_root: Node
var hud_layer: CanvasLayer
var hud_node: MeshInstance2D
var hud_mat: ShaderMaterial
var atlas_serial := -1
var minimap_serial := -1
var pasture_serial := -1
var minimap_tex: ImageTexture
var atlas_tex: ImageTexture
var pasture_tex: ImageTexture
var audio_player: AudioStreamPlayer
var audio_playback: AudioStreamGeneratorPlayback
var file_dialog: FileDialog

var textures := {} # Zig texture id -> ImageTexture
var parts := {} # "mesh:first:count" -> ArrayMesh
var materials := {} # surface id -> ShaderMaterial
var caster_shader: Shader
var ground_caster_mat: ShaderMaterial
var caster_cutout_shader: Shader
var slots := {} # part key and shadow flag -> {id, mm, inst, cinst, mat}
var slot_by_id := [] # the same slots by their id in src/godot/model_slots.zig
const SLOT_NEW := 1
const SLOT_ALLOC := 2
const SLOT_ROWS := 4
const SLOT_START := 8
const SLOT_SHOW := 16
const SLOT_HIDE := 32
var model_uploads := 0 # multimesh buffers sent in the last frame
var params := PackedFloat32Array()
var inst_tex := ImageTexture.new()
var bones_tex := ImageTexture.new()
var inst_size := Vector2i.ZERO
var bones_size := Vector2i.ZERO
var terrain_serial := -1
var shore_serial := -1
var terrain_chunks: Array[MeshInstance3D] = []
var cover_chunks: Array[MeshInstance3D] = []
var cover_chunk_aabbs: Array[AABB] = []
## Every ground, cover and water chunk by (layer, unbounded, cx, cz):
## [rev, MeshInstance3D].
var chunk_nodes := {}
var water_chunks: Array[MeshInstance3D] = []
var ground_mat: ShaderMaterial
var cover_mat: ShaderMaterial
var water_mat: ShaderMaterial
var ground_style := 0 # 0 = 0.4.0, 1 = 0.3.1
var last_surface_detail := -1.0
## What _update_terrain last showed of ground and water: -1 not yet (new
## chunks), 0 the title, 1 the park. Visibility is set only when it changes.
var terrain_vis_mode := -1
## The cover chunk boxes still to be sent to Zig (src/godot/terrain_vis.zig).
var cover_boxes_dirty := true
## The terrain shader settings last set: set again only when one changes.
var terrain_param_key: Array = []
var last_graze_scale := NAN
var land_tex: ImageTexture
# The ground noise lattice (item-174), the same for every park.
var ground_hash_tex: ImageTexture
var shore_tex: ImageTexture
var shadow_level := -1
var shadow_walking := false
var sky_key := Vector4(-1, -1, -1, -1)
var wind := 0.7
var cloud_offset := Vector2.ZERO
var frames := 0
var stats_time := 0.0
var bench: Array[float] = []
var bench_last_us := 0
var bench_elapsed := 0.0
var bench_warmup := 2.0
var bench_startup_max_ms := 0.0
var sculpt_next_us := 0
var sculpt_count := 0
var edit_bench_next_us := 0
var edit_bench_count := 0
var autosave_next_us := 0
var autosave_count := 0
var take_terrain_us := 0
## The browser edition (docs/handoffs/godot-web.md): the game's files are
## copied to WEB_ROOT, and the profile in user:// is written by the Zig game
## through the C library, which Godot does not see. Closing a file of
## Godot's own in user:// stores the whole profile in the browser's
## database, so one is written every WEB_SYNC_S seconds.
const WEB_ROOT := "/dinopark"
const WEB_SYNC_S := 1.0
var web_sync_left := WEB_SYNC_S


func _viewport() -> Viewport:
	return fixed_vp if fixed_vp != null else get_viewport()


func _web_sync(delta: float) -> void:
	web_sync_left -= delta
	if web_sync_left > 0.0:
		return
	web_sync_left = WEB_SYNC_S
	_web_downloads()
	var stamp := FileAccess.open("user://.profile-sync", FileAccess.WRITE)
	if stamp != null:
		stamp.store_64(Time.get_ticks_msec())
		stamp.close()


## Load park -> Export writes the park to the profile's exports folder (the
## desktop's fallback when it has no file picker). The browser hands each
## new export to the player as a download and removes it.
func _web_downloads() -> void:
	var folder := "user://profile/exports"
	if not DirAccess.dir_exists_absolute(folder):
		return
	var names := DirAccess.get_files_at(folder)
	for file_name: String in names:
		var path := folder.path_join(file_name)
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() > 0:
			JavaScriptBridge.download_buffer(bytes, file_name, "application/octet-stream")
		DirAccess.remove_absolute(path)


## Import a save in the browser: the page's own file picker, then the chosen
## file goes to user://imports and on to the game like a dropped file.
var web_pick_callback: JavaScriptObject = null


func _web_open_file() -> void:
	if web_pick_callback == null:
		web_pick_callback = JavaScriptBridge.create_callback(_web_file_chosen)
	var window := JavaScriptBridge.get_interface("window")
	window.dinoparkPicked = web_pick_callback
	JavaScriptBridge.eval("""
		(function () {
			const input = document.createElement('input');
			input.type = 'file';
			input.accept = '.save';
			input.onchange = () => {
				const file = input.files[0];
				if (!file) return;
				file.arrayBuffer().then((buffer) => {
					const bytes = new Uint8Array(buffer);
					let text = '';
					for (let i = 0; i < bytes.length; i += 32768) {
						text += String.fromCharCode.apply(null, bytes.subarray(i, i + 32768));
					}
					window.dinoparkPicked(file.name, btoa(text));
				});
			};
			input.click();
		})();
	""", true)


## A save dropped on the page. The engine removes its copy after this call,
## and the game reads the file a frame later, so it is copied first.
func _web_files_dropped(files: PackedStringArray) -> void:
	for path: String in files:
		_web_import(path.get_file(), FileAccess.get_file_as_bytes(path))


func _web_file_chosen(picked: Array) -> void:
	if picked.size() < 2:
		return
	_web_import(String(picked[0]).get_file(), Marshalls.base64_to_raw(String(picked[1])))


func _web_import(file_name: String, bytes: PackedByteArray) -> void:
	if host == null or bytes.is_empty():
		return
	DirAccess.make_dir_recursive_absolute("user://imports")
	var path := "user://imports".path_join(file_name if file_name.ends_with(".save") else file_name + ".save")
	var out := FileAccess.open(path, FileAccess.WRITE)
	if out == null:
		return
	out.store_buffer(bytes)
	out.close()
	host.drop_file(ProjectSettings.globalize_path(path).to_utf8_buffer())


func _resolve_base_dir() -> String:
	if args.has("root"):
		return String(args.root)
	if OS.has_feature("web"):
		# web/shell.html copies the game's files here before the engine starts.
		return WEB_ROOT
	if OS.has_feature("template"):
		var exe_dir := OS.get_executable_path().get_base_dir()
		for cand: String in [exe_dir, exe_dir.path_join("../Resources"), exe_dir.path_join("../../..")]:
			if FileAccess.file_exists(cand.path_join("models.dp")) or DirAccess.dir_exists_absolute(cand.path_join("assets")):
				return cand.simplify_path()
		return exe_dir
	return ProjectSettings.globalize_path("res://..")


## Where 0.5.0 builds before 2026-12-21 kept the player's saves: ./play's
## trial profile, then the SDL viewer's (the same .dps slots). Newest first,
## so its preferences win.
func _older_profiles() -> PackedStringArray:
	var found := PackedStringArray()
	var home := OS.get_environment("HOME")
	var trial := OS.get_environment("DINOPARK_TRIAL_DIR")
	if trial.is_empty():
		var cache := OS.get_environment("XDG_CACHE_HOME")
		if cache.is_empty() and not home.is_empty():
			cache = home.path_join(".cache")
		if not cache.is_empty():
			trial = cache.path_join("dinopark/trial")
	if not trial.is_empty():
		found.append(trial.path_join("profile"))
	var viewer := OS.get_environment("PARK_PROFILE")
	if viewer.is_empty():
		match OS.get_name():
			"Windows":
				viewer = OS.get_environment("APPDATA").path_join("dinosaur-park-zig")
			"macOS":
				viewer = home.path_join("Library/Application Support/dinosaur-park-zig")
			_:
				var data := OS.get_environment("XDG_DATA_HOME")
				if data.is_empty() and not home.is_empty():
					data = home.path_join(".local/share")
				viewer = data.path_join("dinosaur-park-zig")
	found.append(viewer)
	return found


## The first time the game runs with its own profile, copy in every save from
## the older profiles. The old folders are only read, a file already in the
## profile is never replaced, and a note in the profile keeps it from running
## again (docs/saves-folder.md).
const BROUGHT_OVER := "brought-over.txt"
const PROFILE_FILES := ["preferences.json", "achievements.json", "imported-0.3.txt"]


func _bring_over_profiles(profile_dir: String) -> void:
	var note_path := profile_dir.path_join(BROUGHT_OVER)
	if FileAccess.file_exists(note_path):
		return
	DirAccess.make_dir_recursive_absolute(profile_dir)
	var lines := PackedStringArray()
	var here := profile_dir.simplify_path()
	for src: String in _older_profiles():
		if src.is_empty() or src.simplify_path() == here or not DirAccess.dir_exists_absolute(src):
			continue
		var copied := 0
		for file_name: String in DirAccess.get_files_at(src):
			if not (file_name.ends_with(".dps") or file_name in PROFILE_FILES):
				continue
			var to := profile_dir.path_join(file_name)
			# The game reads achievements.json and its .bak mirror and keeps
			# every award in either, so a second profile's awards go there.
			if file_name == "achievements.json" and FileAccess.file_exists(to):
				to += ".bak"
			if FileAccess.file_exists(to):
				continue
			if DirAccess.copy_absolute(src.path_join(file_name), to) == OK:
				copied += 1
			else:
				push_warning("Could not copy %s from %s" % [file_name, src])
		lines.append("%s: %d files" % [src, copied])
		if copied > 0:
			print("[saves] brought over %d files from %s" % [copied, src])
	var note := FileAccess.open(note_path, FileAccess.WRITE)
	if note != null:
		note.store_string("Copied once from older profiles (the originals are untouched):\n" + "\n".join(lines) + "\n")
		note.close()


func _ready() -> void:
	args = _parse(OS.get_cmdline_user_args())
	if args.has("film"): # drives its own frames, as --shots does
		args["shots"] = args.film_out
	get_tree().set_auto_accept_quit(false)
	scene_root = self
	if args.has("fixed_size") and DisplayServer.get_name() != "headless":
		var wh: PackedStringArray = String(args.fixed_size).split("x")
		if wh.size() == 2:
			var want := Vector2i(int(wh[0]), int(wh[1]))
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_RESIZE_DISABLED, true)
			DisplayServer.window_set_min_size(want)
			DisplayServer.window_set_max_size(want)
			DisplayServer.window_set_size(want)
			fixed_layer = CanvasLayer.new()
			fixed_layer.layer = 0
			add_child(fixed_layer)
			fixed_vpc = SubViewportContainer.new()
			fixed_vpc.stretch = false
			fixed_vpc.position = Vector2.ZERO
			fixed_vpc.size = Vector2(want.x, want.y)
			fixed_vpc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			fixed_layer.add_child(fixed_vpc)
			fixed_vp = SubViewport.new()
			fixed_vp.size = want
			fixed_vp.own_world_3d = true
			fixed_vp.handle_input_locally = false
			fixed_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			fixed_vpc.add_child(fixed_vp)
			scene_root = fixed_vp
	if not ClassDB.class_exists("ParkHost"):
		_quit("The host library is missing. Run `zig build godot` first.")
		return
	host = ClassDB.instantiate("ParkHost")
	var size := _viewport().get_visible_rect().size
	var immediate := 1 if ((args.has("shots") or args.has("benchmark") or args.has("inputdiff") or args.has("session_check") or args.has("flow_check") or args.has("m3_check") or args.has("rendercount")) and not args.has("staged_loading")) else 0
	var ground_arg := String(args.get("ground", OS.get_environment("DINOPARK_GROUND"))).to_lower()
	ground_style = 1 if (ground_arg == "031" or ground_arg == "1") else 0
	var mute := 1 if args.has("mute") else 0
	var utc_offset := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var base_dir := _resolve_base_dir()
	var models_path := String(args.get("models", ""))
	if models_path.is_empty() and FileAccess.file_exists(base_dir.path_join("models.dp")):
		models_path = base_dir.path_join("models.dp")
	var showcase_path := String(args.get("showcase", ""))
	if showcase_path.is_empty() and FileAccess.file_exists(base_dir.path_join("showcase.save")):
		showcase_path = base_dir.path_join("showcase.save")
	var starter_path := String(args.get("starter", ""))
	if starter_path.is_empty() and FileAccess.file_exists(base_dir.path_join("starter.save")):
		starter_path = base_dir.path_join("starter.save")
	var profile_dir := String(args.get("profile", OS.get_user_data_dir().path_join("profile")))
	if not OS.has_feature("web"):
		DirAccess.make_dir_recursive_absolute(profile_dir)
		if not args.has("profile") and immediate == 0:
			_bring_over_profiles(profile_dir)
	var config := "root=%s\nprofile=%s\nsave=%s\nmodels=%s\nwidth=%d\nheight=%d\nthreads=%d\nmute=%d\nimmediate=%d\nutc_offset=%d\n" % [
		base_dir,
		profile_dir,
		args.get("save", ""),
		models_path,
		int(size.x),
		int(size.y),
		int(args.get("threads", 1 if OS.has_feature("web") else OS.get_processor_count())),
		mute,
		immediate,
		utc_offset]
	# 0.3 saved its parks here. Load park offers to bring them over.
	config += "old_saves=%s\n" % args.get("old_saves", OS.get_user_data_dir() + "/saves")
	if not showcase_path.is_empty():
		config += "showcase=%s\n" % showcase_path
	if not starter_path.is_empty():
		config += "starter=%s\n" % starter_path
	if args.has("preset"):
		config += "quality=%d\n" % _parse_preset(String(args.preset))
	elif args.has("quality"):
		config += "quality=%d\n" % _parse_preset(String(args.quality))
	if host.boot(config.to_utf8_buffer()) != 0:
		_quit("The park did not open: " + host.error_text().get_string_from_utf8())
		return
	diag = DiagLib.new(host, _viewport())
	if OS.has_feature("web"):
		get_window().files_dropped.connect(_web_files_dropped)
	if args.has("gpucost"):
		gpu_cost = GpuCostLib.new()
		gpu_cost.setup(self, String(args.gpucost))
	if immediate == 0 and not args.has("no_title_warm"):
		shader_stage = ShaderStageLib.new()
	if DisplayServer.get_name() != "headless":
		compile_watch = CompileWatchLib.new()
	model_shader = load("res://shaders/zig_model.gdshader")
	cutout_shader = load("res://shaders/zig_model_cutout.gdshader")
	caster_shader = load("res://shaders/zig_model_caster.gdshader")
	ground_caster_mat = ShaderMaterial.new()
	ground_caster_mat.shader = load("res://shaders/zig_ground_caster.gdshader")
	caster_cutout_shader = load("res://shaders/zig_model_caster_cutout.gdshader")
	glass_shader = load("res://shaders/zig_glass.gdshader")
	far_tree_shader = load("res://shaders/zig_tree_far.gdshader")
	ground_shader = load("res://shaders/zig_ground.gdshader")
	ground_solid_shader = Shader.new()
	assert("render_mode cull_disabled;" in ground_shader.code)
	ground_solid_shader.code = ground_shader.code.replace("render_mode cull_disabled;", "render_mode cull_back;\n#define SOLID_GROUND")
	water_shader = load("res://shaders/zig_water.gdshader")
	hud_shader = load("res://shaders/zig_hud.gdshader")
	overlay_shader = load("res://shaders/zig_world_overlay.gdshader")
	surface_tex = Tex.surface()
	scale_tex = Tex.scales()
	scale_normal_tex = Tex.scales_normal()
	water_normal_tex = Tex.water_normal()
	ground_tex = Tex.ground()
	world_overlay = MeshInstance3D.new()
	world_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay_mat = ShaderMaterial.new()
	overlay_mat.shader = overlay_shader
	scene_root.add_child(world_overlay)
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 10
	hud_layer.visible = not args.has("nohud") and (not args.has("shots") or args.has("hud"))
	scene_root.add_child(hud_layer)
	hud_node = MeshInstance2D.new()
	hud_mat = ShaderMaterial.new()
	hud_mat.shader = hud_shader
	hud_node.material = hud_mat
	hud_layer.add_child(hud_node)
	_setup_audio()
	noise_tex = _clouds()
	overlay_mat.set_shader_parameter("noise_tex", noise_tex)
	_setup_far_trees()
	cam = Camera3D.new()
	cam.cull_mask = SunShadow.VIEW_MASK
	scene_root.add_child(cam)
	cam.current = true
	scenario = cam.get_world_3d().scenario
	_setup_environment()
	_setup_lights()
	if args.has("office"):
		var rc: int = host.enter_room("park_hq".to_utf8_buffer(), 1)
		if rc != 0:
			push_warning("enter_room('park_hq', 1) returned %d" % rc)
	elif args.has("room"):
		var room_id := String(args.room)
		var rc: int = host.enter_room(room_id.to_utf8_buffer(), 0)
		if rc != 0:
			push_warning("enter_room('%s', 0) returned %d" % [room_id, rc])
	elif args.has("camera"):
		var parts_cam: PackedStringArray = String(args.camera).split(",")
		if parts_cam.size() == 6:
			var lt := float(args.get("light_time", "-1.0"))
			var fv := float(args.get("fov", "0.0"))
			host.set_view(PackedFloat32Array([float(parts_cam[0]), float(parts_cam[1]), float(parts_cam[2]), float(parts_cam[3]), float(parts_cam[4]), float(parts_cam[5]), fv, lt]))
	elif args.has("light_time"):
		host.set_light_time(float(args.light_time))
	if args.has("benchmark_quick") or (args.has("benchmark") and (String(args.benchmark) in ["all", "current", "0", "1", "2", "3"] and not args.has("camera"))):
		route_bench = BenchmarkLib.new()
		var b_arg := String(args.get("benchmark", "1"))
		route_bench.setup(self, b_arg, args.has("benchmark_quick"))
	elif args.has("benchmark"):
		bench_warmup = float(args.get("warmup", "2.0"))
		if DisplayServer.get_name() != "headless":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		bench_last_us = Time.get_ticks_usec()
	if fixed_vp == null:
		get_viewport().size_changed.connect(_resized)
	if args.has("inputdiff"):
		Checks.run_inputdiff.call_deferred(self, String(args.inputdiff))
	elif args.has("session_check"):
		Checks.run_session_check.call_deferred(self, String(args.session_check))
	elif args.has("flow_check"):
		Checks.run_flow_check.call_deferred(self)
	elif args.has("m3_check"):
		Checks.run_m3_check.call_deferred(self)
	elif args.has("rendercount"):
		_rendercount.call_deferred()
	elif args.has("film"):
		film = FilmLib.new()
		film.start.call_deferred(self)
	elif args.has("shots"):
		_shots.call_deferred()
	elif args.has("playbot"):
		playbot = PlaybotLib.new()
		playbot.start.call_deferred(self, String(args.playbot), String(args.get("playbot_out", "")))


func _parse_preset(value: String) -> int:
	match value.to_lower():
		"low", "0":
			return 0
		"medium", "1":
			return 1
		"high", "2":
			return 2
		"ultra", "3":
			return 3
		_:
			return clampi(int(value), 0, 3)


func _parse(list: PackedStringArray) -> Dictionary:
	var out := {}
	var i := 0
	while i < list.size():
		var a := list[i]
		if a.begins_with("--"):
			var key := a.substr(2)
			if i + 1 < list.size() and not list[i + 1].begins_with("--"):
				out[key] = list[i + 1]
				i += 1
			else:
				out[key] = "1"
		i += 1
	return out


func _quit(message: String) -> void:
	push_error(message)
	printerr(message)
	get_tree().quit(1)


func _notification(what: int) -> void:
	if host == null:
		return
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_send([EV_WINDOW_CLOSE, 0, 0, 0, 0, 0, 0, 0])
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		host.set_focused(1)
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		host.set_focused(0)
		_send([EV_FOCUS_LOST, 0, 0, 0, 0, 0, 0, 0])


func _exit_tree() -> void:
	for slot in slots.values():
		if slot.has("inst"):
			RenderingServer.free_rid(slot.inst)
		if slot.has("cinst"):
			RenderingServer.free_rid(slot.cinst)
		if slot.has("mm"):
			RenderingServer.free_rid(slot.mm)
	slots.clear()
	slot_by_id.clear()
	_clear_terrain_chunks()
	if far_tree_inst != null and is_instance_valid(far_tree_inst):
		far_tree_inst.multimesh = null
		far_tree_inst.material_override = null
		if far_tree_inst.get_parent() != null:
			far_tree_inst.get_parent().remove_child(far_tree_inst)
		far_tree_inst.free()
	far_tree_inst = null
	if far_tree_mm != null:
		far_tree_mm.mesh = null
	far_tree_mm = null
	if far_tree_mesh != null:
		far_tree_mesh.material = null
	far_tree_mesh = null
	far_tree_mat = null
	far_views_tex = null
	far_normals_tex = null
	far_tree_texs.clear()
	if spot_light != null and is_instance_valid(spot_light):
		if spot_light.get_parent() != null:
			spot_light.get_parent().remove_child(spot_light)
		spot_light.free()
	spot_light = null
	for ol in omni_lights:
		if ol != null and is_instance_valid(ol):
			if ol.get_parent() != null:
				ol.get_parent().remove_child(ol)
			ol.free()
	omni_lights.clear()
	materials.clear()
	parts.clear()
	textures.clear()
	ground_mat = null
	cover_mat = null
	water_mat = null
	sky_mat = null
	hud_mat = null
	overlay_mat = null
	surface_tex = null
	scale_tex = null
	scale_normal_tex = null
	water_normal_tex = null
	ground_tex = null
	land_tex = null
	shore_tex = null
	noise_tex = null
	inst_tex = null
	bones_tex = null
	if shader_warm != null:
		shader_warm.cleanup(self)
		shader_warm = null
	route_bench = null
	if fixed_vp != null and is_instance_valid(fixed_vp):
		if fixed_vp.get_parent() != null:
			fixed_vp.get_parent().remove_child(fixed_vp)
		fixed_vp.free()
	fixed_vp = null
	if fixed_vpc != null and is_instance_valid(fixed_vpc):
		if fixed_vpc.get_parent() != null:
			fixed_vpc.get_parent().remove_child(fixed_vpc)
		fixed_vpc.free()
	fixed_vpc = null
	if fixed_layer != null and is_instance_valid(fixed_layer):
		if fixed_layer.get_parent() != null:
			fixed_layer.get_parent().remove_child(fixed_layer)
		fixed_layer.free()
	fixed_layer = null
	scene_root = self
	atlas_tex = null
	minimap_tex = null
	pasture_tex = null
	audio_playback = null
	if audio_player != null:
		audio_player.stop()
		audio_player.stream = null
		audio_player = null
	if host != null:
		host.shutdown()
		host = null


func _resized() -> void:
	var size := _viewport().get_visible_rect().size
	if host != null:
		host.resize(int(size.x), int(size.y))


# --- Each frame ---------------------------------------------------------------

func _process(delta: float) -> void:
	if host == null or args.has("shots") or args.has("inputdiff") or args.has("session_check") or args.has("flow_check") or args.has("m3_check") or args.has("rendercount"):
		return
	if diag != null:
		diag.frame_start(_viewport())
	_step(delta)
	if OS.has_feature("web"):
		_web_sync(delta)
	if gpu_cost != null and host != null:
		var cam_c: PackedFloat32Array = host.camera()
		gpu_cost.step(delta, cam_c.size() > 60 and cam_c[60] > 0.5)
	if diag != null:
		diag.process_end()
	if route_bench != null:
		# Its timers start once the park is out from under the loading screen.
		if host.settling() == 0:
			route_bench.step()
		return
	if args.has("sculpt_bench") and frames > 30:
		var t_us := Time.get_ticks_usec()
		if t_us >= sculpt_next_us:
			sculpt_next_us = t_us + 80000
			if host.sculpt_bench(sculpt_count) > 0:
				sculpt_count += 1
	if args.has("edit_bench") and frames > 30:
		var e_us := Time.get_ticks_usec()
		if e_us >= edit_bench_next_us:
			edit_bench_next_us = e_us + 500000
			var kind := 2 if String(args["edit_bench"]) == "fence" else 1
			if args.has("verify_chunks"):
				kind += 10
			if host.edit_bench(edit_bench_count, kind) > 0:
				edit_bench_count += 1
	if args.has("autosave_bench") and frames > 30:
		var a_us := Time.get_ticks_usec()
		if a_us >= autosave_next_us:
			autosave_next_us = a_us + 1000000
			if host.autosave_bench(autosave_count) > 0:
				autosave_count += 1
	if args.has("benchmark"):
		var now_us := Time.get_ticks_usec()
		var wall := (now_us - bench_last_us) / 1000000.0 if bench_last_us > 0 else delta
		bench_last_us = now_us
		if frames <= 2 or host.settling() == 1:
			bench_startup_max_ms = maxf(bench_startup_max_ms, wall * 1000.0)
		elif bench_elapsed < bench_warmup or frames < 30:
			bench_elapsed += wall
			bench_startup_max_ms = maxf(bench_startup_max_ms, wall * 1000.0)
		else:
			bench.append(wall)
			var total := 0.0
			for d in bench:
				total += d
			if total >= float(args.benchmark) and bench.size() >= 10:
				_report_benchmark()
	stats_time += delta
	if stats_time >= 2.0 and args.has("verbose"):
		stats_time = 0.0
		var s: PackedInt32Array = host.stats()
		print("fps %d  zig draws %d  instances %d  godot draws %d  primitives %d" % [
			Engine.get_frames_per_second(), s[2], s[3],
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])


func _step(delta: float) -> void:
	var failed: bool = host.frame(delta) != 0
	if diag != null:
		diag.zig_done()
	if failed:
		_quit("The game stopped: " + host.error_text().get_string_from_utf8())
		host = null
		return
	if host.should_quit() != 0:
		get_tree().quit()
		return
	frames += 1
	_render_current(delta)
	_pump_audio()
	_poll_host_requests()
	_sync_mouse_mode()
	_lap("audio and requests")


func _render_current(delta: float = 0.0) -> void:
	_take_textures()
	_take_atlas()
	_lap("texture uploads")
	var c: PackedFloat32Array = host.camera()
	_place_camera(c)
	_take_terrain()
	_lap("terrain uploads")
	_light(c, delta)
	_update_lights()
	sun_shadow.update(cam, sun, sun.global_basis.z, env, _viewport())
	_lap("lights")
	_update_terrain(c)
	_lap("terrain chunks")
	_draw_models(c)
	_lap("models")
	_draw_far_trees(c)
	_draw_overlays()
	_lap("far trees and overlays")
	var at_title := c.size() > 60 and c[60] > 0.5
	if at_title:
		if not was_at_title:
			shader_warm.reset(self, true)
		was_at_title = true
		if compile_watch != null:
			compile_watch.disarm()
		# The title proper, not a park loading behind the loading screen
		# (c[60] covers both): the park's own warm-up takes over there.
		if shader_stage != null and host.at_title() == 1:
			if not shader_stage.step(self, c) and shader_stage.is_done() and args.has("title_warm_quit"):
				get_tree().quit(0)
		elif shader_stage != null:
			shader_stage.stop()
		if args.has("title_warm_quit") and shader_stage == null:
			_quit("--title_warm_quit needs the title's warm-up (not with --no_title_warm or a test mode)")
	else:
		if was_at_title:
			shader_warm.reset(self)
			was_at_title = false
			if shader_stage != null:
				shader_stage.stop()
		if not args.has("shots") and not args.has("inputdiff") and not args.has("session_check"):
			shader_warm.step(self, host.settling() == 1)
		if compile_watch != null:
			if shader_warm.is_done() and host.settling() != 1:
				if not compile_watch.armed():
					compile_watch.arm()
				compile_watch.step(delta, c)
			else:
				compile_watch.disarm()
	# The loading screen stays over a newly opened park until every shader
	# has compiled behind it (src/godot.zig `settle`).
	var warming := not at_title and not args.has("shots") and not args.has("inputdiff") and not args.has("session_check")
	host.set_warm(shader_warm.progress() if warming else 1.0)
	_lap("shader warm-up")


func _lap(part: String) -> void:
	if diag != null:
		diag.lap(part)


func _report_benchmark() -> void:
	var sorted := bench.duplicate()
	sorted.sort()
	var total := 0.0
	for d in bench:
		total += d
	var worst := sorted.slice(int(sorted.size() * 0.99))
	var worst_total := 0.0
	for d in worst:
		worst_total += d
	var vp_size := _viewport().get_visible_rect().size
	var s: PackedInt32Array = host.stats()
	var c: PackedFloat32Array = host.camera()
	print("BENCHMARK adapter=\"%s\" size=%dx%d quality=%d frames=%d average_fps=%.1f one_percent_low_fps=%.1f longest_ms=%.1f startup_max_ms=%.1f zig_draws=%d instances=%d godot_draws=%d primitives=%d" % [
		RenderingServer.get_video_adapter_name(), int(vp_size.x), int(vp_size.y), int(c[59]),
		bench.size(), bench.size() / maxf(total, 0.0001), worst.size() / maxf(worst_total, 0.0001),
		sorted[-1] * 1000.0, bench_startup_max_ms, s[2], s[3],
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit()


# --- Input: the browser bridge's events (src/web/sdl.zig) --------------------

func _input(event: InputEvent) -> void:
	if host == null:
		return
	var mods := _mods(event)
	if event is InputEventKey:
		var code := _sdl_key(event)
		if event.pressed and event.ctrl_pressed and event.keycode == KEY_V and DisplayServer.get_name() != "headless":
			host.set_clipboard(DisplayServer.clipboard_get().to_utf8_buffer())
		if code != 0:
			_send([EV_KEY_DOWN if event.pressed else EV_KEY_UP, code, mods, 0, 0, 0, 0, 1 if event.echo else 0])
		if event.pressed and host.typing() != 0 and event.unicode >= 32 and not (event.ctrl_pressed or event.meta_pressed):
			host.text_input(String.chr(event.unicode).to_utf8_buffer())
	elif event is InputEventMouseMotion:
		_send([EV_MOTION, 0, mods, event.position.x, event.position.y, event.relative.x, event.relative.y, 0])
	elif event is InputEventMouseButton:
		var b: int = event.button_index
		if b == MOUSE_BUTTON_WHEEL_UP or b == MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				_send([EV_WHEEL, 0, mods, 0, 1.0 if b == MOUSE_BUTTON_WHEEL_UP else -1.0, 0, 0, 0])
		elif b == MOUSE_BUTTON_WHEEL_LEFT or b == MOUSE_BUTTON_WHEEL_RIGHT:
			if event.pressed:
				_send([EV_WHEEL, 0, mods, -1.0 if b == MOUSE_BUTTON_WHEEL_LEFT else 1.0, 0, 0, 0, 0])
		elif b >= 1 and b <= 3:
			var sdl_button: int = [0, 1, 3, 2][b] # Godot right is 2, SDL right is 3
			_send([EV_BUTTON_DOWN if event.pressed else EV_BUTTON_UP, sdl_button, mods, event.position.x, event.position.y, 0, 0, 0])
	if host.should_quit() != 0:
		get_tree().quit()
		return
	_sync_mouse_mode()


func _sync_mouse_mode() -> void:
	if host == null or DisplayServer.get_name() == "headless":
		return
	var captured: bool = host.captured() != 0
	if captured != (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func click_ui(tag: String) -> bool:
	if host == null:
		return false
	var pt: PackedFloat32Array = host.ui_action_center(tag.to_utf8_buffer())
	if pt.size() < 2:
		return false
	var pos := Vector2(pt[0], pt[1])
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	get_viewport().push_input(motion)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.position = pos
	down.global_position = pos
	down.pressed = true
	get_viewport().push_input(down)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = pos
	up.global_position = pos
	up.pressed = false
	get_viewport().push_input(up)
	return true


func press_key(key_name: String) -> void:
	var code := OS.find_keycode_from_string(key_name)
	if code == KEY_NONE:
		push_warning("Unknown key name: " + key_name)
		return
	var down := InputEventKey.new()
	down.keycode = code
	down.physical_keycode = code
	down.pressed = true
	get_viewport().push_input(down)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	get_viewport().push_input(up)


func _send(values: Array) -> void:
	host.input(PackedFloat64Array(values))


func _mods(event: InputEvent) -> int:
	var m := 0
	if event is InputEventWithModifiers:
		if event.shift_pressed:
			m |= 3
		if event.ctrl_pressed:
			m |= 0x00c0
		if event.alt_pressed:
			m |= 0x0300
		if event.meta_pressed:
			m |= 0x0c00
	return m


func _sdl_key(event: InputEventKey) -> int:
	var k: int = event.keycode
	if k == 0:
		k = event.physical_keycode
	if KEY_MAP.has(k):
		return KEY_MAP[k]
	if k >= KEY_A and k <= KEY_Z:
		return k - KEY_A + 0x61
	if k >= KEY_0 and k <= KEY_9:
		return k
	return 0


# --- Camera and light ---------------------------------------------------------

func _place_camera(c: PackedFloat32Array) -> void:
	var eye := Vector3(c[16], c[17], c[18])
	var fwd := Vector3(c[44], c[45], c[46]).normalized()
	var up := Vector3(c[47], c[48], c[49]).normalized()
	var right := fwd.cross(up).normalized()
	cam.global_transform = Transform3D(Basis(right, up, -fwd), eye)
	cam.fov = c[50]
	cam.near = maxf(0.05, c[51])
	# The view range in meters (policy.zig VIEW_M, its only copy).
	var vd := c[70]
	cam.far = maxf(cam.near + 1.0, maxf(c[52], vd * 2.0 + 300.0))
	if sky_dome != null:
		sky_dome.position = eye
		sky_dome.scale = Vector3.ONE * cam.far * 0.9
	var vp := _viewport()
	# 50% to 125% (prefs.render_eighths): above 1 Godot supersamples.
	vp.scaling_3d_scale = clampf(c[55], 0.5, 1.25)
	var msaa := int(c[56])
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(msaa, 0, 2)]
	# No glow on the title, as in 0.3.1's stage: with nothing drawn behind
	# the animal, Godot's glow (High and Ultra) paints the bare background
	# teal above the floor's horizon (Matt, 2026-12-20).
	var at_title := c.size() > 60 and c[60] > 0.5
	env.glow_enabled = c[57] > 0.5 and not at_title
	var quality := int(c[59])
	var sh_setting := int(c[62]) if c.size() > 62 else SHADOWS[clampi(quality, 0, 3)]
	var walking := (c[69] > 0.5) if c.size() > 69 else false
	if args.has("shadow-walk"): # test only: walk mode's shadows in any view
		walking = true
	var level: int = 0 if c[32] < 0.5 else clampi(sh_setting, 0, 3)
	if level != shadow_level or walking != shadow_walking:
		var quality_changed := shadow_level != -1 and level != shadow_level
		shadow_level = level
		shadow_walking = walking
		_apply_shadows(level, walking)
		if quality_changed and shader_warm != null and not args.has("shots") and not args.has("inputdiff") and not args.has("session_check"):
			shader_warm.reset(self)


## Medium keeps sun shadows but the ground stops casting them: the terrain
## is the largest caster in both cascades (Matt, 2026-12-19, audit choice 5).
func _terrain_cast() -> GeometryInstance3D.ShadowCastingSetting:
	if shadow_level == 1:
		return GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## Walk mode's shadows were one orthogonal map, as 0.3.1's, of 11 to 22 cm
## texels over the whole range. On foot, shadows of thin things close by (a
## Viewing Tower's lattice, fences, rails) were one or two texels wide, and as
## the sun turned their stair-steps changed every frame (Matt, 2026-12-20,
## "Shadows still flicker too much"). Walk mode now splits off a near map for
## the first WALK_SPLIT of the range (6 to 11 m), about ten times as sharp.
const WALK_SPLIT := 0.12


## Godot's directional shadow layout for shadow setting `sh`.
func shadow_mode(sh: int, walking: bool) -> DirectionalLight3D.ShadowMode:
	if sh >= 3 and not walking:
		return DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	return DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS


## 0.3.1's _apply_shadows (scripts/main.gd:3697-3705).
func _apply_shadows(sh: int, walking: bool) -> void:
	# Godot's shadowed sun, whose additive pass runs every lit surface twice,
	# unless --own-shadow asks for our own map (SunShadow, item-182). Own
	# shadows stay opt-in until a real GPU shows them faster: in software
	# rendering the cascade passes cost more than the pass they save
	# (docs/handoffs/sun-shadow.md).
	var own := sh > 0 and args.has("own-shadow")
	sun.shadow_enabled = sh > 0 and not own
	sun.light_cull_mask = 0 if own else 0xFFFFF
	sun_shadow.configure(sh if own else 0, walking, cam.get_world_3d())
	sun_shadow.anchored = String(args.get("shadow-anchor", "1")) != "0"
	for key in slots:
		_slot_layers(slots[key])
	var cast := _terrain_cast()
	for node in terrain_chunks:
		node.cast_shadow = cast
		_terrain_layers(node)
	RenderingServer.directional_shadow_atlas_set_size([1024, 1024, 2048, 4096][clampi(sh, 0, 3)], true)
	sun.directional_shadow_mode = shadow_mode(sh, walking)
	if walking:
		sun.directional_shadow_max_distance = [50.0, 50.0, 70.0, 90.0][clampi(sh, 0, 3)]
		sun.directional_shadow_split_1 = WALK_SPLIT
	else:
		sun.directional_shadow_max_distance = [110.0, 110.0, 170.0, 260.0][clampi(sh, 0, 3)]
		sun.directional_shadow_split_1 = 0.1
	RenderingServer.directional_soft_shadow_filter_set_quality(shadow_filter(sh))


## The sun's soft-shadow filter by shadow level (also a shader variant
## switch, so the title's warm-up sets the same, shader_stage.gd).
func shadow_filter(sh: int) -> RenderingServer.ShadowQuality:
	return [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][clampi(sh, 0, 3)]


func _setup_lights() -> void:
	spot_light = SpotLight3D.new()
	spot_light.top_level = true
	spot_light.shadow_enabled = false
	spot_light.spot_angle = 24.0
	spot_light.spot_attenuation = 0.8
	spot_light.visible = false
	scene_root.add_child(spot_light)
	for i in OMNI_LIGHT_SLOTS:
		var ol := OmniLight3D.new()
		ol.shadow_enabled = false
		ol.visible = false
		scene_root.add_child(ol)
		omni_lights.append(ol)


func _update_lights() -> void:
	if spot_light == null or host == null:
		return
	var data: PackedFloat32Array = host.lights()
	var spot_used := false
	var omni_idx := 0
	var count := data.size() / 12
	for i in count:
		var base := i * 12
		var kind := data[base]
		var pos := Vector3(data[base + 1], data[base + 2], data[base + 3])
		var ldir := Vector3(data[base + 4], data[base + 5], data[base + 6])
		var col := Color(data[base + 7], data[base + 8], data[base + 9])
		var energy := data[base + 10]
		var lrange := maxf(0.1, data[base + 11])
		if kind >= 0.5:
			if not spot_used:
				spot_used = true
				spot_light.visible = true
				if ldir.length_squared() > 0.0001:
					var nd := ldir.normalized()
					var up := Vector3.UP if absf(nd.y) < 0.98 else Vector3.FORWARD
					spot_light.global_transform = Transform3D(Basis.looking_at(nd, up), pos)
				else:
					spot_light.global_position = pos
				spot_light.light_color = col
				spot_light.light_energy = energy
				spot_light.spot_range = lrange
		elif omni_idx < omni_lights.size():
			var ol := omni_lights[omni_idx]
			omni_idx += 1
			ol.visible = true
			ol.global_position = pos
			ol.light_color = col
			ol.light_energy = energy
			ol.omni_range = lrange
	if not spot_used:
		spot_light.visible = false
	while omni_idx < omni_lights.size():
		omni_lights[omni_idx].visible = false
		omni_idx += 1


## 0.3.1's _setup_environment and _add_sky (scripts/main.gd).
func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.7, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	env.adjustment_contrast = 1.06
	env.adjustment_brightness = 1.0
	Grade.apply(env)
	env.glow_intensity = 0.4
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_height = 18.0
	env.fog_height_density = 0.0
	env.fog_sun_scatter = SUN_SCATTER_FLOOR
	var we := WorldEnvironment.new()
	we.environment = env
	scene_root.add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.2
	scene_root.add_child(sun)
	sun_shadow = SunShadow.new()
	scene_root.add_child(sun_shadow)
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("noise_tex", noise_tex)
	sky_dome = MeshInstance3D.new()
	sky_dome.mesh = ball
	sky_dome.material_override = sky_mat
	sky_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky_dome.extra_cull_margin = 16000.0
	scene_root.add_child(sky_dome)


static func _lin(col: Color) -> Vector3:
	var l := col.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


## Shadows flickered (Matt, 2026-12-20): the sun turns about 0.006 degrees
## a frame at speed 1, and Godot snaps its shadow map's texel grid in light
## space measured from the world's origin. Turning the light slides that
## grid under the ground by the ground's distance from the origin along the
## sun's rays times the angle, so the stair-steps of every shadow edge
## crawled each frame. Holding the light and stepping it every 0.5 degrees
## stopped the crawl but made the shadows jump (Matt, same day).
##
## The locked turn of item-202 still flickered on Matt's laptop beside the
## Viewing Tower (2026-12-20, recording): the dappled shadows of a lattice
## close to the eye shift with any turn of the light, about any axis. So the
## light also holds still while the view does, letting the sun get ahead by
## up to SUN_LAG_DEG (about 5 s at speed 1: the 480 s day turns the sun about
## 0.375 degrees a second), and takes that up at SUN_CATCH_DEG_S while the
## view moves, when the picture changes anyway. Past the lag it follows the
## sun every frame without steps, turning about the axis from the world's
## origin through the ground the view looks at (P) where it can: such a turn
## leaves P's place on Godot's texel grid, which is snapped from the origin,
## exactly as it was, so the stair-steps near P do not crawl. Near the
## horizon the lag shrinks to nothing, so the held light never sets before
## the sun's disc. Walk mode's sharp near map (WALK_SPLIT) does the rest.
## `--sun-lock 0` turns the light with the sun every frame.
const SUN_LAG_DEG := 2.0
## Just above Godot's 0.001 switch for the fog's sun glow (see _light).
const SUN_SCATTER_FLOOR := 0.002
const SUN_CATCH_DEG_S := 1.0 # taken up a second while the view moves
const SUN_CAM_MOVE := 0.3 # meters a second
const SUN_CAM_TURN_DEG := 3.0 # degrees a second
var sun_basis := Basis()
var sun_locked := false
var sun_cam_last := Transform3D()
var sun_dir_last := Vector3.ZERO
var ground_at := Vector2.INF
var ground_y := 0.0


## The light's basis for the true direction toward the sun `dir`.
func _shadow_basis(dir: Vector3, delta: float) -> Basis:
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	var fresh := Basis.looking_at(-dir, up).orthonormalized()
	var lock_on := String(args.get("sun-lock", "1")) != "0"
	if not lock_on or not sun_locked or shadow_level <= 0 or cam == null:
		sun_locked = lock_on and shadow_level > 0 and cam != null
		sun_basis = fresh
		sun_dir_last = dir
		if cam != null:
			sun_cam_last = cam.global_transform
		return fresh
	var xf := cam.global_transform
	var dt := maxf(delta, 1.0 / 240.0)
	var moving := xf.origin.distance_to(sun_cam_last.origin) > SUN_CAM_MOVE * dt \
			or (-xf.basis.z).angle_to(-sun_cam_last.basis.z) > deg_to_rad(SUN_CAM_TURN_DEG) * dt
	sun_cam_last = xf
	var n := sun_shadow.cascades.size() if sun_shadow.active() else (4 if shadow_mode(shadow_level, shadow_walking) == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS else 2)
	var dist := SunShadow.split_distances(cam, sun, n)
	var p := SunShadow.look_point(xf, 0.5 * dist[n], _ground_under(xf.origin))
	var step := dir.angle_to(sun_dir_last) if sun_dir_last != Vector3.ZERO else 0.0
	sun_dir_last = dir
	# No lag with the sun within 4 degrees of the horizon.
	var lag := deg_to_rad(SUN_LAG_DEG) * clampf((dir.y - 0.02) / 0.05, 0.0, 1.0)
	var next := lock_turn(sun_basis, dir, p, lag, deg_to_rad(SUN_CATCH_DEG_S) * dt if moving else 0.0, step)
	sun_basis = fresh if next == Basis() else next
	return sun_basis


## `prev` as it is while it is no more than `max_lag` radians from `dir` and
## nothing is to be caught up. Otherwise turned toward `dir` about the axis
## from the origin through `p`, so `p` keeps its light-space x and y, and
## then straight toward `dir` until it is `catch_up` radians nearer but no
## more than `max_lag` behind. `step` is how far the sun itself turned since the last
## frame. Basis() after a jump of the sun (a time skip, a load).
static func lock_turn(prev: Basis, dir: Vector3, p: Vector3, max_lag: float, catch_up: float, step: float) -> Basis:
	var z := prev.z
	if z.angle_to(dir) > max_lag + deg_to_rad(3.0) or p.length() < 1.0:
		return Basis()
	if catch_up <= 0.0 and z.angle_to(dir) <= max_lag:
		return prev
	var axis := z.cross(dir)
	var s := axis.length()
	var out := prev
	if s > 1e-12:
		var want := axis / s * atan2(s, z.dot(dir))
		var a := p.normalized()
		var side := a.cross(z)
		var side2 := side.length_squared()
		if side2 > 1e-6:
			# The turn about `a` that brings z nearest the turn wanted. Where
			# `a` lies near the sun's rays it is mostly a roll about z, which
			# keeps p but swings the grid around it, so it is held to twice
			# the sun's own step this frame and the lag takes the rest.
			var angle := want.cross(z).dot(side) / side2
			out = _turned(prev, a * clampf(angle, -2.0 * step, 2.0 * step))
	var lag := out.z.angle_to(dir)
	var keep := minf(max_lag, maxf(0.0, lag - catch_up))
	if lag > keep:
		var rest := out.z.cross(dir)
		if rest.length() > 1e-12:
			out = _turned(out, rest.normalized() * (lag - keep))
	return out.orthonormalized()


## The lowest ground of the smallest terrain chunk under `at` (0 if none):
## a rough floor for the view's look point. Kept until the eye moves 8 m or
## the terrain changes.
func _ground_under(at: Vector3) -> float:
	var xz := Vector2(at.x, at.z)
	if xz.distance_to(ground_at) < 8.0:
		return ground_y
	ground_at = xz
	ground_y = 0.0
	var best := INF
	for node in terrain_chunks:
		if not is_instance_valid(node) or node.mesh == null:
			continue
		var box := node.global_transform * node.mesh.get_aabb()
		var area := box.size.x * box.size.z
		if area < best and at.x >= box.position.x and at.x <= box.end.x and at.z >= box.position.z and at.z <= box.end.z:
			best = area
			ground_y = box.position.y
	return ground_y


static func _turned(b: Basis, turn: Vector3) -> Basis:
	var angle := turn.length()
	if angle < 1e-12:
		return b
	return Basis(turn / angle, angle) * b


## 0.3.1's _update_sky (scripts/main.gd): sun energy and color through the
## day, ambient sky and ground tints, fog and the painted sky. The sun's
## direction is Zig's, so shadows fall where the Zig world puts them.
func _light(c: PackedFloat32Array, delta: float) -> void:
	var at_title := c.size() > 60 and c[60] > 0.5
	if at_title:
		sky_dome.visible = false
		env.fog_enabled = false
		env.tonemap_exposure = 1.0
		env.background_color = Color(10.0 / 255.0, 15.0 / 255.0, 13.0 / 255.0)
		var studio_dir := Vector3(0.45, 0.78, 0.44).normalized()
		sun.global_transform = Transform3D(Basis.looking_at(-studio_dir, Vector3.UP), Vector3.ZERO)
		sun_locked = false
		sun.visible = true
		sun.light_energy = 1.0
		sun.light_color = Color("#fff0d8")
		RenderingServer.global_shader_parameter_set("amb_sky", _lin(Color(0.86, 0.80, 0.70)) * 0.95)
		RenderingServer.global_shader_parameter_set("amb_ground", _lin(Color(0.62, 0.56, 0.46)) * 0.85)
		var studio_away := -sun.global_basis.z
		studio_away.y = 0.0
		RenderingServer.global_shader_parameter_set("fill_dir", studio_away.normalized() if studio_away.length() > 0.01 else Vector3.FORWARD)
		sky_key = Vector4(-1, -1, -1, -1)
		return
	var t := clampf(c[53], 0.0, 1.0)
	var deep := clampf(c[68], 0.0, 1.0)
	# Twilight and deep night come from Zig (policy.zig nightAt, its only copy).
	var night_in := clampf(c[67], 0.0, 1.0)
	var cloud := clampf(c[36], 0.0, 1.0)
	var storm := clampf(c[37], 0.0, 1.0)
	var flash := clampf(c[43], 0.0, 1.0)
	var effects_q := int(c[66]) if c.size() > 66 else int(c[59])
	var vr_setting := clampi(int(c[63]), 0, 3) if c.size() > 63 else clampi(int(c[59]), 0, 3)
	var indoors := c[17] <= -60.0
	sky_dome.visible = not indoors
	env.fog_enabled = true
	var night := maxf(night_in, deep)
	var sun_k := 1.0 - night
	var dir := Vector3(c[28], c[29], c[30])
	if dir.length() < 0.01:
		dir = Vector3(-0.46, 0.82, 0.34)
	dir = dir.normalized()
	sun.global_transform = Transform3D(_shadow_basis(dir, delta), Vector3.ZERO)
	var e := sin(t * PI)
	var golden := 1.0 - smoothstep(0.0, 0.22, t) + smoothstep(0.78, 1.0, t)
	var dim := 1.0 - 0.3 * cloud - 0.4 * storm
	sun.light_energy = ((0.62 + 0.38 * e) * dim + flash * 1.5) * sun_k
	sun.light_color = Color("#fff0d8").lerp(Color("#ffc27a"), golden).lerp(Color(0.78, 0.76, 0.84), cloud)
	var amb := (1.0 - 0.25 * storm) * (0.75 + 0.25 * e) * (1.0 + 0.9 * night) + flash * 1.2
	var amb_sky := Color(0.62, 0.7, 0.84).lerp(Color(0.5, 0.56, 0.82), 0.6).lerp(Color(0.64, 0.52, 0.56), golden * 0.45).lerp(Color(0.58, 0.56, 0.66), cloud * 0.7)
	var amb_ground := Color(0.5, 0.46, 0.36).lerp(Color(0.56, 0.44, 0.3), 0.6).lerp(Color(0.58, 0.40, 0.24), golden * 0.55)
	if night > 0.0:
		amb_sky = amb_sky.lerp(Color(0.46, 0.56, 0.74), night * 0.8)
		amb_ground = amb_ground.lerp(Color(0.40, 0.38, 0.46), night * 0.8)
	if deep > 0.0:
		# 0.3.1's Settings.night_share(): the "Nights in a reserve" setting,
		# camera.graphics.w (Dark, Moonlit, Bright, Very bright).
		amb *= lerpf(1.0, NIGHT_SHARES[clampi(int(c[35] + 0.5), 0, 3)], deep)
		amb_sky = amb_sky.lerp(Color(0.42, 0.55, 0.76), deep)
		amb_ground = amb_ground.lerp(Color(0.34, 0.38, 0.48), deep)
	var amb_top := _lin(amb_sky) * 1.15 * amb
	var amb_bot := _lin(amb_ground) * 1.45 * amb
	RenderingServer.global_shader_parameter_set("amb_sky", amb_top)
	RenderingServer.global_shader_parameter_set("amb_ground", amb_bot)
	var away := -sun.global_basis.z
	away.y = 0.0
	RenderingServer.global_shader_parameter_set("fill_dir", (away.normalized() if away.length() > 0.01 else Vector3.FORWARD) * sun_k)
	sun.visible = not indoors
	env.tonemap_exposure = 1.0 if indoors else lerpf(1.0, 0.90, deep)
	if indoors:
		amb_top = _lin(Color(0.86, 0.78, 0.66))
		amb_bot = _lin(Color(0.72, 0.62, 0.48))
		RenderingServer.global_shader_parameter_set("amb_sky", amb_top)
		RenderingServer.global_shader_parameter_set("amb_ground", amb_bot)
		RenderingServer.global_shader_parameter_set("fill_dir", Vector3(0.3, 0.0, 0.95).normalized() * 0.5)
	if far_tree_mat != null:
		far_tree_mat.set_shader_parameter("sun_dir", dir)
		far_tree_mat.set_shader_parameter("sun_color", Vector3.ZERO if indoors else _lin(sun.light_color) * sun.light_energy)
		far_tree_mat.set_shader_parameter("ambient_top", amb_top)
		far_tree_mat.set_shader_parameter("ambient_bot", amb_bot)
		far_tree_mat.set_shader_parameter("night_amt", 0.0 if indoors else night)
	# 0.3.1's density is 0.35 / view distance (Settings.VIEW_M).
	var view := FOG_VIEW_031[vr_setting]
	# 0.3.1's camera stopped at 260 m, so its fog never covered the park more
	# thickly than that. Zoomed out farther (0.5.0's far zoom), thin the fog
	# so the ground looked at gets no more haze than at 260 m. Otherwise the
	# whole island washes out in fog color, most of all in the warm light of
	# morning and evening.
	var fwd := Vector3(c[44], c[45], c[46])
	var reach := 0.0
	if fwd.y < -0.05:
		reach = maxf(0.0, c[17]) / -fwd.y
	var thin := minf(1.0, FOG_REACH_031 / reach) if reach > FOG_REACH_031 else 1.0
	env.fog_density = 0.35 / view * (1.0 + 4.0 * storm) * thin
	env.fog_height_density = 0.0 if indoors else 0.005 * (1.0 + 2.0 * storm)
	# Godot 4.7 builds every scene shader twice, with and without the fog's
	# sun glow (USE_SUN_SCATTER, on above 0.001). Turning it off at dusk
	# recompiled everything in view a few game seconds before each autosave
	# (Matt, 2026-12-20: "hitching several seconds prior to the autosave
	# every day"; 7 to 17 s a time under software GL). Fade it to a floor
	# instead: once the sun is down it adds nothing anyway.
	env.fog_sun_scatter = 0.0 if indoors else maxf(SUN_SCATTER_FLOOR, 0.22 * smoothstep(0.0, 0.05, sun_k))
	wind = lerpf(wind, 0.7 + 0.8 * cloud + 2.2 * storm, minf(1.0, delta * 0.5))
	RenderingServer.global_shader_parameter_set("wind_strength", wind)
	var cloud_k := 0.0 if effects_q <= 0 else clampf(0.18 + 0.25 * cloud - 0.4 * storm, 0.0, 0.5)
	RenderingServer.global_shader_parameter_set("cloud_shadow", cloud_k)
	cloud_offset += Vector2(0.004, 0.0025) * delta * (1.0 + wind)
	RenderingServer.global_shader_parameter_set("cloud_offset", cloud_offset)
	sky_mat.set_shader_parameter("sun_dir", dir)
	sky_mat.set_shader_parameter("sun_glow", sun_k)
	# Set each frame, ahead of the cached sky colors: a flash lasts a moment.
	sky_mat.set_shader_parameter("flash", flash)
	var mix := cloud * 0.6 + storm * 0.4
	# 0.3.1's dsky = deep * (1.0 - 0.12 * night_light): brighter nights, a less dark sky.
	var dsky := deep * (1.0 - 0.12 * clampf(roundf(c[35]), 0.0, 3.0))
	var key := Vector4(mix, golden, night, dsky)
	if key.distance_to(sky_key) < 0.01:
		return
	sky_key = key
	var gray := Color(0.50, 0.48, 0.58).lerp(Color(0.34, 0.32, 0.42), storm)
	var top := Color("#4f7aa3").lerp(Color(0.24, 0.34, 0.50), golden * 0.4)
	var mid := Color("#9db8c8").lerp(Color(0.72, 0.62, 0.52), golden * 0.35)
	var horizon := Color("#ecdcbc").lerp(Color(0.98, 0.74, 0.50), golden * 0.55)
	top = top.lerp(gray, mix)
	mid = mid.lerp(gray.lightened(0.08), mix)
	horizon = horizon.lerp(gray.lightened(0.12), mix)
	var cover := clampf(0.36 + 0.5 * cloud + 0.3 * storm, 0.0, 0.95)
	var lit := Color("#f6ead2").lerp(Color(1.0, 0.82, 0.62), golden * 0.55).lerp(gray.lightened(0.28), mix)
	var dark := Color("#9d9ab3").lerp(Color(0.48, 0.40, 0.52), golden * 0.45).lerp(gray.darkened(0.15), mix)
	if night > 0.0:
		top = top.lerp(Color(0.08, 0.12, 0.24), night * 0.8)
		mid = mid.lerp(Color(0.14, 0.16, 0.28), night * 0.75)
		horizon = horizon.lerp(Color(0.34, 0.30, 0.44), night * 0.7)
		lit = lit.lerp(Color(0.38, 0.38, 0.50), night * 0.75)
		dark = dark.lerp(Color(0.18, 0.18, 0.28), night * 0.75)
	if dsky > 0.0:
		top = top.lerp(Color(0.03, 0.045, 0.09), dsky)
		mid = mid.lerp(Color(0.04, 0.05, 0.10), dsky)
		horizon = horizon.lerp(Color(0.07, 0.08, 0.14), dsky)
		lit = lit.lerp(Color(0.14, 0.15, 0.22), dsky)
		dark = dark.lerp(Color(0.05, 0.055, 0.09), dsky)
	sky_mat.set_shader_parameter("top_col", top)
	sky_mat.set_shader_parameter("mid_col", mid)
	sky_mat.set_shader_parameter("horizon_col", horizon)
	sky_mat.set_shader_parameter("cloud_lit", lit)
	sky_mat.set_shader_parameter("cloud_dark", dark)
	sky_mat.set_shader_parameter("sun_col", sun.light_color)
	sky_mat.set_shader_parameter("cover", cover)
	if water_mat != null:
		water_mat.set_shader_parameter("top_col", Vector3(top.r, top.g, top.b))
		water_mat.set_shader_parameter("mid_col", Vector3(mid.r, mid.g, mid.b))
		water_mat.set_shader_parameter("horizon_col", Vector3(horizon.r, horizon.g, horizon.b))
		water_mat.set_shader_parameter("cloud_lit", Vector3(lit.r, lit.g, lit.b))
		water_mat.set_shader_parameter("cloud_dark", Vector3(dark.r, dark.g, dark.b))
		water_mat.set_shader_parameter("cover", cover)
	env.background_color = horizon
	env.fog_light_color = Color(0.64, 0.66, 0.78).lerp(Color(0.86, 0.70, 0.52), golden * 0.25).lerp(gray, mix).lerp(Color(0.28, 0.28, 0.40), night * 0.7).lerp(Color(0.07, 0.08, 0.14), dsky)


## 0.3.1's Tex.clouds: soft tiling noise for cloud shadows and the sky.
func _clouds() -> ImageTexture:
	var s := 256
	var billow := _noise(s, 0.012, 5, 71)
	var broad := _noise(s, 0.007, 2, 72)
	var data := PackedByteArray()
	data.resize(s * s * 2)
	for i in s * s:
		data[i * 2] = billow[i]
		data[i * 2 + 1] = broad[i]
	var img := Image.create_from_data(s, s, false, Image.FORMAT_RG8, data)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _noise(size: int, freq: float, octaves: int, seed_value: int) -> PackedByteArray:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = seed_value
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.fractal_octaves = octaves
	var img := n.get_seamless_image(size, size, false, false, 0.2, true)
	img.convert(Image.FORMAT_L8)
	return img.get_data()


# --- Uploads ------------------------------------------------------------------

func _take_textures() -> void:
	var list: PackedInt32Array = host.new_textures()
	for i in range(0, list.size(), 3):
		var id := list[i]
		var pixels: PackedByteArray = host.texture_pixels(id)
		if pixels.size() != list[i + 1] * list[i + 2] * 4:
			continue
		var img := Image.create_from_data(list[i + 1], list[i + 2], false, Image.FORMAT_RGBA8, pixels)
		img.generate_mipmaps()
		textures[id] = ImageTexture.create_from_image(img)
	for id in host.released_meshes():
		var prefix := "%d:" % id
		for key in parts.keys():
			if key.begins_with(prefix):
				parts.erase(key)
		for slot in slot_by_id:
			if slot != null and slot.mesh == id:
				if slot.has("inst"):
					RenderingServer.free_rid(slot.inst)
				if slot.has("cinst"):
					RenderingServer.free_rid(slot.cinst)
				if slot.has("mm"):
					RenderingServer.free_rid(slot.mm)
				slots.erase(slot.key)
				slot_by_id[slot.id] = null
				host.model_slot_drop(slot.id)


func _take_atlas() -> void:
	var info: PackedInt32Array = host.atlas_info()
	if info.size() < 8:
		return
	if info[0] != atlas_serial and info[1] > 0 and info[2] > 0:
		var apx: PackedByteArray = host.atlas_pixels()
		if apx.size() == info[1] * info[2] * 4:
			atlas_serial = info[0]
			var atlas_img := Image.create_from_data(info[1], info[2], false, Image.FORMAT_RGBA8, apx)
			atlas_img.generate_mipmaps()
			if atlas_tex == null:
				atlas_tex = ImageTexture.create_from_image(atlas_img)
			else:
				atlas_tex.set_image(atlas_img)
			hud_mat.set_shader_parameter("atlas_tex", atlas_tex)
	# The map has a texture of its own: in the artwork atlas, every map
	# change sent all 32 MB of the atlas again. zig_hud.gdshader draws it
	# where the artwork's coordinates fall on the map's square.
	if info[3] != minimap_serial and info[5] > 0 and info[1] > 0 and info[2] > 0:
		var mpx: PackedByteArray = host.minimap_pixels()
		if mpx.size() == info[5] * info[5] * 4:
			minimap_serial = info[3]
			var m_img := Image.create_from_data(info[5], info[5], false, Image.FORMAT_RGBA8, mpx)
			m_img.generate_mipmaps()
			if minimap_tex != null and minimap_tex.get_width() == info[5]:
				minimap_tex.update(m_img)
			else:
				minimap_tex = ImageTexture.create_from_image(m_img)
				hud_mat.set_shader_parameter("map_tex", minimap_tex)
				hud_mat.set_shader_parameter("map_rect", Vector4(0.0, float(info[4]) / info[2], float(info[5]) / info[1], float(info[5]) / info[2]))
	if info[6] != pasture_serial and info[7] > 0:
		var ppx: PackedByteArray = host.pasture_pixels()
		if ppx.size() == info[7] * info[7] * 2:
			pasture_serial = info[6]
			var p_img := Image.create_from_data(info[7], info[7], false, Image.FORMAT_RG8, ppx)
			if pasture_tex == null:
				pasture_tex = ImageTexture.create_from_image(p_img)
			elif pasture_tex.get_width() == info[7] and pasture_tex.get_height() == info[7]:
				pasture_tex.update(p_img)
			else:
				pasture_tex.set_image(p_img)
			RenderingServer.global_shader_parameter_set("graze_tex", pasture_tex)


func _draw_overlays() -> void:
	var counts: PackedInt32Array = host.overlay_counts()
	if counts.size() < 2:
		return
	var hud_start := counts[0]
	var total := counts[1]
	if hud_start > 0:
		var wv: PackedVector3Array = host.world_overlay_vec3(0)
		var wn: PackedVector3Array = host.world_overlay_vec3(1)
		var wc: PackedFloat32Array = host.world_overlay_colors()
		var wn4: PackedFloat32Array = host.world_overlay_normals4()
		if wv.size() > 0 and wn.size() == wv.size() and wc.size() == wv.size() * 4 and wn4.size() == wv.size() * 4:
			var wm := ArrayMesh.new()
			var warr := []
			warr.resize(Mesh.ARRAY_MAX)
			warr[Mesh.ARRAY_VERTEX] = wv
			warr[Mesh.ARRAY_NORMAL] = wn
			warr[Mesh.ARRAY_CUSTOM0] = wc
			warr[Mesh.ARRAY_CUSTOM1] = wn4
			var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
			wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, warr, [], {}, flags)
			wm.surface_set_material(0, overlay_mat)
			world_overlay.mesh = wm
			world_overlay.visible = true
		else:
			world_overlay.mesh = null
			world_overlay.visible = false
	else:
		world_overlay.mesh = null
		world_overlay.visible = false
	if total > hud_start:
		var vp_size := _viewport().get_visible_rect().size
		var hv: PackedVector2Array = host.hud_vertices(vp_size.x, vp_size.y)
		var hu: PackedVector2Array = host.hud_uvs()
		var hc: PackedColorArray = host.hud_colors()
		if hv.size() > 0 and hu.size() == hv.size() and hc.size() == hv.size():
			var hm := ArrayMesh.new()
			var harr := []
			harr.resize(Mesh.ARRAY_MAX)
			harr[Mesh.ARRAY_VERTEX] = hv
			harr[Mesh.ARRAY_TEX_UV] = hu
			harr[Mesh.ARRAY_COLOR] = hc
			hm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, harr)
			hud_node.mesh = hm
			hud_node.visible = true
		else:
			hud_node.mesh = null
			hud_node.visible = false
	else:
		hud_node.mesh = null
		hud_node.visible = false


func _setup_audio() -> void:
	if DisplayServer.get_name() == "headless" or args.has("mute"):
		return
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = 44100.0
	stream.buffer_length = 0.1
	audio_player = AudioStreamPlayer.new()
	audio_player.stream = stream
	audio_player.autoplay = true
	add_child(audio_player)
	audio_player.play()
	audio_playback = audio_player.get_stream_playback()


func _pump_audio() -> void:
	if audio_player == null or host == null:
		return
	if audio_playback == null:
		audio_playback = audio_player.get_stream_playback()
	if audio_playback == null:
		return
	var avail := mini(audio_playback.get_frames_available(), 4096)
	if avail > 0:
		var pcm: PackedVector2Array = host.audio(avail)
		if pcm.size() > 0:
			audio_playback.push_buffer(pcm)


func _poll_host_requests() -> void:
	if host == null:
		return
	var headless := DisplayServer.get_name() == "headless"
	var clip: PackedByteArray = host.take_clipboard()
	if clip.size() > 0 and not headless:
		DisplayServer.clipboard_set(clip.get_string_from_utf8())
	var url: PackedByteArray = host.take_open_url()
	if url.size() > 0 and not headless:
		OS.shell_open(url.get_string_from_utf8())
	if host.take_choose_file() != 0 and not headless:
		if OS.has_feature("web"):
			_web_open_file()
		else:
			_open_file_dialog()


func _open_file_dialog() -> void:
	if file_dialog != null:
		file_dialog.popup_centered_ratio(0.6)
		return
	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.add_filter("*.save ; Dinosaur Park Save")
	file_dialog.file_selected.connect(func(path: String) -> void:
		if host != null:
			host.drop_file(path.to_utf8_buffer()))
	add_child(file_dialog)
	file_dialog.popup_centered_ratio(0.6)


func warm_all_parts() -> void:
	if host == null or DisplayServer.get_name() == "headless":
		return
	if args.has("inputdiff") or args.has("session_check") or args.has("flow_check") or args.has("m3_check") or args.has("shots") or args.has("rendercount"):
		return
	var triples: PackedInt32Array = host.all_parts()
	for i in range(0, triples.size() - 2, 3):
		_part(triples[i], triples[i + 1], triples[i + 2])


func _part(mesh: int, first: int, count: int) -> ArrayMesh:
	var key := "%d:%d:%d" % [mesh, first, count]
	if parts.has(key):
		return parts[key]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = host.part_vec3(mesh, first, count, 0)
	arrays[Mesh.ARRAY_NORMAL] = host.part_vec3(mesh, first, count, 1)
	arrays[Mesh.ARRAY_TEX_UV] = host.part_vec2(mesh, first, count, 2)
	arrays[Mesh.ARRAY_TEX_UV2] = host.part_vec2(mesh, first, count, 3)
	arrays[Mesh.ARRAY_COLOR] = host.part_colors(mesh, first, count)
	arrays[Mesh.ARRAY_CUSTOM0] = host.part_vec4(mesh, first, count, 5)
	arrays[Mesh.ARRAY_CUSTOM1] = host.part_vec4(mesh, first, count, 6)
	arrays[Mesh.ARRAY_INDEX] = host.part_indices(mesh, first, count)
	var m := ArrayMesh.new()
	if (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		parts[key] = m
		return m
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	parts[key] = m
	return m


## A ground chunk's visual layers. With our own sun shadow a casting chunk
## gets a caster twin (a child drawing the same mesh with the depth-only
## zig_ground_caster.gdshader on the caster layer).
func _terrain_layers(node: MeshInstance3D) -> void:
	node.layers = 1
	var casts := sun_shadow.active() and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var twin: MeshInstance3D = node.get_meta("caster") if node.has_meta("caster") else null
	if twin == null and casts:
		twin = MeshInstance3D.new()
		twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		twin.material_override = ground_caster_mat
		twin.custom_aabb = node.custom_aabb
		twin.extra_cull_margin = node.extra_cull_margin
		node.add_child(twin)
		node.set_meta("caster", twin)
	if twin != null:
		twin.mesh = node.mesh
		twin.layers = SunShadow.CASTER_BIT if casts else 0
		twin.visible = casts


## A model slot's visual layers: with our own sun shadow its caster twin
## draws on the caster layer and a shadow-only slot shows nowhere else.
func _slot_layers(slot: Dictionary) -> void:
	var own := sun_shadow.active()
	var shadow_only: bool = slot.cast == RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	RenderingServer.instance_set_layer_mask(slot.inst, 0 if own and shadow_only else 1)
	if slot.has("cinst"):
		RenderingServer.instance_set_layer_mask(slot.cinst, SunShadow.CASTER_BIT if own else 0)


func _material(surface: int, d: PackedInt32Array, at: int) -> ShaderMaterial:
	var flags := d[at + 9]
	var style_bits := flags & (FLAG_GLASS | FLAG_CUTOUT | FLAG_HAS_ALBEDO | (3 << 8) | (3 << 10))
	var mat_key := "%d:%d" % [surface, style_bits]
	if materials.has(mat_key):
		return materials[mat_key]
	if params.size() < (surface + 1) * 8:
		params = host.params()
	var glass := (flags & FLAG_GLASS) != 0
	var cutout := (flags & FLAG_CUTOUT) != 0
	var mat := ShaderMaterial.new()
	if glass:
		mat.shader = glass_shader
	elif cutout:
		mat.shader = cutout_shader
	else:
		mat.shader = model_shader
	var p := surface * 8
	# A Vector4, not a Color: base_color is a plain vec4, and Godot 4.7 drops
	# a Color held for a vec4 when the material is duplicated (every slot
	# duplicates its material), so each model drew with the default white,
	# opaque factor: the bus and tour glass at alpha 1 instead of 0.04.
	mat.set_shader_parameter("base_color", Vector4(params[p], params[p + 1], params[p + 2], params[p + 3]))
	mat.set_shader_parameter("cutoff", params[p + 4])
	mat.set_shader_parameter("normal_amount", params[p + 5])
	mat.set_shader_parameter("orm_amount", params[p + 6])
	mat.set_shader_parameter("finish", (flags >> 8) & 3)
	mat.set_shader_parameter("world_mode", (flags >> 10) & 3)
	mat.set_shader_parameter("has_albedo", (flags & FLAG_HAS_ALBEDO) != 0)
	mat.set_shader_parameter("albedo_tex", textures.get(d[at + 6]))
	mat.set_shader_parameter("normal_tex", textures.get(d[at + 7]))
	mat.set_shader_parameter("orm_tex", textures.get(d[at + 8]))
	mat.set_shader_parameter("noise_tex", noise_tex)
	mat.set_shader_parameter("inst_tex", inst_tex)
	mat.set_shader_parameter("bones_tex", bones_tex)
	if not glass:
		mat.set_shader_parameter("surface_tex", surface_tex)
		mat.set_shader_parameter("scale_tex", scale_tex)
		mat.set_shader_parameter("scale_normal", scale_normal_tex)
	materials[mat_key] = mat
	return mat


func _upload_float_image(tex: ImageTexture, width: int, bytes: PackedByteArray, size: Vector2i) -> Vector2i:
	var rows := bytes.size() / (width * 16)
	if rows <= 0:
		return size
	var img := Image.create_from_data(width, rows, false, Image.FORMAT_RGBAF, bytes)
	if size != Vector2i(width, rows):
		tex.set_image(img)
	else:
		tex.update(img)
	return Vector2i(width, rows)


func _draw_models(c: PackedFloat32Array) -> void:
	if c[58] < 0.5:
		for id in host.model_slots_hide_all():
			_set_slot_shown(slot_by_id[id], false)
		return
	var d: PackedInt32Array = host.draws()
	var inst: PackedFloat32Array = host.instances()
	inst_size = _upload_float_image(inst_tex, 2048, host.instance_data(), inst_size)
	bones_size = _upload_float_image(bones_tex, 768, host.bones(), bones_size)
	RenderingServer.global_shader_parameter_set("model_seconds", c[54])
	model_uploads = 0
	# Only the slots that changed this frame (src/godot/model_slots.zig).
	var ops: PackedInt32Array = host.model_slots()
	for i in range(0, ops.size(), 3):
		var id := ops[i]
		var bits := ops[i + 1]
		var at := ops[i + 2] * 10
		if (bits & SLOT_NEW) != 0:
			_new_slot(id, d, at)
		var slot: Dictionary = slot_by_id[id]
		if slot.empty:
			continue
		if (bits & SLOT_HIDE) != 0:
			_set_slot_shown(slot, false)
			continue
		var start := d[at + 3]
		var mat: ShaderMaterial = slot.get("mat")
		if mat == null:
			# A new slot, or the materials were dropped (model_slots_dirty
			# then sends every slot's first row again).
			mat = _material(d[at + 5], d, at).duplicate()
			slot.mat = mat
			RenderingServer.instance_geometry_set_material_override(slot.inst, mat.get_rid())
			if slot.has("cinst"):
				var cmat: ShaderMaterial = mat.duplicate()
				cmat.shader = caster_cutout_shader if mat.shader == cutout_shader else caster_shader
				slot.cmat = cmat
				RenderingServer.instance_geometry_set_material_override(slot.cinst, cmat.get_rid())
		if (bits & SLOT_ALLOC) != 0:
			RenderingServer.multimesh_allocate_data(slot.mm, d[at + 4], RenderingServer.MULTIMESH_TRANSFORM_3D, false, false)
		if (bits & SLOT_ROWS) != 0:
			RenderingServer.multimesh_set_buffer(slot.mm, inst.slice(start * 12, (start + d[at + 4]) * 12))
			model_uploads += 1
		if (bits & SLOT_START) != 0:
			mat.set_shader_parameter("draw_start", start)
			if slot.has("cmat"):
				slot.cmat.set_shader_parameter("draw_start", start)
		if (bits & SLOT_SHOW) != 0:
			_set_slot_shown(slot, true)



## A model slot for draw `at` (its MultiMesh, instance and caster twin),
## known to the script by its key and to Zig by `id`. A part with no
## surfaces gets an empty slot that never draws.
func _new_slot(id: int, d: PackedInt32Array, at: int) -> void:
	var flags := d[at + 9]
	var shadow_only := (flags & FLAG_SHADOW_ONLY) != 0
	var no_shadow := (flags & FLAG_NO_SHADOW) != 0 or (flags & FLAG_GLASS) != 0
	var shadow_tag := 2 if shadow_only else (1 if no_shadow else 0)
	var style_bits := flags & (FLAG_GLASS | FLAG_CUTOUT | FLAG_HAS_ALBEDO | (3 << 8) | (3 << 10))
	var key := "%d:%d:%d:%d:%d:%d" % [d[at], d[at + 1], d[at + 2], d[at + 5], shadow_tag, style_bits]
	var slot := {id = id, key = key, mesh = d[at], empty = true}
	if id >= slot_by_id.size():
		slot_by_id.resize(id + 1)
	slot_by_id[id] = slot
	var part := _part(d[at], d[at + 1], d[at + 2])
	if part.get_surface_count() == 0:
		return
	slot.empty = false
	slot.mm = RenderingServer.multimesh_create()
	slot.inst = RenderingServer.instance_create()
	RenderingServer.multimesh_set_mesh(slot.mm, part.get_rid())
	RenderingServer.instance_set_base(slot.inst, slot.mm)
	RenderingServer.instance_set_scenario(slot.inst, scenario)
	var cast := RenderingServer.SHADOW_CASTING_SETTING_ON
	if shadow_only:
		cast = RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	elif no_shadow:
		cast = RenderingServer.SHADOW_CASTING_SETTING_OFF
	slot.cast = cast
	RenderingServer.instance_geometry_set_cast_shadows_setting(slot.inst, cast)
	if cast != RenderingServer.SHADOW_CASTING_SETTING_OFF:
		# The caster twin draws the same rows into our sun shadow maps
		# with a depth-only shader (--own-shadow, SunShadow).
		slot.cinst = RenderingServer.instance_create()
		RenderingServer.instance_set_base(slot.cinst, slot.mm)
		RenderingServer.instance_set_scenario(slot.cinst, scenario)
		RenderingServer.instance_geometry_set_cast_shadows_setting(slot.cinst, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	_slot_layers(slot)
	slots[key] = slot


func _set_slot_shown(slot, on: bool) -> void:
	if slot == null or slot.empty:
		return
	RenderingServer.instance_set_visible(slot.inst, on)
	if slot.has("cinst"):
		RenderingServer.instance_set_visible(slot.cinst, on)
	slot.shown = on


## Hides a slot outside the draw loop (gpu_cost.gd): Zig shows it again
## when it is next drawn.
func hide_slot(slot: Dictionary) -> void:
	RenderingServer.instance_set_visible(slot.inst, false)
	slot.shown = false
	host.model_slot_unshown(slot.id)


# --- Far trees ----------------------------------------------------------------

func _load_env_texture(filename: String) -> ImageTexture:
	var img := _load_env_image(filename)
	if img == null:
		return null
	if not img.is_compressed():
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _load_env_image(filename: String) -> Image:
	var base_dir := _resolve_base_dir()
	var exe_dir := OS.get_executable_path().get_base_dir()
	var candidates := [
		base_dir.path_join("assets/environment").path_join(filename),
		exe_dir.path_join("assets/environment").path_join(filename),
		exe_dir.path_join("../Resources/assets/environment").path_join(filename),
		exe_dir.path_join("../../../assets/environment").path_join(filename),
		ProjectSettings.globalize_path("res://..").path_join("assets/environment").path_join(filename),
	]
	for path: String in candidates:
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(path)
			if img != null and not img.is_empty():
				return img
	push_warning("Missing environment texture: " + filename)
	return null


# --- Ground detail (item-180) ---------------------------------------------------

const GROUND_DETAIL := ["grass", "dirt", "rock", "sand"]
var ground_detail_tex: Texture2DArray
var ground_detail_nrm: Texture2DArray
var ground_detail_tried := false


## Loads the close-up ground textures (assets/environment/ground/) into two
## texture arrays, once, the first time the ground is drawn at High or up
## (`fetch`), and gives them to the ground. The shader draws them on High and
## up with Surface detail on; without them it draws as before, so Low and
## Medium never pay for the load or the memory (about 22 MB).
func _setup_ground_detail(fetch: bool) -> void:
	if ground_mat == null:
		return
	if fetch and not ground_detail_tried:
		ground_detail_tried = true
		ground_detail_tex = _load_env_array(GROUND_DETAIL, "")
		ground_detail_nrm = _load_env_array(GROUND_DETAIL, "_n")
	var ok := ground_detail_tex != null and ground_detail_nrm != null
	for mat in [ground_mat, cover_mat]:
		mat.set_shader_parameter("detail_tex", ground_detail_tex)
		mat.set_shader_parameter("detail_nrm", ground_detail_nrm)
		mat.set_shader_parameter("detail_on", 1.0 if ok else 0.0)


func _load_env_array(names: Array, suffix: String) -> Texture2DArray:
	var images: Array[Image] = []
	for name: String in names:
		var img := _load_env_image("ground/%s%s.png" % [name, suffix])
		if img == null:
			return null
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		if not img.has_mipmaps():
			img.generate_mipmaps()
		images.append(img)
	var arr := Texture2DArray.new()
	if arr.create_from_images(images) != OK:
		push_warning("Ground detail textures do not match in size or format")
		return null
	return arr


func _setup_far_trees() -> void:
	far_views_tex = _load_env_texture("forest_views.png")
	far_normals_tex = _load_env_texture("forest_normals.jpg")
	far_tree_mesh = QuadMesh.new()
	far_tree_mat = ShaderMaterial.new()
	far_tree_mat.shader = far_tree_shader
	far_tree_mat.set_shader_parameter("views_tex", far_views_tex)
	far_tree_mat.set_shader_parameter("normals_tex", far_normals_tex)
	far_tree_mat.set_shader_parameter("noise_tex", noise_tex)
	far_tree_mesh.material = far_tree_mat
	far_tree_mm = MultiMesh.new()
	far_tree_mm.transform_format = MultiMesh.TRANSFORM_3D
	far_tree_mm.use_colors = false
	far_tree_mm.use_custom_data = false
	far_tree_mm.mesh = far_tree_mesh
	far_tree_inst = MultiMeshInstance3D.new()
	far_tree_inst.multimesh = far_tree_mm
	far_tree_inst.material_override = far_tree_mat
	far_tree_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	far_tree_inst.custom_aabb = AABB(Vector3(-8000.0, -500.0, -8000.0), Vector3(16000.0, 1000.0, 16000.0))
	far_tree_inst.extra_cull_margin = 16000.0
	far_tree_inst.visible = false
	scene_root.add_child(far_tree_inst)


## Changing the size of a texture the graphics card may still be drawing
## with made it wait 20 to 40 ms, each time the trees in view crossed a
## multiple of 512. So each height keeps its own texture, filled again when
## the height comes back. Past 32 rows (16,384 trees) heights go in steps of
## eight, which bounds the memory. The shader reads by tree number and never
## sees the empty rows.
func _upload_far_trees(bytes: PackedByteArray) -> void:
	const ROW := 1024 * 16
	var rows := bytes.size() / ROW
	if rows > 32:
		rows = (rows + 7) / 8 * 8
		bytes.resize(rows * ROW)
	var img := Image.create_from_data(1024, rows, false, Image.FORMAT_RGBAF, bytes)
	var tex: ImageTexture = far_tree_texs.get(rows)
	if tex == null:
		tex = ImageTexture.create_from_image(img)
		far_tree_texs[rows] = tex
	else:
		tex.update(img)
	far_tree_mat.set_shader_parameter("far_tree_tex", tex)


func _draw_far_trees(c: PackedFloat32Array) -> void:
	if far_tree_inst == null or far_tree_mm == null:
		return
	var at_title := c.size() > 60 and c[60] > 0.5
	if c[58] < 0.5 or at_title:
		far_tree_inst.visible = false
		if at_title and not far_tree_texs.is_empty():
			far_tree_mat.set_shader_parameter("far_tree_tex", null)
			far_tree_texs.clear()
		return
	var xforms: PackedFloat32Array = host.far_tree_transforms()
	var count := xforms.size() / 12
	if count <= 0:
		far_tree_inst.visible = false
		return
	var fbytes: PackedByteArray = host.far_tree_data()
	if fbytes.size() > 0:
		_upload_far_trees(fbytes)
	if far_tree_mm.instance_count != count:
		far_tree_mm.instance_count = count
	far_tree_mm.buffer = xforms
	far_tree_mat.set_shader_parameter("wind_time", c[54])
	# One baked view a pixel below High's surface detail (zig_tree_far.gdshader).
	var surface_q := int(c[64]) if c.size() > 64 else int(c[59])
	far_tree_mat.set_shader_parameter("views", 4 if surface_q >= 2 else 1)
	far_tree_inst.visible = true


# --- Terrain ------------------------------------------------------------------

func _clear_terrain_chunks() -> void:
	ground_at = Vector2.INF
	for arr in [terrain_chunks, cover_chunks, water_chunks]:
		for node: MeshInstance3D in arr:
			if node != null and is_instance_valid(node):
				node.mesh = null
				if node.get_parent() != null:
					node.get_parent().remove_child(node)
				node.free()
		arr.clear()
	cover_chunk_aabbs.clear()
	chunk_nodes.clear()
	terrain_waiting.clear()
	terrain_vis_mode = -1
	cover_boxes_dirty = true


func _take_terrain() -> void:
	var r: PackedInt32Array = host.terrain_ranges()
	var tex_changed := false
	if r.size() >= 6 and r[5] > 0 and land_tex == null:
		var img := Image.create_from_data(r[5], r[5], false, Image.FORMAT_RGBA8, host.land_paint())
		img.generate_mipmaps()
		land_tex = ImageTexture.create_from_image(img)
		tex_changed = true
	if r.size() >= 5 and r[4] != shore_serial and r[3] > 0:
		shore_serial = r[4]
		shore_tex = ImageTexture.create_from_image(Image.create_from_data(r[3], r[3], false, Image.FORMAT_RGBA8, host.shore_pixels()))
		tex_changed = true
	var serial: int = host.terrain_serial()
	var created := false
	if ground_mat == null:
		ground_mat = ShaderMaterial.new()
		ground_mat.shader = ground_solid_shader
		cover_mat = ShaderMaterial.new()
		cover_mat.shader = ground_shader
		water_mat = ShaderMaterial.new()
		water_mat.shader = water_shader
		ground_mat.set_shader_parameter("ground_tex", ground_tex)
		cover_mat.set_shader_parameter("ground_tex", ground_tex)
		ground_mat.set_shader_parameter("ground_style", ground_style)
		cover_mat.set_shader_parameter("ground_style", ground_style)
		# The ground noise's hash lattice (item-174): one filtered fetch in
		# place of four hashes, paid in both of Medium's passes.
		var side: int = host.ground_hash_side()
		if ground_hash_tex == null:
			ground_hash_tex = ImageTexture.create_from_image(Image.create_from_data(side, side, false, Image.FORMAT_RH, host.ground_hash()))
		for mat in [ground_mat, cover_mat]:
			mat.set_shader_parameter("hash_tex", ground_hash_tex)
			mat.set_shader_parameter("hash_origin", float(host.ground_hash_origin()))
			mat.set_shader_parameter("hash_side", float(side))
		water_mat.set_shader_parameter("water_normal_tex", water_normal_tex)
		_setup_ground_detail(false)
		created = true
		terrain_param_key = []
		last_surface_detail = -1.0
		sky_key = Vector4(-1, -1, -1, -1)
	if created or tex_changed:
		for mat in [ground_mat, cover_mat, water_mat]:
			mat.set_shader_parameter("noise_tex", noise_tex)
			mat.set_shader_parameter("land_tex", land_tex)
			mat.set_shader_parameter("shore_tex", shore_tex)
	if serial == terrain_serial:
		_take_waiting_chunks()
		return
	terrain_serial = serial
	# The chunks still waiting have an old rev in chunk_nodes and come again.
	terrain_waiting.clear()
	var gradual: bool = host.terrain_gradual() != 0
	ground_at = Vector2.INF
	var t0 := Time.get_ticks_usec()
	# Keep every chunk whose vertices did not change (same key, same rev):
	# a terrain edit rebuilds only the few chunks it touched.
	var kept := {}
	var built := 0
	terrain_chunks.clear()
	cover_chunks.clear()
	cover_chunk_aabbs.clear()
	water_chunks.clear()
	var chunk_count: int = host.terrain_chunk_count()
	for i in chunk_count:
		var info: PackedInt32Array = host.terrain_chunk_info(i)
		if info.size() < 6 or info[1] <= 0:
			continue
		var layer := info[0]
		var unbounded := info[2] == 1
		var key := Vector4i(layer, info[2], info[3], info[4])
		var node: MeshInstance3D = null
		var old: Array = chunk_nodes.get(key, [])
		if not old.is_empty() and old[0] == info[5] and is_instance_valid(old[1]):
			node = old[1]
		elif gradual and layer != 1 and not old.is_empty() and is_instance_valid(old[1]):
			node = old[1]
			terrain_waiting.append([i, key, info[5]])
			info[5] = old[0]
		else:
			var m := _terrain_mesh(i, layer)
			if m == null:
				continue
			if not old.is_empty() and is_instance_valid(old[1]):
				node = old[1]
			else:
				node = MeshInstance3D.new()
				if unbounded:
					node.custom_aabb = AABB(Vector3(-8000.0, -500.0, -8000.0), Vector3(16000.0, 1000.0, 16000.0))
					node.extra_cull_margin = 16000.0
				scene_root.add_child(node)
			node.cast_shadow = _terrain_cast() if layer == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.mesh = m
			_terrain_layers(node)
			built += 1
		kept[key] = [info[5], node]
		if layer == 1:
			cover_chunks.append(node)
			cover_chunk_aabbs.append(node.mesh.get_aabb())
		elif layer == 2:
			water_chunks.append(node)
		else:
			terrain_chunks.append(node)
	for key in chunk_nodes:
		if not kept.has(key):
			var gone: MeshInstance3D = chunk_nodes[key][1]
			if is_instance_valid(gone):
				gone.mesh = null
				if gone.get_parent() != null:
					gone.get_parent().remove_child(gone)
				gone.free()
	chunk_nodes = kept
	terrain_vis_mode = -1
	cover_boxes_dirty = true
	if args.has("verbose") or args.has("sculpt_bench") or args.has("edit_bench"):
		print("TERRAIN chunks=%d rebuilt=%d ms=%.1f" % [chunk_count, built, (Time.get_ticks_usec() - t0) / 1000.0])


## The mesh of one terrain chunk, null when it has none.
func _terrain_mesh(i: int, layer: int) -> ArrayMesh:
	var verts: PackedVector3Array = host.terrain_chunk_vec3(i, 0)
	if verts.is_empty():
		return null
	var normals: PackedVector3Array = host.terrain_chunk_vec3(i, 1)
	var colors: PackedFloat32Array = host.terrain_chunk_colors(i)
	if normals.size() != verts.size() or colors.size() != verts.size() * 4:
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_CUSTOM0] = colors
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	m.surface_set_material(0, [ground_mat, cover_mat, water_mat][layer])
	return m


## A step of the lakes changes some 150 chunks of a Huge island by a few
## centimeters of water. Bring them in over the next frames, `WAIT_US` of
## each, instead of holding one frame for all of them.
func _take_waiting_chunks() -> void:
	const WAIT_US := 3000
	var until := Time.get_ticks_usec() + WAIT_US
	while not terrain_waiting.is_empty():
		var next: Array = terrain_waiting.pop_back()
		var key: Vector4i = next[1]
		var node: MeshInstance3D = chunk_nodes[key][1]
		var m := _terrain_mesh(next[0], key.x)
		if m != null and is_instance_valid(node):
			node.mesh = m
			_terrain_layers(node)
			chunk_nodes[key] = [next[2], node]
		if Time.get_ticks_usec() >= until:
			return


func _update_terrain(c: PackedFloat32Array) -> void:
	if ground_mat == null:
		return
	# Each node's visibility, and each setting below but the clock, is set
	# only when it changes (item-214): Huge has about 1,300 chunks.
	var graze_scale := c[61]
	if graze_scale != last_graze_scale:
		last_graze_scale = graze_scale
		RenderingServer.global_shader_parameter_set("graze_world", (1.0 / graze_scale) if graze_scale > 0.0 else 0.0)
	var at_title := c[60] > 0.5
	var mode := 0 if at_title else 1
	if mode != terrain_vis_mode:
		terrain_vis_mode = mode
		# At the title keep the ground so the studio floor (color.a == -7.0) draws.
		for node in terrain_chunks:
			node.visible = true
		for node in water_chunks:
			node.visible = not at_title
	var surface_q := int(c[64])
	var water_q := int(c[65])
	var detail := 0.0 if surface_q <= 0 else 1.0
	var clutter_q := clampi(int(round(c[33])), 0, 3)
	# The cover's reach (policy.zig CLUTTER_DIST, its only copy).
	var clutter_dist := c[71]
	var show_cover := not at_title and clutter_q > 0 and clutter_dist > 0.0
	_update_cover(c, clutter_dist, show_cover)
	if at_title:
		return
	var clutter_share: float = CLUTTER_DENSITY[clutter_q] / 4.0
	var gq := clampi(surface_q, 0, 2)
	# Ripples from Medium, the reflected bank from High (Matt, 2026-12-19).
	var wd := clampi(water_q, 0, 2)
	var key := [detail, clampf(c[38], 0.0, 1.0), clampf(c[37], 0.0, 1.0), c[26], clutter_dist, clutter_share, gq, ground_style, wd]
	if gq >= 2 and detail > 0.5 and not ground_detail_tried:
		_setup_ground_detail(true)
	var seconds := c[54]
	for mat in [ground_mat, cover_mat, water_mat]:
		mat.set_shader_parameter("seconds", seconds)
	if key == terrain_param_key:
		return
	terrain_param_key = key
	if detail != last_surface_detail:
		last_surface_detail = detail
		RenderingServer.global_shader_parameter_set("surface_detail", detail)
	RenderingServer.global_shader_parameter_set("dry_season", key[1])
	RenderingServer.global_shader_parameter_set("rain_amount", key[2])
	var cell_size := c[26]
	var blade_limit := maxf(1.0, clutter_dist)
	for mat in [ground_mat, cover_mat, water_mat]:
		mat.set_shader_parameter("cell_size", cell_size)
	for mat in [ground_mat, cover_mat]:
		mat.set_shader_parameter("blade_limit", blade_limit)
		mat.set_shader_parameter("clutter_dist", clutter_dist)
		mat.set_shader_parameter("clutter_share", clutter_share)
		mat.set_shader_parameter("ground_quality", gq)
		mat.set_shader_parameter("ground_style", ground_style)
	water_mat.set_shader_parameter("water_detail", wd)


## Shows the cover chunks within the clutter reach of the eye. Zig keeps
## each chunk's box and last state and returns only the chunks that changed.
func _update_cover(c: PackedFloat32Array, reach: float, show: bool) -> void:
	if cover_boxes_dirty:
		cover_boxes_dirty = false
		var boxes := PackedFloat32Array()
		boxes.resize(cover_chunk_aabbs.size() * 6)
		for i in cover_chunk_aabbs.size():
			var box: AABB = cover_chunk_aabbs[i]
			var e := box.end
			boxes[i * 6] = box.position.x
			boxes[i * 6 + 1] = box.position.y
			boxes[i * 6 + 2] = box.position.z
			boxes[i * 6 + 3] = e.x
			boxes[i * 6 + 4] = e.y
			boxes[i * 6 + 5] = e.z
		host.cover_vis_boxes(boxes)
	var eye := cam.global_position if cam != null else Vector3(c[16], c[17], c[18])
	var ops: PackedInt32Array = host.cover_vis(PackedFloat32Array([eye.x, eye.y, eye.z, reach, 1.0 if show else 0.0]))
	for op in ops:
		var i := op >> 1
		if i < cover_chunks.size():
			cover_chunks[i].visible = (op & 1) == 1


# --- Render count report ------------------------------------------------------

func _rendercount() -> void:
	for i in 4:
		_step(1.0 / 60.0)
		await RenderingServer.frame_post_draw
	var report := (host.kind_report() as PackedByteArray).get_string_from_utf8()
	var s: PackedInt32Array = host.stats()
	var far_n := far_tree_mm.instance_count if far_tree_mm != null and far_tree_inst != null and far_tree_inst.visible else 0
	var chunks := terrain_chunks.size() + cover_chunks.size() + water_chunks.size()
	print("RENDERCOUNT_JSON %s" % report)
	print("RENDERCOUNT_STATS adapter=\"%s\" zig_draws=%d zig_tris=%d instances=%d godot_draws=%d primitives=%d far_trees=%d chunks=%d" % [
		RenderingServer.get_video_adapter_name(), s[2], s[1], s[3],
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		far_n, chunks])
	var vp_rid := _viewport().get_viewport_rid()
	print("RENDERCOUNT_PASSES visible_draws=%d shadow_draws=%d visible_primitives=%d shadow_primitives=%d" % [
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME),
		RenderingServer.viewport_get_render_info(vp_rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)])
	get_tree().quit(0)


# --- Comparison pictures ------------------------------------------------------

## Each view: name, camera [x, y, z, distance, yaw, pitch] (radians, as
## the viewer's --camera and tests/fixtures/parity.json), fov, light_time,
## quality, ground, room, office.
func _shots() -> void:
	var views: Array = JSON.parse_string(FileAccess.get_file_as_string(args.views))
	var dir: String = args.shots
	DirAccess.make_dir_recursive_absolute(dir)
	for v in views:
		if v.has("ground"):
			var g_str := String(v.ground).to_lower()
			ground_style = 1 if (g_str == "031" or g_str == "1") else 0
		if v.has("quality"):
			host.set_quality(int(v.quality))
			materials.clear()
			for slot in slots.values():
				slot.erase("mat")
			host.model_slots_dirty()
		if v.get("office", false):
			host.set_view(PackedFloat32Array())
			var rc: int = host.enter_room("park_hq".to_utf8_buffer(), 1)
			if rc != 0:
				push_warning("Shot %s: enter_room('park_hq', 1) returned %d" % [String(v.name), rc])
		elif v.has("room"):
			host.set_view(PackedFloat32Array())
			var room_id := String(v.room)
			var sit := 1 if v.get("sit_office", false) else 0
			var rc: int = host.enter_room(room_id.to_utf8_buffer(), sit)
			if rc != 0:
				push_warning("Shot %s: enter_room('%s', %d) returned %d" % [String(v.name), room_id, sit, rc])
		else:
			var cam6: Array = v.get("camera", [])
			var view := PackedFloat32Array()
			if cam6.size() == 6:
				view = PackedFloat32Array([cam6[0], cam6[1], cam6[2], cam6[3], cam6[4], cam6[5], v.get("fov", 0.0), v.get("light_time", -1.0)])
			host.set_view(view)
		if v.has("light_time") and (v.get("office", false) or v.has("room")):
			host.set_light_time(float(v.light_time))
		if v.has("key"):
			press_key(String(v.key))
		# Test only: every Livestock Feeder lets its next animal out now.
		if v.get("feeder", false):
			host.feeder_bench(0)
		# Test only: raise the ground under the focus this many stamps.
		for k in int(v.get("sculpt", 0)):
			host.sculpt_bench(0)
			_step(1.0 / 60.0)
		var settle := int(v.get("frames", 4))
		var dt := 0.0 if v.get("freeze", false) else 1.0 / 60.0
		for i in settle:
			_step(dt)
			await RenderingServer.frame_post_draw
		# --shot-time N: average frame time over N frames, and the passes drawn.
		var timed := int(args.get("shot-time", "0"))
		if timed > 0:
			var t0 := Time.get_ticks_usec()
			for i in timed:
				_step(0.0)
				await RenderingServer.frame_post_draw
			print("SHOTTIME %s %.1f ms" % [String(v.name), float(Time.get_ticks_usec() - t0) / 1000.0 / timed])
			var vr := _viewport().get_viewport_rid()
			var own_draws := 0
			var own_prims := 0
			for cv in sun_shadow.cascades:
				own_draws += RenderingServer.viewport_get_render_info(cv.get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
				own_prims += RenderingServer.viewport_get_render_info(cv.get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
			print("SHOTPASS %s own_shadow_draws=%d own_shadow_prims=%d" % [String(v.name), own_draws, own_prims])
			print("SHOTPASS %s vis_draws=%d vis_prims=%d sh_draws=%d sh_prims=%d" % [String(v.name), RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME), RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME), RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME), RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)])
		if args.has("shadow-maps"):
			# --own-shadow cascades beside each shot (depth packed in RGB).
			for ci in sun_shadow.cascades.size():
				sun_shadow.cascades[ci].get_texture().get_image().save_png(dir.path_join("%s-cascade%d.png" % [v.name, ci]))
		var img := _viewport().get_texture().get_image()
		var path := dir.path_join("%s.png" % v.name)
		img.save_png(path)
		var s: PackedInt32Array = host.stats()
		print("SHOT %s adapter=\"%s\" zig_draws=%d zig_tris=%d instances=%d godot_draws=%d primitives=%d uploads=%d" % [path,
			RenderingServer.get_video_adapter_name(), s[2], s[1], s[3],
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), model_uploads])
	get_tree().quit()
