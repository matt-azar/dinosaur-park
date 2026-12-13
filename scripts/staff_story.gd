class_name StaffStory
extends RefCounted
## The people with a story of their own who work inside the buildings
## (Matt, 2026-12-10), and the conversation the owner has with one.
##
## The cast is data: `assets/staff/*.json`, a list of characters each with a
## `role` (the room or counter key of Interior.ROLES), a name, sex, age, a
## voice of their own and a dialog tree: `hello`, three `topics` (each
## `{ask, say, then: [...]}`), and `last`, offered once every other line has
## been heard. The same files are read by tools/speech/build.py, which makes
## one clip per line in the character's voice (`c_<id>/st_<id>_<node>.ogg`).
##
## One character works in one building: `of(b)` gives the building's (kept as
## `Building.persona`, saved), choosing a free one of the building's role the
## first time it is asked. When a role's characters are all at work the
## building gets "-": the plain employee of Interior.cast with the old
## greeting and no story. What the owner has heard is `Game.stories`.
##
## They remember the owner (Matt, 2026-12-10): `greeting(id)` is what a
## character says when he comes up: `hello` the first time, `again` once
## they have talked, `told` once the whole story is out, or the first of the
## character's `greet` lines whose `when` holds. `more` are questions that
## come up only while their `when` holds. A `when` is a list of words that
## must all be true: a condition of the island's story (`Plot.holds`), one
## with `!` in front for "not", and `once` for "this line was never said".
## These extra nodes ("again", "told", "g1"..., "m1"...) have their clips
## like the rest and do not count toward "Story 3 of 6". A character with
## `"key": true` has a part in the island's story and is cast before the others
## of the role.

const DIR := "res://assets/staff/"
const FILES: Array[String] = ["front", "works", "grounds", "trade", "story"]
const NONE := "-"

static var _chars := {}      # id -> character
static var _roles := {}      # role -> [id] in file order
## Characters whose id changed (Matt, 2026-12-10: all landscapers and rangers
## are men, so three became someone else with the same story). Saves made
## before are read through `now`.
const RENAMED := {"ottoline": "otis", "xiomara": "joaquin", "marguerite": "marcel"}


## The id a saved character goes by today.
static func now(id: String) -> String:
	return String(RENAMED.get(id, id))
static var _trees := {}      # id -> {node id: {"ask", "say", "kids": [node id], "up": node id}}
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	for f in FILES:
		var path := DIR + f + ".json"
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		if not (parsed is Array):
			push_warning("StaffStory: cannot read %s" % path)
			continue
		for c: Dictionary in parsed:
			var id := String(c["id"])
			_chars[id] = c
			# A `"loose"` character works in no building (the stranger at the gate, Plot).
			if not bool(c.get("loose", false)):
				if not _roles.has(c["role"]):
					_roles[c["role"]] = []
				(_roles[c["role"]] as Array).append(id)
			_trees[id] = _tree(c)


## A character's lines by node id: "hello", topics "a", "b", "c", what follows
## a topic "a1", "a2", and "z", the last.
static func _tree(c: Dictionary) -> Dictionary:
	var out := {"hello": {"ask": "", "say": String(c["hello"]), "kids": [], "up": ""}}
	var topics: Array = c.get("topics", [])
	for i in topics.size():
		var id := char(97 + i)
		(out["hello"]["kids"] as Array).append(id)
		_branch(out, id, topics[i], "hello")
	if c.has("last"):
		out["z"] = {"ask": String(c["last"]["ask"]), "say": String(c["last"]["say"]), "kids": [], "up": "hello"}
	for key: String in ["again", "told"]:
		if c.has(key):
			out[key] = {"ask": "", "say": String(c[key]), "kids": [], "up": "", "kind": "greet", "when": ""}
	var greet: Array = c.get("greet", [])
	for i in greet.size():
		out["g%d" % (i + 1)] = {"ask": "", "say": String(greet[i]["say"]), "kids": [], "up": "", "kind": "greet", "when": String(greet[i].get("when", ""))}
	var more: Array = c.get("more", [])
	for i in more.size():
		out["m%d" % (i + 1)] = {"ask": String(more[i]["ask"]), "say": String(more[i]["say"]), "kids": [], "up": "hello", "kind": "more", "when": String(more[i].get("when", ""))}
	return out


## Whether `node` is part of the character's own story (the greeting, the
## topics and the last line), not a greeting for later or a line of the
## island's story.
static func in_story(t: Dictionary, node: String) -> bool:
	return t.has(node) and not (t[node] as Dictionary).has("kind")


## Whether `node` is something said in greeting.
static func is_greeting(id: String, node: String) -> bool:
	var t := tree(id)
	return node == "hello" or (t.has(node) and String((t[node] as Dictionary).get("kind", "")) == "greet")


## Whether a `when` holds for character `id`'s node `node`.
static func _when(id: String, node: String, when: String) -> bool:
	for word in when.split(" ", false):
		if word == "once":
			if has_heard(id, node):
				return false
		elif word.begins_with("!"):
			if Plot.holds(word.substr(1)):
				return false
		elif not Plot.holds(word):
			return false
	return true


## What `id` says as the owner comes up: a line the island's story calls for,
## else by how well they know him.
static func greeting(id: String) -> String:
	var t := tree(id)
	var k := 1
	while t.has("g%d" % k):
		if _when(id, "g%d" % k, String(t["g%d" % k]["when"])):
			return "g%d" % k
		k += 1
	if complete(id) and t.has("told"):
		return "told"
	if not heard(id).is_empty() and t.has("again"):
		return "again"
	return "hello"


