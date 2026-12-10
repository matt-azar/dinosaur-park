class_name Plot
extends Node3D
## The island's story (Matt, 2026-12-10; `Game.plot`): the owner's journal,
## the story goals the staff's stories lead to, and the long business with
## the white tyrannosaur (`Titan`).
##
## Journal: `journal` is a list of entries `{day, time, title, text}` written
## as the owner's own thoughts (`write`), saved. An entry is written when a
## staff character has told the whole of a story (the character's `journal`
## text in assets/staff/*.json), when a clue is heard and at every event
## below. `unread` is the dock's badge.
##
## Goals: `quests` (id > "open" | "done", in the order they came up) are
## shown in the Goals window under "Story" (`quest_lines`). They start from
## what a staff character says (`heard`, called for every line the owner
## hears) and are checked once a second (`_check`).
##   sea     Rupert left the sea: his Resort Hotel within SEA_NEAR cells of
##           it (the player moves the building). Then `sea_done`: Rupert is
##           grateful from then on and his hotel earns ROOM_BONUS more.
##   noises  Rupert's log, Silas's tracks or Horatio's sighting: a tooth lies
##           on empty ground (`tooth`, a cell) and the goal says roughly
##           where. The owner picks it up on foot (`near_tooth`, `find_tooth`).
##   read    show the tooth to Ansel at the Fossil Lab.
##   seen    hear both Silas's and Horatio's accounts to the end.
##   nights, log, choice, line, chase: the stages below.
##
## The white tyrannosaur (Matt, 2026-12-10: a wise old animal that would
## rather live in peace away from the park, provoked by its growth): `stage`
##   0 nothing yet.
##   1 from the tooth: at night (each `Game.day_started`) there is a chance
##     of an incident, `night_chance`, which grows with every one and is
##     halved after a day on which nothing was built: a herbivore is gone
##     from its exhibit without a trace (never the last of its species), or
##     a few sections of an exhibit's fence lie flat.
##   2 after INCIDENTS_TO_LOG of them: Rupert has it in his log (his m2).
##   3 the choice (`decide`, the Goals window's buttons), nights going on.
##     Peace: a fence that cuts the island in two with a Livestock Feeder
##     switched on beyond it (`line_status`), which makes stage 6 whether or
##     not the button was pressed. The hunt: stage 4.
##   6 peace: no more nights and no visits. Building beyond the line, losing
##     the fence or the feeder is a breach (`_watch_line`): put right before
##     the next morning or The Chase begins.
##   4 The Chase, three mornings running (`_chase_morning`, `chase_day`): he
##     comes with the wounds of the days before (`moby_health`), on the first
##     two days he turns away at two thirds and one third of his health
##     (`Titan.summon_chase`), on the third he makes for the headquarters and
##     stays twice as long.
##   5 over: brought to nothing on the third day he does not die: he tears
##     the headquarters down and runs for the wilds (`flags.beaten`), and
##     whether he lives is never said. Or he
##     walked away alive (`flags.escaped`). Either way he never comes again.
## Conditions the staff's lines go by: `holds`.

const SEA_NEAR := 10            # cells from Rupert's hotel to the sea
const ROOM_BONUS := 0.1         # more room income at his hotel once he is by the sea
const TOOTH_REACH := 3.2        # metres from which the owner picks the tooth up
const INCIDENTS_TO_LOG := 3
const CHANCE_FIRST := 0.14      # an incident a night at first: about one night in seven
const CHANCE_STEP := 0.11       # more with every incident
const CHANCE_MOST := 0.8
const QUIET := 0.5              # of that chance after a day on which nothing new was built
const WILD_SHARE := 0.25        # of the island's land the wild side of the line must be
const STRANGER := "elijah"      # the ragged man at the gate (assets/staff/story.json)
const STRANGER_DAY := 2         # the first day he stands there
const STRANGER_REACH := 2.6     # metres from which the owner speaks to him
const SHUT_TEXT := "The park stays closed while Rachel's son is missing. It opens again when the fence and the peace offering stand, or when The Chase is over."
const WITNESSES: Array[String] = ["silas:z", "horatio:z"]

const QUEST_TITLES := {
	"sea": "Rupert misses the sea",
	"noises": "Noises in the night",
	"read": "The tooth",
	"seen": "Who else has seen it",
	"starbuck": "What Starbuck knows",
	"nights": "Something comes at night",
	"log": "Rupert's log",
	"counsel": "Starbuck's counsel",
	"choice": "The choice",
	"line": "The line",
	"rachel": "Rachel's son",
	"chase": "The Chase",
}

var journal: Array[Dictionary] = []
var unread := 0
var quests := {}                # id -> "open" | "done", in the order they came up
var flags := {}
var stage := 0
var incidents := 0
var tooth := ParkMap.NO_CELL
var last_talk := {}             # character id -> the day the owner last spoke to them
var chase_day := 0              # 1 to 3 while The Chase runs
var moby_health := Titan.MAX_HEALTH   # what he has left between the days of The Chase
var built := 0                  # buildings and fence sections the park had on the last night looked at
var wild := ParkMap.NO_CELL      # a cell of Moby's side of the line, from the last time the peace held
var wild_size := 0              # and how many cells that side had
var grew := true                # whether the park had grown that day

var _rng := RandomNumberGenerator.new()
var _tick := 0.0
var _tooth_node: MeshInstance3D
var _stranger: Node3D           # the ragged man at the gate, while he stands there
var _stranger_body: MultiMeshInstance3D
var _slow := 0
var _wild_cells := PackedInt32Array()   # his side's cells when the peace last held (not saved)
var _epilogue := false          # the morning after it died is still to be written


func _ready() -> void:
	_rng.randomize()
	Game.day_started.connect(_on_day)


func active() -> bool:
	return not Game.reserve and Game.exercise == null


# --- Journal ---------------------------------------------------------------

func write(title: String, text: String) -> void:
	journal.append({"day": Game.day, "time": Game.day_time, "title": title, "text": text})
	unread += 1
	Game.post("New journal entry: %s." % title, "info", true)


func mark_read() -> void:
	unread = 0


# --- What the staff say ------------------------------------------------------

## Whether a condition of the story holds (the `when` of a staff line).
static func holds(word: String) -> bool:
	var p := Game.plot
	if p == null or not p.active():
		return false
	match word:
		"tooth":
			return p.flags.has("tooth")
		"warned":
			return p.flags.has("warned")
		"logged":
			return p.stage == 2 and p.flags.has("logged")
		"sea_done":
			return p.flags.has("sea_done")
		"arc2":
			return p.stage == 2
		"decide":
			return p.stage == 3
		"hunt":
			return p.stage == 4 and Game.titan != null and Game.titan.active()
		"chase":
			return p.stage == 4
		"lost":
			return p.stage == 7
		"search":
			return p.stage == 6 and p.flags.has("rachel")
		"peace":
			return p.stage == 6
		"over":
			return p.stage == 5
		"beaten":
			return p.stage == 5 and p.flags.has("beaten")
	return false


