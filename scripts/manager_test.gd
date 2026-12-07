class_name ManagerTest
extends Node
## Test drivers for the park manager (added by main.gd):
##   --managertest (with --demo): builds a Park Headquarters, provokes advice
##     (an overpriced ticket, a Tyrannosaurus behind ordinary fence, no
##     cleaners with a crowd, no rangers with a sick dinosaur, Medical Care not
##     researched, a shop at three times its price), applies each one-click
##     action and checks what it changed and charged, checks that an action
##     no longer needed is refused, dismisses one piece of advice, then saves,
##     reloads and checks the manager's state survived. Prints MANAGERTEST.
##   --managerdemo (with --demo): a Park Headquarters by the gate and a few
##     problems for the manager to advise on at once (screenshots of the
##     advice messages and, with --window=manager, the Manager window).
##   --managerreport=FRAMES (with --load=SLOT or --demo): a Park Headquarters
##     is put up if there is none, and after FRAMES frames every piece of
##     advice is printed (MANAGER lines).

var main: Node
var _args := {}
var _frame := 0
var _log: Array[String] = []
var _ok := true
var _posted := 0


func _init(m: Node, args: Dictionary) -> void:
	main = m
	_args = args


func _ready() -> void:
	Game.action_message_posted.connect(func(msg: Dictionary) -> void:
		if not (msg.get("actions", []) as Array).is_empty() and String(msg.get("from", "")).begins_with("Park Manager"):
			_posted += 1)


func _process(_delta: float) -> void:
	_frame += 1
	if _args.has("managertest"):
		if Game.test_state.has("mgr_saved"):
			_after_load()
		else:
			_test()
	if _args.has("managerreport"):
		_report()
	if _args.has("managerdemo"):
		_demo()


func _demo() -> void:
	if _frame == 10:
		var hq := _ensure_hq()
		Game.staff.set_employed("hq", Game.staff.capacity("hq"))
		print("MANAGERDEMO headquarters at %s" % (str(hq.origin) if hq != null else "-"))
		Game.entrance_fee = 160
		for k in 60:
			Game.record_feedback(0.5, {"Dinosaurs": Game.DINO_HAPPINESS * 0.6, "Value": -0.15}, ["expensive"])
		BuildTool.spawn_dino("tyrannosaurus", Vector2i(Game.map_cells / 2 + 12, 30))
		Game.set_type_price("souvenir_shop", 60)
		Game.research.unlocked.erase("medical")
		while Game.visitors.size() < 70:
			ParkSim.spawn_party(Party.roll())
	elif _frame == 14:
		Game.manager.review()


func _check(name: String, cond: bool, detail := "") -> void:
	_log.append("%s %s%s" % ["ok" if cond else "FAILED", name, (" (" + detail + ")") if detail != "" else ""])
	_ok = _ok and cond


func _ids() -> Array[String]:
	var out: Array[String] = []
	for it in Game.manager.items:
		out.append(String(it["id"]))
	return out


func _id_like(prefix: String) -> String:
	for it in Game.manager.items:
		if String(it["id"]).begins_with(prefix):
			return String(it["id"])
	return ""


## A Park Headquarters by a path near the entrance, if there is none.
func _ensure_hq() -> Building:
	for b in Game.buildings:
		if b.type == "park_hq":
			return b
	var at: Vector2i = Game.map.entrance_cell
	return main._place_near("park_hq", at + Vector2i(4, 4), 40)


