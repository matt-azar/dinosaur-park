class_name Ailments
extends RefCounted
## What wears the owner down on foot in a nature reserve beyond hunger and
## thirst (Matt, 2026-12-12, from the survival list he approved: injuries,
## food that spoils and makes him sick, cold rain at night; not boiling
## water). All of it runs from `Survival.tick`. The figures are ours.
##
## Injuries: a bite leaves him bleeding (`Player.bleed`: health still to lose,
## BLEED_OF_BITE of what the bite took, running out at BLEED_RATE) and a hard
## one may sprain his leg (`Player.sprain`, seconds: he limps at SPRAIN_PACE
## and cannot run). A bandage (H) stops the bleeding at once, or binds the
## leg (BOUND_PACE, and it mends in half the time). He starts with two and
## makes more from two lengths of fiber (the bark and vine a felled tree gives).
##
## Food: raw meat keeps RAW_KEEPS, cooked COOKED_KEEPS, in his pack or the
## locker, then it is thrown away. Meat eaten raw makes him sick RAW_SICK of
## the time (`Player.sick`, seconds: thirst and hunger grow faster, his health
## slips, he cannot run and does not heal).
##
## Cold: rain or a swim wets him (`Player.wet`). He dries by a fire, indoors
## or in the day's sun. Wet in the open at night he grows cold
## (`Player.cold`), and once chilled through his health drains and he tires
## faster until he gets to a fire or into his cabin.

const BLEED_OF_BITE := 0.6
const BLEED_RATE := 1.0 / 240.0     # health a game-second
const SPRAIN_BITE := 0.12           # a bite taking this much health may sprain
const SPRAIN_CHANCE := 0.4
const SPRAIN_TIME := 360.0
const SPRAIN_PACE := 0.55
const BOUND_PACE := 0.8
const BANDAGES := 2                 # in his pack to start with
const BANDAGE_FIBER := 2
const FIBER_MOST := 20
const TREE_FIBER := 2               # fiber a felled tree gives
const RAW_KEEPS := 480.0            # a day
const COOKED_KEEPS := 1440.0        # three days
const RAW_SICK := 0.5
const SICK_TIME := 240.0
const SICK_THIRST := 2.5
const SICK_HUNGER := 1.5
const SICK_HARM := 1.0 / 1200.0     # health a game-second
const WET_IN := 25.0                # game-seconds of rain to soak him
const DRY_SUN := 150.0
const DRY_ROOF := 60.0
const DRY_FIRE := 30.0
const FIRE_WARMS := 4.5             # meters from a burning fire
const COLD_IN := 75.0               # game-seconds wet in the night air to chill through
const WARM_IN := 45.0
const COLD_KILLS := 420.0           # game-seconds chilled through from full health to none
const COLD_TIRES := 1.6             # his energy runs down this much faster, chilled

static var sure := -1               # tests: 1 every chance comes up, 0 none, -1 by the dice


static func _chance(p: float) -> bool:
	return Sim.stream("ailments").randf() < p if sure < 0 else sure == 1


## A bite took `share` of his health.
static func bitten(pl: Player, share: float) -> void:
	if not Game.reserve or (Game.mission != null and is_instance_valid(Game.mission)):
		return
	var was := pl.bleed
	pl.bleed = minf(0.6, pl.bleed + share * BLEED_OF_BITE)
	if was <= 0.0 and pl.bleed > 0.0:
		pl.say("You", "Bleeding. %s bandages it." % Keys.short("bandage"))
	# The bites of the last few seconds together (`Player._bite_sum`): one roll a mauling.
	if pl.sprain <= 0.0 and pl._bite_sum >= SPRAIN_BITE and not pl._bite_rolled:
		pl._bite_rolled = true
		if not _chance(SPRAIN_CHANCE):
			return
		pl.sprain = SPRAIN_TIME
		pl.sprain_bound = false
		pl.run_on = false
		pl.say("You", "Sprained leg. No running.")


static func pace(pl: Player) -> float:
	if not Game.reserve or pl.sprain <= 0.0:
		return 1.0
	return BOUND_PACE if pl.sprain_bound else SPRAIN_PACE


static func can_run(pl: Player) -> bool:
	return pl.sprain <= 0.0 and pl.sick <= 0.0


static func sheltered(pl: Player) -> bool:
	return pl.inside != null or pl.hut != null


