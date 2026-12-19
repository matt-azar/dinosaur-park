extends Node
## Records every visible element of 0.3.1's interface in each view, for the
## interface comparison with the Zig game (tools/uidiff/README.md).
##
## tools/uidiff/godot.py copies the archived 0.3.1 project into a scratch
## folder, adds this file as scripts/uidiff_record.gd and starts it from
## main.gd with --uidiff. For each view in VIEWS it goes back to the plain park
## view, opens the window, tab, flyout or inspector, pauses the clock, moves
## the pointer off the interface, waits a few frames and walks every visible
## Control. One JSON line per element, in window pixels:
##   UIDIFF<TAB>{"view": ..., "kind": "box"|"plate"|"text"|"icon"|"button"|"custom"|..., ...}
## and, with --uidiff-shots=DIR, a picture of the interface alone over flat gray.

var main: Node
var hud: Node
var rig: Node
var bt: Node
var shots := ""
var order := 0
var ts: TextServer

const GRAY := Color(0.5, 0.5, 0.5)

## The views, by the names the Zig test gives them (src/integration/ui_diff_test.zig).
const VIEWS := [
	"hud",
	"window.park", "window.dinosaurs", "window.paleontology.species", "window.paleontology.studies",
	"window.paleontology.digs", "window.paleontology.advice", "window.engineering", "window.finances",
	"window.feedback", "window.goals.objectives", "window.goals.story", "window.journal",
	"window.notices", "window.staff", "window.manager", "window.marketing", "window.awards",
	"menu.game", "menu.graphics", "menu.interface", "menu.sound", "menu.controls", "menu.sandbox", "menu.achievements",
	"build.terrain", "build.paths", "build.roads", "build.amenities", "build.attractions",
	"build.operations", "build.staff", "build.bulldoze",
	"inspect.dinosaur", "inspect.guest", "inspect.building", "inspect.fence", "inspect.stock",
]

const WINDOWS := {"park": "park", "dinosaurs": "dinos", "paleontology": "research", "engineering": "engineering",
	"finances": "finances", "feedback": "feedback", "goals": "goals", "journal": "journal", "notices": "notices",
	"staff": "staff", "manager": "manager", "marketing": "marketing", "awards": "awards"}
const PALEO_TABS := {"species": 0, "studies": 1, "digs": 2, "advice": 3}
const GOALS_TABS := {"objectives": 0, "story": 1}
const MENU_TABS := ["game", "graphics", "interface", "sound", "controls", "sandbox", "achievements"]
const CATEGORIES := ["inspect", "terrain", "paths", "roads", "amenities", "attractions", "operations", "staff", "bulldoze"]


func _ready() -> void:
	main = get_parent()
	ts = TextServerManager.get_primary_interface()
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	await _frames(20)
	rig = main.rig
	bt = main.build_tool
	hud = main.hud
	shots = String(main._args.get("uidiff-shots", ""))
	# Only the interface: the world is not drawn, and pictures show it over flat gray.
	get_viewport().disable_3d = true
	if shots != "":
		var back := CanvasLayer.new()
		back.layer = -100
		var gray := ColorRect.new()
		gray.color = GRAY
		gray.set_anchors_preset(Control.PRESET_FULL_RECT)
		gray.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.add_child(gray)
		add_child(back)
	var only := String(main._args.get("uidiff", ""))
	var size := get_viewport().get_visible_rect().size
	print("UIDIFF-INFO window %dx%d ui_scale %s" % [size.x, size.y, Settings.ui_scale])
	for view: String in VIEWS:
		if only not in ["", "true"] and not Array(only.split(",")).any(func(o: String) -> bool: return view.begins_with(o)):
			continue
		await _reset()
		var ok: bool = await _enter(view)
		Game.speed = 0.0
		_pointer_away()
		await _frames(4)
		if not ok:
			print("UIDIFF\t" + JSON.stringify({"view": view, "kind": "FAILED"}))
			continue
		order = 0
		for node in get_tree().root.get_children():
			_walk(node, view, 0, Rect2(Vector2.ZERO, size))
		if shots != "":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(shots.path_join(view + ".png"))
	print("UIDIFF DONE")
	get_tree().quit()


