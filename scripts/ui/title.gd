class_name Title
extends Node3D
## The main menu, shown when the game starts (scenes/title.tscn): continue the
## newest save, start a new park, load one, pick an exercise, change the
## settings, quit. Behind it one dinosaur stands on a dark stage.
##
## scenes/main.tscn is still the project's main scene: main._ready hands over
## to this one when `wanted` says so (on screen, started without game flags),
## so tests and flagged runs go straight to a park as they always did. A choice
## here sets `entered` and builds the park through Loading.reload; the Esc
## menu's "Quit to main menu" comes back with `open`.
##   --title             show the main menu whatever the other flags
##   --title --titletest (headless) menu, new park, back to the menu; prints TITLETEST PASS
##   --title --asweb --titletest   the same with the browser version's limits (Edition)
##   --title --screenshot=PATH [--frames=N] [--titlepanel=new|load|exercises|missions|settings|credits|dev|controls]

const SCENE := "res://scenes/title.tscn"
const BG := Color(0.035, 0.05, 0.045)       # the loading screen's background
const ACCENT := Color(0.98, 0.78, 0.36)
const FOREST := Color("#285638")
const FOREST_HOVER := Color("#356947")
const DIM := Color(0.62, 0.67, 0.64)
## Flags that do not ask for a particular park, so the menu still comes first.
const NEUTRAL_FLAGS: Array[String] = ["mute", "title", "titletest", "titlepanel", "asweb"]

## The player has chosen something here in this run: main builds a park.
static var entered := false
static var _visits := 0
## A panel to open when the title comes up ("exercises"), set by `open`.
static var panel := ""

var _menu: Menu
var _ui: CanvasLayer
var _root: Control
var _model: DinoModel
var _camera: Camera3D
var _focus := Vector3.ZERO
var _reach := 10.0
var _clock := 0.0
var _frames := 0
var _args := {}
var _continue: Dictionary = {}
var _new_row: Control
var _buttons: VBoxContainer
## Turning the animal with the mouse (Matt, 2026-12-12): left-drag on the
## stage turns it, it keeps a little spin after letting go and slows to rest.
const TURN_PER_PIXEL := 0.008
const TURN_FRICTION := 3.0
var _dragging := false
var _spin := 0.0
var _moved_at := 0


## Whether a run started with these flags (main's `_args`) begins at the main menu.
static func wanted(args: Dictionary) -> bool:
	if entered:
		return false
	if args.has("title"):
		return true
	if DisplayServer.get_name() == "headless":
		return false
	for k: String in args:
		if not k in NEUTRAL_FLAGS:
			return false
	return true


## Leaves the park for the main menu.
static func open(tree: SceneTree, show := "") -> void:
	panel = show
	entered = false
	Game.pending_load = {}
	Game.pending_exercise = ""
	Game.pending_mission = ""
	Game.select(null)
	tree.change_scene_to_file.call_deferred(SCENE)


func _ready() -> void:
	_visits += 1
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var eq := s.find("=")
		_args[s.substr(0, eq) if eq >= 0 else s] = s.substr(eq + 1) if eq >= 0 else "1"
	# No park is running: the clock stands still and the park's sounds stop
	# (the music plays on). Loading turns both back on when a park is built.
	Game.set_process(false)
	Game.speed = 0.0
	Audio.loading = true
	Audio.menu = true
	get_viewport().disable_3d = false
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(Settings.msaa, 0, 2)]
	_build_stage()
	_build_ui()
	if _args.has("titletest"):
		_test.call_deferred()
	if _args.has("inputbot") and _visits == 1:
		var bot := InputBot.new()
		bot.setup(String(_args["inputbot"]))
		add_child(bot)


# --- The stage ---------------------------------------------------------------

