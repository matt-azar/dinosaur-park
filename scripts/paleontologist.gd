class_name Paleontologist
extends Advisor
## The head paleontologist (`Game.paleo`), Paula: with the park from its first
## day (she has the first genome ready), works from the first Fossil Lab once
## there is one, runs the paleontology studies (Game.PALEO: they need a lab)
## and advises on dinosaur
## research only: which study to run next, where to send the dig teams, labs,
## which species to hatch and hatchlings to release. Park development and the
## rest of the park are the park manager's (Manager). Her advice is listed at
## the top of the Paleontology window and posted as messages with buttons, like
## Dave's (see Advisor).

const NAME := "Paula"
## Her look on foot (Person.TYPES: a field outfit with a cap and backpack).
const BODY := 4
## Days a piece of advice waits after its action, by kind. A dig waits only
## until the next review, so another free team is sent too.
const SETTLE := {"study": 0.25, "dig": 0.01, "hatch": 0.1, "dino": 0.1}
## Fossils waiting per lab before another lab is worth building.
const LAB_BACKLOG := 4
## Money kept back when advising a spend (eggs, enclosures, wages).
const RESERVE := 10000
## Money above which digging on for fuller genomes is worth it.
const COMFORTABLE := 200000


func ensure_name() -> String:
	if person_name == "":
		person_name = NAME
	return person_name


func role() -> String:
	return "Head Paleontologist"


## A park being set up gets the welcome dialog instead (Hud.show_welcome).
func welcome() -> String:
	if not Advisor.park_open():
		return ""
	return "I'm %s, your head paleontologist. I'll advise you on digs, studies and hatching (Paleontology window); the studies need a Fossil Lab. Questions for me can go through %s." % [person_name, Manager.NAME]


func window_kind() -> String:
	return "research"


func icon() -> String:
	return "paleo"


func settle_days(kind: String) -> float:
	return float(SETTLE.get(kind, 0.25))


func _do(a: Dictionary) -> bool:
	var r := Game.research
	match String(a["do"]):
		"study":
			return r.start_study(String(a["id"]))
		"dig":
			return r.send(String(a["site"]))
		"hatch":
			return r.hatch(String(a["species"]))
	return false


# --- Survey ----------------------------------------------------------------------

func survey() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if Game.map == null or Game.research == null or not active():
		return out
	_release(out)
	_next_study(out)
	_digs(out)
	_labs(out)
	_hatch(out)
	return out


## Hatchlings waiting in the hatchery.
func _release(out: Array[Dictionary]) -> void:
	var r := Game.research
	for sp: String in Game.SPECIES:
		var waiting := r.ready_count(sp)
		if waiting > 0:
			_add(out, "release:" + sp, "dino", 2, 5.0, "Release the %s hatchling%s" % [Game.SPECIES[sp]["name"], "" if waiting == 1 else "s"],
				"%d %s hatchling%s waiting in the hatchery. Right-click inside a suitable enclosure to release %s." % [waiting, Game.SPECIES[sp]["name"], " is" if waiting == 1 else "s are", "it" if waiting == 1 else "them"],
				{}, {"tool": ["dino", sp]})


## How much a fossil of `sp` is worth to the park now: most for a species whose
## genome is short of hatching (twice that if its embryology could start as
## soon as the genome is ready), a little towards completing it.
func _fossil_value(sp: String) -> float:
	var r := Game.research
	var g := float(r.genome[sp])
	var wow := float(Game.SPECIES[sp]["wow"])
	# Fossils already found or on their way count as if decoded.
	var coming := float(r.fossils[sp]) + _expected(sp)
	g += coming * Research.per_fossil(sp)
	if g < Game.HATCH_GENOME:
		var e := Game.embryo_for(sp)
		var ready := e == ""
		if e != "":
			ready = true
			for need: String in Game.PALEO[e].get("needs", []):
				ready = ready and r.studied.has(need)
		return wow * (2.0 if ready else 1.0)
	# A fuller genome (longer-lived animals) only once money is plentiful.
	if g < 1.0 and Game.money >= COMFORTABLE:
		return wow * 0.15
	return 0.0


