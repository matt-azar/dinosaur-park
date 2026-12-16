extends Node3D
## Builds the game world in code and runs it. A saved park is loaded by
## putting its data in Game.pending_load and reloading this scene.
##
## Command-line options (after `--`), mostly for automated testing:
##   --seed=N            terrain seed
##   --cells=N           map size in cells per side (default: the size chosen in the menu)
##   --demo              start with a sample park
##   --speed=N           starting game speed
##   --cam=x,z,yaw,pitch,dist[,height]   camera placement (cells, cells, radians, radians, meters, meters above ground)
##   --frames=N --screenshot=PATH   save a PNG after N frames, then quit
##   --simtest=N         run N frames, print a daily report, then quit
##   --showcase          start in the showcase park (assets/parks/showcase.json), as the benchmark does; --load=showcase is the same when no save has that name
##   --resttest          a park of staff, vehicles and services only, no gate and no animals (scripts/rest_test.gd): with --ticks=N --unlocked its TICKS line must be the same at any frame rate
##   --guestticks        a park of guests only, an open gate and no animals (scripts/guest_tick_test.gd): with --ticks=N --unlocked --spread its TICKS line must be the same at any frame rate
##   --rowsum            with --ticks=N: the TICKS line sums every number of the guests' and animals' rows (scripts/thread_test.gd), to compare --threads=1 with many
##   --ticks=N           run N simulation ticks (scripts/sim.gd), one a frame whatever the frame rate, print TICKS and the checksum, then quit; with --simtest the daily report too
##   --deterministic     a tick every frame and the native library's jobs on one thread; --threads=N sets the threads; --unlocked keeps the real pace with --ticks
##   --breach            with --demo: open the predator pen, no feeder (escape test)
##   --storm             force a storm at the start
##   --research          run expeditions and hatch whatever becomes available
##   --savetest=N        after N frames save, reload and check the park survived
##   --sick              with --demo: make one dinosaur sick
##   --juveniles         with --demo: dinosaurs start as hatchlings
##   --scratch           a starter park bought at full price by a scripted "player"
##                       (economy test: everything is paid for, dinosaurs start as eggs)
##   --crowd=N           with --demo: add N guests at once (performance test; frame time is printed)
##   --select=guest|dino[:NAME|:?]|nest|TYPE|fence:X,Z,DIR  select the biggest-spending guest, a dinosaur, a nest (one is laid if none), a building of TYPE or a fence section just before the screenshot
##   --people            every Person type in two rows around cell (50..62, 60): standing and walking
##   --peopletest        every Person type within the vertex budget, looks packed losslessly, baking works
##   --models[=MODE]     one posed dinosaur model of each species on dry ground (idle, walk, run, graze, roar, sleep); --only=SPECIES[,SPECIES] shows some, --turn=RADIANS faces them another way
##   --zoo               one dinosaur of each species in a row on open ground (prints the first cell), for model screenshots
##   --tool=NAME[:ARG]   pick a build tool at start (e.g. building:restaurant), for UI screenshots
##   --menutab=N         with --window=menu: open that menu tab
##   --units=D,H         distances in meters, yards or feet (0, 1, 2) and heights in meters or feet (0, 1) for this run
##   --benchmark[=all|N] the frame-rate benchmark on the showcase park (scripts/benchmark.gd)
##   --rendercount [--rcout=CSV]  draw calls and triangles kind by kind from the benchmark's five shots (scripts/render_count.gd)
##   --shots=FILE.json   store-page pictures (the itch.io cover) from fixed camera places, with --showcase --nohud on screen (scripts/store_shots.gd)
##   --nodraw            headless: simulate without drawing or posing (balance runs, same results)
##   --preset=N          apply graphics preset N (0 Low .. 3 Ultra) at start (saved to settings)
##   --mapimg=PATH       save the minimap picture of the whole island as a PNG, then quit
##   --bench             print how long the map-wide rebuilds take (regions, trees, fences, graphs)
##   --wade              with --demo: every dinosaur goes into the water as soon as it can (to look at wading); prints where
##   --swim              with --walk: the owner starts in the nearest deep water (to look at swimming); prints where
##   --drypen            with --demo: no pond in the predator pen (thirst warnings)
##   --move-entrance     with --demo: move the entrance to the west side
##   --window=NAME       open a panel at start: feedback, finances, dinos, research (Paleontology), engineering or menu
##   --scrolltest        scroll the Paleontology window to the bottom and check it stays there through refreshes
##   --hovertest         with --scrolltest: a button under a still pointer stays hovered through the window's and the inspector's rebuilds
##   --load=SLOT         load a saved park at start (slot1, slot2, slot3, quick, test): for testing against a real park
##   --litter            with --demo: litter of every amount on the paths round the landing (prints where)
##   --rocks             every rock shape in every size and paths one to four wide near the landing (prints where)
##   --bridges[=N]       builds a footbridge and a road bridge near the landing (prints where); N: the footbridges' width in cells
##   --viewtest          with --demo: guests use a viewing tower and a viewing dome
##   --walk[=first]      start in walk mode (third or first person), at the --cam target
##   --waterfence        builds a fence straight across the lake crossing nearest the landing, to look at
##   --busfit[=watch]    (with --load) puts a Bus Stop near each Bus Depot where one fits (watch: doesn't), then reports bus use
##   --security          with --demo: a Security Post by the landing, to look at (prints its cell)
##   --shifttest         with --demo --speed=4: staff shifts, the walk to and from the lodge, a meal off duty
##   --staffbustest      with --demo --speed=4: staff keep to the paths and ride the park bus to and from work
##   --buslinetest       with --demo --speed=4: each depot's own bus line, changing lines, no queuing before a meal
##   --lodgetest         with --demo: staff housing: free hotel rooms without a lodge, twelve to a lodge, their rent, Dave's advice
##   --bollardtest       with --demo --speed=4: "employees only" bollards: guests' graph stops at them, staff's goes on, saved, drawn
##   --bollards          with --demo: a spur of path with bollards across it, for pictures (prints the cell)
##   --lodge             with --demo: an Employee Lodge by the landing, to look at (prints its cell)
##   --audittest         with --demo: the faults of the 2026-12-10 audit stay fixed (fares, fences, saves, regions, the lab's order)
##   --tickettest       with --demo: child and senior discounts, what a party pays at the gate, the shares saved
##   --playas=KIND      play a dinosaur or livestock kind, --animalview=first for the eye view
##   --playastest       with --playas=pig or tyrannosaurus and --deterministic: exercise animal controls
##   --keytest          with --demo: key bindings (Keys): rebinding, saving, clashes, prompts, the menu
##   --icontest         with --demo: the build menu's pictures and hover cards
##   --menutest         with --demo: the Esc menu's tabs in a park, a reserve and on the title
##   --nativetest       the native library (native/, docs/native.md) gives the GDScript's answers, and its core and world hold
##   --ticktest         the tick's contract on made-up systems (scripts/sim.gd): order, pace, draws, timers
##   --posetest         compare animated dinosaur skeletons with the GDScript reference (--posecost for timings)
##   --guesttest        how guests are drawn (GuestDraw): the native kernel against the GDScript, and both against the old renderer's sums
##   --terraintest      the island generator: same seed same island, limits, sea at the edge, a gentle landing, mountains away from it
##   --guesttrace=roster|IDs  with --showcase --deterministic: list arrivals or follow comma-separated guest numbers
##   --tastetest         with --demo: what guests come for (Taste): the mix, carnivores and herbivores, kills in sight, exhibits chosen, verdicts, stars by taste
##   --marketingtest     with --demo: campaigns, reputation and headlines, launches, billboards, the mascot, Dave's advice, saving
##   --shoptest          with --demo: shops that sell a range of items (ShopItems): item prices, old saves, who buys what, the books, saving
##   --securitytest      with --demo: the Security Post's guards patrol, shield guests from a loose carnivore, calm frights, give first aid
##   --containtest       with --demo: nothing runs through a fence in a slow frame, fence in water is not "incomplete"
##   --fencestucktest    with --demo, every species walks the narrow banks and turns through an opening. Checks feeding, drinking and fence clearance.
##   --regioncheck[=X0,Z0,X1,Z1]  with --load: exhibits, where each animal is, fence sections with no ground beside them, a text map
##   --fenceinspect      with --demo: split a pen in two, inspect, upgrade one exhibit then the other
##   --walktest          with --demo: walk mode: walking, collisions, a drink, a talk, a tour, views, picking where it starts
##   --preytest          with --demo: a loose carnivore hunts the owner on foot, knocks him down, the clinic
##   --swimpreytest      with --demo: carnivores after the owner in the water: a croc swims after him, a raptor waits at the bank
##   --interiortest      with --buildings: every building's room, staff and door (see Interior)
##   --interior=TYPE     with --demo: start inside a building of that type (,first for first person)
##   --bustest           with --demo: a guest takes the bus to a far path network
##   --bridgetest        bridges carry guests and vehicles, not dinosaurs
##   --trackshot=check|shots  lay a turn, an S-bend, two diagonals and a loop (scripts/track_shot.gd); check prints the span-4 bend, shots saves pictures
##   --roadtest          with --demo: ranger routes keep to the service road
##   --fencetest         with --demo: a Tyrannosaurus breaks ordinary fence but not high-security fence
##   --measuretest       the Measure tool (B): two points, distance, bearing, height; --measure[=...] for pictures
##   --brushtest         check the mouse wheel resizes an area tool's brush instead of zooming
##   --rdtest            a new park: one development project at a time, two with an R&D Workshop
##   --soundtest         load and play every sound through Audio's pools, check voice limits and sound settings
##   --speechtest        with --demo: every spoken line has its clips, guests and staff speak when talked to, the manager's headlines
##   --titan[=X,Z[,H]]   bring the giant (entities/titan.gd) at once, from an empty corner or from cell X,Z, with the share H of its health left
##   --reserve           a new park as a nature reserve (Wildlife); --stock[=look] releases the starting herds; --stock=vultures (with --speed=0) two dinosaur carcasses with their vultures
##   --reservetest       with --reserve --speed=4: the reserve's rules; prints RESERVETEST PASS
##   --rifle[=scope|iron|ironthird|first|third|prone|bolt|reload][,DIST]  with --reserve --stock: on foot with the rifle (bolt, reload: first person, the rifle held mid-way)
##                       DIST meters (default 45) from the first Edmontosaurus, facing it, for pictures
##   --camp[=third|first|pack|axe]  with --reserve: a camp (hut, fire, fences) with the axe in hand; add --night
##   --rifletest         with --reserve --speed=4: the owner's rifle, stance and survival; prints RIFLETEST PASS
##   --animaltest        with --reserve --stock: the animals' library against plain GDScript (needs, walking, the index); prints ANIMALTEST PASS
##   --wildtest          with --reserve --speed=4: scent, tracks, injuries, spoiled meat, spear, snare, cold, the night pack; prints WILDTEST PASS
##   --outposttest       with --reserve --speed=4: the abandoned outpost's ruins, crates, parts, notes and the rescue; prints OUTPOSTTEST PASS
##   --camptest          with --reserve --speed=4: axe, wood, building, fire, meat, the pack and the hut; prints CAMPTEST PASS
##   --savedroptest      save and load of what a load used to drop (the owner's body in a reserve, then the rest as each is fixed); prints SAVEDROPTEST PASS
##   --reserverun=DAYS   with --reserve --stock --speed=4: a RESERVE line a day of who lives
##   --titantest         with --demo --speed=4: a whole visit of the giant; prints TITANTEST PASS
##   --mute              no sound (also off under --headless and --screenshot)
##   --noplatform        with --scratch: leave out the viewing platform (rating test)
##   --buildings         every building type in two rows on open ground, a path in front (prints each one's cell), for model screenshots
##   --buildingtris      print every building type's model triangle count, then quit
##   --articletest       a or an by a species or building name's first sound; prints ARTICLETEST PASS
##   --vehicletris       print every vehicle kind's model triangle count, then quit
##   --vehicles          one parked model of each vehicle kind on a road beside a path (prints the cell); --turn=RADIANS turns them
##   --disperse[=N]      print how far guests spread from the entrance (each day, and an average after N frames)
##   --flytest           with --demo: the owner flies the helicopter, a call takes it over, getting out, leaving walk mode in the air
##   --fly[=first]       with --demo: a Helipad and the owner flying its helicopter over the park (to look at)
##   --seattest          with --demo: passengers' places in a bus, standing when full, the limit, the driver's seat
##   --seats[=tour][,N][,drive][,first]  with --demo: a bus or safari jeep with N people aboard, to look at
##   --drivetest         with --demo: the owner drives a jeep and takes a paramedic's buggy off a call, which it then finishes
##   --garagetest        with --demo: trucks and jeeps start in their garages, back out straight, drive back in through the doors; old workshops and stations grow in place
##   --busfencetest      with --demo: no vehicle over a fence, rangers through gates only, a bus never through one; --gates[=open] a gate to look at
##   --vehiclebodytest[=TICKS]  with --showcase --speed=4: every vehicle's body against the fences each tick, none stuck; prints VBODYTEST PASS
##   --dinostucktest[=TICKS]  with --showcase, --demo or --load=SLOT and --speed=4: dinosaurs held at a fence with somewhere to go; prints DSTUCKTEST PASS when none is held 60 s; --dstucktrace=NUMBER traces one animal
##   --drive[=first]     with --demo: the owner at the wheel of a ranger jeep (to look at)
##   --jobtest           with --demo: the owner does each vehicle's job himself (F): mend, treat, dart, load, sling, fly and drive guests to care
##   --venuetest         with --demo: restaurant parties, hotel rooms and dining, museum tickets and saved food themes
##   --medtest           with --demo: guest emergencies treated by a First Aid Clinic and by the helicopter
##   --partytest         with --demo: thousands of parties rolled: couples and parents are a man and a woman, friends have different surnames
##   --migratetest       with --load=SLOT of a save from the 240-second day: it loads into the 480-second day unchanged and saves as the new version
##   --entrance2         with --load=SLOT or --demo: buy a second entrance far from the first (paid by a grant)
##   --entrancetest      with --demo: the Welcome Center, a second entrance bought and opened, guests through both, an old entrance grown backward
##   --hotkeytest        build-tool hotkeys: R rotates while placing, else picks the Road tool; on foot Ctrl or Caps Lock toggles walking and running
##   --dinos --feedback --guests  add per-dinosaur and guest-feedback detail to the daily report
##   --slottest          with --demo: named saves are made, listed newest first, overwritten, kept apart and deleted (prints SLOTTEST PASS)
##   --savebrowser=save|open  with --window=menu: the saves window, for pictures
##   --stafftest         with --demo: staff counts change wages and service, survive saving; sandbox grants land in Grants
##   --cleantest         with --demo: stray scraps everywhere are swept up, idle cleaners walk a round
##   --grasstest         with --demo: grass grows, guests mind long grass and neglected gardens, landscapers fix both (starts with the season checks)
##   --seasontest        with --demo: the wet and dry seasons alone (scripts/season_test.gd), SEASONTEST PASS
##   --exercise=ID       start an exercise (scripts/exercises.gd) instead of a new park
##   --exercisetest      every exercise sets up, evaluates, survives a save and load, can be failed and won
##   --balloontest       with --demo: a party rides a Balloon Ride and comes back thrilled
##   --history[=N]       N made-up days of park history (30), to look at the graphs with --window=park|finances
##   --achievements[=N]  for pictures: the first N achievements shown as earned (nothing is written) and the card for the last
##   --achievetest       with --demo: achievements are earned from the park, once, kept in their own file; the secret
##   --talk[=I,J...]     with --interior=TYPE: in conversation with the person at the desk, those choices asked
##   --plottest          with --demo: the island's story: staff remember the owner, the journal, Rupert's goals, the tooth, the nights, the call and the end (prints PLOTTEST PASS)
##   --story=N           with --demo: the island's story told up to stage N (0: the stranger at the gate; 3: the choice; 7: Rachel's son), for pictures with --window=journal or goals
##   --desk              with --interior=park_hq: seated at the owner's computer, its window open
##   --officetest        with --demo: the owner's office in the headquarters (prints OFFICETEST PASS)
##   --storytest         with --demo: the staff characters: clips, casting without repeats, a whole conversation, saving (prints STORYTEST PASS)
##   --kids              with --demo: a Fossil Dig Pit and a Dinosaur Playground with families at play, prints the cell
##   --relocatetest      with --demo: moving a building keeps its books, staff, story and guests
##   --scenerytest       with --demo: giant trees only a Brachiosaurus feeds from, the decorations and what guests make of them
##   --giants            with --demo: giant trees round a hungry Brachiosaurus, prints the cell
##   --crowdtest         with --demo: lanes, watchers at the path's edge, lines, panic that spreads, seats (Crowd)
##   --crowdlook         with --demo: a wide path with people passing, watching, in line and sitting, prints the cell
##   --grand             with --demo: a Grand Garden on open ground, prints the cell
##   --parktest          with --demo --speed=4: closing and reopening the park, the day-by-day history, newly hatched animals
##   --managertest       with --demo: the park manager's advice, one-click actions, dismissing, saving
##   --starttest         a new park (no --demo): Dave and Paula from the first day, the steps to opening, the entrance refused until then
##   --managerdemo       with --demo: a Park Headquarters and a few problems to advise on, for screenshots
##   --managerreport=N   (with --load=SLOT or --demo) a Park Headquarters if none, then after N frames prints the manager's advice
##   --asktest           with --demo: questions typed to the manager (the model loads and matches its Python reference, every kind is answered)
##   --ask=QUESTION      (with --load=SLOT or --demo) prints the manager's answer to a typed question
##   --daytime=T         start at time of day T (0 = 06:00 .. 1 = 22:00), to look at the light (with --speed=0 it stays)
##   --night[=F]         a reserve: start that share F (default 0.5) into the night
##   --nightlight=N      the night brightness setting 0..3 for this run (Settings.night_light)
##   --stockrun=DAYS[,GOATS,PIGS]  with --demo: a wild herd left alone that long; a STOCKRUN line a day, then quits
##   --goats[=poses|vultures]    with --demo: six goats and pigs out of every Livestock Feeder at once (to look at)
##   --flylook[=fished]  with --demo: fish in the predators' pond and a Quetzalcoatlus gliding over it, to look at
##   --fishtest          with --demo: fish stocks and the Quetzalcoatlus fishing and flying (part of --dinotest)
##   --foraytest         with --demo --speed=4: a Quetzalcoatlus flies out of its exhibit for a wild goat and a pig and carries each home
##   --foraylook         with --demo (and --speed=0): a Quetzalcoatlus flying a goat's carcass home, to look at
##   --dinotest          with --demo: observe a full day and check social, rest and survival decisions
##   --behaviortest      with --demo: stalking, herd defense, rank at a kill, sparring, play, baths, basking, guests, frights (prints BEHAVIORTEST PASS)
##   --daytest[=walk|first]  with --demo: log the frames either side of the day's change; nothing may jump
##   --title             start at the main menu whatever the other flags (scripts/ui/title.gd; without flags the game starts there anyway)
##   --inputbot="T:EVENT;..."  plays keys and mouse on a schedule (scripts/input_bot.gd), for recordings on a real screen
##   --titletest         with --title: the main menu, a new park from it and back again (prints TITLETEST PASS)
##   --nohud             hide the whole interface (for screenshots of the park alone)
##   --loadtime          print how long each stage of loading took and the first frames (scripts/ui/loading_screen.gd)
##   --staged            load in stages behind the loading screen even headless or with --screenshot
##   --loadscreen[=K]    stop before loading stage K and keep the loading screen up (with --screenshot: save it after --frames)
##   --decks[=tower|dome|platform][,first]  with --demo: a Viewing Tower and a Viewing Dome with guests on them
##                       (and on the demo's platforms), prints where; with a name the owner walks that deck
##   --balloons          with --demo: a Balloon Ride by the gate, its balloon up over the dinosaurs (camera aimed at it unless --cam)

var _scroll_bottom := -1
var _scroll_worst := 0


## The HUD rebuilds open windows every second; scrolling must survive that.
func _scroll_test() -> void:
	var sc: ScrollContainer = hud._window_scroll
	if _frame == 10:
		hud.paleo_tab = 2   # Dig sites: taller than the window
		hud.open_window("research")
	elif _frame == 40:
		sc.scroll_vertical = 100000
	elif _frame == 45:
		_scroll_bottom = sc.scroll_vertical
		print("SCROLLTEST bottom=%d of content %d, view %d" % [_scroll_bottom, int(hud._window_body.size.y), int(sc.size.y)])
	elif _frame > 45 and _frame < 400:
		_scroll_worst = maxi(_scroll_worst, absi(sc.scroll_vertical - _scroll_bottom))
	elif _frame == 400:
		var ok := _scroll_bottom > 0 and _scroll_worst <= 2
		print("SCROLLTEST %s (moved up to %d px)" % ["PASS" if ok else "FAIL", _scroll_worst])
		if not _args.has("hovertest"):
			get_tree().quit()
	elif _frame == 420:
		get_tree().quit()   # --hovertest's last checks end at 414


## --measuretest: the Measure tool's key, its two points, the figures it gives,
## the compass and Esc.
func _measure_test() -> void:
	var key := func(code: int) -> void:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.pressed = true
		build_tool._unhandled_input(ev)
	var t := build_tool
	key.call(KEY_B)
	var picked := t.tool == "measure" and t.measure().is_empty()
	# 30 m north and 40 m west of the first point, 6 m higher: 50 m on the level.
	var a := Vector3(200.0, 2.0, 200.0)
	var b := a + Vector3(40.0, 6.0, 30.0)
	t._hover_valid = true
	t._hover_point = a
	t._on_press(false)
	t._hover_point = b
	var m1 := t.measure()
	var follows: bool = not m1.is_empty() and not bool(m1["set"]) and is_equal_approx(float(m1["run"]), 50.0)
	t._on_press(false)
	t._hover_point = a + Vector3(5, 0, 5)
	var m := t.measure()
	var fixed: bool = not m.is_empty() and bool(m["set"]) and is_equal_approx(float(m["run"]), 50.0) and is_equal_approx(float(m["rise"]), 6.0)
	var deg := rad_to_deg(float(m.get("bearing", 0.0)))
	var points: bool = absf(deg - (360.0 - rad_to_deg(atan2(40.0, 30.0)))) < 0.01 and MeasureView.point_name(m["bearing"]) == "north-west" \
		and MeasureView.point_name(BuildTool.bearing(-1.0, 0.0)) == "east" and MeasureView.degrees(BuildTool.bearing(0.0, -1.0)) == "180°"
	var height := is_equal_approx(t.pointer_height(), 2.0 - Game.WATER_LEVEL)
	var text := Units.dist(86.44, true) == "86.4 m" and Units.dist(1240.2, true) == "1,240 m" and Units.dist(243.0, false, 10) == "240 m"
	# Units are the player's choice, distances and heights apart (not saved here).
	var du := Settings.dist_unit
	var hu := Settings.height_unit
	Settings.dist_unit = 1
	Settings.height_unit = 1
	var units := Units.dist(100.0) == "109 yd" and Units.height(100.0) == "328 ft" and Units.height(2.0, true) == "6.6 ft"
	Settings.dist_unit = 2
	Settings.height_unit = 0
	units = units and Units.dist(1000.0) == "3,281 ft" and Units.height(100.0) == "100 m"
	Settings.dist_unit = du
	Settings.height_unit = hu
	units = units and Settings.KEYS.has("dist_unit") and Settings.KEYS.has("height_unit")
	key.call(KEY_ESCAPE)
	var cleared := t.tool == "measure" and t.measure_stage == 0
	key.call(KEY_ESCAPE)
	var left := t.tool == "select"
	# By the map button: the ruler picks the tool and puts it away, the compass turns the view north.
	var needle := false
	if hud != null and hud.compass != null and hud.ruler != null:
		hud.toggle_measure()
		var up := t.tool == "measure" and hud.ruler.button_pressed
		hud.toggle_measure()
		rig.yaw = PI * 0.5
		rig._want_yaw = PI * 0.5
		hud.compass.face_north()
		needle = up and t.tool == "select" and not hud.ruler.button_pressed and absf(wrapf(rig._want_yaw - PI, -PI, PI)) < 0.001
	var ok: bool = picked and follows and fixed and points and height and text and units and needle and cleared and left
	print("MEASURETEST %s (B picks it: %s, line follows the pointer: %s, 50 m and 6 m up: %s, bearing %.1f and compass: %s, pointer height: %s, text: %s, units: %s, ruler and compass buttons: %s, Esc clears: %s, then leaves: %s)" % [
		"PASS" if ok else "FAIL", picked, follows, fixed, deg, points, height, text, units, needle, cleared, left])
	get_tree().quit()


## --brushtest: the wheel must resize the brush of an area tool (and not zoom),
## and zoom as usual with any other tool or with Ctrl held.
func _brush_test() -> void:
	var wheel := func(ctrl: bool) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.ctrl_pressed = ctrl
		ev.position = Vector2(800, 300)
		Input.parse_input_event(ev)
	match _frame:
		20:
			build_tool.set_tool("raise")
			Game.test_state = {"size": build_tool.terrain_size, "zoom": rig._want_distance}
		25:
			wheel.call(false)
		30:
			var resized: bool = build_tool.terrain_size == int(Game.test_state["size"]) + 1 and is_equal_approx(rig._want_distance, float(Game.test_state["zoom"]))
			Game.test_state["a"] = resized
			wheel.call(true)
		35:
			Game.test_state["b"] = rig._want_distance < float(Game.test_state["zoom"]) and build_tool.terrain_size == int(Game.test_state["size"]) + 1
			build_tool.set_tool("fence")
			Game.test_state["zoom"] = rig._want_distance
			wheel.call(false)
		40:
			Game.test_state["c"] = rig._want_distance < float(Game.test_state["zoom"])
			# The path tool: the wheel widens the path, up to four cells.
			build_tool.set_tool("path")
			Game.test_state["zoom"] = rig._want_distance
			for k in 5:
				wheel.call(false)
		45:
			var at := LANDING + Vector2i(9, 14)
			build_tool._hover_cell = at
			var wide := build_tool._drag_cells(at, at + Vector2i(5, 0))
			Game.test_state["d"] = build_tool.path_width == BuildTool.PATH_WIDTH_MAX and wide.size() == 9 * 4 and is_equal_approx(rig._want_distance, float(Game.test_state["zoom"]))
			# The rock tool: the wheel sets the size, R the shape; rocks are saved, and a path clears them.
			build_tool.set_tool("rock")
			Game.test_state["size"] = build_tool.rock_size
			wheel.call(false)
		50:
			var at := LANDING + Vector2i(9, 14)
			var e: bool = build_tool.rock_size == int(Game.test_state["size"]) + 1
			e = e and map.add_rock(at, Rocks.SPIRE, build_tool.rock_size) and not map.can_place_rock(at) and not map.can_place_tree(at)
			var saved := map.to_dict()
			map.rock[map.idx_v(at)] = 0
			map.load_dict(saved)
			e = e and Rocks.shape_of(map.rock[map.idx_v(at)]) == Rocks.SPIRE and Rocks.size_of(map.rock[map.idx_v(at)]) == build_tool.rock_size
			map.add_paths([at] as Array[Vector2i])
			e = e and map.rock[map.idx_v(at)] == 0
			# The tree brush: every cell when small, a looser stand when big.
			build_tool.set_tool("tree")
			build_tool._hover_cell = at
			build_tool.paint_size = 1
			var all := build_tool._paint_cells()
			var gaps := 0
			for c in all:
				gaps += int(build_tool.tree_gap(c))
			e = e and gaps == 0
			# A big brush plants thinly, and another stroke adds a different scatter.
			build_tool.paint_size = BuildTool.PAINT_SIZE_MAX
			all = build_tool._paint_cells()
			var first := {}
			for c in all:
				if not build_tool.tree_gap(c):
					first[c] = true
			build_tool._dragging = true
			build_tool._on_release()
			var added := 0
			for c in all:
				if not build_tool.tree_gap(c) and not first.has(c):
					added += 1
			var share := float(first.size()) / all.size()
			e = e and share > 0.03 and share < 0.12 and added > 0 and float(added) / all.size() < 0.12
			# Giants from a big brush keep GIANT_PATCH_GAP clear of each other (Matt,
			# 2026-12-13: patches were too dense), from a one-cell brush only GIANT_GAP.
			build_tool.set_tool("tree", "giant")
			build_tool._hover_cell = at
			build_tool.paint_size = BuildTool.PAINT_SIZE_MAX
			var giants := build_tool.tree_plan()
			var apart := not giants.is_empty()
			for i in giants.size():
				for j in range(i + 1, giants.size()):
					apart = apart and maxi(absi(giants[i].x - giants[j].x), absi(giants[i].y - giants[j].y)) > BuildTool.GIANT_PATCH_GAP
			build_tool.paint_size = 0
			var one := build_tool.tree_plan()
			e = e and apart and one.size() <= 1
			print("BRUSHTEST trees: %d of %d cells in a stroke (%d more in the next), %d giants from the biggest brush" % [first.size(), all.size(), added, giants.size()])
			build_tool.set_tool("tree")
			build_tool.paint_size = 0
			Game.test_state["e"] = e
			# A building with styles: the wheel goes round them and does not zoom.
			build_tool.set_tool("building", "restaurant")
			Game.test_state["zoom"] = rig._want_distance
			Game.test_state["style"] = build_tool.food_theme
			wheel.call(false)
		55:
			var e: bool = Game.test_state["e"]
			var f: bool = build_tool.food_theme != String(Game.test_state["style"]) and is_equal_approx(rig._want_distance, float(Game.test_state["zoom"]))
			f = f and hud._food_style.get_item_metadata(hud._food_style.selected) == build_tool.food_theme
			for k in VenueDesign.THEMES.size() - 1:
				build_tool.resize_brush(1)
			f = f and build_tool.food_theme == String(Game.test_state["style"])
			e = e and f
			# The bulldozer: a drag that moves onto a building leaves it, a click takes it.
			var stand: Building = null
			for b in Game.buildings:
				if b.data.get("kind", "") != "entrance":
					stand = b
					break
			if stand != null:
				var n0 := Game.buildings.size()
				build_tool.set_tool("bulldoze")
				build_tool.paint_size = 0
				build_tool._hover_valid = true
				build_tool._hover_cell = stand.origin
				build_tool._hover_point = map.cell_center(stand.origin)
				build_tool._last_paint = Vector2i(-99, -99)
				build_tool._paint()
				var spared := Game.buildings.size() == n0
				build_tool._last_paint = Vector2i(-99, -99)
				build_tool._paint(true)
				e = e and spared and Game.buildings.size() == n0 - 1
			else:
				e = false
			var ok: bool = Game.test_state["a"] and Game.test_state["b"] and Game.test_state["c"] and Game.test_state["d"] and e
			print("BRUSHTEST %s (wheel resizes: %s, ctrl+wheel zooms: %s, other tools zoom: %s, path width: %s, rocks: %s)" % [
				"PASS" if ok else "FAIL", Game.test_state["a"], Game.test_state["b"], Game.test_state["c"], Game.test_state["d"], e])
			Game.test_state = {}
			get_tree().quit()


## --rdtest (a new park): one project at a time without an R&D Workshop, two
## with one; the second waits if the workshop goes; both survive saving.
func _rd_test() -> void:
	var r := Game.research
	var ids: Array[String] = []
	for id: String in Game.TECH:
		if (Game.TECH[id].get("needs", []) as Array).is_empty() and not r.unlocked.has(id):
			ids.append(id)
	var fails: Array[String] = []
	var check := func(what: String, ok: bool) -> void:
		if not ok:
			fails.append(what)
	Game.money = 1000000
	check.call("three projects to try", ids.size() >= 3)
	check.call("one slot", r.project_slots() == 1)
	check.call("first starts", r.start_project(ids[0]))
	check.call("second refused", not r.start_project(ids[1]) and r.project2.is_empty())
	var shop := BuildTool.spawn_building("rd_workshop", LANDING + Vector2i(8, 8))
	check.call("two slots", r.project_slots() == 2 and Game.count_buildings("rd") == 1)
	check.call("same one refused", not r.start_project(ids[0]))
	var money := Game.money
	check.call("second starts and is paid for", r.start_project(ids[1]) and money - Game.money == int(Game.TECH[ids[1]]["cost"]))
	check.call("third refused", not r.start_project(ids[2]))
	r.advance(1.0)
	var saved := r.to_dict()
	r.from_dict(JSON.parse_string(JSON.stringify(saved)))
	check.call("both saved", String(r.project.get("id", "")) == ids[0] and String(r.project2.get("id", "")) == ids[1])
	Game.buildings.erase(shop)
	var left := float(r.project2["left"])
	r.advance(1.0)
	check.call("second waits without the workshop", is_equal_approx(float(r.project2["left"]), left))
	Game.buildings.append(shop)
	r.advance(float(r.project["left"]) + 0.1)
	check.call("first done", r.unlocked.has(ids[0]))
	r.advance(100000.0)
	check.call("both done", r.unlocked.has(ids[1]) and r.projects().is_empty() and r.projects_done == 2)
	print("RDTEST %s%s" % ["PASS" if fails.is_empty() else "FAIL", "" if fails.is_empty() else ": " + ", ".join(fails)])
	get_tree().quit()


## The nearest straight crossing (land, 4-30 cells of water, land) to `near`
## along x, as [bank_a, bank_b], or [] if none.
func _find_crossing(near: Vector2i, skip_row := -1, road := false) -> Array[Vector2i]:
	var best: Array[Vector2i] = []
	var best_d := 1 << 30
	for z in range(4, map.n - 4, 3):
		if absi(z - skip_row) < 4:
			continue
		var x := 1
		while x < map.n - 2:
			if not map.is_water(Vector2i(x, z)) and map.is_water(Vector2i(x + 1, z)):
				var e := x + 1
				while e < map.n - 1 and map.is_water(Vector2i(e, z)):
					e += 1
				var run := e - x - 1
				if run >= 4 and run <= 30 and e < map.n - 1:
					var d := Vector2i(x, z).distance_squared_to(near)
					# A road bridge is four cells wide: it needs banks that suit.
					if d < best_d and not (road and map.bridge_plan(Vector2i(x, z), Vector2i(e, z), ParkMap.BRIDGE_ROAD)["problem"] != ""):
						best_d = d
						best = [Vector2i(x, z), Vector2i(e, z)]
				x = e
			else:
				x += 1
	return best


