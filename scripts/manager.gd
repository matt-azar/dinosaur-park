class_name Manager
extends Advisor
## The park manager and chief adviser (`Game.manager`), Dave: with the park
## from its first day, he goes over it every few park hours and advises the
## player (see Advisor for how advice is kept and posted). Before the park is
## open he says how to get it going, a step at a time (`_startup`): the Park
## Headquarters (his office, free), an exhibit with a dinosaur, then the
## entrance. It
## reads only what the player could find out: money and the finance history,
## prices, guest feedback (in full, as if from guest services), crowds,
## litter, grass, staff numbers, fences, dinosaurs, park development and
## objectives. Dinosaur research (digs, studies, hatching) is the head
## paleontologist's (`Paleontologist`).

## Typed questions ("Ask Dave" in the Manager window) are answered by `dave`
## (scripts/dave.gd) from the same state; `asked` keeps the last few answers
## for the window, and a save keeps them too.

## Days a piece of advice stays quiet after its one-click action was applied, by kind.
const SETTLE := {"fee": 1.5, "price": 1.0, "staff": 0.5, "research": 0.25,
	"fence": 0.25, "repair": 0.25, "dino": 0.1, "contract": 0.25, "park": 0.02, "market": 1.0}
## Guests in need within this many meters of a place to see to it are on their way.
const NEAR_M := 90.0
## Guest feedback needed before judging from it.
const MIN_FEEDBACK := 10
## The park manager.
const NAME := "Dave"
## Answers kept for the Manager window.
const ASKED_KEPT := 3
## An Employee Lodge that pays for itself in this many days or fewer is
## important advice (the transport it saves, Staff.COMMUTE_COST).
const LODGE_PAYBACK := 10
## The amenity for each kind of need: thoughts about it, and what to build.
const NEEDS := {
	"hunger": {"far": "far_food", "none": "no_food", "build": "food_stand", "what": "food"},
	"thirst": {"far": "far_drink", "none": "no_drink", "build": "drinks_stand", "what": "drinks"},
	"bladder": {"far": "far_restroom", "none": "no_restroom", "build": "restroom", "what": "restrooms"},
	"rest": {"far": "far_seat", "none": "no_seat", "build": "picnic_area", "what": "somewhere to sit"},
}

var dave := Dave.new()
var asked: Array[Dictionary] = []   # Dave.answer() results, newest last

var _peak := 0                 # most guests at once seen today (since the manager started)
var _peak_before := 0          # and yesterday
var _peak_day := -1
var _watched := 0.0            # game-seconds at work this session (a full day before judging yesterday's profit)
var _takings := {}             # building type -> [takings, park day, price] when last noted
var _blocks_version := -1
var _block_paths := PackedInt32Array()   # path cells per ParkSim crowd block
var _block_cell := PackedInt32Array()    # a path cell (index) near each block's middle, or -1


func _tick(dt: float) -> void:
	if _peak_day != Game.day:
		_peak_before = _peak if _peak_day >= 0 else 0
		_peak = 0
		_peak_day = Game.day
	_peak = maxi(_peak, Game.visitors.size())
	_watched += dt


## Answers a typed question (see Dave) and keeps it for the Manager window.
func ask(text: String, here := Vector3.INF) -> Dictionary:
	var a := dave.answer(text, asked, here)
	asked.append(a)
	while asked.size() > ASKED_KEPT:
		asked.pop_front()
	changed.emit()
	return a


func ensure_name() -> String:
	if person_name == "":
		person_name = NAME
	return person_name


func role() -> String:
	return "Park Manager"


## A park being set up gets the welcome dialog instead (Hud.show_welcome).
func welcome() -> String:
	if not Advisor.park_open():
		return ""
	return "I'm %s, your park manager and chief adviser. I go over the park every hour and a half and tell you what I'd change (Manager window, %s), and you can ask me anything there." % [person_name, Keys.short("advice")]


func window_kind() -> String:
	return "manager"


func icon() -> String:
	return "manager"


func settle_days(kind: String) -> float:
	return float(SETTLE.get(kind, 0.5))


# --- Saving ------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var out := super.to_dict()
	var rows: Array = []
	for a in asked:
		if a is Dictionary:
			rows.append(_pack_answer(a))
	if not rows.is_empty():
		out["asked"] = rows
	return out


func from_dict(d: Dictionary) -> void:
	super.from_dict(d)
	asked = []
	var rows: Array = d.get("asked", [])
	# Newest last, and the window keeps only the last few.
	var start := maxi(0, rows.size() - ASKED_KEPT)
	for i in range(start, rows.size()):
		if typeof(rows[i]) != TYPE_DICTIONARY:
			continue
		asked.append(_unpack_answer(rows[i]))


## A save cannot hold a Vector2i, so a "Show me" cell is two numbers.
func _pack_answer(a: Dictionary) -> Dictionary:
	var out := a.duplicate()
	var show: Variant = out.get("show", {})
	if show is Dictionary:
		out["show"] = _pack_show(show)
	return out


func _pack_show(show: Dictionary) -> Dictionary:
	var out := {}
	for k in show:
		var v: Variant = show[k]
		if v is Vector2i:
			var cell: Vector2i = v
			out[k] = [cell.x, cell.y]
		else:
			out[k] = v
	return out


func _unpack_answer(a: Dictionary) -> Dictionary:
	var out := a.duplicate()
	var show: Variant = out.get("show", {})
	out["show"] = _unpack_show(show) if show is Dictionary else {}
	return out


func _unpack_show(show: Dictionary) -> Dictionary:
	var out := {}
	for k in show:
		var v: Variant = show[k]
		if _is_cell(v):
			var pair: Array = v
			out[k] = Vector2i(int(pair[0]), int(pair[1]))
		else:
			out[k] = v
	return out


## A saved cell is two numbers. A tool is strings, so it stays an array.
func _is_cell(v: Variant) -> bool:
	if not v is Array or (v as Array).size() != 2:
		return false
	var pair: Array = v
	return _number(pair[0]) and _number(pair[1])


