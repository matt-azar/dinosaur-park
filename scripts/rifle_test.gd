class_name RifleTest
extends Node
## --reserve --speed=4 --rifletest: the owner's rifle and staying alive in a
## nature reserve (Rifle, Survival, Player.stance). Armed on foot, seen less
## crouched and lying down, a goat and a raptor shot, cutting meat from the kill, a
## herbivore running from the sound, a wounded Allosaurus turning on him,
## drinking at fresh water and not at the sea, death by thirst and by a bite
## back to the park view, and nothing of it in a park.

var failures: Array[String] = []
var _stage := 0
var _t := 0.0
var _row := ParkMap.NO_CELL     # a run of open level ground along +X
var _pl: Player
var _rifle: Rifle
var _goat: Stock
var _raptor: Dinosaur
var _edmo: Dinosaur
var _allo: Dinosaur


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("RIFLETEST failed: ", what)


func _at(dx: int) -> Vector2i:
	return _row + Vector2i(dx, 0)


## Open, dry, treeless and nearly level for `n` cells east of `c`, with no
## rise in the line of fire.
func _open_row(c: Vector2i, n: int) -> bool:
	var map := Game.map
	var h0 := Game.terrain.height_at(map.cell_center(c).x, map.cell_center(c).z)
	for k in n:
		var o := c + Vector2i(k, 0)
		for side in [-1, 0, 1]:
			var q: Vector2i = o + Vector2i(0, side)
			if not map.in_bounds(q) or not map.is_walkable(q) or map.is_water(q):
				return false
		var p := map.cell_center(o)
		# Nothing rising above his feet, or a shot along the row meets the ground.
		var h := Game.terrain.height_at(p.x, p.z)
		if h - h0 > 0.6 or h0 - h > 2.0:
			return false
	return true


