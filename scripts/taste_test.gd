extends Node
## --tastetest (with --demo): what guests come for (Taste, 2026-12-13).
##
##   - the mix rolled at the gate by age and children along, and the
##     campaigns that shift it (Marketing.taste_push), every guest let in by
##     ParkSim.spawn_party has a taste;
##   - a thrill-seeker gets more from a carnivore than a nature lover does,
##     and less from a herbivore;
##   - a kill seen (Visitor.witness_kill): thrilling for a thrill-seeker, an
##     upset for a nature lover or family visitor, an ordinary hunt for a
##     learner, nothing to a guest too far off or without a clear view (Matt:
##     only within sight of the guests);
##   - thrill-seekers choose carnivore exhibits more often than nature lovers;
##   - what they say (Visitor._taste_verdict), the stars each taste gives in
##     the feedback (Game.feedback_summary, the advice) and that it is saved;
##   - stops on the way (Visitor._passing, Matt 2026-12-13): a guest with a
##     need steps into a stand he passes whatever he was going to, and then
##     carries on there; an impulse now and then, never without the money;
##     needs are seen to on the way and are a destination only once urgent
##     (Visitor.URGENT): a weaker need takes him in when the next chance on
##     his way would come too late, or once he has passed up several.
## Prints `TASTE` lines and `TASTETEST PASS` or `FAIL`.

var _ticks := 0
var _fails: Array[String] = []


func _process(_delta: float) -> void:
	_ticks += 1
	if _ticks != 60:
		return
	Visitor.rng.seed = 4242
	_mix()
	_parties()
	_diet()
	_exhibits()
	_verdicts()
	_feedback()
	_stops()
	_kill()
	print("TASTETEST %s%s" % ["PASS" if _fails.is_empty() else "FAIL", "" if _fails.is_empty() else " " + "; ".join(_fails)])
	get_tree().quit()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)
		print("TASTE FAIL %s" % what)


func _guest(c: Vector2i, taste: String, age := "Adult") -> Visitor:
	var g := Visitor.new()
	g.setup(c, Game.next_visitor_number(), age)
	g.taste = taste
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = Game.map.cell_center(c)
	g.frozen = true
	g.state = Visitor.S.PAUSE
	g._wait = 1000.0
	return g


func _drop(gs: Array) -> void:
	for g: Visitor in gs:
		Game.visitors.erase(g)
		g.queue_free()


func _shares(age: String, kids: bool, n := 4000) -> Dictionary:
	var out := {}
	for t in Taste.KINDS:
		out[t] = 0.0
	for i in n:
		var t := Taste.roll(age, kids, Visitor.rng)
		out[t] = float(out[t]) + 1.0 / n
	return out


func _mix() -> void:
	var mk := Game.marketing
	mk.campaigns.clear()
	var adult := _shares("Adult", false)
	var child := _shares("Child", false)
	var parent := _shares("Adult", true)
	var senior := _shares("Senior", false)
	print("TASTE adults alone %s" % _fmt(adult))
	print("TASTE children %s" % _fmt(child))
	print("TASTE parents %s" % _fmt(parent))
	print("TASTE seniors %s" % _fmt(senior))
	_check(absf(float(adult["thrill"]) - 0.4) < 0.04, "adults alone: %.2f thrill-seekers, not about 0.40" % adult["thrill"])
	_check(float(parent["family"]) > 0.42 and float(adult["family"]) < 0.1, "parents lean to family (%.2f), adults alone not (%.2f)" % [parent["family"], adult["family"]])
	_check(float(senior["nature"]) > float(senior["thrill"]) * 2.0, "seniors are not mostly nature lovers and learners")
	# A campaign at full strength.
	mk.campaigns["thrill"] = {"start": Marketing.now() - 2.0, "end": Marketing.now() + 5.0, "paid": Game.day}
	var pushed := _shares("Adult", false)
	print("TASTE adults alone, thrill-seekers' campaign %s" % _fmt(pushed))
	_check(float(pushed["thrill"]) > 0.65, "the thrill-seekers' campaign brings %.2f thrill-seekers among adults" % pushed["thrill"])
	mk.campaigns.clear()
	mk.campaigns["nature"] = {"start": Marketing.now() - 2.0, "end": Marketing.now() + 5.0, "paid": Game.day}
	var green := _shares("Adult", false)
	_check(float(green["nature"]) > float(adult["nature"]) + 0.2, "the nature lovers' campaign brings %.2f nature lovers (%.2f without)" % [green["nature"], adult["nature"]])
	mk.campaigns.clear()
	_check(Marketing.AUDIENCES.has("nature") and Marketing.AUDIENCES.has("learners"), "no campaigns for nature lovers and learners")


