class_name StoryTest
extends Node
## --storytest (with --demo; added by main.gd): the staff characters.
##   Every character's role exists, names are not repeated, each has a
##   greeting, three topics and a last line, and every line has its clip in
##   the character's own voice. More buildings of one kind than it has
##   characters: each character works in one, the rest get a plain employee,
##   and a character whose building goes is free again. Who works where is
##   saved. The owner talks his way through a whole tree: the last question
##   comes only once the rest is heard, walking off ends it, and what he has
##   heard is saved with the park.
## Prints STORYTEST PASS or the checks that failed.

var main: Node
var _frame := 0
var _fails: Array[String] = []


func _init(m: Node) -> void:
	main = m


func _check(what: String, ok: bool) -> void:
	if not ok and what not in _fails:
		_fails.append(what)


func _process(_delta: float) -> void:
	_frame += 1
	if _frame != 20:
		return
	_data()
	_casting()
	_talking()
	if _fails.is_empty():
		print("STORYTEST PASS (%d characters, %d roles)" % [StaffStory.ids().size(), StaffStory.roles().size()])
	else:
		print("STORYTEST FAIL: %s" % "; ".join(_fails))
	get_tree().quit()


func _data() -> void:
	var names := {}
	var lines: Dictionary = Speech.index().get("lines", {})
	var clips := 0
	for role: String in Interior.ROLES:
		_check("%s character for the role %s" % ["a" if role in Interior.UNSTAFFED else "no", role], StaffStory.roles().has(role) != (role in Interior.UNSTAFFED))
	for id: String in StaffStory.ids():
		var c := StaffStory.character(id)
		var t := StaffStory.tree(id)
		_check("%s: unknown role %s" % [id, c["role"]], Interior.ROLES.has(c["role"]) or bool(c.get("loose", false)))
		_check("%s: the name %s is used twice" % [id, c["name"]], not names.has(c["name"]))
		names[c["name"]] = true
		_check("%s: wants a greeting, three topics and a last line" % id, t.has("hello") and (t["hello"]["kids"] as Array).size() >= 3 and t.has("z"))
		for node: String in t:
			var line := StaffStory.line(id, node)
			var row: Dictionary = lines.get(line, {})
			_check("%s: no clip of %s" % [id, node], (row.get("voices", []) as Array).has(StaffStory.voice(id)) and ResourceLoader.exists(Speech.path(StaffStory.voice(id), line)))
			_check("%s: the clip of %s says something else" % [id, node], String(row.get("text", "")) == String(t[node]["say"]))
			_check("%s: a semicolon in what the owner asks" % id, not String(t[node]["ask"]).contains(";"))
			clips += 1
	print("STORY %d characters, %d lines" % [StaffStory.ids().size(), clips])


func _loose(type: String, k: int) -> Building:
	var b := Building.new()
	b.type = type
	b.data = Game.BUILDINGS[type]
	b.origin = Vector2i(7 + k * 9, 3)
	Game.buildings.append(b)
	return b


func _casting() -> void:
	# Nobody in the demo park is cast twice.
	StaffStory.settle()
	var seen := {}
	for b in Game.buildings:
		if b.persona != "" and b.persona != StaffStory.NONE:
			_check("%s works in two buildings" % b.persona, not seen.has(b.persona))
			_check("%s works in a %s" % [b.persona, b.type], String(StaffStory.character(b.persona)["role"]) == Interior.staff_key(b))
			seen[b.persona] = true
	var own := 0
	for b in Game.buildings:
		if b.type == "cleaning_hut":
			own += 1
	var pool: Array = StaffStory.roles()["store"]
	var huts: Array[Building] = []
	for k in pool.size() + 2:
		huts.append(_loose("cleaning_hut", k))
	var got := {}
	var plain := 0
	for b in huts:
		var c := StaffStory.of(b)
		var p := Interior.cast(b)
		if c.is_empty():
			plain += 1
			_check("a hut with no character is not marked plain", b.persona == StaffStory.NONE)
		else:
			_check("a character is cast twice", not got.has(c["id"]))
			got[c["id"]] = true
			_check("%s is not called %s in the room" % [c["id"], c["name"]], p.first_name == String(c["name"]) and Interior.staff_name(b).begins_with(String(c["name"])))
			_check("%s has the wrong sex" % c["id"], p.male == (String(c["sex"]) == "m"))
			_check("%s does not look his age" % c["id"], String(c.get("age", "")) != "senior" or String(Person.TYPES[p.variant]["age"]) == "Senior")
		_check("the cast changes between visits", Interior.cast(b).first_name == p.first_name and Interior.cast(b).look == p.look)
	_check("%d huts got %d characters and %d plain employees" % [huts.size(), got.size(), plain], got.size() + own >= pool.size() and got.size() <= pool.size() and plain == huts.size() - got.size() and plain >= 2)
	print("STORY %d cleaning huts: %d with a character, %d plain" % [huts.size() + own, got.size() + own, plain])
	# Saved with the building, and free again when the building goes.
	var first := huts[0]
	var was := first.persona
	var kept := first.to_dict()
	_check("who works where is not saved", String(kept.get("persona", "")) == was and was != "")
	var back := Building.new()
	back.type = first.type
	back.data = first.data
	back.load_dict(kept)
	_check("who works where is not loaded", back.persona == was)
	back.free()
	if was != StaffStory.NONE:
		Game.buildings.erase(first)
		var late := _loose("cleaning_hut", 40)
		_check("a freed character is not cast again", StaffStory.of(late).get("id", "") == was)
		huts.append(late)
		first.free()
		huts.remove_at(0)
	for b in huts:
		Game.buildings.erase(b)
		b.free()