func _number(v: Variant) -> bool:
	var t := typeof(v)
	return t == TYPE_INT or t == TYPE_FLOAT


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
			if a.has("items"):
				# A shop's items (ShopItems), each to the price given.
				var items: Dictionary = a["items"]
				for k: String in items:
					Game.set_type_price(k, int(items[k]))
					_takings.erase(k)
				Game.post("%s prices set to fair." % Game.BUILDINGS[t]["name"], "good")
				return true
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
			Game.post("%s: %d employed (was %d). Wages now $%s a day in all." % [Staff.role_name(k), now, before, Hud.thousands(st.payroll())], "good")
			return now != before
		"upgrade":
			var d := _dino(int(a["dino"]))
			if d == null:
				return false
			var reg := d.exhibit_region()
			return FencePart.upgrade(Game.map.region_fence(reg))
		"repair":
			return _repair_fences()
		"contract":
			var broken: Array[Building] = []
			for b in Game.buildings:
				if b.broken:
					broken.append(b)
			return Jobs.contract(broken)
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
		"clear":
			var cleared := 0
			for c: Vector2i in a["cells"]:
				if Game.map.tree[Game.map.idx_v(c)] == ParkMap.TREE:
					Game.map.remove_tree(c)
					cleared += 1
			if cleared > 0:
				Game.post("Landscapers cleared %d tree%s from in front of the %s." % [cleared, "" if cleared == 1 else "s", String(a["exhibit"])], "good", true)
			return cleared > 0
		"close":
			Game.set_closed(true)
			return true
		"open":
			Game.set_closed(false)
			return true
		"campaign":
			return Game.marketing.start_campaign(String(a["audience"]), int(a["days"]))
		"launch":
			return Game.marketing.announce(String(a["kind"]), String(a["key"]))
		"mascot":
			return Game.marketing.set_mascot(String(a["species"]))
		"treat":
			var d := _dino(int(a["dino"]))
			if d == null or not st.request_treat(d):
				return false
			Game.post("A ranger has been sent to treat %s." % d.display_name, "info", true)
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
	var mended := map.damaged.size()
	Jobs.patch(map.damaged.keys())
	if cost.y > 0:
		Game.spend(cost.y, "Construction")
	var rebuilt := 0
	for e: Vector3i in map.broken.keys():
		if map.repair_fence(e):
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
	return Vector2i(Jobs.patch_cost(map.damaged.size()), rebuild)


func _dino(number: int) -> Dinosaur:
	for d in Game.dinosaurs:
		if d.number == number and not d.dead:
			return d
	return null


# --- Survey: what the manager would advise now ---------------------------------------

func survey() -> Array[Dictionary]:
	return Advisor.run_steps(survey_steps())


## The survey as its checks in order, run one a tick by a review on the tick
## (Advisor.sim_tick), so a review no longer takes one long frame (about 25 ms
## on the showcase with 1,000 guests, 2026-12-13). An exhibit's trees in the
## way (`Exhibit.blockers`, about 10 ms for a herd of eleven) are themselves
## looked for in parts, a tick each. The first check reads the guests'
## feedback for the ones after it.
func survey_steps() -> Array[Callable]:
	if Game.map == null or Game.staff == null or Game.research == null:
		return []
	if not Advisor.park_open():
		# Not open yet: how to get there, and the animals' welfare meanwhile.
		return [_startup, _safety, _dino_care]
	var ctx := {"said": {}, "lost": {}, "hidden": {}}
	var steps: Array[Callable] = [
		func(out: Array[Dictionary]) -> void: _survey_start(out, ctx),
		_safety,
		func(_out: Array[Dictionary]) -> void: ctx["hidden"] = _hidden_worst(),
	]
	# Each exhibit's trees in the way are a check of their own, in parts
	# (Exhibit.blockers_job / _step / _done), a tick each.
	var regions := {}
	for d in Game.dinosaurs:
		if not d.dead:
			regions[d.exhibit_region()] = true
	for r: int in regions:
		var job := {}
		steps.append(func(out: Array[Dictionary]) -> bool:
			var worst: Dictionary = ctx["hidden"]
			if not worst.has(r) or not is_instance_valid(worst[r]):
				return false
			if job.is_empty():
				job.merge(Exhibit.blockers_job(r))
				return true
			if Exhibit.blockers_step(job):
				return true
			_hidden_advice(out, r, worst[r], Exhibit.blockers_done(job))
			return false)
	steps.append(func(out: Array[Dictionary]) -> void:
		var worst: Dictionary = ctx["hidden"]
		for r: int in worst:
			if not regions.has(r) and is_instance_valid(worst[r]):
				_hidden_advice(out, r, worst[r], Exhibit.blockers(r)))
	steps.append_array([
		_dino_care, _money,
		func(out: Array[Dictionary]) -> void: _prices(out, ctx["said"]),
		_losing,
		func(out: Array[Dictionary]) -> void: _fee(out, ctx["said"]),
		func(out: Array[Dictionary]) -> void: _staffing(out, ctx["said"], ctx["lost"]),
		func(out: Array[Dictionary]) -> void: _amenities(out, ctx["said"]),
		func(out: Array[Dictionary]) -> void: _medical(out, ctx["said"]),
		func(out: Array[Dictionary]) -> void: _scenery(out, ctx["said"], ctx["lost"]),
		_play, _marketing,
		func(out: Array[Dictionary]) -> void: _buses(out, ctx["said"]),
		func(out: Array[Dictionary]) -> void: _research_advice(out, ctx["said"], ctx["lost"]),
		func(out: Array[Dictionary]) -> void: _dino_supply(out, ctx["said"], ctx["lost"]),
		func(out: Array[Dictionary]) -> void: _comfort_and_crowds(out, ctx["said"], ctx["lost"]),
	])
	return steps


## The survey's first check: the headquarters and the first path, and what the
## guests say (`ctx` "said": thought -> share, "lost": part -> stars lost).
func _survey_start(out: Array[Dictionary], ctx: Dictionary) -> void:
	_refresh_blocks()
	if Game.count_buildings("hq") == 0:
		_add(out, "build:hq", "build", 1, 2.0, "Build the Park Headquarters",
			"I have no office in the park. The investors pay for the Park Headquarters, so it costs you nothing to build (%s a day to run, and my salary)." % _money_text(int(Game.BUILDINGS["park_hq"]["upkeep"])),
			{}, _show(ParkMap.NO_CELL, _tool("park_hq")))
	if Game.map.visitor_graph.get_point_count() <= 1:
		_add(out, "start:path", "build", 2, 9.0, "Lay a path from the gate",
			"The park is open, but guests only walk on paths. Lay a path from the Welcome Center's gate to the dinosaurs, along the enclosure fence, and put a Viewing Platform beside it.",
			{}, _show(Game.map.entrance_cell, ["path", ""]))
	var fb := Game.feedback_summary()
	var said: Dictionary = ctx["said"]
	if int(fb["count"]) >= MIN_FEEDBACK:
		for t: Array in fb["thoughts"]:
			said[t[0]] = float(t[1])
	var lost: Dictionary = ctx["lost"]   # part -> stars lost against its best
	if int(fb["count"]) >= MIN_FEEDBACK:
		var parts: Dictionary = fb["parts"]
		lost["Dinosaurs"] = (Game.DINO_HAPPINESS - float(parts["Dinosaurs"])) * 5.0
		lost["Amenities"] = (Game.AMENITY_HAPPINESS - float(parts["Amenities"])) * 5.0
		lost["Value"] = (Game.VALUE_HAPPINESS - float(parts["Value"])) * 5.0
		for p: String in ["Safety", "Weather", "Crowding", "Cleanliness", "Scenery"]:
			lost[p] = -float(parts.get(p, 0.0)) * 5.0