func _fmt(d: Dictionary) -> String:
	var bits: Array[String] = []
	for t in Taste.KINDS:
		bits.append("%s %.2f" % [t, d[t]])
	return ", ".join(bits)


func _parties() -> void:
	var none := 0
	var seen := {}
	var made: Array = []
	for i in 30:
		var p := ParkSim.spawn_party(Party.roll())
		for m in p.members:
			made.append(m)
			if m.taste == "":
				none += 1
			seen[m.taste] = true
	print("TASTE 30 parties: %d guests, %d with no taste, tastes %s" % [made.size(), none, ", ".join(seen.keys())])
	_check(none == 0, "%d guests let in with no taste" % none)
	_check(seen.size() >= 3, "30 parties came with only %d tastes" % seen.size())
	_drop(made)


## A carnivore and a herbivore each with a path cell within sight.
func _subject(carnivore: bool) -> Array:
	var map := Game.map
	for d in Game.dinosaurs:
		if d.dead or d.loose or d.carried or d.carnivore != carnivore or not map.is_exhibit(d.exhibit_region()):
			continue
		for k in 6:
			var pid := map.visitor_graph.get_closest_point(Vector2(d.cell()) + Vector2(k * 2 - 5, 5 - k * 2))
			if pid < 0:
				continue
			var c := map.cell_of(pid)
			var from := map.cell_center(c)
			var dist := from.distance_to(d.position)
			if dist < Visitor.VIEW_RANGE * 0.7 and map.sight(Vector3(from.x, map.ground_y(from.x, from.z), from.z) + Visitor.EYE, d.sight_point()) > 0.7:
				return [d, c]
	return []


func _watch(g: Visitor) -> float:
	g.excitement = 0.0
	for i in 6:
		g._think(0.5)
	return g.excitement


func _diet() -> void:
	for carn: bool in [true, false]:
		var pick := _subject(carn)
		if pick.is_empty():
			_check(false, "no %s with a path in sight of it" % ("carnivore" if carn else "herbivore"))
			continue
		var d: Dinosaur = pick[0]
		var at: Vector2i = pick[1]
		d.state = Dinosaur.State.WANDER
		# The others out of the way for the moment: this one alone in view.
		var away := {}
		for o in Game.dinosaurs:
			if o != d and not o.dead:
				away[o] = o.position
				o.position += Vector3(3000.0, 0.0, 0.0)
		var th := _guest(at, "thrill")
		var na := _guest(at, "nature")
		var plain := _guest(at, "")
		var et := _watch(th)
		var en := _watch(na)
		var ep := _watch(plain)
		print("TASTE watching %s (%s): thrill-seeker %.3f, nature lover %.3f, no taste %.3f" % [d.display_name, "carnivore" if carn else "herbivore", et, en, ep])
		if carn:
			_check(et > en * 1.3 and et > ep, "a carnivore thrills a thrill-seeker %.3f, a nature lover %.3f" % [et, en])
		else:
			_check(en > et * 1.3 and en > ep, "a herbivore thrills a nature lover %.3f, a thrill-seeker %.3f" % [en, et])
		_drop([th, na, plain])
		for o: Dinosaur in away:
			o.position = away[o]


