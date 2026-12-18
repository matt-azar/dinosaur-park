# Extra measurements in the 0.3.1 main scene. No modified files enter the
# reference tree. Use reference.py --probe tools/comparison/field.gd
# --marker "FIELD PROBE PASS" -- --brushtest --reserve --cells=128 --speed=0
	if _frame != 10:
		return
	var bank := ParkMap.NO_CELL
	for z in range(2,map.n-3):
		for x in range(2,map.n-3):
			var at := Vector2i(x,z)
			if map.is_water(at) or not map.is_water(at+Vector2i.RIGHT):
				continue
			if map.can_place_fence(Vector3i(x+1,z,1)) and map.can_place_fence(Vector3i(x+1,z+1,1)):
				bank = at
				break
		if bank != ParkMap.NO_CELL:
			break
	assert(bank != ParkMap.NO_CELL)
	var coast := Vector3i(bank.x+1,bank.y,1)
	if not Game.has(&"survival"):
		map.add_fences([coast,coast+Vector3i(0,1,0)])
		print("FIELD park gate at water=",map.can_place_gate(coast))
		var safe := Game.terrain.landing_cell()
		rig.focus(map.cell_center(safe))
		rig.toggle_walk()
		var guest := Game.player
		guest.position = map.cell_center(safe + Vector2i(3, 8))
		guest.health = 0.0
		guest._mauled(null)
		print("FIELD landing health=", guest.health, " protection=", guest._spared, " cell=", map.world_to_cell(guest.position))
		var office := BuildTool.spawn_building("park_hq", _dry_spot(6, 16, 4, 12, 1.5))
		guest.health = 0.0
		guest._mauled(null)
		print("FIELD HQ=", guest._recovery_building(guest.position) == office, " health=", guest.health, " protection=", guest._spared)
		var clinic := BuildTool.spawn_building("first_aid", _dry_spot(4, 25, 4, 20, 1.5))
		var cash := Game.money
		guest.health = 0.0
		guest._mauled(null)
		print("FIELD clinic=", guest._recovery_building(guest.position) == clinic, " health=", guest.health, " protection=", guest._spared, " fee=", cash - Game.money)
		guest.energy = 1.0
		guest.hunger = 0.0
		guest.thirst = 0.0
		guest.bladder = 0.0
		guest.moving = true
		Needs.step_owner(guest, 300.0, Needs.PARK)
		print("FIELD walked 300s=", [guest.hunger,guest.thirst,guest.bladder,guest.energy])
		guest.busy = "sit"
		Needs.step_owner(guest, 3.0, Needs.PARK)
		var rest := guest.energy
		Needs.serve(guest, "meal", true)
		Needs.serve(guest, "bladder", true)
		print("FIELD seated 3s=", rest, " meal and restroom=", [guest.hunger,guest.thirst,guest.bladder,guest.energy])
		guest.busy = ""
		guest.enter(office)
		var room := guest.inside
		assert(room != null)
		rig.mode = "third"
		rig._walk_dist = 10.0
		rig.yaw = 0.0
		rig._walk_pitch = 0.0
		for gap: float in [0.45, 1.35, 1.70, 6.0]:
			guest.position = room.position + Vector3(0, 0, room.half.y - gap)
			rig._walk_process()
			print("FIELD indoor gap=", gap, " eyes=", rig.close_view, " boom=", rig.camera.position.z - guest.position.z, " fov=", rig.camera.fov)
		guest.leave_building()
		print("FIELD PROBE PASS")
		get_tree().quit()
		return
	var row := ParkMap.NO_CELL
	var scout := CampTest.new()
	for z in range(12, map.n - 12, 2):
		for x in range(12, map.n - 24, 2):
			if scout._open_row(Vector2i(x, z), 18):
				row = Vector2i(x, z)
				break
		if row != ParkMap.NO_CELL:
			break
	scout.free()
	assert(row != ParkMap.NO_CELL)
	for x in range(-3, 19):
		for z in range(-3, 4):
			var c := row + Vector2i(x, z)
			if map.tree[map.idx_v(c)] != 0:
				map.remove_tree(c)
	rig.focus(map.cell_center(row))
	rig.toggle_walk()
	var pl := Game.player
	pl.position = map.cell_center(row)
	pl.heading = PI * 0.5
	pl._wet(0.016)
	pl._swim = 0.0
	assert(Survival.active(pl))
	print("FIELD owner=", row, " held=", pl.held, " pack=", pl.pack)
	# Use the original body update outside the scene tree. It samples
	# mud before the visibility check, without requiring a GPU rig.
	var clothes := OwnerBody.new()
	clothes.visible = false
	clothes.player = pl
	var mud_samples := []
	var saved_pace := pl._gait.pace
	pl.stance = Player.Stance.PRONE
	pl._gait.pace = 0.45
	for tick in range(60):
		clothes.update(1.0 / 15.0)
	mud_samples.append(clothes.mud)
	pl.stance = Player.Stance.STAND
	pl._gait.pace = 0.0
	for tick in range(30):
		clothes.update(1.0 / 15.0)
	mud_samples.append(clothes.mud)
	for flat in range(map.n * map.n):
		var wet_cell := Vector2i(flat % map.n, floori(float(flat) / map.n))
		if not map.is_water(wet_cell):
			continue
		pl.position = map.cell_center(wet_cell)
		if pl.water_depth() > 0.05 and pl.water_depth() < 1.15:
			break
	assert(pl.water_depth() > 0.05 and pl.water_depth() < 1.15)
	for tick in range(45):
		clothes.update(1.0 / 15.0)
	mud_samples.append(clothes.mud)
	pl.swimming = true
	for tick in range(60):
		clothes.update(1.0 / 15.0)
		if tick == 29 or tick == 59:
			mud_samples.append(clothes.mud)
	print("FIELD mud=", mud_samples)
	clothes.free()
	pl.position = map.cell_center(row)
	pl.swimming = false
	pl._gait.pace = saved_pace
	var gun := pl.rifle
	gun.aim_k = 0.5
	print("FIELD half spread=", gun.spread_now(), " ready=", gun.ready_to_fire(), " rounds=", gun.rounds, " spare=", gun.spare)
	gun.aim_k = 0.0
	for rate in [1, 4, 0]:
		Game.speed = rate
		assert(gun.fire())
		var spread := gun.spread_now()
		gun._process(1.149)
		var cycling := not gun.ready_to_fire()
		gun._process(0.002)
		var ready := gun.ready_to_fire()
		assert(gun.reload())
		gun._process(2.999)
		var loading := gun.rounds
		gun._process(0.002)
		print("FIELD rifle speed=", rate, " bloom=", spread, " cycling=", cycling, " ready=", ready, " loading=", loading, " rounds=", gun.rounds, " spare=", gun.spare)
		Outpost.show_note(pl, Outpost.note_by_id("relay"))
		Outpost.tick(39.9)
		var left: float = Outpost.reading.get("t", 0.0)
		Outpost.tick(0.101)
		print("FIELD note speed=", rate, " left=", left, " closed=", Outpost.reading.is_empty())
	Outpost.show_note(pl, Outpost.note_by_id("garage_1"))
	Outpost.next_note(pl)
	var closed := Outpost.reading.is_empty()
	Outpost.next_note(pl)
	print("FIELD notes=", Outpost.read, " closed=", closed, " next=", Outpost.reading)
	pl.position.x += 4.1
	Outpost.tick(0.01)
	print("FIELD walking closes=", Outpost.reading.is_empty())
	pl.position = map.cell_center(row)
	var tree := row + Vector2i.RIGHT
	map.add_tree(tree)
	pl.cycle_tool()
	for hit in range(Camp.CHOPS - 1):
		pl.axe.strike_now()
	pl.axe.swing()
	pl.axe._process(0.419)
	var before := map.tree[map.idx_v(tree)]
	pl.axe._process(0.002)
	var after := map.tree[map.idx_v(tree)]
	pl.axe._process(0.30)
	print("FIELD axe at 419=", before, " 421=", after, " wood=", pl.pack.wood, " recovered=", not pl.axe.busy())
	pl.cycle_tool()
	map.add_paths([row, tree])
	pl.pack.wood = 40
	pl.build_pick = "fence"
	var fence_ok := Camp.build(pl)
	var repeat := Camp.build(pl)
	pl.build_pick = "gate"
	var gate_ok := Camp.build(pl)
	print("FIELD path fence=", fence_ok, " duplicate=", repeat, " gate=", gate_ok, " wood=", pl.pack.wood)
	# Test shelter eligibility both before and after a kill in its near tile.
	pl.position = map.cell_center(row + Vector2i(12, 0))
	pl.build_pick = "hut"
	pl.pack.wood = 32
	var anchor := Camp.hut_origin(pl)
	var goat: Stock = Game.livestock.release_grown("goat", anchor + Vector2i(0, 1))
	var live_site := Camp.build_problem(pl, "hut")
	var target_mid := goat.position + Vector3.UP * 0.45 * goat.size()
	assert(gun._segment(pl.position + Vector3.UP * 1.5, target_mid + Vector3.RIGHT))
	assert(goat.dead)
	var dead_site := Camp.build_problem(pl, "hut")
	var raised := Camp.build(pl)
	var body := Survival.target(pl)
	if body.get("survival", "") == "cut":
		Survival.use(pl, body)
	print("FIELD shelter live=", live_site, " dead=", dead_site, " built=", raised, " wood=", pl.pack.wood, " cut=", body.get("survival", ""), " raw=", pl.pack.raw, " kills=", pl.life_kills)
	assert(raised and pl.life_kills.get("goat", 0) == 1 and pl.pack.raw == 2)
	pl.life_kills.clear()
	pl.pack.raw = 0
	var spot := map.cell_center(row + Vector2i(6, 0))
	pl.position = spot
	var trap := Snare.make(Game.entities, spot)
	var plain := trap.wait
	for i in range(-1, 2):
		map.add_tree(row + Vector2i(6 + i, 2))
	var wooded := trap._roll()
	var fire := Campfire.make(Game.entities, spot + Vector3(1,0,0), 500.0)
	pl.pack.wood = 3
	Camp.drop_pack(pl)
	pl.spear.lie_at(spot)
	var pack := Survival.target(pl)
	Survival.use(pl, pack)
	var spear := Survival.target(pl)
	Survival.use(pl, spear)
	var snare := Survival.target(pl)
	print("FIELD order=", pack.survival, ",", spear.survival, ",", snare.prompt)
	trap.sim_tick(5.0)
	var beside := trap.wait
	pl.position = map.cell_center(row + Vector2i(16,0))
	trap.sim_tick(5.0)
	var guarded := trap.wait
	fire.add_wood(1)
	print("FIELD snare plain=", plain, " ratio=", wooded/plain, " beside=", beside, " fire=", guarded, " fuel=", fire.left())
	fire.sim_tick(601.0)
	trap.sim_tick(plain + 1.0)
	trap.sim_tick(479.0)
	trap.collect(pl)
	print("FIELD catch raw=", pl.pack.raw, " age=", pl.pack.raw_t, " reset=", not trap.caught)
	trap.sim_tick(500.0)
	trap.sim_tick(480.0)
	print("FIELD theft reset=", not trap.caught, " timer=", trap.wait)
	for what in ["goat", "goat", "pig", "allosaurus"]:
		Survival.note_kill(pl, what, 123.0)
	print("FIELD trophies=", Survival.kills_text(pl.life_kills))
	pl.held = "rifle"
	pl.moving = false
	Game.night_left = 0.0
	var visibility := []
	for i in range(3):
		visibility.append(pl.stealth())
		pl.cycle_stance()
	pl.moving = true
	pl.run_on = true
	visibility.append(pl.stealth())
	Game.night_left = 30.0
	visibility.append(pl.stealth())
	pl.torch_on = true
	visibility.append(pl.stealth())
	pl.torch_on = false
	pl.moving = false
	print("FIELD stealth=", visibility)
	# Separate the field of view from the trial's moving herds. Sample at
	# 1.5 m/s from 50 m, once per original 15 Hz simulation step. Above
	# the land every ray is clear. Beneath it every long ray meets a ridge.
	var saved_position := pl.position
	var saved_heading := pl.heading
	pl.heading = 0.0
	var saved_wind: Variant = Wind.fixed
	var saved_posture := pl.stance
	Game.night_left = 0.0
	for clear: bool in [true,false]:
		var level := 300.0 if clear else -300.0
		pl.position = Vector3(129,level,129)
		for breeze: Vector2 in [Vector2.LEFT, Vector2.DOWN, Vector2(0.8,0.6), Vector2.RIGHT]:
			Wind.fixed = breeze
			var found := []
			# Three still stances followed by a sprint in daylight, at night,
			# then at night with the torch lit, as in the HUD sample above.
			for index in range(6):
				pl.stance = [Player.Stance.STAND,Player.Stance.CROUCH,Player.Stance.PRONE][index] if index < 3 else Player.Stance.STAND
				pl.moving = index >= 3
				pl.torch_on = index == 5
				Game.night_left = 30.0 if index >= 4 else 0.0
				for frame in range(501):
					var observer := Vector3(179.0 - 0.1 * frame,level + 2.5,129)
					if pl.noticed_by(observer,45.0):
						found.append(frame)
						break
			print("FIELD approach clear=",clear," wind=",breeze," first ticks=",found)
	pl.moving = false
	pl.torch_on = false
	Wind.fixed = saved_wind
	pl.heading = saved_heading
	pl.stance = saved_posture
	pl.position = saved_position
	Game.night_left = 30.0
	pl.wet = 0.0
	pl.swimming = true
	Ailments.tick(pl, 2.0)
	pl.swimming = false
	Ailments.tick(pl, 73.0)
	print("FIELD swim wet=", pl.wet, " night cold=", pl.cold)
	Game.night_left = 0.0
	Ailments.tick(pl, 150.0)
	print("FIELD sunshine wet=", pl.wet, " cold=", pl.cold)
	for rate in [0, 1, 2, 4]:
		pl.energy = 0.5
		Game.speed = rate
		pl.sleep_rough()
		var fast := Game.speed
		var rough := pl.busy
		pl.wake("")
		print("FIELD sleep start=", rate, " mode=", rough, " fast=", fast, " restored=", Game.speed)
	pl.stance = Player.Stance.STAND
	pl.energy = 1.0
	pl.hunger = 0.0
	pl.thirst = 0.0
	Needs.step_owner(pl, 480.0, Needs.RESERVE)
	print("FIELD needs 480=", [pl.hunger,pl.thirst,pl.energy])
	Needs.step_owner(pl, 420.0, Needs.RESERVE)
	print("FIELD needs 900=", [pl.hunger,pl.thirst,pl.energy])
	Needs.step_owner(pl, 60.0, Needs.RESERVE)
	pl.health = 1.0
	Survival._starved(pl, 10.0, Survival.STARVE_TIME, Survival.PARCH_TIME)
	print("FIELD needs 960=", [pl.hunger,pl.thirst,pl.energy], " combined health after 10=", pl.health)
	Survival.use(pl, {"survival":"drink"})
	pl.thirst = 1.0
	Survival.sip(pl)
	print("FIELD sip=", [pl.thirst,pl.pack.water])
	pl.health = 1.0
	pl.energy = 1.0
	pl.hunger = 0.0
	pl.thirst = 0.0
	pl.sick = 240.0
	Survival.tick(pl, 240.0)
	print("FIELD illness 240=", [pl.hunger,pl.thirst,pl.health,pl.sick])
	Ailments.sure = 1
	pl._bite_sum = 0.12
	Ailments.bitten(pl, 0.12)
	var wound := [pl.bleed, pl.sprain, Ailments.pace(pl), pl.pack.bandage]
	Ailments.bandage(pl)
	wound.append_array([pl.bleed, pl.sprain, Ailments.pace(pl), pl.pack.bandage])
	Ailments.bandage(pl)
	wound.append_array([pl.bleed, pl.sprain, Ailments.pace(pl), pl.pack.bandage])
	Ailments.tick(pl, 180.0)
	print("FIELD wound and dressing=", wound, " after 180=", pl.sprain)
	pl.pack.fiber = 2
	pl.pack.wood = 4
	pl.pack.spear = 0
	Ailments.make(pl, "spear")
	print("FIELD spear=", [pl.pack.wood,pl.pack.fiber,pl.pack.spear])
	var larder := {}
	Ailments.add_meat(larder, "raw", 3, 80.0)
	Ailments.add_meat(larder, "raw", 1, 0.0)
	Ailments.add_meat(larder, "cooked", 1)
	var blended := float(larder.raw_t)
	var spoiled := Ailments._age(larder, 420.0)
	print("FIELD mixed age=", blended, " spoiled=", spoiled, ",", Ailments._age(larder, 1020.0))
	pl.position = map.cell_center(row + Vector2i(11, 0))
	pl.heading = PI * 0.5
	pl.stance = Player.Stance.STAND
	pl.swimming = false
	pl._swim = 0.0
	var eyes := []
	for i in range(3):
		eyes.append(pl.eye() - pl.position)
		pl.cycle_stance()
	pl._swim = 1.0
	eyes.append(pl.eye() - pl.position)
	pl._swim = 0.0
	print("FIELD eyes=", eyes, " uphill=", Player.slope_share(1.0))
	var start := pl.position
	pl.jump()
	var peak := 0.0
	for t in range(15):
		pl._leap(1.0 / 15.0)
		peak = maxf(peak, pl.leap)
	print("FIELD jump=", peak, " landed=", pl.leap)
	pl.position = start
	pl.held = "spear"
	rig.camera.global_transform = Transform3D(Basis(Vector3.UP, -PI / 2.0), pl.eye())
	var launch_eye := pl.eye()
	pl.spear.thrust()
	pl.spear._process(0.139)
	var early := pl.spear._struck
	pl.spear._process(0.002)
	var at_tip := pl.spear._struck
	pl.spear._process(0.1391)
	print("FIELD thrust=", [early,at_tip,pl.spear.busy()])
	assert(pl.spear.throw())
	var initial := pl.spear._flight - launch_eye
	pl.spear._fly(0.4)
	print("FIELD spear release=", initial, " flight after 400ms=", pl.spear._flight - launch_eye)
	pl.spear._fly(1.0)
	print("FIELD spear lying=", pl.spear.lying)
	pl.spear.take()
	pl.held = "build"
	pl.build_pick = "hut"
	pl.pack.wood = 40
	pl.position = map.cell_center(row + Vector2i(9, 0))
	print("FIELD first hut=", Camp.build(pl), " left=", pl.pack.wood)
	var old_home := pl.home()
	pl.pack.wood = 40
	pl.position = map.cell_center(row + Vector2i(14, 0))
	var built := Camp.build(pl)
	var new_home := pl.home()
	print("FIELD second hut=", built, " new home=", new_home != null and new_home != old_home)
	if built:
		for strike in range(8):
			Camp.chop(pl, {"building": new_home})
		print("FIELD fallback=", pl.home() == old_home, " wood=", pl.pack.wood)
	gun.aim_k = 1.0
	gun._breath = 1.0
	gun._kick = 0.0
	pl.moving = false
	var wobble := []
	for height in range(3):
		pl.stance = height
		wobble.append(gun.sway())
	pl.stance = 0
	pl.moving = true
	wobble.append(gun.sway())
	pl.moving = false
	gun.holding = true
	wobble.append(gun.sway())
	gun.holding = false
	gun._gasp = 1.5
	wobble.append(gun.sway())
	print("FIELD sway=", wobble)
	for kind in ["deinonychus","thescelosaurus","allosaurus"]:
		var animal := BuildTool.spawn_dino(kind, row + Vector2i(4,0))
		assert(animal != null)
		animal.growth = 0.0 if kind == "thescelosaurus" else 1.0
		animal.build = 1.2 if kind == "deinonychus" else 1.0
		var hits := []
		for part in [Rifle.VITAL,Rifle.CHEST,Rifle.NECK,Rifle.BODY,Rifle.LIMB,Rifle.TAIL]:
			hits.append(1.0 if part >= Rifle.VITAL or Rifle.one_shot(animal,part) else Rifle.share(animal.weight_kg(),part))
		print("FIELD hits ", kind, " kg=", animal.weight_kg(), " damage=", hits)
	pl.position = map.cell_center(bank)
	pl.heading = PI * 0.5
	pl.held = "build"
	pl.build_pick = "gate"
	pl.pack.wood = 40
	var clicked := Camp.faced_edge(pl)
	var allowed := Camp.build(pl)
	print("FIELD camp gate at water=",allowed," same edge=",clicked==coast," installed=",map.hand_gates.has(coast)," wood=",pl.pack.wood)
	Game.speed = 1
	Outpost.evac = "called"
	Outpost.evac_t = Outpost.EVAC_WAIT
	var calls := 0
	while Outpost._flight == null and calls < 1900:
		Outpost.tick(1.0 / 15.0)
		calls += 1
	var evac := Outpost._flight as EvacFlight
	assert(evac != null)
	var pad_pos := evac._to
	var arrival := 0
	var inbound := []
	var outbound := []
	while evac.phase == "in" and arrival < 900:
		evac.sim_tick(1.0 / 15.0)
		arrival += 1
		if arrival % 75 == 0 or (arrival > 300 and arrival % 15 == 0):
			var delta := evac.position-pad_pos
			inbound.append([arrival,Vector2(delta.x,delta.z).length(),delta.y,evac.rotor])
	var phase := evac.phase
	var remain := 0
	while evac.phase == "wait" and remain < 3800:
		evac.sim_tick(1.0 / 15.0)
		remain += 1
	print("FIELD inbound=",inbound)
	print("FIELD flight sent=",calls," arrived=",arrival," phase=",phase," waited=",remain," left=",evac.phase," idle=",evac.rotor)
	var leaving := 0
	while evac.phase == "up" and leaving < 450:
		evac.sim_tick(1.0/15.0)
		leaving += 1
		if leaving % 60 == 0:
			var delta := evac.position-pad_pos
			outbound.append([leaving,Vector2(delta.x,delta.z).length(),delta.y,evac.rotor])
	print("FIELD departure=",leaving," outbound=",outbound)

	# Exercise partial pack recovery and the original mixed-meat caps.
	pl.pack = Camp.empty_pack()
	pl.pack.wood = 40
	pl.pack.fiber = 20
	Ailments.add_meat(pl.pack, "raw", 6, 100.0)
	Ailments.add_meat(pl.pack, "cooked", 4, 300.0)
	assert(Camp.drop_pack(pl))
	pl.pack.wood = 39
	Ailments.add_meat(pl.pack, "raw", 8)
	Camp.take_pack(pl)
	print("FIELD reclaim first=", [pl.pack.wood, pl.pack.raw, pl.pack.cooked, pl.pack.cooked_t, pl.pack.water, pl.pack.fiber], " left=", [Camp.dropped.wood, Camp.dropped.raw, Camp.dropped.cooked, Camp.dropped.raw_t])
	pl.pack.wood -= 39
	pl.pack.raw -= 8
	Camp.take_pack(pl)
	print("FIELD reclaim rest=", [pl.pack.wood, pl.pack.raw, pl.pack.cooked, pl.pack.raw_t, pl.pack.cooked_t], " done=", Camp.dropped.is_empty())
	pl.pack = Camp.empty_pack()
	pl.pack.cooked = 7
	pl.hunger = 1.0
	goat.meat = 4.9
	Camp.cut_meat(pl, goat)
	var portion_log := [[pl.pack.raw, goat.meat]]
	Camp.cut_meat(pl, goat)
	portion_log.append([pl.pack.raw, goat.meat])
	Camp.eat(pl)
	portion_log.append([pl.pack.cooked, pl.hunger])
	Camp.cut_meat(pl, goat)
	portion_log.append([pl.pack.raw, goat.meat])
	Camp.eat(pl, true)
	portion_log.append([pl.pack.raw, pl.hunger])
	print("FIELD portions=", portion_log)

	var orchard: Array[Vector2i] = []
	var tall := ParkMap.NO_CELL
	for zz in map.n:
		for xx in map.n:
			var crop := Vector2i(xx, zz)
			if map.is_giant(crop):
				tall = crop
			elif orchard.size() < 2 and Game.wildlife.forage_left(crop) == 1.0:
				orchard.append(crop)
	assert(orchard.size() == 2 and tall != ParkMap.NO_CELL)
	pl.hunger = 1.0
	Season.shift = 0.25 - Season.phase()
	var eaten := []
	for _pick in 6:
		Survival.forage(pl, orchard[0])
		eaten.append(pl.hunger)
	Survival.forage(pl, tall)
	eaten.append(pl.hunger)
	Season.shift += 0.5
	var browsed := Game.wildlife.take_forage(orchard[1], 0.4)
	Survival.forage(pl, orchard[1])
	print("FIELD fruit wet and giant=", eaten, " browsed=", browsed, " dry=", pl.hunger, " left=", Game.wildlife.forage_left(orchard[1]))
	pl.held = "rifle"
	pl.thirst = 1.0
	pl.pack.water = 0
	var seawater := ParkMap.NO_CELL
	for zz in map.n:
		for xx in map.n:
			var edge_at := Vector2i(xx, zz)
			if map.is_water(edge_at) or not map.is_walkable(edge_at):
				continue
			pl.position = map.cell_center(edge_at)
			if Survival.water_near(pl.position) == 2 and Survival.target(pl).get("survival", "") == "sea":
				seawater = Survival.water_cell(pl.position)
				break
		if seawater != ParkMap.NO_CELL:
			break
	assert(seawater != ParkMap.NO_CELL)
	# This island has no natural pond. Keep the owner at the same bank
	# and set just the nearest source to fresh for the second interaction.
	var source := map.idx_v(seawater)
	for saline in [1, 0]:
		map.sea[source] = saline
		var bank_use := Survival.target(pl)
		Survival.use(pl, bank_use)
		print("FIELD shore=", bank_use.survival, " thirst=", pl.thirst, " remaining=", pl.pack.water)
	map.sea[source] = 1
	print("FIELD PROBE PASS")
	get_tree().quit()
