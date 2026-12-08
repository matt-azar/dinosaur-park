class_name Manager
extends Node
## The park manager (`Game.manager`): with a Park Headquarters built and its
## manager employed (Staff window), goes over the park every few park hours
## and advises the player. It reads only what the player could find out:
## money and the finance history, prices, guest feedback (in full, as if from
## guest services), crowds, litter, grass, staff numbers, fences, dinosaurs,
## research and objectives.
##
## Each piece of advice (`items`) is a Dictionary: "id" (stable: the same
## problem keeps its id), "kind", "prio" (3 urgent, 2 important, 1 worth
## doing, 0 a suggestion), "score" (orders items of one priority), "title",
## "text" (the reason, with its numbers), "action" (a one-click change: {"do",
## ..., "label"}, or empty) and "show" ({"cell", "tool": [tool, arg],
## "window"}: where to look and what to pick, or empty).
##
## Not nagging: advice is recomputed from scratch at each review, so anything
## resolved disappears; at most MAX_ITEMS are kept; each one is posted as a
## message (with buttons) at most once in POST_DAYS and only POSTS_PER_REVIEW
## at a time; a dismissed one stays quiet for DISMISS_DAYS; after its action
## is applied, that advice waits SETTLE days (by kind) for the change to show
## (guest opinions take a while to catch up with a new price).

## Typed questions ("Ask Dave" in the Manager window) are answered by `dave`
## (scripts/dave.gd) from the same state; `asked` keeps the last few answers
## for the window (not saved).

## The Hud listens: move the camera, open a window or pick a tool.
signal show_requested(show: Dictionary)
## The advice list changed (review, dismissal, action).
signal changed

## Game-seconds between reviews: an hour and a half of the park's 16-hour day.
const REVIEW := 45.0
const MAX_ITEMS := 7
const DISMISS_DAYS := 1.0
const POST_DAYS := 0.5
const POSTS_PER_REVIEW := 2
## Days a piece of advice stays quiet after its one-click action was applied, by kind.
const SETTLE := {"fee": 1.5, "price": 1.0, "staff": 0.5, "research": 0.25, "dig": 0.25, "hatch": 0.25,
	"fence": 0.25, "repair": 0.25, "dino": 0.1, "contract": 0.25}
## Guests in need within this many metres of a place to see to it are on their way.
const NEAR_M := 90.0
## Guest feedback needed before judging from it.
const MIN_FEEDBACK := 10
## The park manager.
const NAME := "Dave"
## Answers kept for the Manager window.
const ASKED_KEPT := 3
## The amenity for each kind of need: thoughts about it, and what to build.
const NEEDS := {
	"hunger": {"far": "far_food", "none": "no_food", "build": "food_stand", "what": "food"},
	"thirst": {"far": "far_drink", "none": "no_drink", "build": "drinks_stand", "what": "drinks"},
	"bladder": {"far": "far_restroom", "none": "no_restroom", "build": "restroom", "what": "restrooms"},
	"rest": {"far": "far_seat", "none": "no_seat", "build": "picnic_area", "what": "somewhere to sit"},
}

## The manager's name (chosen when first employed; saved).
var person_name := ""
## Current advice, most important first.
var items: Array[Dictionary] = []
var dismissed := {}   # id -> park day (Grounds.now) until which it stays quiet
var posted := {}      # id -> park day it was last posted as a message
var settled := {}     # id -> park day until which it waits after its action (while the change shows)
var seen := {}        # id -> true once shown in the Manager window (for the dock badge)
var reviews := 0
var dave := Dave.new()
var asked: Array[Dictionary] = []   # Dave.answer() results, newest last

var _t := 2.0
var _active := false
var _peak := 0                 # most guests at once seen today (since the manager started)
var _peak_before := 0          # and yesterday
var _peak_day := -1
var _watched := 0.0            # game-seconds at work this session (a full day before judging yesterday's profit)
var _takings := {}             # building type -> [takings, park day, price] when last noted
var _blocks_version := -1
var _block_paths := PackedInt32Array()   # path cells per ParkSim crowd block
var _block_cell := PackedInt32Array()    # a path cell (index) near each block's middle, or -1


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	var now_active := active()
	if now_active != _active:
		_active = now_active
		if _active:
			ensure_name()
			Game.post("%s, your park manager, has started at the Park Headquarters and will go over the park every few hours (Manager window, N)." % person_name, "good")
			_t = 3.0
		else:
			items.clear()
			changed.emit()
	if not _active:
		return
	if _peak_day != Game.day:
		_peak_before = _peak if _peak_day >= 0 else 0
		_peak = 0
		_peak_day = Game.day
	_peak = maxi(_peak, Game.visitors.size())
	_watched += dt
	_t -= dt
	if _t <= 0.0:
		_t = REVIEW
		review()


## Answers a typed question (see Dave) and keeps it for the Manager window.
func ask(text: String) -> Dictionary:
	var a := dave.answer(text)
	asked.append(a)
	while asked.size() > ASKED_KEPT:
		asked.pop_front()
	changed.emit()
	return a


## The manager's name, chosen when first needed.
func ensure_name() -> String:
	if person_name == "":
		person_name = NAME
	return person_name


## Advice is given only with a Park Headquarters and its manager employed.
func active() -> bool:
	return Game.staff != null and Game.staff.employed("hq") > 0


func to_dict() -> Dictionary:
	return {"name": person_name, "dismissed": dismissed, "posted": posted, "settled": settled, "reviews": reviews}


func from_dict(d: Dictionary) -> void:
	person_name = NAME if String(d.get("name", "")) != "" else ""
	dismissed = {}
	posted = {}
	settled = {}
	for k: String in d.get("dismissed", {}):
		dismissed[k] = float(d["dismissed"][k])
	for k: String in d.get("posted", {}):
		posted[k] = float(d["posted"][k])
	for k: String in d.get("settled", {}):
		settled[k] = float(d["settled"][k])
	reviews = int(d.get("reviews", 0))
	# Already working when the park was saved: no second welcome.
	_active = person_name != "" and active()


# --- Reviewing -------------------------------------------------------------------

## Goes over the park: recomputes the advice, drops what is resolved, dismissed
## or settling, keeps the most important, and posts what is new.
func review() -> void:
	var now := Grounds.now()
	for table: Dictionary in [dismissed, settled]:
		for k: String in table.keys():
			if float(table[k]) <= now:
				table.erase(k)
	var fresh: Array[Dictionary] = []
	for it in survey():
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


## High-priority advice not yet seen in the Manager window (the dock badge).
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
	settled[id] = Grounds.now() + float(SETTLE.get(String(it["kind"]), 0.5))
	_drop(id)
	return true


func _drop(id: String) -> void:
	for i in range(items.size() - 1, -1, -1):
		if items[i]["id"] == id:
			items.remove_at(i)
	changed.emit()


func _signature() -> String:
	return "Manager %s" % person_name if person_name != "" else "The park manager"


