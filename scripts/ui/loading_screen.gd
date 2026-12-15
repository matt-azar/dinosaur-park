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
##
## Work off the main thread (staged loads only, see "Work off the main thread"
## below and docs/perf/render-thread.md): while the screen is up, worker
## threads paint the textures, raise and erode a new island, and read the
## models and textures the park is about to ask for. The first `frame` of
## the load waits, with the screen moving, until the textures and the files
## are in, so main finds the work done instead of doing it in long steps with
## the window frozen.
##
## --loadtime        print each stage's time, the first frames' times, every
##                   frame of a staged load that took over 100 ms, and what
##                   the workers did (LOADTIME, LOADFRAMES, LOADWORK)
## --nothreads       a staged load with no workers (everything on the main
##                   thread, as before), to compare
## --loadtest        with --staged on a plain new park: checks the workers of
##                   the load (LOADTEST PASS) and quits
## --loadclose       with --staged: closes the window while the workers are
##                   at it. They must stop and the game quit (LOADCLOSE PASS)
## --staged          stage the load even headless or with --screenshot
## --loadscreen[=K]  stop before stage K (default 4) and keep the screen up;
##                   with --screenshot=PATH save it after --frames (default 30)

## key, label for a new park, label for a saved park, share of a new park's
## load, share of a saved park's (from --loadtime on screen, on a 256-cell
## island and on the showcase park; the first stage is also where the load
## waits for its workers, see "Work off the main thread").
const STAGES: Array[Array] = [
	["textures", "Painting textures", "Painting textures", 28.0, 22.0],
	["island", "Raising the island", "Raising the island", 5.0, 0.4],
	["survey", "Surveying the land", "Unrolling the park map", 9.0, 4.5],
	["systems", "Preparing the park services", "Preparing the park services", 2.0, 1.8],
	["park", "Sowing the forests", "Rebuilding the park", 12.0, 11.5],
	["office", "Furnishing the park office", "Furnishing the park office", 4.0, 2.2],
	["build", "Laying out the park", "Laying out the park", 1.5, 3.0],
	["ground", "Laying the turf", "Laying the turf", 33.0, 18.0],
	["forests", "Planting forests", "Planting forests", 2.4, 1.2],
	["fences", "Putting up fences", "Putting up fences", 2.0, 34.6],
	["gates", "Opening the gates", "Opening the gates", 1.4, 0.5],
]

