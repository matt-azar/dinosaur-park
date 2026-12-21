extends Node
## Records what Godot 0.3.1 does with each key in each player state, for the
## input comparison with the Zig game (tools/inputdiff/README.md).
##
## tools/inputdiff/godot.py copies the archived 0.3.1 project into a scratch
## folder, adds this file as scripts/inputdiff_record.gd and starts it from
## main.gd with --inputdiff. Every key goes through Input.parse_input_event, so
## the whole input pipeline runs (menus, the HUD, the camera rig, the player,
## the build tool, main's shortcuts) in its real order.
##
## One line per case: INPUTDIFF<TAB>state<TAB>key<TAB>changes<TAB>message, where
## changes lists `field=value` for each field the key changed ("-" for none).
## One SETUP line per state gives all its starting values (or FAILED). The Zig
## test prints the same lines for itself.

var main: Node
var rig: Node
var pl: Node
var bt: Node
var hud: Node
var said: Array[String] = []
var _spot := Vector3.INF
var _swim_spot := Vector3.INF
var _map_default := true

## Keys by the names OS.find_keycode_from_string reads. Kept in step with
## KEYS in src/integration/input_diff_test.zig.
const KEYS := [
	"Escape", "Tab", "Space", "Enter", "Backspace",
	"1", "2", "3", "4", "5", "0",
	"F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8",
	"M", "N", "V", "Home", "Q", "E", "R", "F", "G", "H", "I", "P", "K", "T", "U", "J",
	"L", "O", "X", "Delete", "B", "C", "Z", "Y", "PageUp", "PageDown", "Equal", "Minus",
	"W", "A", "S", "D", "Up", "Down", "Left", "Right",
	"Ctrl", "CapsLock", "Shift", "Alt",
]

## Player states, from the park view to the helicopter. Each is set up from
## the park view by `enter`.
const STATES := [
	"overview", "overview.walk_tool", "overview.path_tool", "overview.fence_tool",
	"overview.place", "overview.menu", "overview.manager", "overview.finances",
	"overview.dinosaurs", "overview.staff", "overview.paleontology",
	"walk.third", "walk.first", "walk.crouch", "swim",
	"drive.ranger", "drive.maintenance", "drive.medic", "fly.air", "fly.ground",
	"room", "drive.moving", "ride.tour", "desk", "deck",
]

const RESERVE_STATES := [
	"reserve.overview", "reserve.overview.window", "reserve.overview.menu",
	"reserve.walk.third", "reserve.walk.first", "reserve.walk.crouch", "reserve.walk.prone",
	"reserve.pack", "reserve.swim",
]

const SURVIVAL_STATES := [
	"survival.walk.third", "survival.walk.first", "survival.walk.crouch", "survival.walk.prone",
	"survival.pack", "survival.room", "survival.menu",
]

const MISSION_SUMMIT_STATES := [
	"mission.summit.walk.third", "mission.summit.walk.first", "mission.summit.walk.crouch", "mission.summit.walk.prone",
	"mission.summit.pack", "mission.summit.menu",
]

const MISSION_REX_STATES := [
	"mission.rex.third", "mission.rex.first", "mission.rex.menu",
]

const FIELDS := ["view", "person", "window", "tool", "speed", "map", "ui", "stats", "stance", "spent", "msg"]


func _ready() -> void:
	main = get_parent()
	# Only messages a key can cause. Adviser cards and finished objectives come
	# from the park's own clock, whenever a case happens to be running.
	Game.message_posted.connect(func(text: String, _kind: String) -> void:
		if not text.begins_with("Objective complete"):
			said.append(text))
	Game.action_message_posted.connect(func(m: Dictionary) -> void:
		if String(m.get("from", "")) == "":
			said.append(String(m.get("title", "")) + ". " + String(m.get("text", "")) if m.has("title") else String(m.get("text", ""))))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _active_states() -> Array:
	if Game.in_mission():
		if Game.mission.id == "rex":
			return MISSION_REX_STATES
		return MISSION_SUMMIT_STATES
	if Game.reserve and main._args.has("camp"):
		return SURVIVAL_STATES
	if Game.reserve:
		return RESERVE_STATES
	return STATES


