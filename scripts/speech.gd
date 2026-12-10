class_name Speech
extends RefCounted
## Which spoken line and which voice belong to whom. The clips are made once
## by tools/speech/ (assets/speech/<voice>/<id>.ogg, listed in
## assets/speech/index.json, never edited by hand); `Audio` plays them
## (`Audio.talk`, `Audio.say`, `Audio.manager_says`). Speech is an extra: a
## line or clip that is missing is simply not heard, and the text is always
## shown as before.
##
## Variety: a line may have other wordings, `<id>_v2`, `<id>_v3`... in
## tools/speech/lines.json (`variants`, `pick`). What is shown on screen is
## the text of the very line that is spoken (`text`). Who says which wording
## depends on the speaker and on how often the player has spoken to them
## (`turn`), never on the global RNG. A guest spoken to again moves on to
## something else on their mind (`guest_id`).

const DIR := "res://assets/speech/"
const MEN: Array[String] = ["m1", "m2", "m3"]
const WOMEN: Array[String] = ["f1", "f2", "f3"]
const OLD_MAN := "old_m"
const OLD_WOMAN := "old_f"
## Light American-English casts for the two child models.
const BOY_VOICE := "boy"
const GIRL_VOICE := "girl"
const STAFF: Array[String] = ["m2", "f1"]
const MANAGER := "dave"
## The head paleontologist (Paula): her own voice, at interface level like Dave's.
const PALEO := "paula"

## Guest thought -> the spoken line. The line's text is exactly what
## Visitor.speech() shows for that thought. A thought with no entry of its own
## falls back to "incredible" or "let_down".
const THOUGHT_LINES := {
	"platform": "platform", "tour": "tour", "food": "food", "souvenir": "souvenir", "value": "value",
	"few_dinos": "few_dinos", "no_food": "no_food", "no_restroom": "no_restroom", "expensive": "expensive",
	"escape": "escape", "dead_dino": "dead_dino", "sick_dino": "sick_dino", "storm": "storm",
	"crowded": "crowded", "queue": "queue", "balloon_queue": "balloon_queue", "bus": "bus",
	"tower": "tower", "dome": "dome", "balloon": "balloon", "bus_slow": "bus_slow", "death": "death",
	"drink": "drink", "no_drink": "no_drink", "meal": "meal", "rested": "rested", "no_seat": "no_seat",
	"far_food": "far_food", "far_drink": "far_drink", "far_restroom": "far_restroom", "far_seat": "far_seat",
	"garden": "garden", "museum": "museum", "resort": "resort",
	"pricey_food": "pricey_food", "pricey_drink": "pricey_drink", "pricey_souvenir": "pricey_souvenir",
	"pricey_tour": "pricey_tour", "pricey_museum": "pricey_museum", "pricey_room": "pricey_room",
	"dirty": "dirty", "broken": "broken", "overgrown": "overgrown", "neglected_garden": "neglected_garden",
	"treated": "treated", "airlifted": "airlifted", "no_help": "no_help", "no_medic": "no_medic",
	"medic_quick": "medic_quick", "met_owner": "met_owner",
	"saw_guard": "saw_guard", "guard_help": "guard_help", "rowdy_guest": "rowdy_guest",
	"hidden_dino": "hidden_dino", "unhappy_dino": "unhappy_dino", "saw_hunt": "saw_hunt", "saw_swim": "saw_swim",
}

## The manager's advice, by the first part of its id -> his spoken headline.
const ADVICE_LINES := {
	"loose": "dave_loose", "sick": "dave_sick", "weakfence": "dave_fence", "repair": "dave_repair",
	"contract": "dave_broken", "water": "dave_care", "food": "dave_care", "comfort": "dave_care", "exhibit": "dave_dinos",
	"debt": "dave_money", "losing": "dave_money", "loss": "dave_money", "price": "dave_price", "staff": "dave_staff",
	"research": "dave_research", "release": "dave_dinos", "hatch": "dave_dinos", "dig": "dave_dinos",
	"few_dinos": "dave_dinos", "amenity": "dave_build", "medical": "dave_build", "crowding": "dave_build",
	"shelter": "dave_build", "queue": "dave_build",
}
## "build:<what>" advice that is not about guest facilities.
const BUILD_LINES := {"hq": "dave_start_hq", "lab": "dave_dinos", "hatchery": "dave_dinos", "cleaning": "dave_staff", "landscaping": "dave_staff",
	"guest_office": "dave_staff", "bus_depot": "dave_staff", "security_post": "dave_staff"}