## Our own tips and facts (nothing quoted from anywhere).
const TIPS: Array[Array] = [
	["Tip", "Guests walk only a few hundred meters in a day. Keep food, drinks and restrooms close to the exhibits."],
	["Tip", "The biggest carnivores break ordinary fence. Give them high-security fence before they hatch."],
	["Tip", "Dinosaurs drink only from water inside their own enclosure. The Dig Pond tool makes some."],
	["Tip", "One species thrills a guest only so far. A second and a third fill the rest."],
	["Tip", "A Bus Depot and a few stops carry guests and staff to the far end of a big island. Buses never cross a fence."],
	["Tip", "Long grass and neglected gardens put guests off. A Landscaping Shed looks after both."],
	["Tip", "Litter appears when guests outnumber what the cleaners can sweep. Add a Cleaning Hut before the crowd grows."],
	["Tip", "Press Tab to walk your own park. Say hello to the guests: it makes their day."],
	["Tip", "Every key can be changed. Open the menu (Esc), then Controls, and click a key."],
	["Tip", "Water is no escape on foot. Deinosuchus and Spinosaurus swim after you, and other carnivores wait on the bank."],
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
const GAP_MS := 75.0       # and frames come no further apart than this, drawing included
const WAIT_USEC := 1500    # the main thread's rest in a frame spent waiting for the workers (vsync is off)
const MAX_READERS := 6     # threads reading models and textures ahead
const SLOW_MS := 100.0     # a frame longer than this is a window that stood still (--loadtime counts them)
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
# Work off the main thread (see `Work`).
var _work: Work
var _furniture: Array[String] = []
var _park_rooms := false
var room_layouts: Dictionary[Array, PackedScene] = {}
var _reader_count := 0             # threads reading resources in this load
var _island_task := -1
var _closing := false              # the window was closed while the workers ran
var _island_key := Vector2i(-1, -1)   # (cells, seed) of the island being raised
var _held_ms := 0.0                # time the load spent waiting for the workers
var _test_island: Array = []       # --loadtest: [cells, seed, heights] as the worker raised them
var _ahead := false                # `reload` set the work up (and began the island) before the scene was swapped
var _ahead_save := false           # ... for a saved park
# Every frame of a staged load, for --loadtime: [milliseconds, stage index].
var _gaps: Array[Array] = []
var _gap_t := 0
var _gap_stage := 0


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
	SaveSystem.forget_latest()
	# What the workers will do: as `reload` set it up for this park, if it did
	# (the island it began carries on). They start at the first `frame`.
	if not _ahead or _ahead_save != loading_save:
		_work_begin(loading_save)
	_ahead = false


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
	_gaps.clear()
	_gap_t = 0
	set_process(true)
	Game.set_process(false)
	Sim.hold("loading")   # no simulation tick under the screen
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
## time to let a frame through. `now`: whatever the time since the last one,
## for use just before a step that is long and cannot be cut (the menu).
func part(done_part: float, now := false) -> bool:
	if not staged:
		return false
	_progress = lerpf(_share(_stage), _share(_stage + 1), clampf(done_part, 0.0, 1.0))
	return now or Time.get_ticks_msec() - _slice_ms >= _slice_budget


func _share(index: int) -> float:
	var total := 0.0
	var before := 0.0
	for i in STAGES.size():
		var w := float(STAGES[i][3 + _kind])
		if i == 0 and _painted:
			w *= 0.15   # the textures are kept from the park before, and most of its files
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
	var drawn := Time.get_ticks_msec()
	if _work != null and not _work.begun:
		await _work_run()
	_slice_ms = Time.get_ticks_msec()
	# A frame should not cost more than about a seventh of the work between
	# frames, but frames must not come further apart than GAP_MS either: the
	# plan's bar is no frame over 100 ms while a park starts. Where a frame
	# takes long to draw (software rendering) the second rule wins and the
	# load is a little longer for it.
	var cost := float(drawn - asked)
	_slice_budget = clampf(cost * 6.0, SLICE_MS, maxf(SLICE_MS, GAP_MS - cost))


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
			while _work != null and _work.busy():
				await _wait_frame()   # (never quit under a worker: see `_work_run`)
			get_tree().quit()


## The park is built: main runs again, and the screen goes once the first
## frames of the park have been drawn under it.
func done() -> void:
	var now := Time.get_ticks_usec()
	if _stage >= 0:
		_laps.append([STAGES[_stage][0], (now - _lap) / 1000.0])
	_report = _args.has("loadtime") or _args.has("loadtest")
	_painted = true
	_first_t = now
	if not staged:
		if _report:
			set_process(true)
		return
	_progress = _share(STAGES.size() - 1)
	Game.set_process(true)
	Sim.release("loading")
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
	# A new island is begun now, while the old scene is taken down. (The
	# painters and the readers wait for the first `frame`: see `_work_run`.)
	_args = _parse(OS.get_cmdline_user_args())
	_ahead_save = not Game.pending_load.is_empty()
	_work_begin(_ahead_save)
	_ahead = true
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
	if busy:
		var usec := Time.get_ticks_usec()
		if _gap_t > 0:
			_gaps.append([(usec - _gap_t) / 1000.0, _gap_stage])   # the stage the frame's work began in
		_gap_t = usec
		_gap_stage = maxi(0, _stage) if _fade == 0 else STAGES.size()
	if _report and _first_t > 0:
		# The first frames after the load (the first one builds the tree and
		# fence chunks and, on screen, compiles shaders).
		var now := Time.get_ticks_usec()
		_first.append((now - _first_t) / 1000.0)
		_first_t = now
		if _first.size() == 4:
			if _args.has("loadtime"):
				_print_times()
			if _args.has("loadtest"):
				_load_test()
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
			_work_end()   # the park holds its models now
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
	if staged:
		print(frames_report())
		print(work_report())


## The frames of the staged load just done: how many, the longest, and each
## that took over SLOW_MS (the window stood still) with the stage it was in.
func frames_report() -> String:
	var longest := 0.0
	var longest_stage := 0
	var slow: Array[String] = []
	for g in _gaps:
		var ms := float(g[0])
		var k := int(g[1])
		if ms > longest:
			longest = ms
			longest_stage = k
		if ms > SLOW_MS:
			slow.append("%s %d" % [_stage_key(k), roundi(ms)])
	return "LOADFRAMES %d frames, longest %d ms (%s), %d over %d ms%s" % [_gaps.size(), roundi(longest), _stage_key(longest_stage),
		slow.size(), roundi(SLOW_MS), "" if slow.is_empty() else ": " + ", ".join(slow.slice(0, 30))]


func _stage_key(k: int) -> String:
	return String(STAGES[k][0]) if k < STAGES.size() else "first frames"


# --- Work off the main thread ----------------------------------------------------
#
# A staged load hands three kinds of work to other threads:
#   - the six texture painters of util/tex.gd, one after another on one thread
#     (they share Tex's cache, so never two at once);
#   - the models and textures the park will `load()` (`_wanted`), read by a few
#     threads into the engine's resource cache and kept alive here until the
#     park holds them itself;
#   - a new island (Terrain.generate with its erosion, on a Terrain of its own,
#     as the title's island preview does), begun at once when the park is a
#     plain new one, and taken over by `island`, which main calls in place of
#     `terrain.generate`. (A WorkerThreadPool task, high priority: the pool
#     gives low-priority tasks one thread in three.)
# Nothing here changes what is built: the same island to the bit, the same
# resources. Loading in one go (headless, tests) starts no worker at all.
#
# The rule that keeps this safe: THE MAIN THREAD RUNS NO GAME CODE WHILE A
# PAINTER OR A READER IS AT WORK. They start at the first `frame` of the load
# and `_work_run` stays there, turning frames, until they are done. Why:
#   - In this renderer only the main thread makes GPU resources. A file read on
#     another thread queues its rendering calls and stops at each one that
#     returns a value until the main thread empties the queue, and a mesh with
#     a shader material stops once more at its end until the main thread's
#     deferred calls have run. So a reader moves on only while the main thread
#     turns frames (`_wait_frame`).
#   - If the main thread itself asks for a file that a reader is in the middle
#     of (or for a shader or texture that file brings with it), the engine has
#     it wait for the reader without emptying that queue: the two wait for each
#     other for good and the loading screen never ends. The readers' list is
#     only a guess at what the park will ask for and when, so the one sure way
#     is that the main thread asks for nothing until every reader is done.
#   - The painters write Tex's cache, which main reads.
# The island's worker is the exception: it touches nothing but its own Terrain.
#
# The painters and the readers are Thread objects, not WorkerThreadPool tasks.
# The engine's loader takes the id of the pool task a `load()` runs in for its
# own bookkeeping: it can use that id up (the pool then answers "Invalid Task
# ID" for it), have one reader wait for the whole of another, and it leaves a
# load token behind for every file (reported as leaked when the game closes).
# A plain thread is the loader's long-standing path and has none of that.
#
# Headless (the tests): the painters and the readers are ONE thread, one
# thing after another. The headless renderer's storages are not made for two
# threads creating textures, shaders or meshes at once (on screen they are),
# and it showed: now and then an "uninitialized RID" error.

const ART := "res://assets/environment/"
const MODELS := "res://assets/models/"
const PEOPLE := "res://assets/people/"
## Fence and path parts: every park asks for them, whatever it holds.
const PARK_PARTS: Array[String] = ["fence_panel", "fence_post", "high_panel", "high_post", "lamp", "bench"]
## Models a building brings that are not named after it.
const ALSO := {
	"entrance": ["welcome_center"], "entrance_small": ["welcome_center"],
	"ranger_station": ["ranger", "ranger_garage"], "maintenance": ["maintenance_garage"], "tour_station": ["tour"],
	# Old ones from before the garages, and what they grow into (BuildTool.grow_buildings).
	"maintenance_small": ["maintenance_shop", "maintenance", "maintenance_garage"],
	"ranger_station_small": ["ranger", "ranger_station", "ranger_garage"],
	"bus_depot": ["bus"], "first_aid": ["medic_buggy"], "helipad": ["helicopter"],
	"balloon_field": ["balloon", "balloon_kiosk"],
}
## How long a closing game keeps the rendering queue moving for workers that
## are still in the middle of something (`_work_end`).
const JOIN_MS := 1000


## What the worker threads share. They touch only this object, never a node.
class Work:
	extends RefCounted
	var mutex := Mutex.new()
	var cancel := false
	var begun := false               # the painters and the readers have been started
	var threads: Array[Thread] = []  # theirs: joined by the main thread when `live` is 0
	var live := 0                    # how many of them have not finished
	var paths := PackedStringArray() # what to read ahead
	var next := 0
	var kept := {}                   # path -> Resource
	var raising := false             # the island's task is at work
	var read_ms := 0.0
	var paint_ms := 0.0
	var island_ms := 0.0
	var heights := PackedFloat32Array()

	## A thread's whole job: the painters, the reading, or one after the other.
	func run(painter: bool, reader: bool) -> void:
		if painter:
			paint()
		if reader:
			read()
		mutex.lock()
		live -= 1
		mutex.unlock()

	func paint() -> void:
		var t := Time.get_ticks_usec()
		for painter: Callable in [Tex.ground, Tex.surface, Tex.foliage, Tex.scales, Tex.water_normal, Tex.clouds]:
			if cancel:
				return
			painter.call()
		paint_ms = (Time.get_ticks_usec() - t) / 1000.0

	func read() -> void:
		while true:
			mutex.lock()
			var i := next
			next += 1
			mutex.unlock()
			if i >= paths.size() or cancel:
				return
			var t := Time.get_ticks_usec()
			var res: Resource = ResourceLoader.load(paths[i])
			mutex.lock()
			kept[paths[i]] = res
			read_ms += (Time.get_ticks_usec() - t) / 1000.0
			mutex.unlock()

	## The island's task.
	func raise(cells: int, seed_value: int) -> void:
		var t := Time.get_ticks_usec()
		var land := Terrain.new()
		land.generate(cells, seed_value)
		heights = land.heights
		land.free()
		island_ms = (Time.get_ticks_usec() - t) / 1000.0
		mutex.lock()
		raising = false
		mutex.unlock()

	## Whether a painter or a reader is still at work.
	func busy() -> bool:
		mutex.lock()
		var yes := live > 0
		mutex.unlock()
		return yes

	func is_raising() -> bool:
		mutex.lock()
		var yes := raising
		mutex.unlock()
		return yes

	## How much of the reading is done, 0..1 (for the bar).
	func read_part() -> float:
		mutex.lock()
		var part := float(kept.size()) / maxf(1.0, paths.size())
		mutex.unlock()
		return part

	## Main thread, once `busy` is false: the threads have nothing left to do.
	func join() -> void:
		for t in threads:
			t.wait_to_finish()
		threads.clear()


## Sets up the work of this load (staged loads only): what to read, and a
## plain new park's island begun at once. The painters and the readers start
## at the first `frame` (`_work_run`).
func _work_begin(loading_save: bool) -> void:
	_work_end()
	_held_ms = 0.0
	_closing = false
	# A build without threads (the browser's) would run each task on the spot.
	if not staged or _args.has("nothreads") or not OS.has_feature("threads"):
		return
	_work = Work.new()
	_wanted(loading_save)
	# A plain new park's island is known already: begin it beside the textures.
	# (An exercise, a mission or an edited island says what it is later, in main.)
	var plain := not loading_save and Game.pending_exercise == "" and Game.pending_mission == "" and DevEdits.pending.is_empty()
	for flag: String in ["exercise", "mission", "devedit"]:
		plain = plain and not _args.has(flag)
	if plain:
		var seed_value := int(_args.get("seed", "7"))
		if Game.pending_seed >= 0 and not _args.has("seed"):
			seed_value = Game.pending_seed
		_island_begin(int(_args.get("cells", str(Edition.new_park_cells()))), seed_value)


## The first frame of a staged load: starts the painters and the readers and
## stays here, the screen moving, until they are done (the rule in the note
## above). A window closed meanwhile is closed when they have stopped: a game
## that quits under a reader can hang on its way out.
func _work_run() -> void:
	var from := Time.get_ticks_usec()
	_work.begun = true
	var jobs: Array[Array] = []   # [painter, reader] for each thread
	if DisplayServer.get_name() == "headless":
		jobs.append([true, true])
		_reader_count = 1
	else:
		# The main thread only waits meanwhile: a thread for each processor but
		# its own and the island's.
		_reader_count = mini(clampi(OS.get_processor_count() - 2, 1, MAX_READERS), _work.paths.size())
		jobs.append([true, false])
		for i in _reader_count:
			jobs.append([false, true])
	_work.live = jobs.size()
	for job: Array in jobs:
		var thread := Thread.new()
		_work.threads.append(thread)
		thread.start(_work.run.bind(job[0], job[1]))
	var tree := get_tree()
	var accept := tree.auto_accept_quit
	tree.auto_accept_quit = false
	var waited := 0
	while _work.busy():
		_progress = lerpf(_share(_stage), _share(_stage + 1), clampf(_work.read_part(), 0.0, 0.95))
		await _wait_frame()
		waited += 1
		if waited == 2 and _args.has("loadclose"):
			# As if the window were closed now.
			tree.root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
			tree.root.close_requested.emit()
	_work.join()
	tree.auto_accept_quit = accept
	_held_ms += (Time.get_ticks_usec() - from) / 1000.0
	if _args.has("loadclose"):
		print("LOADCLOSE PASS: the workers stopped after %d of %d files and the game closes" % [_work.kept.size(), _work.paths.size()] if _closing and _work.kept.size() < _work.paths.size()
			else "LOADCLOSE FAIL: the load went on (%d of %d files read)" % [_work.kept.size(), _work.paths.size()])
		_closing = true
	if _closing:
		tree.quit()
		await tree.process_frame   # which does not come: the game is closing
	# Rooms have no nodes when the screen fades and Work releases its
	# references. Let ParkArt keep these meshes, only after all readers
	# and the texture painter it depends on have finished.
	for key: String in _furniture:
		if _work.kept.get(ART + key + ".res") != null:
			ParkArt.mesh(key)
	# Space out the large meshes. These layouts never reference a park,
	# so a reload can keep them. Nothing is attached to the outdoor scene.
	if _park_rooms and room_layouts.is_empty():
		var start := Time.get_ticks_usec()
		for kind: String in Interior.FIXED_ROOMS:
			for theme: String in (VenueDesign.THEMES.keys() if kind == "restaurant" else [""]):
				await tree.process_frame
				_frames += 1
				room_layouts[[kind, theme]] = Interior.prepare_layout(kind, theme)
		if _args.has("loadtime"):
			print("LOADROOMS %d layouts in %d ms including frames" % [room_layouts.size(), roundi((Time.get_ticks_usec() - start) / 1000.0)])


## Stops the workers and lets go of what was read. In the ordinary case they
## are long done. When the game is closed in the middle of a load (a test's
## --quit-after: a closed window waits in `_work_run`) the rendering queue is
## kept moving for a moment so that they can finish the file they are in. A
## reader still not done then is waiting for a frame that will not come: the
## engine lets it go as it shuts down, and `Work` and its threads are kept
## alive for it rather than joined, which would wait for good.
func _work_end() -> void:
	if _work == null:
		return
	_work.cancel = true
	var until := Time.get_ticks_msec() + JOIN_MS
	while _work.busy() and Time.get_ticks_msec() < until:
		RenderingServer.force_sync()
		OS.delay_usec(200)
	if _island_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_island_task)   # it needs nothing from this thread
		_island_task = -1
	_island_key = Vector2i(-1, -1)
	if _work.busy():
		_work.reference()   # never freed
	else:
		_work.join()
		_work.kept.clear()
	_work = null