func _talking() -> void:
	var pl := Game.player
	var rig: CameraRig = main.rig
	if not rig.walking():
		rig.cycle_mode()
	var place: Building = null
	var stand: Building = null
	for b in Game.buildings:
		if StaffStory.of(b).is_empty():
			continue
		if Interior.COUNTERS.has(b.type):
			stand = stand if stand != null else b
		elif Interior.has_room(b):
			place = place if place != null else b
	_check("the demo park has no building with a character", place != null)
	if place == null:
		return
	var id := String(StaffStory.of(place)["id"])
	var front := Game.map.access_cells(place, "visitor")
	pl.position = Game.map.cell_center(front[0]) if not front.is_empty() else place.center()
	pl._use(place)
	_check("did not go into the %s" % place.type, pl.inside != null and not pl.inside.staff.is_empty())
	if pl.inside == null or pl.inside.staff.is_empty():
		return
	var e := pl.inside.staff[0]
	pl._use_indoors({"do": "talk", "obj": e})
	_check("talking to %s starts no conversation" % e.display_name, String(pl.talk.get("id", "")) == id and String(pl.talk["node"]) == "hello")
	_check("the greeting is not theirs", String(pl.talk.get("text", "")) == String(StaffStory.character(id)["hello"]) and pl.reply.begins_with(e.display_name))
	_check("the greeting offers the wrong questions", pl.talk_choices().size() == 3 and not StaffStory.last_open(id))
	print("STORY %s: \"%s\"" % [e.display_name, pl.talk.get("text", "")])
	var steps := 0
	var early := false
	while steps < 40 and not pl.talk.is_empty():
		var list := pl.talk_choices()
		var pick := -1
		for i in list.size():
			if String(list[i]["node"]) == "z":
				early = early or not StaffStory.last_open(id)
			elif not bool(list[i]["heard"]) and pick < 0:
				pick = i
		if pick < 0:
			break
		print("STORY   > %s  \"%s\"" % [list[pick]["ask"], StaffStory.tree(id)[list[pick]["node"]]["say"]])
		pl.choose(pick)
		steps += 1
	_check("the last question was offered too soon", not early)
	_check("the last question never comes", StaffStory.last_open(id) and not StaffStory.complete(id))
	var last := pl.talk_choices()
	_check("the last question is not on the list", not last.is_empty() and String(last[-1]["node"]) == "z")
	if not last.is_empty():
		pl.choose(last.size() - 1)
	_check("the story is not told", StaffStory.complete(id) and StaffStory.progress(id).x == StaffStory.progress(id).y)
	# Goodbye, and walking off.
	pl.choose(pl.talk_choices().size())
	_check("goodbye does not end it", pl.talk.is_empty())
	pl._use_indoors({"do": "talk", "obj": e})
	pl.position += Vector3(0, 0, Player.TALK_REACH + 1.0)
	pl._process(0.0)
	_check("walking off does not end it", pl.talk.is_empty())
	pl.leave_building()
	# What was heard is the park's.
	var saved := Game.to_dict()
	var heard: Array = (saved.get("stories", {}) as Dictionary).get(id, [])
	_check("what was heard is not saved", heard.has("z") and heard.has("a"))
	Game.stories = {}
	Game.from_dict(saved)
	_check("what was heard is not loaded", StaffStory.complete(id))
	# Over a counter.
	if stand != null:
		var sid := String(StaffStory.of(stand)["id"])
		var at := Game.map.access_cells(stand, "visitor")
		pl.position = Game.map.cell_center(at[0]) if not at.is_empty() else stand.center()
		var sold := stand.customers
		pl._use(stand)
		_check("the stand's cook does not talk", String(pl.talk.get("id", "")) == sid and stand.customers == sold + 1)
		pl.choose(0)
		_check("asking over the counter does nothing", StaffStory.has_heard(sid, "a"))
		pl.end_talk()
	else:
		print("STORY no counter in this park")