## Fossils of `sp` the dig teams now out are expected to bring back.
func _expected(sp: String) -> float:
	var n := 0.0
	for e: Dictionary in Game.research.expeditions:
		var info: Dictionary = Game.DIG_SITES[e["site"]]
		var weights: Dictionary = info["species"]
		if not weights.has(sp):
			continue
		var total := 0.0
		for k: String in weights:
			total += float(weights[k])
		var finds: Vector2i = info["finds"]
		n += (finds.x + finds.y) * 0.5 * float(weights[sp]) / total
	return n


## Expected value of one expedition to `site` (fossils x their worth).
func _site_value(site: String) -> float:
	var info: Dictionary = Game.DIG_SITES[site]
	var weights: Dictionary = info["species"]
	var total := 0.0
	var v := 0.0
	for sp: String in weights:
		total += float(weights[sp])
		v += float(weights[sp]) * _fossil_value(sp)
	var finds: Vector2i = info["finds"]
	return v / maxf(1.0, total) * (finds.x + finds.y) * 0.5


## Species whose fossils lie at `site`, for advice text.
func _site_species(site: String) -> String:
	var names: Array[String] = []
	for sp: String in Game.DIG_SITES[site]["species"]:
		names.append(String(Game.SPECIES[sp]["name"]))
	return ", ".join(names)


## The study worth starting next, if none is running.
func _next_study(out: Array[Dictionary]) -> void:
	var r := Game.research
	if not r.study.is_empty():
		return
	var best := ""
	var best_s := 0.0
	var best_why := ""
	# What can be started now comes first; with nothing affordable, save for the best.
	var any_affordable := false
	for id: String in Game.PALEO:
		if r.study_problem(id) == "" and Game.money >= int(Game.PALEO[id]["cost"]) + RESERVE:
			any_affordable = true
	for id: String in Game.PALEO:
		var info: Dictionary = Game.PALEO[id]
		var problem := r.study_problem(id)
		if problem != "" and problem != "Not enough money.":
			continue
		if any_affordable and Game.money < int(info["cost"]) + RESERVE:
			continue
		var s := 0.0
		var why := ""
		if info.has("species"):
			var sp := String(info["species"])
			s = 4.0 + float(Game.SPECIES[sp]["wow"])
			why = "The %s genome is %d%% decoded: once its embryology is done we can hatch the first one." % [Game.SPECIES[sp]["name"], _pct(float(r.genome[sp]))]
		elif info.has("site"):
			var site := String(info["site"])
			s = 2.0 + _site_value(site) * 0.5
			# A survey that leads on to further surveys is worth more.
			for other: String in Game.PALEO:
				if (Game.PALEO[other].get("needs", []) as Array).has(id):
					s += 0.5
			why = "It opens %s to the dig teams: %s." % [Game.DIG_SITES[site]["name"], _site_species(site)]
		elif info.has("teams"):
			s = 2.6
			why = "A third dig team brings fossils in half as fast again."
		if s > best_s:
			best_s = s
			best = id
			best_why = why
	if best == "":
		return
	var info: Dictionary = Game.PALEO[best]
	var cost := int(info["cost"])
	var hours := roundi(r.study_time(best) / Game.DAY_LENGTH * 16.0)
	if Game.money >= cost + RESERVE:
		_add(out, "study:" + best, "study", 2 if info.has("species") else 1, best_s,
			"Start %s" % info["name"],
			"%s It costs %s and takes about %d park hours." % [best_why, _money_text(cost), hours],
			{"do": "study", "id": best, "label": "Start (%s)" % _money_text(cost)}, _show(ParkMap.NO_CELL, [], "research"))
	else:
		_add(out, "save:" + best, "study", 0, best_s,
			"Save up for %s" % info["name"],
			"%s It costs %s and takes about %d park hours; we have %s. Meanwhile the team is idle." % [best_why, _money_text(cost), hours, _money_text(Game.money)],
			{}, _show(ParkMap.NO_CELL, [], "research"))


