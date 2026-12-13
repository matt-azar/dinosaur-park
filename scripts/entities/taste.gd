class_name Taste
extends RefCounted
## What a guest comes to the park for (Matt, 2026-12-13: "thrill seeker vs fun
## lover vs etc"; he said yes to four leanings). Each guest has one taste,
## rolled at the gate (`roll`, from `ParkSim.spawn_party`) by age, whether the
## party has children, and the marketing campaigns running (`Marketing.taste_push`).
## A guest made by hand (tests) has none ("") and behaves as every guest did
## before tastes.
##
## A taste changes:
##   - how much each dinosaur thrills them (`DIET`: carnivores against
##     herbivores) and each kind of show (`SHOW`: a hunt, a swim, the
##     Brachiosaurus up a giant tree, a hatchling),
##   - a kill seen from where they stand (`Visitor.witness_kill`, only within
##     sight: Matt, 2026-12-13): thrill-seekers love it, nature lovers and
##     family visitors are upset, learners take it as an ordinary hunt,
##   - what gardens and decorations, and the amenities, add (`SCENERY`,
##     `AMENITY`), and how much they mind untidy grounds (`UNTIDY`),
##   - where a party goes (`Visitor._lean`: the share of the party with a
##     taste; the leader decides),
##   - what they say about the visit (`Visitor._taste_verdict`) and their
##     reviews (`Game.feedback` keeps each guest's taste: the Guest Feedback
##     window shows the stars each taste gives).
## All figures are ours.

const KINDS: Array[String] = ["thrill", "nature", "family", "learner"]

## id: one guest, several, what they come for (player text).
const NAMES := {
	"thrill": ["thrill-seeker", "Thrill-seekers", "Come for the carnivores, the hunts and the big views."],
	"nature": ["nature lover", "Nature lovers", "Come for the herbivores, the herds, the gardens and a quiet stroll."],
	"family": ["family visitor", "Families", "Come for a fun day out: play areas, food, souvenirs and baby dinosaurs."],
	"learner": ["learner", "Learners", "Come to learn: as many species as they can see, the museum and the tour."],
}

## Weights by who they are: [thrill, nature, family, learner]. About 27%
## thrill-seekers, 24% nature lovers, 30% family visitors and 19% learners
## come with the usual mix of parties (Party.KINDS).
const WEIGHTS := {
	"Child": [0.35, 0.15, 0.40, 0.10],
	"Adult": [0.40, 0.30, 0.05, 0.25],
	"Adult+kids": [0.15, 0.20, 0.50, 0.15],
	"Senior": [0.10, 0.45, 0.05, 0.40],
	"Senior+kids": [0.05, 0.30, 0.40, 0.25],
}

## Excitement from watching a dinosaur: [carnivore, herbivore].
const DIET := {
	"thrill": [1.35, 0.85],
	"nature": [0.85, 1.25],
	"family": [0.95, 1.05],
	"learner": [1.0, 1.0],
}
## A show's thrill (`Visitor._moment`), by kind of show.
const SHOW := {
	"thrill": {"hunt": 1.6, "swim": 1.0, "giant": 0.8, "newborn": 0.7},
	"nature": {"hunt": 0.6, "swim": 1.3, "giant": 1.5, "newborn": 1.3},
	"family": {"hunt": 0.6, "swim": 1.2, "giant": 1.2, "newborn": 1.6},
	"learner": {"hunt": 1.1, "swim": 1.1, "giant": 1.1, "newborn": 1.1},
}
## What gardens and decorations add to Amenities, what food, drink, souvenirs
## and the rest add, and how much untidy grounds and herds of goats cost.
const SCENERY := {"thrill": 0.6, "nature": 2.0, "family": 1.0, "learner": 1.0}
const AMENITY := {"thrill": 1.0, "nature": 1.0, "family": 1.4, "learner": 1.0}
const UNTIDY := {"thrill": 0.7, "nature": 1.5, "family": 1.0, "learner": 1.0}
## A family visitor's Amenities can reach this much more than anyone's.
const FAMILY_AMENITY_ROOM := 0.05
## What a play area gives a family visitor, against anyone else.
const FAMILY_PLAY := 1.4

## A kill seen (Visitor.witness_kill): what it adds to a thrill-seeker's
## excitement, takes off a nature lover's or family visitor's, and how far
## that upset holds their excitement down for the rest of the visit.
const KILL_THRILL := 0.2
const KILL_UPSET := 0.25
const KILL_CAP := 0.8
## How clear the view must be (ParkMap.sight) for a kill to count.
const KILL_SIGHT := 0.5
## A learner's thrill the first time he gets a good look at a species.
const NEW_SPECIES := 0.05
## What the museum does for a learner, against 0.25 for anyone.
const LEARNER_MUSEUM := 0.4


## A taste for someone of `age` ("Child", "Adult", "Senior") in a party with
## children or not, with the campaigns' pushes: one draw from `rng`.
static func roll(age: String, kids: bool, rng: RandomNumberGenerator) -> String:
	var key := age
	if age != "Child" and kids:
		key += "+kids"
	var w: Array = WEIGHTS.get(key, WEIGHTS["Adult"])
	var push := Game.marketing.taste_push(age) if Game.marketing != null else {}
	var total := 0.0
	var ws: Array[float] = []
	for i in KINDS.size():
		var x := float(w[i]) + float(push.get(KINDS[i], 0.0))
		ws.append(x)
		total += x
	var r := rng.randf() * total
	for i in KINDS.size():
		r -= ws[i]
		if r < 0.0:
			return KINDS[i]
	return KINDS[KINDS.size() - 1]


## "thrill-seeker"; "" for none.
static func one(t: String) -> String:
	return String(NAMES[t][0]) if NAMES.has(t) else ""


## "Thrill-seekers".
static func many(t: String) -> String:
	return String(NAMES[t][1]) if NAMES.has(t) else ""


static func desc(t: String) -> String:
	return String(NAMES[t][2]) if NAMES.has(t) else ""


## Excitement from an animal: carnivore or herbivore.
static func diet(t: String, carnivore: bool) -> float:
	if not DIET.has(t):
		return 1.0
	return float(DIET[t][0 if carnivore else 1])


static func show(t: String, what: String) -> float:
	if not SHOW.has(t):
		return 1.0
	return float(SHOW[t].get(what, 1.0))


static func scenery(t: String) -> float:
	return float(SCENERY.get(t, 1.0))


static func amenity(t: String) -> float:
	return float(AMENITY.get(t, 1.0))


static func untidy(t: String) -> float:
	return float(UNTIDY.get(t, 1.0))


## The mix of guests in the park now (day guests and resort guests alike):
## taste -> share, and "n", how many have a taste.
static func mix() -> Dictionary:
	var out := {"n": 0}
	for t in KINDS:
		out[t] = 0.0
	var n := 0
	for v in Game.visitors:
		if v.dead or not out.has(v.taste):
			continue
		out[v.taste] = float(out[v.taste]) + 1.0
		n += 1
	for t in KINDS:
		out[t] = float(out[t]) / maxf(1.0, n)
	out["n"] = n
	return out