static func by_fire(pl: Player) -> bool:
	return Campfire.near(pl.position, FIRE_WARMS) != null


static func raining() -> bool:
	return Game.events != null and Game.events.weather == "storm" and Game.events.storm > 0.25


## A game-step of all of it: the cause if he died of one ("of blood loss", "of cold", "of sickness").
static func tick(pl: Player, sdt: float) -> String:
	var cause := ""
	if pl.bleed > 0.0:
		var lose := minf(pl.bleed, BLEED_RATE * sdt)
		pl.bleed -= lose
		pl.health -= lose
		pl._hurt_t = 0.0
		if pl.health <= 0.0:
			cause = "of blood loss"
	if pl.sprain > 0.0:
		pl.sprain = maxf(0.0, pl.sprain - sdt * (2.0 if pl.sprain_bound else 1.0))
		if pl.sprain <= 0.0:
			pl.sprain_bound = false
			pl.say("You", "Leg mended.")
	if pl.sick > 0.0:
		pl.sick = maxf(0.0, pl.sick - sdt)
		pl.thirst = minf(1.0, pl.thirst + sdt * (SICK_THIRST - 1.0) / Survival.THIRST_TIME)
		pl.hunger = minf(1.0, pl.hunger + sdt * (SICK_HUNGER - 1.0) / Survival.HUNGER_TIME)
		pl.health -= sdt * SICK_HARM
		pl._hurt_t = 0.0
		pl.run_on = false
		if pl.health <= 0.0 and cause == "":
			cause = "of sickness"
		if pl.sick <= 0.0:
			pl.say("You", "Stomach settled.")
	# Wet and cold.
	var roof := sheltered(pl)
	var fire := by_fire(pl)
	if not roof and (raining() or pl.swimming):
		pl.wet = minf(1.0, pl.wet + sdt / (WET_IN if not pl.swimming else 2.0))
	elif fire:
		pl.wet = maxf(0.0, pl.wet - sdt / DRY_FIRE)
	elif roof:
		pl.wet = maxf(0.0, pl.wet - sdt / DRY_ROOF)
	elif not Game.dark():
		pl.wet = maxf(0.0, pl.wet - sdt / DRY_SUN)
	var was := pl.cold
	if pl.wet > 0.3 and Game.dark() and not roof and not fire:
		pl.cold = minf(1.0, pl.cold + sdt / COLD_IN)
	else:
		pl.cold = maxf(0.0, pl.cold - sdt / (WARM_IN * (0.4 if fire or roof else 1.0)))
	if pl.cold >= 1.0:
		if was < 1.0:
			pl.say("You", "Chilled through. Find a fire.")
		pl.health -= sdt / COLD_KILLS
		pl._hurt_t = 0.0
		pl.energy = maxf(0.0, pl.energy - sdt * (COLD_TIRES - 1.0) / Survival.AWAKE_TIME)
		if pl.health <= 0.0 and cause == "":
			cause = "of cold"
	elif was < 0.35 and pl.cold >= 0.35:
		pl.say("You", "Wet and cold. Find a fire.")
	_spoil(pl, sdt)
	return cause


## H: a bandage on the bleeding, else on the sprained leg. Makes one from
## fiber if he has none.
static func bandage(pl: Player) -> bool:
	if pl.bleed <= 0.0 and (pl.sprain <= 0.0 or pl.sprain_bound):
		pl.say("You", "Nothing to bandage.")
		return false
	if int(pl.pack.get("bandage", 0)) <= 0 and not make(pl, "bandage", true):
		pl.say("You", "No bandage. One takes %d fiber." % BANDAGE_FIBER)
		return false
	pl.pack["bandage"] = int(pl.pack.get("bandage", 0)) - 1
	pl.gesture("pick_up")
	if pl.bleed > 0.0:
		pl.bleed = 0.0
		pl.say("You", "Bleeding stopped.")
	else:
		pl.sprain_bound = true
		pl.say("You", "Leg bound.")
	return true


## What he can make by hand: what it takes.
const RECIPES := {
	"bandage": {"fiber": 2},
	"spear": {"wood": 2, "fiber": 1},
}
const MADE_NAMES := {"bandage": "a bandage", "spear": "a spear"}


static func can_make(pl: Player, what: String) -> bool:
	if what == "spear" and int(pl.pack.get("spear", 0)) > 0:
		return false
	var needs: Dictionary = RECIPES[what]
	for k: String in needs:
		if int(pl.pack.get(k, 0)) < int(needs[k]):
			return false
	return true


