class_name Party
extends RefCounted
## Guests who arrive, go round and leave together: a family, a couple, friends,
## or one person on their own. The leader makes every decision for the group
## (from its worst need: the hungriest member, the most tired) and carries the
## group's money; the others follow a step behind and do what the leader does.
## Each member still has their own needs, excitement and opinion of the park.

## [share, kind, ages]. "Adult" may be a senior for people on their own.
## An estimate of a theme park's gate: mean party about 2.7, a third children.
## Who is who (see `roll` and `cast`): a couple, a pair of seniors, parents and
## grandparents are one man and one woman sharing the party's surname, and the
## children take it too; friends are any mix and each has their own surname, so
## two men or two women together are always friends, never namesakes.
const KINDS: Array = [
	[22, "couple", ["Adult", "Adult"]],
	[20, "family", ["Adult", "Adult", "Child", "Child"]],
	[16, "family", ["Adult", "Adult", "Child"]],
	[12, "alone", ["Adult"]],
	[5, "single_parent", ["Adult", "Child"]],
	[5, "single_parent", ["Adult", "Child", "Child"]],
	[6, "seniors", ["Senior", "Senior"]],
	[5, "family", ["Adult", "Adult", "Child", "Child", "Child"]],
	[3, "grandparents", ["Senior", "Senior", "Child"]],
	[3, "friends", ["Adult", "Adult"]],
	[1, "friends", ["Senior", "Senior"]],
	[1, "friends", ["Adult", "Adult", "Adult"]],
	[1, "friends", ["Adult", "Adult", "Adult", "Adult"]],
]
## Kinds whose first two members are a pair: one man, one woman.
const PAIRED: Array[String] = ["couple", "seniors", "family", "grandparents"]
## Where followers walk, in the leader's frame (+z is ahead): beside and behind.
const SLOTS: Array[Vector3] = [
	Vector3(0.55, 0, -0.55), Vector3(-0.55, 0, -0.55), Vector3(0.0, 0, -1.1),
	Vector3(0.55, 0, -1.6), Vector3(-0.55, 0, -1.6),
]

var members: Array[Visitor] = []
var leader: Visitor = null
var surname := ""
var kind := "alone"


## Picks a kind of party at random: {"kind": String, "ages": Array[String],
## "sexes": Array[String] ("m" or "f" per member)}.
static func roll() -> Dictionary:
	var total := 0
	for k: Array in KINDS:
		total += int(k[0])
	var r := randi() % total
	var kind := "alone"
	var ages: Array[String] = ["Adult"]
	for k: Array in KINDS:
		r -= int(k[0])
		if r < 0:
			kind = k[1]
			ages.assign(k[2])
			break
	if kind == "alone" and randf() < 0.2:
		ages = ["Senior"]
	var sexes: Array[String] = []
	for i in ages.size():
		sexes.append("m" if randf() < 0.5 else "f")
	if PAIRED.has(kind):
		# The pair: one of each, either may lead.
		sexes[1] = "f" if sexes[0] == "m" else "m"
	return {"kind": kind, "ages": ages, "sexes": sexes}


## Who comes in for a rolled party: [{"age", "sex", "surname"}] in order (the
## first leads). Everyone shares one surname, except friends, who each have
## their own.
static func cast(info: Dictionary) -> Array[Dictionary]:
	var names := Visitor.LAST_NAMES
	var kind := String(info["kind"])
	var ages: Array = info["ages"]
	var sexes: Array = info.get("sexes", [])
	var family := names[randi() % names.size()]
	var used := {}
	var out: Array[Dictionary] = []
	for i in ages.size():
		var surname := family
		if kind == "friends":
			surname = names[randi() % names.size()]
			while used.has(surname):
				surname = names[randi() % names.size()]
			used[surname] = true
		out.append({"age": String(ages[i]), "sex": String(sexes[i]) if i < sexes.size() else "", "surname": surname})
	return out


