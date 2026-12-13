class_name Wildlife
extends Node3D
## The nature reserve's ecology (Matt, 2026-12-09; `Game.reserve`, `Game.wildlife`).
## In a reserve there is no park: dinosaurs live loose on the whole island,
## form herds and packs, graze the same pasture the livestock does, hunt,
## breed, grow old and die. This node keeps what the animals share: the herds
## (`bands`), the nests, the day's births and deaths and the history the
## Reserve window draws. Each `Dinosaur` asks it where to roam, what to hunt
## and whom to fight. Outside a reserve it does nothing.
##
## Herds: every animal has a herd number (`Dinosaur.band`). Once a second
## `_band`: an animal with none joins the nearest herd of its species with
## room (for its sex too: `"males"`) or founds one; a herd over its species'
## `"herd"` parts in two (herbivores) or sends its youngest grown animal off
## (carnivores); a herd too small joins a neighbor that has room. A herd has
## an `anchor` cell its members roam about: herbivores move it to fresh
## pasture, carnivores hold it as a territory (`"range"` cells) and move it
## only when beaten or starving.
##
## Rivals: grown male carnivores of one species fight when they meet in a
## territory, or when one has a mate and the other none (`_rivals`,
## `Dinosaur.State.FIGHT`). `settle` gives the winner the ground or the herd.
##
## Breeding: a grown, fed female with a grown male of her herd near her lays a
## clutch every `"breed"` days (`_breed`). A nest hatches after `"incubate"`
## days. No more are laid once dinosaurs, eggs, goats and pigs together reach
## `CEILING` (`room`).
##
## Parks (Matt, 2026-12-13): dinosaurs breed in parks too, by the same rules
## and figures, unless spayed or neutered (`Dinosaur.sterile`). There a
## female's group is her species in her exhibit (`group_of`) in place of a
## herd, she lays only while her exhibit has room for the young (`pen_room`)
## and she is content (`BREED_COMFORT`), and the hatchlings get the park's
## genome for their species (`hatch_genome`), which sets how long they live.
## Herds, rivals, hunting and the season are the reserve's alone.

## Per species: `life` days an animal lives (range), `grow` days to adult,
## `clutch` eggs, `breed` days between clutches, `incubate` days in the nest,
## `herd` most grown animals in a herd or pack, `males` most grown males in it,
## `spread` cells its members keep within of the anchor, `range` cells of
## territory (carnivores), `safe` a grown one is too big for any hunter. The
## figures are ours, tuned with `--reserverun`.
const ECO := {
	"edmontosaurus": {"life": [30, 40], "grow": 5.0, "clutch": [2, 4], "breed": 5.0, "incubate": 1.5, "herd": 14, "males": 99, "spread": 7, "browse": 0.25},
	"deinonychus": {"night": true, "life": [24, 32], "grow": 4.0, "clutch": [3, 5], "breed": 4.0, "incubate": 1.5, "herd": 6, "males": 3, "spread": 6, "range": 22},
	# 2026-12-11 (ours): small, quick, short-lived prey. Matt, 2026-12-12: it bred
	# far too fast (3-6 eggs every 3 days, grown in 3), now a little faster than the Edmontosaurus.
	"thescelosaurus": {"life": [16, 22], "grow": 4.0, "clutch": [3, 5], "breed": 4.0, "incubate": 1.5, "herd": 12, "males": 99, "spread": 6, "browse": 0.3, "quarry": true},
	"triceratops": {"life": [32, 44], "grow": 6.0, "clutch": [2, 3], "breed": 5.0, "incubate": 1.5, "herd": 8, "males": 99, "spread": 7},
	"stegosaurus": {"life": [30, 40], "grow": 6.0, "clutch": [1, 3], "breed": 6.0, "incubate": 1.5, "herd": 6, "males": 99, "spread": 7, "browse": 0.6},
	"allosaurus": {"life": [30, 40], "grow": 6.0, "clutch": [2, 3], "breed": 4.5, "incubate": 2.0, "herd": 3, "males": 1, "spread": 6, "range": 28},
	"ankylosaurus": {"life": [32, 44], "grow": 6.0, "clutch": [1, 3], "breed": 6.0, "incubate": 1.5, "herd": 5, "males": 99, "spread": 7, "browse": 0.15},
	"deinosuchus": {"night": true, "life": [40, 52], "grow": 8.0, "clutch": [2, 4], "breed": 6.0, "incubate": 2.0, "herd": 3, "males": 1, "spread": 5, "range": 20},
	# 2026-12-11 (ours): the pterosaur. A wide range: it flies.
	"quetzalcoatlus": {"life": [30, 40], "grow": 5.0, "clutch": [1, 2], "breed": 5.0, "incubate": 2.0, "herd": 4, "males": 2, "spread": 8, "range": 40},
	"brachiosaurus": {"life": [50, 64], "grow": 9.0, "clutch": [1, 2], "breed": 9.0, "incubate": 2.0, "herd": 6, "males": 99, "spread": 9, "safe": true, "browse": 1.0},
	"spinosaurus": {"life": [30, 40], "grow": 7.0, "clutch": [1, 3], "breed": 5.0, "incubate": 2.0, "herd": 2, "males": 1, "spread": 8, "range": 32, "run": 5.0},
	"tyrannosaurus": {"life": [32, 42], "grow": 8.0, "clutch": [1, 3], "breed": 5.0, "incubate": 2.0, "herd": 2, "males": 1, "spread": 8, "range": 36, "run": 5.0},
}
## Under this many of a species, hunters look elsewhere first.
const RARE := 16.0
const RESPITE := 10            # under this many of a species, only a starving hunter takes one
var _pop: Dictionary = {}
var _pop_day := -1
const CEILING := 1500         # living dinosaurs, eggs, goats and pigs together (Matt, 2026-12-11: it was 240 dinosaurs and eggs, livestock apart)
const BROWSE_KG := 350.0      # kilograms of leaves a whole tree is to a dinosaur
const BROWSE_DAYS := 8.0      # days a stripped tree takes to come back into leaf
var _browse := {}             # tree cell -> Vector3(leaves left 0..1, the clock then, strain then), only trees fed from
const PASTURE_KG := 90.0      # kilograms of plants a whole patch of pasture is to a dinosaur
const SENSE := 70.0           # meters a hunter notices prey or a carcass at
const SCENT := 2000.0         # meters a hungry hunter finds its way to prey from: the whole island
const PACK_REACH := 60.0      # meters within which packmates count on each other in a hunt
## Opportunism (Matt, 2026-12-11: "carnivores should be more opportunistic ...
## their hunger drive should be stronger when they aren't full"; ours): a
## hunter goes to a carcass or loose meat in reach once it is not full
## (SCAVENGE, was 0.4), takes easy prey close by (young, hurt or livestock
## within EASY_REACH) from OPPORTUNE, hunts anything from HUNT_FROM (was 0.7)
## and goes looking further afield from PROWL_FROM.
const SCAVENGE := 0.15        # hunger at which a hunter goes to a carcass in reach
const OPPORTUNE := 0.25
const EASY_REACH := 30.0
## A natural quarry seems this much nearer to a small hunter, and to the rest.
const QUARRY_SMALL := 0.45
const QUARRY_BIG := 0.8
## How far a small hunter that is peckish goes looking for a natural quarry.
const QUARRY_SCENT := 300.0
const HUNT_FROM := 0.5       # and at which it hunts
const PROWL_FROM := 0.65
const STARVING := 0.85        # from this hunger a hunter will take another hunter
const CHASE := 32.0           # game-seconds a hunt lasts before the hunter gives up
const HUNT_REST := 45.0       # and how long it rests before the next
const JOIN_REACH := 60.0      # meters within which an animal joins a herd, or herds merge
const MATE_REACH := 45.0
# Hunters of a pair or pack range over a territory apart and meet now and then,
# so a mate anywhere within this counts for them (2026-12-11: with 45 m the
# big hunters' pairs were hardly ever close enough and never bred, and at 160 m
# the Spinosaurus pairs still mostly were not).
const MATE_REACH_HUNTER := 250.0
const CHALLENGE := 45.0       # meters at which rival males notice each other
const FIGHT_TIME := 30.0      # game-seconds a fight lasts at most
const FIGHT_HIT := 0.12       # share of its attack a fighter lands on a rival
const BEATEN_DAYS := 2.0      # a beaten male neither challenges nor sires for this long
const STARVE := 300.0         # game-seconds from an empty stomach to death
# A hunter goes days between kills, and a big one lives on its fat a good while
# (2026-12-11: founder tyrannosaurs starved on day 2 before they had learned the
# ground; ours).
const STARVE_HUNTER := 720.0
const BIG_HUNTER := 1000.0     # kg: hunters at least this heavy last STARVE_HUNTER, the raptor STARVE
# A hunter's female breeds only this fed, so when kills come seldom the hunters
# stop breeding before they eat their prey out (2026-12-11, it was 0.85: that
# was needed while the big hunters' pairs could not breed at all).
const HUNTER_BREED := 0.65
# The big hunters go longer between kills and are few: they keep the old 0.85
# (at 0.65 the Deinosuchus and the giants were too hungry to lay most days).
const BIG_HUNTER_BREED := 0.85
const GRAZER_BREED := 0.7      # a herbivore female breeds under this hunger (it was 0.6: most mornings blocked)
const ALERT := 36.0           # meters at which prey sees a hunter coming (the watchful: 10 more; was 28 until 2026-12-11)
const FED_REACH := 50.0       # meters within which a hunter's young share what their mother eats
const THIRST := 0.4           # thirst grows this much slower: one long drink a day
const HISTORY_DAYS := 120
const STOCK_GOATS := 10       # goats in each of the two herds "Stock the island" lets out
const STOCK_PIGS := 8         # and pigs in each of its two pig herds

## Herd number -> {"species", "anchor" (cell), "members" (Array[Dinosaur]),
## "center" (Vector3), "move_t", "adults", "males", "females"}. Only "species",
## "anchor" and "move_t" are saved: the rest is counted again each second.
var bands := {}
## {"species", "x", "z", "eggs", "left" (days), "band", "mother"}
var nests: Array[Dictionary] = []
## A row per finished day: {"day", "herbivores", "carnivores", "livestock",
## "born", "died", and a count per species}.
var history: Array[Dictionary] = []
var born_today := 0
var died_today := {}          # cause -> count
static var log_deaths := false  # --reserverun: a DEATH line for each dinosaur that dies
var kills_today := {}         # hunter species -> animals it killed today (dinosaurs, goats, pigs)
var lost_today := {}          # prey species or livestock kind -> animals killed by hunters today
var rng := RandomNumberGenerator.new()
var _counter := 0
var _t := 0.0
var _rival_t := 0.0
var _mm: MultiMesh


