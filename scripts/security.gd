class_name Security
extends Node
## Trouble that is security's to deal with (Game.security; Matt, 2026-12-10).
##
##   - A scene: a guest turns belligerent in a Restaurant or the Resort Hotel.
##     Security must be there within SCENE_LIMIT game-seconds: the post's cart
##     (posts within CART_REACH cells) or a guard on foot (within his round).
##     They calm him in SCENE_TIME and that is the end of it. If nobody comes in
##     time the guests around are angry (thought "rowdy_guest", ROWDY_PENALTY
##     in Safety) and SCENE_COST goes out in refunds and free meals.
##   - Theft: at a Souvenir Shop goods worth $1,000 go, at the Fossil Museum an
##     exhibit worth $5,000 (THEFT), unless a staffed Security Post covers the
##     building (`covered`: within the guards' round). Covered, nothing happens
##     at all and nothing is said (the post's inspector counts it). Otherwise
##     the one message comes after the fact.
##
## Matt gave the incidents and the money. The rates, the time limit, the reach
## and the guest threshold are ours: nothing happens with fewer than
## MIN_GUESTS in the park, so a starter park is left alone. Nothing here is
## saved but the tallies. Its own RNG.
##
## On the tick (2026-12-12, docs/perf/tick-rest.md): the scenes' clocks, the
## once-a-second round and the posts' carts step in `sim_tick` (slot
## "security"), and `draw_frame` draws the carts between their ticks.

const MIN_GUESTS := 40
const SCENE_TYPES: Array[String] = ["restaurant", "resort"]
## One scene per building in this many days, on average.
const SCENE_DAYS := 4.0
const SCENE_LIMIT := 45.0
const SCENE_TIME := 8.0
const SCENE_COST := 1000
const SCENE_RANGE := 24.0
## The cart answers this far from its post, in cells (240 m).
const CART_REACH := 120
## Type: [what it costs, one theft in this many days, what is taken].
const THEFT := {
	"souvenir_shop": [1000, 5.0, "souvenirs"],
	"fossil_museum": [5000, 10.0, "an exhibit"],
}

## Open scenes: {"building", "left", "by", "reached", "settle"}.
var scenes: Array[Dictionary] = []
var carts: Array[SecurityCart] = []
## Totals (saved): scenes settled, scenes nobody came to, thefts, thefts a
## post prevented, and the money lost.
var settled := 0
var ignored := 0
var thefts := 0
var prevented := 0
var losses := 0
## Thefts prevented per post, for its inspector (not saved).
var kept := {}
## The last loss with no post in reach: [day, cell], for Dave.
var last_loss: Array = []
var _tick := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = Sim.seed_of("security")
	Sim.register("security", self)


func sim_tick(dt: float) -> void:
	for c in carts:
		c.sim_tick(dt)
	if not Game.has(&"park_events"):
		return
	for i in range(scenes.size() - 1, -1, -1):
		var s := scenes[i]
		var b: Building = Game.live(s["building"])
		if not is_instance_valid(b) or not Game.buildings.has(b):
			scenes.remove_at(i)
			continue
		if bool(s["reached"]):
			s["settle"] = float(s["settle"]) - dt
			if float(s["settle"]) <= 0.0:
				_settle(s)
			continue
		s["left"] = float(s["left"]) - dt
		if float(s["left"]) <= 0.0:
			_fail(s)
	_tick -= dt
	if _tick > 0.0:
		return
	_tick += 1.0
	for s in scenes:
		if not bool(s["reached"]) and not is_instance_valid(s["by"]):
			s["by"] = null
			_dispatch(s)
	if Game.visitors.size() < MIN_GUESTS or Game.closed:
		return
	for b in Game.buildings:
		if b.broken:
			continue
		if SCENE_TYPES.has(b.type):
			if _rng.randf() < 1.0 / (SCENE_DAYS * Game.DAY_LENGTH) and scene_at(b).is_empty():
				start_scene(b)
		elif THEFT.has(b.type):
			if _rng.randf() < 1.0 / (float(THEFT[b.type][1]) * Game.DAY_LENGTH):
				theft(b)


func draw_frame(delta: float, alpha: float) -> void:
	for c in carts:
		c.draw_frame(delta, alpha)


# --- Scenes ----------------------------------------------------------------------

func scene_at(b: Building) -> Dictionary:
	for s in scenes:
		if s["building"] == b:
			return s
	return {}


## A guest turns belligerent in `b`.
func start_scene(b: Building) -> Dictionary:
	var s := {"building": b, "left": SCENE_LIMIT, "by": null, "reached": false, "settle": SCENE_TIME}
	scenes.append(s)
	_dispatch(s)
	if s["by"] != null:
		Game.post("A guest is making a scene in the %s. Security is on the way." % b.display_name(), "info", true)
	return s