func _aim_at(p: Vector3) -> void:
	var eye := _pl.eye()
	_rifle.test_from = eye
	_rifle.test_dir = (p - eye).normalized()


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	_t += dt
	var rig: CameraRig = get_parent().rig
	match _stage:
		0:
			_check(Game.reserve, "a reserve")
			var map := Game.map
			for z in range(10, map.n - 10, 2):
				for x in range(10, map.n - 58, 2):
					if _open_row(Vector2i(x, z), 48):
						_row = Vector2i(x, z)
						break
				if _row != ParkMap.NO_CELL:
					break
			_check(_row != ParkMap.NO_CELL, "open ground for the range")
			if _row == ParkMap.NO_CELL:
				_finish()
				return
			# Clear the range of trees.
			for k in range(-2, 50):
				for side in range(-3, 4):
					var q := _at(k) + Vector2i(0, side)
					if map.in_bounds(q) and map.tree[map.idx_v(q)] != 0:
						map.remove_tree(q)
			# Nothing else about to interfere: put every animal to sleep far off.
			for d in Game.dinosaurs.duplicate():
				d.die("old age")
			rig.focus(map.cell_center(_at(0)))
			Wind.fixed = Vector2(-1, 0)   # the animals of this test stand upwind of him (WildTest has the scent)
			rig.toggle_walk()
			_pl = Game.player
			_pl.position = map.cell_center(_at(0))
			_pl.heading = -PI * 0.5
			_pl._wet(0.016)
			_pl._swim = 0.0
			_rifle = _pl.rifle
			_check(_rifle != null and _pl.armed(), "armed on foot in a reserve")
			_rifle.test_steady = true
			# Iron sights (the scope is archived): the fal model with its sights laid
			# over, the view narrows only a little and no scope covers the screen.
			_rifle.aim_k = 1.0
			var sighted := Rifle._with_sights()
			_check(sighted != null and sighted.get_surface_count() == 2 and Rifle._mesh.resource_path.ends_with("rifle_iron.res"), "the iron-sighted rifle model with its sights")
			_check(_rifle.at_eye() and not _rifle.scoped(), "at the eye over iron sights, no scope")
			_check(is_equal_approx(_rifle.fov(70.0), 70.0 / Rifle.IRON_POWER), "iron sights narrow the view only %.2fx" % Rifle.IRON_POWER)
			_rifle.aim_k = 0.0
			# Seen less crouched, less again lying down.
			var eye := map.cell_center(_at(14)) + Vector3.UP * 2.0
			_pl.stance = Player.Stance.STAND
			var standing := _pl.noticed_by(eye, Dinosaur.OWNER_WARY)
			_pl.cycle_stance()
			var crouched := _pl.noticed_by(eye, Dinosaur.OWNER_WARY)
			var low_eye := _pl.eye().y
			_pl.cycle_stance()
			_check(_pl.stance == Player.Stance.PRONE, "C goes round to lying down")
			var prone := _pl.noticed_by(eye, Dinosaur.OWNER_WARY)
			var near_eye := map.cell_center(_at(9)) + Vector3.UP * 2.0
			_pl.stance = Player.Stance.CROUCH
			var crouched_near := _pl.noticed_by(near_eye, Dinosaur.OWNER_WARY)
			_pl.stance = Player.Stance.PRONE
			var prone_near := _pl.noticed_by(near_eye, Dinosaur.OWNER_WARY)
			_check(standing and not crouched and not prone, "seen standing at 28 m, not crouched or lying down (%s %s %s)" % [standing, crouched, prone])
			_check(crouched_near and not prone_near, "seen crouched at 18 m, not lying down (%s %s)" % [crouched_near, prone_near])
			var far_eye := map.cell_center(_at(10)) + Vector3.UP * 2.0
			_pl.stance = Player.Stance.CROUCH
			_check(not _pl.noticed_by(map.cell_center(_at(15)) + Vector3.UP * 2.0, Dinosaur.OWNER_WARY * 0.6), "crouched, not seen from 30 m by a dozing animal")
			_pl.stance = Player.Stance.PRONE
			_check(_pl.eye().y < low_eye and low_eye < _pl.position.y + 1.6, "the eye lower crouched, lower again prone (%.2f %.2f %.2f)" % [_pl.eye().y, low_eye, _pl.position.y])
			_check(_pl.noticed_by(far_eye + Vector3(-17, 0, 0), Dinosaur.OWNER_WARY), "nothing hides him close up")
			_pl.stance = Player.Stance.STAND
			# A goat 24 m off.
			_goat = Game.livestock.release_grown("goat", _at(12))
			Game.livestock.coarse = false
			_stage = 1
			_t = 0.0
		1:
			if _t < 0.3:
				return
			_pl.position = Game.map.cell_center(_at(0))
			_aim_at(_goat.position + Vector3.UP * 0.45 * _goat.size())
			_check(_rifle.fire(), "the first shot goes off")
			_check(_rifle.rounds == Rifle.MAG - 1 and not _rifle.ready_to_fire(), "a round spent and the bolt to work")
			_stage = 2
			_t = 0.0
		2:
			if _rifle.in_flight() > 0 and _t < 3.0:
				return
			_check(_goat.dead, "the goat is shot dead (%s)" % _rifle.last)
			_check(_rifle.kills == 1 and _rifle.last.begins_with("Killed"), "the kill is told: " + _rifle.last)
			# A raptor at 40 m, shot in the chest.
			_raptor = BuildTool.spawn_dino("deinonychus", _at(20))
			_raptor.hunger = 0.0
			_stage = 3
			_t = 0.0
		3:
			if _t < 2.0:
				return
			_pl.position = Game.map.cell_center(_at(0))
			_check(not _raptor.dead and _raptor.state != Dinosaur.State.HUNT, "a fed raptor at 40 m leaves him alone (%s)" % Dinosaur.State.keys()[_raptor.state])
			# Facing him, so the aim at the chest is not blocked by the hips when
			# it happens to have wandered off facing away.
			_raptor._heading = atan2(_pl.position.x - _raptor.position.x, _pl.position.z - _raptor.position.z) + PI * 0.5
			_raptor.rotation.y = _raptor._heading
			var shapes: Array = _raptor.model.hit_shapes()
			_check(shapes.size() >= 12, "a dinosaur has shapes to hit (%d)" % shapes.size())
			# A chest shape he can see: the line to its middle strikes the chest first.
			var aim := _raptor.position + Vector3.UP
			var found := false
			var widest := 0.0
			var eye: Vector3 = _pl.position + Vector3.UP * 1.5
			for shape: Array in shapes:
				if float(shape[2]) != Rifle.CHEST:
					continue
				var c: Vector3 = shape[0]
				var struck: Array = _raptor.model.ray_hit(eye, (c - eye).normalized(), 500.0)
				if not struck.is_empty() and float(struck[1]) == Rifle.CHEST and float(shape[1]) > widest:
					aim = c
					found = true
					widest = shape[1]
			_check(found, "its chest can be seen and struck")
			_aim_at(aim)
			_rifle._bolt = 0.0
			_check(_rifle.fire(), "a second shot")
			_stage = 4
			_t = 0.0
		4:
			if _rifle.in_flight() > 0 and _t < 3.0:
				return
			_check(_raptor.dead and _raptor.cause_of_death == "shot by you", "the raptor shot dead (%s, %s)" % [_rifle.last, _raptor.cause_of_death])
			# Eat from it.
			_pl.position = _raptor.position + Vector3(-1.5, 0, 0)
			_pl.hunger = 0.8
			var t := _pl.target()
			_check(String(t.get("survival", "")) == "cut", "E offers to cut meat at the kill: " + String(t.get("prompt", "")))
			var meat := Livestock.meat_on(_raptor)
			_pl.interact()
			_check(int(_pl.pack["raw"]) > 0 and Livestock.meat_on(_raptor) < meat, "he cuts raw meat into his pack (%s)" % str(_pl.pack))
			Ailments.sure = 1
			Camp.eat(_pl)
			_check(_pl.hunger < 0.8 and _pl.sick > 0.0, "raw meat feeds a little and sits badly")
			Ailments.sure = -1
			_pl.sick = 0.0
			_pl.pack["raw"] = 0
			_pl.position = Game.map.cell_center(_at(0))
			# An Edmontosaurus at 70 m runs from the sound of a shot.
			_edmo = BuildTool.spawn_dino("edmontosaurus", _at(35))
			_stage = 5
			_t = 0.0
		5:
			if _t < 2.0:
				return
			_edmo.state = Dinosaur.State.IDLE
			_edmo._route.clear()
			_rifle._bolt = 0.0
			_aim_at(Game.map.cell_center(_at(5)) + Vector3.DOWN)
			_check(_rifle.fire(), "a shot into the ground")
			_check(_edmo.state == Dinosaur.State.FLEE, "the Edmontosaurus runs from the shot (%s)" % Dinosaur.State.keys()[_edmo.state])
			_edmo.die("old age")
			# A grown Allosaurus at 90 m, fed: it leaves him be until it is shot.
			_allo = BuildTool.spawn_dino("allosaurus", _at(45))
			_allo.hunger = 0.0
			_stage = 6
			_t = 0.0
		6:
			if _t < 2.0:
				return
			_pl.position = Game.map.cell_center(_at(0))
			_check(_allo.state != Dinosaur.State.HUNT, "a fed Allosaurus at 90 m leaves him be")
			_rifle._bolt = 0.0
			_rifle.rounds = 0
			_check(not _rifle.fire(), "an empty magazine does not fire")
			_check(_rifle.status() == "Reloading", "and it reloads by itself")
			_rifle._reload = 0.0
			_rifle.rounds = Rifle.MAG
			_aim_at(_allo.position + Vector3.UP * _allo.model.head_height() * 0.55)
			_check(_rifle.fire(), "a shot at the Allosaurus")
			_stage = 7
			_t = 0.0
		7:
			if _rifle.in_flight() > 0 and _t < 3.0:
				return
			_check(_allo.health < 1.0 and not _allo.dead, "the Allosaurus is hit and lives (%s)" % _rifle.last)
			_check(_allo.state == Dinosaur.State.HUNT and _allo._target == _pl, "the wounded Allosaurus comes for him (%s)" % Dinosaur.State.keys()[_allo.state])
			_stage = 8
			_t = 0.0
		8:
			# It reaches him: one death, back to the park view, whole again.
			if rig.walking() and _t < 60.0:
				return
			_check(not rig.walking(), "killed by the Allosaurus, he is back in the park view")
			_check(_pl.deaths == 1 and _pl.health == 1.0, "a death counted and he is whole again")
			_allo.die("old age")
			# Drinking: fresh water yes, the sea no.
			var map := Game.map
			var fresh := ParkMap.NO_CELL
			var salt := ParkMap.NO_CELL
			for z in range(2, map.n - 2):
				for x in range(2, map.n - 2):
					var c := Vector2i(x, z)
					if not map.is_walkable(c) or map.is_water(c):
						continue
					var w := Survival.water_near(map.cell_center(c))
					if w == 1 and fresh == ParkMap.NO_CELL:
						fresh = c
					elif w == 2 and salt == ParkMap.NO_CELL:
						salt = c
				if fresh != ParkMap.NO_CELL and salt != ParkMap.NO_CELL:
					break
			rig.toggle_walk()
			_pl._wet(0.016)
			_pl._swim = 0.0
			if fresh != ParkMap.NO_CELL:
				_pl.position = map.cell_center(fresh)
				_pl._wet(0.016)
				_check(_pl.armed(), "armed again on the next walk")
				_pl.thirst = 0.7
				var t := _pl.target()
				_check(String(t.get("survival", "")) == "drink", "E drinks at fresh water")
				_pl.interact()
				_check(_pl.thirst == 0.0, "drinking slakes his thirst")
			else:
				print("RIFLETEST note: no fresh water on this island")
			if salt != ParkMap.NO_CELL:
				_pl.position = map.cell_center(salt)
				_pl.thirst = 0.7
				_pl.interact()
				_check(_pl.thirst == 0.7, "the sea does not slake it")
			# Thirst kills.
			_pl.position = map.cell_center(_at(0))
			_pl.thirst = 1.0
			_pl.health = 0.01
			_stage = 9
			_t = 0.0
		9:
			if rig.walking() and _t < 10.0:
				return
			_check(not rig.walking() and _pl.deaths == 2, "dead of thirst, back in the park view")
			_check(_pl.thirst < 0.5 and _pl.hunger < 0.5, "fed and watered on the next walk")
			_night_start(rig)
		10:
			# Night falls at 22:00 and holds, dark.
			if not Game.dark() and _t < 20.0:
				return
			_check(Game.dark(), "night falls in a reserve")
			_check(Game.clock_minutes() >= 22 * 60, "the clock reads past 22:00 (%d)" % Game.clock_minutes())
			_check(Game.livestock.night(), "the herds know it is night")
			_check(_trike.night_rest() and not _night_raptor.night_rest(), "the Triceratops sleeps through it, the raptor does not")
			_day = Game.day
			_stage = 11
			_t = 0.0
		11:
			# Gone to bed at some point in it (a check of one moment caught it
			# Resting between two choices once other animals' moves changed).
			if _trike.state in [Dinosaur.State.DOZE, Dinosaur.State.TO_REST]:
				_trike_bed = true
			if _t < 40.0:
				return
			_check(Game.dark() and Game.clock_minutes() < 22 * 60 + 8 * 60, "still night after 40 game-seconds")
			_check(_trike_bed or _trike.state in [Dinosaur.State.DOZE, Dinosaur.State.TO_REST], "the Triceratops has gone to bed (%s)" % _trike.state_name())
			_check(_pl.busy == "camp", "he sleeps on")
			_stage = 12
			_t = 0.0
		12:
			# Dawn: the next day at 06:00, and he wakes rested.
			if Game.dark() and _t < Game.NIGHT_LENGTH + 10.0:
				return
			_check(not Game.dark() and Game.day == _day + 1, "a new day after the night (day %d)" % Game.day)
			_check(Game.clock_minutes() < 6 * 60 + 5, "the day starts at 06:00 (%d)" % Game.clock_minutes())
			_check(_pl.busy == "" and _pl.energy >= 1.0, "he wakes rested at dawn (%s, %.2f)" % [_pl.busy, _pl.energy])
			# Spent, he falls asleep where he stands, and a move gets him up.
			_pl.energy = 0.0005
			_stage = 13
			_t = 0.0
		13:
			if _t < 1.0:
				return
			_check(_pl.busy == "camp", "out of energy he falls asleep")
			_pl.cancel_busy()
			_check(_pl.busy == "", "a move key gets him up")
			_pl.energy = 0.1
			_check(not _pl.running(), "too tired to run")
			print("RIFLETEST night and sleep checked (day %d, %02d:%02d)" % [Game.day, Game.clock_minutes() / 60, Game.clock_minutes() % 60])
			rig.toggle_walk()
			_finish()


