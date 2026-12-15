class_name Paleontologist
extends Advisor
## The head paleontologist (`Game.paleo`), Paula: with the park from its first
## day (she has the first genome ready), works from the first Fossil Lab once
## there is one, runs the paleontology studies (Game.PALEO: they need a lab)
## and advises on dinosaur
## research and the animals: which study to run next, where to send the dig
## teams, labs, which species to hatch (and when another of one would draw
## more guests), hatchlings to release, unhappy animals and exhibits barer
## than their species wants (2026-12-11, `_welfare`). Park development and the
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
	return "I'm %s, your head paleontologist. I'll advise you on digs, studies and hatching (Paleontology window). The studies need a Fossil Lab. Questions for me can go through %s." % [person_name, Manager.NAME]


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
		"plant":
			var planted := 0
			for c: Vector2i in a["cells"]:
				if Game.map.can_place_tree(c) and Game.spend(Game.COST_TREE, "Construction", true):
					if Game.map.add_tree(c, false):
						planted += 1
			if planted > 0:
				Game.map.trees_changed.emit()
				Game.post("Landscapers planted %d tree%s in the %s." % [planted, "" if planted == 1 else "s", String(a["exhibit"])], "good", true)
			return planted > 0
	return false


# --- Survey ----------------------------------------------------------------------

func survey() -> Array[Dictionary]:
	return Advisor.run_steps(survey_steps())


## The survey as checks in order, run one a tick by a review on the tick
## (Advisor.sim_tick). The welfare pass only notes the exhibits short of trees,
## and each one's planting plan (`_cover`, up to about 10 ms on the showcase,
## 2026-12-13) is a check of its own.
func survey_steps() -> Array[Callable]:
	if Game.map == null or Game.research == null or not active():
		return []
	var cover := {}   # exhibit region -> true: short of trees (filled by the welfare pass)
	var steps: Array[Callable] = [_release, _next_study, _digs, _labs, _hatch,
		func(out: Array[Dictionary]) -> void: _welfare(out, cover)]
	var regions := {}
	for d in Game.dinosaurs:
		if not d.dead:
			regions[d.exhibit_region()] = true
	for r: int in regions:
		steps.append(func(out: Array[Dictionary]) -> void:
			if cover.has(r):
				_cover(out, r))
	# Any exhibit an animal reached after the list was made.
	steps.append(func(out: Array[Dictionary]) -> void:
		for r: int in cover:
			if not regions.has(r):
				_cover(out, r))
	steps.append(_overgrazed)
	return steps


## Exhibits whose trees are being browsed to death (Wildlife.died_where,
## 2026-12-13): the browsers eat more leaves than the trees grow. Posted once
## a few have died. The id follows the exhibit's first cell, as `cover:` does.
func _overgrazed(out: Array[Dictionary]) -> void:
	var map := Game.map
	var w := Game.wildlife
	if w == null:
		return
	for r: int in w.died_where:
		if float(w.died_where[r]) < OVERGRAZED or not map.region_cells.has(r) or not map.is_exhibit(r):
			continue
		var cells := map.region_cells[r] as PackedInt32Array
		if cells.is_empty():
			continue
		var first: int = cells[0]
		var exhibit := map.exhibit_name(r)
		var dead := int(w.died_in.get(r, 0))
		var snag := ParkMap.NO_CELL
		for c: Vector2i in w.snags():
			if map.region_of(c) == r:
				snag = c
				break
		_add(out, "overgrazed:%d:%d" % [first % map.n, first / map.n], "dino", 1, 3.2, "The %s is overgrazed" % exhibit,
			"Its animals eat the leaves faster than they grow back, and %d of its tree%s %s died. Give them more trees or more room, or move some animals out. A Herbivore Feeder only helps once the land is eaten down." % [
				dead, "" if dead == 1 else "s", "has" if dead == 1 else "have"],
			{}, _show(snag if snag != ParkMap.NO_CELL else Vector2i(first % map.n, first / map.n), ["tree", ""]))


