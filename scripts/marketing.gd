class_name Marketing
extends Node
## Marketing, reputation and the press (Matt, 2026-12-11: "Add all except 6"
## to a list of five ideas; `Game.marketing`, saved as "marketing"). Parks
## only: a nature reserve has none of it. All figures are ours.
##
##   - Reputation (0..100, 50 = neutral) is what the mainland thinks of the
##     park. It drifts toward a target read off the park (`target`: rating,
##     species on show, billboards) at REP_DRIFT of the gap a day, and the
##     press moves it at once: a guest killed or mauled, a dinosaur loose,
##     the giant's rampage are bad headlines, a new species, a new attraction,
##     a launch that went well and bringing down the giant good ones. It
##     scales the guests the park draws by `rep_factor` (0.8 at 0, 1.2 at
##     100). Running campaigns win it back (REP_CAMPAIGN a day at full).
##   - Campaigns aim at an audience (AUDIENCES): families, thrill-seekers,
##     nature lovers, learners, seniors or the wealthy, for 3, 7 or 14 days,
##     paid each morning ("Marketing", an operating cost). Each builds up over
##     RAMP days, adds up to its "draw" to the guests drawn and fades over
##     FADE_DAYS once it ends. It also changes who comes (`party_weight`,
##     `taste_push`, `on_arrival`): families and seniors through the kinds of
##     party that come, families, thrill-seekers, nature lovers and learners
##     through the tastes guests come with (Taste, 2026-12-13: thrill-seekers
##     were a marketing tag of their own before), and a share of the adults
##     who come are wealthy (tourists with twice the money).
##   - A launch (`announce`): a species or a new kind of attraction is
##     announced for LAUNCH_LEAD days ahead for LAUNCH_COST. On that day the
##     park draws LAUNCH_DRAW times the guests. If it is not on show by that
##     morning the crowd still comes (LAUNCH_FLOP_DRAW), the guests who came
##     for it think "launch_flop" (Value) and the press says so.
##   - Billboards (`billboard`, Operations): cheap and always on, they add
##     to the draw with diminishing returns (`billboard_draw`) and lift the
##     reputation's target a little.
##   - The mascot (`set_mascot`, MASCOT_COST): a souvenir line of one
##     species. The more guests watch that species against the most watched
##     one (`mascot_pull`), the more often guests go to buy a souvenir and
##     the more they pay, and each mascot souvenir sold spreads the word
##     (reputation, at most MASCOT_REP_DAY a day).
##
## Everything goes into ParkSim.report() as one factor (`draw_factor`) on the
## plain draw before the soft top end (ParkSim.eased), so a big park's
## campaign is bent by the same curve as its dinosaurs, and a hatchling's
## crowd (Dinosaur.wow) is counted once, in the attraction.

const REP_START := 50.0
const REP_DRIFT := 0.2          # share of the gap to the target closed in a day
const REP_CAMPAIGN := 3.0       # points a day a running campaign adds at full strength
const REP_LOW := 0.8            # draw at a reputation of 0
const REP_HIGH := 1.2           # draw at 100

## id: name, cost a day, draw at full strength, what it does (player text).
const AUDIENCES := {
	"families": {"name": "Families", "cost": 1500, "draw": 0.18,
		"desc": "Parents bring their children. Many more families come, and they use the play areas."},
	"thrill": {"name": "Thrill-seekers", "cost": 1500, "draw": 0.18,
		"desc": "Adults who come for the carnivores, the hunts and the big views. Many more of the guests are thrill-seekers."},
	"nature": {"name": "Nature lovers", "cost": 1000, "draw": 0.12,
		"desc": "People who come for the herbivores, the herds and the gardens. Many more of the guests are nature lovers."},
	"learners": {"name": "Learners", "cost": 1000, "draw": 0.12,
		"desc": "People who come to learn: as many species as they can see, the museum and the tour. Many more of the guests are learners."},
	"seniors": {"name": "Seniors", "cost": 1000, "draw": 0.12,
		"desc": "Retired couples and grandparents. They spend more and are steady visitors."},
	"wealthy": {"name": "The wealthy", "cost": 2500, "draw": 0.12,
		"desc": "Many who come are wealthy tourists with twice the money to spend, and more of them stay at the hotel."},
}
const CAMPAIGN_DAYS: Array[int] = [3, 7, 14]
const RAMP := 0.5               # days to build up to full strength
const FADE_DAYS := 3.0          # days to fade once it has ended
## At full strength: how much more likely a party of the audience is to come,
## and the share of the adults who come who are wealthy.
const MIX_FAMILIES := 2.0
const MIX_SENIORS := 3.0
const MIX_THRILL := 1.5
const WEALTHY_SHARE := 0.5
const WEALTHY_CASH := 2.0
## Campaign -> [taste, weight added to it at full strength] (Taste.roll, whose
## weights for one person add up to 1). An adult on his own is a thrill-seeker
## 40% of the time with no campaign and 70% with one at full strength. The
## thrill-seekers' campaign adds half as much to children and seniors.
const TASTE_PUSH := {"families": ["family", 0.5], "thrill": ["thrill", 1.0], "nature": ["nature", 1.0], "learners": ["learner", 1.0]}

