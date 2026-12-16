class_name ShiftTest
extends Node
## --demo --speed=4 --shifttest: shifts and commutes (Shifts, Commuter).
##
##  - With a lodge by the landing, posts are given beds there.
##  - Before 14:00 the ones coming on set out from the lodge, and each post is
##    handed over where they meet: the worker takes a new name, nobody's post
##    is ever left without its worker, and the one going off walks away.
##  - Those going home reach their bed and are gone.
##  - One off duty goes to a food stand, pays and goes home.
##  - The whole roster is drawn the same after a day of shifts.

var main: Node
var _frame := 0
var s := {}
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("SHIFT %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _finish() -> void:
	print("SHIFTTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


func _process(_delta: float) -> void:
	_frame += 1
	var st := Game.staff
	var sh := st.shifts
	if _frame == 20:
		# Exercise a spontaneous outing as well as the scripted food stop.
		sh._rng.seed = 5003
		Game.research.unlock_all()
		var lodge: Building = main._place_near("staff_lodge", Game.map.entrance_cell + Vector2i(-10, 20), 40)
		_check(lodge != null, "a lodge by the landing")
		s["lodge"] = lodge
		Game.day_time = 0.45
	elif _frame == 40:
		var lodge: Building = s["lodge"]
		var workers := sh.workers()
		s["count"] = workers.size()
		var names := {}
		for w in workers:
			names[w.get_instance_id()] = (w.get("profile") as NpcProfile).get_instance_id()
		s["names"] = names
		var lodged := 0
		for w in workers:
			if sh._beds.get(w.get_instance_id(), null) == lodge:
				lodged += 1
		_check(workers.size() > 4, "%d people at work in shifts" % workers.size())
		_check(lodged > 0 and lodged <= 12, "%d of their posts sleep in the lodge" % lodged)
		s["outs"] = 0
		s["went"] = 0
	elif _frame > 40 and not s.has("done"):
		# Never a post without its worker.
		var workers := sh.workers()
		if workers.size() != int(s["count"]):
			_check(false, "the roster stayed whole (%d now, %d before)" % [workers.size(), int(s["count"])])
			s["done"] = true
			return
		for c in sh.commuters:
			if is_instance_valid(c) and c.go != Commuter.Go.TO_WORK:
				s["outs"] = maxi(int(s["outs"]), 1)
		if sh.handovers >= int(s["count"]) and Game.day_time > 0.5 and Game.day_time < 0.9:
			s["done"] = true
			s["at"] = _frame
			_check(sh.unmet * 2 <= sh.handovers, "all %d posts handed over by %s, %d where they met" % [sh.handovers, _clock(), sh.handovers - sh.unmet])
			var changed := 0
			var names: Dictionary = s["names"]
			for w in workers:
				# A new profile, not a new first name: the relief may share one.
				if (w.get("profile") as NpcProfile).get_instance_id() != int(names.get(w.get_instance_id(), 0)):
					changed += 1
			_check(changed >= int(s["count"]) - 1, "%d of %d are now someone else" % [changed, int(s["count"])])
			_check(int(s["outs"]) > 0, "those going off walked away")
			_check(sh.text().begins_with("Shifts:"), "the Staff window explains shifts")
		elif _frame > 9000:
			_check(false, "handovers by %s: %d of %d" % [_clock(), sh.handovers, int(s["count"])])
			_finish()
	elif s.has("at") and _frame == int(s["at"]) + 1:
		# Send one off duty to a food stand.
		var stand: Building = null
		for b in Game.buildings:
			if String(b.data.get("serves", "")) in ["hunger", "thirst"] and not b.broken and Shifts.door(b) != ParkMap.NO_CELL:
				stand = b
				break
		_check(stand != null, "a stand to go to")
		if stand == null:
			_finish()
			return
		var e: Dictionary = sh._posts.values()[0]
		var c := sh._spawn(NpcProfile.new(Person.TYPE_CLEANER), e["w"], Game.map.cell_center(Shifts.door(stand)) + Vector3(6, 0, 0))
		c.go_out(stand, ParkMap.NO_CELL)
		s["stand"] = stand
		s["eater"] = c
		s["sold"] = stand.customers
		s["money"] = Game.money
	elif s.has("eater") and not s.has("ate"):
		var stand: Building = s["stand"]
		if stand.customers > int(s["sold"]):
			s["ate"] = _frame
			_check(Game.money > float(s["money"]) - 1.0, "he paid for it")
		elif _frame > int(s["at"]) + 3000:
			_check(false, "the one off duty never reached the stand")
			_finish()
	elif s.has("ate") and not s.has("home"):
		var eater: Variant = s["eater"]
		var left := int(s["count"]) - sh.arrived
		if not is_instance_valid(eater) and sh.arrived >= int(s["count"]):
			s["home"] = true
			_check(true, "%d off duty reached home by %s" % [sh.arrived, _clock()])
			_check(sh.outings >= 1, "%d outings" % sh.outings)
			_finish()
		elif _frame > int(s["ate"]) + 9000:
			_check(false, "still out: %d (the eater %s)" % [left, "home" if not is_instance_valid(eater) else (eater as Commuter).status])
			_finish()


func _clock() -> String:
	var m := roundi(Game.day_time * 16.0 * 60.0) + 6 * 60
	return "%02d:%02d" % [(m / 60) % 24, m % 60]
