class_name MissionTest
extends Node
## --mission=summit --missiontest: the mission sets up on its island (a
## reserve, stocked, the flag on high ground far from the start, the owner on
## foot), the park view is refused, nothing saves, the clock runs, a death
## fails it, Restart starts it again, and reaching the flag wins it and keeps
## the best time (in Missions.TEST_PATH). Must print MISSIONTEST PASS.
## --mission=stray --speed=4 --missiontest: the stray is set down in reach with
## its collar giving a rough fix, a real dart puts it to sleep, a sleeping
## stray is fair game for hunters, the rangers' wait ends in a win and takes
## it home, and after Try again a stray shot dead fails it.
## --mission=cull|rex|pig --missiontest: check the herd and player, a mission
## Deinosuchus chasing the swimming pig, death, restart and victory by the
## last carnivore (including a hatchling), the owner’s defeat or one full day.

var _f := 0


func _ready() -> void:
	Missions.testing = true
	if not Game.test_state.has("mission_stage"):
		Game.test_state["mission_stage"] = 0
		if FileAccess.file_exists(Missions.TEST_PATH):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(Missions.TEST_PATH))


func _fail(why: String) -> void:
	print("MISSIONTEST FAIL: %s" % why)
	get_tree().quit()


func _process(_delta: float) -> void:
	_f += 1
	var ms := Game.mission
	var pl := Game.player
	var stage := int(Game.test_state["mission_stage"])
	if ms != null and ms.id in ["cull", "rex", "pig"]:
		_reserve(ms, pl, stage)
		return
	if ms != null and ms.stray != null:
		_stray(ms, pl, stage)
		return
	if _f == 20:
		if ms == null or pl == null:
			_fail("no mission")
			return
		if stage == 0:
			_first(ms, pl)
		else:
			_second(ms, pl)
	elif _f == 140 and stage == 0:
		# The clock has run, then a death fails it and leaves him on foot.
		if ms.elapsed <= 0.5:
			_fail("the clock does not run (%.2f)" % ms.elapsed)
			return
		Survival.die(pl, "of a test")
		if ms.status != "failed" or not pl.rig.walking() or pl.health < 1.0:
			_fail("a death did not fail it (%s, walking %s)" % [ms.status, pl.rig.walking()])
			return
		print("MISSION died: %s" % ms.reason)
		Game.test_state["mission_stage"] = 1
		ms.restart()
	elif _f == 60 and stage == 1:
		# On the flag: won, and the time kept.
		pl.position = ms.goal_pos + Vector3(1.0, 0, 0)
	elif _f == 64 and stage == 1:
		if ms.status != "won":
			_fail("standing at the flag did not win (%s)" % ms.status)
			return
		var kept := Missions.best(ms.id)
		if absf(kept - ms.elapsed) > 0.01 or not ms.record:
			_fail("best time not kept (%.2f against %.2f)" % [kept, ms.elapsed])
			return
		# With a dialog up (`UiKit.modal`, none is made headless) the keys are not his: no walking under the briefing.
		var was := pl.keys_taken()
		var box := CanvasLayer.new()
		UiKit._modals.append(box)
		var held := pl.keys_taken() and pl.rig.cursor_free()
		UiKit._modals.erase(box)
		box.free()
		if was or not held:
			_fail("the keys are not held while a mission dialog is up (%s, %s)" % [was, held])
			return
		print("MISSION won in %s, best %s" % [Missions.time_text(ms.elapsed), Missions.time_text(kept)])
		print("MISSIONTEST PASS")
		get_tree().quit()


var _probe_tick := -1
var _last_tick := -1
var _owner_start := Vector3.ZERO
var _croc: Dinosaur
var _hatchling: Dinosaur