func _pointer_away() -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = Vector2(-50, -50)
	ev.global_position = ev.position
	get_viewport().push_input(ev)


## Back to the plain park view: nothing open, the inspect tool, normal speed.
func _reset() -> void:
	if main.menu != null and main.menu.is_open():
		main.menu.close()
	if String(hud._window_kind) != "":
		hud._toggle_window(hud._window_kind)
	if rig.walking():
		rig._set_mode("orbit")
	Game.select(null)
	bt.set_tool("select")
	hud._show_category(0)
	Game.set_speed(1.0)
	await _frames(3)


func _enter(view: String) -> bool:
	var parts := view.split(".")
	match parts[0]:
		"hud":
			return true
		"window":
			var kind: String = WINDOWS.get(parts[1], "")
			if kind == "":
				return false
			if parts.size() > 2:
				if kind == "research":
					hud.paleo_tab = PALEO_TABS[parts[2]]
				elif kind == "goals":
					hud.goals_tab = GOALS_TABS[parts[2]]
			hud.open_window(kind)
			await _frames(3)
			return hud._window_kind == kind
		"menu":
			main.menu.open(MENU_TABS.find(parts[1]))
			await _frames(3)
			return main.menu.is_open()
		"build":
			var i := CATEGORIES.find(parts[1])
			hud._on_category(i)
			await _frames(3)
			return hud._shown_category == i
		"inspect":
			var obj: Object = _pick(parts[1])
			if obj == null:
				return false
			Game.select(obj)
			await _frames(3)
			return hud._info.visible
	return false


## The first thing of each kind, by the same rule as the Zig test.
func _pick(kind: String) -> Object:
	match kind:
		"dinosaur":
			var best: Dinosaur = null
			var best_num := 1 << 30
			for d in Game.dinosaurs:
				if is_instance_valid(d) and not d.dead and int(d.number) < best_num:
					best_num = int(d.number)
					best = d
			return best
		"guest":
			var best: Visitor = null
			var best_num := 1 << 30
			for v in Game.visitors:
				if is_instance_valid(v) and not v.hidden and int(v._n) < best_num:
					best_num = int(v._n)
					best = v
			return best
		"building":
			var best: Building = null
			var best_key := 1 << 30
			for b in Game.buildings:
				if is_instance_valid(b) and b.type == "restaurant" and not b.broken:
					var key := b.origin.y * 10000 + b.origin.x
					if key < best_key:
						best_key = key
						best = b
			return best
		"fence":
			var m: ParkMap = Game.map
			for i in m.fence_h.size():
				if m.fence_h[i] > 0.0:
					return FencePart.new(Vector3i(i % m.n, i / m.n, 0))
		"stock":
			var best_goat: Stock = null
			var best_goat_num := 1 << 30
			var best_any: Stock = null
			var best_any_num := 1 << 30
			for a in Game.livestock.animals:
				if not is_instance_valid(a) or a.dead:
					continue
				var num := int(a.number)
				if a.kind == "goat" and num < best_goat_num:
					best_goat_num = num
					best_goat = a
				if num < best_any_num:
					best_any_num = num
					best_any = a
			return best_goat if best_goat != null else best_any
	return null


# --- the walk ---------------------------------------------------------------

func _walk(node: Node, view: String, layer: int, clip: Rect2) -> void:
	if node is CanvasLayer:
		if not (node as CanvasLayer).visible:
			return
		layer = (node as CanvasLayer).layer
	elif node is Control:
		var c := node as Control
		if not c.is_visible_in_tree():
			return
		var rect := _screen_rect(c)
		if c.clip_contents:
			clip = clip.intersection(rect)
		if _alpha(c) > 0.01 and rect.intersects(clip):
			_record(c, view, layer, rect, clip)
	elif node is Viewport and node != get_tree().root:
		return
	elif node is CanvasItem and not (node as CanvasItem).visible:
		return
	for child in node.get_children():
		_walk(child, view, layer, clip)


