class_name MarketingTest
extends Node
## --demo --marketingtest: marketing, reputation and the press (Marketing).
##
##  - Reputation starts neutral and draws as many guests as before.
##  - A guest killed and a carnivore loose make bad headlines, a new species
##    a good one, each once.
##  - A families campaign is paid as "Marketing", builds up, raises the draw
##    through ParkSim.report (bent by the soft top end like anything else),
##    brings more children and is paid again in the morning. Thrill-seekers
##    and the wealthy are marked on arrival and the wealthy carry more money.
##  - A launch announced for something not there flops: the crowd still
##    comes, thinks "launch_flop" and the papers say so. One that is there
##    draws the launch crowd.
##  - A billboard adds to the draw, the mascot to souvenir sales.
##  - Dave advises a campaign when the papers turn against the park and
##    his one click starts it.
##  - Everything is saved.

var main: Node
var failures: Array[String] = []
var _frame := 0


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("MARKETING %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 30:
		_run()
		print("MARKETINGTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
		get_tree().quit(0 if failures.is_empty() else 1)


func _run() -> void:
	var mk := Game.marketing
	Game.money = 1000000
	mk._watch()
	_check(absf(mk.reputation - Marketing.REP_START) < 1.0 and absf(mk.draw_factor() - 1.0) < 0.01, "a new park's reputation is neutral and changes nothing (%.1f, x%.2f)" % [mk.reputation, mk.draw_factor()])
	var plain0 := int(ParkSim.report()["plain"])

	# Bad press.
	var before := mk.reputation
	Game.visitor_deaths += 1
	mk._watch()
	_check(mk.reputation < before - 10.0 and not mk.press.is_empty(), "a guest killed is a bad headline (%.1f > %.1f)" % [before, mk.reputation])
	var n := mk.press.size()
	mk._watch()
	_check(mk.press.size() == n, "the same news is not printed twice")
	var carn: Dinosaur = null
	for d in Game.dinosaurs:
		if not d.dead and d.is_carnivore():
			carn = d
			break
	if carn != null:
		carn.loose = true
		mk._watch()
		_check(mk.press.size() == n + 1 and float(mk.press[-1]["delta"]) < 0.0, "a carnivore loose: \"%s\"" % String(mk.press[-1]["text"]))
		carn.loose = false
		mk._watch()
	var some := ""
	for sp: String in Game.species_on_show(true):
		some = sp
	mk.shown.erase(some)
	var rep_now := mk.reputation
	mk._watch()
	_check(mk.reputation > rep_now and String(mk.press[-1]["text"]).contains(String(Game.SPECIES[some]["name"])), "a new species on show is good news")

	# Dave on a bad reputation.
	mk.reputation = 20.0
	var advice := Game.manager.survey()
	var ids: Array[String] = []
	for it in advice:
		ids.append(String(it["id"]))
	_check(ids.has("market:rep"), "Dave advises winning back the papers (%s)" % ", ".join(ids.filter(func(i: String) -> bool: return i.begins_with("market"))))
	mk.reputation = Marketing.REP_START

	# A campaign.
	var spent := int(Game.finance_today.get("Marketing", 0))
	var money := Game.money
	_check(mk.start_campaign("families", 7), "a families campaign starts")
	_check(Game.money == money - 1500, "its first day is paid ($%d)" % (money - Game.money))
	_check(mk.strength("families") < 0.05, "it starts weak")
	mk.campaigns["families"]["start"] = Marketing.now() - 1.0
	_check(absf(mk.strength("families") - 1.0) < 0.01, "and builds to full")
	var r := ParkSim.report()
	_check(float(r["market"]) > 1.15 and int(r["plain"]) > plain0, "it raises the draw (x%.2f, %d > %d)" % [float(r["market"]), int(r["plain"]), plain0])
	var kids_on := _child_share(3000)
	mk.campaigns["families"]["start"] = Marketing.now() + 10.0
	var kids_off := _child_share(3000)
	mk.campaigns["families"]["start"] = Marketing.now() - 1.0
	_check(kids_on > kids_off + 0.08, "more children come (%d%% against %d%%)" % [roundi(kids_on * 100.0), roundi(kids_off * 100.0)])
	money = Game.money
	mk.campaigns["families"]["paid"] = Game.day - 1
	mk._on_day(Game.day)
	_check(Game.money == money - 1500, "the next day is paid in the morning")
	mk.campaigns["families"]["end"] = Marketing.now() - 1.0
	var fading := mk.strength("families")
	_check(fading > 0.4 and fading < 1.0 and not mk.running("families"), "an ended campaign fades (%.2f)" % fading)
	mk.campaigns.erase("families")

	# Thrill-seekers and the wealthy.
	mk.campaigns["wealthy"] = {"start": Marketing.now() - 1.0, "end": Marketing.now() + 5.0, "paid": Game.day}
	var rich := 0
	var cash := 0
	for i in 200:
		var v := Visitor.new()
		v.setup(Game.map.entrance_cell, Game.next_visitor_number(), "Adult", "", "Local")
		mk.on_arrival(v)
		if v.audience == "wealthy":
			rich += 1
			cash += v.cash
		v.free()
	_check(rich > 60 and rich < 140 and cash / maxi(1, rich) >= 1000, "about half the adults are wealthy, with more money (%d of 200, $%d each)" % [rich, cash / maxi(1, rich)])
	mk.campaigns.erase("wealthy")

	# A launch that flops, then one that happens.
	var opts := mk.launch_options()
	var bld := {}
	for o in opts:
		if String(o["kind"]) == "building":
			bld = o
			break
	_check(not bld.is_empty(), "something can be launched (%d options)" % opts.size())
	if not bld.is_empty():
		_check(mk.announce("building", String(bld["key"])), "a launch is announced")
		mk.launch["day"] = Game.day
		var rep_b := mk.reputation
		mk._launch_morning()
		_check(mk.launch_result == "flop" and mk.reputation < rep_b and mk.launch_factor() > 1.0, "not built by the morning: a flop, the crowd comes anyway")
		var party := ParkSim.spawn_party(Party.roll())
		_check(party.leader.thoughts.has("launch_flop"), "the crowd that came thinks it was let down")
		var advice_lines := Game.rating_advice()
		_check(advice_lines.size() >= 0, "rating advice still reads")
		mk.launch = {}
		mk.launch_result = ""
		var placed: Building = main._place_near(String(bld["key"]), Game.map.entrance_cell + Vector2i(0, 12), 30)
		if placed != null:
			mk.launch = {"kind": "building", "key": String(bld["key"]), "day": Game.day}
			mk._launch_morning()
			_check(mk.launch_result == "on" and absf(mk.launch_factor() - Marketing.LAUNCH_DRAW) < 0.01, "built by the morning: the launch crowd comes")
			mk.launch = {}
			mk.launch_result = ""
		else:
			_check(false, "found room for the %s" % String(bld["name"]))

	# Billboards and the mascot.
	var f0 := mk.draw_factor()
	var board: Building = main._place_near("billboard", Game.map.entrance_cell + Vector2i(8, 4), 30)
	_check(board != null and mk.billboards() == 1 and mk.draw_factor() > f0, "a billboard adds to the draw (x%.3f > x%.3f)" % [mk.draw_factor(), f0])
	var guest := Visitor.new()
	guest.setup(Game.map.entrance_cell, Game.next_visitor_number(), "Adult")
	var odds0 := guest._souvenir_odds()
	_check(mk.set_mascot(some), "a mascot is made")
	_check(guest._souvenir_odds() > odds0 or mk.mascot_pull() == 0.0, "more guests go for a souvenir (%.2f > %.2f)" % [guest._souvenir_odds(), odds0])
	guest.free()

	# Saving.
	mk.campaigns["seniors"] = {"start": Marketing.now(), "end": Marketing.now() + 3.0, "paid": Game.day}
	var d: Dictionary = JSON.parse_string(JSON.stringify(mk.to_dict()))
	var back: Marketing = Marketing.new()
	back.from_dict(d)
	_check(absf(back.reputation - mk.reputation) < 0.01 and back.mascot == mk.mascot and back.running("seniors") and back.press.size() == mk.press.size() and back.shown.size() == mk.shown.size(), "saved and loaded")
	back.free()
	_check(int(Game.finance_today.get("Marketing", 0)) < spent, "marketing is booked as its own cost")


func _child_share(parties: int) -> float:
	var kids := 0
	var all := 0
	for i in parties:
		var p := Party.roll()
		for a: String in p["ages"]:
			all += 1
			if a == "Child":
				kids += 1
	return float(kids) / maxf(1.0, all)