## What is wrong with a party's make-up ("" if it follows the rules): `people`
## is [{"age", "sex", "surname"}] as `cast` gives it.
static func problem(kind: String, people: Array[Dictionary]) -> String:
	var grown: Array[Dictionary] = []
	for p in people:
		if p["age"] != "Child":
			grown.append(p)
	if grown.is_empty():
		return "no adult"
	for i in grown.size():
		for j in range(i + 1, grown.size()):
			var same_name: bool = grown[i]["surname"] == grown[j]["surname"]
			var same_sex: bool = grown[i]["sex"] == grown[j]["sex"]
			if same_name and same_sex:
				return "two %s sharing a surname" % ("men" if grown[i]["sex"] == "m" else "women")
			if kind == "friends" and same_name:
				return "friends sharing a surname"
	for p in people:
		if p["age"] != "Child":
			continue
		var found := false
		for g in grown:
			found = found or g["surname"] == p["surname"]
		if not found:
			return "a child with nobody's surname"
	match kind:
		"couple", "seniors":
			if people.size() != 2 or grown.size() != 2 or grown[0]["surname"] != grown[1]["surname"]:
				return "a couple must be two adults with one surname"
		"family", "grandparents":
			if grown.size() != 2 or grown[0]["surname"] != grown[1]["surname"] or people.size() < 3:
				return "a family must be two parents with one surname and children"
		"single_parent":
			if grown.size() != 1 or people.size() < 2:
				return "one parent and children"
		"alone":
			if people.size() != 1:
				return "alone means one"
		"friends":
			if people.size() < 2:
				return "friends come in twos or more"
	return ""


## Members still in the park.
func size() -> int:
	var n := 0
	for m in members:
		if is_instance_valid(m) and not m.dead:
			n += 1
	return n


func followers() -> Array[Visitor]:
	var out: Array[Visitor] = []
	for m in members:
		if m != leader and is_instance_valid(m) and not m.dead:
			out.append(m)
	return out


## The most pressing value of a need across the group (lowest for energy).
func worst(field: String) -> float:
	var v := 1.0 if field == "energy" else 0.0
	for m in members:
		if not is_instance_valid(m) or m.dead:
			continue
		var x := float(m.get(field))
		v = minf(v, x) if field == "energy" else maxf(v, x)
	return v


## Where member `m` walks relative to the leader (leader's frame).
func slot(m: Visitor) -> Vector3:
	var k := followers().find(m)
	return SLOTS[clampi(k, 0, SLOTS.size() - 1)]


## "The Garcia family (4)", "Ada and Ben Garcia", "Kai and friends (3)", "Kai and Leo (friends)".
func label() -> String:
	var n := size()
	if n <= 1 or leader == null:
		return leader.display_name if leader != null else ""
	match kind:
		"couple", "seniors":
			var firsts: Array[String] = []
			for m in members:
				if is_instance_valid(m) and not m.dead:
					firsts.append(m.first_name)
			return "%s %s" % [" and ".join(firsts), surname]
		"friends":
			if n == 2:
				var pair: Array[String] = []
				for m in members:
					if is_instance_valid(m) and not m.dead:
						pair.append(m.first_name)
				return "%s (friends)" % " and ".join(pair)
			return "%s and friends (%d)" % [leader.first_name, n]
	return "The %s family (%d)" % [surname, n]


## Takes a member out (they left or were killed). If it was the leader, the
## next adult (or anyone) takes over, with the purse.
func remove(m: Visitor) -> void:
	members.erase(m)
	if m != leader:
		return
	leader = null
	for want: String in ["Adult", "Senior", "Child"]:
		for o in members:
			if is_instance_valid(o) and not o.dead and o.age_group == want:
				leader = o
				break
		if leader != null:
			break
	if leader != null:
		leader.cash += m.cash
		m.cash = 0
		leader.take_lead(m)