func _run() -> void:
	await _frames(20)
	rig = main.rig
	pl = Game.player
	bt = main.build_tool
	hud = main.hud
	if not Game.reserve:
		Game.research.unlock_all()
		Game.money = 10_000_000
	_map_default = hud._map_button.button_pressed
	await _prepare()
	var only := String(main._args.get("inputdiff", ""))
	for st: String in _active_states():
		if only not in ["", "true"] and not Array(only.split(",")).any(func(o: String) -> bool: return st.begins_with(o)):
			continue
		var setup := true
		for k: String in KEYS:
			await _reset()
			var ok: bool = await _enter(st)
			var before := _snap()
			if setup:
				print("INPUTDIFF\t%s\tSETUP\t%s" % [st, _line(before, {}) if ok else "FAILED\t"])
				setup = false
			if not ok:
				print("INPUTDIFF\t%s\t%s\tFAILED\t" % [st, k])
				continue
			said.clear()
			pl.reply = ""
			var books: Dictionary = Game.finance_today.duplicate()
			await _press(k)
			var after := _snap()
			after["spent"] = str(_spent(books))
			after["msg"] = _message()
			print("INPUTDIFF\t%s\t%s\t%s" % [st, k, _line(after, before)])
	print("INPUTDIFF DONE")
	get_tree().quit()


## A short key press, the way a player taps a key: down, six frames, up.
func _press(name: String) -> void:
	var code := OS.find_keycode_from_string(name)
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(6)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(6)


## The tool as the engine names it: a building by its type, the high fence apart.
func _tool_name() -> String:
	if bt.tool == "building":
		return String(bt.arg)
	if bt.tool == "fence" and bt.arg == "high":
		return "high"
	return String(bt.tool)


func _spent(books: Dictionary) -> int:
	var out := 0
	# Construction only: staff jobs and upkeep bill on the park's clock.
	for k: String in ["Construction"]:
		var d := int(Game.finance_today.get(k, 0)) - int(books.get(k, 0))
		if d < 0:
			out -= d
	return out


func _message() -> String:
	var parts: Array[String] = []
	for s in said:
		parts.append(s)
	if String(pl.reply) != "":
		parts.append(String(pl.reply))
	return " | ".join(parts).replace("\t", " ").replace("\n", " ").strip_edges()


## The fields the key changed, as `field=value` with spaces between, then a tab
## and the message. Without `before`, every field (a state's starting values).
func _line(now: Dictionary, before: Dictionary) -> String:
	var bits: Array[String] = []
	for f: String in FIELDS:
		if f == "msg":
			continue
		var v := String(now.get(f, ""))
		if f == "spent":
			if v not in ["", "0"]:
				bits.append("spent=" + v)
		elif before.is_empty() or before.get(f) != now.get(f):
			bits.append("%s=%s" % [f, v])
	return "%s\t%s" % [" ".join(bits) if not bits.is_empty() else "-", String(now.get("msg", ""))]


func _snap() -> Dictionary:
	var as_animal: bool = Game.in_mission() and Game.mission.control != null
	var view := "overview"
	if as_animal:
		view = "animal"
	elif rig.walking():
		match String(pl.busy):
			"drive": view = "drive"
			"fly": view = "fly"
			"inside": view = "room"
			"deck": view = "deck"
			"ride", "bus_wait": view = "ride"
			"sit": view = "sit"
			"camp", "sleep": view = "rest"
			"view": view = "deck"
			_: view = "swim" if pl.swimming else "foot"
	var window := "none"
	if main.menu != null and main.menu.is_open():
		window = "menu"
	elif String(hud._window_kind) != "":
		window = {"dinos": "dinosaurs", "research": "paleontology", "manager": "advice", "office": "desk"}.get(hud._window_kind, hud._window_kind)
	elif pl.pack_open:
		window = "inventory"
	elif pl.at_desk:
		window = "desk"
	var speed: float = Game.speed
	return {
		"view": view,
		"person": "-" if not (as_animal or rig.walking()) else String(rig.mode),
		"window": window,
		"tool": _tool_name() if not (as_animal or rig.walking()) else "-",
		"speed": "%d" % int(speed),
		"map": "on" if hud._map_button.button_pressed else "off",
		"ui": "on" if hud._root.visible else "off",
		"stats": "on" if Settings.show_stats else "off",
		"stance": "-" if as_animal else (["stand", "crouch", "prone"][int(pl.stance)] if rig.walking() else "-"),
	}