func _ready() -> void:
	rng.seed = Animals.run_seed("wildlife")
	Sim.register("wildlife", self)
	Game.day_started.connect(_close_day)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = _nest_mesh()
	_mm.instance_count = 0
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = _mm
	inst.material_override = MeshBuilder.shared_material()
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var big := Game.map_cells * Game.CELL
	inst.custom_aabb = AABB(Vector3(0, -20, 0), Vector3(big, 80, big))
	add_child(inst)


static func eco(sp: String) -> Dictionary:
	return ECO[sp]


## Days this animal lives, from its own `life_factor` (0.85..1.15).
static func life_days(d: Dinosaur) -> float:
	var life: Array = ECO[d.species]["life"]
	return lerpf(float(life[0]), float(life[1]), clampf((d.life_factor - 0.85) / 0.3, 0.0, 1.0))


## The share of its species' life an animal made from a genome this complete
## lives (Matt, 2026-12-13: less than full research on a species shortens its
## animals' lives): GENOME_LIFE_LOW at the hatching threshold
## (`Game.HATCH_GENOME`, 50%), all of it at 100%. A dinosaur's `genome` is
## the species' when it hatched, from the lab or a nest (`hatch_genome`).
const GENOME_LIFE_LOW := 0.4
static func genome_life(genome: float) -> float:
	return lerpf(GENOME_LIFE_LOW, 1.0, clampf((genome - Game.HATCH_GENOME) / (1.0 - Game.HATCH_GENOME), 0.0, 1.0))


## The genome a hatchling gets: the park's research on its species, or a
## whole one in a reserve, which has none.
static func hatch_genome(sp: String) -> float:
	if Game.reserve or Game.research == null:
		return 1.0
	return float(Game.research.genome.get(sp, 1.0))


## A hatchling's traits: halfway between its mother's and father's (`genes`:
## her build, pace and lifespan factor, then his), with a little chance.
func inherit(d: Dinosaur, genes: Array) -> void:
	if genes.size() < 6:
		return
	d.build = clampf((float(genes[0]) + float(genes[3])) * 0.5 + rng.randfn(0.0, MUTATION), Dinosaur.TRAIT_LOW, Dinosaur.TRAIT_HIGH)
	d.pace = clampf((float(genes[1]) + float(genes[4])) * 0.5 + rng.randfn(0.0, MUTATION), Dinosaur.TRAIT_LOW, Dinosaur.TRAIT_HIGH)
	d.life_factor = clampf((float(genes[2]) + float(genes[5])) * 0.5 + rng.randfn(0.0, MUTATION), 0.85, 1.15)
	d._fill_row()


const MUTATION := 0.03        # how far a hatchling's trait strays from its parents' mean (one deviation)


static func grow_days(sp: String) -> float:
	return float(ECO[sp]["grow"])


static func territorial(sp: String) -> bool:
	return ECO[sp].has("range")


# --- Releasing ---------------------------------------------------------------

## Sets a grown animal down (the Animals tools and `stock_island`): in its
## prime, part of the way to its next clutch.
func release(sp: String, c: Vector2i, male_value := -1) -> Dinosaur:
	var d := BuildTool.spawn_dino(sp, c)
	if male_value >= 0:
		d.male = male_value == 1
	else:
		# Evens out the sexes of what has been released so far.
		var m := 0
		var f := 0
		for o in Game.dinosaurs:
			if o != d and not o.dead and o.species == sp and o.growth >= 1.0:
				if o.male:
					m += 1
				else:
					f += 1
		d.male = m < f if m != f else rng.randf() < 0.5
	d.age = rng.randf_range(grow_days(sp), maxf(grow_days(sp) + 1.0, life_days(d) * 0.25))
	d.breed_t = rng.randf_range(0.0, float(ECO[sp]["breed"]) * 0.7)
	# Let out fed (2026-12-11): a hunter has a new island to learn, and a
	# founder tyrannosaur set down half hungry starved before its first kill.
	d.hunger = rng.randf_range(0.0, 0.1)
	return d


## A starting population spread over the island: herds of each herbivore, a
## raptor pack and a pair of each big hunter, the hunters away from the herds.
## Returns how many were released.
## Releases a starting set: herds of each herbivore, a raptor pack, a few of
## each big hunter, and two herds each of goats (`goats` a herd) and pigs.
## `avoid`: cells to keep the herds away from (a mission's start and goal).
func stock_island(goats := STOCK_GOATS, pigs := STOCK_PIGS, avoid: Array = []) -> int:
	var plan := [["edmontosaurus", 12], ["triceratops", 8], ["stegosaurus", 6], ["brachiosaurus", 6],
		["edmontosaurus", 10], ["triceratops", 6], ["ankylosaurus", 5], ["thescelosaurus", 12], ["thescelosaurus", 10],
		["deinonychus", 5], ["quetzalcoatlus", 4], ["allosaurus", 3], ["tyrannosaurus", 2], ["spinosaurus", 2], ["deinosuchus", 3]]
	var taken: Array[Vector2i] = []
	for c: Vector2i in avoid:
		taken.append(c)
	var n := 0
	for row: Array in plan:
		var sp: String = row[0]
		var spot := _open_spot(taken, Game.SPECIES[sp].get("aquatic", false))
		if spot == ParkMap.NO_CELL:
			continue
		taken.append(spot)
		var males := 0
		for k in int(row[1]):
			var c := _near_cell(spot, 4)
			if c == ParkMap.NO_CELL:
				continue
			# A herd is mostly females. A pair is one of each.
			var male := k == 0 or (int(row[1]) > 2 and k % 3 == 0)
			if male:
				males += 1
			release(sp, c, 1 if male else 0)
			n += 1
	# Goats and pigs too: the small hunters live on them (a raptor pack cannot
	# take a grown Triceratops), and they fill the gaps between the herds.
	for h in 4:
		var kind := "goat" if h % 2 == 0 else "pig"
		var count := goats if kind == "goat" else pigs
		var spot := _open_spot(taken, false)
		if spot == ParkMap.NO_CELL:
			continue
		taken.append(spot)
		for k in count:
			var c := _near_cell(spot, 4)
			if c != ParkMap.NO_CELL and Game.livestock.release_grown(kind, c) != null:
				n += 1
	return n


## A walkable cell on the main land far from `taken` (by water for a swimmer).
func _open_spot(taken: Array[Vector2i], shore: bool) -> Vector2i:
	var map := Game.map
	var land := map.region_of(_land_cell())
	var best := ParkMap.NO_CELL
	var best_s := -INF
	for k in 60:
		var c := Vector2i(rng.randi_range(8, map.n - 9), rng.randi_range(8, map.n - 9))
		if not map.is_walkable(c) or map.region_of(c) != land:
			continue
		var s := 1000.0
		for t in taken:
			s = minf(s, c.distance_to(t))
		if shore:
			s = minf(s, 60.0) + (40.0 if water_near(c, 6) else 0.0)
		elif not water_near(c, 40):
			s -= 60.0
		if s > best_s:
			best_s = s
			best = c
	return best


func _land_cell() -> Vector2i:
	var map := Game.map
	var mid := Vector2i(map.n / 2, map.n / 2)
	var c := map.nearest_walkable(mid, map.n / 2)
	return c if c != ParkMap.NO_CELL else mid


func _near_cell(c: Vector2i, reach: int) -> Vector2i:
	var map := Game.map
	var r := map.region_of(c)
	for k in 20:
		var o := c + Vector2i(rng.randi_range(-reach, reach), rng.randi_range(-reach, reach))
		if map.in_bounds(o) and map.is_walkable(o) and map.region_of(o) == r:
			return o
	return c


## Whether any bank of the island lies beside water that is not sea.
func has_fresh_water() -> bool:
	for r: int in Game.map.fresh_shore:
		if not (Game.map.fresh_shore[r] as PackedInt32Array).is_empty():
			return true
	return false


## Whether there is open water within about `reach` cells of `c` (probes on rings).
func water_near(c: Vector2i, reach: int) -> bool:
	var map := Game.map
	var r := 3
	while r <= reach:
		for k in 12:
			var a := TAU * k / 12.0
			var o := c + Vector2i(roundi(cos(a) * r), roundi(sin(a) * r))
			if map.in_bounds(o) and map.is_fresh(o):
				return true
		r += 5
	return false


# --- Each second ---------------------------------------------------------------

## One tick of the reserve's herds, nests and rivals (`Sim`, slot "wildlife").
func sim_tick(dt: float) -> void:
	if dt <= 0.0:
		return
	# Leaves grow back and browsed trees heal or die in every park.
	leaf_clock += dt * season_rate()
	_tend_trees(dt)
	if not Game.reserve:
		_park_tick(dt)
		return
	_t -= dt
	if _t <= 0.0:
		_t += 1.0
		_band()
		_breed(1.0 / Game.DAY_LENGTH)
		_tick_nests(1.0 / Game.DAY_LENGTH)
		_move_anchors(1.0)
	_rival_t -= dt
	if _rival_t <= 0.0:
		_rival_t = 2.0
		_rivals()


## A park's share of the above (2026-12-13): breeding and nests, once a second.
func _park_tick(dt: float) -> void:
	_t -= dt
	if _t <= 0.0:
		_t += 1.0
		_breed(1.0 / Game.DAY_LENGTH)
		_tick_nests(1.0 / Game.DAY_LENGTH)


var _living: Dictionary[String, int] = {}
var _tally_changes := -1
var _tally_size := -1


func count(sp := "") -> int:
	# Kept until a dinosaur is set up, removed or dies (`Dinosaur.changes`).
	if _tally_changes != Dinosaur.changes or _tally_size != Game.dinosaurs.size():
		_tally_changes = Dinosaur.changes
		_tally_size = Game.dinosaurs.size()
		_living.clear()
	if _living.has(sp):
		return _living[sp]
	var n := 0
	for d in Game.dinosaurs:
		if not d.dead and (sp == "" or d.species == sp):
			n += 1
	_living[sp] = n
	return n


func eggs(sp := "") -> int:
	var n := 0
	for nest in nests:
		if sp == "" or nest["species"] == sp:
			n += int(nest["eggs"])
	return n