var _trike: Dinosaur
var _trike_bed := false
var _night_raptor: Dinosaur
var _day := 0


## Matt, 2026-12-11: he needs sleep, and a reserve has real nights.
func _night_start(rig: CameraRig) -> void:
	rig.toggle_walk()
	_pl.position = Game.map.cell_center(_at(0))
	_pl._wet(0.016)
	_pl._swim = 0.0
	_pl.stance = Player.Stance.STAND
	_pl.energy = 0.9
	_pl.sleep_rough()
	_check(_pl.busy == "", "not tired enough to sleep")
	_pl.energy = 0.5
	_pl.sleep_rough()
	_check(_pl.busy == "camp" and _pl.stance == Player.Stance.PRONE, "Z sleeps when tired")
	_check(_pl.exposed(), "asleep in the open, the hunters can find him")
	_check(_pl.stealth() < 0.3, "asleep he shows little")
	_pl._spared = 1.0e6   # (nothing comes for him while the night is measured)
	_trike = BuildTool.spawn_dino("triceratops", _at(-40))
	_night_raptor = BuildTool.spawn_dino("deinonychus", _at(44))
	Game.day_time = 0.998
	_stage = 10
	_t = 0.0


## Matt, 2026-12-11: a head shot kills anything in one, body shots by weight.
func _damage_rules() -> void:
	for sp in ["deinonychus", "allosaurus", "tyrannosaurus", "brachiosaurus"]:
		var kg := float(Game.SPECIES[sp]["mass"])
		var chest := ceili(1.0 / Rifle.share(kg, Rifle.CHEST))
		var body := ceili(1.0 / Rifle.share(kg, Rifle.BODY))
		print("RIFLETEST %s %.0f kg: chest %d shots, body %d" % [sp, kg, chest, body])
	_check(Rifle.share(75.0, Rifle.CHEST) >= 1.0, "a chest shot drops a raptor")
	_check(Rifle.share(7500.0, Rifle.CHEST) < 0.25, "a Tyrannosaurus takes several chest shots")
	# Matt, 2026-12-12: a raptor or smaller dies from one hit anywhere but a leg or the tail.
	for z in [Rifle.BODY, Rifle.NECK, Rifle.LIMB, Rifle.TAIL]:
		var r := BuildTool.spawn_dino("deinonychus", _at(24))
		r.build = Dinosaur.TRAIT_HIGH
		_rifle._strike_dino(r, z, r.position)
		_check(r.dead == (z >= Rifle.BODY), "a raptor hit in zone %.2f %s" % [z, "dies" if z >= Rifle.BODY else "lives"])
		if not r.dead:
			r.remove()
	var quetz := BuildTool.spawn_dino("quetzalcoatlus", _at(26))
	quetz.build = Dinosaur.TRAIT_LOW
	_check(not Rifle.one_shot(quetz, Rifle.BODY), "a grown Quetzalcoatlus is not a one-shot kill (%.0f kg)" % quetz.weight_kg())
	var chick := BuildTool.spawn_dino("thescelosaurus", _at(26), 1.0, 0.0)
	_check(Rifle.one_shot(chick, Rifle.BODY), "a young Thescelosaurus under a raptor's weight is (%.0f kg)" % chick.weight_kg())
	quetz.remove()
	chick.remove()
	var rex := BuildTool.spawn_dino("tyrannosaurus", _at(30))
	_rifle._strike_dino(rex, Rifle.VITAL, rex.position)
	_check(rex.dead, "a head shot kills a grown Tyrannosaurus")
	_check(_rifle.mark_kill and _rifle.mark_head and _rifle.mark_t == Rifle.MARK_KILL_TIME, "a kill shows the red hit marker")
	# The rifle moves while the bolt is worked and a reload goes on, and is still once it may fire.
	var keep := [_rifle._bolt, _rifle._reload, _rifle.ammo]
	_rifle.ammo = "round"
	_rifle._reload = 0.0
	_rifle._bolt = Rifle.BOLT_TIME - (Rifle.OPEN_AT + 0.1)
	var mid := _rifle.work()
	_rifle._bolt = 0.0
	_check(mid != Transform3D.IDENTITY and _rifle.work() == Transform3D.IDENTITY, "working the bolt moves the rifle and it settles when ready")
	_rifle._reload = Rifle.RELOAD_TIME * 0.5
	_rifle._reload_n = 3
	_check(_rifle.work().origin.y < -0.05, "reloading lowers the rifle")
	_check(Rifle.R_CLOSE_AT + 0.14 <= Rifle.RELOAD_TIME and Rifle.ROUND_FIRST + Rifle.ROUND_GAP * (Rifle.MAG - 1) < Rifle.R_CLOSE_AT, "every round goes in before the bolt closes")
	_rifle._bolt = keep[0]
	_rifle._reload = keep[1]
	_rifle.ammo = keep[2]
	var brach := BuildTool.spawn_dino("brachiosaurus", _at(36))
	_rifle._strike_dino(brach, Rifle.BODY, brach.position)
	_check(not brach.dead and brach.health > 0.9, "a body shot only wounds a Brachiosaurus (%.2f)" % brach.health)
	# Matt, 2026-12-12: a hit shows, and a leg hit slows it.
	var fast := brach.vigor()
	_check(brach._stagger > 0.0 and brach.lame == 0.0, "a body hit staggers but does not lame")
	_rifle._strike_dino(brach, Rifle.LIMB, brach.position)
	_check(brach.lame > 0.0 and brach.vigor() < fast * 0.8, "a leg hit lames (%.2f, vigor %.2f from %.2f)" % [brach.lame, brach.vigor(), fast])
	_check(float(brach.to_dict().get("lame", 0.0)) == brach.lame, "lameness is saved")
	_rifle._strike_dino(brach, Rifle.VITAL, brach.position)
	_check(brach.dead, "a head shot kills a Brachiosaurus")
	_flyer_falls()


