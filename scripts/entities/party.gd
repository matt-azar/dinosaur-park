class_name Party
extends RefCounted
## Guests who arrive, go round and leave together: a family, a couple, friends,
## or one person on their own. The leader makes every decision for the group
## (from its worst need: the hungriest member, the most tired) and carries the
## group's money; the others follow a step behind and do what the leader does.
## Each member still has their own needs, excitement and opinion of the park.

## [relative frequency per party, kind, ages]. Count individual slots: 696 children,
## 1,500 adults and 279 seniors per 2,475 guests, matching the 1980 age bands.
## Who is who (see `roll` and `cast`): a couple, a pair of seniors, parents and
## grandparents are one man and one woman sharing the party's surname, and the
## children take it too; friends are any mix and each has their own surname, so
## two men or two women together are always friends, never namesakes.
const KINDS: Array = [
	[226, "couple", ["Adult", "Adult"]],
	[149, "family", ["Adult", "Adult", "Child", "Child"]],
	[166, "family", ["Adult", "Adult", "Child"]],
	[128, "alone", ["Adult"]],
	[46, "single_parent", ["Adult", "Child"]],
	[38, "single_parent", ["Adult", "Child", "Child"]],
	[67, "seniors", ["Senior", "Senior"]],
	[27, "family", ["Adult", "Adult", "Child", "Child", "Child"]],
	[29, "grandparents", ["Senior", "Senior", "Child"]],
	[34, "friends", ["Adult", "Adult"]],
	[22, "friends", ["Senior", "Senior"]],
	[12, "friends", ["Adult", "Adult", "Adult"]],
	[12, "friends", ["Adult", "Adult", "Adult", "Adult"]],
	[43, "alone", ["Senior"]],
]
## Kinds whose first two members are a pair: one man, one woman.
const PAIRED: Array[String] = ["couple", "seniors", "family", "grandparents"]
## Where followers walk, in the leader's frame (+z is ahead): beside and behind.
const SLOTS: Array[Vector3] = [
	Vector3(0.55, 0, -0.55), Vector3(-0.55, 0, -0.55), Vector3(0.0, 0, -1.1),
	Vector3(0.55, 0, -1.6), Vector3(-0.55, 0, -1.6),
]

## A party of two walks side by side (the follower on the leader's left, toward
## the middle of the path: Crowd keeps the leader to the right).
const BESIDE := Vector3(0.62, 0, -0.08)

## Match each age group's sex ratio after accounting for the paired slots.
static var _unpaired_male := _unpaired_chances()

static func _unpaired_chances() -> Dictionary:
	var total := {"Child": 0, "Adult": 0, "Senior": 0}
	var paired := total.duplicate()
	for entry: Array in KINDS:
		var ages: Array = entry[2]
		for i in ages.size():
			total[ages[i]] += entry[0]
			if i < 2 and PAIRED.has(entry[1]):
				paired[ages[i]] += entry[0]
	var chances := {}
	for age: String in total:
		chances[age] = (total[age] * NpcProfile.MALE_SHARE[age] - paired[age] * 0.5) / (total[age] - paired[age])
	return chances


var members: Array[Visitor] = []
## (Who leads is one of the things the members' rows go by: `touch`.)
var leader: Visitor = null:
	set(value):
		if value != leader:
			leader = value
			touch()
var surname := ""
var kind := "alone"
## Parties whose members' rows are behind what the script has decided since
## (`touch`): brought up to date by `sync_all`.
static var dirty: Array[Party] = []
var _dirty := false
var _syncing := false


## Picks a kind of party at random: {"kind": String, "ages": Array[String],
## "sexes": Array[String] ("m" or "f" per member)}.
static var _shares := {}

## The share of arriving guests of an age group (from KINDS: children about
## 28%, seniors about 11%).
static func age_share(age: String) -> float:
	if _shares.is_empty():
		var all := 0.0
		for k: Array in KINDS:
			for a: String in k[2]:
				all += float(k[0])
				_shares[a] = float(_shares.get(a, 0.0)) + float(k[0])
		for a: String in _shares:
			_shares[a] = float(_shares[a]) / maxf(1.0, all)
	return float(_shares.get(age, 0.0))