## The owner has just heard line `node` of character `id`.
static func heard(id: String, node: String) -> void:
	var p := Game.plot
	if p == null or not p.active():
		return
	p.last_talk[id] = Game.day
	p._heard(id, node)


func _heard(id: String, node: String) -> void:
	var c := StaffStory.character(id)
	var key := "%s:%s" % [id, node]
	if node == "z" and c.has("journal") and not flags.has("told:" + id):
		flags["told:" + id] = true
		write(String(c["name"]), String(c["journal"]))
	match key:
		"rupert:b1":
			_open_sea()
		"rupert:a1":
			if not flags.has("clue:rupert"):
				flags["clue:rupert"] = true
				write("Rupert's log", "Rupert keeps a log of the noises the park makes at night. The strangest entry is from the last storm season. Something very large, far off to the north, answering the thunder. None of ours. He locked the front door.")
			_open_noises()
		"silas:c":
			if not flags.has("clue:silas"):
				flags["clue:silas"] = true
				write("Tracks", "Silas has found tracks in the wilds that he could not put a name to. Too big, and too far apart. He does not write those in the log.")
		"silas:z", "horatio:z", "elijah:z":
			_open_noises()
		"jericho:z":
			if not flags.has("clue:jericho") and stage > 0:
				flags["clue:jericho"] = true
				write("The water", "Jericho saw the water bulge over something large off the rocks. I had put it down to a fish story. I am less sure tonight.")
		"ansel:m1":
			if quests.get("read", "") != "done":
				_done("read")
				write("What the tooth says", "Ansel read the tooth like a diary. A tyrannosaur, half again the size of any on record. Shed, not dug up, perhaps last season. A very old animal, still alive, with a new tooth coming in. He did not ask where I found it. I think he would rather not know.")
		"silas:g2":
			# Silas sends the owner on (Matt, 2026-12-10): Starbuck spoke of it
			# years ago and was laughed at.
			if not flags.has("warned") and not quests.has("starbuck"):
				_open("starbuck")
				write("Silas sends me on", "Silas would not say more until I had seen Starbuck. The best ranger he ever worked with, he says, and the one the others follow. Starbuck told him years ago that something lived out there. Silas laughed at him. He is not laughing now.")
		"starbuck:m4":
			_warned()
		"rupert:m2":
			# The log is the evidence. Starbuck is the one who lays out the
			# choice (Matt, 2026-12-10).
			if stage == 2 and not flags.has("logged"):
				flags["logged"] = true
				_done("log")
				_open("counsel")
				write("The log", "Rupert laid his log beside my building records. Every night it came followed a day we built further out. It is not hunting us. It is showing us where the edge is. Rupert says what to do about that is not a night clerk's business. He told me to take it to Starbuck.")
		"starbuck:m5":
			if stage == 2 and flags.has("logged"):
				stage = 3
				_done("counsel")
				_open("choice")
				write("The choice", "Starbuck heard me out and gave me two roads. Peace: a fence from shore to shore, a feeder beyond it as an offering, and nothing of mine past that line, ever. Or The Chase: three days with the gun on the helicopter. Moby was here first, and he is old, and he would rather be left alone. Starbuck will fly either road. He asked me to choose the first.")
	if key in WITNESSES and quests.get("seen", "") == "open":
		_check_seen()


func _open(id: String) -> void:
	if quests.has(id):
		return
	quests[id] = "open"
	Game.post("New story goal: %s. See the Goals window." % QUEST_TITLES[id], "info")


func _done(id: String) -> void:
	if quests.get(id, "") == "done":
		return
	quests[id] = "done"
	Game.post("Story goal complete: %s." % QUEST_TITLES[id], "good")


func _open_sea() -> void:
	if quests.has("sea"):
		return
	if rupert_by_sea():
		# He can hear it already: nothing to ask of the owner.
		quests["sea"] = "done"
		flags["sea_done"] = true
		write("Rupert and the sea", "Rupert spent twenty years at sea and misses it. But his desk stands close enough to hear the surf through the lobby window. He says that is why he took the job. I am glad I built the hotel where I did.")
		return
	_open("sea")
	write("Rupert and the sea", "Rupert spent twenty years at sea, until satellites took his job. A hotel desk is the nearest thing to a radio room, he says. But he cannot hear the water from this one. If I moved the Resort Hotel down by the shore, he could. It would cost me. I think I will do it anyway.")


func _open_noises() -> void:
	if quests.has("noises"):
		return
	tooth = _tooth_cell()
	if tooth == ParkMap.NO_CELL:
		return
	_open("noises")
	_show_tooth()
	write("Into the wilds", "Too many careful people on this island have heard or seen something they cannot name, out where nobody goes. I am going to look at the empty country myself, on foot.")


# --- The stranger at the gate ------------------------------------------------

## Whether the ragged man stands at the gate: from the park's second day
## until the nights are in Rupert's log (Matt, 2026-12-10: cryptic warnings
## early on).
func stranger_wanted() -> bool:
	return active() and stage < 2 and Game.day >= STRANGER_DAY and Game.map.in_bounds(Game.map.entrance_cell) \
			and StaffStory.character(STRANGER).size() > 0


## The figure the owner speaks to (null when he is not there).
func stranger() -> Node3D:
	return _stranger


func near_stranger(p: Vector3) -> bool:
	return _stranger != null and Vector2(p.x - _stranger.position.x, p.z - _stranger.position.z).length() < STRANGER_REACH


## What the talk panel calls him: he gives his name only with his last line.
func stranger_name() -> String:
	return String(StaffStory.character(STRANGER)["name"]) if flags.has("told:" + STRANGER) else "A ragged stranger"


## A free cell of open ground beside the gate, a little out of the guests' way.
func _stranger_cell() -> Vector2i:
	var map := Game.map
	var gate := map.entrance_cell
	var best := ParkMap.NO_CELL
	var best_d := INF
	for dz in range(-5, 6):
		for dx in range(-5, 6):
			var c := gate + Vector2i(dx, dz)
			var d := Vector2(dx, dz).length()
			if d < 2.5 or d >= best_d or not map.in_bounds(c) or not map.is_walkable(c):
				continue
			var i := map.idx_v(c)
			if map.path[i] != 0 or map.road[i] != 0 or map.tree[i] != 0 or map.building_at(c) != null:
				continue
			var r := map.region_of(c)
			if r >= 0 and map.is_exhibit(r):
				continue
			best = c
			best_d = d
	return best


