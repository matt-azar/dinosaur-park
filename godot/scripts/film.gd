extends RefCounted
## Pictures of one subject while the game runs, for tools/film.sh.
##
## Every option arrives as a host argument (`--film SUBJECT`, `--film_when`,
## ...; tools/film.sh --help explains them). The park steps by a fixed
## time a frame however long a frame takes to draw, and only the frames that
## end up in a picture are drawn at all, so a sheet of nine stills costs
## nine drawn frames.

const ANGLES := ["side", "front", "back", "quarter", "above", "foot"]
const TICK := 1.0 / 15.0
## Between stills only the last few ticks are posed, enough for a stride and
## a turn of the head to settle. The rest run without any drawing work.
const POSED := 5
## Drawn before the first picture: models, textures and shaders arrive late.
const SETTLE := 3

var node: Node3D
var host: Object
var args: Dictionary
var out := ""
var label: Label
var marker: Polygon2D
var clock := 0.0
var keys: Array = []
var saving: Array[int] = []
var playing := false


func start(host_node: Node3D) -> void:
	node = host_node
	host = node.host
	args = node.args
	out = String(args.film_out)
	_run()


func _arg(name: String, other: String) -> String:
	return String(args.get("film_" + name, other))


func _say(text: String) -> void:
	print("FILM ", text)


func _fail(text: String) -> void:
	_say("FAILED " + text)
	node.get_tree().quit(1)


func _run() -> void:
	var began := Time.get_ticks_msec()
	var want := String(args.film)
	if want == "list":
		_say("subjects in this park, with how many:\n" + _text(host.film_census()))
		node.get_tree().quit(0)
		return
	var angle := ANGLES.find(_arg("angle", "side"))
	if angle < 0:
		_fail("unknown angle, use one of " + ", ".join(ANGLES))
		return
	# The first frame builds the scene, so it comes before any stepping.
	if host.frame(0.0) != 0:
		_fail(_text(host.error_text()))
		return
	var need := _arg("need", "")
	var when := _arg("when", "")
	var nth := int(_arg("nth", "0"))
	var limit := int(float(_arg("within", "600")) * 15.0)
	# Without --when the subject is there now or not at all.
	var waited: int = host.film_find(want.to_utf8_buffer(), PackedByteArray(), nth, 0)
	if waited >= 0 and need != "" and host.film_need(need.to_utf8_buffer()) == 0:
		_fail("this subject cannot be made " + need)
		return
	if when != "" and (waited >= 0 or when.contains("dead")):
		waited = host.film_find(want.to_utf8_buffer(), when.to_utf8_buffer(), 0 if need != "" else nth, limit)
	if waited < 0:
		_fail("no \"%s\"%s in this park. It has:\n%s" % [want, " doing " + when + " within " + str(limit / 15) + " s" if when != "" else "", _text(host.film_census())])
		return
	_say("found %s after %.0f s of park time (%.1f s to run)" % [_text(host.film_text()), waited / 15.0, (Time.get_ticks_msec() - began) / 1000.0])
	playing = args.has("film_play")
	if playing:
		if host.film_take(1 if _arg("play", "third") == "first" else 0) != 0:
			_fail(_text(host.error_text()))
			return
		node.hud_layer.visible = true
	_read_keys(_arg("keys", ""))
	if not args.has("film_no_caption"):
		var layer := CanvasLayer.new()
		layer.layer = 20
		label = Label.new()
		# Clear of the interface: the plate at the lower left, the bar on top.
		label.position = Vector2(170, node._viewport().get_visible_rect().size.y - 28) if playing else Vector2(8, 4)
		label.add_theme_font_size_override("font_size", 16)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 6)
		layer.add_child(label)
		if not playing and not want.contains(","):
			marker = Polygon2D.new()
			marker.polygon = PackedVector2Array([Vector2(-6, -10), Vector2(6, -10), Vector2.ZERO])
			marker.color = Color(1.0, 0.75, 0.2)
			layer.add_child(marker)
		node.scene_root.add_child(layer)

	var seconds := float(_arg("seconds", "8"))
	var clip := args.has("film_clip")
	var fps := float(_arg("fps", "15"))
	var stills := maxi(1, int(_arg("stills", "9")))
	var count := maxi(1, roundi(seconds * fps)) if clip else stills
	var gap := 1.0 / fps if clip else seconds / maxi(1, stills - 1)
	_aim(angle, 0.0)
	for i in SETTLE:
		if not await _draw(0.0, angle):
			return
	var sheet: Array[Image] = []
	var drawing := 0
	for i in count:
		if i > 0 and not _advance(gap, angle):
			return
		var t0 := Time.get_ticks_msec()
		if not await _draw(0.0, angle):
			return
		var image: Image = node._viewport().get_texture().get_image()
		drawing += Time.get_ticks_msec() - t0
		image.convert(Image.FORMAT_RGB8)
		var file := out.path_join("frame-%04d.%s" % [i, "jpg" if clip else "png"])
		saving.append(WorkerThreadPool.add_task(func() -> void:
			if clip:
				image.save_jpg(file, 0.92)
			else:
				image.save_png(file)))
		# A clip gets a sheet too: evenly spaced frames of it.
		if not clip or i * (stills - 1) / maxi(1, count - 1) >= sheet.size():
			sheet.append(image)
			_say("%5.1f s  %s" % [clock, _text(host.film_text())])
	for task in saving:
		WorkerThreadPool.wait_for_task_completion(task)
	_sheet(sheet).save_png(out.path_join("sheet.png"))
	_say("%d frames, %.2f s each to draw, %.0f s in all" % [count, drawing / 1000.0 / count, (Time.get_ticks_msec() - began) / 1000.0])
	node.get_tree().quit(0)