## Before the park is open: the next step toward opening it, one at a time.
## The investors have paid for the bare essentials (the Park Headquarters and
## the entrance are free), but the entrance can't be built until there is a
## headquarters and a dinosaur in an exhibit (BuildTool.opening_problem).
func _startup(out: Array[Dictionary]) -> void:
	var map := Game.map
	var r := Game.research
	if Game.count_buildings("hq") == 0:
		_add(out, "start:hq", "build", 2, 9.0, "Build the Park Headquarters",
			"First we need an office. The investors have paid for the bare essentials, so the Park Headquarters costs you nothing, and neither will the Park Entrance. Put it on level ground near where you mean guests to come in.",
			{}, _show(ParkMap.NO_CELL, _tool("park_hq")))
		return
	if BuildTool.exhibit_dinosaurs() > 0:
		_add(out, "start:entrance", "build", 2, 9.0, "Open the park: build the Park Entrance",
			"We have an office and a dinosaur to show, so the investors will let us open. The Park Entrance is free. Guests arrive at its gate, so put it where a path can run from the gate to the enclosure.",
			{}, _show(ParkMap.NO_CELL, ["entrance", ""]))
		return
	var exhibits := 0
	map.ensure_regions()
	for reg: int in map.region_cells:
		# Fenced by the player: land cut off by lakes alone is not an enclosure yet.
		if map.is_exhibit(reg) and not map.region_fence(reg).is_empty():
			exhibits += 1
	if exhibits == 0:
		_add(out, "start:fence", "build", 2, 9.0, "Fence the first enclosure",
			"The investors won't let us open the gates with nothing to see: we need a dinosaur in an exhibit first. Drag a closed loop of fence, about 40 m a side for a small herd. Dig a pond inside it (Terrain, Dig Pond) and add a Herbivore Feeder (Operations): they need water and food.",
			{}, _show(ParkMap.NO_CELL, ["fence", ""]))
		return
	if Game.alive_dinosaurs() > 0:
		_add(out, "start:loose", "build", 2, 9.0, "Get a dinosaur into the enclosure",
			"We have dinosaurs, but none of them is inside a closed fence, so there is nothing safe to show guests. Close the fence around them, or select one and move it into the enclosure.",
			{}, _show(ParkMap.NO_CELL, ["fence", ""]))
		return
	var sp := "edmontosaurus"
	var name := String(Game.SPECIES[sp]["name"])
	if not r.hatchlings.is_empty():
		return   # Paula says to release them
	if not r.eggs.is_empty():
		_add(out, "start:egg", "build", 1, 9.0, "The first egg is incubating",
			"While we wait for it to hatch, see that the enclosure has a pond and a feeder. When %s says the hatchling is ready, release it inside the fence and we can open." % Game.paleo.ensure_name(),
			{}, _show(ParkMap.NO_CELL, [], "dinos"))
		return
	if Game.count_buildings("hatchery") == 0:
		_add(out, "start:hatchery", "build", 2, 9.0, "Build a Hatchery",
			"Now a dinosaur for the enclosure. %s, our head paleontologist, already has the complete %s genome, but she needs a Hatchery (Operations, %s) for the egg." % [Game.paleo.ensure_name(), name, _money_text(int(Game.BUILDINGS["hatchery"]["cost"]))],
			{}, _show(ParkMap.NO_CELL, _tool("hatchery")))
		return
	_add(out, "start:hatch", "build", 2, 9.0, "Have %s hatch the first dinosaur" % Game.paleo.ensure_name(),
		"The Hatchery is ready. %s can start an %s egg now (%s): it is in the Dinosaurs window." % [Game.paleo.ensure_name(), name, _money_text(int(Game.SPECIES[sp]["cost"]))],
		{}, _show(ParkMap.NO_CELL, [], "dinos"))


## "a Food Stand", "Restrooms".
static func _a(name: String) -> String:
	return name if name.ends_with("s") else "a " + name


## Loose and sick dinosaurs, fences too weak for what they hold, broken fences.
func _safety(out: Array[Dictionary]) -> void:
	var st := Game.staff
	var map := Game.map
	var rangers := st.ranger_count()
	var heli_busy := {}
	for h in Game.medical.helis if Game.medical != null else []:
		if not h.is_free() and h.task.has("target"):
			heli_busy[h.task["target"]] = true
	_closing(out)
	for d in Game.dinosaurs:
		if d.dead or d.carried:
			continue
		if d.loose and d.state == Dinosaur.State.SLEEP and rangers > 0 and d.home_cell != ParkMap.NO_CELL and st.ranger_for(d) != null and not st.ranger_reaches(d.home_cell):
			_gate_advice(out, d, d.home_cell, "%s is darted, but the rangers can't drive it home." % d.display_name)
			continue
		if d.loose and d.state != Dinosaur.State.SLEEP:
			if st.ranger_for(d) != null or heli_busy.has(d):
				continue
			var what := "%s is loose among the guests%s." % [d.display_name, " and it is a carnivore" if d.is_carnivore() else ""]
			if rangers > 0:
				_add(out, "loose:%d" % d.number, "dino", 3, 10.0 if d.is_carnivore() else 8.0, "Tranquilize %s" % d.display_name,
					what + " Send a ranger to dart it now, ahead of other jobs. It can then be moved home.",
					{"do": "tranq", "dino": d.number, "label": "Send a ranger"}, _show(d.cell()))
			elif st.capacity("ranger") == 0:
				_add(out, "loose:%d" % d.number, "dino", 3, 9.0, "Build a Ranger Station",
					what + " You have no rangers to catch it: a Ranger Station's jeeps dart loose animals and bring them home.", {}, _show(d.cell(), _tool("ranger_station")))
		elif d.sick and not d.loose:
			if st.ranger_for(d) != null:
				continue
			if rangers > 0 and not st.ranger_reaches(d.cell()):
				_gate_advice(out, d, d.cell(), "%s is sick, and the rangers can't drive in to treat it." % d.display_name)
			elif rangers > 0:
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
		var r := d.exhibit_region()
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
			"%d fence section%s damaged and %d destroyed, and you have no mechanics to mend them. Patching and rebuilding them now costs %s. A Maintenance Workshop would do it as they break." % [damaged, " is" if damaged == 1 else "s are", destroyed, _money_text(cost.x + cost.y)],
			{"do": "repair", "label": "Repair (%s)" % _money_text(cost.x + cost.y)}, _show(where, _tool("maintenance")))
	var broken_b: Array[Building] = []
	for b in Game.buildings:
		if b.broken:
			broken_b.append(b)
	if not broken_b.is_empty() and st.count("maintenance") == 0 and st.capacity("maintenance") == 0:
		var cost := broken_b.size() * Game.CONTRACTOR_COST
		_add(out, "contract", "contract", 2, 4.0, "Fix the broken-down buildings",
			"%d building%s broken down (the %s first), and guests who wanted %s go without. Contractors can fix %s now for %s. A Maintenance Workshop's mechanics do it cheaper." % [
				broken_b.size(), " is" if broken_b.size() == 1 else "s are", broken_b[0].display_name(), "it" if broken_b.size() == 1 else "them",
				"it" if broken_b.size() == 1 else "them", _money_text(cost)],
			{"do": "contract", "label": "Call contractors (%s)" % _money_text(cost)}, _show(broken_b[0].origin, _tool("maintenance")))


