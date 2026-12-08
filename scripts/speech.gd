class_name Speech
extends RefCounted
## Which spoken line and which voice belong to whom. The clips are made once
## by tools/speech/ (assets/speech/<voice>/<id>.ogg, listed in
## assets/speech/index.json, never edited by hand); `Audio` plays them
## (`Audio.talk`, `Audio.say`, `Audio.manager_says`). Speech is an extra: a
## line or clip that is missing is simply not heard, and the text is always
## shown as before.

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

## Guest thought -> the line that says much the same. Thoughts not listed get
## "incredible" (good ones) or "let_down" (complaints).
const THOUGHT_LINES := {
	"value": "value",
	"tour": "enjoyed", "balloon": "enjoyed", "tower": "enjoyed", "dome": "enjoyed", "platform": "enjoyed",
	"museum": "enjoyed", "resort": "enjoyed",
	"expensive": "pricey", "pricey_food": "pricey", "pricey_drink": "pricey", "pricey_souvenir": "pricey",
	"pricey_tour": "pricey", "pricey_museum": "pricey", "pricey_room": "pricey",
	"dirty": "untidy", "overgrown": "untidy", "neglected_garden": "untidy",
	"escape": "scared", "death": "scared",
	"no_food": "hungry", "far_food": "hungry", "no_drink": "thirsty", "far_drink": "thirsty",
	"no_restroom": "restroom", "far_restroom": "restroom", "no_seat": "tired", "far_seat": "tired",
}

## The manager's advice, by the first part of its id -> his spoken headline.
const ADVICE_LINES := {
	"loose": "dave_loose", "sick": "dave_sick", "weakfence": "dave_fence", "repair": "dave_repair",
	"contract": "dave_broken", "water": "dave_care", "food": "dave_care", "comfort": "dave_care",
	"debt": "dave_money", "loss": "dave_money", "price": "dave_price", "staff": "dave_staff",
	"research": "dave_research", "release": "dave_dinos", "hatch": "dave_dinos", "dig": "dave_dinos",
	"few_dinos": "dave_dinos", "amenity": "dave_build", "medical": "dave_build", "crowding": "dave_build",
	"shelter": "dave_build", "queue": "dave_build",
}
## "build:<what>" advice that is not about guest facilities.
const BUILD_LINES := {"lab": "dave_dinos", "hatchery": "dave_dinos", "cleaning": "dave_staff", "landscaping": "dave_staff",
	"guest_office": "dave_staff", "bus_depot": "dave_staff"}

static var _index := {}
static var _by_text := {}
static var _loaded := false


## The index written by tools/speech/build.py: {"lines": {id: {"text", "group",
## "voices"}}, "groups": {group: [voice]}, "voices": [voice]} ({} if absent).
static func index() -> Dictionary:
	if not _loaded:
		_loaded = true
		var text := FileAccess.get_file_as_string(DIR + "index.json") if FileAccess.file_exists(DIR + "index.json") else ""
		var parsed: Variant = JSON.parse_string(text) if text != "" else null
		if parsed is Dictionary:
			_index = parsed
			var lines: Dictionary = _index.get("lines", {})
			for id: String in lines:
				_by_text[String(lines[id].get("text", ""))] = id
	return _index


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


## The line for what a guest says when spoken to (`Visitor.speech()`): the
## line with those very words, else the one for their newest thought.
static func guest_line(v: Visitor, said := "") -> String:
	var text := said if said != "" else v.speech()
	var id := line_for_text(text)
	if id != "":
		return id
	if v.thoughts.is_empty():
		return ""
	return thought_line(String(v.thoughts.keys()[-1]))


static func thought_line(key: String) -> String:
	if key.begins_with("saw:"):
		return "dinos"
	if THOUGHT_LINES.has(key):
		return String(THOUGHT_LINES[key])
	return "incredible" if Game.thought_is_good(key) else "let_down"


## What a guest might remark on unasked as the player walks past ("" =
## nothing worth saying): what is pressing, else their newest thought.
static func remark(v: Visitor) -> String:
	var id := line_for_text(v.speech())
	if id == "greet" or id == "meet_owner":
		id = ""
	if (id == "" or id == "incredible") and not v.thoughts.is_empty():
		id = thought_line(String(v.thoughts.keys()[-1]))
	return id


static func staff_voice(o: Object) -> String:
	if o is ParkManager:
		return PALEO if _is_paleo(o) else MANAGER
	var profile: NpcProfile = o.get("profile")
	return STAFF[0] if profile.male else STAFF[1]


## What a member of staff says when the owner stops for a word. `fresh`: the
## first word for a while (they are spurred on); `spur`: they promise to hurry.
static func staff_lines(o: Object, fresh: bool, spur := true) -> Array[String]:
	if o is ParkManager:
		return ["paula_talk"] if _is_paleo(o) else ["dave_talk"]
	if not fresh and spur:
		return ["staff_still"]
	var hello := "driver_hello"
	if o is Cleaner:
		hello = "cleaner_hello"
	elif o is Gardener:
		hello = "landscaper_hello"
	elif o is Surveyor:
		hello = "services_hello"
	elif o is Medic or o is Helicopter:
		hello = "paramedic_hello"
	elif o is Vehicle:
		var veh := o as Vehicle
		hello = "ranger_hello" if veh.kind == "ranger" else ("mechanic_hello" if veh.kind == "maintenance" else "driver_hello")
		if not veh.job.is_empty() and veh.kind != "tour" and veh.kind != "bus":
			hello = "staff_busy"
	var out: Array[String] = [hello]
	if spur:
		out.append("staff_thanks")
	return out


static func _is_paleo(o: Object) -> bool:
	return Game.paleo != null and (o as ParkManager).adviser == Game.paleo


## The head paleontologist's spoken headline for a piece of her advice ("" if
## she has none). Her advice ids: study:<id>, save:<id>, dig:<site>,
## build:lab, build:hatchery, hatch:<species>, release:<species>.
static func paleo_line(item: Dictionary) -> String:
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
	var id := String(item.get("id", ""))
	var head := id.get_slice(":", 0)
	if head == "fee":
		return "dave_fee_high" if String(item.get("title", "")).begins_with("Lower") else "dave_fee_low"
	if head == "build":
		return String(BUILD_LINES.get(id.get_slice(":", 1), "dave_build"))
	return String(ADVICE_LINES.get(head, ""))
