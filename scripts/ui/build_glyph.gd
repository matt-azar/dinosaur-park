class_name BuildGlyph
extends Control
## The build menu's pictures for the tools that have no model (raising ground,
## paths, roads, the bulldozer...), drawn in code once by `BuildIcons.bake`
## and kept as PNGs beside the photographed ones. Drawn on a 128 px square.

var kind := ""

const GRASS := Color(0.42, 0.62, 0.3)
const GRASS_DARK := Color(0.3, 0.47, 0.22)
const SOIL := Color(0.55, 0.4, 0.26)
const SOIL_DARK := Color(0.4, 0.28, 0.18)
const WATER := Color(0.3, 0.56, 0.75)
const WATER_LIGHT := Color(0.6, 0.8, 0.92)
const ARROW := Color(0.98, 0.86, 0.42)
const PAVING := Color(0.84, 0.78, 0.66)
const TARMAC := Color(0.27, 0.28, 0.3)
const LINE := Color(0.96, 0.82, 0.3)
const GRAVEL := Color(0.66, 0.6, 0.5)
const OUTLINE := Color(0.08, 0.08, 0.07, 0.85)

## The tools drawn as glyphs: [tool, arg] > picture id.
const IDS := {
	"select": "g_select", "raise": "g_raise", "lower": "g_lower", "flatten": "g_flatten",
	"pond": "g_pond", "grass": "g_grass", "path": "g_path", "road": "g_road",
	"track": "g_track", "bulldoze": "g_bulldoze",
}


func _ready() -> void:
	custom_minimum_size = Vector2(128, 128)
	size = custom_minimum_size


## Ground seen from the side: a curve of `n` points over x 8..120 by `top(x)`.
func _ground(top: Callable, water_y := -1.0) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var x := 8.0 + 112.0 * i / 24.0
		pts.append(Vector2(x, float(top.call(x))))
	if water_y > 0.0:
		var wp := PackedVector2Array([Vector2(8, water_y), Vector2(120, water_y), Vector2(120, 112), Vector2(8, 112)])
		draw_colored_polygon(wp, WATER)
		draw_line(Vector2(14, water_y + 1), Vector2(114, water_y + 1), WATER_LIGHT, 2.0)
	var soil := pts.duplicate()
	soil.append(Vector2(120, 112))
	soil.append(Vector2(8, 112))
	draw_colored_polygon(soil, SOIL)
	# Grass: the band along the top.
	var band := pts.duplicate()
	for i in range(pts.size() - 1, -1, -1):
		band.append(pts[i] + Vector2(0, 8))
	draw_colored_polygon(band, GRASS)
	draw_polyline(pts, GRASS_DARK.lightened(0.2), 2.0, true)
	for i in 6:
		var x := 18.0 + i * 18.0
		draw_line(Vector2(x, 96 + (i % 2) * 6), Vector2(x + 7, 96 + (i % 2) * 6), SOIL_DARK, 2.0)


func _arrow(from: Vector2, to: Vector2, width := 10.0) -> void:
	var d := (to - from).normalized()
	var side := Vector2(-d.y, d.x)
	var head := to - d * width * 1.6
	var shaft := PackedVector2Array([from + side * width * 0.35, head + side * width * 0.35, head - side * width * 0.35, from - side * width * 0.35])
	var tip := PackedVector2Array([to, head + side * width, head - side * width])
	for poly in [shaft, tip]:
		var outline: PackedVector2Array = poly.duplicate()
		outline.append(poly[0])
		draw_colored_polygon(poly, ARROW)
		draw_polyline(outline, OUTLINE, 2.0, true)


