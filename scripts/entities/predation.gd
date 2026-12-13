class_name Predation
## Which prey a hunter goes after, and whether it can take it: one home for
## every mode (Matt, 2026-12-13: one implementation per feature). Until then
## a park's chase (`Dinosaur._find_prey`, `_find_goat`, `_hunting_partner`),
## a reserve's (`Wildlife.prey_for`, `easy_prey`, `quarry_cell`, `_might`,
## `_takes`) and the water ambush (`WaterHabitat._ambush_prey`, a third
## copy) each judged it. The modes still judge differently, on purpose, and
## each difference is a rule of the mode here, not code of its own:
##   size     a park weighs prey by its species' health at its age
##            (`rated_health`, so who hunts what there does not turn on a
##            few percent of build), a reserve by the animal's own
##            (`max_health`)
##   limit    the most health it takes on: a park's 2.4 times its own (4
##            starving), a reserve's 1.6 (2.2 starving), and 1.1 times each
##            helper's. A park's ambush from the water: 2.4, alone, starving
##            or not (as before 2026-12-13; one rule would be Matt's call)
##   helpers  a park's one hungry partner of its species within PARTNER_REACH
##            (the one already hunting first), a reserve's band mates within
##            `Wildlife.PACK_REACH`
##   judge    a park's: any herbivore within the limit. A reserve's (`takes`):
##            also defense and herd defenders against its health, other
##            hunters only when starving, the respite of a scarce species
##            (`Wildlife.RESPITE`), species safe once grown
##   choice   a park's: the nearest in its exhibit, goats and pigs before
##            dinosaurs (the feeding ladder, `Dinosaur._hunter_eat`, puts
##            steps between). A reserve's: scored within its senses (the
##            young, the hurt, the unarmed, the plentiful and its natural
##            quarry first; livestock by the hunter's size)

const PARTNER_REACH := 24.0   # meters: a park's hunting partner
const NEAR_SLACK := 3.0       # meters the index is asked beyond a reach (it is as of the tick's start, flat, in 32 bits)
## `pick`'s kinds.
const DINOS := 1
const STOCK := 2


## The most health prey may have for `h` with the helpers by it (x), and the
## damage a second they do together (y: a reserve's `takes` weighs a fight by
## it). A lurker in the water judges by the same limit as a chase (Matt,
## 2026-12-13; a park's was a flat 2.4 times its own health, alone).
static func might(h: Dinosaur) -> Vector2:
	if not Game.reserve:
		return Vector2(_park_limit(h, partner(h, Game.map.region_of(h.cell()))), 0.0)
	var limit := h.max_health() * (2.2 if h.hunger > 0.85 else 1.6)
	var bite := float(h.data["attack"]) * lerpf(0.4, 1.0, h.growth)
	for m in near(h.position, Wildlife.PACK_REACH):
		if m == h or m.dead or m.band != h.band or m.species != h.species or m.growth < 0.5:
			continue
		if m.state == Dinosaur.State.SLEEP or h.position.distance_squared_to(m.position) > Wildlife.PACK_REACH * Wildlife.PACK_REACH:
			continue
		limit += m.max_health() * 1.1
		bite += float(m.data["attack"]) * lerpf(0.4, 1.0, m.growth)
	return Vector2(limit, bite)


