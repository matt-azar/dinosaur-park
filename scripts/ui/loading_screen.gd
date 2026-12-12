extends CanvasLayer
## The loading screen (autoload `Loading`): title, a progress bar that follows
## the stages of main._ready, the stage's name, a trail of footprints and a
## rotating tip. It lives outside the main scene, so it stays up while the
## scene is reloaded (load, new park, exercise: `Loading.reload`).
##
## main._ready reports its stages:
##     if Loading.stage("island"): await Loading.frame()
## `stage` records the time (printed by --loadtime) and returns true when the
## load is *staged*: a frame is drawn between stages so the screen shows and
## moves. Headless runs and --screenshot load in one go, exactly as before
## (--staged forces staging, to test it). While a staged load runs, main is
## switched off (process_mode), Game's clock stands still, sound is quiet,
## 3D drawing and vsync are off; `done` turns it all back on and the screen
## fades once two frames of the park have been drawn under it.
##
## --loadtime        print each stage's time and the first frames' times
## --staged          stage the load even headless or with --screenshot
## --loadscreen[=K]  stop before stage K (default 4) and keep the screen up;
##                   with --screenshot=PATH save it after --frames (default 30)

## key, label for a new park, label for a saved park, share of a new park's
## load, share of a saved park's (from --loadtime on a 256-cell island).
const STAGES: Array[Array] = [
	["textures", "Painting textures", "Painting textures", 18.0, 16.0],
	["island", "Raising the island", "Raising the island", 2.0, 0.5],
	["survey", "Surveying the land", "Unrolling the park map", 5.0, 5.0],
	["systems", "Preparing the park services", "Preparing the park services", 3.0, 3.0],
	["park", "Sowing the forests", "Rebuilding the park", 9.0, 12.0],
	["office", "Furnishing the park office", "Furnishing the park office", 1.5, 1.5],
	["build", "Laying out the park", "Laying out the park", 1.0, 0.5],
	["ground", "Laying the turf", "Laying the turf", 23.0, 24.0],
	["forests", "Planting forests", "Planting forests", 1.5, 1.5],
	["fences", "Putting up fences", "Putting up fences", 1.0, 5.0],
	["gates", "Opening the gates", "Opening the gates", 3.0, 5.0],
]

## Our own tips and facts (nothing quoted from anywhere).
const TIPS: Array[Array] = [
	["Tip", "Guests walk only a few hundred meters in a day. Keep food, drinks and restrooms close to the exhibits."],
	["Tip", "The biggest carnivores break ordinary fence. Give them high-security fence before they hatch."],
	["Tip", "Dinosaurs drink only from water inside their own enclosure. The Dig Pond tool makes some."],
	["Tip", "One species thrills a guest only so far. A second and a third fill the rest."],
	["Tip", "A Bus Depot and a few stops carry guests to the far end of a big island."],
	["Tip", "Long grass and neglected gardens put guests off. A Landscaping Shed looks after both."],
	["Tip", "Litter appears when guests outnumber what the cleaners can sweep. Add a Cleaning Hut before the crowd grows."],
	["Tip", "Press Tab to walk your own park. Say hello to a guest and you make their day."],
	["Tip", "A Guest Services Office finds out what guests think. With two on its staff, the Feedback window shows everything."],
	["Tip", "Service roads get ranger jeeps and maintenance trucks where they are going quickly."],
	["Tip", "Tour track may pass through a fence: a gate lets the trucks in and keeps the animals where they are."],
	["Tip", "Dave, the park manager, spots problems and offers one-click fixes. Press N for his advice, or to ask him a question."],
	["Tip", "Lightning can damage fences in a storm. A Maintenance Workshop sends a truck to mend them."],
	["Tip", "Herbivores without a feeder browse on the trees in their pen."],
	["Tip", "Space pauses the park. 1, 2 and 3 set how fast the day goes by."],
	["Did you know?", "The plates of Stegosaurus were not joined to its skeleton. They grew from the skin."],
	["Did you know?", "Brachiosaurus had front legs longer than its hind legs, so its back sloped up toward the neck."],
	["Did you know?", "The skull of Triceratops was among the largest of any land animal: nearly a third as long as its body."],
	["Did you know?", "Edmontosaurus chewed with hundreds of tightly packed teeth, replaced all through its life."],
	["Did you know?", "Deinonychus means \"terrible claw\", after the curved claw on each second toe."],
	["Did you know?", "The spines along the back of Spinosaurus stood taller than a person."],
	["Did you know?", "Deinosuchus was no dinosaur but a giant relative of the alligators. Its tooth marks are found on dinosaur bones."],
	["Did you know?", "The tail club of Ankylosaurus was solid bone, swung on a tail stiffened like the handle of an axe."],
	["Tip", "A Deinosuchus lies in its pool and lunges at prey on the bank. Give it deep water and a Livestock Feeder."],
	["Did you know?", "Allosaurus lived some 80 million years before Tyrannosaurus. Less time than that separates Tyrannosaurus from us."],
	["Did you know?", "Birds are living dinosaurs: a sparrow is a distant cousin of Deinonychus."],
	["Did you know?", "Fossil trackways show how fast a dinosaur was moving: the longer the stride, the quicker the pace."],
]