## Places left on the island: `CEILING` less dinosaurs, eggs and livestock.
## Eggs count, so a clutch laid at the limit cannot hatch past it.
func room() -> int:
	var stock := Game.livestock.count() if Game.livestock != null else 0
	return CEILING - count() - eggs() - stock


func full() -> bool:
	return room() <= 0


## The grown animals of a herd and how they divide; young are members too.
func _band() -> void:
	for id: int in bands:
		var b: Dictionary = bands[id]
		(b["members"] as Array).clear()
		b["adults"] = 0
		b["males"] = 0
		b["females"] = 0
	var loose: Array[Dinosaur] = []
	for d in Game.dinosaurs:
		if d.dead or d.carried:
			continue
		if d.band != 0 and not bands.has(d.band):
			d.band = 0
		if d.band == 0:
			loose.append(d)
		else:
			_count_in(bands[d.band], d)
	for id: int in bands.keys():
		var b: Dictionary = bands[id]
		if (b["members"] as Array).is_empty():
			bands.erase(id)
			continue
		var sum := Vector3.ZERO
		for m: Dinosaur in b["members"]:
			sum += m.position
		b["center"] = sum / (b["members"] as Array).size()
	for d in loose:
		_place(d)
	for id: int in bands.keys():
		if bands.has(id):
			_tidy(id)


func _count_in(b: Dictionary, d: Dinosaur) -> void:
	(b["members"] as Array).append(d)
	if d.growth >= 1.0:
		b["adults"] += 1
		if d.male:
			b["males"] += 1
		else:
			b["females"] += 1


## Whether herd `b` can take the grown animal `d`.
func _room(b: Dictionary, d: Dinosaur) -> bool:
	var e: Dictionary = ECO[d.species]
	if d.growth < 1.0:
		return true
	if int(b["adults"]) >= int(e["herd"]):
		return false
	return not d.male or int(b["males"]) < int(e["males"])


## An animal with no herd: the nearest of its species with room, or its own.
func _place(d: Dinosaur) -> void:
	var best := 0
	var best_d := JOIN_REACH * JOIN_REACH
	var r := d.exhibit_region()
	for id: int in bands:
		var b: Dictionary = bands[id]
		if b["species"] != d.species or id == d.exile or not _room(b, d):
			continue
		var dist := d.position.distance_squared_to(b["center"])
		if dist < best_d and Game.map.region_of(b["anchor"]) == r:
			best_d = dist
			best = id
	if best == 0:
		_counter += 1
		best = _counter
		var anchor := d.cell()
		if territorial(d.species) and d.exile != 0:
			# Driven out or newly grown: ground of its own, away from the others'.
			anchor = _free_ground(d, anchor)
		bands[best] = {"species": d.species, "anchor": anchor, "members": [], "center": d.position,
			"move_t": rng.randf_range(40.0, 120.0), "adults": 0, "males": 0, "females": 0}
	d.band = best
	_count_in(bands[best], d)


## Splits a herd that has outgrown its species, sends surplus grown hunters
## off, and joins a herd too small to a neighbor.
func _tidy(id: int) -> void:
	var b: Dictionary = bands[id]
	var sp: String = b["species"]
	var e: Dictionary = ECO[sp]
	var members: Array = b["members"]
	if territorial(sp):
		# The youngest grown animal over the limit leaves to find its own ground.
		var over_m := int(b["males"]) > int(e["males"])
		if int(b["adults"]) > int(e["herd"]) or over_m:
			var out: Dinosaur = null
			# Too many: the youngest grown leaves, never the group's only male
			# (2026-12-11: groups of three Allosaurus sent their male off when a
			# female grew up, and lived on as females alone).
			var keep_males := not over_m and int(b["females"]) > 0
			for m: Dinosaur in members:
				if m.growth < 1.0 or (over_m and not m.male) or (keep_males and m.male):
					continue
				if out == null or m.age < out.age:
					out = m
			if out != null:
				leave(out)
				return
	elif int(b["adults"]) > int(e["herd"]):
		_part(id)
		return
	var small := int(b["adults"]) < mini(3, int(e["herd"]))
	if not small:
		return
	for other: int in bands:
		if other == id:
			continue
		var o: Dictionary = bands[other]
		if o["species"] != sp or (o["center"] as Vector3).distance_to(b["center"]) > JOIN_REACH:
			continue
		# A lone male hunter joins a group with no male even when it is full:
		# its youngest female then leaves for ground of her own.
		var mates := territorial(sp) and int(b["adults"]) == int(b["males"]) and int(o["males"]) == 0 and int(o["females"]) > 0
		if (int(o["adults"]) + int(b["adults"]) > int(e["herd"]) and not mates) or int(o["males"]) + int(b["males"]) > int(e["males"]):
			continue
		var barred := false
		for m: Dinosaur in members:
			if m.exile == other and not mates:
				barred = true
		if barred or Game.map.region_of(o["anchor"]) != Game.map.region_of(b["anchor"]):
			continue
		for m: Dinosaur in members:
			m.band = other
			_count_in(o, m)
		bands.erase(id)
		return


## A herd parts in two: the half further out along its longest line leaves
## for ground of its own, the young with their mothers.
func _part(id: int) -> void:
	var b: Dictionary = bands[id]
	var members: Array = b["members"]
	var center: Vector3 = b["center"]
	var far: Dinosaur = members[0]
	for m: Dinosaur in members:
		if m.position.distance_squared_to(center) > far.position.distance_squared_to(center):
			far = m
	var axis := (far.position - center)
	axis.y = 0.0
	axis = axis.normalized() if axis.length() > 0.5 else Vector3.RIGHT
	var grown: Array[Dinosaur] = []
	for m: Dinosaur in members:
		if m.growth >= 1.0:
			grown.append(m)
	grown.sort_custom(func(p: Dinosaur, q: Dinosaur) -> bool:
		return (p.position - center).dot(axis) > (q.position - center).dot(axis))
	_counter += 1
	var nid := _counter
	var going := {}
	for k in grown.size() / 2:
		going[grown[k].number] = true
	var first: Dinosaur = grown[0]
	var away := Game.map.world_to_cell(center + axis * 40.0)
	var anchor := fresh_ground(first, away, 10) if Game.map.in_bounds(away) else ParkMap.NO_CELL
	if anchor == ParkMap.NO_CELL:
		anchor = first.cell()
	bands[nid] = {"species": b["species"], "anchor": anchor, "members": [], "center": first.position,
		"move_t": rng.randf_range(90.0, 150.0), "adults": 0, "males": 0, "females": 0}
	for m: Dinosaur in members.duplicate():
		if going.has(m.number) or (m.growth < 1.0 and going.has(m.mother)):
			m.band = nid
			members.erase(m)
			_count_in(bands[nid], m)
	b["adults"] = 0
	b["males"] = 0
	b["females"] = 0
	var stay := members.duplicate()
	members.clear()
	for m: Dinosaur in stay:
		_count_in(b, m)


## `d` leaves its herd for good and will found or join another.
func leave(d: Dinosaur) -> void:
	if bands.has(d.band):
		var b: Dictionary = bands[d.band]
		(b["members"] as Array).erase(d)
		if d.growth >= 1.0:
			b["adults"] -= 1
			if d.male:
				b["males"] -= 1
			else:
				b["females"] -= 1
	d.exile = d.band
	d.band = 0
	d.routine.patrol_post = ParkMap.NO_CELL
	d.routine.bed = ParkMap.NO_CELL


func band_of(d: Dinosaur) -> Dictionary:
	return bands.get(d.band, {})


func herd_size(d: Dinosaur) -> int:
	var b := band_of(d)
	return (b["members"] as Array).size() if not b.is_empty() else 1


## What to call a group of this species.
static func group_word(sp: String) -> String:
	if not Game.SPECIES[sp]["diet"] == "carnivore":
		return "herd"
	return "pack" if int(ECO[sp]["herd"]) > 2 else "pair"


# --- Ground ------------------------------------------------------------------

## Where a member of a herd may wander next: about its herd's anchor, a young
## one about its mother. NO_CELL if nothing suits.
func roam_goal(d: Dinosaur) -> Vector2i:
	var map := Game.map
	var here := d.cell()
	var r := map.region_of(here)
	if r < 0:
		return ParkMap.NO_CELL
	var b := band_of(d)
	var center := here
	var reach := 7
	if d.growth < 0.6 and d.mother >= 0:
		var mom := by_number(d.mother)
		if mom != null and not mom.dead:
			center = mom.cell()
			reach = 3
	if center == here and (not d.male or d.is_carnivore()):
		# A mother stays about her nest while it lies, and a hunter's sire too.
		var nest := nest_of_sire(d.number) if d.male else nest_of(d.number)
		if not nest.is_empty():
			center = map.world_to_cell(Vector3(float(nest["x"]), 0, float(nest["z"])))
			reach = 4
	if center == here and not b.is_empty():
		center = b["anchor"]
		# A grown male hunter with no mate goes looking where there is one.
		if d.male and d.growth >= 1.0 and d.beaten <= 0.0 and territorial(d.species) and int(b["females"]) == 0 and rng.randf() < 0.35:
			var best_d := 240.0 * 240.0
			for id: int in bands:
				var o: Dictionary = bands[id]
				if o["species"] != d.species or int(o["females"]) == 0 or int(o["males"]) >= int(ECO[d.species]["males"]):
					continue
				var dist := d.position.distance_squared_to(o["center"])
				if dist < best_d:
					best_d = dist
					center = map.world_to_cell(o["center"])
			if center != b["anchor"]:
				for k in 6:
					var c := center + Vector2i(Animals.rng.randi_range(-4, 4), Animals.rng.randi_range(-4, 4))
					if map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == r:
						return c
		var e: Dictionary = ECO[d.species]
		reach = int(float(e["range"]) * 0.6) if e.has("range") else int(e["spread"])
	for k in 10:
		var c := center + Vector2i(Animals.rng.randi_range(-reach, reach), Animals.rng.randi_range(-reach, reach))
		if c != here and map.in_bounds(c) and map.is_walkable(c) and map.region_of(c) == r:
			return c
	return ParkMap.NO_CELL


func by_number(n: int) -> Dinosaur:
	for d in Game.dinosaurs:
		if d.number == n:
			return d
	return null


