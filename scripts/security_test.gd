class_name SecurityTest
extends Node
## --demo --securitytest: the Security Post and its guards (Guard).
##
##  - A post crews two guards in their own uniform, paid per person, and the
##    Staff window's count lays them off and survives saving.
##  - A guest who passes a guard feels safer and says so.
##  - A guard goes to a guest who is down and his first aid halves the speed
##    of the clock the medics race.
##  - With a carnivore loose a dinosaur will not take a guest beside a guard,
##    a guest who takes fright there keeps his head, one out of reach does
##    not, and the guards turn out.
##  - Dave asks for guards when the post stands empty.
##  - The post's third employee has its cart. Thieves take from a shop and the
##    museum only while no staffed post covers them. A guest's scene in a
##    restaurant is settled by security in time, and costs refunds and the
##    guests' temper when there is none.

var main: Node
var _frame := 0
var _stage := 0
var _t0 := 0
var s := {}
var failures: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(ok: bool, what: String) -> void:
	print("SECURITY %s: %s" % ["ok" if ok else "FAILED", what])
	if not ok:
		failures.append(what)


func _finish() -> void:
	print("SECURITYTEST %s" % ("PASS" if failures.is_empty() else "FAIL: " + ", ".join(failures)))
	get_tree().quit(0 if failures.is_empty() else 1)


func _guest(c: Vector2i) -> Visitor:
	var g := Visitor.new()
	g.setup(c, Game.next_visitor_number(), "Adult")
	Game.entities.add_child(g)
	Game.visitors.append(g)
	g.position = Game.map.cell_center(c)
	return g


## The path cell nearest `want` cells from `from` along the paths' cells.
func _path_cell(from: Vector2i, want: float) -> Vector2i:
	var map := Game.map
	var best := ParkMap.NO_CELL
	var best_d := INF
	for id in map.visitor_graph.get_point_ids():
		var c := map.cell_of(int(id))
		var d := absf(Vector2(c - from).length() - want)
		if d < best_d:
			best_d = d
			best = c
	return best