static var _index := {}
static var _by_text := {}
static var _variants := {}   # line id -> every wording of it (itself first)
static var _turns := {}      # instance id -> times the player has spoken to them
static var _loaded := false
static var _mounted := false


## The browser build keeps the clips and their index in a pack of their own,
## speech.pck beside index.pck (itch.io allows no file over 200 MB;
## tools/web/pack_speech.gd writes it). Loads it once, before anything reads a
## clip; where the clips are in the game's own files this does nothing.
static func mount() -> void:
	if _mounted:
		return
	_mounted = true
	if FileAccess.file_exists(DIR + "index.json"):
		return
	for p: String in ["speech.pck", "res://speech.pck", OS.get_executable_path().get_base_dir().path_join("speech.pck")]:
		if ProjectSettings.load_resource_pack(p):
			return


## The index written by tools/speech/build.py: {"lines": {id: {"text", "group",
## "voices"}}, "groups": {group: [voice]}, "voices": [voice]} ({} if absent).
static func index() -> Dictionary:
	if not _loaded:
		_loaded = true
		mount()
		var text := FileAccess.get_file_as_string(DIR + "index.json") if FileAccess.file_exists(DIR + "index.json") else ""
		var parsed: Variant = JSON.parse_string(text) if text != "" else null
		if parsed is Dictionary:
			_index = parsed
			var lines: Dictionary = _index.get("lines", {})
			var ids: Array = lines.keys()
			ids.sort()
			for id: String in ids:
				_by_text[String(lines[id].get("text", ""))] = id
				var b := base(id)
				if lines.has(b):
					if not _variants.has(b):
						_variants[b] = [b]
					if id != b:
						(_variants[b] as Array).append(id)
	return _index


## "tour_v3" -> "tour": the line a wording belongs to.
static func base(id: String) -> String:
	var at := id.rfind("_v")
	if at > 0 and id.substr(at + 2).is_valid_int():
		return id.substr(0, at)
	return id


## Every wording of a line, itself first ([] if there is no such line).
static func variants(id: String) -> Array:
	index()
	return _variants.get(id, [])


## One wording of line `id`, chosen by `n` (the line itself if it has no others).
static func pick(id: String, n: int) -> String:
	var list := variants(id)
	if list.is_empty():
		return id
	return String(list[posmod(n, list.size())])


## The words of a line ("" if it is not in the index).
static func text(id: String) -> String:
	var line: Dictionary = (index().get("lines", {}) as Dictionary).get(id, {})
	return String(line.get("text", ""))


## How often the player has spoken to `o`. The text shown and the clip played
## for one conversation are chosen with the same turn; `next_turn` after both.
static func turn(o: Object) -> int:
	return int(_turns.get(o.get_instance_id(), 0)) if o != null else 0


static func next_turn(o: Object) -> void:
	if o == null:
		return
	if _turns.size() > 4000:
		_turns.clear()
	_turns[o.get_instance_id()] = turn(o) + 1


static func has_line(voice: String, id: String) -> bool:
	var line: Dictionary = (index().get("lines", {}) as Dictionary).get(id, {})
	return voice in (line.get("voices", []) as Array)


## The line whose text is exactly `text` ("" if none).
static func line_for_text(text: String) -> String:
	index()
	return String(_by_text.get(text, ""))


static func path(voice: String, id: String) -> String:
	return "%s%s/%s.ogg" % [DIR, voice, id]


## A voice belongs to the individual, including two visitors with the same name.
static func guest_voice(v: Visitor) -> String:
	return voice_of(v.male, v.age_group, v.profile.speaker)


static func voice_of(male: bool, age: String, speaker: int) -> String:
	match age:
		"Child":
			return BOY_VOICE if male else GIRL_VOICE
		"Senior":
			# The older casts have British accents. Most seniors draw from the
			# US recordings, at a more measured pace.
			if speaker % 8 == 0:
				return OLD_MAN if male else OLD_WOMAN
	if male:
		return MEN[speaker % MEN.size()]
	# f3 is British. The other adult voices are American English.
	if speaker % 16 == 0:
		return WOMEN[2]
	return WOMEN[speaker % 2]


