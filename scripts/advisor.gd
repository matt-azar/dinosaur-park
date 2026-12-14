class_name Advisor
extends Node
## What the park's advisers share: the park manager (`Manager`, Dave) and the
## head paleontologist (`Paleontologist`, Paula). An adviser goes over the park
## every REVIEW game-seconds (from the park's first day: `active()` is true
## whatever has been built), recomputing every piece of
## advice from scratch with `survey()`, so anything resolved disappears.
##
## Each piece of advice (`items`) is a Dictionary: "id" (stable: the same
## problem keeps its id), "kind", "prio" (3 urgent, 2 important, 1 worth
## doing, 0 a suggestion), "score" (orders items of one priority), "title",
## "text" (the reason, with its numbers), "action" (a one-click change: {"do",
## ..., "label"}, or empty) and "show" ({"cell", "tool": [tool, arg],
## "window"}: where to look and what to pick, or empty).
##
## Not nagging: at most MAX_ITEMS are kept; each one is posted as a message
## (with buttons) at most once in POST_DAYS and only POSTS_PER_REVIEW at a
## time; a dismissed one stays quiet for DISMISS_DAYS; after its action is
## applied, that advice waits `settle_days(kind)` for the change to show.
##
## A subclass overrides survey(), _do(), active(), role(), window_kind() and
## icon(), and sets `person_name` (ensure_name). A costly survey also offers
## its checks one by one (`survey_steps()`, Manager and Paleontologist do): a
## review on the tick then runs one check a tick instead of the whole survey
## in one frame. A check that is dear in itself comes in parts: it returns true
## until its last part and is called again the next tick (`run_steps`).

## The Hud listens: move the camera, open a window or pick a tool.
signal show_requested(show: Dictionary)
## The advice list changed (review, dismissal, action).
signal changed

## Game-seconds between reviews: an hour and a half of the park's 16-hour day.
const REVIEW := 45.0
## And while the park is not yet open.
const SETUP_REVIEW := 4.0
const MAX_ITEMS := 7
const DISMISS_DAYS := 1.0
const POST_DAYS := 0.5
const POSTS_PER_REVIEW := 2

## The adviser's name (chosen when first employed; saved).
var person_name := ""
## Current advice, most important first.
var items: Array[Dictionary] = []
var dismissed := {}   # id -> park day (Grounds.now) until which it stays quiet
var posted := {}      # id -> park day it was last posted as a message
var settled := {}     # id -> park day until which it waits after its action (while the change shows)
var seen := {}        # id -> true once shown in the adviser's window (for the dock badge)
var reviews := 0

var _t := 2.0
var _active := false
var _steps: Array[Callable] = []    # a review under way: its checks still to run, one a tick
var _found: Array[Dictionary] = []  # and the advice its checks have found so far


func _ready() -> void:
	Sim.register("world", self)


## On the tick (slot "world"; 2026-12-12, docs/perf/tick-rest.md).
func sim_tick(dt: float) -> void:
	var now_active := active()
	if now_active != _active:
		_active = now_active
		if _active:
			ensure_name()
			var hello := welcome()
			if hello != "":
				Game.post_actions({"title": "%s here" % person_name, "text": hello, "kind": "good",
					"from": "%s %s" % [role(), person_name], "icon": icon(), "actions": [["Right", func() -> void: pass, "Close this."]]})
			_t = 3.0
		else:
			items.clear()
			changed.emit()
	if not _active:
		_steps.clear()
		return
	_tick(dt)
	if not _steps.is_empty():
		# A review under way: its next check, then the review's end once all are done.
		var step := _steps.pop_front() as Callable
		if step.call(_found) == true:
			_steps.push_front(step)   # a check in parts: its next part next tick
		if _steps.is_empty():
			_finish(_found)
	_t -= dt
	_t = minf(_t, review_every())
	if _t <= 0.0 and _steps.is_empty():
		_t = review_every()
		_found = []
		_steps = survey_steps()
		if _steps.is_empty():
			_finish(_found)


# --- What a subclass provides ---------------------------------------------------

## Whether the adviser is at work. Dave and Paula are with the park from its
## first day: they need no building and are never laid off.
func active() -> bool:
	return Game.staff != null and Game.has(&"advisers")