## Wait for a running clock on both attempts. Test deaths on the actual herd
## rows, then let the ordinary mission tick decide the result.
func _reserve(ms: Missions, pl: Player, stage: int) -> void:
	if _f > 600:
		_fail("%s timed out at %s" % [ms.id, ms.status])
		return
	if Sim.tick == _last_tick:
		return
	_last_tick = Sim.tick
	if _probe_tick < 0:
		if ms.elapsed < 0.5:
			return
		var view := "third" if ms.def.has("animal") else "first"
		if ms.status != "running" or pl.rig.mode != view or ms.clock_line().is_empty():
			_fail("%s did not start afresh in %s person" % [ms.id, view])
			return
		if ms.id != "rex":
			var counts := {}
			for d in Game.dinosaurs:
				if d.is_carnivore() and not d.dead:
					counts[d.species] = int(counts.get(d.species, 0)) + 1
			if counts != ms.def["herd"] or counts.size() < 2:
				_fail("%s unexpected live herd %s" % [ms.id, counts])
				return
		_probe_tick = Sim.tick
		match ms.id:
			"cull":
				if ms.marks().size() != 1 or ms.remaining() != Game.dinosaurs.size() or not ms.clock_line().contains(str(ms.remaining())):
					_fail("wrong initial count on the clock")
					return
				if not Missions.brief_text(ms.def).begins_with("%d carnivores" % ms.remaining()) or pl.rifle.spare != ms.def["spare_rounds"]:
					_fail("wrong starting brief or kit")
					return
				if stage == 0:
					Survival.die(pl, "of a test")
				else:
					_patrol(ms, pl)
			"rex", "pig":
				var control := ms.control
				if control == null or pl.animal != control or not control.alive() or pl.exposed():
					_fail("%s did not take over a living animal" % ms.id)
					return
				if ms.id == "rex":
					var rex := control.body as Dinosaur
					var owner := control.prey as Player
					if rex == null or rex.species != "tyrannosaurus" or owner == null or owner == pl or not owner.exposed():
						_fail("missing Tyrannosaurus or separate owner")
						return
					if stage == 0:
						rex.die("test")
					else:
						if ms.marks().size() != 1 or not pl.rig.camera.current or owner.stance != Player.Stance.CROUCH:
							_fail("owner not hiding or wrong mission camera")
							return
						# Move the owner into the starting clearing to exercise his flight.
						owner.position = Game.map.cell_center(ms.spawn + Vector2i(0, 2))
						_owner_start = owner.position
				else:
					var pig := control.body as Stock
					if pig == null or pig.kind != "pig" or not pig.controlled:
						_fail("no controlled pig")
						return
					if stage == 0:
						# On seed 8, swim in the large lake just beyond ambush
						# reach. Leave every hunter where it started, hunger intact.
						pig.place(Game.map.cell_center(Vector2i(83, 84)))
						for d in Predation.near(pig.position, Dinosaur.OWNER_NOTICE):
							var gap := d._flat_dist(pig.position)
							if d.species == "deinosuchus" and gap > WaterHabitat.AMBUSH_REACH and gap <= Dinosaur.OWNER_NOTICE:
								_croc = d
								break
						if not Game.map.is_fresh(pig.cell()) or _croc == null or not _croc._valid_prey(pig):
							_fail("no mission Deinosuchus can hunt the swimming pig from the bank")
					else:
						ms.elapsed = Game.DAY_LENGTH - Sim.TICK * 2
		return
	var since := Sim.tick - _probe_tick
	if since < 1:
		return
	if stage == 0:
		if _croc != null:
			var pig := ms.control.body as Stock
			if since > 125 or not pig.in_water() or pig.dead:
				_fail("mission Deinosuchus never closed on the swimming pig")
				return
			if _croc._target != pig or _croc.water_habitat.mode != "chase" or not _croc._in_water() or _croc._flat_dist(pig.position) > 8.0:
				return
			print("MISSION swimming pig pursued in ", since, " ticks")
			# Death takes priority even on the last tick of the day.
			ms.elapsed = Game.DAY_LENGTH - Sim.TICK
			pig.take_damage(1.0e9, _croc)
			_croc = null
			return
		if ms.status != "failed" or Missions.best(ms.id) > 0.0:
			_fail("%s death did not fail without a record" % ms.id)
			return
		Game.test_state["mission_stage"] = 1
		ms.restart()
		return
	if ms.id == "rex":
		if since == 8:
			var owner := ms.control.prey as Player
			if owner.position.distance_squared_to(_owner_start) < 0.1 or owner.stance != Player.Stance.STAND:
				_fail("owner did not flee")
				return
			# A last bite through the actual controls must end the hunt.
			owner.health = 0.001
			owner.position = ms.control.body.position + Vector3.BACK * 2.0
			pl.rig.face_direction(Vector3.BACK, 0.0)
			_bite(true)
		if since <= 8 or (since < 24 and ms.status == "running"):
			return
		_bite(false)
	if since == 1 and ms.id == "cull":
		if ms.status != "running" or ms.remaining() != 1 or not ms.clock_line().contains("1"):
			_fail("mission ended early or last carnivore missing from clock")
			return
		var marks := ms.marks()
		if marks.size() != 1 or marks[0].pos != _hatchling.position or not _hatchling.newborn():
			_fail("missing hatchling on the compass")
			return
		_hatchling.die("test")
		return
	if since == 1 and ms.id == "pig":
		if ms.status != "running":
			_fail("pig won before the day ended")
		return
	if ms.status != "won" or not is_equal_approx(ms.elapsed, Missions.best(ms.id)):
		_fail("%s missing win or time (%s, %.3f)" % [ms.id, ms.status, ms.elapsed])
		return
	print("MISSION ", ms.id, " won in ", Missions.time_text(ms.elapsed))
	print("MISSIONTEST PASS")
	get_tree().quit()


