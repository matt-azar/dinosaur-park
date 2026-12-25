extends RefCounted
## Automated host verification checks invoked by host.gd:
##   --inputdiff PATH        record inputdiff output through Godot's input pipeline
##   --session_check DIR     run deterministic session checks and compare save digests
##   --flow_check            verify Title -> New Island (seed text_input) -> Save -> Title -> Continue -> WM close
##   --m3_check              verify M3 kind_report, far trees, lights, chunked terrain, rooms, and office CRT

## Keys by the names OS.find_keycode_from_string reads. Exact order from
## tools/inputdiff/record.gd:28-36.
const KEYS := [
	"Escape", "Tab", "Space", "Enter", "Backspace",
	"1", "2", "3", "4", "5", "0",
	"F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8",
	"M", "N", "V", "Home", "Q", "E", "R", "F", "G", "H", "I", "P", "K", "T", "U", "J",
	"L", "O", "X", "Delete", "B", "C", "Z", "Y", "PageUp", "PageDown", "Equal", "Minus",
	"W", "A", "S", "D", "Up", "Down", "Left", "Right",
	"Ctrl", "CapsLock", "Shift", "Alt",
]

## Player states in the order of tools/inputdiff/record.gd: the park, then
## the reserve, the camp and the two missions (`states` in
## src/integration/inputdiff_states.zig).
const STATES := [
	"overview", "overview.walk_tool", "overview.path_tool", "overview.fence_tool",
	"overview.place", "overview.menu", "overview.manager", "overview.finances",
	"overview.dinosaurs", "overview.staff", "overview.paleontology",
	"walk.third", "walk.first", "walk.crouch", "swim",
	"drive.ranger", "drive.maintenance", "drive.medic", "fly.air", "fly.ground",
	"room", "drive.moving", "ride.tour", "desk", "deck",
	"reserve.overview", "reserve.overview.window", "reserve.overview.menu",
	"reserve.walk.third", "reserve.walk.first", "reserve.walk.crouch", "reserve.walk.prone",
	"reserve.pack", "reserve.swim",
	"survival.walk.third", "survival.walk.first", "survival.walk.crouch", "survival.walk.prone",
	"survival.pack", "survival.room", "survival.menu",
	"mission.summit.walk.third", "mission.summit.walk.first", "mission.summit.walk.crouch",
	"mission.summit.walk.prone", "mission.summit.pack", "mission.summit.menu",
	"mission.rex.third", "mission.rex.first", "mission.rex.menu",
]


static func run_inputdiff(node: Node3D, out_path: String) -> void:
	if node.host.inputdiff_begin() != 0:
		node._quit("inputdiff_begin failed")
		return
	var out_bytes := PackedByteArray()
	for st: String in STATES:
		var st_utf8 := st.to_utf8_buffer()
		var first := true
		for k: String in KEYS:
			var head: PackedByteArray = node.host.inputdiff_prepare(st_utf8, 1 if first else 0)
			first = false
			out_bytes.append_array(head)
			if head.get_string_from_utf8().contains("SETUP\tFAILED"):
				break
			var code := OS.find_keycode_from_string(k)
			var down := InputEventKey.new()
			down.keycode = code
			down.physical_keycode = code
			down.pressed = true
			node.get_viewport().push_input(down)
			var up := InputEventKey.new()
			up.keycode = code
			up.physical_keycode = code
			up.pressed = false
			node.get_viewport().push_input(up)
			var tail: PackedByteArray = node.host.inputdiff_finish(st_utf8, k.to_utf8_buffer())
			out_bytes.append_array(tail)
	var dir := out_path.get_base_dir()
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		node.host.inputdiff_end()
		node._quit("Failed to open inputdiff output: " + out_path)
		return
	file.store_buffer(out_bytes)
	file.close()
	node.host.inputdiff_end()
	print("INPUTDIFF_GODOT wrote %d bytes to %s" % [out_bytes.size(), out_path])
	node.get_tree().quit(0)