## Whether hunter `h` would go after `d`, with `might` (`might()`). A park's
## hunter: any herbivore within the limit. A reserve's: another species, not
## too big, not a hunter near its own size, and not prey that would hurt it
## badly before it fell (a hunter already hurt leaves alone anything that
## hits back).
static func takes(h: Dinosaur, d: Dinosaur, might: Vector2) -> bool:
	if not Game.reserve:
		return not d.dead and not d.carried and not d.is_carnivore() and d.rated_health() <= might.x
	if d.dead or d.carried or d.species == h.species or d.max_health() > might.x:
		return false
	# Asleep from a dart (a mission's stray): it cannot run or fight back.
	if d.darted and d.state == Dinosaur.State.SLEEP:
		return true
	if d.is_carnivore() and d.max_health() > h.max_health() * 0.4:
		return false
	# Another hunter is a rival, not a meal: only a starving one hunts it
	# (2026-12-11: the two giants were eating most of the raptors).
	if d.is_carnivore() and h.hunger < Wildlife.STARVING:
		return false
	if Wildlife.ECO[d.species].get("safe", false) and d.growth >= 0.8 and d.health > 0.4:
		return false
	# A species down to its last few is left alone but by the starving, in a
	# chase or an ambush alike (2026-12-11: hunters ate the Edmontosaurus out in
	# a week on one island). Counted once a day in `pick`.
	var wild := Game.wildlife
	if wild.population(d.species) < Wildlife.RESPITE and h.hunger < Wildlife.STARVING:
		return false
	var defense := float(d.data["defense"]) * (1.0 if d.growth > 0.7 else 0.0)
	# Its herd's armed grown come to its defense, so they count too (2026-12-11:
	# a founder Tyrannosaurus went for a Triceratops herd, lost two thirds of its
	# health in half a minute and starved hurt).
	if not d.is_carnivore():
		var b := wild.band_of(d)
		if not b.is_empty():
			for m: Dinosaur in b["members"]:
				if m != d and not m.dead and m.guards() and m.position.distance_squared_to(d.position) < Dinosaur.DEFEND_REACH * Dinosaur.DEFEND_REACH:
					defense += float(m.data["defense"])
	if defense >= 18.0 and h.health < 0.55 and h.hunger < 0.85:
		return false
	return defense * d.max_health() * d.health / maxf(1.0, might.y) <= h.health * h.max_health() * (0.6 if h.hunger >= 0.85 else 0.4)


## A park's limit: 2.4 times its species' health at its age (4 starving),
## and 1.1 times its partner's.
static func _park_limit(h: Dinosaur, ally: Dinosaur) -> float:
	var limit := h.rated_health() * (4.0 if h.hunger > 0.85 else 2.4)
	if ally != null:
		limit += ally.rated_health() * 1.1
	return limit


## A park's hunting partner for `h` in region `r`: a hungry one of its
## species nearby, one already hunting first, so the second animal picks up
## the same chase. Null for a loner.
static func partner(h: Dinosaur, r: int) -> Dinosaur:
	if (h.data["social"] as Vector2i).x <= 1 or r < 0:
		return null
	var nearest: Dinosaur
	var best := INF
	for d in near(h.position, PARTNER_REACH):
		if d == h or d.species != h.species or d.dead or d.carried or d.hunger <= 0.5 or d.thirst > 0.75:
			continue
		if d.state in [Dinosaur.State.SLEEP, Dinosaur.State.RAMPAGE, Dinosaur.State.FLEE, Dinosaur.State.DRINK,
				Dinosaur.State.TO_WATER, Dinosaur.State.EAT, Dinosaur.State.TO_FOOD]:
			continue
		var dist := h.position.distance_squared_to(d.position)
		if dist > PARTNER_REACH * PARTNER_REACH or Game.map.region_of(d.cell()) != r:
			continue
		if d.state == Dinosaur.State.HUNT:
			return d
		if dist < best:
			best = dist
			nearest = d
	return nearest


