class_name Research
extends Node
## Fossils and genetics. Expeditions to dig sites bring back fossils; Fossil
## Labs turn fossils into genome progress; once a species' genome is complete
## enough, Hatcheries can incubate its eggs, and the hatchlings are released
## by the player.
##
## The paleontology program (Game.PALEO, the head paleontologist's team):
## paid studies, one at a time, that open dig sites (surveys), add dig teams,
## and grow the first viable embryo of each species (embryology, needed before
## its first egg). Genome per fossil: 1 / the species' "fossils".
##
## Park development (Game.TECH): paid projects, one at a time, that unlock the
## buildings and tools a new park doesn't start with.

signal unlocked_changed

const MAX_EXPEDITIONS := 2
const EGGS_PER_HATCHERY := 2
## Paleontology studies go faster with more Fossil Labs: each lab after the
## first adds STUDY_LAB_GAIN of the one-lab speed, up to STUDY_LABS_MAX labs.
const STUDY_LAB_GAIN := 0.25
const STUDY_LABS_MAX := 5

var fossils := {}            # species -> count waiting for a lab
var genome := {}             # species -> 0..1
var expeditions: Array[Dictionary] = []   # {"site", "left", "total"}
var eggs: Array[Dictionary] = []          # {"species", "left"}
var hatchlings: Array[String] = []             # hatchlings waiting to be released
var completed := 0           # expeditions finished
var unlocked := {}           # tech id -> true
var project := {}            # the running project: {"id", "left", "total"}, or empty
var project2 := {}           # a second one beside it (needs an R&D Workshop); never set while `project` is empty
var projects_done := 0
var studied := {}            # paleontology study id -> true
var study := {}              # the running study: {"id", "left", "total"}, or empty

var _lab_progress := 0.0
## What the dig teams find: draws of its own, seeded from the run, so that
## nothing drawn per frame from the global generator changes a find.
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	for sp: String in Game.SPECIES:
		genome[sp] = 0.0
		fossils[sp] = 0
	genome["edmontosaurus"] = 1.0
	rng.seed = Sim.seed_of("research")
	Sim.register("research", self)


func to_dict() -> Dictionary:
	return {"fossils": fossils, "genome": genome, "expeditions": expeditions, "eggs": eggs, "ready": hatchlings, "completed": completed,
		"unlocked": unlocked.keys(), "project": project, "project2": project2, "projects_done": projects_done,
		"studied": studied.keys(), "study": study, "lab_progress": _lab_progress}


func from_dict(d: Dictionary) -> void:
	for sp: String in d.get("fossils", {}):
		fossils[sp] = int(d["fossils"][sp])
	for sp: String in d.get("genome", {}):
		genome[sp] = float(d["genome"][sp])
	expeditions.clear()
	for e: Dictionary in d.get("expeditions", []):
		expeditions.append(e)
	eggs.clear()
	for e: Dictionary in d.get("eggs", []):
		eggs.append(e)
	hatchlings.clear()
	for sp: String in d.get("ready", []):
		hatchlings.append(sp)
	completed = int(d.get("completed", 0))
	unlocked.clear()
	if d.has("unlocked"):
		for id: String in d["unlocked"]:
			if Game.TECH.has(id):
				unlocked[id] = true
	else:
		# A park saved before park development existed keeps everything it had.
		unlock_all()
	var p: Dictionary = d.get("project", {})
	project = p if Game.TECH.has(String(p.get("id", ""))) else {}
	var p2: Dictionary = d.get("project2", {})
	project2 = p2 if Game.TECH.has(String(p2.get("id", ""))) else {}
	if project.is_empty():
		project = project2
		project2 = {}
	projects_done = int(d.get("projects_done", 0))
	_lab_progress = clampf(float(d.get("lab_progress", 0.0)), 0.0, 1.0)
	studied.clear()
	if d.has("studied"):
		for id: String in d["studied"]:
			if Game.PALEO.has(id):
				studied[id] = true
	else:
		# A park saved before the paleontology program existed: every site
		# known, and every species it could hatch (or already has) studied.
		for id: String in Game.PALEO:
			var sp := String(Game.PALEO[id].get("species", ""))
			if sp == "" or float(genome.get(sp, 0.0)) >= Game.HATCH_GENOME:
				studied[id] = true
		for dino in Game.dinosaurs:
			var e := Game.embryo_for(dino.species)
			if e != "":
				studied[e] = true
	var s: Dictionary = d.get("study", {})
	study = s if Game.PALEO.has(String(s.get("id", ""))) else {}
	unlocked_changed.emit()