const LAUNCH_LEAD := 3          # days between announcing and the launch
const LAUNCH_COST := 6000
const LAUNCH_DRAW := 1.5
const LAUNCH_FLOP_DRAW := 1.25
const LAUNCH_PRESS := 10.0
## Building kinds a launch can be for (a new kind of attraction).
const LAUNCH_KINDS: Array[String] = ["viewing", "tower", "dome", "attraction", "tour", "play", "resort"]

const BILLBOARD_MAX := 0.12     # draw from billboards at the most
const BILLBOARD_SPAN := 3.0     # billboards to reach about two thirds of it
const BILLBOARD_REP := 1.0      # on the target, each, up to BILLBOARD_REP_MAX
const BILLBOARD_REP_MAX := 5.0

const MASCOT_COST := 7500
const MASCOT_PULL := 0.6        # more guests go to buy a souvenir, at full pull
const MASCOT_PRICE := 0.2       # they pay this much more
const MASCOT_REP := 0.05        # reputation a mascot souvenir sold, at full pull
const MASCOT_REP_DAY := 2.0

## Press: [delta, headline] by event. Headlines are our own.
const PRESS := {
	"death": [-15.0, "Guest killed by a dinosaur at the island park"],
	"mauled": [-5.0, "Visitor hurt in dinosaur attack"],
	"loose_carnivore": [-6.0, "%s breaks out of its enclosure"],
	"loose": [-2.0, "%s wanders out among the visitors"],
	"giant": [-4.0, "Giant white tyrannosaur rampages through the park"],
	"giant_down": [10.0, "Park owner brings down the giant"],
	"species": [8.0, "First %s goes on show"],
	"attraction": [3.0, "New %s opens at the dinosaur park"],
	"launch": [LAUNCH_PRESS, "Crowds flock to the %s launch"],
	"flop": [-LAUNCH_PRESS, "Big %s launch a no-show"],
}
const PRESS_KEPT := 30

var reputation := REP_START
## Running and fading campaigns: audience -> {"start": day, "end": day} in
## game days (fractional, Game.day + day_time).
var campaigns := {}
## The launch: {} or {"kind": "species"|"building", "key", "day"}.
var launch := {}
var launch_result := ""         # "", "on" (it opened) or "flop", for the launch day
## The mascot's species, "" for none.
var mascot := ""
## Headlines, oldest first: {"day", "text", "delta"}.
var press: Array[Dictionary] = []
## What has already made the news (species shown, attraction types opened),
## so each is news once. Filled from the park the first time without a headline.
var shown := {}
var opened := {}
var _known := false
var _mascot_rep_today := 0.0
var _loose_seen := {}
var _deaths := -1
var _mauled := -1
var _giant_mode := -1
var _giant_kills := -1
var _tick := 0.0


func _ready() -> void:
	Game.day_started.connect(_on_day)
	_rng.seed = Sim.seed_of("marketing")
	Sim.register("marketing", self)


## The moment in game days.
static func now() -> float:
	return float(Game.day) + Game.day_time


## On the tick (slot "marketing"; 2026-12-12, docs/perf/tick-rest.md).
func sim_tick(dt: float) -> void:
	if not Game.has(&"marketing") or Game.map == null:
		return
	var days := dt / Game.DAY_LENGTH
	# Toward the target, and up a little while a campaign runs.
	reputation += (target() - reputation) * (1.0 - exp(-REP_DRIFT * days))
	for a: String in campaigns:
		reputation += REP_CAMPAIGN * strength(a) * days
	reputation = clampf(reputation, 0.0, 100.0)
	_tick -= dt
	if _tick > 0.0:
		return
	_tick = 1.0
	_watch()