## Posts an item as a message with its buttons.
func _post(it: Dictionary) -> void:
	var id := String(it["id"])
	var kind := "alert" if int(it["prio"]) >= 3 else ("warn" if int(it["prio"]) == 2 else "info")
	Game.post_actions({"title": String(it["title"]), "text": String(it["text"]), "kind": kind,
		"from": "Park Manager %s" % person_name, "icon": "manager", "actions": buttons(it),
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
	out.append(["Dismiss", func() -> void: dismiss(id), "Not now: the manager won't raise this again for a couple of days."])
	return out


# --- One-click actions -------------------------------------------------------------

func _do(a: Dictionary) -> bool:
	var st := Game.staff
	var r := Game.research
	match String(a["do"]):
		"fee":
			var old := Game.entrance_fee
			Game.entrance_fee = int(a["value"])
			Game.post("Ticket price changed from $%d to $%d." % [old, Game.entrance_fee], "good")
			return true
		"price":
			var t := String(a["type"])
			var old := Game.price_of(t)
			Game.set_type_price(t, int(a["value"]))
			_takings.erase(t)
			Game.post("%s price changed from $%d to $%d." % [Game.BUILDINGS[t]["name"], old, int(a["value"])], "good")
			return true
		"employ":
			var k := String(a["kind"])
			var before := st.employed(k)
			st.set_employed(k, int(a["count"]))
			var now := st.employed(k)
			Game.post("%s: %d employed (was %d); wages now $%s a day in all." % [Staff.role_name(k), now, before, Hud.thousands(st.payroll())], "good")
			return now != before
		"upgrade":
			var d := _dino(int(a["dino"]))
			if d == null:
				return false
			var reg := Game.map.region_of(d.cell())
			return FencePart.upgrade(Game.map.region_fence(reg))
		"repair":
			return _repair_fences()
		"contract":
			var broken: Array[Building] = []
			for b in Game.buildings:
				if b.broken:
					broken.append(b)
			if broken.is_empty() or not Game.spend(broken.size() * Game.CONTRACTOR_COST, "Staff work"):
				return false
			for b in broken:
				b.set_broken(false)
			Game.post("Contractors fixed %d broken-down building%s." % [broken.size(), "" if broken.size() == 1 else "s"], "good")
			return true
		"research":
			return r.start_project(String(a["id"]))
		"dig":
			return r.send(String(a["site"]))
		"hatch":
			return r.hatch(String(a["species"]))
		"tranq":
			var d := _dino(int(a["dino"]))
			if d == null or not d.loose:
				return false
			st.request_tranq(d)
			return true
		"treat":
			var d := _dino(int(a["dino"]))
			if d == null or not st.request_treat(d):
				return false
			Game.post("A ranger has been sent to treat %s." % d.display_name)
			return true
	return false


## Patches up damaged fence ($REPAIR_COST a section, staff work) and rebuilds
## destroyed sections (their fence price), as dragging the Fence tool would.
func _repair_fences() -> bool:
	var map := Game.map
	var cost := _repair_cost()
	if cost.x + cost.y <= 0:
		return false
	if Game.money < cost.x + cost.y:
		Game.spend(cost.x + cost.y, "Staff work")   # says there isn't enough
		return false
	Game.spend(cost.x, "Staff work")
	if cost.y > 0:
		Game.spend(cost.y, "Construction")
	var mended := 0
	for e: Vector3i in map.damaged.keys():
		map.repair_fence(e)
		mended += 1
	var rebuilt := 0
	for e: Vector3i in map.broken.keys():
		map.repair_fence(e)
		rebuilt += 1
	Game.post("Fences repaired: %d damaged section%s patched up, %d destroyed rebuilt ($%s)." % [mended, "" if mended == 1 else "s", rebuilt, Hud.thousands(cost.x + cost.y)], "good")
	return true


## (patching damaged sections, rebuilding destroyed ones) in dollars.
func _repair_cost() -> Vector2i:
	var map := Game.map
	var rebuild := 0
	for e: Vector3i in map.broken:
		if map.can_place_fence(e):
			rebuild += int(ParkMap.FENCE_TYPES[int(map.broken[e])]["cost"])
	return Vector2i(map.damaged.size() * Game.REPAIR_COST, rebuild)


func _dino(number: int) -> Dinosaur:
	for d in Game.dinosaurs:
		if d.number == number and not d.dead:
			return d
	return null


# --- Survey: what the manager would advise now ---------------------------------------

func survey() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if Game.map == null or Game.staff == null or Game.research == null:
		return out
	_refresh_blocks()
	var fb := Game.feedback_summary()
	var said := {}
	if int(fb["count"]) >= MIN_FEEDBACK:
		for t: Array in fb["thoughts"]:
			said[t[0]] = float(t[1])
	var lost := {}   # part -> stars lost against its best
	if int(fb["count"]) >= MIN_FEEDBACK:
		var parts: Dictionary = fb["parts"]
		lost["Dinosaurs"] = (Game.DINO_HAPPINESS - float(parts["Dinosaurs"])) * 5.0
		lost["Amenities"] = (Game.AMENITY_HAPPINESS - float(parts["Amenities"])) * 5.0
		lost["Value"] = (Game.VALUE_HAPPINESS - float(parts["Value"])) * 5.0
		for p: String in ["Safety", "Weather", "Crowding", "Cleanliness", "Scenery"]:
			lost[p] = -float(parts.get(p, 0.0)) * 5.0
	_safety(out)
	_dino_care(out)
	_money(out)
	_prices(out, said)
	_fee(out, said)
	_staffing(out, said, lost)
	_amenities(out, said)
	_medical(out, said)
	_scenery(out, said, lost)
	_buses(out, said)
	_research_advice(out, said, lost)
	_dino_supply(out, said, lost)
	_comfort_and_crowds(out, said, lost)
	return out


func _add(out: Array[Dictionary], id: String, kind: String, prio: int, score: float, title: String, text: String, action := {}, show := {}) -> void:
	out.append({"id": id, "kind": kind, "prio": prio, "score": score, "title": title, "text": text, "action": action, "show": show})


## "a Food Stand", "Restrooms".
static func _a(name: String) -> String:
	return name if name.ends_with("s") else "a " + name


func _pct(x: float) -> int:
	return roundi(x * 100.0)


func _money_text(v: int) -> String:
	return ("-$" if v < 0 else "$") + Hud.thousands(absi(v))


## A building tool to suggest, if it is unlocked.
func _tool(type: String) -> Array:
	return ["building", type] if Game.research.is_unlocked(type) else []


func _show(cell: Vector2i, tool: Array = [], window := "") -> Dictionary:
	var s := {}
	if Game.map.in_bounds(cell):
		s["cell"] = cell
	if not tool.is_empty():
		s["tool"] = tool
	if window != "":
		s["window"] = window
	return s


## Loose and sick dinosaurs, fences too weak for what they hold, broken fences.
func _safety(out: Array[Dictionary]) -> void:
	var st := Game.staff
	var map := Game.map
	var rangers := st.ranger_count()
	var heli_busy := {}
	for h in Game.medical.helis if Game.medical != null else []:
		if not h.is_free() and h.task.has("target"):
			heli_busy[h.task["target"]] = true
	for d in Game.dinosaurs:
		if d.dead or d.carried:
			continue
		if d.loose and d.state != Dinosaur.State.SLEEP:
			if st.ranger_for(d) != null or heli_busy.has(d):
				continue
			var what := "%s is loose among the guests%s." % [d.display_name, " and it is a meat-eater" if d.is_carnivore() else ""]
			if rangers > 0:
				_add(out, "loose:%d" % d.number, "dino", 3, 10.0 if d.is_carnivore() else 8.0, "Tranquilise %s" % d.display_name,
					what + " Send a ranger to dart it now, ahead of other jobs; it can then be moved home.",
					{"do": "tranq", "dino": d.number, "label": "Send a ranger"}, _show(d.cell()))
			elif st.capacity("ranger") == 0:
				_add(out, "loose:%d" % d.number, "dino", 3, 9.0, "Build a Ranger Station",
					what + " You have no rangers to catch it: a Ranger Station's jeeps dart loose animals and bring them home.", {}, _show(d.cell(), _tool("ranger_station")))
		elif d.sick and not d.loose:
			if st.ranger_for(d) != null:
				continue
			if rangers > 0:
				_add(out, "sick:%d" % d.number, "dino", 2, 5.0, "Treat %s" % d.display_name,
					"%s is sick and no ranger is on the way yet: guests who see it worry, and it can die. Treatment costs %s." % [d.display_name, _money_text(Game.TREAT_COST)],
					{"do": "treat", "dino": d.number, "label": "Send a ranger"}, _show(d.cell()))
			elif st.capacity("ranger") == 0:
				_add(out, "sick:%d" % d.number, "dino", 2, 5.0, "Build a Ranger Station",
					"%s is sick and you have no rangers to treat it." % d.display_name, {}, _show(d.cell(), _tool("ranger_station")))
	# Exhibits holding animals that break ordinary fence.
	var regions := {}
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.loose or not d.needs_high_fence():
			continue
		var r := map.region_of(d.cell())
		if r < 0 or not map.is_region_weak(r):
			continue
		if not regions.has(r) or d.data["attack"] > (regions[r] as Dinosaur).data["attack"]:
			regions[r] = d
	for r: int in regions:
		var d: Dinosaur = regions[r]
		var s := FencePart.survey(map.region_fence(r))
		var n := (s["to_upgrade"] as Array).size()
		if n == 0:
			continue
		var prio := 3 if d.is_carnivore() else 2
		var why := "The %s is fenced partly with ordinary fence (%d of %d sections), and a %s breaks through that." % [map.exhibit_name(r), n, int(s["sections"]), d.data["name"]]
		if Game.research.is_unlocked("high_fence"):
			_add(out, "weakfence:%d" % _first_number(map.region_dinosaurs(r)), "fence", prio, 9.0,
				"Upgrade the %s fence" % map.exhibit_name(r).trim_suffix(" exhibit"),
				why + " Upgrading those sections to high-security costs %s." % _money_text(int(s["cost"])),
				{"do": "upgrade", "dino": d.number, "label": "Upgrade (%s)" % _money_text(int(s["cost"]))}, _show(d.cell()))
	# Damaged and destroyed fences with nobody to mend them.
	var damaged := map.damaged.size()
	var destroyed := map.broken.size()
	if damaged + destroyed > 0 and st.employed("maintenance") == 0 and st.capacity("maintenance") == 0:
		var cost := _repair_cost()
		var where := ParkMap.NO_CELL
		for e: Vector3i in map.broken:
			where = map.edge_cells(e)[0]
			break
		if where == ParkMap.NO_CELL:
			for e: Vector3i in map.damaged:
				where = map.edge_cells(e)[0]
				break
		_add(out, "repair", "repair", 3 if destroyed > 0 else 2, 7.0, "Repair the fences",
			"%d fence section%s damaged and %d destroyed, and you have no mechanics to mend them. Patching and rebuilding them now costs %s; a Maintenance Workshop would do it as they break." % [damaged, " is" if damaged == 1 else "s are", destroyed, _money_text(cost.x + cost.y)],
			{"do": "repair", "label": "Repair (%s)" % _money_text(cost.x + cost.y)}, _show(where, _tool("maintenance")))
	var broken_b: Array[Building] = []
	for b in Game.buildings:
		if b.broken:
			broken_b.append(b)
	if not broken_b.is_empty() and st.count("maintenance") == 0 and st.capacity("maintenance") == 0:
		var cost := broken_b.size() * Game.CONTRACTOR_COST
		_add(out, "contract", "contract", 2, 4.0, "Fix the broken-down buildings",
			"%d building%s broken down (the %s first), and guests who wanted %s go without. Contractors can fix %s now for %s; a Maintenance Workshop's mechanics do it cheaper." % [
				broken_b.size(), " is" if broken_b.size() == 1 else "s are", broken_b[0].display_name(), "it" if broken_b.size() == 1 else "them",
				"it" if broken_b.size() == 1 else "them", _money_text(cost)],
			{"do": "contract", "label": "Call contractors (%s)" % _money_text(cost)}, _show(broken_b[0].origin, _tool("maintenance")))


func _first_number(ds: Array[Dinosaur]) -> int:
	var best := 1 << 30
	for d in ds:
		best = mini(best, d.number)
	return best


## Food, water and comfort, one piece of advice per exhibit and problem.
func _dino_care(out: Array[Dictionary]) -> void:
	var map := Game.map
	var done := {}
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.loose:
			continue
		var r := map.region_of(d.cell())
		var exhibit := map.exhibit_name(r)
		if not d.has_water() and not done.has("water:%d" % r):
			done["water:%d" % r] = true
			_add(out, "water:%d" % d.number, "dino", 2, 6.0, "Dig a pond in the %s" % exhibit.trim_suffix(" exhibit") + " exhibit",
				"%s has no water it can reach in its enclosure%s. Dig a pond inside the fence (Terrain > Dig Pond)." % [d.display_name, " and is thirsty" if d.thirst > 0.5 else ""],
				{}, _show(d.cell(), ["pond", ""]))
		if d.hunger > 0.6 and not done.has("food:%d:%s" % [r, d.data["diet"]]):
			var feeder := false
			for b in Game.buildings:
				if b.data.get("kind", "") == "feeder" and b.data.get("diet", "") == d.data["diet"]:
					for c in map.access_cells(b, "dino"):
						if map.region_of(c) == r:
							feeder = true
							break
				if feeder:
					break
			if not feeder:
				done["food:%d:%s" % [r, d.data["diet"]]] = true
				var type := "carnivore_feeder" if d.is_carnivore() else "herbivore_feeder"
				_add(out, "food:%d" % d.number, "dino", 2, 6.0, "Build a %s for the %s" % [Game.BUILDINGS[type]["name"], exhibit.trim_suffix(" exhibit")],
					"%s is %d%% hungry and there is no %s in its enclosure%s." % [d.display_name, _pct(d.hunger), String(Game.BUILDINGS[type]["name"]).to_lower(),
						"" if d.is_carnivore() else " (plant-eaters browse trees, but not enough)"],
					{}, _show(d.cell(), _tool(type)))
		if d.comfort < 0.35 and not done.has("comfort:%d:%s" % [r, d.species]):
			done["comfort:%d:%s" % [r, d.species]] = true
			var notes := d.comfort_notes()
			_add(out, "comfort:%d" % d.number, "dino", 1, 3.0, "%s is unhappy" % d.display_name,
				"Comfort %d%%%s. Unhappy animals test the fences and thrill guests less." % [_pct(d.comfort), (": " + "; ".join(notes).to_lower()) if not notes.is_empty() else ""],
				{}, _show(d.cell()))


## Debt and losses.
func _money(out: Array[Dictionary]) -> void:
	var y := Game.finance_yesterday
	var costs: Array = []
	for k: String in y:
		if int(y[k]) < 0:
			costs.append([k, -int(y[k])])
	costs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[1]) > int(b[1]))
	var top: Array[String] = []
	for k in mini(3, costs.size()):
		top.append("%s %s" % [costs[k][0], _money_text(int(costs[k][1]))])
	var biggest := (" Yesterday's biggest costs: %s." % ", ".join(top)) if not top.is_empty() else ""
	# What costs most to keep running, by building type (upkeep and staff).
	var running := {}
	var st := Game.staff
	for b in Game.buildings:
		var c := int(b.data.get("upkeep", 0)) + (0 if st.pays(b) else int(b.data.get("salaries", 0)))
		running[b.type] = int(running.get(b.type, 0)) + c
	for b in Game.buildings:
		var kind := String(b.data.get("kind", ""))
		if st.pays(b) and not running.has("staff:" + kind):
			running["staff:" + kind] = st.employed(kind) * Staff.wage(kind)
	var types: Array = running.keys()
	types.sort_custom(func(a: String, b: String) -> bool: return int(running[a]) > int(running[b]))
	var dear: Array[String] = []
	for k in mini(3, types.size()):
		var t := String(types[k])
		if t.begins_with("staff:"):
			var kind := t.substr(6)
			dear.append("%d %s (%s)" % [st.employed(kind), Staff.role_name(kind).to_lower(), _money_text(int(running[t]))])
		else:
			var n := Game.count_buildings_of_type(t)
			dear.append("%d %s%s (%s)" % [n, Game.BUILDINGS[t]["name"], "" if n == 1 else "s", _money_text(int(running[t]))])
	var dearest := (" The most expensive to keep: %s a day." % ", ".join(dear)) if not dear.is_empty() else ""
	if Game.money < 0:
		_add(out, "debt", "money", 3, 8.0, "Get out of debt",
			"The park is %s in debt.%s%s Lay off staff you can spare, raise prices that are below fair, and hold off building until income covers the running costs." % [_money_text(-Game.money), biggest, dearest],
			{}, _show(ParkMap.NO_CELL, [], "finances"))
	elif Game.last_profit < 0 and Game.day > 3 and not Game.dinosaurs.is_empty() and _watched >= Game.DAY_LENGTH:
		_add(out, "loss", "money", 2, 4.0, "The park is losing money",
			"Yesterday's operating profit was %s.%s%s More guests come for more and bigger dinosaurs; staff and buildings you don't need cost money every day." % [_money_text(Game.last_profit), biggest, dearest],
			{}, _show(ParkMap.NO_CELL, [], "finances"))