## How often each taste's exhibit pick is nearest a carnivore.
func _exhibits() -> void:
	var map := Game.map
	var gate := map.entrance_cell
	var counts := {}
	for t: String in ["thrill", "nature"]:
		var g := _guest(gate, t)
		var carn := 0
		var all := 0
		for i in 600:
			var spot := g._exhibit_spot()
			if spot == ParkMap.NO_CELL:
				continue
			all += 1
			var d: Dinosaur = g._exhibit_for
			if d.carnivore:
				carn += 1
		counts[t] = float(carn) / maxf(1.0, all)
		_drop([g])
	print("TASTE exhibits chosen for a carnivore: thrill-seekers %d%%, nature lovers %d%%" % [roundi(counts["thrill"] * 100.0), roundi(counts["nature"] * 100.0)])
	_check(float(counts["thrill"]) > float(counts["nature"]) * 1.15, "thrill-seekers choose carnivores hardly more than nature lovers")


func _verdicts() -> void:
	var c := Game.map.entrance_cell
	var g := _guest(c, "thrill")
	g._taste_verdict()
	_check(g.thoughts.has("taste_no_thrill"), "a thrill-seeker who saw no carnivore does not say so")
	var carn := ""
	for sp: String in Game.SPECIES:
		if String(Game.SPECIES[sp]["diet"]) == "carnivore":
			carn = sp
			break
	g._seen[carn] = 20.0
	g._taste_verdict()
	_check(g.thoughts.has("taste_thrill") and not g.thoughts.has("taste_no_thrill"), "a thrill-seeker who watched a carnivore is not pleased")
	var l := _guest(c, "learner")
	l._visited_museum = true
	l._taste_verdict()
	_check(l.thoughts.has("taste_learner"), "a learner who saw the museum is not pleased")
	var plain := _guest(c, "")
	plain._taste_verdict()
	_check(plain.thoughts.is_empty(), "a guest with no taste had a verdict")
	for key: String in ["taste_thrill", "taste_no_family", "saw_kill", "kill_upset"]:
		_check(Game.THOUGHTS.has(key), "no text for %s" % key)
	_drop([g, l, plain])


func _feedback() -> void:
	var kept := Game.feedback.duplicate()
	Game.feedback.clear()
	for i in 20:
		Game.record_feedback(0.8, {"Dinosaurs": 0.3}, ["taste_thrill"], "thrill")
		Game.record_feedback(0.35, {"Dinosaurs": 0.05}, ["taste_no_nature"], "nature")
	Game.record_feedback(0.6, {}, [])
	var s := Game.feedback_summary()
	var tastes: Dictionary = s["tastes"]
	print("TASTE feedback by taste: %s" % str(tastes))
	_check(tastes.has("thrill") and int(tastes["thrill"][0]) == 20 and absf(float(tastes["nature"][1]) - 0.35) < 1e-6, "feedback summary by taste is wrong")
	var advice := Game.rating_advice()
	var named := false
	for a: Array in advice:
		if String(a[1]).begins_with("Nature lovers"):
			named = true
			print("TASTE advice: -%.2f %s" % [a[0], a[1]])
	_check(named, "the advice does not name the nature lovers' low rating")
	var d := Game.to_dict().duplicate(true)
	Game.feedback.clear()
	Game.from_dict(d)
	_check(Game.feedback_summary()["tastes"].has("nature"), "tastes in the feedback are lost on saving")
	Game.feedback = kept
	Game._update_rating()


