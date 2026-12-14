class_name DevEdits
extends RefCounted
## Developer tools (Matt, 2026-12-12: "a developer tools submenu in the start
## menu that lets me modify missions and exercises", saved where an agent can
## pick them up; he chose a folder of their own over a naming convention).
##
## Everything goes to DIR (on Matt's computer
## ~/.local/share/godot/app_userdata/Dinosaur Park/mission_edits/):
##   <kind>_<id>.json         the edit: "def" (the whole mission or exercise as
##                            edited), "changed" (the keys that differ from the
##                            built-in entry, the only ones applied over it),
##                            "notes" (what he wants, for the agent), "from"
##                            (the built-in entry a new one was copied from),
##                            "island" (the island file's name, if any)
##   <kind>_<id>.island.json  the island as he left it in "Edit the island": a
##                            whole park save (SaveSystem.collect)
##   README.txt               what the files are, for whoever finds them
## <kind> is "mission" or "exercise". An edit is played as saved: a mission
## takes the island file's ground and map (heights, trees, rocks, water,
## paths, fences) in place of the seed's and then stocks and sets itself up as
## usual, an exercise loads the whole park and starts over on it (money, ticket
## and prices from its data). "Revert" deletes both files. Tests run with a
## user folder of their own, so nothing here reaches them.

const DIR := "user://mission_edits/"
const KINDS: Array[String] = ["mission", "exercise"]

## {"kind", "id", "mode": "edit" | "play"} for the next park main builds
## (set before the reload, read once by main).
static var pending := {}
## {"kind", "id"} while an island is open for editing (set by main).
static var editing := {}


## Shown on the title in a build made to be worked on (running from the
## project, `./play`), and with --devtools; never in an exported release.
static func enabled() -> bool:
	return OS.is_debug_build() or OS.get_cmdline_user_args().has("--devtools")


static func base_list(kind: String) -> Dictionary:
	return Missions.LIST if kind == "mission" else Exercises.LIST


static func data_path(kind: String, id: String) -> String:
	return DIR + "%s_%s.json" % [kind, id]


static func island_path(kind: String, id: String) -> String:
	return DIR + "%s_%s.island.json" % [kind, id]


static func folder() -> String:
	return ProjectSettings.globalize_path(DIR)


## The edit file as read ({} if none or unreadable).
static func read(kind: String, id: String) -> Dictionary:
	var p := data_path(kind, id)
	if not FileAccess.file_exists(p):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return v if v is Dictionary else {}


static func edited(kind: String, id: String) -> bool:
	return FileAccess.file_exists(data_path(kind, id)) or has_island(kind, id)


static func has_island(kind: String, id: String) -> bool:
	return FileAccess.file_exists(island_path(kind, id))


## The mission or exercise as it is played: the built-in entry with the keys
## he changed put over it, or a new one of his whole.
static func def_of(kind: String, id: String) -> Dictionary:
	var list := base_list(kind)
	var file := read(kind, id)
	var saved: Dictionary = (file.get("def", {}) as Dictionary).duplicate(true)
	var changed: Array = (file.get("changed", []) as Array).duplicate()
	# The first files (2026-12-12) kept a mission's cells as "start" and
	# "goal", over the goal's own text: move them to their own keys.
	for k: String in ["start", "goal"]:
		if saved.get(k) is Array:
			saved[k + "_cell"] = saved[k]
			saved.erase(k)
			changed.erase(k)
			changed.append(k + "_cell")
	if not list.has(id):
		return saved.duplicate(true)
	var d: Dictionary = (list[id] as Dictionary).duplicate(true)
	for k: Variant in changed:
		if saved.has(k):
			d[k] = saved[k]
	return d


static func has(kind: String, id: String) -> bool:
	return base_list(kind).has(id) or not (read(kind, id).get("def", {}) as Dictionary).is_empty()


## The built-in ones in their order, then his new ones by name.
static func ids(kind: String) -> Array[String]:
	var out: Array[String] = []
	for k: String in base_list(kind):
		out.append(k)
	var extra: Array[String] = []
	var dir := DirAccess.open(DIR)
	if dir != null:
		var pre := kind + "_"
		for f in dir.get_files():
			if f.begins_with(pre) and f.ends_with(".json") and not f.ends_with(".island.json"):
				var id := f.trim_prefix(pre).trim_suffix(".json")
				if not out.has(id) and has(kind, id):
					extra.append(id)
	extra.sort()
	out.append_array(extra)
	return out