func _show_stranger() -> void:
	var want := stranger_wanted()
	if want == (_stranger != null):
		return
	if not want:
		_stranger.queue_free()
		_stranger = null
		return
	var c := _stranger_cell()
	if c == ParkMap.NO_CELL:
		return
	# An old man in drab clothes: nothing of him is rolled, so he is the
	# same man every day and in every park.
	var types := Person.types_for("Senior", "m")
	var who := NpcProfile.new(int(types[0]), null, true)
	who.look = Vector4i(0, 0, 1, Person.HAIR_GREY)
	_stranger = Node3D.new()
	_stranger_body = Person.single(who.variant, who.look)
	_stranger_body.scale = Vector3(0.94, 1.02, 0.94)
	_stranger.add_child(_stranger_body)
	add_child(_stranger)
	var p := Game.map.cell_center(c)
	_stranger.position = Vector3(p.x, Game.terrain.height_at(p.x, p.z), p.z)
	var gate := Game.map.cell_center(Game.map.entrance_cell)
	# He looks away from the gate, out at the fences.
	_stranger.set_meta("yaw", atan2(p.x - gate.x, p.z - gate.z))
	_stranger.rotation.y = float(_stranger.get_meta("yaw"))


# --- Rupert and the sea ------------------------------------------------------

## Whether the hotel Rupert works in stands within SEA_NEAR cells of the sea.
func rupert_by_sea() -> bool:
	var b := StaffStory.at_work("rupert")
	if b == null:
		return false
	var map := Game.map
	if map.sea.size() != map.n * map.n:
		return false
	for z in range(maxi(0, b.origin.y - SEA_NEAR), mini(map.n, b.origin.y + b.size.y + SEA_NEAR)):
		for x in range(maxi(0, b.origin.x - SEA_NEAR), mini(map.n, b.origin.x + b.size.x + SEA_NEAR)):
			if map.sea[z * map.n + x] != 0:
				return true
	return false


## What Rupert's hotel earns on top of `amount` of room income.
static func room_bonus(b: Building, amount: int) -> int:
	var p := Game.plot
	if p == null or not p.flags.has("sea_done") or b.persona != "rupert":
		return 0
	return int(round(amount * ROOM_BONUS))


# --- The tooth ---------------------------------------------------------------

## Dry open ground far from everything built and every animal, in the north
## of the island when there is any (Rupert's log and Horatio both say north).
func _tooth_cell() -> Vector2i:
	var map := Game.map
	var keep: Array[Vector3] = []
	if map.in_bounds(map.entrance_cell):
		keep.append(map.cell_center(map.entrance_cell))
	for b in Game.buildings:
		keep.append(b.center())
	for d in Game.dinosaurs:
		if not d.dead:
			keep.append(d.position)
	var best := ParkMap.NO_CELL
	var best_score := -INF
	for k in 500:
		var c := Vector2i(_rng.randi_range(6, map.n - 7), _rng.randi_range(6, map.n - 7))
		var i := map.idx_v(c)
		if map.is_water(c) or map.building_at(c) != null or map.tree[i] != 0 or not map.is_walkable(c):
			continue
		if map.path[i] != 0 or map.road[i] != 0:
			continue
		var r := map.region_of(c)
		if r >= 0 and map.is_exhibit(r):
			continue
		var p := map.cell_center(c)
		var near := INF
		for q in keep:
			near = minf(near, Vector2(p.x - q.x, p.z - q.z).length())
		# Far from everything, and rather north than south.
		var score := minf(near, 160.0) + 60.0 * float(c.y) / float(map.n)
		if score > best_score:
			best_score = score
			best = c
	return best


func _show_tooth() -> void:
	if _tooth_node != null:
		_tooth_node.queue_free()
		_tooth_node = null
	if tooth == ParkMap.NO_CELL or flags.has("tooth"):
		return
	# A curved fang standing half out of the ground, as long as a forearm
	# and then some: big enough to see from a few steps off.
	var mb := MeshBuilder.new()
	var ivory := Color(0.93, 0.9, 0.8)
	var at := Vector3(0, -0.15, 0)
	var lean := 0.35
	var r := 0.2
	for k in 5:
		var basis := Basis(Vector3.RIGHT, lean)
		var top := r * (0.78 if k < 4 else 0.05)
		mb.add_cylinder(Transform3D(basis, at), r, top, 0.3, 8, ivory.darkened(0.04 * (4 - k)), k == 0)
		at += basis.y * 0.3
		lean += 0.16
		r = top
	_tooth_node = MeshInstance3D.new()
	_tooth_node.mesh = mb.commit()
	_tooth_node.material_override = Looks.world()
	add_child(_tooth_node)
	var p := Game.map.cell_center(tooth)
	_tooth_node.position = Vector3(p.x, Game.terrain.height_at(p.x, p.z), p.z)
	_tooth_node.rotation.y = float(hash(tooth) % 628) / 100.0


## Whether the owner, standing at `p`, can pick the tooth up.
func near_tooth(p: Vector3) -> bool:
	if tooth == ParkMap.NO_CELL or flags.has("tooth") or _tooth_node == null:
		return false
	var q := _tooth_node.position
	return Vector2(p.x - q.x, p.z - q.z).length() < TOOTH_REACH


func find_tooth() -> void:
	if flags.has("tooth"):
		return
	flags["tooth"] = true
	_show_tooth()
	_done("noises")
	stage = maxi(stage, 1)
	write("The tooth", "I found it standing half out of the ground in the empty country. A tooth longer than my forearm, white, and sharp along both edges. It is no fossil. Nothing in my exhibits has teeth this size. The Fossil Lab should see it, and I want to hear what Silas and Horatio have to say.")
	_open("read")
	_open("seen")
	_check_seen()


## Starbuck has named it and warned the owner (Matt, 2026-12-10): nothing
## comes in the night before this.
func _warned() -> void:
	if flags.has("warned") or not flags.has("tooth"):
		return
	flags["warned"] = true
	quests.erase("starbuck")
	quests["starbuck"] = "open"
	_done("starbuck")
	write("Moby", "Starbuck has a name for it. Moby. A white tyrannosaur, twice the size of anything I will ever hatch, and old. The old hands knew of him long before the park. Starbuck says every fence I push further out is an insult to him, and that if I keep building he will come. I have a park to build. I wrote the name down all the same.")
	_open("nights")


func _check_seen() -> void:
	if quests.get("seen", "") != "open" or _seen_count() < WITNESSES.size():
		return
	_done("seen")
	write("Three accounts", "Silas has its tracks and a scrap of white hide. Horatio saw it walk the north shore years before the park. Rupert hears it answer the thunder. Three careful people, and one animal. This island had a tenant before I came.")


func _seen_count() -> int:
	var n := 0
	for w in WITNESSES:
		var part := w.split(":")
		if StaffStory.has_heard(part[0], part[1]):
			n += 1
	return n


