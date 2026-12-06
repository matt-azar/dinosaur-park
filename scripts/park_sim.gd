class_name ParkSim
extends Node
## Brings visitors in through the entrance. How many come depends on the
## dinosaurs on show (and their variety), the park rating and the ticket price.

const MAX_VISITORS := 200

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
	if not map.visitor_graph.has_point(map.idx_v(map.entrance_cell)):
		return
	var attraction := 0.0
	for d in Game.dinosaurs:
		if not d.dead and not d.loose:
			attraction += d.wow()
	attraction *= 1.0 + 0.15 * maxi(0, Game.species_on_show().size() - 1)
	var rate := 0.04 + attraction * 0.05
	rate *= lerpf(0.4, 1.4, Game.rating / 5.0) if Game.has_rating() else 0.8
	rate *= clampf(1.6 - Game.entrance_fee / 65.0, 0.1, 1.3)
	if Game.events != null and Game.events.storm > 0.5:
		rate *= 0.3
	var cap := mini(MAX_VISITORS, 15 + int(attraction * 14.0))
	_spawn_acc += rate * dt
	while _spawn_acc >= 1.0:
		_spawn_acc -= 1.0
		if Game.visitors.size() < cap:
			_spawn()


func _spawn() -> void:
	var v := Visitor.new()
	v.setup(Game.map.entrance_cell, Game.next_visitor_number())
	Game.entities.add_child(v)
	Game.visitors.append(v)
	Game.visitors_total += 1
	Game.earn(Game.entrance_fee, "Tickets")
