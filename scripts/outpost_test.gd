class_name OutpostTest
extends Node
## --reserve --speed=4 --outposttest: the abandoned outpost (Outpost). The ruins
## are placed on the island, spread out, the relay highest, four parts in four
## buildings; a crate's rounds go to his spare and a reload takes from them, with
## none left no reload; searching finds the parts and the notes; the relay calls
## the helicopter, it comes down by the relay and boarding it ends the run; the
## lot is saved and read back. Prints OUTPOSTTEST PASS.

var failures: Array[String] = []
var _stage := 0
var _t := 0.0
var _pl: Player


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures.append(what)
		print("OUTPOSTTEST failed: ", what)


func _stand_by(s: Dictionary) -> void:
	var f := Building.front_cell(String(s["type"]), s["o"], int(s["r"]))
	_pl.position = Game.map.cell_center(f)
	_pl.position.y = Game.map.ground_y(_pl.position.x, _pl.position.z)


func _process(delta: float) -> void:
	_t += Game.sim_dt(delta)
	match _stage:
		0:
			_setup()
		1:
			if Outpost.evac == "landed" or _t > 200.0:
				_check(Outpost.evac == "landed", "the helicopter comes down by the relay (%s, %.0f s)" % [Outpost.evac, _t])
				_land()


func _setup() -> void:
	_stage = -1
	var rig: CameraRig = get_parent().rig
	var map := Game.map
	_check(Outpost.placed, "ruins placed")
	var sites := Outpost.sites
	_check(sites.size() >= Outpost.site_count(map.n) + 1, "a relay and %d sites (%d)" % [Outpost.site_count(map.n), sites.size()])
	if sites.is_empty():
		_finish()
		return
	_check(String(sites[0]["type"]) == Outpost.RELAY, "the relay first")
	var relay_h := map.terrain.cell_height(sites[0]["o"])
	var parts: Array[String] = []
	var main := 0
	for i in sites.size():
		var s := sites[i]
		_check(Outpost.building_of(s) != null, "a building at site %d" % i)
		if i > 0:
			_check(map.terrain.cell_height(s["o"]) <= relay_h + 0.01, "the relay is the highest site")
		if String(s["part"]) != "":
			parts.append(String(s["part"]))
		if s["crate"] != ParkMap.NO_CELL:
			main += 1
			_check(int(s["rounds"]) >= Outpost.CRATE_LEAST, "a crate with rounds")
	parts.sort()
	var want: Array[String] = []
	want.assign(Outpost.PARTS)
	want.sort()
	_check(parts == want, "each part in one building (%s)" % str(parts))
	_check(main >= Outpost.site_count(map.n), "a crate by each main building")
	_check(map.in_bounds(Outpost.pad) and map.is_walkable(Outpost.pad), "open ground for the helicopter")
	for d in Game.dinosaurs.duplicate():
		d.die("old age")   # nothing to hunt him while the test walks about
	rig.focus(map.cell_center(sites[0]["o"]))
	rig.toggle_walk()
	_pl = Game.player
	# A crate's rounds go to his spare ones.
	var crate_site: Dictionary = {}
	for s: Dictionary in sites:
		if s["crate"] != ParkMap.NO_CELL:
			crate_site = s
			break
	_pl.position = Outpost.crate_pos(crate_site)
	var t := Survival.target(_pl)
	_check(String(t.get("do", "")) == "crate", "F at a crate opens it (%s)" % str(t.get("prompt", "")))
	var before := _pl.rifle.spare
	var inside := int(crate_site["rounds"])
	Survival.use(_pl, t)
	_check(_pl.rifle.spare == before + inside and int(crate_site["rounds"]) == 0, "the crate's rounds to his spare")
	_check(String(Survival.target(_pl).get("do", "")) != "crate", "an empty crate offers nothing")
	# Reloading takes from the spare rounds, and with none there is no reload.
	_pl.rifle.rounds = 0
	_pl.rifle.spare = 3
	_check(_pl.rifle.reload(), "a reload with spare rounds")
	_pl.rifle._reload = 0.001
	_pl.rifle._process(0.01)
	_check(_pl.rifle.rounds == 3 and _pl.rifle.spare == 0, "three rounds loaded from three spare (%d, %d)" % [_pl.rifle.rounds, _pl.rifle.spare])
	_pl.rifle.rounds = 0
	_check(not _pl.rifle.reload(), "no reload with no rounds left")
	_pl.revive()
	_check(_pl.rifle.rounds == 0, "dying does not fill the magazine again")
	_pl.rifle.rounds = Rifle.MAG
	# The relay without the parts: the radio is stripped.
	_stand_by(sites[0])
	t = Survival.target(_pl)
	_check(String(t.get("do", "")) == "relay", "F at the relay (%s)" % str(t.get("prompt", "")))
	Survival.use(_pl, t)
	_check(Outpost.evac == "", "no call without the parts")
	_check(Outpost.read.has("relay"), "the card on the relay wall is read")
	# Searching every building finds the parts and the notes.
	for s: Dictionary in sites:
		if not String(s["type"]) in Outpost.SEARCHABLE:
			continue
		_stand_by(s)
		t = Survival.target(_pl)
		if String(t.get("do", "")) == "crate":
			Survival.use(_pl, t)
			t = Survival.target(_pl)
		_check(String(t.get("do", "")) == "search", "F at the %s searches it (%s)" % [s["type"], str(t.get("prompt", ""))])
		Survival.use(_pl, t)
		_check(bool(s["searched"]), "searched once")
		_check(String(Survival.target(_pl).get("do", "")) != "search", "not twice")
	_check(Outpost.have.size() == Outpost.PARTS.size(), "all four parts found (%d)" % Outpost.have.size())
	_check(Outpost.read.size() >= 4, "notes read (%d)" % Outpost.read.size())
	Outpost.reading = {}
	Outpost.next_note(_pl)
	_check(String(Outpost.reading.get("id", "")) == Outpost.read[0], "J shows the first note found")
	Outpost.next_note(_pl)
	_check(String(Outpost.reading.get("id", "")) == Outpost.read[1], "J again: the next")
	# Saved and read back.
	var d := Outpost.to_dict()
	var json: Variant = JSON.parse_string(JSON.stringify(d))
	Outpost.from_dict(json)
	Outpost.restore(_pl)
	_check(Outpost.placed and Outpost.sites.size() == sites.size() and Outpost.have.size() == Outpost.PARTS.size() and Outpost.read.size() == (d["read"] as Array).size(),
		"saved and read back")
	_check(String(Outpost.sites[1]["type"]) == String(d["sites"][1][0]) and Outpost.building_of(Outpost.sites[1]) != null, "sites find their buildings again")
	# The call.
	_stand_by(Outpost.sites[0])
	t = Survival.target(_pl)
	_check(String(t.get("prompt", "")).contains("evacuation"), "with every part the radio can call (%s)" % str(t.get("prompt", "")))
	Survival.use(_pl, t)
	_check(Outpost.evac == "called", "the coast station answers")
	Outpost.evac_t = 1.0
	_t = 0.0
	_stage = 1


func _land() -> void:
	_stage = -1
	var f: Node3D = Outpost._flight
	if f != null and is_instance_valid(f):
		_pl.position = f.global_position + Vector3(3, 0, 0)
		var t := Survival.target(_pl)
		_check(String(t.get("do", "")) == "board", "F by the helicopter boards it (%s)" % str(t.get("prompt", "")))
		Survival.use(_pl, t)
	_check(Outpost.rescues == 1 and Outpost.evac == "", "rescued")
	_check(Outpost.have.is_empty() and not bool(Outpost.sites[1]["searched"]), "the parts are back for the next run")
	_check(not _pl.rig.walking(), "back to the park view")
	_finish()


func _finish() -> void:
	print("OUTPOSTTEST %s (%d failures)" % ["PASS" if failures.is_empty() else "FAIL", failures.size()])
	get_tree().quit(0 if failures.is_empty() else 1)
