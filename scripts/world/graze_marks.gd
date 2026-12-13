class_name GrazeMarks
extends Node
## Overgrazing made visible (Matt, 2026-12-12: "make the ground and trees show
## visible signs when they've been overgrazed"). Two small textures for the
## shaders, made again every `EVERY` seconds from what the simulation already
## keeps: `graze_tex`, a texel a pasture patch (`Livestock.PATCH` cells, the
## grass left on it, `Livestock.grass_bytes`), filtered so bare ground fades in
## and out over a patch; and `browse_tex`, a texel a cell: red the leaves left
## on the tree there (`Wildlife.browse`), green its life (`Wildlife.life`: 1
## healthy, lower as browsing strains it, 0 a dead snag, 2026-12-13). Untouched
## ground and trees are white. The terrain turns grazed grass to trampled dirt,
## the grass tufts shrink and sink, stripped trees lose their lower leaves
## first, strained ones dull and yellow, and a dead one keeps only gray bark
## (`terrain`, `grass`, `environment_foliage`, `foliage_merged`, `tree` shaders). `graze_world` (the map's width in
## meters) is 0 while nothing is set, and the shaders then do nothing.
## Drawing only: nothing here reaches the simulation.

const EVERY := 1.0
## Set when the grass was changed by hand (the Grass tool): the textures are
## made again on the next frame instead of within the second.
static var hurried := false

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
	_browse_bytes.resize(_n * _n * 2)
	_browse_bytes.fill(255)
	_browse_img = Image.create_from_data(_n, _n, false, Image.FORMAT_RG8, _browse_bytes)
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
## (X, Z), barest in the middle, and the trees there browsed, more near it:
## the nearest third strained, the nearest few dead snags.
func overgraze(at: Vector2i, r: int) -> void:
	var stock := Game.livestock
	var w := Game.wildlife
	var p := Livestock.PATCH
	for z in range((at.y - r) / p, (at.y + r) / p + 1):
		for x in range((at.x - r) / p, (at.x + r) / p + 1):
			var d := Vector2(x * p + p * 0.5 - at.x, z * p + p * 0.5 - at.y).length() / float(r)
			if d < 1.0:
				stock.set_patch(Vector2i(x, z), clampf(d * d * 1.1 - 0.1, 0.0, 1.0))
	for z in range(at.y - r, at.y + r + 1):
		for x in range(at.x - r, at.x + r + 1):
			var c := Vector2i(x, z)
			if Game.map.in_bounds(c) and Game.map.tree[Game.map.idx_v(c)] != 0:
				var d := Vector2(c - at).length() / float(r)
				if d < 0.12:
					w._browse.erase(c)
					w._dead[c] = Vector3(float(Game.map.tree[Game.map.idx_v(c)]), w.leaf_clock, 0.0)
				elif d < 1.0:
					w._browse[c] = Vector3(clampf(d * 1.2 - 0.25, 0.0, 1.0), w.leaf_clock, clampf(1.0 - d * 2.5, 0.0, 0.95))
	refresh()


func _exit_tree() -> void:
	if _graze_tex != null:
		RenderingServer.global_shader_parameter_set("graze_world", 0.0)


func _process(delta: float) -> void:
	_t += delta
	if _t < EVERY and not hurried:
		return
	_t = 0.0
	hurried = false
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
		# The grass is kept by the native library now: a byte a patch from it.
		var bytes := stock.grass_bytes()
		if bytes.size() == pn * pn:
			_graze_bytes = bytes
		else:
			_graze_bytes.fill(255)
		_graze_img.set_data(pn, pn, false, Image.FORMAT_R8, _graze_bytes)
		_graze_tex.update(_graze_img)
	var w := Game.wildlife
	if w != null and (not w._browse.is_empty() or not w._dead.is_empty() or _browse_used):
		_browse_used = not w._browse.is_empty() or not w._dead.is_empty()
		_browse_bytes.fill(255)
		for c: Vector2i in w._browse:
			if c.x < 0 or c.y < 0 or c.x >= _n or c.y >= _n:
				continue
			var i := (c.y * _n + c.x) * 2
			_browse_bytes[i] = int(clampf(w.browse(c), 0.0, 1.0) * 255.0)
			_browse_bytes[i + 1] = int(clampf(w.life(c), 0.0, 1.0) * 255.0)
		for c: Vector2i in w.snags():
			if c.x < 0 or c.y < 0 or c.x >= _n or c.y >= _n:
				continue
			var i := (c.y * _n + c.x) * 2
			_browse_bytes[i] = 0
			_browse_bytes[i + 1] = 0
		_browse_img.set_data(_n, _n, false, Image.FORMAT_RG8, _browse_bytes)
		_browse_tex.update(_browse_img)