# --- Reputation and the press --------------------------------------------------

## What reputation drifts toward: the rating, the species on show, billboards.
func target() -> float:
	var t := REP_START
	if Game.has_rating():
		t += 6.0 * (Game.rating - 3.0)
	t += 1.5 * minf(10.0, Game.species_on_show(true).size())
	t += minf(BILLBOARD_REP_MAX, BILLBOARD_REP * billboards())
	return clampf(t, 10.0, 90.0)


static func rep_factor_of(rep: float) -> float:
	return lerpf(REP_LOW, REP_HIGH, clampf(rep / 100.0, 0.0, 1.0))


func rep_factor() -> float:
	return rep_factor_of(reputation)


static func rep_word(rep: float) -> String:
	if rep < 25.0:
		return "Poor"
	if rep < 42.0:
		return "Mixed"
	if rep < 60.0:
		return "Fair"
	if rep < 78.0:
		return "Good"
	return "Excellent"


## A headline: moves the reputation and is posted (good news quietly).
func headline(event: String, what := "") -> void:
	var p: Array = PRESS[event]
	var text := String(p[1])
	if text.contains("%s"):
		text = text % what
	var delta := float(p[0])
	reputation = clampf(reputation + delta, 0.0, 100.0)
	press.append({"day": Game.day, "text": text, "delta": delta})
	while press.size() > PRESS_KEPT:
		press.pop_front()
	Game.post("In the papers: \"%s\". Reputation %s%d." % [text, "+" if delta >= 0.0 else "", roundi(delta)],
		"good" if delta > 0.0 else "warn", delta > 0.0 and absf(delta) < LAUNCH_PRESS)


## What has happened since the last look that the papers write about.
func _watch() -> void:
	if not _known:
		_known = true
		for sp: String in Game.species_on_show(true):
			shown[sp] = true
		for b in Game.buildings:
			if LAUNCH_KINDS.has(String(b.data.get("kind", ""))):
				opened[b.type] = true
	if _deaths < 0:
		_deaths = Game.visitor_deaths
		_mauled = int(Medical.causes.get("mauled", 0))
	if Game.visitor_deaths > _deaths:
		headline("death")
	_deaths = Game.visitor_deaths
	var mauled := int(Medical.causes.get("mauled", 0))
	if mauled > _mauled:
		headline("mauled")
	_mauled = mauled
	for d in Game.dinosaurs:
		if d.dead or not d.loose:
			_loose_seen.erase(d.number)
			continue
		if _loose_seen.has(d.number):
			continue
		_loose_seen[d.number] = true
		var dangerous := d.is_carnivore() or int(d.data.get("security", 0)) == 1
		var nm := String(d.data["name"])
		headline("loose_carnivore" if dangerous else "loose", ("An " if "aeiou".contains(nm.left(1).to_lower()) else "A ") + nm)
	if Game.titan != null:
		var mode := int(Game.titan.mode)
		if _giant_mode >= 0 and _giant_mode == Titan.Mode.AWAY and mode == Titan.Mode.RAGE:
			headline("giant")
		_giant_mode = mode
		if _giant_kills >= 0 and Game.titan.kills > _giant_kills:
			headline("giant_down")
		_giant_kills = Game.titan.kills
	for sp: String in Game.species_on_show(true):
		if not shown.has(sp):
			shown[sp] = true
			headline("species", String(Game.SPECIES[sp]["name"]))
	for b in Game.buildings:
		var kind := String(b.data.get("kind", ""))
		if LAUNCH_KINDS.has(kind) and not opened.has(b.type):
			opened[b.type] = true
			headline("attraction", String(b.data["name"]))
	if not launch.is_empty() and Game.day == int(launch["day"]) and launch_result == "" and ready(launch):
		# Ready during the day after all: the rest of the day goes well.
		launch_result = "on"
		headline("launch", launch_name(launch))


# --- Campaigns -------------------------------------------------------------------