## What hunter `h` in region `r` goes after: what a packmate is already
## chasing, else the best it can take. `kinds`: a park's hunter asks for
## goats and pigs (STOCK) and for dinosaurs (DINOS) apart, at different
## steps of its ladder; a reserve's weighs both at once. A Dinosaur, a Stock
## or null.
static func pick(h: Dinosaur, r: int, kinds := DINOS | STOCK) -> Object:
	if not Game.reserve:
		return _park_stock(h, r) if kinds == STOCK else _park_dino(h, r)
	var wild := Game.wildlife
	wild.count_species()
	for m in near(h.position, Wildlife.PACK_REACH):
		if m != h and not m.dead and m.band == h.band and m.species == h.species and m.state == Dinosaur.State.HUNT \
				and h._valid_prey(m._target) and h.position.distance_squared_to(m.position) < Wildlife.PACK_REACH * Wildlife.PACK_REACH:
			return m._target
	var mig := might(h)
	var best: Object = null
	var reach := Wildlife.SENSE * (Dinosaur.DESPERATE_SENSE if h.desperate() else 1.0)
	var best_s := reach
	for d in near(h.position, reach):
		var dist := h.position.distance_to(d.position)
		if dist >= reach or not takes(h, d, mig) or Game.map.region_of(d.cell()) != r:
			continue
		var defense := float(d.data["defense"]) * (1.0 if d.growth > 0.7 else 0.0)
		var s := dist * (0.6 if d.growth < 0.7 else 1.0) * (0.7 if d.health < 0.6 else 1.0) * (1.0 + defense / 25.0)
		# Hunters go for what there is most of, so a species grown scarce gets a rest.
		s *= clampf(Wildlife.RARE / maxf(1.0, float(wild.population(d.species, 0))), 1.0, 3.0)
		s *= _quarry_pull(h, d)
		if s < best_s:
			best_s = s
			best = d
	# Goats and pigs get the same respite as a species of dinosaur.
	if Game.livestock != null and (wild.population("livestock") >= Wildlife.RESPITE or h.hunger >= Wildlife.STARVING):
		var a := Game.livestock.nearest(h.position, r)
		if a != null:
			# A small hunter would rather have a goat than a fight (Matt, 2026-12-11).
			var s := h.position.distance_to(a.position) * (0.6 if h.stomach() < 60.0 else 1.6)
			if s < best_s:
				best = a
	return best


## A park: the goat or pig a packmate is already after, else the nearest
## live one in the region.
static func _park_stock(h: Dinosaur, r: int) -> Stock:
	if Game.livestock == null:
		return null
	for d in Game.dinosaurs:
		if d != h and d.species == h.species and d.state == Dinosaur.State.HUNT and h._valid_prey(d._target) and d._target is Stock:
			return d._target as Stock
	return Game.livestock.nearest(h.position, r)


## A park: the nearest living herbivore in the region within its might, or
## the one its partner is already after.
static func _park_dino(h: Dinosaur, r: int) -> Dinosaur:
	var best: Dinosaur = null
	var best_d := INF
	var ally := partner(h, r)
	var limit := _park_limit(h, ally)
	if ally != null:
		if ally.state == Dinosaur.State.HUNT and h._valid_prey(ally._target) and ally._target is Dinosaur:
			var quarry := ally._target as Dinosaur
			if quarry.rated_health() <= limit:
				return quarry
	var mig := Vector2(limit, 0.0)
	for d in Game.dinosaurs:
		if Game.map.region_of(d.cell()) != r or not takes(h, d, mig):
			continue
		var dist := h.position.distance_squared_to(d.position)
		if dist < best_d:
			best_d = dist
			best = d
	return best


## The dinosaurs, alive at the tick's start, within about `reach` meters of
## `at`: from the spatial index (the perf rule: ask `Animals.K`, never loop
## over every animal). A little wider than asked: each caller keeps its own
## exact test.
static func near(at: Vector3, reach: float) -> Array[Dinosaur]:
	Dinosaur._fresh()   # outside the dinosaurs' tick (a test) the index is made anew
	var out: Array[Dinosaur] = []
	for row in Animals.K.dinos_near(at.x, at.z, reach + NEAR_SLACK, 0, Animals.E_DEAD):
		var d := Animals.dino_of(row)
		if d != null:
			out.append(d)
	return out