## Closing the park while a dangerous animal is among the guests, and opening
## it again once every animal is back behind a fence.
func _closing(out: Array[Dictionary]) -> void:
	if not Advisor.park_open():
		return
	var danger: Dinosaur = null
	var any_loose := false
	for d in Game.dinosaurs:
		if d.dead or d.carried or not d.loose or d.state == Dinosaur.State.SLEEP:
			continue
		any_loose = true
		if (d.is_carnivore() or d.needs_high_fence()) and (danger == null or float(d.data["wow"]) > float(danger.data["wow"])):
			danger = d
	if not Game.closed and danger != null and Game.day_visitors() > 0:
		_add(out, "close:park", "park", 3, 9.5, "Close the park",
			"%s is loose with %d guests in the park. Close it: nobody else is let in and the day guests make for the gate, out of harm's way. It costs the rest of today's tickets, and those sent home early think a little less of the park." % [danger.display_name, Game.day_visitors()],
			{"do": "close", "label": "Close the park"}, _show(danger.cell(), [], "park"))
	elif Game.closed and not any_loose and not (Game.plot != null and Game.plot.shut()):
		_add(out, "open:park", "park", 2, 9.0, "Reopen the park",
			"The park is closed and every animal is behind a fence. Each hour closed is tickets not sold.",
			{"do": "open", "label": "Reopen the park"}, _show(ParkMap.NO_CELL, [], "park"))


## An exhibit rangers can't drive into (Matt, 2026-12-13: "If an exhibit has
## no gate then rangers can't access them via ground vehicle"): put a gate in
## its fence. `why` says what is waiting on it.
func _gate_advice(out: Array[Dictionary], d: Dinosaur, at: Vector2i, why: String) -> void:
	var map := Game.map
	var exhibit := map.exhibit_name(map.region_of(at))
	_add(out, "gate:%d" % d.number, "fence", 2, 6.0, "Put a gate in the %s" % exhibit,
		why + " The %s has no gate. Rangers drive in only through a gate, or where tour track or a road crosses the fence." % exhibit,
		{}, _show(at, ["gate", ""]))


func _first_number(ds: Array[Dinosaur]) -> int:
	var best := 1 << 30
	for d in ds:
		best = mini(best, d.number)
	return best


## Below this mark an exhibit gets advice (a suggestion from 6 up, posted below it).
const EXHIBIT_ADVICE := 7.5
## An animal whose looks were clear less often than this is "rarely seen".
const HIDDEN_SEEN := 0.55
var _hidden_in := {}   # exhibit regions with hidden-animal advice this survey


## Animals the guests can hardly see (Dinosaur.seen_share): one piece of
## advice per exhibit, about the most hidden of them, with the trees that are
## in the way of the most looks (Exhibit.blockers) to clear in one click. Not
## tied to the exhibit's mark, so it speaks up in a good park too. In two
## parts (survey_steps): the hardest to see dinosaur of each such exhibit
## (region -> Dinosaur, noted in `_hidden_in`), then an exhibit a check.
func _hidden_worst() -> Dictionary:
	_hidden_in.clear()
	var worst := {}   # region -> Dinosaur
	if not Advisor.park_open():
		return worst
	var map := Game.map
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.loose:
			continue
		var seen := d.seen_share()
		# A holding pen is meant to be out of sight (Exhibit.on_display).
		if seen < 0.0 or seen >= HIDDEN_SEEN or d.pen_hidden:
			continue
		var r := d.exhibit_region()
		if not map.is_exhibit(r):
			continue
		if not worst.has(r) or seen < (worst[r] as Dinosaur).seen_share():
			worst[r] = d
	for r: int in worst:
		_hidden_in[r] = true
	return worst


## The advice for one exhibit of `_hidden_worst`: the trees in the way
## (`trees`, from `Exhibit.blockers`), or a tower if it is not the trees.
func _hidden_advice(out: Array[Dictionary], r: int, d: Dinosaur, trees: Array[Vector2i]) -> void:
	var map := Game.map
	var exhibit := map.exhibit_name(r)
	var pct := _pct(d.seen_share())
	if trees.is_empty():
		_add(out, "hidden:%d" % d.number, "dino", 1, 3.0 + (HIDDEN_SEEN - d.seen_share()) * 5.0, "Guests can hardly see %s" % d.display_name,
			"Only %d%% of the time guests look at it do they see it clearly, and it is not the trees: the ground is in the way, or no path comes near where it spends its time. Run a path along the fence there, or build a Viewing Tower, which sees over the ground and the treetops." % pct,
			{}, _show(d.cell(), _tool("viewing_tower"), "", "viewing"))
		return
	_add(out, "hidden:%d" % d.number, "dino", 1, 3.0 + (HIDDEN_SEEN - d.seen_share()) * 5.0, "Guests can hardly see %s" % d.display_name,
		"Only %d%% of the time guests look at it do they see it clearly. %s between the paths and where it spends its time %s the most looks. Clearing %s leaves the animals in the %s the cover they want. Or build a Viewing Tower, which sees over the treetops." % [
			pct, "One tree" if trees.size() == 1 else "%d trees" % trees.size(), "blocks" if trees.size() == 1 else "block", "it" if trees.size() == 1 else "them", exhibit],
		{"do": "clear", "cells": trees, "exhibit": exhibit, "label": "Clear %d tree%s (free)" % [trees.size(), "" if trees.size() == 1 else "s"]},
		_show(trees[0], [], "", "viewing"))


## Food, water and comfort, one piece of advice per exhibit and problem.
func _dino_care(out: Array[Dictionary]) -> void:
	var map := Game.map
	var done := {}
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.loose:
			continue
		var r := d.exhibit_region()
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
						"" if d.is_carnivore() else " (herbivores browse trees, but not enough)"],
					{}, _show(d.cell(), _tool(type)))
		# Feeders that cannot keep up: each lets out so many animals a day and no more.
		if d.is_carnivore() and not done.has("goats:%d" % r):
			done["goats:%d" % r] = true
			var feeders := Livestock.feeders_in(r)
			var need := Livestock.demand(r)
			var have := Livestock.supply() * feeders
			if feeders > 0 and need > have:
				_add(out, "goats:%d" % r, "dino", 2, 5.0, "Build another %s for the %s" % [Game.BUILDINGS["carnivore_feeder"]["name"], exhibit.trim_suffix(" exhibit")],
					"The carnivores in there need about %d kg of meat a day and %s supply about %d kg (%d goats or pigs a day each, about %d kg an animal). They will go hungry." % [
						roundi(need), "its %d feeders" % feeders if feeders > 1 else "its one feeder", roundi(have), roundi(Livestock.per_day()), roundi(Livestock.mean_meat())],
					{}, _show(d.cell(), _tool("carnivore_feeder")))
		# An exhibit that shows poorly draws fewer guests (Exhibit). Welfare has
		# its own advice below; this is for what guests can see and reach.
		if Advisor.park_open() and not done.has("exhibit:%d" % r):
			done["exhibit:%d" % r] = true
			var card := Exhibit.of(r)
			var weak := "" if card == null else card.weakest()
			# A hidden animal has advice of its own, with the trees named (_hidden).
			if card != null and card.on_display and card.mark < EXHIBIT_ADVICE and weak != "welfare" and not (weak == "visibility" and _hidden_in.has(r)):
				_add(out, "exhibit:%d" % r, "dino", 1 if card.mark < 6.0 else 0, 2.5 + (6.0 - card.mark) * 0.4, "The %s shows poorly" % exhibit,
					"As something to visit it scores %.1f out of 10, so its animals draw %d%% fewer guests than they could. %s is weakest (%d%%). %s" % [
						card.mark, roundi((1.0 - card.draw()) * 100.0), Exhibit.SCORE_NAMES[weak], _pct(card.score(weak)), card.cause(weak)],
					{}, _show(d.cell(), [], "", "viewing"))
		# An unhappy animal is Paula's to speak of (Paleontologist._welfare).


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
		var c := b.daily_upkeep() + (0 if st.pays(b) else int(b.data.get("salaries", 0)))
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
			"Yesterday's operating profit was %s.%s%s More guests come for more and bigger dinosaurs. Staff and buildings you don't need cost money every day." % [_money_text(Game.last_profit), biggest, dearest],
			{}, _show(ParkMap.NO_CELL, [], "finances"))


