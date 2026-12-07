class_name Research
extends Node
## Fossils and genetics. Expeditions to dig sites bring back fossils; Fossil
## Labs turn fossils into genome progress; once a species' genome is complete
## enough, Hatcheries can incubate its eggs, and the hatchlings are released
## by the player.
##
## Park development (Game.TECH): paid projects, one at a time, that unlock the
## buildings and tools a new park doesn't start with.

signal unlocked_changed

const MAX_EXPEDITIONS := 2
const EGGS_PER_HATCHERY := 2

var fossils := {}            # species -> count waiting for a lab
var genome := {}             # species -> 0..1
var expeditions: Array[Dictionary] = []   # {"site", "left", "total"}
var eggs: Array[Dictionary] = []          # {"species", "left"}
var hatchlings: Array[String] = []             # hatchlings waiting to be released
var completed := 0           # expeditions finished
var unlocked := {}           # tech id -> true
var project := {}            # the running project: {"id", "left", "total"}, or empty
var projects_done := 0

var _lab_progress := 0.0


func _ready() -> void:
	for sp: String in Game.SPECIES:
		genome[sp] = 0.0
		fossils[sp] = 0
	genome["edmontosaurus"] = 1.0


func to_dict() -> Dictionary:
	return {"fossils": fossils, "genome": genome, "expeditions": expeditions, "eggs": eggs, "ready": hatchlings, "completed": completed,
		"unlocked": unlocked.keys(), "project": project, "projects_done": projects_done}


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
	projects_done = int(d.get("projects_done", 0))
	unlocked_changed.emit()


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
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
			Game.post("A %s has hatched and is ready to release (Research panel)." % Game.SPECIES[egg["species"]]["name"], "good")
	if not project.is_empty():
		project["left"] = float(project["left"]) - dt
		if float(project["left"]) <= 0.0:
			_finish_project()
	var labs := Game.count_buildings("lab")
	if labs > 0 and fossils_waiting() > 0:
		_lab_progress += dt * labs / Game.LAB_TIME
		while _lab_progress >= 1.0 and fossils_waiting() > 0:
			_lab_progress -= 1.0
			_process_fossil()
	else:
		_lab_progress = 0.0


func fossils_waiting() -> int:
	var n := 0
	for sp: String in fossils:
		n += int(fossils[sp])
	return n


func can_hatch(sp: String) -> bool:
	return float(genome.get(sp, 0.0)) >= Game.HATCH_GENOME


func ready_count(sp: String) -> int:
	return hatchlings.count(sp)


# --- Expeditions -------------------------------------------------------------

## Why an expedition can't be sent, or "" if it can.
func send_problem(site: String) -> String:
	if expeditions.size() >= MAX_EXPEDITIONS:
		return "Both dig teams are already out."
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
	Game.post("A dig team has left for %s." % info["name"])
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
	for k in randi_range(finds.x, finds.y):
		var roll := randi() % total_w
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


func _process_fossil() -> void:
	# Work on whichever species is closest to its next milestone.
	var best := ""
	var best_g := -1.0
	for sp: String in fossils:
		if int(fossils[sp]) > 0 and float(genome[sp]) > best_g:
			best_g = float(genome[sp])
			best = sp
	if best == "":
		return
	fossils[best] = int(fossils[best]) - 1
	if float(genome[best]) >= 1.0:
		Game.earn(int(1000 * float(Game.SPECIES[best]["rarity"])), "Research")
		return
	var before := float(genome[best])
	genome[best] = minf(1.0, before + 0.25 / float(Game.SPECIES[best]["rarity"]))
	if before < Game.HATCH_GENOME and float(genome[best]) >= Game.HATCH_GENOME:
		Game.post("%s genome is %d%% complete: it can now be hatched!" % [Game.SPECIES[best]["name"], int(float(genome[best]) * 100.0)], "good")
	elif float(genome[best]) >= 1.0:
		Game.post("%s genome is complete." % Game.SPECIES[best]["name"], "good")


# --- Park development ---------------------------------------------------------

## Whether a building type or tool may be used (see Game.TECH).
func is_unlocked(key: String) -> bool:
	var id := Game.tech_for(key)
	return id == "" or unlocked.has(id)


func unlock_all() -> void:
	for id: String in Game.TECH:
		unlocked[id] = true
	unlocked_changed.emit()


## Why a project can't be started, or "" if it can.
func project_problem(id: String) -> String:
	var info: Dictionary = Game.TECH[id]
	if unlocked.has(id):
		return "Already done."
	if not project.is_empty():
		return "%s is already under way: one project at a time." % Game.TECH[project["id"]]["name"]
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
	project = {"id": id, "left": total, "total": total}
	Game.post("Work has started on %s." % info["name"])
	return true


func _finish_project() -> void:
	var id := String(project["id"])
	project = {}
	unlocked[id] = true
	projects_done += 1
	Game.post("Research complete: %s. You can now build: %s." % [Game.TECH[id]["name"], ", ".join(Game.tech_unlock_names(id))], "good")
	unlocked_changed.emit()


# --- Hatching ----------------------------------------------------------------

## Why an egg can't be started, or "" if it can.
func hatch_problem(sp: String) -> String:
	if not can_hatch(sp):
		return "Genome is only %d%% complete (needs %d%%)." % [int(float(genome[sp]) * 100.0), int(Game.HATCH_GENOME * 100.0)]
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
	Game.post("A %s egg is incubating." % Game.SPECIES[sp]["name"])
	return true


## Removes one waiting hatchling of this species. False if there is none.
func take_ready(sp: String) -> bool:
	var i := hatchlings.find(sp)
	if i < 0:
		return false
	hatchlings.remove_at(i)
	return true
