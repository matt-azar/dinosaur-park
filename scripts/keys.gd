class_name Keys
extends RefCounted
## The player's key bindings (Matt, 2026-12-12: "let the player change
## hotkeys"). Every key the game reads goes through here by an action id:
## `hit(keycode, id)` for a press, `held(id)` for a key held down, `label(id)`
## for text. The defaults are the keys the game always had. What the player
## changes is kept in `user://keys.cfg` (section "keys", id = [keycodes]); an
## action not in the file has its defaults, so a new action needs no migration.
##
## Contexts say where an action is read, so the same key may mean different
## things in different places (C tilts the park view, crouches on foot and
## descends in the helicopter). Two actions clash only when they share a key
## and a context: park (the park view), place (placing a building), walk (on
## foot in a park), wild (on foot in a reserve or a mission), drive, fly, aim
## (the rifle at the eye).
##
## Not rebindable: Esc (always backs out), the number keys that pick an answer
## in a conversation, and the mouse.
##
## To add a key: an entry in ACTIONS, `Keys.hit` / `Keys.held` where it is read,
## and a row in `Menu.CONTROLS` (`scripts/ui/menu.gd`). `_build_controls_tab`
## builds the Controls tab from that table.

const PATH := "user://keys.cfg"

## id: [label, contexts, default keycodes, optional fixed mouse button]. The order is the Controls tab's.
const ACTIONS := {
	# Moving, everywhere
	"forward": ["Forward", ["park", "walk", "wild", "drive", "fly"], [KEY_W, KEY_UP]],
	"back": ["Back", ["park", "walk", "wild", "drive", "fly"], [KEY_S, KEY_DOWN]],
	"left": ["Left", ["park", "walk", "wild", "drive", "fly"], [KEY_A, KEY_LEFT]],
	"right": ["Right", ["park", "walk", "wild", "drive", "fly"], [KEY_D, KEY_RIGHT]],
	# The park view's camera
	"turn_left": ["Turn left", ["park"], [KEY_Q]],
	"turn_right": ["Turn right", ["park"], [KEY_E]],
	"tilt_down": ["Look down more steeply", ["park"], [KEY_Z, KEY_PAGEUP]],
	"tilt_up": ["Look toward the horizon", ["park"], [KEY_C, KEY_PAGEDOWN]],
	"zoom_in": ["Zoom in", ["park"], [KEY_EQUAL, KEY_KP_ADD]],
	"zoom_out": ["Zoom out", ["park"], [KEY_MINUS, KEY_KP_SUBTRACT]],
	"top_down": ["Top-down view", ["park"], [KEY_V]],
	"reset_view": ["Reset the view", ["park"], [KEY_HOME]],
	"rotate": ["Rotate while placing", ["place"], [KEY_R]],
	# The game
	"pause": ["Pause", ["park"], [KEY_SPACE]],
	"speed_1": ["Normal speed", ["park", "walk"], [KEY_1]],
	"speed_2": ["Fast", ["park", "walk"], [KEY_2]],
	"speed_3": ["Fastest", ["park", "walk"], [KEY_3]],
	"map": ["Map", ["park", "walk", "wild"], [KEY_M]],
	"advice": ["Dave's advice", ["park", "walk"], [KEY_N]],
	"quick_save": ["Quick save", ["park", "walk", "wild", "drive", "fly"], [KEY_F5]],
	"quick_load": ["Quick load", ["park", "walk", "wild", "drive", "fly"], [KEY_F9]],
	"stats": ["Stats", ["park", "walk", "wild", "drive", "fly"], [KEY_F3]],
	"hide_ui": ["Hide or show the interface", ["park", "walk", "wild", "drive", "fly"], [KEY_F1]],
	"walk_mode": ["Walk mode on or off", ["park", "walk", "wild", "drive", "fly"], [KEY_TAB]],
	"view": ["First or third person", ["walk", "wild", "drive", "fly"], [KEY_V]],
	# Build tools (BuildTool.TOOL_KEYS)
	"tool_select": ["Inspect", ["park"], [KEY_I]],
	"tool_path": ["Path", ["park"], [KEY_P]],
	"tool_road": ["Road", ["park"], [KEY_R]],
	"tool_fence": ["Fence", ["park"], [KEY_F]],
	"tool_high": ["High-security fence", ["park"], [KEY_H]],
	"tool_track": ["Tour track", ["park"], [KEY_K]],
	"tool_tree": ["Trees", ["park"], [KEY_T]],
	"tool_rock": ["Rocks", ["park"], [KEY_G]],
	"tool_raise": ["Raise ground", ["park"], [KEY_U]],
	"tool_lower": ["Lower ground", ["park"], [KEY_J]],
	"tool_flatten": ["Level ground", ["park"], [KEY_L]],
	"tool_pond": ["Dig pond", ["park"], [KEY_O]],
	"tool_bulldoze": ["Bulldoze", ["park"], [KEY_X, KEY_DELETE]],
	"tool_measure": ["Measure", ["park"], [KEY_B]],
	# On foot
	"bite": ["Bite or gore (also left click)", ["wild"], [KEY_G], MOUSE_BUTTON_LEFT],
	"jump": ["Jump", ["walk", "wild"], [KEY_SPACE]],
	"run": ["Walk or run", ["walk", "wild"], [KEY_CTRL, KEY_CAPSLOCK]],
	"use": ["Use, talk, enter, get out", ["walk", "wild", "drive", "fly"], [KEY_F]],
	"drive": ["Drive, or do the vehicle's job", ["walk", "drive", "fly"], [KEY_E]],
	"free_mouse": ["Free the mouse (hold)", ["walk", "wild", "drive", "fly"], [KEY_ALT]],
	# The helicopter
	"climb": ["Climb", ["fly"], [KEY_SPACE]],
	"descend": ["Descend", ["fly"], [KEY_C, KEY_CTRL]],
	"gun": ["Arm or disarm the gun", ["fly"], [KEY_G]],
	"hand_call": ["Hand a call to the pilot", ["fly"], [KEY_H]],
	# On foot in a reserve
	"crouch_hold": ["Crouch (hold)", ["walk", "wild"], [KEY_SHIFT]],
	"crouch": ["Crouch or stand", ["walk", "wild"], [KEY_C]],
	"prone": ["Lie down or get up", ["walk", "wild"], [KEY_Z]],
	"sleep": ["Sleep or wake", ["wild"], [KEY_B]],
	"slot_1": ["Rifle", ["wild"], [KEY_1]],
	"slot_2": ["Axe", ["wild"], [KEY_2]],
	"slot_3": ["Spear (once made)", ["wild"], [KEY_3]],
	"slot_4": ["Darts (in a mission)", ["wild"], [KEY_4]],
	"swap": ["The last one in hand", ["wild"], [KEY_Q]],
	"reload": ["Reload", ["wild"], [KEY_R]],
	"breath": ["Hold your breath (aiming)", ["aim"], [KEY_CTRL]],
	"inventory": ["Inventory", ["wild"], [KEY_E, KEY_I]],
	"eat": ["Eat", ["wild"], [KEY_X]],
	"sip": ["Drink from the canteen", ["wild"], [KEY_T]],
	"bandage": ["Bandage", ["wild"], [KEY_H]],
	"torch": ["Torch", ["wild"], [KEY_L]],
	"notes": ["Read the notes you found", ["wild"], [KEY_J]],
}