## Shop, tour, museum and room prices against what guests think fair.
func _prices(out: Array[Dictionary], said: Dictionary) -> void:
	var now := Grounds.now()
	for type: String in Game.BUILDINGS:
		var info: Dictionary = Game.BUILDINGS[type]
		var fair := int(info.get("price", 0))
		var count := Game.count_buildings_of_type(type)
		if fair <= 0 or count == 0:
			_takings.erase(type)
			continue
		var cur := Game.price_of(type)
		# Takings per day since the price was last noted (for estimates).
		var total := 0
		for b in Game.buildings:
			if b.type == type:
				total += b.revenue
		var mark: Array = _takings.get(type, [])
		if mark.is_empty() or int(mark[2]) != cur or now - float(mark[1]) > 2.0:
			_takings[type] = [total, now, cur]
			mark = _takings[type]
		var days := now - float(mark[1])
		var per_day := float(total - int(mark[0])) / days if days >= 0.3 else -1.0
		var serves := String(info.get("serves", ""))
		var gripe := String(Visitor.PRICE_GRIPES.get(serves, ""))
		var moaned := float(said.get(gripe, 0.0)) if gripe != "" else 0.0
		var name := String(info["name"])
		var step := Hud.price_step(fair)
		if cur > fair * 1.05 and (moaned >= 0.05 or cur > fair * 1.3):
			_add(out, "price:" + type, "price", 2 if moaned >= 0.15 else 1, moaned * 10.0 + 1.0, "Lower the %s price" % name,
				"%s charge $%d against a fair $%d%s. Guests who think a price too high go without and rate the park's value lower." % [
					name if count == 1 else "Your %d %ss" % [count, name], cur, fair,
					(": %d%% of guests complained" % _pct(moaned)) if moaned >= 0.05 else ""],
				{"do": "price", "type": type, "value": fair, "label": "Set to $%d" % fair}, _show(ParkMap.NO_CELL, [], "park"))
		elif cur <= fair - step and Game.rating >= 1.6 and moaned < 0.03:
			var gain := ""
			var est := 0
			if per_day > 0.0 and cur > 0 and serves != "room":
				est = roundi(per_day / cur * (fair - cur))
				gain = " At yesterday's sales that is about %s a day more." % _money_text(est)
			_add(out, "price:" + type, "price", 2 if est >= 1500 else 1, 1.0 + est / 1000.0, "Raise the %s price to fair" % name,
				"%s charge $%d, below the $%d guests think fair: they don't enjoy the park any more for it, and the park earns less.%s" % [
					name if count == 1 else "Your %d %ss" % [count, name], cur, fair, gain],
				{"do": "price", "type": type, "value": fair, "label": "Set to $%d" % fair}, _show(ParkMap.NO_CELL, [], "park"))


