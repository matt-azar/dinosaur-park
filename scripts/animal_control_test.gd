extends Node
## --deterministic --playas=pig|tyrannosaurus --playastest
## Real input across the herd tick. Check steering, a fence, the same row as
## the herd sees, hunger, drinking, single clicks, cooldown and water entry.
## The seeded bank pursuit is in --mission=pig --missiontest.

var failed := false
var start := Vector3.ZERO
var edge := ParkMap.NO_EDGE
var goat: Stock
var bank := ParkMap.NO_CELL
var croc: Dinosaur
var quarry: Player
var afloat: Array
var dummy: Dinosaur
var after_hit := 0.0
var food := 0.0
var pasture := 0.0
var fruit := ParkMap.NO_CELL


func check(ok: bool, what: String) -> void:
	print("ANIMAL ", what, " ", ok)
	failed = failed or not ok


func key(action: String, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = Keys.keys(action)[0]
	event.physical_keycode = event.keycode
	event.pressed = down
	Input.parse_input_event(event)


func click() -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = get_viewport().get_visible_rect().size * 0.5
		Input.parse_input_event(event)


func tap(action: String) -> void:
	key(action, true)
	key(action, false)


func _process(_delta: float) -> void:
	var pl := Game.player
	var control := pl.animal
	var map := Game.map
	var a := control.body as Stock
	var d := control.body as Dinosaur
	match Sim.tick:
		2:
			check(pl.rig.mode == "third" and not pl.exposed(), "no second prey")
			pl.rig.toggle_walk()
			check(pl.rig.mode == "third", "locked to animal")
			pl.rig.toggle_view()
			check(pl.rig.mode == "first", "first person")
			pl.rig.toggle_view()
			check(pl.rig.mode == "third", "third person")
			var c := map.nearest_walkable(Vector2i(128, 45), 12)
			if a != null:
				a.place(map.cell_center(c))
				check(Animals.stock_of(a.row) == a, "stock row")
			else:
				d.place_at(c)
				d._heading = 0.0
				check(Animals.dino_of(d.row) == d, "dinosaur row")
			start = control.body.position
			control.body.health = 0.8
			control.body.hunger = 0.5
			control.body.thirst = 0.3
			pl.rig.face_direction(Vector3.BACK, 0.25)
			edge = map.edge_between(c + Vector2i(0, 5), c + Vector2i(0, 6))
			var line: Array[Vector3i] = []
			for x in range(-5, 6):
				line.append(edge + Vector3i(x, 0, 0))
			map.add_fences(line)
			map.ensure_regions()
		18:
			var bars := SurvivalHud.vital_values(pl)
			var elapsed := 16.0 * Sim.TICK
			var hunger_s := Stock.HUNGER_DAYS * Game.DAY_LENGTH if a != null else Animals.K.dget(d.row, Animals.D_MEAL) * Game.DAY_LENGTH
			check(SurvivalHud.shown() and bars.size() == 3 and bars[0] > 0.8 and bars[2] < 0.7, "shared vitals heal and drain")
			check(is_equal_approx(bars[1], 0.5 - elapsed / hunger_s), "food drains once per tick")
			control.body.health = 1.0
			check(control.body.position.distance_to(start) < 0.1, "no autonomous movement")
			key("forward", true)
		80:
			key("forward", false)
			var advance := control.body.position.z - start.z
			check(advance > 3.0 and control.body.position.z < map.edge_midpoint(edge).z, "forward to fence %.2f" % advance)
		88:
			var c := map.world_to_cell(start)
			if a != null:
				a.place(start)
				dummy = BuildTool.spawn_dino("thescelosaurus", c + Vector2i.DOWN)
				dummy.position = start + Vector3.BACK * 1.2
				dummy.dart(20.0)
			else:
				d.place_at(c)
				goat = Game.livestock.release_grown("goat", c + Vector2i.DOWN)
				goat.place(map.cell_center(c + Vector2i.DOWN))
			click()
		91:
			check(control._attack_s >= 0.0 and (dummy.health == 1.0 if a != null else not goat.dead), "wind-up before contact")
			if a != null:
				check(a.head > 0.2, "snout lowered")
		96:
			check(pl.rifle.mark.t > 0.0, "click registered a hit")
			if a != null:
				after_hit = dummy.health
				check(after_hit < 1.0 and a.head < 0.0, "tusks connected on the upward toss")
			else:
				check(goat.dead and pl.rifle.mark.kill, "bite killed livestock")
			click()
		107:
			check(control._attack_s < 0.0, "second click during recovery ignored")
			if a != null:
				check(dummy.health >= after_hit, "one gore only")
				pasture = Game.livestock.pasture(a.cell())
			food = control.body.hunger
			tap("eat")
		125:
			check(control.body.hunger < food, "meal filled the shared food bar")
			if a != null:
				check(a.head > 0.5 and Game.livestock.pasture(a.cell()) < pasture, "rooting took pasture")
			else:
				check(d.state == Dinosaur.State.EAT and goat.meat < goat.full_meat(), "feeding took meat")
		140:
			if a != null:
				fruit = a.cell() + Vector2i.DOWN
				Wildlife.all_bear = true
				map.add_tree(fruit)
				food = a.hunger
				tap("eat")
		143:
			if a != null:
				check(a.hunger < food and Game.wildlife.forage_left(fruit) < 1.0, "foraging takes a handful")
				Wildlife.all_bear = false
			var banks := map.drink_shore(map.region_of(map.world_to_cell(start)))
			check(not banks.is_empty(), "freshwater bank")
			if not banks.is_empty():
				var c := Vector2i(banks[0] % map.n, banks[0] / map.n)
				if a != null:
					a.place(map.cell_center(c))
				else:
					d.place_at(c)
				tap("use")
		152:
			check(a.state == "drink" and a.head > 0.5 if a != null else d.state == Dinosaur.State.DRINK, "drinking pose")
		165:
			check(control.body.thirst < 0.01, "fresh water filled the shared water bar")
			if a != null:
				for z in range(1, map.n - 1):
					var c := Vector2i(128, z)
					if map.is_walkable(c) and map.is_water(c + Vector2i.UP):
						bank = c
						a.place(map.cell_center(c))
						pl.rig.face_direction(Vector3.FORWARD, 0.0)
						key("forward", true)
						break
			else:
				d.place_at(map.world_to_cell(start))
		190:
			if a != null:
				a.thirst = 0.5
				tap("use")
				key("forward", false)
				afloat = SurvivalHud.vital_values(pl)
				check(a.in_water() and a.position.y >= Game.WATER_LEVEL - 0.41, "pig afloat")
		220:
			check(control.alive(), "still alive")
			if a != null:
				check(a.in_water() and Animals.stock_of(a.row) == a, "survives repeated stock decisions in water")
				var bars := SurvivalHud.vital_values(pl)
				check(Survival.water_near(a.position) == 2 and a.thirst > 0.5, "seawater does not restore water")
				check(bars[1] < afloat[1] and bars[2] < afloat[2], "food and water drain while swimming")
				croc = BuildTool.spawn_dino("deinosuchus", bank)
				croc.position = map.cell_center(a.cell() + Vector2i(4, 0))
				croc.water_habitat.bank = bank
				croc.water_habitat.mode = "swim"
				croc.state = Dinosaur.State.SWIM
				croc.hunger = 0.6
				check(croc._in_water(), "hunter starts in water")
			else:
				# A mission supplies a separate exposed owner. His health,
				# not the camera driver's, must take the normal bite.
				quarry = Player.new()
				quarry.process_mode = Node.PROCESS_MODE_DISABLED
				quarry.rig = pl.rig
				add_child(quarry)
				quarry.position = d.position + Vector3.BACK * 2.0
				control.prey = quarry
				pl.rig.toggle_view()
				click()
		230:
			if quarry != null:
				check(quarry.health < 1.0 and quarry.health > 0.0 and pl.health == 1.0, "mission owner bitten")
		286:
			if a != null:
				check(a.dead or a.health < 1.0, "swimmer reached pig")
			print("PLAYASTEST ", "FAIL" if failed else "PASS")
			get_tree().quit(1 if failed else 0)
