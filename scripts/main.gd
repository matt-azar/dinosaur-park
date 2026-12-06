extends Node3D
## Builds the game world in code and runs it. A saved park is loaded by
## putting its data in Game.pending_load and reloading this scene.
##
## Command-line options (after `--`), mostly for automated testing:
##   --seed=N            terrain seed
##   --demo              start with a sample park
##   --speed=N           starting game speed
##   --cam=x,z,yaw,pitch,dist   camera placement (cells, cells, radians, radians, metres)
##   --frames=N --screenshot=PATH   save a PNG after N frames, then quit
##   --simtest=N         run N frames, print a daily report, then quit
##   --breach            with --demo: open the predator pen, no feeder (escape test)
##   --storm             force a storm at the start
##   --research          run expeditions and hatch whatever becomes available
##   --savetest=N        after N frames save, reload and check the park survived
##   --sick              with --demo: make one dinosaur sick
##   --juveniles         with --demo: dinosaurs start as hatchlings
##   --window=NAME       open a panel at start: feedback, finances, dinos, research or menu
##   --dinos --feedback  add per-dinosaur and guest-feedback detail to the daily report

var terrain: Terrain
var map: ParkMap
var rig: CameraRig
var build_tool: BuildTool
var visuals: ParkVisuals
var menu: Menu
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ProceduralSkyMaterial
var rain: CPUParticles3D
var ring: MeshInstance3D
var _args := {}
var _frame := 0
var _sky_cloud := -1.0
var _test_t := 0.0
var _loaded := false


func _ready() -> void:
	_parse_args()
	var save: Dictionary = Game.pending_load
	Game.pending_load = {}
	_loaded = not save.is_empty()
	Game.reset()
	var seed_value := int(_args.get("seed", "7"))
	seed(int(_args.get("rng", "12345")))
	_setup_environment()

	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	if _loaded:
		terrain.load_heights(int(save["cells"]), Marshalls.base64_to_raw(save["terrain"]).to_float32_array())
	else:
		terrain.generate(Game.MAP_CELLS, seed_value)
	map = ParkMap.new()
	map.name = "ParkMap"
	add_child(map)
	map.setup(terrain)
	if _loaded:
		map.load_dict(save["map"])
	map.rebuild_all()
	Game.terrain = terrain
	Game.map = map
	_add_water()

	visuals = ParkVisuals.new()
	add_child(visuals)
	visuals.setup(map, terrain)
	var entities := Node3D.new()
	entities.name = "Entities"
	add_child(entities)
	Game.entities = entities
	add_child(VisitorRenderer.new())
	Game.research = Research.new()
	add_child(Game.research)
	Game.events = Events.new()
	add_child(Game.events)
	Game.staff = Staff.new()
	add_child(Game.staff)
	add_child(ParkSim.new())

	if _loaded:
		_restore(save)
	else:
		_place_entrance()
		_scatter_trees(seed_value)

	rig = CameraRig.new()
	add_child(rig)
	rig.target = map.cell_center(map.entrance_cell + Vector2i(0, 16))
	rig.yaw = PI
	build_tool = BuildTool.new()
	add_child(build_tool)
	build_tool.camera = rig.camera
	var hud := Hud.new()
	hud.build_tool = build_tool
	add_child(hud)
	menu = Menu.new()
	add_child(menu)
	build_tool.menu_requested.connect(menu.open)
	Game.follow_requested.connect(func(obj: Object) -> void:
		if obj is Node3D:
			rig.focus((obj as Node3D).position)
			rig.follow = obj)
	if _args.has("window"):
		if _args["window"] == "menu":
			menu.open.call_deferred()
		else:
			hud.open_window.call_deferred(String(_args["window"]))
	_add_selection_ring()
	_add_rain()
	Settings.changed.connect(_apply_settings)
	_apply_settings()

	if _args.has("demo") and not _loaded:
		_build_demo()
	if _args.has("speed"):
		Game.set_speed(float(_args["speed"]))
	if _args.has("cam"):
		var p: PackedStringArray = String(_args["cam"]).split(",")
		rig.target = map.cell_center(Vector2i(int(p[0]), int(p[1])))
		rig.yaw = float(p[2])
		rig.pitch = float(p[3])
		rig.set_distance(float(p[4]))
	if _args.has("storm") and not _loaded:
		Game.events.force_storm(120.0)
	if _args.has("simtest") or _args.has("savetest"):
		Game.day_started.connect(_report_day)
	if _loaded:
		Game.post("Park loaded.", "good")
		if Game.test_state.has("checksum"):
			var now := _checksum()
			print("SAVETEST %s" % ("PASS" if now == Game.test_state["checksum"] else "FAIL"))
			print("  before: ", Game.test_state["checksum"])
			print("  after:  ", now)
	else:
		Game.post("Welcome! Fence an enclosure, then open Research to hatch your first dinosaurs.", "good")


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var eq := s.find("=")
		if eq >= 0:
			_args[s.substr(0, eq)] = s.substr(eq + 1)
		else:
			_args[s] = "1"