## Back to the plain park view: nothing open, the inspect tool, normal speed.
func _reset() -> void:
	if main.menu != null and main.menu.is_open():
		main.menu.close()
	if String(hud._window_kind) != "":
		hud._toggle_window(hud._window_kind)
	if Game.in_mission():
		if Game.mission.id == "rex":
			# Keep animal control active; only reset UI/speed/menu.
			pass
		elif not rig.walking():
			await _walk(_spot, "first")
	elif rig.walking():
		rig._set_mode("orbit")
	pl.pack_open = false
	pl.at_desk = false
	pl.torch_on = false
	pl.bleed = 0.0
	pl.health = 1.0
	pl.cancel_busy()
	pl._set_stance(Player.Stance.STAND)
	pl.reply = ""
	Game.select(null)
	bt.set_tool("select")
	Game.set_speed(1.0)
	if not hud._root.visible:
		hud.toggle_interface()
	if hud._map_button.button_pressed != _map_default:
		hud.toggle_minimap()
	if Settings.show_stats:
		Settings.set_value("show_stats", false)
	await _frames(3)


func _walk(p: Vector3, person: String) -> void:
	rig.walk_from(p)
	rig._set_mode(person)
	await _frames(3)


func _vehicle(kind: String) -> Node3D:
	if kind == "medic":
		return Game.medical.medics[0] if not Game.medical.medics.is_empty() else null
	for v in Game.staff.vehicles:
		if v.kind == kind:
			return v
	return null