static func roll() -> Dictionary:
	var kind := "alone"
	var ages: Array[String] = ["Adult"]
	var mk: Marketing = Game.marketing
	if mk != null and mk.mixing():
		# Campaigns change who comes (Marketing.party_weight).
		var weights: Array[float] = []
		var sum := 0.0
		for k: Array in KINDS:
			var w := float(k[0]) * mk.party_weight(String(k[1]), k[2])
			weights.append(w)
			sum += w
		var x := Visitor.rng.randf() * sum
		for i in KINDS.size():
			x -= weights[i]
			if x < 0.0 or i == KINDS.size() - 1:
				kind = KINDS[i][1]
				ages.assign(KINDS[i][2])
				break
		return _sexed(kind, ages)
	var total := 0
	for k: Array in KINDS:
		total += int(k[0])
	var r := Visitor.rng.randi() % total
	for k: Array in KINDS:
		r -= int(k[0])
		if r < 0:
			kind = k[1]
			ages.assign(k[2])
			break
	return _sexed(kind, ages)


static func _sexed(kind: String, ages: Array[String]) -> Dictionary:
	var sexes: Array[String] = []
	for i in ages.size():
		if PAIRED.has(kind) and i < 2:
			if i == 0:
				sexes.append("m" if Visitor.rng.randf() < 0.5 else "f")
			else:
				sexes.append("f" if sexes[0] == "m" else "m")
		else:
			sexes.append("m" if Visitor.rng.randf() < _unpaired_male[ages[i]] else "f")
	return {"kind": kind, "ages": ages, "sexes": sexes}


## Each cast member has an age, sex, surname and background, in order (the
## first leads). Everyone shares one surname, except friends, who each have
## their own.
static func cast(info: Dictionary) -> Array[Dictionary]:
	var was := NpcProfile.source
	NpcProfile.source = Visitor.rng   # the guests' own dice (docs/perf/guests.md)
	var out := _cast(info)
	NpcProfile.source = was
	return out


static func _cast(info: Dictionary) -> Array[Dictionary]:
	var kind := String(info["kind"])
	var ages: Array = info["ages"]
	var sexes: Array = info.get("sexes", [])
	var household := NpcProfile.roll_background()
	var family := NpcProfile.surname(household)
	var adults: Array[NpcProfile.Background] = []
	var used := {}
	var out: Array[Dictionary] = []
	for i in ages.size():
		var surname := family
		var group := household
		if kind == "friends":
			group = NpcProfile.roll_background()
			surname = NpcProfile.surname(group)
			while used.has(surname):
				surname = NpcProfile.surname(group)
			used[surname] = true
		elif ages[i] == "Child" and not adults.is_empty():
			group = adults[Visitor.rng.randi() % adults.size()]
		elif i > 0 and Visitor.rng.randf() < 0.20:
			group = NpcProfile.roll_background()
		if ages[i] != "Child":
			adults.append(group)
		out.append({"background": group, "age": String(ages[i]), "sex": String(sexes[i]) if i < sexes.size() else "", "surname": surname})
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
	var f: int = NEED_FIELD[field]
	var low := f == GuestDraw.ENERGY
	var v := 1.0 if low else 0.0
	var k := GuestDraw.kernel
	for m in members:
		if not is_instance_valid(m) or m.dead:
			continue
		var x := k.get_f(m._gid, f)
		v = minf(v, x) if low else maxf(v, x)
	return v


## The rows' fields of the needs (`worst`).
const NEED_FIELD := {"hunger": GuestDraw.HUNGER, "thirst": GuestDraw.THIRST, "bladder": GuestDraw.BLADDER, "energy": GuestDraw.ENERGY}


## The need that should interrupt whatever the party is doing, or "": the
## first of these that presses for any of them (`Visitor._pressing_need`,
## which asked `worst` four times).
func pressing() -> String:
	var k := GuestDraw.kernel
	var bladder := 0.0
	var thirst := 0.0
	var hunger := 0.0
	var energy := 1.0
	for m in members:
		if not is_instance_valid(m) or m.dead:
			continue
		var id := m._gid
		bladder = maxf(bladder, k.get_f(id, GuestDraw.BLADDER))
		thirst = maxf(thirst, k.get_f(id, GuestDraw.THIRST))
		hunger = maxf(hunger, k.get_f(id, GuestDraw.HUNGER))
		energy = minf(energy, k.get_f(id, GuestDraw.ENERGY))
	if bladder > float(Visitor.URGENT["bladder"]):
		return "bladder"
	if thirst > float(Visitor.URGENT["thirst"]):
		return "thirst"
	if hunger > float(Visitor.URGENT["hunger"]):
		return "hunger"
	if energy < 0.25:
		return "energy"
	return ""


