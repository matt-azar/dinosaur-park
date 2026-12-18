# Additional 0.3.1 comparisons in a disposable copy. Driven by reference.py.
	if _frame != 10:
		return
	var failures: Array[String] = []
	var check := func(key: String, result: bool) -> void:
		if not result:
			failures.append(key)
	var mgr := Game.manager
	var r := Game.research
	var docs := Game.plot
	var paula := Game.paleo
	var cash := Game.money
	check.call("startup", mgr.active() and paula.active() and mgr.review_every() == 4 and r.max_expeditions() == 2 and cash == 250000)
	check.call("starting species", r.can_breed("edmontosaurus") and not r.can_breed("deinonychus"))
	print("PROBE initial cash=",cash," teams=",r.max_expeditions()," review=",mgr.review_every()," hatch=",r.can_breed("edmontosaurus"))
	for id: String in Game.DIG_SITES:
		var row: Dictionary = Game.DIG_SITES[id]
		check.call("site "+id,r.site_open(id) == (id == "ashfall"))
		print("SITE ",id," ",row["cost"]," ",row["days"]," ",row["finds"]," ",JSON.stringify(row["species"],"",false))
	for id: String in Game.PALEO:
		print("PALEO ",id," ",JSON.stringify(Game.PALEO[id]))
	for id: String in Game.TECH:
		print("TECH ",id," ",JSON.stringify(Game.TECH[id]))
	for sp: String in Game.SPECIES:
		var row: Dictionary = Game.SPECIES[sp]
		print("GENOME ",sp," ",row["cost"]," ",row["rarity"]," ",row["fossils"]," ",Game.embryo_for(sp))
		var initial_step: Dictionary = hud._species_step(sp)
		var initial_count: int = r.fossils_to_hatch(sp)
		var g: float = r.genome[sp]
		r.genome[sp] = Game.HATCH_GENOME
		var ready_step: Dictionary = hud._species_step(sp)
		print("STEP ", sp, " ", initial_count, " ", initial_step.text, " -> ", ready_step.text)
		r.genome[sp] = g
	var nodes := 0
	for id: String in StaffStory.ids():
		var tree := StaffStory.tree(id)
		for key: String in tree:
			var row: Dictionary = tree[key]
			nodes += 1
			print("DIALOGUE ",id," ",key," ",StaffStory.voice(id)," ",StaffStory.line(id,key)," ",JSON.stringify([row["up"],row["ask"],row["say"],row.get("when","")]))
	print("PROBE cast=",StaffStory.ids().size()," roles=",StaffStory.roles().size()," lines=",nodes)
	for q: String in ["What's 2+2?", "How much is 13 × 12?", "Dave, what’s 54 divided by 6?", "1/0", "8 ÷ 3", "Tell me a joke about trikes", "Another one, please", "Are the ticket prices a joke?", "Does a food stand have an interior?"]:
		var reply := mgr.ask(q)
		print("PROBE Dave ",q," -> ",reply["intent"]," ",reply["text"])
	for q: String in ["What are my objectives?","Is there a storm on the way?","Has anyone been killed?","Is the gift shop overpriced?"]:
		var reply := mgr.ask(q)
		print("PROBE guide ",q," -> ",reply["text"]," ",reply.get("show",{}))
	var controls := {"walk_mode": KEY_J,"use": KEY_G,"quick_save": KEY_U,"quick_load": KEY_I,"map": KEY_K,"pause": KEY_P}
	for key: String in controls:
		check.call("bind "+key, Keys.bind(key,controls[key]))
	for q: String in ["How do I walk the park?", "How do I open the map?", "What key pauses the game?", "How do I quick save?"]:
		print("PROBE ",q," ",mgr.ask(q)["text"])
	var old_gate := map.entrance_cell
	map.entrance_cell = Vector2i(35,20)
	Game.closed = true
	check.call("established", mgr.review_every()==45)
	var issues: Array[Dictionary] = []
	for i in 8:
		mgr._add(issues,"probe%d"%i,"price",2,float(i),"Test","Test")
	mgr._add(issues,"shut","park",3,0.0,"Test","Test")
	mgr._finish(issues)
	print("PROBE established=",mgr.review_every()," tied=",mgr.items.map(func(card: Dictionary) -> String: return card["id"]))
	check.call("rank", mgr.items.size()==7 and mgr.items[1]["id"]=="probe7" and mgr.items[6]["id"]=="probe2")
	map.entrance_cell = old_gate
	check.call("unsurveyed",not r.send_problem("kestrel").is_empty())
	Game.money=3999
	check.call("too expensive",not r.send_problem("ashfall").is_empty())
	Game.money=cash
	# Isolate the effect of fossils already in storage or expected in transit.
	var initial_haul := paula._site_value("ashfall")
	r.expeditions.append({"site":"ashfall","left":192.0,"total":192.0})
	var flying_haul := paula._site_value("ashfall")
	var expected_haul := paula._expected("deinonychus")
	for sp: String in Game.DIG_SITES["ashfall"]["species"]:
		r.fossils[sp]=6
	var waiting_haul := paula._site_value("ashfall")
	print("PROBE Paula haul=",initial_haul," flying=",flying_haul," waiting=",waiting_haul," expected=",expected_haul)
	check.call("fossil value", waiting_haul<flying_haul and expected_haul==1.25)
	for sp: String in Game.DIG_SITES["ashfall"]["species"]:
		r.fossils[sp]=0
	r.expeditions.clear()
	r.rng.seed=hash("research 12345")
	r.studied["survey_kestrel"]=true
	check.call("teams",r.send("ashfall") and r.send("kestrel") and not r.send_problem("ashfall").is_empty())
	var due := 1.0/15
	print("PROBE durations ",r.expeditions)
	for e: Dictionary in r.expeditions:
		e["left"]=due
	var departing: Dictionary = JSON.parse_string(JSON.stringify(r.to_dict(),"",true,true))
	r.from_dict(departing)
	r.advance(due)
	print("PROBE simultaneous ",r.completed," ",r.fossils," ",r.expeditions.size())
	check.call("departures",r.completed==2 and r.expeditions.is_empty())
	for sp: String in Game.SPECIES:
		r.fossils[sp]=0
	r.studied.clear()
	r.completed=0
	Game.money=cash
	Game.finance_today.clear()
	r.rng.seed=hash("research 12345")
	r.genome["deinonychus"]=1.0
	r.fossils["deinonychus"]=1
	r._process_fossil()
	check.call("queued sale",Game.money-cash==1300)
	r._return_expedition("ashfall")
	check.call("return sale",Game.money-cash==3900 and int(Game.finance_today["Research"])==3900)
	print("PROBE duplicates cash=",Game.money-cash," net research=",Game.finance_today["Research"]," fossils=",r.fossils)
	check.call("hatchery required",not r.hatch_problem("edmontosaurus").is_empty())
	BuildTool.spawn_building("hatchery",LANDING + Vector2i(8,8))
	var egg_cards: Array[Dictionary]=[]
	paula._hatch(egg_cards)
	print("PROBE hatch ",egg_cards)
	check.call("hatch offer",egg_cards.size()==1 and egg_cards[0]["id"]=="hatch:edmontosaurus")
	check.call("egg one",r.hatch("edmontosaurus"))
	check.call("egg two",r.hatch("edmontosaurus"))
	check.call("slots full",not r.hatch_problem("edmontosaurus").is_empty())
	BuildTool.spawn_building("hatchery",LANDING + Vector2i(-12,8))
	check.call("more slots",r.hatch_problem("edmontosaurus").is_empty())
	r.advance(29.99)
	check.call("still eggs",r.ready_count("edmontosaurus")==0)
	r.advance(0.02)
	var cards: Array[Dictionary]=[]
	paula._release(cards)
	print("PROBE release ",cards)
	check.call("ready count",r.ready_count("edmontosaurus")==2 and cards[0]["id"]=="release:edmontosaurus")
	cash=Game.money
	check.call("hatchling sale",r.sell_hatchling("edmontosaurus") and Game.money-cash==600)
	print("PROBE sale ",Game.money-cash," category ",Game.finance_today)
	var rates: Array[float]=[]
	for n in 7:
		rates.append(Research.study_rate(n))
	print("PROBE rates ",rates)
	BuildTool.spawn_building("fossil_lab",LANDING + Vector2i(2,8))
	Game.money=2000000
	var paid := Game.money
	for sp: String in Game.SPECIES:
		r.genome[sp]=1.0
	for id: String in Game.PALEO:
		var row: Dictionary = Game.PALEO[id]
		var before := Game.money
		check.call("start study "+id,r.start_study(id))
		check.call("study debit "+id,before-Game.money==int(row["cost"]))
		r.advance(float(row["days"])*Game.DAY_LENGTH+0.1)
		check.call("complete study "+id,r.studied.has(id))
		if row.has("species"):
			check.call("species "+id,r.can_breed(row["species"]))
		if row.has("site"):
			check.call("site "+id,r.site_open(row["site"]))
	print("PROBE studies=",r.studied.size()," teams=",r.max_expeditions()," cost=",paid-Game.money)
	paid=Game.money
	var unlocked := 0
	for id: String in Game.TECH:
		var row: Dictionary = Game.TECH[id]
		var before := Game.money
		check.call("project "+id,r.start_project(id))
		check.call("project debit "+id,before-Game.money==int(row["cost"]))
		r.advance(float(row["days"])*Game.DAY_LENGTH+0.1)
		for key: String in row["unlocks"]:
			check.call("unlock "+key,r.is_unlocked(key))
			unlocked+=1
	print("PROBE projects=",r.unlocked.size()," options=",unlocked," cost=",paid-Game.money)
	# Match the paid one-lab itinerary used in research_story.py. Drive
	# Research.advance directly, as in the original pace test.
	var route := Research.new()
	add_child(route)
	Sim.unregister(route)
	Game.research=route
	route.rng.seed=hash("research 12345")
	Game.money=250000
	Game.finance_today.clear()
	var trips := {60:"ashfall",3000:"ashfall",6000:"ashfall",9000:"ashfall",12000:"kestrel",16400:"kestrel",20800:"kestrel"}
	var studies := {60:"survey_kestrel",9500:"embryo_deinonychus",29000:"embryo_thescelosaurus",32000:"embryo_deinosuchus",41000:"embryo_stegosaurus"}
	var prev := 0
	var sequence := -1
	var incubation := -1
	check.call("locked",not route.site_open("kestrel"))
	for tick in 53500:
		if trips.has(tick):
			check.call("trip",route.send(trips[tick]) and route.send(trips[tick]))
		if studies.has(tick):
			check.call("study",route.start_study(studies[tick]))
		if tick==53000:
			check.call("egg",route.hatch("stegosaurus"))
		if tick in [61,53001,53455]:
			for q: String in ["When is the dig team due back?","What are the labs working on at the moment?","How many Stegosaurus eggs are waiting?","How far along is the Stegosaurus genome?"]:
				var reply := mgr.ask(q)
				print("PROBE Paula ",tick," ",q," -> ",reply["text"])
		if tick in [1100,9419,12001,25120,25767,41001,52519,53449,53455]:
			var saved_route: Dictionary=JSON.parse_string(JSON.stringify(route.to_dict(),"",true,true))
			route.from_dict(saved_route)
		route.advance(1.0/15)
		if prev!=route.studied.size():
			print("STUDY ", tick+1, " ",route.studied.keys()[-1])
			prev=route.studied.size()
		if sequence<0 and route.can_hatch("stegosaurus"):
			sequence=tick+1
		if incubation<0 and route.ready_count("stegosaurus")>0:
			incubation=tick+1
	check.call("route",route.completed==14 and route.studied.size()==5 and sequence==25768 and route.can_breed("stegosaurus"))
	check.call("paid",Game.money==153500 and int(Game.finance_today["Research"])==-85500)
	check.call("release",route.take_ready("stegosaurus"))
	var specimen:=BuildTool.spawn_dino("stegosaurus",map.nearest_walkable(LANDING),route.genome["stegosaurus"],1.0)
	print("PROBE route travel=",route.completed," milestone=",sequence," incubation=",incubation," release=",specimen.species," genome=",route.genome["stegosaurus"]," cash=",Game.money," categories=",Game.finance_today)
	var guest:=Visitor.new()
	guest.setup(LANDING,Game.next_visitor_number(),"Adult")
	Game.entities.add_child(guest)
	Game.visitors.append(guest)
	guest.happiness=1.0
	guest.thoughts["saw:stegosaurus"]=true
	Game.visitor_left(guest)
	guest.queue_free()
	print("PROBE review ",Game.feedback.size()," stars=",Game.rating," thoughts=",Game.feedback[-1]["thoughts"])
	check.call("feedback",Game.feedback.size()==1 and Game.rating==5.0)
	for n in range(2,41):
		Game.record_feedback(1.0,{},[])
		check.call("raters",Game.rating_counts(3.0,20)==(n>=20) and Game.rating_counts(4.5,40)==(n>=40))
	print("PROBE raters ",Game.rating_counts(3.0,20)," ",Game.rating_counts(4.5,40))
	Game.research=r
	route.queue_free()
	docs.stage=1
	docs.flags["warned"]=true
	for n in 5:
		docs.incidents=n
		docs.grew=false
		var quiet := docs.night_chance()
		docs.grew=true
		print("PROBE risk ",n," quiet=",quiet," expanded=",docs.night_chance())
	docs.journal.clear()
	for i in 513:
		if i==256:
			docs.mark_read()
		docs.write(str(i),"test")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(docs.to_dict()))
	docs.from_dict(saved)
	check.call("journal",docs.journal.size()==513 and docs.unread==257 and docs.journal[0]["title"]=="0" and docs.journal[-1]["title"]=="512")
	print("PROBE journal=",docs.journal.size()," unread=",docs.unread," first=",docs.journal[0].title," last=",docs.journal[-1].title)
	docs.stage=3
	docs.quests={"choice":"now"}
	for speed in [0.0,4.0]:
		Game.set_speed(speed)
		var box := VBoxContainer.new()
		hud._hunt_armed=0
		hud._fill_story(box,docs.quest_lines())
		var hunt: Button=box.get_child(-1).get_child(-1)
		hunt.pressed.emit()
		var expires := hud._hunt_armed
		OS.delay_msec(4020)
		hunt.pressed.emit()
		var rearmed := hud._hunt_armed > expires
		print("PROBE choice speed=",speed," rearmed=",rearmed," stage=",docs.stage)
		check.call("confirmation",rearmed and docs.stage==3)
		box.free()
	var ev := Game.events
	var awards := Achievements
	awards.start_test()
	check.call("secret",awards.title_of(awards.roster[-1])=="???")
	map.entrance_cell=Vector2i(35,20)
	check.call("opening",ev._is_met("open"))
	BuildTool.spawn_building("park_hq",LANDING+Vector2i(18,12))
	check.call("first research",ev._is_met("first_dino") and ev._is_met("tech1") and ev._is_met("expedition"))
	for spec_id: String in Game.SPECIES:
		if spec_id=="stegosaurus":
			continue
		var sample := BuildTool.spawn_dino(spec_id,map.nearest_walkable(LANDING),1.0,1.0)
		sample.loose=false
		sample.pen_hidden=false
		var count_shown := Game.species_on_show(true).size()
		check.call("visible "+spec_id,ev._is_met("species3")== (count_shown>=3) and ev._is_met("species6")== (count_shown>=6))
	var friend: Dinosaur = Game.dinosaurs[-1]
	specimen.rename("Old Blue")
	for q: String in ["Show me Old Blue","What does Old Blue eat?","What is Old Blue's pen like?", "Show me dinosaur #"+str(specimen.number),"Show me bus #"+str(specimen.number)]:
		var reply := mgr.ask(q)
		print("PROBE animal ",q," -> ",reply["text"]," ",reply.get("show",{}))
	friend.rename("Old Blue")
	var duplicate_reply := mgr.ask("Show me Old Blue")
	print("PROBE duplicate ",duplicate_reply["text"])
	check.call("duplicate names",str(duplicate_reply["text"]).contains("#"+str(specimen.number)) and str(duplicate_reply["text"]).contains("#"+str(friend.number)))
	friend.rename("")
	specimen.rename("")
	specimen.loose=true
	check.call("loose",not ev._is_met("species_all") and not r.sell_problem(specimen).is_empty())
	specimen.loose=false
	specimen.carried=true
	check.call("carried",not r.sell_problem(specimen).is_empty())
	specimen.carried=false
	specimen.dead=true
	check.call("dead",not r.sell_problem(specimen).is_empty())
	specimen.dead=false
	specimen.pen_hidden=true
	check.call("holding",not ev._is_met("species_all"))
	specimen.pen_hidden=false
	check.call("visible roster",ev._is_met("species_all") and r.sell_problem(specimen).is_empty())
	for d in Game.dinosaurs:
		d.hatched=false
	awards._survey()
	check.call("founders",awards.has("all_species") and awards.has("hq") and awards.has("open"))
	for d in Game.dinosaurs:
		var species_key: String="species_"+d.species
		check.call("founder "+species_key,not awards.has(species_key))
		d.hatched=true
		awards._survey()
		check.call("medal "+species_key,awards.has(species_key))
	Game.visitors.clear()
	for i in range(1,601):
		Game.visitors.append(guest)
		if i in [29,30,99,100,299,300,599,600]:
			awards._survey()
			check.call("visitor "+str(i),ev._is_met("guests30")== (i>=30) and ev._is_met("guests100")== (i>=100) and awards.has("guests100")== (i>=100) and awards.has("guests300")== (i>=300) and awards.has("guests600")== (i>=600))
	for observed_day in [29,30,99,100]:
		Game.day=observed_day
		awards._survey()
		check.call("day "+str(observed_day),awards.has("day30")== (observed_day>=30) and awards.has("day100")== (observed_day>=100))
	for profit in [9999,10000,49999,50000,199999,200000]:
		Game.last_profit=profit
		awards._survey()
		check.call("profit "+str(profit),ev._is_met("profit5k")== (profit>=10000) and awards.has("profit10")== (profit>=10000) and awards.has("profit50")== (profit>=50000) and awards.has("profit200")== (profit>=200000))
	for n in range(41,51):
		Game.record_feedback(1.0,{},[])
		awards._survey()
		check.call("review "+str(n),awards.has("rating4")== (n>=50) and awards.has("rating45")== (n>=50))
	var reward_cash:=Game.money
	ev._check_objectives()
	awards._survey()
	var all_rewards:=Game.money-reward_cash
	ev._check_objectives()
	check.call("objectives",awards.has("goals") and ev.completed.size()==12 and Game.money-reward_cash==all_rewards)
	print("PROBE objectives=",ev.completed.size()," medals=",awards.count()," rewards=",all_rewards," visitors=",Game.visitors.size()," reviews=",Game.feedback.size())
	Game.visitors.clear()
	# Fix the sampled path cell so the manager sees one crowd block.
	guest.position=map.cell_center(Vector2i(57,28))
	guest.thirst=0.95
	guest.energy=0.05
	for i in 36:
		Game.visitors.append(guest)
	mgr._refresh_blocks()
	mgr._block_cell[ceili(float(map.n)/16)*1+3]=map.idx(57,28)
	for share in [0.10,0.12,0.16]:
		var needs: Array[Dictionary]=[]
		mgr._amenities(needs,{"no_drink":share,"far_seat":share})
		check.call("need "+str(share), needs.size()==(0 if share<0.12 else 2))
		print("PROBE needs ",share," ",needs)
	for penalty in [0.09,0.10,0.24]:
		var comfort:Array[Dictionary]=[]
		mgr._comfort_and_crowds(comfort,{"storm":0.4},{"Crowding":penalty,"Weather":penalty})
		var crowded:=comfort.filter(func(row):return row["id"]=="crowding")
		check.call("crowd "+str(penalty),crowded.size()==(0 if penalty<0.1 else 1))
		print("PROBE comfort ",penalty," ",comfort)
	print("PROBE crowd ",mgr.ask("Is it too crowded in here?")["text"])
	Game.visitors.clear()
	var visitors_by_value: Array[Vector2]=[]
	for j in 20:
		visitors_by_value.append(Vector2(0.6,0))
	var dear := mgr._fee_verdict(visitors_by_value,640)
	var reduced := mgr._fee_verdict(visitors_by_value,555)
	print("PROBE tickets 640=",dear," 555=",reduced)
	check.call("fare",dear.x==1 and reduced.x==0)
	print("PROBE lodges ",Manager.lodge_payback(0)," ",Manager.lodge_payback(1)," ",Manager.lodge_payback(8)," ",Manager.lodge_payback(99))
	var publicity := Game.marketing
	publicity.reputation=34
	publicity.press.assign([{"text":"Older report","delta":-5},{"text":"Visitor hurt in dinosaur attack","delta":-10},{"text":"New exhibit","delta":3}])
	var response: Array[Dictionary]=[]
	mgr._marketing(response)
	var reactions := response.filter(func(card): return card["id"]=="market:rep")
	check.call("recent negative publicity",reactions.size()==1 and reactions[0]["score"]==3 and reactions[0]["text"].contains("Visitor hurt in dinosaur attack") and reactions[0]["action"]["days"]==7)
	print("PROBE reputation ",reactions)
	publicity.reputation=35
	response.clear()
	mgr._marketing(response)
	check.call("reputation threshold",not response.any(func(card): return card["id"]=="market:rep"))
	# Match exact speaker/age/sex, utterance and species timings.
	for identity in [["Adult","m",17,"m3"],["Adult","f",16,"f3"],["Child","m",19,"boy"],["Child","f",20,"girl"],["Senior","f",24,"old_f"],["Senior","m",23,"m3"]]:
		var speaker := Visitor.new()
		speaker.setup(LANDING,Game.next_visitor_number(),identity[0],"Jones","Local",identity[1])
		speaker.profile.speaker=identity[2]
		speaker.hunger=0.86
		speaker.thirst=0.84
		speaker.bladder=0.0
		speaker.energy=1.0
		check.call("voice", Speech.guest_voice(speaker)==identity[3])
		check.call("first visit", speaker.meet_owner() and not speaker.meet_owner())
		var opener := Speech.owner_line(speaker)
		var hungry := Speech.guest_line(speaker)
		Speech.next_turn(speaker)
		var again := Speech.guest_line(speaker)
		speaker.hunger=0.0
		var drink := Speech.guest_line(speaker)
		check.call("replies",Speech.base(opener)=="meet_owner" and Speech.base(hungry)=="hungry" and Speech.base(again)=="hungry" and Speech.base(drink)=="thirsty")
		speaker.thirst=0.0
		speaker._seen["stegosaurus"]=5.0
		check.call("five seconds",speaker.species_seen().is_empty() and speaker.favorite_species()=="")
		speaker._seen["stegosaurus"]=6.0
		speaker._seen["edmontosaurus"]=6.0
		check.call("six seconds",speaker.species_seen().size()==2 and speaker.favorite_species()=="stegosaurus")
		speaker._seen["edmontosaurus"]=7.0
		speaker.thoughts["saw:edmontosaurus"]=true
		var saw := Speech.guest_id(speaker,0)
		check.call("seven seconds", speaker.favorite_species()=="edmontosaurus" and Speech.base(saw)=="saw_edmontosaurus")
		print("PROBE voice ",identity," pitch=",Speech.guest_pitch(speaker)," variants=",[opener,hungry,again,drink,saw]," species=",speaker.species_seen()," favorite=",speaker.favorite_species())
		speaker.free()
	print("RESEARCH STORY PROBE ", "PASS" if failures.is_empty() else failures)
	get_tree().quit()