func _enter(st: String) -> bool:
	match st:
		"overview":
			return true
		"overview.walk_tool":
			bt.set_tool("walk")
			return bt.tool == "walk"
		"overview.path_tool":
			bt.set_tool("path")
			return bt.tool == "path"
		"overview.fence_tool":
			bt.set_tool("fence")
			return bt.tool == "fence"
		"overview.place":
			bt.set_tool("building", "food_stand")
			return bt.tool == "building" and bt.arg == "food_stand"
		"overview.menu":
			main.menu.open(0)
			await _frames(2)
			return main.menu.is_open()
		"overview.manager", "overview.finances", "overview.dinosaurs", "overview.staff", "overview.paleontology":
			var kind: String = {"overview.manager": "manager", "overview.finances": "finances", "overview.dinosaurs": "dinos", "overview.staff": "staff", "overview.paleontology": "research"}[st]
			hud.open_window(kind)
			await _frames(2)
			return hud._window_kind == kind
		"walk.third", "walk.first":
			await _walk(_spot, st.get_slice(".", 1))
			return rig.walking() and pl.busy == ""
		"walk.crouch":
			await _walk(_spot, "third")
			pl._set_stance(Player.Stance.CROUCH)
			return rig.walking() and int(pl.stance) == 1
		"swim":
			if _swim_spot == Vector3.INF:
				return false
			await _walk(_swim_spot, "third")
			pl.position = _swim_spot
			await _frames(4)
			return rig.walking() and pl.swimming
		"drive.ranger", "drive.maintenance", "drive.medic":
			var v := _vehicle(st.get_slice(".", 1))
			if v == null:
				return false
			await _walk(v.position + Vector3(3, 0, 0), "third")
			pl.take_controls(v)
			await _frames(3)
			return pl.busy == "drive"
		"drive.moving":
			var v = _vehicle("ranger")
			if v == null:
				return false
			await _walk(v.position + Vector3(3, 0, 0), "third")
			pl.take_controls(v)
			await _frames(3)
			# --drivetest's throttle in place of a held key, then let go.
			v.test_input = Vector2(1, 0)
			await _frames(45)
			v.test_input = Vector2.INF
			return pl.busy == "drive" and absf(v.drive.speed) > 1.0
		"ride.tour":
			# As _board_tour, without waiting for the jeep to come back.
			var v = _vehicle("tour")
			if v == null:
				return false
			await _walk(v.position + Vector3(3, 0, 0), "third")
			v.player_aboard = true
			pl.riding = v
			pl.busy = "ride"
			await _frames(3)
			return pl.busy == "ride"
		"fly.air", "fly.ground":
			if Game.medical.helis.is_empty():
				return false
			var h: Node3D = Game.medical.helis[0]
			# Left in the air by the last case, it flies home first: put it on its pad.
			if h.phase != "parked":
				h.position = h._pad_spot()
				h._vel = Vector3.ZERO
				h.task = {}
				h.phase = "parked"
			h.rotor = 0.0
			await _walk(h.position + Vector3(4, 0, 0), "third")
			pl.take_controls(h)
			if st == "fly.air":
				h.rotor = 1.0
				h.position += Vector3(0, 25, 0)
			await _frames(3)
			return pl.busy == "fly"
		"room":
			var b := _building("restaurant")
			if b == null:
				b = _building("food_stand")
			if b == null:
				return false
			await _walk(b.center(), "third")
			pl.enter(b)
			await _frames(3)
			return pl.busy == "inside"
		"reserve.overview":
			return Game.reserve
		"reserve.overview.window":
			hud.open_window("reserve")
			await _frames(2)
			return hud._window_kind == "reserve"
		"reserve.overview.menu":
			main.menu.open(0)
			await _frames(2)
			return main.menu.is_open()
		"reserve.walk.third", "reserve.walk.first":
			await _walk(_spot, st.get_slice(".", 2))
			return rig.walking() and pl.busy == ""
		"reserve.walk.crouch":
			await _walk(_spot, "third")
			pl._set_stance(Player.Stance.CROUCH)
			return rig.walking() and int(pl.stance) == 1
		"reserve.walk.prone":
			await _walk(_spot, "third")
			pl._set_stance(Player.Stance.PRONE)
			return rig.walking() and int(pl.stance) == 2
		"reserve.pack":
			await _walk(_spot, "third")
			pl.pack_open = true
			await _frames(2)
			return rig.walking() and pl.pack_open
		"reserve.swim":
			if _swim_spot == Vector3.INF:
				return false
			await _walk(_swim_spot, "third")
			pl.position = _swim_spot
			await _frames(4)
			return rig.walking() and pl.swimming
		"survival.walk.third", "survival.walk.first":
			await _walk(_spot, st.get_slice(".", 2))
			return rig.walking() and pl.busy == ""
		"survival.walk.crouch":
			await _walk(_spot, "third")
			pl._set_stance(Player.Stance.CROUCH)
			return rig.walking() and int(pl.stance) == 1
		"survival.walk.prone":
			await _walk(_spot, "third")
			pl._set_stance(Player.Stance.PRONE)
			return rig.walking() and int(pl.stance) == 2
		"survival.pack":
			await _walk(_spot, "third")
			pl.pack_open = true
			await _frames(2)
			return rig.walking() and pl.pack_open
		"survival.room":
			var hut := _building(Camp.HUT)
			if hut == null:
				return false
			await _walk(hut.center(), "third")
			pl.enter(hut)
			await _frames(3)
			return pl.busy == "inside"
		"survival.menu":
			await _walk(_spot, "third")
			main.menu.open(0)
			await _frames(2)
			return main.menu.is_open()
		"mission.summit.walk.third", "mission.summit.walk.first":
			pl.position = _spot
			rig.target = _spot
			rig._set_mode(st.get_slice(".", 3))
			await _frames(3)
			return rig.walking() and pl.busy == ""
		"mission.summit.walk.crouch":
			pl.position = _spot
			rig.target = _spot
			rig._set_mode("third")
			pl._set_stance(Player.Stance.CROUCH)
			await _frames(3)
			return rig.walking() and int(pl.stance) == 1
		"mission.summit.walk.prone":
			pl.position = _spot
			rig.target = _spot
			rig._set_mode("third")
			pl._set_stance(Player.Stance.PRONE)
			await _frames(3)
			return rig.walking() and int(pl.stance) == 2
		"mission.summit.pack":
			pl.position = _spot
			rig.target = _spot
			rig._set_mode("third")
			pl.pack_open = true
			await _frames(2)
			return rig.walking() and pl.pack_open
		"mission.summit.menu":
			pl.position = _spot
			rig.target = _spot
			rig._set_mode("third")
			main.menu.open(0)
			await _frames(2)
			return main.menu.is_open()
		"mission.rex.third", "mission.rex.first":
			rig._set_mode(st.get_slice(".", 2))
			await _frames(3)
			return rig.walking()
		"mission.rex.menu":
			rig._set_mode("third")
			main.menu.open(0)
			await _frames(2)
			return main.menu.is_open()
		"desk":
			var hq := _building("park_hq")
			if hq == null:
				return false
			await _walk(hq.center(), "third")
			pl.enter(hq)
			pl.use_desk()
			await _frames(3)
			return pl.at_desk
		"deck":
			var vp := _building("viewing_platform")
			if vp == null:
				return false
			await _walk(vp.center(), "third")
			pl.walk_deck(vp)
			await _frames(3)
			return pl.busy == "deck"
	return false


