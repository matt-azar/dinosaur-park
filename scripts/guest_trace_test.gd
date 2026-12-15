extends Node
## --showcase --deterministic --guesttrace=roster lists the first arrivals
## and finds overnight visitors for a replay by guest number.

var rig: CameraRig
var roster: bool
var wanted := {}
var previous := -1
var highest := -1
var arrivals := 0
var booked := {}
var last := {}
var pictures := ""
var next_photo := {}
var camera_busy := false


func _init(main: Node, args: Dictionary) -> void:
	rig = main.rig
	pictures = String(args.get("tracepics", ""))
	# After Sim, before VisitorRenderer culls the crowd against the camera.
	process_priority = -1
	if pictures != "":
		rig.set_process(false)
	var selection := String(args["guesttrace"])
	roster = selection == "roster"
	if not roster:
		print("FIELDS\tid\ttick\tday\tminutes\tseconds\tcell\tposition\tpath\tstate\tneeds\tthoughts",
			"\tparty\tleader\tgap\tleader_state\tplan\tgoal\tbuilding\tsteps\tresume\tneed_stops\timpulse_stops",
			"\tline\tbus_goal\tqueue\tseat\tsitting\tcash\tleader_spent\tspent\tnights\tactivity\texit\tdrawn\tlimit\tseen\tuse\tleader_activity\thappiness\tstay_reasons\tparty_size")
		for id in selection.split(","):
			wanted[int(id)] = null


func _process(_delta: float) -> void:
	if Sim.tick == previous:
		return
	previous = Sim.tick
	if Game._visitor_counter > highest:
		for v: Visitor in Game.visitors:
			if v._n <= highest:
				continue
			if roster:
				arrivals += 1
			if (roster and arrivals <= 100) or wanted.has(v._n):
				print("GATE ", v._n, " ", v.age_group, " ", v.party.kind, " ", v.party.leader._n, " ", v.taste, " ", v.display_name, " ", Sim.tick)
				if not roster:
					wanted[v._n] = v
		highest = Game._visitor_counter
	if roster:
		if Sim.tick % 45 != 0:
			return
		for v: Visitor in Game.visitors:
			if v.staying and not v.is_follower() and not booked.has(v._n):
				booked[v._n] = true
				print("ROOM ", v._n, " ", v.nights, " ", Sim.tick)
		if (booked.size() >= 3 and arrivals >= 100) or Sim.tick >= 7200:
			get_tree().quit()
		return
	camera_busy = false
	for id: int in wanted.keys():
		var v: Visitor = Game.live(wanted[id])
		if v == null:
			continue
		_sample(v)
		if v.dead:
			wanted.erase(id)
	if wanted.is_empty():
		print("GUESTTRACE PASS")
		get_tree().quit()
	elif Sim.tick >= 43200:
		print("GUESTTRACE FAIL outstanding ", wanted.keys())
		get_tree().quit(1)


func _sample(v: Visitor) -> void:
	var lead := v.party.leader
	var b := lead._goal_building
	var cell := Game.map.world_to_cell(v.position)
	var line := int(lead._bus.get("line", -1))
	var key := [v.state, lead.state, lead.plan, lead._goal_cell, lead.cash, v.thoughts.size(),
		v._sat, v.staying, line, v.dead, lead.need_stops, lead.impulse_stops]
	if Sim.tick % 45 != 0 and last.get(v._n) == key:
		return
	var changed: bool = last.get(v._n) != key
	last[v._n] = key
	var gap := 0.0
	for m: Visitor in v.party.members:
		gap = maxf(gap, m.position.distance_to(lead.position))
	var row := [v._n, Sim.tick, Game.day, Game.clock_minutes(), snappedf(v.time_in_park, 0.1),
		cell, v.position, Game.map.is_visitor_cell(cell), Visitor.S.keys()[v.state],
		Vector4(v.hunger, v.thirst, v.bladder, v.energy), v.thoughts.keys(), v.party.kind,
		lead._n, snappedf(gap, 0.1), Visitor.S.keys()[lead.state], lead.plan, lead._goal_cell,
		b.type if is_instance_valid(b) else "", lead._route_n(), lead._resume.get("plan", ""),
		lead.need_stops, lead.impulse_stops, line, lead._bus.get("goal", ""),
		b.queue.find(lead) if is_instance_valid(b) else -1, v._seat, v._sat,
		lead.cash, lead.spent, v.spent, v.nights, v.activity, v.dead, v.shown_at(),
		snappedf(lead.max_time, 0.1), v.species_seen(), lead._use, lead.activity, v.happiness,
		lead.stay_reasons, v.party.members.size()]
	print("VISIT\t", "\t".join(row))
	if pictures == "" or camera_busy or v.hidden or v.dead:
		return
	var stop := v._sat or lead.state == Visitor.S.QUEUE or lead.plan == "rest" and lead.state == Visitor.S.USE
	if (changed and stop) or v.time_in_park >= float(next_photo.get(v._n, 5.0)):
		camera_busy = true
		next_photo[v._n] = v.time_in_park + 40.0
		rig.target = v.shown_at() + Vector3.UP * 0.8
		rig.set_view(0.4, 1.22, 9.0)
		rig._apply()
		_photo(pictures.path_join("%d-%d.jpg" % [v._n, Sim.tick]))


func _photo(path: String) -> void:
	await RenderingServer.frame_post_draw
	var picture := get_viewport().get_texture().get_image()
	picture.resize(640, roundi(640.0 * picture.get_height() / picture.get_width()), Image.INTERPOLATE_LANCZOS)
	if picture.save_jpg(path, 0.88) != OK:
		push_error("Cannot write " + path)
