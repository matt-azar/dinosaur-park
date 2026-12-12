class_name KeyTest
extends Node
## --demo --keytest: the player's key bindings (Keys, Matt, 2026-12-12).
##  - The defaults are the keys the game always had, and nothing clashes.
##  - Binding a key moves the action to it (the old key no longer works),
##    it is saved and read back, and a reset brings the default back.
##  - The game reads it: a build tool, the pause and the menu's rebind.
##  - A clash is found only within a context. Prompts written with the
##    default keys show the new ones, and only where the action is read.

var main: Node
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("KEYS %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _press(target: Node, code: Key, method := "_unhandled_input") -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	target.call(method, ev)


var _frame := 0

func _process(_delta: float) -> void:
	_frame += 1
	if _frame != 20:
		return
	Keys.reset_all()
	Game.research.unlock_all()
	# Defaults, and no clashes among them.
	_check(Keys.label("run") == "Ctrl or Caps Lock" and Keys.short("interact") == "E" and Keys.label("forward") == "W or Up", "default labels (%s, %s)" % [Keys.label("run"), Keys.label("forward")])
	var clashing: Array[String] = []
	for id: String in Keys.ACTIONS:
		if not Keys.clashes(id).is_empty():
			clashing.append("%s %s" % [id, Keys.clashes(id)])
	_check(clashing.is_empty(), "no default clashes %s" % [clashing])
	# A build tool on another key.
	var bt: BuildTool = main.build_tool
	bt.set_tool("select")
	Keys.bind("tool_path", KEY_9)
	_press(bt, KEY_P)
	var old_key_dead := bt.tool == "select"
	_press(bt, KEY_9)
	_check(old_key_dead and bt.tool == "path", "the path tool moved from P to 9 (tool %s)" % bt.tool)
	_check(BuildTool.with_hotkey("Path", "path", "") == "Path (9)", "the build menu label follows (%s)" % BuildTool.with_hotkey("Path", "path", ""))
	bt.set_tool("select")
	# Saved and read back.
	Keys._loaded = false
	Keys._bound.clear()
	_check(Keys.hit(KEY_9, "tool_path") and not Keys.hit(KEY_P, "tool_path"), "the binding is read back from %s" % Keys.PATH)
	# Pause on another key.
	Keys.bind("pause", KEY_K)
	Game.speed = 1.0
	_press(main, KEY_SPACE)
	var space_dead := Game.speed > 0.0
	_press(main, KEY_K)
	_check(space_dead and Game.speed == 0.0, "pause moved from Space to K")
	Game.speed = 1.0
	# Clashes only within a context.
	_check(Keys.clashes("pause").has("tool_track"), "K for pause clashes with the tour track tool")
	_check(not Keys.clashes("pause").has("tool_track") or not Keys.clashes("jump").has("pause"), "pause and jump do not share a context")
	# Prompts.
	Keys.bind("interact", KEY_K)
	var walk := Keys.relabel("E: talk to Rosa     F: drive it yourself", "walk")
	var wild := Keys.relabel("E: talk to Rosa", "wild")
	var press := Keys.relabel("Hop on! Press E at the stop you want.", "walk")
	_check(walk == "K: talk to Rosa     F: drive it yourself" and wild == "E: talk to Rosa" and press.contains("Press K "), "prompts follow (%s | %s | %s)" % [walk, wild, press])
	Keys.bind("drive", KEY_E)
	var swapped := Keys.relabel("E: talk     F: drive", "walk")
	_check(swapped == "K: talk     E: drive", "two keys swapped in one prompt (%s)" % swapped)
	# Reset.
	Keys.reset("interact")
	_check(Keys.short("interact") == "E" and not Keys.changed("interact"), "reset one action")
	# The menu's rebind: click the key, press one.
	var m: Menu = main.menu
	m.open(4)
	var b: Button = m._key_buttons.get("jump")
	b.pressed.emit()
	var waiting := m.rebinding == "jump" and b.text == "Press a key..."
	_press(m, KEY_ESCAPE, "_input")
	var cancelled := m.rebinding == "" and Keys.short("jump") == "Space"
	m._key_buttons["jump"].pressed.emit()
	_press(m, KEY_J, "_input")
	_check(waiting and cancelled and Keys.short("jump") == "J" and m.rebinding == "", "the menu rebinds (waiting %s, Esc cancels %s, now %s)" % [waiting, cancelled, Keys.short("jump")])
	_check(String(m._key_buttons["jump"].text) == "J", "the menu shows the new key (%s)" % m._key_buttons["jump"].text)
	Keys.reset_all()
	m.close()
	_check(not Keys.any_changed() and Keys.short("pause") == "Space" and FileAccess.file_exists(Keys.PATH), "reset all")
	print("KEYTEST %s" % ("PASS" if failures.is_empty() else "FAIL %s" % [failures]))
	get_tree().quit(0 if failures.is_empty() else 1)
