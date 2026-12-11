class_name Survival
extends RefCounted
## The owner on foot in a nature reserve (Matt, 2026-12-11: "Give the player
## health and a need for food and water. Dying just returns the player to
## normal overview mode."). Only in a reserve and only in walk mode: his
## hunger and thirst grow (`HUNGER_TIME`, `THIRST_TIME`), at the full of
## either his health drains (`STARVE_TIME`, `PARCH_TIME`), and he heals only
## fed and watered. He drinks with E at a lake or a pond, never the sea
## (`ParkMap.is_sea`), and cuts meat with E at a carcass to cook and eat
## (see Camp). At no health he dies
## (`die`): a message says how, the view goes back to the park, and the next
## walk starts afresh (`Player.revive`). He needs sleep too (Matt,
## 2026-12-11): `Player.energy` runs down over AWAKE_TIME awake, Z sleeps
## (`Player.sleep_rough`) once it is under SLEEPY, a night's sleep
## (SLEEP_TIME) makes it whole, under WEARY he cannot run, and at none he
## falls asleep where he stands (`Player.collapse`). Asleep, hunger and thirst
## grow at SLEEP_NEEDS of the waking rate. The figures are ours.

const HUNGER_TIME := 960.0      # game-seconds from fed to starving (two days)
const THIRST_TIME := 480.0      # from watered to parched (one day)
const STARVE_TIME := 300.0      # game-seconds from full health to none, starving
const PARCH_TIME := 150.0       # parched
const HEAL_BELOW := 0.8         # heals only with hunger and thirst under this
const REACH := 3.0              # meters to a carcass
const WATER_REACH := 1          # cells to the water's edge
const AWAKE_TIME := 900.0       # game-seconds awake from rested to spent (a day and a quarter)
const SLEEP_TIME := 220.0       # game-seconds asleep from spent to rested (under a night)
const SLEEPY := 0.75            # energy under which he can sleep
const WEARY := 0.15             # energy under which he cannot run
const SLEEP_NEEDS := 0.5        # hunger and thirst asleep, as a share of awake


static func active(pl: Player) -> bool:
	return Game.reserve and pl != null and pl.rig != null and pl.rig.walking()


## A game-step of hunger and thirst; returns the cause if he died of it.
static func tick(pl: Player, sdt: float) -> String:
	var asleep := pl.busy == "camp"
	var needs := sdt * (SLEEP_NEEDS if asleep else 1.0)
	pl.hunger = minf(1.0, pl.hunger + needs / HUNGER_TIME)
	pl.thirst = minf(1.0, pl.thirst + needs / THIRST_TIME)
	pl.bladder = 0.0
	if asleep:
		pl.energy = minf(1.0, pl.energy + sdt / SLEEP_TIME)
	else:
		pl.energy = maxf(0.0, pl.energy - sdt / AWAKE_TIME)
		if pl.energy <= 0.0:
			pl.collapse()
	var loss := 0.0
	if pl.hunger >= 1.0:
		loss += sdt / STARVE_TIME
	if pl.thirst >= 1.0:
		loss += sdt / PARCH_TIME
	if loss > 0.0:
		pl.health -= loss
		if pl.health <= 0.0:
			return "of thirst" if pl.thirst >= 1.0 else "of hunger"
	return ""


static func may_heal(pl: Player) -> bool:
	return not Game.reserve or (pl.hunger < HEAL_BELOW and pl.thirst < HEAL_BELOW)


## What E would do here: eat, drink, or a word on the sea. {} if nothing.
static func target(pl: Player) -> Dictionary:
	var fire := Campfire.near(pl.position, Campfire.REACH)
	if fire != null:
		if int(pl.pack["raw"]) > 0:
			return {"obj": fire, "prompt": "E: cook your meat (%d)" % pl.pack["raw"], "survival": "fire"}
		if int(pl.pack["wood"]) > 0:
			return {"obj": fire, "prompt": "E: put wood on the fire", "survival": "fire"}
	var food := carcass_near(pl.position)
	if food != null:
		return {"obj": food, "prompt": "E: cut meat from the %s" % _name(food), "survival": "cut"}
	var water := water_near(pl.position)
	if water == 1 and pl.thirst > 0.02:
		return {"obj": null, "prompt": "E: drink", "survival": "drink"}
	if water == 2 and pl.thirst > 0.25:
		return {"obj": null, "prompt": "Seawater. Find a lake or a pond to drink from.", "survival": "sea"}
	var hut := Camp.hut_near(pl.position)
	if hut != null:
		return {"obj": hut, "prompt": "E: sleep in the hut     I: its store" if pl.energy <= SLEEPY else "I: the hut's store", "survival": "hut"}
	return {}


static func use(pl: Player, t: Dictionary) -> void:
	match String(t.get("survival", "")):
		"cut":
			var c: Node3D = Game.live(t.get("obj"))
			if c == null or Livestock.meat_on(c) <= 0.05:
				return
			Camp.cut_meat(pl, c)
		"fire":
			var f: Campfire = Game.live(t.get("obj"))
			if f != null:
				Camp.at_fire(pl, f)
		"hut":
			if pl.energy <= SLEEPY:
				pl.sleep_in_hut(Game.live(t.get("obj")))
			else:
				pl.pack_open = true
		"drink":
			pl.thirst = 0.0
			pl.say("You", "You drink your fill.")


## The nearest carcass with meat on it within REACH: a goat, a pig or a dinosaur.
static func carcass_near(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := REACH * REACH
	if Game.livestock != null:
		for a in Game.livestock.animals:
			if not a.dead or a.meat <= 0.05:
				continue
			var d := Vector2(a.position.x - p.x, a.position.z - p.z).length_squared()
			if d < best_d:
				best_d = d
				best = a
	for d in Game.dinosaurs:
		if not d.dead or d.carcass <= 0.0 or d.is_queued_for_deletion():
			continue
		var reach := REACH + d.girth()
		var dist := Vector2(d.position.x - p.x, d.position.z - p.z).length_squared()
		if dist < reach * reach and dist < best_d + d.girth() * d.girth() * 4.0:
			best_d = dist
			best = d
	return best


## 1: fresh water within reach, 2: only the sea, 0: none.
static func water_near(p: Vector3) -> int:
	var map := Game.map
	var c := map.world_to_cell(p)
	var sea := false
	for dz in range(-WATER_REACH, WATER_REACH + 1):
		for dx in range(-WATER_REACH, WATER_REACH + 1):
			var o := c + Vector2i(dx, dz)
			if not map.in_bounds(o) or not map.is_water(o) or map.is_bridge(o):
				continue
			if map.is_sea(o):
				sea = true
			else:
				return 1
	return 2 if sea else 0


static func _name(c: Node3D) -> String:
	if c is Dinosaur:
		return String(Game.SPECIES[(c as Dinosaur).species]["name"])
	return String((c as Stock).kind)


## He died: how, back to the park view, and a fresh start next time.
static func die(pl: Player, how: String) -> void:
	pl.deaths += 1
	pl.end_talk()
	Game.post("You died %s." % how, "alert")
	var rig := pl.rig
	pl.revive()
	if rig != null and rig.walking():
		rig.toggle_walk()
