class_name GrazeMarks
extends Node
## Overgrazing made visible (Matt, 2026-12-12: "make the ground and trees show
## visible signs when they've been overgrazed"). Two small textures for the
## shaders, made again every `EVERY` seconds from what the simulation already
## keeps: `graze_tex`, a texel a pasture patch (`Livestock.PATCH` cells, the
## grass left on it, `Livestock._pasture`), filtered so bare ground fades in
## and out over a patch; and `browse_tex`, a texel a cell (the leaves left on
## the tree there, `Wildlife._browse`). Untouched ground and trees are white.
## The terrain turns grazed grass to trampled dirt, the grass tufts shrink and
## sink, and stripped trees lose their lower leaves first (`terrain`, `grass`,
## `environment_foliage`, `tree` shaders). `graze_world` (the map's width in
## meters) is 0 while nothing is set, and the shaders then do nothing.
## Drawing only: nothing here reaches the simulation.

const EVERY := 1.0

var _t := 0.0
var _n := 0
var _graze_img: Image
var _graze_tex: ImageTexture
var _browse_img: Image
var _browse_tex: ImageTexture
var _graze_bytes := PackedByteArray()
var _browse_bytes := PackedByteArray()
var _browse_used := false
var _demo := Vector3i(-1, -1, 0)   # --overgraze, once the island stands


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_n = Game.map.n
	var pn := _n / Livestock.PATCH
	_graze_bytes.resize(pn * pn)
	_graze_bytes.fill(255)
	_graze_img = Image.create_from_data(pn, pn, false, Image.FORMAT_R8, _graze_bytes)
	_graze_tex = ImageTexture.create_from_image(_graze_img)
	_browse_bytes.resize(_n * _n)
	_browse_bytes.fill(255)
	_browse_img = Image.create_from_data(_n, _n, false, Image.FORMAT_R8, _browse_bytes)
	_browse_tex = ImageTexture.create_from_image(_browse_img)
	RenderingServer.global_shader_parameter_set("graze_tex", _graze_tex)
	RenderingServer.global_shader_parameter_set("browse_tex", _browse_tex)
	RenderingServer.global_shader_parameter_set("graze_world", float(_n) * Game.CELL)
	_t = EVERY
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--overgraze="):
			var f := a.trim_prefix("--overgraze=").split(",")
			_demo = Vector3i(int(f[0]), int(f[1]), int(f[2]) if f.size() > 2 else 24)


## For pictures (`--overgraze=X,Z[,R]`): grass eaten down within R cells of
## (X, Z), barest in the middle, and the trees there browsed, more near it.
func overgraze(at: Vector2i, r: int) -> void:
	var stock := Game.livestock
	var w := Game.wildlife
	var p := Livestock.PATCH
	for z in range((at.y - r) / p, (at.y + r) / p + 1):
		for x in range((at.x - r) / p, (at.x + r) / p + 1):
			var d := Vector2(x * p + p * 0.5 - at.x, z * p + p * 0.5 - at.y).length() / float(r)
			if d < 1.0:
				stock._pasture[Vector2i(x, z)] = Vector2(clampf(d * d * 1.1 - 0.1, 0.0, 1.0), stock.grass_clock)
	for z in range(at.y - r, at.y + r + 1):
		for x in range(at.x - r, at.x + r + 1):
			var c := Vector2i(x, z)
			if Game.map.in_bounds(c) and Game.map.tree[Game.map.idx_v(c)] != 0:
				var d := Vector2(c - at).length() / float(r)
				if d < 1.0:
					w._browse[c] = Vector2(clampf(d * 1.2 - 0.25, 0.0, 1.0), w.leaf_clock)
	refresh()


func _exit_tree() -> void:
	if _graze_tex != null:
		RenderingServer.global_shader_parameter_set("graze_world", 0.0)


func _process(delta: float) -> void:
	_t += delta
	if _t < EVERY:
		return
	_t = 0.0
	if _demo.z > 0:
		overgraze(Vector2i(_demo.x, _demo.y), _demo.z)
		_demo.z = 0
		return
	refresh()


## Writes both textures from the simulation now.
func refresh() -> void:
	if _graze_tex == null:
		return
	var stock := Game.livestock
	if stock != null:
		var pn := _n / Livestock.PATCH
		_graze_bytes.fill(255)
		var span := Livestock.REGROW_DAYS * Game.DAY_LENGTH
		for key: Vector2i in stock._pasture:
			if key.x < 0 or key.y < 0 or key.x >= pn or key.y >= pn:
				continue
			var e: Vector2 = stock._pasture[key]
			var left := minf(1.0, e.x + (stock.grass_clock - e.y) / span)
			_graze_bytes[key.y * pn + key.x] = int(clampf(left, 0.0, 1.0) * 255.0)
		_graze_img.set_data(pn, pn, false, Image.FORMAT_R8, _graze_bytes)
		_graze_tex.update(_graze_img)
	var w := Game.wildlife
	if w != null and (not w._browse.is_empty() or _browse_used):
		_browse_used = not w._browse.is_empty()
		_browse_bytes.fill(255)
		for c: Vector2i in w._browse:
			if c.x < 0 or c.y < 0 or c.x >= _n or c.y >= _n:
				continue
			_browse_bytes[c.y * _n + c.x] = int(clampf(w.browse(c), 0.0, 1.0) * 255.0)
		_browse_img.set_data(_n, _n, false, Image.FORMAT_R8, _browse_bytes)
		_browse_tex.update(_browse_img)