static func guest_pitch(v: Visitor) -> float:
	var wobble := float((v.profile.speaker / 17) % 7 - 3) * 0.012
	if v.age_group == "Senior":
		return 0.96 + wobble
	return 1.0 + wobble


## The line a guest says when spoken to, and its words on screen
## (`guest_text`, which is `Visitor.speech()`).
static func guest_line(v: Visitor) -> String:
	return guest_id(v, turn(v))


static func guest_text(v: Visitor) -> String:
	var said := text(guest_line(v))
	return said if said != "" else _plain(v)


## The greeting for the owner at their first meeting.
static func owner_line(v: Visitor) -> String:
	return pick("meet_owner", v.profile.speaker)


static func owner_text(v: Visitor) -> String:
	var said := text(owner_line(v))
	return said if said != "" else "You run this place? It's wonderful to meet you!"


## What is on a guest's mind the `n`-th time they speak: a pressing need
## always comes first; otherwise they go round their newest thought, what is
## going on round them (`_context`), their mood and a few older thoughts.
static func guest_id(v: Visitor, n: int) -> String:
	var who: int = v.profile.speaker
	if v.fear > 0.5:
		return pick("scared", who + n)
	if v.hunger > 0.75:
		return pick("hungry", who + n)
	if v.thirst > 0.75:
		return pick("thirsty", who + n)
	if v.bladder > 0.8:
		return pick("restroom", who + n)
	if v.energy < 0.2:
		return pick("tired", who + n)
	var topics: Array[String] = []
	var keys := _told(v)
	if not keys.is_empty():
		topics.append(thought_line(String(keys[-1])))
	for topic in _context(v):
		if not (topic in topics):
			topics.append(topic)
	topics.append("incredible" if v.excitement > 0.6 else ("let_down" if v.happiness < 0.4 else "greet"))
	for i in range(2, mini(4, keys.size()) + 1):
		var older := thought_line(String(keys[-i]))
		if not (older in topics):
			topics.append(older)
	var at := posmod(n, topics.size())
	# Another wording each time round.
	return pick(topics[at], who + at + n / topics.size())


## The thoughts a guest would tell the owner about, oldest first: not that
## they met the owner (talking to them makes that the newest thought, so it
## used to be the answer to everything).
static func _told(v: Visitor) -> Array:
	var keys: Array = v.thoughts.keys()
	keys.erase("met_owner")
	return keys


## Things a guest may bring up that are not thoughts for the feedback: where
## they are from, who they are with, the weather, the hour, a need coming on.
static func _context(v: Visitor) -> Array[String]:
	var out: Array[String] = []
	if v.state == Visitor.S.LEAVE:
		out.append("leaving")
	elif v.time_in_park < 60.0 and _told(v).is_empty():
		out.append("arrived")
	if Game.events != null and Game.events.is_stormy():
		out.append("rain")
	if v.hunger > 0.5:
		out.append("peckish")
	if v.thirst > 0.5:
		out.append("parched")
	if v.energy < 0.4:
		out.append("weary")
	if v.age_group != "Child" and v.party != null:
		for m in v.party.members:
			if is_instance_valid(m) and m.age_group == "Child":
				out.append("family")
				break
	var seen := 0
	for key: String in v.thoughts:
		if key.begins_with("saw:"):
			seen += 1
	if seen > 0 and v.state != Visitor.S.LEAVE:
		var kinds := {}
		for d in Game.dinosaurs:
			if is_instance_valid(d):
				kinds[d.species] = true
		if kinds.size() > seen:
			out.append("want_more")
	if v.staying:
		out.append("staying")
	elif Game.day_time > 0.86 and v.state != Visitor.S.LEAVE:
		out.append("evening")
	out.append("tourist" if v.origin == "Tourist" else "local")
	return out


