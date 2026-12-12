class_name BooksChart
extends Control
## A building's last days in its inspector (Building.days): a bar of income a
## day, green where the day made money and red where it lost it, a white tick
## at the day's running cost, a yellow line on the day the price changed, and
## the day under each bar. Pointing at a day reads out its figures.

const TOP := 4.0
const BOTTOM := 15.0
const GOOD := Color(0.35, 0.78, 0.42)
const BAD := Color(0.86, 0.36, 0.3)
const MARK := Color(1.0, 0.82, 0.35, 0.9)
const TEXT := Color(0.72, 0.76, 0.74)

var days: Array = []      # rows [income, customers, refusals, cost], oldest first
var last_day := 0         # the day of the newest row
var changed := -1         # the day the price last changed
var _hover := -1


func setup(rows: Array, newest: int, price_day: int) -> void:
	days = rows
	last_day = newest
	changed = price_day
	custom_minimum_size = Vector2(200, 74)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func _slot() -> float:
	return size.x / float(maxi(Building.DAYS_KEPT, days.size()))


func _day_of(k: int) -> int:
	return last_day - (days.size() - 1 - k)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var k := floori((event as InputEventMouseMotion).position.x / _slot())
		k = k if k >= 0 and k < days.size() else -1
		if k != _hover:
			_hover = k
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover != -1:
		_hover = -1
		queue_redraw()


func _get_tooltip(at: Vector2) -> String:
	var k := floori(at.x / _slot())
	if k < 0 or k >= days.size():
		return ""
	var row: Array = days[k]
	var d := _day_of(k)
	return "Day %d: income $%s, cost $%s, profit $%s\n%d sold, %d turned away by the price%s" % [d,
		Hud.thousands(int(row[0])), Hud.thousands(int(row[3])), Hud.thousands(int(row[0]) - int(row[3])), int(row[1]), int(row[2]),
		"\nThe price was changed this day." if d == changed else ""]


func _draw() -> void:
	var h := size.y - TOP - BOTTOM
	draw_rect(Rect2(0, TOP - 2.0, size.x, h + 4.0), Color(0, 0, 0, 0.25))
	var font := get_theme_default_font()
	if days.is_empty():
		draw_string(font, Vector2(6, TOP + h * 0.5 + 4.0), "Its days appear here after the first.", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT)
		return
	var most := 1.0
	for row: Array in days:
		most = maxf(most, maxf(float(row[0]), float(row[3])))
	var w := _slot()
	var bw := minf(w * 0.62, 30.0)
	for k in days.size():
		var row: Array = days[k]
		var x := w * (float(k) + 0.5)
		var inc := float(row[0])
		var cost := float(row[3])
		var bh := maxf(2.0, h * inc / most)
		var col := GOOD if inc >= cost else BAD
		if k == _hover:
			col = col.lightened(0.25)
		draw_rect(Rect2(x - bw * 0.5, TOP + h - bh, bw, bh), col)
		var cy := TOP + h - h * cost / most
		draw_line(Vector2(x - bw * 0.5 - 3.0, cy), Vector2(x + bw * 0.5 + 3.0, cy), Color(1, 1, 1, 0.85), 2.0)
		var d := _day_of(k)
		if d == changed:
			draw_line(Vector2(x - w * 0.5 + 1.0, TOP - 2.0), Vector2(x - w * 0.5 + 1.0, TOP + h + 2.0), MARK, 2.0)
		var label := str(d)
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2(x - tw * 0.5, size.y - 2.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TEXT if k != _hover else Color.WHITE)