func _build_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.BLACK
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = BG
	env.fog_sun_scatter = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# The creature shader adds its own ambient light from these (main sets them
	# again every frame once a park is up).
	RenderingServer.global_shader_parameter_set("amb_sky", Vector3(0.05, 0.075, 0.09))
	RenderingServer.global_shader_parameter_set("amb_ground", Vector3(0.03, 0.028, 0.02))
	RenderingServer.global_shader_parameter_set("fill_dir", Vector3(0.7, 0.1, -0.7).normalized() * 0.5)
	RenderingServer.global_shader_parameter_set("cloud_shadow", 0.0)
	RenderingServer.global_shader_parameter_set("surface_detail", float(Settings.detail))

	# A different animal each time (never the game's random numbers for the choice).
	var species: Array = Game.SPECIES.keys()
	var pick := String(_args.get("only", species[(int(Time.get_unix_time_from_system()) / 7 + _visits) % species.size()]))
	if not Game.SPECIES.has(pick):
		pick = String(species[0])
	var data: Dictionary = Game.SPECIES[pick]
	_model = DinoModel.new()
	add_child(_model)
	_model.build(pick, data, 0)
	_model.set_size(float(data["scale"]))
	_model.rotation.y = -1.05
	# Frame it by its size.
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		var b := mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var s := float(data["scale"])
	var height := maxf(1.0, box.size.y * s)
	var length := maxf(height, box.size.z * s)
	_reach = maxf(height * 1.15, length * 0.7)
	_focus = Vector3(0, height * 0.5, 0)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(_reach * 40.0, _reach * 40.0)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.2, 0.24, 0.2)
	gm.roughness = 1.0
	gm.metallic_specular = 0.0
	ground.material_override = gm
	add_child(ground)
	env.fog_density = 1.7 / _reach / 4.0

	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.86, 0.66)
	key.light_energy = 1.5
	key.rotation = Vector3(-0.75, -1.0, 0)
	key.shadow_enabled = Settings.shadows > 0
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = _reach * 4.0
	key.shadow_blur = 1.5
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.5, 0.75, 0.9)
	rim.light_energy = 0.7
	rim.rotation = Vector3(-0.3, 2.4, 0)
	add_child(rim)

	_camera = Camera3D.new()
	_camera.fov = 38.0
	_camera.near = 0.2
	_camera.far = _reach * 30.0
	add_child(_camera)
	_place_camera()


## The camera drifts a little round the animal, which stands right of center.
func _place_camera() -> void:
	var yaw := 0.12 * sin(_clock * 0.16)
	var pitch := 0.07
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var aspect := get_viewport().get_visible_rect().size.aspect()
	# Narrow windows: further back, and less to one side.
	var dist := _reach * 2.1 * maxf(1.0, 1.6 / maxf(0.5, aspect))
	var aim := _focus - right * _reach * 0.55 * clampf(aspect / 1.78, 0.4, 1.2)
	_camera.position = aim + dir * dist
	_camera.look_at(aim, Vector3.UP)


func _process(delta: float) -> void:
	_clock += delta
	_frames += 1
	if _model != null:
		if not _dragging and absf(_spin) > 0.001:
			_model.rotation.y += _spin * delta
			_spin *= exp(-TURN_FRICTION * delta)
		_model.animate(delta, 0.0, false, 0.45 * sin(_clock * 0.37) + 0.3, false)
		_place_camera()
	if _args.has("screenshot") and not _args.has("titletest") and _frames == int(_args.get("frames", "30")):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(String(_args["screenshot"]))
		print("Saved main menu to ", _args["screenshot"])
		get_tree().quit()