## Recent guests' excitement (and whether they rode a tour), for judging the ticket price.
func _recent_guests() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var n := Game.feedback.size()
	for i in range(maxi(0, n - 50), n):
		var f: Dictionary = Game.feedback[i]
		var th: Array = f["thoughts"]
		if th.has("death"):
			continue
		var parts: Dictionary = f["parts"]
		out.append(Vector2(clampf(float(parts.get("Dinosaurs", 0.0)) / Game.DINO_HAPPINESS, 0.0, 1.0), 0.24 if th.has("tour") else 0.0))
	return out


## Share of these guests who would find `fee` too dear, and their average value score.
static func _fee_verdict(guests: Array[Vector2], fee: int) -> Vector2:
	var dear := 0
	var value := 0.0
	for g in guests:
		var v := (Game.FEE_ANCHOR * (0.4 + 1.4 * g.x + g.y) - fee) / (Game.FEE_ANCHOR * 2.4)
		if v <= -0.08:
			dear += 1
		value += clampf(v, -0.25, Game.VALUE_HAPPINESS)
	var n := maxf(1.0, guests.size())
	return Vector2(dear / n, value / n)


## The entrance ticket: lower it if many find it too dear and a modest cut
## would put that right; raise it if the park is full and nobody minds.
func _fee(out: Array[Dictionary], said: Dictionary) -> void:
	var guests := _recent_guests()
	if guests.size() < 20 or not ParkSim.entrance_open():
		return
	var fee := Game.entrance_fee
	var now := _fee_verdict(guests, fee)
	var dear := float(said.get("expensive", 0.0))
	if dear >= 0.15 and now.x >= 0.15:
		var f := fee - 5
		while f >= int(fee * 0.75):
			var v := _fee_verdict(guests, f)
			if v.x <= 0.08:
				var stars := (v.y - now.y) * 5.0
				_add(out, "fee", "fee", 2, dear * 10.0, "Lower the ticket price to $%d" % f,
					"%d%% of guests thought the $%d ticket too dear for what they saw. At $%d about %d%% would think so, the average guest's value score would rise by %.1f stars, and more guests come at a lower price." % [
						_pct(dear), fee, f, _pct(v.x), stars],
					{"do": "fee", "value": f, "label": "Set to $%d" % f}, _show(ParkMap.NO_CELL, [], "park"))
				return
			f -= 5
		return
	var rep := ParkSim.report()
	var cap := int(rep["cap"])
	if dear < 0.05 and now.x <= 0.05 and Game.day_visitors() >= cap * 0.9 and cap > 20:
		var best := fee
		var f := fee + 5
		while f <= int(fee * 1.25):
			var v := _fee_verdict(guests, f)
			if v.x > 0.08 or (now.y - v.y) * 5.0 > 0.15:
				break
			best = f
			f += 5
		if best > fee:
			var v := _fee_verdict(guests, best)
			var per_day := float(rep["rate"]) * Game.DAY_LENGTH
			_add(out, "fee", "fee", 1, 2.0, "Raise the ticket price to $%d" % best,
				"The park is as busy as its dinosaurs can make it (%d day guests of the %d they draw) and only %d%% of guests find the $%d ticket dear. At $%d still only %d%% would; it costs the average guest %.2f stars of value and brings in about %s a day more." % [
					Game.day_visitors(), cap, _pct(now.x), fee, best, _pct(v.x), (now.y - v.y) * 5.0, _money_text(roundi(per_day * (best - fee)))],
				{"do": "fee", "value": best, "label": "Set to $%d" % best}, _show(ParkMap.NO_CELL, [], "park"))


