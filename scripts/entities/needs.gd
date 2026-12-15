class_name Needs
## Hunger, thirst, the bladder and energy (0 to 1; energy 1 is fresh), one
## model for whoever has them (Matt's one-implementation rule, 2026-12-13).
##
## What a service does for them (`serve`) is the same for a guest
## (`Visitor._apply_service`, which adds his thoughts and the money) and the
## owner (at a stand's counter, a building's door, indoors), with the few
## figures where the two differ as parameters.
##
## The owner's needs run on foot (`step_owner`) by his mode's figures: a
## park's (`PARK`) are mild and never hurt him (Matt, 2026-12-12: no hunger
## or injuries in parks), a reserve's (`RESERVE`) are the survival figures
## in `Survival`, where going hungry and thirsty costs health (`Survival.tick`).
## Guests' needs grow in their rows (`docs/perf/guests.md`).

## Energy a full meal gives: a guest, the owner (ours, both).
const MEAL_ENERGY := 0.35
const OWNER_MEAL_ENERGY := 0.3
const REST_ENERGY := 0.5            # a seat indoors, a guest's bench
const SHELTER_ENERGY := 0.15        # a guest out of the rain (the owner only keeps dry)

## How the owner's needs run, in game-seconds from none to full (0: never).
##   hunger, thirst, bladder   the needs (a reserve has no bladder: it stays empty)
##   tire                      awake, from fresh to spent
##   tire_moving               he tires only while walking (a park), or all the time awake
##   rest_busy                 what he is doing when he rests (`Player.busy`)
##   rest                      from spent to fresh, resting
##   rest_needs                hunger and thirst while resting, a share of awake
const PARK := {"hunger": 600.0, "thirst": 500.0, "bladder": 520.0, "tire": 700.0, "tire_moving": true,
	"rest_busy": "sit", "rest": 12.0, "rest_needs": 1.0}
const RESERVE := {"hunger": Survival.HUNGER_TIME, "thirst": Survival.THIRST_TIME, "bladder": 0.0,
	"tire": Survival.AWAKE_TIME, "tire_moving": false, "rest_busy": "camp", "rest": Survival.SLEEP_TIME,
	"rest_needs": Survival.SLEEP_NEEDS}


## The owner's two food and water bars, also used by a played animal.
static func step_food(body: Node3D, dt: float, hunger_s: float, thirst_s: float) -> void:
	body.hunger = minf(1.0, body.hunger + dt / hunger_s)
	body.thirst = minf(1.0, body.thirst + dt / thirst_s)


## A game-step of `sdt` of the owner's needs by `m` (PARK or RESERVE).
static func step_owner(pl: Player, sdt: float, m: Dictionary) -> void:
	var resting: bool = pl.busy == String(m["rest_busy"])
	var needs := sdt * (float(m["rest_needs"]) if resting else 1.0)
	step_food(pl, needs, float(m["hunger"]), float(m["thirst"]))
	var bladder := float(m["bladder"])
	pl.bladder = minf(1.0, pl.bladder + needs / bladder) if bladder > 0.0 else 0.0
	if resting:
		pl.energy = minf(1.0, pl.energy + sdt / float(m["rest"]))
	elif pl.moving or not m["tire_moving"]:
		pl.energy = maxf(0.0, pl.energy - sdt / float(m["tire"]))


## What the service `serves` (a building's `"serves"`) does for `who`'s needs
## (a Visitor or the Player): true if it did anything. `owner`: the owner's
## figures (his meal, no rest from a shelter). A night's `"room"` makes a guest
## fresh at once; the owner sleeps till morning instead (`Player.sleep_till_morning`).
static func serve(who: Variant, serves: String, owner := false) -> bool:
	match serves:
		"hunger":
			who.hunger = 0.0
		"thirst":
			who.thirst = 0.0
		"meal":
			who.hunger = 0.0
			who.thirst = 0.0
			who.energy = minf(1.0, float(who.energy) + (OWNER_MEAL_ENERGY if owner else MEAL_ENERGY))
		"bladder":
			who.bladder = 0.0
		"rest":
			who.energy = minf(1.0, float(who.energy) + REST_ENERGY)
		"shelter":
			if owner:
				return false
			who.energy = minf(1.0, float(who.energy) + SHELTER_ENERGY)
		"room":
			if owner:
				return false
			who.energy = 1.0
		_:
			return false
	return true