## Follow the nearest mark through the whole herd. Hold the scene still and
## advance the kit between shots so the normal magazine and reload rules apply.
func _patrol(ms: Missions, pl: Player) -> void:
	var map := Game.map
	var shore := map.drink_shore(map.region_of(ms.spawn))
	for species: String in Game.SPECIES:
		if Game.SPECIES[species]["diet"] == "carnivore" and not ms.def["herd"].has(species):
			_fail("missing carnivore " + species)
			return
	for d in Game.dinosaurs:
		if d.fishes() and not shore.has(map.idx_v(d.home_cell)):
			_fail("%s started away from fresh water at %s" % [d.species, d.home_cell])
			return
		if d.species == "deinosuchus":
			d.place_at(d._water_beside(d.home_cell))
			d.position.y = d._surface_height()
			if not d._in_water():
				_fail("expected a swimming Deinosuchus")
				return
	pl.set_held("rifle")
	var rifle := pl.rifle
	rifle.test_steady = true
	for left in range(Game.dinosaurs.size(), 0, -1):
		var marks := ms.marks()
		if ms.remaining() != left or marks.size() != 1:
			_fail("wrong count or mark with %d left" % left)
			return
		var target: Dinosaur
		for d in Game.dinosaurs:
			if not d.dead and d.position == marks[0].map_pos:
				target = d
				break
		if target == null:
			_fail("map did not mark a living animal")
			return
		if not _patrol_aim(rifle, target):
			_fail("no clear line from land to " + target.species)
			return
		while not target.dead and rifle.rounds > 0:
			if not rifle.fire():
				_fail("could not fire at %s after %d shots" % [target.species, rifle.shots])
				return
			rifle._process(Rifle.BOLT_TIME + 0.1)
			if rifle.rounds == 0:
				rifle._process(Rifle.RELOAD_TIME + 0.1)
		if not target.dead or ms.remaining() != left - 1:
			_fail("could not clear " + target.species)
			return
	print("MISSION patrol shots ", rifle.shots, " left ", rifle.rounds + rifle.spare)
	# A nest hatches before the next mission tick. The new animal must still count.
	var p := map.cell_center(ms.spawn)
	Game.wildlife.nests.append({"left": 0.0, "eggs": 1, "species": "quetzalcoatlus",
		"x": p.x, "z": p.z, "mother": -1, "band": 0})
	Game.wildlife._tick_nests(0.0)
	_hatchling = Game.dinosaurs.back()


## Try standing positions on the bank or other open land near the mark.
func _patrol_aim(rifle: Rifle, target: Dinosaur) -> bool:
	var map := Game.map
	var shapes := target.model.hit_shapes()
	for dir in ParkMap.DIRS8:
		var cell := target.cell() + dir * 5
		if not map.is_walkable(cell):
			continue
		var eye := map.cell_center(cell) + Vector3.UP * Player.EYE
		for shape: Array in shapes:
			if shape[2] != Rifle.CHEST:
				continue
			var line: Vector3 = shape[0] - eye
			var hit := Strike.ray(eye, line.normalized(), line.length(), Strike.GROUND | Strike.DINOS)
			if hit.what == target and hit.zone == Rifle.CHEST:
				rifle.test_from = eye
				rifle.test_dir = line.normalized()
				return true
	return false