## Staff numbers against what the park needs.
func _staffing(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	var st := Game.staff
	var map := Game.map
	# Cleaners: enough for the most guests the park has had since yesterday
	# morning, with a margin.
	var most := maxi(maxi(_peak, _peak_before), Game.visitors.size())
	var need := clampi(ceili((most * 1.2 - Staff.FREE_GUESTS) / float(Staff.GUESTS_PER_CLEANER)), 0, st.capacity("cleaning"))
	var cleaners := st.employed("cleaning")
	if st.litter_pressure > 0.0 or float(said.get("dirty", 0.0)) >= 0.1:
		if cleaners < st.capacity("cleaning"):
			var want := maxi(need, mini(st.capacity("cleaning"), cleaners + 2))
			_add(out, "staff:cleaning", "staff", 2, 6.0, "Hire cleaners",
				"Litter is building up: %d guests and your %d cleaners keep the paths clean for about %d. Hiring %d more (%s a day) covers the busiest the park has been lately." % [
					Game.visitors.size(), cleaners, st.cleaning_capacity(), want - cleaners, _money_text((want - cleaners) * Staff.wage("cleaning"))],
				{"do": "employ", "kind": "cleaning", "count": want, "label": "Hire %d (%s/day)" % [want - cleaners, _money_text((want - cleaners) * Staff.wage("cleaning"))]},
				_show(ParkMap.NO_CELL, [], "staff"))
		elif Game.research.is_unlocked("cleaning_hut"):
			_add(out, "build:cleaning", "build", 2, 5.0, "Build another Cleaning Hut",
				"Litter is building up: %d guests, and all %d cleaners your huts hold keep the paths clean for about %d. Each hut adds two cleaners (%d guests more)." % [
					Game.visitors.size(), cleaners, st.cleaning_capacity(), 2 * Staff.GUESTS_PER_CLEANER],
				{}, _show(_busiest_cell(), _tool("cleaning_hut")))
	elif cleaners > need + 2 and Game.day >= 2 and _watched >= Game.DAY_LENGTH:
		var save := (cleaners - need) * Staff.wage("cleaning")
		_add(out, "staff:cleaning", "staff", 2 if save >= 2000 else 1, save / 1000.0, "Lay off cleaners you don't need",
			"%d cleaners keep the paths clean for about %d guests, but the most the park has had since yesterday is %d. %d would do with a margin to spare, saving %s a day in wages." % [
				cleaners, st.cleaning_capacity(), most, need, _money_text(save)],
			{"do": "employ", "kind": "cleaning", "count": need, "label": "Keep %d (save %s/day)" % [need, _money_text(save)]}, _show(ParkMap.NO_CELL, [], "staff"))
	# Rangers when animals need them.
	var trouble := 0
	for d in Game.dinosaurs:
		if not d.dead and (d.loose or d.sick):
			trouble += 1
	if trouble > 0 and st.employed("ranger") == 0 and st.capacity("ranger") > 0:
		_add(out, "staff:ranger", "staff", 3, 8.0, "Employ rangers",
			"%d dinosaur%s loose or sick, and nobody works at your Ranger Station%s." % [trouble, " is" if trouble == 1 else "s are", "" if Game.count_buildings("ranger") == 1 else "s"],
			{"do": "employ", "kind": "ranger", "count": st.capacity("ranger"), "label": "Hire %d (%s/day)" % [st.capacity("ranger"), _money_text(st.capacity("ranger") * Staff.wage("ranger"))]},
			_show(ParkMap.NO_CELL, [], "staff"))
	# Mechanics when there is mending to do.
	var jobs := map.damaged.size() + map.broken.size()
	for b in Game.buildings:
		if b.broken:
			jobs += 1
	var mech := st.employed("maintenance")
	if jobs > 0 and mech < st.capacity("maintenance") and (mech == 0 or jobs > 8 * mech):
		var want := st.capacity("maintenance")
		_add(out, "staff:maintenance", "staff", 3 if mech == 0 and map.broken.size() > 0 else 2, 6.0, "Employ more mechanics",
			"%d repair%s waiting (fences and broken-down buildings) and %d mechanic%s employed out of %d." % [jobs, " is" if jobs == 1 else "s are", mech, "" if mech == 1 else "s", want],
			{"do": "employ", "kind": "maintenance", "count": want, "label": "Hire %d (%s/day)" % [want - mech, _money_text((want - mech) * Staff.wage("maintenance"))]},
			_show(ParkMap.NO_CELL, [], "staff"))
	# Tour drivers: a closed tour station earns nothing.
	var tours := st.employed("tour")
	if tours < st.capacity("tour"):
		var want := st.capacity("tour")
		_add(out, "staff:tour", "staff", 1, 2.0, "Staff the safari tours",
			"%d of your %d Safari Tour Stations have no driver, so they are closed. A driver costs %s a day; tours earn from every guest who rides." % [want - tours, want, _money_text(Staff.wage("tour"))],
			{"do": "employ", "kind": "tour", "count": want, "label": "Hire %d (%s/day)" % [want - tours, _money_text((want - tours) * Staff.wage("tour"))]},
			_show(ParkMap.NO_CELL, [], "staff"))
	# Guest services: someone to ask guests (the manager reads feedback anyway).
	if st.capacity("guest_services") > 0 and st.employed("guest_services") == 0:
		_add(out, "staff:guest_services", "staff", 0, 1.0, "Staff the Guest Services Office",
			"Nobody works at the Guest Services Office, so the Feedback window has no report on why guests rate the park as they do.",
			{"do": "employ", "kind": "guest_services", "count": 1, "label": "Hire 1 (%s/day)" % _money_text(Staff.wage("guest_services"))}, _show(ParkMap.NO_CELL, [], "staff"))
	elif st.capacity("guest_services") == 0 and Game.visitors.size() >= 40:
		_add(out, "build:guest_office", "build", 0, 0.5, "Build a Guest Services Office",
			"Its staff ask guests about their visit and write a report in the Feedback window: what they liked and where the park loses stars.", {}, _show(map.entrance_cell, _tool("guest_office")))


## Guests far from food, drinks, restrooms or seats: where guests are in
## need right now, more than NEAR_M from anywhere to see to it (anyone can
## see that by looking at the guests), backed by what guests who left said.
func _amenities(out: Array[Dictionary], said: Dictionary) -> void:
	if Game.visitors.size() < 10:
		return
	var map := Game.map
	var side := ceili(float(map.n) / ParkSim.CROWD_BLOCK)
	var scale := 1.0 / (Game.CELL * ParkSim.CROWD_BLOCK)
	for need: String in NEEDS:
		var info: Dictionary = NEEDS[need]
		var far := float(said.get(info["far"], 0.0))
		var none := float(said.get(info["none"], 0.0))
		var spots: Array[Vector3] = []
		for b in Game.buildings:
			if _serves(b, need):
				spots.append(b.center())
		var counts := PackedInt32Array()
		counts.resize(side * side)
		var dist := PackedFloat32Array()
		dist.resize(side * side)
		var best := -1
		for v in Game.visitors:
			if v.hidden or v.dead:
				continue
			var level: float = v.get(need) if need != "rest" else 1.0 - v.energy
			if level < 0.85:
				continue
			var d := INF
			for p in spots:
				d = minf(d, Vector2(p.x - v.position.x, p.z - v.position.z).length())
			if d < NEAR_M:
				continue
			var k := clampi(int(v.position.z * scale), 0, side - 1) * side + clampi(int(v.position.x * scale), 0, side - 1)
			counts[k] += 1
			dist[k] = maxf(dist[k], minf(d, 99999.0))
			if best < 0 or counts[k] > counts[best]:
				best = k
		if best < 0:
			continue
		var guests := counts[best]
		# Only worth building when a real share of guests minded, not because
		# a few happen to need one at this moment.
		if guests < 3 or far + none < 0.12:
			continue
		var cell := map.cell_of(_block_cell[best]) if _block_cell[best] >= 0 else ParkMap.NO_CELL
		if cell == ParkMap.NO_CELL:
			continue
		var type := String(info["build"])
		var bname := String(Game.BUILDINGS[type]["name"])
		var said_text := ""
		if far + none >= 0.05:
			said_text = "%d%% of guests who left %s. " % [_pct(far + none), ("went without %s or found them too far away" % info["what"]) if none > 0.02 else ("found %s too far away" % info["what"])]
		var where := ("the nearest is %d m away as the crow flies, further along the paths" % roundi(dist[best])) if dist[best] < 9000.0 else "there are none"
		_add(out, "amenity:" + need, "build", 2 if far + none >= 0.15 else 1, (far + none) * 10.0 + guests * 0.1,
			"Build %s here" % _a(bname),
			"%s%d guests on these paths are in need of %s right now and %s. A guest with needs to see to covers only a few hundred metres in a day: put %s every 60-80 m along the busy paths." % [
				said_text, guests, info["what"], where, info["what"]],
			{}, _show(cell, _tool(type)))


## Whether guests with `need` can see to it at `b`.
static func _serves(b: Building, need: String) -> bool:
	if b.broken:
		return false
	var s := String(b.data.get("serves", ""))
	var also: Array = b.data.get("also", [])
	match need:
		"hunger":
			return s == "hunger" or s == "meal" or also.has("meal")
		"thirst":
			return s == "thirst" or s == "meal" or also.has("meal")
		"bladder":
			return s == "bladder" or also.has("bladder")
		"rest":
			return s == "rest" or s == "meal" or also.has("rest")
	return false


## Guests taken ill with no first aid near.
func _medical(out: Array[Dictionary], said: Dictionary) -> void:
	if Game.medical == null or Game.visitors.size() < 30 or not Game.research.is_unlocked("first_aid"):
		return
	var missed := float(said.get("no_help", 0.0)) + float(said.get("no_medic", 0.0))
	if not Game.medical.helis.is_empty():
		return
	var spot := _worst_block(func(b: Building) -> bool: return b.data.get("kind", "") == "clinic", Medical.CLINIC_REACH)
	if spot.is_empty():
		return
	var clinics := Game.count_buildings("clinic")
	if clinics > 0 and missed < 0.03 and int(spot["guests"]) < 25:
		return
	_add(out, "medical", "build", 2 if missed >= 0.03 or clinics == 0 else 1, 3.0 + missed * 10.0,
		"Build a First Aid Clinic here" if clinics > 0 else "Build a First Aid Clinic",
		"%sGuests here (%d now) are beyond the reach of %s. A clinic's paramedic covers about %d m; a guest taken ill with no help in time knocks stars off the park." % [
			("%d%% of guests were taken ill, or saw someone collapse, with no help coming. " % _pct(missed)) if missed >= 0.01 else "",
			int(spot["guests"]), "any clinic" if clinics == 0 else "your clinics", roundi(Medical.CLINIC_REACH)],
		{}, _show(Vector2i(spot["cell"]), _tool("first_aid")))


## Long grass and neglected gardens.
func _scenery(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	var st := Game.staff
	var share := st.grounds.untidy_share(Game.map)
	var scen := float(lost.get("Scenery", 0.0))
	if share < 0.3 and scen < 0.1:
		return
	var overgrown := float(said.get("overgrown", 0.0))
	var detail := "%d%% of the grass beside your paths is overgrown%s" % [_pct(share), (" and %d%% of guests noticed" % _pct(overgrown)) if overgrown >= 0.03 else ""]
	var prio := 2 if scen >= 0.2 or share >= 0.6 else 1
	if st.capacity("landscaping") == 0:
		_add(out, "build:landscaping", "build", prio, share * 3.0, "Build a Landscaping Shed",
			detail + ". Landscapers mow beside the paths and tend the gardens within 80 m of their shed.", {}, _show(_busiest_cell(), _tool("landscaping_shed")))
	elif st.employed("landscaping") < st.capacity("landscaping"):
		var want := st.capacity("landscaping")
		var have := st.employed("landscaping")
		_add(out, "staff:landscaping", "staff", prio, share * 3.0, "Hire landscapers",
			detail + ". You employ %d landscaper%s of the %d your sheds hold." % [have, "" if have == 1 else "s", want],
			{"do": "employ", "kind": "landscaping", "count": want, "label": "Hire %d (%s/day)" % [want - have, _money_text((want - have) * Staff.wage("landscaping"))]},
			_show(ParkMap.NO_CELL, [], "staff"))
	elif share >= 0.3:
		_add(out, "build:landscaping", "build", prio, share * 3.0, "Build another Landscaping Shed",
			detail + ". Your landscapers only reach 80 m from their shed: build one where the grass is long.", {}, _show(_busiest_cell(), _tool("landscaping_shed")))


## The park bus.
func _buses(out: Array[Dictionary], said: Dictionary) -> void:
	var st := Game.staff
	var slow := float(said.get("bus_slow", 0.0))
	var depots := Game.count_buildings("bus_depot")
	var stops := Game.count_buildings("bus_stop")
	if depots > 0 and stops >= 2 and st.employed("bus_depot") < st.capacity("bus_depot") and (st.employed("bus_depot") == 0 or slow >= 0.1):
		var want := st.capacity("bus_depot")
		var have := st.employed("bus_depot")
		_add(out, "staff:bus_depot", "staff", 2, 4.0, "Employ bus drivers",
			"%d of your %d buses have no driver%s." % [want - have, want, (": %d%% of guests waited for a bus that never came" % _pct(slow)) if slow >= 0.05 else ""],
			{"do": "employ", "kind": "bus_depot", "count": want, "label": "Hire %d (%s/day)" % [want - have, _money_text((want - have) * Staff.wage("bus_depot"))]},
			_show(ParkMap.NO_CELL, [], "staff"))
	elif depots > 0 and slow >= 0.1 and Game.research.is_unlocked("bus_depot"):
		var route := st.bus_route.size()
		_add(out, "build:bus_depot", "build", 2 if slow >= 0.2 else 1, slow * 10.0, "Add a bus",
			"%d%% of guests waited for a bus that never came: %d bus%s run round all %d stops in one loop. Another Bus Depot (one more bus) makes every wait shorter." % [
				_pct(slow), st.employed("bus_depot"), "" if st.employed("bus_depot") == 1 else "es", route],
			{}, _show(ParkMap.NO_CELL, _tool("bus_depot")))
	elif depots == 0 and Game.map_cells >= 192 and Game.visitors.size() >= 80 and Game.research.is_unlocked("bus_depot"):
		var far := 0.0
		for k: String in ["far_food", "far_drink", "far_restroom", "far_seat", "few_dinos"]:
			far = maxf(far, float(said.get(k, 0.0)))
		if far >= 0.15:
			_add(out, "build:bus", "build", 1, far * 5.0, "Run a park bus",
				"Guests on foot cover only a few hundred metres a day, and %d%% are missing out because things are too far. A Bus Depot and two or more Bus Stops (each by a path and a road) take them across the park." % _pct(far),
				{}, _show(ParkMap.NO_CELL, _tool("bus_depot")))


## The next park development project worth starting, if none is running.
func _research_advice(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	var r := Game.research
	if not r.project.is_empty():
		return
	var st := Game.staff
	var map := Game.map
	var guests := Game.visitors.size()
	var on_show := Game.species_on_show()
	var best := ""
	var best_s := 0.0
	var best_why := ""
	for id: String in Game.TECH:
		var info: Dictionary = Game.TECH[id]
		if r.unlocked.has(id):
			continue
		var ready := true
		for need: String in info.get("needs", []):
			ready = ready and r.unlocked.has(need)
		if not ready:
			continue
		var s := 0.0
		var why := ""
		match id:
			"medical":
				var missed := float(said.get("no_help", 0.0)) + float(said.get("no_medic", 0.0))
				if missed > 0.0 or guests >= 60:
					s = 3.0
					why = "%d guests in the park and no first aid: a guest taken ill with no help knocks stars off the park%s." % [guests, (" (%d%% of guests already saw it)" % _pct(missed)) if missed > 0.0 else ""]
				elif guests >= 30:
					s = 1.5
					why = "Guests are sometimes taken ill: First Aid Clinics send paramedics to them."
			"sanitation":
				if st.litter_pressure > 0.0 or float(said.get("dirty", 0.0)) >= 0.05:
					s = 3.5
					why = "Litter is building up (%d guests, more than the park copes with uncleaned) and Cleaning Huts need Sanitation." % guests
				elif guests >= 25:
					s = 1.5
					why = "Beyond about %d guests litter builds up without cleaners." % Staff.FREE_GUESTS
			"engineering":
				if map.damaged.size() + map.broken.size() > 0:
					s = 2.5
					why = "%d fence sections need mending and only mechanics (Maintenance Workshop) do it as they break." % (map.damaged.size() + map.broken.size())
				else:
					s = 1.2
					why = "Mechanics, service roads and bridges, and the way to high-security fences and buses."
			"security":
				for d in Game.dinosaurs:
					if not d.dead and d.needs_high_fence():
						s = 4.0
						why = "Your %s breaks ordinary fences: only high-security fence holds it." % d.data["name"]
						break
				if s == 0.0:
					for sp: String in Game.SPECIES:
						if int(Game.SPECIES[sp].get("security", 0)) > 0 and r.can_hatch(sp):
							s = 2.0
							why = "%s can now be hatched, and it needs high-security fences." % Game.SPECIES[sp]["name"]
							break
			"guest_services":
				if guests >= 20:
					s = 2.0 + float(lost.get("Weather", 0.0))
					why = "Souvenir shops earn from excited guests, gardens please passers-by and storm shelters keep them dry."
			"catering":
				if guests >= 60:
					s = 1.3 + float(said.get("far_food", 0.0)) * 3.0
					why = "Restaurants feed, water and rest guests in one stop, and earn well."
			"exhibits":
				if float(lost.get("Dinosaurs", 0.0)) >= 0.5 or on_show.size() < 3:
					s = 1.6
					why = "A fossil museum thrills guests even where few dinosaurs are, and a viewing tower sees across a whole enclosure."
			"transit":
				if Game.map_cells >= 192 and guests >= 60:
					var far := 0.0
					for k: String in ["far_food", "far_drink", "far_restroom", "far_seat", "few_dinos"]:
						far = maxf(far, float(said.get(k, 0.0)))
					s = 1.5 + far * 4.0
					why = "Guests walk only a few hundred metres a day, so a park this big needs a bus to get them to its far side."
			"hospitality":
				if guests >= 120:
					s = 1.2
					why = "A resort hotel: happy guests stay the night and spend well."
			"air_rescue":
				if r.unlocked.has("medical") and Game.map_cells >= 256 and guests >= 120:
					s = 1.2 + float(said.get("no_help", 0.0)) * 20.0
					why = "An air ambulance reaches any guest in moments and darts loose dinosaurs from the air."
			_:
				if guests >= 100:
					s = 0.8
					why = String(info["desc"])
		var cost := int(info["cost"])
		if s > best_s and Game.money >= cost * 2:
			best_s = s
			best = id
			best_why = why
	if best == "" or best_s < 1.0:
		return
	var info: Dictionary = Game.TECH[best]
	_add(out, "research:" + best, "research", 2 if best_s >= 3.0 else 1, best_s,
		"Develop %s" % info["name"],
		"%s It costs %s, takes about %d park hours and unlocks %s." % [best_why, _money_text(int(info["cost"])), roundi(float(info["days"]) * 16.0), ", ".join(Game.tech_unlock_names(best))],
		{"do": "research", "id": best, "label": "Start (%s)" % _money_text(int(info["cost"]))}, _show(ParkMap.NO_CELL, [], "research"))


## New dinosaurs: hatchlings to release, eggs to start, expeditions to send,
## and guests who hardly see any.
func _dino_supply(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	var r := Game.research
	var on_show := Game.species_on_show()
	var species := on_show.size()
	var goal := ""
	for o in Game.OBJECTIVES:
		if not Game.events.objective_done(o["id"]) and String(o["id"]).begins_with("species"):
			goal = " (and the \"%s\" objective, worth %s)" % [o["text"], _money_text(int(o["reward"]))]
			break
	for sp: String in Game.SPECIES:
		var waiting := r.ready_count(sp)
		if waiting > 0:
			_add(out, "release:" + sp, "dino", 2, 5.0, "Release the %s hatchling%s" % [Game.SPECIES[sp]["name"], "" if waiting == 1 else "s"],
				"%d %s hatchling%s waiting in the hatchery. Guests come for dinosaurs: right-click inside a suitable enclosure to release %s." % [waiting, Game.SPECIES[sp]["name"], " is" if waiting == 1 else "s are", "it" if waiting == 1 else "them"],
				{}, {"tool": ["dino", sp]})
	if r.fossils_waiting() > 0 and Game.count_buildings("lab") == 0:
		_add(out, "build:lab", "build", 2, 4.0, "Build a Fossil Lab",
			"%d fossils are waiting and no lab is extracting their DNA." % r.fossils_waiting(), {}, _show(ParkMap.NO_CELL, _tool("fossil_lab")))
	# The species most worth hatching: new to the park first, then the biggest draw.
	var hatcheries := Game.count_buildings("hatchery")
	var pick := ""
	var pick_s := 0.0
	for sp: String in Game.SPECIES:
		if not r.can_hatch(sp):
			continue
		var info: Dictionary = Game.SPECIES[sp]
		var have := 0
		for d in Game.dinosaurs:
			if not d.dead and d.species == sp:
				have += 1
		var social: Vector2i = info["social"]
		var s := 0.0
		if have == 0:
			s = 3.0 + float(info["wow"])
		elif have < social.x:
			s = 2.0 + float(info["wow"]) * 0.5
		if s > pick_s and Game.money >= int(info["cost"]) * 2 + 5000:
			pick_s = s
			pick = sp
	if pick != "":
		var info: Dictionary = Game.SPECIES[pick]
		var new_sp: bool = not on_show.has(pick)
		var why := ("A new species: guests are thrilled most by animals they haven't seen, and each species they see raises how excited they can get%s." % goal) if new_sp else ("A %s wants company: it is happier with at least %d of its kind." % [info["name"], (info["social"] as Vector2i).x])
		if hatcheries == 0:
			_add(out, "build:hatchery", "build", 1, pick_s, "Build a Hatchery",
				"%s can be hatched. %s" % [info["name"], why], {}, _show(ParkMap.NO_CELL, _tool("hatchery")))
		elif r.hatch_problem(pick) == "":
			_add(out, "hatch:" + pick, "hatch", 2 if new_sp and species < 3 else 1, pick_s, "Hatch a %s" % info["name"],
				"%s An egg costs %s and hatches in about %d park hours; make sure an enclosure is ready for it%s." % [why, _money_text(int(info["cost"])), roundi(Game.INCUBATION / Game.DAY_LENGTH * 16.0),
					" (high-security fence)" if int(info.get("security", 0)) > 0 else ""],
				{"do": "hatch", "species": pick, "label": "Hatch (%s)" % _money_text(int(info["cost"]))}, _show(ParkMap.NO_CELL, [], "research"))
	# An expedition for a species not yet on show.
	if r.expeditions.is_empty() and pick == "":
		var site := ""
		var site_s := 0.0
		var site_for := ""
		for key: String in Game.DIG_SITES:
			var info: Dictionary = Game.DIG_SITES[key]
			var weights: Dictionary = info["species"]
			var total := 0.0
			var s := 0.0
			var best_sp := ""
			var best_w := 0.0
			for sp: String in weights:
				total += float(weights[sp])
				if float(r.genome[sp]) >= 1.0:
					continue
				var w := float(weights[sp]) * float(Game.SPECIES[sp]["wow"]) * (1.0 if on_show.has(sp) else 2.0)
				s += w
				if w > best_w:
					best_w = w
					best_sp = sp
			s /= maxf(1.0, total)
			if s > site_s and Game.money >= int(info["cost"]) * 3:
				site_s = s
				site = key
				site_for = best_sp
		if site != "" and site_s >= 0.5:
			var info: Dictionary = Game.DIG_SITES[site]
			var sp_name := String(Game.SPECIES[site_for]["name"])
			var labs := Game.count_buildings("lab")
			_add(out, "dig:" + site, "dig", 2 if species < 3 else 1, site_s,
				"Send a dig team to %s" % info["name"],
				"Best for %s (genome %d%%%s)%s. It costs %s and takes about %d park hours%s." % [
					sp_name, _pct(float(r.genome[site_for])), ", not yet in the park" if not on_show.has(site_for) else "",
					goal if not on_show.has(site_for) else "", _money_text(int(info["cost"])), roundi(float(info["days"]) * 16.0),
					"; you will need a Fossil Lab to extract the DNA" if labs == 0 else ""],
				{"do": "dig", "site": site, "label": "Send (%s)" % _money_text(int(info["cost"]))}, _show(ParkMap.NO_CELL, [], "research"))
	# Guests who leave having hardly seen a dinosaur.
	var few := float(said.get("few_dinos", 0.0))
	if few >= 0.15 and species >= 1:
		_add(out, "few_dinos", "build", 2 if few >= 0.25 else 1, few * 10.0, "Bring the dinosaurs closer to the guests",
			"%d%% of guests left having hardly seen a dinosaur (%.1f stars lost on Dinosaurs). Guests are thrilled only within about 40 m of an animal: run paths along the enclosure fences, with Viewing Platforms beside them, near the entrance where every guest walks." % [
				_pct(few), float(lost.get("Dinosaurs", 0.0))],
			{}, _show(Game.map.entrance_cell, _tool("viewing_platform")))


## Crowding, storms with nowhere dry, tour queues.
func _comfort_and_crowds(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	if float(lost.get("Crowding", 0.0)) >= 0.1:
		var c := _busiest_cell()
		_add(out, "crowding", "build", 1, float(lost["Crowding"]) * 5.0, "Ease the crowds here",
			"Crowding costs %.1f stars: the busiest paths have %d guests in a 32 m square. Widen them, and spread attractions so guests have somewhere else to go." % [float(lost["Crowding"]), ParkSim.crowd_at(Game.map.cell_center(c))],
			{}, _show(c, ["path", ""]))
	if float(lost.get("Weather", 0.0)) >= 0.1 and Game.research.is_unlocked("shelter"):
		var spot := _worst_block(func(b: Building) -> bool: return b.data.get("kind", "") in ["shelter", "resort"] or String(b.data.get("serves", "")) == "meal", 20.0)
		if not spot.is_empty():
			_add(out, "shelter", "build", 1, float(lost["Weather"]) * 5.0, "Build a Storm Shelter here",
				"%d%% of guests got soaked in a storm (%.1f stars lost). Guests within about 20 m of a Storm Shelter, Restaurant or Resort stay dry; these paths have none." % [_pct(float(said.get("storm", 0.0))), float(lost["Weather"])],
				{}, _show(Vector2i(spot["cell"]), _tool("shelter")))
	if float(said.get("queue", 0.0)) >= 0.08:
		var worst: Building = null
		for b in Game.buildings:
			if b.data.get("kind", "") == "tour" and (worst == null or b.queue.size() > worst.queue.size()):
				worst = b
		if worst != null:
			_add(out, "queue", "build", 1, float(said["queue"]) * 5.0, "Add a second safari tour",
				"%d%% of guests found the tour queue too long (%d waiting at the %s now). Another Safari Tour Station on the track takes more guests round." % [
					_pct(float(said["queue"])), worst.queue.size(), worst.display_name()],
				{}, _show(worst.origin, _tool("tour_station")))


# --- Where guests are --------------------------------------------------------------

## Counts the path cells in each crowd block and picks one near its middle.
func _refresh_blocks() -> void:
	var map := Game.map
	if _blocks_version == map.graph_version and not _block_paths.is_empty():
		return
	_blocks_version = map.graph_version
	var b := ParkSim.CROWD_BLOCK
	var side := ceili(float(map.n) / b)
	_block_paths.resize(side * side)
	_block_paths.fill(0)
	_block_cell.resize(side * side)
	_block_cell.fill(-1)
	var best_d := PackedInt32Array()
	best_d.resize(side * side)
	best_d.fill(1 << 30)
	var g := map.visitor_graph
	for z in map.n:
		var row := z * map.n
		var bz := z / b
		var mz := bz * b + b / 2
		for x in map.n:
			if map.path[row + x] != 1:
				continue
			var k := bz * side + x / b
			_block_paths[k] += 1
			var mx := (x / b) * b + b / 2
			var d := (x - mx) * (x - mx) + (z - mz) * (z - mz)
			if d < best_d[k] and g.has_point(row + x):
				best_d[k] = d
				_block_cell[k] = row + x


## The block with the most guests (and path) further than `reach` metres
## from every building `ok` accepts: {"cell", "guests", "dist"}, or {}.
func _worst_block(ok: Callable, reach: float) -> Dictionary:
	var map := Game.map
	var spots: Array[Vector3] = []
	for b in Game.buildings:
		if ok.call(b):
			spots.append(b.center())
	var side := ceili(float(map.n) / ParkSim.CROWD_BLOCK)
	var counted := ParkSim.crowd_side == side
	var best := {}
	var best_w := 0.0
	for k in _block_cell.size():
		if _block_cell[k] < 0:
			continue
		var p := map.cell_center(map.cell_of(_block_cell[k]))
		var d := INF
		for s in spots:
			d = minf(d, Vector2(s.x - p.x, s.z - p.z).length())
		if d <= reach:
			continue
		var guests := ParkSim.crowd[k] if counted else 0
		var w := guests + _block_paths[k] * 0.02
		if w > best_w:
			best_w = w
			best = {"cell": map.cell_of(_block_cell[k]), "guests": guests, "dist": d if d < INF else 99999.0}
	return best


## A path cell in the busiest block (else the entrance).
func _busiest_cell() -> Vector2i:
	var map := Game.map
	var side := ceili(float(map.n) / ParkSim.CROWD_BLOCK)
	var best := -1
	var best_w := -1.0
	for k in _block_cell.size():
		if _block_cell[k] < 0:
			continue
		var w := (ParkSim.crowd[k] if ParkSim.crowd_side == side else 0) + _block_paths[k] * 0.02
		if w > best_w:
			best_w = w
			best = k
	return map.cell_of(_block_cell[best]) if best >= 0 else map.entrance_cell


## The nearest cell guests can walk on within `radius` of `c`, or NO_CELL.
static func path_near(c: Vector2i, radius: int) -> Vector2i:
	var map := Game.map
	var g := map.visitor_graph
	for r in radius + 1:
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var o := c + Vector2i(dx, dz)
				if map.in_bounds(o) and g.has_point(map.idx_v(o)):
					return o
	return ParkMap.NO_CELL
