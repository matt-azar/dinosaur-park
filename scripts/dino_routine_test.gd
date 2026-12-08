class_name DinoRoutineTest
extends Node
## --demo --dinotest: observe an ordinary day, then exercise interruptions
## and relationships that would be rare (or destructive) in the demo park.

var observed := {}
var traits := {}
var failures: Array[String] = []
var start_day := 0
var midpoint_nap := false
var replied := false


func _process(_delta: float) -> void:
	if start_day == 0:
		Game.day_time = 0.0
		start_day = Game.day
		for d in Game.dinosaurs:
			traits[d.routine.temperament] = true
		for offset in [Vector2i(-15, 33), Vector2i(-14, 32), Vector2i(-14, 34)]:
			Game.map.add_tree(Vector2i(Game.map_cells / 2, 0) + offset)
		return
	for d in Game.dinosaurs:
		if not observed.has(d.state):
			observed[d.state] = d.state_name()
		if d.state == Dinosaur.State.DOZE and Game.day_time > 0.36 and Game.day_time < 0.62:
			midpoint_nap = true
		replied = replied or d.routine.familiar != -1
	if start_day == Game.day:
		return
	_check(traits.size() > 1, "hatchlings have distinct temperaments")
	for activity in [Dinosaur.State.EAT, Dinosaur.State.DRINK, Dinosaur.State.FOLLOW, Dinosaur.State.GREET,
			Dinosaur.State.WATCH, Dinosaur.State.PATROL, Dinosaur.State.INVESTIGATE]:
		_check(observed.has(activity), "observed " + Dinosaur.STATE_NAMES[activity])
	_check(midpoint_nap and replied, "midday rest and a completed call and answer")
	for d in Game.dinosaurs:
		_check(not d.dead and not d.loose and d.health > 0.8, "%s healthy and contained" % d.display_name)
	_check_interruptions()
	_check_pack_hunt()
	_check_swimming()
	print("DINOTEST %s (day's activities %s; %d temperaments; midday rest %s; answered calls %s)" % [
		"PASS" if failures.is_empty() else "FAIL", observed.values(), traits.size(), midpoint_nap, replied])
	get_tree().quit(0 if failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("DINOTEST failed: ", what)


func _stand(d: Dinosaur, c: Vector2i) -> void:
	d.place_at(c)
	d.state = Dinosaur.State.IDLE
	d.sleep_left = 0.0
	d.hunger = 0.1
	d.thirst = 0.1
	d.routine.social_cooldown = 0.0
	d.routine.fatigue = 0.1
	d.routine.familiar = -1


func _check_interruptions() -> void:
	var a := Game.dinosaurs[0]
	var b := Game.dinosaurs[1]
	var c := Vector2i(Game.map_cells / 2 - 13, 35)
	var hunter := Game.dinosaurs[4]
	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	_check(a.routine._near_companion(b), "within greeting distance")
	_check(a.routine._greet(b), "pair accepts greeting")
	a.tranquilize(20.0)
	b._act(2.0)
	_check(b.state == Dinosaur.State.IDLE and b.routine.familiar == -1, "no answer from a sedated partner")

	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	_check(a.routine._greet(b), "second greeting")
	var fence := Vector3i(c.x + 1, c.y, 1)
	Game.map.add_fences([fence])
	a._act(0.1)
	_check(Game.map.region_of(a.cell()) == Game.map.region_of(b.cell()) and a.state != Dinosaur.State.GREET,
		"a fence spur interrupts a greeting inside one region")
	Game.map.remove_fence(fence)

	for d in Game.dinosaurs:
		if d.species == a.species and d != a and d != b:
			d.tranquilize(20.0)
	_stand(a, c)
	_stand(b, c + Vector2i(5, 0))
	a.growth = 0.2
	a.routine.choose()
	_check(a.state == Dinosaur.State.FOLLOW and a.routine.partner == b and a._goal_cell != b.cell(),
		"juvenile approaches an adult with space between bodies")
	b.carried = true
	a.routine.act(2.0)
	_check(a.state != Dinosaur.State.FOLLOW, "transport cancels following")

	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	Game.day_time = 0.5
	a.routine.bed = c
	a.routine.fatigue = 0.65
	a._decide()
	_check(a.state == Dinosaur.State.DOZE and a.sleep_left == 0.0, "midday nap without tranquilization")
	var saved := a.to_dict()
	var old_routine := a.routine
	a.routine = DinoRoutine.new(a)
	a.state = Dinosaur.State.IDLE
	a.load_dict(saved)
	_check(a.state == Dinosaur.State.DOZE and a.routine.to_dict() == old_routine.to_dict(), "rest and memories survive loading")
	a.thirst = 0.95
	a._decide()
	_check(a.state == Dinosaur.State.TO_WATER, "thirst interrupts dozing")

	_stand(a, c)
	_stand(b, c + Vector2i(-3, 0))
	_stand(hunter, c + Vector2i(6, 0))
	hunter.state = Dinosaur.State.HUNT
	hunter._target = a
	a.state = Dinosaur.State.EAT
	b.state = Dinosaur.State.DOZE
	a._decide()
	_check(a.state == Dinosaur.State.FLEE and b.state == Dinosaur.State.FLEE, "a feeding animal alarms a dozing neighbour")
	hunter.state = Dinosaur.State.IDLE

	_stand(a, c)
	_stand(b, c + Vector2i(2, 0))
	b.place_at(Vector2i(Game.map_cells / 2 + 10, 30))
	_check(a.routine._companion() == null, "separate exhibits cannot supply companions")
	var legacy := a.to_dict()
	legacy.erase("routine")
	legacy.erase("doze")
	a.routine = DinoRoutine.new(a)
	a.load_dict(legacy)
	var old_trait := a.routine.temperament
	a.routine = DinoRoutine.new(a)
	a.load_dict(legacy)
	_check(old_trait == a.routine.temperament and a.routine.familiar == -1, "old saves receive a repeatable profile")


func _check_pack_hunt() -> void:
	var c := Vector2i(Game.map_cells / 2 - 13, 35)
	var prey := Game.dinosaurs[0]
	_stand(prey, c + Vector2i(1, 0))
	prey.growth = 1.0
	for d in Game.dinosaurs:
		if d != prey and not d.is_carnivore():
			d.carried = true
	var first := BuildTool.spawn_dino("deinonychus", c)
	var second := BuildTool.spawn_dino("deinonychus", c + Vector2i(2, 0))
	first.hunger = 0.65
	second.hunger = 0.1
	var r := Game.map.region_of(c)
	_check(first._find_prey(r) == null, "lone raptor declines adult herbivores")
	second.hunger = 0.65
	first._decide()
	second._decide()
	_check(first.state == Dinosaur.State.HUNT and second.state == Dinosaur.State.HUNT
		and first._target == prey and second._target == prey, "hungry packmates hunt the same quarry")
	var hp := prey.health
	var fence := Vector3i(c.x + 1, c.y, 1)
	Game.map.add_fences([fence])
	first._act(0.1)
	_check(prey.health == hp, "no biting through a fence spur")
	Game.map.remove_fence(fence)
	first._act(0.1)
	_check(prey.health < hp, "hunter can bite on clear ground")


func _check_swimming() -> void:
	var cx := Game.map_cells / 2
	var spino := BuildTool.spawn_dino("spinosaurus", Vector2i(cx + 14, 30))
	spino.hunger = 0.75
	var habitat := spino.water_habitat
	var poor := spino._compute_comfort()
	var small := habitat.parent.size()
	_check(small > 0 and small < SpinoWater.REQUIRED, "small pond counts only its swimming area")
	Game.terrain.apply_brush(Vector2(cx + 10, 25), 6.0, "flatten", 1.0, -2.8)
	var better := spino._compute_comfort()
	_check(habitat.parent.size() >= SpinoWater.REQUIRED and better > poor, "enlarging a pond improves welfare")
	# An island in the pond is still inside the exhibit: only its own cells
	# stop being water.
	var full := habitat.parent.size()
	var comfort := spino._compute_comfort()
	for i in 4:
		Game.terrain.apply_brush(Vector2(cx + 10, 25), 2.0, "flatten", 1.0, 1.0)
	var with_island := spino._compute_comfort()
	var left := habitat.parent.size()
	var island := Game.map.region_of(Vector2i(cx + 10, 25))
	_check(Game.map.is_walkable(Vector2i(cx + 10, 25)) and island != Game.map.region_of(spino.cell()), "the brush made an island in the pond")
	_check(left >= SpinoWater.REQUIRED and left < full and full - left <= 16 and is_equal_approx(with_island, comfort),
		"an island takes only its own cells from the swimming water (%d to %d)" % [full, left])
	_check(spino._go_eat() and spino.state == Dinosaur.State.TO_SWIM, "hungry Spinosaurus chooses to fish")
	var swam := false
	var fished := false
	for i in 3600:
		spino._process(1.0 / 120.0)
		swam = swam or (spino.state == Dinosaur.State.SWIM and Game.map.is_water(spino.cell()))
		fished = fished or (spino.state == Dinosaur.State.FISH and Game.map.is_water(spino.cell()))
		if fished and spino.state == Dinosaur.State.IDLE:
			break
	_check(swam and fished and spino.hunger < 0.55 and Game.map.is_walkable(spino.cell()), "swims, catches food and returns to dry land")
	print("SPINOTEST water cells %d to %d, comfort %.2f to %.2f, swam %s, fished %s" % [small, habitat.parent.size(), poor, better, swam, fished])