func _exit_tree() -> void:
	_work_end()
	SaveSystem.settle()   # an autosave still being written is finished before the game goes


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		SaveSystem.settle()
		if _work != null and _work.busy():
			_work.cancel = true   # `_work_run` closes the game when they have stopped
			_closing = true


func _island_begin(cells: int, seed_value: int) -> void:
	_island_key = Vector2i(cells, seed_value)
	_work.raising = true
	_island_task = WorkerThreadPool.add_task(_work.raise.bind(cells, seed_value), true, "Loading: island")


## Raises the island of `seed_value` on `terrain`: main calls this in place of
## `terrain.generate`. In a staged load a worker does it (it may have begun
## already) and the screen keeps moving. Otherwise it is `generate` itself,
## at once: nothing is awaited.
func island(terrain: Terrain, cells: int, seed_value: int) -> void:
	if _work == null:
		terrain.generate(cells, seed_value)
		return
	if _island_task >= 0 and _island_key != Vector2i(cells, seed_value):
		# Not the island that was begun ahead: let that one finish and drop it.
		while _work.is_raising():
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(_island_task)
		_island_task = -1
	if _island_task < 0:
		_island_begin(cells, seed_value)
	var from := Time.get_ticks_usec()
	var guess := 0.004 * cells * cells   # milliseconds, roughly: for the bar only
	while _work.is_raising():
		_progress = lerpf(_share(_stage), _share(_stage + 1), clampf((Time.get_ticks_usec() - from) / 1000.0 / guess, 0.0, 0.95))
		await _wait_frame()
	WorkerThreadPool.wait_for_task_completion(_island_task)
	_island_task = -1
	_island_key = Vector2i(-1, -1)
	_held_ms += (Time.get_ticks_usec() - from) / 1000.0
	terrain.load_heights(cells, _work.heights)
	if _args.has("loadtest"):
		_test_island = [cells, seed_value, _work.heights]
	_work.heights = PackedFloat32Array()
	_slice_ms = Time.get_ticks_msec()