# --- The menu ----------------------------------------------------------------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 2
	add_child(_ui)
	_root = Control.new()
	_root.theme = Hud.make_theme()
	# PlateAction shares its pressed box with ordinary buttons. Keep that
	# deep teal and tint only the two resting and hover boxes on this title.
	for state: String in ["normal", "hover"]:
		var box := _root.theme.get_stylebox(state, "PlateAction").duplicate() as StyleBoxFlat
		box.bg_color = FOREST if state == "normal" else FOREST_HOVER
		box.border_color = FOREST_HOVER if state == "normal" else Palette.OCHRE_LIGHT
		_root.theme.set_stylebox(state, "PlateAction", box)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_root)
	get_viewport().size_changed.connect(_fit)

	# Darker toward the left, where the words are.
	var shade := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(BG, 0.86))
	grad.set_color(1, Color(BG, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 64
	gt.height = 4
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	shade.anchor_right = 0.6
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.position.x = 110
	_root.add_child(col)

	var spaced := FontVariation.new()
	spaced.base_font = ThemeDB.fallback_font
	spaced.spacing_glyph = 10
	var t := Label.new()
	t.text = "DINOSAUR\nPARK"
	t.add_theme_font_override("font", spaced)
	t.add_theme_font_size_override("font_size", 84)
	t.add_theme_color_override("font_color", ACCENT)
	t.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	t.add_theme_constant_override("shadow_offset_x", 3)
	t.add_theme_constant_override("shadow_offset_y", 4)
	t.add_theme_constant_override("line_spacing", -22)
	col.add_child(t)
	var rule := ColorRect.new()
	rule.color = Color(ACCENT, 0.45)
	rule.custom_minimum_size = Vector2(250, 2)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(rule)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 22)
	col.add_child(gap)

	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 8)
	_buttons.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(_buttons)
	_continue = SaveSystem.latest()
	if not _continue.is_empty():
		var b := _entry("Continue", _on_continue)
		b.name = "Continue"
		_describe(b, "%s\n%s" % [SaveSystem.name_of(String(_continue["slot"])), _continue["data"].get("summary", "")])
	_entry("New park", _toggle_new).name = "New"
	_new_row = _make_new_row()
	_buttons.add_child(_new_row)
	_new_row.visible = false
	if SaveSystem.showcase_summary() != "":
		var sb := _entry(SHOWCASE_LABEL, _on_showcase)
		sb.name = "Showcase"
		_describe(sb, SHOWCASE_ABOUT)
	# Always open: the list is also where a save file is imported.
	_entry("Load park", func() -> void: _menu.open(0))
	_entry("Exercises", func() -> void: _menu.open(1))
	_entry("Missions", func() -> void: _menu.open(2))
	_entry("Settings", func() -> void: _menu.open(3))
	_entry("Credits", func() -> void: _menu.open_named("Credits"))
	if not OS.has_feature("web"):  # a browser tab cannot be quit from inside
		_entry("Quit", func() -> void: get_tree().quit())

	var foot := Label.new()
	foot.add_theme_font_size_override("font_size", 14)
	foot.add_theme_color_override("font_color", Color(DIM, 0.8))
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.position = Vector2(110, -34)
	_root.add_child(foot)

	_menu = Menu.new()
	_menu.title_mode = true
	add_child(_menu)
	_fit()
	var want := String(_args.get("titlepanel", panel))
	panel = ""
	match want:
		"new": _toggle_new()
		"load": _menu.open.call_deferred(0)
		"exercises": _menu.open.call_deferred(1)
		"missions": _menu.open.call_deferred(2)
		"settings": _menu.open.call_deferred(3)
		"credits": _menu.open_named.call_deferred("Credits")
		"dev": _menu.open_named.call_deferred("Developer")
		"controls":
			_menu.open_named.call_deferred("Controls")
			_menu.show_controls.call_deferred(int(_args.get("controlspage", "0")))


## Everything is laid out for a 900-pixel-high window and scaled to this one.
func _fit() -> void:
	var size := Vector2(get_viewport().get_visible_rect().size)
	var s := clampf(minf(size.y / 900.0, size.x / 1300.0), 0.5, 3.0)
	_ui.scale = Vector2(s, s)
	_root.position = Vector2.ZERO
	_root.size = size / s