## --bridgetest: a footbridge carries guests (not dinosaurs) over a lake at
## deck height, a road bridge carries vehicles, and both come down again.
func _bridge_test() -> void:
	var ok := true
	var notes: Array[String] = []
	var cross := _find_crossing(LANDING)
	if cross.is_empty():
		print("BRIDGETEST FAIL (no lake crossing found)")
		get_tree().quit()
		return
	var a := cross[0]
	var b := cross[1]
	var plan := map.bridge_plan(a, b, ParkMap.BRIDGE_FOOT)
	var cells: Array[Vector2i] = plan["cells"]
	map.add_bridge(cells, ParkMap.BRIDGE_FOOT)
	var mid := cells[cells.size() / 2]
	var route := map.visitor_graph.get_id_path(map.idx_v(a), map.idx_v(b)) if map.visitor_graph.has_point(map.idx_v(a)) and map.visitor_graph.has_point(map.idx_v(b)) else PackedInt64Array()
	var deck_y := map.cell_center(mid).y
	ok = ok and route.size() == cells.size() + 2
	ok = ok and deck_y > Game.WATER_LEVEL + 0.7
	ok = ok and not map.is_walkable(mid)
	ok = ok and map.dino_steps(mid) == 0
	# Heights along the deck change smoothly (no step over 0.6 m in half a cell).
	var worst := 0.0
	var prev := map.ground_y((a.x + 0.5) * Game.CELL, (a.y + 0.5) * Game.CELL)
	for k in range(1, (cells.size() + 1) * 4 + 1):
		var x := (a.x + 0.5 + k * 0.25) * Game.CELL
		var y := map.ground_y(x, (a.y + 0.5) * Game.CELL)
		worst = maxf(worst, absf(y - prev))
		prev = y
	ok = ok and worst < 0.6
	notes.append("footbridge %d cells, guest route %d, deck %.1f m above water, worst step %.2f m" % [cells.size(), route.size(), deck_y - Game.WATER_LEVEL, worst])
	# A road bridge on another crossing: the vehicle route keeps to it.
	var cross2 := _find_crossing(LANDING, a.y, true)
	if cross2.is_empty():
		ok = false
		notes.append("no crossing for a road bridge")
	else:
		# As wide as a road: four strips side by side, one bridge.
		var plan2 := map.bridge_plan(cross2[0], cross2[1], ParkMap.BRIDGE_ROAD)
		var line2: Array[Vector2i] = plan2["line"]
		var cells2: Array[Vector2i] = plan2["cells"]
		map.build_bridge(plan2, ParkMap.BRIDGE_ROAD)
		var vr := map.vehicle_route(cross2[0], cross2[1])
		var straight := vr.size() == absi(cross2[1].x - cross2[0].x) + 1
		var wide := cells2.size() == line2.size() * ParkMap.ROAD_WIDTH
		var strips := ParkMap.bridge_offsets(ParkMap.BRIDGE_ROAD)
		for c in line2:
			for s: int in strips:
				if s == 0:
					continue
				var o := c + Vector2i(0, s)
				wide = wide and (map.bridge[map.idx_v(o)] & 3 == ParkMap.BRIDGE_ROAD or map.is_road(o))
				wide = wide and (not map.is_bridge(o) or absf(map.cell_center(o).y - map.cell_center(c).y) < 0.01)
		for c in cells2:
			wide = wide and map.is_drivable(c) and map.is_road(c)
		# Its two ends are straight lines across, and all along them the deck
		# comes down exactly onto the ground: no gap and no step.
		var gap := 0.0
		var x_lo := 1 << 30
		var x_hi := -1
		for c in cells2:
			x_lo = mini(x_lo, c.x)
			x_hi = maxi(x_hi, c.x)
		for c in cells2:
			if c.x != x_lo and c.x != x_hi:
				continue
			wide = wide and not map.is_bridge(c + Vector2i(-1 if c.x == x_lo else 1, 0)) and not map.is_water(c + Vector2i(-1 if c.x == x_lo else 1, 0))
			var ex := (c.x if c.x == x_lo else c.x + 1) * Game.CELL
			var inward := 0.001 if c.x == x_lo else -0.001
			for q in 9:
				var zz := (c.y + 0.02 + 0.12 * q) * Game.CELL
				gap = maxf(gap, absf(map.ground_y(ex + inward, zz) - maxf(terrain.height_at(ex - inward, zz), Game.WATER_LEVEL)))
		ok = ok and gap < 0.02
		notes.append("worst gap at its ends %.3f m" % gap)
		# Traffic keeps to the right half of it.
		var probe := Drive.new(self)
		var lane := probe._lane_for(map.cell_center(line2[line2.size() / 2]), Vector2(1, 0))
		probe.retire()
		ok = ok and straight and wide and lane > 1.0
		notes.append("road bridge %d cells long, %d in all, vehicle route %d, lane %.1f m right of the middle" % [line2.size(), cells2.size(), vr.size(), lane])
		var m2 := line2[line2.size() / 2]
		map.remove_road(m2)   # a road bridge is not bulldozed as road
		ok = ok and map.is_drivable(m2)
		var gone := map.remove_bridge(cells2[cells2.size() - 1])
		ok = ok and gone == cells2.size() and not map.is_drivable(m2) and not map.is_road(m2 + Vector2i(0, 1)) and not map.is_road(line2[0])
	var removed := map.remove_bridge(mid)
	ok = ok and removed == cells.size() and not map.visitor_graph.has_point(map.idx_v(mid))
	# The deck holds the ground under it in place.
	var c0 := cells[0]
	ok = ok and not map.is_vertex_locked(c0.x, c0.y)
	ok = _overpass_test(notes) and ok
	ok = _auto_bridge_test(notes, a, b, cross2) and ok
	print("BRIDGETEST %s (%s)" % ["PASS" if ok else "FAIL", "; ".join(notes)])
	get_tree().quit()


## Part of --bridgetest: a road laid in whole pieces, an arched footbridge
## over it (guests above, vehicles beneath), and bulldozing that cuts the
## road clean across and never leaves it narrower.
func _overpass_test(notes: Array[String]) -> bool:
	var ok := true
	var spot := _dry_spot(-7, 8, -6, 7, 1.0)
	var line := _line(spot + Vector2i(-6, 0), spot + Vector2i(6, 0))
	var laid := map.lay_road(line)
	ok = ok and laid == (13 + ParkMap.ROAD_WIDTH - 1) * ParkMap.ROAD_WIDTH
	# A piece that does not fit whole is not laid at all.
	map.add_tracks([spot + Vector2i(0, 6)] as Array[Vector2i])
	ok = ok and map.lay_road([spot + Vector2i(0, 5)] as Array[Vector2i]) == 0 and not map.is_road(spot + Vector2i(0, 4))
	map.remove_track(spot + Vector2i(0, 6))
	var a := spot + Vector2i(0, ParkMap.road_lo() - 1)
	var b := spot + Vector2i(0, ParkMap.road_hi())
	var plan := map.bridge_plan(a, b, ParkMap.BRIDGE_FOOT)
	var cells: Array[Vector2i] = plan["cells"]
	ok = ok and plan["problem"] == "" and bool(plan["over"]) and cells.size() == ParkMap.ROAD_WIDTH + ParkMap.OVER_STAIRS * 2
	if not ok:
		notes.append("footbridge over a road: %s" % plan["problem"])
		return false
	map.build_bridge(plan, ParkMap.BRIDGE_FOOT)
	var e0 := cells[0] - Vector2i(0, 1)
	var e1 := cells[cells.size() - 1] + Vector2i(0, 1)
	var route := map.visitor_graph.get_id_path(map.idx_v(e0), map.idx_v(e1)) if map.visitor_graph.has_point(map.idx_v(e0)) and map.visitor_graph.has_point(map.idx_v(e1)) else PackedInt64Array()
	var mid := map.cell_center(spot)
	var room := mid.y - terrain.height_at(mid.x, mid.z)
	var under := map.road_y(mid.x, mid.z) - terrain.height_at(mid.x, mid.z)
	var vr := map.vehicle_route(spot + Vector2i(-6, 0), spot + Vector2i(6, 0))
	var through := false
	for p in vr:
		through = through or map.world_to_cell(p).x == spot.x
	ok = ok and route.size() == cells.size() + 2 and room > 3.5 and absf(under) < 0.01 and through
	ok = ok and map.is_drivable(spot) and not map.is_drivable(a) and not map.is_walkable(a)
	# No stepping onto the deck from the side, or off it onto the road.
	ok = ok and map.visitor_graph.get_point_connections(map.idx_v(spot)).size() == 2
	# Heights along the deck change smoothly.
	var worst := 0.0
	var x := (spot.x + 0.5) * Game.CELL
	var prev := map.ground_y(x, (e0.y + 0.5) * Game.CELL)
	for k in range(1, (cells.size() + 1) * 4 + 1):
		var y := map.ground_y(x, (e0.y + 0.5 + k * 0.25) * Game.CELL)
		worst = maxf(worst, absf(y - prev))
		prev = y
	ok = ok and worst < 0.75
	# A bridge from before the stairs (ramps two cells longer at each end) is cut back to this one.
	var before := map.ground_y(x, (spot.y + 0.5) * Game.CELL)
	var flag := map.bridge[map.idx_v(cells[0])]
	for o: Vector2i in [e0, e0 - Vector2i(0, 1), e1, e1 + Vector2i(0, 1)]:
		map.path[map.idx_v(o)] = 1
		map.bridge[map.idx_v(o)] = flag
		map.deck[map.idx_v(o)] = 1.0
	ok = ok and map.restair() == 1 and map.restair() == 0 and not map.is_over(e0) and map.is_over(cells[0]) and map.is_visitor_cell(e0)
	ok = ok and absf(map.ground_y(x, (spot.y + 0.5) * Game.CELL) - before) < 0.001
	map.remove_path(e0 - Vector2i(0, 1))
	map.remove_path(e1 + Vector2i(0, 1))
	# The tallest vehicle fits under it at the curb.
	var tall := 0.0
	for kind: String in ["ranger", "maintenance", "tour", "bus"]:
		var model := Vehicle._model(kind, Vehicle.driver_profile(kind))
		tall = maxf(tall, (model.mesh.get_aabb().end.y) * model.scale.y + model.position.y)
		model.free()
	var edge := map.ground_y(x + 0.0, (spot.y - 1) * Game.CELL + 0.2) - terrain.height_at(x, (spot.y - 1) * Game.CELL + 0.2)
	ok = ok and edge - 0.3 > tall
	notes.append("footbridge over a road %d cells, guest route %d, %.1f m over the road (%.1f at the curb, tallest vehicle %.1f), worst step %.2f m" % [cells.size(), route.size(), room, edge, tall, worst])
	# Bulldozing beside the footbridge cuts the road clean across and leaves the bridge.
	map.remove_road(spot + Vector2i(3, 1))
	var cut := true
	for dz in range(ParkMap.road_lo(), ParkMap.road_hi()):
		cut = cut and not map.is_road(spot + Vector2i(3, dz)) and map.is_road(spot + Vector2i(2, dz)) and map.is_road(spot + Vector2i(4, dz))
	ok = ok and cut and map.is_over(spot)
	# Under it, the bridge comes down with the road.
	map.remove_road(spot + Vector2i(0, -1))
	ok = ok and not map.is_bridge(spot) and not map.is_bridge(a) and not map.is_road(spot) and map.is_walkable(a)
	# Every road cell left is part of a whole piece.
	var whole := true
	var back_lo := -(ParkMap.road_hi() - 1)
	var back_hi := -ParkMap.road_lo() + 1
	for dz in range(ParkMap.road_lo() - 1, ParkMap.road_hi() + 1):
		for dx in range(-8, 10):
			var c := spot + Vector2i(dx, dz)
			if not map.is_road(c):
				continue
			var covered := false
			for ez in range(back_lo, back_hi):
				for ex in range(back_lo, back_hi):
					covered = covered or map.is_road_core(c + Vector2i(ex, ez))
			whole = whole and covered
	ok = ok and whole
	notes.append("road cut clean across %s, whole pieces left %s" % [cut, whole])
	return ok


## Part of --bridgetest: there are no bridge tools. The road, track and path
## tools dragged across water build their own bridge, and a path dragged
## across a road goes over it.
func _auto_bridge_test(notes: Array[String], a: Vector2i, b: Vector2i, cross2: Array[Vector2i]) -> bool:
	var ok := true
	Game.money = 5000000
	# Road: four cells of deck wide, road pieces on both banks, one drive.
	if cross2.is_empty():
		return false
	var before := Game.money
	build_tool.set_tool("road")
	build_tool._drag_cell = cross2[0] - Vector2i(3, 0)
	build_tool._hover_cell = cross2[1] + Vector2i(3, 0)
	var plan := build_tool.line_plan(build_tool._drag_cell, build_tool._hover_cell)
	build_tool._commit_line()
	var mid := (cross2[0] + cross2[1]) / 2
	var road_ok: bool = plan["problem"] == "" and (plan["spans"] as Array).size() == 1 and before - Game.money == int(plan["cost"]) and int(plan["bridges"]) > 0
	road_ok = road_ok and map.bridge[map.idx_v(mid)] & 3 == ParkMap.BRIDGE_ROAD and map.is_bridge(mid + Vector2i(0, 1)) and map.is_bridge(mid - Vector2i(0, 1)) and map.is_bridge(mid + Vector2i(0, 2))
	road_ok = road_ok and map.is_road_core(cross2[0] - Vector2i(2, 0)) and map.is_road_core(cross2[1] + Vector2i(2, 0))
	var vr := map.vehicle_route(cross2[0] - Vector2i(3, 0), cross2[1] + Vector2i(3, 0))
	var on := 0
	for p in vr:
		on += int(map.is_road(map.world_to_cell(p)))
	road_ok = road_ok and on == vr.size() and vr.size() > 0
	# A drag that ends in the water builds no bridge.
	map.remove_bridge(mid)
	build_tool._hover_cell = mid
	var short := build_tool.line_plan(build_tool._drag_cell, mid)
	road_ok = road_ok and short["problem"] != "" and int(short["bridges"]) == 0
	notes.append("road dragged over water: bridge %s, $%d" % [road_ok, int(plan["cost"])])
	# Tour track: two cells wide with its own bridge, and the tour crosses it.
	map.remove_path(a)   # left by the footbridge tested first
	map.remove_path(b)
	build_tool.set_tool("track")
	build_tool._drag_cell = a - Vector2i(3, 0)
	build_tool._hover_cell = b + Vector2i(3, 0)
	plan = build_tool.line_plan(build_tool._drag_cell, build_tool._hover_cell)
	build_tool._commit_line()
	mid = (a + b) / 2
	var track_ok: bool = plan["problem"] == "" and map.bridge[map.idx_v(mid)] & 3 == ParkMap.BRIDGE_TRACK and map.bridge[map.idx_v(mid + Vector2i(0, 1))] & 3 == ParkMap.BRIDGE_TRACK
	track_ok = track_ok and not map.is_bridge(mid - Vector2i(0, 1)) and map.track_wide(a - Vector2i(2, 0)) and map.track_wide(mid)
	var tour := map.tour_route(a - Vector2i(3, 0))
	track_ok = track_ok and tour.has(b + Vector2i(3, 0)) and tour.has(mid) and not tour.has(mid + Vector2i(0, 1))
	track_ok = track_ok and absf(map.track_point(mid).z - (mid.y + 1.0) * Game.CELL) < 0.01 and map.is_drivable(mid)
	# Bulldozing the track takes its whole width; the bridge comes down in one.
	map.remove_track(a - Vector2i(2, -1))
	track_ok = track_ok and not map.is_track(a - Vector2i(2, 0)) and not map.is_track(a - Vector2i(2, -1)) and map.is_track(a - Vector2i(1, 0))
	map.remove_bridge(mid)
	track_ok = track_ok and not map.is_track(mid) and not map.is_bridge(mid + Vector2i(0, 1))
	notes.append("track dragged over water: bridge %s, tour route %d cells" % [track_ok, tour.size()])
	# Path: a footbridge over water, and over a road instead of a crossing.
	for x in range(a.x - 4, b.x + 5):
		for z in range(a.y, a.y + 2):
			map.remove_track(Vector2i(x, z))
	build_tool.set_tool("path")
	build_tool.path_width = 2
	build_tool._drag_cell = a - Vector2i(3, 0)
	build_tool._hover_cell = b + Vector2i(3, 0)
	build_tool._commit_line()
	# The footbridge is as wide as the path: two cells here.
	var path_ok := map.bridge[map.idx_v(mid)] == ParkMap.BRIDGE_FOOT and map.bridge[map.idx_v(mid + Vector2i(0, 1))] == ParkMap.BRIDGE_FOOT and not map.is_bridge(mid + Vector2i(0, 2)) and not map.is_bridge(mid - Vector2i(0, 1)) and map.is_visitor_cell(a - Vector2i(3, 0)) and map.is_visitor_cell(a - Vector2i(3, -1))
	var spot := _dry_spot(-7, 8, -7, 8, 1.0)
	map.lay_road(_line(spot + Vector2i(-6, 0), spot + Vector2i(6, 0)))
	build_tool._drag_cell = spot + Vector2i(0, -6)
	build_tool._hover_cell = spot + Vector2i(0, 6)
	plan = build_tool.line_plan(build_tool._drag_cell, build_tool._hover_cell)
	build_tool._commit_line()
	var crossings := 0
	for dx in range(-7, 8):
		for dz in range(ParkMap.road_lo(), ParkMap.road_hi()):
			var c := spot + Vector2i(dx, dz)
			crossings += int(map.is_road(c) and map.path[map.idx_v(c)] == 1 and not map.is_over(c))
	var e0 := spot + Vector2i(0, -6)
	var e1 := spot + Vector2i(0, 6)
	var walk := map.visitor_graph.get_id_path(map.idx_v(e0), map.idx_v(e1)) if map.visitor_graph.has_point(map.idx_v(e0)) and map.visitor_graph.has_point(map.idx_v(e1)) else PackedInt64Array()
	path_ok = path_ok and plan["problem"] == "" and map.is_over(spot) and map.is_over(spot + Vector2i(1, 0)) and not map.is_over(spot + Vector2i(2, 0)) and not map.is_over(spot - Vector2i(1, 0)) and crossings == 0 and walk.size() == 13
	# With no room for the stairs the path crosses on the level, as before.
	var block := spot + Vector2i(4, 3)
	map.add_tracks([block] as Array[Vector2i])
	build_tool._drag_cell = spot + Vector2i(4, -3)
	build_tool._hover_cell = spot + Vector2i(4, 2)
	build_tool._commit_line()
	path_ok = path_ok and map.is_track(block) and not map.is_over(spot + Vector2i(4, 0)) and map.is_visitor_cell(spot + Vector2i(4, 0)) and map.is_road(spot + Vector2i(4, 0))
	build_tool.path_width = 1
	build_tool.set_tool("select")
	notes.append("path dragged over water and over a road: %s (guest route %d, level crossings %d)" % [path_ok, walk.size(), crossings])
	return ok and road_ok and track_ok and path_ok


## --viewtest (with --demo): a guest up a viewing tower and one in a viewing
## dome (inside the herbivore pen, entered from outside) must get there, be
## thrilled faster than from the path, and say so.
var _view_guests: Array[Visitor] = []
var _view_t := 0.0


func _view_test() -> void:
	var cx := Game.map_cells / 2
	if _frame == 20:
		Game.research.unlock_all()
		var tower := _buy_building("viewing_tower", Vector2i(cx + 1, 24), true, false, 16)
		# The Viewing Dome tool: the first click only chooses the entrance's
		# place, the second builds the dome and the entrance and charges for both.
		# Where the tool, held there, turns the entrance to face the path.
		var door_at := ParkMap.first_in_rings(Vector2i(cx - 1, 20), 8, func(at: Vector2i) -> bool:
			var r := BuildTool.fit_turn("dome_entrance", at, 0)
			return BuildTool.site_problem("dome_entrance", BuildTool.held_origin("dome_entrance", at, r), r) == "")
		var dome_at := _free_spot("viewing_dome", Vector2i(cx - 10, 22), false)
		var before := Game.buildings.size()
		var money := Game.money
		build_tool.set_tool("building", "viewing_dome")
		build_tool.rot = 0
		build_tool._hover_valid = true
		build_tool._hover_cell = door_at
		build_tool._place_building()
		var staged: bool = Game.buildings.size() == before and build_tool.door_spot == door_at and Game.money == money
		build_tool._hover_cell = dome_at + Vector2i.ONE
		build_tool.rot = 0   # the entrance was turned to face the path, the dome keeps its turn
		build_tool._place_building()
		var dome := map.building_at(dome_at)
		var door := map.building_at(door_at)
		staged = staged and Game.money == money - BuildTool.dome_cost() and build_tool.door_spot == ParkMap.NO_CELL
		build_tool.set_tool("select")
		Game.test_state = {"built": staged and tower != null and dome != null and door != null and dome.type == "viewing_dome" and door.type == "dome_entrance", "linked": door != null and door.linked_dome() == dome, "gain": {}, "stood": {}, "tower": tower, "door": door}
		for b: Building in [tower, door]:
			if b == null:
				continue
			var g := Visitor.new()
			g.setup(map.entrance_cell, Game.next_visitor_number())
			Game.entities.add_child(g)
			Game.visitors.append(g)
			g.state = Visitor.S.WALK
			g.excitement = 0.0
			g._go_to(b)
			_view_guests.append(g)
		_view_t = 0.0
	elif _frame > 20:
		_view_t += Game.sim_dt(get_process_delta_time())
		var s := Game.test_state
		for g in _view_guests:
			if not is_instance_valid(g):
				continue
			g.hunger = 0.0
			g.thirst = 0.0
			g.bladder = 0.0
			g.energy = 1.0
			# One guest can visit a shop while the other is still on the deck.
			if g.state == Visitor.S.USE and (g._goal_building == s["tower"] or g._goal_building == s["door"]) and not s["gain"].has(g.activity):
				s["gain"][g.activity] = [g.excitement, -1.0]
			# Up there they are seen, standing on the deck itself.
			if g.state == Visitor.S.USE and g.on_deck != null and not g.hidden:
				var dk := g.on_deck
				if absf(g.draw_pos.y - dk.floor_y()) < 0.01 and dk.can_stand(g.draw_pos) and g.draw_pos.distance_to(dk.spot(g._deck_spot)) < 0.1:
					s["stood"][dk.kind] = true
				# On the way there they are on the stairs, or under the ground in the tunnel.
				var wy := Deck.way_of(g._goal_building)
				if wy != null:
					var mid := wy.at(wy.length * 0.5)
					if g.draw_pos.distance_to(mid) < 0.3 and absf(mid.y - map.ground_y(mid.x, mid.z)) > 2.0:
						s["stood"][dk.kind + (" back" if s["stood"].has(dk.kind) else " way")] = true
					if g._wait < 0.4 and g.draw_pos.distance_to(wy.at(0.0)) < 0.6:
						s["stood"][dk.kind + " foot"] = true
			for key: String in s["gain"]:
				if g.thoughts.has("dome" if key.begins_with("Down") else "tower") and float(s["gain"][key][1]) < 0.0 and key == ("Down in the viewing dome" if g.thoughts.has("dome") else "Up the viewing tower"):
					s["gain"][key][1] = g.excitement
		var done := 0
		for key: String in s["gain"]:
			if float(s["gain"][key][1]) >= 0.0:
				done += 1
		if done == 2 or _view_t > 400.0:
			var ok: bool = s["built"] and s["linked"] and done == 2
			var notes: Array[String] = []
			var stood := true
			for key: String in ["tower", "dome", "tower way", "dome way", "tower back", "dome back", "tower foot", "dome foot"]:
				stood = stood and s["stood"].has(key)
			notes.append("guests seen (deck, way there, way back, back at the foot): tower %s %s %s %s, dome %s %s %s %s" % [s["stood"].has("tower"), s["stood"].has("tower way"), s["stood"].has("tower back"), s["stood"].has("tower foot"), s["stood"].has("dome"), s["stood"].has("dome way"), s["stood"].has("dome back"), s["stood"].has("dome foot")])
			var walked := _deck_walk_check(s["tower"], s["door"], notes)
			ok = ok and stood and walked
			for key: String in s["gain"]:
				var pair: Array = s["gain"][key]
				notes.append("%s: excitement %.2f -> %.2f" % [key, pair[0], pair[1]])
				ok = ok and float(pair[1]) > float(pair[0]) + 0.05
			print("VIEWTEST %s (built %s, entrance linked %s; %s)" % ["PASS" if ok else "FAIL", s["built"], s["linked"], "; ".join(notes)])
			Game.test_state = {}
			get_tree().quit()


## --decks[=tower|dome|platform][,first] (with --demo): a Viewing Tower by the
## main path and a Viewing Dome in the herbivore pen, guests kept up on both and
## on a platform, to look at. With a name the owner is walking that deck.
func _decks_show() -> void:
	var cx := Game.map_cells / 2
	if _frame == 3:
		Game.research.unlock_all()
		var tower := _buy_building("viewing_tower", Vector2i(cx + 1, 24), true, false, 16)
		var door := BuildTool.spawn_building("dome_entrance", _free_spot("dome_entrance", Vector2i(cx - 1, 20), true))
		var dome := BuildTool.spawn_building("viewing_dome", _free_spot("viewing_dome", Vector2i(cx - 10, 22), false))
		var platform: Building = null
		for b in Game.buildings:
			if b.type == "viewing_platform" and platform == null:
				platform = b
		Game.test_state = {"tower": tower, "dome": door, "platform": platform}
		for b: Building in [tower, door, platform]:
			var access := map.access_cells(b, "visitor")
			for i in (3 if b == platform else 9):
				var g := Visitor.new()
				g.setup(access[0], Game.next_visitor_number())
				Game.entities.add_child(g)
				Game.visitors.append(g)
				_view_guests.append(g)
				if b == platform:
					g.state = Visitor.S.PAUSE
					g._platform = b
				else:
					g.state = Visitor.S.WALK
					g._go_to(b)
		print("DECKS tower at cell %s, dome at cell %s, its entrance %s, platform %s" % [tower.origin + Vector2i.ONE, dome.origin + Vector2i.ONE, door.origin, platform.origin])
	elif _frame > 3:
		for g in _view_guests:
			if is_instance_valid(g) and (g.state == Visitor.S.USE or g._platform != null):
				g._wait = maxf(g._wait, 30.0)
		var parts := String(_args["decks"]).split(",")
		if _frame == 10 and Game.test_state.has(parts[0]):
			rig.cycle_mode()
			if parts.has("first"):
				rig.cycle_mode()
			var pl := Game.player
			# `at=F`: walked in that far along the stairs or tunnel; else straight onto the deck.
			var along := -1.0
			for part in parts:
				if part.begins_with("at="):
					along = float(part.substr(3))
			var bw: Building = Game.test_state[parts[0]]
			var way := Deck.way_of(bw)
			if along >= 0.0 and way != null:
				pl.position = way.at(0.0)
				pl.position.y = map.ground_y(pl.position.x, pl.position.z)
				var s := 0.0
				while s < way.length * along:
					s = minf(s + 0.3, way.length * along)
					Player.walk_test(pl, way.at(s))
				rig._want_yaw = rig.yaw
				rig._walk_pitch = 0.25 if rig.mode == "third" else -0.1
			else:
				pl.walk_deck(bw)
				rig.face_direction(Vector3(sin(pl.heading), 0, cos(pl.heading)), 0.25 if rig.mode == "third" else -0.1)
			if _args.has("turn"):
				rig.yaw += float(_args["turn"])


## The owner on each kind of deck: up at E, walks it to the rails and no
## further, and comes back down at the stairs to where he stood.
func _deck_walk_check(tower: Building, door: Building, notes: Array[String]) -> bool:
	var pl := Game.player
	var ok := true
	var platform: Building = null
	for b in Game.buildings:
		if b.type == "viewing_platform":
			platform = b
	if rig.mode == "orbit":
		rig.cycle_mode()
	for b: Building in [tower, door, platform]:
		var deck := Deck.of(b)
		var good := deck != null
		for i in (deck.spots.size() if good else 0):
			good = good and deck.can_stand(deck.spot(i))
		if good:
			var access := map.access_cells(b, "visitor")
			pl.cancel_busy()
			if pl.busy == "deck":
				pl.leave_deck()
			pl.position = map.cell_center(access[0])
			pl.position.y = map.ground_y(pl.position.x, pl.position.z)
			var from := pl.position
			# He just walks in: up the stairs, or down and along the tunnel,
			# from point to point of the way, on the floors (Walkway).
			var way := Deck.way_of(b)
			var pts := way.pts if way != null else PackedVector3Array()
			var where := ""
			var far := 0.0
			for i in pts.size():
				var r := Player.walk_test(pl, pts[i])
				far = maxf(far, absf(pl.position.y - from.y))
				if r != "":
					where = "to point %d of %d: %s" % [i, pts.size(), r]
					break
			good = good and way != null and where == "" and far > (1.5 if deck.kind == "platform" else 2.4)
			good = good and pl.busy == "deck" and pl.deck == deck and absf(pl.position.y - deck.floor_y()) < 0.01 and deck.can_stand(pl.position)
			# Every way as far as it goes: never off the floor.
			var reach := 0.0
			# (Over the head of the stairs he may go down them: he must still be
			# on its floors, never off a rail.)
			for k in 8:
				rig.yaw = k * PI / 4
				for step in 60:
					pl.move(Vector2(0, 1), 0.1)
				if pl.busy == "":
					# Down the stairs and out: on the open ground.
					good = good and map.building_at(map.world_to_cell(pl.position)) == null and absf(pl.position.y - map.ground_y(pl.position.x, pl.position.z)) < 0.01
					pl.walk_deck(b)
				else:
					good = good and pl.busy == "deck" and pl.walkway != null
				if pl.walkway != null and pl.walkway.is_deck(pl._piece):
					good = good and deck.can_stand(pl.position) and absf(pl.position.y - deck.floor_y()) < 0.01
					reach = maxf(reach, pl.position.distance_to(deck.world(deck.mid)))
				pl._on_floor()
			good = good and reach > (0.3 if deck.kind == "platform" else 1.8)
			# Back the way he came, and on out onto the ground.
			var back := ""
			for i in range(pts.size() - 1, -1, -1):
				var r := Player.walk_test(pl, pts[i])
				if r != "" and not (i == 0 and pl.busy == ""):
					back = "to point %d: %s" % [i, r]
					break
			var out := pts[0] + (pts[0] - pts[1 if pts.size() > 1 else 0]).normalized() * 1.5 if pts.size() > 1 else from
			Player.walk_test(pl, Vector3(out.x, pl.position.y, out.z))
			var good_up := good
			good = good and back == "" and pl.busy == "" and pl.deck == null and pl.walkway == null and map.building_at(map.world_to_cell(pl.position)) == null and absf(pl.position.y - map.ground_y(pl.position.x, pl.position.z)) < 0.01
			notes.append("owner on the %s %s (way %.1f m, reach %.1f m%s%s)" % [deck.kind, good, way.length if way != null else 0.0, reach, (", up: " + where) if where != "" else "", (", back: " + back) if back != "" else ""] + ("" if good or not good_up else " [out: busy %s, y %.2f / %.2f]" % [pl.busy, pl.position.y, map.ground_y(pl.position.x, pl.position.z)]))
		else:
			notes.append("no deck for %s" % (b.type if b != null else "a missing building"))
		ok = ok and good
	return ok


## --busfit: a Bus Stop beside a path and a road near each depot (free),
## then each game day how many guests have ridden and how the stops are used.
func _bus_fit() -> void:
	if _frame == 30:
		var placed := 0
		var depots: Array[Building] = []
		for b in Game.buildings:
			if b.data.get("kind", "") == "bus_depot":
				depots.append(b)
		if _args["busfit"] == "watch":
			depots.clear()
		for b in depots:
			if b.data.get("kind", "") != "bus_depot":
				continue
			var size := Building.footprint("bus_stop", 0)
			var spot := ParkMap.first_in_rings(b.origin, 25, func(at: Vector2i) -> bool:
				return map.footprint_ok(at, size) and map.footprint_touches_path(at, size) and map.footprint_touches_road(at, size), 1)
			if spot != ParkMap.NO_CELL:
				BuildTool.spawn_building("bus_stop", spot)
				placed += 1
				print("BUSFIT stop by the depot at (%d, %d): (%d, %d)" % [b.origin.x, b.origin.y, spot.x, spot.y])
			else:
				print("BUSFIT no spot touching both a path and a road within 25 tiles of the depot at (%d, %d)" % [b.origin.x, b.origin.y])
		Game.staff._update_buses()
		print("BUSFIT placed %d stops, route %d stops, buses %d" % [placed, Game.staff.bus_route.size(), Game.staff.vehicles.filter(func(v: Vehicle) -> bool: return v.kind == "bus").size()])
		_view_t = 0.0
	elif _frame > 30:
		_view_t += Game.sim_dt(get_process_delta_time())
		if _view_t >= 120.0:
			_view_t = 0.0
			var rode := 0
			var gave_up := 0
			var riding := 0
			var waiting := 0
			for v in Game.visitors:
				if v.thoughts.has("bus"):
					rode += 1
				if v.thoughts.has("bus_slow"):
					gave_up += 1
				if not v._bus.is_empty():
					if v.state == Visitor.S.WAIT_BUS:
						waiting += 1
					elif v.hidden:
						riding += 1
			var statuses: Array[String] = []
			for v in Game.staff.vehicles:
				if v.kind == "bus":
					statuses.append(v.status)
			print("BUSFIT day %d %s: %d guests in the park have ridden, %d gave up waiting, %d riding, %d waiting; buses: %s" % [Game.day, hud._clock.text.get_slice(" ", 3), rode, gave_up, riding, waiting, ", ".join(statuses)])


## --fenceinspect (with --demo): divides the predator pen with a fence, then
## checks what the inspector knows about its sections, that each half is an
## exhibit with the divider in both fences, that upgrading one half charges
## for its sections and the other half then only for what is left, and that
## a click on a fence picks it.
func _fence_inspect_test() -> void:
	var cx := Game.map_cells / 2
	var notes: Array[String] = []
	var ok := true
	var outer := Vector3i(cx + 4, 18, 0)
	map.ensure_regions()
	var before := FencePart.new(outer).exhibits().size()
	notes.append("pen exhibits before %d" % before)
	ok = ok and before == 1
	var divider := map.fence_line_edges(Vector2i(cx + 10, 18), Vector2i(cx + 10, 38))
	map.add_fences(divider)
	map.ensure_regions()
	var mid := FencePart.new(divider[divider.size() / 2])
	var halves := mid.exhibits()
	notes.append("divider borders %d exhibits" % halves.size())
	ok = ok and halves.size() == 2
	if halves.size() != 2:
		print("FENCEINSPECT FAIL (%s)" % ", ".join(notes))
		get_tree().quit()
		return
	var west := halves[0]
	var east := halves[1]
	var fw := map.region_fence(west)
	var fe := map.region_fence(east)
	var shared := 0
	for e in fw:
		if fe.has(e):
			shared += 1
	notes.append("west fence %d, east %d, shared %d of %d divider sections" % [fw.size(), fe.size(), shared, divider.size()])
	ok = ok and shared == divider.size()
	# Upgrade the west half, then the east.
	Game.money = 1000000
	var sw := FencePart.survey(fw)
	var se_before := FencePart.survey(fe)
	var m0 := Game.money
	FencePart.upgrade(sw["to_upgrade"])
	var paid_w := m0 - Game.money
	var se := FencePart.survey(fe)
	notes.append("west paid $%d for %d; east then %d to upgrade ($%d), was %d" % [paid_w, (sw["to_upgrade"] as Array).size(), (se["to_upgrade"] as Array).size(), se["cost"], (se_before["to_upgrade"] as Array).size()])
	ok = ok and paid_w == (sw["to_upgrade"] as Array).size() * BuildTool.upgrade_cost()
	ok = ok and (se["to_upgrade"] as Array).size() == (se_before["to_upgrade"] as Array).size() - shared
	var m1 := Game.money
	FencePart.upgrade(se["to_upgrade"])
	ok = ok and m1 - Game.money == int(se["cost"]) and (FencePart.survey(fe)["to_upgrade"] as Array).is_empty()
	ok = ok and not map.is_region_weak(west) and not map.is_region_weak(east)
	# A spur inside the east half closes nothing off.
	var spur := map.fence_line_edges(Vector2i(cx + 14, 28), Vector2i(cx + 14, 32))
	map.add_fences(spur)
	map.ensure_regions()
	var sp := FencePart.new(spur[1])
	var spur_open: bool = sp.sides()[0] == sp.sides()[1] and sp.exhibits().is_empty()
	notes.append("spur incomplete %s, its line %d sections" % [spur_open, sp.run().size()])
	ok = ok and spur_open and sp.run().size() == spur.size()
	# The whole line of the outer fence knows about the divider joined to it.
	var line := FencePart.new(outer).run().size()
	notes.append("outer line %d sections" % line)
	ok = ok and line >= fw.size() + fe.size() - shared
	# Damage shows up.
	map.damage_fence(outer, 100.0)
	var dmg := int(FencePart.survey(map.region_fence(west if fw.has(outer) else east))["damaged"])
	notes.append("damaged %d" % dmg)
	ok = ok and dmg == 1
	# A click picks the section.
	var at := map.edge_midpoint(outer) + Vector3(0, 1.5, 0)
	var eye := at + Vector3(3, 12, 14)
	var hit: Array = BuildTool.pick_fence(eye, (at - eye).normalized(), eye.distance_to(at) + 2.0)
	var picked: bool = not hit.is_empty() and hit[0] == outer
	notes.append("click picks it %s" % picked)
	ok = ok and picked
	# The inspector for the divider.
	Game.select(mid)
	hud._update_info()
	var texts: Array[String] = []
	for c in hud._info_body.get_children():
		if c is Label:
			texts.append((c as Label).text)
		elif c is Button:
			texts.append("[%s]" % (c as Button).text)
	notes.append("inspector: %s | %s" % [hud._info_title.text, " / ".join(texts)])
	print("FENCEINSPECT %s (%s)" % ["PASS" if ok else "FAIL", "; ".join(notes)])
	get_tree().quit()


