class_name InputBot
extends Node
## --inputbot="T:EVENT;T:EVENT;...": plays the player's input on a schedule,
## to look at what only shows with a real window and real input (walking up
## stairs, the torch, the title's drag) and to record it with Godot's movie
## writer (`--write-movie out.avi --fixed-fps 30` before the `--`). T is seconds
## after the park stands (or after the title is up). EVENT:
##   KEY+ / KEY-   press / release a key (names as Godot writes them: W, Shift, Space, E, F, C, Z, Escape)
##   KEY           a tap (press and release)
##   lmb+ / lmb- / rmb+ / rmb-   a mouse button at the middle of the window (or at the mouse's last place)
##   move=DX,DY    the mouse moves by DX, DY pixels (turns the view in walk mode)
##   to=X,Y       the mouse moves to X, Y in the window (a drag when a button is held)
##   quit          the game quits
## Nothing is set but the input. E.g. walking 6 s with a turn:
##   --demo --walk --inputbot="1:W+;2:move=200,0;7:W-;8:quit"

var _steps: Array = []   # [seconds, event], sorted
var _t := 0.0
var _at := Vector2(-1, -1)


func setup(script: String) -> void:
	for part in script.split(";", false):
		var k := part.find(":")
		if k < 0:
			continue
		_steps.append([float(part.substr(0, k)), part.substr(k + 1).strip_edges()])
	_steps.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])


func _process(delta: float) -> void:
	_t += delta
	while not _steps.is_empty() and _steps[0][0] <= _t:
		var step: Array = _steps.pop_front()
		_do(String(step[1]))


func _do(ev: String) -> void:
	print("INPUTBOT %.2f s %s" % [_t, ev])
	if ev == "quit":
		get_tree().quit()
		return
	if _at.x < 0:
		_at = get_viewport().get_visible_rect().size * 0.5
	if ev.begins_with("move=") or ev.begins_with("to="):
		var xy := ev.substr(ev.find("=") + 1).split(",")
		var v := Vector2(float(xy[0]), float(xy[1]))
		var mm := InputEventMouseMotion.new()
		mm.relative = v if ev.begins_with("move=") else v - _at
		_at = _at + v if ev.begins_with("move=") else v
		mm.position = _at
		mm.global_position = _at
		mm.button_mask = Input.get_mouse_button_mask()
		Input.parse_input_event(mm)
		return
	var down := not ev.ends_with("-")
	var tap := not (ev.ends_with("+") or ev.ends_with("-"))
	var name := ev.trim_suffix("+").trim_suffix("-")
	if name in ["lmb", "rmb"]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT if name == "lmb" else MOUSE_BUTTON_RIGHT
		mb.position = _at
		mb.global_position = _at
		for d: bool in ([true, false] if tap else [down]):
			mb.pressed = d
			Input.parse_input_event(mb.duplicate())
		return
	var code := OS.find_keycode_from_string(name)
	if code == KEY_NONE:
		print("INPUTBOT no such key: ", name)
		return
	for d: bool in ([true, false] if tap else [down]):
		var ke := InputEventKey.new()
		ke.keycode = code
		ke.physical_keycode = code
		ke.pressed = d
		Input.parse_input_event(ke)
