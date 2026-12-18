# reference.py --probe tools/comparison/atmosphere.gd --method _brush_test
# --marker "ATMOSPHERE PROBE PASS" -- --brushtest --cells=128 --speed=0
	if _frame != 2:
		return
	var ev := Game.events
	Game.day_time = 0.5
	Game.speed = 1.0
	for values in [[0,0],[1,0],[1,0.25],[1,0.251],[1,1]]:
		ev.cloud = values[0]
		ev.storm = values[1]
		_update_sky(2)
		print("ATMOSPHERE PROBE weather ", values, " wind=",_wind," rain=",rain.emitting," sun=",sun.light_energy)
		assert(rain.emitting == (ev.storm > 0.25))
	assert(rain.amount == 900)
	print("ATMOSPHERE PROBE rain ", rain.amount, " size=",rain.mesh.size," speed=",rain.initial_velocity_min," to ",rain.initial_velocity_max," age=",rain.lifetime," height=",rain.position.y-rig.target.y)
	var key := sun.light_energy
	ev._lightning()
	for step in [0,0.125,0.125]:
		ev.draw_frame(step,0)
		_update_sky(0.01)
		print("ATMOSPHERE PROBE flash ",ev.flash," key=",sun.light_energy-key)
		assert(is_equal_approx(sun.light_energy-key,1.5*ev.flash))
		# The fill goes to the amb_sky and amb_ground shader globals in main.gd.
	Game.speed = 0.0
	_update_sky(0.1)
	assert(not rain.emitting)
	Game.speed = 1.0
	Game.indoors = true
	_update_sky(0.1)
	assert(not rain.emitting and not rain.visible)
	Game.indoors = false
	var sizes := []
	for flock in Game.fx._flocks:
		sizes.append(flock["n"])
	print("ATMOSPHERE PROBE birds ",sizes)
	assert(sizes.size() == 4)
	var goal := MissionFlag.new()
	add_child(goal)
	print("ATMOSPHERE PROBE flag ", MissionFlag.POLE, " cloth=", MissionFlag.CLOTH, " extent=",goal.get_child(0).mesh.get_aabb())
	for piece in LitterRenderer.KINDS:
		var name_ := String(piece["name"])
		print("ATMOSPHERE PROBE litter ", name_, " extent=", LitterRenderer._piece(name_).get_aabb().size)
	print("ATMOSPHERE PROBE PASS")
	get_tree().quit()