static func run_session_check(node: Node3D, work_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(work_dir)
	var mode_arg := String(node.args.get("session_check_mode", "both"))
	var run_check := mode_arg == "both" or mode_arg == "check"
	var run_window := mode_arg == "both" or mode_arg == "window"
	var check_digest := ""
	var window_digest := ""
	if run_check:
		check_digest = await _run_session_mode(
			node,
			0,
			work_dir.path_join("godot-check.save"),
			work_dir.path_join("sdl-check.save"),
			"check"
		)
		if check_digest.is_empty():
			return
	if run_window:
		window_digest = await _run_session_mode(
			node,
			1,
			work_dir.path_join("godot-window.save"),
			work_dir.path_join("sdl-window.save"),
			"window"
		)
		if window_digest.is_empty():
			return
	if run_check:
		print("G2B_CHECK_DIGEST=%s" % check_digest)
	if run_window:
		print("G2B_WINDOW_DIGEST=%s" % window_digest)
	print("G2B PASS")
	node.get_tree().quit(0)


static func _run_session_mode(
	node: Node3D,
	mode: int,
	out_save_path: String,
	ref_save_path: String,
	label: String
) -> String:
	var rc: int = node.host.session_run_step(mode)
	if rc != 0:
		node._quit("G2B FAIL session_run_step(%d) returned %d: %s" % [mode, rc, (node.host.error_text() as PackedByteArray).get_string_from_utf8()])
		return ""
	node._render_current(0.0)
	await RenderingServer.frame_post_draw
	if node.host.save_world(out_save_path.to_utf8_buffer()) != 0:
		node._quit("G2B FAIL save_world failed for %s (%s)" % [label, out_save_path])
		return ""
	var digest := (node.host.world_digest() as PackedByteArray).get_string_from_utf8()
	if digest.is_empty():
		node._quit("G2B FAIL empty world_digest for %s" % label)
		return ""
	if FileAccess.file_exists(ref_save_path):
		var ref_digest := (node.host.digest_file(ref_save_path.to_utf8_buffer()) as PackedByteArray).get_string_from_utf8()
		if ref_digest != digest:
			node._quit("G2B FAIL %s digest mismatch: godot=%s sdl=%s" % [label, digest, ref_digest])
			return ""
	return digest


static func run_flow_check(node: Node3D) -> void:
	if node.host.at_title() != 1:
		node._quit("FLOW_CHECK FAIL expected title screen at boot")
		return
	await _pump(node, 2)
	var capture_dir := String(node.args.get("capture_dir", ""))
	if not capture_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(capture_dir)
		node.get_viewport().get_texture().get_image().save_png(capture_dir.path_join("m2-title.png"))
	if not node.click_ui("new"):
		node._quit("FLOW_CHECK FAIL missing UI action 'new'")
		return
	await _pump(node, 2)
	# A new park starts only after the player picks a park or a reserve.
	if node.click_ui("island_start"):
		node._quit("FLOW_CHECK FAIL the island opened before a park or reserve was picked")
		return
	if not node.click_ui("island_park"):
		node._quit("FLOW_CHECK FAIL missing UI action 'island_park'")
		return
	await _pump(node, 2)
	if not node.click_ui("island_sizes"):
		node._quit("FLOW_CHECK FAIL missing UI action 'island_sizes'")
		return
	await _pump(node, 2)
	if not node.click_ui("island_size_128"):
		node._quit("FLOW_CHECK FAIL missing UI action 'island_size_128'")
		return
	await _pump(node, 2)
	if not node.click_ui("island_edit"):
		node._quit("FLOW_CHECK FAIL missing UI action 'island_edit'")
		return
	await _pump(node, 2)
	if node.host.typing() != 1:
		node._quit("FLOW_CHECK FAIL expected typing() == 1 on island_edit")
		return
	var seed_text := "12345"
	for idx in seed_text.length():
		var ch := seed_text[idx]
		var down := InputEventKey.new()
		down.keycode = KEY_1 + idx
		down.physical_keycode = down.keycode
		down.unicode = ch.unicode_at(0)
		down.pressed = true
		node.get_viewport().push_input(down)
		var up := InputEventKey.new()
		up.keycode = down.keycode
		up.physical_keycode = down.physical_keycode
		up.pressed = false
		node.get_viewport().push_input(up)
	node.press_key("Enter")
	await _pump(node, 2)
	if not node.click_ui("island_start"):
		node._quit("FLOW_CHECK FAIL missing UI action 'island_start'")
		return
	if not capture_dir.is_empty():
		node._step(1.0 / 60.0)
		await RenderingServer.frame_post_draw
		node.get_viewport().get_texture().get_image().save_png(capture_dir.path_join("m2-loading.png"))
	if not await _wait_title(node, 0, 600):
		node._quit("FLOW_CHECK FAIL timed out waiting to enter park")
		return
	await _pump(node, 2)
	if not node.click_ui("welcome_park"):
		node.press_key("Return")
	await _pump(node, 30)
	var counts: PackedInt32Array = node.host.overlay_counts()
	if counts.size() < 2 or counts[1] <= counts[0]:
		node._quit("FLOW_CHECK FAIL HUD overlay not drawn")
		return
	var ainfo: PackedInt32Array = node.host.atlas_info()
	if ainfo.size() < 8 or ainfo[3] <= 0:
		node._quit("FLOW_CHECK FAIL minimap not uploaded")
		return
	# Pause before Quick Save so the digest matches after Continue.
	node.press_key("Space")
	await _pump(node, 2)
	node.press_key("F5")
	await _pump(node, 2)
	var pre_digest := (node.host.world_digest() as PackedByteArray).get_string_from_utf8()
	if pre_digest.is_empty():
		node._quit("FLOW_CHECK FAIL empty pre_digest")
		return
	if not await _return_to_title(node):
		return
	await _pump(node, 2)
	if not node.click_ui("continue"):
		node._quit("FLOW_CHECK FAIL missing UI action 'continue'")
		return
	if not await _wait_title(node, 0, 600):
		node._quit("FLOW_CHECK FAIL timed out waiting for Continue")
		return
	var post_digest := (node.host.world_digest() as PackedByteArray).get_string_from_utf8()
	if post_digest != pre_digest:
		node._quit("FLOW_CHECK FAIL digest mismatch after Continue: pre=%s post=%s" % [pre_digest, post_digest])
		return
	await _pump(node, 2)
	node._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	node.host.frame(1.0 / 60.0)
	if node.host.should_quit() == 0:
		node._quit("FLOW_CHECK FAIL should_quit remained 0 after NOTIFICATION_WM_CLOSE_REQUEST")
		return
	print("FLOW_CHECK PASS pre=%s post=%s" % [pre_digest, post_digest])
	node.get_tree().quit(0)


static func run_m3_check(node: Node3D) -> void:
	await _pump(node, 4)
	var cam: PackedFloat32Array = node.host.camera()
	if cam.size() < 72:
		node._quit("M3_CHECK FAIL camera() returned %d floats, expected >= 72" % cam.size())
		return
	var chunk_count: int = node.host.terrain_chunk_count()
	if chunk_count <= 0:
		node._quit("M3_CHECK FAIL terrain_chunk_count() returned %d" % chunk_count)
		return
	var raw_report := (node.host.kind_report() as PackedByteArray).get_string_from_utf8()
	if raw_report.is_empty():
		node._quit("M3_CHECK FAIL kind_report() returned empty JSON")
		return
	var parsed: Variant = JSON.parse_string(raw_report)
	if not (parsed is Dictionary):
		node._quit("M3_CHECK FAIL kind_report() did not parse as a JSON Dictionary: %s" % raw_report)
		return
	var report: Dictionary = parsed
	for key in ["terrain", "building", "fence", "creature"]:
		if not report.has(key):
			node._quit("M3_CHECK FAIL kind_report() missing expected key '%s': %s" % [key, raw_report])
			return
	if not report.has("tree_near") and not report.has("tree_far"):
		node._quit("M3_CHECK FAIL kind_report() missing both 'tree_near' and 'tree_far': %s" % raw_report)
		return
	var far_xforms: PackedFloat32Array = node.host.far_tree_transforms()
	if far_xforms.size() % 12 != 0:
		node._quit("M3_CHECK FAIL far_tree_transforms() length %d not a multiple of 12" % far_xforms.size())
		return
	var far_count := far_xforms.size() / 12
	var far_bytes: PackedByteArray = node.host.far_tree_data()
	var min_rows := maxi(1, int(ceil(float(far_count) / 512.0)))
	var expected_min_bytes := 1024 * min_rows * 16
	if far_count > 0 and far_bytes.size() < expected_min_bytes:
		node._quit("M3_CHECK FAIL far_tree_data() too small for %d far trees: got %d bytes, expected >= %d" % [far_count, far_bytes.size(), expected_min_bytes])
		return
	if far_bytes.size() % (1024 * 16) != 0:
		node._quit("M3_CHECK FAIL far_tree_data() length %d not a multiple of row size %d" % [far_bytes.size(), 1024 * 16])
		return
	var light_data: PackedFloat32Array = node.host.lights()
	if light_data.size() % 12 != 0:
		node._quit("M3_CHECK FAIL lights() length %d not a multiple of 12" % light_data.size())
		return
	for room_spec in [["park_hq", 0], ["restaurant", 0], ["park_hq", 1]]:
		var room_id: String = room_spec[0]
		var sit_office: int = room_spec[1]
		var rc: int = node.host.enter_room(room_id.to_utf8_buffer(), sit_office)
		if rc != 0:
			node._quit("M3_CHECK FAIL enter_room('%s', %d) returned %d" % [room_id, sit_office, rc])
			return
		await _pump(node, 3)
		var draws: PackedInt32Array = node.host.draws()
		if draws.is_empty():
			node._quit("M3_CHECK FAIL enter_room('%s', %d) produced empty draws" % [room_id, sit_office])
			return
	print("M3_CHECK PASS chunks=%d far_trees=%d lights=%d report=%s" % [chunk_count, far_count, light_data.size() / 12, raw_report])
	node.get_tree().quit(0)


static func _pump(node: Node3D, count: int) -> void:
	for i in count:
		node._step(1.0 / 60.0)
		await RenderingServer.frame_post_draw


static func _wait_title(node: Node3D, want: int, max_frames: int) -> bool:
	for i in max_frames:
		node._step(1.0 / 60.0)
		await RenderingServer.frame_post_draw
		if node.host == null:
			return false
		if node.host.at_title() == want:
			return true
	return false


static func _return_to_title(node: Node3D) -> bool:
	if not node.click_ui("menu"):
		node.press_key("Escape")
	await _pump(node, 2)
	if node.click_ui("confirm_quit"):
		await _pump(node, 2)
	if not node.click_ui("to_title"):
		node._quit("FLOW_CHECK FAIL missing UI action 'to_title'")
		return false
	if not await _wait_title(node, 1, 300):
		node._quit("FLOW_CHECK FAIL timed out returning to title")
		return false
	return true