func _test() -> void:
	var m := Game.manager
	var st := Game.staff
	var map := Game.map
	if _frame == 20:
		var no_hq := not m.active()
		var hq := _ensure_hq()
		st.set_employed("hq", st.capacity("hq"))
		_check("advice needs a headquarters", no_hq and hq != null and m.active(), "hq at %s" % (str(hq.origin) if hq != null else "-"))
		# A second one is refused.
		var tool: BuildTool = main.build_tool
		tool.arg = "park_hq"
		_check("only one headquarters", tool._building_problem(hq.origin + Vector2i(8, 0)).begins_with("A park has only one"))
		# Situations: a dear ticket guests complain of, a Tyrannosaurus behind
		# ordinary fence, no cleaners with a crowd, no rangers and a sick
		# animal, Medical Care not developed, an overpriced shop.
		Game.entrance_fee = 160
		Game.feedback.clear()
		for k in 60:
			Game.record_feedback(0.5, {"Dinosaurs": Game.DINO_HAPPINESS * 0.6, "Value": -0.15}, ["expensive"])
		var cx := Game.map_cells / 2
		var rex := BuildTool.spawn_dino("tyrannosaurus", Vector2i(cx + 12, 30))
		Game.test_state["rex"] = rex.number
		st.set_employed("cleaning", 0)
		while Game.visitors.size() < 90:
			ParkSim.spawn_party(Party.roll())
		st.set_employed("ranger", 0)
		var sick: Dinosaur = null
		for d in Game.dinosaurs:
			if d.species == "edmontosaurus":
				sick = d
				break
		sick.make_sick()
		Game.test_state["sick"] = sick.number
		Game.research.unlocked.erase("medical")
		Game.money = 200000
		Game.set_type_price("souvenir_shop", 60)
	elif _frame == 60:
		m.review()
		var ids := _ids()
		_log.append("advice: " + ", ".join(ids))
		_check("advice capped", ids.size() <= Manager.MAX_ITEMS, "%d items" % ids.size())
		var weak := _id_like("weakfence:")
		for want: String in ["fee", "staff:cleaning", "staff:ranger", "research:medical"]:
			_check("advises " + want, ids.has(want))
		_check("advises the weak fence", weak != "")
		_check("posted messages with buttons", _posted >= 1, "%d posted" % _posted)
		_check("badge counts important advice", m.unseen_count() >= 1, "%d" % m.unseen_count())
		# Ticket price: set, nothing charged; then refused, being no longer needed.
		var money := Game.money
		var fee_item := m.find("fee")
		var want_fee := int(fee_item["action"]["value"]) if not fee_item.is_empty() else -1
		_check("fee applied", m.apply("fee") and Game.entrance_fee == want_fee and Game.money == money and want_fee < 160, "$160 -> $%d" % Game.entrance_fee)
		_check("fee re-checked", not m.apply("fee"))
		# Fence upgrade: refused without the money, then charged in Construction.
		var rex := m._dino(int(Game.test_state["rex"]))
		var region := map.region_of(rex.cell())
		var cost := int(FencePart.survey(map.region_fence(region))["cost"])
		Game.money = cost - 1
		var refused := not m.apply(weak) and map.is_region_weak(region)
		Game.money = 200000
		m.review()
		weak = _id_like("weakfence:")
		var built := int(Game.finance_today.get("Construction", 0))
		money = Game.money
		var upgraded := m.apply(weak)
		map.ensure_regions()
		_check("fence upgrade refused without money", refused)
		_check("fence upgraded and charged", upgraded and not map.is_region_weak(map.region_of(rex.cell())) and money - Game.money == cost and built - int(Game.finance_today.get("Construction", 0)) == cost, "$%d" % cost)
		# Cleaners: hired, wages go up by exactly their pay.
		var pay := st.payroll()
		var cl := m.find("staff:cleaning")
		var hire := int(cl["action"]["count"]) if not cl.is_empty() else -1
		_check("cleaners hired", m.apply("staff:cleaning") and st.employed("cleaning") == hire and hire > 0 and st.payroll() - pay == hire * Staff.wage("cleaning"), "%d hired" % hire)
		# Rangers, then the sick animal.
		_check("rangers hired", m.apply("staff:ranger") and st.employed("ranger") == st.capacity("ranger") and st.ranger_count() > 0)
		m.review()
		var sick_id := "sick:%d" % int(Game.test_state["sick"])
		_check("advises treating the sick animal", m.has_item(sick_id), ", ".join(_ids()))
		_check("ranger sent to treat", m.apply(sick_id) and st.manual_treat.size() == 1)
		# Research: started, charged in Research.
		m.review()
		var res := int(Game.finance_today.get("Research", 0))
		money = Game.money
		_check("research started", m.apply("research:medical") and String(Game.research.project.get("id", "")) == "medical" and money - Game.money == 3000 and res - int(Game.finance_today.get("Research", 0)) == 3000)
		# Settled: applied kinds stay quiet even if the condition lingered.
		m.review()
		_check("applied advice gone", not m.has_item("fee") and not m.has_item("staff:cleaning") and not m.has_item("research:medical"), ", ".join(_ids()))
		# Dismissing the overpriced shop: it stays quiet though still true.
		_check("advises the shop price", m.has_item("price:souvenir_shop"))
		m.dismiss("price:souvenir_shop")
		m.review()
		_check("dismissed stays quiet", not m.has_item("price:souvenir_shop") and m.dismissed.has("price:souvenir_shop"))
		Game.test_state["mgr_frame"] = _frame
	elif _frame > 60 and _frame < 400 and Game.test_state.has("mgr_frame"):
		# The ranger takes the job.
		var d := Game.manager._dino(int(Game.test_state["sick"]))
		if d != null and (st.ranger_for(d) != null or not d.sick):
			_check("a ranger is on the way", true, "after %d frames" % (_frame - int(Game.test_state["mgr_frame"])))
			_save()
	elif _frame == 400:
		_check("a ranger is on the way", false)
		_save()