## A reserve: easy prey right by a hunter that is not hungry yet (livestock,
## or a young or hurt animal it could take, within `Wildlife.EASY_REACH`).
## Null if none.
static func easy(h: Dinosaur) -> Object:
	var r := Game.map.region_of(h.cell())
	var mig := might(h)
	var best: Object = null
	var best_d := Wildlife.EASY_REACH
	# A natural quarry counts as nearer than it is (`_quarry_pull`).
	for d in near(h.position, Wildlife.EASY_REACH / minf(Wildlife.QUARRY_SMALL, Wildlife.QUARRY_BIG)):
		if d.growth >= 0.7 and d.health >= 0.6 and _quarry_pull(h, d) >= 1.0:
			continue
		var dist := h.position.distance_to(d.position) * _quarry_pull(h, d)
		if dist < best_d and takes(h, d, mig) and Game.map.region_of(d.cell()) == r:
			best = d
			best_d = dist
	# A small hunter with its quarry about leaves the goats for it.
	if best == null and quarry_cell(h) != ParkMap.NO_CELL:
		return null
	if Game.livestock != null and Game.wildlife.population("livestock") >= Wildlife.RESPITE:
		var a := Game.livestock.nearest(h.position, r)
		if a != null and h.position.distance_to(a.position) < best_d:
			best = a
	return best


## A reserve: where a small hunter that is peckish and has nothing easy by it
## goes, the nearest natural quarry within `Wildlife.QUARRY_SCENT` (Matt,
## 2026-12-12: steer the raptors to the Thescelosaurus; they lived on goats
## by their den). NO_CELL for a big hunter or with none in reach.
static func quarry_cell(h: Dinosaur) -> Vector2i:
	if not _quarry_hunter(h):
		return ParkMap.NO_CELL
	var r := Game.map.region_of(h.cell())
	var mig := might(h)
	var best := ParkMap.NO_CELL
	var best_d := Wildlife.QUARRY_SCENT
	for d in near(h.position, Wildlife.QUARRY_SCENT):
		if not Wildlife.ECO[d.species].get("quarry", false):
			continue
		var dist := h.position.distance_to(d.position)
		if dist < best_d and takes(h, d, mig) and Game.map.region_of(d.cell()) == r:
			best = d.cell()
			best_d = dist
	return best


## The prey `h` lying in wait in the water at its bank in region `home`
## surges at: the nearest goat or pig, or an animal it can take, within
## `WaterHabitat.AMBUSH_REACH`. In a park it turns on the animals it lives
## with only when no feeder keeps it.
static func ambush(h: Dinosaur, home: int) -> Object:
	var best: Object = null
	var best_d := WaterHabitat.AMBUSH_REACH * WaterHabitat.AMBUSH_REACH
	if Game.livestock != null:
		var a := Game.livestock.nearest(h.position, home)
		if a != null and h.position.distance_squared_to(a.position) < best_d:
			best = a
			best_d = h.position.distance_squared_to(a.position)
	if not Game.reserve and Livestock.feeders_in(home) > 0:
		return best
	var mig := might(h)
	for o in near(h.position, WaterHabitat.AMBUSH_REACH):
		if o == h or o.dead or o.carried or o.species == h.species:
			continue
		var dist := h.position.distance_squared_to(o.position)
		if dist >= best_d or Game.map.region_of(o.cell()) != home:
			continue
		if not takes(h, o, mig):
			continue
		best = o
		best_d = dist
	return best


## How much nearer a natural quarry (ECO "quarry": the Thescelosaurus) seems
## to a hunter: a small hunter would rather have one than a goat (0.6 in
## `pick`), the rest lean to it a little (Matt, 2026-12-12: raptors and
## Allosaurus should catch it; the figures are ours).
static func _quarry_pull(h: Dinosaur, d: Dinosaur) -> float:
	if not Wildlife.ECO[d.species].get("quarry", false):
		return 1.0
	return Wildlife.QUARRY_SMALL if _quarry_hunter(h) else Wildlife.QUARRY_BIG


## A small hunter on land: the raptor (the Quetzalcoatlus fishes).
static func _quarry_hunter(h: Dinosaur) -> bool:
	return h.stomach() < 60.0 and not h.fishes()