func _entry(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = "PlateAction"
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(320, 46)
	b.add_theme_font_size_override("font_size", 21)
	b.pressed.connect(cb)
	_buttons.add_child(b)
	return b


## A short dim line inside a button's own box, right of its name (Matt,
## 2026-12-13: not on a line of its own under the button). At most two lines,
## right-aligned, and the button is made wide enough for both.
func _describe(b: Button, text: String) -> void:
	var about := Label.new()
	about.name = "About"
	about.text = text
	about.add_theme_font_size_override("font_size", ABOUT_SIZE)
	about.add_theme_color_override("font_color", Palette.CREAM_PLASTER)
	about.add_theme_constant_override("line_spacing", -2)
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	about.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.max_lines_visible = 2
	about.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	about.mouse_filter = Control.MOUSE_FILTER_IGNORE
	about.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	about.offset_left = -ABOUT_WIDTH - ABOUT_MARGIN
	about.offset_right = -ABOUT_MARGIN
	b.add_child(about)
	var font := b.get_theme_font("font")
	var name_w := font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x
	var left := b.get_theme_stylebox("normal").get_margin(SIDE_LEFT)
	b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, ceilf(left + name_w + 24.0 + ABOUT_WIDTH + ABOUT_MARGIN))


func _make_new_row() -> Control:
	var panel := PanelContainer.new()
	# The choices on the left, the island they make on the right.
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size = Vector2(215, 0)
	box.add_child(row)
	var l := Label.new()
	l.text = "Island"
	l.visible = false
	row.add_child(l)
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in Game.MAP_SIZES.size():
		ob.add_item(Edition.size_name(i))
		# The browser version (Matt, 2026-12-13): Large and Huge are listed,
		# say they are the desktop version's, and cannot be picked.
		if not Edition.cells_ok(Game.MAP_SIZES[i]):
			ob.set_item_disabled(i, true)
			ob.set_item_tooltip(i, Edition.size_problem(Game.MAP_SIZES[i]))
	if Edition.web():
		ob.fit_to_longest_item = false   # the panel keeps its width, the list shows the names whole
	# The choice kept in the settings, or the largest this version makes.
	ob.selected = Edition.new_park_size()
	ob.item_selected.connect(func(i: int) -> void:
		Settings.set_value("map_size", i)
		_show_island())
	row.add_child(ob)
	_size_pick = ob
	# A normal park, or a nature reserve (Game.reserve): no park at all, the
	# island left to the animals.
	var kind := OptionButton.new()
	kind.name = "Kind"
	kind.focus_mode = Control.FOCUS_NONE
	kind.add_item("Park")
	kind.add_item("Nature reserve")
	kind.selected = 0
	kind.tooltip_text = "Park: build and run a dinosaur park.\nNature reserve: no park, no guests and no money. Release dinosaurs and watch them form herds, hunt, fight, breed and die."
	kind.item_selected.connect(func(i: int) -> void: _reserve = i == 1)
	row.add_child(kind)
	var go := Button.new()
	go.text = "Start"
	go.name = "Start"
	go.focus_mode = Control.FOCUS_NONE
	go.pressed.connect(_on_new)
	# The island (Matt, 2026-12-11: browse seeds and pick one): a picture of the
	# island the seed makes, the seed itself to type in or share, and buttons
	# to step through seeds or roll a new one.
	var seeds := HBoxContainer.new()
	seeds.add_theme_constant_override("separation", 6)
	row.add_child(seeds)
	var sl := Label.new()
	sl.text = "Seed"
	seeds.add_child(sl)
	_seed_box = LineEdit.new()
	_seed_box.name = "Seed"
	_seed_box.custom_minimum_size = Vector2(110, 0)
	_seed_box.max_length = 9
	_seed_box.tooltip_text = "The number the island is made from. The same seed and size always make the same island, so a seed can be shared."
	_seed_box.text_submitted.connect(func(_t: String) -> void: _take_seed_text())
	_seed_box.focus_exited.connect(_take_seed_text)
	_seed_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seeds.add_child(_seed_box)
	var steps := HBoxContainer.new()
	steps.add_theme_constant_override("separation", 6)
	row.add_child(steps)
	for spec: Array in [["Previous", -1], ["Next", 1]]:
		var b := Button.new()
		b.text = spec[0]
		b.name = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		var step: int = spec[1]
		b.pressed.connect(func() -> void: _set_seed(_seed + step))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		steps.add_child(b)
	var rnd := Button.new()
	rnd.text = "Random"
	rnd.name = "Random"
	rnd.focus_mode = Control.FOCUS_NONE
	rnd.pressed.connect(func() -> void: _set_seed(_random_seed()))
	rnd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steps.add_child(rnd)
	row.add_child(go)
	_preview = IslandPreview.new()
	_preview.name = "Preview"
	_preview.custom_minimum_size = Vector2(196, 196)
	_preview.tooltip_text = "The island seen from above. North is up and the red mark is the landing, where a park begins."
	box.add_child(_preview)
	_set_seed(_random_seed())
	return panel