func _restore(save: Dictionary) -> void:
	Game.from_dict(save["game"])
	for b: Dictionary in save["buildings"]:
		var built := BuildTool.spawn_building(String(b["type"]), Vector2i(int(b["x"]), int(b["z"])), int(b.get("rot", 0)))
		built.customers = int(b.get("customers", 0))
	map.ensure_regions()
	for d: Dictionary in save["dinosaurs"]:
		var pos := Vector3(float(d["x"]), 0, float(d["z"]))
		var dino := BuildTool.spawn_dino(String(d["species"]), map.world_to_cell(pos), float(d.get("genome", 1.0)), float(d.get("growth", 1.0)), int(d["number"]))
		dino.position = Vector3(pos.x, terrain.height_at(pos.x, pos.z), pos.z)
		dino.load_dict(d)
	Game.research.from_dict(save.get("research", {}))
	Game.events.from_dict(save.get("events", {}))


func _process(delta: float) -> void:
	_frame += 1
	_update_sky(delta)
	_update_ring()
	if _args.has("research"):
		_test_t -= Game.sim_dt(delta)
		if _test_t <= 0.0:
			_test_t = 2.0
			_research_test_step()
	if _args.has("screenshot") and _frame == int(_args.get("frames", "90")):
		var img := get_viewport().get_texture().get_image()
		img.save_png(String(_args["screenshot"]))
		print("Saved screenshot to ", _args["screenshot"])
		get_tree().quit()
	if _args.has("simtest") and _frame >= int(_args["simtest"]):
		_report_day(Game.day)
		get_tree().quit()
	if _args.has("savetest"):
		var n := int(_args["savetest"])
		if not _loaded and _frame == n:
			Game.test_state = {"checksum": _checksum()}
			SaveSystem.save("test")
			SaveSystem.load_slot("test", get_tree())
		elif _loaded and _frame >= 600:
			_report_day(Game.day)
			Game.test_state = {}
			get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				Game.toggle_pause()
			KEY_1:
				Game.set_speed(1.0)
			KEY_2:
				Game.set_speed(2.0)
			KEY_3:
				Game.set_speed(4.0)
			KEY_F3:
				Settings.set_value("show_stats", not Settings.show_stats)
			KEY_F5:
				SaveSystem.save("quick")
			KEY_F9:
				SaveSystem.load_slot("quick", get_tree())


# --- World setup -------------------------------------------------------------

func _setup_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.78)
	env.ambient_light_energy = 0.32
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)


func _apply_settings() -> void:
	sun.shadow_enabled = Settings.shadows > 0
	RenderingServer.directional_shadow_atlas_set_size(2048 if Settings.shadows >= 2 else 1024, true)
	sun.directional_shadow_max_distance = 180.0 if Settings.shadows >= 2 else 110.0
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_2X if Settings.msaa > 0 else Viewport.MSAA_DISABLED
	vp.scaling_3d_scale = Settings.render_scale
	var vd := Settings.view_distance()
	rig.camera.far = vd * 2.0 + 300.0
	visuals.set_tree_distance(vd)
	_sky_cloud = -1.0