## The words before there were recorded lines: used when the index is missing.
static func _plain(v: Visitor) -> String:
	if v.fear > 0.5:
		return "Did you see that? I want to get out of here!"
	if v.hunger > 0.75:
		return "I'm starving. Is there anywhere to eat round here?"
	if v.thirst > 0.75:
		return "I'm so thirsty. Where can I get a drink?"
	if v.bladder > 0.8:
		return "Excuse me, where are the restrooms?"
	if v.energy < 0.2:
		return "My feet are killing me. I need to sit down."
	if not _told(v).is_empty():
		var key: String = _told(v)[-1]
		if key.begins_with("saw:") or Game.THOUGHTS.has(key):
			return "%s%s" % [Game.thought_text(key), "!" if Game.thought_is_good(key) else "."]
	if v.excitement > 0.6:
		return "This place is incredible!"
	if v.happiness < 0.4:
		return "Honestly, I expected more."
	return "Lovely day for it. Seen any dinosaurs yet?"


static func thought_line(key: String) -> String:
	if key.begins_with("saw:"):
		var sp := key.substr(4)
		if Game.SPECIES.has(sp):
			return "saw_" + sp
		return "dinos"
	if THOUGHT_LINES.has(key):
		return String(THOUGHT_LINES[key])
	return "incredible" if Game.thought_is_good(key) else "let_down"


## What a guest might remark on unasked as the player walks past ("" =
## nothing worth saying): as when spoken to, moving on as their visit goes by.
static func remark(v: Visitor) -> String:
	var n := int(v.time_in_park / 20.0)
	var id := guest_id(v, n)
	var topic := base(id)
	if topic == "greet" or topic == "arrived" or topic == "tourist" or topic == "local":
		var keys := _told(v)
		if keys.is_empty():
			return ""
		id = pick(thought_line(String(keys[-1])), v.profile.speaker + n)
	return id


static func staff_voice(o: Object) -> String:
	if o is ParkManager:
		return PALEO if _is_paleo(o) else MANAGER
	var profile: NpcProfile = o.get("profile")
	return STAFF[0] if profile.male else STAFF[1]


## What a member of staff says when the owner stops for a word. `fresh`: the
## first word for a while (they are spurred on); `spur`: they promise to hurry.
## The wording changes from one member of staff to the next and each time.
static func staff_lines(o: Object, fresh: bool, spur := true) -> Array[String]:
	var n := turn(o) + int(o.get_instance_id() % 5)
	if o is ParkManager:
		return [pick(_adviser_line(o), turn(o))]
	if not fresh and spur:
		return [pick("staff_still", n)]
	var out: Array[String] = [pick(_staff_hello(o), n)]
	if spur:
		out.append(pick("staff_thanks", n))
	return out


## Those lines as the words shown on screen (`fallback` if one is not in the index).
static func staff_text(o: Object, fresh: bool, spur: bool, fallback: String) -> String:
	var parts: PackedStringArray = []
	for id in staff_lines(o, fresh, spur):
		var said := text(id)
		if said == "":
			return fallback
		parts.append(said)
	return " ".join(parts)