## The adviser's name, chosen when first needed.
func ensure_name() -> String:
	return person_name


## "Park Manager", "Head Paleontologist".
func role() -> String:
	return ""


## The message posted when the adviser starts work ("" for none).
func welcome() -> String:
	return "%s has started work." % person_name


## Game-seconds between reviews (shorter while the park is being set up, so
## the next step comes as soon as the last is done).
func review_every() -> float:
	return REVIEW if Advisor.park_open() else SETUP_REVIEW


## True once the park has its entrance (or in an exercise, which lays its own).
static func park_open() -> bool:
	return Game.map == null or Game.map.in_bounds(Game.map.entrance_cell) or Game.exercise != null


## The Hud window that lists this adviser's advice.
func window_kind() -> String:
	return ""


## The IconButton kind shown with the adviser's messages.
func icon() -> String:
	return ""


## Days a piece of advice of this kind waits after its action was applied.
func settle_days(_kind: String) -> float:
	return 0.5


## Called every tick while active (before a review is due).
func _tick(_dt: float) -> void:
	pass


## Everything the adviser would say now.
func survey() -> Array[Dictionary]:
	return []


## Carries out a one-click action. True if something was done.
func _do(_a: Dictionary) -> bool:
	return false


# --- Saving ------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"name": person_name, "dismissed": dismissed, "posted": posted, "settled": settled, "seen": seen, "reviews": reviews}


func from_dict(d: Dictionary) -> void:
	person_name = ""
	if String(d.get("name", "")) != "":
		ensure_name()
	dismissed = {}
	posted = {}
	settled = {}
	for k: String in d.get("dismissed", {}):
		dismissed[k] = float(d["dismissed"][k])
	for k: String in d.get("posted", {}):
		posted[k] = float(d["posted"][k])
	for k: String in d.get("settled", {}):
		settled[k] = float(d["settled"][k])
	# A save from before this has no "seen": the badge lights, as it always did.
	seen = {}
	for k: String in d.get("seen", {}):
		seen[k] = true
	reviews = int(d.get("reviews", 0))
	# Already working when the park was saved: no second welcome.
	_active = person_name != "" and active()


# --- Reviewing -------------------------------------------------------------------

## Goes over the park: recomputes the advice, drops what is resolved, dismissed
## or settling, keeps the most important, and posts what is new.
func review() -> void:
	_steps.clear()
	_finish(survey())


## The survey as checks to run in order, each adding to the list it is given.
## A review on the tick runs one a tick. The default is the whole survey as one.
func survey_steps() -> Array[Callable]:
	return [func(out: Array[Dictionary]) -> void: out.append_array(survey())]


## `steps` (survey_steps) all at once, a check in parts to its last part:
## what a survey off the tick (`review()`, the tests) finds.
static func run_steps(steps: Array[Callable]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for step in steps:
		while step.call(out) == true:
			pass
	return out


## A review's end: the advice found, filtered, ordered and posted.
func _finish(found: Array[Dictionary]) -> void:
	var now := Grounds.now()
	for table: Dictionary in [dismissed, settled]:
		for k: String in table.keys():
			if float(table[k]) <= now:
				table.erase(k)
	var fresh: Array[Dictionary] = []
	for it in found:
		if not dismissed.has(it["id"]) and not settled.has(it["id"]):
			fresh.append(it)
	fresh.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["prio"]) != int(b["prio"]):
			return int(a["prio"]) > int(b["prio"])
		return float(a["score"]) > float(b["score"]))
	items = fresh.slice(0, MAX_ITEMS)
	var sent := 0
	for it in items:
		var prio := int(it["prio"])
		if prio < 1 or (sent >= POSTS_PER_REVIEW and prio < 3):
			continue
		var id := String(it["id"])
		if posted.has(id) and now - float(posted[id]) < POST_DAYS:
			continue
		posted[id] = now
		_post(it)
		sent += 1
	for k: String in posted.keys():
		if now - float(posted[k]) > 5.0:
			posted.erase(k)
	reviews += 1
	changed.emit()


func has_item(id: String) -> bool:
	return not find(id).is_empty()


