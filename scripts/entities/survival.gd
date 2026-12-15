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
	return Game.has(&"survival") and pl != null and pl.rig != null and pl.rig.walking()


## A game-step of hunger and thirst; returns the cause if he died of it.
static func tick(pl: Player, sdt: float) -> String:
	pl.alive_time += sdt
	Needs.step_owner(pl, sdt, Needs.RESERVE)
	if pl.busy != "camp" and pl.energy <= 0.0:
		pl.collapse()
	if _starved(pl, sdt, STARVE_TIME, PARCH_TIME):
		return "of thirst" if pl.thirst >= 1.0 else "of hunger"
	if Game.has(&"ailments"):
		return Ailments.tick(pl, sdt)
	return ""


## Once per herd tick, even in open water where stock cannot sense land.
## The animal's row is also the HUD's source. Its native needs step stands
## aside while the player controls it.
static func tick_animal(body: Node3D, dt: float) -> void:
	if body is Stock:
		Needs.step_food(body, dt, Stock.HUNGER_DAYS * Game.DAY_LENGTH, Stock.THIRST_DAYS * Game.DAY_LENGTH)
		if _starved(body, dt, Stock.STARVE_DAYS * Game.DAY_LENGTH, Stock.PARCH_DAYS * Game.DAY_LENGTH):
			body._perish("died of thirst" if body.thirst >= 1.0 else "starved")
		else:
			heal(body, dt, Stock.HEAL_DAYS * Game.DAY_LENGTH)
		return
	var d := body as Dinosaur
	var k := Animals.K
	var meal_s := k.dget(d.row, Animals.D_MEAL) * Game.DAY_LENGTH
	var thirst_s := 1.0 / k.dget(d.row, Animals.D_THIRST_RATE)
	Needs.step_food(d, dt, meal_s, thirst_s)
	if _starved(d, dt, k.dget(d.row, Animals.D_STARVE), 90.0):
		d._needs_event(Animals.DE_END)
	elif not d.sick:
		heal(d, dt, 240.0, 0.7)


static func _starved(body: Node3D, dt: float, starve: float, parch: float) -> bool:
	var loss := 0.0
	if body.hunger >= 1.0:
		loss += dt / starve
	if body.thirst >= 1.0:
		loss += dt / parch
	if loss > 0.0:
		body.health -= loss
		return body.health <= 0.0
	return false


static func heal(body: Node3D, dt: float, duration: float, below := HEAL_BELOW) -> void:
	if body.health < 1.0 and (not Game.has(&"survival") or (body.hunger < below and body.thirst < below)):
		body.health = minf(1.0, body.health + dt / duration)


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
			if c == null or Carcass.meat_on(c) <= Carcass.GONE:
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
				pl.walk_deck(b, "Up the lookout. Safe here.")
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
			drink(pl)
			var had := int(pl.pack.get("water", 0))
			pl.pack["water"] = CANTEEN
			pl.say("You", "Drank%s." % (" and filled the canteen" if had < CANTEEN else ""))


## Caller checks water_near at the body, never at the camera.
static func drink(body: Node3D) -> void:
	body.thirst = 0.0


## The bearing tree within reach in front of him with something left on it, or
## NO_CELL. Giant trees are out of reach.
static func forage_tree(pl: Player) -> Vector2i:
	if Game.wildlife == null or pl.held == "axe":
		return ParkMap.NO_CELL
	var f := pl.facing()
	var at := pl.animal.body.position if pl.animal != null else pl.position
	var c := Camp.tree_ahead(at, Vector3(sin(f), 0, cos(f)))
	if c == ParkMap.NO_CELL:
		return ParkMap.NO_CELL
	if Game.wildlife.forage_left(c) < FORAGE_LEAST - 0.001:
		return ParkMap.NO_CELL
	return c


## A handful off the tree at `c`: less in the dry season.
static func forage(pl: Node3D, c: Vector2i) -> void:
	if c == ParkMap.NO_CELL or Game.wildlife == null:
		return
	var got := Game.wildlife.take_forage(c, FORAGE_TAKE)
	if got <= 0.0:
		return
	var meal := FORAGE_MEAL * (got / FORAGE_TAKE) * (1.0 if Game.wildlife.wet_season() else FORAGE_DRY)
	pl.hunger = maxf(0.0, pl.hunger - meal)
	if pl is Player:
		pl.say("You", "Fruit and nuts." if Game.wildlife.wet_season() else "A few dry nuts.")


