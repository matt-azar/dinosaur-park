extends RefCounted
## Scripted play for testing: `--playbot FILE [--playbot_out DIR]`.
##
## One step per line, run in wall time while the game plays normally.
## Blank lines and lines starting with # are skipped.
##   wait S              let S seconds of play pass
##   key NAME            tap a key (Godot names: W, Escape, F5, Tab, Space)
##   hold NAME / release NAME
##   type TEXT           type text into the focused field
##   click TAG           press a named UI action (host.click_ui)
##   hit TEXT [N]        press the Nth (from 0) UI hit area whose action contains TEXT
##   hits                print every UI hit area and its center
##   to X Y / move DX DY move the pointer to a window position or by an offset
##   lclick X Y / rclick X Y
##   lmb+ lmb- rmb+ rmb- press or release a mouse button where the pointer is
##   wheel N             N wheel steps, up when positive
##   shot NAME           save the window as DIR/NAME.png
##   mark                print title, typing and capture state and the frame time
##   quit

var node: Node3D
var lines: PackedStringArray
var out_dir := ""
var pointer := Vector2.ZERO
var saving: Array[int] = []


func start(host_node: Node3D, path: String, dir: String) -> void:
	node = host_node
	out_dir = dir if not dir.is_empty() else path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(out_dir)
	lines = FileAccess.get_file_as_string(path).split("\n")
	pointer = node.get_viewport().get_visible_rect().size * 0.5
	_run()


func _log(text: String) -> void:
	print("PLAYBOT %.1f %s" % [Time.get_ticks_msec() / 1000.0, text])


func _run() -> void:
	for raw in lines:
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var parts := line.split(" ", false)
		var op := parts[0]
		var rest := line.substr(op.length()).strip_edges()
		match op:
			"wait":
				await node.get_tree().create_timer(float(rest)).timeout
			"key":
				_key(rest, true)
				await node.get_tree().process_frame
				_key(rest, false)
			"hold":
				_key(rest, true)
			"release":
				_key(rest, false)
			"type":
				for ch in rest:
					var ev := InputEventKey.new()
					ev.unicode = ch.unicode_at(0)
					ev.pressed = true
					node.get_viewport().push_input(ev)
			"click":
				if not node.click_ui(rest):
					_log("no UI action " + rest)
			"hit":
				var nth := 0
				if parts.size() > 2 and parts[-1].is_valid_int():
					nth = int(parts[-1])
					rest = rest.substr(0, rest.length() - parts[-1].length()).strip_edges()
				_hit(rest, nth)
			"hits":
				_log("hits\n" + (node.host.ui_hits() as PackedByteArray).get_string_from_utf8())
			"to":
				_motion(Vector2(float(parts[1]), float(parts[2])))
			"move":
				_motion(pointer + Vector2(float(parts[1]), float(parts[2])))
			"lclick", "rclick":
				_motion(Vector2(float(parts[1]), float(parts[2])))
				var b := MOUSE_BUTTON_LEFT if op == "lclick" else MOUSE_BUTTON_RIGHT
				_button(b, true)
				await node.get_tree().process_frame
				_button(b, false)
			"lmb+", "lmb-":
				_button(MOUSE_BUTTON_LEFT, op.ends_with("+"))
			"rmb+", "rmb-":
				_button(MOUSE_BUTTON_RIGHT, op.ends_with("+"))
			"wheel":
				var n := int(rest)
				for i in absi(n):
					_button(MOUSE_BUTTON_WHEEL_UP if n > 0 else MOUSE_BUTTON_WHEEL_DOWN, true)
					_button(MOUSE_BUTTON_WHEEL_UP if n > 0 else MOUSE_BUTTON_WHEEL_DOWN, false)
			"shot":
				await RenderingServer.frame_post_draw
				var file := out_dir.path_join(rest + ".png")
				var image := node.get_viewport().get_texture().get_image()
				# Encode on a worker so the picture costs the game no frame.
				saving.append(WorkerThreadPool.add_task(func() -> void: image.save_png(file)))
				_log("shot " + file)
			"mark":
				_log("mark title=%d typing=%d captured=%d fps=%.1f" % [node.host.at_title(), node.host.typing(), node.host.captured(), Engine.get_frames_per_second()])
			"quit":
				break
			_:
				_log("unknown step: " + line)
	for task in saving:
		WorkerThreadPool.wait_for_task_completion(task)
	_log("done")
	node.get_tree().quit(0)


func _key(name: String, down: bool) -> void:
	var code := OS.find_keycode_from_string("Enter" if name == "Return" else name)
	if code == KEY_NONE:
		_log("unknown key " + name)
		return
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	node.get_viewport().push_input(ev)


func _hit(text: String, nth: int) -> void:
	var seen := 0
	for row in (node.host.ui_hits() as PackedByteArray).get_string_from_utf8().split("\n", false):
		var cols := row.split("\t")
		if cols.size() < 3 or cols[0].find(text) < 0:
			continue
		if seen == nth:
			var at := Vector2(float(cols[1]), float(cols[2]))
			_motion(at)
			_button(MOUSE_BUTTON_LEFT, true)
			_button(MOUSE_BUTTON_LEFT, false)
			_log("hit " + cols[0])
			return
		seen += 1
	_log("no hit " + text)


func _motion(at: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = at
	ev.global_position = at
	ev.relative = at - pointer
	pointer = at
	node.get_viewport().push_input(ev)


func _button(index: MouseButton, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.position = pointer
	ev.global_position = pointer
	ev.pressed = down
	node.get_viewport().push_input(ev)