func _screen_rect(c: Control) -> Rect2:
	var xf := c.get_global_transform_with_canvas()
	return xf * Rect2(Vector2.ZERO, c.size)


func _scale(c: Control) -> float:
	return c.get_global_transform_with_canvas().get_scale().x


func _alpha(c: CanvasItem) -> float:
	var a := c.self_modulate.a
	var n: Node = c
	while n is CanvasItem:
		a *= (n as CanvasItem).modulate.a
		n = n.get_parent()
	return a


func _tint(c: CanvasItem) -> Color:
	var m := c.self_modulate
	var n: Node = c
	while n is CanvasItem:
		m *= (n as CanvasItem).modulate
		n = n.get_parent()
	return m


func _hex(col: Color) -> String:
	return "#" + col.to_html(false)


func _base(c: Control, view: String, kind: String, layer: int, r: Rect2, clip: Rect2) -> Dictionary:
	order += 1
	var d := {"view": view, "kind": kind, "path": _path(c), "cls": _cls(c),
		"x": snappedf(r.position.x, 0.01), "y": snappedf(r.position.y, 0.01),
		"w": snappedf(r.size.x, 0.01), "h": snappedf(r.size.y, 0.01), "z": layer * 100000 + order}
	if not clip.encloses(r):
		d["clip"] = [snappedf(clip.position.x, 0.01), snappedf(clip.position.y, 0.01), snappedf(clip.size.x, 0.01), snappedf(clip.size.y, 0.01)]
	return d


func _emit(d: Dictionary) -> void:
	print("UIDIFF\t" + JSON.stringify(d))


func _cls(c: Control) -> String:
	var s: Script = c.get_script()
	if s != null and s.get_global_name() != &"":
		return String(s.get_global_name())
	return c.get_class()


## A readable path: class or name per level below the HUD root.
func _path(c: Control) -> String:
	var bits: Array[String] = []
	var n: Node = c
	while n != null and n is Control:
		var label := String(n.name)
		if label.begins_with("@"):
			label = _cls(n as Control)
		bits.push_front(label)
		n = n.get_parent()
	return "/".join(bits)


func _record(c: Control, view: String, layer: int, r: Rect2, clip: Rect2) -> void:
	var s := _scale(c)
	# The box behind the control.
	var style := _stylebox(c)
	if style != null:
		_box(c, view, layer, r, clip, style)
	if c is TabContainer:
		_tabs(c as TabContainer, view, layer, clip)
	if c is Button:
		var b := c as Button
		var d := _base(c, view, "button", layer, r, clip)
		d["text"] = b.text
		d["pressed"] = b.button_pressed
		d["disabled"] = b.disabled
		d["toggle"] = b.toggle_mode
		_emit(d)
		if b.icon != null:
			_button_icon(b, view, layer, r, clip, s)
		if b.text != "" and not (c is CheckBox or c is CheckButton):
			_button_text(b, view, layer, r, clip, s)
		elif b.text != "":
			_button_text(b, view, layer, r, clip, s)
	elif c is Label:
		_label(c as Label, view, layer, r, clip, s)
	elif c is RichTextLabel:
		_rich(c as RichTextLabel, view, layer, r, clip, s)
	elif c is LineEdit:
		_line_edit(c as LineEdit, view, layer, r, clip, s)
	elif c is TextureRect:
		var t := c as TextureRect
		if t.texture != null:
			var d := _base(c, view, "icon", layer, r, clip)
			d["texture"] = _texture_name(t.texture)
			d["tint"] = _hex(_tint(c))
			_emit(d)
	elif c is ColorRect:
		var d := _base(c, view, "box", layer, r, clip)
		var col := (c as ColorRect).color * _tint(c)
		d["fill"] = _hex(col)
		d["fill_a"] = snappedf(col.a, 0.001)
		d["src"] = "ColorRect"
		_emit(d)
	elif c is ProgressBar or c is Range:
		var d := _base(c, view, "range", layer, r, clip)
		var rg := c as Range
		d["value"] = snappedf(inverse_lerp(rg.min_value, rg.max_value, rg.value) if rg.max_value > rg.min_value else 0.0, 0.001)
		_emit(d)
	# Anything that draws itself: the minimap, charts, portraits, meters.
	var script: Script = c.get_script()
	if script != null and c.has_method("_draw"):
		var d := _base(c, view, "custom", layer, r, clip)
		_emit(d)