## How strong a campaign is now, 0..1: building up, at full, then fading.
func strength(a: String) -> float:
	if not campaigns.has(a):
		return 0.0
	var c: Dictionary = campaigns[a]
	var t := now()
	var s := clampf((t - float(c["start"])) / RAMP, 0.0, 1.0)
	if t > float(c["end"]):
		s *= clampf(1.0 - (t - float(c["end"])) / FADE_DAYS, 0.0, 1.0)
	return s


func running(a: String) -> bool:
	return campaigns.has(a) and now() < float(campaigns[a]["end"])


## Whole days a running campaign has left (0 once it is fading).
func days_left(a: String) -> int:
	if not running(a):
		return 0
	return ceili(float(campaigns[a]["end"]) - now())


func campaign_problem(a: String, days: int) -> String:
	if not Game.has(&"marketing"):
		return "A nature reserve has no visitors to bring."
	if not AUDIENCES.has(a):
		return "No such campaign."
	if running(a):
		return "That campaign is already running."
	if not Advisor.park_open():
		return "Open the park first."
	if Game.money < int(AUDIENCES[a]["cost"]):
		return "Not enough money for the first day."
	return ""


## Starts a campaign: the first day is paid now, each later day in the morning.
func start_campaign(a: String, days: int) -> bool:
	var why := campaign_problem(a, days)
	if why != "":
		Game.post(why, "warn")
		return false
	var info: Dictionary = AUDIENCES[a]
	if not Game.spend(int(info["cost"]), "Marketing"):
		return false
	campaigns[a] = {"start": now(), "end": now() + days, "paid": Game.day}
	Game.post("A %d-day campaign aimed at %s has started: $%s a day." % [days, String(info["name"]).to_lower(), Hud.thousands(int(info["cost"]))], "good", true)
	return true


func stop_campaign(a: String) -> void:
	if running(a):
		campaigns[a]["end"] = now()
		Game.post("The campaign aimed at %s has been stopped. It fades over the next few days." % String(AUDIENCES[a]["name"]).to_lower(), "info", true)


## What the campaigns cost a day, for those running.
func campaign_cost() -> int:
	var n := 0
	for a: String in campaigns:
		if running(a):
			n += int(AUDIENCES[a]["cost"])
	return n


func _on_day(_day: int) -> void:
	if not Game.has(&"marketing"):
		return
	_mascot_rep_today = 0.0
	for a: String in campaigns.keys():
		var c: Dictionary = campaigns[a]
		if now() > float(c["end"]) + FADE_DAYS:
			campaigns.erase(a)
			continue
		if running(a) and int(c.get("paid", -1)) != Game.day:
			c["paid"] = Game.day
			if not Game.spend(int(AUDIENCES[a]["cost"]), "Marketing", true):
				c["end"] = now()
				Game.post("The campaign aimed at %s has stopped: there was no money to pay for today." % String(AUDIENCES[a]["name"]).to_lower(), "warn")
		elif not running(a) and float(c["end"]) <= now() and float(c["end"]) > now() - 1.0:
			Game.post("The campaign aimed at %s has ended. It fades over the next few days." % String(AUDIENCES[a]["name"]).to_lower(), "info", true)
	_launch_morning()


# --- Who comes -------------------------------------------------------------------

## How much more likely a kind of party (Party.KINDS entry: [weight, kind,
## ages]) is to come with the campaigns as they are.
func party_weight(kind: String, ages: Array) -> float:
	var w := 1.0
	var kids := ages.has("Child")
	var all_seniors := true
	var all_adults := true
	for g: String in ages:
		if g != "Senior":
			all_seniors = false
		if g != "Adult":
			all_adults = false
	if kids:
		w += MIX_FAMILIES * strength("families")
	if all_seniors or kind == "grandparents":
		w += MIX_SENIORS * strength("seniors")
	if all_adults:
		w += MIX_THRILL * strength("thrill")
	return w


## Whether the campaigns change who comes at all (Party.roll skips the
## weights otherwise).
func mixing() -> bool:
	return strength("families") > 0.0 or strength("seniors") > 0.0 or strength("thrill") > 0.0


## What the campaigns add to each taste's weight for someone of `age`
## (Taste.roll): taste -> weight.
func taste_push(age: String) -> Dictionary:
	var out := {}
	for a: String in TASTE_PUSH:
		var s := strength(a)
		if s <= 0.0:
			continue
		var pair: Array = TASTE_PUSH[a]
		var k := float(pair[1]) * s
		if a == "thrill" and age != "Adult":
			k *= 0.5
		out[pair[0]] = float(out.get(pair[0], 0.0)) + k
	return out