## Matt, 2026-12-12: a Quetzalcoatlus shot in flight fell to the ground at once.
func _flyer_falls() -> void:
	var q := BuildTool.spawn_dino("quetzalcoatlus", _at(10))
	if q == null or q.flight == null:
		_check(false, "a Quetzalcoatlus to fly")
		return
	q.flight.start_to(q, Game.map.cell_center(_at(60)))
	for i in 240:
		q.flight.step(q, 1.0 / 30.0, 1.0 / 30.0)
	var ground := Game.map.road_y(q.position.x, q.position.z)
	var high := q.position.y - ground
	_check(high > 10.0, "the Quetzalcoatlus is aloft (%.1f m)" % high)
	q.shot(q.max_health() * 2.0, "shot by you", _pl.position)
	for i in 6:
		if q.flight.falling:
			break
		q._process(1.0 / 60.0)
	_check(q.flight.active and q.flight.falling and q.position.y - ground > high * 0.8, "a shot flyer falls, not jumps down (%.1f m)" % (q.position.y - ground))
	var t := 0.0
	while q.flight.active and t < 20.0:
		q.flight.step(q, 1.0 / 30.0, 1.0 / 30.0)
		t += 1.0 / 30.0
	_check(not q.flight.active and t > 1.0, "it reaches the ground after %.1f s" % t)
	print("RIFLETEST shot flyer fell %.1f m in %.1f s" % [high, t])


func _finish() -> void:
	if _rifle != null and not _pl.rig.walking():
		_damage_rules()
	if _rifle != null:
		print("RIFLETEST shots %d, hits %d, kills %d" % [_rifle.shots, _rifle.hits, _rifle.kills])
	print("RIFLETEST PASS" if failures.is_empty() else "RIFLETEST FAIL: %s" % ", ".join(failures))
	get_tree().quit(0 if failures.is_empty() else 1)