## Shop, tour, museum and room prices against what guests think fair.
## A building that has lost money three days running: is it the price (many
## turned away) or the place (few came)?
func _losing(out: Array[Dictionary]) -> void:
	for b in Game.buildings:
		if not b.is_priced() or b.losing_days() < 3:
			continue
		var sold := b.mean(1)
		var refused := b.mean(2)
		var why := ""
		var show := _show(b.origin, [], "finances", "takings")
		if refused > maxf(2.0, sold * 0.4):
			if b.data.has("items"):
				why = "The prices are the trouble: about %d guests a day came in and were put off by them, against %d who bought. Bring the dearest items back toward fair." % [roundi(refused), roundi(sold)]
			else:
				why = "The price is the trouble: about %d guests a day came and were turned away by $%d, against %d who bought. %s" % [roundi(refused), b.price, roundi(sold), ("Lower it toward $%d." % b.fair_price()) if b.price > b.fair_price() else "Even the fair price is too much for the guests who pass it: try it lower, or move it."]
		elif b.broken:
			why = "It is broken down: get it fixed."
		else:
			why = "The location is the trouble: only about %d customers a day find it. Guests buy where they already walk: move it beside a busy path or an exhibit (the map's Guests view shows where they are), or remove it." % roundi(sold)
		_add(out, "losing:%d:%d" % [b.origin.x, b.origin.y], "money", 1, 2.0 + float(-b.profit()) / 500.0, "This %s is losing money" % b.data["name"],
			"It has lost money %d days running: yesterday it took $%s and cost $%s to run. %s" % [b.losing_days(), Hud.thousands(int(b.days[-1][0])), Hud.thousands(int(b.days[-1][3])), why],
			{}, show)


func _prices(out: Array[Dictionary], said: Dictionary) -> void:
	var now := Grounds.now()
	for type: String in Game.BUILDINGS:
		var info: Dictionary = Game.BUILDINGS[type]
		var fair := int(info.get("price", 0))
		var count := Game.count_buildings_of_type(type)
		var serves := String(info.get("serves", ""))
		var gripe := String(Visitor.PRICE_GRIPES.get(serves, ""))
		var moaned := float(said.get(gripe, 0.0)) if gripe != "" else 0.0
		if ShopItems.has_items(type) and count > 0:
			_item_prices(out, type, count, moaned, now)
			continue
		if fair <= 0 or count == 0:
			_takings.erase(type)
			continue
		var cur := Game.price_of(type)
		var per_day := _per_day(type, now, cur)
		var name := String(info["name"])
		var step := Hud.price_step(fair)
		var who := ("The %s charges" % name) if count == 1 else ("Your %d %ss charge" % [count, name])
		if cur > fair * 1.05 and (moaned >= 0.05 or cur > fair * 1.3):
			_add(out, "price:" + type, "price", 2 if moaned >= 0.15 else 1, moaned * 10.0 + 1.0, "Lower the %s price" % name,
				"%s $%d against a fair $%d%s. Guests who think a price too high go without and rate the park's value lower." % [
					who, cur, fair,
					(": %d%% of guests complained" % _pct(moaned)) if moaned >= 0.05 else ""],
				{"do": "price", "type": type, "value": fair, "label": "Set to $%d" % fair}, _show(ParkMap.NO_CELL, [], "park"))
		elif cur <= fair - step and Game.rating >= 1.6 and moaned < 0.03:
			var gain := ""
			var est := 0
			if per_day > 0.0 and cur > 0 and serves != "room":
				est = roundi(per_day / cur * (fair - cur))
				gain = " At yesterday's sales that is about %s a day more." % _money_text(est)
			_add(out, "price:" + type, "price", 2 if est >= 1500 else 1, 1.0 + est / 1000.0, "Raise the %s price to fair" % name,
				"%s $%d, below the $%d guests think fair: they don't enjoy the park any more for it, and the park earns less.%s" % [
					who, cur, fair, gain],
				{"do": "price", "type": type, "value": fair, "label": "Set to $%d" % fair}, _show(ParkMap.NO_CELL, [], "park"))


## Takings a day of price key `key` (a type, or a shop's item) since its
## price was last noted at `cur`, for estimates (-1 until there is a day of it).
func _per_day(key: String, now: float, cur: int) -> float:
	var shop := ShopItems.type_of(key)
	var id := key.get_slice(ShopItems.SEP, 1) if ShopItems.is_item_key(key) else ""
	var total := 0
	for b in Game.buildings:
		if b.type == shop:
			total += b.revenue if id == "" else int((b.sold.get(id, [0, 0]) as Array)[1])
	var mark: Array = _takings.get(key, [])
	if mark.is_empty() or int(mark[2]) != cur or now - float(mark[1]) > 2.0:
		_takings[key] = [total, now, cur]
		mark = _takings[key]
	var days := now - float(mark[1])
	return float(total - int(mark[0])) / days if days >= 0.3 else -1.0


## A shop that sells items (ShopItems): one piece of advice for the whole
## shop, naming the items priced too high (or too low), and one click puts
## them back to fair.
func _item_prices(out: Array[Dictionary], type: String, count: int, moaned: float, now: float) -> void:
	var name := String(Game.BUILDINGS[type]["name"])
	var dear: Array[String] = []
	var cheap: Array[String] = []
	var fix := {}
	var worst := 1.0
	var est := 0
	for it: Dictionary in ShopItems.of(type):
		var k := ShopItems.key(type, String(it["id"]))
		var fair := int(it["price"])
		var cur := Game.price_of(k)
		var per_day := _per_day(k, now, cur)
		var what := "%s $%d (fair $%d)" % [ShopItems.name_of(it).to_lower(), cur, fair]
		if cur > fair * 1.05:
			dear.append(what)
			fix[k] = fair
			worst = maxf(worst, float(cur) / fair)
		elif cur <= fair - Hud.price_step(fair):
			cheap.append(what)
			fix[k] = fair
			if per_day > 0.0 and cur > 0:
				est += roundi(per_day / cur * (fair - cur))
	var where := ("the %s" % name) if count == 1 else ("your %d %ss" % [count, name])
	if not dear.is_empty() and (moaned >= 0.05 or worst > 1.3):
		_add(out, "price:" + type, "price", 2 if moaned >= 0.15 else 1, moaned * 10.0 + 1.0, "Lower the %s prices" % name,
			"At %s %s %s over what guests think fair%s: %s. Guests who think a price too high buy nothing and rate the park's value lower." % [
				where, _n_items(dear.size()), "is" if dear.size() == 1 else "are",
				(" and %d%% of guests complained" % _pct(moaned)) if moaned >= 0.05 else "", ", ".join(dear)],
			{"do": "price", "type": type, "items": fix, "label": "Set to fair"}, _show(ParkMap.NO_CELL, [], "park"))
	elif dear.is_empty() and not cheap.is_empty() and Game.rating >= 1.6 and moaned < 0.03:
		var gain := (" At yesterday's sales that is about %s a day more." % _money_text(est)) if est > 0 else ""
		_add(out, "price:" + type, "price", 2 if est >= 1500 else 1, 1.0 + est / 1000.0, "Raise the %s prices to fair" % name,
			"At %s %s %s below what guests think fair: %s. Guests don't enjoy the park any more for it, and the park earns less.%s" % [
				where, _n_items(cheap.size()), "is" if cheap.size() == 1 else "are", ", ".join(cheap), gain],
			{"do": "price", "type": type, "items": fix, "label": "Set to fair"}, _show(ParkMap.NO_CELL, [], "park"))