## Sun position and colour through the day, dimmed and greyed by the weather.
func _update_sky(delta: float) -> void:
	var t := Game.day_time
	var ev := Game.events
	var cloud := ev.cloud if ev != null else 0.0
	var storm := ev.storm if ev != null else 0.0
	var flash := ev.flash if ev != null else 0.0
	sun.rotation_degrees = Vector3(-lerpf(22.0, 158.0, t), -35.0, 0.0)
	var e := sin(t * PI)
	var dim := 1.0 - 0.3 * cloud - 0.4 * storm
	sun.light_energy = (0.26 + 0.22 * e) * dim + flash * 1.5
	sun.light_color = Color(1.0, 0.78, 0.58).lerp(Color(1.0, 0.98, 0.94), e).lerp(Color(0.8, 0.84, 0.9), cloud)
	env.ambient_light_energy = 0.25 * (1.0 - 0.25 * storm) + flash * 0.6
	var vd := Settings.view_distance()
	env.fog_density = 0.75 / vd * (1.0 + 2.0 * storm)
	# The sky is only repainted when the weather has visibly moved on.
	var mix := cloud * 0.6 + storm * 0.4
	if absf(mix - _sky_cloud) > 0.03:
		_sky_cloud = mix
		var grey := Color(0.5, 0.53, 0.57).lerp(Color(0.3, 0.32, 0.36), storm)
		sky_mat.sky_top_color = Color(0.32, 0.52, 0.82).lerp(grey, mix)
		var horizon := Color(0.72, 0.8, 0.88).lerp(grey.lightened(0.15), mix)
		sky_mat.sky_horizon_color = horizon
		sky_mat.ground_horizon_color = horizon
		sky_mat.ground_bottom_color = Color(0.25, 0.35, 0.42).lerp(grey.darkened(0.3), mix)
		env.fog_light_color = Color(0.7, 0.78, 0.86).lerp(grey, mix)
	rain.emitting = storm > 0.25 and Game.speed > 0.0
	if rain.emitting:
		rain.position = rig.target + Vector3(0, 28, 0)


func _add_water() -> void:
	var size := Game.MAP_CELLS * Game.CELL
	var plane := PlaneMesh.new()
	plane.size = Vector2(size + 1200.0, size + 1200.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.3, 0.42, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.12
	mat.metallic_specular = 0.6
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(size * 0.5, Game.WATER_LEVEL - 0.02, size * 0.5)
	add_child(mi)


func _add_rain() -> void:
	var drop := BoxMesh.new()
	drop.size = Vector3(0.05, 1.0, 0.05)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.82, 0.92, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop.material = mat
	rain = CPUParticles3D.new()
	rain.mesh = drop
	rain.amount = 900
	rain.lifetime = 0.8
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = Vector3(45, 1, 45)
	rain.direction = Vector3(0.08, -1, 0)
	rain.spread = 2.0
	rain.gravity = Vector3.ZERO
	rain.initial_velocity_min = 40.0
	rain.initial_velocity_max = 48.0
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.emitting = false
	add_child(rain)


func _add_selection_ring() -> void:
	var mb := MeshBuilder.new()
	mb.add_ring(Vector3.ZERO, 0.88, 1.0, 24, Color(1.0, 0.9, 0.3, 0.9))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	ring = MeshInstance3D.new()
	ring.mesh = mb.commit()
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)


func _update_ring() -> void:
	var obj: Object = Game.selected
	if obj == null or not is_instance_valid(obj) or not obj is Node3D:
		ring.visible = false
		return
	var pos := (obj as Node3D).position
	var radius := 1.0
	if obj is Dinosaur:
		var d := obj as Dinosaur
		radius = maxf(1.5, 3.2 * d.size() * maxf(1.0, float(d.data["bulk"])))
	elif obj is Vehicle:
		radius = 2.6
	elif obj is Building:
		var b := obj as Building
		pos = b.center()
		radius = maxi(b.size.x, b.size.y) * Game.CELL * 0.75
	elif obj is Visitor and (obj as Visitor).hidden:
		ring.visible = false
		return
	ring.visible = true
	ring.position = pos + Vector3(0, 0.2, 0)
	ring.scale = Vector3(radius, 1.0, radius)


func _place_entrance() -> void:
	var ec := Vector2i(Game.MAP_CELLS / 2, 7)
	map.entrance_cell = ec
	BuildTool.spawn_building("entrance", ec + Vector2i(-1, -2))
	var cells: Array[Vector2i] = []
	for z in range(ec.y, ec.y + 6):
		cells.append(Vector2i(ec.x, z))
	map.add_paths(cells)


