# Run on a temporary copy using reference.py and --brushtest --demo --speed=0.
# Keep the demo's actual map, roster, economics and reporting functions.
	if _frame != 10:
		return
	var staff := Game.staff
	var original := staff.payroll()
	var before := staff.employed("cleaning")
	var blanks := staff.cleaning_capacity()
	var roles := 0
	for k in Staff.kinds():
		var cap := staff.capacity(k)
		var current := staff.employed(k)
		if cap == 0:
			continue
		roles += 1
		for n in range(cap + 1):
			staff.set_employed(k, n)
			var actual := staff.employed(k)
			assert(actual == (cap if Staff.PERMANENT.has(k) else n))
			assert(staff.payroll() == original + (actual - current) * Staff.wage(k))
		staff.set_employed(k, current)
		assert(staff.payroll() == original)
		print("STAFF role=", k, " cap=", cap, " rate=", Staff.wage(k), " permanent=", Staff.PERMANENT.has(k))
	assert(roles > 0)
	print("STAFF wages=", original, " roles=", roles, " cleaners=", before, " capacity=", blanks)
	var steps := Game.map.path
	var dirty := Game.map.litter
	dirty.fill(0.0)
	var count := 0
	for tile in steps:
		if tile > 0:
			count += 1
	assert(count > 0)
	var marked := 0
	var border := floori(0.12 * count)
	for i in steps.size():
		if steps[i] == 0:
			continue
		if marked == border:
			Game.map.set_litter(dirty)
			var below := Game.map.litter_stats().y
			assert(below <= 0.12)
			Game.events._check_litter()
			assert(Game.events._litter_warned_day != Game.day)
			dirty[i] = 1.0
			Game.map.set_litter(dirty)
			var above := Game.map.litter_stats().y
			assert(above > 0.12)
			var notices := Game.notices.size()
			Game.events._check_litter()
			Game.events._check_litter()
			assert(Game.events._litter_warned_day == Game.day)
			assert(Game.notices.size() == notices + 1)
			print("STAFF dirty=", border, "/", count, " before=", below, " after=", above, " notices=", Game.notices.size() - notices)
			break
		dirty[i] = 1.0
		marked += 1
	assert(marked == border)
	print("STAFF reports=", staff.report_interval(), " risk=", Medical.base_rate(), " fright=", Medical.FRIGHT_CHANCE, " minor=", Medical.MINOR_LIMIT, " critical=", Medical.CRITICAL_LIMIT, " reach=", Medical.CLINIC_REACH, " walk=", Medical.HELP_WALK)
	print("STAFF scene min=", Security.MIN_GUESTS, " deadline=", Security.SCENE_LIMIT, " settle=", Security.SCENE_TIME, " missed=", Security.SCENE_COST)
	print("STAFF PROBE PASS")
	get_tree().quit()