func _building(type: String) -> Node:
	for b in Game.buildings:
		if is_instance_valid(b) and b.type == type:
			return b
	return null


## The places every state starts from: a path cell near the middle of the
## park, the nearest deep water, a helipad with its helicopter.
func _prepare() -> void:
	var map: ParkMap = Game.map
	if Game.reserve:
		if hud._welcome != null:
			hud._close_reserve_welcome()
		if main._args.has("camp"):
			await _frames(4)
			_spot = pl.position
			print("INPUTDIFF prepared survival spot %s" % [_spot])
			return
		elif Game.in_mission():
			# Clear non-subject wild predators during key recording so the player stays alive.
			if Game.mission.id == "summit":
				for d in Game.dinosaurs.duplicate():
					if is_instance_valid(d):
						d.queue_free()
				Game.dinosaurs.clear()
			_spot = Game.map.cell_center(Game.mission.spawn)
			await _frames(3)
			print("INPUTDIFF prepared mission %s spot %s" % [Game.mission.id, _spot])
			return
	else:
		if Game.medical.helis.is_empty():
			BuildTool.spawn_building("helipad", main._dry_spot(0, 5, 0, 5, 1.0))
			Game.medical._sync()
		if Game.medical.medics.is_empty():
			main._place_with_road("first_aid", Vector2i(Game.map_cells / 2 - 3, 18), true)
			Game.medical._sync()
		if _building("park_hq") == null:
			BuildTool.spawn_building("park_hq", main._dry_spot(-10, -4, 6, 12, 1.0))
		if _building("viewing_platform") == null:
			BuildTool.spawn_building("viewing_platform", main._dry_spot(-4, 4, 22, 28, 1.0))
		await _frames(3)
	var here: Vector2i = map.world_to_cell(rig.target)
	var path: Vector2i = map.nearest_walkable(here, 40)
	_spot = map.cell_center(path)
	var best := ParkMap.NO_CELL
	for dz in range(-60, 61):
		for dx in range(-60, 61):
			var c: Vector2i = here + Vector2i(dx, dz)
			if map.is_water(c) and not map.is_bridge(c) and main.terrain.cell_height(c) < Game.WATER_LEVEL - 1.6 \
					and (best == ParkMap.NO_CELL or here.distance_squared_to(c) < here.distance_squared_to(best)):
				best = c
	if best != ParkMap.NO_CELL:
		_swim_spot = map.cell_center(best)
	print("INPUTDIFF prepared spot %s swim %s helis %d medics %d vehicles %d" % [_spot, _swim_spot, Game.medical.helis.size(), Game.medical.medics.size(), Game.staff.vehicles.size()])