## Where the tooth lies, in words, from the park's gate (or the middle of the
## island before there is one).
func tooth_hint() -> String:
	var map := Game.map
	var from := map.cell_center(map.entrance_cell) if map.in_bounds(map.entrance_cell) else map.cell_center(Vector2i(map.n / 2, map.n / 2))
	var to := map.cell_center(tooth)
	var dist := Vector2(to.x - from.x, to.z - from.z).length()
	return "about %s to the %s of %s" % [Units.dist(maxf(dist, 50.0), false, 50), ParkMap.compass(to.x - from.x, to.z - from.z),
		"the park entrance" if map.in_bounds(map.entrance_cell) else "the middle of the island"]


# --- The nights --------------------------------------------------------------

func night_chance() -> float:
	if stage < 1 or stage > 3 or not flags.has("warned"):
		return 0.0
	return minf(CHANCE_MOST, CHANCE_FIRST + CHANCE_STEP * incidents) * (1.0 if grew else QUIET)


func _on_day(_day: int) -> void:
	if not active():
		return
	if journal.is_empty() and Game.day > 3:
		# A park older than the journal (a save from before it, the showcase park).
		write("A late start", "I have run this park for %d days and written none of it down. I mean to start now, with what happens on this island and what the people who work here tell me." % (Game.day - 1))
	elif journal.is_empty():
		write("Day one", "The investors paid for an office and a gate. The rest is up to me. I mean to write down what happens on this island, and what the people who work here tell me.")
	if _epilogue:
		_epilogue = false
		write("A quiet night", "The first quiet night. Nothing in Rupert's log. Every animal was at its fence this morning. I kept the tooth. " + ("I found it in what is left of my office." if flags.has("beaten") else "It is on my desk at headquarters."))
	# He minds the park growing: a day with nothing new built is a quieter night.
	var now := Game.buildings.size() + Game.map.all_fence_edges().size()
	grew = now > built
	built = now
	if stage >= 2 and flags.has("told:" + STRANGER) and not flags.has("stranger_gone"):
		flags["stranger_gone"] = true
		write("Gone from the gate", "The ragged man has not been at the gate since the nights began. Dave asked the bus drivers. None of them ever carried him, on or off the island.")
	if Game.titan != null and Game.titan.active():
		return
	if stage == 6 and flags.has("breach"):
		flags.erase("breach")
		flags["final"] = true
		write("Reversal", "I crossed my own line. He waited one night for me to think better of it, and I did not. Rupert heard him at first light, coming. Starbuck says there will be no second line. An animal that old does not take a man's word twice."
			+ (" He has brought the helicopter back from the search. I did not ask him to. He knew." if flags.has("rachel") else ""))
		_start_chase()
	if stage == 4:
		_chase_morning()
	elif _rng.randf() < night_chance():
		incident()


## Something happens in the night: an animal gone or a fence down, whichever
## the park allows (`kind` "vanish" or "fence" forces one, for tests).
## Returns what happened ("" for nothing).
func incident(kind := "") -> String:
	var order: Array[String] = ["vanish", "fence"]
	if kind != "":
		order = [kind]
	elif _rng.randf() < 0.5:
		order.reverse()
	for what in order:
		var done := _vanish() if what == "vanish" else _flatten()
		if done:
			incidents += 1
			if stage == 1 and incidents >= INCIDENTS_TO_LOG:
				stage = 2
				_done("nights")
				_open("log")
				write("Not passing through", "That is %d nights now. It is not passing through. It is circling the park, and it comes closer each time. Rupert has every one of those nights in his log. I should hear what else is in it." % incidents)
			return what
	return ""


## A herbivore is gone from its exhibit, never the last of its species.
func _vanish() -> bool:
	var map := Game.map
	var count := {}
	for d in Game.dinosaurs:
		if not d.dead:
			count[d.species] = int(count.get(d.species, 0)) + 1
	var open: Array[Dinosaur] = []
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.loose or String(d.data.get("diet", "")) != "herbivore" or int(count[d.species]) < 2:
			continue
		var r := d.exhibit_region()
		if r >= 0 and map.is_exhibit(r):
			open.append(d)
	if open.is_empty():
		return false
	var d: Dinosaur = open[_rng.randi() % open.size()]
	var name := d.display_name
	d.remove()
	Game.post("%s is gone from its exhibit. It was there at dusk. The fence is whole, and there is no carcass." % name, "warn")
	if not flags.has("first_vanish"):
		flags["first_vanish"] = true
		write("Gone in the night", "%s was gone from its exhibit this morning. The fence is whole. There is no carcass and no blood. The rangers found nothing but flattened grass. I know what took it. I do not know how it got in and out." % name)
	else:
		write("Another one gone", "%s is gone, the same way. Nothing left behind. That makes %d nights it has come, and they are closer together." % [name, incidents + 1])
	return true


## A few sections of an exhibit's fence lie flat, on the side furthest from
## the buildings. Early on it spares the carnivores' exhibits.
func _flatten() -> bool:
	var map := Game.map
	var regions := {}
	for d in Game.dinosaurs:
		if d.dead or d.loose:
			continue
		var r := d.exhibit_region()
		if r >= 0 and map.is_exhibit(r):
			var meat := String(d.data.get("diet", "")) != "herbivore"
			regions[r] = bool(regions.get(r, false)) or meat
	var pick: Array[int] = []
	for r: int in regions:
		if incidents >= 2 or not bool(regions[r]):
			pick.append(r)
	if pick.is_empty():
		for r: int in regions:
			pick.append(r)
	if pick.is_empty():
		return false
	var region := pick[_rng.randi() % pick.size()]
	var fence := map.region_fence(region)
	var standing: Array[Vector3i] = []
	for e in fence:
		if map.edge_hp(e) > 0.0:
			standing.append(e)
	if standing.is_empty():
		return false
	# The section furthest from anything built, of a dozen tried.
	var best := standing[0]
	var best_d := -1.0
	for k in 12:
		var e: Vector3i = standing[_rng.randi() % standing.size()]
		var p := map.edge_midpoint(e)
		var near := INF
		for b in Game.buildings:
			var c := b.center()
			near = minf(near, Vector2(p.x - c.x, p.z - c.z).length_squared())
		if near > best_d:
			best_d = near
			best = e
	var want := mini(5, 2 + incidents / 2)
	var at := map.edge_midpoint(best)
	standing.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return map.edge_midpoint(a).distance_squared_to(at) < map.edge_midpoint(b).distance_squared_to(at))
	var gone := 0
	for e in standing:
		if gone >= want:
			break
		map.remove_fence(e, true)
		gone += 1
	Game.post("%d sections of an exhibit's fence were flattened in the night. They were pushed down from outside, posts and all." % gone, "alert")
	if not flags.has("first_fence"):
		flags["first_fence"] = true
		write("Fence down", "%d sections of fence lay flat on the ground this morning. Not cut. Pushed down from outside, posts and all. The mechanics keep looking at me as if I should explain it." % gone)
	else:
		write("Fence down again", "More fence flattened in the night, %d sections this time. That makes %d nights it has come. It is learning where the park is soft." % [gone, incidents + 1])
	return true