## --interior=TYPE[,first][,X,Z[,YAW]] (with --demo): puts the owner inside a
## building of that type (built beside the landing if the park has none), at
## X, Z meters from the middle of the room, looking along YAW: for pictures.
func _show_interior(what: String) -> void:
	var parts := what.split(",")
	var b: Building = null
	for o in Game.buildings:
		if o.type == parts[0]:
			b = o
	if b == null:
		b = BuildTool.spawn_building(parts[0], _dry_spot(6, 16, 4, 12, 1.5))
	rig.cycle_mode()
	var k := 1
	if parts.size() > k and parts[k] == "first":
		rig.cycle_mode()
		k += 1
	Game.player.enter(b)
	if parts.size() > k + 1:
		Game.player.position = Game.player.inside.position + Vector3(float(parts[k]), 0, float(parts[k + 1]))
	if parts.size() > k + 2:
		rig.yaw = float(parts[k + 2])
		Game.player.heading = rig.yaw + PI
	print("INTERIOR %s: %s" % [b.type, Game.player.reply])
	# --desk (with --interior=park_hq): at the owner's computer, its window open.
	if _args.has("desk"):
		Game.player.use_desk()
	# --talk[=I,J...]: in conversation with whoever is at the desk, having asked those choices.
	if _args.has("talk") and not Game.player.inside.staff.is_empty():
		var pl := Game.player
		var e := pl.inside.staff[0]
		var out := Vector3(sin(e.rotation.y), 0, cos(e.rotation.y))
		if parts.size() <= k + 1:
			pl.position = pl.inside.position + e.position + out * 1.9
			rig.yaw = atan2(out.x, out.z)
			pl.heading = rig.yaw + PI
		pl._use_indoors({"do": "talk", "obj": e})
		for pick in String(_args["talk"]).split(",", false):
			pl.choose(int(pick))


## --interiortest (with --buildings): every building type has a room, an open
## counter or is known to have no inside; in each room the owner comes in at
## the door, can walk about without leaving it or passing through furniture,
## finds someone to talk to who answers by name, the same person next visit,
## and goes out again by the door to where he came in.
func _interior_test() -> void:
	const OPEN_AIR: Array[String] = ["picnic_area", "garden", "grand_garden", "flower_garden", "topiary", "statue", "fossil_display", "egg_sculpture", "gazebo", "dig_pit", "playground", "viewing_platform", "viewing_tower", "viewing_dome",
			"dome_entrance", "shelter", "bus_stop", "herbivore_feeder", "carnivore_feeder", "camp_tower",
			"tour_station", "helipad", "balloon_field", "billboard",
			"ruin_lab", "ruin_bunkhouse", "ruin_relay", "ruin_tank", "ruin_truck", "ruin_shed", "ruin_garage"]
	var pl := Game.player
	var bad: PackedStringArray = []
	rig.cycle_mode()
	var rooms := 0
	for b: Building in Game.buildings.duplicate():
		var t: String = b.type
		if Interior.COUNTERS.has(t):
			var name1 := Interior.staff_name(b)
			var front := map.access_cells(b, "visitor")
			pl.position = map.cell_center(front[0]) if not front.is_empty() else b.center() + Vector3(0, 0, b.size.y * Game.CELL * 0.5 + 1.0)
			var sold := b.customers
			pl.interact()
			if b.customers != sold + 1 or not pl.reply.begins_with(name1) or Speech.text("desk_" + Interior.staff_key(b)) == "":
				bad.append("%s: no service over the counter (%s)" % [t, pl.reply])
			print("INTERIOR %-16s counter  %s" % [t, pl.reply])
			if not Interior.has_room(b):
				continue
		if not Interior.has_room(b):
			if t not in OPEN_AIR:
				bad.append("%s has no room, no counter and is not listed as open-air" % t)
			continue
		rooms += 1
		var front := map.access_cells(b, "visitor")
		var from := map.cell_center(front[0]) if not front.is_empty() else b.center() + Vector3(0, 0, b.size.y * Game.CELL * 0.5 + 1.0)
		pl.position = from
		var prompt := Keys.short("use") + ": " + pl._building_action(b)
		if t == "food_stand":
			pl.take_wheel()
		else:
			pl._use(b)
		if pl.busy != "inside" or pl.inside == null or not Game.indoors:
			bad.append("%s: E at the door did not go in (%s)" % [t, prompt])
			continue
		var room := pl.inside
		if not (prompt.contains("go into") or prompt.contains("go inside")):
			bad.append("%s: prompt was '%s'" % [t, prompt])
		if not room.can_stand(pl.position):
			bad.append("%s: came in where nobody can stand" % t)
		if room.staff.is_empty() != (room.key in Interior.UNSTAFFED):
			bad.append("%s: %s" % [t, "nobody works here" if room.staff.is_empty() else "somebody works here"])
			pl.leave_building()
			continue
		# Walk about for a while: never out of the room or into the furniture.
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(t)
		var covered := {}
		for k in 1500:
			if k % 30 == 0:
				rig.yaw = rng.randf() * TAU
			pl.move(Vector2(0, 1), 0.06)
			if not room.can_stand(pl.position):
				bad.append("%s: walked to where nobody can stand" % t)
				break
			covered[Vector2i(floori(pl.position.x - room.position.x), floori(pl.position.z - room.position.z))] = true
		if covered.size() < 6:
			bad.append("%s: could hardly move (%d square meters)" % [t, covered.size()])
		# The camera stays indoors.
		var head := pl.position + Vector3(0, 1.5, 0)
		for k in 8:
			var back := Vector3(sin(k * 0.8), 0.25, cos(k * 0.8)).normalized()
			var q := head + back * room.camera_reach(head, back, 4.0) - room.position
			if absf(q.x) > room.half.x or absf(q.z) > room.half.y or q.y > room.height or q.y < 0.0:
				bad.append("%s: the camera leaves the room" % t)
				break
		# Everyone who works here can be reached and answers.
		var said := ""
		for e in room.staff:
			var found := false
			for k in 48:
				var q := e.global_position + Vector3(sin(k * TAU / 16), 0, cos(k * TAU / 16)) * (1.2 + 0.5 * (k / 16))
				if found or not room.can_stand(q):
					continue
				pl.position = q
				pl.heading = atan2(e.global_position.x - q.x, e.global_position.z - q.z)
				found = pl.target().get("obj") == e
			if not found:
				bad.append("%s: cannot get a word with %s" % [t, e.display_name])
				continue
			pl.reply = ""
			pl.interact()
			if not pl.reply.begins_with(e.display_name) or pl.reply.length() < e.display_name.length() + 12:
				bad.append("%s: %s said '%s'" % [t, e.display_name, pl.reply])
			if e == room.staff[0]:
				said = pl.reply
				if Speech.text("desk_" + room.key) == "":
					bad.append("%s: no spoken line desk_%s" % [t, room.key])
		var who := room.staff[0].display_name if not room.staff.is_empty() else ""
		var uses := room.uses.size()
		# Out by the door.
		pl.position = room.position + Vector3(0, 0, room.half.y - 0.6)
		var out := pl.target()
		if String(out.get("do", "")) != "leave":
			bad.append("%s: no way out at the door (%s)" % [t, out.get("prompt", "")])
			pl.leave_building()
		else:
			pl.interact()
		if pl.busy != "" or pl.inside != null or Game.indoors or pl.position.distance_to(from) > 4.0 or map.building_at(map.world_to_cell(pl.position)) != null:
			bad.append("%s: did not come out where he went in" % t)
		# The same person next time.
		pl.position = from
		if t == "food_stand":
			pl.take_wheel()
		else:
			pl._use(b)
		if pl.inside == null or (who != "" and (pl.inside.staff.is_empty() or pl.inside.staff[0].display_name != who)):
			bad.append("%s: someone else works here on the second visit" % t)
		if pl.inside != null:
			pl.leave_building()
		print("INTERIOR %-16s %-10s staff %d  uses %d  %s" % [t, room.key, room.staff.size(), uses, said])
	# Leaving walk mode from indoors puts him back outside.
	for b in Game.buildings:
		if b.type == "souvenir_shop":
			pl.enter(b)
	rig.cycle_mode()
	rig.cycle_mode()
	if pl.busy != "" or Game.indoors or rig.mode != "orbit":
		bad.append("leaving walk mode indoors left him inside")
	if rooms < Interior.ROOMS.size():
		bad.append("only %d of %d room types were built: run with --buildings" % [rooms, Interior.ROOMS.size()])
	for line in bad:
		print("INTERIORTEST problem: ", line)
	print("INTERIORTEST %s (%d rooms)" % ["PASS" if bad.is_empty() else "FAIL", rooms])
	get_tree().quit()


## --officetest (with --demo): the owner's office in the Park Headquarters
## (Interior._room_hq): the room has its furniture, every thing to use there can
## be reached and offers itself, the computer seats him with the mouse free and
## opens the office window, its buttons open the park's windows with a way back,
## and walking off gets him up and closes it.
func _office_test() -> void:
	var pl := Game.player
	var bad: PackedStringArray = []
	var b: Building = null
	for o in Game.buildings:
		if o.type == "park_hq":
			b = o
	if b == null:
		b = BuildTool.spawn_building("park_hq", _dry_spot(6, 16, 4, 12, 1.5))
	rig.cycle_mode()
	pl.enter(b)
	var room := pl.inside
	if room == null:
		print("OFFICETEST FAIL: could not go in")
		get_tree().quit()
		return
	var models := 0
	for c in room.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is ArrayMesh and c != room.get_child(0):
			models += 1
	if models < 15:
		bad.append("only %d furniture models in the room" % models)
	for want: String in ["computer", "window:journal", "window:awards", "window:manager", "rest", "leave"]:
		var use := {}
		for u: Dictionary in room.uses:
			if u["do"] == want:
				use = u
		if use.is_empty():
			bad.append("nothing to %s" % want)
			continue
		var found := false
		for k in 64:
			var a := k * TAU / 16.0
			var q: Vector3 = room.position + use["at"] + Vector3(sin(a), 0, cos(a)) * (0.15 * (1 + k / 16))
			if found or not room.can_stand(q):
				continue
			pl.position = q
			for h in 8:
				pl.heading = h * TAU / 8.0
				if String(pl.target().get("do", "")) == want:
					found = true
					break
		if not found:
			bad.append("cannot reach '%s'" % use["prompt"])
	pl._use_indoors({"do": "computer"})
	if not pl.at_desk or not room.can_stand(pl.position):
		bad.append("the computer did not seat him at the desk")
	hud._update_desk()
	if hud._window_kind != "office" or not rig.cursor_free():
		bad.append("the computer opened '%s' (mouse free: %s)" % [hud._window_kind, rig.cursor_free()])
	hud._from_office = true
	hud.open_window("finances")
	hud._update_desk()
	var back := false
	for c in hud._window_body.get_children():
		if c is Button and (c as Button).text == "Back to the computer":
			back = true
	if hud._window_kind != "finances" or not back or not pl.at_desk:
		bad.append("the office's buttons do not open a window with a way back")
	pl.at_desk = false
	hud._update_desk()
	if hud._window_kind != "finances":
		bad.append("getting up closed a window opened from the office")
	hud.open_window("office")
	hud._update_desk()
	if hud._window_kind == "office":
		bad.append("the office window stays open after he gets up")
	pl._use_indoors({"do": "window:journal"})
	hud._update_desk()
	if hud._window_kind != "journal":
		bad.append("the journal on the desk did not open the Journal")
	hud._toggle_window(hud._window_kind)
	hud._update_desk()
	if pl.at_desk:
		bad.append("closing the window did not get him up")
	pl.leave_building()
	for line in bad:
		print("OFFICETEST problem: ", line)
	print("OFFICETEST %s (%d models, %d things to use)" % ["PASS" if bad.is_empty() else "FAIL", models, room.uses.size()])
	get_tree().quit()


## --walktest (with --demo): Tab into walk mode, walk, bump into a building
## and the water, buy a drink, talk to a guest, ride the safari tour, then
## first person and third with V, and Tab back to the strategy view.
func _walk_test() -> void:
	if _frame == 1 and DisplayServer.get_name() == "headless":
		# At the headless default of 64 x 64, HUD buttons cover the ground.
		get_window().size = Vector2i(1600, 900)
	var pl := Game.player
	var s := Game.test_state
	if _frame == 20:
		rig.cycle_mode()
		var c := map.world_to_cell(pl.position)
		s["mode"] = rig.mode
		s["on_path"] = map.is_visitor_cell(c)
		# Holding Alt frees the pointer and the view stops following the mouse.
		var mm := InputEventMouseMotion.new()
		mm.relative = Vector2(40, 0)
		var yaw0 := rig.yaw
		rig.force_free = true
		rig._walk_process()
		var loose := Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
		rig._walk_input(mm)
		var still := is_equal_approx(rig.yaw, yaw0)
		rig.force_free = false
		rig._walk_process()
		print("WALKCURSOR free %s, view still %s, held again %s" % [loose, still, Input.mouse_mode == Input.MOUSE_MODE_CAPTURED])
		s["cursor"] = loose and still and not rig.cursor_free()
		# Walk: try each way for a second and keep the furthest.
		var best := 0.0
		for dir: Vector2 in [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)]:
			var from := pl.position
			for k in 60:
				pl.move(dir, Player.WALK_SPEED / 60.0)
			best = maxf(best, from.distance_to(pl.position))
			pl.position = from
		s["walked"] = best
		# On foot in a park the ground counts too: trees are solid, slopes slow him.
		s["rough"] = pl._rough_going() and Player.slope_share(0.6) < 0.8
		# Blocked by buildings; open water can be walked into.
		var bld: Building = null
		for b in Game.buildings:
			if b.type == "drinks_stand":
				bld = b
		var inside := map.cell_center(bld.origin)
		var beside := inside + Vector3(-Game.CELL, 0, 0)
		s["blocked_building"] = not pl.can_move(beside, inside) or map.building_at(map.world_to_cell(beside)) != null
		var wet := ParkMap.NO_CELL
		for z in range(map.n):
			for x in range(1, map.n):
				if wet == ParkMap.NO_CELL and map.is_water(Vector2i(x, z)) and not map.is_water(Vector2i(x - 1, z)) and not map.is_bridge(Vector2i(x, z)):
					wet = Vector2i(x, z)
		# Water is no wall: the owner wades in and swims.
		s["blocked_water"] = wet != ParkMap.NO_CELL and pl.can_move(map.cell_center(wet - Vector2i(1, 0)), map.cell_center(wet))
		# A drink at the stand.
		var front := map.access_cells(bld, "visitor")
		pl.position = map.cell_center(front[0])
		pl.heading = (bld.center() - pl.position).signed_angle_to(Vector3.BACK, Vector3.DOWN)
		pl.thirst = 0.8
		var sold := bld.customers
		var t := pl.target()
		s["drink_prompt"] = String(t.get("prompt", ""))
		pl.interact()
		s["drank"] = pl.thirst == 0.0 and bld.customers == sold + 1
		# A guest right in front of them.
		var g := Visitor.new()
		g.setup(front[0], Game.next_visitor_number())
		Game.entities.add_child(g)
		Game.visitors.append(g)
		g.position = pl.position + Vector3(sin(pl.heading), 0, cos(pl.heading)) * 1.2
		g.hunger = 0.9
		pl.interact()
		s["talk"] = pl.reply
		s["selected"] = Game.selected == g
		# On to the safari tour.
		for b in Game.buildings:
			if b.data.get("kind", "") == "tour":
				pl.position = map.cell_center(map.access_cells(b, "visitor")[0])
				pl.heading = (b.center() - pl.position).signed_angle_to(Vector3.BACK, Vector3.DOWN)
				s["tour_prompt"] = String(pl.target().get("prompt", ""))
				s["station"] = b
		s["t"] = 0.0
		s["rode"] = false
		Game.speed = 4.0
	elif _frame > 20 and s.has("station"):
		s["t"] = float(s["t"]) + Game.sim_dt(get_process_delta_time())
		if pl.busy == "" and not s["rode"] and float(s["t"]) > 0.5:
			pl.interact()   # the jeep may be out: keep asking
		if pl.busy == "ride":
			s["rode"] = true
			s["max_dist"] = maxf(float(s.get("max_dist", 0.0)), pl.position.distance_to((s["station"] as Building).center()))
		var back := bool(s["rode"]) and pl.busy == ""
		if back or float(s["t"]) > 400.0:
			var feet: float = absf(pl.position.y - map.ground_y(pl.position.x, pl.position.z))
			# V switches the view and stays in walk mode. Tab leaves, and comes back to the view used last.
			var kept: String = Settings.walk_view
			rig.toggle_view()
			var first: bool = rig.mode == "first" and is_equal_approx(rig.camera.near, 0.1) and rig.camera.position.distance_to(pl.eye()) < 0.01
			rig.toggle_view()
			var third: bool = rig.mode == "third" and rig.walking()
			rig.toggle_view()
			rig.toggle_walk()
			var orbit: bool = rig.mode == "orbit" and build_tool.is_processing()
			rig.toggle_view()   # nothing in the strategy view
			orbit = orbit and rig.mode == "orbit"
			rig.toggle_walk()
			var again: bool = rig.mode == "first"
			rig.toggle_view()
			rig.toggle_walk()
			rig.toggle_walk()
			again = again and rig.mode == "third"
			rig.toggle_walk()
			Settings.set_value("walk_view", kept)
			print("WALKVIEW V to first %s, V back to third %s, Tab out %s, Tab in again in the view last used %s" % [first, third, orbit, again])
			first = first and third and again and _walk_pick_test()
			var ok: bool = s["cursor"] and s["mode"] == "third" and s["on_path"] and float(s["walked"]) > 1.5 and s["rough"] and s["blocked_building"] and s["blocked_water"] \
				and s["drank"] and String(s["talk"]) != "" and s["selected"] and back and float(s.get("max_dist", 0.0)) > 10.0 and first and orbit and feet < 0.05
			print("WALKTEST %s (on path %s, walked %.1f m in 1 s, blocked by building %s, may enter water %s; \"%s\" -> drank %s; talk: %s; \"%s\" -> rode %s, back %s after %.0f s, went %.0f m out; feet %.2f m off the ground; first person %s, back to strategy view %s)" % [
				"PASS" if ok else "FAIL", s["on_path"], s["walked"], s["blocked_building"], s["blocked_water"], s["drink_prompt"], s["drank"],
				s["talk"], s["tour_prompt"], s["rode"], back, s["t"], s.get("max_dist", 0.0), feet, first, orbit])
			Game.test_state = {}
			get_tree().quit()


## --walktest, picking where the walk starts (Matt, 2026-12-13): Tab picks the
## build tool's "walk" tool, a click on open ground starts him right there
## facing the view's way, a click on deep water does nothing, a click on a
## building starts him beside it, Tab twice starts him in the middle of the
## view as before, and Esc lets it be. Starts and ends in the strategy view.
func _walk_pick_test() -> bool:
	var pl := Game.player
	var t := build_tool
	var viewport := get_viewport()
	var walk_key: int = Keys.keys("walk_mode")[0]
	var key := func(code: int) -> void:
		for down: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = code
			ev.pressed = down
			viewport.push_input(ev)
	# Open ground with open ground all round, near the view.
	var open := ParkMap.NO_CELL
	var mid := map.world_to_cell(rig.target)
	for r in range(2, 60):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := mid + Vector2i(dx, dz)
				if open != ParkMap.NO_CELL or maxi(absi(dx), absi(dz)) != r:
					continue
				var clear := true
				for oz in range(-1, 2):
					for ox in range(-1, 2):
						var o := c + Vector2i(ox, oz)
						clear = clear and map.is_walkable(o) and not map.is_visitor_cell(o) and map.region_of(o) == map.region_of(c)
				if clear and map.is_region_public(map.region_of(c)):
					open = c
	# Lake water with water all round, further than a picked spot moves.
	var deep := ParkMap.NO_CELL
	for z in range(4, map.n - 4):
		for x in range(4, map.n - 4):
			if deep != ParkMap.NO_CELL:
				break
			var all_wet := true
			for oz in range(-Player.START_SNAP - 1, Player.START_SNAP + 2):
				for ox in range(-Player.START_SNAP - 1, Player.START_SNAP + 2):
					all_wet = all_wet and map.is_water(Vector2i(x + ox, z + oz)) and not map.is_bridge(Vector2i(x + ox, z + oz))
			if all_wet:
				deep = Vector2i(x, z)
	var stand: Building = null
	for b in Game.buildings:
		if b.type == "drinks_stand":
			stand = b
	if open == ParkMap.NO_CELL or deep == ParkMap.NO_CELL or stand == null:
		print("WALKPICK FAIL no open ground (%s), lake (%s) or drinks stand" % [open, deep])
		return false
	# Tab: the tool, not the walk.
	key.call(walk_key)
	var picking := t.tool == "walk" and not rig.walking()
	# Deep water: he stays put, and the marker says why.
	t._hover_valid = true
	t._hover_point = map.cell_center(deep)
	var wet_hint := t._walk_preview(MeshBuilder.new())
	t._on_press(false)
	var refused := not rig.walking() and t.tool == "walk" and wet_hint == BuildTool.WALK_NO_SPOT
	# The press picks the spot even when the pointer moves past the camera's
	# drag threshold before release. Send both through the HUD and camera.
	var spot := map.cell_center(open) + Vector3(0.4, 0.0, -0.3)
	spot.y = map.ground_y(spot.x, spot.z)
	rig.target = spot
	rig._apply()
	var screen := rig.camera.unproject_position(spot)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	mb.position = screen
	mb.global_position = screen
	mb.pressed = true
	viewport.push_input(mb, true)
	var off := Vector2(pl.position.x - spot.x, pl.position.z - spot.z).length()
	var facing := absf(wrapf(pl.heading - (rig.yaw + PI), -PI, PI)) < 0.01
	var there := rig.walking() and off < 0.01 and facing and t.tool == "select"
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.relative = Vector2(9, 0)
	motion.position = screen + motion.relative
	motion.global_position = motion.position
	viewport.push_input(motion, true)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = motion.position
	release.global_position = motion.position
	viewport.push_input(release, true)
	there = there and rig.walking() and not rig._left_down and pl.position.distance_to(spot) < 0.01
	print("WALKPICK clicked (%.1f, %.1f), he stands %.2f m from it, facing the view %s" % [spot.x, spot.z, off, facing])
	key.call(walk_key)
	var back := not rig.walking()
	# On the drinks stand: beside it instead.
	key.call(walk_key)
	t._hover_valid = true
	t._hover_point = stand.center()
	t._on_press(false)
	var beside := rig.walking() and map.building_at(map.world_to_cell(pl.position)) == null \
			and pl.position.distance_to(stand.center()) < (Player.START_SNAP + 3) * Game.CELL
	key.call(walk_key)
	# Tab twice: the middle of the view, as before.
	rig.target = map.cell_center(open)
	key.call(walk_key)
	key.call(walk_key)
	var middle := rig.walking() and Vector2(pl.position.x - rig.target.x, pl.position.z - rig.target.z).length() < 13.0 * Game.CELL
	key.call(walk_key)
	# Tab, then Esc: no walk.
	key.call(walk_key)
	key.call(KEY_ESCAPE)
	var cancel := not rig.walking() and t.tool == "select"
	var ok := picking and refused and there and back and beside and middle and cancel
	print("WALKPICK %s (Tab picks %s, deep water refused %s, starts on the clicked spot %s, beside a building %s, Tab twice in the middle %s, Esc cancels %s)" % [
		"PASS" if ok else "FAIL", picking, refused, there, beside, middle, cancel])
	return ok


## --gates[=open] (with --demo, for pictures): a gate in the exhibit fence
## nearest the landing with open ground on both sides; `open` holds every
## gate open. Prints its cell and those of the road and track crossings.
var _gate_shown := Vector3i.ZERO


func _gates_show() -> void:
	for e in map.gate_edges():
		if not map.hand_gates.has(e):
			print("GATES crossing gate at edge %s (%s, %s), cell %s" % [e, "high" if map.edge_kind(e) == ParkMap.FENCE_HIGH else "basic",
				"track" if map.is_track(map.edge_cells(e)[0]) else "road", map.edge_cells(e)[0]])
	var best := Vector3i.ZERO
	var far := INF
	for e in map.all_fence_edges():
		var cs := map.edge_cells(e)
		var d := Vector2(cs[0] - LANDING).length()
		if d < far and map.can_place_gate(e) and map.is_drivable(cs[0]) and map.is_drivable(cs[1]) \
				and map.is_drivable(map.edge_cells(map.edge_along(e, 1))[0]) and map.is_drivable(map.edge_cells(map.edge_along(e, 1))[1]):
			far = d
			best = e
	if best == Vector3i.ZERO:
		print("GATES no room for a gate")
		return
	map.place_gate(best)
	_gate_shown = best
	print("GATES gate at edge %s, cell %s" % [best, map.edge_cells(best)[0]])


## Builds `type` beside `near` (touching a path if `path`), with a road cell
## laid against it. Free; for tests. Returns null if nothing fits. A Bus Depot
## is kept out of exhibits (the demo's predator pen is 8 cells from its gate's
## path): no vehicle drives over a fence, and a bus not through a gate.
func _place_with_road(type: String, near: Vector2i, path: bool) -> Building:
	var size := Building.footprint(type, 0)
	var open := type == "bus_depot"
	for radius in range(1, 17 if open else 7):
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				var o := near + Vector2i(dx, dz)
				if maxi(absi(dx), absi(dz)) != radius or not map.footprint_ok(o, size):
					continue
				if open and (map.is_exhibit(map.region_of(o)) or map.is_exhibit(map.region_of(o + size - Vector2i.ONE))):
					continue
				if path and not map.footprint_touches_path(o, size):
					continue
				# A road cell against the far side (not on the path), on this side of any fence.
				var road := ParkMap.NO_CELL
				for x in range(o.x - 1, o.x + size.x + 1):
					for z in range(o.y - 1, o.y + size.y + 1):
						var c := Vector2i(x, z)
						var inside := x >= o.x and x < o.x + size.x and z >= o.y and z < o.y + size.y
						var corner := (x == o.x - 1 or x == o.x + size.x) and (z == o.y - 1 or z == o.y + size.y)
						var beside := Vector2i(clampi(x, o.x, o.x + size.x - 1), clampi(z, o.y, o.y + size.y - 1))
						if not inside and not corner and road == ParkMap.NO_CELL and map.can_place_road(c) and map.path[map.idx_v(c)] == 0 and not map.has_fence(map.edge_between(c, beside)):
							road = c
				if road == ParkMap.NO_CELL:
					continue
				var b := BuildTool.spawn_building(type, o)
				map.add_roads([road] as Array[Vector2i])
				return b
	return null


## --bustest (with --demo): a path network 90 cells from the entrance, joined
## to it only by the park bus. It must count as reachable, a guest sent there
## must plan a bus trip, and must get there.
var _bus_guest: Visitor
var _bus_goal := ParkMap.NO_CELL
var _bus_t := 0.0


func _bus_test() -> void:
	if _frame == 20:
		Game.research.unlock_all()
		var ent := map.entrance_cell
		# A path cell on the demo's main path a little way in.
		var near := ent
		for k in range(4, 12):
			var c := ent + Vector2i(0, k)
			if map.is_visitor_cell(c):
				near = c
		var a := _place_with_road("bus_stop", near, true)
		var depot := _place_with_road("bus_depot", near + Vector2i(8, 2), false)
		# The far network: a straight path of 14 cells on open land.
		var far := ParkMap.NO_CELL
		for dz in range(0, 40, 2):
			for dx in range(-40, 41, 4):
				var o := Vector2i(ent.x + dx, ent.y + 90 + dz)
				var ok := true
				for k in 14:
					if not map.can_place_path(o + Vector2i(k, 0)) or not map.footprint_ok(o + Vector2i(k, 1), Vector2i(1, 2)):
						ok = false
						break
				if ok:
					far = o
					break
			if far != ParkMap.NO_CELL:
				break
		if far == ParkMap.NO_CELL or a == null or depot == null:
			print("BUSTEST FAIL (could not lay out the test: stop %s depot %s far %s)" % [a != null, depot != null, far])
			get_tree().quit()
			return
		map.add_paths(_line(far, far + Vector2i(13, 0)))
		var b := _place_with_road("bus_stop", far + Vector2i(2, 1), true)
		_bus_goal = far + Vector2i(12, 0)
		Game.test_state = {"stop_b": b != null}
		# Staff the test route immediately, independent of the half-second staffing tick.
		Game.staff.set_employed("bus_depot", 1)
	elif _frame == 30:
		var reach := map._visitor_reachable()
		Game.test_state["reachable"] = reach.has(map.idx_v(_bus_goal))
		Game.test_state["route"] = Game.staff.bus_route.size()
		_bus_guest = Visitor.new()
		_bus_guest.setup(map.entrance_cell, Game.next_visitor_number())
		Game.entities.add_child(_bus_guest)
		Game.visitors.append(_bus_guest)
		_bus_guest.hunger = 0.0
		_bus_guest.thirst = 0.0
		_bus_guest.bladder = 0.0
		_bus_guest.state = Visitor.S.WALK
		var planned := _bus_guest._route_to_cell(_bus_goal)
		Game.test_state["planned"] = planned and not _bus_guest._bus.is_empty()
		_bus_t = 0.0
		# A stop taken away under a guest waiting at it, and under one on his way
		# to it (Matt, 2026-12-09: an error every frame, and they never moved on).
		var kept := true
		for waiting: bool in [true, false]:
			var gone := Building.new()
			var w := Visitor.new()
			w.setup(map.entrance_cell, Game.next_visitor_number())
			Game.entities.add_child(w)
			Game.visitors.append(w)
			w._bus = {"from": gone, "to": gone, "goal": _bus_goal}
			w.state = Visitor.S.WAIT_BUS if waiting else Visitor.S.WALK
			w._wait = 50.0
			w._route.clear()
			gone.free()
			w._simulate(0.1)
			kept = kept and w._bus.is_empty() and w.state != Visitor.S.WAIT_BUS and w.bus_to() == null
		Game.test_state["gone"] = kept
	elif _frame > 30:
		_bus_t += Game.sim_dt(get_process_delta_time())
		var g := _bus_guest
		if is_instance_valid(g):
			# Nothing else on their mind (a thirsty guest rightly heads off for a drink).
			g.hunger = 0.0
			g.thirst = 0.0
			g.bladder = 0.0
			g.energy = 1.0
		var arrived := is_instance_valid(g) and not g.dead and map.world_to_cell(g.position).distance_to(_bus_goal) <= 2.0
		if is_instance_valid(g) and not g.dead and g.state == Visitor.S.RIDE and not g._bus.is_empty():
			Game.test_state["rode"] = true
		if arrived or _bus_t > 400.0:
			var s := Game.test_state
			var ok: bool = s.get("stop_b", false) and s["reachable"] and s["planned"] and s.get("rode", false) and arrived and s.get("gone", false)
			print("BUSTEST %s (stops on route %d, far network reachable %s, trip planned %s, rode %s, arrived %s after %.0f s, guests move on when their stop is removed %s)" % [
				"PASS" if ok else "FAIL", s["route"], s["reachable"], s["planned"], s.get("rode", false), arrived, _bus_t, s.get("gone", false)])
			Game.test_state = {}
			get_tree().quit()


## --roadtest (with --demo): a ranger's route from its station into the
## herbivore pen must keep to the demo's service road, and the jeeps park in
## their garage (on the road before the stations had one).
func _road_test() -> void:
	var cx := Game.map_cells / 2
	var t := Time.get_ticks_usec()
	var from := Vector2i(cx - 6, 16)
	var route := map.vehicle_route(from, Vector2i(cx - 12, 28))
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	var on := 0
	for p in route:
		if map.is_road(map.world_to_cell(p)):
			on += 1
	var parked := 0
	var rangers := 0
	for v in Game.staff.vehicles:
		if v.kind == "ranger":
			rangers += 1
			# In its garage (since 2026-12-13), or on the road if it had none.
			if v._berthed or map.is_road(v._park_cell()):
				parked += 1
	var share := float(on) / maxf(1.0, route.size())
	var ok := route.size() > 10 and share > 0.6 and parked == rangers and rangers > 0
	print("ROADTEST %s (route %d cells, %d%% on road, %.1f ms; %d of %d ranger jeeps park in their garage)" % ["PASS" if ok else "FAIL", route.size(), roundi(share * 100.0), ms, parked, rangers])
	get_tree().quit()


## --fencetest (with --demo): a grown Tyrannosaurus in the ordinary-fenced
## predator pen must break out when it tests the fence; once the pen is
## upgraded to high-security it must not find a fence to test, and an angry
## rampage must not get through either.
var _fence_rex: Dinosaur
var _fence_t := 0.0


func _fence_test() -> void:
	var cx := Game.map_cells / 2
	var pen := [Vector2i(cx + 2, 18), Vector2i(cx + 18, 38)]
	if _frame == 10:
		_fence_rex = BuildTool.spawn_dino("tyrannosaurus", Vector2i(cx + 16, 21), 1.0, 1.0)
		map.ensure_regions()
		var weak := _fence_rex.in_weak_pen()
		var started := _fence_rex._start_rampage(true)
		Game.test_state = {"weak": weak, "started": started}
		_fence_t = 0.0
	elif _frame > 10 and not Game.test_state.has("broke"):
		_fence_t += Game.sim_dt(get_process_delta_time())
		if not map.broken.is_empty():
			Game.test_state["broke"] = _fence_t
		elif _fence_t > 120.0:
			Game.test_state["broke"] = -1.0
		if Game.test_state.has("broke"):
			# Mend the pen, upgrade it all and put the animal back.
			for e: Vector3i in map.broken.keys():
				map.repair_fence(e)
			var edges: Array[Vector3i] = []
			for pair: Array in [[pen[0], Vector2i(pen[1].x, pen[0].y)], [Vector2i(pen[1].x, pen[0].y), pen[1]], [pen[1], Vector2i(pen[0].x, pen[1].y)], [Vector2i(pen[0].x, pen[1].y), pen[0]]]:
				edges.append_array(map.fence_line_edges(pair[0], pair[1]))
			map.upgrade_fences(edges)
			map.ensure_regions()
			_fence_rex.place_at(Vector2i(cx + 16, 21))
			_fence_rex.state = Dinosaur.State.IDLE
			Game.test_state["weak_after"] = _fence_rex.in_weak_pen()
			Game.test_state["test_after"] = _fence_rex._start_rampage(true)
			Game.test_state["rampage"] = _fence_rex._start_rampage(false)
			_fence_t = 0.0
	elif Game.test_state.has("broke") and not Game.test_state.has("held"):
		_fence_t += Game.sim_dt(get_process_delta_time())
		if not map.broken.is_empty():
			Game.test_state["held"] = false
		elif _fence_rex.state != Dinosaur.State.RAMPAGE and _fence_t > 5.0:
			Game.test_state["held"] = true
		if Game.test_state.has("held"):
			var s := Game.test_state
			var ok: bool = s["weak"] and s["started"] and float(s["broke"]) > 0.0 and not s["weak_after"] and not s["test_after"] and s["rampage"] and s["held"]
			print("FENCETEST %s (weak pen %s, test started %s, broke out after %.1f s; upgraded: weak %s, test %s, rampage started %s, held %s)" % [
				"PASS" if ok else "FAIL", s["weak"], s["started"], float(s["broke"]), s["weak_after"], s["test_after"], s["rampage"], s["held"]])
			Game.test_state = {}
			get_tree().quit()