## Names shorter or clearer than OS.get_keycode_string's.
const NAMES := {
	KEY_CAPSLOCK: "Caps Lock", KEY_PAGEUP: "Page Up", KEY_PAGEDOWN: "Page Down",
	KEY_EQUAL: "+", KEY_MINUS: "-", KEY_KP_ADD: "Keypad +", KEY_KP_SUBTRACT: "Keypad -",
	KEY_UP: "Up", KEY_DOWN: "Down", KEY_LEFT: "Left", KEY_RIGHT: "Right",
	KEY_CTRL: "Ctrl", KEY_ALT: "Alt", KEY_SHIFT: "Shift", KEY_SPACE: "Space",
	KEY_DELETE: "Delete", KEY_ESCAPE: "Esc", KEY_TAB: "Tab", KEY_HOME: "Home",
}

## Keys the player may not take for an action.
const RESERVED: Array[int] = [KEY_ESCAPE]

static var _bound := {}       # id -> Array of keycodes, only the ones changed
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK or not cfg.has_section("keys"):
		return
	for id: String in cfg.get_section_keys("keys"):
		if not ACTIONS.has(id):
			continue
		var codes: Array = []
		for c: Variant in cfg.get_value("keys", id, []):
			codes.append(int(c))
		_bound[id] = codes


static func _save() -> void:
	_swap_cache.clear()
	_re_cache.clear()
	var cfg := ConfigFile.new()
	for id: String in _bound:
		cfg.set_value("keys", id, _bound[id])
	cfg.save(PATH)


static func defaults(id: String) -> Array:
	return ACTIONS[id][2] if ACTIONS.has(id) else []


## The keys bound to an action.
static func keys(id: String) -> Array:
	_load()
	if _bound.has(id):
		return _bound[id]
	return defaults(id)