## Sends the nearest free cart in reach. Guards on foot take a scene on their
## round themselves (Guard._decide > scene_for).
func _dispatch(s: Dictionary) -> void:
	var b: Building = Game.live(s["building"])
	var best: SecurityCart = null
	var best_d := INF
	for c in carts:
		if not c.is_free() or c.pilot != null or not is_instance_valid(c.home):
			continue
		if Vector2(c.home.origin - b.origin).length() > CART_REACH:
			continue
		var d := c.position.distance_squared_to(b.center())
		if d < best_d:
			best_d = d
			best = c
	if best != null:
		s["by"] = best
		best.assign(s)


## The scene a guard of `post` should walk to: one on his round that nobody
## has taken, or his own.
func scene_for(g: Guard) -> Dictionary:
	for s in scenes:
		if bool(s["reached"]) and s["by"] != g:
			continue
		var b: Building = Game.live(s["building"])
		if b == null:
			continue
		if Vector2(b.origin - g.home.origin).length() > Guard.WORK_RADIUS:
			continue
		if s["by"] == g:
			return s
		if s["by"] == null:
			s["by"] = g
			return s
	return {}


## Security has arrived at the door.
func reached(s: Dictionary, who: Node3D) -> void:
	if bool(s["reached"]):
		return
	s["reached"] = true
	s["by"] = who
	s["settle"] = SCENE_TIME


func _settle(s: Dictionary) -> void:
	scenes.erase(s)
	settled += 1
	var by: Variant = s["by"]
	if is_instance_valid(by) and by is Guard:
		(by as Guard).settled += 1
	elif is_instance_valid(by) and by is SecurityCart:
		(by as SecurityCart).settled += 1
	Game.post("Security calmed the guest who was making a scene in the %s." % (s["building"] as Building).display_name(), "good", true)


## The owner dealt with it himself from the cart.
func settle_now(s: Dictionary) -> void:
	if scenes.has(s):
		_settle(s)


func _fail(s: Dictionary) -> void:
	scenes.erase(s)
	ignored += 1
	losses += SCENE_COST
	var b: Building = Game.live(s["building"])
	var at := b.center()
	for v in Game.visitors:
		if not v.dead and v.position.distance_to(at) < SCENE_RANGE:
			v.thoughts["rowdy_guest"] = true
	Game.charge(SCENE_COST, "Compensation")
	var why := "Security did not get there in time."
	if not in_reach(b):
		why = "No Security Post is in reach of it."
		last_loss = [Game.day, b.origin]
	Game.post("A guest made a scene in the %s and upset the guests around him. %s Refunds and free meals cost $%s." % [b.display_name(), why, Hud.thousands(SCENE_COST)], "warn")


# --- Theft -----------------------------------------------------------------------

## Thieves try `b`: nothing at all if a staffed post covers it.
func theft(b: Building) -> bool:
	var post := cover(b)
	if post != null:
		prevented += 1
		kept[post] = int(kept.get(post, 0)) + 1
		return false
	var row: Array = THEFT[b.type]
	thefts += 1
	losses += int(row[0])
	last_loss = [Game.day, b.origin]
	Game.charge(int(row[0]), "Theft")
	if b.type == "fossil_museum":
		Game.post("An exhibit worth $%s was stolen from the %s. No Security Post covers it." % [Hud.thousands(int(row[0])), b.display_name()], "warn")
	else:
		Game.post("Souvenirs worth $%s were stolen from the %s. No Security Post covers it." % [Hud.thousands(int(row[0])), b.display_name()], "warn")
	return true


## The staffed Security Post whose guards' round takes in `b`, or null.
func cover(b: Building) -> Building:
	return _post_within(b, Guard.WORK_RADIUS)


func covered(b: Building) -> bool:
	return cover(b) != null


## Whether any staffed post could answer a scene in `b` (its cart's reach).
func in_reach(b: Building) -> bool:
	return _post_within(b, CART_REACH) != null


func _post_within(b: Building, cells: float) -> Building:
	if Game.staff == null:
		return null
	var best: Building = null
	var best_d := cells
	for p: Building in Game.staff.staffed("security"):
		var d := Vector2(p.origin - b.origin).length()
		if d <= best_d:
			best_d = d
			best = p
	return best


## A building thieves or a scene could trouble that no staffed post covers
## (the costliest first), or null.
func exposed() -> Building:
	var best: Building = null
	var best_cost := 0
	for b in Game.buildings:
		var cost := 0
		if THEFT.has(b.type) and not covered(b):
			cost = int(THEFT[b.type][0])
		elif SCENE_TYPES.has(b.type) and not in_reach(b):
			cost = SCENE_COST
		if cost > best_cost:
			best_cost = cost
			best = b
	return best


func to_dict() -> Dictionary:
	return {"settled": settled, "ignored": ignored, "thefts": thefts, "prevented": prevented, "losses": losses}


func from_dict(d: Dictionary) -> void:
	settled = int(d.get("settled", 0))
	ignored = int(d.get("ignored", 0))
	thefts = int(d.get("thefts", 0))
	prevented = int(d.get("prevented", 0))
	losses = int(d.get("losses", 0))