func _text(bytes: PackedByteArray) -> String:
	return bytes.get_string_from_utf8()


func _aim(angle: int, dt: float) -> void:
	if playing:
		return
	host.film_follow(angle, float(_arg("zoom", "1")), deg_to_rad(float(_arg("turn", "0"))), float(args.get("light_time", "-1")), float(args.get("fov", "0")), dt)


## Runs the park for `seconds` without a picture.
func _advance(seconds: float, angle: int) -> bool:
	var left := seconds
	var skip := roundi(seconds / TICK) - POSED
	if skip > 0 and not playing:
		if host.film_run(skip) != 0:
			_fail(_text(host.error_text()))
			return false
		left -= skip * TICK
		clock += skip * TICK
		_aim(angle, skip * TICK)
	while left > 0.0001:
		var dt := minf(TICK, left)
		left -= dt
		clock += dt
		_press()
		_aim(angle, dt)
		if host.frame(dt) != 0:
			_fail(_text(host.error_text()))
			return false
	return true


func _draw(dt: float, angle: int) -> bool:
	if label != null:
		label.text = "%.1f s   %s" % [clock, _text(host.film_text())]
	_aim(angle, dt)
	if host.frame(dt) != 0:
		_fail(_text(host.error_text()))
		return false
	node._render_current(dt)
	if marker != null:
		var top: PackedFloat32Array = host.film_top()
		marker.visible = top.size() == 3 and not node.cam.is_position_behind(Vector3(top[0], top[1], top[2]))
		if marker.visible:
			marker.position = node.cam.unproject_position(Vector3(top[0], top[1], top[2]))
	await RenderingServer.frame_post_draw
	return true


## "1 +W; 3 -W; 3.5 F": at 1 s hold W, at 3 s let go, at 3.5 s tap F.
func _read_keys(script: String) -> void:
	for part in script.split(";", false):
		var words := part.strip_edges().split(" ", false)
		if words.size() == 2:
			keys.append([float(words[0]), words[1]])
		else:
			push_warning("film: expected \"SECONDS KEY\", got: " + part)


func _press() -> void:
	while not keys.is_empty() and clock >= keys[0][0]:
		var name: String = keys.pop_front()[1]
		var bare := name.trim_prefix("+").trim_prefix("-")
		if not name.begins_with("-"):
			_key(bare, true)
		if not name.begins_with("+"):
			_key(bare, false)


func _key(name: String, down: bool) -> void:
	var code := OS.find_keycode_from_string(name)
	if code == KEY_NONE:
		push_warning("film: unknown key " + name)
		return
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	node.get_viewport().push_input(event)


## The stills in a grid no wider than 1920 pixels, so one look takes them in.
func _sheet(images: Array[Image]) -> Image:
	var columns := 1 if images.size() == 1 else (2 if images.size() <= 4 else (3 if images.size() <= 9 else 4))
	var size := images[0].get_size()
	var scale := minf(1.0, 1920.0 / (size.x * columns))
	var cell := Vector2i(Vector2(size) * scale)
	var sheet := Image.create_empty(cell.x * columns, cell.y * ceili(images.size() / float(columns)), false, Image.FORMAT_RGB8)
	for i in images.size():
		var small: Image = images[i].duplicate()
		if small.get_size() != cell:
			small.resize(cell.x, cell.y, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(small, Rect2i(Vector2i.ZERO, cell), Vector2i(cell.x * (i % columns), cell.y * (i / columns)))
	return sheet