# --- The choice ----------------------------------------------------------------

## The wild side of a line across the island: a region no guest path
## reaches, at least WILD_SHARE of the island's land, with none of the
## park's dinosaurs and no building in it but Livestock Feeders. Returns
## {"split": there is such a region, "feeder": one has a feeder switched on,
## "region": that one (-1 if none)}.
func line_status() -> Dictionary:
	var map := Game.map
	map.ensure_regions()
	var land := 0
	for r: int in map.region_cells:
		land += map.region_size(r)
	var taken := {}
	var fed := {}
	for b in Game.buildings:
		var feeder := Livestock.is_feeder(b)
		if feeder and not b.feeder_on:
			continue
		for c in map.access_cells(b, "dino"):
			var r := map.region_of(c)
			if r < 0:
				continue
			if feeder:
				fed[r] = c
			else:
				taken[r] = true
	for d in Game.dinosaurs:
		if not d.dead:
			taken[d.exhibit_region()] = true
	var out := {"split": false, "feeder": false, "region": -1, "cell": Vector2i(-1, -1)}
	for r: int in map.region_cells:
		if taken.has(r) or map.is_region_public(r) or map.region_size(r) < land * WILD_SHARE:
			continue
		out["split"] = true
		if fed.has(r):
			out["feeder"] = true
			out["region"] = r
			out["cell"] = fed[r]
	return out


## The owner's choice at stage 3 (the Goals window's buttons): the line, or the hunt.
func decide(peace: bool) -> void:
	if stage != 3 and stage != 7:
		return
	if stage == 7:
		# The second choice, after the first day of The Chase: Rachel's son is
		# lost and there is one helicopter.
		_done("rachel")
		if peace:
			stage = 3
			flags["turned"] = true
			flags["line"] = true
			_open("line")
			write("Turning back", "I have turned back. The helicopter went north at first light with Starbuck flying and Rachel beside him. I am putting up the line. A fence from shore to shore, and a feeder beyond it. He is wounded and I do not know whether he will take it. I do not know whether they will find the boy. I know which of the two I could not have lived with.")
		else:
			flags["gave_up"] = true
			write("Called off", "I have called off the search. There is one helicopter, and tomorrow it hunts. Starbuck asked me to say it to Rachel myself. I did. She did not shout. She asked me his name, so that I would know it. I will not write it here.")
			stage = 4
		return
	if peace:
		if not quests.has("line"):
			flags["line"] = true
			_done("choice")
			_open("line")
			write("A line", "I will draw the line. A fence from shore to shore at the edge of what we have built, and a Livestock Feeder beyond it for him. Then we keep to our side. It will cost a great deal of fence. It will cost less than the other way.")
		return
	_done("choice")
	quests.erase("line")
	flags.erase("line")
	if flags.has("rachel"):
		# He turned back for the search once, and now hunts after all.
		flags.erase("turned")
		flags["gave_up"] = true
		write("Called off", "I have brought the helicopter back. The line is not finished and I am not going to finish it. Starbuck landed without a word and went to fuel the gun. Rachel was still in the seat beside him. Nobody has found the boy, and from tomorrow nobody is looking.")
		stage = 4
		_open("chase")
		return
	write("The hunt", "I have decided to hunt him. Silas says it will take three days, and Starbuck says I should not do it at all. Rupert said nothing and opened the log at a clean page. We start at first light.")
	_start_chase()


## The night after the first day of The Chase a guest's son is missing in the
## wilds (Matt, 2026-12-10: the mother is Rachel). There is one helicopter:
## it hunts or it searches. The owner may turn back, once (stage 7), unless
## he has already broken a peace (`flags.final`): then nobody asks him.
func _rachel() -> void:
	if flags.has("rachel"):
		return
	flags["rachel"] = true
	_shut()
	if flags.has("final"):
		flags["gave_up"] = true
		write("Rachel", "A boy of nine ran from the gate when Moby came, out through a gap in the fence and into the wilds. His mother is Rachel. She came to my office and asked for the helicopter. I had a line once that I could have gone back to. I broke it. He is coming again in the morning whatever I do, and the helicopter is all that stands between him and the park. I told her no.")
		Game.post("A guest's son is lost in the wilds. The helicopter cannot be spared to search for him.", "alert")
		return
	stage = 7
	_open("rachel")
	write("Rachel", "A boy of nine ran from the gate when Moby came, out through a gap in the fence and into the wilds. His mother is Rachel. She came to my office tonight and asked for the helicopter. There is one helicopter. It hunts or it searches. Starbuck says Moby will hold off while he licks his wounds, and that this is my last chance to turn back.")
	Game.post("A guest's son is lost in the wilds. Search for him, or go on with The Chase. Choose in the Goals window.", "alert")


func _make_peace() -> void:
	stage = 6
	var st := line_status()
	wild = st["cell"]
	wild_size = Game.map.region_size(st["region"]) if int(st["region"]) >= 0 else 0
	flags.erase("line_down")
	_reopen()
	flags.erase("breach")
	quests["choice"] = "done"
	if quests.has("rachel"):
		quests["rachel"] = "done"
	if quests.has("chase"):
		quests["chase"] = "done"
	if not quests.has("line"):
		quests["line"] = "open"
	_done("line")
	if flags.has("rachel"):
		write("The line", "The fence runs from shore to shore, and the feeder stands on his side of it. This morning two of the goats were gone from it. That is all the answer I will get, and it is enough. Starbuck flies north of the line every day at first light. Rachel has taken a room at the hotel and meets the helicopter every evening. I have stopped asking him what he saw. He would tell me.")
		return
	write("The line", "The fence runs from shore to shore now, and the feeder stands on his side of it. Everything beyond the wire is his. I have told Dave that nothing of ours crosses it, ever. I think Moby and I have an understanding. He is old, and he was here first, and all he ever wanted was for us to stop.")


