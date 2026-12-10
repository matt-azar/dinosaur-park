class_name MeasureView
extends Control
## What the Measure tool (B) shows on the screen: the distance between two
## points on the ground, the height of the ground above the sea and a compass.
## Drawn in code over the park, a child of the Hud; the line itself and its
## pins are the build tool's preview mesh (BuildTool._measure_line). It reads
## BuildTool.measure() and costs nothing while another tool is in hand.
##
## `look` chooses between the looks offered to Matt on 2026-12-10 (--measure=N):
## 0 a compass tape along the top with tags at the line, 1 a surveyor's card
## with a dial and the ground's profile, 2 everything on the ground itself.

const LOOKS := ["tape", "card", "ground"]
static var look := 1

const GOLD := Color(1.0, 0.86, 0.35)
const INK := Color(0.96, 0.96, 0.92)
const DIM := Color(0.72, 0.76, 0.74)
const RED := Color(0.95, 0.35, 0.28)
const DARK := Color(0.07, 0.09, 0.085, 0.88)
const POINTS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

var tool: BuildTool
var camera: Camera3D
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


func _process(_delta: float) -> void:
	var on := tool != null and tool.tool == "measure" and tool.is_processing()
	if on != visible:
		visible = on
	if on:
		queue_redraw()


# --- Figures ------------------------------------------------------------------

## "86.4 m", or "1,240 m" from a hundred metres.
static func metres(v: float) -> String:
	if absf(v) < 100.0:
		return "%.1f m" % v
	var n := roundi(absf(v))
	var s := str(n)
	if n >= 1000:
		s = "%d,%03d" % [n / 1000, n % 1000]
	return ("-" if v < 0.0 else "") + s + " m"


## "045°"
static func degrees(bearing: float) -> String:
	return "%03d°" % (roundi(rad_to_deg(bearing)) % 360)


## "north-east", the compass point of a bearing.
static func point_name(bearing: float) -> String:
	return ParkMap.compass(-sin(bearing), cos(bearing))


## "+3.2 m" or "level".
static func rise_text(rise: float) -> String:
	return "level" if absf(rise) < 0.05 else "%+.1f m" % rise


## The slope of a line as a percentage, signed.
static func grade(m: Dictionary) -> int:
	return roundi(float(m["rise"]) / maxf(float(m["run"]), 0.01) * 100.0) if float(m["run"]) > 0.5 else 0


## The way the camera looks over the ground: radians clockwise from north.
func heading() -> float:
	var f := -camera.global_basis.z
	if Vector2(f.x, f.z).length() < 0.05:
		f = camera.global_basis.y  # looking straight down: the top of the screen
	return BuildTool.bearing(f.x, f.z)


# --- Drawing helpers ----------------------------------------------------------

## Where a point of the world is on this control (the Hud is scaled).
func _screen(p: Vector3) -> Vector2:
	return get_global_transform().affine_inverse() * camera.unproject_position(p)


func _shows(p: Vector3) -> bool:
	return not camera.is_position_behind(p)


func _text(at: Vector2, s: String, size: int, col: Color, align := 0) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := at - Vector2(w * (0.5 if align == 1 else (1.0 if align == 2 else 0.0)), 0.0)
	draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.8))
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _box(r: Rect2, col := DARK, radius := 7) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	sb.border_color = Color(1, 1, 1, 0.09)
	sb.set_border_width_all(1)
	draw_style_box(sb, r)