## The best pasture of a few cells looked at within `reach` of `from`, on the
## ground `d` stands on (NO_CELL: none worth the walk).
func fresh_ground(d: Dinosaur, from: Vector2i, reach: int) -> Vector2i:
	var map := Game.map
	var stock := Game.livestock
	var r := map.region_of(d.cell())
	var best := ParkMap.NO_CELL
	var best_s := 0.25
	for k in 8:
		var c := from + Vector2i(Animals.rng.randi_range(-reach, reach), Animals.rng.randi_range(-reach, reach))
		if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != r:
			continue
		var s := stock.pasture(c) + Animals.rng.randf() * 0.1
		if s > best_s:
			best_s = s
			best = c
	return best


## Ground for a hunter with none: the cell of a few tried that lies furthest
## from every territory of its species.
func _free_ground(d: Dinosaur, from: Vector2i) -> Vector2i:
	var map := Game.map
	var r := map.region_of(d.cell())
	var reach := int(ECO[d.species]["range"]) * 3
	var best := from
	var best_s := -INF
	for k in 14:
		var c := from + Vector2i(rng.randi_range(-reach, reach), rng.randi_range(-reach, reach))
		if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != r:
			continue
		var s := 400.0
		for id: int in bands:
			var b: Dictionary = bands[id]
			if b["species"] == d.species and id != d.band:
				s = minf(s, c.distance_to(b["anchor"]))
		s -= c.distance_to(from) * 0.15
		if s > best_s:
			best_s = s
			best = c
	return best


## Herbivores move on to fresh pasture every minute or two, sooner when the
## ground is eaten off. A starving pack moves toward the nearest herd.
func _move_anchors(dt: float) -> void:
	var map := Game.map
	for id: int in bands:
		var b: Dictionary = bands[id]
		var members: Array = b["members"]
		if members.is_empty():
			continue
		b["move_t"] = float(b["move_t"]) - dt
		var lead: Dinosaur = members[0]
		var hungry := 0.0
		for m: Dinosaur in members:
			hungry += m.hunger
			if m.growth >= 1.0 and m.age > lead.age:
				lead = m
		hungry /= members.size()
		var sp: String = b["species"]
		if territorial(sp):
			if hungry > 0.8 and float(b["move_t"]) <= 0.0:
				b["move_t"] = 120.0
				var toward := _nearest_food(lead)
				if toward != ParkMap.NO_CELL:
					b["anchor"] = toward
					for m: Dinosaur in members:
						m.routine.patrol_post = ParkMap.NO_CELL
			continue
		var anchor: Vector2i = b["anchor"]
		var bare := Game.livestock.pasture(anchor) < 0.3 if map.in_bounds(anchor) else true
		if float(b["move_t"]) > 0.0 and not (bare and hungry > 0.45 and float(b["move_t"]) < 60.0):
			continue
		b["move_t"] = rng.randf_range(90.0, 150.0)
		var best := ParkMap.NO_CELL
		var best_s := -INF
		var reach := 30 if bare else 12
		var r := map.region_of(lead.cell())
		for k in 8:
			var c := anchor + Vector2i(rng.randi_range(-reach, reach), rng.randi_range(-reach, reach))
			if not map.in_bounds(c) or not map.is_walkable(c) or map.region_of(c) != r:
				continue
			var s := Game.livestock.pasture(c) * 8.0 + rng.randf() * 2.0
			if not water_near(c, 38):
				s -= 5.0
			for other: int in bands:
				if other != id and not territorial(bands[other]["species"]) and c.distance_to(bands[other]["anchor"]) < 10.0:
					s -= 3.0
			if s > best_s:
				best_s = s
				best = c
		if best != ParkMap.NO_CELL:
			b["anchor"] = best


## Where the nearest prey a starving hunter could go after is (a herd's
## anchor, or livestock), within SCENT.
func _nearest_food(h: Dinosaur) -> Vector2i:
	var best := ParkMap.NO_CELL
	var best_d := SCENT * SCENT
	var r := Game.map.region_of(h.cell())
	var might := _might(h)
	for id: int in bands:
		var b: Dictionary = bands[id]
		if territorial(b["species"]) or (b["members"] as Array).is_empty():
			continue
		var dist := h.position.distance_squared_to(b["center"])
		if dist >= best_d:
			continue
		# Only a herd with something in it the hunter could take.
		for m: Dinosaur in b["members"]:
			if _takes(h, m, might) and Game.map.region_of(m.cell()) == r:
				best_d = dist
				best = m.cell()
				break
	# Goats and pigs get the same respite as a species of dinosaur.
	if Game.livestock != null and (int(_pop.get("livestock", RESPITE)) >= RESPITE or h.hunger >= STARVING):
		var a := Game.livestock.nearest(h.position, r, false)
		if a != null and h.position.distance_squared_to(a.position) < best_d:
			best = a.cell()
	return best


# --- Hunting -----------------------------------------------------------------

## Where a hungry hunter with nothing in reach of its senses heads: the
## nearest herd or livestock within SCENT (NO_CELL: none).
## Easy prey right by a hunter that is not hungry yet: livestock, or a young
## or hurt animal it could take, within EASY_REACH. Null if none.
func easy_prey(h: Dinosaur) -> Object:
	var r := Game.map.region_of(h.cell())
	var might := _might(h)
	var best: Object = null
	var best_d := EASY_REACH
	for d in Game.dinosaurs:
		if d.growth >= 0.7 and d.health >= 0.6 and _quarry_pull(h, d) >= 1.0:
			continue
		var dist := h.position.distance_to(d.position) * _quarry_pull(h, d)
		if dist < best_d and _takes(h, d, might) and Game.map.region_of(d.cell()) == r:
			best = d
			best_d = dist
	# A small hunter with its quarry about leaves the goats for it.
	if best == null and quarry_cell(h) != ParkMap.NO_CELL:
		return null
	if Game.livestock != null and int(_pop.get("livestock", RESPITE)) >= RESPITE:
		var a := Game.livestock.nearest(h.position, r, false)
		if a != null and h.position.distance_to(a.position) < best_d:
			best = a
	return best


## Where a small hunter that is peckish and has nothing easy by it goes: the
## nearest natural quarry within QUARRY_SCENT (Matt, 2026-12-12: steer the
## raptors to the Thescelosaurus; they lived on goats by their den). NO_CELL
## for a big hunter or with none in reach.
func quarry_cell(h: Dinosaur) -> Vector2i:
	if not _quarry_hunter(h):
		return ParkMap.NO_CELL
	var r := Game.map.region_of(h.cell())
	var might := _might(h)
	var best := ParkMap.NO_CELL
	var best_d := QUARRY_SCENT
	for d in Game.dinosaurs:
		if not ECO[d.species].get("quarry", false):
			continue
		var dist := h.position.distance_to(d.position)
		if dist < best_d and _takes(h, d, might) and Game.map.region_of(d.cell()) == r:
			best = d.cell()
			best_d = dist
	return best


func prowl_cell(h: Dinosaur) -> Vector2i:
	return _nearest_food(h)


## What a hungry hunter goes after: what a packmate is already chasing, else
## the likeliest animal it can tackle within SENSE (the young and the hurt
## first, livestock for the small hunters). A Dinosaur, a Stock or null.
func prey_for(h: Dinosaur) -> Object:
	if _pop_day != Game.day or _pop.is_empty():
		_pop_day = Game.day
		_pop.clear()
		for d in Game.dinosaurs:
			if not d.dead:
				_pop[d.species] = int(_pop.get(d.species, 0)) + 1
		if Game.livestock != null:
			_pop["livestock"] = Game.livestock.count()
	var r := Game.map.region_of(h.cell())
	for m in Game.dinosaurs:
		if m != h and not m.dead and m.band == h.band and m.species == h.species and m.state == Dinosaur.State.HUNT \
				and h._valid_prey(m._target) and h.position.distance_squared_to(m.position) < PACK_REACH * PACK_REACH:
			return m._target
	var might := _might(h)
	var best: Object = null
	var reach := SENSE * (Dinosaur.DESPERATE_SENSE if h.desperate() else 1.0)
	var best_s := reach
	for d in Game.dinosaurs:
		var dist := h.position.distance_to(d.position)
		if dist >= reach or not _takes(h, d, might) or Game.map.region_of(d.cell()) != r:
			continue
		var defense := float(d.data["defense"]) * (1.0 if d.growth > 0.7 else 0.0)
		var s := dist * (0.6 if d.growth < 0.7 else 1.0) * (0.7 if d.health < 0.6 else 1.0) * (1.0 + defense / 25.0)
		# Hunters go for what there is most of, so a species grown scarce gets a rest.
		s *= clampf(RARE / maxf(1.0, float(_pop.get(d.species, 0))), 1.0, 3.0)
		s *= _quarry_pull(h, d)
		if s < best_s:
			best_s = s
			best = d
	# Goats and pigs get the same respite as a species of dinosaur.
	if Game.livestock != null and (int(_pop.get("livestock", RESPITE)) >= RESPITE or h.hunger >= STARVING):
		var a := Game.livestock.nearest(h.position, r, false)
		if a != null:
			# A small hunter would rather have a goat than a fight (Matt, 2026-12-11).
			var s := h.position.distance_to(a.position) * (0.6 if h.stomach() < 60.0 else 1.6)
			if s < best_s:
				best = a
	return best


## How much nearer a natural quarry (ECO "quarry": the Thescelosaurus) seems
## to a hunter: a small hunter would rather have one than a goat (0.6 in
## `prey_for`), the rest lean to it a little (Matt, 2026-12-12: raptors and
## Allosaurus should catch it; the figures are ours).
func _quarry_pull(h: Dinosaur, d: Dinosaur) -> float:
	if not ECO[d.species].get("quarry", false):
		return 1.0
	return QUARRY_SMALL if _quarry_hunter(h) else QUARRY_BIG


## A small hunter on land: the raptor (the Quetzalcoatlus fishes).
func _quarry_hunter(h: Dinosaur) -> bool:
	return h.stomach() < 60.0 and not h.fishes()


## What a hunter can bring to a hunt with the packmates near it: the most
## health its prey may have, and the damage a second they do together.
func _might(h: Dinosaur) -> Vector2:
	var limit := h.max_health() * (2.2 if h.hunger > 0.85 else 1.6)
	var bite := float(h.data["attack"]) * lerpf(0.4, 1.0, h.growth)
	for m in Game.dinosaurs:
		if m == h or m.dead or m.band != h.band or m.species != h.species or m.growth < 0.5:
			continue
		if m.state == Dinosaur.State.SLEEP or h.position.distance_squared_to(m.position) > PACK_REACH * PACK_REACH:
			continue
		limit += m.max_health() * 1.1
		bite += float(m.data["attack"]) * lerpf(0.4, 1.0, m.growth)
	return Vector2(limit, bite)