func _scatter_trees(seed_value: int) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value + 101
	noise.frequency = 0.06
	var ec := map.entrance_cell
	for z in map.n:
		for x in map.n:
			var c := Vector2i(x, z)
			if absi(x - ec.x) < 9 and z < 22:
				continue
			if not map.can_place_tree(c) or terrain.cell_slope(c) > 2.5:
				continue
			if terrain.cell_height(c) < 0.4:
				continue
			var forest := noise.get_noise_2d(x, z)
			if (forest > 0.2 and randf() < 0.5) or randf() < 0.015:
				map.add_tree(c, false)
	map.trees_changed.emit()


# --- Testing helpers ---------------------------------------------------------

func _fence_rect(p: Vector2i, q: Vector2i) -> void:
	var edges: Array[Vector3i] = []
	edges.append_array(map.fence_line_edges(p, Vector2i(q.x, p.y)))
	edges.append_array(map.fence_line_edges(Vector2i(q.x, p.y), q))
	edges.append_array(map.fence_line_edges(q, Vector2i(p.x, q.y)))
	edges.append_array(map.fence_line_edges(Vector2i(p.x, q.y), p))
	map.add_fences(edges)


func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := Vector2i(signi(b.x - a.x), signi(b.y - a.y))
	var c := a
	out.append(c)
	while c != b:
		c += d
		out.append(c)
	return out


## A small working park: two enclosures either side of a main path, guest
## buildings, a ranger station, a lab and hatchery, and a safari loop.
func _build_demo() -> void:
	var cx := Game.MAP_CELLS / 2
	terrain.blend_rect(Rect2i(cx - 22, 8, 46, 38), 1.8, 5.0)
	terrain.apply_brush(Vector2(cx - 11, 23), 3.5, "flatten", 1.0, -1.4)
	terrain.apply_brush(Vector2(cx + 13, 23), 3.0, "flatten", 1.0, -1.4)
	map.add_paths(_line(Vector2i(cx, 13), Vector2i(cx, 41)))
	var b0 := Vector2i(cx + 2, 18)
	_fence_rect(Vector2i(cx - 18, 18), Vector2i(cx - 2, 38))
	_fence_rect(b0, Vector2i(cx + 18, 38))
	BuildTool.spawn_building("herbivore_feeder", Vector2i(cx - 6, 33))
	if not _args.has("breach"):
		BuildTool.spawn_building("carnivore_feeder", Vector2i(cx + 8, 32))
	BuildTool.spawn_building("viewing_platform", Vector2i(cx - 1, 28))
	BuildTool.spawn_building("viewing_platform", Vector2i(cx + 1, 30))
	BuildTool.spawn_building("food_stand", Vector2i(cx + 1, 14))
	BuildTool.spawn_building("restroom", Vector2i(cx - 2, 14))
	BuildTool.spawn_building("souvenir_shop", Vector2i(cx + 1, 10))
	BuildTool.spawn_building("shelter", Vector2i(cx - 2, 10))
	BuildTool.spawn_building("ranger_station", Vector2i(cx - 6, 14))
	BuildTool.spawn_building("fossil_lab", Vector2i(cx + 4, 14))
	BuildTool.spawn_building("hatchery", Vector2i(cx + 7, 14))
	# Safari loop: out from the station, through the herbivore enclosure and back.
	BuildTool.spawn_building("tour_station", Vector2i(cx - 2, 40))
	var track: Array[Vector2i] = []
	track.append_array(_line(Vector2i(cx - 3, 40), Vector2i(cx - 14, 40)))
	track.append_array(_line(Vector2i(cx - 14, 39), Vector2i(cx - 14, 30)))
	track.append_array(_line(Vector2i(cx - 13, 30), Vector2i(cx - 3, 30)))
	track.append_array(_line(Vector2i(cx - 3, 31), Vector2i(cx - 3, 39)))
	map.add_tracks(track)
	var growth := 0.0 if _args.has("juveniles") else 1.0
	var herd: Array[Dinosaur] = []
	for i in 4:
		herd.append(BuildTool.spawn_dino("edmontosaurus", Vector2i(cx - 12 + i * 2, 26 + (i % 2) * 2), 1.0, growth))
	var allo := BuildTool.spawn_dino("allosaurus", Vector2i(cx + 10, 26), 1.0, growth)
	map.ensure_regions()
	if _args.has("breach"):
		for z in range(24, 30):
			map.remove_fence(Vector3i(b0.x, z, 1), true)
		allo.hunger = 0.7
	if _args.has("sick"):
		herd[0].make_sick()