func _stylebox(c: Control) -> StyleBox:
	var name := ""
	if c is Button:
		var b := c as Button
		if b.flat:
			return null
		if b.disabled:
			name = "disabled"
		elif b.button_pressed:
			name = "pressed"
		else:
			name = "normal"
	elif c is PanelContainer or c is Panel:
		name = "panel"
	elif c is LineEdit:
		name = "read_only" if not (c as LineEdit).editable else "normal"
	elif c is TabContainer:
		name = "panel"
	elif c is ProgressBar:
		name = "background"
	elif c is Label:
		name = "normal"
	else:
		return null
	if not c.has_theme_stylebox(name):
		return null
	var st := c.get_theme_stylebox(name)
	if st == null or st is StyleBoxEmpty:
		return null
	return st


func _box(c: Control, view: String, layer: int, r: Rect2, clip: Rect2, st: StyleBox) -> void:
	var a := _alpha(c)
	var d := _base(c, view, "box", layer, r, clip)
	d["style"] = st.get_class() if st.get_script() == null else "Plate"
	d["margin"] = [st.content_margin_left, st.content_margin_top, st.content_margin_right, st.content_margin_bottom]
	var flat: StyleBoxFlat = null
	if st is StyleBoxFlat:
		flat = st
	elif "_sheet" in st:
		# hud.gd's Plate: an ochre rule with the sand hairline and paper inside it.
		d["kind"] = "plate"
		var sheet: StyleBoxFlat = st.get("_sheet")
		var rule: StyleBoxFlat = st.get("_rule")
		d["fill"] = _hex(sheet.bg_color)
		d["fill_a"] = snappedf(sheet.bg_color.a * a, 0.001)
		d["border"] = [1, 1, 1, 1]
		d["border_color"] = _hex(rule.border_color)
		d["inner_border_color"] = _hex(sheet.border_color)
		d["radius"] = [rule.corner_radius_top_left, rule.corner_radius_top_right, rule.corner_radius_bottom_right, rule.corner_radius_bottom_left]
		_emit(d)
		return
	elif st is StyleBoxTexture:
		d["texture"] = _texture_name((st as StyleBoxTexture).texture)
		_emit(d)
		return
	else:
		d["style"] = "other:" + st.get_class()
		_emit(d)
		return
	if flat.draw_center and flat.bg_color.a > 0:
		d["fill"] = _hex(flat.bg_color)
		d["fill_a"] = snappedf(flat.bg_color.a * a, 0.001)
	if flat.border_width_left + flat.border_width_top + flat.border_width_right + flat.border_width_bottom > 0 and flat.border_color.a > 0:
		d["border"] = [flat.border_width_left, flat.border_width_top, flat.border_width_right, flat.border_width_bottom]
		d["border_color"] = _hex(flat.border_color)
		d["border_a"] = snappedf(flat.border_color.a * a, 0.001)
	d["radius"] = [flat.corner_radius_top_left, flat.corner_radius_top_right, flat.corner_radius_bottom_right, flat.corner_radius_bottom_left]
	if flat.shadow_size > 0 and flat.shadow_color.a > 0:
		d["shadow"] = [flat.shadow_size, flat.shadow_offset.x, flat.shadow_offset.y, _hex(flat.shadow_color), snappedf(flat.shadow_color.a, 0.001)]
	if flat.expand_margin_left + flat.expand_margin_top + flat.expand_margin_right + flat.expand_margin_bottom > 0:
		d["expand"] = [flat.expand_margin_left, flat.expand_margin_top, flat.expand_margin_right, flat.expand_margin_bottom]
	if not d.has("fill") and not d.has("border"):
		return
	_emit(d)