## Whether hunter `h` would go after `d`: another species, not too big, not a
## hunter near its own size, and not prey that would hurt it badly before it
## fell (a hunter already hurt leaves alone anything that hits back).
func _takes(h: Dinosaur, d: Dinosaur, might: Vector2) -> bool:
	if d.dead or d.carried or d.species == h.species or d.max_health() > might.x:
		return false
	# Asleep from a dart (a mission's stray): it cannot run or fight back.
	if d.darted and d.state == Dinosaur.State.SLEEP:
		return true
	if d.is_carnivore() and d.max_health() > h.max_health() * 0.4:
		return false
	# Another hunter is a rival, not a meal: only a starving one hunts it
	# (2026-12-11: the two giants were eating most of the raptors).
	if d.is_carnivore() and h.hunger < STARVING:
		return false
	if ECO[d.species].get("safe", false) and d.growth >= 0.8 and d.health > 0.4:
		return false
	# A species down to its last few is left alone but by the starving, in a
	# chase or an ambush alike (2026-12-11: hunters ate the Edmontosaurus out in
	# a week on one island). `_pop` is counted once a day in `prey_for`.
	if int(_pop.get(d.species, RESPITE)) < RESPITE and h.hunger < STARVING:
		return false
	var defense := float(d.data["defense"]) * (1.0 if d.growth > 0.7 else 0.0)
	# Its herd's armed grown come to its defense, so they count too (2026-12-11:
	# a founder Tyrannosaurus went for a Triceratops herd, lost two thirds of its
	# health in half a minute and starved hurt).
	if not d.is_carnivore():
		var b := band_of(d)
		if not b.is_empty():
			for m: Dinosaur in b["members"]:
				if m != d and not m.dead and m.guards() and m.position.distance_squared_to(d.position) < Dinosaur.DEFEND_REACH * Dinosaur.DEFEND_REACH:
					defense += float(m.data["defense"])
	if defense >= 18.0 and h.health < 0.55 and h.hunger < 0.85:
		return false
	return defense * d.max_health() * d.health / maxf(1.0, might.y) <= h.health * h.max_health() * (0.6 if h.hunger >= 0.85 else 0.4)


# --- Rivals ------------------------------------------------------------------

func _fit(d: Dinosaur) -> bool:
	return d.male and d.growth >= 1.0 and not d.dead and not d.carried and d.beaten <= 0.0 and d.fight_cool <= 0.0 \
		and d.health > 0.6 and d.hunger < 0.8 and d.state in [Dinosaur.State.IDLE, Dinosaur.State.WANDER,
		Dinosaur.State.PATROL, Dinosaur.State.WATCH, Dinosaur.State.INVESTIGATE, Dinosaur.State.FOLLOW, Dinosaur.State.GREET,
		Dinosaur.State.TO_REST, Dinosaur.State.DOZE]


## Grown male hunters of one species that meet: a fight when one stands in the
## other's territory, or one has a mate and the other none.
func _rivals() -> void:
	var males: Array[Dinosaur] = []
	for d in Game.dinosaurs:
		if d.is_carnivore() and _fit(d):
			males.append(d)
	for i in males.size():
		var a := males[i]
		if a.state == Dinosaur.State.FIGHT:
			continue
		for j in range(i + 1, males.size()):
			var b := males[j]
			if b.species != a.species or b.state == Dinosaur.State.FIGHT:
				continue
			if a.position.distance_squared_to(b.position) > CHALLENGE * CHALLENGE or a.exhibit_region() != b.exhibit_region():
				continue
			if not _quarrel(a, b):
				continue
			a.start_fight(b)
			b.start_fight(a)
			break


func _quarrel(a: Dinosaur, b: Dinosaur) -> bool:
	var ba := band_of(a)
	var bb := band_of(b)
	if ba.is_empty() or bb.is_empty():
		return false
	if a.band == b.band:
		# Packmates: over the females, now and then.
		return int(ba["females"]) > 0 and rng.randf() < 0.02
	if (int(ba["females"]) > 0) != (int(bb["females"]) > 0):
		return true
	var reach := float(ECO[a.species]["range"]) * 0.7
	return a.cell().distance_to(bb["anchor"]) < reach or b.cell().distance_to(ba["anchor"]) < reach


## The end of a fight: the loser is driven off. A winner with no mate takes
## the loser's herd. Otherwise the loser's herd gives up its ground.
func settle(winner: Dinosaur, loser: Dinosaur) -> void:
	winner.end_fight(true, loser)
	loser.end_fight(false, winner)
	var bw := band_of(winner)
	var bl := band_of(loser)
	if bw.is_empty() or bl.is_empty():
		return
	if winner.band == loser.band:
		if not loser.dead:
			leave(loser)
	elif int(bl["females"]) > 0 and int(bw["females"]) == 0:
		var old := winner.band
		var into := loser.band
		if not loser.dead:
			leave(loser)
		leave(winner)
		winner.exile = old
		winner.band = into
		_count_in(bl, winner)
	elif not loser.dead:
		bl["anchor"] = _free_ground(loser, loser.cell())
		for m: Dinosaur in bl["members"]:
			m.routine.patrol_post = ParkMap.NO_CELL
	if Game.reserve:
		var what := "killed" if loser.dead else "drove off"
		Game.post("%s %s %s." % [winner.display_name, what, loser.display_name], "info", true)


# --- Breeding ----------------------------------------------------------------

func _sire(f: Dinosaur) -> Dinosaur:
	# The male with the most bouts and fights won (DinoRoutine sparring).
	var best: Dinosaur = null
	var reach := MATE_REACH_HUNTER if f.is_carnivore() else MATE_REACH
	for m: Dinosaur in group_of(f):
		if m.male and m.growth >= 1.0 and not m.dead and m.beaten <= 0.0 and not m.sterile \
				and m.position.distance_squared_to(f.position) < reach * reach \
				and (best == null or m.wins > best.wins):
			best = m
	return best


## In a pack only the oldest grown female still of breeding age lays, as with
## wolves (2026-12-11: every raptor laying 3-5 eggs every four days took the
## pack from 5 to 60 in a fortnight). Null for herbivores, pairs and the small
## groups of three (Allosaurus, Deinosuchus): only groups of PACK_LEADS or more.
const PACK_LEADS := 4
func leading_female(f: Dinosaur) -> Dinosaur:
	if not f.is_carnivore() or int(ECO[f.species]["herd"]) < PACK_LEADS:
		return null
	var best: Dinosaur = null
	for m: Dinosaur in group_of(f):
		if m.male or m.dead or m.sterile or m.growth < 1.0 or m.age > m.lifespan() * 0.9:
			continue
		if best == null or m.age > best.age:
			best = m
	return best


## Why a grown female is not on her way to a clutch ("" if she is).
func breeding_block(f: Dinosaur) -> String:
	if f.sterile:
		return "Spayed"
	if f.growth < 1.0:
		return "Not grown yet"
	if not Game.reserve and not in_pen(f):
		return "Lays only in an exhibit"
	if f.age > f.lifespan() * 0.9:
		return "Too old to breed"
	# A hunter is hungry most of the time between kills: only a starving one waits.
	if f.hunger > (GRAZER_BREED if not f.is_carnivore() else HUNTER_BREED if float(f.data["mass"]) < BIG_HUNTER else BIG_HUNTER_BREED) or f.thirst > 0.7:
		return "Too hungry or thirsty to breed"
	if f.health < 0.5:
		return "Too hurt to breed"
	if not Game.reserve and f.comfort < BREED_COMFORT:
		return "Too unhappy to breed"
	var lead := leading_female(f)
	if lead != null and lead != f:
		return "Only the leading female of her %s lays" % group_word(f.species)
	if _sire(f) == null:
		var neutered := false
		for m: Dinosaur in group_of(f):
			if m.male and m.growth >= 1.0 and not m.dead and m.beaten <= 0.0:
				if not m.sterile:
					return "Her mate is too far away"
				neutered = true
		var group := group_word(f.species) if Game.reserve else "exhibit"
		return ("Every grown male in her %s is neutered" if neutered else "No grown male in her %s") % group
	# A hunter species down to its last few breeds whatever the prey, or the
	# old founders of a scarce species die out with no young behind them.
	# Nor is one with no young or eggs on the island at all: a whole generation
	# held back for want of prey grew old together and died out (rng 7, day 35).
	if Game.reserve and f.is_carnivore() and prey_days() < PREY_DAYS and _count(f.species) >= HUNTERS_FEW \
			and _count(f.species + "/young") > 0:
		return "Too little prey on the island"
	if full():
		return "The island is full"
	if not Game.reserve and pen_room(f) <= 0:
		return "No room in her exhibit for young"
	return ""


# --- Breeding in a park (Matt, 2026-12-13) --------------------------------------

## A park's female lays only at this comfort or more (ours): a miserable
## animal does not breed, so a good exhibit is the one that fills itself.
const BREED_COMFORT := 0.35
var _pens := {}               # "species/region" -> Array[Dinosaur]: who breeds together in a park
var _pen_used := {}           # region -> cells its animals and eggs need ("space")
var _pens_at := -INF


## Whether a park's dinosaur is in an exhibit (not loose or carried).
func in_pen(d: Dinosaur) -> bool:
	return not d.loose and not d.carried and Game.map.is_exhibit(d.exhibit_region())


## The animals a dinosaur breeds with: its herd in a reserve; in a park the
## grown and young of its species in its exhibit (counted once a second).
func group_of(d: Dinosaur) -> Array:
	if Game.reserve:
		return band_of(d).get("members", [])
	_count_pens()
	return _pens.get("%s/%d" % [d.species, d.exhibit_region()], [])


func _count_pens(now_too := false) -> void:
	var now := Game.day * Game.DAY_LENGTH + Game.day_time * Game.DAY_LENGTH
	if not now_too and absf(now - _pens_at) < 1.0:
		return
	_pens_at = now
	_pens.clear()
	_pen_used.clear()
	var map := Game.map
	for d in Game.dinosaurs:
		if d.dead or d.carried or d.loose:
			continue
		var r := d.exhibit_region()
		if not map.is_exhibit(r):
			continue
		var key := "%s/%d" % [d.species, r]
		if not _pens.has(key):
			_pens[key] = []
		(_pens[key] as Array).append(d)
		_pen_used[r] = float(_pen_used.get(r, 0.0)) + float(d.data["space"])
	for nest in nests:
		var r := nest_region(nest)
		_pen_used[r] = float(_pen_used.get(r, 0.0)) + float(Game.SPECIES[String(nest["species"])]["space"]) * int(nest["eggs"])