const SEED_MOST := 999999999
const TEST_SEED := 4242
var _seed := 7
var _seed_box: LineEdit
var _preview: IslandPreview
var _size_pick: OptionButton


func _random_seed() -> int:
	return randi_range(1, 999999)


func _set_seed(s: int) -> void:
	_seed = clampi(s, 0, SEED_MOST)
	if _seed_box != null:
		_seed_box.text = str(_seed)
	_show_island()


func _take_seed_text() -> void:
	var t := _seed_box.text.strip_edges()
	if t.is_valid_int():
		if int(t) != _seed:
			_set_seed(int(t))
	else:
		_seed_box.text = str(_seed)


func _show_island() -> void:
	if _preview != null and _new_row != null and _new_row.visible:
		_preview.show_seed(_seed, Edition.new_park_cells())


func _toggle_new() -> void:
	_new_row.visible = not _new_row.visible
	_show_island()


func _on_continue() -> void:
	# The newest save as it is now: the one shown may have been deleted, or
	# another imported, since the menu was made.
	var now := SaveSystem.latest()
	if now.is_empty():
		return
	Game.pending_load = now["data"]
	start(get_tree())


var _reserve := false


const SHOWCASE_LABEL := "Showcase park"
const SHOWCASE_ABOUT := "A good place to start if you're trying the game for the first time."  # Matt, 2026-12-13
const ABOUT_SIZE := 14
const ABOUT_WIDTH := 250.0
const ABOUT_MARGIN := 14.0


## The park that comes with the game. It is read, never written: saving in it
## makes a save of the player's own.
func _on_showcase() -> void:
	var data := SaveSystem.read_showcase()
	if data.is_empty():
		return
	Game.pending_load = data
	Game.pending_exercise = ""
	start(get_tree())


func _on_new() -> void:
	Game.pending_load = {}
	Game.pending_exercise = ""
	Game.pending_reserve = _reserve
	if _seed_box != null:
		_take_seed_text()
	Game.pending_seed = _seed
	start(get_tree())


## Builds the park chosen (Game.pending_load, Game.pending_exercise, or a new one).
static func start(tree: SceneTree) -> void:
	entered = true
	if not Loading.wants_stages():
		# Nothing will call Loading.done's staged half: wake these here.
		Game.set_process(true)
		Audio.loading = false
	Game.speed = 1.0
	Loading.reload(tree)


## A press that no button or panel took starts a turn. Motion and release are
## read in `_input`, so the turn goes on over the menu and always ends.
func _input(event: InputEvent) -> void:
	if not _dragging:
		return
	if event is InputEventMouseMotion:
		var dx := (event as InputEventMouseMotion).relative.x
		_model.rotation.y += dx * TURN_PER_PIXEL
		var dt := maxf(get_process_delta_time(), 0.001)
		_spin = lerpf(_spin, clampf(dx * TURN_PER_PIXEL / dt, -12.0, 12.0), 0.5)
		_moved_at = Time.get_ticks_msec()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_dragging = false
		# Held still before letting go: no spin.
		if Time.get_ticks_msec() - _moved_at > 120:
			_spin = 0.0
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _exit_tree() -> void:
	if _dragging:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and _model != null:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_dragging = true
			_spin = 0.0
			Input.set_default_cursor_shape(Input.CURSOR_DRAG)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE and _new_row.visible:
		_new_row.visible = false
		get_viewport().set_input_as_handled()