const MAIN_SCENE := "res://scenes/main.tscn"
const TIP_SECONDS := 7.0
const FADE_SECONDS := 0.45
const SLICE_MS := 33.0     # a long stage lets a frame through about this often
const BG := Color(0.035, 0.05, 0.045)
const PANEL := Color(0.07, 0.09, 0.085)
const ACCENT := Color(0.98, 0.78, 0.36)   # Hud.ACCENT
const TEXT := Color(0.92, 0.94, 0.92)
const DIM := Color(0.62, 0.67, 0.64)

## True while a staged load runs (the screen is up and the world is being built).
var busy := false
## True when this load draws frames between its stages.
var staged := false
var _view: Control
var _args := {}
var _kind := 0              # 0 new park, 1 saved park
var _stage := -1
var _progress := 0.0        # 0..1, where the bar should be
var _shown := 0.0           # where it is drawn (eased)
var _alpha := 0.0
var _fade := 0              # 0 steady, 1 waiting for the park's first frames, 2 fading out
var _wait_frames := 0
var _drawn := false         # the screen has been on screen for a frame
var _tip := 0
var _tip_t := 0.0
var _clock := 0.0
var _last_ms := 0
var _slice_ms := 0
var _slice_budget := SLICE_MS
var _vsync := -1
var _hold_at := -1
var _painted := false       # a park has been loaded in this run
var _hold_frames := 0
# --loadtime
var _lap := 0
var _laps: Array[Array] = []
var _frames := 0
var _first: Array[float] = []
var _first_t := 0
var _report := false


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_view = Control.new()
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_view.draw.connect(_draw_screen)
	add_child(_view)
	visible = false
	set_process(false)
	# Tips come round in a shuffled order of their own (never the game's random numbers).
	_tip = int(Time.get_unix_time_from_system()) % TIPS.size()


static func _parse(list: PackedStringArray) -> Dictionary:
	var out := {}
	for a in list:
		var s := a.trim_prefix("--")
		var eq := s.find("=")
		out[s.substr(0, eq) if eq >= 0 else s] = s.substr(eq + 1) if eq >= 0 else "1"
	return out


## Whether loads are staged in this run: on screen, yes; headless and for
## screenshots, no (tests count frames from a finished park).
func wants_stages() -> bool:
	var a := _parse(OS.get_cmdline_user_args())
	if a.has("staged") or a.has("loadscreen"):
		return true
	return DisplayServer.get_name() != "headless" and not a.has("screenshot")


## main._ready calls this first. `loading_save`: a saved park is being loaded.
func begin(loading_save: bool) -> void:
	_args = _parse(OS.get_cmdline_user_args())
	_kind = 1 if loading_save else 0
	_stage = -1
	_laps.clear()
	_first.clear()
	_frames = 0
	_report = false
	_lap = Time.get_ticks_usec()
	staged = wants_stages()
	_hold_at = -1
	for a in OS.get_cmdline_user_args():
		if a == "--loadscreen":
			_hold_at = 4
		elif a.begins_with("--loadscreen="):
			_hold_at = int(a.get_slice("=", 1))
	if staged:
		_cover()


