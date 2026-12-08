extends Node3D
## Run after asset import: godot --headless tools/rigging/check.tscn

var failures := 0

func _ready() -> void:
	for species: String in Game.SPECIES:
		check_species(species)
	print("RIGTEST %s (%d species, %d failures)" % ["PASS" if failures == 0 else "FAIL", Game.SPECIES.size(), failures])
	get_tree().quit(0 if failures == 0 else 1)


func check_species(species: String) -> void:
	var animal := DinoModel.new()
	add_child(animal)
	var data: Dictionary = Game.SPECIES[species]
	animal.build(species, data, 1)
	animal.set_size(float(data.scale))
	var mesh := animal.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var skeleton := animal.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var limbs := 4 if data.diet == "herbivore" else 2
	if mesh.skin == null or animal._leg_tracks.size() != limbs * 3:
		failures += 1
		push_error("%s has an incomplete bound skeleton or gait" % species)
		animal.free()
		return
	for track: Array in animal._leg_tracks:
		if int(track[0]) < 0 or int(track[2]) < 0:
			failures += 1
			push_error("%s has an unresolved animation track" % species)
			animal.free()
			return
	var thigh: int = animal._leg_tracks[0][0]
	for speed: float in [1.0, 2.0]:
		var start := skeleton.get_bone_pose_rotation(thigh)
		var excursion := 0.0
		for frame in 90:
			animal.animate(1.0 / 30.0, speed, false, 0.0, false)
			excursion = maxf(excursion, start.angle_to(skeleton.get_bone_pose_rotation(thigh)))
		if excursion < 0.15:
			failures += 1
			push_error("%s gait did not move the thigh at speed %.1f" % [species, speed])
	animal.roar()
	for frame in 150:
		animal.animate(1.0 / 30.0, 0.0, frame < 75, 0.3, frame >= 75)
	animal.set_dead()
	for frame in 60:
		animal.animate(1.0 / 30.0, 0.0, false, 0.0, false)
	if not is_equal_approx(animal.rotation.z, PI * 0.5):
		failures += 1
		push_error("%s death pose did not finish" % species)
	animal.free()