## Places a building (free) at the nearest spot to `want`, within `radius`
## cells, where it fits and touches a path.
func _place_near(type: String, want: Vector2i, radius: int) -> Building:
	var size := Building.footprint(type, 0)
	var o := ParkMap.first_in_rings(want, radius, func(at: Vector2i) -> bool: return map.footprint_ok(at, size) and map.footprint_touches_path(at, size))
	if o != ParkMap.NO_CELL:
		return BuildTool.spawn_building(type, o)
	print("could not place ", type)
	return null


## Like `_place_near`, but at least three cells from any path, in the open
## land outside every exhibit.
func _place_off_path(type: String, want: Vector2i, radius: int) -> Building:
	var size := Building.footprint(type, 0)
	var o := ParkMap.first_in_rings(want, radius, func(at: Vector2i) -> bool:
		if not map.footprint_ok(at, size) or map.is_exhibit(map.region_of(at)):
			return false
		for z in range(at.y - 3, at.y + size.y + 3):
			for x in range(at.x - 3, at.x + size.x + 3):
				if map.in_bounds(Vector2i(x, z)) and map.path[map.idx(x, z)] == 1:
					return false
		return true)
	if o != ParkMap.NO_CELL:
		return BuildTool.spawn_building(type, o)
	print("could not place ", type)
	return null


## --slottest (with --demo): any number of named saves. Only saves the test
## makes itself are touched; the player's own are left alone.
func _slot_test() -> void:
	var fails: Array[String] = []
	var check := func(what: String, ok: bool) -> void:
		if not ok:
			fails.append(what)
	var before := SaveSystem.list().size()
	var was := SaveSystem.current
	SaveSystem.current = ""
	check.call("no save yet", SaveSystem.save_current() and SaveSystem.current != "")
	var first := SaveSystem.current
	var first_name := SaveSystem.name_of(first)
	var a := SaveSystem.save_new("Slot Test: Alpha!")
	var b := SaveSystem.save_new("Slot Test: Alpha!")
	check.call("two files", a != "" and b != "" and a != b and a != first)
	check.call("names kept apart", SaveSystem.name_of(a) == "Slot Test: Alpha!" and SaveSystem.name_of(b) == "Slot Test: Alpha! 2")
	check.call("listed", SaveSystem.list().size() == before + 3)
	check.call("current is the newest", SaveSystem.current == b)
	var h := SaveSystem.head(a)
	var whole := SaveSystem.read(a)
	check.call("head matches the save", not whole.is_empty() and h["summary"] == whole["summary"] and h["name"] == whole["name"] and h["ok"] and whole["slot"] == a)
	check.call("loads whole", whole.has("terrain") and whole.has("map") and not whole.has("head"))
	Game.money += 12345
	check.call("overwrite", SaveSystem.save(a) and SaveSystem.name_of(a) == "Slot Test: Alpha!" and int(SaveSystem.read(a)["game"]["money"]) == Game.money and SaveSystem.current == a)
	check.call("one-click saves over this park's save", SaveSystem.save_current() and SaveSystem.list().size() == before + 3)
	check.call("test saves hidden", SaveSystem.save("slottest") and SaveSystem.current == a and SaveSystem.list().all(func(x: Dictionary) -> bool: return x["slot"] != "slottest"))
	# A save from before heads (plain JSON) is still listed and loads.
	var old := SaveSystem.new_slot("slot test old")
	var plain: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SaveSystem.path(a)))
	plain.erase("head")
	plain.erase("name")
	var f := FileAccess.open(SaveSystem.path(old), FileAccess.WRITE)
	f.store_string(JSON.stringify(plain))
	f.close()
	check.call("old save listed", SaveSystem.head(old).get("summary", "") == plain["summary"] and not SaveSystem.read(old).is_empty())
	menu.open(0)
	menu.open_browser("save")
	var own := SaveSystem.list().filter(func(x: Dictionary) -> bool: return not SaveSystem.is_auto(String(x["slot"]))).size()
	check.call("window lists them", menu._browser_list.get_child_count() == own)
	menu.close()
	# The autosave: one file of its own, each written over the last through
	# a temporary file, never this park's own save, and loading it leads back
	# to the park's save. (The test uses a file of its own, so the player's
	# autosave is left alone.)
	var auto_was := SaveSystem.auto_slot
	SaveSystem.auto_slot = "autotest"
	SaveSystem.delete("autotest")
	SaveSystem.current = a
	var listed := SaveSystem.list().size()
	var a_text := FileAccess.get_file_as_string(SaveSystem.path(a))
	var auto_ms := Time.get_ticks_msec()
	check.call("autosave written", SaveSystem.autosave() and SaveSystem.exists("autotest"))
	auto_ms = Time.get_ticks_msec() - auto_ms
	check.call("autosave is not the park's save", SaveSystem.current == a)
	check.call("autosave leaves the park's save alone", FileAccess.get_file_as_string(SaveSystem.path(a)) == a_text)
	var day_was := Game.day
	Game.day += 1
	check.call("second autosave replaces the first", SaveSystem.autosave() and int(SaveSystem.read("autotest").get("game", {}).get("day", -1)) == Game.day)
	Game.day = day_was
	var files := 0
	var left := false
	for fname in DirAccess.get_files_at(SaveSystem.DIR):
		if fname.begins_with("autotest"):
			files += 1
		if fname.ends_with(".tmp"):
			left = true
	check.call("one autosave file, nothing left over", files == 1 and not left and SaveSystem.list().size() == listed)
	check.call("autosave named", String(SaveSystem.head("autotest").get("name", "")) == "Autosave: Slot Test: Alpha!")
	check.call("autosave knows its park", String(SaveSystem.read("autotest").get("park_slot", "")) == a)
	check.call("no save by hand may take the autosave's file", not SaveSystem.is_auto(SaveSystem.new_slot("autotest")) and not SaveSystem.is_auto(SaveSystem.new_slot("autosave")) and SaveSystem.is_auto("autosave"))
	check.call("never autosaves in a test", not SaveSystem.auto_wanted())
	# The first version's rotating autosaves are the player's: a test autosave leaves them.
	var made_old := not SaveSystem.exists("auto1")
	if made_old:
		DirAccess.copy_absolute(SaveSystem.path(a), SaveSystem.path("auto1"))
	SaveSystem.autosave()
	check.call("old autosaves left alone by the test", SaveSystem.exists("auto1"))
	if made_old:
		SaveSystem.delete("auto1")
	SaveSystem.delete("autotest")
	SaveSystem.auto_slot = auto_was
	# Another park's save of the same name is never this park's own (audit
	# 2026-12-11: a quick save of a park whose save was deleted and reused).
	var id_was := SaveSystem.park_id
	SaveSystem.park_id = "park-one"
	var cross := SaveSystem.save_new("Slot Test: Cross")
	SaveSystem.park_id = "park-two"
	SaveSystem.current = cross
	check.call("one-click save never writes over another park", SaveSystem.save_current() and SaveSystem.current != cross
		and String(SaveSystem.head(cross).get("park", "")) == "park-one")
	SaveSystem.delete(SaveSystem.current)
	SaveSystem.delete(cross)
	SaveSystem.park_id = id_was
	SaveSystem.current = a
	# A file with parts of the park missing is refused before anything is replaced.
	var full_text := SaveSystem.export_text(a)
	var cut_save: Dictionary = JSON.parse_string(full_text)
	cut_save.erase("head")
	cut_save.erase("terrain")
	check.call("an incomplete save is refused", SaveSystem.import_problem(JSON.stringify(cut_save)) != "" and SaveSystem.import_problem(full_text) == "")
	# Save files out and in again: a copy of its own, the same park, and
	# anything that is not a save refused.
	var count := SaveSystem.list().size()
	var sent := SaveSystem.export_text(a)
	menu.take_file(SaveSystem.export_name(a), sent)
	var got := ""
	for x: Dictionary in SaveSystem.list():
		if String(x["name"]) == "Slot Test: Alpha! 3":
			got = String(x["slot"])
	check.call("imported as a save of its own", got != "" and got != a and SaveSystem.list().size() == count + 1 and SaveSystem.export_text(a) == sent)
	check.call("imported park is the same", got != "" and int(SaveSystem.read(got)["game"]["money"]) == int(SaveSystem.read(a)["game"]["money"]) and SaveSystem.head(got)["summary"] == SaveSystem.head(a)["summary"])
	var got_old := SaveSystem.import_text(SaveSystem.export_text(old), "Slot Test Plain")
	check.call("a save with no head comes in under the file's name", got_old != "" and SaveSystem.name_of(got_old) == "Slot Test Plain" and not SaveSystem.read(got_old).is_empty())
	menu.take_file("notes.json", "{\"hello\": 1}")
	check.call("not a save: refused and said so", SaveSystem.list().size() == count + 2 and SaveSystem.import_problem("nonsense") != "" and menu._file_note.contains("not a saved park"))
	if Edition.web():
		fails.append_array(_test_script("slot_web_test").run(self))   # the browser's side (--asweb, scripts/slot_web_test.gd)
	for slot: String in [got, got_old]:
		if slot != "":
			SaveSystem.delete(slot)
	for slot: String in [first, a, b, old, "slottest"]:
		SaveSystem.delete(slot)
	check.call("deleted", SaveSystem.list().size() == before and SaveSystem.current == "" and not SaveSystem.exists(a))
	SaveSystem.current = was
	print("SLOTTEST %s" % ("PASS" if fails.is_empty() else "FAIL: " + ", ".join(fails)), "  (first save named \"%s\"; an autosave took %d ms)" % [first_name, auto_ms])
	get_tree().quit()


## --stafftest (with --demo): laying staff off cuts the wage bill and the
## service (fewer jeeps, cleaners, landscapers; staler reports), the day's
## salaries match, the counts survive saving, and sandbox money lands in Grants.
func _staff_test() -> void:
	var st := Game.staff
	var snap := func() -> Dictionary:
		return {"rangers": st.count("ranger"), "cleaners": st.cleaners.size(), "gardeners": st.gardeners.size(),
			"surveyors": st.surveyors.size(), "payroll": st.payroll(), "clean_cap": st.cleaning_capacity(),
			"report_every": roundi(st.report_interval())}
	if _frame == 20:
		# The demo park has a shed and an office; a second shed doubles the landscapers.
		Game.test_state = {"shed": _place_near("landscaping_shed", Vector2i(Game.map_cells / 2 + 1, 12), 12) != null,
			"office": Game.count_buildings("guest_services") > 0}
	elif _frame == 60:
		Game.test_state["full"] = snap.call()
		st.set_employed("ranger", 1)
		st.set_employed("cleaning", 0)
		st.set_employed("landscaping", 1)
		st.set_employed("guest_services", 1)
	elif _frame == 70:
		var s := Game.test_state
		var full: Dictionary = s["full"]
		var cut: Dictionary = snap.call()
		var ok: bool = s["shed"] and s["office"]
		ok = ok and int(cut["rangers"]) == 1 and int(full["rangers"]) == 2
		ok = ok and int(cut["cleaners"]) == 0 and int(full["cleaners"]) == 2 and int(cut["clean_cap"]) < int(full["clean_cap"])
		ok = ok and int(cut["gardeners"]) == 1 and int(full["gardeners"]) == st.capacity("landscaping") and int(full["gardeners"]) >= 4
		ok = ok and int(cut["surveyors"]) == 1 and int(full["surveyors"]) == st.capacity("guest_services")
		ok = ok and int(cut["report_every"]) > int(full["report_every"])
		var saved_wages: int = int(full["payroll"]) - int(cut["payroll"])
		ok = ok and saved_wages == Staff.wage("ranger") + 2 * Staff.wage("cleaning") + (int(full["gardeners"]) - 1) * Staff.wage("landscaping") + (int(full["surveyors"]) - 1) * Staff.wage("guest_services")
		# The end-of-day bill: the payroll plus other buildings' salaries.
		var other := 0
		for b in Game.buildings:
			if not st.pays(b):
				other += int(b.data.get("salaries", 0))
		Game._end_of_day()
		var charged := -int(Game.finance_yesterday.get("Salaries", 0))
		ok = ok and charged == int(cut["payroll"]) + other
		# Saved and loaded (through JSON) the counts stay; hiring again refills.
		var d: Variant = JSON.parse_string(JSON.stringify(st.to_dict()))
		for k in Staff.kinds():
			st.set_employed(k, st.capacity(k))
		var refilled := st.payroll() == int(full["payroll"])
		st.from_dict(d)
		var kept := st.employed("ranger") == 1 and st.employed("cleaning") == 0 and st.employed("landscaping") == 1
		ok = ok and refilled and kept
		# Sandbox money goes to Grants, not operating income.
		var before := Game.money
		Menu.grant(10000)
		var granted := Game.money - before == 10000 and int(Game.finance_today.get(Menu.SANDBOX_CATEGORY, 0)) == 10000 and not Game.INCOME_CATEGORIES.has(Menu.SANDBOX_CATEGORY)
		ok = ok and granted
		print("STAFFTEST %s (all employed %s; cut %s; wages saved $%d/day; salaries charged $%d = payroll $%d + other $%d; refilled %s, kept after save %s; sandbox grant in %s %s)" % [
			"PASS" if ok else "FAIL", full, cut, saved_wages, charged, cut["payroll"], other, refilled, kept, Menu.SANDBOX_CATEGORY, granted])
		Game.test_state = {}
		get_tree().quit()


## --cleantest (with --demo): single stray scraps on every third path cell,
## near the hut and far from it, are all swept up, and with the paths clean
## the cleaners walk a round instead of standing at the hut.
func _clean_test() -> void:
	var st := Game.staff
	var s := Game.test_state
	if _frame == 20:
		var k := 0
		var put := 0
		var scraps := map.litter
		for id in map.visitor_graph.get_point_ids():
			k += 1
			if k % 3 == 0:
				scraps[id] = 0.15 if put % 2 == 0 else 0.3
				put += 1
		map.set_litter(scraps)
		Game.test_state = {"put": put, "t": 0.0, "away": 0, "clean_at": -1.0}
	elif _frame > 20:
		s["t"] = float(s["t"]) + Game.sim_dt(get_process_delta_time())
		var left := 0
		for a in map.litter:
			if a >= 0.15:
				left += 1
		if left == 0 and float(s["clean_at"]) < 0.0:
			s["clean_at"] = float(s["t"])
		if float(s["clean_at"]) >= 0.0:
			for c in st.cleaners:
				var home_cells := map.access_cells(c.home, "visitor")
				if not home_cells.is_empty() and Vector2(map.world_to_cell(c.position) - home_cells[0]).length() > 6.0:
					s["away"] = int(s["away"]) + 1
		var done: bool = float(s["clean_at"]) >= 0.0 and float(s["t"]) > float(s["clean_at"]) + 60.0
		if done or float(s["t"]) > 900.0:
			var ok: bool = int(s["put"]) > 4 and left == 0 and st.litter_pressure <= 0.0 and not st.cleaners.is_empty() and (int(s["away"]) > 0 or Game.visitors.is_empty())
			print("CLEANTEST %s (%d scraps put down, %d tiles still showing litter, clean after %.0f s with %d cleaners, %d guests; cleaner-frames out on a round afterward %d)" % [
				"PASS" if ok else "FAIL", int(s["put"]), left, float(s["clean_at"]), st.cleaners.size(), Game.visitors.size(), int(s["away"])])
			Game.test_state = {}
			get_tree().quit()


## Parties dropped on random path tiles until there are `want` guests (`--crowd`,
## and tests that need people about: the demo park's arrivals are few and
## depend on the random stream).
## Not within `reach` cells of `away` (a test's own ground).
func seed_guests(want: int, away := ParkMap.NO_CELL, reach := 0) -> void:
	var ids: Array = []
	for id: int in map.visitor_graph.get_point_ids():
		if away == ParkMap.NO_CELL or map.cell_of(id).distance_to(away) > reach:
			ids.append(id)
	if ids.is_empty():
		return
	while Game.visitors.size() < want:
		var party := ParkSim.spawn_party(Party.roll())
		var at := map.cell_center(map.cell_of(int(ids[randi() % ids.size()])))
		for v in party.members:
			v.position = at + (v.position - party.leader.position)


## --grasstest (with --demo): grass grows, guests walking past long grass
## and a neglected garden complain and lose stars, and landscapers mow it and
## tend the garden.
func _grass_test() -> void:
	var st := Game.staff
	var g := st.grounds
	var s := Game.test_state
	if _frame == 20:
		_test_script("season_test").run()
		# The shed stands away from any path: landscapers cross open ground.
		var shed := _place_off_path("landscaping_shed", Vector2i(Game.map_cells / 2 + 1, 12), 16)
		st.set_employed("landscaping", 0)
		var at := Grounds.now()
		var cuts := g.cut_at
		cuts.fill(Grounds.clock() - 0.9 * Grounds.GROW_DAYS)
		g.set_cuts(cuts)
		var garden: Building = null
		for b in Game.buildings:
			if b.data.get("tend", false):
				garden = b
				g.tended_at[b.origin] = at - Grounds.CARE_DAYS
		# One block cut now, to watch it grow back.
		var probe := g.block_of(map.entrance_cell)
		g.cut(probe)
		# Guests about to walk past the long grass.
		seed_guests(30)
		Game.test_state = {"shed": shed, "garden": garden, "probe": probe, "t": 0.0, "phase": 1, "off": 0, "pen": 0}
	elif _frame > 20:
		s["t"] = float(s["t"]) + Game.sim_dt(get_process_delta_time())
		var shed: Building = s["shed"]
		for w in st.gardeners:
			var c := w.cell()
			if map.in_bounds(c) and map.path[map.idx_v(c)] == 0:
				s["off"] = int(s["off"]) + 1
			if map.is_exhibit(map.region_of(c)):
				s["pen"] = int(s["pen"]) + 1
		if int(s["phase"]) == 1 and float(s["t"]) > 90.0:
			var moaning := 0
			var scenery := 0.0
			for v in Game.visitors:
				if v.thoughts.has("overgrown"):
					moaning += 1
				scenery += float(v.parts.get("Scenery", 0.0))
			s["moaning"] = moaning
			s["guests"] = Game.visitors.size()
			s["scenery"] = scenery / maxf(1.0, Game.visitors.size())
			s["grown"] = g.length(int(s["probe"]))
			s["share0"] = g.untidy_share(map, shed.origin, Gardener.WORK_RADIUS)
			s["care0"] = g.care(s["garden"]) if s["garden"] != null else -1.0
			st.set_employed("landscaping", st.capacity("landscaping"))
			s["phase"] = 2
			s["t"] = 0.0
		elif int(s["phase"]) == 2 and float(s["t"]) > 240.0:
			var share := g.untidy_share(map, shed.origin, Gardener.WORK_RADIUS)
			var care: float = g.care(s["garden"]) if s["garden"] != null else -1.0
			var mowed := 0
			for w in st.gardeners:
				mowed += w.mowed
			var ok: bool = shed != null and float(s["grown"]) > 0.0 and int(s["moaning"]) > 0 and float(s["scenery"]) < -0.01
			ok = ok and float(s["share0"]) > 0.9 and share < 0.5 and mowed > 0 and care > 0.5
			# The shed touches no path, they left the paths to work and never entered an exhibit.
			ok = ok and not map.footprint_touches_path(shed.origin, shed.size) and int(s["off"]) > 0 and int(s["pen"]) == 0
			ok = ok and BuildTool.PATH_KINDS.find("landscaping") < 0
			print("GRASSTEST %s (shed off the paths, landscapers off them for %d frames, in an exhibit for %d; probe block grew to %.3f after 90 s; %d of %d guests complained of overgrown grass, average Scenery %.1f stars; verges overgrown near the shed %d%% -> %d%% after 240 s of landscaping, %d blocks mowed; garden care %.2f -> %.2f)" % [
				"PASS" if ok else "FAIL", int(s["off"]), int(s["pen"]), float(s["grown"]), int(s["moaning"]), int(s["guests"]), float(s["scenery"]) * 5.0,
				roundi(float(s["share0"]) * 100.0), roundi(share * 100.0), mowed, float(s["care0"]), care])
			Game.test_state = {}
			get_tree().quit()


## The landing place, `Terrain.landing` (set in _ready).
var LANDING := Vector2i(64, 7)

var terrain: Terrain
var map: ParkMap
var rig: CameraRig
var build_tool: BuildTool
var visuals: ParkVisuals
var menu: Menu
var hud: Hud
var sun: DirectionalLight3D
var env: Environment
var sky_dome: MeshInstance3D
var rain: CPUParticles3D
var ring: MeshInstance3D
var _args := {}
var _frame := 0
## Most guests at once since the last FIN line (--fin).
var _peak_guests := 0
var _sky_cloud := -1.0
var _sky_golden := -1.0
var _sky_night := -1.0
var _sky_deep := -1.0
var _wind := 1.0
var _cloud_offset := Vector2.ZERO
var _height_tex: ImageTexture
var _height_dirty := false
var _test_t := 0.0
var _scratch_t := 0.0
var _frame_ms_avg := 0.0
var _frame_ms_sum := 0.0   # since frame 300, for --framecost's mean
var _frame_ms_n := 0
var _frame_ms_max := 0.0
var _last_usec := 0
var _scratch_pen := Vector2i.ZERO
var _scratch_spent := 0
var _loaded := false
var _mission_id := ""   # a mission being set up (scripts/missions.gd)
## Developer tools (scripts/dev_edits.gd): "edit" while an island is open
## for editing, and a mission's edited island (a park save) to build on.
var _dev_mode := ""
var _island: Dictionary = {}



## A test's script, loaded only when that test runs (2026-12-13): a test class
## named here by its class_name would be compiled at every start of the game,
## about a second of each test run and of the player's own start.
static func _test_script(stem: String):
	return load("res://scripts/%s.gd" % stem)

