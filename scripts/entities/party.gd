class_name Party
extends RefCounted
## Guests who arrive, go round and leave together: a family, a couple, friends,
## or one person on their own. The leader makes every decision for the group
## (from its worst need: the hungriest member, the most tired) and carries the
## group's money; the others follow a step behind and do what the leader does.
## Each member still has their own needs, excitement and opinion of the park.

## [share, kind, ages]. "Adult" may be a senior for people on their own.
## An estimate of a theme park's gate: mean party about 2.7, a third children.
const KINDS: Array = [
	[25, "couple", ["Adult", "Adult"]],
	[20, "family", ["Adult", "Adult", "Child", "Child"]],
	[16, "family", ["Adult", "Adult", "Child"]],
	[12, "alone", ["Adult"]],
	[5, "single_parent", ["Adult", "Child"]],
	[5, "single_parent", ["Adult", "Child", "Child"]],
	[7, "seniors", ["Senior", "Senior"]],
	[5, "family", ["Adult", "Adult", "Child", "Child", "Child"]],
	[3, "grandparents", ["Senior", "Senior", "Child"]],
	[1, "friends", ["Adult", "Adult", "Adult"]],
	[1, "friends", ["Adult", "Adult", "Adult", "Adult"]],
]
## Where followers walk, in the leader's frame (+z is ahead): beside and behind.
const SLOTS: Array[Vector3] = [
	Vector3(0.55, 0, -0.55), Vector3(-0.55, 0, -0.55), Vector3(0.0, 0, -1.1),
	Vector3(0.55, 0, -1.6), Vector3(-0.55, 0, -1.6),
]

var members: Array[Visitor] = []
var leader: Visitor = null
var surname := ""
var kind := "alone"


## Picks a kind of party at random: {"kind": String, "ages": Array[String]}.
static func roll() -> Dictionary:
	var total := 0
	for k: Array in KINDS:
		total += int(k[0])
	var r := randi() % total
	for k: Array in KINDS:
		r -= int(k[0])
		if r < 0:
			var ages: Array[String] = []
			ages.assign(k[2])
			if k[1] == "alone" and randf() < 0.2:
				ages = ["Senior"]
			return {"kind": k[1], "ages": ages}
	return {"kind": "alone", "ages": ["Adult"] as Array[String]}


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


## "The Garcia family (4)", "Ada and Ben Garcia", "Kai and friends".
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