func _stops() -> void:
	var map := Game.map
	var stand: Building = null
	for b in Game.buildings:
		if String(b.data.get("serves", "")) == "hunger" and not b.broken and not map.access_cells(b, "visitor").is_empty():
			stand = b
			break
	if stand == null:
		_check(false, "no food stand in the park")
		return
	var door: Vector2i = map.access_cells(stand, "visitor")[0]
	# Somewhere well away to be going to, on foot.
	var g := _guest(door, "learner")
	g.cash = 1000
	g.state = Visitor.S.WALK
	var far := ParkMap.NO_CELL
	for id in map.visitor_graph.get_point_ids():
		var c := map.cell_of(id)
		var dist := map.cell_center(c).distance_to(stand.center())
		if dist > 40.0 and dist < 90.0 and g._route_to_cell(c) and g._bus.is_empty():
			far = c
			break
	_check(far != ParkMap.NO_CELL, "no route away from the stand")
	g.plan = "exhibit"
	g.hunger = 0.5
	g._passing(0.5)
	print("TASTE a hungry guest (0.5) passing a food stand: plan %s, back to %s" % [g.plan, g._resume.get("plan", "nothing")])
	_check(g.plan == "hunger" and g._goal_building == stand and String(g._resume.get("plan", "")) == "exhibit", "a hungry guest passing a food stand on his way to an exhibit does not stop (plan %s)" % g.plan)
	g.hunger = 0.0
	g._goal_building = null
	g.state = Visitor.S.WALK
	g._choose_destination()
	_check(g.plan == "exhibit" and g._goal_cell == far, "after the stop he does not carry on where he was going (plan %s)" % g.plan)
	# A whim: 5% + 30% of his hunger, never without the money to spare.
	var stops := 0
	var broke := 0
	for i in 400:
		g.plan = "exhibit"
		g._goal_building = null
		g.state = Visitor.S.WALK
		g._passed.clear()
		g._impulse_t = 0.0
		g.hunger = 0.3
		g.cash = 1000
		if i % 2 == 1:
			g.cash = 60
		g._route_to_cell(far)
		g._passing(0.5)
		if g.plan == "hunger":
			if g.cash == 0:
				broke += 1
			else:
				stops += 1
	var share := stops / 200.0
	print("TASTE impulse stops at a food stand at hunger 0.3: %d%% (with money), %d without" % [roundi(share * 100.0), broke])
	_check(share > 0.07 and share < 0.25 and broke == 0, "impulse stops: %d%% with money, %d without" % [roundi(share * 100.0), broke])
	# Needs are seen to on the way, a destination only once urgent (Matt).
	for h: float in [0.6, 0.7]:
		g.hunger = h
		g.thirst = 0.0
		g.bladder = 0.0
		g._goal_building = null
		g._resume = {}
		g.plan = "exhibit"
		g.state = Visitor.S.WALK
		g._choose_destination()
		var fed := g.plan == "hunger" or g.plan == "meal"
		_check(fed == (h > float(Visitor.URGENT["hunger"])), "at hunger %.1f he %s make food his destination (plan %s)" % [h, "does not" if h < 0.65 else "does", g.plan])
	# Foresight: at 0.4 (under PASS_NEED) he steps in only if no other food
	# comes on his way before the need would turn urgent; after passing up
	# four places, 0.32 is enough.
	for k in 2:
		g.hunger = 0.4 if k == 0 else 0.32
		g._goal_building = null
		g._resume = {}
		g.state = Visitor.S.WALK
		g._passed.clear()
		g._passed_need.clear()
		g._passed_up = {} if k == 0 else {"hunger": {1: true, 2: true, 3: true, 4: true}}
		g._impulse_t = 100.0
		g._route_to_cell(far)
		g.plan = "exhibit"
		var next := g._next_chance("hunger", stand)
		var soon := (float(Visitor.URGENT["hunger"]) - g.hunger) / float(Visitor.NEED_RATE["hunger"])
		g._passing(0.5)
		if k == 0:
			print("TASTE at hunger 0.4 passing a stand: the next food on his way in %.0f s, urgent in %.0f s, plan %s" % [next, soon, g.plan])
			_check((g.plan == "hunger") == (next > soon), "at hunger 0.4 he steps in only when the next chance comes too late (next %.0f s, urgent in %.0f s, plan %s)" % [next, soon, g.plan])
		else:
			_check(g.plan == "hunger", "at hunger 0.32, having passed up four places, he steps in (plan %s)" % g.plan)
	# A meal is a sit-down too: a tired guest with some appetite stops at a
	# restaurant he passes, a fresh one with the same appetite does not.
	var diner: Building = null
	for b in Game.buildings:
		if String(b.data.get("serves", "")) == "meal" and not b.broken:
			diner = b
			break
	_check(diner != null, "no restaurant in the park")
	if diner != null:
		g.state = Visitor.S.WALK
		g._goal_building = null
		g._route_to_cell(far)
		g.plan = "exhibit"
		g.hunger = 0.31
		g.thirst = 0.0
		g.energy = 1.0
		g._passed_up = {}
		var fresh := g._pass_need(diner, "meal")
		g.energy = 0.35
		var tired := g._pass_need(diner, "meal")
		g.energy = 1.0
		print("TASTE passing a restaurant at hunger 0.31: fresh '%s', tired '%s'" % [fresh, tired])
		_check(fresh == "" and tired == "energy", "a tired guest with some appetite stops for a meal, a fresh one does not (%s, %s)" % [fresh, tired])
	_drop([g])