func _ready() -> void:
	_parse_args()
	if Title.wanted(_args):
		# The main menu comes first (scripts/ui/title.gd); it comes back here
		# with Title.entered set once the player has chosen a park.
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		get_tree().change_scene_to_file.call_deferred(Title.SCENE)
		return
	if _args.has("articletest"):
		_test_script("article_test").new(self)
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	if _args.has("buildingtris"):
		_building_tris()
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	if _args.has("vehicletris"):
		_vehicle_tris()
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	if _args.has("preset"):
		Settings.apply_preset(int(_args["preset"]))
	# --nodraw (headless only): simulate without drawing or posing anything, for
	# long balance runs (tools/test/reserve_runs.py). The simulation must not read
	# anything this skips, so a run gives the same lines with or without it.
	Game.no_draw = _args.has("nodraw") and DisplayServer.get_name() == "headless"
	if (_args.has("benchmark") or _args.has("showcase") or (_args.has("rendercount") and not _args.has("load"))) and Game.pending_load.is_empty():
		Game.pending_load = SaveSystem.read_showcase()   # the benchmark's fixed scene, and the measurements
	var save: Dictionary = Game.pending_load
	# On screen --load reads the save here, so the park is built once, behind
	# the loading screen (headless it is loaded at frame 2, as it always was).
	if save.is_empty() and _args.has("load") and Loading.wants_stages():
		save = SaveSystem.read(String(_args["load"]))
	Game.pending_load = {}
	_loaded = not save.is_empty()
	SaveSystem.park_id = String(save.get("park_id", ""))
	if SaveSystem.park_id == "":
		SaveSystem.park_id = SaveSystem.new_park_id()   # a new park, or a save from before ids
	var from := String(save.get("slot", ""))
	if from == SaveSystem.QUICK or SaveSystem.is_auto(from):
		from = String(save.get("park_slot", ""))
		# Its park's save may since have been deleted and the name reused by another park.
		if from != "" and SaveSystem.exists(from) and not SaveSystem.same_park(from):
			from = ""
	SaveSystem.current = "" if SaveSystem.HIDDEN.has(from) else from
	# The loading screen (scripts/ui/loading_screen.gd). A staged load draws a
	# frame between the stages below; until it is done this node and its
	# children do not process, so `_frame` counts from a finished park.
	Loading.begin(_loaded)
	if Loading.staged:
		process_mode = Node.PROCESS_MODE_DISABLED
	Game.reset()
	# A nature reserve (the title's choice, or --reserve); a save says so itself.
	Game.reserve = not _loaded and (Game.pending_reserve or _args.has("reserve") or _args.has("playas"))
	Game.pending_reserve = false
	if Game.reserve:
		Game.pending_exercise = ""
	var dev: Dictionary = DevEdits.pending
	DevEdits.pending = {}
	# --devedit=KIND:ID[:play] opens one as the Developer tab would (pictures, agents).
	if dev.is_empty() and _args.has("devedit") and not _loaded:
		var bits := String(_args["devedit"]).split(":")
		if bits.size() >= 2:
			dev = {"kind": bits[0], "id": bits[1], "mode": bits[2] if bits.size() > 2 else "edit"}
			_args.erase("devedit")
			if bits[0] == "mission":
				Game.pending_mission = bits[1]
			else:
				Game.pending_exercise = bits[1]
	_dev_mode = String(dev.get("mode", ""))
	DevEdits.editing = {"kind": dev["kind"], "id": dev["id"]} if _dev_mode == "edit" else {}
	_take_exercise()
	_take_mission()
	var seed_value := int(_args.get("seed", "7"))
	# The island the player picked on the title (an exercise keeps its own).
	if Game.pending_seed >= 0 and not _loaded and not _args.has("seed"):
		seed_value = Game.pending_seed
	Game.pending_seed = -1
	if not _loaded:
		Game.island_seed = seed_value
	var run_seed := _run_seed()
	seed(run_seed)
	Sim.begin(self, run_seed)   # the tick: no systems yet, the native world empty
	Eased.begin()   # first in every tick: nodes drawn between ticks go back to their simulated places (docs/perf/tick-rest.md)
	Sim.register("clock", Game)   # then the day and the night
	if Loading.stage("textures"): await Loading.frame()
	if Loading.staged:
		# One texture set at a time (Tex keeps them; warm_up then finds them made).
		var painters: Array[Callable] = [Tex.ground, Tex.surface, Tex.foliage, Tex.scales, Tex.water_normal, Tex.clouds]
		for i in painters.size():
			painters[i].call()
			if Loading.part((i + 1.0) / painters.size()): await Loading.frame()
	_setup_environment()

	if Loading.stage("island"): await Loading.frame()
	terrain = Terrain.new()
	terrain.name = "Terrain"
	terrain.join_world()   # the park's ground: its heights are the native world's
	add_child(terrain)
	if _loaded:
		terrain.load_heights(int(save["cells"]), Marshalls.base64_to_raw(save["terrain"]).to_float32_array())
	elif not _island.is_empty():
		# A mission's island as edited with the developer tools.
		terrain.load_heights(int(_island["cells"]), Marshalls.base64_to_raw(_island["terrain"]).to_float32_array())
	else:
		await Loading.island(terrain, int(_args.get("cells", str(Edition.new_park_cells()))), seed_value)   # terrain.generate, on a worker thread when the load is staged
		if _levels_landing():
			terrain.level_landing()
	Game.map_cells = terrain.n
	LANDING = terrain.landing_cell()   # the shore, where the sea covers the landing on a new park's ground
	if Loading.stage("survey"): await Loading.frame()
	map = ParkMap.new()
	map.name = "ParkMap"
	add_child(map)
	map.setup(terrain)
	if _loaded:
		map.load_dict(save["map"])
	elif not _island.is_empty():
		map.load_dict(_island["map"])
	if Loading.part(0.3): await Loading.frame()
	await map.rebuild_staged(0.3)   # the graphs in steps, a frame between them when staged
	Game.terrain = terrain
	Game.map = map
	_add_water()

	if Loading.stage("systems"): await Loading.frame()
	visuals = ParkVisuals.new()
	add_child(visuals)
	visuals.setup(map, terrain)
	var entities := Node3D.new()
	entities.name = "Entities"
	add_child(entities)
	Game.entities = entities
	add_child(VisitorRenderer.new())
	add_child(LitterRenderer.new())
	if not Game.reserve:
		add_child(Bollards.new())
	add_child(Gates.new())
	var clutter := Clutter.new()
	add_child(clutter)
	clutter.setup(map, terrain)
	Game.fx = Effects.new()
	add_child(Game.fx)
	Game.research = Research.new()
	add_child(Game.research)
	Game.events = Events.new()
	add_child(Game.events)
	Game.staff = Staff.new()
	add_child(Game.staff)
	Game.medical = Medical.new()
	add_child(Game.medical)
	Game.security = Security.new()
	add_child(Game.security)
	Game.marketing = Marketing.new()
	add_child(Game.marketing)
	Game.livestock = Livestock.new()
	add_child(Game.livestock)
	Game.fishery = Fishery.new()
	add_child(Game.fishery)
	Game.wildlife = Wildlife.new()
	add_child(Game.wildlife)
	add_child(GrazeMarks.new())
	add_child(ForageMarks.new())
	add_child(Tracks.new())
	Game.titan = Titan.new()
	add_child(Game.titan)
	Game.plot = Plot.new()
	add_child(Game.plot)
	Game.manager = Manager.new()
	add_child(Game.manager)
	Game.paleo = Paleontologist.new()
	add_child(Game.paleo)
	add_child(ParkSim.new())

	if Loading.stage("park"): await Loading.frame()
	if _loaded:
		await _restore(save)
	else:
		if _args.has("demo"):
			_place_entrance()
		if _island.is_empty():   # an edited island brings its own trees
			await _scatter_trees(seed_value)

	if Loading.stage("office"): await Loading.frame()
	rig = CameraRig.new()
	add_child(rig)
	var start_cell := map.entrance_cell if map.in_bounds(map.entrance_cell) else LANDING
	rig.target = map.cell_center(start_cell + Vector2i(0, 16))
	rig.set_view(PI, rig.pitch)
	build_tool = BuildTool.new()
	add_child(build_tool)
	build_tool.camera = rig.camera
	rig.build_tool = build_tool
	hud = Hud.new()
	hud.build_tool = build_tool
	hud.rig = rig
	add_child(hud)
	hud.visible = not _args.has("nohud")
	if Loading.part(0.3, true): await Loading.frame()   # the menu is one long step: a frame before it and one after
	menu = Menu.new()
	add_child(menu)
	rig.menu = menu
	if Loading.part(0.9, true): await Loading.frame()
	if Game.no_draw:
		for n: Node in [hud, visuals, terrain, clutter, Game.fx]:
			n.process_mode = Node.PROCESS_MODE_DISABLED
		for n: Node in get_children():
			if n is VisitorRenderer or n is LitterRenderer or n is Bollards:
				n.process_mode = Node.PROCESS_MODE_DISABLED
	if _args.has("benchmark"):
		var bench := Benchmark.new()
		bench.setup(self, rig, String(_args["benchmark"]))
		add_child(bench)
	if _args.has("rendercount"): add_child(RenderCount.new().setup(self, rig, _args))   # scripts/render_count.gd
	if _args.has("shots"): add_child(_test_script("store_shots").new().setup(self, rig, String(_args["shots"])))   # store-page pictures (scripts/store_shots.gd)
	var player := Player.new()
	player.rig = rig
	add_child(player)
	player.visible = true
	Game.player = player
	rig.player = player
	rig.walk_changed.connect(func(m: String) -> void:
		_apply_shadows()
		build_tool.set_walking(m != "orbit")
		hud.set_walking(m != "orbit"))
	build_tool.menu_requested.connect(menu.open)
	hud.menu_requested.connect(menu.toggle)
	Game.follow_requested.connect(func(obj: Object) -> void:
		if obj is Node3D or obj is Visitor:   # (a guest is a Node with a place, not a Node3D)
			rig.focus(Game.shown_at(obj))
			rig.follow = obj)
	if _args.has("window"):
		if _args["window"] == "menu":
			menu.open.call_deferred(int(_args.get("menutab", "0")))
			if _args.has("savebrowser"):
				menu.open_browser.call_deferred(String(_args["savebrowser"]))
		else:
			if _args.has("wintab"):
				hud.reserve_tab = int(_args["wintab"])
				hud.paleo_tab = int(_args["wintab"])
				for k: String in String(_args.get("ecoshow", "")).split(",", false):
					hud.eco_shown[k] = true
			hud.open_window.call_deferred(String(_args["window"]))
			if _args.has("winscroll"):
				# Scrolls the open window down that many pixels, for pictures.
				get_tree().create_timer(1.0).timeout.connect(func() -> void:
					hud._window_scroll.scroll_vertical = int(_args["winscroll"]))
	_add_selection_ring()
	_add_rain()
	Settings.changed.connect(_apply_settings)
	_apply_settings()

	if Loading.stage("build"): await Loading.frame()
	# Test and showcase parks start with everything unlocked; --scratch researches as it goes.
	if Game.has(&"all_research"):
		Game.research.unlock_all()
	if not _loaded and not _args.has("scratch") and (_args.has("demo") or _args.has("zoo") or _args.has("models") or _args.has("people")):
		Game.research.unlock_all()
	if _args.has("demo") and not _loaded:
		_build_demo()
	if _args.has("scratch") and not _loaded:
		_build_scratch()
	if _args.has("exercise") and not _loaded:
		_build_exercise(String(_args["exercise"]))
	if _mission_id != "":
		_build_mission()
	# The abandoned outpost's ruins, once per reserve island (Outpost; not in missions).
	if Game.has(&"outpost") and not _args.has("noruins"):
		Outpost.settle(self)
		# --ruins[=K[,walk]] for pictures: the camera on site K (0 is the relay), printing them all.
		if _args.has("ruins") and Outpost.active():
			var bits := String(_args["ruins"]).split(",")
			var k := clampi(int(bits[0]) if bits[0].is_valid_int() else 1, 0, Outpost.sites.size() - 1)
			if bits[0] == "garage" and not Outpost.garage_site().is_empty():
				k = Outpost.sites.find(Outpost.garage_site())   # --ruins=garage[,walk]: the old garage, seen into its bay
			for i in Outpost.sites.size():
				print("RUIN %d %s at cell %s part '%s'" % [i, Outpost.sites[i]["type"], str(Outpost.sites[i]["o"]), Outpost.sites[i]["part"]])
			var s: Dictionary = Outpost.sites[k]
			var size := Building.footprint(String(s["type"]), int(s["r"]))
			rig.target = map.cell_center(s["o"]) + Vector3(size.x - 1, 0, size.y - 1) * Game.CELL * 0.5
			rig.set_view(float(int(s["r"])) * PI * 0.5 + 0.6, 0.75, 36.0)
			if String(s["type"]) == Outpost.GARAGE:
				rig.set_view(float(int(s["r"])) * PI * 0.5 + PI * 0.5 + 0.5, 0.45, 22.0)
			if bits.has("walk"):
				rig.target = map.cell_center(Building.front_cell(String(s["type"]), s["o"], int(s["r"])))
				if String(s["type"]) == Outpost.GARAGE:
					var w := Building.to_world_xz(Outpost.GARAGE, s["o"], int(s["r"]), Vector2(7.0, 2.0))
					rig.target = Vector3(w.x, 0.0, w.y)
				rig.toggle_walk()
			if bits.has("drive") and Outpost.truck != null:
				# --ruins=garage,drive[,first]: the truck mended, rolled out of the bay, him at the wheel.
				Outpost.truck_fixed = true
				var out := Building.to_world_xz(Outpost.GARAGE, s["o"], int(s["r"]), Vector2(9.0, -1.1))
				Outpost.truck.park_at(Vector3(out.x, map.ground_y(out.x, out.y), out.y), Outpost.truck_home(s)[1] - 0.5)
				rig.target = Outpost.truck.position
				rig.toggle_walk()
				if bits.has("first") and rig.mode != "first":
					rig.toggle_view()
				Game.player.take_controls(Outpost.truck)
	if not DevEdits.editing.is_empty():
		add_child(DevBar.new())
	if _args.has("bakeicons"):
		# The build menu's pictures (BuildIcons): photograph, write, quit.
		var only: Array = String(_args.get("only", "")).split(",", false) if _args.has("only") else []
		var made := await BuildIcons.bake(self, only)
		print("BAKEICONS %d made" % made)
		get_tree().quit()
		return
	if _args.has("buildings"):
		_building_row()
	if _args.has("resttest"): _test_script("rest_test").build(self)   # a park of staff, vehicles and services only (scripts/rest_test.gd)
	if _args.has("guestticks"): _test_script("guest_tick_test").build(self)   # a park of guests, no animals (scripts/guest_tick_test.gd)
	if _args.has("vehicles"):
		_vehicle_row()
	if _args.has("zoo"):
		var spot := _dry_spot(-4, Game.SPECIES.size() * 9 - 4, -6, 7, 1.5)
		print("ZOO at cell ", spot)
		var k := 0
		for sp: String in Game.SPECIES:
			BuildTool.spawn_dino(sp, spot + Vector2i(k * 9, 0))
			k += 1
	if _args.has("people"):
		_people_lineup()
	if _args.has("peopletest"):
		# Person meshes within budget, looks packed losslessly, baking works.
		var report := Person.self_test()
		for line: String in report:
			print(line)
		get_tree().quit()
	if _args.has("models"):
		_model_lineup(String(_args["models"]))
	if _args.has("hitballs"):
		add_child(HitView.new())   # every dinosaur's hit shapes drawn over it
	if _args.has("bakehits"):
		DinoModel.bake_hits()
		get_tree().quit()
		return
	if _args.has("hittest"):
		_test_script("hit_test").run(self)
		get_tree().quit()
	if _args.has("treetest"): _test_script("tree_test").new().run(self); get_tree().quit()   # merged trees (scripts/tree_test.gd, workstream E)
	if _args.has("speed"):
		Game.set_speed(float(_args["speed"]))
	if _args.has("daytime") and not _loaded:
		Game.day_time = clampf(float(_args["daytime"]), 0.0, 0.9999)
	if _args.has("nightlight"):
		Settings.night_light = clampi(int(_args["nightlight"]), 0, Settings.NIGHT_LIGHTS.size() - 1)   # for this run only, not saved
	if _args.has("night") and Game.reserve and not _loaded:
		var into := 0.5 if String(_args["night"]) == "1" else clampf(float(_args["night"]), 0.0, 0.99)
		Game.day_time = Game.NIGHT_HOLD
		Game.night_left = Game.NIGHT_LENGTH * (1.0 - into)
	if _args.has("cam"):
		var p: PackedStringArray = String(_args["cam"]).split(",")
		rig.target = map.cell_center(Vector2i(int(p[0]), int(p[1])))
		if p.size() > 5:
			rig.lift = float(p[5])
			rig.target.y += rig.lift
		rig.set_view(float(p[2]), float(p[3]), float(p[4]))
	if _args.has("storm") and not _loaded:
		Game.events.force_storm(120.0)
	if Game.reserve and String(_args.get("stock", "")) == "vultures" and not _loaded:
		# With --speed=0: two dinosaur carcasses, vultures on one and coming down on the other.
		var kinds: Array[String] = ["triceratops", "brachiosaurus"]
		var base: Vector2i = Game.wildlife._open_spot([], false)
		for x in range(-8, 19):
			for z in range(-8, 9):
				Game.map.remove_tree(base + Vector2i(x, z))
		for i in 2:
			var body: Dinosaur = Game.wildlife.release(kinds[i], base + Vector2i(i * 10, 0))
			body.die("old age")
			body.model.set_dead(true)
			body._process(0.0)
			body.lonely = true
			body.vulture_t = Carcass.vulture_wait(body) + (30.0 if i == 0 else -4.0)
			Game.livestock._fallen.append(body)
		if not _args.has("cam"):
			rig.target = Game.map.cell_center(base + Vector2i(5, 0))
			rig.set_view(PI, 0.6, 30.0)
		print("VULTURES at cell %s" % str(base + Vector2i(5, 0)))
	elif Game.reserve and _args.has("stock") and not _loaded:
		# --livestock=G,P sets the goats and pigs a herd (0,0 for none).
		var lv := String(_args.get("livestock", "%d,%d" % [Wildlife.STOCK_GOATS, Wildlife.STOCK_PIGS])).split(",")
		# --stockx=N stocks it N times over (frame cost near the reserve's limit).
		for _r in int(_args.get("stockx", 1)):
			print("STOCK %d animals" % Game.wildlife.stock_island(int(lv[0]), int(lv[1]) if lv.size() > 1 else int(lv[0])))
		if String(_args["stock"]) == "look" and not Game.dinosaurs.is_empty():
			# For pictures: the camera on the first herd, the Reserve window's numbers ready.
			rig.target = Game.dinosaurs[0].position
			rig.set_view(PI, 0.7, 45.0)
	if Game.reserve and _args.has("survivalprobe"):
		add_child(SurvivalProbe.new(self, String(_args["survivalprobe"])))
	if Game.reserve and _args.has("rifle"):
		_rifle_look.call_deferred(String(_args["rifle"]))
	if Game.reserve and _args.has("camp"):
		_camp_look.call_deferred(String(_args["camp"]))
	if _args.has("ownerlook"):
		_owner_look.call_deferred(String(_args["ownerlook"]))
	if _args.has("watch"):
		# Prints every animal of one species twice a game-minute: to see why one dies.
		var sp := String(_args["watch"])
		var tm := Timer.new()
		tm.wait_time = 30.0 / maxf(1.0, Game.speed)
		tm.autostart = true
		add_child(tm)
		tm.timeout.connect(func() -> void:
			for d in Game.dinosaurs:
				if d.species == sp and not d.dead:
					print("WATCH d%d %.2f #%d %s hunger=%.2f thirst=%.2f health=%.2f state=%s" % [Game.day, Game.day_time, d.number, "m" if d.male else "f", d.hunger, d.thirst, d.health, Dinosaur.State.keys()[d.state]]))
	if _args.has("reserverun"):
		# --reserve --stock --reserverun=DAYS: a line a day of who lives, to tune the ecology.
		var last_day := int(_args["reserverun"])
		Wildlife.log_deaths = true
		var t0 := Time.get_ticks_msec()
		Game.day_started.connect(func(day: int) -> void:
			var row: Dictionary = Game.wildlife.history[-1] if not Game.wildlife.history.is_empty() else {}
			var parts: Array[String] = []
			for sp: String in Game.SPECIES:
				parts.append("%s=%d" % [sp.substr(0, 4) if sp != "deinosuchus" else "croc", int(row.get(sp, 0))])
			var causes: Array[String] = []
			for key: String in row:
				if key.begins_with("died_"):
					causes.append("%s=%d" % [key.substr(5), int(row[key])])
			var kills: Array[String] = []
			for key: String in row:
				if key.begins_with("kill_") or key.begins_with("lost_"):
					kills.append("%s=%d" % [key.substr(0, 9) if not key.ends_with("deinosuchus") else key.substr(0, 5) + "croc", int(row[key])])
			kills.sort()
			print("KILLS day=%d %s" % [day - 1, " ".join(kills)])
			# What keeps each carnivore species' grown females from laying.
			var blocks := {}
			for d in Game.dinosaurs:
				if d.dead or d.male or d.growth < 1.0:
					continue
				var why := Game.wildlife.breeding_block(d)
				var key := "%s:%s" % [d.species.substr(0, 4) if d.species != "deinosuchus" else "croc", why.split(" ")[0] if why != "" else "ok"]
				blocks[key] = int(blocks.get(key, 0)) + 1
			var bl: Array[String] = []
			for k: String in blocks:
				bl.append("%s=%d" % [k, int(blocks[k])])
			bl.sort()
			print("BLOCKS day=%d %s" % [day - 1, " ".join(bl)])
			# Where each big hunter's mate is: band, its size, the nearest grown
			# one of the other sex of its species and whether that is a band mate.
			var pairs: Array[String] = []
			for d in Game.dinosaurs:
				if d.dead or d.male or d.growth < 1.0 or not d.species in ["tyrannosaurus", "spinosaurus", "allosaurus", "deinosuchus"]:
					continue
				var near_m: Dinosaur = null
				for m in Game.dinosaurs:
					if m.dead or not m.male or m.growth < 1.0 or m.species != d.species:
						continue
					if near_m == null or m.position.distance_to(d.position) < near_m.position.distance_to(d.position):
						near_m = m
				pairs.append("%s#%d:b%d/%d:m%s" % [d.species.substr(0, 4), d.number, d.band, Game.wildlife.herd_size(d),
					"-" if near_m == null else "%dm%s%s" % [roundi(near_m.position.distance_to(d.position)), "=" if near_m.band == d.band else "x", "B" if near_m.beaten > 0.0 else ""]])
			print("PAIRS day=%d %s" % [day - 1, " ".join(pairs)])
			if _args.has("saveat") and day - 1 == int(_args["saveat"]):
				# For pictures of a reserve some days on: saved to the hidden "test" slot.
				SaveSystem.save("test")
				print("SAVED test on day %d" % (day - 1))
			print("RESERVE day=%d herb=%d carn=%d stock=%d born=%d died=%d (%s) eggs=%d herds=%d prey=%.0fd trees=%d/%d (%s) | %s | %ds" % [day - 1, int(row.get("herbivores", 0)), int(row.get("carnivores", 0)), int(row.get("livestock", 0)),
				int(row.get("born", 0)), int(row.get("died", 0)), " ".join(causes), Game.wildlife.eggs(), Game.wildlife.bands.size(), Game.wildlife.prey_days(),
				int(row.get("trees_died", 0)), Game.wildlife.trees_died, Game.wildlife.forest_text(), " ".join(parts), (Time.get_ticks_msec() - t0) / 1000])
			if day > last_day:
				get_tree().quit())
	if _args.has("simtest") or _args.has("savetest"):
		_ledger_base = Game.money - _ledger_sum(Game.finance_today)
		Game.day_started.connect(_ledger_day)
		Game.day_started.connect(_report_day)
	if _loaded:
		Game.post("Park loaded.", "good")
		if Game.test_state.has("checksum"):
			var now := _checksum()
			print("SAVETEST %s" % ("PASS" if now == Game.test_state["checksum"] else "FAIL"))
			print("  before: ", Game.test_state["checksum"])
			print("  after:  ", now)
	elif map.in_bounds(map.entrance_cell) and Game.exercise == null:
		Game.post("Welcome! Fence an enclosure, then hatch your first dinosaurs in the Dinosaurs window.", "good")
	if _args.has("playas") and _mission_id == "":
		var kind := String(_args["playas"]).to_lower()
		var cell := map.nearest_walkable(map.world_to_cell(rig.target), 12)
		if AnimalControl.start(kind, cell, _args.get("animalview", "third") != "first") == null:
			push_error("Cannot play as " + kind)
			get_tree().quit(1)
			return
	elif _mission_id != "":
		pass   # the mission has its own briefing
	elif Game.reserve and not _loaded:
		Game.post("Welcome to the reserve. Release animals from the Herbivores and Carnivores tabs.", "good")
		if not _args.has("stock"):
			hud.show_reserve_welcome.call_deferred()
	elif not map.in_bounds(map.entrance_cell) and Game.exercise == null and not _loaded:
		# A new park: Dave and Paula say how to get it open (the Park
		# Headquarters, a dinosaur in an exhibit, then the entrance).
		Game.post("Welcome! The park is not open yet: %s, your park manager, will take you through it." % Manager.NAME, "good")
		hud.show_welcome.call_deferred()
	Game.post("Esc or the menu button (top left) saves, loads and changes settings. Its Controls tab lists every key.")
	# Guest, medical and hotkey tests (scripts/guest_tests.gd).
	if _args.has("flytest") or _args.has("jobtest") or _args.has("drivetest") or _args.has("seattest") or _args.has("seats") or _args.has("drive") or _args.has("fly") or _args.has("disperse") or _args.has("medtest") or _args.has("venuetest") or _args.has("hotkeytest") or _args.has("partytest") or _args.has("migratetest") or _args.has("entrancetest") or _args.has("entrance2") or _args.has("preytest") or _args.has("stopgonetest"):
		add_child(_test_script("guest_tests").new(self, _args))
	# A bus never crosses a fence (scripts/bus_fence_test.gd).
	if _args.has("busfencetest"):
		add_child(_test_script("bus_fence_test").new(self, _args))
	# Vehicles' bodies against the fences in a park left to run (scripts/vehicle_body_test.gd).
	if _args.has("vehiclebodytest"):
		_test_script("vehicle_body_test").run(self, _args)
	# Dinosaurs held at a fence with somewhere to go (scripts/dino_stuck_test.gd).
	if _args.has("dinostucktest"):
		_test_script("dino_stuck_test").run(self, _args)
	# Garages for workshop trucks and ranger jeeps (scripts/garage_test.gd).
	if _args.has("garagetest"):
		add_child(_test_script("garage_test").new(self, _args))
	# Carnivores after the owner in the water (scripts/swim_prey_test.gd).
	if _args.has("swimpreytest"):
		add_child(_test_script("swim_prey_test").new(self))
	# Line of sight (scripts/sight_test.gd).
	if _args.has("map"):
		# For pictures: --map=MODE[,large] (Minimap.MODES).
		var map_arg := String(_args["map"]).split(",")
		hud.set_map_mode(map_arg[0])
		hud.set_map_large(map_arg.size() > 1 and map_arg[1] == "large")
	if _args.has("sighttest") or _args.has("exhibittest") or _args.has("maptest") or _args.has("bookstest"):
		var sight_test = _test_script("sight_test").new()
		sight_test.exhibits = _args.has("exhibittest")
		sight_test.maps = _args.has("maptest")
		sight_test.books = _args.has("bookstest")
		sight_test.main = self
		add_child(sight_test)
	# What the animals do drives the guests and the advisers (scripts/show_test.gd).
	if _args.has("showtest"):
		add_child(_test_script("show_test").new())
	if _args.has("guesttrace"):
		add_child(_test_script("guest_trace_test").new(self, _args))
	if _args.has("tastetest"):
		add_child(_test_script("taste_test").new())
	# How things move (scripts/move_test.gd).
	if _args.has("movetest"):
		add_child(_test_script("move_test").new(self))
	# Park manager tests (scripts/manager_test.gd).
	if _args.has("parktest"):
		add_child(_test_script("park_test").new(self))
	# Moving buildings (scripts/relocate_test.gd).
	if _args.has("relocatetest"):
		add_child(_test_script("relocate_test").new(self))
	# Giant trees and decorations (scripts/scenery_test.gd).
	if _args.has("scenerytest"):
		add_child(_test_script("scenery_test").new(self))
	if _args.has("giants"):
		_test_script("scenery_test").look()
	if _args.has("crowdtest"):
		add_child(_test_script("crowd_test").new(self))
	if _args.has("crowdlook"):
		_test_script("crowd_test").look()
	if _args.has("grand"):
		_test_script("scenery_test").look_grand()
	if _args.has("kids"):
		_test_script("scenery_test").look_play()
	if _args.has("storytest"):
		add_child(_test_script("story_test").new(self))
	if _args.has("plottest"):
		add_child(_test_script("plot_test").new(self))
	if _args.has("story"):
		Game.plot.demo(int(_args["story"]))
		if hud != null:
			hud.goals_tab = 1
	if _args.has("achievetest"):
		add_child(_test_script("achieve_test").new(self))
	if _args.has("achievements"):
		Achievements.preview(int(String(_args["achievements"])) if int(String(_args["achievements"])) > 0 else 9)
	if _args.has("history"):
		_test_script("park_test").fill_history(maxi(int(String(_args["history"])), 2) if int(String(_args["history"])) > 1 else 30)
	if _args.has("starttest") or _args.has("managertest") or _args.has("managerreport") or _args.has("managerdemo") or _args.has("asktest") or _args.has("ask"):
		add_child(_test_script("manager_test").new(self, _args))
	if _args.has("stockrun"):
		_test_script("dino_routine_test").wild_run(String(_args["stockrun"]))
		get_tree().quit()
		return
	if _args.has("goats"):
		# For pictures: six goats and pigs out of every Livestock Feeder at once.
		for b in Game.buildings:
			if Livestock.is_feeder(b):
				var beside := map.access_cells(b, "dino")
				for i in 6:
					Game.livestock.release(b, beside[i * 2 % beside.size()], Livestock.KINDS[i % 2])
				print("GOATS at cell %s" % str(beside[0]))
				if String(_args["goats"]) == "poses":
					# With --speed=0: standing, head down, walking, running, young, dead, side on.
					for g in Game.livestock.animals.duplicate():
						g.remove()
					for row in 2:
						for i in 6:
							var g := Game.livestock.release(b, beside[0], Livestock.KINDS[row])
							g.position = map.cell_center(beside[0]) + Vector3(-4.0 + i * 1.7, 0, 3.0 + row * 2.2)
							g.position.y = map.road_y(g.position.x, g.position.z)
							g.heading = PI * 0.5
							g.head_down = i == 1
							g.speed = [0.0, 0.0, 1.0, 5.0, 0.0, 0.0][i]
							g.phase = 0.5
							g.growth = 0.0 if i == 4 else 1.0
							if i == 5:
								g.take_damage(1000.0, null)
				elif String(_args["goats"]) == "vultures":
					# With --speed=0: two carcasses in the open, vultures on one and coming down on the other.
					for g in Game.livestock.animals.duplicate():
						g.remove()
					for i in 2:
						var c := LANDING + Vector2i(23 - i * 4, 8)
						var g := Game.livestock.release(b, c, Livestock.KINDS[i])
						g.take_damage(1000.0, null)
						g.lonely = true
						g.vulture_t = Carcass.vulture_wait(g) + (30.0 if i == 0 else -4.0)
					Game.livestock._rebuild_grid()
					print("VULTURES at cell %s" % str(LANDING + Vector2i(21, 8)))
				break
	if _args.has("herdtest"):
		add_child(_test_script("herd_test").new())
	if _args.has("breedtest"):
		add_child(_test_script("breed_test").new(self))
	if _args.has("foraytest"):
		add_child(_test_script("foray_test").new(self))
	if _args.has("dinotest"):
		add_child(_test_script("dino_routine_test").new())
	if _args.has("fishtest"):
		var ft = _test_script("dino_routine_test").new()
		ft.only_fish = true
		add_child(ft)
	if _args.has("behaviortest"):
		add_child(_test_script("behavior_test").new())
	if _args.has("containtest"):
		add_child(_test_script("contain_test").new())
	if _args.has("fencestucktest"):
		add_child(_test_script("fence_stuck_test").new())
	if _args.has("securitytest"):
		add_child(_test_script("security_test").new(self))
	if _args.has("marketingtest"):
		add_child(_test_script("marketing_test").new(self))
	if _args.has("shoptest"):
		add_child(_test_script("shop_test").new(self))
	if _args.has("tickettest"):
		add_child(_test_script("ticket_test").new(self))
	if _args.has("menutest"):
		add_child(_test_script("menu_test").new(self))
	if _args.has("playastest"):
		add_child(_test_script("animal_control_test").new())
	if _args.has("keytest"):
		add_child(_test_script("key_test").new(self))
	if _args.has("icontest"):
		add_child(_test_script("icon_test").new(self))
	if _args.has("terraintest"):
		add_child(_test_script("terrain_test").new())
	if _args.has("nativetest"):
		add_child(_test_script("native_test").new())
	if _args.has("trackshot"):
		add_child(_test_script("track_shot").new(self, _args))
	if _args.has("ticktest"):
		add_child(_test_script("sim_test").new(self))
	if _args.has("posetest"):
		add_child(_test_script("pose_test").new())
	if _args.has("guesttest"):
		add_child(_test_script("guest_test").new(self))
	if _args.has("audittest"):
		add_child(_test_script("audit_test").new(self))
	if _args.has("lodgetest"):
		add_child(_test_script("lodge_test").new(self))
	if _args.has("bollardtest"):
		add_child(_test_script("bollard_test").new(self))
	if _args.has("bollards"):
		# For pictures: a spur of path off the guests' paths, two cells wide,
		# with bollards across it (prints the bollards' cell).
		var look = _test_script("bollard_test").new(self)
		var found: Array = look._find_spur()
		look.free()
		if not found.is_empty():
			var p0: Vector2i = found[0]
			var d0: Vector2i = found[1]
			var spur: Array[Vector2i] = []
			for k in range(1, _test_script("bollard_test").SPUR + 1):
				spur.append(p0 + d0 * k)
			map.add_paths(spur)
			map.add_bollard(spur[2])
			print("BOLLARDS at cell ", spur[2])
	if _args.has("shifttest"):
		add_child(_test_script("shift_test").new(self))
	if _args.has("staffbustest"):
		add_child(_test_script("staff_bus_test").new(self))
	if _args.has("buslinetest"):
		add_child(_test_script("bus_line_test").new(self))
	if _args.has("lodge"):
		# For pictures: an Employee Lodge by the landing (prints its cell).
		var lodge := _place_near("staff_lodge", Vector2i(Game.map_cells / 2 + 4, 16), 14)
		print("LODGE at cell ", lodge.origin if lodge != null else ParkMap.NO_CELL)
	if _args.has("security"):
		# For pictures: a Security Post by the landing (prints its cell).
		var post := _place_near("security_post", Vector2i(Game.map_cells / 2 + 2, 14), 14)
		print("SECURITY POST at cell ", post.origin if post != null else ParkMap.NO_CELL)
	# The giant (scripts/entities/titan.gd): --titan brings it at once,
	# --titantest (scripts/titan_test.gd) watches a whole visit.
	if _args.has("titantest"):
		add_child(_test_script("titan_test").new())
	# --reserve --rifletest (scripts/rifle_test.gd): the owner's rifle and survival.
	if _args.has("rifletest"):
		add_child(_test_script("rifle_test").new())
	if _args.has("camptest"):
		add_child(_test_script("camp_test").new())
	# What a load used to drop (scripts/save_drop_test.gd): the owner's body, then the rest.
	if _args.has("savedroptest"):
		add_child(_test_script("save_drop_test").new(self))
	if _args.has("wildtest"):
		add_child(_test_script("wild_test").new())
	if _args.has("animaltest"):
		add_child(_test_script("animal_test").new())
	if _args.has("outposttest"):
		add_child(_test_script("outpost_test").new())
	# --reserve --reservetest (scripts/reserve_test.gd): the nature reserve.
	if _args.has("reservetest"):
		add_child(_test_script("reserve_test").new())
	elif _args.has("titan"):
		var where := ParkMap.NO_CELL
		var xz: PackedStringArray = String(_args["titan"]).split(",")
		if xz.size() >= 2:
			where = Vector2i(int(xz[0]), int(xz[1]))
		var left := float(xz[2]) if xz.size() >= 3 else 1.0
		(func() -> void:
			if Game.titan.summon(where):
				Game.titan.health = Titan.MAX_HEALTH * left).call_deferred()
	# Research pacing (scripts/paleo_test.gd).
	if _args.has("paleotest"):
		add_child(_test_script("paleo_test").new(self, _args))
	if _args.has("makeshowcase"): add_child(_test_script("showcase_builder").new(self, _args))   # the showcase park, built and saved (scripts/showcase_builder.gd)
	# Day rollover test (scripts/day_test.gd).
	if _args.has("daytest"):
		add_child(_test_script("day_test").new(self, _args))
	# The staff, their vehicles and the medics' crews are made here, under the
	# loading screen, and not by the park's first tick (about 75 ms in one
	# frame on the showcase, 2026-12-13): a frame of their own.
	if Loading.part(1.0, true): await Loading.frame()
	if Game.staff != null:
		Game.staff._sync()
	if Game.medical != null:
		Game.medical._sync()
	# And the minimap, a slice of rows a frame (painted whole by its first frame otherwise).
	if hud != null and hud.minimap != null:
		var rows := map.n
		for z in range(0, rows, 32):
			hud.minimap.paint_ahead(z, z + 32)
			if Loading.part(float(z + 32) / rows): await Loading.frame()
	if Loading.staged:
		await _prebuild()
	if Loading.stage("gates"): await Loading.frame()
	process_mode = Node.PROCESS_MODE_INHERIT
	Loading.done()
	add_child(ShaderWarm.new(self))   # walk mode's sun shadow compiled under the loading screen (scripts/util/shader_warm.gd, workstream E)


## Staged loads only: what the first frame would otherwise do in one long
## step (meshing the ground, the forests and the fences), a few chunks at a
## time with the loading screen moving. Loading in one go leaves it to the
## first frame, as before.
func _prebuild() -> void:
	if Loading.stage("ground"): await Loading.frame()
	var ground: Array = terrain._dirty.keys()
	for i in ground.size():
		terrain._build_chunk(ground[i])
		terrain._dirty.erase(ground[i])
		if Loading.part(float(i) / ground.size()): await Loading.frame()
	if Loading.stage("forests"): await Loading.frame()
	var chunks: Array = visuals._all_chunks()
	if map.tree_dirty_all:
		map.tree_dirty_all = false
		map.tree_dirty.clear()
		for i in chunks.size():
			map.tree_dirty[chunks[i]] = true
			visuals._rebuild_trees()
			if Loading.part(float(i) / chunks.size()): await Loading.frame()
	if Loading.stage("fences"): await Loading.frame()
	if map.fence_dirty_all:
		map.fence_dirty_all = false
		map.fence_dirty.clear()
		for i in chunks.size():
			map.fence_dirty[chunks[i]] = true
			visuals._rebuild_fences()
			if Loading.part(float(i) / chunks.size()): await Loading.frame()


const OLD_PARK := "oldpark"
const OLD_PARK_FILE := "res://tools/test/fixtures/v2_park.json"


