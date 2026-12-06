extends Node
## Graphics options, autoloaded as `Settings` and saved to user://settings.cfg.
## Defaults are chosen for integrated graphics.

signal changed

const PATH := "user://settings.cfg"
const KEYS: Array[String] = ["shadows", "msaa", "render_scale", "view", "show_stats"]

var shadows := 1          # 0 off, 1 low, 2 high
var msaa := 0             # 0 off, 1 = 2x
var render_scale := 1.0   # 3D resolution scale
var view := 1             # 0 short, 1 normal, 2 far
var show_stats := false


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for k in KEYS:
			set(k, cfg.get_value("graphics", k, get(k)))


func set_value(key: String, value: Variant) -> void:
	set(key, value)
	var cfg := ConfigFile.new()
	for k in KEYS:
		cfg.set_value("graphics", k, get(k))
	cfg.save(PATH)
	changed.emit()


func view_distance() -> float:
	return [260.0, 420.0, 800.0][clampi(view, 0, 2)]
