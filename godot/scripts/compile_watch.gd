class_name CompileWatch
extends RefCounted
## Reports shader variants compiled during play, after the park's warm-up.
##
## Godot 4.7's Compatibility renderer compiles a variant the first time it is
## drawn and then rewrites that shader's file in user://shader_cache, which
## grows. Nothing should compile once the loading screen has lifted (the
## title's ShaderStage and the park's ShaderWarm cover every state), so a
## growing file there means a stall in play: this prints a `[compile]` line
## with where the player was. Runs in every build (the cache's few dozen file
## sizes, once a second); tests/godot_shader_warm.sh fails on any such line.
## It cannot see what compiles while ShaderWarm itself runs in play (a preset
## change), nor anything on a driver where Godot keeps no shader cache.

const EVERY_S := 1.0

var _sizes := {}
var _armed := false
var _since := 0.0
var _root := ""
var count := 0


func _init() -> void:
	_root = OS.get_user_data_dir().path_join("shader_cache")


## Takes the cache as it stands: what is there now was compiled on purpose.
func arm() -> void:
	_sizes = _scan()
	_armed = true
	_since = 0.0


func armed() -> bool:
	return _armed


func disarm() -> void:
	_armed = false


## Call once a frame with the host's camera() array (where the player is).
func step(delta: float, c: PackedFloat32Array) -> void:
	if not _armed:
		return
	_since += delta
	if _since < EVERY_S:
		return
	_since = 0.0
	var now := _scan()
	# Godot's shader kinds (SceneShaderGLES3 for the park's materials) and
	# how many of their files grew, with the bytes added.
	var files := {}
	var grew := {}
	for path: String in now:
		var before: int = _sizes.get(path, 0)
		if int(now[path]) > before:
			var kind := path.get_slice("/", 0)
			files[kind] = int(files.get(kind, 0)) + 1
			grew[kind] = int(grew.get(kind, 0)) + int(now[path]) - before
	_sizes = now
	if files.is_empty():
		return
	var where := "%s, %s, day %.2f, preset %d" % [
		"indoors" if c[17] <= -60.0 else "outdoors",
		"walking" if c.size() > 69 and c[69] > 0.5 else "orbit view", c[53], int(c[59])]
	var bits := PackedStringArray()
	for kind: String in files:
		bits.append("%s %d shader(s) +%d KB" % [kind, files[kind], int(grew[kind]) / 1024])
		count += int(files[kind])
	print("[compile] shaders compiled in play at frame %d, %s: %s" % [
		Engine.get_frames_drawn(), where, ", ".join(bits)])


func _scan() -> Dictionary:
	var out := {}
	var top := DirAccess.open(_root)
	if top == null:
		return out
	for kind in top.get_directories():
		var kd := DirAccess.open(_root.path_join(kind))
		if kd == null:
			continue
		for ver in kd.get_directories():
			var vdir := _root.path_join(kind).path_join(ver)
			for f in DirAccess.get_files_at(vdir):
				var fa := FileAccess.open(vdir.path_join(f), FileAccess.READ)
				if fa != null:
					out[kind + "/" + ver.left(8) + "/" + f.left(8)] = fa.get_length()
	return out
