	# Passive observer for the stock --survivalprobe (via reference.py).
	# The original node still owns the RNG, drops, timers and trial outcomes.
	if Game.day < 2:
		return
	for child in get_children():
		if not child is SurvivalProbe:
			continue
		var probe: SurvivalProbe = child
		if probe._waiting:
			return
		var pl: Player = Game.player
		if get_meta("observer_drop", -1) != probe._n:
			set_meta("observer_drop", probe._n)
			set_meta("observer_bite", pl._bite_at)
			set_meta("observer_hit", false)
			var cell := Game.map.world_to_cell(pl.position)
			var near := INF
			var kind := ""
			var count := 0
			var within := 0
			for animal in Game.dinosaurs:
				var d: Dinosaur = animal
				if d.dead or not d.carnivore:
					continue
				count += 1
				var delta := d.position - pl.position
				var gap := Vector2(delta.x, delta.z).length()
				if gap < near:
					near = gap
					kind = d.species
				if gap <= 45.0:
					within += 1
			print("OBSERVE trial=%d cell=%d,%d visible=%.2f predators=%d within45=%d nearest=%s gap=%.2f" % [probe._n, cell.x, cell.y, 45 * pl.stealth(), count, within, kind, near])
		elif not get_meta("observer_hit") and pl._bite_at != get_meta("observer_bite"):
			set_meta("observer_hit", true)
			print("OBSERVE trial=%d first_bite=%.2f" % [probe._n, pl._bite_at])
		return