func _tabs(tc: TabContainer, view: String, layer: int, clip: Rect2) -> void:
	var bar := tc.get_tab_bar()
	var xf := bar.get_global_transform_with_canvas()
	var font := bar.get_theme_font("font")
	var size := bar.get_theme_font_size("font_size")
	for i in bar.tab_count:
		var r := xf * bar.get_tab_rect(i)
		var selected := i == bar.current_tab
		var st := bar.get_theme_stylebox("tab_selected" if selected else "tab_unselected")
		if st != null and not (st is StyleBoxEmpty):
			_box(bar, view, layer, r, clip, st)
		var col := bar.get_theme_color("font_selected_color" if selected else "font_unselected_color")
		var text := bar.get_tab_title(i)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var s := xf.get_scale().x
		var y := r.position.y + (r.size.y - (font.get_ascent(size) + font.get_descent(size)) * s) / 2 + font.get_ascent(size) * s
		_text(bar, view, layer, clip, text, r.position.x + (r.size.x - w * s) / 2, y, size * s, font, col, "tab")


func _font_name(font: Font) -> String:
	var f := font
	var weight := 400
	if f is FontVariation:
		var fv := f as FontVariation
		weight = int(fv.variation_opentype.get(0x77676874, 400))
		f = fv.base_font
	var path := f.resource_path.get_file().get_basename() if f != null else "default"
	return "%s-%d" % [path, weight]


func _text(c: Control, view: String, layer: int, clip: Rect2, text: String, x: float, base: float, em: float, font: Font, col: Color, how: String, extra := {}) -> void:
	if text.strip_edges() == "":
		return
	order += 1
	var d := {"view": view, "kind": "text", "path": _path(c), "cls": _cls(c), "text": text,
		"x": snappedf(x, 0.01), "base": snappedf(base, 0.01), "em": snappedf(em, 0.01),
		"font": _font_name(font), "color": _hex(col), "alpha": snappedf(col.a * _alpha(c), 0.001),
		"how": how, "z": layer * 100000 + order}
	d["w"] = snappedf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(em / maxf(_scale(c), 0.001)))).x * _scale(c), 0.01)
	if not clip.has_point(Vector2(x + 1, base - 1)):
		d["clipped"] = true
	for k in extra:
		d[k] = extra[k]
	_emit(d)


func _label(l: Label, view: String, layer: int, r: Rect2, clip: Rect2, s: float) -> void:
	var text := l.text
	if l.uppercase:
		text = text.to_upper()
	if text.strip_edges() == "":
		return
	var font := l.get_theme_font("font")
	var size := l.get_theme_font_size("font_size")
	var col := l.get_theme_color("font_color")
	var xf := l.get_global_transform_with_canvas()
	var ascent := font.get_ascent(size)
	var extra := {}
	var outline := l.get_theme_constant("outline_size")
	if outline > 0:
		extra["outline"] = [outline, _hex(l.get_theme_color("font_outline_color"))]
	if l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
		extra["overrun"] = true
	extra["align"] = ["left", "center", "right", "fill"][l.horizontal_alignment]
	# One line per run of characters on the same row (wrapped lines are separate draws in the Zig game).
	var line := ""
	var line_x := 0.0
	var line_y := -1.0
	for i in text.length():
		var b := l.get_character_bounds(i)
		var ch := text[i]
		if b.size.x <= 0 and b.size.y <= 0:
			if ch == "\n" and line != "":
				_text(l, view, layer, clip, line.strip_edges(false, true), (xf * Vector2(line_x, 0)).x, (xf * Vector2(0, line_y + ascent)).y, size * s, font, col, "label", extra)
				line = ""
				line_y = -1.0
			continue
		if line_y >= 0 and absf(b.position.y - line_y) > 0.5:
			_text(l, view, layer, clip, line.strip_edges(false, true), (xf * Vector2(line_x, 0)).x, (xf * Vector2(0, line_y + ascent)).y, size * s, font, col, "label", extra)
			line = ""
			line_y = -1.0
		if line == "":
			if ch == " ":
				continue
			line_x = b.position.x
			line_y = b.position.y
		line += ch
	if line != "":
		_text(l, view, layer, clip, line.strip_edges(false, true), (xf * Vector2(line_x, 0)).x, (xf * Vector2(0, line_y + ascent)).y, size * s, font, col, "label", extra)