func find(id: String) -> Dictionary:
	for it in items:
		if it["id"] == id:
			return it
	return {}


## The player waves it away: quiet for DISMISS_DAYS.
func dismiss(id: String) -> void:
	dismissed[id] = Grounds.now() + DISMISS_DAYS
	_drop(id)


## High-priority advice not yet seen in the adviser's window (the dock badge).
func unseen_count() -> int:
	var n := 0
	for it in items:
		if int(it["prio"]) >= 2 and not seen.has(it["id"]):
			n += 1
	return n


func mark_seen() -> void:
	for it in items:
		seen[it["id"]] = true


## Applies an item's one-click action, after checking it still applies (the
## park is surveyed again) and through the usual costs, as doing it by hand
## would. Returns true if something was done.
func apply(id: String) -> bool:
	var it := {}
	for f in survey():
		if f["id"] == id:
			it = f
	if it.is_empty() or (it["action"] as Dictionary).is_empty():
		Game.post("%s: that no longer needs doing." % _signature(), "info")
		_drop(id)
		return false
	if not _do(it["action"]):
		return false
	settled[id] = Grounds.now() + settle_days(String(it["kind"]))
	_drop(id)
	return true


func _drop(id: String) -> void:
	for i in range(items.size() - 1, -1, -1):
		if items[i]["id"] == id:
			items.remove_at(i)
	changed.emit()


func _signature() -> String:
	return "%s %s" % [role(), person_name] if person_name != "" else "The %s" % role().to_lower()


## Posts an item as a message with its buttons.
func _post(it: Dictionary) -> void:
	var id := String(it["id"])
	var kind := "alert" if int(it["prio"]) >= 3 else ("warn" if int(it["prio"]) == 2 else "info")
	Game.post_actions({"title": String(it["title"]), "text": String(it["text"]), "kind": kind,
		"from": "%s %s" % [role(), person_name], "icon": icon(), "actions": buttons(it),
		"alive": func() -> bool: return has_item(id)})


## [[label, Callable, tooltip], ...] for an item: apply, show me, dismiss.
func buttons(it: Dictionary) -> Array:
	var id := String(it["id"])
	var out: Array = []
	var action: Dictionary = it["action"]
	if not action.is_empty():
		out.append([String(action["label"]), func() -> void: apply(id), "Do it now (checked again first)."])
	var show: Dictionary = it["show"]
	if not show.is_empty():
		out.append(["Show me", func() -> void: show_requested.emit(show), "Look at where this is about%s." % (" and pick the right tool" if show.has("tool") else "")])
	var later := ("%s won't raise this again" % person_name) if person_name != "" else "this won't come up again"
	out.append(["Dismiss", func() -> void: dismiss(id), "Not now: %s for %s." % [later, "a day" if DISMISS_DAYS <= 1.0 else "%d days" % roundi(DISMISS_DAYS)]])
	return out


# --- Helpers for surveys -----------------------------------------------------------

func _add(out: Array[Dictionary], id: String, kind: String, prio: int, score: float, title: String, text: String, action := {}, show := {}) -> void:
	out.append({"id": id, "kind": kind, "prio": prio, "score": score, "title": title, "text": text, "action": action, "show": show})


## "a Triceratops", "an Edmontosaurus".
static func an(name: String) -> String:
	return ("an " if name.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a ") + name


## "1 park hour", "3 park hours".
static func hours(n: int) -> String:
	return "%d park hour%s" % [n, "" if n == 1 else "s"]


func _pct(x: float) -> int:
	return roundi(x * 100.0)


func _money_text(v: int) -> String:
	return ("-$" if v < 0 else "$") + Hud.thousands(absi(v))


## A building tool to suggest, if it is unlocked.
func _tool(type: String) -> Array:
	return ["building", type] if Game.research.is_unlocked(type) else []


func _show(cell: Vector2i, tool: Array = [], window := "", overlay := "") -> Dictionary:
	var s := {}
	if overlay != "":
		s["map"] = overlay
	if Game.map.in_bounds(cell):
		s["cell"] = cell
	if not tool.is_empty():
		s["tool"] = tool
	if window != "":
		s["window"] = window
	return s