## A name fit for a file and an id: lower case, letters, digits and _.
static func clean_id(text: String) -> String:
	var out := ""
	for ch in text.strip_edges().to_lower().replace(" ", "_").replace("-", "_"):
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
	return out.left(40)


## Compares as JSON would keep it (whole numbers and decimals alike).
static func same(a: Variant, b: Variant) -> bool:
	return JSON.stringify(JSON.parse_string(JSON.stringify(a))) == JSON.stringify(JSON.parse_string(JSON.stringify(b)))


## Writes the edit. `from` is the built-in entry a new one copies. Returns ""
## or what went wrong.
static func save(kind: String, id: String, def: Dictionary, notes: String, from := "") -> String:
	if id == "":
		return "No name for it."
	var list := base_list(kind)
	var base: Dictionary = list.get(id, {})
	var changed: Array[String] = []
	for k: String in def:
		if not base.has(k) or not same(base[k], def[k]):
			changed.append(k)
	var old := read(kind, id)
	var d := {
		"kind": kind,
		"id": id,
		"title": String(def.get("title", id)),
		"saved_at": Time.get_datetime_string_from_system(false, true),
		"notes": notes,
		"from": from if from != "" else String(old.get("from", id if list.has(id) else "")),
		"builtin": list.has(id),
		"changed": changed,
		"island": island_path(kind, id).get_file() if has_island(kind, id) else "",
		"def": def,
	}
	return _write(data_path(kind, id), JSON.stringify(d, "\t", false))


## Saves the park on screen as this one's island, and notes it in the edit.
static func save_island(kind: String, id: String) -> String:
	var data := SaveSystem.collect()
	data["name"] = "%s %s (island edit)" % [kind, id]
	data["saved_at"] = int(Time.get_unix_time_from_system())
	var err := _write(island_path(kind, id), JSON.stringify(data))
	if err != "":
		return err
	var file := read(kind, id)
	return save(kind, id, def_of(kind, id), String(file.get("notes", "")))


## Changes some keys of the edit (the start and goal cells set on the island).
static func set_keys(kind: String, id: String, keys: Dictionary) -> String:
	var file := read(kind, id)
	var def := def_of(kind, id)
	for k: String in keys:
		def[k] = keys[k]
	return save(kind, id, def, String(file.get("notes", "")))


## The island file as a park save ready to load ({} if none or broken): his
## edit's, or else the one the entry ships with ("island", a res:// park save,
## such as Summit Run's).
static func island(kind: String, id: String) -> Dictionary:
	var p := island_path(kind, id)
	if not FileAccess.file_exists(p):
		p = String(def_of(kind, id).get("island", ""))
		if p == "" or not FileAccess.file_exists(p):
			return {}
	return SaveSystem._parse(FileAccess.get_file_as_string(p), "")


static func revert(kind: String, id: String) -> void:
	for p in [data_path(kind, id), island_path(kind, id)]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


## Starts it, in "play" or "edit". A mission's island is read by main itself;
## an exercise with an island loads it as a park.
static func start(kind: String, id: String, mode: String, tree: SceneTree) -> void:
	Game.pending_load = {}
	Game.pending_exercise = ""
	Game.pending_mission = ""
	pending = {"kind": kind, "id": id, "mode": mode}
	if kind == "mission":
		Game.pending_mission = id
	else:
		Game.pending_exercise = id
		var park := island(kind, id)
		if not park.is_empty():
			Game.pending_load = park
	Title.start(tree)


static func _write(p: String, text: String) -> String:
	DirAccess.make_dir_recursive_absolute(DIR)
	_readme()
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return "Could not write %s" % p.get_file()
	f.store_string(text)
	f.close()
	return ""


static func _readme() -> void:
	var p := DIR + "README.txt"
	if FileAccess.file_exists(p):
		return
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return
	f.store_string("""Mission and exercise edits made with the title's Developer tools.
For an agent: each <kind>_<id>.json is a deliverable. "def" is the whole entry
as edited (scripts/missions.gd or scripts/exercises.gd LIST), "changed" lists
the keys that differ from the built-in one, "notes" says what is wanted.
<kind>_<id>.island.json is the island as edited in the game, a whole park save
(SaveSystem.collect). See scripts/dev_edits.gd and docs/concepts/game-modes.md.
""")
	f.close()