## Puts the screen up and quietens the game behind it.
func _cover() -> void:
	if not busy:
		_progress = 0.0
		_shown = 0.0
		_tip = (_tip + 7) % TIPS.size()
		_tip_t = 0.0
		_drawn = false
	busy = true
	_fade = 0
	_alpha = 1.0
	_view.modulate.a = 1.0
	visible = true
	_last_ms = Time.get_ticks_msec()
	_slice_ms = _last_ms
	set_process(true)
	Game.set_process(false)
	Audio.loading = true
	var vp := get_viewport()
	vp.disable_3d = true
	if DisplayServer.get_name() != "headless" and _vsync < 0:
		_vsync = DisplayServer.window_get_vsync_mode()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_view.queue_redraw()


## Starts stage `key` (the one before it is finished). Returns true if the
## caller should let a frame through: `if Loading.stage(k): await Loading.frame()`.
func stage(key: String) -> bool:
	var now := Time.get_ticks_usec()
	if _stage >= 0:
		_laps.append([STAGES[_stage][0], (now - _lap) / 1000.0])
	_lap = now
	for i in STAGES.size():
		if STAGES[i][0] == key:
			_stage = i
	_progress = _share(_stage)
	return staged


## In a long stage: `done_part` (0..1) of it is done. Returns true when it is
## time to let a frame through.
func part(done_part: float) -> bool:
	if not staged:
		return false
	_progress = lerpf(_share(_stage), _share(_stage + 1), clampf(done_part, 0.0, 1.0))
	return Time.get_ticks_msec() - _slice_ms >= _slice_budget


func _share(index: int) -> float:
	var total := 0.0
	var before := 0.0
	for i in STAGES.size():
		var w := float(STAGES[i][3 + _kind])
		if i == 0 and _painted:
			w = 0.0   # the textures are kept from the park before
		total += w
		if i < index:
			before += w
	return before / total


## Lets a frame be drawn (two the first time, so the screen is really up
## before the work starts).
func frame() -> void:
	_view.queue_redraw()
	if _stage == _hold_at:
		await _hold()
	var asked := Time.get_ticks_msec()
	await get_tree().process_frame
	if not _drawn:
		await get_tree().process_frame
		_drawn = true
	_frames += 1
	_slice_ms = Time.get_ticks_msec()
	# A frame must not cost more than about a seventh of the work between
	# frames, however slowly this machine draws one.
	_slice_budget = clampf((_slice_ms - asked) * 6.0, SLICE_MS, 400.0)


## --loadscreen: stay here, to be looked at (or photographed).
func _hold() -> void:
	var want := int(_args.get("frames", "30"))
	while true:
		await get_tree().process_frame
		_hold_frames += 1
		if _args.has("screenshot") and _hold_frames == want:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(String(_args["screenshot"]))
			print("Saved loading screen to ", _args["screenshot"])
			get_tree().quit()


## The park is built: main runs again, and the screen goes once the first
## frames of the park have been drawn under it.
func done() -> void:
	var now := Time.get_ticks_usec()
	if _stage >= 0:
		_laps.append([STAGES[_stage][0], (now - _lap) / 1000.0])
	_report = _args.has("loadtime")
	_painted = true
	_first_t = now
	if not staged:
		if _report:
			set_process(true)
		return
	_progress = _share(STAGES.size() - 1)
	Game.set_process(true)
	Audio.loading = false
	get_viewport().disable_3d = false
	_fade = 1
	_wait_frames = 0


## Covers the park and reloads the scene (a save in Game.pending_load, an
## exercise in Game.pending_exercise, or a new park).
func reload(tree: SceneTree) -> void:
	if not wants_stages():
		_swap.call_deferred(tree)
		return
	if busy and _fade == 0:
		return   # already on its way
	staged = true
	_cover()
	_stage = 0
	_progress = 0.0
	_shown = 0.0
	_start_reload(tree)


func _start_reload(tree: SceneTree) -> void:
	await tree.process_frame
	await tree.process_frame
	_drawn = true
	_swap(tree)


## The park's scene again, or for the first time when coming from the main
## menu (scripts/ui/title.gd).
func _swap(tree: SceneTree) -> void:
	if tree.current_scene != null and tree.current_scene.scene_file_path == MAIN_SCENE:
		tree.reload_current_scene()
	else:
		tree.change_scene_to_file(MAIN_SCENE)