## A frame spent waiting for the workers. The main thread rests, to leave
## them the processor, but not for long: a file read on a thread stops
## wherever it needs the main thread (the rendering queue in this renderer,
## deferred calls) until the next frame comes round.
func _wait_frame() -> void:
	await get_tree().process_frame
	_frames += 1
	RenderingServer.force_sync()
	OS.delay_usec(WAIT_USEC)


## Lists what the park will load: only a guess, and safe as one. A file
## missing here is loaded by the park itself, in a longer frame (--loadtime
## names it), and one too many is read for nothing.
func _wanted(loading_save: bool) -> void:
	var seen := {}
	var add := func(path: String) -> void:
		if seen.has(path) or not ResourceLoader.exists(path):
			return
		seen[path] = true
		_work.paths.append(path)
	# Every park: the trees, the far forest's pictures, the fence and path
	# parts (ParkVisuals asks for them with no fence built), the crowd's people.
	for key: String in PARK_PARTS:
		add.call(ART + key + ".res")
	for key: String in ParkVisuals.TREE_KEYS:
		add.call(ART + key + ".res")
	add.call(ART + "forest_views.png")
	add.call(ART + "forest_normals.jpg")
	add.call(ART + "bollard.res")
	for key: String in Livestock.KINDS:
		add.call(ART + key + ".res")
	add.call(ART + "vulture.res")
	for file in ResourceLoader.list_directory(PEOPLE):
		if file.get_extension() in ["res", "jpg", "png"]:
			add.call(PEOPLE + file)
	if loading_save:
		# A saved park: its buildings' models (and those named after them, as a
		# restaurant's two themes are), their vehicles, and its animals' models.
		var art: PackedStringArray = ResourceLoader.list_directory(ART)
		var types: Dictionary = SaveSystem.wanted.get("buildings", {})
		for file in art:
			if file.get_extension() != "res":
				continue
			var base := file.get_basename()
			var cut := base.rfind("_")
			if types.has(base) or (cut > 0 and types.has(base.substr(0, cut))):
				add.call(ART + file)
		for type: String in types:
			for key: String in ALSO.get(type, []):
				add.call(ART + key + ".res")
		for sp: String in SaveSystem.wanted.get("species", {}):
			if Game.SPECIES.has(sp):
				add.call(MODELS + String(Game.SPECIES[sp]["model"]) + ".glb")
	var reserve := Game.pending_reserve or _args.has("reserve") or (loading_save and bool(SaveSystem.wanted.get("reserve", false)))
	add.call(OwnerBody.MODEL if reserve else OwnerBody.MODEL_PARK)
	_furniture = Interior.CABIN_ART.duplicate()
	_park_rooms = not reserve and Game.pending_mission.is_empty() and not _args.has("mission")
	if _park_rooms:
		_furniture.append_array(Interior.PARK_ART)
	for key: String in _furniture:
		add.call(ART + key + ".res")