## The run's random seed. Systems draw from generators of their own seeded
## from it (docs/perf/tick-rest.md), so a fixed seed makes every park the
## same: the same weather, the same days Moby comes. `--rng=N` sets it. A run
## that must repeat (headless, or started with any flag: tests, pictures, the
## benchmark, `--rendercount`) keeps 12345, as every run did before 2026-12-13.
## A player's park (no flags, or only `--load`) gets a new one each time.
func _run_seed() -> int:
	if _args.has("rng"):
		return int(_args["rng"])
	# The command line itself: the menu adds a mission's or exercise's island to _args.
	var player := DisplayServer.get_name() != "headless"
	for a in OS.get_cmdline_user_args():
		if not a.trim_prefix("--").begins_with("load="):
			player = false
	if not player:
		return 12345
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r.randi() & 0x7fffffff


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var eq := s.find("=")
		if eq >= 0:
			_args[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			_args[s] = "1"
	if _args.has("ticks") and _args.has("simtest"):
		_args["simtest"] = "2000000000"   # Sim ends the run after its ticks, not a frame count
	# --season=F: the year starts that share of the way through (parks and
	# reserves; set before the world is built, so the grass starts as it should).
	Season.shift = float(_args.get("season", 0.0))
	if String(_args.get("load", "")) == "showcase" and not SaveSystem.exists("showcase"):
		_args.erase("load")   # --load=showcase with no save of that name is --showcase: the park that ships with the game
		_args["showcase"] = "1"
	# --migratetest with no --load: the version-2 park kept with the tests
	# (made by the game of 2026-12-07, a 96-cell demo on its day 3 with the
	# ticket and two prices changed), copied into a hidden slot first.
	if _args.has("migratetest") and not _args.has("load"):
		var dir := SaveSystem.path(OLD_PARK).get_base_dir()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		DirAccess.copy_absolute(ProjectSettings.globalize_path(OLD_PARK_FILE), ProjectSettings.globalize_path(SaveSystem.path(OLD_PARK)))
		_args["load"] = OLD_PARK


func _restore(save: Dictionary) -> void:
	Game.from_dict(save["game"])
	var saved_buildings: Array = save["buildings"]
	var done := 0
	for b: Dictionary in saved_buildings:
		if String(b["type"]) == "camp_hut":
			b["type"] = Camp.HUT   # the hut became the cabin (2026-12-12)
		var built := BuildTool.spawn_building(String(b["type"]), Vector2i(int(b["x"]), int(b["z"])), int(b.get("rot", 0)), String(b.get("food_theme", VenueDesign.DEFAULT)), false)
		built.load_dict(b)
		done += 1
		if Loading.part(0.7 * done / saved_buildings.size()): await Loading.frame()
	var grown := BuildTool.grow_buildings()
	for to: String in grown:
		print("%s: %d old one%s grown backward" % [Game.BUILDINGS[to]["name"], grown[to], "" if int(grown[to]) == 1 else "s"])
	if bool(save.get("widen_roads", false)):
		var lanes := map.widen_roads()
		if lanes > 0:
			print("Roads: %d squares of second lane added to the old single-width roads" % lanes)
	if bool(save.get("widen_fourth", false)):
		var fourth := map.widen_fourth()
		if fourth > 0:
			print("Roads: %d squares added on the west or north side of the old three-cell roads" % fourth)
		var decks := map.widen_fourth_bridges()
		if decks > 0:
			print("Roads: %d old road bridge%s given a fourth strip" % [decks, "" if decks == 1 else "s"])
	if bool(save.get("widen_bridges", false)):
		var half := map.widen_tracks()
		if half > 0:
			print("Tour track: %d squares added to make the old track two wide" % half)
		var wide := map.widen_bridges()
		if wide > 0:
			print("Roads: %d old road bridge%s made as wide as the road" % [wide, "" if wide == 1 else "s"])
	var stairs := map.restair()
	if stairs > 0:
		print("Footbridges: %d over a road given stairs in place of the ramps" % stairs)
	var squared := map.square_bridges()
	if squared > 0:
		print("Bridges: %d straightened at their ends" % squared)
	if Loading.part(0.72): await Loading.frame()
	map.ensure_regions()
	if Loading.part(0.75): await Loading.frame()
	var born := 0   # (for the loading screen only)
	for d: Dictionary in save["dinosaurs"]:
		_load_dino(d)
		born += 1
		if Loading.part(0.75 + 0.25 * born / save["dinosaurs"].size()): await Loading.frame()
	Game.research.from_dict(save.get("research", {}))
	Game.events.from_dict(save.get("events", {}))
	Game.staff.from_dict(save.get("staff", {}))
	Game.security.from_dict(save.get("security", {}))
	Game.marketing.from_dict(save.get("marketing", {}))
	Game.livestock.from_dict(save.get("livestock", {}))
	Game.fishery.from_dict(save.get("fishery", {}))
	Game.wildlife.from_dict(save.get("wildlife", {}))
	Game.plot.from_dict(save.get("plot", {}))
	Game.manager.from_dict(save.get("manager", {}))
	Game.paleo.from_dict(save.get("paleo", {}))
	_restore_exercise(save)


func _process(delta: float) -> void:
	_frame += 1
	var now := Time.get_ticks_usec()
	if _last_usec > 0:
		var ms := (now - _last_usec) / 1000.0
		_frame_ms_avg = lerpf(_frame_ms_avg, ms, 0.02)
		_frame_ms_sum += ms
		_frame_ms_n += 1
		_frame_ms_max = maxf(_frame_ms_max, ms)
	_last_usec = now
	if _args.has("bench") and _frame == 10:
		_bench()
	if _args.has("mapimg") and _frame == 3:
		hud.minimap.save_png(String(_args["mapimg"]))
		print("Saved map image to ", _args["mapimg"])
		get_tree().quit()
	if _args.has("crowd") and _frame == 5:
		seed_guests(int(_args["crowd"]))
	if _args.has("framecost"):
		# Frame time of the game logic after N frames (headless: no drawing),
		# with the counts behind it and a line a system (Sim's timers, which
		# add up to the frame). Reset at frame 300, once things settle.
		if _frame == 300:
			_frame_ms_sum = 0.0
			_frame_ms_n = 0
			_frame_ms_avg = 0.0
			_frame_ms_max = 0.0
			Sim.cost_reset()
		if _frame == int(_args["framecost"]):
			print("FRAMECOST frames=%d mean=%.2f ms max=%.1f ms dinosaurs=%d livestock=%d guests=%d median=%.2f ms" % [_frame, _frame_ms_sum / maxf(1.0, _frame_ms_n), _frame_ms_max,
				Game.dinosaurs.filter(func(d: Dinosaur) -> bool: return not d.dead).size(), Game.livestock.count(), Game.visitors.size(), Sim.cost()["median"]])
			for line in Sim.cost_lines():
				print(line)
			get_tree().quit()
	if _args.has("fee") and _frame == 5:
		Game.entrance_fee = int(_args["fee"])
	if _args.has("load") and not _loaded and _frame == 2:
		SaveSystem.load_slot(String(_args["load"]), get_tree())
		return
	_update_sky(delta)
	if _height_dirty:
		_update_height_texture()
	_update_ring()
	if _args.has("research"):
		_test_t -= Game.sim_dt(delta)
		if _test_t <= 0.0:
			_test_t = 2.0
			_research_test_step()
	if _args.has("scratch"):
		_scratch_t -= Game.sim_dt(delta)
		if _scratch_t <= 0.0:
			_scratch_t = 2.0
			_scratch_step()
	if _args.has("tool") and _frame == 20:
		var tp: PackedStringArray = String(_args["tool"]).split(":")
		build_tool.set_tool(tp[0], tp[1] if tp.size() > 1 else "")
		if _args.has("pointer"):
			# --pointer=X,Y: the tool's pointer held at that place on the screen (pictures).
			var pp: PackedStringArray = String(_args["pointer"]).split(",")
			build_tool.fake_pointer = Vector2(float(pp[0]), float(pp[1]))
	if _args.has("buildcard") and _frame == 26 and hud != null:
		# --tool=...: --buildcard shows the hover card of the chosen item, for pictures.
		hud.card_for_tool()
	if _args.has("units") and _frame == 1:
		# --units=D,H: show distances (0 m, 1 yd, 2 ft) and heights (0 m, 1 ft) that way, not saved.
		var un: PackedStringArray = String(_args["units"]).split(",")
		Settings.dist_unit = clampi(int(un[0]), 0, 2)
		Settings.height_unit = clampi(int(un[1]) if un.size() > 1 else 0, 0, 1)
	if _args.has("measure") and _frame == 20:
		# --measure[=X0,Z0,X1,Z1[,PX,PY]] or --measure=PX,PY: the Measure tool, with a
		# line between those cells and the pointer at that place on the screen.
		var mp: PackedStringArray = String(_args["measure"]).split(",")
		build_tool.set_tool("measure")
		if mp.size() >= 4:
			for k in 2:
				var w := Vector2(float(mp[k * 2]) + 0.5, float(mp[1 + k * 2]) + 0.5) * Game.CELL
				var p := Vector3(w.x, BuildTool.surface_y(w.x, w.y), w.y)
				if k == 0:
					build_tool.measure_a = p
				else:
					build_tool.measure_b = p
			build_tool.measure_stage = 2
		if mp.size() == 6 or mp.size() == 2:
			build_tool.fake_pointer = Vector2(float(mp[mp.size() - 2]), float(mp[mp.size() - 1]))
	if _args.has("measuretest") and _frame == 20:
		_measure_test()
	if _args.has("select") and _frame == int(_args.get("frames", "90")) - 8:
		var want := String(_args["select"])
		var pick: Object = null
		if want.begins_with("fence:"):
			var p := want.substr(6).split(",")
			pick = FencePart.new(Vector3i(int(p[0]), int(p[1]), int(p[2])))
		elif want.begins_with("dino"):
			# "dino": the first living dinosaur, "dino:NAME": renamed, "dino:?": with the name box open.
			for d in Game.dinosaurs:
				if not d.dead:
					pick = d
					break
			if pick != null and want.length() > 5 and want != "dino:?":
				(pick as Dinosaur).rename(want.substr(5))
		elif want == "nest":
			# The first nest of eggs, or one laid beside the first dinosaur for the picture.
			if Game.wildlife.nests.is_empty() and not Game.dinosaurs.is_empty():
				var mom: Dinosaur = Game.dinosaurs[0]
				Game.wildlife.nests.append({"species": mom.species, "x": mom.position.x + 2.0, "z": mom.position.z, "eggs": 3, "left": 1.6,
					"band": 0, "mother": mom.number, "sire": -1, "genes": []})
				Game.wildlife._draw_nests()
			if not Game.wildlife.nests.is_empty():
				pick = Nest.new(Game.wildlife.nests[0])
				rig.focus((pick as Nest).position())
		elif want == "guest":
			for v in Game.visitors:
				if not v.hidden and (pick == null or v.total_spent() > (pick as Visitor).total_spent()):
					pick = v
		else:
			for b in Game.buildings:
				if b.type == want:
					pick = b
			if pick != null:
				var at := (pick as Building).center()
				print("SELECT %s at cell (%d, %d)" % [want, floori(at.x / Game.CELL), floori(at.z / Game.CELL)])
		Game.select(pick)
		if want == "dino:?":
			hud._start_rename.call_deferred()
	if _args.has("titletest") and _frame == 5:
		print("TITLETEST park built (%d cells), back to the menu" % map.n)
		Title.open(get_tree())
	if _args.has("screenshot") and _frame == int(_args.get("frames", "90")):
		var img := get_viewport().get_texture().get_image()
		img.save_png(String(_args["screenshot"]))
		print("Saved screenshot to ", _args["screenshot"])
		print("RENDER draws=%d objects=%d tris=%dk preset=%s" % [
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
			Settings.PRESET_NAMES[Settings.preset]])
		get_tree().quit()
	if _args.has("soundtest"):
		Audio.test_step(_frame)
	if _args.has("speechtest"):
		Audio.speech_test_step(_frame)
	if _args.has("scrolltest"):
		_scroll_test()
	if _args.has("hovertest") and _frame == 1:
		var ht: Node = _test_script("hover_test").new()
		ht.set("hud", hud)
		add_child(ht)
	if _args.has("brushtest"):
		_brush_test()
	if _args.has("rdtest") and _frame == 20:
		_rd_test()
	if _args.has("fencetest"):
		_fence_test()
	if _args.has("roadtest") and _frame == 30:
		_road_test()
	if _args.has("bridgetest") and _frame == 30:
		_bridge_test()
	if _args.has("bustest"):
		_bus_test()
	if _args.has("viewtest"):
		_view_test()
	if _args.has("walktest"):
		_walk_test()
	if _args.has("interiortest") and _frame == 20:
		_interior_test()
	if _args.has("officetest") and _frame == 20:
		_office_test()
	if _args.has("interior") and _frame == 10:
		_show_interior(String(_args["interior"]))
	if _args.has("exercisetest"):
		_exercise_test()
	if _args.has("missiontest") and _frame == 1:
		add_child(_test_script("mission_test").new())
	if _args.has("devedittest") and _frame == 1:
		add_child(_test_script("dev_edit_test").new())
	if _args.has("missionbot") and _frame == 1:
		add_child(MissionBot.new())
	if _args.has("inputbot") and _frame == 1:
		var bot := InputBot.new()
		bot.setup(String(_args["inputbot"]))
		add_child(bot)
	if _args.has("balloontest"):
		_balloon_test()
	if _args.has("balloons") and _frame == 3:
		_balloon_show()
	if _args.has("decks"):
		_decks_show()
	if _args.has("gates") and _frame == 3:
		_gates_show()
	if _args.has("gates") and _args["gates"] == "open" and Gates.current != null and _frame > 3:
		for e in map.gate_edges():
			Gates.current.ask_open(e)
	if _args.has("waterfence") and _frame == 3:
		var cross := _find_crossing(LANDING)
		if not cross.is_empty():
			var line := map.fence_line_edges(cross[0], cross[1] + Vector2i(1, 0))
			map.add_fences(line)
			var placed := 0
			var wet := 0
			for e in line:
				if map.edge_hp(e) > 0.0:
					placed += 1
					var cs := map.edge_cells(e)
					if map.is_water(cs[0]) and map.is_water(cs[1]):
						wet += 1
			print("WATERFENCE placed %d of %d sections (%d with water both sides) from (%d, %d) to (%d, %d)" % [placed, line.size(), wet, cross[0].x, cross[0].y, cross[1].x, cross[1].y])
	if _args.has("busfit"):
		_bus_fit()
	if _args.has("stafftest"):
		_staff_test()
	if _args.has("slottest") and _frame == 20:
		_slot_test()
	if _args.has("grasstest"):
		_grass_test()
	if _args.has("seasontest") and _frame == 20:
		_test_script("season_test").run()
		get_tree().quit()
	if _args.has("cleantest"):
		_clean_test()
	if _args.has("fenceinspect") and _frame == 20:
		_fence_inspect_test()
	if _args.has("regioncheck") and _frame == 20:
		_test_script("contain_test").report(String(_args["regioncheck"]))
	if _args.has("swim") and _frame == 14 and Game.player != null:
		# To look at: the walking owner starts out in the nearest deep water.
		var here := map.world_to_cell(Game.player.position)
		var best := ParkMap.NO_CELL
		for dz in range(-40, 41):
			for dx in range(-40, 41):
				var c := here + Vector2i(dx, dz)
				if map.is_water(c) and not map.is_bridge(c) and terrain.cell_height(c) < Game.WATER_LEVEL - 1.6 \
						and (best == ParkMap.NO_CELL or here.distance_squared_to(c) < here.distance_squared_to(best)):
					best = c
		if best != ParkMap.NO_CELL:
			Game.player.position = map.cell_center(best)
			print("SWIM the owner is in the water at cell %s" % best)
	if _args.has("wade") and _frame % 20 == 5:
		# To look at: every dinosaur goes into the water as soon as it can.
		for d in Game.dinosaurs:
			if d.state in [Dinosaur.State.IDLE, Dinosaur.State.WANDER, Dinosaur.State.PATROL, Dinosaur.State.WATCH, Dinosaur.State.INVESTIGATE] and not d.dead:
				d.water_habitat.cooldown = 0.0
				if d.water_habitat.start(d) and not _args.has("wade_said"):
					_args["wade_said"] = true
					print("WADE %s makes for the water at cell %s" % [d.display_name, d.water_habitat.bank])
	if _args.has("flylook") and _frame == 3:
		# To look at: fish in the predators' pond (made bigger) and a Quetzalcoatlus
		# gliding over it. `--flylook=fished`: the pond fished half out first.
		var fx := Game.map_cells / 2
		Game.terrain.apply_brush(Vector2(fx + 10, 25), 6.0, "flatten", 1.0, -2.8)
		if String(_args["flylook"]) == "fished":
			for i in 600:
				Game.fishery.catch_at(Vector2i(fx + 8 + i % 5, 23 + (i / 5) % 5), 4.0)
		var q := BuildTool.spawn_dino("quetzalcoatlus", Vector2i(fx + 18, 34))
		var path: Array[Vector3] = [map.cell_center(Vector2i(fx - 4, 16))]
		q.flight.start(q, path)
		q.flight.step(q, q.flight._span * 0.3, 0.0)
		print("FLYLOOK pond at cell (%d, 25), the Quetzalcoatlus over (%d, %d)" % [fx + 10, q.cell().x, q.cell().y])
	if _args.has("foraylook") and _frame == 3:
		# To look at: a Quetzalcoatlus flying a goat's carcass home to the
		# predators' pond exhibit (Flight "Hunting outside its exhibit").
		var fx := Game.map_cells / 2
		var pen := Vector2i(fx + 14, 30)
		var q := BuildTool.spawn_dino("quetzalcoatlus", pen)
		var goat := Game.livestock.release_grown("goat", pen + Vector2i(30, 2))
		q.position = goat.position
		goat.take_damage(1000.0, q)
		q.foray = pen
		q._fly_home(goat)
		q.flight.step(q, q.flight._span * 0.55, 0.0)
		q._carry_along()
		for f: int in [Animals.S_X, Animals.S_Y, Animals.S_Z]:
			Animals.K.sset(goat.row, f + 3, Animals.K.sget(goat.row, f))   # drawn there, not eased from the ground
		print("FORAYLOOK the Quetzalcoatlus over (%d, %d), %.0f m up" % [q.cell().x, q.cell().y, q.position.y - map.road_y(q.position.x, q.position.z)])
	if _args.has("lurk") and _frame == 3:
		# To look at: a Deinosuchus lying in wait in the predators' pond (made bigger for it).
		# `--lurk=goat`: a goat comes to the bank once it floats, for the lunge.
		var lx := Game.map_cells / 2
		Game.terrain.apply_brush(Vector2(lx + 10, 25), 6.0, "flatten", 1.0, -2.8)
		var croc := BuildTool.spawn_dino("deinosuchus", Vector2i(lx + 14, 30))
		croc.hunger = 0.6
		croc.fish_balance = 10.0
		var wh := croc.water_habitat
		if wh.has_pool(croc):
			# Straight into the middle of the pond, floating.
			var at := Vector2i(lx + 10, 25)
			var best: Vector2i = wh.parent.keys()[0]
			for k: Vector2i in wh.parent:
				if k.distance_squared_to(at) < best.distance_squared_to(at):
					best = k
			wh.bank = best
			while wh.parent.has(wh.bank):
				wh.bank = wh.parent[wh.bank]
			wh.mode = "swim"
			wh.trip_version = wh.version
			croc.position = map.cell_center(best)
			croc.state = Dinosaur.State.SWIM
		_args["lurk_croc"] = croc
		print("LURK a Deinosuchus makes for the pond at cell (%d, 25)" % (lx + 10))
	if _args.has("lurk_croc") and String(_args["lurk"]) == "goat" and not _args.has("lurk_goat"):
		var croc: Dinosaur = _args["lurk_croc"]
		if croc.state == Dinosaur.State.SWIM and croc.water_habitat.path.is_empty():
			var home := map.region_of(croc.water_habitat.bank)
			var here := croc.cell()
			var spot := ParkMap.NO_CELL
			for dz in range(-6, 7):
				for dx in range(-6, 7):
					var c := here + Vector2i(dx, dz)
					if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == home \
							and (spot == ParkMap.NO_CELL or c.distance_squared_to(here) < spot.distance_squared_to(here)):
						spot = c
			if spot != ParkMap.NO_CELL:
				_args["lurk_goat"] = true
				Game.livestock.release_grown("goat", spot)
				print("LURK a goat on the bank at cell %s, frame %d" % [spot, _frame])
	if _args.has("walk") and _frame == 10:
		rig.cycle_mode()
		if _args["walk"] == "first":
			rig.cycle_mode()
	if _args.has("bridges") and _frame == 3:
		# A footbridge and a road bridge on the lake crossings nearest the landing, to look at.
		# `--bridges=N`: the footbridges N cells wide (1 to 4).
		var bw := clampi(int(String(_args["bridges"])), 1, ParkMap.FOOT_WIDTH_MAX)
		var cross := _find_crossing(LANDING)
		if not cross.is_empty():
			map.build_bridge(map.bridge_plan(cross[0], cross[1], ParkMap.BRIDGE_FOOT, false, bw), ParkMap.BRIDGE_FOOT)
			var cross2 := _find_crossing(LANDING, cross[0].y, true)
			if not cross2.is_empty():
				map.build_bridge(map.bridge_plan(cross2[0], cross2[1], ParkMap.BRIDGE_ROAD), ParkMap.BRIDGE_ROAD)
				map.lay_road(_line(cross2[0] - Vector2i(5, 0), cross2[0] - Vector2i(1, 0)))
				map.lay_road(_line(cross2[1] + Vector2i(1, 0), cross2[1] + Vector2i(5, 0)))
				print("BRIDGES foot %s-%s road %s-%s" % [cross[0], cross[1], cross2[0], cross2[1]])
		# Tour track over water on its own bridge.
		var cross3 := _find_crossing(LANDING + Vector2i(0, map.n / 3))
		if not cross3.is_empty() and (cross.is_empty() or absi(cross3[0].y - cross[0].y) > 3):
			var tplan := map.bridge_plan(cross3[0], cross3[1], ParkMap.BRIDGE_TRACK)
			if tplan["problem"] == "":
				map.build_bridge(tplan, ParkMap.BRIDGE_TRACK)
				map.lay_track(_line(cross3[0] - Vector2i(6, 0), cross3[0]))
				map.lay_track(_line(cross3[1], cross3[1] + Vector2i(6, 0)))
				print("BRIDGES track %s-%s" % [cross3[0], cross3[1]])
		# A road with an arched footbridge over it and a path up to each flight of stairs.
		var spot := _dry_spot(-9, 10, -9, 10, 1.0)
		map.lay_road(_line(spot + Vector2i(-8, 0), spot + Vector2i(8, 0)))
		var ba := spot + Vector2i(0, ParkMap.road_lo() - 1)
		var bb := spot + Vector2i(0, ParkMap.road_hi())
		map.build_bridge(map.bridge_plan(ba, bb, ParkMap.BRIDGE_FOOT, false, bw), ParkMap.BRIDGE_FOOT)
		for m in ParkMap.bridge_offsets(ParkMap.BRIDGE_FOOT, bw):
			map.add_paths(_line(spot + Vector2i(m, -9), ba - Vector2i(0, ParkMap.OVER_STAIRS)))
			map.add_paths(_line(bb + Vector2i(0, ParkMap.OVER_STAIRS), spot + Vector2i(m, 9)))
		print("BRIDGES footbridge over a road at %s" % spot)
	if _args.has("litter") and _frame == 3:
		# Litter of every amount on the paths round the landing, to look at.
		var lk := 0
		var scraps := map.litter
		for lz in range(LANDING.y - 2, LANDING.y + 14):
			for lx in range(LANDING.x - 8, LANDING.x + 9):
				if map.path[map.idx(lx, lz)] == 1:
					lk += 1
					scraps[map.idx(lx, lz)] = [0.0, 0.15, 0.3, 0.6, 1.2, 2.5][lk % 6]
		map.set_litter(scraps)
		print("LITTER round cell ", LANDING)
	if _args.has("rocks") and _frame == 3:
		# Every rock shape (rows) in every size (columns) and paths one to four wide, to look at.
		var at := LANDING + Vector2i(22, 10)
		for shape in Rocks.SHAPES:
			var x := 0
			for size in Rocks.SIZES:
				map.add_rock(at + Vector2i(x, shape * 4), shape, size)
				x += 2 + size / 2
		build_tool.tool = "path"
		for w in range(1, BuildTool.PATH_WIDTH_MAX + 1):
			build_tool.path_width = w
			var from := at + Vector2i(28, w * 5 - 5)
			map.add_paths(build_tool._drag_cells(from, from + Vector2i(10, 0)))
		build_tool.path_width = 1
		build_tool.tool = "select"
		print("ROCKS at cell %s" % at)
	_peak_guests = maxi(_peak_guests, Game.visitors.size())
	if _args.has("simtest") and (_frame >= int(_args["simtest"]) or Sim.finished):   # --simtest --ticks=N: Sim ends the run
		_report_day(Game.day)
		print("LEDGER %s (%d days checked)" % ["PASS" if _ledger_bad == 0 and _ledger_days > 0 else ("FAIL" if _ledger_bad > 0 else "NONE"), _ledger_days])
		get_tree().quit()
	if _args.has("savetest"):
		var n := int(_args["savetest"])
		if not _loaded and _frame == n:
			Game.test_state = {"checksum": _checksum()}
			SaveSystem.save("test")
			SaveSystem.load_slot("test", get_tree())
		elif _loaded and _frame >= 600:
			_report_day(Game.day)
			Game.test_state = {}
			get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if menu != null and menu.is_open():
		return   # the menu holds the park still: no speed keys behind it
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return   # typing a name or a question
	if event is InputEventKey and event.pressed and not event.echo:
		var code := (event as InputEventKey).keycode
		# Flying the helicopter, Space climbs.
		# Walking, Space jumps (Matt, 2026-12-12: no pause key there). It pauses in the park view.
		if Keys.hit(code, "pause") and not rig.walking():
			Game.toggle_pause()
		elif Keys.hit(code, "speed_1"):
			Game.set_speed(1.0)
		elif Keys.hit(code, "speed_2"):
			Game.set_speed(2.0)
		elif Keys.hit(code, "speed_3"):
			Game.set_speed(4.0)
		elif Keys.hit(code, "map"):
			hud.toggle_minimap()
		elif Keys.hit(code, "advice"):
			hud.toggle_manager()
		elif Keys.hit(code, "stats"):
			Settings.set_value("show_stats", not Settings.show_stats)
		elif Keys.hit(code, "hide_ui"):
			hud.toggle_interface()
		elif Keys.hit(code, "quick_save"):
			SaveSystem.save(SaveSystem.QUICK)
		elif Keys.hit(code, "quick_load"):
			SaveSystem.load_slot(SaveSystem.QUICK, get_tree())


# --- World setup -------------------------------------------------------------

func _setup_environment() -> void:
	var made := Tex.warm_up()
	if _args.has("simtest") or _args.has("screenshot"):
		print("Textures painted in %d ms" % made)
	env = Environment.new()
	# The sky is a dome mesh (see _add_sky); the background color only shows for a frame.
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.7, 0.85)
	# Ambient light is added by the shaders (sky above, ground bounce below: `hemi`).
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	# A touch more color and contrast than the raw render, then the Living Paleoart
	# grade (one table lookup in this same pass, on every preset).
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	env.adjustment_contrast = 1.06
	env.adjustment_brightness = 1.0
	var grade_ms := Grade.apply(env)
	if DisplayServer.get_name() == "headless":
		print("Grade table in %.1f ms" % grade_ms)
	# Glow only blooms highlights (sun glints on water, lit roofs), it doesn't restyle the image.
	env.glow_intensity = 0.4
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	# Exponential only. Depth fog breaks the final color conversion.
	# The height term (Godot 4.7, compatibility fog_process) is a veil on fragments
	# below fog_height, then max()'d with the distance term. It is not a ray
	# integral, so it cannot build along the ground by itself. Density stays
	# small, and _update_sky turns it off indoors (rooms sit at y = -90).
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_height = 18.0
	env.fog_height_density = 0.0
	env.fog_sun_scatter = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.light_cull_mask = 0xFFFFF & ~Tunnel.LAYER   # not through the ground into a tunnel
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.2
	add_child(sun)
	_add_sky()


## A dome that follows the camera, drawn behind everything by the sky shader.
func _add_sky() -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	sky_dome = MeshInstance3D.new()
	sky_dome.mesh = ball
	sky_dome.material_override = Looks.sky()
	sky_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky_dome.extra_cull_margin = 16000.0
	add_child(sky_dome)


func _apply_settings() -> void:
	_apply_shadows()
	var vp := get_viewport()
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(Settings.msaa, 0, 2)]
	vp.scaling_3d_scale = Settings.render_scale
	env.glow_enabled = Settings.glow > 0
	var vd := Settings.view_distance()
	rig.camera.far = vd * 2.0 + 300.0
	sky_dome.scale = Vector3.ONE * rig.camera.far * 0.9
	RenderingServer.global_shader_parameter_set("surface_detail", float(Settings.detail))
	visuals.set_tree_distance(vd)
	Game.apply_view_distance()
	var water_mat := Looks.water()
	water_mat.set_shader_parameter("detail", 1.0 if Settings.water > 0 else 0.0)
	Looks.terrain().set_shader_parameter("detail", float(Settings.detail))
	_sky_cloud = -1.0


## The sun's shadows from the Shadows setting (and walk mode).
func _apply_shadows() -> void:
	var sh := Settings.shadows
	sun.shadow_enabled = sh > 0
	RenderingServer.directional_shadow_atlas_set_size([1024, 1024, 2048, 4096][clampi(sh, 0, 3)], true)
	sun.directional_shadow_max_distance = [110.0, 110.0, 170.0, 260.0][clampi(sh, 0, 3)]
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if sh >= 3 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# Walking: one unsplit shadow map over a shorter range. Split seams show
	# as dark lines on the ground at eye height, and near shadows come out sharper.
	if rig != null and rig.walking():
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = [50.0, 50.0, 70.0, 90.0][clampi(sh, 0, 3)]
	RenderingServer.directional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][clampi(sh, 0, 3)])


## Sun position and color through the day, dimmed and grayed by the weather;
## warm light at sunrise and sunset. Also drives the shaders' wind and cloud shadows.
func _update_sky(delta: float) -> void:
	var t := Game.day_time
	var ev := Game.events
	var cloud := ev.cloud if ev != null else 0.0
	var storm := ev.storm if ev != null else 0.0
	var flash := ev.flash if ev != null else 0.0
	# The day ends at 22:00 and the next begins at 06:00, with the sun on the
	# other side of the sky. So that nothing snaps (every shadow used to flip
	# in one frame, which read as the view jumping), the sun sets into a short
	# twilight at the end of the day and rises out of it at the start: it sinks
	# toward the horizon and its light fades to nothing, and only then does
	# it change sides. `night` is 1 across the change, 0 for most of the day.
	var night := night_at(t)
	# A reserve's real night (Game.NIGHT_LENGTH): the twilight deepens into
	# dark over its first half minute and lifts over its last.
	var deep := 0.0
	if Game.night_left > 0.0:
		deep = smoothstep(0.0, NIGHT_FADE, Game.NIGHT_LENGTH - Game.night_left) * smoothstep(0.0, NIGHT_FADE, Game.night_left)
	var sun_k := 1.0 - night
	sun.rotation_degrees = sun_rotation(t, night)
	var e := sin(t * PI)
	var golden := 1.0 - smoothstep(0.0, 0.22, t) + smoothstep(0.78, 1.0, t)
	var dim := 1.0 - 0.3 * cloud - 0.4 * storm
	sun.light_energy = ((0.62 + 0.38 * e) * dim + flash * 1.5) * sun_k
	# Warm white at midday (#fff0d8), gold in the first and last hours (#ffc27a).
	# Storm light is violet-gray, not a neutral gray.
	sun.light_color = Color("#fff0d8").lerp(Color("#ffc27a"), golden).lerp(Color(0.78, 0.76, 0.84), cloud)
	var amb := (1.0 - 0.25 * storm) * (0.75 + 0.25 * e) * (1.0 + 0.9 * night) + flash * 1.2
	# Violet-blue from the sky, ochre bounced off the ground. The weights are the
	# scratch prototype's; the targets are those tints. Luminance stays near the old fill.
	var amb_sky := Color(0.62, 0.7, 0.84).lerp(Color(0.5, 0.56, 0.82), 0.6).lerp(Color(0.64, 0.52, 0.56), golden * 0.45).lerp(Color(0.58, 0.56, 0.66), cloud * 0.7)
	var amb_ground := Color(0.5, 0.46, 0.36).lerp(Color(0.56, 0.44, 0.3), 0.6).lerp(Color(0.58, 0.40, 0.24), golden * 0.55)
	if night > 0.0:
		# With the sun gone the sky lights the park. Teal-blue, not gray, and the
		# energy above keeps the twilight readable. Hue only: brightness is `amb`.
		amb_sky = amb_sky.lerp(Color(0.46, 0.56, 0.74), night * 0.8)
		amb_ground = amb_ground.lerp(Color(0.40, 0.38, 0.46), night * 0.8)
	if deep > 0.0:
		# Moonlight: deep teal-blue, never black. night_share still sets how dark.
		amb *= lerpf(1.0, Settings.night_share(), deep)
		amb_sky = amb_sky.lerp(Color(0.42, 0.55, 0.76), deep)
		amb_ground = amb_ground.lerp(Color(0.34, 0.38, 0.48), deep)
	RenderingServer.global_shader_parameter_set("amb_sky", _lin(amb_sky) * 1.15 * amb)
	RenderingServer.global_shader_parameter_set("amb_ground", _lin(amb_ground) * 1.45 * amb)
	var away := -sun.global_basis.z
	away.y = 0.0
	# (The bounce from the side away from the sun goes with the sun: a shorter vector is a weaker fill.)
	RenderingServer.global_shader_parameter_set("fill_dir", (away.normalized() if away.length() > 0.01 else Vector3.FORWARD) * sun_k)
	sun.visible = not Game.indoors   # (hidden, it draws no shadow maps of the park overhead)
	if Game.indoors:
		# Inside a building (Interior, far below the island): no sun, warm lamplight
		# on cream whatever the hour, a little stronger from the door's side.
		RenderingServer.global_shader_parameter_set("amb_sky", _lin(Color(0.86, 0.78, 0.66)) * 1.0)
		RenderingServer.global_shader_parameter_set("amb_ground", _lin(Color(0.72, 0.62, 0.48)) * 1.0)
		RenderingServer.global_shader_parameter_set("fill_dir", Vector3(0.3, 0.0, 0.95).normalized() * 0.5)
	var vd := Settings.view_distance()
	# Distance density is the old one: raising it washes the strategy view, whose
	# rays are long. The height term only veils fragments below 18 m, a few percent
	# on the park and nothing on the sky. Rooms are far below that, so it is off indoors.
	env.fog_density = 0.35 / vd * (1.0 + 4.0 * storm)
	env.fog_height_density = 0.0 if Game.indoors else 0.005 * (1.0 + 2.0 * storm)
	# The fog shader adds the sun's color where the view looks toward it. No second pass.
	env.fog_sun_scatter = 0.0 if Game.indoors or sun_k < 0.05 else 0.22
	# Shader globals: wind picks up with the weather; cloud shadows drift over the land.
	var wind := 0.7 + 0.8 * cloud + 2.2 * storm
	_wind = lerpf(_wind, wind, minf(1.0, delta * 0.5))
	RenderingServer.global_shader_parameter_set("wind_strength", _wind)
	var shadow_k := 0.0 if Settings.effects == 0 else clampf(0.18 + 0.25 * cloud - 0.4 * storm, 0.0, 0.5)
	RenderingServer.global_shader_parameter_set("cloud_shadow", shadow_k)
	if Game.speed > 0.0:
		_cloud_offset += Vector2(0.004, 0.0025) * delta * (1.0 + _wind)
	RenderingServer.global_shader_parameter_set("cloud_offset", _cloud_offset)
	sky_dome.position = rig.camera.global_position
	var sky := Looks.sky()
	sky.set_shader_parameter("sun_dir", sun.global_basis.z)
	sky.set_shader_parameter("sun_glow", sun_k)
	# The sky is only repainted when the weather or light has visibly moved on.
	var mix := cloud * 0.6 + storm * 0.4
	# The sky and fog of the deep night lift a little with a brighter Night setting.
	var dsky := deep * (1.0 - 0.12 * Settings.night_light)
	if absf(mix - _sky_cloud) > 0.02 or absf(golden - _sky_golden) > 0.03 or absf(night - _sky_night) > 0.015 or (night == 0.0) != (_sky_night == 0.0) \
			or absf(dsky - _sky_deep) > 0.015 or (dsky == 0.0) != (_sky_deep == 0.0):
		_sky_deep = dsky
		_sky_cloud = mix
		_sky_golden = golden
		_sky_night = night
		# Storms are violet-gray. The daytime sky is the guide: zenith #4f7aa3,
		# mid #9db8c8, horizon #ecdcbc, cloud tops #f6ead2, cloud shade #9d9ab3.
		var gray := Color(0.50, 0.48, 0.58).lerp(Color(0.34, 0.32, 0.42), storm)
		var top := Color("#4f7aa3").lerp(Color(0.24, 0.34, 0.50), golden * 0.4)
		var mid := Color("#9db8c8").lerp(Color(0.72, 0.62, 0.52), golden * 0.35)
		var horizon := Color("#ecdcbc").lerp(Color(0.98, 0.74, 0.50), golden * 0.55)
		top = top.lerp(gray, mix)
		mid = mid.lerp(gray.lightened(0.08), mix)
		horizon = horizon.lerp(gray.lightened(0.12), mix)
		var cover := clampf(0.36 + 0.5 * cloud + 0.3 * storm, 0.0, 0.95)
		var lit := Color("#f6ead2").lerp(Color(1.0, 0.82, 0.62), golden * 0.55).lerp(gray.lightened(0.28), mix)
		var dark := Color("#9d9ab3").lerp(Color(0.48, 0.40, 0.52), golden * 0.45).lerp(gray.darkened(0.15), mix)
		if night > 0.0:
			# Twilight: a deep teal-blue sky over a last violet band, clouds in shade.
			top = top.lerp(Color(0.08, 0.12, 0.24), night * 0.8)
			mid = mid.lerp(Color(0.14, 0.16, 0.28), night * 0.75)
			horizon = horizon.lerp(Color(0.34, 0.30, 0.44), night * 0.7)
			lit = lit.lerp(Color(0.38, 0.38, 0.50), night * 0.75)
			dark = dark.lerp(Color(0.18, 0.18, 0.28), night * 0.75)
		if dsky > 0.0:
			top = top.lerp(Color(0.03, 0.045, 0.09), dsky)
			mid = mid.lerp(Color(0.04, 0.05, 0.10), dsky)
			horizon = horizon.lerp(Color(0.07, 0.08, 0.14), dsky)
			lit = lit.lerp(Color(0.14, 0.15, 0.22), dsky)
			dark = dark.lerp(Color(0.05, 0.055, 0.09), dsky)
		sky.set_shader_parameter("top_col", top)
		sky.set_shader_parameter("mid_col", mid)
		sky.set_shader_parameter("horizon_col", horizon)
		sky.set_shader_parameter("cloud_lit", lit)
		sky.set_shader_parameter("cloud_dark", dark)
		sky.set_shader_parameter("sun_col", sun.light_color)
		sky.set_shader_parameter("cover", cover)
		env.background_color = horizon
		# Violet-blue away from the sun. fog_sun_scatter warms the view toward it.
		env.fog_light_color = Color(0.64, 0.66, 0.78).lerp(Color(0.86, 0.70, 0.52), golden * 0.25).lerp(gray, mix).lerp(Color(0.28, 0.28, 0.40), night * 0.7).lerp(Color(0.07, 0.08, 0.14), dsky)
		var water := Looks.water()
		water.set_shader_parameter("sky_col", horizon.lerp(top, 0.45))
		water.set_shader_parameter("cloud_col", lit)
		water.set_shader_parameter("cloud_cover", cover)
	rain.emitting = storm > 0.25 and Game.speed > 0.0 and not Game.indoors
	rain.visible = not Game.indoors
	if rain.emitting:
		rain.position = rig.target + Vector3(0, 28, 0)


## How far into the twilight at the day's change the time `t` (0..1) is:
## 0 for all but about five game-seconds either side of it, rising to 1 a
## little before the day ends and staying there until a little after the next
## begins, so the sun has no light left when it changes sides even if a frame
## runs long. Kept short: the park is dark and hard to read in it.
const NIGHT_FADE := 30.0     # game-seconds the reserve's night takes to deepen, and to lift

static func night_at(t: float) -> float:
	return 1.0 - smoothstep(0.005, 0.022, t) + smoothstep(0.978, 0.995, t)


# The sun tops out at 55 degrees, so noon shadows stay long enough to model forms.
# It used to pitch through 90, which flipped it to the evening side as it passed
# overhead. A 55 degree arc never does, so the yaw carries it across the sky
# instead. The 180 degree return to morning is at the wrap, while night_at is 1
# and the light is off. 0.022 matches the end of night_at's morning fade: once
# the light is fully back the sun is already 18 degrees up, not on the horizon.
const SUN_NOON_DEG := 55.0
const SUN_LIT_DEG := 18.0
const SUN_SINK_DEG := 7.0
const SUN_YAW_MORNING := -35.0
const SUN_FULL_T := 0.022

static func sun_rotation(t: float, night: float) -> Vector3:
	var arc := sin(t * PI)
	var lit := smoothstep(sin(SUN_FULL_T * PI), 1.0, arc)
	var elev := lerpf(SUN_LIT_DEG, SUN_NOON_DEG, lit)
	elev = lerpf(elev, SUN_SINK_DEG, night)
	var yaw := lerpf(SUN_YAW_MORNING, SUN_YAW_MORNING + 180.0, t)
	return Vector3(-elev, yaw, 0.0)


static func _lin(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


func _add_water() -> void:
	var size := Game.map_cells * Game.CELL
	var plane := PlaneMesh.new()
	plane.size = Vector2(size + 1200.0, size + 1200.0)
	var mat := Looks.water()
	mat.set_shader_parameter("cells", float(terrain.n))
	mat.set_shader_parameter("cell_size", Game.CELL)
	mat.set_shader_parameter("water_level", Game.WATER_LEVEL - 0.02)
	Looks.terrain().set_shader_parameter("water_level", Game.WATER_LEVEL)
	_update_height_texture()
	terrain.heights_changed.connect(func(_r: Rect2i) -> void: _height_dirty = true)
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(size * 0.5, Game.WATER_LEVEL - 0.02, size * 0.5)
	add_child(mi)


## The water shader reads the terrain's heights from a float texture to color
## deep and shallow water and to put foam on the shore.
func _update_height_texture() -> void:
	_height_dirty = false
	var side := terrain.n + 1
	var img := Image.create_from_data(side, side, false, Image.FORMAT_RF, terrain.heights.to_byte_array())
	if _height_tex == null:
		_height_tex = ImageTexture.create_from_image(img)
		Looks.water().set_shader_parameter("height_tex", _height_tex)
	else:
		_height_tex.update(img)


func _add_rain() -> void:
	var drop := BoxMesh.new()
	drop.size = Vector3(0.05, 1.0, 0.05)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.82, 0.92, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop.material = mat
	rain = CPUParticles3D.new()
	rain.mesh = drop
	rain.amount = 900
	rain.lifetime = 0.8
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = Vector3(45, 1, 45)
	rain.direction = Vector3(0.08, -1, 0)
	rain.spread = 2.0
	rain.gravity = Vector3.ZERO
	rain.initial_velocity_min = 40.0
	rain.initial_velocity_max = 48.0
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.emitting = false
	add_child(rain)


func _add_selection_ring() -> void:
	var mb := MeshBuilder.new()
	mb.add_ring(Vector3.ZERO, 0.88, 1.0, 24, Color(1.0, 0.9, 0.3, 0.9))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	ring = MeshInstance3D.new()
	ring.mesh = mb.commit()
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)


func _update_ring() -> void:
	var obj: Object = Game.selected
	if obj is FencePart and (obj as FencePart).exists():
		ring.visible = true
		ring.position = map.edge_midpoint((obj as FencePart).edge) + Vector3(0, 0.2, 0)
		ring.scale = Vector3(1.6, 1.0, 1.6)
		return
	if obj is Nest:
		var nest := obj as Nest
		ring.visible = nest.exists()
		if ring.visible:
			ring.position = nest.position() + Vector3(0, 0.2, 0)
			ring.scale = Vector3(1.6, 1.0, 1.6) * nest.scale()
		return
	if obj == null or not is_instance_valid(obj) or not (obj is Node3D or obj is Visitor):
		ring.visible = false
		return
	var pos := Game.shown_at(obj)
	var radius := 1.0
	if obj is Dinosaur:
		var d := obj as Dinosaur
		radius = maxf(1.5, 3.2 * d.size() * maxf(1.0, float(d.data["bulk"])))
	elif obj is Vehicle:
		radius = 2.6
	elif obj is Building:
		var b := obj as Building
		pos = b.center()
		radius = maxi(b.size.x, b.size.y) * Game.CELL * 0.75
	elif obj is Visitor and (obj as Visitor).hidden:
		ring.visible = false
		return
	ring.visible = true
	ring.position = pos + Vector3(0, 0.2, 0)
	ring.scale = Vector3(radius, 1.0, radius)