## While the peace holds: the line must stand, the feeder must stay, and
## nothing of the park's may be built beyond it. Only what the owner does
## counts (Matt, 2026-12-10): a section of the line destroyed by a storm or
## an animal is no breach, and nothing is held against him until it is
## mended (`flags.line_down`). A breach is told with its cause
## (`breach_cause`), and the owner has until the next morning to put it right.
func _watch_line() -> void:
	var st := line_status()
	var ok: bool = st["feeder"]
	if ok:
		wild = st["cell"]
		wild_size = Game.map.region_size(st["region"])
		_wild_cells = Game.map.region_cells[st["region"]]
		if flags.has("line_down"):
			flags.erase("line_down")
			Game.post("The fence line is mended. The wild beyond it is Moby's again.", "good")
		if flags.has("breach"):
			flags.erase("breach")
			quests["line"] = "done"
			Game.post("The line stands again, and the wild beyond it is Moby's.", "good")
		return
	if flags.has("breach"):
		return
	if _line_damaged():
		if not flags.has("line_down"):
			flags["line_down"] = true
			Game.post("Part of the fence line is down. That is not your doing, and Moby will not hold it against you. Have the mechanics mend it.", "warn")
		return
	flags.erase("line_down")
	flags["breach"] = true
	quests["line"] = "open"
	Game.post("%s That breaks the peace with Moby. Put it right before morning, or he will take it as your answer." % breach_cause(), "alert")


## The wild side as it is now: the region of the cell remembered from the
## last time the peace held (-1 if that ground is gone).
func wild_region() -> int:
	if wild.x < 0:
		return -1
	Game.map.ensure_regions()
	return Game.map.region_of(wild)


## A destroyed section of fence lies open into the wild side: the line is
## down through no doing of the owner's.
func _line_damaged() -> bool:
	var map := Game.map
	var w := wild_region()
	if w < 0:
		return false
	if map.broken.is_empty():
		return false
	# His side as it was when the peace last held: a destroyed section with
	# one foot in it is a hole in the line. (After loading a park whose line
	# was already down there is no such record: any hole into his side counts.)
	var was := {}
	for i in _wild_cells:
		was[i] = true
	for e: Vector3i in map.broken:
		var cells := map.edge_cells(e)
		if not map.in_bounds(cells[0]) or not map.in_bounds(cells[1]):
			continue
		if map.region_of(cells[0]) != w or map.region_of(cells[1]) != w:
			continue
		if was.is_empty() or was.has(map.idx_v(cells[0])) != was.has(map.idx_v(cells[1])):
			return true
	return false


## What the owner did to break the peace, as a sentence.
func breach_cause() -> String:
	var map := Game.map
	var w := wild_region()
	if w < 0:
		return "You built over the ground you left to Moby."
	if wild_size > 0 and map.region_size(w) > wild_size * 1.05 + 8:
		return "You opened the fence line."
	var on := false
	var off := false
	var stands := ""
	for b in Game.buildings:
		for c in map.access_cells(b, "dino"):
			if map.region_of(c) != w:
				continue
			if not Livestock.is_feeder(b):
				stands = b.display_name()
			elif b.feeder_on:
				on = true
			else:
				off = true
			break
	if stands != "":
		return "The %s stands beyond the line." % stands
	for d in Game.dinosaurs:
		if not d.dead and d.exhibit_region() == w:
			return "%s is beyond the line." % d.display_name
	if map.is_region_public(w):
		return "A guest path now reaches beyond the line."
	if not on:
		return "You switched off the feeder beyond the line." if off else "You removed the feeder beyond the line."
	return "You fenced off the wild side. Less than a quarter of the island is left to Moby."


## Building, moving or releasing something on this cell would break the
## peace: it lies beyond the line. "" or the warning for the tool's hint.
static func warn_beyond(cells: Array, feeder := false) -> String:
	var p: Plot = Game.plot
	if p == null or p.stage != 6 or feeder or p.flags.has("line_down"):
		return ""
	var w := p.wild_region()
	if w < 0:
		return ""
	for c: Vector2i in cells:
		if Game.map.region_of(c) == w:
			return " WARNING: this is beyond the line. It breaks the peace with Moby."
	return ""


## Taking this building away, or switching it off, would break the peace:
## it is the only feeder left on Moby's side.
static func is_offering(b: Building) -> bool:
	var p: Plot = Game.plot
	if p == null or p.stage != 6 or not Livestock.is_feeder(b) or not b.feeder_on:
		return false
	var w := p.wild_region()
	var mine := false
	for o in Game.buildings:
		if not Livestock.is_feeder(o) or not o.feeder_on:
			continue
		for c in Game.map.access_cells(o, "dino"):
			if Game.map.region_of(c) == w:
				if o == b:
					mine = true
				else:
					return false
				break
	return mine


## Taking this fence section down would open the line.
static func is_line(e: Vector3i) -> bool:
	var p: Plot = Game.plot
	if p == null or p.stage != 6:
		return false
	var w := p.wild_region()
	var cells := Game.map.edge_cells(e)
	if w < 0 or cells.size() != 2:
		return false
	return (Game.map.region_of(cells[0]) == w) != (Game.map.region_of(cells[1]) == w)


# --- The Chase ---------------------------------------------------------------

func _start_chase() -> void:
	stage = 4
	chase_day = 0
	if not flags.has("rachel"):
		moby_health = Titan.MAX_HEALTH  # otherwise he still carries the first day's wounds
	quests.erase("chase")
	_open("chase")


func chase_title() -> String:
	return "The Chase\u2014%s Day" % ["First", "Second", "Third"][clampi(chase_day, 1, 3) - 1]


## The morning of a day of The Chase: he comes, carrying the wounds of the
## days before.
func _chase_morning() -> void:
	if Game.titan == null or Game.titan.active():
		return
	chase_day += 1
	if not Game.titan.summon_chase(chase_day, moby_health):
		chase_day -= 1
		return
	match chase_day:
		1:
			write(chase_title(), "First light. Rupert had him on the set before anybody saw him. Then the birds went up all along the tree line, and there he was, white against the green, coming straight for us. I am going up in the helicopter.")
		2:
			write(chase_title(), "He came back by the same road, with yesterday's wounds on him, faster than before. Silas says an animal that comes back to the thing that hurt it has made up its mind. So have I.")
		_:
			write(chase_title(), "The third morning. He did not come for the animals or the fences. He came straight for the headquarters, as if he knew where the trouble started. Today it ends, one way or the other.")
	Game.post("%s. Moby is coming. Take the helicopter up (G arms the gun)." % chase_title(), "alert")


## The giant has come (`Titan.summon`), called or not.
func moby_came() -> void:
	if not active() or stage != 0 or flags.has("visit"):
		return
	flags["visit"] = true
	write("The white one", "A white tyrannosaur as tall as a house came out of the wilds today and went through my park. Nobody on my staff seemed as surprised as I was. Some of them know more than they have told me.")


