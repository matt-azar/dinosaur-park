class_name Graph
extends Control
## A small line graph of the park's history (Game.history), drawn in code:
## one or two lines over the same days, each to its own scale (the first
## reads off the left edge, the second off the right), a legend above, the
## first and last day below, and a tick on each day the ticket price changed.
## Pointing at it reads out that day's figures.
##
##   var g := Graph.new()
##   g.setup(Game.history, [["guests", "Most guests at once", UiKit.LINE_A, "%d"],
##       ["rating", "Rating", UiKit.LINE_B, "%.1f"]])
##
## Two lines take UiKit.LINE_A and LINE_B, never two greens or teals: the
## Finances chart's profit and money lines could not be told apart (Matt,
## 2026-12-15). The top of each scale is written in ink beside a swatch of its
## line, on a patch of paper so no line runs through the figure.
##
## A line: [key in the rows, name, color, format, least top of the scale].
## A value below zero in a line whose key is "rating" is a day with no guests:
## the line breaks there.

const PAD_L := 6.0
const PAD_R := 6.0
const TOP := 22.0
const BOTTOM := 18.0
const BACK := UiKit.ROW_ODD
const GRID := Color(Palette.INK, 0.14)
const AXIS := Color(Palette.INK, 0.52)
const TEXT := UiKit.TEXT
const MARK := Palette.OCHRE_LIGHT
const LABEL_BACK := Color(Palette.PLATE_PAPER, 0.85)

var rows: Array = []
var lines: Array = []
## All lines on one scale, read off the left edge (the Reserve window's
## Ecosystem chart), instead of each to its own.
var shared := false
var _hover := -1


func setup(history: Array, series: Array) -> void:
	rows = history
	lines = series
	custom_minimum_size = Vector2(300, 150)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var k := _index_at((event as InputEventMouseMotion).position.x)
		if k != _hover:
			_hover = k
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover != -1:
		_hover = -1
		queue_redraw()


func _plot() -> Rect2:
	return Rect2(PAD_L, TOP, maxf(10.0, size.x - PAD_L - PAD_R), maxf(10.0, size.y - TOP - BOTTOM))


func _x(k: int, r: Rect2) -> float:
	return r.position.x + (r.size.x * 0.5 if rows.size() <= 1 else r.size.x * float(k) / float(rows.size() - 1))


func _index_at(px: float) -> int:
	if rows.is_empty():
		return -1
	var r := _plot()
	if rows.size() == 1:
		return 0
	return clampi(roundi((px - r.position.x) / r.size.x * float(rows.size() - 1)), 0, rows.size() - 1)


func _has(line: Array, k: int) -> bool:
	return not (String(line[0]) == "rating" and float(rows[k].get("rating", -1.0)) < 0.0)


## The scale of a line: [low, high], always holding zero.
func _range(line: Array) -> Vector2:
	var lo := 0.0
	var hi := float(line[4]) if line.size() > 4 else 1.0
	for k in rows.size():
		if _has(line, k):
			var v := float(rows[k].get(line[0], 0.0))
			lo = minf(lo, v)
			hi = maxf(hi, v)
	if hi - lo < 0.0001:
		hi = lo + 1.0
	return Vector2(lo, hi)


static func _fmt(line: Array, v: float) -> String:
	var f := String(line[3])
	if f == "$":
		return ("-$" if v < 0.0 else "$") + Hud.thousands(int(absf(v)))
	return f % (int(roundf(v)) if f.contains("d") else v)