## The nearest carcass with meat on it within REACH: a goat, a pig or a dinosaur.
static func carcass_near(p: Vector3) -> Node3D:
	return Carcass.nearest(p, Carcass.ANY, REACH, Carcass.STOCK | Carcass.DINOS | Carcass.EDGE)


## 1: fresh water within reach, 2: only the sea, 0: none.
static func water_near(p: Vector3) -> int:
	var cell := water_cell(p)
	if cell == ParkMap.NO_CELL:
		return 0
	return 2 if Game.map.is_sea(cell) else 1


## Prefer fresh water. Keep the cell so a drinking animal can face it.
static func water_cell(p: Vector3) -> Vector2i:
	var map := Game.map
	var c := map.world_to_cell(p)
	var sea := ParkMap.NO_CELL
	for dz in range(-WATER_REACH, WATER_REACH + 1):
		for dx in range(-WATER_REACH, WATER_REACH + 1):
			var o := c + Vector2i(dx, dz)
			if not map.in_bounds(o) or not map.is_water(o) or map.is_bridge(o):
				continue
			if map.is_sea(o):
				sea = o
			else:
				return o
	return sea


static func _name(c: Node3D) -> String:
	if c is Dinosaur:
		return String(Game.SPECIES[(c as Dinosaur).species]["name"])
	return String((c as Stock).kind)


## T or the inventory: a sip from the canteen.
static func sip(pl: Player) -> void:
	var left := int(pl.pack.get("water", 0))
	if left <= 0:
		pl.say("You", "Canteen empty.")
		return
	if pl.thirst < 0.05:
		pl.say("You", "Not thirsty.")
		return
	pl.pack["water"] = left - 1
	pl.gesture("drink")
	pl.thirst = maxf(0.0, pl.thirst - SIP)
	pl.say("You", "Drank from the canteen. %d sip%s left." % [left - 1, "" if left - 1 == 1 else "s"])


## A kill of his with the rifle, for the survival record: `what` a species or
## livestock kind, `dist` meters.
static func note_kill(pl: Player, what: String, dist: float) -> void:
	if pl == null or not Game.has(&"survival"):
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
	var opening := ("%s killed you" % killer) if killer != "" else ("You died %s" % how)
	if Game.in_mission():
		# A mission ends here: no pack to drop, no waking at the hut.
		if Game.mission.status in ["ready", "running"]:
			pl.end_talk()
			Game.mission.failed(opening)
			new_life(pl, false)
		elif Game.mission.status == "editing":
			new_life(pl, false)   # the developer tools: nothing to fail
		return
	pl.deaths += 1
	var record := end_life(pl)
	# As in most survival games, what he carried stays where he fell, and he
	# comes to at his hut if he has one (2026-12-11).
	var dropped := Camp.drop_pack(pl)
	var home := pl.home()
	pl.fell()
	Game.post("%s. Survived %s, kills: %s.%s%s%s" % [opening, span(pl.alive_time), kills_text(pl.life_kills),
		" Your longest yet." if record and pl.deaths > 1 else "",
		" Pack dropped." if dropped else "",
		" You wake at your cabin." if home != null else ""], "alert")
	new_life(pl)


## The end of a life on foot, a death's or a rescue's (`Outpost.rescue`): the
## talk ended and the life's records kept, the longest on foot and the most
## kills. True if this was his longest life.
static func end_life(pl: Player) -> bool:
	pl.end_talk()
	var longest := Runs.beats(pl.alive_time, pl.best_alive, false)
	pl.best_alive = maxf(pl.best_alive, pl.alive_time)
	pl.most_kills = maxi(pl.most_kills, kill_count(pl.life_kills))
	return longest


## A fresh life after a death or a rescue: whole again (`Player.revive`), and
## back to the park view unless `leave_walk` is false (a mission keeps him on foot).
static func new_life(pl: Player, leave_walk := true) -> void:
	var rig := pl.rig
	pl.revive()
	if leave_walk and rig != null and rig.walking():
		rig.toggle_walk()
