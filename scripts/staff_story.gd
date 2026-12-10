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

const DIR := "res://assets/staff/"
const FILES: Array[String] = ["front", "works", "grounds", "trade"]
const NONE := "-"

static var _chars := {}      # id -> character
static var _roles := {}      # role -> [id] in file order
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
	return out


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
	if b == null or Game.reserve:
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
	var at := b.cast_cell()
	return String(free[posmod(hash("%s %d %d" % [b.type, at.x, at.y]), free.size())])


## Gives every building its character now, in the order they were built
## (after loading an older save, so who is where does not depend on which
## door the owner tries first).
static func settle() -> void:
	for b in Game.buildings:
		of(b)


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
		if node != "hello" and node != "z" and not has_heard(id, node):
			return false
	return t.has("z")


## Whether the whole story has been heard.
static func complete(id: String) -> bool:
	return has_heard(id, "z") or (not tree(id).has("z") and last_open(id))


## How many of a character's lines the owner has heard, and how many there are.
static func progress(id: String) -> Vector2i:
	var t := tree(id)
	var n := 0
	for node: String in t:
		if node != "hello" and has_heard(id, node):
			n += 1
	return Vector2i(n, t.size() - 1)


## What the owner may say after hearing `node`: [{"node", "ask", "heard"}].
## A topic's own questions come first, then the other topics still open here
## (so no reply is a dead end), then the last question once it is unlocked.
static func choices(id: String, node: String) -> Array[Dictionary]:
	var t := tree(id)
	var out: Array[Dictionary] = []
	if not t.has(node):
		return out
	var listed: Array = (t[node]["kids"] as Array).duplicate()
	if node != "hello":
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
