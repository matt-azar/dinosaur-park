class_name ParkTest
extends Node
## --parktest (with --demo --speed=4; added by main.gd): closing the park,
## the park's history and newly hatched animals.
##   A newly hatched animal counts for more than an adult and eases back to
##   the usual; one that arrived grown never does. With a carnivore loose
##   Dave advises closing the park, and his one click closes it: nobody else
##   comes in, day guests make for the gate and those sent home early say so.
##   With nothing loose he advises reopening, and guests come again. The day's
##   end writes a row of history, which survives saving, and the graph reads it.
## Prints PARKTEST PASS or the checks that failed.

var main: Node
var _frame := 0
var _told := false
var _fails: Array[String] = []
var _stage := 0
var _total := 0
var _guests := 0
var _mark := 0


func _init(m: Node) -> void:
	main = m


func _check(what: String, ok: bool) -> void:
	if not ok:
		_fails.append(what)


func _process(_delta: float) -> void:
	_frame += 1
	match _stage:
		0:
			# Since the guest rate was cut a dozen guests rarely come by frame
			# 4000: then any guest in the park will do, so there is one to send home.
			if Game.day_visitors() >= 12 or (_frame > 4000 and Game.day_visitors() >= 1) or _frame > 5500:
				_newborn()
				_close()
				_stage = 1
				_mark = _frame
		1:
			# A guest learns of it when he next walks: one inside a building
			# takes longer than a fixed 30 frames (the check failed by chance).
			if not _told:
				for v in Game.visitors:
					if v.thoughts.has("sent_home"):
						_told = true
						break
			if _frame >= _mark + 1500:
				_check("guests sent home say so", _told)
				_check("nobody came in while closed", Game.visitors_total == _total)
				_check("day guests left (%d of %d still here)" % [Game.day_visitors(), _guests], Game.day_visitors() <= _guests / 3)
				_reopen()
				_stage = 2
				_mark = _frame
		2:
			if _frame >= _mark + 2400:   # the rate is about a guest every 14 s since the cut
				_check("guests come again once open", Game.visitors_total > _total)
				_stage = 3
		3:
			if not Game.history.is_empty():
				_history()
				print("PARKTEST %s" % ("PASS" if _fails.is_empty() else "FAIL: " + ", ".join(_fails)))
				get_tree().quit()
			elif _frame > 9000:
				print("PARKTEST FAIL: no day ended")
				get_tree().quit()


func _newborn() -> void:
	var grown: Dinosaur = null
	for d in Game.dinosaurs:
		if not d.dead and not d.loose and not d.is_carnivore():
			grown = d
			break
	if grown == null:
		_fails.append("no animal to stand a hatchling beside")
		return
	_check("an animal that arrived grown is no newborn", not grown.newborn())
	var baby := BuildTool.spawn_dino(grown.species, grown.cell(), 1.0, 0.1)
	_check("a hatchling among its kind gets only a share of the crowd bonus (%.2f)" % baby.buzz, baby.buzz < 1.0)
	baby.buzz = 1.0   # as a species' first: the share is --breedtest's
	var full := float(baby.data["wow"])
	_check("a hatchling is a newborn", baby.newborn() and baby.hatched)
	_check("a newborn draws more than an adult (%.1f against %.1f)" % [baby.wow(), full], baby.wow() > full * 1.3)
	baby.age = Game.NEWBORN_DAYS * 0.5
	baby.growth = 1.0
	_check("halfway it still draws more", baby.wow() > full * 1.1 and baby.wow() < full * Game.NEWBORN_WOW)
	var kept := baby.to_dict()
	_check("saved as hatched", bool(kept.get("hatched", false)))
	var usual := baby.display_name
	baby.rename("  Old   Blue\n ")
	_check("the player's name is tidied (%s)" % baby.display_name, baby.display_name == "Old Blue" and baby.default_name() == usual)
	var named: Variant = JSON.parse_string(JSON.stringify(baby.to_dict()))
	baby.rename("")
	_check("an empty name gives back the usual one", baby.display_name == usual and baby.custom_name == "")
	baby.load_dict(named)
	_check("the name is saved", baby.display_name == "Old Blue")
	baby.load_dict(kept)
	_check("a save without a name keeps the usual one", baby.display_name == usual)
	baby.age = Game.NEWBORN_DAYS + 0.01
	_check("then it is an adult like any other", not baby.newborn() and is_equal_approx(baby.wow(), full))
	var before := float(ParkSim.report()["base"])
	baby.age = 0.0
	_check("the park's draw counts it", float(ParkSim.report()["base"]) > before)
	baby.age = Game.NEWBORN_DAYS + 0.01