## A key pressed: is it one of this action's keys?
static func hit(code: int, id: String) -> bool:
	return code != KEY_NONE and keys(id).has(code)


## A single press, including a click too short to span a simulation tick.
static func pressed(event: InputEvent, id: String) -> bool:
	if event is InputEventKey:
		return event.pressed and not event.echo and hit(event.keycode, id)
	var action: Array = ACTIONS[id]
	return event is InputEventMouseButton and event.pressed and action.size() > 3 and event.button_index == action[3]


## Any of the action's keys held down.
static func held(id: String) -> bool:
	for c: int in keys(id):
		if Input.is_key_pressed(c):
			return true
	return false


static func key_name(code: int) -> String:
	return String(NAMES[code]) if NAMES.has(code) else OS.get_keycode_string(code)


## "E", "Ctrl or Caps Lock", "none".
static func label(id: String) -> String:
	var bits: Array[String] = []
	for c: int in keys(id):
		bits.append(key_name(c))
	return " or ".join(bits) if not bits.is_empty() else "none"


## The first key only: for prompts ("E: talk").
static func short(id: String) -> String:
	var k := keys(id)
	return key_name(int(k[0])) if not k.is_empty() else "?"


static func title(id: String) -> String:
	return String(ACTIONS[id][0]) if ACTIONS.has(id) else id


static func changed(id: String) -> bool:
	_load()
	return _bound.has(id)


static func any_changed() -> bool:
	_load()
	return not _bound.is_empty()


## Binds the action to this one key (its other default keys go).
static func bind(id: String, code: int) -> bool:
	if not ACTIONS.has(id) or code == KEY_NONE or RESERVED.has(code):
		return false
	_load()
	if [code] == defaults(id):
		_bound.erase(id)
	else:
		_bound[id] = [code]
	_save()
	return true


static func reset(id: String) -> void:
	_load()
	_bound.erase(id)
	_save()


static func reset_all() -> void:
	_load()
	_bound.clear()
	_save()


## The other actions sharing a key and a context with this one.
static func clashes(id: String) -> Array[String]:
	var out: Array[String] = []
	if not ACTIONS.has(id):
		return out
	var mine := keys(id)
	var ctx: Array = ACTIONS[id][1]
	for other: String in ACTIONS:
		if other == id:
			continue
		var shared := false
		for c: String in ACTIONS[other][1]:
			if ctx.has(c):
				shared = true
				break
		if not shared:
			continue
		for k: int in keys(other):
			if mine.has(k):
				out.append(other)
				break
	return out


## Prompts are written with the default keys ("E: talk", "press F", "(H)").
## With a key changed, the action's default key in such a place is replaced by
## the new one, for the actions read in that context. Nothing changes while
## every key is as it came.
static func relabel(text: String, ctx: String) -> String:
	_load()
	if _bound.is_empty() or text == "":
		return text
	var swap := _swaps(ctx)
	if swap.is_empty():
		return text
	var re: RegEx = _re_cache[ctx]
	var out := text
	var found := re.search_all(text)
	found.reverse()   # from the end, so earlier places keep their offsets
	for m: RegExMatch in found:
		out = out.substr(0, m.get_start(2)) + String(swap[m.get_string(2)]) + out.substr(m.get_end(2))
	return out


static var _swap_cache := {}   # context -> {default key name: new key name}
static var _re_cache := {}


static func _swaps(ctx: String) -> Dictionary:
	if _swap_cache.has(ctx):
		return _swap_cache[ctx]
	var swap := {}
	for id: String in _bound:
		var a: Array = ACTIONS[id]
		if not (a[1] as Array).has(ctx):
			continue
		var was := key_name(int(defaults(id)[0]))
		var now := short(id)
		if was != now:
			swap[was] = now
	_swap_cache[ctx] = swap
	if not swap.is_empty():
		var alts: Array[String] = []
		for w: String in swap:
			alts.append(_escape(w))
		_re_cache[ctx] = RegEx.create_from_string("(^|\\s{2,}|[Pp]ress |[Hh]old |\\()(" + "|".join(alts) + ")(?=[:)\\s]|$)")
	return swap


static func _escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += ("\\" + ch) if "\\^$.|?*+()[]{}".contains(ch) else ch
	return out


## The context the player is in now, for relabel.
static func context() -> String:
	var pl := Game.player
	if pl == null or pl.rig == null or not pl.rig.walking():
		return "park"
	if pl.busy == "fly":
		return "fly"
	if pl.busy == "drive":
		return "drive"
	if Game.has(&"kit"):
		return "wild"
	return "walk"