func _save() -> void:
	var m := Game.manager
	Game.test_state["mgr_saved"] = {"name": m.person_name, "log": _log, "ok": _ok}
	Game.test_state.erase("mgr_frame")
	SaveSystem.save("mtest")
	SaveSystem.load_slot("mtest", get_tree())
	set_process(false)


func _after_load() -> void:
	if _frame != 30:
		return
	var m := Game.manager
	var s: Dictionary = Game.test_state["mgr_saved"]
	_log.assign(s["log"])
	_ok = bool(s["ok"])
	m.review()
	_check("after loading: headquarters and manager", Game.count_buildings_of_type("park_hq") == 1 and m.active() and m.person_name == String(s["name"]), m.person_name)
	_check("after loading: still dismissed", m.dismissed.has("price:souvenir_shop") and not m.has_item("price:souvenir_shop"))
	_check("after loading: still settled", m.settled.has("fee"))
	for line in _log:
		print("  ", line)
	print("MANAGERTEST %s (%d checks; advice now: %s)" % ["PASS" if _ok else "FAIL", _log.size(), ", ".join(_ids())])
	Game.test_state = {}
	get_tree().quit()


func _report() -> void:
	var at := int(_args["managerreport"])
	if _args.has("load") and not main._loaded:
		return
	if _frame == 5:
		var hq := _ensure_hq()
		Game.staff.set_employed("hq", Game.staff.capacity("hq"))
		print("MANAGER headquarters at %s" % (str(hq.origin) if hq != null else "nowhere: no room"))
	if _frame == at:
		var m := Game.manager
		m.review()
		print("MANAGER day %d, %d guests, rating %.2f, $%s, %d advice:" % [Game.day, Game.visitors.size(), Game.rating, Hud.thousands(Game.money), m.items.size()])
		for it in m.items:
			var a: Dictionary = it["action"]
			print("MANAGER [%d] %s: %s%s" % [int(it["prio"]), it["title"], it["text"], ("  [" + String(a["label"]) + "]") if not a.is_empty() else ""])
		var fb := Game.feedback_summary()
		var top: Array[String] = []
		for t: Array in (fb["thoughts"] as Array).slice(0, 14):
			top.append("%s %d%%" % [t[0], roundi(float(t[1]) * 100.0)])
		print("MANAGER feedback (%d guests): %s" % [int(fb["count"]), ", ".join(top)])
		var all := m.survey()
		print("MANAGER (all %d candidates: %s)" % [all.size(), ", ".join(all.map(func(x: Dictionary) -> String: return String(x["id"])))])
		get_tree().quit()