## The demo park's entrance, on the flat landing area the terrain generator leaves.
func _place_entrance() -> void:
	BuildTool.place_entrance(BuildTool.entrance_origin(LANDING))
	var cells: Array[Vector2i] = []
	for z in range(LANDING.y, LANDING.y + 6):
		cells.append(Vector2i(LANDING.x, z))
	map.add_paths(cells)


## The share of a new island's trees that are giants (ParkMap "Giant trees").
const TREE_LINE := 30.0      # m: above it new islands' woods thin out
const TREE_LINE_TOP := 42.0  # m: no tree above it
const GIANT_SHARE := 0.012

func _scatter_trees(seed_value: int) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value + 101
	noise.frequency = 0.06
	var ec := LANDING
	var clearing := _levels_landing()   # only a layout's square is kept clear: a new island's landing has its trees (Matt, 2026-12-13)
	for z in map.n:
		if Loading.part(float(z) / map.n): await Loading.frame()
		for x in map.n:
			var c := Vector2i(x, z)
			if clearing and absi(x - ec.x) < 9 and z < 22:
				continue
			if not map.can_place_tree(c) or terrain.cell_slope(c) > 2.5:
				continue
			if terrain.cell_height(c) < 0.4:
				continue
			# A tree line: woods thin out up a mountain and its peaks are bare.
			if terrain.cell_height(c) > TREE_LINE + (TREE_LINE_TOP - TREE_LINE) * Terrain._hash01(x * 13 + 3, z * 7 + 11):
				continue
			var forest := noise.get_noise_2d(x, z)
			if (forest > 0.2 and randf() < 0.5) or randf() < 0.015:
				map.add_tree(c, false)
	# A few giants stand over the woods (chosen by the cell, not the RNG, so the
	# rest of the island comes out as it did before there were any).
	for z in map.n:
		for x in map.n:
			if map.tree[z * map.n + x] == ParkMap.TREE and Terrain._hash01(x * 17 + 5, z * 31 + 9) < GIANT_SHARE and not map.giant_near(Vector2i(x, z), ParkMap.GIANT_GAP):
				map.tree[z * map.n + x] = ParkMap.TREE_GIANT
	map.trees_changed.emit()


# --- Testing helpers ---------------------------------------------------------

## Every person type, in a standing row and a walking row behind it, for model screenshots.
## The first dry, gentle stretch of ground without paths or buildings that
## covers cells (dx0..dx1, dz0..dz1) around it; its trees are cleared.
func _dry_spot(dx0: int, dx1: int, dz0: int, dz1: int, max_slope := 0.6) -> Vector2i:
	var spot := Vector2i(50, 60)
	for z in range(24 - dz0, map.n - 18 - dz1, 2):
		var found := false
		for x in range(20 - dx0, map.n - 18 - dx1, 2):
			var ok := true
			for dz in range(dz0, dz1):
				for dx in range(dx0, dx1):
					var c := Vector2i(x + dx, z + dz)
					var i := map.idx_v(c)
					if terrain.cell_height(c) < Game.WATER_LEVEL + 0.8 or terrain.cell_slope(c) > max_slope or map.path[i] == 1 or map.road[i] == 1 or map.bld[i] != null or map.water[i] == 1:
						ok = false
						break
				if not ok:
					break
			if ok:
				spot = Vector2i(x, z)
				found = true
				break
		if found:
			break
	for z in range(spot.y + dz0, spot.y + dz1):
		for x in range(spot.x + dx0, spot.x + dx1):
			map.remove_tree(Vector2i(x, z))
	return spot


## --people: every guest type in two rows, standing and walking.
func _people_lineup() -> void:
	var spot := _dry_spot(-2, 18, -4, 4)
	print("PEOPLE at cell ", spot)
	var base := map.cell_center(spot)
	var walkers: Array[MultiMeshInstance3D] = []
	for i in Person.TYPES.size():
		for row in 2:
			var look := Vector4i((i * 5 + row * 3) % Person.GUEST_SHIRTS, (i + row) % Person.PANTS.size(), (i + row * 2) % Person.SKINS.size(), (i * 3 + row) % 6)
			if Person.TYPES[i]["age"] == "Senior":
				look.w = Person.HAIR_GRAY + row
			var mmi := Person.single(i, look)
			var p := base + Vector3(i * 1.1, 0, -row * 2.0)
			p.y = terrain.height_at(p.x, p.z)
			var s := 0.72 if Person.TYPES[i]["age"] == "Child" else 1.0
			mmi.transform = Transform3D(Basis(Vector3.UP, 0.25 if row == 0 else PI * 0.5).scaled(Vector3.ONE * s), p)
			add_child(mmi)
			if row == 1:
				walkers.append(mmi)
			else:
				# The standing row shows the standing poses in turn.
				Person.set_pose(mmi, 0.0, 0.0, i % 8, i % 8)
	var t := 0.0
	get_tree().process_frame.connect(func() -> void:
		t += get_process_delta_time()
		for k in walkers.size():
			# Each in their own way of walking, the children skipping.
			var gait := 1 + k % 7
			if Person.TYPES[k]["age"] == "Child":
				gait |= Person.SEED_SKIP
			Person.set_pose(walkers[k], t * 6.4 + k, 0.42, gait))

## --models[=idle|walk|run|graze|roar|sleep]: one dinosaur model of each
## species side by side, posed but not simulated.
func _model_lineup(mode: String) -> void:
	var spot := _dry_spot(-2, 44, -5, 6, 1.2)
	print("MODELS at cell ", spot)
	for z in range(spot.y - 6, spot.y + 26):
		for x in range(spot.x - 12, spot.x + 56):
			map.remove_tree(Vector2i(x, z))
	var t0 := Time.get_ticks_msec()
	var base := map.cell_center(spot)
	var models: Array[DinoModel] = []
	var k := 0
	for sp: String in Game.SPECIES:
		if _args.has("only") and not sp in String(_args["only"]).split(","):
			continue
		var data: Dictionary = Game.SPECIES[sp]
		var m := DinoModel.new()
		add_child(m)
		m.build(sp, data, k % DinoModel.VARIANTS)
		m.set_size(float(data["scale"]))
		var p := base + Vector3(k * 11.0, 0, 0)
		p.y = terrain.height_at(p.x, p.z)
		m.position = p
		m.rotation.y = float(_args.get("turn", "0.55"))
		m.add_to_group("hit_models")
		models.append(m)
		k += 1
	print("MODELS built in %d ms" % (Time.get_ticks_msec() - t0))
	var t := 0.0
	get_tree().process_frame.connect(func() -> void:
		var dt := get_process_delta_time()
		t += dt
		_pose_models(models, mode, t, dt))


func _pose_models(models: Array[DinoModel], mode: String, t: float, dt: float) -> void:
	for i in models.size():
		var m := models[i]
		match mode:
			"walk":
				m.animate(dt, 1.0, false, 0.0, false)
			"run":
				m.animate(dt, 2.0, false, 0.0, false)
			"graze":
				m.animate(dt, 0.0, true, 0.0, false)
			"sleep":
				m.animate(dt, 0.0, false, 0.0, true)
			"roar":
				if t > 0.5:
					m.roar()
				m.animate(dt, 0.0, false, 0.0, false)
			_:
				m.animate(dt, 0.0, false, 0.5 * sin(t * 0.5 + i), false)


func _fence_rect(p: Vector2i, q: Vector2i) -> void:
	var edges: Array[Vector3i] = []
	edges.append_array(map.fence_line_edges(p, Vector2i(q.x, p.y)))
	edges.append_array(map.fence_line_edges(Vector2i(q.x, p.y), q))
	edges.append_array(map.fence_line_edges(q, Vector2i(p.x, q.y)))
	edges.append_array(map.fence_line_edges(Vector2i(p.x, q.y), p))
	map.add_fences(edges)


func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var c := a
	out.append(c)
	while c != b:
		c += d
		out.append(c)
	return out


## A small working park: two enclosures either side of a main path, guest
## buildings, a ranger station, a lab and hatchery, and a safari loop.
func _build_demo() -> void:
	var cx := Game.map_cells / 2
	terrain.blend_rect(Rect2i(cx - 22, 8, 46, 38), 1.8, 5.0)
	terrain.apply_brush(Vector2(cx - 11, 23), 3.5, "flatten", 1.0, -1.4)
	if not _args.has("drypen"):
		terrain.apply_brush(Vector2(cx + 13, 23), 3.0, "flatten", 1.0, -1.4)
	map.add_paths(_line(Vector2i(cx, 13), Vector2i(cx, 41)))
	var b0 := Vector2i(cx + 2, 18)
	_fence_rect(Vector2i(cx - 18, 18), Vector2i(cx - 2, 38))
	_fence_rect(b0, Vector2i(cx + 18, 38))
	BuildTool.spawn_building("herbivore_feeder", Vector2i(cx - 6, 33))
	if not _args.has("breach"):
		BuildTool.spawn_building("carnivore_feeder", Vector2i(cx + 8, 32))
	BuildTool.spawn_building("viewing_platform", Vector2i(cx - 1, 28))
	BuildTool.spawn_building("viewing_platform", Vector2i(cx + 1, 30))
	BuildTool.spawn_building("food_stand", Vector2i(cx + 1, 14))
	BuildTool.spawn_building("restroom", Vector2i(cx - 2, 14))
	BuildTool.spawn_building("souvenir_shop", Vector2i(cx + 1, 10))
	BuildTool.spawn_building("shelter", Vector2i(cx - 2, 10))
	# North of the service road (below), their garages facing it (2026-12-13:
	# 5 x 3 since they have one; the workshop was on the guest street, where
	# nothing could drive up to its doors).
	_buy_building("ranger_station", Vector2i(cx - 9, 11), false, false, 6)
	_buy_building("maintenance", Vector2i(cx - 16, 11), false, false, 6)
	BuildTool.spawn_building("fossil_lab", Vector2i(cx + 4, 14))
	BuildTool.spawn_building("hatchery", Vector2i(cx + 7, 14))
	# Safari loop: out from the station, through the herbivore enclosure and back.
	BuildTool.spawn_building("tour_station", Vector2i(cx - 2, 40))
	var track: Array[Vector2i] = []
	track.append_array(_line(Vector2i(cx - 3, 40), Vector2i(cx - 14, 40)))
	track.append_array(_line(Vector2i(cx - 14, 39), Vector2i(cx - 14, 30)))
	track.append_array(_line(Vector2i(cx - 13, 30), Vector2i(cx - 3, 30)))
	track.append_array(_line(Vector2i(cx - 3, 31), Vector2i(cx - 3, 39)))
	map.add_tracks(track)
	# A guest street south of the enclosures with one of each newer building.
	map.add_paths(_line(Vector2i(cx + 1, 41), Vector2i(cx + 24, 41)))
	# (The workshop's old place, kept empty so the resort stays where it was.)
	var street := ["drinks_stand", "restaurant", "picnic_area", "garden", "cleaning_hut", "fossil_museum", "", "resort"]
	var sx := cx + 2
	for k in street.size():
		var t: String = street[k]
		var south := k % 2 == 1
		if t == "":
			continue
		var b := _buy_building(t, Vector2i(sx, 42 if south else 39), true, false)
		if b != null and south:
			sx = b.origin.x + b.size.x + 1
	# Landscapers and guest services, by the gate.
	_place_near("landscaping_shed", Vector2i(cx - 4, 11), 8)
	_place_near("guest_office", Vector2i(cx + 3, 8), 8)
	var growth := 0.0 if _args.has("juveniles") else 1.0
	var herd: Array[Dinosaur] = []
	for i in 4:
		herd.append(BuildTool.spawn_dino("edmontosaurus", Vector2i(cx - 12 + i * 2, 26 + (i % 2) * 2), 1.0, growth))
	var allo := BuildTool.spawn_dino("allosaurus", Vector2i(cx + 10, 26), 1.0, growth)
	map.ensure_regions()
	if _args.has("move-entrance"):
		# Re-site the gate west of the main path, facing east, and join it up.
		BuildTool.place_entrance(Vector2i(cx - 9, 8), 1)
		map.add_paths(_line(Vector2i(cx - 6, 9), Vector2i(cx - 1, 9)))
	if _args.has("breach"):
		for z in range(24, 30):
			map.remove_fence(Vector3i(b0.x, z, 1), true)
		allo.hunger = 0.7
	# A service road from the ranger station round the herbivore pen, with a gate into it.
	map.add_roads(_line(Vector2i(cx - 6, 16), Vector2i(cx - 20, 16)))
	map.add_roads(_line(Vector2i(cx - 20, 17), Vector2i(cx - 20, 40)))
	map.add_roads(_line(Vector2i(cx - 19, 28), Vector2i(cx - 16, 28)))
	# A high-security stretch on the herbivore pen's far side, so saves and screenshots include both kinds.
	map.upgrade_fences(map.fence_line_edges(Vector2i(cx - 18, 18), Vector2i(cx - 18, 30)))
	# The roads above are laid as single lines: widen them to four cells.
	map.widen_roads(false)   # a new layout may clear ground for its roads
	map.widen_tracks()
	if _args.has("sick"):
		Events.start_illness(herd[0])


# --- Exercises ----------------------------------------------------------------
# Missions (scripts/missions.gd): a reserve on a fixed island, the owner on
# foot from the start. The title sets Game.pending_mission (or --mission=ID).

## Picks up the mission chosen and makes this park a reserve on its island.
func _take_mission() -> void:
	Game.mission = null
	var id := Game.pending_mission
	Game.pending_mission = ""
	if id == "":
		id = String(_args.get("mission", ""))
	if _loaded or not DevEdits.has("mission", id):
		return
	var def: Dictionary = DevEdits.def_of("mission", id)
	_mission_id = id
	_island = DevEdits.island("mission", id)
	Game.reserve = true
	Game.exercise = null
	_args.erase("exercise")
	_args["cells"] = str(def["cells"])
	if not _args.has("seed"):   # --seed tries another island
		_args["seed"] = str(def["seed"])
	Game.pending_seed = -1


## The dinosaurs, goats and pigs of an island saved from the developer tools,
## where they stood. Their herds are formed afresh. Returns how many.
## A dinosaur from what was saved of it, where it stood: a park's save, or
## the animals the developer tools placed on an island.
func _load_dino(d: Dictionary) -> Dinosaur:
	var pos := Vector3(float(d["x"]), 0, float(d["z"]))
	var dino := BuildTool.spawn_dino(String(d["species"]), map.world_to_cell(pos), float(d.get("genome", 1.0)), float(d.get("growth", 1.0)), int(d["number"]))
	dino.position = Vector3(pos.x, terrain.height_at(pos.x, pos.z), pos.z)
	dino.load_dict(d)
	return dino


func _restore_animals(save: Dictionary) -> int:
	if save.is_empty():
		return 0
	map.ensure_regions()
	var n := 0
	var top := 0
	for d: Dictionary in save.get("dinosaurs", []):
		if bool(d.get("dead", false)):
			continue
		_load_dino(d).band = 0
		top = maxi(top, int(d["number"]))
		n += 1
	Game._dino_counter = maxi(Game._dino_counter, top)
	var stock: Dictionary = save.get("livestock", {})
	if not (stock.get("animals", []) as Array).is_empty():
		Game.livestock.from_dict({"animals": stock["animals"], "counter": stock.get("counter", 0), "bands": stock.get("bands", {})})
		n += Game.livestock.animals.size()
	return n


func _build_mission() -> void:
	var ms := Missions.new()
	add_child(ms)
	Game.mission = ms
	# Animals placed by hand on the island in the developer tools take the
	# place of the usual stocking (Matt, 2026-12-12).
	var placed := _restore_animals(_island) > 0
	ms.setup(_mission_id, LANDING, _dev_mode == "edit", placed)
	if ms.goal == ParkMap.NO_CELL and ms.stray == null:
		print("MISSION %s start %s" % [_mission_id, str(ms.spawn)])
		return
	if ms.stray != null:
		print("MISSION %s start %s stray %s at %s, %.0f m away" % [_mission_id, str(ms.spawn), ms.stray.display_name, str(ms.stray.cell()), Vector2(ms.spawn).distance_to(Vector2(ms.stray.cell())) * Game.CELL])
		return
	print("MISSION %s start %s goal %s at %.1f m, %.0f m away" % [_mission_id, str(ms.spawn), str(ms.goal), ms.goal_pos.y, Vector2(ms.spawn).distance_to(Vector2(ms.goal)) * Game.CELL])


# Scenarios (scripts/exercises.gd). The menu sets Game.pending_exercise and
# reloads the scene; the island is made from the exercise's size and seed,
# then _build_exercise lays the park out and hands over to an Exercises node.

## Picks up the exercise chosen in the menu (or --exercise=ID) and sets the
## island's size and seed from it. A loaded save brings its own.
## Whether a park laid out by script at the landing levels a square there
## for its layout (`Terrain.level_landing`): the test park (--demo), the
## starter park (--scratch), the showcase builder and exercises, so their
## layouts and the tests on them stand as they were. It is part of the
## layout, not of the island: there is one island generator and it makes no
## square (Matt, 2026-12-13), so every new park, reserve and mission has the
## ground as the island made it. Called before the map is surveyed and the
## trees grow (the survey lifts the shore's corners, the trees read the
## slope), which is why main asks and not each layout.
func _levels_landing() -> bool:
	return _args.has("demo") or _args.has("scratch") or _args.has("exercise") or _args.has("makeshowcase")


func _take_exercise() -> void:
	Game.exercise = null
	var id := Game.pending_exercise
	Game.pending_exercise = ""
	if id == "":
		id = String(_args.get("exercise", ""))
	_args.erase("exercise")
	if _loaded or not DevEdits.has("exercise", id):
		return
	var def: Dictionary = DevEdits.def_of("exercise", id)
	_args["exercise"] = id
	_args["cells"] = str(def["cells"])
	_args["seed"] = str(def["seed"])


func _build_exercise(id: String) -> void:
	var def: Dictionary = DevEdits.def_of("exercise", id)
	var r := Game.research
	var unlock: Array = def.get("unlock", [])
	if unlock.has("all"):
		r.unlock_all()
	else:
		for t: String in unlock:
			r.unlocked[t] = true
		r.unlocked_changed.emit()
	var genome: Dictionary = def.get("genome", {})
	for sp: String in genome:
		r.genome[sp] = float(genome[sp])
		# A decoded genome in an exercise comes with its embryology done.
		if r.can_hatch(sp) and Game.embryo_for(sp) != "":
			r.studied[Game.embryo_for(sp)] = true
	for step: Array in def["layout"]:
		_exercise_step(step)
	map.widen_roads(false)   # a new layout may clear ground for its roads
	map.widen_tracks()
	map.ensure_regions()
	Game.entrance_fee = int(def.get("fee", Game.START_FEE))
	var prices: Dictionary = def.get("prices", {})
	for t: String in prices:
		Game.set_type_price(t, int(prices[t]))
	# The park's usual objectives (and their rewards) are not part of an exercise.
	for o in Game.OBJECTIVES:
		Game.events.completed[o["id"]] = true
	var guests := int(def.get("guests", 0))
	while Game.visitors.size() < guests and ParkSim.entrance_open():
		ParkSim.spawn_party(Party.roll())
	Game.money = int(def["money"])
	Game.finance_today = {}
	var ex := Exercises.new()
	add_child(ex)
	Game.exercise = ex
	if _dev_mode == "edit":
		_edit_exercise(ex, id)
	else:
		ex.start(id)


## Developer tools: the exercise's park open to build on, paused, with every
## project unlocked and money to spend; nothing is judged.
func _edit_exercise(ex: Exercises, id: String) -> void:
	ex.start(id, true)
	Game.research.unlock_all()
	Game.money = maxi(Game.money, 10000000)
	Game.set_speed(0.0)


## One layout step of an exercise; x is relative to the island's middle column
## (the landing place), z is counted from the south shore.
func _exercise_step(s: Array) -> void:
	var cx := LANDING.x
	match String(s[0]):
		"kit":
			for k: Array in Exercises.KITS[s[1]]:
				_exercise_step(k)
		"flat":
			terrain.blend_rect(Rect2i(cx + int(s[1]), int(s[2]), int(s[3]) - int(s[1]), int(s[4]) - int(s[2])), 1.8, 5.0)
		"pond":
			terrain.apply_brush(Vector2(cx + float(s[1]), float(s[2])), float(s[3]), "flatten", 1.0, -1.4)
		"entrance":
			_place_entrance()
		"path":
			map.add_paths(_line(Vector2i(cx + int(s[1]), int(s[2])), Vector2i(cx + int(s[3]), int(s[4]))))
		"road":
			map.add_roads(_line(Vector2i(cx + int(s[1]), int(s[2])), Vector2i(cx + int(s[3]), int(s[4]))))
		"fence":
			_fence_rect(Vector2i(cx + int(s[1]), int(s[2])), Vector2i(cx + int(s[3]), int(s[4])))
		"gap":
			# A destroyed stretch of the north-south fence line at x, from z0 to z1.
			for z in range(int(s[2]), int(s[3])):
				map.remove_fence(Vector3i(cx + int(s[1]), z, 1), true)
		"b":
			if _buy_building(String(s[1]), Vector2i(cx + int(s[2]), int(s[3])), s.size() < 5 or bool(s[4]), false) == null:
				print("EXERCISE could not place ", s)
		"dino":
			map.ensure_regions()
			var n := int(s[4]) if s.size() > 4 else 1
			for i in n:
				var c := map.nearest_walkable(Vector2i(cx + int(s[2]) + (i % 3) * 2, int(s[3]) + (i / 3) * 2))
				var d := BuildTool.spawn_dino(String(s[1]), c, 1.0, float(s[5]) if s.size() > 5 else 1.0)
				if s.size() > 6:
					d.hunger = float(s[6])
		_:
			push_error("Unknown exercise step %s" % [s])


func _restore_exercise(save: Dictionary) -> void:
	var d: Dictionary = save.get("exercise", {})
	if d.is_empty() or not DevEdits.has("exercise", String(d.get("id", ""))):
		return
	var ex := Exercises.new()
	add_child(ex)
	Game.exercise = ex
	ex.from_dict(d)
	if ex.status != "editing":
		return
	if _dev_mode == "edit":
		_edit_exercise(ex, ex.id)
		return
	# An island saved from the developer tools, played: it starts over from
	# the exercise's own money, ticket and prices.
	var def := ex.def
	Game.money = int(def["money"])
	Game.finance_today = {}
	Game.entrance_fee = int(def.get("fee", Game.START_FEE))
	var prices: Dictionary = def.get("prices", {})
	for t: String in prices:
		Game.set_type_price(t, int(prices[t]))
	Game.set_speed(1.0)
	ex.start(ex.id)


## --exercisetest: each exercise in turn is set up (checked, its goal
## evaluated), saved and loaded (state compared), then failed by running out
## of time and won by making its goal true.
func _exercise_test() -> void:
	var s := Game.test_state
	if not s.has("ids"):
		if _frame == 5:
			Game.test_state = {"ids": Exercises.LIST.keys(), "i": 0, "notes": [], "ok": true}
			Game.pending_exercise = String(Exercises.LIST.keys()[0])
			get_tree().reload_current_scene.call_deferred()
		return
	if _frame != 30:
		return
	var ids: Array = s["ids"]
	var id := String(ids[int(s["i"])])
	var ex := Game.exercise
	if not _loaded:
		var lines: Array = ex.progress_lines() if ex != null else []
		if ex != null:
			ex.evaluate(1.0)
		var placed := 0
		for step: Array in Exercises.LIST[id]["layout"]:
			if step[0] == "b":
				placed += 1
		var ok: bool = ex != null and ex.id == id and ex.status == "running" and map.in_bounds(map.entrance_cell) \
			and Game.buildings.size() > placed and not lines.is_empty() and ex.goal_line() != "" and map.n == int(Exercises.LIST[id]["cells"])
		s["setup"] = "set up %s (%d cells, %d buildings, %d dinosaurs, $%d; goal line: %s)" % [ok, map.n, Game.buildings.size(), Game.dinosaurs.size(), Game.money, ex.goal_line() if ex != null else "-"]
		s["setup_ok"] = ok
		s["snap"] = [ex.id, ex.status, ex.riders, ex.fired.size(), Game.buildings.size(), Game.dinosaurs.size()] if ex != null else []
		SaveSystem.save("extest")
		SaveSystem.load_slot("extest", get_tree())
		return
	var snap: Array = [ex.id, ex.status, ex.riders, ex.fired.size(), Game.buildings.size(), Game.dinosaurs.size()] if ex != null else []
	var kept: bool = ex != null and snap == s["snap"]
	var failed := false
	var won := false
	var why := ""
	if ex != null:
		Game.day = int(ex.def["days"]) + 1
		ex.evaluate(1.0)
		failed = ex.status == "lost"
		why = ex.reason
		Game.day = 1
		ex.status = "running"
		ex.hold_t = 0.0
		ex.test_force_win()
		ex.evaluate(1.0)
		ex.evaluate(float(ex.def.get("hold", 0.0)) + 1.0)
		won = ex.status == "won"
	var ok: bool = s["setup_ok"] and kept and failed and won
	s["ok"] = s["ok"] and ok
	(s["notes"] as Array).append("%s %s: %s; saved and loaded %s; failed %s (%s); won %s" % [id, "ok" if ok else "FAILED", s["setup"], kept, failed, why, won])
	s["i"] = int(s["i"]) + 1
	if int(s["i"]) < ids.size():
		Game.pending_exercise = String(ids[int(s["i"])])
		get_tree().reload_current_scene.call_deferred()
		return
	for line: String in s["notes"]:
		print("  ", line)
	print("EXERCISETEST %s (%d exercises)" % ["PASS" if s["ok"] else "FAIL", ids.size()])
	Game.test_state = {}
	get_tree().quit()


## --balloons (with --demo): a Balloon Ride beside a new path off the main
## one, its balloon already up and circling, to look at.
func _balloon_show() -> void:
	var cx := LANDING.x
	map.add_paths(_line(Vector2i(cx + 1, 12), Vector2i(cx + 16, 12)))
	var size := Building.footprint("balloon_field", 0)
	var o := ParkMap.first_in_rings(Vector2i(cx + 9, 8), 7, func(at: Vector2i) -> bool: return map.footprint_ok(at, size) and map.footprint_touches_path(at, size))
	if o != ParkMap.NO_CELL:
		var field := BuildTool.spawn_building("balloon_field", o)
		var spare := BuildTool.spawn_building("balloon_field", o + Vector2i(5, 0)) if map.footprint_ok(o + Vector2i(5, 0), size) else null
		var bl: Balloon = field.get_node("Balloon")
		bl.show_flight()
		print("BALLOONS field at cell (%d, %d), second %s, balloon over cell (%d, %d)" % [o.x, o.y, spare != null, floori(bl.position.x / Game.CELL), floori(bl.position.z / Game.CELL)])
		if not _args.has("cam"):
			rig.target = bl.eye() + Vector3(0, 2.0, 0)
			rig.lift = rig.target.y - terrain.height_at(rig.target.x, rig.target.z)
			rig.set_view(2.5, 0.25, 30.0)


## --balloontest (with --demo): a Balloon Ride off a new path near the gate;
## a party is sent to it and must board, be flown out over the dinosaurs,
## pay, come down more thrilled than it went up, and say so.
func _balloon_test() -> void:
	var s := Game.test_state
	var cx := LANDING.x
	if _frame == 20:
		Game.research.unlock_all()
		map.add_paths(_line(Vector2i(cx + 1, 12), Vector2i(cx + 16, 12)))
		var field: Building = null
		var size := Building.footprint("balloon_field", 0)
		var o := ParkMap.first_in_rings(Vector2i(cx + 9, 8), 7, func(at: Vector2i) -> bool: return map.footprint_ok(at, size) and map.footprint_touches_path(at, size))
		if o != ParkMap.NO_CELL:
			field = BuildTool.spawn_building("balloon_field", o)
		var info := Party.roll()
		while (info["ages"] as Array).size() < 2:
			info = Party.roll()
		var party := ParkSim.spawn_party(info)
		for v in party.members:
			v.excitement = 0.0
			v.cash = 500 if v == party.leader else 0
		party.leader.state = Visitor.S.WALK
		var going := field != null and party.leader._go_to(field)
		# The park's owner (walk mode) steps into the basket too.
		if field != null:
			Game.player._use(field)
		Game.test_state = {"field": field, "party": party, "going": going, "rev": field.revenue if field != null else 0, "t": 0.0, "board": -1.0, "land": -1.0, "alt": 0.0, "pl_alt": 0.0}
		Game.set_speed(4.0)
	elif _frame > 20 and s.has("party"):
		s["t"] = float(s["t"]) + Game.sim_dt(get_process_delta_time())
		var party: Party = s["party"]
		var field: Building = s["field"]
		var lead := party.leader
		for v in party.members:
			v.hunger = 0.0
			v.thirst = 0.0
			v.bladder = 0.0
			v.energy = 1.0
		var bl: Balloon = field.get_node("Balloon") if field != null else null
		if bl != null:
			s["alt"] = maxf(float(s["alt"]), bl._alt)
			if Game.player.busy == "view":
				s["pl_alt"] = maxf(float(s["pl_alt"]), Game.player.eye().y - field.position.y)
			if bl.riders.has(lead) and float(s["board"]) < 0.0:
				s["board"] = lead.excitement
				s["aboard"] = bl._aboard()
				var seats_match := true
				for i in mini(party.members.size(), bl.PASSENGER_SPOTS.size()):
					var member := party.members[i]
					if i >= bl._passengers.size():
						seats_match = false
						break
					var body := bl._passengers[i]
					seats_match = seats_match and body.multimesh.mesh == Person.meshes()[member.variant] \
							and body.get_meta("look") == member.look and body.scale.is_equal_approx(member.body_scale)
				s["seats_match"] = seats_match
		var landed: bool = lead.thoughts.has("balloon")
		if landed and float(s["land"]) < 0.0:
			s["land"] = lead.excitement
		if landed or float(s["t"]) > 500.0:
			var all_thought := true
			for v in party.members:
				all_thought = all_thought and v.thoughts.has("balloon")
			var paid: int = field.revenue - int(s["rev"]) if field != null else 0
			var ok: bool = s["going"] and float(s["board"]) >= 0.0 and landed and s.get("seats_match", false) and all_thought and float(s["land"]) > float(s["board"]) + 0.05 \
				and paid >= field.price * party.members.size() and float(s["alt"]) >= 20.0 and bl.flights >= 1 and float(s["pl_alt"]) >= 20.0 and Game.player.busy == ""
			print("BALLOONTEST %s (party of %d went %s, boarded %s with %d aboard, rose to %.0f m, landed after %.0f s; excitement %.2f -> %.2f; all thought so %s; paid $%d; the player rode up to %.0f m and is down %s)" % [
				"PASS" if ok else "FAIL", party.members.size(), s["going"], float(s["board"]) >= 0.0, int(s.get("aboard", 0)), s["alt"], s["t"], s["board"], s["land"], all_thought, paid, s["pl_alt"], Game.player.busy == ""])
			Game.test_state = {}
			get_tree().quit()


# --- From-scratch economy test ------------------------------------------------
# A scripted player builds a modest starter park on a new map, paying full price
# for everything (including terraforming), then hatches Edmontosaurus as money
# allows. This, not the free --demo park, is what the economy is tuned against.

func _pay(amount: int, category := "Construction") -> bool:
	if Game.spend(amount, category, true):
		_scratch_spent += amount
		return true
	return false


func _buy_paths(cells: Array[Vector2i]) -> void:
	var ok: Array[Vector2i] = []
	for c in cells:
		if map.can_place_path(c):
			ok.append(c)
	if _pay(ok.size() * Game.COST_PATH):
		map.add_paths(ok)


func _buy_fence_rect(p: Vector2i, q: Vector2i) -> void:
	var edges: Array[Vector3i] = []
	for pair: Array in [[p, Vector2i(q.x, p.y)], [Vector2i(q.x, p.y), q], [q, Vector2i(p.x, q.y)], [Vector2i(p.x, q.y), p]]:
		for e in map.fence_line_edges(pair[0], pair[1]):
			if map.can_place_fence(e):
				edges.append(e)
	if _pay(edges.size() * Game.COST_FENCE):
		map.add_fences(edges)


## Terraforming, charged like the brush tool: $10 per step, a step moving about 3 m of height in total.
func _buy_terrain(edit: Callable) -> void:
	var before := terrain.heights.duplicate()
	edit.call()
	var moved := 0.0
	for i in before.size():
		moved += absf(terrain.heights[i] - before[i])
	_pay(ceili(moved / 3.0) * Game.COST_TERRAIN)


## Buys a building at the first valid spot near `want`.
## The nearest clear place to `want` for a building of `type` (its origin).
func _free_spot(type: String, want: Vector2i, needs_path: bool) -> Vector2i:
	var size := Building.footprint(type, 0)
	for radius in 4:
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				var o := want + Vector2i(dx, dz)
				if maxi(absi(dx), absi(dz)) == radius and map.footprint_ok(o, size) and (not needs_path or map.footprint_touches_path(o, size)):
					return o
	return ParkMap.NO_CELL


func _buy_building(type: String, want: Vector2i, needs_path := true, pay := true, reach := 4) -> Building:
	if pay and not Game.research.is_unlocked(type):
		print("SCRATCH %s is not unlocked yet" % type)
		return null
	# A building with a garage is turned so its vehicles can drive in (Garage),
	# where any turn allows it; otherwise as before.
	var garage: bool = Game.BUILDINGS[type].has("garage")
	for pass_k in (2 if garage else 1):
		for radius in reach:
			for dz in range(-radius, radius + 1):
				for dx in range(-radius, radius + 1):
					if maxi(absi(dx), absi(dz)) != radius:
						continue
					var o := want + Vector2i(dx, dz)
					for r in (4 if garage and pass_k == 0 else 1):
						var size := Building.footprint(type, r)
						if not map.footprint_ok(o, size):
							continue
						if needs_path and not map.footprint_touches_path(o, size):
							continue
						if garage and pass_k == 0 and not Garage.site_ok(type, o, r):
							continue
						if not pay or _pay(int(Game.BUILDINGS[type]["cost"])):
							return BuildTool.spawn_building(type, o, r)
						return null
	print("SCRATCH could not place ", type)
	return null


func _build_scratch() -> void:
	var cx := LANDING.x
	BuildTool.place_entrance(BuildTool.entrance_origin(LANDING))
	# Level a site north of the gate and dig a pond for the herd.
	_buy_terrain(func() -> void: terrain.blend_rect(Rect2i(cx - 20, 8, 34, 26), 1.6, 4.0))
	_scratch_pen = Vector2i(cx - 10, 20)
	_buy_terrain(func() -> void: terrain.apply_brush(Vector2(_scratch_pen.x - 3, _scratch_pen.y + 4), 3.0, "flatten", 1.0, -1.4))
	_buy_paths(_line(Vector2i(cx, LANDING.y + 1), Vector2i(cx, 32)))
	# One 20 x 20 enclosure west of the path: room for 8 Edmontosaurus.
	_buy_fence_rect(Vector2i(cx - 21, 11), Vector2i(cx - 1, 31))
	_buy_building("herbivore_feeder", _scratch_pen + Vector2i(4, -4), false)
	_buy_building("hatchery", Vector2i(cx + 3, 10), false)
	_buy_building("park_hq", Vector2i(cx + 8, 12), false)   # free: the investors' (and needed to open)
	_buy_building("food_stand", Vector2i(cx + 1, 14))
	_buy_building("restroom", Vector2i(cx + 1, 18))
	if not _args.has("noplatform"):
		_buy_building("viewing_platform", Vector2i(cx - 1, 22) + Vector2i(1, 0))
	_buy_building("drinks_stand", Vector2i(cx + 1, 16))
	_buy_building("picnic_area", Vector2i(cx + 1, 20))
	print("SCRATCH starter park cost $%d" % _scratch_spent)