func _draw() -> void:
	var font := get_theme_default_font()
	var fs := 13
	var r := _plot()
	draw_rect(Rect2(0, TOP - 4.0, size.x, r.size.y + 8.0), BACK)
	# Legend.
	var lx := PAD_L
	for line: Array in ([] if shared else lines):
		var col: Color = line[2]
		draw_rect(Rect2(lx, 6.0, 10.0, 10.0), col)
		var name := String(line[1])
		draw_string(font, Vector2(lx + 14.0, 16.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
		lx += 14.0 + font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 16.0
	if rows.is_empty():
		draw_string(font, Vector2(PAD_L + 4.0, r.position.y + r.size.y * 0.5 + 4.0), "Nothing yet: the first day's figures appear when it ends.", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
		return
	for g in 3:
		var gy := r.position.y + r.size.y * float(g) / 2.0
		draw_line(Vector2(r.position.x, gy), Vector2(r.end.x, gy), GRID, 1.0)
	# Days the ticket price changed.
	for k in range(1, rows.size()):
		if int(rows[k].get("fee", 0)) != int(rows[k - 1].get("fee", 0)):
			var mx := _x(k, r)
			draw_line(Vector2(mx, r.end.y), Vector2(mx, r.end.y - 7.0), MARK, 2.0)
	var tops: Array = []
	var common := Vector2(0.0, 1.0)
	if shared:
		for line: Array in lines:
			var lr := _range(line)
			common = Vector2(minf(common.x, lr.x), maxf(common.y, lr.y))
	for n in lines.size():
		var line: Array = lines[n]
		var col: Color = line[2]
		var range := common if shared else _range(line)
		var y_of := func(v: float) -> float:
			return r.end.y - (v - range.x) / (range.y - range.x) * r.size.y
		if range.x < 0.0:
			var zy: float = y_of.call(0.0)
			draw_line(Vector2(r.position.x, zy), Vector2(r.end.x, zy), AXIS, 1.0)
		var run := PackedVector2Array()
		for k in rows.size() + 1:
			if k < rows.size() and _has(line, k):
				run.append(Vector2(_x(k, r), y_of.call(float(rows[k].get(line[0], 0.0)))))
				continue
			if run.size() == 1:
				draw_circle(run[0], 2.5, col)
			elif run.size() > 1:
				draw_polyline(run, col, 2.0, true)
			run = PackedVector2Array()
		if not shared or n == 0:
			tops.append([_fmt(line, range.y), col])
		if _hover >= 0 and _hover < rows.size() and _has(line, _hover):
			draw_circle(Vector2(_x(_hover, r), y_of.call(float(rows[_hover].get(line[0], 0.0)))), 3.5, col)
	# The top of each line's scale, over the lines: the first at the left, the second at the right.
	for n in tops.size():
		var top: String = tops[n][0]
		var tw := font.get_string_size(top, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var key := 0.0 if shared else 12.0
		var w := tw + key + 6.0
		var at := Vector2(r.position.x + 2.0 if n == 0 else r.end.x - w - 2.0, r.position.y + 1.0)
		draw_rect(Rect2(at, Vector2(w, 15.0)), LABEL_BACK)
		if not shared:
			draw_rect(Rect2(at + Vector2(3.0, 4.0), Vector2(8.0, 8.0)), tops[n][1])
		draw_string(font, at + Vector2(3.0 + key, 12.0), top, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
	# Below: the first and last day, or the day pointed at with its figures.
	var by := size.y - 4.0
	if _hover >= 0 and _hover < rows.size():
		var hx := _x(_hover, r)
		draw_line(Vector2(hx, r.position.y), Vector2(hx, r.end.y), AXIS, 1.0)
		draw_string(font, Vector2(PAD_L, by), reading(_hover), HORIZONTAL_ALIGNMENT_LEFT, size.x - PAD_L, fs, UiKit.TEXT)
	else:
		draw_string(font, Vector2(PAD_L, by), "Day %d" % int(rows[0].get("day", 0)), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)
		var last := "Day %d" % int(rows[rows.size() - 1].get("day", 0))
		draw_string(font, Vector2(size.x - PAD_R - font.get_string_size(last, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, by), last, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)


## One day's figures in words: "Day 12: most guests at once 212, rating 3.8 (ticket $200)".
func reading(k: int) -> String:
	var bits: Array[String] = []
	for line: Array in lines:
		bits.append("%s %s" % [String(line[1]).to_lower(), _fmt(line, float(rows[k].get(line[0], 0.0))) if _has(line, k) else "none"])
	return "Day %d: %s (ticket $%d)" % [int(rows[k].get("day", 0)), ", ".join(bits), int(rows[k].get("fee", 0))]