## Last: a dinosaur is killed (it stays dead).
func _kill() -> void:
	var map := Game.map
	var pick := _subject(false)
	var hunter: Dinosaur = null
	for o in Game.dinosaurs:
		if not o.dead and o.carnivore:
			hunter = o
			break
	if pick.is_empty() or hunter == null:
		_check(false, "no herbivore in sight of a path, or no carnivore")
		return
	var prey: Dinosaur = pick[0]
	var at: Vector2i = pick[1]
	var th := _guest(at, "thrill")
	var na := _guest(at, "nature")
	var fa := _guest(at, "family", "Child")
	var le := _guest(at, "learner")
	var far := _guest(at, "nature")
	far.position = prey.position + Vector3(Visitor.VIEW_RANGE + 15.0, 0.0, 0.0)
	# A path cell in range with no clear view of it, if there is one.
	var hid: Visitor = null
	var target := prey.sight_point()
	for id in map.visitor_graph.get_point_ids():
		var c := map.cell_of(id)
		var p := map.cell_center(c)
		if p.distance_to(prey.position) > Visitor.VIEW_RANGE * 0.8:
			continue
		if map.sight(Vector3(p.x, map.ground_y(p.x, p.z), p.z) + Visitor.EYE, target) < 0.2:
			hid = _guest(c, "nature")
			break
	var all: Array = [th, na, fa, le, far]
	if hid != null:
		all.append(hid)
	for g: Visitor in all:
		g.excitement = 0.5
	prey.take_damage(1.0e9, hunter)
	_check(prey.dead, "the prey did not die")
	print("TASTE kill of %s by %s: thrill-seeker %.2f, nature lover %.2f, family child %.2f, learner %.2f, out of range %.2f, no clear view %s" % [
		prey.display_name, hunter.display_name, th.excitement, na.excitement, fa.excitement, le.excitement, far.excitement,
		"%.2f" % hid.excitement if hid != null else "(none found)"])
	_check(th.excitement > 0.6 and th.thoughts.has("saw_kill"), "a thrill-seeker who saw the kill is not thrilled")
	_check(na.excitement < 0.4 and na.thoughts.has("kill_upset") and na._upset, "a nature lover who saw the kill is not upset")
	_check(fa.thoughts.has("kill_upset"), "a family visitor who saw the kill is not upset")
	_check(not le.thoughts.has("kill_upset") and not le.thoughts.has("saw_kill") and le.excitement > 0.5, "a learner did not take it as a hunt")
	_check(far.excitement == 0.5 and not far.thoughts.has("kill_upset"), "a guest out of range saw the kill")
	_check(hid == null or (hid.excitement == 0.5 and not hid.thoughts.has("kill_upset")), "a guest with no clear view saw the kill")
	var cap := na.excitement_cap()
	na._upset = false
	_check(cap < na.excitement_cap(), "the upset does not hold excitement down")
	# A thrill-seeker does not mind the carcass of a kill, a nature lover does.
	if map.cell_center(at).distance_to(prey.position) < 24.0:
		var th2 := _guest(at, "thrill")
		var na2 := _guest(at, "nature")
		th2._think(0.5)
		na2._think(0.5)
		_check(not th2._saw_dead and na2._saw_dead, "the carcass of a kill: thrill-seeker upset %s, nature lover upset %s" % [th2._saw_dead, na2._saw_dead])
		all.append_array([th2, na2])
	_drop(all)