func _process(_delta: float) -> void:
	var ms := Time.get_ticks_msec()
	var dt := minf(0.1, (ms - _last_ms) / 1000.0)
	_last_ms = ms
	if _report and _first_t > 0:
		# The first frames after the load (the first one builds the tree and
		# fence chunks and, on screen, compiles shaders).
		var now := Time.get_ticks_usec()
		_first.append((now - _first_t) / 1000.0)
		_first_t = now
		if _first.size() == 4:
			_print_times()
			_report = false
			if not busy:
				set_process(false)
	if not busy:
		return
	_clock += dt
	_tip_t += dt
	if _tip_t >= TIP_SECONDS:
		_tip_t = 0.0
		_tip = (_tip + 7) % TIPS.size()
	_shown = move_toward(lerpf(_shown, _progress, minf(1.0, dt * 8.0)), _progress, dt * 0.05)
	if _fade == 1:
		# Two frames of the park drawn under the screen (the first is the slow one).
		_wait_frames += 1
		_progress = lerpf(_share(STAGES.size() - 1), 1.0, _wait_frames / 3.0)
		if _wait_frames >= 3:
			_fade = 2
			_shown = 1.0
			if _vsync >= 0:
				DisplayServer.window_set_vsync_mode(_vsync)
				_vsync = -1
	elif _fade == 2:
		_alpha -= dt / FADE_SECONDS
		if _alpha <= 0.0:
			busy = false
			visible = false
			_fade = 0
			if not _report:
				set_process(false)
			return
	_view.modulate.a = clampf(_alpha, 0.0, 1.0)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE if _fade == 2 else Control.MOUSE_FILTER_STOP
	_view.queue_redraw()


func _print_times() -> void:
	var parts: Array[String] = []
	var total := 0.0
	for lap in _laps:
		parts.append("%s %d" % [lap[0], roundi(float(lap[1]))])
		total += float(lap[1])
	# The first entry is what was left of the frame the load ended in (nothing).
	print("LOADTIME %s park, %d cells, %s: %s; total %d ms; first frames %d, %d, %d ms; in all %d ms" % [
		"saved" if _kind == 1 else "new", Game.map_cells, ("staged (%d frames)" % _frames) if staged else "in one go",
		", ".join(parts), roundi(total), roundi(_first[1]), roundi(_first[2]), roundi(_first[3]),
		roundi(total + _first[0] + _first[1])])


# --- Drawing -----------------------------------------------------------------

