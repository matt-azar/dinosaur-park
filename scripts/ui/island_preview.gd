class_name IslandPreview
extends TextureRect
## The island a seed makes, seen from above, for the title's New park (Matt,
## 2026-12-11: "let the player browse through random seeds to pick one he
## likes"). The island is made by the real generator (Terrain.generate, erosion
## and all) on a worker thread, so the menu stays responsive, and drawn as the
## minimap draws the ground (+X to the left, the landing at the bottom).
## Trees are not shown: they are scattered once the park is built.

signal shown(seed_value: int)

var cells := 256
var seed_value := 0
var busy := false
var _task := -1
var _want := -1        # the seed asked for while a task ran
var _want_cells := 0
var _result := PackedFloat32Array()
var _result_seed := 0
var _result_cells := 0


func _init() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


## Shows the island of `s` on a map of `n` cells (the latest asked wins).
func show_seed(s: int, n: int) -> void:
	if _task >= 0:
		_want = s
		_want_cells = n
		return
	seed_value = s
	cells = n
	busy = true
	queue_redraw()
	_task = WorkerThreadPool.add_task(_make.bind(s, n), false, "island preview")


func _make(s: int, n: int) -> void:
	var t := Terrain.new()
	t.generate(n, s)
	_result = t.heights
	_result_seed = s
	_result_cells = n
	t.free()


func _process(_delta: float) -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _want >= 0:
		var s := _want
		_want = -1
		show_seed(s, _want_cells)
		return
	texture = ImageTexture.create_from_image(paint(_result, _result_cells))
	busy = false
	queue_redraw()
	shown.emit(_result_seed)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _draw() -> void:
	if busy:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
		var f := get_theme_default_font()
		var text := "Making the island..."
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string(f, Vector2((size.x - w) * 0.5, size.y * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.9))


## The ground of a height field as a picture, one pixel a cell.
static func paint(hs: PackedFloat32Array, n: int) -> Image:
	var data := PackedByteArray()
	data.resize(n * n * 3)
	var n1 := n + 1
	var wl: float = Game.WATER_LEVEL
	for z in n:
		for x in n:
			var v := z * n1 + x
			var h := (hs[v] + hs[v + 1] + hs[v + n1] + hs[v + n1 + 1]) * 0.25
			var r: float
			var g: float
			var b: float
			if h < wl:
				var d := clampf((wl - h) / 4.0, 0.0, 1.0)
				r = 0.2 - 0.12 * d
				g = 0.5 - 0.2 * d
				b = 0.62 - 0.12 * d
			else:
				var shade := clampf(1.0 + (hs[v + n1 + 1] - hs[v]) * 0.22, 0.6, 1.4)
				var slope := maxf(absf(hs[v + 1] - hs[v]), absf(hs[v + n1] - hs[v]))
				if h < wl + 0.5:
					r = 0.8
					g = 0.75
					b = 0.55
				else:
					var t := clampf(h / 14.0, 0.0, 1.0)
					r = 0.3 + 0.32 * t
					g = 0.5 + 0.06 * t
					b = 0.22 + 0.24 * t
					# Rock where it is steep or high, as on the island itself.
					var rock := smoothstep(1.2, 2.2, slope + maxf(0.0, h - 24.0) * 0.07)
					r = lerpf(r, 0.52, rock)
					g = lerpf(g, 0.49, rock)
					b = lerpf(b, 0.46, rock)
				r *= shade
				g *= shade
				b *= shade
			var o := ((n - 1 - z) * n + n - 1 - x) * 3
			data[o] = int(clampf(r, 0.0, 1.0) * 255.0)
			data[o + 1] = int(clampf(g, 0.0, 1.0) * 255.0)
			data[o + 2] = int(clampf(b, 0.0, 1.0) * 255.0)
	# The landing place: where the park begins.
	var land := Terrain.shore_landing(hs, n)
	var lx := n - 1 - land.x
	var lz := n - 1 - land.y
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var px := lx + dx
			var pz := lz + dz
			if px >= 0 and pz >= 0 and px < n and pz < n:
				var o := (pz * n + px) * 3
				data[o] = 235
				data[o + 1] = 60
				data[o + 2] = 45
	return Image.create_from_data(n, n, false, Image.FORMAT_RGB8, data)
