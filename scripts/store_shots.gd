extends Node
## --shots=FILE.json (2026-12-14): pictures for the store page (the itch.io
## cover and screenshots), taken from fixed camera places in a park, so a
## picture can be taken again after the game changes. Loaded only when asked
## (main._test_script). Use with --showcase (or --load=SLOT) and --nohud, on
## screen (xvfb will do), at the window size the pictures should be.
##
## The file:
##   {"out": "/tmp/shots", "preset": 3, "guests": 450, "settle": 8,
##    "shots": [{"name": "rex", "at": [126, 64], "yaw": 2.5, "pitch": 0.12,
##               "dist": 30, "lift": 3, "time": 0.9, "fov": 50, "frames": 40,
##               "dinos": [{"species": "tyrannosaurus", "cell": [120, 64],
##                          "heading": -1.57, "roar": true}]}]}
## "at" is the cell the camera looks at, "yaw", "pitch" and "dist" place it as
## the orbit camera does (`CameraRig.set_view`), "lift" raises the point looked
## at (meters); or "eye" and "look", each [cell x, cell z, meters above the
## ground], put the camera at one looking at the other, low angles included.
## "time" is the time of day (0 = 06:00, 1 = 22:00). "storm" sets the
## paused lighting from clear (0) to severe (1), 0.75 for a typical storm.
## Omit it to keep the weather at the end of settling. "dinos" moves
## the nearest living dinosaur of that species (or the n-th with "index") to a
## cell and turns it to a heading (radians, 0 = facing +z), standing still
## ("roar": true throws its head up and roars). The park runs at
## normal speed for "settle" seconds after the guests are seeded, so they are
## spread along the paths and in step, then stands still for the pictures.
## "crowds" ([{"cell": [x, z], "reach": 8, "count": 40}]) adds guests on the
## paths near where a picture looks, before the park runs. "remove"
## ([{"type": "billboard", "cell": [166, 111]}]) takes a building out first.
## The player's own graphics settings are put back at the end.

var main: Node3D
var rig: CameraRig
var _spec := {}
var _shots: Array = []
var _out := "user://shots"
var _i := -1
var _wait := 0
var _settle := 0.0
var _old_settings := {}
var _old_preset := 0
var _weather := Vector3.ZERO


func setup(main_node: Node3D, camera: CameraRig, path: String) -> Node:
	main = main_node
	rig = camera
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		push_error("SHOTS: cannot read %s" % path)
		return self
	_spec = parsed
	_shots = _spec.get("shots", [])
	_out = String(_spec.get("out", _out))
	DirAccess.make_dir_recursive_absolute(_out)
	for k: String in Settings.KEYS:
		_old_settings[k] = Settings.get(k)
	_old_preset = Settings.preset
	return self


func _ready() -> void:
	process_priority = 1000   # after everything else in the frame
	if _spec.has("preset"):
		Settings.apply_preset(int(_spec["preset"]))
	if main.has_method("seed_guests"):
		main.seed_guests(int(_spec.get("guests", 0)))
	for c: Dictionary in _spec.get("crowds", []):
		_crowd(c)
	for r: Dictionary in _spec.get("remove", []):
		# Out of the picture: a building of that type, at that cell if one is given (its origin).
		for b: Building in Game.buildings.duplicate():
			var at: Array = r.get("cell", [])
			if b.type == String(r.get("type", "")) and (at.is_empty() or b.origin == Vector2i(int(at[0]), int(at[1]))):
				BuildTool.demolish(b)
	_settle = float(_spec.get("settle", 6.0))
	Game.set_speed(1.0)


func _process(delta: float) -> void:
	if _settle > 0.0:
		_settle -= delta
		if _settle <= 0.0:
			Game.set_speed(0.0)
			_weather = Vector3(Game.events.cloud, Game.events.storm, Game.events.flash)
			_next()
		return
	if _i >= _shots.size():
		return
	var shot: Dictionary = _shots[_i]
	_aim(shot)   # every frame: nothing else may move the camera meanwhile
	_wait -= 1
	if _wait > 0:
		return
	var path := "%s/%s.png" % [_out, String(shot.get("name", str(_i)))]
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT %s" % ProjectSettings.globalize_path(path))
	_next()


func _next() -> void:
	_i += 1
	if _i >= _shots.size():
		_finish()
		return
	var shot: Dictionary = _shots[_i]
	_wait = int(shot.get("frames", 40))
	if shot.has("time"):
		Game.day_time = clampf(float(shot["time"]), 0.0, 0.9999)
	# Only pose the light in the frozen park. A real storm would change the
	# park and move guests out of the way between comparison pictures.
	var weather := _weather
	if shot.has("storm"):
		var strength := clampf(float(shot["storm"]), 0.0, 1.0)
		weather = Vector3(1.0 if strength > 0.0 else 0.0, strength, 0.0)
	Game.events.cloud = weather.x
	Game.events.storm = weather.y
	Game.events.flash = weather.z
	for d: Dictionary in shot.get("dinos", []):
		_pose(d)
	_aim(shot)