## A dark tag of lines of text: [text, size, colour]. `anchor` is its top left
## corner, or with `centred` the middle of its top edge. Kept on the screen.
func _tag(anchor: Vector2, lines: Array, centred := false) -> Rect2:
	var w := 0.0
	var h := 8.0
	for l: Array in lines:
		w = maxf(w, _font.get_string_size(String(l[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(l[1])).x)
		h += int(l[1]) + 5.0
	var r := Rect2(anchor - Vector2((w + 18.0) * 0.5 if centred else 0.0, 0.0), Vector2(w + 18.0, h + 3.0))
	r.position = r.position.clamp(Vector2(6, 6), size - r.size - Vector2(6, 6))
	_box(r)
	var y := r.position.y + 6.0
	for l: Array in lines:
		y += int(l[1])
		draw_string(_font, Vector2(r.position.x + 9.0, y), String(l[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(l[1]), l[2])
		y += 5.0
	return r


func _draw() -> void:
	if tool == null or camera == null:
		return
	_font = get_theme_default_font()
	var m := tool.measure()
	match look:
		0: _draw_tape(m)
		1: _draw_card(m)
		_: _draw_ground(m)


func _pointer_at() -> Vector2:
	return _screen(tool.pointer_point())


func _summary(m: Dictionary) -> String:
	return "%s   %s %s" % ["Level" if absf(float(m["rise"])) < 0.05 else "%s %s  (%d%%)" % ["Rise" if float(m["rise"]) > 0.0 else "Fall", metres(absf(float(m["rise"]))), absi(grade(m))],
		degrees(m["bearing"]), point_name(m["bearing"])]


# --- Look 0: a compass tape and tags at the line --------------------------------

const TAPE_W := 560.0
const TAPE_H := 38.0
const TAPE_SPAN := 140.0   # degrees across the tape

func _draw_tape(m: Dictionary) -> void:
	var head := rad_to_deg(heading())
	var r := Rect2((size.x - TAPE_W) * 0.5, 10.0, TAPE_W, TAPE_H)
	_box(r)
	var mid := r.position.x + TAPE_W * 0.5
	var per := TAPE_W / TAPE_SPAN
	for deg in range(0, 360, 5):
		var off := wrapf(deg - head, -180.0, 180.0)
		if absf(off) > TAPE_SPAN * 0.5 - 3.0:
			continue
		var x := mid + off * per
		var fade := clampf((TAPE_SPAN * 0.5 - absf(off)) / 12.0, 0.0, 1.0)
		if deg % 45 == 0:
			var name: String = POINTS[deg / 45]
			var col := RED if deg == 0 else INK
			col.a = fade
			var w := _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
			draw_string(_font, Vector2(x - w * 0.5, r.position.y + 21.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, col)
			draw_line(Vector2(x, r.end.y - 9.0), Vector2(x, r.end.y - 2.0), col, 2.0)
		elif deg % 15 == 0:
			var s := str(deg)
			var w2 := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			draw_string(_font, Vector2(x - w2 * 0.5, r.position.y + 18.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(DIM, fade))
			draw_line(Vector2(x, r.end.y - 8.0), Vector2(x, r.end.y - 2.0), Color(DIM, fade), 1.0)
		else:
			draw_line(Vector2(x, r.end.y - 5.0), Vector2(x, r.end.y - 2.0), Color(DIM, fade * 0.7), 1.0)
	# The way the view faces: a caret under the middle of the tape.
	draw_colored_polygon(PackedVector2Array([Vector2(mid - 6.0, r.end.y + 7.0), Vector2(mid + 6.0, r.end.y + 7.0), Vector2(mid, r.end.y - 1.0)]), INK)
	# The line's own bearing rides on the tape as a gold mark.
	if not m.is_empty() and float(m["run"]) > 0.5:
		var off2 := wrapf(rad_to_deg(m["bearing"]) - head, -180.0, 180.0)
		var edge := TAPE_SPAN * 0.5 - 4.0
		var x2 := mid + clampf(off2, -edge, edge) * per
		var y2 := r.position.y - 1.0
		if absf(off2) <= edge:
			draw_colored_polygon(PackedVector2Array([Vector2(x2 - 7.0, y2 - 2.0), Vector2(x2 + 7.0, y2 - 2.0), Vector2(x2, y2 + 9.0)]), GOLD)
			draw_line(Vector2(x2, y2 + 8.0), Vector2(x2, r.end.y - 2.0), Color(GOLD, 0.55), 1.5)
		else:
			var d := signf(off2)
			var yy := r.position.y + TAPE_H * 0.5
			draw_colored_polygon(PackedVector2Array([Vector2(x2 - d * 4.0, yy - 7.0), Vector2(x2 - d * 4.0, yy + 7.0), Vector2(x2 + d * 6.0, yy)]), GOLD)
	_text(Vector2(mid, r.end.y + 24.0), "Facing %s %s" % [point_name(heading()), degrees(heading())], 13, DIM, 1)
	# At the pointer: how high the ground is there.
	var h := tool.pointer_height()
	if m.is_empty():
		if not is_nan(h):
			_tag(_pointer_at() + Vector2(18, 14), [["Elevation %s" % metres(h), 15, INK]])
		return
	var a: Vector3 = m["a"]
	var b: Vector3 = m["b"]
	if _shows(a):
		_tag(_screen(a) + Vector2(-20, 16), [["A   %s" % metres(a.y - Game.WATER_LEVEL), 13, DIM]], true)
	if _shows(b):
		_tag(_screen(b) + Vector2(22, -30), [
			[metres(m["run"]), 24, GOLD],
			[_summary(m), 13, INK],
			["B   elevation %s" % metres(b.y - Game.WATER_LEVEL), 13, DIM]])
	if bool(m["set"]) and not is_nan(h) and tool.pointer_point().distance_to(b) > 2.0:
		_tag(_pointer_at() + Vector2(18, 14), [["Elevation %s" % metres(h), 13, DIM]])


# --- Look 1: a surveyor's card with a dial and the ground's profile -------------

const CARD_W := 300.0

func _draw_card(m: Dictionary) -> void:
	var has := not m.is_empty() and float(m["run"]) > 0.5
	var card := Rect2(size.x - CARD_W - 16.0, 64.0, CARD_W, 312.0 if has else 176.0)
	_box(card, Color(0.07, 0.09, 0.085, 0.92), 9)
	var x := card.position.x + 14.0
	var y := card.position.y
	draw_string(_font, Vector2(x, y + 24.0), "Measure", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, INK)
	draw_string(_font, Vector2(card.end.x - 14.0 - _font.get_string_size("B", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, y + 23.0), "B", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM)
	# The dial: north turns with the view, the gold needle is the line.
	var c := Vector2(x + 58.0, y + 100.0)
	var rad := 52.0
	draw_circle(c, rad, Color(0, 0, 0, 0.35))
	draw_arc(c, rad, 0.0, TAU, 64, Color(1, 1, 1, 0.25), 1.5, true)
	var head := heading()
	for i in 24:
		var ang := TAU * i / 24.0 - head
		var dir := Vector2(sin(ang), -cos(ang))
		var long := i % 3 == 0
		draw_line(c + dir * (rad - (8.0 if long else 4.0)), c + dir * (rad - 1.0), Color(DIM, 0.9 if long else 0.5), 1.5 if long else 1.0, true)
		if i % 6 == 0:
			var name: String = POINTS[i / 3]
			var col := RED if i == 0 else INK
			var w := _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(_font, c + dir * (rad - 19.0) + Vector2(-w * 0.5, 5.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
	if has:
		var ang2 := float(m["bearing"]) - head
		var d2 := Vector2(sin(ang2), -cos(ang2))
		var side := Vector2(-d2.y, d2.x)
		draw_line(c - d2 * 14.0, c + d2 * (rad - 12.0), GOLD, 2.5, true)
		draw_colored_polygon(PackedVector2Array([c + d2 * (rad - 3.0), c + d2 * (rad - 15.0) + side * 5.5, c + d2 * (rad - 15.0) - side * 5.5]), GOLD)
	draw_circle(c, 3.0, INK)
	# Figures to the right of the dial.
	var fx := x + 128.0
	var h := tool.pointer_height()
	if has:
		draw_string(_font, Vector2(fx, y + 62.0), "Distance", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
		draw_string(_font, Vector2(fx, y + 90.0), metres(m["run"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, GOLD)
		draw_string(_font, Vector2(fx, y + 112.0), "Bearing", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
		draw_string(_font, Vector2(fx, y + 130.0), "%s %s" % [degrees(m["bearing"]), point_name(m["bearing"])], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK)
		draw_string(_font, Vector2(fx, y + 150.0), "Rise", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
		draw_string(_font, Vector2(fx + 34.0, y + 150.0), "%s  (%d%%)" % [rise_text(m["rise"]), grade(m)], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK)
	else:
		draw_string(_font, Vector2(fx, y + 62.0), "Facing", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
		draw_string(_font, Vector2(fx, y + 82.0), "%s %s" % [degrees(head), point_name(head)], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK)
		draw_string(_font, Vector2(fx, y + 108.0), "Elevation here", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
		draw_string(_font, Vector2(fx, y + 136.0), "-" if is_nan(h) else metres(h), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, GOLD)
	if not has:
		return
	# The ground along the line, from A to B, against the sea.
	var a: Vector3 = m["a"]
	var b: Vector3 = m["b"]
	var g := Rect2(x, y + 178.0, CARD_W - 28.0, 84.0)
	draw_rect(g, Color(0, 0, 0, 0.3))
	var n := 64
	var hs := PackedFloat32Array()
	var low := 0.0
	var high := 1.0
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		var v := BuildTool.surface_y(p.x, p.z) - Game.WATER_LEVEL
		hs.append(v)
		low = minf(low, v)
		high = maxf(high, v)
	var span := maxf(high - low, 2.0) * 1.15
	var poly := PackedVector2Array()
	var line := PackedVector2Array()
	for i in n + 1:
		var pt := Vector2(g.position.x + g.size.x * i / n, g.end.y - 3.0 - (hs[i] - low) / span * (g.size.y - 8.0))
		line.append(pt)
		poly.append(pt)
	poly.append(Vector2(g.end.x, g.end.y))
	poly.append(Vector2(g.position.x, g.end.y))
	draw_colored_polygon(poly, Color(0.45, 0.62, 0.38, 0.55))
	draw_polyline(line, Color(0.8, 0.92, 0.7), 1.5, true)
	draw_dashed_line(line[0], line[n], Color(GOLD, 0.8), 1.5, 5.0)
	draw_circle(line[0], 3.5, GOLD)
	draw_circle(line[n], 3.5, GOLD)
	draw_string(_font, Vector2(g.position.x + 4.0, g.position.y + 13.0), "high %s" % metres(high), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, DIM)
	draw_string(_font, Vector2(g.position.x, g.end.y + 16.0), "A  %s" % metres(hs[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK)
	var bt := "B  %s" % metres(hs[n])
	draw_string(_font, Vector2(g.end.x - _font.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, g.end.y + 16.0), bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK)
	draw_string(_font, Vector2(x, card.end.y - 12.0), "Pointer elevation  %s" % ("-" if is_nan(h) else metres(h)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DIM)
	if _shows(a):
		_text(_screen(a) + Vector2(0, -18), "A", 16, INK, 1)
	if _shows(b):
		_text(_screen(b) + Vector2(0, -18), "B", 16, INK, 1)


# --- Look 2: everything on the ground -------------------------------------------

func _draw_ground(m: Dictionary) -> void:
	var h := tool.pointer_height()
	var centre := tool.pointer_point()
	if not m.is_empty():
		centre = m["a"]
	elif is_nan(h):
		return
	# A compass ring lying on the ground round the first point (or the pointer).
	var eye := camera.global_position
	var rad := clampf(eye.distance_to(centre) * 0.085, 1.5, 60.0)
	var y := centre.y + 0.3
	var ring := PackedVector2Array()
	var ok := true
	for i in 73:
		var ang := TAU * i / 72.0
		var p := centre + Vector3(-sin(ang), 0.0, cos(ang)) * rad
		p.y = y
		ok = ok and _shows(p)
		ring.append(_screen(p))
	if ok:
		draw_polyline(ring, Color(0, 0, 0, 0.45), 4.0, true)
		draw_polyline(ring, Color(INK, 0.9), 1.6, true)
		for i in 16:
			var ang2 := TAU * i / 16.0
			var dir := Vector3(-sin(ang2), 0.0, cos(ang2))
			var inner := centre + dir * rad * (0.86 if i % 2 == 0 else 0.93)
			var outer := centre + dir * rad
			inner.y = y
			outer.y = y
			var col := RED if i == 0 else Color(INK, 0.9)
			draw_line(_screen(inner), _screen(outer), col, 3.0 if i == 0 else 1.6, true)
			if i % 4 == 0:
				var at := centre + dir * rad * 1.17
				at.y = y
				_text(_screen(at) + Vector2(0, 6), POINTS[i / 2], 17 if i == 0 else 14, RED if i == 0 else INK, 1)
	if m.is_empty():
		_text(_pointer_at() + Vector2(0, -16), metres(h), 17, GOLD, 1)
		return
	var a: Vector3 = m["a"]
	var b: Vector3 = m["b"]
	if _shows(a):
		_text(_screen(a) + Vector2(0, -22), metres(a.y - Game.WATER_LEVEL), 14, INK, 1)
	if _shows(b):
		_text(_screen(b) + Vector2(0, -22), metres(b.y - Game.WATER_LEVEL), 14, INK, 1)
	if float(m["run"]) > 0.5:
		var mid := a.lerp(b, 0.5)
		mid.y = BuildTool.surface_y(mid.x, mid.z)
		if _shows(mid):
			var at2 := _screen(mid)
			var big := metres(m["run"])
			var small := "%s   %s" % [rise_text(m["rise"]), degrees(m["bearing"])]
			var w := maxf(_font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x, _font.get_string_size(small, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x) + 22.0
			var pill := Rect2(at2 - Vector2(w * 0.5, 62.0), Vector2(w, 50.0))
			_box(pill, DARK, 12)
			draw_line(at2 - Vector2(0, 12.0), at2, Color(0, 0, 0, 0.6), 2.0)
			var bw := _font.get_string_size(big, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
			draw_string(_font, Vector2(at2.x - bw * 0.5, pill.position.y + 25.0), big, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, GOLD)
			var sw := _font.get_string_size(small, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			draw_string(_font, Vector2(at2.x - sw * 0.5, pill.position.y + 43.0), small, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK)
	if bool(m["set"]) and not is_nan(h) and tool.pointer_point().distance_to(b) > 2.0:
		_text(_pointer_at() + Vector2(0, -16), metres(h), 14, DIM, 1)