## The region a nest lies in.
func nest_region(nest: Dictionary) -> int:
	return Game.map.region_of(Game.map.world_to_cell(Vector3(float(nest["x"]), 0, float(nest["z"]))))


## How many more of her species a park female's exhibit has room for: its
## ground and pool (as her comfort counts them) against the `"space"` every
## animal in it and every egg in its nests needs. So breeding stops before the
## exhibit is crowded, and a bigger exhibit holds more. A reserve has only `room`.
func pen_room(f: Dinosaur) -> int:
	_count_pens()
	var r := f.exhibit_region()
	var free := float(Game.map.region_size(r) + f.swim_area(r)) - float(_pen_used.get(r, 0.0))
	return maxi(0, floori(free / float(f.data["space"])))


## How many days the island's prey would feed its hunters: the meat on every
## herbivore a hunter can take (grown Brachiosaurus left out) and every goat
## and pig, over what the hunters eat a day. Worked out every PREY_EVERY
## game-seconds. A hunter lays only above PREY_DAYS (2026-12-11: with every
## hunter breeding they outbred their prey and ate the Edmontosaurus and the
## Triceratops out by day 22; this ties their clutches to the prey there is,
## as territories do).
const PREY_DAYS := 300.0
const HUNTERS_FEW := 6         # a hunter species with fewer than this alive is not held back by PREY_DAYS
var _counts := {}
var _counts_at := -INF

## Living dinosaurs of a species, counted at most every PREY_EVERY game-seconds.
func _count(sp: String) -> int:
	var now := Game.day * Game.DAY_LENGTH + Game.day_time * Game.DAY_LENGTH
	if absf(now - _counts_at) >= PREY_EVERY:
		_counts_at = now
		_counts.clear()
		for d in Game.dinosaurs:
			if not d.dead:
				_counts[d.species] = int(_counts.get(d.species, 0)) + 1
				if d.growth < 1.0:
					_counts[d.species + "/young"] = int(_counts.get(d.species + "/young", 0)) + 1
		for nest in nests:
			var k: String = String(nest["species"]) + "/young"
			_counts[k] = int(_counts.get(k, 0)) + 1
	return int(_counts.get(sp, 0))
const PREY_EVERY := 20.0
var _prey_days := INF
var _prey_at := -INF

func prey_days() -> float:
	var now := Game.day * Game.DAY_LENGTH + Game.day_time * Game.DAY_LENGTH
	if absf(now - _prey_at) < PREY_EVERY:
		return _prey_days
	_prey_at = now
	var meat := 0.0
	var need := 0.0
	for d in Game.dinosaurs:
		if d.dead:
			continue
		if d.is_carnivore():
			need += d.food_per_day()
		elif not (ECO[d.species].get("safe", false) and d.growth >= 0.8):
			meat += d.weight_kg()
	if Game.livestock != null:
		for a in Game.livestock.animals:
			if is_instance_valid(a) and not a.dead:
				meat += float(a.data["meat"])
	_prey_days = meat / maxf(1.0, need)
	return _prey_days


func _breed(days: float) -> void:
	if not Game.reserve:
		_count_pens(true)
	for f in Game.dinosaurs:
		if f.dead or f.male or f.carried or f.sterile or f.growth < 1.0:
			continue
		if breeding_block(f) != "":
			continue
		f.breed_t += days
		var e: Dictionary = ECO[f.species]
		if f.breed_t < float(e["breed"]) or f.state == Dinosaur.State.SLEEP or f._in_water():
			continue
		f.breed_t = 0.0
		var clutch: Array = e["clutch"]
		var n := mini(rng.randi_range(int(clutch[0]), int(clutch[1])), room())
		if not Game.reserve:
			n = mini(n, pen_room(f))
		if n <= 0:
			continue
		var father := _sire(f)
		nests.append({"species": f.species, "x": f.position.x, "z": f.position.z, "eggs": n,
			"left": float(e["incubate"]), "band": f.band, "mother": f.number,
			"sire": father.number if father != null else -1,
			"genes": [f.build, f.pace, f.life_factor] + ([father.build, father.pace, father.life_factor] if father != null else [f.build, f.pace, f.life_factor])})
		_draw_nests()
		if not Game.reserve:
			_count_pens(true)
		Game.post("%s laid %d egg%s." % [f.display_name, n, "" if n == 1 else "s"], "info", true)


func _tick_nests(days: float) -> void:
	var changed := false
	for nest in nests.duplicate():
		nest["left"] = float(nest["left"]) - days
		if float(nest["left"]) > 0.0:
			continue
		nests.erase(nest)
		changed = true
		var c := Game.map.world_to_cell(Vector3(float(nest["x"]), 0, float(nest["z"])))
		var sp: String = nest["species"]
		if not Game.map.is_walkable(c):
			c = Game.map.nearest_walkable(c, 12)
			if c == ParkMap.NO_CELL:
				Game.post("A %s nest was lost to the water." % String(Game.SPECIES[sp]["name"]), "info", true)
				continue
		if not Game.reserve and not Game.map.is_exhibit(Game.map.region_of(c)):
			# Its exhibit was opened up or built over: the rangers take the
			# eggs to the hatchery, and the young wait there to be released.
			for k in int(nest["eggs"]):
				Game.research.hatchlings.append(sp)
			Game.post("Rangers took a %s nest outside any exhibit to the hatchery." % String(Game.SPECIES[sp]["name"]), "info")
			continue
		for k in int(nest["eggs"]):
			var d := BuildTool.spawn_dino(sp, c, hatch_genome(sp), 0.0)
			d.position += Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8))
			d.male = rng.randf() < 0.5
			d.mother = int(nest["mother"])
			d.sire = int(nest.get("sire", -1))
			inherit(d, nest.get("genes", []))
			d.band = int(nest["band"]) if bands.has(int(nest["band"])) and bands[int(nest["band"])]["species"] == sp else 0
			d.hunger = 0.3
			born_today += 1
		if Game.reserve:
			Game.post("%d %s hatched." % [int(nest["eggs"]), Game.SPECIES[sp]["name"]], "good", true)
		else:
			Game.post("%d %s hatched in %s." % [int(nest["eggs"]), Game.SPECIES[sp]["name"], Game.map.exhibit_name(Game.map.region_of(c))], "good")
	if changed:
		_draw_nests()


static func _nest_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	var twig := Color(0.36, 0.27, 0.17)
	mb.add_ring(Vector3(0, 0.05, 0), 0.55, 1.0, 9, twig)
	mb.add_cylinder(Transform3D(Basis(), Vector3(0, 0.0, 0)), 1.05, 0.95, 0.22, 9, Color(0.3, 0.22, 0.14), false)
	var shell := Color(0.9, 0.87, 0.76)
	for k in 4:
		var a := TAU * k / 4.0 + 0.4
		mb.add_sphere(Transform3D(Basis(Vector3.RIGHT, 0.3 * sin(a * 3.0)), Vector3(cos(a) * 0.3, 0.2, sin(a) * 0.3)), Vector3(0.17, 0.24, 0.17), 6, 4, shell)
	return mb.commit()


func _draw_nests() -> void:
	_mm.instance_count = nests.size()
	for i in nests.size():
		var nest := nests[i]
		var x := float(nest["x"])
		var z := float(nest["z"])
		var k := clampf(float(Game.SPECIES[nest["species"]]["bulk"]), 0.6, 1.8)
		var xf := Transform3D(Basis(Vector3.UP, x * 1.7).scaled(Vector3(k, k, k)), Vector3(x, Game.terrain.height_at(x, z), z))
		_mm.set_instance_transform(i, xf)
		_mm.set_instance_color(i, Color.WHITE)


## Her nest while it lies ({} for none).
func nest_of(mother: int) -> Dictionary:
	for nest in nests:
		if int(nest["mother"]) == mother:
			return nest
	return {}


## The nest a male sired while it lies ({} for none).
func nest_of_sire(sire: int) -> Dictionary:
	for nest in nests:
		if int(nest.get("sire", -1)) == sire:
			return nest
	return {}


## How far from its nest a parent sees a thief: a hunter watches its nest
## from further off (Dinosaur.NEST_WATCH) than other mothers (NEST_GUARD).
func nest_watch(parent: Dinosaur) -> float:
	return Dinosaur.NEST_WATCH if parent.is_carnivore() else Dinosaur.NEST_GUARD


## Whether a parent (the mother, or a hunter's sire) is near enough to the
## nest to see a thief off. `but` is left out (a parent asking whether the
## other one is there).
func guarded(nest: Dictionary, but: Dinosaur = null) -> bool:
	var parents: Array[Dinosaur] = [by_number(int(nest["mother"]))]
	var sire := by_number(int(nest.get("sire", -1)))
	if sire != null and sire.is_carnivore():
		parents.append(sire)
	for p in parents:
		if p == null or p == but or p.dead or p.carried or p.power() <= 0.0 or p.growth < 1.0:
			continue
		if Vector2(p.position.x - float(nest["x"]), p.position.z - float(nest["z"])).length() < nest_watch(p):
			return true
	return false


## A thief takes one egg; the last one empties the nest.
func take_egg(nest: Dictionary, thief: Dinosaur) -> void:
	nest["eggs"] = int(nest["eggs"]) - 1
	if int(nest["eggs"]) <= 0:
		nests.erase(nest)
		Game.post("%s ate a %s nest's eggs." % [thief.display_name, String(Game.SPECIES[String(nest["species"])]["name"])], "info", true)
	_draw_nests()


## The nest nearest a point on the ground, for the inspector's hint (or {}).
func nest_at(p: Vector3, reach := 2.5) -> Dictionary:
	for nest in nests:
		if Vector2(float(nest["x"]) - p.x, float(nest["z"]) - p.z).length() < reach:
			return nest
	return {}


# --- The record ---------------------------------------------------------------