## He walked away alive.
func moby_left() -> void:
	if stage != 4 or chase_day < 1:
		return
	var hurt := Game.titan.health < moby_health
	moby_health = Game.titan.health
	if chase_day == 1:
		write("First night", "He took the gun for as long as he chose to. Then he turned and walked back into the trees, as if he had somewhere better to be. He is hurt. So is the park. He will be back tomorrow, and so will I." if hurt
			else "He did what he came to do and left. I did not put a mark on him. He will be back tomorrow.")
		_rachel()
	elif chase_day == 2:
		write("Second night", "Twice now he has had enough and left on his own feet. He is bleeding from a dozen places, and he limps. Half my fences are down. Odette asked me tonight which of us I thought was chasing the other. I had no answer." if hurt
			else "He came and went again as he pleased. Odette asked me tonight which of us I thought was chasing the other. I had no answer.")
	elif flags.has("beaten"):
		stage = 5
		_reopen()
		_epilogue = true
		for id: String in quests:
			quests[id] = "done"
		Game.post("Moby has gone back into the wilds. Nobody knows whether he lives.", "warn")
		write("Into the trees", "He is gone into the wilds with three days of wounds on him. Starbuck followed the blood as far as the north ridge and lost it on the rock. There is no body. Rupert has heard nothing since. Silas says an animal hurt like that goes somewhere quiet to die. Starbuck says this one would not give us even that. I am building the headquarters again. Not where it was.")
		_after_rachel()
	else:
		stage = 5
		_reopen()
		flags["escaped"] = true
		_epilogue = true
		quests["chase"] = "done"
		Game.post("Moby has gone back into the wilds. The chase is over, and he is still alive.", "warn")
		write("He would not fall", "Three days, and he would not fall. At the end he stood in the wreck of my park, looked up at the helicopter for a long moment, and walked away. I did not follow. I think he has finished with us. I hope we have finished with him.")
		_after_rachel()


## The third day's gun has brought him to nothing: he does not fall (Matt,
## 2026-12-10), he goes for the headquarters (`Titan.Mode.LAST`).
func moby_beaten() -> void:
	if stage == 4:
		flags["beaten"] = true


func hq_wrecked() -> void:
	if stage != 4:
		return
	write("The headquarters", "He had nothing left. I saw it from the helicopter. The gun had found him a hundred times and he was down on one knee in the road. Then he got up. He never looked at the helicopter again. He went straight through the fences to my headquarters and took it apart, roof to footings, the way a man tears up a letter. Then he ran for the trees.")


## The park is closed from the night the boy goes missing until the line
## and the offering stand or The Chase is over (Matt, 2026-12-10). The
## player cannot open it meanwhile (`Game.set_closed`).
func shut() -> bool:
	return active() and flags.has("rachel") and (stage == 4 or stage == 7 or stage == 3)


func _shut() -> void:
	if not Game.closed:
		flags["shut"] = true    # closed by the story: opened again by it
		Game.set_closed(true)
	Game.post(SHUT_TEXT, "alert")


func _reopen() -> void:
	if flags.has("shut"):
		flags.erase("shut")
		Game.set_closed(false)


## What the hunt cost: the search that was never flown.
func _after_rachel() -> void:
	if not flags.has("gave_up") or flags.has("rachel_left"):
		return
	flags["rachel_left"] = true
	write("The search", "Starbuck took the helicopter north the hour it was over. He flew until dark and found nothing. It had been too many days. Rachel left on the supply boat without a word to me. Starbuck carried her bag down to the jetty. He has not said much to me since either.")


func over() -> bool:
	return stage == 5


# --- Goals -------------------------------------------------------------------

## The story goals for the Goals window: [[text, done]], oldest first.
func quest_lines() -> Array:
	var out := []
	for id: String in quests:
		out.append(["%s: %s" % [QUEST_TITLES[id], _quest_text(id)], String(quests[id]) == "done", quest_targets(id)])
	return out


## Where an open story goal sends the owner, for its "Show me" buttons
## (Matt, 2026-12-10): `[{"label", "pos"}]`. A goal whose point is the
## search (the tooth) has none, and neither has a person not yet at work.
func quest_targets(id: String) -> Array:
	var out := []
	if String(quests.get(id, "")) == "done":
		return out
	match id:
		"sea", "log":
			_target(out, "Show me", StaffStory.at_work("rupert"))
		"starbuck", "counsel":
			_target(out, "Show me", StaffStory.at_work("starbuck"))
		"read":
			_target(out, "Show me", StaffStory.at_work("ansel"))
		"seen":
			for w in WITNESSES:
				var part := w.split(":")
				if StaffStory.has_heard(part[0], part[1]):
					continue
				var who: Dictionary = StaffStory.character(part[0])
				_target(out, "Show me %s" % String(who.get("name", "")).get_slice(" ", 0), StaffStory.at_work(part[0]))
		"line":
			if stage == 6 and flags.has("breach"):
				var w := wild_region()
				for b in Game.buildings:
					if w < 0 or out.size() > 0:
						break
					for c in Game.map.access_cells(b, "dino"):
						if Game.map.region_of(c) == w and (not Livestock.is_feeder(b) or not b.feeder_on):
							_target(out, "Show me", b)
							break
				if out.is_empty() and wild.x >= 0:
					out.append({"label": "Show me", "pos": Game.map.cell_center(wild)})
		"chase":
			if stage == 4 and Game.titan != null and Game.titan.active():
				out.append({"label": "Show me Moby", "pos": Game.titan.global_position})
			elif stage == 4:
				for b in Game.buildings:
					if b.type == "helipad":
						_target(out, "Show me", b)
						break
	return out


func _target(out: Array, label: String, b: Building) -> void:
	if b != null:
		out.append({"label": label, "pos": b.center()})