## Something the members' rows go by has changed: who leads, who is in the
## party, what the leader is doing (`state`, `activity`, `hidden`, `plan`),
## someone down or dead. `Visitor`'s setters call this. The rows are brought
## up to date before the kernel next steps or draws them (`sync_all`).
func touch() -> void:
	if _dirty or _syncing:
		return
	_dirty = true
	dirty.append(self)


## Brings the rows of every party that changed up to date (ParkSim: before
## each of the kernel's loops).
static func sync_all() -> void:
	var i := 0
	while i < dirty.size():
		var p := dirty[i]
		i += 1
		p._dirty = false
		p.sync()
	dirty.clear()


## What the kernel goes by for this party, in its members' rows: who follows
## whom and where beside them, that the followers do what the leader does
## (`Visitor._mirror`), whether the leader stays by one of them who is down
## (`Visitor._sync_stand_by`), that a party on its way out no longer grows
## hungry, and that a party at a deck, a seat or a play area is drawn by the
## script (SPECIAL). What `Visitor._follow` did for each follower every frame
## until 2026-12-12, done when something changes.
func sync() -> void:
	var k := GuestDraw.kernel
	var lead := leader
	var led := is_instance_valid(lead) and not lead.dead
	if led:
		lead._sync_stand_by()
		# (Which may have sent the leader on, and even out of the park.)
		lead = leader
		led = is_instance_valid(lead) and not lead.dead
	var group := 1 if members.size() > 1 else 0
	var leaving := 1 if led and lead.plan == "leave" else 0
	var special := led and lead._party_special()
	var count := 0
	if led:
		for m in members:
			if m != lead and is_instance_valid(m) and not m.dead:
				count += 1
	var n := 0
	# (What the followers copy marks no change of its own.)
	_syncing = true
	if led:
		if lead.state == Visitor.S.QUEUE:
			Crowd.changed(lead._goal_building)
		elif lead.state == Visitor.S.WAIT_BUS:
			Crowd.changed(lead._bus_from())
	var ordinal := -1
	var live := count + 1 if led else size()
	for m in members:
		ordinal += 1
		if not is_instance_valid(m) or m.dead:
			continue
		var id := m._gid
		k.set_flag(id, GuestDraw.GROUP, group)
		k.set_member(id, ordinal, live)
		if not led or m == lead:
			k.set_f(id, GuestDraw.LEADER, -1.0)
			k.set_flag(id, GuestDraw.NO_NEEDS, 1 if m.plan == "leave" else 0)
		else:
			# (One who is down is a patient first: `Visitor.collapse` and what follows.)
			if m.emergency == "":
				m._mirror(lead)
			k.set_f(id, GuestDraw.LEADER, lead._gid)
			var at := BESIDE if count == 1 else SLOTS[mini(n, SLOTS.size() - 1)]
			k.set_f(id, GuestDraw.SLOTX, at.x)
			k.set_f(id, GuestDraw.SLOTZ, at.z)
			k.set_flag(id, GuestDraw.NO_NEEDS, leaving)
			n += 1
		if special:
			k.set_flag(id, GuestDraw.SPECIAL, 1)
	_syncing = false


## Where member `m` walks relative to the leader (leader's frame): what `sync`
## writes in the follower's row.
func slot(m: Visitor) -> Vector3:
	# Counted in place: how many follow, and which of them `m` is, as
	# `followers()` would list them.
	var count := 0
	var k := -1
	for x in members:
		if x != leader and is_instance_valid(x) and not x.dead:
			if x == m:
				k = count
			count += 1
	if count == 1:
		return BESIDE   # two walk side by side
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
	touch()
	if is_instance_valid(m):
		GuestDraw.kernel.set_f(m._gid, GuestDraw.LEADER, -1.0)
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
		leader.budget += m.budget
		m.cash = 0
		m.budget = 0
		leader.take_lead(m)