static func needs_text(what: String) -> String:
	var parts: Array[String] = []
	var needs: Dictionary = RECIPES[what]
	for k: String in needs:
		parts.append("%d %s" % [int(needs[k]), k])
	return ", ".join(parts)


static func make(pl: Player, what: String, quiet := false) -> bool:
	if not can_make(pl, what):
		if not quiet:
			pl.say("You", "You have a spear." if what == "spear" and int(pl.pack.get("spear", 0)) > 0 else "Needs %s." % needs_text(what))
		return false
	var needs: Dictionary = RECIPES[what]
	for k: String in needs:
		pl.pack[k] = int(pl.pack.get(k, 0)) - int(needs[k])
	pl.pack[what] = int(pl.pack.get(what, 0)) + 1
	if not quiet:
		pl.say("You", "Made %s." % MADE_NAMES[what])
	return true


# --- Meat that spoils --------------------------------------------------------------

## `n` portions of `kind` ("raw", "cooked") of age `age` into the stack `p`:
## the stack's age is the mean.
static func add_meat(p: Dictionary, kind: String, n: int, age := 0.0) -> void:
	if n <= 0:
		return
	var had := int(p.get(kind, 0))
	p[kind + "_t"] = (float(p.get(kind + "_t", 0.0)) * had + age * n) / float(had + n)
	p[kind] = had + n


static func keeps(kind: String) -> float:
	return RAW_KEEPS if kind == "raw" else COOKED_KEEPS


## Game-seconds until the stack of `kind` in `p` spoils.
static func keeps_left(p: Dictionary, kind: String) -> float:
	return maxf(0.0, keeps(kind) - float(p.get(kind + "_t", 0.0)))


static func _age(p: Dictionary, sdt: float) -> Array[String]:
	var gone: Array[String] = []
	for kind: String in ["raw", "cooked"]:
		if int(p.get(kind, 0)) <= 0:
			p[kind + "_t"] = 0.0
			continue
		p[kind + "_t"] = float(p.get(kind + "_t", 0.0)) + sdt
		if float(p[kind + "_t"]) >= keeps(kind):
			p[kind] = 0
			p[kind + "_t"] = 0.0
			gone.append(kind)
	return gone


static func _spoil(pl: Player, sdt: float) -> void:
	for kind in _age(pl.pack, sdt):
		pl.say("You", "Your %s meat spoiled." % kind)
	for o: Vector2i in Camp.stores:
		for kind in _age(Camp.stores[o], sdt):
			Game.post("The %s meat in your locker spoiled." % kind, "warn", true)
	if not Camp.dropped.is_empty():
		_age(Camp.dropped, sdt)


## He ate a raw portion. Not in a mission, which has no ailments (`bitten`,
## and `Survival.tick` never wears a sickness off there).
static func ate_raw(pl: Player) -> void:
	if Game.mission != null and is_instance_valid(Game.mission):
		return
	if _chance(RAW_SICK):
		var was := pl.sick
		pl.sick = SICK_TIME
		if was <= 0.0:
			pl.say("You", "The raw meat made you sick.")


## The lines for the HUD above his vitals: [text, color].
static func status(pl: Player) -> Array:
	var out: Array = []
	if pl.bleed > 0.0:
		out.append(["Bleeding. %s: bandage" % Keys.short("bandage"), Color(1.0, 0.45, 0.4)])
	if pl.sprain > 0.0:
		out.append(["Sprained leg, bound" if pl.sprain_bound else "Sprained leg. %s: bind it" % Keys.short("bandage"), Color(1.0, 0.75, 0.45)])
	if pl.sick > 0.0:
		out.append(["Sick", Color(0.75, 0.9, 0.45)])
	if pl.cold >= 1.0:
		out.append(["Chilled through. Find a fire", Color(0.6, 0.85, 1.0)])
	elif pl.cold > 0.35:
		out.append(["Cold and wet", Color(0.7, 0.88, 1.0)])
	elif pl.wet > 0.3:
		out.append(["Wet", Color(0.75, 0.85, 0.95)])
	return out


static func reset(pl: Player) -> void:
	pl.bleed = 0.0
	pl.sprain = 0.0
	pl.sprain_bound = false
	pl.sick = 0.0
	pl.wet = 0.0
	pl.cold = 0.0
