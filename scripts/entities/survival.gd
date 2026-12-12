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


const CANTEEN := 4              # sips his canteen holds (2026-12-11, ours)
const SIP := 0.3                # thirst a sip takes off: a full canteen is a day's water and a bit
const HOUR := 30.0              # game-seconds in an hour of daylight (DAY_LENGTH over 16)
# Foraging (2026-12-11, ours): fruit, nuts and shoots off an ordinary tree.
# Matt, 2026-12-12: only a quarter of the trees bear any, and what is picked
# grows back at the grass's rate (`Wildlife.bears`, `forage_left`).
const FORAGE_TAKE := 0.2         # a tree's worth one handful takes (five to strip it)
const FORAGE_MEAL := 0.07        # hunger a handful takes off in the wet season
const FORAGE_DRY := 0.5          # share of that in the dry season
const FORAGE_LEAST := 0.2        # what a tree must have left to be worth it: a handful


static func active(pl: Player) -> bool:
	return Game.reserve and pl != null and pl.rig != null and pl.rig.walking()


## A game-step of hunger and thirst; returns the cause if he died of it.
static func tick(pl: Player, sdt: float) -> String:
	var asleep := pl.busy == "camp"
	pl.alive_time += sdt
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
	if Game.mission == null or not is_instance_valid(Game.mission):
		return Ailments.tick(pl, sdt)
	return ""


static func may_heal(pl: Player) -> bool:
	return not Game.reserve or (pl.hunger < HEAL_BELOW and pl.thirst < HEAL_BELOW)


## What E would do here: eat, drink, or a word on the sea. {} if nothing.
static func target(pl: Player) -> Dictionary:
	if Camp.pack_near(pl.position):
		return {"obj": null, "prompt": "F: pick up your pack", "survival": "pack"}
	if pl.spear != null and pl.spear.near(pl.position):
		return {"obj": pl.spear, "prompt": "F: take your spear", "survival": "spear"}
	var snare := Snare.near(pl.position)
	if snare != null:
		return {"obj": snare, "prompt": "F: take the catch from the snare" if snare.caught else "A snare, set. Nothing yet.", "survival": "snare"}
	var ruin := Outpost.target(pl)
	if not ruin.is_empty():
		return ruin
	var fire := Campfire.near(pl.position, Campfire.REACH)
	if fire != null:
		if int(pl.pack["raw"]) > 0:
			return {"obj": fire, "prompt": "F: cook your meat (%d)" % pl.pack["raw"], "survival": "fire"}
		if int(pl.pack["wood"]) > 0:
			return {"obj": fire, "prompt": "F: put wood on the fire", "survival": "fire"}
	var food := carcass_near(pl.position)
	if food != null:
		return {"obj": food, "prompt": "F: cut meat from the %s" % _name(food), "survival": "cut"}
	var water := water_near(pl.position)
	if water == 1 and (pl.thirst > 0.02 or int(pl.pack.get("water", 0)) < CANTEEN):
		return {"obj": null, "prompt": "F: drink", "survival": "drink"}
	if water == 2 and pl.thirst > 0.25:
		return {"obj": null, "prompt": "Seawater. Find a lake or a pond to drink from.", "survival": "sea"}
	var tree := forage_tree(pl)
	if tree != ParkMap.NO_CELL and pl.hunger > 0.05:
		return {"obj": null, "cell": tree, "prompt": "F: forage this tree" if Game.wildlife.wet_season() else "F: forage this tree (little in the dry season)", "survival": "forage"}
	var tower := Camp.tower_near(pl.position)
	if tower != null and pl.busy == "":
		return {"obj": null, "prompt": "Walk in under the frame to climb the lookout"}
	var hut := Camp.hut_near(pl.position)
	if hut != null:
		return {"obj": hut, "prompt": "F: go into your cabin", "survival": "hut"}
	if Tracks.it != null and pl.busy == "":
		var sign := Tracks.it.read(pl.position)
		if sign != "":
			return {"obj": null, "prompt": sign}
	return {}


static func use(pl: Player, t: Dictionary) -> void:
	match String(t.get("survival", "")):
		"cut":
			var c: Node3D = Game.live(t.get("obj"))
			if c == null or Livestock.meat_on(c) <= 0.05:
				return
			pl.gesture("pick_up")
			Camp.cut_meat(pl, c)
		"fire":
			var f: Campfire = Game.live(t.get("obj"))
			if f != null:
				pl.gesture("pick_up")
				Camp.at_fire(pl, f)
		"tower":
			var b: Building = Game.live(t.get("obj"))
			if b != null:
				pl.walk_deck(b, "You climb the lookout. Nothing can reach you up here.")
		"hut":
			var cabin: Building = Game.live(t.get("obj"))
			if cabin != null:
				pl.stance = Player.Stance.STAND
				pl.enter(cabin)
		"spear":
			pl.gesture("pick_up")
			pl.spear.take()
		"snare":
			var sn: Snare = Game.live(t.get("obj"))
			if sn != null:
				sn.collect(pl)
		"forage":
			pl.gesture("interact")
			forage(pl, t.get("cell", ParkMap.NO_CELL))
		"outpost":
			Outpost.use(pl, t)
		"pack":
			pl.gesture("pick_up")
			Camp.take_pack(pl)
		"drink":
			pl.gesture("pick_up")
			pl.thirst = 0.0
			var had := int(pl.pack.get("water", 0))
			pl.pack["water"] = CANTEEN
			pl.say("You", "You drink your fill%s." % (" and fill your canteen" if had < CANTEEN else ""))