func _scratch_step() -> void:
	var r := Game.research
	for sp: String in r.hatchlings.duplicate():
		if r.take_ready(sp):
			var c := map.nearest_walkable(_scratch_pen + Vector2i(randi_range(-4, 4), randi_range(-4, 4)))
			BuildTool.spawn_dino(sp, c, float(r.genome[sp]), 0.0)
	var herd := 0
	for d in Game.dinosaurs:
		if not d.dead:
			herd += 1
	herd += r.eggs.size() + r.hatchlings.size()
	# Park development, cheapest first, keeping a reserve for the herd.
	if r.project.is_empty():
		for id: String in ["sanitation", "medical", "engineering", "guest_services", "catering", "hospitality"]:
			if not r.unlocked.has(id):
				if r.project_problem(id) == "" and Game.money > int(Game.TECH[id]["cost"]) + 20000:
					r.start_project(id)
				break
	# A sensible player adds cleaners and mechanics once the herd is in.
	if Game.day >= 2 and r.is_unlocked("cleaning_hut") and Game.count_buildings("cleaning") == 0 and Game.money > 30000:
		_buy_building("cleaning_hut", Vector2i(LANDING.x + 1, 24))
	if Game.day >= 2 and r.is_unlocked("first_aid") and Game.count_buildings("clinic") == 0 and Game.money > 30000:
		_buy_building("first_aid", Vector2i(LANDING.x + 1, 26))
	if Game.day >= 2 and r.is_unlocked("maintenance") and Game.count_buildings("maintenance") == 0 and Game.money > 40000:
		_buy_building("maintenance", Vector2i(LANDING.x + 4, 28), false)
	# ...and landscapers before the verges grow long, and guest services to read the feedback.
	if Game.day >= 2 and r.is_unlocked("landscaping_shed") and Game.count_buildings("landscaping") == 0 and Game.money > 30000:
		_buy_building("landscaping_shed", Vector2i(LANDING.x + 1, 27))
	if Game.day >= 3 and r.is_unlocked("guest_office") and Game.count_buildings("guest_services") == 0 and Game.money > 30000:
		_buy_building("guest_office", Vector2i(LANDING.x - 1, 9))
	if Game.day >= 4 and r.is_unlocked("resort") and Game.count_buildings("resort") == 0 and Game.money > 150000:
		_buy_building("resort", Vector2i(LANDING.x + 2, 31))
	# Keep $15k in reserve; grow the herd to what the enclosure can hold.
	if herd < 8 and Game.money > 6000 + 15000 and r.hatch_problem("edmontosaurus") == "":
		r.hatch("edmontosaurus")


## Sends dig teams and hatches whatever the labs unlock, releasing hatchlings
## into the herbivore enclosure.
func _research_test_step() -> void:
	var r := Game.research
	var sites: Array = Game.DIG_SITES.keys()
	if r.expeditions.size() < Research.MAX_EXPEDITIONS:
		r.send(sites[(r.completed + r.expeditions.size()) % sites.size()])
	for sp: String in Game.SPECIES:
		if sp != "edmontosaurus" and r.hatch_problem(sp) == "" and Game.species_on_show().get(sp, false) == false and r.ready_count(sp) == 0:
			var incubating := false
			for egg in r.eggs:
				if egg["species"] == sp:
					incubating = true
			if not incubating:
				r.hatch(sp)
	for sp: String in r.hatchlings.duplicate():
		if r.take_ready(sp):
			var carn: bool = Game.SPECIES[sp]["diet"] == "carnivore"
			var c := Vector2i(Game.map_cells / 2 + (8 if carn else -8) + randi_range(-3, 3), 28 + randi_range(-3, 3))
			BuildTool.spawn_dino(sp, map.nearest_walkable(c), float(r.genome[sp]), 0.0)


## --bench: times the work that grows with the map (printed in milliseconds).
## --buildings: every building type in two rows facing a path, to look at.
func _building_row() -> void:
	var spot := _dry_spot(-2, 50, -2, 33, 1.2)
	terrain.blend_rect(Rect2i(spot.x - 2, spot.y - 2, 52, 35), 1.8, 5.0)
	var x := spot.x
	var z := spot.y
	var list: Array = []
	for t: String in Game.BUILDINGS:
		list.append([t, VenueDesign.DEFAULT])
		if VenueDesign.themed(t):
			for theme: String in VenueDesign.THEMES:
				if theme != VenueDesign.DEFAULT:
					list.append([t, theme])
	for item: Array in list:
		var t: String = item[0]
		var s: Vector2i = Game.BUILDINGS[t]["size"]
		if x + s.x > spot.x + 48:
			x = spot.x
			z += 11
		var b := BuildTool.spawn_building(t, Vector2i(x, z + 8 - s.y), 0, item[1])
		var at := b.center()
		print("BUILDINGS %s at cell (%d, %d)" % [t if item[1] == VenueDesign.DEFAULT else "%s/%s" % [t, item[1]], floori(at.x / Game.CELL), floori(at.z / Game.CELL)])
		x += s.x + 1
	for row in 2:
		map.add_paths(_line(Vector2i(spot.x, spot.y + 8 + row * 11), Vector2i(spot.x + 48, spot.y + 8 + row * 11)))
	# Clear the trees in front too, where the camera looks from.
	for tz in range(spot.y - 2, mini(map.n, spot.y + 40)):
		for tx in range(spot.x - 4, mini(map.n, spot.x + 54)):
			map.remove_tree(Vector2i(tx, tz))


## --buildingtris: builds each building type's model and prints its triangles.
func _building_tris() -> void:
	var total := 0
	for t: String in Game.BUILDINGS:
		var b := Building.new()
		b.type = t
		b.data = Game.BUILDINGS[t]
		var m := b._make_mesh()
		var n := 0
		for s in m.get_surface_count():
			var indices := m.surface_get_array_index_len(s)
			n += (indices if indices > 0 else m.surface_get_array_len(s)) / 3
		b.free()
		total += n
		print("BUILDINGTRIS %-18s %5d" % [t, n])
	print("BUILDINGTRIS total %d" % total)
	get_tree().quit.call_deferred()


## --vehicles: one still model of each vehicle kind, 5 cells apart along a
## road with a path beside it, for model and ground screenshots.
func _vehicle_row() -> void:
	var spot := _dry_spot(-4, 24, -4, 6, 1.0)
	terrain.blend_rect(Rect2i(spot.x - 4, spot.y - 4, 30, 12), 1.8, 5.0)
	for tz in range(spot.y - 6, mini(map.n, spot.y + 30)):
		for tx in range(spot.x - 6, mini(map.n, spot.x + 30)):
			map.remove_tree(Vector2i(tx, tz))
	map.add_roads(_line(Vector2i(spot.x - 2, spot.y), Vector2i(spot.x + 21, spot.y)))
	map.add_roads(_line(Vector2i(spot.x + 8, spot.y + 1), Vector2i(spot.x + 8, spot.y + 4)))
	map.add_paths(_line(Vector2i(spot.x - 2, spot.y + 2), Vector2i(spot.x + 21, spot.y + 2)))
	map.add_tracks(_line(Vector2i(spot.x - 2, spot.y - 2), Vector2i(spot.x + 21, spot.y - 2)))
	map.add_tracks(_line(Vector2i(spot.x + 14, spot.y - 3), Vector2i(spot.x + 14, spot.y - 5)))
	var turn := float(_args.get("turn", "1.1"))
	var k := 0
	for kind: String in ["ranger", "maintenance", "tour", "bus"]:
		var mi := Vehicle._model(kind, Vehicle.driver_profile(kind))
		var c := Vector2i(spot.x + k * 5, spot.y)
		var p := map.cell_center(c)
		mi.position = Vector3(p.x, map.ground_y(p.x, p.z), p.z)
		mi.rotation.y = turn
		add_child(mi)
		k += 1
	# The paramedics' buggy, with its driver.
	var buggy := MeshInstance3D.new()
	var bm := MeshBuilder.new()
	bm.add_art("medic_buggy", Transform3D.IDENTITY)
	var plan := Seating.plan("medic")
	var who := NpcProfile.new(Person.TYPE_DRIVER)
	Person.bake(bm, Transform3D(Basis(), (plan["driver"] as Vector3) + (plan["sit"] as Vector3)), who.variant, who.look, true, plan["reach"])
	buggy.mesh = bm.commit()
	var bp := map.cell_center(Vector2i(spot.x + k * 5, spot.y))
	buggy.position = Vector3(bp.x, map.ground_y(bp.x, bp.z), bp.z)
	buggy.rotation.y = turn
	add_child(buggy)
	# The Security Post's cart, with its officer.
	var cart := MeshInstance3D.new()
	var cm := MeshBuilder.new()
	cm.add_art("security_cart", Transform3D.IDENTITY)
	var officer := NpcProfile.new(Person.TYPE_GUARD)
	Person.bake(cm, Transform3D(Basis(), (plan["driver"] as Vector3) + (plan["sit"] as Vector3)), officer.variant, officer.look, true, plan["reach"])
	cart.mesh = cm.commit()
	var cp := map.cell_center(Vector2i(spot.x + k * 5 + 4, spot.y))
	cart.position = Vector3(cp.x, map.ground_y(cp.x, cp.z), cp.z)
	cart.rotation.y = turn
	add_child(cart)
	print("VEHICLES at cell (%d, %d)" % [spot.x, spot.y])


## --vehicletris: builds each vehicle kind's model and prints its triangles.
func _vehicle_tris() -> void:
	for k: String in ["ranger", "maintenance", "tour", "bus"]:
		var body := Vehicle._model(k, Vehicle.driver_profile(k))
		var n := 0
		for instance: MeshInstance3D in [body, body.get_child(0)]:
			var m := instance.mesh as ArrayMesh
			for s in m.get_surface_count():
				var indices := m.surface_get_array_index_len(s)
				n += (indices if indices > 0 else m.surface_get_array_len(s)) / 3
		body.free()
		print("VEHICLETRIS %-12s %5d" % [k, n])
	get_tree().quit.call_deferred()


func _bench() -> void:
	var t := Time.get_ticks_usec()
	map._regions_dirty = true
	map.ensure_regions()
	var regions := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	map.tree_dirty_all = true
	map.fence_dirty_all = true
	visuals._rebuild_trees()
	var trees := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	visuals._rebuild_fences()
	var fences := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	map.rebuild_all()
	var graphs := (Time.get_ticks_usec() - t) / 1000.0
	print("BENCH cells=%d regions=%.1f trees=%.1f fences=%.1f graphs=%.1f ms" % [map.n, regions, trees, fences, graphs])


## Staff employed per kind, the grass and the gardens (staff, landscapers).
func _staff_checksum() -> String:
	var hired: Array[String] = []
	for k in Staff.kinds():
		hired.append(str(Game.staff.employed(k)))
	var grass := 0.0
	for b in Game.staff.grounds.n * Game.staff.grounds.n:
		grass += Game.staff.grounds.length(b)
	return "staff=%s grass=%.2f gardens=%d manager=%s/%d " % [",".join(hired), grass, Game.staff.grounds.tended_at.size(), Game.manager.person_name, Game.manager.dismissed.size()]


## Only at the end of a test run or across a save. Sort dictionary keys and
## compare numbers as JSON reads them (e.g. a press entry's day loads as a float).
func _saved_hash(value: Variant) -> int:
	return hash(JSON.parse_string(JSON.stringify(value)))


func _saved_checksum() -> String:
	# Inventory counts persist, but meat ages on the owner's frame clock.
	var pack := Game.player.pack.duplicate()
	pack.erase("raw_t")
	pack.erase("cooked_t")
	var buildings: Array = []
	for b in Game.buildings:
		buildings.append([b.type, b.origin.x, b.origin.y, b.price, b.broken, b.feeder_on])
	var dinosaurs: Array = []
	for d in Game.dinosaurs:
		dinosaurs.append(d.to_dict())
	# Keep the groups separate so a difference points to the system to check.
	return "park=%d weather=%d marketing=%d story=%d security=%d venues=%d lab=%d fish=%d litter=%d pack=%d livestock=%d animals=%d advice=%d " % [
		_saved_hash([Game.day_time, Game.night_left, Game.closed, Game.entrance_fee, Game.child_ticket,
			Game.senior_ticket, Game.type_prices, Game.price_days]),
		_saved_hash(Game.events.to_dict()), _saved_hash(Game.marketing.to_dict()),
		_saved_hash([Game.plot.flags, Game.plot.stage, Game.plot.chase_day]), _saved_hash(Game.security.to_dict()),
		_saved_hash(buildings), _saved_hash(Game.research.to_dict()), _saved_hash(Game.fishery.to_dict()),
		hash(map.litter), _saved_hash(pack), _saved_hash(Game.livestock.to_dict()), _saved_hash(dinosaurs),
		_saved_hash([Game.manager.to_dict(), Game.paleo.to_dict()])]


func _checksum() -> String:
	Sim.settle()   # the whole of the last tick: what it queued for the frames after it too
	Eased.restore()   # simulated places, not where the last frame drew things (dinosaurs included)
	if _args.has("resttest"): return _test_script("rest_test").sum()   # that park's own, places and states included
	if _args.has("guestticks"): return _test_script("guest_tick_test").sum()   # the guests' own: places, states, needs, purses
	if _args.has("rowsum"): return _test_script("thread_test").sum()   # every number of the guests' and animals' rows: one thread against many (docs/perf/threads.md)
	var pos := 0.0
	var needs := 0.0
	var habits := PackedStringArray()
	for d in Game.dinosaurs:
		pos += d.position.x + d.position.z
		needs += d.hunger + d.thirst + d.health + d.growth + d.age
		var habit := d.routine
		habits.append("%d:%d:%.3f:%.3f:%s:%s:%d:%.2f" % [d.number, habit.temperament, habit.clock_offset,
			habit.fatigue, habit.bed, habit.patrol_post, habit.familiar, habit.social_cooldown])
	var paths := 0
	var roads := 0
	var tracks := 0
	var trees := 0
	for i in map.n * map.n:
		paths += map.path[i]
		roads += map.road[i]
		tracks += map.track[i]
		trees += map.tree[i] + map.rock[i] * 1000
	var genome := 0.0
	for sp: String in Game.research.genome:
		genome += float(Game.research.genome[sp])
	var high := 0
	for e in map.all_fence_edges():
		if map.edge_kind(e) == ParkMap.FENCE_HIGH:
			high += 1
	var project := "-" if Game.research.project.is_empty() else "%s:%.1f" % [Game.research.project["id"], float(Game.research.project["left"])]
	if not Game.research.project2.is_empty():
		project += "+%s:%.1f" % [Game.research.project2["id"], float(Game.research.project2["left"])]
	var study := "-" if Game.research.study.is_empty() else "%s:%.1f" % [Game.research.study["id"], float(Game.research.study["left"])]
	var wild := ""
	if Game.reserve:
		var males := 0
		var herds := 0
		for d in Game.dinosaurs:
			males += 1 if d.male else 0
			herds += d.band
		wild = "reserve males=%d herds=%d/%d nests=%d eggs=%d days=%d " % [males, Game.wildlife.bands.size(), herds, Game.wildlife.nests.size(), Game.wildlife.eggs(), Game.wildlife.history.size()]
	wild += Game.wildlife.tree_sum() + " "
	return wild + "habits=%d " % "|".join(habits).hash() + _staff_checksum() + _saved_checksum() + "money=%d day=%d buildings=%d dinos=%d fences=%d paths=%d tracks=%d trees=%d pos=%.1f needs=%.2f genome=%.2f feedback=%d objectives=%d unlocked=%d project=%s studied=%d study=%s paleo=%s high_fences=%d broken=%d roads=%d stock=%d" % [
		Game.money, Game.day, Game.buildings.size(), Game.dinosaurs.size(), map.all_fence_edges().size(),
		paths, tracks, trees, pos, needs, genome, Game.feedback.size(), Game.events.completed.size(),
		Game.research.unlocked.size(), project, Game.research.studied.size(), study, Game.paleo.person_name, high, map.broken.size(), roads, Game.livestock.count()]


# The books must balance: over each day the park's money may change only by
# what went through Game.earn / charge / spend (the finance categories).
var _ledger_base := 0
var _ledger_days := 0
var _ledger_bad := 0


func _ledger_sum(f: Dictionary) -> int:
	var total := 0
	for k: String in f:
		total += int(f[k])
	return total


func _ledger_day(day: int) -> void:
	var expected := _ledger_base + _ledger_sum(Game.finance_yesterday)
	var start := Game.money - _ledger_sum(Game.finance_today)
	_ledger_days += 1
	if start != expected:
		_ledger_bad += 1
		print("LEDGER FAIL day %d: money is $%d but the day's categories add up to $%d (off by $%d)" % [day - 1, start, expected, start - expected])
	_ledger_base = start


func _report_day(day: int) -> void:
	if _args.has("exhibits"):
		var told := {}
		for d in Game.dinosaurs:
			var e := Exhibit.of_dino(d)
			if e != null and not told.has(e.region):
				told[e.region] = true
				print("EXHIBIT day %d %s: %.1f / 10, draw x%.2f | welfare %.2f visibility %.2f show %.2f access %.2f | %d animals, %d path tiles and %d viewing buildings with a view, %s" % [
					day - 1, map.exhibit_name(e.region), e.mark, e.draw(), e.welfare, e.visibility, e.showing, e.access,
					e.animals.size(), e.front, e.viewing, "watched" if e.watched else "not watched yet"])
	var states := {}
	var comfort := 0.0
	var alive := 0
	var sick := 0
	for d in Game.dinosaurs:
		var s := d.state_name()
		states[s] = states.get(s, 0) + 1
		if not d.dead:
			alive += 1
			comfort += d.comfort
			sick += 1 if d.sick else 0
	var genome: Array[String] = []
	for sp: String in Game.research.genome:
		genome.append("%s:%d" % [sp.substr(0, 4), int(float(Game.research.genome[sp]) * 100.0)])
	var riders := 0
	for v in Game.staff.vehicles:
		riders += v.riders.size()
	print("DAY %d money=%d profit=%d guests=%d/%d rating=%.2f deaths=%d | dinos=%d species=%d comfort=%.2f sick=%d %s | %s broken=%d damaged=%d returned=%d jeeps=%d riding=%d | genome %s exp=%d | goals=%d draws=%d" % [
		day, Game.money, Game.last_profit, Game.visitors.size(), Game.visitors_total, Game.rating, Game.visitor_deaths,
		alive, Game.species_on_show().size(), comfort / maxf(1.0, alive), sick, states,
		Game.events.weather, map.broken.size(), map.damaged.size(), Game.staff.returned, Game.staff.vehicles.size(), riders,
		" ".join(genome), Game.research.completed, Game.events.completed.size(),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	if _args.has("forest"):
		# Overgrazing: trees browsed to death in all, the forest, patches grazed under a quarter.
		print("FOREST %d died=%d %s grazed=%d" % [day - 1, Game.wildlife.trees_died, Game.wildlife.forest_text(), Game.livestock.bare_patches(0.25)])
	if _args.has("fin"):
		var f: Array[String] = []
		for k: String in Game.finance_yesterday:
			f.append("%s=%d" % [k, int(Game.finance_yesterday[k])])
		print("FIN %d peak=%d %s" % [day - 1, _peak_guests, " ".join(f)])
		_peak_guests = 0
	if _args.has("dinos"):
		for d in Game.dinosaurs:
			var home_public := d.home_cell != ParkMap.NO_CELL and map.is_region_public(map.region_of(d.home_cell))
			print("  %s %s loose=%s carried=%s sleep=%.0f home=%s home_public=%s cell=%s hunger=%.2f health=%.2f" % [d.display_name, d.state_name(), d.loose, d.carried, d.sleep_left, d.home_cell, home_public, d.cell(), d.hunger, d.health])
		for v in Game.staff.vehicles:
			print("  jeep %s: %s phase=%s" % [v.kind, v.status, v.phase])
	if _args.has("scratch"):
		var parts: Array[String] = []
		for k: String in Game.finance_yesterday:
			parts.append("%s %+d" % [k, int(Game.finance_yesterday[k])])
		print("  yesterday: ", ", ".join(parts))
		var rep := ParkSim.report()
		print("  attraction %.1f cap %d arrivals/day %d" % [rep["attraction"], rep["cap"], roundi(float(rep["rate"]) * Game.DAY_LENGTH)])
	if _args.has("guests"):
		print(hud.guests_tooltip())
	if _args.has("scratch") or _args.has("crowd"):
		var staying := 0
		for v in Game.visitors:
			if v.staying:
				staying += 1
		var ls := map.litter_stats()
		var broken_b := 0
		for b in Game.buildings:
			if b.broken:
				broken_b += 1
		print("  resort guests %d, littered tiles %d%%, broken buildings %d, cleaners %d, frame %.2f ms (max %.1f)" % [staying, roundi(ls.y * 100.0), broken_b, Game.staff.cleaners.size(), _frame_ms_avg, _frame_ms_max])
		# Parties: how many, their make-up, and whether followers keep up.
		var kinds := {}
		var members := 0
		var leaders := 0
		var children := 0
		var near := 0
		var seen := 0
		for v in Game.visitors:
			if v.age_group == "Child":
				children += 1
			if v.party == null:
				continue
			if v.party.leader == v:
				leaders += 1
				members += v.party.size()
				kinds[v.party.kind] = int(kinds.get(v.party.kind, 0)) + 1
			elif v.is_follower() and not v.hidden:
				seen += 1
				if v.position.distance_to(v.party.leader.position) < 3.0:
					near += 1
		print("  parties %d, mean size %.2f, children %d%%, followers within 3 m of leader %d%% (of %d), kinds %s" % [
			leaders, float(members) / maxf(1.0, leaders), roundi(100.0 * children / maxf(1.0, Game.visitors.size())),
			roundi(100.0 * near / maxf(1.0, seen)), seen, kinds])
		_frame_ms_max = 0.0
		var shown := 0
		for v in Game.visitors:
			if v.staying and shown < 3:
				shown += 1
				print("    %s (%s %s): %d nights: %s" % [v.display_name, v.age_group, v.origin, v.nights, "; ".join(v.stay_reasons)])
	if _args.has("feedback"):
		# Every guest who left since the last DAY line: the mean stars, by taste.
		Visitor.log_exits = true
		var by := {}
		for e: Dictionary in Visitor.exit_log:
			for key: String in ["all", String(e.get("taste", ""))]:
				var row: Array = by.get(key, [0, 0.0])
				by[key] = [int(row[0]) + 1, float(row[1]) + float(e["happy"]) * 5.0]
		var bits: Array[String] = []
		for key: String in by:
			bits.append("%s %d %.2f" % [key, by[key][0], float(by[key][1]) / maxf(1.0, by[key][0])])
		var stops := Vector3.ZERO
		for e: Dictionary in Visitor.exit_log:
			if e["lead"]:
				stops += Vector3(1.0, float(e.get("impulse", 0)), float(e.get("need_stops", 0)))
		if stops.x > 0.0:
			bits.append("a party's stops on the way: %.2f on a whim, %.2f for a need" % [stops.y / stops.x, stops.z / stops.x])
		print("  left since: ", ", ".join(bits))
		Visitor.exit_log.clear()
		var s := Game.feedback_summary()
		print("  parts: ", s["parts"], " stars ", Game.star_counts())
		print("  tastes: ", s.get("tastes", {}), "  yesterday: ", Game.finance_yesterday)
		for a: Array in Game.rating_advice():
			print("  -%.1f %s" % [a[0], a[1]])
		for t: Array in s["thoughts"]:
			print("  %3d%% %s" % [int(float(t[1]) * 100.0), Game.thought_text(t[0])])



## --reserve --camp[=third|first|pack|axe]: the owner at a camp on open ground near
## the landing: a hut, a fire with meat to cook, a few fence sections, the axe
## in his hands (with `pack` the inventory open). Add --night for the dark.
func _camp_look(arg: String) -> void:
	var how := arg if arg in ["first", "pack", "axe", "lookout", "wild", "wildpack"] else "third"
	var pl := Game.player
	var spot := ParkMap.NO_CELL
	for r in range(0, 60):
		for k in 16:
			var a := k * TAU / 16.0
			var c := LANDING + Vector2i(0, 18) + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
			var ok := true
			for dx in range(-4, 5):
				for dz in range(-4, 5):
					var q := c + Vector2i(dx, dz)
					if not map.in_bounds(q) or not map.is_walkable(q) or map.is_water(q) \
							or map.path[map.idx_v(q)] != 0 or map.road[map.idx_v(q)] != 0:
						ok = false
			if ok:
				spot = c
				break
		if spot != ParkMap.NO_CELL:
			break
	if spot == ParkMap.NO_CELL:
		return
	rig.target = map.cell_center(spot)
	rig._set_mode("first" if how == "first" else "third")
	pl.position = map.cell_center(spot)
	pl.pack = Camp.empty_pack()
	pl.pack.merge({"wood": 60, "raw": 3, "cooked": 2}, true)
	pl.set_held("build")
	pl.heading = 0.0
	pl.build_pick = "hut"
	Camp.build(pl)
	pl.heading = -PI * 0.5
	pl.build_pick = "fire"
	Camp.build(pl)
	pl.heading = -PI * 0.5
	pl.build_pick = "fence"
	for k in 4:
		pl.position = map.cell_center(spot + Vector2i(-3, 1 - k))
		pl.build_pick = "gate" if k == 1 else "fence"
		Camp.build(pl)
	pl.position = map.cell_center(spot) + Vector3(0.6, 0, -1.2)
	pl.pack["wood"] = 14
	var hut := Camp.hut_near(map.cell_center(spot) + Vector3(0, 0, 4))
	if hut != null:
		Camp.stores[hut.origin] = {"wood": 20, "raw": 4, "cooked": 1}
	pl.set_held("axe")
	pl.heading = -PI * 0.5 + 0.35
	rig.yaw = pl.heading - PI + 0.45
	rig._want_yaw = rig.yaw
	rig._walk_pitch = 0.22 if how != "first" else -0.25
	pl.hunger = 0.38
	pl.thirst = 0.22
	pl.health = 0.92
	pl.energy = 0.64
	if how == "wild" or how == "wildpack":
		# What the 2026-12-12 survival pass added, in one view: the spear in his
		# hands, a snare with a catch, fruit on the trees, tracks and blood, and
		# what ails him on the HUD.
		pl.pack.merge({"fiber": 7, "spear": 1, "bandage": 1, "raw_t": 300.0}, true)
		pl.set_held("spear")
		var f := pl.heading
		var fwd := Vector3(sin(f), 0, cos(f))
		var right := Vector3(fwd.z, 0, -fwd.x)
		Snare.make(self, pl.position + fwd * 3.2 - right * 1.6, 100.0, true)
		Wildlife.all_bear = true
		for o: Vector2i in [Vector2i(-2, -3), Vector2i(-4, -1)]:
			map.add_tree(spot + o)
		for k in 9:
			var at := pl.position - fwd * (1.0 - k * 1.5) - right * (3.4 + (0.45 if k % 2 == 0 else -0.45))
			Tracks.it._add(at, f, 0.75, 0, "Allosaurus")
			if k % 2 == 1:
				Tracks.it._add(at - right * 1.4, f, 0.4, 2, "Edmontosaurus #3")
		pl.bleed = 0.2
		pl.sprain = 200.0
		pl.wet = 0.6
		if how == "wildpack":
			pl.pack_open = true
	if how == "pack":
		pl.pack_open = true
	if _args.has("torch"):
		pl.torch_on = true
	if how == "axe":
		# Close in from his right, to see the axe in his hand and the fire beyond.
		rig._walk_dist = 3.0
		rig.yaw = pl.heading - PI - 1.9
		rig._want_yaw = rig.yaw
		rig._walk_pitch = 0.35
	if how == "lookout":
		# A lookout beside the camp, the owner up on it, sighting along the island.
		pl.set_held("build")
		pl.build_pick = "tower"
		pl.pack["wood"] = Camp.WOOD_MOST
		for dz in range(6, 30, 2):
			pl.position = map.cell_center(spot + Vector2i(2, dz))
			pl.heading = 0.0
			if Camp.build_problem(pl, "tower") == "" and Camp.build(pl):
				break
		var tower := Camp.tower_near(pl.position)
		if tower != null:
			pl.set_held("rifle")
			pl.walk_deck(tower)
			pl._on_floor()
			rig._walk_dist = 7.0
			rig._walk_pitch = 0.3
			rig.yaw = pl.heading - PI + 0.6
			rig._want_yaw = rig.yaw
	print("CAMP at cell %s" % str(spot))


## [--reserve] --ownerlook=POSE[,ANGLE[,DIST]]: the animated owner (OwnerBody) on
## open ground for pictures, seen from ANGLE radians round from behind him at
## DIST meters. POSE: idle, walk, run, crouch, sneak, prone, crawl, aim,
## aimcrouch, chop, eat, swim, tread, sleep, slope (standing across a slope).
func _owner_look(arg: String) -> void:
	var parts := arg.split(",")
	var pose := parts[0] if parts[0] != "" else "idle"
	var angle := float(parts[1]) if parts.size() > 1 else 1.2
	var dist := float(parts[2]) if parts.size() > 2 else 4.0
	var pl := Game.player
	var spot := ParkMap.NO_CELL
	var best := 0.0
	for r in range(0, 140):
		for k in 24:
			var a := k * TAU / 24.0
			var c := LANDING + Vector2i(0, 20) + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
			if not map.in_bounds(c) or map.road[map.idx_v(c)] != 0 or map.path[map.idx_v(c)] != 0:
				continue
			if pose in ["swim", "tread"]:
				if map.is_water(c) and map.sea[map.idx_v(c)] == 0 and Game.WATER_LEVEL - terrain.height_at(map.cell_center(c).x, map.cell_center(c).z) > 2.0:
					spot = c
			elif pose == "slope":
				if map.is_walkable(c) and not map.is_water(c) and map.tree[map.idx_v(c)] == 0:
					var p := map.cell_center(c)
					var g := absf(terrain.height_at(p.x + 1.0, p.z) - terrain.height_at(p.x - 1.0, p.z))
					if g > best and g < 1.1:
						best = g
						spot = c
			else:
				var ok := true
				for dx in range(-5, 6):
					for dz in range(-5, 6):
						var q := c + Vector2i(dx, dz)
						if not map.in_bounds(q) or not map.is_walkable(q) or map.is_water(q) or map.tree[map.idx_v(q)] != 0:
							ok = false
				if ok:
					spot = c
			if spot != ParkMap.NO_CELL and pose != "slope":
				break
		if spot != ParkMap.NO_CELL and (pose != "slope" or r > 60):
			break
	if spot == ParkMap.NO_CELL:
		print("OWNERLOOK no place for ", pose)
		return
	rig._set_mode("third")
	pl.position = map.cell_center(spot)
	rig.target = pl.position
	pl.heading = PI * 0.5 if pose == "slope" else 0.0
	pl.set_held("axe" if pose == "chop" else "rifle")
	if pose in ["crouch", "sneak", "aimcrouch"]:
		pl.stance = Player.Stance.CROUCH
	elif pose in ["prone", "crawl"]:
		pl.stance = Player.Stance.PRONE
	if pose == "sleep":
		pl.busy = "camp"
	rig._walk_dist = dist
	rig._walk_pitch = 0.12
	var mover := OwnerLook.new()
	mover.pose = pose
	mover.angle = angle
	mover.rig = rig
	add_child(mover)
	print("OWNERLOOK %s at cell %s" % [pose, str(spot)])


## --reserve --stock --rifle[=scope|first|third|prone][,DIST]: the owner on foot
## with his rifle, DIST meters from the first Edmontosaurus and facing it
## (through the scope, in his own view, from behind, or lying down).
func _rifle_look(arg: String) -> void:
	var parts := arg.split(",")
	var how := parts[0] if parts[0] != "" else "scope"
	var dist := float(parts[1]) if parts.size() > 1 else 45.0
	var prey: Dinosaur = null
	for d in Game.dinosaurs:
		if d.species == "edmontosaurus" and not d.dead and d.growth > 0.9:
			prey = d
			break
	if prey == null and not Game.dinosaurs.is_empty():
		prey = Game.dinosaurs[0]
	if prey == null:
		return
	var best := ParkMap.NO_CELL
	var c := map.world_to_cell(prey.position)
	for k in 24:
		var a := k * TAU / 24.0
		var o := c + Vector2i(roundi(cos(a) * dist / Game.CELL), roundi(sin(a) * dist / Game.CELL))
		if map.in_bounds(o) and map.is_walkable(o) and not map.is_water(o) and map.tree[map.idx_v(o)] == 0:
			best = o
			if map.sight(map.cell_center(o) + Vector3.UP * 1.6, prey.position + Vector3.UP * 2.0) > 0.9:
				break
	if best == ParkMap.NO_CELL:
		return
	rig.target = map.cell_center(best)
	rig._set_mode("third" if how in ["third", "prone", "ironthird"] else "first")
	var pl := Game.player
	pl.position = map.cell_center(best)
	var to := prey.position - pl.position
	pl.heading = atan2(to.x, to.z)
	rig.yaw = pl.heading - PI
	rig._want_yaw = rig.yaw
	var rise := prey.position.y + prey.model.head_height() * 0.6 - pl.eye().y
	rig._walk_pitch = 0.18 if how in ["third", "prone"] else atan2(rise, Vector2(to.x, to.z).length())
	if how == "prone":
		pl.stance = Player.Stance.PRONE
		rig.yaw = pl.heading - PI + 0.6
	pl.hunger = 0.42
	pl.thirst = 0.63
	pl.health = 0.86
	if pl.rifle != null:
		pl.rifle.test_scope = how in ["scope", "iron"]
		if how == "iron" or how == "ironthird":
			pl.rifle.test_scope = true
		pl.rifle.rounds = 4
		if how == "bolt":
			pl.rifle.test_bolt = Rifle.BOLT_TIME - Rifle.OPEN_AT - 0.15
		elif how == "reload":
			pl.rifle.test_reload = Rifle.RELOAD_TIME * 0.5
	print("RIFLE at cell %s, %s %.0f m off" % [str(best), prey.display_name, pl.position.distance_to(prey.position)])


## Walks the owner for --ownerlook (pictures only).
class OwnerLook extends Node:
	var pose := ""
	var angle := 0.0
	var rig: CameraRig
	var _t := 0.0
	var _home := Vector3.INF

	func _process(delta: float) -> void:
		var pl := Game.player
		_t += delta
		var speed := {"walk": Player.WALK_SPEED, "run": Player.RUN_SPEED, "sneak": Player.CROUCH_SPEED,
				"crawl": Player.PRONE_SPEED, "swim": Player.SWIM_SPEED}.get(pose, 0.0) as float
		if _home == Vector3.INF:
			_home = pl.position
		if speed > 0.0:
			# Back and forth over the same few meters, so the place stays open.
			var along := fmod(_t * speed, 12.0)
			pl.heading = 0.0 if along < 6.0 else PI
			var at := _home + Vector3(0, 0, along if along < 6.0 else 12.0 - along)
			pl.position = Vector3(at.x, pl.position.y, at.z)
			pl.moving = true
		if pl.body != null:
			pl.body.force_aim = 1.0 if pose in ["aim", "aimcrouch"] else -1.0
		if pose == "chop" and fmod(_t, 1.3) < delta:
			pl.axe.swing()
		if pose == "eat" and fmod(_t, 2.2) < delta:
			pl.gesture("eat")
		if pose == "sleep":
			pl.energy = 0.2
			pl.busy = "camp"
		if pose in ["swim", "tread"]:
			rig._walk_pitch = 0.45
		rig.yaw = pl.heading - PI + angle
		rig._want_yaw = rig.yaw
		rig.target = pl.position