## A short line for what this person is doing. Unknown work keeps the old hello.
static func _staff_hello(o: Object) -> String:
	var s := String(o.get("status"))
	if o is Employee:
		return "desk_" + (o as Employee).key
	if o is Cleaner:
		if s == "Sweeping":
			return "cleaner_sweep"
		if s == "Heading to litter":
			return "cleaner_litter"
		if s == "Paths are clean":
			return "cleaner_clean"
		return "cleaner_hello"
	if o is Gardener:
		if s.begins_with("Mowing") or s.begins_with("Off to mow"):
			return "landscaper_mow"
		if s.begins_with("Tending") or s.begins_with("Off to tend"):
			return "landscaper_garden"
		if s == "The grounds are tidy":
			return "landscaper_tidy"
		if s == "Looking for work":
			return "landscaper_off"
		return "landscaper_hello"
	if o is Surveyor:
		if s == "Writing up notes":
			return "services_notes"
		if s.begins_with("Asking") or s.begins_with("Going to talk"):
			return "services_ask"
		if s == "Waiting for guests":
			return "services_wait"
		return "services_hello"
	if o is Guard:
		if s.begins_with("Seeing") or s.begins_with("Watching"):
			return "guard_alert"
		if s.begins_with("Giving") or s.begins_with("Going to help"):
			return "guard_aid"
		if s.begins_with("Calming") or s.begins_with("Going to a scene"):
			return "guard_scene"
		if s == "On patrol":
			return "guard_patrol"
		return "guard_hello"
	if o is SecurityCart:
		if s.begins_with("Seeing"):
			return "guard_alert"
		if s.begins_with("Calming") or s.begins_with("Driving"):
			return "guard_scene"
		return "guard_hello"
	if o is Medic:
		if s.begins_with("Racing"):
			return "paramedic_rush"
		if s.begins_with("Treating"):
			return "paramedic_treat"
		if s.begins_with("Driving"):
			return "paramedic_drive"
		return "paramedic_hello"
	if o is Helicopter:
		if s.begins_with("Flying a ranger") or s.begins_with("The ranger"):
			return "pilot_ranger"
		if s.begins_with("Lowering") or s.begins_with("Lifting"):
			return "pilot_sling"
		if s == "Flying back to the helipad":
			return "pilot_back"
		if s.begins_with("Flying to") or s.begins_with("Loading"):
			return "paramedic_rush"
		if s.begins_with("Flying ") or s.begins_with("Handing"):
			return "paramedic_drive"
		if s.begins_with("On the pad"):
			return "paramedic_pad"
		return "paramedic_hello"
	if o is Vehicle:
		var veh := o as Vehicle
		if s == "Repairing a fence":
			return "mechanic_fence"
		if s.begins_with("Fixing"):
			return "mechanic_fix"
		if s.begins_with("Treating"):
			return "ranger_treat"
		if s.begins_with("Chasing") or s.begins_with("Guarding") or s.begins_with("Collecting") or s.begins_with("Returning"):
			return "ranger_job"
		if s.begins_with("On tour"):
			return "driver_tour"
		if s.begins_with("Boarding"):
			return "driver_board"
		if s.begins_with("Driving") or s.begins_with("At the stop"):
			return "driver_route"
		if not veh.job.is_empty() and veh.kind != "tour" and veh.kind != "bus":
			return "staff_busy"
		if veh.kind == "ranger":
			return "ranger_hello"
		if veh.kind == "maintenance":
			return "mechanic_hello"
		return "driver_hello"
	return "driver_hello"


## Dave or Paula, from what they are doing just now.
static func _adviser_line(o: Object) -> String:
	var paleo := _is_paleo(o)
	var s := String(o.get("status"))
	if s.begins_with("At the desk"):
		return "dave_desk"
	if s.begins_with("In the lab"):
		return "paula_desk"
	if s.begins_with("Heading back"):
		return "paula_back" if paleo else "dave_back"
	if s.begins_with("Looking into") or s.begins_with("Going to look"):
		return "paula_out" if paleo else "dave_out"
	if s.begins_with("Walking"):
		return "paula_walk" if paleo else "dave_walk"
	return "paula_talk" if paleo else "dave_talk"


static func _is_paleo(o: Object) -> bool:
	return Game.paleo != null and (o as ParkManager).adviser == Game.paleo


## The head paleontologist's spoken headline for a piece of her advice ("" if
## she has none). Her advice ids: study:<id>, save:<id>, dig:<site>,
## build:lab, build:hatchery, hatch:<species>, release:<species>.
static func paleo_line(item: Dictionary) -> String:
	return _todays(_paleo_line(item))


static func _paleo_line(item: Dictionary) -> String:
	var id := String(item.get("id", ""))
	match id.get_slice(":", 0):
		"study":
			var what := id.get_slice(":", 1)
			if what.begins_with("embryo_"):
				return "paula_embryo"
			if what.begins_with("survey_"):
				return "paula_survey"
			return "paula_study"
		"dig":
			return "paula_dig"
		"build":
			return "paula_lab" if id == "build:lab" else "paula_hatchery"
		"hatch":
			return "paula_hatch"
		"release":
			return "paula_release"
	return ""


## The manager's spoken headline for a piece of advice ("" if he has none).
static func advice_line(item: Dictionary) -> String:
	return _todays(_advice_line(item))


static func _advice_line(item: Dictionary) -> String:
	var id := String(item.get("id", ""))
	var head := id.get_slice(":", 0)
	if head == "fee":
		return "dave_fee_high" if String(item.get("title", "")).begins_with("Lower") else "dave_fee_low"
	if head == "start":
		return "dave_start_" + id.get_slice(":", 1)
	if head == "build":
		return String(BUILD_LINES.get(id.get_slice(":", 1), "dave_build"))
	return String(ADVICE_LINES.get(head, ""))


## An adviser's headline in today's wording.
static func _todays(line: String) -> String:
	return pick(line, Game.day) if line != "" else ""