func _close() -> void:
	var m := Game.manager
	_check("no advice to close a safe park", not _has(m.survey(), "close:park"))
	var hunter: Dinosaur = null
	for d in Game.dinosaurs:
		if not d.dead and d.is_carnivore():
			hunter = d
			break
	if hunter == null:
		_fails.append("no carnivore in the demo park")
		return
	var was := hunter.loose
	hunter.loose = true
	_check("Dave advises closing with a carnivore loose", _has(m.survey(), "close:park"))
	_check("his one click closes the park", m.apply("close:park") and Game.closed)
	_check("no advice to reopen while it is loose", not _has(m.survey(), "open:park") and not _has(m.survey(), "close:park"))
	hunter.loose = was
	_total = Game.visitors_total
	_guests = Game.day_visitors()
	_check("a closed park is saved closed", bool(Game.to_dict().get("closed", false)))


func _reopen() -> void:
	var m := Game.manager
	for d in Game.dinosaurs:
		if d.loose and not d.dead:
			_fails.append("%s got loose during the test" % d.display_name)
			Game.set_closed(false)
			return
	_check("Dave advises reopening", _has(m.survey(), "open:park"))
	_check("his one click reopens it", m.apply("open:park") and not Game.closed)
	_total = Game.visitors_total


func _history() -> void:
	var row: Dictionary = Game.history[Game.history.size() - 1]
	_check("the day's row has its figures", row.has("rating") and row.has("profit") and row.has("money") and row.has("fee") and int(row.get("day", 0)) == Game.day - 1)
	_check("most guests at once counted (%d)" % int(row.get("guests", 0)), int(row.get("guests", 0)) >= _guests)
	_check("profit is the day's", int(row.get("profit", 0)) == Game.last_profit)
	var kept: Variant = JSON.parse_string(JSON.stringify(Game.to_dict()))
	var rows: Array = (kept as Dictionary).get("history", [])
	_check("history is saved", rows.size() == Game.history.size() and int(rows[0]["day"]) == int(Game.history[0]["day"]))
	var g := Graph.new()
	g.setup(Game.history, [["guests", "Most guests at once", UiKit.LINE_A, "%d", 20.0], ["profit", "Operating profit", UiKit.LINE_B, "$", 1000.0]])
	var words := g.reading(0)
	_check("the graph reads a day out (%s)" % words, words.begins_with("Day %d:" % int(Game.history[0]["day"])) and words.contains("$"))
	g.free()
	for i in Game.HISTORY_DAYS + 5:
		Game.history.append(row.duplicate())
	Game._end_of_day()
	_check("only the last %d days are kept" % Game.HISTORY_DAYS, Game.history.size() == Game.HISTORY_DAYS)


func _has(items: Array[Dictionary], id: String) -> bool:
	for it in items:
		if it["id"] == id:
			return true
	return false


## --history[=N]: N made-up days of history (a park finding its feet, a storm,
## a ticket rise), so the graphs can be looked at without playing a month.
static func fill_history(days: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	Game.history.clear()
	var money := 60000
	for k in days:
		var t := float(k) / maxf(1.0, days - 1)
		var guests := int(lerpf(30.0, 330.0, smoothstep(0.0, 0.8, t)) * rng.randf_range(0.85, 1.1))
		if k == days / 2:
			guests /= 3
		var fee := 200 if k < days * 2 / 3 else 230
		var profit := int(guests * fee * 0.55 - 14000 - 9000 * t + rng.randf_range(-3000.0, 3000.0))
		money += profit
		Game.history.append({"day": Game.day - days + k, "rating": -1.0 if k == 0 else clampf(lerpf(2.4, 4.3, t) + rng.randf_range(-0.2, 0.2), 0.0, 5.0),
			"guests": guests, "profit": profit, "money": money, "fee": fee})
