# Isolate the mowing and grazing channels on two adjacent blocks for a day.
	if _frame != 10:
		return
	var g := Game.staff.grounds
	var pasture := Game.livestock
	var lawn := Vector2i(52,32)
	var food := lawn + Vector2i(4,0)
	Game.day = 13
	Game.day_time = 3826.0 / 7200.0
	var cuts := g.cut_at
	cuts.fill(Grounds.clock()-Grounds.GROW_DAYS)
	g.set_cuts(cuts)
	pasture.regrow_all()
	Animals.sync(pasture.grass_clock)
	g.cut(g.block_of(lawn))
	var got := pasture.graze(food,0.93)
	var before := [g.length_at(lawn),g.length_at(food),pasture.pasture(lawn),pasture.pasture(food)]
	var patch := g.block_of(food)
	var raw := pasture.grass_bytes()[patch]
	var start := Grounds.clock()
	Game.day += 1
	pasture.grass_clock += (Grounds.clock()-start)*Game.DAY_LENGTH
	Animals.sync(pasture.grass_clock)
	var after := [g.length_at(lawn),g.length_at(food),pasture.pasture(lawn),pasture.pasture(food)]
	print("UPKEEP plots ",[got,before,raw,after])
	var ok: bool = is_equal_approx(got,0.93) and absf(before[0]) < 0.00001 and before[1] > 0.99 and before[2] > 0.99 and absf(before[3]-0.07) < 0.001
	ok = ok and after[0] > 0.1 and after[1] > 0.99 and after[2] > 0.99 and after[3] > 0.08
	print("UPKEEP ROUTE ", "PASS" if ok else "FAIL")
	get_tree().quit()
