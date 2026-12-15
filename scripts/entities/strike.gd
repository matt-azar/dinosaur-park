class_name Strike
## What a shot or a blow along a line meets first, for every weapon in every
## mode (Matt, 2026-12-13: one implementation per feature): the rifle's
## bullets and darts, the spear and the axe, the helicopter's gun. Until then
## each looked for the nearest dinosaur, goat or pig, the giant, the ground or
## the water by itself (`Rifle._segment`, `Spear._hit`, `Helicopter._work_gun`,
## the ground looked for twice). What each weapon can meet, and how closely,
## is its `kinds` and `spread`; what it does to what it meets stays its own.
##
## The nearest wins: dinosaurs and people first, then a goat or a pig no
## further than that (`Livestock.pick`, within `spread` of the line), then the
## giant no further than that. With nothing in front of the ground, a goat, a
## pig or the giant may stand up to `past` meters beyond it (the helicopter's
## burst on a slope).

const GROUND := 1       # the ground or the water stops it (looked for every meter)
const DINOS := 2        # dinosaurs, by their models' hit shapes (`DinoModel.ray_hit`)
const FLYING := 4       # and one gliding in the air by a ball round its body (its model is not drawn then)
const BALLS := 8        # dinosaurs as one ball each and people on foot (a burst, not one round)
const CARRIED := 16     # dinosaurs being carried count too
const STOCK := 32       # goats and pigs
const GIANT := 64       # the giant
const PEOPLE := 128     # guests and staff on foot (with BALLS)

const FLYER_BALL := 2.2   # meters round a gliding flyer's body


## What a line met: `what` (a Dinosaur, a Stock, the Titan, a guest or a
## walker; null: the ground, the water or nothing) at `t` meters along it,
## where on a dinosaur (`zone`, `DinoModel.ray_hit`'s multiplier), and how far
## the ground or the water was (`ground`, -1 if not within reach).
class Hit:
	var t := 0.0
	var what: Object = null
	var zone := 1.0
	var ground := -1.0


## How far along the line from `from` the ground or the water is, looked for
## every `step` meters from `start`; -1 if not within `reach`.
static func ground(from: Vector3, dir: Vector3, reach: float, step := 1.0, start := 0.0) -> float:
	var t := start
	while t <= reach:
		var p := from + dir * t
		if p.y <= maxf(Game.terrain.height_at(p.x, p.z), Game.WATER_LEVEL):
			return t
		t += step
	return -1.0


## What the line from `from` along `dir` (a unit vector) meets first within
## `reach` meters, of `kinds`.
static func ray(from: Vector3, dir: Vector3, reach: float, kinds: int, spread := 0.0, past := 0.0) -> Hit:
	var h := Hit.new()
	h.t = reach
	if kinds & GROUND:
		h.ground = ground(from, dir, reach)
		if h.ground >= 0.0:
			h.t = h.ground
	var carried := kinds & CARRIED != 0
	if kinds & DINOS:
		for d in Game.dinosaurs:
			if d.dead or (d.carried and not carried) or not d.visible or d.model == null:
				continue
			var c := d.position
			var size := d.girth() + d.model.head_height() * 2.0 + 4.0
			var near := clampf((c - from).dot(dir), 0.0, h.t)
			if (from + dir * near).distance_squared_to(c) > size * size:
				continue
			if kinds & FLYING and d.flight != null and d.flight.active and not d.model.visible:
				var along := (c - from).dot(dir)
				if along > 0.0 and along < h.t and (from + dir * along).distance_to(c) < FLYER_BALL:
					h.t = along
					h.what = d
					h.zone = Rifle.BODY
				continue
			var struck: Array = d.model.ray_hit(from, dir, h.t)
			if not struck.is_empty():
				h.t = struck[0]
				h.what = d
				h.zone = struck[1]
	if kinds & BALLS:
		for d in Game.dinosaurs:
			if d.dead or (d.carried and not carried) or not d.visible:
				continue
			var tall := d.model.head_height() if d.model != null else 2.0
			_ball(h, from, dir, d.position + Vector3.UP * tall * 0.45, maxf(d.girth(), tall * 0.35) + spread * 0.5, d)
		if kinds & PEOPLE:
			for v in Game.visitors:
				# Where he is drawn, not simulated: up to 3 m apart (Matt,
				# 2026-12-15: the gun missed guests it was plainly aimed at).
				if not v.dead and not v.hidden:
					_ball(h, from, dir, v.shown_at() + v.shown_axis() * (0.9 * v.scale_factor), 0.5 + spread * 0.5, v)
			if Game.staff != null:
				for w in Game.staff.targets():
					_ball(h, from, dir, w.position + Vector3.UP * 0.9, 0.5 + spread * 0.5, w)
	if kinds & STOCK and Game.livestock != null:
		var a: Stock = Game.livestock.pick(from, dir, h.t + (past if h.what == null else 0.0), spread, true)
		if a != null:
			h.t = (a.position - from).dot(dir)
			h.what = a
			h.zone = 1.0
	if kinds & GIANT and Game.titan != null:
		var limit := h.t + (past if h.what == null else 0.0)
		var big := Game.titan.ray_hit(from, dir, limit, spread)
		if big >= 0.0 and big < limit:
			h.t = big
			h.what = Game.titan
			h.zone = 1.0
	return h


## A ball round `c` of radius `r` that the line passes through nearer than
## anything yet: it is what the line met.
static func _ball(h: Hit, from: Vector3, dir: Vector3, c: Vector3, r: float, what: Object) -> void:
	var t := (c - from).dot(dir)
	if t < 0.0 or t >= h.t or (from + dir * t).distance_squared_to(c) > r * r:
		return
	h.t = t
	h.what = what
	h.zone = 1.0