## A dig for each free team, to the site whose fossils are worth most now.
func _digs(out: Array[Dictionary]) -> void:
	var r := Game.research
	if r.expeditions.size() >= r.max_expeditions():
		return
	# Fossils are no use without a lab to decode them (see _labs).
	if Game.count_buildings("lab") == 0:
		return
	var site := ""
	var site_s := 0.0
	for key: String in Game.DIG_SITES:
		if not r.site_open(key):
			continue
		var v := _site_value(key)
		if v > site_s:
			site_s = v
			site = key
	if site == "" or site_s < 0.4:
		return
	var info: Dictionary = Game.DIG_SITES[site]
	var cost := int(info["cost"])
	if Game.money < cost + RESERVE:
		return
	# The species most wanted from there, for the reason.
	var want := ""
	var want_v := 0.0
	for sp: String in info["species"]:
		var v := _fossil_value(sp) * float(info["species"][sp])
		if v > want_v:
			want_v = v
			want = sp
	var free := r.max_expeditions() - r.expeditions.size()
	var why := ""
	if want != "":
		var left := r.fossils_to_hatch(want)
		why = "We need %s fossils: %s." % [Game.SPECIES[want]["name"],
			("%d more to hatch one (genome %d%%)" % [left, _pct(float(r.genome[want]))]) if left > 0 else ("genome %d%%; a fuller genome means longer-lived animals" % _pct(float(r.genome[want])))]
	_add(out, "dig:" + site, "dig", 1, site_s,
		"Send a dig team to %s" % info["name"],
		"%s %d of %d teams are free. It costs %s and takes about %d park hours." % [why, free, r.max_expeditions(), _money_text(cost), roundi(float(info["days"]) * 16.0)],
		{"do": "dig", "site": site, "label": "Send (%s)" % _money_text(cost)}, _show(ParkMap.NO_CELL, [], "research"))


## Another lab: studies run faster (up to Research.STUDY_LABS_MAX labs), and
## fossils piling up are decoded sooner.
func _labs(out: Array[Dictionary]) -> void:
	var r := Game.research
	var labs := Game.count_buildings("lab")
	var waiting := r.fossils_waiting()
	var cost := int(Game.BUILDINGS["fossil_lab"]["cost"])
	var upkeep := int(Game.BUILDINGS["fossil_lab"]["upkeep"])
	var studies_left := 0
	for id: String in Game.PALEO:
		if not r.studied.has(id):
			studies_left += 1
	if labs == 0:
		# The first lab: once the park is open and can afford it, or at once
		# if fossils are waiting.
		if waiting > 0 or (Advisor.park_open() and Game.alive_dinosaurs() > 0 and Game.money >= cost + RESERVE * 2):
			_add(out, "build:lab", "build", 2 if waiting > 0 else 1, 4.0, "Build a Fossil Lab",
				("%d fossils are waiting and there is no lab to decode them. " % waiting if waiting > 0 else "Guests come for new species, and so far we have one genome. ")
				+ "With a Fossil Lab I can decode what the dig teams bring back and run the studies that open new dig sites and new species. It costs %s and %s a day to run, and my salary of %s a day is paid from it." % [
					_money_text(cost), _money_text(upkeep), _money_text(Staff.wage("lab"))],
				{}, _show(ParkMap.NO_CELL, _tool("fossil_lab")))
		return
	var faster := labs < Research.STUDY_LABS_MAX and studies_left > 0
	if not faster and waiting < LAB_BACKLOG * labs:
		return
	if Game.money < cost * 2 + RESERVE:
		return
	var why := ""
	if faster:
		why = "With %d lab%s the studies run at %d%% of the speed %d labs would give; another makes them %d%% faster." % [labs, "" if labs == 1 else "s",
			_pct(Research.study_rate(labs) / Research.study_rate(Research.STUDY_LABS_MAX)), Research.STUDY_LABS_MAX,
			_pct(Research.study_rate(labs + 1) / Research.study_rate(labs) - 1.0)]
	if waiting >= LAB_BACKLOG * labs:
		why = ("%d fossils are waiting to be decoded. " % waiting) + why
	_add(out, "build:lab", "build", 1, 2.0 + waiting * 0.1 + (1.0 if faster else 0.0), "Build another Fossil Lab",
		"%s A lab costs %s and %s a day to run." % [why.strip_edges(), _money_text(cost), _money_text(upkeep)],
		{}, _show(ParkMap.NO_CELL, _tool("fossil_lab")))