func _draw() -> void:
	match kind:
		"g_raise":
			_ground(func(x: float) -> float: return 92.0 - 46.0 * exp(-pow((x - 64.0) / 26.0, 2.0)))
			_arrow(Vector2(64, 40), Vector2(64, 8))
		"g_lower":
			_ground(func(x: float) -> float: return 58.0 + 36.0 * exp(-pow((x - 64.0) / 24.0, 2.0)))
			_arrow(Vector2(64, 14), Vector2(64, 50))
		"g_flatten":
			# Level ground: the hump that was cut away shown in outline above
			# it, the hollow that was filled in a lighter earth, arrows from
			# both toward the level.
			_ground(func(x: float) -> float: return 68.0)
			var hump := PackedVector2Array()
			for i in 19:
				var x := 8.0 + 60.0 * i / 18.0
				hump.append(Vector2(x, 68.0 - 32.0 * exp(-pow((x - 38.0) / 15.0, 2.0))))
			var ghost := hump.duplicate()
			ghost.append(Vector2(68, 68))
			ghost.append(Vector2(8, 68))
			draw_colored_polygon(ghost, Color(SOIL.lightened(0.4), 0.75))
			_dashed(hump, Color(1, 1, 1, 0.9))
			var hollow := PackedVector2Array()
			for i in 19:
				var x := 66.0 + 54.0 * i / 18.0
				hollow.append(Vector2(x, 76.0 + 26.0 * exp(-pow((x - 93.0) / 13.0, 2.0))))
			var fill := hollow.duplicate()
			fill.append(Vector2(120, 76))
			fill.append(Vector2(66, 76))
			draw_colored_polygon(fill, SOIL.lightened(0.4))
			_dashed(hollow, Color(1, 1, 1, 0.9))
			draw_dashed_line(Vector2(8, 66), Vector2(120, 66), ARROW, 3.0, 8.0)
			_arrow(Vector2(38, 6), Vector2(38, 42), 9.0)
			_arrow(Vector2(93, 120), Vector2(93, 86), 9.0)
		"g_pond":
			_ground(func(x: float) -> float: return 54.0 + 44.0 * exp(-pow((x - 64.0) / 28.0, 4.0)), 70.0)
			for i in 3:
				draw_arc(Vector2(64, 30), 8.0 + i * 9.0, PI * 1.15, PI * 1.85, 16, WATER_LIGHT, 3.0, true)
		"g_grass":
			# Fresh grass springing from bare earth: blades in two rows.
			draw_colored_polygon(PackedVector2Array([Vector2(8, 82), Vector2(120, 82), Vector2(120, 112), Vector2(8, 112)]), SOIL)
			for i in 6:
				var x := 18.0 + i * 18.0
				draw_line(Vector2(x, 96 + (i % 2) * 6), Vector2(x + 7, 96 + (i % 2) * 6), SOIL_DARK, 2.0)
			for row in 2:
				for i in 15:
					var x := 14.0 + i * 7.2 + row * 3.6
					var h := (26.0 + 30.0 * absf(sin(i * 1.7 + row * 0.9))) * (1.0 - 0.45 * pow(absf(x - 64.0) / 52.0, 2.0)) * (0.85 if row == 0 else 1.0)
					var lean := 7.0 * sin(i * 2.3 + row)
					var col := GRASS_DARK if row == 0 else GRASS.lightened(0.12)
					draw_colored_polygon(PackedVector2Array([Vector2(x - 3.5, 84), Vector2(x + 3.5, 84), Vector2(x + lean, 84 - h)]), col)
			draw_line(Vector2(8, 83), Vector2(120, 83), GRASS_DARK, 3.0)
		"g_path":
			_band(PAVING, Color(0.62, 0.56, 0.46), 30.0)
			for i in 7:
				var t := float(i) / 6.0
				var c := _curve(t)
				var n := _normal(t)
				draw_line(c - n * 14.0, c + n * 14.0, Color(0.6, 0.53, 0.42), 2.0, true)
		"g_road":
			_band(TARMAC, Color(0.9, 0.9, 0.88), 38.0)
			for i in 6:
				var a := _curve(i / 6.0 + 0.03)
				var b := _curve(i / 6.0 + 0.11)
				draw_line(a, b, LINE, 4.0, true)
		"g_track":
			_band(GRAVEL, Color(0.5, 0.45, 0.36), 34.0)
			for s in [-8.0, 8.0]:
				var pts := PackedVector2Array()
				for i in 21:
					pts.append(_curve(i / 20.0) + _normal(i / 20.0) * s)
				draw_polyline(pts, Color(0.42, 0.36, 0.28), 5.0, true)
			var crown := PackedVector2Array()
			for i in 21:
				crown.append(_curve(i / 20.0))
			draw_polyline(crown, GRASS, 3.0, true)
		"g_bulldoze":
			draw_rect(Rect2(30, 80, 76, 22), Color(0.15, 0.15, 0.15))
			for x in [38, 54, 70, 86, 98]:
				draw_circle(Vector2(x, 91), 7.0, Color(0.32, 0.32, 0.32))
			draw_rect(Rect2(40, 54, 50, 28), Color(0.95, 0.72, 0.16))
			draw_rect(Rect2(62, 32, 26, 24), Color(0.95, 0.72, 0.16))
			draw_rect(Rect2(66, 36, 18, 14), Color(0.55, 0.75, 0.85))
			draw_line(Vector2(46, 52), Vector2(46, 40), Color(0.2, 0.2, 0.2), 4.0)
			var blade := PackedVector2Array([Vector2(8, 56), Vector2(24, 56), Vector2(30, 66), Vector2(30, 104), Vector2(10, 104), Vector2(16, 82)])
			draw_colored_polygon(blade, Color(0.5, 0.5, 0.5))
			draw_polyline(PackedVector2Array([Vector2(8, 56), Vector2(24, 56), Vector2(30, 66), Vector2(30, 104), Vector2(10, 104), Vector2(16, 82), Vector2(8, 56)]), OUTLINE, 2.0, true)
			draw_line(Vector2(30, 76), Vector2(42, 68), Color(0.3, 0.3, 0.3), 5.0)
		"g_select":
			var p := PackedVector2Array([Vector2(36, 14), Vector2(36, 98), Vector2(56, 80), Vector2(70, 112), Vector2(84, 106), Vector2(70, 74), Vector2(96, 72)])
			draw_colored_polygon(p, Color(0.97, 0.97, 0.95))
			var o := p.duplicate()
			o.append(p[0])
			draw_polyline(o, OUTLINE, 3.0, true)


## A curve drawn in dashes.
func _dashed(pts: PackedVector2Array, col: Color) -> void:
	for i in range(0, pts.size() - 1, 2):
		draw_line(pts[i], pts[i + 1], col, 2.5, true)


## A path, road or track drawn from above: a band along a gentle S.
func _band(fill: Color, edge: Color, width: float) -> void:
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in 25:
		var t := i / 24.0
		left.append(_curve(t) + _normal(t) * width * 0.5)
		right.append(_curve(t) - _normal(t) * width * 0.5)
	var poly := left.duplicate()
	for i in range(right.size() - 1, -1, -1):
		poly.append(right[i])
	var patch := StyleBoxFlat.new()
	patch.bg_color = GRASS
	patch.set_corner_radius_all(18)
	draw_style_box(patch, Rect2(6, 6, 116, 116))
	draw_colored_polygon(poly, fill)
	draw_polyline(left, edge, 3.0, true)
	draw_polyline(right, edge, 3.0, true)


func _curve(t: float) -> Vector2:
	return Vector2(64.0 + 26.0 * sin(t * TAU * 0.75 - 0.4), 6.0 + 116.0 * t)


func _normal(t: float) -> Vector2:
	var d := (_curve(t + 0.01) - _curve(t - 0.01)).normalized()
	return Vector2(-d.y, d.x)