static func _branch(out: Dictionary, id: String, node: Dictionary, up: String) -> void:
	var kids: Array = []
	out[id] = {"ask": String(node["ask"]), "say": String(node["say"]), "kids": kids, "up": up}
	var then: Array = node.get("then", [])
	for i in then.size():
		var kid := id + str(i + 1)
		kids.append(kid)
		_branch(out, kid, then[i], id)


static func ids() -> Array:
	_load()
	return _chars.keys()


static func roles() -> Dictionary:
	_load()
	return _roles


## The character `id` ({} if there is none).
static func character(id: String) -> Dictionary:
	_load()
	return _chars.get(id, {})


static func tree(id: String) -> Dictionary:
	_load()
	return _trees.get(id, {})


## The spoken line of a node: its id in the speech index and its voice.
static func line(id: String, node: String) -> String:
	return "st_%s_%s" % [id, node]


static func voice(id: String) -> String:
	return "c_" + id


# --- Who works where ---------------------------------------------------------

## The character who works in `b` ({} for a plain employee). Only a building
## that stands in the park is given one: a preview or a test's loose building
## never uses a character up.
static func of(b: Building) -> Dictionary:
	_load()
	if b == null or not Game.has(&"staff_talk"):
		return {}
	if b.persona == "":
		if not Game.buildings.has(b):
			return {}
		b.persona = _choose(b)
	return _chars.get(b.persona, {})


## A free character of the building's role (by the building's place, so the
## same park is cast the same way), or NONE when all are at work.
static func _choose(b: Building) -> String:
	var role := Interior.staff_key(b)
	var free: Array = (_roles.get(role, []) as Array).duplicate()
	if free.is_empty():
		return NONE
	for o in Game.buildings:
		if o != b and o.persona != "":
			free.erase(o.persona)
	if free.is_empty():
		return NONE
	# Those with a part in the island's story come first, so it can be played.
	for id: String in free:
		if bool((_chars[id] as Dictionary).get("key", false)):
			return id
	var at := b.cast_cell()
	return String(free[posmod(hash("%s %d %d" % [b.type, at.x, at.y]), free.size())])


## Gives every building its character now, in the order they were built
## (after loading an older save, so who is where does not depend on which
## door the owner tries first).
static func settle() -> void:
	for b in Game.buildings:
		of(b)
	# A park cast before the island had a story: a character with a part in
	# it takes the place of one of his role the owner has never spoken to.
	for id: String in _chars:
		if not bool((_chars[id] as Dictionary).get("key", false)) or at_work(id) != null:
			continue
		for b in Game.buildings:
			if b.persona == "" or Interior.staff_key(b) != String(_chars[id]["role"]):
				continue
			if b.persona == NONE or (not bool((_chars.get(b.persona, {}) as Dictionary).get("key", false)) and heard(b.persona).is_empty()):
				b.persona = id
				if b.is_inside_tree():
					b._show_server()
				break


## The building where character `id` works (null if nowhere).
static func at_work(id: String) -> Building:
	for b in Game.buildings:
		if b.persona == id:
			return b
	return null


# --- What has been heard -----------------------------------------------------

static func heard(id: String) -> Array:
	return Game.stories.get(id, [])


static func has_heard(id: String, node: String) -> bool:
	return node in heard(id)


static func mark(id: String, node: String) -> void:
	if not Game.stories.has(id):
		Game.stories[id] = []
	if node not in (Game.stories[id] as Array):
		(Game.stories[id] as Array).append(node)


## Whether everything but the last line has been heard, so it is offered.
static func last_open(id: String) -> bool:
	var t := tree(id)
	for node: String in t:
		if node != "hello" and node != "z" and in_story(t, node) and not has_heard(id, node):
			return false
	return t.has("z")


## Whether the whole story has been heard.
static func complete(id: String) -> bool:
	return has_heard(id, "z") or (not tree(id).has("z") and last_open(id))


## How many of a character's lines the owner has heard, and how many there are.
static func progress(id: String) -> Vector2i:
	var t := tree(id)
	var n := 0
	var all := 0
	for node: String in t:
		if node == "hello" or not in_story(t, node):
			continue
		all += 1
		if has_heard(id, node):
			n += 1
	return Vector2i(n, all)


## What the owner may say after hearing `node`: [{"node", "ask", "heard"}].
## A topic's own questions come first, then the other topics still open here
## (so no reply is a dead end), then the last question once it is unlocked.
static func choices(id: String, node: String) -> Array[Dictionary]:
	var t := tree(id)
	var out: Array[Dictionary] = []
	if not t.has(node):
		return out
	var listed: Array = []
	# What the island's story has him ask comes first.
	var at := 1
	while t.has("m%d" % at):
		var m := "m%d" % at
		if m != node and _when(id, m, String(t[m]["when"])):
			listed.append(m)
		at += 1
	var greeted := is_greeting(id, node)
	listed.append_array(t["hello" if greeted else node]["kids"] as Array)
	if not greeted:
		for k: String in t["hello"]["kids"]:
			if k != node and k not in listed and not _under(t, node, k):
				listed.append(k)
	if last_open(id) and node != "z":
		listed.append("z")
	for k: String in listed:
		out.append({"node": k, "ask": String(t[k]["ask"]), "heard": has_heard(id, k)})
	return out


## Whether `node` lies under topic `top`.
static func _under(t: Dictionary, node: String, top: String) -> bool:
	var at := node
	while at != "" and at != "hello":
		if at == top:
			return true
		at = String(t[at]["up"])
	return false