func _rich(l: RichTextLabel, view: String, layer: int, r: Rect2, clip: Rect2, s: float) -> void:
	var text := l.get_parsed_text()
	if text.strip_edges() == "":
		return
	var font := l.get_theme_font("normal_font")
	var size := l.get_theme_font_size("normal_font_size")
	var col := l.get_theme_color("default_color")
	var st := l.get_theme_stylebox("normal")
	var left := st.content_margin_left if st != null else 0.0
	var top := st.content_margin_top if st != null else 0.0
	var xf := l.get_global_transform_with_canvas()
	var n := l.get_line_count()
	for i in n:
		var rng := l.get_line_range(i)
		var piece := text.substr(rng.x, rng.y - rng.x).strip_edges()
		var y := top + l.get_line_offset(i) + font.get_ascent(size)
		_text(l, view, layer, clip, piece, (xf * Vector2(left, 0)).x, (xf * Vector2(0, y)).y, size * s, font, col, "rich", {"approx": true})


func _line_edit(e: LineEdit, view: String, layer: int, r: Rect2, clip: Rect2, s: float) -> void:
	var text := e.text
	var col := e.get_theme_color("font_color")
	if text == "":
		text = e.placeholder_text
		col = e.get_theme_color("font_placeholder_color")
	if text == "":
		return
	var font := e.get_theme_font("font")
	var size := e.get_theme_font_size("font_size")
	var st := _stylebox(e)
	var left := st.content_margin_left if st != null else 0.0
	var top := st.content_margin_top if st != null else 0.0
	var bottom := st.content_margin_bottom if st != null else 0.0
	var h := font.get_ascent(size) + font.get_descent(size)
	var y := top + (e.size.y - top - bottom - h) / 2 + font.get_ascent(size)
	var xf := e.get_global_transform_with_canvas()
	_text(e, view, layer, clip, text, (xf * Vector2(left, 0)).x, (xf * Vector2(0, y)).y, size * s, font, col, "lineedit", {"approx": true})


func _button_color(b: Button) -> Color:
	var state := "font_color"
	if b.disabled:
		state = "font_disabled_color"
	elif b.button_pressed:
		state = "font_pressed_color"
	return b.get_theme_color(state)