## A hunter killed `prey` (a species or livestock kind). Kept by day for the
## Reserve window's table of who eats whom and for `--reserverun`.
func note_kill(hunter: Node, prey: String) -> void:
	if not Game.reserve or not (hunter is Dinosaur):
		return
	var sp: String = (hunter as Dinosaur).species
	(hunter as Dinosaur).kills += 1
	kills_today[sp] = int(kills_today.get(sp, 0)) + 1
	lost_today[prey] = int(lost_today.get(prey, 0)) + 1

func note_death(d: Dinosaur, reason: String) -> void:
	var cause := "other"
	if reason.begins_with("killed by") or reason.begins_with("a fight"):
		cause = "killed"
	elif reason == "starvation":
		cause = "starved"
	elif reason == "dehydration":
		cause = "thirst"
	elif reason == "old age":
		cause = "old age"
	elif reason.begins_with("shot"):
		cause = "shot"
	died_today[cause] = int(died_today.get(cause, 0)) + 1
	if log_deaths:
		print("DEATH %s %s age=%.1f grown=%.2f %s by=%s" % [d.species, cause, d.age, d.growth, "m" if d.male else "f", reason])
	if bands.has(d.band):
		(bands[d.band]["members"] as Array).erase(d)


func note_stock_death(a: Stock) -> void:
	var cause := "killed"
	match a.cause:
		"starved":
			cause = "starved"
		"died of thirst":
			cause = "thirst"
		"died of old age":
			cause = "old age"
		"shot":
			cause = "shot"
	died_today[cause] = int(died_today.get(cause, 0)) + 1


## How much of its food a species takes from trees: 0 a grazer, 1 a browser.
static func browse_share(sp: String) -> float:
	return float(ECO[sp].get("browse", 0.0))


## Hunts by night and rests through the heat of the day (ECO "night": the
## raptor and the Deinosuchus). The rest sleep through a reserve's night.
static func nocturnal(sp: String) -> bool:
	return bool(ECO[sp].get("night", false))


## Top speed in a reserve: the two giants are slower than what they hunt.
static func run_speed(sp: String, usual: float) -> float:
	return float(ECO[sp].get("run", usual))


## Game-seconds of growing the trees have known: runs at the season's rate.
func _leaf_clock() -> float:
	return leaf_clock


# --- Seasons -------------------------------------------------------------------
# The island's wet and dry seasons are `Season` (scripts/season.gd), in parks
# too since 2026-12-13. These wrappers stay for the code that asks Wildlife.
var leaf_clock := 0.0         # game-seconds of growing the trees have known, at `Season.rate()`


static func season_phase() -> float:
	return Season.phase()


## How fast grass and leaves grow back, as a share of the usual.
static func season_rate() -> float:
	return Season.rate()


static func wet_season() -> bool:
	return Season.wet()


## "Wet season, day 3 of 12" for the Reserve window.
static func season_text() -> String:
	return Season.text()


## Leaves left on the tree at `c`, 0..1 (none on a dead one).
func browse(c: Vector2i) -> float:
	var e: Variant = _browse.get(c)
	if e == null:
		return 0.0 if _dead.has(c) else 1.0
	return minf(1.0, (e as Vector3).x + (_leaf_clock() - (e as Vector3).y) / (BROWSE_DAYS * Game.DAY_LENGTH))


## `want` and the answer are in ordinary trees' worth of leaves. A giant tree
## carries `GIANT_LEAVES` times as much.
const GIANT_LEAVES := 5.0

func take_browse(c: Vector2i, want: float) -> float:
	var e: Variant = _browse.get(c)
	if e == null and _dead.has(c):
		return 0.0
	var have := browse(c)
	var strained := 0.0 if e == null else _strain_now(e)
	var k := GIANT_LEAVES if Game.map.is_giant(c) else 1.0
	var got := minf(have * k, want)
	if got > 0.0:
		_browse[c] = Vector3(have - got / k, _leaf_clock(), strained)
	return got


# --- Trees browsed to death ------------------------------------------------------
# Matt, 2026-12-13: overgrazing shows, and "trees stripped often lose leaves and
# eventually die, slowly enough that a balanced herd doesn't flatten its
# exhibit". The same in a park and a reserve (his rule: one way for both). The
# figures are ours. A tree is strained while its leaves are under `STRAIN_BELOW`
# and heals while they are over it: a tree browsed bare and left to grow back
# spends `STRAIN_BELOW` x `BROWSE_DAYS` (3.2) days under, then heals. Browsed
# again as soon as it has leaves on it, it never gets over. `STRAIN_DAYS` days
# under (in all) kill it; `HEAL_DAYS` days over heal all strain. Leaves grow back
# in a straight line between bites, so how long it has been under is worked
# out when it is next looked at (`_strain_now`), and nothing is stepped a tick.
# On the leaf clock, so a dry season, when leaves come back slower, is harder.
#   Browsed bare each time its leaves are back to 0.25 (as soon as it can be
#   browsed again) or 0.4, it dies in about 8 days; to 0.5 in about 13, 0.625
#   about 22, 0.7 about 42, 0.75 about 80; back in full leaf, never. Animals
#   take the leafier tree (`Dinosaur._nearest_tree`), so a tree is browsed low
#   again only where the browsers eat more leaves than their trees grow.
# A dead tree stands bare as a snag for `SNAG_DAYS` and then falls
# (`map.remove_tree`). After `RETURN_DAYS` a new tree grows on the same cell,
# with few leaves at first, once the grass there is no longer grazed down
# (`SAPLING_GRASS`) and nothing has been put there; a snag the player clears is
# gone for good. `life(c)` (1 healthy, 0 dead) dulls a strained tree's leaves
# and grays a dead one (GrazeMarks, the tree shaders).
const STRAIN_BELOW := 0.4
const STRAIN_DAYS := 8.0
const HEAL_DAYS := 8.0
const SNAG_DAYS := 4.0
const RETURN_DAYS := 12.0
const SAPLING_GRASS := 0.6
const SAPLING_LEAVES := 0.3
const TEND_EVERY := 1.0        # game-seconds between looks over some of the trees
const TEND_SOME := 48          # browsed trees looked at each time (dead ones: all)
var _dead := {}               # tree cell -> Vector3(tree kind, the clock it died or fell, 0 standing / 1 fallen)
var trees_died := 0            # since the park began
var trees_died_today := 0
var died_where := {}           # region -> trees browsed to death in it lately (Paula's advice; halves each day)
var died_in := {}              # region -> trees browsed to death in it in all
var _tend_t := 0.0
var _tend_keys: Array = []


## For the park's checksum: browsed trees as saved, dead ones, all that died.
func tree_sum() -> String:
	var browsed := 0
	for c: Vector2i in _browse:
		if _keeps(c):
			browsed += 1
	return "browsed=%d dead=%d died=%d" % [browsed, _dead.size(), trees_died]


## For test runs: trees standing, browsed ones that are thin (under half
## their leaves) or strained (over half way to dying), dead ones standing.
func forest_text() -> String:
	var map := Game.map
	var standing := 0
	for i in map.n * map.n:
		if map.tree[i] != 0:
			standing += 1
	var thin := 0
	var strained := 0
	for c: Vector2i in _browse:
		thin += 1 if browse(c) < 0.5 else 0
		strained += 1 if strain(c) > 0.5 else 0
	return "standing=%d browsed=%d thin=%d strained=%d snags=%d" % [standing, _browse.size(), thin, strained, snags().size()]


## Whether a browsed tree is saved: not back in full leaf, or still strained.
func _keeps(c: Vector2i) -> bool:
	return (browse(c) < 0.99 or strain(c) >= 0.001) and Game.map.in_bounds(c) and Game.map.tree[Game.map.idx_v(c)] != 0


## Strain of a browsed tree as of now, from what it was at its last bite.
func _strain_now(e: Vector3) -> float:
	var span := maxf(0.0, _leaf_clock() - e.y)
	var under := clampf((STRAIN_BELOW - e.x) * BROWSE_DAYS * Game.DAY_LENGTH, 0.0, span)
	return maxf(0.0, e.z + under / (STRAIN_DAYS * Game.DAY_LENGTH) - (span - under) / (HEAL_DAYS * Game.DAY_LENGTH))


## How strained the tree at `c` is, 0 to 1 (1: it dies).
func strain(c: Vector2i) -> float:
	if _dead.has(c):
		return 1.0
	var e: Variant = _browse.get(c)
	return 0.0 if e == null else minf(1.0, _strain_now(e))


## The tree at `c` as drawn: 1 healthy, toward 0.15 as strain grows, 0 dead.
func life(c: Vector2i) -> float:
	if _dead.has(c):
		return 0.0
	var e: Variant = _browse.get(c)
	return 1.0 if e == null else lerpf(1.0, 0.15, minf(1.0, _strain_now(e)))


## Whether the tree at `c` has been browsed to death (still standing or fallen).
func is_dead_tree(c: Vector2i) -> bool:
	return _dead.has(c)


## Dead trees standing as snags (GrazeMarks draws them bare).
func snags() -> Array:
	var out: Array = []
	for c: Vector2i in _dead:
		if (_dead[c] as Vector3).z < 0.5:
			out.append(c)
	return out


## Every tick: some of the browsed trees are looked at (dead of their strain,
## or back in full leaf and forgotten), and every dead one (fallen yet, grown
## back yet).
func _tend_trees(dt: float) -> void:
	_tend_t -= dt
	if _tend_t > 0.0:
		return
	_tend_t += TEND_EVERY
	var map := Game.map
	if _tend_keys.is_empty():
		_tend_keys = _browse.keys()
	for n in mini(TEND_SOME, _tend_keys.size()):
		var c: Vector2i = _tend_keys.pop_back()
		var e: Variant = _browse.get(c)
		if e == null:
			continue
		if not map.in_bounds(c) or map.tree[map.idx_v(c)] == 0:
			_browse.erase(c)   # cleared or bulldozed
			continue
		var now := _strain_now(e)
		if now >= 1.0:
			_kill_tree(c)
		elif now <= 0.0 and browse(c) >= 1.0:
			_browse.erase(c)   # whole again: as if never browsed
	if _dead.is_empty():
		return
	for c: Vector2i in _dead.keys():
		var d: Vector3 = _dead[c]
		var since := _leaf_clock() - d.y
		if d.z < 0.5:
			if map.tree[map.idx_v(c)] == 0:
				_dead.erase(c)   # the player took the snag away
			elif since >= SNAG_DAYS * Game.DAY_LENGTH:
				_dead[c] = Vector3(d.x, _leaf_clock(), 1.0)
				map.remove_tree(c)
		elif since >= RETURN_DAYS * Game.DAY_LENGTH:
			var kind := int(d.x)
			if map.tree[map.idx_v(c)] != 0 or not map.can_place_tree(c, kind):
				# Something stands there now (a building, a path, a tree planted
				# by hand): nothing grows back.
				if map.tree[map.idx_v(c)] != 0 or map.bld[map.idx_v(c)] != null or map.path[map.idx_v(c)] != 0 \
						or map.road[map.idx_v(c)] != 0 or map.track[map.idx_v(c)] != 0 or not map.is_walkable(c):
					_dead.erase(c)
				continue
			if Game.livestock.pasture(c) < SAPLING_GRASS:
				continue   # grazed down: the seedlings are eaten as they come up
			_dead.erase(c)
			if map.add_tree(c, true, kind):
				_browse[c] = Vector3(SAPLING_LEAVES, _leaf_clock(), 0.0)