func _process(_delta: float) -> void:
	_frame += 1
	var st := Game.staff
	var map := Game.map
	if _frame == 20:
		Game.research.unlock_all()
		s["pay0"] = st.payroll()
		var post: Building = main._place_near("security_post", Vector2i(Game.map_cells / 2 + 2, 14), 14)
		s["post"] = post
		_check(post != null and Game.tech_for("security_post") == "security", "a Security Post is built, unlocked by the Security project")
		return
	if _frame < 60:
		return
	match _stage:
		0:
			var post: Building = s["post"]
			_check(st.guards.size() == 2 and st.capacity("security") == 3 and st.employed("security") == 3, "two guards work from it on foot")
			_check(Game.security.carts.size() == 1 and Game.security.carts[0].home == post and Game.medical.units().has(Game.security.carts[0]), "and the third has its cart")
			_check(st.payroll() - int(s["pay0"]) == 3 * Staff.wage("security") and Staff.wage("security") == 120, "each is paid $120 a day")
			var g0 := st.guards[0]
			_check(g0.profile.variant == Person.TYPE_GUARD and Person.meshes()[Person.TYPE_GUARD] != Person.meshes()[Person.TYPE_RANGER] and g0.display_name.begins_with("Security: "), "in the guards' own uniform")
			_check(st.targets().has(g0) and st.walkers().has(g0), "selectable, and not safe from the owner's gun")
			_check(Interior.has_room(post) and Interior.role(post) == "Duty guard", "the post has its guardroom and duty guard")
			st.set_employed("security", 1)
			_check(st.guards.size() == 1 and Game.security.carts.is_empty(), "with one employed there is one guard and no cart")
			var d: Variant = JSON.parse_string(JSON.stringify(st.to_dict()))
			st.set_employed("security", 2)
			st.from_dict(d)
			st._sync()
			_check(st.employed("security") == 1 and st.guards.size() == 1, "the count survives saving")
			# A guest beside the guard.
			var g := _guest(map.world_to_cell(st.guards[0].position))
			s["g"] = g
			Game.set_speed(4.0)
			_stage = 1
			_t0 = _frame
		1:
			var g: Visitor = s["g"]
			g.position = st.guards[0].position
			if g.thoughts.has("saw_guard") or _frame > _t0 + 600:
				g._update_happiness()
				_check(g.thoughts.has("saw_guard") and is_equal_approx(float(g.parts["Safety"]), Game.GUARD_HAPPINESS), "a guest who passes a guard feels safer")
				_check(Speech.THOUGHT_LINES.has("saw_guard") and Game.THOUGHTS.has("guard_help"), "and has the words for it")
				# Down, a little way along the path: the guard comes.
				var c := _path_cell(map.world_to_cell(st.guards[0].position), 12.0)
				var v := _guest(c)
				v.collapse("fall")
				s["v"] = v
				s["case"] = Game.medical.case_of(v)
				_check(not (s["case"] as Dictionary).is_empty() and (s["case"] as Dictionary).get("by") == null, "a guest is down and no medic is coming")
				(s["case"] as Dictionary)["left"] = 10000.0
				_stage = 2
				_t0 = _frame
		2:
			var v: Visitor = s["v"]
			var guard := st.guards[0]
			var there := is_instance_valid(v) and guard.mode == "aid" and guard.position.distance_to(v.position) < Guard.AID_REACH and guard.status.begins_with("Giving")
			if there or _frame > _t0 + 3000:
				_check(there and guard.status.begins_with("Giving"), "the guard goes to him (%.0f game-seconds)" % ((_frame - _t0) / 60.0 * Game.speed))
				s["left0"] = float((s["case"] as Dictionary).get("left", 0.0))
				s["now0"] = Grounds.now()
				_stage = 3
				_t0 = _frame
		3:
			if _frame < _t0 + 240:
				return
			var went := float(s["left0"]) - float((s["case"] as Dictionary).get("left", 0.0))
			var passed := (Grounds.now() - float(s["now0"])) * Game.DAY_LENGTH
			_check(passed > 5.0 and absf(went / passed - Guard.AID_SLOW) < 0.08, "his first aid slows the clock to %.2f of its speed" % (went / maxf(passed, 0.001)))
			_check(st.guards[0].aided == 1 and Speech._staff_hello(st.guards[0]) == "guard_aid", "and he says what he is doing")
			# Clear the case, then a carnivore loose on the paths.
			Game.medical.cases.clear()
			for key: String in ["v", "g"]:
				var old: Variant = s[key]
				if is_instance_valid(old):
					Game.visitors.erase(old)
					(old as Node).queue_free()
			Game.set_speed(1.0)
			_stage = 4
			_t0 = _frame
		4:
			if _frame < _t0 + 5:
				return
			var guard := st.guards[0]
			var gc := map.world_to_cell(guard.position)
			var near := _guest(gc)
			var far_c := _path_cell(gc, 20.0)
			var far := _guest(far_c)
			# The animal half way between them, on a path.
			var mid := gc
			var mid_d := INF
			for id in map.visitor_graph.get_point_ids():
				var c := map.cell_of(int(id))
				var worst := maxf(Vector2(c - gc).length(), Vector2(c - far_c).length())
				if worst < mid_d:
					mid_d = worst
					mid = c
			var d := BuildTool.spawn_dino("allosaurus", mid)
			d.hunger = 0.0
			map.ensure_regions()
			s["near"] = near
			s["far"] = far
			s["far_c"] = far_c
			s["d"] = d
			_stage = 5
			_t0 = _frame
		5:
			var near: Visitor = s["near"]
			var far: Visitor = s["far"]
			var d: Dinosaur = s["d"]
			var guard := st.guards[0]
			if not near.thoughts.has("escape"):
				near.position = guard.position
			if not far.thoughts.has("escape"):
				far.position = map.cell_center(s["far_c"])
			if not s.has("prey") and d.loose:
				var same := map.region_of(d.cell()) == map.region_of(map.world_to_cell(far.position)) and map.region_of(d.cell()) == map.region_of(map.world_to_cell(near.position))
				s["prey"] = same and d._valid_prey(far) and not d._valid_prey(near)
				s["apart"] = far.position.distance_to(guard.position) > Guard.CALM and far.position.distance_to(d.position) < 28.0 and near.position.distance_to(d.position) < 28.0
			if (near.thoughts.has("escape") and far.thoughts.has("escape") and guard.mode == "alert") or _frame > _t0 + 900:
				if not s.has("apart"):
					print("SECURITY dino loose=%s region=%d public=%s state=%s at %s, guard at %s, far at %s" % [d.loose, map.region_of(d.cell()), map.is_region_public(map.region_of(d.cell())), d.state_name(), d.cell(), map.world_to_cell(guard.position), s["far_c"]])
				_check(bool(s.get("apart", false)), "one guest beside the guard and one out of his reach, both near the animal")
				_check(bool(s.get("prey", false)), "the animal may take the guest out of reach, not the one beside the guard")
				_check(is_equal_approx(near.fear, Guard.FEAR) and near.thoughts.has("guard_help") and near._fright_t < 0.0, "the guest beside the guard keeps his head")
				_check(is_equal_approx(far.fear, 1.0) and not far.thoughts.has("guard_help"), "the other takes the whole fright")
				_check(guard.mode == "alert" and guard.calmed >= 1 and Speech._staff_hello(guard) == "guard_alert", "the guard turns out (%s)" % guard.status)
				for veh in st.vehicles:
					if veh.job.get("target") == d:
						veh._finish()
				d.queue_free()
				Game.dinosaurs.erase(d)
				st.set_employed("security", 0)
				Game.manager.dismissed.clear()
				var found := false
				for it in Game.manager.survey():
					if String(it["id"]) == "staff:security":
						found = true
				_check(found and st.guards.is_empty(), "with nobody at the post Dave asks for guards")
				# Thieves and scenes (Security).
				var sec := Game.security
				var post: Building = s["post"]
				var shop: Building = main._place_near("souvenir_shop", post.origin + Vector2i(5, 0), 16)
				var museum: Building = main._place_near("fossil_museum", post.origin + Vector2i(-6, 0), 18)
				var diner: Building = main._place_near("restaurant", post.origin + Vector2i(0, 34), 20)
				s["diner"] = diner
				_check(shop != null and museum != null and diner != null, "a shop, a museum and a restaurant by the post")
				if shop == null or museum == null or diner == null:
					_finish()
					return
				var m0 := Game.money
				_check(not sec.covered(shop) and sec.exposed() != null and sec.exposed().type == "fossil_museum", "with the post empty nothing is covered, a museum worst")
				_check(sec.theft(shop) and Game.money == m0 - 1000, "thieves take $1,000 of souvenirs")
				_check(sec.theft(museum) and Game.money == m0 - 6000 and sec.thefts == 2, "and a $5,000 exhibit from the museum")
				_check(String(Game.notices[Game.notices.size() - 1]["text"]).contains("stolen") and not bool(Game.notices[Game.notices.size() - 1]["minor"]), "the player is told afterward")
				var cover_advice := false
				for it in Game.manager.survey():
					if String(it["id"]).begins_with("security:cover"):
						cover_advice = true
				_check(cover_advice or Game.visitors.size() < Security.MIN_GUESTS, "Dave says what is not covered")
				st.set_employed("security", 3)
				st._sync()
				m0 = Game.money
				var n0 := Game.notices.size()
				_check(sec.covered(shop) and not sec.theft(shop) and not sec.theft(museum) and Game.money == m0 and Game.notices.size() == n0 and sec.prevented == 2, "with the post staffed nothing is stolen and nothing is said")
				_check(sec.carts.size() == 1, "the cart is back")
				s["scene"] = sec.start_scene(diner)
				s["money"] = Game.money
				s["comp"] = int(Game.finance_today.get("Compensation", 0))
				_check((s["scene"] as Dictionary)["by"] == sec.carts[0] and not sec.carts[0].is_free(), "a guest makes a scene in the restaurant: the cart is sent")
				Game.set_speed(4.0)
				_stage = 6
				_t0 = _frame
		6:
			var sec := Game.security
			if sec.settled >= 1 or sec.ignored >= 1 or _frame > _t0 + 1500:
				_check(sec.settled == 1 and sec.ignored == 0 and int(Game.finance_today.get("Compensation", 0)) == int(s["comp"]), "security settles it in time and it costs nothing (%.0f game-seconds)" % ((_frame - _t0) / 60.0 * Game.speed))
				_check(sec.carts[0].settled + st.guards[0].settled + st.guards[1].settled == 1, "whoever got there has it on his tally (cart %d, guards %d)" % [sec.carts[0].settled, st.guards[0].settled + st.guards[1].settled])
				# Again with nobody employed.
				st.set_employed("security", 0)
				st._sync()
				# A cart still driving back from the last scene is laid off only once
				# free, and would take this one: send it home now.
				for c in sec.carts:
					c.queue_free()
				sec.carts.clear()
				var diner: Building = s["diner"]
				var by := _guest(Game.map.access_cells(diner, "visitor")[0] if not Game.map.access_cells(diner, "visitor").is_empty() else diner.origin)
				s["by"] = by
				var sc := sec.start_scene(diner)
				sc["left"] = 3.0
				s["money"] = Game.money
				s["comp"] = int(Game.finance_today.get("Compensation", 0))
				_stage = 7
				_t0 = _frame
		7:
			var sec := Game.security
			var by: Visitor = s["by"]
			if is_instance_valid(by):
				by.position = (s["diner"] as Building).center()
			if sec.ignored >= 1 or _frame > _t0 + 600:
				by._update_happiness()
				_check(sec.ignored == 1 and int(Game.finance_today.get("Compensation", 0)) == int(s["comp"]) - Security.SCENE_COST, "with no security it costs $1,000 in refunds")
				_check(by.thoughts.has("rowdy_guest") and float(by.parts["Safety"]) < 0.0, "and the guests around are angry")
				_check(Speech.THOUGHT_LINES.has("rowdy_guest") and Game.rating_advice() != null, "with the words for it")
				var d: Variant = JSON.parse_string(JSON.stringify(sec.to_dict()))
				var fresh := Security.new()
				fresh.from_dict(d)
				_check(fresh.thefts == 2 and fresh.prevented == 2 and fresh.settled == 1 and fresh.ignored == 1 and fresh.losses == 7000, "the tallies are saved")
				fresh.free()
				_finish()