## The species most worth hatching: new to the park first, then company for
## a lonely one.
func _hatch(out: Array[Dictionary]) -> void:
	var r := Game.research
	var on_show := Game.species_on_show()
	var pick := ""
	var pick_s := 0.0
	for sp: String in Game.SPECIES:
		if not r.can_breed(sp):
			continue
		var info: Dictionary = Game.SPECIES[sp]
		var have := r.ready_count(sp)
		for d in Game.dinosaurs:
			if not d.dead and d.species == sp:
				have += 1
		for egg in r.eggs:
			if egg["species"] == sp:
				have += 1
		var social: Vector2i = info["social"]
		var s := 0.0
		if have == 0:
			s = 3.0 + float(info["wow"])
		elif have < social.x:
			s = 2.0 + float(info["wow"]) * 0.5
		if s > pick_s and Game.money >= int(info["cost"]) + RESERVE:
			pick_s = s
			pick = sp
	if pick == "":
		return
	var info: Dictionary = Game.SPECIES[pick]
	var new_sp: bool = not on_show.has(pick)
	var why := "A new species: guests are thrilled most by animals they haven't seen." if new_sp \
		else "A %s wants company: it is happier with at least %d of its kind." % [info["name"], (info["social"] as Vector2i).x]
	var fence := ""
	if int(info.get("security", 0)) > 0:
		fence = " It needs high-security fences%s." % ("" if Game.research.is_unlocked("high_fence") else " (Security, park development)")
	# The first meat-eater comes early (Deinonychus is the second species): say
	# what it takes before the egg is paid for.
	if new_sp and String(info["diet"]) == "carnivore":
		var meat := false
		for d in Game.dinosaurs:
			meat = meat or (not d.dead and d.is_carnivore())
		if not meat:
			fence += " It is a meat-eater: give it an enclosure of its own, away from the plant-eaters, with a %s%s%s." % [
				Game.BUILDINGS["carnivore_feeder"]["name"],
				"" if (info["social"] as Vector2i).x < 2 else ", and hatch a second soon, for it frets alone and tests the fence",
				"" if Game.count_buildings("ranger") > 0 else "; and build a %s first, in case one gets out" % Game.BUILDINGS["ranger_station"]["name"]]
	if Game.count_buildings("hatchery") == 0:
		# Before the park is open the manager asks for the first one (Manager._startup).
		if Advisor.park_open():
			_add(out, "build:hatchery", "build", 1, pick_s, "Build a Hatchery",
				"%s can be hatched. %s" % [info["name"], why], {}, _show(ParkMap.NO_CELL, _tool("hatchery")))
	elif r.hatch_problem(pick) == "":
		_add(out, "hatch:" + pick, "hatch", 2 if new_sp else 1, pick_s, "Hatch %s" % Advisor.an(String(info["name"])),
			"%s An egg costs %s and hatches in about %s; have an enclosure ready for it.%s" % [why, _money_text(int(info["cost"])),
				Advisor.hours(maxi(1, roundi(Game.INCUBATION / Game.DAY_LENGTH * 16.0))), fence],
			{"do": "hatch", "species": pick, "label": "Hatch (%s)" % _money_text(int(info["cost"]))}, _show(ParkMap.NO_CELL, [], "dinos"))