func _draw_screen() -> void:
	var v := _view
	var size := v.size
	var u := minf(size.x / 1600.0, size.y / 900.0)   # everything scales with the window
	var font := ThemeDB.fallback_font
	v.draw_rect(Rect2(Vector2.ZERO, size), BG)
	# A soft band of light behind the title.
	for i in 6:
		var h := size.y * (0.5 - i * 0.07)
		v.draw_rect(Rect2(0, size.y * 0.36 - h * 0.5, size.x, h), Color(0.3, 0.42, 0.36, 0.022))
	var cx := size.x * 0.5
	# Title.
	var title := "DINOSAUR PARK"
	var ts := roundi(76 * u)
	var spacing := 14.0 * u
	var tw := 0.0
	for i in title.length():
		tw += font.get_string_size(title[i], HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x + spacing
	tw -= spacing
	var x := cx - tw * 0.5
	var ty := size.y * 0.33
	for i in title.length():
		var ch := title[i]
		v.draw_string(font, Vector2(x + 3 * u, ty + 4 * u), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, Color(0, 0, 0, 0.5))
		v.draw_string(font, Vector2(x, ty), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, ACCENT)
		x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x + spacing
	var rule_w := tw * 0.5
	v.draw_rect(Rect2(cx - rule_w * 0.5, ty + 22 * u, rule_w, maxf(1.0, 2 * u)), Color(ACCENT, 0.45))
	# Footprints walking across.
	_draw_trail(Vector2(cx, size.y * 0.53), minf(size.x * 0.56, 900 * u), u)
	# Progress bar.
	var bar_w := minf(size.x * 0.56, 900 * u)
	var bar_h := 12.0 * u
	var bar := Rect2(cx - bar_w * 0.5, size.y * 0.655, bar_w, bar_h)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.08)
	track.set_corner_radius_all(roundi(bar_h * 0.5))
	v.draw_style_box(track, bar)
	var fill_w := maxf(bar_h, bar_w * clampf(_shown, 0.0, 1.0))
	var fill := StyleBoxFlat.new()
	fill.bg_color = ACCENT
	fill.set_corner_radius_all(roundi(bar_h * 0.5))
	v.draw_style_box(fill, Rect2(bar.position, Vector2(fill_w, bar_h)))
	var ls := roundi(19 * u)
	var label := String(STAGES[clampi(_stage, 0, STAGES.size() - 1)][1 + _kind])
	var dots := ".".repeat(1 + int(_clock * 2.5) % 3)
	v.draw_string(font, bar.position + Vector2(2 * u, bar_h + 30 * u), label + dots, HORIZONTAL_ALIGNMENT_LEFT, -1, ls, TEXT)
	v.draw_string(font, bar.position + Vector2(0, bar_h + 30 * u), "%d%%" % roundi(_shown * 100.0), HORIZONTAL_ALIGNMENT_RIGHT, bar_w, ls, DIM)
	# Tip panel.
	var tip: Array = TIPS[_tip]
	var pw := minf(size.x * 0.62, 1000 * u)
	var ph := 104.0 * u
	var panel_rect := Rect2(cx - pw * 0.5, size.y * 0.8, pw, ph)
	var box := StyleBoxFlat.new()
	box.bg_color = PANEL
	box.set_corner_radius_all(roundi(10 * u))
	box.border_color = Color(1, 1, 1, 0.07)
	box.set_border_width_all(1)
	v.draw_style_box(box, panel_rect)
	v.draw_rect(Rect2(panel_rect.position + Vector2(0, 14 * u), Vector2(maxf(2.0, 3 * u), ph - 28 * u)), ACCENT)
	var a := clampf(minf(_tip_t / 0.4, (TIP_SECONDS - _tip_t) / 0.4), 0.0, 1.0)
	v.draw_string(font, panel_rect.position + Vector2(24 * u, 32 * u), String(tip[0]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(14 * u), Color(ACCENT, a))
	v.draw_multiline_string(font, panel_rect.position + Vector2(24 * u, 60 * u), Keys.relabel(String(tip[1]), "park"), HORIZONTAL_ALIGNMENT_LEFT, pw - 48 * u, roundi(18 * u), 2, Color(TEXT, a))


## A three-toed trackway: prints appear one by one, left and right, and fade
## behind the walker.
func _draw_trail(center: Vector2, width: float, u: float) -> void:
	var count := 11
	var step := 0.42
	var head := _clock / step
	var cycle := float(count + 4)
	for i in count:
		var age := fposmod(head - i, cycle) * step
		if age > cycle * step * 0.72:
			continue
		var a := clampf(age / 0.18, 0.0, 1.0) * clampf(1.0 - (age - 1.6) / 2.2, 0.0, 1.0)
		if a <= 0.0:
			continue
		var side := -1.0 if i % 2 == 0 else 1.0
		var at := center + Vector2((float(i) / (count - 1) - 0.5) * width, side * 20.0 * u + sin(i * 0.9) * 4.0 * u)
		_draw_print(at, PI * 0.5 + side * 0.14, 1.75 * u, BG.lerp(ACCENT, 0.6 * a))


## One footprint, toes toward -Y before turning.
func _draw_print(at: Vector2, turn: float, s: float, col: Color) -> void:
	var v := _view
	for t: float in [-0.62, 0.0, 0.62]:
		v.draw_set_transform(at, turn + t, Vector2(s, s))
		var long := 27.0 if t == 0.0 else 21.0
		v.draw_colored_polygon(PackedVector2Array([
			Vector2(-2.3, -3), Vector2(-3.1, -long * 0.5), Vector2(-1.6, -long + 5), Vector2(0, -long),
			Vector2(1.6, -long + 5), Vector2(3.1, -long * 0.5), Vector2(2.3, -3)]), col)
	v.draw_set_transform(at, turn, Vector2(s, s))
	v.draw_circle(Vector2(0, -1.5), 4.6, col)
	v.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