## A guest just in at the gate: wealthy, by the campaigns.
## Its own RNG, so the park's arrivals are as before with no campaign.
var _rng := RandomNumberGenerator.new()

func on_arrival(v: Visitor) -> void:
	if v.age_group == "Child":
		return
	var w := strength("wealthy")
	if w > 0.0 and v.audience == "" and _rng.randf() < WEALTHY_SHARE * w:
		v.audience = "wealthy"
		v.origin = "Tourist"
		v.cash = int(maxf(v.cash, 500.0) * WEALTHY_CASH)
		v.budget = v.cash


# --- Launches --------------------------------------------------------------------

## What a launch could be for now: [{"kind", "key", "name"}]. Species that
## can be hatched and are not on show, and kinds of attraction unlocked and
## not built.
func launch_options() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var showing := Game.species_on_show(true)
	if Game.research != null:
		for sp: String in Game.SPECIES:
			if not showing.has(sp) and Game.research.can_breed(sp):
				out.append({"kind": "species", "key": sp, "name": String(Game.SPECIES[sp]["name"])})
	for t: String in Game.BUILDINGS:
		var info: Dictionary = Game.BUILDINGS[t]
		if info.get("hidden", false) or not LAUNCH_KINDS.has(String(info.get("kind", ""))):
			continue
		if Game.count_buildings_of_type(t) > 0 or (Game.research != null and not Game.research.is_unlocked(t)):
			continue
		out.append({"kind": "building", "key": t, "name": String(info["name"])})
	return out


static func launch_name(l: Dictionary) -> String:
	if String(l["kind"]) == "species":
		return String(Game.SPECIES[String(l["key"])]["name"])
	return String(Game.BUILDINGS[String(l["key"])]["name"])


## Whether what was announced is there for the guests now.
static func ready(l: Dictionary) -> bool:
	if l.is_empty():
		return false
	if String(l["kind"]) == "species":
		return Game.species_on_show(true).has(String(l["key"]))
	for b in Game.buildings:
		if b.type == String(l["key"]) and not b.broken:
			return true
	return false


func launch_problem() -> String:
	if not Game.has(&"marketing"):
		return "A nature reserve has no visitors."
	if not launch.is_empty():
		return "A launch is already announced."
	if not Advisor.park_open():
		return "Open the park first."
	if Game.money < LAUNCH_COST:
		return "Not enough money."
	return ""


func announce(kind: String, key: String) -> bool:
	var why := launch_problem()
	if why != "":
		Game.post(why, "warn")
		return false
	if not Game.spend(LAUNCH_COST, "Marketing"):
		return false
	launch = {"kind": kind, "key": key, "day": Game.day + LAUNCH_LEAD}
	launch_result = ""
	Game.post("The %s launch is announced for day %d. Have it ready for the guests by that morning." % [launch_name(launch), int(launch["day"])], "good", true)
	return true


func _launch_morning() -> void:
	if launch.is_empty():
		return
	var day := int(launch["day"])
	if Game.day > day:
		launch = {}
		launch_result = ""
		return
	if Game.day == day:
		if ready(launch):
			launch_result = "on"
			headline("launch", launch_name(launch))
		else:
			launch_result = "flop"
			headline("flop", launch_name(launch))


## The launch's effect on today's draw.
func launch_factor() -> float:
	if launch.is_empty() or Game.day != int(launch["day"]):
		return 1.0
	return LAUNCH_DRAW if launch_result == "on" else LAUNCH_FLOP_DRAW


## A guest who came on the day of a launch that did not happen.
func flopped() -> bool:
	return not launch.is_empty() and Game.day == int(launch["day"]) and launch_result == "flop"


# --- Billboards and the mascot -------------------------------------------------

func billboards() -> int:
	return Game.count_buildings("billboard")


static func billboard_draw_of(n: int) -> float:
	return BILLBOARD_MAX * (1.0 - exp(-float(n) / BILLBOARD_SPAN))


## How many guests the species draws to watch it lately (the exhibit card's
## figures, kept on each animal), by species.
static func popularity() -> Dictionary:
	var out := {}
	for d in Game.dinosaurs:
		if d.dead or d.loose:
			continue
		out[d.species] = float(out.get(d.species, 0.0)) + d.watch_raw
	return out