## On the tick (slot "research"; 2026-12-12, docs/perf/tick-rest.md). A test
## that steps a Research of its own takes it off first (`Sim.unregister`).
func sim_tick(dt: float) -> void:
	advance(dt)


## Runs expeditions, eggs, projects, studies and the labs on by `dt` game-seconds.
func advance(dt: float) -> void:
	for i in range(expeditions.size() - 1, -1, -1):
		var e := expeditions[i]
		e["left"] = float(e["left"]) - dt
		if float(e["left"]) <= 0.0:
			expeditions.remove_at(i)
			_return_expedition(String(e["site"]))
	for i in range(eggs.size() - 1, -1, -1):
		var egg := eggs[i]
		egg["left"] = float(egg["left"]) - dt
		if float(egg["left"]) <= 0.0:
			eggs.remove_at(i)
			hatchlings.append(String(egg["species"]))
			var hatched := String(Game.SPECIES[egg["species"]]["name"])
			Game.post("%s %s has hatched and is ready to release (Dinosaurs panel)." % [Article.choose(hatched), hatched], "good")
	# The second project waits if the R&D Workshop has gone.
	if not project2.is_empty() and project_slots() >= 2:
		project2["left"] = float(project2["left"]) - dt
		if float(project2["left"]) <= 0.0:
			var id2 := String(project2["id"])
			project2 = {}
			_finish_project(id2)
	if not project.is_empty():
		project["left"] = float(project["left"]) - dt
		if float(project["left"]) <= 0.0:
			var id1 := String(project["id"])
			project = project2
			project2 = {}
			_finish_project(id1)
	if not study.is_empty() and team_at_work():
		study["left"] = float(study["left"]) - dt * study_rate()
		if float(study["left"]) <= 0.0:
			_finish_study()
	var labs := Game.count_buildings("lab")
	if labs > 0 and fossils_waiting() > 0:
		# The next fossil is the one closest to a milestone; rarer bones take longer.
		_lab_progress += dt * labs / (Game.LAB_TIME * float(Game.SPECIES[_next_fossil()]["rarity"]))
		if _lab_progress >= 1.0:
			_lab_progress = 0.0
			_process_fossil()
	else:
		_lab_progress = 0.0


func fossils_waiting() -> int:
	var n := 0
	for sp: String in fossils:
		n += int(fossils[sp])
	return n


## Genome enough to hatch (the embryology study is checked by hatch_problem).
func can_hatch(sp: String) -> bool:
	return float(genome.get(sp, 0.0)) >= Game.HATCH_GENOME


## Genome added by one fossil of `sp`.
static func per_fossil(sp: String) -> float:
	return 1.0 / float(Game.SPECIES[sp].get("fossils", 8))


## Fossils still to decode before `sp` can be hatched (0 once it can).
func fossils_to_hatch(sp: String) -> int:
	return maxi(0, ceili((Game.HATCH_GENOME - float(genome[sp])) / per_fossil(sp) - 0.001))


## Whether the first egg of `sp` may be laid: genome and embryology both done.
func can_breed(sp: String) -> bool:
	var e := Game.embryo_for(sp)
	return can_hatch(sp) and (e == "" or studied.has(e))


## Whether dig teams may go to `site` (surveyed, or known from the start).
func site_open(site: String) -> bool:
	var s := Game.survey_for(site)
	return s == "" or studied.has(s)


## Dig teams: two, and one more per study that adds one.
func max_expeditions() -> int:
	var n := MAX_EXPEDITIONS
	for id: String in studied:
		n += int(Game.PALEO[id].get("teams", 0))
	return n


func ready_count(sp: String) -> int:
	return hatchlings.count(sp)


# --- Expeditions -------------------------------------------------------------

## Why an expedition can't be sent, or "" if it can.
func send_problem(site: String) -> String:
	if not site_open(site):
		return "Not surveyed yet: study %s first." % Game.PALEO[Game.survey_for(site)]["name"]
	if expeditions.size() >= max_expeditions():
		return "All %d dig teams are already out." % max_expeditions()
	if Game.money < int(Game.DIG_SITES[site]["cost"]):
		return "Not enough money."
	return ""


