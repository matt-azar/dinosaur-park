class_name MenuTest
extends Node
## --demo --menutest: the Esc menu's tabs (Menu) in each place it is shown.
##
##  - In a park: Game, Graphics, Interface, Sound, Controls, Sandbox,
##    Achievements, and no Exercises (Matt, 2026-12-11: those start from the
##    title). The Game tab names the island's seed.
##  - In a nature reserve: the same without the Sandbox (no money there).
##  - On the title: Load, Exercises (a Start for every exercise), Graphics,
##    Interface, Sound, Controls, Achievements, and no Sandbox.
##  - Opening it pauses the game, closing gives the speed back (`Game.hold`, shared with every dialog).

const PARK: Array[String] = ["Game", "Graphics", "Interface", "Sound", "Controls", "Sandbox", "Achievements"]
const RESERVE: Array[String] = ["Game", "Graphics", "Interface", "Sound", "Controls", "Achievements"]
const TITLE: Array[String] = ["Load", "Exercises", "Missions", "Graphics", "Interface", "Sound", "Controls", "Achievements"]

var main: Node
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("MENU %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


static func tabs_of(m: Menu) -> Array[String]:
	var out: Array[String] = []
	for c in m._tabs.get_children():
		out.append(String(c.name))
	return out


## A menu made as the title or a reserve would make it, its tabs, then freed.
func _made(title: bool, reserve: bool) -> Menu:
	var was := Game.reserve
	Game.reserve = reserve
	var m := Menu.new()
	m.title_mode = title
	add_child(m)
	Game.reserve = was
	return m


func _process(_delta: float) -> void:
	set_process(false)
	var menu: Menu = main.menu
	var tabs := tabs_of(menu)
	_check(tabs == PARK, "a park's menu: %s" % ", ".join(tabs))
	var reserve := _made(false, true)
	tabs = tabs_of(reserve)
	_check(tabs == RESERVE, "a reserve's menu: %s" % ", ".join(tabs))
	reserve.queue_free()
	var title := _made(true, false)
	tabs = tabs_of(title)
	var want := TITLE.duplicate()
	if DevEdits.enabled():
		want.append("Developer")   # only where the game is worked on (DevEdits)
	_check(tabs == want, "the title's menu: %s" % ", ".join(tabs))
	_check(title._exercise_buttons.size() == Exercises.LIST.size() and Exercises.LIST.size() > 0,
		"a Start for each of the %d exercises" % Exercises.LIST.size())
	title.queue_free()
	# Opening it pauses the game and fills in the Game tab, closing it gives
	# the speed back.
	Game.speed = 2.0
	menu.open()
	var paused := menu.is_open() and Game.speed == 0.0
	_check(menu._seed_label.visible and str(Game.island_seed) in menu._seed_label.text,
		"the Game tab names the island's seed (%s)" % menu._seed_label.text)
	menu.close()
	_check(paused and not menu.is_open() and Game.speed == 2.0, "opening pauses, closing gives the speed back")
	# Every pause for the player's attention goes through Game.hold / release
	# (dialogs and the menu, 2026-12-13): holds stack, the last gives the
	# speed back, paused stays paused, and a speed set meanwhile is kept.
	var a := Node.new()
	var b := Node.new()
	Game.speed = 3.0
	Game.hold(a)
	Game.hold(b)
	Game.release(a)
	var still := Game.speed == 0.0
	Game.release(b)
	_check(still and Game.speed == 3.0, "two holds: paused until the last goes, then the speed comes back")
	Game.speed = 0.0
	Game.hold(a)
	Game.release(a)
	_check(Game.speed == 0.0, "paused before a hold: still paused after it")
	Game.speed = 2.0
	Game.hold(a)
	Game.speed = 4.0
	Game.release(a)
	Game.release(b)
	_check(Game.speed == 4.0, "a speed set while held is kept, and letting go of nothing changes nothing")
	Game.speed = 2.0
	Game.hold(a)
	menu.open()
	menu.close()
	_check(Game.speed == 0.0, "the menu over a paused dialog leaves it paused")
	Game.release(a)
	_check(Game.speed == 2.0, "and the dialog gives the speed back")
	a.free()
	b.free()
	print("MENUTEST %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)