## Sends dig teams and hatches whatever the labs unlock, releasing hatchlings
## into the herbivore enclosure.
func _research_test_step() -> void:
	var r := Game.research
	var sites: Array = Game.DIG_SITES.keys()
	if r.expeditions.size() < Research.MAX_EXPEDITIONS:
		r.send(sites[(r.completed + r.expeditions.size()) % sites.size()])
	for sp: String in Game.SPECIES:
		if sp != "edmontosaurus" and r.hatch_problem(sp) == "" and Game.species_on_show().get(sp, false) == false and r.ready_count(sp) == 0:
			var incubating := false
			for egg in r.eggs:
				if egg["species"] == sp:
					incubating = true
			if not incubating:
				r.hatch(sp)
	for sp: String in r.hatchlings.duplicate():
		if r.take_ready(sp):
			var carn: bool = Game.SPECIES[sp]["diet"] == "carnivore"
			var c := Vector2i(Game.MAP_CELLS / 2 + (8 if carn else -8) + randi_range(-3, 3), 28 + randi_range(-3, 3))
			BuildTool.spawn_dino(sp, map.nearest_walkable(c), float(r.genome[sp]), 0.0)


func _checksum() -> String:
	var pos := 0.0
	var needs := 0.0
	for d in Game.dinosaurs:
		pos += d.position.x + d.position.z
		needs += d.hunger + d.thirst + d.health + d.growth + d.age
	var paths := 0
	var tracks := 0
	var trees := 0
	for i in map.n * map.n:
		paths += map.path[i]
		tracks += map.track[i]
		trees += map.tree[i]
	var genome := 0.0
	for sp: String in Game.research.genome:
		genome += float(Game.research.genome[sp])
	return "money=%d day=%d buildings=%d dinos=%d fences=%d paths=%d tracks=%d trees=%d pos=%.1f needs=%.2f genome=%.2f feedback=%d objectives=%d" % [
		Game.money, Game.day, Game.buildings.size(), Game.dinosaurs.size(), map.all_fence_edges().size(),
		paths, tracks, trees, pos, needs, genome, Game.feedback.size(), Game.events.completed.size()]


func _report_day(day: int) -> void:
	var states := {}
	var comfort := 0.0
	var alive := 0
	var sick := 0
	for d in Game.dinosaurs:
		var s := d.state_name()
		states[s] = states.get(s, 0) + 1
		if not d.dead:
			alive += 1
			comfort += d.comfort
			sick += 1 if d.sick else 0
	var genome: Array[String] = []
	for sp: String in Game.research.genome:
		genome.append("%s:%d" % [sp.substr(0, 4), int(float(Game.research.genome[sp]) * 100.0)])
	var riders := 0
	for v in Game.staff.vehicles:
		riders += v.riders.size()
	print("DAY %d money=%d profit=%d guests=%d/%d rating=%.2f deaths=%d | dinos=%d species=%d comfort=%.2f sick=%d %s | %s broken=%d damaged=%d returned=%d jeeps=%d riding=%d | genome %s exp=%d | goals=%d draws=%d" % [
		day, Game.money, Game.last_profit, Game.visitors.size(), Game.visitors_total, Game.rating, Game.visitor_deaths,
		alive, Game.species_on_show().size(), comfort / maxf(1.0, alive), sick, states,
		Game.events.weather, map.broken.size(), map.damaged.size(), Game.staff.returned, Game.staff.vehicles.size(), riders,
		" ".join(genome), Game.research.completed, Game.events.completed.size(),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	if _args.has("dinos"):
		for d in Game.dinosaurs:
			var home_public := d.home_cell != ParkMap.NO_CELL and map.is_region_public(map.region_of(d.home_cell))
			print("  %s %s loose=%s carried=%s sleep=%.0f home=%s home_public=%s cell=%s hunger=%.2f health=%.2f" % [d.display_name, d.state_name(), d.loose, d.carried, d.sleep_left, d.home_cell, home_public, d.cell(), d.hunger, d.health])
		for v in Game.staff.vehicles:
			print("  jeep %s: %s phase=%s" % [v.kind, v.status, v.phase])
	if _args.has("feedback"):
		var s := Game.feedback_summary()
		print("  parts: ", s["parts"])
		for t: Array in s["thoughts"]:
			print("  %3d%% %s" % [int(float(t[1]) * 100.0), Game.thought_text(t[0])])