func send(site: String) -> bool:
	if send_problem(site) != "":
		Game.post(send_problem(site), "warn")
		return false
	var info: Dictionary = Game.DIG_SITES[site]
	if not Game.spend(int(info["cost"]), "Research"):
		return false
	var total := float(info["days"]) * Game.DAY_LENGTH
	expeditions.append({"site": site, "left": total, "total": total})
	Game.post("A dig team has left for %s." % info["name"], "info", true)
	return true


func _return_expedition(site: String) -> void:
	var info: Dictionary = Game.DIG_SITES[site]
	var weights: Dictionary = info["species"]
	var finds: Vector2i = info["finds"]
	var total_w := 0
	for sp: String in weights:
		total_w += int(weights[sp])
	var found := {}
	var sold := 0
	for k in rng.randi_range(finds.x, finds.y):
		var roll := rng.randi() % total_w
		for sp: String in weights:
			roll -= int(weights[sp])
			if roll < 0:
				if float(genome[sp]) >= 1.0:
					sold += int(1000 * float(Game.SPECIES[sp]["rarity"]))
				else:
					fossils[sp] = int(fossils[sp]) + 1
					found[sp] = int(found.get(sp, 0)) + 1
				break
	completed += 1
	var bits: Array[String] = []
	for sp: String in found:
		bits.append("%d %s" % [found[sp], Game.SPECIES[sp]["name"]])
	var text := "The dig team is back from %s" % info["name"]
	text += " with fossils: %s." % ", ".join(bits) if not bits.is_empty() else "."
	if sold > 0:
		Game.earn(sold, "Research")
		text += " Duplicate fossils sold for $%d." % sold
	Game.post(text, "good")
	if not bits.is_empty() and Game.count_buildings("lab") == 0:
		Game.post("Build a Fossil Lab to extract DNA from fossils.", "warn")


## The species whose fossil a lab works on next: the one closest to its next
## milestone, its first egg (HATCH_GENOME) or the whole genome ("" if none are
## waiting). Duplicates of a finished genome, which are only sold, come last.
func _next_fossil() -> String:
	var best := ""
	var best_gap := INF
	for sp: String in fossils:
		if int(fossils[sp]) <= 0:
			continue
		var g := float(genome[sp])
		var gap := 2.0 if g >= 1.0 else ((Game.HATCH_GENOME if g < Game.HATCH_GENOME else 1.0) - g)
		if gap < best_gap:
			best_gap = gap
			best = sp
	return best


func _process_fossil() -> void:
	var best := _next_fossil()
	if best == "":
		return
	fossils[best] = int(fossils[best]) - 1
	if float(genome[best]) >= 1.0:
		Game.earn(int(1000 * float(Game.SPECIES[best]["rarity"])), "Research")
		return
	var before := float(genome[best])
	genome[best] = minf(1.0, before + per_fossil(best) + 0.0001)
	if before < Game.HATCH_GENOME and float(genome[best]) >= Game.HATCH_GENOME:
		var e := Game.embryo_for(best)
		if e == "" or studied.has(e):
			Game.post("%s genome is %d%% complete: it can now be hatched!" % [Game.SPECIES[best]["name"], int(float(genome[best]) * 100.0)], "good")
		else:
			Game.post("%s genome is %d%% complete: the paleontologists can now study its embryology (Paleontology)." % [Game.SPECIES[best]["name"], int(float(genome[best]) * 100.0)], "good")
	elif float(genome[best]) >= 1.0:
		Game.post("%s genome is complete." % Game.SPECIES[best]["name"], "good")


# --- Park development ---------------------------------------------------------

## Whether a building type or tool may be used (see Game.TECH).
func is_unlocked(key: String) -> bool:
	var id := Game.tech_for(key)
	return id == "" or unlocked.has(id)


## Every park development project and every paleontology study done (the
## species still need their genomes).
func unlock_all() -> void:
	for id: String in Game.TECH:
		unlocked[id] = true
	for id: String in Game.PALEO:
		studied[id] = true
	unlocked_changed.emit()


## How many projects may run at once: one, or two with an R&D Workshop.
func project_slots() -> int:
	return 2 if Game.count_buildings("rd") > 0 else 1


## The projects under way (none, one or two).
func projects() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not project.is_empty():
		out.append(project)
	if not project2.is_empty():
		out.append(project2)
	return out