## --staged --loadtest on a plain new park: the workers ran, read every file
## they were given, and raised the island Terrain.generate raises on the main
## thread, to the bit, which is the island the park stands on.
func _load_test() -> void:
	var fails: Array[String] = []
	if _work == null:
		fails.append("no workers (the load was not staged)")
	else:
		if _work.paths.is_empty() or _work.kept.size() != _work.paths.size():
			fails.append("%d of %d files read" % [_work.kept.size(), _work.paths.size()])
		for path: String in _work.kept:
			if _work.kept[path] == null:
				fails.append("could not read %s" % path)
		# Instantiate the largest layout. Packing must keep its walkable
		# space, guest places and lift, without a live cast or building.
		var lobby: PackedScene = room_layouts.get(["lobby", ""])
		if lobby == null:
			fails.append("missing resort layout")
		else:
			var room := lobby.instantiate() as Interior
			if room.lift == Vector3.INF or room.places.is_empty() or room._blocks.is_empty() or room.uses.is_empty():
				fails.append("incomplete resort layout")
			if room.building != null or not room.staff.is_empty() or room._posts.size() != 3:
				fails.append("resort staff must be cast on entry")
			room.free()
		if _test_island.is_empty():
			fails.append("no island raised by a worker")
		else:
			var land := Terrain.new()
			land.generate(int(_test_island[0]), int(_test_island[1]))
			if land.heights != _test_island[2]:
				fails.append("the worker's island is not the one Terrain.generate makes")
			if Game.terrain == null or Game.terrain.heights != land.heights:
				fails.append("the park does not stand on that island")
			land.free()
	# The autosave's way: the file a worker writes is the file written here.
	var files: Array[String] = []
	for slot: String in ["test", "autotest"]:
		SaveSystem.save(slot, "Load test", slot == "autotest")
		var park := SaveSystem.read(slot)   # waits for the worker
		for key: String in ["saved_at", "slot"]:
			park.erase(key)
		files.append(JSON.stringify(park, "", true))
		SaveSystem.delete(slot)
	if files[0].length() < 1000 or files[0] != files[1]:
		fails.append("a save written by a worker differs from one written at once")
	print(work_report())
	print("LOADTEST PASS: %d files read ahead, the island of seed %d raised by a worker, a save written by one" % [_work.kept.size() if _work != null else 0, int(_test_island[1]) if not _test_island.is_empty() else -1] if fails.is_empty() else "LOADTEST FAIL: " + ", ".join(fails))
	get_tree().quit()


## What the workers did in the staged load just done (--loadtime), and the
## models the park loaded by itself because `_wanted` did not list them (a
## model's own textures come with it and are not counted).
func work_report() -> String:
	if _work == null:
		return "LOADWORK none (--nothreads)" if _args.has("nothreads") else "LOADWORK none"
	var missed: Array[String] = []
	for dir: String in [ART, MODELS, PEOPLE]:
		for file in ResourceLoader.list_directory(dir):
			if file.get_extension() in ["res", "glb"] and ResourceLoader.has_cached(dir + file) and not _work.kept.has(dir + file):
				missed.append(file.get_basename())
	return "LOADWORK textures %d ms, island %d ms, %d files read in %d ms by %d threads; stages waited %d ms; not read ahead: %s" % [
		roundi(_work.paint_ms), roundi(_work.island_ms), _work.kept.size(), roundi(_work.read_ms), _reader_count, roundi(_held_ms),
		"none" if missed.is_empty() else ", ".join(missed)]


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