static func most_popular() -> String:
	var best := ""
	var top := -1.0
	var pop := popularity()
	for sp: String in pop:
		if float(pop[sp]) > top:
			top = float(pop[sp])
			best = sp
	return best


## 0..1: the mascot's popularity against the most watched species' (none
## on show: nothing).
func mascot_pull() -> float:
	if mascot == "":
		return 0.0
	var pop := popularity()
	if not pop.has(mascot):
		return 0.0
	var top := 0.0
	for sp: String in pop:
		top = maxf(top, float(pop[sp]))
	if top <= 0.0:
		return 0.5
	return clampf(float(pop[mascot]) / top, 0.0, 1.0)


func set_mascot(sp: String) -> bool:
	if sp == mascot or not Game.SPECIES.has(sp):
		return false
	if not Game.spend(MASCOT_COST, "Marketing"):
		return false
	mascot = sp
	Game.post("The souvenir shops now stock a %s mascot." % String(Game.SPECIES[sp]["name"]), "good", true)
	return true


## A guest bought a souvenir: the mascot spreads the word.
func sold_souvenir() -> void:
	var k := mascot_pull()
	if k <= 0.0 or _mascot_rep_today >= MASCOT_REP_DAY:
		return
	var add := minf(MASCOT_REP * k, MASCOT_REP_DAY - _mascot_rep_today)
	_mascot_rep_today += add
	reputation = clampf(reputation + add, 0.0, 100.0)


# --- The draw --------------------------------------------------------------------

func campaign_draw() -> float:
	var s := 0.0
	for a: String in campaigns:
		s += float(AUDIENCES[a]["draw"]) * strength(a)
	return s


## Everything marketing does to the guests drawn, as one factor (ParkSim.report).
func draw_factor() -> float:
	if not Game.has(&"marketing"):
		return 1.0
	return (1.0 + campaign_draw() + billboard_draw_of(billboards())) * rep_factor() * launch_factor()


## For the Guests tooltip and the window: [what, factor].
func draw_parts() -> Array:
	return [["Reputation (%s)" % rep_word(reputation), rep_factor()],
		["Campaigns", 1.0 + campaign_draw()],
		["Billboards", 1.0 + billboard_draw_of(billboards())],
		["Launch", launch_factor()]]


# --- Saving ----------------------------------------------------------------------

func to_dict() -> Dictionary:
	var out := {"reputation": reputation, "campaigns": campaigns, "launch": launch, "launch_result": launch_result,
		"mascot": mascot, "press": press, "shown": shown.keys(), "opened": opened.keys(), "known": _known,
		"mascot_rep": _mascot_rep_today}
	# Int keys become strings in a save, so this is an array of the numbers already reported.
	var loose: Array = []
	for n in _loose_seen:
		loose.append(int(n))
	if not loose.is_empty():
		out["loose_seen"] = loose
	return out


func from_dict(d: Dictionary) -> void:
	reputation = clampf(float(d.get("reputation", REP_START)), 0.0, 100.0)
	campaigns = {}
	var c: Dictionary = d.get("campaigns", {})
	for a: String in c:
		if AUDIENCES.has(a):
			campaigns[a] = (c[a] as Dictionary).duplicate()
			for k: String in ["start", "end"]:
				campaigns[a][k] = float(campaigns[a][k])
			campaigns[a]["paid"] = int(campaigns[a].get("paid", -1))
	launch = (d.get("launch", {}) as Dictionary).duplicate()
	if not launch.is_empty():
		launch["day"] = int(launch["day"])
	launch_result = String(d.get("launch_result", ""))
	mascot = String(d.get("mascot", ""))
	if mascot != "" and not Game.SPECIES.has(mascot):
		mascot = ""
	press.clear()
	for p: Dictionary in d.get("press", []):
		press.append(p)
	shown = {}
	for sp in d.get("shown", []):
		shown[String(sp)] = true
	opened = {}
	for t in d.get("opened", []):
		opened[String(t)] = true
	# A save from before marketing: what is there now is not news.
	_known = bool(d.get("known", false))
	_mascot_rep_today = float(d.get("mascot_rep", 0.0))
	# A save without this reports a loose dinosaur once, as it always did.
	_loose_seen = {}
	for n in d.get("loose_seen", []):
		_loose_seen[int(n)] = true