func _aim(shot: Dictionary) -> void:
	if shot.has("eye") and shot.has("look"):
		# The camera at "eye" looking at "look": [cell x, cell z, meters above the ground], cells may be fractional.
		var eye := _point(shot["eye"])
		var look := _point(shot["look"])
		var d := eye - look
		var flat := Vector2(d.x, d.z).length()
		rig.target = look
		rig.set_view(atan2(d.x, d.z), 0.5, d.length())
		rig.pitch = atan2(d.y, flat)   # past the orbit camera's limits: a low eye can look up
		rig._want_pitch = rig.pitch
		rig.camera.fov = float(shot.get("fov", CameraRig.FOV))
		return
	var at: Array = shot.get("at", [Game.map.n / 2, Game.map.n / 2])
	var target := Game.map.cell_center(Vector2i(int(at[0]), int(at[1])))
	target.y = Game.map.ground_y(target.x, target.z) + float(shot.get("lift", 0.0))
	rig.target = target
	rig.set_view(float(shot.get("yaw", 0.0)), float(shot.get("pitch", 0.5)), float(shot.get("dist", 40.0)))
	rig.camera.fov = float(shot.get("fov", CameraRig.FOV))


## A point given as [cell x, cell z, meters above the ground].
func _point(a: Array) -> Vector3:
	var x := (float(a[0]) + 0.5) * Game.CELL
	var z := (float(a[1]) + 0.5) * Game.CELL
	return Vector3(x, Game.map.ground_y(x, z) + float(a[2]), z)


## Parties of guests on the paths within "reach" cells of "cell" (more people where a picture looks).
func _crowd(want: Dictionary) -> void:
	var c: Array = want.get("cell", [0, 0])
	var center := Vector2i(int(c[0]), int(c[1]))
	var reach := float(want.get("reach", 8))
	var ids: Array = []
	for id: int in Game.map.visitor_graph.get_point_ids():
		if Vector2(Game.map.cell_of(id) - center).length() <= reach:
			ids.append(id)
	if ids.is_empty():
		print("SHOT no path near %s" % str(center))
		return
	var start := Game.visitors.size()
	while Game.visitors.size() < start + int(want.get("count", 20)):
		var party := ParkSim.spawn_party(Party.roll())
		var at := Game.map.cell_center(Game.map.cell_of(int(ids[randi() % ids.size()])))
		at += Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8))
		for v in party.members:
			v.position = at + (v.position - party.leader.position)


## Moves a dinosaur of the species to the cell and turns it.
func _pose(want: Dictionary) -> void:
	var cell_a: Array = want.get("cell", [0, 0])
	var cell := Vector2i(int(cell_a[0]), int(cell_a[1]))
	var at := Game.map.cell_center(cell)
	var found: Array[Dinosaur] = []
	for d: Dinosaur in Game.dinosaurs:
		if not d.dead and d.species == String(want.get("species", "")):
			found.append(d)
	if found.is_empty():
		print("SHOT no living %s" % want.get("species", ""))
		return
	found.sort_custom(func(a: Dinosaur, b: Dinosaur) -> bool: return a.position.distance_to(at) < b.position.distance_to(at))
	var dino: Dinosaur = found[clampi(int(want.get("index", 0)), 0, found.size() - 1)]
	dino.place_at(cell)
	if want.has("offset"):
		var o: Array = want["offset"]
		dino.position += Vector3(float(o[0]), 0.0, float(o[1]))
	dino._heading = float(want.get("heading", dino._heading))
	dino.rotation.y = dino._heading
	# The library draws it from its row and takes in the node's place only on
	# a tick, which a still park has none of: write the row as well, last tick and this.
	var k := Animals.kernel()
	var p := dino.position
	p.y = Game.map.ground_y(p.x, p.z)
	dino.position = p
	for slots: Array in [[Animals.S_X, Animals.S_Y, Animals.S_Z, Animals.S_HEADING], [Animals.S_PX, Animals.S_PY, Animals.S_PZ, Animals.S_PHEADING]]:
		k.sset(dino.row, slots[0], p.x)
		k.sset(dino.row, slots[1], p.y)
		k.sset(dino.row, slots[2], p.z)
		k.sset(dino.row, slots[3], dino._heading)
	print("SHOT placed %s %d at %s heading %.2f visible %s" % [dino.species, dino.number, str(dino.position), dino._heading, dino.visible])
	if dino.model != null:
		# A still park poses nobody, so the pose is played here: standing, or a roar at its height.
		if bool(want.get("roar", false)):
			dino.model.roar()
		for i in int(float(want.get("pose_time", 0.8)) / 0.1):
			dino.model.animate(0.1, 0.0, false, 0.0, false)


func _finish() -> void:
	set_process(false)
	for k: String in _old_settings:
		Settings.set(k, _old_settings[k])
	Settings.preset = _old_preset
	Settings._save()
	print("SHOTS done: %d pictures in %s" % [_shots.size(), ProjectSettings.globalize_path(_out)])
	get_tree().quit()