## Button text as Button._notification(DRAW) places it: inside the style's
## content margins, beside or under the icon, each line centered on its own.
func _button_text(b: Button, view: String, layer: int, r: Rect2, clip: Rect2, s: float) -> void:
	var font := b.get_theme_font("font")
	var size := b.get_theme_font_size("font_size")
	var col := _button_color(b)
	var st := _stylebox(b)
	if st == null:
		st = b.get_theme_stylebox("normal")
	var ml := st.content_margin_left if st != null else 0.0
	var mt := st.content_margin_top if st != null else 0.0
	var mr := st.content_margin_right if st != null else 0.0
	var mb := st.content_margin_bottom if st != null else 0.0
	var inner := Rect2(ml, mt, b.size.x - ml - mr, b.size.y - mt - mb)
	var icon_w := 0.0
	var icon_h := 0.0
	if b.icon != null:
		var isz := _icon_size(b)
		if b.vertical_icon_alignment == VERTICAL_ALIGNMENT_TOP or b.vertical_icon_alignment == VERTICAL_ALIGNMENT_BOTTOM:
			icon_h = isz.y + b.get_theme_constant("h_separation")
		else:
			icon_w = isz.x + b.get_theme_constant("h_separation")
	var lines := b.text.split("\n")
	var line_h := font.get_ascent(size) + font.get_descent(size)
	var total := line_h * lines.size()
	var y0 := inner.position.y + icon_h + (inner.size.y - icon_h - total) / 2
	if b.vertical_icon_alignment == VERTICAL_ALIGNMENT_BOTTOM:
		y0 -= icon_h
	var xf := b.get_global_transform_with_canvas()
	var extra := {"approx": true, "align": ["left", "center", "right", "fill"][b.alignment]}
	if b.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
		extra["overrun"] = true
	for i in lines.size():
		var w := font.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var x := inner.position.x
		var room := inner.size.x - icon_w
		if b.icon_alignment == HORIZONTAL_ALIGNMENT_LEFT:
			x += icon_w
		match b.alignment:
			HORIZONTAL_ALIGNMENT_CENTER:
				x += (room - w) / 2
			HORIZONTAL_ALIGNMENT_RIGHT:
				x += room - w
		var base := y0 + line_h * i + font.get_ascent(size)
		_text(b, view, layer, clip, lines[i], (xf * Vector2(x, 0)).x, (xf * Vector2(0, base)).y, size * s, font, col, "button", extra)


func _icon_size(b: Button) -> Vector2:
	var sz := b.icon.get_size()
	var most := b.get_theme_constant("icon_max_width")
	if b.expand_icon:
		var st := b.get_theme_stylebox("normal")
		var avail := b.size - (st.get_minimum_size() if st != null else Vector2.ZERO)
		var f := minf(avail.x / maxf(sz.x, 1), avail.y / maxf(sz.y, 1))
		if b.text != "" and (b.vertical_icon_alignment == VERTICAL_ALIGNMENT_TOP or b.vertical_icon_alignment == VERTICAL_ALIGNMENT_BOTTOM):
			var font := b.get_theme_font("font")
			var size := b.get_theme_font_size("font_size")
			var text_h := (font.get_ascent(size) + font.get_descent(size)) * b.text.split("\n").size()
			f = minf(avail.x / maxf(sz.x, 1), (avail.y - text_h) / maxf(sz.y, 1))
		sz *= maxf(f, 0)
	if most > 0 and sz.x > most:
		sz *= most / sz.x
	return sz


func _button_icon(b: Button, view: String, layer: int, r: Rect2, clip: Rect2, s: float) -> void:
	var sz := _icon_size(b) * s
	var st := _stylebox(b)
	var ml := (st.content_margin_left if st != null else 0.0) * s
	var mt := (st.content_margin_top if st != null else 0.0) * s
	var mr := (st.content_margin_right if st != null else 0.0) * s
	var x := r.position.x + ml
	if b.icon_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		x = r.position.x + ml + (r.size.x - ml - mr - sz.x) / 2
	elif b.icon_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		x = r.position.x + r.size.x - mr - sz.x
	var y := r.position.y + (r.size.y - sz.y) / 2
	if b.vertical_icon_alignment == VERTICAL_ALIGNMENT_TOP:
		y = r.position.y + mt
	var d := _base(b, view, "icon", layer, Rect2(x, y, sz.x, sz.y), clip)
	d["texture"] = _texture_name(b.icon)
	d["approx"] = true
	_emit(d)


func _texture_name(t: Texture2D) -> String:
	if t == null:
		return ""
	if t.resource_path != "":
		return t.resource_path.get_file().get_basename()
	if t.has_meta("uidiff_name"):
		return String(t.get_meta("uidiff_name"))
	return "%s:%dx%d" % [t.get_class(), t.get_width(), t.get_height()]