## The bearing tree within reach in front of him with something left on it, or
## NO_CELL. Giant trees are out of reach.
static func forage_tree(pl: Player) -> Vector2i:
	if Game.wildlife == null or pl.held == "axe":
		return ParkMap.NO_CELL
	var t := Camp.chop_target(pl)
	if not t.has("tree"):
		return ParkMap.NO_CELL
	var c: Vector2i = t["tree"]
	if Game.wildlife.forage_left(c) < FORAGE_LEAST - 0.001:
		return ParkMap.NO_CELL
	return c


## A handful off the tree at `c`: less in the dry season.
static func forage(pl: Player, c: Vector2i) -> void:
	if c == ParkMap.NO_CELL or Game.wildlife == null:
		return
	var got := Game.wildlife.take_forage(c, FORAGE_TAKE)
	if got <= 0.0:
		return
	var meal := FORAGE_MEAL * (got / FORAGE_TAKE) * (1.0 if Game.wildlife.wet_season() else FORAGE_DRY)
	pl.hunger = maxf(0.0, pl.hunger - meal)
	pl.say("You", "Fruit and nuts. It takes the edge off." if Game.wildlife.wet_season() else "A few dry nuts. Not much.")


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


## T or the inventory: a sip from the canteen.
static func sip(pl: Player) -> void:
	var left := int(pl.pack.get("water", 0))
	if left <= 0:
		pl.say("You", "Your canteen is empty. Fill it at a lake or a pond.")
		return
	if pl.thirst < 0.05:
		pl.say("You", "You are not thirsty.")
		return
	pl.pack["water"] = left - 1
	pl.gesture("drink")
	pl.thirst = maxf(0.0, pl.thirst - SIP)
	pl.say("You", "You drink from your canteen (%d sip%s left)." % [left - 1, "" if left - 1 == 1 else "s"])


## A kill of his with the rifle, for the survival record: `what` a species or
## livestock kind, `dist` meters.
static func note_kill(pl: Player, what: String, dist: float) -> void:
	if pl == null or not Game.reserve:
		return
	pl.life_kills[what] = int(pl.life_kills.get(what, 0)) + 1
	pl.longest_shot = maxf(pl.longest_shot, dist)


## "1 day 5 hours" (a day of 24 hours, the night included).
static func span(t: float) -> String:
	var hours := int(t / HOUR)
	var days := hours / 24
	hours %= 24
	if days == 0:
		return "%d hour%s" % [hours, "" if hours == 1 else "s"] if hours > 0 else "under an hour"
	return "%d day%s %d hour%s" % [days, "" if days == 1 else "s", hours, "" if hours == 1 else "s"]


## Kills this life as "2 Edmontosaurus, 1 goat".
static func kills_text(kills: Dictionary) -> String:
	var parts: Array[String] = []
	for k: String in kills:
		var n := int(kills[k])
		var name := String(Game.SPECIES[k]["name"]) if Game.SPECIES.has(k) else (String(Stock.KINDS[k]["name"] if n == 1 else Stock.KINDS[k]["plural"]).to_lower() if Stock.KINDS.has(k) else k)
		parts.append("%d %s" % [n, name])
	return ", ".join(parts) if not parts.is_empty() else "none"


static func kill_count(kills: Dictionary) -> int:
	var n := 0
	for k: String in kills:
		n += int(kills[k])
	return n


## He died: how, back to the park view, and a fresh start next time.
## `how` is "of thirst" or "of hunger"; a killer's name goes in `killer`.
static func die(pl: Player, how: String, killer := "") -> void:
	if Game.mission != null and is_instance_valid(Game.mission):
		# A mission ends here: no pack to drop, no waking at the hut.
		if Game.mission.status in ["ready", "running"]:
			pl.end_talk()
			Game.mission.failed(("%s killed you" % killer) if killer != "" else ("You died %s" % how))
			pl.revive()
		elif Game.mission.status == "editing":
			pl.revive()   # the developer tools: nothing to fail
		return
	pl.deaths += 1
	pl.end_talk()
	var record := pl.alive_time > pl.best_alive
	pl.best_alive = maxf(pl.best_alive, pl.alive_time)
	pl.most_kills = maxi(pl.most_kills, kill_count(pl.life_kills))
	var opening := ("%s killed you" % killer) if killer != "" else ("You died %s" % how)
	# As in most survival games, what he carried stays where he fell, and he
	# comes to at his hut if he has one (2026-12-11).
	var dropped := Camp.drop_pack(pl)
	var home := pl.home()
	pl.fell()
	Game.post("%s. You lasted %s on foot (kills: %s).%s%s%s" % [opening, span(pl.alive_time), kills_text(pl.life_kills),
		" Your longest yet." if record and pl.deaths > 1 else "",
		" Your pack lies where you fell." if dropped else "",
		" You will wake at your hut." if home != null else ""], "alert")
	var rig := pl.rig
	pl.revive()
	if rig != null and rig.walking():
		rig.toggle_walk()
