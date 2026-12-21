# Exercise the individual family, preference and wildlife rules in 0.3.1.
	if _frame != 10:
		return
	var failures: Array[String] = []
	var check := func(key: String, result: bool) -> void:
		if not result:
			failures.append(key)
	var members := 0
	for kind: Array in Party.KINDS:
		var ages: Array[String] = []
		ages.assign(kind[2])
		for sample in 64:
			var people := Party.cast(Party._sexed(kind[1], ages))
			check.call("party", Party.problem(kind[1],people) == "")
			members += people.size()
	print("VISITOR cast ", Party.KINDS.size(), " members ", members)
	var first := Visitor.new()
	first.setup(map.entrance_cell,Game.next_visitor_number(),"Adult","Jones","Local","m")
	first.cash = 50000
	first.hunger = 0.3
	first.thirst = 0.3
	first.bladder = 0.1
	first.energy = 0.95
	first._thrill = 1.0
	var shop := BuildTool.spawn_building("food_stand",Vector2i(55,31))
	for preference in ["thrill","nature","family","learner"]:
		first.taste = preference
		first.thoughts.clear()
		first._seen.clear()
		first.play = 0.0
		first.amenity = 0.0
		first._visited_museum = false
		first._scenery.clear()
		first._upset = false
		first.excitement = 0.25
		first._taste_verdict()
		var wrong: String = "taste_no_" + preference
		check.call("missing", first.thoughts.has(wrong))
		var odds := first._impulse_odds(shop,"hunger")
		first.saw_kill(null, null)
		var after := first.excitement
		var upset:bool = first._upset
		if preference == "nature":
			first._seen["edmontosaurus"] = 6.0
			first._scenery["garden"] = true
		if preference == "family":
			first.play = 0.01
		if preference == "learner":
			first._visited_museum = true
		first._taste_verdict()
		check.call("met", first.thoughts.has("taste_"+preference) and not first.thoughts.has(wrong))
		check.call("upset", upset == (preference in ["nature","family"]))
		print("VISITOR verdict ", [preference,odds,after,upset])
	first.thoughts.clear()
	var history: Array[int] = []
	for wild in [2,7,7,7,0,0,0,0,0,0,0,0,2]:
		first.notice_wild(wild)
		history.append(1 if first.thoughts.has("saw_wild") else (-1 if first.thoughts.has("wild_pests") else 0))
	print("VISITOR wildlife ",history)
	check.call("wildlife",history==[1,1,1,-1,-1,-1,-1,-1,-1,-1,-1,0,1])
	first.free()
	print("VISITOR ROUTE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