func _kill_tree(c: Vector2i) -> void:
	var map := Game.map
	_browse.erase(c)
	_forage.erase(c)
	_dead[c] = Vector3(float(map.tree[map.idx_v(c)]), _leaf_clock(), 0.0)
	trees_died += 1
	trees_died_today += 1
	var r := map.region_of(c)
	died_where[r] = float(died_where.get(r, 0.0)) + 1.0
	died_in[r] = int(died_in.get(r, 0)) + 1


## Forage for the owner (Matt, 2026-12-12): "Not every tree should have
## forageables for the player. Maybe something like 25% (they regenerate at the
## same rate as grass)". Which trees bear is fixed by the cell and the island's
## seed, so it is the same after a load. What is taken grows back over
## `Livestock.REGROW_DAYS` on the season's clock, like pasture, and is a store
## of its own: the browsers' leaves are not touched.
const FORAGE_SHARE := 0.25
static var all_bear := false   # tests: every tree bears

var _forage := {}             # bearing tree cell -> Vector2(forage left 0..1, the clock then), only trees picked from


func bears(c: Vector2i) -> bool:
	if not Game.map.in_bounds(c) or Game.map.tree[Game.map.idx_v(c)] == 0 or Game.map.is_giant(c) or _dead.has(c):
		return false
	if all_bear:
		return true
	return float(hash(Vector3i(c.x, c.y, Game.island_seed)) % 1000) < FORAGE_SHARE * 1000.0


## Fruit, nuts and shoots left on the tree at `c`, 0..1 (0 on a tree that bears none).
func forage_left(c: Vector2i) -> float:
	if not bears(c):
		return 0.0
	var e: Variant = _forage.get(c)
	if e == null:
		return 1.0
	return minf(1.0, (e as Vector2).x + (_leaf_clock() - (e as Vector2).y) / (Livestock.REGROW_DAYS * Game.DAY_LENGTH))


func take_forage(c: Vector2i, want: float) -> float:
	var have := forage_left(c)
	var got := minf(have, want)
	if got > 0.0:
		_forage[c] = Vector2(have - got, _leaf_clock())
	return got


## The island's notable animals for the Reserve window: [title, Dinosaur,
## what makes it so]. The oldest, the heaviest, the deadliest hunter and the
## one with the most living young and grandyoung.
func notables() -> Array:
	var oldest: Dinosaur = null
	var heaviest: Dinosaur = null
	var hunter: Dinosaur = null
	var by_number := {}
	for d in Game.dinosaurs:
		if d.dead:
			continue
		by_number[d.number] = d
		if oldest == null or d.age > oldest.age:
			oldest = d
		if heaviest == null or d.weight_kg() > heaviest.weight_kg():
			heaviest = d
		if d.kills > 0 and (hunter == null or d.kills > hunter.kills):
			hunter = d
	# Living descendants: children, and their children, counted to each parent.
	var family := {}
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var seen := {}
		var line: Array[int] = [d.mother, d.sire]
		var depth := 0
		while not line.is_empty() and depth < 6:
			var next: Array[int] = []
			for n in line:
				if n < 0 or seen.has(n):
					continue
				seen[n] = true
				family[n] = int(family.get(n, 0)) + 1
				var p: Dinosaur = by_number.get(n)
				if p != null:
					next.append(p.mother)
					next.append(p.sire)
			line = next
			depth += 1
	var founder: Dinosaur = null
	for n: int in family:
		var p: Dinosaur = by_number.get(n)
		if p != null and (founder == null or int(family[n]) > int(family[founder.number])):
			founder = p
	var out := []
	if oldest != null:
		out.append(["Oldest", oldest, "%.0f days old" % oldest.age])
	if heaviest != null:
		out.append(["Heaviest", heaviest, Dinosaur.weight_text(heaviest.weight_kg())])
	if hunter != null:
		out.append(["Deadliest carnivore", hunter, "%d kill%s" % [hunter.kills, "" if hunter.kills == 1 else "s"]])
	if founder != null:
		out.append(["Largest family", founder, "%d living descendant%s" % [int(family[founder.number]), "" if int(family[founder.number]) == 1 else "s"]])
	return out


func census() -> Dictionary:
	var row := {"herbivores": 0, "carnivores": 0, "livestock": Game.livestock.count() if Game.livestock != null else 0}
	for sp: String in Game.SPECIES:
		row[sp] = 0
	for kind in Livestock.KINDS:
		row[kind] = Game.livestock.count(kind) if Game.livestock != null else 0
	for d in Game.dinosaurs:
		if d.dead:
			continue
		row[d.species] += 1
		row["carnivores" if d.is_carnivore() else "herbivores"] += 1
	return row


func _close_day(day: int) -> void:
	var trees_lost := trees_died_today
	trees_died_today = 0
	for r: int in died_where.keys():
		died_where[r] = float(died_where[r]) * 0.5
		if float(died_where[r]) < 0.1:
			died_where.erase(r)
	if not Game.reserve:
		return
	var row := census()
	row["day"] = day - 1
	row["born"] = born_today
	row["trees_died"] = trees_lost
	var died := 0
	for cause: String in died_today:
		died += int(died_today[cause])
		row["died_" + cause.replace(" ", "_")] = int(died_today[cause])
	row["died"] = died
	for sp: String in kills_today:
		row["kill_" + sp] = int(kills_today[sp])
	for sp: String in lost_today:
		row["lost_" + sp] = int(lost_today[sp])
	history.append(row)
	while history.size() > HISTORY_DAYS:
		history.pop_front()
	Game.post("Day %d: %d herbivores, %d carnivores, %d goats and pigs, %d born, %d died." % [day - 1, int(row["herbivores"]), int(row["carnivores"]), int(row["livestock"]), born_today, died], "info", true)
	born_today = 0
	died_today = {}
	kills_today = {}
	lost_today = {}


func to_dict() -> Dictionary:
	var saved := {}
	for id: int in bands:
		var b: Dictionary = bands[id]
		saved[str(id)] = [b["species"], (b["anchor"] as Vector2i).x, (b["anchor"] as Vector2i).y, b["move_t"]]
	var leaves: Array = []
	for c: Vector2i in _browse:
		if _keeps(c):
			leaves.append([c.x, c.y, snappedf(browse(c), 0.01), snappedf(strain(c), 0.001)])
	var dead: Array = []
	for c: Vector2i in _dead:
		var d: Vector3 = _dead[c]
		dead.append([c.x, c.y, int(d.x), snappedf((_leaf_clock() - d.y) / Game.DAY_LENGTH, 0.01), int(d.z)])
	var picked: Array = []
	for c: Vector2i in _forage:
		var left := forage_left(c)
		if left < 0.99 and bears(c):
			picked.append([c.x, c.y, snappedf(left, 0.01)])
	return {"bands": saved, "nests": nests, "history": history, "counter": _counter, "browse": leaves, "forage": picked,
		"dead_trees": dead, "trees_died": trees_died, "trees_died_today": trees_died_today, "died_where": died_where, "died_in": died_in,
		"born_today": born_today, "died_today": died_today, "kills_today": kills_today, "lost_today": lost_today, "camp": Camp.to_dict(), "outpost": Outpost.to_dict()}


func from_dict(d: Dictionary) -> void:
	Camp.from_dict(d.get("camp", {}))
	Outpost.from_dict(d.get("outpost", {}))
	if Game.player != null:
		Camp.restore(Game.player)
	bands.clear()
	var saved: Dictionary = d.get("bands", {})
	for key: String in saved:
		var row: Array = saved[key]
		bands[int(key)] = {"species": String(row[0]), "anchor": Vector2i(int(row[1]), int(row[2])), "members": [],
			"center": Game.map.cell_center(Vector2i(int(row[1]), int(row[2]))), "move_t": float(row[3]),
			"adults": 0, "males": 0, "females": 0}
	nests.clear()
	for nest: Dictionary in d.get("nests", []):
		nest["eggs"] = int(nest["eggs"])
		nest["band"] = int(nest["band"])
		nest["mother"] = int(nest["mother"])
		nests.append(nest)
	history.clear()
	for row: Dictionary in d.get("history", []):
		history.append(row)
	_browse.clear()
	_tend_keys.clear()
	for row: Array in d.get("browse", []):
		_browse[Vector2i(int(row[0]), int(row[1]))] = Vector3(float(row[2]), _leaf_clock(), float(row[3]) if row.size() > 3 else 0.0)
	_dead.clear()
	for row: Array in d.get("dead_trees", []):
		_dead[Vector2i(int(row[0]), int(row[1]))] = Vector3(float(row[2]), _leaf_clock() - float(row[3]) * Game.DAY_LENGTH, float(row[4]))
	trees_died = int(d.get("trees_died", 0))
	trees_died_today = int(d.get("trees_died_today", 0))
	died_where.clear()
	var where: Dictionary = d.get("died_where", {})
	for key: Variant in where:
		died_where[int(key)] = float(where[key])
	died_in.clear()
	var total: Dictionary = d.get("died_in", {})
	for key: Variant in total:
		died_in[int(key)] = int(total[key])
	_forage.clear()
	for row: Array in d.get("forage", []):
		_forage[Vector2i(int(row[0]), int(row[1]))] = Vector2(float(row[2]), _leaf_clock())
	_counter = int(d.get("counter", 0))
	born_today = int(d.get("born_today", 0))
	died_today = d.get("died_today", {})
	kills_today = d.get("kills_today", {})
	lost_today = d.get("lost_today", {})
	_draw_nests()
