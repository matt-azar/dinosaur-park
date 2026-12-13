class_name Carcass
## A dead animal and the meat on it: one rule for every carcass, a goat's or
## a pig's (`Stock`) or a dinosaur's, in every mode (Matt, 2026-12-13: one
## implementation per feature). Both keep the same fields for it:
##   `meat`        kilograms of meat left on it
##   `lonely`      in the wild with nothing alive near it (`Livestock` says)
##   `vulture_t`   game-seconds the vultures have had it to themselves
##   `_dead_time`  game-seconds it has lain (spoiling)
##   `number`      which animal it was: when its vultures come and how many
## What differs by animal is a parameter of `rot`: how long it keeps, how much
## slower it spoils with animals about, how fast vultures strip it.
##
## Until 2026-12-13 a dinosaur's carcass was counted in units of its health
## and a hunter eating one took off units and hunger fractions, so a raptor
## stripped about 430 kg off an Edmontosaurus for under 10 kg of food. Now
## every mouthful is kilograms off `meat` (`take`).

const GONE := 0.05            # kg: less than this is no meal, and the carcass is gone
const MEAT_SHARE := 0.5       # of a dinosaur's weight, meat on its carcass
## Vultures (Matt, 2026-12-09; 2026-12-11: 30 to 60 s, it was 60 to 120).
const VULTURE_WAIT := 30.0    # game-seconds a carcass lies alone before a vulture is down
const VULTURE_STAGGER := 31   # and up to this many more, by the carcass, so they do not all come at once
const VULTURE_GLIDE := 10.0   # of that, the last seconds they are seen circling down

## `nearest`'s kinds.
const DINOS := 1              # dinosaurs' carcasses
const STOCK := 2              # goats' and pigs'
const NO_PIGS := 4            # but not a pig's (pigs do not eat their own)
const EDGE := 8               # reach to a dinosaur's flank, not its middle, on the flat (the owner's knife)
const ANY := -99              # `nearest`'s region: any


## Kilograms of meat left on `c`.
static func meat_on(c: Node3D) -> float:
	return maxf(0.0, c.meat)


## Takes up to `kg` off carcass `c`; what it got.
static func take(c: Node3D, kg: float) -> float:
	var got := clampf(kg, 0.0, maxf(0.0, c.meat))
	c.meat -= got
	return got


## How long `c` must lie alone before its vultures are on it.
static func vulture_wait(c: Node3D) -> float:
	return VULTURE_WAIT + float((int(c.number) * 37) % VULTURE_STAGGER)


static func vulture_count(c: Node3D) -> int:
	return 1 + (int(c.number) / 2) % 2


## `dt` game-seconds of carcass `c`: vultures come down on one left alone in
## the wild and take `vulture_kg` a second, and it spoils, `crowd` times as
## fast as alone (a reserve's dinosaur carcass keeps with animals about). True
## once it is gone: eaten, or lain `keep_days`.
static func rot(c: Node3D, dt: float, keep_days: float, crowd: float, vulture_kg: float) -> bool:
	c._dead_time += dt * crowd
	if c.lonely:
		c.vulture_t += dt
		if c.vulture_t > vulture_wait(c):
			take(c, vulture_kg * dt)
	else:
		c.vulture_t = 0.0
	return c.meat <= GONE or c._dead_time > Game.DAY_LENGTH * keep_days


## The nearest carcass with meat on it in region `r` (or ANY) within `reach`
## meters of `from`, of `kinds`. With `clear`, a dinosaur's only while no
## living dinosaur stands within that many meters of it (a pig keeps off).
## Goats' and pigs' are weighed first, then dinosaurs': a nearer dinosaur
## carcass wins. Never one a Quetzalcoatlus is flying home (`Stock.aloft`).
static func nearest(from: Vector3, r: int, reach: float, kinds: int, clear := 0.0) -> Node3D:
	var lv: Livestock = Game.livestock
	if lv == null:
		return null
	var map := Game.map
	var best: Node3D = null
	var best_d := reach * reach
	var flat := kinds & EDGE != 0
	if kinds & STOCK:
		for it: Variant in lv.carcasses:
			if not is_instance_valid(it):
				continue
			var a: Stock = it
			if a.meat <= GONE or a.aloft or a.is_queued_for_deletion() or (kinds & NO_PIGS and a._pig):
				continue
			var dist := _apart(from, a.position, flat)
			if dist < best_d and (r == ANY or map.region_of(a.cell()) == r):
				best_d = dist
				best = a
	if kinds & DINOS:
		for it: Variant in lv.bodies:
			if not is_instance_valid(it):
				continue
			var d: Dinosaur = it
			if d.meat <= GONE or d.is_queued_for_deletion():
				continue
			var dist := _apart(from, d.position, flat)
			if flat:
				var edge := maxf(0.0, sqrt(dist) - d.girth())
				dist = edge * edge
			if dist >= best_d or (r != ANY and map.region_of(d.cell()) != r):
				continue
			if clear > 0.0 and Animals.K.count_near(d.position.x, d.position.z, clear, Animals.K_DINO, 0, Animals.E_DEAD | Animals.E_CARRIED) > 0:
				continue
			best_d = dist
			best = d
	return best


static func _apart(a: Vector3, b: Vector3, flat: bool) -> float:
	if flat:
		return Vector2(a.x - b.x, a.z - b.z).length_squared()
	return a.distance_squared_to(b)
