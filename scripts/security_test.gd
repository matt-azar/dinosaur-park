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
			_check(st.guards.size() == 2 and st.capacity("security") == 2 and st.employed("security") == 2, "two guards work from it")
			_check(st.payroll() - int(s["pay0"]) == 2 * Staff.wage("security") and Staff.wage("security") == 120, "each is paid $120 a day")
			var g0 := st.guards[0]
			_check(g0.profile.variant == Person.TYPE_GUARD and Person.meshes()[Person.TYPE_GUARD] != Person.meshes()[Person.TYPE_RANGER] and g0.display_name.begins_with("Security: "), "in the guards' own uniform")
			_check(st.targets().has(g0) and st.walkers().has(g0), "selectable, and not safe from the owner's gun")
			_check(Interior.has_room(post) and Interior.role(post) == "Duty guard", "the post has its guardroom and duty guard")
			st.set_employed("security", 1)
			_check(st.guards.size() == 1, "laying one off leaves one")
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
				d.queue_free()
				Game.dinosaurs.erase(d)
				st.set_employed("security", 0)
				Game.manager.dismissed.clear()
				var found := false
				for it in Game.manager.survey():
					if String(it["id"]) == "staff:security":
						found = true
				_check(found and st.guards.is_empty(), "with nobody at the post Dave asks for guards")
				_finish()