## Trees browsed to death in an exhibit lately (halved each day) before she says so.
const OVERGRAZED := 1.5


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
## soon as the genome is ready), a little toward completing it.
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
			"%s It costs %s and takes about %d park hours. We have %s. Meanwhile the team is idle." % [best_why, _money_text(cost), hours, _money_text(Game.money)],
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
			("%d more to hatch one (genome %d%%)" % [left, _pct(float(r.genome[want]))]) if left > 0 else ("genome %d%%, and a fuller genome means longer-lived animals" % _pct(float(r.genome[want])))]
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
		why = "With %d lab%s the studies run at %d%% of the speed %d labs would give. Another makes them %d%% faster." % [labs, "" if labs == 1 else "s",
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
		_another(out)
		return
	var info: Dictionary = Game.SPECIES[pick]
	var new_sp: bool = not on_show.has(pick)
	var sp_name := String(info["name"])
	var why := "A new species: guests are thrilled most by animals they haven't seen." if new_sp \
		else "%s %s wants company: it is happier with at least %d of its kind." % [Article.choose(sp_name), sp_name, (info["social"] as Vector2i).x]
	var fence := ""
	if int(info.get("security", 0)) > 0:
		fence = " It needs high-security fences%s." % ("" if Game.research.is_unlocked("high_fence") else " (Security, park development)")
	# The first carnivore comes early (Deinonychus is the second species): say
	# what it takes before the egg is paid for.
	if new_sp and String(info["diet"]) == "carnivore":
		var meat := false
		for d in Game.dinosaurs:
			meat = meat or (not d.dead and d.is_carnivore())
		if not meat:
			fence += " It is a carnivore: give it an enclosure of its own, away from the herbivores, with a %s%s%s." % [
				Game.BUILDINGS["carnivore_feeder"]["name"],
				"" if (info["social"] as Vector2i).x < 2 else ", and hatch a second soon, for it frets alone and tests the fence",
				"" if Game.count_buildings("ranger") > 0 else ". Build a %s first, in case one gets out" % Game.BUILDINGS["ranger_station"]["name"]]
	if new_sp and info.get("flies", false):
		# Matt, 2026-12-12: say why a flyer does not just fly away (Flight).
		fence += " It flies, but it comes home. We raise them by hand at the exhibit's water, where the fish are, and each wears a tracking collar. Keep fish in that water and have rangers ready. A hungry one, or one caught in a storm, can stray. With no meat in its exhibit it flies out after wild goats and pigs and brings the kill home."
	if new_sp and info.get("aquatic", false):
		fence += " It lives in water: its enclosure needs at least %d m² of pond inside the fence." % (WaterHabitat.REQUIRED * 4)
	if Game.count_buildings("hatchery") == 0:
		# Before the park is open the manager asks for the first one (Manager._startup).
		if Advisor.park_open():
			_add(out, "build:hatchery", "build", 1, pick_s, "Build a Hatchery",
				"%s can be hatched. %s" % [info["name"], why], {}, _show(ParkMap.NO_CELL, _tool("hatchery")))
	elif r.hatch_problem(pick) == "":
		_add(out, "hatch:" + pick, "hatch", 2 if new_sp else 1, pick_s, "Hatch %s %s" % [Article.choose(sp_name, false), sp_name],
			"%s An egg costs %s and hatches in about %s. Have an enclosure ready for it.%s" % [why, _money_text(int(info["cost"])),
				Advisor.hours(maxi(1, roundi(Game.INCUBATION / Game.DAY_LENGTH * 16.0))), fence],
			{"do": "hatch", "species": pick, "label": "Hatch (%s)" % _money_text(int(info["cost"]))}, _show(ParkMap.NO_CELL, [], "dinos"))



# --- The animals ---------------------------------------------------------------

## Once every species has its company, another animal is still worth hatching
## where its exhibit has room for it: the one that would draw the most guests
## for what the egg costs (ParkSim.report: its adult wow, scaled by its
## exhibit's mark and the park's variety, through the soft top end). Not when
## it would bring fewer than MORE_LEAST guests at once.
const MORE_LEAST := 2.0


func _another(out: Array[Dictionary]) -> void:
	var r := Game.research
	if Game.count_buildings("hatchery") == 0 or not Advisor.park_open():
		return
	var map := Game.map
	var rep := ParkSim.report()
	var gates := maxi(1, int(rep["gates"]))
	var plain := float(rep["plain"]) / gates
	var best := ""
	var best_s := 0.0
	var best_gain := 0.0
	var best_r := -1
	for sp: String in Game.SPECIES:
		if not r.can_breed(sp) or r.hatch_problem(sp) != "":
			continue
		var info: Dictionary = Game.SPECIES[sp]
		if Game.money < int(info["cost"]) + RESERVE:
			continue
		# Where its kind lives now: the exhibit holding most of them.
		var where := {}
		for d in Game.dinosaurs:
			if not d.dead and not d.loose and not d.carried and not d.pen_hidden and d.species == sp:
				var er := d.exhibit_region()
				where[er] = int(where.get(er, 0)) + 1
		var home := -1
		for er: int in where:
			if home < 0 or int(where[er]) > int(where[home]):
				home = er
		if home < 0 or not map.is_exhibit(home):
			continue
		var kin := int(where[home]) + r.ready_count(sp)
		for egg in r.eggs:
			if egg["species"] == sp:
				kin += 1
		var social: Vector2i = info["social"]
		if kin + 1 > social.y:
			continue
		var animals := map.region_dinosaurs(home)
		var room := map.region_size(home)
		if not animals.is_empty():
			room += animals[0].swim_area(home)
		var needed := 0
		for d in animals:
			needed += int(d.data["space"])
		needed += int(info["space"]) * (1 + kin - int(where[home]))
		if room < needed:
			continue
		var card := Exhibit.of(home)
		var add := float(info["wow"]) * (1.0 if card == null else card.draw()) * float(rep["variety"]) * ParkSim.CAP_PER_WOW
		var gain := (ParkSim.eased(plain + add) - ParkSim.eased(plain)) * gates
		if gain < MORE_LEAST:
			continue
		var score := gain / (float(info["cost"]) / 1000.0)
		if score > best_s:
			best_s = score
			best = sp
			best_gain = gain
			best_r = home
	if best == "":
		return
	var info: Dictionary = Game.SPECIES[best]
	_add(out, "more:" + best, "hatch", 1, 1.0 + best_s, "Hatch another %s" % info["name"],
		"Another %s would draw about %d more guests at once when grown, and a crowd while it is newly hatched. The %s has room for it. An egg costs %s and hatches in about %s." % [
			info["name"], roundi(best_gain), map.exhibit_name(best_r), _money_text(int(info["cost"])),
			Advisor.hours(maxi(1, roundi(Game.INCUBATION / Game.DAY_LENGTH * 16.0)))],
		{"do": "hatch", "species": best, "label": "Hatch (%s)" % _money_text(int(info["cost"]))}, _show(ParkMap.NO_CELL, [], "dinos"))


## What exhibit `r` lacks in trees for the most wooded of its species that is
## short (Exhibit.cover_short), as one piece of advice for the exhibit,
## under an id that outlives the region's number (its first cell), so it
## settles once planted. Planting makes it up for good, because an animal
## feels the exhibit's share of trees wherever it stands (Dinosaur.cover).
## A suggestion, not posted (Matt, 2026-12-12: she kept asking): too few
## trees alone costs an animal at most 0.3 comfort, and an animal that is
## really unhappy is posted as `comfort:`.
func _cover(out: Array[Dictionary], r: int) -> void:
	var map := Game.map
	var sp := ""
	var short := 0
	for d in map.region_dinosaurs(r):
		var k := Exhibit.cover_short(r, d.species)
		if k > short:
			short = k
			sp = d.species
	if sp == "":
		return
	var cells := Exhibit.cover_cells(r, sp)
	if cells.is_empty():
		return
	var exhibit := map.exhibit_name(r)
	var counts := map.region_tree_counts(r)
	var want := roundi(float(Game.SPECIES[sp]["forest"]) * 100.0)
	var cost := cells.size() * Game.COST_TREE
	var first: int = (map.region_cells[r] as PackedInt32Array)[0]
	var them := String(Game.SPECIES[sp]["name"])
	_add(out, "cover:%d:%d" % [first % map.n, first / map.n], "dino", 0, 3.5, "The %s want more trees" % them,
		"%s are content when about %d%% of their exhibit is trees. The %s is %d%% trees. Plant %d tree%s at the back, away from the paths, so the cover does not hide them from the guests.%s" % [
			them, want, exhibit, roundi(100.0 * counts.y / maxf(1.0, counts.x)), cells.size(), "" if cells.size() == 1 else "s",
			"" if short <= cells.size() else " It needs %d in all." % short],
		{"do": "plant", "cells": cells, "exhibit": exhibit, "label": "Plant %d tree%s (%s)" % [cells.size(), "" if cells.size() == 1 else "s", _money_text(cost)]},
		_show(cells[0], ["tree", ""]))


## Unhappy animals, and exhibits barer than their species wants (noted in
## `cover`: the trees to plant at the back in one click are `_cover`'s,
## Exhibit.cover_cells). Paula's since 2026-12-11: they were the manager's.
func _welfare(out: Array[Dictionary], cover: Dictionary) -> void:
	var map := Game.map
	var done := {}
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.loose:
			continue
		var r := d.exhibit_region()
		if not map.is_exhibit(r):
			continue
		var notes := d.comfort_notes()
		var key := "%d:%s" % [r, d.species]
		if notes.has(Dinosaur.NOTE_TREES):
			cover[r] = true   # its planting plan is a check of its own (survey_steps)
		if d.flies() and d.fish_poor > 0.0 and not done.has("strayfish:%d" % r):
			# Its water is fished out: hungry, it will fly off for fish (Flight).
			done["strayfish:%d" % r] = true
			var them := String(d.data["name"])
			_add(out, "strayfish:%d" % r, "dino", 2, 4.0, "The %s is short of fish" % them,
				"Its water in the %s is fished out. A hungry %s flies off to fish elsewhere in the park, and the rangers have to bring it back. Give it more water, or fewer animals fishing there." % [map.exhibit_name(r), them],
				{}, _show(d.cell()))
		if d.comfort < 0.35 and not done.has("comfort:" + key):
			done["comfort:" + key] = true
			_add(out, "comfort:%d" % d.number, "dino", 1, 3.0, "%s is unhappy" % d.display_name,
				"Comfort %d%%%s. Unhappy animals test the fences and thrill guests less." % [_pct(d.comfort), (": " + ", ".join(notes).to_lower()) if not notes.is_empty() else ""],
				{}, _show(d.cell()))