## The running project `id`, or empty.
func running_project(id: String) -> Dictionary:
	for p in projects():
		if String(p["id"]) == id:
			return p
	return {}


## Whether another project could be started now.
func project_slot_free() -> bool:
	return projects().size() < project_slots()


## Why a project can't be started, or "" if it can.
func project_problem(id: String) -> String:
	var info: Dictionary = Game.TECH[id]
	if unlocked.has(id):
		return "Already done."
	if not running_project(id).is_empty():
		return "Already under way."
	if not project_slot_free():
		if project_slots() >= 2:
			return "%s and %s are already under way: two projects at a time." % [Game.TECH[project["id"]]["name"], Game.TECH[project2["id"]]["name"]]
		return "%s is already under way: one project at a time (two with an R&D Workshop)." % Game.TECH[project["id"]]["name"]
	var missing: Array[String] = []
	for need: String in info.get("needs", []):
		if not unlocked.has(need):
			missing.append(String(Game.TECH[need]["name"]))
	if not missing.is_empty():
		return "Needs %s first." % " and ".join(missing)
	if Game.money < int(info["cost"]):
		return "Not enough money."
	return ""


func start_project(id: String) -> bool:
	var problem := project_problem(id)
	if problem != "":
		Game.post(problem, "warn")
		return false
	var info: Dictionary = Game.TECH[id]
	if not Game.spend(int(info["cost"]), "Research"):
		return false
	var total := float(info["days"]) * Game.DAY_LENGTH
	if project.is_empty():
		project = {"id": id, "left": total, "total": total}
	else:
		project2 = {"id": id, "left": total, "total": total}
	Game.post("Work has started on %s." % info["name"], "info", true)
	return true


func _finish_project(id: String) -> void:
	unlocked[id] = true
	projects_done += 1
	Game.post("Research complete: %s. You can now build: %s." % [Game.TECH[id]["name"], ", ".join(Game.tech_unlock_names(id))], "good")
	unlocked_changed.emit()


# --- Paleontology studies ------------------------------------------------------

## How fast studies run: 1 with one Fossil Lab, more with more (0 with none).
static func study_rate(labs := -1) -> float:
	if labs < 0:
		labs = Game.count_buildings("lab")
	if labs <= 0:
		return 0.0
	return 1.0 + STUDY_LAB_GAIN * (mini(labs, STUDY_LABS_MAX) - 1)


## Game-seconds a study would take at the present speed (one lab's if none).
func study_time(id: String) -> float:
	return float(Game.PALEO[id]["days"]) * Game.DAY_LENGTH / maxf(1.0, study_rate())


## Studies need a Fossil Lab for the head paleontologist to work in; a study
## under way waits while there is none.
func team_at_work() -> bool:
	return Game.count_buildings("lab") > 0


## Why a study can't be started, or "" if it can.
func study_problem(id: String) -> String:
	var info: Dictionary = Game.PALEO[id]
	if studied.has(id):
		return "Already done."
	if not study.is_empty():
		return "%s is already under way: one study at a time." % Game.PALEO[study["id"]]["name"]
	var missing: Array[String] = []
	for need: String in info.get("needs", []):
		if not studied.has(need):
			missing.append(String(Game.PALEO[need]["name"]))
	if not missing.is_empty():
		return "Needs %s first." % " and ".join(missing)
	var sp := String(info.get("species", ""))
	if sp != "" and not can_hatch(sp):
		return "Needs the %s genome at %d%% first (%d%% now)." % [Game.SPECIES[sp]["name"], int(Game.HATCH_GENOME * 100.0), int(float(genome[sp]) * 100.0)]
	if Game.count_buildings("lab") == 0:
		return "Needs a Fossil Lab for the head paleontologist to work in."
	if Game.money < int(info["cost"]):
		return "Not enough money."
	return ""


func start_study(id: String) -> bool:
	var problem := study_problem(id)
	if problem != "":
		Game.post(problem, "warn")
		return false
	var info: Dictionary = Game.PALEO[id]
	if not Game.spend(int(info["cost"]), "Research"):
		return false
	var total := float(info["days"]) * Game.DAY_LENGTH
	study = {"id": id, "left": total, "total": total}
	Game.post("The paleontologists have started on %s." % info["name"], "info", true)
	return true


