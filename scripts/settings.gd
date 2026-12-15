extends Node
## Graphics, interface and sound options, autoloaded as `Settings` and saved to
## user://settings.cfg. A quality preset sets every graphics option at once;
## changing one option by hand makes the preset "Custom".
##
## Medium is the default. Low is held to 30 fps on the old laptop (`mjapc`:
## i7-10510U, Intel UHD). Medium, and High if it can, is aimed at 60 fps on a
## mid-range PC (`dellpc`: about 6 cores, a GTX 1660 or RTX 3050 class card),
## mainly in first person. Do not chase 60 on weak hardware.

signal changed

const PATH := "user://settings.cfg"
const GRAPHICS: Array[String] = ["shadows", "msaa", "render_scale", "view", "clutter", "water", "effects", "glow", "detail", "models"]
const KEYS: Array[String] = ["preset", "shadows", "msaa", "render_scale", "view", "clutter", "water", "effects", "glow", "detail", "models", "ui_scale", "show_stats", "show_minimap", "dock_labels", "map_size", "autosave", "walk_view", "dist_unit", "height_unit", "night_light"]
## Sound options, saved in their own section ("audio").
const AUDIO_KEYS: Array[String] = ["vol_master", "vol_effects", "vol_ambience", "vol_ui", "vol_music", "mute", "music",
	"vol_speech", "manager_voice", "guest_remarks"]
const PRESET_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra", "Custom"]
const CUSTOM := 4
const PRESETS := [
	{"shadows": 0, "msaa": 0, "render_scale": 0.75, "view": 0, "clutter": 0, "water": 0, "effects": 0, "glow": 0, "detail": 0, "models": 0},
	{"shadows": 1, "msaa": 0, "render_scale": 1.0, "view": 1, "clutter": 1, "water": 1, "effects": 1, "glow": 0, "detail": 1, "models": 1},
	{"shadows": 2, "msaa": 1, "render_scale": 1.0, "view": 2, "clutter": 2, "water": 1, "effects": 1, "glow": 1, "detail": 1, "models": 2},
	{"shadows": 3, "msaa": 2, "render_scale": 1.0, "view": 3, "clutter": 3, "water": 1, "effects": 1, "glow": 1, "detail": 1, "models": 3},
]
const UI_SCALES: Array[float] = [0.85, 1.0, 1.15, 1.3]

var preset := 1
var shadows := 1          # 0 off, 1 low, 2 medium, 3 high
var msaa := 0             # 0 off, 1 = 2x, 2 = 4x
var render_scale := 1.0   # 3D resolution scale
var view := 1             # render distance: 0 short .. 3 very far
var clutter := 1          # ground detail (grass, flowers, stones): 0 off .. 3 dense
var water := 1            # 0 simple, 1 detailed (shore foam, fine ripples)
var effects := 1          # dust, splashes, fountain spray, birds
var glow := 0             # soft glow around bright highlights
var detail := 1           # surface detail: 0 plain colors, 1 detail textures and bump maps
var models := 1           # model detail: 0 low .. 3 very high (how near a thing must be to be drawn whole: `lod_pixels`, BuildingDraw, ParkVisuals' fences)
var ui_scale := 1.0
var show_stats := false
var show_minimap := true
var dock_labels := false  # the management dock shows each window's name beside its icon (Matt, 2026-12-15)
var map_size := 2         # index into Game.MAP_SIZES for the next new park
var autosave := true      # the park is saved by itself at the end of each day (SaveSystem.autosave)
var dist_unit := 0        # distances are shown in 0 meters, 1 yards, 2 feet (Units)
var height_unit := 0      # heights are shown in 0 meters, 1 feet (Units)
var night_light := 1      # how bright a nature reserve's night is: 0 dark .. 3 bright (NIGHT_LIGHTS; Matt, 2026-12-11)
var walk_view := "third" # the view walk mode starts in: "third" or "first" (V switches, CameraRig.toggle_view)
# Sound (0..1 each; Audio applies them to its buses)
var vol_master := 0.8
var vol_effects := 1.0
var vol_ambience := 0.8
var vol_ui := 0.7
var vol_music := 0.5
var mute := false
var music := false        # the optional background music loop
var vol_speech := 0.9     # spoken lines (guests, staff, the manager)
var manager_voice := true # the advisers (Dave, Paula) say the headline of their advice aloud
var guest_remarks := true # guests near the walking player remark on things unasked


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for k in KEYS:
			set(k, cfg.get_value("graphics", k, get(k)))
		for k in AUDIO_KEYS:
			set(k, cfg.get_value("audio", k, get(k)))
		if not cfg.has_section_key("graphics", "preset"):
			# Settings from before presets existed: start from Medium.
			apply_preset(1)
		elif preset >= 0 and preset < PRESETS.size():
			# An option newer than the saved settings takes the preset's value.
			for k: String in PRESETS[preset]:
				if not cfg.has_section_key("graphics", k):
					set(k, PRESETS[preset][k])


func set_value(key: String, value: Variant) -> void:
	set(key, value)
	if key in GRAPHICS:
		preset = _matching_preset()
	_save()


func apply_preset(index: int) -> void:
	if index < 0 or index >= PRESETS.size():
		return
	preset = index
	for k: String in PRESETS[index]:
		set(k, PRESETS[index][k])
	_save()


func _matching_preset() -> int:
	for i in PRESETS.size():
		var same := true
		for k: String in PRESETS[i]:
			if not is_equal_approx(float(get(k)), float(PRESETS[i][k])):
				same = false
		if same:
			return i
	return CUSTOM


func _save() -> void:
	var cfg := ConfigFile.new()
	for k in KEYS:
		cfg.set_value("graphics", k, get(k))
	for k in AUDIO_KEYS:
		cfg.set_value("audio", k, get(k))
	cfg.save(PATH)
	changed.emit()


## The share of the twilight's light left in the depth of a reserve's night
## (main._update_sky), by `night_light`: Dark, Moonlit (the default), Bright, Very bright.
const NIGHT_LIGHTS := [0.55, 0.78, 0.95, 1.15]
const NIGHT_NAMES: Array[String] = ["Dark", "Moonlit", "Bright", "Very bright"]


func night_share() -> float:
	return NIGHT_LIGHTS[clampi(night_light, 0, NIGHT_LIGHTS.size() - 1)]


## How many pixels on screen a model's simpler level may differ from the whole
## model before the engine draws it instead (the viewport's mesh LOD threshold,
## set in ParkVisuals.set_tree_distance), by the Model detail setting. It is
## what the dinosaurs' models go by: 40,000 triangles whole, halved level by level.
func lod_pixels() -> float:
	return [3.0, 1.5, 1.0, 0.75][clampi(models, 0, 3)]


## Render distance by the Render distance setting, in meters (Short through Very far).
const VIEW_M: Array[float] = [240.0, 380.0, 560.0, 850.0]


## How far the world is drawn, in meters.
func view_distance() -> float:
	return VIEW_M[clampi(view, 0, VIEW_M.size() - 1)]


## How far a reserve dinosaur is still stepped every tick. The farthest the
## game can draw, never the current preset: a graphics setting must not change
## who lives in steps of three (`Dinosaur.Herd.sim_tick`).
func sim_view_distance() -> float:
	return VIEW_M[VIEW_M.size() - 1]


## How far ground clutter reaches, in meters (0 = none).
func clutter_distance() -> float:
	return [0.0, 45.0, 70.0, 100.0][clampi(clutter, 0, 3)]


## Clutter pieces per grass tile.
func clutter_density() -> float:
	return [0.0, 1.5, 2.6, 4.0][clampi(clutter, 0, 3)]