func _quest_text(id: String) -> String:
	var done := String(quests[id]) == "done"
	match id:
		"sea":
			if done:
				return "Rupert can hear the surf from his desk. His hotel earns %d%% more." % roundi(ROOM_BONUS * 100)
			if StaffStory.at_work("rupert") == null:
				return "Rupert works the night desk of a Resort Hotel. Build one within %s of the sea." % Units.dist(SEA_NEAR * 2, false, 10)
			return "Move Rupert's Resort Hotel to within %s of the sea." % Units.dist(SEA_NEAR * 2, false, 10)
		"noises":
			if done:
				return "You found a giant tooth in the wilds."
			return "Search the empty country on foot, %s." % tooth_hint()
		"read":
			return "Ansel read the tooth." if done else "Show the tooth to Ansel at a Fossil Lab."
		"seen":
			if done:
				return "Silas and Horatio have told you what they saw."
			return "Hear all that Silas at a Ranger Station and Horatio at a Drinks Stand have to tell (%d of %d)." % [_seen_count(), WITNESSES.size()]
		"starbuck":
			if done:
				return "Starbuck named it. Moby, a giant white tyrannosaur. Building further out provokes him."
			if StaffStory.at_work("starbuck") == null:
				return "Silas sends you to Starbuck, who has no post yet. Build another Ranger Station for him."
			return "Silas sends you to Starbuck. Ask him at his Ranger Station what is out there."
		"nights":
			if done:
				return "It has come %d nights." % incidents
			return "Keep the park going and see what the nights bring (%d of %d)." % [incidents, INCIDENTS_TO_LOG]
		"log":
			return "Rupert has every night in his log." if done else "Ask Rupert at the Resort Hotel what his log says about these nights."
		"counsel":
			if done:
				return "Starbuck gave you two roads. Peace, or The Chase."
			if StaffStory.at_work("starbuck") == null:
				return "Take what the log says to Starbuck. He has no post. Build another Ranger Station for him."
			return "Take what the log says to Starbuck at his Ranger Station."
		"choice":
			if done:
				return "You chose the hunt." if quests.has("chase") and not flags.has("line") else "You chose the line."
			return "Make peace or hunt him. Choose below."
		"line":
			if stage == 6 and not flags.has("breach"):
				return "The fence and the feeder stand. Build nothing beyond the line."
			var st := line_status()
			if stage == 6:
				return "You have crossed the line. Before morning, take away what you built beyond it, mend the fence or put the feeder back."
			return "Fence the island in two at the edge of the park, with at least a quarter of its land left wild (%s). Put a Livestock Feeder, switched on, on the wild side (%s)." % [
				"done" if st["split"] else "not yet", "done" if st["feeder"] else "not yet"]
		"rachel":
			if not done:
				return "Her boy is lost in the wilds, and there is one helicopter. Turn back and search, or go on with The Chase. Choose below."
			if flags.has("gave_up"):
				return "You called off the search."
			return "Starbuck flies the search every day." if stage == 6 else "The helicopter is searching. Draw the line before Moby comes back."
		"chase":
			if done:
				if stage == 6:
					return "You turned back after the first day."
				return "He walked away unbeaten." if flags.has("escaped") else "He tore down the headquarters and ran for the wilds. Nobody has seen him since."
			if stage == 7 or (stage == 3 and flags.has("turned")):
				return "Moby is keeping to the wilds, wounded."
			if chase_day < 1:
				return "He comes at first light. Have the helicopter ready on a Helipad."
			return "%s. Shoot him from the helicopter (G arms the gun)." % chase_title().get_slice("\u2014", 1)
	return ""


# --- Once a second -----------------------------------------------------------

func _process(delta: float) -> void:
	if _stranger != null and Game.player != null:
		# He turns to the owner when he comes close, and back to the fences.
		var to := Game.player.global_position - _stranger.position
		var want := atan2(to.x, to.z) if Vector2(to.x, to.z).length() < 6.0 and Game.player.visible else float(_stranger.get_meta("yaw"))
		_stranger.rotation.y = lerp_angle(_stranger.rotation.y, want, minf(1.0, delta * 3.0))
		Person.set_pose(_stranger_body, 0.0, 0.0)
	_tick -= delta
	if _tick > 0.0 or not active():
		return
	_tick = 1.0
	_show_stranger()
	if shut() and not Game.closed:
		flags["shut"] = true
		Game.set_closed(true)
	_slow += 1
	if _slow % 2 == 0:
		if (stage == 3 or stage == 7) and bool(line_status()["feeder"]):
			_make_peace()
		elif stage == 6:
			_watch_line()
	if quests.get("sea", "") == "open" and rupert_by_sea():
		flags["sea_done"] = true
		_done("sea")
		write("By the sea", "The hotel stands by the sea now. Rupert has not said anything yet. I am told he opened every window on the ground floor and stood at the desk with his eyes shut. The night desk has never run better.")


## --story=N: the story told up to stage `n`, for pictures.
func demo(n: int) -> void:
	_on_day(Game.day)
	Game.day = maxi(Game.day, STRANGER_DAY)
	_show_stranger()
	if n < 1:
		return
	for node: String in ["b1", "a1", "z"]:
		_heard("rupert", node)
	_heard(STRANGER, "z")
	find_tooth()
	_heard("ansel", "m1")
	_heard("silas", "g2")
	_warned()
	for k in INCIDENTS_TO_LOG if n >= 2 else 1:
		incident()
	if n >= 3:
		_heard("rupert", "m2")
		_heard("starbuck", "m5")
	if n >= 7:
		decide(false)
		chase_day = 1
		write(chase_title(), "First light. Rupert had him on the set before anybody saw him.")
		_rachel()


# --- Saving ------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"journal": journal, "unread": unread, "quests": quests, "order": quests.keys(), "flags": flags.keys(), "stage": stage,
		"incidents": incidents, "tooth": [tooth.x, tooth.y], "talk": last_talk, "epilogue": _epilogue,
		"chase_day": chase_day, "moby_health": moby_health, "built": built, "grew": grew, "wild": [wild.x, wild.y], "wild_size": wild_size}


func from_dict(d: Dictionary) -> void:
	journal.clear()
	for e: Dictionary in d.get("journal", []):
		journal.append({"day": int(e.get("day", 1)), "time": float(e.get("time", 0.0)), "title": String(e.get("title", "")), "text": String(e.get("text", ""))})
	unread = int(d.get("unread", 0))
	quests = {}
	var saved: Dictionary = d.get("quests", {})
	for id: String in d.get("order", saved.keys()):
		if saved.has(id) and QUEST_TITLES.has(id):
			quests[id] = String(saved[id])
	flags = {}
	for f: String in d.get("flags", []):
		if f.begins_with("told:"):
			f = "told:" + StaffStory.now(f.substr(5))
		flags[f] = true
	stage = int(d.get("stage", 0))
	chase_day = int(d.get("chase_day", 0))
	var wc: Array = d.get("wild", [])
	wild = Vector2i(int(wc[0]), int(wc[1])) if wc.size() == 2 else ParkMap.NO_CELL
	wild_size = int(d.get("wild_size", 0))
	moby_health = float(d.get("moby_health", Titan.MAX_HEALTH))
	if stage == 4 and chase_day > 0:
		chase_day -= 1  # the giant is not saved: a day of The Chase loaded part-way starts again next morning
	built = int(d.get("built", 0))
	grew = bool(d.get("grew", true))
	incidents = int(d.get("incidents", 0))
	var t: Array = d.get("tooth", [-1, -1])
	tooth = Vector2i(int(t[0]), int(t[1])) if t.size() == 2 and Game.map.in_bounds(Vector2i(int(t[0]), int(t[1]))) else ParkMap.NO_CELL
	last_talk = {}
	var talk: Dictionary = d.get("talk", {})
	for id: String in talk:
		last_talk[StaffStory.now(id)] = int(talk[id])
	_epilogue = bool(d.get("epilogue", false))
	# A park saved before Starbuck's warning gated the nights: one where they
	# had begun keeps them, one where they had not waits for him.
	if stage >= 1 and not flags.has("warned"):
		if stage >= 2 or incidents > 0:
			flags["warned"] = true
		else:
			quests.erase("nights")
	_show_tooth()
	StaffStory.settle()