static func _n_items(n: int) -> String:
	return "1 item" if n == 1 else "%d items" % n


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
				"The park is as busy as its dinosaurs can make it (%d day guests of the %d they draw) and only %d%% of guests find the $%d ticket dear. At $%d still only %d%% would. The rise costs the average guest %.2f stars of value and brings in about %s a day more." % [
					Game.day_visitors(), cap, _pct(now.x), fee, best, _pct(v.x), (now.y - v.y) * 5.0, _money_text(roundi(per_day * (best - fee)))],
				{"do": "fee", "value": best, "label": "Set to $%d" % best}, _show(ParkMap.NO_CELL, [], "park"))


## Days for one more lodge to pay for itself in transport saved and rent
## from today's commuters, less upkeep. Zero if that won't cover its cost.
static func lodge_payback(away: int) -> int:
	var info: Dictionary = Game.BUILDINGS["staff_lodge"]
	var saved := mini(away, int(info["beds"])) * (Staff.COMMUTE_COST + Staff.LODGE_RENT) - int(info["upkeep"])
	return ceili(float(info["cost"]) / saved) if saved > 0 else 0


## Staff numbers against what the park needs.
func _staffing(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	var st := Game.staff
	var map := Game.map
	# Cleaners: enough for the most guests the park has had since yesterday
	# morning, with a margin.
	var most := maxi(maxi(_peak, _peak_before), Game.visitors.size())
	var need_all := maxi(0, ceili((most * 1.2 - Staff.FREE_GUESTS) / float(Staff.GUESTS_PER_CLEANER)))
	var need := mini(need_all, st.capacity("cleaning"))
	var cleaners := st.employed("cleaning")
	if st.litter_pressure > 0.0 or float(said.get("dirty", 0.0)) >= 0.1:
		var workload := "Litter is building up. We have %s and %s. Cleaning capacity is about %d guests." % [
			Dave._n(Game.visitors.size(), "guest"), Dave._n(cleaners, "cleaner"), st.cleaning_capacity()]
		if need_all > cleaners:
			workload += " For our recent peak of %s, I'd plan for %s." % [Dave._n(most, "guest"), Dave._n(need_all, "cleaner")]
		elif st.cleaning_capacity() >= most:
			workload += " That covers our recent peak of %s on paper." % Dave._n(most, "guest")
		if cleaners < st.capacity("cleaning"):
			var want := maxi(need, mini(st.capacity("cleaning"), cleaners + 2))
			_add(out, "staff:cleaning", "staff", 2, 6.0, "Hire cleaners",
				workload + " Hiring %d more costs %s a day." % [want - cleaners, _money_text((want - cleaners) * Staff.wage("cleaning"))],
				{"do": "employ", "kind": "cleaning", "count": want, "label": "Hire %d (%s/day)" % [want - cleaners, _money_text((want - cleaners) * Staff.wage("cleaning"))]},
				_show(ParkMap.NO_CELL, [], "staff"))
		elif Game.research.is_unlocked("cleaning_hut"):
			var crew := Staff.crew_size("cleaning")
			var huts := maxi(1, ceili(float(need_all - cleaners) / crew))
			_add(out, "build:cleaning", "build", 2, 5.0, "Build another Cleaning Hut",
				workload + " %s would add %s, enough for %s more guests." % [
					Dave._n(huts, "more hut" if cleaners > 0 else "Cleaning Hut"), Dave._n(huts * crew, "cleaner"), Hud.thousands(huts * crew * Staff.GUESTS_PER_CLEANER)],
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
			"%d of your %d Safari Tour Stations have no driver, so they are closed. A driver costs %s a day. Tours earn from every guest who rides." % [want - tours, want, _money_text(Staff.wage("tour"))],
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
	# Security: guards for a park that keeps carnivores beside its guests.
	if st.capacity("security") > 0 and st.employed("security") == 0:
		_add(out, "staff:security", "staff", 0, 1.0, "Staff the Security Post",
			"Nobody works at the Security Post, so nothing stops thieves or a guest making a scene, and no guard stands between the guests and a loose dinosaur.",
			{"do": "employ", "kind": "security", "count": 3, "label": "Hire 3 (%s/day)" % _money_text(3 * Staff.wage("security"))}, _show(ParkMap.NO_CELL, [], "staff"))
	elif Game.security != null and Game.visitors.size() >= Security.MIN_GUESTS and Game.research.is_unlocked("security_post") and Game.security.exposed() != null:
		# Thieves and scenes: the costliest building no post covers.
		var open_b := Game.security.exposed()
		var risk := "a guest who makes a scene there costs $%s in refunds if security is not there quickly" % Hud.thousands(Security.SCENE_COST)
		if open_b.type == "fossil_museum":
			risk = "thieves can take an exhibit worth $%s" % Hud.thousands(int(Security.THEFT[open_b.type][0]))
		elif Security.THEFT.has(open_b.type):
			risk = "thieves can take souvenirs worth $%s" % Hud.thousands(int(Security.THEFT[open_b.type][0]))
		var lost_now := Game.security.thefts + Game.security.ignored
		_add(out, "security:cover:%d:%d" % [open_b.origin.x, open_b.origin.y], "build", 1 if not Game.security.last_loss.is_empty() and Game.day - int(Game.security.last_loss[0]) <= 2 else 0, 0.7, "Put security near the %s" % open_b.display_name(),
			"No staffed Security Post covers the %s, so %s.%s A post stops theft within 140 m and its cart answers a scene within 240 m." % [open_b.display_name(), risk, (" Lost so far: $%s." % Hud.thousands(Game.security.losses)) if lost_now > 0 else ""], {}, _show(open_b.origin, _tool("security_post")))
	elif Game.count_buildings("security") == 0 and Game.visitors.size() >= 40 and Game.research.is_unlocked("security_post"):
		var hunter: Dinosaur = null
		for d in Game.dinosaurs:
			if not d.dead and (d.is_carnivore() or d.needs_high_fence()):
				hunter = d
				break
		if hunter != null:
			_add(out, "build:security_post", "build", 0, 0.6, "Build a Security Post",
				"You keep %s near %d guests. Guards keep a loose dinosaur off the guests beside them, stop panic and give first aid until the medics come." % [String(hunter.data["name"]), Game.visitors.size()], {}, _show(_busiest_cell(), _tool("security_post")))
	# Housing: employees with no bed in a lodge hold hotel rooms free, and
	# those with no room either come over from the mainland at
	# Staff.COMMUTE_COST a day each (Matt, 2026-12-13).
	var held := int(st.housing["rooms"])
	var away := int(st.housing["none"])
	if held > 0 or away > 0:
		var full := true
		var hotel: Building = null
		for b in Game.buildings:
			if b.staff_rooms > 0 and hotel == null:
				hotel = b
			if b.rooms() > 0 and b.vacancies() > 0:
				full = false
		var info: Dictionary = Game.BUILDINGS["staff_lodge"]
		var why: Array[String] = []
		if held > 0:
			why.append("%d employees hold %d Resort Hotel room%s free of charge%s. A room takes $%s a night from guests." % [
				int(st.housing["hotel"]), held, "" if held == 1 else "s", ", and the hotel is full" if full else "", Hud.thousands(Game.price_of("resort"))])
		if away > 0:
			why.append("%d employee%s with no bed on the island come%s over from the mainland, at $%d a day each ($%s a day)." % [
				away, "" if away == 1 else "s", "s" if away == 1 else "", Staff.COMMUTE_COST, Hud.thousands(st.commute_cost())])
		why.append("An Employee Lodge costs $%s, houses %d and each of them pays $%d a day in rent." % [Hud.thousands(int(info["cost"])), int(info["beds"]), Staff.LODGE_RENT])
		var payback := lodge_payback(away)
		if payback > 0:
			why.append("It pays for itself in about %d day%s." % [payback, "" if payback == 1 else "s"])
		var urgent := (held > 0 and full) or (payback > 0 and payback <= LODGE_PAYBACK)
		_add(out, "housing:lodge", "build", 1 if urgent else 0, 0.6, "Build an Employee Lodge", " ".join(why), {},
			_show(hotel.origin if hotel != null else map.entrance_cell, _tool("staff_lodge")))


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
		var where := ("the nearest is %s away as the crow flies, further along the paths" % Units.dist(dist[best])) if dist[best] < 9000.0 else "there are none"
		_add(out, "amenity:" + need, "build", 2 if far + none >= 0.15 else 1, (far + none) * 10.0 + guests * 0.1,
			"Build %s here" % _a(bname),
			"%s%d guests on these paths are in need of %s right now and %s. A guest with needs to see to covers only a few hundred meters in a day: put %s every 60-80 m along the busy paths." % [
				said_text, guests, info["what"], where, info["what"]],
			{}, _show(cell, _tool(type), "", "needs"))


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
		"%sGuests here (%d now) are beyond the reach of %s. A clinic's paramedic covers about %s. A guest taken ill with no help in time knocks stars off the park." % [
			("%d%% of guests were taken ill, or saw someone collapse, with no help coming. " % _pct(missed)) if missed >= 0.01 else "",
			int(spot["guests"]), "any clinic" if clinics == 0 else "your clinics", Units.dist(Medical.CLINIC_REACH, false, 10)],
		{}, _show(Vector2i(spot["cell"]), _tool("first_aid"), "", "staff"))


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


## Children in the park and nothing for them to play on.
func _play(out: Array[Dictionary]) -> void:
	if Game.visitors.size() < 30 or Game.count_buildings("play") > 0 or not Game.research.is_unlocked("dig_pit"):
		return
	var kids := 0
	for v in Game.visitors:
		if v.age_group == "Child":
			kids += 1
	if kids < 6:
		return
	_add(out, "build:play", "build", 0, 0.4, "Build a Fossil Dig Pit",
		"%d of your %d guests are children and the park has nowhere for them to play. A Fossil Dig Pit or a Dinosaur Playground is free to use. Children who play there enjoy the visit more, and so do the adults with them." % [kids, Game.visitors.size()], {}, _show(_busiest_cell(), _tool("dig_pit")))


## Marketing (Game.marketing): winning back the papers, a campaign the guests'
## make-up calls for, a launch for an egg on the way, a mascot.
func _marketing(out: Array[Dictionary]) -> void:
	var mk := Game.marketing
	if mk == null or not Game.has(&"marketing"):
		return
	var guests := 0
	var kids := 0
	var seniors := 0
	for v in Game.visitors:
		if v.dead or v.staying:
			continue
		guests += 1
		if v.age_group == "Child":
			kids += 1
		elif v.age_group == "Senior":
			seniors += 1
	var any_running := false
	for a: String in Marketing.AUDIENCES:
		if mk.running(a):
			any_running = true
	var fit := _audience_fit(guests, kids)
	if mk.reputation < 35.0 and not any_running:
		var bad := ""
		for i in range(mk.press.size() - 1, -1, -1):
			if float(mk.press[i]["delta"]) < 0.0:
				bad = String(mk.press[i]["text"])
				break
		_add(out, "market:rep", "market", 2, 3.0, "Win back the papers",
			"Our reputation is down to %d%s. That costs us %d%% of the guests we would draw. A campaign wins it back a little each day and brings guests meanwhile." % [roundi(mk.reputation), (" since \"%s\"" % bad) if bad != "" else "", roundi((1.0 - mk.rep_factor()) * 100.0)],
			_campaign_action(fit), _show(ParkMap.NO_CELL, [], "marketing"))
	if guests >= 30:
		if Game.count_buildings("play") > 0 and not mk.running("families") and float(kids) / guests < 0.22:
			_add(out, "market:families", "market", 0, 0.5, "Bring in more families",
				"Only %d%% of our %d guests are children, and we have somewhere for them to play. A campaign aimed at families brings more of them." % [_pct(float(kids) / guests), guests],
				_campaign_action("families"), _show(ParkMap.NO_CELL, [], "marketing"))
		var rooms := 0
		var free := 0
		for b in Game.buildings:
			if b.rooms() > 0:
				rooms += b.rooms()
				free += b.vacancies()
		if rooms > 0 and free * 2 > rooms and not mk.running("wealthy"):
			_add(out, "market:wealthy", "market", 0, 0.45, "Fill the hotel",
				"%d of our %d hotel rooms stand empty. A campaign aimed at the wealthy brings tourists with money to spend, and more of them stay the night." % [free, rooms],
				_campaign_action("wealthy"), _show(ParkMap.NO_CELL, [], "marketing"))
		var hunters := 0
		for sp: String in Game.species_on_show(true):
			if String(Game.SPECIES[sp]["diet"]) == "carnivore":
				hunters += 1
		if hunters >= 2 and not mk.running("thrill") and not any_running:
			_add(out, "market:thrill", "market", 0, 0.35, "Sell the carnivores",
				"We have %d carnivore species on show. A campaign aimed at thrill-seekers brings more of the guests who get the most out of carnivores." % hunters,
				_campaign_action("thrill"), _show(ParkMap.NO_CELL, [], "marketing"))
		if Game.senior_ticket < 0.75 and not mk.running("seniors") and float(seniors) / guests < 0.1:
			_add(out, "market:seniors", "market", 0, 0.3, "Tell seniors about their ticket",
				"Seniors pay %d%% of the ticket here, but only %d%% of our guests are seniors. A campaign aimed at them is the cheapest we run." % [_pct(Game.senior_ticket), _pct(float(seniors) / guests)],
				_campaign_action("seniors"), _show(ParkMap.NO_CELL, [], "marketing"))
	if mk.launch.is_empty() and Game.research != null and Game.money >= Marketing.LAUNCH_COST:
		var showing := Game.species_on_show(true)
		var coming: Array[String] = []
		for e: Dictionary in Game.research.eggs:
			coming.append(String(e["species"]))
		coming.append_array(Game.research.hatchlings)
		for sp in coming:
			if showing.has(sp) or mk.shown.has(sp):
				continue
			var nm := String(Game.SPECIES[sp]["name"])
			_add(out, "market:launch:" + sp, "market", 1, 0.8, "Announce the %s" % nm,
				"Our first %s is on the way. Announce its launch for day %d and %d%% more guests come that day. It must be on show by that morning." % [nm, Game.day + Marketing.LAUNCH_LEAD, roundi((Marketing.LAUNCH_DRAW - 1.0) * 100.0)],
				{"do": "launch", "kind": "species", "key": sp, "label": "Announce ($%s)" % Hud.thousands(Marketing.LAUNCH_COST)}, _show(ParkMap.NO_CELL, [], "marketing"))
			break
	if mk.mascot == "" and Game.count_buildings_of_type("souvenir_shop") > 0 and Game.money >= Marketing.MASCOT_COST * 2:
		var top := Marketing.most_popular()
		if top != "":
			var nm := String(Game.SPECIES[top]["name"])
			_add(out, "market:mascot", "market", 0, 0.3, "Make the %s our mascot" % nm,
				"Guests watch the %s more than any other animal. A mascot of it in the souvenir shops sells more, for a little more, and gets the park talked about." % nm,
				{"do": "mascot", "species": top, "label": "Do it ($%s)" % Hud.thousands(Marketing.MASCOT_COST)}, _show(ParkMap.NO_CELL, [], "marketing"))


## The audience the park suits best now.
func _audience_fit(guests: int, kids: int) -> String:
	for b in Game.buildings:
		if b.rooms() > 0 and b.vacancies() * 2 > b.rooms():
			return "wealthy"
	if Game.count_buildings("play") > 0:
		return "families"
	for sp: String in Game.species_on_show(true):
		if String(Game.SPECIES[sp]["diet"]) == "carnivore":
			return "thrill"
	return "families"


func _campaign_action(a: String) -> Dictionary:
	var info: Dictionary = Marketing.AUDIENCES[a]
	return {"do": "campaign", "audience": a, "days": 7, "label": "7 days for %s (%s/day)" % [String(info["name"]).to_lower(), _money_text(int(info["cost"]))]}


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
		# The line with the longest wait between buses is the one to help.
		var worst: BusLines.Line = null
		for line in st.bus.lines:
			if worst == null or line.gap() > worst.gap():
				worst = line
		var why := "%d%% of guests waited for a bus that never came." % _pct(slow)
		var at := ParkMap.NO_CELL
		if worst != null:
			why += " Line %d waits longest: %d stops, %d bus%s, %s. A Bus Depot near its stops gives it two more buses or a shorter line of its own." % [
				worst.number, worst.stops.size(), worst.buses.size(), "" if worst.buses.size() == 1 else "es", BusLines.every(worst)]
			at = st.stop_walk_cell(worst.stops[worst.stops.size() / 2])
		else:
			why += " Another Bus Depot (one more bus) makes waits shorter."
		_add(out, "build:bus_depot", "build", 2 if slow >= 0.2 else 1, slow * 10.0, "Add a bus", why,
			{}, _show(at, _tool("bus_depot")))
	elif depots == 0 and Game.map_cells >= 192 and Game.visitors.size() >= 80 and Game.research.is_unlocked("bus_depot"):
		var far := 0.0
		for k: String in ["far_food", "far_drink", "far_restroom", "far_seat", "few_dinos"]:
			far = maxf(far, float(said.get(k, 0.0)))
		if far >= 0.15:
			_add(out, "build:bus", "build", 1, far * 5.0, "Run a park bus",
				"Guests on foot cover only a few hundred meters a day, and %d%% are missing out because things are too far. A Bus Depot and two or more Bus Stops (each by a path and a road) take them across the park." % _pct(far),
				{}, _show(ParkMap.NO_CELL, _tool("bus_depot")))


## The next park development project worth starting, if none is running.
func _research_advice(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	var r := Game.research
	if not r.project_slot_free():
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
						if int(Game.SPECIES[sp].get("security", 0)) > 0 and r.can_breed(sp):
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
					why = "Guests walk only a few hundred meters a day, so a park this big needs a bus to get them to its far side."
			"hospitality":
				if guests >= 120:
					s = 1.2
					why = "A resort hotel: happy guests stay the night and spend well."
			"air_rescue":
				if r.unlocked.has("medical") and Game.map_cells >= 256 and guests >= 120:
					s = 1.2 + float(said.get("no_help", 0.0)) * 20.0
					why = "A helicopter reaches any guest in moments and darts loose dinosaurs from the air."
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
		{"do": "research", "id": best, "label": "Start (%s)" % _money_text(int(info["cost"]))}, _show(ParkMap.NO_CELL, [], "engineering"))


## New dinosaurs are the head paleontologist's business (Paleontologist); the
## manager speaks only of guests who hardly see any.
func _dino_supply(out: Array[Dictionary], said: Dictionary, lost: Dictionary) -> void:
	var r := Game.research
	var on_show := Game.species_on_show()
	var species := on_show.size()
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
			{}, _show(c, ["path", ""], "", "guests"))
	if float(lost.get("Weather", 0.0)) >= 0.1 and Game.research.is_unlocked("shelter"):
		var spot := _worst_block(func(b: Building) -> bool: return b.data.get("kind", "") in ["shelter", "resort"] or String(b.data.get("serves", "")) == "meal", 20.0)
		if not spot.is_empty():
			_add(out, "shelter", "build", 1, float(lost["Weather"]) * 5.0, "Build a Storm Shelter here",
				"%d%% of guests got soaked in a storm (%.1f stars lost). Guests within about 20 m of a Storm Shelter, Restaurant or Resort stay dry. These paths have none." % [_pct(float(said.get("storm", 0.0))), float(lost["Weather"])],
				{}, _show(Vector2i(spot["cell"]), _tool("shelter")))
	if float(said.get("queue", 0.0)) >= 0.08:
		var worst: Building = null
		for b in Game.buildings:
			if b.data.get("kind", "") == "tour" and (worst == null or b.queue.size() > worst.queue.size()):
				worst = b
		if worst != null:
			_add(out, "queue", "build", 1, float(said["queue"]) * 5.0, "Add a second safari tour",
				"%d%% of guests found the tour queue too long (%d waiting at the %s now). Another Safari Tour Station on the track takes more guests around." % [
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


## The block with the most guests (and path) further than `reach` meters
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
	return ParkMap.first_in_rings(c, radius, func(at: Vector2i) -> bool: return map.in_bounds(at) and g.has_point(map.idx_v(at)))