# --- --titletest -------------------------------------------------------------

## Its checks of the browser version's limits, loaded only by the test.
const EDITION_TEST := "res://scripts/edition_test.gd"

## First visit: the menu is whole, then "New park". main comes back here
## (main._process, frame 5 of the new park) and the second visit passes.
func _test() -> void:
	if _visits >= 2:
		var ok := not entered and not Game.is_processing() and _model != null
		if Game.island_seed != TEST_SEED:
			print("TITLETEST FAIL: the island seed typed in was not used (%d)" % Game.island_seed)
			get_tree().quit()
			return
		var size_wrong: String = load(EDITION_TEST).after_park()
		if size_wrong != "":
			print("TITLETEST FAIL: %s" % size_wrong)
			get_tree().quit()
			return
		print("TITLETEST %s" % ("PASS" if ok else "FAIL: back at the menu in the wrong state"))
		get_tree().quit()
		return
	var names: Array[String] = []
	for c in _buttons.get_children():
		if c is Button:
			names.append((c as Button).text)
	var want: Array[String] = ["New park", "Load park", "Exercises", "Missions", "Settings", "Credits"]
	if not OS.has_feature("web"):
		want.append("Quit")
	if SaveSystem.showcase_summary() != "":
		want.insert(1, SHOWCASE_LABEL)
		if SaveSystem.read_showcase().is_empty():
			print("TITLETEST FAIL: the showcase park does not load")
			get_tree().quit()
			return
	if not _continue.is_empty():
		want.push_front("Continue")
	if names != want or _model == null or not _menu.title_mode:
		print("TITLETEST FAIL: menu entries ", names)
		get_tree().quit()
		return
	for tab in 3:
		_menu.open(tab)
		_menu.close()
	# The browser version's limits with --asweb, and none without (Edition).
	var edition_wrong: String = load(EDITION_TEST).on_title(self)
	if edition_wrong != "":
		print("TITLETEST FAIL: %s" % edition_wrong)
		get_tree().quit()
		return
	print("TITLETEST %s ok" % ("browser limits" if Edition.web() else "desktop sizes, exercises and voices"))
	# Dragging on the stage turns the animal and leaves it spinning a little.
	var size := get_viewport().get_visible_rect().size
	var at := Vector2(size.x * 0.85, size.y * 0.5)
	var before := _model.rotation.y
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	get_viewport().push_input(press)
	var move := InputEventMouseMotion.new()
	move.position = at + Vector2(40, 0)
	move.relative = Vector2(40, 0)
	get_viewport().push_input(move)
	var free := press.duplicate() as InputEventMouseButton
	free.pressed = false
	free.position = move.position
	get_viewport().push_input(free)
	if _dragging or absf(_model.rotation.y - before - 40 * TURN_PER_PIXEL) > 0.001 or _spin <= 0.0:
		print("TITLETEST FAIL: dragging the animal (turned %.3f, spin %.2f)" % [_model.rotation.y - before, _spin])
		get_tree().quit()
		return
	_spin = 0.0
	# The seed box: typed in, stepped, and the park made from it.
	_toggle_new()
	_seed_box.text = str(TEST_SEED + 1)
	_take_seed_text()
	_set_seed(_seed - 1)
	if _seed != TEST_SEED or _seed_box.text != str(TEST_SEED) or _preview == null:
		print("TITLETEST FAIL: the seed box")
		get_tree().quit()
		return
	print("TITLETEST menu ok (%s), starting a new park from seed %d" % [", ".join(names), _seed])
	_on_new()
