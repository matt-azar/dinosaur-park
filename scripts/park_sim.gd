class_name ParkSim
extends Node
## Brings visitors in through the entrance. How many come depends on the
## dinosaurs on show (and their variety), the park rating and the ticket price.
## `report()` explains the numbers for the Guests tooltip.

const MAX_VISITORS := 600
const BASE_CAP := 15
const CAP_PER_WOW := 14.0
const BASE_RATE := 0.04
const RATE_PER_WOW := 0.05
const VARIETY_BONUS := 0.15

var _spawn_acc := 0.0
var _crowd_t := 0.0


func _process(delta: float) -> void:
	var dt := Game.sim_dt(delta)
	if dt <= 0.0:
		return
	var map := Game.map
	_crowd_t -= dt
	if _crowd_t <= 0.0:
		_crowd_t = 2.0
		Game.crowding = float(Game.visitors.size()) / maxf(8.0, map.visitor_graph.get_point_count())
	if not entrance_open():
		return
	var r := report()
	_spawn_acc += float(r["rate"]) * dt
	while _spawn_acc >= 1.0:
		_spawn_acc -= 1.0
		if Game.day_visitors() < int(r["cap"]):
			_spawn()


static func entrance_open() -> bool:
	var map := Game.map
	return map.in_bounds(map.entrance_cell) and map.visitor_graph.has_point(map.idx_v(map.entrance_cell))


## Attraction, guest cap and arrival rate, with what goes into them.
static func report() -> Dictionary:
	var dinos: Array = []   # [name, wow, note]
	var base := 0.0
	for d in Game.dinosaurs:
		if d.dead:
			continue
		var note := ""
		var w := 0.0
		if d.loose:
			note = "loose: counts for nothing"
		else:
			w = d.wow()
			var bits: Array[String] = []
			if d.growth < 1.0:
				bits.append("juvenile")
			if d.sick:
				bits.append("sick")
			if d.state == Dinosaur.State.SLEEP:
				bits.append("asleep")
			note = ", ".join(bits)
		base += w
		dinos.append([d.display_name, w, note])
	var species := Game.species_on_show().size()
	var variety := 1.0 + VARIETY_BONUS * maxi(0, species - 1)
	var attraction := base * variety
	var rating_f := lerpf(0.4, 1.4, Game.rating / 5.0) if Game.has_rating() else 0.8
	var price_f := clampf(1.6 - Game.entrance_fee / (Game.FEE_ANCHOR * 1.3), 0.1, 1.3)
	# A storm keeps people at home (a severe one most of them); a shower doesn't.
	var storm_f := 1.0
	if Game.events != null and Game.events.is_stormy():
		storm_f = 0.3 if Game.events.severity >= Events.SEVERE_MIN else 0.55
	return {
		"dinos": dinos, "base": base, "species": species, "variety": variety,
		"attraction": attraction,
		"cap": mini(MAX_VISITORS, BASE_CAP + int(attraction * CAP_PER_WOW)),
		"rating_f": rating_f, "price_f": price_f, "storm_f": storm_f,
		"rate": (BASE_RATE + attraction * RATE_PER_WOW) * rating_f * price_f * storm_f,
	}


func _spawn() -> void:
	var v := Visitor.new()
	v.setup(Game.map.entrance_cell, Game.next_visitor_number())
	Game.entities.add_child(v)
	Game.visitors.append(v)
	Game.visitors_total += 1
	Game.earn(Game.entrance_fee, "Tickets")