func _finish_study() -> void:
	var id := String(study["id"])
	study = {}
	studied[id] = true
	var info: Dictionary = Game.PALEO[id]
	var text := "Study complete: %s." % info["name"]
	if info.has("site"):
		text += " Dig teams can now go to %s." % Game.DIG_SITES[info["site"]]["name"]
	elif info.has("species"):
		text += " %s eggs can now be hatched." % Game.SPECIES[info["species"]]["name"]
	elif info.has("teams"):
		text += " You now have %d dig teams." % max_expeditions()
	Game.post(text, "good")
	unlocked_changed.emit()


# --- Hatching ----------------------------------------------------------------

## Why an egg can't be started, or "" if it can.
func hatch_problem(sp: String) -> String:
	if not can_hatch(sp):
		return "Genome is only %d%% complete (needs %d%%)." % [int(float(genome[sp]) * 100.0), int(Game.HATCH_GENOME * 100.0)]
	if not can_breed(sp):
		return "Needs %s first (a paleontology study)." % Game.PALEO[Game.embryo_for(sp)]["name"]
	var hatcheries := Game.count_buildings("hatchery")
	if hatcheries == 0:
		return "Build a Hatchery first."
	if eggs.size() >= hatcheries * EGGS_PER_HATCHERY:
		return "The hatcheries are full."
	if Game.money < int(Game.SPECIES[sp]["cost"]):
		return "Not enough money."
	return ""


func hatch(sp: String) -> bool:
	var problem := hatch_problem(sp)
	if problem != "":
		Game.post(problem, "warn")
		return false
	if not Game.spend(int(Game.SPECIES[sp]["cost"]), "Dinosaurs"):
		return false
	eggs.append({"species": sp, "left": Game.INCUBATION, "total": Game.INCUBATION})
	var born := String(Game.SPECIES[sp]["name"])
	Game.post("%s %s egg is incubating." % [Article.choose(born), born], "info", true)
	return true


## Removes one waiting hatchling of this species. False if there is none.
func take_ready(sp: String) -> bool:
	var i := hatchlings.find(sp)
	if i < 0:
		return false
	hatchlings.remove_at(i)
	return true


# --- Selling -----------------------------------------------------------------
# Matt, 2026-12-13: the player sells dinosaurs for a tenth of their hatch
# price (`Game.sale_price`), a grown one from its inspector and a hatchling
# waiting in the hatchery from the Dinosaurs window, a nest of eggs in an
# exhibit at that price an egg. Where there is money
# (`Game.has(&"money")`): parks and exercises. The money is booked as
# "Dinosaur sales", apart from what eggs cost, and like a refund it is not
# operating income.

## Why dinosaur `d` can't be sold, or "" if it can.
func sell_problem(d: Dinosaur) -> String:
	if not Game.has(&"money"):
		return "Nothing is sold in a nature reserve."
	if d.dead:
		return "It is dead."
	if d.loose:
		return "Catch it first. Nobody buys a loose dinosaur."
	if d.carried:
		return "Wait until it is set down."
	return ""


## Sells a park's dinosaur: it leaves the island and the money comes in.
func sell(d: Dinosaur) -> bool:
	var problem := sell_problem(d)
	if problem != "":
		Game.post(problem, "warn")
		return false
	var name := d.display_name
	var sp := d.species
	d.remove()
	_paid(sp, 1, name)
	return true


## Sells a hatchling of species `sp` waiting in the hatchery. False if none.
func sell_hatchling(sp: String) -> bool:
	if not Game.has(&"money") or not take_ready(sp):
		return false
	var born := String(Game.SPECIES[sp]["name"])
	_paid(sp, 1, "%s %s hatchling" % [Article.choose(born), born])
	return true


## Sells a nest of eggs in an exhibit (Matt, 2026-12-13), each egg at a
## dinosaur's price. False if it has hatched or gone since.
func sell_nest(nest: Nest) -> bool:
	if not Game.has(&"money") or not nest.exists():
		return false
	var n := nest.eggs()
	Game.wildlife.remove_nest(nest.data)
	var titled := nest.title()
	_paid(nest.species(), n, "%s %s with %d egg%s" % [Article.choose(titled), titled, n, "" if n == 1 else "s"])
	return true


## What a sale of `count` of species `sp` brings: booked and announced.
func _paid(sp: String, count: int, what: String) -> void:
	var price := Game.sale_price(sp) * count
	Game.earn(price, "Dinosaur sales")
	Game.post("%s was sold for $%s." % [what, Hud.thousands(price)], "info", true)