func _bite(down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = Keys.keys("bite")[0]
	ev.physical_keycode = ev.keycode
	ev.pressed = down
	Input.parse_input_event(ev)


func _first(ms: Missions, pl: Player) -> void:
	var map := Game.map
	var def: Dictionary = Missions.LIST[ms.id]
	if not Game.reserve or map.n != int(def["cells"]) or Game.island_seed != int(def["seed"]):
		_fail("not the mission's island (reserve %s, %d cells, seed %d)" % [Game.reserve, map.n, Game.island_seed])
		return
	var dist := Vector2(ms.spawn).distance_to(Vector2(ms.goal)) * Game.CELL
	if ms.goal == ParkMap.NO_CELL or ms.goal_pos.y < float(def["summit_least"]) or dist < map.n * Game.CELL * 0.4:
		_fail("flag too low or too near (%.1f m up, %.0f m away)" % [ms.goal_pos.y, dist])
		return
	if Game.dinosaurs.size() < 20:
		_fail("the island is not stocked (%d)" % Game.dinosaurs.size())
		return
	if not pl.rig.walking() or ms.status != "running":
		_fail("not on foot and running (%s, %s)" % [pl.rig.mode, ms.status])
		return
	pl.rig.toggle_walk()
	if not pl.rig.walking():
		_fail("Tab took him to the park view")
		return
	if SaveSystem.save("test"):
		_fail("a mission saved")
		return
	# The mission's pace is the game's own: no faster speeds, pausing allowed,
	# and paused he does not walk on.
	Game.set_speed(4.0)
	if Game.speed != 1.0:
		_fail("a mission ran at speed %.1f" % Game.speed)
		return
	Game.toggle_pause()
	var w := InputEventKey.new()
	w.keycode = KEY_W
	w.pressed = true
	Input.parse_input_event(w)
	Input.flush_buffered_events()
	var was := pl.position
	pl._walk(0.2)
	var held := pl.position
	Game.toggle_pause()
	pl._walk(0.2)
	w = InputEventKey.new()
	w.keycode = KEY_W
	w.pressed = false
	Input.parse_input_event(w)
	Input.flush_buffered_events()
	if Game.speed != 1.0 or held != was or pl.position == was:
		_fail("pausing: speed %.1f after it, walked %.2f m paused and %.2f m after" % [Game.speed, held.distance_to(was), pl.position.distance_to(held)])
		return
	# Steep ground slows him, level ground and gentle slopes do not.
	if Player.slope_share(0.0) != 1.0 or Player.slope_share(0.15) != 1.0 or Player.slope_share(0.6) > 0.6 or Player.slope_share(1.0) >= Player.slope_share(0.6) or Player.slope_share(5.0) < Player.SLOPE_LEAST or Player.slope_share(-1.0) >= 1.0:
		_fail("slopes do not slow him as they should")
		return
	# A tree's trunk is solid: a step into it ends at its edge, and one out of it is free.
	var found := false
	for i in map.tree.size():
		if map.tree[i] == ParkMap.TREE:
			var at := ParkVisuals.tree_spot(i % map.n, i / map.n)
			var mid := Vector3(at.x, 0, at.y)
			var from := mid + Vector3(1.0, 0, 0)
			var stopped := pl.clear_of_scenery(from, mid + Vector3(0.1, 0, 0))
			var out := pl.clear_of_scenery(mid + Vector3(0.1, 0, 0), mid + Vector3(0.3, 0, 0))
			if absf(stopped.distance_to(mid) - Player.TRUNK) > 0.01 or out != mid + Vector3(0.3, 0, 0):
				_fail("a tree's trunk is not solid (stopped %.2f m from its middle)" % stopped.distance_to(mid))
				return
			found = true
			break
	if not found:
		_fail("no tree on the island")
		return
	print("MISSION flag %.1f m up, %.0f m from the start, %d dinosaurs" % [ms.goal_pos.y, dist, Game.dinosaurs.size()])


func _second(ms: Missions, pl: Player) -> void:
	if ms.status != "running" or ms.elapsed > 3.0 or not pl.rig.walking():
		_fail("restart did not start afresh (%s, %.1f)" % [ms.status, ms.elapsed])


# --- "stray" -----------------------------------------------------------------

var _fired := -1


func _stray(ms: Missions, pl: Player, stage: int) -> void:
	var d := ms.stray
	var def: Dictionary = Missions.LIST[ms.id]
	if stage == 1:
		if _f == 20:
			if ms.status != "running" or ms.phase != "find" or ms.elapsed > 3.0:
				_fail("restart did not start afresh (%s, %s)" % [ms.status, ms.phase])
				return
			d.shot(1.0e9, "shot by you", pl.position)
		elif _f == 24:
			if ms.status != "failed" or not ms.reason.begins_with("You shot"):
				_fail("shooting the stray did not fail it (%s, %s)" % [ms.status, ms.reason])
				return
			print("MISSION stray failed: %s" % ms.reason)
			print("MISSIONTEST PASS")
			get_tree().quit()
		return
	if _f == 20:
		if not Game.reserve or Game.map.n != int(def["cells"]):
			_fail("not the mission's island")
			return
		var far := ms.distance_left()
		if far < float(def["stray_from"]) - 10.0 or far > float(def["stray_to"]) + 10.0:
			_fail("the stray is %.0f m off" % far)
			return
		if pl.rifle.darts != int(def["darts"]) or ms.status != "running" or ms.phase != "find":
			_fail("not running with darts (%d, %s, %s)" % [pl.rifle.darts, ms.status, ms.phase])
			return
		var mk := ms.marks()
		if mk.is_empty() or mk[0].label != "Collar" or not mk[0].far.begins_with("about") or ms.fix_radius <= 0.0 \
				or mk[0].map != "area" or mk[0].radius != ms.fix_radius or mk[0].map_pos != ms.fix_pos:
			_fail("the collar is not rough far off (%s, %.1f)" % [mk[0].label + " " + mk[0].far + " " + mk[0].map if not mk.is_empty() else "no mark", ms.fix_radius])
			return
		if Predation.takes(_hunter(), d, Vector2(1.0e9, 1.0e9)):
			_fail("a fed hunter takes the stray while it is awake")
			return
		print("MISSION stray %.0f m off, collar says %s, map circle %.0f m" % [far, ms.collar_text(), ms.fix_radius])
	elif _f == 30:
		# A real dart from 10 m.
		if d.flight != null and d.flight.active:
			d.flight.land(d)
		pl.set_held("rifle")
		pl.rifle.set_ammo("dart")
	elif _f == 200:
		var to := d.position + Vector3(0, d.model.head_height() * 0.45, 0)
		var from := to + Vector3(3.0, 8.0, 0.0)
		print("MISSION dart at %s from %s, state %s, flying %s" % [str(to), str(from), d.state, d.flight != null and d.flight.active])
		pl.rifle.test_from = from
		pl.rifle.test_dir = (to - from).normalized()
		pl.rifle.test_steady = true
		if not pl.rifle.fire():
			_fail("the dart did not fire (%s)" % pl.rifle.status())
			return
		_fired = _f
	elif _fired > 0 and _f == _fired + 20:
		if d.dart_dose <= 0.0 or pl.rifle.darts != int(def["darts"]) - 1:
			_fail("the dart did not strike (dose %.2f, darts %d, %s)" % [d.dart_dose, pl.rifle.darts, pl.rifle.last])
			return
	elif _fired > 0 and _f > _fired + 20 and _f < _fired + 600 and ms.phase == "wait" and _fired < 100000:
		if not Predation.takes(_hunter(), d, Vector2(1.0e9, 1.0e9)):
			_fail("a sleeping stray is not fair game")
			return
		print("MISSION stray down after %.1f s, rangers in %.0f s" % [ms.elapsed, ms.rangers_left])
		ms.rangers_left = 1.0
		_fired = 100000
	elif _fired == 100000 and ms.status == "won":
		if d.visible or not d.carried or Missions.best(ms.id) <= 0.0:
			_fail("won but the stray was not taken home or the time not kept")
			return
		print("MISSION stray home in %s" % Missions.time_text(ms.elapsed))
		Game.test_state["mission_stage"] = 1
		ms.restart()
	elif _f > 2000:
		_fail("timed out (%s, %s, dose %.2f)" % [ms.status, ms.phase, d.dart_dose])


func _hunter() -> Dinosaur:
	for h in Game.dinosaurs:
		if h.species == "allosaurus" and not h.dead:
			return h
	return null
